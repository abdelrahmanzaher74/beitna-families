import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'locate.dart' show forgetWhere;
import 'notifs.dart';

typedef Json = Map<String, dynamic>;

/// آخر رد محفوظ على الموبايل. زوّد الرقم لو شكل الرد اتغير، عشان النسخة الجديدة ماتقراش القديم.
const _cache = 'state-4';

/// رقم الاتفاق مع السيرفر، زي API في server/common.py. السيرفر الأقدم مش هيعرف كل زراير النسخة دي
const serverNeeds = 3;
const oldServerSays = 'السيرفر نسخة قديمة، وفيه زراير مش هتشتغل. لو شغال من لابتوب، اقفل شباكه وافتحه تاني';

/// عنوان السيرفر جوه التطبيق نفسه: flutter build apk --dart-define=SERVER=https://...
/// لو فاضي (نسخة تجربة) التطبيق بيسأل عنه.
const bakedServer = String.fromEnvironment('SERVER');

class ApiException implements Exception {
  ApiException(this.message, this.code);
  final String message;
  final int code;
  @override
  String toString() => message;
}

/// "name.example.com" أونلاين ومشفّر، و"192.168.1.5" سيرفر على نفس الواي فاي.
String normalizeBase(String address) {
  final bare = address.trim().replaceFirst(RegExp(r'^https?://', caseSensitive: false), '').split('/').first.toLowerCase();
  final host = bare.split(':').first;
  final home = host == 'localhost' || RegExp(r'^[\d.]+$').hasMatch(host);
  if (!home) return 'https://$bare';
  return bare.contains(':') ? 'http://$bare' : 'http://$bare:8770';
}

/// طلب واحد للسيرفر. يستخدمه التطبيق وشغل الخلفية.
Future<Json> apiCall(String base, String path, {String? token, Json? body}) async {
  final headers = {
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };
  http.Response r;
  try {
    final uri = Uri.parse('$base/api/$path');
    r = await (body == null ? http.get(uri, headers: headers) : http.post(uri, headers: headers, body: jsonEncode(body)))
        .timeout(const Duration(seconds: 25));
  } catch (_) {
    throw ApiException('مش قادر أوصل للسيرفر. اتأكد من النت', 0);
  }
  dynamic j;
  try {
    j = jsonDecode(utf8.decode(r.bodyBytes));
  } catch (_) {
    j = null;
  }
  if (j is! Json) throw ApiException('العنوان ده مش سيرفر بيتنا', r.statusCode == 200 ? 0 : r.statusCode);
  if (r.statusCode != 200) {
    throw ApiException('${j['error'] ?? 'السيرفر رد بغلط ${r.statusCode}'}', r.statusCode);
  }
  return j;
}

/// مين مين في العيلة. دي غير صاحب العيلة والمسؤول: دول صلاحيات
const relations = {'mom': 'ماما', 'dad': 'بابا', 'son': 'ابن', 'daughter': 'بنت', 'grandpa': 'جدو', 'grandma': 'تيتة', 'man': 'قريب', 'woman': 'قريبة'};
const kids = {'son', 'daughter'}, _women = {'mom', 'daughter', 'grandma', 'woman'};

/// «خرج» ولا «خرجت». any: للي صفته لسه ماتحددتش
String say(Json? p, String he, String she, [String? any]) {
  final r = p?['relation'];
  return _women.contains(r) ? she : r != null || any == null ? he : any;
}

class Store extends ChangeNotifier {
  Store(this.prefs) {
    base = kIsWeb ? Uri.base.origin : (bakedServer.isNotEmpty ? bakedServer : prefs.getString('base'));
    token = prefs.getString('token');
    recovery = prefs.getString('recovery');
    final cached = prefs.getString(_cache);
    if (token != null && cached != null) state = jsonDecode(cached) as Json;
  }

  final SharedPreferences prefs;
  String? base;
  String? token;
  Json? state;

  /// كود الاسترجاع بيظهر مرة واحدة. بيفضل هنا لحد ما صاحبه يقول إنه حفظه.
  String? recovery;
  bool offline = false;
  Timer? _timer;
  bool _busy = false;
  int _writes = 0;

  /// خط أكبر على الموبايل ده بس
  bool get big => prefs.getBool('big') ?? false;
  Future<void> setBig(bool on) async {
    await prefs.setBool('big', on);
    notifyListeners();
  }

  Json get me => state!['me'] as Json;
  int get myId => state?['me']['id'] ?? 0;
  bool get oldServer => state != null && (state!['api'] ?? 1) < serverNeeds;
  bool get isOwner => me['role'] == 'owner';
  bool get isManager => me['role'] != 'member';
  List<Json> list(String k) => List<Json>.from(state?[k] ?? const []);
  Json map(String k) => (state?[k] as Json?) ?? {};
  List<Json> get people => list('people');
  Json? person(int? id) => people.where((p) => p['id'] == id).firstOrNull;
  String? get relation => me['relation'];
  bool get isParent => relation == 'mom' || relation == 'dad';
  bool get isKid => kids.contains(relation);
  List<Json> get children => people.where((p) => kids.contains(p['relation'])).toList();
  List<Json> get parents => people.where((p) => p['relation'] == 'mom' || p['relation'] == 'dad').toList();
  List<Json> get adults => people.where((p) => !kids.contains(p['relation'])).toList();
  Json? where(int id) => map('where')['$id'];
  Json? section(String id) => list('sections').where((x) => x['id'] == id).firstOrNull;
  bool sees(String id) => section(id) != null;
  bool can(String id) => section(id)?['level'] == 2;
  String nameOf(int? id) => people.where((p) => p['id'] == id).map((p) => p['name'] as String).firstOrNull ?? 'عضو سابق';
  String photoUrl(int id) => '$base/api/photo?id=$id';
  Map<String, String> get auth => {'Authorization': 'Bearer $token'};

  /// بيتأكد إن العنوان سيرفرنا، ويرجّع هل محتاج كود تجربة.
  Future<bool> connect(String address) async {
    final a = kIsWeb ? Uri.base.origin : (bakedServer.isNotEmpty ? bakedServer : normalizeBase(address));
    final r = await apiCall(a, 'info');
    if (r['app'] != 'beitna-families') throw ApiException('العنوان ده مش سيرفر النسخة دي', 0);
    base = a;
    await prefs.setString('base', a);
    return r['beta'] == true;
  }

  /// تسجيل أو دخول أو انضمام أو باسورد جديد: كلهم بيرجعوا جلسة
  Future<void> enter(String how, Json body) async {
    final r = await apiCall(base!, how, body: body);
    await _clear();
    token = r['token'];
    await prefs.setString('token', token!);
    await _setRecovery(r['recovery']);
    notifyListeners();
    try {
      await skipOldNotifications(prefs);
    } on ApiException {
      // أسوأ حاجة: يشوف رسايل قديمة كإنها جديدة
    }
    // لو النت قطع هنا إحنا دخلنا خلاص، وشاشة التحميل بتكمّل لوحدها
    await start();
  }

  Future<void> _setRecovery(String? code) async {
    recovery = code;
    await (code == null ? prefs.remove('recovery') : prefs.setString('recovery', code));
  }

  Future<void> recoverySaved() async {
    await _setRecovery(null);
    notifyListeners();
  }

  Future<void> logout() async {
    final t = token;
    if (t != null) apiCall(base!, 'logout', token: t, body: {}).ignore();
    await _clear();
  }

  Future<void> _clear() async {
    _timer?.cancel();
    token = null;
    state = null;
    recovery = null;
    offline = false;
    for (final k in ['token', _cache, 'recovery', 'last_notification', quietKey]) {
      await prefs.remove(k);
    }
    await cancelReminders();
    await forgetWhere(prefs);
    notifyListeners();
  }

  Future<void> start() async {
    await prefs.reload(); // شغل الخلفية ممكن يكون عرض رسايل وإحنا مقفولين
    if (token == null) return;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => refresh());
    await refresh();
  }

  void stop() => _timer?.cancel();

  Future<void> refresh() async {
    if (_busy || token == null) return;
    _busy = true;
    final t = token, writes = _writes;
    try {
      final after = prefs.getInt('last_notification') ?? 0;
      final s = await apiCall(base!, 'state?have=${state?['tag'] ?? ''}&after=$after', token: t);
      // خرج، أو عمل حاجة والطلب ماشي: الرد ده بقى قديم
      if (t != token || writes != _writes) return;
      final news = List<Json>.from(s.remove('news') ?? const []);
      final was = offline;
      offline = false;
      if (s['same'] != true) {
        await _apply(s);
      } else if (was) {
        notifyListeners();
      }
      await showNews(prefs, news);
    } on ApiException catch (e) {
      if (t != token) return;
      if (e.code == 401) {
        await _clear();
      } else if (!offline) {
        offline = true;
        notifyListeners();
      }
    } finally {
      _busy = false;
    }
  }

  Object _planned(Json? s) => jsonEncode([s?['cash']?['next_due'], s?['students'], s?['plans'], s?['sections'], s?['quiet'], s?['routine'], s?['asks']]);

  Future<void> _apply(Json s) async {
    final before = _planned(state);
    state = s;
    notifyListeners();
    await prefs.setString(_cache, jsonEncode(s));
    await prefs.setInt(quietKey, quietUntil(s));
    if (!_scheduled || before != _planned(s)) {
      _scheduled = true;
      await scheduleReminders(s);
    }
  }

  bool _scheduled = false;

  Future<Json> act(String name, [Json body = const {}]) async {
    _writes++;
    final Json r;
    try {
      r = await apiCall(base!, name, token: token, body: body);
    } on ApiException catch (e) {
      if (e.code == 404 && oldServer) throw ApiException(oldServerSays, 404);
      rethrow;
    }
    _writes++;
    if (r['gone'] == true) {
      await _clear();
      return r;
    }
    if (r['token'] != null) {
      token = r['token'];
      await prefs.setString('token', token!);
    }
    offline = false;
    await _apply(r['state'] as Json);
    return r;
  }
}
