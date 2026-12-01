import pytest
from pydantic import ValidationError

from schemas.clothing import ClothingCreate, ClothingUpdate


def test_create_accepts_taxonomy_fields():
    item = ClothingCreate(
        category="jean", season="tum", main_category="alt",
        category_source="clip", category_confidence=0.82,
    )
    assert item.main_category == "alt"
    assert item.category_source == "clip"


def test_create_without_main_category_is_still_valid():
    item = ClothingCreate(category="tshirt", season="yaz")
    assert item.main_category is None
    assert item.category_source is None


def test_invalid_main_category_and_source_rejected():
    with pytest.raises(ValidationError):
        ClothingCreate(category="jean", season="tum", main_category="pantolonlar")
    with pytest.raises(ValidationError):
        ClothingUpdate(category_source="tahmin")
    with pytest.raises(ValidationError):
        ClothingUpdate(category_confidence=1.5)
