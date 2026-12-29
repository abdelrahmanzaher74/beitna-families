// نفس screens_small_test لباقي التابات. في ملف لوحده عشان يجروا مع بعض.
import 'package:flutter_test/flutter_test.dart';

import 'crawl.dart';

void main() {
  setUpAll(prepare);
  crawl('mona', width: 320, text: 1.3, only: ['البيت', 'العيلة'], must: ['الحصص', 'اعمل الكود']);
}
