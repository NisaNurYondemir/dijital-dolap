"""Ayakkabı yuvası: terlik ve yağmur kuralları."""
import random
from types import SimpleNamespace

from suggestion import WeatherContext, suggest_outfits


def item(category, light=50):
    return SimpleNamespace(
        category=category, season="tum", hue=0, saturation=0,
        lightness=light, is_wearable=True,
    )


def shoes_of(result):
    return {i.category for s in result for i in s.items
            if i.category in ("terlik", "sandalet", "sneaker", "bot")}


def test_slippers_only_when_no_other_shoes():
    top, pants = item("tshirt", 90), item("pantolon", 10)
    with_sneaker = suggest_outfits(
        [top, pants, item("terlik", 10), item("sneaker", 10)], rng=random.Random(0))
    assert shoes_of(with_sneaker) == {"sneaker"}
    only_slippers = suggest_outfits(
        [top, pants, item("terlik", 10)], rng=random.Random(0))
    assert shoes_of(only_slippers) == {"terlik"}


def test_rain_excludes_open_shoes_and_explains():
    rain = WeatherContext(headline="yağmurlu, 12°C", rainy=True)
    clothes = [item("tshirt", 90), item("pantolon", 10),
               item("sandalet", 10), item("bot", 10)]
    result = suggest_outfits(clothes, weather=rain, rng=random.Random(0))
    assert shoes_of(result) == {"bot"}
    assert "Yağmur bekleniyor; şemsiye almayı unutma" in result[0].reasons


def test_rain_with_only_sandals_warns():
    rain = WeatherContext(headline="yağmurlu", rainy=True)
    clothes = [item("tshirt", 90), item("pantolon", 10), item("sandalet", 10)]
    result = suggest_outfits(clothes, weather=rain, rng=random.Random(0))
    assert result and shoes_of(result) == {"sandalet"}
    assert "Islak havaya uygun kapalı ayakkabın yok" in result[0].reasons
