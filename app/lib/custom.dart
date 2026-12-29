import 'package:flutter/material.dart';

import 'khatma.dart';
import 'store.dart';
import 'ui.dart';

/// القوالب: الاسم، الشرح، الأيقونة، واسم الحاجة الواحدة جواه
const templates = <String, (String, String, String, String)>{
  'chores': ('مهام بنقط', 'مين عليه إيه، وكل مهمة بنقط', '🧹', 'مهمة'),
  'payments': ('أقساط واشتراكات', 'قسط، جمعية، كهربا، نت: كام وإمتى', '💳', 'دفعة'),
  'dates': ('مواعيد ومتابعة', 'دكتور، دوا، صيانة العربية', '📅', 'ميعاد'),
  'stock': ('مخزون', 'أدوية أو منظفات، ونفكّركم لما تقرب تخلص', '📦', 'صنف'),
  'list': ('قايمة', 'حاجات بتعلّم عليها: شنطة السفر، نواقص المدرسة', '✅', 'حاجة'),
  'notes': ('ملاحظات', 'أرقام مهمة، مقاسات، وصفات', '📝', 'ملاحظة'),
  'khatma': ('ختمة العيلة', 'الـ30 جزء بيتقسموا عليكم، وبعدها ختمة جديدة', '🕌', 'جزء'),
};

/// أفكار جاهزة: دوسة بتحط الاسم والأيقونة
const ideas = <String, List<(String, String)>>{
  'chores': [('🧹', 'مهام البيت'), ('🐈', 'رعاية القطة'), ('🌱', 'الزرع')],
  'payments': [('💳', 'أقساط وفواتير'), ('💰', 'الجمعية'), ('📺', 'اشتراكات')],
  'dates': [('💊', 'مواعيد الدكاترة'), ('🚗', 'صيانة العربية'), ('📚', 'الامتحانات')],
  'stock': [('💊', 'صيدلية البيت'), ('🧺', 'المنظفات'), ('👶', 'حاجات البيبي')],
  'list': [('⭐', 'أحلام العيلة'), ('🎬', 'أفلام نشوفها سوا'), ('🧳', 'شنطة السفر'), ('🎒', 'طلبات المدرسة')],
  'notes': [('📝', 'أرقام مهمة'), ('🍲', 'وصفات ماما'), ('👕', 'مقاسات اللبس')],
  'khatma': [('🕌', 'ختمة العيلة'), ('🌙', 'ختمة رمضان')],
};

const icons = ['📌', '🧹', '💳', '📅', '📦', '✅', '📝', '💊', '🚗', '🎒', '🧳', '🐈', '🌱', '🏋️', '📚', '🎮', '⚽', '🧺', '🔧', '💡', '👶', '🕌', '🎁', '💰'];

List<Json> entriesOf(Store s, String id) => List<Json>.from(s.map('entries')[id] ?? const []);

Future<void> finishEntry(BuildContext context, Store s, Json x, Json e) async {
  if (!await run(context, s, 'entry_done', {'id': e['id']}) || !context.mounted) return;
  final msg = switch (x['template']) {
    'payments' => 'اتسجل الدفع',
    'chores' => e['points'] > 0 ? 'برافو، ${pointCount(e['points'])}' : 'برافو',
    _ => 'تمام',
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(msg),
        action: SnackBarAction(label: 'تراجع', onPressed: () => s.act('entry_undo', {'id': e['id']}).ignore())));
}

class IconPicker extends StatelessWidget {
  const IconPicker(this.value, this.onPick, {super.key, this.first = const []});
  final String value;

  /// أيقونات أقرب للشاشة دي، قبل الباقي
  final List<String> first;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final i in {value, ...first, ...icons})
          InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onPick(i),
              child: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: i == value ? cream : mist, borderRadius: BorderRadius.circular(12), border: Border.all(color: i == value ? yolk : Colors.transparent, width: 2)),
                  child: Text(i, style: const TextStyle(fontSize: 22)))),
      ]);
}

/// قسم جديد: القالب الأول، وبعده الاسم ومين يشوفه
class SectionForm extends StatefulWidget {
  const SectionForm(this.s, {super.key});
  final Store s;
  @override
  State<SectionForm> createState() => _SectionFormState();
}

class _SectionFormState extends State<SectionForm> {
  final title = TextEditingController();
  String? tpl;
  String icon = '📌';
  int level = 2;

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (tpl == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('اختار أقرب شكل للي في دماغك', style: faded),
        const SizedBox(height: 8),
        for (final t in templates.entries)
          ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Text(t.value.$3, style: const TextStyle(fontSize: 30)),
              title: Text(t.value.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(t.value.$2),
              onTap: () => setState(() {
                    tpl = t.key;
                    icon = t.value.$3;
                  })),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
          controller: title,
          autofocus: true,
          maxLength: 30,
          decoration: InputDecoration(labelText: 'اسم القسم', counterText: '', helperText: templates[tpl]!.$2, helperMaxLines: 2)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final (i, name) in ideas[tpl]!)
          ActionChip(
              label: Text('$i $name'),
              onPressed: () => setState(() {
                    title.text = name;
                    icon = i;
                  })),
      ]),
      const SizedBox(height: 12),
      IconPicker(icon, (v) => setState(() => icon = v)),
      const Section('مين يستخدمه؟'),
      Pick({2: tpl == 'khatma' ? 'الكل يشارك' : 'الكل يعدّل', 1: 'الكل يشوف بس', 0: 'أنا وصاحب العيلة'}, level, (v) => setState(() => level = v)),
      const Text('تقدر تغيّر صلاحية أي حد لوحده من صفحة العيلة.', style: faded),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await run(context, widget.s, 'section_add', {'title': title.text, 'icon': icon, 'template': tpl, 'member_level': level}, ok: 'القسم جاهز')) {
              nav.pop();
            }
          },
          child: const Text('اعمله')),
      TextButton(onPressed: () => setState(() => tpl = null), child: const Text('شكل تاني')),
    ]);
  }
}

class CustomPage extends StatelessWidget {
  const CustomPage(this.s, this.id, {super.key});
  final Store s;
  final String id;

  @override
  Widget build(BuildContext context) {
    final x = s.section(id)!;
    final String tpl = x['template'], one = templates[tpl]!.$4;
    if (tpl == 'khatma') return KhatmaPage(s, x);
    final edit = x['level'] == 2;
    final all = entriesOf(s, id);
    final open = all.where((e) => e['done'] == 0).toList(), done = all.where((e) => e['done'] == 1).toList();
    final board = Json.from(s.map('board')[id] ?? const {}).entries.toList()..sort((a, b) => (b.value as num).compareTo(a.value));
    final month = tpl == 'payments' ? open.where((e) => e['every_days'] == 30).fold<num>(0, (a, e) => a + e['amount']) : 0;

    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (edit)
        FilledButton.icon(
            onPressed: () => sheet(context, '$one ${tpl == 'dates' || tpl == 'stock' ? 'جديد' : 'جديدة'}', (_) => EntryForm(s, x, null)),
            icon: const Icon(Icons.add),
            label: Text('ضيف $one')),
      const SizedBox(height: 12),
      if (month > 0) Panel(color: leaf, child: Text('الثابت كل شهر: ${money(month)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
      if (board.isNotEmpty)
        Panel(
            color: cream,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('نقط الأسبوع ده', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final b in board)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(children: [
                      Face(s, int.parse(b.key), size: 28),
                      const SizedBox(width: 10),
                      Expanded(child: Text(s.nameOf(int.parse(b.key)))),
                      Text('${b.value}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                    ])),
            ])),
      if (all.isEmpty) Empty(edit ? 'لسه فاضي. ضيف أول $one' : 'لسه فاضي'),
      ..._cards(context, x, open, edit),
      if (done.isNotEmpty) const Section('خلص'),
      ..._cards(context, x, done, edit),
    ]);
  }

  /// القوايم سطور في كارت واحد، والباقي كل واحد كارته
  List<Widget> _cards(BuildContext context, Json x, List<Json> all, bool edit) {
    final cards = [for (final e in all) _card(context, x, e, edit)];
    return x['template'] != 'list' || cards.isEmpty ? cards : [Panel(padding: const EdgeInsets.fromLTRB(14, 4, 6, 4), child: Column(children: cards))];
  }

  Widget _card(BuildContext context, Json x, Json e, bool edit) {
    final String tpl = x['template'];
    final mine = e['person'] == s.myId, done = e['done'] == 1;
    final left = e['due'] == null ? null : daysBetween(DateTime.now(), DateTime.parse(e['due']));
    final late = !done && left != null && left <= (tpl == 'stock' ? 3 : 0);
    final log = List<Json>.from(e['log']);
    final finish = !done && (edit || mine) && const {'dates', 'payments', 'chores'}.contains(tpl);
    void change() => sheet(context, e['title'], (_) => EntryForm(s, x, e));

    if (tpl == 'list') {
      return Material(
        color: Colors.transparent,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Checkbox(value: done, onChanged: edit || mine ? (_) => run(context, s, 'entry_done', {'id': e['id']}) : null),
          title: Text(tidy(e['title']), style: done ? const TextStyle(decoration: TextDecoration.lineThrough, color: pale) : null),
          subtitle: '${e['note']}'.isEmpty ? null : Text(tidy(e['note'])),
          trailing: e['person'] == null ? null : Face(s, e['person'], size: 28),
          onTap: edit ? change : null,
        ),
      );
    }
    return Panel(
      onTap: edit ? change : null,
      color: done ? mist : Colors.white,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(tidy(e['title']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          if (e['amount'] > 0) Text(money(e['amount']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: teal)),
          if (e['points'] > 0) Text(pointCount(e['points']), style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFB07A1E))),
        ]),
        if (left != null && !done)
          Text(
              tpl == 'stock'
                  ? 'الصلاحية ${left < 0 ? 'خلصت' : dateOnly(DateTime.parse(e['due']))}'
                  : '${inDays(left)}${left.abs() > 2 ? ' (${DateTime.parse(e['due']).day}/${DateTime.parse(e['due']).month})' : ''}'
                      '${e['every_days'] > 0 ? '، ${every(e['every_days'])}' : ''}',
              style: TextStyle(color: late ? tomato : soft, fontWeight: late ? FontWeight.w700 : null)),
        if ('${e['note']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tidy(e['note']), style: const TextStyle(height: 1.5))),
        Calls('${e['title']}\n${e['note']}'),
        if (e['person'] != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [Face(s, e['person'], size: 26), const SizedBox(width: 8), Text(mine ? 'باسمك' : 'باسم ${s.nameOf(e['person'])}', style: faded)])),
        if (tpl == 'stock')
          Row(children: [
            Expanded(
                child: Text('${num2(e['qty'])} ${e['unit']}'.trim() + (e['qty'] <= e['min_qty'] ? '، قرب يخلص' : ''),
                    style: TextStyle(fontWeight: FontWeight.w700, color: e['qty'] <= e['min_qty'] ? tomato : teal))),
            if (edit) ...[
              IconButton.filledTonal(
                  tooltip: 'نقص',
                  onPressed: e['qty'] >= 1 ? () => run(context, s, 'entry_qty', {'id': e['id'], 'qty': e['qty'] - 1}) : null,
                  icon: const Icon(Icons.remove)),
              IconButton.filledTonal(
                  tooltip: 'زود', onPressed: () => run(context, s, 'entry_qty', {'id': e['id'], 'qty': e['qty'] + 1}), icon: const Icon(Icons.add)),
              if (s.can('shopping'))
                IconButton(
                    tooltip: 'ضيفه للطلبات',
                    onPressed: () => run(context, s, 'shop_add', {'name': e['title']}, ok: 'اتضاف للطلبات'),
                    icon: const Icon(Icons.add_shopping_cart)),
            ],
          ]),
        if (finish || log.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (finish)
              FilledButton.tonal(onPressed: () => finishEntry(context, s, x, e), child: Text(tpl == 'payments' ? 'اتدفع' : 'خلصت')),
            if (log.isNotEmpty)
              TextButton(
                  onPressed: () => sheet(
                      context,
                      'آخر مرات: ${e['title']}',
                      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            for (final l in log)
                              ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Face(s, l['user']),
                                  title: Text(s.nameOf(l['user'])),
                                  subtitle: Text(when(at(l['at']))),
                                  trailing: l['amount'] > 0 ? Text(money(l['amount'])) : null),
                            if (edit || (mine && log.first['user'] == s.myId))
                              TextButton(
                                  onPressed: () async {
                                    Navigator.pop(c);
                                    await run(context, s, 'entry_undo', {'id': e['id']}, ok: 'رجعنا آخر مرة');
                                  },
                                  child: const Text('رجّع آخر واحدة')),
                          ])),
                  child: Text('آخر مرة ${when(at(log.first['at']))}')),
          ]),
        ],
      ]),
    );
  }
}

class EntryForm extends StatefulWidget {
  const EntryForm(this.s, this.x, this.e, {super.key});
  final Store s;
  final Json x;
  final Json? e;
  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  late final e = widget.e;
  late final String tpl = widget.x['template'];
  late final title = TextEditingController(text: e?['title']);
  late final note = TextEditingController(text: e?['note']);
  late final amount = TextEditingController(text: (e?['amount'] ?? 0) == 0 ? '' : num2(e!['amount']));
  late final qty = TextEditingController(text: e == null ? '1' : num2(e!['qty'] ?? 1));
  late final unit = TextEditingController(text: e?['unit']);
  late final low = TextEditingController(text: (e?['min_qty'] ?? 0) == 0 ? '' : num2(e!['min_qty']));
  late DateTime? due = e?['due'] != null
      ? DateTime.parse(e!['due'])
      : e == null && const {'dates', 'payments'}.contains(tpl)
          ? dayOf(DateTime.now())
          : null;
  late int repeat = e?['every_days'] ?? const {'payments': 30, 'chores': 7}[tpl] ?? 0;
  late int points = e?['points'] ?? (tpl == 'chores' ? 5 : 0);
  late int? person = e?['person'];

  bool get dated => const {'dates', 'payments', 'chores', 'stock'}.contains(tpl);
  bool get repeats => dated && tpl != 'stock';
  bool get owned => const {'dates', 'payments', 'chores', 'list'}.contains(tpl);

  @override
  void dispose() {
    for (final c in [title, note, amount, qty, unit, low]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget numberField(TextEditingController c, String label, {String? help, String? suffix}) => TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 2, suffixText: suffix));

  Future<void> save() async {
    final nav = Navigator.of(context);
    final ok = await run(context, widget.s, 'entry_save', {
      'id': e?['id'], 'section': widget.x['id'], 'title': title.text, 'note': note.text, 'person': person,
      'due': due == null ? null : isoDay(due!), 'every_days': repeats ? repeat : 0, 'points': points,
      'amount': toLatin(amount.text.trim()), 'qty': toLatin(qty.text.trim()), 'unit': unit.text, 'min_qty': toLatin(low.text.trim()),
    });
    if (ok) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    final s = widget.s;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: title, autofocus: e == null, decoration: InputDecoration(labelText: tpl == 'notes' ? 'العنوان' : 'اسم ال${templates[tpl]!.$4}')),
      gap,
      if (tpl == 'payments') ...[numberField(amount, 'المبلغ', suffix: 'جنيه'), gap],
      if (tpl == 'stock') ...[
        Row(children: [
          Expanded(child: numberField(qty, 'الكمية')),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: unit, decoration: const InputDecoration(labelText: 'الوحدة (اختياري)'))),
        ]),
        gap,
        numberField(low, 'نبّهنا لما يوصل لكام؟', help: 'سيبها فاضية من غير تنبيه'),
        gap,
      ],
      if (repeats) ...[
        Pick({for (final d in {0, if (tpl != 'payments') 1, 7, 14, 30, 365, repeat}.toList()..sort()) d: every(d)}, repeat, (v) => setState(() => repeat = v)),
        gap,
      ],
      if (dated) ...[
        OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(context: context, initialDate: due ?? now, firstDate: DateTime(now.year - 5), lastDate: DateTime(now.year + 15));
              if (d != null) setState(() => due = d);
            },
            icon: const Icon(Icons.event),
            label: Text(due != null
                ? '${tpl == 'stock' ? 'الصلاحية' : 'الميعاد'}: ${dayNames[due!.weekday]} ${dateOnly(due!)}'
                : tpl == 'stock'
                    ? 'تاريخ الصلاحية (اختياري)'
                    : repeat == 0
                        ? 'الميعاد (اختياري)'
                        : 'أول ميعاد: النهاردة')),
        if (due != null && (tpl == 'stock' || tpl == 'chores') && repeat == 0) TextButton(onPressed: () => setState(() => due = null), child: const Text('من غير تاريخ')),
        gap,
      ],
      if (tpl == 'chores') ...[
        const Text('بكام نقطة؟'),
        const SizedBox(height: 8),
        Pick({for (final p in {0, 5, 10, 20, points}.toList()..sort()) p: p == 0 ? 'من غير نقط' : '$p'}, points, (v) => setState(() => points = v)),
        gap,
      ],
      if (owned && s.people.length > 1) ...[
        const Text('باسم مين؟'),
        const SizedBox(height: 8),
        Pick<int?>({null: 'أي حد', for (final p in s.people) p['id'] as int: p['name']}, person, (v) => setState(() => person = v)),
        const Text('اللي باسمه بس بيوصله التذكير، ويقدر يخلصها.', style: faded),
        gap,
      ],
      TextField(controller: note, minLines: tpl == 'notes' ? 4 : 1, maxLines: 8, decoration: InputDecoration(labelText: tpl == 'notes' ? 'الملاحظة' : 'ملاحظة (اختياري)')),
      const SizedBox(height: 16),
      FilledButton(onPressed: save, child: const Text('حفظ')),
      if (e != null)
        TextButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await askAndRun(context, s, 'نمسح «${e!['title']}»؟', 'امسح', 'entry_delete', {'id': e!['id']})) nav.pop();
            },
            child: const Text('مسح', style: TextStyle(color: tomato))),
    ]);
  }
}
