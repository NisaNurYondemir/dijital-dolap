"""U²-Net kıyafeti silip yalnızca etiketi bıraktığında maskenin onarılması.

Modeller çalıştırılmaz; maskeler elle verilir.
"""
import io
import os
import sys

import numpy as np
import pytest
from PIL import Image

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import image_processing
import outfit_segmentation

H, W = 100, 80
GARMENT = (slice(20, 90), slice(20, 60))   # kareye oranı 0,35
TAG = (slice(40, 50), slice(35, 41))


def _mask(*regions):
    mask = np.zeros((H, W), dtype=bool)
    for region in regions:
        mask[region] = True
    return mask


def _photo() -> bytes:
    rgb = np.full((H, W, 3), 90, dtype=np.uint8)
    rgb[GARMENT] = (200, 120, 130)
    rgb[TAG] = (250, 250, 250)
    out = io.BytesIO()
    Image.fromarray(rgb).save(out, format="PNG")
    return out.getvalue()


def _cleaned(mask) -> bytes:
    img = Image.open(io.BytesIO(_photo())).convert("RGB")
    img.putalpha(Image.fromarray(np.where(mask, 255, 0).astype(np.uint8)))
    out = io.BytesIO()
    img.save(out, format="PNG")
    return out.getvalue()


def _opaque(png: bytes) -> np.ndarray:
    return np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"))[:, :, 3] >= 125


@pytest.fixture
def garment(monkeypatch):
    """Ayrıştırma modelinin döneceği maskeyi ayarlar, çağrıları sayar."""
    calls = []

    def use(mask):
        def fake(image):
            calls.append(image.size)
            if isinstance(mask, Exception):
                raise mask
            return mask
        monkeypatch.setattr(outfit_segmentation, "garment_mask", fake)
        return calls
    return use


def test_only_tag_left_restores_garment_and_keeps_tag(garment):
    hole = _mask(GARMENT)
    hole[TAG] = False                       # model etiketi kıyafet saymaz
    garment(hole)
    result = image_processing.rescue_garment(_photo(), _cleaned(_mask(TAG)))
    assert np.array_equal(_opaque(result), _mask(GARMENT))


def test_good_mask_is_returned_unchanged(garment):
    garment(_mask(GARMENT))
    cleaned = _cleaned(_mask(GARMENT))
    assert image_processing.rescue_garment(_photo(), cleaned) is cleaned


def test_large_mask_skips_segmentation(garment):
    calls = garment(_mask(GARMENT))
    cleaned = _cleaned(np.ones((H, W), dtype=bool))
    assert image_processing.rescue_garment(_photo(), cleaned) is cleaned
    assert calls == []


def test_no_garment_found_keeps_original_mask(garment):
    """Çanta/ayakkabı fotoğrafı: kıyafet bölgesi yoksa U²-Net sonucu kalır."""
    garment(_mask())
    cleaned = _cleaned(_mask(TAG))
    assert image_processing.rescue_garment(_photo(), cleaned) is cleaned


def test_small_false_garment_area_is_ignored(garment):
    """Çanta sağlam kesilmişken duvarda bulunan küçük alan eklenmez."""
    garment(_mask((slice(2, 10), slice(2, 10))))
    cleaned = _cleaned(_mask((slice(60, 90), slice(20, 60))))
    assert image_processing.rescue_garment(_photo(), cleaned) is cleaned


@pytest.mark.parametrize("error", [
    outfit_segmentation.SegmentationUnavailable("yok"), RuntimeError("bellek")])
def test_segmentation_failure_keeps_original_mask(garment, error):
    garment(error)
    cleaned = _cleaned(_mask(TAG))
    assert image_processing.rescue_garment(_photo(), cleaned) is cleaned


def test_small_detached_areas_are_dropped(garment):
    speck = (slice(2, 6), slice(70, 74))
    garment(_mask(GARMENT, speck))
    result = image_processing.rescue_garment(_photo(), _cleaned(_mask(TAG)))
    assert np.array_equal(_opaque(result), _mask(GARMENT))


def test_exif_rotated_photo_is_aligned_with_mask(garment):
    """Telefon fotoğrafı EXIF ile yan kayıtlıysa maske yine örtüşür."""
    garment(_mask(GARMENT))
    upright = Image.open(io.BytesIO(_photo()))
    exif = Image.Exif()
    exif[0x0112] = 6                        # 90 derece döndürülerek gösterilir
    out = io.BytesIO()
    upright.transpose(Image.Transpose.ROTATE_90).save(out, format="PNG", exif=exif)
    result = image_processing.rescue_garment(out.getvalue(), _cleaned(_mask(TAG)))
    assert np.array_equal(_opaque(result), _mask(GARMENT))
    rgb = np.asarray(Image.open(io.BytesIO(result)).convert("RGB"))
    assert tuple(rgb[60, 40]) == (200, 120, 130)


def test_remove_background_applies_rescue(garment, monkeypatch):
    garment(_mask(GARMENT))
    monkeypatch.setattr(
        image_processing, "remove", lambda data, session: _cleaned(_mask(TAG)))
    assert np.array_equal(
        _opaque(image_processing.remove_background(_photo())), _mask(GARMENT))


def test_garment_mask_uses_clothing_labels_at_original_size(monkeypatch):
    labels = {kind: i for i, kind in outfit_segmentation.SEG_LABELS.items()}

    def fake_segment(image):
        w, h = image.size
        assert max(w, h) == 1024
        out = np.zeros((h, w), dtype=int)
        out[: h // 2] = labels["ust"]
        out[h // 2:] = labels["canta"]
        return out
    monkeypatch.setattr(outfit_segmentation, "segment", fake_segment)
    mask = outfit_segmentation.garment_mask(Image.new("RGB", (1000, 2048)))
    assert mask.shape == (2048, 1000)
    assert mask[:1024].all() and not mask[1024:].any()
