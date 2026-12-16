import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:dijital_dolap/data/planner_repository.dart';
import 'package:dijital_dolap/models/weekly_plan.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/screens/weekly_planner_screen.dart';
import 'package:dijital_dolap/widgets/mini_calendar.dart';

Map<String, dynamic> _item(int id, String category) => {
      'id': id,
      'user_id': 1,
      'category': category,
      'season': 'tum',
      'is_dirty': false,
      'needs_ironing': false,
      'is_ironed': false,
      'created_at': '2026-12-01T10:00:00Z',
    };

Map<String, dynamic> _planJson(DateTime start) => {
      'start': isoDate(start),
      'label': '15–21 Aralık',
      'has_forecast': true,
      'days': [
        for (var i = 0; i < 7; i++)
          {
            'date': isoDate(start.add(Duration(days: i))),
            'weekday': 'Gün$i',
            'weather_headline': i == 0 ? 'karlı, -2–4°C' : null,
            'slots': [
              {
                'key': '${isoDate(start.add(Duration(days: i)))}#0',
                'title': i == 0 ? 'Okul + Arkadaş' : 'Günlük',
                'combined': i == 0,
                'events': i == 0
                    ? [
                        {'title': 'Okul', 'occasion_group_id': 1},
                        {'title': 'Arkadaş', 'occasion_group_id': 2},
                      ]
                    : [],
                'chosen': {
                  'item_ids': [1, 2],
                  'score': 0.91,
                  'reasons': ['Okul ve Arkadaş için tek kombin'],
                },
                'alternatives': [
                  {
                    'item_ids': [3, 2],
                    'score': 0.8,
                    'reasons': ['Renk uyumu iyi'],
                  },
                ],
              },
            ],
          },
      ],
      'bonus': {
        'item_id': 4,
        'never_worn': true,
        'days_since': null,
        'slot_key': '${isoDate(start)}#0',
        'slot_title': 'Okul + Arkadaş',
        'message': 'Hiç giymediğin bordo elbise için bir önerim var',
        'option': {
          'item_ids': [4],
          'score': 0.77,
          'reasons': ['Hiç giyilmemiş parça'],
        },
      },
      'items': [
        _item(1, 'kazak'),
        _item(2, 'jean'),
        _item(3, 'gomlek'),
        _item(4, 'elbise'),
      ],
    };

/// Yeniden planlama cevabı: kilitli seçimler korunur, 3. gün "kirli
/// kalacak parça" yüzünden güncellenmiş gelir.
Map<String, dynamic> _replannedJson(
  DateTime start,
  List<Map<String, dynamic>> locked,
) {
  final json = _planJson(start);
  final byKey = {for (final l in locked) l['key']: l['item_ids'] as List<int>};
  final days = json['days'] as List;
  for (var i = 0; i < days.length; i++) {
    final slots = (days[i] as Map)['slots'] as List;
    final slot = slots.first as Map<String, dynamic>;
    final chosen = i == 2 ? [3, 2] : (byKey[slot['key']] ?? [1, 2]);
    slot['chosen'] = {'item_ids': chosen, 'score': 0.9, 'reasons': []};
    slot['alternatives'] = [
      for (final ids in [
        [1, 2],
        [3, 2],
      ])
        if (ids.join(',') != chosen.join(','))
          {'item_ids': ids, 'score': 0.8, 'reasons': []},
    ];
    slot['updated'] = i == 2;
  }
  return json;
}

class _FakeRepo extends PlannerRepository {
  List<PlanDayInput>? sentDays;
  List<Map<String, dynamic>>? sentLocked;

  @override
  Future<WeekState> getWeek(DateTime start) async => WeekState.fromJson({
        'start': isoDate(start),
        'label': 'Bu hafta',
        'reserved': false,
        'items': [],
        'days': [
          for (var i = 0; i < 7; i++)
            {
              'date': isoDate(start.add(Duration(days: i))),
              'weekday': 'Gün$i',
              'single_outfit': true,
              'events': i == 0
                  ? [
                      {'title': 'Okul', 'occasion_group_id': 1},
                      {'title': 'Arkadaş', 'occasion_group_id': 2},
                    ]
                  : [],
              'reserved': [],
            },
        ],
      });

  @override
  Future<WeeklyPlan> plan(
    DateTime start,
    List<PlanDayInput> days, {
    double? latitude,
    double? longitude,
    List<Map<String, dynamic>>? locked,
  }) async {
    sentDays = days;
    if (locked != null) {
      sentLocked = locked;
      return WeeklyPlan.fromJson(_replannedJson(start, locked));
    }
    return WeeklyPlan.fromJson(_planJson(start));
  }
}

void main() {
  test('Alternatif seçilince önceki kombin alternatiflere döner', () {
    final plan = WeeklyPlan.fromJson(_planJson(DateTime(2026, 12, 15)));
    final slot = plan.days.first.slots.first;
    final alt = slot.alternatives.first;
    slot.choose(alt);
    expect(slot.chosen!.itemIds, [3, 2]);
    expect(slot.alternatives.first.itemIds, [1, 2]);

    final body = plan.reserveJson();
    final slots = body['slots'] as List;
    expect(slots.length, 7);
    expect((slots.first as Map)['item_ids'], [3, 2]);
    expect((slots.first as Map)['single_outfit'], true);
    expect(body['start'], '2026-12-15');
  });

  test('Planlı günler ve yaklaşan hafta okunur', () {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final planned = PlannedDays.fromJson({
      'days': [isoDate(today), isoDate(today.add(const Duration(days: 1)))],
      'weeks': [
        {'start': '2020-01-01', 'end': '2020-01-07'},
        {
          'start': isoDate(today),
          'end': isoDate(today.add(const Duration(days: 6))),
        },
      ],
    });
    expect(planned.days.contains(today), isTrue);
    expect(planned.upcoming!.$1, today);
  });

  testWidgets('Takvimde planlı günler altın şeritle gösterilir', (tester) async {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, 10);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MiniCalendar(
          eventDates: const {},
          initialDate: day,
          plannedDates: {day, day.add(const Duration(days: 1))},
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('planned-10')), findsOneWidget);
    expect(find.byKey(const ValueKey('planned-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('planned-12')), findsNothing);
  });

  testWidgets('Plan oluşturulur, alternatif ve +1 öneri seçilebilir',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => OccasionProvider()),
        ChangeNotifierProvider(create: (_) => WeatherProvider()),
        ChangeNotifierProvider(create: (_) => CalendarProvider()),
      ],
      child: MaterialApp(home: WeeklyPlannerScreen(repository: repo)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Takvimdeki etkinlikler ön dolduruldu; iki etkinlik -> tek kombin seçeneği.
    expect(find.text('Okul'), findsOneWidget);
    expect(find.text('Tek kombin'), findsOneWidget);
    await tester.tap(find.text('Tek kombin'));
    await tester.pump();
    expect(find.text('Her etkinlik için ayrı kombin'), findsOneWidget);

    await tester.tap(find.text('Haftamı planla'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.sentDays!.first.singleOutfit, isFalse);
    expect(find.text('15–21 Aralık'), findsOneWidget);
    expect(find.text('Haftayı ayır'), findsOneWidget);

    // +1 öneri planın ilgili gününe eklenir.
    await tester.scrollUntilVisible(find.text('Planıma ekle'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Hiç giymediğin bordo elbise'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pump();
    await tester.tap(find.text('Planıma ekle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Seçim değişince mevcut seçimler kilitlenip yeniden planlanır.
    expect(repo.sentLocked, isNotNull);
    expect(repo.sentLocked!.first['item_ids'], [4]);
    expect(find.textContaining('Kirli kalacak parça yüzünden güncellendi'),
        findsOneWidget);
    await tester.scrollUntilVisible(find.text('Alternatifleri gör (2)'), -300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Alternatifleri gör (2)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Güncellendi'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Güncellendi'), findsOneWidget);
  });

  test('Ayrılmış (sabit) yuva kilitlenmez ve yeniden ayrılmaz', () {
    final json = _planJson(DateTime(2026, 12, 15));
    final first = ((json['days'] as List).first as Map)['slots'] as List;
    (first.first as Map)['fixed'] = true;
    (first.first as Map)['reserved_outfit_id'] = 9;
    final plan = WeeklyPlan.fromJson(json);
    expect(plan.days.first.slots.first.fixed, isTrue);
    expect(plan.lockedJson().length, 6);
    expect((plan.reserveJson()['slots'] as List).length, 6);
  });
}
