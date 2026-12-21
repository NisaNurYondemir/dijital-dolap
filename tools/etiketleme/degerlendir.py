"""etiketler.json'a göre modelin boydan (toplu) ve tek parça analiz başarısını ölçer.

Test payı: fotoğraf kimliğinin md5'ine göre sabit 1/3 (eğitimde hiç kullanılmaz).
    python degerlendir.py [etiketler.json] [--hepsi]   (--hepsi: test payı yerine tüm fotoğraflar)
"""
import hashlib
import json
import os
import sys
from collections import Counter, defaultdict
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[2] / "backend"
sys.path.insert(0, str(BACKEND))
from taxonomy import SUBTYPES, main_of  # noqa: E402

KOK = Path(os.environ.get(
    "ETIKET_KOK", Path(__file__).resolve().parents[2] / "datasets" / "kendi_fotograflar"))


def is_test(photo_id):
    return int(hashlib.md5(photo_id.encode()).hexdigest(), 16) % 3 == 0


def ad(k):
    return SUBTYPES[k][1] if k in SUBTYPES else k


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    path = Path(args[0]) if args else KOK / "_kontrol" / "etiketler.json"
    rows = json.loads(path.read_text(encoding="utf-8"))["ozet"]
    rows = [r for r in rows if r["kontrol"] and ("--hepsi" in sys.argv or is_test(r["id"]))]
    print(f"Ölçülen fotoğraf: {len(rows)} ({'tümü' if '--hepsi' in sys.argv else 'test payı'})\n")
    for klasor in ("kombin", "ayakkabi", "magaza"):
        rs = [r for r in rows if r["klasor"] == klasor]
        if not rs:
            continue
        found = sum(len(r["parcalar"]) for r in rs)
        bos = sum(p["etiket"] == "yok" for r in rs for p in r["parcalar"])
        eksik = sum(len(r["eksik"]) for r in rs)
        gercek = [(p["tahmin"], p["etiket"]) for r in rs for p in r["parcalar"] if p["etiket"] != "yok"]
        alt = sum(t == e for t, e in gercek); ana = sum(main_of(t) == main_of(e) for t, e in gercek)
        print(f"== {klasor}: {len(rs)} fotoğraf")
        if klasor == "kombin":
            toplam_parca = len(gercek) + eksik
            print(f"  Parça bulma (gerçek parçaların bulunan oranı): {len(gercek)}/{toplam_parca} = {len(gercek)/max(toplam_parca,1):.1%}")
            print(f"  Boşa bulunan bölge: {bos}/{found} = {bos/max(found,1):.1%}")
            uctan = alt / max(toplam_parca, 1)
            print(f"  Uçtan uca (bulunan VE alt türü doğru / tüm parçalar): {alt}/{toplam_parca} = {uctan:.1%}")
        print(f"  Ana kategori doğru: {ana}/{len(gercek)} = {ana/max(len(gercek),1):.1%}")
        print(f"  Alt tür doğru:      {alt}/{len(gercek)} = {alt/max(len(gercek),1):.1%}")
        per = defaultdict(Counter)
        for t, e in gercek:
            per[e]["n"] += 1; per[e]["ok"] += t == e
        print("  Alt tür bazında (gerçek etiket): " + ", ".join(
            f"{ad(k)} {c['ok']}/{c['n']}" for k, c in sorted(per.items(), key=lambda x: -x[1]["n"])))
        conf = Counter((e, t) for t, e in gercek if t != e)
        print("  En sık karışanlar (gerçek -> tahmin): " + ", ".join(
            f"{ad(e)}→{ad(t)} {n}" for (e, t), n in conf.most_common(8)))
        print()


if __name__ == "__main__":
    main()
