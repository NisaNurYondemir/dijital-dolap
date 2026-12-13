"""Gönüllü kullanıcıların paylaştığı örnekleri eğitim klasörüne döker.

Kullanım (backend klasöründe):
    python scripts/export_contributions.py --out ../datasets/katki

Çıktı: <out>/<kategori>/<kullanici>_<kiyafet>.png ve <out>/labels.csv
(path, category, main_category, clip_category, corrected). Kullanıcı
kimliği yalnızca dosya adının benzersiz olması içindir; çıktıyı başkasıyla
paylaşmadan önce dosyaları yeniden adlandırın.
"""
import argparse
import csv
import json
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from contributions import CONTRIB_DIR  # noqa: E402


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--only-corrected", action="store_true",
                        help="Yalnızca modelin yanıldığı örnekler")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    rows = []
    for meta_path in sorted(CONTRIB_DIR.glob("*/*.json")):
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        if args.only_corrected and not meta.get("corrected"):
            continue
        image = meta_path.with_suffix(".png")
        if not image.is_file():
            continue
        target_dir = args.out / meta["category"].replace(" ", "_")
        target_dir.mkdir(parents=True, exist_ok=True)
        target = target_dir / f"{meta_path.parent.name}_{image.name}"
        shutil.copyfile(image, target)
        rows.append({
            "path": target.relative_to(args.out).as_posix(),
            "category": meta["category"],
            "main_category": meta.get("main_category"),
            "clip_category": meta.get("clip_category"),
            "corrected": meta.get("corrected"),
        })
    with open(args.out / "labels.csv", "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(
            f, fieldnames=["path", "category", "main_category", "clip_category", "corrected"]
        )
        writer.writeheader()
        writer.writerows(rows)
    corrected = sum(1 for r in rows if r["corrected"])
    print(f"{len(rows)} örnek yazıldı ({corrected} tanesi modelin düzeltilen hatası)")


if __name__ == "__main__":
    main()
