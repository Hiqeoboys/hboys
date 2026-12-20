package id.nama.hiqeo.feature.safety.data

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.CreatePhoneContactRequest
import id.nama.hiqeo.core.network.EmergencyContactDto
import id.nama.hiqeo.core.network.RespondContactRequest
import id.nama.hiqeo.core.network.SafetyApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.data.db.EmergencyContactEntity
import id.nama.hiqeo.data.db.SafetyDao
import id.nama.hiqeo.feature.safety.domain.IndonesianPhoneValidator
import id.nama.hiqeo.feature.safety.domain.LOCAL_EMERGENCY_CONTACT_OWNER
import id.nama.hiqeo.feature.safety.domain.MAX_EMERGENCY_CONTACTS
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.json.Json

/** Permintaan masuk: pengguna lain meminta saya menjadi kontak darurat akun Hiqeo-nya. */
data class IncomingContactRequest(val id: String, val requesterUsername: String?, val requesterName: String?) {
    val label: String get() = requesterName?.trim()?.takeIf { it.isNotEmpty() } ?: "@${requesterUsername ?: "pendaki"}"
}

/**
 * Kontak darurat telepon di `emergency_contacts`, disinkron dengan `/v1/safety/contacts` (server menang).
 * Id `local-` berarti belum ada di server (tamu, atau ditambah saat offline). Backend tidak punya endpoint update.
 */
class EmergencyContactRepository(
    private val dao: SafetyDao,
    private val api: SafetyApi,
    private val json: Json,
    private val currentUserId: () -> String?,
    private val clock: () -> Instant = Instant::now,
) {
    fun ownerId(): String = currentUserId() ?: LOCAL_EMERGENCY_CONTACT_OWNER

    fun watch(ownerId: String): Flow<List<EmergencyContactEntity>> = dao.watchContacts(ownerId)

    suspend fun contacts(): List<EmergencyContactEntity> = dao.contacts(ownerId())

    /** Null bila berhasil; selain itu pesan galat untuk pengguna. */
    suspend fun add(name: String, rawPhone: String, channel: String): String? {
        val cleanName = name.trim().take(80)
        if (cleanName.isEmpty()) return "Masukkan nama kontak."
        val phone = IndonesianPhoneValidator.toE164(rawPhone) ?: return IndonesianPhoneValidator.validateError(rawPhone)
        val owner = ownerId()
        val existing = dao.contacts(owner)
        if (existing.size >= MAX_EMERGENCY_CONTACTS) return "Maksimal $MAX_EMERGENCY_CONTACTS kontak darurat."
        if (existing.any { it.phoneE164 == phone }) return "Nomor ini sudah ada di daftar."
        val local = EmergencyContactEntity(
            id = "$LOCAL_PREFIX${UUID.randomUUID()}",
            userId = owner,
            name = cleanName,
            phoneE164 = phone,
            channel = channel,
            consentStatus = "granted",
            createdAtUtc = clock(),
        )
        if (currentUserId() == null) {
            dao.upsertContact(local)
            return null
        }
        return try {
            val created = apiCall(json) { api.createContact(local.toRequest()) }.contact
            dao.upsertContact(created?.toEntity(owner) ?: local)
            null
        } catch (e: ApiException) {
            when {
                e.statusCode == 0 || e.statusCode == 504 -> {
                    dao.upsertContact(local) // Didorong ke server pada sync berikutnya.
                    null
                }
                e.statusCode == 409 -> "Nomor ini sudah terdaftar di akunmu. Tarik ulang daftar untuk memuatnya."
                else -> e.message
            }
        }
    }

    /** Kontak tersinkron hanya dihapus setelah server mengonfirmasi, supaya tidak muncul lagi saat sync. */
    suspend fun delete(contact: EmergencyContactEntity): String? {
        if (contact.id.startsWith(LOCAL_PREFIX) || currentUserId() == null) {
            dao.deleteContact(contact.id)
            return null
        }
        return try {
            apiCall(json) { api.deleteContact(contact.id) }
            dao.deleteContact(contact.id)
            null
        } catch (e: ApiException) {
            if (e.statusCode == 404) {
                dao.deleteContact(contact.id)
                null
            } else if (e.statusCode == 0 || e.statusCode == 504) {
                "Butuh koneksi internet untuk menghapus kontak yang sudah tersinkron."
            } else {
                e.message
            }
        }
    }

    /**
     * Dorong kontak `local-` milik akun, lalu tarik kontak telepon milik saya (server menang) dan permintaan masuk.
     * Melempar [ApiException] bila offline; data lokal tetap utuh.
     */
    suspend fun sync(): List<IncomingContactRequest> {
        val uid = currentUserId() ?: return emptyList()
        for (local in dao.contacts(uid).filter { it.id.startsWith(LOCAL_PREFIX) }) {
            try {
                val created = apiCall(json) { api.createContact(local.toRequest()) }.contact
                dao.deleteContact(local.id)
                created?.toEntity(uid)?.let { dao.upsertContact(it) }
            } catch (e: ApiException) {
                if (e.statusCode != 409) throw e
                dao.deleteContact(local.id) // Sudah ada di server; baris server ditarik di bawah.
            }
        }
        val rows = apiCall(json) { api.contacts() }.contacts
        val mine = rows.filter { it.userId == uid && it.contactKind == "phone" }.mapNotNull { it.toEntity(uid) }
        mine.forEach { dao.upsertContact(it) }
        val serverIds = mine.map { it.id }.toSet()
        dao.contacts(uid).filter { !it.id.startsWith(LOCAL_PREFIX) && it.id !in serverIds }.forEach { dao.deleteContact(it.id) }
        return rows
            .filter { it.contactUserId == uid && it.userId != uid && it.contactKind == "hiqeo_account" && it.consentStatus == "pending" }
            .map { IncomingContactRequest(it.id, it.ownerUsername, it.ownerFullName) }
    }

    suspend fun respond(requestId: String, accept: Boolean) {
        apiCall(json) { api.respond(requestId, RespondContactRequest(accept)) }
    }

    private fun EmergencyContactEntity.toRequest() = CreatePhoneContactRequest(name, "phone", phoneE164, channel)

    /** Baris server yang melanggar aturan lokal (nomor non-E.164, kanal asing) dilewati, bukan membuat crash. */
    private fun EmergencyContactDto.toEntity(owner: String): EmergencyContactEntity? = runCatching {
        EmergencyContactEntity(
            id = id,
            userId = owner,
            name = name?.takeIf { it.isNotBlank() } ?: phoneE164.orEmpty(),
            phoneE164 = phoneE164.orEmpty(),
            channel = channel ?: "whatsapp",
            consentStatus = consentStatus ?: "granted",
            consentAtUtc = consentAt?.let { runCatching { Instant.parse(it) }.getOrNull() },
            createdAtUtc = createdAt?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: clock(),
        )
    }.getOrNull()

    companion object {
        const val LOCAL_PREFIX = "local-"
    }
}
