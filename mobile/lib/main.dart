import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/material.dart';
import 'package:dijital_dolap/services/morning_notifier.dart';
import 'package:dijital_dolap/services/system_bars.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/providers/auth_provider.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/dashboard_provider.dart';
import 'package:dijital_dolap/providers/laundry_provider.dart';
import 'package:dijital_dolap/providers/week_plan_provider.dart';
import 'package:dijital_dolap/providers/style_profile_provider.dart';
import 'package:dijital_dolap/screens/home_screen.dart';
import 'package:dijital_dolap/screens/login_screen.dart';
import 'package:dijital_dolap/screens/onboarding_screen.dart';
import 'package:dijital_dolap/theme/app_theme.dart';
import 'package:dijital_dolap/widgets/wardrobe_doors.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Sabah bildirimi (yalnızca Android): alarm ve bildirim eklentileri.
  MorningNotifier.init();
  // Android: alttaki gezinme çubuğu gizlenir (alttan kaydırınca geri gelir).
  SystemBars.hideNavigationBar();
  // Web'de otomatik erişilebilirlik desteği: ekran okuyuculara semantik ağaç
  // sunulur. Diğer platformlarda etkisizdir (ağaç zaten mevcut).
  if (kIsWeb) {
    SemanticsBinding.instance.ensureSemantics();
  }
  runApp(const DijitalDolapApp());
}

class DijitalDolapApp extends StatefulWidget {
  const DijitalDolapApp({super.key});

  @override
  State<DijitalDolapApp> createState() => _DijitalDolapAppState();
}

class _DijitalDolapAppState extends State<DijitalDolapApp> {
  late final AuthProvider _auth;
  late final ClothingProvider _clothing;
  late final OutfitProvider _outfits;
  late final WearProvider _wear;
  late final OccasionProvider _occasions;
  late final WeatherProvider _weather;
  late final CalendarProvider _calendar;
  late final DashboardProvider _dashboard;
  late final LaundryProvider _laundry;
  late final WeekPlanProvider _weekPlan;
  late final StyleProfileProvider _style;

  @override
  void initState() {
    super.initState();
    _auth = AuthProvider();
    _clothing = ClothingProvider();
    _outfits = OutfitProvider();
    _wear = WearProvider();
    _occasions = OccasionProvider();
    _weather = WeatherProvider();
    _calendar = CalendarProvider();
    _dashboard = DashboardProvider();
    _laundry = LaundryProvider();
    _weekPlan = WeekPlanProvider();
    _style = StyleProfileProvider();

    // Token süresi dolunca (401) oturumu ve önceki hesabın verisini temizle.
    ApiClient.instance.onUnauthorized = _handleUnauthorized;
    _auth.bootstrap();
  }

  void _handleUnauthorized() {
    if (_auth.status != AuthStatus.authenticated) return;
    _clothing.clear();
    _outfits.clear();
    _wear.clear();
    _occasions.clear();
    _weather.clearCity();
    _calendar.clear();
    _dashboard.clear();
    _laundry.clear();
    _weekPlan.clear();
    _style.clear();
    _auth.logout();
  }

  @override
  void dispose() {
    ApiClient.instance.onUnauthorized = null;
    _auth.dispose();
    _clothing.dispose();
    _outfits.dispose();
    _wear.dispose();
    _occasions.dispose();
    _weather.dispose();
    _calendar.dispose();
    _dashboard.dispose();
    _laundry.dispose();
    _weekPlan.dispose();
    _style.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _auth),
        ChangeNotifierProvider.value(value: _clothing),
        ChangeNotifierProvider.value(value: _outfits),
        ChangeNotifierProvider.value(value: _wear),
        ChangeNotifierProvider.value(value: _occasions),
        ChangeNotifierProvider.value(value: _weather),
        ChangeNotifierProvider.value(value: _calendar),
        ChangeNotifierProvider.value(value: _dashboard),
        ChangeNotifierProvider.value(value: _laundry),
        ChangeNotifierProvider.value(value: _weekPlan),
        ChangeNotifierProvider.value(value: _style),
      ],
      child: MaterialApp(
        title: 'Dijital Dolap',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        // İçerik hiçbir zaman sistem gezinme çubuğunun altında kalmaz.
        builder: (context, child) => BottomSafeArea(
          color: AppColors.chalk,
          child: child ?? const SizedBox.shrink(),
        ),
        home: const _RootGate(),
      ),
    );
  }
}

/// Oturum durumuna göre giriş ya da ana ekranı gösterir.
///
/// Uygulama açılırken ekran kapalı bir dolap kapağıyla başlar (yükleme
/// ekranı); oturum durumu belli olunca kapaklar açılır. Giriş ve çıkışta
/// kapaklar önce kapanır, ekran değişir, sonra yeniden açılır.
class _RootGate extends StatefulWidget {
  const _RootGate();

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate>
    with SingleTickerProviderStateMixin {
  /// 1 = kapaklar kapalı, 0 = açık.
  late final AnimationController _doors = AnimationController(
    vsync: this,
    value: 1,
  );

  /// Açılış ekranının en az bu kadar görünmesi (kapak animasyonu fark edilsin).
  final Future<void> _minSplash = Future<void>.delayed(
    const Duration(milliseconds: 1100),
  );

  AuthStatus? _shown;
  bool _syncing = false;

  @override
  void dispose() {
    _doors.dispose();
    super.dispose();
  }

  Future<void> _sync() async {
    if (_syncing) return;
    _syncing = true;
    try {
      while (true) {
        if (!mounted) return;
        final target = context.read<AuthProvider>().status;
        if (target == _shown || target == AuthStatus.unknown) break;
        if (_shown == null) {
          await _minSplash;
        } else {
          await _doors.animateTo(
            1,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeInCubic,
          );
        }
        if (!mounted) return;
        final next = context.read<AuthProvider>().status;
        setState(() => _shown = next);
        await _doors.animateTo(
          0,
          duration: const Duration(milliseconds: 1100),
          curve: Curves.easeInOutCubic,
        );
      }
    } on TickerCanceled {
      // Widget kapatıldı; yapacak bir şey yok.
    } finally {
      _syncing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = context.watch<AuthProvider>().status;
    if (status != _shown && status != AuthStatus.unknown) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    }

    // Yeni kayıt: ana ekrandan önce tanıtım akışı (tarz, tesettür,
    // istenmeyen parçalar, kirlenme ayarı...). Atlanabilir.
    final onboarding = context.select<AuthProvider, bool>(
      (a) => a.needsOnboarding,
    );
    final Widget page = switch (_shown) {
      AuthStatus.authenticated when onboarding => const OnboardingScreen(),
      AuthStatus.authenticated => const HomeScreen(),
      AuthStatus.unauthenticated => const LoginScreen(),
      _ => const SizedBox.expand(),
    };

    return Stack(
      fit: StackFit.expand,
      children: [
        page,
        AnimatedBuilder(
          animation: _doors,
          builder: (context, _) {
            final v = _doors.value;
            if (v <= 0) return const SizedBox.shrink();
            // Kapaklar hareket ederken alttaki ekrana dokunulamasın.
            return AbsorbPointer(
              child: WardrobeDoors(
                closed: v,
                center: _shown == null ? const _SplashBadge() : null,
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Kapalı kapakların ortasındaki logo ve uygulama adı.
class _SplashBadge extends StatelessWidget {
  const _SplashBadge();

  @override
  Widget build(BuildContext context) {
    // Kapaklar Scaffold dışında çiziliyor: Material olmadan Flutter yazının
    // altına sarı çift çizgi (hata işareti) çizer.
    return Material(
      type: MaterialType.transparency,
      child: _content(),
    );
  }

  Widget _content() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: const BoxDecoration(
            color: AppColors.chalk,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Color(0x554A3426),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipOval(
            child: Image.asset('assets/logo/logo.png', width: 104, height: 104),
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.chalk,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Text(
            'Dijital Dolap',
            style: TextStyle(
              color: AppColors.ink,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
        ),
      ],
    );
  }
}
