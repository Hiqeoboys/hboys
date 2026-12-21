package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class BackupSessionItemDto(
    @SerialName("session_id") val sessionId: String,
    @SerialName("activity_type") val activityType: String = "hiking",
    @SerialName("started_at") val startedAt: String = "",
    @SerialName("ended_at") val endedAt: String? = null,
    @SerialName("bundle_gzip_b64") val bundleGzipB64: String = "",
    @SerialName("bundle_bytes") val bundleBytes: Int = 0,
    @SerialName("device_name") val deviceName: String? = null,
    @SerialName("updated_at") val updatedAt: String? = null,
)

@Serializable
data class BackupListResponse(
    val backups: List<BackupSessionItemDto> = emptyList(),
)

/** Payload ketat `PUT /v1/backups/sessions/{sessionId}` (zod `.strict()`). */
@Serializable
data class PutBackupRequest(
    @SerialName("activity_type") val activityType: String,
    @SerialName("started_at") val startedAt: String,
    @SerialName("ended_at") val endedAt: String? = null,
    @SerialName("bundle_gzip_b64") val bundleGzipB64: String,
    @SerialName("bundle_bytes") val bundleBytes: Int,
    @SerialName("device_name") val deviceName: String? = null,
)

@Serializable
data class BackupSavedDto(
    @SerialName("session_id") val sessionId: String? = null,
    @SerialName("updated_at") val updatedAt: String? = null,
)

@Serializable
data class PutBackupResponse(
    val backup: BackupSavedDto? = null,
)
