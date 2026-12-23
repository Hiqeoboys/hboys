package id.nama.hiqeo.ui.components

import id.nama.hiqeo.ui.theme.HiqeoColors
import org.junit.Assert.assertEquals
import org.junit.Test

/** Port aturan warna dan umpan balik tekan dari app/test/widget/hiqeo_button_test.dart. */
class HiqeoButtonTest {
    @Test
    fun warnaVarianSamaDenganFlutter() {
        listOf(HiqeoColors.Light, HiqeoColors.Dark).forEach { c ->
            assertEquals(c.primary, HiqeoButtonVariant.Primary.fill(c))
            assertEquals(c.onPrimary, HiqeoButtonVariant.Primary.foreground(c))
            assertEquals(c.secondary, HiqeoButtonVariant.Secondary.fill(c))
            assertEquals(c.textPrimary, HiqeoButtonVariant.Secondary.foreground(c))
            assertEquals(c.onPrimary, HiqeoButtonVariant.Inverse.fill(c))
            assertEquals(c.primary, HiqeoButtonVariant.Inverse.foreground(c))
            assertEquals(c.warning, HiqeoButtonVariant.Destructive.fill(c))
            assertEquals(c.secondary, HiqeoButtonVariant.DestructiveQuiet.fill(c))
        }
    }

    @Test
    fun umpanBalikTekanDanNonaktif() {
        assertEquals(1f to 1f, pressTarget(pressed = false, enabled = true))
        assertEquals(0.97f to 0.92f, pressTarget(pressed = true, enabled = true))
        assertEquals(1f to 0.6f, pressTarget(pressed = true, enabled = false))
    }
}
