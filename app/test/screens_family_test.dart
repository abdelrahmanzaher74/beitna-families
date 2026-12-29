// أي غلط برمجي أو كلام طالع برا الشاشة بيوقّع الاختبار. مقسومين على ملفات عشان يجروا مع بعض.
import 'package:beitna/moments.dart';
import 'package:beitna/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'crawl.dart';

void main() {
  setUpAll(prepare);
  crawl('omar', only: ['العيلة'], must: ['ابعته على واتساب', 'انسخ', 'ترقية لمسؤول', 'نقل ملكية العيلة', 'طلّع الكود', 'امسح العيلة كلها', 'كود استرجاع جديد', 'خط كبير', 'خصوصية بيانات العيلة', 'جدو', 'مسؤول معايا']);
  crawl('new', must: ['اعمل قسم يخص عيلتكم', 'يلا نبدأ > ساعة', 'أنت مين في العيلة؟ > تيتة', 'ادعي أول واحد']);
  crawl('ramadan', only: ['الرئيسية', 'لمّتنا'], must: ['قعدة تانية', 'ضيف ذكرى منها > احفظها']);

  testWidgets('خط كبير بيفضل بعد القفل، ومابيعديش الحد اللي الشاشات متجربة عليه', (t) => as('new', () async {
        double scale() => MediaQuery.textScalerOf(t.element(find.byType(NavigationBar))).scale(10) / 10;
        final s = await start(t, 'new');
        expect(scale(), 1);
        await s.setBig(true);
        await t.pumpAndSettle();
        expect(scale(), 1.25);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        await t.pumpAndSettle();
        expect(scale(), 1.6);
        expect(Store(s.prefs).big, isTrue);
      }));

  testWidgets('شاشة القعدة لما تخلص ولما تقف', (t) async {
    for (final (who, title) in [('ramadan', 'كملتوها للآخر 👏'), ('new', 'القعدة خلصت')]) {
      await as(who, () async {
        final s = await start(t, who, width: 320, text: 1.6);
        openQuiet(t.element(find.byType(NavigationBar)), s);
        await t.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
        await t.tap(find.text('تمام'));
        await t.pumpAndSettle();
        expect(find.byType(NavigationBar), findsOneWidget);
        s.stop();
      });
    }
  });

  testWidgets('في رمضان اللمّة على الفطار، والوجبة الأصلية ماتضيعش', (t) => as('ramadan', () async {
        await start(t, 'ramadan');
        expect(find.textContaining('رمضان كريم'), findsOneWidget);
        expect(find.text('معانا على الفطار النهاردة؟'), findsOneWidget);
        await t.tap(find.byIcon(Icons.tune_rounded));
        await t.pumpAndSettle();
        expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'الغدا')).selected, isTrue);
      }));
}
