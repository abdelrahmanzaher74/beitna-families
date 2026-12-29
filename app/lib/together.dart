import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'book.dart';
import 'moments.dart';
import 'photo.dart';
import 'store.dart';
import 'ui.dart';

String occasionIcon(Json o) => o['icon'] ?? {'birthday': '🎂', 'anniversary': '💍'}[o['kind']] ?? '🎉';
String dateOf(Json o) => '${o['day']}/${o['month']}${o['about'] == true ? ' تقريبًا' : ''}';
String occasionTitle(Json o) => switch (o['kind']) {
      'birthday' => 'عيد ميلاد ${o['name']}',
      'anniversary' => 'عيد جواز ${o['name']}',
      _ => o['name'],
    };
String lastCall(Json r) {
  final calls = List<Json>.from(r['calls']);
  return calls.isEmpty ? 'لسه محدش سجّل مكالمة' : 'آخر مكالمة ${when(at(calls.first['at']))}';
}

Future<void> logCall(BuildContext context, Store s, Json r) async {
  final note = await sheet<String>(context, 'كلمت ${r['name']}؟', (_) => const _CallNote());
  if (note != null && context.mounted) await run(context, s, 'call_add', {'id': r['id'], 'note': note}, ok: 'ربنا يديم الود');
}

class _CallNote extends StatefulWidget {
  const _CallNote();
  @override
  State<_CallNote> createState() => _CallNoteState();
}

class _CallNoteState extends State<_CallNote> {
  final t = TextEditingController();
  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: t, decoration: const InputDecoration(labelText: 'طمّن العيلة (اختياري)', helperText: 'مثلًا: صحته أحسن وبيسلم عليكم')),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Navigator.pop(context, t.text.trim()), child: const Text('أيوه اتكلمنا')),
      ]);
}

class TogetherPage extends StatelessWidget {
  const TogetherPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 5,
        child: Column(children: [
          const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, dividerColor: Colors.transparent, tabs: [
            Tab(text: 'لمّات'),
            Tab(text: 'ذكريات'),
            Tab(text: 'قرايبنا'),
            Tab(text: 'مناسبات'),
            Tab(text: 'شكرًا'),
          ]),
          Expanded(child: TabBarView(children: [_Plans(s), _Memories(s), _Relatives(s), _Occasions(s), _Thanks(s)])),
        ]),
      );
}

// ---------------------------------------------------------------- لمّات وتحدي الأسبوع
class _Plans extends StatelessWidget {
  const _Plans(this.s);
  final Store s;

  @override
  Widget build(BuildContext context) {
    final ch = s.map('challenge'), done = List<int>.from(ch['done']);
    final plans = s.list('plans');
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      Panel(
        color: const Color(0xFFEDE7F6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('تحدي الأسبوع', style: faded),
          Text(ch['text'], style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.4)),
          const SizedBox(height: 10),
          Row(children: [
            FilledButton.tonalIcon(
                onPressed: () => run(context, s, 'challenge_toggle', {}),
                icon: Icon(done.contains(s.myId) ? Icons.check_circle : Icons.circle_outlined),
                label: Text(done.contains(s.myId) ? 'عملته' : 'عملناه')),
            const SizedBox(width: 12),
            Expanded(child: Wrap(spacing: 6, children: [for (final id in done) Face(s, id, size: 30)])),
          ]),
        ]),
      ),
      QuietCard(s),
      FilledButton.icon(onPressed: () => newPlan(context, s), icon: const Icon(Icons.add), label: const Text('لمّ العيلة')),
      if (plans.isEmpty) const Empty('مفيش لمّات جاية. زيارة، خروجة، أو حتى فيلم في البيت: حدد ميعاد وشوف مين جاي'),
      if (plans.isNotEmpty) const SizedBox(height: 12),
      for (final p in plans) _plan(context, p),
    ]);
  }

  Future<void> _cancel(BuildContext context, Json p) => sheet(
      context,
      'نلغي «${p['title']}»؟',
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton.tonal(onPressed: () => _cancelPlan(c, s, p, once: true), child: const Text('المرة دي بس')),
            TextButton(onPressed: () => _cancelPlan(c, s, p, once: false), child: const Text('كل المرات الجاية', style: TextStyle(color: tomato))),
          ]));

  Widget _plan(BuildContext context, Json p) {
    final votes = Json.from(p['votes']), over = at(p['at']).isBefore(DateTime.now());
    List<int> who(String v) => [for (final x in votes.entries) if (x.value == v) int.parse(x.key)];
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(p['title'], style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          if (p['by'] == s.myId || s.isManager)
            IconButton(
                tooltip: 'الغي اللمّة',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 20, color: Colors.black45),
                onPressed: () => p['every'] > 0
                    ? _cancel(context, p)
                    : askAndRun(context, s, 'نلغي «${p['title']}»؟', 'الغيها', 'plan_delete', {'id': p['id']})),
        ]),
        Text([when(at(p['at'])), if ('${p['place']}'.isNotEmpty) '📍 ${p['place']}'].join('، '), style: const TextStyle(color: teal, fontWeight: FontWeight.w600)),
        if (p['every'] > 0) Text('🔁 ${every(p['every'])}', style: faded),
        if ('${p['note']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(tidy(p['note']), style: faded)),
        const SizedBox(height: 8),
        if (over)
          FilledButton.tonal(onPressed: () => addMemory(context, s, hint: p['title']), child: const Text('كانت حلوة؟ ضيف ذكرى'))
        else
          Pick(const {'yes': 'هاجي', 'maybe': 'يمكن', 'no': 'مش هقدر'}, votes['${s.myId}'], (v) => run(context, s, 'plan_vote', {'id': p['id'], 'vote': v})),
        for (final v in const {'yes': 'جايين', 'maybe': 'يمكن'}.entries)
          if (who(v.key).isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  SizedBox(width: 56, child: Text(v.value, style: faded.copyWith(fontSize: 13))),
                  Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: [for (final id in who(v.key)) Face(s, id, size: 30, dim: v.key == 'maybe')])),
                ])),
      ]),
    );
  }
}

Future<void> _cancelPlan(BuildContext context, Store s, Json p, {required bool once}) async {
  final nav = Navigator.of(context);
  if (await run(context, s, 'plan_delete', {'id': p['id'], 'once': once})) nav.pop();
}

Future<void> newPlan(BuildContext context, Store s) => sheet(context, 'لمّة جديدة', (_) => _PlanForm(s));

class _PlanForm extends StatefulWidget {
  const _PlanForm(this.s);
  final Store s;
  @override
  State<_PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends State<_PlanForm> {
  final title = TextEditingController(), place = TextEditingController(), note = TextEditingController();
  DateTime day = nextFriday(DateTime.now()); // أسهل يوم يتجمعوا فيه
  TimeOfDay time = const TimeOfDay(hour: 18, minute: 0);
  int repeat = 0;

  @override
  void dispose() {
    for (final c in [title, place, note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final whenAt = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: title, decoration: const InputDecoration(labelText: 'هنعمل إيه؟')),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        ActionChip(
            label: const Text('غدا الجمعة كل أسبوع'),
            onPressed: () => setState(() {
                  title.text = 'غدا الجمعة';
                  day = nextFriday(DateTime.now());
                  time = const TimeOfDay(hour: 14, minute: 0);
                  repeat = 7;
                })),
        for (final t in ['زيارة عائلية', 'خروجة', 'فيلم في البيت', 'أكلة برا'])
          ActionChip(label: Text(t), onPressed: () => setState(() => title.text = t)),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
            flex: 3,
            child: OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                      context: context, initialDate: day, firstDate: dayOf(DateTime.now()), lastDate: DateTime(DateTime.now().year + 1, 12, 31));
                  if (d != null) setState(() => day = d);
                },
                icon: const Icon(Icons.event),
                label: Text('${dayNames[day.weekday]} ${day.day}/${day.month}'))),
        const SizedBox(width: 10),
        Expanded(
            flex: 2,
            child: OutlinedButton(
                onPressed: () async {
                  final t = await showTimePicker(context: context, initialTime: time);
                  if (t != null) setState(() => time = t);
                },
                child: Text(clock(whenAt)))),
      ]),
      const SizedBox(height: 10),
      Pick({for (final d in const [0, 7, 14, 28]) d: every(d)}, repeat, (v) => setState(() => repeat = v)),
      const SizedBox(height: 12),
      TextField(controller: place, decoration: const InputDecoration(labelText: 'فين؟ (اختياري)')),
      const SizedBox(height: 12),
      TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await run(context, widget.s, 'plan_add',
                {'title': title.text, 'place': place.text, 'note': note.text, 'at': whenAt.millisecondsSinceEpoch ~/ 1000, 'every': repeat}, ok: 'العيلة كلها عرفت')) {
              nav.pop();
            }
          },
          child: const Text('ابعت للعيلة')),
    ]);
  }
}

// ---------------------------------------------------------------- ذكريات
Future<void> addMemory(BuildContext context, Store s, {String hint = ''}) => sheet(context, 'ذكرى جديدة', (_) => _MemoryForm(s, hint));

class _Memories extends StatefulWidget {
  const _Memories(this.s);
  final Store s;
  @override
  State<_Memories> createState() => _MemoriesState();
}

class _MemoriesState extends State<_Memories> with AutomaticKeepAliveClientMixin {
  final older = <Json>[];
  bool end = false, busy = false;

  @override
  bool get wantKeepAlive => true;

  Future<void> more(Json last) async {
    setState(() => busy = true);
    try {
      final r = await apiCall(widget.s.base!, 'memories?day=${last['day']}&id=${last['id']}', token: widget.s.token);
      final got = List<Json>.from(r['memories']);
      older.addAll(got);
      end = got.length < 40;
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = widget.s, fresh = s.list('memories'), ids = {for (final m in fresh) m['id']};
    final all = [...fresh, ...older.where((m) => !ids.contains(m['id']))];
    final before = s.list('on_this_day');
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: () => addMemory(context, s), icon: const Icon(Icons.add_a_photo_outlined), label: const Text('ضيف ذكرى')),
      const SizedBox(height: 10),
      _capsules(context),
      if (bookYears(s).isNotEmpty) BookCard(s),
      if (before.isNotEmpty) const Section('زي النهاردة من زمان'),
      for (final m in before) _card(context, m),
      if (before.isNotEmpty) const Section('كل الذكريات') else const SizedBox(height: 12),
      if (all.isEmpty) const Empty('صورة من أكلة جمعتكم، أو موقف ضحّككم. حتى صور زمان تنفع: حط تاريخها'),
      for (final m in all) _card(context, m),
      if (fresh.length == 40 && !end) TextButton(onPressed: busy ? null : () => more(all.last), child: Text(busy ? 'ثواني...' : 'شوف الأقدم')),
    ]);
  }

  Widget _capsules(BuildContext context) {
    final all = widget.s.list('capsules'), next = all.where((c) => c['left'] > 0).firstOrNull;
    return Panel(
        color: const Color(0xFFEDE7F6),
        onTap: () => open(context, widget.s, 'رسايل للمستقبل', (_) => CapsulesPage(widget.s)),
        child: Row(children: [
          const Text('💌', style: TextStyle(fontSize: 28)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('رسايل للمستقبل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text(next == null ? 'اكتب لعيلتك رسالة تتفتح بعد سنة' : 'أقرب رسالة هتتفتح ${inDays(next['left'])}', style: faded),
          ])),
          const Icon(Icons.chevron_right, color: Colors.black38),
        ]));
  }

  Widget _card(BuildContext context, Json m) {
    final s = widget.s, hearts = List<int>.from(m['hearts']), mine = hearts.contains(s.myId);
    return Padding(
      key: ValueKey('m${m['id']}'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (m['photo'] == 1)
            InkWell(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _FullPhoto(s, m['id']))),
              child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Image.network(s.photoUrl(m['id']),
                      headers: s.auth,
                      fit: BoxFit.cover,
                      semanticLabel: '${m['text']}'.isEmpty ? 'صورة من ${s.nameOf(m['by'])}' : m['text'],
                      loadingBuilder: (_, child, p) => p == null ? child : const ColoredBox(color: leaf),
                      errorBuilder: (_, _, _) => const ColoredBox(color: leaf, child: Center(child: Text('الصورة مش راضية تفتح', style: faded))))),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if ('${m['text']}'.isNotEmpty) Text(tidy(m['text']), style: const TextStyle(fontSize: 16, height: 1.5)),
              Row(children: [
                Face(s, m['by'], size: 26),
                const SizedBox(width: 8),
                Expanded(child: Text('${s.nameOf(m['by'])}، ${dateOnly(DateTime.parse(m['day']))}', style: faded.copyWith(fontSize: 13))),
                if (hearts.isNotEmpty) Text('${hearts.length}', style: const TextStyle(color: tomato, fontWeight: FontWeight.w700)),
                IconButton(
                    tooltip: mine ? 'شيل القلب' : 'قلب',
                    onPressed: () => run(context, s, 'heart', {'id': m['id']}),
                    icon: Icon(mine ? Icons.favorite : Icons.favorite_border, color: tomato)),
                if (m['by'] == s.myId || s.isManager)
                  IconButton(
                      tooltip: 'مسح',
                      onPressed: () async {
                        if (await askAndRun(context, s, 'نمسح الذكرى دي عند العيلة كلها؟', 'امسح', 'memory_delete', {'id': m['id']})) {
                          setState(() => older.removeWhere((x) => x['id'] == m['id']));
                        }
                      },
                      icon: const Icon(Icons.delete_outline, color: Colors.black45)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _FullPhoto extends StatelessWidget {
  const _FullPhoto(this.s, this.id);
  final Store s;
  final int id;
  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: InteractiveViewer(maxScale: 5, child: Center(child: Image.network(s.photoUrl(id), headers: s.auth))));
}

class _MemoryForm extends StatefulWidget {
  const _MemoryForm(this.s, this.hint);
  final Store s;
  final String hint;
  @override
  State<_MemoryForm> createState() => _MemoryFormState();
}

class _MemoryFormState extends State<_MemoryForm> {
  late final text = TextEditingController(text: widget.hint);
  Uint8List? photo;
  DateTime day = dayOf(DateTime.now());
  bool busy = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> pick(ImageSource from) async {
    try {
      final f = await ImagePicker().pickImage(source: from, maxWidth: 1600, maxHeight: 1600, imageQuality: 88);
      if (f == null || !mounted) return;
      setState(() => busy = true);
      final small = await compute(shrinkPhoto, await f.readAsBytes());
      if (!mounted) return;
      if (small == null) toast(context, 'الصورة دي مش مدعومة. جرب واحدة تانية');
      setState(() => photo = small ?? photo);
    } catch (_) {
      if (mounted) toast(context, 'مقدرناش نفتح الصورة');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final nav = Navigator.of(context);
    setState(() => busy = true);
    final ok = await run(context, widget.s, 'memory_add',
        {'text': text.text, 'day': isoDay(day), if (photo != null) 'photo': base64Encode(photo!)}, ok: 'اتحفظت عند العيلة كلها');
    if (ok) return nav.pop();
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (photo != null)
          ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(photo!, height: 200, fit: BoxFit.cover))
        else
          Row(children: [
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: busy ? null : () => pick(ImageSource.gallery), icon: const Icon(Icons.photo_outlined), label: const Text('من الصور'))),
            if (!kIsWeb) ...[
              const SizedBox(width: 10),
              Expanded(
                  child: OutlinedButton.icon(
                      onPressed: busy ? null : () => pick(ImageSource.camera), icon: const Icon(Icons.photo_camera_outlined), label: const Text('صوّر'))),
            ],
          ]),
        if (photo != null) TextButton(onPressed: () => setState(() => photo = null), child: const Text('شيل الصورة')),
        const SizedBox(height: 12),
        TextField(controller: text, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'احكي اللي حصل')),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: day, firstDate: DateTime(1950), lastDate: DateTime.now());
              if (d != null) setState(() => day = d);
            },
            icon: const Icon(Icons.event),
            label: Text('حصلت ${daysBetween(day, DateTime.now()) == 0 ? 'النهاردة' : dateOnly(day)}')),
        const SizedBox(height: 16),
        FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'ثواني...' : 'احفظها')),
      ]);
}

// ---------------------------------------------------------------- صلة الرحم
class _Relatives extends StatelessWidget {
  const _Relatives(this.s);
  final Store s;

  @override
  Widget build(BuildContext context) {
    final all = s.list('relatives');
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      FilledButton.icon(
          onPressed: () => sheet(context, 'حد نتطمن عليه', (_) => _RelativeForm(s, null)),
          icon: const Icon(Icons.person_add_alt),
          label: const Text('ضيف حد من القرايب')),
      if (all.isEmpty) const Empty('تيتة، جدو، خالتك المسافرة. اكتب نتطمن عليهم كل كام يوم، وهنفكّركم لو محدش كلمهم'),
      const SizedBox(height: 12),
      for (final r in all) _card(context, r),
    ]);
  }

  Widget _card(BuildContext context, Json r) {
    final int left = r['left'];
    final calls = List<Json>.from(r['calls']);
    return Panel(
      onTap: () => sheet(context, r['name'], (_) => _RelativeForm(s, r)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(r['name'], style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          Text(left > 0 ? 'المكالمة الجاية ${inDays(left)}' : 'جه وقت المكالمة',
              style: TextStyle(color: left > 0 ? Colors.black54 : tomato, fontWeight: left > 0 ? null : FontWeight.w700, fontSize: 13)),
        ]),
        if (calls.isEmpty) const Text('لسه محدش سجّل مكالمة', style: faded),
        for (final c in calls.take(2))
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${s.nameOf(c['user'])}، ${when(at(c['at']))}${'${c['note']}'.isEmpty ? '' : ': ${tidy(c['note'])}'}', style: faded)),
        const SizedBox(height: 6),
        Text('اسألوا مثلًا: ${r['ask']}', style: const TextStyle(color: teal, height: 1.4)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          if ('${r['phone']}'.isNotEmpty)
            FilledButton.icon(
                onPressed: () => dial(context, r['phone']),
                icon: const Icon(Icons.call),
                label: const Text('اتصل')),
          FilledButton.tonal(onPressed: () => logCall(context, s, r), child: const Text('اتكلمنا')),
          if (calls.isNotEmpty && calls.first['user'] == s.myId && daysBetween(at(calls.first['at']), DateTime.now()) == 0)
            TextButton(onPressed: () => run(context, s, 'call_undo', {'id': r['id']}), child: const Text('تراجع')),
        ]),
      ]),
    );
  }
}

class _RelativeForm extends StatefulWidget {
  const _RelativeForm(this.s, this.r);
  final Store s;
  final Json? r;
  @override
  State<_RelativeForm> createState() => _RelativeFormState();
}

class _RelativeFormState extends State<_RelativeForm> {
  late final name = TextEditingController(text: widget.r?['name']);
  late final phone = TextEditingController(text: widget.r?['phone']);
  late int days = widget.r?['every_days'] ?? 7;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r, s = widget.s;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم', helperText: 'مثلًا: تيتة أم محمود')),
      const SizedBox(height: 12),
      TextField(
          controller: phone,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'رقم التليفون (اختياري)')),
      const SizedBox(height: 12),
      const Text('نتطمن عليه كل قد إيه؟'),
      const SizedBox(height: 8),
      Pick({for (final d in {3, 7, 14, 30, days}.toList()..sort()) d: every(d)}, days, (v) => setState(() => days = v)),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await run(context, s, 'relative_save', {'id': r?['id'], 'name': name.text, 'phone': toLatin(phone.text), 'every_days': days})) nav.pop();
          },
          child: const Text('حفظ')),
      if (r != null && (r['by'] == s.myId || s.isManager))
        TextButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await askAndRun(context, s, 'نشيل ${r['name']} من القايمة؟', 'شيل', 'relative_delete', {'id': r['id']})) nav.pop();
            },
            child: const Text('شيل من القايمة', style: TextStyle(color: tomato))),
    ]);
  }
}

// ---------------------------------------------------------------- مناسبات
class _Occasions extends StatelessWidget {
  const _Occasions(this.s);
  final Store s;

  @override
  Widget build(BuildContext context) {
    final all = s.list('occasions');
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      FilledButton.icon(
          onPressed: () => sheet(context, 'مناسبة جديدة', (_) => _OccasionForm(s, null)), icon: const Icon(Icons.add), label: const Text('ضيف مناسبة')),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: () => pickSeasons(context, s), icon: const Icon(Icons.nightlight_outlined), label: const Text('رمضان والأعياد')),
      if (all.isEmpty) const Empty('أعياد الميلاد والجواز وأي يوم مهم. هنفكّركم قبلها بـ3 أيام، من غير ما صاحبها يعرف'),
      const SizedBox(height: 12),
      for (final o in all)
        Panel(
            onTap: () => o['code'] != null ? pickSeasons(context, s) : sheet(context, 'تعديل المناسبة', (_) => _OccasionForm(s, o)),
            color: o['left'] == 0 ? cream : Colors.white,
            child: Row(children: [
              Text(occasionIcon(o), style: const TextStyle(fontSize: 30)),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(occasionTitle(o), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Text('${dateOf(o)}${o['age'] != null && o['age'] > 0 ? '، ${count(o['age'], 'سنة', 'سنتين', 'سنين')}' : ''}',
                    style: faded),
              ])),
              Text(inDays(o['left']), style: TextStyle(fontWeight: FontWeight.w700, color: o['left'] <= 3 ? tomato : teal)),
            ])),
    ]);
  }
}

class _OccasionForm extends StatefulWidget {
  const _OccasionForm(this.s, this.o);
  final Store s;
  final Json? o;
  @override
  State<_OccasionForm> createState() => _OccasionFormState();
}

class _OccasionFormState extends State<_OccasionForm> {
  late final o = widget.o;
  late final name = TextEditingController(text: o?['name']);
  late String kind = o?['kind'] ?? 'birthday';
  late int? person = o?['person'];
  late DateTime? day = o == null ? null : DateTime(o!['year'] ?? 2024, o!['month'], o!['day']);
  late bool knowYear = o == null || o!['year'] != null;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Pick(const {'birthday': '🎂 عيد ميلاد', 'anniversary': '💍 عيد جواز', 'other': '🎉 مناسبة تانية'}, kind, (v) => setState(() => kind = v)),
      const SizedBox(height: 12),
      TextField(
          controller: name,
          decoration: InputDecoration(labelText: kind == 'other' ? 'اسم المناسبة' : 'بتاع مين؟', helperText: kind == 'anniversary' ? 'مثلًا: بابا وماما' : null)),
      if (kind == 'birthday') ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final p in s.people)
            ChoiceChip(
                label: Text(p['name']),
                selected: person == p['id'],
                onSelected: (on) => setState(() {
                      person = on ? p['id'] : null;
                      if (on) name.text = p['name'];
                    })),
        ]),
        if (person != null) const Text('مش هنبعتله التذكير، عشان تلحقوا تحضّروا مفاجأة', style: faded),
      ],
      const SizedBox(height: 12),
      OutlinedButton.icon(
          onPressed: () async {
            final d = await showDatePicker(
                context: context,
                initialDate: day ?? DateTime(DateTime.now().year - 20, DateTime.now().month, DateTime.now().day),
                firstDate: DateTime(1920),
                lastDate: DateTime.now(),
                initialDatePickerMode: DatePickerMode.year);
            if (d != null) setState(() => day = d);
          },
          icon: const Icon(Icons.event),
          label: Text(day == null ? 'اختار التاريخ' : knowYear ? dateOnly(day!) : '${day!.day}/${day!.month}')),
      CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('السنة مظبوطة، احسب العمر'),
          value: knowYear,
          onChanged: (v) => setState(() => knowYear = v!)),
      FilledButton(
          onPressed: day == null
              ? null
              : () async {
                  final nav = Navigator.of(context);
                  if (await run(context, s, 'occasion_save', {
                    'id': o?['id'], 'name': name.text, 'kind': kind, 'month': day!.month, 'day': day!.day,
                    'year': knowYear ? day!.year : null, 'person': kind == 'birthday' ? person : null,
                  })) {
                    nav.pop();
                  }
                },
          child: const Text('حفظ')),
      if (o != null && (o!['by'] == s.myId || s.isManager))
        TextButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await askAndRun(context, s, 'نمسح ${occasionTitle(o!)}؟', 'امسح', 'occasion_delete', {'id': o!['id']})) nav.pop();
            },
            child: const Text('مسح المناسبة', style: TextStyle(color: tomato))),
    ]);
  }
}

// ---------------------------------------------------------------- شكرًا
class _Thanks extends StatelessWidget {
  const _Thanks(this.s);
  final Store s;

  Future<void> say(BuildContext context, Json p) async {
    final t = await askText(context, 'شكرًا يا ${p['name']}', label: 'على إيه؟ مثلًا: على الغدا الحلو', button: 'ابعت', lines: 2);
    if (t != null && context.mounted) await run(context, s, 'thanks_add', {'target': p['id'], 'text': t}, ok: 'وصلت 💛');
  }

  @override
  Widget build(BuildContext context) {
    final others = s.people.where((p) => p['id'] != s.myId).toList();
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (others.isNotEmpty)
        Panel(
            color: cream,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('مين يستاهل كلمة شكر النهاردة؟', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Wrap(spacing: 14, runSpacing: 10, children: [
                for (final p in others)
                  InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => say(context, p),
                      child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Column(children: [Face(s, p['id'], size: 50), const SizedBox(height: 4), Text(p['name'])]))),
              ]),
            ])),
      if (s.list('thanks').isEmpty) Empty(others.isEmpty ? 'لما العيلة تدخل هتقدروا تشكروا بعض هنا' : 'كلمة صغيرة بتفرق. ابدأ أنت'),
      for (final t in s.list('thanks'))
        Panel(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('💛', style: TextStyle(fontSize: 22)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tidy(t['text']), style: const TextStyle(fontSize: 16, height: 1.4)),
            Text('${s.nameOf(t['sender'])} لـ${s.nameOf(t['target'])}، ${when(at(t['at']))}', style: faded.copyWith(fontSize: 13)),
          ])),
          if (t['sender'] == s.myId)
            IconButton(
                tooltip: 'مسح',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 20, color: Colors.black45),
                onPressed: () => askAndRun(context, s, 'نمسحها؟', 'امسح', 'thanks_delete', {'id': t['id']})),
        ])),
    ]);
  }
}
