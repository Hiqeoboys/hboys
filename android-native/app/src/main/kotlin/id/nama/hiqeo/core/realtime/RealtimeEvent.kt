package id.nama.hiqeo.core.realtime

import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Event yang benar-benar dipublikasikan backend ke `user:<id>` dan `community:<id>`. Event lain diabaikan. */
sealed interface RealtimeEvent {
    data class CommunityMessage(val communityId: String, val message: CommunityMessageDto) : RealtimeEvent
    data class CommunityMessageDeleted(val communityId: String, val messageId: String) : RealtimeEvent
    data object Friendship : RealtimeEvent
    data object EmergencyContact : RealtimeEvent
    data class Sos(val sosId: String, val nearby: Boolean) : RealtimeEvent

    /** Setiap kali koneksi terbuka: layar yang sedang tampil mengambil data yang terlewat lewat REST. */
    data object Reconnected : RealtimeEvent
}

/** Frame rusak, `pong`, atau event tak dikenal menghasilkan null. */
fun parseRealtimeEvent(json: Json, raw: String): RealtimeEvent? {
    val obj = try {
        json.parseToJsonElement(raw) as? JsonObject
    } catch (_: SerializationException) {
        null
    } ?: return null
    fun text(key: String) = (obj[key] as? JsonPrimitive)?.takeIf { it.isString }?.content?.takeIf { it.isNotBlank() }
    return when (text("event")) {
        "community_message" -> {
            val communityId = text("communityId") ?: return null
            val message = obj["message"] ?: return null
            try {
                RealtimeEvent.CommunityMessage(communityId, json.decodeFromJsonElement(CommunityMessageDto.serializer(), message))
            } catch (_: SerializationException) {
                null
            } catch (_: IllegalArgumentException) {
                null
            }
        }
        "community_message_deleted" -> RealtimeEvent.CommunityMessageDeleted(text("communityId") ?: return null, text("messageId") ?: return null)
        "friendship" -> RealtimeEvent.Friendship
        "emergency_contact" -> RealtimeEvent.EmergencyContact
        "sos" -> RealtimeEvent.Sos(text("sosId") ?: return null, nearby = false)
        "sos_nearby" -> RealtimeEvent.Sos(text("sosId") ?: return null, nearby = true)
        else -> null
    }
}
