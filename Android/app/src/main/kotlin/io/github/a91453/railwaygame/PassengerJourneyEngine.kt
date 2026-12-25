package io.github.a91453.railwaygame

/*
 * Decision 2157: the services a passenger group has chosen, which of them it
 * is on, and how one pair's passengers are shared among its routes. A 1:1 port
 * of GameCore's `Passenger/PassengerJourney.swift`.
 *
 * Pure values, whole numbers only: what Swift changes in place comes back as a
 * new value. GameCore stays the one authority for a world's passengers, and
 * nothing in the app reads this yet. IDs and pattern numbers are `Long`, as
 * Swift's `Int` is 64 bits wide. Where Swift traps this throws. Change iOS
 * first: the tests read the Swift source.
 */

/** Which way along a line a trip goes (iOS `LineDirection`). */
internal enum class PaxJourneyDirection(override val rawValue: String) : MultiRegionRawValue {
    /** From the first stop toward the last. */
    OUTBOUND("outbound"),

    /** Back toward the first. */
    INBOUND("inbound"),
    ;

    /** The other way along the line. */
    val opposite: PaxJourneyDirection get() = if (this == OUTBOUND) INBOUND else OUTBOUND
}

/**
 * One ride of a journey (iOS `PassengerJourneyLeg`, which is a
 * `PassengerRouteLeg` without its running time).
 */
internal data class PaxJourneyLeg(
    val line: Long,
    /** `null` for the line's own service; otherwise its pattern's index. */
    val pattern: Long?,
    val direction: PaxJourneyDirection,
    val from: Long,
    val to: Long,
) : MultiRegionEncodable {
    /** The leg once the line's pattern [pattern] is gone: a later pattern moves down one. */
    fun reindexed(pattern: Long): PaxJourneyLeg {
        val previous = this.pattern
        return if (previous == null || previous <= pattern) this else copy(pattern = previous - 1L)
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "line" to MultiRegionJson.number(line),
        "pattern" to pattern?.let(MultiRegionJson::number),
        "direction" to direction.toJson(),
        "from" to MultiRegionJson.number(from),
        "to" to MultiRegionJson.number(to),
    )

    companion object {
        fun fromJson(json: JsonValue): PaxJourneyLeg {
            val members = MultiRegionJsonObject(json)
            return PaxJourneyLeg(
                line = members.long("line"),
                pattern = members.optional("pattern")?.let(MultiRegionJson::asLong),
                direction = members.enum("direction"),
                from = members.long("from"),
                to = members.long("to"),
            )
        }
    }
}

/**
 * A chosen route and the leg a waiting or riding group is completing (iOS
 * `PassengerJourney`). Its origin stays fixed, so passengers changing trains
 * stay in that station's ledger. Each leg starts where the one before ends, or
 * at a station a walk away; the world checks the walks.
 */
@ConsistentCopyVisibility
internal data class PaxJourney private constructor(
    val origin: Long,
    val destination: Long,
    val legs: List<PaxJourneyLeg>,
    /** The index in [legs] of the leg being completed. */
    val current: Int,
) : MultiRegionEncodable {
    val leg: PaxJourneyLeg get() = legs[current]

    /** The journey on its next leg, or `null` on the last. */
    val next: PaxJourney? get() = if (current + 1 < legs.size) copy(current = current + 1) else null

    /**
     * The journey once line [line]'s pattern [pattern] is gone, or `null` when
     * it still needed it. Completed legs are history, and a rider may finish
     * the removed service's current leg on its unchanged timetable.
     */
    fun reindexed(line: Long, pattern: Long, riding: Boolean): PaxJourney? {
        val pending = if (riding) current + 1 else current
        if (legs.drop(pending).any { it.line == line && it.pattern == pattern }) return null
        return copy(legs = legs.mapIndexed { index, leg -> if (index >= current && leg.line == line) leg.reindexed(pattern) else leg })
    }

    /** The journey once line [line]'s stops are reversed: the same stations, the other way along the line. */
    fun reversingDirections(line: Long): PaxJourney =
        copy(legs = legs.map { if (it.line == line) it.copy(direction = it.direction.opposite) else it })

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "origin" to MultiRegionJson.number(origin),
        "destination" to MultiRegionJson.number(destination),
        "legs" to MultiRegionJson.array(legs),
        "current" to MultiRegionJson.number(current.toLong()),
    )

    companion object {
        /** The most legs a journey has. */
        const val MAXIMUM_LEGS = 32

        /** The journey from [origin] along the route [legs], on its first leg, or `null` when they make none. */
        fun of(origin: Long, legs: List<PaxJourneyLeg>): PaxJourney? {
            val last = legs.lastOrNull() ?: return null
            return if (isValid(origin, last.to, legs)) PaxJourney(origin, last.to, legs.toList(), 0) else null
        }

        fun fromJson(json: JsonValue): PaxJourney {
            val members = MultiRegionJsonObject(json)
            val origin = members.long("origin")
            val destination = members.long("destination")
            val legs = members.list("legs", PaxJourneyLeg::fromJson)
            val current = members.long("current")
            if (!isValid(origin, destination, legs) || current !in legs.indices) {
                throw MultiRegionDecodingException("A passenger journey has one to 32 service legs and a valid current leg.")
            }
            return PaxJourney(origin, destination, legs, current.toInt())
        }

        private fun isValid(origin: Long, destination: Long, legs: List<PaxJourneyLeg>): Boolean =
            legs.size in 1..MAXIMUM_LEGS && origin != destination &&
                legs.first().from == origin && legs.last().to == destination &&
                legs.all { it.from != it.to && (it.pattern == null || it.pattern in 0L..<Long.MAX_VALUE) }
    }
}

/**
 * How a game's passengers are routed (iOS `PassengerRoutingMode`): by line
 * alone, as in saves from before network routing, or on a whole journey chosen
 * when they are released.
 */
internal enum class PaxJourneyRoutingMode(override val rawValue: String) : MultiRegionRawValue {
    DIRECT("direct"),
    NETWORK("network"),
}

/** How many of a group take each route, and the balance carried on. */
internal data class PaxJourneyAllocation(val shares: List<Long>, val balance: PaxJourneyRouteBalance)

/**
 * The route shares of one pair of stations carried from one minute's release
 * to the next (iOS `PassengerRouteBalance`): a batch is split as minute steps
 * would split it.
 */
internal data class PaxJourneyRouteBalance(
    val origin: Long,
    val destination: Long,
    val journeys: List<PaxJourney>,
    val weights: List<Long>,
    val balances: List<Long>,
) : MultiRegionEncodable {
    /** Shares [count] passengers out by smooth weighted round robin: ties go to the earlier route. */
    fun allocate(count: Long): PaxJourneyAllocation {
        require(count >= 0L) { "allocate needs a count of passengers" }
        val total = weights.fold(0L, Math::addExact)
        val shares = LongArray(weights.size)
        val credit = balances.toLongArray()
        for (passenger in 0..<count) {
            for (choice in weights.indices) credit[choice] = Math.addExact(credit[choice], weights[choice])
            // The first of the largest.
            val selected = weights.indices.maxBy { credit[it] }
            shares[selected] += 1L
            credit[selected] = Math.subtractExact(credit[selected], total)
        }
        return PaxJourneyAllocation(shares.toList(), copy(balances = credit.toList()))
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "origin" to MultiRegionJson.number(origin),
        "destination" to MultiRegionJson.number(destination),
        "journeys" to MultiRegionJson.array(journeys),
        "weights" to MultiRegionJson.numbers(weights),
        "balances" to MultiRegionJson.numbers(balances),
    )

    companion object {
        /** Reads a balance; as on iOS, whether its lists match is the world's to check. */
        fun fromJson(json: JsonValue): PaxJourneyRouteBalance {
            val members = MultiRegionJsonObject(json)
            return PaxJourneyRouteBalance(
                origin = members.long("origin"),
                destination = members.long("destination"),
                journeys = members.list("journeys", PaxJourney::fromJson),
                weights = members.longs("weights"),
                balances = members.longs("balances"),
            )
        }
    }
}
