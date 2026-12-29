import 'dart:math';

import 'package:flutter/material.dart';

import 'book.dart';
import 'custom.dart';
import 'house.dart';
import 'lessons.dart';
import 'moments.dart';
import 'paper.dart';
import 'store.dart';
import 'together.dart';
import 'tree.dart';
import 'ui.dart';

const gatherAnswers = {'yes': 'هاكل معاكم', 'late': 'هتأخر، سيبولي', 'no': 'مش هقدر'};

class TodayPage extends StatelessWidget {
  const TodayPage(this.s, this.goTo, {super.key});
  final Store s;
  final ValueChanged<int> goTo;

  @override
  Widget build(BuildContext context) {
    final posts = s.list('posts');
    final lunch = posts.where((p) => p['kind'] == 'lunch' && daysBetween(at(p['at']), DateTime.now()) == 0).firstOrNull;
    // طلبات مستنياني أنا
    final asked = posts.where((p) => p['kind'] == 'request' && p['done_by'] == null && p['sender'] != s.myId).toList();
    final rest = posts.where((p) => p != lunch && !asked.contains(p)).toList();
    final todo = _todo(context);

    return PageList(store: s, children: [
      const SizedBox(height: 4),
      QuietCard(s, onlyRunning: true),
      _WeekCard(s),
      if (paperWeek(s) != null && const [DateTime.saturday, DateTime.sunday].contains(DateTime.now().weekday))
        Panel(
            onTap: () => openPaper(context, s),
            child: const Row(children: [
              Text('🗞️', style: TextStyle(fontSize: 28)),
              SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('جريدة الأسبوع نزلت', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                Text('شوفوا عملتوا إيه سوا الأسبوع اللي فات', style: faded),
              ])),
              Icon(Icons.chevron_right, color: Colors.black38),
            ])),
      if (yearEnding(bookYears(s), DateTime.now()) case final y?) BookCard(s, year: y),
      if (s.people.length == 1)
        Panel(
            color: cream,
            onTap: () => goTo(3),
            child: const Row(children: [
              Expanded(child: Text('ادعي أول واحد من العيلة عشان الشجرة تبدأ تكبر', style: TextStyle(fontWeight: FontWeight.w600, height: 1.5))),
              Icon(Icons.chevron_right),
            ])),
      if (asked.isNotEmpty) const Section('مطلوب منك'),
      for (final p in asked) _request(context, p),
      _MealCard(s, lunch),
      MoodCard(s),
      QuestionCard(s),
      if (todo.isNotEmpty) const Section('ماتنسوش'),
      if (todo.isNotEmpty) Panel(child: Column(children: todo)),
      Section('كلام العيلة',
          action: Wrap(spacing: 4, children: [
            TextButton(onPressed: () => _message(context), child: const Text('رسالة')),
            TextButton(onPressed: () => _ask(context), child: const Text('اطلب حاجة')),
          ])),
      if (rest.isEmpty) const Empty('لسه مفيش رسايل. قول لهم صباح الخير'),
      for (final p in rest) _post(context, p),
    ]);
  }

  Future<void> _message(BuildContext context) async {
    final t = await askText(context, 'رسالة للعيلة', label: 'اكتب رسالتك', button: 'ابعت', lines: 3);
    if (t != null && context.mounted) await run(context, s, 'post', {'kind': 'message', 'text': t}, ok: 'اتبعتت');
  }

  Future<void> _ask(BuildContext context) async {
    final others = s.people.where((p) => p['id'] != s.myId).toList();
    if (others.isEmpty) return toast(context, 'ادعي حد من العيلة الأول');
    final who = await sheet<int>(
        context,
        'الطلب من مين؟',
        (c) => Column(children: [
              for (final p in others) ListTile(leading: Face(s, p['id']), title: Text(p['name']), onTap: () => Navigator.pop(c, p['id'])),
              ListTile(leading: const Icon(Icons.groups_outlined, size: 34), title: const Text('أي حد فاضي'), onTap: () => Navigator.pop(c, 0)),
            ]));
    if (who == null || !context.mounted) return;
    final t = await askText(context, 'الطلب إيه؟', label: 'مثلًا: هات عيش وأنت راجع', button: 'ابعت');
    if (t != null && context.mounted) {
      await run(context, s, 'post', {'kind': 'request', 'text': t, 'target': who == 0 ? null : who}, ok: 'اتبعتت');
    }
  }

  /// كل اللي ميعاده جه، من كل الأقسام، في مكان واحد
  List<Widget> _todo(BuildContext context) {
    final out = <(int, Widget)>[];
    void add(int left, String icon, String title, String sub, {VoidCallback? onTap, Widget? trailing, String? hint}) => out.add((
          left,
          ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Text(icon, style: const TextStyle(fontSize: 26)),
              title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text.rich(TextSpan(text: sub, style: TextStyle(color: left < 0 ? tomato : Colors.black54), children: [
                if (hint != null) TextSpan(text: '\n$hint', style: const TextStyle(color: teal)),
              ])),
              trailing: trailing,
              onTap: onTap)
        ));

    for (final p in s.list('plans')) {
      final n = daysBetween(DateTime.now(), at(p['at']));
      if (n == 0 || n == 1) add(n, '🎈', p['title'], when(at(p['at'])), onTap: () => goTo(1));
    }
    for (final o in s.list('occasions')) {
      if (o['left'] <= 3) add(o['left'], occasionIcon(o), occasionTitle(o), inDays(o['left']), onTap: () => goTo(1));
    }
    for (final c in s.list('capsules')) {
      if (c['left'] == 0) {
        add(0, '💌', 'رسالة من ${s.nameOf(c['by'])} اتفتحت', 'اتكتبت يوم ${dateOnly(at(c['at']))}',
            onTap: () => open(context, s, 'رسايل للمستقبل', (_) => CapsulesPage(s)));
      }
    }
    for (final r in s.list('relatives')) {
      if (r['left'] <= 0) {
        add(r['left'], '📞', 'كلموا ${r['name']}', lastCall(r),
            hint: 'اسألوا مثلًا: ${r['ask']}',
            onTap: '${r['phone']}'.isEmpty ? () => goTo(1) : () => dial(context, r['phone']),
            trailing: TextButton(onPressed: () => logCall(context, s, r), child: const Text('اتكلمنا')));
      }
    }
    final due = s.state!['cash']?['next_due'] as int?;
    if (due != null && s.can('money') && !at(due).isAfter(DateTime.now())) {
      add(0, '💵', 'ميعاد فلوس البيت', 'عدى ${dayCount(s.map('cash')['cycle_days'])} من آخر مرة', onTap: () => openSection(context, s, s.section('money')!));
    }
    if (s.can('lessons')) {
      for (final st in s.list('students')) {
        for (final sl in List<Json>.from(st['slots']).where((x) => x['day'] == DateTime.now().weekday)) {
          add(0, '📖', 'حصة ${st['name']}', slotTime(sl['time']), onTap: () => openSection(context, s, s.section('lessons')!));
        }
      }
    }
    for (final x in s.list('sections')) {
      for (final e in entriesOf(s, x['id'])) {
        if (e['due'] == null || e['done'] == 1 || (e['person'] != null && e['person'] != s.myId)) continue;
        final n = daysBetween(DateTime.now(), DateTime.parse(e['due']));
        if (n > (x['template'] == 'stock' ? 3 : 0)) continue;
        final finish = x['template'] != 'stock' && (x['level'] == 2 || e['person'] == s.myId);
        add(n, x['icon'], e['title'],
            [x['template'] == 'stock' ? 'صلاحيته ${n < 0 ? 'خلصت' : 'بتخلص ${inDays(n)}'}' : inDays(n), if (e['amount'] > 0) money(e['amount'])].join('، '),
            onTap: () => openSection(context, s, x),
            trailing: finish ? TextButton(onPressed: () => finishEntry(context, s, x, e), child: Text(x['template'] == 'payments' ? 'اتدفع' : 'خلصت')) : null);
      }
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final x in out) x.$2];
  }

  Widget _request(BuildContext context, Json p) => Panel(
      color: cream,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Face(s, p['sender']),
          const SizedBox(width: 10),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tidy(p['text']), style: Theme.of(context).textTheme.titleMedium),
            Text('${s.nameOf(p['sender'])}، ${when(at(p['at']))}', style: faded.copyWith(fontSize: 13)),
            Calls(p['text']),
          ])),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          FilledButton(onPressed: () => run(context, s, 'request_done', {'id': p['id']}), child: const Text('خلصت')),
          if (p['replies']['${s.myId}'] == null)
            TextButton(onPressed: () => run(context, s, 'reply', {'id': p['id'], 'answer': 'حاضر'}), child: const Text('حاضر'))
          else
            const Text('رديت: حاضر', style: faded),
        ]),
      ]));

  Widget _post(BuildContext context, Json p) {
    final mine = p['sender'] == s.myId;
    final icon = {'lunch': '🍲', 'request': '🙏', 'out': '🛍️'}[p['kind']];
    final to = p['kind'] == 'request' && p['target'] != null ? ' ← ${s.nameOf(p['target'])}' : '';
    final replies = Json.from(p['replies']);
    return Panel(
      color: mine ? leaf : Colors.white,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Face(s, p['sender']),
        const SizedBox(width: 10),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${s.nameOf(p['sender'])}$to، ${when(at(p['at']))}', style: faded.copyWith(fontSize: 13)),
          const SizedBox(height: 2),
          Text('${icon == null ? '' : '$icon '}${tidy(p['text'])}', style: const TextStyle(fontSize: 16, height: 1.4)),
          Calls(p['text']),
          for (final r in replies.entries) Text('${s.nameOf(int.parse(r.key))}: ${r.value}', style: const TextStyle(color: teal)),
          if (p['kind'] == 'request')
            Text(p['done_by'] == null ? 'لسه' : '✅ خلص على إيد ${s.nameOf(p['done_by'])}', style: const TextStyle(color: teal)),
          if (p['kind'] == 'out' && !mine && s.can('shopping') && daysBetween(at(p['at']), DateTime.now()) == 0)
            const Text('ضيف اللي ناقصك في الطلبات', style: faded),
        ])),
        if (mine)
          IconButton(
              tooltip: 'مسح',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 20, color: Colors.black45),
              onPressed: () => askAndRun(context, s, 'نمسح الرسالة؟', 'امسح', 'post_delete', {'id': p['id']})),
      ]),
    );
  }
}

/// الشجرة وتحتها هدف الأسبوع
class _WeekCard extends StatelessWidget {
  const _WeekCard(this.s);
  final Store s;

  @override
  Widget build(BuildContext context) {
    final w = s.list('weeks').first, g = s.map('gather');
    final int meals = w['did']['meals'], goal = g['goal'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: const Color(0xFFE4F2F3),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => open(context, s, 'جنينة العيلة', (_) => GardenPage(s)),
          child: Column(children: [
            GrowingTree(w, height: 178),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Row(children: [
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('شجرة الأسبوع: ${stageNames[w['stage']]}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  Text(
                      meals >= goal
                          ? 'اتجمعتوا على الأكل ${times(meals)}، ووصلتوا للهدف 🎉'
                          : meals == 0
                              ? 'هدفكم تتجمعوا على الأكل ${times(goal)} الأسبوع ده'
                              : 'اتجمعتوا على الأكل $meals من $goal',
                      style: faded),
                ])),
                Row(children: [
                  for (var i = 0; i < goal; i++)
                    Container(
                        width: 11,
                        height: 11,
                        margin: const EdgeInsetsDirectional.only(start: 4),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: i < min(meals, goal) ? tomato : const Color(0xFFDDE6E3))),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// مين هيتغدى معانا: أهم سؤال في التطبيق
class _MealCard extends StatelessWidget {
  const _MealCard(this.s, this.lunch);
  final Store s;
  final Json? lunch;

  @override
  Widget build(BuildContext context) {
    final g = s.map('gather'), today = Json.from(g['today']);
    final mine = today['${s.myId}'];
    final cook = s.can('meals');
    final ready = s.list('recipes').where((r) => (r['missing'] as List).isEmpty).take(3).toList();
    List<int> who(String? v) => [for (final p in s.people) if (today['${p['id']}'] == v) p['id'] as int];

    Future<void> announce(String? text) async {
      final t = text ?? await askText(context, 'هناكل إيه النهاردة؟', label: 'مثلًا: مكرونة بشاميل', button: 'قول للعيلة');
      if (t != null && context.mounted) await run(context, s, 'post', {'kind': 'lunch', 'text': t}, ok: 'بلغنا العيلة');
    }

    return Panel(
      color: blush,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Text(lunch == null ? 'معانا على ${g['meal']} النهاردة؟' : '🍲 ${lunch!['text']}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
          if (s.isManager)
            InkWell(
                onTap: () => sheet(context, 'لمّة الأكل', (_) => _GatherForm(s)),
                child: const Tooltip(message: 'غيّر الوجبة والهدف', child: Icon(Icons.tune, size: 20, color: Colors.black45))),
        ]),
        if (lunch != null) Text('${g['meal']} النهاردة. معانا؟', style: faded),
        const SizedBox(height: 10),
        Pick(gatherAnswers, mine, (v) => run(context, s, 'gather_set', {'status': v == mine ? '' : v})),
        const SizedBox(height: 6),
        for (final v in ['yes', 'late', 'no', null])
          if (who(v).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                SizedBox(width: 62, child: Text({'yes': 'جايين', 'late': 'متأخرين', 'no': 'مش جايين'}[v] ?? 'لسه', style: faded.copyWith(fontSize: 13))),
                Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: [for (final id in who(v)) Face(s, id, size: 30, dim: v == null || v == 'no')])),
              ]),
            ),
        if (cook && lunch == null) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            ActionChip(avatar: const Icon(Icons.restaurant, size: 18), label: const Text('هناكل إيه؟'), onPressed: () => announce(null)),
            for (final r in ready) ActionChip(label: Text(r['name']), tooltip: 'مكوناتها كلها عندكم', onPressed: () => announce(r['name'])),
          ]),
        ],
      ]),
    );
  }
}

class _GatherForm extends StatefulWidget {
  const _GatherForm(this.s);
  final Store s;
  @override
  State<_GatherForm> createState() => _GatherFormState();
}

class _GatherFormState extends State<_GatherForm> {
  late String meal = widget.s.map('gather')['usual'];
  late int goal = widget.s.map('gather')['goal'];
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('إيه الوجبة اللي أسهل تتجمعوا عليها؟'),
        const SizedBox(height: 8),
        Pick({for (final m in ['الفطار', 'الغدا', 'العشا']) m: m}, meal, (v) => setState(() => meal = v)),
        const SizedBox(height: 16),
        const Text('عايزين تتجمعوا كام مرة في الأسبوع؟'),
        const SizedBox(height: 8),
        Pick({for (var i = 1; i <= 7; i++) i: '$i'}, goal, (v) => setState(() => goal = v)),
        const Text('ابدأوا برقم سهل وزوّدوه.', style: faded),
        if (widget.s.state!['ramadan'] > 0) const Text('في رمضان اللمّة على الفطار، وبعده بترجع زي ما اخترتوا.', style: faded),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, 'gather_config', {'meal': meal, 'goal': goal})) nav.pop();
            },
            child: const Text('حفظ')),
      ]);
}

/// سؤال اليوم: الإجابات بتبان لما تجاوب
class QuestionCard extends StatefulWidget {
  const QuestionCard(this.s, {super.key});
  final Store s;
  @override
  State<QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<QuestionCard> {
  final t = TextEditingController();
  bool edit = false;

  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (t.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    if (await run(context, widget.s, 'answer', {'text': t.text}) && mounted) {
      setState(() => edit = false);
      t.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s, q = s.map('question');
    final answered = List<int>.from(q['answered']);
    final others = answered.where((id) => id != s.myId).length;
    final int streak = q['streak'];
    return Panel(
      color: cream,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(q['by'] == null ? 'سؤال النهاردة' : 'سؤال من ${s.nameOf(q['by'])}', style: faded)),
          if (streak > 1) Text('🔥 ${dayCount(streak)} ورا بعض', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ]),
        const SizedBox(height: 4),
        Text(q['text'], style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.4)),
        const SizedBox(height: 10),
        if (q['mine'] != true || edit) ...[
          TextField(
              controller: t,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              decoration: InputDecoration(
                  fillColor: Colors.white,
                  counterText: '',
                  hintText: 'إجابتك',
                  suffixIcon: IconButton(tooltip: 'ابعت', onPressed: send, icon: const Icon(Icons.send, color: teal)))),
          const SizedBox(height: 6),
          if (!edit)
            Text(
                others == 0
                    ? 'لسه محدش جاوب. ابدأ أنت'
                    : others == 1
                        ? 'فيه إجابة من ${s.nameOf(answered.firstWhere((x) => x != s.myId))}. جاوب عشان تشوفها'
                        : '$others جاوبوا. جاوب عشان تشوف قالوا إيه',
                style: faded),
        ] else ...[
          for (final a in List<Json>.from(q['answers'])) AnswerRow(s, a),
          if (others == 0) const Text('أول ما حد تاني يجاوب هتشوف إجابته هنا', style: faded),
        ],
        Row(children: [
          TextButton(onPressed: () => open(context, s, 'أسئلة العيلة', (_) => QuestionsPage(s)), child: const Text('الأيام اللي فاتت')),
          if (q['mine'] == true && !edit)
            TextButton(
                onPressed: () => setState(() {
                      edit = true;
                      t.text = List<Json>.from(q['answers']).firstWhere((a) => a['user'] == s.myId)['text'];
                    }),
                child: const Text('عدّل إجابتي')),
        ]),
      ]),
    );
  }
}

class AnswerRow extends StatelessWidget {
  const AnswerRow(this.s, this.a, {super.key});
  final Store s;
  final Json a;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Face(s, a['user'], size: 30),
          const SizedBox(width: 10),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.nameOf(a['user']), style: faded.copyWith(fontSize: 13)),
            Text(tidy(a['text']), style: const TextStyle(fontSize: 16, height: 1.4)),
          ])),
        ]),
      );
}

class QuestionsPage extends StatelessWidget {
  const QuestionsPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final past = List<Json>.from(s.map('question')['past']);
    // إجابات غيري: اللعبة تستاهل لو العيلة 3 أو أكتر
    final pool = [
      for (final q in past)
        for (final a in List<Json>.from(q['answers']))
          if (a['user'] != s.myId && s.people.any((p) => p['id'] == a['user'])) (q['text'] as String, a)
    ];
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      OutlinedButton.icon(
          onPressed: () async {
            final t = await askText(context, 'سؤال للعيلة كلها', label: 'مثلًا: نقضي العيد فين؟', button: 'ابعته', lines: 2);
            if (t != null && context.mounted) await run(context, s, 'question_ask', {'text': t}, ok: 'هيظهر للعيلة في أول يوم جاي');
          },
          icon: const Icon(Icons.add_comment_outlined),
          label: const Text('اسأل العيلة سؤال من عندك')),
      if (pool.length >= 5 && s.people.length >= 3) ...[
        const SizedBox(height: 10),
        Panel(
            color: const Color(0xFFEDE7F6),
            onTap: () => open(context, s, 'مين قال كده؟', (_) => _GuessGame(s, pool)),
            child: const Row(children: [
              Text('🕵️', style: TextStyle(fontSize: 30)),
              SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('مين قال كده؟', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text('لعبة سريعة: هتعرف مين صاحب الإجابة؟', style: faded),
              ])),
            ])),
      ],
      if (past.isEmpty) const Empty('إجابات كل يوم هتتجمع هنا، وهتبقى حكاية العيلة'),
      for (final q in past) ...[
        Section('${dayNames[DateTime.parse(q['day']).weekday]} ${DateTime.parse(q['day']).day}/${DateTime.parse(q['day']).month}'),
        Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(q['text'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.4)),
          for (final a in List<Json>.from(q['answers'])) AnswerRow(s, a),
        ])),
      ],
    ]);
  }
}

class _GuessGame extends StatefulWidget {
  const _GuessGame(this.s, this.pool);
  final Store s;
  final List<(String, Json)> pool;
  @override
  State<_GuessGame> createState() => _GuessGameState();
}

class _GuessGameState extends State<_GuessGame> {
  late final rounds = ([...widget.pool]..shuffle()).take(8).toList();
  int i = 0, score = 0;
  int? guess;

  @override
  Widget build(BuildContext context) {
    if (i == rounds.length) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('$score من ${rounds.length}', style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w800, color: teal)),
        Text(score * 2 >= rounds.length ? 'العيلة دي محفوظة 👏' : 'محتاجين تقعدوا مع بعض أكتر 😄', style: const TextStyle(fontSize: 17)),
        const SizedBox(height: 20),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('تمام')),
      ]));
    }
    final (question, a) = rounds[i];
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('${i + 1} من ${rounds.length}', style: faded),
      const SizedBox(height: 8),
      Text(question, style: faded.copyWith(fontSize: 16, height: 1.4)),
      const SizedBox(height: 12),
      Panel(color: cream, child: Text('«${a['text']}»', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, height: 1.5))),
      const SizedBox(height: 8),
      for (final p in widget.s.people.where((p) => p['id'] != widget.s.myId))
        Panel(
            color: guess == null
                ? Colors.white
                : p['id'] == a['user']
                    ? const Color(0xFFDDF1E4)
                    : p['id'] == guess
                        ? blush
                        : Colors.white,
            onTap: guess != null
                ? null
                : () => setState(() {
                      guess = p['id'];
                      if (guess == a['user']) score++;
                    }),
            child: Row(children: [
              Face(widget.s, p['id']),
              const SizedBox(width: 12),
              Expanded(child: Text(p['name'], style: const TextStyle(fontSize: 17))),
              if (guess != null && p['id'] == a['user']) const Icon(Icons.check_circle, color: teal),
            ])),
      if (guess != null) FilledButton(onPressed: () => setState(() {
              i++;
              guess = null;
            }), child: const Text('اللي بعده')),
    ]);
  }
}
