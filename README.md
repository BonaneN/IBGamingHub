# IB Hub

The books for IB Gaming Hub, for two people. It is a website (works on any phone or computer, and can be added to the home screen) talking to one backend and one database. Everything is online: there is no offline mode.

```
Website (Flutter web)  ─┐
Admin dashboard         ─┴─>  FastAPI on Vercel  ─>  Neon Postgres
                                  │
                                  └─ trains the income model every night
```

## Who can do what

| | RWIGEMA (owner, `admin`) | IBRAH (`staff`) |
|---|---|---|
| Enter income, loans, payments, expenses, add customers | yes | yes |
| Change or delete an entry (tap it in Recent entries, or "Edit" on a customer) | yes | yes |
| Erase anything for real | no one, ever (database refuses) | no one, ever |
| Admin dashboard `/admin/` and predictions `/predictions/`, opened with the owner's **own admin pattern** | **yes** | no |

The app never mentions predictions or the log. They are separate pages on the website. The owner opens them with a second pattern (the admin pattern), different from the sign-in one: in the app go to **Settings -> Admin dashboard**, choose the pattern the first time, then tap it each time to open the dashboard in the browser. The pattern can also be tapped directly on `/admin/`. A dashboard session lasts 8 hours; a wrong pattern 5 times locks that device for a minute.

**The admin dashboard** has: Overview (balances, this month, 30-day chart, spending by category, who owes, latest changes, forecast), Activity (every change with before/after and email status), Entries (search, add, edit, delete and restore anything), Customers, Team (issue a setup code to reset someone's pattern) and Settings (business name, opening cash, start date, overdue days, expense categories, CSV export). Everything the owner changes there goes into the same activity log.

## Changes, the activity log and the emails

- A change replaces the entry: the old one is marked void and a corrected one is saved next to it. A delete only marks the entry void. Both stay in the database, so nothing is ever lost. A credit that already has payments against it cannot be deleted or cut below them until those payments are fixed first.
- Every add, change and delete is written to the activity log with who, when, and the before and after. The owner reads it at `/admin/` (same symbols as `/predictions/`), with filters by person, action and "amount changed".
- Every change and delete is also emailed to the owner (set `NOTIFY_ADDS=1` to include plain adds). All emails use the same subject, "IB Hub activity log", and each one replies to the one before it, so Gmail keeps them in **one long thread**. A failed email never blocks the change; it is retried on the next change, every night, and from the "Resend" button on `/admin/`.
- Settings on Vercel (Project -> Settings -> Environment Variables): `OWNER_EMAIL` (where the emails go), `SMTP_USER` (the Gmail address that sends them) and `SMTP_PASSWORD` (a Google **App password**: Google Account -> Security -> 2-Step Verification on -> App passwords). Optional: `SITE_URL` (adds a link to the log in each email), `SMTP_HOST` / `SMTP_PORT` (default `smtp.gmail.com` / `465`), `NOTIFY_ADDS`. Without them the log still fills; the page says emails are not set up.
- Threading uses the standard `In-Reply-To` and `References` headers plus a fixed subject, which Gmail honours. Mail clients decide the final grouping, so treat it as very likely rather than guaranteed.

## Install it like an app

- **Android (Chrome):** a small "Add IB Hub to your home screen" bar appears on the opening screen; tap **Add**. (Or Chrome menu -> Install app.)
- **iPhone (Safari):** the bar explains it: Share -> **Add to Home Screen**.
- **Computer (Chrome/Edge):** the install icon in the address bar.
It opens full screen with its own icon. **It updates itself**: every deploy is picked up the next time the app is opened, and an app that is already open checks every 5 minutes (and whenever you switch back to it) and reloads itself, so nobody has to remove and re-add it. On a wide screen the app stays a phone-width column in the middle.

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
4. **Website changes**: `scripts/build_web.sh` rebuilds the Flutter site into `public/`.

## Cloudflare Pages: where the site lives (works where `vercel.app` is blocked)

The site (the app, `/admin`, `/predictions`) is served by Cloudflare Pages at **https://ibg-hub.pages.dev**. `edge/_worker.js` runs only for `/api/*` (see `edge/_routes.json`) and sends those calls on to the Python backend on Vercel, which keeps the Neon database and the nightly training. Free plan; no domain needed.

- **Auto-deploy:** every push to `main` that passes CI runs the `deploy` job in `.github/workflows/ci.yml` (`edge/deploy.sh`: copies `backend/public` and the `edge/` files to `edge/dist`, then `wrangler pages deploy`). GitHub secrets: `CLOUDFLARE_API_TOKEN` (limited to Pages) and `CLOUDFLARE_ACCOUNT_ID`.
- **By hand:** `CLOUDFLARE_API_TOKEN=... CLOUDFLARE_ACCOUNT_ID=... edge/deploy.sh`.
- **Settings** live on the Pages project (Cloudflare dashboard -> Workers & Pages -> ibg-hub -> Settings -> Variables): `UPSTREAM` (the Vercel address) and the secret `PROXY_SECRET`. Put the same `PROXY_SECRET` on Vercel (Project -> Settings -> Environment Variables) and redeploy, so the wrong-code limit stays per person.
- **Why the backend is still on Vercel:** the free limit is about 10 ms of CPU per request, and the code check (`scrypt`) and the training need more. Moving the Python backend to Cloudflare needs the paid plan.
- The old Worker `ib-gaming-hub.<account>.workers.dev` now only redirects to the Pages address.
- **The Vercel address redirects too:** `backend/vercel.json` sends every page and file of `ib-gaming-hub.vercel.app` to `ibg-hub.pages.dev` (temporary 307). `/api/*` is left alone on purpose: the Cloudflare front door calls it there, so redirecting it would loop. To undo, delete the `redirects` block.

## Brand art (logo, icons, loader)

`python3 tool/brand/make_brand.py` rebuilds the home-screen and tab icons, the admin login logo and the loader's controller cut-out from `tool/brand/src/` (needs numpy, opencv-python-headless and pillow, plus the Chromium that Playwright installs). The controller is a CC0 photo, "DualSense Wireless Controller Cobalt Blue" on Wikimedia Commons, so it needs no credit. The hub picture in the logo is the one the owner supplied. The lettering is Orbitron (SIL Open Font License).

## Starting the books afresh

`python manage.py backup backups/2027-01-01` saves CSV copies first (the folder is gitignored, and codes and hashes are never written). Then `python manage.py fresh-start 2027-01-01` shows what it would do, and adding `--yes` does it, in one transaction:

- Every entry, customer and activity row is copied to `entries_archive`, `people_archive` and `activity_archive`, then cleared. Forecast history is cleared too. Sign-in codes, the business name, categories and recurring costs stay.
- Loans that are still unpaid (payments clear a customer's oldest loan first) move to `legacy_debts`. Only the admin page shows them (Old debts), with who entered each one and when, and a delete button. Deleting one is written to the activity log.
- The books start on that day with opening cash 0 (change it in admin Settings), and entries dated before it are refused.
- It refuses to run twice. Once you no longer need the archive, `drop table entries_archive, people_archive, activity_archive;` removes it for good.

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
