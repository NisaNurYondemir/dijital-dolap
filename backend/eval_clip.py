"""CLIP iki seviyeli kategori tahmininin doğruluğunu etiketli veri setinde ölçer.

Kullanım (backend klasöründe, dolap ortamı etkin):
    python eval_clip.py <veri_klasoru> [--split test] [--limit 100] [--topk 3]
                        [--legacy] [--csv cikti.csv]

Veri klasörü clothing-dataset-small düzeninde olmalı:
    <veri_klasoru>/{train,validation,test}/<sinif_adi>/*.jpg
Ayrım klasör adından alınır (--split, varsayılan test). Veri setinin CSV
dosyasındaki split sütunu OKUNMAZ (hatalı olduğu biliniyor). Verilen klasörde
<split> alt klasörü yoksa klasörün kendisi sınıf klasörlerini içeriyor sayılır.

Örnek:
    python eval_clip.py ../datasets/clothing-dataset-small --split test --legacy

Veri setinin sınıfları uygulamanın alt türlerinden kabadır (ör. "shoes" tüm
ayakkabıları kapsar). Bu yüzden iki ölçü raporlanır:
  1. Ana kategori top-1 / top-2: veri seti sınıfının ana kategorisi doğru mu?
  2. Sınıf uyumu: tahmin edilen alt tür, o sınıfın kabul kümesinde mi?
     (taxonomy.DATASET_MAP; ör. "longsleeve" için kazak/sweatshirt/hoodie...)

--legacy: iyileştirme öncesi düz yöntem (eski 20 kategori, tek ve karışık
dilli prompt) aynı görsellerde çalıştırılır; tahmini ana kategoriye
indirgenerek karşılaştırılır. Görsel özelliği bir kez hesaplanır.
"""
import argparse
import io
import sys
from collections import Counter, defaultdict
from pathlib import Path

import clip
import torch
from PIL import Image

import clip_category as cc
from taxonomy import DATASET_MAP, MAIN_CATEGORIES, main_of

# Geriye dönük uyumluluk (train_linear_probe.py bunu içe aktarır):
# veri seti sınıfı -> tek bir alt tür anahtarı.
MAPPING = {
    "t-shirt": "tshirt",
    "tshirt": "tshirt",
    "shirt": "gomlek",
    "longsleeve": "kazak",
    "outwear": "ceket",
    "pants": "pantolon",
    "shorts": "sort",
    "skirt": "etek",
    "dress": "elbise",
    "shoes": "ayakkabi",
    "hat": "sapka",
}

# İyileştirme öncesi uygulamanın düz kategori listesi (--legacy için).
LEGACY_CATEGORIES = [
    "tshirt", "gomlek", "kazak", "hoodie", "ceket", "mont",
    "pantolon", "sort", "etek", "elbise", "takim elbise",
    "ic camasir", "corap", "ayakkabi", "bot", "sandalet",
    "kemer", "sapka", "canta", "sal",
]

IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}


def resolve_split_dir(data: Path, split: str) -> Path:
    candidate = data / split
    return candidate if candidate.is_dir() else data


def iter_images(root: Path):
    """(sinif_adi, dosya_yolu) üretir; DATASET_MAP'te olmayan sınıfları atlar."""
    for class_dir in sorted(p for p in root.iterdir() if p.is_dir()):
        name = class_dir.name.lower()
        if name not in DATASET_MAP:
            print(f"[atlandi] eslenmeyen sinif: {class_dir.name}", file=sys.stderr)
            continue
        for img in sorted(class_dir.iterdir()):
            if img.suffix.lower() in IMAGE_EXTS:
                yield name, img


_legacy_text = None


def _legacy_text_features() -> torch.Tensor:
    """İyileştirme öncesi: tek prompt, karışık Türkçe/İngilizce etiket."""
    global _legacy_text
    if _legacy_text is None:
        prompts = [f"a photo of a {c}" for c in LEGACY_CATEGORIES]
        with torch.no_grad():
            t = cc.model.encode_text(clip.tokenize(prompts).to(cc.device))
            t = t / t.norm(dim=-1, keepdim=True)
        _legacy_text = t
    return _legacy_text


def _image_features(image_bytes: bytes) -> torch.Tensor:
    img = cc.preprocess(
        Image.open(io.BytesIO(image_bytes)).convert("RGB")
    ).unsqueeze(0).to(cc.device)
    with torch.no_grad():
        f = cc.model.encode_image(img)
        f = f / f.norm(dim=-1, keepdim=True)
    return f


def _probs(feat: torch.Tensor, text: torch.Tensor):
    with torch.no_grad():
        logits = cc.CLIP_LOGIT_SCALE * feat @ text.T
        return logits.softmax(dim=-1)[0].cpu().numpy()


def _pct(n: int, d: int) -> str:
    return f"{n}/{d} = {n / d:.1%}" if d else "-"


def main() -> int:
    parser = argparse.ArgumentParser(description="CLIP iki seviyeli kategori doğruluk ölçümü")
    parser.add_argument("data", type=Path, help="Veri seti kök klasörü (veya sınıf klasörlerini içeren klasör)")
    parser.add_argument("--split", default="test", choices=["train", "validation", "test"],
                        help="Klasör ayrımı (varsayılan: test)")
    parser.add_argument("--limit", type=int, default=0,
                        help="Sınıf başına en fazla bu kadar görsel (0 = sınırsız)")
    parser.add_argument("--topk", type=int, default=3,
                        help="Sınıf uyumu için seçilen ana kategori içinden ilk k alt tür")
    parser.add_argument("--legacy", action="store_true",
                        help="İyileştirme öncesi düz yöntemi de çalıştır ve karşılaştır")
    parser.add_argument("--csv", type=Path, default=None,
                        help="Ana kategori veya sınıf uyumu hatalarını bu CSV dosyasına yaz")
    args = parser.parse_args()

    if not args.data.is_dir():
        print(f"Klasör bulunamadı: {args.data}", file=sys.stderr)
        return 2
    root = resolve_split_dir(args.data, args.split)
    print(f"Değerlendirilen klasör: {root}", file=sys.stderr)

    new_text = cc._get_text_features()
    legacy_text = _legacy_text_features() if args.legacy else None

    total = 0
    main_top1 = main_top2 = match_top1 = match_topk = 0
    flat_main_top1 = 0       # yeni prompt, düz argmax alt tür -> ana
    legacy_main_top1 = 0
    per_class: dict[str, Counter] = defaultdict(Counter)
    subtype_dist: dict[str, Counter] = defaultdict(Counter)
    confusion: dict[str, Counter] = defaultdict(Counter)
    errors: list[tuple[str, str, str, str, str]] = []

    for class_name, img_path in iter_images(root):
        stats = per_class[class_name]
        if args.limit and stats["n"] >= args.limit:
            continue
        true_main, accepted = DATASET_MAP[class_name]

        feat = _image_features(img_path.read_bytes())
        probs = _probs(feat, new_text)
        result = cc.hierarchical_from_probs(probs, k=args.topk)
        pred_main = result["main_category"]
        mains = [m for m, _ in result["main_candidates"]]
        pred_sub = result["category"]
        subs = [s for s, _ in result["category_candidates"]]

        total += 1
        stats["n"] += 1
        confusion[true_main][pred_main] += 1
        subtype_dist[class_name][pred_sub] += 1

        ok_main = pred_main == true_main
        ok_match = pred_sub in accepted
        if ok_main:
            main_top1 += 1
            stats["main1"] += 1
        if true_main in mains[:2]:
            main_top2 += 1
            stats["main2"] += 1
        if ok_match:
            match_top1 += 1
            stats["match"] += 1
        if any(s in accepted for s in subs):
            match_topk += 1
        if not (ok_main and ok_match):
            errors.append((class_name, true_main, pred_main, pred_sub, img_path.name))

        if main_of(cc.CATEGORIES[int(probs.argmax())]) == true_main:
            flat_main_top1 += 1
            stats["flat"] += 1

        if legacy_text is not None:
            lprobs = _probs(feat, legacy_text)
            if main_of(LEGACY_CATEGORIES[int(lprobs.argmax())]) == true_main:
                legacy_main_top1 += 1
                stats["legacy"] += 1

        if total % 50 == 0:
            print(f"  ... {total} görsel işlendi", file=sys.stderr)

    if total == 0:
        print("Hiç görsel bulunamadı.", file=sys.stderr)
        return 1

    print(f"\n=== Sonuç (hiyerarşik CLIP, split={args.split}) ===")
    print(f"Toplam görsel           : {total}")
    print(f"Ana kategori top-1      : {_pct(main_top1, total)}")
    print(f"Ana kategori top-2      : {_pct(main_top2, total)}")
    print(f"Sınıf uyumu (alt tür)   : {_pct(match_top1, total)}")
    print(f"Sınıf uyumu (ilk {args.topk})    : {_pct(match_topk, total)}")
    print(f"Düz argmax -> ana top-1 : {_pct(flat_main_top1, total)}")

    print("\n-- Sınıf bazında --")
    header = f"  {'sinif':11s} {'ana':9s} {'n':>4s} {'ana top1':>9s} {'ana top2':>9s} {'uyum':>7s}"
    if args.legacy:
        header += f" {'eski ana':>9s}"
    print(header)
    for name in sorted(per_class):
        s = per_class[name]
        n = s["n"]
        line = (f"  {name:11s} {DATASET_MAP[name][0]:9s} {n:4d} "
                f"{s['main1'] / n:9.1%} {s['main2'] / n:9.1%} {s['match'] / n:7.1%}")
        if args.legacy:
            line += f" {s['legacy'] / n:9.1%}"
        print(line)

    mains_order = [m for m in MAIN_CATEGORIES
                   if m in confusion or any(m in row for row in confusion.values())]
    print("\n-- Ana kategori karışıklık matrisi (satır: doğru, sütun: tahmin) --")
    print("  " + f"{'':9s}" + "".join(f"{m[:8]:>9s}" for m in mains_order))
    for true in mains_order:
        if true not in confusion:
            continue
        row = confusion[true]
        print("  " + f"{true:9s}" + "".join(f"{row[m]:9d}" for m in mains_order))

    print("\n-- Veri seti sınıfı başına tahmin edilen alt tür dağılımı --")
    for name in sorted(subtype_dist):
        dist = subtype_dist[name]
        parts = ", ".join(f"{k}:{v}" for k, v in dist.most_common())
        print(f"  {name:11s} {parts}")

    if args.legacy:
        print("\n=== Karşılaştırma (aynı görseller, ana kategori top-1) ===")
        print(f"  Eski (tek prompt, düz)        : {_pct(legacy_main_top1, total)}")
        print(f"  Yeni ensemble, düz argmax     : {_pct(flat_main_top1, total)}")
        print(f"  Yeni ensemble, hiyerarşik     : {_pct(main_top1, total)}")

    if args.csv and errors:
        import csv
        with args.csv.open("w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(["sinif", "dogru_ana", "tahmin_ana", "tahmin_alt_tur", "dosya"])
            w.writerows(errors)
        print(f"\nHatalı tahminler yazıldı: {args.csv}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
