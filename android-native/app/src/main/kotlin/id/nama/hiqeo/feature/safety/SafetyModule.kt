package id.nama.hiqeo.feature.safety

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.PresenceApi
import id.nama.hiqeo.core.network.SafetyApi
import id.nama.hiqeo.core.push.PushTokenRegistrar
import id.nama.hiqeo.data.db.SafetyDao
import id.nama.hiqeo.feature.safety.application.SosLocationProvider
import id.nama.hiqeo.feature.safety.application.awaitOrNull
import id.nama.hiqeo.feature.safety.data.EmergencyContactRepository
import id.nama.hiqeo.feature.safety.data.SosSyncWorker
import id.nama.hiqeo.feature.safety.data.SosSyncer
import id.nama.hiqeo.feature.tracking.application.TrackingController
import java.util.UUID
import javax.inject.Singleton
import kotlinx.coroutines.flow.first
import kotlinx.serialization.json.Json

/** True hanya bila HiqeoApp berhasil memanggil `FirebaseApp.initializeApp` (kunci Firebase lengkap). */
fun isPushConfigured(context: Context): Boolean = FirebaseApp.getApps(context).isNotEmpty()

@Module
@InstallIn(SingletonComponent::class)
object SafetyModule {
    private val DEVICE_ID = stringPreferencesKey("hiqeo_device_id")

    @Provides
    @Singleton
    fun sosSyncer(@ApplicationContext context: Context, dao: SafetyDao, api: SafetyApi, json: Json, tokenStore: TokenStore) =
        SosSyncer(dao, api, json, isSignedIn = { tokenStore.current() != null }, scheduleRetry = { SosSyncWorker.enqueue(context, it) })

    @Provides
    @Singleton
    fun emergencyContacts(dao: SafetyDao, api: SafetyApi, json: Json, tokenStore: TokenStore) =
        EmergencyContactRepository(dao, api, json, currentUserId = { tokenStore.current()?.user?.id })

    @Provides
    @Singleton
    fun sosLocation(@ApplicationContext context: Context, controller: TrackingController) = SosLocationProvider(context, { controller.state.value })

    @Provides
    @Singleton
    fun pushTokenRegistrar(
        @ApplicationContext context: Context,
        api: PresenceApi,
        json: Json,
        tokenStore: TokenStore,
        dataStore: DataStore<Preferences>,
        location: SosLocationProvider,
    ) = PushTokenRegistrar(
        api = api,
        json = json,
        userId = { tokenStore.current()?.user?.id },
        // FirebaseMessaging.getInstance() melempar bila FirebaseApp belum ada, jadi selalu dijaga.
        fcmToken = { if (isPushConfigured(context)) FirebaseMessaging.getInstance().token.awaitOrNull() else null },
        // device_id bukan rahasia; disimpan polos di DataStore yang sama dengan sesi terenkripsi.
        deviceId = {
            dataStore.data.first()[DEVICE_ID] ?: UUID.randomUUID().toString().also { id -> dataStore.edit { it[DEVICE_ID] = id } }
        },
        lastLocation = { location.lastKnown() },
    )
}
