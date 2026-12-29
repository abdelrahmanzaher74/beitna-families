package com.beitna.families

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * بتبعت مكان الابن أو البنت لأهله، بعد ما هو نفسه يشغّلها من صفحة «مكاني».
 *
 * - إشعار ثابت طول ما هي شغالة، وفيه «وقّف».
 * - بتقوم والتطبيق مفتوح بس، فمش محتاجة إذن المكان في الخلفية.
 * - السيرفر هو صاحب القرار: لو رد on=false (المشاركة اتقفلت) أو 401 (خرج من حسابه) بتقفل نفسها.
 */
class WhereService : Service(), LocationListener {
    private val main = Handler(Looper.getMainLooper())
    private val net = Executors.newSingleThreadExecutor()
    private lateinit var manager: LocationManager
    private var listening = false

    /** آخر مكان وصل السيرفر فعلًا، وآخر مرة شغّلنا فيها الـGPS عشان الدقة كانت وحشة */
    @Volatile private var sent: Location? = null
    @Volatile private var sentAt = 0L
    private var sharpAt = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val conf = prefs(this)
        if (intent?.action == STOP) {
            stopByHand(conf)
            return START_NOT_STICKY
        }
        try {
            // قبل أي حاجة: أندرويد بيوقّع التطبيق لو الخدمة قامت وقفلت من غير الإشعار
            val note = note(this, conf.getString("names", "").orEmpty())
            if (Build.VERSION.SDK_INT >= 29) startForeground(NOTE, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION) else startForeground(NOTE, note)
            if (conf.getString("token", null) == null) {
                quiet()
                stopSelf()
                return START_NOT_STICKY
            }
            listen(restarted = intent == null)
        } catch (e: RuntimeException) {
            // أندرويد قفل الخدمة ورجّعها والتطبيق مقفول، أو الإذن اتسحب: مش مسموح نكمّل من هنا
            giveUp()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    @SuppressLint("MissingPermission")
    private fun listen(restarted: Boolean) {
        if (!allowed(this)) throw SecurityException("location")
        if (listening) {
            // الخدمة شغالة أصلًا والتطبيق اتفتح: نقطة جديدة على طول
            sharpen(force = true)
            return
        }
        manager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        listening = true
        if (Build.VERSION.SDK_INT >= 31 && manager.hasProvider(LocationManager.FUSED_PROVIDER)) {
            val every = LocationRequest.Builder(EVERY).setMinUpdateIntervalMillis(EVERY / 2).setQuality(LocationRequest.QUALITY_BALANCED_POWER_ACCURACY).build()
            manager.requestLocationUpdates(LocationManager.FUSED_PROVIDER, every, mainExecutor, this)
        } else {
            for (p in listOf(LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER)) {
                if (p in manager.allProviders) manager.requestLocationUpdates(p, EVERY, 0f, this, Looper.getMainLooper())
            }
        }
        // لو أندرويد هو اللي رجّع الخدمة، ساعات بيسيبها شغالة من غير ما يدّيها المكان. إشعار «مكانك ظاهر» وقتها يبقى كدب
        sharpen(force = true) { if (restarted) giveUp() }
    }

    private fun giveUp() {
        remind(this)
        quiet()
        stopSelf()
    }

    /** نقطة واحدة بالـGPS: أول ما نشتغل، ولما الدقة ماتكفيش نعرف هو جوه النطاق ولا برا */
    private fun sharpen(force: Boolean = false, missed: () -> Unit = {}) {
        val now = System.currentTimeMillis()
        if (!force && now - sharpAt < SHARP_EVERY) return
        sharpAt = now
        whereNow(this) { if (it == null) missed() else consider(it) }
    }

    override fun onLocationChanged(location: Location) {
        if (location.accuracy > ROUGH) sharpen()
        consider(location)
    }

    // في أندرويد القديم الدوال دي لازم تتكتب، وإلا التطبيق بيقع لما المكان يتقفل
    override fun onProviderEnabled(provider: String) = Unit
    override fun onProviderDisabled(provider: String) = Unit

    @Deprecated("أندرويد 9 وأقدم")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit

    /** نبعت لو اتحرك، أو عدى وقت، أو الدقة بقت أحسن بكتير */
    private fun consider(l: Location) {
        if (!listening) return // نقطة كانت في السكة والخدمة وقفت
        mark(true)
        val last = sent
        val due = System.currentTimeMillis() - sentAt >= REPEAT
        val better = last != null && l.accuracy < last.accuracy / 2 && last.accuracy > ROUGH
        if (last == null || due || better || l.distanceTo(last) >= MOVED) send(l)
    }

    private fun send(l: Location) {
        val conf = prefs(this)
        val token = conf.getString("token", null) ?: return
        val base = conf.getString("base", null) ?: return
        val body = JSONObject().put("lat", l.latitude).put("lng", l.longitude).put("acc", l.accuracy.toInt()).put("at", l.time / 1000)
        battery()?.let { body.put("battery", it) }
        val awake = (getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "beitna:where")
        awake.acquire(40_000)
        net.execute {
            try {
                val (code, answer) = post(base, "location", token, body)
                if (code == 401 || (code == 200 && !answer.optBoolean("on", true))) {
                    main.post { finish() }
                } else if (code == 200) {
                    sent = l
                    sentAt = System.currentTimeMillis()
                }
            } catch (_: Exception) {
                // مفيش نت: النقطة الجاية بتتبعت لأن آخر مكان وصل لسه زي ما هو
            } finally {
                if (awake.isHeld) awake.release()
            }
        }
    }

    /** التطبيق بيقراها كـ where_at في lib/locate.dart: لو بقالها كتير يبقى الموبايل قفل الخدمة من ورانا، ولو مش موجودة يبقى صاحبها هو اللي قفلها */
    private fun mark(alive: Boolean) {
        val e = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).edit()
        (if (alive) e.putLong("flutter.where_at", System.currentTimeMillis() / 1000) else e.remove("flutter.where_at")).apply()
    }

    private fun battery(): Int? {
        val n = (getSystemService(Context.BATTERY_SERVICE) as BatteryManager).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        return if (n in 0..100) n else null
    }

    /** «وقّف» من الإشعار: الخدمة بتقف فورًا حتى من غير نت، والسيرفر بيعرف دلوقتي أو أول ما التطبيق يتفتح */
    private fun stopByHand(conf: SharedPreferences) {
        val token = conf.getString("token", null)
        val base = conf.getString("base", null)
        conf.edit().putBoolean("stopped", true).remove("token").apply()
        mark(false)
        quiet()
        if (token == null || base == null) {
            stopSelf()
            return
        }
        net.execute {
            try {
                if (post(base, "share_set", token, JSONObject().put("on", false)).first == 200) conf.edit().remove("stopped").apply()
            } catch (_: Exception) {
            }
            main.post { stopSelf() }
        }
    }

    private fun quiet() {
        if (listening) manager.removeUpdates(this)
        listening = false
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    private fun finish() {
        prefs(this).edit().clear().apply()
        mark(false)
        quiet()
        stopSelf()
    }

    override fun onDestroy() {
        if (listening) manager.removeUpdates(this)
        listening = false
        net.shutdown()
        super.onDestroy()
    }

    companion object {
        const val STOP = "stop"
        private const val CHANNEL = "where"
        private const val NOTE = 900_001
        private const val EVERY = 120_000L
        private const val REPEAT = 10 * 60_000L
        private const val SHARP_EVERY = 10 * 60_000L
        private const val MOVED = 50f
        private const val ROUGH = 120f

        fun prefs(c: Context): SharedPreferences = c.getSharedPreferences("where", Context.MODE_PRIVATE)

        fun has(c: Context, permission: String) = c.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
        fun allowed(c: Context) = has(c, Manifest.permission.ACCESS_FINE_LOCATION) || has(c, Manifest.permission.ACCESS_COARSE_LOCATION)

        fun start(c: Context) {
            val i = Intent(c, WhereService::class.java)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        }

        fun stop(c: Context) {
            prefs(c).edit().clear().apply()
            c.stopService(Intent(c, WhereService::class.java))
        }

        /** مرة واحدة، بأحسن دقة الموبايل يقدر عليها، وبتستنى 20 ثانية بالكتير */
        @SuppressLint("MissingPermission")
        fun whereNow(c: Context, done: (Location?) -> Unit) {
            if (!allowed(c)) return done(null)
            val m = c.getSystemService(Context.LOCATION_SERVICE) as LocationManager
            val on = m.getProviders(true)
            val wanted = when {
                Build.VERSION.SDK_INT >= 31 && LocationManager.FUSED_PROVIDER in on -> listOf(LocationManager.FUSED_PROVIDER)
                else -> listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER).filter { it in on && (it != LocationManager.GPS_PROVIDER || has(c, Manifest.permission.ACCESS_FINE_LOCATION)) }
            }
            if (wanted.isEmpty()) return done(null)
            val main = Handler(Looper.getMainLooper())
            val cancel = CancellationSignal()
            var best: Location? = null
            var left = wanted.size
            var over = false
            var old: LocationListener? = null
            fun end() {
                if (over) return
                over = true
                cancel.cancel()
                old?.let(m::removeUpdates)
                done(best)
            }
            fun got(l: Location?) {
                if (over) return
                val b = best
                if (l != null && (b == null || l.accuracy < b.accuracy)) best = l
                if (--left <= 0 || (l != null && l.accuracy <= 40)) end()
            }
            // لو الوقت خلص: آخر مكان معروف من ربع ساعة أحسن من لا حاجة
            main.postDelayed({
                if (!over && best == null) {
                    best = wanted.mapNotNull(m::getLastKnownLocation).filter { System.currentTimeMillis() - it.time < 15 * 60_000 }.minByOrNull { it.accuracy }
                }
                end()
            }, 20_000)
            if (Build.VERSION.SDK_INT >= 31) {
                val sharp = LocationRequest.Builder(0).setQuality(LocationRequest.QUALITY_HIGH_ACCURACY).setDurationMillis(20_000).build()
                for (p in wanted) m.getCurrentLocation(p, sharp, cancel, c.mainExecutor) { got(it) }
            } else {
                val l = object : LocationListener {
                    override fun onLocationChanged(location: Location) = got(location)
                    override fun onProviderEnabled(provider: String) = Unit
                    override fun onProviderDisabled(provider: String) = Unit

                    @Deprecated("أندرويد 9 وأقدم")
                    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
                }
                old = l
                for (p in wanted) m.requestLocationUpdates(p, 0L, 0f, l, Looper.getMainLooper())
            }
        }

        private fun post(base: String, action: String, token: String, body: JSONObject): Pair<Int, JSONObject> {
            val web = URL("$base/api/$action").openConnection() as HttpURLConnection
            try {
                web.requestMethod = "POST"
                web.connectTimeout = 15_000
                web.readTimeout = 15_000
                web.doOutput = true
                web.setRequestProperty("Content-Type", "application/json")
                web.setRequestProperty("Authorization", "Bearer $token")
                web.outputStream.use { it.write(body.toString().toByteArray()) }
                val code = web.responseCode
                val text = (if (code < 400) web.inputStream else web.errorStream)?.bufferedReader()?.use { it.readText() }.orEmpty()
                return code to (runCatching { JSONObject(text) }.getOrNull() ?: JSONObject())
            } finally {
                web.disconnect()
            }
        }

        private fun builder(c: Context): Notification.Builder {
            val open = PendingIntent.getActivity(
                c, 0, Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val b = if (Build.VERSION.SDK_INT >= 26) {
                val channel = NotificationChannel(CHANNEL, "مشاركة المكان", NotificationManager.IMPORTANCE_LOW)
                (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(channel)
                Notification.Builder(c, CHANNEL)
            } else {
                @Suppress("DEPRECATION") Notification.Builder(c)
            }
            return b.setSmallIcon(R.drawable.ic_notify).setContentIntent(open).setShowWhen(false)
        }

        private fun note(c: Context, names: String): Notification {
            val stop = PendingIntent.getService(c, 1, Intent(c, WhereService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val b = builder(c)
                .setContentTitle(if (names.isEmpty()) "مكانك ظاهر لأهلك" else "مكانك ظاهر لـ$names")
                .setContentText("دوس عشان تشوف مين بيشوفه وإيه اللي بيتحفظ")
                .setOngoing(true)
                .addAction(Notification.Action.Builder(null, "وقّف", stop).build())
            // من غيرها أندرويد 12 بيأخّر ظهور الإشعار 10 ثواني
            if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            return b.build()
        }

        /** الموبايل اتقفل واتفتح، أو أندرويد وقّف الخدمة: لازم صاحبها يفتح التطبيق عشان ترجع */
        fun remind(c: Context) {
            val conf = prefs(c)
            if (conf.getString("token", null) == null) return
            val names = conf.getString("names", "").orEmpty()
            val n = builder(c).setContentTitle("مشاركة مكانك واقفة").setContentText("افتح بيتنا عشان مكانك يرجع يظهر${if (names.isEmpty()) "" else " لـ$names"}").setAutoCancel(true).build()
            (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTE + 1, n)
        }

        fun forgetReminder(c: Context) = (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTE + 1)
    }
}
