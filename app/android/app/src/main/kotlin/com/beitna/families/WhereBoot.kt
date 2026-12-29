package com.beitna.families

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** بعد ما الموبايل يتفتح أو التطبيق يتحدّث: أندرويد مابيسمحش بتشغيل المكان من غير ما حد يفتح التطبيق، فبنفكّره */
class WhereBoot : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) WhereService.remind(context)
    }
}
