import os

import pytest
from fastapi.testclient import TestClient

from ibg import users


@pytest.fixture()
def client(db, pg_url, monkeypatch):
    monkeypatch.setenv("DATABASE_URL", pg_url)
    monkeypatch.setenv("SESSION_SECRET", "test-secret-test-secret")
    monkeypatch.setenv("CRON_SECRET", "cron-secret")
    users.add_user(db, "RWIGEMA", "admin")
    users.set_pin(db, "RWIGEMA", "1234")
    import index
    return TestClient(index.app)


def test_rpc_login_and_pull(client):
    r = client.post("/api/rpc", json={"action": "login", "pin": "1234"})
    assert r.status_code == 200 and r.json()["role"] == "admin"
    assert r.headers["cache-control"] == "no-store"
    p = client.post("/api/rpc", json={"action": "pull", "token": r.json()["token"]})
    assert p.json()["user"] == "RWIGEMA"
    assert client.post("/api/rpc", json={"action": "login", "pin": "1111"}).status_code == 401
    assert client.post("/api/rpc", content="not json").status_code == 400


def test_admin_route_and_cron(client):
    t = client.post("/api/rpc", json={"action": "login", "pin": "1234"}).json()["token"]
    assert client.post("/api/admin", json={"action": "overview", "token": t}).status_code == 401  # a normal sign-in is not enough
    a = client.post("/api/rpc", json={"action": "admin_set_pin", "token": t, "pin": "2222"}).json()["adminToken"]
    o = client.post("/api/admin", json={"action": "overview", "token": a})
    assert o.status_code == 200 and o.json()["stage"] == "collecting"
    assert client.get("/api/cron/train").status_code == 401
    assert client.get("/api/cron/train", headers={"Authorization": "Bearer wrong"}).status_code == 401
    c = client.get("/api/cron/train", headers={"Authorization": "Bearer cron-secret"})
    assert c.status_code == 200 and c.json()["stage"] == "collecting"


def test_real_client_address_is_trusted_only_from_the_front_door(client, monkeypatch):
    monkeypatch.setenv("PROXY_SECRET", "front-door-secret")
    def wrong(ip, **h):
        return client.post("/api/rpc", json={"action": "login", "pin": "1111"}, headers={"x-ibg-client-ip": ip, **h}).status_code
    for _ in range(5):
        assert wrong("5.5.5.5", **{"x-ibg-proxy": "front-door-secret"}) == 401
    assert wrong("5.5.5.5", **{"x-ibg-proxy": "front-door-secret"}) == 429  # that person is paused
    assert wrong("6.6.6.6", **{"x-ibg-proxy": "front-door-secret"}) == 401  # somebody else is not
    # a made-up address without the secret is ignored: all of these count against the one real caller
    for ip in ("7.7.7.1", "7.7.7.2", "7.7.7.3", "7.7.7.4", "7.7.7.5"):
        wrong(ip)
    assert wrong("7.7.7.6") == 429
