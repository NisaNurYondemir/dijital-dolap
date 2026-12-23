"""Kategori probunun zero-shot tahminle birleştirilmesi (model gerekmez)."""
import pytest

torch = pytest.importorskip("torch")
from probe_blend import combine_probabilities  # noqa: E402

# Sıra: blazer, kaban, takım elbise. Prob yalnızca ilk ikisini tanıyor.
COLUMNS = [0, 1]


def _combine(zero_shot, probe, weight=1.0):
    return combine_probabilities(
        torch.tensor(zero_shot), torch.tensor(probe).log(), COLUMNS, weight
    )


def test_subtype_unknown_to_probe_keeps_its_probability():
    out = _combine([0.05, 0.05, 0.90], [0.9, 0.1])
    assert float(out[2]) == pytest.approx(0.90)
    assert int(out.argmax()) == 2


def test_probe_still_reorders_known_subtypes():
    out = _combine([0.35, 0.55, 0.10], [0.9, 0.1])
    assert int(out.argmax()) == 0
    # 0.35*0.9 : 0.55*0.1, toplamları 0.90 kalacak şekilde
    assert float(out[0]) == pytest.approx(0.90 * 0.315 / 0.370, abs=1e-4)


def test_result_is_a_distribution_for_batches():
    out = _combine([[0.2, 0.3, 0.5], [0.6, 0.4, 0.0]], [[0.5, 0.5], [0.1, 0.9]])
    assert out.sum(dim=-1).tolist() == pytest.approx([1.0, 1.0])
    assert float(out[0, 2]) == pytest.approx(0.5)


def test_input_is_not_modified():
    zero_shot = torch.tensor([0.2, 0.3, 0.5])
    combine_probabilities(zero_shot, torch.tensor([0.5, 0.5]).log(), COLUMNS, 1.0)
    assert zero_shot.tolist() == pytest.approx([0.2, 0.3, 0.5])
