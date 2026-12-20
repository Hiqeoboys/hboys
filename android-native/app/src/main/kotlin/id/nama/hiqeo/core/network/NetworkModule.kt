package id.nama.hiqeo.core.network

import android.content.Context
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.feature.trails.data.GpxRepository
import java.io.File
import java.util.concurrent.TimeUnit
import javax.inject.Singleton
import kotlinx.serialization.json.Json
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import retrofit2.Retrofit
import retrofit2.converter.kotlinx.serialization.asConverterFactory

/** Base URL tanpa `/` di akhir. Kosong berarti aplikasi berjalan offline. */
val apiBaseUrl: String = BuildConfig.HIQEO_API_BASE_URL.trim().trimEnd('/')

/** Respons boleh membawa field baru; request tidak boleh membawa `null` yang tidak diminta (zod `.strict()`). */
val hiqeoJson = Json {
    explicitNulls = false
    ignoreUnknownKeys = true
}

fun buildApiClient(
    baseUrl: String,
    tokenStore: TokenStore,
    json: Json,
    sleep: (Long) -> Unit = Thread::sleep,
): OkHttpClient {
    val refreshClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .writeTimeout(25, TimeUnit.SECONDS)
        .build()
    // newBuilder() berbagi connection pool, tetapi refreshClient sendiri tetap tanpa interceptor auth.
    return refreshClient.newBuilder()
        .addInterceptor { chain ->
            if (baseUrl.isEmpty()) {
                throw ApiException(0, "API_NOT_CONFIGURED", "HIQEO_API_BASE_URL belum diatur.")
            }
            chain.proceed(chain.request())
        }
        .addInterceptor(RetryInterceptor(sleep))
        .addInterceptor(AuthInterceptor(tokenStore))
        .authenticator(TokenAuthenticator(tokenStore, refreshClient, "$baseUrl/v1/auth/refresh", json))
        .build()
}

fun buildRetrofit(baseUrl: String, client: OkHttpClient, json: Json): Retrofit =
    Retrofit.Builder()
        // Retrofit butuh URL valid walau API belum diatur; interceptor di atas menolak request-nya.
        .baseUrl(if (baseUrl.isEmpty()) "https://api.invalid/" else "$baseUrl/")
        .client(client)
        .addConverterFactory(json.asConverterFactory("application/json".toMediaType()))
        .build()

@Module
@InstallIn(SingletonComponent::class)
object NetworkModule {
    @Provides
    @Singleton
    fun json(): Json = hiqeoJson

    @Provides
    @Singleton
    fun retrofit(tokenStore: TokenStore, json: Json): Retrofit =
        buildRetrofit(apiBaseUrl, buildApiClient(apiBaseUrl, tokenStore, json), json)

    @Provides
    @Singleton
    fun authApi(retrofit: Retrofit): AuthApi = retrofit.create(AuthApi::class.java)

    @Provides
    @Singleton
    fun profileApi(retrofit: Retrofit): ProfileApi = retrofit.create(ProfileApi::class.java)

    @Provides
    @Singleton
    fun catalogApi(retrofit: Retrofit): CatalogApi = retrofit.create(CatalogApi::class.java)

    @Provides
    @Singleton
    fun hikeApi(retrofit: Retrofit): HikeApi = retrofit.create(HikeApi::class.java)

    @Provides
    @Singleton
    fun safetyApi(retrofit: Retrofit): SafetyApi = retrofit.create(SafetyApi::class.java)

    @Provides
    @Singleton
    fun presenceApi(retrofit: Retrofit): PresenceApi = retrofit.create(PresenceApi::class.java)

    // noBackupFilesDir: cache boleh hilang dan tidak ikut backup.
    @Provides
    @Singleton
    fun offlineGetCache(@ApplicationContext context: Context, json: Json): OfflineGetCache =
        OfflineGetCache(File(context.noBackupFilesDir, "api_cache"), json)

    @Provides
    @Singleton
    fun gpxRepository(@ApplicationContext context: Context, api: CatalogApi): GpxRepository =
        GpxRepository(api, File(context.noBackupFilesDir, "gpx_cache"))
}
