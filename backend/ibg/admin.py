"""The owner's side: training, the predictions page data, recurring costs and the export. Admin role only."""
import calendar
import csv
import io
import json
import re
from datetime import datetime, timezone

from . import forecast as fc
from . import report as report_mod
from . import users as users_mod
from .core import Api, Result, add_day, fail, is_ymd, kigali_today, ok


def income_map(db) -> dict[str, int]:
    """Income per day; the newest figure entered for a day is the one that counts."""
    rows = db.query(
        """select distinct on (date) date::text as date, amount from entries
            where type = 'income' and not voided order by date, created_at desc, seq desc""")
    return {r["date"]: r["amount"] for r in rows}


def live_pairs(db, income: dict[str, int]) -> list[dict]:
    """Yesterday's prediction for a day, set against what that day really made."""
    if not income:
        return []
    last = max(income)
    rows = db.query(
        """select target, made_on::text as made_on, predicted from forecasts
            where kind = 'day' and target <= %s order by target""", (last,))
    out = []
    for r in rows:
        if fc.plus(r["target"], -1) == r["made_on"]:  # made the evening before: the "tomorrow" prediction
            out.append({"date": r["target"], "predicted": r["predicted"], "actual": income.get(r["target"], 0)})
    return out


def _acc(rows: list[dict]) -> float | None:
    return fc.accuracy([(r["predicted"], r["actual"]) for r in rows[-fc.SCORE_DAYS:]])


def assess(db, income: dict[str, int]) -> dict:
    back = fc.backtest_days(income, 30)
    live = live_pairs(db, income)
    use_live = len(live) >= fc.SCORE_DAYS
    scored = live if use_live else back
    acc = _acc(scored)
    st = fc.stage(len(income), acc, min(len(scored), fc.SCORE_DAYS))
    return {"backtest": back, "live": live, "accuracy": acc, "basis": "live" if use_live else "backtest", "stage": st}


STAGE_TEXT = {
    "collecting": "Collecting data. The model needs {need} more days of income before it makes a first prediction.",
    "learning": "First predictions are being made. It needs {need} more days to check them against real days.",
    "daily_checking": "Daily predictions are running but not close enough yet. Monthly predictions stay off until they are.",
    "daily_ready": "Daily predictions are close to real life. Monthly predictions are on.",
}


def _month_extras(db, today: str, outlook: dict, recurring: list[dict]) -> dict:
    ym = today[:7]
    names = {r["name"].lower() for r in recurring if r["active"]}
    exp = db.query("select date::text as date, who, amount from entries where type = 'expense' and not voided")
    other = [e for e in exp if e["who"].lower() not in names]
    months: dict[str, int] = {}
    for e in other:
        months[e["date"][:7]] = months.get(e["date"][:7], 0) + e["amount"]
    done = [v for k, v in months.items() if k < ym]
    if done:
        usual = round(sum(done) / len(done))
    else:  # no finished month yet: scale this month's spending so far to the full month
        y, m = int(ym[:4]), int(ym[5:])
        elapsed = int(today[8:])
        usual = round(months.get(ym, 0) / max(elapsed, 1) * calendar.monthrange(y, m)[1])
    fixed = sum(r["amount"] for r in recurring if r["active"])
    return {"recurringTotal": fixed, "usualOtherExpenses": usual, "expectedNet": outlook["expected"] - fixed - usual}


def list_recurring(db) -> list[dict]:
    return [{"id": r["id"], "name": r["name"], "amount": r["amount"], "day": r["day_of_month"], "active": r["active"]}
            for r in db.query("select id, name, amount, day_of_month, active from recurring order by active desc, id")]


def month_history(db, today: str) -> list[dict]:
    ym = today[:7]
    rows = db.query(
        """select distinct on (target) target, predicted, made_on::text as made_on from forecasts
            where kind = 'month' and target < %s order by target, made_on desc""", (ym,))
    out = []
    for r in rows:
        actual = db.query(
            """select coalesce(sum(a), 0)::int as s from (
                 select distinct on (date) amount as a from entries where type = 'income' and not voided
                  and to_char(date, 'YYYY-MM') = %s order by date, created_at desc, seq desc) t""", (r["target"],))[0]["s"]
        out.append({"month": r["target"], "predicted": r["predicted"], "actual": actual, "madeOn": r["made_on"]})
    return out


def overview(api: Api) -> dict:
    db = api.db
    today = kigali_today(api.now())
    income = income_map(db)
    a = assess(db, income)
    need_start = max(0, fc.MIN_TRAIN_DAYS - len(income))
    need_check = max(0, fc.MIN_TRAIN_DAYS + fc.SCORE_DAYS - len(income))
    entries = db.query("select count(*)::int as n from entries where not voided")[0]["n"]
    recurring = list_recurring(db)
    month = {"locked": True, "reason": "Predicting the month starts once the daily predictions are close to real life."}
    if a["stage"] == "daily_ready":
        out = fc.month_outlook(income, today)
        if out:
            month = {"locked": False, **out, **_month_extras(db, today, out, recurring)}
    runs = db.query(
        """select ran_at, ran_on::text as ran_on, trained_days, backtest_accuracy, live_accuracy, stage
             from model_runs order by id desc limit 14""")
    return {
        "today": today,
        "stage": a["stage"],
        "message": STAGE_TEXT[a["stage"]].format(need=need_start if a["stage"] == "collecting" else need_check),
        "data": {
            "incomeDays": len(income), "entries": entries, "firstDay": min(income) if income else None,
            "lastDay": max(income) if income else None, "needToStart": fc.MIN_TRAIN_DAYS, "needToCheck": fc.MIN_TRAIN_DAYS + fc.SCORE_DAYS,
            "trustAccuracy": fc.TRUST_ACCURACY, "scoreDays": fc.SCORE_DAYS,
        },
        "accuracy": {"value": a["accuracy"], "basis": a["basis"], "liveDays": len(a["live"]), "backtestDays": len(a["backtest"])},
        "backtest": a["backtest"], "live": a["live"][-30:],
        "upcoming": fc.next_days(income, today, 7),
        "month": month, "monthHistory": month_history(db, today),
        "runs": [{"ranAt": r["ran_at"], "ranOn": r["ran_on"], "days": r["trained_days"], "backtest": r["backtest_accuracy"],
                  "live": r["live_accuracy"], "stage": r["stage"]} for r in runs],
        "recurring": recurring,
    }


def train_now(api: Api) -> dict:
    """Refit on everything entered so far, store the next days' predictions, log the run. Safe to run twice a day."""
    db = api.db
    today = kigali_today(api.now())
    income = income_map(db)
    a = assess(db, income)
    now = api.now()
    stored = 0
    for p in fc.next_days(income, today, 7):
        db.query(
            """insert into forecasts (kind, target, made_on, predicted, low, high, trained_days, created_at)
               values ('day', %s, %s, %s, %s, %s, %s, %s)
               on conflict (kind, target, made_on) do update set predicted = excluded.predicted, low = excluded.low,
                 high = excluded.high, trained_days = excluded.trained_days, created_at = excluded.created_at""",
            (p["date"], today, p["predicted"], p["low"], p["high"], len(income), now))
        stored += 1
    if a["stage"] == "daily_ready":
        out = fc.month_outlook(income, today)
        if out:
            db.query(
                """insert into forecasts (kind, target, made_on, predicted, low, high, trained_days, created_at)
                   values ('month', %s, %s, %s, %s, %s, %s, %s)
                   on conflict (kind, target, made_on) do update set predicted = excluded.predicted, low = excluded.low,
                     high = excluded.high, trained_days = excluded.trained_days, created_at = excluded.created_at""",
                (out["month"], today, out["expected"], out["low"], out["high"], len(income), now))
    live_acc = _acc(a["live"])
    db.query(
        """insert into model_runs (ran_at, ran_on, trained_days, first_day, last_day, backtest_days, backtest_accuracy,
                                   live_days, live_accuracy, stage)
           values (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)""",
        (now, today, len(income), min(income) if income else None, max(income) if income else None,
         len(a["backtest"]), _acc(a["backtest"]), len(a["live"]), live_acc, a["stage"]))
    return {"stage": a["stage"], "trainedDays": len(income), "stored": stored}


def export_csv(db) -> str:
    out = io.StringIO()
    w = csv.writer(out)
    w.writerow(["date", "type", "who", "amount", "note", "entered_by", "voided"])
    for r in db.query("select date::text as date, type, who, amount, note, created_by, voided from entries order by date, seq"):
        w.writerow([r["date"], r["type"], r["who"], r["amount"], r["note"], r["created_by"], "yes" if r["voided"] else ""])
    return out.getvalue()


def activity(api: Api, body: dict) -> dict:
    """The change log for the owner's dashboard, newest first, with the email status of each line."""
    db = api.db
    where, args = [], []
    for key, col in (("actor", "actor"), ("kind", "action")):
        v = body.get(key)
        if isinstance(v, str) and v:
            where.append(f"{col} = %s")
            args.append(v)
    if body.get("amountChanged") is True:
        where.append("action = 'edit' and (before::json->>'amount') <> (after::json->>'amount')")
    clause = ("where " + " and ".join(where)) if where else ""
    limit = body.get("limit") if isinstance(body.get("limit"), int) and not isinstance(body.get("limit"), bool) else 50
    limit = max(1, min(limit, 200))
    offset = body.get("offset") if isinstance(body.get("offset"), int) and not isinstance(body.get("offset"), bool) else 0
    rows = db.query(f"select * from activity {clause} order by id desc limit %s offset %s", (*args, limit, max(0, offset)))
    total = db.query(f"select count(*)::int as n from activity {clause}", tuple(args))[0]["n"]
    counts = {r["k"]: r["n"] for r in db.query(
        "select action as k, count(*)::int as n from activity group by action")}
    actors = [r["actor"] for r in db.query("select distinct actor from activity order by actor")]
    pending = db.query("select count(*)::int as n from activity where notify and not emailed")[0]["n"]
    out = [{
        "id": r["id"], "at": r["at"], "actor": r["actor"], "action": r["action"], "summary": r["summary"],
        "before": json.loads(r["before"]) if r["before"] else None, "after": json.loads(r["after"]) if r["after"] else None,
        "notify": r["notify"], "emailed": r["emailed"], "emailError": r["email_error"],
    } for r in rows]
    return {"items": out, "total": total, "counts": counts, "actors": actors,
            "mail": {"configured": bool(api.mailer), "pending": pending}}


def _sum(rows, kind: str) -> int:
    return sum(r["amount"] for r in rows if r["type"] == kind)


def dashboard(api: Api) -> dict:
    """The business at a glance: balances, this month, the last 30 days, where money went, who owes."""
    db, s = api.db, api.settings()
    today = kigali_today(api.now())
    live = db.query("select type, date::text as date, who, amount from entries where not voided and type <> 'income'")
    income = income_map(db)
    loans, pays, exps = _sum(live, "loan"), _sum(live, "payment"), _sum(live, "expense")
    inc_total = sum(income.values())
    cash = s["opening"] + inc_total - loans + pays - exps
    owed = loans - pays
    month = today[:7]

    def period(prefix: str) -> dict:
        rows = [r for r in live if r["date"].startswith(prefix)]
        inc = sum(v for d, v in income.items() if d.startswith(prefix))
        ln, pa, ex = _sum(rows, "loan"), _sum(rows, "payment"), _sum(rows, "expense")
        return {"income": inc, "loans": ln, "collected": pa, "expenses": ex, "net": inc - ln + pa - ex}

    series = []
    for i in range(29, -1, -1):
        d = add_day(today, -i)
        series.append({"date": d, "income": income.get(d, 0), "expenses": sum(r["amount"] for r in live if r["date"] == d and r["type"] == "expense")})
    cats: dict[str, int] = {}
    for r in live:
        if r["type"] == "expense" and r["date"].startswith(month):
            cats[r["who"]] = cats.get(r["who"], 0) + r["amount"]
    debt: dict[str, int] = {}
    for r in live:
        if r["type"] in ("loan", "payment"):
            debt[r["who"]] = debt.get(r["who"], 0) + (r["amount"] if r["type"] == "loan" else -r["amount"])
    owing = sorted(((n, v) for n, v in debt.items() if v > 0), key=lambda x: -x[1])
    last = db.query("select max(at) as at from activity")[0]["at"]
    return {
        "today": today, "center": s["center"],
        "balance": {"total": cash + owed, "cash": cash, "owed": owed, "opening": s["opening"]},
        "day": period(today), "month": period(month), "series": series,
        "categories": sorted(({"name": k, "amount": v} for k, v in cats.items()), key=lambda x: -x["amount"]),
        "owing": [{"name": n, "owed": v} for n, v in owing[:8]], "owingCount": len(owing),
        "entries": db.query("select count(*)::int as n from entries where not voided")[0]["n"],
        "voided": db.query("select count(*)::int as n from entries where voided")[0]["n"],
        "lastActivity": last,
    }


def entries_list(api: Api, body: dict) -> dict:
    where, args = [], []
    status = body.get("status") if body.get("status") in ("live", "void", "all") else "live"
    if status == "live":
        where.append("not e.voided")
    elif status == "void":
        where.append("e.voided")
    for key, col in (("type", "e.type"), ("by", "e.created_by")):
        v = body.get(key)
        if isinstance(v, str) and v:
            where.append(f"{col} = %s")
            args.append(v)
    q = body.get("q")
    if isinstance(q, str) and q.strip():
        where.append("(lower(e.who) like %s or lower(e.note) like %s or e.amount::text like %s or e.date::text like %s)")
        like = f"%{q.strip().lower()}%"
        args += [like, like, like, like]
    for key, op in (("from", ">="), ("to", "<=")):
        v = body.get(key)
        if is_ymd(v):
            where.append(f"e.date {op} %s")
            args.append(v)
    clause = ("where " + " and ".join(where)) if where else ""
    limit = body.get("limit") if isinstance(body.get("limit"), int) and not isinstance(body.get("limit"), bool) else 50
    offset = body.get("offset") if isinstance(body.get("offset"), int) and not isinstance(body.get("offset"), bool) else 0
    rows = api.db.query(
        f"""select e.id, e.type, e.date::text as date, e.who, e.amount, e.note, e.created_by, e.created_at, e.voided, e.voided_by,
                   e.voided_at, e.replaces,
                   (e.type = 'income' and not e.voided and exists (select 1 from entries n where n.type = 'income' and not n.voided
                      and n.date = e.date and (n.created_at, n.seq) > (e.created_at, e.seq))) as superseded
              from entries e {clause} order by e.date desc, e.created_at desc, e.seq desc limit %s offset %s""",
        (*args, max(1, min(limit, 200)), max(0, offset)))
    total = api.db.query(f"select count(*)::int as n from entries e {clause}", tuple(args))[0]["n"]
    sums = api.db.query(f"select coalesce(sum(e.amount), 0)::bigint as n from entries e {clause}", tuple(args))[0]["n"]
    return {"items": [{
        "id": r["id"], "type": r["type"], "date": r["date"], "who": r["who"], "amount": r["amount"], "note": r["note"],
        "by": r["created_by"], "at": r["created_at"], "voided": r["voided"], "voidedBy": r["voided_by"], "voidedAt": r["voided_at"],
        "replaces": r["replaces"], "superseded": r["superseded"]} for r in rows],
        "total": total, "sum": int(sums), "people": [r["name"] for r in api.db.query("select name from people order by lower(name)")],
        "categories": api.settings()["categories"]}


def people_list(api: Api) -> dict:
    rows = api.db.query(
        """select p.name, p.notes, p.created_by, p.created_at,
                  coalesce(sum(e.amount) filter (where e.type = 'loan' and not e.voided), 0)::bigint as lent,
                  coalesce(sum(e.amount) filter (where e.type = 'payment' and not e.voided), 0)::bigint as paid,
                  min(e.date) filter (where e.type = 'loan' and not e.voided)::text as first_loan,
                  max(e.date) filter (where not e.voided)::text as last_seen
             from people p left join entries e on lower(e.who) = lower(p.name) and e.type in ('loan', 'payment')
            group by p.name, p.notes, p.created_by, p.created_at order by lower(p.name)""")
    return {"items": [{"name": r["name"], "notes": r["notes"], "lent": int(r["lent"]), "paid": int(r["paid"]), "owed": int(r["lent"] - r["paid"]),
                       "lastSeen": r["last_seen"], "addedBy": r["created_by"]} for r in rows]}


def team_list(api: Api) -> dict:
    now = api.now()
    rows = api.db.query(
        """select u.name, u.role, u.avatar is not null as has_avatar, u.pin_hash is not null as ready, u.admin_hash is not null as admin_pattern,
                  coalesce(u.invite_until, 0) > %s as invited, u.invite_until,
                  (select count(*)::int from entries where created_by = u.name) as entered,
                  (select max(at) from activity where actor = u.name) as last_seen
             from users u order by (u.role = 'admin') desc, u.name""", (now,))
    return {"items": [{"name": r["name"], "role": r["role"], "ready": r["ready"], "adminPattern": r["admin_pattern"],
                       "invited": r["invited"], "inviteUntil": r["invite_until"] if r["invited"] else None, "entered": r["entered"],
                       "lastSeen": r["last_seen"]} for r in rows]}


def settings_view(api: Api) -> dict:
    s = api.settings()
    return {"center": s["center"], "opening": s["opening"], "start": s["start"], "overdueDays": s["overdueDays"], "categories": s["categories"]}


def mail_info(api: Api) -> dict:
    m = api.mailer
    return {"configured": bool(m), "to": m.mask(m.to) if m else "", "from": m.mask(m.user) if m else ""}


def settings_save(api: Api, user: dict, body: dict) -> Result:
    old = settings_view(api)
    center = re.sub(r"\s+", " ", str(body.get("center", old["center"]))).strip()
    if not 1 <= len(center) <= 40:
        return fail(400, "rule", "The business name is 1 to 40 characters.")
    opening, od = body.get("opening", old["opening"]), body.get("overdueDays", old["overdueDays"])
    if isinstance(opening, bool) or not isinstance(opening, int) or not 0 <= opening <= 1_000_000_000:
        return fail(400, "rule", "Opening cash is a number from 0 up.")
    if isinstance(od, bool) or not isinstance(od, int) or not 1 <= od <= 365:
        return fail(400, "rule", "Overdue days is between 1 and 365.")
    start = body.get("start", old["start"])
    if not is_ymd(start):
        return fail(400, "rule", "The start date is not valid.")
    cats, seen = [], set()
    raw = body.get("categories", old["categories"])
    if not isinstance(raw, list):
        return fail(400, "rule", "Categories must be a list.")
    for c in raw:
        c = re.sub(r"\s+", " ", str(c)).strip()
        if c and c.lower() not in seen:
            seen.add(c.lower())
            cats.append(c)
    if not 1 <= len(cats) <= 30 or any(len(c) > 30 for c in cats):
        return fail(400, "rule", "Keep 1 to 30 categories, each up to 30 characters.")
    new = {"center": center, "opening": opening, "start": start, "overdueDays": od, "categories": cats}
    for k, v in (("center", center), ("opening", str(opening)), ("start", start), ("overdueDays", str(od)), ("categories", "\n".join(cats))):
        api.db.query("insert into settings (k, v) values (%s, %s) on conflict (k) do update set v = excluded.v", (k, v))
    changed = [k for k in new if new[k] != old[k]]
    if changed:
        api.log_admin(user, "changed settings: " + ", ".join(changed))
    return ok(settings=new)


def legacy_list(api: Api) -> dict:
    rows = api.db.query(
        """select id, who, amount, original, loan_date::text as loan_date, note, created_by, created_at, carried_on::text as carried_on
             from legacy_debts order by lower(who), loan_date, created_at""")
    people: dict[str, dict] = {}
    for r in rows:
        g = people.setdefault(r["who"].lower(), {"name": r["who"], "owed": 0, "items": []})
        g["owed"] += r["amount"]
        g["items"].append({"id": r["id"], "amount": r["amount"], "original": r["original"], "date": r["loan_date"], "note": r["note"],
                           "enteredBy": r["created_by"], "enteredAt": r["created_at"]})
    groups = sorted(people.values(), key=lambda g: -g["owed"])
    return {"people": groups, "total": sum(g["owed"] for g in groups), "count": len(rows), "since": rows[0]["carried_on"] if rows else None}


def legacy_delete(api: Api, user: dict, body: dict) -> Result:
    """Remove one old debt (by id) or all of one customer's (by name). Logged, and the original rows stay in the archive."""
    if isinstance(body.get("id"), str) and body["id"]:
        rows = api.db.query("delete from legacy_debts where id = %s returning who, amount", (body["id"],))
    elif isinstance(body.get("who"), str) and body["who"]:
        rows = api.db.query("delete from legacy_debts where lower(who) = lower(%s) returning who, amount", (body["who"],))
    else:
        return fail(400, "rule", "Choose which old debt to delete.")
    if not rows:
        return fail(404, "rule", "That old debt was already deleted.")
    total = sum(r["amount"] for r in rows)
    api.log_admin(user, f"deleted {len(rows)} old debt{'s' if len(rows) > 1 else ''} of {rows[0]['who']} ({total:,} RWF)")
    return ok(**legacy_list(api))


def handle(api: Api, body) -> Result:
    try:
        if not isinstance(body, dict):
            return fail(400, "rule", "Bad request.")
        user = api.auth_admin(body)
        if not user:
            return fail(401, "auth", "Please open the admin dashboard with your admin pattern.")
        action = body.get("action")
        if action in ("entry_add", "entry_edit", "entry_void"):  # the owner works on the books like everyone, logged the same way
            r = api.add(body.get("entry"), user) if action == "entry_add" else api.edit(body, user) if action == "entry_edit" else api.void(body, user)
            return r
        if action == "entry_restore":  # a deleted entry comes back as a fresh copy, the old one stays voided
            old = api.db.query("select type, date::text as date, who, amount, note from entries where id = %s and voided", (body.get("id"),))
            if not old:
                return fail(404, "rule", "That deleted entry was not found.")
            return api.add({**old[0], "id": body.get("newId")}, user)
        if action == "dashboard":
            return ok(**dashboard(api))
        if action == "report":
            return ok(**report_mod.build(api, body))
        if action == "entries":
            return ok(**entries_list(api, body))
        if action == "people":
            return ok(**people_list(api))
        if action == "person_add":
            r = api.person_add(body, user)
            if r[1]["ok"]:
                api.log_admin(user, f"added customer {api._clean(body.get('name'))}")
            return r if not r[1]["ok"] else ok(**people_list(api))
        if action == "person_notes":
            api.person_notes(body)
            return ok(**people_list(api))
        if action == "team":
            return ok(**team_list(api))
        if action == "user_invite":
            name = body.get("name")
            if not isinstance(name, str) or not api.db.query("select 1 from users where name = %s", (name,)):
                return fail(404, "rule", "That person was not found.")
            code = users_mod.invite(api.db, name, api.now())
            api.log_admin(user, f"issued a setup code for {name}")
            return ok(code=code, **team_list(api))
        if action == "settings":
            return ok(**settings_view(api), mail=mail_info(api))
        if action == "mail_test":
            if not api.mailer:
                return fail(400, "rule", "Email is not set up. Set OWNER_EMAIL, SMTP_USER and SMTP_PASSWORD on Vercel, then redeploy.")
            r = api.mailer.send_test(datetime.fromtimestamp(api.now() / 1000, timezone.utc).strftime("%d %b %Y %H:%M UTC"))
            return ok(sent=True, mail=mail_info(api)) if r["ok"] else fail(502, "mail", r["error"])
        if action == "settings_save":
            return settings_save(api, user, body)
        if action == "overview":
            return ok(**overview(api))
        if action == "train":
            train_now(api)
            return ok(**overview(api))
        if action == "recurring_add":
            name = re.sub(r"\s+", " ", str(body.get("name") or "")).strip()
            amount, day = body.get("amount"), body.get("day", 1)
            if not 2 <= len(name) <= 40:
                return fail(400, "rule", "Give the cost a name.")
            if isinstance(amount, bool) or not isinstance(amount, int) or not 0 < amount <= 1_000_000_000:
                return fail(400, "rule", "Enter an amount above 0.")
            if isinstance(day, bool) or not isinstance(day, int) or not 1 <= day <= 28:
                return fail(400, "rule", "The day of the month is 1 to 28.")
            api.db.query("insert into recurring (name, amount, day_of_month, created_at) values (%s, %s, %s, %s)",
                         (name, amount, day, api.now()))
            return ok(**overview(api))
        if action == "recurring_stop":  # stopped, not erased
            api.db.query("update recurring set active = false where id = %s", (body.get("id"),))
            return ok(**overview(api))
        if action == "legacy":
            return ok(**legacy_list(api))
        if action == "legacy_delete":
            return legacy_delete(api, user, body)
        if action == "activity":
            return ok(**activity(api, body))
        if action == "resend":
            r = api.mailer.send_pending(api.db, api.now()) if api.mailer else {"sent": 0, "failed": 0}
            return ok(**r, **activity(api, body))
        if action == "export":
            return ok(csv=export_csv(api.db))
        return fail(400, "rule", "Unknown action.")
    except Exception as err:  # noqa: BLE001
        print("admin error:", repr(err))
        return fail(500, "server", "The server had a problem. Try again.")
