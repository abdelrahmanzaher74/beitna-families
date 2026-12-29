// بيرسم أيقونة التطبيق من شجرة التطبيق نفسها، بكل المقاسات. من فولدر app:
//   flutter test tool/make_icons.dart
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:beitna/tree.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const back = Color(0xFFFFE3A3), hill = Color(0xFFF7C95C);
const fruits = [Color(0xFFD1462F), Color(0xFFFFC145), Color(0xFFFFF6E0), Color(0xFFE07FA6), Color(0xFFF08A24)];

/// الشجرة في نص مربع ضلعه 1، وطولها [tall] منه. الثمار كبيرة عشان تبان في مقاس الموبايل.
void tree(Canvas canvas, double tall, {bool flat = false}) {
  canvas.save();
  // حدود الشجرة جوه الرسمة الأصلية: من .166 لـ .855 من طولها
  final h = tall / .69 * 100;
  canvas.translate(.5, .5);
  canvas.scale(1 / 100);
  canvas.translate(-h / 2, -h * .51);
  final layer = Paint();
  if (flat) layer.colorFilter = const ColorFilter.mode(Colors.white, BlendMode.srcIn);
  canvas.saveLayer(null, layer);
  TreePainter(4.4, const [], hill: false).paint(canvas, Size(h, h));
  final r = h * .218, c = Offset(h / 2, h * .436);
  for (var i = 0; i < fruits.length; i++) {
    final a = -pi / 2 + i * 2 * pi / fruits.length, d = r * .78;
    final at = c + Offset(cos(a) * d, sin(a) * d * .82 - r * .12);
    final p = Paint()..isAntiAlias = true;
    if (flat) {
      canvas.drawCircle(at, r * .2, p..blendMode = BlendMode.clear);
    } else {
      canvas.drawCircle(at, r * .2, p..color = fruits[i]);
    }
  }
  canvas.restore();
  canvas.restore();
}

void ground(Canvas canvas) {
  canvas.drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..color = back);
  canvas.drawPath(
      Path()
        ..moveTo(0, 1)
        ..lineTo(0, .8)
        ..quadraticBezierTo(.5, .7, 1, .8)
        ..lineTo(1, 1)
        ..close(),
      Paint()
        ..isAntiAlias = true
        ..color = hill);
}

Future<void> save(String path, int size, void Function(Canvas) draw) async {
  final rec = ui.PictureRecorder();
  draw(Canvas(rec)..scale(size.toDouble()));
  final image = await rec.endRecording().toImage(size, size);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('الأيقونات', () async {
    void rounded(Canvas c) {
      c.clipRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(.04, .04, .92, .92), const Radius.circular(.2)));
      ground(c);
      tree(c, .68);
    }

    // الأندرويد بيقص من الحواف شكل دايرة أو مربع، والمضمون يبان هو 66 من 108 في النص
    void front(Canvas c) => tree(c, .55);
    void full(Canvas c) {
      ground(c);
      tree(c, .66);
    }

    const res = 'android/app/src/main/res';
    for (final (name, x) in const [('mdpi', 1.0), ('hdpi', 1.5), ('xhdpi', 2.0), ('xxhdpi', 3.0), ('xxxhdpi', 4.0)]) {
      await save('$res/mipmap-$name/ic_launcher.png', (48 * x).round(), rounded);
      await save('$res/mipmap-$name/ic_launcher_front.png', (108 * x).round(), front);
      await save('$res/mipmap-$name/ic_launcher_back.png', (108 * x).round(), ground);
      await save('$res/mipmap-$name/ic_launcher_mono.png', (108 * x).round(), (c) => tree(c, .55, flat: true));
    }
    await save('web/favicon.png', 48, rounded);
    for (final n in const [192, 512]) {
      await save('web/icons/Icon-$n.png', n, rounded);
      await save('web/icons/Icon-maskable-$n.png', n, full);
    }
  });
}
