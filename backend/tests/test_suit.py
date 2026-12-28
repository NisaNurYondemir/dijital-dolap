"""Takım elbise: tek parça yuvasında ama altına gömlek alır."""
import random
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

from calendar_insights import event_insights
from suggestion import DIRTY_SHOES_REASON, suggest_outfits
from week import build_week_plan


def item(category, hue=0, sat=0, light=50, iid=None):
    return SimpleNamespace(
        id=iid, category=category, season="tum",
        hue=hue, saturation=sat, lightness=light, is_wearable=True,
    )


def cats(suggestion):
    return sorted(i.category for i in suggestion.items)


def test_suit_gets_shirt_not_hoodie():
    suit = item("takim elbise", light=20)
    shirt = item("gomlek", light=95)
    hoodie = item("hoodie", light=50)
    pants = item("pantolon", light=30)
    result = suggest_outfits([suit, shirt, hoodie, pants],
                             include_shoes=False, rng=random.Random(0))
    suit_outfits = [s for s in result if suit in s.items]
    assert len(suit_outfits) == 1
    assert cats(suit_outfits[0]) == ["gomlek", "takim elbise"]


def test_suit_without_shirt_is_not_suggested():
    suit = item("Takım Elbise")
    shoes = item("ayakkabi")
    assert suggest_outfits([suit, shoes], rng=random.Random(0)) == []


def test_suit_and_dress_get_shoes_when_clean():
    suit, shirt = item("takim elbise", light=20), item("gomlek", light=95)
    # Ayakkabı kirliyse kombin ayakkabısız gelir, nedeni yazar.
    dirty = item("ayakkabi", light=20)
    dirty.is_wearable = False
    bare = suggest_outfits([suit, shirt, dirty], rng=random.Random(0))
    assert [cats(s) for s in bare] == [["gomlek", "takim elbise"]]
    assert bare[0].reasons[0] == DIRTY_SHOES_REASON
    dress = item("elbise", light=20)
    assert [cats(s) for s in suggest_outfits([dress, dirty])] == [["elbise"]]
    shoes = item("ayakkabi", light=20)
    result = suggest_outfits([dress, shoes], rng=random.Random(0))
    assert [cats(s) for s in result] == [["ayakkabi", "elbise"]]


def test_suit_never_gets_second_jacket_or_slippers():
    suit = item("takim elbise", light=20)
    shirt = item("gomlek", light=95)
    blazer = item("blazer", light=20)
    coat = item("kaban", light=25)
    slippers = item("terlik", light=20)
    shoes = item("ayakkabi", hue=30, sat=60, light=30)
    result = suggest_outfits(
        [suit, shirt, blazer, coat, slippers, shoes],
        include_outerwear=True, rng=random.Random(0),
    )
    suit_outfit = next(s for s in result if suit in s.items)
    assert cats(suit_outfit) == ["ayakkabi", "gomlek", "kaban", "takim elbise"]


def test_dress_still_stands_alone():
    dress = item("elbise", light=20)
    shirt = item("gomlek", light=95)
    result = suggest_outfits([dress, shirt], include_shoes=False,
                             rng=random.Random(0))
    assert [s.items for s in result] == [[dress]]


NOW = datetime(2026, 11, 1, 10, 0, tzinfo=timezone.utc)


def _event(kind="dugun"):
    return SimpleNamespace(id=1, title="Düğün", kind=kind,
                           event_date=NOW + timedelta(days=3),
                           occasion_group_id=None)


def test_week_plan_pairs_suit_with_shirt_not_trousers():
    wardrobe = [
        item("takim elbise", iid=1), item("pantolon", iid=2),
        item("gomlek", iid=3), item("ayakkabi", iid=4),
    ]
    plan = build_week_plan([_event()], wardrobe, NOW)[0]
    # Takım elbise seçildiyse ayrıca pantolon eklenmez.
    assert not {1, 2} <= set(plan.item_ids)
    assert plan.item_ids


def test_suit_needs_shirt_for_formal_set():
    result = event_insights([_event()], [item("takim elbise")], NOW)
    assert len(result) == 1 and not result[0].ready
    result = event_insights([_event()], [item("takim elbise"), item("gomlek")], NOW)
    assert result[0].ready


def test_sweatpants_and_tshirt_are_not_a_formal_set():
    result = event_insights([_event()], [item("tshirt"), item("esofman")], NOW)
    assert len(result) == 1 and not result[0].ready
