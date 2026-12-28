package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Frame
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Streets
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Decision 2335: the clocks the streets' vehicles drive by. While the signals
 * change (up to 10 times real speed) they go by the game's own second, made
 * smooth between its ticks; faster, by the seconds on the screen, as on iOS.
 * Paused, both stand still where they are.
 */
internal class StreetClock {
    /** Seconds on the screen while the game ran. */
    var seconds = 0.0
        private set

    /** The game second the signals and the vehicles go by; `null` while they do not change. */
    var signals: Double? = null
        private set
    private var game = Double.NaN
    private var goesBySignals = true

    /** One frame on: the game is at [second], going [tenthsPerTick] game seconds a second, [elapsed] seconds later. */
    fun step(second: Long, tenthsPerTick: Int, elapsed: Float) {
        // Paused, the vehicles stay as the last speed left them.
        if (tenthsPerTick > 0) goesBySignals = Map3DStreetStopsEngine.changes(tenthsPerTick)
        val gone = elapsed.toDouble().coerceIn(0.0, MOST_ELAPSED)
        if (tenthsPerTick > 0) seconds = (seconds + gone) % DAY
        val told = second.toDouble()
        val onward = gone * tenthsPerTick
        val apart = told + 0.5 - (game + onward)
        game = when {
            // The first frame, another game, or one that jumped on.
            !(abs(apart) <= max(MOST_APART, MOST_APART_SECONDS * tenthsPerTick)) -> told
            tenthsPerTick <= 0 -> game
            // Never backwards.
            else -> game + max(onward + apart * min(gone, 1.0), 0.0)
        }
        signals = if (goesBySignals) game else null
    }

    private companion object {
        const val DAY = 86_400.0
        const val MOST_ELAPSED = 0.25
        const val MOST_APART = 3.0
        const val MOST_APART_SECONDS = 1.0
    }
}

/**
 * Decision 2335: the 3D map's street traffic but for Filament: how many vehicles
 * a frame may have ([Map3DMotionBudget], as on iOS), which there are, and which
 * of the models made so far shows each. One a map, on the main thread.
 *
 * [M] is a mesh in one paint on the GPU, [E] one of it in the scene.
 */
internal class StreetTraffic3D<M : Any, E : Any>(private val stage: Stage<M, E>) {
    interface Stage<M : Any, E : Any> {
        fun upload(mesh: PackedMesh3D, castsShadow: Boolean): M
        fun stand(model: M): E
        fun place(entity: E, matrix: FloatArray)
        fun hide(entity: E)
        fun drop(model: M, entities: List<E>)
    }

    private class Model<M : Any, E : Any>(val made: M, val triangles: Int) {
        val entities = ArrayList<E>()
        var used = 0
        var shown = 0
    }

    var density = Map3DTrafficDensity.NORMAL
    private var streets: Streets? = null
    private var meshes: StreetVehicleMeshes? = null
    private val models = HashMap<Long, Model<M, E>>()
    private val clock = StreetClock()
    private val frame = Frame()
    private val matrix = FloatArray(16)

    /** The triangles of the vehicles in the last frame. */
    var triangles = 0
        private set
    var vehicles = 0
        private set
    val hasMeshes: Boolean get() = meshes != null
    val modelCount: Int get() = models.size

    fun load(meshes: StreetVehicleMeshes?) {
        if (meshes != null) this.meshes = meshes
    }

    /** The roads and their traffic; `null` for none. */
    fun drive(next: Streets?) {
        streets = next
        if (next == null) hideAll()
    }

    /** One frame on, looking at ([x], [z]) from [distance] metres; [still] as the player asked for less motion. */
    fun step(world: WorldFrame?, elapsed: Float, still: Boolean, x: Float, z: Float, distance: Float, budget: Map3DMotionBudget) {
        if (world != null) clock.step(world.seconds, world.tenthsPerTick, elapsed)
        val streets = streets
        val meshes = meshes
        if (world == null || streets == null || meshes == null) return
        val limits = budget.limits(trafficDensity = density)
        streets.frame(x, z, distance, if (still) 0.0 else clock.seconds, limits, if (still) null else clock.signals, frame)
        show(meshes)
    }

    private fun show(meshes: StreetVehicleMeshes) {
        for (model in models.values) model.used = 0
        var uploads = 0
        var stood = 0
        triangles = 0
        vehicles = 0
        // The nearest first, so that they are made first.
        for (index in 0 until frame.count) {
            val mesh = frame.mesh[index]
            val paint = meshes.paintOf(mesh, frame.tint[index])
            val key = (mesh.toLong() shl 32) or (paint.toLong() and 0xFFFF_FFFFL)
            val model = models[key] ?: run {
                if (uploads == MOST_UPLOADS) null else {
                    uploads += 1
                    Model<M, E>(stage.upload(meshes.mesh(mesh, paint), castsShadow = !isFar(mesh)), meshes.triangles(mesh)).also { models[key] = it }
                }
            } ?: continue
            if (model.used == model.entities.size) {
                if (stood == MOST_STOOD) continue
                stood += 1
                model.entities += stage.stand(model.made)
            }
            stage.place(model.entities[model.used], matrix(index))
            model.used += 1
            triangles += model.triangles
            vehicles += 1
        }
        for (model in models.values) {
            for (at in model.used until model.shown) stage.hide(model.entities[at])
            model.shown = model.used
        }
    }

    /** x ahead, y up, z to the right, at its place and size. */
    private fun matrix(index: Int): FloatArray {
        val at = index * Frame.PLACE
        val size = frame.size[index]
        val aheadX = frame.places[at + 3] * size
        val aheadZ = frame.places[at + 4] * size
        matrix[0] = aheadX
        matrix[2] = aheadZ
        matrix[5] = size
        matrix[8] = -aheadZ
        matrix[10] = aheadX
        matrix[12] = frame.places[at]
        matrix[13] = frame.places[at + 1]
        matrix[14] = frame.places[at + 2]
        matrix[15] = 1f
        return matrix
    }

    private fun hideAll() {
        for (model in models.values) {
            for (at in 0 until model.shown) stage.hide(model.entities[at])
            model.shown = 0
        }
        triangles = 0
        vehicles = 0
    }

    /** Gives back every model; the next frames make those they need anew. */
    fun release() {
        for (model in models.values) stage.drop(model.made, model.entities)
        models.clear()
        triangles = 0
        vehicles = 0
    }

    companion object {
        /** New models a frame, so that a street coming into view holds none up. */
        const val MOST_UPLOADS = 3
        const val MOST_STOOD = 40

        fun isFar(mesh: Int): Boolean = StreetVehicleMeshes.NAMES[mesh].let { it.endsWith("-far") || it == "scooter" || it == "scooterPair" }

        /** How far the streets step down for the phone's state; what is measured on a ride steps down its own look. */
        fun loadStep(isShortOfMemory: Boolean, thermal: ThermalLevel, savesPower: Boolean): Map3DLoadStep = when {
            isShortOfMemory || thermal.code >= ThermalLevel.SEVERE.code -> Map3DLoadStep.FEWEST_ON_STREETS
            savesPower -> Map3DLoadStep.FEWER_ON_STREETS
            else -> Map3DLoadStep.FULL
        }
    }
}
