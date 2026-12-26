"""The owner's side: training, the predictions page data, recurring costs and the export. Admin role only."""
import calendar
import csv
import io
import json
import re

from . import forecast as fc
from .core import Api, Result, fail, kigali_today, ok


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


def handle(api: Api, body) -> Result:
    try:
        if not isinstance(body, dict):
            return fail(400, "rule", "Bad request.")
        user = api.auth(body)
        if not user:
            return fail(401, "auth", "Please enter your code again.")
        if user["role"] != "admin":
            return fail(403, "rule", "This page is for the owner only.")
        action = body.get("action")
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
