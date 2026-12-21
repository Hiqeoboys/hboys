package id.nama.hiqeo.feature.tracking

import android.content.Context
import android.os.SystemClock
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.hasValidatedInternet
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.history.data.CloudBackupSyncer
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.tracking.application.SessionSignals
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.data.DataStoreCheckpointStore
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.CheckpointStore
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.service.TrackingService
import id.nama.hiqeo.feature.tracking.sync.FlushResult
import id.nama.hiqeo.feature.tracking.sync.HikeSyncWorker
import id.nama.hiqeo.feature.tracking.sync.HikeSyncer
import javax.inject.Singleton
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
    ) = TrackingController(
        repository = repository,
        checkpointStore = checkpointStore,
        currentUserId = { tokenStore.current()?.user?.id },
        startService = { TrackingService.start(context) },
        afterSessionSaved = {
            if (syncer.flushPending() == FlushResult.Retry) HikeSyncWorker.enqueue(context)
            achievements.onSessionSaved()
        },
        signals = SessionSignals(elapsedMs = SystemClock::elapsedRealtime, isOnline = context::hasValidatedInternet),
    )
}
