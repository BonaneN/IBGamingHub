# IB Hub

The books for IB Gaming Hub, for two people. It is a website (works on any phone or computer, and can be added to the home screen) plus an Android app, both talking to one backend and one database. Everything is online: there is no offline mode.

```
Website (Flutter web)  ─┐
Android app (same code) ─┼─>  FastAPI on Vercel  ─>  Neon Postgres
Owner's predictions page ┘        │
                                  └─ trains the income model every night
```

## Who can do what

| | RWIGEMA (owner, `admin`) | IBRAH (`staff`) |
|---|---|---|
| Enter income, loans, payments, expenses, add customers | yes | yes |
| Undo (void) an entry | yes | **no** |
| Delete anything | no one, ever (database refuses) | no one, ever |
| Predictions page `/predictions/` | **yes** | no |

The app never mentions predictions. The predictions page is a separate page on the website that only the owner's code opens.

## Sign-in and setting your own symbols

Four taps on the symbols (triangle 1, circle 2, cross 3, square 4). Nobody's code is stored anywhere readable, and I never see it. Each person chooses their own:

```
python manage.py add-user RWIGEMA admin
python manage.py add-user IBRAH staff
python manage.py invite RWIGEMA     # prints an 8 digit setup code, valid 7 days
python manage.py invite IBRAH
```

The sign-in screen shows exactly two profiles, **RWIGEMA** and **IBRAH**. Each person taps their own name, then their own four symbols (a pattern only opens its own profile). First time: tap your name, then **First time here? Set up your code**, type the setup code you were given, then tap your four symbols twice. **Not you?** switches profile. Forgot a code? Run `invite` again; the old code keeps working until the new one is chosen. Two people cannot have the same symbols. The server pauses sign-in after 5 wrong tries from one place (60 s).

## Put it online (Vercel + Neon)

1. **Neon** (neon.tech): create a project, copy the **pooled** connection string. That is `DATABASE_URL`.
2. **Tables and people** (once, from this folder, with Python 3.12+):
   ```
   python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
   export DATABASE_URL="postgresql://..."
   .venv/bin/python manage.py migrate
   .venv/bin/python manage.py add-user RWIGEMA admin ; .venv/bin/python manage.py add-user IBRAH staff
   .venv/bin/python manage.py invite RWIGEMA ; .venv/bin/python manage.py invite IBRAH
   ```
   Optional, bring the old Google Sheet over: `python manage.py import-sheet <apps-script-url> <an old code>`.
3. **Vercel**: import this folder (`backend/`) as a project, Root Directory = `backend`, no build command. Set three environment variables:
   - `DATABASE_URL` the Neon string
   - `SESSION_SECRET` any long random text (32+ characters; changing it signs everyone out)
   - `CRON_SECRET` another random text (Vercel sends it with the nightly training call)
4. **Android app**, after you know the site address: `scripts/build_apk.sh https://your-site.vercel.app`, then deploy again so the file `public/ibg-hub.apk` goes online. The website offers it as **Get the Android app** on its opening screen (Android phones and computers only; iPhones use Share → Add to Home Screen).
5. **Website changes**: `scripts/build_web.sh` rebuilds the Flutter site into `public/`.

## The predictions (owner only: `/predictions/`)

- Every night (22:00 Kigali) the model retrains from scratch on all income entered so far, saves its predictions for the next 7 days, and logs the run. You can also press **Train now**.
- **Collecting** (under 21 days of income): nothing is predicted; the page shows how many more days it needs.
- **Learning**: it predicts, but has not yet been checked against enough real days.
- **Daily accuracy**: each past day is replayed (train only on earlier days, predict that day), and from now on each night's prediction for the next day is saved and compared with what that day really made. Accuracy = 1 − (total miss ÷ total real income) over the last 14 days.
- **Monthly predictions switch on only when daily accuracy is 75% or better.** Then the page shows the expected income for the month, the recurring costs you listed (rent), the usual other expenses (electricity, maintenance and the rest, averaged from past months) and the expected left over. Each month's prediction is saved and compared with the real total later.
- **Recurring costs** you add on the page are used only for the outlook; nothing is posted to the books.
- **Export data (CSV)** downloads every entry (voided ones marked) for Google Sheets or anywhere else.

The model is a ridge regression on weekday, trend and month-end, in `ibg/forecast.py`.

## Run it on your computer

```
cd backend && python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
.venv/bin/python dev.py        # throwaway Postgres + demo data + site on http://localhost:3000
```
Demo patterns (local only, replaced by your own on the real site): RWIGEMA 1234 (triangle, circle, cross, square), IBRAH 4321 (square, cross, circle, triangle). The predictions page is at `/predictions/`.

## Tests

- App: `flutter test`
- Backend: `cd backend && .venv/bin/python -m pytest` (starts a throwaway local Postgres; or set `TEST_DATABASE_URL`)
