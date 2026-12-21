import random
from collections import defaultdict, Counter
from exp_adapter import *
rows = [l.rstrip("\n").split("\t") for l in open(WORK / "domsim_top80.txt", encoding="utf-8")]
by = defaultdict(list)
for p, l in rows: by[l].append(p)
bad = set()
for line in open(WORK / "clean_bad.txt", encoding="utf-8"):
    l, *ix = line.split()
    for i in ix: bad.add(by[l][int(i)])
clean = [(p, l) for p, l in rows if p not in bad]
with open(WORK / "openverse_clean.csv", "w", encoding="utf-8") as f:
    f.write("path,label\n"); [f.write(f"{p},{l}\n") for p, l in clean]
print("temiz", len(clean), Counter(l for _, l in clean))
tp, tX, ty, tc = load_test(); vp, vX, vy, vc = load_indomain()
m = cc(); T = m._get_text_features().float().cpu()[[m.CATEGORIES.index(k) for k in SHOES]]
cp, cX = encode_paths([p for p, _ in clean], "openverse"); cy = [l for _, l in clean]
idx = list(range(len(vy))); random.Random(0).shuffle(idx); folds = [idx[i::5] for i in range(5)]
for use_dom in [False, True]:
  for a in [0.5, 1, 2, 4]:
    if use_dom:
        ok = 0
        for f in folds:
            tr = [i for i in idx if i not in f]
            W = train_lp(torch.cat([vX[tr], cX]), [vy[i] for i in tr] + cy)
            with torch.no_grad(): lg = zs_logits(vX[f], T) + a * W(vX[f])
            ok += sum(SHOES[j] == vy[i] for j, i in zip(lg.argmax(-1).tolist(), f))
        cv = ok / len(vy); W = train_lp(torch.cat([vX, cX]), vy + cy)
    else:
        W = train_lp(cX, cy)
        with torch.no_grad(): cv = accuracy(zs_logits(vX, T) + a * W(vX), vy)[0]
    with torch.no_grad(): t = accuracy(zs_logits(tX, T) + a * W(tX), ty, tc)
    print(f"dom={use_dom} a={a}: val {cv:.1%}  test {t[0]:.1%} (emin {t[1]:.1%})", flush=True)
