from types import SimpleNamespace

from try_item import try_item

_ids = iter(range(1, 1000))


def item(category, hue=0, sat=0, light=50, id_=None):
    return SimpleNamespace(
        id=next(_ids) if id_ is None else id_, category=category, main_category=None,
        season="tum", hue=hue, saturation=sat, lightness=light, color_name=None,
        is_wearable=True, pattern=None, palette=None, rain_sensitive=False,
    )


def test_every_outfit_contains_new_item():
    wardrobe = [item("tshirt", light=95), item("gomlek", light=90), item("jean", hue=220, sat=50, light=30),
                item("elbise", hue=0, sat=80), item("sneaker", light=95)]
    new = item("pantolon", light=10, id_=0)
    result = try_item(new, wardrobe)
    assert result.suggestions
    assert all(new in s.items for s in result.suggestions)
    # Elbise ve diğer altlar denemeye girmez
    assert all(i.category not in ("elbise", "jean") for s in result.suggestions for i in s.items)
    assert result.matching_count >= 2
    assert 0 < result.compatibility <= 1


def test_accessory_is_added_to_best_outfits():
    wardrobe = [item("tshirt", light=95), item("jean", hue=220, sat=50, light=30),
                item("sneaker", light=95)]
    scarf = item("sal", hue=0, sat=0, light=40, id_=0)
    result = try_item(scarf, wardrobe)
    assert result.suggestions and all(scarf in s.items for s in result.suggestions)


def test_nothing_to_pair_gives_verdict():
    result = try_item(item("pantolon", id_=0), [item("jean")])
    assert result.suggestions == []
    assert "uyumlu kombin çıkmadı" in result.verdict
    assert result.tips
