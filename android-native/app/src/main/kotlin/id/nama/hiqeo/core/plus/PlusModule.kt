package id.nama.hiqeo.core.plus

import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent

@Module
@InstallIn(SingletonComponent::class)
abstract class PlusModule {
    @Binds
    abstract fun subscriptionRepository(impl: MockSubscriptionRepository): SubscriptionRepository
}
