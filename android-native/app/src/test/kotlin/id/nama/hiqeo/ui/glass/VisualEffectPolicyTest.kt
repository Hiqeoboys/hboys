package id.nama.hiqeo.ui.glass

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class VisualEffectPolicyTest {
    private fun policy(power: PowerProfile = PowerProfile.Normal, reduce: Boolean = false, tier: DeviceTier = DeviceTier.Capable, sdk: Int = 34) =
        VisualEffectPolicy(power, reduce, tier, sdk)

    @Test
    fun blurHanyaBilaMampuDanApi31() {
        assertTrue(policy().glassBlur)
        assertTrue(policy(power = PowerProfile.Saver).glassBlur)
        assertFalse(policy(power = PowerProfile.Critical).glassBlur)
        assertFalse(policy(tier = DeviceTier.LowEnd).glassBlur)
        assertFalse(policy(sdk = 30).glassBlur)
        assertTrue(policy(sdk = 31).glassBlur)
    }

    @Test
    fun gooeyMatiSaatHematAtauReduceMotion() {
        assertTrue(policy().gooey)
        assertFalse(policy(power = PowerProfile.Saver).gooey)
        assertFalse(policy(reduce = true).gooey)
        assertFalse(policy(tier = DeviceTier.LowEnd).gooey)
    }

    @Test
    fun modeRinganMematikanSemuaEfekMahal() {
        for (light in listOf(policy(tier = DeviceTier.LowEnd), policy(power = PowerProfile.Critical))) {
            assertTrue(light.light)
            assertFalse(light.glassBlur || light.gooey || light.backgroundDrift || light.ambientMotion || light.layeredShadows || light.meshShader)
        }
        val full = policy()
        assertTrue(full.glassBlur && full.gooey && full.backgroundDrift && full.ambientMotion && full.layeredShadows && full.meshShader)
        assertFalse("Mesh AGSL butuh API 33", policy(sdk = 32).meshShader)
        assertFalse(policy(reduce = true).ambientMotion)
        assertFalse(policy(power = PowerProfile.Saver).backgroundDrift)
        assertTrue(policy(power = PowerProfile.Saver).ambientMotion)
    }

    @Test
    fun deteksiPerangkat() {
        fun tier(cores: Int = 8, memory: Long? = 6L shl 30, lowRam: Boolean = false, sdk: Int = 34) = VisualEffectPolicy.probeDeviceTier(cores, memory, lowRam, sdk)
        assertEquals(DeviceTier.Capable, tier())
        assertEquals(DeviceTier.LowEnd, tier(lowRam = true))
        assertEquals(DeviceTier.LowEnd, tier(cores = 4))
        assertEquals(DeviceTier.Capable, tier(cores = 6))
        assertEquals("HP 4 GB melaporkan sedikit di bawah 4 GiB", DeviceTier.LowEnd, tier(memory = 3_900_000_000))
        assertEquals(DeviceTier.Capable, tier(memory = 4L shl 30))
        assertEquals("RAM tidak terbaca bukan bukti HP lemah", DeviceTier.Capable, tier(memory = null))
        assertEquals(DeviceTier.Capable, tier(memory = 0))
        assertEquals(DeviceTier.LowEnd, tier(sdk = 28))
        assertEquals(DeviceTier.Capable, tier(sdk = 29))
    }

    @Test
    fun deteksiBaterai() {
        assertEquals(PowerProfile.Critical, VisualEffectPolicy.powerProfileFor(19))
        assertEquals(PowerProfile.Saver, VisualEffectPolicy.powerProfileFor(20))
        assertEquals(PowerProfile.Saver, VisualEffectPolicy.powerProfileFor(39))
        assertEquals(PowerProfile.Normal, VisualEffectPolicy.powerProfileFor(40))
        assertEquals(PowerProfile.Normal, VisualEffectPolicy.powerProfileFor(null))
        assertEquals("Penghemat Baterai menang atas persentase", PowerProfile.Critical, VisualEffectPolicy.powerProfileFor(90, powerSaveMode = true))
    }
}
