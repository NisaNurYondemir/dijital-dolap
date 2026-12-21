from types import SimpleNamespace

from outfit_improve import improve_outfit, slot_of, weak_pairs
from suggestion import WeatherContext

_next_id = iter(range(1, 10_000))


def item(category, hue=0, sat=80, light=50, color=None, wearable=True,
         main=None, rain_sensitive=False):
    return SimpleNamespace(
        id=next(_next_id), category=category, main_category=main,
        season="tum", hue=hue, saturation=sat, lightness=light,
        color_name=color, is_wearable=wearable, pattern=None,
        palette=None, rain_sensitive=rain_sensitive,
    )


def test_slot_of_groups_body_and_accessories():
    assert slot_of(item("jean")) == "alt"
    assert slot_of(item("sneaker")) == "ayakkabi"
    assert slot_of(item("sal")) == "aks:sal"


def test_clashing_pair_is_reported():
    red = item("tshirt", hue=0, color="kırmızı")
    green = item("pantolon", hue=90, sat=90, color="yeşil")
    pairs = weak_pairs([red, green])
    assert pairs and "kırmızı tişört" in pairs[0].reason


def test_swap_suggests_better_bottom_from_wardrobe():
    red = item("tshirt", hue=0, color="kırmızı")
    green = item("pantolon", hue=90, sat=90, color="yeşil")
    black = item("jean", hue=0, sat=0, light=8, color="siyah")
    result = improve_outfit([red, green], [red, green, black])
    assert result.swaps, "daha uyumlu alt önerilmeli"
    best = result.swaps[0]
    assert best.item is black and best.replaces is green
    assert best.score > result.score
    assert "yeşil pantolon yerine siyah jean" == best.reason


def test_dirty_items_are_not_suggested():
    red = item("tshirt", hue=0)
    green = item("pantolon", hue=120, sat=90)
    black = item("jean", hue=0, sat=0, light=8, wearable=False)
    result = improve_outfit([red, green], [red, green, black])
    assert all(a.item is not black for a in result.swaps)


def test_missing_shoes_and_cold_weather_additions():
    top = item("kazak", hue=0, sat=0, light=90)
    pants = item("jean", hue=220, sat=50, light=30)
    shoes = item("bot", hue=0, sat=0, light=10)
    coat = item("mont", hue=0, sat=0, light=15, color="siyah")
    scarf = item("atki", hue=0, sat=0, light=50)
    weather = WeatherContext(headline="karlı, -2°C", needs_outerwear=True,
                             rainy=True, snowy=True, cold=True)
    result = improve_outfit([top, pants], [top, pants, shoes, coat, scarf],
                            weather=weather)
    added = {a.item.id for a in result.additions}
    assert {shoes.id, coat.id, scarf.id} <= added
    assert any("karlı" in a.reason for a in result.additions)


def test_occasion_blocked_item_gets_tip_and_replacement():
    top = item("gomlek", hue=0, sat=0, light=95)
    pants = item("pantolon", hue=0, sat=0, light=10)
    slippers = item("terlik", hue=0, sat=0, light=10)
    oxford = item("ayakkabi", hue=0, sat=0, light=10)
    result = improve_outfit([top, pants, slippers], [top, pants, slippers, oxford],
                            occasion_type="formal")
    assert any("uygun değil" in t for t in result.tips)
    assert any(a.item is oxford and a.replaces is slippers for a in result.swaps)


def test_single_item_returns_only_score():
    top = item("tshirt")
    result = improve_outfit([top], [top])
    assert result.swaps == [] and result.additions == []
