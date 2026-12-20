package id.nama.hiqeo

import android.app.Application
import androidx.hilt.work.HiltWorkerFactory
import androidx.work.Configuration
import androidx.work.ExistingWorkPolicy
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.mapbox.common.MapboxOptions
import dagger.hilt.android.HiltAndroidApp
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.push.PushTokenRegistrar
import id.nama.hiqeo.core.push.SafetyNotifications
import id.nama.hiqeo.feature.safety.data.SosSyncWorker
import id.nama.hiqeo.feature.safety.domain.SosFix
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

@HiltAndroidApp
class HiqeoApp : Application(), Configuration.Provider {
    @Inject lateinit var workerFactory: HiltWorkerFactory

    @Inject lateinit var tokenStore: TokenStore

    @Inject lateinit var pushRegistrar: PushTokenRegistrar

    @Inject lateinit var trackingController: TrackingController

    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    // WorkManagerInitializer bawaan dimatikan di manifest; WorkManager dibuat saat pertama dipakai dengan factory Hilt.
    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder().setWorkerFactory(workerFactory).build()

    override fun onCreate() {
        super.onCreate()
        // Hanya token publik pk.*; build menolak sk.*. Kosong berarti peta Mapbox dimatikan.
        if (BuildConfig.MAPBOX_ACCESS_TOKEN.isNotBlank()) MapboxOptions.accessToken = BuildConfig.MAPBOX_ACCESS_TOKEN
        initFirebase()
        // Sesi pending dari pembukaan sebelumnya; worker tidak melakukan apa-apa bila tidak ada.
        HikeSyncWorker.enqueue(this)
        SosSyncWorker.enqueue(this, policy = ExistingWorkPolicy.KEEP)
        appScope.launch {
            tokenStore.load()
            // Login, logout, atau tamu: daftarkan ulang token FCM ke akun atau sebagai perangkat anonim.
            tokenStore.session.map { it?.user?.id }.distinctUntilChanged().collect { userId ->
                pushRegistrar.register()
                if (userId != null) SosSyncWorker.enqueue(this@HiqeoApp) // Antrean yang tertahan sesi habis (401).
            }
        }
        appScope.launch {
            trackingController.state.mapNotNull { it.status?.lastPoint }.collect { p ->
                pushRegistrar.syncDeviceLocation(SosFix(p.lat, p.lon, p.accuracyM, p.altitudeM))
            }
        }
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
