"""Düzeltilmiş tarama sonuçlarıyla kategori probu eğitir.

`kombin_fotolarini_tara.py` ile taranıp inceleme sayfasında düzeltilen
parçalardan (duzeltmeler.csv) CLIP özellikleri üzerine lineer bir
sınıflandırıcı eğitilir. Uygulama `weights/category_probe.pt` dosyasını
bulursa onu zero-shot tahminle birleştirir (bkz. clip_category).

Kullanım:
    python scripts/train_category_probe.py <tarama_klasoru> <duzeltmeler.csv>
        [--cikti weights/category_probe.pt] [--olc]

<tarama_klasoru>: tarama çıktısı (sonuclar.csv ve parcalar/ içerir).
--olc: kaydetmeden önce fotoğraf bazlı 5 katlı çapraz doğrulamayla
zero-shot ile birleşik yöntemi karşılaştırır.

"Yanlış bölge" ve "Birden fazla parça" işaretli satırlar eğitime girmez.
"""
import argparse
import csv
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

SKIP = {"yanlis_bolge", "birlesik"}
C_VALUE = 10.0          # lojistik regresyon düzenlileştirmesi (ölçümle seçildi)
PROBE_WEIGHT = 1.0      # zero-shot ile birleştirmede probun ağırlığı
MIN_PER_CLASS = 3       # bundan az örneği olan alt tür proba girmez


def training_rows(corrections: list[dict], categories: list[str]) -> list[dict]:
    """Eğitime girecek satırlar: geçerli alt tür ve yeterli örnek."""
    rows = [r for r in corrections if r["dogru"] not in SKIP and r["dogru"] in categories]
    counts: dict[str, int] = {}
    for r in rows:
        counts[r["dogru"]] = counts.get(r["dogru"], 0) + 1
    return [r for r in rows if counts[r["dogru"]] >= MIN_PER_CLASS]


def main(argv=None):  # pragma: no cover - model gerekir
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("tarama", type=Path)
    parser.add_argument("duzeltmeler", type=Path)
    parser.add_argument("--cikti", type=Path, default=ROOT / "weights" / "category_probe.pt")
    parser.add_argument("--olc", action="store_true")
    args = parser.parse_args(argv)

    import numpy as np
    import torch
    from sklearn.linear_model import LogisticRegression

    import clip_category as cc
    from scripts.kombin_fotolarini_tara import _flatten_on_white

    with open(args.tarama / "sonuclar.csv", newline="", encoding="utf-8") as f:
        image_of = {r["parca_id"]: r["gorsel"] for r in csv.DictReader(f)}
    with open(args.duzeltmeler, newline="", encoding="utf-8") as f:
        rows = training_rows(list(csv.DictReader(f)), cc.CATEGORIES)
    print(f"{len(rows)} örnekle eğitiliyor", file=sys.stderr)

    feats, zero_shot = [], []
    with torch.no_grad():
        for r in rows:
            path = args.tarama / image_of[r["parca_id"]]
            data = path.read_bytes()
            if path.suffix.lower() == ".png":
                data = _flatten_on_white(data)
            feat = cc.image_features(data)
            feats.append(feat[0].float().cpu().numpy())
            logits = cc.CLIP_LOGIT_SCALE * feat @ cc._get_text_features().T
            zero_shot.append(logits.softmax(dim=-1)[0].cpu().numpy())
    X = np.array(feats)
    y = np.array([r["dogru"] for r in rows])

    if args.olc:
        from sklearn.model_selection import GroupKFold

        Z = np.array(zero_shot)
        truth = np.array([cc.CATEGORIES.index(v) for v in y])
        groups = [r["foto"] for r in rows]
        blended = np.zeros(len(y), dtype=int)
        for train, test in GroupKFold(5).split(X, y, groups):
            clf = LogisticRegression(C=C_VALUE, max_iter=3000).fit(X[train], y[train])
            probe_log = np.full((len(test), len(cc.CATEGORIES)), np.log(cc.PROBE_FLOOR))
            cols = [cc.CATEGORIES.index(c) for c in clf.classes_]
            probe_log[:, cols] = clf.predict_log_proba(X[test])
            blended[test] = (np.log(Z[test] + 1e-9) + PROBE_WEIGHT * probe_log).argmax(1)
        print(f"Zero-shot (kısıtsız): %{(Z.argmax(1) == truth).mean() * 100:.1f}")
        print(f"Zero-shot + prob:     %{(blended == truth).mean() * 100:.1f}")

    clf = LogisticRegression(C=C_VALUE, max_iter=3000).fit(X, y)
    head = torch.nn.Linear(X.shape[1], len(clf.classes_))
    with torch.no_grad():
        head.weight.copy_(torch.tensor(clf.coef_, dtype=torch.float32))
        head.bias.copy_(torch.tensor(clf.intercept_, dtype=torch.float32))
    args.cikti.parent.mkdir(parents=True, exist_ok=True)
    torch.save({
        "in_features": X.shape[1],
        "classes": [str(c) for c in clf.classes_],
        "state_dict": head.state_dict(),
        "weight": PROBE_WEIGHT,
    }, args.cikti)
    print(f"Kaydedildi: {args.cikti} ({len(clf.classes_)} alt tür)")


if __name__ == "__main__":
    main()
