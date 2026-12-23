package id.nama.hiqeo.feature.kartu.render

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.annotation.DrawableRes
import androidx.annotation.FontRes
import androidx.core.content.ContextCompat
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.withTranslation
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.KartuProfilePoint
import id.nama.hiqeo.feature.kartu.domain.KartuStyle
import id.nama.hiqeo.feature.kartu.domain.KartuSubject
import id.nama.hiqeo.feature.kartu.domain.NormalizedPoint
import id.nama.hiqeo.feature.kartu.domain.ShareCardAccountTier
import id.nama.hiqeo.feature.kartu.domain.luminance
import id.nama.hiqeo.feature.kartu.domain.shouldShowBranding
import id.nama.hiqeo.ui.components.dotMatrixCells
import kotlin.math.min

internal enum class CardFont(@FontRes val res: Int) {
    Regular(R.font.plus_jakarta_sans_regular),
    Medium(R.font.plus_jakarta_sans_medium),
    Bold(R.font.plus_jakarta_sans_bold),
    Heavy(R.font.plus_jakarta_sans_extrabold),
    Serif(0),
}

internal fun Int.alpha(value: Float): Int = Color.argb((value * 255).toInt().coerceIn(0, 255), Color.red(this), Color.green(this), Color.blue(this))

/**
 * Alat gambar bersama semua preset. Ukuran ditulis sebagai pecahan [u] (sisi pendek), [w], dan [h], sehingga satu preset
 * berlaku untuk semua rasio. Teks terkecil 0,03 × [u], kira-kira 11 dp saat kartu dilihat selebar layar HP.
 */
internal class CardCanvas(
    private val context: Context,
    val canvas: Canvas,
    val w: Float,
    val h: Float,
    val style: KartuStyle,
    subject: KartuSubject,
    tier: ShareCardAccountTier,
    val hasPhoto: Boolean,
) {
    val u = min(w, h)
    val landscape = w / h > 1.15f
    val ink: Int
    val accent: Int
    val title = style.title(subject)
    val subtitle = style.subtitle(subject)
    val showBrand = style.preset.brandingPolicy.shouldShowBranding(tier)
    /** Warna polos pilihan pengguna, null bila latar foto atau gradien. */
    val solid: Int? = style.background.takeUnless { hasPhoto }
    private val shapes = Paint(Paint.ANTI_ALIAS_FLAG)

    init {
        val colors = style.colors(hasPhoto)
        ink = colors.first
        accent = colors.second
    }

    fun paint(size: Float, color: Int, font: CardFont, spacing: Float = 0f, italic: Boolean = false, shadow: Boolean = false) =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            typeface = if (font == CardFont.Serif) Typeface.create(Typeface.SERIF, Typeface.BOLD) else ResourcesCompat.getFont(context, font.res)
            textSize = size
            this.color = color
            letterSpacing = spacing
            fontFeatureSettings = "tnum"
            if (italic) textSkewX = -0.21f
            // Hanya di atas foto atau gradien; di atas bidang polos bayangan terlihat kotor.
            if (shadow && solid == null) setShadowLayer(u * 0.022f, 0f, u * 0.004f, if (luminance(color) > 0.42) 0x8A000000.toInt() else 0x66FFFFFF)
        }

    /** Satu baris di garis dasar [baseline]. Mengecil sampai [minScale] agar muat, lalu dipotong. Mengembalikan lebarnya. */
    fun text(
        value: String,
        x: Float,
        baseline: Float,
        size: Float,
        maxWidth: Float,
        color: Int = ink,
        font: CardFont = CardFont.Bold,
        align: Paint.Align = Paint.Align.LEFT,
        spacing: Float = 0f,
        italic: Boolean = false,
        shadow: Boolean = true,
        minScale: Float = 0.6f,
    ): Float {
        val paint = paint(size, color, font, spacing, italic, shadow)
        val natural = paint.measureText(value)
        val fit = maxWidth / natural
        if (fit < 1f) paint.textSize *= fit.coerceAtLeast(minScale)
        // Dipotong hanya bila pengecilan tidak cukup; pembulatan ukuran huruf tidak boleh memunculkan elipsis.
        val shown = if (fit >= minScale) value else TextUtils.ellipsize(value, paint, maxWidth, TextUtils.TruncateAt.END).toString()
        paint.textAlign = align
        canvas.drawText(shown, x, baseline, paint)
        return paint.measureText(shown)
    }

    /**
     * Teks berbaris-baris mulai [top]; mengecil sampai [minScale] agar muat dalam [maxLines] tanpa memotong kata.
     * [bottom] = true berarti [top] adalah tepi bawah blok. [draw] = false hanya mengukur. Mengembalikan tinggi blok.
     */
    fun block(
        value: String,
        x: Float,
        top: Float,
        size: Float,
        maxWidth: Float,
        maxLines: Int,
        color: Int = ink,
        font: CardFont = CardFont.Bold,
        align: Paint.Align = Paint.Align.LEFT,
        spacing: Float = 0f,
        lineHeight: Float = 1f,
        shadow: Boolean = true,
        minScale: Float = 0.45f,
        bottom: Boolean = false,
        draw: Boolean = true,
    ): Float {
        if (value.isEmpty()) return 0f
        val paint = paint(size, color, font, spacing, shadow = shadow)
        fun layout() = StaticLayout.Builder.obtain(value, 0, value.length, paint, maxWidth.toInt().coerceAtLeast(1))
            .setAlignment(if (align == Paint.Align.CENTER) Layout.Alignment.ALIGN_CENTER else if (align == Paint.Align.RIGHT) Layout.Alignment.ALIGN_OPPOSITE else Layout.Alignment.ALIGN_NORMAL)
            .setIncludePad(false).setLineSpacing(0f, lineHeight).setMaxLines(maxLines).setEllipsize(TextUtils.TruncateAt.END).build()
        val longestWord = { value.split(' ', '\n').maxOf(paint::measureText) }
        var built = layout()
        while (paint.textSize > size * minScale && (longestWord() > maxWidth || built.getEllipsisCount(built.lineCount - 1) > 0)) {
            paint.textSize *= 0.93f
            built = layout()
        }
        if (!draw) return built.height.toFloat()
        val left = if (align == Paint.Align.CENTER) x - built.width / 2f else if (align == Paint.Align.RIGHT) x - built.width else x
        canvas.withTranslation(left, if (bottom) top - built.height else top) { built.draw(this) }
        return built.height.toFloat()
    }

    /** Kolom angka selebar [column] dengan label kecil di bawahnya; semua angka memakai ukuran yang sama. */
    fun stats(items: List<Pair<String, String>>, x: Float, baseline: Float, column: Float, size: Float = u * 0.068f, align: Paint.Align = Paint.Align.LEFT, color: Int = ink, shadow: Boolean = true) {
        val room = column - u * 0.03f
        val measure = paint(size, color, CardFont.Heavy)
        val fitted = size * minOf(1f, room / items.maxOf { measure.measureText(it.first) }.coerceAtLeast(1f))
        items.forEachIndexed { i, (value, label) ->
            text(value, x + i * column, baseline, fitted, column, color, CardFont.Heavy, align, shadow = shadow)
            text(label, x + i * column, baseline + u * 0.044f, u * 0.031f, room, color.alpha(0.8f), CardFont.Medium, align, shadow = shadow)
        }
    }

    fun icon(@DrawableRes id: Int, left: Float, top: Float, size: Float, color: Int) {
        val drawable = ContextCompat.getDrawable(context, id)?.mutate() ?: return
        drawable.setTint(color)
        drawable.setBounds(left.toInt(), top.toInt(), (left + size).toInt(), (top + size).toInt())
        drawable.draw(canvas)
    }

    fun fill(rect: RectF, color: Int) = canvas.drawRect(rect, shapes.apply { style = Paint.Style.FILL; this.color = color })

    fun fill(path: Path, color: Int) = canvas.drawPath(path, shapes.apply { style = Paint.Style.FILL; this.color = color })

    fun rounded(rect: RectF, radius: Float, color: Int) = canvas.drawRoundRect(rect, radius, radius, shapes.apply { style = Paint.Style.FILL; this.color = color })

    fun outline(rect: RectF, color: Int, width: Float) {
        val inset = width / 2
        canvas.drawRect(rect.left + inset, rect.top + inset, rect.right - inset, rect.bottom - inset, stroke(color, width))
    }

    fun dot(x: Float, y: Float, radius: Float, color: Int) = canvas.drawCircle(x, y, radius, shapes.apply { style = Paint.Style.FILL; this.color = color })

    fun line(x1: Float, y1: Float, x2: Float, y2: Float, color: Int, width: Float) = canvas.drawLine(x1, y1, x2, y2, stroke(color, width).apply { strokeCap = Paint.Cap.BUTT })

    fun stroke(color: Int, width: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = width
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        this.color = color
    }

    fun vertical(rect: RectF, colors: List<Int>, middle: Float) {
        val shader = LinearGradient(0f, rect.top, 0f, rect.bottom, colors.toIntArray(), floatArrayOf(0f, middle, 1f), Shader.TileMode.CLAMP)
        canvas.drawRect(rect, Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply { this.shader = shader })
    }

    /** Latar bawaan di [area]: warna polos, atau gradien preset dengan dua punggungan. Tidak dipanggil saat ada foto. */
    fun backdrop(area: RectF = RectF(0f, 0f, w, h)) {
        solid?.let { return fill(area, it) }
        val preset = style.preset
        vertical(area, preset.backdrop, 0.52f)
        val ridge = preset.ridge ?: return
        fun silhouette(vararg points: Pair<Float, Float>) = Path().apply {
            moveTo(area.left, area.bottom)
            points.forEach { (x, y) -> lineTo(area.left + x * area.width(), area.top + y * area.height()) }
            lineTo(area.right, area.bottom)
            close()
        }
        fill(silhouette(0f to 0.64f, 0.22f to 0.54f, 0.48f to 0.61f, 0.76f to 0.49f, 1f to 0.58f), ridge.alpha(0.48f))
        fill(silhouette(0f to 0.76f, 0.30f to 0.67f, 0.60f to 0.74f, 0.88f to 0.65f, 1f to 0.70f), preset.backdrop[2].alpha(0.76f))
    }

    /** Tirai hitam agar teks terbaca di atas foto atau gradien. Bidang polos tidak memerlukannya. */
    fun scrim(top: Float, middle: Float, bottom: Float) {
        if (solid == null) vertical(RectF(0f, 0f, w, h), listOf(top, middle, bottom).map { Color.BLACK.alpha(it) }, 0.48f)
    }

    /** Logo dan nama Hiqeo. Tidak menggambar apa pun bila paket pengguna menghilangkannya. */
    fun brand(x: Float, baseline: Float, align: Paint.Align = Paint.Align.LEFT, color: Int = ink, size: Float = u * 0.036f, shadow: Boolean = true) {
        if (!showBrand) return
        val paint = paint(size, color, CardFont.Heavy, spacing = 0.14f, shadow = shadow)
        val logo = size * 1.5f
        val gap = size * 0.35f
        val width = logo + gap + paint.measureText(BRAND)
        val left = when (align) {
            Paint.Align.LEFT -> x
            Paint.Align.CENTER -> x - width / 2
            Paint.Align.RIGHT -> x - width
        }
        val mark = ContextCompat.getDrawable(context, if (luminance(color) > 0.42) R.drawable.hiqeo_logo_light else R.drawable.hiqeo_logo_dark)
        val middle = baseline - size * 0.36f
        mark?.setBounds(left.toInt(), (middle - logo / 2).toInt(), (left + logo).toInt(), (middle + logo / 2).toInt())
        mark?.draw(canvas)
        canvas.drawText(BRAND, left + logo + gap, baseline, paint)
    }

    /** Bentuk rute asli di [box]; tidak menggambar apa pun bila sesi tanpa titik GPS. */
    fun route(route: List<NormalizedPoint>, box: RectF, width: Float, color: Int = ink, end: Int = accent): List<NormalizedPoint> {
        val points = KartuData.fitRouteToRect(route, box.left, box.top, box.width(), box.height(), width * 2)
        if (points.size < 2) return emptyList()
        val path = Path().apply {
            moveTo(points[0].x, points[0].y)
            for (i in 1 until points.size) lineTo(points[i].x, points[i].y)
        }
        if (solid == null) canvas.drawPath(path, stroke(0x55000000, width * 1.7f))
        canvas.drawPath(path, stroke(color, width))
        dot(points.first().x, points.first().y, width * 0.95f, color)
        dot(points.last().x, points.last().y, width * 1.6f, end)
        dot(points.last().x, points.last().y, width * 0.6f, if (luminance(end) > 0.42) 0xFF0E131B.toInt() else 0xFFF8FAFC.toInt())
        return points
    }

    /** Profil ketinggian asli memenuhi [area]; mengembalikan posisi puncaknya, atau null bila tidak ada data ketinggian. */
    fun elevation(profile: List<KartuProfilePoint>, area: RectF, color: Int): Pair<Float, Float>? {
        if (profile.size < 2) return null
        val low = profile.minOf { it.altitudeM }
        val span = (profile.maxOf { it.altitudeM } - low).coerceAtLeast(1.0)
        val points = profile.map { area.left + it.fraction.coerceIn(0.0, 1.0).toFloat() * area.width() to area.bottom - area.height() * (0.08f + 0.84f * ((it.altitudeM - low) / span).toFloat()) }
        val ridge = Path().apply { points.forEachIndexed { i, (x, y) -> if (i == 0) moveTo(x, y) else lineTo(x, y) } }
        val body = Path(ridge).apply { lineTo(points.last().first, area.bottom); lineTo(points.first().first, area.bottom); close() }
        val shader = LinearGradient(0f, area.top, 0f, area.bottom, color.alpha(0.84f), color.alpha(0.3f), Shader.TileMode.CLAMP)
        canvas.drawPath(body, Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply { this.shader = shader })
        canvas.drawPath(ridge, stroke(color, u * 0.0045f))
        return points.minBy { it.second }
    }

    /** Angka matriks titik 5×7 berpusat di [centerX]; mengembalikan tingginya. */
    fun dots(value: String, centerX: Float, top: Float, dot: Float, color: Int): Float {
        val step = dot * 1.32f
        val advance = step * 5 + dot * 0.72f
        val left = centerX - (advance * value.length - dot * 0.72f - dot * 0.32f) / 2
        for ((glyph, col, row) in dotMatrixCells(value)) {
            val x = left + glyph * advance + col * step
            val y = top + row * step
            rounded(RectF(x, y, x + dot, y + dot), dot * 0.28f, color)
        }
        return step * 6 + dot
    }

    private companion object {
        const val BRAND = "HIQEO"
    }
}
