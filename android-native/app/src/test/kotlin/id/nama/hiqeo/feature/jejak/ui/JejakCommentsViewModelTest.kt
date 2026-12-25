package id.nama.hiqeo.feature.jejak.ui

import androidx.lifecycle.SavedStateHandle
import java.util.concurrent.atomic.AtomicBoolean
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.SocketPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class JejakCommentsViewModelTest {
    @get:Rule
    val server = JejakServer()

    private val stored = mutableListOf(comment("k1", OTHER, "Mantap"))

    private fun comment(id: String, author: String, text: String) = """{"id":"$id","post_id":"p","author_id":"$author","content":"$text","username":"u","created_at":"2026-12-20T03:00:00Z"}"""

    private fun comments() = json("""{"comments":[${stored.joinToString()}]}""")

    private fun viewModel(owner: String = ME) = JejakCommentsViewModel(SavedStateHandle(mapOf("postId" to "p", "ownerId" to owner)), server.jejak, server.social, server.blocks, server.tokens)
        .also { vm -> settle({ vm.state.value }) { vm.state.value.comments != null } }

    private fun JejakCommentsViewModel.until(done: (JejakCommentsState) -> Boolean) = settle({ state.value }) { done(state.value) }

    @Test
    fun pemilikMenyembunyikanDanMenampilkanLagi() {
        val bodies = mutableListOf<String>()
        server.answer = { call, body ->
            if (call.startsWith("PUT")) bodies += body
            if (call.startsWith("GET")) comments() else json("""{"ok":true}""")
        }
        val vm = viewModel()
        assertTrue(vm.ownsPost)
        vm.setHidden(vm.state.value.comments!!.single(), true)
        vm.until { it.comments!!.single().isHidden }
        vm.setHidden(vm.state.value.comments!!.single(), false)
        vm.until { !it.comments!!.single().isHidden }
        assertEquals(listOf("""{"hidden":true}""", """{"hidden":false}"""), bodies)
        assertFalse(viewModel(owner = OTHER).ownsPost)
    }

    @Test
    fun penulisMenghapusKomentarnya() {
        stored += comment("k2", ME, "Punyaku")
        server.answer = { call, _ -> if (call.startsWith("GET")) comments() else json("""{"ok":true}""") }
        val vm = viewModel(owner = OTHER)
        vm.delete(vm.state.value.comments!!.last())
        vm.until { it.comments!!.size == 1 }
        assertTrue(server.calls.any { it == "DELETE /v1/jejak/posts/p/comments/k2" })
    }

    @Test
    fun jawabanHilangPadahalTersimpanTidakTerkirimDuaKali() {
        server.answer = { call, _ ->
            if (call.startsWith("POST")) {
                stored += comment("k2", ME, "Halo")
                MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST)
            } else {
                comments()
            }
        }
        val vm = viewModel()
        val sent = AtomicBoolean()
        vm.send("Halo") { sent.set(true) }
        vm.until { !it.sending }
        assertTrue(sent.get())
        assertNull(vm.state.value.message)
        assertEquals(listOf("k1", "k2"), vm.state.value.comments!!.map { it.id })
        assertEquals(1, server.calls.count { it.startsWith("POST") })
    }

    @Test
    fun gagalKirimMempertahankanTeks() {
        server.answer = { call, _ -> if (call.startsWith("POST")) MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST) else comments() }
        val vm = viewModel()
        val sent = AtomicBoolean()
        vm.send("Halo") { sent.set(true) }
        vm.until { it.message != null }
        assertFalse(sent.get())
        assertEquals(1, vm.state.value.comments!!.size)
    }

    @Test
    fun blokirMembuangKomentarnyaDanJejakHilangTidakDicobaLagi() {
        server.answer = { call, _ -> if (call.startsWith("GET")) comments() else json("""{"ok":true}""") }
        val vm = viewModel()
        vm.block(vm.state.value.comments!!.single())
        vm.until { it.comments!!.isEmpty() }

        server.answer = { _, _ -> MockResponse().setResponseCode(404).setBody("""{"code":"POST_NOT_FOUND"}""") }
        val gone = JejakCommentsViewModel(SavedStateHandle(mapOf("postId" to "p", "ownerId" to OTHER)), server.jejak, server.social, server.blocks, server.tokens)
        gone.until { it.gone }
        assertEquals("Jejak ini sudah tidak tersedia.", gone.state.value.error)
    }
}
