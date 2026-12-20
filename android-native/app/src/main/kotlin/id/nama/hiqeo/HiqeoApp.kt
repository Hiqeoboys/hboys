package id.nama.hiqeo

import android.app.Application
import com.mapbox.common.MapboxOptions
import dagger.hilt.android.HiltAndroidApp

@HiltAndroidApp
class HiqeoApp : Application() {
    override fun onCreate() {
        super.onCreate()
        // Hanya token publik pk.*; build menolak sk.*. Kosong berarti peta Mapbox dimatikan.
        if (BuildConfig.MAPBOX_ACCESS_TOKEN.isNotBlank()) MapboxOptions.accessToken = BuildConfig.MAPBOX_ACCESS_TOKEN
    }
}
