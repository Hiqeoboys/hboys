package id.nama.hiqeo.feature.profile.ui

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import coil3.SingletonImageLoader
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.plus.isActivePlus
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.data.AppPreferences
import id.nama.hiqeo.data.ThemeMode
import id.nama.hiqeo.feature.auth.AuthRepository
import id.nama.hiqeo.feature.history.data.BackupNowResult
import id.nama.hiqeo.feature.history.data.CloudBackupSyncer
import id.nama.hiqeo.feature.tracking.service.hasFineLocation
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Sama dengan default `HIQEO_PRIVACY_POLICY_URL` Flutter. */
private const val PRIVACY_POLICY_URL = "https://hiqeo.app/privasi"

private val STATS_VISIBILITY = listOf("everyone" to "Semua orang", "friends" to "Hanya teman", "none" to "Hanya saya")
private val BACKUP_TIME_FORMAT = DateTimeFormatter.ofPattern("d MMM yyyy, HH:mm", Locale.forLanguageTag("id-ID"))

data class CloudBackupUiState(
    val signedIn: Boolean = false,
    val activePlus: Boolean = false,
    val autoBackup: Boolean = true,
    val wifiOnly: Boolean = true,
    val busy: Boolean = false,
    val lastBackupAt: Instant? = null,
)

@HiltViewModel
class SettingsViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val preferences: AppPreferences,
    private val accountPrefs: AccountPrefs,
    private val cloudBackup: CloudBackupSyncer,
    private val auth: AuthRepository,
    private val tokenStore: TokenStore,
    private val apiCache: OfflineGetCache,
) : ViewModel() {
    val theme: StateFlow<ThemeMode> = preferences.themeMode.stateIn(viewModelScope, SharingStarted.Eagerly, ThemeMode.System)
    val wifiOnly: StateFlow<Boolean> = preferences.wifiOnlyDownload.stateIn(viewModelScope, SharingStarted.Eagerly, true)
    /** null berarti tamu: privasi statistik hanya untuk akun. */
    val statsVisibility: StateFlow<String?> = tokenStore.session.map { s -> s?.user?.let { it.statsVisibility ?: "everyone" } }
        .stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val mutableBackup = MutableStateFlow(CloudBackupUiState())
    val backupState: StateFlow<CloudBackupUiState> = mutableBackup.asStateFlow()

    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    init {
        viewModelScope.launch {
            tokenStore.session.collect { session ->
                val user = session?.user
                if (user == null) {
                    mutableBackup.value = CloudBackupUiState()
                } else {
                    mutableBackup.value = CloudBackupUiState(
                        signedIn = true,
                        activePlus = isActivePlus(user.isPlus, user.plusPlanId, user.plusExpiresAt),
                        autoBackup = accountPrefs.isBackupAuto(user.id),
                        wifiOnly = accountPrefs.isBackupWifiOnly(user.id),
                        busy = mutableBackup.value.busy,
                        lastBackupAt = accountPrefs.lastBackupAt(user.id),
                    )
                }
            }
        }
    }

    fun setTheme(mode: ThemeMode) {
        viewModelScope.launch { preferences.setThemeMode(mode) }
    }

    fun setWifiOnly(value: Boolean) {
        viewModelScope.launch { preferences.setWifiOnlyDownload(value) }
    }

    fun setBackupAuto(enabled: Boolean) {
        val uid = tokenStore.current()?.user?.id ?: return
        viewModelScope.launch {
            accountPrefs.setBackupAuto(uid, enabled)
            mutableBackup.value = mutableBackup.value.copy(autoBackup = enabled)
        }
    }

    fun setBackupWifiOnly(wifiOnly: Boolean) {
        val uid = tokenStore.current()?.user?.id ?: return
        viewModelScope.launch {
            accountPrefs.setBackupWifiOnly(uid, wifiOnly)
            mutableBackup.value = mutableBackup.value.copy(wifiOnly = wifiOnly)
        }
    }

    fun backupNow() {
        val uid = tokenStore.current()?.user?.id ?: return
        if (mutableBackup.value.busy) return
        mutableBackup.value = mutableBackup.value.copy(busy = true)
        viewModelScope.launch {
            mutableMessage.value = when (val result = cloudBackup.backupNow()) {
                is BackupNowResult.Success -> buildString {
                    append("Backup cloud selesai")
                    if (result.uploaded > 0 || result.restored > 0) {
                        append(": ${result.uploaded} diunggah, ${result.restored} dipulihkan")
                    }
                    if (result.skippedOversized > 0) append(" (${result.skippedOversized} sesi terlalu besar dilewati)")
                    append(".")
                }
                BackupNowResult.RequiresPlus -> "Backup cloud memerlukan Hiqeo Plus aktif."
                BackupNowResult.Offline -> "Offline: sambungkan ke internet untuk mencadangkan sekarang."
                BackupNowResult.NotSignedIn -> "Masuk ke akun terlebih dahulu."
                is BackupNowResult.Failed -> result.message
            }
            mutableBackup.value = mutableBackup.value.copy(busy = false, lastBackupAt = accountPrefs.lastBackupAt(uid))
        }
    }

    fun setStatsVisibility(value: String) {
        viewModelScope.launch {
            mutableMessage.value = try {
                auth.patchProfile(ProfilePatch().statsVisibility(value))
                "Privasi statistik disimpan."
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Butuh koneksi internet untuk mengubah privasi." else e.message
            }
        }
    }

    /**
     * Port "Bersihkan cache" Flutter: hanya berkas sementara (cacheDir, cache gambar, cache GET akun). Riwayat, peta offline,
     * GPX, dan katalog gunung tidak disentuh karena dibutuhkan saat di gunung tanpa sinyal.
     */
    fun clearCache() {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { context.cacheDir.listFiles()?.forEach { it.deleteRecursively() } }
            SingletonImageLoader.get(context).let { loader ->
                loader.memoryCache?.clear()
                loader.diskCache?.clear()
            }
            apiCache.clearPrivate()
            mutableMessage.value = "Cache sementara dibersihkan."
        }
    }
}

private data class PermissionStatus(val location: Boolean, val notifications: Boolean, val activity: Boolean?, val batteryUnrestricted: Boolean)

private fun Context.permissionStatus(): PermissionStatus = PermissionStatus(
    location = hasFineLocation(this),
    notifications = NotificationManagerCompat.from(this).areNotificationsEnabled(),
    activity = if (Build.VERSION.SDK_INT >= 29) {
        ContextCompat.checkSelfPermission(this, Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED
    } else {
        null
    },
    batteryUnrestricted = getSystemService(PowerManager::class.java)?.isIgnoringBatteryOptimizations(packageName) == true,
)

private fun Context.openSafely(intent: Intent) {
    try {
        startActivity(intent)
    } catch (_: ActivityNotFoundException) {
        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
    }
}

@Composable
fun SettingsScreen(onBack: () -> Unit, viewModel: SettingsViewModel = hiltViewModel()) {
    val context = LocalContext.current
    val colors = LocalHiqeoColors.current
    val theme by viewModel.theme.collectAsStateWithLifecycle()
    val wifiOnly by viewModel.wifiOnly.collectAsStateWithLifecycle()
    val visibility by viewModel.statsVisibility.collectAsStateWithLifecycle()
    val backup by viewModel.backupState.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    var status by remember { mutableStateOf(context.permissionStatus()) }
    var confirmClear by rememberSaveable { mutableStateOf(false) }
    // Status izin dibaca ulang setiap kembali dari setelan sistem.
    LifecycleResumeEffect(Unit) {
        status = context.permissionStatus()
        onPauseOrDispose {}
    }
    fun yesNo(value: Boolean) = if (value) "Diizinkan" else "Belum diizinkan"

    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Pengaturan", onBack)
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            message?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
            Section("Izin & baterai") {
                Text("Lokasi presisi: ${yesNo(status.location)}")
                Text("Notifikasi: ${yesNo(status.notifications)}")
                status.activity?.let { Text("Aktivitas fisik: ${yesNo(it)}") }
                Text(
                    "Optimasi baterai: " + if (status.batteryUnrestricted) "Tidak dibatasi" else "Dibatasi (rekaman bisa terhenti saat layar mati)",
                )
                OutlinedButton(
                    onClick = { context.openSafely(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))) },
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Buka setelan aplikasi") }
                OutlinedButton(
                    onClick = { context.openSafely(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) },
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Setelan optimasi baterai") }
            }
            visibility?.let { current ->
                Section("Siapa yang bisa melihat statistik saya") {
                    Column(Modifier.selectableGroup()) {
                        STATS_VISIBILITY.forEach { (value, label) ->
                            RadioRow(label, selected = current == value) { if (current != value) viewModel.setStatsVisibility(value) }
                        }
                    }
                }
            }
            Section("Tema") {
                Column(Modifier.selectableGroup()) {
                    ThemeMode.entries.forEach { mode -> RadioRow(mode.label, selected = theme == mode) { viewModel.setTheme(mode) } }
                }
            }
            Section("Penyimpanan") {
                Row(
                    Modifier.fillMaxWidth().toggleable(value = wifiOnly, role = Role.Switch, onValueChange = viewModel::setWifiOnly),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("Unduh peta offline hanya lewat Wi-Fi", Modifier.weight(1f))
                    Switch(checked = wifiOnly, onCheckedChange = null)
                }
                OutlinedButton(onClick = { confirmClear = true }, modifier = Modifier.fillMaxWidth()) { Text("Bersihkan cache") }
            }
            if (backup.signedIn) {
                Section("Cadangan cloud") {
                    if (!backup.activePlus) {
                        Text(
                            "Unggah cadangan cloud memerlukan Hiqeo Plus aktif (tanpa masa tenggang).",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                        )
                    }
                    Row(
                        Modifier.fillMaxWidth().toggleable(value = backup.autoBackup, role = Role.Switch, onValueChange = viewModel::setBackupAuto),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("Cadangkan otomatis setelah sinkronisasi", Modifier.weight(1f))
                        Switch(checked = backup.autoBackup, onCheckedChange = null)
                    }
                    Row(
                        Modifier.fillMaxWidth().toggleable(value = backup.wifiOnly, role = Role.Switch, onValueChange = viewModel::setBackupWifiOnly),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("Cadangkan hanya lewat Wi-Fi", Modifier.weight(1f))
                        Switch(checked = backup.wifiOnly, onCheckedChange = null)
                    }
                    backup.lastBackupAt?.let { at ->
                        Text(
                            "Terakhir dicadangkan: ${at.atZone(ZoneId.systemDefault()).format(BACKUP_TIME_FORMAT)}",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                        )
                    }
                    OutlinedButton(
                        onClick = viewModel::backupNow,
                        enabled = !backup.busy && backup.activePlus,
                        modifier = Modifier.fillMaxWidth(),
                    ) { Text(if (backup.busy) "Mencadangkan…" else "Cadangkan sekarang") }
                }
            }
            TextButton(onClick = { CustomTabsIntent.Builder().build().launchUrl(context, PRIVACY_POLICY_URL.toUri()) }) {
                Text("Kebijakan privasi")
            }
        }
    }
    if (confirmClear) {
        AlertDialog(
            onDismissRequest = { confirmClear = false },
            title = { Text("Bersihkan cache?") },
            text = { Text("Hanya berkas sementara dan cache gambar yang dihapus. Riwayat pendakian dan peta offline di HP ini tetap ada.") },
            confirmButton = {
                TextButton(onClick = {
                    confirmClear = false
                    viewModel.clearCache()
                }) { Text("Bersihkan") }
            },
            dismissButton = { TextButton(onClick = { confirmClear = false }) { Text("Batal") } },
        )
    }
}

@Composable
private fun Section(title: String, content: @Composable () -> Unit) {
    GlassSurface(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            content()
        }
    }
}

@Composable
private fun RadioRow(label: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().selectable(selected = selected, onClick = onClick, role = Role.RadioButton),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RadioButton(selected = selected, onClick = null)
        Text(label)
    }
}
