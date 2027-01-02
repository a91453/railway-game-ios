package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Scene3DMeshWriter.Companion.SURF_CONCRETE
import io.github.a91453.railwaygame.Scene3DMeshWriter.Companion.SURF_NIGHT_LIT
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Decision 2403: the tunnels round the drawn land (`rg_world_tunnels_3d`), which
 * GameCoreC's mesh leaves out. The camera behind a followed train reads from them
 * where the bores are and open (iOS's `Map3DTrackCover`), and the bore round that
 * train is made of them ([boreAround], iOS's `Map3DScene.Builder.addBore`).
 */
internal class Tunnels3D(
    val runs: List<Run>,
    /**
     * Where the tunnels open (`Map3DTrackCover.openings`): decision 2461, of the whole world
     * (`rg_world_tunnel_openings`), so a train is still guarded where the drawn land ends.
     */
    val openings: List<Point> = openingsOf(runs),
) {
    /** One tunnel track: its [points] at the rails, and which of its ends come out into the open. */
    class Run(val points: List<Point>, val opensAtStart: Boolean, val opensAtEnd: Boolean)

    private class Piece(val a: Point, val b: Point) {
        val minX = min(a.x, b.x)
        val maxX = max(a.x, b.x)
        val minZ = min(a.z, b.z)
        val maxZ = max(a.z, b.z)

        fun isNear(p: Point, within: Float): Boolean = p.x >= minX - within && p.x <= maxX + within && p.z >= minZ - within && p.z <= maxZ + within

        /** The place on it nearest [p] seen from above. */
        fun nearest(p: Point): Point {
            val x = b.x - a.x
            val z = b.z - a.z
            val squared = x * x + z * z
            val share = if (squared > 0f) (((p.x - a.x) * x + (p.z - a.z) * z) / squared).coerceIn(0f, 1f) else 0f
            return a + (b - a) * share
        }
    }

    private val pieces: List<Piece> = runs.flatMap { run -> run.points.zipWithNext { a, b -> Piece(a, b) } }

    /** Whether [point] on the rails is in a tunnel (`Map3DTrackCover.isInTunnel`). */
    fun isInTunnel(point: Point): Boolean = pieces.any { piece ->
        piece.isNear(point, ON_TRACK) && piece.nearest(point).let { level(it - point) <= ON_TRACK && abs(it.y - point.y) <= RISE }
    }

    /**
     * The bores within [REACH] of [center], with a slab and rails in them: floor, walls, slopes,
     * roof and lamps; no wall between tracks that share a bore. A bore cut off there, or one that
     * ends underground, is closed. `null` with none.
     */
    fun boreAround(center: Point): PackedMesh3D? {
        val near = runs.mapNotNull { stretch(it, center) }.sortedBy { it.away }
        if (near.isEmpty()) return null
        val beside = pieces.filter { it.isNear(center, REACH + LONGEST_PIECE + SHARED_BORE) }
        val writer = Scene3DMeshWriter()
        for (one in near) {
            if (writer.vertexCount > MOST_VERTICES) break
            addBore(one, beside, writer)
        }
        return writer.mesh("tunnel_bore")
    }

    /** Decision 2461: the opening nearest ([x], [z]) no more than [SIGHT] from it; its bore is what is seen through its portal. */
    fun openingInSight(x: Double, z: Double): Point? =
        openings.minByOrNull { hypot(it.x - x, it.z - z) }?.takeIf { hypot(it.x - x, it.z - z) <= SIGHT }

    /** What of a run is near: its [line], and whether each end is closed. */
    private class Stretch(val line: List<Point>, val closedAtStart: Boolean, val closedAtEnd: Boolean, val away: Float)

    private fun stretch(run: Run, center: Point): Stretch? {
        val points = run.points
        fun isNear(p: Point) = level(p - center) <= REACH
        val nearest = points.zipWithNext { a, b -> level(Piece(a, b).nearest(center) - center) }.withIndex().minByOrNull { it.value } ?: return null
        if (nearest.value > REACH) return null
        // The run on from its nearest piece as far as it stays near.
        var from = nearest.index
        var to = nearest.index + 1
        while (from > 0 && isNear(points[from])) from -= 1
        while (to < points.size - 1 && isNear(points[to])) to += 1
        return Stretch(
            line = points.subList(from, to + 1),
            closedAtStart = from > 0 || (!run.opensAtStart && !goesOn(run, points.first())),
            closedAtEnd = to < points.size - 1 || (!run.opensAtEnd && !goesOn(run, points.last())),
            away = nearest.value,
        )
    }

    /** Whether another run begins or ends at [end] of [run]. */
    private fun goesOn(run: Run, end: Point): Boolean = runs.any { other ->
        if (other === run || other.points.isEmpty()) return@any false
        val start = other.points.firstOrNull() ?: return@any false
        val finish = other.points.lastOrNull() ?: return@any false
        (start - end).length < ON_TRACK || (finish - end).length < ON_TRACK
    }

    /** How far across from [point] the nearest other tunnel track runs along [across] and against it (`tunnelsBeside`). */
    private fun beside(point: Point, across: Point, among: List<Piece>): Pair<Float?, Float?> {
        var minus: Float? = null
        var plus: Float? = null
        for (piece in among) {
            if (!piece.isNear(point, SHARED_BORE)) continue
            val on = piece.nearest(point)
            if (abs(point.y - on.y) > RISE) continue
            val gap = Point(on.x - point.x, 0f, on.z - point.z)
            val distance = gap.length
            val sideways = gap.dot(across)
            // Beside it, not on it nor ahead of it.
            if (!(distance > ON_TRACK && distance <= SHARED_BORE && abs(sideways) >= distance * 0.9f)) continue
            if (sideways > 0f) plus = min(plus ?: SHARED_BORE, sideways) else minus = min(minus ?: SHARED_BORE, -sideways)
        }
        return minus to plus
    }

    /** Whether a tunnel runs close over [point], and close under it (`tunnelsStacked`). */
    private fun stacked(point: Point, among: List<Piece>): Pair<Boolean, Boolean> {
        var above = false
        var below = false
        for (piece in among) {
            if (!piece.isNear(point, 2f * HALF_WIDTH)) continue
            val on = piece.nearest(point)
            if (level(on - point) > 2f * HALF_WIDTH) continue
            val rise = on.y - point.y
            if (!(abs(rise) > SAME_LEVEL && abs(rise) < CLOSE_STACK)) continue
            if (rise > 0f) above = true else below = true
        }
        return above to below
    }

    private fun addBore(stretch: Stretch, among: List<Piece>, writer: Scene3DMeshWriter) {
        val line = stretch.line
        val across = acrossDirections(line)
        val sides = line.indices.map { beside(line[it], across[it], among) }
        val stacking = line.map { stacked(it, among) }
        val crowns = stacking.map { if (it.first) STACKED_CROWN else CROWN }
        val floors = stacking.map { if (it.second) -STACKED_FLOOR else -FLOOR }
        val roofEdge = HALF_WIDTH - SLOPE
        var travelled = 0f
        var nextLamp = LAMP_SPACING / 2f
        var lampSide = -1f
        for (index in 1 until line.size) {
            val a = line[index - 1]
            val b = line[index]
            val along = Point(b.x - a.x, 0f, b.z - a.z)
            val step = along.length
            if (!(step > 0f)) continue
            fun at(end: Int, u: Float, y: Float): Point = line[index - 1 + end] + across[index - 1 + end] * u + Point(0f, y, 0f)
            fun strip(p0: Float, y0: Pair<Float, Float>, p1: Float, y1: Pair<Float, Float>, facing: Point, colour: Int, beat: Int = BEAT_RINGS, surface: Int = SURF_CONCRETE) {
                writer.quad(
                    at(0, p0, y0.first), at(0, p1, y1.first), at(1, p1, y1.second), at(1, p0, y0.second),
                    facing, Scene3DMeshWriter.colour(colour), surface, beat, travelled, travelled + step,
                )
            }
            val floor = floors[index - 1] to floors[index]
            val crown = crowns[index - 1] to crowns[index]
            val spring = SPRING to SPRING
            for (side in SIDES) {
                val shared = listOfNotNull(sides[index - 1].of(side), sides[index].of(side)).maxOrNull()?.div(2f)
                val inward = across[index] * -side
                if (shared != null) {
                    strip(0f, floor, side * shared, floor, UP, LINING)
                    strip(0f, crown, side * shared, crown, DOWN, LINING)
                } else {
                    strip(0f, floor, side * HALF_WIDTH, floor, UP, LINING)
                    strip(side * HALF_WIDTH, floor, side * HALF_WIDTH, spring, inward, WALL)
                    strip(side * HALF_WIDTH, spring, side * roofEdge, crown, inward + DOWN, WALL)
                    strip(side * roofEdge, crown, 0f, crown, DOWN, LINING)
                }
                // The slab, its side, and this side's rail, as `Scene3DBuilder.addTracks` lays them.
                val slab = min(SLAB_HALF_WIDTH, shared ?: SLAB_HALF_WIDTH)
                val slabTop = -SLAB_DROP to -SLAB_DROP
                strip(0f, slabTop, side * slab, slabTop, UP, SLAB, beat = BEAT_SLABS)
                if (shared == null) strip(side * slab, floor, side * slab, slabTop, across[index] * side, SLAB, beat = 0)
                val top = 0f to 0f
                val foot = -RAIL_HEIGHT to -RAIL_HEIGHT
                strip(side * (RAIL - RAIL_HALF), top, side * (RAIL + RAIL_HALF), top, UP, RAIL_TOP, beat = 0, surface = SURF_NIGHT_LIT)
                strip(side * (RAIL - RAIL_HALF), foot, side * (RAIL - RAIL_HALF), top, inward, RAIL_SIDE, beat = 0, surface = SURF_NIGHT_LIT)
                strip(side * (RAIL + RAIL_HALF), foot, side * (RAIL + RAIL_HALF), top, across[index] * side, RAIL_SIDE, beat = 0, surface = SURF_NIGHT_LIT)
            }
            // The lamps, on the walls in turn, where a wall stands.
            while (nextLamp <= travelled + step) {
                val share = (nextLamp - travelled) / step
                if (sides[index - 1].of(lampSide) == null && sides[index].of(lampSide) == null) {
                    val sideways = across[index - 1] + (across[index] - across[index - 1]) * share
                    val middle = a + (b - a) * share + sideways * (lampSide * (HALF_WIDTH - LAMP_OUT)) + Point(0f, LAMP_HEIGHT, 0f)
                    lamp(middle, along * (1f / step), sideways * -lampSide, writer)
                }
                lampSide = -lampSide
                nextLamp += LAMP_SPACING / 2f
            }
            travelled += step
        }
        if (stretch.closedAtStart) close(line.first(), across.first(), sides.first(), floors.first(), crowns.first(), line[1] - line[0], writer)
        if (stretch.closedAtEnd) close(line.last(), across.last(), sides.last(), floors.last(), crowns.last(), line[line.size - 2] - line.last(), writer)
    }

    /** A wall over the whole of the bore at one end, facing [into] it. */
    private fun close(at: Point, across: Point, sides: Pair<Float?, Float?>, floor: Float, crown: Float, into: Point, writer: Scene3DMeshWriter) {
        val left = -(sides.first?.div(2f) ?: HALF_WIDTH)
        val right = sides.second?.div(2f) ?: HALF_WIDTH
        fun corner(u: Float, y: Float) = at + across * u + Point(0f, y, 0f)
        writer.quad(corner(left, floor), corner(right, floor), corner(right, crown), corner(left, crown), into, Scene3DMeshWriter.colour(LINING), SURF_CONCRETE)
    }

    /** A lamp's lit face and its top and bottom, facing [inward] from the wall. */
    private fun lamp(middle: Point, along: Point, inward: Point, writer: Scene3DMeshWriter) {
        val half = along * (LAMP_LENGTH / 2f)
        val out = inward * LAMP_DEPTH
        val up = Point(0f, LAMP_TALL, 0f)
        val colour = Scene3DMeshWriter.colour(LAMP)
        val a = middle - half
        val b = middle + half
        writer.quad(a + out, b + out, b + out + up, a + out + up, inward, colour, Map3DShaderContract.SURF_GLOWING)
        writer.quad(a, b, b + out, a + out, DOWN, colour, Map3DShaderContract.SURF_GLOWING)
        writer.quad(a + up, b + up, b + out + up, a + out + up, UP, colour, Map3DShaderContract.SURF_GLOWING)
        writer.quad(a, a + out, a + out + up, a + up, along * -1f, colour, Map3DShaderContract.SURF_GLOWING)
        writer.quad(b, b + out, b + out + up, b + up, along, colour, Map3DShaderContract.SURF_GLOWING)
    }

    companion object {
        // `Map3DTunnels.swift`'s bore, metres from the rails' middle; the tests read the Swift source.
        const val HALF_WIDTH = 3.2f
        const val SPRING = 2.8f
        const val CROWN = 6f
        const val SLOPE = 1.4f
        const val FLOOR = 1.2f
        const val STACKED_CROWN = 5.1f
        const val STACKED_FLOOR = 0.8f
        const val CLOSE_STACK = 7.5f
        const val COVER = 0.6f
        const val SHARED_BORE = 2f * (HALF_WIDTH + COVER)
        const val LAMP_SPACING = 24f
        const val LAMP_HEIGHT = 2.2f

        /** `Map3DPalette.tunnelWall`, `tunnelLining`, `tunnelLamp`. */
        const val WALL = 0xA9AFBE
        const val LINING = 0x6E7487
        const val LAMP = 0xFFE2A6

        /** `Map3DTrackCover.reach` and `rise`: how far off a tunnel's rails is still on them. */
        const val ON_TRACK = 1.5f
        const val RISE = 2f

        /** `Map3DUndergroundStations.sameLevel`. */
        const val SAME_LEVEL = 3f

        /** How far from the train its bore is made, metres. */
        const val REACH = 480f

        /** From how far off the bore behind a portal is drawn, metres; past it the opening is a few pixels wide. */
        const val SIGHT = 1_200.0

        /** No more tracks are added past this many vertices. */
        const val MOST_VERTICES = 60_000

        private const val LONGEST_PIECE = 200f
        private const val LAMP_LENGTH = 1.2f
        private const val LAMP_DEPTH = 0.16f
        private const val LAMP_TALL = 0.14f
        private const val LAMP_OUT = 0.01f

        // `Scene3DBuilder.addTracks`: the bed under a track and its rails.
        private const val SLAB_HALF_WIDTH = 2.5f
        private const val SLAB_DROP = 0.15f
        private const val RAIL = 0.72f
        private const val RAIL_HALF = 0.1f
        private const val RAIL_HEIGHT = 0.16f
        private const val SLAB = 0xCFCBC2
        private const val RAIL_TOP = 0xC9CED4
        private const val RAIL_SIDE = 0x6E7379

        private const val BEAT_SLABS = 2
        private const val BEAT_RINGS = 3

        private val SIDES = floatArrayOf(-1f, 1f)
        private val UP = Point(0f, 1f, 0f)
        private val DOWN = Point(0f, -1f, 0f)

        private fun Pair<Float?, Float?>.of(side: Float): Float? = if (side < 0f) first else second

        private fun level(p: Point): Float = Map3DFollowEngine.sqrtf(p.x * p.x + p.z * p.z)

        private fun openingsOf(runs: List<Run>): List<Point> = runs.flatMap { run ->
            listOfNotNull(run.points.firstOrNull()?.takeIf { run.opensAtStart }, run.points.lastOrNull()?.takeIf { run.opensAtEnd })
        }

        /** Decision 2461: `rg_world_tunnel_openings`' [numbers], three an opening; `null` for ones that do not add up. */
        fun openings(numbers: FloatArray?): List<Point>? {
            if (numbers == null || numbers.size % 3 != 0 || numbers.any { !it.isFinite() }) return null
            return List(numbers.size / 3) { Point(numbers[it * 3], numbers[it * 3 + 1], numbers[it * 3 + 2]) }
        }

        /**
         * GameCoreC's [numbers], and the world's [openings] (the runs' own where those cannot be read);
         * `null` for none or for ones that do not add up.
         */
        fun of(numbers: FloatArray?, openings: FloatArray? = null): Tunnels3D? {
            if (numbers == null || numbers.isEmpty()) return null
            val runs = ArrayList<Run>()
            var at = 0
            while (at < numbers.size) {
                if (at + 2 > numbers.size) return null
                val count = numbers[at].toInt()
                val opens = numbers[at + 1].toInt()
                at += 2
                if (count < 2 || count > (numbers.size - at) / 3) return null
                val points = List(count) { Point(numbers[at + it * 3], numbers[at + it * 3 + 1], numbers[at + it * 3 + 2]) }
                at += count * 3
                if (points.any { !(it.x.isFinite() && it.y.isFinite() && it.z.isFinite()) }) return null
                runs += Run(points, opens and 1 != 0, opens and 2 != 0)
            }
            return Tunnels3D(runs, openings(openings) ?: openingsOf(runs))
        }

        /** The level way across [line] at each point, to the right of it (`Map3DMesh.acrossDirections`). */
        fun acrossDirections(line: List<Point>): List<Point> {
            val ways = line.zipWithNext { a, b -> Point(b.x - a.x, 0f, b.z - a.z).normalized }
            var fallback = ways.firstNotNullOfOrNull { it } ?: Point(0f, 0f, -1f)
            return line.indices.map { index ->
                val before = ways.getOrNull(index - 1)
                val after = ways.getOrNull(index)
                val way = ((before ?: after ?: fallback) + (after ?: before ?: fallback)).normalized ?: fallback
                fallback = way
                Point(-way.z, 0f, way.x)
            }
        }
    }
}
