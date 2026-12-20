import uuid
from datetime import datetime, timedelta, timezone
from io import BytesIO
from pathlib import Path
from typing import Optional

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile
from PIL import Image, ImageOps, UnidentifiedImageError
from sqlalchemy import func
from sqlalchemy.orm import Session, selectinload

from auth import get_db, get_current_user
from laundry import rule_for, should_mark_dirty
from models.clothing import Clothing
from models.occasion import OccasionGroup
from models.outfit import Outfit, WearHistory, wear_items
from models.user import User
from outfit_scoring import score_outfit
from schemas.wear import (
    WearCreate,
    WearDetailOut,
    WearItemsAdd,
    WearOut,
    WearUpdate,
)

router = APIRouter(prefix="/wear", tags=["wear"])

# Giyilen kombin fotoğrafları: backend/uploads/wear (main.py /uploads'ı servis eder)
WEAR_PHOTO_DIR = Path(__file__).resolve().parent.parent / "uploads" / "wear"
MAX_WEAR_PHOTO_BYTES = 15 * 1024 * 1024
WEAR_PHOTO_MAX_SIDE = 1600


def _wear_options():
    return (
        selectinload(WearHistory.clothes),
        selectinload(WearHistory.extra_clothes),
    )


def get_owned_wear(entry_id: int, db: Session, user: User) -> WearHistory:
    entry = (
        db.query(WearHistory)
        .options(*_wear_options())
        .filter(WearHistory.id == entry_id, WearHistory.user_id == user.id)
        .first()
    )
    if not entry:
        raise HTTPException(404, "Giyim kaydı bulunamadı")
    return entry


def _resolve_clothes(
    outfit_id: Optional[int],
    clothing_ids: Optional[list[int]],
    db: Session,
    user: User,
) -> tuple[Optional[Outfit], list[Clothing]]:
    """Kombin ve/veya tek tek parçalardan giyilen kıyafetleri çözer."""
    outfit: Optional[Outfit] = None
    clothes: list[Clothing] = []

    if outfit_id is not None:
        outfit = (
            db.query(Outfit)
            .options(selectinload(Outfit.clothes))
            .filter(Outfit.id == outfit_id, Outfit.user_id == user.id)
            .first()
        )
        if not outfit:
            raise HTTPException(404, "Kombin bulunamadı")
        clothes = list(outfit.clothes)

    # Tekrarları at, sırayı koru
    ids = list(dict.fromkeys(clothing_ids or []))
    if ids:
        found = (
            db.query(Clothing)
            .filter(Clothing.id.in_(ids), Clothing.user_id == user.id,
                    Clothing.deleted_at.is_(None))
            .all()
        )
        if len(found) != len(ids):
            raise HTTPException(404, "Bir veya daha fazla kıyafet bulunamadı")
        by_id = {item.id: item for item in found}
        existing = {item.id for item in clothes}
        for clothing_id in ids:
            if clothing_id not in existing:
                clothes.append(by_id[clothing_id])
                existing.add(clothing_id)

    if not clothes:
        raise HTTPException(422, "En az bir kombin veya kıyafet seçin")

    return outfit, clothes


def _local_date(value: datetime):
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone().date()


def _same_day_duplicate(
    worn_at: Optional[datetime],
    clothes: list[Clothing],
    db: Session,
    user: User,
) -> Optional[WearHistory]:
    """Aynı gün, aynı parça kümesiyle yapılmış giyim kaydı (varsa)."""
    target = worn_at or datetime.now(timezone.utc)
    day = _local_date(target)
    window_start = target - timedelta(days=1)
    window_end = target + timedelta(days=1)
    wanted = {c.id for c in clothes}
    candidates = (
        db.query(WearHistory)
        .options(*_wear_options())
        .filter(
            WearHistory.user_id == user.id,
            WearHistory.worn_at >= window_start,
            WearHistory.worn_at <= window_end,
        )
        .all()
    )
    for entry in candidates:
        if entry.worn_at is None:
            continue
        # Sonradan eklenen parçalar (atkı vb.) karşılaştırmaya girmez: aynı
        # öneriye tekrar "giydim" denince yeni kayıt açılmasın.
        extras = set(entry.extra_ids)
        base = {c.id for c in entry.clothes} - extras
        if _local_date(entry.worn_at) == day and (
            base == wanted or base | extras == wanted
        ):
            return entry
    return None


@router.post("/", response_model=WearOut, status_code=201)
def log_wear(
    req: WearCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Giyimi kaydeder. Kombin veya tek tek parça gönderilebilir."""
    outfit, clothes = _resolve_clothes(
        req.outfit_id, req.clothing_ids, db, current_user
    )

    group: Optional[OccasionGroup] = None
    if req.occasion_group_id is not None:
        group = (
            db.query(OccasionGroup)
            .filter(
                OccasionGroup.id == req.occasion_group_id,
                OccasionGroup.user_id == current_user.id,
            )
            .first()
        )
        if not group:
            raise HTTPException(404, "Amaç grubu bulunamadı")

    # Aynı gün aynı parçalar zaten kaydedildiyse (çift dokunma, tekrar
    # kaydetme) yeni kayıt açılmaz; yeni bilgiler mevcut kayda işlenir.
    duplicate = _same_day_duplicate(req.worn_at, clothes, db, current_user)
    if duplicate is not None:
        for field in ("rating", "comfort", "note", "weather_temp",
                      "weather_condition", "location"):
            value = getattr(req, field)
            if value is not None:
                setattr(duplicate, field, value)
        if group is not None:
            duplicate.occasion_group_id = group.id
            duplicate.occasion = group.name
        elif req.occasion and not duplicate.occasion:
            duplicate.occasion = req.occasion
        if outfit is not None and duplicate.outfit_id is None:
            duplicate.outfit_id = outfit.id
        db.commit()
        return get_owned_wear(duplicate.id, db, current_user)

    entry = WearHistory(
        user_id=current_user.id,
        outfit_id=outfit.id if outfit else None,
        rating=req.rating,
        comfort=req.comfort,
        occasion=group.name if group else req.occasion,
        occasion_group_id=group.id if group else None,
        note=req.note,
        weather_temp=req.weather_temp,
        weather_condition=req.weather_condition,
        location=req.location,
    )
    # worn_at verilmezse veritabanı varsayılanı (şimdi) kullanılır
    if req.worn_at is not None:
        entry.worn_at = req.worn_at
    entry.clothes = clothes

    # Çamaşır takibi: giyilme sayacını artır, kurala göre otomatik kirli işaretle
    for item in clothes:
        _count_wear(item, current_user)

    db.add(entry)
    db.commit()
    db.refresh(entry)
    return get_owned_wear(entry.id, db, current_user)


@router.get("/", response_model=list[WearOut])
def list_wear_history(
    limit: int = Query(100, ge=1, le=500),
    offset: int = Query(0, ge=0),
    occasion: Optional[str] = Query(None),
    occasion_group_id: Optional[int] = Query(None),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kullanıcının giyim geçmişini en yeniden eskiye döner."""
    query = (
        db.query(WearHistory)
        .options(*_wear_options())
        .filter(WearHistory.user_id == current_user.id)
    )
    if occasion is not None:
        query = query.filter(WearHistory.occasion == occasion)
    if occasion_group_id is not None:
        query = query.filter(
            WearHistory.occasion_group_id == occasion_group_id
        )
    return (
        query.order_by(WearHistory.worn_at.desc(), WearHistory.id.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )


@router.get("/stats")
def wear_stats(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Geçmişten özet: toplam, ortalama puan, amaç dağılımı, parça kullanımı."""
    total, average = (
        db.query(func.count(WearHistory.id), func.avg(WearHistory.rating))
        .filter(WearHistory.user_id == current_user.id)
        .one()
    )

    occasion_rows = (
        db.query(WearHistory.occasion, func.count(WearHistory.id))
        .filter(
            WearHistory.user_id == current_user.id,
            WearHistory.occasion.isnot(None),
        )
        .group_by(WearHistory.occasion)
        .order_by(func.count(WearHistory.id).desc())
        .all()
    )

    per_item = (
        db.query(
            Clothing.id,
            Clothing.category,
            Clothing.color_name,
            Clothing.image_path,
            func.count(wear_items.c.wear_id).label("wear_count"),
            func.max(WearHistory.worn_at).label("last_worn"),
        )
        .join(wear_items, wear_items.c.clothing_id == Clothing.id)
        .join(WearHistory, WearHistory.id == wear_items.c.wear_id)
        .filter(WearHistory.user_id == current_user.id)
        .group_by(Clothing.id)
        .order_by(func.count(wear_items.c.wear_id).desc())
        .all()
    )

    return {
        "total": total,
        "average_rating": round(float(average), 2) if average is not None else None,
        "by_occasion": [
            {"occasion": occasion, "count": count}
            for occasion, count in occasion_rows
        ],
        "per_clothing": [
            {
                "clothing_id": row.id,
                "category": row.category,
                "color_name": row.color_name,
                "image_path": row.image_path,
                "wear_count": row.wear_count,
                "last_worn": row.last_worn,
            }
            for row in per_item
        ],
    }


@router.get("/{entry_id}/detail", response_model=WearDetailOut)
def get_wear_detail(
    entry_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Geçmişteki bir kombinin ayrıntısı: parçalar (silinenler işaretli),
    giyildiği haliyle uyum puanları ve modelin yorumları."""
    entry = get_owned_wear(entry_id, db, current_user)
    clothes = list(entry.clothes)
    occasion_type = (
        entry.occasion_group.occasion_type if entry.occasion_group else None
    )
    if occasion_type is None and entry.outfit is not None and entry.outfit.groups:
        occasion_type = entry.outfit.groups[0].occasion_type

    detail = WearDetailOut(
        entry=WearOut.model_validate(entry),
        outfit_name=entry.outfit.name if entry.outfit is not None else None,
        occasion_type=occasion_type,
        removed_ids=[c.id for c in clothes if c.deleted_at is not None],
    )
    # Puan, giyildiği andaki parçaların tamamıyla hesaplanır (silinen
    # parça veritabanında yumuşak silindiği için hâlâ okunabilir).
    if len(clothes) >= 2:
        try:
            result = score_outfit(clothes, occasion_type)
        except Exception:  # puanlama ayrıntıyı engellemesin
            result = None
        if result is not None:
            detail.score = result.score
            detail.color_score = result.color_score
            detail.pattern_score = result.pattern_score
            detail.occasion_score = result.occasion_score
            detail.reasons = list(result.reasons)
    return detail


@router.get("/{entry_id}", response_model=WearOut)
def get_wear_entry(
    entry_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return get_owned_wear(entry_id, db, current_user)


@router.patch("/{entry_id}", response_model=WearOut)
def update_wear_entry(
    entry_id: int,
    req: WearUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Giyim kaydını puanla/amaçla/notla günceller (giydikten sonra puanlama)."""
    entry = get_owned_wear(entry_id, db, current_user)

    changes = req.model_dump(exclude_unset=True)
    if "occasion_group_id" in changes:
        group_id = changes.pop("occasion_group_id")
        if group_id is None:
            entry.occasion_group_id = None
        else:
            group = (
                db.query(OccasionGroup)
                .filter(
                    OccasionGroup.id == group_id,
                    OccasionGroup.user_id == current_user.id,
                )
                .first()
            )
            if not group:
                raise HTTPException(404, "Amaç grubu bulunamadı")
            entry.occasion_group_id = group.id
            entry.occasion = group.name

    for field, value in changes.items():
        setattr(entry, field, value)

    db.commit()
    db.refresh(entry)
    return get_owned_wear(entry.id, db, current_user)


@router.delete("/{entry_id}", status_code=204)
def delete_wear_entry(
    entry_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    entry = get_owned_wear(entry_id, db, current_user)
    photo = entry.photo_path
    db.delete(entry)
    db.commit()
    _remove_wear_photo(photo)


# ---------- Sonradan eklenen parçalar ----------

def _count_wear(item: Clothing, user: User) -> None:
    """Çamaşır takibi: giyilme sayacını artır, kurala göre kirli işaretle."""
    item.wear_count_since_wash += 1
    rule = rule_for(item.category, user.laundry_rules)
    if should_mark_dirty(item.wear_count_since_wash, rule):
        item.is_dirty = True


@router.post("/{entry_id}/items", response_model=WearOut)
def add_wear_items(
    entry_id: int,
    req: WearItemsAdd,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Giyilmiş kombine dolaptan parça ekler (ör. öneriye eklenen atkı).
    Eklenen parçalar "sonradan eklendi" olarak işaretlenir; zaten kombinde
    olan parça tekrar eklenmez."""
    entry = get_owned_wear(entry_id, db, current_user)
    ids = list(dict.fromkeys(req.clothing_ids))
    found = (
        db.query(Clothing)
        .filter(Clothing.id.in_(ids), Clothing.user_id == current_user.id,
                Clothing.deleted_at.is_(None))
        .all()
    )
    if len(found) != len(ids):
        raise HTTPException(404, "Bir veya daha fazla kıyafet bulunamadı")
    existing = {c.id for c in entry.clothes}
    by_id = {item.id: item for item in found}
    for clothing_id in ids:
        if clothing_id in existing:
            continue
        db.execute(wear_items.insert().values(
            wear_id=entry.id, clothing_id=clothing_id, is_extra=True,
        ))
        _count_wear(by_id[clothing_id], current_user)
    db.commit()
    db.expire_all()
    return get_owned_wear(entry.id, db, current_user)


@router.delete("/{entry_id}/items/{clothing_id}", response_model=WearOut)
def remove_wear_item(
    entry_id: int,
    clothing_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Giyim kaydından bir parçayı çıkarır (yanlış eklenen atkı, giyilmeyen
    ceket). Kayıtta en az bir parça kalmalıdır."""
    entry = get_owned_wear(entry_id, db, current_user)
    item = next((c for c in entry.clothes if c.id == clothing_id), None)
    if item is None:
        raise HTTPException(404, "Parça bu kombinde yok")
    if len(entry.clothes) <= 1:
        raise HTTPException(422, "Kombinde en az bir parça kalmalı")
    db.execute(wear_items.delete().where(
        wear_items.c.wear_id == entry.id,
        wear_items.c.clothing_id == clothing_id,
    ))
    if item.wear_count_since_wash > 0:
        item.wear_count_since_wash -= 1
    db.commit()
    db.expire_all()
    return get_owned_wear(entry.id, db, current_user)


# ---------- Kombin fotoğrafı ----------

def _remove_wear_photo(path: Optional[str]) -> None:
    if not path:
        return
    try:
        (WEAR_PHOTO_DIR / Path(path).name).unlink(missing_ok=True)
    except OSError:
        pass


def make_wear_photo(data: bytes) -> bytes:
    """Fotoğrafı döndürmeyi düzeltir, uzun kenarı 1600 px'e küçültüp JPEG yapar.
    Kırpılmaz: kombin boydan çekilmiş olabilir."""
    img = Image.open(BytesIO(data))
    img = ImageOps.exif_transpose(img)
    img = img.convert("RGB")
    img.thumbnail((WEAR_PHOTO_MAX_SIDE, WEAR_PHOTO_MAX_SIDE),
                  Image.Resampling.LANCZOS)
    out = BytesIO()
    img.save(out, format="JPEG", quality=85)
    return out.getvalue()


@router.post("/{entry_id}/photo", response_model=WearOut)
async def upload_wear_photo(
    entry_id: int,
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Giyilen kombinin parçalar bir aradayken çekilmiş fotoğrafını ekler
    (varsa eskisinin yerine geçer)."""
    entry = get_owned_wear(entry_id, db, current_user)
    data = await file.read()
    if len(data) > MAX_WEAR_PHOTO_BYTES:
        raise HTTPException(400, "Fotoğraf en fazla 15 MB olabilir")
    try:
        jpeg = make_wear_photo(data)
    except (UnidentifiedImageError, OSError, ValueError):
        raise HTTPException(400, "Geçerli bir fotoğraf seçilmedi")
    WEAR_PHOTO_DIR.mkdir(parents=True, exist_ok=True)
    filename = f"{current_user.id}_{uuid.uuid4().hex}.jpg"
    (WEAR_PHOTO_DIR / filename).write_bytes(jpeg)
    old = entry.photo_path
    entry.photo_path = f"uploads/wear/{filename}"
    db.commit()
    _remove_wear_photo(old)
    return get_owned_wear(entry.id, db, current_user)


@router.delete("/{entry_id}/photo", response_model=WearOut)
def delete_wear_photo(
    entry_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    entry = get_owned_wear(entry_id, db, current_user)
    old = entry.photo_path
    entry.photo_path = None
    db.commit()
    _remove_wear_photo(old)
    return get_owned_wear(entry.id, db, current_user)
