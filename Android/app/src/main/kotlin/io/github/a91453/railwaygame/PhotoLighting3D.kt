package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.cosf
import io.github.a91453.railwaygame.Map3DFollowEngine.sinf
import io.github.a91453.railwaygame.Map3DFollowEngine.sqrtf
import kotlin.math.abs

/**
 * Decision 2325: the light a photo is taken in. GameCore gives the 3D map its own light as 32 numbers
 * ([WorldFrame.lighting3d]); this reckons the same 32 for another hour of the day
 * (`Sources/GameCoreC/Scene3D.swift`, `Scene3DLighting.computeFloats`, sum by sum) and with the photo
 * mode's exposure ([PhotoExposureBias.exposed], decision 2315). The game's own light follows the map's
 * place and date (decision 2512), so it is exposed as it comes, never reckoned again by its hour; a
 * chosen light is the fixed day's, the sun up from 6 to 18. The map lends them to the frames it
 * draws while the photo mode is open: the game's own numbers, its clock and its save are never
 * written, so there is nothing to put back but to stop lending. Change the Swift first: the tests
 * hold this to its answers and lock its source.
 */
internal object PhotoLighting3D {
    /** The hour each light of the photo mode shows, `null` for the game's own; the sun rises at 6 and sets at 18 in the chosen ones. */
    fun hour(light: PhotoLightingOverride): Float? = when (light) {
        PhotoLightingOverride.FOLLOW_WORLD -> null
        // Twenty minutes after sunrise.
        PhotoLightingOverride.DAWN -> SUNRISE + 20f / 60f
        PhotoLightingOverride.NOON -> 12f
        // The golden light, 25 minutes before sunset.
        PhotoLightingOverride.DUSK -> SUNSET - 25f / 60f
        PhotoLightingOverride.NIGHT -> SUNSET + 2f
    }

    /**
     * What to draw instead of the game's [live] light: [live] itself, the very same numbers, with the
     * game's own light at 0 EV.
     */
    fun lent(live: FloatArray, light: PhotoLightingOverride, exposure: PhotoExposureBias): FloatArray {
        if (live.size < FLOATS) return live
        return exposed(hour(light)?.let { floats(it) } ?: live, exposure)
    }

    /** [light]'s 32 numbers as [exposure] draws them; [light] itself at 0 EV. */
    private fun exposed(light: FloatArray, exposure: PhotoExposureBias): FloatArray {
        val ambient = light[19]
        val strength = light[15]
        if (exposure == PhotoExposureBias.ZERO || !(ambient > 0f) || !(strength > 0f)) return light
        val dayBoost = 1f + 0.12f * light[31]
        fun three(at: Int) = floatArrayOf(light[at], light[at + 1], light[at + 2])
        // The ground's colour is not among the numbers: taken back out of its light.
        val ground = three(12).map { (1f + (it / (ambient * 0.5f * 0.8f * dayBoost) - 1f) / 0.5f).coerceIn(0f, 1f) }.toFloatArray()
        val sun = three(4).map { (it / (strength * 0.16f * dayBoost)).coerceIn(0f, 1f) }.toFloatArray()
        val shown = exposure.exposed(PhotoExposureBias.Light(colour(three(20)), colour(three(16)), colour(sun), colour(ground), ambient, strength))
        val zenith = channels(shown.zenith)
        val sky = channels(shown.sky)
        val lit = channels(shown.ground)
        val out = light.copyOf()
        for (c in 0 until 3) {
            out[4 + c] = light[4 + c] * (shown.sunStrength / strength)
            out[8 + c] = tinted(sky[c], 0.3f, shown.ambient * 0.5f * dayBoost)
            out[12 + c] = tinted(lit[c], 0.5f, shown.ambient * 0.5f * 0.8f * dayBoost)
            out[16 + c] = sky[c]
            out[20 + c] = zenith[c]
        }
        out[15] = shown.sunStrength
        out[19] = shown.ambient
        return out
    }

    /** The 32 numbers at [hour] (0 to 24) of the fixed day, as [exposure] draws them. */
    fun floats(hour: Float, exposure: PhotoExposureBias): FloatArray = exposed(floats(hour), exposure)

    /** The 32 numbers at [hour] (0 to 24) of the fixed day. */
    fun floats(hour: Float): FloatArray {
        var i = 1
        while (i < KEYS.size - 1 && KEYS[i].hour <= hour) i += 1
        val a = KEYS[i - 1]
        val b = KEYS[i]
        val t = if (b.hour > a.hour) ((hour - a.hour) / (b.hour - a.hour)).coerceIn(0f, 1f) else 0f
        fun between(from: Float, to: Float) = from + (to - from) * t
        fun between(from: Int, to: Int): FloatArray {
            val start = channels(from)
            val end = channels(to)
            return FloatArray(3) { between(start[it], end[it]) }
        }
        val zenith = between(a.zenith, b.zenith)
        val sky = between(a.sky, b.sky)
        val sun = between(a.sun, b.sun)
        val ground = between(a.ground, b.ground)
        val ambient = between(a.ambient, b.ambient)
        val sunStrength = between(a.sunStrength, b.sunStrength)
        val night = between(a.night, b.night)

        // The sun by day and the moon by night, one turning into the other over half an hour.
        val dayShare = (hour - SUNRISE) / (SUNSET - SUNRISE)
        val angle = PI_FLOAT * dayShare.coerceIn(0f, 1f)
        val sunLightWay = normalized(cosf(angle), maxOf(sinf(angle), 0.08f) * 1.15f, 0.45f * sinf(angle))
        val moonLightWay = normalized(0.2f, 1f, 0.3f)
        val fromEdge = minOf(abs(hour - SUNRISE), abs(hour - SUNSET)) / 0.5f
        val isDay = dayShare > 0f && dayShare < 1f
        val sunShare = if (fromEdge >= 1f) (if (isDay) 1f else 0f) else 0.5f + (if (isDay) 0.5f else -0.5f) * fromEdge
        val way = FloatArray(3) { sunLightWay[it] * sunShare + moonLightWay[it] * (1f - sunShare) }.let { normalized(it[0], it[1], it[2]) }

        val skyAngle = PI_FLOAT * dayShare
        val skySunY = normalized(cosf(skyAngle), 1.15f * sinf(skyAngle), 0.45f * sinf(skyAngle))[1]
        val elevation = StrictMath.asin(skySunY.coerceIn(-1f, 1f).toDouble()).toFloat() * (180f / PI_FLOAT)

        val daylight = 1f - night.coerceIn(0f, 1f)
        val dayBoost = 1f + 0.12f * daylight
        val lights = (night * 1.4f).coerceIn(0f, 1f)
        val warm = (1f - smoothstep(2f, 14f, elevation)) * smoothstep(-8f, 2f, elevation)
        val cool = 1f - smoothstep(-10f, 0f, elevation)
        val nightDepth = 1f - smoothstep(-8f, 4f, elevation)
        val sunShown = smoothstep(-0.08f, 0.04f, skySunY)

        val out = FloatArray(FLOATS)
        for (c in 0 until 3) {
            out[c] = way[c]
            out[4 + c] = sun[c] * (sunStrength * 0.16f * dayBoost)
            out[8 + c] = tinted(sky[c], 0.3f, ambient * 0.5f * dayBoost)
            out[12 + c] = tinted(ground[c], 0.5f, ambient * 0.5f * 0.8f * dayBoost)
            out[16 + c] = sky[c]
            out[20 + c] = zenith[c]
            out[24 + c] = 1f + (WARM[c] - 1f) * warm + (COOL[c] - 1f) * cool
            out[28 + c] = sun[c] * sunShown
        }
        out[3] = lights
        out[7] = night
        out[HOUR_AT] = hour
        out[15] = sunStrength
        out[19] = ambient
        out[23] = elevation
        out[27] = lights * (0.35f + 0.65f * nightDepth)
        out[31] = daylight
        return out
    }

    private class Key(
        val hour: Float, val zenith: Int, val sky: Int, val sun: Int, val ground: Int,
        val ambient: Float, val sunStrength: Float, val night: Float,
    )

    private val KEYS = listOf(
        Key(0f, 0x06141C, 0x163742, 0x9FD0D8, 0x2C4A52, 0.75f, 1f, 1f),
        Key(5f, 0x0E1C2A, 0x2C4553, 0xF4BD92, 0x3E5560, 0.75f, 1f, 1f),
        Key(6.5f, 0x6F89B3, 0xF0C1A0, 0xFFB98A, 0x958071, 1f, 1f, 0.35f),
        Key(8f, 0x86ACD6, 0xE4E3D8, 0xFFE2BC, 0xA69986, 1.2f, 2.3f, 0f),
        Key(12f, 0x78A5D6, 0xDDE6E8, 0xFFF1DC, 0xA79987, 1.3f, 2.6f, 0f),
        Key(15.5f, 0x86A9CF, 0xF4D4AC, 0xFFBF78, 0xC39F80, 1.2f, 2.85f, 0f),
        Key(17.5f, 0x8494B8, 0xF6BB8C, 0xFFB276, 0xA47C63, 1f, 1.9f, 0.12f),
        Key(18.5f, 0x38466E, 0xD88A74, 0xFF9C78, 0x5F5F74, 1f, 0.35f, 0.7f),
        Key(20f, 0x0A1824, 0x1E3F4B, 0x9FD0D8, 0x2F4D56, 0.75f, 1f, 1f),
        Key(24f, 0x06141C, 0x163742, 0x9FD0D8, 0x2C4A52, 0.75f, 1f, 1f),
    )

    private const val SUNRISE = 6f
    private const val SUNSET = 18f

    /** `RG_LIGHTING_3D_FLOATS`, and which of them is the hour. */
    private const val FLOATS = 32
    private const val HOUR_AT = 11
    private val WARM = floatArrayOf(1.08f, 0.98f, 0.86f)
    private val COOL = floatArrayOf(0.84f, 0.94f, 1.14f)

    private fun channels(hex: Int) = floatArrayOf((hex shr 16 and 0xFF) / 255f, (hex shr 8 and 0xFF) / 255f, (hex and 0xFF) / 255f)

    private fun channels(colour: PhotoExposureBias.Rgb) = floatArrayOf(colour.red / 255f, colour.green / 255f, colour.blue / 255f)

    private fun colour(channels: FloatArray): PhotoExposureBias.Rgb {
        val (red, green, blue) = channels.map { Map3DFollowEngine.rounded(it * 255f).toInt().coerceIn(0, 255) }
        return PhotoExposureBias.Rgb(red, green, blue)
    }

    private fun tinted(channel: Float, share: Float, scale: Float): Float = (1f + (channel - 1f) * share) * scale

    private fun smoothstep(low: Float, high: Float, x: Float): Float {
        val t = ((x - low) / (high - low)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }

    private fun normalized(x: Float, y: Float, z: Float): FloatArray {
        val length = sqrtf(x * x + y * y + z * z)
        return if (length > 1e-6f) floatArrayOf(x / length, y / length, z / length) else floatArrayOf(0f, 1f, 0f)
    }
}
