"""Etkinlik için ayrılmış kombinler.

Kullanıcı ileri tarihli bir etkinlik (düğün, mülakat...) için bir kombini
ayırabilir. Ayrılan kombin:
- giyilmek istendiğinde "bu kombin şu etkinlik için ayrıldı" uyarısı verir,
- günlük önerilerde en sona alınır ve nedenine bu bilgi yazılır.

Eşleşme gövde parçalarına (üst/alt/tek parça) bakar: aynı gömlek ve pantolon
farklı ayakkabıyla giyilse bile o kombin "harcanmış" sayılır. Etkinlik günü
gelince (ya da geçince) ayırma uyarı üretmez; o gün giymek zaten amaçtır.
"""
from dataclasses import dataclass
from datetime import date, datetime, timezone
from typing import Iterable, Optional

from suggestion import group_of_item

BODY_GROUPS = {"ust", "alt", "elbise"}

MONTHS_TR = [
    "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
    "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık",
]


@dataclass(frozen=True)
class Reservation:
    outfit_id: int
    outfit_name: Optional[str]
    event_id: int
    event_title: str
    event_date: datetime
    body_ids: frozenset
    all_ids: frozenset

    @property
    def date_label(self) -> str:
        d = self.event_date
        return f"{d.day} {MONTHS_TR[d.month - 1]}"

    @property
    def message(self) -> str:
        return f"{self.event_title} ({self.date_label}) için ayrıldı"


def _as_date(value: datetime) -> date:
    if value.tzinfo is not None:
        value = value.astimezone(timezone.utc)
    return value.date()


def is_upcoming(event_date: Optional[datetime], today: Optional[date] = None) -> bool:
    """Etkinlik bugünden sonra mı? (Bugünkü etkinlik için uyarı yok.)"""
    if event_date is None:
        return False
    today = today or datetime.now(timezone.utc).date()
    return _as_date(event_date) > today


def is_shown(event_date: Optional[datetime], today: Optional[date] = None) -> bool:
    """Ayırma bilgisi kombinde gösterilsin mi? (Etkinlik günü dahil.)"""
    if event_date is None:
        return False
    today = today or datetime.now(timezone.utc).date()
    return _as_date(event_date) >= today


def build_reservations(outfits: Iterable, today: Optional[date] = None) -> list[Reservation]:
    """Kaydedilmiş kombinlerden etkin (ileri tarihli) ayırmaları çıkarır."""
    out = []
    for outfit in outfits:
        event = getattr(outfit, "reserved_event", None)
        if event is None or not is_upcoming(event.event_date, today):
            continue
        clothes = list(outfit.clothes)
        body = frozenset(c.id for c in clothes if group_of_item(c) in BODY_GROUPS)
        out.append(Reservation(
            outfit_id=outfit.id,
            outfit_name=outfit.name,
            event_id=event.id,
            event_title=event.title,
            event_date=event.event_date,
            body_ids=body or frozenset(c.id for c in clothes),
            all_ids=frozenset(c.id for c in clothes),
        ))
    return out


def find_conflict(
    reservations: Iterable[Reservation],
    clothing_ids: Iterable[int],
    exclude_outfit_id: Optional[int] = None,
) -> Optional[Reservation]:
    """Giyilecek/önerilen parçalar ayrılmış bir kombini kapsıyor mu?"""
    ids = set(clothing_ids)
    for res in reservations:
        if res.outfit_id == exclude_outfit_id:
            continue
        if res.body_ids and res.body_ids <= ids:
            return res
    return None


def order_with_reservations(suggestions: list, reservations: list[Reservation]):
    """Ayrılmış kombinle eşleşen önerileri sona alır.

    Dönen: [(öneri, eşleşen ayırma ya da None), ...]
    """
    free, reserved = [], []
    for s in suggestions:
        res = find_conflict(reservations, (i.id for i in s.items))
        (reserved if res else free).append((s, res))
    return free + reserved
