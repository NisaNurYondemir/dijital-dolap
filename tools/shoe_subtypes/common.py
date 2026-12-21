"""Ayakkabi alt turu deneyleri icin ortak yardimcilar (CLIP ozellik onbellegi)."""
import csv
import io
import os
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[2] / "backend"
sys.path.insert(0, str(BACKEND))

import torch  # noqa: E402
from PIL import Image  # noqa: E402

# Veri setleri repoda tutulmaz; klasör VERI_KOK ile değiştirilebilir.
DATA = Path(os.environ.get("VERI_KOK", Path(__file__).resolve().parents[2] / "datasets"))
WORK = DATA / "shoe-subtypes"
FEATS = WORK / "feats"
TEST_DIR = DATA / "clothing-dataset-small" / "test" / "shoes"
TEST_LABELS = BACKEND / "eval_data" / "shoe_subtypes_test.csv"
SHOES = ["sneaker", "ayakkabi", "loafer", "topuklu", "bot", "cizme", "sandalet", "terlik"]

_cc = None


def cc():
    global _cc
    if _cc is None:
        import clip_category
        _cc = clip_category
    return _cc


def encode_paths(paths, cache_name, batch=32):
    """paths -> (N x 512) normalize ozellik; ad bazli onbellek (path->vektor)."""
    FEATS.mkdir(parents=True, exist_ok=True)
    cache_file = FEATS / f"{cache_name}.pt"
    cache = torch.load(cache_file) if cache_file.exists() else {}
    todo = [p for p in paths if str(p) not in cache]
    if todo:
        m = cc()
        for i in range(0, len(todo), batch):
            chunk = todo[i:i + batch]
            ims, ok = [], []
            for p in chunk:
                try:
                    ims.append(m.preprocess(Image.open(p).convert("RGB")))
                    ok.append(p)
                except Exception as e:  # bozuk gorsel
                    print(f"[atla] {p}: {e}", file=sys.stderr)
            if not ims:
                continue
            with torch.no_grad():
                f = m.model.encode_image(torch.stack(ims).to(m.device)).float()
                f = f / f.norm(dim=-1, keepdim=True)
            for p, v in zip(ok, f.cpu()):
                cache[str(p)] = v
            if (i // batch) % 10 == 0:
                print(f"  {cache_name}: {i + len(chunk)}/{len(todo)}", file=sys.stderr)
                torch.save(cache, cache_file)
        torch.save(cache, cache_file)
    keep = [p for p in paths if str(p) in cache]
    return keep, torch.stack([cache[str(p)] for p in keep]) if keep else torch.zeros(0, 512)


def load_test():
    rows = list(csv.DictReader(open(TEST_LABELS, encoding="utf-8")))
    paths = [str(TEST_DIR / r["file"]) for r in rows]
    keep, X = encode_paths(paths, "test73")
    assert len(keep) == len(paths)
    return paths, X, [r["subtype"] for r in rows], [r["confidence"] for r in rows]


def load_indomain():
    rows = list(csv.DictReader(open(WORK / "indomain_labels.csv", encoding="utf-8")))
    paths = [r["path"] for r in rows]
    keep, X = encode_paths(paths, "indomain224")
    return paths, X, [r["subtype"] for r in rows], [r["confidence"] for r in rows]
