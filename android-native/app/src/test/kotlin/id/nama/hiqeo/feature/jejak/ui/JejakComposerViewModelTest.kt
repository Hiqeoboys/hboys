package id.nama.hiqeo.feature.jejak.ui

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import androidx.lifecycle.SavedStateHandle
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.roomRepo
import id.nama.hiqeo.feature.tracking.sync.HikeSyncer
import java.io.File
import java.time.Instant
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class JejakComposerViewModelTest {
    @get:Rule
    val server = JejakServer()

    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val db = inMemoryDb()
    private val tracking = roomRepo(db) { ME }
    private val posted = CopyOnWriteArrayList<String>()

    @After
    fun tearDown() = db.close()

    private val hike = TrackingSession(
        id = "s1", startedAtUtc = Instant.now().minusSeconds(7200), endedAtUtc = Instant.now(), distanceM = 8200.0, movingSeconds = 6000, elevationGainM = 700.0,
        status = TrackingSessionStatus.Completed, mountainName = "Gunung Prau", mountainId = "prau", ownerUserId = ME,
    )

    private fun viewModel(sessionId: String? = null, vararg sessions: TrackingSession): JejakComposerViewModel {
        runBlocking { sessions.forEach { tracking.saveSession(it) } }
        val syncer = HikeSyncer(tracking, server.retrofit.create(HikeApi::class.java), hiqeoJson, { true }, { _, _ -> "Gunung Prau" })
        return JejakComposerViewModel(SavedStateHandle(mapOf("sessionId" to sessionId)), context, server.jejak, tracking, syncer, server.tokens)
    }

    private fun JejakComposerViewModel.until(done: (JejakComposerState) -> Boolean) = settle({ state.value }) { done(state.value) }

    @Test
    fun sesiTerakhirTerpilihDanJudulnyaMengikutiSampaiDitulisUlang() {
        val run = hike.copy(id = "s2", activityType = TrackingSession.ACTIVITY_JOGGING, startedAtUtc = Instant.now().minusSeconds(90_000), distanceM = 5000.0)
        val vm = viewModel(null, hike, run, hike.copy(id = "s3", source = TrackingSession.SOURCE_STRAVA, startedAtUtc = Instant.now()))
        vm.until { it.session != null }
        assertEquals("s1", vm.state.value.session!!.id)
        assertEquals("Sesi Strava tidak ditawarkan", listOf("s1", "s2"), vm.state.value.sessions.map { it.id })
        assertEquals("Pendakian Gunung Prau", vm.caption)
        assertFalse(vm.hasDraft)
        vm.select(vm.state.value.sessions[1])
        assertEquals("Jogging 5,0 km", vm.caption)
        vm.write("Lari pagi")
        vm.select(null)
        assertEquals("Lari pagi", vm.caption)
        assertTrue(vm.hasDraft)
    }

    @Test
    fun sesiYangBelumTersimpanDikirimDuluLaluJejaknya() {
        server.answer = { call, body ->
            if (call == "POST /v1/jejak/posts") posted += body
            if ("/jejak/posts" in call) json("""{"post":{"id":"p"}}""", 201) else json("""{"ok":true}""")
        }
        val vm = viewModel("s1", hike)
        vm.until { it.session != null }
        vm.setFriendsOnly(true)
        vm.submit()
        vm.until { it.posted }
        assertEquals(listOf("POST /v1/hikes/sync", "POST /v1/jejak/posts"), server.calls.filter { it.startsWith("POST") })
        assertEquals("""{"caption":"Pendakian Gunung Prau","visibility":"friends","media":[],"hikeSessionId":"s1","mountainId":"prau","mountainName":"Gunung Prau"}""", posted.single())
    }

    @Test
    fun sesiYangGagalTersimpanTidakDibagikanDiamDiam() {
        server.answer = { _, _ -> MockResponse().setResponseCode(503) }
        val vm = viewModel("s1", hike)
        vm.until { it.session != null }
        vm.submit()
        vm.until { it.error != null }
        assertTrue(vm.state.value.error!!.startsWith("Sesi ini belum tersimpan"))
        assertFalse(server.calls.any { "/jejak/posts" in it })
        assertNull(vm.state.value.progress)
    }

    @Test
    fun jawabanHilangDiperiksaDuluSebelumMengirimUlang() {
        var lose = true
        server.answer = { call, body ->
            when {
                call.startsWith("POST /v1/jejak/posts") -> {
                    posted += body
                    if (lose) MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST) else json("""{"post":{"id":"p"}}""", 201)
                }
                else -> page("""{"id":"p","author_id":"$ME","caption":"Cerita","created_at":"${Instant.now()}"}""")
            }
        }
        val vm = viewModel()
        vm.write("Cerita")
        vm.submit()
        vm.until { it.error != null }
        lose = false
        vm.submit()
        vm.until { it.posted }
        assertEquals("Jejaknya sudah tersimpan, jadi tidak dikirim dua kali", 1, posted.size)
    }

    @Test
    fun fotoYangSudahTerunggahTidakDiulang() {
        val file = File(context.cacheDir, "f.png").apply { outputStream().use { Bitmap.createBitmap(40, 30, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, it) } }
        var fail = true
        server.answer = { call, body ->
            when {
                call == "PUT /r2" -> json("")
                "presign" in call -> json("""{"uploadUrl":"https://r2.test/x","publicUrl":"https://cdn.test/jejak-media/x.webp","objectKey":"jejak-media/x.webp","headers":{}}""")
                call == "POST /v1/jejak/posts" -> {
                    posted += body
                    if (fail) MockResponse().setResponseCode(400).setBody("""{"code":"X","message":"Ditolak."}""") else json("""{"post":{"id":"p"}}""", 201)
                }
                else -> page()
            }
        }
        val vm = viewModel()
        vm.write("Cerita")
        vm.addPhotos(List(7) { Uri.fromFile(file).toString() + "?$it" })
        assertEquals(MAX_JEJAK_PHOTOS, vm.state.value.photos.size)
        assertTrue(vm.state.value.error!!.startsWith("Maksimal 5 foto. 2 foto"))
        vm.state.value.photos.drop(1).forEach(vm::removePhoto)
        vm.submit()
        vm.until { it.error != null && it.progress == null }
        assertEquals("Ditolak.", vm.state.value.error)
        fail = false
        vm.submit()
        vm.until { it.posted }
        assertEquals("Foto tidak diunggah dua kali", 1, server.calls.count { it == "PUT /r2" })
        assertTrue(posted.last().contains(""""contentType":"image/webp","byteSize":"""))
        assertTrue(posted.last().contains(""""width":40,"height":30"""))
    }

    @Test
    fun kataDihitungSepertiServer() {
        assertEquals(0, wordCount("  \n "))
        assertEquals(3, wordCount(" Naik\nke   Prau "))
    }
}
