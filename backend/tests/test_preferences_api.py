"""Ayarlar > Kombin tercihleri uç noktası ve tanıtım akışı bayrağı."""
import os

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

import auth
from database import Base
from models import calendar_event, clothing, occasion, outfit  # noqa: F401 (mapper)
from models.user import User
from routers import auth_router, settings_router


@pytest.fixture
def client():
    engine = create_engine(
        "sqlite://", connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine, tables=[User.__table__])
    Session = sessionmaker(bind=engine, autoflush=False, autocommit=False)
    db = Session()
    user = User(email="a@ornek.com", username="ayse", hashed_password="x",
                email_verified=True)
    db.add(user)
    db.commit()

    app = FastAPI()
    app.include_router(settings_router.router)
    app.include_router(auth_router.router)
    app.dependency_overrides[auth.get_db] = lambda: db
    app.dependency_overrides[auth.get_current_user] = lambda: user
    c = TestClient(app)
    c.user = user
    yield c
    db.close()


def test_yeni_kullanici_tanitim_akisini_gorur(client):
    me = client.get("/auth/me").json()
    assert me["onboarded"] is False and me["hijab"] is False
    prefs = client.get("/settings/preferences").json()
    assert prefs["onboarded"] is False
    assert prefs["exclusions"]["school"] == ["esofman", "esofmanust", "tayt"]
    opts = prefs["options"]
    assert {o["key"] for o in opts["styles"]} >= {"klasik", "gunluk", "spor"}
    assert [o["key"] for o in opts["palette"]] == ["sicak", "soguk", "notr"]
    assert "notr" not in {o["key"] for o in opts["avoid_colors"]}
    assert [o["key"] for o in opts["exclusion_occasions"]][0] == "all"
    assert opts["hijab_suggested_exclusions"] == ["sort", "atlet"]
    assert opts["repeat_days"] == [3, 7, 14, 30]
    assert prefs["schedule"] == {} and prefs["thermal"] is None


def test_tanitim_kaydedilir_ve_sonra_degistirilebilir(client):
    res = client.put("/settings/preferences", json={
        "hijab": True,
        "styles": ["klasik", "bilinmeyen"],
        "palette": ["notr"],
        "avoid_patterns": ["hayvan"],
        "thermal": "usur",
        "shoes": "rahat",
        "repeat_days": 7,
        "schedule": {"0": ["school"], "4": ["school", "sport"]},
        "exclusions": {"school": ["tayt", "esofman", "sort"], "all": ["atlet"]},
        "complete_onboarding": True,
    })
    assert res.status_code == 200, res.text
    body = res.json()
    assert body["hijab"] is True and body["onboarded"] is True
    assert body["styles"] == ["klasik"]
    assert body["exclusions"]["school"] == ["tayt", "esofman", "sort"]
    assert body["exclusions"]["all"] == ["atlet"]
    assert body["schedule"] == {"0": ["school"], "4": ["school", "sport"]}
    assert (body["thermal"], body["shoes"], body["repeat_days"]) == ("usur", "rahat", 7)
    assert body["avoid_patterns"] == ["hayvan"]
    assert client.get("/auth/me").json()["onboarded"] is True

    # Ayarlar'dan yalnızca tesettür kapatılır; diğerleri korunur.
    body = client.put("/settings/preferences", json={"hijab": False, "thermal": None}).json()
    assert body["hijab"] is False
    assert body["thermal"] is None and body["shoes"] == "rahat"
    assert body["styles"] == ["klasik"]
    assert body["exclusions"]["school"] == ["tayt", "esofman", "sort"]


def test_atla_da_tanitimi_kapatir(client):
    body = client.put("/settings/preferences", json={"complete_onboarding": True}).json()
    assert body["onboarded"] is True
    assert body["hijab"] is False
