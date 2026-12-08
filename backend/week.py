"""Hafta planı: yaklaşan olaylar + hava tahmini + kombin önerisi.

Takvimdeki olayları 7 günlük pencerede ele alır; o günün tahmini
(varsa) ve kullanıcının temiz dolabı ile her olay için kısa bir
hazırlık önerisi üretir. Veritabanından bağımsız, test edilebilir.
"""
import random
from dataclasses import dataclass, field
from datetime import datetime
from typing import Optional

from calendar_insights import FORMAL_KINDS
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
):
    """Olay için asıl öneri motorundan bir kombin seçer.

    Formal olaylarda etkinlik kuralları ("formal") uygulanır: eşofman,
    şort gibi parçalar elenir, en az bir resmi parça aranır. Aynı haftadaki
    önceki olaylarda seçilen gövde parçaları mümkünse tekrar seçilmez.
    Sonuç sabittir (aynı dolap -> aynı plan); kombin yoksa boş liste.
    """
    results = suggest_outfits(
        clothes,
        limit=5,
        include_shoes=True,
        include_outerwear=needs_outerwear,
        occasion_type="formal" if formal else None,
        rng=random.Random(0),
        weather=_weather_of(day),
    )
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
) -> list[EventPlan]:
    """Olayları tarihe göre sıralar, hava + içgörü mesajı ekler.

    forecast: {"2026-11-03": DayForecast, ...} — verilmeyen günlerde
    hava alanı None kalır (hesap bozulmaz, sadece hava bilgisi yok).
    """
    forecast = forecast or {}
    plans: list[EventPlan] = []
    used_ids: set[int] = set()

    for event in sorted(events, key=lambda e: e.event_date):
        delta = event.event_date - now
        days = delta.days
        if delta.total_seconds() < 0 or days > window_days:
            continue

        kind = _kind_of(event)
        formal = kind in FORMAL_KINDS
        day_key = event.event_date.date().isoformat()
        day = forecast.get(day_key)
        items = _pick_set(
            clothes,
            formal,
            needs_outerwear=bool(day and day.needs_outerwear),
            used_ids=frozenset(used_ids),
            day=day,
        )
        used_ids.update(
            item.id for item in items if group_of_item(item) in BODY_GROUPS
        )

        weather_headline = day.headline() if day is not None else None
        if formal:
            if items:
                message = (
                    f"{event.title} {days} gün sonra: dolabından "
                    f"temiz özel gün setin hazır."
                )
            else:
                message = (
                    f"{event.title} {days} gün sonra: temiz özel gün "
                    f"kombinin eksik; şimdi hazırlan."
                )
        else:
            message = f"{event.title} {days} gün sonra."

        plans.append(EventPlan(
            event_id=getattr(event, "id", 0),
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
