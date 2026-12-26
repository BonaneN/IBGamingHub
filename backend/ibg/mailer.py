"""Emails to the owner about changes. Every message replies to the one before, so they gather in a single thread."""
import os
import smtplib
import ssl
from email.message import EmailMessage

from . import audit

SUBJECT = "IB Hub activity log"
LOCK = 7_310_001  # postgres advisory lock so two requests never send the same email twice


class Mailer:
    def __init__(self, host: str, port: int, user: str, password: str, to: str, site: str = "", smtp=None):
        self.host, self.port, self.user, self.password, self.to, self.site = host, port, user, password, to, site
        self.smtp = smtp  # tests give a fake connection factory

    @classmethod
    def from_env(cls):
        user, pw, to = (os.environ.get(k, "").strip() for k in ("SMTP_USER", "SMTP_PASSWORD", "OWNER_EMAIL"))
        if not (user and pw and to):
            return None
        return cls(os.environ.get("SMTP_HOST", "smtp.gmail.com"), int(os.environ.get("SMTP_PORT", "465")), user, pw.replace(" ", ""),
                   to, os.environ.get("SITE_URL", ""))

    def message_id(self, activity_id: int) -> str:
        domain = self.user.split("@")[-1] or "ibg.local"
        return f"<ibg-activity-{activity_id}@{domain}>"

    def build(self, row: dict, root: str | None, last: str | None) -> EmailMessage:
        m = EmailMessage()
        m["From"] = f"IB Hub <{self.user}>"
        m["To"] = self.to
        m["Subject"] = SUBJECT
        m["Message-ID"] = self.message_id(row["id"])
        if last:
            m["In-Reply-To"] = last
            m["References"] = f"{root} {last}" if root and root != last else last
        m.set_content(audit.email_body(row, self.site))
        return m

    def deliver(self, msg: EmailMessage) -> None:
        if self.smtp:
            with self.smtp() as s:
                s.send_message(msg)
            return
        ctx = ssl.create_default_context()
        with smtplib.SMTP_SSL(self.host, self.port, timeout=8, context=ctx) as s:
            s.login(self.user, self.password)
            s.send_message(msg)

    @staticmethod
    def mask(addr: str) -> str:
        name, _, dom = addr.partition("@")
        return f"{name[:1]}\u2022\u2022\u2022@{dom}" if dom else "\u2022\u2022\u2022"

    def send_test(self, when: str) -> dict:
        """A one-off message to check the connection. Not part of the thread and not written to the activity log."""
        m = EmailMessage()
        m["From"], m["To"], m["Subject"] = f"IB Hub <{self.user}>", self.to, "IB Hub test email"
        m.set_content(f"This is a test from the IB Hub admin dashboard, sent {when}.\n\nIf you can read this, emails about changes will reach you.\n"
                      + (f"\n{self.site}/admin/\n" if self.site else ""))
        try:
            self.deliver(m)
        except smtplib.SMTPAuthenticationError:
            return {"ok": False, "error": "The mail server refused the sign-in. SMTP_USER must be the full Gmail address that created the App password, and SMTP_PASSWORD the 16-letter App password, not your normal password."}
        except (OSError, smtplib.SMTPConnectError) as err:
            return {"ok": False, "error": f"Could not reach the mail server {self.host}:{self.port} ({type(err).__name__}). Check SMTP_HOST and SMTP_PORT."}
        except Exception as err:  # noqa: BLE001
            return {"ok": False, "error": (str(err)[:160] or type(err).__name__)}
        return {"ok": True}

    def send_pending(self, db, now_ms: float) -> dict:
        """Send every unsent notification in order. Stops at the first failure so the thread stays in order."""
        if not db.query("select pg_try_advisory_lock(%s) as got", (LOCK,))[0]["got"]:
            return {"sent": 0, "failed": 0}
        sent = failed = 0
        try:
            st = {r["k"]: r["v"] for r in db.query("select k, v from settings where k in ('mail_root', 'mail_last')")}
            root, last = st.get("mail_root"), st.get("mail_last")
            rows = db.query("select * from activity where notify and not emailed order by id")
            for row in rows:
                msg = self.build(row, root, last)
                try:
                    self.deliver(msg)
                except Exception as err:  # noqa: BLE001
                    db.query("update activity set email_error = %s where id = %s", (str(err)[:200] or type(err).__name__, row["id"]))
                    failed += 1
                    break
                mid = msg["Message-ID"]
                root = root or mid
                last = mid
                for k, v in (("mail_root", root), ("mail_last", last)):
                    db.query("insert into settings (k, v) values (%s, %s) on conflict (k) do update set v = excluded.v", (k, v))
                db.query("update activity set emailed = true, email_error = null where id = %s", (row["id"],))
                sent += 1
        finally:
            db.query("select pg_advisory_unlock(%s)", (LOCK,))
        return {"sent": sent, "failed": failed}
