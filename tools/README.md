# Araçlar

Uygulamanın çalışması için gerekli değildir; model denemelerinde veri toplamak,
etiketlemek ve ölçmek için kullanıldı. Sonuçlar `backend/ML_DENEYLERI.md`
içinde anlatılır.

| Klasör | Ne yapar |
|---|---|
| `dataset/` | Eksik kategoriler için araştırma veri setlerinden görsel toplar. Görseller repoda yoktur; `internet_labels/` yalnızca etiketleri, kaynak ve lisans bilgisini tutar |
| `etiketleme/` | Kendi çekilen fotoğrafları modelden geçirip kontrol sayfası hazırlar, düzeltilen etiketlerle başarıyı ölçer |
| `shoe_subtypes/` | Ayakkabı alt türü denemeleri (istem varyantları, adaptör, Zappos50K ve Openverse örnekleri) |
| `generate_wood.py` | Uygulamanın açık ve koyu ahşap dokularını (sayfa zemini, dolap kapağı) üretir |

Veri setleri varsayılan olarak repo kökündeki `datasets/` klasöründe aranır
(git'e girmez). Başka bir yer için `VERI_KOK`, kendi fotoğraflarınız için
`ETIKET_KOK` ortam değişkenini verin.
