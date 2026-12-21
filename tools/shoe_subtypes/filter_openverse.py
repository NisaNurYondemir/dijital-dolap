"""Openverse görsellerini CLIP ile süzer: ana nesne ayakkabı mı?
Etiket sorgudan gelir; süzgeç alt türe BAKMAZ (yalnızca 'ayakkabı fotoğrafı mı')."""
import csv, clip, torch
from common import *
from taxonomy import main_of
m = cc()
d = WORK / "openverse"
rows = [r for r in csv.DictReader(open(d / "sources.csv", encoding="utf-8")) if (d / r["file"]).exists()]
paths = [str(d / r["file"]) for r in rows]
keep, X = encode_paths(paths, "openverse")
pos = ["a photo of a pair of shoes", "a photo of shoes", "a photo of a pair of slippers", "a photo of boots",
       "a photo of sandals", "a photo of high heels", "a product photo of a shoe"]
neg = ["a photo of people", "a photo of a person", "a photo of a landscape", "a photo of a building",
       "a drawing", "a cartoon", "a photo of bare feet", "a photo of a toy", "a photo of food", "a photo of socks",
       "a photo of a crowd", "a photo of an animal", "text", "a photo of a bag", "a photo of clothes"]
with torch.no_grad():
    Tp = m.model.encode_text(clip.tokenize(pos + neg).to(m.device)).float()
Tp = Tp / Tp.norm(dim=-1, keepdim=True)
P = (100 * X @ Tp.T).softmax(-1)
shoe_p = P[:, :len(pos)].sum(1)
full = (100 * X @ m._get_text_features().float().cpu().T).softmax(-1)
shoe_idx = [i for i, c in enumerate(m.CATEGORIES) if main_of(c) == "ayakkabi"]
main_p = full[:, shoe_idx].sum(1)
ok = (shoe_p >= 0.7) & (main_p >= 0.7)
lab = {str(d / r["file"]): r for r in rows}
with open(WORK / "openverse_filtered.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f); w.writerow(["path", "label", "license", "shoe_p", "main_p"])
    for p, o, s, mp in zip(keep, ok.tolist(), shoe_p.tolist(), main_p.tolist()):
        if o:
            w.writerow([p, lab[p]["label"], lab[p]["license"], f"{s:.2f}", f"{mp:.2f}"])
from collections import Counter
print("toplam", len(keep), "kalan", int(ok.sum()))
print(Counter(lab[p]["label"] for p, o in zip(keep, ok.tolist()) if o))
