"""Valiz hazırlama uç noktası: POST /packing/plan."""
import random
from datetime import date, datetime, time, timedelta, timezone
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session, selectinload

from auth import get_current_user, get_db
from feedback import disliked_sets, liked_sets
from models.calendar_event import CalendarEvent
from models.clothing import Clothing
from models.user import User
from packing import (
    DEFAULT_TRIP_DAYS, MAX_TRIP_DAYS, TripDay, build_packing, day_context,
    group_counts, parse_trip,
)
from schemas.clothing import ClothingOut
from user_prefs import prefs_of_user
from weather import WeatherError, fetch_daily_forecast, geocode
from week import occasion_type_of, season_of_month

router = APIRouter(prefix="/packing", tags=["packing"])

FORECAST_DAYS = 16   # Open-Meteo en fazla 16 gün ileriyi tahmin eder
TR_TZ = timezone(timedelta(hours=3))


class PackingRequest(BaseModel):
    # "3 gün İstanbul", "İstanbul'a 5 günlük", "hafta sonu Ankara"
    text: str = Field("", max_length=120)
    start_date: Optional[date] = None      # boşsa yarın
    days: Optional[int] = Field(None, ge=1, le=MAX_TRIP_DAYS)  # metindekini ezer
    # Şehir verilmezse (ya da bulunamazsa) bu konumun havası kullanılır
    lat: Optional[float] = Field(None, ge=-90, le=90)
    lon: Optional[float] = Field(None, ge=-180, le=180)


def _local_date(value: datetime) -> date:
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(TR_TZ).date()


@router.post("/plan")
def plan_packing(
    req: PackingRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Gezi süresi + şehir -> gün gün kombin ve az parçalı valiz listesi.

    Hava tahmini (16 güne kadar) ve takvimdeki etkinlikler hesaba katılır;
    tesettür, istenmeyen parçalar ve diğer kesin kurallar günlük önerilerle
    aynıdır. Hiçbir şey kaydedilmez.
    """
    from routers.outfit_router import (
        _feedback_rows, _style_weights, _thermal_bias, _wear_signals,
    )

    trip = parse_trip(req.text)
    n_days = req.days or trip.days or DEFAULT_TRIP_DAYS
    today = datetime.now(TR_TZ).date()
    start = req.start_date or (today + timedelta(days=1))
    if start < today:
        raise HTTPException(422, "Başlangıç tarihi geçmişte olamaz")
    end = start + timedelta(days=n_days - 1)

    warnings: list[str] = []
    city_name: Optional[str] = None
    lat, lon = req.lat, req.lon
    if trip.city:
        try:
            found = geocode(trip.city, count=1)
        except WeatherError:
            found = []
        if found:
            city_name = found[0]["name"]
            lat, lon = found[0]["latitude"], found[0]["longitude"]
        else:
            city_name = trip.city
            lat = lon = None
            warnings.append(
                f"“{trip.city}” için hava durumu bulunamadı; mevsime göre seçtim."
            )

    forecast: dict[str, object] = {}
    if lat is not None and lon is not None and (start - today).days < FORECAST_DAYS:
        try:
            for f in fetch_daily_forecast(lat, lon, days=FORECAST_DAYS):
                forecast[f.date] = f
        except WeatherError:
            warnings.append("Hava servisine ulaşılamadı; mevsime göre seçtim.")

    events = (
        db.query(CalendarEvent)
        .options(selectinload(CalendarEvent.occasion_group))
        .filter(
            CalendarEvent.user_id == current_user.id,
            CalendarEvent.event_date >= datetime.combine(start, time.min, TR_TZ),
            CalendarEvent.event_date < datetime.combine(end + timedelta(days=1), time.min, TR_TZ),
        )
        .all()
    )
    events_by_day: dict[date, list[CalendarEvent]] = {}
    for ev in events:
        events_by_day.setdefault(_local_date(ev.event_date), []).append(ev)

    bias = _thermal_bias(db, current_user)
    days: list[TripDay] = []
    for i in range(n_days):
        d = start + timedelta(days=i)
        day_events = events_by_day.get(d, [])
        occasion = next(
            (t for t in (occasion_type_of(e) for e in day_events) if t), None
        )
        fc = forecast.get(d.isoformat())
        if fc is not None:
            ctx, season = day_context(fc, bias)
            days.append(TripDay(
                date=d, weather=ctx, season=season, occasion_type=occasion,
                events=[e.title for e in day_events], headline=fc.headline(),
                min_c=fc.min_c, max_c=fc.max_c,
            ))
        else:
            days.append(TripDay(
                date=d, season=season_of_month(d.month), occasion_type=occasion,
                events=[e.title for e in day_events],
            ))

    clothes = (
        db.query(Clothing)
        .filter(Clothing.user_id == current_user.id, Clothing.deleted_at.is_(None))
        .all()
    )
    feedback = _feedback_rows(db, current_user)
    history, pairs = _wear_signals(db, current_user, None, feedback)
    result = build_packing(
        clothes,
        days,
        prefs=prefs_of_user(current_user),
        history=history,
        pair_history=pairs,
        style=_style_weights(db, current_user, clothes),
        disliked=disliked_sets(feedback),
        liked=liked_sets(feedback),
        # İki gün ve sonrasına kadar kirli parça yıkanabilir.
        include_unwashed=(start - today).days >= 2,
        rng=random.Random(f"{current_user.id}-pack-{start.isoformat()}-{n_days}"),
    )

    return {
        "city": city_name,
        "days": n_days,
        "start_date": start,
        "end_date": end,
        "has_forecast": any(d.weather is not None for d in days),
        "summary": result.summary,
        "groups": group_counts(result.items),
        "items": [ClothingOut.model_validate(i) for i in result.items],
        "day_plans": [
            {
                "date": p.date,
                "weather": p.headline,
                "events": p.events,
                "item_ids": [i.id for i in p.items],
                "note": p.note,
            }
            for p in result.days
        ],
        "extras": result.extras,
        "warnings": warnings + result.warnings,
    }
