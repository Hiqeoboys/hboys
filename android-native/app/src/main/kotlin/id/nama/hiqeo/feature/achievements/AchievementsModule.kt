package id.nama.hiqeo.feature.achievements

import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.AchievementApi
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.achievements.domain.AchievementCatalogLookup
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import javax.inject.Singleton
import kotlinx.serialization.json.Json

@Module
@InstallIn(SingletonComponent::class)
object AchievementsModule {
    @Provides
    @Singleton
    fun achievementSyncer(
        repository: TrackingRepository,
        api: AchievementApi,
        json: Json,
        prefs: AccountPrefs,
        tokenStore: TokenStore,
        catalog: MountainCatalogRepository,
    ): AchievementSyncer {
        var lookup: AchievementCatalogLookup? = null
        return AchievementSyncer(
            repository, api, json, prefs,
            catalog = { lookup ?: AchievementCatalogLookup.fromEntries(catalog.catalogEntries()).also { lookup = it } },
            currentUserId = { tokenStore.current()?.user?.id },
        )
    }
}
