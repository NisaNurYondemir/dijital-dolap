"""Gönüllü veri paylaşımı (kategori modelini iyileştirmek için).

İLKE: Kullanıcı açıkça kabul etmedikçe HİÇBİR veri saklanmaz.

- Varsayılan kapalıdır (users.data_sharing = False).
- Kabul eden kullanıcının yeni eklediği kıyafetin arka planı kaldırılmış
  fotoğrafı ve kullanıcının seçtiği/düzelttiği kategori, modelin o anki
  tahminiyle birlikte ayrı bir klasöre kopyalanır. E-posta, kullanıcı adı,
  konum gibi bilgiler bu kayda yazılmaz.
- Kullanıcı izni geri çekerse o kullanıcının paylaştığı tüm örnekler silinir.
- Kıyafet silinirse o kıyafete ait örnek de silinir.

Toplanan örnekler scripts/export_contributions.py ile eğitim klasörüne
(<sınıf>/<görsel>) dökülür; CLIP lineer katmanı (train_linear_probe.py)
bu veriyle yeniden eğitilebilir. En değerli örnekler, modelin yanıldığı ve
kullanıcının düzelttiği örneklerdir (clip_category != category).
"""
import json
import os
import shutil
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

CONTRIB_DIR = Path(
    os.getenv("CONTRIB_DIR", Path(__file__).resolve().parent / "katki_verisi")
)


def _user_dir(user_id: int) -> Path:
    return CONTRIB_DIR / str(int(user_id))


def save_contribution(
    user_id: int,
    clothing_id: int,
    image_file: Path,
    category: str,
    main_category: Optional[str],
    clip_category: Optional[str] = None,
    clip_confidence: Optional[float] = None,
) -> Optional[Path]:
    """Bir örneği kaydeder; görsel yoksa sessizce geçer."""
    if not image_file.is_file():
        return None
    folder = _user_dir(user_id)
    folder.mkdir(parents=True, exist_ok=True)
    target = folder / f"{int(clothing_id)}.png"
    shutil.copyfile(image_file, target)
    meta = {
        "category": category,
        "main_category": main_category,
        "clip_category": clip_category,
        "clip_confidence": clip_confidence,
        "corrected": bool(clip_category) and clip_category != category,
        "created_at": datetime.now(timezone.utc).isoformat(),
    }
    target.with_suffix(".json").write_text(
        json.dumps(meta, ensure_ascii=False), encoding="utf-8"
    )
    return target


def update_label(user_id: int, clothing_id: int, category: str,
                 main_category: Optional[str]) -> None:
    """Kullanıcı kategoriyi sonradan düzeltirse etiketi günceller."""
    meta_path = _user_dir(user_id) / f"{int(clothing_id)}.json"
    if not meta_path.is_file():
        return
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    meta["category"] = category
    meta["main_category"] = main_category
    meta["corrected"] = bool(meta.get("clip_category")) and meta["clip_category"] != category
    meta_path.write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")


def delete_contribution(user_id: int, clothing_id: int) -> None:
    folder = _user_dir(user_id)
    (folder / f"{int(clothing_id)}.png").unlink(missing_ok=True)
    (folder / f"{int(clothing_id)}.json").unlink(missing_ok=True)


def delete_all(user_id: int) -> int:
    """İzin geri çekildiğinde kullanıcının tüm örneklerini siler."""
    folder = _user_dir(user_id)
    if not folder.is_dir():
        return 0
    count = len(list(folder.glob("*.png")))
    shutil.rmtree(folder, ignore_errors=True)
    return count


def count_for(user_id: int) -> int:
    folder = _user_dir(user_id)
    return len(list(folder.glob("*.png"))) if folder.is_dir() else 0
