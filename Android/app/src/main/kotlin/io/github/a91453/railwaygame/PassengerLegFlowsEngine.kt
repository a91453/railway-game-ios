package io.github.a91453.railwaygame

/*
 * Decision 2177 (iOS decisions 178 and 2183): how many passengers each hour the kept
 * passenger plan sends along each ride leg of each line, in each direction. A
 * 1:1 port of GameCore's `Passenger/PassengerLegFlows.swift`.
 *
 * A read-only view of a plan already worked out: nothing here is saved, and no
 * route is searched. GameCore stays the one authority, and nothing in the app
 * reads this yet. Where Swift traps this throws. Change iOS first: the tests
 * read the Swift source.
 */

/** The passengers planned to ride one leg of a line, in each hour of the day (iOS `PassengerLegFlow`). */
internal data class PaxLegFlow(
    val line: Long,
    val direction: PaxJourneyDirection,
    /** Where the leg boards and gets off: not always neighbouring stops, as a leg runs over every stop between. */
    val from: Long,
    val to: Long,
    /** 24 entries, hour 0 first. */
    val hourly: List<Long>,
)

/** One of the routes a pair's passengers are split among (iOS `PassengerPlan.Choice`). */
internal data class PaxLegFlowChoice(val journey: PaxJourney, val weight: Long)

/** One pair of stations with trips (iOS `PassengerPlan.Flow`). */
internal data class PaxLegFlowPair(
    val origin: Long,
    val destination: Long,
    /** The line it rides, and which way: all a direct plan says of its way. */
    val trip: PassengerTrip,
    /** Its route choices; none in a direct plan. */
    val choices: List<PaxLegFlowChoice>,
)

/** A passenger plan, as far as its legs' flows are read from it (iOS `PassengerPlan`). */
internal data class PaxLegFlowPlan(
    /** Each pair of stations with trips. */
    val pairs: List<PaxLegFlowPair>,
    /** Each pair's trips in each hour of the day: 24 entries a pair, in the order of [pairs]. */
    val hourly: List<Long>,
)

/** What a world keeps of its passenger plan (iOS `PassengerPlanCache.plan`). */
internal sealed interface PaxLegFlowKept {
    /** None: before a world's first tick, or after a change that forgets it. */
    data object NoPlan : PaxLegFlowKept

    /** The plan worked out; `null` when no pair has trips. */
    data class Plan(val plan: PaxLegFlowPlan?) : PaxLegFlowKept
}

/** What `PassengerLegFlows.swift` adds to `GameWorld`, on values. */
internal object PassengerLegFlowsEngine {
    private const val HOURS = 24

    private data class Key(val line: Long, val direction: PaxJourneyDirection, val from: Long, val to: Long)

    private val inOrder = compareBy<Key>({ it.line }, { it.direction.rawValue }, { it.from }, { it.to })

    /** Whether a plan is kept, so [plannedPassengerLegFlows] answers. */
    fun keepsPassengerPlan(kept: PaxLegFlowKept): Boolean = kept is PaxLegFlowKept.Plan

    /**
     * The planned passengers of every ride leg, by line, direction, then the
     * stations of the leg: `null` when no plan is kept, empty when no pair has
     * trips. A pair's trips in an hour are split among its choices by their
     * weights (largest remainders), and every leg of a choice carries its share.
     * A pair without choices, a direct plan's, rides its one leg on its line
     * (decision 2183).
     */
    fun plannedPassengerLegFlows(kept: PaxLegFlowKept): List<PaxLegFlow>? {
        if (kept !is PaxLegFlowKept.Plan) return null
        val plan = kept.plan ?: return emptyList()
        val sums = HashMap<Key, LongArray>()
        fun carry(key: Key, hour: Int, trips: Long) {
            val hourly = sums.getOrPut(key) { LongArray(HOURS) }
            hourly[hour] = Math.addExact(hourly[hour], trips)
        }
        plan.pairs.forEachIndexed { index, pair ->
            val weights = pair.choices.map { it.weight }
            for (hour in 0..<HOURS) {
                val trips = plan.hourly[index * HOURS + hour]
                if (trips <= 0L) continue
                if (pair.choices.isEmpty()) {
                    carry(Key(pair.trip.line, pair.trip.direction, pair.origin, pair.destination), hour, trips)
                    continue
                }
                CivicRidersEngine.apportion(trips, weights).forEachIndexed { choice, share ->
                    if (share > 0L) {
                        for (leg in pair.choices[choice].journey.legs) carry(Key(leg.line, leg.direction, leg.from, leg.to), hour, share)
                    }
                }
            }
        }
        return sums.keys.sortedWith(inOrder).map { PaxLegFlow(it.line, it.direction, it.from, it.to, sums.getValue(it).toList()) }
    }
}
