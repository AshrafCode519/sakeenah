package com.sakeenah.sakeenah

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray

internal data class WidgetPrayerSlot(
    val name: String,
    val timeFormatted: String,
    val epochMs: Long
)

internal object HomeWidgetStore {
    private const val PREFS_NAME = "sakeenah_widgets"

    private val dhikrPresets = listOf(
        "سُبْحَانَ اللَّهِ",
        "الْحَمْدُ لِلَّهِ",
        "اللَّهُ أَكْبَرُ",
        "أَسْتَغْفِرُ اللَّهَ",
        "لَا إِلَهَ إِلَّا اللَّهُ"
    )

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun saveFromFlutter(context: Context, args: Map<*, *>) {
        prefs(context).edit().apply {
            (args["cityName"] as? String)?.let { putString("cityName", it) }
            (args["hijriDate"] as? String)?.let { putString("hijriDate", it) }
            (args["nextPrayerName"] as? String)?.let { putString("nextPrayerName", it) }
            (args["nextPrayerTimeFormatted"] as? String)?.let {
                putString("nextPrayerTimeFormatted", it)
            }
            (args["nextPrayerEpochMs"] as? Number)?.let {
                putLong("nextPrayerEpochMs", it.toLong())
            }
            (args["upcomingPrayersJson"] as? String)?.let {
                putString("upcomingPrayersJson", it)
            }
            (args["ayahText"] as? String)?.let { putString("ayahText", it) }
            (args["ayahRef"] as? String)?.let { putString("ayahRef", it) }
            (args["dhikrText"] as? String)?.let { putString("dhikrText", it) }
            (args["dhikrCount"] as? Number)?.let { putInt("dhikrCount", it.toInt()) }
            (args["dhikrTarget"] as? Number)?.let { putInt("dhikrTarget", it.toInt()) }
        }.apply()
    }

    fun cityName(context: Context): String =
        prefs(context).getString("cityName", null) ?: "القاهرة"

    fun hijriDate(context: Context): String =
        prefs(context).getString("hijriDate", null) ?: "سَكِينة"

    fun nextPrayer(context: Context, nowMs: Long = System.currentTimeMillis()): WidgetPrayerSlot {
        val p = prefs(context)
        val rawJson = p.getString("upcomingPrayersJson", null)
        if (!rawJson.isNullOrEmpty()) {
            try {
                val arr = JSONArray(rawJson)
                for (i in 0 until arr.length()) {
                    val obj = arr.getJSONObject(i)
                    val epoch = obj.optLong("epochMs", 0L)
                    if (epoch > nowMs) {
                        return WidgetPrayerSlot(
                            name = obj.optString("name", "الفجر"),
                            timeFormatted = obj.optString("timeFormatted", "--:--"),
                            epochMs = epoch
                        )
                    }
                }
            } catch (_: Exception) {
            }
        }
        return WidgetPrayerSlot(
            name = p.getString("nextPrayerName", null) ?: "الفجر",
            timeFormatted = p.getString("nextPrayerTimeFormatted", null) ?: "--:--",
            epochMs = p.getLong("nextPrayerEpochMs", 0L)
        )
    }

    fun ayahText(context: Context): String =
        prefs(context).getString("ayahText", null)
            ?: "أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ"

    fun ayahRef(context: Context): String =
        prefs(context).getString("ayahRef", null) ?: "سورة الرعد • آية ٢٨"

    fun dhikrText(context: Context): String =
        prefs(context).getString("dhikrText", null) ?: dhikrPresets[0]

    fun dhikrCount(context: Context): Int = prefs(context).getInt("dhikrCount", 0)

    fun dhikrTarget(context: Context): Int = prefs(context).getInt("dhikrTarget", 33)

    fun incrementDhikr(context: Context) {
        val p = prefs(context)
        val target = p.getInt("dhikrTarget", 33)
        var count = p.getInt("dhikrCount", 0) + 1
        if (target > 0 && count >= target) {
            count = 0
        }
        val delta = p.getInt("dhikrDelta", 0) + 1
        p.edit()
            .putInt("dhikrCount", count)
            .putInt("dhikrDelta", delta)
            .apply()
    }

    fun cycleDhikr(context: Context) {
        val p = prefs(context)
        val cur = dhikrText(context)
        val idx = dhikrPresets.indexOf(cur)
        val next = dhikrPresets[(idx + 1) % dhikrPresets.size]
        p.edit()
            .putString("dhikrText", next)
            .putInt("dhikrCount", 0)
            .apply()
    }

    fun consumeDhikrDelta(context: Context): Map<String, Any> {
        val p = prefs(context)
        val delta = p.getInt("dhikrDelta", 0)
        val dhikr = dhikrText(context)
        if (delta != 0) {
            p.edit().putInt("dhikrDelta", 0).apply()
        }
        return mapOf("delta" to delta, "dhikrText" to dhikr)
    }

    fun toArabicDigits(value: Int): String {
        val raw = value.toString()
        val sb = StringBuilder(raw.length)
        for (ch in raw) {
            if (ch in '0'..'9') {
                sb.append(('٠'.code + (ch - '0')).toChar())
            } else {
                sb.append(ch)
            }
        }
        return sb.toString()
    }
}
