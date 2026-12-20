"""Kullanıcı ayarları: çamaşır / otomatik kirli işaretleme kuralları."""
from typing import Dict

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from auth import get_current_user, get_db
from laundry import LaundryRule, default_rule, effective_rules, normalize, normalize_rules
from models.user import User
from datetime import datetime, timezone

import contributions
from schemas.settings import (
    DataSharingOut, DataSharingUpdate, LaundrySettingsOut, LaundrySettingsUpdate,
    TesetturSettings,
)

router = APIRouter(prefix="/settings", tags=["settings"])

def _effective_rules(db: Session, user: User) -> Dict[str, dict]:
    """Kullanıcı ayarları + varsayılanlar birleşik (bkz. laundry.effective_rules)."""
    return effective_rules(user.laundry_rules)


@router.get("/laundry", response_model=LaundrySettingsOut)
def get_laundry_settings(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kategori bazlı otomatik kirli kuralları (kullanıcı ayarı > varsayılan)."""
    return LaundrySettingsOut(rules=_effective_rules(db, current_user))


@router.put("/laundry", response_model=LaundrySettingsOut)
def update_laundry_settings(
    req: LaundrySettingsUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kural kaydet. Kategori için enabled=false → otomatik işaretleme kapalı."""
    stored = normalize_rules(current_user.laundry_rules)
    for category, rule in req.rules.items():
        name = normalize(category)
        key = LaundryRule(enabled=rule.enabled, wear_limit=rule.wear_limit)
        if default_rule(name).as_dict() == key.as_dict():
            # Varsayılanla aynıysa saklamaya gerek yok (temiz JSON)
            stored.pop(name, None)
        else:
            stored[name] = key
    current_user.laundry_rules = (
        {cat: r.as_dict() for cat, r in stored.items()} or None
    )
    db.commit()
    db.refresh(current_user)
    return LaundrySettingsOut(rules=_effective_rules(db, current_user))


def _sharing_out(user: User, deleted: int = 0) -> DataSharingOut:
    return DataSharingOut(
        enabled=bool(user.data_sharing),
        decided=user.data_sharing_updated_at is not None,
        updated_at=user.data_sharing_updated_at,
        shared_count=contributions.count_for(user.id),
        deleted_count=deleted,
    )


@router.get("/data-sharing", response_model=DataSharingOut)
def get_data_sharing(current_user: User = Depends(get_current_user)):
    """Gönüllü veri paylaşımı izni (varsayılan: kapalı, hiç sorulmadı)."""
    return _sharing_out(current_user)


@router.put("/data-sharing", response_model=DataSharingOut)
def update_data_sharing(
    req: DataSharingUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """İzni açar/kapatır. Kapatınca daha önce paylaşılan örnekler silinir."""
    deleted = 0
    if not req.enabled:
        deleted = contributions.delete_all(current_user.id)
    current_user.data_sharing = req.enabled
    current_user.data_sharing_updated_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(current_user)
    return _sharing_out(current_user, deleted)


@router.get("/tesettur", response_model=TesetturSettings)
def get_tesettur(current_user: User = Depends(get_current_user)):
    """Tesettür ayarı (varsayılan kapalı)."""
    return TesetturSettings(enabled=bool(current_user.tesettur))


@router.put("/tesettur", response_model=TesetturSettings)
def update_tesettur(
    req: TesetturSettings,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Açılınca kombin önerilerine (günlük ve haftalık) şal eklenir."""
    current_user.tesettur = req.enabled
    db.commit()
    db.refresh(current_user)
    return TesetturSettings(enabled=bool(current_user.tesettur))
