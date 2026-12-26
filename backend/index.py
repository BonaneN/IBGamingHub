"""FastAPI entry point (Vercel finds `app` here). Routes: /api/rpc (the apps), /api/admin (owner page), /api/cron/train."""
import hmac
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from fastapi import FastAPI, Header, Request  # noqa: E402
from fastapi.responses import JSONResponse  # noqa: E402

from ibg import admin  # noqa: E402
from ibg.mailer import Mailer  # noqa: E402
from ibg.core import Api  # noqa: E402
from ibg.db import connect  # noqa: E402

app = FastAPI(title="IB Hub", docs_url=None, redoc_url=None, openapi_url=None)


def _api(db) -> Api:
    return Api(db, os.environ.get("SESSION_SECRET", ""), mailer=Mailer.from_env(),
               notify_adds=os.environ.get("NOTIFY_ADDS", "").lower() in ("1", "true", "yes"))


def _ip(request: Request) -> str:
    # Behind the Cloudflare front door the caller's real address is passed on, trusted only with the shared secret.
    proxy = os.environ.get("PROXY_SECRET", "")
    given = request.headers.get("x-ibg-proxy", "")
    if proxy and given and hmac.compare_digest(given, proxy) and request.headers.get("x-ibg-client-ip"):
        return request.headers["x-ibg-client-ip"].strip()
    fwd = request.headers.get("x-forwarded-for", "")
    return fwd.split(",")[0].strip() or (request.client.host if request.client else "")


def _run(fn):
    db = None
    try:
        db = connect()
        status, body = fn(_api(db))
    except Exception as err:  # noqa: BLE001
        print("startup error:", repr(err))
        status, body = 500, {"ok": False, "code": "server", "error": "The server had a problem. Try again."}
    finally:
        if db:
            db.close()
    return JSONResponse(body, status_code=status, headers={"Cache-Control": "no-store"})


async def _json(request: Request):
    try:
        return await request.json()
    except Exception:  # noqa: BLE001
        return None


@app.post("/api/rpc")
async def rpc(request: Request):
    body, ip = await _json(request), _ip(request)
    return _run(lambda api: api.handle(body, ip))


@app.post("/api/admin")
async def admin_rpc(request: Request):
    body = await _json(request)
    return _run(lambda api: admin.handle(api, body))


@app.get("/api/cron/train")
def cron_train(authorization: str = Header(default="")):
    secret = os.environ.get("CRON_SECRET", "")
    if not secret or not hmac.compare_digest(authorization, f"Bearer {secret}"):
        return JSONResponse({"ok": False, "error": "Not allowed."}, status_code=401)
    def job(api):
        api._send_pending()  # also retries any email that failed earlier
        return 200, {"ok": True, **admin.train_now(api)}
    return _run(job)


if os.environ.get("IBG_SERVE_STATIC"):  # local runs only; on Vercel the files in public/ are served by its CDN
    from fastapi.staticfiles import StaticFiles
    app.mount("/", StaticFiles(directory=Path(__file__).parent / "public", html=True), name="static")
