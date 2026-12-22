"""Kombin fotoğraflarını etiketlemeden modele sınamak için tarama aracı.

Fotoğrafları tek tek etiketlemek gerekmez. Fotoğraf klasörü iki alt
klasöre ayrılır; başka bir şey gerekmez:
    <foto_klasoru>/kombin/  üzerinde kombin giyilmiş fotoğraflar
    <foto_klasoru>/tek/     tek parça fotoğrafları (kıyafet, ayakkabı, çanta...)
Kombin fotoğrafları parçalara ayrılır; tek parça fotoğrafları bütün olarak
sınıflandırılır (uygulamadaki "kıyafet ekle" akışı gibi). Alt klasör yoksa
tüm fotoğraflar kombin sayılır. Belden yukarı (yarım) çekilmiş kombinler de
kombin/ klasörüne girer; model görünen parçaları ayırır. Üst üste giyilen
üst parçalar (tişört + ceket) tek bölge çıkabilir; incelemede bunlar
"Birden fazla parça" diye işaretlenir ve doğruluk hesabına katılmaz.

Akış:

1. Tara: klasördeki her kombin fotoğrafı uygulamadaki akışla parçalara
   ayrılır (SegFormer) ve her parçaya CLIP kategori tahmini yapılır.
       python scripts/kombin_fotolarini_tara.py tara <foto_klasoru> --cikti <cikti_klasoru>
   Çıktı klasöründe her parçanın kırpılmış görüntüsü, sonuclar.csv ve
   inceleme.html oluşur.

2. İncele: inceleme.html tarayıcıda açılır. Her parçanın yanında modelin
   tahmini seçili gelir; yalnızca yanlış olanlar açılır listeden düzeltilir
   ("Şal" / "Atkı" vb.). Sonra "Düzeltmeleri indir" düğmesi
   duzeltmeler.csv dosyasını indirir.

3. Ölç: düzeltmelere göre doğruluk ve şal/atkı karışıklığı raporlanır.
       python scripts/kombin_fotolarini_tara.py olc duzeltmeler.csv

Ayrıca her fotoğraf için "şal, üst giyimin içinde kaldı mı?" sorusu da
raporlanır: SegFormer omuzdan sarkan şalı ayrı bölge yerine üst giyim
bölgesine katarsa, o üst parçanın kısıtsız CLIP tahmininde şal öne çıkar.

Fotoğraflar yalnızca bu bilgisayarda işlenir; hiçbir yere gönderilmez.
"""
import argparse
import csv
import html
import io
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp"}
FIELDS = [
    "parca_id", "foto", "bolge", "tahmin", "guven", "sal_olasiligi",
    "atki_olasiligi", "kisitsiz_tahmin", "gorsel",
]
# Üst giyim bölgesinin kısıtsız tahmininde şal bu olasılığı geçerse
# "şal üst giyimle birleşmiş olabilir" uyarısı verilir.
MERGED_SHAWL_MIN = 0.25


def _flatten_on_white(png_bytes: bytes) -> bytes:
    from PIL import Image

    img = Image.open(io.BytesIO(png_bytes)).convert("RGBA")
    bg = Image.new("RGBA", img.size, (255, 255, 255, 255))
    bg.alpha_composite(img)
    out = io.BytesIO()
    bg.convert("RGB").save(out, format="JPEG", quality=92)
    return out.getvalue()


SINGLE = "tek"     # tek parça fotoğrafı (bölge yok, tüm alt türler serbest)


def photo_kind(relative: Path) -> str:
    """Fotoğrafın klasörüne göre türü: 'tek' ya da 'kombin'."""
    return SINGLE if relative.parts and relative.parts[0].lower() == SINGLE else "kombin"


def app_view(photo_bytes: bytes) -> tuple[bytes, bytes]:  # pragma: no cover
    """Tek parça fotoğrafını uygulamanın gördüğü hâle getirir.

    Uygulama ("kıyafet ekle") önce arka planı siler, sonra beyaz zemine
    oturtup sınıflandırır. Tarama ve eğitim de aynısını yapmalı; yoksa model
    parçayı değil zemini (ör. aynı örtüde çekilen şallar) öğrenir.
    Dönen: (arka planı şeffaf PNG, beyaz zeminli JPEG)
    """
    from image_processing import remove_background

    cleaned = remove_background(photo_bytes)
    return cleaned, _flatten_on_white(cleaned)


def choices_for(kind: str) -> list[str]:
    """Bölge türü için incelemede sunulan alt türler (+ yanlış bölge)."""
    from outfit_segmentation import PART_RULES
    from taxonomy import SUBTYPES

    if kind == SINGLE:
        return list(SUBTYPES) + ["yanlis_bolge"]

    _, mains, keys = PART_RULES[kind]
    options = [
        k for k, (main, _, _) in SUBTYPES.items()
        if main in mains and (keys is None or k in keys)
    ]
    if kind == "ust" and "sal" not in options:
        # Şal üst giyim bölgesine karışmışsa kullanıcı bunu işaretleyebilsin.
        options.append("sal")
    return options + ["birlesik", "yanlis_bolge"]


def scan(folder: Path, out: Path) -> list[dict]:  # pragma: no cover - model gerekir
    from clip_category import (
        CATEGORIES, hierarchical_from_probs, image_features, subtype_probabilities,
    )
    from outfit_segmentation import restricted_prediction, split_outfit_photo

    crops = out / "parcalar"
    crops.mkdir(parents=True, exist_ok=True)
    rows = []
    photos = sorted(p for p in folder.rglob("*") if p.suffix.lower() in IMAGE_EXTS)
    for n, photo in enumerate(photos, 1):
        print(f"[{n}/{len(photos)}] {photo.name}", file=sys.stderr)
        relative = photo.relative_to(folder)
        try:
            if photo_kind(relative) == SINGLE:
                # (bölge, görsel baytları, CLIP'e verilecek baytlar, uzantı)
                cleaned, flat = app_view(photo.read_bytes())
                pieces = [(SINGLE, cleaned, flat, ".png")]
            else:
                pieces = [
                    (p.kind, p.png_bytes, _flatten_on_white(p.png_bytes), ".png")
                    for p in split_outfit_photo(photo.read_bytes())
                ]
        except Exception as exc:  # bozuk dosya vb.
            print(f"  atlandı: {exc}", file=sys.stderr)
            continue
        for kind, image_bytes, clip_bytes, ext in pieces:
            probs = subtype_probabilities(image_features(clip_bytes))
            by_key = dict(zip(CATEGORIES, probs))
            hier = (hierarchical_from_probs(probs, k=3) if kind == SINGLE
                    else restricted_prediction(CATEGORIES, probs, kind, k=3))
            part_id = f"{len(rows) + 1:04d}"
            image_name = f"{part_id}_{kind}{ext}"
            (crops / image_name).write_bytes(image_bytes)
            rows.append({
                "parca_id": part_id,
                "foto": str(relative),
                "bolge": kind,
                "tahmin": hier["category"],
                "guven": f"{hier['category_confidence']:.2f}",
                "sal_olasiligi": f"{by_key.get('sal', 0.0):.2f}",
                "atki_olasiligi": f"{by_key.get('atki', 0.0):.2f}",
                "kisitsiz_tahmin": max(by_key, key=by_key.get),
                "gorsel": f"parcalar/{image_name}",
            })
    with open(out / "sonuclar.csv", "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=FIELDS)
        writer.writeheader()
        writer.writerows(rows)
    (out / "inceleme.html").write_text(review_html(rows), encoding="utf-8")
    return rows


def merged_shawl_warnings(rows: list[dict]) -> list[dict]:
    """Şalın üst giyim bölgesine karışmış olabileceği parçalar."""
    return [
        r for r in rows
        if r["bolge"] == "ust" and float(r["sal_olasiligi"]) >= MERGED_SHAWL_MIN
    ]


def review_html(rows: list[dict]) -> str:
    from taxonomy import label_of

    def label(key: str) -> str:
        if key == "birlesik":
            return "Birden fazla parça (ör. tişört + ceket)"
        return "Yanlış bölge / parça değil" if key == "yanlis_bolge" else label_of(key)

    cards = []
    for r in rows:
        options = "".join(
            f'<option value="{html.escape(k)}"{" selected" if k == r["tahmin"] else ""}>'
            f"{html.escape(label(k))}</option>"
            for k in choices_for(r["bolge"])
        )
        cards.append(
            f'<figure data-id="{html.escape(r["parca_id"])}" '
            f'data-pred="{html.escape(r["tahmin"])}">'
            f'<img src="{html.escape(r["gorsel"])}" loading="lazy" alt="">'
            f'<figcaption><small>{html.escape(r["foto"])} · '
            f'%{round(float(r["guven"]) * 100)}</small>'
            f"<select>{options}</select></figcaption></figure>"
        )
    data = json.dumps([{k: r[k] for k in ("parca_id", "foto", "bolge", "tahmin")}
                       for r in rows], ensure_ascii=False).replace("</", "<\\/")
    return f"""<!DOCTYPE html>
<html lang="tr"><head><meta charset="utf-8">
<title>Kombin parçaları: tahminleri gözden geçir</title>
<style>
body {{ font-family: system-ui, sans-serif; margin: 24px; color: #222; }}
main {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(180px, 1fr)); gap: 16px; }}
figure {{ margin: 0; border: 1px solid #ddd; border-radius: 8px; padding: 8px; background: #fafafa; }}
figure.changed {{ border-color: #c2410c; background: #fff7ed; }}
img {{ width: 100%; height: 180px; object-fit: contain; background: #fff; }}
select {{ width: 100%; margin-top: 6px; font-size: 14px; }}
button {{ font-size: 16px; padding: 8px 16px; margin: 12px 0; }}
</style></head><body>
<h1>Modelin tahminleri</h1>
<p>Doğru olanlara dokunma; yalnızca yanlışları listeden düzelt. Bitince
düzeltmeleri indir. Toplam {len(rows)} parça.</p>
<button id="indir">Düzeltmeleri indir</button> <span id="sayac">0 düzeltme</span>
<main>{"".join(cards)}</main>
<script>
const rows = {data};
const counter = document.getElementById('sayac');
function refresh() {{
  let n = 0;
  document.querySelectorAll('figure').forEach(f => {{
    const changed = f.querySelector('select').value !== f.dataset.pred;
    f.classList.toggle('changed', changed);
    if (changed) n++;
  }});
  counter.textContent = n + ' düzeltme';
}}
document.querySelectorAll('select').forEach(s => s.addEventListener('change', refresh));
document.getElementById('indir').addEventListener('click', () => {{
  const label = {{}};
  document.querySelectorAll('figure').forEach(f => label[f.dataset.id] = f.querySelector('select').value);
  const esc = v => '"' + String(v).replace(/"/g, '""') + '"';
  const lines = ['parca_id,foto,bolge,tahmin,dogru'];
  rows.forEach(r => lines.push([r.parca_id, r.foto, r.bolge, r.tahmin, label[r.parca_id]].map(esc).join(',')));
  const blob = new Blob([lines.join('\\n')], {{type: 'text/csv'}});
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = 'duzeltmeler.csv';
  a.click();
}});
</script></body></html>
"""


def measure(rows: list[dict]) -> dict:
    """Düzeltilmiş satırlardan doğruluk ve şal/atkı karışıklık tablosu."""
    skipped = ("yanlis_bolge", "birlesik")
    scored = [r for r in rows if r["dogru"] not in skipped]
    correct = sum(1 for r in scored if r["tahmin"] == r["dogru"])
    pairs = ("sal", "atki")
    confusion = {
        (truth, pred): sum(
            1 for r in scored if r["dogru"] == truth and r["tahmin"] == pred
        )
        for truth in pairs for pred in pairs
    }
    return {
        "toplam": len(scored),
        "dogru": correct,
        "dogruluk": correct / len(scored) if scored else 0.0,
        "yanlis_bolge": sum(1 for r in rows if r["dogru"] == "yanlis_bolge"),
        # Üst üste giyilen parçalar tek bölge çıkmış (tişört + ceket gibi)
        "birlesik": sum(1 for r in rows if r["dogru"] == "birlesik"),
        "sal_atki": confusion,
        # Şal üst giyim bölgesine karışmış (kullanıcı üst parçayı şal yaptı)
        "ustte_kalan_sal": sum(
            1 for r in scored if r["bolge"] == "ust" and r["dogru"] == "sal"
        ),
    }


def _print_report(stats: dict) -> None:
    print(f"Doğruluk: %{stats['dogruluk'] * 100:.1f} "
          f"({stats['dogru']}/{stats['toplam']}), yanlış bölge: {stats['yanlis_bolge']}")
    c = stats["sal_atki"]
    print("Şal/atkı (gerçek → tahmin):")
    print(f"  şal → şal {c[('sal', 'sal')]}, şal → atkı {c[('sal', 'atki')]}")
    print(f"  atkı → atkı {c[('atki', 'atki')]}, atkı → şal {c[('atki', 'sal')]}")
    print(f"Üst giyime karışmış şal: {stats['ustte_kalan_sal']}")
    print(f"Birden fazla parça tek bölge çıkan: {stats['birlesik']}")


def main(argv=None):  # pragma: no cover - komut satırı
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="komut", required=True)
    p_scan = sub.add_parser("tara", help="fotoğrafları parçala ve tahmin et")
    p_scan.add_argument("klasor", type=Path)
    p_scan.add_argument("--cikti", type=Path, default=Path("kombin_tarama"))
    p_measure = sub.add_parser("olc", help="duzeltmeler.csv ile doğruluğu ölç")
    p_measure.add_argument("duzeltmeler", type=Path)
    args = parser.parse_args(argv)

    if args.komut == "tara":
        rows = scan(args.klasor, args.cikti)
        warn = merged_shawl_warnings(rows)
        print(f"{len(rows)} parça bulundu. İnceleme: {args.cikti / 'inceleme.html'}")
        if warn:
            print(f"{len(warn)} üst giyim parçasında şal karışmış olabilir.")
    else:
        with open(args.duzeltmeler, newline="", encoding="utf-8") as f:
            _print_report(measure(list(csv.DictReader(f))))


if __name__ == "__main__":
    main()
