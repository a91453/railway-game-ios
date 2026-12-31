package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Color
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Dir
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ElevatedLook
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Mesh
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Point
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Road
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRoadBedEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Trenches
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Vec3
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Vertex
import io.github.a91453.railwaygame.Map3DRealGroundEngine.LampLight
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Decision 2362 (Android 1:1 port of `Sources/GamePresentation/Map3DRoadParapetLamps.swift`, decision
 * 2342): street lights on the parapets of the elevated main roads. One over each pier, on a one-way
 * carriageway along its outer side, on a two-way road by turns on either side.
 *
 * Pure rules and geometry over the decks [Map3DRoadBridgeBuilderEngine] lays: x east, y up, z south,
 * metres. The lights are drawn close up only; from afar only their pools are. Laid at the end of
 * [Map3DRoadBridgeBuilderEngine.Builder.bridgeDecks] into [Map3DRoadBridgeBuilderEngine.RoadBridges.parapetLights]
 * (decisions 2447, 2458).
 */
internal object Map3DRoadParapetLampsEngine {
    /** A light over each pier, metres. */
    val SPACING: Double = ElevatedLook.ROAD_BRIDGE.pierSpacing.toDouble()

    /** The least its road stands over the ground, metres: not a ramp on its way down. */
    const val LOWEST: Float = 5f

    /** The shortest a deck reaches across the map, metres; a shorter one is an overpass lit from the street. */
    const val SHORTEST: Double = 120.0

    /** How far each way along the road its parapet must go on, metres. */
    const val CLEAR_RUN: Double = 6.0

    /** The least along one parapet between two lights, metres. */
    const val APART: Double = 24.0

    /** Its mast's height over the parapet: its head 8.6 m over the road. */
    const val MAST: Float = 7.6f

    /** How far over the road its head is from the mast, metres. */
    const val REACH: Float = 2f

    /** The room it keeps under what passes over it, metres. */
    const val HEADROOM: Float = 1.5f

    /** A track's deck (`Map3DScene.Builder.deckWidth`), metres. */
    const val TRACK_DECK_WIDTH: Float = 5f

    /** Lit from within after dark (`Map3DVertex.glowing`). */
    const val VERTEX_GLOWING: Float = -2f

    /** Where a light is on the map, half metres: the same however the scene is cut. */
    data class Place(val x: Int, val z: Int)

    /** A light on a parapet. */
    data class Lamp(
        /** Its foot, on the middle of the parapet's top. */
        val foot: Vec3,
        /** The level way its road runs, a metre long. */
        val along: Vec3,
        /** The level way its arm reaches, over the road, a metre long. */
        val inward: Vec3,
        /** The road's surface under its head, and round that where its light ends, none of it past the parapets. */
        val pool: Vec3,
        val ring: List<Vec3>,
        val light: LampLight,
        /** Its bridge's level (the tiles' `layer`). */
        val level: Int,
        val place: Place,
    )

    /**
     * What `Map3DSuspensionBridge.Placed` says of where a suspension bridge stands: its [first] tower's
     * middle, the level way [along] it, and its anchorages' stations from that tower.
     */
    data class SuspensionStretch(val first: Vec3, val along: Vec3, val from: Float, val to: Float) {
        fun holds(p: Vec3): Boolean {
            val off = Vec3(p.x - first.x, 0f, p.z - first.z)
            val station = off.dot(along)
            return station >= from && station <= to &&
                abs(off.dot(Vec3(-along.z, 0f, along.x))) <= Map3DRoadBridgeBuilderEngine.SUSPENSION_CORRIDOR
        }
    }

    /** The roads whose decks have them: the expressways and main roads, not their link roads. */
    fun lights(road: Road): Boolean =
        road.bridgeLevel > 0 && !road.isRamp && road.points.size >= 2 &&
            (road.kind == RoadKind.MOTORWAY || road.kind == RoadKind.TRUNK || road.kind == RoadKind.PRIMARY)

    /**
     * [lamps] without those nearer than [APART] to another along the same parapet: of two, the one further
     * south-east on the map goes.
     */
    fun spaced(lamps: List<Lamp>): List<Lamp> {
        fun key(p: Vec3): ChunkKey = Map3DRoadBridgeBuilderEngine.key(p.x.toDouble(), p.z.toDouble())
        val cells = LinkedHashMap<ChunkKey, MutableList<Int>>()
        for ((number, lamp) in lamps.withIndex()) cells.getOrPut(key(lamp.foot)) { mutableListOf() }.add(number)
        fun yields(number: Int, lamp: Lamp): Boolean {
            val at = key(lamp.foot)
            for (row in at.row - 1..at.row + 1) {
                for (column in at.column - 1..at.column + 1) {
                    for (other in cells[ChunkKey(column, row)].orEmpty()) {
                        if (other == number) continue
                        val them = lamps[other]
                        val off = Vec3(them.foot.x - lamp.foot.x, 0f, them.foot.z - lamp.foot.z)
                        if (!(them.level == lamp.level && abs(them.along.dot(lamp.along)) >= 0.9f &&
                                abs(off.dot(lamp.inward)) < 3f && abs(off.dot(lamp.along)) < APART.toFloat())
                        ) {
                            continue
                        }
                        if (compareValuesBy(them.place to other, lamp.place to number, { it.first.x }, { it.first.z }, { it.second }) < 0) return true
                    }
                }
            }
            return false
        }
        return lamps.filterIndexed { number, lamp -> !yields(number, lamp) }
    }

    /** A place on a deck: its road's top there, the way it runs, and its rise over the ground. */
    private class OnDeck(val top: Vec3, val along: Vec3, val at: Point, val rise: Float)

    /**
     * The lights of a scene whose decks [bridges] has laid (`Map3DScene.Builder`): [region] says which side
     * traffic keeps to and what light the street lights give.
     */
    class Builder(
        private val bridges: Map3DRoadBridgeBuilderEngine.Builder,
        private val region: StreetRegion = StreetRegion.TAIWAN,
        private val suspension: List<SuspensionStretch> = emptyList(),
    ) {
        private val look = ElevatedLook.ROAD_BRIDGE

        /**
         * Exact port of `Map3DScene.Builder.roadParapetLamps(_:)`: the lights on the parapets of [roads]'
         * elevated decks: none where another road lies beside the deck at its height (no parapet stands
         * there), where anything passes close over it, nor on a landmark's or a suspension bridge.
         */
        fun lamps(roads: List<Road>): List<Lamp> {
            val laid = bridges.roadBridges
            if (laid.pieces.isEmpty()) return emptyList()
            val long = longDecks()
            val east = bridges.originX / Map3DRoadBedEngine.METRE
            val south = bridges.originY / Map3DRoadBedEngine.METRE
            val found = mutableListOf<Lamp>()
            for (road in roads) {
                if (!lights(road)) continue
                val line = road.points
                val width = road.kind.width(ramp = false) + 2f * road.kind.sidewalk()
                val edge = width / 2f - 0.15f
                val inside = edge - 0.15f
                val starts = DoubleArray(line.size)
                for (i in 1 until line.size) starts[i] = starts[i - 1] + distance(line[i - 1], line[i])
                val total = starts[starts.size - 1]
                val count = maxOf(SwiftMath.floorInt(total / SPACING + 0.5), 0)
                for (number in 0 until count) {
                    val way = (number.toDouble() + 0.5) * SPACING
                    val on = deck(road, starts, way) ?: continue
                    if (!(on.rise >= LOWEST) || !SwiftMath.inside(on.at, road.bounds)) continue
                    val level = minOf(road.bridgeLevel, Map3DRoadBridgeBuilderEngine.MAX_LEVEL)
                    val under = laid.segments[Map3DRoadBridgeBuilderEngine.key(on.at.x, on.at.z)].orEmpty().firstOrNull {
                        val piece = laid.pieces[it.piece]
                        piece.level == level && SwiftMath.nearest(on.at, piece.points[it.index - 1], piece.points[it.index]).distance <=
                            Map3DRoadBridgeBuilderEngine.SAME_LINE
                    } ?: continue
                    if (!long[laid.pieces[under.piece].deck] || bridges.standsOnArchBridge(on.top.x, on.top.z) ||
                        suspension.any { it.holds(on.top) }
                    ) {
                        continue
                    }
                    // The right of the way is 1: the outer side of traffic that keeps right.
                    val outer = region.trafficSide
                    val first = if (road.oneway || number % 2 == 0) outer else -outer
                    val beside = listOfNotNull(deck(road, starts, way - CLEAR_RUN), on, deck(road, starts, way + CLEAR_RUN))
                    val side = listOf(first, -first).firstOrNull { side -> beside.all { hasParapet(it, side, width) } } ?: continue
                    val out = Vec3(-on.along.z, 0f, on.along.x) * side
                    val foot = on.top + out * edge + Vec3(0f, look.parapet, 0f)
                    if (!isOpenAbove(foot, road.bridgeLevel)) continue
                    val place = Place(
                        x = SwiftMath.roundHalfAwayLong((foot.x.toDouble() + east) * 2.0).toInt(),
                        z = SwiftMath.roundHalfAwayLong((foot.z.toDouble() + south) * 2.0).toInt(),
                    )
                    // Its light on the deck, no wider than the deck is.
                    val radius = Map3DRealGroundEngine.LAMP_POOL_RADIUS
                    val across = edge - REACH
                    val back = deck(road, starts, way - radius.toDouble())?.let { (it.top.y - on.top.y) / radius }
                    val ahead = deck(road, starts, way + radius.toDouble())?.let { (it.top.y - on.top.y) / radius }
                    fun surface(forward: Float, outward: Float): Vec3 {
                        val climb = (if (forward < 0f) back ?: ahead?.let { -it } else ahead ?: back?.let { -it }) ?: 0f
                        return on.top + on.along * forward + out * outward + Vec3(0f, abs(forward) * climb + Map3DRealGroundEngine.SHADOW_LIFT, 0f)
                    }
                    // Round it the way the street lights' go, seen from above.
                    val ring = Map3DRealGroundEngine.POOL_RING.map {
                        surface(it.x * radius, SwiftMath.min(SwiftMath.max(across + it.z * side * radius, -inside), inside))
                    }
                    found.add(
                        Lamp(
                            foot = foot, along = on.along, inward = out * -1f, pool = surface(0f, across), ring = ring,
                            light = lampLight(region, road.kind, place), level = road.bridgeLevel, place = place,
                        ),
                    )
                }
            }
            return spaced(found)
        }

        /** Which decks reach [SHORTEST] or more across the map. */
        private fun longDecks(): BooleanArray {
            val laid = bridges.roadBridges
            val boxes = Array(laid.decks.size) {
                doubleArrayOf(Double.POSITIVE_INFINITY, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, Double.NEGATIVE_INFINITY)
            }
            for (piece in laid.pieces) {
                val box = boxes[piece.deck]
                for (p in piece.points) {
                    box[0] = SwiftMath.min(box[0], p.x)
                    box[1] = SwiftMath.min(box[1], p.z)
                    box[2] = SwiftMath.max(box[2], p.x)
                    box[3] = SwiftMath.max(box[3], p.z)
                }
            }
            return BooleanArray(boxes.size) {
                val dx = boxes[it][2] - boxes[it][0]
                val dz = boxes[it][3] - boxes[it][1]
                dx * dx + dz * dz >= SHORTEST * SHORTEST
            }
        }

        /** The deck [way] metres along [road], between the points its girder is laid by; `null` off it. */
        private fun deck(road: Road, starts: DoubleArray, way: Double): OnDeck? {
            val line = road.points
            if (!(way >= 0.0 && way <= starts[starts.size - 1])) return null
            val index = (1 until line.size).firstOrNull { starts[it] >= way && starts[it] - starts[it - 1] > 0.01 } ?: return null
            val a = line[index - 1]
            val b = line[index]
            val length = starts[index] - starts[index - 1]
            val along = Dir((b.x - a.x) / length, (b.z - a.z) / length)
            val steps = maxOf(1, SwiftMath.ceilInt(length / Map3DRealGroundEngine.RAISED_STEP))
            val place = (way - starts[index - 1]) / length * steps.toDouble()
            val step = minOf(place.toInt(), steps - 1)
            fun end(number: Int): Pair<Vec3, Float>? {
                val t = number.toDouble() / steps.toDouble()
                val p = Point(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t)
                val raised = bridges.roadRise(p, along, onDeck = true, requestedLevel = road.bridgeLevel)
                if (!raised.onBridge) return null
                return Vec3(p.x.toFloat(), bridges.roadGround(p, along, onDeck = true) + road.kind.lift() + raised.rise, p.z.toFloat()) to raised.rise
            }
            val low = end(step) ?: return null
            val high = end(step + 1) ?: return null
            val top = low.first + (high.first - low.first) * (place - step.toDouble()).toFloat()
            return OnDeck(
                top = top, along = Vec3(along.x.toFloat(), 0f, along.z.toFloat()), at = Point(top.x.toDouble(), top.z.toDouble()),
                rise = SwiftMath.min(low.second, high.second),
            )
        }

        /** Whether the deck, [width] metres wide, has a parapet on its side [side] (the right of the way is 1). */
        private fun hasParapet(on: OnDeck, side: Float, width: Float): Boolean {
            val probe = on.top + Vec3(-on.along.z, 0f, on.along.x) * (side * (width / 2f + Map3DRoadBridgeBuilderEngine.BESIDE))
            return !bridges.roadBeside(Point(probe.x.toDouble(), probe.z.toDouble()), of = on.at, at = on.top.y, within = look.parapet)
        }

        /**
         * Exact port of `Map3DScene.Builder.isOpenAbove(_:level:)`: whether a light standing at [foot], on a
         * deck of [level], has nothing over it that it would reach: no road of a higher level, and no track on
         * a viaduct.
         */
        private fun isOpenAbove(foot: Vec3, level: Int): Boolean {
            val p = Point(foot.x.toDouble(), foot.z.toDouble())
            val reach = REACH.toDouble()
            val laid = bridges.roadBridges
            val wide = Map3DRoadBridgeBuilderEngine.half(RoadKind.MOTORWAY).toDouble() + reach
            val low = Map3DRoadBridgeBuilderEngine.key(p.x - wide, p.z - wide)
            val high = Map3DRoadBridgeBuilderEngine.key(p.x + wide, p.z + wide)
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    for ((number, index) in laid.segments[ChunkKey(column, row)].orEmpty()) {
                        val piece = laid.pieces[number]
                        if (piece.level <= level) continue
                        val room = Map3DRoadBridgeBuilderEngine.half(piece.kind, ramp = piece.isRamp).toDouble() + reach
                        if (SwiftMath.nearest(p, piece.points[index - 1], piece.points[index]).distance <= room) return false
                    }
                }
            }
            val top = foot.y + MAST + HEADROOM
            val near = REACH + TRACK_DECK_WIDTH / 2f
            val cover = bridges.trackCover
            val first = Trenches.trackCoverKey(foot.x - near, foot.z - near)
            val last = Trenches.trackCoverKey(foot.x + near, foot.z + near)
            for (row in first.row..last.row) {
                for (column in first.column..last.column) {
                    for (number in cover.cells[ChunkKey(column, row)].orEmpty()) {
                        val track = cover.pieces[number]
                        if (!(track.isViaduct && SwiftMath.max(track.a.y, track.b.y) > foot.y - look.parapet &&
                                SwiftMath.min(track.a.y, track.b.y) - Map3DRoadBedEngine.BED_DROP - track.girderDepth < top)
                        ) {
                            continue
                        }
                        val a = Point(track.a.x.toDouble(), track.a.z.toDouble())
                        val b = Point(track.b.x.toDouble(), track.b.z.toDouble())
                        if (SwiftMath.nearest(p, a, b).distance <= near.toDouble()) return false
                    }
                }
            }
            return true
        }
    }

    /** `Map3DStreetRegion.lampLight(_:at:)`, by the road engines' own names for the region and the road. */
    fun lampLight(region: StreetRegion, kind: RoadKind, place: Place): LampLight = when (region) {
        StreetRegion.TAIWAN -> Map3DRealGroundEngine.StreetRegion.TAIWAN
        StreetRegion.HONG_KONG -> Map3DRealGroundEngine.StreetRegion.HONG_KONG
        StreetRegion.FINLAND -> Map3DRealGroundEngine.StreetRegion.FINLAND
        StreetRegion.JAPAN -> Map3DRealGroundEngine.StreetRegion.JAPAN
    }.lampLight(Map3DRealGroundEngine.RoadKind.entries.first { it.rawValue == kind.rawValue }, place.x, place.z)

    // region Drawing

    /** The lights' meshes by the chunk each foot is in, for the full detail alone (`addRoadParapetLamps(_:)`). */
    fun meshes(lamps: List<Lamp>): Map<ChunkKey, Mesh> {
        val meshes = LinkedHashMap<ChunkKey, Mesh>()
        for (lamp in lamps) addParapetLamp(meshes.getOrPut(chunk(lamp.foot)) { Mesh() }, lamp)
        return meshes
    }

    /** Their light on the decks after dark, as strong as a street light's, for the pass that lays those. */
    fun pools(lamps: List<Lamp>): List<Map3DRealGroundEngine.PoolEmit> = lamps.map { lamp ->
        fun point(p: Vec3) = Map3DFollowEngine.Point(p.x, p.y, p.z)
        val key = chunk(lamp.foot)
        Map3DRealGroundEngine.PoolEmit(
            key = Map3DStationsEngine.ChunkKey(key.column, key.row),
            size = 4f * Map3DRealGroundEngine.LAMP_POOL_RADIUS,
            centre = point(lamp.pool),
            ring = lamp.ring.map(::point),
            colour = lamp.light.colour,
            strength = Map3DRealGroundEngine.LAMP_POOL_STRENGTH,
        )
    }

    /**
     * Exact port of `Map3DMesh.addParapetLamp(_:)`: a foot on the parapet's top, a tapering mast, an arm over
     * the road and a flat head, lit on its sides and underneath after dark.
     */
    fun addParapetLamp(mesh: Mesh, lamp: Lamp) {
        val steel = Color.STEEL
        val top = lamp.foot + Vec3.UP * MAST
        val head = top + lamp.inward * REACH
        mesh.addBox(base = lamp.foot, forward = lamp.along, length = 0.4f, width = 0.26f, height = 0.3f, top = steel, side = steel)
        addShaft(mesh, lamp.foot, 0.1f, top, 0.06f, lamp.along, lamp.inward, steel)
        addBar(mesh, top + Vec3.UP * -0.1f, head + Vec3.UP * 0.05f, 0.1f, steel)
        mesh.addBox(base = head, forward = lamp.inward, length = 0.8f, width = 0.34f, height = 0.08f, top = steel, side = steel)
        val first = mesh.vertices.size
        mesh.addBox(
            base = head + Vec3.UP * -0.1f, forward = lamp.inward, length = 0.7f, width = 0.28f, height = 0.1f,
            top = lamp.light.head, side = lamp.light.head, capped = false, shaded = false,
        )
        val long = lamp.inward * 0.35f
        val wide = lamp.along * 0.14f
        val low = head + Vec3.UP * -0.1f
        addFace(mesh, listOf(low + long + wide, low + long - wide, low - long - wide, low - long + wide), head, lamp.light.head)
        for (index in first until mesh.vertices.size) mesh.vertices[index] = mesh.vertices[index].copy(layer = VERTEX_GLOWING)
    }

    /** `Map3DMesh.addShaft`, square and capped: [lowHalf] each way at [low], [highHalf] at [high]. */
    private fun addShaft(mesh: Mesh, low: Vec3, lowHalf: Float, high: Vec3, highHalf: Float, along: Vec3, across: Vec3, color: UInt) {
        fun ring(centre: Vec3, half: Float): List<Vec3> = listOf(
            centre + along * half - across * half,
            centre + along * half + across * half,
            centre - along * half + across * half,
            centre - along * half - across * half,
        )
        val bottom = ring(low, lowHalf)
        val top = ring(high, highHalf)
        val inside = (low + high) * 0.5f
        for ((index, shade) in listOf(0.92f, 0.80f, 0.70f, 0.86f).withIndex()) {
            val next = (index + 1) % 4
            addFace(mesh, listOf(bottom[index], bottom[next], top[next], top[index]), inside, Color.shaded(color, shade))
        }
        addFace(mesh, top, inside, color)
    }

    /** `Map3DMesh.addBar`: a square bar [thick] a side from [a] to [b]. */
    private fun addBar(mesh: Mesh, a: Vec3, b: Vec3, thick: Float, color: UInt) {
        val way = (b - a).normalized ?: return
        val side = way.cross(Vec3.UP).normalized ?: Vec3(1f, 0f, 0f)
        val over = side.cross(way).normalized ?: return
        val half = thick / 2f
        val corners = listOf(side * half + over * half, side * -half + over * half, side * -half + over * -half, side * half + over * -half)
        val inside = (a + b) * 0.5f
        for (index in 0 until 4) {
            val next = (index + 1) % 4
            // Its top in full, its sides and underside a little darker.
            val shade = if (index == 0) 1f else if (index == 2) 0.72f else 0.86f
            addFace(mesh, listOf(a + corners[index], a + corners[next], b + corners[next], b + corners[index]), inside, Color.shaded(color, shade))
        }
    }

    /** `Map3DMesh.addFace`: a flat face through [corners], turned to look away from [inside], cut as a fan from the first. */
    private fun addFace(mesh: Mesh, corners: List<Vec3>, inside: Vec3, color: UInt) {
        fun facing(c: List<Vec3>): Vec3? = (c[1] - c[0]).cross(c[2] - c[0]).normalized
        val own = facing(corners) ?: return
        val face = if (own.dot(corners[0] - inside) >= 0f) corners else corners.asReversed()
        val normal = facing(face) ?: return
        val base = mesh.vertices.size.toUInt()
        for (c in face) mesh.vertices.add(Vertex(c.x, c.y, c.z, normal.x, normal.y, normal.z, color))
        for (index in 1 until face.size - 1) {
            mesh.indices.add(base)
            mesh.indices.add(base + index.toUInt())
            mesh.indices.add(base + index.toUInt() + 1u)
        }
    }

    private fun chunk(p: Vec3): ChunkKey = ChunkKey(
        column = SwiftMath.floorFloatToInt(p.x / Map3DRoadBedEngine.CHUNK_SIZE),
        row = SwiftMath.floorFloatToInt(p.z / Map3DRoadBedEngine.CHUNK_SIZE),
    )

    private fun distance(a: Point, b: Point): Double = sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z))

    // endregion
}
