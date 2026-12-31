package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine.Bounds
import io.github.a91453.railwaygame.Map3DRoadBedEngine.BridgeInput
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DRoadBedEngine.GroundRoad
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Point
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Road
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import java.io.IOException
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Decision 2423: where the world lies on the Earth ([world]) and the 3D
 * scene's own origin in world units. The scene's metres run x east and z
 * south of that origin.
 */
internal data class BaseMapFrame(val world: RealTrainMotionEngine.WorldFrame, val originX: Double, val originY: Double) {
    /** What the tiles are laid by, as `Map3DBaseMap.init(tiles:frame:region:originX:originY:names:)` works it out, step by step. */
    internal inner class Projection {
        private val latitude = world.anchor.latitude.toDouble() / UNITS_PER_DEGREE
        val pointsPerMetre = WORLD_POINTS / (2.0 * Math.PI * EARTH_RADIUS * SwiftMath.cos(latitude * Math.PI / 180.0))
        val anchorX = mercatorX(world.anchor.longitude.toDouble() / UNITS_PER_DEGREE)
        val anchorY = mercatorY(latitude)

        // How far the anchor lies east and south of the scene's origin, metres.
        val shiftX = (world.middleX - originX) / METRE
        val shiftZ = (world.middleY - originY) / METRE

        /** The tile's column at [sceneX], off the map's edges too: below 0, or past the last. */
        fun column(sceneX: Double): Int = tile(sceneX, shiftX, anchorX)

        /** The tile's row at [sceneZ], from the north. */
        fun row(sceneZ: Double): Int = tile(sceneZ, shiftZ, anchorY)

        private fun tile(scene: Double, shift: Double, anchor: Double): Int =
            SwiftMath.floorInt(((scene - shift) * pointsPerMetre + anchor) / TILE_POINTS)
    }

    internal companion object {
        /** World units a metre. */
        const val METRE = 64.0
        const val TILE_POINTS = RealTrainMotionEngine.WORLD_POINTS / (1 shl RealRoadMap3D.ZOOM)
        private const val WORLD_POINTS = RealTrainMotionEngine.WORLD_POINTS
        private const val EARTH_RADIUS = RealTrainMotionEngine.EARTH_RADIUS_METRES
        private const val UNITS_PER_DEGREE = 10_000_000.0

        /** `RealWorldFrame.mercatorX`; [RealTrainMotionEngine.WorldFrame] keeps its own to itself. */
        fun mercatorX(longitude: Double): Double = (longitude + 180.0) / 360.0 * WORLD_POINTS

        /** `RealWorldFrame.mercatorY`: southward, as the tiles' rows and the scene's z. */
        fun mercatorY(latitude: Double): Double {
            val sine = SwiftMath.sin(latitude * Math.PI / 180.0)
            return (0.5 - StrictMath.log((1.0 + sine) / (1.0 - sine)) / (4.0 * Math.PI)) * WORLD_POINTS
        }
    }
}

/**
 * Decision 2423: the base map's roads round a scene, for the elevated roads
 * of the 3D map: the port of what `Map3DBaseMap` (iOS) reads of the tiles'
 * `transportation`, `water` and `waterway`. The land's cover and the roads'
 * names are not read. Nothing calls it yet.
 */
internal class RealRoadMap3D private constructor(
    val input: Map3DRoadBedEngine.BaseMapInput,
    /** Tiles that could not be read; they are left out, as on iOS. A tile no archive has is not one. */
    val brokenTiles: Int,
) {
    /**
     * Where no building may stand: [CORRIDOR_STRIDE] floats each, a stretch's
     * two ends (x, z, x, z) and half the road's width, scene metres. Every
     * bridge, and then the roads on the ground that a bridge's open end comes
     * down onto, [APPROACH] metres along them.
     */
    fun corridors(): FloatArray {
        val out = Corridors()
        for (bridge in input.bridges) {
            val half = Map3DRoadBridgeBuilderEngine.half(bridge.kind, bridge.isRamp)
            for (index in 1 until bridge.points.size) out.add(bridge.points[index - 1], bridge.points[index], half)
        }
        approaches(out)
        return out.toArray()
    }

    /** The ground roads on from the bridges' open ends, found as the ramps down from them are ([Map3DRoadBridgeBuilderEngine.RoadBridges.rampWays]). */
    private fun approaches(out: Corridors) {
        val grounds = input.groundRoads
        val ends = openEnds(input.bridges)
        if (ends.isEmpty() || grounds.isEmpty()) return
        val roads = Map3DRoadBridgeBuilderEngine.RoadBridges(grounds = grounds)
        for ((number, road) in grounds.withIndex()) {
            for ((index, p) in road.points.withIndex()) {
                squares(p, p) { roads.groundPoints.getOrPut(it) { mutableListOf() }.add(Map3DRoadBridgeBuilderEngine.RoadSegRef(number, index)) }
            }
        }
        // How much of each segment is within reach, from its first point and from its last: 0...1 each.
        val covered = java.util.TreeMap<Long, DoubleArray>()
        for ((end, outward) in ends) {
            for (way in roads.rampWays(end, outward, APPROACH).ways) {
                val length = abs(way.to - way.from)
                val share = if (length > 0.0) minOf((APPROACH - minOf(way.from, way.to)) / length, 1.0) else 1.0
                val kept = covered.getOrPut(way.road.toLong() shl 32 or way.index.toLong()) { DoubleArray(2) }
                val side = if (way.from <= way.to) 0 else 1
                kept[side] = maxOf(kept[side], share)
            }
        }
        for ((key, share) in covered) {
            val road = grounds[(key shr 32).toInt()]
            val index = key.toInt()
            val a = road.points[index - 1]
            val b = road.points[index]
            val half = Map3DRoadBridgeBuilderEngine.half(road.kind, road.isRamp)
            fun at(t: Double) = Point(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t)
            if (share[0] + share[1] >= 1.0) {
                out.add(a, b, half)
            } else {
                if (share[0] > 0.0) out.add(a, at(share[0]), half)
                if (share[1] > 0.0) out.add(at(1.0 - share[1]), b, half)
            }
        }
    }

    private class Corridors {
        private var values = FloatArray(1_024)
        private var used = 0

        fun add(a: Point, b: Point, half: Float) {
            if (used + CORRIDOR_STRIDE > values.size) values = values.copyOf(values.size * 2)
            for (value in floatArrayOf(a.x.toFloat(), a.z.toFloat(), b.x.toFloat(), b.z.toFloat(), half)) values[used++] = value
        }

        fun toArray(): FloatArray = values.copyOf(used)
    }

    companion object {
        /** The base map's most detailed zoom, the only one with every road (`BaseMapTiles.zoom`). */
        const val ZOOM = 14

        /** How far round the region the bridges, and the ground roads they cross, are read, metres (`Map3DBaseMap.bridgeReach`). */
        const val BRIDGE_REACH = 510.0

        /** How far apart along a bridge its points over water are looked for, metres (`Map3DBaseMap.wetSpacing`). */
        const val WET_SPACING = 10.0

        /** How far along the ground a bridge's way down reaches, metres: a storey of 9 m at 5 %. */
        const val APPROACH = 180.0

        /** The floats of one of [corridors]. */
        const val CORRIDOR_STRIDE = 5

        /** The least a tunnel's end lies inside its tile to be where it opens and no cut, metres. */
        private const val TILE_MARGIN = 0.5
        private const val LAST_TILE = (1 shl ZOOM) - 1
        private val LAYERS = setOf("water", "waterway", "transportation")

        /**
         * The roads over [region] (world units) and the bridges round it, in
         * the metres of [frame]'s scene. [archives] in order: the first that
         * has a tile gives it. Off the main thread.
         */
        fun read(archives: List<PmtilesArchive>, frame: BaseMapFrame, region: RealTrainMotionEngine.WorldRegion): RealRoadMap3D {
            val projection = frame.Projection()
            val drawn = Bounds(
                (region.minX - frame.originX) / BaseMapFrame.METRE, (region.minY - frame.originY) / BaseMapFrame.METRE,
                (region.maxX - frame.originX) / BaseMapFrame.METRE, (region.maxY - frame.originY) / BaseMapFrame.METRE,
            )
            val drawnColumns = projection.column(drawn.minX)..projection.column(drawn.maxX)
            val drawnRows = projection.row(drawn.minZ)..projection.row(drawn.maxZ)
            // No archive has a tile off the map's edges.
            val columns = maxOf(projection.column(drawn.minX - BRIDGE_REACH), 0)..minOf(projection.column(drawn.maxX + BRIDGE_REACH), LAST_TILE)
            val rows = maxOf(projection.row(drawn.minZ - BRIDGE_REACH), 0)..minOf(projection.row(drawn.maxZ + BRIDGE_REACH), LAST_TILE)
            val found = Found()
            var broken = 0
            for (row in rows) {
                for (column in columns) {
                    val tile = try {
                        val bytes = archives.firstNotNullOfOrNull { it.tile(ZOOM, column, row) } ?: continue
                        VectorTile.read(bytes, LAYERS).also { read ->
                            if (read.layers.values.any { it.extent <= 0 }) throw BrokenTilesException("a tile of no size")
                        }
                    } catch (_: IOException) {
                        broken += 1
                        continue
                    }
                    found.add(tile, TilePlace(projection, column, row), drawn.takeIf { column in drawnColumns && row in drawnRows })
                }
            }
            return RealRoadMap3D(Map3DRoadBedEngine.BaseMapInput(found.roads, found.groundRoads, found.bridges, found.tunnelEnds), broken)
        }

        /** Where a tile lies in the scene. */
        private class TilePlace(private val projection: BaseMapFrame.Projection, column: Int, row: Int) {
            private val westX = (column.toDouble() * BaseMapFrame.TILE_POINTS - projection.anchorX) / projection.pointsPerMetre + projection.shiftX
            private val northZ = (row.toDouble() * BaseMapFrame.TILE_POINTS - projection.anchorY) / projection.pointsPerMetre + projection.shiftZ

            private fun scale(layer: VectorTile.Layer): Double = BaseMapFrame.TILE_POINTS / layer.extent.toDouble() / projection.pointsPerMetre

            fun bounds(layer: VectorTile.Layer): Bounds {
                val span = layer.extent.toDouble() * scale(layer)
                return Bounds(westX, northZ, westX + span, northZ + span)
            }

            /** [part]'s x, y pairs in the scene's metres. */
            fun points(layer: VectorTile.Layer, part: IntArray): List<Point> {
                val scale = scale(layer)
                return List(part.size / 2) { Point(westX + part[2 * it].toDouble() * scale, northZ + part[2 * it + 1].toDouble() * scale) }
            }

            /** [feature]'s parts of two points or more. */
            fun lines(layer: VectorTile.Layer, feature: VectorTile.Feature): List<List<Point>> =
                feature.parts.filter { it.size >= 4 }.map { points(layer, it) }
        }

        /** What the tiles gave so far, in the order of their rows, columns and features. */
        private class Found {
            val roads = ArrayList<Road>()
            val groundRoads = ArrayList<GroundRoad>()
            val bridges = ArrayList<BridgeInput>()
            val tunnelEnds = ArrayList<Point>()

            /** [drawn] is the region's rectangle, `null` for a tile round it, which is read for its bridges and ground roads only. */
            fun add(tile: VectorTile, place: TilePlace, drawn: Bounds?) {
                val layer = tile.layers["transportation"] ?: return
                val square = place.bounds(layer)
                val water = tile.layers["water"]?.let { areas(it, place) }.orEmpty()
                val channels = tile.layers["waterway"]?.let { channels(it, place) }.orEmpty()
                val bounds = drawn?.let {
                    Bounds(maxOf(square.minX, it.minX), maxOf(square.minZ, it.minZ), minOf(square.maxX, it.maxX), minOf(square.maxZ, it.maxZ))
                }?.takeIf { it.minX < it.maxX && it.minZ < it.maxZ }
                val tunnels = ArrayList<List<Point>>()
                for (feature in layer.features) {
                    if (feature.kind != VectorTile.Kind.LINE) continue
                    val kind = roadKind(feature.string("class")) ?: continue
                    val lines = place.lines(layer, feature)
                    if (feature.string("brunnel") == "tunnel") {
                        tunnels += lines
                        continue
                    }
                    val level = bridgeLevel(feature)
                    val isRamp = isSet(feature, "ramp")
                    for (line in lines) {
                        for (run in parts(line, square)) {
                            if (level > 0) {
                                bridges.add(BridgeInput(kind, level, run, isRamp, wetPoints(run, water, channels)))
                            } else {
                                groundRoads.add(GroundRoad(kind, run, isRamp))
                            }
                        }
                        // Whole, past the tile's edge too: whoever lays it keeps it to its bounds.
                        if (bounds != null) roads.add(Road(kind, isRamp, line, bounds, level, isSet(feature, "oneway")))
                    }
                }
                if (bounds != null) tunnelEnds += openTunnelEnds(tunnels, square, bounds)
            }

            /** The tile's sea and rivers, not its lakes and ponds: a park's bridge lies low over them. */
            private fun areas(layer: VectorTile.Layer, place: TilePlace): List<List<List<Point>>> =
                layer.features.filter { it.kind == VectorTile.Kind.POLYGON && it.string("class") !in NO_WATER }
                    .flatMap(::polygons).map { rings -> rings.map { place.points(layer, it) } }

            private fun channels(layer: VectorTile.Layer, place: TilePlace): List<Map3DRealGroundEngine.Waterway> {
                val square = place.bounds(layer).let { Map3DRealGroundEngine.Bounds(it.minX, it.minZ, it.maxX, it.maxZ) }
                return layer.features.flatMap { feature ->
                    val kind = when (feature.string("class")) {
                        "river" -> Map3DRealGroundEngine.WaterwayKind.RIVER
                        "canal" -> Map3DRealGroundEngine.WaterwayKind.CANAL
                        else -> null
                    }
                    if (kind == null || feature.kind != VectorTile.Kind.LINE || feature.string("brunnel") == "tunnel") return@flatMap emptyList()
                    place.lines(layer, feature).map { line ->
                        Map3DRealGroundEngine.Waterway(kind, line.map { Map3DRealGroundEngine.Point2D(it.x, it.z) }, square)
                    }
                }
            }
        }

        private val NO_WATER = setOf("lake", "pond", "swimming_pool")

        /** Whether the tiles' number [key] is there and not 0; a word or a yes is no number. */
        private fun isSet(feature: VectorTile.Feature, key: String): Boolean = feature.number(key).let { it != null && it != 0.0 }

        /** Exact port of `Map3DBaseMap.roadKind(_:)`. */
        private fun roadKind(name: String?): RoadKind? = when (name) {
            "motorway" -> RoadKind.MOTORWAY
            "trunk" -> RoadKind.TRUNK
            "primary" -> RoadKind.PRIMARY
            "secondary" -> RoadKind.SECONDARY
            "tertiary" -> RoadKind.TERTIARY
            "minor" -> RoadKind.MINOR
            "service" -> RoadKind.SERVICE
            else -> null
        }

        /** Exact port of `Map3DBaseMap.bridgeLevel(_:)`: the tiles' `layer`, 1 to 5, on a bridge, 1 when it has none; 0 off one. */
        internal fun bridgeLevel(feature: VectorTile.Feature): Int {
            if (feature.string("brunnel") != "bridge") return 0
            val layer = feature.number("layer")?.takeIf { it.isFinite() } ?: return 1
            return SwiftMath.roundHalfAwayDouble(layer).coerceIn(1.0, 5.0).toInt()
        }

        /**
         * Exact port of `VectorTile.Feature.polygons`: each outer ring
         * (clockwise as drawn, y down: a positive area) with the inner rings
         * after it, which are its holes.
         */
        internal fun polygons(feature: VectorTile.Feature): List<List<IntArray>> {
            val polygons = ArrayList<ArrayList<IntArray>>()
            for (ring in feature.parts) {
                if (ring.size < 6) continue
                var area = 0L
                var x = ring[ring.size - 2].toLong()
                var y = ring[ring.size - 1].toLong()
                for (at in ring.indices step 2) {
                    area += x * ring[at + 1] - ring[at] * y
                    x = ring[at].toLong()
                    y = ring[at + 1].toLong()
                }
                if (area > 0 || area < 0 && polygons.isEmpty()) polygons.add(arrayListOf(ring)) else if (area < 0) polygons.last().add(ring)
            }
            return polygons
        }

        /** Exact port of `Map3DBaseMap.parts(of:in:)`: the runs of [points] inside [bounds]. */
        internal fun parts(points: List<Point>, bounds: Bounds): List<List<Point>> {
            val box = Map3DRealGroundEngine.Bounds(bounds.minX, bounds.minZ, bounds.maxX, bounds.maxZ)
            val flat = points.map { Map3DRealGroundEngine.Point2D(it.x, it.z) }
            val runs = ArrayList<ArrayList<Point>>()
            for (index in 1 until flat.size) {
                val (a, b) = Map3DRealGroundEngine.clipSegment(flat[index - 1], flat[index], box) ?: continue
                val last = runs.lastOrNull()?.last()
                if (last != null && abs(last.x - a.x) < 1e-6 && abs(last.z - a.z) < 1e-6) {
                    runs.last().add(Point(b.x, b.z))
                } else {
                    runs.add(arrayListOf(Point(a.x, a.z), Point(b.x, b.z)))
                }
            }
            return runs
        }

        /**
         * Exact port of `Map3DBaseMap.wetPoints(along:areas:waterways:)`: the
         * points of the line [points], every [WET_SPACING] metres from its
         * first round its bends, over water: in one of [areas] (an outer ring,
         * then its holes), or within half its width of a river or a canal of
         * [waterways]. [waterways] as [Map3DRealGroundEngine] has them:
         * [Map3DRoadBedEngine] has no waterway of its own.
         */
        internal fun wetPoints(points: List<Point>, areas: List<List<List<Point>>>, waterways: List<Map3DRealGroundEngine.Waterway>): List<Point> {
            if (points.size < 2 || areas.isEmpty() && waterways.isEmpty()) return emptyList()
            val box = box(points)
            val near = areas.filter { rings ->
                val outer = rings.firstOrNull()
                !outer.isNullOrEmpty() && box(outer).let { it.minX <= box.maxX && it.maxX >= box.minX && it.minZ <= box.maxZ && it.maxZ >= box.minZ }
            }
            val channels = waterways.filter { it.kind != Map3DRealGroundEngine.WaterwayKind.STREAM }
                .map { way -> way.kind.width.toDouble() / 2.0 to way.points.map { Point(it.x, it.z) } }
                .filter { (pad, line) ->
                    segments(line).any { (a, b) ->
                        minOf(a.x, b.x) <= box.maxX + pad && maxOf(a.x, b.x) >= box.minX - pad &&
                            minOf(a.z, b.z) <= box.maxZ + pad && maxOf(a.z, b.z) >= box.minZ - pad
                    }
                }
            if (near.isEmpty() && channels.isEmpty()) return emptyList()
            val wet = ArrayList<Point>()
            var travelled = 0.0
            for ((a, b) in segments(points)) {
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = sqrt(dx * dx + dz * dz)
                if (!(length > 0.01)) continue
                var along = (WET_SPACING - travelled % WET_SPACING) % WET_SPACING
                while (along <= length) {
                    val p = Point(a.x + dx * along / length, a.z + dz * along / length)
                    val isWet = near.any { isInside(p, it) } ||
                        channels.any { (half, line) -> segments(line).any { (c, d) -> SwiftMath.nearest(p, c, d).distance <= half } }
                    if (isWet) wet.add(p)
                    along += WET_SPACING
                }
                travelled += length
            }
            return wet
        }

        private fun segments(line: List<Point>): Sequence<Pair<Point, Point>> = line.asSequence().zipWithNext()

        private fun box(points: List<Point>): Bounds =
            Bounds(points.minOf { it.x }, points.minOf { it.z }, points.maxOf { it.x }, points.maxOf { it.z })

        /** Whether [p] is in the first of [rings] and none of the others. */
        private fun isInside(p: Point, rings: List<List<Point>>): Boolean {
            var odd = false
            for (ring in rings) {
                if (ring.size < 3) continue
                var b = ring[ring.size - 1]
                for (a in ring) {
                    if ((a.z > p.z) != (b.z > p.z) && p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x) odd = !odd
                    b = a
                }
            }
            return odd
        }

        /**
         * Exact port of `Map3DBaseMap.openEnds(of:tile:bounds:)`, the points
         * alone: the ends of [lines] (a tile's tunnels) in [bounds], inside
         * [tile] and not cut at its edge, that no other line's end meets.
         */
        private fun openTunnelEnds(lines: List<List<Point>>, tile: Bounds, bounds: Bounds): List<Point> {
            val ends = lines.flatMap { listOf(it.first(), it.last()) }
            return ends.filterIndexed { mine, end ->
                SwiftMath.inside(end, bounds) &&
                    end.x > tile.minX + TILE_MARGIN && end.x < tile.maxX - TILE_MARGIN && end.z > tile.minZ + TILE_MARGIN && end.z < tile.maxZ - TILE_MARGIN &&
                    ends.withIndex().none { (other, at) -> other != mine && abs(at.x - end.x) < 1.0 && abs(at.z - end.z) < 1.0 }
            }
        }

        /** The ends of [bridges] no other bridge goes on from, each with the way out of it, level and a metre long, as `bridgeDecks` finds them. */
        private fun openEnds(bridges: List<BridgeInput>): List<Pair<Point, Point>> {
            val reach = Map3DRoadBridgeBuilderEngine.JOIN
            val cells = HashMap<ChunkKey, MutableList<Map3DRoadBridgeBuilderEngine.SegmentRef>>()
            for ((number, bridge) in bridges.withIndex()) {
                for (index in 1 until bridge.points.size) {
                    squares(bridge.points[index - 1], bridge.points[index]) {
                        cells.getOrPut(it) { mutableListOf() }.add(Map3DRoadBridgeBuilderEngine.SegmentRef(number, index))
                    }
                }
            }
            val open = ArrayList<Pair<Point, Point>>()
            for ((number, bridge) in bridges.withIndex()) {
                for (line in listOf(bridge.points.asReversed(), bridge.points)) {
                    val end = line[line.size - 1]
                    val isMet = cells[Map3DRoadBridgeBuilderEngine.key(end.x, end.z)].orEmpty().any { (other, index) ->
                        other != number && SwiftMath.nearest(end, bridges[other].points[index - 1], bridges[other].points[index]).distance <= reach
                    }
                    val inner = line[line.size - 2]
                    val length = sqrt((end.x - inner.x) * (end.x - inner.x) + (end.z - inner.z) * (end.z - inner.z))
                    if (!isMet && length > 1e-6) open.add(end to Point((end.x - inner.x) / length, (end.z - inner.z) / length))
                }
            }
            return open
        }

        /** Each square of the bridges' engine within its joining reach of the box round [a] and [b]. */
        private inline fun squares(a: Point, b: Point, each: (ChunkKey) -> Unit) {
            val reach = Map3DRoadBridgeBuilderEngine.JOIN
            val low = Map3DRoadBridgeBuilderEngine.key(minOf(a.x, b.x) - reach, minOf(a.z, b.z) - reach)
            val high = Map3DRoadBridgeBuilderEngine.key(maxOf(a.x, b.x) + reach, maxOf(a.z, b.z) + reach)
            for (row in low.row..high.row) for (column in low.column..high.column) each(ChunkKey(column, row))
        }
    }
}
