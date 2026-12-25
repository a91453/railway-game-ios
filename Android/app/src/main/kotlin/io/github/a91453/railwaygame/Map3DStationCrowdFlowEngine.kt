package io.github.a91453.railwaygame

import java.text.Normalizer
import io.github.a91453.railwaygame.Map3DStationCrowdFlowRegistry as Registry

/*
 * Decision 2048: the Android copy of iOS's decision 1518
 * (Sources/GamePresentation/Map3DStationCrowdFlowEngine.swift), the integer
 * engine of the station crowd flow contract ([Map3DStationCrowdFlowRegistry]).
 * No floating point, no randomness, no rendering, no state: the same inputs give
 * the same figures, door by door and station by station, as on iOS. Functions
 * have their Swift names. Swift's 64-bit `Int` is `Int` here, with `Long` where
 * a product or a sum could pass 32 bits.
 */

/** Why the engine refused an input; [toString] reads as Swift prints it. */
internal sealed interface Map3DStationCrowdFlowError {
    data class WaitingOutOfRange(val value: Int) : Map3DStationCrowdFlowError {
        override fun toString() = "waitingOutOfRange($value)"
    }

    data class AreaOutOfRange(val value: Int) : Map3DStationCrowdFlowError {
        override fun toString() = "areaOutOfRange($value)"
    }

    data class WidthOutOfRange(val value: Int) : Map3DStationCrowdFlowError {
        override fun toString() = "widthOutOfRange($value)"
    }

    data class CarCountOutOfRange(val value: Int) : Map3DStationCrowdFlowError {
        override fun toString() = "carCountOutOfRange($value)"
    }

    data class DoorsPerCarOutOfRange(val value: Int) : Map3DStationCrowdFlowError {
        override fun toString() = "doorsPerCarOutOfRange($value)"
    }

    /** Not even one file fits between the yellow lines. */
    data class PlatformTooNarrowForQueue(val queueDepthMm: Int) : Map3DStationCrowdFlowError {
        override fun toString() = "platformTooNarrowForQueue(queueDepthMm: $queueDepthMm)"
    }

    data object EmptyStationID : Map3DStationCrowdFlowError {
        override fun toString() = "emptyStationID"
    }

    data class DuplicateStationID(val stationID: String) : Map3DStationCrowdFlowError {
        override fun toString() = "duplicateStationID(\"$stationID\")"
    }

    data object MultipleFocusedStations : Map3DStationCrowdFlowError {
        override fun toString() = "multipleFocusedStations"
    }

    data class DesiredActorsOutOfRange(val stationID: String, val value: Int) : Map3DStationCrowdFlowError {
        override fun toString() = "desiredActorsOutOfRange(\"$stationID\", $value)"
    }

    data class DistanceOutOfRange(val stationID: String, val value: Int) : Map3DStationCrowdFlowError {
        override fun toString() = "distanceOutOfRange(\"$stationID\", $value)"
    }

    data class CaseInputMissing(val caseID: String) : Map3DStationCrowdFlowError {
        override fun toString() = "caseInputMissing(\"$caseID\")"
    }
}

/** What Swift throws as [Map3DStationCrowdFlowError] itself. */
internal class Map3DStationCrowdFlowException(val error: Map3DStationCrowdFlowError) : Exception(error.toString())

/** What one platform face shows. */
internal data class Map3DStationCrowdPlatformResult(
    val densityPer100Sqm: Int,
    val level: Map3DStationCrowdDensityLevel,
    val platformOvercrowded: Boolean,
    val desiredActors: Int,
    val queueDepthMm: Int,
    val queueFile: Map3DStationCrowdQueueFile,
    /**
     * Each lane's centre, measured from the edge of the platform the train stops
     * at; every lane lies wholly behind the yellow line.
     */
    val laneCenterOffsetsMm: List<Int>,
    val totalDoorZones: Int,
    /** Figures at each door, car by car, door by door; sums to [desiredActors]. */
    val doorZoneActors: List<Int>,
    val maxQueueRows: Int,
    val withinYellowLine: Boolean,
)

internal data class Map3DStationCrowdSceneAllocation(
    val stationID: String,
    val desiredActors: Int,
    val lod: Map3DStationCrowdLOD,
    val drawnActors: Int,
)

/**
 * What the whole scene draws; [allocations] in priority order (the focused
 * station, then nearer, then by station id).
 */
internal data class Map3DStationCrowdSceneResult(
    val tier: Map3DStationCrowdDeviceTier,
    val maxScenePedestrians: Int,
    /** `Long`: the number of stations has no limit. */
    val totalDemand: Long,
    val drawn: Int,
    val focusFloor: Int,
    val focusDrawn: Int,
    val animatedDrawn: Int,
    val staticDrawn: Int,
    val allocations: List<Map3DStationCrowdSceneAllocation>,
)

internal object Map3DStationCrowdFlowEngine {
    private fun refuse(error: Map3DStationCrowdFlowError): Nothing = throw Map3DStationCrowdFlowException(error)

    // 1. Density and representative figures

    /** `(waitingPassengers * 100) / usableAreaSqm`, rounded down. */
    fun densityPer100Sqm(waitingPassengers: Int, usableAreaSqm: Int): Int {
        if (waitingPassengers !in 0..Registry.MAX_WAITING_PASSENGERS) {
            refuse(Map3DStationCrowdFlowError.WaitingOutOfRange(waitingPassengers))
        }
        if (usableAreaSqm !in 1..Registry.MAX_USABLE_AREA_SQM) {
            refuse(Map3DStationCrowdFlowError.AreaOutOfRange(usableAreaSqm))
        }
        return (waitingPassengers * 100) / usableAreaSqm
    }

    /** The highest level whose start the density reaches. */
    fun densityLevel(densityPer100Sqm: Int): Map3DStationCrowdDensityLevel {
        var level = Map3DStationCrowdDensityLevel.SPARSE
        for (threshold in Registry.DENSITY_THRESHOLDS) {
            if (densityPer100Sqm >= threshold.fromPer100Sqm) level = threshold.level
        }
        return level
    }

    /**
     * One figure per passenger up to 20, then one per four more, never more than
     * [Map3DStationCrowdFlowRegistry.MAX_PLATFORM_ACTORS].
     */
    fun desiredActors(waitingPassengers: Int): Int {
        if (waitingPassengers <= 0) return 0
        val passThrough = Registry.COMPRESSION_PASS_THROUGH
        val raw = if (waitingPassengers <= passThrough) {
            waitingPassengers
        } else {
            passThrough + (waitingPassengers - passThrough) / Registry.COMPRESSION_DIVISOR
        }
        return minOf(Registry.MAX_PLATFORM_ACTORS, raw)
    }

    // 2. Yellow line and door queues

    /**
     * Each door zone's weight: the middle car or cars (under the stairs and
     * escalators) `+250‰`, the two end cars `-200‰` (from three cars on), the
     * rest `1000‰`.
     */
    fun doorZoneWeightsPermille(carCount: Int, doorsPerCar: Int): List<Int> = buildList {
        for (car in 0 until carCount) {
            val weight = when {
                car == (carCount - 1) / 2 || car == carCount / 2 ->
                    Registry.BASE_ZONE_WEIGHT_PERMILLE + Registry.HOT_ZONE_BONUS_PERMILLE
                carCount >= 3 && (car == 0 || car == carCount - 1) ->
                    Registry.BASE_ZONE_WEIGHT_PERMILLE - Registry.COLD_ZONE_PENALTY_PERMILLE
                else -> Registry.BASE_ZONE_WEIGHT_PERMILLE
            }
            repeat(doorsPerCar) { add(weight) }
        }
    }

    /**
     * Largest remainder: each zone gets `total * weight / sum` rounded down, and
     * the people left over go one each to the zones with the largest remainders
     * (the lower index first on a tie). The result sums to [total] exactly and
     * has no negative entry. [weights] must be positive.
     */
    fun partition(total: Int, weights: List<Int>): List<Int> {
        val whole = weights.sumOf { it.toLong() }
        if (total <= 0 || whole <= 0) return List(weights.size) { 0 }
        val shares = IntArray(weights.size) { (total.toLong() * weights[it] / whole).toInt() }
        val rests = LongArray(weights.size) { total.toLong() * weights[it] % whole }
        val left = total - shares.sum()
        // `sortedByDescending` is stable, so the lower index stays first on a tie.
        for (index in weights.indices.sortedByDescending { rests[it] }.take(left)) shares[index] += 1
        return shares.asList()
    }

    fun evaluatePlatform(input: Map3DStationCrowdPlatformInput): Map3DStationCrowdPlatformResult {
        val density = densityPer100Sqm(input.waitingPassengers, input.usableAreaSqm)
        if (input.platformWidthMm !in 1..Registry.MAX_PLATFORM_WIDTH_MM) {
            refuse(Map3DStationCrowdFlowError.WidthOutOfRange(input.platformWidthMm))
        }
        if (input.carCount !in Registry.CAR_COUNT_RANGE) {
            refuse(Map3DStationCrowdFlowError.CarCountOutOfRange(input.carCount))
        }
        if (input.doorsPerCar !in Registry.DOORS_PER_CAR_RANGE) {
            refuse(Map3DStationCrowdFlowError.DoorsPerCarOutOfRange(input.doorsPerCar))
        }
        val setback = Registry.YELLOW_LINE_SETBACK_MM
        val spacing = Registry.QUEUE_SPACING_MM
        val depth = input.platformWidthMm - (if (input.isIslandPlatform) 2 * setback else setback)
        if (depth < spacing) refuse(Map3DStationCrowdFlowError.PlatformTooNarrowForQueue(depth))
        val file = if (depth < Registry.MIN_SAFE_QUEUE_DEPTH_MM) {
            Map3DStationCrowdQueueFile.NARROW_PLATFORM_SINGLE_FILE
        } else {
            Map3DStationCrowdQueueFile.DOUBLE_FILE
        }
        val lanes = if (file == Map3DStationCrowdQueueFile.NARROW_PLATFORM_SINGLE_FILE) 1 else 2
        val offsets = List(lanes) { setback + spacing / 2 + it * spacing }
        val within = offsets.all { it - spacing / 2 >= setback && it + spacing / 2 <= setback + depth }
        val level = densityLevel(density)
        val actors = desiredActors(input.waitingPassengers)
        val shares = partition(actors, doorZoneWeightsPermille(input.carCount, input.doorsPerCar))
        val rows = ((shares.maxOrNull() ?: 0) + lanes - 1) / lanes
        return Map3DStationCrowdPlatformResult(
            densityPer100Sqm = density, level = level,
            platformOvercrowded = level == Map3DStationCrowdDensityLevel.CRUSH_WARNING,
            desiredActors = actors, queueDepthMm = depth, queueFile = file, laneCenterOffsetsMm = offsets,
            totalDoorZones = input.carCount * input.doorsPerCar, doorZoneActors = shares, maxQueueRows = rows,
            withinYellowLine = within,
        )
    }

    // 3. Distance and the scene budget

    fun lod(cameraDistanceM: Int): Map3DStationCrowdLOD = when {
        cameraDistanceM < Registry.ANIMATED_FULL_BELOW_M -> Map3DStationCrowdLOD.ANIMATED_FULL
        cameraDistanceM < Registry.STATIC_BELOW_M -> Map3DStationCrowdLOD.STATIC_BILLBOARD_OR_LOW_POLY
        else -> Map3DStationCrowdLOD.CULLED
    }

    /**
     * Swift's strings are equal when their canonical forms are ("é" in one
     * character or in two), Kotlin's only when their characters are.
     */
    private fun canonical(id: String): String =
        if (id.all { it.code < 0x80 }) id else Normalizer.normalize(id, Normalizer.Form.NFC)

    /**
     * Swift's `unicodeScalars.lexicographicallyPrecedes`. Kotlin's own order goes
     * by UTF-16 unit, which puts U+10000 and above before U+E000–U+FFFF.
     */
    private fun compareScalars(a: String, b: String): Int {
        var i = 0
        while (i < a.length && i < b.length) {
            val x = a.codePointAt(i)
            val y = b.codePointAt(i)
            if (x != y) return x.compareTo(y)
            i += Character.charCount(x)
        }
        return a.length.compareTo(b.length)
    }

    private val priority = Comparator<Map3DStationCrowdSceneStation> { a, b ->
        when {
            a.isFocusedStation != b.isFocusedStation -> if (a.isFocusedStation) -1 else 1
            a.cameraDistanceM != b.cameraDistanceM -> a.cameraDistanceM.compareTo(b.cameraDistanceM)
            else -> compareScalars(a.stationID, b.stationID)
        }
    }

    /**
     * Culled stations want nobody. When the rest want more than the tier allows,
     * the focused station first keeps `min(its want, 400‰ of the cap)`; the room
     * left is shared in proportion to what each station (the focused one's
     * remainder included) still wants, rounded down, and the figures left over go
     * one each in priority order to the stations whose share was rounded. Never
     * more than the cap, never more than a station wants.
     */
    fun allocateScene(
        tier: Map3DStationCrowdDeviceTier, stations: List<Map3DStationCrowdSceneStation>,
    ): Map3DStationCrowdSceneResult {
        val seen = HashSet<String>()
        var focusedCount = 0
        for (station in stations) {
            if (station.stationID.isEmpty()) refuse(Map3DStationCrowdFlowError.EmptyStationID)
            if (!seen.add(canonical(station.stationID))) {
                refuse(Map3DStationCrowdFlowError.DuplicateStationID(station.stationID))
            }
            if (station.desiredActors !in 0..Registry.MAX_SCENE_DESIRED_ACTORS) {
                refuse(Map3DStationCrowdFlowError.DesiredActorsOutOfRange(station.stationID, station.desiredActors))
            }
            if (station.cameraDistanceM !in 0..Registry.MAX_CAMERA_DISTANCE_M) {
                refuse(Map3DStationCrowdFlowError.DistanceOutOfRange(station.stationID, station.cameraDistanceM))
            }
            if (station.isFocusedStation) focusedCount += 1
        }
        if (focusedCount > 1) refuse(Map3DStationCrowdFlowError.MultipleFocusedStations)

        val cap = Registry.maxScenePedestrians(tier)
        val order = stations.sortedWith(priority)
        val levels = order.map { lod(it.cameraDistanceM) }
        val demand = IntArray(order.size) { if (levels[it] == Map3DStationCrowdLOD.CULLED) 0 else order[it].desiredActors }
        val total = demand.sumOf { it.toLong() }
        val focusIndex = order.indexOfFirst { it.isFocusedStation }
        val floor = if (focusIndex < 0) {
            0
        } else {
            minOf(demand[focusIndex], cap * Registry.MIN_FOCUSED_STATION_SHARE_PERMILLE / 1_000)
        }

        var drawn = demand
        if (total > cap) {
            val rest = demand.copyOf()
            drawn = IntArray(order.size)
            if (focusIndex >= 0) {
                drawn[focusIndex] = floor
                rest[focusIndex] -= floor
            }
            val room = (cap - floor).toLong()
            val restSum = rest.sumOf { it.toLong() }
            val rounded = BooleanArray(order.size)
            for (index in order.indices) {
                drawn[index] += (room * rest[index] / restSum).toInt()
                rounded[index] = room * rest[index] % restSum > 0
            }
            var left = cap - drawn.sum()
            for (index in order.indices) {
                if (left > 0 && rounded[index]) {
                    drawn[index] += 1
                    left -= 1
                }
            }
        }

        val allocations = order.indices.map {
            Map3DStationCrowdSceneAllocation(order[it].stationID, order[it].desiredActors, levels[it], drawn[it])
        }
        return Map3DStationCrowdSceneResult(
            tier = tier, maxScenePedestrians = cap, totalDemand = total, drawn = drawn.sum(), focusFloor = floor,
            focusDrawn = if (focusIndex < 0) 0 else drawn[focusIndex],
            animatedDrawn = allocations.filter { it.lod == Map3DStationCrowdLOD.ANIMATED_FULL }.sumOf { it.drawnActors },
            staticDrawn = allocations.filter { it.lod == Map3DStationCrowdLOD.STATIC_BILLBOARD_OR_LOW_POLY }
                .sumOf { it.drawnActors },
            allocations = allocations,
        )
    }

    // 4. The 16 standard cases

    /** The case's line, in the exact form of its `expected`. */
    fun format(standardCase: Map3DStationCrowdCase): String {
        val id = standardCase.id
        fun missing(): Nothing = refuse(Map3DStationCrowdFlowError.CaseInputMissing(id))
        return when (standardCase.kind) {
            Map3DStationCrowdCaseKind.PLATFORM -> {
                val input = standardCase.platform ?: missing()
                val result = evaluatePlatform(input)
                listOf(
                    "$id platform",
                    "waiting=${input.waitingPassengers}",
                    "area=${input.usableAreaSqm}",
                    "density=${result.densityPer100Sqm}",
                    "level=${result.level.rawValue}",
                    "overcrowded=${result.platformOvercrowded}",
                    "actors=${result.desiredActors}",
                    "depth=${result.queueDepthMm}",
                    "file=${result.queueFile.rawValue}",
                    "lanes=${result.laneCenterOffsetsMm.joinToString(",")}",
                    "zones=${result.totalDoorZones}",
                    "doors=${result.doorZoneActors.chunked(input.doorsPerCar).joinToString("/") { it.joinToString(",") }}",
                    "sum=${result.doorZoneActors.sum()}",
                    "maxRows=${result.maxQueueRows}",
                ).joinToString(" ")
            }
            Map3DStationCrowdCaseKind.SCENE -> {
                val result = allocateScene(standardCase.tier ?: missing(), standardCase.stations)
                val alloc = result.allocations.joinToString(",") {
                    "${it.stationID}:${it.drawnActors}/${it.desiredActors}:${it.lod.rawValue}"
                }
                listOf(
                    "$id scene",
                    "tier=${result.tier.rawValue}",
                    "cap=${result.maxScenePedestrians}",
                    "demand=${result.totalDemand}",
                    "drawn=${result.drawn}",
                    "focusFloor=${result.focusFloor}",
                    "focus=${result.focusDrawn}",
                    "animated=${result.animatedDrawn}",
                    "static=${result.staticDrawn}",
                    "alloc=$alloc",
                ).joinToString(" ")
            }
            Map3DStationCrowdCaseKind.LOD -> {
                val distance = standardCase.distanceM ?: missing()
                "$id lod distance=$distance level=${lod(distance).rawValue}"
            }
        }
    }

    /**
     * Every case and scenario recomputed: an empty list when the registry and the
     * engine agree, otherwise one line per problem.
     */
    fun selfCheck(): List<String> = selfCheck(Registry.CASES, Registry.SCENARIOS)

    /** [selfCheck] of other tables, for the tests. */
    fun selfCheck(cases: List<Map3DStationCrowdCase>, scenarios: List<Map3DStationCrowdScenario>): List<String> {
        val problems = mutableListOf<String>()
        val ids = cases.map { it.id }
        val wanted = (1..16).map { if (it < 10) "C0$it" else "C$it" }
        if (ids != wanted) problems += "case ids ${ids.joinToString(", ", "[", "]") { "\"$it\"" }} are not C01...C16"
        for (standardCase in cases) {
            try {
                val line = format(standardCase)
                if (line != standardCase.expected) problems += "${standardCase.id}: $line != ${standardCase.expected}"
                val scenarioID = standardCase.scenarioID
                if (scenarioID != null && scenarios.firstOrNull { it.id == scenarioID }?.input != standardCase.platform) {
                    problems += "${standardCase.id}: inputs differ from scenario $scenarioID"
                }
            } catch (e: Map3DStationCrowdFlowException) {
                problems += "${standardCase.id}: ${e.error}"
            }
        }
        if (scenarios.size != 12 || scenarios.map { it.id }.toSet().size != 12) {
            problems += "the registry does not hold 12 unique scenarios"
        }
        for (scenario in scenarios) {
            try {
                val result = evaluatePlatform(scenario.input)
                if (result.doorZoneActors.sum() != result.desiredActors || result.doorZoneActors.any { it < 0 }) {
                    problems += "${scenario.id}: door zones do not conserve the figures"
                }
                if (!result.withinYellowLine) problems += "${scenario.id}: a lane crosses the yellow line"
            } catch (e: Map3DStationCrowdFlowException) {
                problems += "${scenario.id}: ${e.error}"
            }
        }
        return problems
    }
}
