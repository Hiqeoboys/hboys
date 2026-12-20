package id.nama.hiqeo.data.db

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.Query
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

// Port dari app/lib/infrastructure/database/daos/tracking_dao.dart. Upsert (bukan REPLACE) supaya
// memperbarui sesi tidak memicu ON DELETE CASCADE pada track_points.
@Dao
interface TrackingDao {
    @Upsert
    suspend fun upsertSession(session: SessionEntity)

    @Query("SELECT * FROM sessions WHERE id = :id")
    suspend fun sessionById(id: String): SessionEntity?

    @Query("SELECT * FROM sessions WHERE status = 'active' ORDER BY started_at_utc DESC, id LIMIT 1")
    suspend fun activeSession(): SessionEntity?

    @Query("SELECT * FROM sessions ORDER BY started_at_utc DESC, id")
    fun watchSessions(): Flow<List<SessionEntity>>

    @Query("SELECT * FROM sessions ORDER BY started_at_utc DESC, id")
    suspend fun allSessions(): List<SessionEntity>

    @Query("DELETE FROM sessions WHERE id = :id")
    suspend fun deleteSession(id: String)

    @Insert
    suspend fun insertPoint(point: TrackPointEntity)

    @Query("DELETE FROM track_points WHERE session_id = :sessionId")
    suspend fun deletePoints(sessionId: String)

    @Query("SELECT * FROM track_points WHERE session_id = :sessionId ORDER BY id, recorded_at_utc")
    suspend fun points(sessionId: String): List<TrackPointEntity>

    @Query("SELECT * FROM track_points WHERE session_id = :sessionId ORDER BY id DESC, recorded_at_utc DESC LIMIT 1")
    suspend fun latestPoint(sessionId: String): TrackPointEntity?

    @Query("SELECT * FROM session_metadata WHERE session_id = :sessionId")
    suspend fun metadata(sessionId: String): SessionMetadataEntity?

    @Query("SELECT * FROM session_metadata")
    suspend fun allMetadata(): List<SessionMetadataEntity>

    @Upsert
    suspend fun upsertMetadata(metadata: SessionMetadataEntity)

    @Query("DELETE FROM session_metadata WHERE session_id = :sessionId")
    suspend fun deleteMetadata(sessionId: String)

    @Query("UPDATE session_metadata SET sync_status = :status, local_uuid = COALESCE(local_uuid, :localUuid) WHERE session_id = :sessionId")
    suspend fun setSyncStatus(sessionId: String, status: String, localUuid: String?)

    @Query(
        "UPDATE session_metadata SET sync_status = 'synced', synced_at_utc = :syncedAtMs, " +
            "local_uuid = COALESCE(local_uuid, :localUuid) WHERE session_id = :sessionId",
    )
    suspend fun markSynced(sessionId: String, syncedAtMs: Long, localUuid: String?)
}
