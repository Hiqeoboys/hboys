package id.nama.hiqeo.feature.safety.application

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import androidx.core.content.ContextCompat
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import com.google.android.gms.tasks.Task
import id.nama.hiqeo.feature.safety.domain.SosFix
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import java.time.Duration
import java.time.Instant
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

/** Hasil Task Play Services, atau null bila gagal/dibatalkan. */
suspend fun <T> Task<T>.awaitOrNull(): T? = suspendCancellableCoroutine { cont ->
    addOnCompleteListener { task -> cont.resume(if (task.isSuccessful) task.result else null) }
}

/** Port `isValidCoordinate` sos_location.dart: tolak Null Island dan akurasi > 1.500 m (ditolak backend). */
fun isValidSosFix(lat: Double, lon: Double, accuracyM: Double?): Boolean {
    if (!lat.isFinite() || !lon.isFinite() || lat !in -90.0..90.0 || lon !in -180.0..180.0) return false
    if (kotlin.math.abs(lat) < 0.0001 && kotlin.math.abs(lon) < 0.0001) return false
    return accuracyM == null || (accuracyM.isFinite() && accuracyM in 0.0..1500.0)
}

/**
 * Urutan sama dengan DeviceSosLocationProvider Flutter: fix tracking ≤ 2 menit, lalu fix baru (6 detik),
 * lalu lokasi terakhir ≤ 5 menit. Tanpa izin lokasi hasilnya null.
 */
class SosLocationProvider(private val context: Context, private val tracking: () -> TrackingUiState, private val clock: () -> Instant = Instant::now) {
    private val client by lazy { LocationServices.getFusedLocationProviderClient(context) }

    private fun hasPermission() = listOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
        .any { ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED }

    private fun trackingFix(maxAge: Duration): SosFix? {
        val point = tracking().status?.lastPoint ?: return null
        if (Duration.between(point.timestampUtc, clock()) > maxAge) return null
        return SosFix(point.lat, point.lon, point.accuracyM, point.altitudeM).takeIf { isValidSosFix(it.lat, it.lon, it.accuracyM) }
    }

    private fun Location.toFix(maxAge: Duration?): SosFix? {
        if (maxAge != null && Duration.between(Instant.ofEpochMilli(time), clock()) > maxAge) return null
        val fix = SosFix(latitude, longitude, if (hasAccuracy()) accuracy.toDouble() else null, if (hasAltitude()) altitude else null)
        return fix.takeIf { isValidSosFix(it.lat, it.lon, it.accuracyM) }
    }

    @SuppressLint("MissingPermission")
    suspend fun currentFix(): SosFix? {
        trackingFix(Duration.ofMinutes(2))?.let { return it }
        if (!hasPermission()) return null
        val token = CancellationTokenSource()
        val fresh = try {
            withTimeoutOrNull(6_000) { client.getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, token.token).awaitOrNull() }
        } catch (_: SecurityException) {
            null
        } finally {
            token.cancel()
        }
        fresh?.toFix(null)?.let { return it }
        return lastKnown(Duration.ofMinutes(5))
    }

    /** Untuk radius guard SOS sekitar dan presence: tanpa meminta fix baru (bisa dipanggil dari latar). */
    @SuppressLint("MissingPermission")
    suspend fun lastKnown(maxAge: Duration = Duration.ofHours(2)): SosFix? {
        trackingFix(maxAge)?.let { return it }
        if (!hasPermission()) return null
        return try {
            withTimeoutOrNull(3_000) { client.lastLocation.awaitOrNull() }?.toFix(maxAge)
        } catch (_: SecurityException) {
            null
        }
    }
}
