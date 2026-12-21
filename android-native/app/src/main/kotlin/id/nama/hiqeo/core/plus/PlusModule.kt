package id.nama.hiqeo.core.plus

import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.feature.map.offline.OfflineMapAccessGuard
import id.nama.hiqeo.feature.map.offline.PlusOfflineMapGuard

@Module
@InstallIn(SingletonComponent::class)
abstract class PlusModule {
    @Binds
    abstract fun subscriptionRepository(impl: MockSubscriptionRepository): SubscriptionRepository

    @Binds
    abstract fun offlineMapAccessGuard(impl: PlusOfflineMapGuard): OfflineMapAccessGuard
}
