"""'Bu hafta ne giysem' planlayıcısı: saf plan mantığı + uç noktalar."""
import os
import sys
import types
from datetime import date, datetime, timedelta, timezone
from types import SimpleNamespace

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")

import pytest

from suggestion import ItemHistory, group_of_item
from weather import DayForecast
from weekly_planner import (
    LONG_UNWORN_DAYS,
    DayRequest,
    PlanEvent,
    build_weekly_plan,
    forgotten_items,
)

NOW = datetime(2026, 12, 14, 9, 0, tzinfo=timezone.utc)
START = date(2026, 12, 14)   # Pazartesi


def _item(iid, category, main, season="tum", hue=0, sat=0, light=50, color=None):
    return SimpleNamespace(
        id=iid, category=category, main_category=main, is_wearable=True,
        season=season, hue=hue, saturation=sat, lightness=light,
        color_name=color,
    )


def _wardrobe():
    return [
        _item(1, "tshirt", "ust", light=95, color="beyaz"),
        _item(2, "gomlek", "ust", hue=210, sat=40, light=70, color="mavi"),
        _item(3, "kazak", "ust", hue=30, sat=30, light=60, color="bej"),
        _item(4, "jean", "alt", hue=220, sat=50, light=35, color="lacivert"),
        _item(5, "pantolon", "alt", light=15, color="siyah"),
        _item(6, "esofman", "alt", light=40, color="gri"),
        _item(7, "sneaker", "ayakkabi", light=95, color="beyaz"),
        _item(8, "bot", "ayakkabi", light=20, color="siyah"),
        _item(9, "elbise", "tek", hue=350, sat=60, light=45, color="bordo"),
        _item(10, "sweatshirt", "ust", light=50, color="gri"),
        _item(11, "mont", "dis", light=20, color="siyah", season="kis"),
    ]


def _week(events_by_offset=None, single=None):
    events_by_offset = events_by_offset or {}
    single = single or {}
    return [
        DayRequest(
            day=START + timedelta(days=i),
            events=events_by_offset.get(i, []),
            single_outfit=single.get(i, True),
        )
        for i in range(7)
    ]


def _history(worn_ids, days_ago=1):
    return {
        i: ItemHistory(wear_count=1, last_worn=NOW - timedelta(days=days_ago))
        for i in worn_ids
    }


def test_plans_seven_days_with_alternatives():
    result = build_weekly_plan(_week(), _wardrobe(), NOW)
    assert len(result.days) == 7
    assert [d.weekday for d in result.days][:2] == ["Pazartesi", "Salı"]
    for d in result.days:
        assert len(d.slots) == 1
        slot = d.slots[0]
        assert slot.title == "Günlük"
        assert slot.options, "her gün bir kombin olmalı"
        assert len(slot.options) > 1, "alternatifler de dönmeli"


def test_body_items_do_not_repeat_early_in_week():
    result = build_weekly_plan(_week(), _wardrobe(), NOW)
    first, second = (result.days[i].slots[0].options[0] for i in (0, 1))
    body = lambda o: {i.id for i in o.items if group_of_item(i) in ("ust", "alt", "elbise")}
    assert not body(first) & body(second)


def test_single_outfit_day_fits_every_event():
    events = {0: [PlanEvent("Okul", "casual"), PlanEvent("Spor", "sport")]}
    result = build_weekly_plan(_week(events), _wardrobe(), NOW)
    slots = result.days[0].slots
    assert len(slots) == 1
    slot = slots[0]
    assert slot.combined and slot.title == "Okul + Spor"
    ids = {i.id for i in slot.options[0].items}
    # Sporda jean/pantolon yok; okul da günlük: eşofman altı seçilmeli.
    assert 6 in ids and not ids & {4, 5}
    assert slot.options[0].reasons[0] == "Okul ve Spor için tek kombin"


def test_separate_outfits_when_not_single():
    events = {2: [PlanEvent("Okul", "casual"), PlanEvent("Romantik buluşma", "romantic")]}
    result = build_weekly_plan(_week(events, single={2: False}), _wardrobe(), NOW)
    slots = result.days[2].slots
    assert [s.title for s in slots] == ["Okul", "Romantik buluşma"]
    a, b = (s.options[0] for s in slots)
    assert {i.id for i in a.items} != {i.id for i in b.items}


def test_weather_drives_outerwear_and_headline():
    cold = DayForecast(date=START.isoformat(), max_c=4, min_c=-2, code=71,
                       description="karlı")
    result = build_weekly_plan(_week(), _wardrobe(), NOW,
                               forecast={START.isoformat(): cold})
    day = result.days[0]
    assert day.weather_headline.startswith("karlı")
    assert 11 in {i.id for i in day.slots[0].options[0].items}
    # Hava kartta ayrıca gösterildiği için nedenlerde tekrar edilmez.
    assert not any(r.startswith("Bugün hava") for r in day.slots[0].options[0].reasons)


def test_personal_history_prefers_highly_rated_pieces():
    history = {
        3: ItemHistory(wear_count=5, rating_sum=25, rating_count=5,
                       last_worn=NOW - timedelta(days=9)),
        5: ItemHistory(wear_count=5, rating_sum=25, rating_count=5,
                       last_worn=NOW - timedelta(days=9)),
        1: ItemHistory(wear_count=3, rating_sum=3, rating_count=3,
                       last_worn=NOW - timedelta(days=9)),
    }
    result = build_weekly_plan(
        _week(), _wardrobe(), NOW,
        signals=lambda gid: (history, None, None),
    )
    first = {i.id for i in result.days[0].slots[0].options[0].items}
    assert {3, 5} <= first


def test_bonus_prefers_never_worn_piece():
    from weekly_planner import build_bonus

    clothes = _wardrobe()
    worn = [i.id for i in clothes if i.id != 9]
    # Plan elbisesiz kurulur; +1 öneri hiç giyilmemiş elbiseyi bir güne yerleştirir.
    plan = build_weekly_plan(_week(), [c for c in clothes if c.id != 9], NOW)
    bonus = build_bonus(plan.days, clothes, NOW, {}, history=_history(worn))
    assert bonus is not None
    assert bonus.item.id == 9 and bonus.never_worn
    assert any(i.id == 9 for i in bonus.option.items)
    assert bonus.message.startswith("Hiç giymediğin bordo elbise için")
    assert bonus.slot_key.split("#")[0] == bonus.day.isoformat()


def test_forgotten_items_threshold_and_season():
    clothes = _wardrobe()
    history = _history([i.id for i in clothes], days_ago=10)
    history[2] = ItemHistory(wear_count=2, last_worn=NOW - timedelta(days=LONG_UNWORN_DAYS + 5))
    history[11] = ItemHistory(wear_count=2, last_worn=NOW - timedelta(days=200))
    # Yaz haftasında kışlık mont önerilmez; gömlek 50 gündür giyilmedi.
    found = forgotten_items(clothes, history, NOW, "yaz")
    assert [(t[0].id, t[1]) for t in found] == [(2, False)]
    assert found[0][2] == LONG_UNWORN_DAYS + 5
    # Kışın mont (200 gün) önce gelir.
    assert forgotten_items(clothes, history, NOW, "kis")[0][0].id == 11


def test_no_bonus_when_everything_recently_worn():
    clothes = _wardrobe()
    result = build_weekly_plan(
        _week(), clothes, NOW,
        global_history=_history([i.id for i in clothes], days_ago=LONG_UNWORN_DAYS - 1),
    )
    assert result.bonus is None


# --------------------------------------------------------------------------
# Spor / okul ayrımı, çamaşır bütçesi, ayrılmış ve kilitli yuvalar
# --------------------------------------------------------------------------

def _chosen_ids(result, day_index, slot_index=0):
    slot = result.days[day_index].slots[slot_index]
    return {i.id for i in slot.options[0].items} if slot.options else set()


def _all_option_ids(slot):
    return {i.id for o in slot.options for i in o.items}


def _sport_wardrobe():
    return _wardrobe() + [
        _item(20, "tayt", "alt", light=10, color="siyah"),
        _item(21, "esofmanust", "ust", light=30, color="gri"),
        _item(22, "etek", "alt", hue=0, sat=40, light=40, color="kirmizi"),
    ]


def test_school_and_work_never_get_sportswear():
    events = {
        i: [PlanEvent("Okul", "school")] if i % 2 == 0 else [PlanEvent("İş", "work")]
        for i in range(7)
    }
    result = build_weekly_plan(_week(events), _sport_wardrobe(), NOW)
    for d in result.days:
        for s in d.slots:
            assert s.options
            assert not _all_option_ids(s) & {6, 20, 21}, d.day


def test_sport_never_gets_skirt_or_shirt():
    events = {i: [PlanEvent("Spor", "sport")] for i in range(7)}
    result = build_weekly_plan(_week(events), _sport_wardrobe(), NOW)
    for d in result.days:
        for s in d.slots:
            for o in s.options:
                cats = {i.category for i in o.items}
                assert not cats & {"etek", "gomlek", "jean", "pantolon", "elbise"}


def test_piece_that_gets_dirty_is_not_suggested_again():
    clothes = _wardrobe()
    budget = {c.id: 1 for c in clothes if group_of_item(c) in ("ust", "alt", "elbise")}
    result = build_weekly_plan(_week(), clothes, NOW, wear_budget=budget)
    seen: set[int] = set()
    for i, d in enumerate(result.days):
        slot = d.slots[0]
        if slot.laundry_short:
            # Temiz parça bitti: not düşülür, plan yine de bir kombin verir.
            assert "çamaşır" in slot.note
            assert slot.options
            continue
        ids = _chosen_ids(result, i)
        body = {x for x in ids if x in budget}
        assert not body & seen, (d.day, body & seen)
        # Alternatifler de kirlenmiş parça içermez.
        assert not _all_option_ids(slot) & seen & set(budget)
        seen |= body


def test_two_wear_piece_can_repeat_once():
    clothes = _wardrobe()
    budget = {c.id: 2 for c in clothes}
    result = build_weekly_plan(_week(), clothes, NOW, wear_budget=budget)
    counts: dict[int, int] = {}
    for i, d in enumerate(result.days):
        if d.slots[0].laundry_short:
            continue
        for x in _chosen_ids(result, i):
            counts[x] = counts.get(x, 0) + 1
    assert counts and max(counts.values()) <= 2


def test_reserved_event_outfit_is_untouched_and_kept_clean():
    clothes = _wardrobe()
    by_id = {c.id: c for c in clothes}
    reserved = [by_id[2], by_id[5], by_id[8]]   # gömlek + pantolon + bot
    thursday = PlanEvent("Mülakat", "work", event_id=99,
                         reserved_items=reserved, reserved_outfit_id=7)
    budget = {2: 1, 5: 2}
    holds = [(START + timedelta(days=3), frozenset({2, 5, 8}))]
    result = build_weekly_plan(
        _week({3: [thursday]}), clothes, NOW,
        wear_budget=budget, holds=holds,
    )
    slot = result.days[3].slots[0]
    assert slot.fixed and slot.reserved_outfit_id == 7
    assert [i.id for i in slot.options[0].items] == [2, 5, 8]
    assert len(slot.options) == 1          # alternatif yok, dokunulmaz
    # Gömlek (1 giyiliş) perşembeye kadar hiç önerilmez; pantolon
    # (2 giyiliş) en fazla bir kez giyilir ki perşembeye temiz kalsın.
    before = [_all_option_ids(result.days[i].slots[0]) for i in range(3)]
    assert all(2 not in ids for ids in before)
    assert sum(5 in _chosen_ids(result, i) for i in range(3)) <= 1


def test_swap_replans_only_affected_later_days():
    clothes = _wardrobe()
    budget = {c.id: 1 for c in clothes if group_of_item(c) in ("ust", "alt", "elbise")}
    first = build_weekly_plan(_week(), clothes, NOW, wear_budget=budget)
    locked = {
        s.key: [i.id for i in s.options[0].items]
        for d in first.days for s in d.slots if s.options
    }
    # Pazartesi, sonraki bir günde kullanılan üstle değiştirilir.
    by_id = {c.id: c for c in clothes}
    later_top = next(
        (i, x) for i in range(1, 7)
        if not first.days[i].slots[0].laundry_short
        for x in _chosen_ids(first, i) if group_of_item(by_id[x]) == "ust"
    )
    day_index, top_id = later_top
    monday = first.days[0].slots[0]
    swapped = [i.id for i in monday.options[0].items if group_of_item(i) != "ust"] + [top_id]
    locked[monday.key] = swapped
    second = build_weekly_plan(
        _week(), clothes, NOW, wear_budget=budget, locked=locked,
    )
    assert _chosen_ids(second, 0) == set(swapped)
    assert not second.days[0].slots[0].updated
    affected = second.days[day_index].slots[0]
    assert affected.updated
    assert top_id not in _chosen_ids(second, day_index)
    # Etkilenmeyen günler aynen kalır.
    for i, d in enumerate(second.days):
        s = d.slots[0]
        if not s.updated:
            assert _chosen_ids(second, i) == set(locked[s.key]), d.day


# --------------------------------------------------------------------------
# Uç noktalar (bellek içi SQLite)
# --------------------------------------------------------------------------

if "clip_category" not in sys.modules:
    stub = types.ModuleType("clip_category")
    stub.image_features = lambda *a, **k: None
    stub.predict_hierarchical = lambda *a, **k: {}
    sys.modules["clip_category"] = stub
if "pattern" not in sys.modules:
    stub = types.ModuleType("pattern")
    stub.predict_pattern_from_features = lambda *a, **k: None
    sys.modules["pattern"] = stub


@pytest.fixture
def api():
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker
    from sqlalchemy.pool import StaticPool

    from auth import get_current_user, get_db
    from database import Base
    from models import calendar_event, occasion  # noqa: F401
    from models.clothing import Clothing
    from models.occasion import OccasionGroup
    from models.user import User
    from routers import event_router, outfit_router, planner_router

    engine = create_engine("sqlite://", connect_args={"check_same_thread": False},
                           poolclass=StaticPool)
    Base.metadata.create_all(engine)
    Session = sessionmaker(bind=engine, autoflush=False, autocommit=False)
    db = Session()
    user = User(email="p@example.com", username="p", hashed_password="x")
    db.add(user)
    db.commit()
    for it in _wardrobe():
        db.add(Clothing(id=it.id, user_id=user.id, category=it.category,
                        main_category=it.main_category, season=it.season,
                        hue=it.hue, saturation=it.saturation,
                        lightness=it.lightness, color_name=it.color_name))
    uid = user.id
    school = OccasionGroup(user_id=user.id, name="Okul", occasion_type="casual")
    romantic = OccasionGroup(user_id=user.id, name="Romantik", occasion_type="romantic")
    db.add_all([school, romantic])
    db.commit()

    def _db():
        s = Session()
        try:
            yield s
        finally:
            s.close()

    app = FastAPI()
    app.include_router(planner_router.router)
    app.include_router(outfit_router.router)
    app.include_router(event_router.router)
    app.dependency_overrides[get_db] = _db
    app.dependency_overrides[get_current_user] = lambda: Session().get(User, uid)
    client = TestClient(app)
    client.Session, client.uid = Session, uid
    return client, {"school": school.id, "romantic": romantic.id}


def test_plan_reserve_and_calendar_flow(api):
    client, groups = api
    start = date.today()
    body = {
        "start": start.isoformat(),
        "days": [
            {"date": start.isoformat(), "single_outfit": False, "events": [
                {"title": "Okul", "occasion_group_id": groups["school"]},
                {"title": "Romantik", "occasion_group_id": groups["romantic"]},
            ]},
        ],
    }
    res = client.post("/planner/week", json=body)
    assert res.status_code == 200, res.text
    plan = res.json()
    assert len(plan["days"]) == 7
    assert [s["title"] for s in plan["days"][0]["slots"]] == ["Okul", "Romantik"]
    item_ids = {i["id"] for i in plan["items"]}
    for d in plan["days"]:
        for s in d["slots"]:
            assert set(s["chosen"]["item_ids"]) <= item_ids
            for alt in s["alternatives"]:
                assert set(alt["item_ids"]) <= item_ids

    slots = [
        {"date": d["date"], "item_ids": s["chosen"]["item_ids"],
         "events": s["events"], "single_outfit": not s["combined"] or True}
        for d in plan["days"] for s in d["slots"]
    ]
    res = client.post("/planner/week/reserve", json={"start": start.isoformat(), "slots": slots})
    assert res.status_code == 200, res.text
    assert len(res.json()["reserved"]) == 8

    # Kombinler kaydedildi ve etkinliklere ayrıldı.
    outfits = client.get("/outfits/").json()
    assert len(outfits) == 8
    assert all(o["description"].startswith("Haftalık plan") for o in outfits)

    # Takvim: planlı günler; hafta tek blok.
    planned = client.get("/planner/planned").json()
    assert len(planned["days"]) == 7
    assert planned["weeks"] == [{
        "start": start.isoformat(),
        "end": (start + timedelta(days=6)).isoformat(),
    }]

    # Hafta yeniden açılınca etkinlikler ve ayrılmış kombinler gelir.
    week = client.get(f"/planner/week?start={start.isoformat()}").json()
    assert week["reserved"] is True
    assert [e["title"] for e in week["days"][0]["events"]] == ["Okul", "Romantik"]
    assert len(week["days"][0]["reserved"]) == 2

    # Yeniden ayırmak çoğaltmaz; iptal her şeyi kaldırır.
    client.post("/planner/week/reserve", json={"start": start.isoformat(), "slots": slots})
    assert len(client.get("/outfits/").json()) == 8
    assert len(client.get("/events/").json()) == 8
    assert client.delete(f"/planner/week?start={start.isoformat()}").status_code == 204
    assert client.get("/outfits/").json() == []
    assert client.get("/events/").json() == []
    assert client.get("/planner/planned").json()["days"] == []


def test_existing_calendar_event_is_prefilled_and_reused(api):
    client, groups = api
    start = date.today()
    when = datetime.combine(start + timedelta(days=2), datetime.min.time()).replace(
        hour=15, tzinfo=timezone.utc)
    ev = client.post("/events/", json={
        "title": "Mülakat", "kind": "genel", "event_date": when.isoformat(),
    }).json()
    week = client.get(f"/planner/week?start={start.isoformat()}").json()
    assert week["days"][2]["events"][0]["event_id"] == ev["id"]

    res = client.post("/planner/week", json={
        "start": start.isoformat(),
        "days": [{"date": d["date"], "events": d["events"]} for d in week["days"]],
    }).json()
    slot = res["days"][2]["slots"][0]
    assert slot["title"] == "Mülakat"
    slots = [{"date": d["date"], "item_ids": d["slots"][0]["chosen"]["item_ids"],
              "events": d["slots"][0]["events"]} for d in res["days"]]
    client.post("/planner/week/reserve", json={"start": start.isoformat(), "slots": slots})
    events = client.get("/events/").json()
    # Kullanıcının olayı tekrar yaratılmadı; diğer 6 gün için plan olayı açıldı.
    assert sum(1 for e in events if e["title"] == "Mülakat") == 1
    assert len(events) == 7
    # İptalde kullanıcının kendi olayı kalır.
    client.delete(f"/planner/week?start={start.isoformat()}")
    assert [e["title"] for e in client.get("/events/").json()] == ["Mülakat"]


def test_start_out_of_range_rejected(api):
    client, _ = api
    far = date.today() + timedelta(days=30)
    assert client.post("/planner/week", json={"start": far.isoformat()}).status_code == 400


def test_reserved_outfit_shows_its_own_score(api):
    """Planda ayrılmış kombinin puanı Kombinlerim'dekiyle aynıdır."""
    client, groups = api
    start = date.today()
    for offset, occasion_ids in ((2, []), (3, [groups["romantic"]])):
        day = start + timedelta(days=offset)
        ev = client.post("/events/", json={
            "title": "Mülakat", "kind": "genel",
            "event_date": f"{day.isoformat()}T12:00:00Z",
        }).json()
        client.post("/outfits/", json={
            "clothing_ids": [2, 5, 8 - offset % 2], "reserved_event_id": ev["id"],
            "occasion_ids": occasion_ids,
        })
    saved = {o["id"]: o["score"] for o in client.get("/outfits/").json()}
    assert len(saved) == 2 and min(saved.values()) < 1

    week = client.get(f"/planner/week?start={start.isoformat()}").json()
    days = [{"date": d["date"], "events": d["events"]} for d in week["days"]]
    plan = client.post("/planner/week", json={"start": start.isoformat(), "days": days}).json()
    fixed = [s for d in plan["days"] for s in d["slots"] if s["fixed"]]
    assert {s["reserved_outfit_id"] for s in fixed} == set(saved)
    for slot in fixed:
        assert slot["chosen"]["score"] == round(saved[slot["reserved_outfit_id"]], 3)


def test_event_added_after_midnight_stays_on_its_day(api):
    client, _ = api
    start = date.today()
    day = start + timedelta(days=3)
    # Türkiye saatiyle 01.00 = UTC'de bir önceki gün 22.00.
    ev = client.post("/events/", json={
        "title": "Kahve", "kind": "genel",
        "event_date": f"{(day - timedelta(days=1)).isoformat()}T22:00:00Z",
    }).json()
    week = client.get(f"/planner/week?start={start.isoformat()}").json()
    assert [d["date"] for d in week["days"] if d["events"]] == [day.isoformat()]
    outfit = client.post("/outfits/", json={
        "clothing_ids": [2, 5, 8], "reserved_event_id": ev["id"],
    }).json()
    assert f"Kahve ({day.day} " in outfit["reserved_event"]["message"]


def test_event_with_own_outfit_is_fixed_and_not_overwritten(api):
    client, groups = api
    start = date.today()
    thursday = start + timedelta(days=3)
    ev = client.post("/events/", json={
        "title": "Mülakat", "kind": "genel",
        "event_date": f"{thursday.isoformat()}T12:00:00Z",
    }).json()
    own = client.post("/outfits/", json={
        "clothing_ids": [2, 5, 8], "reserved_event_id": ev["id"], "name": "Mülakat kombini",
    })
    assert own.status_code == 201, own.text
    own_id = own.json()["id"]

    week = client.get(f"/planner/week?start={start.isoformat()}").json()
    days = [{"date": d["date"], "events": d["events"],
             "single_outfit": d["single_outfit"]} for d in week["days"]]
    plan = client.post("/planner/week", json={"start": start.isoformat(), "days": days}).json()
    slot = plan["days"][3]["slots"][0]
    assert slot["fixed"] is True and slot["reserved_outfit_id"] == own_id
    assert slot["chosen"]["item_ids"] == [2, 5, 8] and slot["alternatives"] == []
    # Gömlek (1 giyişte kirli) perşembeden önce hiçbir güne önerilmez.
    for d in plan["days"][:3]:
        for s in d["slots"]:
            assert 2 not in s["chosen"]["item_ids"]
            assert all(2 not in a["item_ids"] for a in s["alternatives"])

    slots = [{"date": d["date"], "item_ids": s["chosen"]["item_ids"],
              "events": s["events"], "single_outfit": True}
             for d in plan["days"] for s in d["slots"]]
    res = client.post("/planner/week/reserve", json={"start": start.isoformat(), "slots": slots})
    assert res.status_code == 200, res.text
    assert len(res.json()["reserved"]) == 6     # mülakat yuvası atlandı
    outfits = client.get("/outfits/").json()
    mine = [o for o in outfits if o["id"] == own_id]
    assert mine and sorted(c["id"] for c in mine[0]["clothes"]) == [2, 5, 8]
    client.delete(f"/planner/week?start={start.isoformat()}")
    assert [o["id"] for o in client.get("/outfits/").json()] == [own_id]


def test_school_group_and_titles_keep_sportswear_out(api):
    client, groups = api
    start = date.today()
    days = [
        {"date": (start + timedelta(days=i)).isoformat(), "events": [
            {"title": "Okul", "occasion_group_id": groups["school"]}
            if i % 2 == 0 else {"title": "İş toplantısı"},
        ]}
        for i in range(7)
    ]
    plan = client.post("/planner/week", json={"start": start.isoformat(), "days": days}).json()
    for d in plan["days"]:
        s = d["slots"][0]
        assert 6 not in s["chosen"]["item_ids"]          # eşofman altı
        assert all(6 not in a["item_ids"] for a in s["alternatives"])
    assert plan["days"][1]["slots"][0]["events"][0]["occasion_type"] == "work"


def test_locked_choices_are_kept(api):
    client, _ = api
    start = date.today()
    plan = client.post("/planner/week", json={"start": start.isoformat()}).json()
    locked = [{"key": s["key"], "item_ids": s["chosen"]["item_ids"]}
              for d in plan["days"] for s in d["slots"] if s["chosen"]]
    monday = plan["days"][0]["slots"][0]
    if monday["alternatives"]:
        locked[0]["item_ids"] = monday["alternatives"][0]["item_ids"]
    again = client.post("/planner/week", json={
        "start": start.isoformat(), "locked": locked,
    }).json()
    assert again["days"][0]["slots"][0]["chosen"]["item_ids"] == locked[0]["item_ids"]
    for d, lk in zip(again["days"], locked):
        s = d["slots"][0]
        if not s["updated"]:
            assert s["chosen"]["item_ids"] == lk["item_ids"]


def test_locked_choice_outside_candidates_gets_real_score():
    """Aday listesinde olmayan kilitli seçim "%0" değil gerçek puanla döner."""
    from weekly_planner import _locked_option

    wardrobe = {c.id: c for c in _wardrobe()}
    keep = _locked_option([1, 4, 7], wardrobe, [], None, START, "school")
    assert keep is not None
    assert keep.score > 0.5
    assert keep.reasons[0] == "Senin seçimin"


def test_program_ve_tesettur_planlayiciya_yansir(api):
    """Kayıtta girilen haftalık program boş günleri doldurur; tesettürde
    planın her yuvasında şal vardır."""
    from models.clothing import Clothing
    from models.user import User

    client, _ = api
    db = client.Session()
    user = db.get(User, client.uid)
    user.hijab = True
    user.preferences = {"schedule": {"0": ["school"], "2": ["work", "sport"]}}
    db.add(Clothing(id=99, user_id=user.id, category="sal", main_category="aksesuar",
                    season="tum", hue=0, saturation=0, lightness=50))
    db.commit()
    db.close()

    start = date.today()   # 7 gün: her hafta günü bir kez geçer
    week = client.get(f"/planner/week?start={start.isoformat()}").json()
    by_weekday = {date.fromisoformat(d["date"]).weekday(): d for d in week["days"]}
    assert [e["occasion_type"] for e in by_weekday[0]["events"]] == ["school"]
    assert [e["occasion_type"] for e in by_weekday[2]["events"]] == ["work", "sport"]
    assert by_weekday[0]["events"][0]["from_schedule"] is True
    assert by_weekday[1]["events"] == []

    plan = client.post("/planner/week", json={"start": start.isoformat()}).json()
    for d in plan["days"]:
        for slot in d["slots"]:
            assert 99 in slot["chosen"]["item_ids"], (d["date"], slot["title"])
