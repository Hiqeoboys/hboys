package id.nama.hiqeo.core.network

import java.io.IOException
import okhttp3.Interceptor
import okhttp3.Response

/** Header penanda request tidak boleh diulang otomatis oleh [RetryInterceptor]. Dihapus sebelum dikirim. */
const val NO_RETRY_HEADER = "X-Hiqeo-No-Retry"
const val NO_RETRY = "$NO_RETRY_HEADER: 1"

/**
 * Mengulang GET/PUT sampai [MAX_ATTEMPTS] kali dengan jeda 250 ms lalu 1000 ms, kecuali bila ditandai [NO_RETRY].
 * POST/PATCH/DELETE tidak pernah diulang supaya aksi seperti SOS, impor Strava, atau refresh tidak terkirim dua kali.
 */
class RetryInterceptor(private val sleep: (Long) -> Unit = Thread::sleep) : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val raw = chain.request()
        if (raw.header(NO_RETRY_HEADER) != null) {
            return chain.proceed(raw.newBuilder().removeHeader(NO_RETRY_HEADER).build())
        }
        val request = raw
        if (request.method != "GET" && request.method != "PUT") return chain.proceed(request)

        var attempt = 0
        while (true) {
            val last = attempt == MAX_ATTEMPTS - 1
            val response = try {
                chain.proceed(request)
            } catch (e: IOException) {
                if (last || chain.call().isCanceled()) throw e
                null
            }
            if (response != null && (last || response.code !in RETRYABLE_STATUS)) return response
            response?.close()
            sleep(250L shl (attempt * 2))
            attempt++
        }
    }

    companion object {
        const val MAX_ATTEMPTS = 3
        val RETRYABLE_STATUS = setOf(408, 429, 502, 503, 504)
    }
}
