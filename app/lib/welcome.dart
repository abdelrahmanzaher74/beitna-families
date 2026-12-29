import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'front.dart';
import 'store.dart';
import 'ui.dart';

/// أقسام البداية. الاسم والشرح هنا، والتفاصيل عند السيرفر.
const starters = {
  'money': ('💵 فلوس البيت', 'المصاريف، والباقي معاكم كام'),
  'fridge': ('❄️ التلاجة', 'اكتب جبت إيه وهي ترتّب نفسها'),
  'shopping': ('🛒 الطلبات', 'قايمة واحدة لكل البيت'),
  'meals': ('🍲 الأكل', 'هناكل إيه من اللي في التلاجة'),
  'lessons': ('📖 الحصص', 'طلاب ومواعيد واشتراكات'),
};

enum _Step { start, signup, invite, join, login, reset }

class WelcomePage extends StatefulWidget {
  const WelcomePage(this.s, {super.key});
  final Store s;
  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  final f = {for (final k in ['server', 'family', 'name', 'username', 'password', 'code', 'beta']) k: TextEditingController()};
  final chosen = {'money', 'fridge', 'shopping', 'meals'};
  _Step step = _Step.start;
  Json? invite;
  String? relation;
  bool beta = false, busy = false, hidden = true;
  String? error;

  bool get askServer => !kIsWeb && bakedServer.isEmpty;

  @override
  void initState() {
    super.initState();
    f['server']!.text = (widget.s.base ?? '').replaceFirst(RegExp(r'^https?://'), '');
  }

  @override
  void dispose() {
    for (final c in f.values) {
      c.dispose();
    }
    super.dispose();
  }

  String v(String k) => f[k]!.text.trim();

  Future<void> guard(Future<void> Function() job) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await job();
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'حصلت مشكلة. جرب تاني';
    }
    if (mounted) setState(() => busy = false);
  }

  void show(_Step to) => setState(() {
        step = to;
        error = null;
      });

  void go(_Step to) => guard(() async {
        if (to != _Step.start) beta = await widget.s.connect(v('server'));
        step = to;
      });

  Json get account => {'name': v('name'), 'username': v('username'), 'password': f['password']!.text};

  Future<void> submit() => guard(() async {
        switch (step) {
          case _Step.signup:
            if (relation == null) throw ApiException('اختار أنت مين في العيلة', 0);
            await widget.s.enter('signup', {...account, 'relation': relation, 'family': v('family'), 'beta': v('beta'), 'sections': chosen.toList()});
          case _Step.invite:
            invite = await apiCall(widget.s.base!, 'invite_info', body: {'code': v('code')});
            if (v('name').isEmpty) f['name']!.text = invite!['label'];
            step = _Step.join;
          case _Step.join:
            await widget.s.enter('join', {...account, 'code': v('code')});
          case _Step.login:
            await widget.s.enter('login', account);
          case _Step.reset:
            await widget.s.enter('reset', {...account, 'code': v('code')});
          case _Step.start:
        }
      });

  Widget field(String k, String label, {String? help, bool english = false, bool secret = false, bool last = false, bool capital = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: ValueKey(k),
          controller: f[k],
          obscureText: secret && hidden,
          autocorrect: !english && !secret,
          enableSuggestions: !english && !secret,
          textDirection: english || secret ? TextDirection.ltr : null,
          textCapitalization: capital ? TextCapitalization.characters : TextCapitalization.none,
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          autofillHints: switch (k) {
            'username' => const [AutofillHints.username],
            'password' => [step == _Step.login ? AutofillHints.password : AutofillHints.newPassword],
            _ => null,
          },
          onSubmitted: last ? (_) => busy ? null : submit() : null,
          decoration: InputDecoration(
              fillColor: Colors.white,
              labelText: label,
              helperText: help,
              helperMaxLines: 2,
              suffixIcon: secret
                  ? IconButton(
                      tooltip: hidden ? 'اظهر الباسورد' : 'اخفي الباسورد',
                      icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => hidden = !hidden))
                  : null),
        ),
      );

  List<Widget> get account_ => [
        field('username', 'اسم المستخدم', english: true, help: 'إنجليزي من غير مسافات، زي omar_ali'),
        field('password', 'الباسورد', secret: true, last: true, help: '8 حروف على الأقل'),
      ];

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: step == _Step.start,
        onPopInvokedWithResult: (done, _) {
          if (!done) show(_Step.start);
        },
        child: step == _Step.start ? _first(context) : Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: AutofillGroup(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      ...body(context),
                      _error(),
                      TextButton(onPressed: busy ? null : () => show(_Step.start), child: const Text('رجوع')),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _error() => error == null
      ? const SizedBox()
      : Padding(
          padding: const EdgeInsets.only(top: 12), child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: tomato, fontWeight: FontWeight.w700)));

  /// أول شاشة: البيت كله، والأبواب تحت الشبابيك
  Widget _first(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: skyAt(hourOf(DateTime.now())).dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: sand,
          body: SingleChildScrollView(
            child: Column(children: [
              const WelcomeFront(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 32),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (askServer) field('server', 'عنوان السيرفر', english: true, help: 'نسخة تجربة: زي 192.168.1.5 أو name.example.com'),
                    FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(64, 56)), onPressed: busy ? null : () => go(_Step.signup), child: const Text('اعمل عيلة جديدة')),
                    const SizedBox(height: 10),
                    OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(64, 56), side: BorderSide.none), onPressed: busy ? null : () => go(_Step.invite), child: const Text('معايا كود دعوة')),
                    const SizedBox(height: 4),
                    TextButton(style: TextButton.styleFrom(foregroundColor: const Color(0xFF4A2F12)), onPressed: busy ? null : () => go(_Step.login), child: const Text('عندي حساب')),
                    _error(),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      );

  Widget title(String t, [String? sub]) => Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t, style: sign.copyWith(fontSize: 34)),
          if (sub != null) Text(sub, style: faded.copyWith(height: 1.5)),
        ]),
      );

  Widget send(String label) => Padding(
      padding: const EdgeInsets.only(top: 4), child: FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'ثواني...' : label)));

  Widget privacy() => TextButton(onPressed: () => openPrivacy(context, widget.s), child: const Text('خصوصية بيانات العيلة'));

  List<Widget> body(BuildContext context) => switch (step) {
        _Step.start => const [],
        _Step.signup => [
            title('عيلة جديدة', 'أنت هتبقى صاحب العيلة، وبعدها تدعي الباقي بكود لكل واحد.'),
            if (beta) field('beta', 'كود التجربة', english: true, capital: true),
            field('family', 'اسم العيلة', help: 'مثلًا: بيت الحاج محمود'),
            field('name', 'اسمك', help: 'زي ما العيلة بتناديك'),
            const Text('أنت مين في العيلة؟', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Pick<String?>(relations, relation, (v) => setState(() => relation = v)),
            const SizedBox(height: 14),
            ...account_,
            const Section('محتاجين إيه في البيت؟'),
            const Text('تقدروا تغيّروا ده في أي وقت، وتعملوا أقسام بنفسكم.', style: faded),
            const SizedBox(height: 8),
            for (final x in starters.entries)
              CheckboxListTile(
                  value: chosen.contains(x.key),
                  contentPadding: EdgeInsets.zero,
                  title: Text(x.value.$1),
                  subtitle: Text(x.value.$2),
                  onChanged: (on) => setState(() => on! ? chosen.add(x.key) : chosen.remove(x.key))),
            const SizedBox(height: 12),
            send('اعمل العيلة'),
            privacy(),
          ],
        _Step.invite => [
            title('كود الدعوة', 'هتلاقيه في الرسالة اللي وصلتك من العيلة.\nشكله زي ABCD-EFGH-JKMN'),
            field('code', 'الكود', english: true, capital: true, last: true),
            send('كمّل'),
          ],
        _Step.join => [
            // شباكه منوّر في بيتهم من قبل ما يدخل
            Panel(color: sand, padding: const EdgeInsets.fromLTRB(8, 16, 8, 8), child: Center(child: WindowFor(invite?['relation'], size: const Size(132, 114)))),
            const SizedBox(height: 14),
            title('أهلًا بيك في ${invite?['family']}', '${invite?['relation'] == null ? '' : 'داخل بصفتك: ${relations[invite!['relation']]}. '}اختار اسم مستخدم وباسورد تدخل بيهم بعد كده.'),
            field('name', 'اسمك', help: 'زي ما العيلة بتناديك'),
            ...account_,
            send('ادخل العيلة'),
            privacy(),
          ],
        _Step.login => [
            title('أهلًا بيك تاني'),
            field('username', 'اسم المستخدم', english: true),
            field('password', 'الباسورد', secret: true, last: true),
            send('دخول'),
            TextButton(onPressed: () => show(_Step.reset), child: const Text('نسيت الباسورد')),
          ],
        _Step.reset => [
            title('باسورد جديد', 'اطلب من مسؤول العيلة يطلّعلك كود من صفحة العيلة. ولو أنت صاحب العيلة، استخدم كود الاسترجاع اللي حفظته.'),
            field('username', 'اسم المستخدم', english: true),
            field('code', 'الكود', english: true, capital: true),
            field('password', 'الباسورد الجديد', secret: true, last: true, help: '8 حروف على الأقل'),
            send('غيّره وادخل'),
          ],
      };
}

/// دخل خلاص، ولسه بيانات العيلة ماوصلتش
class LoadingPage extends StatelessWidget {
  const LoadingPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) => Scaffold(
      body: Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 20),
                Text(s.offline ? 'مش واصلين للسيرفر. هنفضل نحاول لحد ما النت يرجع' : 'بنجيب بيانات عيلتك...', textAlign: TextAlign.center),
                if (s.offline) TextButton(onPressed: s.logout, child: const Text('خروج')),
              ]))));
}

/// الكود الوحيد اللي بيرجّع حساب صاحب العيلة لو نسي الباسورد
class RecoveryPage extends StatelessWidget {
  const RecoveryPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('احفظ الكود ده', style: sign.copyWith(fontSize: 34)),
                  const SizedBox(height: 8),
                  const Text('لو نسيت الباسورد، ده الحاجة الوحيدة اللي بترجّعك لعيلتك. مش هيظهر تاني، فخده صورة أو اكتبه في ورقة.',
                      style: TextStyle(height: 1.6)),
                  const SizedBox(height: 20),
                  CodeBox(s.recovery!),
                  const SizedBox(height: 20),
                  FilledButton(onPressed: s.recoverySaved, child: const Text('حفظته')),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// كود كبير سهل القراية ومعاه نسخ
class CodeBox extends StatelessWidget {
  const CodeBox(this.code, {super.key});
  final String code;
  @override
  Widget build(BuildContext context) => Panel(
        color: cream,
        child: Column(children: [
          FittedBox(
              child: SelectableText(code,
                  textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
          TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (context.mounted) toast(context, 'اتنسخ');
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('انسخ')),
        ]),
      );
}
