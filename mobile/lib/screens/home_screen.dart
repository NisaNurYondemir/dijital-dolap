import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/app_refresh.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/laundry_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/providers/week_plan_provider.dart';
import 'package:dijital_dolap/screens/calendar_screen.dart';
import 'package:dijital_dolap/screens/home_tab_screen.dart';
import 'package:dijital_dolap/screens/outfits_screen.dart';
import 'package:dijital_dolap/screens/profile_screen.dart';
import 'package:dijital_dolap/screens/wardrobe_screen.dart';
import 'package:dijital_dolap/screens/wear_history_screen.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _index = 0;

  /// Her sekmenin en son hangi değişiklik sayacında yenilendiği.
  final List<int> _seen = List<int>.filled(6, 0);
  Timer? _refreshTimer;

  late final List<Widget> _pages = [
    const HomeTabScreen(),
    const WardrobeScreen(),
    const OutfitsScreen(),
    const WearHistoryScreen(),
    const CalendarScreen(),
    const ProfileScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _seen.fillRange(0, _seen.length, AppRefresh.changes.value);
    WidgetsBinding.instance.addObserver(this);
    AppRefresh.changes.addListener(_onDataChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<OccasionProvider>().load();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    AppRefresh.changes.removeListener(_onDataChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Uygulamaya geri dönülünce (ör. başka cihazdan değişiklik) yenile.
    if (state == AppLifecycleState.resumed) {
      AppRefresh.bump();
      AppRefresh.suggestions.value++;
    }
  }

  /// Açık sekmedeyken veri değişti: o sekmenin listelerini sessizce yenile.
  void _onDataChanged() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _refreshIfStale(_index, suggestions: false);
    });
  }

  void _refreshIfStale(int tab, {required bool suggestions}) {
    final now = AppRefresh.changes.value;
    if (_seen[tab] == now) return;
    _seen[tab] = now;
    switch (tab) {
      case 0: // Ana sayfa
        context.read<CalendarProvider>().loadAll();
        context.read<ClothingProvider>().loadAll();
        context.read<WearProvider>().load();
        context.read<OutfitProvider>().loadAll(); // bugüne ayrılan kombin
      case 1: // Dolabım
        context.read<ClothingProvider>().loadAll();
        context.read<LaundryProvider>().load();
      case 2: // Kombinler
        context.read<OutfitProvider>().loadAll();
      case 3: // Geçmiş
        context.read<WearProvider>().load();
      case 4: // Takvim
        final city = context.read<WeatherProvider>().city;
        context.read<CalendarProvider>().loadAll();
        context.read<OutfitProvider>().loadAll(); // ayrılan kombinler
        context.read<WeekPlanProvider>().load(
              latitude: city?.latitude,
              longitude: city?.longitude,
            );
      case 5: // Profil
        context.read<ClothingProvider>().loadAll();
    }
    if (suggestions && (tab == 0 || tab == 2)) {
      AppRefresh.suggestions.value++;
    }
  }

  void _goTo(int i) {
    final next = i.clamp(0, _pages.length - 1);
    setState(() => _index = next);
    // Sekmeye geçince, o sekme açılalı beri veri değiştiyse yenile.
    _refreshIfStale(next, suggestions: true);
  }

  @override
  Widget build(BuildContext context) {
    // Sayfa yüklendiği anda yaklaşan olay uyarılarını sor.
    final calendar = context.watch<CalendarProvider>();
    final urgent = calendar.pendingInsights.isEmpty
        ? null
        : calendar.pendingInsights.first;

    return Scaffold(
      body: Column(
        children: [
          if (urgent != null)
            Material(
              color: context.colors.dangerSurface,
              child: InkWell(
                onTap: () => _goTo(4),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.event_busy_outlined,
                      color: context.colors.danger, size: 22),
                  title: Text(
                    urgent.message,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: context.colors.danger),
                  ),
                  trailing: Icon(Icons.chevron_right,
                      color: context.colors.slate),
                ),
              ),
            ),
          Expanded(
            child: IndexedStack(index: _index, children: _pages),
          ),
        ],
      ),
      // Altı sekme adı büyük yazı ayarında bölünmesin.
      bottomNavigationBar: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1,
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _goTo,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Ana Sayfa',
            ),
            NavigationDestination(
              icon: Icon(Icons.checkroom_outlined),
              selectedIcon: Icon(Icons.checkroom),
              label: 'Dolabım',
            ),
            NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: Icon(Icons.auto_awesome),
              label: 'Kombinler',
            ),
            NavigationDestination(
              icon: Icon(Icons.history_outlined),
              selectedIcon: Icon(Icons.history),
              label: 'Geçmiş',
            ),
            NavigationDestination(
              icon: Icon(Icons.event_outlined),
              selectedIcon: Icon(Icons.event),
              label: 'Takvim',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profil',
            ),
          ],
        ),
      ),
    );
  }
}
