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
    PreferenceOption, PreferenceOptions, PreferencesOut, PreferencesUpdate,
)
from occasion_types import OCCASION_TYPE_LABELS
import user_prefs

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



def _opts(table: dict) -> list[PreferenceOption]:
    return [
        PreferenceOption(key=k, label=v[0] if isinstance(v, tuple) else v)
        for k, v in table.items()
    ]


_OPTIONS = PreferenceOptions(
    styles=_opts(user_prefs.STYLE_OPTIONS),
    palette=_opts(user_prefs.PALETTE_OPTIONS),
    avoid_colors=_opts(user_prefs.AVOID_COLOR_OPTIONS),
    avoid_patterns=_opts(user_prefs.AVOID_PATTERN_OPTIONS),
    shoes=_opts(user_prefs.SHOE_OPTIONS),
    thermal=_opts(user_prefs.THERMAL_OPTIONS),
    repeat_days=list(user_prefs.REPEAT_DAY_OPTIONS),
    schedule_types=[
        PreferenceOption(key=t, label=OCCASION_TYPE_LABELS[t])
        for t in user_prefs.SCHEDULE_TYPES
    ],
    exclusion_occasions=_opts(user_prefs.EXCLUSION_LABELS),
    hijab_suggested_exclusions=list(user_prefs.HIJAB_SUGGESTED_EXCLUSIONS),
)


def _preferences_out(user: User) -> PreferencesOut:
    data = user_prefs.clean_preferences(user.preferences or {})
    return PreferencesOut(
        hijab=bool(user.hijab),
        styles=data["styles"],
        palette=data["palette"],
        avoid_colors=data["avoid_colors"],
        avoid_patterns=data["avoid_patterns"],
        shoes=data["shoes"],
        thermal=data["thermal"],
        repeat_days=data["repeat_days"],
        schedule=data["schedule"],
        exclusions=user_prefs.effective_exclusions(data["exclusions"]),
        onboarded=user.onboarded_at is not None,
        options=_OPTIONS,
    )


@router.get("/preferences", response_model=PreferencesOut)
def get_preferences(current_user: User = Depends(get_current_user)):
    """Kombin tercihleri ve seçenekleri (tanıtım akışı ve Ayarlar ekranı)."""
    return _preferences_out(current_user)


@router.put("/preferences", response_model=PreferencesOut)
def update_preferences(
    req: PreferencesUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Tercihleri kaydeder (gönderilmeyen alanlar değişmez).

    Kesin kurallar (tesettür, istenmeyen parça/renk/desen) bir sonraki
    öneriden itibaren geçerlidir; yumuşak tercihler (tarz, palet,
    ayakkabı, üşüme, tekrar aralığı) öğrenilenle harmanlanır. Giyim
    geçmişi ve puanlar silinmez. "Şimdilik geç" de complete_onboarding
    ile akışı kapatır; her şey sonra Ayarlar'dan değiştirilebilir.
    """
    data = dict(current_user.preferences) if isinstance(current_user.preferences, dict) else {}
    sent = req.model_dump(exclude_unset=True)
    if sent.get("hijab") is not None:
        current_user.hijab = sent["hijab"]
    for key in ("styles", "palette", "avoid_colors", "avoid_patterns",
                "shoes", "thermal", "repeat_days", "schedule", "exclusions"):
        if key in sent:
            data[key] = sent[key]
    cleaned = user_prefs.clean_preferences(data)
    # JSON sütununda yerinde değişiklik algılanmaz; yeni sözlük atanır.
    current_user.preferences = cleaned
    if req.complete_onboarding and current_user.onboarded_at is None:
        current_user.onboarded_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(current_user)
    return _preferences_out(current_user)
