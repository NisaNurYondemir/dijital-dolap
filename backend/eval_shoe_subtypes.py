"""Ayakkabı alt türü doğruluğunu elle etiketlenmiş küçük bir kümede ölçer.

clothing-dataset-small'daki "shoes" sınıfı alt türleri ayırmadığı için test
bölümündeki 73 ayakkabı fotoğrafı elle etiketlendi
(eval_data/shoe_subtypes_test.csv; confidence: emin / belirsiz).
Uygulamadaki yol izlenir: alt tür, ayakkabı alt türleri içinde en olası olandır.

Kullanım (backend klasöründe, dolap ortamı etkin):
    python eval_shoe_subtypes.py ../datasets/clothing-dataset-small/test/shoes
"""
import argparse
import csv
from collections import Counter
from pathlib import Path

import clip_category as cc
from taxonomy import subtypes_of

LABELS = Path(__file__).parent / "eval_data" / "shoe_subtypes_test.csv"


def main() -> int:
    parser = argparse.ArgumentParser(description="Ayakkabı alt türü doğruluğu")
    parser.add_argument("images", type=Path, help="test/shoes klasörü")
    parser.add_argument("--labels", type=Path, default=LABELS)
    args = parser.parse_args()

    shoes = subtypes_of("ayakkabi")
    idx = [cc.CATEGORIES.index(k) for k in shoes]
    total = Counter()
    correct = Counter()
    confusion = Counter()
    with open(args.labels, encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    for row in rows:
        probs = cc.probabilities((args.images / row["file"]).read_bytes())
        pred = shoes[max(range(len(idx)), key=lambda j: probs[idx[j]])]
        for key in ("tum", row["confidence"]):
            total[key] += 1
            correct[key] += pred == row["subtype"]
        confusion[(row["subtype"], pred)] += 1

    for key in ("tum", "emin", "belirsiz"):
        if total[key]:
            print(f"{key:9s} {correct[key]}/{total[key]} = {correct[key] / total[key]:.1%}")
    print("\ngerçek -> tahmin: adet")
    for (true, pred), n in sorted(confusion.items()):
        print(f"  {true:9s} -> {pred:9s} {n}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
