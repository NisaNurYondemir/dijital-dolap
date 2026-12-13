import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/providers/auth_provider.dart';
import 'package:dijital_dolap/screens/forgot_password_screen.dart';
import 'package:dijital_dolap/screens/login_screen.dart';
import 'package:dijital_dolap/screens/verify_email_screen.dart';

Widget withAuth(Widget child) => ChangeNotifierProvider(
      create: (_) => AuthProvider(),
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('Giriş ekranında "Şifremi unuttum" var, kayıtta yok',
      (tester) async {
    await tester.pumpWidget(withAuth(const LoginScreen()));
    expect(find.text('Şifremi unuttum'), findsOneWidget);
    await tester.tap(find.text('Hesabın yok mu? Kayıt ol'));
    await tester.pump();
    expect(find.text('Şifremi unuttum'), findsNothing);
  });

  testWidgets('Şifremi unuttum ilk adımda yalnızca e-posta ister',
      (tester) async {
    await tester.pumpWidget(withAuth(
      const ForgotPasswordScreen(initialEmail: 'a@b.com'),
    ));
    expect(find.text('a@b.com'), findsOneWidget);
    expect(find.text('Kod gönder'), findsOneWidget);
    expect(find.text('Maildeki kod'), findsNothing);
  });

  testWidgets('Doğrulama ekranı adresi gösterir ve 6 haneden kısa kodu reddeder',
      (tester) async {
    await tester.pumpWidget(withAuth(
      const VerifyEmailScreen(email: 'ayse@ornek.com'),
    ));
    expect(find.textContaining('ayse@ornek.com'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '12a3');
    await tester.tap(find.text('Doğrula ve giriş yap'));
    await tester.pump();
    expect(find.text('Kod 6 haneli olmalı'), findsOneWidget);
  });
}
