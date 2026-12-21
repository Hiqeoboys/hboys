package id.nama.hiqeo.data.db

import androidx.room.ColumnInfo
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.PrimaryKey
import java.time.Instant

// Nama tabel, kolom, dan indeks sama dengan drift (app/lib/infrastructure/database/app_database.dart).
// Room tidak mendukung CHECK, jadi aturan CHECK drift ditegakkan di blok init.

@Entity(
    tableName = "sessions",
    indices = [Index(value = ["started_at_utc"], name = "sessions_started")],
)
data class SessionEntity(
    @PrimaryKey val id: String,
    @ColumnInfo(name = "started_at_utc") val startedAtUtc: Instant,
    @ColumnInfo(name = "ended_at_utc") val endedAtUtc: Instant? = null,
    @ColumnInfo(name = "group_id") val groupId: String? = null,
    @ColumnInfo(name = "trail_id") val trailId: String? = null,
    @ColumnInfo(name = "distance_m", defaultValue = "0.0") val distanceM: Double = 0.0,
    @ColumnInfo(name = "moving_seconds", defaultValue = "0") val movingSeconds: Int = 0,
    @ColumnInfo(name = "elevation_gain_m", defaultValue = "0.0") val elevationGainM: Double = 0.0,
    @ColumnInfo(name = "elevation_loss_m", defaultValue = "0.0") val elevationLossM: Double = 0.0,
    @ColumnInfo(defaultValue = "'active'") val status: String = "active",
) {
    init {
        require(distanceM >= 0 && movingSeconds >= 0 && elevationGainM >= 0 && elevationLossM >= 0) {
            "Metrik sesi tidak boleh negatif"
        }
        require(status in setOf("active", "completed")) { "Status sesi tidak dikenal: $status" }
    }
}

@Entity(
    tableName = "track_points",
    foreignKeys = [
        ForeignKey(
            entity = SessionEntity::class,
            parentColumns = ["id"],
            childColumns = ["session_id"],
            onDelete = ForeignKey.CASCADE,
        ),
    ],
    indices = [Index(value = ["session_id", "recorded_at_utc"], name = "track_points_session_time")],
)
data class TrackPointEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    @ColumnInfo(name = "session_id") val sessionId: String,
    val lat: Double,
    val lon: Double,
    @ColumnInfo(name = "altitude_m") val altitudeM: Double? = null,
    @ColumnInfo(name = "accuracy_m") val accuracyM: Double,
    @ColumnInfo(name = "speed_mps") val speedMps: Double? = null,
    @ColumnInfo(name = "recorded_at_utc") val recordedAtUtc: Instant,
) {
    init {
        requireCoordinate(lat, lon)
    }
}

@Entity(
    tableName = "sos_events",
    indices = [Index(value = ["status", "created_at_utc"], name = "sos_status_created")],
)
data class SosEventEntity(
    @PrimaryKey val id: String,
    @ColumnInfo(name = "author_id") val authorId: String,
    @ColumnInfo(name = "group_id") val groupId: String? = null,
    @ColumnInfo(name = "category_code") val categoryCode: Int,
    val lat: Double,
    val lon: Double,
    @ColumnInfo(name = "accuracy_m") val accuracyM: Int? = null,
    @ColumnInfo(name = "battery_percent") val batteryPercent: Int? = null,
    @ColumnInfo(name = "created_at_utc") val createdAtUtc: Instant,
    @ColumnInfo(name = "received_at_utc") val receivedAtUtc: Instant,
    @ColumnInfo(defaultValue = "'active'") val status: String = "active",
    @ColumnInfo(name = "cancelled_at_utc") val cancelledAtUtc: Instant? = null,
) {
    init {
        requireCoordinate(lat, lon)
        require(status in setOf("active", "cancelled", "resolved")) { "Status SOS tidak dikenal: $status" }
    }
}

@Entity(
    tableName = "emergency_contacts",
    indices = [Index(value = ["user_id"], name = "contacts_user")],
)
data class EmergencyContactEntity(
    @PrimaryKey val id: String,
    @ColumnInfo(name = "user_id") val userId: String,
    val name: String,
    @ColumnInfo(name = "phone_e164") val phoneE164: String,
    @ColumnInfo(defaultValue = "'sms'") val channel: String = "sms",
    @ColumnInfo(name = "consent_status", defaultValue = "'pending'") val consentStatus: String = "pending",
    @ColumnInfo(name = "consent_at_utc") val consentAtUtc: Instant? = null,
    @ColumnInfo(name = "created_at_utc") val createdAtUtc: Instant,
) {
    init {
        require(name.isNotEmpty()) { "Nama kontak wajib diisi" }
        require(phoneE164.length in 9..16) { "Nomor E.164 harus 9-16 karakter" }
        require(channel in setOf("sms", "whatsapp")) { "Kanal tidak dikenal: $channel" }
        require(consentStatus in setOf("pending", "granted", "revoked")) { "Status izin tidak dikenal: $consentStatus" }
    }
}

/**
 * Kontak darurat akun Hiqeo (Room v4), tabel mentah drift `local_hiqeo_emergency_contacts`. Tanggal epoch milidetik
 * (INTEGER), beda dari tabel lain, karena begitu Flutter menulisnya. Isinya cermin baris server (server menang).
 */
@Entity(tableName = "local_hiqeo_emergency_contacts")
data class LocalHiqeoEmergencyContactEntity(
    @PrimaryKey val id: String,
    @ColumnInfo(name = "user_id") val userId: String,
    @ColumnInfo(name = "contact_user_id") val contactUserId: String,
    @ColumnInfo(name = "contact_username") val contactUsername: String,
    @ColumnInfo(name = "display_name") val displayName: String,
    @ColumnInfo(name = "consent_status", defaultValue = "'pending'") val consentStatus: String = "pending",
    @ColumnInfo(name = "consent_at_utc") val consentAtUtcMillis: Long? = null,
    @ColumnInfo(name = "created_at_utc") val createdAtUtcMillis: Long,
) {
    init {
        require(contactUserId.isNotEmpty()) { "Akun kontak wajib ada" }
        require(consentStatus in setOf("pending", "granted", "revoked")) { "Status izin tidak dikenal: $consentStatus" }
    }
}

/**
 * Antrean kirim SOS (Room v3, pengganti `hiqeo_pending_sos_queue_v1` SharedPreferences Flutter). Satu baris berarti
 * masih ada pekerjaan ke server: `activate` (body JSON `.strict()` siap kirim) atau `cancel`. Baris dihapus setelah
 * server menerima, saat ditolak permanen, atau setelah 12 jam.
 */
@Entity(
    tableName = "sos_sync_queue",
    foreignKeys = [ForeignKey(entity = SosEventEntity::class, parentColumns = ["id"], childColumns = ["sos_id"], onDelete = ForeignKey.CASCADE)],
)
data class SosSyncQueueEntity(
    @PrimaryKey @ColumnInfo(name = "sos_id") val sosId: String,
    val action: String,
    @ColumnInfo(name = "payload_json") val payloadJson: String,
    @ColumnInfo(name = "queued_at_utc") val queuedAtUtc: Instant,
    @ColumnInfo(defaultValue = "0") val attempts: Int = 0,
) {
    init {
        require(action == ACTION_ACTIVATE || action == ACTION_CANCEL) { "Aksi antrean SOS tidak dikenal: $action" }
    }

    companion object {
        const val ACTION_ACTIVATE = "activate"
        const val ACTION_CANCEL = "cancel"
    }
}

private fun requireCoordinate(lat: Double, lon: Double) {
    require(lat in -90.0..90.0 && lon in -180.0..180.0) { "Koordinat di luar rentang: $lat,$lon" }
}

/**
 * Tabel mentah drift `session_metadata` (dibuat lewat customStatement di Flutter). Kolom dan default sama,
 * kecuali `session_id` di Room NOT NULL. Tanpa FK ke `sessions`, sama dengan drift: dihapus manual.
 */
@Entity(
    tableName = "session_metadata",
    indices = [
        Index(value = ["owner_user_id"], name = "idx_session_metadata_owner"),
        Index(value = ["sync_status"], name = "idx_session_metadata_sync"),
    ],
)
data class SessionMetadataEntity(
    @PrimaryKey @ColumnInfo(name = "session_id") val sessionId: String,
    @ColumnInfo(name = "reached_summit", defaultValue = "0") val reachedSummit: Boolean = false,
    @ColumnInfo(name = "mountain_name") val mountainName: String? = null,
    @ColumnInfo(name = "trail_name") val trailName: String? = null,
    @ColumnInfo(name = "activity_type", defaultValue = "'hiking'") val activityType: String = "hiking",
    @ColumnInfo(name = "owner_user_id") val ownerUserId: String? = null,
    @ColumnInfo(name = "local_uuid") val localUuid: String? = null,
    @ColumnInfo(name = "sync_status", defaultValue = "'pending'") val syncStatus: String = "pending",
    /** Milidetik epoch, sama dengan drift (bukan teks ISO). */
    @ColumnInfo(name = "synced_at_utc") val syncedAtUtcMs: Long? = null,
    @ColumnInfo(name = "mountain_id") val mountainId: String? = null,
    @ColumnInfo(name = "max_elevation_m") val maxElevationM: Double? = null,
    @ColumnInfo(name = "calories_kcal") val caloriesKcal: Double? = null,
    val steps: Int? = null,
    @ColumnInfo(name = "trail_distance_m") val trailDistanceM: Double? = null,
    @ColumnInfo(name = "start_distance_m") val startDistanceM: Double? = null,
    @ColumnInfo(name = "summit_distance_m") val summitDistanceM: Double? = null,
    @ColumnInfo(name = "start_tolerance_m") val startToleranceM: Double? = null,
    @ColumnInfo(name = "summit_tolerance_m") val summitToleranceM: Double? = null,
    @ColumnInfo(name = "leaderboard_eligible", defaultValue = "0") val leaderboardEligible: Boolean = false,
    @ColumnInfo(defaultValue = "'hiqeo'") val source: String = "hiqeo",
    @ColumnInfo(name = "offline_map_downloaded", defaultValue = "0") val offlineMapDownloaded: Boolean = false,
    @ColumnInfo(name = "offline_duration_seconds", defaultValue = "0") val offlineDurationSeconds: Int = 0,
    @ColumnInfo(name = "backtracking_seconds", defaultValue = "0") val backtrackingSeconds: Int = 0,
    @ColumnInfo(name = "monotonic_moving_seconds") val monotonicMovingSeconds: Int? = null,
)
