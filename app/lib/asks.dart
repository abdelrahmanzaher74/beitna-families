// طلبات الأولاد والرد عليها، والمصروف، والنقط والمكافآت.
import 'package:flutter/material.dart';

import 'custom.dart' show IconPicker, entriesOf;
import 'house.dart' show openSection;
import 'money.dart' show MyMoneyPage;
import 'store.dart';
import 'ui.dart';

/// اللي مستني رد. الخروجة اللي ميعادها عدّى مابقتش محتاجة رد
bool waiting(Json a) => a['status'] == 'open' && (a['until'] == null || at(a['until']).isAfter(DateTime.now()));

/// معاه إذن دلوقتي، أو ميعاده جه ولسه ماقالش «رجعت»
Json? outNow(Store s, int id) => s.list('asks').where((a) => a['user'] == id && a['ask'] == 'outing' && a['status'] == 'yes').firstOrNull;

const _icons = {'outing': Icons.directions_walk_rounded, 'money': Icons.payments_rounded, 'reward': Icons.redeem_rounded};

String askTitle(Store s, Json a) {
  final p = s.person(a['user']), n = s.nameOf(a['user']);
  return switch (a['ask']) {
    'outing' => '$n ${say(p, 'عايز يخرج', 'عايزة تخرج')}',
    'money' => '$n ${say(p, 'محتاج', 'محتاجة')} ${money(a['amount'])}',
    _ => '$n ${say(p, 'عايز يبدّل', 'عايزة تبدّل')} ${pointCount((a['amount'] as num).round())}',
  };
}

String askAbout(Json a) => [
      '${a['title']}',
      if ('${a['who']}'.isNotEmpty) 'مع ${a['who']}',
      if (a['until'] != null) 'لحد ${dayWord(at(a['until'])) == 'النهاردة' ? '' : '${dayWord(at(a['until']))} '}${clock(at(a['until']))}',
    ].join('، ');

/// طلب مستني رد ماما أو بابا
class AskCard extends StatelessWidget {
  const AskCard(this.s, this.a, {super.key});
  final Store s;
  final Json a;

  Future<void> _no(BuildContext context) async {
    final why = await sheet<String>(
        context,
        'مش المرة دي',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('كلمة صغيرة بتفرق. قول ليه:', style: faded),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final x in const ['خليها بكرة', 'الوقت متأخر', 'عندك مذاكرة', 'نتكلم لما أرجع']) ActionChip(label: Text(x), onPressed: () => Navigator.pop(c, x)),
              ]),
              const SizedBox(height: 14),
              OutlinedButton(
                  onPressed: () async {
                    final t = await askText(c, 'ردك', label: 'اكتب السبب', button: 'ابعت');
                    if (t != null && c.mounted) Navigator.pop(c, t);
                  },
                  child: const Text('سبب تاني')),
              TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('من غير سبب')),
            ]));
    if (why != null && context.mounted) await run(context, s, 'ask_answer', {'id': a['id'], 'yes': false, 'note': why}, ok: 'رديت');
  }

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Line(Face(s, a['user'], size: 46), askTitle(s, a), askAbout(a), end: Icon(_icons[a['ask']], color: pale)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: FilledButton(
                    onPressed: () => run(context, s, 'ask_answer', {'id': a['id'], 'yes': true}, ok: a['ask'] == 'money' ? 'اتسجلت في المصروف' : 'رديت بالموافقة'),
                    child: const Text('موافقة'))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton.tonal(onPressed: () => _no(context), child: const FittedBox(child: Text('مش المرة دي')))),
          ]),
        ]),
      );
}

/// طلبي أنا: مستني، أو إذن شغال
class MyAskCard extends StatelessWidget {
  const MyAskCard(this.s, this.a, {super.key});
  final Store s;
  final Json a;
  @override
  Widget build(BuildContext context) {
    final out = a['ask'] == 'outing' && a['status'] == 'yes', late = out && at(a['until']).isBefore(DateTime.now());
    return Panel(
        color: out ? cream : Colors.white,
        child: Line(IconTile(_icons[a['ask']]!, tint: out ? Colors.white : mist), out ? (late ? 'ميعاد رجوعك جه' : 'معاك إذن لحد ${clock(at(a['until']))}') : askAbout(a),
            out ? '${a['title']}' : 'مستني الرد', late: late,
            more: out && late ? const Text('هتتأخر؟ كلمهم طمّنهم.', style: faded) : null,
            end: out
                ? FilledButton(onPressed: () => run(context, s, 'ask_back', {'id': a['id']}, ok: 'حمد الله على السلامة'), child: const Text('رجعت'))
                : TextButton(onPressed: () => run(context, s, 'ask_cancel', {'id': a['id']}), child: const Text('الغي'))));
  }
}

Future<void> askOuting(BuildContext context, Store s) => sheet(context, 'عايز أخرج', (_) => _OutingForm(s));

class _OutingForm extends StatefulWidget {
  const _OutingForm(this.s);
  final Store s;
  @override
  State<_OutingForm> createState() => _OutingFormState();
}

class _OutingFormState extends State<_OutingForm> {
  final title = TextEditingController(), who = TextEditingController();
  late TimeOfDay back = TimeOfDay(hour: (DateTime.now().hour + 3) % 24, minute: 0);

  @override
  void dispose() {
    title.dispose();
    who.dispose();
    super.dispose();
  }

  /// الساعة اللي عدّت النهاردة تبقى بتاعة بكرة: «لحد 12:30 بالليل»
  DateTime get until {
    final now = DateTime.now(), t = DateTime(now.year, now.month, now.day, back.hour, back.minute);
    return t.isAfter(now) ? t : DateTime(now.year, now.month, now.day + 1, back.hour, back.minute);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: title, maxLength: 60, decoration: const InputDecoration(labelText: 'رايح فين؟', counterText: '')),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final x in const ['النادي', 'عند صاحبي', 'الدرس', 'أتمشى']) ActionChip(label: Text(x), onPressed: () => setState(() => title.text = x)),
      ]),
      const SizedBox(height: 12),
      TextField(controller: who, maxLength: 60, decoration: const InputDecoration(labelText: 'مع مين؟ (اختياري)', counterText: '')),
      const SizedBox(height: 14),
      const Text('هترجع إمتى؟', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final h in const [1, 2, 3, 4])
          ChoiceChip(
              label: Text(clock(DateTime(now.year, now.month, now.day, now.hour + h))),
              selected: back == TimeOfDay(hour: (now.hour + h) % 24, minute: 0),
              onSelected: (_) => setState(() => back = TimeOfDay(hour: (now.hour + h) % 24, minute: 0))),
        ActionChip(
            avatar: const Icon(Icons.schedule_rounded, size: 18),
            label: Text(dayWord(until) == 'النهاردة' ? 'لحد ${clock(until)}' : 'لحد ${clock(until)} بكرة'),
            onPressed: () async {
              final t = await showTimePicker(context: context, initialTime: back);
              if (t != null) setState(() => back = t);
            }),
      ]),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await run(context, widget.s, 'ask_add', {'ask': 'outing', 'title': title.text, 'who': who.text, 'until': until.millisecondsSinceEpoch ~/ 1000},
                ok: 'الطلب وصل لـ${widget.s.parents.map((p) => p['name']).join(' و')}')) {
              nav.pop();
            }
          },
          child: const Text('اطلب الإذن')),
    ]);
  }
}

Future<void> askMoney(BuildContext context, Store s) => sheet(context, 'محتاج فلوس', (_) => _MoneyForm(s, null));

/// kid = null: أنا بطلب. غير كده: ماما أو بابا بيزوّدوا لحد
class _MoneyForm extends StatefulWidget {
  const _MoneyForm(this.s, this.kid);
  final Store s;
  final Json? kid;
  @override
  State<_MoneyForm> createState() => _MoneyFormState();
}

class _MoneyFormState extends State<_MoneyForm> {
  final title = TextEditingController(), amount = TextEditingController();
  @override
  void dispose() {
    title.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: amount, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'كام جنيه؟')),
        const SizedBox(height: 12),
        TextField(controller: title, maxLength: 80, decoration: InputDecoration(labelText: widget.kid == null ? 'لإيه؟' : 'عشان إيه؟ (اختياري)', counterText: '')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context), n = toLatin(amount.text), k = widget.kid;
              final ok = k == null
                  ? await run(context, widget.s, 'ask_add', {'ask': 'money', 'title': title.text, 'amount': n}, ok: 'الطلب وصل')
                  : await run(context, widget.s, 'purse_add', {'user': k['id'], 'amount': n, 'note': title.text}, ok: 'اتسجلت، و${k['name']} هيوصله إشعار');
              if (ok) nav.pop();
            },
            child: Text(widget.kid == null ? 'ابعت الطلب' : 'سجّلها')),
      ]);
}

/// كل الطلبات: المستنية فوق، واللي اترد عليها تحت
class AsksPage extends StatelessWidget {
  const AsksPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final all = s.list('asks'), open = all.where(waiting).toList();
    final out = all.where((a) => a['ask'] == 'outing' && a['status'] == 'yes').toList();
    final rest = all.where((a) => !waiting(a) && !out.contains(a)).toList();
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (s.isKid)
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: () => askOuting(context, s), icon: const Icon(Icons.directions_walk_rounded), label: const FittedBox(child: Text('عايز أخرج')))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton.tonalIcon(onPressed: () => askMoney(context, s), icon: const Icon(Icons.payments_rounded), label: const FittedBox(child: Text('محتاج فلوس')))),
        ]),
      if (s.isKid) const SizedBox(height: 12),
      for (final a in open) s.isKid ? MyAskCard(s, a) : AskCard(s, a),
      if (out.isNotEmpty && !s.isKid) const Section('برا دلوقتي بإذن'),
      for (final a in out)
        s.isKid
            ? MyAskCard(s, a)
            : Panel(
                child: Line(Face(s, a['user'], size: 46), s.nameOf(a['user']), askAbout(a),
                    late: at(a['until']).isBefore(DateTime.now()),
                    end: TextButton(onPressed: () => run(context, s, 'ask_back', {'id': a['id']}), child: Text(say(s.person(a['user']), 'رجع', 'رجعت'))))),
      if (all.isEmpty)
        Empty(s.isKid
            ? 'اكتب رايح فين ومع مين وهترجع إمتى، وماما وبابا هيردوا من هنا'
            : s.children.isEmpty
                ? 'لما الأولاد يدخلوا، طلبات الخروج والفلوس هتيجي هنا'
                : 'مفيش طلبات. أول ما حد من الأولاد يطلب حاجة هتلاقيها هنا'),
      if (rest.isNotEmpty) const Section('آخر أسبوع'),
      for (final a in rest)
        Panel(
            padding: const EdgeInsets.all(12),
            child: Line(s.isKid ? IconTile(_icons[a['ask']]!) : Face(s, a['user'], size: 44), s.isKid ? '${a['title']}' : askTitle(s, a), [
              if (!s.isKid) '${a['title']}',
              switch (a['status']) {
                'yes' => '${s.nameOf(a['by'])} ${say(s.person(a['by']), 'وافق', 'وافقت')}',
                'back' => 'رجوع بالسلامة ${when(at(a['closed']))}',
                'no' => '${s.nameOf(a['by'])}: ${'${a['answer']}'.isEmpty ? 'مش المرة دي' : a['answer']}',
                _ => 'الميعاد عدّى',
              },
            ].join('، '))),
    ]);
  }
}

// ---------------------------------------------------------------- المصروف
String allowanceLine(Json? a) => a == null ? 'لسه مفيش مصروف محدد' : '${money(a['amount'])} ${every(a['every'])}، الجاي ${inDays(daysBetween(DateTime.now(), DateTime.parse(a['due'])))}';
bool allowanceDue(Json? a) => a != null && !DateTime.parse(a['due']).isAfter(DateTime.now());

class PursePage extends StatelessWidget {
  const PursePage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) => PageList(store: s, children: [
        const SizedBox(height: 8),
        if (s.isKid) ..._mine(context) else if (s.children.isEmpty) const Empty('لما الأولاد يدخلوا، مصروف كل واحد هيبقى هنا بميعاده'),
        if (!s.isKid)
          for (final k in s.children) _kid(context, k),
      ]);

  List<Widget> _mine(BuildContext context) {
    final x = Json.from(s.map('purses')['${s.myId}']);
    return [
      Panel(
          color: ink,
          child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('معاك دلوقتي'),
                Text(money(s.state!['my_left'] ?? 0), style: figure.copyWith(color: yolk)),
                Text(allowanceLine(x['allowance'])),
              ]))),
      Row(children: [
        Expanded(child: FilledButton(onPressed: () => askMoney(context, s), child: const FittedBox(child: Text('محتاج فلوس')))),
        const SizedBox(width: 10),
        Expanded(child: OutlinedButton(onPressed: () => open(context, s, 'مصاريفي', (_) => MyMoneyPage(s)), child: const FittedBox(child: Text('صرفت إيه؟')))),
      ]),
      const Padding(padding: EdgeInsets.fromLTRB(4, 10, 4, 0), child: Text('اللي بتكتبه في مصاريفك محدش بيشوفه غيرك، ولا حتى ماما وبابا.', style: faded)),
      const Section('اللي وصلك'),
      _got(context, x),
    ];
  }

  Widget _got(BuildContext context, Json x) {
    final got = List<Json>.from(x['got']);
    if (got.isEmpty) return const Empty('لسه مفيش حاجة متسجلة');
    return Panel(padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), child: _rows(context, got));
  }

  Widget _rows(BuildContext context, List<Json> got) => Column(children: [
      for (final g in got.take(12))
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Expanded(child: Text('${'${g['note']}'.isEmpty ? 'زيادة' : g['note']}، ${dayWord(at(g['at']))} من ${s.nameOf(g['by'])}')),
              Text(money(g['amount']), style: const TextStyle(fontWeight: FontWeight.w800)),
              if (s.isParent)
                IconButton(
                    tooltip: 'مسح',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 20, color: pale),
                    onPressed: () => askAndRun(context, s, 'نمسح ${money(g['amount'])} دي من الحساب؟', 'امسح', 'purse_delete', {'id': g['id']})),
            ])),
      ]);

  Widget _kid(BuildContext context, Json k) {
    final x = Json.from(s.map('purses')['${k['id']}'] ?? const {'allowance': null, 'got': [], 'month': 0}), a = x['allowance'] as Json?;
    if (!s.isParent) return const SizedBox();
    final got = List<Json>.from(x['got']);
    return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Line(Face(s, k['id'], size: 46), k['name'], allowanceLine(a), late: allowanceDue(a), more: Text('الشهر ده: ${money(x['month'])}', style: faded)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 6, children: [
          if (a != null) FilledButton(onPressed: () => run(context, s, 'allowance_give', {'user': k['id']}, ok: 'اتسجل، و${k['name']} ${say(k, 'هيوصله', 'هيوصلها')} إشعار'), child: Text('سلّمت ${money(a['amount'])}')),
          OutlinedButton(onPressed: () => sheet(context, 'مصروف ${k['name']}', (_) => _AllowanceForm(s, k, a)), child: Text(a == null ? 'حدد المصروف' : 'غيّره')),
          OutlinedButton(onPressed: () => sheet(context, 'فلوس زيادة لـ${k['name']}', (_) => _MoneyForm(s, k)), child: const Text('زيادة')),
        ]),
        if (got.isNotEmpty) ...[const Divider(height: 28), _rows(context, got)],
      ]));
  }
}

class _AllowanceForm extends StatefulWidget {
  const _AllowanceForm(this.s, this.kid, this.now);
  final Store s;
  final Json kid;
  final Json? now;
  @override
  State<_AllowanceForm> createState() => _AllowanceFormState();
}

class _AllowanceFormState extends State<_AllowanceForm> {
  late final amount = TextEditingController(text: widget.now == null ? '' : num2(widget.now!['amount']));
  late int days = widget.now?['every'] ?? 7;
  late DateTime due = widget.now == null ? dayOf(DateTime.now()) : DateTime.parse(widget.now!['due']);

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> save(String n) async {
    final nav = Navigator.of(context);
    if (await run(context, widget.s, 'allowance_set', {'user': widget.kid['id'], 'amount': n, 'every_days': days, 'due': isoDay(due)}, ok: 'اتحفظ، وهنفكّركم في ميعاده')) nav.pop();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'كام جنيه؟')),
        const SizedBox(height: 12),
        Pick({for (final d in {1, 7, 14, 30, days}.toList()..sort()) d: every(d)}, days, (v) => setState(() => days = v)),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: () async {
              final t = dayOf(DateTime.now());
              final d = await showDatePicker(context: context, initialDate: due.isBefore(t) ? t : due, firstDate: t, lastDate: DateTime(t.year, t.month + 2, t.day));
              if (d != null) setState(() => due = d);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text('المرة الجاية ${dayWord(due)}')),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => save(toLatin(amount.text)), child: const Text('حفظ')),
        if (widget.now != null) TextButton(onPressed: () => save('0'), child: const Text('وقّف المصروف', style: TextStyle(color: tomato))),
      ]);
}

// ---------------------------------------------------------------- النقط والمكافآت
Future<void> giveBonus(BuildContext context, Store s, Json kid) => sheet(context, 'نقط لـ${kid['name']}', (_) => _BonusForm(s, kid));

class _BonusForm extends StatefulWidget {
  const _BonusForm(this.s, this.kid);
  final Store s;
  final Json kid;
  @override
  State<_BonusForm> createState() => _BonusFormState();
}

class _BonusFormState extends State<_BonusForm> {
  final note = TextEditingController();
  int points = 10;
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Pick(const {5: '5', 10: '10', 20: '20', 50: '50'}, points, (v) => setState(() => points = v)),
        const SizedBox(height: 12),
        TextField(controller: note, maxLength: 100, decoration: const InputDecoration(labelText: 'على إيه؟', counterText: '', helperText: 'مثلًا: ساعدت أختك من غير ما حد يقول')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, 'bonus_add', {'user': widget.kid['id'], 'points': points, 'note': note.text}, ok: 'وصلت ⭐')) nav.pop();
            },
            child: const Text('ابعتها')),
      ]);
}

class RewardsPage extends StatelessWidget {
  const RewardsPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final points = s.map('points'), rewards = s.list('rewards'), mine = (points['${s.myId}'] ?? 0) as int;
    final chores = s.list('sections').where((x) => x['template'] == 'chores').toList();
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (s.isKid)
        Panel(
            color: cream,
            child: Row(children: [
              const Icon(Icons.star_rounded, size: 46, color: Color(0xFFF2B21C)),
              const SizedBox(width: 10),
              Text('$mine', style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, height: 1.2)),
              const SizedBox(width: 10),
              const Expanded(child: Text('نقطة معاك. اختار هتبدّلهم بإيه')),
            ])),
      if (s.isParent)
        for (final k in s.children)
          Panel(
              padding: const EdgeInsets.all(12),
              child: Line(Face(s, k['id'], size: 44), k['name'], pointCount(points['${k['id']}'] ?? 0),
                  end: FilledButton.tonalIcon(onPressed: () => giveBonus(context, s, k), icon: const Icon(Icons.star_rounded, color: Color(0xFFE0A200)), label: const Text('زوّد')))),
      Section('المكافآت', action: s.isParent ? TextButton(onPressed: () => sheet(context, 'مكافأة جديدة', (_) => _RewardForm(s, null)), child: const Text('ضيف')) : null),
      if (rewards.isEmpty) Empty(s.isParent ? 'حط حاجات الأولاد يحبوها، من غير فلوس لو أمكن: يختار الفيلم، يسهر ساعة، خروجة معاك لوحدكم' : 'لسه ماما وبابا ماحطوش مكافآت. اطلب منهم'),
      for (final r in rewards)
        Panel(
            onTap: s.isParent ? () => sheet(context, 'تعديل المكافأة', (_) => _RewardForm(s, r)) : null,
            child: Line(IconTile(r['icon'], tint: cream), r['title'], s.isKid && mine < r['points'] ? 'فاضلك ${pointCount(r['points'] - mine)}' : pointCount(r['points']),
                more: s.isKid
                    ? Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(value: (mine / r['points']).clamp(0, 1).toDouble(), minHeight: 8, borderRadius: BorderRadius.circular(4), backgroundColor: mist, color: const Color(0xFFF2B21C)))
                    : null,
                end: s.isKid && mine >= r['points'] ? FilledButton(onPressed: () => run(context, s, 'ask_add', {'ask': 'reward', 'reward': r['id']}, ok: 'الطلب وصل لماما وبابا'), child: const Text('بدّل')) : null)),
      const Section('النقط بتيجي منين؟'),
      for (final x in chores)
        LinkCard(x['icon'], x['title'], 'كل مهمة بتخلص نقطها بتتحسب: ${count(entriesOf(s, x['id']).where((e) => e['done'] == 0).length, 'مهمة', 'مهمتين', 'مهام', 'مهمة واحدة')}',
            onTap: () => openSection(context, s, x)),
      if (chores.isEmpty) Empty(s.isManager ? 'اعملوا قسم «مهام بنقط» من صفحة البيت، وحطوا نقط لكل مهمة' : 'لما يبقى فيه قسم مهام، نقط كل مهمة هتتحسب هنا'),
    ]);
  }
}

class _RewardForm extends StatefulWidget {
  const _RewardForm(this.s, this.r);
  final Store s;
  final Json? r;
  @override
  State<_RewardForm> createState() => _RewardFormState();
}

class _RewardFormState extends State<_RewardForm> {
  late final title = TextEditingController(text: widget.r?['title']);
  late final points = TextEditingController(text: '${widget.r?['points'] ?? 50}');
  late String icon = widget.r?['icon'] ?? '🎁';
  @override
  void dispose() {
    title.dispose();
    points.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: title, maxLength: 60, decoration: const InputDecoration(labelText: 'المكافأة', counterText: '')),
        const SizedBox(height: 8),
        if (widget.r == null)
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final (i, t, n) in const [('🎬', 'أختار فيلم السهرة', 30), ('🎮', 'ساعة لعب زيادة', 40), ('🍕', 'خروجة معاك لوحدنا', 150), ('🛌', 'أسهر ساعة زيادة', 50)])
              ActionChip(
                  label: Text('$i $t'),
                  onPressed: () => setState(() {
                        title.text = t;
                        points.text = '$n';
                        icon = i;
                      })),
          ]),
        const SizedBox(height: 12),
        TextField(controller: points, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'بكام نقطة؟')),
        const SizedBox(height: 12),
        IconPicker(icon, (v) => setState(() => icon = v)),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, 'reward_save', {'id': widget.r?['id'], 'title': title.text, 'icon': icon, 'points': toLatin(points.text)})) nav.pop();
            },
            child: const Text('حفظ')),
        if (widget.r != null)
          TextButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                if (await askAndRun(context, widget.s, 'نشيل «${widget.r!['title']}»؟', 'شيلها', 'reward_delete', {'id': widget.r!['id']})) nav.pop();
              },
              child: const Text('شيل المكافأة', style: TextStyle(color: tomato))),
      ]);
}
