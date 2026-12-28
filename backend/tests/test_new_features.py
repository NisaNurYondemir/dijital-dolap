"""Dolap istatistikleri, elden çıkarma, valiz, beğendim/beğenmedim ve sabah
bildirimi. Saf mantık + bellek içi SQLite uç noktaları (ağ yok)."""
import os
import sys
import types
from datetime import date, datetime, timedelta, timezone
from types import SimpleNamespace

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
from feedback import apply_feedback, disliked_sets, feedback_key, liked_sets  # noqa: E402
from models import calendar_event, occasion  # noqa: E402,F401
from models.clothing import Clothing  # noqa: E402
from models.outfit import WearHistory  # noqa: E402
from models.user import User  # noqa: E402
from packing import TripDay, build_packing, parse_trip  # noqa: E402
from routers import insights_router, outfit_router, packing_router  # noqa: E402
from style_profile import StyleFeedback, StyleItem, build_style_profile  # noqa: E402
from suggestion import suggest_outfits  # noqa: E402
from user_prefs import OutfitPrefs  # noqa: E402
from wardrobe_stats import (  # noqa: E402
    ItemStat, color_distribution, declutter_candidates, least_worn, long_unworn,
    months_text,
)

NOW = datetime(2026, 12, 16, 9, tzinfo=timezone.utc)


def ago(days):
    return NOW - timedelta(days=days)


# ---- İstatistik ve bağış (saf) -------------------------------------------

def test_long_unworn_counts_since_last_wear_or_added_date():
    items = [
        ItemStat(1, "kazak", created_at=ago(400), wear_count=3, last_worn=ago(100)),
        ItemStat(2, "jean", created_at=ago(120), wear_count=0),
        ItemStat(3, "tshirt", created_at=ago(10), wear_count=0),        # yeni
        ItemStat(4, "gomlek", created_at=ago(300), wear_count=5, last_worn=ago(5)),
    ]
    out = long_unworn(items, NOW)
    assert [d["id"] for d in out] == [2, 1]
    assert out[1]["message"] == "3 aydır giymedin"
    assert out[0]["never_worn"] and "hiç giymedin" in out[0]["message"]


def test_least_worn_and_colors():
    items = [
        ItemStat(1, "kazak", color_name="Siyah", wear_count=9),
        ItemStat(2, "jean", color_name="Siyah", wear_count=1, last_worn=ago(3)),
        ItemStat(3, "tshirt", color_name="Beyaz", wear_count=2),
        ItemStat(4, "etek", color_name="Kırmızı", wear_count=0),
    ]
    assert [i.id for i in least_worn(items, exclude={1})] == [2, 3]
    colors = color_distribution(items)
    assert colors[0] == {**colors[0], "name": "Siyah", "count": 2, "share": 0.5}
    assert months_text(400) == "1 yıldır" and months_text(65) == "2 aydır"


def test_declutter_rules_and_snooze():
    items = [
        # tüm mevsim, 7 aydır giyilmedi -> öner
        ItemStat(1, "tshirt", season="tum", created_at=ago(500), wear_count=2, last_worn=ago(210)),
        # mevsimlik, 7 ay -> henüz değil (bir yıl beklenir)
        ItemStat(2, "mont", season="kis", created_at=ago(500), wear_count=4, last_worn=ago(210)),
        # düşük puan
        ItemStat(3, "gomlek", created_at=ago(200), wear_count=3, last_worn=ago(40), avg_rating=1.7),
        # "Tutuyorum" denmiş
        ItemStat(4, "jean", created_at=ago(500), wear_count=0, snoozed_until=NOW + timedelta(days=10)),
        # yeni eklenmiş, hiç giyilmemiş -> önerme
        ItemStat(5, "etek", created_at=ago(20), wear_count=0),
    ]
    ids = [c["id"] for c in declutter_candidates(items, NOW)]
    assert set(ids) == {1, 3}
    low = next(c for c in declutter_candidates(items, NOW) if c["id"] == 3)
    assert "1.7 puan" in low["reasons"][0]


def test_declutter_duplicates_pick_least_worn():
    items = [
        ItemStat(i, "tshirt", color_name="Beyaz", created_at=ago(400),
                 wear_count=w, last_worn=ago(d) if w else None)
        for i, w, d in [(1, 10, 2), (2, 6, 5), (3, 1, 120)]
    ]
    out = declutter_candidates(items, NOW)
    assert [c["id"] for c in out] == [3]
    assert "Aynı renkte 2 tişört daha var" in out[0]["reasons"][0]


# ---- Beğendim / beğenmedim (saf) -----------------------------------------

def _item(i, category, main, hue=0, sat=0, light=50, **kw):
    base = dict(
        id=i, category=category, main_category=main, season="tum", hue=hue,
        saturation=sat, lightness=light, color_name=None, palette=None,
        pattern=None, pattern_scale=None, is_wearable=True, is_dirty=False,
        needs_ironing=False, is_ironed=False, rain_sensitive=False,
    )
    base.update(kw)
    return SimpleNamespace(**base)


def _wardrobe():
    return [
        _item(1, "tshirt", "ust", light=95),
        _item(2, "gomlek", "ust", hue=210, sat=40, light=60),
        _item(3, "jean", "alt", hue=220, sat=60, light=35),
        _item(4, "pantolon", "alt", light=15),
    ]


def test_disliked_outfit_is_never_suggested_again():
    clothes = _wardrobe()
    first = suggest_outfits(clothes, limit=4, include_shoes=False)
    ids = frozenset(i.id for i in first[0].items)
    rows = [SimpleNamespace(clothing_ids=list(ids), liked=False)]
    again = suggest_outfits(clothes, limit=4, include_shoes=False,
                            disliked=disliked_sets(rows))
    assert ids not in {frozenset(i.id for i in s.items) for s in again}
    assert len(again) == len(first) - 1


def test_liked_pair_moves_outfit_up():
    clothes = _wardrobe()
    base = suggest_outfits(clothes, limit=4, include_shoes=False)
    last = base[-1]
    history, pairs = {}, {}
    apply_feedback(history, pairs, [SimpleNamespace(
        clothing_ids=[i.id for i in last.items], liked=True)])
    rows = [SimpleNamespace(clothing_ids=[i.id for i in last.items], liked=True)]
    ranked = suggest_outfits(clothes, limit=4, include_shoes=False,
                             history=history, pair_history=pairs,
                             liked=liked_sets(rows))
    keys = [{i.id for i in r.items} for r in ranked]
    liked_at = keys.index({i.id for i in last.items})
    assert liked_at < len(base) - 1          # sondan yukarı çıktı
    assert ranked[liked_at].reasons[0] == "Daha önce beğendiğin kombin"
    assert "Beğendiğin kombinlere benziyor" in ranked[liked_at].reasons
    assert feedback_key([3, 1, 3]) == "1-3"


def test_feedback_feeds_style_profile_without_wiping_it():
    items = [StyleItem(1, "kazak", hue=0, saturation=0), StyleItem(2, "etek", hue=0, saturation=70)]
    liked = [StyleFeedback([1, 2], True)] * 6
    profile = build_style_profile(items, [], [], feedback=liked)
    assert profile.liked_total == 6 and profile.evidence == 3
    assert {c.name for c in profile.top_categories} == {"kazak", "etek"}
    # Beğenmeme payı düşürür ama sıfırın altına itmez
    mixed = build_style_profile(items, [], [], feedback=liked + [StyleFeedback([2], False)] * 30)
    assert [c.name for c in mixed.top_categories] == ["kazak"]


# ---- Valiz (saf) --------------------------------------------------------

def test_parse_trip_variants():
    assert parse_trip("3 gün İstanbul").days == 3
    assert parse_trip("3 gün İstanbul").city == "İstanbul"
    assert (parse_trip("İstanbul'a 5 günlük").days, parse_trip("İstanbul'a 5 günlük").city) == (5, "İstanbul")
    assert parse_trip("hafta sonu Ankara").days == 2
    assert parse_trip("İzmir 2 gece").days == 3
    assert parse_trip("Antalya").days is None


def test_packing_reuses_bottoms_and_shoes_and_adds_scarf_for_hijab():
    clothes = [
        _item(1, "tshirt", "ust", light=95),
        _item(2, "gomlek", "ust", hue=210, sat=40, light=60),
        _item(3, "bluz", "ust", hue=30, sat=30, light=80),
        _item(4, "jean", "alt", hue=220, sat=60, light=35),
        _item(5, "pantolon", "alt", light=15),
        _item(6, "sneaker", "ayakkabi", light=95),
        _item(7, "bot", "ayakkabi", light=20),
        _item(8, "loafer", "ayakkabi", hue=25, sat=40, light=35),
        _item(9, "sal", "aksesuar", hue=30, sat=20, light=70),
        _item(10, "sort", "alt", light=60),
    ]
    days = [TripDay(date(2026, 12, 20) + timedelta(days=i), season="kis") for i in range(3)]
    prefs = OutfitPrefs.from_raw(hijab=True, exclusions={"all": ["sort"]})
    res = build_packing(clothes, days, prefs=prefs)
    tops = [i for i in res.items if i.main_category == "ust"]
    shoes = [i for i in res.items if i.main_category == "ayakkabi"]
    assert len(tops) == 3                  # 3 gün, üst tekrar etmez
    assert len(shoes) <= 2
    assert all(any(i.category == "sal" for i in p.items) for p in res.days)
    assert all(i.category != "sort" for i in res.items)   # kesin kural
    assert "Yedek bir şal" in res.extras and "Çorap × 3" in res.extras


# ---- Uç noktalar --------------------------------------------------------

@pytest.fixture
def ctx():
    engine = create_engine(
        "sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    Session = sessionmaker(bind=engine, autoflush=False, autocommit=False)
    db = Session()
    user = User(email="a@example.com", username="a", hashed_password="x")
    db.add(user)
    db.commit()
    db.refresh(user)

    def _db():
        s = Session()
        try:
            yield s
        finally:
            s.close()

    app = FastAPI()
    for r in (outfit_router, insights_router, packing_router):
        app.include_router(r.router)
    app.dependency_overrides[get_db] = _db
    app.dependency_overrides[get_current_user] = lambda: Session().get(User, user.id)
    client = TestClient(app)

    def add(category, main, created_days=400, **kw):
        item = Clothing(user_id=user.id, category=category, main_category=main,
                        season="tum", hue=kw.pop("hue", 0), saturation=kw.pop("sat", 0),
                        lightness=kw.pop("light", 50), created_at=ago(created_days), **kw)
        db.add(item)
        db.commit()
        db.refresh(item)
        return item

    return client, db, add, user


def test_feedback_endpoint_flags_and_excludes(ctx):
    client, _, add, _ = ctx
    add("tshirt", "ust", light=95)
    add("gomlek", "ust", hue=210, sat=40, light=60)
    add("jean", "alt", hue=220, sat=60, light=35)
    add("pantolon", "alt", light=15)
    first = client.get("/outfits/suggest?include_shoes=false").json()
    a = [c["id"] for c in first[0]["clothes"]]
    b = [c["id"] for c in first[1]["clothes"]]
    assert client.post("/outfits/feedback", json={"clothing_ids": a, "liked": True}).json()["liked_total"] == 1
    res = client.post("/outfits/feedback", json={"clothing_ids": b, "liked": False}).json()
    assert res["disliked_total"] == 1
    again = client.get("/outfits/suggest?include_shoes=false").json()
    keys = [sorted(c["id"] for c in s["clothes"]) for s in again]
    assert sorted(b) not in keys
    liked = [s for s in again if sorted(c["id"] for c in s["clothes"]) == sorted(a)]
    assert liked and liked[0]["liked"] is True
    # geri al
    client.post("/outfits/feedback", json={"clothing_ids": b, "liked": None})
    keys = [sorted(c["id"] for c in s["clothes"])
            for s in client.get("/outfits/suggest?include_shoes=false").json()]
    assert sorted(b) in keys
    style = client.get("/insights/style").json()
    assert style["liked_total"] == 1


def test_dashboard_stats_and_declutter_flow(ctx):
    client, db, add, user = ctx
    old = add("tshirt", "ust", color_name="Beyaz", light=95)
    add("jean", "alt", color_name="Lacivert", hue=220, sat=60, light=35, created_days=5)
    wear = WearHistory(user_id=user.id, worn_at=ago(200), rating=4)
    wear.clothes = [db.get(Clothing, old.id)]
    db.add(wear)
    db.commit()

    d = client.get("/insights/wardrobe").json()
    assert [i["id"] for i in d["long_unworn"]] == [old.id]
    assert {c["name"] for c in d["colors"]} == {"Beyaz", "Lacivert"}
    assert d["active_share_90"] == 0.0
    assert any("3 aydır giymedin" in line for line in d["insight_lines"])

    dec = client.get("/insights/declutter").json()
    assert [c["id"] for c in dec["candidates"]] == [old.id]
    assert dec["removed"]["total"] == 0

    assert client.post(f"/insights/declutter/{old.id}", json={"action": "tut"}).json()["status"] == "kept"
    assert client.get("/insights/declutter").json()["candidates"] == []
    out = client.post(f"/insights/declutter/{old.id}", json={"action": "bagis"}).json()
    assert out["removed"]["counts"]["bagis"] == 1
    d = client.get("/insights/wardrobe").json()
    assert d["totals"]["items"] == 1          # bağışlanan dolaptan çıktı
    assert client.post(f"/insights/declutter/{old.id}", json={"action": "bagis"}).status_code == 404
    assert client.get("/insights/declutter").json()["removed"]["total"] == 1


def test_packing_endpoint_without_network(ctx, monkeypatch):
    client, _, add, user = ctx
    from weather import DayForecast
    add("tshirt", "ust", light=95)
    add("gomlek", "ust", hue=210, sat=40, light=60)
    add("jean", "alt", hue=220, sat=60, light=35)
    add("sneaker", "ayakkabi", light=95)
    add("mont", "dis", light=20)
    monkeypatch.setattr(packing_router, "geocode", lambda name, count=1: [
        {"name": "İstanbul", "latitude": 41.0, "longitude": 29.0}])
    start = datetime.now(packing_router.TR_TZ).date() + timedelta(days=1)
    monkeypatch.setattr(packing_router, "fetch_daily_forecast", lambda lat, lon, days=16: [
        DayForecast((start + timedelta(days=i)).isoformat(), 6, 1, 61, "yağmurlu")
        for i in range(3)])
    res = client.post("/packing/plan", json={"text": "2 gün İstanbul"}).json()
    assert res["city"] == "İstanbul" and res["days"] == 2 and res["has_forecast"]
    assert len(res["day_plans"]) == 2 and all(p["item_ids"] for p in res["day_plans"])
    assert "Şemsiye" in res["extras"]
    assert any(i["category"] == "mont" for i in res["items"])     # soğuk+yağmur


def test_morning_message_mentions_temperature_and_items(ctx, monkeypatch):
    client, _, add, _ = ctx
    from weather import WeatherSummary
    add("kazak", "ust", color_name="Lacivert", hue=220, sat=60, light=30)
    add("pantolon", "alt", color_name="Siyah", light=10)
    add("bot", "ayakkabi", color_name="Siyah", light=10)
    monkeypatch.setattr(outfit_router, "fetch_weather", lambda lat, lon, city=None: WeatherSummary(
        temperature_c=4.2, precipitation_mm=0, wind_kmh=5, code=0, description="açık", city=city))
    res = client.get("/outfits/morning?lat=41&lon=29&city=İstanbul").json()
    assert res["title"].startswith("Günaydın! Bugün 4°C")
    assert "Sana şu kombini önerdim:" in res["body"]
    assert "lacivert kazak" in res["body"] and "siyah pantolon" in res["body"]
    assert res["outfit"]["clothes"]
