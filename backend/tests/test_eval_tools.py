import random

import pytest

import eval_color
from scripts import kombin_anketi as anket


def test_base_color_strips_light_dark_prefix():
    assert eval_color.base_color("açık mavi") == "mavi"
    assert eval_color.base_color("Koyu Yeşil ") == "yeşil"
    assert eval_color.base_color("") is None


def test_is_near_groups_confusable_colors():
    assert eval_color.is_near("lacivert", "koyu mavi")
    assert eval_color.is_near("pembe", "kırmızı")
    assert not eval_color.is_near("sarı", "mor")
    assert not eval_color.is_near(None, "mor")


def test_score_rows_counts_exact_near_and_palette():
    rows = [
        {"renk": "mavi", "palet": ["açık mavi", "beyaz"]},          # doğru
        {"renk": "lacivert", "palet": ["mavi"]},                     # yakın
        {"renk": "beyaz", "ikinci_renk": "siyah", "palet": ["gri", "beyaz", "siyah"]},
        {"renk": "", "palet": ["sarı"]},                             # atlanır
    ]
    stats, confusion = eval_color.score_rows(rows)
    assert stats["n"] == 3
    assert stats["exact"] == 1
    assert stats["near"] == 3
    assert stats["in_palette"] == 2
    assert (stats["second_n"], stats["second_hit"]) == (1, 1)
    assert confusion[("lacivert", "mavi")] == 1


def _item(i, main):
    return {"id": i, "main_category": main, "is_dirty": False}


def test_random_outfits_unique_and_skip_engine_combos():
    clothes = [_item(1, "ust"), _item(2, "ust"), _item(3, "alt"),
               _item(4, "alt"), _item(5, "ayakkabi"), _item(6, "aksesuar")]
    exclude = [frozenset({1, 3, 5})]
    combos = anket.random_outfits(clothes, 3, exclude, random.Random(0))
    keys = {frozenset(c["id"] for c in combo) for combo in combos}
    assert len(keys) == 3
    assert frozenset({1, 3, 5}) not in keys
    for combo in combos:
        assert [c["main_category"] for c in combo] == ["ust", "alt", "ayakkabi"]


def test_summarize_compares_engine_and_random():
    key = {
        "K1": {"kaynak": "motor", "motor_puani": "0.9"},
        "K2": {"kaynak": "rastgele", "motor_puani": "0.3"},
        "K3": {"kaynak": "motor", "motor_puani": "0.8"},
        "K4": {"kaynak": "rastgele", "motor_puani": "0.4"},
    }
    ratings = {"K1": [5, 4, 5], "K2": [2, 1, 2], "K3": [4, 4, 5], "K4": [2, 3, 1]}
    r = anket.summarize(key, ratings)
    assert r["motor"]["ort"] > r["rastgele"]["ort"]
    assert r["motor"]["iyi"] == 1.0
    pytest.importorskip("scipy")
    assert r["mann_whitney_p"] < 0.05
    assert r["spearman"][0] > 0.5
