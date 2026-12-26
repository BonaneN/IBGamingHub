import base64
import time
from datetime import datetime, timezone

import psycopg
import pytest

from ibg import users
from ibg.core import Api

SECRET = "test-secret-test-secret"
NOW = datetime(2026, 11, 30, 9, 0, tzinfo=timezone.utc).timestamp() * 1000


class Clock:
    def __init__(self, t=NOW):
        self.t = t

    def __call__(self):
        return self.t


@pytest.fixture()
def clock():
    return Clock()


@pytest.fixture()
def api(db, clock):
    users.add_user(db, "RWIGEMA", "admin")
    users.add_user(db, "IBRAH", "staff")
    users.set_pin(db, "RWIGEMA", "1234")
    users.set_pin(db, "IBRAH", "4321")
    db.query("insert into people (name, notes, created_by, created_at) values ('Patrick', '0788', 'x', 0)")
    return Api(db, SECRET, now=clock, delay_s=0)


def login(api, pin, ip="1.1.1.1"):
    return api.handle({"action": "login", "pin": pin}, ip)


def token(api, pin):
    return login(api, pin)[1]["token"]


def call(api, pin, action, **kw):
    return api.handle({"action": action, "token": token(api, pin), **kw}, "9.9.9.9")


def entry(i, **kw):
    return {"id": f"entry-{i:04d}", "type": "income", "date": "2026-11-30", "who": "", "amount": 20000, "note": "", **kw}


def test_login_gives_role_and_wrong_code_is_refused(api):
    s, b = login(api, "1234")
    assert s == 200 and b["user"] == "RWIGEMA" and b["role"] == "admin"
    assert login(api, "4321")[1]["role"] == "staff"
    s, b = login(api, "1111")
    assert s == 401 and "Wrong code" in b["error"]
    assert login(api, "12")[0] == 400


def test_throttle_per_ip_and_global(api):
    for _ in range(5):
        login(api, "1111", ip="2.2.2.2")
    s, b = login(api, "1234", ip="2.2.2.2")
    assert s == 429 and "Wait" in b["error"]
    assert login(api, "1234", ip="3.3.3.3")[0] == 200  # another place is fine
    for i in range(20):
        login(api, "1111", ip=f"7.7.7.{i}")
    assert login(api, "1234", ip="8.8.8.8")[0] == 429  # everyone is paused


def test_token_tamper_and_expiry(api, clock):
    t = token(api, "1234")
    assert api.handle({"action": "pull", "token": t})[0] == 200
    assert api.handle({"action": "pull", "token": t[:-2] + "xx"})[0] == 401
    assert api.handle({"action": "pull"})[0] == 401
    clock.t += 181 * 86400e3
    assert api.handle({"action": "pull", "token": t})[0] == 401


def test_add_is_idempotent_and_snapshot_shows_it(api):
    e = entry(1)
    s, b = call(api, "4321", "add", entry=e)
    assert s == 200 and len(b["entries"]) == 1 and b["role"] == "staff"
    s, b = call(api, "4321", "add", entry=e)
    assert len(b["entries"]) == 1


def test_rules(api):
    def err(**kw):
        s, b = call(api, "4321", "add", entry=entry(2, **kw))
        assert s == 400, b
        return b["error"]

    assert "future" in err(date="2026-12-05")
    assert "valid" in err(date="2026-02-31")
    assert "books start" in err(date="2026-10-31")
    assert "valid amount" in err(amount=-5)
    assert "valid amount" in err(amount=1.5)
    assert "more than 0" in err(type="loan", who="Patrick", amount=0)
    assert "registered" in err(type="loan", who="Nobody", amount=100)
    assert "category" in err(type="expense", who="Gold", amount=100)
    assert "only owes 0" in err(type="payment", who="Patrick", amount=100)


def test_payment_up_to_owed_and_names_are_canonical(api):
    call(api, "4321", "add", entry=entry(3, type="loan", who="patrick", amount=1000))
    s, b = call(api, "4321", "add", entry=entry(4, type="payment", who="PATRICK", amount=1000))
    assert s == 200 and {e["who"] for e in b["entries"]} == {"Patrick"}
    assert call(api, "4321", "add", entry=entry(5, type="payment", who="Patrick", amount=1))[0] == 400


def test_anyone_can_delete_an_entry_and_it_is_only_voided(api, db):
    call(api, "4321", "add", entry=entry(6, type="expense", who="Snacks", amount=500))
    s, b = call(api, "4321", "void", id="entry-0006")
    assert s == 200 and b["entries"] == []
    assert db.query("select voided, voided_by from entries")[0] == {"voided": True, "voided_by": "IBRAH"}
    assert call(api, "1234", "void", id="entry-0006")[0] == 200  # twice is fine


def test_a_wrong_credit_can_be_deleted_and_entered_again(api):
    call(api, "4321", "add", entry=entry(1, type="loan", who="Patrick", amount=10000))
    assert call(api, "4321", "void", id="entry-0001")[1]["entries"] == []
    s, b = call(api, "4321", "add", entry=entry(2, amount=10000))
    assert [e["type"] for e in b["entries"]] == ["income"]


def test_edit_replaces_an_entry_and_keeps_both_in_the_books(api, db):
    call(api, "4321", "add", entry=entry(1, amount=10000))
    s, b = call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=9000))
    assert s == 200 and [(e["id"], e["amount"]) for e in b["entries"]] == [("entry-0002", 9000)]
    rows = db.query("select id, voided, replaces from entries order by seq")
    assert rows == [{"id": "entry-0001", "voided": True, "replaces": None}, {"id": "entry-0002", "voided": False, "replaces": "entry-0001"}]
    assert call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=9000))[0] == 200  # a retry changes nothing
    assert len(db.query("select id from entries")) == 2


def test_edit_can_change_a_credit_into_income(api):
    call(api, "4321", "add", entry=entry(1, type="loan", who="Patrick", amount=10000))
    s, b = call(api, "4321", "edit", id="entry-0001", entry=entry(2, type="income", amount=10000))
    assert s == 200 and [(e["type"], e["who"]) for e in b["entries"]] == [("income", "")]


def test_edit_follows_the_same_rules_as_add(api):
    call(api, "4321", "add", entry=entry(1, amount=10000))
    assert call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=-5))[0] == 400
    assert call(api, "4321", "edit", id="entry-0001", entry=entry(3, type="loan", who="Nobody", amount=5))[0] == 400
    assert call(api, "4321", "edit", id="missing-0001", entry=entry(4))[0] == 404
    assert len(call(api, "4321", "pull")[1]["entries"]) == 1


def test_a_credit_with_payments_cannot_be_removed_or_cut_below_them(api):
    call(api, "4321", "add", entry=entry(1, type="loan", who="Patrick", amount=5000))
    call(api, "4321", "add", entry=entry(2, type="payment", who="Patrick", amount=3000))
    s, b = call(api, "4321", "void", id="entry-0001")
    assert s == 400 and "payments" in b["error"]
    assert call(api, "4321", "edit", id="entry-0001", entry=entry(5, type="loan", who="Patrick", amount=2000))[0] == 400
    assert call(api, "4321", "edit", id="entry-0001", entry=entry(6, type="loan", who="Patrick", amount=8000))[0] == 200
    assert call(api, "4321", "void", id="entry-0002")[0] == 200
    assert call(api, "4321", "void", id="entry-0006")[0] == 200
    assert [e["id"] for e in call(api, "1234", "pull")[1]["entries"]] == []


def test_every_change_is_logged_with_before_and_after(api, db):
    call(api, "4321", "add", entry=entry(1, amount=10000))
    call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=9000))
    call(api, "1234", "void", id="entry-0002")
    rows = db.query("select actor, action, summary, notify from activity order by id")
    assert [(r["actor"], r["action"], r["notify"]) for r in rows] == [("IBRAH", "add", False), ("IBRAH", "edit", True), ("RWIGEMA", "delete", True)]
    assert "10,000 RWF → 9,000 RWF" in rows[1]["summary"]


def test_database_never_deletes_or_edits(api, db):
    call(api, "4321", "add", entry=entry(7))
    with pytest.raises(psycopg.errors.Error, match="never deleted"):
        db.query("delete from entries")
    with pytest.raises(psycopg.errors.Error, match="cannot be edited"):
        db.query("update entries set amount = 1")
    assert db.query("select count(*)::int as n from entries")[0]["n"] == 1


def test_newest_income_for_a_day_counts(api, clock):
    call(api, "4321", "add", entry=entry(8, amount=10000))
    clock.t += 5000
    s, b = call(api, "4321", "add", entry=entry(9, amount=15000))
    assert [e["amount"] for e in b["entries"]] == [15000]


def test_people(api):
    assert call(api, "4321", "person_add", name="  Didier ", notes="0722")[0] == 200
    s, b = call(api, "4321", "person_add", name="didier")
    assert s == 400 and "already" in b["error"]
    s, b = call(api, "4321", "person_notes", name="Didier", notes="0788 000")
    assert {p["name"]: p["notes"] for p in b["people"]}["Didier"] == "0788 000"


def test_setup_with_a_code_chooses_your_own_symbols(api, db, clock):
    users.add_user(db, "NEWBIE", "staff")
    assert login(api, "2222")[0] == 401  # no pin yet, nobody can sign in as them
    code = users.invite(db, "NEWBIE", clock())
    s, b = api.handle({"action": "setup", "code": code, "pin": "3434"}, "5.5.5.5")
    assert s == 200 and b["user"] == "NEWBIE" and b["role"] == "staff"
    assert login(api, "3434")[1]["user"] == "NEWBIE"
    # the code works once
    assert api.handle({"action": "setup", "code": code, "pin": "3434"}, "5.5.5.5")[0] == 401


def test_setup_refuses_a_taken_combination_a_wrong_code_and_an_old_code(api, db, clock):
    users.add_user(db, "NEWBIE", "staff")
    code = users.invite(db, "NEWBIE", clock())
    s, b = api.handle({"action": "setup", "code": code, "pin": "1234"}, "5.5.5.5")
    assert s == 400 and "different" in b["error"]
    assert api.handle({"action": "setup", "code": "00000000", "pin": "3434"}, "5.5.5.5")[0] == 401
    clock.t += 8 * 86400e3
    assert api.handle({"action": "setup", "code": code, "pin": "3434"}, "5.5.5.5")[0] == 401
    assert api.handle({"action": "setup", "code": "abc", "pin": "3434"}, "5.5.5.5")[0] == 400


def test_a_forgotten_code_can_be_reset_by_a_new_invite(api, db, clock):
    code = users.invite(db, "IBRAH", clock())
    assert login(api, "4321")[0] == 200  # the old code keeps working until the new one is chosen
    assert api.handle({"action": "setup", "code": code, "pin": "1212"}, "6.6.6.6")[0] == 200
    assert login(api, "4321")[0] == 401 and login(api, "1212")[1]["user"] == "IBRAH"


def test_profiles_lists_the_two_people_owner_first(api):
    s, b = api.handle({"action": "profiles"})
    assert s == 200 and [p["name"] for p in b["profiles"]] == ["RWIGEMA", "IBRAH"]
    assert "role" not in b["profiles"][0]


def test_signing_in_as_a_profile_needs_that_profiles_own_pattern(api):
    assert api.handle({"action": "login", "name": "RWIGEMA", "pin": "1234"}, "1.1.1.1")[0] == 200
    s, b = api.handle({"action": "login", "name": "RWIGEMA", "pin": "4321"}, "1.1.1.1")  # IBRAH's pattern
    assert s == 401
    assert api.handle({"action": "login", "name": "IBRAH", "pin": "4321"}, "1.1.1.1")[1]["user"] == "IBRAH"


def test_setup_for_a_profile_only_takes_that_profiles_code(api, db, clock):
    code = users.invite(db, "IBRAH", clock())
    assert api.handle({"action": "setup", "name": "RWIGEMA", "code": code, "pin": "3434"}, "5.5.5.5")[0] == 401
    assert api.handle({"action": "setup", "name": "IBRAH", "code": code, "pin": "3434"}, "5.5.5.5")[0] == 200


JPEG = "data:image/jpeg;base64," + base64.b64encode(b"\xff\xd8\xff\xe0" + b"x" * 200).decode()


def test_profiles_carry_each_persons_avatar(api):
    assert [p["avatar"] for p in api.handle({"action": "profiles"})[1]["profiles"]] == [None, None]


def test_anyone_can_set_their_own_avatar_preset_or_photo(api):
    s, b = call(api, "4321", "set_avatar", avatar="p:5")
    assert s == 200 and {p["name"]: p["avatar"] for p in b["profiles"]} == {"RWIGEMA": None, "IBRAH": "p:5"}
    s, b = call(api, "1234", "set_avatar", avatar=JPEG)
    assert s == 200 and {p["name"]: p["avatar"] for p in b["profiles"]}["RWIGEMA"] == JPEG
    # changing one never touches the other
    assert {p["name"]: p["avatar"] for p in api.handle({"action": "profiles"})[1]["profiles"]}["IBRAH"] == "p:5"
    s, b = call(api, "4321", "set_avatar", avatar=None)
    assert s == 200 and {p["name"]: p["avatar"] for p in b["profiles"]}["IBRAH"] is None


@pytest.mark.parametrize("bad", ["p:12", "p:-1", "https://evil.example/x.png", "data:image/svg+xml;base64,PHN2Zz4=",
                                 "data:image/jpeg;base64,!!!notbase64", "data:image/jpeg;base64," + base64.b64encode(b"not a jpeg").decode(),
                                 "data:image/jpeg;base64," + "A" * 90000, 5])
def test_bad_avatars_are_refused(api, bad):
    s, b = call(api, "4321", "set_avatar", avatar=bad)
    assert s == 400 and b["code"] == "rule"
    assert api.handle({"action": "profiles"})[1]["profiles"][1]["avatar"] is None


def test_setting_an_avatar_needs_sign_in(api):
    s, b = api.handle({"action": "set_avatar", "avatar": "p:1"})
    assert s == 401
