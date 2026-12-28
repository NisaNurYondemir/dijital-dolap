"""Kombin öneri mantığı (veritabanından bağımsız, test edilebilir).

Renk uyumu temel sinyaldir. Giyim geçmişi varsa:
- yüksek puan verilen parçalar,
- birlikte iyi puanlanan ikililer,
- seçilen amaç için kullanılan parçalar,
- uzun süredir giyilmeyen parçalar
skoru ve açıklama nedenlerini besler.
"""
import random
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Optional

from category_utils import normalize_category
from feedback import feedback_shift, pair_feedback_value
from color_engine import ItemProfile, evaluate_outfit
from seasons import season_matches
from occasion_rules import (
    ALLOWED, FORMALITY_CLASH_REASON, formality_fit, is_blocked,
    item_occasion_fit, occasion_label, outfit_occasion_fit,
)
from style_profile import StyleWeights, hue_bucket, style_affinity
from user_prefs import HIJAB_SCARF, NO_SCARF_REASON, OutfitPrefs, prefs_or_default
import weather_rules
from taxonomy import (
    ACCESSORY_SUBTYPES, FALLBACK_MAIN, SHOE_SUBTYPES, SUBTYPES, is_valid_main, main_of,
)

MAX_PER_GROUP = 40   # her gruptan en fazla bu kadar parça değerlendirilir
MAX_BASES = 250      # ayakkabı/dış giyim eklenecek en fazla temel kombin

# Aksesuar kategorileri: desen kuralında ana parçalarla aynı sertliğe tabi
# değildir (şapka/atkı/çanta deseni çizgili tişörtle giyilebilir). Ayakkabılar
# da desen kuralında aksesuar sayılır. Taksonomiden türetilir.
ACCESSORY_CATEGORIES = ACCESSORY_SUBTYPES | SHOE_SUBTYPES

# Ana kategori -> kombin yuvası. aksesuar/ic/diger kombinde ana parça olmaz.
SLOT_OF_MAIN = {
    "ust": "ust",
    "alt": "alt",
    "tek": "elbise",
    "dis": "dis",
    "ayakkabi": "ayakkabi",
}

# Geriye dönük: yuva -> o yuvaya düşen (normalize edilmiş) alt tür adları.
CATEGORY_GROUPS: dict[str, set[str]] = {slot: set() for slot in SLOT_OF_MAIN.values()}
for _key in SUBTYPES:
    _slot = SLOT_OF_MAIN.get(main_of(_key))
    if _slot:
        CATEGORY_GROUPS[_slot].add(normalize_category(_key))

# Takım elbise "tek parça" yuvasındadır ama elbise gibi giyilmez: içine
# gömlek benzeri bir üst şarttır (dolapta yoksa takım elbise önerilmez),
# üstüne ikinci bir ceket (blazer/ceket/hırka/yelek) eklenmez, terlikle
# önerilmez.
SUIT = normalize_category("takim elbise")
SUIT_SHIRTS = {
    "gomlek", "bluz", "polo", "tshirt", "tisort", "uzunkollu", "kazak",
    "body", "top",
}
SUIT_EXCLUDED_OUTER = {"blazer", "ceket", "hirka", "yelek"}
SUIT_EXCLUDED_SHOES = {"terlik"}

WET_SHOES_REASON = "Islak havaya uygun kapalı ayakkabın yok"
NO_SHOES_REASON = "Dolabında ayakkabı yok; ekleyince kombine katılır"
DIRTY_SHOES_REASON = "Ayakkabıların temiz değil"
NO_FITTING_SHOES_REASON = "Bu kombine uygun ayakkabın yok"
NO_EVENT_SHOES_REASON = "Bu etkinliğe uygun ayakkabın yok"


# Terlik/ev terliği dışarı çıkılan bir kombine ancak başka ayakkabı yoksa
# girer. Yağmur/kar kuralları weather_rules.py'de.
CASUAL_ONLY_SHOES = {"terlik"}
# Külotlu çorap soğukta etek/elbise altına eklenir (sporda engelli).
TIGHTS = normalize_category("kulotlu corap")
TIGHTS_WITH = {"etek", "elbise"}
COLD_EXCLUDED_SHOES = {"sandalet", "terlik"}


def _shoe_pool(shoes: list, weather) -> list:
    if weather_rules.is_wet(weather):
        return weather_rules.shoe_pool(shoes, weather)
    preferred = [
        s for s in shoes if normalize_category(s.category) not in CASUAL_ONLY_SHOES
    ]
    if weather_rules.is_cold(weather):
        # Soğukta sandalet ancak başka kapalı ayakkabı yoksa.
        closed = [
            s for s in preferred
            if normalize_category(s.category) not in COLD_EXCLUDED_SHOES
        ]
        preferred = closed or preferred
    return preferred or shoes


def is_suit(item) -> bool:
    return normalize_category(getattr(item, "category", "")) == SUIT


def normalize(text: str) -> str:
    """Geriye dönük uyumluluk için ortak normalizasyonu kullanır."""
    return normalize_category(text)


def group_of(category: str, main_category: Optional[str] = None) -> Optional[str]:
    """Parçanın kombin yuvası (ust/alt/elbise/dis/ayakkabi) ya da None.

    Kayıtlı ana kategori (main_category) varsa o kullanılır; yoksa alt türden
    taksonomi ile hesaplanır. Böylece eşofman altı "alt", eşofman üstü "ust" olur.
    """
    main = main_category if is_valid_main(main_category) and main_category != FALLBACK_MAIN         else main_of(category)
    return SLOT_OF_MAIN.get(main)


def group_of_item(item) -> Optional[str]:
    return group_of(item.category, getattr(item, "main_category", None))


def shoes_of(clothes) -> list:
    return [i for i in clothes if group_of_item(i) == "ayakkabi"]


def _missing_shoes_reason(wardrobe, occasion_type: Optional[str]) -> str:
    """Kombin neden ayakkabısız kaldı?"""
    shoes = shoes_of(wardrobe)
    if not shoes:
        return NO_SHOES_REASON
    if not any(s.is_wearable for s in shoes):
        return DIRTY_SHOES_REASON
    return NO_EVENT_SHOES_REASON if occasion_type else NO_FITTING_SHOES_REASON


@dataclass
class ItemHistory:
    """Bir kıyafetin geçmiş sinyalleri.

    Global alanlar tüm giyimlerden, occasion_* alanları yalnızca seçilen
    amaç grubundaki giyimlerden beslenir.
    """

    wear_count: int = 0
    rating_sum: float = 0.0
    rating_count: int = 0
    last_worn: Optional[datetime] = None

    occasion_wear_count: int = 0
    occasion_rating_sum: float = 0.0
    occasion_rating_count: int = 0
    occasion_outfit_count: int = 0   # o amaçla kaydedilmiş kombinlerde geçme

    # Öneri kartındaki beğendim/beğenmedim (parçanın yer aldığı kombinler)
    like_count: int = 0
    dislike_count: int = 0

    @property
    def rating_avg(self) -> Optional[float]:
        if not self.rating_count:
            return None
        return self.rating_sum / self.rating_count

    @property
    def occasion_rating_avg(self) -> Optional[float]:
        if not self.occasion_rating_count:
            return None
        return self.occasion_rating_sum / self.occasion_rating_count


@dataclass
class PairHistory:
    """İki kıyafetin birlikte giyilme/puanlanma geçmişi."""

    count: int = 0
    rating_sum: float = 0.0
    rating_count: int = 0
    like_count: int = 0
    dislike_count: int = 0

    @property
    def rating_avg(self) -> Optional[float]:
        if not self.rating_count:
            return None
        return self.rating_sum / self.rating_count


# Beğeni başına parça tercihine eklenen kayma (en fazla 3 beğeni sayılır).
ITEM_FEEDBACK_STEP = 0.06
# "Beğendim" denen kombinin aynısına eklenen skor.
LIKED_BONUS = 0.06


@dataclass
class WeatherContext:
    """Günün hava durumu özeti (açıklama metni ve hava kuralları için)."""

    headline: str                  # "yağmurlu, 12°C"
    needs_outerwear: bool = False
    rainy: bool = False          # yağmur veya kar (ıslak zemin)
    snowy: bool = False
    cold: bool = False           # COLD_MAX_C altı: kalın katmanlar
    # Kullanıcının üşüme/sıcaklama geçmişinden üretilen not ("Üşümeye
    # eğilimlisin; mont önerildi" gibi). None ise not eklenmez.
    comfort_note: Optional[str] = None


@dataclass
class Suggestion:
    items: list
    score: float
    color_score: float = 0.0
    pattern_score: float = 1.0
    occasion_score: float = 1.0
    reasons: list[str] = field(default_factory=list)


def scope_of(item) -> str:
    """Parçanın desen kuralındaki rolü: gövde mi aksesuar mı?"""
    name = normalize(item.category)
    if name in ACCESSORY_CATEGORIES:
        return "accessory"
    if getattr(item, "main_category", None) in ("aksesuar", "ayakkabi"):
        return "accessory"
    return "body"


def _profiles(items, cache: Optional[dict] = None) -> list[ItemProfile]:
    """Parça profilleri; cache verilirse aynı parça bir kez hesaplanır."""
    if cache is None:
        return [ItemProfile.from_item(i, scope=scope_of(i)) for i in items]
    profiles = []
    for item in items:
        profile = cache.get(id(item))
        if profile is None:
            profile = ItemProfile.from_item(item, scope=scope_of(item))
            cache[id(item)] = profile
        profiles.append(profile)
    return profiles


def _is_candidate(
    item,
    season: Optional[str],
    occasion_type: Optional[str] = None,
    excluded: frozenset = frozenset(),
) -> bool:
    if not item.is_wearable:
        return False
    if normalize(item.category) in excluded:
        return False
    if occasion_type and is_blocked(item.category, occasion_type):
        return False
    return season_matches(item.season, season)


def _best_addition(
    base: list,
    candidates: list,
    cache: Optional[dict] = None,
    occasion_type: Optional[str] = None,
    weather: Optional["WeatherContext"] = None,
):
    """Kombine eklenince toplam uyum skorunu en yüksek yapan parçayı seçer.

    Etkinlik seçiliyse parçanın etkinliğe uygunluğu da hesaba katılır;
    böylece resmi bir kombine renk olarak eşit diye sneaker eklenmez.
    """
    if occasion_type:
        # Etkinliğe tam uyan aday varsa yalnızca onlar arasından seçilir
        # (resmi kombinde klasik ayakkabı varken sneaker eklenmez).
        fitting = [
            c for c in candidates
            if item_occasion_fit(c.category, occasion_type) >= ALLOWED
        ]
        candidates = fitting or candidates

    def key(candidate) -> float:
        outfit = base + [candidate]
        score = evaluate_outfit(_profiles(outfit, cache))[0] * formality_fit(outfit)
        if weather is not None:
            score *= weather_rules.weather_factor(
                [candidate], [group_of_item(candidate)], weather
            )[0]
        return score

    return max(candidates, key=key)


def _rating_pref(avg: float) -> float:
    """1-5 puanı 0-1 tercih ağırlığına çevirir (3 puan nötre yakın)."""
    return max(0.0, min(1.0, (avg - 1.0) / 4.0))


def _item_preference(
    history: Optional[ItemHistory],
    use_occasion: bool,
) -> float:
    if history is None:
        return 0.5
    if history.rating_count:
        base = _rating_pref(history.rating_avg)
    elif history.wear_count:
        # Puan verilmemiş ama sık giyilen parça hafif pozitif sinyaldir.
        base = min(0.5 + 0.05 * history.wear_count, 0.75)
    else:
        base = 0.5
    if history.like_count or history.dislike_count:
        base = max(0.0, min(1.0, base + feedback_shift(
            history.like_count, history.dislike_count, ITEM_FEEDBACK_STEP,
        )))

    if use_occasion:
        if history.occasion_rating_count:
            occ = _rating_pref(history.occasion_rating_avg)
            return 0.6 * base + 0.4 * occ
        if history.occasion_wear_count:
            occ = min(0.5 + 0.05 * history.occasion_wear_count, 0.8)
            return 0.6 * base + 0.4 * occ
    return base


def _pair_preference(
    items: list,
    pair_history: Optional[dict[tuple[int, int], PairHistory]],
) -> float:
    if not pair_history:
        return 0.5
    values: list[float] = []
    for i, first in enumerate(items):
        for second in items[i + 1:]:
            key = tuple(sorted((first.id, second.id)))
            pair = pair_history.get(key)
            if pair and pair.rating_count:
                values.append(_rating_pref(pair.rating_avg))
            if pair:
                liked = pair_feedback_value(pair.like_count, pair.dislike_count)
                if liked is not None:
                    values.append(liked)
    if not values:
        return 0.5
    return sum(values) / len(values)


def _days_since(worn_at: Optional[datetime], now: datetime) -> Optional[float]:
    if worn_at is None:
        return None
    if worn_at.tzinfo is None:
        worn_at = worn_at.replace(tzinfo=timezone.utc)
    if now.tzinfo is None:
        now = now.replace(tzinfo=timezone.utc)
    return max((now - worn_at).total_seconds() / 86400.0, 0.0)


def _rotation_score(
    history: Optional[ItemHistory],
    now: datetime,
    repeat_days: Optional[int] = None,
) -> float:
    """Yeni/uzun süredir giyilmeyen parçalara küçük bir dolaşım bonusu.

    repeat_days: kullanıcının "aynı parçayı kaç günde bir giyerim" beyanı.
    Verilmişse puan, son giyimden geçen günün bu aralığa oranıdır.
    """
    if history is None or history.last_worn is None:
        return 1.0
    days = _days_since(history.last_worn, now)
    if days is None:
        return 1.0
    if repeat_days:
        return min(1.0, days / repeat_days)
    if days < 3:
        return 0.0
    if days < 7:
        return 0.3
    if days < 14:
        return 0.6
    return 1.0


def _pair_average_rating(
    items: list,
    pair_history: Optional[dict[tuple[int, int], PairHistory]],
) -> Optional[float]:
    if not pair_history:
        return None
    values: list[float] = []
    for i, first in enumerate(items):
        for second in items[i + 1:]:
            pair = pair_history.get(tuple(sorted((first.id, second.id))))
            if pair and pair.rating_count:
                values.append(pair.rating_avg)
    if not values:
        return None
    return sum(values) / len(values)


def _has_liked_pair(items: list, pair_history) -> bool:
    if not pair_history:
        return False
    for i, first in enumerate(items):
        for second in items[i + 1:]:
            pair = pair_history.get(tuple(sorted((first.id, second.id))))
            if pair and pair.like_count > pair.dislike_count:
                return True
    return False


def _reasons(
    items: list,
    color_score: float,
    history: Optional[dict[int, ItemHistory]],
    pair_history: Optional[dict[tuple[int, int], PairHistory]],
    occasion_name: Optional[str],
    now: datetime,
    weather: Optional[WeatherContext] = None,
    style_aff: Optional[float] = None,
    pattern_reasons: Optional[list[str]] = None,
    occasion_type: Optional[str] = None,
) -> list[str]:
    reasons: list[str] = []
    if weather is not None:
        # İleri gün tahmini başlığı zaten "Yarın: ..." diye başlar.
        if weather.headline.startswith("Yarın"):
            reasons.append(f"{weather.headline.replace(':', ' hava:', 1)}")
        else:
            reasons.append(f"Bugün hava: {weather.headline}")
        if weather.comfort_note:
            reasons.append(weather.comfort_note)
        tip = weather_rules.weather_tip(weather)
        if tip:
            reasons.append(tip)
        elif weather.needs_outerwear:
            reasons.append("Soğuk görünüyor; mont veya ceket iyi gelir")
    if color_score >= 0.85:
        reasons.append("Renkler birbiriyle çok uyumlu")
    elif color_score >= 0.7:
        reasons.append("Renk uyumu iyi")

    if occasion_type:
        reasons.append(f"{occasion_label(occasion_type)} için uygun parçalar")

    if style_aff is not None and style_aff >= 0.7:
        reasons.append("Tarzına uygun parçalar")

    histories = []
    if history:
        histories = [history.get(item.id) for item in items]
        histories = [h for h in histories if h is not None]

    if occasion_name:
        if any(
            h.occasion_rating_count and h.occasion_rating_avg >= 4
            for h in histories
        ):
            reasons.append(f"{occasion_name} için yüksek puanladığın parçalar")
        elif any(h.occasion_wear_count for h in histories):
            reasons.append(f"{occasion_name} için daha önce giydiğin parçalar")
        elif any(h.occasion_outfit_count for h in histories):
            reasons.append(f"{occasion_name} kombinlerinde kullandığın parçalar")
        else:
            reasons.append(f"{occasion_name} için yeni bir kombin")

    pair_avg = _pair_average_rating(items, pair_history)
    if pair_avg is not None and pair_avg >= 4:
        reasons.append("Birlikte iyi puanladığın bir ikili")
    elif _has_liked_pair(items, pair_history):
        reasons.append("Beğendiğin kombinlere benziyor")

    rated = [h.rating_avg for h in histories if h.rating_count]
    if rated and sum(rated) / len(rated) >= 4:
        reasons.append("Daha önce yüksek puan verdiğin parçalar")

    if history:
        item_histories = [history.get(item.id) for item in items]
        if all(h is None or h.last_worn is None for h in item_histories):
            reasons.append("Dolabında hiç giyilmemiş parçalar")
        else:
            days = [
                _days_since(h.last_worn, now)
                for h in item_histories
                if h is not None and h.last_worn is not None
            ]
            if days and min(days) >= 21:
                reasons.append("Uzun süredir giyilmeyen parçalar")

    # Renk dengesi ve desen gerekçeleri kişisel (geçmiş) nedenlerden sonra
    # gelir; en fazla üç neden gösterildiği için kişisel olanlar öncelikli.
    if pattern_reasons:
        reasons.extend(pattern_reasons)

    if not reasons:
        reasons.append("Yeni bir kombin denemesi")

    # Tekrarları koru, en fazla üç neden göster.
    unique: list[str] = []
    for reason in reasons:
        if reason not in unique:
            unique.append(reason)
    return unique[:3]


def suggest_outfits(
    clothes,
    season: Optional[str] = None,
    limit: int = 5,
    include_shoes: bool = True,
    include_outerwear: bool = False,
    rng: Optional[random.Random] = None,
    history: Optional[dict[int, ItemHistory]] = None,
    pair_history: Optional[dict[tuple[int, int], PairHistory]] = None,
    occasion_name: Optional[str] = None,
    occasion_type: Optional[str] = None,
    now: Optional[datetime] = None,
    weather: Optional[WeatherContext] = None,
    style: Optional[StyleWeights] = None,
    offset: int = 0,
    prefs: Optional[OutfitPrefs] = None,
    disliked: Optional[set[frozenset[int]]] = None,
    liked: Optional[set[frozenset[int]]] = None,
    wardrobe=None,
) -> list[Suggestion]:
    """Kombin önerileri.

    include_shoes açıkken her kombine ayakkabı eklenir. Uygun ya da temiz
    ayakkabı yoksa kombin ayakkabısız kurulur ve nedeni ilk sırada yazar.

    wardrobe: dolabın tamamı. clothes önceden elenmiş bir liste ise (ör.
    yalnız temizler) ayakkabının neden olmadığı buradan anlaşılır.

    disliked: kullanıcının "beğenmedim" dediği kombinlerin parça id
    kümeleri; aynısı bir daha önerilmez.
    liked: "beğendim" denen kombinler; aynısı LIKED_BONUS kadar öne çıkar
    (benzerleri ikili sinyaliyle zaten yükselir).

    prefs: kullanıcı tercihleri (tesettür, etkinliğe göre istenmeyen
    parçalar). None ise varsayılanlar (tesettür kapalı, okulda eşofman/tayt
    yok) uygulanır.
    """
    rng = rng or random.Random()
    now = now or datetime.now(timezone.utc)
    use_occasion = bool(occasion_name)
    history = history or None
    prefs = prefs_or_default(prefs)
    excluded = prefs.excluded_names(occasion_type)

    groups: dict[str, list] = {g: [] for g in CATEGORY_GROUPS}
    layer_candidates: list = []     # soğukta eklenecek atkı/bere
    tights: list = []               # soğukta etek/elbise altına külotlu çorap
    scarves: list = []              # tesettürde her kombine eklenen şal
    for item in clothes:
        name = normalize(item.category)
        if prefs.hijab and name == HIJAB_SCARF:
            # Şal tesettürde etkinlik kuralına takılmaz (spor dahil);
            # yalnızca temiz olmalı. Mevsim filtresi uygulanmaz: kışın da
            # yazın da şal takılır.
            if item.is_wearable and not prefs.dislikes(item):
                scarves.append(item)
            continue
        if not _is_candidate(item, season, occasion_type, excluded):
            continue
        if prefs.dislikes(item):
            # Sevmediği renk tonu/desen: kesin kural, hiç önerilmez.
            continue
        group = group_of_item(item)
        if group:
            groups[group].append(item)
        elif name in weather_rules.LAYER_ACCESSORIES:
            layer_candidates.append(item)
        elif name == TIGHTS:
            tights.append(item)
    scarves = weather_rules.without_rain_sensitive(scarves, weather)

    # Islak havada "yağmura dayanıksız" işaretli parçalar (alternatif varsa)
    # elenir; dış giyimde havaya uygun olanlar öne alınır.
    for group in ("ust", "alt", "elbise"):
        groups[group] = weather_rules.without_rain_sensitive(groups[group], weather)
    groups["dis"] = weather_rules.outer_pool(groups["dis"], weather)
    layers = weather_rules.layer_accessories(layer_candidates, weather, hijab=prefs.hijab)

    for items in groups.values():
        rng.shuffle(items)          # eşit skorlarda her seferinde farklı sonuç
        del items[MAX_PER_GROUP:]

    # Temel kombinler: üst + alt ya da tek parça (elbise, tulum, takım elbise)
    bases = [[u, a] for u in groups["ust"] for a in groups["alt"]]
    bases += [[e] for e in groups["elbise"]]

    # Büyük dolapta (40x40 = 1600 temel) ayakkabı/dış giyim eklemek
    # pahalıdır. Temeller önce yalnız gövde uyumuyla sıralanır ve en iyi
    # MAX_BASES tanesi değerlendirilir; geçmiş/tarz sinyali skoru en fazla
    # %20 oynattığı için bu eleme sonucu pratikte değiştirmez.
    profile_cache: dict = {}
    if len(bases) > MAX_BASES:
        bases.sort(
            key=lambda b: evaluate_outfit(_profiles(b, profile_cache))[0]
            * formality_fit(b),
            reverse=True,
        )
        del bases[MAX_BASES:]

    max_affinity = 0
    if history and use_occasion:
        max_affinity = max(
            (h.occasion_outfit_count for h in history.values()),
            default=0,
        )

    suggestions = []
    # Islak havada yalnız açık ayakkabı varsa o eklenir, nedeninde söylenir.
    shoe_candidates = _shoe_pool(groups["ayakkabi"], weather)
    unsuitable_shoes = not shoe_candidates and bool(groups["ayakkabi"])
    if unsuitable_shoes:
        shoe_candidates = groups["ayakkabi"]
    if not shoe_candidates and season is not None:
        # Mevsimine uygun ayakkabı yoksa ayakkabısız kalmak yerine diğerleri.
        shoe_candidates = [
            s for s in shoes_of(clothes)
            if _is_candidate(s, None, occasion_type, excluded) and not prefs.dislikes(s)
        ]
        shoe_candidates = _shoe_pool(shoe_candidates, weather) or shoe_candidates
    for base in bases:
        outfit = list(base)
        outer_pool, shoe_pool = groups["dis"], shoe_candidates
        if len(base) == 1 and is_suit(base[0]):
            shirts = [u for u in groups["ust"] if normalize(u.category) in SUIT_SHIRTS]
            if not shirts:
                continue
            outfit.append(_best_addition(
                outfit, shirts, profile_cache, occasion_type, weather
            ))
            outer_pool = [
                d for d in outer_pool if normalize(d.category) not in SUIT_EXCLUDED_OUTER
            ]
            shoe_pool = [
                s for s in shoe_pool if normalize(s.category) not in SUIT_EXCLUDED_SHOES
            ]
        if include_outerwear and outer_pool:
            outfit.append(_best_addition(
                outfit, outer_pool, profile_cache, occasion_type, weather
            ))
        if include_shoes and shoe_pool:
            outfit.append(_best_addition(
                outfit, shoe_pool, profile_cache, occasion_type, weather
            ))

        outfit.extend(layers)
        if scarves:
            # Tesettür: renk/desen uyumu en iyi şal (kesinlikle eklenir).
            outfit.append(_best_addition(
                outfit, scarves, profile_cache, None, weather
            ))
        if (
            tights
            and weather_rules.is_cold(weather)
            and any(normalize(i.category) in TIGHTS_WITH for i in base)
        ):
            outfit.append(_best_addition(
                outfit, tights, profile_cache, occasion_type, weather
            ))

        is_liked = False
        if disliked or liked:
            outfit_ids = frozenset(i.id for i in outfit)
            if disliked and outfit_ids in disliked:
                continue
            is_liked = bool(liked and outfit_ids in liked)

        compat, color, pattern_score, pattern_reasons = evaluate_outfit(
            _profiles(outfit, profile_cache)
        )
        w_factor, w_reason = weather_rules.weather_factor(
            outfit, [group_of_item(i) for i in outfit], weather
        )
        if w_factor < 1.0:
            compat *= w_factor
        if w_reason:
            pattern_reasons = [w_reason, *pattern_reasons]
        formality = formality_fit(outfit)
        if formality < 1.0:
            compat *= formality
            pattern_reasons = [FORMALITY_CLASH_REASON, *pattern_reasons]
        occasion_fit = outfit_occasion_fit(outfit, occasion_type)
        if occasion_fit <= 0:
            continue
        item_histories = [
            history.get(item.id) if history else None for item in outfit
        ]
        item_pref = sum(
            _item_preference(h, use_occasion) for h in item_histories
        ) / len(outfit)
        pair_pref = _pair_preference(outfit, pair_history)

        affinity = 0.0
        if use_occasion and max_affinity:
            affinity = sum(
                (h.occasion_outfit_count if h else 0) / max_affinity
                for h in item_histories
            ) / len(outfit)

        # Tarz kisisellestirmesi: parcanin kullanici tarzina uygunlugu
        style_aff = None
        if style is not None:
            style_aff = sum(
                style_affinity(
                    item.category, item.hue, item.saturation, style
                )
                for item in outfit
            ) / len(outfit)

        if not history and not pair_history and not use_occasion:
            if style is not None:
                # Gecmis sinyali yoksa tarz tek etken olarak kullanilir.
                score = compat * (0.85 + 0.15 * style_aff)
            else:
                # Geçmiş yokken eski davranış korunur: renk + desen uyumu.
                score = compat
        else:
            rotation = (
                sum(_rotation_score(h, now, prefs.repeat_days) for h in item_histories)
                / len(outfit)
                if history
                else 0.5
            )
            if style is not None:
                preference = (
                    0.45 * item_pref
                    + 0.18 * pair_pref
                    + 0.12 * rotation
                    + 0.10 * affinity
                    + 0.15 * style_aff
                )
            else:
                preference = (
                    0.50 * item_pref
                    + 0.20 * pair_pref
                    + 0.15 * rotation
                    + 0.15 * affinity
                )
            score = compat * (0.80 + 0.20 * preference)
        if occasion_type:
            # Yumuşak uyuşmazlıklar skoru düşürsün; sert olanlar zaten
            # aday listesinden çıkarıldı.
            score *= 0.75 + 0.25 * occasion_fit
        if is_liked:
            score += LIKED_BONUS
        score = min(score, 1.0)

        reasons = _reasons(
            outfit,
            color,
            history,
            pair_history,
            occasion_name,
            now,
            weather=weather,
            style_aff=style_aff,
            pattern_reasons=pattern_reasons,
            occasion_type=occasion_type,
        )
        if is_liked:
            reasons = ["Daha önce beğendiğin kombin", *reasons][:3]
        if unsuitable_shoes and include_shoes:
            reasons = [WET_SHOES_REASON, *reasons][:3]
        if include_shoes and not shoe_pool:
            missing = _missing_shoes_reason(wardrobe or clothes, occasion_type)
            reasons = [missing, *reasons][:3]
        if prefs.hijab and not scarves:
            reasons = [NO_SCARF_REASON, *reasons][:3]
        suggestions.append(
            Suggestion(
                items=outfit,
                score=score,
                color_score=color,
                pattern_score=pattern_score,
                occasion_score=occasion_fit,
                reasons=reasons,
            )
        )

    suggestions.sort(key=lambda s: s.score, reverse=True)
    # offset: "Başka öneriler" sayfası. Çeşitlilik seçimi tüm pencere
    # üzerinde yapılır, sonra sayfa kesilir; böylece sayfalar örtüşmez.
    picked = _diversify(suggestions, limit + offset)[offset:]
    # Çeşitlilik seçimi sırayı biraz karıştırabilir; sayfa içinde puan
    # sırasıyla gösterilir.
    picked.sort(key=lambda s: s.score, reverse=True)
    return picked


# Çeşitlilik: aynı parça birden çok öneride tekrar edince etkin skor düşer.
# Gövde parçaları (üst/alt/tek parça) için ceza büyük, ayakkabı ve dış
# giyim için küçüktür; böylece ilk 5 öneri aynı tişörtün 5 farklı
# pantolonla eşleşmesinden oluşmaz. Döndürülen skorlar değişmez.
REPEAT_PENALTY_BODY = 0.12
REPEAT_PENALTY_EXTRA = 0.03


def _diversify(suggestions: list[Suggestion], limit: int) -> list[Suggestion]:
    remaining = list(suggestions)
    picked: list[Suggestion] = []
    used: dict[int, int] = {}

    def penalty(s: Suggestion) -> float:
        total = 0.0
        for item in s.items:
            count = used.get(id(item), 0)
            if count:
                body = group_of_item(item) in ("ust", "alt", "elbise")
                total += count * (REPEAT_PENALTY_BODY if body else REPEAT_PENALTY_EXTRA)
        return total

    while remaining and len(picked) < limit:
        best_index = max(
            range(len(remaining)),
            key=lambda i: (remaining[i].score - penalty(remaining[i]), -i),
        )
        best = remaining.pop(best_index)
        picked.append(best)
        for item in best.items:
            used[id(item)] = used.get(id(item), 0) + 1
    return picked
