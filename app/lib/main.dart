import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'asks.dart' show waiting;
import 'corner.dart';
import 'family.dart';
import 'front.dart';
import 'house.dart';
import 'locate.dart';
import 'notifs.dart';
import 'push.dart';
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
  await setupPush(store);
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
    return MaterialApp(
      title: 'بيتنا',
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: beitnaTheme(),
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
  late final where = WhereKeeper(widget.s);
  late final life = AppLifecycleListener(
      onResume: () {
        widget.s.start();
        // أندرويد مابيسمحش بتشغيل خدمة المكان غير والتطبيق مفتوح، فدي فرصتها ترجع لو وقفت
        where.sync(again: true);
      },
      onPause: widget.s.stop);

  @override
  void initState() {
    super.initState();
    life;
    askToNotify().ignore();
    widget.s.addListener(where.sync);
    where.sync();
  }

  @override
  void dispose() {
    widget.s.removeListener(where.sync);
    life.dispose();
    super.dispose();
  }

  void goTo(int i) => setState(() => tab = i);

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final shop = s.list('shopping').where((i) => i['done'] == 0).length, asks = s.isParent ? s.list('asks').where(waiting).length : 0;
    final corner = cornerTitle(s);
    final tabs = <({String name, String? title, IconData off, IconData on, int badge, Widget page})>[
      (name: 'الرئيسية', title: null, off: Icons.home_outlined, on: Icons.home_rounded, badge: 0, page: TodayPage(s, goTo)),
      (name: 'لمّتنا', title: 'لمّتنا', off: Icons.celebration_outlined, on: Icons.celebration_rounded, badge: 0, page: TogetherPage(s)),
      (name: corner, title: corner, off: Icons.chair_outlined, on: Icons.chair_rounded, badge: asks, page: CornerPage(s)),
      (name: 'البيت', title: 'أقسام البيت', off: Icons.kitchen_outlined, on: Icons.kitchen_rounded, badge: shop, page: HousePage(s)),
      (name: 'العيلة', title: s.map('family')['name'] ?? 'العيلة', off: Icons.groups_outlined, on: Icons.groups_rounded, badge: 0, page: FamilyPage(s)),
    ];
    final now = tabs[tab], title = now.title;
    final strip = s.offline ? 'مش واصل للسيرفر. اللي قدامك آخر نسخة محفوظة' : s.oldServer ? oldServerSays : null;
    // أيقونات الساعة والبطارية فوق السما: بيضا بالليل وغامقة بالنهار
    final light = title == null && skyAt(hourOf(DateTime.now())).dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (light ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.white, systemNavigationBarIconBrightness: Brightness.dark),
      child: Scaffold(
        appBar: title == null
            ? null
            : AppBar(toolbarHeight: 64, titleSpacing: 20, title: FittedBox(fit: BoxFit.scaleDown, child: Text(title, style: sign.copyWith(fontSize: 30)))),
        body: now.page,
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          if (strip != null)
            Container(
                width: double.infinity,
                color: ink,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(strip, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14))),
          NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: goTo,
            destinations: [
              for (final t in tabs)
                NavigationDestination(
                    label: t.name,
                    icon: Badge(isLabelVisible: t.badge > 0, backgroundColor: tomato, label: Text('${t.badge}'), child: Icon(t.off)),
                    selectedIcon: Icon(t.on)),
            ],
          ),
        ]),
      ),
    );
  }
}
