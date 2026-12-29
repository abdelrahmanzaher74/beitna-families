// ركن كل واحد: ركن ماما، ركن بابا، وركن الأولاد. نفس الأدوات بترتيب يناسب صاحبها، ويقدر يغيّره.
import 'dart:convert';

import 'package:flutter/material.dart';

import 'asks.dart';
import 'custom.dart';
import 'front.dart';
import 'house.dart' show openSection;
import 'locate.dart';
import 'map.dart';
import 'people.dart';
import 'store.dart';
import 'ui.dart';
import 'week.dart';

typedef Tool = ({
  String Function(Store) title,
  IconData icon,
  Color tint,
  Color color,
  (String, bool) Function(Store) line,
  Widget Function(Store) page,
  bool Function(Store) fits,
});

const _blue = Color(0xFF2F6FA8), _violet = Color(0xFF6A51A3), _gold = Color(0xFF9A6700);

/// العنوان، والسطر اللي بيقول الحال، ومين تنفعه
final tools = <String, Tool>{
  'kids': (
    title: (_) => 'متابعة الأولاد',
    icon: Icons.family_restroom_rounded,
    tint: leaf,
    color: teal,
    line: (s) => (s.children.isEmpty ? 'لسه محدش منهم دخل' : s.children.map((k) => k['name']).join('، '), false),
    page: KidsPage.new,
    fits: (s) => s.isParent,
  ),
  'map': (
    title: (_) => 'الخريطة والأماكن',
    icon: Icons.map_rounded,
    tint: dew,
    color: _blue,
    line: (s) {
      final n = s.children.where((k) => s.map('track')['${k['id']}'] != null).length;
      return (s.list('places').isEmpty ? 'حدد البيت وابدأ' : n == 0 ? 'محدش مشغّل مكانه' : count(n, 'واحد مشغّل مكانه', 'اتنين مشغّلين مكانهم', 'مشغّلين مكانهم'), false);
    },
    page: MapPage.new,
    fits: (s) => s.isParent,
  ),
  'asks': (
    title: (s) => s.isKid ? 'طلباتي' : 'طلبات الأولاد',
    icon: Icons.front_hand_rounded,
    tint: blush,
    color: tomato,
    line: (s) {
      final n = s.list('asks').where(waiting).length;
      if (s.isKid) return (n == 0 ? 'خروج، فلوس، مكافأة' : 'مستني رد على $n', false);
      return (n == 0 ? 'مفيش حاجة مستنية' : n == 1 ? 'طلب مستني ردك' : '$n مستنيين ردك', n > 0);
    },
    page: AsksPage.new,
    fits: (s) => s.isParent || s.isKid,
  ),
  'menu': (
    title: (_) => 'منيو الأسبوع',
    icon: Icons.restaurant_menu_rounded,
    tint: cream,
    color: _gold,
    line: (s) => (s.map('menu')[isoDay(DateTime.now())]?['text'] ?? 'النهاردة لسه', false),
    page: MenuPage.new,
    fits: (s) => s.sees('meals'),
  ),
  'routine': (
    title: (s) => s.isKid ? 'جدولي' : 'جدول الأولاد',
    icon: Icons.calendar_month_rounded,
    tint: lilac,
    color: _violet,
    line: (s) {
      final n = routineOn(s, DateTime.now()).where((r) => !s.isKid || r['user'] == s.myId).length;
      return (n == 0 ? 'مفيش مواعيد النهاردة' : 'النهاردة ${count(n, 'ميعاد', 'ميعادين', 'مواعيد', 'ميعاد واحد')}', false);
    },
    page: RoutinePage.new,
    fits: (s) => s.isParent || s.isKid || s.list('routine').isNotEmpty,
  ),
  'purse': (
    title: (_) => 'المصروف',
    icon: Icons.savings_rounded,
    tint: leaf,
    color: teal,
    line: (s) {
      if (s.isKid) return ('معاك ${money(s.state!['my_left'] ?? 0)}', false);
      final due = s.children.where((k) => allowanceDue(s.map('purses')['${k['id']}']?['allowance'])).toList();
      return (due.isEmpty ? 'مفيش حاجة النهاردة' : 'ميعاد ${due.map((k) => k['name']).join(' و')}', due.isNotEmpty);
    },
    page: PursePage.new,
    fits: (s) => s.isParent || s.isKid,
  ),
  'rewards': (
    title: (_) => 'النقط والمكافآت',
    icon: Icons.star_rounded,
    tint: cream,
    color: _gold,
    line: (s) => (s.isKid ? 'معاك ${pointCount(s.map('points')['${s.myId}'] ?? 0)}' : s.list('rewards').isEmpty ? 'حط أول مكافأة' : count(s.list('rewards').length, 'مكافأة', 'مكافأتين', 'مكافآت', 'مكافأة واحدة'), false),
    page: RewardsPage.new,
    fits: (s) => s.isParent || s.isKid,
  ),
  'dues': (
    title: (_) => 'التزامات الشهر',
    icon: Icons.receipt_long_rounded,
    tint: dew,
    color: _blue,
    line: (s) {
      final all = duesOf(s), late = all.where((d) => !d.day.isAfter(DateTime.now())).length;
      return (late > 0 ? count(late, 'واحدة ميعادها جه', 'اتنين ميعادهم جه', 'ميعادهم جه') : money(all.fold<num>(0, (a, d) => a + d.amount)), late > 0);
    },
    page: DuesPage.new,
    fits: (s) => !s.isKid && (s.isParent || s.list('sections').any((x) => x['template'] == 'payments')),
  ),
  'place': (
    title: (_) => 'مكاني',
    icon: Icons.my_location_rounded,
    tint: dew,
    color: _blue,
    line: (s) => (sharingLine(s), whereTrouble.value && sharesHere(s)),
    page: MyPlacePage.new,
    fits: (s) => s.isKid,
  ),
  'sizes': (
    title: (_) => 'أرقام ومقاسات',
    icon: Icons.checkroom_rounded,
    tint: lilac,
    color: _violet,
    line: (_) => ('للاتصال والهدايا', false),
    page: ProfilesPage.new,
    fits: (_) => true,
  ),
  'dayoff': (
    title: (_) => 'يوم أجازة',
    icon: Icons.local_florist_rounded,
    tint: blush,
    color: tomato,
    line: (s) {
      final o = s.list('dayoff').firstOrNull;
      return (o == null ? 'ريّحوا ماما أو بابا' : '${s.nameOf(o['user'])}، ${nearDay(DateTime.parse(o['day']))}', false);
    },
    page: DayoffPage.new,
    fits: (_) => true,
  ),
  'help': (
    title: (_) => 'محتاج مساعدة',
    icon: Icons.sos_rounded,
    tint: tomato,
    color: Colors.white,
    line: (_) => ('اتصال ونداء سريع', false),
    page: HelpPage.new,
    fits: (_) => true,
  ),
};

const _order = {
  'mom': ['menu', 'kids', 'asks', 'routine', 'map', 'purse', 'rewards', 'sizes', 'dayoff', 'dues'],
  'dad': ['kids', 'dues', 'map', 'asks', 'purse', 'routine', 'rewards', 'dayoff', 'menu', 'sizes'],
  'kid': ['asks', 'rewards', 'purse', 'routine', 'place', 'menu', 'sizes', 'dayoff'],
  '': ['sizes', 'routine', 'menu', 'dayoff', 'dues'],
};

String cornerTitle(Store s) => switch (s.relation) { 'mom' => 'ركن ماما', 'dad' => 'ركن بابا', 'grandpa' => 'ركن جدو', 'grandma' => 'ركن تيتة', _ => 'ركني' };

/// أدواتي بالترتيب. اللي اتشال علامته false. الترتيب محفوظ على الموبايل ده
List<(String, bool)> myTools(Store s) {
  final saved = <String, bool>{for (final x in jsonDecode(s.prefs.getString('corner-${s.myId}') ?? '[]') as List) x[0]: x[1]};
  final all = [...saved.keys, for (final id in [..._order[s.isKid ? 'kid' : s.relation] ?? _order['']!, 'help']) if (!saved.containsKey(id)) id];
  return [for (final id in all) if (tools[id]?.fits(s) ?? false) (id, saved[id] ?? true)];
}

Future<void> _keep(Store s, List<(String, bool)> all) => s.prefs.setString('corner-${s.myId}', jsonEncode([for (final (id, on) in all) [id, on]]));

Future<void> openTool(BuildContext context, Store s, String id) {
  final t = tools[id]!;
  return open(context, s, t.title(s), (_) => t.fits(s) ? t.page(s) : const Empty('الصفحة دي مش متاحة ليك دلوقتي'));
}

class CornerPage extends StatefulWidget {
  const CornerPage(this.s, {super.key});
  final Store s;
  @override
  State<CornerPage> createState() => _CornerPageState();
}

class _CornerPageState extends State<CornerPage> {
  @override
  Widget build(BuildContext context) {
    final s = widget.s, mine = [for (final (id, on) in myTools(s)) if (on) id], kids = s.isParent ? s.children : const <Json>[];
    // رقمين الولد هما نفسهم باب المصروف والمكافآت
    final numbers = [
      if (s.isKid && mine.remove('rewards')) _Number('${s.map('points')['${s.myId}'] ?? 0}', 'نقطة', cream, () => openTool(context, s, 'rewards')),
      if (s.isKid && mine.remove('purse')) _Number(num2(s.state!['my_left'] ?? 0), 'جنيه معاك', leaf, () => openTool(context, s, 'purse')),
    ];
    return PageList(store: s, children: [
      const SizedBox(height: 4),
      if (numbers.isNotEmpty) Cells(numbers),
      if (kids.isNotEmpty) _KidsWall(s, kids),
      if (s.relation == null)
        LinkCard(Icons.badge_rounded, s.isOwner ? 'أنت مين في العيلة؟' : 'صاحب العيلة لسه ماحددش أنت مين', 'ماما وبابا والأولاد ليهم أدوات زيادة',
            color: cream, tint: Colors.white, onTap: s.isOwner ? () => sheet(context, 'أنت مين في العيلة؟', (_) => ListenableBuilder(listenable: s, builder: (_, _) => RelationPick(s, s.person(s.myId)!))) : null),
      Cells([
        for (final id in mine)
          Tile(tools[id]!.icon, tools[id]!.title(s), tools[id]!.line(s).$1, late: tools[id]!.line(s).$2, tint: tools[id]!.tint, color: tools[id]!.color, onTap: () => openTool(context, s, id)),
      ]),
      const SizedBox(height: 4),
      TextButton(
          onPressed: () async {
            await open(context, s, 'رتّب ركنك', (_) => _Arrange(s));
            if (mounted) setState(() {});
          },
          child: const Text('رتّب الأدوات أو شيل منها')),
    ]);
  }
}

/// شبابيك الأولاد لوحدهم: أول حاجة ماما وبابا بيدوّروا عليها
class _KidsWall extends StatelessWidget {
  const _KidsWall(this.s, this.kids);
  final Store s;
  final List<Json> kids;

  /// اللي جاي النهاردة، أو إذنه لحد إمتى
  String _next(Json k) {
    final now = DateTime.now(), out = outNow(s, k['id']);
    if (out != null) return 'إذن لحد ${clock(at(out['until']))}';
    final left = routineOn(s, now).where((r) => r['user'] == k['id'] && timeOn(now, r['time']).isAfter(now)).firstOrNull;
    return left == null ? '' : '${left['title']} ${clock(timeOn(now, left['time']))}';
  }

  @override
  Widget build(BuildContext context) => Panel(
      color: sand,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
      child: Wrap(alignment: WrapAlignment.spaceEvenly, spacing: 6, runSpacing: 10, children: [
        for (final k in kids)
          InkWell(
              onTap: () => openPerson(context, s, k['id']),
              borderRadius: BorderRadius.circular(14),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 104, maxWidth: 150),
                  child: Column(children: [
                    WindowOf(s, k['id'], size: const Size(104, 88)),
                    const SizedBox(height: 4),
                    Text(k['name'], style: const TextStyle(color: Color(0xFF3F2712), fontSize: 16, fontWeight: FontWeight.w800, height: 1.25)),
                    Text(s.where(k['id']) == null ? say(k, 'لسه ماقالش هو فين', 'لسه ماقالتش هي فين') : placeWord(s.where(k['id'])), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF68431F), fontWeight: FontWeight.w700, height: 1.35)),
                    if (_next(k).isNotEmpty) Text(_next(k), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF68431F), fontSize: 14, height: 1.35)),
                  ]))),
      ]));
}

class _Number extends StatelessWidget {
  const _Number(this.n, this.what, this.color, this.onTap);
  final String n, what;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Panel(
      color: color,
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(child: Text(n, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, height: 1.2))),
        Text(what, style: const TextStyle(fontWeight: FontWeight.w700)),
      ]));
}

class _Arrange extends StatefulWidget {
  const _Arrange(this.s);
  final Store s;
  @override
  State<_Arrange> createState() => _ArrangeState();
}

class _ArrangeState extends State<_Arrange> {
  late final all = myTools(widget.s);

  void change(VoidCallback f) {
    setState(f);
    _keep(widget.s, all).ignore();
  }

  @override
  Widget build(BuildContext context) => ReorderableListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          header: const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('دوسة طويلة واسحب عشان ترتّب. أول 4 بيظهروا في الرئيسية.', style: faded)),
          onReorderItem: (from, to) => change(() => all.insert(to, all.removeAt(from))),
          children: [
            for (final (i, (id, on)) in all.indexed)
              Padding(
                key: ValueKey(id),
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                      leading: IconTile(tools[id]!.icon, tint: tools[id]!.tint, color: tools[id]!.color, size: 40),
                      title: Text(tools[id]!.title(widget.s)),
                      trailing: Switch(value: on, onChanged: (v) => change(() => all[i] = (id, v)))),
                ),
              ),
          ]);
}

/// أول 4 أدوات في صفحة النهاردة. والأولاد ليهم أزرار طلب على طول
class QuickRow extends StatelessWidget {
  const QuickRow(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final items = s.isKid
        ? <(IconData, String, Color, Color, VoidCallback)>[
            (Icons.directions_walk_rounded, 'عايز أخرج', leaf, teal, () => s.parents.isEmpty ? toast(context, 'لسه ماما أو بابا مش على التطبيق') : askOuting(context, s)),
            (Icons.payments_rounded, 'محتاج فلوس', dew, _blue, () => s.parents.isEmpty ? toast(context, 'لسه ماما أو بابا مش على التطبيق') : askMoney(context, s)),
            (Icons.lunch_dining_rounded, 'نفسي في', cream, _gold, () => addWish(context, s)),
            (Icons.sos_rounded, 'مساعدة', tomato, Colors.white, () => openTool(context, s, 'help')),
          ]
        : [
            for (final (id, on) in myTools(s))
              if (on) (tools[id]!.icon, tools[id]!.title(s), tools[id]!.tint, tools[id]!.color, () => openTool(context, s, id)),
          ].take(4).toList();
    return Panel(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (icon, title, tint, color, tap) in items)
            Expanded(
                child: InkWell(
                    onTap: tap,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                        child: Column(children: [
                          IconTile(icon, tint: tint, color: color, size: 46),
                          const SizedBox(height: 6),
                          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.w700)),
                        ])))),
        ]));
  }
}

// ---------------------------------------------------------------- متابعة الأولاد
/// مهام بنقط عليه هو، وميعادها جه
List<Json> choresOf(Store s, int id) => [
      for (final x in s.list('sections'))
        if (x['template'] == 'chores')
          for (final e in entriesOf(s, x['id']))
            if (e['person'] == id && e['done'] == 0 && (e['due'] == null || daysBetween(DateTime.now(), DateTime.parse(e['due'])) <= 0)) {...e, 'section': x},
    ];

class KidsPage extends StatelessWidget {
  const KidsPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) => PageList(store: s, children: [
        const SizedBox(height: 8),
        if (s.children.isEmpty) const Empty('ادعي الأولاد من صفحة العيلة، واختار «ابن» أو «بنت»، وكل واحد هيبقى ليه كارت هنا'),
        for (final k in s.children) _kid(context, k),
      ]);

  Widget _kid(BuildContext context, Json k) {
    final int id = k['id'];
    final w = s.where(id), out = outNow(s, id), asks = s.list('asks').where((a) => a['user'] == id && waiting(a)).toList();
    final day = routineOn(s, DateTime.now()).where((r) => r['user'] == id).toList(), chores = choresOf(s, id), track = s.map('track')['$id'], phone = phoneFor(s, id);
    Widget number(String n, String what, VoidCallback onTap) => Expanded(
        child: Material(
            color: mist,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: onTap,
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    child: Column(children: [
                      FittedBox(child: Text(n, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.25))),
                      FittedBox(child: Text(what, style: faded.copyWith(fontSize: 13))),
                    ])))));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(decoration: BoxDecoration(color: sand, borderRadius: BorderRadius.circular(14)), padding: const EdgeInsets.fromLTRB(4, 6, 4, 2), child: WindowOf(s, id, size: const Size(88, 72))),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(k['name'], style: Theme.of(context).textTheme.titleLarge),
                Text(
                    out != null
                        ? '${say(k, 'معاه', 'معاها')} إذن لحد ${clock(at(out['until']))}: ${out['title']}'
                        : w == null
                            ? 'لسه ${say(k, 'ماقالش هو فين', 'ماقالتش هي فين')}'
                            : '${placeWord(w)}، ${ago(at(w['at']))}',
                    style: faded),
                if (track?['battery'] != null) Text('شحن الموبايل ${track['battery']}%', style: TextStyle(color: track['battery'] <= 15 ? tomato : soft)),
              ])),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              number('${s.map('points')['$id'] ?? 0}', 'نقطة', () => openTool(context, s, 'rewards')),
              const SizedBox(width: 8),
              number(money(s.map('purses')['$id']?['month'] ?? 0), 'الشهر ده', () => openTool(context, s, 'purse')),
              const SizedBox(width: 8),
              number('${chores.length}', 'مهام النهاردة', () => chores.isEmpty ? openTool(context, s, 'rewards') : openSection(context, s, chores.first['section'])),
            ]),
            for (final r in day) RoutineRow(s, r, DateTime.now()),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              if (phone.isNotEmpty) ActionChip(avatar: const Icon(Icons.call_rounded, size: 18, color: teal), label: const Text('اتصل'), onPressed: () => dial(context, phone)),
              if (track?['lat'] != null) ActionChip(avatar: const Icon(Icons.map_rounded, size: 18, color: _blue), label: const Text('الخريطة'), onPressed: () => openTool(context, s, 'map')),
              ActionChip(avatar: const Icon(Icons.star_rounded, size: 18, color: Color(0xFFE0A200)), label: const Text('نقط زيادة'), onPressed: () => giveBonus(context, s, k)),
            ]),
          ])),
      for (final a in asks) AskCard(s, a),
    ]);
  }
}
