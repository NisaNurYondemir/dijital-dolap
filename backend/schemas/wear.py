from datetime import datetime
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator

from schemas.clothing import ClothingOut


class WearCreate(BaseModel):
    """Giyim kaydı. En az bir kombin veya kıyafet seçilmelidir."""

    outfit_id: Optional[int] = None
    clothing_ids: Optional[list[int]] = None

    worn_at: Optional[datetime] = None
    rating: Optional[int] = Field(None, ge=1, le=5)
    comfort: Optional[int] = Field(None, ge=-2, le=2)
    occasion: Optional[str] = None
    occasion_group_id: Optional[int] = None
    note: Optional[str] = None

    weather_temp: Optional[float] = None
    weather_condition: Optional[str] = None
    location: Optional[str] = None

    @field_validator("occasion", "note")
    @classmethod
    def blank_to_none(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        value = value.strip()
        return value or None


class WearUpdate(BaseModel):
    rating: Optional[int] = Field(None, ge=1, le=5)
    comfort: Optional[int] = Field(None, ge=-2, le=2)
    occasion: Optional[str] = None
    occasion_group_id: Optional[int] = None
    note: Optional[str] = None
    worn_at: Optional[datetime] = None

    @field_validator("occasion", "note")
    @classmethod
    def blank_to_none(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        value = value.strip()
        return value or None


class WearOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    user_id: int
    outfit_id: Optional[int]
    worn_at: Optional[datetime]
    rating: Optional[int]
    comfort: Optional[int]
    occasion: Optional[str]
    occasion_group_id: Optional[int]
    note: Optional[str]
    weather_temp: Optional[float]
    weather_condition: Optional[str]
    location: Optional[str]
    created_at: Optional[datetime]
    clothes: list[ClothingOut]
    # Kombinin giyilmiş hâlinin fotoğrafı (ör. "uploads/wear/3_ab12.jpg")
    photo_path: Optional[str] = None
    # Kullanıcının giyerken kombine kendi eklediği parçalar
    extra_ids: list[int] = []


class WearItemsAdd(BaseModel):
    """Giyilmiş kombine dolaptan parça ekleme (ör. öneride olmayan atkı)."""

    clothing_ids: list[int] = Field(..., min_length=1, max_length=20)


class WearDetailOut(BaseModel):
    """Giyim kaydının ayrıntısı: giyilen parçalar, kombinin uyum puanları ve
    modelin yorumları. Silinen parçalar `clothes` içinde `deleted_at` dolu
    olarak döner ve `removed_ids` listesinde yer alır."""

    entry: WearOut
    outfit_name: Optional[str] = None
    occasion_type: Optional[str] = None
    score: Optional[float] = None
    color_score: Optional[float] = None
    pattern_score: Optional[float] = None
    occasion_score: Optional[float] = None
    reasons: list[str] = []
    removed_ids: list[int] = []
