"""Kendi çekilen fotoğrafları kontrol sayfası için hazırlar (yalnızca yerel).

Klasör düzeni (KOK = D:\\dijital_dolap_hepsi\\kendi_fotograflar):
  kombin/   boydan kombin fotoğrafları  -> uygulamadaki "toplu analiz" akışı
                                            (SegFormer parçalara ayırır, her parça CLIP ile)
  ayakkabi/ tek ayakkabı fotoğrafları    -> tek parça akışı
  magaza/   mağaza kıyafet fotoğrafları  -> tek parça akışı
Çıktı: KOK/_kontrol/  (kontrol.html, veri.js, kirpilar/, kucuk/, ozellik.pt)
Tekrar çalıştırılınca yalnızca yeni fotoğraflar işlenir.

    set HF_HOME=D:\\caches\\hf
    D:\\miniforge3\\envs\\dolap\\python.exe hazirla.py
"""
import hashlib
import io
import json
import os
import shutil
import sys
from pathlib import Path

os.environ.setdefault("HF_HOME", r"D:\caches\hf")
BACKEND = Path(__file__).resolve().parents[2] / "backend"
sys.path.insert(0, str(BACKEND))

import numpy as np  # noqa: E402
import torch  # noqa: E402
from PIL import Image, ImageOps  # noqa: E402

import clip_category as cc  # noqa: E402
import outfit_segmentation as seg  # noqa: E402
from taxonomy import MAIN_CATEGORIES, SUBTYPES  # noqa: E402

KOK = Path(os.environ.get("ETIKET_KOK", r"D:\dijital_dolap_hepsi\kendi_fotograflar"))
OUT = KOK / "_kontrol"
EXTS = {".jpg", ".jpeg", ".png", ".webp", ".heic"}


def flatten_on_white(png_bytes):
    with Image.open(io.BytesIO(png_bytes)) as img:
        base = Image.new("RGBA", img.size, (255, 255, 255, 255))
        base.alpha_composite(img.convert("RGBA"))
        out = io.BytesIO()
        base.convert("RGB").save(out, format="JPEG", quality=90)
        return out.getvalue()


def open_rgb(path):
    if path.suffix.lower() == ".heic":
        from pillow_heif import register_heif_opener
        register_heif_opener()
    img = Image.open(path)
    return ImageOps.exif_transpose(img).convert("RGB")


def top3(cands):
    return [[c, round(float(p), 3)] for c, p in cands[:3]]


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    for sub in ("kirpilar", "kucuk"):
        (OUT / sub).mkdir(parents=True, exist_ok=True)
    data_file = OUT / "veri.json"
    data = json.loads(data_file.read_text(encoding="utf-8")) if data_file.exists() else []
    done = {d["kaynak"] for d in data}
    feat_file = OUT / "ozellik.pt"
    feats = torch.load(feat_file) if feat_file.exists() else {}

    for folder in ("kombin", "ayakkabi", "magaza"):
        files = sorted(p for p in (KOK / folder).rglob("*") if p.suffix.lower() in EXTS)
        new = [p for p in files if str(p) not in done]
        print(f"{folder}: {len(files)} fotoğraf, {len(new)} yeni", flush=True)
        for n, path in enumerate(new, 1):
            pid = hashlib.md5(str(path).encode()).hexdigest()[:10]
            try:
                img = open_rgb(path)
            except Exception as e:
                print(f"  [atla] {path.name}: {e}", file=sys.stderr)
                continue
            thumb = img.copy(); thumb.thumbnail((900, 900))
            thumb.save(OUT / "kucuk" / f"{pid}.jpg", quality=85)
            rec = {"id": pid, "klasor": folder, "kaynak": str(path), "dosya": path.name,
                   "kucuk": f"kucuk/{pid}.jpg", "parcalar": []}
            if folder == "kombin":
                work = img.copy(); work.thumbnail((1024, 1024))
                label_map = seg.segment(work)
                parts = seg.parts_from_label_map(label_map, np.asarray(work, dtype=np.uint8))
                for j, part in enumerate(parts):
                    flat = flatten_on_white(part.png_bytes)
                    f = cc.image_features(flat)
                    hier = seg.restricted_prediction(cc.CATEGORIES, cc.subtype_probabilities(f), part.kind, k=3)
                    crop = f"kirpilar/{pid}_{j}.png"
                    (OUT / crop).write_bytes(part.png_bytes)
                    feats[f"{pid}_{j}"] = f[0].float().cpu()
                    rec["parcalar"].append({"pid": f"{pid}_{j}", "bolge": part.kind, "bolge_ad": part.label,
                                            "oran": part.area_ratio, "kirpi": crop,
                                            "tahmin": hier["category"], "ana": hier["main_category"],
                                            "adaylar": top3(hier["category_candidates"])})
            else:
                buf = io.BytesIO(); img.save(buf, format="JPEG", quality=92)
                f = cc.image_features(buf.getvalue())
                hier = cc.predict_hierarchical(f, k=3)
                feats[f"{pid}_0"] = f[0].float().cpu()
                rec["parcalar"].append({"pid": f"{pid}_0", "bolge": "tek", "bolge_ad": "Tek parça",
                                        "kirpi": rec["kucuk"], "tahmin": hier["category"],
                                        "ana": hier["main_category"],
                                        "adaylar": top3(hier["category_candidates"])})
            data.append(rec)
            if n % 10 == 0:
                print(f"  {n}/{len(new)}", flush=True)
                data_file.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
                torch.save(feats, feat_file)
    data_file.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    torch.save(feats, feat_file)
    subtypes = [{"key": k, "ana": v[0], "ad": v[1]} for k, v in SUBTYPES.items()]
    (OUT / "veri.js").write_text(
        "window.VERI = " + json.dumps(data, ensure_ascii=False) + ";\n"
        "window.ALT_TURLER = " + json.dumps(subtypes, ensure_ascii=False) + ";\n"
        "window.ANA = " + json.dumps(MAIN_CATEGORIES, ensure_ascii=False) + ";\n", encoding="utf-8")
    shutil.copy(Path(__file__).with_name("kontrol.html"), OUT / "kontrol.html")
    print(f"bitti: {len(data)} fotoğraf -> {OUT / 'kontrol.html'}")


if __name__ == "__main__":
    main()
