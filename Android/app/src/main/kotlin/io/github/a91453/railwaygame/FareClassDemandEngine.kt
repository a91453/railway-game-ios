package io.github.a91453.railwaygame

/*
 * Decision 2163 (iOS decision 1138): how a line's train fare classes affect
 * ordinary and intercity passenger demand — a 1:1 port of GameCore's
 * `Passenger/FareClassDemand.swift`.
 *
 * A line's fare class is the mean of its assigned trains' fare classes (both
 * its own service and its patterns), rounded half up to the nearest thousandth;
 * a line with no train, or that does not exist, keeps the standard fare class
 * (`1_000`). The demand kept in thousandths follows `FareRules.demandFactor`
 * against the standard fare class as baseline.
 *
 * Everything is nested in [FareClassDemandEngine] so the package gains a single
 * top-level symbol. Pure values, whole numbers only. GameCore remains the sole
 * authority for a running game; nothing in the app reads this yet. Where Swift
 * traps on integer overflow this throws [ArithmeticException]. Change iOS
 * first: the tests read and lock the Swift source.
 */

/** Pure rules of `Sources/GameCore/Passenger/FareClassDemand.swift`. */
internal object FareClassDemandEngine {
    /** Standard fare class (1.000×, iOS `Train.standardFareClass`). */
    const val STANDARD_FARE_CLASS: Long = TrainTypeEngine.STANDARD_FARE_CLASS

    /** A train as read by [FareClassDemandEngine] (iOS `Train`). */
    data class TrainSnapshot(
        val id: Long,
        val fareClass: Long = STANDARD_FARE_CLASS,
    )

    /**
     * A line's train assignments as read by [FareClassDemandEngine]
     * (iOS `ServiceLine.assignedTrains`).
     */
    data class LineSnapshot(
        val id: Long,
        val assignedTrains: List<Long> = emptyList(),
    ) {
        companion object {
            /** Mirrors `ServiceLine.assignedTrains`: `(trains + patterns.flatMap(\.trains)).sorted()`. */
            fun of(id: Long, trains: List<Long>, patternTrains: List<List<Long>> = emptyList()): LineSnapshot =
                LineSnapshot(id = id, assignedTrains = (trains + patternTrains.flatten()).sorted())
        }
    }

    /** Part of `GameWorld` read by [FareClassDemandEngine]. */
    data class World(
        val accountsMode: EconomyMode = EconomyMode.FREE,
        val lines: List<LineSnapshot> = emptyList(),
        val trains: List<TrainSnapshot> = emptyList(),
    )

    /**
     * The fare class of line [lineId]: the mean of its assigned trains'
     * `fareClass`, to the nearest thousandth, half up; [STANDARD_FARE_CLASS]
     * for a line with no train or that does not exist (`GameWorld.fareClass(ofLine:)`).
     */
    fun fareClass(world: World, lineId: Long): Long {
        val line = world.lines.firstOrNull { it.id == lineId } ?: return STANDARD_FARE_CLASS
        val byId = world.trains.associateBy { it.id }
        return meanFareClass(line.assignedTrains.mapNotNull { byId[it]?.fareClass })
    }

    /**
     * The mean of [classes], half up; [STANDARD_FARE_CLASS] for none
     * (`GameWorld.meanFareClass(_:)`).
     */
    fun meanFareClass(classes: List<Long>): Long {
        if (classes.isEmpty()) return STANDARD_FARE_CLASS
        val count = classes.size.toLong()
        val sum = classes.fold(0L, Math::addExact)
        return Math.addExact(Math.multiplyExact(sum, 2L), count) / Math.multiplyExact(count, 2L)
    }

    /**
     * How much of a pair's demand a line of [fareClass] keeps, in thousandths:
     * the fare elasticity curve at [fareClass] against [STANDARD_FARE_CLASS]
     * (`GameWorld.fareClassKeep(_:)`).
     */
    fun fareClassKeep(fareClass: Long): Long =
        FareRules.demandFactor(fare = Money(fareClass), baseline = Money(STANDARD_FARE_CLASS))

    /**
     * Each line's keep that is not the whole (`!= 1_000`), for a plan: empty
     * for a company that keeps no books and while every train has
     * [STANDARD_FARE_CLASS] (`GameWorld.fareClassKeeps()`).
     */
    fun fareClassKeeps(world: World): Map<Long, Long> {
        if (world.accountsMode != EconomyMode.MANAGEMENT || world.trains.none { it.fareClass != STANDARD_FARE_CLASS }) {
            return emptyMap()
        }
        val classes = world.trains.associate { it.id to it.fareClass }
        val keeps = LinkedHashMap<Long, Long>()
        for (line in world.lines) {
            val keep = fareClassKeep(meanFareClass(line.assignedTrains.mapNotNull { classes[it] }))
            if (keep != 1_000L) keeps[line.id] = keep
        }
        return keeps
    }

    /**
     * [trips] as line [lineId]'s fare class leaves them, rounded half up
     * (`GameWorld.fareClassKept(_:on:keeps:)`).
     */
    fun fareClassKept(trips: Long, lineId: Long, keeps: Map<Long, Long>): Long {
        if (trips <= 0L) return trips
        val keep = keeps[lineId] ?: return trips
        return Math.addExact(Math.multiplyExact(trips, keep), 500L) / 1_000L
    }
}
