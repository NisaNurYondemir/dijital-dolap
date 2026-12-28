// Emülatör denemesinde bulunan hataların testleri.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/calendar.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/weather.dart';
import 'package:dijital_dolap/providers/auth_provider.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/laundry_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/theme_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/providers/week_plan_provider.dart';
import 'package:dijital_dolap/screens/calendar_screen.dart';
import 'package:dijital_dolap/screens/declutter_screen.dart';
import 'package:dijital_dolap/screens/home_screen.dart';
import 'package:dijital_dolap/screens/home_tab_screen.dart';
import 'package:dijital_dolap/widgets/clothing_card.dart';
import 'package:dijital_dolap/widgets/mini_calendar.dart';
import 'package:dijital_dolap/widgets/wardrobe_picker_sheet.dart';

Map<String, dynamic> _json(int id, String category, {bool dirty = false}) => {
      'id': id,
      'user_id': 1,
      'category': category,
      'season': 'tum',
      'is_dirty': dirty,
      'needs_ironing': false,
      'is_ironed': false,
      'created_at': '2026-12-01T10:00:00Z',
    };

ClothingItem _item(int id, String category, {bool dirty = false}) =>
    ClothingItem.fromJson(_json(id, category, dirty: dirty));

http.Response _ok(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Widget _app(Widget home, {double textScale = 1}) => MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => ClothingProvider()),
        ChangeNotifierProvider(create: (_) => OccasionProvider()),
        ChangeNotifierProvider(create: (_) => OutfitProvider()),
        ChangeNotifierProvider(create: (_) => WeatherProvider()),
        ChangeNotifierProvider(create: (_) => CalendarProvider()),
        ChangeNotifierProvider(create: (_) => WeekPlanProvider()),
        ChangeNotifierProvider(create: (_) => WearProvider()),
        ChangeNotifierProvider(create: (_) => LaundryProvider()),
      ],
      child: MaterialApp(
        locale: const Locale('tr'),
        supportedLocales: const [Locale('tr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    );

void _screen(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width * 3, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Map<String, dynamic> _outfit(int id, List<Map<String, dynamic>> clothes,
        {int? eventId, String title = '', DateTime? date}) =>
    <String, dynamic>{
      'id': id,
      'user_id': 1,
      'clothes': clothes,
      'reserved_event': eventId == null
          ? null
          : {
              'id': eventId,
              'title': title,
              'event_date': date!.toUtc().toIso8601String(),
              'message': '$title için ayrıldı',
            },
    };

void main() {
  final now = DateTime.now();
  final noon = DateTime(now.year, now.month, now.day, 12);

  testWidgets('ana sayfa ayrılan kombini, giyim kaydını ve şehri izler',
      (tester) async {
    _screen(tester, 360);
    final top = _json(1, 'tshirt'), bottom = _json(2, 'jean');
    final wears = <Map<String, dynamic>>[];
    final cities = <String?>[];
    ApiClient.instance.httpClient = MockClient((req) async {
      switch (req.url.path) {
        case '/outfits/suggest':
          final q = req.url.queryParameters;
          if (q['day'] == '1' || q['offset'] != null) return _ok([]);
          cities.add(q['city']);
          return _ok([
            {
              'score': wears.isEmpty ? 0.9 : 0.7,
              'clothes': [_json(3, 'gomlek'), bottom],
            },
          ]);
        case '/outfits/reservation-check':
          return _ok({'reserved': false});
        case '/outfits/':
          return _ok([
            _outfit(8, [top, bottom], eventId: 5, title: 'Sunum', date: noon),
          ]);
        case '/wear/':
          if (req.method == 'POST') {
            wears.add({
              'id': 3,
              'user_id': 1,
              'outfit_id': 8,
              'worn_at': noon.toUtc().toIso8601String(),
              // Giyerken eklenen atkı kartı ekranda tutmaz.
              'clothes': [top, bottom, _json(9, 'atki')],
              'extra_ids': [9],
            });
            return _ok(wears.last, 201);
          }
          return _ok(wears);
      }
      return _ok(req.url.path == '/planner/days' ? {} : []);
    });
    await tester.pumpWidget(_app(const HomeTabScreen()));
    await _settle(tester);
    expect(find.textContaining('Sunum için ayrıldı'), findsOneWidget);
    await tester.tap(find.text('Başka öner'));
    await _settle(tester);
    expect(find.textContaining('%90 uyum'), findsOneWidget);
    await tester.tap(find.text('Başka öner')); // başa döner
    await _settle(tester);
    expect(find.textContaining('Sunum için ayrıldı'), findsOneWidget);

    await tester.tap(find.text('Giydim'));
    await _settle(tester);
    // Puan penceresi açılır; geri tuşuyla kapatılır.
    expect(find.text('Bugün nasıldı?'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    // Giyilen kombin karttan kalkar, öneriler yeniden istenir.
    expect(find.textContaining('Sunum için ayrıldı'), findsNothing);
    expect(find.textContaining('%70 uyum'), findsOneWidget);

    final context = tester.element(find.byType(HomeTabScreen));
    await context.read<WeatherProvider>().select(const CitySuggestion(
        name: 'Ankara', admin1: '', label: 'Ankara',
        latitude: 39.9, longitude: 32.8));
    await _settle(tester);
    expect(cities.last, 'Ankara');
  });

  testWidgets('ana sayfa öneri yokken eksik türü söyler', (tester) async {
    _screen(tester, 360);
    ApiClient.instance.httpClient = MockClient((req) async => _ok(
        req.url.path == '/clothes/'
            ? [_json(1, 'tshirt'), _json(2, 'jean', dirty: true)]
            : req.url.path == '/planner/days'
                ? {}
                : []));
    await tester.pumpWidget(_app(const HomeTabScreen()));
    await _settle(tester);
    expect(find.text('Öneri için dolabında temiz bir alt giyim gerekiyor.'),
        findsWidgets);
  });

  testWidgets('başka etkinliğe ayrılmış kombin sorulmadan taşınmaz',
      (tester) async {
    _screen(tester, 360);
    final day = noon.add(const Duration(days: 3));
    final clothes = [_json(1, 'tshirt'), _json(2, 'jean')];
    final outfit = _outfit(8, clothes, eventId: 5, title: 'Düğün', date: day);
    var saves = 0;
    ApiClient.instance.httpClient = MockClient((req) async {
      final path = req.url.path;
      if (path == '/events/') {
        return _ok([
          for (final (id, title) in [(5, 'Düğün'), (6, 'Kahve')])
            {
              'id': id,
              'title': title,
              'kind': 'genel',
              'event_date': day.toUtc().toIso8601String(),
            },
        ]);
      }
      if (path == '/insights/week') {
        return _ok({
          'plans': [
            {'event_id': 6, 'title': 'Kahve', 'days_left': 3, 'item_ids': [1, 2], 'message': ''},
          ],
          'items': [
            {'id': 1, 'category': 'tshirt'},
            {'id': 2, 'category': 'jean'},
          ],
        });
      }
      if (path == '/outfits/' && req.method == 'POST') {
        saves++;
        return _ok(outfit, 201); // aynı parçalar: kayıtlı kombin döner
      }
      if (path == '/outfits/8') {
        outfit['reserved_event'] = {
          'id': 6,
          'title': 'Kahve',
          'event_date': day.toUtc().toIso8601String(),
          'message': 'Kahve için ayrıldı',
        };
        return _ok(outfit);
      }
      if (path == '/outfits/') return _ok([outfit]);
      return _ok(path == '/planner/days' ? {} : []);
    });
    await tester.pumpWidget(_app(const CalendarScreen()));
    await _settle(tester);
    final reserve = find.text('Bunu ayır');
    await tester.scrollUntilVisible(reserve, 200,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(reserve), alignment: 0.4);
    await _settle(tester);
    await tester.tap(reserve);
    await _settle(tester);
    expect(find.textContaining('"Düğün" kombinsiz kalır'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await _settle(tester);
    expect(saves, 0);
    await tester.tap(reserve);
    await _settle(tester);
    await tester.tap(find.text('Buraya taşı'));
    await _settle(tester);
    expect(saves, 1);
    expect((outfit['reserved_event'] as Map)['id'], 6);
  });

  testWidgets('takvim listesi bugünden başlar, güne dokununca o günü gösterir',
      (tester) async {
    _screen(tester, 360);
    // Takvim bu ayı gösterir; ayın ilk ve son gününde komşu gün atlanır.
    final past = now.day > 1 ? noon.subtract(const Duration(days: 1)) : null;
    final last = DateTime(now.year, now.month + 1, 0).day;
    final future = now.day < last ? noon.add(const Duration(days: 1)) : null;
    ApiClient.instance.httpClient = MockClient((req) async {
      if (req.url.path == '/events/') {
        return _ok([
          for (final (id, title, date) in [
            (1, 'Dünkü sınav', past),
            (2, 'Bugünkü ders', noon),
            (3, 'Yarınki düğün', future),
          ])
            if (date != null)
              {
                'id': id,
                'title': title,
                'kind': 'genel',
                'event_date': date.toUtc().toIso8601String(),
              },
        ]);
      }
      return _ok(req.url.path == '/planner/days' ? {} : []);
    });
    await tester.pumpWidget(_app(const CalendarScreen()));
    await _settle(tester);
    // Bütün kartlar kurulsun diye uzun ekran.
    tester.view.physicalSize = const Size(1080, 6000);
    await _settle(tester);

    Finder dayCell(DateTime d) => find.descendant(
        of: find.byType(MiniCalendar), matching: find.text('${d.day}'));
    void upcoming() {
      expect(find.text('Dünkü sınav'), findsNothing);
      expect(find.text('Bugünkü ders'), findsOneWidget);
      expect(find.text('Yarınki düğün'),
          future == null ? findsNothing : findsOneWidget);
      expect(find.text('Yaklaşanları göster'), findsNothing);
    }

    upcoming();
    if (past != null) {
      await tester.tap(dayCell(past));
      await _settle(tester);
      expect(find.text('Dünkü sınav'), findsOneWidget);
      expect(find.text('Bugünkü ders'), findsNothing);
      expect(find.text('Yarınki düğün'), findsNothing);
      await tester.tap(dayCell(past)); // yeniden dokununca liste geri gelir
      await _settle(tester);
      upcoming();
    }
    await tester.tap(dayCell(noon));
    await _settle(tester);
    expect(find.text('Bugünkü ders'), findsOneWidget);
    expect(find.text('Yarınki düğün'), findsNothing);
    await tester.tap(find.text('Yaklaşanları göster'));
    await _settle(tester);
    upcoming();
    final empty = DateTime(now.year, now.month, now.day > 15 ? 5 : 25);
    await tester.tap(dayCell(empty));
    await _settle(tester);
    expect(find.text('Bu günde etkinlik yok.'), findsOneWidget);
  });

  testWidgets('giyilen kombine ikinci pantolon ya da ayakkabı eklenmez',
      (tester) async {
    _screen(tester, 360);
    await tester.pumpWidget(_app(Scaffold(
      body: WardrobePicker(
        title: 'Ekle',
        items: [
          _item(3, 'pantolon'), _item(4, 'bot'), _item(5, 'atki'), //
        ],
        current: [_item(1, 'jean'), _item(2, 'sneaker')],
      ),
    )));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pick-3')));
    await tester.pump();
    expect(find.textContaining('Kombinde zaten Jean var'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-4')));
    await tester.pump();
    expect(find.textContaining('Kombinde zaten Sneaker var'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-5')));
    await tester.pump();
    expect(find.textContaining('Kombinde zaten'), findsNothing);
    expect(find.text('Ekle (1)'), findsOneWidget);
  });

  testWidgets('dolap kartı kirli parçayı işaretler', (tester) async {
    _screen(tester, 360);
    Widget card(bool dirty) => _app(Scaffold(
          body: SizedBox(
            width: 160,
            height: 210,
            child: ClothingCard(item: _item(1, 'jean', dirty: dirty)),
          ),
        ));
    await tester.pumpWidget(card(true));
    expect(find.text('Kirli'), findsOneWidget);
    await tester.pumpWidget(card(false));
    expect(find.text('Kirli'), findsNothing);
  });

  testWidgets('tarih seçici Türkçe ve hafta pazartesiden başlar',
      (tester) async {
    _screen(tester, 360);
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showDatePicker(
          context: context,
          initialDate: DateTime(2026, 12, 25),
          firstDate: DateTime(2026),
          lastDate: DateTime(2027),
        ),
        child: const Text('aç'),
      ),
    )));
    await tester.tap(find.text('aç'));
    await _settle(tester);
    expect(find.text('Aralık 2026'), findsOneWidget);
    expect(find.text('İptal'), findsOneWidget);
    // 21 Aralık 2026 pazartesi, 27 Aralık pazar.
    expect(tester.getCenter(find.text('21')).dx,
        lessThan(tester.getCenter(find.text('27')).dx));
  });

  testWidgets('sekme adları dar ekranda ve büyük yazıda bölünmez',
      (tester) async {
    // Test yazı tipinin harfleri gerçeğinden geniş; telefondakiyle ölçülür.
    final root = Platform.environment['FLUTTER_ROOT'];
    final font = File('$root/bin/cache/artifacts/material_fonts/Roboto-Medium.ttf');
    final data = ByteData.sublistView(font.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future.value(data))).load();
    _screen(tester, 360);
    ApiClient.instance.httpClient = MockClient((req) async =>
        _ok(req.url.path == '/planner/days' ? {} : []));
    await tester.pumpWidget(_app(const HomeScreen(), textScale: 1.3));
    await _settle(tester);
    final bar = find.byType(NavigationBar);
    final height = tester
        .getSize(find.descendant(of: bar, matching: find.text('Profil')))
        .height;
    for (final label in ['Ana Sayfa', 'Dolabım', 'Kombinler', 'Takvim']) {
      expect(
        tester.getSize(find.descendant(of: bar, matching: find.text(label))).height,
        height,
        reason: label,
      );
    }
  });

  testWidgets('planlı günün rakamı şeridin ortasında', (tester) async {
    _screen(tester, 360);
    final day = DateTime(2026, 12, 16);
    await tester.pumpWidget(_app(Scaffold(
      body: MiniCalendar(
        eventDates: {day},
        plannedDates: {day},
        initialDate: DateTime(2026, 12, 25),
      ),
    )));
    await tester.pump();
    final strip = tester.getCenter(find.byKey(const ValueKey('planned-16')));
    final number = tester.getCenter(find.text('16'));
    expect(number.dx, closeTo(strip.dx, 1));
    expect(number.dy, closeTo(strip.dy, 1));
  });

  testWidgets('elden çıkarmadan önce silinecek kombinler söylenir',
      (tester) async {
    _screen(tester, 360);
    var removed = 0;
    ApiClient.instance.httpClient = MockClient((req) async {
      if (req.method == 'POST') removed++;
      return _ok({
        'candidates': [
          {'id': 1, 'category': 'etek', 'days': 200, 'wear_count': 0, 'reasons': ['Hiç giyilmedi']},
        ],
      });
    });
    await tester.pumpWidget(_app(const DeclutterScreen()));
    await _settle(tester);
    await tester.tap(find.text('Elden çıkar').first);
    await _settle(tester);
    expect(find.textContaining('kayıtlı kombinler de silinecek'), findsOneWidget);
    expect(removed, 0);
  });

  test('sunucudan gelen etkinlik tarihi telefonun saatine çevrilir', () {
    final event = CalendarEvent.fromJson({
      'id': 1,
      'title': 'Kahve',
      'kind': 'genel',
      'event_date': '2027-01-02T01:00:00+03:00',
    });
    expect(event.eventDate.isUtc, isFalse);
    expect(event.eventDate.toUtc(), DateTime.utc(2027, 1, 1, 22));
  });
}
