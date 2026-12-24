package id.nama.hiqeo.ui.components

import android.graphics.Bitmap
import android.graphics.RuntimeShader
import android.os.Build
import android.util.LruCache
import androidx.annotation.RequiresApi
import androidx.compose.ui.graphics.Color
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Port 1:1 app/shaders/hiqeo_mesh.frag ke AGSL (API 33+). Cabang `uIsBright < 0.5` tidak dibawa karena semua palet cerah.
 * [meshPixel] menghitung rumus yang sama di CPU untuk API 26–32: ubah keduanya bersamaan.
 */
private const val HIQEO_MESH_AGSL = """
uniform float2 uSize;
uniform float uPhase;
uniform float3 uColor0;
uniform float3 uColor1;
uniform float3 uColor2;
uniform float3 uColor3;

float hash21(float2 p) {
  p = fract(p * float2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

half4 main(float2 fragCoord) {
  float a = uPhase * 6.28318530718;
  float2 uv = fragCoord / max(uSize, float2(1.0));
  float2 drift = float2(0.032 * sin(a), 0.026 * cos(a));
  float aspect = clamp(uSize.x / max(uSize.y, 1.0), 0.75, 2.2);
  float2 aspectScale = float2(sqrt(aspect), 1.0 / sqrt(aspect));
  float3 airyBase = float3(0.9686, 0.9765, 1.0);
  float3 col = mix(airyBase, uColor0, 0.36);

  float2 dRight = (uv - (float2(0.68, 0.78) + drift * 0.7)) * aspectScale;
  float2 eRight = float2(dRight.x * 0.906 - dRight.y * 0.423, dRight.x * 0.423 + dRight.y * 0.906) / float2(0.56, 0.44);
  col = mix(col, uColor3, clamp(exp(-1.55 * dot(eRight, eRight)) * 0.80, 0.0, 0.82));

  float2 dMid = (uv - (float2(0.18, 0.46) - drift * 0.6)) * aspectScale;
  float2 eMid = float2(dMid.x * 0.940 + dMid.y * 0.342, -dMid.x * 0.342 + dMid.y * 0.940) / float2(0.48, 0.40);
  col = mix(col, uColor1, clamp(exp(-1.60 * dot(eMid, eMid)) * 0.76, 0.0, 0.78));

  float2 dDeep = (uv - (float2(0.10, 0.92) + drift * 0.5)) * aspectScale;
  float2 eDeep = float2(dDeep.x * 0.848 - dDeep.y * 0.530, dDeep.x * 0.530 + dDeep.y * 0.848) / float2(0.54, 0.42);
  col = mix(col, uColor2, clamp(exp(-1.62 * dot(eDeep, eDeep)) * 0.88, 0.0, 0.90));

  float2 dTopLeft = (uv - float2(0.24, 0.14)) * aspectScale / float2(0.46, 0.32);
  col = mix(col, mix(uColor0, float3(1.0), 0.35), clamp(exp(-1.80 * dot(dTopLeft, dTopLeft)) * 0.42, 0.0, 0.42));

  float2 dBloom = (uv - float2(0.84, 0.12)) * aspectScale / float2(0.62, 0.46);
  float bloomTop = (1.0 - smoothstep(0.0, 0.48, uv.y)) * 0.62;
  col = mix(col, float3(1.0), clamp(exp(-1.45 * dot(dBloom, dBloom)) * 0.88 + bloomTop * 0.72, 0.0, 0.94));

  float2 o = (uv - float2(0.48, 0.16)) * aspectScale;
  float2 ray = float2(o.x * 0.77714596 + o.y * 0.62932039, -o.x * 0.62932039 + o.y * 0.77714596);
  float envelope = smoothstep(-0.30, 0.18, ray.y) * (1.0 - smoothstep(0.12, 1.15, ray.y));
  float b1 = (ray.x - 0.02) / 0.135;
  float b2 = (ray.x - 0.25) / 0.165;
  float b3 = (ray.x + 0.19) / 0.125;
  float rayMask = clamp((exp(-b1 * b1) * 0.30 + exp(-b2 * b2) * 0.72 * 0.24 + exp(-b3 * b3) * 0.48 * 0.20) * envelope, 0.0, 0.45);
  col = mix(col, mix(float3(1.0), mix(uColor3, float3(1.0), 0.75), 0.28), rayMask);

  col = clamp(mix(float3(dot(col, float3(0.2126, 0.7152, 0.0722))), col, 1.06), 0.0, 1.0);
  float lum = dot(pow(col, float3(2.2)), float3(0.2126, 0.7152, 0.0722));
  col = mix(col, mix(uColor2, airyBase, 0.72), (1.0 - smoothstep(0.10, 0.38, lum)) * 0.36);
  col += (hash21(fragCoord) - 0.5) * (1.5 / 255.0);
  return half4(half3(clamp(col, 0.0, 1.0)), 1.0);
}
"""

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
internal fun meshRuntimeShader(roles: List<Color>, width: Float, height: Float): RuntimeShader = RuntimeShader(HIQEO_MESH_AGSL).apply {
    setFloatUniform("uSize", width, height)
    setFloatUniform("uPhase", 0f)
    roles.forEachIndexed { i, c -> setFloatUniform("uColor$i", c.red, c.green, c.blue) }
}

private fun mix(a: Float, b: Float, t: Float) = a + (b - a) * t

private fun smoothstep(e0: Float, e1: Float, x: Float): Float {
    val t = ((x - e0) / (e1 - e0)).coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

/** Satu piksel mesh di posisi ternormalisasi ([u], [v]) untuk kartu ber-rasio [aspect] (lebar/tinggi), tanpa dither. */
internal fun meshPixel(roles: List<Color>, u: Float, v: Float, aspect: Float, phase: Float = 0f): Color {
    val a = phase * 2f * PI.toFloat()
    val driftX = 0.032f * sin(a)
    val driftY = 0.026f * cos(a)
    val ax = sqrt(aspect.coerceIn(0.75f, 2.2f))
    val ay = 1f / ax
    val (c0, c1, c2, c3) = roles

    val rx = (u - 0.68f - driftX * 0.7f) * ax
    val ry = (v - 0.78f - driftY * 0.7f) * ay
    val wRight = gauss((rx * 0.906f - ry * 0.423f) / 0.56f, (rx * 0.423f + ry * 0.906f) / 0.44f, 1.55f) * 0.80f
    val mx = (u - 0.18f + driftX * 0.6f) * ax
    val my = (v - 0.46f + driftY * 0.6f) * ay
    val wMid = gauss((mx * 0.940f + my * 0.342f) / 0.48f, (-mx * 0.342f + my * 0.940f) / 0.40f, 1.60f) * 0.76f
    val dx = (u - 0.10f - driftX * 0.5f) * ax
    val dy = (v - 0.92f - driftY * 0.5f) * ay
    val wDeep = gauss((dx * 0.848f - dy * 0.530f) / 0.54f, (dx * 0.530f + dy * 0.848f) / 0.42f, 1.62f) * 0.88f
    val wTopLeft = gauss((u - 0.24f) * ax / 0.46f, (v - 0.14f) * ay / 0.32f, 1.80f) * 0.42f
    val bloom = (gauss((u - 0.84f) * ax / 0.62f, (v - 0.12f) * ay / 0.46f, 1.45f) * 0.88f + (1f - smoothstep(0f, 0.48f, v)) * 0.62f * 0.72f).coerceIn(0f, 0.94f)

    val ox = (u - 0.48f) * ax
    val oy = (v - 0.16f) * ay
    val rayX = ox * 0.77714596f + oy * 0.62932039f
    val rayY = -ox * 0.62932039f + oy * 0.77714596f
    val envelope = smoothstep(-0.30f, 0.18f, rayY) * (1f - smoothstep(0.12f, 1.15f, rayY))
    val rayMask = ((gauss((rayX - 0.02f) / 0.135f, 0f, 1f) * 0.30f + gauss((rayX - 0.25f) / 0.165f, 0f, 1f) * 0.72f * 0.24f + gauss((rayX + 0.19f) / 0.125f, 0f, 1f) * 0.48f * 0.20f) * envelope).coerceIn(0f, 0.45f)

    fun channel(base: Float, k0: Float, k1: Float, k2: Float, k3: Float): Float {
        var c = mix(base, k0, 0.36f)
        c = mix(c, k3, wRight)
        c = mix(c, k1, wMid)
        c = mix(c, k2, wDeep)
        c = mix(c, mix(k0, 1f, 0.35f), wTopLeft)
        c = mix(c, 1f, bloom)
        return mix(c, mix(1f, mix(k3, 1f, 0.75f), 0.28f), rayMask)
    }
    var r = channel(AIRY_R, c0.red, c1.red, c2.red, c3.red)
    var g = channel(AIRY_G, c0.green, c1.green, c2.green, c3.green)
    var b = channel(1f, c0.blue, c1.blue, c2.blue, c3.blue)
    val luma = 0.2126f * r + 0.7152f * g + 0.0722f * b
    r = mix(luma, r, 1.06f).coerceIn(0f, 1f)
    g = mix(luma, g, 1.06f).coerceIn(0f, 1f)
    b = mix(luma, b, 1.06f).coerceIn(0f, 1f)
    val linear = 0.2126f * r.pow(2.2f) + 0.7152f * g.pow(2.2f) + 0.0722f * b.pow(2.2f)
    val lift = (1f - smoothstep(0.10f, 0.38f, linear)) * 0.36f
    return Color(mix(r, mix(c2.red, AIRY_R, 0.72f), lift), mix(g, mix(c2.green, AIRY_G, 0.72f), lift), mix(b, mix(c2.blue, 1f, 0.72f), lift))
}

private fun gauss(x: Float, y: Float, k: Float) = exp(-k * (x * x + y * y))

private const val AIRY_R = 0.9686f
private const val AIRY_G = 0.9765f

/** Mesh beresolusi rendah untuk API < 33 dan kanvas perangkat lunak; diperhalus filter bilinear saat digambar. */
internal fun meshBitmap(roles: List<Color>, width: Float, height: Float): Bitmap {
    val aspect = width / max(height, 1f)
    val w = MESH_BITMAP_SIZE
    val h = (w / aspect).roundToInt().coerceIn(16, MESH_BITMAP_SIZE * 2)
    val pixels = IntArray(w * h)
    for (y in 0 until h) for (x in 0 until w) {
        val c = meshPixel(roles, (x + 0.5f) / w, (y + 0.5f) / h, aspect)
        pixels[y * w + x] = (0xFF shl 24) or ((c.red * 255f).roundToInt() shl 16) or ((c.green * 255f).roundToInt() shl 8) or (c.blue * 255f).roundToInt()
    }
    return Bitmap.createBitmap(pixels, w, h, Bitmap.Config.ARGB_8888)
}

private const val MESH_BITMAP_SIZE = 96

/** Kartu yang sama di tab lain atau saat digulir kembali tidak menghitung ulang ±9.000 piksel di main thread. */
private val meshCache = LruCache<Pair<List<Color>, Int>, Bitmap>(24)

internal fun cachedMeshBitmap(roles: List<Color>, width: Float, height: Float): Bitmap {
    // Rasio dibulatkan ke 5%: beda sekecil itu tidak terlihat pada gradasi, dan ukuran kartu yang hampir sama berbagi bitmap.
    val key = roles to (width / max(height, 1f) * 20).roundToInt()
    return meshCache[key] ?: meshBitmap(roles, width, height).also { meshCache.put(key, it) }
}
