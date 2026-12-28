"""Eğitilmiş katmanın zero-shot olasılıklarıyla birleştirilmesi."""
import numpy as np
import pytest

from probe_blend import blend
from taxonomy import SUBTYPES, hierarchical_prediction

TYPES = list(SUBTYPES)
UNKNOWN = {"tulum", "takim elbise", "ic camasir", "corap", "kulotlu corap"}
COLUMNS = [i for i, t in enumerate(TYPES) if t not in UNKNOWN]


def _probs(**named) -> np.ndarray:
    """Verilen türlere olasılık, kalanı diğer türlere eşit dağıtılmış vektör."""
    named = {k.replace("_", " "): v for k, v in named.items()}
    rest = (1 - sum(named.values())) / (len(TYPES) - len(named))
    return np.array([named.get(t, rest) for t in TYPES])


def _uniform_log() -> np.ndarray:
    return np.full(len(COLUMNS), -np.log(len(COLUMNS)))


def _random_log(rng, n: int) -> np.ndarray:
    logits = rng.normal(size=(n, len(COLUMNS))) * 3
    return logits - np.log(np.exp(logits).sum(axis=1, keepdims=True))


def test_unknown_types_keep_their_probability_and_sum_is_one():
    rng = np.random.default_rng(0)
    zero_shot = rng.dirichlet(np.ones(len(TYPES)), size=20)
    out = blend(zero_shot, _random_log(rng, 20), COLUMNS)
    unknown = [i for i in range(len(TYPES)) if i not in COLUMNS]
    np.testing.assert_allclose(out[:, unknown], zero_shot[:, unknown])
    np.testing.assert_allclose(out.sum(axis=1), 1)


def test_neutral_layer_changes_nothing():
    zero_shot = _probs(takim_elbise=0.45, blazer=0.27, kaban=0.19)
    np.testing.assert_allclose(blend(zero_shot, _uniform_log(), COLUMNS), zero_shot)


def test_suit_is_not_suppressed():
    """0,45 takım elbise; 0,27 blazer; 0,19 kaban: nötr katmanda takım elbise."""
    zero_shot = _probs(takim_elbise=0.45, blazer=0.27, kaban=0.19)
    out = blend(zero_shot, _uniform_log(), COLUMNS)
    assert hierarchical_prediction(TYPES, list(out))["category"] == "takim elbise"


def test_layer_still_reorders_known_types():
    zero_shot = _probs(sneaker=0.4, bot=0.45)
    log = np.full(len(COLUMNS), -8.0)
    log[COLUMNS.index(TYPES.index("sneaker"))] = -0.01
    out = blend(zero_shot, log, COLUMNS)
    assert TYPES[int(out.argmax())] == "sneaker"


@pytest.mark.parametrize("weight", [0.0, 1.0])
def test_single_vector_and_batch_agree(weight):
    rng = np.random.default_rng(1)
    zero_shot = rng.dirichlet(np.ones(len(TYPES)), size=3)
    log = _random_log(rng, 3)
    batch = blend(zero_shot, log, COLUMNS, weight)
    np.testing.assert_allclose(blend(zero_shot[1], log[1], COLUMNS, weight), batch[1])
