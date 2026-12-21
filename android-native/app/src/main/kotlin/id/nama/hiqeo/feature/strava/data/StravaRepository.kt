package id.nama.hiqeo.feature.strava.data

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.StravaApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.StravaActivitySummaryDto
import id.nama.hiqeo.core.network.dto.StravaImportRequest
import id.nama.hiqeo.core.network.dto.StravaImportResponse
import id.nama.hiqeo.core.network.dto.StravaQuotaErrorDto
import id.nama.hiqeo.core.network.dto.StravaStatusDto
import id.nama.hiqeo.feature.history.data.HistoryHydrator
import java.io.IOException
import java.io.InputStream
import java.io.InterruptedIOException
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.serialization.json.Json
import retrofit2.Response

data class StravaQuota(
    val isUnlimited: Boolean,
    val usedCount: Int,
    val limit: Int?,
    val remaining: Int?,
) {
    val isLimitReached: Boolean get() = !isUnlimited && (remaining == 0 || (limit != null && usedCount >= limit))

    companion object {
        fun from(dto: StravaStatusDto) = StravaQuota(dto.isUnlimited, dto.usedCount, dto.limit, dto.remaining)
        fun from(dto: StravaImportResponse) = StravaQuota(dto.isUnlimited, dto.usedCount, dto.limit, dto.remaining)
        fun from(dto: StravaQuotaErrorDto) = StravaQuota(dto.isUnlimited, dto.usedCount, dto.limit, dto.remaining)
    }
}

sealed interface StravaOAuthStartResult {
    data class Ready(val authorizeUrl: String) : StravaOAuthStartResult
    data class NotConfigured(val message: String) : StravaOAuthStartResult
    data class Error(val message: String) : StravaOAuthStartResult
}

sealed interface StravaActivitiesResult {
    data class Loaded(val items: List<StravaActivitySummaryDto>) : StravaActivitiesResult
    data class NotConfigured(val message: String) : StravaActivitiesResult
    data class NotConnected(val message: String) : StravaActivitiesResult
    data class Error(val message: String) : StravaActivitiesResult
}

sealed interface StravaImportResult {
    data class Imported(val sessionId: String, val duplicate: Boolean, val quota: StravaQuota) : StravaImportResult
    data class LimitReached(val quota: StravaQuota, val message: String) : StravaImportResult
    data class NotConnected(val message: String) : StravaImportResult
    data class Error(val message: String) : StravaImportResult
}

/**
 * Integrasi Strava (K6): status kuota, OAuth Custom Tabs, daftar 20 aktivitas, impor aktivitas, dan impor berkas GPX.
 * Setelah impor/duplikat berhasil, menarik ulang riwayat lewat [HistoryHydrator] supaya sesi langsung tersedia di Room.
 */
@Singleton
class StravaRepository internal constructor(
    private val api: StravaApi,
    private val json: Json,
    private val hydrateAfterImport: suspend () -> Int,
) {
    @Inject
    constructor(api: StravaApi, json: Json, hydrator: HistoryHydrator) : this(api, json, hydrator::hydrate)

    suspend fun status(): StravaStatusDto = apiCall(json) { api.status() }

    suspend fun startOAuth(): StravaOAuthStartResult = try {
        StravaOAuthStartResult.Ready(apiCall(json) { api.oauthStart() }.authorizeUrl)
    } catch (e: ApiException) {
        when {
            e.statusCode == 503 && e.code == CODE_OAUTH_NOT_CONFIGURED ->
                StravaOAuthStartResult.NotConfigured(e.message ?: "Strava OAuth di server belum dikonfigurasi.")
            else -> StravaOAuthStartResult.Error(e.message ?: "Gagal memulai otorisasi Strava.")
        }
    }

    suspend fun activities(): StravaActivitiesResult = try {
        StravaActivitiesResult.Loaded(apiCall(json) { api.activities() }.items)
    } catch (e: ApiException) {
        when {
            e.statusCode == 503 && e.code == CODE_OAUTH_NOT_CONFIGURED ->
                StravaActivitiesResult.NotConfigured(e.message ?: "Strava OAuth di server belum dikonfigurasi.")
            e.statusCode == 401 && e.code == CODE_NOT_CONNECTED ->
                StravaActivitiesResult.NotConnected(e.message ?: "Akun Strava belum terhubung.")
            else -> StravaActivitiesResult.Error(e.message ?: "Gagal memuat aktivitas Strava.")
        }
    }

    suspend fun importActivity(activityId: String): StravaImportResult =
        executeImport { api.importActivity(activityId) }

    suspend fun importGpxStream(fileName: String, input: InputStream): StravaImportResult {
        val payload = try {
            parseStravaGpxStream(fileName, input)
        } catch (e: StravaGpxException) {
            return StravaImportResult.Error(e.message ?: "Berkas GPX tidak valid.")
        } catch (_: IOException) {
            return StravaImportResult.Error("Gagal membaca berkas GPX.")
        }
        return importParsedRequest(payload)
    }

    suspend fun importParsedRequest(payload: StravaImportRequest): StravaImportResult =
        executeImport { api.importFile(payload) }

    private suspend fun executeImport(call: suspend () -> Response<StravaImportResponse>): StravaImportResult {
        val response = try {
            call()
        } catch (e: ApiException) {
            return StravaImportResult.Error(e.message ?: "Gagal mengimpor aktivitas Strava.")
        } catch (_: InterruptedIOException) {
            return StravaImportResult.Error("Koneksi ke server habis waktu.")
        } catch (_: IOException) {
            return StravaImportResult.Error("Tidak ada koneksi internet.")
        }

        if (response.isSuccessful) {
            val body = response.body() ?: return StravaImportResult.Error("Respons impor Strava kosong.")
            val sessionId = body.id?.takeIf { it.isNotBlank() }
                ?: return StravaImportResult.Error("ID sesi hasil impor Strava tidak tersedia.")
            runCatching { hydrateAfterImport() }
            return StravaImportResult.Imported(
                sessionId = sessionId,
                duplicate = body.duplicate,
                quota = StravaQuota.from(body),
            )
        }

        val rawError = response.errorBody()?.string().orEmpty()
        val parsed = runCatching { json.decodeFromString<StravaQuotaErrorDto>(rawError) }.getOrNull()
        return when {
            response.code() == 403 && parsed?.code == CODE_LIMIT_REACHED -> StravaImportResult.LimitReached(
                quota = StravaQuota.from(parsed),
                message = parsed.message ?: "Kuota impor Strava gratis (3x) telah habis.",
            )
            response.code() == 401 && parsed?.code == CODE_NOT_CONNECTED -> StravaImportResult.NotConnected(
                message = parsed.message ?: "Akun Strava belum terhubung atau token kedaluwarsa.",
            )
            response.code() == 401 -> StravaImportResult.Error("Sesi berakhir. Silakan masuk kembali.")
            else -> StravaImportResult.Error(parsed?.message ?: "Impor Strava gagal (${response.code()}).")
        }
    }

    companion object {
        const val CODE_LIMIT_REACHED = "STRAVA_IMPORT_LIMIT_REACHED"
        const val CODE_OAUTH_NOT_CONFIGURED = "STRAVA_OAUTH_NOT_CONFIGURED"
        const val CODE_NOT_CONNECTED = "STRAVA_NOT_CONNECTED"
    }
}
