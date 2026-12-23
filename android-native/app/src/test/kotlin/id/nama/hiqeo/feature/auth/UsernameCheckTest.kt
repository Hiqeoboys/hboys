package id.nama.hiqeo.feature.auth

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.UsernameAvailabilityDto
import id.nama.hiqeo.ui.components.PikoExpression
import java.time.LocalDate
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class UsernameCheckTest {
    private val queries = MutableStateFlow(UsernameQuery())
    private val asked = mutableListOf<String>()
    private var user = ProfileDto(id = "u1")
    private var answer: suspend (String) -> UsernameAvailabilityDto = { UsernameAvailabilityDto(available = true) }
    private var last: UsernameCheck = UsernameCheck.Empty

    private fun TestScope.collectChecks() {
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            usernameChecks(queries, { user }) {
                asked += it
                answer(it)
            }.collect { last = it }
        }
    }

    private fun TestScope.type(text: String, thenWaitMs: Long) {
        queries.value = queries.value.copy(text = text)
        advanceTimeBy(thenWaitMs)
        runCurrent()
    }

    @Test
    fun serverBaruDitanyaSetelahKetikanBerhenti() = runTest {
        collectChecks()
        type("rak", 300)
        type("raka", 300)
        assertEquals(UsernameCheck.Checking, last)
        assertEquals(emptyList<String>(), asked)
        type("raka", USERNAME_DEBOUNCE_MS - 300)
        assertEquals(listOf("raka"), asked)
        assertEquals(UsernameCheck.Available("raka"), last)
    }

    @Test
    fun jawabanLamaTidakMenimpaKetikanBaru() = runTest {
        answer = {
            if (it == "raka") delay(2_000)
            UsernameAvailabilityDto(available = it != "raka", reason = "Username sudah dipakai.")
        }
        collectChecks()
        type("raka", 500)
        type("raka_99", 5_000)
        assertEquals(listOf("raka", "raka_99"), asked)
        assertEquals(UsernameCheck.Available("raka_99"), last)
    }

    @Test
    fun aturanLokalTidakMembebaniServer() = runTest {
        collectChecks()
        for ((text, unfinished) in listOf("ra" to true, "raka_" to true, "raka." to true, "Raka" to false, "ra ka" to false, "_raka" to false, "ra..ka" to false, "admin" to false, "@" to false)) {
            type(text, 1_000)
            assertEquals(text, unfinished, (last as UsernameCheck.Invalid).unfinished)
        }
        type("  ", 1_000)
        assertEquals(UsernameCheck.Empty, last)
        assertEquals(emptyList<String>(), asked)
    }

    @Test
    fun usernameSendiriTersediaTanpaBertanya() = runTest {
        user = ProfileDto(id = "u1", username = "raka")
        collectChecks()
        type("@raka", 1_000)
        assertEquals(UsernameCheck.Available("raka"), last)
        assertEquals(emptyList<String>(), asked)
    }

    @Test
    fun alasanServerDitampilkanApaAdanya() = runTest {
        answer = { UsernameAvailabilityDto(available = false, reason = "Username ini tidak diperbolehkan.") }
        collectChecks()
        type("raka", 1_000)
        assertEquals(UsernameCheck.Taken("raka", "Username ini tidak diperbolehkan."), last)
    }

    @Test
    fun offlineBisaDicobaLagiUntukTeksYangSama() = runTest {
        answer = { throw ApiException(0, "NETWORK_UNREACHABLE", "offline") }
        collectChecks()
        type("raka", 1_000)
        assertEquals(UsernameCheck.Failed("Belum bisa memeriksa username tanpa internet."), last)

        answer = { throw ApiException(500, "INTERNAL", "boom") }
        queries.value = queries.value.copy(attempt = 1)
        advanceTimeBy(1_000)
        assertEquals(UsernameCheck.Failed("Username belum bisa diperiksa. Coba lagi."), last)

        answer = { UsernameAvailabilityDto(available = true) }
        queries.value = queries.value.copy(attempt = 2)
        advanceTimeBy(1_000)
        assertEquals(UsernameCheck.Available("raka"), last)
    }

    @Test
    fun isianSetengahJadiBaruDitandaiSetelahDisimpan() {
        val short = UsernameCheck.Invalid("Username minimal 3 karakter.", unfinished = true)
        assertNull(usernameFeedback(short, submitted = false).error)
        assertEquals("Username minimal 3 karakter.", usernameFeedback(short, submitted = true).error)
        assertNull(usernameFeedback(UsernameCheck.Empty, submitted = false).error)
        assertEquals("Username wajib diisi.", usernameFeedback(UsernameCheck.Empty, submitted = true).error)
        assertEquals("dipakai", usernameFeedback(UsernameCheck.Taken("raka", "dipakai"), submitted = false).error)
        // Gagal memeriksa bukan kesalahan isian.
        assertNull(usernameFeedback(UsernameCheck.Failed("offline"), submitted = true).error)
    }

    @Test
    fun hanyaIsianSalahYangMenghalangiSimpan() {
        val birth = LocalDate.of(1998, 5, 1)
        fun errors(check: UsernameCheck, username: String = "raka", name: String = "Raka", date: LocalDate? = birth) = onboardingErrors(username, name, date, null, check)
        // Server memeriksa ulang saat mendaftar, jadi pemeriksaan yang belum selesai atau gagal tidak menahan pengguna.
        for (check in listOf(UsernameCheck.Available("raka"), UsernameCheck.Checking, UsernameCheck.Failed("offline"))) assertFalse(errors(check).any)
        assertEquals("dipakai", errors(UsernameCheck.Taken("raka", "dipakai")).username)
        // Jawaban untuk ketikan sebelumnya tidak berlaku lagi.
        assertFalse(errors(UsernameCheck.Taken("raka", "dipakai"), username = "raka_99").any)
        assertTrue(errors(UsernameCheck.Empty, username = "").username != null)
        assertTrue(errors(UsernameCheck.Available("raka"), name = " ").name != null)
        assertTrue(errors(UsernameCheck.Available("raka"), date = null).birthDate != null)
    }

    @Test
    fun pikoMendahulukanKeadaanYangPalingPenting() {
        fun piko(done: Boolean = false, saving: Boolean = false, pickingDate: Boolean = false, rejected: Boolean = false, typing: Boolean = false) = onboardingPiko(done, saving, pickingDate, rejected, typing)
        assertEquals(PikoExpression.Heart, piko(done = true, saving = true, rejected = true))
        assertEquals(PikoExpression.Load, piko(saving = true, rejected = true))
        assertEquals(PikoExpression.Shy, piko(pickingDate = true, rejected = true))
        assertEquals(PikoExpression.Cross, piko(rejected = true, typing = true))
        assertEquals(PikoExpression.Read, piko(typing = true))
        assertEquals(PikoExpression.Idle, piko())
    }
}
