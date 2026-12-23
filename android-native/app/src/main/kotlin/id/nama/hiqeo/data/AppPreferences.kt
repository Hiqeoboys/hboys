package id.nama.hiqeo.data

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

enum class ThemeMode(val label: String) { System("Ikuti sistem"), Light("Terang"), Dark("Gelap") }

/** Setelan perangkat (DataStore `app_settings`), tidak per akun. */
class AppPreferences(private val store: DataStore<Preferences>) {
    val themeMode: Flow<ThemeMode> = store.data.map { prefs -> ThemeMode.entries.firstOrNull { it.name == prefs[THEME] } ?: ThemeMode.System }

    /** Sama dengan `hiqeo_wifi_only_download` Flutter, default true. */
    val wifiOnlyDownload: Flow<Boolean> = store.data.map { it[WIFI_ONLY] ?: true }

    suspend fun isWifiOnlyDownload(): Boolean = wifiOnlyDownload.first()

    /** Tawaran notifikasi setelah masuk akun sudah pernah tampil. */
    val notificationOffered: Flow<Boolean> = store.data.map { it[NOTIFICATION_OFFERED] ?: false }

    suspend fun setNotificationOffered() {
        store.edit { it[NOTIFICATION_OFFERED] = true }
    }

    suspend fun setThemeMode(mode: ThemeMode) {
        store.edit { it[THEME] = mode.name }
    }

    suspend fun setWifiOnlyDownload(value: Boolean) {
        store.edit { it[WIFI_ONLY] = value }
    }

    private companion object {
        val THEME = stringPreferencesKey("theme_mode")
        val WIFI_ONLY = booleanPreferencesKey("hiqeo_wifi_only_download")
        val NOTIFICATION_OFFERED = booleanPreferencesKey("notification_offered")
    }
}
