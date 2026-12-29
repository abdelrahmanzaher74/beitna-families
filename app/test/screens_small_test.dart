// موبايل صغير وخط كبير، وعضو صلاحياته قليلة، وشاشات الدخول
import 'package:beitna/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'crawl.dart';

void main() {
  setUpAll(prepare);
  crawl('mona', width: 320, text: 1.3, only: ['الرئيسية', 'لمّتنا'], must: ['ابعت للعيلة', 'أنا معاكم']);
  crawl('laila', width: 320, only: ['الرئيسية', 'لمّتنا', 'البيت', 'العيلة'], must: ['شنطة السفر', 'لمّ العيلة', 'ختمة العيلة']);

  testWidgets('كل طرق الدخول، ومنها كود الاسترجاع', (t) => as(null, () async {
        for (final way in ['اعمل عيلة جديدة', 'معايا كود دعوة', 'عندي حساب']) {
          final Store s = await start(t, null, width: 320, text: 1.3);
          final c = Crawl(t, way, s);
          await t.tap(find.text(way));
          await c.settle(way);
          final page = way == 'معايا كود دعوة' ? 'كمّل' : null;
          if (page != null) {
            await t.tap(find.text(page));
            await c.settle(page);
            expect(find.text('أهلًا بيك في بيت عمر ومنى'), findsOneWidget);
          }
          if (way == 'اعمل عيلة جديدة') {
            await t.tap(find.byType(FilledButton));
            await c.settle('$way > من غير صفة');
            expect(find.text('اختار أنت مين في العيلة'), findsOneWidget);
            await t.tap(find.text('بابا'));
            await c.settle('$way > بابا');
          }
          await t.tap(find.byType(FilledButton));
          await c.settle('$way > دخول');
          expect(find.text('احفظ الكود ده'), findsOneWidget);
          await t.tap(find.text('حفظته'));
          await c.settle('$way > حفظته');
          expect(find.byType(NavigationBar), findsOneWidget);
          expect(s.recovery, isNull);
          s.stop();
          await t.pumpWidget(const SizedBox());
        }
      }));

  testWidgets('صور', skip: shots == null, (t) => as('omar', () async {
        await start(t, 'omar', width: 390, height: 1500);
        for (final tab in tabs) {
          await t.tap(tabButton(tab));
          await t.pumpAndSettle();
          await shoot(t, tab);
        }
      }));
}
