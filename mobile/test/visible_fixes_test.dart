// Yeni kombin ekranı, olay ekleme, olaya kombin ayırma, "Başka öner" ve
// haftalık plan uyarısı.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/weekly_plan.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/providers/week_plan_provider.dart';
import 'package:dijital_dolap/models/weather.dart';
import 'package:dijital_dolap/screens/calendar_screen.dart';
import 'package:dijital_dolap/screens/home_tab_screen.dart';
import 'package:dijital_dolap/screens/new_outfit_screen.dart';
import 'package:dijital_dolap/screens/outfits_screen.dart';
import 'package:dijital_dolap/utils/outfit_selection.dart';

Map<String, dynamic> _json(int id, String category) => {
      'id': id,
      'user_id': 1,
      'category': category,
      'season': 'tum',
      'is_dirty': false,
      'needs_ironing': false,
      'is_ironed': false,
      'created_at': '2026-12-01T10:00:00Z',
    };

ClothingItem _item(int id, String category) =>
    ClothingItem.fromJson(_json(id, category));

http.Response _ok(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

const _wardrobe = [
  'tshirt', 'tshirt', 'gomlek', 'kazak', 'bluz', 'jean', 'pantolon', //
  'sneaker', 'bot', 'elbise', 'takim elbise', 'canta', 'canta',
];

Widget _app(Widget home) => MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ClothingProvider()),
        ChangeNotifierProvider(create: (_) => OccasionProvider()),
        ChangeNotifierProvider(create: (_) => OutfitProvider()),
        ChangeNotifierProvider(create: (_) => WeatherProvider()),
        ChangeNotifierProvider(create: (_) => CalendarProvider()),
        ChangeNotifierProvider(create: (_) => WeekPlanProvider()),
        ChangeNotifierProvider(create: (_) => WearProvider()),
      ],
      child: MaterialApp(home: home),
    );

/// ApiClient tek nesne olduğu için sahte sunucu her testte yeniden verilir.
Future<void> _withServer(
    Future<void> Function() body, http.Client Function() client) {
  ApiClient.instance.httpClient = client();
  return body();
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3; // 360 x 780
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Öğeyi ekranın ortalarına getirir; alttaki düğmeler üstünü örtmez.
Future<void> _center(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.3);
  await _settle(tester);
}

void main() {
  group('Kombin seçimi', () {
    test('aynı türden ikinci parça öncekinin yerine geçer', () {
      for (final (first, second) in [
        ('tshirt', 'tshirt'),
        ('jean', 'pantolon'),
        ('sneaker', 'bot'),
        ('elbise', 'tulum'),
        ('hirka', 'blazer'),
        ('mont', 'kaban'),
        ('etek', 'jean'),
        ('canta', 'canta'),
      ]) {
        final change = selectionChangeFor(_item(2, second), [_item(1, first)]);
        expect(change.replaced, {1}, reason: '$first -> $second');
        expect(change.limitMessage, isNull);
      }
    });

    test('en çok üç farklı üst seçilir, aksesuarlar birbirini silmez', () {
      final tops = [_item(1, 'tshirt'), _item(2, 'gomlek'), _item(3, 'kazak')];
      expect(selectionChangeFor(tops[2], tops.sublist(0, 2)).replaced, isEmpty);
      expect(selectionChangeFor(_item(4, 'bluz'), tops).limitMessage,
          contains('en fazla 3 üst'));
      expect(selectionChangeFor(_item(5, 'kazak'), tops).replaced, {3});
      expect(selectionChangeFor(_item(6, 'kemer'), [_item(7, 'canta')]).replaced,
          isEmpty);
    });

    test('hırka ile mont ve etek ile tayt birlikte seçilebilir', () {
      Set<int> replaced(String category, List<String> current) =>
          selectionChangeFor(_item(9, category),
              [for (var i = 0; i < current.length; i++) _item(i, current[i])]).replaced;
      expect(replaced('mont', ['hirka']), isEmpty);
      expect(replaced('blazer', ['kaban']), isEmpty);
      expect(replaced('yelek', ['mont', 'hirka']), {1});
      expect(replaced('tayt', ['etek']), isEmpty);
      expect(replaced('pantolon', ['etek', 'tayt']), {0, 1});
      expect(replaced('pantolon', ['elbise']), isEmpty);
    });

    test('dolapta hiç ayakkabı yoksa ayakkabı istenmez', () {
      final outfit = [_item(1, 'tshirt'), _item(2, 'jean')];
      expect(missingPieceMessage(outfit), 'Kombinde eksik: ayakkabı');
      expect(missingPieceMessage(outfit, ownsShoes: false), isNull);
      expect(missingPieceMessage([outfit.first], ownsShoes: false),
          'Kombinde eksik: alt giyim');
    });

    test('eksik parça söylenir', () {
      String? missing(List<String> c) => missingPieceMessage(
          [for (var i = 0; i < c.length; i++) _item(i, c[i])]);
      expect(missing(['tshirt', 'jean', 'sneaker']), isNull);
      expect(missing(['elbise', 'topuklu']), isNull);
      expect(missing(['takim elbise', 'gomlek', 'ayakkabi']), isNull);
      expect(missing(['tshirt', 'sneaker']), 'Kombinde eksik: alt giyim');
      expect(missing(['elbise', 'canta']), 'Kombinde eksik: ayakkabı');
      expect(missing(['takim elbise', 'ayakkabi']),
          'Kombinde eksik: takım elbisenin içine bir üst');
      expect(missing([]),
          'Kombinde eksik: üst ve alt giyim ya da elbise, ayakkabı');
    });

    testWidgets('seçince ve kaldırınca parça listesi yerinden oynamaz',
        (tester) async {
      _phone(tester);
      final client = MockClient((req) async {
        final path = req.url.path;
        if (path == '/clothes/') {
          return _ok([
            for (var i = 0; i < _wardrobe.length; i++)
              _json(i + 1, _wardrobe[i]),
          ]);
        }
        if (path == '/outfits/evaluate') {
          return _ok({
            'score': 0.8,
            'color_score': 0.8,
            'pattern_score': 1.0,
            'occasion_score': 1.0,
            'reasons': ['Renkler uyumlu', 'Desenler uyumlu', 'Tarz uyumlu'],
          });
        }
        if (path == '/outfits/improve') {
          return _ok({
            'score': 0.8,
            'weak_pairs': [],
            'swaps': [],
            'additions': [],
            'tips': ['Uzun bir ipucu metni', 'İkinci ipucu', 'Üçüncü ipucu'],
          });
        }
        return _ok([]);
      });
      await _withServer(() async {
        await tester.pumpWidget(_app(const NewOutfitScreen()));
        await _settle(tester);
        await tester.scrollUntilVisible(find.text('Jean'), 200,
            scrollable: find.byType(Scrollable).first);
        await _center(tester, find.text('Jean').last);
        final jean = find.text('Jean').last;
        final pants = find.text('Pantolon').last;
        final before = tester.getTopLeft(jean).dy;
        // Seçili karttaki kalın çerçeve yazıyı 1 piksel oynatır.
        void expectStill() =>
            expect(tester.getTopLeft(jean).dy, closeTo(before, 1.5));

        for (final target in [jean, find.text('Bluz').last, jean]) {
          await tester.tap(target);
          await _settle(tester);
          expectStill();
        }
        // Eksik parça düğmenin yanında yazar, kayıt kapalıdır.
        expect(find.text('Kombinde eksik: alt giyim, ayakkabı'), findsOneWidget);
        await tester.tap(jean);
        await _settle(tester);
        await tester.tap(pants);
        await _settle(tester);
        expectStill();
        expect(find.text('Kombini kaydet (2 parça)'), findsOneWidget);
      }, () => client);
    });
  });

  group('Takvim', () {
    late List<Map<String, dynamic>> events;
    late List<Map<String, dynamic>> outfits;
    late int posts;
    Completer<void>? hold;
    var failCreate = false;
    final day = DateTime.now().add(const Duration(days: 3));

    MockClient client() => MockClient((req) async {
          final path = req.url.path;
          if (path == '/events/' && req.method == 'POST') {
            posts++;
            await hold?.future;
            if (failCreate) return _ok({'detail': 'x'}, 500);
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final created = {...body, 'id': 40 + posts};
            events.add(created);
            return _ok(created, 201);
          }
          if (path == '/events/') return _ok(events);
          if (path == '/outfits/' && req.method == 'POST') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final o = <String, dynamic>{
              'id': 90 + outfits.length,
              'user_id': 1,
              'clothes': [
                for (final id in body['clothing_ids'] as List)
                  _json(id as int, _wardrobe[id - 1]),
              ],
              'reserved_event': {
                'id': body['reserved_event_id'],
                'title': 'Mezuniyet',
                'event_date': day.toIso8601String(),
                'message': 'Mezuniyet için ayrıldı',
              },
            };
            outfits.add(o);
            return _ok(o, 201);
          }
          if (path.startsWith('/outfits/') && req.method == 'PATCH') {
            final id = int.parse(path.split('/').last);
            final o = outfits.firstWhere((o) => o['id'] == id);
            final event = (jsonDecode(req.body) as Map)['reserved_event_id'];
            o['reserved_event'] = event == null
                ? null
                : {
                    'id': event,
                    'title': 'Mezuniyet',
                    'event_date': day.toIso8601String(),
                    'message': 'Mezuniyet için ayrıldı',
                  };
            return _ok(o);
          }
          if (path == '/outfits/') return _ok(outfits);
          if (path == '/outfits/suggest') {
            return _ok([
              for (final ids in [[4, 6, 8], [3, 7, 9]])
                {
                  'score': 0.9,
                  'clothes': [for (final i in ids) _json(i, _wardrobe[i - 1])],
                },
            ]);
          }
          if (path == '/insights/week') {
            return _ok({
              'plans': [
                for (final e in events)
                  {
                    'event_id': e['id'],
                    'title': e['title'],
                    'days_left': 3,
                    'weather_headline': 'karlı, -2–4°C',
                    'item_ids': [1, 6, 8],
                    'message': '',
                  },
              ],
              'items': [
                for (final i in [1, 6, 8])
                  {'id': i, 'category': _wardrobe[i - 1]},
              ],
            });
          }
          return _ok(path == '/planner/days' ? {} : []);
        });

    setUp(() {
      events = [];
      outfits = [];
      posts = 0;
      hold = null;
      failCreate = false;
    });

    Future<void> openDialog(WidgetTester tester) async {
      _phone(tester);
      await tester.pumpWidget(_app(const CalendarScreen()));
      await _settle(tester);
      await tester.tap(find.text('Etkinlik ekle'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Mezuniyet');
    }

    testWidgets('art arda dokununca olay bir kez eklenir', (tester) async {
      await _withServer(() async {
        await openDialog(tester);
        hold = Completer();
        await tester.tap(find.text('Ekle'));
        await tester.tap(find.text('Ekle'));
        await tester.pump();
        expect(find.text('Kaydediliyor…'), findsOneWidget);
        hold!.complete();
        await _settle(tester);
        expect(posts, 1);
        expect(find.text('Etkinlik eklendi'), findsOneWidget);
        // Kombinler hemen ayırma düğmesiyle açılır.
        expect(find.text('Bu etkinliğe ayır'), findsWidgets);
      }, client);
    });

    testWidgets('kayıt başarısızsa "Etkinlik eklendi" yazmaz', (tester) async {
      await _withServer(() async {
        await openDialog(tester);
        failCreate = true;
        await tester.tap(find.text('Ekle'));
        await _settle(tester);
        expect(find.text('Etkinlik eklendi'), findsNothing);
        expect(find.text('Etkinlik kaydedilemedi'), findsOneWidget);
        expect(find.text('Mezuniyet'), findsOneWidget);
        await tester.tap(find.text('İptal'));
        await _settle(tester);
        expect(find.text('Etkinlik eklendi'), findsNothing);
      }, client);
    });

    testWidgets('öneri olay kartından ayrılır, değiştirilir ve kaldırılır',
        (tester) async {
      _phone(tester);
      events.add({
        'id': 5,
        'title': 'Mezuniyet',
        'kind': 'mezuniyet',
        'event_date': day.toIso8601String(),
      });
      await _withServer(() async {
        await tester.pumpWidget(_app(const CalendarScreen()));
        await _settle(tester);
        final page = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(find.text('Bunu ayır'), 200,
            scrollable: page);
        await _settle(tester);
        expect(find.text('Önerilen kombin'), findsOneWidget);
        expect(find.textContaining('karlı, -2–4°C'), findsOneWidget);
        await tester.tap(find.text('Bunu ayır'));
        await _settle(tester);
        expect(find.text('Ayırdığın kombin'), findsOneWidget);
        expect(outfits.single['reserved_event']['id'], 5);

        // Başka bir öneri ayrılınca öncekinin ayırması kalkar.
        await tester.pump(const Duration(seconds: 5)); // bildirim kapanır
        await _center(tester, find.text('Değiştir veya kaldır'));
        await tester.tap(find.text('Değiştir veya kaldır'));
        await _settle(tester);
        expect(find.text('Ayırmayı kaldır'), findsOneWidget);
        final sheet = find.byType(Scrollable).last;
        await tester.scrollUntilVisible(find.text('Bu etkinliğe ayır').first, 200,
            scrollable: sheet);
        await tester.ensureVisible(find.text('Bu etkinliğe ayır').first);
        await _settle(tester);
        await tester.tap(find.text('Bu etkinliğe ayır').first);
        await _settle(tester);
        expect(outfits, hasLength(2));
        expect(outfits.first['reserved_event'], isNull);
        expect(outfits.last['reserved_event']['id'], 5);

        await tester.pump(const Duration(seconds: 5)); // bildirim kapanır
        await _center(tester, find.text('Değiştir veya kaldır'));
        await tester.tap(find.text('Değiştir veya kaldır'));
        await _settle(tester);
        await tester.tap(find.text('Ayırmayı kaldır'));
        await _settle(tester);
        expect(outfits.last['reserved_event'], isNull);
      }, client);
    });
  });

  testWidgets('"Başka öner" aynı kartta yeni sayfayı açar', (tester) async {
    _phone(tester);
    final offsets = <String?>[];
    final client = MockClient((req) async {
      if (req.url.path == '/outfits/suggest') {
        final q = req.url.queryParameters;
        if (q['day'] == '1') return _ok([]);
        offsets.add(q['offset']);
        final start = int.parse(q['offset'] ?? '0');
        return _ok([
          if (start < 4)
            for (var i = start; i < start + 2; i++)
              {
                'score': (90 - i) / 100,
                'clothes': [_json(1, 'tshirt'), _json(6, 'jean')],
              },
        ]);
      }
      return _ok(req.url.path == '/planner/days' ? {} : []);
    });
    await _withServer(() async {
      await tester.pumpWidget(_app(const HomeTabScreen()));
      await _settle(tester);
      expect(find.textContaining('%90 uyum'), findsOneWidget);
      for (final percent in [89, 88, 87]) {
        await tester.tap(find.text('Başka öner'));
        await _settle(tester);
        expect(find.textContaining('%$percent uyum'), findsOneWidget);
      }
      await tester.tap(find.text('Başka öner'));
      await _settle(tester);
      expect(find.textContaining('Başka öneri kalmadı'), findsOneWidget);
      expect(find.textContaining('%90 uyum'), findsOneWidget);
      expect(offsets, [null, '2', '4']);
    }, () => client);
  });

  testWidgets('"Yarın" seçilince hava çubuğu yarını gösterir', (tester) async {
    _phone(tester);
    final client = MockClient((req) async {
      if (req.url.path == '/weather/current') {
        return _ok({'temperature_c': 9, 'headline': 'açık, 9°C'});
      }
      if (req.url.path == '/weather/day') {
        return _ok({'temperature_c': 1, 'headline': 'Yarın: karlı, -2–4°C'});
      }
      return _ok([]);
    });
    await _withServer(() async {
      await tester.pumpWidget(_app(const OutfitsScreen()));
      final context = tester.element(find.byType(OutfitsScreen));
      await context.read<WeatherProvider>().select(const CitySuggestion(
          name: 'Ankara', admin1: '', label: 'Ankara',
          latitude: 39.9, longitude: 32.8));
      await _settle(tester);
      expect(find.textContaining('açık, 9°C'), findsOneWidget);
      await tester.tap(find.text('Yarın'));
      await _settle(tester);
      expect(find.textContaining('Yarın: karlı, -2–4°C'), findsOneWidget);
      expect(find.textContaining('açık, 9°C'), findsNothing);
    }, () => client);
  });

  test('haftalık planda yetmeyen günler ayrılır', () {
    Map<String, dynamic> day(int d, String name, List<int>? ids,
            {bool laundry = false}) =>
        {
          'date': '2026-12-$d',
          'weekday': name,
          'slots': [
            {
              'key': '$d',
              'chosen': ids == null ? null : {'item_ids': ids, 'score': 1},
              'laundry_short': laundry,
            },
          ],
        };
    final plan = WeeklyPlan.fromJson({
      'start': '2026-12-25',
      'items': [
        for (var i = 0; i < _wardrobe.length; i++) _json(i + 1, _wardrobe[i]),
      ],
      'days': [
        day(25, 'Cuma', [1, 6, 8]),
        day(26, 'Cumartesi', [3, 6, 8]),
        day(27, 'Pazar', [6, 1, 9]), // yalnız ayakkabı farklı: tekrar
        day(28, 'Pazartesi', [4, 7, 8], laundry: true),
        day(29, 'Salı', null),
      ],
    });
    final s = plan.shortages();
    expect(s.repeated, ['Pazar']);
    expect(s.laundry, ['Pazartesi']);
    expect(s.missing, ['Salı']);
  });
}
