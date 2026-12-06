package com.sakeenah.sakeenah

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class NotificationAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", 400)
        AlarmScheduler.forgetAlarm(context, id)

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val systemEnabled = prefs.getBoolean("flutter.system_notifications_enabled", true)
        if (!systemEnabled) return

        val title = intent.getStringExtra("title") ?: "سَكِينة"
        val body = intent.getStringExtra("body") ?: ""
        val notifyId = intent.getIntExtra("notifyId", id)
        val kind = intent.getStringExtra("kind") ?: AlarmScheduler.inferKind(id)

        val enabled = when (kind) {
            AlarmScheduler.KIND_QIYAM -> prefs.getBoolean("flutter.qiyam_reminder_enabled", false)
            AlarmScheduler.KIND_FASTING -> prefs.getBoolean("flutter.fasting_reminder_enabled", false)
            AlarmScheduler.KIND_SUHOOR ->
                prefs.getBoolean("flutter.ramadan_mode_enabled", true) &&
                    prefs.getBoolean("flutter.ramadan_suhoor_reminder_enabled", false)
            else -> prefs.getBoolean("flutter.prayer_notifications_enabled", true)
        }
        if (!enabled) return

        AlarmScheduler.showNotification(
            context = context,
            title = title,
            body = body,
            id = notifyId,
            isPrayerAlarm = kind == AlarmScheduler.KIND_PRAYER
        )
    }
}
