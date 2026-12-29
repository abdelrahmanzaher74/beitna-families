import 'package:beitna/book.dart';
import 'package:beitna/front.dart' show skyAt;
import 'package:beitna/lessons.dart' show slotLines;
import 'package:beitna/locate.dart' show whereWentSilent;
import 'package:beitna/map.dart' show far;
import 'package:beitna/notifs.dart';
import 'package:beitna/people.dart' show whatsapp;
import 'package:beitna/store.dart';
import 'package:beitna/ui.dart';
import 'package:beitna/week.dart' show suggestMenu;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const both = [
    {'id': 'money', 'level': 2},
    {'id': 'lessons', 'level': 2},
  ];
  final now = DateTime(2026, 12, 28, 12); // اتنين
  final cashDue = DateTime(2026, 12, 30, 9);
  Json state(List<Json> sections) => {
        'me': {'id': 1},
        'sections': sections,
        'cash': {'next_due': cashDue.millisecondsSinceEpoch ~/ 1000, 'cycle_days': 4},
        'students': [
          {
            'name': 'سارة', 'fee': 200, 'due': '2027-01-01', 'notes': '',
            'slots': [
              {'day': DateTime.monday, 'time': '10:00'}, // فاتت النهاردة
              {'day': DateTime.tuesday, 'time': '17:00'},
            ],
          }
        ],
        'plans': [
          {'title': 'زيارة تيتة', 'place': '', 'at': DateTime(2026, 12, 29, 20).millisecondsSinceEpoch ~/ 1000, 'votes': {'1': 'yes', '2': 'no'}},
          {'title': 'مش جاي', 'place': '', 'at': DateTime(2026, 12, 29, 21).millisecondsSinceEpoch ~/ 1000, 'votes': {'1': 'no'}},
        ],
      };

  test('تذكير الفلوس والحصص والدفع واللمّة اللي أنا جاي فيها', () {
    expect(buildReminders(state(both), now).map((x) => x.at).toList(), [
      DateTime(2026, 12, 29, 16, 30),
      DateTime(2026, 12, 29, 18),
      cashDue,
      DateTime(2027, 1, 1, 10),
      DateTime(2027, 1, 4, 9, 30),
      DateTime(2027, 1, 5, 16, 30),
    ]);
  });

  test('اللي بيشوف بس مابيجيلوش تذكير الفلوس والحصص', () {
    final r = buildReminders(state(const [{'id': 'money', 'level': 1}]), now);
    expect(r.map((x) => x.at).toList(), [DateTime(2026, 12, 29, 18)]);
  });

  test('القعدة من غير موبايلات: تذكير لما تخلص، والإشعارات بتستنى من غير ما تضيع', () async {
    final ends = DateTime(2026, 12, 28, 13);
    Json quiet(List<int> inside) =>
        {...state(const []), 'plans': [], 'quiet': {'ends': ends.millisecondsSinceEpoch ~/ 1000, 'in': inside}};
    expect(buildReminders(quiet([1, 2]), now).map((x) => x.at).toList(), [ends]);
    expect(buildReminders(quiet([2]), now), isEmpty);
    expect((quietUntil(quiet([2])), quietUntil({'quiet': null})), (0, 0));

    final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600;
    SharedPreferences.setMockInitialValues({quietKey: soon, 'last_notification': 4});
    final prefs = await SharedPreferences.getInstance();
    final news = [{'id': 5, 'title': 'x', 'body': 'x'}];
    await showNews(prefs, news);
    expect(prefs.getInt('last_notification'), 4); // لسه ماتعرضش، فهييجي تاني
    await showNews(prefs, [{...news.first, 'urgent': 1}]); // حد محتاجهم: بتوصل حتى في القعدة
    expect(prefs.getInt('last_notification'), 5);
    await prefs.setInt('last_notification', 4);
    await prefs.setInt(quietKey, soon - 1200);
    await showNews(prefs, news);
    expect(prefs.getInt('last_notification'), 5);
  });

  test('الجدول والتوصيل والرجوع: كل واحد بيفتكر اللي عليه هو', () {
    Json of(int me) => {
          'me': {'id': me},
          'people': [{'id': 1, 'name': 'عمر'}, {'id': 2, 'name': 'منى'}, {'id': 3, 'name': 'يوسف'}],
          'routine': [
            {
              'user': 3, 'title': 'سباحة', 'icon': '🏊', 'days': [DateTime.monday, DateTime.wednesday], 'time': '17:00', 'place': 'النادي', 'driver': 1,
              'rides': {'2026-12-30': 2}, // الأربع ده بس منى هتوصّل
            }
          ],
          'asks': [
            {'user': 3, 'ask': 'outing', 'status': 'yes', 'until': DateTime(2026, 12, 28, 20).millisecondsSinceEpoch ~/ 1000},
            {'user': 3, 'ask': 'outing', 'status': 'open', 'until': DateTime(2026, 12, 28, 21).millisecondsSinceEpoch ~/ 1000},
          ],
        };
    List<(DateTime, bool)> due(int me) => [for (final r in buildReminders(of(me), now)) (r.at, r.title.contains('توصيل'))];
    final mon = DateTime(2026, 12, 28, 16, 15), wed = DateTime(2026, 12, 30, 16, 15);
    expect(due(1), [(mon, true)]);
    expect(due(2), [(wed, true)]);
    expect(due(3), [(mon, false), (DateTime(2026, 12, 28, 19, 45), false), (wed, false)]);
  });

  test('خدمة المكان سكتت: بنفكّره مرة واحدة، وبالنهار بس', () async {
    final noon = DateTime(2026, 12, 28, 12);
    Future<List<bool>> ask(int hoursAgo, List<DateTime> times, {bool here = true}) async {
      SharedPreferences.setMockInitialValues({'where_here': here, 'where_at': noon.subtract(Duration(hours: hoursAgo)).millisecondsSinceEpoch ~/ 1000});
      final prefs = await SharedPreferences.getInstance();
      return [for (final t in times) await whereWentSilent(prefs, t, wait: Duration.zero)];
    }

    expect(await ask(1, [noon]), [false]);
    expect(await ask(4, [noon, noon.add(const Duration(minutes: 15))]), [true, false]);
    expect(await ask(4, [DateTime(2026, 12, 28, 23), DateTime(2026, 12, 29, 3), DateTime(2026, 12, 29, 9)]), [false, false, true]);
    expect(await ask(4, [noon], here: false), [false]);
    // داس «وقّف» بنفسه: الخدمة بتمسح where_at، ومانزنّش عليه
    SharedPreferences.setMockInitialValues({'where_here': true});
    expect(await whereWentSilent(await SharedPreferences.getInstance(), noon, wait: Duration.zero), false);
  });

  test('اختارلي الأسبوع: الأيام الفاضية بس، واللي مكوناته عندنا الأول، ومن غير تكرار', () {
    Json dish(int id, String name, List<String> missing) => {'id': id, 'name': name, 'missing': missing};
    final all = [dish(1, 'بشاميل', ['دقيق', 'لحمة']), dish(2, 'كشري', []), dish(3, 'شوربة', ['جزر']), dish(4, 'فراخ', [])];
    final got = suggestMenu(all, {'2026-12-29': {'text': 'فراخ', 'recipe': 4}}, DateTime(2026, 12, 28, 22), days: 4);
    expect({for (final e in got.entries) isoDay(e.key): e.value['name']}, {'2026-12-28': 'كشري', '2026-12-30': 'شوربة', '2026-12-31': 'بشاميل'});
    expect(suggestMenu(const [], const {}, now), isEmpty);
  });

  test('مسافات، مواعيد، واتساب، ولون السما طول اليوم', () {
    expect([40, 200, 999, 1500, 4000].map(far), ['40 متر', '200 متر', '1000 متر', '1.5 كم', '4 كم']);
    final week = [for (var d = 1; d <= 7; d++) {'day': d, 'time': '19:30'}];
    expect(slotLines(week), ['كل يوم 7:30\u00A0م']);
    expect(slotLines([...week.take(2), {'day': 5, 'time': '17:00'}]), ['الاتنين والتلات 7:30\u00A0م', 'الجمعة 5:00\u00A0م']);
    expect(['0100 000 0000', '+20 100 000 0000', '0020 1000000000', '123', ''].map(whatsapp), ['201000000000', '201000000000', '201000000000', null, null]);
    for (var h = 0.0; h < 24; h += .25) {
      expect(skyAt(h).top.a, 1);
    }
    expect([1.0, 12.0, 23.9].map((h) => skyAt(h).dark), [true, false, true]);
  });

  test('عنوان السيرفر', () {
    expect(normalizeBase(' Name.Example.com/ '), 'https://name.example.com');
    expect(normalizeBase('http://name.example.com'), 'https://name.example.com'); // عمره ما يبقى من غير تشفير
    expect(normalizeBase('192.168.1.5'), 'http://192.168.1.5:8770');
    expect(normalizeBase('http://192.168.1.5:9000'), 'http://192.168.1.5:9000');
  });

  test('أرقام التليفونات بتتقري بترتيبها وتتصل، والباقي مايتلمسش', () {
    // المسافات بتتقلب جوه الكلام العربي، فبتبقى مسافة لازقة وقبلها وبعدها علامة اتجاه
    expect(tidy('السباك 0100 000 0000 بعد 5'), 'السباك \u200E0100\u00A0000\u00A00000\u200E بعد 5');
    expect(tidy('+20 100 000 0000'), '\u200E+20\u00A0100\u00A0000\u00A00000\u200E');
    expect(tidy('حساب 1234 5678 9012 3456'), 'حساب \u200E1234\u00A05678\u00A09012\u00A03456\u200E');
    for (final same in ['هات 2 كيلو', '5 10 15 20', 'يوم 2027-01-05', 'مقاس 43 و 44', '01000000000', '']) {
      expect(tidy(same), same);
    }
    expect(phonesIn('السباك 0100 000 0000، والكهربائي ٠١١٠ ٠٠٠ ٠٠٠٠ والعيادة +20-2-20000000').map(phoneOf), ['01000000000', '01100000000', '+20220000000']);
    expect(phonesIn('01000000000 01100000000'), ['01000000000', '01100000000']); // اتنين جنب بعض
    expect(phonesIn('0100 000 0000\n0100 000 0000').length, 1);
    expect(phonesIn('يوم 01-05-2027 الساعة 5، حساب 1234 5678 9012، و15000 ج'), isEmpty);
  });

  test('أول جمعة بعد النهاردة', () {
    // الأربع، الخميس، الجمعة نفسها، السبت، وآخر السنة
    expect([for (final d in [(2026, 12, 30), (2026, 12, 31), (2027, 1, 1), (2027, 1, 2), (2027, 12, 31)]) isoDay(nextFriday(DateTime(d.$1, d.$2, d.$3, 23)))],
        ['2027-01-01', '2027-01-01', '2027-01-08', '2027-01-08', '2028-01-07']);
  });

  test('كتاب السنة بيظهر في آخرها وأول اللي بعدها بس', () {
    int? on(int y, int m, int d) => yearEnding([2027, 2026], DateTime(y, m, d));
    expect([on(2026, 12, 24), on(2026, 12, 25), on(2027, 1, 7), on(2027, 1, 8), on(2028, 1, 1), on(2028, 12, 31)], [null, 2026, 2026, null, 2027, null]);
  });

  test('أرقام وإيموجي وأيام', () {
    expect(toLatin('٢٥٫٥'), '25.5');
    expect(num2(2.5), '2.5');
    expect(num2(40.0), '40');
    expect(emojiFor('صلصة طماطم'), '🥫');
    expect([1, 2, 30, 60, 90, 120, 200].map(howLong), ['دقيقة', 'دقيقتين', '30 دقيقة', 'ساعة', 'ساعة ونص', 'ساعتين', '3 ساعات و20 دقيقة']);
    expect([1, 2, 3, 11].map(times), ['مرة', 'مرتين', '3 مرات', '11 مرة']);
    expect([0, 1, 2, 10, 11].map(itemCount), ['0 صنف', 'صنف واحد', 'صنفين', '10 أصناف', '11 صنف']);
    expect([1, 2, 3, 10, 11, 14].map(every), ['كل يوم', 'كل يومين', 'كل 3 أيام', 'كل 10 أيام', 'كل 11 يوم', 'كل أسبوعين']);
    expect(clock(DateTime(2026, 1, 1, 0, 5)), '12:05\u00A0ص');
    expect([-11, -3, -2, 0, 1, 2, 3, 11].map(inDays),
        ['متأخر 11 يوم', 'متأخر 3 أيام', 'متأخر يومين', 'النهاردة', 'بكرة', 'بعد يومين', 'بعد 3 أيام', 'بعد 11 يوم']);
  });
}
