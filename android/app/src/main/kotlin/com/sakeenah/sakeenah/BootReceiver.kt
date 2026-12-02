package com.sakeenah.sakeenah

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val enabled = prefs.getBoolean("flutter.system_notifications_enabled", true) &&
                (prefs.getBoolean("flutter.prayer_notifications_enabled", true) ||
                    prefs.getBoolean("flutter.qiyam_reminder_enabled", false) ||
                    prefs.getBoolean("flutter.fasting_reminder_enabled", false))
            if (enabled) {
                AlarmScheduler.rescheduleStoredAlarms(context)
            }
        }
    }
}
