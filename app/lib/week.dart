// أسبوع البيت: جدول الأولاد والتوصيل، منيو الأسبوع، يوم الأجازة، والتزامات الشهر.
import 'package:flutter/material.dart';

import 'asks.dart';
import 'custom.dart';
import 'house.dart' show openSection;
import 'store.dart';
import 'ui.dart';

DateTime timeOn(DateTime day, String hhmm) {
  final p = hhmm.split(':').map(int.parse).toList();
  return DateTime(day.year, day.month, day.day, p[0], p[1]);
}

/// مين هيوصّل في اليوم ده: اللي اختار اليوم نفسه، وبعده اللي بيوصّل كل أسبوع
int? driverOn(Json r, DateTime day) => r['rides'][isoDay(day)] ?? r['driver'];

/// مواعيد الأولاد في يوم، بالساعة
List<Json> routineOn(Store s, DateTime day) => s.list('routine').where((r) => (r['days'] as List).contains(day.weekday)).toList();

/// «الأربع»، أو «النهاردة» و«بكرة» للقريب
String nearDay(DateTime d) {
  final n = daysBetween(DateTime.now(), d);
  return n == 0 ? 'النهاردة' : n == 1 ? 'بكرة' : dayNames[d.weekday];
}

/// ميعاد واحد في الجدول
class RoutineRow extends StatelessWidget {
  const RoutineRow(this.s, this.r, this.day, {super.key, this.onTap});
  final Store s;
  final Json r;
  final DateTime day;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final driver = driverOn(r, day), t = timeOn(day, r['time']), over = t.isBefore(DateTime.now());
    final mine = driver == s.myId, today = r['rides'][isoDay(day)] != null, kid = r['user'] == s.myId;
    return Opacity(
      opacity: over ? .55 : 1,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            SizedBox(width: 58, child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(clock(t), style: const TextStyle(fontWeight: FontWeight.w800)))),
            const SizedBox(width: 8),
            Face(s, r['user'], size: 32),
            const SizedBox(width: 10),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['icon']} ${r['title']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.35)),
              if ('${r['place']}'.isNotEmpty || driver != null)
                Text([if ('${r['place']}'.isNotEmpty) '${r['place']}', if (driver != null) mine ? 'التوصيل عليك' : 'التوصيل: ${s.nameOf(driver)}'].join('، '), style: faded.copyWith(fontSize: 14)),
            ])),
            if (!s.isKid && !over && !kid && (!mine || today) && daysBetween(DateTime.now(), day) <= 7)
              TextButton(
                  onPressed: () => run(context, s, 'ride_set', {'id': r['id'], 'date': isoDay(day)}, ok: mine ? null : 'اتسجل، والباقيين عرفوا'),
                  child: Text(mine ? 'مش هقدر' : 'هوصّل أنا')),
          ]),
        ),
      ),
    );
  }
}

/// يوم الأولاد في الصفحة الرئيسية: مواعيد النهاردة بس
class DayCard extends StatelessWidget {
  const DayCard(this.s, {super.key});
  final Store s;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final all = routineOn(s, now).where((r) => s.isParent || r['user'] == s.myId || driverOn(r, now) == s.myId).toList();
    if (all.isEmpty) return const SizedBox();
    return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.isKid ? 'يومك النهاردة' : 'الأولاد النهاردة', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      for (final r in all) RoutineRow(s, r, now),
    ]));
  }
}

class RoutinePage extends StatelessWidget {
  const RoutinePage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final t = dayOf(DateTime.now()), add = s.isParent || s.isKid;
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (add && (s.isKid || s.children.isNotEmpty))
        FilledButton.icon(onPressed: () => sheet(context, 'ميعاد في الجدول', (_) => _RoutineForm(s, null)), icon: const Icon(Icons.add_rounded), label: const Text('ضيف ميعاد')),
      if (s.list('routine').isEmpty) Empty(s.children.isEmpty ? 'لما الأولاد يدخلوا، مواعيدهم كلها هتبقى هنا' : 'التمرين، الدرس، والمدرسة: كل ميعاد بأيامه وساعته، ومين هيوصّل'),
      if (s.list('routine').isNotEmpty)
        for (var i = 0; i < 7; i++) ..._day(context, DateTime(t.year, t.month, t.day + i)),
    ]);
  }

  List<Widget> _day(BuildContext context, DateTime day) {
    final all = routineOn(s, day);
    if (all.isEmpty) return const [];
    return [
      Section(nearDay(day)),
      Panel(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(children: [
            for (final r in all)
              RoutineRow(s, r, day, onTap: s.isParent || r['user'] == s.myId ? () => sheet(context, 'تعديل الميعاد', (_) => _RoutineForm(s, r)) : null),
          ])),
    ];
  }
}

class _RoutineForm extends StatefulWidget {
  const _RoutineForm(this.s, this.r);
  final Store s;
  final Json? r;
  @override
  State<_RoutineForm> createState() => _RoutineFormState();
}

class _RoutineFormState extends State<_RoutineForm> {
  late final r = widget.r, s = widget.s;
  late final title = TextEditingController(text: r?['title']), place = TextEditingController(text: r?['place']);
  late int user = r?['user'] ?? (s.isKid ? s.myId : s.children.first['id']);
  late String icon = r?['icon'] ?? '⚽';
  late final days = {...List<int>.from(r?['days'] ?? const [])};
  late TimeOfDay time = r == null ? const TimeOfDay(hour: 17, minute: 0) : TimeOfDay.fromDateTime(timeOn(DateTime.now(), r!['time']));
  late int? driver = r?['driver'];

  @override
  void dispose() {
    title.dispose();
    place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!s.isKid && s.children.length > 1) ...[
          Pick({for (final k in s.children) k['id'] as int: k['name'] as String}, user, (v) => setState(() => user = v)),
          const SizedBox(height: 12),
        ],
        TextField(controller: title, maxLength: 60, decoration: const InputDecoration(labelText: 'إيه الميعاد؟', counterText: '')),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final (i, t) in const [('⚽', 'تمرين'), ('📚', 'درس'), ('🏫', 'المدرسة'), ('🏊', 'سباحة'), ('🕌', 'تحفيظ')])
            ActionChip(
                label: Text('$i $t'),
                onPressed: () => setState(() {
                      title.text = t;
                      icon = i;
                    })),
        ]),
        const SizedBox(height: 14),
        const Text('أنهي أيام؟', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 4, children: [
          // الأسبوع بيبدأ السبت
          for (final d in const [6, 7, 1, 2, 3, 4, 5]) FilterChip(label: Text(dayNames[d]), selected: days.contains(d), onSelected: (on) => setState(() => on ? days.add(d) : days.remove(d))),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: () async {
                    final t = await showTimePicker(context: context, initialTime: time);
                    if (t != null) setState(() => time = t);
                  },
                  icon: const Icon(Icons.schedule_rounded),
                  label: Text(clock(DateTime(2000, 1, 1, time.hour, time.minute))))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: place, maxLength: 60, decoration: const InputDecoration(labelText: 'فين؟', counterText: ''))),
        ]),
        const SizedBox(height: 14),
        const Text('مين بيوصّل كل مرة؟', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Pick<int?>({null: 'محدش محدد', for (final p in s.adults) p['id'] as int: p['name'] as String}, driver, (v) => setState(() => driver = v)),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, s, 'routine_save', {
                'id': r?['id'], 'user': user, 'title': title.text, 'icon': icon, 'weekdays': days.toList(), 'place': place.text, 'driver': driver,
                'time': '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
              })) {
                nav.pop();
              }
            },
            child: const Text('حفظ')),
        if (r != null)
          TextButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                if (await askAndRun(context, s, 'نشيل «${r!['title']}» من كل الأسابيع؟', 'شيله', 'routine_delete', {'id': r!['id']})) nav.pop();
              },
              child: const Text('شيل الميعاد', style: TextStyle(color: tomato))),
      ]);
}

// ---------------------------------------------------------------- منيو الأسبوع
/// أكلات للأيام الفاضية: اللي مكوناتها عندنا الأول، ومن غير ما أكلة تتكرر في نفس الأسبوع
Map<DateTime, Json> suggestMenu(List<Json> recipes, Json menu, DateTime from, {int days = 7}) {
  final week = [for (var i = 0; i < days; i++) DateTime(from.year, from.month, from.day + i)];
  final used = {for (final d in week) menu[isoDay(d)]?['text']};
  final left = recipes.where((r) => !used.contains(r['name'])).toList()
    ..sort((a, b) => (a['missing'] as List).length.compareTo((b['missing'] as List).length));
  final empty = week.where((d) => menu[isoDay(d)] == null).toList();
  return {for (var i = 0; i < empty.length && i < left.length; i++) empty[i]: left[i]};
}

class MenuPage extends StatelessWidget {
  const MenuPage(this.s, {super.key});
  final Store s;

  Future<void> _fill(BuildContext context) async {
    final got = suggestMenu(s.list('recipes'), s.map('menu'), DateTime.now());
    if (got.isEmpty) return toast(context, s.list('recipes').isEmpty ? 'ضيفوا أكلاتكم في قسم الأكل الأول' : 'مفيش أكلات تانية تكفي. ضيفوا كام أكلة');
    for (final e in got.entries) {
      if (!context.mounted || !await run(context, s, 'menu_set', {'date': isoDay(e.key), 'recipe': e.value['id']})) return;
    }
    if (context.mounted) toast(context, 'اخترنا ${count(got.length, 'أكلة', 'أكلتين', 'أكلات', 'أكلة واحدة')}. دوس على أي يوم تغيّره');
  }

  Future<void> _shop(BuildContext context) async {
    try {
      final n = (await s.act('menu_shop'))['added'] as int;
      if (context.mounted) toast(context, n == 0 ? 'مفيش ناقص، أو كله على القايمة فعلًا' : 'ضفنا ${itemCount(n)} للطلبات');
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = dayOf(DateTime.now()), menu = s.map('menu'), edit = s.can('meals'), wishes = s.list('wishes');
    final empty = [for (var i = 0; i < 7; i++) if (menu[isoDay(DateTime(t.year, t.month, t.day + i))] == null) i].length;
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (edit)
        Row(children: [
          Expanded(
              child: FilledButton.icon(
                  onPressed: empty == 0 ? null : () => _fill(context), icon: const Icon(Icons.auto_awesome_rounded), label: const FittedBox(child: Text('اختارلي الأسبوع')))),
          if (s.can('shopping')) ...[
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton.icon(onPressed: () => _shop(context), icon: const Icon(Icons.add_shopping_cart_rounded), label: const FittedBox(child: Text('هات الناقص')))),
          ],
        ]),
      const SizedBox(height: 12),
      for (var i = 0; i < 7; i++) _day(context, DateTime(t.year, t.month, t.day + i), i, menu, edit),
      Section('نفسنا في إيه؟', action: TextButton(onPressed: () => addWish(context, s), child: const Text('اطلب أكلة'))),
      if (wishes.isEmpty) const Empty('كل واحد يكتب نفسه في إيه، واللي بيطبخ يشوفها وهو بيختار'),
      for (final w in wishes)
        Panel(
            padding: const EdgeInsets.all(12),
            onTap: edit ? () => _pickDay(context, w) : null,
            child: Line(Face(s, w['user'], size: 40), w['text'], edit ? '${s.nameOf(w['user'])}، دوس عشان تحطها في يوم' : s.nameOf(w['user']),
                end: w['user'] == s.myId || edit
                    ? IconButton(tooltip: 'شيلها', icon: const Icon(Icons.close_rounded, size: 20, color: pale), onPressed: () => run(context, s, 'wish_delete', {'id': w['id']}))
                    : null)),
    ]);
  }

  Widget _day(BuildContext context, DateTime day, int i, Json menu, bool edit) {
    final m = menu[isoDay(day)] as Json?;
    final r = m == null ? null : s.list('recipes').where((x) => x['id'] == m['recipe']).firstOrNull, missing = (r?['missing'] as List?)?.length ?? 0;
    return Panel(
      color: i == 0 ? cream : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: edit ? () => sheet(context, 'أكل ${nearDay(day)}', (_) => _DishForm(s, day, m)) : null,
      child: Row(children: [
        SizedBox(
            width: 74,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(child: Text(nearDay(day), style: const TextStyle(fontWeight: FontWeight.w800))),
              Text('${day.day}/${day.month}', style: faded.copyWith(fontSize: 13)),
            ])),
        const SizedBox(width: 6),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m == null ? (edit ? 'اختار أكلة' : 'لسه') : m['text'], style: TextStyle(fontSize: 17, fontWeight: m == null ? null : FontWeight.w800, color: m == null ? soft : ink)),
          if (missing > 0) Text('ناقص: ${(r!['missing'] as List).take(3).join('، ')}${missing > 3 ? '...' : ''}', style: const TextStyle(color: tomato, fontSize: 14)),
          if (r != null && missing == 0) const Text('كل مكوناتها عندكم', style: TextStyle(color: teal, fontSize: 14)),
        ])),
        if (edit) Icon(m == null ? Icons.add_rounded : Icons.edit_rounded, size: 20, color: pale),
      ]),
    );
  }

  Future<void> _pickDay(BuildContext context, Json w) async {
    final t = dayOf(DateTime.now());
    final d = await sheet<DateTime>(
        context,
        '${w['text']} يوم إيه؟',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < 7; i++)
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(nearDay(DateTime(t.year, t.month, t.day + i))),
                    trailing: Text(s.map('menu')[isoDay(DateTime(t.year, t.month, t.day + i))]?['text'] ?? '', style: faded),
                    onTap: () => Navigator.pop(c, DateTime(t.year, t.month, t.day + i))),
            ]));
    if (d == null || !context.mounted) return;
    final r = s.list('recipes').where((r) => r['name'] == w['text']).firstOrNull;
    if (await run(context, s, 'menu_set', {'date': isoDay(d), 'text': w['text'], 'recipe': r?['id']}) && context.mounted) {
      await run(context, s, 'wish_delete', {'id': w['id']}, ok: 'اتحطت ${nearDay(d)}');
    }
  }
}

Future<void> addWish(BuildContext context, Store s) async {
  final t = await askText(context, 'نفسك في إيه؟', label: 'مثلًا: مكرونة بشاميل', button: 'اطلبها');
  if (t != null && context.mounted) await run(context, s, 'wish_add', {'text': t}, ok: 'الطلب وصل لأهل المطبخ 😋');
}

class _DishForm extends StatefulWidget {
  const _DishForm(this.s, this.day, this.now);
  final Store s;
  final DateTime day;
  final Json? now;
  @override
  State<_DishForm> createState() => _DishFormState();
}

class _DishFormState extends State<_DishForm> {
  late final text = TextEditingController(text: widget.now?['text']);
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> save(Json body) async {
    final nav = Navigator.of(context);
    if (await run(context, widget.s, 'menu_set', {'date': isoDay(widget.day), ...body})) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final all = s.list('recipes')..sort((a, b) => (a['missing'] as List).length.compareTo((b['missing'] as List).length));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
          controller: text,
          maxLength: 80,
          decoration: InputDecoration(
              labelText: 'اكتب الأكلة',
              counterText: '',
              suffixIcon: IconButton(tooltip: 'حفظ', onPressed: () => save({'text': text.text}), icon: const Icon(Icons.check_rounded, color: teal)))),
      if (s.list('wishes').isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final w in s.list('wishes').take(4)) ActionChip(label: Text('${w['text']} (${s.nameOf(w['user'])})'), onPressed: () => save({'text': w['text']})),
        ]),
      ],
      if (all.isNotEmpty) const Section('من أكلاتكم'),
      for (final r in all.take(12))
        ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(r['name'], style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text((r['missing'] as List).isEmpty ? 'كل مكوناتها عندكم' : 'ناقص ${(r['missing'] as List).join('، ')}', maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => save({'recipe': r['id']})),
      if (widget.now != null) TextButton(onPressed: () => save({'text': ''}), child: const Text('فضّي اليوم ده', style: TextStyle(color: tomato))),
    ]);
  }
}

// ---------------------------------------------------------------- يوم أجازة
class DayoffPage extends StatelessWidget {
  const DayoffPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final all = s.list('dayoff');
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: () => sheet(context, 'يوم أجازة', (_) => _DayoffForm(s)), icon: const Icon(Icons.local_florist_rounded), label: const Text('حددوا يوم أجازة')),
      if (all.isEmpty) const Empty('ماما أو بابا ياخدوا يوم راحة، والعيلة تقسم الشغل على بعض. لما كل حاجة تلاقي صاحب، الشجرة بتكبر'),
      const SizedBox(height: 12),
      for (final o in all) DayoffCard(s, o),
    ]);
  }
}

String calledFull(Store s, int id) {
  final p = s.person(id), r = p?['relation'];
  return const ['mom', 'dad', 'grandpa', 'grandma'].contains(r) ? '${relations[r]} ${p!['name']}' : s.nameOf(id);
}

String dayoffLine(Store s, Json o) {
  final left = (o['jobs'] as List).where((j) => j['taker'] == null).length;
  return left == 0
      ? 'الشغل كله لقى أصحاب'
      : o['user'] == s.myId
          ? 'العيلة بتقسم الشغل على بعض'
          : 'لسه ${count(left, 'حاجة', 'حاجتين', 'حاجات', 'حاجة واحدة')} من غير صاحب. هتاخد إيه؟';
}

class DayoffCard extends StatelessWidget {
  const DayoffCard(this.s, this.o, {super.key});
  final Store s;
  final Json o;

  @override
  Widget build(BuildContext context) {
    final jobs = List<Json>.from(o['jobs']), mine = o['user'] == s.myId;
    final day = DateTime.parse(o['day']);
    return Panel(
      color: lilac,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Line(const IconTile('💐', tint: Colors.white), '${nearDay(day)} أجازة ${mine ? 'ليك' : calledFull(s, o['user'])}',
            dayoffLine(s, o),
            end: o['by'] == s.myId || mine || s.isManager
                ? IconButton(
                    tooltip: 'الغيها', icon: const Icon(Icons.close_rounded, size: 20, color: pale), onPressed: () => askAndRun(context, s, 'نلغي يوم الأجازة؟', 'الغيه', 'dayoff_delete', {'id': o['id']}))
                : null),
        const SizedBox(height: 10),
        for (final j in jobs)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: mine || (j['taker'] != null && j['taker'] != s.myId) ? null : () => run(context, s, 'dayoff_take', {'id': j['id']}),
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(children: [
                      Expanded(child: Text(j['title'], style: const TextStyle(fontWeight: FontWeight.w700))),
                      if (j['taker'] != null) ...[
                        Text(j['taker'] == s.myId ? 'عليك' : s.nameOf(j['taker']), style: faded),
                        const SizedBox(width: 8),
                        Face(s, j['taker'], size: 28),
                      ] else
                        Text(mine ? 'لسه' : 'هاخدها أنا', style: TextStyle(color: mine ? soft : teal, fontWeight: FontWeight.w700)),
                    ])),
              ),
            ),
          ),
      ]),
    );
  }
}

class _DayoffForm extends StatefulWidget {
  const _DayoffForm(this.s);
  final Store s;
  @override
  State<_DayoffForm> createState() => _DayoffFormState();
}

class _DayoffFormState extends State<_DayoffForm> {
  static const ideas = ['الفطار', 'الغدا', 'المواعين', 'الغسيل', 'ترتيب البيت', 'الطلبات', 'مذاكرة الصغيرين', 'العشا'];
  late int user = (widget.s.parents.where((p) => p['id'] != widget.s.myId).firstOrNull ?? widget.s.adults.firstOrNull ?? widget.s.people.first)['id'];
  DateTime day = nextFriday(DateTime.now());
  final jobs = {'الغدا', 'المواعين', 'ترتيب البيت'};

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('لمين؟', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Pick({for (final p in widget.s.adults) p['id'] as int: p['name'] as String}, user, (v) => setState(() => user = v)),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: () async {
              final t = dayOf(DateTime.now());
              final d = await showDatePicker(context: context, initialDate: day, firstDate: t, lastDate: DateTime(t.year, t.month, t.day + 30));
              if (d != null) setState(() => day = d);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text('${dayNames[day.weekday]} ${day.day}/${day.month}')),
        const SizedBox(height: 14),
        const Text('الشغل اللي هيتقسم', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final j in {...ideas, ...jobs}) FilterChip(label: Text(j), selected: jobs.contains(j), onSelected: (on) => setState(() => on ? jobs.add(j) : jobs.remove(j))),
          ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const Text('حاجة تانية'),
              onPressed: () async {
                final t = await askText(context, 'إيه كمان؟', label: 'الشغل', button: 'ضيف');
                if (t != null && mounted) setState(() => jobs.add(t));
              }),
        ]),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, 'dayoff_add', {'user': user, 'date': isoDay(day), 'jobs': jobs.toList()}, ok: 'العيلة كلها عرفت')) nav.pop();
            },
            child: const Text('قول للعيلة')),
      ]);
}

// ---------------------------------------------------------------- التزامات الشهر
/// حاجة لازم تتدفع: من أقسام الأقساط، والمصروف
typedef Due = ({DateTime day, String title, Object icon, num amount, Json? section, Json? entry, Json? kid});

List<Due> duesOf(Store s, {int days = 31}) {
  final t = dayOf(DateTime.now()), end = DateTime(t.year, t.month, t.day + days);
  final out = <Due>[
    for (final x in s.list('sections').where((x) => x['template'] == 'payments'))
      for (final e in entriesOf(s, x['id']))
        if (e['done'] == 0 && e['due'] != null) (day: DateTime.parse(e['due']), title: e['title'], icon: x['icon'], amount: e['amount'], section: x, entry: e, kid: null),
    if (s.isParent)
      for (final k in s.children)
        if (s.map('purses')['${k['id']}']?['allowance'] case final Json a)
          (day: DateTime.parse(a['due']), title: 'مصروف ${k['name']}', icon: Icons.savings_rounded, amount: a['amount'], section: null, entry: null, kid: k),
  ];
  return out.where((d) => d.day.isBefore(end)).toList()..sort((a, b) => a.day.compareTo(b.day));
}

class DuesPage extends StatelessWidget {
  const DuesPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final all = duesOf(s), total = all.fold<num>(0, (a, d) => a + d.amount), has = s.list('sections').any((x) => x['template'] == 'payments');
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      Panel(
          color: ink,
          child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('عليكم في الـ30 يوم الجايين'),
                Text(money(total), style: figure.copyWith(color: yolk)),
                Text(all.isEmpty ? 'مفيش حاجة ميعادها قرّب' : 'أقرب واحدة ${inDays(daysBetween(DateTime.now(), all.first.day))}: ${all.first.title}'),
              ]))),
      for (final d in all)
        Panel(
            padding: const EdgeInsets.all(12),
            onTap: d.section == null ? () => open(context, s, 'المصروف', (_) => PursePage(s)) : () => openSection(context, s, d.section!),
            child: Line(IconTile(d.icon), d.title, '${money(d.amount)}، ${inDays(daysBetween(DateTime.now(), d.day))}',
                late: !d.day.isAfter(DateTime.now()),
                end: d.entry != null && d.section!['level'] == 2
                    ? TextButton(onPressed: () => finishEntry(context, s, d.section!, d.entry!), child: const Text('اتدفع'))
                    : d.kid != null
                        ? TextButton(onPressed: () => run(context, s, 'allowance_give', {'user': d.kid!['id']}, ok: 'اتسجل'), child: const Text('سلّمته'))
                        : null)),
      if (!has) Empty(s.isManager ? 'اعمل قسم «أقساط واشتراكات» من صفحة البيت: القسط، الكهربا، النت، والجمعية. وكلها هتتجمع هنا' : 'لما مسؤول العيلة يعمل قسم أقساط، هتتجمع هنا'),
    ]);
  }
}
