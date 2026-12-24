package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Paint
import android.graphics.RectF
import androidx.core.graphics.withSave
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.readableInkOn
import id.nama.hiqeo.feature.kartu.render.CardCanvas
import id.nama.hiqeo.feature.kartu.render.CardFont
import id.nama.hiqeo.feature.kartu.render.alpha
import kotlin.math.min

/** Jendela foto preset matte, dipakai juga oleh pratinjau untuk membatasi gestur. */
internal fun matteWindow(w: Float, h: Float): RectF {
    val u = min(w, h)
    val side = u * 0.088f
    return RectF(side, u * 0.2f, w - side, h - u * 0.26f)
}

/** Kertas matte di sekeliling jendela foto; warna aksen adalah warna kertasnya. */
internal fun CardCanvas.drawMattePaper() {
    val window = matteWindow(w, h)
    canvas.withSave {
        clipOutRect(window)
        drawColor(accent)
    }
    if (!hasPhoto) backdrop(window)
}

/** Cetakan foto bersudut tajam di atas kertas matte. */
internal fun CardCanvas.drawMattePrint(data: KartuData) {
    val window = matteWindow(w, h)
    if (!hasPhoto) {
        // Tanpa foto, jendela diisi rute agar kartu tidak kosong.
        val inset = min(window.width(), window.height()) * 0.16f
        route(data.route, RectF(window.left + inset, window.top + inset, window.right - inset, window.bottom - inset), u * 0.012f, readableInkOn(solid ?: style.preset.backdrop[1]), 0xFFF97316.toInt())
    }
    val width = window.width()
    text(title.uppercase(), w / 2, window.top - u * 0.036f, u * 0.092f, width, font = CardFont.Heavy, align = Paint.Align.CENTER, shadow = false, minScale = 0.4f)
    text(subtitle.uppercase(), w / 2, window.bottom + u * 0.104f, u * 0.092f, width, font = CardFont.Heavy, align = Paint.Align.CENTER, shadow = false, minScale = 0.4f)
    val base = window.bottom + u * 0.18f
    val date = text(data.dateLabel(), window.right, base, u * 0.032f, width * 0.4f, ink.alpha(0.72f), align = Paint.Align.RIGHT, spacing = 0.03f, shadow = false)
    text("${data.distanceLabel}  ·  ${data.gainLabel}  ·  ${data.timeLabel}", window.left, base, u * 0.032f, width - date - u * 0.03f, ink.alpha(0.82f), spacing = 0.03f, shadow = false)
}
