"""Kombin fotoğrafları (parçalar bir aradayken, giyilmiş hâli).

Hem giyim kaydının hem kaydedilmiş kombinin fotoğrafı burada saklanır:
backend/uploads/wear (main.py /uploads'ı servis eder).
"""
import uuid
from io import BytesIO
from pathlib import Path
from typing import Optional

from fastapi import HTTPException
from PIL import Image, ImageOps, UnidentifiedImageError

PHOTO_DIR = Path(__file__).resolve().parent / "uploads" / "wear"
MAX_PHOTO_BYTES = 15 * 1024 * 1024
PHOTO_MAX_SIDE = 1600


def make_photo(data: bytes) -> bytes:
    """Fotoğrafı döndürmeyi düzeltir, uzun kenarı 1600 px'e küçültüp JPEG yapar.
    Kırpılmaz: kombin boydan çekilmiş olabilir."""
    img = Image.open(BytesIO(data))
    img = ImageOps.exif_transpose(img)
    img = img.convert("RGB")
    img.thumbnail((PHOTO_MAX_SIDE, PHOTO_MAX_SIDE), Image.Resampling.LANCZOS)
    out = BytesIO()
    img.save(out, format="JPEG", quality=85)
    return out.getvalue()


def save_photo(user_id: int, data: bytes) -> str:
    """Yüklenen baytları doğrular, kaydeder ve "uploads/wear/..." yolunu döner.
    Geçersiz veya çok büyük dosyada 400 verir."""
    if len(data) > MAX_PHOTO_BYTES:
        raise HTTPException(400, "Fotoğraf en fazla 15 MB olabilir")
    try:
        jpeg = make_photo(data)
    except (UnidentifiedImageError, OSError, ValueError):
        raise HTTPException(400, "Geçerli bir fotoğraf seçilmedi")
    PHOTO_DIR.mkdir(parents=True, exist_ok=True)
    filename = f"{user_id}_{uuid.uuid4().hex}.jpg"
    (PHOTO_DIR / filename).write_bytes(jpeg)
    return f"uploads/wear/{filename}"


def remove_photo(path: Optional[str]) -> None:
    if not path:
        return
    try:
        (PHOTO_DIR / Path(path).name).unlink(missing_ok=True)
    except OSError:
        pass
