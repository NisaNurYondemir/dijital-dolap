import torch
from common import *

tp, tX, ty, tc = load_test()
vp, vX, vy, vc = load_indomain()
m = cc()
T = m._get_text_features().float().cpu()
idx = [m.CATEGORIES.index(k) for k in SHOES]
def acc(X, y):
    p = (100 * X @ T.T).softmax(-1)[:, idx].argmax(-1)
    pred = [SHOES[i] for i in p]
    return sum(a == b for a, b in zip(pred, y)) / len(y), pred
a, _ = acc(tX, ty); print("test73 zero-shot", a)
a, pred = acc(vX, vy); print("indomain224 zero-shot", a)
from collections import Counter
print(sorted(Counter(zip(vy, pred)).items()))
# yakin kopyalar: indomain vs test
S = vX @ tX.T
mx, j = S.max(1)
for i in (mx > 0.93).nonzero().flatten().tolist():
    print("kopya?", round(float(mx[i]), 3), vp[i].split('/')[-1], tp[int(j[i])].split('\\')[-1], vy[i], ty[int(j[i])])
