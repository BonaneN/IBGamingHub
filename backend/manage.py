"""Run from this folder with DATABASE_URL set:

  python manage.py migrate
  python manage.py add-user RWIGEMA admin
  python manage.py add-user IBRAH staff
  python manage.py invite RWIGEMA        # prints the setup code to give that person
  python manage.py train                 # train now (also runs every night on Vercel)
  python manage.py import-sheet <apps-script-url> <old-pin>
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
