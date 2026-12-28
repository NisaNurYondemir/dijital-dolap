"""Kombin tercihleri: tesettür (her kombine şal), etkinliğe göre istenmeyen
parçalar ve kayıtta seçilen tarz."""
import random
from datetime import date, datetime, timedelta, timezone
from types import SimpleNamespace

from suggestion import ItemHistory, WeatherContext, _rotation_score, suggest_outfits
from style_profile import StyleWeights
from user_prefs import (
    NO_SCARF_REASON,
    OutfitPrefs,
    blend_thermal,
    schedule_for,
    declared_style_weights,
    effective_exclusions,
    merge_style_weights,
    normalize_exclusions,
    prefs_of_user,
)
from weekly_planner import DayRequest, PlanEvent, build_weekly_plan

SNOW = WeatherContext(headline="karlı, -2°C", needs_outerwear=True,
                      rainy=True, snowy=True, cold=True)


def item(category, light=50, hue=0, sat=0, iid=None, wearable=True, season="tum"):
    item.counter = getattr(item, "counter", 0) + 1
    return SimpleNamespace(
        id=iid if iid is not None else item.counter, category=category,
        main_category=None, season=season, hue=hue, saturation=sat,
        lightness=light, is_wearable=wearable, rain_sensitive=False,
        color_name=None,
    )


def cats(s):
    return sorted(i.category for i in s.items)


def run(clothes, **kw):
    kw.setdefault("include_shoes", False)
    return suggest_outfits(clothes, rng=random.Random(0), limit=10, **kw)


# ---- Tesettür ---------------------------------------------------------------

def test_tesettur_her_kombine_sal_ekler():
    clothes = [item("tshirt", 90), item("gomlek", 80), item("jean", 30),
               item("pantolon", 15), item("elbise", 40), item("sal", 60)]
    results = run(clothes, prefs=OutfitPrefs(hijab=True))
    assert results
    assert all("sal" in cats(s) for s in results)
    # Tesettür kapalıyken şal kombine eklenmez.
    plain = run(clothes)
    assert all("sal" not in cats(s) for s in plain)


def test_tesettur_renge_en_uygun_sali_secer():
    top = item("gomlek", hue=210, sat=40, light=70)
    bottom = item("pantolon", light=15)
    navy = item("sal", hue=215, sat=45, light=35)
    neon = item("sal", hue=100, sat=100, light=50)
    results = run([top, bottom, navy, neon], prefs=OutfitPrefs(hijab=True))
    assert navy in results[0].items and neon not in results[0].items


def test_tesettur_kirli_sal_onerilmez_ve_uyari_verir():
    clothes = [item("tshirt", 90), item("jean", 30), item("sal", wearable=False)]
    results = run(clothes, prefs=OutfitPrefs(hijab=True))
    assert results and all("sal" not in cats(s) for s in results)
    assert NO_SCARF_REASON in results[0].reasons


def test_tesettur_sali_sporda_ve_yazin_da_eklenir():
    clothes = [item("tshirt", 90), item("esofman", 40), item("sal", season="kis")]
    results = run(clothes, prefs=OutfitPrefs(hijab=True),
                  occasion_type="sport", season="yaz")
    assert results and all("sal" in cats(s) for s in results)


def test_tesettur_karda_bere_onermez_atki_ekler():
    clothes = [item("kazak", 90), item("pantolon", 10), item("mont", 20),
               item("atki", hue=0, sat=60), item("bere", 20), item("sal", 50)]
    hijab = run(clothes, prefs=OutfitPrefs(hijab=True), weather=SNOW,
                include_outerwear=True)
    assert cats(hijab[0]) == ["atki", "kazak", "mont", "pantolon", "sal"]
    plain = run(clothes, weather=SNOW, include_outerwear=True)
    assert "bere" in cats(plain[0])


def test_haftalik_planda_her_yuvada_sal_var():
    clothes = [item("tshirt", 90, iid=1), item("gomlek", 80, iid=2),
               item("kazak", 60, iid=3), item("jean", 30, iid=4),
               item("pantolon", 15, iid=5), item("sal", 50, iid=6),
               item("sneaker", 90, iid=7)]
    start = date(2026, 12, 14)
    days = [DayRequest(day=start + timedelta(days=i)) for i in range(7)]
    days[0].events = [PlanEvent(title="Okul", occasion_type="school")]
    result = build_weekly_plan(
        days, clothes, datetime(2026, 12, 14, 9, tzinfo=timezone.utc),
        prefs=OutfitPrefs(hijab=True),
    )
    for d in result.days:
        for slot in d.slots:
            assert slot.options and 6 in {i.id for i in slot.options[0].items}


# ---- Etkinliğe göre istenmeyen parçalar -------------------------------------

def test_varsayilan_okulda_esofman_tayt_yok():
    clothes = [item("tshirt", 90), item("tayt", 20), item("esofman", 40),
               item("jean", 30)]
    results = run(clothes, occasion_type="school")
    assert results and all(cats(s) == ["jean", "tshirt"] for s in results)


def test_okulda_tayt_isteyen_kullanici():
    clothes = [item("tshirt", 90), item("tayt", 20), item("jean", 30)]
    prefs = OutfitPrefs.from_raw(exclusions={"school": []})
    results = run(clothes, occasion_type="school", prefs=prefs)
    assert any("tayt" in cats(s) for s in results)


def test_okulda_sort_istemeyen_kullanici():
    clothes = [item("tshirt", 90), item("sort", 60), item("jean", 30)]
    prefs = OutfitPrefs.from_raw(exclusions={"school": ["Şort", "tayt"]})
    assert all("sort" not in cats(s) for s in run(clothes, occasion_type="school", prefs=prefs))
    # Okul listesi günlük kombinleri etkilemez.
    assert any("sort" in cats(s) for s in run(clothes, occasion_type="casual", prefs=prefs))


def test_hicbir_kombinde_listesi_etkinliksiz_onerilerde_de_gecerli():
    clothes = [item("tshirt", 90), item("atlet", 80), item("jean", 30)]
    prefs = OutfitPrefs.from_raw(exclusions={"all": ["atlet"]})
    results = run(clothes, prefs=prefs)
    assert results and all("atlet" not in cats(s) for s in results)


def test_sal_tesetturde_listeye_eklense_de_elenmez():
    prefs = OutfitPrefs.from_raw(hijab=True, exclusions={"all": ["sal"]})
    assert not prefs.is_excluded("sal", None)


def test_normalize_exclusions_bilinmeyenleri_atar():
    assert normalize_exclusions(None) is None
    cleaned = normalize_exclusions({
        "school": ["Tayt", "Esofman", "uzay giysisi", "tayt"],
        "bilinmeyen": ["sort"],
    })
    assert cleaned["school"] == ["tayt", "esofman"]
    assert "bilinmeyen" not in cleaned
    assert cleaned["all"] == []
    # Ayar yoksa arayüze varsayılanlar döner.
    assert effective_exclusions(None)["school"] == ["esofman", "esofmanust", "tayt"]


# ---- Kayıtta seçilen tarz ---------------------------------------------------

def test_beyan_edilen_tarz_gecmis_yokken_kullanilir():
    prefs = OutfitPrefs.from_raw(styles=["klasik", "yok"], palette=["soguk", "x"])
    assert prefs.styles == ["klasik"] and prefs.palette == ["soguk"]
    weights = merge_style_weights(None, prefs)
    assert weights.category_weights["gomlek"] == 1.0
    assert weights.hue_buckets == {"mavi", "yesil", "mor"}
    assert declared_style_weights(OutfitPrefs()) is None


def test_ogrenilen_tarz_once_gelir_beyan_yarim_agirlikla_tamamlar():
    learned = StyleWeights(category_weights={"jean": 0.8}, hue_buckets={"notr"})
    prefs = OutfitPrefs.from_raw(styles=["klasik"], palette=["sicak"])
    merged = merge_style_weights(learned, prefs)
    assert merged.category_weights["jean"] == 0.8
    assert merged.category_weights["gomlek"] == 0.5
    assert merged.hue_buckets == {"notr"}
    assert merge_style_weights(learned, OutfitPrefs()) is learned


def test_tarz_onerileri_one_alir():
    clothes = [item("gomlek", 50), item("tshirt", 50), item("pantolon", 50)]
    prefs = OutfitPrefs.from_raw(styles=["klasik"])
    results = run(clothes, style=merge_style_weights(None, prefs))
    assert "gomlek" in cats(results[0])


def test_prefs_of_user():
    user = SimpleNamespace(hijab=True, preferences={
        "styles": ["spor"], "exclusions": {"school": ["sort"]},
    })
    prefs = prefs_of_user(user)
    assert prefs.hijab and prefs.styles == ["spor"]
    assert prefs.is_excluded("sort", "school")
    assert not prefs.is_excluded("tayt", "school")
    assert not prefs_of_user(SimpleNamespace()).hijab


# ---- Sevmediği renk/desen (kesin kural) --------------------------------------

def test_sevmedigi_renk_ve_desen_onerilmez():
    yellow = item("tshirt", hue=55, sat=80, light=60)
    plaid = item("gomlek", 70)
    plaid.pattern = "ekose"
    plain = item("bluz", 80)
    clothes = [yellow, plaid, plain, item("jean", 30)]
    prefs = OutfitPrefs.from_raw(avoid_colors=["sari"], avoid_patterns=["ekose"])
    results = run(clothes, prefs=prefs)
    assert results and all(cats(s) == ["bluz", "jean"] for s in results)


def test_notr_renk_elenemez():
    assert OutfitPrefs.from_raw(avoid_colors=["notr"]).avoid_colors == frozenset()


# ---- Ayakkabı tercihi, üşüme, tekrar aralığı, program ------------------------

def test_ayakkabi_tercihi_tarz_agirligina_eklenir():
    weights = declared_style_weights(OutfitPrefs.from_raw(shoes="topuklu"))
    assert weights.category_weights["topuklu"] == 1.0
    assert declared_style_weights(OutfitPrefs.from_raw(shoes="farketmez")) is None


def test_usume_beyani_geri_bildirimle_harmanlanir():
    usur = OutfitPrefs.from_raw(thermal="usur")
    assert blend_thermal([], usur) == -1.0
    assert blend_thermal([], OutfitPrefs()) is None
    # Üç "tam ayarındaydı" geri bildirimi beyanın etkisini yarıya indirir.
    assert blend_thermal([0, 0, 0], usur) == -0.5
    assert blend_thermal([1.0, 2.0], None) == 1.5


def test_tekrar_araligi_dolasim_puanini_belirler():
    now = datetime(2026, 12, 16, tzinfo=timezone.utc)
    h = ItemHistory(wear_count=1, last_worn=now - timedelta(days=7))
    assert _rotation_score(h, now, repeat_days=14) == 0.5
    assert _rotation_score(h, now, repeat_days=7) == 1.0
    assert _rotation_score(h, now) == 0.6   # beyan yoksa eski basamaklar


def test_haftalik_program_temizlenir():
    prefs = OutfitPrefs.from_raw(schedule={
        "0": ["school", "bilinmeyen"], "2": ["work"], "5": [], "9": ["sport"],
    })
    assert prefs.schedule == {"0": ["school"], "2": ["work"]}
    assert schedule_for(prefs, 0) == ["school"]
    assert schedule_for(prefs, 1) == []
    assert OutfitPrefs.from_raw(repeat_days=0).repeat_days is None
