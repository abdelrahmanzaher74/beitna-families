package com.beitna.families

import android.Manifest
import android.content.Context
import android.content.Intent
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var asking: MethodChannel.Result? = null
    private var askedAt = 0L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // الناحية التانية في lib/locate.dart
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "beitna/where").setMethodCallHandler { call, result ->
            when (call.method) {
                "ask" -> ask(call.argument<Boolean>("share") == true, result)
                "now" -> WhereService.whereNow(this) { l -> result.success(l?.let { mapOf("lat" to it.latitude, "lng" to it.longitude, "acc" to it.accuracy.toDouble()) }) }
                "start" -> start(call, result)
                "stop" -> {
                    WhereService.stop(this)
                    WhereService.forgetReminder(this)
                    result.success(null)
                }
                "settings" -> {
                    startActivity(
                        if (call.argument<Boolean>("location") == true) Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                        else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val conf = WhereService.prefs(this)
        WhereService.forgetReminder(this)
        // داس «وقّف» والنت كان مقطوع: false معناها «قول للسيرفر». العلامة بتفضل لحد ما السيرفر يعرف ويتنادى stop
        if (conf.getBoolean("stopped", false)) return result.success(false)
        if (!WhereService.allowed(this)) return result.error("denied", null, null)
        conf.edit().putString("base", call.argument("base")).putString("token", call.argument("token")).putString("names", call.argument("names")).apply()
        try {
            WhereService.start(this)
            result.success(true)
        } catch (e: RuntimeException) {
            result.error("denied", e.message, null)
        }
    }

    private fun locationOn(): Boolean {
        val m = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return if (Build.VERSION.SDK_INT >= 28) m.isLocationEnabled else m.getProviders(true).any { it != LocationManager.PASSIVE_PROVIDER }
    }

    /** share: المشاركة ليها إشعار ثابت، فبنسأل على إذن الإشعارات معاها. ولو رفضه تكمّل عادي */
    private fun ask(share: Boolean, result: MethodChannel.Result) {
        if (!locationOn()) return result.success("off")
        if (asking != null) return result.success("no")
        val need = mutableListOf<String>()
        if (!WhereService.has(this, Manifest.permission.ACCESS_FINE_LOCATION)) {
            need += Manifest.permission.ACCESS_FINE_LOCATION
            need += Manifest.permission.ACCESS_COARSE_LOCATION
        }
        if (share && Build.VERSION.SDK_INT >= 33 && !WhereService.has(this, Manifest.permission.POST_NOTIFICATIONS)) need += Manifest.permission.POST_NOTIFICATIONS
        if (need.isEmpty()) return result.success("yes")
        asking = result
        askedAt = SystemClock.elapsedRealtime()
        requestPermissions(need.toTypedArray(), ASK)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != ASK) return
        val answer = when {
            WhereService.has(this, Manifest.permission.ACCESS_FINE_LOCATION) -> "yes"
            WhereService.has(this, Manifest.permission.ACCESS_COARSE_LOCATION) -> "rough"
            // الرد جه من غير ما الرسالة تظهر أصلًا: الموبايل بطّل يسأل، والحل من الإعدادات بس
            SystemClock.elapsedRealtime() - askedAt < 500 && !shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION) -> "blocked"
            else -> "no"
        }
        asking?.success(answer)
        asking = null
    }

    companion object {
        private const val ASK = 7401
    }
}
