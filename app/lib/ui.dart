import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'phones.dart';
import 'store.dart';

export 'phones.dart';

const teal = Color(0xFF17594A);
const yolk = Color(0xFFFFC145);
const tomato = Color(0xFFD1462F);
const mist = Color(0xFFF1F6F4);
const leaf = Color(0xFFE3F0EB);
const cream = Color(0xFFFFF1CF);
const blush = Color(0xFFFBE3DE);
const faded = TextStyle(color: Colors.black54);

const dayNames = ['', 'الاتنين', 'التلات', 'الأربع', 'الخميس', 'الجمعة', 'السبت', 'الحد'];

String num2(num n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
String money(num n) => '${num2(n)} ج';
DateTime at(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);
String clock(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'ص' : 'م'}';
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

String dateOnly(DateTime d) => '${d.day}/${d.month}/${d.year}';

/// أول جمعة بعد النهاردة
DateTime nextFriday(DateTime now) => DateTime(now.year, now.month, now.day + (DateTime.friday - now.weekday + 6) % 7 + 1);

String isoDay(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "بكرة"، "بعد 3 أيام"، "متأخر يومين"
String inDays(int n) => switch (n) {
      0 => 'النهاردة',
      1 => 'بكرة',
      > 0 => 'بعد ${dayCount(n)}',
      _ => 'متأخر ${dayCount(-n)}',
    };

/// "3 مرات"، "دقيقتين": العدد في العربي بيغيّر شكل الكلمة. single للواحد لما الكلمة لوحدها مش كفاية: "صنف واحد"
String count(int n, String one, String two, String few, [String? single]) =>
    switch (n) { 1 => single ?? one, 2 => two, >= 3 && <= 10 => '$n $few', _ => '$n $one' };
String times(int n) => count(n, 'مرة', 'مرتين', 'مرات');
String dayCount(int n) => count(n, 'يوم', 'يومين', 'أيام');
String pointCount(int n) => count(n, 'نقطة', 'نقطتين', 'نقط');
String itemCount(int n) => count(n, 'صنف', 'صنفين', 'أصناف', 'صنف واحد');

String howLong(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return count(m, 'دقيقة', 'دقيقتين', 'دقايق');
  final hours = count(h, 'ساعة', 'ساعتين', 'ساعات');
  return m == 0 ? hours : m == 30 ? '$hours ونص' : '$hours و${count(m, 'دقيقة', 'دقيقتين', 'دقايق')}';
}

String every(int days) => switch (days) {
      0 => 'مرة واحدة',
      1 => 'كل يوم',
      7 => 'كل أسبوع',
      14 => 'كل أسبوعين',
      28 => 'كل 4 أسابيع',
      30 => 'كل شهر',
      365 => 'كل سنة',
      _ => 'كل ${dayCount(days)}',
    };

String dayWord(DateTime d) {
  final n = daysBetween(d, DateTime.now());
  return n == 0 ? 'النهاردة' : n == 1 ? 'امبارح' : n == -1 ? 'بكرة' : '${dayNames[d.weekday]} ${d.day}/${d.month}';
}

String when(DateTime d) => '${dayWord(d)} ${clock(d)}';

void toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

/// ينفذ الطلب ويعرض الغلط لو حصل. بيرجع true لو نجح.
Future<bool> run(BuildContext c, Store s, String name, Json body, {String? ok}) async {
  try {
    await s.act(name, body);
    if (ok != null && c.mounted) toast(c, ok);
    return true;
  } on ApiException catch (e) {
    if (c.mounted) toast(c, e.message);
    return false;
  }
}

Future<bool> confirm(BuildContext c, String q, String yes) async =>
    await showDialog<bool>(
        context: c,
        builder: (c) => AlertDialog(content: Text(q), actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('رجوع')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
            ])) ??
    false;

Future<T?> sheet<T>(BuildContext c, String title, Widget Function(BuildContext) body) => showModalBottomSheet<T>(
    context: c,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (c) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(c).bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 16),
              body(c),
            ]),
          ),
        ));

/// ورقة فيها خانة واحدة، بترجع النص.
Future<String?> askText(BuildContext c, String title,
        {String label = '', String button = 'حفظ', bool number = false, bool secret = false, int lines = 1, String initial = ''}) =>
    sheet<String>(c, title, (c) => _Ask(label, button, number, secret, lines, initial));

class _Ask extends StatefulWidget {
  const _Ask(this.label, this.button, this.number, this.secret, this.lines, this.initial);
  final String label, button, initial;
  final bool number, secret;
  final int lines;
  @override
  State<_Ask> createState() => _AskState();
}

class _AskState extends State<_Ask> {
  late final t = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  void done() {
    if (widget.secret) return Navigator.pop(context, t.text); // المسافة جزء من الباسورد
    if (t.text.trim().isNotEmpty) Navigator.pop(context, latin(t.text.trim()));
  }

  String latin(String s) => widget.number ? toLatin(s) : s;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: t,
            autofocus: true,
            obscureText: widget.secret,
            textDirection: widget.secret ? TextDirection.ltr : null,
            minLines: widget.lines,
            maxLines: widget.lines == 1 ? 1 : 6,
            keyboardType: widget.number
                ? const TextInputType.numberWithOptions(decimal: true)
                : widget.lines > 1
                    ? TextInputType.multiline
                    : TextInputType.text,
            onSubmitted: widget.lines == 1 ? (_) => done() : null,
            decoration: InputDecoration(labelText: widget.label)),
        const SizedBox(height: 16),
        FilledButton(onPressed: done, child: Text(widget.button)),
      ]);
}

const _faces = [Color(0xFF17594A), Color(0xFFD1462F), Color(0xFF7B5EA7), Color(0xFF2F78B7), Color(0xFFB8577F), Color(0xFFB07A1E), Color(0xFF4F7F3A)];

/// دايرة بأول حرف من الاسم، ولون ثابت لكل واحد
class Face extends StatelessWidget {
  const Face(this.s, this.id, {super.key, this.size = 34, this.dim = false});
  final Store s;
  final int id;
  final double size;
  final bool dim;
  @override
  Widget build(BuildContext context) {
    final name = s.nameOf(id);
    return Tooltip(
      message: name,
      child: Opacity(
        opacity: dim ? .35 : 1,
        child: CircleAvatar(
            radius: size / 2,
            backgroundColor: _faces[id % _faces.length],
            child: Text(name.characters.first,
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * .44, height: 1.1))),
      ),
    );
  }
}

/// صفحة فرعية بتتحدّث لوحدها مع أي جديد
Future<void> open(BuildContext c, Store s, String title, Widget Function(BuildContext) body, {List<Widget> actions = const []}) =>
    Navigator.push(
        c,
        MaterialPageRoute(
            builder: (_) => ListenableBuilder(
                listenable: s,
                builder: (c, _) => Scaffold(
                    appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)), actions: actions),
                    body: s.state == null ? const SizedBox() : body(c)))));

/// اختيار واحد من كذا، بشكل زراير صغيرة
class Pick<T> extends StatelessWidget {
  const Pick(this.options, this.value, this.onPick, {super.key});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onPick;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: [
        for (final o in options.entries)
          ChoiceChip(label: Text(o.value), selected: o.key == value, onSelected: (_) => onPick(o.key)),
      ]);
}

Future<void> openPage(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) toast(context, 'الصفحة مافتحتش. جرب تاني');
}

/// الصفحة عند السيرفر، عشان تتعدل من غير تحديث التطبيق
Future<void> openPrivacy(BuildContext context, Store s) => openPage(context, '${s.base}/privacy');

Future<void> dial(BuildContext context, String number) async {
  final path = phoneOf(number) ?? toLatin(number).replaceAll(RegExp('[^0-9+*#]'), '');
  final ok = await launchUrl(Uri(scheme: 'tel', path: path)).catchError((_) => false);
  if (!ok && context.mounted) toast(context, 'الجهاز ده مابيتصلش');
}

/// لو الكلام فيه رقم تليفون، بيطلع تحته زرار يتصل بيه
class Calls extends StatelessWidget {
  const Calls(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final all = phonesIn(text);
    if (all.isEmpty) return const SizedBox();
    return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(spacing: 8, children: [
          for (final n in all)
            ActionChip(
                avatar: const Icon(Icons.call, size: 18, color: teal), label: Text(tidy(n)), tooltip: 'اتصل بالرقم', onPressed: () => dial(context, n)),
        ]));
  }
}

/// حتة من الشاشة بتعيد رسم نفسها مع الوقت، زي عداد الدقايق
class Ticking extends StatefulWidget {
  const Ticking(this.build, {super.key});
  final WidgetBuilder build;
  @override
  State<Ticking> createState() => _TickingState();
}

class _TickingState extends State<Ticking> {
  late final Timer timer = Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    timer;
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.build(context);
}

/// زرار المسح بيسأل الأول دايمًا
Future<bool> askAndRun(BuildContext c, Store s, String question, String yes, String action, Json body, {String? ok}) async =>
    await confirm(c, question, yes) && c.mounted && await run(c, s, action, body, ok: ok);

class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.action});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          ?action,
        ]),
      );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color = Colors.white, this.onTap});
  final Widget child;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.all(16), child: child)),
        ),
      );
}

class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, height: 1.5)));
}

/// قائمة صفحة موحدة: سحب للتحديث + مساحة تحت الزرار العايم
class PageList extends StatelessWidget {
  const PageList({super.key, required this.store, required this.children});
  final Store store;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
          children: children));
}

const _emoji = {
  'طماطم': '🍅', 'خيار': '🥒', 'بطاطس': '🥔', 'بصل': '🧅', 'توم': '🧄', 'ثوم': '🧄', 'جزر': '🥕', 'فلفل': '🌶️',
  'بتنجان': '🍆', 'باذنجان': '🍆', 'خس': '🥬', 'ليمون': '🍋', 'لبن': '🥛', 'زبادي': '🥣', 'جبن': '🧀', 'بيض': '🥚',
  'زبد': '🧈', 'عصير': '🧃', 'تفاح': '🍎', 'موز': '🍌', 'برتقال': '🍊', 'عنب': '🍇', 'فراول': '🍓', 'مانجو': '🥭',
  'بطيخ': '🍉', 'فراخ': '🍗', 'فرخ': '🍗', 'بانيه': '🍗', 'لحم': '🥩', 'مفروم': '🥩', 'سمك': '🐟', 'جمبري': '🍤',
  'برجر': '🍔', 'سجق': '🌭', 'بسل': '🌱', 'ملوخي': '🌿', 'ايس': '🍨', 'رز': '🍚', 'مكرون': '🍝', 'فول': '🥣',
  'عدس': '🥣', 'لوبيا': '🥣', 'فاصوليا': '🥣', 'دقيق': '🌾', 'سكر': '🍬', 'ملح': '🧂', 'شاي': '🍵', 'قهو': '☕',
  'زيت': '🍶', 'عسل': '🍯', 'مربى': '🍯', 'تون': '🥫', 'صلص': '🥫', 'عيش': '🍞', 'بسكويت': '🍪', 'نعناع': '🌿',
};

String emojiFor(String name) {
  final n = name.replaceAll(RegExp('[أإآ]'), 'ا');
  // أقرب كلمة لأول الاسم: "صلصة طماطم" صلصة مش طماطم
  var best = '📦', pos = 1 << 20;
  for (final e in _emoji.entries) {
    final i = n.indexOf(e.key);
    if (i >= 0 && i < pos) {
      best = e.value;
      pos = i;
    }
  }
  return best;
}
