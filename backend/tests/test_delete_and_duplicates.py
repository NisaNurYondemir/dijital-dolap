"""Kıyafet silme (kombinlerle birlikte, geçmiş korunarak) ve çift kayıt
engelleme. Bellek içi SQLite; CLIP modeli yüklenmez (sahte modül)."""
import os
import sys
import types

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

# clothing_router CLIP'i içe aktarır; testte gerçek model yüklenmesin.
if "clip_category" not in sys.modules:
    stub = types.ModuleType("clip_category")
    stub.image_features = lambda *a, **k: None
    stub.predict_hierarchical = lambda *a, **k: {}
    sys.modules["clip_category"] = stub
if "pattern" not in sys.modules:
    stub = types.ModuleType("pattern")
    stub.predict_pattern_from_features = lambda *a, **k: None
    sys.modules["pattern"] = stub

from auth import get_current_user, get_db  # noqa: E402
from database import Base  # noqa: E402
from models import calendar_event, occasion  # noqa: E402,F401
from models.clothing import Clothing  # noqa: E402
from models.outfit import Outfit, WearHistory  # noqa: E402
from models.user import User  # noqa: E402
from routers import clothing_router, outfit_router, wear_router  # noqa: E402


@pytest.fixture
def ctx(tmp_path, monkeypatch):
    engine = create_engine(
        "sqlite://", connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    Session = sessionmaker(bind=engine, autoflush=False, autocommit=False)
    db = Session()
    user = User(email="a@example.com", username="a", hashed_password="x")
    db.add(user)
    db.commit()
    db.refresh(user)
    monkeypatch.setattr(clothing_router, "UPLOAD_DIR", tmp_path)

    def _db():
        s = Session()
        try:
            yield s
        finally:
            s.close()

    app = FastAPI()
    app.include_router(clothing_router.router)
    app.include_router(outfit_router.router)
    app.include_router(wear_router.router)
    app.dependency_overrides[get_db] = _db
    app.dependency_overrides[get_current_user] = lambda: Session().get(User, user.id)
    client = TestClient(app)

    def add(category, main):
        item = Clothing(user_id=user.id, category=category, main_category=main,
                        season="tum", hue=10, saturation=50, lightness=50)
        db.add(item)
        db.commit()
        db.refresh(item)
        return item.id

    return client, db, add


def test_delete_unworn_item_removes_its_outfits(ctx):
    client, db, add = ctx
    top, bottom = add("kazak", "ust"), add("jean", "alt")
    shoes = add("sneaker", "ayakkabi")
    r = client.post("/outfits/", json={"clothing_ids": [top, bottom, shoes]})
    assert r.status_code == 201
    assert client.delete(f"/clothes/{top}").status_code == 204
    db.expire_all()
    assert db.get(Clothing, top) is None
    assert db.query(Outfit).count() == 0
    assert db.get(Clothing, bottom) is not None


def test_delete_worn_item_keeps_history(ctx):
    client, db, add = ctx
    top, bottom = add("kazak", "ust"), add("jean", "alt")
    shoes = add("sneaker", "ayakkabi")
    outfit_id = client.post("/outfits/", json={"clothing_ids": [top, bottom, shoes]}).json()["id"]
    assert client.post("/wear/", json={"outfit_id": outfit_id}).status_code == 201
    assert client.delete(f"/clothes/{top}").status_code == 204

    ids = [c["id"] for c in client.get("/clothes/").json()]
    assert top not in ids and bottom in ids
    assert client.get(f"/clothes/{top}").status_code == 404
    history = client.get("/wear/").json()
    assert len(history) == 1
    assert {c["id"] for c in history[0]["clothes"]} == {top, bottom, shoes}
    db.expire_all()
    assert db.query(Outfit).count() == 0


def test_same_outfit_is_not_saved_twice(ctx):
    client, db, add = ctx
    top, bottom = add("kazak", "ust"), add("jean", "alt")
    shoes = add("sneaker", "ayakkabi")
    first = client.post("/outfits/", json={"clothing_ids": [top, bottom, shoes]}).json()
    second = client.post("/outfits/", json={"clothing_ids": [shoes, bottom, top]}).json()
    assert first["id"] == second["id"]
    assert db.query(Outfit).count() == 1


def test_same_wear_same_day_is_not_logged_twice(ctx):
    client, db, add = ctx
    top, bottom = add("kazak", "ust"), add("jean", "alt")
    for _ in range(3):
        r = client.post("/wear/", json={"clothing_ids": [top, bottom], "rating": 4})
        assert r.status_code == 201
    db.expire_all()
    assert db.query(WearHistory).count() == 1
    # Sayaç yalnızca bir kez arttı
    assert db.get(Clothing, top).wear_count_since_wash == 1


def test_multi_season_roundtrip_and_filter(ctx):
    client, db, add = ctx
    item = add("hirka", "dis")
    r = client.patch(f"/clothes/{item}", json={"season": "sonbahar,ilkbahar"})
    assert r.status_code == 200
    assert r.json()["season"] == "ilkbahar,sonbahar"
    assert [c["id"] for c in client.get("/clothes/?season=sonbahar").json()] == [item]
    assert client.get("/clothes/?season=yaz").json() == []
    assert client.patch(f"/clothes/{item}", json={"season": "bahar"}).status_code == 422
