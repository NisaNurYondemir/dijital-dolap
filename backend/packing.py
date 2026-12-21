"""Valiz hazırlama: "3 gün İstanbul" gibi bir girişten az parçalı bavul.

Saf mantık (veritabanı ve ağ yok). Router; şehri bulur, gün gün hava
tahminini ve takvimdeki etkinlikleri toplar, buraya TripDay listesi verir.

Yöntem: her gün için öneri motoru (suggest_outfits) aynı kurallarla
(tesettürde şal, istenmeyen parçalar, hava, etkinlik) aday kombinler
üretir. Aralarından, valize zaten girmiş parçaları yeniden kullanan
kombin seçilir: alt, ayakkabı, dış giyim ve şal tekrar edebilir; üst ve
tek parça kısa gezide tekrar etmez. Böylece bavul az parçayla kalır.
"""
import random
import re
from dataclasses import dataclass, field
from datetime import date, datetime, timezone
from typing import Optional

from suggestion import WeatherContext, group_of_item, suggest_outfits
from taxonomy import label_of
from user_prefs import OutfitPrefs, prefs_or_default
from wardrobe_stats import tr_lower
from weather_rules import COLD_MAX_C

MAX_TRIP_DAYS = 14
DEFAULT_TRIP_DAYS = 3

_NUM_WORDS = {
    "bir": 1, "iki": 2, "üç": 3, "uc": 3, "dört": 4, "dort": 4, "beş": 5,
    "bes": 5, "altı": 6, "alti": 6, "yedi": 7, "sekiz": 8, "dokuz": 9, "on": 10,
}
_FILLER = {
    "için", "icin", "valiz", "bavul", "tatil", "tatili", "gezi", "gezisi",
    "seyahat", "seyahati", "yolculuk", "iş", "is", "günlük", "gunluk",
    "gün", "gun", "gece", "gecelik", "kalacağım", "kalacagim", "gidiyorum",
    "gideceğim", "gidecegim", "ve", "bir", "hafta", "sonu", "haftasonu",
}


@dataclass
class TripRequest:
    days: Optional[int]
    city: Optional[str]


def parse_trip(text: str) -> TripRequest:
    """"3 gün İstanbul", "İstanbul'a 5 günlük", "hafta sonu Ankara" ..."""
    raw = (text or "").strip()
    low = raw.replace("İ", "i").replace("I", "ı").lower()
    days: Optional[int] = None

    if re.search(r"hafta\s*sonu", low):
        days = 2
    m = re.search(r"(\d+)\s*(gün|gun|gece|hafta)", low)
    if m:
        n, unit = int(m.group(1)), m.group(2)
        days = n * 7 if unit == "hafta" else n + 1 if unit == "gece" else n
    else:
        for word, n in _NUM_WORDS.items():
            m2 = re.search(rf"\b{word}\s+(gün|gun|gece|hafta)", low)
            if m2:
                unit = m2.group(1)
                days = n * 7 if unit == "hafta" else n + 1 if unit == "gece" else n
                break
    if days is not None:
        days = max(1, min(days, MAX_TRIP_DAYS))

    # Şehir: sayı ve dolgu kelimeleri atıldıktan sonra kalan kelimeler;
    # "İstanbul'a" -> "İstanbul" (kesme işaretinden sonrası ek).
    words = []
    for token in re.split(r"[\s,.;:!?]+", raw):
        if not token:
            continue
        base = re.split(r"['’]", token)[0]
        low_tok = base.replace("İ", "i").replace("I", "ı").lower()
        if not base or low_tok.isdigit() or low_tok in _FILLER or low_tok in _NUM_WORDS:
            continue
        if re.fullmatch(r"\d+(gün|gun|gece)", low_tok):
            continue
        words.append(base)
    city = " ".join(words).strip() or None
    return TripRequest(days=days, city=city)


@dataclass
class TripDay:
    date: date
    weather: Optional[WeatherContext] = None
    season: Optional[str] = None
    occasion_type: Optional[str] = None
    events: list[str] = field(default_factory=list)
    headline: Optional[str] = None
    min_c: Optional[float] = None
    max_c: Optional[float] = None


@dataclass
class DayPlan:
    date: date
    headline: Optional[str]
    events: list[str]
    items: list
    note: Optional[str] = None


@dataclass
class PackingResult:
    days: list[DayPlan]
    items: list                    # valize girecek parçalar (tekrarsız)
    extras: list[str]
    warnings: list[str]
    summary: str


def day_context(forecast, bias: Optional[float]) -> tuple[WeatherContext, str]:
    """Günlük tahmini öneri bağlamına çevirir (outfit_router ile aynı eşikler)."""
    shift = 3.0 if bias is not None and bias <= -0.5 else 0.0
    mean = (forecast.min_c + forecast.max_c) / 2
    if mean >= 26:
        season = "yaz"
    elif mean >= 18:
        season = "ilkbahar"
    elif mean >= 7:
        season = "sonbahar"
    else:
        season = "kis"
    ctx = WeatherContext(
        headline=forecast.headline(),
        needs_outerwear=forecast.needs_outerwear
        or (bias is not None and bias <= -0.5 and forecast.min_c < 16),
        rainy=forecast.is_rainy_snowy,
        snowy=forecast.is_snowy,
        cold=forecast.min_c < COLD_MAX_C + shift,
    )
    return ctx, season


class _Packable:
    """Gezi ileri bir tarihteyse kirli/ütüsüz parça da aday sayılır
    (yola çıkmadan yıkanır); diğer özellikler aynen."""

    is_wearable = True

    def __init__(self, item):
        self.__dict__["_item"] = item

    def __getattr__(self, name):
        return getattr(self.__dict__["_item"], name)


def _unwrap(item):
    return item._item if isinstance(item, _Packable) else item


# Valizdeki parçayı yeniden kullanma bonusu / cezası
REUSE_BONUS = 0.06
TOP_REPEAT_PENALTY_SHORT = 0.10   # 4 güne kadar gezide aynı üst
TOP_REPEAT_PENALTY_LONG = 0.03
EXTRA_SHOE_PENALTY = 0.15          # 2'den fazla çift ayakkabı
EXTRA_OUTER_PENALTY = 0.08         # 1'den fazla dış giyim
BODY = ("ust", "elbise")


def _reuse_adjustment(items, packed: dict[int, object], trip_days: int) -> float:
    shoes = sum(1 for i in packed.values() if group_of_item(i) == "ayakkabi")
    outers = sum(1 for i in packed.values() if group_of_item(i) == "dis")
    adj = 0.0
    for item in items:
        group = group_of_item(item)
        if item.id in packed:
            if group in BODY:
                adj -= TOP_REPEAT_PENALTY_SHORT if trip_days <= 4 else TOP_REPEAT_PENALTY_LONG
            else:
                adj += REUSE_BONUS
        elif group == "ayakkabi" and shoes >= 2:
            adj -= EXTRA_SHOE_PENALTY
        elif group == "dis" and outers >= 1:
            adj -= EXTRA_OUTER_PENALTY
    return adj


MAX_SHOES = 2
MAX_OUTER = 1


def _limit_extras(pool: list, packed: dict[int, object]) -> list:
    """Valize 2 çift ayakkabı / 1 dış giyim girdiyse yenileri eklenmez."""
    shoes = sum(1 for i in packed.values() if group_of_item(i) == "ayakkabi")
    outers = sum(1 for i in packed.values() if group_of_item(i) == "dis")
    out = []
    for item in pool:
        group = group_of_item(item)
        if item.id not in packed and (
            (group == "ayakkabi" and shoes >= MAX_SHOES)
            or (group == "dis" and outers >= MAX_OUTER)
        ):
            continue
        out.append(item)
    return out


def build_packing(
    clothes: list,
    days: list[TripDay],
    prefs: Optional[OutfitPrefs] = None,
    history: Optional[dict] = None,
    pair_history: Optional[dict] = None,
    style=None,
    disliked: Optional[set] = None,
    liked: Optional[set] = None,
    include_unwashed: bool = False,
    rng: Optional[random.Random] = None,
    now: Optional[datetime] = None,
) -> PackingResult:
    prefs = prefs_or_default(prefs)
    rng = rng or random.Random(0)
    now = now or datetime.now(timezone.utc)
    pool = [_Packable(c) for c in clothes] if include_unwashed else list(clothes)
    packed: dict[int, object] = {}
    plans: list[DayPlan] = []

    for day in days:
        day_pool = _limit_extras(pool, packed)

        def run(season):
            return suggest_outfits(
                day_pool,
                season=season,
                limit=12,
                include_shoes=True,
                include_outerwear=bool(day.weather and day.weather.needs_outerwear),
                rng=rng,
                history=history or None,
                pair_history=pair_history or None,
                occasion_type=day.occasion_type,
                now=now,
                weather=day.weather,
                style=style,
                prefs=prefs,
                disliked=disliked,
                liked=liked,
            )

        candidates = run(day.season)
        if not candidates and day.season:
            candidates = run(None)
        if not candidates:
            plans.append(DayPlan(day.date, day.headline, day.events, [],
                                 note="Bu gün için uygun kombin çıkmadı"))
            continue
        best = max(
            candidates,
            key=lambda s: s.score + _reuse_adjustment(s.items, packed, len(days)),
        )
        for item in best.items:
            packed.setdefault(item.id, item)
        plans.append(DayPlan(day.date, day.headline, day.events,
                             [_unwrap(i) for i in best.items]))

    items = [_unwrap(i) for i in packed.values()]
    return PackingResult(
        days=plans,
        items=items,
        extras=_extras(days, prefs),
        warnings=_warnings(items, days),
        summary=_summary(items, len(days)),
    )


def _extras(days: list[TripDay], prefs: OutfitPrefs) -> list[str]:
    n = len(days)
    extras = [f"İç çamaşırı × {n}", f"Çorap × {n}", "Pijama"]
    if any(d.weather and d.weather.rainy for d in days):
        extras.append("Şemsiye")
    if any(d.max_c is not None and d.max_c >= 27 for d in days):
        extras.append("Güneş gözlüğü ve güneş kremi")
    if any(d.weather and d.weather.cold for d in days):
        extras.append("Eldiven")
    if prefs.hijab:
        extras.append("Yedek bir şal")
    return extras


def _warnings(items: list, days: list[TripDay]) -> list[str]:
    out = []
    dirty = [i for i in items if getattr(i, "is_dirty", False)]
    ironing = [
        i for i in items
        if not getattr(i, "is_dirty", False)
        and getattr(i, "needs_ironing", False)
        and not getattr(i, "is_ironed", False)
    ]
    if dirty:
        out.append(
            "Yola çıkmadan yıka: " + ", ".join(_label(i) for i in dirty)
        )
    if ironing:
        out.append(
            "Yola çıkmadan ütüle: " + ", ".join(_label(i) for i in ironing)
        )
    if days and all(d.weather is None for d in days):
        out.append(
            "Bu tarihler için hava tahmini henüz yok; mevsime göre seçtim. "
            "Yaklaşınca tekrar hazırlarsan hava da hesaba katılır."
        )
    return out


def _label(item) -> str:
    color = getattr(item, "color_name", None)
    name = label_of(item.category)
    return f"{color} {tr_lower(name)}" if color else name


GROUP_LABELS = {
    "ust": "üst", "alt": "alt", "elbise": "tek parça", "dis": "dış giyim",
    "ayakkabi": "ayakkabı",
}


def group_counts(items: list) -> list[dict]:
    counts: dict[str, int] = {}
    for item in items:
        group = group_of_item(item) or "aksesuar"
        counts[group] = counts.get(group, 0) + 1
    order = ["ust", "alt", "elbise", "dis", "ayakkabi", "aksesuar"]
    return [
        {"key": g, "label": GROUP_LABELS.get(g, "aksesuar"), "count": counts[g]}
        for g in order if g in counts
    ]


def _summary(items: list, n_days: int) -> str:
    if not items:
        return "Valiz için uygun parça bulunamadı."
    parts = [f"{g['count']} {g['label']}" for g in group_counts(items)]
    return f"{n_days} gün için {len(items)} parça: " + ", ".join(parts) + "."
