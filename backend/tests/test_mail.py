import pytest

from ibg import admin, users
from ibg.core import Api
from ibg.mailer import SUBJECT, Mailer

from test_core import SECRET, call, clock, entry  # noqa: F401


class FakeSmtp:
    def __init__(self):
        self.sent, self.down = [], False

    def __call__(self):
        return self

    def __enter__(self):
        if self.down:
            raise ConnectionError("smtp is down")
        return self

    def __exit__(self, *a):
        return False

    def send_message(self, msg):
        self.sent.append(msg)


@pytest.fixture()
def smtp():
    return FakeSmtp()


@pytest.fixture()
def api(db, clock, smtp):
    users.add_user(db, "RWIGEMA", "admin")
    users.add_user(db, "IBRAH", "staff")
    users.set_pin(db, "RWIGEMA", "1234")
    users.set_pin(db, "IBRAH", "4321")
    db.query("insert into people (name, notes, created_by, created_at) values ('Patrick', '', 'x', 0)")
    mailer = Mailer("smtp.example", 465, "sender@example.com", "pw", "owner@example.com", "https://hub.example", smtp=smtp)
    return Api(db, SECRET, now=clock, delay_s=0, mailer=mailer)


def test_an_amount_change_is_emailed_with_before_and_after(api, smtp):
    call(api, "4321", "add", entry=entry(1, amount=10000))
    assert smtp.sent == []  # plain adds are not emailed
    call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=9000))
    (m,) = smtp.sent
    assert m["Subject"] == SUBJECT and m["To"] == "owner@example.com"
    body = m.get_content()
    assert "IBRAH changed an entry" in body and "10,000 RWF" in body and "9,000 RWF" in body and "-1,000 RWF" in body
    assert "https://hub.example/admin/" in body


def test_every_email_replies_to_the_one_before_so_they_form_one_thread(api, smtp):
    call(api, "4321", "add", entry=entry(1, amount=10000))
    call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=9000))
    call(api, "4321", "edit", id="entry-0002", entry=entry(3, amount=8000))
    call(api, "1234", "void", id="entry-0003")
    a, b, c = smtp.sent
    assert "In-Reply-To" not in a
    assert b["In-Reply-To"] == a["Message-ID"] and b["References"] == a["Message-ID"]
    assert c["In-Reply-To"] == b["Message-ID"] and c["References"] == f"{a['Message-ID']} {b['Message-ID']}"
    assert {m["Subject"] for m in smtp.sent} == {SUBJECT}
    assert len({m["Message-ID"] for m in smtp.sent}) == 3


def test_a_failed_email_never_blocks_the_change_and_is_sent_later_in_order(api, db, smtp):
    call(api, "4321", "add", entry=entry(1, amount=10000))
    smtp.down = True
    s, b = call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=9000))
    assert s == 200 and b["entries"][0]["amount"] == 9000
    row = db.query("select emailed, email_error from activity where action = 'edit'")[0]
    assert row["emailed"] is False and "down" in row["email_error"]
    call(api, "4321", "edit", id="entry-0002", entry=entry(3, amount=8000))
    assert smtp.sent == []
    smtp.down = False
    r = admin.handle(api, {"action": "resend", "token": api.make_token("RWIGEMA", admin=True)})[1]
    assert r["sent"] == 2 and r["mail"]["pending"] == 0
    assert "9,000" in smtp.sent[0].get_content() and "8,000" in smtp.sent[1].get_content()
    assert smtp.sent[1]["In-Reply-To"] == smtp.sent[0]["Message-ID"]


def test_adds_are_emailed_only_when_asked(api, smtp):
    api.notify_adds = True
    call(api, "4321", "add", entry=entry(1, amount=10000))
    assert len(smtp.sent) == 1 and "added an entry" in smtp.sent[0].get_content()


def test_without_mail_settings_changes_are_still_logged(api, db):
    api.mailer = None
    call(api, "4321", "add", entry=entry(1, amount=10000))
    call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=9000))
    r = admin.handle(api, {"action": "activity", "token": api.make_token("RWIGEMA", admin=True)})[1]
    assert r["mail"] == {"configured": False, "pending": 1} and r["total"] == 2


def test_activity_is_owner_only_and_filterable(api):
    call(api, "4321", "add", entry=entry(1, amount=10000))
    call(api, "4321", "edit", id="entry-0001", entry=entry(2, amount=9000))
    call(api, "4321", "edit", id="entry-0002", entry=entry(3, amount=9000, note="x"))
    assert admin.handle(api, {"action": "activity", "token": api.make_token("IBRAH", admin=True)})[0] == 401
    owner = api.make_token("RWIGEMA", admin=True)
    r = admin.handle(api, {"action": "activity", "token": owner})[1]
    assert r["total"] == 3 and r["items"][0]["action"] == "edit" and r["actors"] == ["IBRAH"]
    r = admin.handle(api, {"action": "activity", "token": owner, "amountChanged": True})[1]
    assert r["total"] == 1 and r["items"][0]["before"]["amount"] == 10000 and r["items"][0]["after"]["amount"] == 9000


def test_from_env_needs_all_three_settings(monkeypatch):
    for k in ("SMTP_USER", "SMTP_PASSWORD", "OWNER_EMAIL"):
        monkeypatch.delenv(k, raising=False)
    assert Mailer.from_env() is None
    monkeypatch.setenv("SMTP_USER", "a@gmail.com")
    monkeypatch.setenv("SMTP_PASSWORD", "abcd efgh ijkl mnop")
    assert Mailer.from_env() is None
    monkeypatch.setenv("OWNER_EMAIL", "me@example.com")
    m = Mailer.from_env()
    assert m.password == "abcdefghijklmnop" and m.host == "smtp.gmail.com"


def test_test_email_checks_the_connection_without_touching_the_log_or_thread(api, db, smtp):
    tok = api.make_token("RWIGEMA", admin=True)
    r = admin.handle(api, {"action": "mail_test", "token": tok})[1]
    assert r["ok"] and r["mail"] == {"configured": True, "to": "o\u2022\u2022\u2022@example.com", "from": "s\u2022\u2022\u2022@example.com"}
    assert len(smtp.sent) == 1 and smtp.sent[0]["Subject"] == "IB Hub test email" and smtp.sent[0]["In-Reply-To"] is None
    assert db.query("select count(*)::int as n from activity")[0]["n"] == 0
    smtp.down = True
    bad = admin.handle(api, {"action": "mail_test", "token": tok})[1]
    assert not bad["ok"] and "Could not reach" in bad["error"]
    assert admin.handle(api, {"action": "settings", "token": tok})[1]["mail"]["configured"] is True


def test_test_email_says_so_when_mail_is_not_set_up(api):
    api.mailer = None
    r = admin.handle(api, {"action": "mail_test", "token": api.make_token("RWIGEMA", admin=True)})
    assert not r[1]["ok"] and "not set up" in r[1]["error"]
