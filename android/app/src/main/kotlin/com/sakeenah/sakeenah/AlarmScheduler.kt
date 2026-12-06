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

    const val KIND_PRAYER = "prayer"
    const val KIND_QIYAM = "qiyam"
    const val KIND_FASTING = "fasting"
    const val KIND_REFRESH = "refresh"
    const val KIND_SUHOOR = "suhoor"

    /** Fixed ids used by app versions before 3.2; cancelled on every replace. */
    private val LEGACY_IDS = 400..408

    data class StoredAlarm(
        val id: Int,
        val notifyId: Int,
        val title: String,
        val body: String,
        val triggerAtMs: Long,
        val kind: String
    ) {
        fun toJson(): JSONObject = JSONObject().apply {
            put("id", id)
            put("notifyId", notifyId)
            put("title", title)
            put("body", body)
            put("triggerAtMs", triggerAtMs)
            put("kind", kind)
        }

        companion object {
            fun fromJson(obj: JSONObject): StoredAlarm {
                val id = obj.optInt("id", 400)
                return StoredAlarm(
                    id = id,
                    notifyId = obj.optInt("notifyId", id),
                    title = obj.optString("title", "سَكِينة"),
                    body = obj.optString("body", ""),
                    triggerAtMs = obj.optLong("triggerAtMs", 0L),
                    kind = obj.optString("kind", "").ifEmpty { inferKind(id) }
                )
            }

            fun fromMap(map: Map<*, *>): StoredAlarm? {
                val id = (map["id"] as? Number)?.toInt() ?: return null
                val triggerAtMs = (map["triggerAtMs"] as? Number)?.toLong() ?: return null
                return StoredAlarm(
                    id = id,
                    notifyId = (map["notifyId"] as? Number)?.toInt() ?: id,
                    title = map["title"] as? String ?: "سَكِينة",
                    body = map["body"] as? String ?: "",
                    triggerAtMs = triggerAtMs,
                    kind = (map["kind"] as? String).orEmpty().ifEmpty { inferKind(id) }
                )
            }
        }
    }

    /** Kind for alarms scheduled by older versions, which only had fixed ids. */
    fun inferKind(id: Int): String = when (id) {
        407 -> KIND_QIYAM
        408 -> KIND_FASTING
        else -> KIND_PRAYER
    }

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

    /** Permission granted and notifications not switched off for the whole app. */
    fun notificationsAllowed(context: Context): Boolean {
        if (!hasNotificationPermission(context)) return false
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return true
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            manager.areNotificationsEnabled()
        } else {
            true
        }
    }

    fun canScheduleExact(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return alarmManager.canScheduleExactAlarms()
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
            PendingIntent.getActivity(context, id, launchIntent, updateFlags())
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

    /** Schedules a single alarm (kept for the older one-by-one channel method). */
    @Synchronized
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
        val alarm = StoredAlarm(id, id, title, body, triggerAtMs, inferKind(id))
        val ok = setAlarm(context, alarmManager, alarm)
        if (ok && persist) {
            val others = loadStoredAlarms(context).filter { it.id != id }
            writeStoredAlarms(context, others + alarm)
        }
        return ok
    }

    /**
     * Cancels every alarm this app scheduled (including the fixed ids used by
     * older versions) and schedules [alarms] instead. Returns how many were set.
     */
    @Synchronized
    fun replaceAll(context: Context, alarms: List<StoredAlarm>): Int {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return 0

        val previousIds = loadStoredAlarms(context).map { it.id }.toMutableSet()
        previousIds.addAll(LEGACY_IDS)
        val newIds = alarms.map { it.id }.toSet()
        for (id in previousIds) {
            // Alarms that are about to be set again are replaced in place.
            if (id !in newIds) cancelPendingAlarm(context, alarmManager, id)
        }

        val now = System.currentTimeMillis()
        val kept = ArrayList<StoredAlarm>(alarms.size)
        for (alarm in alarms) {
            if (alarm.triggerAtMs <= now) {
                cancelPendingAlarm(context, alarmManager, alarm.id)
                continue
            }
            if (setAlarm(context, alarmManager, alarm)) {
                kept.add(alarm)
            }
        }
        writeStoredAlarms(context, kept)
        return kept.size
    }

    @Synchronized
    fun cancelAlarm(context: Context, id: Int): Boolean {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        cancelPendingAlarm(context, alarmManager, id)
        forgetAlarm(context, id)
        return true
    }

    /** Re-registers stored future alarms, e.g. after a reboot or permission change. */
    @Synchronized
    fun rescheduleStoredAlarms(context: Context) {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val now = System.currentTimeMillis()
        val kept = ArrayList<StoredAlarm>()
        for (alarm in loadStoredAlarms(context)) {
            if (alarm.triggerAtMs <= now) continue
            if (setAlarm(context, alarmManager, alarm)) {
                kept.add(alarm)
            }
        }
        writeStoredAlarms(context, kept)
    }

    /** Drops an alarm from the stored list once it has fired. */
    @Synchronized
    fun forgetAlarm(context: Context, id: Int) {
        val remaining = loadStoredAlarms(context).filter { it.id != id }
        writeStoredAlarms(context, remaining)
    }

    private fun updateFlags(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
    }

    private fun buildIntent(context: Context, alarm: StoredAlarm): Intent {
        return Intent(context, NotificationAlarmReceiver::class.java).apply {
            putExtra("id", alarm.id)
            putExtra("notifyId", alarm.notifyId)
            putExtra("title", alarm.title)
            putExtra("body", alarm.body)
            putExtra("kind", alarm.kind)
        }
    }

    private fun setAlarm(
        context: Context,
        alarmManager: AlarmManager,
        alarm: StoredAlarm
    ): Boolean {
        val pendingIntent =
            PendingIntent.getBroadcast(context, alarm.id, buildIntent(context, alarm), updateFlags())
        val t = alarm.triggerAtMs
        return try {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    !alarmManager.canScheduleExactAlarms() ->
                    // Without "Alarms & reminders" Android may delay this by minutes.
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, pendingIntent)
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                    alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, pendingIntent)
                else ->
                    alarmManager.setExact(AlarmManager.RTC_WAKEUP, t, pendingIntent)
            }
            true
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, pendingIntent)
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, t, pendingIntent)
                }
                true
            } catch (_: Exception) {
                false
            }
        } catch (_: Exception) {
            // e.g. the per-app alarm limit was reached.
            false
        }
    }

    private fun cancelPendingAlarm(context: Context, alarmManager: AlarmManager, id: Int) {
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
    }

    private fun loadStoredAlarms(context: Context): List<StoredAlarm> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_ALARMS_JSON, null) ?: return emptyList()
        val out = ArrayList<StoredAlarm>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                out.add(StoredAlarm.fromJson(obj))
            }
        } catch (_: Exception) {}
        return out
    }

    private fun writeStoredAlarms(context: Context, alarms: List<StoredAlarm>) {
        val arr = JSONArray()
        for (alarm in alarms) arr.put(alarm.toJson())
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_ALARMS_JSON, arr.toString())
            .apply()
    }
}
