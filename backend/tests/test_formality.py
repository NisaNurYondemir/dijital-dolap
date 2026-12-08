"""Şıklık uyumu: spor ve şık parçaların karışması."""
import random
from types import SimpleNamespace

from occasion_rules import formality_fit
from outfit_scoring import score_outfit
from suggestion import suggest_outfits


def item(category, light=50, hue=0, sat=0):
    return SimpleNamespace(
        category=category, season="tum", hue=hue, saturation=sat,
        lightness=light, is_wearable=True,
    )


def test_formality_clash_detected():
    assert formality_fit([item("gomlek"), item("esofman")]) < 1.0
    assert formality_fit([item("takim elbise"), item("gomlek"), item("sneaker")]) == 1.0
    assert formality_fit([item("tshirt"), item("jean"), item("sneaker")]) == 1.0
    # aksesuarlar sayılmaz
    assert formality_fit([item("tshirt"), item("jean"), item("canta")]) == 1.0


def test_suggestion_prefers_trousers_over_sweatpants_with_shirt():
    shirt = item("gomlek", light=95)
    trousers = item("pantolon", light=10)
    sweats = item("esofman", light=10)
    result = suggest_outfits([shirt, trousers, sweats], include_shoes=False,
                             rng=random.Random(0))
    assert trousers in result[0].items
    clash = next(s for s in result if sweats in s.items)
    assert "Spor ve şık parçalar bir arada" in clash.reasons


def test_manual_outfit_score_explains_clash():
    result = score_outfit([item("gomlek", light=95), item("esofman", light=10)])
    assert result.reasons[0] == "Spor ve şık parçalar bir arada"
    assert result.score < 1.0


def test_formal_occasion_picks_dress_shoes_over_sneakers():
    dress = item("elbise", hue=350, sat=60, light=45)
    sneaker = item("sneaker", light=95)
    shoes = item("ayakkabi", hue=20, sat=40, light=15)
    result = suggest_outfits([dress, sneaker, shoes], occasion_type="formal",
                             rng=random.Random(0))
    assert shoes in result[0].items


def test_suggestions_are_returned_in_score_order():
    clothes = [item("tshirt", hue=h, sat=70) for h in (0, 60, 120, 200)]
    clothes += [item("pantolon", hue=h, sat=70) for h in (10, 180, 240)]
    scores = [s.score for s in suggest_outfits(clothes, include_shoes=False,
                                               rng=random.Random(0))]
    assert scores == sorted(scores, reverse=True)
