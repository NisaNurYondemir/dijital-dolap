"""Fotoğraf bağlantılarının imzalanması ve internete açık mod testleri."""
import time

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import photo_links as pl
import public_mode


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setenv("SECRET_KEY", "test-anahtari")
    (tmp_path / "tmp").mkdir()
    (tmp_path / "1_a.png").write_bytes(b"gorsel")
    (tmp_path / "2_b.png").write_bytes(b"baskasinin")
    (tmp_path / "tmp" / "1_c.png").write_bytes(b"onizleme")
    (tmp_path / "tmp" / "1_c.json").write_text("{}")
    app = FastAPI()
    app.add_middleware(pl.SignPhotoPathsMiddleware)
    app.mount("/uploads", pl.SignedUploads(directory=tmp_path))

    @app.get("/items")
    def items():
        return {
            "items": [
                {"image_path": "uploads/1_a.png", "name": "uploads/2_b.png"},
                {"image_path": "uploads\\1_a.png"},      # eski Windows kaydı
                {"image_path": None, "note": '"image_path":"uploads/2_b.png"'},
            ],
            "preview_path": "uploads/tmp/1_c.png",
        }

    return TestClient(app)


def test_signed_links_open_the_photo(client):
    data = client.get("/items").json()
    for path in (data["items"][0]["image_path"], data["items"][1]["image_path"]):
        assert path.startswith("uploads/1_a.png?exp=")
        r = client.get("/" + path)
        assert r.status_code == 200 and r.content == b"gorsel"
    assert client.get("/" + data["preview_path"]).content == b"onizleme"


def test_user_text_is_never_signed(client):
    items = client.get("/items").json()["items"]
    assert items[0]["name"] == "uploads/2_b.png"
    assert items[2]["note"] == '"image_path":"uploads/2_b.png"'
    assert items[2]["image_path"] is None


def test_unsigned_tampered_and_reused_links_are_rejected(client):
    assert client.get("/uploads/1_a.png").status_code == 403
    assert client.get("/uploads/tmp/1_c.json").status_code == 403
    assert client.get("/uploads/yok.png").status_code == 403
    path = client.get("/items").json()["items"][0]["image_path"]
    assert client.get("/" + path[:-1] + ("0" if path[-1] != "0" else "1")).status_code == 403
    # Bir fotoğrafın imzası başka fotoğrafı açmaz.
    assert client.get("/" + path.replace("1_a", "2_b")).status_code == 403
    assert client.get("/uploads/1_a.png?exp=abc&sig=%C4%9F").status_code == 403


def test_link_expires_but_is_stable_within_window(monkeypatch):
    monkeypatch.setenv("SECRET_KEY", "test-anahtari")
    now = 10 * pl.WINDOW_SECONDS + 5
    link = pl.sign("uploads/1_a.png", now)
    assert pl.sign("uploads/1_a.png", now + 3600) == link
    path, query = link.split("?")
    exp, sig = (p.split("=")[1] for p in query.split("&"))
    assert pl.is_valid(path, exp, sig, now + pl.WINDOW_SECONDS)
    assert not pl.is_valid(path, exp, sig, now + 2 * pl.WINDOW_SECONDS)


def test_missing_secret_never_validates_silently(monkeypatch):
    monkeypatch.delenv("SECRET_KEY", raising=False)
    with pytest.raises(RuntimeError):
        pl.sign("uploads/1_a.png", time.time())


def test_public_mode_requires_strong_secret(monkeypatch):
    monkeypatch.setenv("PUBLIC_SERVER", "true")
    monkeypatch.setenv("SECRET_KEY", "kisa")
    with pytest.raises(RuntimeError):
        public_mode.check_settings()
    monkeypatch.setenv("SECRET_KEY", "x" * 64)
    public_mode.check_settings()
    monkeypatch.setenv("PUBLIC_SERVER", "false")
    monkeypatch.setenv("SECRET_KEY", "")
    public_mode.check_settings()
