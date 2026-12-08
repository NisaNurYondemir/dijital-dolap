"""Kombin renk dengesi: nötr parçalar her şeyi 1.0'a çekmesin."""
from color_engine import (
    Color, ItemProfile, color_balance, color_families, outfit_color_score,
)

RED = Color(0, 80, 50)
GREEN = Color(120, 80, 50)
BLUE = Color(240, 80, 50)
BLACK = Color(0, 0, 5)
WHITE = Color(0, 0, 97)
GRAY = Color(0, 0, 50)
LIGHT_GRAY = Color(0, 0, 60)


def body(color):
    return ItemProfile(colors=(color,))


def shoe(color):
    return ItemProfile(colors=(color,), scope="accessory")


def test_color_families_counts_chromatic_groups_only():
    assert color_families([body(RED), body(BLACK), shoe(WHITE)]) == 1
    assert color_families([body(RED), body(GREEN), shoe(BLUE)]) == 3
    assert color_families([body(BLACK), body(WHITE)]) == 0


def test_one_accent_with_contrast_is_best():
    accent = outfit_color_score([body(RED), body(BLACK), shoe(WHITE)])
    flat_neutral = outfit_color_score([body(GRAY), body(LIGHT_GRAY), shoe(GRAY)])
    contrast_neutral = outfit_color_score([body(BLACK), body(WHITE), shoe(BLACK)])
    assert accent == 1.0
    assert flat_neutral < contrast_neutral < accent


def test_neutral_shoes_do_not_hide_a_clashing_top_and_bottom():
    # Kırmızı üst + yeşil-mavi arası alt (uyumsuz); siyah ayakkabı eskiden
    # ortalamayı 0.73'e çekiyordu. Gövde çifti ağır bastığı için daha düşük.
    teal = Color(200, 80, 50)
    score = outfit_color_score([body(RED), body(teal), shoe(BLACK)])
    assert score < 0.6


def test_many_colors_are_penalised_and_explained():
    factor, reason = color_balance([body(RED), body(GREEN), shoe(BLUE)])
    assert factor < 0.9
    assert reason == "Renk sayısı fazla"


def test_same_lightness_top_and_bottom_is_flagged():
    _, reason = color_balance([body(GRAY), body(LIGHT_GRAY)])
    assert reason == "Üst ve alt aynı koyulukta; kontrast az"
