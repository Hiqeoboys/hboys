package id.nama.hiqeo.feature.profile.ui

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.annotation.DrawableRes
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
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
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.network.dto.UserSummaryDto
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.plus.isActivePlus
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.data.AppPreferences
import id.nama.hiqeo.data.ThemeMode
import id.nama.hiqeo.feature.auth.AuthRepository
import id.nama.hiqeo.feature.history.data.BackupNowResult
import id.nama.hiqeo.feature.history.data.CloudBackupSyncer
import id.nama.hiqeo.feature.plus.ui.PlusNotice
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.tracking.service.hasFineLocation
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoLoadingRow
import id.nama.hiqeo.ui.components.HiqeoLogo
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoSwitch
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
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

/** Setelan privasi akun yang memakai pilihan [Audience]. */
enum class PrivacySetting { Stats, Jejak }

private enum class Audience(val apiValue: String, val label: String, val stats: String, val jejak: String, @param:DrawableRes val icon: Int) {
    Everyone("everyone", "Semua orang", "Siapa saja di Hiqeo dapat melihat statistik, riwayat, dan peta rutemu.", "Siapa saja di Hiqeo dapat melihat Jejakmu, kecuali yang kamu bagikan khusus teman.", R.drawable.ic_lucide_globe),
    Friends("friends", "Teman", "Hanya pengguna di daftar temanmu yang dapat melihat statistik, riwayat, dan peta rutemu.", "Hanya pengguna di daftar temanmu yang dapat melihat Jejakmu.", R.drawable.ic_lucide_users),
    None("none", "Tidak ada", "Statistik, riwayat, dan peta rute hanya terlihat olehmu.", "Jejakmu hanya terlihat olehmu.", R.drawable.ic_lucide_lock),
}

/** [users] null: belum termuat. [failed]: gagal dimuat. [busy]: id yang sedang dibuka blokirnya. */
data class BlockedUsersState(val users: List<UserSummaryDto>? = null, val failed: Boolean = false, val busy: String? = null)

private val BACKUP_TIME_FORMAT = DateTimeFormatter.ofPattern("d MMM yyyy, HH:mm", Locale.forLanguageTag("id-ID"))

/** Ringkasan cadangan cloud di Pengaturan dan Kelola Langganan. [activePlus] tanpa tenggang, sama dengan syarat unggahnya. */
internal fun backupStatus(last: Instant?, activePlus: Boolean): String =
    last?.let { "Terakhir ${it.atZone(ZoneId.systemDefault()).format(BACKUP_TIME_FORMAT)}" } ?: if (activePlus) "Belum pernah dicadangkan" else "Butuh Hiqeo Plus aktif"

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
    private val blocks: BlockRepository,
    plus: PlusRepository,
) : ViewModel() {
    val access: StateFlow<PlusAccess> = plus.access
    val managesPlus: Boolean get() = managesPlus(access.value, hadPlus = tokenStore.current()?.user?.plusStartedAt != null)

    val theme: StateFlow<ThemeMode> = preferences.themeMode.stateIn(viewModelScope, SharingStarted.Eagerly, ThemeMode.System)
    val wifiOnly: StateFlow<Boolean> = preferences.wifiOnlyDownload.stateIn(viewModelScope, SharingStarted.Eagerly, true)
    /** null berarti tamu: privasi statistik hanya untuk akun. */
    val statsVisibility: StateFlow<String?> = tokenStore.session.map { s -> s?.user?.let { it.statsVisibility ?: "everyone" } }
        .stateIn(viewModelScope, SharingStarted.Eagerly, null)
    /** null: tamu, atau server belum mengenal setelan ini. */
    val jejakVisibility: StateFlow<String?> = tokenStore.session.map { it?.user?.jejakVisibility }.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val mutableBlocked = MutableStateFlow(BlockedUsersState())
    val blocked: StateFlow<BlockedUsersState> = mutableBlocked.asStateFlow()

    private val mutableBackup = MutableStateFlow(CloudBackupUiState())
    val backupState: StateFlow<CloudBackupUiState> = mutableBackup.asStateFlow()

    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    private val mutableSavingVisibility = MutableStateFlow<PrivacySetting?>(null)
    val savingVisibility: StateFlow<PrivacySetting?> = mutableSavingVisibility.asStateFlow()

    /** Ukuran `cacheDir`, yaitu isi yang dihapus [clearCache]; null selama dihitung atau dibersihkan. */
    private val mutableCacheBytes = MutableStateFlow<Long?>(null)
    val cacheBytes: StateFlow<Long?> = mutableCacheBytes.asStateFlow()

    init {
        viewModelScope.launch { measureCache() }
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

    private suspend fun measureCache() {
        mutableCacheBytes.value = withContext(Dispatchers.IO) { context.cacheDir.walkBottomUp().filter { it.isFile }.sumOf { it.length() } }
    }

    fun messageShown() {
        mutableMessage.value = null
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

    fun loadBlocked() {
        mutableBlocked.value = mutableBlocked.value.copy(failed = false)
        viewModelScope.launch {
            mutableBlocked.value = try {
                mutableBlocked.value.copy(users = blocks.load())
            } catch (_: ApiException) {
                mutableBlocked.value.copy(failed = true)
            }
        }
    }

    fun unblock(user: UserSummaryDto) {
        if (mutableBlocked.value.busy != null) return
        mutableBlocked.value = mutableBlocked.value.copy(busy = user.id)
        viewModelScope.launch {
            mutableMessage.value = try {
                blocks.unblock(user.id)
                mutableBlocked.value = mutableBlocked.value.let { it.copy(users = it.users?.minus(user)) }
                "Blokir ${user.label} dibuka."
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Butuh koneksi internet untuk membuka blokir." else e.message
            }
            mutableBlocked.value = mutableBlocked.value.copy(busy = null)
        }
    }

    fun setVisibility(setting: PrivacySetting, value: String) {
        if (mutableSavingVisibility.value != null) return
        viewModelScope.launch {
            mutableSavingVisibility.value = setting
            mutableMessage.value = try {
                auth.patchProfile(if (setting == PrivacySetting.Stats) ProfilePatch().statsVisibility(value) else ProfilePatch().jejakVisibility(value))
                "Pengaturan privasi disimpan."
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Butuh koneksi internet untuk mengubah privasi." else e.message
            } finally {
                mutableSavingVisibility.value = null
            }
        }
    }

    /**
     * Port "Bersihkan cache" Flutter: hanya berkas sementara (cacheDir, cache gambar, cache GET akun). Riwayat, peta offline,
     * GPX, dan katalog gunung tidak disentuh karena dibutuhkan saat di gunung tanpa sinyal.
     */
    fun clearCache() {
        if (mutableCacheBytes.value == null) return
        viewModelScope.launch {
            mutableCacheBytes.value = null
            withContext(Dispatchers.IO) { context.cacheDir.listFiles()?.forEach { it.deleteRecursively() } }
            SingletonImageLoader.get(context).let { loader ->
                loader.memoryCache?.clear()
                loader.diskCache?.clear()
            }
            apiCache.clearPrivate()
            measureCache()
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

/** false bila HP tidak punya peramban; tautannya sudah disalin ke papan klip. */
internal fun Context.openPrivacyPolicy(): Boolean = try {
    CustomTabsIntent.Builder().build().launchUrl(this, PRIVACY_POLICY_URL.toUri())
    true
} catch (_: ActivityNotFoundException) {
    getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Kebijakan privasi Hiqeo", PRIVACY_POLICY_URL))
    false
}

private enum class SettingsSection { Visibility, Jejak, Blocked, Theme, Backup, Privacy, Storage }

/** Port `SettingsPage`: kartu izin, lalu kartu lipat; hanya satu yang terbuka. */
@Composable
fun SettingsScreen(
    onBack: () -> Unit,
    onOpenPlans: () -> Unit,
    onManagePlus: () -> Unit,
    onOpenContacts: () -> Unit,
    openBackup: Boolean = false,
    viewModel: SettingsViewModel = hiltViewModel(),
) {
    val context = LocalContext.current
    val snackbar = LocalHiqeoSnackbar.current
    val scope = rememberCoroutineScope()
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val theme by viewModel.theme.collectAsStateWithLifecycle()
    val wifiOnly by viewModel.wifiOnly.collectAsStateWithLifecycle()
    val visibility by viewModel.statsVisibility.collectAsStateWithLifecycle()
    val jejakVisibility by viewModel.jejakVisibility.collectAsStateWithLifecycle()
    val savingVisibility by viewModel.savingVisibility.collectAsStateWithLifecycle()
    val access by viewModel.access.collectAsStateWithLifecycle()
    val blocked by viewModel.blocked.collectAsStateWithLifecycle()
    val backup by viewModel.backupState.collectAsStateWithLifecycle()
    val cacheBytes by viewModel.cacheBytes.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    var status by remember { mutableStateOf(context.permissionStatus()) }
    var confirmClear by rememberSaveable { mutableStateOf(false) }
    var open by rememberSaveable { mutableStateOf(SettingsSection.Backup.takeIf { openBackup }) }
    val haptic = LocalHapticFeedback.current
    val toggle = { section: SettingsSection ->
        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
        open = section.takeIf { open != it }
    }
    // Status izin dibaca ulang setiap kembali dari setelan sistem.
    LifecycleResumeEffect(Unit) {
        status = context.permissionStatus()
        onPauseOrDispose {}
    }

    SnackbarEffect(message, viewModel::messageShown)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Pengaturan", onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            PermissionCard(status)
            SettingsLink(R.drawable.ic_lucide_crown, "Hiqeo Plus", plusMenuSubtitle(access), if (viewModel.managesPlus) onManagePlus else onOpenPlans)
            SettingsLink(R.drawable.ic_lucide_phone, "Kontak darurat", "Yang dihubungi saat kamu mengirim SOS", onOpenContacts)
            val pick = { setting: PrivacySetting, value: String ->
                viewModel.setVisibility(setting, value)
                open = null
            }
            visibility?.let { value ->
                VisibilityAccordion(
                    "Visibilitas statistik & rute",
                    value,
                    Audience::stats,
                    "Di peta rutemu, bagian dalam radius 300 sampai 600 m dari titik awal dan akhir tidak ditampilkan ke orang lain. Rute dari Strava hanya terlihat olehmu.",
                    open == SettingsSection.Visibility,
                    { toggle(SettingsSection.Visibility) },
                    enabled = savingVisibility == null,
                    busy = savingVisibility == PrivacySetting.Stats,
                    onSame = { open = null },
                ) { pick(PrivacySetting.Stats, it) }
            }
            jejakVisibility?.let { value ->
                VisibilityAccordion(
                    "Visibilitas Jejak",
                    value,
                    Audience::jejak,
                    "Berlaku untuk semua Jejak, termasuk yang sudah dibagikan.",
                    open == SettingsSection.Jejak,
                    { toggle(SettingsSection.Jejak) },
                    enabled = savingVisibility == null,
                    busy = savingVisibility == PrivacySetting.Jejak,
                    onSame = { open = null },
                ) { pick(PrivacySetting.Jejak, it) }
            }
            if (visibility != null) {
                SettingsAccordion(R.drawable.ic_material_block, "Pengguna yang diblokir", "Lihat daftarnya dan buka blokir", open == SettingsSection.Blocked, { toggle(SettingsSection.Blocked) }) {
                    LaunchedEffect(Unit) { viewModel.loadBlocked() }
                    BlockedUsers(blocked, viewModel::loadBlocked, viewModel::unblock)
                }
            }
            SettingsAccordion(R.drawable.ic_lucide_palette, "Tema aplikasi", theme.settingsLabel, open == SettingsSection.Theme, { toggle(SettingsSection.Theme) }) {
                Text("Ketuk untuk beralih antara Alpine Frost dan Obsidian secara langsung.", style = type.bodySmall, color = c.textSecondary)
                Spacer(Modifier.height(12.dp))
                ThemeToggle(theme, viewModel::setTheme)
            }
            if (backup.signedIn) {
                SettingsAccordion(
                    R.drawable.ic_lucide_cloud,
                    "Cadangan cloud",
                    backupStatus(backup.lastBackupAt, backup.activePlus),
                    open == SettingsSection.Backup,
                    { toggle(SettingsSection.Backup) },
                ) {
                    SwitchRow("Cadangkan otomatis", "Setelah riwayat selesai disinkronkan", backup.autoBackup, viewModel::setBackupAuto)
                    SwitchRow("Hanya lewat Wi-Fi", "Hemat kuota data seluler saat mencadangkan", backup.wifiOnly, viewModel::setBackupWifiOnly)
                    if (!backup.activePlus) {
                        PlusNotice("Unggah cadangan butuh Hiqeo Plus aktif, tidak termasuk masa tenggang.", R.drawable.ic_lucide_lock, Modifier.padding(top = 8.dp), actionLabel = "Lihat Paket", onAction = onOpenPlans)
                    }
                    Spacer(Modifier.height(12.dp))
                    HiqeoButton(if (backup.busy) "Mencadangkan…" else "Cadangkan sekarang", viewModel::backupNow, variant = HiqeoButtonVariant.Secondary, enabled = backup.activePlus, loading = backup.busy)
                }
            }
            SettingsAccordion(R.drawable.ic_lucide_shield_check, "Kebijakan privasi", "Penyimpanan lokal & kendali data", open == SettingsSection.Privacy, { toggle(SettingsSection.Privacy) }) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Bullet("Rekaman pendakian, statistik, dan peta offline tersimpan di HP ini.")
                    Bullet("Jejak yang kamu bagikan tersimpan di server Hiqeo dan tampil sesuai Visibilitas Jejak.")
                    Bullet("Koordinat SOS darurat hanya dibagikan saat kamu menggeser pemicu SOS ke kontak darurat dan pendaki terdekat (radius 5 km).")
                    Bullet("Keluar, ganti akun, dan hapus data akun tersedia lewat Edit Profil di halaman Profil.")
                }
                Spacer(Modifier.height(12.dp))
                HiqeoButton("Buka kebijakan privasi lengkap", {
                    if (!context.openPrivacyPolicy()) scope.launch { snackbar.showSnackbar("Tidak ada peramban di HP ini. Tautan kebijakan privasi sudah disalin.") }
                }, variant = HiqeoButtonVariant.Secondary)
            }
            SettingsAccordion(
                R.drawable.ic_material_cleaning_services,
                "Penyimpanan & cache",
                cacheBytes?.let { "Data sementara ${formatMegabytes(it)}" } ?: "Menghitung ukuran cache…",
                open == SettingsSection.Storage,
                { toggle(SettingsSection.Storage) },
            ) {
                SwitchRow("Unduh hanya lewat Wi-Fi", "Hemat kuota data seluler saat mengunduh paket peta offline", wifiOnly, viewModel::setWifiOnly)
                OpenCanvasDivider()
                Text("Yang dihapus hanya berkas sementara dan cache gambar. Riwayat pendakian dan peta offline di HP ini tetap ada.", style = type.bodySmall, color = c.textSecondary)
                Spacer(Modifier.height(12.dp))
                HiqeoButton("Bersihkan cache", { confirmClear = true }, variant = HiqeoButtonVariant.Secondary, enabled = cacheBytes != null, loading = cacheBytes == null)
            }
            Row(Modifier.fillMaxWidth().padding(top = 12.dp), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                HiqeoLogo(size = 18.dp)
                Text("Hiqeo v${BuildConfig.VERSION_NAME}", style = type.bodySmall, color = c.textSecondary)
            }
        }
    }
    if (confirmClear) {
        HiqeoDialog(
            "Bersihkan cache?",
            "Hanya berkas sementara dan cache gambar yang dihapus. Riwayat pendakian dan peta offline di HP ini tetap ada.",
            "Bersihkan",
            {
                confirmClear = false
                viewModel.clearCache()
            },
            { confirmClear = false },
        )
    }
}

private val ThemeMode.settingsLabel get() = when (this) {
    ThemeMode.Light -> "Alpine Frost (Terang)"
    ThemeMode.Dark -> "Obsidian (Gelap)"
    ThemeMode.System -> label
}

/** "0 MB", "< 0,1 MB", "3,4 MB", "128 MB". */
internal fun formatMegabytes(bytes: Long): String {
    val mb = bytes / (1024.0 * 1024.0)
    return when {
        bytes <= 0 -> "0 MB"
        mb < 0.1 -> "< 0,1 MB"
        else -> "${formatDecimal(mb, if (mb >= 10) 0 else 1).removeSuffix(",0")} MB"
    }
}

/** Status izin selalu terlihat karena menentukan apakah rekaman bertahan saat layar mati. */
@Composable
private fun PermissionCard(status: PermissionStatus) {
    val context = LocalContext.current
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true) {
        Text("Izin & baterai", Modifier.semantics { heading() }, style = type.titleMedium, color = c.textPrimary)
        Text("Akses yang dipakai saat merekam pendakian", Modifier.padding(top = 2.dp, bottom = 12.dp), style = type.bodySmall, color = c.textSecondary)
        // Aplikasi memakai foreground service, jadi "Saat digunakan" sudah cukup untuk merekam dengan layar mati.
        StatusRow("Lokasi", if (status.location) "Saat digunakan" else MISSING, status.location)
        StatusRow("Notifikasi", if (status.notifications) "Aktif" else MISSING, status.notifications)
        status.activity?.let { StatusRow("Sensor aktivitas fisik", if (it) "Aktif" else MISSING, it) }
        if (!status.location || !status.notifications || status.activity == false) {
            HiqeoButton(
                "Buka pengaturan sistem",
                { context.openSafely(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))) },
                Modifier.padding(top = 8.dp),
                variant = HiqeoButtonVariant.Secondary,
            )
        }
        OpenCanvasDivider()
        StatusRow("Optimasi baterai", if (status.batteryUnrestricted) "Tidak dibatasi" else "Dibatasi sistem", status.batteryUnrestricted)
        Text(
            if (status.batteryUnrestricted) "Aplikasi diizinkan berjalan di latar belakang tanpa dibatasi sistem." else "Sistem dapat menghentikan pelacakan saat layar mati jika optimasi baterai aktif.",
            style = type.bodySmall,
            color = c.textSecondary,
        )
        if (!status.batteryUnrestricted) {
            HiqeoButton(
                "Atur optimasi baterai",
                { context.openSafely(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) },
                Modifier.padding(top = 12.dp),
                variant = HiqeoButtonVariant.Secondary,
            )
        }
    }
}

private const val MISSING = "Belum diizinkan"

@Composable
private fun StatusRow(label: String, value: String, ok: Boolean) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), style = type.bodyMedium, color = c.textSecondary)
        if (!ok) Icon(painterResource(R.drawable.ic_lucide_triangle_alert), contentDescription = null, Modifier.size(14.dp), tint = c.warningText)
        Text(value, style = type.bodyMedium.copy(fontWeight = FontWeight.Bold), color = if (ok) c.textPrimary else c.warningText)
    }
}

/** Kartu lipat: ubin ikon 36 dp, judul, nilai saat ini, dan panah yang berputar 180° (260 ms). */
@Composable
private fun SettingsAccordion(
    @DrawableRes icon: Int,
    title: String,
    value: String,
    expanded: Boolean,
    onToggle: () -> Unit,
    busy: Boolean = false,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = LocalHiqeoColors.current
    val ms = if (LocalVisualEffectPolicy.current.reduceMotion) 0 else ACCORDION_MS
    val turn by animateFloatAsState(if (expanded) 180f else 0f, tween(ms, easing = HiqeoMotion.easeInOutCubic), label = "chevron")
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(0.dp)) {
        Row(
            Modifier
                .fillMaxWidth()
                .clickable(onClickLabel = if (expanded) "Tutup" else "Buka", role = Role.Button, onClick = onToggle)
                .semantics { stateDescription = if (expanded) "Terbuka" else "Tertutup" }
                .heightIn(min = 56.dp)
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SettingsLabel(icon, title, value)
            if (busy) {
                CircularProgressIndicator(Modifier.size(16.dp), color = c.primary, strokeWidth = 2.dp)
            } else {
                Icon(painterResource(R.drawable.ic_lucide_chevron_down), contentDescription = null, Modifier.size(20.dp).graphicsLayer { rotationZ = turn }, tint = c.textSecondary)
            }
        }
        AnimatedVisibility(
            expanded,
            enter = expandVertically(tween(ms, easing = HiqeoMotion.easeInOutCubic)) + fadeIn(tween(ms)),
            exit = shrinkVertically(tween(ms, easing = HiqeoMotion.easeInOutCubic)) + fadeOut(tween(ms)),
        ) {
            Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 16.dp)) {
                OpenCanvasDivider(Modifier.padding(bottom = 12.dp), verticalSpacing = 0.dp)
                content()
            }
        }
    }
}

/** Baris yang membuka layar lain, dengan bentuk kartu yang sama dengan [SettingsAccordion]. */
@Composable
private fun SettingsLink(@DrawableRes icon: Int, title: String, value: String, onClick: () -> Unit) {
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(0.dp)) {
        Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onClick).heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            SettingsLabel(icon, title, value)
            Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(20.dp), tint = LocalHiqeoColors.current.textSecondary)
        }
    }
}

@Composable
private fun RowScope.SettingsLabel(@DrawableRes icon: Int, title: String, value: String) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    Box(Modifier.size(36.dp).background(c.primary.copy(alpha = 0.10f), RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(18.dp), tint = c.primary)
    }
    Spacer(Modifier.width(12.dp))
    Column(Modifier.weight(1f)) {
        Text(title, style = type.titleMedium, color = c.textPrimary)
        Text(value, Modifier.padding(top = 2.dp), style = type.bodySmall, color = c.textSecondary)
    }
    Spacer(Modifier.width(8.dp))
}

/** [value] = nilai API yang sedang berlaku. [onSame]: pilihan yang sama diketuk lagi. */
@Composable
private fun VisibilityAccordion(
    title: String,
    value: String,
    description: (Audience) -> String,
    note: String,
    expanded: Boolean,
    onToggle: () -> Unit,
    enabled: Boolean,
    busy: Boolean,
    onSame: () -> Unit,
    onPick: (String) -> Unit,
) {
    val current = Audience.entries.firstOrNull { it.apiValue == value } ?: Audience.Everyone
    SettingsAccordion(current.icon, title, current.label, expanded, onToggle, busy = busy) {
        Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Audience.entries.forEach { option ->
                VisibilityOption(option, description(option), option == current, enabled) { if (option == current) onSame() else onPick(option.apiValue) }
            }
            Text(note, Modifier.padding(top = 4.dp), style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
        }
    }
}

@Composable
private fun BlockedUsers(state: BlockedUsersState, onRetry: () -> Unit, onUnblock: (UserSummaryDto) -> Unit) {
    val c = LocalHiqeoColors.current
    val note = @Composable { text: String -> Text(text, style = MaterialTheme.typography.bodySmall, color = c.textSecondary) }
    val users = state.users
    when {
        users == null && state.failed -> {
            note("Daftarnya belum bisa dimuat. Periksa sinyal lalu coba lagi.")
            HiqeoPillButton("Coba lagi", onRetry, Modifier.padding(top = 8.dp))
        }
        users == null -> HiqeoLoadingRow("Memuat daftar blokir…", Modifier.padding(vertical = 8.dp))
        users.isEmpty() -> note("Belum ada yang diblokir. Kamu bisa memblokir pendaki dari menu titik tiga di profil, Jejak, atau komentarnya.")
        else -> users.forEach { user ->
            Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Avatar(user.avatarUrl, user.label, 36.dp, plusRim = user.hasPlusRim, planId = user.plusPlanId)
                Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
                    Text(user.label, Modifier.weight(1f, fill = false), style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (user.isOfficial) OfficialBadge(Modifier.padding(start = 5.dp), 15.dp)
                }
                HiqeoPillButton("Buka blokir", { onUnblock(user) }, enabled = state.busy == null)
            }
        }
    }
}

@Composable
private fun VisibilityOption(option: Audience, description: String, selected: Boolean, enabled: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val shape = RoundedCornerShape(14.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (selected) c.primary.copy(alpha = 0.10f) else Color.Transparent)
            .border(1.2.dp, if (selected) c.primary else c.hairline, shape)
            .selectable(selected, enabled = enabled, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        Arrangement.spacedBy(10.dp),
        Alignment.CenterVertically,
    ) {
        Icon(painterResource(option.icon), contentDescription = null, Modifier.size(18.dp), tint = if (selected) c.primary else c.textSecondary)
        Column(Modifier.weight(1f)) {
            Text(option.label, style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold), color = c.textPrimary)
            Text(description, Modifier.padding(top = 2.dp), style = MaterialTheme.typography.bodySmall.copy(lineHeight = 1.3.em), color = c.textSecondary)
        }
        // Tempat centang selalu dipesan supaya teks tidak bergeser saat pilihan berpindah.
        Box(Modifier.size(18.dp)) { if (selected) Icon(painterResource(R.drawable.ic_lucide_check), contentDescription = null, tint = c.primary) }
    }
}

/** Port saklar tema: pil 52 dp dengan ibu jari `primary` yang bergeser 280 ms. Android menambah pilihan ikut sistem. */
@Composable
private fun ThemeToggle(selected: ThemeMode, onSelect: (ThemeMode) -> Unit) {
    val c = LocalHiqeoColors.current
    val options = listOf(
        Triple(ThemeMode.Light, "Terang", R.drawable.ic_lucide_sun),
        Triple(ThemeMode.Dark, "Gelap", R.drawable.ic_lucide_moon),
        Triple(ThemeMode.System, "Sistem", R.drawable.ic_lucide_smartphone),
    )
    val spec: FiniteAnimationSpec<Float> = if (LocalVisualEffectPolicy.current.reduceMotion) snap() else tween(280, easing = HiqeoMotion.standard)
    val position by animateFloatAsState(options.indexOfFirst { it.first == selected }.toFloat(), spec, label = "tema")
    val pill = CircleShape
    Row(
        Modifier
            .fillMaxWidth()
            .background(c.secondary.copy(alpha = 0.35f), pill)
            .insetBorder(1.dp, c.hairline, pill)
            .padding(4.dp)
            .drawBehind {
                val width = size.width / options.size
                drawRoundRect(c.primary, Offset(width * position, 0f), Size(width, size.height), CornerRadius(size.height / 2))
            }
            .selectableGroup(),
    ) {
        options.forEach { (mode, label, icon) ->
            val ink = if (mode == selected) c.onPrimary else c.textSecondary
            Row(
                Modifier.weight(1f).clip(pill).selectable(mode == selected, role = Role.RadioButton) { onSelect(mode) }.heightIn(min = 44.dp).padding(horizontal = 6.dp),
                Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
                Alignment.CenterVertically,
            ) {
                Icon(painterResource(icon), contentDescription = null, Modifier.size(16.dp), tint = ink)
                Text(label, style = hiqeoText(13.0, FontWeight.Bold), color = ink, maxLines = 1)
            }
        }
    }
}

@Composable
private fun Bullet(text: String) {
    val c = LocalHiqeoColors.current
    Row {
        Box(Modifier.padding(top = 7.dp, end = 8.dp).size(5.dp).background(c.textSecondary, CircleShape))
        Text(text, style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
    }
}

@Composable
private fun SwitchRow(label: String, note: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    Row(
        Modifier.fillMaxWidth().toggleable(value = checked, role = Role.Switch, onValueChange = onChange).heightIn(min = 48.dp).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(label, style = type.bodyMedium.copy(fontWeight = FontWeight.Bold), color = c.textPrimary)
            Text(note, Modifier.padding(top = 2.dp), style = type.bodySmall, color = c.textSecondary)
        }
        Spacer(Modifier.width(12.dp))
        HiqeoSwitch(checked = checked, onCheckedChange = null)
    }
}

private const val ACCORDION_MS = 260
