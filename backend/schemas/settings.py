from datetime import datetime
from typing import Dict, Optional

from pydantic import BaseModel, Field


class LaundryRule(BaseModel):
    """Bir kategorinin otomatik kirli kuralı."""

    enabled: bool = False
    wear_limit: Optional[int] = Field(
        None, ge=1, le=99,
        description="Kaç giyilme sonra kirli; null = sınırsız",
    )


class LaundrySettingsOut(BaseModel):
    """Tüm kategorilerin etkili kuralları (varsayılanlar dahil)."""

    rules: Dict[str, LaundryRule]


class LaundrySettingsUpdate(BaseModel):
    """Kategori bazlı kural güncellemesi. Sadece gönderilenler değişir."""

    rules: Dict[str, LaundryRule]


class TesetturSettings(BaseModel):
    """Tesettür ayarı: açıksa her kombine şal önerilir."""

    enabled: bool


class DataSharingUpdate(BaseModel):
    enabled: bool


class DataSharingOut(BaseModel):
    enabled: bool
    # Kullanıcı en az bir kez karar verdi mi? (Vermediyse uygulama bir kez sorar.)
    decided: bool
    updated_at: Optional[datetime] = None
    shared_count: int = 0
    deleted_count: int = 0
