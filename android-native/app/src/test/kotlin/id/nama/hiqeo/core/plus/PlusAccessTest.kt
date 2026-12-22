package id.nama.hiqeo.core.plus

import com.google.crypto.tink.subtle.Ed25519Sign
import java.time.Duration
import java.time.Instant
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kunci dev Flutter (`DevelopmentPlusKeys`): seed 0x00..0x1f. Ditulis ulang di sini supaya tes tidak bergantung src/debug. */
internal const val DEV_PUBLIC_KEY = "A6EHv_POEL4dcN0Y50vAmWfk1jCbpQ1fHdyGZBJVMbg="
internal val DEV_SEED = ByteArray(32) { it.toByte() }

internal fun signDevToken(payload: String): String {
    val segment = EntitlementVerifier.encodeBase64Url(payload.encodeToByteArray())
    val signature = Ed25519Sign(DEV_SEED).sign(segment.toByteArray(Charsets.US_ASCII))
    return "$segment.${EntitlementVerifier.encodeBase64Url(signature)}"
}

internal fun devToken(subject: String, plan: String, iat: Instant, duration: Duration?): String =
    signDevToken(
        buildString {
            append("""{"v":1,"sub":"$subject","plan":"$plan","iat":"$iat"""")
            append(if (duration == null) ""","exp":null}""" else ""","exp":"${iat.plus(duration)}"}""")
        },
    )

/** Port `plus_entitlement_test.dart`. */
class PlusAccessTest {
    private val verifier = EntitlementVerifier(DEV_PUBLIC_KEY)
    private val issued = Instant.parse("2026-10-31T09:00:00Z")

    @Test
    fun tokenBertandaTanganDiverifikasiTanpaJaringan() {
        val payload = verifier.verify(devToken("local-device", "annual", issued, Duration.ofDays(365)))
        assertNotNull(payload)
        assertEquals("annual", payload!!.planId)
        assertEquals("local-device", payload.subject)
        assertEquals(issued, payload.issuedAt)
        assertEquals(Instant.parse("2027-10-31T09:00:00Z"), payload.expiresAt)
    }

    @Test
    fun tokenSeumurHidupTidakPunyaKedaluwarsa() {
        val payload = verifier.verify(devToken("local-device", "founding", issued, null))
        assertNotNull(payload)
        assertNull(payload!!.expiresAt)
        assertTrue(evaluatePlusAccess(payload, Instant.parse("2040-01-01T00:00:00Z")).lifetime)
    }

    @Test
    fun payloadYangDiubahDitolak() {
        val parts = devToken("local-device", "trip7d", issued, Duration.ofDays(7)).split('.')
        val original = Json.parseToJsonElement(EntitlementVerifier.decodeBase64Url(parts[0]).decodeToString()).jsonObject
        val tampered = JsonObject(original + ("plan" to JsonPrimitive("founding")))
        val segment = EntitlementVerifier.encodeBase64Url(tampered.toString().encodeToByteArray())
        assertNull(verifier.verify("$segment.${parts[1]}"))
    }

    @Test
    fun tandaTanganYangDiubahDitolak() {
        val parts = devToken("local-device", "annual", issued, Duration.ofDays(365)).split('.')
        val signature = EntitlementVerifier.decodeBase64Url(parts[1])
        signature[0] = (signature[0].toInt() xor 0xFF).toByte()
        assertNull(verifier.verify("${parts[0]}.${EntitlementVerifier.encodeBase64Url(signature)}"))
    }

    @Test
    fun tokenRusakDitolakTanpaMelempar() {
        for (token in listOf("", "a", "a.b", "a.b.c", ".", "YQ.Yg", "%%.%%", "e30.${"A".repeat(86)}")) {
            assertNull(token, verifier.verify(token))
        }
    }

    @Test
    fun verifierTanpaKunciMenolakSemuaToken() {
        val token = devToken("local-device", "annual", issued, Duration.ofDays(365))
        assertFalse(EntitlementVerifier("").isConfigured)
        assertNull(EntitlementVerifier("").verify(token))
        assertNull(EntitlementVerifier("  ").verify(token))
        assertNull(EntitlementVerifier("bukan-kunci").verify(token))
    }

    @Test
    fun kunciLainMenolakTokenDev() {
        val otherKey = EntitlementVerifier.encodeBase64Url(ByteArray(32) { 7 })
        assertNull(EntitlementVerifier(otherKey).verify(devToken("local-device", "annual", issued, Duration.ofDays(1))))
    }

    @Test
    fun kunciPublikDariSeedSamaDenganKonstantaFlutter() {
        val token = devToken("u", "annual", issued, Duration.ofDays(1))
        // Kunci dengan dan tanpa padding sama-sama diterima (base64Url.normalize Dart).
        assertNotNull(EntitlementVerifier(DEV_PUBLIC_KEY.trimEnd('=')).verify(token))
        assertNotNull(EntitlementVerifier(DEV_PUBLIC_KEY).verify(token))
    }

    // Grup "evaluasi akses": grace 10 hari seperti tes Dart.
    private val iat = Instant.parse("2026-01-01T00:00:00Z")
    private val exp = Instant.parse("2026-02-01T00:00:00Z")

    private fun evaluate(now: Instant, lifetime: Boolean = false) =
        evaluatePlusAccess(EntitlementPayload("local-device", "annual", iat, if (lifetime) null else exp), now, graceDays = 10)

    @Test
    fun tanpaTokenBerartiGratis() {
        val access = evaluatePlusAccess(null, iat)
        assertEquals(PlusAccessState.Free, access.state)
        assertFalse(access.hasPlus)
    }

    @Test
    fun sebelumKedaluwarsaAktif() {
        val access = evaluate(Instant.parse("2026-01-15T00:00:00Z"))
        assertEquals(PlusAccessState.Active, access.state)
        assertTrue(access.hasPlus)
        assertEquals("annual", access.planId)
        assertEquals(Instant.parse("2026-02-11T00:00:00Z"), access.graceEndsAt)
    }

    @Test
    fun tepatSaatKedaluwarsaMasukTenggang() {
        val access = evaluate(exp)
        assertEquals(PlusAccessState.Grace, access.state)
        assertTrue(access.hasPlus)
        assertTrue(access.isGrace)
        assertFalse(access.hasFullSocialAccess) // sosial terkunci begitu masa aktif habis, sama seperti server
    }

    @Test
    fun tenggangBerakhirTepatSetelahJumlahHari() {
        val end = exp.plus(Duration.ofDays(10))
        assertEquals(PlusAccessState.Grace, evaluate(end.minusSeconds(1)).state)
        val ended = evaluate(end)
        assertEquals(PlusAccessState.Expired, ended.state)
        assertFalse(ended.hasPlus)
    }

    @Test
    fun tokenSeumurHidupSelaluAktif() {
        val access = evaluate(Instant.parse("2040-01-01T00:00:00Z"), lifetime = true)
        assertEquals(PlusAccessState.Active, access.state)
        assertTrue(access.lifetime)
        assertNull(access.expiresAt)
        assertTrue(access.hasPlus)
    }

    private fun parse(raw: String) = EntitlementPayload.parse(Json.parseToJsonElement(raw))

    @Test
    fun versiTidakDikenalDitolak() {
        assertNull(parse("""{"v":2,"sub":"a","plan":"annual","iat":"2026-01-01T00:00:00Z"}"""))
        assertNull(parse("""{"v":"1","sub":"a","plan":"annual","iat":"2026-01-01T00:00:00Z"}"""))
    }

    @Test
    fun kedaluwarsaSebelumTerbitDitolak() {
        assertNull(parse("""{"v":1,"sub":"a","plan":"annual","iat":"2026-02-01T00:00:00Z","exp":"2026-01-01T00:00:00Z"}"""))
        assertNull(parse("""{"v":1,"sub":"a","plan":"annual","iat":"2026-02-01T00:00:00Z","exp":"besok"}"""))
    }

    @Test
    fun isiWajibKosongDitolak() {
        assertNull(parse("""{"v":1,"sub":"","plan":"annual","iat":"2026-01-01T00:00:00Z"}"""))
        assertNull(parse("""{"v":1,"sub":"a","plan":" ","iat":"2026-01-01T00:00:00Z"}"""))
        assertNull(parse("""{"v":1,"sub":"a","plan":"annual"}"""))
        assertNull(parse("""[1]"""))
    }

    @Test
    fun grantAkunMengikutiDaftarPaketServer() {
        val now = Instant.parse("2026-06-01T00:00:00Z")
        assertEquals(PlusAccessState.Free, evaluateAccountPlus(true, "free", null, now).state)
        assertEquals(PlusAccessState.Free, evaluateAccountPlus(true, "paket_ngawur", null, now).state)
        assertEquals(PlusAccessState.Expired, evaluateAccountPlus(false, "annual", "2026-01-01T00:00:00Z", now).state)
        val lifetime = evaluateAccountPlus(true, "lifetime", "2026-01-01T00:00:00Z", now)
        assertTrue(lifetime.lifetime && lifetime.state == PlusAccessState.Active)
        assertEquals(PlusAccessState.Active, evaluateAccountPlus(true, "annual", "2026-12-01T00:00:00.000Z", now).state)
        assertEquals(PlusAccessState.Grace, evaluateAccountPlus(true, "alam_monthly", "2026-05-30T00:00:00+00:00", now).state)
        assertEquals(PlusAccessState.Expired, evaluateAccountPlus(true, "alam_monthly", "2026-05-01T00:00:00Z", now).state)
    }

    @Test
    fun gabunganStatusTertinggiMenang() {
        val active = PlusAccess(PlusAccessState.Active, "alam_monthly")
        val grace = PlusAccess(PlusAccessState.Grace, "annual")
        val expired = PlusAccess(PlusAccessState.Expired, "annual")
        assertEquals(active, mergePlusAccess(account = grace, token = active))
        assertEquals(active, mergePlusAccess(account = active, token = expired))
        assertEquals(grace, mergePlusAccess(account = PlusAccess.FREE, token = grace))
    }

    @Test
    fun seriDimenangkanAkunBilaLifetimeAtauSosialPenuh() {
        val accountSocial = PlusAccess(PlusAccessState.Active, "annual")
        val tokenStarter = PlusAccess(PlusAccessState.Active, "starter")
        assertEquals(accountSocial, mergePlusAccess(accountSocial, tokenStarter))
        val accountStarter = PlusAccess(PlusAccessState.Active, "starter")
        val tokenWithIat = tokenStarter.copy(issuedAt = iat)
        assertEquals(tokenWithIat, mergePlusAccess(accountStarter, tokenWithIat))
        val accountLifetime = PlusAccess(PlusAccessState.Active, "lifetime", lifetime = true)
        assertEquals(accountLifetime, mergePlusAccess(accountLifetime, PlusAccess(PlusAccessState.Active, "annual")))
    }

    @Test
    fun paketPenuhTetapTerbukaSaatTenggangTetapiStarterTidak() {
        fun access(plan: String, state: PlusAccessState) = PlusAccess(state, plan)
        assertTrue(access("student_annual", PlusAccessState.Active).hasFullPlanIncludingGrace)
        assertTrue(access("annual", PlusAccessState.Grace).hasFullPlanIncludingGrace)
        assertFalse(access("annual", PlusAccessState.Grace).hasFullSocialAccess)
        assertFalse(access("annual", PlusAccessState.Expired).hasFullPlanIncludingGrace)
        assertFalse(access("starter", PlusAccessState.Active).hasFullPlanIncludingGrace)
        assertFalse(PlusAccess.FREE.hasFullPlanIncludingGrace)
    }
}
