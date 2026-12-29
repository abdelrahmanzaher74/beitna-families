// ركن ماما على موبايل صغير وخط كبير
import 'package:flutter_test/flutter_test.dart';

import 'crawl.dart';

void main() {
  setUpAll(prepare);
  crawl('mona', width: 320, text: 1.3, only: ['الركن'], must: ['اختارلي الأسبوع', 'هات الناقص', 'اختار أكلة', 'بيتزا في البيت', 'الخريطة والأماكن > ', 'أرقام ومقاسات > ']);
}
