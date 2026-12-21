"""Son seçim: 5 tohum x 5 katlı çapraz doğrulama, yalnızca 224'lük in-domain set. Test bakılmaz."""
import csv, random
from exp_adapter import *
vp, vX, vy, vc = load_indomain()
m = cc(); T = m._get_text_features().float().cpu()[[m.CATEGORIES.index(k) for k in SHOES]]
clean = list(csv.DictReader(open(WORK / "openverse_clean.csv", encoding="utf-8")))
_, cX = encode_paths([r["path"] for r in clean], "openverse"); cy = [r["label"] for r in clean]
res = {}
for extra in ["yok", "openverse_temiz"]:
    for a in [0, 0.5, 1, 2, 3, 4]:
        accs = []
        for seed in range(5):
            idx = list(range(len(vy))); random.Random(seed).shuffle(idx); folds = [idx[i::5] for i in range(5)]
            ok = 0
            for f in folds:
                tr = [i for i in idx if i not in f]
                X = vX[tr] if extra == "yok" else torch.cat([vX[tr], cX])
                y = [vy[i] for i in tr] + ([] if extra == "yok" else cy)
                lg = zs_logits(vX[f], T)
                if a:
                    torch.manual_seed(seed); W = train_lp(X, y)
                    with torch.no_grad(): lg = lg + a * W(vX[f])
                ok += sum(SHOES[j] == vy[i] for j, i in zip(lg.argmax(-1).tolist(), f))
            accs.append(ok / len(vy))
        res[(extra, a)] = sum(accs) / len(accs)
        print(f"{extra:16s} a={a}: CV ort {res[(extra,a)]:.1%}  ({' '.join(f'{x:.1%}' for x in accs)})", flush=True)
best = max(res, key=res.get); print("SECILEN", best, f"{res[best]:.1%}")
