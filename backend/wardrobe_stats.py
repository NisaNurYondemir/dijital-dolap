"""Dolap istatistikleri ve elden çıkarma (bağış) önerileri: saf mantık.

Router veritabanından ItemStat listesi kurar; buradaki fonksiyonlar
veritabanından bağımsızdır ve testlerde doğrudan çağrılır.
"""
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Optional

from seasons import SEASONS, parse_seasons
from taxonomy import label_of

UNWORN_WARNING_DAYS = 90        # "3 aydır giymedin" uyarısı
DONATE_AFTER_DAYS = 180         # tüm mevsim parçalar: 6 ay giyilmedi
DONATE_SEASONAL_AFTER_DAYS = 365  # mevsimlik parçalar: bir yıl (bir sezon kaçtı)
LOW_RATING_MAX = 2.0            # bu puanın altı: "giyince memnun kalmadın"
LOW_RATING_MIN_WEARS = 2
DUPLICATE_MIN = 3               # aynı tür + aynı renkten en az bu kadar parça
SNOOZE_DAYS = 90                # "Tutuyorum" denince öneri bu kadar susar

REMOVE_REASONS = {
    "bagis": "Bağışladım",
    "satis": "Sattım",
    "geri_donusum": "Geri dönüşüme verdim",
}


@dataclass
class ItemStat:
    id: int
    category: str
    color_name: Optional[str] = None
    hue: Optional[float] = None
    saturation: Optional[float] = None
    lightness: Optional[float] = None
    image_path: Optional[str] = None
    season: Optional[str] = "tum"
    created_at: Optional[datetime] = None
    wear_count: int = 0
    last_worn: Optional[datetime] = None
    avg_rating: Optional[float] = None
    snoozed_until: Optional[datetime] = None


def _aware(value: Optional[datetime]) -> Optional[datetime]:
    if value is None:
        return None
    return value if value.tzinfo else value.replace(tzinfo=timezone.utc)


def days_since(value: Optional[datetime], now: datetime) -> Optional[int]:
    value = _aware(value)
    if value is None:
        return None
    return max((_aware(now) - value).days, 0)


def idle_days(item: ItemStat, now: datetime) -> Optional[int]:
    """Son giyimden (hiç giyilmediyse dolaba eklendiğinden) bu yana gün."""
    if item.last_worn is not None:
        return days_since(item.last_worn, now)
    return days_since(item.created_at, now)


def color_hsl(item: ItemStat) -> str:
    h = int(item.hue) if item.hue is not None else 210
    return f"hsl({h},{int(item.saturation or 0)}%,{int(item.lightness or 70)}%)"


def tr_lower(text: str) -> str:
    """Türkçe küçük harf ("İ" -> "i", "I" -> "ı")."""
    return text.replace("İ", "i").replace("I", "ı").lower()


def months_text(days: int) -> str:
    """90 -> "3 aydır", 400 -> "1 yıldır", 20 -> "20 gündür"."""
    if days >= 365:
        return f"{days // 365} yıldır"
    if days >= 30:
        return f"{days // 30} aydır"
    return f"{days} gündür"


# ---- İstatistikler -------------------------------------------------------

def least_worn(items: list[ItemStat], exclude: set[int], limit: int = 5) -> list[ItemStat]:
    """En az giyilenler: en az bir kez giyilmiş, en düşük sayılı parçalar.

    Hiç giyilmeyenler ayrı listede gösterildiği için burada yoktur.
    """
    worn = [i for i in items if i.wear_count > 0 and i.id not in exclude]
    far_past = datetime(1970, 1, 1, tzinfo=timezone.utc)
    worn.sort(key=lambda i: (i.wear_count, _aware(i.last_worn) or far_past))
    return worn[:limit]


def color_distribution(items: list[ItemStat], limit: int = 8) -> list[dict]:
    """Renk adına göre parça sayıları (en kalabalık renk önce).

    limit'i aşan renkler "Diğer" altında toplanır.
    """
    groups: dict[str, list[ItemStat]] = {}
    for item in items:
        name = (item.color_name or "").strip() or "Belirsiz"
        groups.setdefault(name, []).append(item)
    total = len(items) or 1
    rows = sorted(groups.items(), key=lambda kv: (-len(kv[1]), kv[0]))
    out = [
        {
            "name": name,
            "count": len(members),
            "share": round(len(members) / total, 3),
            "color": color_hsl(members[0]),
        }
        for name, members in rows[:limit]
    ]
    rest = rows[limit:]
    if rest:
        count = sum(len(m) for _, m in rest)
        out.append({
            "name": "Diğer",
            "count": count,
            "share": round(count / total, 3),
            "color": "hsl(0,0%,80%)",
        })
    return out


def long_unworn(
    items: list[ItemStat], now: datetime, days: int = UNWORN_WARNING_DAYS,
) -> list[dict]:
    """"3 aydır giymedin" listesi: en uzun süredir duranlar önce."""
    out = []
    for item in items:
        idle = idle_days(item, now)
        if idle is None or idle < days:
            continue
        never = item.last_worn is None
        out.append({
            "id": item.id,
            "category": item.category,
            "color_name": item.color_name,
            "color": color_hsl(item),
            "image_path": item.image_path,
            "days": idle,
            "never_worn": never,
            "message": (
                f"Dolabında {months_text(idle)} duruyor, hiç giymedin"
                if never else f"{months_text(idle)} giymedin"
            ),
        })
    out.sort(key=lambda d: -d["days"])
    return out


def active_share(items: list[ItemStat], now: datetime,
                 days: int = UNWORN_WARNING_DAYS) -> Optional[float]:
    """Son `days` günde en az bir kez giyilen parçaların oranı."""
    if not items:
        return None
    active = sum(
        1 for i in items
        if i.last_worn is not None and days_since(i.last_worn, now) < days
    )
    return round(active / len(items), 3)


# ---- Elden çıkarma önerisi ------------------------------------------------

def _is_seasonal(item: ItemStat) -> bool:
    return parse_seasons(item.season) != set(SEASONS)


def declutter_candidates(items: list[ItemStat], now: datetime) -> list[dict]:
    """Bağış/elden çıkarma önerileri, en güçlü aday önce.

    Kurallar (biri yeterli):
    - Tüm mevsim parça 6 aydır, mevsimlik parça 1 yıldır giyilmedi
      (dolaba eklenme tarihi de sayılır: yeni eklenen parça önerilmez).
    - En az 2 kez giyildi ama ortalama puanı 2 ve altı.
    - Aynı tür ve renkten 3+ parça var, bu en az giyileni ve 3 aydır
      giyilmedi.
    "Tutuyorum" denen parça SNOOZE_DAYS boyunca önerilmez.
    """
    now = _aware(now)
    groups: dict[tuple[str, str], list[ItemStat]] = {}
    for item in items:
        if item.color_name:
            groups.setdefault((item.category, item.color_name.lower()), []).append(item)

    duplicate_of: dict[int, int] = {}
    for members in groups.values():
        if len(members) < DUPLICATE_MIN:
            continue
        far_past = datetime(1970, 1, 1, tzinfo=timezone.utc)
        weakest = min(members, key=lambda i: (i.wear_count, _aware(i.last_worn) or far_past))
        duplicate_of[weakest.id] = len(members) - 1

    out = []
    for item in items:
        snooze = _aware(item.snoozed_until)
        if snooze is not None and snooze > now:
            continue
        idle = idle_days(item, now)
        if idle is None:
            continue
        reasons: list[str] = []
        score = 0.0
        limit = DONATE_SEASONAL_AFTER_DAYS if _is_seasonal(item) else DONATE_AFTER_DAYS
        if idle >= limit:
            if item.last_worn is None:
                reasons.append(f"Dolabında {months_text(idle)} duruyor ve hiç giymedin")
            elif _is_seasonal(item):
                reasons.append(f"{months_text(idle)} giymedin; bir sezonu daha kaçırdı")
            else:
                reasons.append(f"{months_text(idle)} giymedin")
            score += idle / limit
        if (
            item.avg_rating is not None
            and item.wear_count >= LOW_RATING_MIN_WEARS
            and item.avg_rating <= LOW_RATING_MAX
            and idle >= 30
        ):
            reasons.append(
                f"Giydiğinde ortalama {item.avg_rating:.1f} puan verdin; pek sevmemişsin"
            )
            score += 0.8
        if item.id in duplicate_of and idle >= UNWORN_WARNING_DAYS:
            others = duplicate_of[item.id]
            reasons.append(
                f"Aynı renkte {others} {tr_lower(label_of(item.category))} daha var; "
                "en az bunu giyiyorsun"
            )
            score += 0.6
        if not reasons:
            continue
        out.append({
            "id": item.id,
            "category": item.category,
            "color_name": item.color_name,
            "color": color_hsl(item),
            "image_path": item.image_path,
            "days": idle,
            "wear_count": item.wear_count,
            "reasons": reasons,
            "score": round(score, 3),
        })
    out.sort(key=lambda d: -d["score"])
    return out


def removal_summary(reasons: list[Optional[str]]) -> dict:
    """Bağışlanan/satılan/geri dönüştürülen parça sayıları."""
    counts = {key: 0 for key in REMOVE_REASONS}
    for reason in reasons:
        if reason in counts:
            counts[reason] += 1
    total = sum(counts.values())
    if total:
        message = (
            f"Şimdiye kadar {total} parçaya ikinci bir hayat verdin. "
            "Kullanılmayan bir kıyafeti başkasına ulaştırmak, yenisinin "
            "üretimine harcanacak suyu ve enerjiyi korur."
        )
    else:
        message = (
            "Giymediğin parçaları bağışlamak ya da satmak, onları dolapta "
            "bekletmekten daha sürdürülebilir: kıyafet ikinci bir hayat bulur, "
            "yenisinin üretimine gerek kalmaz."
        )
    return {"counts": counts, "total": total, "message": message}
