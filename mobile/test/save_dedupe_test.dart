// Çift dokunma koruması olan kayıtlar (kombin kaydet, giydim) sunucu
// cevabı gelince tamamlanmalı. Eskiden whenComplete içindeki
// `=> map.remove(key)` future'ın kendisini döndürdüğü için kayıt
// sunucuya gidiyor ama ekran sonsuza kadar "yükleniyor" kalıyordu.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';

Map<String, dynamic> _clothing(int id) => {
      'id': id,
      'user_id': 1,
      'category': 'tshirt',
      'season': 'tum',
      'hue': 0,
      'saturation': 0,
      'lightness': 50,
      'color_name': 'gri',
      'is_dirty': false,
      'needs_ironing': false,
      'is_ironed': false,
      'image_path': null,
      'created_at': '2026-12-15T10:00:00Z',
    };

void main() {
  final client = MockClient((req) async {
    if (req.method == 'POST' && req.url.path == '/outfits/') {
      return http.Response(
        jsonEncode({
          'id': 7,
          'user_id': 1,
          'is_favorite': false,
          'created_at': '2026-12-15T10:00:00Z',
          'clothes': [_clothing(1), _clothing(2)],
        }),
        201,
        headers: {'content-type': 'application/json'},
      );
    }
    if (req.method == 'POST' && req.url.path == '/wear/') {
      return http.Response(
        jsonEncode({
          'id': 3,
          'user_id': 1,
          'outfit_id': null,
          'worn_at': '2026-12-15T10:00:00Z',
          'clothes': [_clothing(1), _clothing(2)],
        }),
        201,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('[]', 200);
  });

  test('saveOutfit completes and double tap shares one request', () async {
    await http.runWithClient(() async {
      final provider = OutfitProvider();
      final a = provider.saveOutfit([1, 2]);
      final b = provider.saveOutfit([2, 1]);
      final results = await Future.wait([a, b])
          .timeout(const Duration(seconds: 2));
      expect(results.map((o) => o.id), [7, 7]);
      expect(provider.outfits.first.id, 7);
      // Bittikten sonra yeni kayıt yeniden istek atabilmeli.
      final again =
          await provider.saveOutfit([1, 2]).timeout(const Duration(seconds: 2));
      expect(again.id, 7);
    }, () => client);
  });

  test('wear log completes', () async {
    await http.runWithClient(() async {
      final provider = WearProvider();
      final entry = await provider
          .log(clothingIds: [1, 2])
          .timeout(const Duration(seconds: 2));
      expect(entry?.id, 3);
    }, () => client);
  });
}
