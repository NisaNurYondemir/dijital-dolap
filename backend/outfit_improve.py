"""Kullanıcının kendi kombini için açıklamalı iyileştirme önerileri.

Kullanıcı dolabından parça seçip kombin kurduğunda yalnızca puan görmek
yerine "neden" sorusunun cevabını ve dolabındaki alternatifleri görür:

- Uyumsuz ikililer: "Kırmızı kazak ile turuncu pantolon pek uyumlu değil"
- Parça değişimleri: "Bej pantolon yerine lacivert jean: %62 -> %78"
- Eklemeler: hava soğuksa mont/atkı, ayakkabı seçilmediyse ayakkabı

Saf modüldür (veritabanı bilmez); puanlar outfit_scoring.score_outfit ile
aynı ölçektedir, böylece kullanıcı kartında gördüğü yüzdelerle tutarlıdır.
"""
from dataclasses import dataclass, field
from itertools import combinations
from typing import Optional, Sequence

from color_engine import ItemProfile, evaluate_outfit
from occasion_rules import formality_fit, item_occasion_fit, occasion_label
from outfit_scoring import score_outfit
from suggestion import SUIT_SHIRTS, group_of_item, is_suit, scope_of
from taxonomy import label_of, main_of
from user_prefs import HIJAB_SCARF
import weather_rules
from category_utils import normalize_category

# Bir değişimin "öneri" sayılması için en az bu kadar puan artışı gerekir.
MIN_GAIN = 0.03
# İkili renk/desen uyumu bunun altındaysa "pek uyumlu değil" denir.
WEAK_PAIR = 0.55


@dataclass
class WeakPair:
    first: object
    second: object
    score: float
    reason: str


@dataclass
class Alternative:
    """Bir parçayı değiştiren ya da kombine eklenen öneri."""

    item: object                      # önerilen parça (dolaptan)
    replaces: Optional[object]        # yerine geçtiği parça; ekleme ise None
    score: float                      # değişiklik sonrası kombin puanı
    gain: float                       # mevcut puana göre artış
    reason: str
    clothes: list = field(default_factory=list)   # değişiklik sonrası kombin


@dataclass
class ImproveResult:
    score: float
    weak_pairs: list[WeakPair] = field(default_factory=list)
    swaps: list[Alternative] = field(default_factory=list)
    additions: list[Alternative] = field(default_factory=list)
    tips: list[str] = field(default_factory=list)


def slot_of(item) -> str:
    """Parçanın yerine hangi parçaların geçebileceğini belirleyen yuva.

    Gövde/ayakkabı/dış giyim için kombin yuvası; aksesuarlarda alt tür
    (atkı yerine atkı, çanta yerine çanta önerilir).
    """
    group = group_of_item(item)
    if group:
        return group
    return "aks:" + normalize_category(getattr(item, "category", ""))


def _label(item) -> str:
    """'lacivert jean' gibi kısa, okunur parça adı."""
    key = getattr(item, "category", "") or ""
    name = label_of(key).replace("İ", "i").replace("I", "ı").lower()
    color = getattr(item, "color_name", None)
    return f"{color} {name}" if color else name


def _score(items: list, occasion_type: Optional[str], weather) -> float:
    total = score_outfit(items, occasion_type).score
    if weather is not None:
        factor, _ = weather_rules.weather_factor(
            items, [group_of_item(i) for i in items], weather
        )
        total *= factor
    return round(min(max(total, 0.0), 1.0), 3)


def _pair_score(a, b) -> float:
    profiles = [
        ItemProfile.from_item(a, scope=scope_of(a)),
        ItemProfile.from_item(b, scope=scope_of(b)),
    ]
    total, _, _, _ = evaluate_outfit(profiles)
    return total * formality_fit([a, b])


def weak_pairs(items: Sequence) -> list[WeakPair]:
    """Kombindeki en zayıf ikilileri (renk/desen/stil) açıklamasıyla döner."""
    out: list[WeakPair] = []
    for a, b in combinations(items, 2):
        # İki aksesuar arasındaki uyum kombinin geneli kadar önemli değil.
        if scope_of(a) == "accessory" and scope_of(b) == "accessory":
            continue
        if formality_fit([a, b]) < 1.0:
            out.append(WeakPair(a, b, 0.0,
                                f"{_label(a)} ile {_label(b)}: spor ve şık parçalar bir arada"))
            continue
        score = _pair_score(a, b)
        if score < WEAK_PAIR:
            out.append(WeakPair(a, b, round(score, 3),
                                f"{_label(a)} ile {_label(b)} renk/desen olarak pek uyumlu değil"))
    out.sort(key=lambda p: p.score)
    return out[:3]


def _candidates(wardrobe: Sequence, selected_ids: set, occasion_type) -> list:
    out = []
    for item in wardrobe:
        if item.id in selected_ids:
            continue
        if not getattr(item, "is_wearable", True):
            continue
        if occasion_type and item_occasion_fit(item.category, occasion_type) <= 0:
            continue
        out.append(item)
    return out


def improve_outfit(
    selected: Sequence,
    wardrobe: Sequence,
    occasion_type: Optional[str] = None,
    weather=None,
    per_item: int = 2,
    limit: int = 6,
    hijab: bool = False,
) -> ImproveResult:
    """Seçilen kombin için zayıf noktaları ve dolaptan alternatifleri bulur."""
    selected = list(selected)
    base = _score(selected, occasion_type, weather)
    result = ImproveResult(score=base)
    if len(selected) < 2:
        return result

    result.weak_pairs = weak_pairs(selected)
    selected_ids = {i.id for i in selected}
    pool = _candidates(wardrobe, selected_ids, occasion_type)
    by_slot: dict[str, list] = {}
    for item in pool:
        by_slot.setdefault(slot_of(item), []).append(item)

    # Etkinliğe hiç uymayan parçalar her durumda değiştirilmeye adaydır.
    if occasion_type:
        label = occasion_label(occasion_type)
        for item in selected:
            if item_occasion_fit(item.category, occasion_type) <= 0:
                result.tips.append(f"{_label(item)} {label} için uygun değil")

    # 1) Parça değişimleri: aynı yuvadaki her alternatifi dene.
    swaps: list[Alternative] = []
    for current in selected:
        options = []
        for candidate in by_slot.get(slot_of(current), []):
            trial = [candidate if i is current else i for i in selected]
            score = _score(trial, occasion_type, weather)
            gain = score - base
            if gain >= MIN_GAIN:
                options.append(Alternative(
                    item=candidate,
                    replaces=current,
                    score=score,
                    gain=round(gain, 3),
                    reason=f"{_label(current)} yerine {_label(candidate)}",
                    clothes=trial,
                ))
        options.sort(key=lambda a: a.score, reverse=True)
        swaps.extend(options[:per_item])
    swaps.sort(key=lambda a: a.score, reverse=True)
    result.swaps = swaps[:limit]

    # 2) Eklemeler: eksik ayakkabı, soğukta dış giyim ve atkı/bere.
    groups = {group_of_item(i) for i in selected}
    names = {normalize_category(i.category) for i in selected}
    wanted: list[tuple[str, str]] = []   # (yuva/filtre, açıklama)
    if "ust" not in groups and any(is_suit(i) for i in selected):
        wanted.append(("shirt", "Takım elbisenin içine"))
    if "ayakkabi" not in groups:
        wanted.append(("ayakkabi", "Ayakkabı seçmedin; bu kombine yakışan"))
    if weather is not None and (
        getattr(weather, "needs_outerwear", False) or weather_rules.is_cold(weather)
    ) and "dis" not in groups:
        wanted.append(("dis", f"Hava {getattr(weather, 'headline', 'serin')}: üstüne"))
    if weather_rules.is_cold(weather) and not (names & weather_rules.LAYER_ACCESSORIES):
        wanted.append(("layer", "Soğukta boynunu koru:"))
    if hijab and HIJAB_SCARF not in names:
        wanted.append(("scarf", "Şal seçmedin; bu kombine yakışan"))

    additions: list[Alternative] = []
    for kind, text in wanted:
        if kind == "scarf":
            options = [i for i in pool if normalize_category(i.category) == HIJAB_SCARF]
            if not options:
                result.tips.append("Dolabında temiz şal yok; kombine şal eklemeyi unutma")
        elif kind == "layer":
            options = [
                i for i in pool
                if normalize_category(i.category) in weather_rules.LAYER_ACCESSORIES
            ]
        elif kind == "shirt":
            options = [i for i in pool if normalize_category(i.category) in SUIT_SHIRTS]
        else:
            options = [i for i in pool if group_of_item(i) == kind]
            if kind == "dis":
                options = weather_rules.outer_pool(options, weather)
            if kind == "ayakkabi":
                options = weather_rules.shoe_pool(options, weather) if weather_rules.is_wet(weather) \
                    else [o for o in options if normalize_category(o.category) != "terlik"] or options
        best = None
        for candidate in options:
            trial = selected + [candidate]
            score = _score(trial, occasion_type, weather)
            if best is None or score > best.score:
                best = Alternative(
                    item=candidate,
                    replaces=None,
                    score=score,
                    gain=round(score - base, 3),
                    reason=f"{text} {_label(candidate)}",
                    clothes=trial,
                )
        if best is not None:
            additions.append(best)
    result.additions = additions

    # 3) Hava ipuçları
    if weather is not None:
        if weather_rules.is_wet(weather):
            sensitive = [i for i in selected if getattr(i, "rain_sensitive", False)]
            for item in sensitive:
                result.tips.append(f"{_label(item)} yağmura dayanıksız; bugün değiştirmek iyi olur")
        tip = weather_rules.weather_tip(weather)
        if tip:
            result.tips.append(tip)

    if not result.swaps and not result.weak_pairs and base >= 0.7:
        result.tips.insert(0, "Bu kombin zaten uyumlu; dolabında daha iyisini bulamadım")
    return result


__all__ = [
    "Alternative", "ImproveResult", "WeakPair", "improve_outfit",
    "slot_of", "weak_pairs", "main_of",
]
