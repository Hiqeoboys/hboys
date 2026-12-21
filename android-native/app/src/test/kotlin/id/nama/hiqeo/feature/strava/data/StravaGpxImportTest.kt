package id.nama.hiqeo.feature.strava.data

import java.io.InputStream
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

// Port kasus keamanan GPX dari app/test/unit/strava_parser_security_test.dart.
class StravaGpxImportTest {
    private val fixedNow = Instant.parse("2026-12-01T00:00:00Z")

    @Test
    fun menolakStreamMelebihi20MbSambilMembacaTanpaMemuatPenuh() {
        var bytesRead = 0L
        val endlessStream = object : InputStream() {
            override fun read(): Int {
                bytesRead++
                return 'a'.code
            }

            override fun read(b: ByteArray, off: Int, len: Int): Int {
                b.fill('a'.code.toByte(), off, off + len)
                bytesRead += len
                return len
            }
        }
        assertThrows(StravaGpxException::class.java) {
            parseStravaGpxStream("giant.gpx", endlessStream, fixedNow)
        }
        // Harus berhenti segera setelah melewati batas 20 MB (+1 chunk 16 KB), tidak membaca tak terbatas.
        assertTrue(bytesRead <= MAX_STRAVA_GPX_BYTES + 32 * 1024L)
    }

    @Test
    fun menolakXmlDenganDoctypeAtauEntity() {
        val xxeGpx = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE gpx [
              <!ENTITY xxe SYSTEM "file:///etc/passwd">
            ]>
            <gpx><trk><trkseg>
              <trkpt lat="-7.460" lon="110.438"><ele>2200</ele></trkpt>
              <trkpt lat="-7.454" lon="110.440"><ele>3142</ele></trkpt>
            </trkseg></trk></gpx>
        """.trimIndent()
        assertThrows(StravaGpxException::class.java) {
            parseStravaGpxBytes("xxe.gpx", xxeGpx.toByteArray(Charsets.UTF_8), fixedNow)
        }
    }

    @Test
    fun menolakGpxMelebihiSepuluhRibuTitik() {
        val sb = StringBuilder("<gpx><trk><trkseg>")
        for (i in 0..MAX_STRAVA_POINTS) {
            val lat = -7.46 + i * 0.00001
            sb.append("""<trkpt lat="$lat" lon="110.44"><ele>1000</ele></trkpt>""")
        }
        sb.append("</trkseg></trk></gpx>")
        assertThrows(StravaGpxException::class.java) {
            parseStravaGpxBytes("too_many.gpx", sb.toString().toByteArray(Charsets.UTF_8), fixedNow)
        }
    }

    @Test
    fun menolakFormatTcxDanFitKarenaDitunda() {
        assertThrows(StravaGpxException::class.java) {
            parseStravaGpxBytes("run.tcx", "<TrainingCenterDatabase/>".toByteArray(), fixedNow)
        }
        assertThrows(StravaGpxException::class.java) {
            parseStravaGpxBytes("hike.fit", ByteArray(32) { 1 }, fixedNow)
        }
    }

    @Test
    fun parsingGpxValidMenghasilkanSourceFormatGpxDanExternalKeyDariHashIsi() {
        val gpx = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1">
              <trk>
                <name>Pendakian Gunung Prau</name>
                <trkseg>
                  <trkpt lat="-7.1900" lon="109.9200"><ele>2000</ele><time>2026-12-02T00:00:00Z</time></trkpt>
                  <trkpt lat="-7.1840" lon="109.9230"><ele>2300</ele><time>2026-12-02T00:30:00Z</time></trkpt>
                  <trkpt lat="-7.1780" lon="109.9260"><ele>2565</ele><time>2026-12-02T01:00:00Z</time></trkpt>
                </trkseg>
              </trk>
            </gpx>
        """.trimIndent().toByteArray(Charsets.UTF_8)

        val req1 = parseStravaGpxBytes("prau.gpx", gpx, fixedNow)
        val req2 = parseStravaGpxBytes("nama_berbeda.gpx", gpx, fixedNow)

        assertEquals("gpx", req1.sourceFormat)
        assertEquals("hiking", req1.activityType)
        assertEquals("Pendakian Gunung Prau", req1.trailName)
        assertEquals(req1.externalKey, req2.externalKey) // Hash isi berkas sama -> external_key identik.
        assertTrue(req1.externalKey.startsWith("strava_gpx_"))
        assertTrue(req1.distanceM > 1000.0)
        assertTrue(req1.elevationGainM > 500.0)
        assertEquals(3, req1.routePoints!!.size)
        assertNotNull(req1.routePolylineB64)
    }
}
