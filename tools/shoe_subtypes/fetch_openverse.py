"""Openverse'ten (CC / kamu malı lisanslı) ayakkabı alt türü görselleri indirir.

Her görselin lisansı, sahibi ve kaynak sayfası sources.csv'ye yazılır.
Görseller yalnızca yerelde tutulur (git'e girmez).
python fetch_openverse.py [--pages 6]
"""
import argparse
import csv
import hashlib
import io
import json
import os
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

from PIL import Image

VERI_KOK = Path(os.environ.get("VERI_KOK", Path(__file__).resolve().parents[2] / "datasets"))
OUT = VERI_KOK / "shoe-subtypes" / "openverse"
UA = "dijital-dolap-research/1.0 (student project)"
QUERIES = {
    "terlik": ["house slippers", "flip flops", "slide sandals", "bedroom slippers"],
    "sneaker": ["sneakers", "running shoes", "trainers shoes"],
    "loafer": ["loafers shoes", "ballet flats", "moccasins shoes"],
    "ayakkabi": ["oxford shoes", "brogues", "leather dress shoes"],
    "topuklu": ["high heels", "stiletto heels", "pumps shoes"],
    "bot": ["ankle boots", "chelsea boots", "winter boots"],
    "cizme": ["knee high boots", "riding boots", "thigh high boots"],
    "sandalet": ["sandals", "strappy sandals", "sport sandals"],
}


def get(url, tries=4, binary=False):
    for t in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=30) as r:
                data = r.read()
            return data if binary else json.loads(data)
        except urllib.error.HTTPError as e:
            if e.code == 429:
                wait = 60 * (t + 1)
                print(f"   429, {wait}s bekleniyor", file=sys.stderr)
                time.sleep(wait)
                continue
            if e.code in (401, 403, 404):
                return None
            time.sleep(3 * (t + 1))
        except Exception:
            time.sleep(3 * (t + 1))
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pages", type=int, default=6)
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    src_file = OUT / "sources.csv"
    seen = set()
    rows = []
    if src_file.exists():
        rows = list(csv.DictReader(open(src_file, encoding="utf-8")))
        seen = {r["id"] for r in rows}
    fields = ["label", "query", "id", "file", "license", "license_version", "creator",
              "landing_url", "url", "title", "source"]
    for label, queries in QUERIES.items():
        (OUT / label).mkdir(exist_ok=True)
        for q in queries:
            if sum(r["query"] == q for r in rows) >= 90:
                continue  # önceki çalıştırmada tamamlandı
            got = 0
            for page in range(1, args.pages + 1):
                url = ("https://api.openverse.org/v1/images/?" + urllib.parse.urlencode(
                    {"q": q, "page": page, "page_size": 20, "mature": "false"}))
                res = get(url)
                time.sleep(3.5)
                if not res or not res.get("results"):
                    break
                for it in res["results"]:
                    if it["id"] in seen:
                        continue
                    seen.add(it["id"])
                    raw = get(it.get("thumbnail") or it["url"], binary=True) or get(it["url"], binary=True)
                    if not raw:
                        continue
                    try:
                        im = Image.open(io.BytesIO(raw)).convert("RGB")
                    except Exception:
                        continue
                    if min(im.size) < 120:
                        continue
                    im.thumbnail((512, 512))
                    fn = f"{label}/ov_{hashlib.md5(it['id'].encode()).hexdigest()[:12]}.jpg"
                    im.save(OUT / fn, quality=90)
                    rows.append({"label": label, "query": q, "id": it["id"], "file": fn,
                                 "license": it.get("license"), "license_version": it.get("license_version"),
                                 "creator": it.get("creator"), "landing_url": it.get("foreign_landing_url"),
                                 "url": it.get("url"), "title": it.get("title"), "source": it.get("source")})
                    got += 1
            print(f"{label} / {q}: {got}", flush=True)
            with open(src_file, "w", newline="", encoding="utf-8") as f:
                w = csv.DictWriter(f, fieldnames=fields)
                w.writeheader()
                w.writerows(rows)
    print("bitti", len(rows))


if __name__ == "__main__":
    main()
