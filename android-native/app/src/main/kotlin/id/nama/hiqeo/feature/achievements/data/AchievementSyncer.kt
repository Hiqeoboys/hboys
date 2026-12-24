package id.nama.hiqeo.feature.achievements.data

import id.nama.hiqeo.core.network.AchievementApi
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.AchievementSyncRequest
import id.nama.hiqeo.core.network.dto.PinsRequest
import id.nama.hiqeo.core.network.dto.StreakDto
import id.nama.hiqeo.core.network.dto.UnlockedBadgeDto
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.achievements.domain.AchievementCatalogLookup
import id.nama.hiqeo.feature.achievements.domain.AchievementEngine
import id.nama.hiqeo.feature.achievements.domain.AchievementSnapshot
import id.nama.hiqeo.feature.achievements.domain.HikeSample
import id.nama.hiqeo.feature.achievements.domain.MAX_PINNED_BADGES
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

enum class AchievementSyncResult { NotSignedIn, WaitingHydration, Synced, Pending }

/**
 * Port `AchievementController` + `AchievementSyncService` Flutter. Pencapaian dihitung lokal dari Room lalu dikirim
 * `POST /v1/achievements/sync` (full replace). Sync ditahan sampai `GET /v1/hikes` selesai dihidrasi untuk akun ini,
 * supaya HP baru tidak menghapus lencana lama di server. POST tidak diulang otomatis; gagal berarti `pending`,
 * dicoba lagi saat aplikasi dibuka, login, atau sesi baru disimpan.
 */
class AchievementSyncer(
    private val repository: TrackingRepository,
    private val api: AchievementApi,
    private val json: Json,
    private val prefs: AccountPrefs,
    private val catalog: suspend () -> AchievementCatalogLookup,
    private val currentUserId: () -> String?,
    private val clock: () -> Instant = Instant::now,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
) {
    private val mutex = Mutex()
    private val mutable = MutableStateFlow<AchievementSnapshot?>(null)
    val snapshot: StateFlow<AchievementSnapshot?> = mutable.asStateFlow()

    private fun owner() = currentUserId() ?: GUEST

    /** Masukan hitungan terakhir: akun, sesi, dan tanggal (streak bergantung pada hari ini). */
    private var computedFrom: Triple<String, List<TrackingSession>, LocalDate>? = null

    private suspend fun inputs() = Triple(owner(), repository.watchSessions().first(), clock().atZone(zone()).toLocalDate())

    /** Untuk tab yang sering dibuka: titik GPS semua sesi hanya dimuat lagi bila ada masukan yang berubah. */
    suspend fun recomputeIfStale() {
        if (mutable.value == null || inputs() != computedFrom) recompute()
    }

    // shortcut: tinggi badan 170 cm untuk estimasi langkah; ambil dari profil tubuh saat fitur itu di-port.
    suspend fun recompute(): AchievementSnapshot = withContext(Dispatchers.Default) {
        val from = inputs()
        val (owner, sessions) = from
        val samples = sessions.filter(::isMeaningfulCompletedSession).map { HikeSample(it, repository.points(it.id)) }
        val snap = AchievementEngine.evaluate(
            samples,
            catalog(),
            now = clock(),
            zone = zone(),
            lastSyncedServerAtUtc = currentUserId()?.let { prefs.lastServerSync(it) },
            pinnedBadgeIds = prefs.pinnedBadgeIds(owner),
        )
        mutable.value = snap
        computedFrom = from
        snap
    }

    suspend fun sync(): AchievementSyncResult = mutex.withLock {
        val uid = currentUserId() ?: return AchievementSyncResult.NotSignedIn
        if (!prefs.isHistoryHydrated(uid)) {
            prefs.setAchievementSyncPending(uid, true)
            return AchievementSyncResult.WaitingHydration
        }
        if (prefs.lastServerSync(uid) == null && prefs.pinnedBadgeIds(uid).isEmpty()) adoptServerPins(uid)
        val snap = recompute()
        try {
            val response = apiCall(json) { api.sync(snap.toRequest()) }
            prefs.markAchievementSynced(uid, response.serverTime?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: clock())
            AchievementSyncResult.Synced
        } catch (e: ApiException) {
            // 400 berarti payload ditolak skema: mengulang tidak akan berhasil, jadi tidak ditandai pending.
            prefs.setAchievementSyncPending(uid, e.statusCode != 400)
            AchievementSyncResult.Pending
        }
    }

    /** Untuk app dibuka/login: sync hanya bila ada yang tertunda atau HP ini belum pernah sync untuk akun ini. */
    suspend fun syncIfNeeded(): AchievementSyncResult {
        val uid = currentUserId() ?: return AchievementSyncResult.NotSignedIn
        if (!prefs.isAchievementSyncPending(uid) && prefs.lastServerSync(uid) != null) return AchievementSyncResult.Synced
        return sync()
    }

    suspend fun onSessionSaved() {
        if (currentUserId() == null) recompute() else sync()
    }

    /** Sematkan/lepas; null bila berhasil, selain itu pesan untuk pengguna. */
    suspend fun togglePin(badgeId: String): String? {
        val current = mutable.value ?: recompute()
        val badge = current.badges.firstOrNull { it.definition.id == badgeId }
        if (badge == null || !badge.isUnlocked) return "Hanya lencana yang sudah terbuka yang bisa disematkan."
        val next = current.pinnedBadgeIds.toMutableList()
        if (!next.remove(badgeId)) {
            if (next.size >= MAX_PINNED_BADGES) return "Maksimal $MAX_PINNED_BADGES lencana tersemat di profil. Lepas salah satu lebih dulu."
            next += badgeId
        }
        val updated = current.withPinnedIds(next)
        mutable.value = updated
        prefs.setPinnedBadgeIds(owner(), updated.pinnedBadgeIds)
        if (currentUserId() == null) return null
        try {
            apiCall(json) { api.pins(PinsRequest(updated.pinnedBadgeIds)) }
        } catch (_: ApiException) {
            sync() // BADGE_NOT_UNLOCKED: server belum punya lencananya; snapshot lengkap membawa pin juga.
        }
        return null
    }

    /** HP baru: pin server dipakai supaya full replace pertama tidak mengosongkannya. */
    private suspend fun adoptServerPins(uid: String) {
        val remote = try {
            apiCall(json) { api.userAchievements(uid) }
        } catch (_: ApiException) {
            return
        }
        val ids = remote.pinnedBadges.map { it.badgeId }.filter { it.isNotBlank() }.take(MAX_PINNED_BADGES)
        if (ids.isNotEmpty()) prefs.setPinnedBadgeIds(uid, ids)
    }

    private fun AchievementSnapshot.toRequest() = AchievementSyncRequest(
        streak = StreakDto(
            weeklyCurrent = streak.weeklyCurrent.coerceIn(0, 520),
            weeklyLongest = streak.weeklyLongest.coerceIn(0, 520),
            weeklyStatus = streak.weeklyStatus.apiValue,
            hasRecoveryShield = streak.hasRecoveryShield,
            shieldEarnedSessionId = streak.shieldEarnedSessionId?.take(128),
            monthlyCurrent = streak.monthlyCurrent.coerceIn(0, 600),
            monthlyLongest = streak.monthlyLongest.coerceIn(0, 600),
            monthlyStatus = streak.monthlyStatus.apiValue,
            computedAt = iso(streak.computedAtUtc),
        ),
        unlockedBadges = badges.filter { it.isUnlocked }.map {
            UnlockedBadgeDto(
                badgeId = it.definition.id,
                unlockedAt = iso(it.unlockedAtUtc ?: evaluatedAtUtc),
                sessionId = it.sessionId?.takeIf { id -> id.isNotEmpty() }?.take(128),
                mountainName = it.mountainName?.takeIf { name -> name.isNotEmpty() }?.take(160),
                isPinned = it.isPinned,
            )
        },
        pinnedBadgeIds = pinnedBadgeIds,
    )

    // Presisi milidetik: `Date.parse` di backend tidak dijamin menerima 9 digit pecahan detik.
    private fun iso(instant: Instant) = instant.truncatedTo(ChronoUnit.MILLIS).toString()

    private companion object {
        const val GUEST = "guest"
    }
}
