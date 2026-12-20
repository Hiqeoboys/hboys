package id.nama.hiqeo

import android.app.Application
import androidx.hilt.work.HiltWorkerFactory
import androidx.work.Configuration
import com.mapbox.common.MapboxOptions
import dagger.hilt.android.HiltAndroidApp
import id.nama.hiqeo.feature.tracking.sync.HikeSyncWorker
import javax.inject.Inject

@HiltAndroidApp
class HiqeoApp : Application(), Configuration.Provider {
    @Inject lateinit var workerFactory: HiltWorkerFactory

    // WorkManagerInitializer bawaan dimatikan di manifest; WorkManager dibuat saat pertama dipakai dengan factory Hilt.
    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder().setWorkerFactory(workerFactory).build()

    override fun onCreate() {
        super.onCreate()
        // Hanya token publik pk.*; build menolak sk.*. Kosong berarti peta Mapbox dimatikan.
        if (BuildConfig.MAPBOX_ACCESS_TOKEN.isNotBlank()) MapboxOptions.accessToken = BuildConfig.MAPBOX_ACCESS_TOKEN
        // Sesi pending dari pembukaan sebelumnya; worker tidak melakukan apa-apa bila tidak ada.
        HikeSyncWorker.enqueue(this)
    }
}
