"""Kategori probunu zero-shot tahminle birleştirme (CLIP modeli gerekmez)."""
import torch


def combine_probabilities(zero_shot: torch.Tensor, probe_log: torch.Tensor,
                          columns, weight: float) -> torch.Tensor:
    """Zero-shot (..., N) ile probun log-olasılıklarını (..., K) birleştirir.

    Prob yalnızca eğitiminde gördüğü alt türler (columns) arasında karar verir:
    bu türlerin zero-shot olasılık toplamı aralarında yeniden paylaştırılır.
    Görmediği türler (takım elbise, tulum, çorap...) zero-shot olasılığını
    aynen korur; prob onlar hakkında bir şey bilmediği için puanlarını da
    düşürmez.
    """
    known = zero_shot[..., columns]
    blended = (known.clamp_min(1e-9).log() + weight * probe_log).softmax(dim=-1)
    out = zero_shot.clone()
    out[..., columns] = blended * known.sum(dim=-1, keepdim=True)
    return out
