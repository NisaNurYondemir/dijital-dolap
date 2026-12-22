"""Hesap silme: kullanıcıya ait her kayıt ve dosya gider, başkasınınki kalır."""
import os
from datetime import datetime, timedelta, timezone

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, event, func, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

import account_deletion
import auth
import contributions
from database import Base
from models.calendar_event import CalendarEvent
from models.clothing import Clothing
from models.occasion import OccasionGroup
from models.outfit import Outfit, OutfitFeedback, WearHistory
from models.user import EmailCode, RefreshToken, User
from routers import auth_router as ar

HEX = "ab" * 16


@pytest.fixture
def env(monkeypatch, tmp_path):
    monkeypatch.setattr(auth, "SECRET_KEY", "test-secret")
    monkeypatch.setattr(ar, "_login_limiter", ar.RateLimiter(5, 900))
    monkeypatch.setattr(account_deletion, "UPLOAD_DIR", tmp_path / "uploads")
    monkeypatch.setattr(contributions, "CONTRIB_DIR", tmp_path / "katki")
    engine = create_engine("sqlite://", poolclass=StaticPool,
                           connect_args={"check_same_thread": False})
    # PostgreSQL gibi: yabancı anahtar ihlali hata versin.
    event.listen(engine, "connect",
                 lambda c, _: c.execute("PRAGMA foreign_keys=ON"))
    Base.metadata.create_all(engine)
    Session = sessionmaker(bind=engine, autoflush=False)

    def _db():
        with Session() as db:
            yield db

    app = FastAPI()
    app.include_router(ar.router)
    app.dependency_overrides[auth.get_db] = _db
    client = TestClient(app)
    client.Session = Session
    client.uploads = tmp_path / "uploads"
    for folder in account_deletion.PHOTO_FOLDERS:
        (client.uploads / folder).mkdir(parents=True, exist_ok=True)
    return client


def _full_account(env, uid):
    """Her tabloda ve her klasörde kaydı olan bir hesap kurar."""
    now = datetime.now(timezone.utc)
    files = [f"{uid}_{HEX}.png", f"eski{uid}.png", f"tmp/{uid}_{HEX}.png",
             f"tmp/{uid}_{HEX}.png.json", f"wear/{uid}_{HEX}.jpg",
             f"avatars/{uid}_{HEX}.jpg"]
    for name in files:
        (env.uploads / name).write_bytes(b"x")
    shared = contributions.CONTRIB_DIR / str(uid)
    shared.mkdir(parents=True)
    (shared / "1.png").write_bytes(b"x")
    with env.Session() as db:
        user = User(id=uid, email=f"k{uid}@ornek.com", username=f"kisi{uid}",
                    hashed_password=auth.hash_password("sifre123"),
                    email_verified=True, avatar_path=f"uploads/avatars/{uid}_{HEX}.jpg")
        db.add(user)
        db.flush()
        group = OccasionGroup(user_id=uid, name="Okul")
        tops = [Clothing(user_id=uid, category="tshirt", main_category="ust", season="yaz",
                         image_path=path)
                for path in (f"uploads/{uid}_{HEX}.png", f"uploads\\eski{uid}.png")]
        db.add_all([group, *tops])
        db.flush()
        party = CalendarEvent(user_id=uid, title="Düğün", event_date=now,
                              occasion_group_id=group.id)
        db.add(party)
        db.flush()
        outfit = Outfit(user_id=uid, clothes=tops, groups=[group],
                        reserved_event_id=party.id)
        db.add(outfit)
        db.flush()
        db.add_all([
            WearHistory(user_id=uid, outfit_id=outfit.id, clothes=tops,
                        occasion_group_id=group.id,
                        photo_path=f"uploads/wear/{uid}_{HEX}.jpg"),
            OutfitFeedback(user_id=uid, item_key="1-2", clothing_ids=[1, 2], liked=True),
            EmailCode(user_id=uid, purpose="verify", code_hash="x", expires_at=now),
            RefreshToken(user_id=uid, token_hash=f"t{uid}", created_at=now,
                         expires_at=now + timedelta(days=1)),
        ])
        db.commit()
        return {"Authorization": f"Bearer {auth.access_token_for(user)}"}


def _row_counts(env):
    with env.Session() as db:
        return {t.name: db.scalar(select(func.count()).select_from(t))
                for t in Base.metadata.sorted_tables}


def _files(env):
    return {f.relative_to(env.uploads).as_posix()
            for f in env.uploads.rglob("*") if f.is_file()}


def test_deletes_everything_of_this_user_only(env):
    # 1 ve 11: "1_" ile başlayan dosya araması 11'in dosyalarını almamalı.
    _full_account(env, 11)
    rows, files = _row_counts(env), _files(env)
    assert all(rows.values()), f"testte boş tablo var: {rows}"
    headers = _full_account(env, 1)

    r = env.post("/auth/delete-account", headers=headers, json={"password": "sifre123"})
    assert r.status_code == 200, r.text
    assert _row_counts(env) == rows
    assert _files(env) == files
    assert not (contributions.CONTRIB_DIR / "1").exists()
    assert (contributions.CONTRIB_DIR / "11" / "1.png").exists()

    # Eski oturum düşer, aynı e-posta yeniden kullanılabilir.
    assert env.get("/auth/me", headers=headers).status_code == 401
    assert env.post("/auth/login", data={
        "username": "k1@ornek.com", "password": "sifre123"}).status_code == 401


def test_wrong_password_or_no_login_deletes_nothing(env):
    headers = _full_account(env, 1)
    rows, files = _row_counts(env), _files(env)
    assert env.post("/auth/delete-account", json={"password": "sifre123"}).status_code == 401
    for _ in range(5):
        r = env.post("/auth/delete-account", headers=headers, json={"password": "yanlis"})
        assert r.status_code == 400
    r = env.post("/auth/delete-account", headers=headers, json={"password": "sifre123"})
    assert r.status_code == 429
    assert _row_counts(env) == rows and _files(env) == files


def test_database_error_keeps_files(env, monkeypatch):
    _full_account(env, 1)
    files = _files(env)
    with env.Session() as db:
        user = db.get(User, 1)
        monkeypatch.setattr(db, "commit", lambda: (_ for _ in ()).throw(RuntimeError("db")))
        with pytest.raises(RuntimeError):
            account_deletion.delete_account(db, user)
    assert _files(env) == files
    with env.Session() as db:
        assert db.get(User, 1) is not None
