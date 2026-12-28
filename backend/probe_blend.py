"""Zero-shot olasılıkları ile eğitilmiş kategori katmanının birleştirilmesi.

Uygulama (clip_category), eğitim/ölçüm betiği (scripts/train_category_probe)
ve rapor defteri aynı fonksiyonu kullanır.

Katman yalnızca eğitimde gördüğü alt türler hakkında bilgi taşır. Bu yüzden
yalnızca o türlerin zero-shot'taki toplam payını (M) kendi içinde yeniden
dağıtır; görmediği türlerin (ör. takım elbise, çorap) olasılığı değişmez:

    bilinen tür k:   p'(k) = M * p(k) q(k)^w / sum_j p(j) q(j)^w
    bilinmeyen tür:  p'(u) = p(u)
"""
import numpy as np

EPS = 1e-9      # log(0) olmasın


def blend(zero_shot, probe_log, columns, weight: float = 1.0) -> np.ndarray:
    """Birleşik olasılıklar (N x tür ya da tek vektör).

    zero_shot: bütün alt türlerin olasılıkları; toplamı 1.
    probe_log: katmanın log-olasılıkları, `columns` sırasıyla.
    columns:   katmanın bildiği alt türlerin zero_shot'taki sütunları.
    """
    out = np.array(zero_shot, dtype=np.float64)
    known = out[..., columns]
    mass = known.sum(axis=-1, keepdims=True)
    score = np.log(np.maximum(known, EPS)) + weight * np.asarray(probe_log, dtype=np.float64)
    score = np.exp(score - score.max(axis=-1, keepdims=True))
    out[..., columns] = mass * score / score.sum(axis=-1, keepdims=True)
    return out
