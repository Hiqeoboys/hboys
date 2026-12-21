package id.nama.hiqeo.core.realtime

import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.BareHttpClient
import id.nama.hiqeo.core.network.PresenceApi
import id.nama.hiqeo.core.network.apiBaseUrl
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.presence.PresenceHeartbeat
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient

/**
 * WebSocket dan heartbeat hanya hidup saat sudah login dan proses di foreground (ProcessLifecycleOwner STARTED, K6).
 * Di latar, push FCM yang mengantar pesan. Akun keluar atau berganti: koneksi lama ditutup sebelum yang baru dibuka.
 */
@Singleton
class RealtimeLifecycle @Inject constructor(
    private val realtime: RealtimeClient,
    private val heartbeat: PresenceHeartbeat,
    private val tokenStore: TokenStore,
) {
    /** Panggil sekali dari main thread (Application.onCreate). */
    fun attach(owner: LifecycleOwner = ProcessLifecycleOwner.get()) {
        owner.lifecycleScope.launch {
            owner.repeatOnLifecycle(Lifecycle.State.STARTED) {
                tokenStore.session.map { it?.user?.id }.distinctUntilChanged().collectLatest { userId ->
                    if (userId == null) {
                        realtime.stop()
                        return@collectLatest
                    }
                    realtime.start()
                    heartbeat.start()
                    try {
                        awaitCancellation()
                    } finally {
                        withContext(NonCancellable) {
                            heartbeat.stop()
                            realtime.stop(clearSubscriptions = false)
                        }
                    }
                }
            }
        }
    }
}

@Module
@InstallIn(SingletonComponent::class)
object RealtimeModule {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    @Provides
    @Singleton
    fun realtimeClient(@BareHttpClient bare: OkHttpClient, tokenStore: TokenStore, presence: PresenceApi, json: Json) = RealtimeClient(
        // Klien bersih: tanpa AuthInterceptor/TokenAuthenticator. Ping frame WS tiap 25 detik juga mendeteksi koneksi mati.
        client = bare.newBuilder().pingInterval(25, TimeUnit.SECONDS).build(),
        url = if (apiBaseUrl.isEmpty()) "" else "$apiBaseUrl/v1/ws",
        accessToken = { tokenStore.current()?.accessToken },
        refreshSession = { refreshViaHeartbeat(presence, json) },
        json = json,
        scope = scope,
    )

    @Provides
    @Singleton
    fun presenceHeartbeat(presence: PresenceApi, json: Json) = PresenceHeartbeat(ping = { apiCall(json) { presence.heartbeat() } }, scope = scope)
}
