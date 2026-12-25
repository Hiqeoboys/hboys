package id.nama.hiqeo.core.network

import java.io.IOException
import java.io.InterruptedIOException
import javax.net.ssl.SSLException
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import retrofit2.HttpException

/** Turunan [IOException] supaya aman dilempar dari interceptor OkHttp. */
class ApiException(val statusCode: Int, val code: String, message: String) : IOException(message)

@Serializable
private class ErrorBody(val code: String? = null, val message: String? = null)

/** Menyeragamkan galat Retrofit/OkHttp ke [ApiException] dengan kode yang sama seperti klien Flutter. */
suspend fun <T> apiCall(json: Json, block: suspend () -> T): T = try {
    block()
} catch (e: ApiException) {
    throw e
} catch (e: HttpException) {
    throw e.toApiException(json)
} catch (e: InterruptedIOException) {
    throw ApiException(504, "REQUEST_TIMEOUT", "Koneksi ke server habis waktu.")
} catch (e: SSLException) {
    // Server terjangkau tetapi TLS-nya gagal: versi TLS tidak cocok, jam HP salah, atau jaringan mencegat sambungan.
    throw ApiException(0, "SECURE_CONNECTION_FAILED", "Sambungan aman ke server Hiqeo gagal. Periksa tanggal dan jam HP, atau coba jaringan lain.")
} catch (e: IOException) {
    throw ApiException(0, "NETWORK_UNREACHABLE", "Server Hiqeo tidak bisa dihubungi. Periksa koneksi internetmu, lalu coba lagi.")
} catch (_: SerializationException) {
    throw ApiException(502, "INVALID_RESPONSE", "Jawaban server tidak bisa dibaca. Coba lagi sebentar lagi.")
}

internal fun HttpException.toApiException(json: Json): ApiException {
    val status = code()
    val response = response()
    val body = response?.errorBody()?.string().orEmpty()
    val parsed = try {
        json.decodeFromString<ErrorBody>(body)
    } catch (_: IllegalArgumentException) {
        null
    }
    // 401 pada request bertoken berarti TokenAuthenticator sudah gagal memulihkan sesi, kecuali 401 token Strava.
    if (status == 401 && response?.raw()?.request?.header("Authorization") != null && parsed?.code != "STRAVA_NOT_CONNECTED") {
        return ApiException(401, "SESSION_EXPIRED", "Sesi berakhir. Silakan masuk kembali.")
    }
    return ApiException(status, parsed?.code ?: "HTTP_$status", parsed?.message ?: "Permintaan gagal ($status).")
}
