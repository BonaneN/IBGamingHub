"""Runs everything on your computer: a throwaway Postgres, demo people and four months of demo income,
the API and the built web app (public/) on http://localhost:3000.   Demo codes: RWIGEMA 1234, IBRAH 4321
(triangle, circle, cross, square  /  square, cross, circle, triangle).  Nothing is kept between runs."""
import os
import random
import shutil
import signal
import sys
import subprocess
import tempfile
import time
from datetime import date, timedelta
from pathlib import Path

import uvicorn

PG = next(p for p in ("/usr/lib/postgresql/18/bin", "/usr/lib/postgresql/17/bin", "/usr/lib/postgresql/16/bin", "/usr/bin") if Path(p, "initdb").exists())
PG_PORT = int(os.environ.get("PG_PORT", "54329"))
PORT = int(os.environ.get("PORT", "3000"))


def main():
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))  # so stopping it still shuts the database down
    tmp = tempfile.mkdtemp(prefix="ibgdev")
    subprocess.run([f"{PG}/initdb", "-D", f"{tmp}/data", "-A", "trust", "-U", "ibg"], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([f"{PG}/pg_ctl", "-D", f"{tmp}/data", "-l", f"{tmp}/log", "-o", f"-p {PG_PORT} -c listen_addresses=127.0.0.1 -k {tmp}", "-w", "start"],
                   check=True, stdout=subprocess.DEVNULL)
    url = f"postgresql://ibg@127.0.0.1:{PG_PORT}/postgres"
    os.environ.update(DATABASE_URL=url, SESSION_SECRET="dev-secret-dev-secret", CRON_SECRET="dev-cron", IBG_SERVE_STATIC="1")
    try:
        from ibg import users
        from ibg.db import connect, migrate
        db = connect(url)
        migrate(db)
        users.add_user(db, "RWIGEMA", "admin")
        users.add_user(db, "IBRAH", "staff")
        users.set_pin(db, "RWIGEMA", "1234")
        users.set_pin(db, "IBRAH", "4321")
        demo(db)
        db.close()
        import index
        print(f"IB Hub dev on http://localhost:{PORT}   (predictions page: /predictions/)")
        uvicorn.run(index.app, host="127.0.0.1", port=PORT, log_level="warning")
    finally:
        subprocess.run([f"{PG}/pg_ctl", "-D", f"{tmp}/data", "-m", "immediate", "stop"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.rmtree(tmp, ignore_errors=True)


def demo(db):
    rnd = random.Random(7)
    now = time.time() * 1000
    today = date.today()
    first = today - timedelta(days=int(os.environ.get("DEMO_DAYS", "75")))
    base = {0: 30, 1: 15, 2: 15, 3: 18, 4: 22, 5: 40, 6: 50}
    for name, notes in [("Patrick", "0788 123 456"), ("Eric", ""), ("Aline", "0722 555 019")]:
        db.query("insert into people (name, notes, created_by, created_at) values (%s, %s, 'IBRAH', %s)", (name, notes, now))
    d = max(first, date(2026, 11, 1))
    while d <= today:
        amount = int(base[(d.weekday() + 1) % 7] * 1000 * rnd.uniform(0.85, 1.15))
        db.query("insert into entries (id, type, date, who, amount, created_by, created_at) values (%s, 'income', %s, '', %s, 'IBRAH', %s)",
                 (f"demo-inc-{d}", d, amount, now))
        if d.day in (1, 2) and d.month >= 11:
            db.query("insert into entries (id, type, date, who, amount, created_by, created_at) values (%s, 'expense', %s, 'Rent', 300000, 'IBRAH', %s)", (f"demo-rent-{d}", d, now))
        if rnd.random() < .25:
            db.query("insert into entries (id, type, date, who, amount, created_by, created_at) values (%s, 'expense', %s, 'Snacks', %s, 'IBRAH', %s)",
                     (f"demo-snk-{d}", d, rnd.randint(2, 9) * 1000, now))
        if rnd.random() < .08:
            db.query("insert into entries (id, type, date, who, amount, created_by, created_at) values (%s, 'loan', %s, %s, %s, 'IBRAH', %s)",
                     (f"demo-loan-{d}", d, rnd.choice(["Patrick", "Eric", "Aline"]), rnd.randint(2, 20) * 1000, now))
        d += timedelta(days=1)


if __name__ == "__main__":
    main()
