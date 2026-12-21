package id.nama.hiqeo.feature.notifications.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.NotificationApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.NotificationDto
import id.nama.hiqeo.core.realtime.RealtimeClient
import id.nama.hiqeo.core.realtime.RealtimeEvent
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json

/**
 * Inbox `/v1/notifications` (maks 100, tanpa paginasi). Dimuat ulang saat event WS yang juga menulis inbox:
 * `friendship`, `emergency_contact`, `sos`, `sos_nearby`. Mention komunitas hanya lewat FCM, tidak pernah masuk inbox.
 */
@Singleton
class NotificationsRepository @Inject constructor(
    private val api: NotificationApi,
    private val tokenStore: TokenStore,
    private val json: Json,
    realtime: RealtimeClient,
) {
    private val mutable = MutableStateFlow<List<NotificationDto>>(emptyList())
    val items: StateFlow<List<NotificationDto>> = mutable.asStateFlow()

    init {
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            realtime.events
                .filter { it is RealtimeEvent.Friendship || it is RealtimeEvent.EmergencyContact || it is RealtimeEvent.Sos }
                .collect { runCatching { refresh() } }
        }
    }

    suspend fun refresh(): List<NotificationDto> {
        if (tokenStore.current()?.user == null) return emptyList<NotificationDto>().also { mutable.value = it }
        return apiCall(json) { api.list(100) }.notifications.also { mutable.value = it }
    }

    suspend fun markRead(id: String) {
        mutable.value = mutable.value.map { if (it.id == id) it.copy(isRead = true) else it }
        try {
            apiCall(json) { api.read(id) }
        } catch (_: ApiException) {
            // Tanda baca lokal tetap; server menyusul saat dibaca lagi.
        }
    }

    suspend fun markAllRead() {
        apiCall(json) { api.readAll() }
        mutable.value = mutable.value.map { it.copy(isRead = true) }
    }
}
