"""Bir kombinin tamam sayılması için gereken en az parçalar.

Her kombinde ayakkabı, yanında ya üst + alt ya da tek parça (elbise, tulum,
takım elbise) bulunur; takım elbisenin içine ayrıca bir üst gerekir. Öneri
motoru da bu kurala göre kurar, yalnız uygun ayakkabı yoksa uyarıyla
ayakkabısız önerir; burası kullanıcının elle seçtiği
parçaları denetler. Dolabına henüz ayakkabı eklememiş kullanıcıdan ayakkabı
istenmez. Mobil karşılığı: mobile/lib/utils/outfit_selection.dart.
"""
from typing import Optional, Sequence

from suggestion import group_of_item, is_suit
from taxonomy import FALLBACK_MAIN, is_valid_main, main_of


def _is_unknown(item) -> bool:
    stored = getattr(item, "main_category", None)
    if is_valid_main(stored) and stored != FALLBACK_MAIN:
        return False
    return main_of(item.category) == FALLBACK_MAIN


def missing_piece_message(items: Sequence, has_shoes: bool = True) -> Optional[str]:
    """Eksik parçaları söyleyen mesaj; kombin tamamsa None.

    has_shoes: ayakkabı aransın mı (dolapta hiç yoksa aranmaz).
    """
    # Türü bilinmeyen parça eksik sanılan parça olabilir: engellenmez.
    if any(_is_unknown(i) for i in items):
        return None
    groups = {group_of_item(i) for i in items}
    missing = []
    if any(is_suit(i) for i in items):
        if "ust" not in groups:
            missing.append("takım elbisenin içine bir üst")
    elif "elbise" not in groups:
        if not groups & {"ust", "alt"}:
            missing.append("üst ve alt giyim ya da elbise")
        elif "ust" not in groups:
            missing.append("üst giyim")
        elif "alt" not in groups:
            missing.append("alt giyim")
    if has_shoes and "ayakkabi" not in groups:
        missing.append("ayakkabı")
    return f"Kombinde eksik: {', '.join(missing)}" if missing else None
