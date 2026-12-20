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
    fun deteksiPerangkatDanBaterai() {
        assertEquals(DeviceTier.LowEnd, VisualEffectPolicy.probeDeviceTier(2, 8L shl 30))
        assertEquals(DeviceTier.LowEnd, VisualEffectPolicy.probeDeviceTier(8, (2L shl 30) - 1))
        assertEquals(DeviceTier.Capable, VisualEffectPolicy.probeDeviceTier(8, 2L shl 30))
        assertEquals(DeviceTier.Capable, VisualEffectPolicy.probeDeviceTier(4, null))
        assertEquals(PowerProfile.Critical, VisualEffectPolicy.powerProfileFor(19))
        assertEquals(PowerProfile.Saver, VisualEffectPolicy.powerProfileFor(20))
        assertEquals(PowerProfile.Saver, VisualEffectPolicy.powerProfileFor(39))
        assertEquals(PowerProfile.Normal, VisualEffectPolicy.powerProfileFor(40))
        assertEquals(PowerProfile.Normal, VisualEffectPolicy.powerProfileFor(null))
    }
}
