from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

from week import build_week_plan

NOW = datetime(2026, 11, 1, 10, 0, tzinfo=timezone.utc)


def _wearable():
    return SimpleNamespace(is_wearable=True)


def _event(title, kind, days, eid=1):
    return SimpleNamespace(
        id=eid, title=title, kind=kind, event_date=NOW + timedelta(days=days)
    )


def _item(iid, category, wearable=True, hue=0, sat=0, light=50):
    return SimpleNamespace(
        id=iid, category=category, is_wearable=wearable, season="tum",
        hue=hue, saturation=sat, lightness=light,
    )


def _formal_wardrobe():
    return [
        _item(10, "gomlek", light=95),
        _item(11, "pantolon", light=10),
        _item(12, "bot", light=20),
        _item(13, "tshirt", hue=0, sat=80),
        _item(14, "mont", wearable=False),
    ]


def test_formal_event_picks_clean_set():
    plans = build_week_plan(
        [_event("Kardeş düğünü", "dugun", 3)], _formal_wardrobe(), NOW
    )
    assert len(plans) == 1
    p = plans[0]
    assert p.days_left == 3
    assert not p.weather_headline
    # gömlek üst ayakkabı: 12 (mont değil)
    assert set(p.item_ids) <= {10, 11, 12}


def test_weather_attached_when_day_forecast_present():
    from weather import DayForecast

    forecast = {
        (NOW + timedelta(days=2)).date().isoformat(): DayForecast(
            date=(NOW + timedelta(days=2)).date().isoformat(),
            max_c=12.0,
            min_c=4.0,
            code=61,
            description="yağmurlu",
        ),
    }
    plans = build_week_plan(
        [_event("Nişan", "nisan", 2)], _formal_wardrobe(), NOW, forecast
    )
    p = plans[0]
    assert "yağmurlu" in p.weather_headline
    assert "12" in p.weather_headline
    assert p.needs_outerwear is True
    assert "Nişan" in p.message


def test_past_and_far_events_skipped():
    plans = build_week_plan(
        [_event("geçmiş", "dugun", -1, eid=2),
         _event("uzak", "dugun", 10, eid=3)],
        _formal_wardrobe(), NOW,
    )
    assert plans == []


def test_non_formal_event_message():
    plans = build_week_plan(
        [_event("Sınav", "sinav", 1)], _formal_wardrobe(), NOW
    )
    assert plans[0].message == "Sınav yarın."


def test_formal_plan_skips_sweatpants_and_uses_engine():
    wardrobe = [
        _item(1, "tshirt", hue=0, sat=80),
        _item(2, "esofman", light=10),
        _item(3, "gomlek", light=95),
        _item(4, "pantolon", light=15),
        _item(5, "sneaker", light=95),
        _item(6, "ayakkabi", light=10),
    ]
    plan = build_week_plan([_event("Düğün", "dugun", 2)], wardrobe, NOW)[0]
    assert set(plan.item_ids) == {3, 4, 6}


def test_second_event_gets_different_body_items_when_possible():
    wardrobe = [
        _item(1, "gomlek", light=95), _item(2, "pantolon", light=10),
        _item(3, "bluz", hue=220, sat=60, light=40), _item(4, "etek", light=10),
        _item(5, "ayakkabi", light=10),
    ]
    plans = build_week_plan(
        [_event("Nişan", "nisan", 2, eid=1), _event("Kına", "kina", 4, eid=2)],
        wardrobe, NOW,
    )
    first, second = (set(p.item_ids) - {5} for p in plans)
    assert first and second and not first & second


def test_formal_plan_with_nothing_suitable_is_empty():
    wardrobe = [_item(1, "tshirt"), _item(2, "esofman")]
    plan = build_week_plan([_event("Düğün", "dugun", 2)], wardrobe, NOW)[0]
    assert plan.item_ids == []
    assert "eksik" in plan.message


def test_interview_title_uses_work_rules_and_winter_season():
    # Aralık'ta "İş görüşmesi": amaç grubu bağlı değil, tahmin yok.
    december = datetime(2026, 12, 13, 9, 0, tzinfo=timezone.utc)
    wardrobe = [
        _item(20, "gomlek", light=95),
        _item(21, "pantolon", light=10),
        _item(22, "terlik", light=10),
        SimpleNamespace(id=23, category="sandalet", is_wearable=True, season="yaz",
                        hue=0, saturation=0, lightness=15),
        _item(24, "ayakkabi", light=10),
    ]
    event = SimpleNamespace(id=5, title="İş görüşmesi", kind="genel",
                            event_date=december + timedelta(days=3))
    plan = build_week_plan([event], wardrobe, december)[0]
    assert 22 not in plan.item_ids and 23 not in plan.item_ids
    assert 24 in plan.item_ids


def test_reserved_outfit_is_used_for_its_event():
    wardrobe = _formal_wardrobe()
    reserved = [wardrobe[0], wardrobe[1]]
    plan = build_week_plan(
        [_event("Düğün", "dugun", 2, eid=9)], wardrobe, NOW,
        reserved={9: reserved},
    )[0]
    assert plan.item_ids == [10, 11]
    assert "ayırdığın kombin" in plan.message


def test_occasion_type_from_linked_group():
    from week import occasion_type_of
    event = SimpleNamespace(title="Cuma", kind="genel",
                            occasion_group=SimpleNamespace(occasion_type="sport"))
    assert occasion_type_of(event) == "sport"
    assert occasion_type_of(SimpleNamespace(title="Proje sunumu", kind="genel")) == "work"
    assert occasion_type_of(SimpleNamespace(title="Kahve", kind="genel")) is None


def test_days_count_calendar_days_not_hours():
    """Yarın 18.00'deki etkinlik bu akşam 20.00'de "yarın" sayılır."""
    from calendar_insights import LOCAL_TZ, calendar_days, days_phrase
    now = datetime(2026, 12, 21, 20, 0, tzinfo=LOCAL_TZ)
    assert calendar_days(datetime(2026, 12, 22, 18, 0, tzinfo=LOCAL_TZ), now) == 1
    assert calendar_days(datetime(2026, 12, 21, 23, 0, tzinfo=LOCAL_TZ), now) == 0
    assert calendar_days(datetime(2026, 12, 23, 9, 0, tzinfo=LOCAL_TZ), now) == 2
    assert days_phrase(0) == "bugün"
    assert days_phrase(1) == "yarın"
    assert days_phrase(2) == "2 gün sonra"
