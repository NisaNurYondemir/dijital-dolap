"""Kıyafet analizi yardımcıları: renk adı ve mevsim önerisi."""
from typing import Optional

from color_engine import (
    BLACK_LIGHTNESS_MAX,
    NEUTRAL_SATURATION_MAX,
    WHITE_LIGHTNESS_MIN,
)

# Hue (0-360) bu sınırın altındaysa karşısındaki ad kullanılır
# Sarı/turuncu sınırı 36: fotoğraflarda sarı kıyafetlerin tonu sıcak ışıkla
# 36-45 arasına kayıyor ve eskiden "turuncu" adını alıyordu.
_HUE_NAMES = [
    (15, "kırmızı"),
    (36, "turuncu"),
    (70, "sarı"),
    (165, "yeşil"),
    (200, "turkuaz"),
    (255, "mavi"),
    (290, "mor"),
    (345, "pembe"),
    (360, "kırmızı"),
]

_SEASON_BY_CATEGORY = {
    "tshirt": "yaz", "sort": "yaz", "sandalet": "yaz",
    "kazak": "kis", "hoodie": "kis", "mont": "kis", "bot": "kis", "atki": "kis",
    "cizme": "kis", "bere": "kis", "kaban": "kis",
    "ceket": "sonbahar",
}


def color_name(
    hue: Optional[float],
    saturation: Optional[float],
    lightness: Optional[float],
) -> Optional[str]:
    """HSL değerinden Türkçe renk adı üretir."""
    if hue is None or saturation is None or lightness is None:
        return None
    if lightness <= BLACK_LIGHTNESS_MAX:
        return "siyah"
    if lightness >= WHITE_LIGHTNESS_MIN:
        return "beyaz"
    if saturation <= NEUTRAL_SATURATION_MAX:
        return "gri"

    h = hue % 360
    name = next(n for limit, n in _HUE_NAMES if h < limit)

    if name == "turuncu":
        warm = _warm_tone_name(h, saturation, lightness)
        if warm:
            return warm
    elif name in ("kırmızı", "pembe"):
        # Soluk, açık pembe-kırmızılar (gül kurusu, ten rengi) pudradır.
        light, chroma = _lab_lightness_chroma(h, saturation, lightness)
        if chroma < 30 and light >= 55:
            return "pudra"
    if name == "sarı":
        if lightness < 40:
            # Koyu sarımsı tonlar: kahverengi ya da haki (zeytin)
            return "kahverengi" if h < 45 else "haki"
        if saturation < 25 and lightness >= 60:
            return "krem"
    if name == "mavi" and lightness < 30:
        return "lacivert"
    if lightness >= 75:
        return f"açık {name}"
    if lightness <= 25:
        return f"koyu {name}"
    return name


def _lab_lightness_chroma(h: float, s: float, l: float) -> tuple[float, float]:
    """HSL (s/l 0-100) -> CIELAB açıklık (L*) ve kroma (C*).

    HSL doygunluğu çok açık/koyu tonlarda şişer: fotoğraftaki krem bir kazak
    HSL'de %60 doygun görünebilir. Lab kroması gözün "ne kadar renkli"
    algısına daha yakın olduğu için turuncu ile bej/krem ayrımı onunla yapılır.
    """
    import colorsys

    r, g, b = colorsys.hls_to_rgb((h % 360) / 360, l / 100, s / 100)

    def lin(c: float) -> float:
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    rl, gl, bl = lin(r), lin(g), lin(b)
    x = (0.4124 * rl + 0.3576 * gl + 0.1805 * bl) / 0.95047
    y = 0.2126 * rl + 0.7152 * gl + 0.0722 * bl
    z = (0.0193 * rl + 0.1192 * gl + 0.9505 * bl) / 1.08883

    def f(t: float) -> float:
        return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116

    light = 116 * f(y) - 16
    a = 500 * (f(x) - f(y))
    bb = 200 * (f(y) - f(z))
    return light, (a * a + bb * bb) ** 0.5


def _warm_tone_name(h: float, s: float, l: float) -> Optional[str]:
    """Turuncu aralığındaki (hue 15-36) tonlara ince ad verir.

    Gerçek turuncu yalnızca canlı (yüksek kromalı) tonlardır; soluk sıcak
    tonlar krem / bej / pudra / deve tüyü, koyular taba / kiremit /
    kahverengi adını alır. None dönerse "turuncu" kalır.
    """
    light, chroma = _lab_lightness_chroma(h, s, l)
    if light < 38:
        return "kahverengi"
    if chroma < 34:                     # soluk: ten / toprak tonları
        if light >= 84:
            return "krem"
        if h < 22 and light >= 55:
            return "pudra"
        if light >= 72:
            return "bej"
        if light >= 55:
            return "deve tüyü" if chroma >= 28 else "bej"
        return "taba" if chroma >= 25 else "kahverengi"
    if light < 52:                      # canlı ama koyu
        return "kiremit" if h < 22 and chroma >= 55 else "taba"
    if light >= 80:
        return "şeftali"
    return None


def suggest_season(category: str) -> str:
    """Kategoriye göre varsayılan mevsim; kullanıcı formda değiştirebilir."""
    return _SEASON_BY_CATEGORY.get(category, "tum")