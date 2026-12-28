"""Mağazada dene: henüz alınmamış bir parçanın dolapla uyumu.

Kullanıcı mağazada beğendiği parçanın fotoğrafını çeker; parça dolaba
kaydedilmeden, mevcut dolabıyla kurulabilecek en iyi kombinler ve bir
"uyum puanı" gösterilir. Kullanıcı alırsa parça normal yoldan kaydedilir,
vazgeçerse hiçbir yere yazılmaz (yalnızca geçici görsel silinir).

Yöntem: öneri motoru yeni parçanın yuvasında YALNIZCA yeni parçayla
çalıştırılır; böylece her öneri yeni parçayı içerir. Aksesuarlar (çanta,
atkı, şapka...) kombin yuvası olmadığından en iyi kombinlere eklenip
yeniden puanlanır.
"""
import random
from dataclasses import dataclass, field
from typing import Optional, Sequence

from outfit_scoring import score_outfit
from suggestion import (
    SUIT_SHIRTS, Suggestion, group_of_item, is_suit, normalize, suggest_outfits,
)

GOOD_SCORE = 0.65   # bu puanın üstündeki kombinler "iyi" sayılır


@dataclass
class TryResult:
    compatibility: float
    verdict: str
    matching_count: int
    suggestions: list[Suggestion] = field(default_factory=list)
    tips: list[str] = field(default_factory=list)


def _pool_for(new_item, wardrobe: Sequence) -> tuple[list, bool]:
    """Yeni parçanın yuvasını yalnız ona bırakan aday havuzu.

    Dönen: (havuz, dış giyim eklensin mi)
    """
    slot = group_of_item(new_item)
    others = [i for i in wardrobe if i.id != new_item.id]
    if slot in ("ust", "alt"):
        # Üst/alt deneniyorsa tek parçalar (elbise) yeni parçayı içermez.
        pool = [i for i in others if group_of_item(i) not in (slot, "elbise")]
    elif slot == "elbise":
        if is_suit(new_item):
            # Takım elbisenin altına gömlek gerekir; alt ve diğer tek parçalar çıkar.
            pool = [
                i for i in others
                if group_of_item(i) not in ("alt", "elbise")
                and (group_of_item(i) != "ust" or normalize(i.category) in SUIT_SHIRTS)
            ]
        else:
            pool = [i for i in others if group_of_item(i) not in ("ust", "alt", "elbise")]
    elif slot in ("ayakkabi", "dis"):
        pool = [i for i in others if group_of_item(i) != slot]
    else:
        return list(others), False
    return pool + [new_item], slot == "dis"


def _verdict(score: float, count: int) -> str:
    if count == 0:
        return "Dolabındaki parçalarla pek uyumlu kombin çıkmadı"
    if score >= 0.8:
        return "Dolabınla çok uyumlu"
    if score >= GOOD_SCORE:
        return "Dolabınla uyumlu"
    return "Dolabınla kısmen uyumlu"


def try_item(
    new_item,
    wardrobe: Sequence,
    limit: int = 6,
    occasion_type: Optional[str] = None,
    occasion_name: Optional[str] = None,
    weather=None,
    rng: Optional[random.Random] = None,
    prefs=None,
) -> TryResult:
    rng = rng or random.Random(0)
    pool, with_outer = _pool_for(new_item, wardrobe)
    slot = group_of_item(new_item)
    common = dict(
        rng=rng,
        occasion_type=occasion_type,
        occasion_name=occasion_name,
        weather=weather,
        prefs=prefs,
    )
    if slot is None:
        # Aksesuar: en iyi kombinlere eklenip yeniden puanlanır.
        base = suggest_outfits(pool, limit=limit, **common)
        results = []
        for s in base:
            items = list(s.items) + [new_item]
            scored = score_outfit(items, occasion_type)
            results.append(Suggestion(
                items=items,
                score=scored.score,
                color_score=scored.color_score,
                pattern_score=scored.pattern_score,
                occasion_score=scored.occasion_score,
                reasons=scored.reasons,
            ))
        results.sort(key=lambda s: s.score, reverse=True)
    else:
        results = suggest_outfits(
            pool, limit=limit, include_outerwear=with_outer, **common
        )

    top = results[:3]
    compatibility = round(sum(s.score for s in top) / len(top), 3) if top else 0.0
    # Kaç farklı dolap parçasıyla iyi kombin kurulabiliyor?
    partners = {
        i.id for s in results if s.score >= GOOD_SCORE
        for i in s.items if i is not new_item
    }
    tips = []
    if not results:
        tips.append("Bu parçayı tamamlayacak temiz parça bulunamadı "
                    "(ör. üst için alt, ayakkabı için üst ve alt, "
                    "takım elbise için gömlek)")
    return TryResult(
        compatibility=compatibility,
        verdict=_verdict(compatibility, len(results)),
        matching_count=len(partners),
        suggestions=results,
        tips=tips,
    )
