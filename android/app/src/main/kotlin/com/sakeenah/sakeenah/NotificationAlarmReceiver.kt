package com.sakeenah.sakeenah

import android.app.NotificationManager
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
        val alert = intent.getStringExtra("alert")

        val enabled = when (kind) {
            AlarmScheduler.KIND_QIYAM -> prefs.getBoolean("flutter.qiyam_reminder_enabled", false)
            AlarmScheduler.KIND_FASTING -> prefs.getBoolean("flutter.fasting_reminder_enabled", false)
            AlarmScheduler.KIND_SUHOOR ->
                prefs.getBoolean("flutter.ramadan_mode_enabled", true) &&
                    prefs.getBoolean("flutter.ramadan_suhoor_reminder_enabled", false)
            // Prayer alerts, the reminders before them, and "open the app".
            else -> prefs.getBoolean("flutter.prayer_notifications_enabled", true)
        }
        if (!enabled) return

        val isPrayer = kind == AlarmScheduler.KIND_PRAYER
        if (isPrayer) {
            // "Adhan in 10 minutes" is out of date once the adhan comes.
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)
                ?.cancel(notifyId + AlarmScheduler.PRE_PRAYER_NOTIFY_OFFSET)
        }

        if (isPrayer && alert == AlarmScheduler.ALERT_ADHAN) {
            val started = AdhanPlaybackService.start(
                context = context,
                title = title,
                body = body,
                notifyId = notifyId,
                soundAsset = intent.getStringExtra("soundAsset"),
                soundFile = intent.getStringExtra("soundFile")
            )
            if (started) return
            // On silent, in a call, under Do Not Disturb, or Android refused
            // to start the playback: a plain notification instead.
            AlarmScheduler.showNotification(
                context = context,
                title = title,
                body = body,
                id = notifyId,
                isPrayerAlarm = true,
                alert = AlarmScheduler.alertWhenAdhanCannotPlay(context)
            )
            return
        }

        AlarmScheduler.showNotification(
            context = context,
            title = title,
            body = body,
            id = notifyId,
            isPrayerAlarm = isPrayer,
            alert = if (isPrayer) alert else null
        )
    }
}
