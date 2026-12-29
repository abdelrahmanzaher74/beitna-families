// مكان الموبايل نفسه. الشغل الحقيقي في WhereService.kt: خدمة بإشعار ثابت بتبعت المكان والتطبيق مقفول.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'store.dart';

const wherePhone = MethodChannel('beitna/where');

/// المتصفح مابيقدرش يبعت المكان وهو مقفول، فالمشاركة من تطبيق أندرويد بس
bool get hasGps => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// الموبايل ده هو اللي بيبعت مكاني؟ ممكن الابن يكون داخل من جهازين
const _here = 'where_here';
bool sharesHere(Store s) => s.prefs.getBool(_here) ?? false;

/// آخر مرة الخدمة كانت صاحية (WhereService.kt هي اللي بتكتبها)، وآخر مرة نبّهنا إنها ساكتة
const _aliveAt = 'where_at', _toldAt = 'where_told';
int _seconds(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

/// فيه شركات موبايلات بتقفل الخدمة في السر. ساكتة 3 ساعات بالنهار؟ صاحبها لازم يفتح التطبيق.
/// أقل من كده ممكن يبقى الموبايل نايم على المكتب بس، وأندرويد بيسكّته
Future<bool> whereWentSilent(SharedPreferences prefs, DateTime now, {Duration wait = const Duration(minutes: 1)}) async {
  bool silent() {
    final last = prefs.getInt(_aliveAt);
    return prefs.getBool(_here) == true && last != null && _seconds(now) - last > 3 * 3600 && (prefs.getInt(_toldAt) ?? 0) < last;
  }

  if (now.hour < 8 || now.hour > 21 || !silent()) return false;
  // يمكن الموبايل كان نايم على المكتب ولسه صاحي حالًا، والخدمة هتشتغل دلوقتي
  await Future<void>.delayed(wait);
  await prefs.reload();
  if (!silent()) return false;
  return prefs.setInt(_toldAt, _seconds(now));
}

/// الموبايل بطّل يدّينا المكان (الإذن اتسحب مثلًا)، والمشاركة لسه مفتوحة على السيرفر
final whereTrouble = ValueNotifier(false);

/// yes: مسموح. no: قال لأ. rough: سمح بالتقريبي بس. blocked: لازم من إعدادات الموبايل. off: المكان مقفول في الموبايل نفسه
/// share: للمشاركة المستمرة، فبيسأل على إذن الإشعار الثابت معاها
Future<String> askWhere({bool share = false}) async {
  try {
    return hasGps ? await wherePhone.invokeMethod<String>('ask', {'share': share}) ?? 'no' : 'no';
  } on PlatformException {
    return 'no';
  }
}

Future<void> openPhoneSettings(bool location) => wherePhone.invokeMethod('settings', {'location': location});

/// مرة واحدة دلوقتي، من غير ما نسأل على الإذن لو مش موجود. null لو مفيش إذن أو مفيش إشارة
Future<({double lat, double lng, int acc})?> whereNow({bool ask = false}) async {
  if (!hasGps) return null;
  try {
    if (ask && await askWhere() != 'yes') return null;
    final m = await wherePhone.invokeMapMethod<String, dynamic>('now');
    return m == null ? null : (lat: (m['lat'] as num).toDouble(), lng: (m['lng'] as num).toDouble(), acc: (m['acc'] as num).round());
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

Future<void> stopWhere() async {
  whereTrouble.value = false;
  if (hasGps) await wherePhone.invokeMethod('stop');
}

/// خرج من حسابه: الموبايل ده مايبعتش حاجة تاني
Future<void> forgetWhere(SharedPreferences prefs) async {
  if (prefs.getBool(_here) != true) return;
  for (final k in const [_here, _aliveAt, _toldAt]) {
    await prefs.remove(k);
  }
  await stopWhere();
}

/// الخدمة ماشية على كلام السيرفر: شغالة طول ما المشاركة مفتوحة، وبتقف أول ما تتقفل من أي مكان
class WhereKeeper {
  WhereKeeper(this.s);
  final Store s;
  String _last = '';

  Future<void> sync({bool again = false}) async {
    if (!hasGps || s.token == null || s.state == null) return;
    final on = s.isKid && s.map('track')['${s.myId}'] != null && sharesHere(s);
    final names = s.parents.map((p) => p['name']).join(' و');
    final key = '$on|${s.token}|${s.base}|$names';
    if (key == _last && !again) return;
    _last = key;
    try {
      if (on) {
        final ok = await wherePhone.invokeMethod<bool>('start', {'base': s.base, 'token': s.token, 'names': names});
        whereTrouble.value = false;
        if (ok == false) {
          // داس «وقّف» في الإشعار والنت كان مقطوع: السيرفر لسه ماعرفش، فنقوله دلوقتي
          await s.act('share_set', {'on': false});
        } else {
          await s.prefs.setInt(_aliveAt, _seconds(DateTime.now()));
        }
      } else if (sharesHere(s) && s.map('track')['${s.myId}'] == null) {
        await s.prefs.setBool(_here, false);
        await stopWhere();
      }
    } on PlatformException {
      whereTrouble.value = on; // الإذن اتسحب من إعدادات الموبايل: الرئيسية بتقوله، ونجرب تاني لما يرجع
    } on ApiException {
      _last = '';
    }
  }
}

Future<void> shareFromHere(Store s, bool on) => s.prefs.setBool(_here, on);
