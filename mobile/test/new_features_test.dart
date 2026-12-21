import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/models/dashboard.dart';
import 'package:dijital_dolap/models/declutter.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/packing.dart';
import 'package:dijital_dolap/services/morning_notifier.dart';
import 'package:dijital_dolap/utils/hsl_color.dart';

void main() {
  test('dolap özeti yeni alanları okur', () {
    final d = WardrobeDashboard.fromJson({
      'totals': {'items': 3},
      'colors': [
        {'name': 'Siyah', 'count': 2, 'share': 0.667, 'color': 'hsl(0,0%,10%)'},
      ],
      'long_unworn': [
        {'id': 4, 'category': 'kazak', 'days': 120, 'never_worn': false,
         'message': '4 aydır giymedin'},
      ],
      'least_worn': [
        {'id': 5, 'category': 'jean', 'wear_count': 1},
      ],
      'active_share_90': 0.4,
    });
    expect(d.colors.single.name, 'Siyah');
    expect(d.longUnworn.single.message, '4 aydır giymedin');
    expect(d.leastWorn.single.wearCount, 1);
    expect(d.activeShare90, 0.4);
  });

  test('eski sunucu yanıtında yeni alanlar boş kalır', () {
    final d = WardrobeDashboard.fromJson({'totals': <String, dynamic>{}});
    expect(d.colors, isEmpty);
    expect(d.activeShare90, isNull);
  });

  test('hsl metni renge çevrilir', () {
    final c = colorFromHsl('hsl(0,100%,50%)');
    expect((c.r * 255).round(), 255);
    expect(colorFromHsl('bozuk', fallback: Colors.black), Colors.black);
  });

  test('öneride beğeni bayrağı okunur', () {
    final o = Outfit.fromSuggestion({'clothes': [], 'liked': true});
    expect(o.liked, isTrue);
    expect(Outfit.fromSuggestion({'clothes': []}).liked, isFalse);
  });

  test('bağış verisi ve valiz planı okunur', () {
    final d = DeclutterData.fromJson({
      'candidates': [
        {'id': 1, 'category': 'tshirt', 'reasons': ['7 aydır giymedin']},
      ],
      'removed': {'counts': {'bagis': 2}, 'total': 2, 'message': 'x'},
    });
    expect(d.candidates.single.reasons.single, '7 aydır giymedin');
    expect(d.removed.counts['bagis'], 2);

    final p = PackingPlan.fromJson({
      'city': 'İstanbul',
      'days': 2,
      'start_date': '2026-12-20',
      'end_date': '2026-12-21',
      'summary': '2 gün için 0 parça',
      'items': [],
      'groups': [{'key': 'ust', 'label': 'üst', 'count': 2}],
      'day_plans': [
        {'date': '2026-12-20', 'weather': 'karlı, 0–4°C', 'item_ids': [3]},
      ],
      'extras': ['Şemsiye'],
    });
    expect(p.dayPlans.single.itemIds, [3]);
    expect(p.groups.single.count, 2);
    expect(p.itemById(3), isNull);
  });

  test('sabah alarmı bir sonraki saate kurulur', () {
    final morning = DateTime(2026, 12, 16, 6, 0);
    expect(MorningNotifier.nextRun(morning, 7, 30), DateTime(2026, 12, 16, 7, 30));
    final later = DateTime(2026, 12, 16, 9, 0);
    expect(MorningNotifier.nextRun(later, 7, 30), DateTime(2026, 12, 17, 7, 30));
  });
}
