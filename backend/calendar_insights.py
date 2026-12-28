"""Takvim olaylarından hazırlık uyarıları (veritabanından bağımsız).

Olay bağlamcı değil davranış ağırlıklıdır: olay yakınlaştıkça (30 gün
penceresi) kullanıcının dolabındaki "temiz, uygunda" parçalar soyut bir
hazırlık sinyali üretir ve Türkçe ipucu döner.
"""
import random
from dataclasses import dataclass
import os
from datetime import date, datetime, timezone
from typing import Optional
from zoneinfo import ZoneInfo

from suggestion import suggest_outfits


# Kullanıcıların saat dilimi: "yarın" ve "bugün" bu takvime göre hesaplanır.
LOCAL_TZ = ZoneInfo(os.getenv("APP_TIMEZONE") or "Europe/Istanbul")


def local_day(value: datetime) -> date:
    """Anın kullanıcının takvimindeki günü (saat dilimi yoksa UTC sayılır).

    Türkiye'de gece 01.00, UTC'de bir önceki gündür; gün UTC'ye göre
    alınsaydı gece eklenen etkinlik bir gün önce görünürdü.
    """
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(LOCAL_TZ).date()


def calendar_days(event_date: datetime, now: datetime) -> int:
    """Bugünden etkinlik gününe kaç takvim günü var (saat farkı sayılmaz).

    Yarın 18.00'deki etkinlik, şu an saat 20.00 olsa da 1 gün sonradır;
    yalnızca saat farkına bakılsaydı 22 saat = 0 gün ("bugün") çıkardı.
    """
    if event_date.tzinfo is None or now.tzinfo is None:
        return (event_date.date() - now.date()).days
    return (event_date.astimezone(LOCAL_TZ).date() - now.astimezone(LOCAL_TZ).date()).days


def days_phrase(days: int) -> str:
    """Etkinliğe kalan süre: 0 -> "bugün", 1 -> "yarın", aksi hâlde "N gün sonra"."""
    if days <= 0:
        return "bugün"
    if days == 1:
        return "yarın"
    return f"{days} gün sonra"

FORMAL_KINDS = {
    "dugun",
    "nisan",
    "kina",
    "nikah",
    "mezuniyet",
    "ozel_gun",
    "ozel gun",
    "kiyafet gerektirir",
}

WARNING_DAYS = 30


@dataclass
class EventInsight:
    event_id: int
    title: str
    kind: str
    event_date: datetime
    days_left: int
    ready: bool
    message: str


def _clean(items) -> list:
    """Yalnız giyilebilir (temiz, ütüsü hazır) parçalar."""
    return [i for i in items if getattr(i, "is_wearable", False)]


def _has_formal_set(clothes) -> bool:
    """Temiz parçalardan resmi etkinlik kurallarına uyan bir kombin çıkıyor mu?

    Öneri motoru "formal" etkinlik tipiyle çalıştırılır: eşofman/şort gibi
    parçalar elenir ve en az bir resmi parça (gömlek, elbise, takım elbise,
    blazer ...) aranır. Ayakkabı şartı aranmaz.
    """
    return bool(
        suggest_outfits(
            clothes, limit=1, include_shoes=False, occasion_type="formal",
            rng=random.Random(0),
        )
    )


def event_insights(
    events,
    clothes,
    now: datetime,
    saved_occasion_ids: Optional[set[int]] = None,
    window_days: int = WARNING_DAYS,
    reserved_event_ids: Optional[set[int]] = None,
) -> list[EventInsight]:
    """Yaklaşan olaylar için hazırlık ipuçları üretir.

    - Geçmiş ve `window_days` ötesindeki olaylar atlanır.
    - Formal türler (düğün/nişan/kına/...) temiz dolap setleri ister;
      diğer türlerde zamanı hatırlatmak yeterli sayılır.
    """
    saved_occasion_ids = saved_occasion_ids or set()
    reserved_event_ids = reserved_event_ids or set()
    clean = _clean(clothes)
    formal_ready: Optional[bool] = None   # gerekirse bir kez hesaplanır

    insights: list[EventInsight] = []
    for event in sorted(events, key=lambda e: e.event_date):
        delta = event.event_date - now
        days = calendar_days(event.event_date, now)
        if delta.total_seconds() < 0 or days > window_days:
            continue

        kind = getattr(event, "kind", "genel")
        is_formal = kind in FORMAL_KINDS
        has_linked_outfit = (
            event.occasion_group_id is not None
            and event.occasion_group_id in saved_occasion_ids
        )

        if kind == "haftalik_plan":
            ready = True
            message = f"{event.title} {days_phrase(days)}: haftalık planındaki kombin hazır."
        elif getattr(event, "id", 0) in reserved_event_ids:
            ready = True
            message = f"{event.title} {days_phrase(days)}: bu etkinlik için ayırdığın kombin hazır."
        elif has_linked_outfit:
            ready = True
            message = f"{event.title} {days_phrase(days)}: bu amaç için kaydedilmiş bir kombin var."
        elif is_formal:
            if formal_ready is None:
                formal_ready = _has_formal_set(clean)
            ready = formal_ready
            message = (
                f"{event.title} {days_phrase(days)}: dolabında temiz özel gün parçaları var."
                if ready
                else f"{event.title} {days_phrase(days)}: temiz özel gün kombinleri eksik; önerileri şimdi kontrol et."
            )
        else:
            ready = True
            message = f"{event.title} {days_phrase(days)}: kıyafet hazırlığı için ipuçlarını gösterebilirsin."

        insights.append(
            EventInsight(
                event_id=getattr(event, "id", 0),
                title=event.title,
                kind=kind,
                event_date=event.event_date,
                days_left=max(days, 0),
                ready=ready,
                message=message,
            )
        )
    return insights
