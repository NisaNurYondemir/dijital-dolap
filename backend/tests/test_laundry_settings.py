"""Çamaşır ayarları ekranı: kategori listesi taksonomiden gelir."""
from laundry import KNOWN_CATEGORIES, effective_rules
from taxonomy import SUBTYPES


def test_bilinen_kategoriler_taksonomiyle_ayni():
    assert KNOWN_CATEGORIES == list(SUBTYPES)


def test_varsayilan_kurallar_taksonomi_sirasiyla():
    rules = effective_rules(None)
    assert list(rules) == list(SUBTYPES)
    assert rules["jean"] == {"enabled": True, "wear_limit": 2}
    assert rules["esofmanust"] == {"enabled": True, "wear_limit": 1}
    assert rules["sneaker"]["enabled"] is False


def test_kayitli_kural_tekrarlanmaz_ve_uygulanir():
    # Saklanan anahtarlar normalize edilmiştir ("iccamasir"); ekranda tek
    # satır olarak taksonomi anahtarıyla ("ic camasir") görünmeli.
    rules = effective_rules({
        "iccamasir": {"enabled": False, "wear_limit": None},
        "takimelbise": {"enabled": True, "wear_limit": 3},
    })
    assert "iccamasir" not in rules and "takimelbise" not in rules
    assert rules["ic camasir"] == {"enabled": False, "wear_limit": None}
    assert rules["takim elbise"] == {"enabled": True, "wear_limit": 3}
    assert len(rules) == len(SUBTYPES)


def test_taksonomi_disi_kategori_sona_eklenir():
    rules = effective_rules({"pijama": {"enabled": True, "wear_limit": 2}})
    assert list(rules)[-1] == "pijama"
    assert rules["pijama"] == {"enabled": True, "wear_limit": 2}
