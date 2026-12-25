package id.nama.hiqeo.feature.jejak.ui

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class JejakListTest {
    @get:Rule
    val server = JejakServer()

    private val scope = CoroutineScope(Dispatchers.Main)
    private var now = 0L
    private val list by lazy { JejakList(scope, server.jejak, server.blocks, { now }) { server.jejak.feed(it) } }
    private val ids get() = list.state.value.posts?.map { it.id }

    @After
    fun tearDown() = scope.cancel()

    private fun until(done: (JejakListState) -> Boolean) = settle({ list.state.value }) { done(list.state.value) }

    private fun feedCalls() = server.calls.count { "/feed" in it }

    @Test
    fun halamanBerikutnyaTanpaKembaranDanTidakDimuatUlangSelamaMasihBaru() {
        server.answer = { call, _ -> if ("cursor=k2" in call) page(post("b"), post("c")) else page(post("a"), post("b"), next = "k2") }
        list.open()
        until { it.posts != null }
        list.loadMore()
        until { !it.loadingMore }
        assertEquals(listOf("a", "b", "c"), ids)
        assertNull(list.state.value.nextCursor)
        list.open()
        assertEquals(2, feedCalls())
        now = 6 * 60_000
        list.open()
        until { it.nextCursor == "k2" }
        assertEquals(3, feedCalls())
    }

    @Test
    fun galatPertamaTampilDiTempatDanGalatBerikutnyaMempertahankanIsi() {
        server.answer = { _, _ -> MockResponse().setResponseCode(400).setBody("""{"code":"X","message":"Tidak bisa."}""") }
        list.open()
        until { it.error != null }
        assertNull(list.state.value.posts)
        server.answer = { _, _ -> page(post("a")) }
        list.refresh()
        until { it.posts != null }
        assertNull(list.state.value.error)
        server.answer = { _, _ -> MockResponse().setResponseCode(400).setBody("""{"code":"X","message":"Tidak bisa."}""") }
        list.refresh()
        until { it.message != null }
        assertEquals(listOf("a"), ids)
        assertFalse(list.state.value.refreshing)
    }

    /** Tanpa Jejak, layar menampilkan "Belum ada Jejak". Server yang belum punya endpointnya (404 tanpa kode) tetap galat. */
    @Test
    fun akunTanpaJejakBukanGalat() {
        server.answer = { _, _ -> page() }
        list.open()
        until { it.posts != null }
        assertEquals(emptyList<String>(), ids)
        assertNull(list.state.value.error)
        list.reset(signedIn = false)
        server.answer = { _, _ -> MockResponse().setResponseCode(404).setBody("""{"message":"Route GET:/x not found"}""") }
        list.open()
        until { it.error != null }
        assertNull(list.state.value.posts)
    }

    @Test
    fun ketukGandaPadaSukaHanyaSatuPermintaan() {
        server.answer = { call, _ -> if ("/feed" in call) page(post("a", more = ""","likes_count":4""")) else json("""{"ok":true}""") }
        list.open()
        until { it.posts != null }
        val shown = list.state.value.posts!!.single()
        list.toggleLike(shown)
        list.toggleLike(shown)
        until { it.posts!!.single().viewerLiked }
        settle({ server.calls }) { server.calls.any { "/like" in it } }
        assertEquals(5, list.state.value.posts!!.single().likesCount)
        assertEquals(1, server.calls.count { "/like" in it })
    }

    @Test
    fun laporSekaligusBlokirMembuangSemuaJejaknya() {
        server.answer = { call, _ -> if ("/feed" in call) page(post("a"), post("b"), post("c", author = ME)) else json("""{"ok":true}""") }
        list.open()
        until { it.posts != null }
        var sent: Boolean? = null
        val shown = list.state.value.posts!!.first()
        Thread { sent = runBlocking { list.report(shown, "Spam", null, alsoBlock = true) } }.start()
        settle({ server.calls }) { sent != null }
        assertTrue(sent!!)
        until { it.posts?.size == 1 }
        assertEquals(listOf("c"), ids)
        assertTrue(server.calls.any { it == "PUT /v1/blocks/$OTHER" })
        assertEquals("Laporan terkirim, dan @rani diblokir.", list.state.value.message)
    }

    @Test
    fun laporanTerkirimTidakDiulangHanyaKarenaBlokirGagal() {
        server.answer = { call, _ ->
            when {
                "/feed" in call -> page(post("a"))
                "/blocks" in call -> MockResponse().setResponseCode(400).setBody("""{"code":"X"}""")
                else -> json("""{"ok":true}""")
            }
        }
        list.open()
        until { it.posts != null }
        var sent: Boolean? = null
        val shown = list.state.value.posts!!.first()
        Thread { sent = runBlocking { list.report(shown, "Spam", null, alsoBlock = true) } }.start()
        settle({ server.calls }) { sent != null }
        assertTrue("Dialog tertutup karena laporannya sudah diterima", sent!!)
        assertTrue(list.state.value.message!!.contains("belum terblokir"))
    }

    @Test
    fun gantiAkunMembuangIsiAkunLama() {
        server.answer = { _, _ -> page(post("a")) }
        list.open()
        until { it.posts != null }
        list.reset(signedIn = false)
        assertNull(list.state.value.posts)
        assertEquals(1, feedCalls())
        list.reset(signedIn = true)
        until { it.posts != null }
        assertNotNull(ids)
    }
}
