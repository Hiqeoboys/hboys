package id.nama.hiqeo.feature.history

import android.content.Context
import android.os.Build
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.BackupApi
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.hasValidatedInternet
import id.nama.hiqeo.core.network.isOnWifi
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.history.data.CloudBackupSyncer
import id.nama.hiqeo.feature.history.data.HistoryHydrator
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import javax.inject.Singleton
import kotlinx.serialization.json.Json

@Module
@InstallIn(SingletonComponent::class)
object HistoryModule {
    @Provides
    @Singleton
    fun historyHydrator(
        api: HikeApi,
        repository: TrackingRepository,
        json: Json,
        prefs: AccountPrefs,
        tokenStore: TokenStore,
        catalog: MountainCatalogRepository,
    ) = HistoryHydrator(api, repository, json, prefs, { tokenStore.current()?.user?.id }, catalog::mountainDisplayName)

    @Provides
    @Singleton
    fun cloudBackupSyncer(
        @ApplicationContext context: Context,
        api: BackupApi,
        repository: TrackingRepository,
        json: Json,
        prefs: AccountPrefs,
        tokenStore: TokenStore,
    ) = CloudBackupSyncer(
        api = api,
        repository = repository,
        json = json,
        prefs = prefs,
        currentUser = { tokenStore.current()?.user },
        isWifiConnected = context::isOnWifi,
        hasInternet = context::hasValidatedInternet,
        deviceName = { "${Build.BRAND} ${Build.MODEL}".trim().ifEmpty { "Android" } },
    )
}
