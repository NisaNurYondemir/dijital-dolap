from datetime import datetime
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator

from schemas.clothing import ClothingOut
from schemas.occasion import OccasionGroupOut


class OutfitCreate(BaseModel):
    clothing_ids: list[int]
    is_favorite: bool = False
    occasion_ids: list[int] = []
    # İleri tarihli bir takvim etkinliği için ayırmak istenirse
    reserved_event_id: Optional[int] = None
    # Boydan fotoğraftan kaydedilen kombin: kadraja girmeyen parça (ör.
    # ayakkabı) eksik olabilir, tamlık denetlenmez.
    from_photo: bool = False
    # Uygulamanın önerdiği kombin: uygun ayakkabı bulunamadığı için
    # ayakkabısız önerilmiş olabilir, ayakkabı aranmaz.
    from_suggestion: bool = False
    name: Optional[str] = Field(None, max_length=60)
    description: Optional[str] = Field(None, max_length=300)

    @field_validator("name", "description")
    @classmethod
    def blank_to_none(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        value = value.strip()
        return value or None


class OutfitUpdate(BaseModel):
    is_favorite: Optional[bool] = None
    clothing_ids: Optional[list[int]] = None
    occasion_ids: Optional[list[int]] = None
    # null gönderilirse ayırma kaldırılır; hiç gönderilmezse dokunulmaz
    reserved_event_id: Optional[int] = None
    name: Optional[str] = Field(None, max_length=60)
    description: Optional[str] = Field(None, max_length=300)

    @field_validator("name", "description")
    @classmethod
    def blank_to_none(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        value = value.strip()
        return value or None


class OutfitEvaluateRequest(BaseModel):
    """Kaydetmeden önce seçilen parçaların uyumunu hesaplamak için."""

    clothing_ids: list[int] = Field(min_length=1)
    occasion_id: Optional[int] = None


class ReservedEventOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    title: str
    event_date: datetime
    message: str = ""


class OutfitScoreOut(BaseModel):
    score: float
    color_score: float
    pattern_score: float
    occasion_score: float = 1.0
    reasons: list[str] = []


class OutfitOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    user_id: int
    is_favorite: bool
    created_at: datetime
    name: Optional[str] = None
    description: Optional[str] = None
    # Kombinin parçalar bir aradayken çekilmiş fotoğrafı
    photo_path: Optional[str] = None
    clothes: list[ClothingOut]
    groups: list[OccasionGroupOut] = []
    score: Optional[float] = None
    color_score: Optional[float] = None
    pattern_score: Optional[float] = None
    occasion_score: Optional[float] = None
    reasons: list[str] = []
    reserved_event: Optional[ReservedEventOut] = None


class OutfitSuggestion(BaseModel):
    score: float
    color_score: float = 0.0
    pattern_score: float = 1.0
    occasion_score: float = 1.0
    reasons: list[str] = []
    clothes: list[ClothingOut]
    # Öneri, bir etkinlik için ayrılmış kombinle aynıysa (listede sona alınır)
    reserved_event: Optional[ReservedEventOut] = None
    reserved_outfit_id: Optional[int] = None
    # Kullanıcı bu kombine daha önce "beğendim" dediyse True
    liked: Optional[bool] = None


class FeedbackRequest(BaseModel):
    """Öneri kartında beğendim (true) / beğenmedim (false) / geri al (null)."""

    clothing_ids: list[int] = Field(min_length=1, max_length=12)
    liked: Optional[bool] = None


class FeedbackOut(BaseModel):
    liked: Optional[bool] = None
    liked_total: int = 0
    disliked_total: int = 0


class ImproveRequest(BaseModel):
    """Kullanıcının kurduğu kombin için iyileştirme önerisi isteği."""

    clothing_ids: list[int] = Field(min_length=1)
    occasion_id: Optional[int] = None
    lat: Optional[float] = Field(None, ge=-90, le=90)
    lon: Optional[float] = Field(None, ge=-180, le=180)
    city: Optional[str] = Field(None, max_length=80)


class WeakPairOut(BaseModel):
    first_id: int
    second_id: int
    score: float
    reason: str


class AlternativeOut(BaseModel):
    item: ClothingOut
    replaces_id: Optional[int] = None    # ekleme önerisinde None
    score: float
    gain: float
    reason: str
    clothing_ids: list[int]


class ImproveOut(BaseModel):
    score: float
    weather: Optional[str] = None
    weak_pairs: list[WeakPairOut] = []
    swaps: list[AlternativeOut] = []
    additions: list[AlternativeOut] = []
    tips: list[str] = []


class ReservationCheckRequest(BaseModel):
    clothing_ids: list[int] = []
    outfit_id: Optional[int] = None


class ReservationCheckOut(BaseModel):
    reserved: bool
    outfit_id: Optional[int] = None
    event: Optional[ReservedEventOut] = None


class TryItemRequest(BaseModel):
    """Mağazada dene: analiz edilmiş ama kaydedilmemiş parça."""

    temp_image: str
    category: str
    main_category: Optional[str] = None
    occasion_id: Optional[int] = None
    limit: int = Field(6, ge=1, le=12)
    lat: Optional[float] = Field(None, ge=-90, le=90)
    lon: Optional[float] = Field(None, ge=-180, le=180)
    city: Optional[str] = Field(None, max_length=80)


class TryItemOut(BaseModel):
    """Yeni parçanın dolapla uyumu."""

    compatibility: float              # en iyi kombinlerin ortalama puanı (0-1)
    verdict: str                      # "Dolabınla çok uyumlu" gibi
    matching_count: int               # iyi kombin kurduğu parça sayısı
    outfits: list[OutfitSuggestion] = []
    tips: list[str] = []


class DraftPart(BaseModel):
    """Henüz kaydedilmemiş (analiz edilmiş) bir parça; kullanıcı düzeltmeleriyle."""

    temp_image: str = Field(max_length=100)
    category: str = Field(min_length=1, max_length=50)
    main_category: Optional[str] = None
    hue: Optional[float] = Field(None, ge=0, le=360)
    saturation: Optional[float] = Field(None, ge=0, le=100)
    lightness: Optional[float] = Field(None, ge=0, le=100)
    color_name: Optional[str] = Field(None, max_length=50)
    pattern: Optional[str] = Field(None, max_length=20)


class DraftEvaluateRequest(BaseModel):
    """Boydan fotoğraftaki parçaların kombin olarak uyumu (kaydetmeden)."""

    parts: list[DraftPart] = Field(min_length=1, max_length=12)
    occasion_id: Optional[int] = None
