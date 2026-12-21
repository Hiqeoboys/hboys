package id.nama.hiqeo.data.db

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.Query
import androidx.room.Upsert
import java.time.Instant
import kotlinx.coroutines.flow.Flow

// Upsert (bukan REPLACE) untuk sos_events supaya baris antrean tidak terhapus lewat ON DELETE CASCADE.
@Dao
interface SafetyDao {
    @Insert
    suspend fun insertSosEvent(event: SosEventEntity)

    @Query("SELECT * FROM sos_events WHERE id = :id")
    suspend fun sosEvent(id: String): SosEventEntity?

    @Query("SELECT * FROM sos_events WHERE author_id = :authorId AND status = 'active' AND created_at_utc >= :since ORDER BY created_at_utc DESC LIMIT 1")
    suspend fun latestActiveSos(authorId: String, since: Instant): SosEventEntity?

    @Query("UPDATE sos_events SET status = 'cancelled', cancelled_at_utc = :at WHERE id = :id")
    suspend fun markSosCancelled(id: String, at: Instant)

    @Upsert
    suspend fun upsertQueue(item: SosSyncQueueEntity)

    @Query("SELECT * FROM sos_sync_queue ORDER BY queued_at_utc, sos_id")
    suspend fun queue(): List<SosSyncQueueEntity>

    @Query("SELECT * FROM sos_sync_queue WHERE sos_id = :sosId")
    suspend fun queueItem(sosId: String): SosSyncQueueEntity?

    @Query("SELECT * FROM sos_sync_queue WHERE sos_id = :sosId")
    fun watchQueueItem(sosId: String): Flow<SosSyncQueueEntity?>

    @Query("DELETE FROM sos_sync_queue WHERE sos_id = :sosId")
    suspend fun deleteQueue(sosId: String)

    @Query("SELECT * FROM emergency_contacts WHERE user_id = :ownerId ORDER BY created_at_utc, id")
    fun watchContacts(ownerId: String): Flow<List<EmergencyContactEntity>>

    @Query("SELECT * FROM emergency_contacts WHERE user_id = :ownerId ORDER BY created_at_utc, id")
    suspend fun contacts(ownerId: String): List<EmergencyContactEntity>

    @Upsert
    suspend fun upsertContact(contact: EmergencyContactEntity)

    @Query("DELETE FROM emergency_contacts WHERE id = :id")
    suspend fun deleteContact(id: String)

    @Query("SELECT * FROM local_hiqeo_emergency_contacts WHERE user_id = :ownerId ORDER BY created_at_utc, id")
    fun watchHiqeoContacts(ownerId: String): Flow<List<LocalHiqeoEmergencyContactEntity>>

    @Query("SELECT * FROM local_hiqeo_emergency_contacts WHERE user_id = :ownerId ORDER BY created_at_utc, id")
    suspend fun hiqeoContacts(ownerId: String): List<LocalHiqeoEmergencyContactEntity>

    @Upsert
    suspend fun upsertHiqeoContact(contact: LocalHiqeoEmergencyContactEntity)

    @Query("DELETE FROM local_hiqeo_emergency_contacts WHERE id = :id")
    suspend fun deleteHiqeoContact(id: String)
}
