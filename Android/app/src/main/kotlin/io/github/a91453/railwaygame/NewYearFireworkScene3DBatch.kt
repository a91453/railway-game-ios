package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/*
 * Decision 2020: the New Year fireworks' sparks (decision 2014) as one mesh the
 * 3D map can draw, and each shell's boom with the side it is heard from.
 *
 * Plain Kotlin with no Android in it. Nothing calls it yet.
 */

/** A shell that has just opened, for the ear: what `NewYearFireworkBoomSynth.enqueueCue` (decision 2017) asks for. */
internal class BoomDispatchCue {
    /** When it opened, on the clock given to [NewYearFireworkScene3DBatch.update]: the sound has yet to come all the way. */
    var triggerTimeSec = 0.0
        private set

    /** Straight from the camera to where it opened, metres. */
    var distanceMetres = 0.0
        private set

    /** -1 left to 1 right, as the camera is turned. */
    var pan = 0f
        private set

    /** 0 to 1, the shell's own: the distance is not in it, the synth takes that off. */
    var intensity = 0.0
        private set

    var pattern = FireworkPattern.PEONY
        private set

    fun set(triggerTimeSec: Double, distanceMetres: Double, pan: Float, intensity: Double, pattern: FireworkPattern) {
        this.triggerTimeSec = triggerTimeSec
        this.distanceMetres = distanceMetres
        this.pan = pan
        this.intensity = intensity
        this.pattern = pattern
    }
}

/**
 * Each spark is an octahedron: 6 vertices, 8 triangles, in the 36-byte vertex of
 * `map3d_vertex.mat` and in the scene's own metres. [update] it each frame, then
 * read what it holds; the next [update] writes over it. One thread owns it.
 *
 * The buffers are made once. A frame's vertices stay as they are through the
 * next [FRAMES] - 1 updates, since Filament reads a buffer after the call that
 * gives it.
 */
internal class NewYearFireworkScene3DBatch {
    private val sparks = FloatArray(MOST_SPARKS * Map3DNewYearFireworks.SPARK_FLOATS)
    private val frames = Array(FRAMES) { emptyVertices() }
    private var frame = 0

    /** This frame's vertices, from 0 to its limit. */
    val vertices: ByteBuffer get() = frames[frame]

    /**
     * Three `UINT`s a triangle for [MOST_SPARKS] sparks. They never change, so
     * they are sent once; a frame draws the first [indexCount] of them.
     */
    val indices: ByteBuffer = everyIndex()

    var vertexCount = 0
        private set
    var indexCount = 0
        private set

    /** The box round this frame's vertices, for `RenderableManager.setAxisAlignedBoundingBox`; all 0 with none. */
    var minX = 0f
        private set
    var minY = 0f
        private set
    var minZ = 0f
        private set
    var maxX = 0f
        private set
    var maxY = 0f
        private set
    var maxZ = 0f
        private set

    /** Decision 2568: whether there is a spark to draw, in a box that is one: finite, and of some size each way. */
    val isDrawable: Boolean
        get() = indexCount > 0 && isSpan(minX, maxX) && isSpan(minY, maxY) && isSpan(minZ, maxZ)

    /** Decision 2568: center and half-extents for Filament's `Box.setCenter` / `Box.setHalfExtent` without touching Filament in JVM tests. */
    val centerX: Float get() = 0.5f * (minX + maxX)
    val centerY: Float get() = 0.5f * (minY + maxY)
    val centerZ: Float get() = 0.5f * (minZ + maxZ)
    val halfExtentX: Float get() = 0.5f * (maxX - minX)
    val halfExtentY: Float get() = 0.5f * (maxY - minY)
    val halfExtentZ: Float get() = 0.5f * (maxZ - minZ)

    private fun isSpan(from: Float, to: Float) = (to - from).isFinite() && to > from

    private val cues = Array(MOST_CUES) { BoomDispatchCue() }

    /** How many shells are to be heard of since the last [update]. */
    var cueCount = 0
        private set

    fun cue(index: Int): BoomDispatchCue {
        require(index in 0 until cueCount) { "cue $index of $cueCount" }
        return cues[index]
    }

    /** The shells whose boom has been given, the oldest written over first, and the latest moment asked for. */
    private val heard = LongArray(MOST_HEARD) { NONE }
    private var nextHeard = 0
    private var latestMillis = 0L

    // The mode, asked once a second or when what decides it changes.
    private var mode = FireworkMode.OFF
    private var modeSecond = Long.MIN_VALUE
    private var modeZone: ZoneId? = null
    private var modeConditions: FireworkConditions? = null

    /** Decision 2419: the midnight of the New Year, near it ([Map3DNewYearFireworks.newYear]); asked with [mode]. */
    private var newYear: Long? = null

    /**
     * What a camera at [camera] sees and is to hear at [epochMillis] (the
     * device's clock) of the shows [stages] ([Map3DNewYearFireworks.stages]).
     * Switched off, with Reduce Motion, by day or on another day: nothing at all.
     *
     * [clockSec] is the same moment on the clock the synth renders by, one that
     * never goes back.
     */
    fun update(
        epochMillis: Long, clockSec: Double, zone: ZoneId, conditions: FireworkConditions,
        stages: List<FireworkStage>, camera: SpeedSense3D.Eye, tier: Map3DRideTier? = null,
    ) {
        clear()
        keepTime(epochMillis)
        val mode = modeAt(epochMillis, zone, conditions)
        if (mode == FireworkMode.OFF || stages.isEmpty()) return
        val eye = FireworkPoint(camera.x, camera.y, camera.z)
        draw(Map3DNewYearFireworks.write(mode, stages, eye, epochMillis, tier, sparks, newYear), eye)
        if (clockSec.isFinite()) listen(mode, stages, eye, camera, epochMillis, clockSec)
    }

    /**
     * [update] for an opening's celebration (decision 2223), by day too. It is as
     * large as the camera was far when it began, so it is drawn from any distance;
     * its shells are heard as the New Year's are.
     */
    fun updateCelebration(
        celebration: FireworkCelebration, epochMillis: Long, clockSec: Double, lights: Float,
        camera: SpeedSense3D.Eye, tier: Map3DRideTier? = null,
    ) {
        clear()
        keepTime(epochMillis)
        val eye = FireworkPoint(camera.x, camera.y, camera.z)
        draw(Map3DNewYearFireworks.writeCelebration(celebration, eye, epochMillis, lights, tier, sparks), eye, Double.MAX_VALUE)
        if (clockSec.isFinite()) hear(celebration.shellsAt(epochMillis), eye, camera, epochMillis, clockSec)
    }

    private fun clear() {
        vertexCount = 0
        indexCount = 0
        cueCount = 0
        minX = 0f; minY = 0f; minZ = 0f
        maxX = 0f; maxY = 0f; maxZ = 0f
        frame = (frame + 1) % FRAMES
        vertices.clear().limit(0)
    }

    private fun modeAt(epochMillis: Long, zone: ZoneId, conditions: FireworkConditions): FireworkMode {
        val second = Math.floorDiv(epochMillis, 1_000L)
        if (second != modeSecond || zone != modeZone || conditions != modeConditions) {
            mode = Map3DNewYearFireworks.mode(epochMillis, zone, conditions)
            newYear = Map3DNewYearFireworks.newYear(epochMillis, zone)
            modeSecond = second
            modeZone = zone
            modeConditions = conditions
        }
        return mode
    }

    // region The mesh

    private fun draw(count: Int, eye: FireworkPoint, range: Double = RANGE_METRES) {
        val into = vertices
        into.clear()
        for (spark in 0 until count) {
            val at = spark * Map3DNewYearFireworks.SPARK_FLOATS
            val x = sparks[at]
            val y = sparks[at + 1]
            val z = sparks[at + 2]
            val light = sparks[at + 7].coerceIn(0f, 1f)
            // The map's material is opaque: a dimmed spark would be a dark dot on
            // the sky. It goes out by growing small, its face as the light is.
            val radius = sparks[at + 3] / 2 * sqrt(light)
            // `!`: what is not a number is left out as well.
            if (!(radius > 0f) || !radius.isFinite() || !(distance(x - eye.x, y - eye.y, z - eye.z) <= range)) continue
            val hot = WHITE_HOT * light
            write(into, x, y, z, radius, colour(sparks[at + 4], sparks[at + 5], sparks[at + 6], hot))
            grow(x, y, z, radius)
            vertexCount += SPARK_VERTICES
            indexCount += SPARK_INDICES
        }
        into.limit(vertexCount * VERTEX_BYTES)
    }

    /** The places and the colour of one spark's six corners; the rest of a vertex never changes. */
    private fun write(into: ByteBuffer, x: Float, y: Float, z: Float, radius: Float, colour: Int) {
        for (corner in 0 until SPARK_VERTICES) {
            val at = (vertexCount + corner) * VERTEX_BYTES
            val off = if (corner % 2 == 0) radius else -radius
            into.putFloat(at, if (corner / 2 == 0) x + off else x)
            into.putFloat(at + 4, if (corner / 2 == 1) y + off else y)
            into.putFloat(at + 8, if (corner / 2 == 2) z + off else z)
            into.putInt(at + COLOUR_AT, colour)
        }
    }

    private fun grow(x: Float, y: Float, z: Float, radius: Float) {
        val first = vertexCount == 0
        minX = if (first) x - radius else min(minX, x - radius)
        minY = if (first) y - radius else min(minY, y - radius)
        minZ = if (first) z - radius else min(minZ, z - radius)
        maxX = if (first) x + radius else max(maxX, x + radius)
        maxY = if (first) y + radius else max(maxY, y + radius)
        maxZ = if (first) z + radius else max(maxZ, z + radius)
    }

    // endregion
    // region The booms

    /**
     * The device's clock put back by more than [Map3DNewYearFireworks.BOOM_MEMORY]
     * plays the shells again, so they are heard again. A smaller step, as when
     * the network sets the clock right, does not make one shell boom twice.
     */
    private fun keepTime(epochMillis: Long) {
        if (epochMillis < latestMillis - Map3DNewYearFireworks.BOOM_MEMORY) {
            heard.fill(NONE)
            latestMillis = epochMillis
        }
        latestMillis = max(latestMillis, epochMillis)
    }

    private fun listen(
        mode: FireworkMode, stages: List<FireworkStage>, eye: FireworkPoint, camera: SpeedSense3D.Eye, epochMillis: Long, clockSec: Double,
    ) {
        for (stage in Map3DNewYearFireworks.playing(mode, stages, eye)) {
            if (!hear(Map3DNewYearFireworks.shells(mode, stage, epochMillis, newYear), eye, camera, epochMillis, clockSec)) return
        }
    }

    /** Gives the boom of each of [shells] that has just opened; false once there is no room for more. */
    private fun hear(
        shells: List<FireworkShell>, eye: FireworkPoint, camera: SpeedSense3D.Eye, epochMillis: Long, clockSec: Double,
    ): Boolean {
        for (shell in shells) {
            val age = epochMillis - shell.bloomMillis
            if (age < 0 || age >= Map3DNewYearFireworks.BOOM_MEMORY) continue
            val metres = shell.bloom.distanceTo(eye)
            if (!(metres <= HEARD_METRES)) continue
            // Full: the next frame gives it, as it is not marked as heard.
            if (cueCount == MOST_CUES) return false
            val key = key(shell)
            if (key in heard) continue
            heard[nextHeard] = key
            nextHeard = (nextHeard + 1) % MOST_HEARD
            cues[cueCount++].set(clockSec - age / 1_000.0, metres, pan(camera, shell.bloom), 1.0, shell.pattern)
        }
        return true
    }

    // endregion

    companion object {
        /** The most sparks, and what they come to: the budget of a frame. */
        const val MOST_SPARKS = Map3DNewYearFireworks.MOST_SPARKS
        const val SPARK_VERTICES = 6
        const val SPARK_INDICES = 24
        const val MOST_VERTICES = MOST_SPARKS * SPARK_VERTICES
        const val MOST_INDICES = MOST_SPARKS * SPARK_INDICES

        /** No spark is drawn from farther off than this, metres, even of a show whose middle is nearer. */
        const val RANGE_METRES = Map3DNewYearFireworks.DRAW_RANGE

        /** Nor is a shell heard from farther off than this, metres: where the synth's own sound ends (decision 2017). */
        const val HEARD_METRES = 6_000.0

        /** The most booms one [update] gives. */
        const val MOST_CUES = 16

        /** More than every show's shells of two seconds: none is forgotten while it could still be given again. */
        private const val MOST_HEARD = 64
        private const val NONE = Long.MIN_VALUE

        /** One being written, and two that Filament may still be reading. */
        const val FRAMES = 3

        /** How far a spark at its brightest is turned to white. */
        private const val WHITE_HOT = 0.35f

        // A vertex: place, tangent frame, colour, uv, custom0.
        private const val VERTEX_BYTES = Scene3DAsset.VERTEX_STRIDE_BYTES
        private const val TANGENT_AT = 12
        private const val COLOUR_AT = 20
        private const val SURFACE_AT = 32

        /** `SURF_GLOWING` in `map3d_vertex.mat`: shines by itself at night, and the far haze leaves it alone. */
        private const val GLOWING = 4

        /** The corners of each face, from outside against the clock: +x, -x, +y, -y, +z, -z are 0 to 5. */
        private val FACES = intArrayOf(0, 2, 4, 0, 5, 2, 0, 4, 3, 0, 3, 5, 1, 4, 2, 1, 2, 5, 1, 3, 4, 1, 5, 3)

        /**
         * Which side [to] is heard on: how far to the right of the way [camera]
         * looks, of the whole way there. 0 when it has no right side, as when it
         * looks straight along its own up.
         */
        fun pan(camera: SpeedSense3D.Eye, to: FireworkPoint): Float {
            val aheadX = camera.targetX - camera.x
            val aheadY = camera.targetY - camera.y
            val aheadZ = camera.targetZ - camera.z
            val rightX = aheadY * camera.upZ - aheadZ * camera.upY
            val rightY = aheadZ * camera.upX - aheadX * camera.upZ
            val rightZ = aheadX * camera.upY - aheadY * camera.upX
            val x = to.x - camera.x
            val y = to.y - camera.y
            val z = to.z - camera.z
            val whole = distance(rightX, rightY, rightZ) * distance(x, y, z)
            val side = (rightX * x + rightY * y + rightZ * z) / whole
            return if (side.isFinite()) side.coerceIn(-1.0, 1.0).toFloat() else 0f
        }

        private fun distance(x: Double, y: Double, z: Double): Double = sqrt(x * x + y * y + z * z)

        /** One shell's own number: the same in every frame, another for every other shell. */
        private fun key(shell: FireworkShell): Long = (shell.salvo * 64 + (shell.show?.ordinal ?: 63)) * 16 + shell.index

        /** sRGB as the material reads it, red in the lowest byte, [hot] of the way to white. */
        private fun colour(red: Float, green: Float, blue: Float, hot: Float): Int {
            val safeHot = if (hot.isFinite()) hot.coerceIn(0f, 1f) else 0f
            fun byte(value: Float): Int {
                val safe = if (value.isFinite()) value else 0f
                return ((safe + (1f - safe) * safeHot).coerceIn(0f, 1f) * 255f).roundToInt()
            }
            return byte(red) or (byte(green) shl 8) or (byte(blue) shl 16) or (0xFF shl 24)
        }

        /** Room for every spark, with all that is the same in each frame written. */
        private fun emptyVertices(): ByteBuffer {
            val buffer = ByteBuffer.allocateDirect(MOST_VERTICES * VERTEX_BYTES).order(ByteOrder.nativeOrder())
            for (vertex in 0 until MOST_VERTICES) {
                val at = vertex * VERTEX_BYTES
                val corner = vertex % SPARK_VERTICES
                val way = if (corner % 2 == 0) 1f else -1f
                fun along(axis: Int) = if (corner / 2 == axis) way else 0f
                putTangent(buffer, at + TANGENT_AT, along(0), along(1), along(2))
                buffer.putInt(at + SURFACE_AT, GLOWING)
            }
            buffer.limit(0)
            return buffer
        }

        /** GameCoreC's `encodeTangentQuaternion` for a unit normal, as [SantaSleighMesh] has it. */
        private fun putTangent(buffer: ByteBuffer, at: Int, x: Float, y: Float, z: Float) {
            val down = z <= -0.9999f
            val scale = if (down) 0f else 1f / sqrt(2f * (1f + z))
            fun put(index: Int, value: Float) {
                val safe = if (value.isFinite()) (value * 32_767f).roundToInt().coerceIn(-32_767, 32_767) else 0
                buffer.putShort(at + 2 * index, safe.toShort())
            }
            put(0, if (down) 1f else -y * scale)
            put(1, x * scale)
            put(2, 0f)
            put(3, (1f + z) * scale)
        }

        private fun everyIndex(): ByteBuffer {
            val buffer = ByteBuffer.allocateDirect(MOST_INDICES * Int.SIZE_BYTES).order(ByteOrder.nativeOrder())
            for (spark in 0 until MOST_SPARKS) for (corner in FACES) buffer.putInt(spark * SPARK_VERTICES + corner)
            buffer.flip()
            return buffer
        }
    }
}
