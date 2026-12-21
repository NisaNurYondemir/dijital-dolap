"""Açgözlü (greedy) eş anlamlı ekleme: yalnızca val (224) ile seçilir, test sadece raporlanır."""
import copy
from exp_prompts import *

CAND = {
    "sneaker": ["athletic shoes", "canvas sneakers", "running shoes", "kids sneakers"],
    "ayakkabi": ["derby shoes", "lace-up leather shoes", "brogues", "leather shoes"],
    "loafer": ["flat slip-on shoes", "moccasins", "flat shoes", "mary jane shoes", "espadrilles"],
    "topuklu": ["high heel pumps", "stiletto heels", "heeled shoes", "pumps", "platform heels", "women's heels"],
    "bot": ["winter boots", "snow boots", "chelsea boots", "kids winter boots", "lace-up boots"],
    "cizme": ["tall boots", "over-the-knee boots"],
    "sandalet": ["open-toe sandals with straps", "sport sandals", "flat sandals"],
    "terlik": ["clogs", "crocs", "flip flops", "slides"],
}
L = copy.deepcopy(BASE_L)
cur = acc(text_feats(L, BASE_T), vX, vy)[0]
print(f"baslangic val {cur:.1%}")
improved = True
while improved:
    improved = False
    best = None
    for k, cands in CAND.items():
        for c in cands:
            if c in L[k]:
                continue
            L2 = copy.deepcopy(L); L2[k] = L[k] + [c]
            a = acc(text_feats(L2, BASE_T), vX, vy)[0]
            if a >= cur + 2 / len(vy) - 1e-9 and (best is None or a > best[0]):
                best = (a, k, c)
    if best:
        cur = best[0]; L[best[1]] = L[best[1]] + [best[2]]; improved = True
        T = text_feats(L, BASE_T)
        print(f"+ {best[1]}: {best[2]!r} -> val {cur:.1%}, test {acc(T, tX, ty)[0]:.1%}")
print({k: v for k, v in L.items() if v != BASE_L[k]})
