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
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            // Sent when the user grants "Alarms & reminders": re-register the
            // stored alarms so they fire at the exact minute from now on.
            action == ACTION_EXACT_ALARM_PERMISSION_CHANGED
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

    companion object {
        const val ACTION_EXACT_ALARM_PERMISSION_CHANGED =
            "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED"
    }
}
