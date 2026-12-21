from datetime import datetime
from typing import Dict, List, Optional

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


class DataSharingUpdate(BaseModel):
    enabled: bool


class DataSharingOut(BaseModel):
    enabled: bool
    # Kullanıcı en az bir kez karar verdi mi? (Vermediyse uygulama bir kez sorar.)
    decided: bool
    updated_at: Optional[datetime] = None
    shared_count: int = 0
    deleted_count: int = 0


class PreferencesUpdate(BaseModel):
    """Kombin tercihleri (tanıtım akışı ve Ayarlar). Gönderilmeyen alan değişmez.

    Seçenek anahtarları GET /settings/preferences'taki *_options listelerindendir.
    exclusions: {"all": [...], "school": ["tayt", ...]}; değerler alt tür
    anahtarları. schedule: {"0": ["school"], ...} (0 = Pazartesi).
    shoes/thermal/repeat_days için null gönderilirse beyan silinir.
    complete_onboarding=true tanıtım akışını kapatır.
    """

    hijab: Optional[bool] = None
    styles: Optional[List[str]] = Field(None, max_length=10)
    palette: Optional[List[str]] = Field(None, max_length=5)
    avoid_colors: Optional[List[str]] = Field(None, max_length=10)
    avoid_patterns: Optional[List[str]] = Field(None, max_length=10)
    shoes: Optional[str] = None
    thermal: Optional[str] = None
    repeat_days: Optional[int] = Field(None, ge=1, le=60)
    schedule: Optional[Dict[str, List[str]]] = None
    exclusions: Optional[Dict[str, List[str]]] = None
    complete_onboarding: bool = False


class PreferenceOption(BaseModel):
    key: str
    label: str


class PreferenceOptions(BaseModel):
    """Arayüzün seçenekleri sunucudan alması için (tek kaynak)."""

    styles: List[PreferenceOption]
    palette: List[PreferenceOption]
    avoid_colors: List[PreferenceOption]
    avoid_patterns: List[PreferenceOption]
    shoes: List[PreferenceOption]
    thermal: List[PreferenceOption]
    repeat_days: List[int]
    schedule_types: List[PreferenceOption]
    exclusion_occasions: List[PreferenceOption]
    hijab_suggested_exclusions: List[str]


class PreferencesOut(BaseModel):
    hijab: bool
    styles: List[str]
    palette: List[str]
    avoid_colors: List[str]
    avoid_patterns: List[str]
    shoes: Optional[str] = None
    thermal: Optional[str] = None
    repeat_days: Optional[int] = None
    schedule: Dict[str, List[str]]
    # Varsayılanlar dahil etkili liste (kullanıcı hiç seçmediyse varsayılan).
    exclusions: Dict[str, List[str]]
    onboarded: bool
    options: PreferenceOptions
