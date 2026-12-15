import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/widgets/category_filter.dart';

void main() {
  testWidgets('ana kategori seçilince yalnızca onun alt türleri görünür',
      (tester) async {
    var value = const CategoryFilterValue();
    const cats = ['tshirt', 'tshirt', 'gomlek', 'jean', 'sapka', 'canta'];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => CategoryFilter(
            categories: cats,
            value: value,
            onChanged: (v) => setState(() => value = v),
          ),
        ),
      ),
    ));

    expect(find.text('Üst giyim'), findsOneWidget);
    expect(find.text('Aksesuar'), findsOneWidget);
    expect(find.text('Şapka (1)'), findsNothing);

    await tester.tap(find.text('Aksesuar'));
    await tester.pump();
    expect(value.main, 'aksesuar');
    expect(find.text('Şapka (1)'), findsOneWidget);
    expect(find.text('Tişört (2)'), findsNothing);

    await tester.tap(find.text('Şapka (1)'));
    await tester.pump();
    expect(value.sub, 'sapka');
    expect(value.matches('sapka'), isTrue);
    expect(value.matches('canta'), isFalse);
  });

  test('silinen kategoride kalan seçim üst seviyeye iner', () {
    const v = CategoryFilterValue(main: 'aksesuar', sub: 'sapka');
    expect(v.normalize(['canta']).sub, isNull);
    expect(v.normalize(['canta']).main, 'aksesuar');
    expect(v.normalize(['tshirt']).main, isNull);
  });
}
