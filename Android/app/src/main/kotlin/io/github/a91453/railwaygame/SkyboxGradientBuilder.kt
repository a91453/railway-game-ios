package io.github.a91453.railwaygame

import kotlin.math.log2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Decision 1719: the 3D map's sky as a small cubemap instead of one flat
 * colour. Plain Kotlin, so it is tested without a device.
 *
 * The look is iOS's `Map3DSky.colour(toward:)` (decision 813): from the
 * horizon's colour (the fog's, so the far ground fades into it) to the
 * zenith's by the square root of the height (`mix(horizon, zenith,
 * sqrt(y))`), plus the sun's glow `(1, 0.82, 0.6) × (c^12 × 0.18 + c^48 ×
 * 0.30) × sunGlow` toward the sun (iOS draws a 180th-power disc too, too
 * small for a 16-texel face, so a 48th-power halo stands in for it). Below
 * the horizon it darkens to the ground's colour as iOS's mirrors do
 * (`smoothstep(0, 0.4, -y)`). The colours are sRGB 0–1 as GameCore gives
 * them; mixing is done there, as on iOS, and each texel is then made linear
 * and scaled by [SkyboxPalette.linearScale] ([fitLinearScale]).
 */
internal data class SkyRgb(val r: Float, val g: Float, val b: Float) {
    /** The brightest channel, 0 for a colour not a number. */
    fun peak(): Float = max(clean(r), max(clean(g), clean(b)))
}

/**
 * One sky: [zenith], [horizon] and [ground] in sRGB 0–1; the sun's
 * direction (toward the sun, need not be of length 1; zero or not a number
 * means no glow); [sunGlow] 0–1 how strongly the sun's glow shows; and
 * [linearScale], each texel's linear colour times it (the sky's brightness
 * against the scene's light, [fitLinearScale]).
 */
internal data class SkyboxPalette(
    val zenith: SkyRgb,
    val horizon: SkyRgb,
    val ground: SkyRgb,
    val sunDirX: Float,
    val sunDirY: Float,
    val sunDirZ: Float,
    val sunGlow: Float,
    val linearScale: Float = 1f,
)

/**
 * What a [SkyboxPalette] looks like at the texture's own precision: equal
 * keys give the same texels to within a step, so the map uploads the
 * cubemap only when its key changes.
 */
internal data class SkyboxPaletteKey(
    val zenith: Int,
    val horizon: Int,
    val ground: Int,
    val sunDir: Int,
    val sunGlow: Int,
    val scale: Int,
) {
    companion object {
        fun of(p: SkyboxPalette): SkyboxPaletteKey {
            val s = cleanScale(p.linearScale)
            return SkyboxPaletteKey(
                zenith = SkyboxGradientBuilder.packedTexel(p.zenith, s),
                horizon = SkyboxGradientBuilder.packedTexel(p.horizon, s),
                ground = SkyboxGradientBuilder.packedTexel(p.ground, s),
                sunDir = packedDirection(p.sunDirX, p.sunDirY, p.sunDirZ),
                sunGlow = (clean(p.sunGlow).coerceIn(0f, 1f) * 255f).roundToInt(),
                // 1/32 of a stop: finer than a byte step at any brightness.
                scale = if (s <= 0f) Int.MIN_VALUE else (log2(s) * 32f).roundToInt(),
            )
        }

        /** The unit direction in 1/63 steps a component, 0 for none. */
        private fun packedDirection(x: Float, y: Float, z: Float): Int {
            val n = SkyboxGradientBuilder.unit(x, y, z) ?: return 0
            fun q(v: Float) = ((v + 1f) * 63f).roundToInt().coerceIn(0, 126) + 1
            return (q(n[0]) shl 16) or (q(n[1]) shl 8) or q(n[2])
        }
    }
}

internal object SkyboxGradientBuilder {
    /** Texels along a face's edge. */
    const val FACE_SIZE = 16

    /** Faces, in Filament's (and OpenGL's) order: +X, −X, +Y, −Y, +Z, −Z. */
    const val FACES = 6

    /** RGBA8: four bytes a texel. */
    const val BYTES_PER_TEXEL = 4

    /** The colour of the sun's glow (iOS `Map3DSky.sunGlow`). */
    val SUN_GLOW = SkyRgb(1.0f, 0.82f, 0.6f)

    /** Bytes of a whole cubemap of [size]-texel faces. */
    fun byteCount(size: Int = FACE_SIZE): Int = FACES * size * size * BYTES_PER_TEXEL

    /**
     * Filament's exposure for a camera's aperture (f-stops), shutter
     * (seconds) and ISO: `1 / (1.2 × 2^EV100)`, EV100 =
     * `log2(aperture² / shutter × 100 / iso)`. 0 for values that make none.
     */
    fun filamentExposure(aperture: Float, shutterSeconds: Float, iso: Float): Float {
        if (!(aperture > 0f) || !(shutterSeconds > 0f) || !(iso > 0f)) return 0f
        val ev100 = log2(aperture * aperture / shutterSeconds * 100f / iso)
        val e = 1f / (1.2f * 2f.pow(ev100))
        return if (e.isFinite()) e else 0f
    }

    /**
     * The [SkyboxPalette.linearScale] that shows the sky at its own colours:
     * Filament draws a skybox texel times the scene light's intensity times
     * the exposure ([skyLuminance]), so the texels are divided by it. When
     * that would push the brightest colour past what a texel holds, the
     * whole sky is scaled down together instead, so its hues stay. 1 when
     * [skyLuminance] is not a positive number.
     */
    fun fitLinearScale(
        zenith: SkyRgb,
        horizon: SkyRgb,
        ground: SkyRgb,
        sunGlow: Float,
        skyLuminance: Float,
    ): Float {
        if (!(skyLuminance > 0f) || !skyLuminance.isFinite()) return 1f
        val glowPeak = (0.18f + 0.30f) * clean(sunGlow).coerceIn(0f, 1f)
        val brightest = maxOf(
            srgbToLinear(zenith.peak()),
            srgbToLinear((horizon.peak() + glowPeak).coerceAtMost(1f)),
            srgbToLinear(ground.peak()),
        )
        val wanted = 1f / skyLuminance
        return if (brightest > 0f) min(wanted, 1f / brightest) else wanted
    }

    /**
     * The whole cubemap: [FACES] faces of [size] × [size] RGBA8 texels
     * (sRGB-encoded, alpha 255), each face's rows top first, in [out]
     * (allocated when `null` or too small). Gives the array written.
     */
    fun build(palette: SkyboxPalette, size: Int = FACE_SIZE, out: ByteArray? = null): ByteArray {
        require(size > 0) { "size must be positive" }
        val bytes = byteCount(size)
        val target = if (out != null && out.size >= bytes) out else ByteArray(bytes)
        val sun = unit(palette.sunDirX, palette.sunDirY, palette.sunDirZ)
        val glow = if (sun == null) 0f else clean(palette.sunGlow).coerceIn(0f, 1f)
        val scale = cleanScale(palette.linearScale)
        val dir = FloatArray(3)
        val rgb = FloatArray(3)
        var at = 0
        for (face in 0 until FACES) {
            for (row in 0 until size) {
                for (col in 0 until size) {
                    texelDirection(face, col, row, size, dir)
                    skyColour(palette, dir[0], dir[1], dir[2], sun, glow, rgb)
                    target[at] = encode(rgb[0], scale)
                    target[at + 1] = encode(rgb[1], scale)
                    target[at + 2] = encode(rgb[2], scale)
                    target[at + 3] = 0xFF.toByte()
                    at += BYTES_PER_TEXEL
                }
            }
        }
        return target
    }

    /**
     * The sky's sRGB colour (before [SkyboxPalette.linearScale]) toward
     * ([x], [y], [z]), which need not be of length 1.
     */
    fun colourToward(palette: SkyboxPalette, x: Float, y: Float, z: Float): SkyRgb {
        val d = unit(x, y, z) ?: floatArrayOf(0f, 1f, 0f)
        val sun = unit(palette.sunDirX, palette.sunDirY, palette.sunDirZ)
        val glow = if (sun == null) 0f else clean(palette.sunGlow).coerceIn(0f, 1f)
        val rgb = FloatArray(3)
        skyColour(palette, d[0], d[1], d[2], sun, glow, rgb)
        return SkyRgb(rgb[0], rgb[1], rgb[2])
    }

    /**
     * The unit direction through texel ([col], [row]) of [face], as
     * Filament's cubemaps lay them (its `Cubemap::getDirectionFor`, the
     * OpenGL layout): row 0 is the top of a side face, and of the +Y face
     * the side toward −Z.
     */
    fun texelDirection(face: Int, col: Int, row: Int, size: Int, out: FloatArray) {
        val cx = (col + 0.5f) * 2f / size - 1f
        val cy = 1f - (row + 0.5f) * 2f / size
        val x: Float
        val y: Float
        val z: Float
        when (face) {
            0 -> { x = 1f; y = cy; z = -cx }   // +X
            1 -> { x = -1f; y = cy; z = cx }   // −X
            2 -> { x = cx; y = 1f; z = -cy }   // +Y
            3 -> { x = cx; y = -1f; z = cy }   // −Y
            4 -> { x = cx; y = cy; z = 1f }    // +Z
            else -> { x = -cx; y = cy; z = -1f } // −Z
        }
        val inv = 1f / sqrt(x * x + y * y + z * z)
        out[0] = x * inv
        out[1] = y * inv
        out[2] = z * inv
    }

    /** The texel bytes of a flat [colour] at [scale], packed `0xRRGGBB`. */
    fun packedTexel(colour: SkyRgb, scale: Float): Int {
        val s = cleanScale(scale)
        fun b(c: Float) = encode(clean(c), s).toInt() and 0xFF
        return (b(colour.r) shl 16) or (b(colour.g) shl 8) or b(colour.b)
    }

    /** ([x], [y], [z]) of length 1, `null` for a zero or not-a-number vector. */
    fun unit(x: Float, y: Float, z: Float): FloatArray? {
        if (!x.isFinite() || !y.isFinite() || !z.isFinite()) return null
        val len = sqrt(x * x + y * y + z * z)
        if (!(len > 1e-6f)) return null
        return floatArrayOf(x / len, y / len, z / len)
    }

    fun srgbToLinear(c: Float): Float {
        val x = clean(c).coerceIn(0f, 1f)
        return if (x <= 0.04045f) x / 12.92f else ((x + 0.055f) / 1.055f).pow(2.4f)
    }

    fun linearToSrgb(c: Float): Float {
        val x = clean(c).coerceIn(0f, 1f)
        return if (x <= 0.0031308f) x * 12.92f else 1.055f * x.pow(1f / 2.4f) - 0.055f
    }

    private fun skyColour(
        p: SkyboxPalette,
        x: Float, y: Float, z: Float,
        sun: FloatArray?,
        glow: Float,
        out: FloatArray,
    ) {
        if (y >= 0f) {
            val t = sqrt(y)
            out[0] = mix(p.horizon.r, p.zenith.r, t)
            out[1] = mix(p.horizon.g, p.zenith.g, t)
            out[2] = mix(p.horizon.b, p.zenith.b, t)
        } else {
            val t = smoothstep(0f, 0.4f, -y)
            out[0] = mix(p.horizon.r, p.ground.r, t)
            out[1] = mix(p.horizon.g, p.ground.g, t)
            out[2] = mix(p.horizon.b, p.ground.b, t)
        }
        if (sun != null && glow > 0f) {
            val c = max(0f, x * sun[0] + y * sun[1] + z * sun[2])
            // Fades out just below the horizon, so the ground never glows.
            val above = smoothstep(-0.12f, 0.02f, y)
            val amount = (c.pow(12f) * 0.18f + c.pow(48f) * 0.30f) * glow * above
            out[0] += SUN_GLOW.r * amount
            out[1] += SUN_GLOW.g * amount
            out[2] += SUN_GLOW.b * amount
        }
    }

    private fun encode(srgb: Float, scale: Float): Byte {
        val linear = srgbToLinear(srgb) * scale
        return (linearToSrgb(linear) * 255f).roundToInt().coerceIn(0, 255).toByte()
    }

    private fun mix(a: Float, b: Float, t: Float): Float = clean(a) + (clean(b) - clean(a)) * t

    private fun smoothstep(lo: Float, hi: Float, x: Float): Float {
        val t = ((x - lo) / (hi - lo)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }
}

private fun clean(v: Float): Float = if (v.isFinite()) v else 0f

/** A scale not a number (or infinite) is 1; zero or below is 0 (a black sky). */
private fun cleanScale(s: Float): Float = if (!s.isFinite()) 1f else max(0f, s)
