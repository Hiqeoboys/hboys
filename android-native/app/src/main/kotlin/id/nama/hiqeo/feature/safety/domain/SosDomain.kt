package id.nama.hiqeo.feature.safety.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import java.time.Duration
import java.time.Instant
import kotlin.math.abs

// Port 1:1 dari app/lib/features/safety/domain (sos_category, sos_trigger_controller, sos_status_tracker, sos_radius_guard).

/** Kategori disimpan sebagai kode (kolom `category_code`, field `category`), bukan teks. */
enum class SosCategory(val code: Int, val label: String) {
    Injury(1, "Cedera"),
    Lost(2, "Tersesat"),
    Weather(3, "Cuaca ekstrem"),
    Medical(4, "Medis"),
    Other(9, "Darurat");

    companion object {
        fun fromCode(code: Int): SosCategory = entries.firstOrNull { it.code == code } ?: Other
    }
}

const val SOS_COUNTDOWN_SECONDS = 5L

enum class SosTriggerState { Idle, Holding, Countdown, Triggered, Cancelled }

/**
 * Tahan lalu hitung mundur dengan opsi batal. Setelah hitung mundur mulai, melepas jari TIDAK membatalkan;
 * pengguna harus menekan batal. Waktu disuntikkan agar mudah diuji.
 */
class SosTriggerController(
    val holdDuration: Duration = Duration.ofSeconds(3),
    val countdownDuration: Duration = Duration.ofSeconds(SOS_COUNTDOWN_SECONDS),
) {
    var state: SosTriggerState = SosTriggerState.Idle
        private set
    private var holdStart: Instant? = null
    private var countdownStart: Instant? = null

    fun holdStarted(now: Instant) {
        if (state == SosTriggerState.Idle || state == SosTriggerState.Cancelled) {
            state = SosTriggerState.Holding
            holdStart = now
        }
    }

    fun holdReleased() {
        if (state == SosTriggerState.Holding) {
            state = SosTriggerState.Idle
            holdStart = null
        }
    }

    /** Dipanggil berkala (mis. tiap 100 ms) untuk memajukan state. */
    fun tick(now: Instant): SosTriggerState {
        val hold = holdStart
        val countdown = countdownStart
        if (state == SosTriggerState.Holding && hold != null && Duration.between(hold, now) >= holdDuration) {
            if (countdownDuration <= Duration.ZERO) {
                state = SosTriggerState.Triggered
            } else {
                state = SosTriggerState.Countdown
                countdownStart = now
            }
        } else if (state == SosTriggerState.Countdown && countdown != null && Duration.between(countdown, now) >= countdownDuration) {
            state = SosTriggerState.Triggered
        }
        return state
    }

    fun countdownRemaining(now: Instant): Duration? {
        if (state != SosTriggerState.Countdown) return null
        val left = countdownDuration - Duration.between(countdownStart, now)
        return if (left.isNegative) Duration.ZERO else left
    }

    fun cancel() {
        if (state == SosTriggerState.Holding || state == SosTriggerState.Countdown || state == SosTriggerState.Triggered) {
            state = SosTriggerState.Cancelled
            holdStart = null
            countdownStart = null
        }
    }

    fun reset() {
        state = SosTriggerState.Idle
        holdStart = null
        countdownStart = null
    }
}

/** Tahap pengiriman SOS, berurutan dari yang paling lemah. */
enum class SosDeliveryStage { SavedLocally, SentToPeers, AcknowledgedByMember, ForwardedToServer, DeliveredToEmergencyContact }

/**
 * Tahap yang BENAR-BENAR tercapai. UI hanya boleh menampilkan klaim yang didukung tahap ini (status SOS harus jujur).
 * Versi Kotlin imutabel supaya aman disimpan di StateFlow; [mark] mengembalikan salinan.
 */
data class SosStatusTracker(val reachedStages: Set<SosDeliveryStage> = emptySet(), val peerCount: Int = 0) {
    fun mark(stage: SosDeliveryStage, peers: Int? = null) =
        SosStatusTracker(reachedStages + stage, if (peers != null && peers > peerCount) peers else peerCount)

    fun reached(stage: SosDeliveryStage) = stage in reachedStages

    val highest: SosDeliveryStage? get() = reachedStages.maxByOrNull { it.ordinal }

    /** SOS sudah keluar dari perangkat/rombongan (server atau kontak darurat). */
    val leftTheGroup: Boolean get() = reached(SosDeliveryStage.ForwardedToServer) || reached(SosDeliveryStage.DeliveredToEmergencyContact)

    /** Hanya saat ini UI boleh menulis "sampai ke kontak darurat". */
    val mayClaimDeliveredToContact: Boolean get() = reached(SosDeliveryStage.DeliveredToEmergencyContact)
}

/** Batas keras radius notifikasi SOS sekitar (tepat 5,0 km). */
const val SOS_NEARBY_MAX_RADIUS_M = 5000.0

enum class SosNearbyRadiusVerdict { Allowed, RejectedPayloadTooFar, RejectedDeviceTooFar, RejectedUnverifiable }

data class SosNearbyRadiusResult(val verdict: SosNearbyRadiusVerdict, val computedDistanceM: Double? = null) {
    val isAllowed: Boolean get() = verdict == SosNearbyRadiusVerdict.Allowed
}

fun isValidGeoCoord(lat: Double?, lon: Double?): Boolean {
    if (lat == null || lon == null || !lat.isFinite() || !lon.isFinite()) return false
    if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) return false
    return !(abs(lat) < 0.0001 && abs(lon) < 0.0001)
}

/** Pertahanan lapis kedua di klien: tolak `sos_nearby` bila jarak server atau jarak GPS perangkat > 5.000 m. */
fun evaluateSosNearbyRadius(
    payloadDistanceM: Double?,
    senderLat: Double?,
    senderLon: Double?,
    deviceLat: Double?,
    deviceLon: Double?,
    maxRadiusM: Double = SOS_NEARBY_MAX_RADIUS_M,
): SosNearbyRadiusResult {
    if (payloadDistanceM != null && (!payloadDistanceM.isFinite() || payloadDistanceM < 0.0 || payloadDistanceM > maxRadiusM)) {
        return SosNearbyRadiusResult(SosNearbyRadiusVerdict.RejectedPayloadTooFar, payloadDistanceM.takeIf { it.isFinite() })
    }
    if (isValidGeoCoord(senderLat, senderLon) && isValidGeoCoord(deviceLat, deviceLon)) {
        val dist = distanceMeters(LatLng(senderLat!!, senderLon!!), LatLng(deviceLat!!, deviceLon!!))
        if (!dist.isFinite() || dist > maxRadiusM) {
            return SosNearbyRadiusResult(SosNearbyRadiusVerdict.RejectedDeviceTooFar, dist.takeIf { it.isFinite() })
        }
        return SosNearbyRadiusResult(SosNearbyRadiusVerdict.Allowed, dist)
    }
    if (payloadDistanceM != null) return SosNearbyRadiusResult(SosNearbyRadiusVerdict.Allowed, payloadDistanceM)
    return SosNearbyRadiusResult(SosNearbyRadiusVerdict.RejectedUnverifiable)
}
