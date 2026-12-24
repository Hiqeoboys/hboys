package id.nama.hiqeo.ui

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.safety.isPushConfigured
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import kotlinx.coroutines.launch

/**
 * Tawaran notifikasi satu kali setelah masuk akun: alasannya dulu, baru dialog sistem. Composable ini selalu terpasang
 * (hanya dialognya yang mengikuti [visible]) supaya hasil izin tetap diterima setelah [onOffered] menutup tawarannya.
 */
@Composable
internal fun NotificationPrompt(visible: Boolean, onOffered: () -> Unit) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
    val context = LocalContext.current
    val snackbar = LocalHiqeoSnackbar.current
    val scope = rememberCoroutineScope()
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (!granted) scope.launch { snackbar.showSnackbar("Notifikasi belum aktif. Kamu bisa menyalakannya dari Pengaturan.") }
    }
    val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    if (!visible || granted || !isPushConfigured(context)) return
    HiqeoDialog(
        title = "Nyalakan notifikasi?",
        message = "Supaya kamu tahu saat pendaki di dekatmu mengirim SOS, ada pesan komunitas, atau permintaan teman.",
        confirmLabel = "Nyalakan",
        onConfirm = {
            onOffered()
            launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
        },
        onDismiss = onOffered,
        dismissLabel = "Nanti saja",
        icon = R.drawable.ic_lucide_bell,
    )
}

/** Dialog izin sistem langsung, untuk aksi yang baru saja diketuk pengguna dan melaporkan progresnya lewat notifikasi. */
@Composable
internal fun rememberNotificationRequest(): () -> Unit {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return {}
    val context = LocalContext.current
    // Ditolak pun tidak apa-apa: unduhan tetap jalan dan progresnya terlihat di aplikasi.
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    return {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }
}
