package id.nama.hiqeo.feature.profile.ui

import android.os.Looper
import androidx.lifecycle.SavedStateHandle
import id.nama.hiqeo.core.network.AchievementApi
import id.nama.hiqeo.core.network.ProfileApi
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.feature.jejak.ui.JejakServer
import id.nama.hiqeo.feature.jejak.ui.ME
import id.nama.hiqeo.feature.jejak.ui.OTHER
import id.nama.hiqeo.feature.jejak.ui.json
import id.nama.hiqeo.feature.jejak.ui.page
import id.nama.hiqeo.feature.jejak.ui.post
import id.nama.hiqeo.feature.profile.data.UserDirectory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

/** Akun yang tidak ada dibedakan dari sinyal buruk, dan muat ulang yang gagal tidak menghapus profil dari layar. */
@RunWith(RobolectricTestRunner::class)
class PublicProfileRefreshTest {
    @get:Rule
    val server = JejakServer()

    @Volatile
    private var profileStatus = 200

    @Volatile
    private var blockedByMe = false

    @Before
    fun setUp() {
        server.answer = { call, _ ->
            when {
                call == "GET /v1/profiles/$OTHER" ->
                    if (profileStatus == 200) json("""{"profile":{"id":"$OTHER","username":"rani","blocked_by_me":$blockedByMe}}""") else json("{}", profileStatus)
                call.startsWith("GET /v1/friends") -> json("""{"friendships":[{"id":"f","requester_id":"$OTHER","addressee_id":"$ME","status":"pending"}]}""")
                "/v1/blocks/" in call -> {
                    blockedByMe = call.startsWith("PUT")
                    json("""{"ok":true}""")
                }
                "/jejak" in call -> page(post("a"))
                else -> json("{}", 404)
            }
        }
    }

    private fun viewModel() = PublicProfileViewModel(
        SavedStateHandle(mapOf("userId" to OTHER)),
        UserDirectory(server.retrofit.create(ProfileApi::class.java), hiqeoJson),
        server.retrofit.create(AchievementApi::class.java),
        server.social,
        server.blocks,
        server.jejak,
        server.tokens,
        hiqeoJson,
    )

    private fun PublicProfileViewModel.settle(done: (PublicProfileState) -> Boolean): PublicProfileState {
        val deadline = System.nanoTime() + 10_000_000_000
        while (!done(state.value)) {
            assertTrue("Tidak selesai: ${state.value}", System.nanoTime() < deadline)
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
        return state.value
    }

    @Test
    fun akunHilangBukanMasalahSinyal() {
        profileStatus = 404
        assertEquals(PublicProfileError.NotFound, viewModel().settle { it.error != null }.error)
        profileStatus = 400
        assertEquals(PublicProfileError.Unreachable, viewModel().settle { it.error != null }.error)
    }

    @Test
    fun muatUlangGagalMempertahankanProfil() {
        val viewModel = viewModel()
        assertEquals(FRIEND_AWAITS_ME, viewModel.settle { it.profile != null }.friendStatus)
        profileStatus = 400
        viewModel.load()
        assertTrue(viewModel.state.value.refreshing)
        val state = viewModel.settle { !it.refreshing }
        assertEquals("rani", state.profile?.username)
        assertNull(state.error)
        assertNotNull(state.notice)
    }

    @Test
    fun blokirMenutupProfilDanMembukanyaMemuatUlang() {
        val viewModel = viewModel()
        viewModel.settle { it.profile != null }
        viewModel.jejak.open()
        viewModel.settle { viewModel.jejak.state.value.posts?.size == 1 }
        viewModel.block()
        assertEquals("@rani diblokir.", viewModel.settle { it.notice != null }.notice)
        assertTrue(viewModel.settle { it.profile!!.blockedByMe }.profile!!.blockedByMe)
        assertEquals(0, viewModel.jejak.state.value.posts!!.size)
        viewModel.unblock()
        viewModel.settle { !it.profile!!.blockedByMe && !it.refreshing }
        viewModel.settle { viewModel.jejak.state.value.posts?.size == 1 }
    }
}
