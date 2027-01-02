package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.powf
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLightEngine.Rgb
import io.github.a91453.railwaygame.Map3DStreetLightEngine.Surface
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2331: [Map3DStreetLightEngine]'s night as `map3d_vertex.filamat` can
 * draw it. The compiled material has no row for the lamps' colour as iOS's
 * shader has, only numbers made for other things, so this finds the ones that
 * come closest: the roads are drawn with parameters of their own ([Roads]),
 * and the light the ground throws back takes the lamps' hue ([bounced]).
 *
 * One a map, stepped once a frame on the main thread. By day nothing changes.
 */
internal class NightStreets3D {
    /** What the roads' own material instance is given. */
    data class Roads(
        /** `colourGrade.w`: which hue between and beyond the material's two lamp colours. */
        val hue: Float,
        /** `lights` as a multiple of the city's: how bright the lamps are on the road. */
        val brightness: Float,
        /** `colourGrade.rgb` as a multiple of the city's: a wet road is darker. */
        val shade: Float,
        val roughness: Float,
        val reflectance: Float,
    )

    var region: StreetRegion = StreetRegion.TAIWAN
        private set
    private var isNorthernZone = false
    private var isSnowNow = false
    private var surface = Surface.DRY
    private var weatherShare = 0f
    private var lastSecond: Long? = null

    /** The map is of another place: its ground starts as its own day has left it. */
    fun lookAt(world: WorldRegionInfo?) {
        val latitude = world?.anchorLatitudeE7 ?: 0L
        val streets = Map3DStreetLightEngine.region(latitude, world?.anchorLongitudeE7 ?: 0L)
        val northern = latitude >= Map3DStreetLightEngine.SNOW_LATITUDE
        if (streets == region && northern == isNorthernZone) return
        region = streets
        isNorthernZone = northern
        isSnowNow = northern
        lastSecond = null
    }

    /**
     * One frame on: [falls] whether today is a day of rain (or snow), at the game's [second], [elapsed] seconds on the
     * screen later. The first frame, and one of an earlier game, shows the ground as it is by now; paused, nothing moves.
     * Decision 2582 (H10): on northern maps (>= 60° N), June–September precipitation falls as rain rather than snow.
     */
    fun step(falls: Boolean, second: Long, isPaused: Boolean, elapsed: Float) {
        val snowNow = isNorthernZone && Map3DStreetLightEngine.NorthernGroundSeason.forMonth(
            DisplayTextEngine.gameTimeDate(GameTime(second)).month,
        ).hasSnow
        isSnowNow = snowNow
        val goal = Surface.settled(falls, snowNow)
        val weather = if (falls) 1f else 0f
        val last = lastSecond
        lastSecond = second
        if (last == null || second < last) {
            surface = goal
            weatherShare = weather
            return
        }
        if (isPaused) return
        surface = surface.advanced(goal, elapsed.toDouble(), (second - last).toDouble())
        val turned = (elapsed / Map3DStreetLightEngine.CHANGE_SECONDS).toFloat()
        weatherShare = if (weather > weatherShare) min(weather, weatherShare + turned) else max(weather, weatherShare - turned)
    }

    /** The frame's light under the day's weather, as far as the city's lights are on. */
    fun weathered(light: FloatArray): FloatArray = Map3DStreetLightEngine.weathered(
        light,
        if (isSnowNow) Map3DStreetLightEngine.SNOW_LIGHT else Map3DStreetLightEngine.RAIN_LIGHT,
        weatherShare * light[LIGHTS_AT],
    )

    /** Decision 2357: how far one sees in the day's weather ([Map3DSkylineBeaconsEngine.visibility]), with [daylight] of the day. */
    fun visibility(daylight: Float): Float =
        Map3DSkylineBeaconsEngine.visibility(fogFar(daylight))

    /** Decision 2371: where the fog ends in it, as a share of a clear day's ([Map3DSkylineBeaconsEngine.fogFar]). */
    fun fogFar(daylight: Float): Float = Map3DSkylineBeaconsEngine.fogFar(weatherShare, isSnowNow, daylight)

    /** The roads' parameters with the city's lights [lights] of the way on, [nightFall] as the shader has it. */
    fun roads(lights: Float, warmGlow: Float, nightFall: Float): Roads {
        val shown = surface.shown
        val road = Map3DStreetLightEngine.onRoads(region, shown, warmGlow)
        val fit = fit(road.light)
        val shine = road.mirror / Map3DStreetLightEngine.SHEEN_SHARE * lights
        val darker = Map3DStreetLightEngine.roadDarkening(shown.wetness * (1f - shown.snowCover), nightFall) * lights
        return Roads(
            hue = fit.hue,
            brightness = fit.brightness,
            shade = powf(1f - darker, 2.2f),
            roughness = DRY_ROUGHNESS + (WET_ROUGHNESS - DRY_ROUGHNESS) * shine,
            reflectance = DRY_REFLECTANCE + (WET_REFLECTANCE - DRY_REFLECTANCE) * shine,
        )
    }

    /**
     * The hue of [ground], the light thrown back up off the ground, with the street lights in it: as large a share of
     * the lamps' as the road or the snow scatters ([Map3DStreetLightEngine.LampReflection.scatter]). As bright as it was.
     */
    fun bounced(ground: Rgb, lights: Float, warmGlow: Float): Rgb {
        val peak = ground.peak
        if (lights <= 0f || peak <= 0f) return ground
        val shown = surface.shown
        val lamp = Map3DStreetLightEngine.onRoads(region, shown, warmGlow).light
        val scatter = Map3DStreetLightEngine.lampReflection(region.mainLampLight, shown.wetness, shown.snowCover).scatter
        val mixed = ground.toward(lamp * (peak / lamp.peak), scatter * min(lights, 1f))
        return mixed * (peak / mixed.peak)
    }

    /** Changes when the ambient light has to be made anew for the streets or the weather; 0 by day. */
    fun ambientKey(lights: Float): Int {
        if (lights <= 0f) return 0
        fun step(share: Float) = (share * AMBIENT_STEPS + 0.5f).toInt()
        val shown = surface.shown
        return 1 + region.ordinal + 4 * (step(weatherShare) + (AMBIENT_STEPS + 1) * (step(shown.wetness) + (AMBIENT_STEPS + 1) * step(shown.snowCover)))
    }

    /** How the material's two lamp colours come closest to a light, and what they then show, in linear light. */
    data class Fit(val hue: Float, val brightness: Float, val shown: Rgb)

    companion object {
        /**
         * The material's lamp light is `mix(LAMP_WARM, LAMP_AMBER, colourGrade.w * LAMP_MIX)` times `lights`
         * (`map3d_vertex.mat`; change them together). `mix` goes on past either end, so with the two numbers it reaches
         * every colour of the plane through the two.
         */
        val LAMP_WARM = Rgb(1f, 0.67f, 0.32f)
        val LAMP_AMBER = Rgb(1f, 0.478f, 0.095f)
        const val LAMP_MIX = 0.65f

        /** The city's roughness and reflectance, which a dry road has too. */
        const val DRY_ROUGHNESS = 0.88f
        const val DRY_REFLECTANCE = 0.30f

        /**
         * Decision 2592 (AUD-09): conservative negative polygon offset for Android's `matRoad`
         * (Filament reversed depth: negative pulls slightly towards the eye, preventing distant
         * road/ground Z-fighting on both Vulkan and OpenGL ES 3.0 without clipping near geometry).
         */
        const val ROAD_POLYGON_OFFSET_SLOPE = -1f
        const val ROAD_POLYGON_OFFSET_CONSTANT = -1f

        /** Wet asphalt: smooth enough for a soft sheen of the moon and the sky. */
        const val WET_ROUGHNESS = 0.30f

        /** Filament's reflectance r mirrors 0.16 r² head on: [Map3DStreetLightEngine.SHEEN_HEAD_ON]. */
        val WET_REFLECTANCE = sqrt(Map3DStreetLightEngine.SHEEN_HEAD_ON / 0.16f)

        private const val LIGHTS_AT = 3
        private const val AMBIENT_STEPS = 8

        /** The nearest (least squares, in linear light) the material comes to [light], a display colour. */
        fun fit(light: Rgb): Fit {
            val target = Rgb(linear(light.red), linear(light.green), linear(light.blue))
            val way = Rgb(LAMP_AMBER.red - LAMP_WARM.red, LAMP_AMBER.green - LAMP_WARM.green, LAMP_AMBER.blue - LAMP_WARM.blue)
            val aa = dot(LAMP_WARM, LAMP_WARM)
            val ww = dot(way, way)
            val aw = dot(LAMP_WARM, way)
            val ta = dot(target, LAMP_WARM)
            val tw = dot(target, way)
            val whole = aa * ww - aw * aw
            val brightness = (ta * ww - tw * aw) / whole
            val along = (tw * aa - ta * aw) / whole
            val shown = Rgb(
                LAMP_WARM.red * brightness + way.red * along,
                LAMP_WARM.green * brightness + way.green * along,
                LAMP_WARM.blue * brightness + way.blue * along,
            )
            return Fit(hue = along / brightness / LAMP_MIX, brightness = brightness, shown = shown)
        }

        /** sRGB to linear, going on past 1 for a light brighter than white. */
        fun linear(channel: Float): Float =
            if (channel <= 0.04045f) channel / 12.92f else powf((channel + 0.055f) / 1.055f, 2.4f)

        private fun dot(a: Rgb, b: Rgb): Float = a.red * b.red + a.green * b.green + a.blue * b.blue

        private val Rgb.peak: Float get() = max(red, max(green, blue))

        /**
         * Puts the triangles of a road's surface or paint after all the others in [indices] (each side keeps its order)
         * and says how many indices they are, so that they can be drawn with their own parameters. Off the main thread.
         */
        fun moveRoadsLast(vertices: ByteBuffer, indices: ByteBuffer, indexCount: Int): Int {
            // Buffers of their own marks; the caller's stay where they are.
            val all = indices.duplicate().order(indices.order()).apply { rewind() }.asIntBuffer()
            val usableIndices = min(indexCount, all.limit())
            if (usableIndices < 3) return 0
            val vertexLimit = vertices.limit()
            if (vertexLimit <= SURFACE_BYTE) return 0
            val maxVertexIndex = (vertexLimit - SURFACE_BYTE - 1) / GameCoreNative.VERTEX_3D_BYTES
            fun isRoad(at: Int): Boolean {
                val vertexIndex = all.get(at)
                if (vertexIndex < 0 || vertexIndex > maxVertexIndex) return false
                val offset = vertexIndex * GameCoreNative.VERTEX_3D_BYTES + SURFACE_BYTE
                if (offset < 0 || offset >= vertexLimit) return false
                val surface = vertices.get(offset).toInt()
                return surface == ROAD || surface == Map3DShaderContract.SURF_ROAD_MARKING
            }
            val end = usableIndices - usableIndices % 3
            var roads = 0
            for (at in 0 until end step 3) if (isRoad(at)) roads += 3
            if (roads == 0) return 0
            val kept = IntArray(roads)
            var next = 0
            var moved = 0
            for (at in 0 until end step 3) {
                if (isRoad(at)) {
                    for (corner in 0 until 3) kept[moved++] = all.get(at + corner)
                } else {
                    for (corner in 0 until 3) all.put(next++, all.get(at + corner))
                }
            }
            for (index in kept) all.put(next++, index)
            return roads
        }

        /** `custom0.x` of [GameCoreNative.VERTEX_3D_BYTES], and `SURF_ROAD`. */
        private const val SURFACE_BYTE = 32
        private const val ROAD = 2
    }
}

/**
 * Decision 2331: which days it rains over a world's map (iOS's `MapWeather`), from the seed its save has and
 * [WeatherEngine]'s draws. GameCore's own weather, asked of the same numbers; nothing is kept or changed.
 */
internal class MapRain private constructor(private val world: WeatherEngine.World?) {
    private var askedDay = Long.MIN_VALUE
    private var answer = false

    /** Whether rain, a thunderstorm or a typhoon is on the map on the game's day at [seconds]. */
    fun falls(seconds: Long): Boolean {
        val asked = world ?: return false
        val day = seconds.floorDiv(SECONDS_A_DAY)
        if (day != askedDay) {
            askedDay = day
            answer = WeatherEngine.typhoons(asked, day).any { it.isActive(day) } || WeatherEngine.weather(asked, day) != WeatherEngine.Weather.CLEAR
        }
        return answer
    }

    companion object {
        val NONE = MapRain(null)
        private const val SECONDS_A_DAY = 86_400L

        private val SAVED = JsonOutline.of(
            "world" to JsonOutline.of("disruptions" to JsonOutline.WHOLE, "geoAnchor" to JsonOutline.WHOLE),
        )

        /** The weather of the world [save] holds; none for a world without, or a save that cannot be read. */
        fun of(save: ByteArray?): MapRain {
            val world = (save?.let(SAVED::read) as? JsonValue.Object)?.obj("world") ?: return NONE
            return try {
                val disruptions = HolidayDisruptions.fromJson(world.obj("disruptions") ?: return NONE)
                // Where the map is picks its weather station; how wide it is changes no day.
                MapRain(WeatherEngine.World(disruptions = disruptions, geoAnchor = world.obj("geoAnchor")?.let(GeoAnchorEngine::fromJson)))
            } catch (_: MultiRegionDecodingException) {
                NONE
            }
        }
    }
}
