package id.nama.hiqeo.core.push

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import dagger.hilt.android.AndroidEntryPoint
import id.nama.hiqeo.MainActivity
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.feature.safety.application.SosLocationProvider
import javax.inject.Inject
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json

/** Hanya aktif bila FirebaseApp diinisialisasi (lihat HiqeoApp); tanpa kunci Firebase tidak ada token, jadi tidak ada pesan. */
@AndroidEntryPoint
class HiqeoMessagingService : FirebaseMessagingService() {
    @Inject lateinit var registrar: PushTokenRegistrar

    @Inject lateinit var alerts: SafetyAlerts

    @Inject lateinit var tokenStore: TokenStore

    @Inject lateinit var location: SosLocationProvider

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onNewToken(token: String) {
        scope.launch { registrar.register(token) }
    }

    // Dipanggil di thread latar dengan jatah ±20 detik; runBlocking aman di sini.
    override fun onMessageReceived(message: RemoteMessage) {
        val action = decidePush(message.data, tokenStore.current()?.user?.id) {
            runBlocking { location.lastKnown() }?.let { it.lat to it.lon }
        }
        when (action) {
            is PushAction.Sos -> if (alerts.firstTime(action.alert.sosId)) {
                if (alerts.appInForeground) alerts.show(action.alert) else SafetyNotifications.showSos(this, action.alert)
            }
            is PushAction.ContactRequest -> SafetyNotifications.showContactRequest(this, action.title, action.body)
            PushAction.Ignore -> Unit
        }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}

/** Notifikasi saat aplikasi di latar. Tanpa full-screen intent dan tanpa SYSTEM_ALERT_WINDOW. */
object SafetyNotifications {
    const val CHANNEL_SOS = "hiqeo_sos_urgent"
    const val CHANNEL_SOCIAL = "hiqeo_social_prep"
    const val EXTRA_ALERT = "id.nama.hiqeo.push.ALERT"
    const val EXTRA_OPEN_CONTACTS = "id.nama.hiqeo.push.OPEN_CONTACTS"
    private const val CONTACT_REQUEST_ID = 4100

    fun ensureChannels(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_SOS, context.getString(R.string.push_channel_sos), NotificationManager.IMPORTANCE_HIGH).apply {
                description = context.getString(R.string.push_channel_sos_desc)
            },
        )
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_SOCIAL, context.getString(R.string.push_channel_social), NotificationManager.IMPORTANCE_DEFAULT),
        )
    }

    fun showSos(context: Context, alert: SosAlert) {
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_ALERT, Json.encodeToString(SosAlert.serializer(), alert))
        post(context, CHANNEL_SOS, alert.sosId.hashCode(), alert.title, alert.body, intent, urgent = true)
    }

    fun showContactRequest(context: Context, title: String, body: String) {
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_OPEN_CONTACTS, true)
        post(context, CHANNEL_SOCIAL, CONTACT_REQUEST_ID, title, body, intent, urgent = false)
    }

    private fun post(context: Context, channel: String, id: Int, title: String, body: String, intent: Intent, urgent: Boolean) {
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return
        ensureChannels(context)
        val notification = NotificationCompat.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_lucide_siren)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(if (urgent) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(if (urgent) NotificationCompat.CATEGORY_ALARM else NotificationCompat.CATEGORY_SOCIAL)
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(context, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            .build()
        context.getSystemService(NotificationManager::class.java).notify(id, notification)
    }
}
