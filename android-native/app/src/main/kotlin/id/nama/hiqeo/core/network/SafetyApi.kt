package id.nama.hiqeo.core.network

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.DELETE
import retrofit2.http.GET
import retrofit2.http.HTTP
import retrofit2.http.Headers
import retrofit2.http.POST
import retrofit2.http.PUT
import retrofit2.http.Path

// Request tanpa nilai default: Json global tidak meng-encode default, padahal zod `.strict()` butuh field-nya.

@Serializable
data class SosActivateResponse(
    val ok: Boolean = false,
    val sosId: String? = null,
    val nearbyCount: Int = 0,
    val anonymousNearbyCount: Int = 0,
    val emergencyContactsNotified: Int = 0,
    val deduplicated: Boolean = false,
)

/** Baris `public.emergency_contacts` (+ `owner_username`, `owner_full_name` dari join profil). */
@Serializable
data class EmergencyContactDto(
    val id: String,
    @SerialName("user_id") val userId: String,
    val name: String? = null,
    @SerialName("phone_e164") val phoneE164: String? = null,
    val channel: String? = null,
    @SerialName("contact_kind") val contactKind: String? = null,
    @SerialName("contact_user_id") val contactUserId: String? = null,
    @SerialName("contact_username") val contactUsername: String? = null,
    @SerialName("consent_status") val consentStatus: String? = null,
    @SerialName("consent_at") val consentAt: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("owner_username") val ownerUsername: String? = null,
    @SerialName("owner_full_name") val ownerFullName: String? = null,
)

@Serializable
data class ContactsEnvelope(val contacts: List<EmergencyContactDto> = emptyList())

@Serializable
data class ContactEnvelope(val contact: EmergencyContactDto? = null)

@Serializable
data class CreatePhoneContactRequest(
    val name: String,
    @SerialName("contact_kind") val contactKind: String,
    @SerialName("phone_e164") val phoneE164: String,
    val channel: String,
)

/** Undangan akun Hiqeo; persetujuan dimulai `pending` dan menunggu pemilik akun menerima. */
@Serializable
data class CreateHiqeoContactRequest(
    val name: String,
    @SerialName("contact_kind") val contactKind: String,
    @SerialName("contact_user_id") val contactUserId: String,
    @SerialName("contact_username") val contactUsername: String,
)

@Serializable
data class RespondContactRequest(val accept: Boolean)

interface SafetyApi {
    /** Body `.strict()` dari `buildSosActivatePayload`; upsert idempoten per `id`. */
    @POST("v1/sos/activate")
    suspend fun activate(@Body payload: JsonObject): SosActivateResponse

    /** Tanpa body. 404 `SOS_NOT_FOUND` berarti tidak ada yang perlu dibatalkan. */
    @POST("v1/sos/{id}/cancel")
    suspend fun cancel(@Path("id") id: String): JsonObject

    @GET("v1/safety/contacts")
    suspend fun contacts(): ContactsEnvelope

    @POST("v1/safety/contacts")
    suspend fun createContact(@Body body: CreatePhoneContactRequest): ContactEnvelope

    /** 409 `CONTACT_ALREADY_EXISTS`, 400 `INVALID_HIQEO_CONTACT` (diri sendiri atau akun tidak ada). */
    @POST("v1/safety/contacts")
    suspend fun createHiqeoContact(@Body body: CreateHiqeoContactRequest): ContactEnvelope

    @DELETE("v1/safety/contacts/{id}")
    suspend fun deleteContact(@Path("id") id: String): JsonObject

    @POST("v1/safety/contacts/{id}/respond")
    suspend fun respond(@Path("id") id: String, @Body body: RespondContactRequest): ContactEnvelope
}

@Serializable
data class FcmTokenRequest(val token: String, val platform: String, @SerialName("device_id") val deviceId: String)

@Serializable
data class FcmTokenDeleteRequest(val token: String)

@Serializable
data class AnonymousDeviceRequest(
    @SerialName("device_id") val deviceId: String,
    @SerialName("fcm_token") val fcmToken: String,
    val platform: String,
    val lat: Double?,
    val lon: Double?,
    @SerialName("accuracy_m") val accuracyM: Double?,
)

@Serializable
data class DeviceLocationRequest(val lat: Double, val lon: Double, val accuracyM: Double?)

interface PresenceApi {
    @POST("v1/notifications/fcm-token")
    suspend fun registerToken(@Body body: FcmTokenRequest): JsonObject

    @HTTP(method = "DELETE", path = "v1/notifications/fcm-token", hasBody = true)
    suspend fun deleteToken(@Body body: FcmTokenDeleteRequest): JsonObject

    /** Tamu: perangkat tetap bisa menerima SOS sekitar tanpa login. */
    @Headers(NO_AUTH)
    @POST("v1/presence/anonymous-device")
    suspend fun registerAnonymousDevice(@Body body: AnonymousDeviceRequest): JsonObject

    /** Lokasi ≤ 2 jam dipakai server untuk memilih penerima SOS radius 5 km. */
    @PUT("v1/presence/device-location")
    suspend fun deviceLocation(@Body body: DeviceLocationRequest): JsonObject

    /** Memperbarui `last_seen_at`. 401 di sini memicu TokenAuthenticator, jadi juga dipakai RealtimeClient untuk refresh. */
    @POST("v1/presence/heartbeat")
    suspend fun heartbeat(): JsonObject
}
