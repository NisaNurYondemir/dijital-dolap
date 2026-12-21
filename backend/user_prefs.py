"""Kullanıcının kombin tercihleri (kayıttaki tanıtım akışı ve Ayarlar).

Veritabanından bağımsızdır; router kullanıcı satırından `OutfitPrefs`
üretir ve öneri motoruna verir. Tercihler iki türdür:

**Kesin kurallar** (kaydedildiği an uygulanır):
- Tesettür (`hijab`): her kombine bir şal eklenir (dolapta temiz şal
  varsa); bere önerilmez.
- Etkinliğe göre istenmeyen parçalar (`exclusions`): ör. okulda tayt,
  eşofman, şort. Anahtarlar "all" (hiçbir kombinde) ve etkinlik tipleridir.
  Kullanıcı hiç ayar yapmadıysa DEFAULT_EXCLUSIONS geçerlidir; böylece eski
  davranış (okulda eşofman/tayt yok) korunur.
- Sevmediği renk tonları ve desenler (`avoid_colors`, `avoid_patterns`).

**Yumuşak tercihler** (öğrenilenle harmanlanan başlangıç fikri):
- Tarz (`styles`), renk paleti (`palette`), ayakkabı tercihi (`shoes`):
  giyim geçmişi yokken önerileri tek başına yönlendirir; geçmiş oluşunca
  öğrenilen tarz önceliklidir, beyan edilen yarım ağırlıkla eksikleri
  tamamlar (merge_style_weights).
- Üşüme/sıcaklama (`thermal`): giyim sonrası "üşüdüm/sıcakladım"
  geri bildirimlerine birkaç sahte gözlem olarak katılır (blend_thermal).
- Kombin tekrar aralığı (`repeat_days`): parçanın yeniden önerilme
  aralığını belirler; giyim geçmişi bu aralıkla puanlanır.
- Haftalık program (`schedule`): planlayıcı boş günleri bununla doldurur.

Tercih değiştirmek öğrenilen davranışı (giyim geçmişi, puanlar) silmez.

Tanıtım akışına yeni soru eklemek için: alanı buraya, şemaya
(schemas/settings.py) ve uygulamadaki tanıtım adımlarına eklemek yeterli;
hepsi `users.preferences` JSON'unda durur, yeni sütun gerekmez.
"""
from dataclasses import dataclass, field
from typing import Iterable, Optional

from category_utils import normalize_category
from occasion_types import OCCASION_TYPE_LABELS, OCCASION_TYPES
from pattern_rules import PATTERN_TYPES
from style_profile import BUCKET_LABELS, StyleWeights, hue_bucket
from taxonomy import subtype_key

ALL_OCCASIONS = "all"
EXCLUSION_KEYS: tuple[str, ...] = (ALL_OCCASIONS, *OCCASION_TYPES)
EXCLUSION_LABELS: dict[str, str] = {
    ALL_OCCASIONS: "Hiçbir kombinde",
    "school": "Okul / Ders",
    "work": "İş / Ofis",
    "casual": "Günlük",
    "romantic": "Romantik",
    "formal": "Resmi / Özel gün",
    "sport": "Spor",
}

# Kullanıcı hiç seçim yapmadıysa geçerli olan istenmeyen parçalar
# (eskiden occasion_rules'ta sabit engeldi; artık kullanıcı değiştirebilir).
DEFAULT_EXCLUSIONS: dict[str, frozenset[str]] = {
    "school": frozenset({"esofman", "esofmanust", "tayt"}),
}

# Tesettür seçilince tanıtım akışında "Hiçbir kombinde" için önceden
# işaretlenen parçalar (kullanıcı kaldırabilir).
HIJAB_SUGGESTED_EXCLUSIONS: tuple[str, ...] = ("sort", "atlet")

HIJAB_SCARF = "sal"
NO_SCARF_REASON = "Dolabında temiz şal yok; kombine şal eklemeyi unutma"

# Tarz seçenekleri -> öne çıkan alt türler.
STYLE_OPTIONS: dict[str, tuple[str, tuple[str, ...]]] = {
    "klasik": ("Klasik / şık", (
        "gomlek", "bluz", "blazer", "pantolon", "etek", "kaban", "trenckot",
        "loafer", "ayakkabi", "elbise",
    )),
    "gunluk": ("Günlük / rahat", (
        "tshirt", "uzunkollu", "jean", "sneaker", "kazak", "hirka", "sweatshirt",
    )),
    "spor": ("Sportif", (
        "sneaker", "esofman", "esofmanust", "hoodie", "sweatshirt", "tshirt", "tayt",
    )),
    "feminen": ("Elbise / etek ağırlıklı", (
        "elbise", "etek", "bluz", "topuklu", "loafer", "hirka",
    )),
    "minimal": ("Sade / minimal", (
        "tshirt", "gomlek", "pantolon", "jean", "sneaker", "kazak",
    )),
}

# Renk paleti (sıcak/soğuk/nötr) -> style_profile renk kovaları.
PALETTE_OPTIONS: dict[str, tuple[str, frozenset[str]]] = {
    "sicak": ("Sıcak tonlar (kırmızı, turuncu, sarı)", frozenset({"sicak", "sari"})),
    "soguk": ("Soğuk tonlar (mavi, yeşil, mor)", frozenset({"mavi", "yesil", "mor"})),
    "notr": ("Nötr renkler (siyah, beyaz, gri, bej)", frozenset({"notr"})),
}

# Sevmediği renk tonları: nötr hariç kovalar (nötrü elemek dolabı boşaltır).
AVOID_COLOR_OPTIONS: dict[str, str] = {
    k: v for k, v in BUCKET_LABELS.items() if k != "notr"
}
PATTERN_LABELS: dict[str, str] = {
    "cizgili": "Çizgili", "ekose": "Ekose", "puantiyeli": "Puantiyeli",
    "cicekli": "Çiçekli", "geometrik": "Geometrik", "hayvan": "Hayvan desenli",
    "baskili": "Baskılı",
}
AVOID_PATTERN_OPTIONS = {k: v for k, v in PATTERN_LABELS.items() if k in PATTERN_TYPES}

SHOE_OPTIONS: dict[str, tuple[str, tuple[str, ...]]] = {
    "topuklu": ("Topuklu ayakkabıları severim", ("topuklu", "cizme", "bot")),
    "rahat": ("Rahat ayakkabıları tercih ederim", ("sneaker", "loafer", "bot", "sandalet")),
    "farketmez": ("Fark etmez", ()),
}

# Üşüme/sıcaklama beyanı -> comfort ölçeğinde (-2..+2) başlangıç değeri.
THERMAL_OPTIONS: dict[str, tuple[str, float]] = {
    "usur": ("Çabuk üşürüm", -1.0),
    "normal": ("Normal", 0.0),
    "sicaklar": ("Çabuk sıcaklarım", 1.0),
}
# Beyan, bu kadar giyim geri bildirimi ağırlığında sayılır.
THERMAL_PRIOR_WEIGHT = 3

REPEAT_DAY_OPTIONS: tuple[int, ...] = (3, 7, 14, 30)
REPEAT_DAYS_MIN, REPEAT_DAYS_MAX = 1, 60

# Haftalık programda seçilebilen etkinlik tipleri (0 = Pazartesi).
SCHEDULE_TYPES: tuple[str, ...] = tuple(t for t in OCCASION_TYPES if t != "casual")
SCHEDULE_MAX_PER_DAY = 3

# Öğrenilen tarz varken beyan edilen tarzın ağırlığı.
DECLARED_WEIGHT_WITH_HISTORY = 0.5


# ---- Temizleme ---------------------------------------------------------------

def _clean_subtypes(values: Iterable) -> set[str]:
    out: set[str] = set()
    for value in values or ():
        if not isinstance(value, str):
            continue
        key = subtype_key(value)
        if key is not None:
            out.add(normalize_category(key))
    return out


def _clean_keys(values, allowed) -> list[str]:
    if not isinstance(values, (list, tuple)):
        return []
    return [v for v in dict.fromkeys(values) if isinstance(v, str) and v in allowed]


def _clean_choice(value, allowed) -> Optional[str]:
    return value if isinstance(value, str) and value in allowed else None


def normalize_exclusions(raw) -> Optional[dict[str, list[str]]]:
    """Gelen/kayıtlı istenmeyen parça sözlüğünü temizler.

    None -> None (kullanıcı hiç ayarlamadı, varsayılanlar geçerli).
    Bilinmeyen etkinlik anahtarları ve alt türler atılır. Değerler
    taksonomi anahtarlarıdır ("ic camasir" gibi boşluklu yazım korunur).
    """
    if raw is None or not isinstance(raw, dict):
        return None
    out: dict[str, list[str]] = {}
    for occasion in EXCLUSION_KEYS:
        values = raw.get(occasion) or []
        keys = []
        for value in values if isinstance(values, (list, tuple, set)) else []:
            key = subtype_key(value) if isinstance(value, str) else None
            if key is not None and key not in keys:
                keys.append(key)
        out[occasion] = keys
    return out


def effective_exclusions(raw) -> dict[str, list[str]]:
    """Kullanıcı ayarı yoksa varsayılanlarla dolu sözlük (arayüz için)."""
    cleaned = normalize_exclusions(raw)
    if cleaned is not None:
        return cleaned
    return {
        occasion: sorted(DEFAULT_EXCLUSIONS.get(occasion, ()))
        for occasion in EXCLUSION_KEYS
    }


def normalize_schedule(raw) -> dict[str, list[str]]:
    """{"0": ["school"], ...}: 0 Pazartesi .. 6 Pazar; boş günler atılır."""
    out: dict[str, list[str]] = {}
    if not isinstance(raw, dict):
        return out
    for day in range(7):
        types = _clean_keys(raw.get(str(day), raw.get(day)), SCHEDULE_TYPES)
        if types:
            out[str(day)] = types[:SCHEDULE_MAX_PER_DAY]
    return out


def normalize_repeat_days(value) -> Optional[int]:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    days = int(value)
    return days if REPEAT_DAYS_MIN <= days <= REPEAT_DAYS_MAX else None


def clean_preferences(data: dict) -> dict:
    """Kayıtlı/gelen tercih sözlüğünün tüm alanlarını temizler."""
    data = data if isinstance(data, dict) else {}
    return {
        "styles": _clean_keys(data.get("styles"), STYLE_OPTIONS),
        "palette": _clean_keys(data.get("palette"), PALETTE_OPTIONS),
        "avoid_colors": _clean_keys(data.get("avoid_colors"), AVOID_COLOR_OPTIONS),
        "avoid_patterns": _clean_keys(data.get("avoid_patterns"), AVOID_PATTERN_OPTIONS),
        "shoes": _clean_choice(data.get("shoes"), SHOE_OPTIONS),
        "thermal": _clean_choice(data.get("thermal"), THERMAL_OPTIONS),
        "repeat_days": normalize_repeat_days(data.get("repeat_days")),
        "schedule": normalize_schedule(data.get("schedule")),
        "exclusions": normalize_exclusions(data.get("exclusions")),
    }


# ---- Öneri motoru için tercihler --------------------------------------------

@dataclass
class OutfitPrefs:
    """Öneri motoruna giden kullanıcı tercihleri."""

    hijab: bool = False
    # normalize edilmiş adlar; None = varsayılanlar
    exclusions: Optional[dict[str, frozenset[str]]] = None
    styles: list[str] = field(default_factory=list)
    palette: list[str] = field(default_factory=list)
    avoid_colors: frozenset[str] = frozenset()
    avoid_patterns: frozenset[str] = frozenset()
    shoes: Optional[str] = None
    thermal: Optional[str] = None
    repeat_days: Optional[int] = None
    schedule: dict[str, list[str]] = field(default_factory=dict)

    @classmethod
    def from_raw(cls, hijab: bool = False, **data) -> "OutfitPrefs":
        clean = clean_preferences(data)
        frozen = None
        if clean["exclusions"] is not None:
            frozen = {
                k: frozenset(_clean_subtypes(v)) for k, v in clean["exclusions"].items()
            }
        return cls(
            hijab=bool(hijab),
            exclusions=frozen,
            styles=clean["styles"],
            palette=clean["palette"],
            avoid_colors=frozenset(clean["avoid_colors"]),
            avoid_patterns=frozenset(clean["avoid_patterns"]),
            shoes=clean["shoes"],
            thermal=clean["thermal"],
            repeat_days=clean["repeat_days"],
            schedule=clean["schedule"],
        )

    def excluded_names(self, occasion_type: Optional[str]) -> frozenset[str]:
        """Bu etkinlikte önerilmeyecek (normalize edilmiş) alt türler.

        Etkinlik seçilmemişse yalnızca "Hiçbir kombinde" listesi uygulanır.
        """
        table = self.exclusions if self.exclusions is not None else DEFAULT_EXCLUSIONS
        names = set(table.get(ALL_OCCASIONS, frozenset()))
        if occasion_type:
            names |= table.get(occasion_type, frozenset())
        if self.hijab:
            # Şal tesettürde zorunlu parçadır; kullanıcı yanlışlıkla
            # listeye eklese bile elenmez.
            names.discard(HIJAB_SCARF)
        return frozenset(names)

    def is_excluded(self, category: str, occasion_type: Optional[str]) -> bool:
        return normalize_category(category) in self.excluded_names(occasion_type)

    def dislikes(self, item) -> bool:
        """Parça sevmediği bir renk tonunda ya da desende mi? (kesin kural)"""
        if self.avoid_patterns and getattr(item, "pattern", None) in self.avoid_patterns:
            return True
        if self.avoid_colors:
            bucket = hue_bucket(getattr(item, "hue", None), getattr(item, "saturation", None))
            if bucket in self.avoid_colors:
                return True
        return False


DEFAULT_PREFS = OutfitPrefs()


def prefs_or_default(prefs: Optional[OutfitPrefs]) -> OutfitPrefs:
    return prefs if prefs is not None else DEFAULT_PREFS


def declared_style_weights(prefs: Optional[OutfitPrefs]) -> Optional[StyleWeights]:
    """Beyan edilen tarz, palet ve ayakkabı tercihinden ağırlıklar (yoksa None)."""
    if prefs is None:
        return None
    weights: dict[str, float] = {}
    for style in prefs.styles:
        for name in STYLE_OPTIONS[style][1]:
            weights[normalize_category(name)] = 1.0
    if prefs.shoes:
        for name in SHOE_OPTIONS[prefs.shoes][1]:
            weights[normalize_category(name)] = 1.0
    buckets: set[str] = set()
    for key in prefs.palette:
        buckets |= PALETTE_OPTIONS[key][1]
    if not weights and not buckets:
        return None
    return StyleWeights(category_weights=weights, hue_buckets=buckets)


def merge_style_weights(
    learned: Optional[StyleWeights],
    prefs: Optional[OutfitPrefs],
) -> Optional[StyleWeights]:
    """Öğrenilen tarz + kayıtta beyan edilen tarz.

    Geçmiş yoksa beyan edilen tarz tek başına kullanılır; geçmiş varsa
    öğrenilen ağırlıklar önceliklidir, beyan edilenler yarım ağırlıkla
    eksikleri tamamlar.
    """
    declared = declared_style_weights(prefs)
    if declared is None:
        return learned
    if learned is None:
        return declared
    weights = dict(learned.category_weights)
    for name, value in declared.category_weights.items():
        weights[name] = max(weights.get(name, 0.0), DECLARED_WEIGHT_WITH_HISTORY * value)
    buckets = set(learned.hue_buckets) or set(declared.hue_buckets)
    return StyleWeights(category_weights=weights, hue_buckets=buckets)


def blend_thermal(feedback: list[float], prefs: Optional[OutfitPrefs]) -> Optional[float]:
    """Giyim geri bildirimi (-2..+2) ortalaması, beyanla harmanlanmış.

    Beyan THERMAL_PRIOR_WEIGHT kadar geri bildirim sayılır; geri bildirim
    biriktikçe etkisi azalır. İkisi de yoksa None.
    """
    prior = None
    if prefs is not None and prefs.thermal:
        prior = THERMAL_OPTIONS[prefs.thermal][1]
    if not feedback:
        return prior
    if prior is None:
        return sum(feedback) / len(feedback)
    total = sum(feedback) + prior * THERMAL_PRIOR_WEIGHT
    return total / (len(feedback) + THERMAL_PRIOR_WEIGHT)


def schedule_for(prefs: Optional[OutfitPrefs], weekday: int) -> list[str]:
    """Haftalık programda o günün etkinlik tipleri (0 = Pazartesi)."""
    if prefs is None:
        return []
    return list(prefs.schedule.get(str(weekday), []))


def prefs_of_user(user) -> OutfitPrefs:
    """Kullanıcı satırından tercihler (sütunlar yoksa varsayılan)."""
    data = getattr(user, "preferences", None) or {}
    if not isinstance(data, dict):
        data = {}
    return OutfitPrefs.from_raw(hijab=bool(getattr(user, "hijab", False)), **data)
