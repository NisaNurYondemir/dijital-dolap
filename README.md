# Dijital Dolap

Kişisel gardırobunuzu dijitalleştiren, fotoğraflardan kıyafet tanıyan ve kombin önerileri sunan mobil uygulama.

## Özellikler

- Kullanıcı kaydı ve JWT tabanlı giriş (kısa ömürlü erişim anahtarı + yenileme
  anahtarı, tüm cihazlardan çıkış); e-posta doğrulama ve şifremi unuttum
  (mail ile 6 haneli kod), profil fotoğrafı ve kullanıcı adı değiştirme
- Kıyafet ekleme, düzenleme ve silme
- Fotoğraftan otomatik arka plan kaldırma (`rembg`)
- CLIP ile **iki seviyeli kategori** tahmini: önce ana kategori (üst, dış, alt,
  tek parça, ayakkabı, aksesuar, iç giyim), sonra o kategorinin içinden alt tür
  (43 alt tür; tek kaynak `backend/taxonomy.py`)
- Renk paleti ve desen analizi (düz, çizgili, kareli, desenli…)
- Dolap görünümünde ana kategori / alt türe göre filtreleme
- Kural tabanlı kombin öneri motoru: renk uyumu, desen dengesi, mevsim,
  hava durumu (Open-Meteo, anahtar gerektirmez), etkinlik türü ve giyim geçmişi
- Etkinlik grupları, takvim ve haftalık kombin planı
- Tanıtım soruları ve tercihler: tarz, renk paleti, sevilmeyen renk ve desenler,
  etkinliğe göre istenmeyen parçalar (`backend/user_prefs.py`)
- Tesettür tercihi: açıkken her kombine dolaptan uyumlu bir şal eklenir; şal ve
  kışlık atkı ayrı alt türlerdir
- Öneri kartında beğendim / beğenmedim; sonraki öneriler buna göre değişir
- Sabah bildirimi (Android): seçilen saatte havaya uygun günün kombini
- Valiz hazırlama: şehir ve gün sayısına göre az parçalı bavul (`backend/packing.py`)
- Dolap istatistikleri ve uzun süredir giyilmeyenler için elden çıkarma önerileri
- Kombin kaydetme, favoriler, puanlama
- Giyim kaydı (wear log), stil profili ve istatistik ekranı
- Açık ve koyu tema: telefonun ayarına uyar, Profil > Görünüm'den sabitlenebilir
- Giyilen kombinin fotoğrafı: "giydim" deyince parçalar bir aradayken çekilen
  fotoğrafı eklemek isteyip istemediği sorulur; geçmişte kombine dokununca
  fotoğraf ve parçalar ayrı ayrı görünür. Önerilen kombine giyerken eklenen
  parça (ör. atkı) dolaptan seçilip kayda eklenebilir ("Sen ekledin" etiketi)
- Çamaşır takibi: kirli sepeti ve kategori bazlı otomatik kirli işaretleme kuralları
- Kendi kombinin için açıklamalı öneriler: uyumsuz ikililer, dolaptan "şu yerine
  bu" değişimleri ve havaya göre eklemeler (`backend/outfit_improve.py`)
- Kombini ileri tarihli bir etkinlik için ayırma: önerilerde sona alınır, giyerken
  uyarı verilir, hafta planında o kombin önerilir (`backend/reservations.py`)
- Mağazada dene: parçayı dolaba kaydetmeden dolapla kombinleri ve uyum puanı
  (`backend/try_item.py`); alınmazsa hiçbir şey kaydedilmez
- Boydan / kombin fotoğrafından parçaları ayrı ayrı ekleme: SegFormer kıyafet
  ayrıştırma modeli (`backend/outfit_segmentation.py`, model
  `mattmdjaga/segformer_b2_clothes`, ilk kullanımda ~110 MB indirilir; ATR veri
  seti araştırma amaçlıdır, ticari sürümde değiştirilmeli)
- Gönüllü veri paylaşımı: yalnızca açık onayla, kategori modelini iyileştirmek
  için kıyafet fotoğrafı + seçilen tür saklanır; izin geri alınınca silinir
  (`backend/contributions.py`, dışa aktarma `scripts/export_contributions.py`)
- Sayfalar arası otomatik yenileme (veri değişince açık sekme kendini yeniler)

## Mimari

| Katman | Teknoloji |
|---|---|
| Mobil | Flutter (Dart), Provider, `http`, `image_picker` |
| Backend | FastAPI (Python), SQLAlchemy, Alembic, JWT |
| Veritabanı | PostgreSQL 15 (Docker) |
| Görsel işleme | `rembg`, `Pillow`, `colorthief`, CLIP |

## Proje Yapısı

```
dijital-dolap/
├── backend/
│   ├── main.py              # FastAPI uygulaması
│   ├── auth.py              # JWT / parola işlemleri
│   ├── database.py          # SQLAlchemy bağlantısı
│   ├── image_processing.py  # Arka plan kaldırma, görsel işleme
│   ├── taxonomy.py          # Ana kategori + alt tür listesi (tek kaynak)
│   ├── clip_category.py     # CLIP ile iki seviyeli kategori tahmini
│   ├── pattern.py           # Desen tahmini (CLIP; varsa eğitilmiş sınıflandırıcı)
│   ├── color_engine.py      # Renk analizi
│   ├── suggestion.py        # Kombin öneri motoru
│   ├── outfit_scoring.py    # Kombin puanlama kuralları
│   ├── occasion_rules.py    # Etkinlik türüne göre kurallar
│   ├── user_prefs.py        # Tarz, tesettür ve istenmeyen parça tercihleri
│   ├── weekly_planner.py    # Haftalık kombin planı
│   ├── packing.py           # Valiz hazırlama
│   ├── outfit_segmentation.py  # Boydan fotoğrafı parçalara ayırma (SegFormer)
│   ├── weather.py           # Open-Meteo istemcisi
│   ├── laundry.py           # Çamaşır / otomatik kirli kuralları
│   ├── eval_clip.py         # Kategori doğruluğunu veri setinde ölçer
│   ├── ML_DENEYLERI.md      # Model denemeleri ve ölçüm sonuçları
│   ├── models/              # user, clothing, outfit, occasion, calendar_event
│   ├── routers/             # auth, clothes, outfits, wear, occasions,
│   │                        # weather, events, insights, settings, planner, packing
│   ├── schemas/             # Pydantic şemaları
│   ├── scripts/             # duman testi, demo dolap, anket, prob eğitimi
│   ├── tests/               # pytest birim testleri
│   └── alembic/             # Veritabanı migrasyonları
├── tools/                   # Veri toplama ve model deneyi araçları (tools/README.md)
└── mobile/
    ├── lib/screens/         # giriş, ana sayfa, dolap, kombinler, takvim,
    │                        # çamaşır, etkinlik grupları, profil, ekle/düzenle
    ├── lib/providers/       # Provider durum yönetimi
    ├── lib/models/          # clothing_categories.dart (taxonomy.py ile aynı)
    └── lib/data/, widgets/, theme/
```

## Kurulum

### 1. Veritabanı

```bash
docker compose up -d
```

PostgreSQL `localhost:5432` üzerinde `dolap` veritabanıyla ayağa kalkar.

### 2. Backend

```bash
cd backend
python -m venv venv
venv\Scripts\activate        # Windows
# torch'u CPU sürümüyle önce kurmak indirmeyi küçültür (CI da böyle kurar):
pip install torch==2.14.1 torchvision==0.29.2 --index-url https://download.pytorch.org/whl/cpu
pip install -r requirements.txt
```

İlk çalıştırmada CLIP (ViT-B/32) ve `rembg` modelleri otomatik indirilir.

`backend/.env.example` dosyasını `backend/.env` olarak kopyalayın ve en az
`SECRET_KEY` satırını doldurun (`.env` git'e girmez):

```bash
copy .env.example .env       # Windows (Linux/macOS: cp)
python -c "import secrets; print(secrets.token_hex(32))"   # SECRET_KEY için
```

**Eğitilmiş kategori modeli (isteğe bağlı):** `backend/weights/category_probe.pt`
repoda yoktur; kişisel kıyafet fotoğraflarıyla eğitildiği için paylaşılmaz.
Uygulama bu dosya olmadan da eksiksiz çalışır, kategori tahminini yalnızca CLIP
yapar. Dosya varsa sunucu ilk tahminde kendiliğinden yükler ve iki tahmini birleştirir
(kendi fotoğraflarımızdaki ölçümde %74,4 yerine %78,9; ayrıntı
`backend/ML_DENEYLERI.md`). Kendi modelinizi `python scripts/train_category_probe.py`
ile eğitebilirsiniz; kullanım betiğin başında yazar.

**E-posta ayarı:** Gmail'de normal şifre çalışmaz; hesapta 2 Adımlı Doğrulama
açıkken <https://myaccount.google.com/apppasswords> adresinden bir *uygulama
şifresi* oluşturup `SMTP_PASSWORD`'a yazın. SMTP satırları boş bırakılırsa mail
gönderilmez; doğrulama ve şifre sıfırlama kodları sunucunun konsol çıktısına
yazılır (geliştirme için yeterli). Yeni kayıtlar 6 haneli kodla doğrulanmadan
giriş yapamaz; migrasyondan önce açılmış hesaplar doğrulanmış sayılır.

Migrasyonları uygulayıp sunucuyu başlatın:

```bash
alembic upgrade head
uvicorn main:app --reload
```

Windows'ta bu iki adımı `backend/sunucu-baslat.bat` tek seferde yapar.

API dokümantasyonu: `http://localhost:8000/docs`

### 3. Mobil Uygulama

```bash
cd mobile
flutter pub get
flutter run
```

> Not: Uygulama backend'e bağlanırken `localhost` yerine emülatör/cihaz için uygun IP adresini kullanmanız gerekir.

#### Telefona APK kurmak

Telefon ve bilgisayar aynı Wi-Fi ağında olmalıdır. Sunucuyu ağa açık başlatın:

```bash
uvicorn main:app --host 0.0.0.0 --port 8000
```

APK'yı derleyin (IP yerine bilgisayarın Wi-Fi IP adresini yazın, `ipconfig` ile bakılır):

```bash
cd mobile
flutter build apk --release --dart-define=API_BASE_URL=http://192.168.1.20:8000 -P allowHttp=true
```

Çıktı: `mobile/build/app/outputs/flutter-apk/app-release.apk`. IP değişirse yeniden
derlemek gerekmez: giriş ekranındaki **Sunucu** düğmesinden yeni adres girilebilir.
Windows Güvenlik Duvarı 8000 numaralı porta gelen bağlantıyı sorarsa izin verin.

#### Her ağdan erişim (Tailscale Funnel)

Bilgisayar açıkken sunucuya her ağdan, sabit bir `https://` adresiyle ulaşılabilir.
Uygulamayı kullananların Tailscale kurması gerekmez.

1. `backend/.env` içinde `PUBLIC_SERVER=true` yapın ve güçlü bir `SECRET_KEY` kullanın.
   `/docs` ve `/db-test` kapanır, zayıf anahtarla sunucu başlamaz.
2. Sunucuyu başlatın, sonra tüneli açın: `tailscale funnel --bg 8000`
   (kapatmak için `tailscale funnel reset`).
3. APK'yı bu adresle derleyin; `allowHttp` gerekmez:
   `flutter build apk --release --dart-define=API_BASE_URL=https://<bilgisayar>.<tailnet>.ts.net`

Fotoğraflar yalnızca sunucunun giriş yapmış kullanıcıya verdiği süreli, imzalı
bağlantılarla açılır (`backend/photo_links.py`).

## API

| Router | Açıklama |
|---|---|
| `/auth` | Kayıt (e-posta kodu ile doğrulama), giriş, şifremi unuttum (kodla sıfırlama), şifre / kullanıcı adı değiştirme, profil fotoğrafı |
| `/clothes` | Kıyafet CRUD, görsel analizi (`/clothes/analyze`: ana kategori, alt tür, renk, desen; `/clothes/analyze-outfit`: boydan fotoğraftan parçalar) |
| `/outfits` | Kombin önerisi, kaydetme, favoriler, kombin puanı, `/improve` (alternatifler), `/try-item` (mağazada dene), `/reservation-check` |
| `/wear` | Giyim kayıtları, giyilen kombinin fotoğrafı, sonradan eklenen parçalar |
| `/occasions` | Etkinlik grupları |
| `/weather` | Anlık hava durumu ve şehir arama |
| `/events` | Takvim etkinlikleri |
| `/planner` | Haftalık kombin planı, alternatifler, haftayı ayırma |
| `/packing` | Valiz planı |
| `/insights` | İstatistikler, stil profili, elden çıkarma önerileri |
| `/settings` | Çamaşır / otomatik kirli kuralları, `/settings/preferences` (tarz, tesettür, istenmeyen parçalar), `/settings/data-sharing` (gönüllü veri paylaşımı) |

## Testler

```bash
cd backend
python -m pytest -q                      # birim testleri (veritabanı gerekmez)
python scripts/e2e_smoke_test.py         # uçtan uca, çalışan backend'e karşı
python eval_clip.py ../datasets/clothing-dataset-small --split test   # CLIP doğruluğu

cd ../mobile
flutter analyze
flutter test
```

GitHub Actions her push'ta backend testlerini, `flutter analyze`'ı ve mobil testleri çalıştırır
(`.github/workflows/ci.yml`).

### Değerlendirme araçları

- **Renk doğruluğu** (`backend/eval_color.py`): veri setlerindeki renk
  sütunları uygulama tarafından doldurulduğu için doğru cevap sayılmaz.
  Görseller elle etiketlenir ve uygulamanın bulduğu renkle karşılaştırılır.

  ```bash
  python eval_color.py sablon <gorsel_klasoru> renk_etiketleri.csv   # şablon
  # renk_etiketleri.csv içindeki "renk" sütununu doldurun
  python eval_color.py olc renk_etiketleri.csv --csv renk_sonuc.csv
  ```

- **Kombin anketi** (`backend/scripts/kombin_anketi.py`): motorun en iyi
  kombinleri ile aynı dolaptan rastgele kurulan kombinler karıştırılır,
  katılımcılar hangisinin motordan geldiğini bilmeden 1-5 puan verir.

  ```bash
  python scripts/kombin_anketi.py hazirla --email <e-posta> --parola <parola>
  # anket/anket.html'i paylaşın, puanları anket/anket_yanitlar.csv'ye girin
  python scripts/kombin_anketi.py analiz
  ```

## Kategori sistemi

Kıyafetler iki seviyede tutulur: `main_category` (ana kategori) ve `category`
(alt tür, ör. `jean`, `sneaker`). Listeler `backend/taxonomy.py` içinde
tanımlıdır; Flutter tarafındaki `mobile/lib/models/clothing_categories.dart`
bununla aynı tutulmalıdır. Ölçüm sonuçları için `backend/ML_DENEYLERI.md`.
