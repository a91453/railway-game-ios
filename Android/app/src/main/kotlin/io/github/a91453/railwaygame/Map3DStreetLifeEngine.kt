package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DRealGroundEngine.map3DRandom
import io.github.a91453.railwaygame.Map3DRealGroundEngine.rgb
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Line
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Place
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Rider
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Schedule
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Stop
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Way
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Window
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficArea
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficKind
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.QueueClass
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2335: the vehicles of the 3D map's streets, a 1:1 port of the
 * traffic of iOS's `Map3DStreetLife` (decision 259 and on) and the rules it
 * reads: the paints of each region (`Map3DTaxis`, `Map3DJapanCars`,
 * `Map3DHongKongVehicles`), its scooters (`Map3DStreetScooters`) and the lorries
 * (`Map3DStreetVehiclesWaveB1`). Which vehicles each place has is
 * [Map3DTrafficMixEngine]'s (decision 2343).
 * Where each one is comes from the clock and its own seed alone, so nothing is
 * kept and GameCore never knows of them.
 *
 * Rules alone, in 32 bits as on iOS; nothing of Android or Filament. Change the
 * Swift first: the tests hold vehicles and trips iOS's own code gave. Not here:
 * the people on foot, and giving way to the player's buses, which this map does
 * not draw.
 */
internal object Map3DStreetLifeEngine {
    // region What drives there

    /** A vehicle; [swiftName] is iOS's `Map3DStreetModel`, [half] half its length in metres. */
    enum class StreetModel(val swiftName: String, val half: Float) {
        SCOOTER("scooter", 0.9f),
        SCOOTER_PAIR("scooterPair", 0.9f),
        CAR("car", 2.2f),
        VAN("van", 2.3f),
        BUS("bus", 12.08f / 2),
        LOW_FLOOR_BUS("lowFloorBus", 12.08f / 2),
        COACH_BUS("coachBus", 13.19f / 2),
        MIDI_BUS("midiBus", 9.15f / 2),
        STEP_SCOOTER("stepScooter", 0.9f),
        STEP_SCOOTER_PAIR("stepScooterPair", 0.9f),
        ELECTRIC_SCOOTER("electricScooter", 0.9f),
        DELIVERY_SCOOTER("deliveryScooter", 0.9f),
        DOUBLE_DECKER("doubleDecker", 12.1f / 2),
        MINIBUS("minibus", 7f / 2),
        TAXI("taxi", 4.4f / 2),
        SUV("suv", 4.46f / 2),
        YELLOW_TAXI("yellowTaxi", 4.63f / 2),
        KEI_WAGON("keiWagon", 3.4f / 2),
        KEI_TRUCK("keiTruck", 3.39f / 2),
        ;

        val isBus: Boolean
            get() = this == BUS || this == LOW_FLOOR_BUS || this == COACH_BUS || this == MIDI_BUS || this == DOUBLE_DECKER

        val isScooter: Boolean
            get() = this == SCOOTER || this == SCOOTER_PAIR || this == STEP_SCOOTER || this == STEP_SCOOTER_PAIR ||
                this == ELECTRIC_SCOOTER || this == DELIVERY_SCOOTER

        /** What is drawn of it far from the eye: a close-up scooter's block, any other itself. */
        val far: StreetModel
            get() = when (this) {
                STEP_SCOOTER_PAIR -> SCOOTER_PAIR
                STEP_SCOOTER, ELECTRIC_SCOOTER, DELIVERY_SCOOTER -> SCOOTER
                else -> this
            }
    }

    /**
     * The lorries and other special vehicles, the two private cars' far models, and (decision 2343) Japan's and
     * Finland's taxis and each region's own lorry, which [StreetRegionalVehicles] builds.
     */
    enum class SpecialKind(val meshKey: String, val length: Float, val leastSpacing: Float, val isPainted: Boolean = false) {
        FIRE_TRUCK("veh-fire-truck", 8.2f, 15f),
        AMBULANCE("veh-ambulance", 5.8f, 12f),
        LOGISTICS_VAN("veh-logistics-van", 5.15f, 10f, isPainted = true),
        BOX_TRUCK("veh-box-truck", 6.4f, 12f, isPainted = true),
        SEMI_FLATBED("veh-semi-flatbed", 13.2f, 17f),
        TOW_TRUCK("veh-tow-truck", 7.8f, 15f),
        DUMP_TRUCK("veh-dump-truck", 7.2f, 14f),
        SEDAN_FAR("car-sedan-far", 4.63f, 9f, isPainted = true),
        COMPACT_FAR("car-compact-far", 3.4f, 9f, isPainted = true),
        JAPAN_TAXI("car-taxi-japan", 4.64f, 9f, isPainted = true),
        FINLAND_TAXI("car-taxi-finland", 4.63f, 9f, isPainted = true),
        HEAVY_TRUCK_TAIWAN("veh-heavy-truck-taiwan", 9f, 14f, isPainted = true),
        HEAVY_TRUCK_JAPAN("veh-heavy-truck-japan", 8.2f, 13f, isPainted = true),
        HEAVY_TRUCK_HONG_KONG("veh-heavy-truck-hong-kong", 10f, 15f, isPainted = true),
        HEAVY_TRUCK_FINLAND("veh-heavy-truck-finland", 12f, 16f, isPainted = true),
        ;

        val half: Float get() = length / 2
    }

    /** The special vehicles [StreetRegionalVehicles] builds; the others are packed (`Android/street/README.md`). */
    val REGIONAL_KINDS: List<SpecialKind> = SpecialKind.entries.filter { it >= SpecialKind.JAPAN_TAXI }

    /** Every mesh there is: the [StreetModel]s, each special vehicle near and far, the two far cars, then the regional ones near and far. */
    const val MESHES = 47
    private val FIRST_SPECIAL = StreetModel.entries.size

    fun mesh(model: StreetModel): Int = model.ordinal

    fun mesh(kind: SpecialKind, far: Boolean): Int = FIRST_SPECIAL + when (kind) {
        SpecialKind.SEDAN_FAR -> 14
        SpecialKind.COMPACT_FAR -> 15
        in REGIONAL_KINDS -> 16 + (kind.ordinal - SpecialKind.JAPAN_TAXI.ordinal) * 2 + if (far) 1 else 0
        else -> kind.ordinal * 2 + if (far) 1 else 0
    }

    // endregion

    // region Paints

    private fun paints(vararg colours: UInt): IntArray = IntArray(colours.size) { rgb(colours[it]).toInt() }

    /** White and silver most, then red, dark, blue; the last is Taiwan's taxis' yellow. */
    val CAR_PAINTS = paints(0xF2F3F1u, 0xF2F3F1u, 0xC3C8CFu, 0xC3C8CFu, 0xD9473Fu, 0x3A4150u, 0x3B6FB6u, 0xF2C230u)
    val BUS_PAINTS = paints(0x3E8C8Cu, 0x4E78A8u, 0xF2F2F0u, 0x5E9A78u)
    private val SCOOTER_COLOURS = paints(0xF2F3F1u, 0xC3C8CFu, 0x3A4150u, 0xD9473Fu, 0x3B7DD8u, 0x8FD3C4u, 0xF2C230u)
    val SCOOTER_PAINTS = intArrayOf(0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 4, 4, 5, 6, 0).map { SCOOTER_COLOURS[it] }.toIntArray()
    val JAPAN_TAXI_PAINTS = paints(0x23262Du, 0x23262Du, 0x26355Cu, 0x26355Cu, 0xF2F3F1u, 0x2F7D5Bu)
    val FINLAND_TAXI_PAINTS = paints(0x23262Du, 0x3A4150u, 0xC3C8CFu, 0xF2F3F1u)
    private val HONG_KONG_TAXI_PAINTS = paints(0xC8302Cu, 0x3E9A4Au, 0x3B7CC4u)
    private val MINIBUS_ROOFS = paints(0xC8302Cu, 0x2E8B57u)
    private val DOUBLE_DECKER_PAINTS = paints(0xD7D9DCu, 0xC63A33u, 0xF2B230u)
    private val TILE_WHITE = rgb(0xEDEFF0u).toInt()

    /** The one of the first [count] of [paints] a draw [pick] from 0 to 1 gives. */
    private fun chosen(paints: IntArray, pick: Float, count: Int = paints.size): Int = paints[min((pick * count).toInt(), count - 1)]

    // endregion

    // region Scooters

    /** Of Taiwan's scooter places, how many have two riding. */
    private const val PAIR_SHARE = 0.12f / 0.62f

    /** Within this of the eye, metres, a scooter is drawn in full. */
    fun scooterDetailReach(region: StreetRegion): Float = if (region == StreetRegion.TAIWAN) 240f else 150f

    // endregion

    // region Roads

    /** A line along the road in scene metres: x, y and z of each point. */
    class Path(private val points: FloatArray) {
        private val distances = FloatArray(points.size / 3)
        private val minX: Float
        private val minZ: Float
        private val maxX: Float
        private val maxZ: Float
        val length: Float get() = distances.last()

        init {
            require(points.size >= 6 && points.size % 3 == 0)
            var lowX = points[0]
            var lowZ = points[2]
            var highX = lowX
            var highZ = lowZ
            for (at in 1 until distances.size) {
                val x = points[at * 3]
                val z = points[at * 3 + 2]
                val dx = x - points[at * 3 - 3]
                val dz = z - points[at * 3 - 1]
                distances[at] = distances[at - 1] + sqrt(dx * dx + dz * dz)
                lowX = min(lowX, x)
                lowZ = min(lowZ, z)
                highX = max(highX, x)
                highZ = max(highZ, z)
            }
            minX = lowX
            minZ = lowZ
            maxX = highX
            maxZ = highZ
        }

        /** Puts the point [distance] along into [into]: x, y, z and the level way along there, x and z. */
        fun at(distance: Float, into: FloatArray) {
            val d = min(max(distance, 0f), length)
            var low = 0
            var high = distances.size - 1
            while (high - low > 1) {
                val middle = (low + high) / 2
                if (distances[middle] <= d) low = middle else high = middle
            }
            val a = low * 3
            val b = high * 3
            val span = distances[high] - distances[low]
            val t = if (span > 0) (d - distances[low]) / span else 0f
            for (axis in 0..2) into[axis] = points[a + axis] + (points[b + axis] - points[a + axis]) * t
            val dx = points[b] - points[a]
            val dz = points[b + 2] - points[a + 2]
            val size = sqrt(dx * dx + dz * dz)
            into[3] = if (size > 0) dx / size else 1f
            into[4] = if (size > 0) dz / size else 0f
        }

        /** How far, on the level, its box is from ([x], [z]). */
        fun boxDistance(x: Float, z: Float): Float {
            val dx = max(max(minX - x, 0f), x - maxX)
            val dz = max(max(minZ - z, 0f), z - maxZ)
            return sqrt(dx * dx + dz * dz)
        }
    }

    /** A road's vehicles: its middle line, half its width, how fast (metres a second) and how many each way every 100 m. */
    class Lane(
        val path: Path,
        val half: Float,
        val twoWay: Boolean,
        val speed: Float,
        val perHundred: Float,
        val scooters: Boolean,
        val seedX: Int,
        val seedZ: Int,
        val buses: Boolean = false,
        val area: TrafficArea = TrafficArea.TAIWAN,
        val stops: List<Stop> = emptyList(),
    ) {
        /** How far from the road's middle its cars go, and its scooters, nearer the kerb where there is room. */
        val carSide: Float get() = if (twoWay) max(half * 0.5f, 1.2f) else 0f
        val scooterSide: Float get() = carSide + max(min(1.1f, half - carSide - 0.5f), 0f)
    }

    /** How fast a road of a limit goes, metres a second: 0.8 of it on a main road. */
    fun mainRoadSpeed(limit: Float): Float = min(15f, max(4.5f, limit * 0.8f / 3.6f))

    /** No place's buses are drawn for more of its roads' places than this ([Map3DTrafficMixEngine.TrafficMix.busDraw]). */
    const val BUS_SHARE = 0.07f

    /** The scooter riding beside a lone one: this far nearer the middle, this far behind, on this share of them, where there is room. */
    private const val BESIDE_ACROSS = 0.7f
    const val BESIDE_BEHIND = 2.3f
    private const val BESIDE_SHARE = 0.45f
    private const val BESIDE_SPACING = 10f

    /** How many more vehicles than one a Taiwanese scooter's place draws on average where one may ride beside a lone one. */
    const val BESIDE_EXTRA = BESIDE_SHARE * (1 - PAIR_SHARE)

    /** How many vehicles [lane] has each way and how far apart; `null` for none. */
    fun places(lane: Lane, density: Map3DTrafficDensity): Map3DTrafficDensity.Places? =
        density.places(lane.path.length, lane.perHundred, lane.buses)

    private fun hasRoomBeside(lane: Lane, spacing: Float): Boolean =
        spacing >= BESIDE_SPACING && (!lane.twoWay || lane.scooterSide - BESIDE_ACROSS >= 0.45f)

    // endregion

    // region Which vehicle has a place

    /**
     * What drives at a place: what the place's table counts it as, its paint, how late in its place it starts, the
     * scooter beside it, and the special vehicle it is drawn as instead of [model].
     */
    data class Vehicle(
        val kind: TrafficKind,
        val model: StreetModel,
        val tint: Int,
        val jitter: Float,
        val beside: StreetModel? = null,
        val besideTint: Int = 0,
        val special: SpecialKind? = null,
    ) {
        /** Half its length as drawn, metres. */
        val half: Float get() = special?.half ?: model.half

        /** Decision 2351: how it stands and goes at a signal. */
        val queueClass: QueueClass
            get() = special?.let { Map3DTrafficSignalQueueEngine.queueClass(it) } ?: Map3DTrafficSignalQueueEngine.queueClass(model)
    }

    private fun draw(lane: Lane, direction: Float, index: Int, salt: Int): Float =
        map3DRandom(lane.seedX + index, lane.seedZ + direction.toInt(), salt)

    /** Place [index] of [count] on [lane] going [direction], the places [spacing] apart, by the table of the lane's area. */
    fun vehicle(index: Int, count: Int, lane: Lane, direction: Float, spacing: Float): Vehicle {
        fun r(salt: Int): Float = draw(lane, direction, index, salt)
        val area = lane.area
        val region = area.region
        val besides = hasRoomBeside(lane, spacing)
        val extra = if (besides && area.ridesBeside) BESIDE_EXTRA else 0f
        val busDraw = area.mix.busDraw(lane.scooters, extra)
        val previous = (index + count - 1) % count
        if (lane.buses && spacing >= Map3DTrafficDensity.BUS_SPACING && r(5) < busDraw && (count == 1 || draw(lane, direction, previous, 5) >= busDraw)) {
            val variant = r(6)
            val model = when {
                region == StreetRegion.HONG_KONG -> if (variant < DOUBLE_DECKERS) StreetModel.DOUBLE_DECKER else StreetModel.MIDI_BUS
                variant < 0.40f -> StreetModel.LOW_FLOOR_BUS
                variant < 0.60f -> StreetModel.COACH_BUS
                variant < 0.90f -> StreetModel.MIDI_BUS
                else -> StreetModel.BUS
            }
            val paints = if (model == StreetModel.DOUBLE_DECKER) DOUBLE_DECKER_PAINTS else BUS_PAINTS
            return Vehicle(TrafficKind.BUS, model, chosen(paints, r(3)), r(1))
        }
        // Private cars without Taiwan's taxi yellow (the last).
        fun car(kind: TrafficKind, model: StreetModel, tint: Int = chosen(CAR_PAINTS, r(3), CAR_PAINTS.size - 1), special: SpecialKind? = null) =
            Vehicle(kind, model, tint, r(1), special = special)
        fun van(): Vehicle {
            val special = special(index, count, lane, direction, spacing, isHeavy = false) ?: return car(TrafficKind.VAN, StreetModel.VAN)
            return car(TrafficKind.VAN, StreetModel.VAN, fleetTint(special, r(1668)), special)
        }
        val drawn = area.mix.vehicle(r(2), lane.scooters, extra)
        return when (drawn.kind) {
            TrafficKind.SALOON, TrafficKind.BUS -> car(TrafficKind.SALOON, StreetModel.CAR)
            TrafficKind.SUV -> car(drawn.kind, StreetModel.SUV)
            TrafficKind.KEI_WAGON -> car(drawn.kind, StreetModel.KEI_WAGON)
            TrafficKind.KEI_TRUCK -> car(drawn.kind, StreetModel.KEI_TRUCK, if (r(3) < 0.80f) CAR_PAINTS[0] else CAR_PAINTS[2])
            TrafficKind.MINIBUS -> car(drawn.kind, StreetModel.MINIBUS, chosen(MINIBUS_ROOFS, r(3)))
            TrafficKind.VAN -> van()
            TrafficKind.TAXI -> when (region) {
                StreetRegion.TAIWAN -> car(drawn.kind, StreetModel.YELLOW_TAXI, CAR_PAINTS.last())
                StreetRegion.HONG_KONG ->
                    car(drawn.kind, StreetModel.TAXI, HONG_KONG_TAXI_PAINTS[if (r(3) < 0.84f) 0 else if (r(3) < 0.996f) 1 else 2])
                StreetRegion.JAPAN -> car(drawn.kind, StreetModel.YELLOW_TAXI, chosen(JAPAN_TAXI_PAINTS, r(3)), SpecialKind.JAPAN_TAXI)
                StreetRegion.FINLAND -> car(drawn.kind, StreetModel.YELLOW_TAXI, chosen(FINLAND_TAXI_PAINTS, r(3)), SpecialKind.FINLAND_TAXI)
            }
            TrafficKind.HEAVY_TRUCK -> {
                // Not down a side street 5 m wide, nor where the places are too close for it: a van there. Beside a
                // place that may be a bus's, or behind another lorry, only where both have room.
                val longNext = draw(lane, direction, previous, 5) < BUS_SHARE || draw(lane, direction, (index + 1) % count, 5) < BUS_SHARE ||
                    area.mix.vehicle(draw(lane, direction, previous, 2), lane.scooters, extra).kind == TrafficKind.HEAVY_TRUCK
                fun fits(lorry: SpecialKind) = spacing >= lorry.leastSpacing && (!longNext || 0.6f * spacing > lorry.half + LONGEST_HALF)
                if (lane.half < LORRY_ROAD_HALF || !fits(area.heavyTruck)) return van()
                val special = special(index, count, lane, direction, spacing, isHeavy = true)
                if (special != null && fits(special)) {
                    car(drawn.kind, StreetModel.VAN, fleetTint(special, r(1668)), special)
                } else {
                    car(drawn.kind, StreetModel.VAN, fleetTint(area.heavyTruck, r(3)), area.heavyTruck)
                }
            }
            TrafficKind.SCOOTER -> {
                val tint = chosen(SCOOTER_PAINTS, r(3))
                // Elsewhere than in Taiwan the step-through alone, none riding beside another or two up.
                if (!area.ridesBeside) return car(drawn.kind, StreetModel.STEP_SCOOTER, tint)
                val isLone = drawn.within < 1 - PAIR_SHARE
                val rider = car(drawn.kind, scooter(if (isLone) StreetModel.SCOOTER else StreetModel.SCOOTER_PAIR, r(7)), tint)
                if (!isLone || !besides || r(8) >= BESIDE_SHARE) return rider
                rider.copy(beside = scooter(StreetModel.SCOOTER, r(10)), besideTint = chosen(SCOOTER_PAINTS, r(9)))
            }
        }
    }

    /** Of Hong Kong's buses, how many are double-deckers. */
    private const val DOUBLE_DECKERS = 0.85f

    /** Half the narrowest carriageway a lorry takes, metres. */
    private const val LORRY_ROAD_HALF = 3.5f

    /** Half the longest vehicle of the streets and a gap, metres. */
    private const val LONGEST_HALF = 6.8f

    private fun scooter(model: StreetModel, pick: Float): StreetModel = when {
        model == StreetModel.SCOOTER_PAIR -> StreetModel.STEP_SCOOTER_PAIR
        model != StreetModel.SCOOTER -> model
        pick < 0.6f -> StreetModel.STEP_SCOOTER
        pick < 0.85f -> StreetModel.ELECTRIC_SCOOTER
        else -> StreetModel.DELIVERY_SCOOTER
    }

    /** How often a van's or a lorry's place draws a special one of its kind; those beside a bus or behind another give theirs up. */
    private const val SPECIAL_SHARE = 0.4f

    private val VANS = listOf(SpecialKind.LOGISTICS_VAN to 88f, SpecialKind.AMBULANCE to 12f)
    private val WIDE_ROADS = listOf(
        SpecialKind.BOX_TRUCK to 30f, SpecialKind.SEMI_FLATBED to 25f, SpecialKind.DUMP_TRUCK to 22f, SpecialKind.TOW_TRUCK to 15f,
        SpecialKind.FIRE_TRUCK to 8f,
    )
    private val MAIN_ROADS = listOf(
        SpecialKind.BOX_TRUCK to 45f, SpecialKind.DUMP_TRUCK to 25f, SpecialKind.TOW_TRUCK to 18f, SpecialKind.FIRE_TRUCK to 12f,
    )
    private val STREETS = listOf(SpecialKind.BOX_TRUCK to 1f)

    /**
     * The special van, or where [isHeavy] lorry, in place of an ordinary one; never next to where a bus may be, nor two
     * in a row. Each stands in for its own kind, so the place's mix stays as the table says.
     */
    private fun special(index: Int, count: Int, lane: Lane, direction: Float, spacing: Float, isHeavy: Boolean): SpecialKind? {
        if (draw(lane, direction, index, 1666) >= SPECIAL_SHARE) return null
        val previous = (index + count - 1) % count
        if (intArrayOf(index, previous, (index + 1) % count).any { draw(lane, direction, it, 5) < BUS_SHARE }) return null
        if (count > 1 && draw(lane, direction, previous, 1666) < SPECIAL_SHARE) return null
        val table = when {
            !isHeavy -> VANS
            lane.half >= 5f -> WIDE_ROADS
            lane.half >= 4f -> MAIN_ROADS
            lane.half >= LORRY_ROAD_HALF -> STREETS
            else -> return null
        }
        val fitting = table.filter { (kind, _) ->
            spacing >= kind.leastSpacing && !(kind == SpecialKind.SEMI_FLATBED && lane.stops.isNotEmpty())
        }
        var total = 0f
        for ((_, weight) in fitting) total += weight
        var cursor = min(max(draw(lane, direction, index, 1667), 0f), 0.999_999f) * total
        for ((kind, weight) in fitting) {
            if (cursor < weight) return kind
            cursor -= weight
        }
        return fitting.lastOrNull()?.first
    }

    private fun fleetTint(kind: SpecialKind, pick: Float): Int = when {
        !kind.isPainted -> TILE_WHITE
        pick < 0.50f -> CAR_PAINTS[0]
        pick < 0.70f -> CAR_PAINTS[2]
        pick < 0.85f -> CAR_PAINTS[6]
        pick < 0.95f -> CAR_PAINTS[5]
        else -> CAR_PAINTS[4]
    }

    // endregion

    // region The streets at a density

    /** One way along a lane: its vehicles by their places, and those of its trips past its signals where it has any. */
    private class Run(
        val direction: Float,
        val spacing: Float,
        val vehicles: Array<Vehicle>,
        val schedule: Schedule?,
        val scheduled: Array<Vehicle>,
    )

    private class LaneRuns(val lane: Lane, val runs: List<Run>)

    /**
     * The map's roads with their traffic [density]: who has each place and its trip past the signals, worked out here
     * once (a whole city's take a while: off the main thread), so a frame only asks where each one is.
     */
    class Streets(val lanes: List<Lane>, val density: Map3DTrafficDensity) {
        /** One map's lanes are all in one region. */
        val region: StreetRegion = lanes.firstOrNull()?.area?.region ?: StreetRegion.TAIWAN

        private val laneRuns: List<LaneRuns> = lanes.mapNotNull { lane ->
            places(lane, density)?.let { LaneRuns(lane, runs(lane, it.count, it.spacing)) }
        }

        /** The trips past the signals of lane [index]'s way [direction]; `null` without any. */
        internal fun schedule(index: Int, direction: Float): Schedule? =
            laneRuns.firstOrNull { it.lane === lanes[index] }?.runs?.first { it.direction == direction }?.schedule

        /** How many vehicles there are in all by their places, those beside another not counted. */
        val vehicleCount: Int get() = laneRuns.sumOf { road -> road.runs.sumOf { it.vehicles.size } }

        private fun runs(lane: Lane, count: Int, spacing: Float): List<Run> =
            (if (lane.twoWay) listOf(1f, -1f) else listOf(1f)).map { direction ->
                fun vehicles(count: Int) = Array(count) { vehicle(it, count, lane, direction, spacing) }
                val schedule = schedule(lane, direction, spacing, ::vehicles)
                Run(direction, spacing, vehicles(count), schedule?.first, schedule?.second ?: emptyArray())
            }

        /** The trips going [direction] past its signals, and who has each place. */
        private fun schedule(lane: Lane, direction: Float, spacing: Float, vehicles: (Int) -> Array<Vehicle>): Pair<Schedule, Array<Vehicle>>? {
            val length = lane.path.length
            val speed = max(lane.speed, 0.5f).toDouble()
            val met = lane.stops.map { (if (direction > 0) it.at else length - it.at).toDouble() to it }.sortedBy { it.first }
            val lines = met.filter { it.second.direction == direction }.map { (at, stop) ->
                // The junction's other line, of the traffic that comes the other way.
                val opposite = met.firstOrNull { (there, other) ->
                    there > at && other.direction != direction && other.group == stop.group && there - at < WIDEST_JUNCTION
                }
                Line(at, opposite?.first, stop.kind, lane.area.region, Window.driving(stop.road, stop.group), speed)
            }
            if (lines.isEmpty()) return null
            var made = schedule(lane, direction, lines, spacing, vehicles, cycles = 0)
            // A trip that would not be over before its next begins: longer.
            for (cycles in 1..MOST_CYCLES) if (!made.first.fits) made = schedule(lane, direction, lines, spacing, vehicles, cycles)
            return made
        }

        /**
         * As many as come by in a trip, each trip [cycles] of the signals longer than it need be. Decision 2351: no more
         * than a green clears of what these are ([Map3DTrafficSignalQueueEngine.effectiveHeadway]), a scooter beside another
         * counted as one of its own.
         */
        private fun schedule(
            lane: Lane, direction: Float, lines: List<Line>, spacing: Float, vehicles: (Int) -> Array<Vehicle>, cycles: Int,
        ): Pair<Schedule, Array<Vehicle>> {
            val way = Way(lines, lane.speed, lane.path.length, (lane.half - lane.carSide).toDouble(), cycles)
            val scooterOut = way.track ?: (lane.scooterSide - lane.carSide).toDouble()
            var slots = max(1, Map3DRealGroundEngine.swiftRoundedLong(way.lap / (spacing / lane.speed).toDouble()).toInt())
            while (true) {
                val drivers = vehicles(slots)
                val places = ArrayList<Int>()
                val besides = ArrayList<Boolean>()
                val riders = ArrayList<Rider>()
                for ((slot, driver) in drivers.withIndex()) {
                    val entry = -(slot.toDouble() + 0.4 * driver.jitter.toDouble()) * way.lap / slots.toDouble()
                    val kind = driver.queueClass
                    places += slot
                    besides += false
                    riders += Rider(kind, driver.half.toDouble(), entry, if (kind == QueueClass.SCOOTER) scooterOut else 0.0)
                    val beside = driver.beside ?: continue
                    places += slot
                    besides += true
                    riders += Rider(
                        QueueClass.SCOOTER, beside.half.toDouble(), entry + BESIDE_BEHIND.toDouble() / way.speed, scooterOut - BESIDE_ACROSS.toDouble(),
                    )
                }
                val headway = Map3DTrafficSignalQueueEngine.effectiveHeadway(way.speed, riders.map { it.kind })
                val most = max(1, floor(way.lap / headway * slots.toDouble() / riders.size.toDouble()).toInt())
                if (slots > most) {
                    slots = most
                    continue
                }
                val made = way.schedule(direction, slots, places.toIntArray(), besides.toBooleanArray(), riders)
                if (slots == 1 || made.keepsClear && (cycles < MOST_CYCLES || made.fits)) return made to drivers
                // Fewer, until each queue has room before the junction behind it (and every trip is over in time).
                slots = slots * 7 / 8
            }
        }

        /**
         * Puts into [into] the vehicles at [time] (seconds of any clock) round ([x], [z]) seen from [distance] away, at
         * most [limits]'. With [signals] (the game second, while the signals change) they go by it and wait at red and
         * amber.
         *
         * iOS takes the nearest roads first until the frame is full. The roads drawn here are kilometres long, so one
         * road's one way would take it all: here the nearest vehicles are taken, whichever road's, and they shrink away
         * towards the farthest taken as they do at the edge of what is drawn.
         */
        fun frame(x: Float, z: Float, distance: Float, time: Double, limits: Map3DStreetLimits, signals: Double?, into: Frame) {
            into.clear()
            if (distance > VEHICLES_FROM || limits.vehicles <= 0) return
            val reach = vehiclesReach(distance)
            val keep = region.trafficSide
            val spot = Place()
            for (road in laneRuns) {
                val lane = road.lane
                if (lane.path.boxDistance(x, z) >= reach) continue
                val length = lane.path.length
                for (run in road.runs) {
                    val schedule = run.schedule
                    if (signals != null && schedule != null) {
                        for (rider in schedule.slots.indices) {
                            if (!schedule.place(rider, signals, spot)) continue
                            into.offer(lane, run.direction, keep, spot, length, run.scheduled[schedule.slots[rider]], schedule.isBeside[rider], x, z, reach)
                        }
                        continue
                    }
                    for (slot in run.vehicles.indices) {
                        val vehicle = run.vehicles[slot]
                        val start = (slot + 0.4f * vehicle.jitter) * run.spacing
                        val travelled = (start.toDouble() + lane.speed.toDouble() * (signals ?: time)) % length.toDouble()
                        val along = if (run.direction > 0) travelled.toFloat() else length - travelled.toFloat()
                        into.offer(lane, run.direction, keep, along, length, vehicle, x, z, reach)
                    }
                }
            }
            into.settle(distance, reach, limits, region)
        }
    }

    /** How many cycles longer than it need be a trip may get. */
    private const val MOST_CYCLES = 4

    /** From one of a junction's stop lines to the other, at the most, metres. */
    private const val WIDEST_JUNCTION = 100.0

    /** Within this camera distance, metres, vehicles are drawn; within [vehiclesReach] of its target, shrinking away at its edge. */
    const val VEHICLES_FROM = 1_300f
    private const val FADE_SHARE = 0.15f

    fun vehiclesReach(distance: Float): Float = 200 + distance * 0.8f

    private fun fade(away: Float, reach: Float): Float = min(max((reach - away) / (reach * FADE_SHARE), 0f), 1f)

    /** From this far from the eye on, metres, a lorry, a saloon and a kei wagon are drawn by their far models. */
    private const val FAR_MODEL_FROM = 260f

    // endregion

    /** A frame's vehicles: [count] of them, each its mesh, paint, place, way and size. One a map, filled anew each frame. */
    class Frame {
        var count = 0
            private set
        var buses = 0
            private set
        var mesh = IntArray(FIRST_ROOM)
            private set
        var tint = IntArray(FIRST_ROOM)
            private set

        /** Five numbers each: x, y, z, and the way it faces, x and z. */
        var places = FloatArray(FIRST_ROOM * PLACE)
            private set
        var size = FloatArray(FIRST_ROOM)
            private set

        private val spot = FloatArray(PLACE)
        private var offered = 0
        private var away = FloatArray(FIRST_ROOM)
        private var offers = arrayOfNulls<Vehicle>(FIRST_ROOM)
        private var isBeside = BooleanArray(FIRST_ROOM)
        private var order = LongArray(FIRST_ROOM)

        fun clear() {
            count = 0
            buses = 0
            offered = 0
        }

        internal fun offer(
            lane: Lane, direction: Float, keep: Float, along: Float, length: Float, vehicle: Vehicle, x: Float, z: Float, reach: Float,
        ) {
            val side = if (vehicle.special == null && vehicle.model.isScooter) lane.scooterSide else lane.carSide
            put(lane, direction, side * direction * keep, along, length, ends(vehicle), vehicle, false, x, z, reach)
            if (vehicle.beside == null) return
            val behind = along - BESIDE_BEHIND * direction
            if (behind > 0 && behind < length) {
                put(lane, direction, (lane.scooterSide - BESIDE_ACROSS) * direction * keep, behind, length, 4f, vehicle, true, x, z, reach)
            }
        }

        /** Decision 2351: a vehicle of a lane with signals where its trip has it, turned the way it goes across the lane. */
        internal fun offer(
            lane: Lane, direction: Float, keep: Float, spot: Place, length: Float, vehicle: Vehicle, beside: Boolean, x: Float, z: Float, reach: Float,
        ) {
            val along = if (direction > 0) spot.along.toFloat() else length - spot.along.toFloat()
            put(
                lane, direction, direction * keep * (lane.carSide + spot.out.toFloat()), along, length, if (beside) 4f else ends(vehicle), vehicle, beside,
                x, z, reach, turn = keep * spot.turn.toFloat(),
            )
        }

        /** Over how much of the road's ends it comes out and goes in. */
        private fun ends(vehicle: Vehicle): Float = when {
            vehicle.special != null -> max(vehicle.special.length, 4f)
            vehicle.model.isBus -> 2 * vehicle.model.half
            else -> 4f
        }

        /** [turn]: how much farther to the right it is a metre on. */
        private fun put(
            lane: Lane, direction: Float, across: Float, along: Float, length: Float, ends: Float, vehicle: Vehicle, beside: Boolean,
            x: Float, z: Float, reach: Float, turn: Float = 0f,
        ) {
            lane.path.at(along, spot)
            val footX = spot[0] - spot[4] * across
            val footZ = spot[2] + spot[3] * across
            val dx = footX - x
            val dz = footZ - z
            val off = sqrt(dx * dx + dz * dz)
            // Coming out of and going into the road's ends, and at the edge of what is drawn.
            val shown = fade(off, reach) * min(max(min(along, length - along) / ends, 0f), 1f)
            if (!(shown > 0)) return
            val at = offered
            if (at == size.size) grow()
            offered += 1
            places[at * PLACE] = footX
            places[at * PLACE + 1] = spot[1]
            places[at * PLACE + 2] = footZ
            val long = sqrt(1 + turn * turn)
            places[at * PLACE + 3] = (spot[3] - spot[4] * turn) * direction / long
            places[at * PLACE + 4] = (spot[4] + spot[3] * turn) * direction / long
            size[at] = shown
            away[at] = off
            offers[at] = vehicle
            isBeside[at] = beside
        }

        /** Keeps the nearest of those offered, at most [limits]', each by the model for how far it is from the eye. */
        internal fun settle(eye: Float, reach: Float, limits: Map3DStreetLimits, region: StreetRegion) {
            for (at in 0 until offered) order[at] = (away[at].toRawBits().toLong() shl 32) or at.toLong()
            order.sort(0, offered)
            val isFull = offered > limits.vehicles
            val last = if (isFull) away[order[limits.vehicles].toInt()] else reach
            val kept = if (isFull) limits.vehicles else offered
            val scooterReach = scooterDetailReach(region)
            for (rank in 0 until kept) {
                val at = order[rank].toInt()
                val vehicle = offers[at]!!
                val shown = if (isFull) size[at] * fade(away[at], last) else size[at]
                if (!(shown > 0)) continue
                val distance = sqrt(eye * eye + away[at] * away[at])
                val far = distance >= FAR_MODEL_FROM
                var model = if (isBeside[at]) vehicle.beside!! else vehicle.model
                val paint = if (isBeside[at]) vehicle.besideTint else vehicle.tint
                var lorry = if (isBeside[at]) null else vehicle.special
                if (model.isBus) {
                    // Past the budget's buses, a car in its place.
                    if (buses >= limits.buses) model = StreetModel.CAR else buses += 1
                }
                if (lorry == null && far) {
                    lorry = if (model == StreetModel.CAR) SpecialKind.SEDAN_FAR else if (model == StreetModel.KEI_WAGON) SpecialKind.COMPACT_FAR else null
                }
                val drawn = lorry?.let { mesh(it, far) } ?: mesh(if (distance < scooterReach) model else model.far)
                keep(at, drawn, paint, shown)
            }
            offers.fill(null, 0, offered)
            offered = 0
            mesh = keptMesh.also { keptMesh = mesh }
            tint = keptTint.also { keptTint = tint }
            places = keptPlaces.also { keptPlaces = places }
            size = keptSize.also { keptSize = size }
        }

        private var keptMesh = IntArray(FIRST_ROOM)
        private var keptTint = IntArray(FIRST_ROOM)
        private var keptPlaces = FloatArray(FIRST_ROOM * PLACE)
        private var keptSize = FloatArray(FIRST_ROOM)

        private fun keep(from: Int, drawn: Int, paint: Int, shown: Float) {
            keptMesh[count] = drawn
            keptTint[count] = paint
            System.arraycopy(places, from * PLACE, keptPlaces, count * PLACE, PLACE)
            keptSize[count] = shown
            count += 1
        }

        private fun grow() {
            val room = size.size * 2
            places = places.copyOf(room * PLACE)
            size = size.copyOf(room)
            away = away.copyOf(room)
            offers = offers.copyOf(room)
            isBeside = isBeside.copyOf(room)
            order = order.copyOf(room)
            mesh = mesh.copyOf(room)
            tint = tint.copyOf(room)
            keptMesh = keptMesh.copyOf(room)
            keptTint = keptTint.copyOf(room)
            keptPlaces = keptPlaces.copyOf(room * PLACE)
            keptSize = keptSize.copyOf(room)
        }

        companion object {
            const val PLACE = 5
            private const val FIRST_ROOM = 512
        }
    }
}
