"""Kıyafet mevsimleri: bir parça birden fazla mevsime uygun olabilir.

Veritabanında `clothes.season` tek bir metin olarak kalır; birden fazla
mevsim virgülle ayrılarak saklanır ("ilkbahar,sonbahar"). "tum" tüm
mevsimler demektir; dört mevsimin hepsi seçilirse de "tum" saklanır.
Eski kayıtlar (tek mevsim) olduğu gibi geçerlidir.
"""
from typing import Iterable, Optional, Union

SEASONS: tuple[str, ...] = ("ilkbahar", "yaz", "sonbahar", "kis")
ALL = "tum"
VALID = set(SEASONS) | {ALL}


def parse_seasons(value: Optional[str]) -> set[str]:
    """'kis,sonbahar' -> {'kis', 'sonbahar'}; 'tum' -> dört mevsim."""
    parts = {p.strip().lower() for p in (value or "").split(",") if p.strip()}
    if not parts or ALL in parts:
        return set(SEASONS)
    return parts & set(SEASONS)


def normalize_seasons(value: Union[str, Iterable[str], None]) -> str:
    """Mevsim değerini (metin ya da liste) saklanacak biçime çevirir.

    Geçersiz bir mevsim adı varsa ValueError fırlatır.
    """
    if value is None:
        raise ValueError("Mevsim boş olamaz")
    raw = value.split(",") if isinstance(value, str) else list(value)
    parts = {str(p).strip().lower() for p in raw if str(p).strip()}
    if not parts:
        raise ValueError("En az bir mevsim seçin")
    invalid = parts - VALID
    if invalid:
        raise ValueError(f"Geçersiz mevsim: {', '.join(sorted(invalid))}")
    if ALL in parts or parts >= set(SEASONS):
        return ALL
    return ",".join(s for s in SEASONS if s in parts)


def season_matches(item_season: Optional[str], season: Optional[str]) -> bool:
    """Parça istenen mevsime uygun mu? season None ise her parça uygundur."""
    if season is None:
        return True
    wanted = parse_seasons(season)
    return bool(parse_seasons(item_season) & wanted)
