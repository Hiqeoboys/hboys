package id.nama.hiqeo.feature.tracking.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.platform.LocalContext
import id.nama.hiqeo.feature.tracking.service.hasFineLocation
import id.nama.hiqeo.feature.tracking.service.isLocationEnabled

/** Hasil pemeriksaan sebelum merekam. Notifikasi dan langkah opsional: penolakan tidak memblokir rekaman. */
enum class TrackingReadiness { Ready, LocationDenied, LocationDisabled }

/**
 * Meminta izin lokasi presisi, plus POST_NOTIFICATIONS (API 33+) dan ACTIVITY_RECOGNITION (API 29+) bila
 * belum ada. Hanya izin lokasi presisi yang wajib. Tidak pernah meminta ACCESS_BACKGROUND_LOCATION.
 */
@Composable
fun rememberTrackingPermissionRequest(onResult: (TrackingReadiness) -> Unit): () -> Unit {
    val context = LocalContext.current
    val callback = rememberUpdatedState(onResult)
    fun readiness() = when {
        !hasFineLocation(context) -> TrackingReadiness.LocationDenied
        !isLocationEnabled(context) -> TrackingReadiness.LocationDisabled
        else -> TrackingReadiness.Ready
    }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { callback.value(readiness()) }
    return {
        val permissions = buildList {
            add(Manifest.permission.ACCESS_FINE_LOCATION)
            add(Manifest.permission.ACCESS_COARSE_LOCATION)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) add(Manifest.permission.POST_NOTIFICATIONS)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) add(Manifest.permission.ACTIVITY_RECOGNITION)
        }
        launcher.launch(permissions.toTypedArray())
    }
}

fun readinessMessage(readiness: TrackingReadiness): String? = when (readiness) {
    TrackingReadiness.Ready -> null
    TrackingReadiness.LocationDenied -> "Izin lokasi presisi diperlukan untuk merekam. Aktifkan di pengaturan aplikasi."
    TrackingReadiness.LocationDisabled -> "Layanan lokasi (GPS) dan izin lokasi perlu diaktifkan untuk merekam."
}
