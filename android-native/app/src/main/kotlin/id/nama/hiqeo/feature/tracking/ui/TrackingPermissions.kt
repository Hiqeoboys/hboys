package id.nama.hiqeo.feature.tracking.ui

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.tracking.service.hasFineLocation
import id.nama.hiqeo.feature.tracking.service.isLocationEnabled
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/** Dialog yang perlu tampil sebelum rekaman dimulai. */
internal enum class RecordingDialog { Explain, LocationDenied, LocationBlocked, LocationDisabled, StepsDenied, StepsBlocked }

/** [canAsk] = `shouldShowRequestPermissionRationale`: benar setelah ditolak sekali, salah sebelum ditanya dan setelah ditolak permanen. */
internal data class PermissionAnswer(val granted: Boolean, val canAsk: Boolean)

/**
 * Langkah setelah jawaban izin; null = mulai merekam. Hanya lokasi presisi dan GPS yang wajib. Penolakan sensor langkah
 * dijelaskan hanya bila baru saja terjadi ([couldAskSteps] sebelum bertanya, atau masih bisa ditanya sesudahnya), jadi
 * pengguna yang sudah menolaknya permanen tidak ditanya lagi tiap kali mulai.
 *
 * Menutup dialog sistem tanpa menjawab tidak bisa dibedakan dari penolakan permanen; jalur "Buka pengaturan" tetap benar
 * untuk keduanya, dan mengetuk Mulai lagi memunculkan dialog sistemnya kembali.
 */
internal fun recordingDialog(location: PermissionAnswer, locationOn: Boolean, steps: PermissionAnswer, couldAskSteps: Boolean): RecordingDialog? = when {
    !location.granted -> if (location.canAsk) RecordingDialog.LocationDenied else RecordingDialog.LocationBlocked
    !locationOn -> RecordingDialog.LocationDisabled
    steps.granted -> null
    steps.canAsk -> RecordingDialog.StepsDenied
    couldAskSteps -> RecordingDialog.StepsBlocked
    else -> null
}

private val STEPS_PERMISSION = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) Manifest.permission.ACTIVITY_RECOGNITION else null

private fun Context.isGranted(permission: String) = ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED

/** Izin yang belum ada: lokasi, sensor langkah (API 29+), dan notifikasi rekaman (API 33+). Tidak pernah ACCESS_BACKGROUND_LOCATION. */
private fun Context.missingRecordingPermissions(): List<String> = buildList {
    if (!hasFineLocation(this@missingRecordingPermissions)) {
        add(Manifest.permission.ACCESS_FINE_LOCATION)
        // Android 12+ mengabaikan permintaan lokasi presisi yang tidak disertai lokasi perkiraan.
        add(Manifest.permission.ACCESS_COARSE_LOCATION)
    }
    if (STEPS_PERMISSION != null && !isGranted(STEPS_PERMISSION)) add(STEPS_PERMISSION)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !isGranted(Manifest.permission.POST_NOTIFICATIONS)) add(Manifest.permission.POST_NOTIFICATIONS)
}

/**
 * Alur izin sebelum merekam: alasan dulu, lalu dialog sistem, lalu jalan keluar untuk tiap penolakan. [onReady] dipanggil
 * hanya bila rekaman benar-benar bisa dimulai. Mengembalikan aksi untuk tombol Mulai.
 */
@Composable
fun rememberTrackingPermissionRequest(onReady: () -> Unit): () -> Unit {
    val context = LocalContext.current
    val activity = LocalActivity.current
    val ready by rememberUpdatedState(onReady)
    var dialog by rememberSaveable { mutableStateOf<RecordingDialog?>(null) }
    var explained by rememberSaveable { mutableStateOf(false) }
    var couldAskSteps by rememberSaveable { mutableStateOf(false) }

    fun canAsk(permission: String) = activity != null && ActivityCompat.shouldShowRequestPermissionRationale(activity, permission)
    fun answered() {
        val next = recordingDialog(
            location = PermissionAnswer(hasFineLocation(context), canAsk(Manifest.permission.ACCESS_FINE_LOCATION)),
            locationOn = isLocationEnabled(context),
            steps = PermissionAnswer(STEPS_PERMISSION == null || context.isGranted(STEPS_PERMISSION), STEPS_PERMISSION != null && canAsk(STEPS_PERMISSION)),
            couldAskSteps = couldAskSteps,
        )
        dialog = next
        if (next == null) ready()
    }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { answered() }
    fun ask() {
        dialog = null
        couldAskSteps = STEPS_PERMISSION != null && canAsk(STEPS_PERMISSION)
        val missing = context.missingRecordingPermissions()
        if (missing.isEmpty()) answered() else launcher.launch(missing.toTypedArray())
    }

    dialog?.let { shown ->
        RecordingPermissionDialog(
            shown,
            onDismiss = { dialog = null },
            onAsk = {
                explained = true
                ask()
            },
            onStart = {
                dialog = null
                ready()
            },
            onSettings = { appDetails ->
                dialog = null
                context.openLocationSettings(appDetails)
            },
        )
    }
    return {
        if (!hasFineLocation(context) && !explained) dialog = RecordingDialog.Explain else ask()
    }
}

@Composable
private fun RecordingPermissionDialog(shown: RecordingDialog, onDismiss: () -> Unit, onAsk: () -> Unit, onStart: () -> Unit, onSettings: (appDetails: Boolean) -> Unit) = when (shown) {
    RecordingDialog.Explain -> HiqeoDialog(
        title = "Izin untuk merekam",
        message = "Rekaman butuh lokasi presisi. Izin lainnya boleh ditolak.",
        confirmLabel = "Lanjut",
        onConfirm = onAsk,
        onDismiss = onDismiss,
        dismissLabel = "Nanti saja",
        icon = R.drawable.ic_lucide_map_pin,
    ) {
        Column(Modifier.padding(top = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Reason(R.drawable.ic_lucide_map, "Lokasi presisi (wajib)", "Menggambar rute dan menghitung jarak. Hanya dipakai selama merekam atau saat aplikasi terbuka.")
            if (STEPS_PERMISSION != null) Reason(R.drawable.ic_lucide_footprints, "Aktivitas fisik", "Menghitung langkah dari sensor HP.")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Reason(R.drawable.ic_lucide_bell, "Notifikasi", "Menampilkan rekaman yang berjalan saat layar terkunci.")
        }
    }
    RecordingDialog.LocationDenied -> HiqeoDialog(
        title = "Lokasi presisi belum diizinkan",
        message = "Tanpa lokasi presisi, rute dan jarak tidak bisa direkam. Pilih \"Akurat\" dan \"Saat aplikasi digunakan\" di dialog berikutnya.",
        confirmLabel = "Izinkan lokasi",
        onConfirm = onAsk,
        onDismiss = onDismiss,
        dismissLabel = "Nanti saja",
        icon = R.drawable.ic_lucide_map_pin_off,
    )
    RecordingDialog.LocationBlocked -> HiqeoDialog(
        title = "Lokasi presisi diblokir",
        message = "Buka pengaturan, pilih Izin lalu Lokasi, dan nyalakan lokasi akurat. Setelah itu kembali ke sini dan mulai lagi.",
        confirmLabel = "Buka pengaturan",
        onConfirm = { onSettings(true) },
        onDismiss = onDismiss,
        dismissLabel = "Nanti saja",
        icon = R.drawable.ic_lucide_map_pin_off,
    )
    RecordingDialog.LocationDisabled -> HiqeoDialog(
        title = "Lokasi HP mati",
        message = "Nyalakan lokasi di pengaturan HP, lalu kembali ke sini dan mulai lagi.",
        confirmLabel = "Buka pengaturan",
        onConfirm = { onSettings(false) },
        onDismiss = onDismiss,
        dismissLabel = "Nanti saja",
        icon = R.drawable.ic_lucide_map_pin_off,
    )
    RecordingDialog.StepsDenied, RecordingDialog.StepsBlocked -> {
        val blocked = shown == RecordingDialog.StepsBlocked
        HiqeoDialog(
            title = "Langkah akan diperkirakan",
            message = "Tanpa izin aktivitas fisik, jumlah langkah dihitung dari jarak. Rute, jarak, dan waktu tetap direkam seperti biasa.",
            confirmLabel = "Mulai merekam",
            onConfirm = onStart,
            onDismiss = onDismiss,
            dismissLabel = if (blocked) "Buka pengaturan" else "Izinkan sensor langkah",
            icon = R.drawable.ic_lucide_footprints,
            onSecondary = { if (blocked) onSettings(true) else onAsk() },
        )
    }
}

@Composable
private fun Reason(@DrawableRes icon: Int, title: String, text: String) {
    val c = LocalHiqeoColors.current
    Row(Modifier.semantics(mergeDescendants = true) {}) {
        Icon(painterResource(icon), contentDescription = null, Modifier.padding(top = 2.dp).size(18.dp), tint = c.primary)
        Spacer(Modifier.width(12.dp))
        Column {
            Text(title, style = MaterialTheme.typography.titleSmall, color = c.textPrimary)
            Text(text, style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
        }
    }
}

/** [appDetails]: halaman izin aplikasi; selain itu sakelar lokasi HP. */
fun Context.openLocationSettings(appDetails: Boolean) {
    val intent = if (appDetails) Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)) else Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
    try {
        startActivity(intent)
    } catch (_: ActivityNotFoundException) {
        // Perangkat tanpa layar pengaturan ini: pengguna membukanya sendiri dari sistem.
    }
}
