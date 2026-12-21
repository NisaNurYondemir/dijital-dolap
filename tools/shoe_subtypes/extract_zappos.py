"""UT Zappos50K (Yu & Grauman, CVPR 2014; yalnızca akademik, ticari olmayan kullanım)
zip'inden ayakkabı alt türü başına örnek çıkarır."""
import csv
import os
import random
import zipfile
from collections import defaultdict
from pathlib import Path

VERI_KOK = Path(os.environ.get("VERI_KOK", Path(__file__).resolve().parents[2] / "datasets"))
ZIP = VERI_KOK / "internet" / "_zappos" / "ut-zap50k-images-square.zip"
OUT = VERI_KOK / "shoe-subtypes" / "zappos"
PLAN = {
    "sneaker": [("Shoes/Sneakers and Athletic Shoes", 300)],
    "ayakkabi": [("Shoes/Oxfords", 300)],
    "loafer": [("Shoes/Loafers", 150), ("Shoes/Flats", 150)],
    "topuklu": [("Shoes/Heels", 300)],
    "bot": [("Boots/Ankle", 300)],
    "cizme": [("Boots/Knee High", 250), ("Boots/Over the Knee", 49)],
    "sandalet": [("Sandals/Flat", 300)],
    "terlik": [("Slippers/Slipper Flats", 300)],
}
z = zipfile.ZipFile(ZIP)
by = defaultdict(list)
for n in z.namelist():
    if n.endswith(".jpg"):
        by["/".join(n.split("/")[1:3])].append(n)
rng = random.Random(42)
rows = []
for label, parts in PLAN.items():
    (OUT / label).mkdir(parents=True, exist_ok=True)
    for cat, k in parts:
        names = sorted(by[cat]); rng.shuffle(names)
        for n in names[:k]:
            fn = f"{label}/zap_{abs(hash(n)) % 10**10:010d}.jpg"
            (OUT / fn).write_bytes(z.read(n))
            rows.append({"label": label, "file": fn, "orig": n,
                         "license": "academic-non-commercial: UT Zappos50K, Yu & Grauman 2014"})
with open(OUT / "sources.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=rows[0].keys()); w.writeheader(); w.writerows(rows)
print(len(rows))
