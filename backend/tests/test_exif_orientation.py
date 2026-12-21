"""Telefonun dikey fotoğrafı (EXIF yön etiketi) dik işlenmeli."""
from io import BytesIO

from PIL import Image

from routers.clothing_router import _upright


def _jpeg(size, orientation=None) -> bytes:
    img = Image.new("RGB", size, (200, 30, 30))
    out = BytesIO()
    if orientation is None:
        img.save(out, format="JPEG")
    else:
        exif = Image.Exif()
        exif[0x0112] = orientation
        img.save(out, format="JPEG", exif=exif)
    return out.getvalue()


def test_rotated_phone_photo_becomes_portrait():
    # Piksel yatay (400x300) ama etiket "90° döndür": gerçekte dikey fotoğraf.
    fixed = _upright(_jpeg((400, 300), orientation=6))
    with Image.open(BytesIO(fixed)) as img:
        assert img.size == (300, 400)
        assert img.getexif().get(0x0112, 1) == 1


def test_photo_without_rotation_is_untouched():
    data = _jpeg((400, 300))
    assert _upright(data) is data


def test_png_and_garbage_are_untouched():
    out = BytesIO()
    Image.new("RGBA", (10, 20)).save(out, format="PNG")
    assert _upright(out.getvalue()) == out.getvalue()
    assert _upright(b"not an image") == b"not an image"
