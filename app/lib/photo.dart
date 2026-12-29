import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

const photoLimit = 330000;

/// صورة الموبايل 5 ميجا، وده كتير على الباقة والسيرفر. بنصغّرها لحد ما تبقى تحت 330 كيلو.
/// بترجّع null لو الملف مش صورة.
Uint8List? shrinkPhoto(Uint8List raw) {
  final img.Image? got;
  try {
    got = img.decodeImage(raw);
  } catch (_) {
    return null;
  }
  if (got == null) return null;
  // الموبايل بيكتب اتجاه الصورة في بيانات جنبها. بنلفّها فعلًا لأن السيرفر بيشيل البيانات دي
  var im = img.bakeOrientation(got);
  for (final side in [1280, 960, 640]) {
    if (max(im.width, im.height) > side) {
      im = im.width >= im.height
          ? img.copyResize(im, width: side, interpolation: img.Interpolation.average)
          : img.copyResize(im, height: side, interpolation: img.Interpolation.average);
    }
    for (final q in [80, 65, 50]) {
      final out = img.encodeJpg(im, quality: q);
      if (out.length <= photoLimit) return out;
    }
  }
  return img.encodeJpg(im, quality: 30);
}
