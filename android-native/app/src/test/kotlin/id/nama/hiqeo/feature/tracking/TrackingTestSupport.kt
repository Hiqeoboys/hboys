package id.nama.hiqeo.feature.tracking

import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.CheckpointStore
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionCheckpoint
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant

val TRACK_T0: Instant = Instant.parse("2027-06-01T08:00:00Z")

/** Titik bergerak 1,2 m/detik ke utara, sama dengan pointAt() di tes Dart. */
fun pointAt(seconds: Long, accuracy: Double = 5.0) = TrackPoint(
    lat = -6.9 + (1.2 * seconds) / 111195.0,
    lon = 107.6,
    timestampUtc = TRACK_T0.plusSeconds(seconds),
    accuracyM = accuracy,
    altitudeM = 1000 + seconds * 0.2,
)

class FakeClock(var now: Instant = TRACK_T0) : () -> Instant {
    override fun invoke() = now
}

class MemoryCheckpointStore : CheckpointStore {
    var value: TrackingSessionCheckpoint? = null

    override suspend fun load(expectedSessionId: String?) = value?.takeIf { expectedSessionId == null || it.sessionId == expectedSessionId }

    override suspend fun save(checkpoint: TrackingSessionCheckpoint) {
        value = checkpoint
    }

    override suspend fun clear(onlyIfSessionId: String?) {
        if (onlyIfSessionId == null || value?.sessionId == onlyIfSessionId) value = null
    }
}

fun inMemoryDb(): HiqeoDatabase =
    Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext(), HiqeoDatabase::class.java).build()

fun roomRepo(db: HiqeoDatabase, owner: () -> String? = { null }) = RoomTrackingRepository(db, db.trackingDao(), owner)
