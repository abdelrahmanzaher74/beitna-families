// واجهة البيت: كل واحد في العيلة ليه شباك. اللي في البيت شباكه منوّر، واللي برا شيشه مقفول.
import 'dart:math';

import 'package:flutter/material.dart';

import 'store.dart';
import 'tree.dart';
import 'ui.dart';

/// هو فين، بكلمة واحدة
String placeWord(Json? w) => switch (w?['kind']) {
      'home' => 'في البيت',
      'way' => 'في السكة',
      'out' => '${w!['label']}'.isEmpty ? 'برا' : w['label'],
      _ => '',
    };

/// «3 في البيت»، من غير ما نعدّ اللي ماقالش
String whoIsHome(Store s) {
  final home = [for (final p in s.people) if (s.where(p['id'])?['kind'] == 'home') p['name']];
  if (s.people.length == 1) return 'ادعي العيلة، وكل واحد هيبقى ليه شباك';
  if (home.length == s.people.length) return 'كلكم في البيت';
  if (home.isEmpty) return s.people.any((p) => s.where(p['id']) != null) ? 'محدش في البيت دلوقتي' : 'دوس على شباكك وقول أنت فين';
  return home.length > 2 ? '${home.length} في البيت' : '${home.join(' و')} في البيت';
}

String greeting(Store s, DateTime now) {
  final name = s.me['name'];
  if (s.state!['ramadan'] > 0) return 'رمضان كريم يا $name';
  return now.hour >= 4 && now.hour < 12 ? 'صباح الخير يا $name' : 'مساء الخير يا $name';
}

// ---------------------------------------------------------------- السما
const _hours = <(double, Color, Color)>[
  (0, Color(0xFF16213D), Color(0xFF2B3C66)),
  (4.6, Color(0xFF1B2747), Color(0xFF3A4675)),
  (5.8, Color(0xFF4A5488), Color(0xFFE8A07C)),
  (7, Color(0xFF7DB2DB), Color(0xFFF3DDBE)),
  (10, Color(0xFF7FBCE3), Color(0xFFCFE7F2)),
  (15.5, Color(0xFF7DB8E0), Color(0xFFD8EAF0)),
  (16.8, Color(0xFF6A8FC2), Color(0xFFF2B580)),
  (17.8, Color(0xFF3E4379), Color(0xFFD97B5E)),
  (19, Color(0xFF1E2B4A), Color(0xFF3A4A78)),
  (24, Color(0xFF16213D), Color(0xFF2B3C66)),
];

/// لون السما في الساعة دي، والكلام اللي فوقها أبيض ولا كحلي
({Color top, Color low, bool dark}) skyAt(double hour) {
  final i = _hours.lastIndexWhere((x) => x.$1 <= hour).clamp(0, _hours.length - 2);
  final (a, b) = (_hours[i], _hours[i + 1]);
  final t = (hour - a.$1) / (b.$1 - a.$1);
  final top = Color.lerp(a.$2, b.$2, t)!;
  return (top: top, low: Color.lerp(a.$3, b.$3, t)!, dark: top.computeLuminance() < .2);
}

double hourOf(DateTime d) => d.hour + d.minute / 60;

class _Sky extends CustomPainter {
  _Sky(this.hour, this.feast);
  final double hour;
  final bool feast;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, p = Paint()..isAntiAlias = true, sky = skyAt(hour);
    final all = Offset.zero & size;
    canvas.drawRect(all, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [sky.top, sky.low]).createShader(all));

    final night = hour < 5.6 || hour > 18.4;
    if (night) {
      p.color = const Color(0xCCFFFFFF);
      for (var i = 0; i < 26; i++) {
        final x = (i * 61.8034) % 100 / 100 * w, y = (i * 37.7 + 11) % 100 / 100 * h * .72;
        canvas.drawCircle(Offset(x, y), i % 5 == 0 ? 1.5 : .9, p);
      }
    }
    // الشمس بتعدّي من ورا الشجرة، والقمر بعدها. الاتنين بعيد عن اسم العيلة
    final t = night ? ((hour + 5.6) % 24) / 11.2 : (hour - 5.6) / 12.8;
    final disc = Offset(w * (.44 - .36 * t), h * (.5 - .27 * sin(pi * t.clamp(0, 1))));
    if (night) {
      final full = Path()..addOval(Rect.fromCircle(center: disc, radius: 12));
      final bite = Path()..addOval(Rect.fromCircle(center: disc + const Offset(6, -4), radius: 11));
      canvas.drawPath(Path.combine(PathOperation.difference, full, bite), p..color = const Color(0xFFF8E7B8));
    } else {
      canvas.drawCircle(disc, 25, p..color = const Color(0x33FFE9A8));
      canvas.drawCircle(disc, 15, p..color = const Color(0xFFFFE08A));
      void cloud(double x, double y, double k) {
        p.color = const Color(0xB3FFFFFF);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, 46 * k, 11 * k), Radius.circular(6 * k)), p);
        canvas.drawCircle(Offset(x + 17 * k, y + 1 * k), 9 * k, p);
        canvas.drawCircle(Offset(x + 29 * k, y + 3 * k), 7 * k, p);
      }

      if (hour > 7 && hour < 17.2) {
        cloud(w * .03, h * .2, .9);
        cloud(w * .3, h * .36, .7);
      }
    }
    _roof(canvas, size, p);
  }

  /// حبل الغسيل على السطح، وفي رمضان مكانه فانوس
  void _roof(Canvas canvas, Size size, Paint p) {
    final w = size.width, h = size.height;
    // طبق الدش
    final dish = Offset(w - 30, h - 13);
    canvas.drawLine(dish, Offset(dish.dx + 3, h), p..color = const Color(0xFF8D97A8)..strokeWidth = 2);
    canvas.drawArc(Rect.fromCircle(center: dish, radius: 10), .5, pi, true, p..color = const Color(0xFFDDE3EB));
    canvas.drawLine(dish, dish + const Offset(8, -7), p..color = const Color(0xFF8D97A8)..strokeWidth = 1.4);

    final a = Offset(w * .4, h - 32), b = Offset(w * .8, h - 32);
    final rope = Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo((a.dx + b.dx) / 2, a.dy + 10, b.dx, b.dy);
    p
      ..color = stone
      ..strokeWidth = 2.4;
    canvas.drawLine(Offset(a.dx, h), a - const Offset(0, 3), p);
    canvas.drawLine(Offset(b.dx, h), b - const Offset(0, 3), p);
    canvas.drawPath(rope, Paint()..color = const Color(0xE6FFFFFF)..strokeWidth = 1.1..style = PaintingStyle.stroke);
    double sag(double x) => a.dy + 20 * ((x - a.dx) / (b.dx - a.dx)) * (1 - (x - a.dx) / (b.dx - a.dx));
    const bright = [Color(0xFFD9523B), Color(0xFFFFFFFF), Color(0xFF5E9BD1), Color(0xFFFFD667), Color(0xFF7B5EA7), Color(0xFF45976A)];
    if (feast) {
      // زينة رمضان
      const n = 9;
      for (var i = 0; i < n; i++) {
        final x = a.dx + (b.dx - a.dx) * (i + .5) / n, y = sag(x);
        canvas.drawPath(Path()..addPolygon([Offset(x - 6, y), Offset(x + 6, y), Offset(x, y + 13)], true), p..color = bright[i % bright.length]);
      }
      return;
    }
    // تيشيرت، فوطة، شراب، وبنطلون
    final step = (b.dx - a.dx) / 5;
    for (var i = 0; i < 4; i++) {
      final x = a.dx + step * (i + .55), y = sag(x + 7);
      p.color = bright[i];
      canvas.drawPath(
          switch (i) {
            0 => Path()..addPolygon([Offset(x - 4, y + 1), Offset(x + 18, y + 1), Offset(x + 18, y + 7), Offset(x + 14, y + 7), Offset(x + 14, y + 17), Offset(x, y + 17), Offset(x, y + 7), Offset(x - 4, y + 7)], true),
            1 => Path()..addRect(Rect.fromLTWH(x, y + 1, 14, 15)),
            2 => Path()..addPolygon([Offset(x, y + 1), Offset(x + 15, y + 1), Offset(x + 15, y + 19), Offset(x + 9, y + 19), Offset(x + 7.5, y + 8), Offset(x + 6, y + 19), Offset(x, y + 19)], true),
            _ => Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x + 1, y + 1, 11, 11), const Radius.circular(2))),
          },
          p);
    }
  }

  @override
  bool shouldRepaint(_Sky old) => old.hour != hour || old.feast != feast;
}

/// أصيص الشجرة
class _Pot extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2, h = size.height, p = Paint()..isAntiAlias = true;
    canvas.drawPath(Path()..addPolygon([Offset(x - h * .15, h * .85), Offset(x + h * .15, h * .85), Offset(x + h * .11, h), Offset(x - h * .11, h)], true), p..color = const Color(0xFFB8583C));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x - h * .17, h * .82, x + h * .17, h * .88), const Radius.circular(2)), p..color = const Color(0xFFCB6A4B));
  }

  @override
  bool shouldRepaint(_Pot old) => false;
}

// ---------------------------------------------------------------- الشباك
enum _Who { nobody, big, small, old }

class _WindowPainter extends CustomPainter {
  _WindowPainter({required this.open, required this.lit, required this.who, required this.color, required this.mine, this.long = false, this.waiting = false, this.empty = false});

  /// 0 الشيش مقفول، 1 مفتوح على الحيطة
  final double open, lit;
  final _Who who;
  final Color color;

  /// شباكي أنا: عليه زرع
  final bool mine;

  /// شعر طويل
  final bool long;

  /// في السكة: لمبة منوّرة مستنياه
  final bool waiting;

  /// شباك مستني حد جديد
  final bool empty;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = true;
    final oh = size.height - 14, ow = min(size.width * .44, oh * .74), half = ow / 2;
    final o = Rect.fromLTWH((size.width - ow) / 2, 4, ow, oh);
    RRect arch(Rect r) => RRect.fromRectAndCorners(r, topLeft: Radius.circular(r.width / 2), topRight: Radius.circular(r.width / 2));

    canvas.drawRRect(arch(o.inflate(3)), p..color = const Color(0xFFF9EBD3));
    canvas.save();
    canvas.clipRRect(arch(o));
    canvas.drawRect(o, p..color = empty ? const Color(0xFFF3DFC0) : Color.lerp(const Color(0xFF63768F), yolk, lit)!);
    if (lit > 0) {
      // النور أقوى في النص
      canvas.drawCircle(o.center - Offset(0, oh * .12), ow * .5, p..color = Color.fromRGBO(255, 246, 214, .55 * lit));
    }
    if (waiting) {
      final bulb = Offset(o.center.dx, o.top + oh * .42);
      canvas.drawLine(Offset(o.center.dx, o.top), bulb, p..color = const Color(0xFF5A4630)..strokeWidth = 1.4);
      canvas.drawPath(Path()..addPolygon([bulb + const Offset(-3, 0), bulb + const Offset(3, 0), bulb + const Offset(8, 8), bulb + const Offset(-8, 8)], true), p..color = tomato);
      canvas.drawCircle(bulb + const Offset(0, 10), 3.4, p..color = const Color(0xFFFFF6D6));
    }
    if (who != _Who.nobody && lit > 0) _person(canvas, o, p);
    if (lit == 0 && open > .5 && !empty) {
      // إزاز مطفي: محدش قال هو فين
      p
        ..color = const Color(0xFFF9EBD3)
        ..strokeWidth = 2;
      canvas.drawLine(o.topCenter, o.bottomCenter, p);
      canvas.drawLine(Offset(o.left, o.top + oh * .45), Offset(o.right, o.top + oh * .45), p);
    }
    canvas.restore();

    if (empty) {
      p
        ..color = teal
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(o.center - const Offset(8, 0), o.center + const Offset(8, 0), p);
      canvas.drawLine(o.center - const Offset(0, 8), o.center + const Offset(0, 8), p);
    } else {
      // الشيش بيلف على المفصلة: عرضه بيقل لحد ما يبقى على الحرف، وبعدها يفرد برا
      final turn = cos(pi * open), wide = half * turn;
      if (wide.abs() > .5) {
        for (final side in const [1, -1]) {
          final hinge = side == 1 ? o.left : o.right, free = hinge + side * wide;
          final shape = Path()
            ..moveTo(hinge, o.bottom)
            ..lineTo(free, o.bottom)
            ..lineTo(free, o.top)
            ..arcToPoint(Offset(hinge, o.top + half), radius: Radius.elliptical(wide.abs(), half), clockwise: (side * turn) < 0)
            ..close();
          canvas.drawPath(shape, p..color = turn > 0 ? teal : const Color(0xFF37907A));
          canvas.save();
          canvas.clipPath(shape);
          p
            ..color = pine
            ..strokeWidth = 1.3;
          final l = min(hinge, free) + 3, r = max(hinge, free) - 3;
          if (r > l) {
            for (var y = o.top + 6; y < o.bottom - 3; y += 5) {
              canvas.drawLine(Offset(l, y), Offset(r, y), p);
            }
          }
          canvas.restore();
        }
      }
    }
    final ledge = Rect.fromLTRB(o.left - half - 4, o.bottom + 2, o.right + half + 4, o.bottom + 7);
    canvas.drawRRect(RRect.fromRectAndRadius(ledge, const Radius.circular(1.5)), p..color = stone);
    if (mine) _plant(canvas, Offset(ledge.right - 11, ledge.top), p);
  }

  void _person(Canvas canvas, Rect o, Paint p) {
    final small = who == _Who.small, r = o.width * (small ? .17 : .2);
    final head = Offset(o.center.dx, o.top + o.height * (small ? .55 : .45));
    final fade = lit.clamp(0.0, 1.0);
    Color shade(Color c) => c.withValues(alpha: fade);
    final hair = shade(who == _Who.old ? const Color(0xFFF2EFEA) : const Color(0xFF3B2519));
    if (long) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(head.dx - r * 1.22, head.dy - r * .7, head.dx + r * 1.22, head.dy + r * 1.75), Radius.circular(r * .8)), p..color = hair);
    final skin = shade(const Color(0xFFB97B55));
    if (long) canvas.drawRect(Rect.fromLTRB(head.dx - r * .62, head.dy, head.dx + r * .62, o.bottom), p..color = skin); // الرقبة، عشان الشعر يبقى على الجنبين بس
    canvas.drawOval(Rect.fromCenter(center: Offset(o.center.dx, o.bottom + r * .5), width: r * 5, height: (o.bottom - head.dy) * 1.55), p..color = shade(color));
    canvas.drawCircle(head, r, p..color = skin);
    // الشعر، وأبيض لجدو وتيتة
    canvas.drawArc(Rect.fromCircle(center: head - Offset(0, r * .12), radius: r * (long ? 1.22 : 1.1)), pi * .98, pi * 1.04, true, p..color = hair);
  }

  void _plant(Canvas canvas, Offset at, Paint p) {
    canvas.drawRect(Rect.fromLTWH(at.dx - 5, at.dy - 7, 10, 7), p..color = tomato);
    for (final d in const [Offset(-4, -9), Offset(0, -12), Offset(4, -9)]) {
      canvas.drawCircle(at + d, 3.6, p..color = const Color(0xFF45976A));
    }
    for (final d in const [Offset(-3, -11), Offset(3, -12)]) {
      canvas.drawCircle(at + d, 1.7, p..color = const Color(0xFFF08FB0));
    }
  }

  @override
  bool shouldRepaint(_WindowPainter o) => o.open != open || o.lit != lit || o.who != who || o.color != color || o.mine != mine || o.long != long || o.waiting != waiting || o.empty != empty;
}

/// شباك واحد لوحده، من غير كلام: للحيطة، ولصفحة الشخص، وللخريطة
class WindowOf extends StatelessWidget {
  const WindowOf(this.s, this.id, {super.key, this.size = const Size(88, 76), this.delay = 0, this.mark = true});
  final Store s;
  final int id;
  final Size size;
  final int delay;

  /// زرع على شباكي
  final bool mark;

  @override
  Widget build(BuildContext context) =>
      WindowFor(s.person(id)?['relation'], kind: s.where(id)?['kind'], color: colorOf(id), size: size, delay: delay, mine: mark && id == s.myId);
}

/// شباك بصفة صاحبه، حتى لو لسه مادخلش العيلة
class WindowFor extends StatelessWidget {
  const WindowFor(this.relation, {super.key, this.kind = 'home', this.color = teal, this.size = const Size(88, 76), this.delay = 0, this.mine = true});
  final String? relation, kind;
  final Color color;
  final Size size;
  final int delay;
  final bool mine;

  @override
  Widget build(BuildContext context) => _Window(
      kind: kind,
      who: kids.contains(relation)
          ? _Who.small
          : relation == 'grandpa' || relation == 'grandma'
              ? _Who.old
              : _Who.big,
      long: const {'mom', 'daughter', 'grandma', 'woman'}.contains(relation),
      color: color,
      size: size,
      delay: delay,
      mine: mine);
}

/// الشباك بحركته: بيفتح وينوّر، أو شيشه بيتقفل
class _Window extends StatelessWidget {
  const _Window({required this.kind, required this.who, required this.color, required this.size, this.long = false, this.delay = 0, this.mine = false});
  final String? kind;
  final _Who who;
  final Color color;
  final Size size;
  final int delay;
  final bool long, mine;

  @override
  Widget build(BuildContext context) {
    final end = switch (kind) { 'home' => const Offset(1, 1), 'way' => const Offset(1, .55), 'out' => Offset.zero, _ => const Offset(1, 0) };
    return TweenAnimationBuilder<Offset>(
        tween: Tween(begin: Offset.zero, end: end),
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: 650 + delay),
        curve: Interval(delay / (650 + delay), 1, curve: Curves.easeInOutCubic),
        builder: (_, v, _) => CustomPaint(
            size: size,
            painter: _WindowPainter(open: v.dx, lit: v.dy, who: kind == 'home' ? who : _Who.nobody, long: long, color: color, mine: mine, waiting: kind == 'way')));
  }
}

class HouseFront extends StatelessWidget {
  const HouseFront(this.s, {super.key, required this.onPerson, required this.onTree, required this.onInvite, this.now});
  final Store s;
  final ValueChanged<int> onPerson;
  final VoidCallback onTree, onInvite;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final t = now ?? DateTime.now(), sky = skyAt(hourOf(t)), on = sky.dark ? Colors.white : ink;
    final people = s.people, invite = s.isManager && people.length < 4;
    final n = people.length + (invite ? 1 : 0);
    final row = n <= 4 ? n : n <= 6 ? 3 : n <= 8 ? 4 : 5;
    final cells = [
      for (final (i, p) in people.indexed) _cell(context, p, i),
      if (invite)
        _Label(
            onTap: onInvite,
            art: CustomPaint(size: const Size(88, 76), painter: _WindowPainter(open: 1, lit: 0, who: _Who.nobody, color: teal, mine: false, empty: true)),
            name: 'ادعي حد',
            place: 'شباك جديد'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _Sky(hourOf(t), s.state!['ramadan'] > 0))),
        Positioned(
            left: 2,
            bottom: 0,
            child: Semantics(
                button: true,
                label: 'شجرة الأسبوع: ${stageNames[s.list('weeks').first['stage']]}. افتح الجنينة',
                child: InkResponse(
                    onTap: onTree,
                    radius: 60,
                    child: CustomPaint(
                        painter: _Pot(), child: SizedBox(width: 122, height: 126, child: ExcludeSemantics(child: GrowingTree(s.list('weeks').first, height: 126, hill: false))))))),
        ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 158),
            child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(18, MediaQuery.paddingOf(context).top + 14, 130, 46),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(greeting(s, t), style: TextStyle(color: on, fontSize: 14.5, height: 1.3)),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(s.map('family')['name'] ?? '', style: sign.copyWith(color: on, fontSize: 34))),
                  Text(whoIsHome(s), style: TextStyle(color: on, fontSize: 14.5, height: 1.4, fontWeight: FontWeight.w700)),
                ]))),
      ]),
      const _Eaves(),
      Container(
          color: sand,
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 12),
          child: Column(children: [
            for (var i = 0; i < cells.length; i += row)
              Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var j = i; j < min(i + row, cells.length); j++) Flexible(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 124), child: cells[j])),
              ]),
          ])),
      Container(height: 5, color: const Color(0xFFD9B788)),
    ]);
  }

  Widget _cell(BuildContext context, Json p, int i) {
    final w = s.where(p['id']), mine = p['id'] == s.myId;
    return _Label(
        onTap: () => onPerson(p['id']),
        art: WindowOf(s, p['id'], delay: min(i, 7) * 130),
        name: p['name'],
        place: w == null ? (mine ? 'أنت فين؟' : '') : placeWord(w));
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.art, required this.name, required this.place, required this.onTap});
  final Widget art;
  final String name, place;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            FittedBox(fit: BoxFit.scaleDown, child: art),
            const SizedBox(height: 3),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF3F2712), fontSize: 14, fontWeight: FontWeight.w800, height: 1.25)),
            Text(place, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF68431F), fontSize: 13, height: 1.3)),
          ])));
}

/// أول شاشة في التطبيق: بيت شبابيكه بتنوّر واحد ورا التاني
class WelcomeFront extends StatelessWidget {
  const WelcomeFront({super.key, this.now});
  final DateTime? now;

  static const _demo = <(String, _Who, bool, int)>[
    ('home', _Who.old, true, 5), ('out', _Who.big, false, 0), ('home', _Who.big, false, 1), //
    ('home', _Who.small, false, 3), ('way', _Who.big, false, 0), ('home', _Who.small, true, 4),
  ];

  @override
  Widget build(BuildContext context) {
    final hour = hourOf(now ?? DateTime.now()), on = skyAt(hour).dark ? Colors.white : ink;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _Sky(hour, false))),
        Positioned(
            left: 4,
            bottom: 0,
            child: ExcludeSemantics(
                child: CustomPaint(
                    painter: _Pot(),
                    child: CustomPaint(size: const Size(146, 150), painter: TreePainter(5, [for (var i = 0; i < 3; i++) for (final d in deeds.values) d.$2], hill: false))))),
        Padding(
            padding: EdgeInsetsDirectional.fromSTEB(24, MediaQuery.paddingOf(context).top + 30, 140, 50),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text('بيتنا', style: sign.copyWith(color: on, fontSize: 68, height: 1.15))),
              Text('عشان العيلة ترجع تتجمع', style: TextStyle(color: on, fontSize: 17, fontWeight: FontWeight.w700, height: 1.45)),
            ])),
      ]),
      const _Eaves(),
      ExcludeSemantics(
          child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
              child: Column(children: [
                for (var r = 0; r < 2; r++)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                        for (final (i, (kind, who, long, color)) in _demo.skip(r * 3).take(3).indexed)
                          _Window(kind: kind, who: who, long: long, color: colorOf(color), size: const Size(96, 82), delay: 250 + (r * 3 + i) * 260),
                      ])),
              ]))),
    ]);
  }
}

/// حرف السطح
class _Eaves extends StatelessWidget {
  const _Eaves();
  @override
  Widget build(BuildContext context) =>
      Column(children: [Container(height: 7, color: stone), Container(height: 4, color: const Color(0xFFD9B788))]);
}
