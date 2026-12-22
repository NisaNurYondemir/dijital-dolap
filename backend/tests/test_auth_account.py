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
import refresh_tokens
from models.user import EmailCode, RefreshToken, User
from routers import auth_router as ar


@pytest.fixture
def env(monkeypatch, tmp_path):
    monkeypatch.setattr(auth, "SECRET_KEY", "test-secret")
    monkeypatch.delenv("REQUIRE_EMAIL_VERIFICATION", raising=False)
    engine = create_engine(
        "sqlite://", connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine, tables=[User.__table__, EmailCode.__table__, RefreshToken.__table__])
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
    monkeypatch.setattr(ar, "_register_limiter", ar.RateLimiter(10, 3600))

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


def test_access_token_always_expires(monkeypatch):
    from jose import jwt
    monkeypatch.setattr(auth, "SECRET_KEY", "test-secret")
    monkeypatch.setattr(auth, "EXPIRE_MIN", 60)
    claims = jwt.decode(auth.create_access_token({"sub": "1"}), "test-secret",
                        algorithms=["HS256"])
    assert claims["exp"] - claims["iat"] == 3600
    assert claims["typ"] == "access"


# ---------- Süreli oturum: erişim + yenileme anahtarı ----------

def _bearer(tokens):
    return {"Authorization": f"Bearer {tokens['access_token']}"}


def _session(c):
    _register(c)
    r = c.post("/auth/verify-email", json={
        "email": "ayse@ornek.com", "code": _last_code(c, "verify"),
    })
    assert r.status_code == 200, r.text
    return r.json()


def test_login_returns_access_and_refresh_token(env):
    _session(env)
    r = _login(env)
    assert r.status_code == 200
    body = r.json()
    assert body["refresh_token"] and body["access_token"]
    assert body["expires_in"] == auth.EXPIRE_MIN * 60
    # Yenileme anahtarı veritabanında açık metin olarak tutulmaz.
    db = env.Session()
    hashes = [t.token_hash for t in db.query(RefreshToken).all()]
    db.close()
    assert body["refresh_token"] not in hashes
    assert refresh_tokens.hash_token(body["refresh_token"]) in hashes


def test_expired_access_token_is_rejected(env, monkeypatch):
    tokens = _session(env)
    monkeypatch.setattr(auth, "EXPIRE_MIN", -1)  # anında süresi dolmuş
    expired = auth.create_access_token({"sub": "1", "ver": 1})
    r = env.get("/auth/me", headers={"Authorization": f"Bearer {expired}"})
    assert r.status_code == 401
    assert env.get("/auth/me", headers=_bearer(tokens)).status_code == 200


def test_legacy_token_without_expiry_is_rejected(env):
    from jose import jwt
    _session(env)
    legacy = jwt.encode({"sub": "1"}, "test-secret", algorithm="HS256")
    r = env.get("/auth/me", headers={"Authorization": f"Bearer {legacy}"})
    assert r.status_code == 401


def test_refresh_rotates_and_keeps_user_logged_in(env):
    first = _session(env)
    r = env.post("/auth/refresh", json={"refresh_token": first["refresh_token"]})
    assert r.status_code == 200, r.text
    second = r.json()
    assert second["refresh_token"] != first["refresh_token"]
    assert env.get("/auth/me", headers=_bearer(second)).json()["username"] == "ayse"
    # Yeni anahtar da yenilenebilir.
    r = env.post("/auth/refresh", json={"refresh_token": second["refresh_token"]})
    assert r.status_code == 200


def test_unknown_refresh_token_is_rejected(env):
    _session(env)
    r = env.post("/auth/refresh", json={"refresh_token": "uydurma"})
    assert r.status_code == 401
    assert "giriş" in r.json()["detail"]


def test_expired_refresh_token_is_rejected(env):
    tokens = _session(env)
    from datetime import datetime, timedelta, timezone
    db = env.Session()
    row = db.query(RefreshToken).first()
    row.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
    db.commit()
    db.close()
    r = env.post("/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    assert r.status_code == 401


def test_reused_refresh_token_within_grace_is_tolerated(env):
    # Ağ koptu, uygulama cevabı alamadı ve aynı anahtarı yeniden gönderdi.
    first = _session(env)
    assert env.post("/auth/refresh", json={"refresh_token": first["refresh_token"]}).status_code == 200
    r = env.post("/auth/refresh", json={"refresh_token": first["refresh_token"]})
    assert r.status_code == 200
    assert env.get("/auth/me", headers=_bearer(r.json())).status_code == 200


def test_reused_old_refresh_token_logs_out_everywhere(env):
    from datetime import datetime, timedelta, timezone
    first = _session(env)
    second = env.post("/auth/refresh", json={"refresh_token": first["refresh_token"]}).json()
    db = env.Session()
    row = db.query(RefreshToken).filter(
        RefreshToken.token_hash == refresh_tokens.hash_token(first["refresh_token"])).one()
    row.rotated_at = datetime.now(timezone.utc) - timedelta(
        seconds=refresh_tokens.ROTATION_GRACE_SECONDS + 5)
    db.commit()
    db.close()
    # Çalınmış eski anahtar kullanılmaya çalışılıyor.
    r = env.post("/auth/refresh", json={"refresh_token": first["refresh_token"]})
    assert r.status_code == 401
    # Güvenlik için gerçek kullanıcının oturumu da kapanır.
    assert env.post("/auth/refresh", json={"refresh_token": second["refresh_token"]}).status_code == 401
    assert env.get("/auth/me", headers=_bearer(second)).status_code == 401


def test_logout_revokes_only_this_device(env):
    phone = _session(env)
    tablet = _login(env).json()
    r = env.post("/auth/logout", json={"refresh_token": phone["refresh_token"]})
    assert r.status_code == 200
    assert env.post("/auth/refresh", json={"refresh_token": phone["refresh_token"]}).status_code == 401
    assert env.post("/auth/refresh", json={"refresh_token": tablet["refresh_token"]}).status_code == 200
    # Bilinmeyen anahtarla çıkış da sessizce başarılı.
    assert env.post("/auth/logout", json={"refresh_token": "yok"}).status_code == 200


def test_logout_all_devices(env):
    phone = _session(env)
    tablet = _login(env).json()
    assert env.post("/auth/logout-all").status_code == 401  # giriş gerekir
    r = env.post("/auth/logout-all", headers=_bearer(phone))
    assert r.status_code == 200
    for t in (phone, tablet):
        # Erişim anahtarları süreleri dolmadan da geçersiz olur.
        assert env.get("/auth/me", headers=_bearer(t)).status_code == 401
        assert env.post("/auth/refresh", json={"refresh_token": t["refresh_token"]}).status_code == 401
    # Yeniden giriş normal çalışır.
    again = _login(env).json()
    assert env.get("/auth/me", headers=_bearer(again)).status_code == 200


def test_change_password_logs_out_other_devices(env):
    phone = _session(env)
    tablet = _login(env).json()
    r = env.post("/auth/change-password", headers=_bearer(phone), json={
        "current_password": "sifre123", "new_password": "yeniSifre1",
    })
    assert r.status_code == 200, r.text
    fresh = r.json()
    # Bu cihaz yeni anahtarlarla oturumda kalır.
    assert env.get("/auth/me", headers=_bearer(fresh)).status_code == 200
    assert env.post("/auth/refresh", json={"refresh_token": fresh["refresh_token"]}).status_code == 200
    # Diğer cihaz düşer.
    assert env.get("/auth/me", headers=_bearer(tablet)).status_code == 401
    assert env.post("/auth/refresh", json={"refresh_token": tablet["refresh_token"]}).status_code == 401


def test_reset_password_logs_out_everywhere(env):
    tokens = _session(env)
    env.post("/auth/forgot-password", json={"email": "ayse@ornek.com"})
    r = env.post("/auth/reset-password", json={
        "email": "ayse@ornek.com", "code": _last_code(env, "reset"),
        "new_password": "yeniSifre1",
    })
    assert r.status_code == 200
    assert env.get("/auth/me", headers=_bearer(tokens)).status_code == 401
    assert env.post("/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401


def test_verify_email_does_not_open_session_for_verified_account(env):
    # Önceden doğrulanmış hesaba kod sorulmadan oturum açılabiliyordu.
    _session(env)
    r = env.post("/auth/verify-email", json={"email": "ayse@ornek.com", "code": "000000"})
    assert r.status_code == 400
    assert "access_token" not in r.json()


def test_old_refresh_rows_are_cleaned_up(env):
    from datetime import datetime, timedelta, timezone
    _session(env)
    db = env.Session()
    row = db.query(RefreshToken).first()
    row.expires_at = datetime.now(timezone.utc) - timedelta(days=1)
    db.commit()
    db.close()
    _login(env)  # yeni oturum açılırken eskiler temizlenir
    db = env.Session()
    assert db.query(RefreshToken).count() == 1
    db.close()


def test_register_is_rate_limited_per_address(env):
    for i in range(10):
        r = _register(env, email=f"k{i}@ornek.com", username=f"kisi{i}")
        assert r.status_code == 201, r.text
    r = _register(env, email="k10@ornek.com", username="kisi10")
    assert r.status_code == 429
