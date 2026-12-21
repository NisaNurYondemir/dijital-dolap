"""Düzeltilmiş tarama satırlarından prob eğitim kümesi seçimi."""
from scripts.train_category_probe import MIN_PER_CLASS, training_rows

CATS = ["sal", "atki", "sneaker", "bot"]


def test_skips_wrong_regions_merged_parts_and_rare_classes():
    rows = (
        [{"dogru": "sal"}] * MIN_PER_CLASS
        + [{"dogru": "atki"}] * (MIN_PER_CLASS - 1)       # çok az örnek
        + [{"dogru": "yanlis_bolge"}, {"dogru": "birlesik"}, {"dogru": "pijama"}]
    )
    kept = training_rows(rows, CATS)
    assert [r["dogru"] for r in kept] == ["sal"] * MIN_PER_CLASS


def test_labeled_images_reads_category_folders(tmp_path):
    from scripts.train_category_probe import labeled_images

    for name in ("sal", "atki", "bilinmeyen"):
        (tmp_path / name).mkdir()
        (tmp_path / name / "a.jpg").write_bytes(b"x")
    (tmp_path / "sal" / "not.txt").write_text("x")
    found = labeled_images(tmp_path, CATS)
    assert [(p.name, label) for p, label in found] == [("a.jpg", "atki"), ("a.jpg", "sal")]
