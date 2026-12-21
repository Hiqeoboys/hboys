package id.nama.hiqeo.data

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import java.time.Instant
import kotlinx.coroutines.flow.first

/**
 * Status lokal per akun (DataStore `account_state`, tidak dienkripsi karena tidak berisi rahasia). Setiap kunci berakhiran
 * `_<userId>`, sama seperti namespace prefs Flutter, supaya dua akun di satu HP tidak bercampur.
 */
class AccountPrefs(private val store: DataStore<Preferences>) {
    private fun hydrated(userId: String) = booleanPreferencesKey("history_hydrated_$userId")
    private fun pins(userId: String) = stringPreferencesKey("achievements_pinned_$userId")
    private fun lastSync(userId: String) = stringPreferencesKey("achievements_last_server_sync_$userId")
    private fun pending(userId: String) = booleanPreferencesKey("achievements_pending_sync_$userId")
    private fun mutes(userId: String) = stringPreferencesKey("chat_mutes_$userId")
    private fun readMarks(userId: String) = stringPreferencesKey("chat_read_marks_$userId")
    private fun backupAutoKey(userId: String) = booleanPreferencesKey("backup_auto_$userId")
    private fun backupWifiOnlyKey(userId: String) = booleanPreferencesKey("backup_wifi_only_$userId")
    private fun backupLastSyncKey(userId: String) = stringPreferencesKey("backup_last_sync_$userId")

    suspend fun isHistoryHydrated(userId: String): Boolean = store.data.first()[hydrated(userId)] == true

    suspend fun setHistoryHydrated(userId: String) {
        store.edit { it[hydrated(userId)] = true }
    }

    /** Dipanggil saat akun keluar: login ulang harus menunggu `GET /v1/hikes` lagi sebelum pencapaian disinkron. */
    suspend fun resetHistoryHydrated(userId: String) {
        store.edit { it.remove(hydrated(userId)) }
    }

    suspend fun pinnedBadgeIds(userId: String): List<String> =
        store.data.first()[pins(userId)]?.split(',')?.filter { it.isNotBlank() }.orEmpty()

    suspend fun setPinnedBadgeIds(userId: String, ids: List<String>) {
        store.edit { it[pins(userId)] = ids.joinToString(",") }
    }

    /** Null berarti akun ini belum pernah sinkron dari HP ini. */
    suspend fun lastServerSync(userId: String): Instant? =
        store.data.first()[lastSync(userId)]?.let { runCatching { Instant.parse(it) }.getOrNull() }

    suspend fun isAchievementSyncPending(userId: String): Boolean = store.data.first()[pending(userId)] == true

    suspend fun setAchievementSyncPending(userId: String, value: Boolean) {
        store.edit { it[pending(userId)] = value }
    }

    suspend fun markAchievementSynced(userId: String, serverTime: Instant) {
        store.edit {
            it[lastSync(userId)] = serverTime.toString()
            it[pending(userId)] = false
        }
    }

    /** downloadKey yang memegang satu slot peta offline gratis untuk [scope] (`user_<id>` atau `guest`). */
    suspend fun offlineSlot(scope: String): String? = store.data.first()[slot(scope)]

    suspend fun setOfflineSlot(scope: String, downloadKey: String) {
        store.edit { it[slot(scope)] = downloadKey }
    }

    suspend fun clearOfflineSlot(scope: String) {
        store.edit { it.remove(slot(scope)) }
    }

    /** Saat akun keluar atau berganti (setara resetForAccountChange Flutter). Berkas peta di disk tidak disentuh. */
    suspend fun clearOfflineSlots() {
        store.edit { prefs -> prefs.asMap().keys.filter { it.name.startsWith(SLOT_PREFIX) }.forEach { prefs.remove(it) } }
    }

    private fun slot(scope: String) = stringPreferencesKey("$SLOT_PREFIX$scope")

    /** JSON mute ruang chat (lihat ChatMuteRepository); dibaca juga oleh service FCM saat proses dibangunkan push. */
    suspend fun chatMutes(userId: String): String? = store.data.first()[mutes(userId)]

    suspend fun setChatMutes(userId: String, raw: String) {
        store.edit { it[mutes(userId)] = raw }
    }

    /** JSON penanda baca ruang komunitas (`encodeReadMarks`), supaya titik unread tidak muncul lagi setelah proses mati. */
    suspend fun chatReadMarks(userId: String): String? = store.data.first()[readMarks(userId)]

    suspend fun setChatReadMarks(userId: String, raw: String) {
        store.edit { it[readMarks(userId)] = raw }
    }

    /** Saat akun keluar atau berganti; kursor server tetap menjadi sumber setelah login lagi. */
    suspend fun clearChatReadMarks(userId: String) {
        store.edit { it.remove(readMarks(userId)) }
    }

    /** Backup cloud otomatis per akun (default aktif bagi pengguna Plus, sama seperti SharedPreferences Flutter). */
    suspend fun isBackupAuto(userId: String): Boolean = store.data.first()[backupAutoKey(userId)] != false

    suspend fun setBackupAuto(userId: String, enabled: Boolean) {
        store.edit { it[backupAutoKey(userId)] = enabled }
    }

    /** Backup cloud hanya lewat Wi-Fi per akun (default `true`). */
    suspend fun isBackupWifiOnly(userId: String): Boolean = store.data.first()[backupWifiOnlyKey(userId)] != false

    suspend fun setBackupWifiOnly(userId: String, wifiOnly: Boolean) {
        store.edit { it[backupWifiOnlyKey(userId)] = wifiOnly }
    }

    suspend fun lastBackupAt(userId: String): Instant? =
        store.data.first()[backupLastSyncKey(userId)]?.let { runCatching { Instant.parse(it) }.getOrNull() }

    suspend fun setLastBackupAt(userId: String, instant: Instant) {
        store.edit { it[backupLastSyncKey(userId)] = instant.toString() }
    }

    private companion object {
        const val SLOT_PREFIX = "offline_slot_"
    }
}
