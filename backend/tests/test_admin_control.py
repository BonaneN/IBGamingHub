import pytest

from ibg import users
from ibg.core import Api

from test_core import SECRET, call, clock, entry  # noqa: F401


@pytest.fixture()
def api(db, clock):
    users.add_user(db, "RWIGEMA", "admin")
    users.add_user(db, "IBRAH", "staff")
    users.set_pin(db, "RWIGEMA", "1234")
    users.set_pin(db, "IBRAH", "4321")
    db.query("insert into people (name, notes, created_by, created_at) values ('Patrick', '0788', 'x', 0)")
    return Api(db, SECRET, now=clock, delay_s=0)


def login(api, pin, **kw):
    return api.handle({"action": "login", "pin": pin, **kw}, "7.7.7.7")[1]


def owner_token(api):
    t = login(api, "1234")["token"]
    return api.handle({"action": "admin_set_pin", "token": t, "pin": "2222"}, "7.7.7.7")[1]["adminToken"]


def adm(api, tok, action, **kw):
    from ibg import admin
    return admin.handle(api, {"action": action, "token": tok, **kw})


def test_the_admin_pattern_is_separate_from_the_sign_in_pattern(api):
    t = login(api, "1234")["token"]
    s, b = api.handle({"action": "admin_status", "token": t}, "7.7.7.7")
    assert b["hasPattern"] is False
    assert api.handle({"action": "admin_login", "pin": "1234"}, "7.7.7.7")[0] == 400  # not set up yet
    assert api.handle({"action": "admin_set_pin", "token": t, "pin": "1234"}, "7.7.7.7")[0] == 400  # same as sign-in
    assert api.handle({"action": "admin_set_pin", "token": t, "pin": "2222"}, "7.7.7.7")[0] == 200
    assert api.handle({"action": "admin_login", "pin": "1234"}, "7.7.7.7")[0] == 401  # the sign-in pattern does not open it
    s, b = api.handle({"action": "admin_login", "pin": "2222"}, "7.7.7.7")
    assert s == 200 and b["user"] == "RWIGEMA"
    assert adm(api, b["adminToken"], "dashboard")[0] == 200


def test_only_the_owner_can_set_or_use_an_admin_pattern(api):
    staff = login(api, "4321")["token"]
    assert api.handle({"action": "admin_set_pin", "token": staff, "pin": "2222"}, "7.7.7.7")[0] == 403
    assert api.handle({"action": "admin_status", "token": staff}, "7.7.7.7")[0] == 403
    owner_token(api)
    assert api.handle({"action": "admin_login", "pin": "2222", "token": staff}, "7.7.7.7")[0] == 401  # tied to the signed-in person


def test_changing_the_admin_pattern_needs_the_current_one(api):
    owner_token(api)
    t = login(api, "1234")["token"]
    assert api.handle({"action": "admin_set_pin", "token": t, "pin": "3333"}, "7.7.7.7")[0] == 401
    assert api.handle({"action": "admin_set_pin", "token": t, "pin": "3333", "current": "2222"}, "7.7.7.7")[0] == 200
    assert api.handle({"action": "admin_login", "pin": "2222"}, "7.7.7.7")[0] == 401
    assert api.handle({"action": "admin_login", "pin": "3333"}, "7.7.7.7")[0] == 200


def test_wrong_admin_patterns_lock_that_address(api):
    owner_token(api)
    for _ in range(5):
        assert api.handle({"action": "admin_login", "pin": "4444"}, "8.8.8.8")[0] == 401
    assert api.handle({"action": "admin_login", "pin": "2222"}, "8.8.8.8")[0] == 429


def test_a_normal_token_and_an_admin_token_never_stand_in_for_each_other(api):
    normal = login(api, "1234")["token"]
    admin_t = owner_token(api)
    assert api.handle({"action": "pull", "token": admin_t}, "7.7.7.7")[0] == 401
    assert adm(api, normal, "dashboard")[0] == 401


def test_dashboard_matches_the_books(api):
    for i, (typ, who, amt) in enumerate([("income", "", 50000), ("loan", "Patrick", 10000), ("payment", "Patrick", 4000), ("expense", "Snacks", 6000)], 1):
        assert call(api, "4321", "add", entry=entry(i, type=typ, who=who, amount=amt))[0] == 200
    s, b = adm(api, owner_token(api), "dashboard")
    assert b["balance"] == {"total": 50000 - 6000, "cash": 50000 - 10000 + 4000 - 6000, "owed": 6000, "opening": 0}
    assert b["month"]["net"] == 50000 - 10000 + 4000 - 6000 and b["owing"] == [{"name": "Patrick", "owed": 6000}]
    assert b["categories"] == [{"name": "Snacks", "amount": 6000}] and len(b["series"]) == 30


def test_the_owner_can_edit_delete_and_restore_any_entry_from_the_dashboard(api):
    t = owner_token(api)
    call(api, "4321", "add", entry=entry(1, amount=10000))
    assert adm(api, t, "entry_edit", id="entry-0001", entry=entry(2, amount=9000))[0] == 200
    assert adm(api, t, "entry_void", id="entry-0002")[0] == 200
    s, b = adm(api, t, "entries", status="void")
    assert s == 200 and b["total"] == 2
    assert adm(api, t, "entry_restore", id="entry-0002", newId="entry-0003")[0] == 200
    s, b = adm(api, t, "entries", status="live")
    assert [(e["id"], e["amount"]) for e in b["items"]] == [("entry-0003", 9000)]
    s, b = adm(api, t, "entries", q="9000", status="all")
    assert b["total"] == 2
    s, b = adm(api, t, "activity")
    assert [i["actor"] for i in b["items"]][:2] == ["RWIGEMA", "RWIGEMA"]


def test_settings_validate_and_are_logged(api):
    t = owner_token(api)
    assert adm(api, t, "settings_save", opening=-5)[0] == 400
    assert adm(api, t, "settings_save", categories=[])[0] == 400
    s, b = adm(api, t, "settings_save", center="IB Hub", opening=5000, categories=["Rent", "rent", " Power "])
    assert s == 200 and b["settings"]["categories"] == ["Rent", "Power"]
    assert api.settings()["opening"] == 5000 and api.settings()["center"] == "IB Hub"
    assert call(api, "4321", "add", entry=entry(1, type="expense", who="power", amount=100))[0] == 200
    s, b = adm(api, t, "activity", kind="admin")
    assert b["total"] >= 1 and "settings" in b["items"][0]["summary"]


def test_team_people_and_setup_codes(api):
    t = owner_token(api)
    s, b = adm(api, t, "team")
    assert [(u["name"], u["ready"], u["adminPattern"]) for u in b["items"]] == [("RWIGEMA", True, True), ("IBRAH", True, False)]
    s, b = adm(api, t, "user_invite", name="IBRAH")
    assert s == 200 and len(b["code"]) == 8 and [u["invited"] for u in b["items"]] == [False, True]
    assert api.handle({"action": "setup", "code": b["code"], "pin": "1111", "name": "IBRAH"}, "7.7.7.7")[0] == 200
    assert adm(api, t, "user_invite", name="Nobody")[0] == 404
    s, b = adm(api, t, "person_add", name="Didier", notes="0722")
    assert [p["name"] for p in b["items"]] == ["Didier", "Patrick"]
    assert adm(api, t, "person_notes", name="Didier", notes="0788")[1]["items"][0]["notes"] == "0788"


def test_business_report_compares_months_and_ages_each_loan_on_its_own(api, clock):
    from datetime import datetime, timezone
    clock.t = datetime(2026, 12, 20, 9, 0, tzinfo=timezone.utc).timestamp() * 1000
    rows = [
        ("income", "", 40000, "2026-11-10"), ("income", "", 60000, "2026-12-01"), ("income", "", 80000, "2026-12-02"),
        ("loan", "Patrick", 10000, "2026-11-12"), ("loan", "Patrick", 30000, "2026-12-02"),
        ("payment", "Patrick", 4000, "2026-12-03"), ("expense", "Rent", 20000, "2026-12-01"),
    ]
    for i, (typ, who, amt, day) in enumerate(rows, 1):
        assert call(api, "4321", "add", entry=entry(i, type=typ, who=who, amount=amt, date=day))[0] == 200
    tok = owner_token(api)
    s, b = adm(api, tok, "report", scope="month", key="2026-12")
    assert s == 200 and b["label"] == "December 2026"
    assert b["totals"] == {"income": 140000, "loans": 30000, "collected": 4000, "expenses": 20000, "net": 94000}
    assert b["prev"]["income"] == 40000 and b["change"]["income"] == 250
    assert b["best"] == {"date": "2026-12-02", "income": 80000}
    # payments clear the oldest loan first: 10,000 - 4,000 is still late, the December loan is not
    assert b["debt"]["owed"] == 36000 and b["debt"]["late"] == 6000 and b["debt"]["lateCount"] == 1
    assert b["debt"]["buckets"] == {"onTime": 30000, "late1": 6000, "late2": 0}
    assert b["expenseBy"] == [{"name": "Rent", "amount": 20000, "share": 100}]
    assert any(i["tone"] == "bad" and "Patrick" in i["text"] for i in b["insights"])
    s, y = adm(api, tok, "report", scope="year", key="2026")
    assert y["totals"]["income"] == 180000 and [p["d"] for p in y["trend"]][-2:] == ["2026-11", "2026-12"]
    s, odd = adm(api, tok, "report", scope="month", key="not-a-month")
    assert s == 200 and odd["scope"] == "month"
