"""Renk tespitinin doğruluğunu elle etiketlenmiş görsellerde ölçer.

Veri setlerindeki renk sütunlarını uygulamanın kendisi doldurduğu için doğru
cevap olarak kullanılamaz. Bu betik, kişinin gözüyle verdiği renk adını
uygulamanın bulduğu renkle karşılaştırır.

1) Etiket şablonu oluştur (klasördeki her görsel için bir satır):
    python eval_color.py sablon <gorsel_klasoru> renk_etiketleri.csv

2) CSV'yi Excel ile açıp `renk` sütununu doldurun. Yalnızca kıyafetin
   ANA (en geniş alanı kaplayan) rengini yazın; "açık/koyu" eklemeyin.
   İsteğe bağlı `ikinci_renk` sütunu çok renkli parçalar içindir.
   Geçerli adlar: siyah, beyaz, gri, kırmızı, turuncu, sarı, yeşil, turkuaz,
   mavi, lacivert, mor, pembe, kahverengi.
   Etiketlenmeyen (boş) satırlar atlanır.

3) Ölç:
    python eval_color.py olc renk_etiketleri.csv [--csv sonuc.csv]

Raporlanan ölçüler:
  - Baskın renk doğruluğu: uygulamanın baskın rengi == etiket
    (ad karşılaştırılırken "açık/koyu" ön eki atılır)
  - Yakın renk doğruluğu: algıda sık karışan komşular doğru sayılır
    (mavi~lacivert~turkuaz, kırmızı~pembe, turuncu~kahverengi, siyah~lacivert,
    beyaz~gri, gri~siyah)
  - Palette var mı: etiket, paletteki renklerden herhangi biri mi
  - İkinci renk: ikinci_renk etiketlenmişse paletin içinde bulundu mu
  - Karışıklık tablosu (etiket -> tahmin)

Görsel klasörü, arka planı kaldırılmamış fotoğraflar içerebilir; betik
uygulamayla aynı akışı (rembg + palet) kullanır. Arka planı zaten
kaldırılmış PNG'lerde --arka-plan-var-sayma ile rembg atlanabilir.
"""
import argparse
import csv
import sys
from collections import Counter, defaultdict
from pathlib import Path

VALID_COLORS = [
    "siyah", "beyaz", "gri", "kırmızı", "turuncu", "sarı", "yeşil",
    "turkuaz", "mavi", "lacivert", "mor", "pembe", "kahverengi",
]

# Algıda sık karışan renk çiftleri (yakın doğruluk için).
NEAR = {
    frozenset({"mavi", "lacivert"}),
    frozenset({"mavi", "turkuaz"}),
    frozenset({"kırmızı", "pembe"}),
    frozenset({"turuncu", "kahverengi"}),
    frozenset({"siyah", "lacivert"}),
    frozenset({"beyaz", "gri"}),
    frozenset({"gri", "siyah"}),
}

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".webp"}


def base_color(name):
    """'açık mavi' -> 'mavi', 'koyu yeşil' -> 'yeşil'; boşsa None."""
    if not name:
        return None
    name = name.strip().lower()
    for prefix in ("açık ", "koyu "):
        if name.startswith(prefix):
            name = name[len(prefix):]
    return name or None


def is_near(a, b):
    a, b = base_color(a), base_color(b)
    if a is None or b is None:
        return False
    return a == b or frozenset({a, b}) in NEAR


def score_rows(rows):
    """rows: dict listesi (renk, ikinci_renk, tahmin, palet).

    palet: tahmin edilen renk adlarının listesi (ilk eleman baskın).
    Sonuç sözlüğü ve karışıklık sayacı döner.
    """
    n = exact = near = in_palette = 0
    second_n = second_hit = 0
    confusion = Counter()
    per_label = defaultdict(lambda: [0, 0])
    for row in rows:
        label = base_color(row.get("renk"))
        if not label:
            continue
        palette = [base_color(p) for p in row.get("palet") or [] if p]
        pred = palette[0] if palette else None
        n += 1
        ok = pred == label
        exact += ok
        near += is_near(pred, label)
        in_palette += label in palette
        confusion[(label, pred or "-")] += 1
        per_label[label][0] += 1
        per_label[label][1] += ok
        second = base_color(row.get("ikinci_renk"))
        if second:
            second_n += 1
            second_hit += second in palette
    return {
        "n": n,
        "exact": exact,
        "near": near,
        "in_palette": in_palette,
        "second_n": second_n,
        "second_hit": second_hit,
        "per_label": dict(per_label),
    }, confusion


def _pct(a, b):
    return f"{100 * a / b:5.1f}%" if b else "   - "


def cmd_template(folder: Path, out: Path):
    images = sorted(p for p in folder.rglob("*") if p.suffix.lower() in IMAGE_SUFFIXES)
    if not images:
        sys.exit(f"{folder} içinde görsel bulunamadı")
    if out.exists():
        sys.exit(f"{out} zaten var; üzerine yazılmadı")
    with out.open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["dosya", "renk", "ikinci_renk", "not"])
        for p in images:
            w.writerow([str(p.resolve()), "", "", ""])
    print(f"{len(images)} satır yazıldı: {out}")
    print("Geçerli renkler: " + ", ".join(VALID_COLORS))


def cmd_measure(labels: Path, out_csv, skip_rembg: bool):
    with labels.open(encoding="utf-8-sig") as f:
        rows = [r for r in csv.DictReader(f) if (r.get("renk") or "").strip()]
    if not rows:
        sys.exit("Etiketli satır yok: 'renk' sütununu doldurun")
    bad = sorted({base_color(r["renk"]) for r in rows} - set(VALID_COLORS))
    if bad:
        sys.exit("Geçersiz renk adı: " + ", ".join(bad))

    # Ağır modeller yalnızca ölçüm sırasında yüklenir.
    from image_processing import extract_palette, remove_background

    for i, row in enumerate(rows, 1):
        data = Path(row["dosya"]).read_bytes()
        cleaned = data if skip_rembg else remove_background(data)
        palette = extract_palette(cleaned)
        row["palet"] = [p.name for p in palette]
        row["tahmin"] = row["palet"][0] if row["palet"] else ""
        if i % 10 == 0:
            print(f"  {i}/{len(rows)}", file=sys.stderr)

    stats, confusion = score_rows(rows)
    n = stats["n"]
    print(f"\nEtiketli görsel: {n}")
    print(f"Baskın renk doğruluğu : {stats['exact']}/{n} {_pct(stats['exact'], n)}")
    print(f"Yakın renk doğruluğu  : {stats['near']}/{n} {_pct(stats['near'], n)}")
    print(f"Etiket palette var    : {stats['in_palette']}/{n} {_pct(stats['in_palette'], n)}")
    if stats["second_n"]:
        print(f"İkinci renk palette   : {stats['second_hit']}/{stats['second_n']} "
              f"{_pct(stats['second_hit'], stats['second_n'])}")

    print("\nRenk bazında (baskın renk):")
    for label, (total, ok) in sorted(stats["per_label"].items(), key=lambda kv: -kv[1][0]):
        print(f"  {label:<11} {ok:>3}/{total:<3} {_pct(ok, total)}")

    print("\nEn sık karışmalar (etiket -> tahmin):")
    errors = [(k, v) for k, v in confusion.most_common() if k[0] != k[1]]
    for (label, pred), count in errors[:10]:
        print(f"  {label:<11} -> {pred:<11} {count}")
    if not errors:
        print("  (yok)")

    if out_csv:
        with open(out_csv, "w", newline="", encoding="utf-8-sig") as f:
            w = csv.writer(f)
            w.writerow(["dosya", "renk", "tahmin", "palet", "dogru", "yakin"])
            for r in rows:
                w.writerow([
                    r["dosya"], r["renk"], r["tahmin"], " | ".join(r["palet"]),
                    int(base_color(r["tahmin"]) == base_color(r["renk"])),
                    int(is_near(r["tahmin"], r["renk"])),
                ])
        print(f"\nAyrıntılar: {out_csv}")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    t = sub.add_parser("sablon", help="etiket CSV şablonu oluştur")
    t.add_argument("klasor", type=Path)
    t.add_argument("cikti", type=Path)
    m = sub.add_parser("olc", help="etiketli CSV ile doğruluğu ölç")
    m.add_argument("etiketler", type=Path)
    m.add_argument("--csv", default=None)
    m.add_argument("--arka-plan-var-sayma", dest="skip_rembg", action="store_true",
                   help="görseller zaten arka plansız PNG ise rembg'yi atla")
    args = ap.parse_args()
    if args.cmd == "sablon":
        cmd_template(args.klasor, args.cikti)
    else:
        cmd_measure(args.etiketler, args.csv, args.skip_rembg)


if __name__ == "__main__":
    main()
