""""Bu hafta ne giysem?" haftalık planlayıcı uç noktaları.

- GET  /planner/week?start=   haftanın takvim olayları + ayrılmış plan
- POST /planner/week          etkinliklere + havaya göre 7 günlük plan
- POST /planner/week/reserve  planı ayır (kombinler kaydedilir, etkinliklere
                              ayrılır; takvimde hafta "planlandı" görünür)
- DELETE /planner/week?start= ayrılmış planı kaldır
- GET  /planner/planned       takvimde vurgulanacak planlı günler/haftalar

Yeni tablo gerektirmez (veritabanı geçişi yok): plan, mevcut kombin
ayırma altyapısıyla (outfits.reserved_event_id) tutulur. Planlayıcının
oluşturduğu kombinlerin açıklaması PLAN_MARKER ile başlar; etkinliği
olmayan günler için kind="haftalik_plan" olaylar açılır.
"""
import json
from types import SimpleNamespace
from datetime import date, datetime, time, timedelta, timezone
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session, selectinload

from auth import get_current_user, get_db
from calendar_insights import local_day
from models.calendar_event import CalendarEvent
from models.clothing import Clothing
from models.occasion import OccasionGroup
from models.outfit import Outfit, WearHistory
from models.user import User
from laundry import rule_for
from occasion_types import OCCASION_TYPE_LABELS, infer_occasion_type
from outfit_rules import missing_piece_message
from reservations import MONTHS_TR, build_reservations
from user_prefs import prefs_of_user, schedule_for
from week import occasion_type_of
from schemas.clothing import ClothingOut
from weekly_planner import (
    LONG_UNWORN_DAYS,
    WEEKDAYS_TR,
    DayRequest,
    PlanEvent,
    build_weekly_plan,
)

router = APIRouter(prefix="/planner", tags=["planner"])

PLAN_KIND = "haftalik_plan"
PLAN_MARKER = "Haftalık plan"
PLAN_NOTE_PREFIX = "plan:"
WEEK_DAYS = 7
MAX_START_AHEAD = 9          # tahmin 16 gün: başlangıç + 7 gün kapsansın
SHORT_DAYS = ("Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz")


# --------------------------------------------------------------------------
# Şemalar
# --------------------------------------------------------------------------

class PlanEventIn(BaseModel):
    title: str = Field(min_length=1, max_length=60)
    occasion_group_id: Optional[int] = None
    occasion_type: Optional[str] = None
    event_id: Optional[int] = None


class PlanDayIn(BaseModel):
    date: date
    single_outfit: bool = True
    events: list[PlanEventIn] = Field(default_factory=list, max_length=4)


class LockedSlotIn(BaseModel):
    key: str = Field(min_length=1, max_length=20)
    item_ids: list[int] = Field(min_length=1, max_length=20)


class PlanRequest(BaseModel):
    start: date
    lat: Optional[float] = Field(None, ge=-90, le=90)
    lon: Optional[float] = Field(None, ge=-180, le=180)
    days: list[PlanDayIn] = Field(default_factory=list, max_length=WEEK_DAYS)
    # Alternatif seçildikten sonra: mevcut seçimler korunur, yalnızca
    # kirli kalacak parçaya dayanan yuvalar yeniden planlanır.
    locked: list[LockedSlotIn] = Field(default_factory=list, max_length=WEEK_DAYS * 4)


class ReserveSlotIn(BaseModel):
    date: date
    item_ids: list[int] = Field(min_length=1)
    events: list[PlanEventIn] = Field(default_factory=list, max_length=4)
    single_outfit: bool = True


class ReserveRequest(BaseModel):
    start: date
    slots: list[ReserveSlotIn] = Field(min_length=1, max_length=WEEK_DAYS * 4)


# --------------------------------------------------------------------------
# Yardımcılar
# --------------------------------------------------------------------------

def _check_start(start: date) -> None:
    today = date.today()
    if start < today - timedelta(days=1) or start > today + timedelta(days=MAX_START_AHEAD):
        raise HTTPException(400, "Plan bugünden en fazla 9 gün sonrası için başlayabilir")


def _week_range(start: date) -> tuple[datetime, datetime]:
    begin = datetime.combine(start, time.min, tzinfo=timezone.utc)
    return begin - timedelta(hours=14), begin + timedelta(days=WEEK_DAYS, hours=14)


def _event_at(day: date) -> datetime:
    # Öğlen UTC: Türkiye saatinde (UTC+3) de aynı gün.
    return datetime.combine(day, time(12, 0), tzinfo=timezone.utc)


def _label_range(start: date) -> str:
    end = start + timedelta(days=WEEK_DAYS - 1)
    if start.month == end.month:
        return f"{start.day}–{end.day} {MONTHS_TR[start.month - 1]}"
    return (f"{start.day} {MONTHS_TR[start.month - 1]} – "
            f"{end.day} {MONTHS_TR[end.month - 1]}")


def _groups_by_id(db: Session, user: User) -> dict[int, OccasionGroup]:
    return {
        g.id: g for g in db.query(OccasionGroup)
        .filter(OccasionGroup.user_id == user.id).all()
    }


def _group_type(group: OccasionGroup) -> Optional[str]:
    """Grubun tipi; eski "Okul" grupları (casual kalmış) okul sayılır."""
    t = group.occasion_type
    if t in (None, "casual") and infer_occasion_type(group.name) == "school":
        return "school"
    return t


def _plan_event(
    e: PlanEventIn,
    groups: dict[int, OccasionGroup],
    reserved: Optional[dict[int, Outfit]] = None,
) -> PlanEvent:
    group = groups.get(e.occasion_group_id) if e.occasion_group_id else None
    if e.occasion_group_id is not None and group is None:
        raise HTTPException(404, "Amaç grubu bulunamadı")
    occasion_type = e.occasion_type or (_group_type(group) if group else None)
    if not occasion_type:
        # Grubu olmayan "İş toplantısı", "Okul" gibi olaylar başlıktan.
        occasion_type = occasion_type_of(SimpleNamespace(title=e.title, kind="genel"))
    outfit = (reserved or {}).get(e.event_id) if e.event_id else None
    return PlanEvent(
        title=e.title.strip(),
        occasion_type=occasion_type or "casual",
        occasion_group_id=group.id if group else None,
        event_id=e.event_id,
        reserved_items=list(outfit.clothes) if outfit is not None else None,
        reserved_outfit_id=outfit.id if outfit is not None else None,
        reserved_occasion=outfit.groups[0].occasion_type
        if outfit is not None and outfit.groups else None,
    )


def _own_reserved(db: Session, user: User, event_ids) -> dict[int, Outfit]:
    """Kullanıcının etkinliklere kendisinin ayırdığı (planlayıcı dışı) kombinler."""
    ids = [i for i in event_ids if i]
    if not ids:
        return {}
    rows = (
        db.query(Outfit)
        .options(selectinload(Outfit.clothes))
        .filter(
            Outfit.user_id == user.id,
            Outfit.reserved_event_id.in_(ids),
            ~Outfit.description.like(f"{PLAN_MARKER}%") | Outfit.description.is_(None),
        )
        .order_by(Outfit.id.asc())
        .all()
    )
    out: dict[int, Outfit] = {}
    for o in rows:
        out.setdefault(o.reserved_event_id, o)
    return out


def _wear_budget(clothes, user: User) -> dict[int, Optional[int]]:
    """Parça -> kirli sepetine düşmeden önce kalan giyiliş (None = sınırsız)."""
    budget: dict[int, Optional[int]] = {}
    for c in clothes:
        rule = rule_for(c.category or "", user.laundry_rules)
        if not rule.enabled or rule.wear_limit is None:
            budget[c.id] = None
            continue
        budget[c.id] = max(1, rule.wear_limit - (c.wear_count_since_wash or 0))
    return budget


def _note_for(events: list[PlanEventIn], single: bool) -> str:
    return PLAN_NOTE_PREFIX + json.dumps({
        "single": single,
        "events": [
            {"title": e.title, "occasion_group_id": e.occasion_group_id,
             "occasion_type": e.occasion_type}
            for e in events
        ],
    }, ensure_ascii=False)


def _parse_note(note: Optional[str]) -> Optional[dict]:
    if not note or not note.startswith(PLAN_NOTE_PREFIX):
        return None
    try:
        data = json.loads(note[len(PLAN_NOTE_PREFIX):])
    except ValueError:
        return None
    return data if isinstance(data, dict) else None


def _week_events(db: Session, user: User, start: date) -> list[CalendarEvent]:
    lo, hi = _week_range(start)
    end = start + timedelta(days=WEEK_DAYS)
    rows = (
        db.query(CalendarEvent)
        .filter(
            CalendarEvent.user_id == user.id,
            CalendarEvent.event_date >= lo,
            CalendarEvent.event_date <= hi,
        )
        .order_by(CalendarEvent.event_date.asc(), CalendarEvent.id.asc())
        .all()
    )
    return [e for e in rows if start <= local_day(e.event_date) < end]


def _plan_outfits(db: Session, user: User, event_ids: list[int]) -> list[Outfit]:
    if not event_ids:
        return []
    return (
        db.query(Outfit)
        .options(selectinload(Outfit.clothes), selectinload(Outfit.reserved_event))
        .filter(
            Outfit.user_id == user.id,
            Outfit.reserved_event_id.in_(event_ids),
            Outfit.description.like(f"{PLAN_MARKER}%"),
        )
        .all()
    )


def _items_out(clothes) -> list[dict]:
    seen, out = set(), []
    for c in clothes:
        if c.id in seen:
            continue
        seen.add(c.id)
        out.append(ClothingOut.model_validate(c).model_dump(mode="json"))
    return out


def _option_out(s) -> dict:
    return {
        "item_ids": [i.id for i in s.items],
        "score": round(s.score, 3),
        "reasons": list(s.reasons),
    }


def _fetch_forecast(lat, lon) -> dict:
    if lat is None or lon is None:
        return {}
    from weather import WeatherError, fetch_daily_forecast
    try:
        return {f.date: f for f in fetch_daily_forecast(lat, lon, days=16)}
    except WeatherError:
        return {}


# --------------------------------------------------------------------------
# Uç noktalar
# --------------------------------------------------------------------------

@router.get("/week")
def get_week(
    start: date = Query(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Haftanın takvim olayları (ön doldurma için) ve varsa ayrılmış plan."""
    _check_start(start)
    prefs = prefs_of_user(current_user)
    events = _week_events(db, current_user, start)
    outfits = _plan_outfits(db, current_user, [e.id for e in events])
    by_event = {o.reserved_event_id: o for o in outfits}

    days = []
    for offset in range(WEEK_DAYS):
        day = start + timedelta(days=offset)
        prefill: list[dict] = []
        single = True
        reserved = []
        for e in events:
            if local_day(e.event_date) != day:
                continue
            outfit = by_event.get(e.id)
            if outfit is not None:
                reserved.append({
                    "outfit_id": outfit.id,
                    "event_id": e.id,
                    "title": e.title,
                    "item_ids": [c.id for c in outfit.clothes],
                })
            if e.kind == PLAN_KIND:
                data = _parse_note(e.note) or {}
                single = bool(data.get("single", True)) and single
                for pe in data.get("events") or []:
                    prefill.append({
                        "title": pe.get("title") or e.title,
                        "occasion_group_id": pe.get("occasion_group_id"),
                        "occasion_type": pe.get("occasion_type"),
                        "event_id": None,
                    })
            else:
                prefill.append({
                    "title": e.title,
                    "occasion_group_id": e.occasion_group_id,
                    "occasion_type": None,
                    "event_id": e.id,
                })
        if not prefill:
            # Takvimde bu güne olay yoksa haftalık programdan (kayıtta /
            # Ayarlar'da girilen "Pazartesi okul" gibi) doldurulur.
            for t in schedule_for(prefs, day.weekday()):
                prefill.append({
                    "title": OCCASION_TYPE_LABELS.get(t, t),
                    "occasion_group_id": None,
                    "occasion_type": t,
                    "event_id": None,
                    "from_schedule": True,
                })
        days.append({
            "date": day.isoformat(),
            "weekday": WEEKDAYS_TR[day.weekday()],
            "single_outfit": single,
            "events": prefill,
            "reserved": reserved,
        })
    return {
        "start": start.isoformat(),
        "label": _label_range(start),
        "reserved": bool(outfits),
        "days": days,
        "items": _items_out(c for o in outfits for c in o.clothes),
    }


@router.post("/week")
def plan_week(
    req: PlanRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """7 günlük kişisel plan: her gün/etkinlik için kombin + alternatifler.

    Kişiselleştirme: genel ve amaca özgü giyim geçmişi (puanlar, birlikte
    giyilen ikililer), tarz profili ve üşüme/sıcaklama eğilimi.
    """
    from routers.outfit_router import _style_weights, _thermal_bias, _wear_signals

    _check_start(req.start)
    groups = _groups_by_id(db, current_user)
    end = req.start + timedelta(days=WEEK_DAYS)
    given = {d.date: d for d in req.days}
    if any(not (req.start <= d < end) for d in given):
        raise HTTPException(400, "Gün planın haftası dışında")

    own_reserved = _own_reserved(
        db, current_user,
        {e.event_id for d in req.days for e in d.events if e.event_id},
    )
    day_reqs = []
    for offset in range(WEEK_DAYS):
        day = req.start + timedelta(days=offset)
        d = given.get(day)
        day_reqs.append(DayRequest(
            day=day,
            events=[_plan_event(e, groups, own_reserved) for e in (d.events if d else [])],
            single_outfit=d.single_outfit if d else True,
        ))

    clothes = (
        db.query(Clothing)
        .filter(Clothing.user_id == current_user.id, Clothing.deleted_at.is_(None))
        .all()
    )
    forecast = _fetch_forecast(req.lat, req.lon)

    cache: dict = {}

    def signals(group_id):
        if group_id not in cache:
            group = groups.get(group_id) if group_id is not None else None
            history, pairs = _wear_signals(db, current_user, group)
            cache[group_id] = (history or None, pairs or None,
                               group.name if group else None)
        return cache[group_id]

    global_history = signals(None)[0]
    style = _style_weights(db, current_user, clothes)

    # Etkinliklere ayrılmış kombinler: o güne kadar temiz kalsınlar ve
    # aynısı başka güne önerilmesin. Bu haftanın eski planı (yeniden
    # planlanıyor) sayılmaz.
    reserved_outfits = [
        o for o in db.query(Outfit)
        .options(selectinload(Outfit.clothes), selectinload(Outfit.reserved_event))
        .filter(Outfit.user_id == current_user.id,
                Outfit.reserved_event_id.isnot(None))
        .all()
        if not (
            (o.description or "").startswith(PLAN_MARKER)
            and o.reserved_event is not None
            and req.start <= local_day(o.reserved_event.event_date) < end
        )
    ]
    reservations = build_reservations(
        reserved_outfits, today=req.start - timedelta(days=1),
    )
    holds = [(local_day(r.event_date), r.all_ids) for r in reservations]
    other_reserved = [r.body_ids for r in reservations]

    result = build_weekly_plan(
        day_reqs, clothes, datetime.now(timezone.utc),
        forecast=forecast,
        signals=signals,
        style=style,
        thermal_bias=_thermal_bias(db, current_user),
        global_history=global_history,
        seed=f"{current_user.id}-{req.start.isoformat()}",
        avoid_body_sets=other_reserved,
        wear_budget=_wear_budget(clothes, current_user),
        holds=holds,
        locked={s.key: s.item_ids for s in req.locked},
        prefs=prefs_of_user(current_user),
    )

    used_ids: set[int] = set()
    days_out = []
    for d in result.days:
        slots_out = []
        for s in d.slots:
            for o in s.options:
                used_ids.update(i.id for i in o.items)
            slots_out.append({
                "key": s.key,
                "title": s.title,
                "combined": s.combined,
                "occasion_types": s.occasion_types,
                "events": [
                    {"title": e.title, "occasion_group_id": e.occasion_group_id,
                     "occasion_type": e.occasion_type, "event_id": e.event_id}
                    for e in s.events
                ],
                "note": s.note,
                "fixed": s.fixed,
                "reserved_outfit_id": s.reserved_outfit_id,
                "updated": s.updated,
                "laundry_short": s.laundry_short,
                "chosen": _option_out(s.options[0]) if s.options else None,
                "alternatives": [_option_out(o) for o in s.options[1:]],
            })
        days_out.append({
            "date": d.day.isoformat(),
            "weekday": d.weekday,
            "weather_headline": d.weather_headline,
            "slots": slots_out,
        })

    bonus = None
    if result.bonus is not None:
        b = result.bonus
        used_ids.update(i.id for i in b.option.items)
        bonus = {
            "item_id": b.item.id,
            "never_worn": b.never_worn,
            "days_since": b.days_since,
            "slot_key": b.slot_key,
            "date": b.day.isoformat(),
            "slot_title": b.slot_title,
            "message": b.message,
            "option": _option_out(b.option),
        }

    by_id = {c.id: c for c in clothes}
    return {
        "start": req.start.isoformat(),
        "label": _label_range(req.start),
        "has_forecast": bool(forecast),
        "season": result.season,
        "long_unworn_days": LONG_UNWORN_DAYS,
        "days": days_out,
        "bonus": bonus,
        "items": _items_out(by_id[i] for i in sorted(used_ids) if i in by_id),
    }


def _clear_week(db: Session, user: User, start: date) -> int:
    """Haftanın önceki planını kaldırır. Dönen: kaldırılan kombin sayısı.

    Planlayıcı kombinleri giyilmemişse silinir, giyildiyse (geçmiş
    korunsun) yalnızca ayırması kalkar. Planlayıcı olayları silinir;
    kullanıcının kendi olaylarına dokunulmaz.
    """
    events = _week_events(db, user, start)
    outfits = _plan_outfits(db, user, [e.id for e in events])
    for outfit in outfits:
        worn = (
            db.query(WearHistory.id)
            .filter(WearHistory.outfit_id == outfit.id)
            .first()
        )
        if worn:
            outfit.reserved_event_id = None
        else:
            outfit.groups = []
            outfit.clothes = []
            db.delete(outfit)
    db.flush()
    for e in events:
        if e.kind == PLAN_KIND:
            db.delete(e)
    return len(outfits)


@router.post("/week/reserve")
def reserve_week(
    req: ReserveRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Planı ayırır: her yuva için kombin kaydedilir ve o günün etkinliğine
    ayrılır. Aynı hafta yeniden ayrılırsa önceki plan yerine geçer."""
    _check_start(req.start)
    end = req.start + timedelta(days=WEEK_DAYS)
    if any(not (req.start <= s.date < end) for s in req.slots):
        raise HTTPException(400, "Gün planın haftası dışında")
    groups = _groups_by_id(db, current_user)

    # Kıyafetler ve kullanıcının kendi olayları doğrulanır.
    all_ids = {i for s in req.slots for i in s.item_ids}
    clothes = {
        c.id: c for c in db.query(Clothing).filter(
            Clothing.id.in_(all_ids),
            Clothing.user_id == current_user.id,
            Clothing.deleted_at.is_(None),
        ).all()
    }
    if len(clothes) != len(all_ids):
        raise HTTPException(404, "Bir veya daha fazla kıyafet bulunamadı")
    own_event_ids = {e.event_id for s in req.slots for e in s.events if e.event_id}
    own_events = {
        e.id: e for e in db.query(CalendarEvent).filter(
            CalendarEvent.id.in_(own_event_ids),
            CalendarEvent.user_id == current_user.id,
        ).all()
    } if own_event_ids else {}
    if len(own_events) != len(own_event_ids):
        raise HTTPException(404, "Etkinlik bulunamadı")
    for s in req.slots:
        for e in s.events:
            if e.occasion_group_id is not None and e.occasion_group_id not in groups:
                raise HTTPException(404, "Amaç grubu bulunamadı")

    # Plan uygun ayakkabı bulamadığı güne ayakkabısız kombin önerebilir.
    for s in req.slots:
        message = missing_piece_message([clothes[i] for i in s.item_ids], has_shoes=False)
        if message:
            raise HTTPException(422, f"{SHORT_DAYS[s.date.weekday()]} {s.date.day}: {message}")

    _clear_week(db, current_user, req.start)
    label = _label_range(req.start)
    # Kendi kombini ayrılmış etkinliklere dokunulmaz (planlayıcı onları
    # sabit gösterir); o yuvalar için yeni kombin kaydedilmez.
    already = _own_reserved(db, current_user, own_event_ids)

    created = []
    for s in sorted(req.slots, key=lambda s: s.date):
        if any(e.event_id in already for e in s.events if e.event_id):
            continue
        existing = [own_events[e.event_id] for e in s.events if e.event_id]
        new_events = [e for e in s.events if not e.event_id]
        if existing:
            target = existing[0]
            # Tek kombinde kalan yeni etkinlikler takvime ayrıca yazılır.
            for e in new_events:
                db.add(CalendarEvent(
                    user_id=current_user.id, title=e.title.strip(), kind=PLAN_KIND,
                    event_date=_event_at(s.date),
                    occasion_group_id=e.occasion_group_id,
                    note=_note_for([e], True),
                ))
        else:
            title = " + ".join(e.title.strip() for e in s.events) or "Günlük kombin"
            target = CalendarEvent(
                user_id=current_user.id,
                title=title[:80],
                kind=PLAN_KIND,
                event_date=_event_at(s.date),
                occasion_group_id=next(
                    (e.occasion_group_id for e in s.events if e.occasion_group_id), None
                ),
                note=_note_for(s.events, s.single_outfit),
            )
            db.add(target)
        db.flush()

        slot_title = " + ".join(e.title.strip() for e in s.events) or "Günlük"
        outfit = Outfit(
            user_id=current_user.id,
            name=f"{SHORT_DAYS[s.date.weekday()]} {s.date.day} · {slot_title}"[:60],
            description=f"{PLAN_MARKER} · {label}",
            reserved_event_id=target.id,
        )
        outfit.clothes = [clothes[i] for i in dict.fromkeys(s.item_ids)]
        outfit.groups = [
            groups[g] for g in dict.fromkeys(
                e.occasion_group_id for e in s.events if e.occasion_group_id
            )
        ]
        db.add(outfit)
        db.flush()
        created.append({"outfit_id": outfit.id, "event_id": target.id,
                        "date": s.date.isoformat()})
    db.commit()
    return {"start": req.start.isoformat(), "label": label, "reserved": created}


@router.delete("/week", status_code=204)
def cancel_week(
    start: date = Query(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _check_start(start)
    _clear_week(db, current_user, start)
    db.commit()


@router.get("/planned")
def planned_days(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Takvimde vurgulanacak, planlayıcıyla ayrılmış günler ve haftalar."""
    outfits = (
        db.query(Outfit)
        .options(selectinload(Outfit.reserved_event))
        .filter(
            Outfit.user_id == current_user.id,
            Outfit.reserved_event_id.isnot(None),
            Outfit.description.like(f"{PLAN_MARKER}%"),
        )
        .all()
    )
    days = sorted({
        local_day(o.reserved_event.event_date)
        for o in outfits if o.reserved_event is not None
    })
    weeks: list[dict] = []
    for d in days:
        if weeks and (d - date.fromisoformat(weeks[-1]["start"])).days < WEEK_DAYS:
            weeks[-1]["end"] = d.isoformat()
        else:
            weeks.append({"start": d.isoformat(), "end": d.isoformat()})
    return {"days": [d.isoformat() for d in days], "weeks": weeks}
