from exp_adapter import *
tp, tX, ty, tc = load_test(); vp, vX, vy, vc = load_indomain()
m = cc(); T = m._get_text_features().float().cpu()[[m.CATEGORIES.index(k) for k in SHOES]]
import random
idx = list(range(len(vy))); random.Random(0).shuffle(idx); folds = [idx[i::5] for i in range(5)]
for wd in [1e-3]:
  for a in [0, 0.25, 0.5, 1, 2, 4, None]:
    ok = 0
    for f in folds:
        tr = [i for i in idx if i not in f]
        W = train_lp(vX[tr], [vy[i] for i in tr], wd=wd)
        with torch.no_grad(): l = W(vX[f])
        lg = l if a is None else zs_logits(vX[f],T)+a*l
        ok += sum(SHOES[j]==vy[i] for j,i in zip(lg.argmax(-1).tolist(), f))
    W = train_lp(vX, vy, wd=wd)
    with torch.no_grad(): l = W(tX)
    lg = l if a is None else zs_logits(tX,T)+a*l
    t = accuracy(lg, ty, tc)
    print(f"a={a}: CV val {ok/len(vy):.1%}  test {t[0]:.1%} (emin {t[1]:.1%})")
