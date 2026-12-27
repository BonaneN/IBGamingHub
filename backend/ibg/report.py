"""The owner's business report: how the month (or the year) went, set against the one before, in plain numbers."""
import calendar
import re
from datetime import date

from .core import Api, add_day, kigali_today

MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
DAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]


def _month_end(ym: str) -> str:
    y, m = int(ym[:4]), int(ym[5:7])
    return f"{y:04d}-{m:02d}-{calendar.monthrange(y, m)[1]:02d}"


def _shift_month(ym: str, n: int) -> str:
    k = int(ym[:4]) * 12 + int(ym[5:7]) - 1 + n
    return f"{k // 12:04d}-{k % 12 + 1:02d}"


def _same_day_in(ym: str, day: int) -> str:
    return f"{ym}-{min(day, int(_month_end(ym)[8:])):02d}"


def _days(frm: str, to: str) -> list[str]:
    a, b = date.fromisoformat(frm), date.fromisoformat(to)
    return [add_day(frm, i) for i in range((b - a).days + 1)] if b >= a else []


def _pct(now: int, before: int):
    return None if before <= 0 else round((now - before) / before * 100)


def _fmt(n: int) -> str:
    return f"{n:,}"


def _range(scope: str, key: str, today: str) -> dict:
    """The period asked for, cut at today, and the same stretch of the period before it."""
    if scope == "year":
        frm, last = f"{key}-01-01", f"{key}-12-31"
        to = min(last, today)
        py = f"{int(key) - 1:04d}"
        pf = f"{py}-01-01"
        pt = _same_day_in(f"{py}-{to[5:7]}", int(to[8:])) if to < last else f"{py}-12-31"
        label = key
    else:
        frm, last = f"{key}-01", _month_end(key)
        to = min(last, today)
        pm = _shift_month(key, -1)
        pf = f"{pm}-01"
        pt = _same_day_in(pm, int(to[8:])) if to < last else _month_end(pm)
        label = f"{MONTHS[int(key[5:7]) - 1]} {key[:4]}"
    return {"from": frm, "to": to, "last": last, "partial": to < last, "prevFrom": pf, "prevTo": pt, "label": label}


def _fifo(loans: list[dict], pays: list[dict], at: str) -> dict:
    """Payments clear a customer's oldest loans first. A loan is late once its own month has ended."""
    paid: dict[str, int] = {}
    for p in pays:
        if p["date"] <= at:
            k = p["who"].lower()
            paid[k] = paid.get(k, 0) + p["amount"]
    by: dict[str, dict] = {}
    for ln in sorted((x for x in loans if x["date"] <= at), key=lambda x: x["date"]):
        k = ln["who"].lower()
        by.setdefault(k, {"name": ln["who"], "open": []})["open"].append([ln["date"], ln["amount"]])
    this = int(at[:4]) * 12 + int(at[5:7])
    people, owed, late, buckets = [], 0, 0, {"onTime": 0, "late1": 0, "late2": 0}
    for k, p in by.items():
        pool = paid.get(k, 0)
        mine, mine_late, oldest = 0, 0, None
        for d, amt in p["open"]:
            use = min(amt, pool)
            pool -= use
            left = amt - use
            if left <= 0:
                continue
            mine += left
            oldest = oldest or d
            months_old = this - (int(d[:4]) * 12 + int(d[5:7]))
            if months_old <= 0:
                buckets["onTime"] += left
            else:
                mine_late += left
                buckets["late1" if months_old == 1 else "late2"] += left
        if mine > 0:
            people.append({"name": p["name"], "owed": mine, "late": mine_late, "since": oldest})
            owed += mine
            late += mine_late
    people.sort(key=lambda x: (-x["late"], -x["owed"]))
    return {"owed": owed, "late": late, "lateCount": sum(1 for p in people if p["late"] > 0), "people": people, "buckets": buckets}


def build(api: Api, body: dict) -> dict:
    db, s = api.db, api.settings()
    today = kigali_today(api.now())
    scope = "year" if body.get("scope") == "year" else "month"
    key = body.get("key") if isinstance(body.get("key"), str) else ""
    if scope == "month":
        key = key if re.fullmatch(r"\d{4}-(0[1-9]|1[0-2])", key) and key <= today[:7] else today[:7]
    else:
        key = key if re.fullmatch(r"\d{4}", key) and key <= today[:4] else today[:4]
    rg = _range(scope, key, today)
    frm, to = rg["from"], rg["to"]

    inc_rows = db.query(
        """select distinct on (date) date::text as date, amount from entries
            where type = 'income' and not voided order by date, created_at desc, seq desc""")
    income = {r["date"]: r["amount"] for r in inc_rows}
    live = db.query("select type, date::text as date, who, amount from entries where not voided and type <> 'income'")
    loans = [r for r in live if r["type"] == "loan"]
    pays = [r for r in live if r["type"] == "payment"]
    exps = [r for r in live if r["type"] == "expense"]

    def within(d: str, a: str, b: str) -> bool:
        return a <= d <= b

    def totals(a: str, b: str) -> dict:
        inc = sum(v for d, v in income.items() if within(d, a, b))
        ln = sum(r["amount"] for r in loans if within(r["date"], a, b))
        co = sum(r["amount"] for r in pays if within(r["date"], a, b))
        ex = sum(r["amount"] for r in exps if within(r["date"], a, b))
        return {"income": inc, "loans": ln, "collected": co, "expenses": ex, "net": inc - ln + co - ex}

    def cash_at(d: str) -> int:
        return (s["opening"] + sum(v for k, v in income.items() if k <= d) - sum(r["amount"] for r in loans if r["date"] <= d)
                + sum(r["amount"] for r in pays if r["date"] <= d) - sum(r["amount"] for r in exps if r["date"] <= d))

    t = totals(frm, to)
    prev_t = totals(rg["prevFrom"], rg["prevTo"])
    prev_has = prev_t["income"] > 0 or prev_t["expenses"] > 0 or prev_t["loans"] > 0
    span = _days(frm, to)
    entered = [d for d in span if d in income]
    missing = [d for d in span if d not in income]

    # trend: a point per day for a month, per month for a year
    if scope == "month":
        trend = [{"d": d, "income": income.get(d, 0), "expenses": sum(r["amount"] for r in exps if r["date"] == d),
                  "loans": sum(r["amount"] for r in loans if r["date"] == d)} for d in span]
    else:
        trend = []
        for m in range(1, int(to[5:7]) + 1):
            ym = f"{key}-{m:02d}"
            x = totals(f"{ym}-01", min(_month_end(ym), to))
            trend.append({"d": ym, "income": x["income"], "expenses": x["expenses"], "loans": x["loans"]})

    # best / weakest day, weekday pattern
    ranked = sorted(((d, income[d]) for d in entered if income[d] > 0), key=lambda x: x[1])
    best = {"date": ranked[-1][0], "income": ranked[-1][1]} if ranked else None
    worst = {"date": ranked[0][0], "income": ranked[0][1]} if ranked and len(ranked) > 1 else None
    wk = []
    for i in range(7):
        vals = [income[d] for d in entered if date.fromisoformat(d).weekday() == i and income[d] > 0]
        wk.append({"day": DAYS[i], "avg": round(sum(vals) / len(vals)) if vals else 0, "n": len(vals)})
    avg_day = round(sum(income[d] for d in entered if income[d] > 0) / len(ranked)) if ranked else 0

    # where the money went
    cats: dict[str, int] = {}
    for r in exps:
        if within(r["date"], frm, to):
            cats[r["who"] or "Other"] = cats.get(r["who"] or "Other", 0) + r["amount"]
    expense_by = [{"name": k, "amount": v, "share": round(v / t["expenses"] * 100) if t["expenses"] else 0}
                  for k, v in sorted(cats.items(), key=lambda x: -x[1])[:8]]

    # credit and who owes, loan by loan
    debt = _fifo(loans, pays, to)
    owed_start = sum(r["amount"] for r in loans if r["date"] < frm) - sum(r["amount"] for r in pays if r["date"] < frm)
    base = max(0, owed_start) + t["loans"]
    recovery = min(100, round(t["collected"] / base * 100)) if base > 0 else None
    credit_share = round(t["loans"] / t["income"] * 100) if t["income"] > 0 else None
    borrowers: dict[str, dict] = {}
    for r in loans:
        if within(r["date"], frm, to):
            b = borrowers.setdefault(r["who"], {"name": r["who"], "lent": 0, "paid": 0})
            b["lent"] += r["amount"]
    for r in pays:
        if within(r["date"], frm, to) and r["who"] in borrowers:
            borrowers[r["who"]]["paid"] += r["amount"]
    owe_now = {p["name"]: p for p in debt["people"]}
    top_borrowers = sorted(({**b, "owed": owe_now.get(b["name"], {}).get("owed", 0)} for b in borrowers.values()), key=lambda x: -x["lent"])[:5]

    # the verdict and the plain sentences behind it
    insights = []

    def add(tone: str, text: str) -> None:
        insights.append({"tone": tone, "text": text})

    ch = _pct(t["income"], prev_t["income"]) if prev_has else None
    if ch is not None:
        diff = t["income"] - prev_t["income"]
        add("good" if ch >= 0 else "warn", f"Income is {'up' if ch >= 0 else 'down'} {abs(ch)}% on the same stretch before ({'+' if diff >= 0 else '-'}{_fmt(abs(diff))} RWF).")
    if best:
        add("info", f"Best day was {DAYS[date.fromisoformat(best['date']).weekday()]} {int(best['date'][8:])} {MONTHS[int(best['date'][5:7]) - 1][:3]} with {_fmt(best['income'])} RWF.")
    top_wk = max(wk, key=lambda x: x["avg"])
    if top_wk["avg"] > 0 and top_wk["n"] >= 2:
        add("info", f"{top_wk['day']}s bring in the most: {_fmt(top_wk['avg'])} RWF on average.")
    if expense_by and t["expenses"] > 0:
        e0 = expense_by[0]
        add("info", f"{e0['name']} is the biggest cost: {_fmt(e0['amount'])} RWF, {e0['share']}% of all expenses.")
    if credit_share is not None and credit_share >= 30:
        add("warn", f"{credit_share}% of income went out on credit this period. Credit ties up cash until it is paid back.")
    if debt["late"] > 0:
        first = next((p for p in debt["people"] if p["late"] > 0), None)
        add("bad", f"{debt['lateCount']} customer{'s' if debt['lateCount'] != 1 else ''} owe{'' if debt['lateCount'] != 1 else 's'} {_fmt(debt['late'])} RWF from earlier months."
                   + (f" Biggest: {first['name']} ({_fmt(first['late'])})." if first else ""))
    elif debt["owed"] > 0:
        add("good", "Nothing is overdue: every unpaid loan is still inside the month it was taken.")
    if missing and to <= today:
        add("warn", f"Income was not entered for {len(missing)} day{'s' if len(missing) != 1 else ''}. Totals are understated until it is.")

    if t["net"] < 0:
        status, headline = "risk", "More went out than came in"
    elif debt["owed"] > 0 and debt["late"] / debt["owed"] > 0.3:
        status, headline = "watch", "Profitable, but collect the overdue debts"
    elif missing and len(missing) > max(2, len(span) // 4):
        status, headline = "watch", "Looks fine, but many days have no income entered"
    else:
        status, headline = "good", "The business is performing well"

    return {
        "scope": scope, "key": key, "label": rg["label"], "from": frm, "to": to, "partial": rg["partial"], "today": today,
        "canNext": (key < today[:7]) if scope == "month" else (key < today[:4]), "center": s["center"],
        "totals": t, "prev": prev_t if prev_has else None,
        "change": {"income": ch, "expenses": _pct(t["expenses"], prev_t["expenses"]) if prev_has else None,
                   "net": _pct(t["net"], prev_t["net"]) if prev_has and prev_t["net"] > 0 else None},
        "days": len(span), "daysEntered": len(entered), "missingDays": len(missing), "avgDay": avg_day,
        "best": best, "worst": worst, "weekdays": wk, "trend": trend,
        "expenseBy": expense_by, "creditShare": credit_share, "recovery": recovery,
        "cash": {"start": cash_at(add_day(frm, -1)), "end": cash_at(to)},
        "debt": {"owed": debt["owed"], "late": debt["late"], "lateCount": debt["lateCount"], "buckets": debt["buckets"], "people": debt["people"][:6], "count": len(debt["people"])},
        "borrowers": top_borrowers, "insights": insights, "status": status, "headline": headline,
    }
