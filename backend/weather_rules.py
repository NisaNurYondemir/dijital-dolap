"""Yağmur, kar ve soğuk havaya göre kombin kuralları (veritabanından bağımsız).

Kumaş bilgisi tutulmaz; bunun yerine:
- kullanıcının işaretlediği "yağmura dayanıksız" parçalar (süet, keten ...)
  ıslak havada önerilmez,
- açık ayakkabılar (sandalet, terlik, babet/loafer) ıslak havada önerilmez,
  karda bot/çizme öne çıkar,
- ıslak zeminde beyaz/açık renk ayakkabı ve alt giyim geride sıralanır,
- soğuk ve karda kalın dış giyim, atkı/bere eklenir; ince üstler geride kalır.
Kurallar "alternatif varsa" uygulanır: dolapta başka seçenek yoksa kombin
boş kalmaz.
"""
from typing import Optional

from category_utils import normalize_category

OPEN_SHOES = {"sandalet", "terlik", "loafer"}
SNOW_SHOES = {"bot", "cizme"}
WARM_OUTER = {"mont", "kaban"}
WET_OUTER = {"mont", "kaban", "trenckot"}
# Soğukta eklenen katmanlar. Şal (tesettür) burada değil: tesettür
# ayarında her kombine zaten eklenir (bkz. suggestion.suggest_outfits).
LAYER_ACCESSORIES = {"atki", "bere"}
LIGHT_IN_COLD = {"tshirt", "tisort", "atlet", "polo", "top", "sort"}

LIGHT_COLOR_MIN = 80          # bu açıklıktan (lightness) sonrası "açık renk"
LIGHT_COLOR_FACTOR = 0.92     # ıslak zeminde açık renk ayakkabı/alt başına
LIGHT_TOP_COLD_FACTOR = 0.9   # soğukta ince üst/şort başına
COLD_MAX_C = 7.0              # bu sıcaklığın altı "soğuk"

RAIN_TIP = "Yağmur bekleniyor; şemsiye almayı unutma"
SNOW_TIP = "Kar bekleniyor; bot ve kalın mont iyi gelir"
LIGHT_COLOR_REASON = "Islak zeminde açık renk ayakkabı/alt kirlenebilir"
COLD_LAYER_REASON = "Soğuk; kat kat giyin"


def _name(item) -> str:
    return normalize_category(getattr(item, "category", ""))


def is_wet(weather) -> bool:
    return bool(weather is not None and (weather.rainy or getattr(weather, "snowy", False)))


def is_snowy(weather) -> bool:
    return bool(weather is not None and getattr(weather, "snowy", False))


def is_cold(weather) -> bool:
    return bool(weather is not None and (getattr(weather, "cold", False) or is_snowy(weather)))


def _prefer(items: list, keep) -> list:
    """keep'e uyanlar varsa yalnızca onları, yoksa hepsini döndürür."""
    preferred = [i for i in items if keep(i)]
    return preferred or items


def without_rain_sensitive(items: list, weather) -> list:
    """Islak havada "yağmura dayanıksız" parçaları eler (alternatif varsa)."""
    if not is_wet(weather):
        return items
    return _prefer(items, lambda i: not getattr(i, "rain_sensitive", False))


def shoe_pool(shoes: list, weather) -> list:
    """Islak havada açık ayakkabılar, karda bot dışındakiler geride kalır."""
    if not is_wet(weather):
        return shoes
    # Sandalet ve terlik ıslak havada hiç önerilmez; loafer/babet ancak
    # başka kapalı ayakkabı yoksa.
    closed = [s for s in shoes if _name(s) not in {"sandalet", "terlik"}]
    closed = _prefer(closed, lambda s: _name(s) not in OPEN_SHOES)
    closed = without_rain_sensitive(closed, weather)
    if is_snowy(weather):
        closed = _prefer(closed, lambda s: _name(s) in SNOW_SHOES)
    return closed


def outer_pool(outer: list, weather) -> list:
    """Soğuk/karda kalın mont-kaban, yağmurda su geçirmeyen dış giyim önde."""
    pool = without_rain_sensitive(outer, weather)
    if is_cold(weather):
        return _prefer(pool, lambda o: _name(o) in WARM_OUTER)
    if is_wet(weather):
        return _prefer(pool, lambda o: _name(o) in WET_OUTER)
    return pool


def layer_accessories(accessories: list, weather, hijab: bool = False) -> list:
    """Soğuk/karda kombine eklenecek atkı ve (karda) bere.

    Tesettürde bere önerilmez (şalın üstüne giyilmez).
    """
    if not is_cold(weather):
        return []
    usable = without_rain_sensitive(accessories, weather)
    picks = []
    scarf = next((a for a in usable if _name(a) == "atki"), None)
    if scarf is not None:
        picks.append(scarf)
    if is_snowy(weather) and not hijab:
        hat = next((a for a in usable if _name(a) == "bere"), None)
        if hat is not None:
            picks.append(hat)
    return picks


def weather_factor(items: list, groups: list[Optional[str]], weather) -> tuple[float, Optional[str]]:
    """Havaya göre kombin skor çarpanı ve (varsa) açıklama."""
    factor = 1.0
    reason = None
    if is_wet(weather):
        light = sum(
            1 for item, group in zip(items, groups)
            if group in ("alt", "ayakkabi")
            and (getattr(item, "lightness", None) or 0) >= LIGHT_COLOR_MIN
        )
        if light:
            factor *= LIGHT_COLOR_FACTOR ** light
            reason = LIGHT_COLOR_REASON
    if is_cold(weather):
        thin = sum(1 for item in items if _name(item) in LIGHT_IN_COLD)
        if thin:
            factor *= LIGHT_TOP_COLD_FACTOR ** thin
            reason = reason or COLD_LAYER_REASON
    return factor, reason


def weather_tip(weather) -> Optional[str]:
    if is_snowy(weather):
        return SNOW_TIP
    if weather is not None and weather.rainy:
        return RAIN_TIP
    return None
