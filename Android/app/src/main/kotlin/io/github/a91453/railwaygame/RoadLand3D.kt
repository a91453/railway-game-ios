package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DRoadBedEngine.BaseMapInput
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Bounds
import io.github.a91453.railwaygame.Map3DRoadBedEngine.BridgeInput
import io.github.a91453.railwaygame.Map3DRoadBedEngine.CHUNK_SIZE
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Dir
import io.github.a91453.railwaygame.Map3DRoadBedEngine.GroundRoad
import io.github.a91453.railwaygame.Map3DRoadBedEngine.LAND_CELL_LENGTH
import io.github.a91453.railwaygame.Map3DRoadBedEngine.METRE
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Mesh
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Road
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadBed
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Trenches
import io.github.a91453.railwaygame.Map3DRoadBedEngine.WorldRegion
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Decision 2403: GameCoreC's roads laid in the land as iOS lays its map's. GameCoreC draws each
 * as one straight strip between the ground's heights at its two ends, so a hill between them lies
 * over it. Here [Map3DRoadBedEngine] gives each a bed that follows the ground, the ground is cut
 * open along it with walls where it is higher or lower ([solids]), and from afar the chunks that
 * were cut draw their simple ground ([Map3DFarGroundEngine], [Ground.far]). On roads that run on
 * decks stand [Map3DRoadParapetLampsEngine]'s lamps and lie the decks' expansion joints.
 *
 * Built off the main thread; nothing here is Filament's, and no rule reads it.
 */
internal class RoadLand3D private constructor(
    /** What GameCoreC's mesh still draws: all but its roads and the ground of the cut chunks. */
    val landIndices: ByteBuffer,
    val landIndexCount: Int,
    val grounds: List<Ground>,
    /** Walls, the roads' sides, the ground left at the cut chunks' edges, lamps and joints. */
    val solids: PackedMesh3D?,
    /** The roads' surfaces. */
    val roads: PackedMesh3D?,
    val avenues: List<Avenue>,
    val lampCount: Int,
    val jointCount: Int,
) {
    /** A 512 m chunk whose ground is cut: as it is, and simple ([far], `null` where that is no simpler). */
    class Ground(val key: ChunkKey, val near: PackedMesh3D, val far: PackedMesh3D?) {
        val centreX: Float get() = (key.column + 0.5f) * CHUNK_SIZE
        val centreZ: Float get() = (key.row + 0.5f) * CHUNK_SIZE
    }

    /** A straight road from (ax, az) to (bx, bz), its surface at [heights] over the metres [along] it. */
    class Avenue(
        val ax: Float, val az: Float, val bx: Float, val bz: Float, val half: Float, val along: FloatArray, val heights: FloatArray,
    ) {
        fun heightAt(metres: Float): Float {
            var next = 1
            while (next < along.size - 1 && along[next] < metres) next += 1
            val span = along[next] - along[next - 1]
            val share = if (span > 0f) ((metres - along[next - 1]) / span).coerceIn(0f, 1f) else 0f
            return heights[next - 1] + (heights[next] - heights[next - 1]) * share
        }
    }

    /** One of GameCoreC's: its top's square, and the first of its [BEAM_VERTICES] vertices. */
    private class Drawn(val ax: Double, val az: Double, val bx: Double, val bz: Double, val half: Double, val top: Int, val side: Int, val first: Int) {
        val length = hypot(bx - ax, bz - az)
        val dirX = (bx - ax) / length
        val dirZ = (bz - az) / length

        fun x(along: Double, across: Double = 0.0): Double = ax + dirX * along - dirZ * across
        fun z(along: Double, across: Double = 0.0): Double = az + dirZ * along + dirX * across

        /**
         * The middles of the carriageways it is laid as, metres to its right: as many of the widest
         * bed the engine has as cover it whole, side by side.
         */
        val lanes: List<Double> = run {
            val bed = min(HALF, half)
            val count = max(1, ceil(half / bed - 1e-3).toInt())
            List(count) { if (count == 1) 0.0 else -half + bed + it * (2 * half - 2 * bed) / (count - 1) }
        }
    }

    companion object {
        private const val BYTES = Scene3DMeshWriter.STRIDE

        /** `Scene3DMesh.addBeam`: a top and two sides. */
        private const val BEAM_VERTICES = 12

        /** What GameCoreC's avenues are laid as: iOS's widest road with pavements, 17 m across with them. */
        private val KIND = RoadKind.TRUNK
        private val HALF = Map3DRoadBedEngine.half(KIND, false)

        /** The bed finds its roads by pieces no longer than this, metres. */
        private const val PIECE = 400.0

        /** How far down a road's sides go where no wall stands, and how far in from them, metres. */
        private const val SIDE = 0.8f
        private const val INSET = 0.02f

        /** A wall across a road's end, metres: from under its bed to over the ground, as a cut's. */
        private const val END_FOOT = 0.15f
        private const val END_CREST = 0.08f
        private const val END_STEP = 4.0

        /** Smaller pieces of ground than this are not drawn, square metres. */
        private const val LEAST_AREA = 1e-3

        private const val SQUARE = LAND_CELL_LENGTH / METRE

        /**
         * [land]'s roads laid in its ground, with [elevated] ones' lamps and joints; `null` with no road,
         * or a land whose ground cannot be read, and it is then drawn as GameCoreC made it.
         */
        fun of(land: Scene3DMeshData): RoadLand3D? =
            of(land.vertices, land.vertexCount, land.indices, land.indexCount, land.roadIndexCount, land.elevatedRoads)

        fun of(
            vertices: ByteBuffer, vertexCount: Int, indices: ByteBuffer, indexCount: Int, roadIndexCount: Int,
            elevated: List<Road> = emptyList(),
        ): RoadLand3D? {
            val data = vertices.duplicate().order(ByteOrder.nativeOrder())
            val terrain = TerrainHeights3D.of(vertices, vertexCount) ?: return null
            val drawn = if (roadIndexCount > 0) read(data, vertexCount) else emptyList()
            if (drawn.isEmpty() && elevated.isEmpty()) return null
            return Layer(data, vertexCount, indices.duplicate().order(ByteOrder.nativeOrder()), indexCount, terrain, drawn, elevated).lay()
        }

        /** The roads in the mesh: a top, all of it `RGVertexSurface.road`, and its two sides after it. */
        private fun read(data: ByteBuffer, vertexCount: Int): List<Drawn> {
            val count = min(vertexCount, data.limit() / BYTES)
            fun number(vertex: Int, axis: Int) = data.getFloat(vertex * BYTES + axis * 4).toDouble()
            val roads = ArrayList<Drawn>()
            var at = 0
            while (at + BEAM_VERTICES <= count) {
                if ((0..3).any { data.get((at + it) * BYTES + 32).toInt() != Scene3DMeshWriter.SURF_ROAD }) {
                    at += 1
                    continue
                }
                fun middle(one: Int, other: Int, axis: Int) = (number(at + one, axis) + number(at + other, axis)) / 2
                val road = Drawn(
                    middle(0, 1, 0), middle(0, 1, 2), middle(3, 2, 0), middle(3, 2, 2),
                    half = hypot(number(at + 1, 0) - number(at, 0), number(at + 1, 2) - number(at, 2)) / 2,
                    top = data.getInt(at * BYTES + 20), side = data.getInt((at + 4) * BYTES + 20), first = at,
                )
                if (road.length.isFinite() && road.length > 1 && road.half > 1) roads += road
                at += BEAM_VERTICES
            }
            return roads
        }

        /** Engine colours are already red in the lowest byte; its textures' layers become the material's surfaces. */
        internal fun append(mesh: Mesh, to: Scene3DMeshWriter) {
            val first = to.vertexCount
            for (v in mesh.vertices) {
                val surface = when {
                    v.layer == Map3DRoadParapetLampsEngine.VERTEX_GLOWING -> Map3DShaderContract.SURF_GLOWING
                    v.layer == Map3DRoadBedEngine.Surface.VERTEX_ROAD -> Scene3DMeshWriter.SURF_ROAD
                    v.layer == Map3DRoadBedEngine.Surface.VERTEX_ROAD_MARKING -> Map3DShaderContract.SURF_ROAD_MARKING
                    v.layer >= 0f && v.layer.toInt() % Map3DRoadBedEngine.Surface.DETAIL_STEP == Map3DRoadBedEngine.Surface.CONCRETE -> Scene3DMeshWriter.SURF_CONCRETE
                    else -> Scene3DMeshWriter.SURF_PLAIN
                }
                to.vertex(v.x, v.y, v.z, SantaSleighMesh.tangent(v.nx, v.ny, v.nz), v.color.toInt(), v.u, v.v, surface)
            }
            for (at in 0 until mesh.indices.size - 2 step 3) {
                to.triangle(first + mesh.indices[at].toInt(), first + mesh.indices[at + 1].toInt(), first + mesh.indices[at + 2].toInt())
            }
        }
    }

    /** One laying: the state [of] works on. */
    private class Layer(
        private val data: ByteBuffer, private val vertexCount: Int, private val indices: ByteBuffer, private val indexCount: Int,
        private val terrain: TerrainHeights3D, private val drawn: List<Drawn>, private val elevated: List<Road>,
    ) {
        private val solids = Scene3DMeshWriter()
        private val roads = Scene3DMeshWriter()

        /** The ground, held at the land's edge past it. */
        private fun ground(x: Float, z: Float): Float =
            terrain.heightAt(x.toDouble().coerceIn(terrain.minX.toDouble(), terrain.maxX), z.toDouble().coerceIn(terrain.minZ.toDouble(), terrain.maxZ)).toFloat()

        fun lay(): RoadLand3D {
            val laid = drawn.flatMap { road ->
                road.lanes.map { across ->
                    val pieces = max(1, ceil(road.length / PIECE).toInt())
                    val points = List(pieces + 1) { Map3DRoadBedEngine.Point(road.x(road.length * it / pieces, across), road.z(road.length * it / pieces, across)) }
                    Road(KIND, isRamp = false, points = points, bounds = EVERYWHERE, oneway = true)
                }
            }
            val decks = elevated.filter { it.points.size >= 2 && it.bridgeLevel > 0 }
            val all = laid + elevated.filter { it.points.size >= 2 && it.bridgeLevel == 0 }
            val map = BaseMapInput(
                roads = all + decks,
                groundRoads = all.map { GroundRoad(it.kind, it.points, it.isRamp) },
                bridges = decks.map { BridgeInput(it.kind, it.bridgeLevel, it.points, it.isRamp) },
            )
            val beds = Map3DRoadBedEngine.Builder(region = WORLD, drawnGround = ::ground)
            beds.roadBed = beds.buildRoadBed(map)
            beds.addRoadBedWalls(all)
            for (mesh in beds.meshes.values) append(mesh, solids)
            val avenues = drawn.map { surface(it, beds.roadBed) }
            val lit = decks(map, decks, beds.roadBed)
            val (kept, grounds) = cut(beds.roadBed.cuts)
            return RoadLand3D(
                landIndices = kept.first, landIndexCount = kept.second, grounds = grounds,
                solids = solids.mesh("road_walls"), roads = roads.mesh("roads"), avenues = avenues, lampCount = lit.first, jointCount = lit.second,
            )
        }

        // region The roads

        /** [road]'s surface over its bed, its sides, and walls across its ends where the ground is higher there. */
        private fun surface(road: Drawn, bed: RoadBed): Avenue {
            val way = Dir(road.dirX, road.dirZ)
            fun level(along: Double, across: Double): Float {
                val x = road.x(along, across)
                val z = road.z(along, across)
                return (bed.level(Map3DRoadBedEngine.Point(x, z), way, onDeck = false) ?: ground(x.toFloat(), z.toFloat())) + KIND.lift()
            }
            // Where any of its carriageways' beds turns.
            val turns = sortedSetOf(0.0, road.length)
            for (piece in bed.pieces) {
                val p = piece.points.first()
                val q = piece.points.last()
                val from = (p.x - road.ax) * road.dirX + (p.z - road.az) * road.dirZ
                val across = (p.z - road.az) * road.dirX - (p.x - road.ax) * road.dirZ
                val isOwn = !piece.onBridge && abs(from) < 0.1 && road.lanes.any { abs(it - across) < 0.1 } &&
                    abs((q.x - road.ax) * road.dirX + (q.z - road.az) * road.dirZ - road.length) < 0.1
                if (isOwn) for (at in piece.along) if (at > 0.5 && at < road.length - 0.5) turns += at
            }
            val stations = ArrayList<Double>()
            for (at in turns) if (stations.isEmpty() || at - stations.last() > 0.25 || at == road.length) stations += at
            // Across it: its edges at the outer carriageways' heights, and each one's middle.
            val places = listOf(-road.half) + road.lanes + road.half
            val lanes = listOf(road.lanes.first()) + road.lanes + road.lanes.last()
            val heights = stations.map { at -> lanes.map { level(at, it) } }
            fun corner(station: Int, place: Int, down: Float = 0f, inset: Float = 0f): Point {
                val across = places[place] - if (place == 0) -inset.toDouble() else inset.toDouble()
                return Point(road.x(stations[station], across).toFloat(), heights[station][place] - down, road.z(stations[station], across).toFloat())
            }
            val right = Point(-road.dirZ.toFloat(), 0f, road.dirX.toFloat())
            for (station in 0 until stations.size - 1) {
                for (place in 0 until places.size - 1) {
                    roads.quad(
                        corner(station, place), corner(station, place + 1), corner(station + 1, place + 1), corner(station + 1, place),
                        UP, road.top, Scene3DMeshWriter.SURF_ROAD,
                    )
                }
                for ((place, out) in listOf(0 to right * -1f, places.size - 1 to right)) {
                    solids.quad(
                        corner(station, place, SIDE, INSET), corner(station + 1, place, SIDE, INSET), corner(station + 1, place, 0f, INSET), corner(station, place, 0f, INSET),
                        out, road.side, Scene3DMeshWriter.SURF_PLAIN,
                    )
                }
            }
            for ((along, inward) in listOf(0.0 to 1f, road.length to -1f)) closeEnd(road, along, inward, ::level)
            // Its cars run by its middle carriageways' height, or the one's right of it.
            val middle = lanes.size / 2
            return Avenue(
                road.ax.toFloat(), road.az.toFloat(), road.bx.toFloat(), road.bz.toFloat(), road.half.toFloat(),
                FloatArray(stations.size) { stations[it].toFloat() },
                FloatArray(stations.size) { (heights[it][middle] + heights[it][lanes.size - 1 - middle]) / 2 },
            )
        }

        /** Where the ground is over [road]'s bed at its end [along] it: a face from under the one to over the other. */
        private fun closeEnd(road: Drawn, along: Double, inward: Float, level: (Double, Double) -> Float) {
            val steps = max(1, ceil(2 * road.half / END_STEP).toInt())
            val facing = Point(road.dirX.toFloat() * inward, 0f, road.dirZ.toFloat() * inward)
            val feet = List(steps + 1) { step ->
                val across = -road.half + 2 * road.half * step / steps
                val x = road.x(along, across).toFloat()
                val z = road.z(along, across).toFloat()
                Triple(Point(x, 0f, z), level(along, road.lanes.minBy { abs(it - across) }) - KIND.lift(), ground(x, z))
            }
            for ((a, b) in feet.zipWithNext()) {
                if (a.third <= a.second && b.third <= b.second) continue
                fun at(p: Point, y: Float) = Point(p.x, y, p.z)
                solids.quad(
                    at(a.first, a.second - END_FOOT), at(b.first, b.second - END_FOOT),
                    at(b.first, max(b.third + END_CREST, b.second)), at(a.first, max(a.third + END_CREST, a.second)),
                    facing, WALL, Scene3DMeshWriter.SURF_CONCRETE,
                )
            }
        }

        /** The lamps on [decks]' parapets and their expansion joints: how many of each. */
        private fun decks(map: BaseMapInput, decks: List<Road>, bed: RoadBed): Pair<Int, Int> {
            if (decks.isEmpty()) return 0 to 0
            val bridges = Map3DRoadBridgeBuilderEngine.Builder(drawnGround = ::ground, roadBed = bed)
            bridges.roadBridges = bridges.bridgeDecks(map)
            val lamps = Map3DRoadParapetLampsEngine.Builder(bridges).lamps(decks)
            for (mesh in Map3DRoadParapetLampsEngine.meshes(lamps).values) append(mesh, solids)
            val joints = bridges.expansionJoints(decks)
            for (joint in joints) {
                val corners = joint.corners.map { Point(it.x, it.y, it.z) }
                if (corners.size != 4) continue
                solids.quad(corners[0], corners[1], corners[2], corners[3], UP, Map3DRoadBridgeBuilderEngine.JOINT_COLOUR.toInt(), Scene3DMeshWriter.SURF_PLAIN)
            }
            return lamps.size to joints.size
        }

        // endregion

        // region The ground

        /** What is left of GameCoreC's indices, and the ground of each chunk [cuts] go through. */
        private fun cut(cuts: Trenches): Pair<Pair<ByteBuffer, Int>, List<Ground>> {
            val chunks = LinkedHashSet<ChunkKey>()
            for (piece in cuts.pieces) {
                val low = chunk(piece.ring.minOf { it.x }, piece.ring.minOf { it.z })
                val high = chunk(piece.ring.maxOf { it.x }, piece.ring.maxOf { it.z })
                for (row in low.row..high.row) for (column in low.column..high.column) chunks += ChunkKey(column, row)
            }
            val near = LinkedHashMap<ChunkKey, Scene3DMeshWriter>()
            val watered = HashSet<ChunkKey>()
            val kept = ByteBuffer.allocateDirect(indexCount * Int.SIZE_BYTES).order(ByteOrder.nativeOrder())
            val gone = drawn.map { it.first until it.first + BEAM_VERTICES }
            val ground = TerrainHeights3D.VERTEX_COUNT
            for (triangle in 0 until indexCount / 3) {
                val at = IntArray(3) { indices.getInt((triangle * 3 + it) * Int.SIZE_BYTES) }
                if (gone.any { at[0] in it }) continue
                val touched = if (at[0] < ground && chunks.isNotEmpty()) touched(at, chunks) else emptyList()
                if (touched.isEmpty()) {
                    for (index in at) kept.putInt(index)
                    continue
                }
                val whole = Face(at)
                if (whole.isWater) watered += touched
                var outside = listOf(whole.corners)
                for (key in touched) {
                    val box = square(key)
                    val inside = Polygons.common(whole.corners, box)
                    if (Polygons.area(inside) < LEAST_AREA) continue
                    outside = outside.flatMap { Polygons.without(it, box) }
                    var left = listOf(inside)
                    for (piece in cuts.piecesInBox(inside.minOf { it.x }, inside.minOf { it.z }, inside.maxOf { it.x }, inside.maxOf { it.z })) {
                        left = left.flatMap { Polygons.without(it, cuts.pieces[piece].ring) }
                    }
                    val writer = near.getOrPut(key) { Scene3DMeshWriter() }
                    for (polygon in left) whole.draw(polygon, writer)
                }
                for (polygon in outside) whole.draw(polygon, solids)
            }
            kept.flip()
            val simple = simple(cuts, near.mapValues { it.value.indexCount })
            val grounds = near.mapNotNull { (key, writer) ->
                val far = if (key in watered || !isWithinLand(key)) null else simple.mesh(key)?.let(::simpleGround)
                writer.mesh("ground_cut")?.let { Ground(key, it, far) }
            }
            return (kept to kept.limit() / Int.SIZE_BYTES) to grounds
        }

        private fun touched(at: IntArray, chunks: Set<ChunkKey>): List<ChunkKey> {
            fun number(axis: Int) = at.map { data.getFloat(it * BYTES + axis * 4).toDouble() }
            val xs = number(0)
            val zs = number(2)
            val low = chunk(xs.min(), zs.min())
            // A square that ends where a chunk begins is not in it.
            val high = chunk(xs.max() - 1e-6, zs.max() - 1e-6)
            return (low.row..high.row).flatMap { row -> (low.column..high.column).map { ChunkKey(it, row) } }.filter { it in chunks }
        }

        private fun isWithinLand(key: ChunkKey): Boolean =
            key.column * CHUNK_SIZE >= terrain.minX && (key.column + 1) * CHUNK_SIZE <= terrain.maxX &&
                key.row * CHUNK_SIZE >= terrain.minZ && (key.row + 1) * CHUNK_SIZE <= terrain.maxZ

        private fun simple(cuts: Trenches, counts: Map<ChunkKey, Int>): Map3DFarGroundEngine.Builder {
            fun squares(from: Double, to: Double) = ceil(from / SQUARE).toInt() until floor(to / SQUARE).toInt()
            return Map3DFarGroundEngine.Builder(
                rows = squares(terrain.minZ.toDouble(), terrain.maxZ), columns = squares(terrain.minX.toDouble(), terrain.maxX),
                indexCounts = counts, cuts = Map3DFarGroundEngine.Cuts(roadBed = cuts),
            ) { row, column -> ground((column * SQUARE).toFloat(), (row * SQUARE).toFloat()) }
        }

        /** The engine's simple ground in the colours GameCoreC gave this one. */
        private fun simpleGround(mesh: Mesh): PackedMesh3D? {
            val writer = Scene3DMeshWriter()
            for (v in mesh.vertices) {
                writer.vertex(v.x, v.y, v.z, SantaSleighMesh.tangent(v.nx, v.ny, v.nz), colourAt(v.x, v.z), v.x, v.z, Scene3DMeshWriter.SURF_PLAIN)
            }
            for (at in 0 until mesh.indices.size step 3) writer.triangle(mesh.indices[at].toInt(), mesh.indices[at + 1].toInt(), mesh.indices[at + 2].toInt())
            return writer.mesh("ground_simple")
        }

        private fun colourAt(x: Float, z: Float): Int = data.getInt(terrain.cellVertex(x, z) * BYTES + 20)

        /** One triangle of the ground: its plane, and what its pieces are drawn with. */
        private inner class Face(at: IntArray) {
            val corners = at.map { Map3DRoadBedEngine.Point(data.getFloat(it * BYTES).toDouble(), data.getFloat(it * BYTES + 8).toDouble()) }
            private val heights = at.map { data.getFloat(it * BYTES + 4).toDouble() }
            private val tangent = ShortArray(4) { data.getShort(at[0] * BYTES + 12 + it * 2) }
            private val colour = data.getInt(at[0] * BYTES + 20)
            private val meta = data.getInt(at[0] * BYTES + 32)
            val isWater = meta and 0xFF == 1
            private val denominator = cross(corners[0], corners[1], corners[2])

            private fun height(p: Map3DRoadBedEngine.Point): Float {
                val b = cross(corners[0], p, corners[2]) / denominator
                val c = cross(corners[0], corners[1], p) / denominator
                return (heights[0] + (heights[1] - heights[0]) * b + (heights[2] - heights[0]) * c).toFloat()
            }

            fun draw(polygon: List<Map3DRoadBedEngine.Point>, to: Scene3DMeshWriter) {
                if (Polygons.area(polygon) < LEAST_AREA) return
                val first = polygon.map { to.vertex(it.x.toFloat(), height(it), it.z.toFloat(), tangent, colour, it.x.toFloat(), it.z.toFloat(), meta) }.first()
                for (next in 1 until polygon.size - 1) to.triangle(first, first + next, first + next + 1)
            }
        }

        // endregion

        private companion object {
            val UP = Point(0f, 1f, 0f)
            val WALL = Map3DRoadBedEngine.Color.CONCRETE.toInt()

            /** Farther than any land goes, metres and world units. */
            val EVERYWHERE = Bounds(-1e6, -1e6, 1e6, 1e6)
            val WORLD = WorldRegion(-6.4e7, -6.4e7, 6.4e7, 6.4e7)

            fun chunk(x: Double, z: Double) = ChunkKey(floor(x / CHUNK_SIZE).toInt(), floor(z / CHUNK_SIZE).toInt())

            fun square(key: ChunkKey): List<Map3DRoadBedEngine.Point> {
                val x = key.column * CHUNK_SIZE.toDouble()
                val z = key.row * CHUNK_SIZE.toDouble()
                return listOf(
                    Map3DRoadBedEngine.Point(x, z), Map3DRoadBedEngine.Point(x, z + CHUNK_SIZE),
                    Map3DRoadBedEngine.Point(x + CHUNK_SIZE, z + CHUNK_SIZE), Map3DRoadBedEngine.Point(x + CHUNK_SIZE, z),
                )
            }

            fun cross(o: Map3DRoadBedEngine.Point, a: Map3DRoadBedEngine.Point, b: Map3DRoadBedEngine.Point): Double =
                (a.x - o.x) * (b.z - o.z) - (a.z - o.z) * (b.x - o.x)
        }
    }

    /** Flat polygons that bulge everywhere, seen from above; each keeps the way it goes round. */
    internal object Polygons {
        private const val ON = 1e-7

        fun area(ring: List<Map3DRoadBedEngine.Point>): Double = abs(signed(ring))

        private fun signed(ring: List<Map3DRoadBedEngine.Point>): Double {
            var sum = 0.0
            for (index in ring.indices) {
                val a = ring[index]
                val b = ring[(index + 1) % ring.size]
                sum += a.x * b.z - b.x * a.z
            }
            return sum / 2
        }

        /** [ring] on the side of the line from [a] to [b] that [side] is (1 left as x turns to z), and on the other. */
        private fun split(ring: List<Map3DRoadBedEngine.Point>, a: Map3DRoadBedEngine.Point, b: Map3DRoadBedEngine.Point, side: Double):
            Pair<List<Map3DRoadBedEngine.Point>, List<Map3DRoadBedEngine.Point>> {
            val length = hypot(b.x - a.x, b.z - a.z)
            if (!(length > 0)) return ring to emptyList()
            val inside = ArrayList<Map3DRoadBedEngine.Point>()
            val outside = ArrayList<Map3DRoadBedEngine.Point>()
            fun off(p: Map3DRoadBedEngine.Point) = ((b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x)) / length * side
            for (index in ring.indices) {
                val p = ring[index]
                val q = ring[(index + 1) % ring.size]
                val from = off(p)
                val to = off(q)
                if (from >= -ON) inside += p
                if (from <= ON) outside += p
                if ((from > ON && to < -ON) || (from < -ON && to > ON)) {
                    val share = from / (from - to)
                    val on = Map3DRoadBedEngine.Point(p.x + (q.x - p.x) * share, p.z + (q.z - p.z) * share)
                    inside += on
                    outside += on
                }
            }
            return inside to outside
        }

        /** What of [ring] is in [other]. */
        fun common(ring: List<Map3DRoadBedEngine.Point>, other: List<Map3DRoadBedEngine.Point>): List<Map3DRoadBedEngine.Point> {
            val side = if (signed(other) >= 0) 1.0 else -1.0
            var left = ring
            for (index in other.indices) {
                left = split(left, other[index], other[(index + 1) % other.size], side).first
                if (left.size < 3) return emptyList()
            }
            return left
        }

        /** What of [ring] is not in [other], in pieces. */
        fun without(ring: List<Map3DRoadBedEngine.Point>, other: List<Map3DRoadBedEngine.Point>): List<List<Map3DRoadBedEngine.Point>> {
            if (area(common(ring, other)) < 1e-6) return listOf(ring)
            val side = if (signed(other) >= 0) 1.0 else -1.0
            val pieces = ArrayList<List<Map3DRoadBedEngine.Point>>()
            var left = ring
            for (index in other.indices) {
                val (inside, outside) = split(left, other[index], other[(index + 1) % other.size], side)
                if (outside.size >= 3 && area(outside) > 1e-6) pieces += outside
                left = inside
                if (left.size < 3) break
            }
            return pieces
        }
    }
}
