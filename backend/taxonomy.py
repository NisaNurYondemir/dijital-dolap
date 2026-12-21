"""İki seviyeli kıyafet taksonomisi (tek kaynak).

`clothes.category` alanı ALT TÜR anahtarını tutar ("tshirt", "jean",
"takim elbise" ...). Her alt tür tek bir ANA kategoriye bağlıdır
("ust", "alt", "dis" ...). CLIP etiketleri, öneri grupları, etkinlik
kuralları ve Flutter listeleri bu dosyadan türetilir.

Anahtar yazımları veritabanındaki eski kayıtlarla aynı tutulur
("takim elbise", "ic camasir" boşluklu). Eşleme her zaman
`normalize_category` ile yapılır; böylece "T-Shirt", "tshirt" ve
"Takım Elbise" doğru alt türe bağlanır.
"""
from typing import Optional

from category_utils import normalize_category

# Ana kategoriler (sıra: arayüzde gösterim sırası).
MAIN_CATEGORIES: dict[str, str] = {
    "ust": "Üst giyim",
    "dis": "Dış giyim",
    "alt": "Alt giyim",
    "tek": "Tek parça",
    "ayakkabi": "Ayakkabı",
    "aksesuar": "Aksesuar",
    "ic": "İç giyim",
    "diger": "Diğer",  # yalnızca tanınmayan adlar için
}

FALLBACK_MAIN = "diger"

# alt tür anahtarı -> (ana kategori, Türkçe etiket, CLIP için İngilizce karşılıklar)
SUBTYPES: dict[str, tuple[str, str, list[str]]] = {
    # Üst giyim
    "tshirt": ("ust", "Tişört", ["t-shirt", "tee shirt"]),
    "uzunkollu": ("ust", "Uzun kollu tişört", ["long-sleeve t-shirt"]),
    "polo": ("ust", "Polo", ["polo shirt"]),
    # Anahtar "atlet" eski kayıtlar için korunur; görünen ad "Kolsuz bluz"
    # (Türkçede "atlet" iç çamaşırı gibi okunuyor). CLIP karşılıkları aynı.
    "atlet": ("ust", "Kolsuz bluz", ["tank top", "sleeveless undershirt"]),
    "gomlek": ("ust", "Gömlek", ["dress shirt", "button-up shirt"]),
    "bluz": ("ust", "Bluz", ["blouse"]),
    # kazak/sal/corap karşılıkları ölçümle genişletildi (ML_DENEYLERI.md §16).
    "kazak": ("ust", "Kazak", ["sweater", "knitted jumper", "wool knit sweater", "chunky knit pullover sweater"]),
    "sweatshirt": ("ust", "Sweatshirt", ["sweatshirt", "crewneck sweatshirt"]),
    "hoodie": ("ust", "Kapüşonlu", ["hoodie", "hooded sweatshirt"]),
    "esofmanust": ("ust", "Eşofman üstü", ["track jacket", "tracksuit top"]),
    # Dış giyim
    "ceket": ("dis", "Ceket", ["jacket"]),
    "blazer": ("dis", "Blazer", ["blazer"]),
    "mont": ("dis", "Mont", ["winter coat", "down jacket", "puffer jacket"]),
    "kaban": ("dis", "Kaban", ["wool overcoat", "pea coat"]),
    "hirka": ("dis", "Hırka", ["cardigan"]),
    "yelek": ("dis", "Yelek", ["vest", "gilet"]),
    "trenckot": ("dis", "Trençkot", ["trench coat"]),
    # Alt giyim
    "pantolon": ("alt", "Pantolon", ["trousers", "pants"]),
    "jean": ("alt", "Jean", ["jeans", "denim pants"]),
    "esofman": ("alt", "Eşofman altı", ["sweatpants", "track pants"]),
    "tayt": ("alt", "Tayt", ["leggings"]),
    "sort": ("alt", "Şort", ["shorts"]),
    "etek": ("alt", "Etek", ["skirt"]),
    # Tek parça
    "elbise": ("tek", "Elbise", ["dress"]),
    "tulum": ("tek", "Tulum", ["jumpsuit", "overalls"]),
    "takim elbise": ("tek", "Takım elbise", ["suit"]),
    # Ayakkabı
    # Ayakkabı İngilizce karşılıkları ölçümle seçildi (ML_DENEYLERI.md §14):
    # "slide sandals" terliği sandaletten, "velcro sneakers" çocuk
    # spor ayakkabılarını klasik ayakkabıdan ayırır.
    "sneaker": ("ayakkabi", "Sneaker", ["sneakers", "trainers", "velcro sneakers"]),
    "ayakkabi": ("ayakkabi", "Klasik ayakkabı", ["dress shoes", "oxford shoes"]),
    "loafer": ("ayakkabi", "Loafer/babet", ["loafers", "ballet flats"]),
    "topuklu": ("ayakkabi", "Topuklu", ["high heels"]),
    "bot": ("ayakkabi", "Bot", ["ankle boots", "boots"]),
    "cizme": ("ayakkabi", "Çizme", ["knee-high boots"]),
    "sandalet": ("ayakkabi", "Sandalet", ["sandals", "strappy sandals"]),
    "terlik": ("ayakkabi", "Terlik", ["slippers", "house slippers", "slide sandals", "flip-flops"]),
    # Aksesuar
    "sapka": ("aksesuar", "Şapka", ["hat", "cap"]),
    "bere": ("aksesuar", "Bere", ["beanie"]),
    # Atkı (kışlık, boyuna) ve şal (tesettür şalı/eşarbı) ayrı alt türlerdir:
    # tesettür ayarı açıkken her kombine şal eklenir, atkı ise soğukta.
    # "sal" anahtarı eskiden ikisini birden tutuyordu; eski kayıtlar
    # migration ile "atki"ya taşındı (bkz. alembic d6e7f8a9b0c1).
    "atki": ("aksesuar", "Atkı", ["knitted winter scarf", "wool scarf", "scarf", "folded scarf"]),
    "sal": ("aksesuar", "Şal", ["hijab", "headscarf", "silk headscarf", "shawl", "folded silk scarf"]),
    "kemer": ("aksesuar", "Kemer", ["belt"]),
    "canta": ("aksesuar", "Çanta", ["bag", "handbag"]),
    # İç giyim
    "ic camasir": ("ic", "İç çamaşırı", ["underwear", "lingerie"]),
    "corap": ("ic", "Çorap", [
        "socks", "a pair of socks", "socks worn on feet", "knitted socks",
        "a pair of socks lying flat", "folded socks",
    ]),
    # Külotlu çorap: etek/elbise altına (iş dahil) giyilir; tayttan ayrı tutulur
    # çünkü tayt işe, külotlu çorap spora uygun değildir.
    "kulotlu corap": ("ic", "Külotlu çorap", ["pantyhose", "sheer nylon tights"]),
}

# Kategoriye göre otomatik işaretlenen özellikler (kullanıcı formda değiştirebilir).
# Açık ayakkabılar ve şort yağmura dayanıksız; gömlek ve etek ütü ister
# (yeni eklenen parça ütülenmiş kabul edilir); çizme kışlıktır.
RAIN_SENSITIVE_DEFAULT = {"sandalet", "loafer", "terlik", "sort"}
IRONING_DEFAULT = {"gomlek", "etek"}
WINTER_DEFAULT = {"cizme"}


def category_defaults(category: str) -> dict:
    """Alt türe göre varsayılan bayraklar: rain_sensitive, needs_ironing, is_ironed.

    Season burada değil (analysis.suggest_season); yalnızca bayraklar.
    """
    key = subtype_key(category) or category
    iron = key in IRONING_DEFAULT
    return {
        "rain_sensitive": key in RAIN_SENSITIVE_DEFAULT,
        "needs_ironing": iron,
        "is_ironed": iron,
    }

# Taksonomide alt tür olarak bulunmayan ama eski kayıtlarda / kurallarda
# geçen adlar (normalize edilmiş) -> ana kategori. Bilinçli geriye dönük liste.
LEGACY_MAIN: dict[str, str] = {
    "tisort": "ust",
    "top": "ust",
    "body": "ust",
    "kapusonlu": "ust",
    "kot": "alt",
    "dress": "tek",
    "taki": "aksesuar",
    "gozluk": "aksesuar",
    "iccamasiri": "ic",
    "pijama": "ic",
    "gecelik": "ic",
    "mayo": "ic",
}

# normalize edilmiş ad -> alt tür anahtarı
_NORMALIZED: dict[str, str] = {normalize_category(k): k for k in SUBTYPES}
# Görünen adı anahtardan farklı olan alt türler: yeni ad da aynı anahtara bağlanır.
_NORMALIZED[normalize_category("Kolsuz bluz")] = "atlet"
# Eski birleşik etiket ("Şal/atkı") ve eşarp: eskiler atkıya, eşarp şala.
_NORMALIZED[normalize_category("Şal/atkı")] = "atki"
_NORMALIZED[normalize_category("Eşarp")] = "sal"


def subtype_key(name: str) -> Optional[str]:
    """Serbest yazılmış adı taksonomideki alt tür anahtarına çevirir."""
    return _NORMALIZED.get(normalize_category(name))


def main_of(subtype: str) -> str:
    """Alt türün ana kategorisi; tanınmazsa 'diger'."""
    key = subtype_key(subtype)
    if key is not None:
        return SUBTYPES[key][0]
    return LEGACY_MAIN.get(normalize_category(subtype), FALLBACK_MAIN)


def subtypes_of(main: str) -> list[str]:
    """Ana kategorideki alt tür anahtarları (tanımlanma sırasıyla)."""
    return [k for k, (m, _, _) in SUBTYPES.items() if m == main]


def label_of(key: str) -> str:
    """Alt tür veya ana kategori anahtarının Türkçe etiketi."""
    if key in MAIN_CATEGORIES:
        return MAIN_CATEGORIES[key]
    sub = subtype_key(key)
    if sub is not None:
        return SUBTYPES[sub][1]
    return key


def english_labels(subtype: str) -> list[str]:
    return SUBTYPES[subtype][2]


def is_valid_main(main: Optional[str]) -> bool:
    return main in MAIN_CATEGORIES


# Aksesuar alt türleri (normalize edilmiş) + eski kural adları (takı/gözlük).
ACCESSORY_SUBTYPES: set[str] = {
    normalize_category(k) for k in subtypes_of("aksesuar")
} | {"taki", "gozluk"}

# Ayakkabı alt türleri (normalize edilmiş).
SHOE_SUBTYPES: set[str] = {normalize_category(k) for k in subtypes_of("ayakkabi")}

# clothing-dataset-small sınıfı -> (ana kategori, kabul edilen alt türler).
DATASET_MAP: dict[str, tuple[str, set[str]]] = {
    "t-shirt": ("ust", {"tshirt", "polo", "atlet"}),
    "tshirt": ("ust", {"tshirt", "polo", "atlet"}),
    "longsleeve": ("ust", {"uzunkollu", "kazak", "sweatshirt", "hoodie", "esofmanust"}),
    "shirt": ("ust", {"gomlek", "bluz"}),
    "outwear": ("dis", set(subtypes_of("dis"))),
    "pants": ("alt", {"pantolon", "jean", "esofman", "tayt"}),
    "shorts": ("alt", {"sort"}),
    "skirt": ("alt", {"etek"}),
    "dress": ("tek", {"elbise", "tulum"}),
    "shoes": ("ayakkabi", set(subtypes_of("ayakkabi"))),
    "hat": ("aksesuar", {"sapka", "bere"}),
}


# Baskın alt tür kuralı: tek bir alt tür, toplamla kazanan ana kategorinin
# (ham) olasılık toplamının bu oranına ulaşıyorsa ana kategori o alt türünkü
# olur. Az alt türlü ana kategoriler (takım elbise: "tek") çok alt türlü
# rakiplerine (blazer + kaban + trençkot: "dis") toplamda yenilmesin diye.
# 0.70 ölçümle seçildi (ML_DENEYLERI.md §16); 1.0 ve üstü kuralı kapatır.
DOMINANT_SUBTYPE_RATIO = 0.70


def hierarchical_prediction(subtypes: list[str], probs: list[float], k: int = 3) -> dict:
    """Alt tür olasılıklarından iki seviyeli tahmin (model gerektirmez).

    Ana kategori olasılığı = o ana kategorideki alt türlerin olasılık toplamı,
    ardından ana kategori puanları toplamı 1 olacak şekilde normalize edilir
    (main_candidates her zaman 0..1 aralığındadır). Ortalama, maksimum ve
    n'e bölünmüş toplam da denendi; toplam en iyi sonucu verdi
    (bkz. ML_DENEYLERI.md, bölüm 15).
    Baskın alt tür kuralı (DOMINANT_SUBTYPE_RATIO): en olası tek alt tür,
    kazanan ana kategorinin toplamının bu oranına ulaşırsa kendi ana
    kategorisi seçilir ve main_candidates'in başına alınır.
    Alt tür = seçilen ana kategorinin içindeki en olası alt tür.
    Dönüş: {main_category, main_candidates (ilk 3), category,
    category_confidence, category_candidates (seçilen ana içinden ilk k)}.
    """
    main_scores: dict[str, float] = {}
    for key, p in zip(subtypes, probs):
        main = main_of(key)
        main_scores[main] = main_scores.get(main, 0.0) + float(p)
    best_main = max(main_scores, key=main_scores.get)
    if subtypes:
        top_key, top_p = max(zip(subtypes, probs), key=lambda kv: float(kv[1]))
        top_main = main_of(top_key)
        if top_main != best_main and float(top_p) >= DOMINANT_SUBTYPE_RATIO * main_scores[best_main]:
            best_main = top_main
    total = sum(main_scores.values())
    if total > 0:
        main_scores = {m: v / total for m, v in main_scores.items()}
    mains = sorted(main_scores.items(), key=lambda kv: (kv[0] == best_main, kv[1]), reverse=True)
    inside = sorted(
        ((key, float(p)) for key, p in zip(subtypes, probs) if main_of(key) == best_main),
        key=lambda kv: kv[1],
        reverse=True,
    )
    return {
        "main_category": best_main,
        "main_candidates": mains[:3],
        "category": inside[0][0],
        "category_confidence": inside[0][1],
        "category_candidates": inside[:k],
    }


def resolve_main_category(category: str, requested: Optional[str] = None) -> str:
    """Kayıt için ana kategori: sunucuda alt türden hesaplanır.

    Alt tür taksonomide tanınmıyorsa ('diger') ve istemci geçerli bir ana
    kategori gönderdiyse o saklanır; böylece serbest yazılmış bir alt tür de
    doğru gruba girer. Tanınan alt türde istemcinin değeri yok sayılır.
    """
    main = main_of(category)
    if main == FALLBACK_MAIN and requested and is_valid_main(requested):
        return requested
    return main
