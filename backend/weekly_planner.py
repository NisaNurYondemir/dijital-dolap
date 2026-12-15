""""Bu hafta ne giysem?": 7 günlük kişisel kombin planı.

Kullanıcı haftanın her günü için etkinliklerini girer (okul, iş, arkadaş
buluşması...). Bir günde birden fazla etkinlik varsa iki seçenek vardır:

- tek kombin: o günün TÜM etkinliklerine uyan tek bir kombin aranır
  (örn. okul + arkadaş buluşması),
- ayrı kombinler: her etkinlik için ayrı kombin önerilir
  (örn. okul + romantik buluşma).

Etkinliği olmayan günlere günlük bir kombin önerilir. Her öneri o günün
hava tahminine, kullanıcının giyim geçmişine (puanlar, birlikte giydiği
ikililer, o amaçla giydiği parçalar) ve tarz profiline göre sıralanır;
hafta içinde aynı üst/alt parçaların tekrarı mümkün olduğunca önlenir.
Her yuva için seçilen kombinin yanında "alternatifler" de döner.

Plan bittikten sonra "+1 öneri": hiç giyilmemiş bir parça (yoksa en az
LONG_UNWORN_DAYS gündür giyilmemiş, haftanın mevsimine uyan bir parça)
planın en uygun gününe yerleştirilerek ayrıca önerilir. Böyle bir parça
yoksa +1 öneri yapılmaz.

Veritabanından bağımsızdır; router DB'den girdileri hazırlar.
"""
import random
from dataclasses import dataclass, field
from datetime import date, datetime, timezone
from typing import Callable, Optional, Sequence

from occasion_rules import is_blocked, occasion_label, outfit_occasion_fit
from seasons import season_matches
from suggestion import (
    ItemHistory,
    PairHistory,
    Suggestion,
    WeatherContext,
    group_of_item,
    suggest_outfits,
)
from taxonomy import label_of
from try_item import _pool_for
from weather import DayForecast
from weather_rules import COLD_MAX_C
from week import season_of_month

# Son giyimden bu kadar gün geçmişse parça "uzun süredir giyilmedi" sayılır.
# İki hafta çok kısa (normal rotasyon); 45 gün yaklaşık bir buçuk ay ve
# mevsim içinde unutulmuş parçayı yakalar.
LONG_UNWORN_DAYS = 45

# +1 öneride bu puanın altındaki kombinler önerilmez (zorlama olmasın).
BONUS_MIN_SCORE = 0.45

ALTERNATIVE_COUNT = 5
CANDIDATES_PER_SLOT = 20   # tekrar etmeyen kombin bulmak için geniş havuz

BODY_GROUPS = ("ust", "alt", "elbise")
BONUS_GROUPS = ("ust", "alt", "elbise", "dis", "ayakkabi")

WEEKDAYS_TR = (
    "Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar",
)

# Birden fazla etkinliğe tek kombin aranırken öncelikli (en seçici) tip.
TYPE_PRIORITY = ("formal", "work", "romantic", "sport", "casual")

DAILY_TITLE = "Günlük"


@dataclass
class PlanEvent:
    title: str
    occasion_type: Optional[str] = None
    occasion_group_id: Optional[int] = None
    event_id: Optional[int] = None      # takvimde zaten varsa


@dataclass
class DayRequest:
    day: date
    events: list[PlanEvent] = field(default_factory=list)
    single_outfit: bool = True


@dataclass
class SlotPlan:
    key: str                        # "2026-12-15#0"
    day: date
    events: list[PlanEvent]
    occasion_types: list[str]
    combined: bool                  # birden fazla etkinliğe tek kombin
    options: list[Suggestion]       # [0] seçilen, devamı alternatifler
    note: Optional[str] = None      # "tüm etkinliklere uyan kombin çıkmadı" vb.

    @property
    def title(self) -> str:
        if not self.events:
            return DAILY_TITLE
        return " + ".join(e.title for e in self.events)


@dataclass
class DayPlan:
    day: date
    weather_headline: Optional[str]
    slots: list[SlotPlan]

    @property
    def weekday(self) -> str:
        return WEEKDAYS_TR[self.day.weekday()]


@dataclass
class BonusPlan:
    item: object
    never_worn: bool
    days_since: Optional[int]
    slot_key: str
    day: date
    slot_title: str
    option: Suggestion
    message: str


@dataclass
class WeekPlanResult:
    days: list[DayPlan]
    bonus: Optional[BonusPlan]
    season: str


# --------------------------------------------------------------------------
# Yardımcılar
# --------------------------------------------------------------------------

def season_for_day(day: Optional[DayForecast], fallback: date) -> str:
    """Günlük tahminin ortalama sıcaklığından mevsim; tahmin yoksa aydan."""
    if day is None:
        return season_of_month(fallback.month)
    mean = (day.min_c + day.max_c) / 2
    if mean >= 26:
        return "yaz"
    if mean >= 18:
        return "ilkbahar"
    if mean >= 7:
        return "sonbahar"
    return "kis"


def week_season(days: Sequence[date], forecast: dict[str, DayForecast]) -> str:
    """Haftanın genel mevsimi (+1 öneride parçanın mevsime uyması için)."""
    temps = [
        (f.min_c + f.max_c) / 2
        for d in days
        if (f := forecast.get(d.isoformat())) is not None
    ]
    if not temps:
        return season_of_month(days[0].month) if days else "kis"
    mean = sum(temps) / len(temps)
    fake = DayForecast(date="", max_c=mean, min_c=mean, code=0, description="")
    return season_for_day(fake, days[0])


def weather_for_day(
    day: Optional[DayForecast],
    thermal_bias: Optional[float] = None,
) -> Optional[WeatherContext]:
    if day is None:
        return None
    chilly = thermal_bias is not None and thermal_bias <= -0.5
    shift = 3.0 if chilly else 0.0
    return WeatherContext(
        headline=day.headline(),
        needs_outerwear=day.needs_outerwear or (chilly and day.min_c < 16),
        rainy=day.is_rainy_snowy,
        snowy=day.is_snowy,
        cold=day.min_c < COLD_MAX_C + shift,
    )


def primary_type(types: Sequence[Optional[str]]) -> Optional[str]:
    present = [t for t in types if t]
    for t in TYPE_PRIORITY:
        if t in present:
            return t
    return present[0] if present else None


def _body_ids(items) -> set[int]:
    return {i.id for i in items if group_of_item(i) in BODY_GROUPS}


def _clean_reasons(reasons: list[str], extra: Optional[list[str]] = None) -> list[str]:
    """Plan kartında hava ayrıca gösterildiği için "Bugün hava" nedeni çıkar."""
    out = [r for r in reasons if not r.startswith("Bugün hava")]
    for r in extra or []:
        if r not in out:
            out.insert(0, r)
    return out[:3]


def _with_reasons(s: Suggestion, reasons: list[str], score: Optional[float] = None) -> Suggestion:
    return Suggestion(
        items=s.items,
        score=s.score if score is None else score,
        color_score=s.color_score,
        pattern_score=s.pattern_score,
        occasion_score=s.occasion_score,
        reasons=reasons,
    )


SignalsFn = Callable[[Optional[int]], tuple[Optional[dict], Optional[dict], Optional[str]]]


# --------------------------------------------------------------------------
# Yuva önerileri
# --------------------------------------------------------------------------

def _slot_candidates(
    clothes: Sequence,
    types: list[Optional[str]],
    weather: Optional[WeatherContext],
    season: Optional[str],
    history: Optional[dict[int, ItemHistory]],
    pairs: Optional[dict[tuple[int, int], PairHistory]],
    occasion_name: Optional[str],
    style,
    rng_seed: str,
    now: datetime,
    combined_label: Optional[str] = None,
) -> tuple[list[Suggestion], Optional[str]]:
    """Bir yuva (gün/etkinlik) için puana göre sıralı kombin adayları.

    Birden fazla etkinlik tipi varsa her tipte engellenen parçalar baştan
    çıkarılır ve kombinin her tipe uygunluğunun en düşüğü skora yansır.
    Hiç aday kalmazsa öncelikli tipe göre önerilir ve not döner.
    """
    real_types = [t for t in dict.fromkeys(types) if t]
    main = primary_type(real_types)
    outerwear = bool(weather and weather.needs_outerwear)

    def run(pool, season_value, occasion_type):
        return suggest_outfits(
            pool,
            season=season_value,
            limit=CANDIDATES_PER_SLOT,
            include_shoes=True,
            include_outerwear=outerwear,
            rng=random.Random(rng_seed),
            history=history or None,
            pair_history=pairs or None,
            occasion_name=occasion_name,
            occasion_type=occasion_type,
            now=now,
            weather=weather,
            style=style,
        )

    def run_with_fallback(pool, occasion_type):
        results = run(pool, season, occasion_type)
        if not results and season is not None:
            # Mevsim filtresi dolabı boşalttıysa mevsimsiz dene.
            results = run(pool, None, occasion_type)
        return results

    note = None
    if len(real_types) > 1:
        pool = [
            c for c in clothes
            if not any(is_blocked(c.category, t) for t in real_types)
        ]
        results = run_with_fallback(pool, main)
        rescored = []
        for s in results:
            fits = [outfit_occasion_fit(s.items, t) for t in real_types]
            if min(fits) <= 0:
                continue
            main_fit = max(outfit_occasion_fit(s.items, main), 1e-6)
            factor = min(1.0, min(fits) / main_fit)
            labels = combined_label or " ve ".join(occasion_label(t) for t in real_types)
            rescored.append(_with_reasons(
                s,
                _clean_reasons(s.reasons, [f"{labels} için tek kombin"]),
                score=s.score * (0.75 + 0.25 * factor),
            ))
        rescored.sort(key=lambda s: s.score, reverse=True)
        if rescored:
            return rescored, None
        note = (
            "Tüm etkinliklere uyan tek kombin çıkmadı; "
            f"{occasion_label(main)} için seçildi"
        )
    results = run_with_fallback(list(clothes), main)
    extra = [f"{combined_label} için tek kombin"] if combined_label and not note else []
    return [_with_reasons(s, _clean_reasons(s.reasons, extra)) for s in results], note


# Haftada daha önce seçilmiş her gövde parçası için efektif skordan düşülen
# pay. Tek parça (elbise) üst+alt yerine geçtiği için iki kat sayılır.
REPEAT_PENALTY = 0.15


def _repeat_cost(items, used_counts: dict[int, int]) -> float:
    cost = 0.0
    for item in items:
        if group_of_item(item) not in BODY_GROUPS:
            continue
        weight = 2 if group_of_item(item) == "elbise" else 1
        cost += weight * used_counts.get(item.id, 0)
    return cost


def _pick(
    options: list[Suggestion],
    used_counts: dict[int, int],
    used_today: set[int] = frozenset(),
) -> list[Suggestion]:
    """Hafta içinde az tekrar eden, yüksek puanlı adayı başa alır.

    Aynı günün başka etkinliği için seçilen parçalar kesinlikle önce
    gelir (aynı gün iki ayrı kombin istendiyse aynı kombin seçilmez).
    Diğer günlerde tekrar eden her gövde parçası efektif puanı düşürür.
    """
    if not options:
        return options
    best_index = min(
        range(len(options)),
        key=lambda i: (
            len(_body_ids(options[i].items) & used_today),
            -(options[i].score
              - REPEAT_PENALTY * _repeat_cost(options[i].items, used_counts)),
            i,
        ),
    )
    chosen = options[best_index]
    rest = [o for i, o in enumerate(options) if i != best_index]
    return [chosen] + rest[:ALTERNATIVE_COUNT]


def _slots_of(req: DayRequest) -> list[tuple[list[PlanEvent], bool]]:
    """Günün yuvaları: [(etkinlikler, tek kombin mi)]."""
    if not req.events:
        return [([], False)]
    if len(req.events) == 1 or req.single_outfit:
        return [(list(req.events), len(req.events) > 1)]
    return [([e], False) for e in req.events]


def build_weekly_plan(
    days: Sequence[DayRequest],
    clothes: Sequence,
    now: datetime,
    forecast: Optional[dict[str, DayForecast]] = None,
    signals: Optional[SignalsFn] = None,
    style=None,
    thermal_bias: Optional[float] = None,
    global_history: Optional[dict[int, ItemHistory]] = None,
    seed: str = "plan",
    avoid_body_sets: Sequence[frozenset] = (),
) -> WeekPlanResult:
    """Haftalık planı kurar.

    signals(occasion_group_id) -> (history, pair_history, occasion_name):
    kullanıcının o amaca özgü geçmiş sinyalleri. None ise sinyalsiz.
    avoid_body_sets: başka etkinliklere ayrılmış kombinlerin gövde
    parçaları; bunlarla eşleşen adaylar sona alınır.
    """
    forecast = forecast or {}
    wearable = [c for c in clothes if getattr(c, "is_wearable", True)]
    used_counts: dict[int, int] = {}
    day_plans: list[DayPlan] = []

    for req in sorted(days, key=lambda d: d.day):
        day_fc = forecast.get(req.day.isoformat())
        weather = weather_for_day(day_fc, thermal_bias)
        season = season_for_day(day_fc, req.day)
        slots: list[SlotPlan] = []
        used_today: set[int] = set()
        for index, (events, combined) in enumerate(_slots_of(req)):
            types = [e.occasion_type for e in events] or ["casual"]
            main = primary_type(types)
            group_id = next(
                (e.occasion_group_id for e in events
                 if e.occasion_group_id is not None and e.occasion_type == main),
                next((e.occasion_group_id for e in events
                      if e.occasion_group_id is not None), None),
            )
            history, pairs, occasion_name = (
                signals(group_id) if signals else (None, None, None)
            )
            options, note = _slot_candidates(
                wearable, types, weather, season, history, pairs,
                occasion_name, style,
                rng_seed=f"{seed}-{req.day.isoformat()}-{index}", now=now,
                combined_label=" ve ".join(e.title for e in events) if combined else None,
            )
            if avoid_body_sets:
                free = [o for o in options
                        if not any(b and b <= _body_ids(o.items) for b in avoid_body_sets)]
                options = free + [o for o in options if o not in free]
            options = _pick(options, used_counts, used_today)
            if options:
                for item_id in _body_ids(options[0].items):
                    used_counts[item_id] = used_counts.get(item_id, 0) + 1
                used_today |= _body_ids(options[0].items)
            slots.append(SlotPlan(
                key=f"{req.day.isoformat()}#{index}",
                day=req.day,
                events=events,
                occasion_types=[t for t in types if t],
                combined=combined,
                options=options,
                note=note,
            ))
        day_plans.append(DayPlan(
            day=req.day,
            weather_headline=day_fc.headline() if day_fc else None,
            slots=slots,
        ))

    season_all = week_season([d.day for d in day_plans], forecast)
    bonus = build_bonus(
        day_plans, wearable, now, forecast,
        history=global_history, style=style, thermal_bias=thermal_bias,
        season=season_all,
    )
    return WeekPlanResult(days=day_plans, bonus=bonus, season=season_all)


# --------------------------------------------------------------------------
# +1 öneri
# --------------------------------------------------------------------------

def _days_since(when: Optional[datetime], now: datetime) -> Optional[int]:
    if when is None:
        return None
    if when.tzinfo is None:
        when = when.replace(tzinfo=timezone.utc)
    return max(0, (now - when).days)


def forgotten_items(
    clothes: Sequence,
    history: Optional[dict[int, ItemHistory]],
    now: datetime,
    season: str,
    exclude_ids: set[int] = frozenset(),
    limit: int = 4,
) -> list[tuple[object, bool, Optional[int]]]:
    """+1 öneri adayları: [(parça, hiç giyilmedi mi, kaç gündür)].

    Önce hiç giyilmemiş parçalar; hiç yoksa en az LONG_UNWORN_DAYS gündür
    giyilmemiş olanlar (en eski önce). Parça haftanın mevsimine uymalı.
    """
    history = history or {}
    never, old = [], []
    for item in clothes:
        if item.id in exclude_ids or group_of_item(item) not in BONUS_GROUPS:
            continue
        if not getattr(item, "is_wearable", True):
            continue
        if not season_matches(getattr(item, "season", None), season):
            continue
        h = history.get(item.id)
        if h is None or not h.wear_count or h.last_worn is None:
            never.append((item, True, None))
            continue
        days = _days_since(h.last_worn, now)
        if days is not None and days >= LONG_UNWORN_DAYS:
            old.append((item, False, days))
    # Gövde parçaları önce: "hiç giymediğin pantolon" ayakkabıdan daha
    # belirgin bir öneri.
    never.sort(key=lambda t: (group_of_item(t[0]) not in BODY_GROUPS, t[0].id))
    old.sort(key=lambda t: -(t[2] or 0))
    return (never or old)[:limit]


def _describe(item) -> str:
    label = label_of(getattr(item, "category", "") or "").lower()
    color = (getattr(item, "color_name", None) or "").strip()
    return f"{color} {label}".strip()


def build_bonus(
    day_plans: list[DayPlan],
    clothes: Sequence,
    now: datetime,
    forecast: dict[str, DayForecast],
    history: Optional[dict[int, ItemHistory]] = None,
    style=None,
    thermal_bias: Optional[float] = None,
    season: Optional[str] = None,
) -> Optional[BonusPlan]:
    slots = [s for d in day_plans for s in d.slots]
    if not slots:
        return None
    planned = {i.id for s in slots if s.options for i in s.options[0].items}
    season = season or week_season([d.day for d in day_plans], forecast)
    candidates = forgotten_items(clothes, history, now, season, exclude_ids=planned)
    if not candidates:
        return None

    best: Optional[tuple[float, tuple, SlotPlan, Suggestion]] = None
    for cand in candidates:
        item = cand[0]
        pool, with_outer = _pool_for(item, clothes)
        for slot in slots:
            main = primary_type(slot.occasion_types or ["casual"])
            if is_blocked(item.category, main):
                continue
            day_fc = forecast.get(slot.day.isoformat())
            weather = weather_for_day(day_fc, thermal_bias)
            results = suggest_outfits(
                pool,
                season=season_for_day(day_fc, slot.day),
                limit=1,
                include_shoes=True,
                include_outerwear=with_outer or bool(weather and weather.needs_outerwear),
                rng=random.Random(f"bonus-{item.id}-{slot.key}"),
                occasion_type=main,
                now=now,
                weather=weather,
                style=style,
            )
            results = [r for r in results if any(i is item for i in r.items)]
            if not results:
                continue
            top = results[0]
            # Hiç giyilmemiş parça her zaman uzun süredir giyilmeyenden önce.
            rank = (1 if cand[1] else 0, top.score)
            if best is None or rank > best[0]:
                best = (rank, cand, slot, top)
    if best is None or best[3].score < BONUS_MIN_SCORE:
        return None

    _, (item, never_worn, days), slot, option = best
    day_name = WEEKDAYS_TR[slot.day.weekday()]
    what = _describe(item)
    lead = "Hiç giymediğin" if never_worn else f"{days} gündür giymediğin"
    target = f"{slot.title} için" if slot.events else "günlük kombininde"
    message = (f"{lead} {what} için bir önerim var: "
               f"{day_name} {target} çok yakışacak!")
    reasons = _clean_reasons(option.reasons, [
        "Hiç giyilmemiş parça" if never_worn else f"{days} gündür giyilmedi",
    ])
    return BonusPlan(
        item=item,
        never_worn=never_worn,
        days_since=days,
        slot_key=slot.key,
        day=slot.day,
        slot_title=slot.title,
        option=_with_reasons(option, reasons),
        message=message,
    )
