import random, sys
from exp_adapter import *
tp, tX, ty, tc = load_test(); vp, vX, vy, vc = load_indomain()
m = cc(); T = m._get_text_features().float().cpu()[[m.CATEGORIES.index(k) for k in SHOES]]
extra = {"yok": (torch.zeros(0, 512), [])}
o = torch.load(FEATS / "openverse_train.pt"); extra["openverse"] = (o["X"], o["y"])
idx = list(range(len(vy))); random.Random(0).shuffle(idx); folds = [idx[i::5] for i in range(5)]
def fit(Xd, yd, Xe, ye, rep):
    X = torch.cat([Xd.repeat(rep, 1), Xe]); y = yd * rep + ye
    return train_lp(X, y, wd=1e-3)
for ename, (Xe, ye) in extra.items():
  for rep in ([1] if ename == "yok" else [1, 3, 6]):
    for a in [0.5, 1, 2, 4]:
        ok = 0
        for f in folds:
            tr = [i for i in idx if i not in f]
            W = fit(vX[tr], [vy[i] for i in tr], Xe, ye, rep)
            with torch.no_grad(): lg = zs_logits(vX[f], T) + a * W(vX[f])
            ok += sum(SHOES[j] == vy[i] for j, i in zip(lg.argmax(-1).tolist(), f))
        W = fit(vX, vy, Xe, ye, rep)
        with torch.no_grad(): lg = zs_logits(tX, T) + a * W(tX)
        t = accuracy(lg, ty, tc)
        print(f"{ename:9s} rep={rep} a={a}: CV val {ok/len(vy):.1%}  test {t[0]:.1%} (emin {t[1]:.1%})", flush=True)
