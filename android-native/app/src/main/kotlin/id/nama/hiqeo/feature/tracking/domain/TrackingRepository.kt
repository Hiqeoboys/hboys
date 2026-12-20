package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.feature.trails.domain.TrackPoint
import kotlinx.coroutines.flow.Flow

// Port dari app/lib/features/tracking/domain/tracking_repository.dart.
interface TrackingRepository {
    suspend fun saveSession(session: TrackingSession)
    suspend fun findSession(id: String): TrackingSession?
    suspend fun findActiveSession(): TrackingSession?
    fun watchSessions(): Flow<List<TrackingSession>>
    suspend fun deleteSession(id: String)
    suspend fun addPoint(sessionId: String, point: TrackPoint)
    suspend fun clearPoints(sessionId: String)
    suspend fun points(sessionId: String): List<TrackPoint>
    suspend fun latestPoint(sessionId: String): TrackPoint?
}

/** Penyimpan checkpoint sesi aktif (DataStore di produksi, memori di tes). */
interface CheckpointStore {
    suspend fun load(expectedSessionId: String? = null): TrackingSessionCheckpoint?
    suspend fun save(checkpoint: TrackingSessionCheckpoint)
    suspend fun clear(onlyIfSessionId: String? = null)
}
