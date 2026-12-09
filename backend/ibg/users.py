import re
import secrets

from .core import INVITE_DAYS, Api, hash_secret


def add_user(db, name: str, role: str) -> None:
    name = re.sub(r"\s+", " ", name).strip()
    if role not in ("admin", "staff"):
        raise ValueError("role must be admin or staff")
    db.query("insert into users (name, role) values (%s, %s) on conflict (name) do update set role = excluded.role", (name, role))


def invite(db, name: str, now_ms: float) -> str:
    """A one-time 8 digit code (valid 7 days) that lets that person choose their own symbols. Replaces an old PIN only once used."""
    if not db.query("select 1 from users where name = %s", (name,)):
        raise ValueError(f"No user called {name}.")
    code = f"{secrets.randbelow(10**8):08d}"
    salt = secrets.token_hex(16)
    db.query("update users set invite_salt = %s, invite_hash = %s, invite_until = %s where name = %s",
             (salt, hash_secret(code, salt), now_ms + INVITE_DAYS * 86400e3, name))
    return code


def set_pin(db, name: str, pin: str) -> None:
    """For demos and tests only: set a PIN directly."""
    salt = secrets.token_hex(16)
    db.query("update users set pin_salt = %s, pin_hash = %s where name = %s", (salt, hash_secret(pin, salt), name))


__all__ = ["add_user", "invite", "set_pin", "Api"]
