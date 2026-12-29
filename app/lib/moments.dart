// الحاجات الصغيرة بتاعة كل يوم: أخبارك إيه، ساعة من غير موبايلات، رسايل للمستقبل، والأعياد.
import 'package:flutter/material.dart';

import 'store.dart';
import 'together.dart';
import 'tree.dart';
import 'ui.dart';

// ---------------------------------------------------------------- أخبارك إيه النهاردة
/// رقم 1 بيوصّل إشعار للعيلة، والباقي بيبان للي يفتح بس
const moods = <int, (String, String)>{5: ('😄', 'يوم حلو'), 4: ('🙂', 'تمام'), 3: ('😐', 'عادي'), 2: ('😔', 'يوم صعب'), 1: ('💛', 'نفسي حد جنبي')};

class MoodCard extends StatefulWidget {
  const MoodCard(this.s, {super.key});
  final Store s;
  @override
  State<MoodCard> createState() => _MoodCardState();
}

class _MoodCardState extends State<MoodCard> {
  bool change = false;

  Future<void> pick(int mood, {String note = ''}) async {
    final s = widget.s;
    if (mood == 1) {
      final why = await sheet<String>(context, 'نقول للعيلة إن نفسك حد يبقى جنبك؟', (_) => const _NeedNote());
      if (why == null || !mounted) return;
      note = why;
    }
    if (await run(context, s, 'mood_set', {'mood': mood, 'note': note}, ok: mood == 1 ? 'وصلت لهم 💛' : null) && mounted) setState(() => change = false);
  }

  Future<void> why(Json mine) async {
    final t = await askText(context, 'ليه؟', label: 'كلمة العيلة تشوفها', button: 'احفظ', initial: mine['note']);
    if (t != null && mounted) await run(context, widget.s, 'mood_set', {'mood': mine['mood'], 'note': t});
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s, all = s.map('moods'), mine = all['${s.myId}'] as Json?;
    final said = [for (final p in s.people) if (all['${p['id']}'] != null) p['id'] as int];
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(mine == null ? 'أخبارك إيه النهاردة؟' : 'عاملين إيه النهاردة', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        if (mine == null || change) ...[
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final m in moods.entries)
              Expanded(
                  child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => pick(m.key),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(children: [
                            Text(m.value.$1, style: const TextStyle(fontSize: 28)),
                            Text(m.value.$2, textAlign: TextAlign.center, style: faded.copyWith(fontSize: 12, height: 1.25)),
                          ])))),
          ]),
        ],
        if (said.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 12, runSpacing: 8, children: [for (final id in said) _face(id, all['$id']['mood'])]),
        ],
        for (final id in said)
          if ('${all['$id']['note']}'.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text('${s.nameOf(id)}: ${all['$id']['note']}', style: const TextStyle(height: 1.4))),
        if (mine != null && !change)
          Row(children: [
            TextButton(onPressed: () => setState(() => change = true), child: const Text('غيّر')),
            TextButton(onPressed: () => why(mine), child: Text('${mine['note']}'.isEmpty ? 'اكتب ليه' : 'عدّل الكلمة')),
          ]),
      ]),
    );
  }

  Widget _face(int id, int mood) => Semantics(
        label: '${widget.s.nameOf(id)}: ${moods[mood]!.$2}',
        child: SizedBox(
          width: 54,
          height: 46,
          child: Stack(children: [
            Face(widget.s, id, size: 40),
            PositionedDirectional(end: 0, bottom: 0, child: Text(moods[mood]!.$1, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 22))),
          ]),
        ),
      );
}

class _NeedNote extends StatefulWidget {
  const _NeedNote();
  @override
  State<_NeedNote> createState() => _NeedNoteState();
}

class _NeedNoteState extends State<_NeedNote> {
  final t = TextEditingController();
  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('هيوصل إشعار لكل العيلة. مش لازم تقول السبب.', style: faded),
        const SizedBox(height: 12),
        TextField(controller: t, maxLength: 140, decoration: const InputDecoration(labelText: 'كلمة (اختياري)', counterText: '')),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Navigator.pop(context, t.text.trim()), child: const Text('قول لهم')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('مش دلوقتي')),
      ]);
}

// ---------------------------------------------------------------- ساعة من غير موبايلات
bool quietRunning(Json? q) => q != null && at(q['ends']).isAfter(DateTime.now());
/// القعدة الشغالة، أو اللي لسه مخلّصينها سوا. اللي قعدها واحد لوحده مابتتحسبش
Json? quietOf(Store s) {
  final q = s.state?['quiet'] as Json?;
  return q == null || quietRunning(q) || (q['in'] as List).length > 1 ? q : null;
}

int minutesLeft(Json q) => (at(q['ends']).difference(DateTime.now()).inSeconds / 60).ceil();

class QuietCard extends StatelessWidget {
  const QuietCard(this.s, {super.key, this.onlyRunning = false});
  final Store s;
  final bool onlyRunning;

  @override
  Widget build(BuildContext context) => Ticking((context) {
        final q = quietOf(s);
        final on = quietRunning(q);
        if (onlyRunning && !on) return const SizedBox.shrink();
        final inside = List<int>.from(q?['in'] ?? const []), mine = inside.contains(s.myId);
        final faces = Wrap(spacing: 6, runSpacing: 6, children: [for (final id in inside) Face(s, id, size: 30)]);
        if (on) {
          return Panel(
            color: const Color(0xFFDCEBF5),
            onTap: () => openQuiet(context, s),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('📵 فاضل ${howLong(minutesLeft(q!))} من غير موبايلات', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              faces,
              if (!mine) ...[
                const SizedBox(height: 10),
                FilledButton(
                    onPressed: () async {
                      if (await run(context, s, 'quiet_join', {'id': q['id']}) && context.mounted) openQuiet(context, s);
                    },
                    child: const Text('أنا معاكم')),
              ],
            ]),
          );
        }
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(q == null ? '📵 ساعة من غير موبايلات' : '👏 كملتوا ${howLong(q['minutes'])} من غير موبايلات',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            if (q == null)
              const Text('سيبوا الموبايلات على جنب واقعدوا سوا. لو اتنين أو أكتر كملوا للآخر، الشجرة بتاخد ثمرة.', style: TextStyle(color: Colors.black54, height: 1.5))
            else ...[const SizedBox(height: 8), faces],
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              FilledButton.tonal(onPressed: () => _begin(context), child: Text(q == null ? 'يلا نبدأ' : 'قعدة تانية')),
              if (q != null) TextButton(onPressed: () => addMemory(context, s), child: const Text('ضيف ذكرى منها')),
            ]),
          ]),
        );
      });

  Future<void> _begin(BuildContext context) async {
    final n = await sheet<int>(
        context,
        'هتسيبوا الموبايلات قد إيه؟',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('العيلة كلها هيوصلها إشعار تيجي تقعد.', style: faded),
              const SizedBox(height: 8),
              for (final m in const [30, 60, 90, 120])
                ListTile(contentPadding: EdgeInsets.zero, title: Text(howLong(m), style: const TextStyle(fontWeight: FontWeight.w600)), onTap: () => Navigator.pop(c, m)),
            ]));
    if (n == null || !context.mounted) return;
    if (await run(context, s, 'quiet_start', {'minutes': n}) && context.mounted) openQuiet(context, s);
  }
}

void openQuiet(BuildContext context, Store s) => Navigator.push(context, MaterialPageRoute(builder: (_) => QuietPage(s)));

/// شاشة هادية: شجرة بتكبر طول ما هم سايبين الموبايل
class QuietPage extends StatelessWidget {
  const QuietPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFE4F2F3),
        appBar: AppBar(backgroundColor: Colors.transparent),
        body: ListenableBuilder(listenable: s, builder: (context, _) => Ticking((context) => _body(context, quietOf(s)))),
      );

  Widget _body(BuildContext context, Json? q) {
    final on = quietRunning(q);
    final mine = q != null && (q['in'] as List).contains(s.myId);
    final grown = q == null ? 0.0 : (1 - at(q['ends']).difference(DateTime.now()).inSeconds / (q['minutes'] * 60)).clamp(0.0, 1.0) * 5;
    const big = TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: teal);
    const small = TextStyle(fontSize: 16, height: 1.6);
    return ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 32), children: [
      CustomPaint(size: const Size(double.infinity, 260), painter: TreePainter(grown, const [], hill: false)),
      const SizedBox(height: 16),
      Text(
          on
              ? 'فاضل ${howLong(minutesLeft(q!))}'
              : q == null
                  ? 'القعدة خلصت'
                  : 'كملتوها للآخر 👏',
          textAlign: TextAlign.center,
          style: big),
      const SizedBox(height: 8),
      Text(
          !on
              ? (q == null ? 'المرة الجاية أطول، ومع ناس أكتر' : '${howLong(q['minutes'])} مع بعض من غير موبايلات')
              : mine
                  ? 'سيب الموبايل على جنب واقعد معاهم. إشعارات التطبيق ساكتة، وهننبهك لما تخلص.'
                  : 'انضم ليهم، وسيب الموبايل على جنب.',
          textAlign: TextAlign.center,
          style: small),
      const SizedBox(height: 20),
      if (q != null) Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [for (final id in List<int>.from(q['in'])) Face(s, id, size: 46)]),
      const SizedBox(height: 24),
      if (on && !mine) FilledButton(onPressed: () => run(context, s, 'quiet_join', {'id': q!['id']}), child: const Text('أنا معاكم')),
      if (on && mine) TextButton(onPressed: () => run(context, s, 'quiet_join', {'id': q['id']}), child: const Text('مش هقدر أكمل')),
      if (on && (q!['by'] == s.myId || s.isManager))
        TextButton(
            onPressed: () => askAndRun(context, s, 'نوقف القعدة عند الكل؟ مش هتتحسب في الشجرة.', 'وقّفها', 'quiet_stop', {'id': q['id']}),
            child: const Text('وقّف القعدة', style: TextStyle(color: tomato))),
      if (!on && q != null) FilledButton(onPressed: () => addMemory(context, s), child: const Text('ضيف ذكرى منها')),
      if (!on) TextButton(onPressed: () => Navigator.pop(context), child: const Text('تمام')),
    ]);
  }
}

// ---------------------------------------------------------------- رسايل للمستقبل
class CapsulesPage extends StatelessWidget {
  const CapsulesPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final all = s.list('capsules'), closed = all.where((c) => c['left'] > 0).toList();
    final opened = all.where((c) => c['left'] <= 0).toList().reversed.toList();
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      FilledButton.icon(
          onPressed: () => sheet(context, 'رسالة للمستقبل', (_) => _CapsuleForm(s)), icon: const Icon(Icons.edit_outlined), label: const Text('اكتب رسالة')),
      if (all.isEmpty) const Empty('اكتب لعيلتك رسالة تتفتح يوم تختاره: أول السنة، عيد ميلاد، أو بعد 10 سنين'),
      if (closed.isNotEmpty) const Section('لسه مقفولة'),
      for (final c in closed) _card(context, c),
      if (opened.isNotEmpty) const Section('اتفتحت'),
      for (final c in opened) _card(context, c),
    ]);
  }

  Widget _card(BuildContext context, Json c) {
    final shut = c['left'] > 0, opens = DateTime.parse(c['open_on']);
    return Panel(
      color: shut ? Colors.white : cream,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(shut ? '🔒' : '💌', style: const TextStyle(fontSize: 26)),
        const SizedBox(width: 12),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (shut)
            Text('هتتفتح ${dateOnly(opens)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))
          else
            Text(tidy(c['text']), style: const TextStyle(fontSize: 16, height: 1.6)),
          const SizedBox(height: 4),
          Text('${s.nameOf(c['by'])}، اتكتبت ${dateOnly(at(c['at']))}${shut ? '، ${inDays(c['left'])}' : ''}', style: faded.copyWith(fontSize: 13)),
        ])),
        if (c['by'] == s.myId || s.isManager)
          IconButton(
              tooltip: 'مسح',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 20, color: Colors.black45),
              onPressed: () => askAndRun(context, s, shut ? 'نمسح الرسالة قبل ما تتفتح؟' : 'نمسح الرسالة عند العيلة كلها؟', 'امسح', 'capsule_delete', {'id': c['id']})),
      ]),
    );
  }
}

class _CapsuleForm extends StatefulWidget {
  const _CapsuleForm(this.s);
  final Store s;
  @override
  State<_CapsuleForm> createState() => _CapsuleFormState();
}

class _CapsuleFormState extends State<_CapsuleForm> {
  final text = TextEditingController();
  final today = dayOf(DateTime.now());
  late DateTime day = DateTime(today.year + 1, today.month, today.day);

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picks = {
      DateTime(today.year + 1): 'أول السنة الجاية',
      DateTime(today.year, today.month + 6, today.day): 'بعد 6 شهور',
      DateTime(today.year + 1, today.month, today.day): 'بعد سنة',
      DateTime(today.year + 5, today.month, today.day): 'بعد 5 سنين',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: text, minLines: 4, maxLines: 10, maxLength: 2000, decoration: const InputDecoration(labelText: 'اكتب لعيلتك', counterText: '')),
      const SizedBox(height: 12),
      const Text('تتفتح إمتى؟'),
      const SizedBox(height: 8),
      Pick(picks, day, (v) => setState(() => day = v)),
      const SizedBox(height: 8),
      OutlinedButton.icon(
          onPressed: () async {
            final d = await showDatePicker(
                context: context, initialDate: day, firstDate: DateTime(today.year, today.month, today.day + 1), lastDate: DateTime(today.year + 20, today.month, today.day));
            if (d != null) setState(() => day = d);
          },
          icon: const Icon(Icons.event),
          label: Text('${dayNames[day.weekday]} ${dateOnly(day)}')),
      const SizedBox(height: 8),
      const Text('محدش هيقدر يقراها قبل اليوم ده، ولا حتى أنت.', style: faded),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await run(context, widget.s, 'capsule_add', {'text': text.text, 'open_on': isoDay(day)}, ok: 'اتقفلت لحد ${dateOnly(day)}')) nav.pop();
          },
          child: const Text('اقفلها')),
    ]);
  }
}

// ---------------------------------------------------------------- رمضان والأعياد
const seasons = <String, (String, String)>{
  'ramadan': ('🌙', 'رمضان'),
  'fitr': ('🎉', 'عيد الفطر'),
  'adha': ('🐑', 'عيد الأضحى'),
  'mawlid': ('🍬', 'المولد النبوي'),
  'christmas': ('🎄', 'عيد الميلاد المجيد'),
  'easter': ('✝️', 'عيد القيامة'),
  'spring': ('🌷', 'شم النسيم'),
  'mother': ('💐', 'عيد الأم'),
};

Future<void> pickSeasons(BuildContext context, Store s) => sheet(
    context,
    'رمضان والأعياد',
    (_) => ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final have = {for (final o in s.list('occasions')) if (o['code'] != null) o['code'] as String: o};
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('اختاروا اللي بتتجمعوا فيه. التواريخ بتتحسب لوحدها كل سنة، والهجري ممكن يفرق يوم عن الرؤية.', style: TextStyle(color: Colors.black54, height: 1.5)),
            const SizedBox(height: 8),
            for (final x in seasons.entries)
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Text(x.value.$1, style: const TextStyle(fontSize: 26)),
                  title: Text(x.value.$2),
                  subtitle: have[x.key] == null ? null : Text('${dateOf(have[x.key]!)}، ${inDays(have[x.key]!['left'])}'),
                  value: have.containsKey(x.key),
                  // اللي ضافها أو المسؤول بس اللي يشيلها
                  onChanged: have[x.key] == null || have[x.key]!['by'] == s.myId || s.isManager ? (_) => run(context, s, 'season_toggle', {'code': x.key}) : null),
            const Text('لو اخترتوا رمضان، لمّة الأكل بتبقى على الفطار لوحدها، وسؤال اليوم بيبقى رمضاني.', style: faded),
          ]);
        }));
