# Dijital Dolap

Kişisel gardırobunuzu dijitalleştiren, fotoğraflardan kıyafet tanıyan ve kombin önerileri sunan mobil uygulama.

## Özellikler

- Kullanıcı kaydı ve JWT tabanlı giriş; e-posta doğrulama ve şifremi unuttum
  (mail ile 6 haneli kod), profil fotoğrafı ve kullanıcı adı değiştirme
- Kıyafet ekleme, düzenleme ve silme
- Fotoğraftan otomatik arka plan kaldırma (`rembg`)
- CLIP ile **iki seviyeli kategori** tahmini: önce ana kategori (üst, dış, alt,
  tek parça, ayakkabı, aksesuar, iç giyim), sonra o kategorinin içinden alt tür
  (41 alt tür; tek kaynak `backend/taxonomy.py`)
- Renk paleti ve desen analizi (düz, çizgili, kareli, desenli…)
- Dolap görünümünde ana kategori / alt türe göre filtreleme
- Kural tabanlı kombin öneri motoru: renk uyumu, desen dengesi, mevsim,
  hava durumu (Open-Meteo, anahtar gerektirmez), etkinlik türü ve giyim geçmişi
- Etkinlik grupları, takvim ve haftalık kombin planı
- Kombin kaydetme, favoriler, puanlama
- Giyim kaydı (wear log), stil profili ve istatistik ekranı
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
  `mattmamba/segformer_b2_clothes`, ilk kullanımda ~110 MB indirilir; ATR veri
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
│   ├── weather.py           # Open-Meteo istemcisi
│   ├── laundry.py           # Çamaşır / otomatik kirli kuralları
│   ├── eval_clip.py         # Kategori doğruluğunu veri setinde ölçer
│   ├── ML_DENEYLERI.md      # Model denemeleri ve ölçüm sonuçları
│   ├── models/              # user, clothing, outfit, occasion, calendar_event
│   ├── routers/             # auth, clothes, outfits, wear, occasions,
│   │                        # weather, events, insights, settings
│   ├── schemas/             # Pydantic şemaları
│   ├── scripts/             # e2e_smoke_test.py, seed_demo_wardrobe.py
│   ├── tests/               # pytest birim testleri
│   └── alembic/             # Veritabanı migrasyonları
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

`backend/.env` dosyasını oluşturun:

```env
DATABASE_URL=postgresql+psycopg2://dolap:dolap123@localhost:5432/dolap
SECRET_KEY=<gizli-anahtar>
ALGORITHM=HS256
ACCESS_TOKEN_EXPIRE_MINUTES=0  # 0 = süresiz, kullanıcı çıkış yapana kadar oturum açık kalır

# E-posta (kayıt doğrulama ve şifremi unuttum kodları)
SMTP_HOST=smtp.gmail.com
SMTP_PORT=587
SMTP_USER=ornek@gmail.com
SMTP_PASSWORD=<16 harflik Gmail uygulama şifresi>
MAIL_FROM=Dijital Dolap <ornek@gmail.com>
# REQUIRE_EMAIL_VERIFICATION=false   # kayıtta doğrulamayı kapatmak için
```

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

## API

| Router | Açıklama |
|---|---|
| `/auth` | Kayıt (e-posta kodu ile doğrulama), giriş, şifremi unuttum (kodla sıfırlama), şifre / kullanıcı adı değiştirme, profil fotoğrafı |
| `/clothes` | Kıyafet CRUD, görsel analizi (`/clothes/analyze`: ana kategori, alt tür, renk, desen; `/clothes/analyze-outfit`: boydan fotoğraftan parçalar) |
| `/outfits` | Kombin önerisi, kaydetme, favoriler, kombin puanı, `/improve` (alternatifler), `/try-item` (mağazada dene), `/reservation-check` |
| `/wear` | Giyim kayıtları |
| `/occasions` | Etkinlik grupları |
| `/weather` | Anlık hava durumu ve şehir arama |
| `/events` | Takvim etkinlikleri |
| `/insights` | İstatistikler, stil profili, haftalık plan |
| `/settings` | Çamaşır / otomatik kirli kuralları, `/settings/data-sharing` (gönüllü veri paylaşımı) |

## Testler

```bash
cd backend
python -m pytest -q                      # birim testleri (veritabanı gerekmez)
python scripts/e2e_smoke_test.py         # uçtan uca, çalışan backend'e karşı
python eval_clip.py ../datasets/clothing-dataset-small --split test   # CLIP doğruluğu
```

GitHub Actions her push'ta backend testlerini ve `flutter analyze`'ı çalıştırır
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
