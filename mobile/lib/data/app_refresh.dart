import 'package:flutter/foundation.dart';

/// Sayfalar arası otomatik yenileme sinyalleri.
///
/// Sunucuda veri değiştiren her başarılı istek (kıyafet ekle, giydim,
/// yıkandı, kombin kaydet...) [changes] sayacını artırır. Ana ekran bu
/// sayaca bakarak açık sekmeyi ve sekmeye geçildiğinde o sekmeyi sessizce
/// yeniler; kullanıcının ekranı aşağı çekip yenilemesi gerekmez.
class AppRefresh {
  AppRefresh._();

  /// Veri değiştiren istek sayacı.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  /// Öneri listeleri yeniden yüklensin (sekmeye geri dönüldüğünde artar).
  /// Kullanıcı listeye bakarken kartların yer değiştirmemesi için yalnızca
  /// sekme değişiminde tetiklenir.
  static final ValueNotifier<int> suggestions = ValueNotifier<int>(0);

  static void bump() => changes.value++;

  /// Veri değiştirmeyen POST uçları (analiz, puanlama, deneme).
  static const _readOnlyPosts = [
    '/clothes/analyze',  // analyze-outfit de bu önekle başlar
    '/outfits/evaluate',
    '/outfits/improve',
    '/outfits/try-item',
    '/outfits/reservation-check',
    '/packing/plan',   // valiz listesi hiçbir şey kaydetmez
    '/auth/',
  ];

  /// İstek başarıyla bittiğinde ApiClient çağırır.
  static void afterRequest(String method, String path) {
    if (method == 'GET') return;
    if (method == 'POST' && _readOnlyPosts.any(path.startsWith)) return;
    // Haftalık plan önerisi hiçbir şey kaydetmez (ayırma ise kaydeder).
    if (method == 'POST' && path == '/planner/week') return;
    if (method == 'DELETE' && path.startsWith('/clothes/analyze')) return;
    bump();
  }
}
