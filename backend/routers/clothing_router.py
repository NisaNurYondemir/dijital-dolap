import json
import logging
import re
import shutil
import time
import uuid
from datetime import datetime, timezone
from io import BytesIO
from pathlib import Path
from typing import Optional

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile
from PIL import Image, ImageOps, UnidentifiedImageError
from sqlalchemy.orm import Session

from analysis import color_name, suggest_season
from auth import get_current_user, get_db
from clip_category import image_features, predict_hierarchical
from image_processing import process_clothing_image
from models.clothing import Clothing
from models.outfit import Outfit, outfit_items, wear_items
from models.user import User
from pattern import predict_pattern_from_features
from schemas.clothing import ClothingCreate, ClothingOut, ClothingUpdate, WashRequest
from seasons import season_matches
from taxonomy import category_defaults, resolve_main_category
import contributions
logger = logging.getLogger(__name__)

# Çalıştırma klasöründen bağımsız: backend/uploads
UPLOAD_DIR = Path(__file__).resolve().parent.parent / "uploads"
UPLOAD_DIR.mkdir(exist_ok=True)
MAX_UPLOAD_BYTES = 10 * 1024 * 1024  # 10 MB
ALLOWED_FORMATS = {"JPEG", "PNG", "WEBP"}
TMP_DIR = UPLOAD_DIR / "tmp"
TMP_DIR.mkdir(exist_ok=True)
TMP_MAX_AGE_SECONDS = 60 * 60  # geçici görseller 1 saat saklanır
_TMP_NAME = re.compile(r"^(\d+)_[0-9a-f]{32}\.png$")

def _detect_format(data: bytes):
    """Dosyanın gerçek biçimini içeriğine bakarak bulur (başlığa güvenmez)."""
    try:
        with Image.open(BytesIO(data)) as img:
            return img.format
    except (UnidentifiedImageError, OSError):
        return None

def _upright(data: bytes) -> bytes:
    """Telefon fotoğrafının EXIF yön bilgisini piksellere uygular.

    Telefonlar dikey fotoğrafı çoğu zaman yatay piksel + "90° döndür" etiketi
    olarak kaydeder. Etiket uygulanmazsa fotoğraf yan yatmış işlenir: parçalar
    yatay kaydedilir ve kişi yan yattığı için ayrıştırma/tanıma bozulur.
    """
    try:
        with Image.open(BytesIO(data)) as img:
            if img.getexif().get(0x0112, 1) in (1, None):
                return data
            fixed = ImageOps.exif_transpose(img)
            out = BytesIO()
            fixed.convert("RGB").save(out, format="JPEG", quality=95)
            return out.getvalue()
    except (UnidentifiedImageError, OSError):
        return data


def _flatten_on_white(png_bytes: bytes) -> bytes:
    """Şeffaf arka planlı PNG'yi beyaz zemine oturtur (CLIP siyah zeminde yanılır)."""
    with Image.open(BytesIO(png_bytes)) as img:
        base = Image.new("RGBA", img.size, (255, 255, 255, 255))
        base.alpha_composite(img.convert("RGBA"))
        out = BytesIO()
        base.convert("RGB").save(out, format="JPEG", quality=90)
        return out.getvalue()


def _cleanup_tmp() -> None:
    """Bir saatten eski geçici görselleri (ve analiz notlarını) siler."""
    limit = time.time() - TMP_MAX_AGE_SECONDS
    for pattern in ("*.png", "*.json"):
        for f in TMP_DIR.glob(pattern):
            try:
                if f.stat().st_mtime < limit:
                    f.unlink(missing_ok=True)
            except OSError:
                pass


def _sidecar_path(filename: str) -> Path:
    return TMP_DIR / f"{filename}.json"


def _read_sidecar(filename: str) -> Optional[dict]:
    """Analiz sırasında yazılan palet/desen notlarını okur."""
    path = _sidecar_path(filename)
    if not path.is_file():
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def _check_tmp_owner(temp_image: str, user: User) -> None:
    match = _TMP_NAME.match(temp_image)
    if not match or int(match.group(1)) != user.id:
        raise HTTPException(400, "Geçersiz geçici görsel")


def read_owned_sidecar(temp_image: str, user: User) -> dict:
    """Kullanıcının geçici analiz notunu döner (mağazada dene için)."""
    _check_tmp_owner(temp_image, user)
    side = _read_sidecar(temp_image)
    if side is None or not (TMP_DIR / temp_image).is_file():
        raise HTTPException(410, "Geçici görselin süresi dolmuş, fotoğrafı yeniden çek")
    return side


def _claim_tmp_image(temp_image: str, user: User) -> str:
    """Kullanıcının geçici görselini kalıcı klasöre taşır, göreli yolunu döner."""
    match = _TMP_NAME.match(temp_image)
    if not match or int(match.group(1)) != user.id:
        raise HTTPException(400, "Geçersiz geçici görsel")
    src = TMP_DIR / temp_image
    if not src.is_file():
        raise HTTPException(410, "Geçici görselin süresi dolmuş, fotoğrafı yeniden yükleyin")
    filename = f"{user.id}_{uuid.uuid4().hex}.png"
    shutil.move(str(src), str(UPLOAD_DIR / filename))
    _sidecar_path(temp_image).unlink(missing_ok=True)
    return f"uploads/{filename}"

router = APIRouter(prefix="/clothes", tags=["clothes"])

# Veritabanında boş olamayan alanlar: PATCH ile null gönderilemez
REQUIRED_FIELDS = {"category", "season", "is_dirty", "needs_ironing", "is_ironed"}


def get_owned_clothing(item_id: int, db: Session, user: User) -> Clothing:
    item = db.query(Clothing).filter(
        Clothing.id == item_id,
        Clothing.user_id == user.id,
        Clothing.deleted_at.is_(None),
    ).first()
    if not item:
        raise HTTPException(404, "Kıyafet bulunamadı")
    return item


@router.get("/color-name")
def get_color_name(
    hue: float = Query(..., ge=0, le=360),
    saturation: float = Query(..., ge=0, le=100),
    lightness: float = Query(..., ge=0, le=100),
    current_user: User = Depends(get_current_user),
):
    """Damlalıkla seçilen rengin Türkçe adı (analizle aynı kurallar)."""
    return {"color_name": color_name(hue, saturation, lightness)}


@router.post("/analyze")
def analyze_clothing_image(
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
):
    """Fotoğrafı kayıt açmadan analiz eder. Kullanıcı sonucu onaylayınca
    POST /clothes/ ile (temp_image alanıyla) kaydedilir."""
    _cleanup_tmp()

    image_bytes = file.file.read(MAX_UPLOAD_BYTES + 1)
    if len(image_bytes) > MAX_UPLOAD_BYTES:
        raise HTTPException(413, "Dosya çok büyük (en fazla 10 MB)")
    if _detect_format(image_bytes) not in ALLOWED_FORMATS:
        raise HTTPException(415, "Desteklenmeyen dosya formatı. JPEG, PNG veya WEBP gönderin.")
    image_bytes = _upright(image_bytes)

    try:
        result = process_clothing_image(image_bytes)
        flat = _flatten_on_white(result.image_bytes)
        # Görsel yalnızca bir kez kodlanır; kategori ve desen aynı vektörü kullanır.
        features = image_features(flat)
        hier = predict_hierarchical(features, k=3)
        pattern = predict_pattern_from_features(features, flat)
    except Exception:
        logger.exception("Analiz hatası")
        raise HTTPException(422, "Görsel işlenemedi, geçerli bir görsel gönderin")

    return _store_analysis(
        current_user, result.image_bytes, result.color, result.palette, hier, pattern
    )


def _store_analysis(user: User, png_bytes: bytes, color, palette_entries, hier: dict,
                    pattern, extra: Optional[dict] = None) -> dict:
    """Analiz sonucunu geçici klasöre yazar ve yanıt sözlüğünü döner."""
    filename = f"{user.id}_{uuid.uuid4().hex}.png"
    (TMP_DIR / filename).write_bytes(png_bytes)

    hue = color.hue if color else None
    saturation = color.saturation if color else None
    lightness = color.lightness if color else None
    category = hier["category"]
    palette = [p.as_dict() for p in palette_entries]

    response = {
        "temp_image": filename,
        "preview_path": f"uploads/tmp/{filename}",
        "main_category": hier["main_category"],
        "main_candidates": [
            {"main_category": m, "probability": round(p, 3)}
            for m, p in hier["main_candidates"]
        ],
        "category": category,
        "category_confidence": round(hier["category_confidence"], 3),
        # Seçilen ana kategorinin içinden en olası alt türler
        "category_candidates": [
            {"category": c, "probability": round(p, 3)}
            for c, p in hier["category_candidates"]
        ],
        "season": suggest_season(category),
        # Otomatik bayraklar (sandalet yağmura dayanıksız, gömlek ütü ister...)
        **category_defaults(category),
        "hue": hue,
        "saturation": saturation,
        "lightness": lightness,
        "color_name": color_name(hue, saturation, lightness),
        "palette": palette,
        "pattern": pattern.pattern,
        "pattern_scale": pattern.scale,
        "pattern_confidence": pattern.confidence,
        "pattern_source": pattern.source,
        "pattern_candidates": [
            {"pattern": p, "probability": round(prob, 3)}
            for p, prob in pattern.candidates
        ],
        **(extra or {}),
    }
    # Kullanıcı onayladığında palet/desen bilgisi kaybolmasın diye yanına not düşülür.
    _sidecar_path(filename).write_text(
        json.dumps(response, ensure_ascii=False), encoding="utf-8"
    )
    return response


@router.post("/analyze-outfit")
def analyze_outfit_photo(
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
):
    """Boydan/kombin fotoğrafındaki parçaları ayrı ayrı analiz eder.

    Her parça /clothes/analyze yanıtıyla aynı biçimde döner (kendi geçici
    görseliyle); kullanıcı istediklerini POST /clothes/ ile kaydeder,
    istemediklerini DELETE /clothes/analyze/{temp_image} ile atar.
    """
    from outfit_segmentation import (
        SegmentationUnavailable, restricted_prediction, split_outfit_photo,
    )
    from clip_category import CATEGORIES, subtype_probabilities
    from image_processing import extract_dominant_color, extract_palette

    _cleanup_tmp()
    image_bytes = file.file.read(MAX_UPLOAD_BYTES + 1)
    if len(image_bytes) > MAX_UPLOAD_BYTES:
        raise HTTPException(413, "Dosya çok büyük (en fazla 10 MB)")
    if _detect_format(image_bytes) not in ALLOWED_FORMATS:
        raise HTTPException(415, "Desteklenmeyen dosya formatı. JPEG, PNG veya WEBP gönderin.")
    image_bytes = _upright(image_bytes)

    try:
        parts = split_outfit_photo(image_bytes, merge_headscarf=bool(current_user.hijab))
    except SegmentationUnavailable as exc:
        logger.warning("Kombin ayrıştırma kullanılamıyor: %s", exc)
        raise HTTPException(503, "Kombin fotoğrafı ayrıştırma şu an kullanılamıyor")
    except Exception:
        logger.exception("Kombin ayrıştırma hatası")
        raise HTTPException(422, "Görsel işlenemedi, geçerli bir görsel gönderin")

    items = []
    for part in parts:
        try:
            palette = extract_palette(part.png_bytes)
            if palette:
                first = palette[0]
                color = first
            else:
                try:
                    color = extract_dominant_color(part.png_bytes)
                except Exception:
                    color = None
            flat = _flatten_on_white(part.png_bytes)
            features = image_features(flat)
            hier = restricted_prediction(
                CATEGORIES, subtype_probabilities(features), part.kind, k=3
            )
            pattern = predict_pattern_from_features(features, flat)
        except Exception:
            logger.exception("Parça analiz edilemedi: %s", part.kind)
            continue
        items.append(_store_analysis(
            current_user, part.png_bytes, color, palette, hier, pattern,
            extra={"part": part.kind, "part_label": part.label,
                   "area_ratio": part.area_ratio},
        ))
    if not items:
        raise HTTPException(422, "Fotoğrafta ayrı kıyafet bulunamadı; tek parça olarak eklemeyi dene")
    return {"items": items}


@router.delete("/analyze/{temp_image}", status_code=204)
def discard_analysis(
    temp_image: str,
    current_user: User = Depends(get_current_user),
):
    """Kaydedilmeyecek analizi (ör. mağazada denenip alınmayan parça) siler.

    Geçici görsel ve analiz notu hemen silinir; hiçbir kayıt açılmaz.
    """
    _check_tmp_owner(temp_image, current_user)
    (TMP_DIR / temp_image).unlink(missing_ok=True)
    _sidecar_path(temp_image).unlink(missing_ok=True)


@router.post("/", response_model=ClothingOut, status_code=201)
def create_clothing(
    req: ClothingCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    data = req.model_dump(exclude={"temp_image"})
    side: dict = {}
    if req.temp_image:
        # Flutter eski sürümü palet/desen göndermezse analiz notundan tamamla.
        side = _read_sidecar(req.temp_image) or {}
        for key in ("palette", "pattern", "pattern_scale",
                    "pattern_source", "pattern_confidence"):
            if data.get(key) is None and side.get(key) is not None:
                data[key] = side[key]
    data["main_category"] = resolve_main_category(data["category"], data.get("main_category"))
    image_path = _claim_tmp_image(req.temp_image, current_user) if req.temp_image else None

    item = Clothing(user_id=current_user.id, image_path=image_path, **data)
    try:
        db.add(item)
        db.commit()
    except Exception:
        db.rollback()
        _delete_image_file(image_path)  # kayıt başarısızsa taşınan dosyayı geri temizle
        raise
    db.refresh(item)
    # Yalnızca açıkça izin veren kullanıcının örneği saklanır.
    if current_user.data_sharing and image_path:
        try:
            contributions.save_contribution(
                current_user.id, item.id, UPLOAD_DIR / Path(image_path).name,
                category=item.category, main_category=item.main_category,
                clip_category=side.get("category"),
                clip_confidence=side.get("category_confidence"),
            )
        except OSError:
            logger.exception("Katkı örneği kaydedilemedi")
    return item


@router.post("/{item_id}/predict-category")
def predict_clothing_category(
    item_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    item = db.query(Clothing).filter(
        Clothing.id == item_id,
        Clothing.user_id == current_user.id,
        Clothing.deleted_at.is_(None),
    ).first()
    if not item:
        raise HTTPException(404, "Kıyafet bulunamadı")
    if not item.image_path:
        raise HTTPException(400, "Önce görsel yükleyin")

    with open(item.image_path, "rb") as f:
        image_bytes = f.read()

    hier = predict_hierarchical(image_features(image_bytes), k=3)

    item.category = hier["category"]
    item.main_category = hier["main_category"]
    item.category_source = "clip"
    item.category_confidence = round(hier["category_confidence"], 3)
    db.commit()
    db.refresh(item)
    return {
        "id": item.id,
        "category": item.category,
        "main_category": item.main_category,
        "category_confidence": item.category_confidence,
    }


@router.get("/")
def list_clothes(
    category: Optional[str] = Query(None),
    main_category: Optional[str] = Query(None),
    season: Optional[str] = Query(None),
    is_dirty: Optional[bool] = Query(None),
    needs_ironing: Optional[bool] = Query(None),
    is_ironed: Optional[bool] = Query(None),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    q = db.query(Clothing).filter(Clothing.user_id == current_user.id, Clothing.deleted_at.is_(None))

    if category is not None:
        q = q.filter(Clothing.category == category)
    if main_category is not None:
        q = q.filter(Clothing.main_category == main_category)
    if is_dirty is not None:
        q = q.filter(Clothing.is_dirty == is_dirty)
    if needs_ironing is not None:
        q = q.filter(Clothing.needs_ironing == needs_ironing)
    if is_ironed is not None:
        q = q.filter(Clothing.is_ironed == is_ironed)

    # Sabit sıra: düzenlenen ya da giyilen parça listede yer değiştirmez.
    items = q.order_by(Clothing.id).all()
    if season is not None:
        # Birden fazla mevsimli parçalar da eşleşsin ("kis,sonbahar" kışta da çıkar)
        items = [i for i in items if season_matches(i.season, season)]
    return items

@router.get("/{item_id}", response_model=ClothingOut)
def get_clothing(
    item_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return get_owned_clothing(item_id, db, current_user)


@router.patch("/{item_id}", response_model=ClothingOut)
def update_clothing(
    item_id: int,
    req: ClothingUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    item = get_owned_clothing(item_id, db, current_user)

    changes = req.model_dump(exclude_unset=True)
    for field, value in changes.items():
        if value is None and field in REQUIRED_FIELDS:
            raise HTTPException(422, f"'{field}' alanı boş bırakılamaz")
        setattr(item, field, value)

    # Renk elle (damlalıkla) değiştirildiyse paletin baskın rengi de güncellenir.
    if {"hue", "saturation", "lightness"} & changes.keys() and "palette" not in changes \
            and item.palette and item.hue is not None:
        first = dict(item.palette[0])
        first.update(hue=item.hue, saturation=item.saturation,
                     lightness=item.lightness, name=item.color_name)
        item.palette = [first, *item.palette[1:]]

    if "category" in changes or "main_category" in changes:
        item.main_category = resolve_main_category(
            item.category, changes.get("main_category", item.main_category)
        )

    if ("category" in changes or "main_category" in changes) and current_user.data_sharing:
        contributions.update_label(
            current_user.id, item.id, item.category, item.main_category
        )

    # Manuel temiz işaretleme = yıkandı sayılır: giyilme sayacı sıfırlanır
    if changes.get("is_dirty") is False:
        item.wear_count_since_wash = 0

    db.commit()
    db.refresh(item)
    return item


@router.post("/wash", response_model=list[ClothingOut])
def wash_clothes(
    req: WashRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Çamaşır günü: seçili (veya tüm kirli) parçaları yıkandı işaretler.

    Yıkanan parçada is_dirty=False olur ve giyilme sayacı sıfırlanır;
    ütü bayraklarına dokunulmaz.
    """
    query = db.query(Clothing).filter(
        Clothing.user_id == current_user.id,
        Clothing.deleted_at.is_(None),
        Clothing.is_dirty.is_(True),
    )
    if not req.all_dirty:
        if not req.clothing_ids:
            raise HTTPException(422, "Parça seçilmedi")
        items = query.filter(Clothing.id.in_(req.clothing_ids)).all()
        found_ids = {i.id for i in items}
        missing = [i for i in req.clothing_ids if i not in found_ids]
        if missing:
            raise HTTPException(404, f"Kıyafet bulunamadı: {missing}")
    else:
        items = query.all()

    for item in items:
        item.is_dirty = False
        item.wear_count_since_wash = 0
    db.commit()
    for item in items:
        db.refresh(item)
    return items


@router.delete("/{item_id}", status_code=204)
def delete_clothing(    item_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Kıyafeti siler; yer aldığı kombinler de silinir.

    Parça daha önce giyildiyse (giyim geçmişinde varsa) kayıt silinmez,
    arşivlenir: dolapta, önerilerde ve kombinlerde görünmez ama geçmiş
    kayıtlarında görseliyle birlikte görünmeye devam eder. Geçmiş kayıtları
    kombine değil parçalara bağlı olduğu için kombin silinse de geçmiş kalır.
    """
    item = get_owned_clothing(item_id, db, current_user)
    image_path = item.image_path

    outfits = (
        db.query(Outfit)
        .join(outfit_items, outfit_items.c.outfit_id == Outfit.id)
        .filter(
            Outfit.user_id == current_user.id,
            outfit_items.c.clothing_id == item.id,
        )
        .all()
    )
    for outfit in outfits:
        db.delete(outfit)

    worn = db.query(wear_items).filter(wear_items.c.clothing_id == item.id).first()
    if worn is not None:
        item.deleted_at = datetime.now(timezone.utc)
        db.commit()
    else:
        db.delete(item)
        db.commit()
        _delete_image_file(image_path)
    contributions.delete_contribution(current_user.id, item_id)


def _delete_image_file(image_path: Optional[str]) -> None:
    """Diskteki görseli siler (yoksa sessizce geçer)."""
    if image_path:
        (UPLOAD_DIR / Path(image_path).name).unlink(missing_ok=True)


@router.post("/{item_id}/image", response_model=ClothingOut)
def upload_clothing_image(
    item_id: int,
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    item = get_owned_clothing(item_id, db, current_user)

    image_bytes = file.file.read(MAX_UPLOAD_BYTES + 1)
    if len(image_bytes) > MAX_UPLOAD_BYTES:
        raise HTTPException(413, "Dosya çok büyük (en fazla 10 MB)")
    
    if _detect_format(image_bytes) not in ALLOWED_FORMATS:
        raise HTTPException(415, "Desteklenmeyen dosya formatı. JPEG, PNG veya WEBP gönderin.")
    image_bytes = _upright(image_bytes)

    try:
        result = process_clothing_image(image_bytes)
        flat = _flatten_on_white(result.image_bytes)
        features = image_features(flat)
        pattern = predict_pattern_from_features(features, flat)
    except Exception:
        logger.exception("Görüntü işleme hatası")
        raise HTTPException(422, "Görsel işlenemedi, geçerli bir görsel gönderin")

    filename = f"{current_user.id}_{uuid.uuid4().hex}.png"
    (UPLOAD_DIR / filename).write_bytes(result.image_bytes)

    # Önceki görseli diskten temizle, yenisini bağla
    _delete_image_file(item.image_path)
    item.image_path = f"uploads/{filename}"
    if result.color:
        item.hue = result.color.hue
        item.saturation = result.color.saturation
        item.lightness = result.color.lightness
        item.color_name = color_name(
            result.color.hue, result.color.saturation, result.color.lightness
        )
    item.palette = [p.as_dict() for p in result.palette] or None
    item.pattern = pattern.pattern
    item.pattern_scale = pattern.scale
    item.pattern_source = pattern.source
    item.pattern_confidence = pattern.confidence

    db.commit()
    db.refresh(item)
    return item
