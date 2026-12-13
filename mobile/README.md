# Dijital Dolap (mobil)

Flutter uygulaması. Sunucu (backend) `../backend` klasöründedir.

## Geliştirme

```bash
flutter pub get
flutter run                     # emülatör: sunucu http://10.0.2.2:8000
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000   # gerçek telefon, aynı Wi-Fi
```

## Sunucu adresi

Adres derleme sırasında `API_BASE_URL` ile verilir (`lib/data/api_client.dart`).
Verilmezse geliştirme adresleri kullanılır, bu yüzden **yayın derlemesinde mutlaka verin**.
Yayında adres `https://` olmalıdır.

Uygulama içinden de değiştirilebilir: giriş ekranındaki **Sunucu** düğmesi adresi
cihazda saklar (boş bırakılırsa derlemedeki adrese döner). Yerel `http://` sunucuyla
release APK denemek için derlemeye `-P allowHttp=true` eklenir; eklenmezse release
derlemede yalnızca `https://` çalışır.

## Play Store derlemesi

1. Yükleme anahtarını bir kere oluşturun ve güvenli yerde saklayın
   (`android/key.properties.example` içindeki `keytool` komutu).
2. `android/key.properties.example` dosyasını `android/key.properties` olarak kopyalayıp doldurun.
   Bu dosya ve `.jks` git'e girmez.
3. Sürümü `pubspec.yaml` içindeki `version:` satırından artırın (her yüklemede `+` sonrası sayı büyümeli).
4. Derleyin:

```bash
flutter build appbundle --release --dart-define=API_BASE_URL=https://SUNUCU-ADRESI
```

Çıktı: `build/app/outputs/bundle/release/app-release.aab` (Play Console'a bu yüklenir).
