"""Eski renk adlandırmasıyla "turuncu" kalmış parçaların adını yeniler.

Renk adı kuralları 2026-12-15'te inceltildi: fotoğrafta HSL doygunluğu
şişen krem / bej / pudra / deve tüyü tonlar artık "turuncu" adını almıyor.
Bu betik yalnızca adı otomatik "turuncu" (açık/koyu dahil) olan ve yeni
kurala göre farklı ad alan parçaları değiştirir; kullanıcının kendi
yazdığı adlara (ör. "hardal") dokunmaz.

Varsayılan kuru çalıştırmadır (yalnızca listeler):
    python scripts/renk_adlarini_guncelle.py
Değişiklikleri yazmak için (önce veritabanı yedeği alın):
    python scripts/renk_adlarini_guncelle.py --uygula
"""
import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

OLD_NAMES = {"turuncu", "açık turuncu", "koyu turuncu"}


def plan_changes(items):
    """(parça, eski ad, yeni ad) listesi; değişmeyecekler atlanır."""
    from analysis import color_name

    changes = []
    for item in items:
        if (item.color_name or "").strip().lower() not in OLD_NAMES:
            continue
        new = color_name(item.hue, item.saturation, item.lightness)
        if new and new != item.color_name:
            changes.append((item, item.color_name, new))
    return changes


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--uygula", action="store_true",
                        help="değişiklikleri veritabanına yaz")
    args = parser.parse_args(argv)

    from database import SessionLocal
    from models import calendar_event, occasion, outfit, user  # noqa: F401
    from models.clothing import Clothing

    db = SessionLocal()
    try:
        items = db.query(Clothing).filter(Clothing.deleted_at.is_(None)).all()
        changes = plan_changes(items)
        for item, old, new in changes:
            print(f"#{item.id} (kullanıcı {item.user_id}, {item.category}): "
                  f"{old} -> {new}")
        if not changes:
            print("Değişecek renk adı yok.")
            return
        if args.uygula:
            for item, _, new in changes:
                item.color_name = new
            db.commit()
            print(f"{len(changes)} parçanın renk adı güncellendi.")
        else:
            print(f"{len(changes)} parça değişecek. Yazmak için --uygula ekleyin.")
    finally:
        db.close()


if __name__ == "__main__":
    main()
