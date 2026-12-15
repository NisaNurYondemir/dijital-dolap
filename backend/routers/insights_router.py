from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from typing import Optional

from fastapi import APIRouter, Depends, Query
from sqlalchemy import func
from sqlalchemy.orm import Session, selectinload

from auth import get_current_user, get_db
from insights import build_wardrobe_insights
from models.clothing import Clothing
from models.outfit import Outfit, WearHistory, wear_items
from models.occasion import OccasionGroup
from models.user import User
from style_profile import (
    StyleItem,
    StyleOutfit,
    StyleWear,
    build_style_profile,
)

router = APIRouter(prefix="/insights", tags=["insights"])


def color_hex(c) -> str:
    h = int(c.hue) if c.hue is not None else 210
    s = (c.saturation or 0) / 100.0
    l = (c.lightness or 70) / 100.0
    return f"hsl({h},{int(c.saturation or 0)}%,{int(c.lightness or 70)}%)"


@router.get("/wardrobe")
def wardrobe_dashboard(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kullanıcının dolap özeti + kısa Türkçe içgörüler."""
    user_id = current_user.id
    clothes = (
        db.query(Clothing).filter(Clothing.user_id == user_id, Clothing.deleted_at.is_(None)).all()
    )
    items = len(clothes)
    dirty = sum(1 for c in clothes if c.is_dirty)
    ironing = sum(1 for c in clothes if c.needs_ironing)
    wearable = sum(1 for c in clothes if c.is_wearable)

    # Mevsim dağılımı
    season_counts: dict[str, int] = {}
    for c in clothes:
        # Birden fazla mevsimli parça her mevsimde sayılır; "tum" ayrı kalır.
        for s in (c.season or "tum").split(","):
            season_counts[s] = season_counts.get(s, 0) + 1

    # Kategori dağılımı (+ giyilme sayıları)
    cat_rows = (
        db.query(
            Clothing.category,
            func.count(wear_items.c.wear_id).label("wears"),
        )
        .outerjoin(wear_items, wear_items.c.clothing_id == Clothing.id)
        .filter(Clothing.user_id == user_id, Clothing.deleted_at.is_(None))
        .group_by(Clothing.category)
        .order_by(func.count(wear_items.c.wear_id).desc())
        .all()
    )
    by_category = [
        {"category": row[0], "count": 0, "wears": int(row[1] or 0)}
        for row in cat_rows
    ]
    cat_count = {}
    for c in clothes:
        cat_count[c.category] = cat_count.get(c.category, 0) + 1
    for row in by_category:
        row["count"] = cat_count.get(row["category"], 0)

    # En çok giyilenler / hiç giyilmeyenler
    wear_q = (
        db.query(
            Clothing.id.label("id"),
            Clothing.category.label("category"),
            Clothing.color_name.label("color_name"),
            Clothing.image_path.label("image_path"),
            Clothing.hue.label("hue"),
            Clothing.saturation.label("saturation"),
            Clothing.lightness.label("lightness"),
            func.count(wear_items.c.wear_id).label("wear_count"),
            func.max(WearHistory.worn_at).label("last_worn"),
            func.avg(WearHistory.rating).label("avg_rating"),
        )
        .join(wear_items, wear_items.c.clothing_id == Clothing.id)
        .join(WearHistory, WearHistory.id == wear_items.c.wear_id)
        # Dolaptan silinen (arşivlenen) parçalar özetlerde görünmez.
        .filter(Clothing.user_id == user_id, Clothing.deleted_at.is_(None))
        .group_by(Clothing.id)
    )
    top_worn_rows = (
        wear_q.order_by(func.count(wear_items.c.wear_id).desc()).limit(5).all()
    )
    # tüm giyilmiş parça id'leri (hiç giyilmeyenleri bulmak için)
    all_worn_ids = {
        row[0]
        for row in (
            db.query(wear_items.c.clothing_id)
            .join(WearHistory, WearHistory.id == wear_items.c.wear_id)
            .filter(WearHistory.user_id == user_id)
            .distinct()
            .all()
        )
    }

    def item_dict(row) -> dict:
        return {
            "id": row.id,
            "category": row.category,
            "color_name": row.color_name,
            "color": color_hex(
                SimpleNamespace(
                    hue=row.hue,
                    saturation=row.saturation,
                    lightness=row.lightness,
                )
            ),
            "image_path": row.image_path,
            "wear_count": int(row.wear_count or 0),
            "last_worn": row.last_worn,
            "avg_rating": round(float(row.avg_rating), 1) if row.avg_rating else None,
        }

    top_worn = [item_dict(r) for r in top_worn_rows]

    now = datetime.now(timezone.utc)
    never_worn = []
    for c in clothes:
        if c.id in all_worn_ids:
            continue
        days = None
        if c.created_at:
            days = max((now - c.created_at).days, 0)
        never_worn.append({
            "id": c.id,
            "category": c.category,
            "color_name": c.color_name,
            "color": color_hex(c),
            "image_path": c.image_path,
            "days_in_wardrobe": days,
            "dirty_or_ironing": not c.is_wearable,
        })

    # Amaç kullanımı (occasion_group bazında)
    occ_rows = (
        db.query(
            OccasionGroup.name,
            OccasionGroup.emoji,
            func.count(WearHistory.id),
            func.avg(WearHistory.rating),
        )
        .join(
            WearHistory,
            WearHistory.occasion_group_id == OccasionGroup.id,
        )
        .filter(
            WearHistory.user_id == user_id,
            WearHistory.occasion_group_id.isnot(None),
        )
        .group_by(OccasionGroup.id)
        .order_by(func.count(WearHistory.id).desc())
        .all()
    )
    occasion_usage = [
        {
            "name": name,
            "emoji": emoji,
            "wears": int(count),
            "avg_rating": round(float(avg), 1) if avg else None,
        }
        for name, emoji, count, avg in occ_rows
    ]

    wear_total = (
        db.query(func.count(WearHistory.id))
        .filter(WearHistory.user_id == user_id)
        .scalar()
        or 0
    )

    insight_lines = build_wardrobe_insights(
        items=items,
        wearable=wearable,
        dirty=dirty,
        ironing=ironing,
        wear_total=wear_total,
        never_worn=never_worn,
        top_worn=top_worn,
        occasion_usage=occasion_usage,
    )

    return {
        "totals": {
            "items": items,
            "wearable": wearable,
            "dirty": dirty,
            "ironing": ironing,
            "wear_total": wear_total,
        },
        "by_season": [
            {"season": s, "count": n}
            for s, n in sorted(season_counts.items(), key=lambda kv: -kv[1])
        ],
        "by_category": by_category,
        "top_worn": top_worn,
        "never_worn": never_worn,
        "occasion_usage": occasion_usage,
        "insight_lines": insight_lines,
    }


@router.get("/style")
def style_profile_endpoint(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kullanicinin giyim gecmisinden ogrenilmis tarz profili."""
    user_id = current_user.id
    clothes = db.query(Clothing).filter(Clothing.user_id == user_id, Clothing.deleted_at.is_(None)).all()

    items = [
        StyleItem(
            id=c.id,
            category=c.category,
            hue=c.hue,
            saturation=c.saturation,
            lightness=c.lightness,
        )
        for c in clothes
    ]
    wears = [
        StyleWear(
            clothing_ids=[c.id for c in w.clothes],
            rating=w.rating,
            worn_at=w.worn_at,
        )
        for w in db.query(WearHistory)
        .options(selectinload(WearHistory.clothes))
        .filter(WearHistory.user_id == user_id)
        .all()
    ]
    outfits = [
        StyleOutfit(
            clothing_ids=[c.id for c in o.clothes],
            is_favorite=o.is_favorite,
        )
        for o in db.query(Outfit)
        .options(selectinload(Outfit.clothes))
        .filter(Outfit.user_id == user_id)
        .all()
    ]

    profile = build_style_profile(items, wears, outfits)
    return {
        "wear_total": profile.wear_total,
        "confidence": profile.confidence,
        "top_categories": [
            {"name": c.name, "count": c.count, "share": round(c.share, 3)}
            for c in profile.top_categories
        ],
        "hue_buckets": [
            {
                "bucket": b.bucket,
                "label": b.label,
                "count": b.count,
                "share": round(b.share, 3),
            }
            for b in profile.hue_buckets
        ],
        "neutral_share": round(profile.neutral_share, 3),
        "contrast": (
            round(profile.contrast, 3)
            if profile.contrast is not None
            else None
        ),
        "signature_pair": profile.signature_pair,
        "summary": profile.summary,
    }


def _plan_dict(plan) -> dict:
    return {
        "event_id": plan.event_id,
        "title": plan.title,
        "kind": plan.kind,
        "event_date": plan.event_date,
        "days_left": plan.days_left,
        "weather_headline": plan.weather_headline,
        "needs_outerwear": plan.needs_outerwear,
        "item_ids": plan.item_ids,
        "message": plan.message,
    }


@router.get("/week")
def week_plan(
    lat: Optional[float] = Query(None, ge=-90, le=90),
    lon: Optional[float] = Query(None, ge=-180, le=180),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Önümüzdeki 7 gün: yaklaşan olaylar + hava + hazır set önerisi.

    lat/lon verilirse olay günleri için Open-Meteo günlük tahmin
    alınır; servis başarısızsa plan hava bilgisi olmadan devam eder.
    """
    from datetime import datetime, timezone

    from models.calendar_event import CalendarEvent
    from week import build_week_plan
    from weather import WeatherError, fetch_daily_forecast

    now = datetime.now(timezone.utc)
    events = (
        db.query(CalendarEvent)
        .filter(
            CalendarEvent.user_id == current_user.id,
            CalendarEvent.event_date >= now,
            CalendarEvent.event_date <= now + timedelta(days=8),
        )
        .all()
    )
    clothes = (
        db.query(Clothing).filter(Clothing.user_id == current_user.id, Clothing.deleted_at.is_(None)).all()
    )

    forecast_by_date: dict[str, object] = {}
    if lat is not None and lon is not None:
        try:
            forecast_by_date = {
                f.date: f for f in fetch_daily_forecast(lat, lon, days=8)
            }
        except WeatherError:
            forecast_by_date = {}

    event_ids = [e.id for e in events]
    reserved: dict[int, list] = {}
    if event_ids:
        for outfit in (
            db.query(Outfit)
            .options(selectinload(Outfit.clothes))
            .filter(
                Outfit.user_id == current_user.id,
                Outfit.reserved_event_id.in_(event_ids),
            )
            .all()
        ):
            reserved.setdefault(outfit.reserved_event_id, list(outfit.clothes))

    plans = build_week_plan(events, clothes, now, forecast_by_date, reserved=reserved)
    items_by_id = {c.id: c for c in clothes}
    return {
        "generated_at": now,
        "has_forecast": bool(forecast_by_date),
        "plans": [_plan_dict(p) for p in plans],
        "items": [
            {
                "id": items_by_id[i].id,
                "category": items_by_id[i].category,
                "color_name": items_by_id[i].color_name,
                "color": color_hex(items_by_id[i]),
                "image_path": items_by_id[i].image_path,
            }
            for i in sorted({i for p in plans for i in p.item_ids})
            if i in items_by_id
        ],
    }
