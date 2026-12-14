from types import SimpleNamespace

import pytest

from occasion_rules import BLOCKED, item_occasion_fit, outfit_occasion_fit
from seasons import normalize_seasons, parse_seasons, season_matches
from taxonomy import category_defaults


def test_normalize_seasons():
    assert normalize_seasons("kis") == "kis"
    assert normalize_seasons(["sonbahar", "kis"]) == "sonbahar,kis"
    assert normalize_seasons("ilkbahar,yaz,sonbahar,kis") == "tum"
    assert normalize_seasons("tum") == "tum"
    with pytest.raises(ValueError):
        normalize_seasons("bahar")
    with pytest.raises(ValueError):
        normalize_seasons("")


def test_season_matching():
    assert season_matches("kis,sonbahar", "kis")
    assert season_matches("tum", "yaz")
    assert not season_matches("kis", "yaz")
    assert season_matches("yaz", None)
    assert parse_seasons("tum") == {"ilkbahar", "yaz", "sonbahar", "kis"}


def test_sport_bottoms():
    for name in ("etek", "jean", "pantolon"):
        assert item_occasion_fit(name, "sport") == BLOCKED
    for name in ("esofman", "tayt", "sort"):
        assert item_occasion_fit(name, "sport") > BLOCKED


def test_tights_vs_leggings():
    assert item_occasion_fit("kulotlu corap", "work") > BLOCKED
    assert item_occasion_fit("kulotlu corap", "sport") == BLOCKED
    assert item_occasion_fit("tayt", "work") == BLOCKED
    assert item_occasion_fit("esofman", "work") == BLOCKED
    work = [SimpleNamespace(category=c, main_category=None)
            for c in ("gomlek", "etek", "kulotlu corap", "loafer")]
    assert outfit_occasion_fit(work, "work") > 0


def test_category_defaults():
    assert category_defaults("sandalet")["rain_sensitive"]
    assert category_defaults("loafer")["rain_sensitive"]
    assert category_defaults("gomlek") == {
        "rain_sensitive": False, "needs_ironing": True, "is_ironed": True,
    }
    assert not category_defaults("kazak")["needs_ironing"]
