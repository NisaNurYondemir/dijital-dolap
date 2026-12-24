import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/theme/app_theme.dart';
import 'package:dijital_dolap/widgets/delete_account_dialog.dart';

void main() {
  late List<String> tried;
  bool? result;

  Future<void> open(WidgetTester tester) async {
    tried = [];
    result = null;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showDeleteAccountDialog(context, (password) async {
              tried.add(password);
              return password == 'dogru123' ? null : 'Şifre hatalı';
            });
          },
          child: const Text('aç'),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
  }

  testWidgets('şifre boşken istek gitmez, yanlış şifrede pencere açık kalır',
      (tester) async {
    await open(tester);
    await tester.tap(find.text('Kalıcı olarak sil'));
    await tester.pumpAndSettle();
    expect(find.text('Şifre gerekli'), findsOneWidget);
    expect(tried, isEmpty);

    await tester.enterText(find.byType(TextField), 'yanlis');
    await tester.tap(find.text('Kalıcı olarak sil'));
    await tester.pumpAndSettle();
    expect(find.text('Şifre hatalı'), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(find.byType(TextField), 'dogru123');
    await tester.tap(find.text('Kalıcı olarak sil'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('vazgeçince hiçbir şey silinmez', (tester) async {
    await open(tester);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(tried, isEmpty);
  });
}
