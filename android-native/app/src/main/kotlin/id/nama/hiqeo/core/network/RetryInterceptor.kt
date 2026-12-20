package id.nama.hiqeo.core.network

import java.io.IOException
import okhttp3.Interceptor
import okhttp3.Response

/**
 * Mengulang GET/PUT sampai [MAX_ATTEMPTS] kali dengan jeda 250 ms lalu 1000 ms.
 * POST/PATCH/DELETE tidak pernah diulang supaya aksi seperti SOS atau refresh tidak terkirim dua kali.
 */
class RetryInterceptor(private val sleep: (Long) -> Unit = Thread::sleep) : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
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
