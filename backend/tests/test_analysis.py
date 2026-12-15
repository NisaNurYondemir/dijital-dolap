from analysis import color_name, suggest_season


def test_neutral_colors():
    assert color_name(0, 0, 5) == "siyah"
    assert color_name(0, 0, 97) == "beyaz"
    assert color_name(200, 5, 50) == "gri"


def test_basic_hues():
    assert color_name(0, 80, 50) == "kırmızı"
    assert color_name(55, 80, 50) == "sarı"
    assert color_name(120, 70, 45) == "yeşil"
    assert color_name(180, 70, 45) == "turkuaz"
    assert color_name(220, 70, 50) == "mavi"
    assert color_name(280, 70, 50) == "mor"
    assert color_name(320, 70, 50) == "pembe"


def test_hue_wraps_at_360():
    assert color_name(360, 80, 50) == "kırmızı"
    assert color_name(350, 80, 50) == "kırmızı"


def test_special_dark_names():
    assert color_name(30, 60, 30) == "kahverengi"
    assert color_name(30, 80, 55) == "turuncu"
    assert color_name(230, 60, 25) == "lacivert"


def test_warm_yellows_are_not_orange():
    # Gerçek kullanıcı kıyafetleri: sarı elbise/bluz eskiden "turuncu" çıkıyordu
    assert color_name(36.2, 21, 55) == "sarı"
    assert color_name(38.3, 19, 48) == "sarı"
    assert color_name(41.4, 17, 67) == "krem"
    assert color_name(49.3, 34, 26) == "haki"


def test_soft_warm_tones():
    assert color_name(32.5, 41, 72) == "bej"
    assert color_name(34.4, 54, 78) == "bej"
    assert color_name(15.6, 24, 60) == "pudra"
    assert color_name(25, 80, 55) == "turuncu"


def test_season_suggestion_boots():
    assert suggest_season("cizme") == "kis"


def test_light_and_dark_prefix():
    assert color_name(0, 80, 80) == "açık kırmızı"
    assert color_name(120, 70, 20) == "koyu yeşil"


def test_missing_values():
    assert color_name(None, None, None) is None


def test_season_suggestion():
    assert suggest_season("tshirt") == "yaz"
    assert suggest_season("kazak") == "kis"
    assert suggest_season("ceket") == "sonbahar"
    assert suggest_season("pantolon") == "tum"
    assert suggest_season("bilinmeyen") == "tum"

def test_photo_cream_beige_powder_not_orange():
    # Fotoğrafta HSL doygunluğu şişen krem/bej/pudra tonlar turuncu olmamalı.
    assert color_name(35.5, 60, 75) == "bej"       # sıcak ışıkta krem-bej
    assert color_name(25.7, 100, 82) == "krem"     # çok açık şeftali-krem
    assert color_name(15, 51, 82) == "pudra"
    assert color_name(359, 34, 63) == "pudra"      # gül kurusu
    assert color_name(32.8, 41, 59) == "deve tüyü"


def test_dark_warm_tones():
    assert color_name(19.3, 56, 40) == "taba"
    assert color_name(18.1, 86, 39) == "kiremit"
    assert color_name(23.7, 73, 55) == "turuncu"


def test_rename_script_only_touches_auto_orange():
    from types import SimpleNamespace as NS
    import importlib.util, pathlib
    path = pathlib.Path(__file__).resolve().parent.parent / "scripts" / "renk_adlarini_guncelle.py"
    spec = importlib.util.spec_from_file_location("renk_adlari", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    items = [
        NS(id=1, color_name="turuncu", hue=35.5, saturation=60, lightness=75),
        NS(id=2, color_name="turuncu", hue=23.7, saturation=73, lightness=55),
        NS(id=3, color_name="hardal", hue=35.5, saturation=60, lightness=75),
    ]
    changes = mod.plan_changes(items)
    assert [(i.id, new) for i, _, new in changes] == [(1, "bej")]
