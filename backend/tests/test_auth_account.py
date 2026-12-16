"""Hesap uç noktaları: e-posta doğrulama, şifremi unuttum, kullanıcı adı ve
profil fotoğrafı. Gerçek PostgreSQL yerine bellek içi SQLite kullanılır;
e-postalar gönderilmez, kodlar yakalanır."""
import os
from io import BytesIO

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

import auth
import email_codes
import mailer
from database import Base
from models import calendar_event, clothing, occasion, outfit  # noqa: F401 (mapper)
from models.user import EmailCode, User
from routers import auth_router as ar


@pytest.fixture
def env(monkeypatch, tmp_path):
    monkeypatch.setattr(auth, "SECRET_KEY", "test-secret")
    monkeypatch.delenv("REQUIRE_EMAIL_VERIFICATION", raising=False)
    engine = create_engine(
        "sqlite://", connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine, tables=[User.__table__, EmailCode.__table__])
    Session = sessionmaker(bind=engine, autoflush=False, autocommit=False)

    def _db():
        db = Session()
        try:
            yield db
        finally:
            db.close()

    sent = []
    monkeypatch.setattr(
        mailer, "send_verification_code",
        lambda to, name, code, minutes: sent.append(("verify", to, code)),
    )
    monkeypatch.setattr(
        mailer, "send_reset_code",
        lambda to, name, code, minutes: sent.append(("reset", to, code)),
    )
    monkeypatch.setattr(ar, "AVATAR_DIR", tmp_path / "avatars")
    # Limiter'lar modül düzeyinde; testler birbirini etkilemesin.
    monkeypatch.setattr(ar, "_code_limiter", ar.RateLimiter(20, 900))
    monkeypatch.setattr(ar, "_login_limiter", ar.RateLimiter(5, 900))

    app = FastAPI()
    app.include_router(ar.router)
    app.dependency_overrides[auth.get_db] = _db
    client = TestClient(app)
    client.sent = sent
    client.Session = Session
    return client


def _register(c, email="ayse@ornek.com", username="ayse", password="sifre123"):
    return c.post("/auth/register", json={
        "email": email, "username": username, "password": password,
    })


def _login(c, email="ayse@ornek.com", password="sifre123"):
    return c.post("/auth/login", data={"username": email, "password": password})


def _last_code(c, kind):
    return [s for s in c.sent if s[0] == kind][-1][2]


def _verified_token(c):
    _register(c)
    r = c.post("/auth/verify-email", json={
        "email": "ayse@ornek.com", "code": _last_code(c, "verify"),
    })
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def test_register_sends_code_and_blocks_login_until_verified(env):
    r = _register(env)
    assert r.status_code == 201
    assert r.json()["verification_required"] is True
    assert r.json()["email_verified"] is False
    assert env.sent[-1][:2] == ("verify", "ayse@ornek.com")
    code = env.sent[-1][2]
    assert len(code) == 6 and code.isdigit()

    r = _login(env)
    assert r.status_code == 403
    assert "doğrulanmadı" in r.json()["detail"]

    r = env.post("/auth/verify-email", json={"email": "AYSE@ornek.com", "code": code})
    assert r.status_code == 200
    token = r.json()["access_token"]
    me = env.get("/auth/me", headers={"Authorization": f"Bearer {token}"}).json()
    assert me["email_verified"] is True
    assert _login(env).status_code == 200


def test_wrong_code_and_attempt_limit(env):
    _register(env)
    code = _last_code(env, "verify")
    wrong = "000000" if code != "000000" else "111111"
    for _ in range(email_codes.MAX_ATTEMPTS):
        r = env.post("/auth/verify-email", json={"email": "ayse@ornek.com", "code": wrong})
        assert r.status_code == 400
    # Deneme hakkı bitti: doğru kod da artık geçmez.
    r = env.post("/auth/verify-email", json={"email": "ayse@ornek.com", "code": code})
    assert r.status_code == 400
    assert "Yeni kod" in r.json()["detail"]


def test_resend_has_cooldown(env):
    _register(env)
    r = env.post("/auth/resend-verification", json={"email": "ayse@ornek.com"})
    assert r.status_code == 429
    # Kayıtlı olmayan adres: hesap varlığını belli etmeden 200.
    r = env.post("/auth/resend-verification", json={"email": "yok@ornek.com"})
    assert r.status_code == 200


def test_new_code_invalidates_old(env):
    _register(env)
    old = _last_code(env, "verify")
    db = env.Session()
    user = db.query(User).first()
    new = email_codes.issue_code(db, user.id, email_codes.PURPOSE_VERIFY)
    db.close()
    if old != new:
        r = env.post("/auth/verify-email", json={"email": "ayse@ornek.com", "code": old})
        assert r.status_code == 400
    r = env.post("/auth/verify-email", json={"email": "ayse@ornek.com", "code": new})
    assert r.status_code == 200


def test_verification_can_be_disabled(env, monkeypatch):
    monkeypatch.setenv("REQUIRE_EMAIL_VERIFICATION", "false")
    r = _register(env)
    assert r.json()["verification_required"] is False
    assert env.sent == []
    assert _login(env).status_code == 200


def test_forgot_and_reset_password(env):
    _verified_token(env)
    r = env.post("/auth/forgot-password", json={"email": "yok@ornek.com"})
    assert r.status_code == 200
    assert not [s for s in env.sent if s[0] == "reset"]

    r = env.post("/auth/forgot-password", json={"email": "ayse@ornek.com"})
    assert r.status_code == 200
    code = _last_code(env, "reset")

    r = env.post("/auth/reset-password", json={
        "email": "ayse@ornek.com", "code": code, "new_password": "123",
    })
    assert r.status_code == 400  # zayıf şifre, kod harcanmaz

    r = env.post("/auth/reset-password", json={
        "email": "ayse@ornek.com", "code": code, "new_password": "yeniSifre1",
    })
    assert r.status_code == 200
    assert _login(env).status_code == 401
    assert _login(env, password="yeniSifre1").status_code == 200
    # Kod tek kullanımlık.
    r = env.post("/auth/reset-password", json={
        "email": "ayse@ornek.com", "code": code, "new_password": "baskaSifre1",
    })
    assert r.status_code == 400


def test_change_username_requires_password(env):
    h = _verified_token(env)
    _register(env, email="b@ornek.com", username="baskasi")

    r = env.post("/auth/change-username", headers=h,
                 json={"new_username": "ayse.yeni", "password": "yanlis"})
    assert r.status_code == 400 and r.json()["detail"] == "Şifre hatalı"

    r = env.post("/auth/change-username", headers=h,
                 json={"new_username": "baskasi", "password": "sifre123"})
    assert r.status_code == 400 and "alınmış" in r.json()["detail"]

    r = env.post("/auth/change-username", headers=h,
                 json={"new_username": "a b", "password": "sifre123"})
    assert r.status_code == 400

    r = env.post("/auth/change-username", headers=h,
                 json={"new_username": "ayse.yeni", "password": "sifre123"})
    assert r.status_code == 200
    assert env.get("/auth/me", headers=h).json()["username"] == "ayse.yeni"


def test_avatar_upload_crops_square_and_delete(env):
    h = _verified_token(env)
    buf = BytesIO()
    Image.new("RGB", (800, 400), (200, 150, 100)).save(buf, format="PNG")
    r = env.post("/auth/me/avatar", headers=h,
                 files={"file": ("foto.png", buf.getvalue(), "image/png")})
    assert r.status_code == 200, r.text
    url = r.json()["avatar_url"]
    assert url.startswith("uploads/avatars/") and url.endswith(".jpg")
    saved = ar.AVATAR_DIR / url.rsplit("/", 1)[1]
    assert Image.open(saved).size == (ar.AVATAR_SIZE, ar.AVATAR_SIZE)

    r = env.post("/auth/me/avatar", headers=h,
                 files={"file": ("x.png", b"resim degil", "image/png")})
    assert r.status_code == 400

    r = env.delete("/auth/me/avatar", headers=h)
    assert r.status_code == 200 and r.json()["avatar_url"] is None
    assert not saved.exists()


def test_mailer_without_smtp_prints_message(monkeypatch, capsys):
    for k in ("SMTP_HOST", "SMTP_USER", "SMTP_PASSWORD"):
        monkeypatch.delenv(k, raising=False)
    assert mailer.send_email("a@b.com", "Konu", "kod: 123456") is False
    assert "123456" in capsys.readouterr().out


def test_token_has_no_expiry_by_default(monkeypatch):
    from jose import jwt
    monkeypatch.setattr(auth, "SECRET_KEY", "test-secret")
    monkeypatch.setattr(auth, "EXPIRE_MIN", 0)
    claims = jwt.decode(auth.create_access_token({"sub": "1"}), "test-secret",
                        algorithms=["HS256"])
    assert "exp" not in claims
    monkeypatch.setattr(auth, "EXPIRE_MIN", 60)
    claims = jwt.decode(auth.create_access_token({"sub": "1"}), "test-secret",
                        algorithms=["HS256"])
    assert "exp" in claims
