import random
from datetime import datetime, timezone

import pytest

from ibg import admin, users
from ibg import forecast as fc
from ibg.core import Api, hash_secret

SECRET = "test-secret-test-secret"


def ms(day: str, hour=19) -> float:
    return datetime.fromisoformat(f"{day}T{hour:02d}:00:00+00:00").timestamp() * 1000


def seed_income(db, first: str, days: int, seed=1):
    """Believable daily income: busy weekends, quiet midweek, some noise."""
    rnd = random.Random(seed)
    base = {0: 30, 1: 15, 2: 15, 3: 18, 4: 22, 5: 40, 6: 50}
    day = first
    for i in range(days):
        wd = (fc.d(day).weekday() + 1) % 7
        amount = int(base[wd] * 1000 * rnd.uniform(0.85, 1.15))
        db.query("insert into entries (id, type, date, who, amount, created_by, created_at) values (%s, 'income', %s, '', %s, 'IBRAH', %s)",
                 (f"seed-{day}", day, amount, ms(day)))
        day = fc.plus(day, 1)
    return fc.plus(day, -1)


@pytest.fixture()
def world(db):
    users.add_user(db, "RWIGEMA", "admin")
    users.add_user(db, "IBRAH", "staff")
    users.set_pin(db, "RWIGEMA", "1234")
    users.set_pin(db, "IBRAH", "4321")
    t = {"now": ms("2026-11-10")}
    api = Api(db, SECRET, now=lambda: t["now"], delay_s=0)
    return api, t


def tok(api, pin):
    """The owner's admin token (opened with the admin pattern 2222); anyone else only has a normal one."""
    if pin == "1234":
        r = api.handle({"action": "login", "pin": pin}, "1.1.1.1")[1]
        api.db.query("update users set admin_salt = 's', admin_hash = %s where name = 'RWIGEMA'", (hash_secret("2222", "s"),))
        return api.handle({"action": "admin_login", "pin": "2222", "token": r["token"]}, "1.1.1.1")[1]["adminToken"]
    return api.handle({"action": "login", "pin": pin}, "1.1.1.1")[1]["token"]


def adm(api, pin, action, **kw):
    return admin.handle(api, {"action": action, "token": tok(api, pin), **kw})


def test_only_the_owner_gets_in(world):
    api, _ = world
    assert adm(api, "4321", "overview")[0] == 401
    assert admin.handle(api, {"action": "overview"})[0] == 401
    assert adm(api, "1234", "overview")[0] == 200


def test_collecting_then_learning_then_ready(world, db):
    api, t = world
    last = seed_income(db, "2026-11-01", 10)
    t["now"] = ms(last)
    s, b = adm(api, "1234", "overview")
    assert b["stage"] == "collecting" and b["data"]["incomeDays"] == 10 and "11 more days" in b["message"]
    assert b["upcoming"] == [] and b["month"]["locked"] is True

    # more data: 30 days from Nov 1 .. Nov 30 is "learning" or better
    db.query("alter table entries disable trigger entries_block_delete")
    db.query("delete from entries")
    db.query("alter table entries enable trigger entries_block_delete")
    last = seed_income(db, "2026-11-01", 25)
    t["now"] = ms(last)
    b = adm(api, "1234", "overview")[1]
    assert b["stage"] == "learning" and len(b["upcoming"]) == 7 and b["month"]["locked"] is True

    db.query("alter table entries disable trigger entries_block_delete")
    db.query("delete from entries")
    db.query("alter table entries enable trigger entries_block_delete")
    last = seed_income(db, "2026-11-01", 80)
    t["now"] = ms(last)
    b = adm(api, "1234", "overview")[1]
    assert b["stage"] == "daily_ready", b["accuracy"]
    assert b["accuracy"]["value"] > 0.75 and b["accuracy"]["basis"] == "backtest"
    assert len(b["backtest"]) == 30 and b["month"]["locked"] is False
    assert b["month"]["expected"] >= b["month"]["soFar"]


def test_training_stores_predictions_and_they_are_scored_later(world, db):
    api, t = world
    last = seed_income(db, "2026-11-01", 60)  # to 2026-12-30
    t["now"] = ms(last)
    r = adm(api, "1234", "train")[1]
    assert r["ok"]
    rows = db.query("select target, made_on::text as made_on from forecasts where kind = 'day' order by target")
    assert len(rows) == 7 and rows[0]["target"] == fc.plus(last, 1) and rows[0]["made_on"] == last
    runs = db.query("select * from model_runs")
    assert len(runs) == 1 and runs[0]["trained_days"] == 60
    adm(api, "1234", "train")  # twice in a day replaces, never doubles
    assert db.query("select count(*)::int as n from forecasts where kind = 'day'")[0]["n"] == 7

    # next day: income arrives, yesterday's "tomorrow" prediction is now scored against it
    nxt = fc.plus(last, 1)
    db.query("insert into entries (id, type, date, who, amount, created_by, created_at) values ('real-1', 'income', %s, '', 40000, 'IBRAH', %s)", (nxt, ms(nxt)))
    t["now"] = ms(nxt)
    b = adm(api, "1234", "overview")[1]
    assert b["accuracy"]["liveDays"] == 1 and b["live"][0]["date"] == nxt and b["live"][0]["actual"] == 40000


def test_monthly_gate_and_outlook_with_recurring_costs(world, db):
    api, t = world
    last = seed_income(db, "2026-09-01", 100)  # to 2026-12-09
    t["now"] = ms(last)
    for who, amt, day in [("Snacks", 8000, "2026-10-05"), ("Snacks", 12000, "2026-11-05"), ("Rent", 300000, "2026-11-01")]:
        db.query("insert into entries (id, type, date, who, amount, created_by, created_at) values (%s, 'expense', %s, %s, %s, 'IBRAH', %s)",
                 (f"exp-{who}-{day}", day, who, amt, ms(day)))
    s, b = adm(api, "1234", "recurring_add", name="Rent", amount=300000, day=1)
    assert s == 200 and b["recurring"][0]["name"] == "Rent"
    month = adm(api, "1234", "overview")[1]["month"]
    assert month["locked"] is False
    assert month["recurringTotal"] == 300000
    assert month["usualOtherExpenses"] == 10000  # Rent is recurring, so only Snacks counts: (8000 + 12000) / 2
    assert month["expectedNet"] == month["expected"] - 300000 - 10000
    assert adm(api, "1234", "recurring_add", name="x", amount=5, day=1)[0] == 400
    assert adm(api, "1234", "recurring_add", name="Rent", amount=5, day=30)[0] == 400
    stopped = adm(api, "1234", "recurring_stop", id=b["recurring"][0]["id"])[1]
    assert stopped["recurring"][0]["active"] is False
    assert adm(api, "1234", "overview")[1]["month"]["recurringTotal"] == 0


def test_export_has_everything_including_voided(world, db):
    api, t = world
    seed_income(db, "2026-11-01", 2)
    db.query("update entries set voided = true where id = 'seed-2026-11-02'")
    out = adm(api, "1234", "export")[1]["csv"].strip().splitlines()
    assert out[0].startswith("date,type") and len(out) == 3 and out[2].endswith("yes")


def test_model_beats_a_blind_average_on_weekly_patterns(db):
    inc = {}
    rnd = random.Random(3)
    base = {0: 30, 1: 15, 2: 15, 3: 18, 4: 22, 5: 40, 6: 50}
    day = "2026-08-01"
    for _ in range(100):
        inc[day] = int(base[(fc.d(day).weekday() + 1) % 7] * 1000 * rnd.uniform(0.9, 1.1))
        day = fc.plus(day, 1)
    pairs = fc.backtest_days(inc, 30)
    model_acc = fc.accuracy([(p["predicted"], p["actual"]) for p in pairs])
    mean = sum(inc.values()) / len(inc)
    blind_acc = fc.accuracy([(round(mean), p["actual"]) for p in pairs])
    assert model_acc > blind_acc + 0.1
