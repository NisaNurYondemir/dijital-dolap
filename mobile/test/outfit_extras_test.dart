import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/data/app_refresh.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/outfit_extras.dart';

Map<String, dynamic> _item(int id, String category) => {
      'id': id,
      'user_id': 1,
      'category': category,
      'season': 'tum',
      'hue': null,
      'saturation': null,
      'lightness': null,
      'color_name': null,
      'is_dirty': false,
      'needs_ironing': false,
      'is_ironed': false,
      'image_path': null,
      'created_at': '2026-12-13T10:00:00Z',
    };

void main() {
  test('öneri ayrılmış etkinlik bilgisini okur', () {
    final o = Outfit.fromSuggestion({
      'score': 0.9,
      'clothes': [_item(1, 'gomlek'), _item(2, 'pantolon')],
      'reasons': ['Bu kombin Düğün (20 Ocak) için ayrıldı'],
      'reserved_outfit_id': 7,
      'reserved_event': {
        'id': 3,
        'title': 'Düğün',
        'event_date': '2027-01-20T18:00:00',
        'message': 'Düğün (20 Ocak) için ayrıldı',
      },
    });
    expect(o.reservedOutfitId, 7);
    expect(o.reservedEvent?.title, 'Düğün');
    expect(o.copyWith(name: 'x').reservedEvent?.id, 3);
  });

  test('iyileştirme yanıtı ayrıştırılır', () {
    final imp = OutfitImprovement.fromJson({
      'score': 0.4,
      'weak_pairs': [
        {'first_id': 1, 'second_id': 2, 'score': 0.2, 'reason': 'uyumsuz'},
      ],
      'swaps': [
        {
          'item': _item(3, 'jean'),
          'replaces_id': 2,
          'score': 0.82,
          'gain': 0.42,
          'reason': 'yeşil pantolon yerine siyah jean',
          'clothing_ids': [1, 3],
        },
      ],
      'additions': [],
      'tips': ['Yağmur bekleniyor'],
    });
    expect(imp.weakPairs, ['uyumsuz']);
    expect(imp.swaps.single.percent, 82);
    expect(imp.swaps.single.clothingIds, [1, 3]);
    expect(imp.isEmpty, isFalse);
  });

  test('yalnızca veri değiştiren istekler yenileme sinyali üretir', () {
    final start = AppRefresh.changes.value;
    AppRefresh.afterRequest('GET', '/clothes/');
    AppRefresh.afterRequest('POST', '/clothes/analyze');
    AppRefresh.afterRequest('POST', '/outfits/evaluate');
    AppRefresh.afterRequest('DELETE', '/clothes/analyze/1_abc.png');
    expect(AppRefresh.changes.value, start);
    AppRefresh.afterRequest('POST', '/wear/');
    AppRefresh.afterRequest('PATCH', '/clothes/5');
    expect(AppRefresh.changes.value, start + 2);
  });
}
