// موبايل صغير وخط كبير، وعضو صلاحياته قليلة، وشاشات الدخول
import 'dart:convert';

import 'package:beitna/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

  testWidgets('سيرفر أقدم من التطبيق: بنقول السبب، مش «طلب مش معروف»', (t) async {
    // رد السيرفر القديم على أي زرار جديد
    final old = MockClient((q) async => q.method == 'GET'
        ? http.Response('{"same": true}', 200)
        : http.Response.bytes(utf8.encode('{"error": "طلب مش معروف"}'), 404));
    await as('omar', () => start(t, 'omar'));
    expect(find.text(oldServerSays), findsNothing);
    await t.pumpWidget(const SizedBox());
    states['old'] = {...states['omar'] as Json}..remove('api');
    await as('old', () async {
      await start(t, 'old');
      expect(find.text(oldServerSays), findsOneWidget);
      await t.tap(find.text('موافقة').first);
      await t.pump();
      await t.pump();
      expect(find.text('طلب مش معروف'), findsNothing);
      expect(find.descendant(of: find.byType(SnackBar), matching: find.text(oldServerSays)), findsOneWidget);
    }, server: old);
  });

  testWidgets('صور', skip: shots == null, (t) => as('omar', () async {
        await start(t, 'omar', width: 390, height: 1500);
        for (final tab in tabs) {
          await t.tap(tabButton(tab));
          await t.pumpAndSettle();
          await shoot(t, tab);
        }
      }));
}
