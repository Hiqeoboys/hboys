package id.nama.hiqeo

import android.app.Application
import androidx.hilt.work.HiltWorkerFactory
import androidx.work.Configuration
import androidx.work.ExistingWorkPolicy
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.mapbox.common.MapboxOptions
import dagger.hilt.android.HiltAndroidApp
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.BareHttpClient
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.push.PushTokenRegistrar
import id.nama.hiqeo.core.push.SafetyNotifications
import id.nama.hiqeo.core.realtime.RealtimeLifecycle
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.history.data.CloudBackupSyncer
import id.nama.hiqeo.feature.history.data.HistoryHydrator
import id.nama.hiqeo.feature.safety.data.SosSyncWorker
import id.nama.hiqeo.feature.safety.domain.SosFix
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.social.data.CommunityRepository
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.sync.HikeSyncWorker
import javax.inject.Inject
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient

@HiltAndroidApp
class HiqeoApp : Application(), Configuration.Provider, SingletonImageLoader.Factory {
    @Inject lateinit var workerFactory: HiltWorkerFactory

    @Inject lateinit var tokenStore: TokenStore

    @Inject lateinit var pushRegistrar: PushTokenRegistrar

    @Inject lateinit var trackingController: TrackingController

    @Inject lateinit var historyHydrator: HistoryHydrator

    @Inject lateinit var cloudBackup: CloudBackupSyncer

    @Inject lateinit var achievements: AchievementSyncer

    @Inject lateinit var accountPrefs: AccountPrefs

    @Inject lateinit var apiCache: OfflineGetCache

    @Inject lateinit var realtimeLifecycle: RealtimeLifecycle

    @Inject lateinit var plus: PlusRepository

    @Inject lateinit var communities: CommunityRepository

    @Inject lateinit var blocks: BlockRepository

    @Inject @BareHttpClient
    lateinit var bareClient: OkHttpClient

    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    // WorkManagerInitializer bawaan dimatikan di manifest; WorkManager dibuat saat pertama dipakai dengan factory Hilt.
    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder().setWorkerFactory(workerFactory).build()

    // Gambar (avatar R2, URL publik) lewat klien tanpa AuthInterceptor/TokenAuthenticator: token Hiqeo tidak pernah ikut.
    override fun newImageLoader(context: PlatformContext): ImageLoader =
        ImageLoader.Builder(context).components { add(OkHttpNetworkFetcherFactory(callFactory = { bareClient })) }.build()

    override fun onCreate() {
        super.onCreate()
        // Hanya token publik pk.*; build menolak sk.*. Kosong berarti peta Mapbox dimatikan.
        if (BuildConfig.MAPBOX_ACCESS_TOKEN.isNotBlank()) MapboxOptions.accessToken = BuildConfig.MAPBOX_ACCESS_TOKEN
        initFirebase()
        // Sesi pending dari pembukaan sebelumnya; worker tidak melakukan apa-apa bila tidak ada.
        HikeSyncWorker.enqueue(this)
        SosSyncWorker.enqueue(this, policy = ExistingWorkPolicy.KEEP)
        realtimeLifecycle.attach()
        appScope.launch {
            tokenStore.load()
            var previous: String? = null
            // Login, logout, atau tamu: daftarkan ulang token FCM ke akun atau sebagai perangkat anonim.
            tokenStore.session.map { it?.user?.id }.distinctUntilChanged().collect { userId ->
                previous?.takeIf { it != userId }?.let { old ->
                    // Akun keluar atau berganti: cache GET privat dihapus (katalog tetap), dan login ulang menunggu hidrasi lagi.
                    apiCache.clearPrivate()
                    accountPrefs.resetHistoryHydrated(old)
                    // Slot peta offline gratis direset seperti Flutter; berkas peta di disk tidak disentuh.
                    accountPrefs.clearOfflineSlots()
                    // Penanda baca chat akun lama dibuang; badge Sosial akun baru dihitung dari kursor server lagi.
                    accountPrefs.clearChatReadMarks(old)
                    communities.clearForAccountChange()
                    blocks.clearForAccountChange()
                }
                previous = userId
                pushRegistrar.register()
                if (userId != null) {
                    SosSyncWorker.enqueue(this@HiqeoApp) // Antrean yang tertahan sesi habis (401).
                    launch { hydrateThenSyncAchievements(userId) }
                }
            }
        }
        appScope.launch {
            tokenStore.load()
            // Profil (is_plus, paket, kedaluwarsa) berubah atau akun berganti: hitung ulang Plus. Token akun lain dibuang di sini.
            tokenStore.session.map { it?.user }.distinctUntilChanged().collect { plus.refresh() }
        }
        appScope.launch {
            trackingController.state.mapNotNull { it.status?.lastPoint }.collect { p ->
                pushRegistrar.syncDeviceLocation(SosFix(p.lat, p.lon, p.accuracyM, p.altitudeM))
            }
        }
    }

    /**
     * Saat login dan aplikasi dibuka: tarik riwayat akun sekali per login (tarik ulang manual di layar Riwayat), lalu kirim
     * pencapaian yang tertunda. Offline: dicoba lagi saat aplikasi dibuka berikutnya.
     */
    private suspend fun hydrateThenSyncAchievements(userId: String) {
        val hydrated = try {
            if (!accountPrefs.isHistoryHydrated(userId)) historyHydrator.hydrate()
            true
        } catch (_: ApiException) {
            // Flag hidrasi tidak diset, jadi sync pencapaian dan pemulihan backup tetap menunggu.
            false
        }
        if (hydrated) cloudBackup.restoreOnLogin()
        achievements.syncIfNeeded()
    }

    /**
     * Tanpa plugin google-services: `FirebaseInitProvider` dihapus di manifest dan FirebaseApp dibuat dari
     * BuildConfig (keys.properties). Satu nilai kosong berarti push nonaktif dan aplikasi tetap jalan normal.
     */
    private fun initFirebase() {
        val values = listOf(BuildConfig.FIREBASE_APP_ID, BuildConfig.FIREBASE_API_KEY, BuildConfig.FIREBASE_PROJECT_ID, BuildConfig.FIREBASE_GCM_SENDER_ID)
        if (values.any { it.isBlank() } || FirebaseApp.getApps(this).isNotEmpty()) return
        FirebaseApp.initializeApp(
            this,
            FirebaseOptions.Builder()
                .setApplicationId(BuildConfig.FIREBASE_APP_ID)
                .setApiKey(BuildConfig.FIREBASE_API_KEY)
                .setProjectId(BuildConfig.FIREBASE_PROJECT_ID)
                .setGcmSenderId(BuildConfig.FIREBASE_GCM_SENDER_ID)
                .build(),
        )
        SafetyNotifications.ensureChannels(this)
    }
}
