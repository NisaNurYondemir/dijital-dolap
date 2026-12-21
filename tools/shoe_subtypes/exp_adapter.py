"""Ayakkabı alt türü: zero-shot + internet görselleriyle eğitilen adaptör.

Yöntemler (hepsi yalnızca ayakkabı içi seçimde):
  zs        : mevcut zero-shot (metin prototipleri)
  lp        : 8 sınıflı lojistik regresyon (internet görselleri)
  zs+lp(a)  : 100*cos(metin) + a * lp logitleri
  tip(a,b)  : Tip-Adapter önbellek modeli: zs + a * exp(-b(1-cos)) @ onehot
Hiperparametreler yalnızca val (224, in-domain, elle etiketli) ile seçilir.
"""
import csv
import sys

import torch
from common import *

torch.manual_seed(0)


def load_source(name):
    d = WORK / name
    rows = list(csv.DictReader(open(d / "sources.csv", encoding="utf-8")))
    keep_rows = [r for r in rows if (d / r["file"]).exists()]
    paths = [str(d / r["file"]) for r in keep_rows]
    lab = {str(d / r["file"]): r["label"] for r in keep_rows}
    keep, X = encode_paths(paths, name)
    return keep, X, [lab[p] for p in keep]


def onehot(y):
    Y = torch.zeros(len(y), len(SHOES))
    for i, l in enumerate(y):
        Y[i, SHOES.index(l)] = 1
    return Y


def train_lp(X, y, wd=1e-3, epochs=300, init=None):
    W = torch.nn.Linear(X.shape[1], len(SHOES))
    if init is not None:
        with torch.no_grad():
            W.weight.copy_(init * 10); W.bias.zero_()
    opt = torch.optim.AdamW(W.parameters(), lr=1e-2, weight_decay=wd)
    t = torch.tensor([SHOES.index(l) for l in y])
    # sınıf dengesi
    cnt = torch.bincount(t, minlength=len(SHOES)).float().clamp(min=1)
    wts = (cnt.sum() / cnt) / len(SHOES)
    for _ in range(epochs):
        opt.zero_grad()
        loss = torch.nn.functional.cross_entropy(W(X), t, weight=wts)
        loss.backward(); opt.step()
    return W


def zs_logits(X, T):
    return 100 * X @ T.T


def accuracy(logits, y, conf=None):
    pred = [SHOES[i] for i in logits.argmax(-1)]
    ok = [a == b for a, b in zip(pred, y)]
    out = sum(ok) / len(ok)
    if conf:
        e = [o for o, c in zip(ok, conf) if c == "emin"]
        return out, sum(e) / len(e)
    return out, None


def dedupe(trX, trP, trY, refs, thr=0.95):
    """Eval görsellerine (test + val) çok benzeyen eğitim görsellerini atar."""
    R = torch.cat(refs)
    s = (trX @ R.T).max(1).values
    keep = (s < thr)
    dropped = [p for p, k in zip(trP, keep) if not k]
    return trX[keep], [p for p, k in zip(trP, keep) if k], [l for l, k in zip(trY, keep) if k], dropped
