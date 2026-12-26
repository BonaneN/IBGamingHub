"""The books: sign-in, the rules for every entry, and the snapshot both phones read from.

Every answer is (http_status, body). Nothing here knows about HTTP, so the tests call it directly.
"""
import base64
import hashlib
import hmac
import json
import re
import secrets
import time
from datetime import date, datetime, timedelta, timezone

from . import audit

START_DEFAULT = "2026-11-01"
CATEGORIES_DEFAULT = ["Electricity", "Internet", "Snacks", "Rent", "Transport", "Salaries"]
SESSION_DAYS = 180
ADMIN_HOURS = 8
INVITE_DAYS = 7
# A few wrong codes from one place pause that place, many from anywhere pause everyone for longer.
IP_MAX, IP_LOCK_S, ALL_MAX, ALL_LOCK_S = 5, 60, 20, 600

Result = tuple[int, dict]


class Refuse(Exception):
    """Raised inside a transaction to undo it and tell the user why."""


_PHOTO = {"data:image/jpeg;base64,": b"\xff\xd8", "data:image/png;base64,": b"\x89PNG", "data:image/webp;base64,": b"RIFF"}
AVATAR_PRESETS = 12
AVATAR_MAX = 80_000  # characters; the app sends a ~256 px photo, a few tens of KB


def valid_avatar(a: str) -> bool:
    m = re.fullmatch(r"p:(\d{1,2})", a)
    if m:
        return int(m.group(1)) < AVATAR_PRESETS
    if len(a) > AVATAR_MAX:
        return False
    for prefix, magic in _PHOTO.items():
        if a.startswith(prefix):
            try:
                return base64.b64decode(a[len(prefix):], validate=True).startswith(magic)
            except ValueError:
                return False
    return False


def fail(status: int, code: str, error: str) -> Result:
    return status, {"ok": False, "code": code, "error": error}


def ok(**data) -> Result:
    return 200, {"ok": True, **data}


def is_ymd(s) -> bool:
    if not isinstance(s, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", s):
        return False
    try:
        return date.fromisoformat(s).isoformat() == s
    except ValueError:
        return False


def kigali_today(now_ms: float) -> str:
    """Rwanda is UTC+2."""
    return (datetime.fromtimestamp(now_ms / 1000, tz=timezone.utc) + timedelta(hours=2)).date().isoformat()


def add_day(ymd: str, n: int) -> str:
    return (date.fromisoformat(ymd) + timedelta(days=n)).isoformat()


def hash_secret(value: str, salt: str) -> str:
    return hashlib.scrypt(value.encode(), salt=salt.encode(), n=2**14, r=8, p=1, dklen=32).hex()


def _b64(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def _unb64(s: str) -> bytes:
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


class Api:
    def __init__(self, db, secret: str, now=lambda: time.time() * 1000, delay_s: float = 0.3,
                 mailer=None, notify_adds: bool = False):
        if not secret or len(secret) < 16:
            raise RuntimeError("SESSION_SECRET must be set (16+ characters).")
        self.db, self.secret, self.now, self.delay_s = db, secret.encode(), now, delay_s
        self.mailer, self.notify_adds = mailer, notify_adds

    # ---- sessions: a signed token, no session table to keep in step
    def _sign(self, data: str) -> bytes:
        return hmac.new(self.secret, data.encode(), hashlib.sha256).digest()

    def make_token(self, user: str, admin: bool = False) -> str:
        """A normal sign-in lasts months; an admin-dashboard token (opened with the owner's own pattern) lasts hours."""
        life = ADMIN_HOURS * 3600e3 if admin else SESSION_DAYS * 86400e3
        payload = _b64(json.dumps({"u": user, "exp": self.now() + life, **({"a": 1} if admin else {})}).encode())
        return f"{payload}.{_b64(self._sign(payload))}"

    def read_token(self, token, admin: bool = False) -> str | None:
        if not isinstance(token, str) or token.count(".") != 1:
            return None
        payload, mac = token.split(".")
        try:
            if not hmac.compare_digest(_unb64(mac), self._sign(payload)):
                return None
            p = json.loads(_unb64(payload))
        except Exception:
            return None
        if bool(p.get("a")) != admin:
            return None  # the two kinds of token never stand in for each other
        return p["u"] if isinstance(p.get("u"), str) and p.get("exp", 0) > self.now() else None

    def user_row(self, name: str | None) -> dict | None:
        if not name:
            return None
        rows = self.db.query("select name, role from users where name = %s and pin_hash is not null", (name,))
        return rows[0] if rows else None

    # ---- settings
    def settings(self) -> dict:
        m = {r["k"]: r["v"] for r in self.db.query("select k, v from settings")}

        def num(key, default):
            try:
                return int(m.get(key, default))
            except ValueError:
                return default

        cats = [c.strip() for c in m["categories"].split("\n") if c.strip()] if m.get("categories") else CATEGORIES_DEFAULT
        return {
            "center": m.get("center") or "IB Gaming Hub", "opening": num("opening", 0),
            "overdueDays": num("overdueDays", 14) or 14, "start": m.get("start") or START_DEFAULT, "categories": cats,
        }

    def snapshot(self, user: dict) -> dict:
        s = self.settings()
        rows = self.db.query(
            """select id, type, date::text as date, who, amount, note, created_by, created_at
                 from entries where not voided order by date desc, created_at desc, seq desc""")
        seen_income: set[str] = set()
        entries = []
        for r in rows:
            if r["type"] == "income":
                if r["date"] in seen_income:
                    continue  # the newest figure for a day is the one that counts
                seen_income.add(r["date"])
            entries.append({
                "id": r["id"], "type": r["type"], "date": r["date"], "who": r["who"], "amount": r["amount"],
                "note": r["note"], "createdBy": r["created_by"], "createdAt": r["created_at"],
            })
        people = [{"name": p["name"], "notes": p["notes"]} for p in self.db.query("select name, notes from people order by lower(name)")]
        return {
            "user": user["name"], "role": user["role"], "now": self.now(), "start": s["start"], "center": s["center"],
            "opening": s["opening"], "overdueDays": s["overdueDays"], "categories": s["categories"],
            "people": people, "entries": entries,
        }

    # ---- sign-in with throttling
    def _lock_left(self, keys: list[str]) -> int:
        left = 0
        for k in keys:
            rows = self.db.query("select until_ms from throttle where k = %s", (k,))
            if rows and rows[0]["until_ms"] > self.now():
                left = max(left, int(-(-(rows[0]["until_ms"] - self.now()) // 1000)))
        return left

    def _record_fail(self, key: str, mx: int, lock_s: int) -> None:
        r = self.db.query(
            """insert into throttle (k, fails, until_ms) values (%s, 1, 0)
               on conflict (k) do update set fails = throttle.fails + 1 returning fails""", (key,))
        if r[0]["fails"] >= mx:
            self.db.query("update throttle set fails = 0, until_ms = %s where k = %s", (self.now() + lock_s * 1000, key))

    def _wrong(self, ip_key: str) -> None:
        self._record_fail(ip_key, IP_MAX, IP_LOCK_S)
        self._record_fail("all", ALL_MAX, ALL_LOCK_S)
        if self.delay_s:
            time.sleep(self.delay_s)

    def _pin_owner(self, pin: str, skip: str | None = None, only: str | None = None) -> str | None:
        for u in self.db.query("select name, pin_salt, pin_hash from users where pin_hash is not null"):
            if only is not None and u["name"] != only:
                continue
            if u["name"] != skip and hmac.compare_digest(hash_secret(pin, u["pin_salt"]), u["pin_hash"]):
                return u["name"]
        return None

    def login(self, body: dict, ip: str) -> Result:
        ip_key = f"ip:{ip or 'unknown'}"
        left = self._lock_left([ip_key, "all"])
        if left > 0:
            return fail(429, "locked", f"Too many wrong tries. Wait {left} seconds.")
        pin = body.get("pin")
        if not isinstance(pin, str) or not re.fullmatch(r"[1-4]{4,8}", pin):
            return fail(400, "pin", "Enter the code with the four symbols.")
        name = body.get("name")
        who = self._pin_owner(pin, only=name if isinstance(name, str) and name else None)
        if not who:
            self._wrong(ip_key)
            return fail(401, "pin", "Wrong code. Try again.")
        self.db.query("update throttle set fails = 0 where k = %s", (ip_key,))
        return ok(user=who, role=self.user_row(who)["role"], token=self.make_token(who))

    def setup(self, body: dict, ip: str) -> Result:
        """First time (or a forgotten code): a setup code from the owner lets a person choose their own symbols."""
        ip_key = f"ip:{ip or 'unknown'}"
        left = self._lock_left([ip_key, "all"])
        if left > 0:
            return fail(429, "locked", f"Too many wrong tries. Wait {left} seconds.")
        code, pin = body.get("code"), body.get("pin")
        if not isinstance(pin, str) or not re.fullmatch(r"[1-4]{4,8}", pin):
            return fail(400, "pin", "Choose your code with the four symbols.")
        if not isinstance(code, str) or not re.fullmatch(r"\d{8}", code.strip()):
            return fail(400, "invite", "The setup code is 8 digits.")
        code = code.strip()
        target = None
        for u in self.db.query("select name, invite_salt, invite_hash, invite_until from users where invite_hash is not null"):
            if u["invite_until"] > self.now() and hmac.compare_digest(hash_secret(code, u["invite_salt"]), u["invite_hash"]):
                target = u["name"]
        wanted = body.get("name")
        if not target or (isinstance(wanted, str) and wanted and wanted != target):
            self._wrong(ip_key)
            return fail(401, "invite", "That setup code is not right, or it has expired.")
        if self._pin_owner(pin, skip=target):
            return fail(400, "rule", "Pick a different combination of symbols.")
        salt = secrets.token_hex(16)
        self.db.query(
            """update users set pin_salt = %s, pin_hash = %s, invite_salt = null, invite_hash = null, invite_until = null
               where name = %s""", (salt, hash_secret(pin, salt), target))
        self.db.query("update throttle set fails = 0 where k = %s", (ip_key,))
        return ok(user=target, role=self.user_row(target)["role"], token=self.make_token(target))

    # ---- writes
    @staticmethod
    def _clean(s) -> str:
        return re.sub(r"\s+", " ", str(s or "")).strip()

    def _owed_by(self, name: str) -> int:
        rows = self.db.query(
            "select type, amount from entries where not voided and lower(who) = lower(%s) and type in ('loan','payment')", (name,))
        return sum(r["amount"] if r["type"] == "loan" else -r["amount"] for r in rows)

    def _validate(self, e, check_owed: bool = True):
        """The clean row for an entry, or a Result when it breaks a rule."""
        if not isinstance(e, dict):
            return fail(400, "rule", "Nothing to save.")
        s = self.settings()
        eid = str(e.get("id") or "")
        if not re.fullmatch(r"[A-Za-z0-9:_-]{8,64}", eid):
            return fail(400, "rule", "Bad entry id.")
        typ = e.get("type")
        if typ not in ("income", "loan", "payment", "expense"):
            return fail(400, "rule", "Unknown entry type.")
        day = e.get("date")
        if not is_ymd(day):
            return fail(400, "rule", "That date is not valid.")
        if day > add_day(kigali_today(self.now()), 1):
            return fail(400, "rule", "That date is in the future.")
        if day < s["start"]:
            return fail(400, "rule", f"The books start on {s['start']}.")
        amount = e.get("amount")
        if isinstance(amount, bool) or not isinstance(amount, int) or amount < 0 or amount > 1_000_000_000:
            return fail(400, "rule", "Enter a valid amount.")
        if typ != "income" and amount <= 0:
            return fail(400, "rule", "The amount must be more than 0.")
        note = str(e.get("note") or "").strip()[:120]
        who = self._clean(e.get("who"))
        if typ == "income":
            who = ""
        elif typ == "expense":
            cat = next((c for c in s["categories"] if c.lower() == who.lower()), None)
            if not cat:
                return fail(400, "rule", "Pick a category from the list.")
            who = cat
        else:
            rows = self.db.query("select name from people where lower(name) = lower(%s)", (who,))
            if not rows:
                return fail(400, "rule", "Pick a registered person, or add them first.")
            who = rows[0]["name"]
            if typ == "payment" and check_owed:
                owed = self._owed_by(who)
                if amount > owed:
                    return fail(400, "rule", f"{who} only owes {owed} RWF, so {amount} RWF was not saved.")
        return {"id": eid, "type": typ, "date": day, "who": who, "amount": amount, "note": note}

    def _insert(self, row: dict, user: dict, replaces: str | None = None) -> None:
        self.db.query(
            """insert into entries (id, type, date, who, amount, note, created_by, created_at, replaces)
               values (%s, %s, %s, %s, %s, %s, %s, %s, %s) on conflict (id) do nothing""",
            (row["id"], row["type"], row["date"], row["who"], row["amount"], row["note"], user["name"], self.now(), replaces))

    def _overdrawn(self, names) -> str | None:
        """A person whose payments would exceed their credit after a change, if any."""
        for n in {x for x in names if x}:
            if self._owed_by(n) < 0:
                return n
        return None

    def _log(self, action: str, user: dict, entry_id: str, new_id: str | None, before: dict | None, after: dict | None) -> None:
        notify = action in ("edit", "delete") or (action == "add" and self.notify_adds)
        self.db.query(
            """insert into activity (at, actor, action, entry_id, new_id, before, after, summary, notify)
               values (%s, %s, %s, %s, %s, %s, %s, %s, %s)""",
            (self.now(), user["name"], action, entry_id, new_id, audit.snap(before) if before else None,
             audit.snap(after) if after else None, audit.summarize(action, user["name"], before, after), notify))

    def _send_pending(self) -> None:
        if self.mailer:
            try:
                self.mailer.send_pending(self.db, self.now())
            except Exception as err:  # noqa: BLE001
                print("mail error:", repr(err))  # the books are saved either way

    def add(self, e, user: dict) -> Result:
        row = self._validate(e)
        if isinstance(row, tuple):
            return row
        with self.db.tx():
            if self.db.query("select 1 from entries where id = %s", (row["id"],)):
                return ok(id=row["id"])
            self._insert(row, user)
            self._log("add", user, row["id"], None, None, row)
        self._send_pending()
        return ok(id=row["id"])

    def _live(self, eid) -> dict | None:
        rows = self.db.query(
            "select id, type, date::text as date, who, amount, note, voided from entries where id = %s for update", (eid,)) if isinstance(eid, str) else []
        return rows[0] if rows else None

    def void(self, body: dict, user: dict) -> Result:
        eid = body.get("id")
        if not isinstance(eid, str):
            return fail(400, "rule", "Nothing to delete.")
        try:
            with self.db.tx():
                old = self._live(eid)
                if not old:
                    return fail(404, "rule", "That entry was not found.")
                if old["voided"]:
                    return ok()
                self.db.query("update entries set voided = true, voided_by = %s, voided_at = %s where id = %s",
                              (user["name"], self.now(), eid))
                bad = self._overdrawn([old["who"]]) if old["type"] == "loan" else None
                if bad:
                    raise Refuse(f"{bad} has payments against this credit. Remove those payments first.")
                self._log("delete", user, eid, None, old, None)
        except Refuse as r:
            return fail(400, "rule", str(r))
        self._send_pending()
        return ok()

    def edit(self, body: dict, user: dict) -> Result:
        """Replace an entry: the old one is voided and a corrected one takes its place, both kept in the books."""
        old_id = body.get("id")
        row = self._validate(body.get("entry"), check_owed=False)
        if isinstance(row, tuple):
            return row
        try:
            with self.db.tx():
                old = self._live(old_id)
                if not old:
                    return fail(404, "rule", "That entry was not found.")
                if self.db.query("select 1 from entries where id = %s", (row["id"],)):
                    return ok()  # this exact change already went through
                if old["voided"]:
                    return fail(400, "rule", "That entry was already changed or deleted. Refresh and try again.")
                if all(old[k] == row[k] for k in ("type", "date", "who", "amount", "note")):
                    return ok()
                self.db.query("update entries set voided = true, voided_by = %s, voided_at = %s where id = %s",
                              (user["name"], self.now(), old_id))
                self._insert(row, user, replaces=old_id)
                bad = self._overdrawn([old["who"], row["who"]])
                if bad:
                    raise Refuse(f"That would leave {bad} with more payments than credit. Fix the payments first.")
                self._log("edit", user, old_id, row["id"], old, row)
        except Refuse as r:
            return fail(400, "rule", str(r))
        self._send_pending()
        return ok(id=row["id"])

    def person_add(self, body: dict, user: dict) -> Result:
        n = self._clean(body.get("name"))
        if not 2 <= len(n) <= 40:
            return fail(400, "rule", "Enter a name of 2 to 40 letters.")
        if self.db.query("select 1 from people where lower(name) = lower(%s)", (n,)):
            return fail(400, "rule", f"{n} is already on the list.")
        self.db.query("insert into people (name, notes, created_by, created_at) values (%s, %s, %s, %s)",
                      (n, str(body.get("notes") or "").strip()[:200], user["name"], self.now()))
        return ok()

    def person_notes(self, body: dict) -> Result:
        self.db.query("update people set notes = %s where lower(name) = lower(%s)",
                      (str(body.get("notes") or "").strip()[:200], self._clean(body.get("name"))))
        return ok()

    def profiles(self) -> Result:
        """Who can sign in: the people on this system, owner first. Names, readiness and picture only."""
        rows = self.db.query("select name, role, avatar, pin_hash is not null as ready from users order by (role = 'admin') desc, name")
        return ok(profiles=[{"name": r["name"], "ready": r["ready"], "avatar": r["avatar"]} for r in rows])

    def set_avatar(self, body: dict, user: dict) -> Result:
        """Anyone can change their own picture: one of the built-in avatars ("p:3") or a small photo, or none."""
        a = body.get("avatar")
        if a in (None, ""):
            a = None
        elif not isinstance(a, str) or not valid_avatar(a):
            return fail(400, "rule", "That picture cannot be used. Pick another.")
        self.db.query("update users set avatar = %s where name = %s", (a, user["name"]))
        return self.profiles()

    # ---- the one entry point
    def auth(self, body: dict) -> dict | None:
        return self.user_row(self.read_token(body.get("token")))

    def auth_admin(self, body: dict) -> dict | None:
        u = self.user_row(self.read_token(body.get("token"), admin=True))
        return u if u and u["role"] == "admin" else None

    # ---- the owner's second pattern, which opens the admin dashboard
    def _admin_owner(self, pin: str, only: str | None = None) -> str | None:
        for u in self.db.query("select name, admin_salt, admin_hash from users where role = 'admin' and admin_hash is not null"):
            if only is not None and u["name"] != only:
                continue
            if hmac.compare_digest(hash_secret(pin, u["admin_salt"]), u["admin_hash"]):
                return u["name"]
        return None

    def admin_status(self, user: dict) -> Result:
        has = bool(self.db.query("select 1 from users where name = %s and admin_hash is not null", (user["name"],)))
        return ok(hasPattern=has)

    def admin_set_pin(self, body: dict, user: dict) -> Result:
        pin, cur = body.get("pin"), body.get("current")
        if not isinstance(pin, str) or not re.fullmatch(r"[1-4]{4,8}", pin):
            return fail(400, "pin", "Choose the pattern with the four symbols.")
        if self.db.query("select 1 from users where name = %s and admin_hash is not null", (user["name"],)):
            left = self._lock_left(["adm:" + user["name"], "all"])
            if left > 0:
                return fail(429, "locked", f"Too many wrong tries. Wait {left} seconds.")
            if not isinstance(cur, str) or self._admin_owner(cur, only=user["name"]) is None:
                self._wrong("adm:" + user["name"])
                return fail(401, "pin", "The current admin pattern is not right.")
        if self._pin_owner(pin, only=user["name"]):
            return fail(400, "rule", "Pick a different pattern from your sign-in one.")
        salt = secrets.token_hex(16)
        self.db.query("update users set admin_salt = %s, admin_hash = %s where name = %s", (salt, hash_secret(pin, salt), user["name"]))
        self.log_admin(user, "set a new admin pattern")
        return ok(hasPattern=True, adminToken=self.make_token(user["name"], admin=True))

    def admin_login(self, body: dict, ip: str, user: dict | None) -> Result:
        ip_key = f"adm:{ip or 'unknown'}"
        left = self._lock_left([ip_key, "all"])
        if left > 0:
            return fail(429, "locked", f"Too many wrong tries. Wait {left} seconds.")
        pin = body.get("pin")
        if not isinstance(pin, str) or not re.fullmatch(r"[1-4]{4,8}", pin):
            return fail(400, "pin", "Enter the admin pattern with the four symbols.")
        if not self.db.query("select 1 from users where role = 'admin' and admin_hash is not null"):
            return fail(400, "setup", "The admin pattern is not set yet. Set it in the app: Settings, Admin dashboard.")
        who = self._admin_owner(pin, only=user["name"] if user else None)
        if not who:
            self._wrong(ip_key)
            return fail(401, "pin", "Wrong admin pattern. Try again.")
        self.db.query("update throttle set fails = 0 where k = %s", (ip_key,))
        return ok(user=who, adminToken=self.make_token(who, admin=True))

    def log_admin(self, user: dict, summary: str) -> None:
        self.db.query(
            "insert into activity (at, actor, action, entry_id, summary) values (%s, %s, 'admin', '', %s)",
            (self.now(), user["name"], f"{user['name']} {summary}"))

    def handle(self, body, ip: str = "") -> Result:
        try:
            if not isinstance(body, dict):
                return fail(400, "rule", "Bad request.")
            action = body.get("action")
            if action == "ping":
                return ok(now=self.now())
            if action == "profiles":
                return self.profiles()
            if action == "login":
                return self.login(body, ip)
            if action == "setup":
                return self.setup(body, ip)
            if action == "admin_login":  # the dashboard page has no sign-in token, only the owner's admin pattern
                return self.admin_login(body, ip, self.auth(body))
            user = self.auth(body)
            if not user:
                return fail(401, "auth", "Please enter your code again.")
            if action in ("admin_status", "admin_set_pin"):
                if user["role"] != "admin":
                    return fail(403, "rule", "This is for the owner only.")
                return self.admin_status(user) if action == "admin_status" else self.admin_set_pin(body, user)
            if action == "set_avatar":
                return self.set_avatar(body, user)
            if action == "pull":
                pass
            elif action == "add":
                r = self.add(body.get("entry"), user)
                if not r[1]["ok"]:
                    return r
            elif action in ("void", "edit"):
                r = self.void(body, user) if action == "void" else self.edit(body, user)
                if not r[1]["ok"]:
                    return r
            elif action == "person_add":
                r = self.person_add(body, user)
                if not r[1]["ok"]:
                    return r
            elif action == "person_notes":
                self.person_notes(body)
            else:
                return fail(400, "rule", "Unknown action.")
            return ok(**self.snapshot(user))  # every call answers with the fresh books
        except Exception as err:  # noqa: BLE001
            print("server error:", repr(err))
            return fail(500, "server", "The server had a problem. Try again.")
