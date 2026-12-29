// كل واحد في العيلة: هو فين، نكلمه إزاي، ومقاساته. وزرار المساعدة.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'asks.dart';
import 'front.dart';
import 'locate.dart';
import 'map.dart';
import 'store.dart';
import 'together.dart' show sayThanks;
import 'ui.dart';

String phoneFor(Store s, int id) => s.map('profiles')['$id']?['phone'] ?? '';

/// «ماما»، «ابن»... أو فاضي لو لسه ماتحددتش
String relationOf(Json? p) => relations[p?['relation']] ?? '';

/// رقم مصري زي 010... محتاج كود البلد عشان واتساب
String? whatsapp(String phone) {
  final n = phone.replaceAll(RegExp('[^0-9+]'), '');
  if (RegExp(r'^01\d{9}$').hasMatch(n)) return '2$n';
  return RegExp(r'^(\+|00)\d{8,15}$').hasMatch(n) ? n.replaceFirst(RegExp(r'^(\+|00)'), '') : null;
}

Future<void> openWhatsapp(BuildContext context, String number) async {
  final ok = await launchUrl(Uri.https('wa.me', '/$number'), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) toast(context, 'مش لاقي واتساب على الجهاز');
}

// ---------------------------------------------------------------- أنا فين
const _spots = ['الشغل', 'المدرسة', 'الجامعة', 'النادي', 'الدرس', 'مشوار', 'عند قرايبنا'];

/// تلات زراير: في البيت، في السكة، برا. اللي متختار منوّر زي الشباك
class StatusPicker extends StatelessWidget {
  const StatusPicker(this.s, {super.key});
  final Store s;

  Future<void> _out(BuildContext context) async {
    final label = await sheet<String>(
        context,
        'برا فين؟',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final x in _spots) ActionChip(label: Text(x), onPressed: () => Navigator.pop(c, x)),
              ]),
              const SizedBox(height: 14),
              OutlinedButton(
                  onPressed: () async {
                    final t = await askText(c, 'فين؟', label: 'مثلًا: عند الدكتور', button: 'قول للعيلة');
                    if (t != null && c.mounted) Navigator.pop(c, t);
                  },
                  child: const Text('مكان تاني')),
              TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('برا وخلاص')),
            ]));
    if (label != null && context.mounted) await run(context, s, 'status_set', {'where': 'out', 'label': label});
  }

  @override
  Widget build(BuildContext context) {
    final now = s.where(s.myId)?['kind'];
    Widget button(String kind, IconData icon, String text) => Expanded(
          child: Semantics(
            selected: now == kind,
            child: Material(
              color: now == kind ? yolk : mist,
              borderRadius: BorderRadius.circular(13),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                  onTap: () => kind == 'out' ? _out(context) : run(context, s, 'status_set', {'where': now == kind ? '' : kind}),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                      child: Column(children: [
                        Icon(icon, size: 22),
                        const SizedBox(height: 2),
                        FittedBox(fit: BoxFit.scaleDown, child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5))),
                      ]))),
            ),
          ),
        );
    return Row(children: [
      button('home', Icons.home_rounded, 'في البيت'),
      const SizedBox(width: 8),
      button('way', Icons.directions_walk_rounded, 'في السكة'),
      const SizedBox(width: 8),
      button('out', Icons.explore_rounded, now == 'out' ? placeWord(s.where(s.myId)) : 'برا'),
    ]);
  }
}

// ---------------------------------------------------------------- شباك حد
Future<void> openPerson(BuildContext context, Store s, int id) => sheet(
    context,
    id == s.myId ? 'أنت فين؟' : s.nameOf(id),
    (_) => ListenableBuilder(listenable: s, builder: (c, _) => s.state == null || s.person(id) == null ? const SizedBox() : _Person(s, id)));

class _Person extends StatelessWidget {
  const _Person(this.s, this.id);
  final Store s;
  final int id;

  @override
  Widget build(BuildContext context) {
    final p = s.person(id)!, w = s.where(id), phone = phoneFor(s, id), track = s.map('track')['$id'];
    final mine = id == s.myId, rel = relationOf(p);
    final leave = s.list('asks').where((a) => a['user'] == id && a['ask'] == 'outing' && a['status'] == 'yes' && at(a['until']).isAfter(DateTime.now())).firstOrNull;
    final wa = whatsapp(phone);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
          color: sand,
          padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
          child: Row(children: [
            WindowOf(s, id, size: const Size(104, 88)),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(w == null ? 'محدش يعرف لسه' : placeWord(w), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.3)),
              if (w != null) Text('${w['auto'] == 1 ? 'آخر تحديث' : 'من'} ${when(at(w['at']))}', style: const TextStyle(color: Color(0xFF68431F))),
              if (rel.isNotEmpty) Text(rel, style: const TextStyle(color: Color(0xFF68431F))),
            ])),
          ])),
      if (mine) ...[
        StatusPicker(s),
        const SizedBox(height: 8),
        const Text('بتتمسح لوحدها بعد 12 ساعة.', style: faded),
        if (s.isKid) ...[const SizedBox(height: 10), LinkCard(Icons.my_location_rounded, 'مكاني على الخريطة', sharingLine(s), color: mist, tint: Colors.white, onTap: () => openTool(context, s, 'place'))],
      ] else ...[
        if (leave != null) Panel(color: cream, child: Text('${say(p, 'معاه', 'معاها')} إذن لحد ${clock(at(leave['until']))}: ${leave['title']}')),
        if (phone.isEmpty)
          Text('مفيش رقم مسجّل لـ${p['name']}.', style: faded)
        else
          Row(children: [
            Expanded(child: FilledButton.icon(onPressed: () => dial(context, phone), icon: const Icon(Icons.call_rounded), label: const Text('اتصل'))),
            if (wa != null) ...[
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton.icon(onPressed: () => openWhatsapp(context, wa), icon: const Icon(Icons.chat_rounded), label: const Text('واتساب'))),
            ],
          ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          if (track?['lat'] != null) ActionChip(avatar: const Icon(Icons.map_rounded, size: 18), label: const Text('على الخريطة'), onPressed: () => openTool(context, s, 'map')),
          ActionChip(avatar: const Icon(Icons.favorite_rounded, size: 18, color: tomato), label: const Text('كلمة شكر'), onPressed: () => sayThanks(context, s, p)),
          ActionChip(
              avatar: const Icon(Icons.front_hand_rounded, size: 18),
              label: const Text('اطلب حاجة'),
              onPressed: () async {
                final t = await askText(context, 'الطلب من ${p['name']}', label: 'مثلًا: هات عيش وأنت راجع', button: 'ابعت');
                if (t != null && context.mounted) await run(context, s, 'post', {'kind': 'request', 'text': t, 'target': id}, ok: 'اتبعتت');
              }),
          if (s.isParent && kids.contains(p['relation']))
            ActionChip(
                avatar: const Icon(Icons.star_rounded, size: 18, color: Color(0xFFE0A200)), label: const Text('نقط زيادة'), onPressed: () => giveBonus(context, s, p)),
        ]),
        if (track?['lat'] != null) ...[
          const SizedBox(height: 10),
          Text(['دقة المكان حوالي ${far(track['acc'])}', if (track['battery'] != null) 'شحن الموبايل ${track['battery']}%'].join('، '), style: faded),
        ],
      ],
    ]);
  }
}

// ---------------------------------------------------------------- محتاج مساعدة
/// مصر بس. الأرقام دي قصيرة وبتشتغل من أي موبايل
const emergency = {'123': 'الإسعاف', '122': 'النجدة', '180': 'المطافي', '16000': 'نجدة الطفل'};

/// نداءات شغالة دلوقتي، فوق أي حاجة تانية في الصفحة
class HelpCards extends StatelessWidget {
  const HelpCards(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final h in s.list('helps')) _card(context, h),
      ]);

  Widget _card(BuildContext context, Json h) {
    final int id = h['user'];
    final p = s.person(id), mine = id == s.myId, phone = phoneFor(s, id), seen = List<int>.from(h['seen']);
    final white = OutlinedButton.styleFrom(foregroundColor: tomato, backgroundColor: Colors.white, side: BorderSide.none);
    return Panel(
      color: tomato,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(mine ? 'نداءك اتبعت للعيلة كلها' : '${s.nameOf(id)} ${say(p, 'محتاج', 'محتاجة', 'محتاج')} مساعدة',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.3)),
          if ('${h['text']}'.isNotEmpty) Text('${h['text']}', style: const TextStyle(fontSize: 16)),
          Text(when(at(h['at']))),
          if (seen.isNotEmpty) Text('شافوه: ${seen.map(s.nameOf).join('، ')}'),
          const SizedBox(height: 10),
          if (mine)
            OutlinedButton(style: white, onPressed: () => run(context, s, 'help_seen', {'id': h['id']}, ok: 'الحمد لله. العيلة عرفت'), child: const Text('خلاص، أنا تمام'))
          else
            Wrap(spacing: 8, runSpacing: 6, children: [
              if (phone.isNotEmpty) OutlinedButton.icon(style: white, onPressed: () => dial(context, phone), icon: const Icon(Icons.call_rounded), label: const Text('اتصل')),
              if (h['lat'] != null)
                OutlinedButton.icon(style: white, onPressed: () => openOutside(context, h['lat'], h['lng']), icon: const Icon(Icons.map_rounded), label: const Text('المكان')),
              if (!seen.contains(s.myId)) OutlinedButton(style: white, onPressed: () => run(context, s, 'help_seen', {'id': h['id']}), child: const Text('شفته، وهتصرف')),
            ]),
        ]),
      ),
    );
  }
}

/// المكالمة الأول لأنها أسرع حاجة. النداء بعدها
class HelpPage extends StatefulWidget {
  const HelpPage(this.s, {super.key});
  final Store s;
  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  final text = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> send() async {
    setState(() => busy = true);
    final w = await whereNow();
    if (!mounted) return;
    final ok = await run(context, widget.s, 'help_call', {'text': text.text.trim(), if (w != null) ...{'lat': w.lat, 'lng': w.lng}},
        ok: w == null ? 'اتبعت للعيلة كلها' : 'اتبعت للعيلة كلها ومعاه مكانك');
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final near = [...s.parents, ...s.adults.where((p) => p['relation'] != 'mom' && p['relation'] != 'dad'), ...s.children]
        .where((p) => p['id'] != s.myId && phoneFor(s, p['id']).isNotEmpty)
        .toList();
    Widget call(Widget lead, String name, String number, String shown) => Panel(
        onTap: () => dial(context, number),
        padding: const EdgeInsets.all(12),
        child: Line(lead, name, tidy(shown), end: const IconTile(Icons.call_rounded, tint: teal, color: Colors.white, size: 46)));
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      HelpCards(s),
      const Section('اتصل الأول، أسرع حاجة'),
      if (near.isEmpty) const Empty('لسه مفيش أرقام مسجلة. اكتبوا أرقامكم في «أرقام ومقاسات»'),
      for (final p in near) call(Face(s, p['id'], size: 46), p['name'], phoneFor(s, p['id']), phoneFor(s, p['id'])),
      const Section('وابعت نداء للعيلة كلها'),
      Panel(
          color: blush,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: text, maxLength: 200, decoration: const InputDecoration(fillColor: Colors.white, counterText: '', labelText: 'إيه اللي حصل؟ (اختياري)')),
            const SizedBox(height: 10),
            FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: tomato, minimumSize: const Size(64, 54)),
                onPressed: busy ? null : send,
                icon: const Icon(Icons.sos_rounded),
                label: Text(busy ? 'ثواني...' : 'ابعت نداء')),
            const SizedBox(height: 8),
            Text('${hasGps ? 'بيتبعت معاه مكانك مرة واحدة لو سمحت للموبايل. ' : ''}اللي تطبيقه مقفول ممكن يوصله متأخر، فالمكالمة أضمن.', style: faded),
          ])),
      const Section('أرقام الطوارئ في مصر'),
      Cells([
        for (final e in emergency.entries)
          Panel(
              onTap: () => dial(context, e.key),
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.key, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: tomato, height: 1.2)),
                Text(e.value, style: const TextStyle(fontWeight: FontWeight.w700)),
              ])),
      ], wide: 170),
    ]);
  }
}

// ---------------------------------------------------------------- أرقام ومقاسات
const sizeNames = {'top': 'فوق', 'bottom': 'بنطلون', 'shoes': 'جزمة', 'note': 'ملاحظة'};

class ProfilesPage extends StatelessWidget {
  const ProfilesPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) => PageList(store: s, children: [
        const Padding(padding: EdgeInsets.fromLTRB(4, 8, 4, 12), child: Text('رقم كل واحد ومقاساته، عشان الهدايا والهدوم من غير ما تسأل.', style: faded)),
        for (final p in s.people) _card(context, p),
      ]);

  Widget _card(BuildContext context, Json p) {
    final x = Json.from(s.map('profiles')['${p['id']}'] ?? const {'phone': '', 'sizes': {}}), sizes = Json.from(x['sizes']);
    final edit = p['id'] == s.myId || s.isParent || s.isManager, phone = '${x['phone']}';
    return Panel(
        onTap: edit ? () => sheet(context, p['id'] == s.myId ? 'رقمي ومقاساتي' : p['name'], (_) => _ProfileForm(s, p['id'], phone, sizes)) : null,
        child: Line(
          Face(s, p['id'], size: 46),
          p['name'],
          phone.isEmpty && sizes.isEmpty ? (edit ? 'دوس عشان تكتب الرقم والمقاسات' : 'لسه مفيش حاجة مكتوبة') : null,
          more: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (phone.isNotEmpty) Text(tidy(phone), style: faded),
            if (sizes.keys.any((k) => k != 'note'))
              Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final e in sizeNames.entries)
                      if (e.key != 'note' && sizes[e.key] != null)
                        Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: dew, borderRadius: BorderRadius.circular(9)),
                            child: Text('${e.value}: ${sizes[e.key]}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
                  ])),
            if (sizes['note'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${sizes['note']}', style: faded)),
          ]),
          end: phone.isEmpty || p['id'] == s.myId
              ? null
              : IconButton.filledTonal(tooltip: 'اتصل بـ${p['name']}', onPressed: () => dial(context, phone), icon: const Icon(Icons.call_rounded, color: teal)),
        ));
  }
}

class _ProfileForm extends StatefulWidget {
  const _ProfileForm(this.s, this.id, this.phone, this.sizes);
  final Store s;
  final int id;
  final String phone;
  final Json sizes;
  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  late final phone = TextEditingController(text: widget.phone);
  late final size = {for (final k in sizeNames.keys) k: TextEditingController(text: widget.sizes[k])};

  @override
  void dispose() {
    for (final c in [phone, ...size.values]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'رقم التليفون')),
        const SizedBox(height: 12),
        Row(children: [
          for (final k in const ['top', 'bottom', 'shoes']) ...[
            if (k != 'top') const SizedBox(width: 8),
            Expanded(child: TextField(controller: size[k], maxLength: 20, decoration: InputDecoration(labelText: sizeNames[k], counterText: ''))),
          ],
        ]),
        const SizedBox(height: 12),
        TextField(controller: size['note'], maxLength: 100, decoration: const InputDecoration(labelText: 'ملاحظة للهدايا', counterText: '', helperText: 'مثلًا: بيحب الأزرق')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, 'profile_set',
                  {'user': widget.id, 'phone': toLatin(phone.text), 'sizes': {for (final e in size.entries) e.key: e.value.text.trim()}}, ok: 'اتحفظت')) {
                nav.pop();
              }
            },
            child: const Text('حفظ')),
      ]);
}

/// صاحب العيلة بيحدد مين ماما ومين بابا، ليه ولغيره
class RelationPick extends StatelessWidget {
  const RelationPick(this.s, this.p, {super.key});
  final Store s;
  final Json p;
  @override
  Widget build(BuildContext context) =>
      Pick<String?>(relations, p['relation'], (v) => run(context, s, 'member_relation', {'user': p['id'], 'relation': v == p['relation'] ? null : v}));
}

/// مين مين، لكل اللي صفتهم لسه مش محددة
Future<void> openRelations(BuildContext context, Store s) => sheet(
    context,
    'مين مين في العيلة؟',
    (_) => ListenableBuilder(
        listenable: s,
        builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('ماما وبابا بيشوفوا طلبات الأولاد ومكانهم لما يشغّلوه، والأولاد ليهم مصروف ونقط.', style: faded),
              for (final p in s.people) ...[
                const SizedBox(height: 16),
                Row(children: [Face(s, p['id'], size: 32), const SizedBox(width: 10), Text(p['name'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))]),
                const SizedBox(height: 8),
                RelationPick(s, p),
              ],
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('تمام')),
            ])));
