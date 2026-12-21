package id.nama.hiqeo.feature.achievements.domain

import id.nama.hiqeo.feature.map.data.GpxCatalog
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Port grup "Catalog hygiene & completeness" dan "Dual-Layer Streak & Recovery Shield" dari
// app/test/unit/achievements_system_test.dart. Zona WIB dipatok supaya hasil tidak bergantung zona mesin.
class AchievementEngineTest {
    private val zone = ZoneId.of("Asia/Jakarta")
    private val entries = GpxCatalog.parse(File("src/main/assets", GpxCatalog.ASSET_PATH).readText()).entries
    private val catalog = AchievementCatalogLookup.fromEntries(entries)

    private fun local(y: Int, mo: Int, d: Int, h: Int, mi: Int = 0) = LocalDateTime.of(y, mo, d, h, mi)
    private fun utc(t: LocalDateTime): Instant = t.atZone(zone).toInstant()

    private fun evaluate(samples: List<HikeSample>, now: LocalDateTime, lastSynced: Instant? = null) =
        AchievementEngine.evaluate(samples, catalog, now = utc(now), zone = zone, lastSyncedServerAtUtc = lastSynced)

    private fun hike(
        id: String,
        start: LocalDateTime,
        wall: Duration? = null,
        distanceM: Double = 5000.0,
        movingSeconds: Int = 3600,
        gain: Double = 400.0,
        loss: Double = 300.0,
        maxElevationM: Double? = null,
        mountainId: String? = null,
        mountainName: String? = null,
        steps: Int? = null,
        offlineMapDownloaded: Boolean = false,
        offlineDurationSeconds: Int = 0,
        backtrackingSeconds: Int = 0,
        syncStatus: String = TrackingSession.SYNC_PENDING,
        points: List<TrackPoint> = emptyList(),
    ): HikeSample {
        val startUtc = utc(start)
        return HikeSample(
            TrackingSession(
                id = id,
                startedAtUtc = startUtc,
                endedAtUtc = startUtc.plus(wall ?: Duration.ofSeconds(movingSeconds.toLong())),
                distanceM = distanceM,
                movingSeconds = movingSeconds,
                elevationGainM = gain,
                elevationLossM = loss,
                maxElevationM = maxElevationM,
                mountainId = mountainId,
                mountainName = mountainName,
                steps = steps,
                status = TrackingSessionStatus.Completed,
                activityType = TrackingSession.ACTIVITY_HIKING,
                syncStatus = syncStatus,
                offlineMapDownloaded = offlineMapDownloaded,
                offlineDurationSeconds = offlineDurationSeconds,
                backtrackingSeconds = backtrackingSeconds,
            ),
            points,
        )
    }

    private fun jog(id: String, start: LocalDateTime, distanceM: Double = 4000.0, movingSeconds: Int = 1500, steps: Int? = null): HikeSample {
        val startUtc = utc(start)
        return HikeSample(
            TrackingSession(
                id = id,
                startedAtUtc = startUtc,
                endedAtUtc = startUtc.plusSeconds(movingSeconds.toLong()),
                distanceM = distanceM,
                movingSeconds = movingSeconds,
                steps = steps,
                status = TrackingSessionStatus.Completed,
                activityType = TrackingSession.ACTIVITY_JOGGING,
            ),
            emptyList(),
        )
    }

    private fun steadyTrack(
        startUtc: Instant,
        count: Int,
        step: Duration,
        metersPerStep: Double,
        altitudeM: Double = 1800.0,
        returnToStart: Boolean = false,
    ): List<TrackPoint> = (0 until count).map { i ->
        val factor = if (returnToStart && i == count - 1) 0.0 else i.toDouble()
        TrackPoint(
            lat = -7.45 + factor * metersPerStep / 111320.0,
            lon = 110.44,
            altitudeM = altitudeM,
            accuracyM = 5.0,
            timestampUtc = startUtc.plus(step.multipliedBy(i.toLong())),
        )
    }

    @Test
    fun `katalog berisi 25 lencana unik tanpa em dash dan tanpa label pop-culture`() {
        assertEquals(25, HIQEO_BADGE_CATALOG.size)
        assertEquals(25, HIQEO_BADGE_CATALOG.map { it.id }.toSet().size)
        val forbidden = listOf(
            "the hobbit", "elden ring", "star wars", "pokemon", "death stranding", "harry potter", "marvel", "dark souls",
            "call of duty", "spirited away", "interstellar", "forrest gump", "one punch man", "skyrim", "gta",
        )
        for (b in HIQEO_BADGE_CATALOG) {
            val combined = "${b.name} ${b.requirementText} ${b.storyCardCaption}"
            assertFalse("Em dash di ${b.id}", combined.contains('—'))
            forbidden.forEach { assertFalse("\"$it\" bocor di ${b.id}", combined.lowercase().contains(it)) }
        }
    }

    @Test
    fun `id katalog sama dengan VALID_BADGE_IDS backend`() {
        val backend = listOf(
            "hobbit_adventure", "high_ground", "limgrave_caelid", "no_waypoint", "climb_em_all", "lima_cm", "erdtree_height",
            "foolish_ambitions", "porter_bridges", "walk_mordor", "marauder_map", "spawn_point", "balanced_thanos",
            "vibranium_knees", "bonfire_lit", "bravo_six", "chihiro_lantern", "yuru_camp", "miller_planet", "carl_balloons",
            "run_forrest", "saitama_steps", "training_arc", "cj_stamina", "arrow_knee",
        )
        assertEquals(backend, HIQEO_BADGE_CATALOG.map { it.id })
    }

    @Test
    fun `shield dari pendakian berat menjaga streak satu minggu kosong lalu putus di minggu kosong kedua`() {
        val w0 = local(2026, 11, 2, 7)
        val w1 = local(2026, 11, 9, 7)
        val w3 = local(2026, 11, 23, 7)
        val snap = evaluate(
            listOf(
                hike("w0", w0, distanceM = 3000.0, movingSeconds = 3600, gain = 200.0),
                hike("w1", w1, distanceM = 13000.0, movingSeconds = 14400, gain = 900.0),
                hike("w3", w3, distanceM = 4000.0, movingSeconds = 4200, gain = 250.0),
            ),
            now = local(2026, 11, 24, 10),
        )
        assertEquals(3, snap.streak.weeklyCurrent)
        assertEquals(WeeklyStreakStatus.Active, snap.streak.weeklyStatus)
        assertFalse(snap.streak.hasRecoveryShield)
        assertTrue(snap.streak.recentWeeks.any { it.state == WeeklyHexState.Shielded })

        val broken = evaluate(
            listOf(
                hike("w0", w0, distanceM = 3000.0, movingSeconds = 3600, gain = 200.0),
                hike("w1", w1, distanceM = 13000.0, movingSeconds = 14400, gain = 900.0),
            ),
            now = local(2026, 12, 1, 10),
        )
        assertEquals(0, broken.streak.weeklyCurrent)
        assertEquals(WeeklyStreakStatus.Broken, broken.streak.weeklyStatus)
    }

    @Test
    fun `rawan putus mingguan mulai Sabtu 08_00 dan bulanan di 7 hari terakhir`() {
        val prevWeek = hike("prev", local(2026, 11, 10, 7), distanceM = 4000.0, gain = 200.0)
        assertEquals(WeeklyStreakStatus.Active, evaluate(listOf(prevWeek), local(2026, 11, 21, 7, 30)).streak.weeklyStatus)
        assertEquals(WeeklyStreakStatus.AtRisk, evaluate(listOf(prevWeek), local(2026, 11, 21, 8, 30)).streak.weeklyStatus)

        val octHike = hike("oct", local(2026, 10, 12, 7), distanceM = 3000.0, gain = 200.0)
        val monthly = evaluate(listOf(octHike), local(2026, 11, 25, 10))
        assertEquals(1, monthly.streak.monthlyCurrent)
        assertEquals(MonthlyStreakStatus.AtRisk, monthly.streak.monthlyStatus)
    }

    @Test
    fun `sesi berkecepatan kendaraan diabaikan dan sesi lama belum tersinkron tidak ikut streak`() {
        val start = local(2026, 12, 14, 7)
        val fastPts = steadyTrack(utc(start), count = 9, step = Duration.ofSeconds(10), metersPerStep = 56.0) // ±20 km/j
        val fast = evaluate(listOf(hike("veh", start, distanceM = 5000.0, gain = 500.0, points = fastPts)), local(2026, 12, 15, 10))
        assertEquals(1, fast.flaggedSpeedCount)
        assertEquals(0, fast.streak.weeklyCurrent)
        assertEquals(0, fast.unlockedCount)

        val backdated = hike("old_unsynced", local(2026, 11, 1, 7), distanceM = 5000.0, gain = 300.0)
        val snap = evaluate(listOf(backdated), local(2026, 11, 20, 10), lastSynced = Instant.parse("2026-11-18T00:00:00Z"))
        assertEquals(0, snap.streak.weeklyLongest)
        assertEquals(0, snap.streak.monthlyLongest)
    }

    @Test
    fun `lencana kunci di 5 pilar termasuk 15 dan 25 dengan jembatan shield`() {
        val byProvince = linkedMapOf<String, id.nama.hiqeo.feature.map.data.GpxCatalogEntry>()
        for (e in entries) {
            if (e.province.isNotEmpty() && e.province != "Indonesia") byProvince.putIfAbsent(e.province, e)
            if (byProvince.size >= 3) break
        }
        val catList = byProvince.values.toList()
        val high = entries.first { it.maxElevationM >= 3000 }
        val epicStart = local(2026, 11, 25, 2, 15)
        val samples = buildList {
            for (w in 0 until 12) {
                if (w == 6) continue
                add(
                    hike(
                        "week-$w",
                        local(2026, 9, 7, 6).plusDays(w * 7L),
                        distanceM = if (w == 5) 14000.0 else 4000.0,
                        movingSeconds = if (w == 5) 14400 else 3600,
                        gain = if (w == 5) 900.0 else 250.0,
                        mountainId = catList[w % catList.size].mountainId,
                        mountainName = catList[w % catList.size].mountainName,
                        steps = 10000,
                    ),
                )
            }
            add(
                hike(
                    "epic-hike",
                    epicStart,
                    wall = Duration.ofHours(9),
                    distanceM = 21000.0,
                    movingSeconds = 320 * 60,
                    gain = 1600.0,
                    loss = 1100.0,
                    maxElevationM = 3142.0,
                    mountainId = high.mountainId,
                    mountainName = high.mountainName,
                    offlineMapDownloaded = true,
                    offlineDurationSeconds = 6 * 3600,
                    backtrackingSeconds = 900,
                    points = steadyTrack(utc(epicStart), count = 6, step = Duration.ofMinutes(20), metersPerStep = 120.0, altitudeM = 3142.0, returnToStart = true),
                ),
            )
            for (j in 0 until 5) add(jog("jog-$j", local(2026, 11, 12 + j * 2, 6), distanceM = 9000.0, movingSeconds = 2700, steps = 9000))
        }
        val snap = evaluate(samples, local(2026, 11, 26, 10))
        fun unlocked(id: String) = snap.badges.first { it.definition.id == id }.isUnlocked
        listOf(
            "hobbit_adventure", "high_ground", "limgrave_caelid", "foolish_ambitions", "walk_mordor", "marauder_map",
            "spawn_point", "vibranium_knees", "bravo_six", "miller_planet", "carl_balloons", "run_forrest", "saitama_steps",
            "training_arc", "cj_stamina", "arrow_knee",
        ).forEach { assertTrue("$it harus terbuka", unlocked(it)) }
    }

    @Test
    fun `pin hanya lencana terbuka tanpa duplikat dan maksimal tiga`() {
        val snap = evaluate(
            listOf(hike("a", local(2026, 11, 2, 7), distanceM = 21000.0, movingSeconds = 21600, gain = 1600.0, loss = 100.0)),
            local(2026, 11, 3, 10),
        ).withPinnedIds(listOf("walk_mordor", "walk_mordor", "arrow_knee", "hobbit_adventure", "foolish_ambitions", "lima_cm"))
        assertEquals(listOf("walk_mordor", "hobbit_adventure", "foolish_ambitions"), snap.pinnedBadgeIds)
        assertEquals(3, snap.badges.count { it.isPinned })
    }
}
