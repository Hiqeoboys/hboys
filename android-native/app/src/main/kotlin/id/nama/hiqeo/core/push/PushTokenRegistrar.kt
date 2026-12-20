package id.nama.hiqeo.core.push

import id.nama.hiqeo.core.network.AnonymousDeviceRequest
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.DeviceLocationRequest
import id.nama.hiqeo.core.network.FcmTokenDeleteRequest
import id.nama.hiqeo.core.network.FcmTokenRequest
import id.nama.hiqeo.core.network.PresenceApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.feature.safety.domain.SosFix
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json

/**
 * Mendaftarkan perangkat supaya bisa menerima push SOS: token FCM milik akun (`/v1/notifications/fcm-token`),
 * atau perangkat anonim untuk tamu. Galat jaringan diabaikan; pendaftaran diulang saat aplikasi dibuka lagi.
 * [fcmToken] null bila Firebase belum dikonfigurasi, dan semua fungsi lalu tidak melakukan apa-apa.
 */
class PushTokenRegistrar(
    private val api: PresenceApi,
    private val json: Json,
    private val userId: () -> String?,
    private val fcmToken: suspend () -> String?,
    private val deviceId: suspend () -> String,
    private val lastLocation: suspend () -> SosFix?,
    private val clock: () -> Instant = Instant::now,
) {
    private val mutex = Mutex()
    private var lastLocationSync: Instant? = null

    suspend fun register(token: String? = null) = mutex.withLock { registerLocked(token, null) }

    /** Saat logout, sebelum sesi dihapus (DELETE butuh token akses). */
    suspend fun unregister() = mutex.withLock {
        val token = fcmToken() ?: return@withLock
        ignoreApiErrors { api.deleteToken(FcmTokenDeleteRequest(token)) }
        lastLocationSync = null
    }

    /**
     * Server memilih penerima SOS dari lokasi ≤ 2 jam dalam radius 5 km, jadi lokasi dikirim saat aplikasi dibuka
     * dan selama tracking, maksimal tiap 10 menit. Tamu: lokasi ikut pendaftaran perangkat anonim.
     */
    suspend fun syncDeviceLocation(fix: SosFix? = null) = mutex.withLock {
        val now = clock()
        lastLocationSync?.let { if (Duration.between(it, now) < LOCATION_MIN_GAP) return@withLock }
        val token = fcmToken() ?: return@withLock
        val location = fix ?: lastLocation() ?: return@withLock
        val ok = if (userId() != null) {
            ignoreApiErrors { api.deviceLocation(DeviceLocationRequest(location.lat, location.lon, location.accuracyM?.takeIf { it <= 5000 })) }
        } else {
            registerLocked(token, location)
        }
        if (ok) lastLocationSync = now
    }

    private suspend fun registerLocked(token: String?, location: SosFix?): Boolean {
        val fcm = token ?: fcmToken() ?: return false
        return if (userId() != null) {
            ignoreApiErrors { api.registerToken(FcmTokenRequest(fcm, PLATFORM, deviceId())) }
        } else {
            val fix = location ?: lastLocation()
            ignoreApiErrors {
                api.registerAnonymousDevice(AnonymousDeviceRequest(deviceId(), fcm, PLATFORM, fix?.lat, fix?.lon, fix?.accuracyM?.takeIf { it <= 5000 }))
            }
        }
    }

    private suspend fun ignoreApiErrors(block: suspend () -> Unit): Boolean = try {
        apiCall(json) { block() }
        true
    } catch (_: ApiException) {
        false
    }

    companion object {
        const val PLATFORM = "android"
        val LOCATION_MIN_GAP: Duration = Duration.ofMinutes(10)
    }
}
