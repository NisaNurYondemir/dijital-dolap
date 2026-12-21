import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/screens/calendar_screen.dart';

void main() {
  test('Etkinliğe kalan gün metni: bugün, yarın, N gün sonra', () {
    expect(daysLeftText(0), 'Bugün');
    expect(daysLeftText(-1), 'Dün');
    expect(daysLeftText(-4), '4 gün önce');
    expect(daysLeftText(1), 'Yarın');
    expect(daysLeftText(4), '4 gün sonra');
  });

  test('Kalan gün saate değil takvim gününe bakar', () {
    final now = DateTime(2026, 12, 21, 22, 0);
    expect(daysUntil(DateTime(2026, 12, 22, 9, 0), now: now), 1);
    expect(daysUntil(DateTime(2026, 12, 21), now: now), 0);
    expect(daysUntil(DateTime(2026, 12, 17), now: now), -4);
  });
}
