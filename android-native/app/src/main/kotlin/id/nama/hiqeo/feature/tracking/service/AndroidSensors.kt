package id.nama.hiqeo.feature.tracking.service

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.BatteryManager
import android.os.Build
import android.os.Looper
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import id.nama.hiqeo.feature.tracking.application.BatteryReader
import id.nama.hiqeo.feature.tracking.application.TrackingAccess
import id.nama.hiqeo.feature.tracking.application.TrackingLocationSource
import id.nama.hiqeo.feature.tracking.domain.BarometerAltitude
import id.nama.hiqeo.feature.tracking.domain.StepTally
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import kotlin.time.Duration
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow

fun hasFineLocation(context: Context) =
    ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

fun isLocationEnabled(context: Context) =
    context.getSystemService(LocationManager::class.java)?.let(LocationManagerCompat::isLocationEnabled) == true

/**
 * FusedLocation prioritas akurasi tinggi, interval profil daya, jarak minimum 0 (setara geolocator).
 * Bila Play Services gagal, sekali beralih ke LocationManager GPS. Tekanan barometer dipakai untuk ketinggian.
 * Semua listener (FLP, LocationManager, SensorManager) dilepas di awaitClose saat koleksi dibatalkan.
 */
class AndroidLocationSource(private val context: Context) : TrackingLocationSource {
    override fun checkAccess(): TrackingAccess = when {
        !hasFineLocation(context) -> TrackingAccess.Denied
        !isLocationEnabled(context) -> TrackingAccess.ServiceDisabled
        else -> TrackingAccess.Granted
    }

    @SuppressLint("MissingPermission")
    override fun positions(interval: Duration): Flow<TrackPoint> = callbackFlow {
        val intervalMs = interval.inWholeMilliseconds
        val barometer = BarometerAltitude()
        val sensors = context.getSystemService(SensorManager::class.java)
        val pressureListener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) = barometer.onPressure(event.values[0].toDouble())
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        sensors?.getDefaultSensor(Sensor.TYPE_PRESSURE)?.let { sensors.registerListener(pressureListener, it, 1_000_000) }

        fun emit(location: Location) {
            trySend(location.toTrackPoint(barometer))
        }

        val locationManager = context.getSystemService(LocationManager::class.java)
        val managerListener = LocationListener(::emit)
        var usingManager = false
        fun fallBackToLocationManager(cause: Throwable) {
            if (usingManager) return
            usingManager = true
            try {
                checkNotNull(locationManager).requestLocationUpdates(LocationManager.GPS_PROVIDER, intervalMs, 0f, managerListener, Looper.getMainLooper())
            } catch (e: Exception) {
                close(e.apply { addSuppressed(cause) })
            }
        }

        val fused = LocationServices.getFusedLocationProviderClient(context)
        val callback = object : LocationCallback() {
            override fun onLocationResult(result: LocationResult) = result.locations.forEach(::emit)
        }
        val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, intervalMs)
            .setMinUpdateIntervalMillis(intervalMs)
            .setMinUpdateDistanceMeters(0f)
            .build()
        try {
            fused.requestLocationUpdates(request, callback, Looper.getMainLooper()).addOnFailureListener(::fallBackToLocationManager)
        } catch (e: SecurityException) {
            close(e)
        }

        awaitClose {
            fused.removeLocationUpdates(callback)
            locationManager?.removeUpdates(managerListener)
            sensors?.unregisterListener(pressureListener)
        }
    }
}

internal fun Location.toTrackPoint(barometer: BarometerAltitude): TrackPoint {
    val accuracy = if (hasAccuracy()) accuracy.toDouble() else Double.POSITIVE_INFINITY
    val verticalAccuracy = if (hasVerticalAccuracy() && verticalAccuracyMeters > 0) verticalAccuracyMeters.toDouble() else null
    val gpsAltitude = if (hasAltitude()) altitude else null
    val baro = barometer.altitudeFor(gpsAltitude, accuracy, verticalAccuracy)
    return TrackPoint(
        lat = latitude,
        lon = longitude,
        timestampUtc = Instant.ofEpochMilli(time),
        accuracyM = accuracy,
        altitudeM = baro ?: gpsAltitude,
        speedMps = if (hasSpeed()) speed.toDouble() else null,
        heading = if (hasBearing()) bearing.toDouble() else null,
        speedAccuracyMps = if (hasSpeedAccuracy()) speedAccuracyMetersPerSecond.toDouble() else null,
        altitudeAccuracyM = if (baro != null) BarometerAltitude.REPORTED_ACCURACY_M else verticalAccuracy,
        isMocked = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) isMock else @Suppress("DEPRECATION") isFromMockProvider,
        receivedAtUtc = Instant.now(),
    )
}

class AndroidBatteryReader(context: Context) : BatteryReader {
    private val battery = checkNotNull(context.getSystemService(BatteryManager::class.java))
    override fun levelPercent(): Int = battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
    override fun isCharging(): Boolean = battery.isCharging
}

/** Sensor langkah opsional: tanpa izin ACTIVITY_RECOGNITION (API 29+) atau tanpa sensor, [steps] tetap null. */
class StepCounter(private val context: Context) : SensorEventListener {
    private val sensors = context.getSystemService(SensorManager::class.java)
    private val tally = StepTally()
    private var active = false

    val steps: Int? get() = if (active) tally.sessionSteps else null

    fun start() {
        if (active) return
        val permitted = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED
        val sensor = sensors?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        if (permitted && sensor != null) active = sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL)
    }

    fun pause() = tally.pause()
    fun resume() = tally.resume()

    fun stop() {
        sensors?.unregisterListener(this)
    }

    override fun onSensorChanged(event: SensorEvent) = tally.onRaw(event.values[0].toInt())
    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
