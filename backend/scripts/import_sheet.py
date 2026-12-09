"""Copies everything from the old Google Sheet (Apps Script) into the database. Safe to run again: rows keep their ids."""
import json
import time
import urllib.request

START = "2026-11-01"


def _call(url: str, body: dict) -> dict:
    req = urllib.request.Request(url, data=json.dumps(body).encode(), headers={"Content-Type": "text/plain;charset=utf-8"}, method="POST")
    with urllib.request.urlopen(req, timeout=60) as r:  # follows the Apps Script redirect
        return json.loads(r.read())


def import_sheet(db, url: str, pin: str) -> dict:
    login = _call(url, {"action": "login", "pin": pin})
    if not login.get("ok"):
        raise RuntimeError(f"The Sheet refused the code: {login.get('error')}")
    d = _call(url, {"action": "pull", "token": login["token"]})
    if not d.get("ok"):
        raise RuntimeError(f"Could not read the Sheet: {d.get('error')}")
    now, by, n = time.time() * 1000, "import", 0

    def put(eid, typ, day, who, amount, note):
        nonlocal n
        db.query(
            """insert into entries (id, type, date, who, amount, note, created_by, created_at)
               values (%s, %s, %s, %s, %s, %s, %s, %s) on conflict (id) do nothing""",
            (eid, typ, day or START, who, round(amount), note or "", by, now))  # an undated old row counts from day one
        n += 1

    for p in d.get("people", []):
        db.query("insert into people (name, notes, created_by, created_at) values (%s, %s, %s, %s) on conflict (lower(name)) do nothing",
                 (p["name"], p.get("notes", ""), by, now))
    for r in d.get("debts", []):
        put(f"sheet:{r['ref']}", "loan", r.get("date"), r["person"], r["amount"], r.get("note"))
    for r in d.get("pays", []):
        put(f"sheet:{r['ref']}", "payment", r.get("date"), r["person"], r["amount"], r.get("note"))
    for r in d.get("exps", []):
        put(f"sheet:{r['ref']}", "expense", r.get("date"), r["category"], r["amount"], r.get("note"))
    for day, amount in (d.get("income") or {}).items():
        put(f"sheet:income:{day}", "income", day, "", amount, "")

    def setting(k, v):
        db.query("insert into settings (k, v) values (%s, %s) on conflict (k) do update set v = excluded.v", (k, str(v)))

    if d.get("center"):
        setting("center", d["center"])
    if d.get("opening") is not None:
        setting("opening", d["opening"])
    if d.get("overdueDays") is not None:
        setting("overdueDays", d["overdueDays"])
    if d.get("categories"):
        setting("categories", "\n".join(d["categories"]))
    return {"entries": n, "people": len(d.get("people", []))}
