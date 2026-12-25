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
import javax.inject.Qualifier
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

/**
 * Klien tanpa interceptor auth, retry, atau authenticator. Dipakai untuk refresh token, PUT presigned R2, dan
 * gambar Coil: token Hiqeo tidak boleh terkirim ke host lain, dan header tambahan merusak tanda tangan R2.
 */
@Qualifier
@Retention(AnnotationRetention.BINARY)
annotation class BareHttpClient

fun buildBareClient(): OkHttpClient = OkHttpClient.Builder()
    .connectTimeout(15, TimeUnit.SECONDS)
    .readTimeout(25, TimeUnit.SECONDS)
    .writeTimeout(25, TimeUnit.SECONDS)
    .build()

fun buildApiClient(
    baseUrl: String,
    tokenStore: TokenStore,
    json: Json,
    sleep: (Long) -> Unit = Thread::sleep,
    refreshClient: OkHttpClient = buildBareClient(),
): OkHttpClient {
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

/**
 * OkHttp mengulang request sendiri saat koneksi putus, termasuk POST yang sudah sampai ke server. Untuk endpoint yang
 * tidak mencegah pengajuan ganda, pengulangan itu dimatikan; GET dan PUT tetap diulang oleh [RetryInterceptor].
 */
fun Retrofit.withoutSilentRetry(): Retrofit =
    newBuilder().client((callFactory() as OkHttpClient).newBuilder().retryOnConnectionFailure(false).build()).build()

@Module
@InstallIn(SingletonComponent::class)
object NetworkModule {
    @Provides
    @Singleton
    fun json(): Json = hiqeoJson

    @Provides
    @Singleton
    @BareHttpClient
    fun bareClient(): OkHttpClient = buildBareClient()

    @Provides
    @Singleton
    fun retrofit(tokenStore: TokenStore, json: Json, @BareHttpClient bare: OkHttpClient): Retrofit =
        buildRetrofit(apiBaseUrl, buildApiClient(apiBaseUrl, tokenStore, json, refreshClient = bare), json)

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

    @Provides
    @Singleton
    fun achievementApi(retrofit: Retrofit): AchievementApi = retrofit.create(AchievementApi::class.java)

    @Provides
    @Singleton
    fun friendApi(retrofit: Retrofit): FriendApi = retrofit.create(FriendApi::class.java)

    @Provides
    @Singleton
    fun reportApi(retrofit: Retrofit): ReportApi = retrofit.create(ReportApi::class.java)

    @Provides
    @Singleton
    fun mediaApi(retrofit: Retrofit): MediaApi = retrofit.create(MediaApi::class.java)

    @Provides
    @Singleton
    fun communityApi(retrofit: Retrofit): CommunityApi = retrofit.create(CommunityApi::class.java)

    @Provides
    @Singleton
    fun muteApi(retrofit: Retrofit): MuteApi = retrofit.create(MuteApi::class.java)

    @Provides
    @Singleton
    fun notificationApi(retrofit: Retrofit): NotificationApi = retrofit.create(NotificationApi::class.java)

    @Provides
    @Singleton
    fun plusApi(retrofit: Retrofit): PlusApi = retrofit.withoutSilentRetry().create(PlusApi::class.java)

    @Provides
    @Singleton
    fun jejakApi(retrofit: Retrofit): JejakApi = retrofit.withoutSilentRetry().create(JejakApi::class.java)

    @Provides
    @Singleton
    fun leaderboardApi(retrofit: Retrofit): LeaderboardApi = retrofit.create(LeaderboardApi::class.java)

    @Provides
    @Singleton
    fun backupApi(retrofit: Retrofit): BackupApi = retrofit.create(BackupApi::class.java)

    @Provides
    @Singleton
    fun stravaApi(retrofit: Retrofit): StravaApi = retrofit.create(StravaApi::class.java)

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
