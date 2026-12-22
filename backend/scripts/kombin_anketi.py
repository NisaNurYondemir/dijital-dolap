"""Kombin önerilerini insanlara puanlatmak için kör anket hazırlar ve sonucu analiz eder.

Yöntem: öneri motorunun en iyi N kombini ile aynı dolaptan rastgele kurulmuş N
kombin (üst + alt + ayakkabı) karıştırılır. Katılımcı hangisinin motordan
geldiğini bilmeden her kombine 1-5 puan verir. Motor iyi çalışıyorsa motorun
kombinleri rastgelelerden anlamlı ölçüde yüksek puan almalı, motorun verdiği
puan da insanların puanıyla aynı yönde artmalıdır.

1) Anketi hazırla (backend çalışırken, backend klasöründe):
    python scripts/kombin_anketi.py hazirla --email ben@ornek.com --parola ****
           [--adet 10] [--mevsim kis] [--klasor anket]
   Çıktılar (anket/ klasörü):
     anket.html          Görselli anket; tarayıcıda açıp yazdırın ya da PDF
                         olarak kaydedip paylaşın (görseller dosyanın içinde).
     anket_anahtar.csv   Hangi numaranın motor/rastgele olduğu. KATILIMCIYA
                         GÖSTERMEYİN.
     anket_yanitlar.csv  Yanıt tablosu: her katılımcı bir satır, K1..K2N
                         sütunlarına 1-5 puan.

2) Yanıtları girin (Excel ile anket_yanitlar.csv), sonra analiz edin:
    python scripts/kombin_anketi.py analiz --klasor anket

Analiz; motor ve rastgele kombinlerin ortalama puanını, 4-5 puan alma oranını,
tek yönlü Mann-Whitney U testini ve motor puanı ile insan puanı arasındaki
Spearman korelasyonunu raporlar. Çıktı doğrudan rapora aktarılabilecek
biçimdedir.
"""
import argparse
import base64
import csv
import html
import random
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

SEED = 2026

# Rastgele kontrol kombinleri için yapı: ana kategori sırası.
RANDOM_SLOTS = ("ust", "alt", "ayakkabi")


# ----------------------------------------------------------------- hazırla


def _session(base_url: str, email: str, password: str):
    import requests

    s = requests.Session()
    r = s.post(f"{base_url}/auth/login",
               data={"username": email, "password": password}, timeout=30)
    if r.status_code != 200:
        sys.exit(f"Giriş yapılamadı ({r.status_code}): {r.text}")
    s.headers["Authorization"] = f"Bearer {r.json()['access_token']}"
    return s


def _image_data_uri(s, base_url: str, path):
    if not path:
        return None
    r = s.get(f"{base_url}/{path.lstrip('/')}", timeout=30)
    if r.status_code != 200:
        return None
    mime = "image/png" if path.lower().split("?")[0].endswith(".png") else "image/jpeg"
    return f"data:{mime};base64,{base64.b64encode(r.content).decode()}"


def _label(item) -> str:
    from taxonomy import label_of

    name = label_of(item["category"])
    color = item.get("color_name")
    return f"{color} {name.lower()}" if color else name


def random_outfits(clothes, n, exclude, rng):
    """Dolaptan üst + alt + ayakkabı yapısında, motorun önerileriyle
    çakışmayan n farklı rastgele kombin kurar."""
    by_main = {slot: [c for c in clothes
                      if c.get("main_category") == slot and not c.get("is_dirty")]
               for slot in RANDOM_SLOTS}
    missing = [slot for slot, items in by_main.items() if not items]
    if missing:
        sys.exit("Rastgele kombin için dolapta şu ana kategorilerden parça yok: "
                 + ", ".join(missing))
    seen = set(exclude)
    result = []
    for _ in range(n * 200):
        if len(result) == n:
            break
        combo = tuple(rng.choice(by_main[slot]) for slot in RANDOM_SLOTS)
        key = frozenset(c["id"] for c in combo)
        if key in seen:
            continue
        seen.add(key)
        result.append(list(combo))
    if len(result) < n:
        sys.exit(f"Yalnızca {len(result)} farklı rastgele kombin kurulabildi; "
                 "--adet değerini düşürün")
    return result


def cmd_prepare(args):
    out = Path(args.klasor)
    out.mkdir(parents=True, exist_ok=True)
    for name in ("anket_anahtar.csv", "anket_yanitlar.csv"):
        if (out / name).exists() and not args.uzerine_yaz:
            sys.exit(f"{out / name} zaten var. Yanıtları kaybetmemek için "
                     "durdu; yeniden hazırlamak için --uzerine-yaz verin.")

    base = args.sunucu.rstrip("/")
    s = _session(base, args.email, args.parola)

    params = {"limit": args.adet, "include_shoes": "true"}
    if args.mevsim:
        params["season"] = args.mevsim
    r = s.get(f"{base}/outfits/suggest", params=params, timeout=120)
    r.raise_for_status()
    engine = r.json()
    if len(engine) < args.adet:
        sys.exit(f"Motor yalnızca {len(engine)} kombin önerdi; dolaba parça "
                 "ekleyin ya da --adet değerini düşürün")

    clothes = s.get(f"{base}/clothes/", timeout=30).json()
    rng = random.Random(SEED)
    exclude = [frozenset(c["id"] for c in o["clothes"]) for o in engine]
    randoms = random_outfits(clothes, args.adet, exclude, rng)

    entries = []
    for o in engine:
        entries.append({"kaynak": "motor", "clothes": o["clothes"],
                        "motor_puani": o["score"]})
    for combo in randoms:
        ev = s.post(f"{base}/outfits/evaluate",
                    json={"clothing_ids": [c["id"] for c in combo]}, timeout=30)
        ev.raise_for_status()
        entries.append({"kaynak": "rastgele", "clothes": combo,
                        "motor_puani": ev.json()["score"]})
    rng.shuffle(entries)

    images = {}
    for e in entries:
        for c in e["clothes"]:
            if c["id"] not in images:
                images[c["id"]] = _image_data_uri(s, base, c.get("image_path"))

    with (out / "anket_anahtar.csv").open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["kombin", "kaynak", "motor_puani", "parca_idleri", "parcalar"])
        for i, e in enumerate(entries, 1):
            w.writerow([f"K{i}", e["kaynak"], round(e["motor_puani"], 3),
                        " ".join(str(c["id"]) for c in e["clothes"]),
                        " + ".join(_label(c) for c in e["clothes"])])

    with (out / "anket_yanitlar.csv").open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["katilimci"] + [f"K{i}" for i in range(1, len(entries) + 1)])
        for p in range(1, 11):
            w.writerow([f"Katılımcı {p}"] + [""] * len(entries))

    (out / "anket.html").write_text(_render_html(entries, images), encoding="utf-8")
    print(f"{len(entries)} kombin hazırlandı ({args.adet} motor + {args.adet} rastgele).")
    print(f"Anket: {out / 'anket.html'}")
    print(f"Yanıt tablosu: {out / 'anket_yanitlar.csv'}")
    print("anket_anahtar.csv dosyasını katılımcılarla paylaşmayın.")


def _render_html(entries, images) -> str:
    cards = []
    for i, e in enumerate(entries, 1):
        pieces = []
        for c in e["clothes"]:
            uri = images.get(c["id"])
            img = (f'<img src="{uri}" alt="">' if uri
                   else '<div class="noimg">fotoğraf yok</div>')
            pieces.append(f'<figure>{img}<figcaption>{html.escape(_label(c))}'
                          '</figcaption></figure>')
        boxes = "".join(f'<span class="box">{n}</span>' for n in range(1, 6))
        cards.append(
            f'<section class="card"><h2>Kombin {i}</h2>'
            f'<div class="pieces">{"".join(pieces)}</div>'
            f'<div class="rate">Puanınız: {boxes}</div></section>'
        )
    return f"""<!DOCTYPE html>
<html lang="tr"><head><meta charset="utf-8">
<title>Dijital Dolap kombin anketi</title>
<style>
 body {{ font-family: Arial, sans-serif; color:#22305A; max-width: 900px; margin: 24px auto; padding: 0 16px; }}
 h1 {{ font-size: 22px; margin-bottom: 4px; }}
 .intro {{ color:#5B6478; line-height:1.5; }}
 .card {{ border:1px solid #E2E5EB; border-radius:12px; padding:12px 16px; margin:16px 0; page-break-inside: avoid; }}
 .card h2 {{ font-size:16px; margin:0 0 8px; }}
 .pieces {{ display:flex; gap:12px; flex-wrap:wrap; }}
 figure {{ margin:0; width:150px; text-align:center; }}
 figure img, .noimg {{ width:150px; height:150px; object-fit:contain; background:#F5F6F8; border-radius:8px; }}
 .noimg {{ display:flex; align-items:center; justify-content:center; color:#5B6478; font-size:12px; }}
 figcaption {{ font-size:12px; margin-top:4px; }}
 .rate {{ margin-top:10px; font-size:14px; }}
 .box {{ display:inline-block; width:26px; height:26px; line-height:26px; text-align:center; border:1px solid #22305A; border-radius:50%; margin-left:6px; }}
 .scale {{ font-size:13px; color:#5B6478; }}
</style></head><body>
<h1>Kombin değerlendirme anketi</h1>
<p class="intro">Aşağıda aynı gardıroptan oluşturulmuş {len(entries)} kombin var.
Her kombini, bir arada giyilmesi ne kadar uyumlu ve şık olur diye düşünerek
<b>1 (hiç uyumlu değil)</b> ile <b>5 (çok uyumlu)</b> arasında puanlayın.
Doğru ya da yanlış cevap yoktur; ilk izleniminiz yeterli.</p>
<p class="scale">1 = hiç uyumlu değil · 2 = pek uyumlu değil · 3 = idare eder ·
4 = uyumlu · 5 = çok uyumlu</p>
<p>Ad / rumuz: ______________________</p>
{"".join(cards)}
</body></html>
"""


# ------------------------------------------------------------------ analiz


def load_key(path: Path):
    with path.open(encoding="utf-8-sig") as f:
        return {r["kombin"]: r for r in csv.DictReader(f)}


def load_responses(path: Path):
    """{kombin: [puan, ...]} döner; boş ve geçersiz hücreler atlanır."""
    ratings, participants = {}, 0
    with path.open(encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            values = {k: (v or "").strip() for k, v in row.items() if k and k.startswith("K")}
            filled = {k: v for k, v in values.items() if v}
            if not filled:
                continue
            participants += 1
            for k, v in filled.items():
                try:
                    score = int(float(v.replace(",", ".")))
                except ValueError:
                    sys.exit(f"Geçersiz puan '{v}' ({row.get('katilimci')}, {k})")
                if not 1 <= score <= 5:
                    sys.exit(f"Puan 1-5 arasında olmalı: {v} ({row.get('katilimci')}, {k})")
                ratings.setdefault(k, []).append(score)
    return ratings, participants


def summarize(key, ratings):
    """Saf hesap: test edilebilir olması için G/Ç'den ayrı."""
    groups = {"motor": [], "rastgele": []}
    per_outfit = []
    for k, scores in ratings.items():
        if k not in key:
            continue
        src = key[k]["kaynak"]
        groups.setdefault(src, []).extend(scores)
        per_outfit.append((float(key[k]["motor_puani"]), statistics.mean(scores), src))

    def stats(xs):
        if not xs:
            return None
        return {
            "n": len(xs),
            "ort": statistics.mean(xs),
            "ss": statistics.stdev(xs) if len(xs) > 1 else 0.0,
            "iyi": sum(x >= 4 for x in xs) / len(xs),
        }

    result = {name: stats(xs) for name, xs in groups.items()}
    result["mann_whitney_p"] = None
    result["spearman"] = None
    try:
        from scipy.stats import mannwhitneyu, spearmanr

        if groups["motor"] and groups["rastgele"]:
            result["mann_whitney_p"] = float(
                mannwhitneyu(groups["motor"], groups["rastgele"], alternative="greater").pvalue
            )
        if len(per_outfit) >= 3:
            rho, p = spearmanr([a for a, _, _ in per_outfit], [b for _, b, _ in per_outfit])
            result["spearman"] = (float(rho), float(p))
    except ImportError:
        pass
    result["per_outfit"] = per_outfit
    return result


def cmd_analyze(args):
    folder = Path(args.klasor)
    key = load_key(folder / "anket_anahtar.csv")
    ratings, participants = load_responses(folder / "anket_yanitlar.csv")
    if not ratings:
        sys.exit("Yanıt yok: anket_yanitlar.csv içindeki puanları doldurun")
    r = summarize(key, ratings)

    print(f"Katılımcı: {participants}, kombin: {len(r['per_outfit'])}\n")
    print(f"{'kaynak':<10}{'puan sayısı':>12}{'ortalama':>10}{'ss':>7}{'4-5 oranı':>11}")
    for name in ("motor", "rastgele"):
        s = r.get(name)
        if s:
            print(f"{name:<10}{s['n']:>12}{s['ort']:>10.2f}{s['ss']:>7.2f}{100 * s['iyi']:>10.0f}%")
    if r["mann_whitney_p"] is not None:
        p = r["mann_whitney_p"]
        verdict = "anlamlı (p < 0.05)" if p < 0.05 else "anlamlı değil (p ≥ 0.05)"
        print(f"\nMann-Whitney U (motor > rastgele, tek yönlü): p = {p:.4f} → {verdict}")
    if r["spearman"] is not None:
        rho, p = r["spearman"]
        print(f"Spearman (motor puanı ~ ortalama insan puanı, kombin başına): "
              f"ρ = {rho:.2f}, p = {p:.4f}")

    print("\nKombin başına (motor puanına göre sıralı):")
    for score, mean, src in sorted(r["per_outfit"], reverse=True):
        print(f"  {src:<9} motor {score:.2f}  insan {mean:.2f}")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    h = sub.add_parser("hazirla", help="anket dosyalarını oluştur")
    h.add_argument("--email", required=True)
    h.add_argument("--parola", required=True)
    h.add_argument("--sunucu", default="http://127.0.0.1:8000")
    h.add_argument("--adet", type=int, default=10,
                   help="motor ve rastgele kombin sayısı (her biri)")
    h.add_argument("--mevsim", choices=["yaz", "kis", "ilkbahar", "sonbahar", "tum"])
    h.add_argument("--klasor", default="anket")
    h.add_argument("--uzerine-yaz", action="store_true")
    a = sub.add_parser("analiz", help="yanıtları analiz et")
    a.add_argument("--klasor", default="anket")
    args = ap.parse_args()
    cmd_prepare(args) if args.cmd == "hazirla" else cmd_analyze(args)


if __name__ == "__main__":
    main()
