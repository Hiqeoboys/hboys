package id.nama.hiqeo.feature.tracking.sync

import android.content.Context
import androidx.hilt.work.HiltWorker
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import dagger.assisted.Assisted
import dagger.assisted.AssistedInject
import java.util.concurrent.TimeUnit

/** Pengganti HikeSyncOutboxWorker Flutter: dijalankan saat ada jaringan, backoff eksponensial mulai 10 detik. */
@HiltWorker
class HikeSyncWorker @AssistedInject constructor(
    @Assisted context: Context,
    @Assisted params: WorkerParameters,
    private val syncer: HikeSyncer,
) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result = when (syncer.flushPending()) {
        FlushResult.Done, FlushResult.Blocked -> Result.success()
        // Sesi tetap pending; dicoba lagi pada stop berikutnya atau saat aplikasi dibuka.
        FlushResult.Retry -> if (runAttemptCount + 1 >= MAX_ATTEMPTS) Result.failure() else Result.retry()
    }

    companion object {
        const val MAX_ATTEMPTS = 8
        private const val UNIQUE_NAME = "hike_sync"

        fun enqueue(context: Context) {
            val request = OneTimeWorkRequestBuilder<HikeSyncWorker>()
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 10, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(UNIQUE_NAME, ExistingWorkPolicy.KEEP, request)
        }
    }
}
