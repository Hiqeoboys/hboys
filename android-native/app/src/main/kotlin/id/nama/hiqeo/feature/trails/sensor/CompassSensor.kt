package id.nama.hiqeo.feature.trails.sensor

import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import id.nama.hiqeo.feature.trails.domain.normalizeHeading
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.conflate

/** [accuracyDeg]: 15 tinggi, 30 sedang, 45 rendah, -1 tidak diketahui (sama dengan flutter_compass). */
data class CompassEvent(val headingDeg: Double, val accuracyDeg: Double)

/**
 * Port flutter_compass 0.8.1: `TYPE_ROTATION_VECTOR`, fallback akselerometer + magnetometer dengan
 * low-pass α 0.45, sampling 30 ms, sumbu di-remap sesuai rotasi layar. Listener hanya terdaftar
 * selama flow dikoleksi; koleksi dengan `collectAsStateWithLifecycle` agar sensor mati di latar belakang.
 * Flow langsung selesai bila perangkat tidak punya kompas.
 */
fun compassEvents(sensorManager: SensorManager, displayRotation: () -> Int): Flow<CompassEvent> = callbackFlow {
    val rotationVector = sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
    val accelerometer = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    val magnetometer = sensorManager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
    if (rotationVector == null && (accelerometer == null || magnetometer == null)) {
        close()
        return@callbackFlow
    }

    val rotation = FloatArray(9)
    val remapped = FloatArray(9)
    val orientation = FloatArray(3)
    val gravity = FloatArray(3)
    val geomagnetic = FloatArray(3)
    var hasGravity = false
    var hasGeomagnetic = false
    var accuracy = -1.0

    fun emitHeading() {
        val (axisX, axisY) = when (displayRotation()) {
            Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
            Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
            Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
            else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
        }
        SensorManager.remapCoordinateSystem(rotation, axisX, axisY, remapped)
        SensorManager.getOrientation(remapped, orientation)
        trySend(CompassEvent(normalizeHeading(Math.toDegrees(orientation[0].toDouble())), accuracy))
    }

    fun lowPass(input: FloatArray, output: FloatArray, initialized: Boolean) {
        for (i in 0..2) output[i] = if (initialized) output[i] + LOW_PASS_ALPHA * (input[i] - output[i]) else input[i]
    }

    val listener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            when (event.sensor.type) {
                Sensor.TYPE_ROTATION_VECTOR -> {
                    SensorManager.getRotationMatrixFromVector(rotation, event.values)
                    emitHeading()
                    return
                }
                Sensor.TYPE_ACCELEROMETER -> lowPass(event.values, gravity, hasGravity).also { hasGravity = true }
                Sensor.TYPE_MAGNETIC_FIELD -> lowPass(event.values, geomagnetic, hasGeomagnetic).also { hasGeomagnetic = true }
            }
            if (hasGravity && hasGeomagnetic && SensorManager.getRotationMatrix(rotation, null, gravity, geomagnetic)) emitHeading()
        }

        override fun onAccuracyChanged(sensor: Sensor, value: Int) {
            // Akurasi akselerometer tidak memengaruhi arah; yang dihitung hanya sumber arah.
            if (sensor.type == Sensor.TYPE_ACCELEROMETER) return
            accuracy = when (value) {
                SensorManager.SENSOR_STATUS_ACCURACY_HIGH -> 15.0
                SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM -> 30.0
                SensorManager.SENSOR_STATUS_ACCURACY_LOW -> 45.0
                else -> -1.0
            }
        }
    }

    if (rotationVector != null) {
        sensorManager.registerListener(listener, rotationVector, SAMPLING_US)
    } else {
        sensorManager.registerListener(listener, accelerometer, SAMPLING_US)
        sensorManager.registerListener(listener, magnetometer, SAMPLING_US)
    }
    awaitClose { sensorManager.unregisterListener(listener) }
}.conflate()

private const val SAMPLING_US = 30_000
private const val LOW_PASS_ALPHA = 0.45f
