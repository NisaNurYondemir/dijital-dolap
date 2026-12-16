from datetime import date, datetime, timezone
from types import SimpleNamespace

from reservations import (
    build_reservations, find_conflict, is_upcoming, order_with_reservations,
)

TODAY = date(2026, 12, 13)


def item(id_, category):
    return SimpleNamespace(id=id_, category=category, main_category=None)


def outfit(id_, clothes, event_date, title="Düğün"):
    event = SimpleNamespace(id=10 + id_, title=title, event_date=event_date)
    return SimpleNamespace(id=id_, name=None, clothes=clothes, reserved_event=event)


SHIRT, PANTS, SHOES, OTHER_SHOES = item(1, "gomlek"), item(2, "pantolon"), item(3, "ayakkabi"), item(4, "sneaker")


def test_today_and_past_events_do_not_block():
    assert is_upcoming(datetime(2026, 12, 14, tzinfo=timezone.utc), TODAY)
    assert not is_upcoming(datetime(2026, 12, 13, 20, tzinfo=timezone.utc), TODAY)
    past = outfit(1, [SHIRT, PANTS], datetime(2026, 12, 1, tzinfo=timezone.utc))
    assert build_reservations([past], TODAY) == []


def test_same_body_with_other_shoes_conflicts():
    res = build_reservations(
        [outfit(1, [SHIRT, PANTS, SHOES], datetime(2027, 1, 20, tzinfo=timezone.utc))], TODAY
    )
    assert res[0].message == "Düğün (20 Ocak) için ayrıldı"
    assert find_conflict(res, [1, 2, 4]) is res[0]
    assert find_conflict(res, [1, 4]) is None


def test_reserved_suggestions_go_last():
    res = build_reservations(
        [outfit(1, [SHIRT, PANTS], datetime(2027, 1, 20, tzinfo=timezone.utc))], TODAY
    )
    reserved = SimpleNamespace(items=[SHIRT, PANTS, SHOES], score=0.9)
    free = SimpleNamespace(items=[SHIRT, item(5, "jean")], score=0.6)
    ordered = order_with_reservations([reserved, free], res)
    assert ordered[0] == (free, None)
    assert ordered[1][0] is reserved and ordered[1][1] is res[0]
