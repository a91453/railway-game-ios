package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DRealGroundEngine.map3DRandom
import io.github.a91453.railwaygame.Map3DRealGroundEngine.rgb
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Schedule
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Stop
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Way
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Window
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2335: the vehicles of the 3D map's streets, a 1:1 port of the
 * traffic of iOS's `Map3DStreetLife` (decision 259 and on) and the rules it
 * reads: which vehicles each region has (`Map3DTaxis`, `Map3DStreetScooters`,
 * `Map3DTaiwanCars`, `Map3DJapanCars`, `Map3DHongKongVehicles`,
 * `Map3DFinlandCars`) and the lorries among them (`Map3DStreetVehiclesWaveB1`).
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

    /** The lorries and other special vehicles, and the two private cars' far models. */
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
    }

    /** Every mesh there is: the [StreetModel]s, then each special vehicle near and far, then the two far cars. */
    const val MESHES = 35
    private val FIRST_SPECIAL = StreetModel.entries.size

    fun mesh(model: StreetModel): Int = model.ordinal

    fun mesh(kind: SpecialKind, far: Boolean): Int = FIRST_SPECIAL + when (kind) {
        SpecialKind.SEDAN_FAR -> 14
        SpecialKind.COMPACT_FAR -> 15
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

    // region The regions' traffic

    /** Of the drawn vehicles, how many are scooters, those riding beside another counted. */
    fun scooterShare(region: StreetRegion, taipei: Boolean): Float = when (region) {
        StreetRegion.TAIWAN -> if (taipei) 0.46f else 0.57f
        StreetRegion.HONG_KONG, StreetRegion.JAPAN -> 0.03f
        StreetRegion.FINLAND -> 0f
    }

    /** Of the drawn vehicles, scooters counted, how many are taxis. */
    fun taxiShare(region: StreetRegion, taipei: Boolean = false): Float = when (region) {
        StreetRegion.TAIWAN -> if (taipei) (1 - scooterShare(region, taipei = true)) / 8 else 0.02f
        StreetRegion.HONG_KONG -> 0.17f
        StreetRegion.JAPAN -> 0.04f
        StreetRegion.FINLAND -> 0.03f
    }

    private fun taxiShareOfCars(region: StreetRegion, taipei: Boolean = false): Float =
        taxiShare(region, taipei) / (1 - scooterShare(region, taipei))

    /** Of Taiwan's scooter places, how many have two riding. */
    private const val PAIR_SHARE = 0.12f / 0.62f

    /** The share of Taiwan's places to give scooters for [drawn] of the drawn vehicles to be scooters. */
    fun scooterSlotShare(drawn: Float): Float = drawn / (1 + BESIDE_SHARE * (1 - PAIR_SHARE) * (1 - drawn))

    private fun taiwanCar(share: Float): StreetModel =
        if (share < 0.45f) StreetModel.CAR else if (share < 0.85f) StreetModel.SUV else StreetModel.VAN

    private fun japanCar(share: Float): StreetModel {
        if (share < 0.22f) return StreetModel.KEI_WAGON
        if (share < 0.30f) return StreetModel.KEI_TRUCK
        val taxis = 0.30f + taxiShareOfCars(StreetRegion.JAPAN)
        if (share < taxis) return StreetModel.YELLOW_TAXI
        return taiwanCar((share - taxis) / (1 - taxis))
    }

    private fun finlandCar(share: Float): StreetModel = when {
        share < 0.50f -> StreetModel.SUV
        share < 0.82f -> StreetModel.CAR
        share < 1 - taxiShareOfCars(StreetRegion.FINLAND) -> StreetModel.VAN
        else -> StreetModel.YELLOW_TAXI
    }

    private fun hongKongVehicle(kind: Float, scooters: Boolean): StreetModel = when {
        scooters && kind < 0.03f -> StreetModel.SCOOTER
        kind < 0.37f -> StreetModel.CAR
        kind < 0.57f -> StreetModel.SUV
        kind < 0.57f + taxiShare(StreetRegion.HONG_KONG) -> StreetModel.TAXI
        kind < 0.76f -> StreetModel.MINIBUS
        else -> StreetModel.VAN
    }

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
        val taipei: Boolean = false,
        val stops: List<Stop> = emptyList(),
    ) {
        /** How far from the road's middle its cars go, and its scooters, nearer the kerb where there is room. */
        val carSide: Float get() = if (twoWay) max(half * 0.5f, 1.2f) else 0f
        val scooterSide: Float get() = carSide + max(min(1.1f, half - carSide - 0.5f), 0f)
    }

    /** How fast a road of a limit goes, metres a second: 0.8 of it on a main road. */
    fun mainRoadSpeed(limit: Float): Float = min(15f, max(4.5f, limit * 0.8f / 3.6f))

    /** One vehicle in this many on a road buses run on is a bus. */
    private const val BUS_SHARE = 0.05f

    /** The scooter riding beside a lone one: this far nearer the middle, this far behind, on this share of them, where there is room. */
    private const val BESIDE_ACROSS = 0.7f
    const val BESIDE_BEHIND = 2.3f
    private const val BESIDE_SHARE = 0.45f
    private const val BESIDE_SPACING = 10f

    /** How many vehicles [lane] has each way and how far apart; `null` for none. */
    fun places(lane: Lane, density: Map3DTrafficDensity): Map3DTrafficDensity.Places? =
        density.places(lane.path.length, lane.perHundred, lane.buses)

    private fun hasRoomBeside(lane: Lane, spacing: Float): Boolean =
        spacing >= BESIDE_SPACING && (!lane.twoWay || lane.scooterSide - BESIDE_ACROSS >= 0.45f)

    // endregion

    // region Which vehicle has a place

    /** What drives at a place: its paint, the scooter beside it, how late in its place it starts, and the lorry in its stead. */
    data class Vehicle(
        val model: StreetModel,
        val tint: Int,
        val jitter: Float,
        val beside: StreetModel? = null,
        val besideTint: Int = 0,
        val special: SpecialKind? = null,
        val specialTint: Int = 0,
    )

    private fun draw(lane: Lane, direction: Float, index: Int, salt: Int): Float =
        map3DRandom(lane.seedX + index, lane.seedZ + direction.toInt(), salt)

    /** Place [index] of [count] on [lane] going [direction], the places [spacing] apart. */
    fun vehicle(index: Int, count: Int, lane: Lane, direction: Float, spacing: Float, region: StreetRegion): Vehicle {
        val made = ordinary(index, count, lane, direction, spacing, region)
        val special = special(index, count, lane, direction, spacing, made.model) ?: return made
        return made.copy(special = special, specialTint = specialTint(special, draw(lane, direction, index, 1668)))
    }

    private fun ordinary(index: Int, count: Int, lane: Lane, direction: Float, spacing: Float, region: StreetRegion): Vehicle {
        fun r(salt: Int): Float = draw(lane, direction, index, salt)
        val kind = r(2)
        val isBus = lane.buses && spacing >= Map3DTrafficDensity.BUS_SPACING && r(5) < BUS_SHARE &&
            (count == 1 || draw(lane, direction, (index + count - 1) % count, 5) >= BUS_SHARE)
        if (region == StreetRegion.HONG_KONG) {
            val model = if (isBus) {
                if (r(6) < 0.86f) StreetModel.DOUBLE_DECKER else StreetModel.MIDI_BUS
            } else {
                hongKongVehicle(kind, lane.scooters)
            }
            val tint = when {
                model == StreetModel.TAXI -> HONG_KONG_TAXI_PAINTS[if (r(3) < 0.84f) 0 else if (r(3) < 0.996f) 1 else 2]
                model == StreetModel.MINIBUS -> chosen(MINIBUS_ROOFS, r(3))
                model == StreetModel.DOUBLE_DECKER -> chosen(DOUBLE_DECKER_PAINTS, r(3))
                model.isBus -> chosen(BUS_PAINTS, r(3))
                model.isScooter -> chosen(SCOOTER_PAINTS, r(3))
                else -> chosen(CAR_PAINTS, r(3), CAR_PAINTS.size - 1)
            }
            return Vehicle(if (model.isScooter) StreetModel.STEP_SCOOTER else model, tint, r(1))
        }
        var model = when {
            isBus -> {
                val variant = r(6)
                when {
                    variant < 0.40f -> StreetModel.LOW_FLOOR_BUS
                    variant < 0.60f -> StreetModel.COACH_BUS
                    variant < 0.90f -> StreetModel.MIDI_BUS
                    else -> StreetModel.BUS
                }
            }
            region == StreetRegion.JAPAN -> {
                val scooters = if (lane.scooters) scooterShare(region, taipei = false) else 0f
                if (kind < scooters) StreetModel.STEP_SCOOTER else japanCar((kind - scooters) / (1 - scooters))
            }
            region == StreetRegion.FINLAND -> finlandCar(kind)
            lane.scooters -> {
                val scooters = scooterSlotShare(scooterShare(region, lane.taipei))
                when {
                    kind < scooters * (1 - PAIR_SHARE) -> StreetModel.SCOOTER
                    kind < scooters -> StreetModel.SCOOTER_PAIR
                    else -> taiwanCar((kind - scooters) / (1 - scooters))
                }
            }
            else -> taiwanCar(kind)
        }
        val yellow = CAR_PAINTS.last()
        val tint = when {
            model == StreetModel.KEI_TRUCK -> if (r(3) < 0.80f) CAR_PAINTS[0] else CAR_PAINTS[2]
            model == StreetModel.YELLOW_TAXI -> chosen(if (region == StreetRegion.JAPAN) JAPAN_TAXI_PAINTS else FINLAND_TAXI_PAINTS, r(3))
            model.isBus -> chosen(BUS_PAINTS, r(3))
            model.isScooter -> chosen(SCOOTER_PAINTS, r(3))
            region == StreetRegion.TAIWAN -> {
                // As many of the cars in the taxis' yellow as the place has taxis.
                val own = 1 - taxiShareOfCars(region, lane.taipei)
                if (r(3) >= own) yellow else chosen(CAR_PAINTS, r(3) / own, CAR_PAINTS.size - 1)
            }
            else -> chosen(CAR_PAINTS, r(3), CAR_PAINTS.size - 1)
        }
        if (region == StreetRegion.TAIWAN && !model.isBus && !model.isScooter && tint == yellow) model = StreetModel.YELLOW_TAXI
        val isLone = model == StreetModel.SCOOTER
        if (model.isScooter) model = scooter(model, r(7))
        if (isLone && hasRoomBeside(lane, spacing) && r(8) < BESIDE_SHARE) {
            return Vehicle(model, tint, r(1), scooter(StreetModel.SCOOTER, r(10)), chosen(SCOOTER_PAINTS, r(9)))
        }
        return Vehicle(model, tint, r(1))
    }

    private fun scooter(model: StreetModel, pick: Float): StreetModel = when {
        model == StreetModel.SCOOTER_PAIR -> StreetModel.STEP_SCOOTER_PAIR
        model != StreetModel.SCOOTER -> model
        pick < 0.6f -> StreetModel.STEP_SCOOTER
        pick < 0.85f -> StreetModel.ELECTRIC_SCOOTER
        else -> StreetModel.DELIVERY_SCOOTER
    }

    /** The share of the private cars' places a special vehicle takes. */
    private const val SPECIAL_SHARE = 0.06f

    private val WIDE_ROADS = listOf(
        SpecialKind.LOGISTICS_VAN to 26f, SpecialKind.BOX_TRUCK to 24f, SpecialKind.SEMI_FLATBED to 16f, SpecialKind.DUMP_TRUCK to 12f,
        SpecialKind.TOW_TRUCK to 10f, SpecialKind.AMBULANCE to 7f, SpecialKind.FIRE_TRUCK to 5f,
    )
    private val MAIN_ROADS = listOf(
        SpecialKind.LOGISTICS_VAN to 36f, SpecialKind.BOX_TRUCK to 28f, SpecialKind.AMBULANCE to 11f, SpecialKind.TOW_TRUCK to 9f,
        SpecialKind.DUMP_TRUCK to 9f, SpecialKind.FIRE_TRUCK to 7f,
    )
    private val STREETS = listOf(SpecialKind.LOGISTICS_VAN to 60f, SpecialKind.AMBULANCE to 20f, SpecialKind.BOX_TRUCK to 20f)
    private val LANES = STREETS.dropLast(1)

    /** The lorry or other special vehicle in place of [model] at a place; never next to where a bus may be, nor two in a row. */
    private fun special(index: Int, count: Int, lane: Lane, direction: Float, spacing: Float, model: StreetModel): SpecialKind? {
        val isPrivate = model == StreetModel.CAR || model == StreetModel.SUV || model == StreetModel.VAN ||
            model == StreetModel.KEI_WAGON || model == StreetModel.KEI_TRUCK
        if (!isPrivate || draw(lane, direction, index, 5) < BUS_SHARE) return null
        val before = (index + count - 1) % count
        if (count > 1) {
            if (draw(lane, direction, before, 5) < BUS_SHARE || draw(lane, direction, (index + 1) % count, 5) < BUS_SHARE) return null
        }
        if (draw(lane, direction, index, 1666) >= SPECIAL_SHARE) return null
        if (count > 1 && draw(lane, direction, before, 1666) < SPECIAL_SHARE) return null
        val table = when {
            lane.half >= 5f -> WIDE_ROADS
            lane.half >= 4f -> MAIN_ROADS
            lane.half >= 3.5f -> STREETS
            else -> LANES
        }
        val fitting = table.filter { (kind, _) ->
            spacing >= kind.leastSpacing && !(kind == SpecialKind.SEMI_FLATBED && lane.stops.isNotEmpty())
        }
        if (fitting.isEmpty()) return null
        var total = 0f
        for ((_, weight) in fitting) total += weight
        var cursor = min(max(draw(lane, direction, index, 1667), 0f), 0.999_999f) * total
        for ((kind, weight) in fitting) {
            if (cursor < weight) return kind
            cursor -= weight
        }
        return fitting.last().first
    }

    private fun specialTint(kind: SpecialKind, pick: Float): Int = when {
        !kind.isPainted -> TILE_WHITE
        pick < 0.50f -> CAR_PAINTS[0]
        pick < 0.70f -> CAR_PAINTS[2]
        pick < 0.85f -> CAR_PAINTS[6]
        pick < 0.95f -> CAR_PAINTS[5]
        else -> CAR_PAINTS[4]
    }

    // endregion

    // region The streets at a density

    /** One way along a lane: its vehicles by their places, and by their trips past its signals where it has any. */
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
    class Streets(val lanes: List<Lane>, val region: StreetRegion, val density: Map3DTrafficDensity) {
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
                fun vehicles(count: Int) = Array(count) { vehicle(it, count, lane, direction, spacing, region) }
                val schedule = schedule(lane, direction, spacing, ::vehicles)
                Run(direction, spacing, vehicles(count), schedule?.first, schedule?.second ?: emptyArray())
            }

        /** The trips going [direction]: as many as come by in one, no closer than [Map3DStreetStopsEngine.headway]. */
        private fun schedule(lane: Lane, direction: Float, spacing: Float, vehicles: (Int) -> Array<Vehicle>): Pair<Schedule, Array<Vehicle>>? {
            val length = lane.path.length
            val stops = lane.stops.filter { it.direction == direction }
                .map { (if (direction > 0) it.at else length - it.at).toDouble() to Window.driving(it.road, it.group) }
                .sortedBy { it.first }
            if (stops.isEmpty()) return null
            val way = Way(stops.map { it.first }.toDoubleArray(), stops.map { it.second }, lane.speed, length)
            val headway = max((spacing / lane.speed).toDouble(), Map3DStreetStopsEngine.headway(lane.speed))
            val slots = max(1, Map3DRealGroundEngine.swiftRoundedLong(way.lap / headway).toInt())
            val drivers = vehicles(slots)
            val entries = DoubleArray(slots) { -(it + 0.4 * drivers[it].jitter.toDouble()) * way.lap / slots }
            val fronts = FloatArray(slots) { drivers[it].model.half }
            val rears = FloatArray(slots) { fronts[it] + if (drivers[it].beside == null) 0f else BESIDE_BEHIND }
            return way.schedule(direction, entries, fronts, rears) to drivers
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
            for (road in laneRuns) {
                val lane = road.lane
                if (lane.path.boxDistance(x, z) >= reach) continue
                val length = lane.path.length
                for (run in road.runs) {
                    val schedule = if (signals == null) null else run.schedule
                    val vehicles = if (schedule == null) run.vehicles else run.scheduled
                    for (slot in vehicles.indices) {
                        val vehicle = vehicles[slot]
                        val travelled = if (schedule != null) {
                            schedule.position(slot, signals!!)
                        } else {
                            val start = (slot + 0.4f * vehicle.jitter) * run.spacing
                            (start.toDouble() + lane.speed.toDouble() * (signals ?: time)) % length.toDouble()
                        }
                        if (travelled.isNaN()) continue
                        val along = if (run.direction > 0) travelled.toFloat() else length - travelled.toFloat()
                        into.offer(lane, run.direction, keep, along, length, vehicle, x, z, reach)
                    }
                }
            }
            into.settle(distance, reach, limits, region)
        }
    }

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
            val ends = when {
                vehicle.special != null -> max(vehicle.special.length, 4f)
                vehicle.model.isBus -> 2 * vehicle.model.half
                else -> 4f
            }
            val side = if (vehicle.special == null && vehicle.model.isScooter) lane.scooterSide else lane.carSide
            put(lane, direction, side * direction * keep, along, length, ends, vehicle, false, x, z, reach)
            if (vehicle.beside == null) return
            val behind = along - BESIDE_BEHIND * direction
            if (behind > 0 && behind < length) {
                put(lane, direction, (lane.scooterSide - BESIDE_ACROSS) * direction * keep, behind, length, 4f, vehicle, true, x, z, reach)
            }
        }

        private fun put(
            lane: Lane, direction: Float, across: Float, along: Float, length: Float, ends: Float, vehicle: Vehicle, beside: Boolean,
            x: Float, z: Float, reach: Float,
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
            places[at * PLACE + 3] = spot[3] * direction
            places[at * PLACE + 4] = spot[4] * direction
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
                keep(at, drawn, if (!isBeside[at] && vehicle.special != null) vehicle.specialTint else paint, shown)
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
