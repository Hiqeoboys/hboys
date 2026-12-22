package id.nama.hiqeo.core.push

import id.nama.hiqeo.feature.safety.domain.evaluateSosNearbyRadius
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable

const val TYPE_SOS = "sos"
const val TYPE_SOS_NEARBY = "sos_nearby"
const val TYPE_CONTACT_REQUEST = "emergency_contact_request"
const val TYPE_COMMUNITY_CHAT = "community_chat"
const val TYPE_COMMUNITY_MENTION = "community_mention"
const val TYPE_FRIEND_REQUEST = "friend_request"

const val CHANNEL_COMMUNITY = "hiqeo_community_messages"
const val CHANNEL_MENTIONS = "hiqeo_mentions"
const val CHANNEL_SOCIAL_PREP = "hiqeo_social_prep"

/** Tujuan ketukan notifikasi push atau baris inbox. Dikirim lewat extra intent sebagai teks [wire]. */
sealed interface AppRoute {
    val wire: String

    data class Community(val communityId: String) : AppRoute {
        override val wire get() = "community:$communityId"
    }

    data object Friends : AppRoute {
        override val wire = "friends"
    }

    data object Contacts : AppRoute {
        override val wire = "contacts"
    }

    data object Notifications : AppRoute {
        override val wire = "notifications"
    }

    companion object {
        fun parse(raw: String?): AppRoute? = when {
            raw == null -> null
            raw.startsWith("community:") -> raw.removePrefix("community:").takeIf { it.isNotBlank() }?.let(::Community)
            raw == Friends.wire -> Friends
            raw == Contacts.wire -> Contacts
            raw == Notifications.wire -> Notifications
            else -> null
        }
    }
}

/** Peringatan SOS dari push (`sos` = saya kontak daruratnya, `sos_nearby` = pendaki ≤ 5 km). */
@Serializable
data class SosAlert(
    val sosId: String,
    val type: String,
    val title: String,
    val body: String,
    val senderName: String? = null,
    val lat: Double? = null,
    val lon: Double? = null,
    val distanceM: Double? = null,
    val batteryPct: Int? = null,
    val timeHhmm: String? = null,
    val mountainName: String? = null,
)

sealed interface PushAction {
    data class Sos(val alert: SosAlert) : PushAction
    data class ContactRequest(val title: String, val body: String) : PushAction

    /** [tag] menentukan id notifikasi (satu per ruang/permintaan); [dedupKey] mencegah pesan yang sama tampil dua kali. */
    data class Social(val channel: String, val tag: String, val title: String, val body: String, val route: AppRoute, val dedupKey: String?) : PushAction
    data object Ignore : PushAction
}

/**
 * Payload FCM backend selalu data-only (services/fcm.ts), jadi semua keputusan tampil ada di sini.
 * Tipe sosial (komunitas, sebutan, teman) diputuskan [decideSocialPush]; di sini tipe itu diabaikan.
 */
fun decidePush(data: Map<String, String>, myUserId: String?, deviceLocation: () -> Pair<Double, Double>?): PushAction {
    val type = when (data["type"]) {
        "sos", "sos_alert" -> TYPE_SOS
        TYPE_SOS_NEARBY -> TYPE_SOS_NEARBY
        TYPE_CONTACT_REQUEST -> TYPE_CONTACT_REQUEST
        else -> return PushAction.Ignore
    }
    if (type == TYPE_CONTACT_REQUEST) {
        return PushAction.ContactRequest(
            data["title"]?.takeIf { it.isNotBlank() } ?: "Permintaan Kontak Darurat",
            data["body"]?.takeIf { it.isNotBlank() } ?: "Seseorang ingin menjadikanmu kontak darurat.",
        )
    }
    if (myUserId != null && data["sender_id"] == myUserId) return PushAction.Ignore
    val sosId = (data["sosId"] ?: data["sos_id"])?.takeIf { it.isNotBlank() } ?: return PushAction.Ignore
    val lat = data["lat"]?.toDoubleOrNull()
    val lon = data["lon"]?.toDoubleOrNull()
    val distance = data["distance_m"]?.toDoubleOrNull()
    val device = deviceLocation()
    val radius = evaluateSosNearbyRadius(distance, lat, lon, device?.first, device?.second)
    if (type == TYPE_SOS_NEARBY && !radius.isAllowed) return PushAction.Ignore
    return PushAction.Sos(
        SosAlert(
            sosId = sosId,
            type = type,
            title = data["title"]?.takeIf { it.isNotBlank() } ?: if (type == TYPE_SOS) "DARURAT SOS HIQEO" else "DARURAT SOS TERDEKAT",
            body = data["body"]?.takeIf { it.isNotBlank() } ?: "Seseorang butuh bantuan.",
            senderName = data["sender_name"]?.takeIf { it.isNotBlank() },
            lat = lat,
            lon = lon,
            // Jarak dari posisi HP ini lebih baru daripada jarak hitungan server.
            distanceM = radius.computedDistanceM ?: distance,
            batteryPct = data["battery_pct"]?.toIntOrNull(),
            timeHhmm = data["sos_time_hhmm"]?.takeIf { it.isNotBlank() },
            mountainName = (data["mountainName"] ?: data["mountain_name"])?.takeIf { it.isNotBlank() },
        ),
    )
}

private fun Map<String, String>.text(key: String) = this[key]?.trim()?.takeIf { it.isNotEmpty() }

/**
 * Push sosial (komunitas, sebutan, teman); null bila bukan tipe sosial. Server sudah membuang token pengirim dan anggota
 * yang mute; ini lapis kedua seperti Flutter: pesan sendiri, ruang yang dimute lokal (chat dan sebutan), dan ruang yang
 * sedang terbuka di layar tidak ditampilkan. Dedup `message_id` dilakukan pemanggil lewat [PushAction.Social.dedupKey].
 */
fun decideSocialPush(data: Map<String, String>, myUserId: String?, isCommunityMuted: (String) -> Boolean, activeCommunityId: String?): PushAction? {
    val type = when (data.text("type") ?: data.text("kind")) {
        TYPE_COMMUNITY_CHAT, "community_message" -> TYPE_COMMUNITY_CHAT
        TYPE_COMMUNITY_MENTION -> TYPE_COMMUNITY_MENTION
        TYPE_FRIEND_REQUEST -> TYPE_FRIEND_REQUEST
        else -> return null
    }
    if (myUserId != null && data["sender_id"] == myUserId) return PushAction.Ignore
    if (type == TYPE_FRIEND_REQUEST) {
        val friendshipId = data.text("friendshipId")
        return PushAction.Social(
            channel = CHANNEL_SOCIAL_PREP,
            tag = "friend:${friendshipId.orEmpty()}",
            title = data.text("title") ?: "Permintaan Pertemanan Baru",
            body = data.text("body") ?: "Seseorang mengajakmu berteman di Hiqeo.",
            route = AppRoute.Friends,
            dedupKey = friendshipId?.let { "friend:$it" },
        )
    }
    val communityId = data.text("community_id") ?: data.text("room_id") ?: return PushAction.Ignore
    if (isCommunityMuted(communityId) || communityId == activeCommunityId) return PushAction.Ignore
    val room = data.text("room_name") ?: "Komunitas"
    val sender = data.text("sender_name") ?: "Pendaki"
    val text = data.text("message_text") ?: "Pesan baru"
    val mention = type == TYPE_COMMUNITY_MENTION
    return PushAction.Social(
        channel = if (mention) CHANNEL_MENTIONS else CHANNEL_COMMUNITY,
        tag = "community:$communityId",
        title = data.text("title") ?: if (mention) "$sender menyebut Anda di $room" else "$room - $sender",
        body = data.text("body") ?: if (mention) text else "$sender: $text",
        route = AppRoute.Community(communityId),
        dedupKey = data.text("message_id")?.let { "msg:$it" },
    )
}

/** Jembatan service FCM ↔ UI: overlay saat aplikasi di depan, permintaan buka layar kontak dari notifikasi. */
@Singleton
class SafetyAlerts @Inject constructor() {
    @Volatile
    var appInForeground: Boolean = false

    private val mutableAlert = MutableStateFlow<SosAlert?>(null)
    val alert: StateFlow<SosAlert?> = mutableAlert.asStateFlow()

    /** Ruang chat yang sedang tampil (resumed); push untuk ruang ini tidak ditampilkan. */
    @Volatile
    var activeCommunityId: String? = null

    private val mutableRoute = MutableStateFlow<AppRoute?>(null)
    val route: StateFlow<AppRoute?> = mutableRoute.asStateFlow()

    private val seen = ArrayDeque<String>()

    /** Satu SOS (atau satu pesan, kunci `msg:<id>`) hanya diperingatkan sekali per proses; server juga collapse per id. */
    @Synchronized
    fun firstTime(sosId: String): Boolean {
        if (sosId in seen) return false
        seen.addLast(sosId)
        if (seen.size > 50) seen.removeFirst()
        return true
    }

    fun show(alert: SosAlert) {
        mutableAlert.value = alert
    }

    fun dismiss() {
        mutableAlert.value = null
    }

    fun requestRoute(route: AppRoute) {
        mutableRoute.value = route
    }

    fun consumeRoute() {
        mutableRoute.value = null
    }
}
