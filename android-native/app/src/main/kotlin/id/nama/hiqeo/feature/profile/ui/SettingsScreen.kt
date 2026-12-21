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
import androidx.annotation.DrawableRes
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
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
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R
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
import id.nama.hiqeo.ui.components.HiqeoSwitch
import id.nama.hiqeo.ui.components.TelemetrySurface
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.foundation.layout.height
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.SegmentedSelector
import id.nama.hiqeo.ui.components.HiqeoButtonPair
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.HiqeoLogo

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

    SnackbarEffect(message)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Pengaturan", onBack)
        Column(
            Modifier.verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            Section("Tampilan") {
                Text("Tema", style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
                Spacer(Modifier.height(HiqeoSpacing.sm))
                SegmentedSelector(listOf(ThemeMode.Light, ThemeMode.Dark, ThemeMode.System), theme, viewModel::setTheme, label = { it.label })
            }
            Section("Izin & baterai") {
                StatusRow(R.drawable.ic_lucide_map_pin, "Lokasi presisi", yesNo(status.location), status.location)
                StatusRow(R.drawable.ic_lucide_bell, "Notifikasi", yesNo(status.notifications), status.notifications)
                status.activity?.let { StatusRow(R.drawable.ic_lucide_footprints, "Aktivitas fisik", yesNo(it), it) }
                StatusRow(
                    R.drawable.ic_lucide_battery,
                    "Optimasi baterai",
                    if (status.batteryUnrestricted) "Tidak dibatasi" else "Dibatasi (rekaman bisa terhenti saat layar mati)",
                    status.batteryUnrestricted,
                )
                Spacer(Modifier.height(HiqeoSpacing.sm))
                HiqeoButtonPair(
                    "Setelan aplikasi",
                    { context.openSafely(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))) },
                    "Optimasi baterai",
                    { context.openSafely(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) },
                    rightVariant = HiqeoButtonVariant.Secondary,
                )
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
            Section("Penyimpanan") {
                SwitchRow("Unduh peta offline hanya lewat Wi-Fi", wifiOnly, viewModel::setWifiOnly)
                Spacer(Modifier.height(HiqeoSpacing.sm))
                HiqeoButton(
                    "Bersihkan cache",
                    { confirmClear = true },
                    variant = HiqeoButtonVariant.Secondary,
                    leading = { Icon(painterResource(R.drawable.ic_lucide_trash_2), contentDescription = null, Modifier.size(18.dp)) },
                )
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
                    SwitchRow("Cadangkan otomatis setelah sinkronisasi", backup.autoBackup, viewModel::setBackupAuto)
                    SwitchRow("Cadangkan hanya lewat Wi-Fi", backup.wifiOnly, viewModel::setBackupWifiOnly)
                    backup.lastBackupAt?.let { at ->
                        Text(
                            "Terakhir dicadangkan: ${at.atZone(ZoneId.systemDefault()).format(BACKUP_TIME_FORMAT)}",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                        )
                    }
                    Spacer(Modifier.height(HiqeoSpacing.sm))
                    HiqeoButton(
                        if (backup.busy) "Mencadangkan…" else "Cadangkan sekarang",
                        viewModel::backupNow,
                        variant = HiqeoButtonVariant.Secondary,
                        enabled = backup.activePlus,
                        loading = backup.busy,
                        leading = { Icon(painterResource(R.drawable.ic_lucide_cloud), contentDescription = null, Modifier.size(18.dp)) },
                    )
                }
            }
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                MenuRow(R.drawable.ic_lucide_shield_check, "Kebijakan privasi", { CustomTabsIntent.Builder().build().launchUrl(context, PRIVACY_POLICY_URL.toUri()) })
            }
            Column(Modifier.fillMaxWidth().padding(top = HiqeoSpacing.lg), horizontalAlignment = Alignment.CenterHorizontally) {
                HiqeoLogo(size = 32.dp)
                Spacer(Modifier.height(HiqeoSpacing.sm))
                Text("Hiqeo ${BuildConfig.VERSION_NAME}", style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
            }
        }
    }
    if (confirmClear) {
        HiqeoDialog(
            title = "Bersihkan cache?",
            message = "Hanya berkas sementara dan cache gambar yang dihapus. Riwayat pendakian dan peta offline di HP ini tetap ada.",
            confirmLabel = "Bersihkan",
            onConfirm = {
                confirmClear = false
                viewModel.clearCache()
            },
            onDismiss = { confirmClear = false },
            icon = R.drawable.ic_lucide_trash_2,
        )
    }
}

@Composable
private fun Section(title: String, content: @Composable ColumnScope.() -> Unit) {
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp, padding = PaddingValues(16.dp)) {
        Text(title, Modifier.padding(bottom = HiqeoSpacing.sm).semantics { heading() }, style = MaterialTheme.typography.titleMedium)
        content()
    }
}

@Composable
private fun StatusRow(@DrawableRes icon: Int, label: String, value: String, ok: Boolean) {
    val colors = LocalHiqeoColors.current
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(18.dp), tint = colors.textSecondary)
        Spacer(Modifier.width(HiqeoSpacing.md))
        Column(Modifier.weight(1f)) {
            Text(label, style = MaterialTheme.typography.bodyMedium)
            Text(value, style = MaterialTheme.typography.bodySmall, color = if (ok) colors.successText else colors.warningText)
        }
    }
}

@Composable
private fun SwitchRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp).toggleable(value = checked, role = Role.Switch, onValueChange = onChange),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
        Spacer(Modifier.width(HiqeoSpacing.md))
        HiqeoSwitch(checked = checked, onCheckedChange = null)
    }
}

@Composable
private fun RadioRow(label: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp).selectable(selected = selected, onClick = onClick, role = Role.RadioButton),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RadioButton(selected = selected, onClick = null)
        Spacer(Modifier.width(HiqeoSpacing.sm))
        Text(label, style = MaterialTheme.typography.bodyMedium)
    }
}
