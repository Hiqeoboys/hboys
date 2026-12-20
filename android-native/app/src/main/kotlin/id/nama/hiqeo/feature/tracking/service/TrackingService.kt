package id.nama.hiqeo.feature.tracking.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import dagger.hilt.android.AndroidEntryPoint
import id.nama.hiqeo.MainActivity
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.tracking.application.RecordingSession
import id.nama.hiqeo.feature.tracking.application.SessionRecovery
import id.nama.hiqeo.feature.tracking.application.TrackingAccessException
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.application.TrackingRuntime
import id.nama.hiqeo.feature.tracking.application.TrackingSessionHost
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import id.nama.hiqeo.feature.tracking.application.liveMovingSeconds
import id.nama.hiqeo.feature.tracking.domain.CheckpointStore
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.buildTrackingNotificationContent
import java.time.Instant
import javax.inject.Inject
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/**
 * Foreground service tipe `location` yang memegang TrackingRuntime, sensor langkah, dan wake lock.
 * Tidak memakai izin lokasi latar belakang: rekaman hanya dimulai dari aplikasi yang terlihat.
 * Bila sistem memulai ulang service (START_STICKY) tetapi startForeground ditolak
 * (ForegroundServiceStartNotAllowedException/SecurityException), notifikasi pemulihan ditampilkan lalu stopSelf.
 */
@AndroidEntryPoint
class TrackingService : Service(), TrackingSessionHost {
    @Inject lateinit var controller: TrackingController
    @Inject lateinit var repository: TrackingRepository
    @Inject lateinit var checkpointStore: CheckpointStore

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var runtime: TrackingRuntime? = null
    private var stepCounter: StepCounter? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var starting = false

    override val stepCount: Int? get() = stepCounter?.steps

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val systemRestart = intent == null
        if (!enterForeground()) {
            if (systemRestart) showRecoveryNotification(this) else controller.onServiceFailed("Layanan lokasi (GPS) dan izin lokasi perlu diaktifkan untuk merekam.")
            stopSelf()
            return START_NOT_STICKY
        }
        if (runtime == null && !starting) {
            starting = true
            scope.launch { startRuntime(allowNew = !systemRestart) }
        }
        return START_STICKY
    }

    private fun enterForeground(): Boolean {
        ensureChannels(this)
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION else 0
        return try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, buildNotification(controller.state.value), type)
            true
        } catch (_: SecurityException) {
            false
        } catch (_: IllegalStateException) {
            // ForegroundServiceStartNotAllowedException (API 31+) adalah IllegalStateException.
            false
        }
    }

    private suspend fun startRuntime(allowNew: Boolean) {
        val request = controller.pendingStartRequest()
        val recovered = SessionRecovery(repository, checkpointStore).recoverActive()
        val recording = when {
            recovered != null -> RecordingSession.resume(repository, checkpointStore, recovered)
            allowNew && request != null -> RecordingSession.startNew(
                repository,
                checkpointStore,
                trailId = request.second?.trailId,
                activityType = request.first,
                ownerUserId = controller.currentOwner(),
            ).also { rec ->
                request.second?.let { sel ->
                    repository.saveSession(rec.session.copy(mountainId = sel.mountainId, mountainName = sel.mountainName, trailName = sel.trailName))
                }
            }
            else -> null
        }
        if (recording == null) {
            finish()
            return
        }
        val rt = TrackingRuntime(recording, AndroidLocationSource(this), AndroidBatteryReader(this), scope, controller::onRuntimeUpdate, controller::onRuntimeError)
        try {
            rt.start()
        } catch (e: TrackingAccessException) {
            controller.onServiceFailed(e.message)
            rt.suspendRuntime()
            finish()
            return
        }
        runtime = rt
        stepCounter = StepCounter(this).apply {
            start()
            if (recording.isPaused) pause()
        }
        controller.attachHost(this, recovered?.points.orEmpty())
        updateWakeLock(paused = recording.isPaused)
        scope.launch {
            controller.state.map(::buildNotification).distinctUntilChanged { a, b ->
                a.extras.getString(Notification.EXTRA_TEXT) == b.extras.getString(Notification.EXTRA_TEXT) &&
                    a.extras.getString(Notification.EXTRA_TITLE) == b.extras.getString(Notification.EXTRA_TITLE)
            }.collect(::notify)
        }
        scope.launch {
            controller.state.collect { if (controller.checkSummitArrival()) controller.requestStop(reachedSummit = true) }
        }
    }

    override suspend fun pause() {
        runtime?.pause()
        stepCounter?.pause()
        updateWakeLock(paused = true)
    }

    override suspend fun resume() {
        runtime?.resume()
        stepCounter?.resume()
        updateWakeLock(paused = false)
    }

    override suspend fun stop(): TrackingSession? {
        val session = runtime?.stop()
        finish()
        return session
    }

    private fun finish() {
        release()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun release() {
        stepCounter?.stop()
        stepCounter = null
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
    }

    // Wake lock parsial hanya saat merekam dan tidak dijeda, sama dengan foreground task Flutter.
    private fun updateWakeLock(paused: Boolean) {
        if (paused) {
            wakeLock?.takeIf { it.isHeld }?.release()
            return
        }
        val lock = wakeLock ?: getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "hiqeo:tracking").also { wakeLock = it }
        if (!lock.isHeld) lock.acquire(WAKE_LOCK_TIMEOUT_MS)
    }

    override fun onDestroy() {
        // Membatalkan scope menutup callbackFlow lokasi: FusedLocation, LocationManager, dan barometer dilepas di awaitClose.
        release()
        scope.cancel()
        controller.detachHost(this)
        super.onDestroy()
    }

    private fun notify(notification: Notification) {
        if (NotificationManagerCompat.from(this).areNotificationsEnabled()) {
            getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(state: TrackingUiState): Notification {
        val status = state.status
        val content = buildTrackingNotificationContent(
            activityType = state.activityType,
            status = status,
            movingSeconds = liveMovingSeconds(status, state.statusReceivedAt, Instant.now()),
            progress = state.progress,
            isPaused = status?.isPaused == true,
            mountainName = state.selection?.mountainName,
            trailName = state.selection?.trailName,
        )
        return NotificationCompat.Builder(this, CHANNEL_TRACKING)
            .setSmallIcon(R.drawable.ic_lucide_activity)
            .setContentTitle(content.title)
            .setContentText(content.text)
            .setContentIntent(openAppIntent(this))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    companion object {
        private const val NOTIFICATION_ID = 4101
        private const val RECOVERY_NOTIFICATION_ID = 4102
        private const val CHANNEL_TRACKING = "tracking"
        private const val CHANNEL_RECOVERY = "tracking_recovery"
        private const val WAKE_LOCK_TIMEOUT_MS = 12L * 60 * 60 * 1000

        /** Dipanggil hanya dari aplikasi yang terlihat (izin while-in-use berlaku). */
        fun start(context: Context) {
            ContextCompat.startForegroundService(context, Intent(context, TrackingService::class.java))
        }

        private fun openAppIntent(context: Context): PendingIntent = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        private fun ensureChannels(context: Context) {
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_TRACKING, context.getString(R.string.tracking_channel_name), NotificationManager.IMPORTANCE_LOW),
            )
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_RECOVERY, context.getString(R.string.tracking_recovery_channel_name), NotificationManager.IMPORTANCE_DEFAULT),
            )
        }

        /** Sesi aktif masih di Room; mengetuk notifikasi membuka aplikasi, lalu rekaman dipulihkan. */
        fun showRecoveryNotification(context: Context) {
            ensureChannels(context)
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return
            val notification = NotificationCompat.Builder(context, CHANNEL_RECOVERY)
                .setSmallIcon(R.drawable.ic_lucide_activity)
                .setContentTitle(context.getString(R.string.tracking_recovery_title))
                .setContentText(context.getString(R.string.tracking_recovery_text))
                .setContentIntent(openAppIntent(context))
                .setAutoCancel(true)
                .build()
            context.getSystemService(NotificationManager::class.java).notify(RECOVERY_NOTIFICATION_ID, notification)
        }
    }
}
