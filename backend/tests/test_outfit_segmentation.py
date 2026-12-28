from io import BytesIO

import numpy as np
from PIL import Image

from outfit_segmentation import parts_from_label_map, restricted_prediction
from taxonomy import SUBTYPES, main_of

SUBS = list(SUBTYPES.keys())


def _photo():
    """60x30 sahte boydan fotoğraf: şapka, üst, pantolon, iki ayakkabı."""
    labels = np.zeros((60, 30), dtype=np.int64)
    labels[2:6, 10:20] = 1       # şapka
    labels[6:10, 12:18] = 11     # yüz (kullanılmaz)
    labels[10:30, 5:25] = 4      # üst giyim
    labels[30:52, 7:23] = 6      # pantolon
    labels[52:58, 6:13] = 9      # sol ayakkabı
    labels[52:58, 17:24] = 10    # sağ ayakkabı
    labels[31, 14] = 8           # tek piksellik "kemer": gürültü
    rgb = np.zeros((60, 30, 3), dtype=np.uint8)
    rgb[labels == 4] = (200, 20, 20)
    rgb[labels == 6] = (20, 20, 120)
    return labels, rgb


def test_parts_are_split_ordered_and_shoes_merged():
    labels, rgb = _photo()
    parts = parts_from_label_map(labels, rgb)
    assert [p.kind for p in parts] == ["sapka", "ust", "alt", "ayakkabi"]
    shoes = parts[-1]
    left, top, right, bottom = shoes.bbox
    assert left <= 6 and right >= 24          # iki ayakkabı tek kutuda


def test_crop_is_transparent_outside_mask():
    labels, rgb = _photo()
    top_part = [p for p in parts_from_label_map(labels, rgb) if p.kind == "ust"][0]
    img = Image.open(BytesIO(top_part.png_bytes))
    assert img.mode == "RGBA"
    alpha = np.asarray(img)[..., 3]
    assert alpha.max() == 255 and alpha.min() == 0
    r, g, b, a = np.asarray(img)[alpha > 0][0]
    assert (r, g, b) == (200, 20, 20)


def test_prediction_is_limited_to_part_kind():
    probs = [0.0] * len(SUBS)
    probs[SUBS.index("trenckot")] = 0.7       # model pantolonu trençkot sandı
    probs[SUBS.index("jean")] = 0.2
    probs[SUBS.index("pantolon")] = 0.1
    result = restricted_prediction(SUBS, probs, "alt")
    assert result["main_category"] == "alt"
    assert result["category"] == "jean"
    assert all(main_of(c) == "alt" for c, _ in result["category_candidates"])


def test_prediction_without_signal_falls_back_to_allowed():
    result = restricted_prediction(SUBS, [0.0] * len(SUBS), "canta")
    assert result["category"] == "canta"


def _head(hat_rows, face_rows, scarf_rows):
    """Baş bölgesi: şapka, yüz ve atkı satırları verilir; altta üst giyim var."""
    labels = np.zeros((120, 60), dtype=np.int64)
    labels[60:110, 10:50] = 4
    labels[slice(*scarf_rows), 15:45] = 17
    labels[slice(*face_rows), 22:38] = 11
    labels[slice(*hat_rows), 18:42] = 1
    return labels, np.zeros((120, 60, 3), dtype=np.uint8)


def test_headscarf_labelled_as_hat_and_scarf_is_one_part():
    # Şal başın üstünden boyna kesintisiz iner, yüz ortada açıktır.
    labels, rgb = _head((5, 20), (20, 40), (20, 70))
    parts = parts_from_label_map(labels, rgb, merge_headscarf=True)
    assert [p.kind for p in parts] == ["sal", "ust"]
    left, top, right, bottom = parts[0].bbox
    assert top <= 5 and bottom >= 70          # başın üstü de şal parçasında


def test_real_hat_above_the_face_stays_separate_from_the_scarf():
    labels, rgb = _head((5, 20), (20, 45), (45, 70))
    parts = parts_from_label_map(labels, rgb, merge_headscarf=True)
    assert [p.kind for p in parts] == ["sapka", "sal", "ust"]


def test_tiny_scarf_noise_does_not_swallow_the_hat():
    labels, rgb = _head((5, 20), (20, 45), (0, 0))
    labels[20, 18:22] = 17                    # şapkaya değen 4 piksellik gürültü
    parts = parts_from_label_map(labels, rgb, merge_headscarf=True)
    assert [p.kind for p in parts] == ["sapka", "ust"]


def test_headscarf_rule_is_off_without_the_hijab_preference():
    labels, rgb = _head((5, 20), (20, 40), (20, 70))
    assert [p.kind for p in parts_from_label_map(labels, rgb)] == ["sapka", "sal", "ust"]
