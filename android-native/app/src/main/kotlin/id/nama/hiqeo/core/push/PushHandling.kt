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
    data object Ignore : PushAction
}

/**
 * Payload FCM backend selalu data-only (services/fcm.ts), jadi semua keputusan tampil ada di sini.
 * Tipe selain safety (komunitas, sebutan, teman) belum ditampilkan: mute dan anti-pesan-sendiri menyusul di Fase 5.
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
    if (type == TYPE_SOS_NEARBY) {
        val device = deviceLocation()
        if (!evaluateSosNearbyRadius(distance, lat, lon, device?.first, device?.second).isAllowed) return PushAction.Ignore
    }
    return PushAction.Sos(
        SosAlert(
            sosId = sosId,
            type = type,
            title = data["title"]?.takeIf { it.isNotBlank() } ?: if (type == TYPE_SOS) "DARURAT SOS HIQEO" else "DARURAT SOS TERDEKAT",
            body = data["body"]?.takeIf { it.isNotBlank() } ?: "Seseorang butuh bantuan.",
            senderName = data["sender_name"]?.takeIf { it.isNotBlank() },
            lat = lat,
            lon = lon,
            distanceM = distance,
            batteryPct = data["battery_pct"]?.toIntOrNull(),
            timeHhmm = data["sos_time_hhmm"]?.takeIf { it.isNotBlank() },
            mountainName = (data["mountainName"] ?: data["mountain_name"])?.takeIf { it.isNotBlank() },
        ),
    )
}

/** Jembatan service FCM ↔ UI: overlay saat aplikasi di depan, permintaan buka layar kontak dari notifikasi. */
@Singleton
class SafetyAlerts @Inject constructor() {
    @Volatile
    var appInForeground: Boolean = false

    private val mutableAlert = MutableStateFlow<SosAlert?>(null)
    val alert: StateFlow<SosAlert?> = mutableAlert.asStateFlow()

    private val mutableOpenContacts = MutableStateFlow(false)
    val openContacts: StateFlow<Boolean> = mutableOpenContacts.asStateFlow()

    private val seen = ArrayDeque<String>()

    /** Satu SOS hanya diperingatkan sekali per proses (server juga collapse per sos_id). */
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

    fun requestOpenContacts() {
        mutableOpenContacts.value = true
    }

    fun consumeOpenContacts() {
        mutableOpenContacts.value = false
    }
}
