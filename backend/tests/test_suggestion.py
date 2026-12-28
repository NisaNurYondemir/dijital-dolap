import random
from types import SimpleNamespace

from suggestion import group_of, suggest_outfits


def item(category, hue=0, sat=80, light=50, season="tum", wearable=True):
    return SimpleNamespace(
        category=category, season=season,
        hue=hue, saturation=sat, lightness=light, is_wearable=wearable,
    )


def rng():
    return random.Random(0)


def test_group_of_normalizes_names():
    assert group_of("T-Shirt") == "ust"
    assert group_of("TİŞÖRT") == "ust"
    assert group_of("Pantolon") == "alt"
    assert group_of("ELBİSE") == "elbise"
    assert group_of("Ayakkabı") == "ayakkabi"
    assert group_of("şapka") is None


def test_new_clip_categories_are_mapped():
    # CLIP bu iki kategoriyi tahmin edebiliyor; öneri motoru da tanımalı.
    assert group_of("hoodie") == "ust"
    assert group_of("takim elbise") == "elbise"


def test_best_combination_first():
    red_top = item("tshirt", hue=0)
    black_pants = item("pantolon", hue=0, sat=0, light=5)   # nötr -> 1.0
    green_pants = item("pantolon", hue=120)                 # triad -> 0.8
    result = suggest_outfits([red_top, green_pants, black_pants], include_shoes=False, rng=rng())
    assert len(result) == 2
    assert result[0].score == 1.0
    assert black_pants in result[0].items


def test_dirty_items_are_excluded():
    top = item("tshirt", wearable=False)
    pants = item("pantolon")
    assert suggest_outfits([top, pants], include_shoes=False, rng=rng()) == []


def test_season_filter_keeps_all_season_items():
    kis_top = item("kazak", season="kis")
    tum_pants = item("pantolon", season="tum")
    assert suggest_outfits([kis_top, tum_pants], season="yaz", include_shoes=False, rng=rng()) == []
    assert len(suggest_outfits([kis_top, tum_pants], season="kis", include_shoes=False, rng=rng())) == 1


def test_dress_is_a_single_piece_outfit():
    result = suggest_outfits([item("elbise")], include_shoes=False, rng=rng())
    assert len(result) == 1
    assert result[0].score == 1.0


def test_shoes_are_added_when_available():
    clothes = [item("tshirt"), item("pantolon"), item("sneaker", sat=0, light=95)]
    assert len(suggest_outfits(clothes, rng=rng())[0].items) == 3
    assert len(suggest_outfits(clothes, include_shoes=False, rng=rng())[0].items) == 2


def test_unknown_category_is_ignored():
    assert suggest_outfits([item("sapka"), item("tshirt")], include_shoes=False, rng=rng()) == []


def test_limit():
    clothes = [item("tshirt", hue=h) for h in (0, 60, 120)] + [item("pantolon")]
    assert len(suggest_outfits(clothes, limit=2, include_shoes=False, rng=rng())) == 2

def test_group_of_uses_taxonomy_for_tracksuits():
    assert group_of("esofman") == "alt"
    assert group_of("esofmanust") == "ust"
    assert group_of("mont") == "dis"
    assert group_of("tulum") == "elbise"
    assert group_of("corap") is None
    assert group_of("kemer") is None


def test_group_of_prefers_stored_main_category():
    # Taksonomide olmayan alt tür, kayıtlı ana kategoriyle doğru yuvaya düşer.
    assert group_of("kimono", "dis") == "dis"
    assert group_of("kimono") is None
    # 'diger' veya geçersiz değer: taksonomiye geri dönülür.
    assert group_of("jean", "diger") == "alt"
    assert group_of("jean", "uydurma") == "alt"


def test_accessory_categories_include_shoes():
    from suggestion import ACCESSORY_CATEGORIES
    assert {"sapka", "kemer", "sneaker", "ayakkabi", "loafer"} <= ACCESSORY_CATEGORIES


def test_top_suggestions_do_not_reuse_the_same_top():
    # Siyah tişört her pantolonla 1.0 alır; yine de ilk 3 öneri aynı
    # tişörtün üç farklı pantolonla eşleşmesi olmamalı.
    black_top = item("tshirt", sat=0, light=5)
    other_tops = [item("gomlek", hue=h) for h in (0, 120)]
    pants = [item("pantolon", sat=0, light=l) for l in (5, 20, 35)]
    result = suggest_outfits([black_top, *other_tops, *pants], limit=3,
                             include_shoes=False, rng=rng())
    tops = [s.items[0] for s in result]
    assert len({id(t) for t in tops}) == 3


def test_offset_pages_do_not_overlap():
    tops = [item("tshirt", hue=h) for h in (0, 40, 80, 160, 200, 300)]
    bottoms = [item("pantolon", sat=0, light=l) for l in (5, 30, 60, 95)]
    clothes = tops + bottoms
    first = suggest_outfits(clothes, limit=5, include_shoes=False, rng=random.Random(1))
    second = suggest_outfits(clothes, limit=5, offset=5, include_shoes=False,
                             rng=random.Random(1))
    key = lambda s: tuple(sorted(id(i) for i in s.items))  # noqa: E731
    assert len(second) == 5
    assert not {key(s) for s in first} & {key(s) for s in second}
