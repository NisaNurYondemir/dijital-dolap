"""Hafta planı: yaklaşan olaylar + hava tahmini + kombin önerisi.

Takvimdeki olayları 7 günlük pencerede ele alır; o günün tahmini
(varsa) ve kullanıcının temiz dolabı ile her olay için kısa bir
hazırlık önerisi üretir. Veritabanından bağımsız, test edilebilir.
"""
import random
from dataclasses import dataclass, field
from datetime import datetime
from typing import Optional

from calendar_insights import FORMAL_KINDS, calendar_days, days_phrase, local_day
from suggestion import WeatherContext, group_of_item, suggest_outfits
from weather import DayForecast
from weather_rules import COLD_MAX_C


@dataclass
class EventPlan:
    """Tek bir yaklaşan olayın hafta planı kartı."""

    event_id: int
    title: str
    kind: str
    event_date: datetime
    days_left: int
    weather_headline: Optional[str]   # "yağmurlu, 9–12°C"
    needs_outerwear: bool = False
    item_ids: list[int] = field(default_factory=list)
    message: str = ""


def _kind_of(event) -> str:
    return getattr(event, "kind", "genel")


# Başlıktan etkinlik tipi: amaç grubu bağlanmamış "İş görüşmesi" gibi
# olaylarda terlik/sandalet/eşofman önerilmesin.
TITLE_KEYWORDS = {
    "work": ("mülakat", "mulakat", "görüşme", "gorusme", "toplantı", "toplanti",
             "sunum", "iş ", "is gorusmesi", "staj", "ofis", "konferans"),
    "formal": ("düğün", "dugun", "nişan", "nisan", "nikah", "kına", "kina",
               "mezuniyet", "gala", "tören", "toren"),
    "sport": ("spor", "koşu", "kosu", "maç", "mac ", "yürüyüş", "yuruyus",
              "fitness", "yoga", "antrenman"),
    "romantic": ("randevu", "yıldönümü", "yildonumu", "akşam yemeği"),
    "school": ("okul", "ders", "sınav", "sinav", "kampüs", "kampus",
               "üniversite", "universite"),
}


def occasion_type_of(event) -> Optional[str]:
    """Olayın öneri motoru etkinlik tipi.

    Öncelik: bağlı amaç grubu > olay türü (düğün vb.) > başlıktaki kelimeler.
    """
    group = getattr(event, "occasion_group", None)
    group_type = getattr(group, "occasion_type", None) if group is not None else None
    if group_type:
        return group_type
    if _kind_of(event) in FORMAL_KINDS:
        return "formal"
    title = f" {getattr(event, 'title', '') or ''} ".lower()
    for occasion_type, words in TITLE_KEYWORDS.items():
        if any(w in title for w in words):
            return occasion_type
    return None


def season_of_month(month: int) -> str:
    """Tahmin yoksa aya göre mevsim (Kuzey yarımküre)."""
    if month in (12, 1, 2):
        return "kis"
    if month in (3, 4, 5):
        return "ilkbahar"
    if month in (6, 7, 8):
        return "yaz"
    return "sonbahar"


BODY_GROUPS = ("ust", "alt", "elbise")


def _weather_of(day: Optional[DayForecast]) -> Optional[WeatherContext]:
    """Günlük tahmini öneri motorunun hava kurallarına çevirir."""
    if day is None:
        return None
    return WeatherContext(
        headline=day.headline(),
        needs_outerwear=day.needs_outerwear,
        rainy=day.is_rainy_snowy,
        snowy=day.is_snowy,
        cold=day.min_c < COLD_MAX_C,
    )


def _pick_set(
    clothes,
    formal: bool,
    needs_outerwear: bool = False,
    used_ids: frozenset = frozenset(),
    day: Optional[DayForecast] = None,
    occasion_type: Optional[str] = None,
    season: Optional[str] = None,
    prefs=None,
):
    """Olay için asıl öneri motorundan bir kombin seçer.

    Formal olaylarda etkinlik kuralları ("formal") uygulanır: eşofman,
    şort gibi parçalar elenir, en az bir resmi parça aranır. Aynı haftadaki
    önceki olaylarda seçilen gövde parçaları mümkünse tekrar seçilmez.
    Sonuç sabittir (aynı dolap -> aynı plan); kombin yoksa boş liste.
    """
    kwargs = dict(
        limit=5,
        include_shoes=True,
        include_outerwear=needs_outerwear,
        occasion_type=occasion_type or ("formal" if formal else None),
        rng=random.Random(0),
        weather=_weather_of(day),
        prefs=prefs,
    )
    results = suggest_outfits(clothes, season=season, **kwargs)
    if not results and season is not None:
        # Mevsim filtresi dolabı boşalttıysa mevsimsiz dene.
        kwargs["rng"] = random.Random(0)
        results = suggest_outfits(clothes, **kwargs)
    if not results:
        return []
    for suggestion in results:
        body_ids = {
            item.id for item in suggestion.items
            if group_of_item(item) in BODY_GROUPS
        }
        if not body_ids & used_ids:
            return suggestion.items
    return results[0].items


def build_week_plan(
    events,
    clothes,
    now: datetime,
    forecast: Optional[dict[str, DayForecast]] = None,
    window_days: int = 7,
    reserved: Optional[dict[int, list]] = None,
    prefs=None,
) -> list[EventPlan]:
    """Olayları tarihe göre sıralar, hava + içgörü mesajı ekler.

    forecast: {"2026-11-03": DayForecast, ...} — verilmeyen günlerde
    hava alanı None kalır (hesap bozulmaz, sadece hava bilgisi yok).
    """
    forecast = forecast or {}
    reserved = reserved or {}
    plans: list[EventPlan] = []
    used_ids: set[int] = set()

    for event in sorted(events, key=lambda e: e.event_date):
        delta = event.event_date - now
        days = calendar_days(event.event_date, now)
        if delta.total_seconds() < 0 or days > window_days:
            continue

        kind = _kind_of(event)
        formal = kind in FORMAL_KINDS
        event_day = local_day(event.event_date)
        day_key = event_day.isoformat()
        day = forecast.get(day_key)
        occasion_type = occasion_type_of(event)
        formal = formal or occasion_type == "formal"
        event_id = getattr(event, "id", 0)
        if reserved.get(event_id):
            # Kullanıcı bu etkinlik için kombin ayırdıysa o önerilir.
            items = list(reserved[event_id])
        else:
            items = _pick_set(
                clothes,
                formal,
                needs_outerwear=bool(day and day.needs_outerwear),
                used_ids=frozenset(used_ids),
                day=day,
                occasion_type=occasion_type,
                # Tahmin yoksa aya göre mevsim: Aralık'ta sandalet önerilmez.
                season=None if day is not None else season_of_month(event_day.month),
                prefs=prefs,
            )
        used_ids.update(
            item.id for item in items if group_of_item(item) in BODY_GROUPS
        )

        weather_headline = day.headline() if day is not None else None
        if reserved.get(event_id):
            message = f"{event.title} {days_phrase(days)}: bu etkinlik için ayırdığın kombin hazır."
        elif formal:
            if items:
                message = (
                    f"{event.title} {days_phrase(days)}: dolabından "
                    f"temiz özel gün setin hazır."
                )
            else:
                message = (
                    f"{event.title} {days_phrase(days)}: temiz özel gün "
                    f"kombinin eksik; şimdi hazırlan."
                )
        else:
            message = f"{event.title} {days_phrase(days)}."

        plans.append(EventPlan(
            event_id=event_id,
            title=event.title,
            kind=kind,
            event_date=event.event_date,
            days_left=max(days, 0),
            weather_headline=weather_headline,
            needs_outerwear=bool(day and day.needs_outerwear),
            item_ids=[c.id for c in items],
            message=message,
        ))
    return plans
