package com.sakeenah.sakeenah

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class NotificationAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val systemEnabled = prefs.getBoolean("flutter.system_notifications_enabled", true)
        if (!systemEnabled) return

        val title = intent.getStringExtra("title") ?: "سَكِينة"
        val body = intent.getStringExtra("body") ?: ""
        val id = intent.getIntExtra("id", 400)

        val enabled = when (id) {
            407 -> prefs.getBoolean("flutter.qiyam_reminder_enabled", false)
            408 -> prefs.getBoolean("flutter.fasting_reminder_enabled", false)
            else -> prefs.getBoolean("flutter.prayer_notifications_enabled", true)
        }
        if (!enabled) return

        AlarmScheduler.showNotification(
            context = context,
            title = title,
            body = body,
            id = id,
            isPrayerAlarm = id in 400..406
        )
    }
}
