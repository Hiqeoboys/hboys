package id.nama.hiqeo.ui.theme

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HiqeoColorSchemeTest {
    /** Semua peran warna ColorScheme (getter `Color` dikompilasi menjadi `long getX-…()`). */
    private fun roles(target: Any): Map<String, Long> = target.javaClass.methods
        .filter { it.parameterCount == 0 && it.returnType == java.lang.Long.TYPE && it.name.startsWith("get") }
        .associate { it.name.substringBefore('-') to it.invoke(target) as Long }

    private fun check(colors: HiqeoColors, baseline: ColorScheme) {
        val scheme = hiqeoColorScheme(colors)
        val roles = roles(scheme)
        assertEquals("jumlah peran M3 1.5", 48, roles.size)
        val allowed = roles(colors).values.toSet() +
            setOf(Color.Transparent.value.toLong(), HiqeoScrim.value.toLong(), scheme.errorContainer.value.toLong())
        val baselineRoles = roles(baseline)
        roles.forEach { (name, value) ->
            assertTrue("$name bocor dari baseline M3", value in allowed)
        }
        // Peran yang dipakai dialog, sheet, switch, dan date picker tidak boleh tetap lavender baseline.
        listOf("getSurfaceContainerHigh", "getSurfaceContainerHighest", "getSurfaceContainerLow", "getPrimaryContainer", "getSurfaceVariant", "getErrorContainer")
            .forEach { assertNotEquals(it, baselineRoles.getValue(it), roles.getValue(it)) }
        assertEquals(Color.Transparent, scheme.surfaceTint)
        assertEquals(1f, scheme.errorContainer.alpha)
    }

    @Test
    fun skemaTerangTanpaWarnaBaseline() = check(HiqeoColors.Light, lightColorScheme())

    @Test
    fun skemaGelapTanpaWarnaBaseline() = check(HiqeoColors.Dark, darkColorScheme())
}
