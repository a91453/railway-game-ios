package io.github.a91453.railwaygame

/*
 * Decision 2150 (Android port of decision 169): the door crowding rules of
 * `Sources/GameCore/Railway/DoorCrowding.swift`, rule for rule, over plain
 * values.
 *
 * The crowd at a train's doors slows passenger alighting and boarding by
 * `ceil(count ÷ rate × (1 + 1.5 × crowd⁴))`, evaluated purely in integer
 * thousandths, where `crowd` is the larger of the train's onboard ratio over
 * its rated capacity and the station's waiting count over its capacity,
 * capped at 1,100 (1.1).
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world. Where Swift traps on integer overflow this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift source.
 */

/** A train snapshot as read by door crowding queries. */
internal data class DoorCrowdTrain(
    val id: Long,
    val ratedCapacity: Long,
    val riderCount: Long = 0L,
)

/** A line snapshot as read by door crowding queries (freight lines are exempt). */
internal data class DoorCrowdLine(
    val id: Long,
    val assignedTrains: Set<Long> = emptySet(),
    val isFreight: Boolean = false,
)

/** A station snapshot as read by door crowding queries. */
internal data class DoorCrowdStation(
    val id: Long,
    val waitingCount: Long = 0L,
    val capacity: Long = DoorCrowdingEngine.DEFAULT_STATION_CAPACITY,
)

/** World snapshot read and transformed by door crowding rules. */
internal data class DoorCrowdWorld(
    val doorCrowding: Boolean = false,
    val trains: List<DoorCrowdTrain> = emptyList(),
    val lines: List<DoorCrowdLine> = emptyList(),
    val stations: List<DoorCrowdStation> = emptyList(),
)

/** The door crowding rules of decision 169 (`DoorCrowding`). */
internal object DoorCrowdingEngine {
    /** Maximum crowd counted, in thousandths of rated capacity (`DoorCrowding.limit`). */
    const val LIMIT: Long = 1_100L

    /** Fourth-power exchange lengthening coefficient, in thousandths (`DoorCrowding.coefficient`). */
    const val COEFFICIENT: Long = 1_500L

    /** Default unexpanded station holding capacity (`StationPassengers.capacity`). */
    const val DEFAULT_STATION_CAPACITY: Long = 4_000L

    /**
     * Crowd at the doors of a train rated for [rated] passengers with [riders]
     * on board, at a station holding [holds] where [waiting] wait, in
     * thousandths: the larger of the train's and station's ratios, capped at
     * [LIMIT] (`DoorCrowding.crowd(riders:rated:waiting:holds:)`).
     */
    fun crowd(
        riders: Long,
        rated: Long,
        waiting: Long,
        holds: Long = DEFAULT_STATION_CAPACITY,
    ): Long {
        val train = if (rated > 0L) Math.multiplyExact(maxOf(0L, riders), 1_000L) / rated else 0L
        val platform = Math.multiplyExact(maxOf(0L, waiting), 1_000L) / maxOf(1L, holds)
        return minOf(maxOf(train, platform), LIMIT)
    }

    /**
     * Exchange duration multiplier in thousandths for [crowd] (thousandths of
     * rated capacity): `1,000 + 1,500 × crowd⁴ ÷ 1,000³`, each power rounded
     * down to a thousandth (`DoorCrowding.multiplier(crowd:)`).
     */
    fun multiplier(crowd: Long): Long {
        val x = minOf(maxOf(0L, crowd), LIMIT)
        val square = x * x / 1_000L
        val fourth = square * square / 1_000L
        return 1_000L + COEFFICIENT * fourth / 1_000L
    }

    /**
     * Whole seconds [count] passengers take to alight or board at [rate] a
     * second in [crowd] thousandths, rounded up. Falls back to uncrowded time
     * if `count × multiplier` overflows `Long`
     * (`DoorCrowding.exchangeSeconds(_:rate:crowd:)`).
     */
    fun exchangeSeconds(count: Long, rate: Long, crowd: Long): Long {
        require(rate >= 1L) { "A train's doors pass someone a second" }
        val clamped = maxOf(0L, count)
        val uncrowded = clamped / rate + if (clamped % rate == 0L) 0L else 1L
        if (crowd <= 0L) return uncrowded
        val scaled = try {
            Math.multiplyExact(clamped, multiplier(crowd))
        } catch (_: ArithmeticException) {
            return uncrowded
        }
        val per = Math.multiplyExact(rate, 1_000L)
        return scaled / per + if (scaled % per == 0L) 0L else 1L
    }

    /** Pure-value toggle mirroring `GameWorld.setDoorCrowding(_:)`. */
    fun setDoorCrowding(world: DoorCrowdWorld, enabled: Boolean): DoorCrowdWorld =
        if (enabled == world.doorCrowding) world else world.copy(doorCrowding = enabled)

    /**
     * Crowd at the doors of train [trainId] at [stationId] in thousandths
     * (`GameWorld.doorCrowd(of:at:)`). Returns 0 when door crowding is off,
     * for a freight line's train, or for an unknown train.
     */
    fun doorCrowd(world: DoorCrowdWorld, trainId: Long, stationId: Long): Long {
        if (!world.doorCrowding) return 0L
        val train = world.trains.firstOrNull { it.id == trainId } ?: return 0L
        if (world.lines.firstOrNull { trainId in it.assignedTrains }?.isFreight == true) return 0L
        val station = world.stations.firstOrNull { it.id == stationId }
        val waiting = station?.waitingCount ?: 0L
        val holds = station?.capacity ?: DEFAULT_STATION_CAPACITY
        return crowd(riders = train.riderCount, rated = train.ratedCapacity, waiting = waiting, holds = holds)
    }
}
