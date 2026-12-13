import json

import contributions


def test_save_update_and_revoke(tmp_path, monkeypatch):
    monkeypatch.setattr(contributions, "CONTRIB_DIR", tmp_path / "katki")
    image = tmp_path / "x.png"
    image.write_bytes(b"png")
    contributions.save_contribution(7, 3, image, "gomlek", "ust", "trenckot", 0.4)
    meta = json.loads((tmp_path / "katki/7/3.json").read_text(encoding="utf-8"))
    assert meta["corrected"] is True and meta["clip_category"] == "trenckot"
    contributions.update_label(7, 3, "trenckot", "dis")
    meta = json.loads((tmp_path / "katki/7/3.json").read_text(encoding="utf-8"))
    assert meta["corrected"] is False
    assert contributions.count_for(7) == 1
    assert contributions.delete_all(7) == 1
    assert not (tmp_path / "katki/7").exists()


def test_missing_image_is_skipped(tmp_path, monkeypatch):
    monkeypatch.setattr(contributions, "CONTRIB_DIR", tmp_path / "katki")
    assert contributions.save_contribution(1, 1, tmp_path / "yok.png", "tshirt", "ust") is None
    assert contributions.count_for(1) == 0
