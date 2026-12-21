package id.nama.hiqeo.feature.history.data

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.BackupApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.PutBackupRequest
import id.nama.hiqeo.core.plus.isActivePlus
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.isSessionValidForPersistence
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json

sealed interface BackupNowResult {
    data class Success(val uploaded: Int, val restored: Int, val skippedOversized: Int = 0) : BackupNowResult
    data object NotSignedIn : BackupNowResult
    data object RequiresPlus : BackupNowResult
    data object Offline : BackupNowResult
    data class Failed(val message: String) : BackupNowResult
}

/**
 * Backup cloud sesi ke `/v1/backups/sessions` (K8 = a).
 * Memakai [isActivePlus] (tanpa masa tenggang 3 hari) supaya selaras dengan gerbang server `requireHiqeoPlus`.
 * Bila server menjawab `403 HIQEO_PLUS_REQUIRED`, percobaan dihentikan sampai status Plus profil berubah.
 */
class CloudBackupSyncer(
    private val api: BackupApi,
    private val repository: TrackingRepository,
    private val json: Json,
    private val prefs: AccountPrefs,
    private val currentUser: () -> ProfileDto?,
    private val isWifiConnected: () -> Boolean,
    private val hasInternet: () -> Boolean,
    private val deviceName: () -> String,
    private val clock: () -> Instant = Instant::now,
) {
    private val mutex = Mutex()
    private var blockedPlusSignature: String? = null

    /** Dipanggil setelah sesi selesai tersinkron ke `/v1/hikes/sync`. Best-effort, tidak melempar. */
    suspend fun backupSessionAfterSync(session: TrackingSession): Boolean = mutex.withLock {
        if (session.status != TrackingSessionStatus.Completed) return false
        val user = currentUser() ?: return false
        val sig = plusSignature(user)
        if (!isUserActivePlus(user) || blockedPlusSignature == sig) return false
        if (!prefs.isBackupAuto(user.id)) return false
        val wifiOnly = prefs.isBackupWifiOnly(user.id)
        if (wifiOnly && !isWifiConnected()) return false
        if (!wifiOnly && !hasInternet()) return false

        val points = repository.points(session.id)
        val encoded = encodeSessionBundleWithinLimits(session, points) ?: return false
        return try {
            uploadBundle(session, encoded)
            prefs.setLastBackupAt(user.id, clock())
            true
        } catch (e: ApiException) {
            if (e.isPlusRequired()) blockedPlusSignature = sig
            false
        }
    }

    /**
     * Pulihkan backup cloud saat login, dipanggil **setelah** `HistoryHydrator.hydrate()` selesai.
     * Melewati sesi yang sudah cocok (id/`local_uuid` atau waktu mulai ±5 detik lewat matcher [HistoryHydrator]).
     */
    suspend fun restoreOnLogin(): Int = mutex.withLock {
        val user = currentUser() ?: return 0
        val sig = plusSignature(user)
        if (!isUserActivePlus(user) || blockedPlusSignature == sig) return 0
        return try {
            val remote = apiCall(json) { api.list() }.backups
            if (currentUser()?.id != user.id) return 0
            restoreMissing(user.id, remote)
        } catch (e: ApiException) {
            if (e.isPlusRequired()) blockedPlusSignature = sig
            0
        }
    }

    /** Dipicu manual dari tombol "Cadangkan sekarang" di Pengaturan (mengabaikan aturan hanya Wi-Fi). */
    suspend fun backupNow(): BackupNowResult = mutex.withLock {
        val user = currentUser() ?: return BackupNowResult.NotSignedIn
        val sig = plusSignature(user)
        if (!isUserActivePlus(user) || blockedPlusSignature == sig) return BackupNowResult.RequiresPlus
        if (!hasInternet()) return BackupNowResult.Offline

        val remote = try {
            apiCall(json) { api.list() }.backups
        } catch (e: ApiException) {
            if (e.isPlusRequired()) {
                blockedPlusSignature = sig
                return BackupNowResult.RequiresPlus
            }
            return if (e.statusCode == 0 || e.statusCode == 504) BackupNowResult.Offline else BackupNowResult.Failed(e.message ?: "Gagal memuat daftar cadangan.")
        }
        if (currentUser()?.id != user.id) return BackupNowResult.NotSignedIn

        val restored = restoreMissing(user.id, remote)
        val remoteIds = remote.map { it.sessionId }.toHashSet()
        val localCompleted = repository.watchSessions().first().filter { it.status == TrackingSessionStatus.Completed }

        var uploaded = 0
        var skippedOversized = 0
        for (session in localCompleted) {
            if (session.id in remoteIds || session.effectiveLocalUuid in remoteIds) continue
            val encoded = encodeSessionBundleWithinLimits(session, repository.points(session.id))
            if (encoded == null) {
                skippedOversized++
                continue
            }
            try {
                uploadBundle(session, encoded)
                uploaded++
            } catch (e: ApiException) {
                if (e.isPlusRequired()) {
                    blockedPlusSignature = sig
                    return BackupNowResult.RequiresPlus
                }
                return if (e.statusCode == 0 || e.statusCode == 504) {
                    BackupNowResult.Offline
                } else {
                    BackupNowResult.Failed(e.message ?: "Gagal mengunggah cadangan.")
                }
            }
        }
        prefs.setLastBackupAt(user.id, clock())
        BackupNowResult.Success(uploaded = uploaded, restored = restored, skippedOversized = skippedOversized)
    }

    private suspend fun restoreMissing(
        userId: String,
        remote: List<id.nama.hiqeo.core.network.dto.BackupSessionItemDto>,
    ): Int {
        val local = repository.watchSessions().first().toMutableList()
        var restored = 0
        for (item in remote) {
            val decoded = decodeSessionBundle(item.bundleGzipB64) ?: continue
            if (!isSessionValidForPersistence(decoded.session)) continue
            val candidate = decoded.session.copy(ownerUserId = userId, syncStatus = TrackingSession.SYNC_SYNCED)
            val alreadyLocal = local.any { it.id == item.sessionId || it.effectiveLocalUuid == item.sessionId } ||
                HistoryHydrator.findMatching(local, candidate, matchMovingSeconds = false) != null
            if (alreadyLocal) continue
            repository.saveSession(candidate)
            decoded.points.forEach { repository.addPoint(candidate.id, it) }
            local += candidate
            restored++
        }
        return restored
    }

    private suspend fun uploadBundle(session: TrackingSession, encoded: EncodedSessionBundle) {
        val request = PutBackupRequest(
            activityType = TrackingSession.normalizeActivityType(session.activityType),
            startedAt = session.startedAtUtc.toString(),
            endedAt = session.endedAtUtc?.toString(),
            bundleGzipB64 = encoded.gzipBase64,
            bundleBytes = encoded.byteLength,
            deviceName = deviceName().trim().take(120).ifEmpty { null },
        )
        apiCall(json) { api.put(session.id, request) }
    }

    private fun isUserActivePlus(user: ProfileDto): Boolean =
        isActivePlus(user.isPlus, user.plusPlanId, user.plusExpiresAt, clock())

    private fun plusSignature(user: ProfileDto): String =
        "${user.id}|${user.isPlus}|${user.plusPlanId.orEmpty()}|${user.plusExpiresAt.orEmpty()}"

    private fun ApiException.isPlusRequired(): Boolean = statusCode == 403 && code == CODE_PLUS_REQUIRED

    companion object {
        const val CODE_PLUS_REQUIRED = "HIQEO_PLUS_REQUIRED"
    }
}
