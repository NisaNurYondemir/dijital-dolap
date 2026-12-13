"""Eksik 8 kategori icin internetteki arastirma veri setlerinden gorsel toplar.

SADECE bitirme projesi / akademik kullanim icindir. Kaynaklarin cogu ticari
kullanima kapali ya da belirsizdir; Play Store surumunde bu gorseller ve bunlarla
egitilen her sey guvenli veriyle degistirilmelidir. Bu yuzden her gorselin
kaynagi, lisansi ve URL'si labels.csv / sources.csv'ye yazilir. Gorseller
git'e girmez (datasets/ gitignore'da), sadece bu script ve etiket CSV'leri girer.

Kaynaklar
  fpi      Fashion Product Images (Kaggle, paramaggarwal; HF kopyasi
           ashraq/fashion-product-images-small). Urun fotografi, beyaz zemin.
  polyvore Polyvore Outfits urunleri (Han ve ark. 2017; HF kopyasi Marqo/polyvore).
  zappos   UT Zappos50K (Yu & Grauman, CVPR 2014), sadece akademik kullanim.

HF gorselleri tum parquet indirilmeden datasets-server /filter API'si ile cekilir.

Kullanim
  python fetch_internet.py --out D:\\dijital-dolap-dev\\datasets\\internet --discover
      -> her kaynakta eslesen kategori adlarini ve sayilarini yazar (indirme yok)
  python fetch_internet.py --out D:\\dijital-dolap-dev\\datasets\\internet [--target 250] [--only bot sal]

Cikti (--out altinda)
  images/<etiket>/<kaynak>_<id>.jpg   en uzun kenar 640 px
  labels.csv     depodaki etiket formati (path,source,split,category,...)
  sources.csv    gorsel basina kaynak, lisans, orijinal kategori, URL
  sheets/<etiket>_<n>.jpg   numarali kucuk resim tablolari (hizli goz kontrolu)
"""
import argparse
import csv
import hashlib
import io
import json
import random
import re
import sys
import time
import urllib.parse
import urllib.request
import zipfile
from collections import Counter
from pathlib import Path

from PIL import Image, ImageDraw

UA = "dijital-dolap-dataset-fetch/1.0 (academic project; python urllib)"
DS_API = "https://datasets-server.huggingface.co"
ZAPPOS_URL = "https://vision.cs.utexas.edu/projects/finegrained/utzap50k/ut-zap50k-images-square.zip"

LICENSES = {
    "fpi": "research-only: Kaggle Fashion Product Images (listed MIT; photos (c) Myntra)",
    "polyvore": "research-only: Polyvore Outfits, Han et al. 2017 (product photos (c) owners)",
    "zappos": "academic-non-commercial: UT Zappos50K, Yu & Grauman 2014",
}

HF = {
    "fpi": {"dataset": "ashraq/fashion-product-images-small", "col": "articleType",
            "id": "id", "title": "productDisplayName", "extra": ["baseColour", "gender"]},
    "polyvore": {"dataset": "Marqo/polyvore", "col": "category",
                 "id": "item_ID", "title": "text", "extra": []},
}

# etiket -> (depodaki alt tur anahtari, [(kaynak, SQL ILIKE kaliplari, kabul regex, ret regex)])
# Kabul/ret regex'leri orijinal kategori adina uygulanir.
LABELS = {
    "kazak": ("kazak", [
        ("fpi", ["%sweater%"], r"^sweaters?$", r"sweatshirt"),
        ("polyvore", ["%sweater%", "%pullover%", "%turtleneck%", "%knit%"],
         r"sweater|pullover|turtleneck|knit", r"cardigan|dress|vest|jacket|skirt|sweatshirt|hat|beanie|glove|scarf|pant|top$"),
    ]),
    "bot": ("bot", [
        ("zappos", ["Boots"], None, None),
        ("polyvore", ["%boot%"], r"boot", r"jean|cut|legging|pant|sock|trouser|shorts"),
        # fpi "Booties" = bebek patigi (corap gibi), bot degil; cikarildi
    ]),
    "sandalet": ("sandalet", [
        ("fpi", ["%sandal%"], r"sandal", r"flip"),
        ("zappos", ["Sandals"], None, None),
        ("polyvore", ["%sandal%"], r"sandal", r"flip"),
    ]),
    "takim_elbise": ("takim elbise", [
        ("polyvore", ["%suit%"], r"suit", r"swim|jump|bath|track|sweat|play|body|wet|snow|ski|bikini|one-piece|tankini"),
        ("fpi", ["%suit%"], r"^suits?$", None),
    ]),
    "corap": ("corap", [
        ("fpi", ["%sock%"], r"sock", r"shoe"),
        ("polyvore", ["%sock%"], r"sock", r"shoe|boot"),
    ]),
    "kemer": ("kemer", [
        ("fpi", ["%belt%"], r"^belts?$", None),
        ("polyvore", ["%belt%"], r"belt", r"bag|belted|dress"),
    ]),
    "canta": ("canta", [
        ("fpi", ["%handbag%", "%backpack%", "%clutch%", "%tote%"], r"handbag|backpack|clutch|tote", r"laptop"),
        ("polyvore", ["%bag%", "%backpack%", "%tote%", "%clutch%", "%purse%"],
         r"handbag|shoulder|tote|backpack|clutch|cross.?body|hobo|satchel|purse|bucket|bag",
         r"sleep|tea|make.?up|cosmetic|garbage|laptop|travel|luggage|beach|gym|duffel|bean|case|wallet"),
    ]),
    "sal": ("sal", [
        ("fpi", ["%scar%", "%stole%", "%shawl%"], r"scar[fv]|stole|shawl", r"mascara"),
        ("polyvore", ["%scar%", "%shawl%"], r"scar[fv]|shawl", r"scarlet"),
    ]),
}


def get_json(url, tries=4):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=60) as r:
                return json.load(r)
        except Exception as e:  # noqa: BLE001
            if i == tries - 1:
                raise
            print(f"   tekrar ({e})", file=sys.stderr)
            time.sleep(3 * (i + 1))


_SPLITS = {}


def hf_split(src):
    if src not in _SPLITS:
        ds = HF[src]["dataset"]
        data = get_json(f"{DS_API}/splits?dataset={urllib.parse.quote(ds)}")
        s = data["splits"][0]
        _SPLITS[src] = (s["config"], s["split"])
    return _SPLITS[src]


def hf_filter(src, where, offset, length=100):
    cfg, split = hf_split(src)
    q = urllib.parse.urlencode({"dataset": HF[src]["dataset"], "config": cfg, "split": split,
                                "where": where, "offset": offset, "length": length})
    return get_json(f"{DS_API}/filter?{q}")


def hf_where(src, pat):
    return f"\"{HF[src]['col']}\" ILIKE '{pat}'"


def ok_cat(cat, acc, rej):
    c = (cat or "").lower()
    if acc and not re.search(acc, c):
        return False
    if rej and re.search(rej, c):
        return False
    return True


def hf_items(src, pats, acc, rej, limit):
    """Eslesen satirlari karisik sirada (sayfalar arasinda dagitarak) uretir."""
    spec = HF[src]
    for pat in pats:
        where = hf_where(src, pat)
        try:
            first = hf_filter(src, where, 0, 1)
        except Exception as e:  # noqa: BLE001
            print(f"   [{src}] {pat}: {e}", file=sys.stderr)
            continue
        total = first.get("num_rows_total", 0)
        pages = list(range(0, total, 100))
        random.Random(pat).shuffle(pages)
        got = 0
        for off in pages:
            if got >= limit:
                break
            try:
                data = hf_filter(src, where, off)
            except Exception as e:  # noqa: BLE001
                print(f"   [{src}] {pat} @{off}: {e}", file=sys.stderr)
                continue
            rows = [r["row"] for r in data.get("rows", [])]
            random.Random(off).shuffle(rows)
            for row in rows:
                cat = row.get(spec["col"])
                if not ok_cat(cat, acc, rej):
                    continue
                img = row.get("image") or {}
                if not img.get("src"):
                    continue
                got += 1
                yield {"source": src, "id": str(row.get(spec["id"], "")), "url": img["src"],
                       "orig": cat, "title": str(row.get(spec["title"], ""))[:150],
                       "extra": ";".join(f"{k}={row.get(k)}" for k in spec["extra"] if row.get(k))}
            time.sleep(0.3)


def discover():
    for label, (_, sources) in LABELS.items():
        print(f"== {label}")
        for src, pats, acc, rej in sources:
            if src == "zappos":
                print(f"   zappos: {pats[0]}/* (zip indirilince)")
                continue
            cnt, rejected = Counter(), Counter()
            for pat in pats:
                where = hf_where(src, pat)
                try:
                    total = hf_filter(src, where, 0, 1).get("num_rows_total", 0)
                except Exception as e:  # noqa: BLE001
                    print(f"   [{src}] {pat}: {e}")
                    continue
                # kategori dagilimini gormek icin en fazla 10 sayfa ornekle
                pages = list(range(0, total, 100))
                random.Random(0).shuffle(pages)
                for off in pages[:10]:
                    for r in hf_filter(src, where, off).get("rows", []):
                        cat = r["row"].get(HF[src]["col"])
                        (cnt if ok_cat(cat, acc, rej) else rejected)[cat] += 1
                print(f"   [{src}] {pat}: toplam {total} satir")
            print(f"     kabul: {dict(cnt.most_common(25))}")
            print(f"     ret  : {dict(rejected.most_common(25))}")


def zappos_items(root, top, limit):
    zdir = root / "_zappos"
    zpath = zdir / "ut-zap50k-images-square.zip"
    if not zpath.exists():
        zdir.mkdir(parents=True, exist_ok=True)
        print("   UT Zappos50K zip indiriliyor (~137 MB)...")
        try:
            req = urllib.request.Request(ZAPPOS_URL, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=900) as r, open(str(zpath) + ".part", "wb") as fh:
                while chunk := r.read(1 << 20):
                    fh.write(chunk)
            Path(str(zpath) + ".part").rename(zpath)
        except Exception as e:  # noqa: BLE001
            print(f"   [zappos] indirilemedi: {e}", file=sys.stderr)
            return
    with zipfile.ZipFile(zpath) as z:
        names = [n for n in z.namelist() if n.lower().endswith(".jpg") and f"/{top}/" in n]
        # alt turler (Ankle, Knee High, Flat, Heel...) arasinda dengeli ornekle
        by_sub = {}
        for n in names:
            parts = n.split("/")
            sub = parts[parts.index(top) + 1]
            by_sub.setdefault(sub, []).append(n)
        rng = random.Random(top)
        for v in by_sub.values():
            rng.shuffle(v)
        order = []
        while any(by_sub.values()) and len(order) < limit * 2:
            for v in by_sub.values():
                if v:
                    order.append(v.pop())
        for n in order:
            parts = n.split("/")
            sub = parts[parts.index(top) + 1]
            yield {"source": "zappos", "id": hashlib.md5(n.encode()).hexdigest()[:12],
                   "data": z.read(n), "url": n, "orig": f"{top}/{sub}",
                   "title": parts[-2] if len(parts) > 2 else "", "extra": ""}


def ahash(img):
    g = img.convert("L").resize((8, 8))
    px = list(g.getdata())
    m = sum(px) / 64
    return sum(1 << i for i, p in enumerate(px) if p > m)


def fetch_bytes(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def save_image(raw, dest):
    img = Image.open(io.BytesIO(raw)).convert("RGB")
    if min(img.size) < 60:
        raise ValueError("cok kucuk")
    img.thumbnail((640, 640))
    img.save(dest, "JPEG", quality=90)
    return img


def contact_sheets(files, base, cols=10, cell=160, per=100):
    for start in range(0, len(files), per):
        chunk = files[start:start + per]
        rows = (len(chunk) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * cell, rows * cell), "white")
        d = ImageDraw.Draw(sheet)
        for i, f in enumerate(chunk):
            im = Image.open(f).convert("RGB")
            im.thumbnail((cell - 6, cell - 22))
            x, y = (i % cols) * cell, (i // cols) * cell
            sheet.paste(im, (x + 3, y + 20))
            d.rectangle([x, y, x + 46, y + 18], fill="black")
            d.text((x + 4, y + 3), str(start + i), fill="yellow")
        sheet.save(f"{base}_{start // per}.jpg", "JPEG", quality=80)


def split_of(name, test_ratio=0.2):
    h = int(hashlib.md5(name.encode()).hexdigest(), 16) % 1000
    return "test" if h < test_ratio * 1000 else "train"


LABEL_FIELDS = ["path", "source", "split", "category", "season", "color_name", "hue", "saturation",
                "lightness", "pattern", "review", "original_label", "license", "note"]
SRC_FIELDS = ["label", "idx", "file", "source", "license", "orig_category", "title", "extra", "url"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--target", type=int, default=250, help="etiket basina hedef gorsel")
    ap.add_argument("--only", nargs="*", default=None)
    ap.add_argument("--discover", action="store_true")
    args = ap.parse_args()

    if args.discover:
        discover()
        return

    root = args.out
    (root / "sheets").mkdir(parents=True, exist_ok=True)
    lab_path, src_path = root / "labels.csv", root / "sources.csv"
    old_lab, old_src = [], []
    if args.only and lab_path.exists():  # diger etiketlerin satirlarini koru
        with open(lab_path, encoding="utf-8") as fh:
            old_lab = [r for r in csv.DictReader(fh) if r["note"].split("|")[0] not in args.only]
        with open(src_path, encoding="utf-8") as fh:
            old_src = [r for r in csv.DictReader(fh) if r["label"] not in args.only]

    lab_rows, src_rows, summary = [], [], {}
    for label, (subtype, sources) in LABELS.items():
        if args.only and label not in args.only:
            continue
        print(f"== {label} (hedef {args.target})")
        d = root / "images" / label
        d.mkdir(parents=True, exist_ok=True)
        files, hashes, per_src = [], set(), Counter()
        quota = -(-args.target // len(sources))
        # 1. tur: kaynak basina esit kota, 2. tur: eksigi kalan kaynaklardan tamamla
        for rnd in (1, 2):
            for src, pats, acc, rej in sources:
                need = args.target - len(files)
                if need <= 0:
                    break
                lim = min(quota, need) if rnd == 1 else need
                if rnd == 2:
                    lim += per_src[src]  # daha once alinanlar tekrar uretilir, atlanir
                it = zappos_items(root, pats[0], lim) if src == "zappos" else hf_items(src, pats, acc, rej, lim * 2)
                taken = 0
                for item in it:
                    if taken >= (min(quota, need) if rnd == 1 else need):
                        break
                    safe = re.sub(r"[^A-Za-z0-9_-]", "", item["id"])[:40] or hashlib.md5(item["url"].encode()).hexdigest()[:12]
                    dest = d / f"{src}_{safe}.jpg"
                    if dest in files:
                        continue
                    try:
                        raw = item.get("data") or fetch_bytes(item["url"])
                        img = save_image(raw, dest)
                    except Exception as e:  # noqa: BLE001
                        print(f"   atlandi {item['url'][:70]}: {e}", file=sys.stderr)
                        continue
                    h = ahash(img)
                    if h in hashes:
                        dest.unlink(missing_ok=True)
                        continue
                    hashes.add(h)
                    files.append(dest)
                    per_src[src] += 1
                    taken += 1
                    rel = dest.relative_to(root).as_posix()
                    lab_rows.append({"path": rel, "source": f"internet_{src}", "split": split_of(rel),
                                     "category": subtype, "season": "", "color_name": "", "hue": "",
                                     "saturation": "", "lightness": "", "pattern": "", "review": "kontrol",
                                     "original_label": item["orig"], "license": LICENSES[src],
                                     "note": f"{label}|{item['extra']}"})
                    src_rows.append({"label": label, "idx": len(files) - 1, "file": rel, "source": src,
                                     "license": LICENSES[src], "orig_category": item["orig"],
                                     "title": item["title"], "extra": item["extra"],
                                     "url": item["url"] if src == "zappos" else
                                     f"hf://{HF[src]['dataset']}#{HF[src]['id']}={item['id']}"})
                    if src != "zappos":
                        time.sleep(0.15)
        summary[label] = dict(per_src)
        print(f"   {len(files)} gorsel: {dict(per_src)}")
        if files:
            contact_sheets(files, root / "sheets" / label)

    with open(lab_path, "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=LABEL_FIELDS)
        w.writeheader()
        w.writerows(old_lab + lab_rows)
    with open(src_path, "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=SRC_FIELDS)
        w.writeheader()
        w.writerows(old_src + src_rows)
    print("ozet:", json.dumps(summary, ensure_ascii=False))
    print("bitti:", lab_path)


if __name__ == "__main__":
    main()
