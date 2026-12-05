package com.sakeenah.sakeenah

import android.app.Activity
import android.content.Context
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.SystemClock
import android.view.Surface
import io.flutter.plugin.common.EventChannel
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

/**
 * Streams the direction the top of the phone points to, in degrees clockwise
 * from true north, as `{"heading": Double, "accuracy": Int}`.
 *
 * Uses the fused rotation-vector sensor when available, otherwise the
 * accelerometer + magnetometer. Magnetic north is corrected to true north with
 * the declination at the coordinates passed in `latitude`/`longitude`.
 */
class CompassStreamHandler(private val activity: Activity) :
    EventChannel.StreamHandler, SensorEventListener {

    private val sensorManager =
        activity.getSystemService(Context.SENSOR_SERVICE) as? SensorManager

    private var sink: EventChannel.EventSink? = null
    private var declination = 0f
    private var accuracy = -1

    private val gravity = FloatArray(3)
    private val geomagnetic = FloatArray(3)
    private var hasGravity = false
    private var hasGeomagnetic = false
    private val rotationMatrix = FloatArray(9)
    private val remapped = FloatArray(9)
    private val orientation = FloatArray(3)

    private var smoothSin = 0.0
    private var smoothCos = 1.0
    private var hasSmoothed = false
    private var lastEmitMs = 0L
    private var lastEmittedHeading = Double.NaN

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        val args = arguments as? Map<*, *>
        val lat = (args?.get("latitude") as? Number)?.toFloat()
        val lon = (args?.get("longitude") as? Number)?.toFloat()
        declination = if (lat != null && lon != null) {
            GeomagneticField(lat, lon, 0f, System.currentTimeMillis()).declination
        } else {
            0f
        }
        hasSmoothed = false
        hasGravity = false
        hasGeomagnetic = false
        lastEmittedHeading = Double.NaN
        accuracy = -1

        val sm = sensorManager
        if (sm == null) {
            events?.error("NO_SENSOR", "Sensor service unavailable", null)
            return
        }
        val rotation = sm.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        val accel = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        val magnet = sm.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
        if (magnet == null || (rotation == null && accel == null)) {
            events?.error("NO_SENSOR", "This device has no compass sensor", null)
            return
        }
        if (rotation != null) {
            sm.registerListener(this, rotation, SensorManager.SENSOR_DELAY_UI)
        } else {
            sm.registerListener(this, accel, SensorManager.SENSOR_DELAY_UI)
        }
        // Always listen to the magnetometer: it reports calibration accuracy.
        sm.registerListener(this, magnet, SensorManager.SENSOR_DELAY_UI)
    }

    override fun onCancel(arguments: Any?) {
        sensorManager?.unregisterListener(this)
        sink = null
    }

    override fun onAccuracyChanged(sensor: Sensor?, newAccuracy: Int) {
        if (sensor?.type == Sensor.TYPE_MAGNETIC_FIELD) {
            accuracy = newAccuracy
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_ROTATION_VECTOR -> {
                SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
                emitFromRotationMatrix()
            }
            Sensor.TYPE_ACCELEROMETER -> {
                System.arraycopy(event.values, 0, gravity, 0, 3)
                hasGravity = true
                if (hasGeomagnetic &&
                    SensorManager.getRotationMatrix(rotationMatrix, null, gravity, geomagnetic)
                ) {
                    emitFromRotationMatrix()
                }
            }
            Sensor.TYPE_MAGNETIC_FIELD -> {
                if (accuracy < 0) accuracy = event.accuracy
                System.arraycopy(event.values, 0, geomagnetic, 0, 3)
                hasGeomagnetic = true
            }
        }
    }

    private fun emitFromRotationMatrix() {
        val (axisX, axisY) = when (displayRotation()) {
            Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
            Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
            Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
            else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
        }
        SensorManager.remapCoordinateSystem(rotationMatrix, axisX, axisY, remapped)
        SensorManager.getOrientation(remapped, orientation)

        val azimuthRad = orientation[0].toDouble() + Math.toRadians(declination.toDouble())

        // Low-pass filter on the unit vector so 359° → 1° does not swing round.
        val alpha = 0.18
        if (!hasSmoothed) {
            smoothSin = sin(azimuthRad)
            smoothCos = cos(azimuthRad)
            hasSmoothed = true
        } else {
            smoothSin += alpha * (sin(azimuthRad) - smoothSin)
            smoothCos += alpha * (cos(azimuthRad) - smoothCos)
        }
        var heading = Math.toDegrees(atan2(smoothSin, smoothCos))
        if (heading < 0) heading += 360.0

        val now = SystemClock.elapsedRealtime()
        val delta = if (lastEmittedHeading.isNaN()) {
            360.0
        } else {
            val d = abs(heading - lastEmittedHeading) % 360.0
            if (d > 180.0) 360.0 - d else d
        }
        if (now - lastEmitMs < 40 || delta < 0.3) return
        lastEmitMs = now
        lastEmittedHeading = heading
        sink?.success(mapOf("heading" to heading, "accuracy" to accuracy))
    }

    private fun displayRotation(): Int {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                activity.display?.rotation ?: Surface.ROTATION_0
            } else {
                @Suppress("DEPRECATION")
                activity.windowManager.defaultDisplay.rotation
            }
        } catch (_: Exception) {
            Surface.ROTATION_0
        }
    }
}
