"""Ayakkabı alt türü için istem (prompt) varyantları; yalnızca ayakkabı içi seçimde kullanılır.
Seçim 224'lük elle etiketli in-domain sette yapılır; test73 yalnızca rapor içindir."""
import clip
import torch
from common import *

tp, tX, ty, tc = load_test()
vp, vX, vy, vc = load_indomain()
m = cc()

BASE_T = ["a photo of a {}", "a photo of a {}, a piece of clothing", "a close-up photo of a {}",
          "a product photo of a {} on a white background", "a person wearing a {}"]
SHOE_T = ["a photo of a pair of {}", "a photo of {} on the floor", "a close-up photo of a pair of {}",
          "a product photo of {} on a white background", "a photo of a person wearing {}",
          "a photo of used {} at home"]
BASE_L = {k: m.ENGLISH_LABELS[k] for k in SHOES}
RICH_L = {
    "sneaker": ["sneakers", "trainers", "velcro sneakers", "athletic shoes", "canvas sneakers"],
    "ayakkabi": ["dress shoes", "oxford shoes", "derby shoes", "lace-up leather shoes"],
    "loafer": ["loafers", "ballet flats", "flat slip-on shoes", "moccasins"],
    "topuklu": ["high heels", "high heel pumps", "stiletto heels", "heeled shoes"],
    "bot": ["ankle boots", "boots", "winter boots", "snow boots", "chelsea boots"],
    "cizme": ["knee-high boots", "tall boots"],
    "sandalet": ["sandals", "strappy sandals", "open-toe sandals with straps"],
    "terlik": ["slippers", "house slippers", "slide sandals", "flip-flops", "clogs"],
}


def text_feats(labels, templates):
    out = []
    for k in SHOES:
        ps = [t.format(n) for n in labels[k] for t in templates]
        with torch.no_grad():
            f = m.model.encode_text(clip.tokenize(ps).to(m.device)).float()
        f = f / f.norm(dim=-1, keepdim=True)
        mean = f.mean(0); out.append(mean / mean.norm())
    return torch.stack(out).cpu()


def acc(T, X, y, conf=None):
    pred = [SHOES[i] for i in (X @ T.T).argmax(-1)]
    ok = [a == b for a, b in zip(pred, y)]
    r = sum(ok) / len(ok)
    if conf:
        e = [o for o, c in zip(ok, conf) if c == "emin"]
        return r, sum(e) / len(e)
    return r, None


if __name__ == "__main__":
    variants = {
        "mevcut (base etiket, base sablon)": (BASE_L, BASE_T),
        "base etiket + ayakkabi sablonu": (BASE_L, SHOE_T),
        "zengin etiket + base sablon": (RICH_L, BASE_T),
        "zengin etiket + ayakkabi sablonu": (RICH_L, SHOE_T),
        "zengin etiket + iki sablon": (RICH_L, BASE_T + SHOE_T),
    }
    for name, (L, Tm) in variants.items():
        T = text_feats(L, Tm)
        v, ve = acc(T, vX, vy, vc); t, te = acc(T, tX, ty, tc)
        print(f"{name:40s} val {v:.1%} (emin {ve:.1%})   test {t:.1%} (emin {te:.1%})")
