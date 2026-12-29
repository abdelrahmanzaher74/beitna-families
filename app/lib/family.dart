import 'dart:math';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'people.dart' show RelationPick, relationOf;
import 'store.dart';
import 'ui.dart';
import 'welcome.dart' show CodeBox;

const roles = {'owner': 'صاحب العيلة', 'admin': 'مسؤول', 'member': 'عضو'};
const levelNames = {0: 'مقفول', 1: 'يشوف', 2: 'يعدّل'};

class FamilyPage extends StatelessWidget {
  const FamilyPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final invites = s.list('invites');
    final alone = s.people.length == 1 && invites.isEmpty;
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (s.isOwner && s.me['has_recovery'] == false)
        Panel(
            color: cream,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('مفيش كود استرجاع لحسابك', style: TextStyle(fontWeight: FontWeight.w700)),
              const Text('لو نسيت الباسورد مش هتعرف ترجع للعيلة.'),
              TextButton(onPressed: () => newRecovery(context, s), child: const Text('اعمل كود')),
            ])),
      if (alone && s.isManager)
        const Panel(color: leaf, child: Text('التطبيق ده مالوش طعم لوحدك. ادعي العيلة، وكل واحد ليه كود لوحده.', style: TextStyle(height: 1.5))),
      for (final p in s.people)
        Panel(
          onTap: s.isManager && (s.isOwner || p['role'] == 'member')
              ? () => open(context, s, p['name'], (_) => _MemberPage(s, p['id'], key: ValueKey(p['id'])))
              : null,
          padding: const EdgeInsets.all(14),
          child: Line(Face(s, p['id'], size: 48), '${p['name']}${p['id'] == s.myId ? ' (أنت)' : ''}',
              [if (relationOf(p).isNotEmpty) relationOf(p), if (p['role'] != 'member' || relationOf(p).isEmpty) roles[p['role']]!].join('، '),
              end: s.isManager && (s.isOwner || p['role'] == 'member') ? go : null),
        ),
      if (s.isManager) ...[
        FilledButton.icon(
            onPressed: () => sheet(context, 'دعوة لحد من العيلة', (_) => _InviteForm(s)),
            icon: const Icon(Icons.person_add_alt),
            label: const Text('ادعي حد من العيلة')),
        if (invites.isNotEmpty) const Section('دعوات لسه ما اتستخدمتش'),
        for (final i in invites)
          Panel(
              padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
              child: Line(
                  const IconTile(Icons.mail_outline_rounded),
                  i['label'],
                  [if (relationOf(i).isNotEmpty && relationOf(i) != i['label']) relationOf(i), if (i['role'] != 'member') roles[i['role']]!, 'بتخلص ${when(at(i['expires']))}'].join('، '),
                  end: TextButton(
                      onPressed: () => askAndRun(context, s, 'نلغي دعوة ${i['label']}؟ الكود هيبطّل يشتغل.', 'الغيها', 'invite_cancel', {'id': i['id']}),
                      child: const Text('الغي')))),
      ],
      const Section('حسابي'),
      Panel(child: _Account(s)),
      const Center(child: Text('نسخة تجريبية', style: TextStyle(color: pale, fontSize: 12))),
    ]);
  }
}

Future<void> newRecovery(BuildContext context, Store s) async {
  final pw = await askText(context, 'اكتب الباسورد الأول', label: 'الباسورد', button: 'اعمل كود جديد', secret: true);
  if (pw == null || !context.mounted) return;
  try {
    final r = await s.act('recovery_new', {'confirm': pw});
    if (!context.mounted) return;
    await sheet(
        context,
        'كود الاسترجاع الجديد',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('احفظه في مكان أمان. مش هيظهر تاني، وأي كود قديم بطّل يشتغل.', style: TextStyle(height: 1.5)),
              const SizedBox(height: 12),
              CodeBox(r['recovery']),
              FilledButton(onPressed: () => Navigator.pop(c), child: const Text('حفظته')),
            ]));
  } on ApiException catch (e) {
    if (context.mounted) toast(context, e.message);
  }
}

class _Account extends StatelessWidget {
  const _Account(this.s);
  final Store s;

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String t, VoidCallback onTap, {Color? color}) => ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(icon, color: color),
        title: Text(t, style: TextStyle(fontSize: 15, color: color)),
        onTap: onTap);

    Future<void> rename(String title, String action, String now) async {
      final t = await askText(context, title, label: 'الاسم', initial: now);
      if (t != null && context.mounted) await run(context, s, action, {'name': t}, ok: 'اتغير');
    }

    Future<void> goodbye(String title, String warn, String yes, String action) async {
      if (!await confirm(context, warn, yes) || !context.mounted) return;
      final pw = await askText(context, title, label: 'اكتب الباسورد للتأكيد', button: yes, secret: true);
      if (pw != null && context.mounted) await run(context, s, action, {'confirm': pw});
    }

    return Column(children: [
      row(Icons.edit_outlined, 'غيّر اسمي', () => rename('اسمك', 'rename_me', s.me['name'])),
      if (s.isManager) row(Icons.home_outlined, 'غيّر اسم العيلة', () => rename('اسم العيلة', 'family_rename', s.map('family')['name'])),
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          secondary: const Icon(Icons.notifications_none),
          title: const Text('نبّهني بسؤال كل يوم', style: TextStyle(fontSize: 15)),
          value: s.map('prefs')['daily'] == true,
          onChanged: (v) => run(context, s, 'prefs_set', {'daily': v})),
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          secondary: const Icon(Icons.text_increase),
          title: const Text('خط كبير', style: TextStyle(fontSize: 15)),
          value: s.big,
          onChanged: s.setBig),
      row(Icons.lock_outline, 'غيّر الباسورد', () => sheet(context, 'باسورد جديد', (_) => _PasswordForm(s))),
      if (s.isOwner) row(Icons.key_outlined, 'كود استرجاع جديد', () => newRecovery(context, s)),
      row(Icons.shield_outlined, 'خصوصية بيانات العيلة', () => openPrivacy(context, s)),
      row(Icons.logout, 'خروج', () async {
        if (await confirm(context, 'تخرج من حسابك على الموبايل ده؟', 'خروج')) await s.logout();
      }),
      if (s.isOwner)
        row(
            Icons.delete_forever_outlined,
            'امسح العيلة كلها',
            () => goodbye('مسح ${s.map('family')['name']}', 'كل حاجة هتتمسح لكل العيلة: الحسابات والمصاريف والذكريات والصور. مفيش رجوع في ده.',
                'امسح كل حاجة', 'family_delete'),
            color: tomato)
      else
        row(
            Icons.person_off_outlined,
            'امسح حسابي',
            () => goodbye('مسح حسابي', 'حسابك ومصاريفك الشخصية وإجاباتك هيتمسحوا. الذكريات والرسايل اللي شاركتها مع العيلة هتفضل عندهم.', 'امسح حسابي',
                'account_delete'),
            color: tomato),
    ]);
  }
}

class _PasswordForm extends StatefulWidget {
  const _PasswordForm(this.s);
  final Store s;
  @override
  State<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<_PasswordForm> {
  final old = TextEditingController(), fresh = TextEditingController();
  @override
  void dispose() {
    old.dispose();
    fresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: old, obscureText: true, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'الباسورد الحالي')),
        const SizedBox(height: 12),
        TextField(
            controller: fresh,
            obscureText: true,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'الباسورد الجديد', helperText: '8 حروف على الأقل')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, 'password_change', {'confirm': old.text, 'password': fresh.text}, ok: 'اتغير. باقي أجهزتك هتحتاج تدخل تاني')) {
                nav.pop();
              }
            },
            child: const Text('غيّره')),
      ]);
}

/// جدول الصلاحيات: سيكشن وقدامه مقفول / يشوف / يعدّل
class LevelsEditor extends StatelessWidget {
  const LevelsEditor(this.s, this.levels, this.onChange, {super.key});
  final Store s;
  final Map<String, int> levels;
  final void Function(String id, int level) onChange;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final x in s.list('manage').where((x) => x['enabled'] == 1))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(child: Text('${x['icon']} ${x['title']}', style: const TextStyle(fontSize: 15))),
              SegmentedButton<int>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  segments: [
                    for (final l in levelNames.entries)
                      ButtonSegment(
                          value: l.key,
                          label: Text(l.value, style: const TextStyle(fontSize: 13)),
                          // المسؤول مايديش أكتر من اللي معاه
                          enabled: s.isOwner || l.key <= (s.section(x['id'])?['level'] ?? 0) || l.key <= (levels[x['id']] ?? 0)),
                  ],
                  selected: {levels[x['id']] ?? 0},
                  onSelectionChanged: (v) => onChange(x['id'], v.first)),
            ]),
          ),
      ]);
}

class _InviteForm extends StatefulWidget {
  const _InviteForm(this.s);
  final Store s;
  @override
  State<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends State<_InviteForm> {
  final name = TextEditingController();
  String role = 'member';
  String? relation;
  late Map<String, int> levels = defaults('member');
  final changed = <String>{};
  String? code;

  Map<String, int> defaults(String r) {
    final d = Map<String, int>.from(widget.s.map('defaults')[r]);
    if (widget.s.isOwner) return d;
    return {for (final e in d.entries) e.key: min(e.value, widget.s.section(e.key)?['level'] ?? 0)};
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  /// ماما وبابا بيبقوا مسؤولين من الأول، والأولاد مابيشوفوش فلوس البيت. وكله بيتغير من تحت
  void pick(String? r) => setState(() {
        final old = relations[relation];
        relation = r;
        if (name.text.trim().isEmpty || name.text == old) name.text = const {'mom', 'dad', 'grandpa', 'grandma'}.contains(r) ? relations[r]! : '';
        setRole(widget.s.isOwner && const {'mom', 'dad'}.contains(r) ? 'admin' : 'member');
      });

  void setRole(String r) {
    role = r;
    levels = defaults(r);
    changed.clear();
    if (r == 'member' && kids.contains(relation) && levels.containsKey('money')) {
      levels['money'] = 0;
      changed.add('money');
    }
  }

  Future<void> create() async {
    if (relation == null) return toast(context, 'اختار هو مين في العيلة');
    try {
      final r = await widget.s.act('invite_create', {
        'label': name.text,
        'role': role,
        'relation': relation,
        'levels': {for (final k in changed) k: levels[k]},
      });
      if (mounted) setState(() => code = r['code']);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    if (code != null) {
      final text = 'تعالى معانا على تطبيق بيتنا 🏡\nافتح التطبيق، واختار «معايا كود دعوة»، واكتب:\n$code\nالكود ليك لوحدك وبيشتغل أسبوع.';
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('ابعت الكود ده لـ${name.text.trim()}. بيشتغل مرة واحدة ولمدة أسبوع، ومش هيظهر تاني.', style: const TextStyle(height: 1.5)),
        const SizedBox(height: 12),
        CodeBox(code!),
        FilledButton.icon(
            onPressed: () async {
              final ok = await launchUrl(Uri.https('wa.me', '/', {'text': text}), mode: LaunchMode.externalApplication).catchError((_) => false);
              if (!ok && context.mounted) toast(context, 'مش لاقي واتساب. انسخ الكود وابعته');
            },
            icon: const Icon(Icons.send),
            label: const Text('ابعته على واتساب')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('تمام')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // ماما وبابا بيشوفوا مكان الأولاد، فصاحب العيلة بس اللي يدعيهم
      Pick<String?>({for (final r in relations.entries) if (s.isOwner || (r.key != 'mom' && r.key != 'dad')) r.key: r.value}, relation, pick),
      const SizedBox(height: 14),
      TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم', helperText: 'زي ما بتنادوه في البيت')),
      if (s.isOwner) ...[
        const SizedBox(height: 14),
        Pick({'member': 'عضو', 'admin': 'مسؤول معايا'}, role, (r) => setState(() => setRole(r))),
        const SizedBox(height: 6),
        Text(role == 'admin' ? 'المسؤول بيدعي ناس ويعمل أقسام ويظبط الصلاحيات.' : 'العضو بيستخدم الأقسام المفتوحة ليه بس.', style: faded),
      ],
      const Section('مسموح بإيه؟'),
      LevelsEditor(s, levels, (k, v) => setState(() {
            levels[k] = v;
            changed.add(k);
          })),
      const SizedBox(height: 16),
      FilledButton(onPressed: create, child: const Text('اعمل الكود')),
    ]);
  }
}

class _MemberPage extends StatefulWidget {
  const _MemberPage(this.s, this.id, {super.key});
  final Store s;
  final int id;
  @override
  State<_MemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends State<_MemberPage> {
  Future<void> reset(Json p) async {
    if (!await confirm(context, 'نطلّع كود باسورد لـ${p['name']}؟ اللي معاه الكود يقدر يدخل بالحساب ده.', 'طلّع الكود') || !mounted) return;
    try {
      final r = await widget.s.act('member_reset', {'user': widget.id});
      if (!mounted) return;
      await sheet(
          context,
          'كود باسورد جديد',
          (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('من شاشة الدخول: «نسيت الباسورد»، واسم المستخدم ${r['username']}، والكود ده. بيشتغل يوم واحد.', style: const TextStyle(height: 1.5)),
                const SizedBox(height: 12),
                CodeBox(r['code']),
              ]));
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final p = s.people.where((x) => x['id'] == widget.id).firstOrNull;
    if (p == null) return const Empty('مش موجود في العيلة دلوقتي');
    final me = p['id'] == s.myId;
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      Line(Face(s, p['id'], size: 56), roles[p['role']]!, '${p['username']}'),
      if (s.isOwner) ...[
        const Section('مين في العيلة؟'),
        RelationPick(s, p),
        const SizedBox(height: 8),
        const Text('ماما وبابا بيردوا على طلبات الأولاد، ويشوفوا مكانهم لما يشغّلوه.', style: faded),
      ],
      const Section('الصلاحيات'),
      Panel(
          child: LevelsEditor(s, Map<String, int>.from(p['levels']),
              (k, v) => run(context, s, 'member_levels', {'user': p['id'], 'levels': {k: v}}))),
      const Text('المصاريف الشخصية والرسايل الخاصة مش بتظهر لحد غير صاحبها، ولا حتى ليك.', style: faded),
      if (!me) ...[
        const Section('الحساب'),
        if (s.isOwner)
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                  onPressed: () => p['role'] == 'admin'
                      ? askAndRun(context, s, 'نرجّع ${p['name']} عضو عادي؟', 'أيوه', 'member_role', {'user': p['id'], 'role': 'member'})
                      : askAndRun(context, s, 'نضيف ${p['name']} للمسؤولين؟ المسؤول بيدعي ناس ويعمل أقسام ويظبط صلاحيات الأعضاء.', 'أيوه', 'member_role',
                          {'user': p['id'], 'role': 'admin'}),
                  child: Text(p['role'] == 'admin' ? 'رجوع لعضو عادي' : 'ترقية لمسؤول'))),
        Padding(padding: const EdgeInsets.only(bottom: 8), child: OutlinedButton(onPressed: () => reset(p), child: const Text('الباسورد اتنسى؟ طلّع كود جديد'))),
        if (s.isOwner)
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                  onPressed: () => askAndRun(context, s, 'العيلة كلها هتبقى تحت إدارة ${p['name']}، وأنت هتبقى مسؤول عادي. مش هتقدر ترجّعها بنفسك.',
                      'انقل الملكية', 'transfer', {'user': p['id']}),
                  child: const Text('نقل ملكية العيلة'))),
        TextButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await askAndRun(context, s, 'نشيل ${p['name']} من العيلة؟ الحساب والمصاريف الشخصية هيتمسحوا.', 'أيوه', 'member_remove', {'user': p['id']})) nav.pop();
            },
            child: const Text('إخراج من العيلة', style: TextStyle(color: tomato))),
      ],
    ]);
  }
}
