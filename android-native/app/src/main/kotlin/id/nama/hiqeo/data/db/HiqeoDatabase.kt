package id.nama.hiqeo.data.db

import androidx.room.Database
import androidx.room.RoomDatabase
import androidx.room.TypeConverters

/** DAO ditambahkan di fase yang memakai tabelnya (tracking Fase 3, SOS dan kontak Fase 4). */
@Database(
    entities = [
        SessionEntity::class,
        TrackPointEntity::class,
        SosEventEntity::class,
        EmergencyContactEntity::class,
    ],
    version = 1,
    exportSchema = true,
)
@TypeConverters(Converters::class)
abstract class HiqeoDatabase : RoomDatabase()
