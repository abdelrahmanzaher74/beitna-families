import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'notifs.dart';
import 'store.dart';

/// رسالة Firebase مفيهاش كلام: بتصحّي الموبايل بس، والجديد بييجي من سيرفرنا زي ما بيحصل كل ربع ساعة.
@pragma('vm:entry-point')
Future<void> _woken(RemoteMessage _) => fetchInBackground();

/// نسخة من غير google-services.json بتكمل من غير تنبيه فوري، وبتسأل كل ربع ساعة.
Future<void> setupPush(Store s) async {
  if (kIsWeb) return;
  try {
    await Firebase.initializeApp();
  } catch (_) {
    return;
  }
  final google = FirebaseMessaging.instance;
  final teller = PhoneTeller(s, address: google.getToken, forget: google.deleteToken);
  FirebaseMessaging.onBackgroundMessage(_woken);
  FirebaseMessaging.onMessage.listen((_) => s.refresh());
  google.onTokenRefresh.listen((_) => teller.again());
  s.addListener(teller.tell);
  await teller.tell();
}

/// بيقول لسيرفرنا عنوان الموبايل ده عند Google: مرة مع كل فتح للتطبيق، وتاني لو الدخول أو العنوان اتغير.
class PhoneTeller {
  PhoneTeller(this.s, {required this.address, required this.forget, this.now = DateTime.now});
  final Store s;
  final Future<String?> Function() address;
  final Future<void> Function() forget;
  final DateTime Function() now;
  String? _told;
  bool _busy = false;
  DateTime? _rest;

  Future<void> again() {
    _told = null;
    return tell();
  }

  Future<void> tell() async {
    final t = s.token;
    if (_busy || t == _told || (t != null && (s.state == null || (_rest?.isAfter(now()) ?? false)))) return;
    _busy = true;
    try {
      if (t == null) {
        _told = null;
        await forget();
      } else {
        final phone = await address();
        if (phone != null) await apiCall(s.base!, 'push_token', token: t, body: {'token': phone});
        _told = t;
      }
    } catch (_) {
      // موبايل من غير خدمات Google، أو النت قاطع
      _rest = now().add(const Duration(minutes: 5));
    } finally {
      _busy = false;
    }
    if (s.token != t) await tell(); // خرج أو غيّر الباسورد وإحنا بنسأل
  }
}
