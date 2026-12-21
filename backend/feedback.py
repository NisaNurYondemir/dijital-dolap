"""Öneri kartındaki "beğendim / beğenmedim" geri bildirimi (saf mantık).

Geri bildirim öneri motoruna üç yoldan girer:
- Beğenilmeyen kombinin aynısı bir daha önerilmez (disliked_sets).
- İçindeki ikililer (üst+alt, alt+ayakkabı ...) beğeniye göre ödül/ceza
  alır; böylece benzer kombinler de yükselir ya da düşer.
- Parçalar tek tek hafif sinyal alır (beğenmeme parçanın kendisinden çok
  kombinle ilgili olabileceği için etkisi küçüktür).
Tarz profiline etkisi style_profile.StyleFeedback ile ayrıca işlenir.
"""
from itertools import combinations
from typing import Iterable, Optional


def feedback_key(clothing_ids: Iterable[int]) -> str:
    """Parça kümesinin sıradan bağımsız anahtarı ("3-17-42")."""
    return "-".join(str(i) for i in sorted({int(i) for i in clothing_ids}))


def apply_feedback(history: dict, pairs: dict, rows: Iterable) -> None:
    """rows: clothing_ids ve liked alanı olan kayıtlar. Yerinde günceller."""
    # Geç içe aktarma: suggestion bu modülü içe aktarabilsin.
    from suggestion import ItemHistory, PairHistory

    for row in rows:
        ids = sorted({int(i) for i in (row.clothing_ids or [])})
        if not ids:
            continue
        liked = bool(row.liked)
        for item_id in ids:
            entry = history.setdefault(item_id, ItemHistory())
            if liked:
                entry.like_count += 1
            else:
                entry.dislike_count += 1
        for first, second in combinations(ids, 2):
            pair = pairs.setdefault((first, second), PairHistory())
            if liked:
                pair.like_count += 1
            else:
                pair.dislike_count += 1


def disliked_sets(rows: Iterable) -> set[frozenset[int]]:
    return {
        frozenset(int(i) for i in row.clothing_ids)
        for row in rows
        if not row.liked and row.clothing_ids
    }


def liked_sets(rows: Iterable) -> set[frozenset[int]]:
    return {
        frozenset(int(i) for i in row.clothing_ids)
        for row in rows
        if row.liked and row.clothing_ids
    }


def liked_keys(rows: Iterable) -> set[str]:
    return {feedback_key(row.clothing_ids) for row in rows if row.liked}


def feedback_shift(likes: int, dislikes: int, step: float, cap: int = 3) -> float:
    """Beğeni sayısını tercih puanına eklenecek kaymaya çevirir."""
    return step * (min(likes, cap) - min(dislikes, cap))


def pair_feedback_value(likes: int, dislikes: int) -> Optional[float]:
    """İkilinin beğeni oranı 0-1 (geri bildirim yoksa None)."""
    total = likes + dislikes
    if not total:
        return None
    return likes / total
