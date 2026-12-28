"""Kombinin en az parça kuralı ve çift olay koruması (uç noktalarla)."""
import os

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")

from datetime import date, datetime, timedelta, timezone
from types import SimpleNamespace

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

import auth
from calendar_insights import event_insights
from database import Base
from models.clothing import Clothing
from models.user import User
from outfit_rules import missing_piece_message
from suggestion import (
    DIRTY_SHOES_REASON, NO_EVENT_SHOES_REASON, NO_SHOES_REASON, suggest_outfits,
)
from routers import (
    event_router, occasion_router, outfit_router, weather_router,
)
from weather import DayForecast
from weekly_planner import DayRequest, build_weekly_plan


def item(category, main=None):
    return SimpleNamespace(category=category, main_category=main)


@pytest.mark.parametrize("categories, missing", [
    (["tshirt", "jean", "sneaker"], None),
    (["elbise", "topuklu"], None),
    (["tulum", "sneaker"], None),
    (["takim elbise", "gomlek", "ayakkabi"], None),
    (["tshirt", "sneaker"], "alt giyim"),
    (["jean", "sneaker"], "üst giyim"),
    (["tshirt", "jean"], "ayakkabı"),
    (["elbise", "canta"], "ayakkabı"),
    (["canta", "sneaker"], "üst ve alt giyim ya da elbise"),
    (["takim elbise", "ayakkabi"], "takım elbisenin içine bir üst"),
    (["takim elbise", "kemer"], "takım elbisenin içine bir üst, ayakkabı"),
])
def test_missing_piece_message(categories, missing):
    message = missing_piece_message([item(c) for c in categories])
    assert message == (f"Kombinde eksik: {missing}" if missing else None)


def test_unknown_piece_does_not_block():
    assert missing_piece_message([item("pelerin"), item("jean")]) is None


def test_shoes_are_not_required_when_wardrobe_has_none():
    assert missing_piece_message([item("tshirt"), item("jean")], has_shoes=False) is None
    message = missing_piece_message([item("tshirt"), item("kemer")], has_shoes=False)
    assert message == "Kombinde eksik: alt giyim"


def _piece(id, category, wearable=True):
    return SimpleNamespace(
        id=id, category=category, main_category=None, season="tum", hue=0,
        saturation=0, lightness=50, pattern=None, is_wearable=wearable)


def test_suggestions_without_any_shoes_carry_a_warning():
    body = [_piece(1, "tshirt"), _piece(2, "jean")]
    bare = suggest_outfits(body)
    assert [i.id for i in bare[0].items] == [1, 2]
    assert bare[0].reasons[0] == NO_SHOES_REASON
    dirty = suggest_outfits(body + [_piece(3, "sneaker", wearable=False)])
    assert dirty[0].reasons[0] == DIRTY_SHOES_REASON


def test_suggestions_without_fitting_shoes_carry_a_warning():
    formal = [_piece(1, "gomlek"), _piece(2, "pantolon"), _piece(3, "terlik")]
    result = suggest_outfits(formal, occasion_type="formal")
    assert [i.id for i in result[0].items] == [1, 2]
    assert result[0].reasons[0] == NO_EVENT_SHOES_REASON
    # Uygun ayakkabı varsa her kombine girer, uyarı çıkmaz.
    with_shoes = suggest_outfits(formal + [_piece(4, "ayakkabi")], occasion_type="formal")
    assert all(4 in {i.id for i in r.items} for r in with_shoes)
    assert NO_EVENT_SHOES_REASON not in with_shoes[0].reasons


def test_off_season_shoes_are_better_than_none():
    sandals = _piece(3, "sandalet")
    sandals.season = "yaz"
    result = suggest_outfits([_piece(1, "tshirt"), _piece(2, "jean"), sandals], season="kis")
    assert sandals in result[0].items


def test_weekly_plan_tells_dirty_shoes_from_no_shoes():
    day = date(2026, 12, 25)
    now = datetime(2026, 12, 25, 6, tzinfo=timezone.utc)
    body = [_piece(1, "tshirt"), _piece(2, "jean")]

    def plan(clothes):
        slot = build_weekly_plan([DayRequest(day=day)], clothes, now).days[0].slots[0]
        return slot.options

    assert NO_SHOES_REASON in plan(body)[0].reasons
    dirty = plan(body + [_piece(3, "sneaker", wearable=False)])
    assert DIRTY_SHOES_REASON in dirty[0].reasons


@pytest.fixture
def api():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False},
                           poolclass=StaticPool)
    Base.metadata.create_all(engine)
    Session = sessionmaker(bind=engine)
    db = Session()
    user = User(email="a@ornek.com", username="ayse", hashed_password="x",
                email_verified=True)
    db.add(user)
    db.commit()
    app = FastAPI()
    for r in (event_router, occasion_router, outfit_router, weather_router):
        app.include_router(r.router)
    app.dependency_overrides[auth.get_db] = lambda: db
    app.dependency_overrides[auth.get_current_user] = lambda: user

    def add(category, main):
        c = Clothing(user_id=user.id, category=category, main_category=main,
                     season="tum", hue=10, saturation=50, lightness=50)
        db.add(c)
        db.commit()
        return c.id

    yield TestClient(app), add
    db.close()


def test_incomplete_outfit_is_rejected_but_photo_outfit_is_kept(api):
    client, add = api
    top, bottom, shoes = add("tshirt", "ust"), add("jean", "alt"), add("sneaker", "ayakkabi")
    res = client.post("/outfits/", json={"clothing_ids": [top, shoes]})
    assert res.status_code == 422
    assert res.json()["detail"] == "Kombinde eksik: alt giyim"
    photo = client.post("/outfits/", json={"clothing_ids": [top, bottom], "from_photo": True})
    assert photo.status_code == 201
    # Kayıtlı eksik kombin düzenlenebilir; parçaları eksik hâle getirilemez.
    url = f"/outfits/{photo.json()['id']}"
    assert client.patch(url, json={"name": "Boydan"}).status_code == 200
    assert client.patch(url, json={"clothing_ids": [top, shoes]}).status_code == 422
    assert client.patch(url, json={"clothing_ids": [top, bottom, shoes]}).status_code == 200


def test_outfit_without_shoes_is_saved_only_when_wardrobe_has_none(api):
    client, add = api
    top, bottom, other = add("tshirt", "ust"), add("jean", "alt"), add("etek", "alt")
    assert client.post("/outfits/", json={"clothing_ids": [top, bottom]}).status_code == 201
    add("sneaker", "ayakkabi")
    res = client.post("/outfits/", json={"clothing_ids": [top, other]})
    assert res.status_code == 422 and res.json()["detail"] == "Kombinde eksik: ayakkabı"
    # Uygun ayakkabı bulunamadığı için ayakkabısız önerilen kombin kaydedilir.
    body = {"clothing_ids": [top, other], "from_suggestion": True}
    assert client.post("/outfits/", json=body).status_code == 201


def test_occasion_with_one_saved_outfit_still_gets_variety(api):
    client, add = api
    ids = [add(c, m) for c, m in [
        ("tshirt", "ust"), ("jean", "alt"), ("sneaker", "ayakkabi"),
        ("gomlek", "ust"), ("bluz", "ust"), ("pantolon", "alt")]]
    group = client.post("/occasions/", json={"name": "Gezi"}).json()["id"]
    saved = client.post("/outfits/", json={"clothing_ids": ids[:3], "occasion_ids": [group]})
    assert saved.status_code == 201
    res = client.get(f"/outfits/suggest?occasion_id={group}").json()
    assert len({frozenset(c["id"] for c in o["clothes"]) for o in res}) > 1


def test_weekly_plan_keeps_coat_on_cold_days_even_if_it_needs_a_wash():
    start = date(2026, 12, 25)
    days = [start + timedelta(days=i) for i in range(4)]
    forecast = {d.isoformat(): DayForecast(d.isoformat(), 6, -2, 3, "bulutlu") for d in days}
    clothes = [_piece(1, "tshirt"), _piece(2, "kazak"), _piece(3, "jean"),
               _piece(4, "bot"), _piece(5, "mont")]
    result = build_weekly_plan(
        [DayRequest(day=d) for d in days], clothes,
        datetime(2026, 12, 25, 6, tzinfo=timezone.utc),
        forecast=forecast, wear_budget={5: 2})
    slots = [d.slots[0] for d in result.days]
    assert all(5 in {i.id for i in s.options[0].items} for s in slots)
    assert [s.laundry_short for s in slots] == [False, False, True, True]


def _event(title="Mezuniyet", days=20):
    when = datetime.now(timezone.utc).replace(microsecond=0) + timedelta(days=days)
    return {"title": title, "kind": "mezuniyet", "event_date": when.isoformat()}


def test_same_event_sent_twice_is_created_once(api):
    client, _ = api
    body = _event()
    first = client.post("/events/", json=body).json()
    second = client.post("/events/", json=body)
    assert second.status_code == 201 and second.json()["id"] == first["id"]
    assert client.post("/events/", json=_event(days=21)).json()["id"] != first["id"]
    assert len(client.get("/events/").json()) == 2


def test_reserved_event_is_ready():
    now = datetime.now(timezone.utc)
    event = SimpleNamespace(id=7, title="Mezuniyet", kind="mezuniyet",
                            event_date=now + timedelta(days=20), occasion_group_id=None)
    assert event_insights([event], [], now)[0].ready is False
    insight = event_insights([event], [], now, reserved_event_ids={7})[0]
    assert insight.ready is True and "ayırdığın kombin hazır" in insight.message


def test_tomorrow_weather_uses_forecast(api, monkeypatch):
    client, _ = api
    days = [DayForecast("2026-12-25", 9, 5, 0, "açık"),
            DayForecast("2026-12-26", 4, -2, 73, "karlı")]
    monkeypatch.setattr(weather_router, "fetch_daily_forecast",
                        lambda lat, lon, days: days_list[:days])
    days_list = days
    res = client.get("/weather/day?lat=41&lon=29&city=Ankara").json()
    assert res["headline"] == "Yarın: karlı, -2–4°C"
    assert res["city"] == "Ankara" and res["needs_outerwear"] is True
    monkeypatch.setattr(weather_router, "fetch_daily_forecast", lambda lat, lon, days: days_list[:1])
    assert client.get("/weather/day?lat=41&lon=29").status_code == 502
