// الابن: طلباته ومصروفه ونقطه، ومشاركة مكانه بموافقته
import 'package:beitna/corner.dart';
import 'package:beitna/locate.dart';
import 'package:beitna/map.dart' show sharingLine;
import 'package:beitna/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'crawl.dart';

void main() {
  setUpAll(prepare);
  crawl('yousef', width: 320, text: 1.3, only: ['الرئيسية', 'الركن'], must: [
    'عايز أخرج > ', 'محتاج فلوس > ', 'نفسي في > ', 'مكاني > اقفله', 'ابعت من الموبايل ده', 'بدّل', 'صرفت إيه؟', 'مساعدة > ابعت نداء', 'الغي',
  ]);

  testWidgets('المكان: لو الإذن مرفوض بنقول ليه، ولو مسموح الخدمة بتقوم، ولو اتقفل بتقف', (t) => as('yousef', () async {
        final calls = <String>[];
        String? answer;
        final Store s = await start(t, 'yousef');
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(wherePhone, (c) async {
          calls.add(c.method);
          return c.method == 'ask' ? answer : null;
        });
        openTool(t.element(find.byType(NavigationBar)), s, 'place').ignore();
        await t.pumpAndSettle();
        for (final (say, text) in [('no', 'من غير الإذن'), ('off', 'المكان مقفول في الموبايل'), ('blocked', 'الموبايل رافض')]) {
          answer = say;
          await t.tap(find.text('ابعت من الموبايل ده'));
          await t.pumpAndSettle();
          expect(find.textContaining(text), findsOneWidget);
          if (say != 'no') {
            await t.tap(find.text('افتح الإعدادات'));
            await t.pumpAndSettle();
          }
        }
        expect((calls.where((c) => c == 'settings').length, sharesHere(s), calls.contains('start')), (2, false, false));
        answer = 'yes';
        await t.tap(find.text('ابعت من الموبايل ده'));
        await t.pumpAndSettle();
        expect((sharesHere(s), calls.last), (true, 'start'));

        // الإذن اتسحب من إعدادات الموبايل: بنقوله، ومانعملش نفسنا شغالين
        whereTrouble.value = true;
        await t.pumpAndSettle();
        expect((find.text('مكانك واقف', skipOffstage: false).evaluate().length, sharingLine(s)), (1, 'واقف، دوس عشان يرجع'));
        await t.tap(find.text('رجّعه يشتغل'));
        await t.pumpAndSettle();
        expect(calls.last, 'ask');
        whereTrouble.value = false;
        await t.pumpAndSettle();

        // اتقفل من مكان تاني: السيرفر شال مكانه من الحالة، والموبايل بيوقف الخدمة
        s.state = Json.from(s.state!)..['track'] = <String, dynamic>{};
        s.notifyListeners();
        await t.pumpAndSettle();
        expect((sharesHere(s), calls.last), (false, 'stop'));
      }));
}
