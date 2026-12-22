package id.nama.hiqeo.feature.preparation.data

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.MutablePreferences
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.emptyPreferences
import androidx.datastore.preferences.core.stringPreferencesKey
import id.nama.hiqeo.feature.preparation.domain.PackingList
import id.nama.hiqeo.feature.preparation.domain.SoloHikePlan
import java.io.IOException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.Json

/**
 * Port `PackingListStore` dan `GroupHikePlanStore`: daftar perlengkapan dan rencana solo per akun (`_<userId|guest>`),
 * di DataStore `preparation` tanpa enkripsi karena tidak berisi rahasia.
 */
class PreparationStore(private val store: DataStore<Preferences>, owner: Flow<String>, private val currentOwner: () -> String) {
    private val data = store.data.catch { if (it is IOException) emit(emptyPreferences()) else throw it }

    val packing: Flow<PackingList> = combine(owner, data) { id, prefs -> decode(prefs[packingKey(id)], PackingList.serializer())?.sanitized() ?: PackingList() }
        .distinctUntilChanged()

    val plan: Flow<SoloHikePlan?> = combine(owner, data) { id, prefs -> decode(prefs[planKey(id)], SoloHikePlan.serializer()) }.distinctUntilChanged()

    /** Baca-ubah-tulis atomik, jadi ketukan cepat beruntun tidak saling menimpa. */
    suspend fun updatePacking(change: (PackingList) -> PackingList) {
        val key = packingKey(currentOwner())
        edit { prefs ->
            val current = decode(prefs[key], PackingList.serializer())?.sanitized() ?: PackingList()
            prefs[key] = JSON.encodeToString(PackingList.serializer(), change(current))
        }
    }

    suspend fun setPlan(plan: SoloHikePlan?) {
        val key = planKey(currentOwner())
        edit { prefs -> if (plan == null) prefs.remove(key) else prefs[key] = JSON.encodeToString(SoloHikePlan.serializer(), plan) }
    }

    /** `_resetPrepareHikeAfterStop` Flutter: pendakian selesai mengosongkan daftar dan rencana. */
    suspend fun clearAfterHike() {
        updatePacking(PackingList::cleared)
        setPlan(null)
    }

    /** Penyimpanan penuh atau rusak hanya membuat perubahan ini hilang, seperti `try/catch` prefs Flutter. */
    private suspend fun edit(block: (MutablePreferences) -> Unit) {
        try {
            store.edit { block(it) }
        } catch (_: IOException) {
        }
    }

    private fun <T> decode(raw: String?, serializer: KSerializer<T>): T? = raw?.let { runCatching { JSON.decodeFromString(serializer, it) }.getOrNull() }

    private companion object {
        val JSON = Json { ignoreUnknownKeys = true }
        fun packingKey(owner: String) = stringPreferencesKey("packing_list_$owner")
        fun planKey(owner: String) = stringPreferencesKey("solo_hike_plan_$owner")
    }
}
