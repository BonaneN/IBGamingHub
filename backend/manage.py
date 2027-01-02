"""Run from this folder with DATABASE_URL set:

  python manage.py migrate
  python manage.py add-user RWIGEMA admin
  python manage.py add-user IBRAH staff
  python manage.py invite RWIGEMA        # prints the setup code to give that person
  python manage.py train                 # train now (also runs every night on Vercel)
  python manage.py import-sheet <apps-script-url> <old-pin>
  python manage.py backup <folder>                  # CSV copies of the books (no codes or hashes)
  python manage.py fresh-start 2027-01-01 [--yes]   # clear the books from that day; old unpaid loans go to the admin-only "Old debts"
"""
import sys
import time

from ibg import users
from ibg.db import connect, migrate


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 1
    cmd, args = argv[0], argv[1:]
    db = connect()
    try:
        if cmd == "migrate":
            migrate(db)
            print("Tables are ready.")
        elif cmd == "add-user" and len(args) == 2:
            users.add_user(db, args[0], args[1])
            print(f"{args[0]} is registered as {args[1]}. Next: python manage.py invite {args[0]}")
        elif cmd == "invite" and len(args) == 1:
            code = users.invite(db, args[0], time.time() * 1000)
            print(f"Setup code for {args[0]}: {code}  (valid 7 days)\nOn the sign-in screen tap \"First time here?\" and enter it, then choose the symbols.")
        elif cmd == "train":
            from ibg import admin
            from ibg.core import Api
            import os
            print(admin.train_now(Api(db, os.environ.get("SESSION_SECRET", "x" * 16))))
        elif cmd == "backup" and args:
            import csv, os
            os.makedirs(args[0], exist_ok=True)
            for t in ("users_public", "people", "entries", "activity", "settings", "recurring", "legacy_debts"):
                q = "select name, role, avatar is not null as has_avatar from users" if t == "users_public" else f"select * from {t}"
                try:
                    rows = db.query(q)
                except Exception:  # noqa: BLE001  (a table that does not exist yet)
                    continue
                with open(os.path.join(args[0], t + ".csv"), "w", newline="") as f:
                    w = csv.DictWriter(f, fieldnames=list(rows[0]) if rows else ["(empty)"])
                    w.writeheader()
                    w.writerows(rows)
                print(f"{t}: {len(rows)} rows")
        elif cmd == "fresh-start" and args[:1]:
            from ibg import fresh
            from ibg.core import is_ymd
            if not is_ymd(args[0]):
                print("Give the start day as YYYY-MM-DD.")
                return 1
            migrate(db)
            p = fresh.plan(db)
            print("Rows that will be archived and cleared:", p["counts"])
            print(f"Unpaid loans that move to Old debts: {len(p['debts'])} ({p['owed']:,} RWF)")
            if "--yes" not in args:
                print("Dry run only. Add --yes to do it.")
                return 0
            fresh.start_afresh(db, args[0], time.time() * 1000)
            print("Done. The books start afresh on", args[0])
        elif cmd == "import-sheet" and len(args) == 2:
            from scripts.import_sheet import import_sheet
            print(import_sheet(db, args[0], args[1]))
        else:
            print(__doc__)
            return 1
    finally:
        db.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
