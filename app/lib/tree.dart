import 'dart:math';

import 'package:flutter/material.dart';

import 'paper.dart';
import 'store.dart';
import 'ui.dart';

/// كل حاجة العيلة بتعملها سوا ليها لون ثمرة. الترتيب ده هو ترتيب الشرح.
const deeds = <String, (String, Color, String)>{
  'meals': ('أكلنا سوا', Color(0xFFD1462F), 'لما نص العيلة على الأقل يقولوا جايين على الأكل'),
  'answers': ('جاوبنا سؤال اليوم', Color(0xFFFFC145), 'اتنين أو أكتر جاوبوا'),
  'plans': ('لمّة أو خروجة', Color(0xFF7B5EA7), 'لمّة ميعادها عدى واتنين أو أكتر كانوا جايين'),
  'calls': ('كلمنا قريب', Color(0xFF2F78B7), 'مكالمة لحد من القرايب'),
  'memories': ('ضفنا ذكرى', Color(0xFFE07FA6), 'صورة أو كلمة'),
  'thanks': ('شكرنا بعض', Color(0xFFFFF6E0), 'كلمة شكر لحد من العيلة'),
  'challenge': ('عملنا تحدي الأسبوع', Color(0xFFF08A24), 'اتنين أو أكتر عملوه'),
  'dayoff': ('قسمنا شغل يوم أجازة', Color(0xFF9BC53D), 'يوم أجازة لماما أو بابا، والعيلة خدت الشغل كله'),
  'quiet': ('قعدنا من غير موبايلات', Color(0xFF63B7CE), 'اتنين أو أكتر كملوا القعدة للآخر'),
};

const stageNames = ['لسه بذرة', 'نبتة صغيرة', 'شجيرة', 'شجرة', 'شجرة كبيرة', 'شجرة مزهرة'];

/// ثمرة لكل حاجة حصلت، وبحد أقصى عشان الشجرة ماتتزحمش
List<Color> fruitsOf(Json did) => [
      for (final d in deeds.entries)
        for (var i = 0; i < min(did[d.key] ?? 0, 7); i++) d.value.$2
    ];

class TreePainter extends CustomPainter {
  TreePainter(this.grow, this.fruits, {this.hill = true});

  /// من 0 (بذرة) لـ5 (شجرة مزهرة)، والكسور للحركة بينهم
  final double grow;
  final List<Color> fruits;
  final bool hill;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, p = Paint()..isAntiAlias = true;
    if (hill) {
      canvas.drawPath(
          Path()
            ..moveTo(0, h)
            ..lineTo(0, h * .9)
            ..quadraticBezierTo(w * .5, h * .74, w, h * .9)
            ..lineTo(w, h)
            ..close(),
          p..color = const Color(0xFF9CCBA8));
    }
    final x = w / 2, ground = h * .83;
    canvas.drawOval(Rect.fromCenter(center: Offset(x, ground), width: h * .22, height: h * .05), p..color = const Color(0xFF6E5138));
    const trunk = Color(0xFF7A5638), dark = Color(0xFF2E7D57), mid = Color(0xFF45976A), light = Color(0xFF6DB882);

    if (grow < 1) {
      // بذرة طالع منها طرف أخضر
      canvas.drawOval(Rect.fromCenter(center: Offset(x, ground - h * .012), width: h * .06, height: h * .04), p..color = trunk);
      _leaf(canvas, Offset(x, ground - h * .03), h * (.05 + .06 * grow), -pi / 2 + .35, light);
      return;
    }
    if (grow < 2) {
      final tall = h * (.14 + .1 * (grow - 1));
      canvas.drawLine(Offset(x, ground), Offset(x, ground - tall), p..color = dark..strokeWidth = h * .018..strokeCap = StrokeCap.round);
      _leaf(canvas, Offset(x, ground - tall * .55), h * .1, -pi / 2 - 1.0, mid);
      _leaf(canvas, Offset(x, ground - tall * .72), h * .1, -pi / 2 + 1.0, light);
      _leaf(canvas, Offset(x, ground - tall), h * .1, -pi / 2, light);
      return;
    }

    final k = (grow - 2) / 3; // 0..1
    final r = h * (.13 + .11 * k), tall = h * (.2 + .12 * k), wide = h * (.03 + .03 * k);
    final top = ground - tall;
    canvas.drawPath(
        Path()
          ..moveTo(x - wide, ground)
          ..quadraticBezierTo(x - wide * .35, ground - tall * .4, x - wide * .45, top)
          ..lineTo(x + wide * .45, top)
          ..quadraticBezierTo(x + wide * .35, ground - tall * .4, x + wide, ground)
          ..close(),
        p..color = trunk);
    final c = Offset(x, top - r * .45);
    void blob(double dx, double dy, double s, Color color) => canvas.drawCircle(c + Offset(dx * r, dy * r), s * r, p..color = color);
    blob(-.78, .22, .62, dark);
    blob(.78, .22, .62, dark);
    blob(0, .3, .72, dark);
    blob(-.5, -.18, .7, mid);
    blob(.5, -.18, .7, mid);
    blob(0, -.5, .74, mid);
    blob(-.25, -.42, .46, light);
    blob(.42, -.3, .3, light);

    // الثمار متوزعة بزاوية ذهبية: شكل طبيعي وثابت، والجديدة مابتحركش القديمة
    final n = max(fruits.length, 12);
    for (var i = 0; i < fruits.length; i++) {
      final a = i * 2.399963, d = sqrt((i + .6) / n) * .98;
      final at = c + Offset(cos(a) * d * r * 1.12, sin(a) * d * r * .84 - r * .06);
      final f = (h * .021).clamp(2.2, 5.5);
      canvas.drawCircle(at, f + 1, p..color = const Color(0x33000000));
      canvas.drawCircle(at, f, p..color = fruits[i]);
      canvas.drawCircle(at + Offset(-f * .3, -f * .35), f * .28, p..color = const Color(0x99FFFFFF));
    }
    if (grow > 4.5) {
      for (var i = 0; i < 10; i++) {
        final a = i * 2.399963 + 1.1, d = .72 + .3 * ((i * 37 % 10) / 10);
        _flower(canvas, c + Offset(cos(a) * d * r * 1.15, sin(a) * d * r * .85), h * .013);
      }
    }
  }

  void _leaf(Canvas canvas, Offset from, double long, double angle, Color color) {
    canvas.save();
    canvas.translate(from.dx, from.dy);
    canvas.rotate(angle);
    canvas.drawPath(
        Path()
          ..quadraticBezierTo(long * .5, -long * .34, long, 0)
          ..quadraticBezierTo(long * .5, long * .34, 0, 0),
        Paint()
          ..isAntiAlias = true
          ..color = color);
    canvas.restore();
  }

  void _flower(Canvas canvas, Offset at, double r) {
    final p = Paint()..isAntiAlias = true;
    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(at + Offset(cos(i * 1.2566), sin(i * 1.2566)) * r, r * .72, p..color = const Color(0xFFFFE3EC));
    }
    canvas.drawCircle(at, r * .5, p..color = yolk);
  }

  @override
  bool shouldRepaint(TreePainter o) => o.grow != grow || o.fruits.length != fruits.length || o.hill != hill;
}

/// شجرة بتكبر بحركة هادية لما مرحلتها تتغير. اللي قافل الحركة في موبايله مابيشوفهاش.
class GrowingTree extends StatelessWidget {
  const GrowingTree(this.week, {super.key, this.height = 190, this.hill = true});
  final Json week;
  final double height;
  final bool hill;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'شجرة الأسبوع: ${stageNames[week['stage']]}',
        child: TweenAnimationBuilder<double>(
            tween: Tween(end: (week['stage'] as int).toDouble()),
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (_, g, _) =>
                CustomPaint(size: Size(double.infinity, height), painter: TreePainter(g, fruitsOf(week['did']), hill: hill))),
      );
}

String weekRange(Json w) {
  final a = DateTime.parse(w['start']), b = DateTime(a.year, a.month, a.day + 6);
  return 'من ${a.day}/${a.month} لـ ${b.day}/${b.month}';
}

/// جنينة العيلة: شجرة الأسبوع ده، والأشجار اللي فاتت، وبتكبر إزاي
class GardenPage extends StatelessWidget {
  const GardenPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final weeks = s.list('weeks'), now = weeks.first;
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Container(color: dew, child: GrowingTree(now, height: 230))),
      const SizedBox(height: 12),
      Text(stageNames[now['stage']],
          textAlign: TextAlign.center, style: sign.copyWith(fontSize: 28)),
      const Text('شجرة واحدة للعيلة كلها، وكل سبت بتبدأوا واحدة جديدة', textAlign: TextAlign.center, style: faded),
      if (paperWeek(s) != null)
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton.icon(onPressed: () => openPaper(context, s), icon: const Icon(Icons.newspaper), label: const Text('جريدة الأسبوع اللي فات'))),
      const Section('كل ثمرة حاجة عملتوها سوا'),
      Panel(
          child: Column(children: [
        for (final d in deeds.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                  margin: const EdgeInsets.only(top: 4),
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(color: d.value.$2, shape: BoxShape.circle, border: Border.all(color: line))),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.value.$1, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(d.value.$3, style: faded.copyWith(fontSize: 13)),
              ])),
              Text('${now['did'][d.key]}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: teal)),
            ]),
          ),
      ])),
      if (weeks.length > 1) const Section('الأسابيع اللي فاتت'),
      GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.05,
          children: [
            for (final w in weeks.skip(1))
              Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    Expanded(child: Container(color: dew, child: GrowingTree(w))),
                    Padding(padding: const EdgeInsets.all(8), child: Text(weekRange(w), style: faded.copyWith(fontSize: 13))),
                  ])),
          ]),
    ]);
  }
}
