import 'package:flutter/material.dart';

import 'notifs.dart' show parseSlot;
import 'store.dart';
import 'ui.dart';

String slotTime(String t) => clock(parseSlot(DateTime.now(), t));

/// الأيام اللي في نفس الساعة في سطر واحد: «الاتنين والخميس 5:00 م»
List<String> slotLines(List<Json> slots) {
  final by = <String, List<int>>{};
  for (final x in slots) {
    by.putIfAbsent(x['time'], () => []).add(x['day']);
  }
  return [
    for (final e in by.entries)
      '${e.value.toSet().length == 7 ? 'كل يوم' : e.value.map((d) => dayNames[d]).join(' و')} ${slotTime(e.key)}',
  ];
}

class LessonsPage extends StatelessWidget {
  const LessonsPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final students = s.list('students'), edit = s.can('lessons');
    final today = DateTime.now().weekday;
    final sessions = [
      for (final st in students)
        for (final sl in List<Json>.from(st['slots']))
          if (sl['day'] == today) (st, sl['time'] as String)
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (edit)
        FilledButton.icon(
            onPressed: () => sheet(context, 'اسم جديد', (_) => _StudentForm(s, null)), icon: const Icon(Icons.person_add_alt), label: const Text('ضيف طالب')),
      const Section('حصص النهاردة'),
      if (sessions.isEmpty) const Empty('مفيش حصص النهاردة'),
      for (final (st, t) in sessions)
        Panel(
            color: leaf,
            child: Row(children: [
              Text(slotTime(t), style: const TextStyle(fontWeight: FontWeight.w800, color: teal)),
              const SizedBox(width: 16),
              Expanded(child: Text(st['name'], style: Theme.of(context).textTheme.titleMedium)),
            ])),
      const Section('كل الطلاب'),
      if (students.isEmpty) const Empty('ضيف كل طالب باسمه ومواعيده واشتراكه، وهنفكّرك قبل كل حصة بنص ساعة'),
      for (final st in students) _card(context, st),
    ]);
  }

  Widget _card(BuildContext context, Json st) {
    final slots = List<Json>.from(st['slots']);
    final payments = List<Json>.from(st['payments']);
    final due = DateTime.parse(st['due']);
    final left = daysBetween(DateTime.now(), due);
    final free = st['fee'] == 0;
    final mustPay = !free && left <= 0, edit = s.can('lessons');
    return Panel(
      onTap: !edit ? null : () => sheet(context, 'بيانات ${st['name']}', (_) => _StudentForm(s, st)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(st['name'], style: Theme.of(context).textTheme.titleMedium)),
          if (!free)
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                    color: mustPay ? blush : leaf,
                    borderRadius: BorderRadius.circular(20)),
                child: Text(mustPay ? 'لسه مدفعش' : 'دافع',
                    style: TextStyle(color: mustPay ? tomato : teal, fontWeight: FontWeight.w700))),
        ]),
        for (final t in slotLines(slots)) Text(t),
        if (!free)
          Text(
              '${money(st['fee'])} ${every(st['every_days'])}، '
              'الدفع الجاي ${due.day}/${due.month}${left < 0 ? ' (${inDays(left)})' : ''}',
              style: const TextStyle(color: soft)),
        if ((st['notes'] as String).isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('📝 ${tidy(st['notes'])}')),
        Calls(st['notes']),
        if (!free && edit)
          Wrap(spacing: 8, children: [
            FilledButton.tonal(
                onPressed: () => run(context, s, 'student_pay', {'id': st['id']}, ok: 'اتسجل دفع ${st['name']}'),
                child: const Text('دفع')),
            if (payments.isNotEmpty)
              TextButton(
                  onPressed: () async {
                    if (await confirm(context, 'نلغي آخر دفعة لـ${st['name']}؟', 'الغي') && context.mounted) {
                      await run(context, s, 'student_unpay', {'id': st['id']});
                    }
                  },
                  child: Text('آخر دفعة ${when(at(payments.first['at']))}')),
          ]),
      ]),
    );
  }
}

class _StudentForm extends StatefulWidget {
  const _StudentForm(this.s, this.st);
  final Store s;
  final Json? st;
  @override
  State<_StudentForm> createState() => _StudentFormState();
}

class _StudentFormState extends State<_StudentForm> {
  late final st = widget.st;
  late final name = TextEditingController(text: st?['name']);
  late final fee = TextEditingController(text: st == null ? '' : num2(st!['fee']));
  late final notes = TextEditingController(text: st?['notes']);
  late final slots = [for (final x in List<Json>.from(st?['slots'] ?? const [])) Json.from(x)];
  late int days = st?['every_days'] ?? 30;
  late DateTime due = st == null ? dayOf(DateTime.now()) : DateTime.parse(st!['due']);

  @override
  void dispose() {
    for (final c in [name, fee, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> pickTime(Json sl) async {
    final d = parseSlot(DateTime.now(), sl['time']);
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(d));
    if (t != null) {
      setState(() => sl['time'] = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم الطالب')),
        Section('المواعيد',
            action: TextButton.icon(
                onPressed: () => setState(() => slots.add({'day': DateTime.now().weekday, 'time': '17:00'})),
                icon: const Icon(Icons.add),
                label: const Text('ميعاد'))),
        for (final sl in slots)
          Row(children: [
            DropdownButton<int>(
                value: sl['day'],
                items: [for (final d in [6, 7, 1, 2, 3, 4, 5]) DropdownMenuItem(value: d, child: Text(dayNames[d]))],
                onChanged: (v) => setState(() => sl['day'] = v)),
            const SizedBox(width: 12),
            OutlinedButton(onPressed: () => pickTime(sl), child: Text(slotTime(sl['time']))),
            const Spacer(),
            IconButton(tooltip: 'شيل', onPressed: () => setState(() => slots.remove(sl)), icon: const Icon(Icons.close)),
          ]),
        const Section('الاشتراك'),
        TextField(
            controller: fee,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'بيدفع كام؟', helperText: 'سيبها فاضية لو من غير فلوس', suffixText: 'جنيه')),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          for (final e in {7: 'كل أسبوع', 14: 'كل أسبوعين', 30: 'كل شهر'}.entries)
            ChoiceChip(label: Text(e.value), selected: days == e.key, onSelected: (_) => setState(() => days = e.key)),
        ]),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                  context: context,
                  initialDate: due,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(DateTime.now().year + 5));
              if (d != null) setState(() => due = d);
            },
            icon: const Icon(Icons.event),
            label: Text('ميعاد الدفع الجاي: ${due.day}/${due.month}/${due.year}')),
        const SizedBox(height: 12),
        TextField(controller: notes, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'ملاحظات: وصل لفين، محتاج يراجع إيه')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              final f = toLatin(fee.text.trim());
              if (await run(context, widget.s, 'student_save', {
                'id': st?['id'], 'name': name.text, 'slots': slots, 'fee': f.isEmpty ? 0 : f,
                'every_days': days, 'due': isoDay(due), 'notes': notes.text,
              })) {
                nav.pop();
              }
            },
            child: const Text('حفظ')),
        if (st != null)
          TextButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                if (await confirm(context, 'نمسح ${st!['name']} وكل دفعاته؟', 'امسح') &&
                    context.mounted &&
                    await run(context, widget.s, 'student_delete', {'id': st!['id']})) {
                  nav.pop();
                }
              },
              child: const Text('مسح الطالب', style: TextStyle(color: tomato))),
      ]);
}
