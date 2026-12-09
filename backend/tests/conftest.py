import os
import shutil
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from ibg.db import connect, migrate  # noqa: E402

PG = next((p for p in ("/usr/lib/postgresql/18/bin", "/usr/lib/postgresql/17/bin", "/usr/lib/postgresql/16/bin") if Path(p, "initdb").exists()), None)


@pytest.fixture(scope="session")
def pg_url():
    """A throwaway Postgres on a random port. Set TEST_DATABASE_URL to use an existing one instead."""
    if os.environ.get("TEST_DATABASE_URL"):
        yield os.environ["TEST_DATABASE_URL"]
        return
    if not PG:
        pytest.skip("No local Postgres found (set TEST_DATABASE_URL).")
    tmp = tempfile.mkdtemp(prefix="ibgpg")
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    subprocess.run([f"{PG}/initdb", "-D", f"{tmp}/data", "-A", "trust", "-U", "ibg"], check=True, capture_output=True)
    subprocess.run([f"{PG}/pg_ctl", "-D", f"{tmp}/data", "-l", f"{tmp}/log", "-o", f"-p {port} -c listen_addresses=127.0.0.1 -k {tmp}", "-w", "start"],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    url = f"postgresql://ibg@127.0.0.1:{port}/postgres"
    yield url
    subprocess.run([f"{PG}/pg_ctl", "-D", f"{tmp}/data", "-m", "immediate", "stop"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    shutil.rmtree(tmp, ignore_errors=True)


@pytest.fixture()
def db(pg_url):
    d = connect(pg_url)
    d.query("drop schema public cascade")
    d.query("create schema public")
    migrate(d)
    yield d
    d.close()
