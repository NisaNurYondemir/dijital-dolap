import random
from datetime import date, datetime, timedelta, timezone
from itertools import combinations
from typing import Optional

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile
from sqlalchemy.orm import Session, selectinload

from auth import get_db, get_current_user
from models.clothing import Clothing
from models.occasion import OccasionGroup
from models.outfit import Outfit, WearHistory
from models.user import User
from outfit_scoring import score_outfit
from photo_store import remove_photo, save_photo
from schemas.clothing import ClothingOut, Season
from models.calendar_event import CalendarEvent
from outfit_improve import improve_outfit
from taxonomy import resolve_main_category
from try_item import try_item
from reservations import (
    Reservation, build_reservations, find_conflict, is_shown, is_upcoming,
    order_with_reservations,
)
from schemas.outfit import (
    AlternativeOut,
    DraftEvaluateRequest,
    ImproveOut,
    ImproveRequest,
    OutfitCreate,
    OutfitEvaluateRequest,
    OutfitOut,
    OutfitScoreOut,
    OutfitSuggestion,
    OutfitUpdate,
    ReservationCheckOut,
    ReservationCheckRequest,
    ReservedEventOut,
    TryItemOut,
    TryItemRequest,
    WeakPairOut,
)
from schemas.wear import WearOut
from suggestion import (
    ItemHistory, PairHistory, WeatherContext, group_of_item, suggest_outfits,
)
from style_profile import (
    StyleItem,
    StyleOutfit,
    StyleWear,
    StyleWeights,
    build_style_profile,
    build_style_weights,
)
from weather import (
    WeatherError, fetch_daily_forecast, fetch_weather, needs_outerwear_with_bias,
)
from weather_rules import COLD_MAX_C

router = APIRouter(prefix="/outfits", tags=["outfits"])
def get_owned_outfit(outfit_id: int, db: Session, user: User) -> Outfit:
    outfit = (
        db.query(Outfit)
        .options(
            selectinload(Outfit.groups),
            selectinload(Outfit.clothes),
            selectinload(Outfit.reserved_event),
        )
        .filter(
            Outfit.id == outfit_id,
            Outfit.user_id == user.id,
        )
        .first()
    )
    if not outfit:
        raise HTTPException(404, "Kombin bulunamadı")
    return outfit


def _event_out(event: CalendarEvent) -> ReservedEventOut:
    res = Reservation(
        outfit_id=0, outfit_name=None, event_id=event.id,
        event_title=event.title, event_date=event.event_date,
        body_ids=frozenset(), all_ids=frozenset(),
    )
    return ReservedEventOut(
        id=event.id, title=event.title, event_date=event.event_date,
        message=res.message,
    )


def _reservation_out(res: Reservation) -> ReservedEventOut:
    return ReservedEventOut(
        id=res.event_id, title=res.event_title, event_date=res.event_date,
        message=res.message,
    )


def _outfit_out(outfit: Outfit) -> OutfitOut:
    """Kaydedilmiş kombini güncel uyum puanıyla birlikte döndürür."""
    base = OutfitOut.model_validate(outfit)
    event = outfit.reserved_event
    base = base.model_copy(update={
        "reserved_event": _event_out(event)
        if event is not None and is_shown(event.event_date) else None,
    })
    if len(outfit.clothes) < 2:
        return base
    occasion_type = (
        outfit.groups[0].occasion_type if outfit.groups else None
    )
    result = score_outfit(outfit.clothes, occasion_type)
    return base.model_copy(
        update={
            "score": result.score,
            "color_score": result.color_score,
            "pattern_score": result.pattern_score,
            "occasion_score": result.occasion_score,
            "reasons": result.reasons,
        }
    )


def resolve_clothes(clothing_ids: list[int], db: Session, user: User) -> list[Clothing]:
    """ID listesini kullanıcıya ait Clothing nesnelerine çevirir."""
    clothing_ids = list(dict.fromkeys(clothing_ids))   # tekrar eden id'ler
    items = db.query(Clothing).filter(
        Clothing.id.in_(clothing_ids),
        Clothing.user_id == user.id,
        Clothing.deleted_at.is_(None),
    ).all()
    if len(items) != len(clothing_ids):
        raise HTTPException(404, "Bir veya daha fazla kıyafet bulunamadı")
    return items


def resolve_reserved_event(
    event_id: Optional[int], db: Session, user: User,
) -> Optional[CalendarEvent]:
    """Ayrılacak etkinliği doğrular: kullanıcıya ait ve bugün/ileri tarihli."""
    if event_id is None:
        return None
    event = (
        db.query(CalendarEvent)
        .filter(CalendarEvent.id == event_id, CalendarEvent.user_id == user.id)
        .first()
    )
    if not event:
        raise HTTPException(404, "Etkinlik bulunamadı")
    if not is_shown(event.event_date):
        raise HTTPException(422, "Geçmiş bir etkinlik için kombin ayrılamaz")
    return event


def active_reservations(db: Session, user: User) -> list[Reservation]:
    """Kullanıcının ileri tarihli etkinlikler için ayırdığı kombinler."""
    outfits = (
        db.query(Outfit)
        .options(selectinload(Outfit.clothes), selectinload(Outfit.reserved_event))
        .filter(Outfit.user_id == user.id, Outfit.reserved_event_id.isnot(None))
        .all()
    )
    return build_reservations(outfits)


def resolve_groups(
    occasion_ids: list[int],
    db: Session,
    user: User,
) -> list[OccasionGroup]:
    """ID listesini kullanıcıya ait amaç gruplarına çevirir (sırayı korur)."""
    ids = list(dict.fromkeys(occasion_ids))
    if not ids:
        return []
    groups = (
        db.query(OccasionGroup)
        .filter(
            OccasionGroup.id.in_(ids),
            OccasionGroup.user_id == user.id,
        )
        .all()
    )
    if len(groups) != len(ids):
        raise HTTPException(404, "Bir veya daha fazla amaç grubu bulunamadı")
    by_id = {group.id: group for group in groups}
    return [by_id[group_id] for group_id in ids]


@router.post("/", response_model=OutfitOut, status_code=201)
def create_outfit(
    req: OutfitCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    clothes = resolve_clothes(req.clothing_ids, db, current_user)
    groups = resolve_groups(req.occasion_ids, db, current_user)
    event = resolve_reserved_event(req.reserved_event_id, db, current_user)

    # Aynı parçalardan oluşan kombin zaten kayıtlıysa (çift dokunma, tekrar
    # kaydetme) yenisi açılmaz: mevcut kombine yeni amaçlar eklenir.
    wanted = {c.id for c in clothes}
    existing = next(
        (
            o for o in db.query(Outfit)
            .options(selectinload(Outfit.clothes), selectinload(Outfit.groups))
            .filter(Outfit.user_id == current_user.id)
            .all()
            if {c.id for c in o.clothes} == wanted
        ),
        None,
    )
    if existing is not None:
        known = {g.id for g in existing.groups}
        existing.groups = list(existing.groups) + [g for g in groups if g.id not in known]
        if req.name and not existing.name:
            existing.name = req.name
        if req.description and not existing.description:
            existing.description = req.description
        if req.is_favorite:
            existing.is_favorite = True
        if event is not None and existing.reserved_event_id is None:
            existing.reserved_event_id = event.id
        db.commit()
        return _outfit_out(get_owned_outfit(existing.id, db, current_user))

    outfit = Outfit(
        user_id=current_user.id,
        is_favorite=req.is_favorite,
        name=req.name,
        description=req.description,
        reserved_event_id=event.id if event else None,
    )
    outfit.clothes = clothes
    outfit.groups = groups
    db.add(outfit)
    db.commit()
    db.refresh(outfit)
    return _outfit_out(get_owned_outfit(outfit.id, db, current_user))


@router.get("/", response_model=list[OutfitOut])
def list_outfits(
    occasion_id: Optional[int] = Query(None),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    query = (
        db.query(Outfit)
        .options(
            selectinload(Outfit.groups),
            selectinload(Outfit.clothes),
            selectinload(Outfit.reserved_event),
        )
        .filter(Outfit.user_id == current_user.id)
    )
    if occasion_id is not None:
        query = query.join(Outfit.groups).filter(
            OccasionGroup.id == occasion_id
        )
    rows = query.order_by(Outfit.created_at.desc(), Outfit.id.desc()).all()
    return [_outfit_out(outfit) for outfit in rows]

def _wear_signals(
    db: Session,
    user: User,
    occasion: Optional[OccasionGroup],
) -> tuple[dict[int, ItemHistory], dict[tuple[int, int], PairHistory]]:
    """Giyim geçmişini öneri motorunun beklediği sinyallere çevirir."""
    history: dict[int, ItemHistory] = {}
    pairs: dict[tuple[int, int], PairHistory] = {}

    wears = (
        db.query(WearHistory)
        .options(selectinload(WearHistory.clothes))
        .filter(WearHistory.user_id == user.id)
        .all()
    )
    for wear in wears:
        same_occasion = (
            occasion is not None
            and wear.occasion_group_id == occasion.id
        )
        for item in wear.clothes:
            entry = history.setdefault(item.id, ItemHistory())
            entry.wear_count += 1
            if wear.rating is not None:
                entry.rating_sum += wear.rating
                entry.rating_count += 1
            if wear.worn_at is not None and (
                entry.last_worn is None or wear.worn_at > entry.last_worn
            ):
                entry.last_worn = wear.worn_at
            if same_occasion:
                entry.occasion_wear_count += 1
                if wear.rating is not None:
                    entry.occasion_rating_sum += wear.rating
                    entry.occasion_rating_count += 1

        # Birlikte giyilip puanlanan ikililer, kombin uyumunun ek sinyalidir.
        if wear.rating is not None and len(wear.clothes) >= 2:
            for first, second in combinations(wear.clothes, 2):
                key = tuple(sorted((first.id, second.id)))
                pair = pairs.setdefault(key, PairHistory())
                pair.count += 1
                pair.rating_sum += wear.rating
                pair.rating_count += 1

    if occasion is not None:
        # Henüz giyilmemiş olsa bile o amaçla kaydedilen kombinlerdeki
        # parçalar "bu amaçla kullandığın parçalar" sinyali verir.
        outfits = (
            db.query(Outfit)
            .options(selectinload(Outfit.clothes))
            .join(Outfit.groups)
            .filter(
                Outfit.user_id == user.id,
                OccasionGroup.id == occasion.id,
            )
            .all()
        )
        for outfit in outfits:
            for item in outfit.clothes:
                entry = history.setdefault(item.id, ItemHistory())
                entry.occasion_outfit_count += 1

    return history, pairs


def _style_profile_signals(
    db: Session,
    user: User,
    clothes: list[Clothing],
):
    """Tarz profili icin DB'yi saf moda girdilerine cevirir."""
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
        .filter(WearHistory.user_id == user.id)
        .all()
    ]
    outfits = [
        StyleOutfit(
            clothing_ids=[c.id for c in o.clothes],
            is_favorite=o.is_favorite,
        )
        for o in db.query(Outfit)
        .options(selectinload(Outfit.clothes))
        .filter(Outfit.user_id == user.id)
        .all()
    ]
    return items, wears, outfits


def _style_weights(
    db: Session,
    user: User,
    clothes: list[Clothing],
) -> Optional[StyleWeights]:
    items, wears, outfits = _style_profile_signals(db, user, clothes)
    profile = build_style_profile(items, wears, outfits)
    return build_style_weights(profile)


def _thermal_bias(db: Session, user: User) -> Optional[float]:
    """Kullanıcının sıcaklık hissi ortalaması (son giyimler, -2..+2).

    comfort = -2 çok üşüdüm, 0 tam ayarında, +2 çok sıcakladım. Son
    15 geri bildirim üzerinden hesaplanır; geri bildirim yoksa None.
    """
    rows = (
        db.query(WearHistory.comfort)
        .filter(
            WearHistory.user_id == user.id,
            WearHistory.comfort.isnot(None),
        )
        .order_by(WearHistory.worn_at.desc(), WearHistory.id.desc())
        .limit(15)
        .all()
    )
    values = [row[0] for row in rows]
    if not values:
        return None
    return sum(values) / len(values)


def _weather_context(
    db: Session,
    user: User,
    lat: Optional[float],
    lon: Optional[float],
    city: Optional[str],
) -> tuple[Optional[WeatherContext], Optional[str]]:
    """Konum verilmişse günlük havayı öneri motorunun bağlamına çevirir.

    Dönen: (hava bağlamı, hava kaynaklı mevsim ipucu). Hava servisi
    başarısız olursa (None, None) döner; öneri havasız devam eder.
    """
    if lat is None or lon is None:
        return None, None
    try:
        summary = fetch_weather(lat, lon, city=city)
    except WeatherError:
        return None, None
    bias = _thermal_bias(db, user)
    note: Optional[str] = None
    if bias is not None and bias <= -0.5:
        note = "Buz gibi günlerde üşüyorsun; kalın parçalar iyi gelir"
    elif bias is not None and bias >= 0.5:
        note = "Sıcaklarda terlediğin oluyor; hafif parçalar iyi gelir"
    ctx = WeatherContext(
        headline=summary.headline(),
        needs_outerwear=needs_outerwear_with_bias(summary, bias),
        rainy=summary.is_rainy_snowy,
        snowy=summary.is_snowy,
        # Üşümeye eğilimli kullanıcıda (bias <= -0.5) "soğuk" eşiği 3°C yukarı.
        cold=summary.temperature_c
        < COLD_MAX_C + (3.0 if bias is not None and bias <= -0.5 else 0.0),
        comfort_note=note,
    )
    return ctx, summary.season_hint


def _forecast_context(
    db: Session,
    user: User,
    lat: Optional[float],
    lon: Optional[float],
    day: int,
) -> tuple[Optional[WeatherContext], Optional[str]]:
    """İleri bir gün (1 = yarın) için günlük tahmini öneri bağlamına çevirir."""
    if lat is None or lon is None:
        return None, None
    try:
        forecast = fetch_daily_forecast(lat, lon, days=day + 1)
    except WeatherError:
        return None, None
    if len(forecast) <= day:
        return None, None
    target = forecast[day]
    bias = _thermal_bias(db, user)
    shift = 3.0 if bias is not None and bias <= -0.5 else 0.0
    mean = (target.min_c + target.max_c) / 2
    if mean >= 26:
        hint = "yaz"
    elif mean >= 18:
        hint = "ilkbahar"
    elif mean >= 7:
        hint = "sonbahar"
    else:
        hint = "kis"
    label = "Yarın" if day == 1 else target.date
    ctx = WeatherContext(
        headline=f"{label}: {target.headline()}",
        needs_outerwear=target.needs_outerwear or (bias is not None and bias <= -0.5 and target.min_c < 16),
        rainy=target.is_rainy_snowy,
        snowy=target.is_snowy,
        cold=target.min_c < COLD_MAX_C + shift,
    )
    return ctx, hint


def _occasion_or_404(
    occasion_id: Optional[int], db: Session, user: User,
) -> Optional[OccasionGroup]:
    if occasion_id is None:
        return None
    occasion = (
        db.query(OccasionGroup)
        .filter(OccasionGroup.id == occasion_id, OccasionGroup.user_id == user.id)
        .first()
    )
    if not occasion:
        raise HTTPException(404, "Amaç grubu bulunamadı")
    return occasion


@router.get("/suggest", response_model=list[OutfitSuggestion])
def suggest(
    season: Optional[Season] = None,
    limit: int = Query(5, ge=1, le=20),
    offset: int = Query(0, ge=0, le=100),
    include_shoes: bool = True,
    include_outerwear: bool = False,
    occasion_id: Optional[int] = Query(None),
    lat: Optional[float] = Query(None, ge=-90, le=90),
    lon: Optional[float] = Query(None, ge=-180, le=180),
    city: Optional[str] = Query(None, max_length=80),
    day: int = Query(0, ge=0, le=6, description="0 bugün, 1 yarın"),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Renk uyumu + giyim geçmişi + havaya göre önerir.

    day=1 verilirse yarının hava tahminine göre önerir.

    lat/lon verilirse Open-Meteo'dan günlük hava alınır: sıcaklığa göre
    mevsim filtresi uygulanır, soğuk/ıslak havada üst giysi önerilir ve
    nedenlerde hava bilgisi gösterilir. Hava servisi başarısız olursa
    öneri hava bilgisi olmadan devam eder.
    """
    occasion = _occasion_or_404(occasion_id, db, current_user)

    if day:
        weather_ctx, weather_season = _forecast_context(db, current_user, lat, lon, day)
    else:
        weather_ctx, weather_season = _weather_context(db, current_user, lat, lon, city)
    target_day = date.today() + timedelta(days=day)

    all_clothes = (
        db.query(Clothing).filter(Clothing.user_id == current_user.id, Clothing.deleted_at.is_(None)).all()
    )
    clothes = all_clothes
    history, pairs = _wear_signals(db, current_user, occasion)
    style = _style_weights(db, current_user, all_clothes)

    # Amaç seçiliyse ve o amaçla ilişkili yeterli parça varsa adayları daralt;
    # yoksa tüm dolaptan önererek yeni kullanıcıyı boş ekranla bırakma.
    if occasion is not None:
        related_ids = {
            item_id
            for item_id, signals in history.items()
            if signals.occasion_wear_count or signals.occasion_outfit_count
        }
        related = [item for item in all_clothes if item.id in related_ids]
        has_top = any(group_of_item(item) == "ust" for item in related)
        has_bottom = any(group_of_item(item) == "alt" for item in related)
        has_dress = any(group_of_item(item) == "elbise" for item in related)
        if (has_top and has_bottom) or has_dress:
            # Yalnızca gövde parçaları daraltılır; ayakkabı ve dış giyim
            # tüm dolaptan seçilir. Aksi hâlde o amaçla hiç ayakkabı
            # kaydedilmemişse öneriler ayakkabısız gelir.
            clothes = related + [
                item for item in all_clothes
                if item.id not in related_ids
                and group_of_item(item) not in ("ust", "alt", "elbise")
            ]

    effective_season: Optional[str] = season if season else weather_season
    outerwear = include_outerwear or (
        weather_ctx is not None and weather_ctx.needs_outerwear
    )

    def _run(candidate_clothes, season_value: Optional[str]):
        return suggest_outfits(
            candidate_clothes,
            season=season_value,
            limit=limit,
            offset=offset,   # "Başka öneriler" sayfası
            # Gün içinde sabit sıra: sayfalar ("Başka öneriler") tutarlı
            # kalır, ertesi gün eşit skorlu kombinlerin sırası değişir.
            rng=random.Random(f"{current_user.id}-{target_day.isoformat()}"),
            include_shoes=include_shoes,
            include_outerwear=outerwear,
            history=history or None,
            pair_history=pairs or None,
            occasion_name=occasion.name if occasion else None,
            occasion_type=occasion.occasion_type if occasion else None,
            weather=weather_ctx,
            style=style,
        )

    results = _run(clothes, effective_season)
    # İlişkili parçalar etkinlik kurallarına takıldıysa tüm dolaba dön;
    # böylece daraltma yüzünden boş ekran oluşmaz.
    if not results and clothes is not all_clothes:
        results = _run(all_clothes, effective_season)
    if not results and weather_season and season is None:
        # Hava filtresi dolabı sıfırladıysa mevsim kısıtını bırakır; hava
        # açıklamaları yine de önerilerin nedenlerine işlenir.
        results = _run(clothes, None)
        if not results and clothes is not all_clothes:
            results = _run(all_clothes, None)
    # Etkinlik için ayrılmış kombinler listenin sonuna, notuyla birlikte.
    ordered = order_with_reservations(results, active_reservations(db, current_user))
    return [_suggestion_out(r, res) for r, res in ordered]


def _suggestion_out(r, res: Optional[Reservation] = None) -> OutfitSuggestion:
    reasons = list(r.reasons)
    if res is not None:
        reasons.insert(0, f"Bu kombin {res.message}")
    return OutfitSuggestion(
        score=round(r.score, 3),
        color_score=round(r.color_score, 3),
        pattern_score=round(r.pattern_score, 3),
        occasion_score=round(r.occasion_score, 3),
        reasons=reasons,
        clothes=[ClothingOut.model_validate(i) for i in r.items],
        reserved_event=_reservation_out(res) if res else None,
        reserved_outfit_id=res.outfit_id if res else None,
    )


@router.post("/evaluate", response_model=OutfitScoreOut)
def evaluate_selection(
    req: OutfitEvaluateRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kullanıcının seçtiği parçaları kaydetmeden önce puanlar."""
    clothes = resolve_clothes(req.clothing_ids, db, current_user)
    occasion_type: Optional[str] = None
    if req.occasion_id is not None:
        occasion = (
            db.query(OccasionGroup)
            .filter(
                OccasionGroup.id == req.occasion_id,
                OccasionGroup.user_id == current_user.id,
            )
            .first()
        )
        if not occasion:
            raise HTTPException(404, "Amaç grubu bulunamadı")
        occasion_type = occasion.occasion_type
    result = score_outfit(clothes, occasion_type)
    return OutfitScoreOut(
        score=result.score,
        color_score=result.color_score,
        pattern_score=result.pattern_score,
        occasion_score=result.occasion_score,
        reasons=result.reasons,
    )


def _alternative_out(alt) -> AlternativeOut:
    return AlternativeOut(
        item=ClothingOut.model_validate(alt.item),
        replaces_id=alt.replaces.id if alt.replaces is not None else None,
        score=alt.score,
        gain=alt.gain,
        reason=alt.reason,
        clothing_ids=[c.id for c in alt.clothes],
    )


@router.post("/improve", response_model=ImproveOut)
def improve_selection(
    req: ImproveRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kendi kurduğun kombin: hangi parçalar uyumsuz, dolaptan ne denenebilir.

    Aynı yuvadaki (üst yerine üst, ayakkabı yerine ayakkabı) temiz parçalar
    denenir; puanı artıranlar "şu yerine bu" olarak döner. Ayakkabı yoksa ya
    da hava soğuksa (konum verildiyse) eklenebilecek parçalar da önerilir.
    """
    selected = resolve_clothes(req.clothing_ids, db, current_user)
    occasion = _occasion_or_404(req.occasion_id, db, current_user)
    weather_ctx, _ = _weather_context(db, current_user, req.lat, req.lon, req.city)
    wardrobe = db.query(Clothing).filter(Clothing.user_id == current_user.id, Clothing.deleted_at.is_(None)).all()
    result = improve_outfit(
        selected,
        wardrobe,
        occasion_type=occasion.occasion_type if occasion else None,
        weather=weather_ctx,
    )
    return ImproveOut(
        score=result.score,
        weather=weather_ctx.headline if weather_ctx else None,
        weak_pairs=[
            WeakPairOut(first_id=p.first.id, second_id=p.second.id,
                        score=p.score, reason=p.reason)
            for p in result.weak_pairs
        ],
        swaps=[_alternative_out(a) for a in result.swaps],
        additions=[_alternative_out(a) for a in result.additions],
        tips=result.tips,
    )


@router.post("/reservation-check", response_model=ReservationCheckOut)
def reservation_check(
    req: ReservationCheckRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Giyilmek istenen parçalar bir etkinlik için ayrılmış kombin mi?"""
    ids = set(req.clothing_ids)
    if req.outfit_id is not None:
        ids |= {c.id for c in get_owned_outfit(req.outfit_id, db, current_user).clothes}
    res = find_conflict(active_reservations(db, current_user), ids)
    if res is None:
        return ReservationCheckOut(reserved=False)
    return ReservationCheckOut(
        reserved=True, outfit_id=res.outfit_id, event=_reservation_out(res),
    )


@router.post("/evaluate-draft", response_model=OutfitScoreOut)
def evaluate_draft(
    req: DraftEvaluateRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Boydan fotoğraftan ayrıştırılan, henüz KAYDEDİLMEMİŞ parçaların
    kombin olarak puanı. Hiçbir şey veritabanına yazılmaz."""
    from routers.clothing_router import read_owned_sidecar

    occasion = _occasion_or_404(req.occasion_id, db, current_user)
    items = []
    for i, part in enumerate(req.parts):
        side = read_owned_sidecar(part.temp_image, current_user)
        palette = side.get("palette")
        hsl_changed = part.hue is not None and part.hue != side.get("hue")
        if hsl_changed and palette:
            # Damlalıkla seçilen renk baskın renk olur.
            palette = [dict(palette[0], hue=part.hue, saturation=part.saturation,
                            lightness=part.lightness, name=part.color_name),
                       *palette[1:]]
        items.append(Clothing(
            id=-(i + 1),
            user_id=current_user.id,
            category=part.category,
            main_category=resolve_main_category(part.category, part.main_category),
            season="tum",
            hue=part.hue if part.hue is not None else side.get("hue"),
            saturation=part.saturation if part.saturation is not None else side.get("saturation"),
            lightness=part.lightness if part.lightness is not None else side.get("lightness"),
            color_name=part.color_name or side.get("color_name"),
            palette=palette,
            pattern=part.pattern or side.get("pattern"),
            pattern_scale=side.get("pattern_scale"),
            is_dirty=False, needs_ironing=False, is_ironed=False,
            rain_sensitive=False, wear_count_since_wash=0,
        ))
    result = score_outfit(items, occasion.occasion_type if occasion else None)
    for item in items:
        if item in db:
            db.expunge(item)
    return {
        "score": result.score,
        "color_score": result.color_score,
        "pattern_score": result.pattern_score,
        "occasion_score": result.occasion_score,
        "reasons": result.reasons,
    }


@router.post("/try-item", response_model=TryItemOut)
def try_new_item(
    req: TryItemRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Mağazada dene: analiz edilmiş ama KAYDEDİLMEMİŞ parçayla kombinler.

    Parça veritabanına yazılmaz; yalnızca /clothes/analyze'ın bıraktığı
    geçici analiz notu okunur. Kullanıcı alırsa POST /clothes/ ile (aynı
    temp_image) kaydeder, vazgeçerse DELETE /clothes/analyze/{temp_image}.
    """
    # Geç içe aktarma: clothing_router CLIP/rembg yükler.
    from routers.clothing_router import read_owned_sidecar

    side = read_owned_sidecar(req.temp_image, current_user)
    occasion = _occasion_or_404(req.occasion_id, db, current_user)
    weather_ctx, _ = _weather_context(db, current_user, req.lat, req.lon, req.city)
    new_item = Clothing(
        id=0,
        user_id=current_user.id,
        category=req.category,
        main_category=resolve_main_category(req.category, req.main_category),
        season=side.get("season") or "tum",
        hue=side.get("hue"),
        saturation=side.get("saturation"),
        lightness=side.get("lightness"),
        color_name=side.get("color_name"),
        palette=side.get("palette"),
        pattern=side.get("pattern"),
        pattern_scale=side.get("pattern_scale"),
        is_dirty=False,
        needs_ironing=False,
        is_ironed=False,
        rain_sensitive=False,
        wear_count_since_wash=0,
        image_path=f"uploads/tmp/{req.temp_image}",
        created_at=datetime.now(timezone.utc),
    )
    wardrobe = db.query(Clothing).filter(Clothing.user_id == current_user.id, Clothing.deleted_at.is_(None)).all()
    result = try_item(
        new_item,
        wardrobe,
        limit=req.limit,
        occasion_type=occasion.occasion_type if occasion else None,
        occasion_name=occasion.name if occasion else None,
        weather=weather_ctx,
        rng=random.Random(f"{current_user.id}-{req.temp_image}"),
    )
    # Geçici nesne oturuma karışmasın (yanlışlıkla kaydedilmesin).
    if new_item in db:
        db.expunge(new_item)
    return TryItemOut(
        compatibility=result.compatibility,
        verdict=result.verdict,
        matching_count=result.matching_count,
        outfits=[_suggestion_out(s) for s in result.suggestions],
        tips=result.tips,
    )


class _AlwaysWearable:
    """Parçayı kirli/ütüsüz olsa bile aday sayar (diğer özellikler aynen).

    "Hiç giymediğin parçalar" için öneri ararken parça o an kirli diye
    hiç kombin çıkmaması istenmez; kombin ileride giyilmek üzere kaydedilir.
    """

    is_wearable = True

    def __init__(self, item):
        self.__dict__["_item"] = item

    def __getattr__(self, name):
        return getattr(self.__dict__["_item"], name)


@router.get("/with-item/{item_id}", response_model=list[OutfitSuggestion])
def outfits_with_item(
    item_id: int,
    limit: int = Query(3, ge=1, le=10),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Bir parçanın yer aldığı en yüksek puanlı kombinler (dolap özetinde
    "hiç giymediğin parçalar" için). Kombinler kaydedilmez; kullanıcı
    beğendiğini POST /outfits/ ile Kombinlerim'e ekler."""
    item = (
        db.query(Clothing)
        .filter(
            Clothing.id == item_id,
            Clothing.user_id == current_user.id,
            Clothing.deleted_at.is_(None),
        )
        .first()
    )
    if not item:
        raise HTTPException(404, "Kıyafet bulunamadı")
    wardrobe = (
        db.query(Clothing)
        .filter(Clothing.user_id == current_user.id, Clothing.deleted_at.is_(None))
        .all()
    )
    target = _AlwaysWearable(item)
    result = try_item(
        target,
        [i for i in wardrobe if i.id != item.id],
        limit=max(limit * 3, 9),
        rng=random.Random(f"{current_user.id}-with-{item.id}"),
    )
    out = []
    for s in sorted(result.suggestions, key=lambda x: x.score, reverse=True)[:limit]:
        s.items = [i._item if isinstance(i, _AlwaysWearable) else i for i in s.items]
        out.append(_suggestion_out(s))
    return out


@router.get("/{outfit_id}", response_model=OutfitOut)
def get_outfit(
    outfit_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return _outfit_out(get_owned_outfit(outfit_id, db, current_user))


@router.get("/{outfit_id}/history", response_model=list[WearOut])
def get_outfit_history(
    outfit_id: int,
    limit: int = Query(50, ge=1, le=200),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kombinin giyim geçmişi: tarih, puan, sıcaklık hissi, hava bilgisi."""
    get_owned_outfit(outfit_id, db, current_user)
    return (
        db.query(WearHistory)
        .options(selectinload(WearHistory.clothes))
        .filter(
            WearHistory.outfit_id == outfit_id,
            WearHistory.user_id == current_user.id,
        )
        .order_by(WearHistory.worn_at.desc(), WearHistory.id.desc())
        .limit(limit)
        .all()
    )


@router.patch("/{outfit_id}", response_model=OutfitOut)
def update_outfit(
    outfit_id: int,
    req: OutfitUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    outfit = get_owned_outfit(outfit_id, db, current_user)

    if req.is_favorite is not None:
        outfit.is_favorite = req.is_favorite

    changes = req.model_dump(exclude_unset=True)
    changes.pop("is_favorite", None)
    changes.pop("clothing_ids", None)
    changes.pop("occasion_ids", None)
    if "reserved_event_id" in changes:
        event = resolve_reserved_event(changes.pop("reserved_event_id"), db, current_user)
        outfit.reserved_event_id = event.id if event else None
    for field, value in changes.items():
        setattr(outfit, field, value)

    if req.clothing_ids is not None:
        outfit.clothes = resolve_clothes(req.clothing_ids, db, current_user)

    if req.occasion_ids is not None:
        outfit.groups = resolve_groups(req.occasion_ids, db, current_user)

    db.commit()
    db.refresh(outfit)
    return _outfit_out(get_owned_outfit(outfit.id, db, current_user))


@router.delete("/{outfit_id}", status_code=204)
def delete_outfit(
    outfit_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    outfit = get_owned_outfit(outfit_id, db, current_user)
    photo = outfit.photo_path
    db.delete(outfit)
    db.commit()
    remove_photo(photo)


@router.post("/{outfit_id}/photo", response_model=OutfitOut)
async def upload_outfit_photo(
    outfit_id: int,
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kombinin parçalar bir aradayken çekilmiş fotoğrafını ekler (ör. boydan
    fotoğraftan parça eklerken kullanılan fotoğraf). Eskisinin yerine geçer."""
    outfit = get_owned_outfit(outfit_id, db, current_user)
    path = save_photo(current_user.id, await file.read())
    old = outfit.photo_path
    outfit.photo_path = path
    db.commit()
    remove_photo(old)
    return _outfit_out(get_owned_outfit(outfit.id, db, current_user))


@router.delete("/{outfit_id}/photo", response_model=OutfitOut)
def delete_outfit_photo(
    outfit_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    outfit = get_owned_outfit(outfit_id, db, current_user)
    old = outfit.photo_path
    outfit.photo_path = None
    db.commit()
    remove_photo(old)
    return _outfit_out(get_owned_outfit(outfit.id, db, current_user))


@router.get("/{outfit_id}/score")
def get_outfit_score(
    outfit_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kombinin renk, desen ve etkinlik uyum skorlarını döner (0-1)."""
    outfit = get_owned_outfit(outfit_id, db, current_user)
    occasion_type = (
        outfit.groups[0].occasion_type if outfit.groups else None
    )
    result = score_outfit(outfit.clothes, occasion_type)
    return {
        "outfit_id": outfit_id,
        "score": result.score,
        "color_score": result.color_score,
        "pattern_score": result.pattern_score,
        "occasion_score": result.occasion_score,
        "reasons": result.reasons,
    }