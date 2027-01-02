import pytest

from ibg import fresh
from ibg.core import Api

from test_admin_control import adm, api, login, owner_token  # noqa: F401
from test_core import call, clock, entry  # noqa: F401


def seed(api, clock):
    from datetime import datetime, timezone
    clock.t = datetime(2026, 12, 20, 9, 0, tzinfo=timezone.utc).timestamp() * 1000
    api.db.query("insert into people (name, notes, created_by, created_at) values ('Didier', '', 'x', 0)")
    rows = [
        ("income", "", 50000, "2026-12-01"), ("income", "", 70000, "2026-12-02"),
        ("loan", "Patrick", 10000, "2026-12-03"), ("loan", "Patrick", 30000, "2026-12-05"), ("payment", "Patrick", 15000, "2026-12-06"),
        ("loan", "Didier", 8000, "2026-12-07"), ("payment", "Didier", 8000, "2026-12-08"), ("expense", "Rent", 20000, "2026-12-09"),
    ]
    for i, (typ, who, amt, day) in enumerate(rows, 1):
        assert call(api, "4321", "add", entry=entry(i, type=typ, who=who, amount=amt, date=day))[0] == 200


def test_a_fresh_start_clears_the_books_and_keeps_only_unpaid_loans_for_the_admin(api, clock):
    seed(api, clock)
    p = fresh.plan(api.db)
    assert p["owed"] == 25000 and [(d["who"], d["remaining"]) for d in p["debts"]] == [("Patrick", 25000)]  # 15,000 clears the oldest loan first
    fresh.start_afresh(api.db, "2027-01-01", clock.t)
    assert api.db.query("select count(*)::int n from entries")[0]["n"] == 0
    assert api.db.query("select count(*)::int n from entries_archive")[0]["n"] == 8  # nothing lost
    assert api.db.query("select count(*)::int n from people")[0]["n"] == 0
    # the app starts empty and refuses days before the new start
    clock.t = 1798848000000  # 2027-01-02
    s, snap = call(api, "4321", "pull")
    assert snap["entries"] == [] and snap["people"] == [] and snap["start"] == "2027-01-01" and snap["opening"] == 0
    assert call(api, "4321", "add", entry=entry(99, type="income", amount=1000, date="2026-12-31"))[0] == 400
    assert call(api, "4321", "add", entry=entry(100, type="income", amount=1000, date="2027-01-01"))[0] == 200
    # only the admin sees the old debts, with who entered them and when
    tok = owner_token(api)
    s, b = adm(api, tok, "legacy")
    assert b["total"] == 25000 and b["count"] == 1 and b["people"][0]["name"] == "Patrick"
    item = b["people"][0]["items"][0]
    assert item == {"id": item["id"], "amount": 25000 - 0, "original": 30000, "date": "2026-12-05", "note": "", "enteredBy": "IBRAH", "enteredAt": item["enteredAt"]}
    assert item["amount"] == 25000 and item["enteredAt"] > 0
    staff = login(api, "4321")["token"]
    assert api.handle({"action": "legacy", "token": staff}, "7.7.7.7")[0] in (400, 401, 403)
    # the admin dashboard starts afresh too
    assert adm(api, tok, "dashboard")[1]["balance"]["owed"] == 0


def test_deleting_an_old_debt_is_logged_and_a_second_fresh_start_is_refused(api, clock):
    seed(api, clock)
    fresh.start_afresh(api.db, "2027-01-01", clock.t)
    tok = owner_token(api)
    debt = adm(api, tok, "legacy")[1]["people"][0]["items"][0]["id"]
    s, b = adm(api, tok, "legacy_delete", id=debt)
    assert s == 200 and b["total"] == 0 and b["people"] == []
    assert adm(api, tok, "legacy_delete", id=debt)[0] == 404
    assert adm(api, tok, "legacy_delete")[0] == 400
    assert any("deleted 1 old debt of Patrick" in r["summary"] for r in api.db.query("select summary from activity"))
    with pytest.raises(RuntimeError):
        fresh.start_afresh(api.db, "2027-01-01", clock.t)
    assert api.db.query("select count(*)::int n from entries_archive")[0]["n"] == 8
