# Kıyafet Kategori Modeli — Doğruluk Çalışması

Bu dosya, kategori tahmininin doğruluğunu artırmak için yapılanları ve
ölçüm sonuçlarını özetler. Tüm çalışma `dijital-dolap-dev` kopyasında,
`ml-model` dalında yapılmıştır; `main` dalına dokunulmamıştır.

## 1. Sorunun teşhisi

`clip_category.py` içinde CLIP (ViT-B/32) şu şekilde çalışıyordu:

```python
CATEGORIES = ["tshirt", "gomlek", ..., "takim elbise", "ic camasir", "corap", "sal"]
PROMPTS = [f"a photo of a {cat}" for cat in CATEGORIES]
```

CLIP İngilizce odaklı eğitildiği için `"a photo of a takim elbise"`,
`"a photo of a corap"` gibi promptlar anlamsız token dizileriydi. Düşük
doğruluğun ana nedeni modelin kendisi değil, **prompt/etiket seçimiydi**.

## 2. Çözüm — İngilizce etiket + prompt ensembling

`backend/clip_category.py` yeniden yazıldı:

- Her kategori anahtarı **doğal İngilizce karşılıklara** eşlenir
  (`tshirt → t-shirt`, `takim elbise → suit`, `ic camasir → underwear`,
  `sal → scarf`, …).
- Kategori başına 2 karşılık × 5 prompt şablonu ortalanır ve normalize edilir
  (**prompt ensembling**).
- Metin özellikleri **bir kez** hesaplanıp önbelleğe alınır; her istekte
  yeniden hesaplanmaz.
- Dış arayüz değişmedi: `CATEGORIES`, `predict_top_categories`, `predict_category`.
  Bu yüzden `routers/clothing_router.py` ve Flutter tarafı etkilenmedi.

## 3. Ölçüm — `backend/eval_clip.py`

Etiketli, gerçek kıyafet fotoğraflarından oluşan bir test seti kullanıldı:
`datasets/clothing-dataset-small` (CC0 lisanslı, 10 sınıf).
Test seti: **372 görsel**.

```bash
python eval_clip.py datasets/clothing-dataset-small/test --legacy
```

### Sonuçlar (372 görsel, top-1)

| Yöntem | Top-1 | Top-3 |
|---|---|---|
| Eski (tek, karışık dilli prompt) | %26,3 (98/372) | — |
| **Yeni (İngilizce + ensemble)** | **%66,4 (247/372)** | **%94,6 (352/372)** |

Top-1 doğruluk **2,5 katından fazla** arttı; eğitim gerekmedi.

### Sınıf bazında top-1 (yeni yöntem)

| Sınıf | Top-1 |
|---|---|
| gomlek | %100 |
| pantolon | %100 |
| sapka | %91,7 |
| sort | %90,0 |
| tshirt | %88,5 |
| elbise | %86,7 |
| etek | %66,7 |
| kazak | %52,8 |
| ceket | %36,8 |
| ayakkabi | %30,1 |

### Kalan hatalar nerede?

Hataların çoğu, **birbirine çok yakın kategoriler** arasında:

| Doğru | Yanlış tahmin | Adet |
|---|---|---|
| ayakkabi | sandalet | 45 |
| ceket | mont | 22 |
| kazak | tshirt | 12 |
| kazak | ceket | 10 |
| kazak | gomlek | 7 |
| ayakkabi | bot | 6 |

Bu, zero-shot CLIP'in ince ayrım (ayakkabı/sandalet/bot, ceket/mont,
kazak/tişört) sınırıdır. **Top-3 %94,6** olduğu için doğru cevap neredeyse her
zaman ilk üç aday arasındadır; uygulamada kullanıcıya ilk 3 adayın gösterilmesi
(`category_candidates`) bu sınırı pratikte telafi eder.

### 20 kategori vs 10 kategori

Aynı görsellerde CLIP'i yalnızca test setindeki 10 sınıfla sınırlayınca top-1
**%66,4 → %87,6** çıkıyor. Yani hataların çoğu, test setinde hiç bulunmayan
komşu kategorilere (bot, sandalet, mont, hoodie) kaymaktan geliyor. Uygulamada
(20 kategori) en büyük risk bu komşu kategorilerdir; top-3 aday gösterimi bu
yüzden önemlidir.

## 4. (Opsiyonel) Lineer probe

`backend/train_linear_probe.py`: CLIP dondurulur, özellikleri üzerine yalnızca
küçük bir lineer katman (512 → sınıf sayısı) eğitilir. CPU'da hızlıdır.

```bash
python train_linear_probe.py --data datasets/clothing-dataset-small \
    --out models/clip_linear_probe.pt --epochs 3000 --lr 2e-3
```

### Sonuçlar (10 sınıf, aynı test seti)

| Yöntem | Top-1 |
|---|---|
| Zero-shot CLIP (10 sınıfla sınırlı) | %87,6 |
| **Lineer probe** | **%92,7** |

Probe yaklaşık 900 adımda yakınsıyor ve zero-shot'a göre **~5 puan** kazanç
sağlıyor. Eğitim yalnızca saniyeler sürüyor (görsel özellikleri bir kez
çıkarılıp önbelleğe alınıyor).

> **Not:** Bu test setinde etiketler veri setinin kendi düzenini kullanır
> (ör. tüm ayakkabılar `shoes → ayakkabi`). Probe bu düzeni öğrendiği için
> doğruluğu, ince ayrım yapan zero-shot'a göre iyimser görünebilir. Gerçek
> kazanç için probe'un **kendi çektiğiniz, uygulama kategorileriyle
> etiketlenmiş fotoğraflarla** eğitilmesi gerekir.

## 5. Yan kazanç

`backend/suggestion.py` kategori tablosuna CLIP'in tahmin ettiği
`hoodie` (üst) ve `takim elbise` (elbise) eklendi; testi
`tests/test_suggestion.py` içine yazıldı.

## 6. Dosyalar

| Dosya | Açıklama |
|---|---|
| `backend/clip_category.py` | İngilizce etiket + prompt ensembling + önbellek |
| `backend/eval_clip.py` | Etiketli set üzerinde doğruluk ölçümü (`--legacy` ile önce/sonra) |
| `backend/train_linear_probe.py` | CLIP özellikleri üzerine lineer sınıflandırıcı |
| `backend/suggestion.py` | Yeni kategoriler (`hoodie`, `takim elbise`) |
| `.gitignore` | `datasets/`, `models/`, `*.pt` eklendi |

## 7. Veri setini yeniden indirme

```bash
git clone --depth 1 https://github.com/alexeygrigorev/clothing-dataset-small \
    datasets/clothing-dataset-small
```

## 8. Bilinen sınırlar

- Test seti **ürün fotoğrafı**; uygulama gerçek fotoğrafları `rembg` ile arka
  planı silip beyaz zemine oturtuyor. Dağılım farkı doğruluğu bir miktar düşürebilir.
- Test seti 10 sınıf; uygulamada 20 kategori var. Ölçüm, kapsanan kategoriler
  için geçerlidir.
- GPU yok (`torch 2.14.1+cpu`); eğitim CPU'da.

## 9. Öneri motoru: geçmişten öğrenme (3. faz)

`suggestion.py` artık yalnızca renk uyumuna bakmıyor; giyim geçmişinden
üç tür sinyal öğreniyor ve önerilerin "neden" seçildiğini açıklıyor.

Sinyaller (`_wear_signals`, `routers/outfit_router.py`):

| Sinyal | Kaynak |
|---|---|
| `ItemHistory.rating_avg` | Parçanın giyimlerindeki ortalama puan (1-5 → 0-1) |
| `PairHistory.rating_avg` | İki parçanın birlikte giyilip puanlandığı ikililer |
| `occasion_*` alanları | Seçilen amaç grubundaki giyimler + o amaçla kaydedilmiş kombinlerdeki parçalar |
| `last_worn` | Son giyim tarihi → 3/7/14 gün eşiğiyle "dolaşım" skoru |

Nihai skor (`_is_candidate` filtrelerinden sonra):

```
tercih   = 0.50·parça_puanı + 0.20·ikili_puanı + 0.15·dolaşım + 0.15·amaç_yakınlığı
skor     = renk_uyumu · (0.80 + 0.20·tercih)          # aralık 0.8·renk .. renk
```

- Renk uyumu hâl â belirleyici (±%20 çarpan); geçmiş verisi renk sıralamasını
  devirme gücünde ama sınırlı.
- Geçmiş hiç yokken (`history`/`pair_history` boş ve amaç seçili değilken)
  eski davranış korunur: `skor == renk_uyumu`.
- Son 3 günde giyilen parça 0 dolaşım alır (tekrarı azaltır); hiç giyilmemiş
  veya 14 günden eski parça 1.0 alır.
- Amaç (ör. "İş") seçiliyken parça tercihinde o amaçtaki puanlar %40 ağırlıkla
  karışır; adaylar önce o amaçla ilişkili parçalara daraltılır, ilişkili
  parça üst/alt veya elbise kurmaya yetmiyorsa tüm dolap kullanılır.

Açıklamalar: `reasons` alanı kullanıcıya Türkçe nedenler döner ("İş için
yüksek puanladığın parçalar", "Birlikte iyi puanladığın bir ikili", "Uzun
süredir giyilmeyen parçalar", "Renkler birbiriyle çok uyumlu"). Mobil
öneri kartında etiket olarak gösterilir. Testler:
`backend/tests/test_suggestion_history.py` (7 test).

## 10. Hava durumu önerisi (4. faz)

`weather.py` — Open-Meteo istemcisi (API anahtarı yok):

- `fetch_weather(lat, lon)` → `WeatherSummary` (sıcaklık, yağış, rüzgar,
  WMO kodu, Türkçe açıklama). Ağ hatasında `WeatherError`; router zarif
  biçimde havasuz öneriye döner.
- `geocode(name)` → Şehir arama (yalnızca Türkiye sonuçları).
- Sıcaklık → mevsim önerisi (`season_hint`): ≥26 yaz, ≥18 ilkbahar,
  ≥7 sonbahar, altında kış. `needs_outerwear`: <14°C veya ıslak+<18°C.

`/outfits/suggest` artık `lat/lon/city` kabul eder:

```
hava varsa → mevsim filtresi (kullanıcı mevsim vermemişse) +
             soğuk/ıslak havada mont/ceket eklenir +
             nedenlere "Bugün hava: ...", "Soğuk görünüyor..." eklenir
mevsim filtresi dolabı sıfırlarsa → havasuz filtreyle yeniden dener
```

Yeni uç noktalar: `GET /weather/current?lat=&lon=&city=`,
`GET /weather/search?name=`. (`routers/weather_router.py`)

Mobil: Öneriler sekmesinde hava şeridi ("Şehri seç — hava uyarınca öner");
CitySearchDialog geocoding ile Türkiye şehirlerini listeler, seçim sonrası
öneriler havayla yenilenir (`WeatherProvider`). Testler:
`backend/tests/test_weather.py` + `test_suggestion_history.py`'ye hava testi.


## 11. Renk paleti ve desen farkındalığı (Faz 1)

Amaç: kıyafeti tek bir renge indirgemeden "baskın renk + 2 yan renk" ve
desen bilgisiyle temsil etmek; kombin motorunda desen çakışmasını ve çok
renkli parçaların uyumunu hesaba katmak.

### 11.1 Palet çıkarımı (`image_processing.py`)

`process_clothing_image` artık `palette` da döner:

```
rembg (arka plan) -> k-means (RGB, k=8) -> CIEDE2000 ile birleştirme (dE<18)
-> en yakın merkeze göre alan oranı -> oranı %8 altındakiler atılır
-> en fazla 3 renk (baskın + 2 yan) -> HSL + Türkçe renk adı
```

- `clothes.palette` JSON: `[{name, hue, saturation, lightness, ratio}, ...]`
- İlk eleman baskın renktir; `hue/saturation/lightness/color_name` alanları
  da bu renkle eşitlenir (tek renk davranışıyla tutarlı).
- Aynı adlı tonlar ayrıştırılır: `gri` -> `açık gri` / `koyu gri`.
- Palet yoksa eski davranış korunur (tek renk).

### 11.2 Desen sınıflandırıcı (`pattern.py`)

- CLIP ViT-B/32 zero-shot; 9 desen sınıfı: `duz, cizgili, ekose, puantiyeli,
  cicekli, geometrik, hayvan, baskili, diger`.
- Ölçek (`ince/orta/iri`) yalnızca periyodik desenlerde sorulur.
- Görsel gömme vektörü kategori ile paylaşılır (tek `encode_image`).
- Güven < 0,30 ise desen `bilinmiyor` olur (yanlış ceza yazmamak için).
- `train_pattern_probe.py` ile 150-300 etiketli görselden lineer probe
  eğitilebilir; `weights/pattern_probe.pt` varsa zero-shot yerine kullanılır.
- `pattern_rules.loudness()` desen türü + ölçek + renk sayısından 0-1
  görsel ağırlık üretir.

### 11.3 Karar motoru (`color_engine.py`)

`ItemProfile` = renk paleti + desen + loudness + rol (body/accessory).

- **Ortak renk birincil**: iki parçada hue farkı <= 20° olan bir çift varsa
  skor en az 0,92 (`ortak_renk`).
- **Triad destekçi**: palet üçlüsü hue çemberinde 120°±20° oturuyorsa
  (`palette_harmony == "triad"`) ortak renkli çiftlere +0,03 bonus.
  Triad zorunlu değildir; tek başına 3 renk uyumu aranmaz.
- **Çok renkli çakışma**: iki parça da >=2 kromatik renk taşıyor ve ortak
  renk yoksa skor x0,70 (`cok_renkli`).
- **Nötr çapa**: bir parça tamamen nötrse (siyah/beyaz/gri) 1,0.
- **Desen kuralı**: gövde parçalarında (üst/alt/elbise/dış) en fazla 1
  desenli parça. İki desenli gövde parçası -> 0,35; farklı tür + farklı
  ölçek + ortak renk varsa "bilinçli karışım" -> 0,60.
- **Aksesuar muaf**: şapka/atkı/çanta/ayakkabı deseni gövde sınırına sayılmaz;
  loudness toplamına 0,3 ağırlıkla girer.
- Toplam skor: `renk * (0,75 + 0,25 * desen)`. Desen bilgisi yoksa toplam
  skor renk skoruna eşittir (eski davranış birebir korunur).

### 11.4 API ve veritabanı

- `clothes` yeni alanlar: `palette (JSON), pattern, pattern_scale,
  pattern_source, pattern_confidence` (migration `b3c4d5e6f7a8`).
- `POST /clothes/analyze` yanıtı: `palette`, `pattern`, `pattern_scale`,
  `pattern_confidence`, `pattern_source`, `pattern_candidates`.
- Analiz sonucu geçici görselin yanına `.json` olarak yazılır; eski Flutter
  sürümü palet/desen göndermese bile kayıt sırasında tamamlanır.
- `GET /outfits/suggest` yanıtına `pattern_score` eklendi; nedenler desen
  açıklamalarını içerir.
- `GET /outfits/{id}/score` artık `score`, `color_score`, `pattern_score`
  döner.

### 11.5 Testler

- `tests/test_palette.py`: sentetik şeritler, şeffaf arka plan, beyaz kıyafet,
  eşik altı vurgu rengi.
- `tests/test_pattern_rules.py`: palet harmonisi, ortak renk, çok renkli
  ceza, nötr çapa, tek/çift desenli gövde, güç çakışması, aksesuar muafiyeti.
- `tests/test_suggestion_pattern.py`: desenli etek cezası, açıklama metni,
  baskılı ayakkabının sınırı tetiklememesi, desen verisi yokken eski skor.

## 12. Desen sınıflandırıcı doğruluk ölçümü ve iyileştirme

### 12.1 Ölçüm düzeneği

- 50 gerçek fotoğraf (10 kategori x 5, `clothing-dataset-small`).
- Her görsel tek tek görsel olarak incelenip desen türü etiketlendi
  (tek etiketleyici, 9 sınıf: düz, çizgili, ekose, puantiyeli, çiçekli,
  geometrik, hayvan, baskılı, dokulu).
- Etiketler `D:\tmp\pattern_eval\labels.json` altında; ölçüm betiği aynı
  ön işlemeyi (rembg + beyaz zemin) uygular, yani üretim yolu ölçülür.
- Ölçüm bir geliştirme kümesidir: prompt ve karar ayarları bu 50 görsel
  üzerinde yapıldı. Bağımsız başarım için ayrı etiketli küme gerekir.

### 12.2 Başlangıç durumu (v1)

| Metrik | Sonuç |
|---|---|
| Tür bazında birebir doğruluk | 34/50 = %68,0 |
| Düz/desenli ikili doğruluk | 39/50 = %78,0 |
| İkili kesinlik / duyarlılık | %67,7 / %95,5 |
| Gövde parçalarında birebir | 30/40 = %75,0 |

Hata dağılımı: gerçek düz kumaşların çoğu `dokulu/desenli` sınıfına kaçıyor
(kapitone mont, dantel, triko); ayrıca bazı düz parçalar `çiçekli` veya `ekose`
okunuyor. Sınıflandırıcı desenli parçayı neredeyse hiç kaçırmıyor, ancak düz
parçayı fazla desenli sayıyor.

### 12.3 Yapılan iyileştirmeler

1. **Prompt genişletme ve netleştirme**: düz sınıfı için "baskısız, tek renk,
   üniform kumaş" vurgulandı; her desen sınıfına ayırt edici örnekler
   (breton çizgi, flanel ekose, liberty çiçek, aztek geometrik vb.) eklendi.
2. **`diger` sınıfı zero-shot'tan çıkarıldı**: "dokulu/desenli" tanımı çok
   geniş olduğu için düz kumaşları yutuyordu. Anahtar veritabanında ve manuel
   seçimde kalır; otomatik tahminde kullanılmaz.
3. **Çoklu görünüm**: tam görünüm ve merkezden %35 kırpılmış yakın plan ayrı
   ayrı CLIP ile kodlanıp vektörlerin ortalaması alınır. Yakın plan küçük
   desenleri (çiçek, puantiye, ince çizgi) daha iyi ayırır. Kategori
   sınıflandırıcısı tam görünüm vektörünü paylaşmaya devam eder; ek maliyet
   görsel başına bir CLIP kodlamasıdır.

### 12.4 Sonuç (v2)

| Metrik | v1 | v2 |
|---|---|---|
| Tür bazında birebir doğruluk | %68,0 | **%84,0** (42/50) |
| Düz/desenli ikili doğruluk | %78,0 | **%90,0** (45/50) |
| İkili kesinlik / duyarlılık | %67,7 / %95,5 | %81,5 / %100 |
| Gövde parçalarında birebir | %75,0 | **%90,0** (36/40) |

Kalan hatalar: dantel elbisenin çiçekli okunması, küçük çiçekli kumaşın
hayvan desenine benzemesi, grafik baskılı şapkanın puantiyeli sanılması.
Bunların bir kısmı etiket sınırı da olabilir (dantel/çiçek, küçük çiçek/
leopar). Ayakkabı hataları aksesuar muafiyeti nedeniyle skoru doğrudan
etkilemez.

### 12.5 Geriye dönük uyumluluk

- `predict_pattern_from_features(features)` eski imzayla çalışmaya devam eder;
  `image_bytes` verilmezse yalnızca tam görünüm kullanılır.
- Mevcut kayıtlardaki `diger` etiketi geçerlidir; manuel düzenlemede seçilebilir.
- Kategori (CLIP) yolu değişmedi; 134 test geçer.

## 13. İki seviyeli taksonomi: ana kategori + alt tür

### Neden

Düz 20 kategoride CLIP "uzun kollu tişört"ü kazaktan, "mont"u ceketten
ayırmaya çalışırken hata yapıyordu. Öneri motoru ve etkinlik kuralları için
asıl önemli olan ise parçanın **rolü** (üst / alt / dış / tek parça /
ayakkabı ...). Bu yüzden kategori iki seviyeye ayrıldı:

- `backend/taxonomy.py` tek kaynaktır: 8 ana kategori (`ust`, `dis`, `alt`,
  `tek`, `ayakkabi`, `aksesuar`, `ic`, `diger`) ve 41 alt tür
  (Türkçe etiket + CLIP için İngilizce karşılıklar).
- `clothes.category` alt tür anahtarı olarak kalır (eski kayıtlar geçerli);
  yeni `main_category` alanı eklenir.
- `clip_category.predict_hierarchical`: ana kategori olasılığı = o ana
  kategorideki alt türlerin softmax olasılıklarının **toplamı**; alt tür,
  seçilen ana kategorinin içindeki en olası alt türdür. Prompt şablonları ve
  ensemble değişmedi.

### Ölçüm

```bash
python eval_clip.py ../datasets/clothing-dataset-small --split test --legacy
```

Ayrım klasör adından alınır; veri setinin CSV'sindeki split sütunu okunmaz.
Veri seti sınıfları alt türlerden kaba olduğundan iki ölçü raporlanır:
**ana kategori** doğruluğu ve **sınıf uyumu** (tahmin edilen alt tür o sınıfın
kabul kümesinde mi; `taxonomy.DATASET_MAP`).

#### Genel (test, 372 görsel)

| Ölçü | Sonuç |
|---|---|
| Ana kategori top-1 | **%95,2 (354/372)** |
| Ana kategori top-2 | %99,2 (369/372) |
| Sınıf uyumu (alt tür top-1) | %86,3 (321/372) |
| Sınıf uyumu (seçilen ana içinde ilk 3) | %94,1 (350/372) |

#### Eski yöntemle karşılaştırma (aynı görseller, ana kategoriye indirgenmiş top-1)

| Yöntem | Ana kategori top-1 |
|---|---|
| Eski (20 kategori, tek ve karışık dilli prompt) | %61,3 (228/372) |
| Yeni ensemble, düz argmax alt tür → ana | %94,1 (350/372) |
| **Yeni ensemble, hiyerarşik (olasılık toplamı)** | **%95,2 (354/372)** |

Olasılıkları ana kategoride toplamak düz argmax'a göre +1,1 puan getirdi
(ör. "sweatshirt %20 + kazak %18" toplamı tek başına "ceket %25"i geçer).

#### Sınıf bazında

| Sınıf | Ana | n | Ana top-1 | Ana top-2 | Sınıf uyumu | Eski ana top-1 |
|---|---|---|---|---|---|---|
| dress | tek | 15 | %66,7 | %80,0 | %66,7 | %0,0 |
| hat | aksesuar | 12 | %91,7 | %100 | %91,7 | %8,3 |
| longsleeve | ust | 72 | %88,9 | %100 | %73,6 | %100 |
| outwear | dis | 38 | %92,1 | %100 | %92,1 | %18,4 |
| pants | alt | 42 | %100 | %100 | %100 | %61,9 |
| shirt | ust | 26 | %100 | %100 | %100 | %100 |
| shoes | ayakkabi | 73 | %100 | %100 | %100 | %26,0 |
| shorts | alt | 30 | %100 | %100 | %83,3 | %63,3 |
| skirt | alt | 12 | %91,7 | %100 | %66,7 | %50,0 |
| t-shirt | ust | 52 | %100 | %100 | %73,1 | %100 |

#### Ana kategori karışıklık matrisi (satır: doğru, sütun: tahmin)

| | ust | dis | alt | tek | ayakkabi | aksesuar |
|---|---|---|---|---|---|---|
| ust | 142 | 8 | 0 | 0 | 0 | 0 |
| dis | 3 | 35 | 0 | 0 | 0 | 0 |
| alt | 1 | 0 | 83 | 0 | 0 | 0 |
| tek | 5 | 0 | 0 | 10 | 0 | 0 |
| ayakkabi | 0 | 0 | 0 | 0 | 73 | 0 |
| aksesuar | 0 | 1 | 0 | 0 | 0 | 11 |

#### Alt tür dağılımı (kontrol amaçlı)

| Sınıf | Tahmin edilen alt türler |
|---|---|
| dress | elbise 10, atlet 4, bluz 1 |
| hat | sapka 8, bere 3, kaban 1 |
| longsleeve | uzunkollu 22, kazak 19, sweatshirt 9, bluz 5, ceket 4, esofmanust 3, gomlek 3, hirka 3, tshirt 2, trenckot 1, polo 1 |
| outwear | mont 17, ceket 12, yelek 5, esofmanust 2, hoodie 1, trenckot 1 |
| pants | pantolon 19, esofman 13, tayt 5, jean 5 |
| shirt | gomlek 24, bluz 2 |
| shoes | loafer 22, sandalet 17, terlik 14, sneaker 10, ayakkabi 8, bot 2 |
| shorts | sort 25, esofman 2, pantolon 2, jean 1 |
| skirt | etek 8, sort 1, atlet 1, jean 1, pantolon 1 |
| t-shirt | tshirt 30, uzunkollu 11, polo 5, atlet 3, bluz 2, kazak 1 |

### Yorum ve sınırlar

- Ana kategori neredeyse çözülmüş durumda; kalan hataların çoğu
  `longsleeve → dis` (8) ve `dress → ust` (5; askılı elbiseler "atlet"e kayıyor).
- Eski yöntemin `longsleeve`/`t-shirt`/`shirt` sınıflarında %100 alması
  yanıltıcıdır: eski listede üst giyim ağırlıklıydı ve çoğu görseli "üst"e
  atıyordu (ayakkabılarda %26, dış giyimde %18).
- **Ayakkabı alt türü bu veri setiyle ölçülemiyor**: "shoes" sınıfı tüm
  ayakkabıları kabul eder. Dağılım (loafer 22, sandalet 17, terlik 14) ürün
  fotoğraflarındaki ayakkabılar için şüpheli derecede dağınık; spor kuralı
  sneaker'a dayandığı için kullanıcı düzeltmesi (category_source=manual)
  önemli. Ayakkabı alt türleri için etiketli küçük bir set gerekir.
- `pants` içinde esofman 13 tahmini de dikkat çekici; eşofman altı/pantolon
  ayrımı da etiketli veriyle ayrıca ölçülmeli.

## 14. Ayakkabı alt türü: elle etiketli küçük set ve prompt düzeltmesi

### Veri

clothing-dataset-small **test/shoes** klasöründeki 73 fotoğraf elle alt türe
etiketlendi: `eval_data/shoe_subtypes_test.csv` (veri seti CC0). 53'ü "emin",
20'si "belirsiz" (çocuk ev ayakkabıları, cırt cırtlı terlik/ayakkabı arası
modeller). Dağılım: terlik 28, loafer/babet 17, sneaker 17, bot 6, sandalet 4,
klasik ayakkabı 1. Fotoğraflar ürün fotoğrafı değil, ev zemininde çekilmiş;
terlik ve çocuk ayakkabısı ağırlıklı. Topuklu ve çizme örneği yok.

Ölçüm uygulamadaki yolu izler: alt tür = ayakkabı alt türleri içindeki en
olası olan. `python eval_shoe_subtypes.py <test/shoes klasörü>`

### Sonuç

| | Tümü (73) | Emin (53) | Ana kategori (372 test) |
|---|---|---|---|
| Önceki İngilizce karşılıklar | 40 (%54.8) | 30 (%56.6) | %95.2 |
| Yeni karşılıklar | **50 (%68.5)** | **36 (%67.9)** | %95.2 |

Değişen karşılıklar (`taxonomy.py`):
- terlik: `slippers, flip-flops` → `slippers, house slippers, slide sandals, flip-flops`
- sandalet: `sandals` → `sandals, strappy sandals`
- sneaker: `sneakers, trainers` → `sneakers, trainers, velcro sneakers`

En büyük hata `terlik → sandalet` idi (10/28): CLIP açık burunlu ev
terliklerini ve "slide" modellerini sandalet sayıyordu. Terlik doğru oranı
9/28'den 21/28'e, sneaker 10/17'den 12/17'ye çıktı; sandalet 4/4'ten 2/4'e
düştü (yalnızca 4 örnek). Bot hâlâ zayıf (2/6; bot → klasik ayakkabı / terlik).

### Sınırlar

- Karşılıklar aynı 73 fotoğraf üzerinde seçildi; ayrı bir doğrulama seti yok,
  gerçek iyileşme tablodakinden küçük olabilir. Seçimde anlamca doğru
  (Türkçede "slide" = terlik) ve az sayıda ifade tercih edildi.
- Ek prompt şablonları ("a photo of a pair of {}" vb.) ana kategoriyi
  %95.2 → %96.2 yaptı ama ayakkabı alt türüne katkısı yoktu; tüm kategorileri
  etkilediği için bu adımda eklenmedi.
- Topuklu, çizme ve klasik ayakkabı için örnek yok; kendi fotoğraflarınızla
  genişletilmeli.

## 15. Ana kategori birleştirme yöntemi ve çorap istemleri

### Soru

Ana kategori puanı alt tür olasılıklarının **toplamı** ile hesaplanıyor. Çok
alt türü olan ana kategoriler (ayakkabı: 9 alt tür) bu yüzden avantajlı olabilir;
ek sette çorap fotoğraflarının bir kısmı ayakkabı olarak tahmin ediliyordu.
Alternatif birleştirme yöntemleri ve çorap için daha zengin İngilizce
karşılıklar denendi.

### Deney

`datasets/extra-eval/exp_aggregation.py`: görsel özellikleri bir kez
hesaplanır, her istem varyantı × birleştirme yöntemi için iki sette ana ve alt
tür doğruluğu ölçülür. Eski set: clothing-dataset-small/test (372, alt tür =
DATASET_MAP kabul kümesi). Ek set: extra-eval/test (84; kazak, bot, sandalet,
takım elbise, çorap, kemer, çanta, şal).

- `base`: mevcut karşılıklar; `corap+`: çorap = `socks, a pair of socks, socks worn on feet, knitted socks`
- Yöntemler: toplam, max, ort (ortalama), top/n^0.25, top/n^0.5, top2 (en olası 2 alt türün toplamı)

| istem | yöntem | eski ana | eski alt | ek ana | ek alt | çorap ana/alt | şal ana | shoes ana |
|---|---|---|---|---|---|---|---|---|
| base | toplam | 95.2% | 86.3% | 88.1% | 79.8% | 15/21 15/21 | 5/7 | 73/73 |
| base | max | 94.1% | 86.0% | 86.9% | 78.6% | 16/21 16/21 | 5/7 | 73/73 |
| base | ort | 93.5% | 86.0% | 89.3% | 79.8% | 17/21 17/21 | 5/7 | 73/73 |
| base | top/n^0.25 | 94.4% | 86.3% | 89.3% | 81.0% | 16/21 16/21 | 5/7 | 73/73 |
| base | top/n^0.5 | 94.4% | 86.3% | 88.1% | 79.8% | 16/21 16/21 | 4/7 | 73/73 |
| base | top2 | 94.4% | 86.0% | 86.9% | 78.6% | 16/21 16/21 | 4/7 | 73/73 |
| corap+ | toplam | 95.2% | 86.3% | 89.3% | 81.0% | 16/21 16/21 | 5/7 | 73/73 |
| corap+ | max | 94.1% | 86.0% | 86.9% | 78.6% | 17/21 17/21 | 5/7 | 73/73 |
| corap+ | ort | 93.3% | 85.8% | 89.3% | 79.8% | 19/21 19/21 | 4/7 | 72/73 |
| corap+ | top/n^0.25 | 94.4% | 86.3% | 89.3% | 81.0% | 16/21 16/21 | 5/7 | 73/73 |
| corap+ | top/n^0.5 | 94.4% | 86.3% | 88.1% | 79.8% | 17/21 17/21 | 4/7 | 73/73 |
| corap+ | top2 | 94.4% | 86.0% | 85.7% | 77.4% | 16/21 16/21 | 4/7 | 73/73 |

### Seçim kuralı ve sonuç

Kural (deneyden önce belirlendi): taban = base/toplam; eski setin ana ve alt
doğruluğu en fazla 0.5 puan düşebilir, eski setteki shoes ana doğruluğu
düşmemeli; bu koşulu sağlayanlar içinde ek ana + ek alt en yüksek olan, eşitlikte
daha basit olan seçilir.

Toplam dışındaki tüm yöntemler eski sette ana kategoriyi en az 0.8 puan
düşürdüğü için elendi (ort çorapta 19/21'e çıksa da eski ana %93.3, shoes
72/73). Seçilen: **corap+ / toplam** — birleştirme yöntemi değişmedi, yalnızca
çorap karşılıkları genişletildi.

| | eski ana | eski alt | ek ana | ek alt | çorap ana |
|---|---|---|---|---|---|
| Önce (base/toplam) | %95.2 (354/372) | %86.3 (321/372) | %88.1 (74/84) | %79.8 (67/84) | 15/21 |
| Sonra (corap+/toplam) | %95.2 (354/372) | %86.3 (321/372) | **%89.3 (75/84)** | **%81.0 (68/84)** | 16/21 |

Ayrıca `hierarchical_prediction` ana kategori puanlarını toplamı 1 olacak
şekilde normalize ediyor; tam softmax ile sonuç değişmez, kırpılmış olasılık
listelerinde de `main_candidates` 0..1 aralığında kalır.

### Sınırlar

- Ek set küçük (84 görsel; takım elbise 3, kemer 4 örnek): fark tek bir
  görsel (çorap 15 → 16/21). Sonuçlar yön göstericidir, kesin değildir.
- Aynı 84 görsel üzerinde daha fazla ayar yapılmadı (aşırı uyum riski).
- Çorapta kalan hatalar: 4 görsel ayakkabı (terlik/sandalet/çizme), 1 üst giyim.

## 16. Baskın alt tür kuralı ve kazak / çorap / şal istemleri

### Soru

İnternetten toplanan yeni sette (`datasets/internet/images`, 1767 görsel;
araştırma veri setleri Fashion Product Images, Polyvore, UT Zappos50K ve 8
kendi takım elbise fotoğrafı, bkz. `tools/dataset/fetch_internet.py`) en zayıf
noktalar takım elbise (ana %38), kazak (alt tür %47), çorap (ana %76) ve şaldı
(ana %75). Takım elbisede hata çoğunlukla toplama kuralından geliyordu:
"takım elbise" tek başına en olası alt tür olduğu halde dış giyim, blazer +
kaban + trençkot toplamıyla öne geçiyordu (ör. 0.45'e karşı 0.27 + 0.19 = 0.46).
Kendi 8 fotoğrafın 7'sinde düz argmax takım elbiseydi, ama hiyerarşik tahmin
yalnızca 3'ünde doğruydu.

### Deney

`datasets/extra-eval/exp_dominant.py`: görsel özellikleri bir kez hesaplanır,
istem varyantı × kural için üç sette ana ve alt tür doğruluğu ölçülür.

- İstemler: `kazak+` (wool knit sweater, chunky knit pullover sweater),
  `hirka+` (open-front button-up knit cardigan), `corap+` (a pair of socks
  lying flat, folded socks), `sal+` (folded scarf, knitted winter scarf,
  silk scarf); `secili` = kazak+ corap+ sal+.
- Kurallar: `toplam` (mevcut); `bask>=t,fark>=g` (en olası alt tür ≥ t ve
  ikinciyi en az g geçiyorsa onun ana kategorisi; t 0.25–0.50, g 0–0.15);
  `oran>=k` (en olası alt tür, toplamla kazanan ana kategorinin ham
  toplamının k katına ulaşıyorsa onun ana kategorisi; k 0.6–0.95).

Seçim kuralı (§15 ile aynı): eski setin ana ve alt doğruluğu en fazla 0.5
puan düşebilir, eski setteki shoes düşmemeli; bunu sağlayanlar içinde yeni
setlerde en iyisi.

| varyant | eski ana | eski alt | ek ana | ek alt | inet ana | inet alt | takım elbise |
|---|---|---|---|---|---|---|---|
| base / toplam (önce) | 95.2 | 86.3 | 89.3 | 81.0 | 87.8 | 75.2 | 9/24 |
| base / bask>=0.30, fark>=0 | 94.6 | 86.3 | 88.1 | 79.8 | 88.5 | 76.0 | 15/24 |
| base / bask>=0.35, fark>=0.10 | 95.2 | 86.3 | 89.3 | 81.0 | 88.2 | 75.6 | 10/24 |
| base / oran>=0.70 | 94.6 | 86.0 | 89.3 | 81.0 | 88.6 | 76.0 | 14/24 |
| kazak+ / toplam | 95.4 | 86.6 | 89.3 | 81.0 | 88.0 | 76.2 | 9/24 |
| kazak+ hirka+ / toplam | 93.0 | 85.2 | 89.3 | 81.0 | 86.5 | 75.1 | 8/24 |
| sal+ / toplam | 95.2 | 86.3 | 89.3 | 81.0 | 88.6 | 76.0 | 9/24 |
| secili / toplam | 95.4 | 86.6 | 88.1 | 79.8 | 89.0 | 77.2 | 9/24 |
| secili / oran>=0.60 | 94.6 | 86.3 | 89.3 | 81.0 | 90.1 | 78.3 | 14/24 |
| **secili / oran>=0.70** | **94.9** | **86.3** | **89.3** | **81.0** | **90.0** | **78.2** | **14/24** |
| secili / oran>=0.90 | 95.4 | 86.6 | 89.3 | 81.0 | 89.5 | 77.7 | 10/24 |

`hirka+` eski setin longsleeve sınıfını hırkaya kaydırdı (ana −2.2 puan),
elendi. `bask` kuralı takım elbiseyi düzeltse de eski seti 0.6 puan düşürdü;
`oran` kuralı aynı kazancı daha az zararla verdi. Seçilen:
**secili / oran ≥ 0.70** (`taxonomy.DOMINANT_SUBTYPE_RATIO = 0.70`).

### Sonuç (resmi değerlendirme betikleriyle)

Ana top-1 / alt tür top-1 / alt tür top-3, önce → sonra. Eski set:
`eval_clip.py` (alt tür = DATASET_MAP kabul kümesi); ek ve internet seti:
`eval_extra.py`.

| set | etiket | n | önce | sonra |
|---|---|---|---|---|
| eski | TOPLAM | 372 | 95.2 / 86.3 / 94.1 | 94.9 / 86.3 / – ¹ |
| eski | outwear | 38 | 92 / 92 | 89 / 89 |
| eski | skirt | 12 | 92 / 67 | 83 / 67 |
| eski | longsleeve | 72 | 89 / 74 | 90 / 75 |
| ek | TOPLAM | 84 | 89.3 / 81.0 / 92.9 | 89.3 / 81.0 / 92.9 |
| ek | çorap | 21 | 76 / 76 / 90 | 81 / 81 / 90 |
| ek | kazak | 8 | 100 / 88 / 75 | 100 / 88 / 88 |
| ek | şal | 7 | 71 / 71 / 100 | 57 / 57 / 86 |
| internet | kazak | 248 | 82 / 47 / 69 | 85 / 55 / 73 |
| internet | bot | 250 | 99 / 88 / 98 | 100 / 88 / 98 |
| internet | sandalet | 250 | 100 / 65 / 97 | 100 / 65 / 97 |
| internet | takım elbise | 24 | 38 / 33 / 88 | **58 / 54 / 88** |
| internet | çorap | 248 | 76 / 76 / 89 | 81 / 81 / 91 |
| internet | kemer | 248 | 89 / 83 / 94 | 89 / 83 / 94 |
| internet | çanta | 249 | 98 / 97 / 100 | 98 / 98 / 100 |
| internet | şal | 250 | 75 / 74 / 86 | 81 / 80 / 86 |
| internet | TOPLAM | 1767 | 87.8 / 75.2 / 90.5 | **90.0 / 78.2 / 91.2** |

¹ Eski set "sonra" ölçümü `eval_clip.py` ile tamamlanamadı (diskte yer kalmadığı için
bellek hatası); değerler aynı görsel özellikleri ve aynı tahmin mantığıyla
`exp_dominant.py`'den alındı. Bu betiğin "önce" sonuçları `eval_clip.py` ile
birebir aynıydı (354/372, 321/372); "sonra" 353/372, 321/372. Eski setteki
fark net 1 görsel (outwear −1, skirt −1, longsleeve +1); shoes 73/73 değişmedi.

### Sınırlar

- Oran eşiği, takım elbiseyi içeren internet setine bakılarak seçildi; takım
  elbise yalnızca 24 görsel (her görsel ≈ 4 puan). Eşik 0.60–0.70 arasında
  sonuç aynı, 0.80'de kazanç yarıya iniyor.
- Ek sette şal 5/7 → 4/7 (tek görsel); internetteki 250 şal görselinde ise
  %75 → %81.
- Kazak alt türünde hâlâ "uzun kollu" ve "hırka" karışıyor (%55); hırka
  istemini güçlendirmek eski seti bozdu.
- İnternet görsellerinin çoğu beyaz zeminli ürün fotoğrafı; gerçek dolap
  fotoğraflarında sonuç farklı olabilir.

## Şal / atkı ayrımı (2026-12-20)

"Şal/atkı" tek kategoriydi; tesettür ayarı için ikiye ayrıldı: **Şal**
(`sal`: hijab, headscarf, pashmina) ve **Atkı** (`atki`: kışlık yün atkı).
Ayrım sıfırdan eğitim gerektirmiyor: kombin fotoğrafı önce SegFormer ile
parçalara ayrılıyor, "scarf" bölgesinin kırpılmış görüntüsüne CLIP şal mı
atkı mı diye bakıyor. Yani önce şal/atkı, sonra kombin diye sıralı bir
eğitim gerekmez.

Ölçüm için etiketleme yerine düzeltme akışı:
`scripts/kombin_fotolarini_tara.py tara <klasör>` (`kombin/` ve `tek/` alt klasörleri) tüm fotoğrafları
parçalayıp tahmin eder ve `inceleme.html` üretir; kullanıcı yalnızca yanlış
tahminleri açılır listeden düzeltip `duzeltmeler.csv` indirir;
`... olc duzeltmeler.csv` doğruluğu ve şal/atkı karışıklığını raporlar.
Rapor ayrıca omuzdan sarkan şalın SegFormer'da "üst giyim" bölgesine
karışıp karışmadığını gösterir. Zero-shot yetmezse düzeltilmiş kırpıntılar
`train_linear_probe.py` ile küçük bir sınıflandırıcıya verilir.

### Gerçek fotoğraflarla ölçüm (2026-12-20)

291 kombin + 362 tek parça fotoğrafı tarandı (1.344 parça); kullanıcı
inceleme sayfasında düzeltti. 168 parça "yanlış bölge", 53 parça "birden
fazla parça" (tişört + ceket gibi) çıktı; bunlar hesaba katılmadı.

| | Zero-shot | Zero-shot + prob (5 katlı, fotoğraf bazlı CV) |
|---|---|---|
| Genel (bölgeye kısıtlı) | %74,4 | **%78,9** |
| Şal | 41/49 | 41/49 |
| Atkı | 22/31 | 20/31 |
| Sneaker | 40/96 | 78/96 |
| Pantolon | 68/103 | 95/103 |
| Blazer | 6/29 | 16/29 |

- Şalların 44/49'u SegFormer'da ayrı "scarf" bölgesi olarak kesildi; 5'i
  üst giyime karıştı. Şal/atkı ikili ayrımı %84; prompt eklemeleri
  (ekose, püsküllü) ölçülebilir fark yaratmadı (80 örnek).
- En sık zero-shot hataları: sneaker → terlik (36), pantolon → tayt/eşofman,
  blazer → kaban, trençkotun aşırı tahmini.
- Prob `scripts/train_category_probe.py` ile eğitilir, `weights/category_probe.pt`
  olarak kaydedilir; `clip_category` dosyayı bulursa zero-shot ile
  birleştirir (birleştirme yöntemi: aşağıdaki bölüm). Şal/atkı için prob henüz kazanç
  getirmiyor; daha çok şal ve atkı örneği gerekli.

## Katmanın bilmediği türler ve birleştirme yöntemi (2026-12-25)

Doğrusal katman 38 alt türü tanıyor. Eğitim fotoğraflarında hiç ya da yeterli
(en az üç) örneği olmayan beş tür (takım elbise, tulum, çorap, külotlu çorap,
iç çamaşırı) için iki
birleştirme karşılaştırıldı. Katman yeniden eğitilmedi, ağırlıkları aynı.

- **Sabit taban (önceki):** bilinmeyen türlere 1e-4 olasılık verilir, sonra
  zero-shot ile log-olasılık toplamı alınır. Bu türler fiilen seçilemez olur.
- **Zero-shot payını koruma (`probe_blend.py`):** katman yalnızca bildiği
  türlerin toplam payını kendi içinde yeniden dağıtır; bilinmeyen türlerin
  zero-shot olasılığı değişmez.

| Ana kategori doğruluğu | Yalnız zero-shot | Sabit taban | Payı koruma |
|---|---|---|---|
| Ana küme (372) | 353 (%94,9) | 351 (%94,4) | 350 (%94,1) |
| Ek küme (84) | 77 (%91,7) | 56 (%66,7) | 73 (%86,9) |
| İnternet kümesi (1.767) | 1.600 (%90,5) | 1.399 (%79,2) | 1.601 (%90,6) |
| Toplam (2.223) | %91,3 | %81,2 | %91,0 |
| Takım elbise, internet (24) | 14 | 0 | 9 |
| Çorap, internet (248) | 206 | 4 | 201 |

Alt tür (sınıf uyumu), ana küme: 321 / 318 / 318. Geliştirici kümesinde
(1.123 parça, 5 katlı çapraz doğrulama, 10 bölmenin ortalaması) alt tür
doğruluğu %68,5 / %75,8 / %76,3.

Ölçümden önce yazılan ölçütler: (1) takım elbise ve çorap artar: sağlandı;
(2) ek ve internet kümesi toplamı düşmez: sağlandı; (3) ana kümede en fazla
0,5 puan düşüş, ayakkabı düşmez: sağlandı; (4) en az 20 görselli hiçbir tür 2
puandan fazla düşmez: **sağlanmadı**. Geliştirici kümesinde elbise %96,9'dan
%83,8'e (42 parça), kaban %82,7'den %79,5'e (37), atkı %69,0'dan %65,8'e (31)
indi. Kaybedilen elbiselerin tümü tulum tahmini aldı; sabit tabanda tulum
seçilemediği için elbise rakipsiz kalıyordu. Toplam kazanç nedeniyle yine de
payı koruma seçildi.

### Sınırlar

- Takım elbise hâlâ zayıf ve katmansız zero-shot'ın (14/24) gerisinde: katman
  blazer ve kabana olasılık topluyor. Çözümü takım elbise eğitim örneği.
- Üç küme de daha önce istem ya da kural seçiminde kullanıldı; bağımsız
  ölçüm değildir (bkz. aşağıdaki bağımsız test).

### Bağımsız test kümesi (688 görsel, bir kez ölçüldü)

Kaynak: Open Images V7 test ve doğrulama bölümleri, 14 tür grubu, kutudan
kırpılmış görseller. Plan ve sürümler ölçümden önce sabitlendi. 1.352 adaydan
ön elemeyle 698 kaldı, etiket kontrolünde 10 görsel daha çıktı. Görseller ve
listeleri depoda değildir.

| | Yalnız zero-shot | Sabit taban | Payı koruma |
|---|---|---|---|
| Ana kategori | 590 (%85,8) | 522 (%75,9) | 580 (%84,3; %95 GA 81,4-86,8) |
| Alt tür (kabul kümesi) | 548 (%79,7) | 446 (%64,8) | 509 (%74,0; %95 GA 70,6-77,1) |

Çıkarılan 10 görselle birlikte (698) payı koruma %83,8 / %73,6. Payı koruma ile
zero-shot arasındaki fark ana kategoride anlamlı değil (McNemar p = 0,19), alt
türde anlamlı (p < 0,001): katman, eğitildiği fotoğraflara benzemeyen
görsellerde alt türü kötüleştiriyor (en çok şort, şapka, sandalet). Sonuç
görüldükten sonra ayar değiştirilmedi.

### Katman ağırlığı (λ = 0,9)

Yukarıdaki bağımsız test λ = 1 ile yapıldı. O sonuç görüldükten sonra, katmanın
etkisini azaltan λ değerleri denendi. Seçim kuralı ölçümden önce yazıldı:
Clothing Dataset doğrulama bölümü (341 görsel, daha önce hiç kullanılmadı) ile
geliştirici kümesinin çapraz doğrulamasındaki alt tür doğruluklarının ortalaması
en yüksek olan; ana kategoride CLIP'ten en çok 0,5 puan düşüş; 0,2 puandan
küçük farkta küçük λ. Bağımsız küme seçimde kullanılmadı.

| λ | 341 ana | 341 alt | 1.123 alt (ç.d.) |
|---|---|---|---|
| 0 (yalnız CLIP) | %93,5 | %80,6 | %68,5 |
| 0,5 | %93,8 | %86,5 | %73,9 |
| 0,8 | %94,1 | %87,4 | %75,8 |
| **0,9** | %94,1 | %87,4 | %76,2 |
| 1,0 | %93,8 | %86,2 | %76,3 |

Bağımsız 688 görselde λ = 0,9: ana 586 (%85,2), alt 518 (%75,3). Diğer kümeler:
372'de 349 / 319, 84'te 73, 1.767'de 1.606; üç kümenin toplamı %91,2.
Katman yeniden eğitilmedi; dosyadaki `weight` alanı 0,9 oldu.

## Kombin fotoğrafında başörtüsü (2026-12-25)

SegFormer (ATR) sınıflarında başörtüsü yok: başa sarılan şalın üst kısmı
"şapka", kalanı "atkı" olabiliyor. `_is_headscarf`: şapka bölgesinin
çevresindeki kişi piksellerinin en az %5'i atkıysa iki bölge tek şal sayılır.
Eşik Open Images'tan 68 fotoğrafta seçildi (14 başörtüsünün 10'u, 45 gerçek
şapkanın 6'sı birleşti). Görülmemiş fotoğraflarda: 24 başörtüsünün 14'ü
düzeldi, atkıyla takılan 129 gerçek şapkanın 30'u yanlışlıkla kayboldu. Bu
yüzden kural yalnızca tesettür tercihi açık kullanıcıda çalışır. Etiketleri tek
kişi fotoğrafa bakarak verdi. Geliştiricinin 48 şallı kombininde fazladan şapka
6'dan 2'ye indi.
