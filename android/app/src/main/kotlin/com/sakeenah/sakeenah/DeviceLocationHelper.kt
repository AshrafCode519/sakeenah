package com.sakeenah.sakeenah

import android.annotation.SuppressLint
import android.content.Context
import android.location.Geocoder
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executor

/**
 * One position fix for prayer times. City-level accuracy is enough, so it
 * works with coarse location only: a recent last-known fix is used when there
 * is one, otherwise a single update is requested (fused or network provider).
 * The fix is reverse-geocoded to Arabic city/country names and sent with the
 * device's time-zone id so daylight saving is applied correctly.
 */
class DeviceLocationHelper(
    private val context: Context,
    private val ioExecutor: Executor
) {
    fun interface Callback {
        fun onResult(data: Map<String, Any?>?, errorCode: String?)
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    @SuppressLint("MissingPermission")
    fun fetch(callback: Callback) {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm == null) {
            callback.onResult(null, "UNAVAILABLE")
            return
        }

        val providers = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            providers.add(LocationManager.FUSED_PROVIDER)
        }
        providers.add(LocationManager.NETWORK_PROVIDER)

        val lastKnown = (providers + LocationManager.PASSIVE_PROVIDER).mapNotNull { p ->
            try {
                lm.getLastKnownLocation(p)
            } catch (_: Exception) {
                null
            }
        }.maxByOrNull { it.time }

        if (lastKnown != null && System.currentTimeMillis() - lastKnown.time < FRESH_MS) {
            describe(lastKnown, callback)
            return
        }

        val provider = providers.firstOrNull { p ->
            try {
                lm.isProviderEnabled(p)
            } catch (_: Exception) {
                false
            }
        }
        if (provider == null) {
            if (lastKnown != null) describe(lastKnown, callback)
            else callback.onResult(null, "LOCATION_DISABLED")
            return
        }

        var finished = false
        var listener: LocationListener? = null

        fun deliver(location: Location?) {
            if (finished) return
            finished = true
            listener?.let {
                try {
                    lm.removeUpdates(it)
                } catch (_: Exception) {
                }
            }
            val best = location ?: lastKnown
            if (best != null) describe(best, callback) else callback.onResult(null, "TIMEOUT")
        }

        val timeout = Runnable { deliver(null) }
        mainHandler.postDelayed(timeout, TIMEOUT_MS)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                lm.getCurrentLocation(provider, null, context.mainExecutor) { location ->
                    mainHandler.removeCallbacks(timeout)
                    deliver(location)
                }
            } else {
                val l = object : LocationListener {
                    override fun onLocationChanged(location: Location) {
                        mainHandler.removeCallbacks(timeout)
                        deliver(location)
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {
                    }

                    override fun onProviderEnabled(provider: String) {}

                    override fun onProviderDisabled(provider: String) {}
                }
                listener = l
                @Suppress("DEPRECATION")
                lm.requestSingleUpdate(provider, l, Looper.getMainLooper())
            }
        } catch (_: Exception) {
            mainHandler.removeCallbacks(timeout)
            deliver(null)
        }
    }

    private fun describe(location: Location, callback: Callback) {
        ioExecutor.execute {
            var city: String? = null
            var country: String? = null
            var countryCode: String? = null
            try {
                if (Geocoder.isPresent()) {
                    @Suppress("DEPRECATION")
                    val address = Geocoder(context, Locale.forLanguageTag("ar"))
                        .getFromLocation(location.latitude, location.longitude, 1)
                        ?.firstOrNull()
                    if (address != null) {
                        city = address.locality ?: address.subAdminArea ?: address.adminArea
                        country = address.countryName
                        countryCode = address.countryCode
                    }
                }
            } catch (_: Exception) {
                // Offline or no geocoder: the coordinates are what matter.
            }
            val tz = TimeZone.getDefault()
            val data = mapOf<String, Any?>(
                "latitude" to location.latitude,
                "longitude" to location.longitude,
                "accuracyMeters" to location.accuracy.toDouble(),
                "city" to city,
                "country" to country,
                "countryCode" to countryCode,
                "timeZoneId" to tz.id,
                "utcOffsetMinutes" to tz.getOffset(System.currentTimeMillis()) / 60000
            )
            mainHandler.post { callback.onResult(data, null) }
        }
    }

    companion object {
        private const val FRESH_MS = 30L * 60L * 1000L
        private const val TIMEOUT_MS = 20_000L
    }
}
