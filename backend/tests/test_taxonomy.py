import occasion_rules
import suggestion
import taxonomy
from category_utils import normalize_category


def _known(name: str) -> bool:
    return taxonomy.main_of(name) != taxonomy.FALLBACK_MAIN


def test_every_subtype_has_valid_main():
    for key, (main, label, english) in taxonomy.SUBTYPES.items():
        assert main in taxonomy.MAIN_CATEGORIES, key
        assert main != taxonomy.FALLBACK_MAIN, key
        assert label
        assert english


def test_main_of_normalizes_and_falls_back():
    assert taxonomy.main_of("T-Shirt") == "ust"
    assert taxonomy.main_of("Takım Elbise") == "tek"
    assert taxonomy.main_of("ic camasir") == "ic"
    assert taxonomy.main_of("esofman") == "alt"
    assert taxonomy.main_of("esofmanust") == "ust"
    assert taxonomy.main_of("tisort") == "ust"  # eski ad
    assert taxonomy.main_of("uzay giysisi") == "diger"
    assert taxonomy.main_of("") == "diger"


def test_subtypes_of_and_labels():
    assert "jean" in taxonomy.subtypes_of("alt")
    assert taxonomy.subtypes_of("diger") == []
    assert taxonomy.label_of("ust") == "Üst giyim"
    assert taxonomy.label_of("esofman") == "Eşofman altı"
    assert taxonomy.label_of("ayakkabi") == "Ayakkabı"  # ana kategori önce


def test_atlet_shown_as_kolsuz_bluz():
    # Anahtar eski kayıtlar için "atlet"; görünen ad ve yeni yazım aynı alt türe bağlanır.
    assert taxonomy.label_of("atlet") == "Kolsuz bluz"
    assert taxonomy.subtype_key("Kolsuz bluz") == "atlet"
    assert taxonomy.main_of("kolsuz bluz") == "ust"


def test_atki_ve_sal_ayri_alt_turler():
    # Atkı kışlık atkı, şal tesettür şalı/eşarbı; ikisi de aksesuar.
    assert taxonomy.label_of("atki") == "Atkı"
    assert taxonomy.label_of("sal") == "Şal"
    assert taxonomy.main_of("atki") == taxonomy.main_of("sal") == "aksesuar"
    # Eski birleşik etiket atkıya, eşarp şala bağlanır.
    assert taxonomy.subtype_key("Şal/atkı") == "atki"
    assert taxonomy.subtype_key("Eşarp") == "sal"
    # CLIP karşılıkları ayrışır: şal başörtüsü, atkı kışlık atkı.
    assert "hijab" in taxonomy.english_labels("sal")
    assert "knitted winter scarf" in taxonomy.english_labels("atki")
    assert not set(taxonomy.english_labels("sal")) & set(taxonomy.english_labels("atki"))


def test_accessory_subtypes():
    assert {"sapka", "bere", "sal", "kemer", "canta"} <= taxonomy.ACCESSORY_SUBTYPES
    assert {"atki", "taki", "gozluk"} <= taxonomy.ACCESSORY_SUBTYPES


def test_occasion_rule_names_are_in_taxonomy():
    tables = [
        *occasion_rules.OCCASION_BLOCKED.values(),
        *occasion_rules.OCCASION_SOFT.values(),
        occasion_rules.FORMAL_ANCHORS,
        occasion_rules.ACCESSORY_CATEGORIES,
    ]
    for table in tables:
        for name in table:
            assert _known(name), name


def test_suggestion_names_are_in_taxonomy():
    for name in suggestion.ACCESSORY_CATEGORIES:
        assert _known(name), name


def test_dataset_map_covers_all_classes():
    classes = {"t-shirt", "longsleeve", "shirt", "outwear", "pants",
               "shorts", "skirt", "dress", "shoes", "hat"}
    assert classes <= set(taxonomy.DATASET_MAP)
    for cls, (main, accepted) in taxonomy.DATASET_MAP.items():
        assert main in taxonomy.MAIN_CATEGORIES, cls
        assert accepted, cls
        assert accepted <= set(taxonomy.subtypes_of(main)), cls


def test_normalized_keys_are_unique():
    normalized = [normalize_category(k) for k in taxonomy.SUBTYPES]
    assert len(normalized) == len(set(normalized))


def test_hierarchical_prediction_sums_main_probabilities():
    # Tek başına en olası alt tür "ceket" (dis) olsa da üst giyim alt
    # türlerinin toplamı daha yüksek: ana kategori "ust" seçilmeli.
    subtypes = ["ceket", "tshirt", "kazak", "hoodie", "jean"]
    probs = [0.30, 0.25, 0.20, 0.15, 0.10]
    result = taxonomy.hierarchical_prediction(subtypes, probs, k=2)
    assert result["main_category"] == "ust"
    assert result["main_candidates"][0][0] == "ust"
    assert abs(result["main_candidates"][0][1] - 0.60) < 1e-9
    assert [m for m, _ in result["main_candidates"]] == ["ust", "dis", "alt"]
    assert result["category"] == "tshirt"
    assert result["category_confidence"] == 0.25
    assert [c for c, _ in result["category_candidates"]] == ["tshirt", "kazak"]


def test_hierarchical_prediction_normalizes_main_scores():
    # Olasılıklar toplamı 1 değilse (ör. kırpılmış liste) ana kategori
    # puanları yine 0..1 aralığında ve toplamı 1 olmalı.
    subtypes = ["corap", "sneaker", "terlik", "bot"]
    probs = [0.40, 0.10, 0.10, 0.10]
    result = taxonomy.hierarchical_prediction(subtypes, probs)
    scores = dict(result["main_candidates"])
    assert abs(sum(scores.values()) - 1.0) < 1e-9
    assert all(0.0 <= v <= 1.0 for v in scores.values())
    assert result["main_category"] == "ic"
    assert abs(scores["ic"] - 0.40 / 0.70) < 1e-9
    assert result["category"] == "corap"
    assert result["category_confidence"] == 0.40


def test_dominant_subtype_overrides_summed_main():
    # Takım elbise tek başına en olası alt tür; dış giyim yalnızca alt
    # türlerinin toplamıyla öne geçiyor (0.27 + 0.19 = 0.46). 0.45 >= 0.70 * 0.46
    # olduğu için ana kategori "tek" olmalı ve listenin başında durmalı.
    subtypes = ["takim elbise", "blazer", "kaban", "elbise"]
    probs = [0.45, 0.27, 0.19, 0.09]
    result = taxonomy.hierarchical_prediction(subtypes, probs)
    assert result["main_category"] == "tek"
    assert result["main_candidates"][0][0] == "tek"
    assert result["category"] == "takim elbise"


def test_dominant_subtype_needs_ratio():
    # En olası alt tür (ceket 0.30) toplamla kazanan üst giyimin (0.60)
    # 0.70 katına ulaşmıyor: toplam kuralı geçerli kalır.
    subtypes = ["ceket", "tshirt", "kazak", "hoodie", "jean"]
    probs = [0.30, 0.25, 0.20, 0.15, 0.10]
    assert taxonomy.hierarchical_prediction(subtypes, probs)["main_category"] == "ust"
    assert 0.30 < taxonomy.DOMINANT_SUBTYPE_RATIO * 0.60


def test_sock_prompts_describe_worn_and_knitted_socks():
    names = taxonomy.english_labels("corap")
    assert names[0] == "socks"
    assert "a pair of socks" in names
    assert "socks worn on feet" in names


def test_resolve_main_category():
    # Tanınan alt türde sunucu hesabı geçerli; istemci değeri yok sayılır.
    assert taxonomy.resolve_main_category("jean", "ust") == "alt"
    assert taxonomy.resolve_main_category("esofmanust") == "ust"
    # Tanınmayan alt tür: geçerli istemci değeri saklanır.
    assert taxonomy.resolve_main_category("kimono", "dis") == "dis"
    # Tanınmayan alt tür + geçersiz/eksik istemci değeri: diger.
    assert taxonomy.resolve_main_category("kimono", "uzay") == "diger"
    assert taxonomy.resolve_main_category("kimono") == "diger"
