import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/screens/calendar_screen.dart';

void main() {
  test('Etkinliğe kalan gün metni: bugün, yarın, N gün sonra', () {
    expect(daysLeftText(0), 'Bugün');
    expect(daysLeftText(-1), 'Bugün');
    expect(daysLeftText(1), 'Yarın');
    expect(daysLeftText(4), '4 gün sonra');
  });
}
