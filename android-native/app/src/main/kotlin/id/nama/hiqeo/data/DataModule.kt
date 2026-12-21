package id.nama.hiqeo.data

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.preferencesDataStoreFile
import androidx.room.Room
import com.google.crypto.tink.Aead
import com.google.crypto.tink.KeyTemplates
import com.google.crypto.tink.RegistryConfiguration
import com.google.crypto.tink.aead.AeadConfig
import com.google.crypto.tink.integration.android.AndroidKeysetManager
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.data.db.SafetyDao
import id.nama.hiqeo.data.db.TrackingDao
import javax.inject.Singleton

@Module
@InstallIn(SingletonComponent::class)
object DataModule {
    @Provides
    @Singleton
    fun secureDataStore(@ApplicationContext context: Context): DataStore<Preferences> =
        PreferenceDataStoreFactory.create { context.preferencesDataStoreFile("hiqeo_secure") }

    @Provides
    @Singleton
    fun accountPrefs(@ApplicationContext context: Context): AccountPrefs =
        AccountPrefs(PreferenceDataStoreFactory.create { context.preferencesDataStoreFile("account_state") })

    @Provides
    @Singleton
    fun appPreferences(@ApplicationContext context: Context): AppPreferences =
        AppPreferences(PreferenceDataStoreFactory.create { context.preferencesDataStoreFile("app_settings") })

    /** Keyset AES-256-GCM yang dibungkus kunci master Android Keystore. */
    @Provides
    @Singleton
    fun aead(@ApplicationContext context: Context): Aead {
        AeadConfig.register()
        return AndroidKeysetManager.Builder()
            .withSharedPref(context, "hiqeo_aead_keyset", "hiqeo_keysets")
            .withKeyTemplate(KeyTemplates.get("AES256_GCM"))
            .withMasterKeyUri("android-keystore://hiqeo_master_key")
            .build()
            .keysetHandle
            .getPrimitive(RegistryConfiguration.get(), Aead::class.java)
    }

    @Provides
    @Singleton
    fun database(@ApplicationContext context: Context): HiqeoDatabase =
        Room.databaseBuilder(context, HiqeoDatabase::class.java, "hiqeo.db")
            .addMigrations(HiqeoDatabase.MIGRATION_1_2, HiqeoDatabase.MIGRATION_2_3, HiqeoDatabase.MIGRATION_3_4)
            .build()

    @Provides
    fun trackingDao(db: HiqeoDatabase): TrackingDao = db.trackingDao()

    @Provides
    fun safetyDao(db: HiqeoDatabase): SafetyDao = db.safetyDao()
}
