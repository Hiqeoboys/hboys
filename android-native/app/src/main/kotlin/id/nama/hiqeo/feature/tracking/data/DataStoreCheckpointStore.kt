package id.nama.hiqeo.feature.tracking.data

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStoreFile
import id.nama.hiqeo.feature.tracking.domain.CheckpointStore
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionCheckpoint
import java.io.IOException
import kotlinx.coroutines.flow.first

// Port dari TrackingSessionCheckpointStore (tracking_session_checkpoint.dart). Checkpoint tidak memuat
// rahasia, jadi DataStore biasa tanpa AEAD, sama dengan SharedPreferences di Flutter.
class DataStoreCheckpointStore(private val dataStore: DataStore<Preferences>) : CheckpointStore {
    constructor(context: Context) : this(PreferenceDataStoreFactory.create { context.preferencesDataStoreFile("tracking_state") })

    override suspend fun load(expectedSessionId: String?): TrackingSessionCheckpoint? {
        val raw = try {
            dataStore.data.first()[KEY]
        } catch (_: IOException) {
            null
        } ?: return null
        val checkpoint = TrackingSessionCheckpoint.fromJson(raw) ?: return null
        return checkpoint.takeIf { expectedSessionId == null || it.sessionId == expectedSessionId }
    }

    override suspend fun save(checkpoint: TrackingSessionCheckpoint) {
        try {
            dataStore.edit { it[KEY] = checkpoint.toJson() }
        } catch (_: IOException) {
            // Checkpoint hanya pelengkap; titik GPS sudah aman di Room.
        }
    }

    override suspend fun clear(onlyIfSessionId: String?) {
        try {
            dataStore.edit { prefs ->
                val current = prefs[KEY]?.let(TrackingSessionCheckpoint::fromJson)
                if (onlyIfSessionId == null || current == null || current.sessionId == onlyIfSessionId) prefs.remove(KEY)
            }
        } catch (_: IOException) {
        }
    }

    private companion object {
        val KEY = stringPreferencesKey("hiqeo_tracking_session_checkpoint_v1")
    }
}
