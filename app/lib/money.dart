import 'package:flutter/material.dart';

import 'store.dart';
import 'ui.dart';

const homeCategories = ['أكل وطلبات', 'فواتير', 'مواصلات', 'علاج', 'لبس', 'مدارس', 'تاني'];
const myCategories = ['أكل برا', 'مواصلات', 'خروج', 'نت ورصيد', 'دراسة', 'تاني'];
const _icons = {
  'أكل وطلبات': '🛒', 'فواتير': '🧾', 'مواصلات': '🚕', 'علاج': '💊', 'لبس': '👕', 'مدارس': '🎒', //
  'أكل برا': '🍔', 'خروج': '🎬', 'نت ورصيد': '📶', 'دراسة': '📚',
};

/// كارت فلوس البيت: فاضل كام، ومتى المرة الجاية
class CashCard extends StatelessWidget {
  const CashCard(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final cash = s.map('cash'), last = cash['last'] as Json?;
    final int days = cash['cycle_days'];
    final next = cash['next_due'] == null ? null : at(cash['next_due']);
    final late = next != null && !next.isAfter(DateTime.now());
    final edit = s.can('money');

    Future<void> take() async {
      final t = await askText(context, 'فلوس البيت وصلت', label: 'المبلغ', number: true, button: 'سجّلها');
      if (t == null || !context.mounted) return;
      if (await run(context, s, 'cash_take', {'amount': t}) && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(days == 0 ? 'اتسجلت' : 'اتسجلت، وهنفكّرك ${inDays(days)}'),
            action: SnackBarAction(label: 'تراجع', onPressed: () => s.act('cash_undo').ignore())));
      }
    }

    Future<void> cycle() async {
      final v = await sheet<int>(
          context,
          'فلوس البيت بتيجي كل قد إيه؟',
          (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final d in {4, 7, 14, 30, days}.toList()..sort())
                  if (d > 0)
                    ListTile(
                        title: Text(every(d)),
                        subtitle: d == 30 ? const Text('30 يوم من آخر مرة') : null,
                        trailing: d == days ? const Icon(Icons.check, color: teal) : null,
                        onTap: () => Navigator.pop(c, d)),
                ListTile(title: const Text('عدد أيام تاني'), onTap: () => Navigator.pop(c, -1)),
                ListTile(title: const Text('من غير تذكير'), trailing: days == 0 ? const Icon(Icons.check, color: teal) : null, onTap: () => Navigator.pop(c, 0)),
              ]));
      if (v == null || !context.mounted) return;
      final pick = v == -1 ? await askText(context, 'كل كام يوم؟', label: 'عدد الأيام', number: true) : '$v';
      if (pick != null && context.mounted) await run(context, s, 'cycle_set', {'days': pick});
    }

    return Panel(
      color: late ? yolk : teal,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: late ? ink : Colors.white),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('الباقي من فلوس البيت'),
          Text(money(cash['balance']), style: figure),
          if (last == null)
            const Text('سجّل أول مرة تيجي فيها فلوس البيت، وإحنا هنعدّ الأيام ونفكّرك')
          else ...[
            Text('اتسجل ${money(last['amount'])} ${when(at(last['at']))} باسم ${s.nameOf(last['user'])}، واتصرف منهم ${money(cash['cycle_spent'])}'),
            const SizedBox(height: 4),
            if (next != null) Text(late ? 'ميعاد فلوس البيت جه' : 'المرة الجاية ${dayWord(next)}', style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
          if (edit) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: late ? teal : Colors.white, foregroundColor: late ? Colors.white : ink),
                  onPressed: take,
                  child: const Text('الفلوس وصلت')),
              TextButton(
                  style: TextButton.styleFrom(foregroundColor: late ? ink : Colors.white),
                  onPressed: cycle,
                  child: Text(days == 0 ? 'من غير تذكير' : every(days))),
            ]),
          ],
        ]),
      ),
    );
  }
}

class MoneyPage extends StatelessWidget {
  const MoneyPage(this.s, {super.key});
  final Store s;
  @override
  Widget build(BuildContext context) => PageList(store: s, children: [
        const SizedBox(height: 8),
        CashCard(s),
        const SizedBox(height: 8),
        ..._spending(context, s, 'expenses', 'month', 'expense_add', 'expense_delete', homeCategories, s.can('money'), 'لسه مفيش مصاريف'),
      ]);
}

/// مصروف كل واحد لنفسه. السيرفر مابيبعتوش لحد تاني، ولا حتى لصاحب العيلة.
class MyMoneyPage extends StatelessWidget {
  const MyMoneyPage(this.s, {super.key});
  final Store s;
  @override
  Widget build(BuildContext context) => PageList(store: s, children: [
        const SizedBox(height: 8),
        ..._spending(context, s, 'my_expenses', 'my_month', 'my_expense_add', 'my_expense_delete', myCategories, true,
            'لسه مفيش مصاريف. اللي هتسجله هنا محدش غيرك هيشوفه'),
      ]);
}

List<Widget> _spending(BuildContext context, Store s, String listKey, String monthKey, String add, String remove, List<String> categories, bool edit, String empty) {
  final cats = s.list(monthKey), list = s.list(listKey);
  final total = cats.fold<num>(0, (a, c) => a + c['total']);
  return [
    if (edit)
      FilledButton.icon(
          onPressed: () => sheet(context, 'مصروف جديد', (_) => _ExpenseForm(s, add, categories)), icon: const Icon(Icons.add), label: const Text('سجّل مصروف')),
    Section('الشهر ده: ${money(total)}'),
    if (cats.isNotEmpty)
      Panel(
          child: Column(children: [
        for (final c in cats)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              Row(children: [Expanded(child: Text('${_icons[c['category']] ?? '📌'} ${c['category']}')), Text(money(c['total']), style: const TextStyle(fontWeight: FontWeight.w700))]),
              const SizedBox(height: 4),
              LinearProgressIndicator(value: total == 0 ? 0 : c['total'] / total, minHeight: 8, borderRadius: BorderRadius.circular(4), backgroundColor: mist),
            ]),
          ),
      ])),
    const Section('آخر المصاريف'),
    if (list.isEmpty) Empty(empty),
    if (list.isNotEmpty)
      Panel(
          padding: const EdgeInsets.fromLTRB(4, 6, 14, 6),
          child: Column(children: [
            for (final e in list)
              Padding(
                padding: EdgeInsets.fromLTRB(edit ? 0 : 10, 8, 0, 8),
                child: Line(
                    IconTile(_icons[e['category']] ?? '📌', size: 40),
                    (e['note'] as String).isEmpty ? e['category'] : e['note'],
                    [if (listKey == 'expenses') s.nameOf(e['user']), if ((e['note'] as String).isNotEmpty) e['category'], when(at(e['at']))].join('، '),
                    end: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(money(e['amount']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      if (edit)
                        IconButton(
                            tooltip: 'مسح',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded, size: 20, color: pale),
                            onPressed: () => askAndRun(context, s, 'نمسح المصروف ده؟', 'امسح', remove, {'id': e['id']})),
                    ])),
              ),
          ])),
  ];
}

class _ExpenseForm extends StatefulWidget {
  const _ExpenseForm(this.s, this.action, this.categories);
  final Store s;
  final String action;
  final List<String> categories;
  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  final amount = TextEditingController(), note = TextEditingController();
  late final cats = widget.categories;
  late String cat = cats.first;

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'المبلغ', suffixText: 'جنيه')),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final c in cats)
            ChoiceChip(label: Text(c), selected: c == cat, onSelected: (_) => setState(() => cat = c)),
        ]),
        const SizedBox(height: 12),
        TextField(controller: note, decoration: const InputDecoration(labelText: 'على إيه؟ (اختياري)')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, widget.action,
                  {'amount': toLatin(amount.text.trim()), 'category': cat, 'note': note.text})) {
                nav.pop();
              }
            },
            child: const Text('سجّل')),
      ]);
}
