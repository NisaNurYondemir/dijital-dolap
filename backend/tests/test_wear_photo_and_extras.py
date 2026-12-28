"""Giyilen kombine fotoğraf ekleme ve sonradan parça (atkı vb.) ekleme.
Bellek içi SQLite; CLIP yüklenmez."""
import os
import sys
import types

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")

from io import BytesIO

import pytest
from PIL import Image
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
import photo_store  # noqa: E402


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
    monkeypatch.setattr(photo_store, "PHOTO_DIR", tmp_path / "wear")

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

    return client, db, add, tmp_path


def _jpeg(w=800, h=1200):
    buf = BytesIO()
    Image.new("RGB", (w, h), (120, 60, 30)).save(buf, format="JPEG")
    return buf.getvalue()


def _suggested(client, add):
    top = add("tshirt", "ust", hue=0, sat=0, light=95)
    bottom = add("jean", "alt", hue=220, sat=60, light=35)
    scarf = add("atki", "aksesuar", hue=10, sat=70, light=40)
    entry = client.post("/wear/", json={"clothing_ids": [top, bottom]}).json()
    return entry, top, bottom, scarf


def test_add_extra_piece_marks_it_and_counts_wear(ctx):
    client, db, add, _ = ctx
    entry, top, bottom, scarf = _suggested(client, add)
    assert entry["extra_ids"] == []

    res = client.post(f"/wear/{entry['id']}/items",
                      json={"clothing_ids": [scarf, top]})
    assert res.status_code == 200, res.text
    body = res.json()
    assert {c["id"] for c in body["clothes"]} == {top, bottom, scarf}
    assert body["extra_ids"] == [scarf]  # zaten olan üst tekrar eklenmez

    db.expire_all()
    assert db.get(Clothing, scarf).wear_count_since_wash == 1
    assert db.get(Clothing, top).wear_count_since_wash == 1

    detail = client.get(f"/wear/{entry['id']}/detail").json()
    assert detail["entry"]["extra_ids"] == [scarf]
    listed = client.get("/wear/").json()
    assert listed[0]["extra_ids"] == [scarf]


def test_logging_same_suggestion_again_keeps_one_entry(ctx):
    client, _, add, _ = ctx
    entry, top, bottom, scarf = _suggested(client, add)
    client.post(f"/wear/{entry['id']}/items", json={"clothing_ids": [scarf]})
    again = client.post("/wear/", json={"clothing_ids": [top, bottom]}).json()
    assert again["id"] == entry["id"]
    assert len(client.get("/wear/").json()) == 1


def test_add_unknown_or_foreign_piece_is_404(ctx):
    client, _, add, _ = ctx
    entry, *_ = _suggested(client, add)
    res = client.post(f"/wear/{entry['id']}/items", json={"clothing_ids": [999]})
    assert res.status_code == 404
    assert client.post("/wear/999/items",
                       json={"clothing_ids": [1]}).status_code == 404


def test_remove_piece_keeps_at_least_one(ctx):
    client, db, add, _ = ctx
    entry, top, bottom, scarf = _suggested(client, add)
    client.post(f"/wear/{entry['id']}/items", json={"clothing_ids": [scarf]})

    res = client.delete(f"/wear/{entry['id']}/items/{scarf}")
    assert res.status_code == 200
    assert res.json()["extra_ids"] == []
    db.expire_all()
    assert db.get(Clothing, scarf).wear_count_since_wash == 0

    client.delete(f"/wear/{entry['id']}/items/{bottom}")
    res = client.delete(f"/wear/{entry['id']}/items/{top}")
    assert res.status_code == 422
    assert client.delete(
        f"/wear/{entry['id']}/items/{bottom}").status_code == 404


def test_photo_upload_replace_and_delete(ctx):
    client, _, add, tmp = ctx
    entry, *_ = _suggested(client, add)
    files = {"file": ("kombin.jpg", _jpeg(2400, 3600), "image/jpeg")}
    res = client.post(f"/wear/{entry['id']}/photo", files=files)
    assert res.status_code == 200, res.text
    first = res.json()["photo_path"]
    assert first.startswith("uploads/wear/")
    stored = tmp / "wear" / first.split("/")[-1]
    with Image.open(stored) as img:
        assert max(img.size) == 1600  # küçültülür, kırpılmaz
        assert img.size[0] < img.size[1]

    files = {"file": ("yeni.jpg", _jpeg(), "image/jpeg")}
    second = client.post(f"/wear/{entry['id']}/photo",
                         files=files).json()["photo_path"]
    assert second != first and not stored.exists()

    res = client.delete(f"/wear/{entry['id']}/photo")
    assert res.json()["photo_path"] is None
    assert not (tmp / "wear" / second.split("/")[-1]).exists()


def test_photo_rejects_non_image_and_entry_delete_cleans_file(ctx):
    client, _, add, tmp = ctx
    entry, *_ = _suggested(client, add)
    bad = {"file": ("x.jpg", b"not an image", "image/jpeg")}
    assert client.post(f"/wear/{entry['id']}/photo",
                       files=bad).status_code == 400

    files = {"file": ("kombin.jpg", _jpeg(), "image/jpeg")}
    path = client.post(f"/wear/{entry['id']}/photo",
                       files=files).json()["photo_path"]
    assert client.delete(f"/wear/{entry['id']}").status_code == 204
    assert not (tmp / "wear" / path.split("/")[-1]).exists()


def test_outfit_photo_upload_and_cleanup(ctx):
    """Boydan fotoğraftan kaydedilen kombine o fotoğraf kombin fotoğrafı olur."""
    client, _, add, tmp = ctx
    top = add("tshirt", "ust")
    jacket = add("ceket", "dis")
    outfit = client.post("/outfits/", json={"clothing_ids": [top, jacket],
                                           "from_photo": True}).json()
    assert outfit["photo_path"] is None

    files = {"file": ("boy.jpg", _jpeg(), "image/jpeg")}
    res = client.post(f"/outfits/{outfit['id']}/photo", files=files)
    assert res.status_code == 200, res.text
    path = res.json()["photo_path"]
    assert path.startswith("uploads/wear/")
    assert client.get(f"/outfits/{outfit['id']}").json()["photo_path"] == path

    stored = tmp / "wear" / path.split("/")[-1]
    assert stored.exists()
    res = client.delete(f"/outfits/{outfit['id']}/photo")
    assert res.json()["photo_path"] is None and not stored.exists()

    path = client.post(f"/outfits/{outfit['id']}/photo",
                       files=files).json()["photo_path"]
    assert client.delete(f"/outfits/{outfit['id']}").status_code == 204
    assert not (tmp / "wear" / path.split("/")[-1]).exists()
