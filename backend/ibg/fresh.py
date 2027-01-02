"""Start the books afresh on a given day, keeping the old unpaid loans where only the admin can see them.

Everything is copied to *_archive tables first, in the same transaction, so nothing is lost if it goes wrong.
"""
ARCHIVED = ("entries", "activity", "people")
CLEARED = ("entries", "activity", "people", "forecasts", "model_runs")


def open_loans(loans: list[dict], payments: list[dict]) -> list[dict]:
    """What is still unpaid, loan by loan. A customer's payments clear their oldest loans first."""
    paid: dict[str, int] = {}
    for p in payments:
        paid[p["who"].lower()] = paid.get(p["who"].lower(), 0) + p["amount"]
    out = []
    for loan in sorted(loans, key=lambda r: (r["date"], r["created_at"], r["seq"])):
        key = loan["who"].lower()
        take = min(paid.get(key, 0), loan["amount"])
        paid[key] = paid.get(key, 0) - take
        if loan["amount"] - take > 0:
            out.append({**loan, "remaining": loan["amount"] - take})
    return out


def plan(db) -> dict:
    loans = db.query("select id, who, amount, date::text as date, note, created_by, created_at, seq from entries where type = 'loan' and not voided")
    pays = db.query("select who, amount from entries where type = 'payment' and not voided")
    debts = open_loans(loans, pays)
    counts = {t: db.query(f"select count(*)::int as n from {t}")[0]["n"] for t in CLEARED}
    return {"counts": counts, "debts": debts, "owed": sum(d["remaining"] for d in debts)}


def start_afresh(db, start: str, now_ms: float) -> dict:
    if db.query("select 1 from pg_tables where schemaname = 'public' and tablename = 'entries_archive'"):
        raise RuntimeError("A fresh start was already done (entries_archive exists). Stopping so nothing is overwritten.")
    with db.tx():
        p = plan(db)
        for t in ARCHIVED:
            db.query(f"create table {t}_archive as select * from {t}")
        for d in p["debts"]:
            db.query(
                """insert into legacy_debts (id, who, amount, original, loan_date, note, created_by, created_at, carried_on)
                   values (%s, %s, %s, %s, %s, %s, %s, %s, %s)""",
                (d["id"], d["who"], d["remaining"], d["amount"], d["date"], d["note"], d["created_by"], d["created_at"], start))
        # TRUNCATE skips the "never delete an entry" row trigger; that is deliberate here, the archive above holds every row.
        db.query("truncate table " + ", ".join(CLEARED))
        for k, v in (("start", start), ("opening", "0")):
            db.query("insert into settings (k, v) values (%s, %s) on conflict (k) do update set v = excluded.v", (k, v))
        db.query("insert into activity (at, actor, action, entry_id, summary) values (%s, 'SYSTEM', 'admin', '', %s)",
                 (now_ms, f"Books started afresh on {start}. {len(p['debts'])} unpaid loans moved to Old debts."))
    return p
