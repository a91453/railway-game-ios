// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.res.AssetManager
import android.util.Log
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt
import kotlin.math.tan

// Decision 2371: the mountains of `Map3DHorizonRingsEngine` on the 3D map: whose
// heights they are, when they are worked out again, and what the map's light and
// landmarks say of their colour, as iOS's `Map3DHorizonKeeper.swift` (decision
// 2365). The controller asks once a frame ([Map3DHorizonKeeper.job]), has the work
// done off the main thread and gives back what came out; nothing runs while the
// eye, the light and the weather stand still.

/** A map's heights and how the scene lies on them. */
internal class Map3DHorizonLand(val grid: Map3DHeightFile, val projection: Map3DHorizonProjection) {
    val region = Map3DHorizonRingsEngine.Region.of(projection.anchorLatitude, projection.anchorLongitude)

    companion object {
        /** By GameCore's region ids, as `horizonHeights` in app/build.gradle.kts names them. */
        fun assetPath(regionId: String): String = "horizon/$regionId.bin"

        fun projection(region: WorldRegionInfo, frame: SceneGeoFrame): Map3DHorizonProjection {
            val latitude = region.anchorLatitudeE7 / 1e7
            val longitude = region.anchorLongitudeE7 / 1e7
            return Map3DHorizonProjection(latitude, longitude, frame.sceneX(longitude), frame.sceneZ(latitude))
        }

        /** `null` for a map the app has no heights of. Reads a file: not on the main thread. */
        fun load(assets: AssetManager, region: WorldRegionInfo, frame: SceneGeoFrame): Map3DHorizonLand? = try {
            val bytes = assets.open(assetPath(requireNotNull(region.regionId))).use { it.readBytes() }
            Map3DHorizonLand(Map3DHeightFile.of(ByteBuffer.wrap(bytes)), projection(region, frame))
        } catch (e: Exception) {
            Log.i("Map3DHorizonLand", "No mountains round ${region.regionId}: ${e.message}")
            null
        }
    }
}

/** What of a frame's camera the mountains depend on. */
internal data class Map3DHorizonView(
    val eyeX: Double, val eyeY: Double, val eyeZ: Double,
    /** The nearest a curtain may stand ([Map3DHorizonRingsEngine.placeMinimum]). */
    val placeMinimum: Double,
    /** How far over the horizon the highest of the picture looks, in degrees. */
    val topRayElevation: Double,
) {
    val showsMountains: Boolean
        get() = eyeX.isFinite() && eyeY.isFinite() && eyeZ.isFinite() && placeMinimum.isFinite() &&
            Map3DHorizonRingsEngine.shouldDraw(topRayElevation)

    companion object {
        /** The built land is a square here, and its corners reach furthest. */
        val LAND_REACH = Map3DEdgeFade.BUILT_REACH * sqrt(2.0)

        /**
         * [eye] through a lens [lensDegrees] tall on a picture [aspect] times as wide, moved
         * aside by ([shiftX], [shiftY]), over land built round ([landX], [landZ]).
         */
        fun of(eye: SpeedSense3D.Eye, lensDegrees: Double, aspect: Double, shiftX: Double, shiftY: Double, landX: Double, landZ: Double) =
            Map3DHorizonView(
                eye.x, eye.y, eye.z,
                Map3DHorizonRingsEngine.placeMinimum(hypot(eye.x - landX, eye.z - landZ), LAND_REACH),
                topRay(eye, lensDegrees, aspect, shiftX, shiftY),
            )

        /** The greatest of the picture's corners', its sides' middles' and its own middle's rays, whichever way it is rolled. */
        fun topRay(eye: SpeedSense3D.Eye, lensDegrees: Double, aspect: Double, shiftX: Double, shiftY: Double): Double {
            var fx = eye.targetX - eye.x
            var fy = eye.targetY - eye.y
            var fz = eye.targetZ - eye.z
            val far = sqrt(fx * fx + fy * fy + fz * fz)
            fx /= far
            fy /= far
            fz /= far
            var sx = fy * eye.upZ - fz * eye.upY
            var sy = fz * eye.upX - fx * eye.upZ
            var sz = fx * eye.upY - fy * eye.upX
            val across = sqrt(sx * sx + sy * sy + sz * sz)
            sx /= across
            sy /= across
            sz /= across
            val ux = sy * fz - sz * fy
            val uy = sz * fx - sx * fz
            val uz = sx * fy - sy * fx
            val tall = tan(Math.toRadians(lensDegrees) / 2)
            var highest = Double.NEGATIVE_INFINITY
            for (row in -1..1) for (column in -1..1) {
                val aside = (column - shiftX) * tall * aspect
                val up = (row - shiftY) * tall
                val x = fx + sx * aside + ux * up
                val y = fy + sy * aside + uy * up
                val z = fz + sz * aside + uz * up
                // A camera that looks nowhere has no top: not a number, and nothing is drawn.
                val slope = y / sqrt(x * x + y * y + z * z)
                if (slope.isNaN()) return Double.NaN
                highest = max(highest, slope)
            }
            return Math.toDegrees(asin(highest.coerceIn(-1.0, 1.0)))
        }
    }
}

/** What the mountains' colours are worked out from. */
internal data class Map3DHorizonLook(val air: Map3DHorizonAir, val beacons: List<Map3DHorizonBeacon> = emptyList()) {
    /** Whether the mountains painted in this look would show another in [next]. */
    fun differs(next: Map3DHorizonLook): Boolean {
        fun apart(a: Map3DHorizonTriple, b: Map3DHorizonTriple) = !(max(abs(a.x - b.x), max(abs(a.y - b.y), abs(a.z - b.z))) < COLOUR_STEP)
        if (apart(air.fogColour, next.air.fogColour) || apart(air.ridgeColour, next.air.ridgeColour) || !(abs(air.fogFar - next.air.fogFar) < 0.005)) return true
        val was = air.sun
        val now = next.air.sun
        if ((was == null) != (now == null)) return true
        if (was != null && now != null) {
            // Within a degree.
            val dot = was.direction.x * now.direction.x + was.direction.y * now.direction.y + was.direction.z * now.direction.z
            if (apart(was.colour, now.colour) || !(dot > 0.99985)) return true
        }
        if (beacons.size != next.beacons.size) return true
        // Half a segment aside, or far enough on for another ring's.
        val aside = PI / Map3DHorizonRingsEngine.SEGMENTS
        return beacons.zip(next.beacons).any { (a, b) ->
            !(abs(Math.IEEEremainder(a.azimuth - b.azimuth, 2 * PI)) < aside) ||
                !(abs(a.distance - b.distance) < a.distance * 0.1) || !(abs(a.luma - b.luma) < 2 * COLOUR_STEP)
        }
    }

    companion object {
        /** One step of a colour's eight bits: less is not worth a new coat. */
        const val COLOUR_STEP = 1.0 / 255

        /**
         * In the frame's light [l] (`rg_world_lighting_3d`'s numbers), [fog] the colour the sky
         * shows at the horizon (0–1, as the screen has it), with the landmarks of the skyline
         * [placed] as [eye] sees them over [land].
         */
        fun of(
            l: FloatArray, fog: Map3DHorizonTriple, fogFar: Float, region: Map3DHorizonRingsEngine.Region,
            placed: List<Map3DSkylineBeaconsEngine.Placed>, land: Map3DSkylineBeaconsEngine.Land, eye: SpeedSense3D.Eye,
        ): Map3DHorizonLook {
            // The sun's colour as much as its disc shows: all of it by day, none under the horizon.
            val shown = max(l[28], max(l[29], l[30])).toDouble()
            val sun = if (shown <= 0.0) null else Map3DHorizonAir.Sun(
                direction = Map3DHorizonTriple(l[0].toDouble(), l[1].toDouble(), l[2].toDouble()),
                colour = mix(fog, Map3DHorizonTriple(l[28] / shown, l[29] / shown, l[30] / shown), min(shown, 1.0)),
            )
            val air = Map3DHorizonAir(fog, fogFar.toDouble(), Map3DHorizonRingsEngine.ridgeColour(region, l[7].toDouble()), sun)
            return Map3DHorizonLook(air, placed.mapNotNull { beacon(it, l, fog, fogFar, land, eye) })
        }

        private fun mix(a: Map3DHorizonTriple, b: Map3DHorizonTriple, t: Double) =
            Map3DHorizonTriple(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)

        /**
         * [landmark] as the mountains behind it must stand off from it, `null` where it does
         * not show. Its brightness is that of its walls toward the eye half way up, lit and
         * in the air as iOS's `map3dLit` has them; its lit windows are left out.
         */
        private fun beacon(
            landmark: Map3DSkylineBeaconsEngine.Placed, l: FloatArray, fog: Map3DHorizonTriple, fogFar: Float,
            land: Map3DSkylineBeaconsEngine.Land, eye: SpeedSense3D.Eye,
        ): Map3DHorizonBeacon? {
            val engine = Map3DSkylineBeaconsEngine
            val visibility = engine.visibility(fogFar)
            val east = (landmark.x - eye.x).toFloat()
            val south = (landmark.z - eye.z).toFloat()
            val away = sqrt(east * east + south * south)
            if (!(away > 1f) || !engine.shows(away, eye.y.toFloat(), landmark.floor, landmark.height, visibility)) return null
            val up = landmark.floor + landmark.height / 2 - eye.y.toFloat()
            val distance = sqrt(away * away + up * up)
            val fogged = engine.fog(engine.landFog(land, landmark.x, landmark.z, away, distance, up, eye.y.toFloat()), distance, up / distance, visibility)
                .coerceIn(0f, 1f)
            val sun = max(-(east * l[0] + south * l[2]) / away, 0f)
            val lights = l[3]
            val t = ((lights - 0.45f) / 0.15f).coerceIn(0f, 1f)
            val level = (0.85f - 0.05f * lights + 0.15f * sun) * (1f - (1f - NIGHT_DIM) * t * t * (3f - 2f * t))
            fun channel(wall: Double, shade: Float, lit: Float, sky: Float, sunLight: Float, whole: Float, grade: Float, air: Double): Double {
                val seen = wall * (shade + (lit - shade) * sun) * level * (sky + sunLight * 0.5f) / whole * grade
                return seen + (air - seen) * fogged
            }
            return Map3DHorizonBeacon(
                azimuth = atan2(east.toDouble(), -south.toDouble()),
                distance = distance.toDouble(),
                luma = Map3DHorizonRingsEngine.luma(
                    Map3DHorizonTriple(
                        channel(landmark.colour.x, 0.94f, 1f, l[8], l[4], 0.925f, l[24], fog.x),
                        channel(landmark.colour.y, 0.96f, 0.99f, l[9], l[5], 0.871f, l[25], fog.y),
                        channel(landmark.colour.z, 1f, 0.97f, l[10], l[6], 0.806f, l[26], fog.z),
                    ),
                ),
            )
        }

        /** iOS's `Map3DNight.dim`: what a moonlit night leaves of the scene's light. */
        private const val NIGHT_DIM = 0.42f
    }
}

/** What is held of the mountains between frames, and what of it is out of date. For one thread; only [Job.run] is for another. */
internal class Map3DHorizonKeeper {
    /** Goes up with every map shown and every time what was held is let go: work begun before then is not taken ([finished]). */
    var generation = 0
        private set
    var land: Map3DHorizonLand? = null
        private set
    private var isWorking = false
    private var window: Map3DHorizonWindow? = null

    /** Where the window was read round, though there was none there. */
    private var windowRead: Pair<Double, Double>? = null
    private var rings: Map3DHorizonRingsEngine? = null
    private var placedMinimum = 0.0
    private var look: Map3DHorizonLook? = null
    private var lookedAt = Double.NEGATIVE_INFINITY

    /** Whether anything read or worked out is held. */
    val holdsAny: Boolean get() = window != null || rings != null

    /** [next]'s mountains from now on; `null` for none. What is drawn of the last must go. */
    fun show(next: Map3DHorizonLand?) {
        land = next
        letGo()
    }

    /** Lets go of all but which map it is: read and worked out again the next time the mountains are looked for. */
    fun letGo() {
        generation += 1
        isWorking = false
        window = null
        windowRead = null
        rings = null
        look = null
        lookedAt = Double.NEGATIVE_INFINITY
    }

    /**
     * What [view] finds out of date at [seconds], to be done off the main thread
     * ([Job.run]) and handed to [finished]; `null` when all is well or something is
     * being done already. [now] is only asked when it may matter.
     */
    fun job(view: Map3DHorizonView, seconds: Double, now: () -> Map3DHorizonLook): Job? {
        val land = land ?: return null
        if (isWorking || !view.showsMountains) return null
        val reads = windowRead?.let { Map3DHorizonRingsEngine.shouldRebuildWindow(hypot(view.eyeX - it.first, view.eyeZ - it.second)) } ?: true
        // Off the file: nothing until the eye has gone on.
        if (!reads && window == null) return null
        val places = reads || !stands(view)
        if (!places && (rings?.hasLand != true || abs(seconds - lookedAt) < LOOKS_EVERY)) return null
        lookedAt = seconds
        val next = now()
        if (!places && look?.differs(next) == false) return null
        isWorking = true
        return Job(generation, land, view, next, if (reads) null else window, if (places) null else rings)
    }

    /** Whether the rings held do for [view]: the eye near where they were worked out, and nothing built since reaching past them. */
    private fun stands(view: Map3DHorizonView): Boolean {
        val rings = rings ?: return false
        val move = hypot(view.eyeX - rings.eyeX, view.eyeZ - rings.eyeZ)
        return !Map3DHorizonRingsEngine.shouldRebuildRing(move, view.eyeY - rings.eyeY) && view.placeMinimum + move <= placedMinimum
    }

    /** Takes in what a job made; `false` for work of another map or from before [letGo], which changes nothing. */
    fun finished(made: Made): Boolean {
        if (made.job.generation != generation) return false
        isWorking = false
        if (made.job.window == null) windowRead = made.job.view.eyeX to made.job.view.eyeZ
        if (made.job.rings == null) placedMinimum = placeMinimum(made.job.view)
        window = made.window
        rings = made.rings
        look = made.job.look
        return true
    }

    /** Work for another thread: everything it reads is its own. */
    class Job internal constructor(
        val generation: Int, private val land: Map3DHorizonLand, val view: Map3DHorizonView, val look: Map3DHorizonLook,
        /** `null`: to be read, and to be worked out. */
        val window: Map3DHorizonWindow?, val rings: Map3DHorizonRingsEngine?,
    ) {
        /** Whether only the colours are made again. */
        val onlyPaints: Boolean get() = rings != null

        fun run(): Made {
            val window = window ?: Map3DHorizonWindow.of(land.grid, land.projection, view.eyeX, view.eyeZ)
            val rings = rings ?: window?.let { Map3DHorizonRingsEngine.build(it, view.eyeX, view.eyeY, view.eyeZ, placeMinimum(view)) }
            return Made(this, window, rings, rings?.takeIf { it.hasLand }?.let { Map3DHorizonMesh.vertices(it, look) })
        }
    }

    /** What a job made. [vertices] are [rings]', about their [Map3DHorizonRingsEngine.eyeX] and `eyeZ`; `null` for no mountains. */
    class Made internal constructor(val job: Job, val window: Map3DHorizonWindow?, val rings: Map3DHorizonRingsEngine?, val vertices: ByteBuffer?)

    companion object {
        /** How often the light is looked at, in seconds: as the days race by it is another every frame. */
        const val LOOKS_EVERY = 0.1

        /**
         * The rings stand this much further out than the view needs, so that they still clear
         * the built land once the eye has gone the whole way it may before they are worked out again.
         */
        private fun placeMinimum(view: Map3DHorizonView): Double = view.placeMinimum + Map3DHorizonRingsEngine.RING_SLACK
    }
}

/** The rings as `map3d_vertex_air.filamat` reads them. */
internal object Map3DHorizonMesh {
    /**
     * [rings]' packed vertices (36 bytes each, [Scene3DAsset]'s) under [look], about their
     * eye along the ground. Their colour's alpha says what they are
     * ([Map3DHorizonRingsEngine.MARKER]); `custom0` is 0.
     *
     * A curtain's foot melts into the fog as far as it is seen under the horizon, by the
     * same slope as a skyline landmark's ([Map3DSkylineBeaconsEngine.overMist]): seen from
     * high up there is nothing before it, and it would end in a line.
     */
    fun vertices(rings: Map3DHorizonRingsEngine, look: Map3DHorizonLook): ByteBuffer {
        val made = rings.vertices(look.air, look.beacons)
        val colours = made.colours
        val perColumn = Map3DHorizonRingsEngine.ROWS_PER_COLUMN
        for (vertex in perColumn - 1 until colours.size step perColumn) {
            val x = made.positions[vertex * 3].toDouble()
            val z = made.positions[vertex * 3 + 2].toDouble()
            val down = made.positions[vertex * 3 + 1] - rings.eyeY
            val mist = 1f - Map3DSkylineBeaconsEngine.overMist((down / hypot(x, z)).toFloat())
            if (mist > 0f) colours[vertex] = melted(colours[vertex], look.air.fogColour, mist.toDouble())
        }
        val out = ByteBuffer.allocateDirect(colours.size * Scene3DAsset.VERTEX_STRIDE_BYTES).order(ByteOrder.nativeOrder())
        for (vertex in colours.indices) {
            for (axis in 0..2) out.putFloat(made.positions[vertex * 3 + axis])
            // No light falls on them, so any upright frame does.
            out.putShort(0).putShort(0).putShort(0).putShort(Short.MAX_VALUE)
            out.putInt(colours[vertex])
            out.putFloat(0f).putFloat(0f)
            out.putInt(0)
        }
        out.flip()
        return out
    }

    private fun melted(colour: Int, fog: Map3DHorizonTriple, share: Double): Int {
        fun channel(shift: Int, air: Double): Int {
            val now = (colour shr shift and 0xFF) / 255.0
            return ((now + (air - now) * share) * 255 + 0.5).toInt().coerceIn(0, 255) shl shift
        }
        return channel(0, fog.x) or channel(8, fog.y) or channel(16, fog.z) or (Map3DHorizonRingsEngine.MARKER shl 24)
    }

    fun indices(): ByteBuffer {
        val all = Map3DHorizonRingsEngine.INDICES
        return ByteBuffer.allocateDirect(all.size * Int.SIZE_BYTES).order(ByteOrder.nativeOrder()).apply {
            for (index in all) putInt(index.toInt() and 0xFFFF)
            flip()
        }
    }
}
