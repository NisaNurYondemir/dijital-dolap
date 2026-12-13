import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/theme/wood_background.dart';
import 'package:dijital_dolap/widgets/thinking_bear.dart';
import 'package:dijital_dolap/widgets/wardrobe_doors.dart';

void main() {
  testWidgets('Düşünen ayıcık döngü boyunca hatasız çizilir', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: ThinkingBear(size: 160))),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(tester.takeException(), isNull);
    final size = tester.getSize(find.byType(ThinkingBear));
    expect(size.width, 160);
  });

  testWidgets('Dolap kapakları açıkken hiçbir şey çizmez', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: WardrobeDoors(closed: 0)),
    );
    expect(find.byType(CustomPaint).evaluate().where((e) {
      final p = (e.widget as CustomPaint).painter;
      return p is WardrobeDoorPainter;
    }), isEmpty);

    await tester.pumpWidget(
      const MaterialApp(home: WardrobeDoors(closed: 1, center: Text('logo'))),
    );
    expect(find.text('logo'), findsOneWidget);
  });

  testWidgets('Sayfalar ahşap desenli zeminle açılır', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(
        pageTransitionsTheme: const PageTransitionsTheme(builders: {
          TargetPlatform.android: WoodPageTransitionsBuilder(),
        }),
      ),
      home: const Scaffold(body: Text('sayfa')),
    ));
    expect(find.byType(WoodBackground), findsOneWidget);
  });
}
