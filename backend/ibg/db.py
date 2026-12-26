import os
from contextlib import contextmanager

import psycopg
from psycopg.rows import dict_row

from .schema import STATEMENTS


class Db:
    """A thin wrapper: one connection, query() returns a list of dicts. Autocommit, one statement at a time."""

    def __init__(self, url: str):
        self.url = url
        self.conn = psycopg.connect(url, row_factory=dict_row, autocommit=True, connect_timeout=10)

    def query(self, text: str, params: tuple | list = ()) -> list[dict]:
        with self.conn.cursor() as cur:
            cur.execute(text, params)
            return cur.fetchall() if cur.description else []

    @contextmanager
    def tx(self):
        """Everything inside commits together or not at all."""
        with self.conn.transaction():
            yield

    def close(self) -> None:
        self.conn.close()


def connect(url: str | None = None) -> Db:
    url = url or os.environ.get("DATABASE_URL")
    if not url:
        raise RuntimeError("DATABASE_URL is not set.")
    return Db(url)


def migrate(db: Db) -> None:
    for s in STATEMENTS:
        db.query(s)
