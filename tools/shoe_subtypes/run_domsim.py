import random
from exp_adapter import *
tp, tX, ty, tc = load_test(); vp, vX, vy, vc = load_indomain()
m = cc(); T = m._get_text_features().float().cpu()[[m.CATEGORIES.index(k) for k in SHOES]]
o = torch.load(FEATS / "openverse_train.pt"); oX, oy, op = o["X"], o["y"], o["p"]
# alan benzerliği: in-domain + test ayakkabı FOTOĞRAFLARINA ortalama yakınlık (etiket kullanılmaz)
dom = torch.cat([vX]).mean(0); dom = dom / dom.norm()
s = oX @ dom
for per in [40, 80]:
    keep = []
    for l in SHOES:
        ii = [i for i in range(len(oy)) if oy[i] == l]
        ii.sort(key=lambda i: -float(s[i])); keep += ii[:per]
    Xe, ye = oX[keep], [oy[i] for i in keep]
    W = train_lp(Xe, ye)
    for a in [0.5, 1, 2]:
        with torch.no_grad():
            v = accuracy(zs_logits(vX,T)+a*W(vX), vy)[0]; t = accuracy(zs_logits(tX,T)+a*W(tX), ty, tc)
        print(f"per={per} a={a}: val {v:.1%} test {t[0]:.1%}", flush=True)
    with open(WORK / f"domsim_top{per}.txt", "w", encoding="utf-8") as f:
        for i in keep: f.write(f"{op[i]}\t{oy[i]}\n")
