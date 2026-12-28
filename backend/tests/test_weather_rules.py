"""Yağmur/kar/soğuk kuralları."""
import random
from types import SimpleNamespace

from suggestion import WeatherContext, suggest_outfits

RAIN = WeatherContext(headline="yağmurlu, 12°C", rainy=True)
SNOW = WeatherContext(headline="karlı, -2°C", rainy=True, snowy=True,
                      cold=True, needs_outerwear=True)
COLD = WeatherContext(headline="açık, 3°C", cold=True, needs_outerwear=True)


def item(category, light=50, hue=0, sat=0, rain_sensitive=False):
    return SimpleNamespace(
        category=category, season="tum", hue=hue, saturation=sat,
        lightness=light, is_wearable=True, rain_sensitive=rain_sensitive,
    )


def cats(suggestion):
    return sorted(i.category for i in suggestion.items)


def run(clothes, weather, **kw):
    return suggest_outfits(clothes, weather=weather, rng=random.Random(0), **kw)


def test_rain_sensitive_items_skipped_when_alternative_exists():
    suede = item("bot", light=20, rain_sensitive=True)
    rubber = item("bot", light=25)
    result = run([item("kazak", 90), item("jean", 30), suede, rubber], RAIN)
    assert all(suede not in s.items for s in result)
    assert rubber in result[0].items


def test_rain_sensitive_used_when_nothing_else():
    suede_top = item("kazak", 90, rain_sensitive=True)
    result = run([suede_top, item("jean", 30)], RAIN, include_shoes=False)
    assert result and suede_top in result[0].items


def test_rain_sensitive_ignored_in_dry_weather():
    suede = item("bot", light=20, rain_sensitive=True)
    result = run([item("kazak", 90), item("jean", 30), suede], None)
    assert suede in result[0].items


def test_ballet_flats_only_if_no_closed_shoes_in_rain():
    flats = item("loafer", light=20)
    sneaker = item("sneaker", light=20)
    result = run([item("tshirt", 90), item("pantolon", 10), flats, sneaker], RAIN)
    assert all(flats not in s.items for s in result)
    only_flats = run([item("tshirt", 90), item("pantolon", 10), flats], RAIN)
    assert flats in only_flats[0].items


def test_snow_prefers_boots():
    boots = item("bot", light=20)
    sneaker = item("sneaker", light=20)
    result = run([item("kazak", 90), item("pantolon", 10), boots, sneaker], SNOW)
    assert all(boots in s.items for s in result)


def test_light_shoes_and_trousers_ranked_lower_when_wet():
    white_pants = item("pantolon", light=95)
    dark_pants = item("pantolon", light=15)
    top = item("kazak", hue=0, sat=60, light=50)
    result = run([top, white_pants, dark_pants], RAIN, include_shoes=False)
    assert dark_pants in result[0].items
    light = next(s for s in result if white_pants in s.items)
    assert "Islak zeminde açık renk ayakkabı/alt kirlenebilir" in light.reasons \
        or light.score < result[0].score


def test_white_sneaker_not_picked_when_dark_one_exists_in_rain():
    white = item("sneaker", light=95)
    dark = item("sneaker", light=15)
    result = run([item("kazak", hue=0, sat=60), item("jean", light=30), white, dark], RAIN)
    assert dark in result[0].items


def test_cold_adds_warm_coat_and_scarf():
    coat = item("mont", light=20)
    blazer = item("blazer", light=20)
    scarf = item("atki", hue=0, sat=60)
    hat = item("bere", light=20)
    clothes = [item("kazak", 90), item("pantolon", 10), coat, blazer, scarf, hat]
    result = run(clothes, COLD, include_outerwear=True, include_shoes=False)
    assert cats(result[0]) == ["atki", "kazak", "mont", "pantolon"]
    snowy = run(clothes, SNOW, include_outerwear=True, include_shoes=False)
    assert cats(snowy[0]) == ["atki", "bere", "kazak", "mont", "pantolon"]


def test_tesettur_sali_soguk_katmani_sayilmaz():
    # Şal (tesettür) atkı yerine geçmez: tesettür kapalıyken soğukta eklenmez.
    clothes = [item("kazak", 90), item("pantolon", 10), item("sal", hue=0, sat=60)]
    result = run(clothes, COLD, include_shoes=False)
    assert "sal" not in cats(result[0])


def test_cold_ranks_thin_tops_lower():
    tshirt = item("tshirt", light=90)
    sweater = item("kazak", light=90)
    result = run([tshirt, sweater, item("pantolon", 10)], COLD, include_shoes=False)
    assert sweater in result[0].items


def test_weather_tips():
    clothes = [item("kazak", 90), item("pantolon", 10), item("bot", 10)]
    assert "Kar bekleniyor; bot ve kalın mont iyi gelir" in run(clothes, SNOW)[0].reasons
    assert "Yağmur bekleniyor; şemsiye almayı unutma" in run(clothes, RAIN)[0].reasons
