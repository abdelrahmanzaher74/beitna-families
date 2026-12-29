// الأدوات المشتركة لاختبارات الشاشات: عيلة تجريبية من السيرفر الحقيقي، وزاحف بيدوس على كل زرار.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:beitna/custom.dart' show IconPicker, icons;
import 'package:beitna/locate.dart' show wherePhone;
import 'package:beitna/main.dart';
import 'package:beitna/map.dart' show mapTiles;
import 'package:beitna/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

late Json states;
final shots = Platform.environment['SHOTS'];

Future<void> font(String family, List<String> paths) async {
  final all = FontLoader(family);
  for (final f in paths.map(File.new).where((f) => f.existsSync())) {
    all.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
  }
  await all.load();
}

/// الخريطة في الاختبار من غير نت: مربعات فاضية
class _BlankTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => MemoryImage(TileProvider.transparentImage);
}

/// ردود السيرفر لكل واحد في العيلة التجريبية
Future<void> prepare() async {
  final dir = Directory.systemTemp.createTempSync('beitna');
  final out = File('${dir.path}/states.json');
  final r = Process.runSync('python', ['-X', 'utf8', '../server/demo.py', '--states', out.path]);
  if (r.exitCode != 0) fail('demo.py: ${r.stderr}');
  states = jsonDecode(out.readAsStringSync());
  dir.deleteSync(recursive: true);
  // عيلة صغيرة في رمضان، ولسه مخلّصة قعدة من غير موبايلات
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final Json r2 = jsonDecode(jsonEncode(states['new']));
  r2['gather']['meal'] = 'الفطار';
  states['ramadan'] = r2..addAll({'ramadan': 5, 'quiet': {'id': 1, 'by': 1, 'minutes': 90, 'at': now - 5500, 'ends': now - 100, 'in': [1, 2]}});
  mapTiles = _BlankTiles.new;
  // الخطوط الحقيقية، لأن خط الاختبار مربعات أعرض من الكلام
  await font('Almarai', [for (final w in ['Regular', 'Bold', 'ExtraBold']) 'assets/fonts/Almarai-$w.ttf']);
  await font('Rakkas', ['assets/fonts/Rakkas-Regular.ttf']);
  await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

/// طلبات بعتها التطبيق والسيرفر الحقيقي مايعرفهاش
final strangers = <String>{};

/// سيرفر بيوافق على كل طلب السيرفر الحقيقي يعرفه، عشان نشوف الشاشات اللي بعد «حفظ». الرفض والغلط بيتجربوا في server_test.
MockClient yes(String? who) => MockClient((q) async {
      final name = q.url.path.split('/').last;
      if (q.method == 'POST' && !states['requests'].contains(name)) strangers.add(name);
      final Json out = switch (name) {
        'info' => {'app': 'beitna-families', 'beta': true},
        'state' => who == null ? states['new'] : {'same': true},
        'memories' => {'memories': []},
        'invite_info' => {'family': 'بيت عمر ومنى', 'label': 'تيتة', 'role': 'member', 'relation': 'grandma'},
        'signup' || 'join' || 'login' || 'reset' => {'token': 'x', 'recovery': 'ABCD-EFGH-JKMN-PQRS'},
        'notifications' => {'items': [], 'last': 0},
        _ => {
            'state': states[who ?? 'new'], 'code': 'ABCD-EFGH-JKMN', 'path': '/book/x', 'days': 7, 'username': 'demo_x', 'recovery': 'ABCD-EFGH-JKMN-PQRS',
            'section': 'c1', 'added': 2, 'parsed': [{'name': 'طماطم', 'qty': 2, 'unit': 'كيلو', 'place': 'fridge', 'price': 30}],
          },
      };
      return http.Response.bytes(utf8.encode(jsonEncode(out)), 200);
    });

Future<void> as(String? who, Future<void> Function() body, {MockClient? server}) async {
  try {
    await http.runWithClient(body, () => server ?? yes(who));
  } finally {
    timeDilation = 1;
  }
}

Future<Store> start(WidgetTester t, String? who, {double width = 360, double text = 1, double height = 7000}) async {
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, height);
  t.platformDispatcher.textScaleFactorTestValue = text;
  timeDilation = .02; // الحركات بتخلص في لقطة
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  SharedPreferences.setMockInitialValues({'base': 'http://127.0.0.1:1', if (who != null) ...{'token': 'x', 'state-4': jsonEncode(states[who])}});
  // الموبايل بيقول مسموح، والمكان وسط القاهرة
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      wherePhone, (c) async => switch (c.method) { 'ask' => 'yes', 'now' => {'lat': 30.0444, 'lng': 31.2357, 'acc': 20}, _ => null });
  final s = Store(await SharedPreferences.getInstance());
  addTearDown(s.stop);
  await t.pumpWidget(BeitnaApp(s));
  await t.pumpAndSettle();
  return s;
}

List<Element> buttons() => find
    .byWidgetPredicate((w) =>
        (w is InkResponse && w.onTap != null) || (w is Checkbox && w.onChanged != null) || (w is Switch && w.onChanged != null))
    .evaluate()
    .where((e) => ModalRoute.of(e)?.isCurrent ?? false)
    .toList();

String label(Element e) {
  final out = <String>[];
  void walk(Element x) {
    final w = x.widget;
    if (w is Text) out.add(w.data ?? '');
    if (w is Icon) out.add('icon ${w.icon?.codePoint}');
    x.visitChildren(walk);
  }

  walk(e);
  return out.isEmpty ? '${e.widget.runtimeType}' : out.take(3).join(' ');
}

class Crawl {
  Crawl(this.t, this.who, this.s);
  final WidgetTester t;
  final String who;
  final Store s;
  final seen = <String>{};

  /// كل شكل اتزحف عليه لكل صفحة، عشان «رجوع» لشكل قديم مايبدأش من الأول
  final looks = <String>{};

  /// صفحات كاملة اتزحف عليها قبل كده: من أنهي باب، ولأنهي عمق
  final known = <String, (String, int)>{};
  int taps = 0;
  String? home;

  Future<void> settle(String name) async {
    await t.pumpAndSettle();
    final error = t.takeException();
    if (error != null) fail('$who: $name\n$error');
    if (strangers.isNotEmpty) fail('$who: $name\nالسيرفر مايعرفش الطلب ده: $strangers');
  }

  bool inTabBar(Element e) => e.findAncestorWidgetOfExactType<TabBar>() != null;

  Future<void> tap(Element e, String name) async {
    expect(++taps, lessThan(4000), reason: 'لفّ في دايرة: $name');
    final box = e.renderObject as RenderBox;
    await t.tapAt(box.localToGlobal(box.size.center(Offset.zero)));
    await settle(name);
  }

  /// زرار نقلنا لتاب تاني (زي «ادعي أول واحد»): نرجع ونكمّل من مكاننا
  Future<void> comeBack(String name) async {
    final bar = find.byType(NavigationBar);
    if (home == null || bar.evaluate().isEmpty || !ModalRoute.of(bar.evaluate().first)!.isCurrent) return;
    if (t.widget<NavigationBar>(bar).selectedIndex == tabs.indexOf(home!)) return;
    await t.tap(tabButton(home!));
    await settle('$name (رجوع للتاب)');
  }

  /// بترجع true لو الصفحة قفلت نفسها ولسه فيها زراير ما اتجربتش (زي «رجوع» في رسالة تأكيد).
  /// inner: نفس الصفحة بس محتواها اتغير كله، زي خطوة تانية في فورمة.
  Future<bool> page(String path, int depth, {bool tabContent = false, bool inner = false}) async {
    var all = buttons();
    if (all.isEmpty) return false;
    if (!tabContent && all.any(inTabBar)) {
      final n = all.where(inTabBar).length;
      for (var i = 0; i < n; i++) {
        final e = buttons().where(inTabBar).elementAt(i), name = '$path > ${label(e)}';
        seen.add(name);
        await tap(e, name);
        await page(name, depth, tabContent: true);
      }
      return false;
    }
    final here = ModalRoute.of(all.first)!;
    var labels = all.map(label).toList();
    // نفس الصفحة بنفس الزراير من باب تاني. الرسايل الصغيرة لأ: «أيوه» بتعمل حاجة مختلفة كل مرة
    if (!inner && !tabContent && labels.length > 5) {
      final before = known[labels.join('|')];
      if (before != null && before.$1 != path && before.$2 >= depth) return false;
      known[labels.join('|')] = (path, depth);
    }
    String look() => '${identityHashCode(here)} ${labels.join('|')}';
    looks.add(look());
    bool skip(Element e, String text) =>
        (text == 'خروج' && path.contains('خروج')) || // الخروج نفسه في server_test
        inTabBar(e) ||
        // أول كام أيقونة يكفوا، الباقي زيهم
        (e.findAncestorWidgetOfExactType<IconPicker>() != null && !icons.take(3).contains(text)) ||
        e.findAncestorWidgetOfExactType<NavigationBar>() != null ||
        seen.contains('$path > $text');

    // كل زرار ظهر في الصفحة دي، حتى لو اختفى بعد خطوة. لو الصفحة قفلت وفيهم اللي ما اتجربش، بنفتحها تاني
    final ever = <String>{};
    bool left() => ever.any((x) => !seen.contains('$path > $x'));

    for (var i = 0; i < all.length; i++) {
      for (var k = 0; k < all.length; k++) {
        if (!skip(all[k], labels[k])) ever.add(labels[k]);
      }
      var e = all[i];
      final text = labels[i], name = '$path > $text';
      if (skip(e, text)) continue;
      seen.add(name);
      for (var again = true, round = 0; again && round < 12; round++) {
        again = false;
        await tap(e, name);
        if (!here.isActive || s.token == null) return left(); // الزرار قفل الصفحة دي نفسها
        for (var n = 0; !here.isCurrent && n < 6; n++) {
          final pick = [DatePickerDialog, TimePickerDialog].map(find.byType).where((f) => f.evaluate().isNotEmpty).firstOrNull;
          if (pick != null) {
            await t.tap(find.descendant(of: pick, matching: find.byType(TextButton)).last); // موافق
          } else {
            if (depth > 0 && n == 0) again = await page(name, depth - 1);
            if (here.isCurrent || !here.isActive) break;
            t.state<NavigatorState>(find.byType(Navigator).first).pop();
          }
          await settle('$name (رجوع)');
        }
        if (!here.isActive) return left();
        if (!again) break;
        final same = buttons().where((x) => label(x) == text).firstOrNull;
        if (same == null) break;
        e = same;
      }
      await comeBack(name);
      // الصفحة اتغيرت بعد الضغطة: نبص عليها من الأول، واللي اتداس عليه مش هيتكرر
      final before = labels;
      all = buttons();
      labels = all.map(label).toList();
      if (labels.join('|') == before.join('|')) continue;
      final old = !looks.add(look());
      if (old && inner) return false;
      if (!old && depth > 0 && labels.toSet().intersection(before.toSet()).length * 2 < labels.length) {
        await page(name, depth - 1, inner: true);
        if (!here.isActive || s.token == null) return left();
        all = buttons();
        labels = all.map(label).toList();
      }
      i = -1;
    }
    return false;
  }
}

/// «الركن» اسمه بيتغير: ركن ماما، ركن بابا، ركني
const tabs = ['الرئيسية', 'لمّتنا', 'الركن', 'البيت', 'العيلة'];
Finder tabButton(String name) => find.byType(NavigationDestination).at(tabs.indexOf(name));

/// «أ > ب»: داس على زرار فيه «أ»، وبعده على طول على زرار فيه «ب»
bool passed(String path, String want) {
  final a = path.split(' > '), b = want.split(' > ');
  return Iterable.generate(max(0, a.length - b.length + 1)).any((i) => Iterable.generate(b.length).every((k) => a[i + k].contains(b[k])));
}

/// كل زراير التابات دي، بعين الشخص ده. must: حاجات لازم الزاحف يكون وصلها، عشان مايعدّيش وهو مش شايف
void crawl(String who, {double width = 360, double text = 1, List<String> only = tabs, List<String> must = const []}) =>
    testWidgets('كل زراير $who في ${only.join('، ')} على عرض $width وخط $text', semanticsEnabled: false, (t) => as(who, () async {
          final s = await start(t, who, width: width, text: text);
          final c = Crawl(t, who, s), clock = Stopwatch()..start();
          for (final tab in only) {
            await t.tap(tabButton(tab));
            await c.settle(tab);
            c.home = tab;
            await c.page(tab, 3);
          }
          debugPrint('$who ${only.first}: ${c.taps} ضغطة في ${clock.elapsed.inSeconds} ثانية');
          for (final m in must) {
            expect(c.seen.any((x) => passed(x, m)), isTrue, reason: 'الزاحف ماوصلش لـ«$m»');
          }
        }));

Future<void> shoot(WidgetTester t, String name) async {
  if (shots == null) return;
  final layer = RendererBinding.instance.renderViews.first.debugLayer! as OffsetLayer;
  final size = t.view.physicalSize;
  await t.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size, pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}
