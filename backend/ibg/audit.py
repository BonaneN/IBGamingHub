"""Plain-language wording for the activity log; used by the log, the dashboard and the emails."""
import json
from datetime import datetime, timedelta, timezone

TYPE_NAMES = {"income": "Income", "loan": "Credit (loan)", "payment": "Payment received", "expense": "Expense"}
KIGALI = timezone(timedelta(hours=2))


def snap(row: dict) -> str:
    return json.dumps({k: row[k] for k in ("type", "date", "who", "amount", "note")})


def rwf(n) -> str:
    return f"{int(n):,} RWF"


def label(e: dict) -> str:
    kind = TYPE_NAMES.get(e["type"], e["type"])
    return f"{kind} for {e['who']}" if e["type"] in ("loan", "payment") and e["who"] else (
        f"{kind}: {e['who']}" if e["type"] == "expense" and e["who"] else kind)


def summarize(action: str, actor: str, before: dict | None, after: dict | None) -> str:
    if action == "add":
        return f"{actor} added {label(after)} {rwf(after['amount'])} on {after['date']}"
    if action == "delete":
        return f"{actor} deleted {label(before)} {rwf(before['amount'])} from {before['date']}"
    parts = []
    if before["amount"] != after["amount"]:
        parts.append(f"amount {rwf(before['amount'])} → {rwf(after['amount'])}")
    for key, name in (("type", "kind"), ("who", "name"), ("date", "date"), ("note", "note")):
        if before[key] != after[key]:
            show = (lambda v: TYPE_NAMES.get(v, v)) if key == "type" else (lambda v: v or "(none)")
            parts.append(f"{name} {show(before[key])} → {show(after[key])}")
    return f"{actor} changed {label(before)}: " + ", ".join(parts)


def kigali(ms: float) -> str:
    return datetime.fromtimestamp(ms / 1000, KIGALI).strftime("%a %d %b %Y, %H:%M") + " (Kigali)"


def email_body(row: dict, site: str = "") -> str:
    before = json.loads(row["before"]) if row.get("before") else None
    after = json.loads(row["after"]) if row.get("after") else None
    verb = {"add": "added an entry", "edit": "changed an entry", "delete": "deleted an entry"}[row["action"]]
    lines = [f"{row['actor']} {verb}", f"When: {kigali(row['at'])}", ""]
    if before:
        lines.append(f"Before: {label(before)}, {rwf(before['amount'])}, {before['date']}" + (f", note: {before['note']}" if before["note"] else ""))
    if after:
        lines.append(f"After:  {label(after)}, {rwf(after['amount'])}, {after['date']}" + (f", note: {after['note']}" if after["note"] else ""))
    if before and after and before["amount"] != after["amount"]:
        d = after["amount"] - before["amount"]
        lines += ["", f"Amount changed by {'+' if d > 0 else '-'}{rwf(abs(d))}"]
    if site:
        lines += ["", f"Full log: {site.rstrip('/')}/admin/"]
    lines += ["", "Nothing is ever erased: the old figure stays in the books, marked as replaced."]
    return "\n".join(lines)
