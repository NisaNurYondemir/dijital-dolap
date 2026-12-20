"""Şal/atkı ayrımı ve tesettür ayarıyla her kombine şal önerisi."""
import random
from datetime import date, datetime, timezone
from types import SimpleNamespace

import taxonomy
from outfit_segmentation import restricted_prediction
from pathlib import Path

from scripts.kombin_fotolarini_tara import (
    choices_for, measure, merged_shawl_warnings, photo_kind,
)
from scripts.sal_atki_ayir import shawl_or_scarf
from suggestion import NO_SHAWL_REASON, WeatherContext, suggest_outfits, without_shawls

_ids = iter(range(1, 10_000))


def item(category, hue=0, sat=0, light=50, season="tum", wearable=True):
    return SimpleNamespace(
        id=next(_ids), category=category, season=season, hue=hue,
        saturation=sat, lightness=light, is_wearable=wearable,
        rain_sensitive=False, pattern=None, color_name=None,
    )


def run(clothes, **kw):
    return suggest_outfits(clothes, rng=random.Random(0), **kw)


def cats(s):
    return sorted(i.category for i in s.items)


def test_shawl_and_scarf_are_separate_subtypes():
    assert taxonomy.label_of("sal") == "Şal"
    assert taxonomy.label_of("atki") == "Atkı"
    assert taxonomy.main_of("atki") == "aksesuar"
    assert "hijab" in taxonomy.english_labels("sal")


def test_segmented_scarf_region_can_be_shawl_or_scarf():
    subtypes = list(taxonomy.SUBTYPES)
    probs = [0.0] * len(subtypes)
    probs[subtypes.index("atki")] = 0.3
    probs[subtypes.index("sal")] = 0.1
    probs[subtypes.index("kazak")] = 0.6     # bölgeye uymayan tür elenir
    result = restricted_prediction(subtypes, probs, "sal")
    assert result["category"] == "atki"
    assert {c for c, _ in result["category_candidates"]} == {"atki", "sal"}


def test_no_shawl_added_without_tesettur():
    shawl = item("sal")
    result = run([item("bluz"), item("pantolon"), shawl])
    assert result and all(shawl not in s.items for s in result)


def test_every_outfit_gets_a_shawl_with_tesettur():
    clothes = [item("bluz"), item("tshirt"), item("pantolon"), item("etek"),
               item("elbise"), item("sal")]
    result = run(clothes, tesettur=True)
    assert result
    assert all(sum(i.category == "sal" for i in s.items) == 1 for s in result)


def test_best_matching_shawl_is_picked():
    navy_top = item("bluz", hue=225, sat=60, light=30)
    beige_pants = item("pantolon", hue=35, sat=25, light=75)
    neon = item("sal", hue=300, sat=100, light=50)
    beige = item("sal", hue=35, sat=20, light=80)
    result = run([navy_top, beige_pants, neon, beige], tesettur=True)
    assert beige in result[0].items


def test_shawl_ignores_season_and_sport_rules():
    winter_shawl = item("sal", season="kis")
    clothes = [item("tshirt"), item("esofman"), item("sneaker"), winter_shawl]
    result = run(clothes, season="yaz", occasion_type="sport", tesettur=True)
    assert result and winter_shawl in result[0].items


def test_dirty_shawl_is_not_suggested():
    dirty = item("sal", wearable=False)
    result = run([item("bluz"), item("pantolon"), dirty], tesettur=True)
    assert result and dirty not in result[0].items
    assert NO_SHAWL_REASON in result[0].reasons


def test_scarf_still_only_a_cold_layer_and_not_doubled():
    cold = WeatherContext(headline="soğuk", cold=True)
    clothes = [item("kazak"), item("pantolon"), item("sal"), item("atki")]
    warm = run(clothes, tesettur=True)
    assert "atki" not in cats(warm[0]) and "sal" in cats(warm[0])
    chilly = run(clothes, tesettur=True, weather=cold)
    assert cats(chilly[0]).count("sal") == 1
    assert "atki" in cats(chilly[0])


def test_without_shawls_helper():
    a, b = item("sal"), item("bluz")
    assert without_shawls([a, b]) == [b]


def test_weekly_plan_adds_shawl_for_sport_day():
    from weekly_planner import DayRequest, PlanEvent, build_weekly_plan

    clothes = [item("tshirt"), item("esofman"), item("sneaker"), item("sal")]
    req = DayRequest(day=date(2026, 12, 21), events=[
        PlanEvent(title="Pilates", occasion_type="sport"),
        PlanEvent(title="Kahve", occasion_type="casual"),
    ])
    plan = build_weekly_plan([req], clothes, datetime(2026, 12, 20, tzinfo=timezone.utc),
                             forecast={}, tesettur=True)
    top = plan.days[0].slots[0].options[0]
    assert any(i.category == "sal" for i in top.items)


def test_review_tool_choices_and_measure():
    assert choices_for("sal") == ["sal", "atki", "birlesik", "yanlis_bolge"]
    assert len(choices_for("tek")) == len(taxonomy.SUBTYPES) + 1
    assert photo_kind(Path("tek/ayakkabi1.jpg")) == "tek"
    assert photo_kind(Path("Tek/elbise.png")) == "tek"
    assert photo_kind(Path("kombin/a.jpg")) == "kombin"
    assert photo_kind(Path("a.jpg")) == "kombin"
    assert "sal" in choices_for("ust")
    rows = [
        {"bolge": "sal", "tahmin": "sal", "dogru": "sal"},
        {"bolge": "sal", "tahmin": "atki", "dogru": "sal"},
        {"bolge": "ust", "tahmin": "bluz", "dogru": "sal"},
        {"bolge": "ust", "tahmin": "bluz", "dogru": "yanlis_bolge"},
        {"bolge": "ust", "tahmin": "ceket", "dogru": "birlesik"},
    ]
    stats = measure(rows)
    assert stats["toplam"] == 3 and stats["dogru"] == 1
    assert stats["sal_atki"][("sal", "atki")] == 1
    assert stats["ustte_kalan_sal"] == 1
    assert stats["birlesik"] == 1 and stats["yanlis_bolge"] == 1
    assert merged_shawl_warnings([
        {"bolge": "ust", "sal_olasiligi": "0.40"},
        {"bolge": "ust", "sal_olasiligi": "0.05"},
    ]) == [{"bolge": "ust", "sal_olasiligi": "0.40"}]


def test_shawl_or_scarf_decision():
    assert shawl_or_scarf({"sal": 0.2, "atki": 0.5}) == "atki"
    assert shawl_or_scarf({"sal": 0.4, "atki": 0.1}) == "sal"
