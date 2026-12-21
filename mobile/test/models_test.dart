import 'package:dijital_dolap/data/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/week_plan.dart';

Map<String, dynamic> itemJson({
  int id = 1,
  String category = 'tshirt',
  String? main,
  String? image,
}) =>
    {
      'id': id,
      'user_id': 7,
      'category': category,
      'main_category': main,
      'season': 'tum',
      'hue': 210,
      'saturation': 50,
      'lightness': 40,
      'color_name': 'lacivert',
      'is_dirty': false,
      'needs_ironing': false,
      'is_ironed': false,
      'image_path': image,
      'created_at': '2026-12-08T10:00:00',
    };

void main() {
  group('Kategori yardımcıları', () {
    test('alt tür ana kategoriye bağlanır', () {
      expect(mainOf('tshirt'), 'ust');
      expect(mainOf('jean'), 'alt');
      expect(mainOf('takim elbise'), 'tek');
      expect(mainOf('bilinmeyen-sey'), 'diger');
    });

    test('etiketler Türkçe, bilinmeyen ham döner', () {
      expect(mainCategoryLabel('ayakkabi'), 'Ayakkabı');
      expect(mainCategoryLabel(null), 'Diğer');
      expect(categoryLabel('unknown'), 'Bilinmeyen');
      expect(categoryLabel('atlet'), 'Kolsuz bluz');
    });

    test('her alt tür geçerli bir ana kategoriye ait', () {
      for (final e in kSubtypes.entries) {
        expect(kMainCategories.containsKey(e.value.main), isTrue,
            reason: e.key);
      }
    });
  });

  group('ClothingItem', () {
    test('JSON okunur, eksik alanlar varsayılan alır', () {
      final item = ClothingItem.fromJson(itemJson());
      expect(item.category, 'tshirt');
      expect(item.rainSensitive, isFalse);
      expect(item.wearCountSinceWash, 0);
      expect(item.color, isNotNull);
    });

    test('ana kategori yoksa alt türden hesaplanır', () {
      final item = ClothingItem.fromJson(itemJson(category: 'jean'));
      expect(item.effectiveMainCategory, 'alt');
    });

    test('görsel URL ters bölü ve baştaki bölü düzeltilir', () {
      final item =
          ClothingItem.fromJson(itemJson(image: r'\uploads\a.png'));
      expect(item.imageUrlFor('http://x'), 'http://x/uploads/a.png');
    });

    test('yağmura dayanıksız işareti okunur', () {
      final json = itemJson()..['rain_sensitive'] = true;
      expect(ClothingItem.fromJson(json).rainSensitive, isTrue);
    });
  });

  test('Öneri yanıtı Outfit modeline çevrilir', () {
    final outfit = Outfit.fromSuggestion({
      'clothes': [itemJson(), itemJson(id: 2, category: 'jean')],
      'score': 0.82,
      'reasons': ['Renkler uyumlu'],
    });
    expect(outfit.clothes, hasLength(2));
    expect(outfit.score, closeTo(0.82, 1e-9));
    expect(outfit.reasons, ['Renkler uyumlu']);
  });

  test('Hafta planı JSON okunur ve parça aranır', () {
    final result = WeekPlanResult.fromJson({
      'plans': [
        {
          'event_id': 3,
          'title': 'Düğün',
          'days_left': 2,
          'needs_outerwear': true,
          'item_ids': [1, 2],
          'message': 'Hazırsın',
        }
      ],
      'items': [
        {'id': 1, 'category': 'gomlek'},
        {'id': 2, 'category': 'kumas pantolon', 'image_path': 'uploads/b.png'},
      ],
    });
    expect(result.plans.single.itemIds, [1, 2]);
    expect(result.item(1)!.imagePath, isNull);
    expect(result.item(2)!.imagePath, 'uploads/b.png');
    expect(result.item(99), isNull);
  });

  group('Sunucu adresi', () {
    test('şema eklenir, sondaki / atılır', () {
      expect(ApiClient.normalizeServerUrl(' 192.168.1.20:8000/ '),
          'http://192.168.1.20:8000');
      expect(ApiClient.normalizeServerUrl('https://api.ornek.com//'),
          'https://api.ornek.com');
    });
    test('boş ya da geçersiz adres reddedilir', () {
      expect(ApiClient.normalizeServerUrl(''), isNull);
      expect(ApiClient.normalizeServerUrl('http://'), isNull);
    });
  });
}
