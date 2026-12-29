// التطبيق والسيرفر الحقيقي مع بعض: تسجيل، دعوة، صلاحيات، إشعارات، وخروج.
import 'dart:convert';
import 'dart:io';

import 'package:beitna/push.dart';
import 'package:beitna/store.dart';
import 'package:beitna/ui.dart' show isoDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const pw = 'test-only-password';

Future<Store> phone() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferences.resetStatic();
  return Store(await SharedPreferences.getInstance());
}

Matcher fails(int code) => throwsA(isA<ApiException>().having((e) => e.code, 'code', code));

void main() {
  late Process server;
  late Directory data;
  late String address;

  setUpAll(() async {
    data = Directory.systemTemp.createTempSync('beitna');
    // python في الـPATH ممكن يكون مجرد مشغّل، ولو قفلناه السيرفر نفسه بيفضل شغال
    final python = '${Process.runSync('python', ['-c', 'import sys; print(getattr(sys, "_base_executable", sys.executable))']).stdout}'.trim();
    server = await Process.start(python, ['-X', 'utf8', '../server/server.py', '--port', '0', '--data', data.path, '--beta-code', 'TRY-IT']);
    final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    address = line.split('//').last;
  });

  tearDownAll(() async {
    server.kill();
    await server.exitCode;
    data.deleteSync(recursive: true);
  });

  test('الموبايل بيقول عنوانه مرة لكل دخول، وبينساه مع الخروج', () async {
    final a = await phone();
    await a.connect(address);
    var asked = 0, forgot = 0, broken = true, time = DateTime(2027);
    final teller = PhoneTeller(a, now: () => time, forget: () async => forgot++, address: () async {
      asked++;
      return broken ? throw Exception('مفيش خدمات Google') : 'phone-1';
    });
    await teller.tell();
    expect((asked, forgot), (0, 0)); // لسه مادخلش
    await a.enter('signup', {'family': 'x', 'name': 'سارة', 'username': 'sara', 'password': pw, 'beta': 'try-it'});
    await teller.tell();
    await teller.tell();
    expect(asked, 1); // فشلت، فبتستنى
    broken = false;
    time = time.add(const Duration(minutes: 6));
    await teller.tell();
    await teller.tell();
    expect(asked, 2); // السيرفر الحقيقي قبلها، فمابتتبعتش تاني
    await teller.again();
    expect(asked, 3); // Google غيّرت العنوان
    await a.act('password_change', {'confirm': pw, 'password': '$pw-2'});
    await teller.tell();
    expect((asked, forgot), (4, 0)); // دخول جديد
    await a.logout();
    await teller.tell();
    await teller.tell();
    expect((asked, forgot), (4, 1));
  });

  test('عيلة كاملة من أول التسجيل للخروج', () async {
    final a = await phone();
    expect(await a.connect(address), isTrue); // محتاج كود تجربة
    final who = {'family': 'عيلة الاختبار', 'name': 'عمر', 'relation': 'dad', 'username': 'omar', 'password': pw, 'sections': ['money', 'shopping']};
    await expectLater(a.enter('signup', who), fails(403));
    expect(a.token, isNull);
    await a.enter('signup', {...who, 'beta': 'try-it'});
    expect((a.me['name'], a.isOwner, a.recovery != null, a.prefs.getString('recovery') != null), ('عمر', true, true, true));
    await a.recoverySaved();
    expect(a.prefs.getString('recovery'), isNull);
    expect(a.oldServer, isFalse);

    final code = (await a.act('invite_create', {'label': 'منى', 'levels': {'money': 1}}))['code'];
    final b = await phone();
    await b.connect(address);
    expect((await apiCall(b.base!, 'invite_info', body: {'code': code}))['family'], 'عيلة الاختبار');
    await b.enter('join', {'code': code, 'name': 'منى', 'username': 'mona', 'password': pw});
    expect((b.isManager, b.sees('money'), b.can('money'), b.can('shopping'), b.sees('fridge')), (false, true, false, true, false));
    await expectLater(b.act('cash_take', {'amount': 50}), fails(403));

    // رسالة من عمر بتوصل منى مرة واحدة
    await a.act('post', {'kind': 'message', 'text': 'صباح الخير'});
    final before = b.prefs.getInt('last_notification')!;
    await b.refresh();
    expect(b.list('posts').first['text'], 'صباح الخير');
    expect(b.prefs.getInt('last_notification'), greaterThan(before));
    final after = b.prefs.getInt('last_notification');
    await b.refresh();
    expect(b.prefs.getInt('last_notification'), after);

    // الابن بيشغّل مكانه، وباباه بيشوفه وبيوصله لما يخرج من نطاق البيت. منى مش شايفة حاجة
    final kid = await phone();
    await kid.connect(address);
    await kid.enter('join', {'code': (await a.act('invite_create', {'label': 'يوسف', 'relation': 'son'}))['code'], 'name': 'يوسف', 'username': 'yousef', 'password': pw});
    await a.act('place_save', {'name': 'البيت', 'icon': '🏠', 'lat': 30.0444, 'lng': 31.2357, 'radius': 200, 'home': true, 'leave': true, 'arrive': true, 'kids': <int>[]});
    Future<Json> at(double lat) => apiCall(kid.base!, 'location', token: kid.token, body: {'lat': lat, 'lng': 31.2357, 'acc': 20, 'battery': 60});
    expect((await at(30.0444))['on'], isFalse); // لسه ماوافقش
    await kid.act('share_set', {'on': true});
    expect((await at(30.0445))['on'], isTrue);
    await a.refresh();
    expect((a.isParent, a.where(kid.myId)?['kind'], a.map('track')['${kid.myId}']['battery']), (true, 'home', 60));
    await at(30.0544);
    await a.refresh();
    await b.refresh();
    expect((a.where(kid.myId)?['kind'], a.list('moves').single['out']), ('out', 1));
    expect((b.where(kid.myId), b.map('track').length, b.list('moves').length), (null, 0, 0));

    // كتاب السنة بيتفتح في المتصفح باللينك، من غير رمز الدخول
    await b.act('memory_add', {'text': 'يوم البحر', 'day': isoDay(DateTime.now())});
    final book = await http.get(Uri.parse('${b.base}${(await b.act('book_link', {'year': b.state!['books'].first}))['path']}'));
    expect((book.statusCode, book.body.contains('يوم البحر'), book.body.contains('عيلة الاختبار')), (200, true, true));

    // عمر شالها: موبايلها بيخرج لوحده وبيمسح النسخة المحفوظة
    await a.act('member_remove', {'user': b.myId});
    await b.refresh();
    expect((b.token, b.state, b.prefs.getString('state-4')), (null, null, null));

    // باسورد جديد: الجلسة بتتجدد من غير خروج
    await a.act('password_change', {'confirm': pw, 'password': '$pw-2'});
    await a.refresh();
    expect(a.state, isNotNull);
    await a.logout();
    expect(a.token, isNull);
    await expectLater(a.enter('login', {'username': 'omar', 'password': pw}), fails(401));
    await a.enter('login', {'username': 'OMAR', 'password': '$pw-2'});
    await a.act('family_delete', {'confirm': '$pw-2'});
    expect(a.token, isNull);
  });

  test('السيرفر وقع: النسخة المحفوظة بتفضل', () async {
    final a = await phone();
    await a.connect(address);
    await a.enter('signup', {'family': 'x', 'name': 'نور', 'username': 'nour', 'password': pw, 'sections': [], 'beta': 'TRY-IT'});
    a.base = 'http://127.0.0.1:1';
    await a.refresh();
    expect((a.offline, a.me['name']), (true, 'نور'));
    a.stop();
    a.base = 'http://$address';
    await a.refresh();
    expect(a.offline, isFalse);
  });
}
