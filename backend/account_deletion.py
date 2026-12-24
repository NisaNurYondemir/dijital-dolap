"""Hesabı ve hesaba ait her şeyi kalıcı olarak siler.

Önce veritabanı kayıtları tek işlemde silinir, sonra diskteki fotoğraflar.
Böylece veritabanı hatasında hiçbir şey kaybolmaz.
"""
import logging
import re
from pathlib import Path

from sqlalchemy import delete, or_, select
from sqlalchemy.orm import Session

import contributions
from models.calendar_event import CalendarEvent
from models.clothing import Clothing
from models.occasion import OccasionGroup
from models.outfit import (
    Outfit,
    OutfitFeedback,
    WearHistory,
    outfit_items,
    outfit_occasions,
    wear_items,
)
from models.user import EmailCode, RefreshToken, User

logger = logging.getLogger(__name__)

UPLOAD_DIR = Path(__file__).resolve().parent / "uploads"
# Fotoğrafların durduğu klasörler: kıyafetler, analiz önizlemeleri,
# kombin fotoğrafları, profil fotoğrafları.
PHOTO_FOLDERS = ("", "tmp", "wear", "avatars")


def _photo_files(db: Session, user: User) -> set[Path]:
    """Kullanıcının bütün fotoğraf dosyaları.

    Dosya adları "<kullanıcı id>_<32 hane>" ile başlar; ada göre aramak,
    kayda bağlanmadan kalmış önizlemeleri de bulur. Eski, farklı adlı
    dosyalar için veritabanındaki yollara da bakılır.
    """
    own_name = re.compile(rf"{user.id}_[0-9a-f]{{32}}\.")
    files = {
        f
        for folder in PHOTO_FOLDERS
        for f in (UPLOAD_DIR / folder).glob(f"{user.id}_*")
        if own_name.match(f.name)
    }
    paths = [user.avatar_path]
    for column, owner in (
        (Clothing.image_path, Clothing.user_id),
        (Outfit.photo_path, Outfit.user_id),
        (WearHistory.photo_path, WearHistory.user_id),
    ):
        paths += db.scalars(select(column).where(owner == user.id))
    root = UPLOAD_DIR.resolve()
    for path in filter(None, paths):
        relative = path.replace("\\", "/").removeprefix("uploads/")
        file = (UPLOAD_DIR / relative).resolve()
        if file.is_relative_to(root):
            files.add(file)
    return files


def delete_account(db: Session, user: User) -> None:
    user_id = user.id
    files = _photo_files(db, user)

    clothes = select(Clothing.id).where(Clothing.user_id == user_id)
    outfits = select(Outfit.id).where(Outfit.user_id == user_id)
    wears = select(WearHistory.id).where(WearHistory.user_id == user_id)
    groups = select(OccasionGroup.id).where(OccasionGroup.user_id == user_id)

    # Sıra yabancı anahtarlara göre: önce bağlayan, sonra bağlanan kayıtlar.
    statements = [
        delete(wear_items).where(or_(
            wear_items.c.wear_id.in_(wears), wear_items.c.clothing_id.in_(clothes))),
        delete(outfit_items).where(or_(
            outfit_items.c.outfit_id.in_(outfits), outfit_items.c.clothing_id.in_(clothes))),
        delete(outfit_occasions).where(or_(
            outfit_occasions.c.outfit_id.in_(outfits),
            outfit_occasions.c.occasion_group_id.in_(groups))),
    ] + [
        delete(model).where(model.user_id == user_id)
        for model in (WearHistory, Outfit, OutfitFeedback, CalendarEvent,
                      OccasionGroup, Clothing, EmailCode, RefreshToken)
    ] + [delete(User).where(User.id == user_id)]
    try:
        for statement in statements:
            db.execute(statement, execution_options={"synchronize_session": False})
        db.commit()
    except Exception:
        db.rollback()
        raise

    for file in files:
        try:
            file.unlink(missing_ok=True)
        except OSError:
            logger.exception("Silinen hesabın fotoğrafı silinemedi: %s", file.name)
    contributions.delete_all(user_id)
