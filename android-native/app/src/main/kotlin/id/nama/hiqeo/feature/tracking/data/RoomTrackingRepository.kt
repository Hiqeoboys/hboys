package id.nama.hiqeo.feature.tracking.data

import androidx.room.withTransaction
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.data.db.TrackingDao
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.isSessionValidForPersistence
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

// Port dari app/lib/infrastructure/database/repositories/drift_tracking_repository.dart.
// Sesi dibatasi per akun aktif lewat session_metadata.owner_user_id, sama dengan Flutter.

class RoomTrackingRepository(
    private val db: HiqeoDatabase,
    private val dao: TrackingDao,
    private val ownerUserIdProvider: () -> String?,
) : TrackingRepository {
    constructor(db: HiqeoDatabase, tokenStore: TokenStore) : this(db, db.trackingDao(), { tokenStore.current()?.user?.id })

    private fun activeOwner() = normalizeOwner(ownerUserIdProvider())

    private fun matchesActiveOwner(rowOwner: String?): Boolean {
        val active = activeOwner()
        val owner = normalizeOwner(rowOwner)
        return if (active != null) owner == active else owner == null || owner == "guest"
    }

    override suspend fun saveSession(session: TrackingSession) {
        db.withTransaction {
            dao.upsertSession(session.toSessionEntity())
            dao.upsertMetadata(mergeMetadata(dao.metadata(session.id), session.toIncomingMetadata(activeOwner())))
        }
    }

    override suspend fun findSession(id: String): TrackingSession? {
        val row = dao.sessionById(id) ?: return null
        val meta = dao.metadata(id)
        return if (matchesActiveOwner(meta?.ownerUserId)) toSession(row, meta) else null
    }

    override suspend fun findActiveSession(): TrackingSession? {
        val row = dao.activeSession() ?: return null
        val meta = dao.metadata(row.id)
        if (matchesActiveOwner(meta?.ownerUserId)) return toSession(row, meta)
        // Sesi aktif terbaru milik akun lain: cari sesi aktif milik akun ini.
        return allSessions().firstOrNull { it.status == TrackingSessionStatus.Active }
    }

    private suspend fun allSessions(): List<TrackingSession> {
        val metas = dao.allMetadata().associateBy { it.sessionId }
        return dao.allSessions().filter { matchesActiveOwner(metas[it.id]?.ownerUserId) }.map { toSession(it, metas[it.id]) }
    }

    override fun watchSessions(): Flow<List<TrackingSession>> = dao.watchSessions().map { rows ->
        val metas = dao.allMetadata().associateBy { it.sessionId }
        rows.filter { matchesActiveOwner(metas[it.id]?.ownerUserId) }.map { toSession(it, metas[it.id]) }
    }

    override suspend fun deleteSession(id: String) {
        db.withTransaction {
            dao.deleteSession(id)
            dao.deleteMetadata(id)
        }
    }

    override suspend fun addPoint(sessionId: String, point: TrackPoint) = dao.insertPoint(point.toEntity(sessionId))

    override suspend fun clearPoints(sessionId: String) = dao.deletePoints(sessionId)

    override suspend fun points(sessionId: String): List<TrackPoint> = dao.points(sessionId).map { it.toPoint() }

    override suspend fun latestPoint(sessionId: String): TrackPoint? = dao.latestPoint(sessionId)?.toPoint()

    /** Sesi selesai milik akun aktif yang belum tersinkron, terlama lebih dulu. Strava dan sesi terlalu pendek dilewati. */
    suspend fun pendingSyncSessions(includeFailed: Boolean = false): List<TrackingSession> = allSessions()
        .filter {
            it.status == TrackingSessionStatus.Completed && !it.isStravaImport && isSessionValidForPersistence(it) &&
                it.syncStatus != TrackingSession.SYNC_SYNCED && (includeFailed || it.syncStatus != TrackingSession.SYNC_FAILED)
        }
        .sortedBy { it.startedAtUtc }

    suspend fun markSessionSynced(sessionId: String, localUuid: String?, syncedAt: Instant = Instant.now()) =
        dao.markSynced(sessionId, syncedAt.toEpochMilli(), localUuid)

    suspend fun markSessionFailed(sessionId: String, localUuid: String?) = dao.setSyncStatus(sessionId, TrackingSession.SYNC_FAILED, localUuid)
}
