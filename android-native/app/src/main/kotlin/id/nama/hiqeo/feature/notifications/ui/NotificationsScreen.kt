package id.nama.hiqeo.feature.notifications.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.auth.TokenStore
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
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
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

    init {
        refresh()
    }

    private fun guard(block: suspend () -> Unit) {
        viewModelScope.launch {
            mutableMessage.value = try {
                block()
                null
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Tidak ada koneksi internet." else e.message
            }
        }
    }

    fun refresh() = guard { repository.refresh() }

    fun markAllRead() = guard { repository.markAllRead() }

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

private val STAMP = DateTimeFormatter.ofPattern("d MMM, HH:mm")

@Composable
fun NotificationsScreen(onBack: () -> Unit, onRoute: (AppRoute) -> Unit, viewModel: NotificationsViewModel = hiltViewModel()) {
    val items by viewModel.items.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Notifikasi", onBack)
        Row(Modifier.fillMaxWidth().padding(horizontal = HiqeoSpacing.lg), verticalAlignment = Alignment.CenterVertically) {
            Text(message.orEmpty(), Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            TextButton(onClick = viewModel::markAllRead, enabled = items.any { !it.isRead }) { Text("Tandai semua dibaca") }
        }
        LazyColumn(contentPadding = PaddingValues(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            if (items.isEmpty()) item { Text("Belum ada notifikasi.", color = colors.textSecondary) }
            items(items, key = { it.id }) { item ->
                GlassSurface(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Buka notifikasi") { viewModel.open(item, onRoute) }) {
                    Row(Modifier.padding(HiqeoSpacing.md), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(item.title ?: "Notifikasi", style = MaterialTheme.typography.titleSmall)
                            item.body?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, maxLines = 3) }
                            parseServerInstant(item.createdAt)?.let {
                                Text(it.atZone(ZoneId.systemDefault()).format(STAMP), style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
                            }
                        }
                        if (!item.isRead) Box(Modifier.size(10.dp).clip(CircleShape).background(colors.notificationBadge).semantics { contentDescription = "Belum dibaca" })
                    }
                }
            }
        }
    }
}
