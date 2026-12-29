import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'locate.dart' show whereWentSilent;
import 'phones.dart';
import 'store.dart';
import 'ui.dart' show at, clock, dayCount, isoDay;

final _plugin = FlutterLocalNotificationsPlugin();
const _family = NotificationDetails(
    android: AndroidNotificationDetails('family', 'رسايل العيلة',
        importance: Importance.high, priority: Priority.high));
const _reminders = NotificationDetails(
    android: AndroidNotificationDetails('reminders', 'تذكيرات',
        importance: Importance.high, priority: Priority.high));

// أرقام التذكيرات من مليون وطالع عشان متتلخبطش مع رسايل العيلة
const _reminderBase = 1000000;

/// نفس رقم «مشاركة مكانك واقفة» في WhereService.kt، فواحد منهم بس بيبان، وبيتشال لوحده أول ما المشاركة ترجع
const _whereSilent = 900002;

/// على الويب، أو لو الإشعارات ماقامتش، التطبيق بيكمل من غيرها
bool _ready = false;

Future<void> _init() async {
  await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@drawable/ic_notify')));
  _ready = true;
}

/// أندرويد بيصحّي الدالة دي كل ربع ساعة تقريبًا حتى لو التطبيق مقفول.
@pragma('vm:entry-point')
void backgroundMain() {
  Workmanager().executeTask((task, data) async {
    await fetchInBackground();
    return true;
  });
}

/// التطبيق مقفول، وأندرويد أو Firebase صحّونا: نجيب الجديد ونعرضه
Future<void> fetchInBackground() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    await _init();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    try {
      await fetchNotifications(prefs);
    } on ApiException {
      // برا البيت أو السيرفر مقفول: نجرب المرة الجاية
    }
    if (await whereWentSilent(prefs, DateTime.now())) {
      await _plugin.show(id: _whereSilent, title: 'مكانك مابيوصلش لأهلك', body: 'افتح بيتنا ثانية واحدة عشان يرجع يشتغل', notificationDetails: _reminders);
    }
  } catch (_) {
    // حاجة وقعت؟ أندرويد بيصحّينا تاني بعد ربع ساعة
  }
}

Future<void> setupNotifications() async {
  if (kIsWeb) return;
  await _init();
  await Workmanager().initialize(backgroundMain);
  await Workmanager().registerPeriodicTask('family-messages', 'family-messages',
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected));
}

/// بنسأل بعد ما يدخل عيلته، لما السؤال يبقى ليه معنى
Future<void> askToNotify() async {
  if (!_ready) return;
  await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
}

Future<Json?> _pull(SharedPreferences prefs, int after) async {
  final base = bakedServer.isNotEmpty ? bakedServer : prefs.getString('base');
  final token = prefs.getString('token');
  if (kIsWeb || base == null || token == null) return null;
  return apiCall(base, 'notifications?after=$after', token: token);
}

/// قاعد مع العيلة من غير موبايلات: الجديد بيستنى لحد ما القعدة تخلص، ومفيش حاجة بتضيع
const quietKey = 'quiet_until';
int quietUntil(Json s) {
  final q = s['quiet'] as Json?;
  return q != null && (q['in'] as List).contains(s['me']?['id']) ? q['ends'] as int : 0;
}

bool _quiet(SharedPreferences prefs) => (prefs.getInt(quietKey) ?? 0) * 1000 > DateTime.now().millisecondsSinceEpoch;

/// شغل الخلفية: يجيب الجديد ويعرضه
Future<void> fetchNotifications(SharedPreferences prefs) async {
  final r = await _pull(prefs, prefs.getInt('last_notification') ?? 0);
  if (r != null) await showNews(prefs, List<Json>.from(r['items']));
}

Future<void> showNews(SharedPreferences prefs, List<Json> news) async {
  // المهم بس هو اللي بيعدّي من القعدة
  if (news.isEmpty || (_quiet(prefs) && !news.any((n) => n['urgent'] == 1))) return;
  await prefs.setInt('last_notification', news.last['id'] as int);
  if (!_ready) return;
  for (final n in news) {
    await _plugin.show(id: n['id'], title: n['title'], body: tidy(n['body']), notificationDetails: _family);
  }
}

/// أول دخول: اللي فات مش جديد
Future<void> skipOldNotifications(SharedPreferences prefs) async {
  final r = await _pull(prefs, 0);
  if (r != null) await prefs.setInt('last_notification', r['last'] as int);
}

Future<void> cancelReminders() async {
  if (!_ready) return;
  await _plugin.cancelAllPendingNotifications();
}

class Reminder {
  Reminder(this.at, this.title, this.body);
  final DateTime at;
  final String title;
  final String body;
}

DateTime parseSlot(DateTime day, String hhmm) {
  final p = hhmm.split(':').map(int.parse).toList();
  return DateTime(day.year, day.month, day.day, p[0], p[1]);
}

/// كل التذكيرات الجاية: فلوس البيت، الحصص قبلها بنص ساعة، مواعيد الدفع، واللمّات قبلها بساعتين،
/// ومواعيد الجدول قبلها بـ45 دقيقة لصاحبها وللي هيوصّل، والرجوع من الخروجة قبله بربع ساعة.
/// الفلوس والحصص لللي بيعدّل فيهم بس، مش كل اللي شايف.
List<Reminder> buildReminders(Json s, DateTime now) {
  final out = <Reminder>[];
  final mine = {for (final x in List<Json>.from(s['sections'] ?? const [])) if (x['level'] == 2) x['id']};
  final due = s['cash']?['next_due'] as int?;
  if (due != null && mine.contains('money')) {
    out.add(Reminder(DateTime.fromMillisecondsSinceEpoch(due * 1000), 'ميعاد فلوس البيت 💵',
        'عدى ${dayCount(s['cash']['cycle_days'])} من آخر مرة. سجّلها أول ما تاخدها'));
  }
  if (quietUntil(s) > 0) {
    out.add(Reminder(DateTime.fromMillisecondsSinceEpoch(quietUntil(s) * 1000), 'وقت القعدة خلص 👏', 'كانت عاملة إيه؟ اكتبوا ذكرى منها'));
  }
  final me = '${s['me']?['id']}';
  for (final p in List<Json>.from(s['plans'] ?? const [])) {
    if (p['votes'][me] == 'yes') {
      out.add(Reminder(DateTime.fromMillisecondsSinceEpoch((p['at'] as int) * 1000).subtract(const Duration(hours: 2)),
          'لمّتنا بعد ساعتين 🎈', [p['title'], if ('${p['place']}'.isNotEmpty) p['place']].join('، ')));
    }
  }
  String name(Object? id) => List<Json>.from(s['people'] ?? const []).where((p) => p['id'] == id).map((p) => p['name'] as String).firstOrNull ?? '';
  for (final r in List<Json>.from(s['routine'] ?? const [])) {
    for (var i = 0; i < 7; i++) {
      final day = DateTime(now.year, now.month, now.day + i), driver = r['rides'][isoDay(day)] ?? r['driver'];
      final driving = me == '$driver';
      if (!(r['days'] as List).contains(day.weekday) || (!driving && me != '${r['user']}')) continue;
      final t = parseSlot(day, r['time']), place = '${r['place']}', before = t.subtract(const Duration(minutes: 45));
      out.add(driving
          ? Reminder(before, 'توصيل ${name(r['user'])} كمان 45 دقيقة 🚗', [r['title'], if (place.isNotEmpty) place, clock(t)].join('، '))
          : Reminder(before, '${r['title']} كمان 45 دقيقة ${r['icon']}', [clock(t), if (place.isNotEmpty) place, if (driver != null) 'التوصيل: ${name(driver)}'].join('، ')));
    }
  }
  for (final a in List<Json>.from(s['asks'] ?? const [])) {
    if ('${a['user']}' == me && a['ask'] == 'outing' && a['status'] == 'yes') {
      out.add(Reminder(at(a['until']).subtract(const Duration(minutes: 15)), 'فاضل ربع ساعة على ميعاد رجوعك ⏰', 'هتتأخر؟ كلم أهلك طمّنهم'));
    }
  }
  for (final st in mine.contains('lessons') ? List<Json>.from(s['students'] ?? const []) : const <Json>[]) {
    for (final slot in List<Json>.from(st['slots'])) {
      for (var i = 0; i < 14; i++) {
        final day = DateTime(now.year, now.month, now.day + i);
        if (day.weekday != slot['day']) continue;
        out.add(Reminder(parseSlot(day, slot['time']).subtract(const Duration(minutes: 30)),
            'حصة ${st['name']} كمان نص ساعة 📖', st['notes'] as String));
      }
    }
    if ((st['fee'] as num) > 0) {
      final d = DateTime.parse(st['due']);
      out.add(Reminder(DateTime(d.year, d.month, d.day, 10), 'ميعاد دفع ${st['name']}',
          'المبلغ ${st['fee'].round()} جنيه'));
    }
  }
  out.removeWhere((r) => !r.at.isAfter(now));
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.take(100).toList();
}

Future<void> scheduleReminders(Json s) async {
  if (!_ready) return;
  await _plugin.cancelAllPendingNotifications();
  var id = _reminderBase;
  for (final r in buildReminders(s, DateTime.now())) {
    await _plugin.zonedSchedule(
        id: id++,
        title: r.title,
        body: r.body,
        scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
        notificationDetails: _reminders,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle);
  }
}
