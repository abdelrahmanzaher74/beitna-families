import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'family.dart';
import 'house.dart';
import 'notifs.dart';
import 'store.dart';
import 'today.dart';
import 'together.dart';
import 'ui.dart';
import 'welcome.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Store(await SharedPreferences.getInstance());
  runApp(BeitnaApp(store));
  try {
    await setupNotifications();
  } catch (e) {
    debugPrint('notifications: $e');
  }
  if (store.token != null) store.start();
}

class BeitnaApp extends StatefulWidget {
  const BeitnaApp(this.s, {super.key});
  final Store s;
  @override
  State<BeitnaApp> createState() => _BeitnaAppState();
}

class _BeitnaAppState extends State<BeitnaApp> {
  final nav = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    widget.s.addListener(leave);
  }

  @override
  void dispose() {
    widget.s.removeListener(leave);
    super.dispose();
  }

  /// خرج أو اتشال من العيلة وهو في صفحة جوه: نرجّعه لأول شاشة
  void leave() {
    if (widget.s.token == null) nav.currentState?.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    // مش Outline، عشان اسم الخانة يطلع جواها مش على حرفها
    final border = UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none);
    return MaterialApp(
      title: 'بيتنا',
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: teal, primary: teal, secondary: yolk),
        scaffoldBackgroundColor: mist,
        appBarTheme: const AppBarTheme(backgroundColor: mist, scrolledUnderElevation: 0),
        bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
        inputDecorationTheme: InputDecorationTheme(
            filled: true, fillColor: mist, border: border, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9)),
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 48))),
        outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48))),
      ),
      // «خط كبير» من صفحة العيلة، فوق حجم الخط بتاع الموبايل نفسه. 1.6 أكبر حجم الشاشات متجربة عليه
      builder: (context, child) => ListenableBuilder(
          listenable: s,
          builder: (context, _) {
            final mq = MediaQuery.of(context), phone = mq.textScaler.scale(10) / 10;
            return MediaQuery(data: mq.copyWith(textScaler: TextScaler.linear(min(1.6, phone * (s.big ? 1.25 : 1)))), child: child!);
          }),
      home: ListenableBuilder(
          listenable: s,
          builder: (_, _) => s.token == null
              ? WelcomePage(s)
              : s.recovery != null
                  ? RecoveryPage(s)
                  : s.state == null
                      ? LoadingPage(s)
                      : Shell(s, key: ValueKey(s.myId))),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell(this.s, {super.key});
  final Store s;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  late final life = AppLifecycleListener(onResume: widget.s.start, onPause: widget.s.stop);

  @override
  void initState() {
    super.initState();
    life;
    askToNotify().ignore();
  }

  @override
  void dispose() {
    life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final open = s.list('shopping').where((i) => i['done'] == 0).length;
    final tabs = <(String, String, IconData, IconData, Widget)>[
      ('النهاردة', s.state!['ramadan'] > 0 ? 'رمضان كريم يا ${s.me['name']} 🌙' : 'أهلًا يا ${s.me['name']}', Icons.wb_sunny_outlined, Icons.wb_sunny, TodayPage(s, (i) => setState(() => tab = i))),
      ('لمّتنا', 'لمّتنا', Icons.diversity_1_outlined, Icons.diversity_1, TogetherPage(s)),
      ('البيت', 'أقسام البيت', Icons.grid_view_outlined, Icons.grid_view, HousePage(s)),
      ('العيلة', s.map('family')['name'] ?? 'العيلة', Icons.people_outline, Icons.people, FamilyPage(s)),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tabs[tab].$2, style: const TextStyle(fontWeight: FontWeight.w800))),
      body: Column(children: [
        if (s.offline)
          Container(
              width: double.infinity,
              color: yolk,
              padding: const EdgeInsets.all(8),
              child: const Text('مش واصل للسيرفر. اللي قدامك آخر نسخة محفوظة', textAlign: TextAlign.center)),
        Expanded(child: tabs[tab].$5),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          for (final t in tabs)
            NavigationDestination(
                label: t.$1,
                icon: Badge(isLabelVisible: t.$1 == 'البيت' && open > 0, label: Text('$open'), child: Icon(t.$3)),
                selectedIcon: Icon(t.$4)),
        ],
      ),
    );
  }
}
