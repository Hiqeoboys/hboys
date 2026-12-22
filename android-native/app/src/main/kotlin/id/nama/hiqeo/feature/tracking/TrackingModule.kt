package id.nama.hiqeo.feature.tracking

import android.content.Context
import android.os.SystemClock
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.preferencesDataStoreFile
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.hasValidatedInternet
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.history.data.CloudBackupSyncer
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.preparation.data.PreparationStore
import id.nama.hiqeo.feature.tracking.application.SessionSignals
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.data.DataStoreCheckpointStore
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.CheckpointStore
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.service.TrackingService
import id.nama.hiqeo.feature.tracking.sync.FlushResult
import id.nama.hiqeo.feature.tracking.sync.HikeSyncWorker
import id.nama.hiqeo.feature.tracking.sync.HikeSyncer
import javax.inject.Singleton
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.serialization.json.Json

@Module
@InstallIn(SingletonComponent::class)
object TrackingModule {
    @Provides
    @Singleton
    fun roomTrackingRepository(db: HiqeoDatabase, tokenStore: TokenStore) = RoomTrackingRepository(db, tokenStore)

    @Provides
    fun trackingRepository(repository: RoomTrackingRepository): TrackingRepository = repository

    @Provides
    @Singleton
    fun checkpointStore(@ApplicationContext context: Context): CheckpointStore = DataStoreCheckpointStore(context)

    @Provides
    @Singleton
    fun hikeSyncer(
        repository: RoomTrackingRepository,
        api: HikeApi,
        json: Json,
        tokenStore: TokenStore,
        catalog: MountainCatalogRepository,
        cloudBackup: CloudBackupSyncer,
    ) = HikeSyncer(repository, api, json, tokenStore, catalog::mountainDisplayName, cloudBackup::backupSessionAfterSync)

    @Provides
    @Singleton
    fun preparationStore(@ApplicationContext context: Context, tokenStore: TokenStore) = PreparationStore(
        PreferenceDataStoreFactory.create { context.preferencesDataStoreFile("preparation") },
        tokenStore.session.map { it?.user?.id ?: "guest" },
        { tokenStore.current()?.user?.id ?: "guest" },
    )

    /** Satu percobaan sync langsung setelah sesi disimpan; sisanya lewat WorkManager. */
    @Provides
    @Singleton
    fun trackingController(
        @ApplicationContext context: Context,
        repository: TrackingRepository,
        checkpointStore: CheckpointStore,
        tokenStore: TokenStore,
        syncer: HikeSyncer,
        achievements: AchievementSyncer,
        preparation: PreparationStore,
    ) = TrackingController(
        repository = repository,
        checkpointStore = checkpointStore,
        currentUserId = { tokenStore.current()?.user?.id },
        startService = { TrackingService.start(context) },
        afterSessionSaved = {
            val latest = repository.watchSessions().first().filter { it.status == TrackingSessionStatus.Completed }.maxByOrNull { it.startedAtUtc }
            if (latest?.isJogging == false) preparation.clearAfterHike()
            if (syncer.flushPending() == FlushResult.Retry) HikeSyncWorker.enqueue(context)
            achievements.onSessionSaved()
        },
        signals = SessionSignals(elapsedMs = SystemClock::elapsedRealtime, isOnline = context::hasValidatedInternet),
    )
}
