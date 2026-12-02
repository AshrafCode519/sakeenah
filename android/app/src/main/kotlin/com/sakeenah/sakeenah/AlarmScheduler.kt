package com.sakeenah.sakeenah

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

object AlarmScheduler {
    private const val PREFS_NAME = "sakeenah_alarms_prefs"
    private const val KEY_ALARMS_JSON = "scheduled_alarms_v1"

    const val GENERAL_CHANNEL_ID = "sakeenah_system_notifications"
    const val PRAYER_CHANNEL_ID = "sakeenah_prayer_alarms_v2"

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return

        if (manager.getNotificationChannel(GENERAL_CHANNEL_ID) == null) {
            val general = NotificationChannel(
                GENERAL_CHANNEL_ID,
                "إشعارات سَكِينة والأذكار والمواقيت",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "تنبيهات الأذكار الدورية وإشعارات النظام"
            }
            manager.createNotificationChannel(general)
        }

        if (manager.getNotificationChannel(PRAYER_CHANNEL_ID) == null) {
            val chimeUri = Uri.parse(
                "${ContentResolver.SCHEME_ANDROID_RESOURCE}://${context.packageName}/${R.raw.prayer_chime}"
            )
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val prayerChannel = NotificationChannel(
                PRAYER_CHANNEL_ID,
                "تنبيهات الأذان ومواقيت الصلاة",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "تنبيه دخول أوقات الصلاة مع صوت الأذان والتنبيه"
                setSound(chimeUri, attrs)
                enableVibration(true)
            }
            manager.createNotificationChannel(prayerChannel)
        }
    }

    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    fun showNotification(
        context: Context,
        title: String,
        body: String,
        id: Int,
        isPrayerAlarm: Boolean = false
    ): Boolean {
        if (!hasNotificationPermission(context)) return false
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return false

        ensureChannels(context)

        val flutterPrefs =
            context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val athanSoundEnabled = flutterPrefs.getBoolean("flutter.athan_sound_enabled", true)
        val channelId = if (isPrayerAlarm && athanSoundEnabled) {
            PRAYER_CHANNEL_ID
        } else {
            GENERAL_CHANNEL_ID
        }

        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val contentPendingIntent = if (launchIntent != null) {
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            PendingIntent.getActivity(context, id, launchIntent, flags)
        } else {
            null
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        builder
            .setSmallIcon(R.drawable.ic_stat_sakeenah)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)

        if (contentPendingIntent != null) {
            builder.setContentIntent(contentPendingIntent)
        }

        return try {
            manager.notify(id, builder.build())
            true
        } catch (_: SecurityException) {
            false
        }
    }

    fun scheduleAlarm(
        context: Context,
        id: Int,
        title: String,
        body: String,
        triggerAtMs: Long,
        persist: Boolean = true
    ): Boolean {
        if (triggerAtMs <= System.currentTimeMillis()) return false
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false

        val intent = Intent(context, NotificationAlarmReceiver::class.java).apply {
            putExtra("title", title)
            putExtra("body", body)
            putExtra("id", id)
        }

        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getBroadcast(context, id, intent, flags)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (alarmManager.canScheduleExactAlarms()) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMs,
                        pendingIntent
                    )
                } else {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMs,
                        pendingIntent
                    )
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMs,
                    pendingIntent
                )
            } else {
                alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
            }
        } catch (_: SecurityException) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMs,
                    pendingIntent
                )
            } else {
                alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
            }
        }

        if (persist) {
            saveStoredAlarm(context, id, title, body, triggerAtMs)
        }
        return true
    }

    fun cancelAlarm(context: Context, id: Int): Boolean {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        val intent = Intent(context, NotificationAlarmReceiver::class.java)
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_NO_CREATE
        }
        val existing = PendingIntent.getBroadcast(context, id, intent, flags)
        if (existing != null) {
            alarmManager.cancel(existing)
            existing.cancel()
        }
        removeStoredAlarm(context, id)
        return true
    }

    fun rescheduleStoredAlarms(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_ALARMS_JSON, null) ?: return
        val now = System.currentTimeMillis()
        val kept = JSONArray()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val triggerAtMs = obj.optLong("triggerAtMs", 0L)
                if (triggerAtMs <= now) continue
                val id = obj.optInt("id", 400)
                val title = obj.optString("title", "سَكِينة")
                val body = obj.optString("body", "")
                if (scheduleAlarm(context, id, title, body, triggerAtMs, persist = false)) {
                    kept.put(obj)
                }
            }
        } catch (_: Exception) {}
        prefs.edit().putString(KEY_ALARMS_JSON, kept.toString()).apply()
    }

    private fun saveStoredAlarm(
        context: Context,
        id: Int,
        title: String,
        body: String,
        triggerAtMs: Long
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        val next = JSONArray()
        try {
            val raw = prefs.getString(KEY_ALARMS_JSON, null)
            if (raw != null) {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    if (obj.optInt("id") == id) continue
                    if (obj.optLong("triggerAtMs", 0L) > now) {
                        next.put(obj)
                    }
                }
            }
        } catch (_: Exception) {}

        val entry = JSONObject().apply {
            put("id", id)
            put("title", title)
            put("body", body)
            put("triggerAtMs", triggerAtMs)
        }
        next.put(entry)
        prefs.edit().putString(KEY_ALARMS_JSON, next.toString()).apply()
    }

    private fun removeStoredAlarm(context: Context, id: Int) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_ALARMS_JSON, null) ?: return
        val next = JSONArray()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                if (obj.optInt("id") != id) {
                    next.put(obj)
                }
            }
        } catch (_: Exception) {}
        prefs.edit().putString(KEY_ALARMS_JSON, next.toString()).apply()
    }
}
