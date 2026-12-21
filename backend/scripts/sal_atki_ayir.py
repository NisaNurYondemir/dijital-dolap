"""Eski "Şal/atkı" kayıtlarını fotoğrafa bakarak şal ya da atkı yapar.

2026-12-20'de "sal" kategorisi ikiye ayrıldı: "sal" (örtü, pashmina) ve
"atki" (kışlık boyun atkısı). Önceden eklenmiş "sal" parçalar SQL ile
ayrılamaz; bu betik her parçanın kayıtlı görselini CLIP'e yeniden verir ve
yalnızca şal ile atkı arasında karar verdirir. Kullanıcının elle seçtiği
kategoriler (category_source = "manual") değiştirilmez.

Varsayılan kuru çalıştırmadır (yalnızca listeler):
    python scripts/sal_atki_ayir.py
Değişiklikleri yazmak için (önce veritabanı yedeği alın):
    python scripts/sal_atki_ayir.py --uygula
"""
import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))


def shawl_or_scarf(probs: dict[str, float]) -> str:
    """Alt tür olasılıklarından yalnızca şal/atkı arasında seçim."""
    return "atki" if probs.get("atki", 0.0) > probs.get("sal", 0.0) else "sal"


def main(argv=None):  # pragma: no cover - veritabanı ve model gerekir
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--uygula", action="store_true",
                        help="değişiklikleri veritabanına yaz")
    args = parser.parse_args(argv)

    from clip_category import CATEGORIES, image_features, subtype_probabilities
    from database import SessionLocal
    from models import calendar_event, occasion, outfit, user  # noqa: F401
    from models.clothing import Clothing

    db = SessionLocal()
    try:
        items = (
            db.query(Clothing)
            .filter(Clothing.deleted_at.is_(None), Clothing.category == "sal")
            .all()
        )
        changed = 0
        for item in items:
            if item.category_source == "manual":
                continue
            path = ROOT / (item.image_path or "")
            if not item.image_path or not path.is_file():
                print(f"#{item.id}: görsel yok, atlandı")
                continue
            probs = dict(zip(CATEGORIES, subtype_probabilities(
                image_features(path.read_bytes())
            )))
            new = shawl_or_scarf(probs)
            if new != item.category:
                changed += 1
                print(f"#{item.id} ({item.color_name or 'renksiz'}): şal → atkı")
                if args.uygula:
                    item.category = new
        if args.uygula:
            db.commit()
        print(f"{len(items)} şal/atkı parçası incelendi, {changed} tanesi atkı"
              + (" yapıldı." if args.uygula else " olacak (kuru çalıştırma)."))
    finally:
        db.close()


if __name__ == "__main__":
    main()
