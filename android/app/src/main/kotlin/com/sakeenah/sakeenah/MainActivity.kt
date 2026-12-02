package com.sakeenah.sakeenah

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val updaterChannelName = "com.sakeenah.sakeenah/updater"
    private val notificationsChannelName = "com.sakeenah.sakeenah/notifications"
    private val notificationChannelId = "sakeenah_system_notifications"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "openUrl") {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notificationsChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermission" -> {
                        result.success(ensureNotificationPermission())
                    }
                    "showNotification" -> {
                        val title = call.argument<String>("title") ?: "سَكِينة"
                        val body = call.argument<String>("body") ?: ""
                        val id = call.argument<Int>("id") ?: 100
                        result.success(showSystemNotification(title, body, id))
                    }
                    "scheduleNotification" -> {
                        val title = call.argument<String>("title") ?: "سَكِينة"
                        val body = call.argument<String>("body") ?: ""
                        val id = call.argument<Int>("id") ?: 300
                        val triggerAtMs = call.argument<Number>("triggerAtMs")?.toLong() ?: 0L
                        result.success(scheduleBackgroundAlarm(title, body, id, triggerAtMs))
                    }
                    "cancelScheduledNotification" -> {
                        val id = call.argument<Int>("id") ?: 300
                        result.success(cancelScheduledAlarm(id))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun ensureNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            if (!granted) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
                return false
            }
        }
        return true
    }

    private fun showSystemNotification(title: String, body: String, id: Int): Boolean {
        if (!ensureNotificationPermission()) {
            return false
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                notificationChannelId,
                "إشعارات سَكِينة والأذكار والمواقيت",
                NotificationManager.IMPORTANCE_HIGH
            )
            channel.description = "تنبيهات الأذكار الدورية ومواقيت الصلاة"
            manager.createNotificationChannel(channel)
        }

        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = if (launchIntent != null) {
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            PendingIntent.getActivity(this, 0, launchIntent, flags)
        } else {
            null
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, notificationChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)

        if (pendingIntent != null) {
            builder.setContentIntent(pendingIntent)
        }

        manager.notify(id, builder.build())
        return true
    }

    private fun scheduleBackgroundAlarm(
        title: String,
        body: String,
        id: Int,
        triggerAtMs: Long
    ): Boolean {
        if (triggerAtMs <= System.currentTimeMillis()) return false
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false

        val intent = Intent(this, NotificationAlarmReceiver::class.java).apply {
            putExtra("title", title)
            putExtra("body", body)
            putExtra("id", id)
        }

        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getBroadcast(this, id, intent, flags)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
        } else {
            alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
        }
        return true
    }

    private fun cancelScheduledAlarm(id: Int): Boolean {
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        val intent = Intent(this, NotificationAlarmReceiver::class.java)
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_NO_CREATE
        }
        val existing = PendingIntent.getBroadcast(this, id, intent, flags)
        if (existing != null) {
            alarmManager.cancel(existing)
            existing.cancel()
        }
        return true
    }
}
