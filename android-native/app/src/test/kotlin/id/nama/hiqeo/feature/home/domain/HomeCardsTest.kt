package id.nama.hiqeo.feature.home.domain

import id.nama.hiqeo.feature.kartu.domain.KartuProfilePoint
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HomeCardsTest {
    @Test
    fun namesDropCommonPrefixes() {
        assertEquals("Agung", shortMountainName("Gunung Agung"))
        assertEquals("Sumbing", shortMountainName(" Gn. Sumbing"))
        assertEquals("Gunung", shortMountainName("Gunung"))
        assertEquals("Besakih", shortTrailName("Via Besakih"))
    }

    @Test
    fun distanceDigits() {
        assertEquals("-", homeDistanceDigits(null))
        assertEquals("-", homeDistanceDigits(0.0))
        assertEquals("4.1", homeDistanceDigits(4_120.0))
        assertEquals("123", homeDistanceDigits(123_400.0))
        assertEquals("-", homeMaxElevationDigits(emptyList(), null))
        assertEquals("690", homeMaxElevationDigits(emptyList(), 689.6))
    }

    @Test
    fun barsFollowProfileAndStayInRange() {
        val profile = List(40) { KartuProfilePoint(it / 39.0, if (it < 20) 100.0 + it * 10 else 300.0 - (it - 20) * 5) }
        val bars = kartuBarHeights(profile)
        assertEquals(KARTU_BAR_COUNT, bars.size)
        assertTrue(bars.all { it in 0.18..1.0 })
        assertEquals(0.18, bars.first(), 1e-9)
        val zones = slopeZones(bars)
        assertEquals(SlopeZone.Climb, zones[3])
        assertEquals(SlopeZone.Descent, zones.last())
        assertEquals(KARTU_BAR_COUNT, kartuBarHeights(null).size)
        assertEquals(0.30, kartuBarHeights(listOf(KartuProfilePoint(0.0, 50.0), KartuProfilePoint(1.0, 50.4))).first(), 1e-9)
    }

    @Test
    fun deckVisitsEveryMountainWithoutImmediateRepeat() {
        repeat(200) { seed ->
            val deck = shuffledDeck(5, Random(seed), avoidFirst = 3)
            assertEquals(setOf(0, 1, 2, 3, 4), deck.toSet())
            assertNotEquals(3, deck.first())
        }
        assertEquals(listOf(0), shuffledDeck(1, Random(1), avoidFirst = 0))
        assertTrue(shuffledDeck(0, Random(1)).isEmpty())
    }
}
