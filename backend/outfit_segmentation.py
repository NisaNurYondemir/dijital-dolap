"""Boydan / kombin fotoğrafından parçaları ayrı ayrı çıkarma.

Kullanıcı tüm kombini giydiği bir fotoğraf yüklediğinde (ör. kazak +
pantolon + atkı + bot) her parça ayrı bir kıyafet olarak kaydedilebilsin
diye fotoğraf "kıyafet ayrıştırma" (human parsing) modeliyle bölgelere
ayrılır. Her bölge maskelenip kırpılır; renk/desen/kategori analizi tek
parça fotoğrafındaki akışla aynı şekilde yapılır.

Model: SegFormer-B2, ATR kıyafet ayrıştırma veri setiyle ince ayarlanmış
("mattmdjaga/segformer_b2_clothes", Hugging Face). 18 sınıf: şapka, üst
giyim, etek, pantolon, elbise, kemer, sol/sağ ayakkabı, çanta, atkı ve
vücut bölgeleri. Model ilk kullanımda indirilir (~110 MB) ve önbellekte
tutulur. SEGMENT_MODEL ortam değişkeniyle başka bir model verilebilir.

Bilinen sınır: model üst üste giyilen üst parçaları (mont + kazak) tek
"üst giyim" bölgesi olarak görür; bu durumda tek parça çıkar ve kullanıcı
türü seçer. CLIP tahmini, bölgenin türüne uyan ana kategorilerle
sınırlandırılır (pantolon bölgesi için yalnızca alt giyim türleri gibi).

Veri seti (ATR) araştırma amaçlıdır; uygulama ticarileşirse model
değiştirilmelidir (bkz. README).
"""
import os
from dataclasses import dataclass
from io import BytesIO
from typing import Optional, Sequence

import numpy as np
from PIL import Image, ImageOps
from scipy import ndimage

from taxonomy import hierarchical_prediction, main_of

SEGMENT_MODEL = os.getenv("SEGMENT_MODEL", "mattmdjaga/segformer_b2_clothes")

# Bölge türü -> (Türkçe ad, izin verilen ana kategoriler, izin verilen alt türler)
# Alt tür kümesi None ise ana kategorilerin tümü serbesttir.
PART_RULES: dict[str, tuple[str, set[str], Optional[set[str]]]] = {
    "ust": ("Üst giyim", {"ust", "dis"}, None),
    "alt": ("Alt giyim", {"alt"}, None),
    "etek": ("Etek", {"alt"}, {"etek"}),
    "elbise": ("Elbise / tek parça", {"tek"}, None),
    "ayakkabi": ("Ayakkabı", {"ayakkabi"}, None),
    "sapka": ("Şapka", {"aksesuar"}, {"sapka", "bere"}),
    "canta": ("Çanta", {"aksesuar"}, {"canta"}),
    "sal": ("Atkı / şal", {"aksesuar"}, {"atki", "sal"}),
    "kemer": ("Kemer", {"aksesuar"}, {"kemer"}),
}

# Model etiket numarası -> bölge türü (ATR / segformer_b2_clothes).
# 0 arka plan, 2 saç, 3 gözlük, 11 yüz, 12-15 bacak/kol: kullanılmaz.
SEG_LABELS: dict[int, str] = {
    1: "sapka",
    4: "ust",
    5: "etek",
    6: "alt",
    7: "elbise",
    8: "kemer",
    9: "ayakkabi",    # sol ayakkabı
    10: "ayakkabi",   # sağ ayakkabı
    16: "canta",
    17: "sal",
}

# Gösterim sırası (baştan ayağa)
PART_ORDER = ["sapka", "sal", "ust", "elbise", "kemer", "alt", "etek", "canta", "ayakkabi"]

# Bölge, kişinin kapladığı alanın bu oranından küçükse gürültü sayılır.
MIN_PART_RATIO = {"kemer": 0.004, "sapka": 0.006, "sal": 0.008}
DEFAULT_MIN_RATIO = 0.015
CROP_PADDING = 0.06

# Modelde başörtüsü sınıfı yok; başa sarılan şalın üst kısmını "şapka",
# kalanını "atkı" sayabiliyor. Şapka bölgesinin hemen çevresindeki kişi
# piksellerinin en az bu oranı atkıysa iki bölge tek şal sayılır. Gerçek şapka
# ile atkının arasında çoğunlukla yüz ya da saç kalır. Yine de atkısı şapkasına
# değen kişilerde şapka kaybolabildiğinden kural yalnızca tesettür tercihi açık
# kullanıcıda çalışır (ölçüm: ML_DENEYLERI.md).
HEADSCARF_CONTACT_RATIO = 0.05
HEADSCARF_REACH = 0.01      # bakılan çevrenin genişliği (uzun kenara oranı)


@dataclass
class Part:
    kind: str                 # PART_RULES anahtarı
    label: str                # Türkçe ad
    area_ratio: float         # kişi alanına oranı
    bbox: tuple[int, int, int, int]   # (sol, üst, sağ, alt)
    png_bytes: bytes          # arka planı şeffaf, kırpılmış görsel


def _is_headscarf(hat: np.ndarray, scarf: np.ndarray, person: np.ndarray) -> bool:
    """Şapka bölgesi, başa sarılmış şalın bir parçası mı?"""
    reach = max(3, int(HEADSCARF_REACH * max(hat.shape)))
    around = ndimage.binary_dilation(hat, iterations=reach) & ~hat & person
    total = int(around.sum())
    return total > 0 and int((around & scarf).sum()) / total >= HEADSCARF_CONTACT_RATIO


def parts_from_label_map(
    label_map: np.ndarray,
    rgb: np.ndarray,
    min_ratio: Optional[dict[str, float]] = None,
    merge_headscarf: bool = False,
) -> list[Part]:
    """Etiket haritasından (H x W) kıyafet bölgelerini çıkarır.

    rgb: aynı boyutta (H x W x 3) uint8 görsel. Ayakkabılar (sol+sağ) tek
    parça olarak birleştirilir. merge_headscarf açıksa başa sarılan şalın
    "şapka" sanılan kısmı şala katılır. Çok küçük bölgeler atılır.
    """
    if label_map.shape != rgb.shape[:2]:
        raise ValueError("Etiket haritası ve görsel boyutu farklı")
    thresholds = {**MIN_PART_RATIO, **(min_ratio or {})}
    person = label_map > 0
    person_area = max(int(person.sum()), 1)

    masks: dict[str, np.ndarray] = {}
    for label_id, kind in SEG_LABELS.items():
        hit = label_map == label_id
        if not hit.any():
            continue
        masks[kind] = masks[kind] | hit if kind in masks else hit

    def big_enough(kind: str) -> bool:
        return kind in masks and (
            float(masks[kind].sum()) / person_area >= thresholds.get(kind, DEFAULT_MIN_RATIO)
        )

    if (
        merge_headscarf and big_enough("sapka") and big_enough("sal")
        and _is_headscarf(masks["sapka"], masks["sal"], person)
    ):
        masks["sal"] = masks["sal"] | masks.pop("sapka")

    h, w = label_map.shape
    parts: list[Part] = []
    for kind in PART_ORDER:
        if not big_enough(kind):
            continue
        mask = masks[kind]
        ratio = float(mask.sum()) / person_area
        ys, xs = np.nonzero(mask)
        top, bottom = int(ys.min()), int(ys.max()) + 1
        left, right = int(xs.min()), int(xs.max()) + 1
        pad_y = int((bottom - top) * CROP_PADDING)
        pad_x = int((right - left) * CROP_PADDING)
        top, bottom = max(0, top - pad_y), min(h, bottom + pad_y)
        left, right = max(0, left - pad_x), min(w, right + pad_x)

        rgba = np.zeros((bottom - top, right - left, 4), dtype=np.uint8)
        rgba[..., :3] = rgb[top:bottom, left:right]
        rgba[..., 3] = np.where(mask[top:bottom, left:right], 255, 0).astype(np.uint8)
        out = BytesIO()
        Image.fromarray(rgba, "RGBA").save(out, format="PNG")
        parts.append(Part(
            kind=kind,
            label=PART_RULES[kind][0],
            area_ratio=round(ratio, 4),
            bbox=(left, top, right, bottom),
            png_bytes=out.getvalue(),
        ))
    return parts


def restricted_prediction(
    subtypes: Sequence[str],
    probs: Sequence[float],
    kind: str,
    k: int = 3,
) -> dict:
    """CLIP olasılıklarını bölge türüne uyan alt türlerle sınırlar.

    Pantolon bölgesi "trençkot" çıkmasın diye izin verilmeyen alt türlerin
    olasılığı sıfırlanır, kalanlar yeniden normalize edilir.
    """
    _, mains, keys = PART_RULES[kind]
    masked = [
        float(p) if main_of(s) in mains and (keys is None or s in keys) else 0.0
        for s, p in zip(subtypes, probs)
    ]
    total = sum(masked)
    if total <= 0:
        # Model hiç olasılık vermediyse izinli ilk alt türe eşit dağıt.
        allowed = [i for i, s in enumerate(subtypes)
                   if main_of(s) in mains and (keys is None or s in keys)]
        masked = [1.0 / len(allowed) if i in allowed else 0.0 for i in range(len(subtypes))]
        total = 1.0
    masked = [p / total for p in masked]
    result = hierarchical_prediction(list(subtypes), masked, k=k)
    result["main_candidates"] = [(m, p) for m, p in result["main_candidates"] if p > 0]
    result["category_candidates"] = [
        (c, p) for c, p in result["category_candidates"] if p > 0
    ] or result["category_candidates"][:1]
    return result


# ── Model (tembel yükleme) ──────────────────────────────────────────────

_model = None
_processor = None


class SegmentationUnavailable(RuntimeError):
    """Model ya da 'transformers' paketi kurulu değil."""


def _load():
    global _model, _processor
    if _model is None:
        try:
            from transformers import AutoModelForSemanticSegmentation, SegformerImageProcessor
        except ImportError as exc:  # pragma: no cover - ortam bağımlı
            raise SegmentationUnavailable(
                "Kombin fotoğrafı ayrıştırma için 'transformers' paketi gerekli"
            ) from exc
        try:
            _processor = SegformerImageProcessor.from_pretrained(SEGMENT_MODEL)
            _model = AutoModelForSemanticSegmentation.from_pretrained(SEGMENT_MODEL)
            _model.eval()
        except Exception as exc:  # pragma: no cover - ağ/indirme hatası
            raise SegmentationUnavailable(
                f"Ayrıştırma modeli yüklenemedi: {exc}"
            ) from exc
    return _model, _processor


def segment(image: Image.Image) -> np.ndarray:  # pragma: no cover - model gerekir
    """Görseldeki her piksel için kıyafet etiketi (H x W) döner."""
    import torch

    model, processor = _load()
    inputs = processor(images=image, return_tensors="pt")
    with torch.no_grad():
        logits = model(**inputs).logits
    upsampled = torch.nn.functional.interpolate(
        logits, size=image.size[::-1], mode="bilinear", align_corners=False
    )
    return upsampled.argmax(dim=1)[0].cpu().numpy()


# Tek parça fotoğrafında arka plan maskesini denetlemek için kullanılan
# bölgeler. Çanta, ayakkabı ve küçük aksesuarlar bilerek dışarıda: model bu
# ürünleri kişi üstünde değilken güvenilir ayırmaz.
GARMENT_KINDS = {"ust", "alt", "etek", "elbise"}


def garment_mask(image: Image.Image) -> np.ndarray:
    """Kıyafet pikselleri (H x W, bool), görselin kendi boyutunda."""
    small = image.copy()
    small.thumbnail((1024, 1024))
    labels = [i for i, kind in SEG_LABELS.items() if kind in GARMENT_KINDS]
    mask = np.isin(segment(small), labels)
    if small.size == image.size:
        return mask
    resized = Image.fromarray(mask).resize(image.size, Image.Resampling.NEAREST)
    return np.asarray(resized, dtype=bool)


def split_outfit_photo(
    image_bytes: bytes, merge_headscarf: bool = False,
) -> list[Part]:  # pragma: no cover
    """Fotoğrafı açar, ayrıştırır, parçaları döner."""
    with Image.open(BytesIO(image_bytes)) as img:
        # EXIF yönü: dikey telefon fotoğrafı yan yatmış işlenmesin.
        img = ImageOps.exif_transpose(img).convert("RGB")
        img.thumbnail((1024, 1024))
        label_map = segment(img)
        return parts_from_label_map(
            label_map, np.asarray(img, dtype=np.uint8), merge_headscarf=merge_headscarf,
        )
