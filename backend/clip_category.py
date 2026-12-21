"""CLIP (ViT-B/32) ile kıyafet kategorisi tahmini.

CLIP İngilizce odaklı eğitildiği için uygulamanın iç kategori anahtarları
("tshirt", "takim elbise", ...) doğrudan prompt olarak kullanılmaz. Bunun
yerine her anahtar İngilizce karşılıklarına ve birden çok prompt şablonuna
(prompt ensembling) eşlenir. Metin özellikleri bir kez hesaplanıp önbelleğe
alınır; böylece her istekte yeniden hesaplanmaz.

Kategoriler iki seviyelidir (bkz. taxonomy.py): `predict_hierarchical` önce
ana kategoriyi (alt tür olasılıklarının toplamı) seçer, ardından o ana
kategorinin içinden alt türü seçer. Eski arayüz (CATEGORIES,
predict_top_categories, predict_category) çalışmaya devam eder.
"""
import io
from pathlib import Path

import clip
import torch
from PIL import Image

from taxonomy import SUBTYPES, hierarchical_prediction

# Model bir kez yüklenir
device = "cuda" if torch.cuda.is_available() else "cpu"
model, preprocess = clip.load("ViT-B/32", device=device)
model.eval()

# Uygulama/veritabanı alt tür anahtarları ve CLIP'in anladığı İngilizce
# karşılıklar taksonomiden (tek kaynak) üretilir. Anahtarlar DB ve Flutter ile
# aynıdır ("takim elbise" gibi boşluklu yazımlar korunur).
CATEGORIES = list(SUBTYPES.keys())
ENGLISH_LABELS = {key: english for key, (_, _, english) in SUBTYPES.items()}
# Prompt şablonları: {} yerine İngilizce karşılık gelir.
PROMPT_TEMPLATES = [
    "a photo of a {}",
    "a photo of a {}, a piece of clothing",
    "a close-up photo of a {}",
    "a product photo of a {} on a white background",
    "a person wearing a {}",
]

# CLIP'in öğrenilmiş sıcaklığı (exp(logit_scale) ~ 100).
CLIP_LOGIT_SCALE = 100.0

# Kullanıcının düzelttiği örneklerle eğitilmiş lineer prob (isteğe bağlı,
# scripts/train_category_probe.py üretir). Varsa zero-shot olasılıklarıyla
# log-olasılık toplamı olarak birleştirilir; probun görmediği alt türler
# zero-shot'a kalır. Dosya repoda tutulmaz (.gitignore: *.pt).
PROBE_PATH = Path(__file__).with_name("weights") / "category_probe.pt"
PROBE_FLOOR = 1e-4      # probun bilmediği alt türün olasılık tabanı
_probe = None
_probe_checked = False

# Geriye dönük uyumluluk: eski kod PROMPTS'u içe aktarıyor olabilir.
PROMPTS = [t.format(ENGLISH_LABELS[c][0]) for c in CATEGORIES for t in PROMPT_TEMPLATES]


def _build_text_features() -> torch.Tensor:
    """Her kategori için şablon ortalamalarını alıp normalize eder (N x D)."""
    prompts: list[str] = []
    owner: list[int] = []
    for idx, cat in enumerate(CATEGORIES):
        for name in ENGLISH_LABELS[cat]:
            for tpl in PROMPT_TEMPLATES:
                prompts.append(tpl.format(name))
                owner.append(idx)

    tokens = clip.tokenize(prompts).to(device)
    with torch.no_grad():
        feats = model.encode_text(tokens)
        feats = feats / feats.norm(dim=-1, keepdim=True)

    dim = feats.shape[-1]
    protos = torch.zeros(len(CATEGORIES), dim, device=device)
    for idx in range(len(CATEGORIES)):
        rows = feats[[j for j, o in enumerate(owner) if o == idx]]
        mean = rows.mean(dim=0)
        protos[idx] = mean / mean.norm()
    return protos


_text_features: "torch.Tensor | None" = None


def _get_text_features() -> torch.Tensor:
    global _text_features
    if _text_features is None:
        _text_features = _build_text_features()
    return _text_features


def image_features(image_bytes: bytes) -> torch.Tensor:
    """Görselin normalize edilmiş CLIP gömme vektörünü döner (1 x D).

    Kategori ve desen sınıflandırıcıları aynı vektörü paylaşabilsin diye
    dışa açıldı; böylece görsel her istekte iki kez kodlanmaz.
    """
    image = preprocess(
        Image.open(io.BytesIO(image_bytes)).convert("RGB")
    ).unsqueeze(0).to(device)
    with torch.no_grad():
        feat = model.encode_image(image)
    return feat / feat.norm(dim=-1, keepdim=True)


def _load_probe():
    """Eğitilmiş kategori probunu yükler: (Linear, sütun indeksleri, ağırlık) ya da None."""
    global _probe, _probe_checked
    if not _probe_checked:
        _probe_checked = True
        if PROBE_PATH.is_file():
            blob = torch.load(PROBE_PATH, map_location=device, weights_only=True)
            classes = [c for c in blob["classes"]]
            head = torch.nn.Linear(blob["in_features"], len(classes))
            head.load_state_dict(blob["state_dict"])
            head.eval().to(device)
            columns = [CATEGORIES.index(c) for c in classes if c in CATEGORIES]
            if len(columns) == len(classes):
                _probe = (head, torch.tensor(columns, device=device), float(blob["weight"]))
    return _probe


def blend_with_probe(zero_shot: torch.Tensor, feat: torch.Tensor, probe) -> torch.Tensor:
    """Zero-shot olasılıklarını (N) prob tahminiyle birleştirir."""
    head, columns, weight = probe
    with torch.no_grad():
        probe_log = torch.full_like(zero_shot, torch.log(torch.tensor(PROBE_FLOOR)).item())
        probe_log[columns] = head(feat.float()).log_softmax(dim=-1)[0]
        return (zero_shot.clamp_min(1e-9).log() + weight * probe_log).softmax(dim=-1)


def _subtype_probs(feat: torch.Tensor) -> torch.Tensor:
    with torch.no_grad():
        logits = CLIP_LOGIT_SCALE * feat @ _get_text_features().T
        probs = logits.softmax(dim=-1)[0]
    probe = _load_probe()
    return blend_with_probe(probs, feat, probe) if probe is not None else probs


def probabilities(image_bytes: bytes):
    """Görsel için tüm alt türlere ait olasılık vektörü döner (numpy array)."""
    return _subtype_probs(image_features(image_bytes)).cpu().numpy()


def top_categories_from_features(feat: torch.Tensor, k: int = 3) -> list[tuple[str, float]]:
    """Önceden çıkarılmış görsel özelliğinden en olası k kategori."""
    probs = _subtype_probs(feat)
    top = probs.argsort(descending=True)[:k]
    return [(CATEGORIES[int(i)], float(probs[int(i)])) for i in top]


def predict_top_categories(image_bytes: bytes, k: int = 3) -> list[tuple[str, float]]:
    """En olası k kategoriyi (ad, olasılık) olarak, en olasıdan başlayarak döner."""
    return top_categories_from_features(image_features(image_bytes), k=k)


def predict_category(image_bytes: bytes) -> str:
    return predict_top_categories(image_bytes, k=1)[0][0]


def subtype_probabilities(feat: torch.Tensor) -> list[float]:
    """Alt tür olasılıkları (CATEGORIES sırasıyla)."""
    return [float(p) for p in _subtype_probs(feat).cpu().tolist()]


def hierarchical_from_probs(probs, k: int = 3) -> dict:
    """Alt tür olasılık vektöründen (CATEGORIES sırasıyla) iki seviyeli tahmin."""
    return hierarchical_prediction(CATEGORIES, [float(p) for p in probs], k=k)

def predict_hierarchical(feat: torch.Tensor, k: int = 3) -> dict:
    """Önceden çıkarılmış görsel özelliğinden ana kategori + alt tür tahmini.

    Dönüş: {main_category, main_candidates: [(ana, olasılık)] (ilk 3),
    category (alt tür), category_confidence, category_candidates: seçilen
    ana kategorinin içinden ilk k (alt tür, olasılık)}.
    """
    return hierarchical_from_probs(_subtype_probs(feat).cpu().tolist(), k=k)