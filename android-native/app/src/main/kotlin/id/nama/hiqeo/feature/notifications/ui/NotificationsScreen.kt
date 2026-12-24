package id.nama.hiqeo.feature.notifications.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.format.formatDayMonth
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.NotificationDto
import id.nama.hiqeo.core.push.AppRoute
import id.nama.hiqeo.core.push.PushAction
import id.nama.hiqeo.core.push.SafetyAlerts
import id.nama.hiqeo.core.push.decidePush
import id.nama.hiqeo.feature.notifications.data.NotificationsRepository
import id.nama.hiqeo.feature.safety.application.SosLocationProvider
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.HiqeoPullToRefresh
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.SkeletonRow
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.components.layeredShadow
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

@Serializable
object NotifikasiRoute

/** Tujuan ketukan baris inbox (port `notifications_page.dart`); SOS ditampilkan sebagai overlay, bukan rute. */
fun inboxRoute(item: NotificationDto): AppRoute? = when (item.type) {
    "friend_request" -> AppRoute.Friends
    "emergency_contact_request", "emergency_contact" -> AppRoute.Contacts
    "community_chat", "community_mention" -> item.roomId?.let(AppRoute::Community)
    else -> when ((item.data?.get("route") as? JsonPrimitive)?.contentOrNull?.trim()) {
        "/teman" -> AppRoute.Friends
        else -> null
    }
}

private fun NotificationDto.pushData(): Map<String, String> = buildMap {
    data?.forEach { (key, value) -> (value as? JsonPrimitive)?.contentOrNull?.let { put(key, it) } }
    put("type", type)
    title?.let { put("title", it) }
    body?.let { put("body", it) }
    if (!containsKey("sosId") && !containsKey("sos_id")) targetId?.let { put("sos_id", it) }
}

@HiltViewModel
class NotificationsViewModel @Inject constructor(
    private val repository: NotificationsRepository,
    private val alerts: SafetyAlerts,
    private val location: SosLocationProvider,
    private val tokenStore: TokenStore,
) : ViewModel() {
    val items: StateFlow<List<NotificationDto>> = repository.items
    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()
    private val mutableLoading = MutableStateFlow(true)
    val loading: StateFlow<Boolean> = mutableLoading.asStateFlow()

    /** Kegagalan memuat terakhir; layar menampilkannya sebagai keadaan galat hanya saat daftar kosong. */
    private val mutableLoadError = MutableStateFlow<String?>(null)
    val loadError: StateFlow<String?> = mutableLoadError.asStateFlow()

    val userId: StateFlow<String?> = tokenStore.session.map { it?.user?.id }.stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user?.id)

    init {
        // Juga berjalan saat tamu kembali dari halaman masuk.
        viewModelScope.launch { userId.filterNotNull().collect { refresh() } }
    }

    private suspend fun attempt(block: suspend () -> Unit): String? = try {
        block()
        null
    } catch (e: ApiException) {
        if (e.statusCode == 0) "Tidak ada koneksi internet." else e.message
    }

    fun refresh() {
        mutableLoading.value = true
        viewModelScope.launch {
            mutableLoadError.value = attempt { repository.refresh() }
            mutableLoading.value = false
        }
    }

    fun messageShown() {
        mutableMessage.value = null
    }

    fun loadErrorShown() {
        mutableLoadError.value = null
    }

    fun markAllRead() {
        viewModelScope.launch { mutableMessage.value = attempt { repository.markAllRead() } }
    }

    /** Menandai dibaca lalu memberi tahu layar rute tujuan; SOS memakai keputusan yang sama dengan push (radius 5 km). */
    fun open(item: NotificationDto, navigate: (AppRoute) -> Unit) {
        viewModelScope.launch {
            if (!item.isRead) repository.markRead(item.id)
            if (item.type == "sos" || item.type == "sos_alert" || item.type == "sos_nearby") {
                val device = location.lastKnown()?.let { it.lat to it.lon }
                when (val action = decidePush(item.pushData(), tokenStore.current()?.user?.id) { device }) {
                    is PushAction.Sos -> alerts.show(action.alert)
                    else -> mutableMessage.value = "SOS ini sudah di luar radius 5 km atau tidak lagi aktif."
                }
                return@launch
            }
            inboxRoute(item)?.let(navigate)
        }
    }
}

private class Category(@param:DrawableRes val icon: Int, val accent: Color, val label: String)

private fun categoryOf(type: String, c: HiqeoColors): Category = when (type) {
    "sos_nearby" -> Category(R.drawable.ic_material_warning_amber, c.warning, "SOS Terdekat")
    "sos", "sos_alert" -> Category(R.drawable.ic_material_warning_amber, c.warning, "Darurat SOS")
    "friend_request" -> Category(R.drawable.ic_material_person_add_alt_1, c.primary, "Pertemanan")
    "emergency_contact_request" -> Category(R.drawable.ic_material_health_and_safety, c.warningText, "Kontak darurat")
    else -> Category(R.drawable.ic_material_notifications_none, c.primary, "Info sistem")
}

/** `_relativeTime`: menit, jam, dan hari terakhir; setelah seminggu tampil tanggalnya. */
internal fun relativeTime(at: Instant, now: Instant, zone: ZoneId): String {
    val age = Duration.between(at, now)
    return when {
        age.toMinutes() < 1 -> "Baru saja"
        age.toHours() < 1 -> "${age.toMinutes()} mnt lalu"
        age.toDays() < 1 -> "${age.toHours()} jam lalu"
        age.toDays() == 1L -> "Kemarin"
        age.toDays() < 7 -> "${age.toDays()} hari lalu"
        else -> formatDayMonth(at.atZone(zone).toLocalDate())
    }
}

/** Port `NotificationsPage`: kartu per notifikasi dengan warna kategori; tarik ke bawah untuk memuat ulang. */
@Composable
fun NotificationsScreen(onBack: () -> Unit, onRoute: (AppRoute) -> Unit, onSignIn: () -> Unit, viewModel: NotificationsViewModel = hiltViewModel()) {
    val userId by viewModel.userId.collectAsStateWithLifecycle()
    if (userId == null) {
        Column(Modifier.fillMaxSize().safeDrawingPadding()) {
            BackTopBar("Notifikasi", onBack)
            HiqeoStateView(
                R.drawable.ic_material_notifications_none,
                "Masuk untuk melihat notifikasi",
                "Permintaan teman, kontak darurat, dan info SOS dikirim ke akunmu.",
                Modifier.padding(HiqeoSpacing.lg),
                actionLabel = "Masuk",
                onAction = onSignIn,
            )
        }
        return
    }
    val items by viewModel.items.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    val loading by viewModel.loading.collectAsStateWithLifecycle()
    val loadError by viewModel.loadError.collectAsStateWithLifecycle()
    SnackbarEffect(message, viewModel::messageShown)
    SnackbarEffect(loadError?.takeIf { items.isNotEmpty() }, viewModel::loadErrorShown)
    NotificationsContent(items, loading, loadError, onBack, viewModel::refresh, viewModel::markAllRead) { viewModel.open(it, onRoute) }
}

@Composable
internal fun NotificationsContent(
    items: List<NotificationDto>,
    loading: Boolean,
    loadError: String?,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onMarkAllRead: () -> Unit,
    onOpen: (NotificationDto) -> Unit,
) {
    val c = LocalHiqeoColors.current
    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))) {
        BackTopBar(
            "Notifikasi",
            onBack,
            trailing = if (items.any { !it.isRead }) ({ HiqeoTextButton("Baca semua", onMarkAllRead, color = c.primary, contentPadding = PaddingValues(horizontal = 8.dp)) }) else null,
        )
        if (loading && items.isEmpty()) {
            HiqeoSkeleton(Modifier.hiqeoContentWidth().padding(start = HiqeoSpacing.lg, top = HiqeoSpacing.sm, end = HiqeoSpacing.lg), spacing = HiqeoSpacing.sm) {
                repeat(6) { SkeletonRow(42.dp, Modifier.border(1.dp, c.hairline, RoundedCornerShape(20.dp)).padding(14.dp)) }
            }
            return@Column
        }
        HiqeoPullToRefresh(loading, onRefresh, Modifier.fillMaxSize()) {
            LazyColumn(
                Modifier.fillMaxSize().hiqeoContentWidth(),
                contentPadding = PaddingValues(
                    start = HiqeoSpacing.lg,
                    top = if (items.isEmpty()) 64.dp else HiqeoSpacing.sm,
                    end = HiqeoSpacing.lg,
                    bottom = 24.dp + WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding(),
                ),
                verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
            ) {
                if (items.isEmpty()) {
                    item(key = "empty") {
                        if (loadError != null) {
                            HiqeoStateView(R.drawable.ic_material_cloud_off, "Gagal memuat notifikasi", loadError, actionLabel = "Coba lagi", onAction = onRefresh, isError = true)
                        } else {
                            HiqeoStateView(R.drawable.ic_material_notifications_none, "Belum ada notifikasi", "Permintaan teman, kontak darurat, dan info SOS akan muncul di sini.")
                        }
                    }
                }
                items(items, key = { it.id }) { NotificationCard(it) { onOpen(it) } }
            }
        }
    }
}

@Composable
private fun NotificationCard(item: NotificationDto, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val category = categoryOf(item.type, c)
    val unread = !item.isRead
    val shape = RoundedCornerShape(20.dp)
    val fill = if (unread) category.accent.copy(alpha = if (c.isDark) 0.10f else 0.055f).compositeOver(c.surface) else c.surface.copy(alpha = if (c.isDark) 0.62f else 0.78f)
    val time = remember(item.createdAt) { parseServerInstant(item.createdAt)?.let { relativeTime(it, Instant.now(), ZoneId.systemDefault()) }.orEmpty() }
    Row(
        Modifier
            .fillMaxWidth()
            .then(
                if (unread) {
                    Modifier
                        .layeredShadow(
                            shape,
                            Shadow(radius = 14.dp, color = category.accent.copy(alpha = if (c.isDark) 0.16f else 0.10f), offset = DpOffset(0.dp, 4.dp)),
                            Shadow(radius = 6.dp, color = Color.Black.copy(alpha = if (c.isDark) 0.22f else 0.04f), offset = DpOffset(0.dp, 2.dp)),
                        )
                } else Modifier,
            )
            .clip(shape)
            .background(fill)
            .border(if (unread) 1.2.dp else 1.dp, if (unread) category.accent.copy(alpha = if (c.isDark) 0.48f else 0.38f) else c.hairline, shape)
            .clickable(onClickLabel = "Buka notifikasi", role = Role.Button, onClick = onClick)
            .semantics { stateDescription = if (unread) "Belum dibaca" else "Sudah dibaca" }
            .padding(start = 14.dp, top = 14.dp, end = 16.dp, bottom = 14.dp),
    ) {
        Box(
            Modifier.size(42.dp).background(category.accent.copy(alpha = if (!unread) 0.08f else if (c.isDark) 0.20f else 0.14f), CircleShape),
            contentAlignment = Alignment.Center,
        ) { Icon(painterResource(category.icon), null, Modifier.size(20.dp), tint = if (unread) category.accent else c.textSecondary) }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    category.label,
                    Modifier.weight(1f),
                    style = type.labelSmall.copy(fontWeight = FontWeight.Bold),
                    color = if (unread) category.accent else c.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.width(8.dp))
                Text(time, style = type.labelSmall, color = c.textSecondary)
                if (unread) {
                    Spacer(Modifier.width(6.dp))
                    Box(Modifier.size(8.dp).background(category.accent, CircleShape))
                }
            }
            Spacer(Modifier.height(4.dp))
            Text(
                item.title ?: "Notifikasi",
                style = type.titleSmall.copy(fontWeight = if (unread) FontWeight.Bold else FontWeight.Medium),
                color = c.textPrimary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (!item.body.isNullOrBlank()) {
                Spacer(Modifier.height(3.dp))
                Text(
                    item.body,
                    style = type.bodySmall.copy(lineHeight = 1.35.em),
                    color = if (unread) c.textPrimary.copy(alpha = 0.86f) else c.textSecondary,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
