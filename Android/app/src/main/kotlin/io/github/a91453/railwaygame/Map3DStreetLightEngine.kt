package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.powf
import io.github.a91453.railwaygame.Map3DRealGroundEngine.LampLight
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import kotlin.math.max
import kotlin.math.min

/**
 * Decision 2331: each region's street lights on its roads by night, dry, wet
 * and under snow, a 1:1 port of iOS's `Map3DStreetLight` (decision 2326),
 * `Map3DWetSurface.lampReflection` (decision 2313) and what they read: the
 * wetting and drying of `Map3DWeather.Surface` (decision 1285), the light of a
 * day of rain or snow (decisions 277 and 833) and `Map3DRegionLook`'s regions.
 *
 * Rules alone, sum by sum in 32 bits; nothing of Android or Filament.
 * [NightStreets3D] fits them to the material the map has. Change the Swift
 * first: the tests read its source and compare every number.
 */
internal object Map3DStreetLightEngine {
    /** Red, green and blue in display colours, 0 to 1 (more for a light brighter than a dry road's). */
    data class Rgb(val red: Float, val green: Float, val blue: Float) {
        operator fun times(gain: Float) = Rgb(red * gain, green * gain, blue * gain)

        /** [share] of the way to [other]. */
        fun toward(other: Rgb, share: Float) = Rgb(
            red + (other.red - red) * share, green + (other.green - green) * share, blue + (other.blue - blue) * share,
        )
    }

    // region Whose streets, and whether under snow (Map3DRegionLook)

    /** The streets of a map anchored at ([latitude], [longitude]), ten-millionths of a degree. */
    fun region(latitude: Long, longitude: Long): StreetRegion = when {
        latitude in 221_000_000L..226_000_000L && longitude in 1_138_000_000L..1_145_000_000L -> StreetRegion.HONG_KONG
        latitude in 595_000_000L..702_000_000L && longitude in 190_000_000L..316_000_000L -> StreetRegion.FINLAND
        latitude in 240_000_000L..460_000_000L && longitude in 1_225_000_000L..1_460_000_000L -> StreetRegion.JAPAN
        else -> StreetRegion.TAIWAN
    }

    /** From this latitude north a map lies in the northern snow zone (60° N). */
    const val SNOW_LATITUDE = 600_000_000L

    /**
     * Decision 2582 (H2 + H10): 1:1 port of iOS `Map3DSnowGround.Season`.
     * Pure presentation-layer season on northern maps (>= [SNOW_LATITUDE]):
     * October–May is snowy ([SNOW]), June–August is snow-free summer ([SUMMER]),
     * and September is Arctic autumn ruska ([RUSKA]).
     */
    enum class NorthernGroundSeason {
        SNOW,
        SUMMER,
        RUSKA;

        val hasSnow: Boolean get() = this == SNOW

        companion object {
            fun forMonth(month: Int): NorthernGroundSeason = when (month) {
                in 6..8 -> SUMMER
                9 -> RUSKA
                else -> SNOW
            }
        }
    }

    /** Decision 2582: whether a map at [latitude] (1e-7 deg) currently has snow at game [second]. */
    fun hasSnowAt(latitude: Long, second: Long): Boolean {
        if (latitude < SNOW_LATITUDE) return false
        val month = DisplayTextEngine.gameTimeDate(GameTime(second)).month
        return NorthernGroundSeason.forMonth(month).hasSnow
    }

    // endregion

    // region What the weather leaves on the ground (Map3DWeather.Surface)

    /** How wet the ground is and how much fresh snow lies on it, each 0 to 1. */
    data class Surface(val wetness: Float, val snowCover: Float) {
        /** On its way to [goal], [seconds] on the screen and [gameSeconds] of the game's clock later. */
        fun advanced(goal: Surface, seconds: Double, gameSeconds: Double = 0.0): Surface {
            val real = min(max(seconds, 0.0), LONGEST_STEP)
            val game = max(gameSeconds, 0.0)
            fun moved(value: Float, to: Float, upReal: Double, upGame: Double, downReal: Double, downGame: Double): Float {
                val rises = to > value
                val step = max(real / (if (rises) upReal else downReal), game / (if (rises) upGame else downGame)).toFloat()
                return if (rises) min(to, value + step) else max(to, value - step)
            }
            return Surface(
                moved(wetness, goal.wetness, WETTING_SECONDS, WETTING_GAME_SECONDS, DRYING_SECONDS, DRYING_GAME_SECONDS),
                moved(snowCover, goal.snowCover, SETTLING_SECONDS, SETTLING_GAME_SECONDS, MELTING_SECONDS, MELTING_GAME_SECONDS),
            )
        }

        /** As it is drawn: each number eased at both ends. */
        val shown: Surface get() = Surface(eased(wetness), eased(snowCover))

        private fun eased(x: Float): Float = x * x * (3f - 2f * x)

        companion object {
            val DRY = Surface(0f, 0f)
            val WET = Surface(1f, 0f)
            val SNOWED = Surface(0f, 1f)

            /** What the day brings the ground to if it goes on; [falls] whether it rains, [snow] on a map under snow. */
            fun settled(falls: Boolean, snow: Boolean): Surface = if (!falls) DRY else if (snow) SNOWED else WET
        }
    }

    const val WETTING_SECONDS = 40.0
    const val DRYING_SECONDS = 90.0
    const val SETTLING_SECONDS = 60.0
    const val MELTING_SECONDS = 120.0
    const val WETTING_GAME_SECONDS = 20.0 * 60
    const val DRYING_GAME_SECONDS = 90.0 * 60
    const val SETTLING_GAME_SECONDS = 60.0 * 60
    const val MELTING_GAME_SECONDS = 180.0 * 60
    const val LONGEST_STEP = 0.5

    // endregion

    // region How a road gives a lamp's light back (Map3DWetSurface)

    const val SMOOTH_DARKENING = 0.34f
    const val NIGHT_SHARE = 0.5f
    const val SHEEN_HEAD_ON = 0.03f
    const val SHEEN_SHARE = 0.55f
    const val SNOW_ON_ROAD = 0.45f
    const val ROAD_SCATTER = 0.12f
    const val SNOW_SCATTER = 0.80f

    /** Fresh snow's colour, `0xEDF2F8`. */
    val SNOW_TINT = Rgb(0xED / 255f, 0xF2 / 255f, 0xF8 / 255f)

    /** A lamp's own [colour] (packed, red lowest), how much of it a road mirrors toward the eye and how much it scatters every way. */
    data class LampReflection(val colour: UInt, val mirror: Float, val scatter: Float)

    /** Snow mirrors nothing and scatters most of the light. */
    fun lampReflection(light: LampLight = LampLight.WARM_LED, wet: Float, snow: Float = 0f): LampReflection {
        val wetness = min(max(wet, 0f), 1f)
        val cover = min(max(snow, 0f), 1f)
        val dry = ROAD_SCATTER * (1f - SMOOTH_DARKENING * NIGHT_SHARE * wetness)
        return LampReflection(light.colour, SHEEN_SHARE * wetness * (1f - cover), dry + (SNOW_SCATTER - dry) * cover)
    }

    /** `Map3DWetSurface.darkening(.smooth, ...)`: how much darker a wet road is, as a share of its colour. */
    fun roadDarkening(wet: Float, night: Float): Float = SMOOTH_DARKENING * wet * (1f + (NIGHT_SHARE - 1f) * night)

    // endregion

    // region The light on the roads (Map3DStreetLight)

    /** `Map3DNightGlow`: what a warm light turns toward late at night, and how far on a road and in a lamp's pool. */
    val AMBER_POOL_TINT = Rgb(1f, 0.72f, 0.34f)
    const val STREET_AMBER_MIX = 0.65f
    const val POOL_AMBER_MIX = 0.55f
    const val POOL_ALPHA_BOOST = 0.18f

    /** How much of the late night's amber [colour] takes: all of it, but none for a cool light, which stays the white it is. */
    fun amberShare(colour: Rgb): Float = if (colour.blue > colour.red) 0f else 1f

    /** The light the roads are lit with, and how much of a lamp they mirror. */
    data class RoadLight(val light: Rgb, val mirror: Float) {
        /** iOS's `Map3DUniforms.streetLamp`. */
        val row: FloatArray get() = floatArrayOf(light.red, light.green, light.blue, mirror)
    }

    /** [warmGlow] is how deep the night is ([WorldFrame.lighting3d]'s 27th). */
    fun onRoads(region: StreetRegion, surface: Surface, warmGlow: Float): RoadLight {
        val lamp = region.mainLampLight
        val seen = lampReflection(lamp, surface.wetness, surface.snowCover)
        val held = lampReflection(lamp, surface.wetness, surface.snowCover * SNOW_ON_ROAD)
        val gain = powf(held.scatter / lampReflection(lamp, wet = 0f).scatter, 1f / 2.2f)
        val own = channels(seen.colour)
        val amber = own.toward(AMBER_POOL_TINT, warmGlow * STREET_AMBER_MIX * amberShare(own))
        return RoadLight(amber.toward(SNOW_TINT, surface.snowCover) * gain, seen.mirror)
    }

    const val SNOW_SPREAD = 0.6f
    const val POOL_MEAN = 0.33f
    const val GLINT_HEIGHT = 8f
    const val GLINT_FARTHEST = 20f
    const val GLINT_LONG = 0.15f
    const val GLINT_SPREAD = 7f
    const val GLINT_STRENGTH = 2.4f
    const val GLINT_HEAD_ON = 0.3f
    const val POOL_GLINT = 0.9f

    /** How much of a lamp's picture a wet road shows at [cosine] of the angle from straight on. */
    fun glintShare(mirror: Float, cosine: Float): Float {
        val away = 1f - min(max(cosine, 0f), 1f)
        return mirror * (GLINT_HEAD_ON + (1f - GLINT_HEAD_ON) * away * away)
    }

    data class Pool(val colour: Rgb, val opacity: Float)

    /** One lamp's pool on the ground, of the lamp's own [colour] and [opacity] there. */
    fun pool(colour: UInt, opacity: Float, warmGlow: Float, surface: Surface, mirror: Float, cosine: Float): Pool {
        val own = channels(colour)
        val amber = own.toward(AMBER_POOL_TINT, warmGlow * POOL_AMBER_MIX * amberShare(own))
        val lit = amber.toward(SNOW_TINT, surface.snowCover * SNOW_SCATTER)
        val alpha = opacity * (1f + warmGlow * POOL_ALPHA_BOOST) + opacity * opacity * POOL_GLINT * glintShare(mirror, cosine)
        return Pool(lit, min(alpha, 0.92f))
    }

    /** A packed colour's channels, red lowest. */
    fun channels(colour: UInt): Rgb =
        Rgb((colour and 0xFFu).toFloat() / 255f, ((colour shr 8) and 0xFFu).toFloat() / 255f, ((colour shr 16) and 0xFFu).toFloat() / 255f)

    // endregion

    // region The light of a day of rain or snow (Map3DWeather)

    /** What a weather does to the light: the shares by day and at night, and the colours it turns toward. */
    data class WeatherLight(
        val daySunScale: Float, val nightSunScale: Float, val dayHemiScale: Float, val nightHemiScale: Float,
        val skyTint: Rgb, val skyMix: Float, val hemiTint: Rgb, val hemiMix: Float,
        val groundTint: Rgb, val groundMix: Float, val fogTint: Rgb, val fogMix: Float,
    )

    val RAIN_LIGHT = WeatherLight(
        0.56f, 0.94f, 0.92f, 1f, hex(0x66778A), 0.24f, hex(0x8392A3), 0.1f, hex(0x68737F), 0.12f, hex(0x586777), 0.24f,
    )
    val SNOW_LIGHT = WeatherLight(
        0.9f, 0.98f, 0.98f, 1f, hex(0xC4D1DF), 0.14f, hex(0xC4D0DC), 0.08f, hex(0xA3ADB7), 0.08f, hex(0xBAC6D1), 0.18f,
    )

    /** How long one weather's light takes to turn into the next, seconds on the screen. */
    const val CHANGE_SECONDS = 2.0

    /** A little under half of the weather shows at night, all of it by day. */
    const val NIGHT_WEATHER = 0.45f

    /**
     * [WorldFrame.lighting3d]'s 32 numbers as [weather] turns them (`Map3DLighting.sunLight`, `skyLight`, `groundLight`,
     * `fogColour` and `Map3DSky.zenith`), [share] of the way there; [light] itself, the very same, at 0.
     */
    fun weathered(light: FloatArray, weather: WeatherLight, share: Float): FloatArray {
        if (share <= 0f || light.size < 32) return light
        val daylight = light[31]
        val strength = NIGHT_WEATHER + (1f - NIGHT_WEATHER) * daylight
        val dayBoost = 1f + 0.12f * daylight
        val ambient = light[19] * 0.5f * dayBoost
        val sunScale = weather.nightSunScale + (weather.daySunScale - weather.nightSunScale) * daylight
        val hemiScale = weather.nightHemiScale + (weather.dayHemiScale - weather.nightHemiScale) * daylight
        val sunFull = light[15] * 0.16f * dayBoost
        val out = light.copyOf()
        fun set(at: Int, colour: (Int) -> Float) {
            for (c in 0 until 3) out[at + c] = light[at + c] + (colour(c) - light[at + c]) * share
        }
        fun mixed(from: Float, tint: Rgb, c: Int, mix: Float): Float = from + (tint.channel(c) - from) * (mix * strength)
        fun tinted(channel: Float, part: Float, scale: Float): Float = (1f + (channel - 1f) * part) * scale
        if (sunFull > 0f) set(4) { c -> mixed(light[4 + c] / sunFull, weather.skyTint, c, weather.skyMix * 0.3f) * sunFull * sunScale }
        if (ambient > 0f) {
            set(8) { c -> tinted(mixed(light[16 + c], weather.hemiTint, c, weather.hemiMix), 0.3f, ambient * hemiScale) }
            val ground = ambient * 0.8f
            set(12) { c -> tinted(mixed(1f + (light[12 + c] / ground - 1f) / 0.5f, weather.groundTint, c, weather.groundMix), 0.5f, ground * hemiScale) }
        }
        set(16) { c -> mixed(light[16 + c], weather.fogTint, c, weather.fogMix) }
        set(20) { c -> mixed(light[20 + c], weather.skyTint, c, weather.skyMix) }
        return out
    }

    private fun Rgb.channel(at: Int): Float = if (at == 0) red else if (at == 1) green else blue

    private fun hex(colour: Int) = Rgb((colour shr 16 and 0xFF) / 255f, (colour shr 8 and 0xFF) / 255f, (colour and 0xFF) / 255f)

    // endregion
}
