import csv
from exp_adapter import *
tp, tX, ty, tc = load_test(); vp, vX, vy, vc = load_indomain()
rows = list(csv.DictReader(open(WORK / "openverse_filtered.csv", encoding="utf-8")))
import sys
if len(sys.argv) > 1:  # elle ayıklanmış liste
    bad = set(l.strip() for l in open(sys.argv[1], encoding="utf-8") if l.strip())
    rows = [r for r in rows if r["path"] not in bad]
op, oX = encode_paths([r["path"] for r in rows], "openverse")
oy = [r["label"] for r in rows]
oX, op, oy, dr = dedupe(oX, op, oy, [tX, vX]); print("openverse", len(oy), "kopya atilan", len(dr), dr[:5])
m = cc(); T = m._get_text_features().float().cpu()[[m.CATEGORIES.index(k) for k in SHOES]]
def rep(name, fv, ft):
    v = accuracy(fv, vy, vc); t = accuracy(ft, ty, tc)
    print(f"{name:28s} val {v[0]:.1%} (emin {v[1]:.1%})  test {t[0]:.1%} (emin {t[1]:.1%})")
rep("zs", zs_logits(vX, T), zs_logits(tX, T))
for wd in [1e-3]:
    W = train_lp(oX, oy, wd=wd)
    with torch.no_grad(): lv, lt = W(vX), W(tX)
    rep("lp", lv, lt)
    for a in [0.25, 0.5, 1, 2, 4]:
        rep(f" zs+{a}*lp", zs_logits(vX,T)+a*lv, zs_logits(tX,T)+a*lt)
torch.save({"X": oX, "y": oy, "p": op}, FEATS / "openverse_train.pt")
