package com.sakeenah.sakeenah

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.widget.RemoteViews

internal object SakeenahWidgets {
    fun refreshAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val prayerIds = manager.getAppWidgetIds(
            ComponentName(context, NextPrayerWidgetProvider::class.java)
        )
        if (prayerIds.isNotEmpty()) {
            NextPrayerWidgetProvider.updateWidgets(context, manager, prayerIds)
        }
        val ayahIds = manager.getAppWidgetIds(
            ComponentName(context, AyahOfDayWidgetProvider::class.java)
        )
        if (ayahIds.isNotEmpty()) {
            AyahOfDayWidgetProvider.updateWidgets(context, manager, ayahIds)
        }
        val dhikrIds = manager.getAppWidgetIds(
            ComponentName(context, DhikrWidgetProvider::class.java)
        )
        if (dhikrIds.isNotEmpty()) {
            DhikrWidgetProvider.updateWidgets(context, manager, dhikrIds)
        }
    }

    fun launchAppPendingIntent(context: Context, requestCode: Int): PendingIntent {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        launch.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getActivity(context, requestCode, launch, flags)
    }
}

class NextPrayerWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        fun updateWidgets(
            context: Context,
            manager: AppWidgetManager,
            appWidgetIds: IntArray
        ) {
            val nowMs = System.currentTimeMillis()
            val slot = HomeWidgetStore.nextPrayer(context, nowMs)
            val city = HomeWidgetStore.cityName(context)
            val hijri = HomeWidgetStore.hijriDate(context)
            val openApp = SakeenahWidgets.launchAppPendingIntent(context, 8101)

            for (id in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_next_prayer)
                views.setTextViewText(R.id.widget_prayer_city, city)
                views.setTextViewText(R.id.widget_prayer_hijri, hijri)
                views.setTextViewText(R.id.widget_prayer_name, "الصلاة القادمة: ${slot.name}")
                views.setTextViewText(R.id.widget_prayer_time, slot.timeFormatted)

                val remainingMs = (slot.epochMs - nowMs).coerceAtLeast(0L)
                if (remainingMs > 0L && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    val targetElapsed = SystemClock.elapsedRealtime() + remainingMs
                    views.setChronometerCountDown(R.id.widget_prayer_countdown, true)
                    views.setChronometer(R.id.widget_prayer_countdown, targetElapsed, null, true)
                } else {
                    views.setChronometer(
                        R.id.widget_prayer_countdown,
                        SystemClock.elapsedRealtime(),
                        "--:--",
                        false
                    )
                }
                views.setOnClickPendingIntent(R.id.widget_prayer_root, openApp)
                manager.updateAppWidget(id, views)
            }
        }
    }
}

class AyahOfDayWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        fun updateWidgets(
            context: Context,
            manager: AppWidgetManager,
            appWidgetIds: IntArray
        ) {
            val text = HomeWidgetStore.ayahText(context)
            val ref = HomeWidgetStore.ayahRef(context)
            val openApp = SakeenahWidgets.launchAppPendingIntent(context, 8102)

            for (id in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_ayah_of_day)
                views.setTextViewText(R.id.widget_ayah_text, text)
                views.setTextViewText(R.id.widget_ayah_ref, ref)
                views.setOnClickPendingIntent(R.id.widget_ayah_root, openApp)
                manager.updateAppWidget(id, views)
            }
        }
    }
}

class DhikrWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_INCREMENT_DHIKR -> {
                HomeWidgetStore.incrementDhikr(context)
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, DhikrWidgetProvider::class.java)
                )
                updateWidgets(context, manager, ids)
            }
            ACTION_NEXT_DHIKR -> {
                HomeWidgetStore.cycleDhikr(context)
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, DhikrWidgetProvider::class.java)
                )
                updateWidgets(context, manager, ids)
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        const val ACTION_INCREMENT_DHIKR = "com.sakeenah.sakeenah.widget.INCREMENT_DHIKR"
        const val ACTION_NEXT_DHIKR = "com.sakeenah.sakeenah.widget.NEXT_DHIKR"

        private fun actionIntent(context: Context, action: String, code: Int): PendingIntent {
            val intent = Intent(context, DhikrWidgetProvider::class.java).setAction(action)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            return PendingIntent.getBroadcast(context, code, intent, flags)
        }

        fun updateWidgets(
            context: Context,
            manager: AppWidgetManager,
            appWidgetIds: IntArray
        ) {
            val dhikr = HomeWidgetStore.dhikrText(context)
            val count = HomeWidgetStore.dhikrCount(context)
            val target = HomeWidgetStore.dhikrTarget(context)
            val countLabel = if (target > 0) {
                "${HomeWidgetStore.toArabicDigits(count)} / ${HomeWidgetStore.toArabicDigits(target)}"
            } else {
                HomeWidgetStore.toArabicDigits(count)
            }
            val openApp = SakeenahWidgets.launchAppPendingIntent(context, 8103)
            val tapPi = actionIntent(context, ACTION_INCREMENT_DHIKR, 8104)
            val nextPi = actionIntent(context, ACTION_NEXT_DHIKR, 8105)

            for (id in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_dhikr)
                views.setTextViewText(R.id.widget_dhikr_label, dhikr)
                views.setTextViewText(R.id.widget_dhikr_count, countLabel)
                views.setOnClickPendingIntent(R.id.widget_dhikr_root, openApp)
                views.setOnClickPendingIntent(R.id.widget_dhikr_tap, tapPi)
                views.setOnClickPendingIntent(R.id.widget_dhikr_next, nextPi)
                manager.updateAppWidget(id, views)
            }
        }
    }
}
