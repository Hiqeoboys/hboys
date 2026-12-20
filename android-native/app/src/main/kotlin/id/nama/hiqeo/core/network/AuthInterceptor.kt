package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.auth.TokenStore
import okhttp3.Interceptor
import okhttp3.Response

/** Header penanda endpoint publik. Dihapus sebelum request dikirim. */
const val NO_AUTH_HEADER = "X-Hiqeo-No-Auth"
const val NO_AUTH = "$NO_AUTH_HEADER: 1"

class AuthInterceptor(private val tokenStore: TokenStore) : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        if (request.header(NO_AUTH_HEADER) != null) {
            return chain.proceed(request.newBuilder().removeHeader(NO_AUTH_HEADER).build())
        }
        val token = tokenStore.current()?.accessToken ?: return chain.proceed(request)
        return chain.proceed(request.newBuilder().header("Authorization", "Bearer $token").build())
    }
}
