"""Giyim geçmişi ayrıntısı (puan, yorum, silinen parça) ve bir parçanın
yer aldığı en iyi kombinler. Bellek içi SQLite; CLIP yüklenmez."""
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

    def add(category, main, hue=10, sat=50, light=50, dirty=False):
        item = Clothing(user_id=user.id, category=category, main_category=main,
                        season="tum", hue=hue, saturation=sat, lightness=light,
                        is_dirty=dirty)
        db.add(item)
        db.commit()
        db.refresh(item)
        return item.id

    return client, db, add


def test_wear_detail_has_scores_and_marks_removed_piece(ctx):
    client, db, add = ctx
    top = add("tshirt", "ust", hue=0, sat=0, light=95)
    bottom = add("jean", "alt", hue=220, sat=60, light=35)
    shoes = add("sneaker", "ayakkabi", hue=0, sat=0, light=95)
    entry = client.post("/wear/", json={"clothing_ids": [top, bottom, shoes]}).json()

    detail = client.get(f"/wear/{entry['id']}/detail").json()
    assert detail["score"] is not None
    assert detail["removed_ids"] == []
    assert isinstance(detail["reasons"], list)

    # Giyilmiş parça silinince arşivlenir; ayrıntıda "kaldırıldı" görünür.
    assert client.delete(f"/clothes/{shoes}").status_code == 204
    detail = client.get(f"/wear/{entry['id']}/detail").json()
    assert detail["removed_ids"] == [shoes]
    removed = [c for c in detail["entry"]["clothes"] if c["id"] == shoes][0]
    assert removed["deleted_at"] is not None
    assert detail["score"] is not None  # giyildiği haliyle puanlanır


def test_wear_detail_404_for_unknown(ctx):
    client, _, _ = ctx
    assert client.get("/wear/999/detail").status_code == 404


def test_outfits_with_item_contain_the_item(ctx):
    client, _, add = ctx
    target = add("etek", "alt", hue=30, sat=30, light=80, dirty=True)
    for i in range(3):
        add("tshirt", "ust", hue=i * 100, sat=40, light=50)
    add("bluz", "ust", hue=0, sat=0, light=95)
    add("sneaker", "ayakkabi", hue=0, sat=0, light=95)
    add("jean", "alt", hue=220, sat=60, light=35)

    res = client.get(f"/outfits/with-item/{target}?limit=3")
    assert res.status_code == 200
    outfits = res.json()
    assert 1 <= len(outfits) <= 3
    for o in outfits:
        assert target in [c["id"] for c in o["clothes"]]
    scores = [o["score"] for o in outfits]
    assert scores == sorted(scores, reverse=True)


def test_outfits_with_item_404(ctx):
    client, _, _ = ctx
    assert client.get("/outfits/with-item/12345").status_code == 404
