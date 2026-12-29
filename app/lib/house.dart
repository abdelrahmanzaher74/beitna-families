import 'package:flutter/material.dart';

import 'custom.dart';
import 'khatma.dart';
import 'kitchen.dart';
import 'lessons.dart';
import 'money.dart';
import 'store.dart';
import 'ui.dart';

/// صفحة أي سيكشن، جاهز أو كاستوم
void openSection(BuildContext context, Store s, Json x) {
  final String id = x['id'];
  open(context, s, '${x['icon']} ${x['title']}', (_) {
    // اتقفل عليه وهو جواه
    if (!s.sees(id)) return const Empty('القسم ده مش متاح ليك دلوقتي');
    return switch (id) {
      'money' => MoneyPage(s),
      'fridge' => FridgePage(s),
      'shopping' => ShoppingPage(s),
      'meals' => RecipesPage(s),
      'lessons' => LessonsPage(s),
      _ => CustomPage(s, id),
    };
  });
}

/// سطر واحد بيقول حال السيكشن من غير ما تفتحه
(String, bool) sectionLine(Store s, Json x) {
  switch (x['id']) {
    case 'money':
      final c = s.map('cash');
      final late = c['next_due'] != null && !at(c['next_due']).isAfter(DateTime.now());
      return (late ? 'ميعاد الفلوس جه' : 'الباقي ${money(c['balance'] ?? 0)}', late);
    case 'fridge':
      final n = s.list('items').length;
      return (n == 0 ? 'فاضية' : itemCount(n), false);
    case 'shopping':
      final n = s.list('shopping').where((i) => i['done'] == 0).length;
      return (n == 0 ? 'مفيش ناقص' : 'ناقص $n', n > 0);
    case 'meals':
      final n = s.list('recipes').where((r) => (r['missing'] as List).isEmpty).length;
      final all = s.list('recipes').length;
      return (n > 0 ? '$n تتعمل دلوقتي' : all == 0 ? 'ضيفوا أكلاتكم' : count(all, 'أكلة', 'أكلتين', 'أكلات', 'أكلة واحدة'), false);
    case 'lessons':
      final late = s.list('students').where((st) => st['fee'] > 0 && daysBetween(DateTime.now(), DateTime.parse(st['due'])) <= 0).length;
      final all = count(s.list('students').length, 'اسم', 'اسمين', 'أسامي', 'اسم واحد');
      return (late == 0 ? all : late == 1 ? 'واحد لسه مدفعش' : '$late لسه مدفعوش', late > 0);
  }
  if (x['template'] == 'khatma') return ('${partsDone(Json.from(s.map('khatma')[x['id']]))} من 30', false);
  final all = entriesOf(s, x['id']);
  switch (x['template']) {
    case 'stock':
      final low = all.where((e) => e['qty'] <= e['min_qty']).length;
      return (low == 0 ? itemCount(all.length) : low == 1 ? 'صنف قرب يخلص' : '$low قربوا يخلصوا', low > 0);
    case 'notes':
      return (count(all.length, 'ملاحظة', 'ملاحظتين', 'ملاحظات', 'ملاحظة واحدة'), false);
    case 'list':
      final n = all.where((e) => e['done'] == 0).length;
      return (all.isEmpty ? 'فاضية' : n == 0 ? 'كله خلص' : 'باقي $n', false);
  }
  final late = all.where((e) => e['done'] == 0 && e['due'] != null && daysBetween(DateTime.now(), DateTime.parse(e['due'])) <= 0).length;
  return (late == 0 ? 'مفيش متأخر' : late == 1 ? 'حاجة ميعادها جه' : '$late ميعادهم جه', late > 0);
}

class HousePage extends StatelessWidget {
  const HousePage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final mine = s.list('my_month').fold<num>(0, (a, c) => a + c['total']);
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, box) {
        final cols = (box.maxWidth / 180).floor().clamp(2, 5);
        final cells = [
          for (final x in s.list('sections'))
            _card(context, x['icon'], x['title'], sectionLine(s, x), () => openSection(context, s, x)),
          _card(context, '👛', 'مصروفي', ('الشهر ده ${money(mine)}', false), () => open(context, s, '👛 مصروفي', (_) => MyMoneyPage(s)), private: true),
        ];
        return Column(children: [
          for (var i = 0; i < cells.length; i += cols)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = i; j < i + cols; j++) ...[
                  if (j > i) const SizedBox(width: 10),
                  Expanded(child: j < cells.length ? cells[j] : const SizedBox()),
                ],
              ]),
            ),
        ]);
      }),
      if (s.isManager) ...[
        const SizedBox(height: 6),
        FilledButton.icon(
            onPressed: () => sheet(context, 'قسم جديد', (_) => SectionForm(s)), icon: const Icon(Icons.add), label: const Text('اعمل قسم يخص عيلتكم')),
        TextButton(onPressed: () => open(context, s, 'ترتيب الأقسام', (_) => _ManagePage(s)), child: const Text('رتّب الأقسام واقفل اللي مش محتاجينه')),
      ] else if (s.list('sections').isEmpty)
        const Empty('لسه محدش فتحلك قسم. كلم مسؤول العيلة'),
    ]);
  }

  Widget _card(BuildContext context, String icon, String title, (String, bool) line, VoidCallback onTap, {bool private = false}) => Panel(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(icon, style: const TextStyle(fontSize: 32))),
            if (private) const Tooltip(message: 'بتاعك لوحدك', child: Icon(Icons.lock_outline, size: 18, color: Colors.black38)),
          ]),
          const SizedBox(height: 8),
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          Text(line.$1, style: TextStyle(color: line.$2 ? tomato : Colors.black54, fontWeight: line.$2 ? FontWeight.w600 : null)),
        ]),
      );
}

class _ManagePage extends StatelessWidget {
  const _ManagePage(this.s);
  final Store s;

  @override
  Widget build(BuildContext context) {
    final all = s.list('manage');
    String about(Json x) => [?templates[x['template']]?.$1, if (!x['edit']) 'التعديل مش معاك'].join('، ');
    return ReorderableListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
      header: const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('اسحب عشان ترتّب، ودوس على القسم تغيّر اسمه. القسم المقفول بياناته محفوظة.', style: TextStyle(color: Colors.black54, height: 1.5))),
      onReorderItem: (from, to) {
        final ids = [for (final x in all) x['id']];
        ids.insert(to, ids.removeAt(from));
        run(context, s, 'section_order', {'ids': ids});
      },
      children: [
        for (final x in all)
          Padding(
            key: ValueKey(x['id']),
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Text(x['icon'], style: const TextStyle(fontSize: 26)),
                title: Text(x['title']),
                subtitle: about(x).isEmpty ? null : Text(about(x)),
                trailing: Switch(value: x['enabled'] == 1, onChanged: x['edit'] ? (v) => run(context, s, 'section_update', {'id': x['id'], 'enabled': v}) : null),
                onTap: x['edit'] ? () => sheet(context, 'تعديل القسم', (_) => _RenameForm(s, x)) : null,
              ),
            ),
          ),
      ],
    );
  }
}

class _RenameForm extends StatefulWidget {
  const _RenameForm(this.s, this.x);
  final Store s;
  final Json x;
  @override
  State<_RenameForm> createState() => _RenameFormState();
}

class _RenameFormState extends State<_RenameForm> {
  late final title = TextEditingController(text: widget.x['title']);
  late String icon = widget.x['icon'];
  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: title, maxLength: 30, decoration: const InputDecoration(labelText: 'الاسم', counterText: '')),
        const SizedBox(height: 12),
        IconPicker(icon, (v) => setState(() => icon = v)),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, 'section_update', {'id': widget.x['id'], 'title': title.text, 'icon': icon})) nav.pop();
            },
            child: const Text('حفظ')),
        if (templates.containsKey(widget.x['template']))
          TextButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                if (await askAndRun(context, widget.s, 'نمسح «${widget.x['title']}» وكل اللي جواه عند العيلة كلها؟ مفيش رجوع. لو مالوش لازمة دلوقتي اقفله بس.',
                    'امسح', 'section_delete', {'id': widget.x['id']})) {
                  nav.pop();
                }
              },
              child: const Text('مسح القسم', style: TextStyle(color: tomato))),
      ]);
}
