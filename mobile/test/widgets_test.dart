import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/providers/auth_provider.dart';
import 'package:dijital_dolap/screens/calendar_screen.dart';
import 'package:dijital_dolap/screens/login_screen.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('Fotoğrafsız kıyafet yer tutucu simgeyle gösterilir',
      (tester) async {
    final item = ClothingItem(
      id: 1,
      userId: 1,
      category: 'tshirt',
      season: 'tum',
      isDirty: false,
      needsIroning: false,
      isIroned: false,
      createdAt: DateTime(2026, 12, 8),
    );
    await tester.pumpWidget(wrap(ClothingThumb(item: item)));
    expect(find.byIcon(Icons.checkroom), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('Hafta planında fotoğrafsız parça kategori simgesi alır',
      (tester) async {
    await tester.pumpWidget(wrap(const Row(children: [
      SizedBox(width: 40, height: 40, child: PlanCategoryIcon(category: 'jean')),
      SizedBox(width: 40, height: 40, child: PlanCategoryIcon(category: 'bot')),
      SizedBox(width: 40, height: 40, child: PlanCategoryIcon(category: '???')),
    ])));
    expect(find.byIcon(mainCategoryIcon('alt')), findsOneWidget);
    expect(find.byIcon(mainCategoryIcon('ayakkabi')), findsOneWidget);
    expect(find.byIcon(Icons.help_outline), findsOneWidget);
    expect(find.byType(Tooltip), findsNWidgets(3));
  });

  group('Giriş ekranı', () {
    Future<void> pumpLogin(WidgetTester tester) async {
      await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: const MaterialApp(home: LoginScreen()),
      ));
    }

    testWidgets('boş form gönderilince uyarılar çıkar', (tester) async {
      await pumpLogin(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Giriş yap'));
      await tester.pump();
      expect(find.text('E-posta gerekli'), findsOneWidget);
      expect(find.text('Şifre gerekli'), findsOneWidget);
    });

    testWidgets('hatalı e-posta ve kısa şifre reddedilir', (tester) async {
      await pumpLogin(tester);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'abc');
      await tester.enterText(fields.at(1), '123');
      await tester.tap(find.widgetWithText(FilledButton, 'Giriş yap'));
      await tester.pump();
      expect(find.text('Geçerli bir e-posta gir'), findsOneWidget);
      expect(find.text('En az 6 karakter'), findsOneWidget);
    });

    testWidgets('kayıt moduna geçince kullanıcı adı alanı açılır',
        (tester) async {
      await pumpLogin(tester);
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tester.tap(find.text('Hesabın yok mu? Kayıt ol'));
      await tester.pump();
      expect(find.byType(TextFormField), findsNWidgets(3));
      expect(find.widgetWithText(FilledButton, 'Kayıt ol'), findsOneWidget);
    });
  });
}
