import random
from exp_adapter import *
tp, tX, ty, tc = load_test(); vp, vX, vy, vc = load_indomain()
m = cc(); T = m._get_text_features().float().cpu()[[m.CATEGORIES.index(k) for k in SHOES]]
o = torch.load(FEATS / "openverse_train.pt"); oX, oy = o["X"], o["y"]
rank = (oX @ T.T).argsort(-1, descending=True)
idx = list(range(len(vy))); random.Random(0).shuffle(idx); folds = [idx[i::5] for i in range(5)]
for k in [1, 2, 3]:
    keep = [i for i in range(len(oy)) if SHOES.index(oy[i]) in rank[i, :k].tolist()]
    Xe, ye = oX[keep], [oy[i] for i in keep]
    for use_dom in [False, True]:
        for a in [0.5, 1, 2, 4]:
            ok = 0
            if use_dom:
                for f in folds:
                    tr = [i for i in idx if i not in f]
                    W = train_lp(torch.cat([vX[tr].repeat(3,1), Xe]), [vy[i] for i in tr]*3 + ye)
                    with torch.no_grad(): lg = zs_logits(vX[f], T) + a * W(vX[f])
                    ok += sum(SHOES[j] == vy[i] for j, i in zip(lg.argmax(-1).tolist(), f))
                W = train_lp(torch.cat([vX.repeat(3,1), Xe]), vy*3 + ye)
                cv = ok / len(vy)
            else:
                W = train_lp(Xe, ye)
                with torch.no_grad(): cv = accuracy(zs_logits(vX,T) + a*W(vX), vy)[0]
            with torch.no_grad(): t = accuracy(zs_logits(tX, T) + a * W(tX), ty, tc)
            print(f"top{k} n={len(ye)} dom={use_dom} a={a}: val {cv:.1%}  test {t[0]:.1%} (emin {t[1]:.1%})", flush=True)
