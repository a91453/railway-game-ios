package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of decisions 499, 506, 534 and 1153): station
 * waiting-capacity expansion rules (`concourse` 8,000 -> `hall` 16,000),
 * recent full-day checks, and expansion command error precedence, a 1:1 port
 * of `Sources/GameCore/Railway/StationExpansion.swift`.
 *
 * Reuses `Money`, `GameTime`, `MultiRegionJson`, `GameEconomy`,
 * `GameEconSpendOutcome`, `WorldRuleModifiers`, `BuildingSaleAssetKind`,
 * `AssetsAccounts`, `AssetsWorld` and `AssetsEngine.acquireAsset`.
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** How far a station has been expanded (`StationExpansion`, decision 506). */
internal enum class StationExpansion(val rawValue: Int) : MultiRegionEncodable {
    /** First expansion: bigger concourse, 8,000 waiting passengers. */
    CONCOURSE(1),

    /** Second expansion: more platforms and hall, 16,000 waiting passengers. */
    HALL(2),
    ;

    /** The expansion after this one, or `null` for the last (`StationExpansion.next`). */
    val next: StationExpansion?
        get() = fromRawValue(rawValue + 1)

    /** Maximum waiting passengers at a station expanded this far (`StationExpansion.capacity`). */
    val capacity: Long
        get() = when (this) {
            CONCOURSE -> 8_000L
            HALL -> 16_000L
        }

    /** Price of this expansion in cents of NT$ (`StationExpansion.price`). */
    val price: Money
        get() = when (this) {
            CONCOURSE -> Money(3_000_000_000L)
            HALL -> Money(9_000_000_000L)
        }

    /** Required people through the station yesterday before this expansion opens (`StationExpansion.threshold`). */
    val threshold: Long
        get() = when (this) {
            CONCOURSE -> 50_000L
            HALL -> 100_000L
        }

    override fun toJson(): JsonValue = MultiRegionJson.number(rawValue.toLong())

    companion object {
        /** First expansion for an unexpanded station (`StationExpansion.first`). */
        val FIRST: StationExpansion = CONCOURSE

        /** Unexpanded station waiting capacity (`StationPassengers.capacity`). */
        const val BASE_STATION_CAPACITY: Long = 4_000L

        /** Recent days checked for full days, today included (`StationExpansion.fullDaysWindow`, decision 534). */
        const val FULL_DAYS_WINDOW: Long = 7L

        /** Number of full days required within [FULL_DAYS_WINDOW] (`StationExpansion.fullDaysNeeded`, decision 534). */
        const val FULL_DAYS_NEEDED: Long = 4L

        /** Number of full-day bits retained in passenger records (`StationPassengers.fullDaysKept`). */
        const val FULL_DAYS_KEPT: Long = 8L

        fun fromRawValue(rawValue: Int): StationExpansion? =
            entries.firstOrNull { it.rawValue == rawValue }

        fun fromJson(json: JsonValue): StationExpansion {
            val raw = MultiRegionJson.asLong(json)
            if (raw !in Int.MIN_VALUE..Int.MAX_VALUE) {
                throw MultiRegionDecodingException("StationExpansion $raw is out of range.")
            }
            return fromRawValue(raw.toInt())
                ?: throw MultiRegionDecodingException("$raw is not a StationExpansion.")
        }

        fun fromJson(text: String): StationExpansion = fromJson(MultiRegionJson.parse(text))
    }
}

/** A station snapshot as read and updated by [StationExpansionEngine] (`Station`). */
internal data class StationExpStation(
    val id: Long,
    val isDepot: Boolean = false,
    val isSignal: Boolean = false,
    val expansion: StationExpansion? = null,
    /** What its stairs, escalators and lifts add (`GameWorld.undergroundCapacity(of:)`, decision 1854). */
    val linkCapacity: Long = 0L,
) {
    /** Waiting passenger capacity of this station without [linkCapacity] (`Station.capacity`). */
    val capacity: Long
        get() = expansion?.capacity ?: StationExpansion.BASE_STATION_CAPACITY
}

/** Station full-day history slice (`StationPassengers.lastFullDay` / `fullDays`). */
internal data class StationExpPassengers(
    val station: Long,
    val lastFullDay: Long? = null,
    val fullDays: Long = 0L,
) {
    /**
     * Number of days in the [window] days ending on [endingOn] (today included,
     * capped at `fullDaysKept`) on which the station turned passengers away
     * (`StationPassengers.fullDayCount(endingOn:window:)`).
     */
    fun fullDayCount(endingOn: Long, window: Long): Long {
        val last = lastFullDay ?: return 0L
        if (last > endingOn) return 0L
        var count = 0L
        val limit = minOf(window, StationExpansion.FULL_DAYS_KEPT)
        var k = 0L
        while (k < limit) {
            val bit = Math.subtractExact(last, Math.subtractExact(endingOn, k))
            if (bit in 0L..<StationExpansion.FULL_DAYS_KEPT && ((fullDays shr bit.toInt()) and 1L) == 1L) {
                count += 1L
            }
            k += 1L
        }
        return count
    }
}

/** World snapshot read and updated by [StationExpansionEngine] (`GameWorld`). */
internal data class StationExpWorld(
    val clock: GameTime = GameTime.ZERO,
    val stations: List<StationExpStation> = emptyList(),
    val passengers: List<StationExpPassengers> = emptyList(),
    val economy: GameEconomy = GameEconomy(Money.ZERO),
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    val accounts: AssetsAccounts = AssetsAccounts(),
) {
    fun station(id: Long): StationExpStation? = stations.firstOrNull { it.id == id }
}

/** Why [StationExpansionEngine.expandStation] refused (`GameError`). */
internal sealed interface StationExpRefusal {
    data class UnknownStation(val id: Long) : StationExpRefusal
    data class StationIsDepot(val id: Long) : StationExpRefusal
    data class StationIsSignal(val id: Long) : StationExpRefusal
    data object StationExpansionMaxedOut : StationExpRefusal
    data class StationTooQuietToExpand(val needed: Long) : StationExpRefusal
    data object StationNotFullToExpand : StationExpRefusal
    data class InsufficientFunds(val required: Money, val available: Money) : StationExpRefusal
}

/** Outcome of [StationExpansionEngine.expandStation]. */
internal sealed interface StationExpResult<out T> {
    data class Done<out T>(val value: T) : StationExpResult<T>
    data class Refused(val reason: StationExpRefusal) : StationExpResult<Nothing>
}

/** Station expansion query and command rules (`StationExpansion.swift`). */
internal object StationExpansionEngine {
    /** Waiting passenger capacity at station [id], or 4,000 if unknown (`GameWorld.stationCapacity(of:)`). */
    fun stationCapacity(world: StationExpWorld, id: Long): Long =
        world.station(id)?.let { it.capacity + it.linkCapacity } ?: StationExpansion.BASE_STATION_CAPACITY

    /** Map of the stations expanded, or with links between storeys, to their capacities (`GameWorld.expandedStationCapacities`). */
    fun expandedStationCapacities(world: StationExpWorld): Map<Long, Long> {
        val capacities = LinkedHashMap<Long, Long>()
        for (station in world.stations) {
            if (station.expansion == null && station.linkCapacity <= 0L) continue
            capacities[station.id] = station.capacity + station.linkCapacity
        }
        return capacities
    }

    /**
     * People through station [id] yesterday (`GameWorld.stationExpansionPeople(of:)`):
     * 0 when `clock.seconds / 86_400 <= 0`, else [commercePeople] for `today - 1`.
     */
    fun stationExpansionPeople(
        world: StationExpWorld,
        id: Long,
        commercePeople: (stationId: Long, day: Long) -> Long,
    ): Long {
        val today = world.clock.seconds / GameTime.SECONDS_PER_DAY
        if (today <= 0L) return 0L
        return commercePeople(id, today - 1L)
    }

    /**
     * Full days of station [id] in the last [StationExpansion.FULL_DAYS_WINDOW]
     * days ending today (`GameWorld.stationFullDays(of:)`).
     */
    fun stationFullDays(world: StationExpWorld, id: Long): Long {
        val record = world.passengers.firstOrNull { it.station == id } ?: return 0L
        return record.fullDayCount(
            endingOn = world.clock.seconds / GameTime.SECONDS_PER_DAY,
            window = StationExpansion.FULL_DAYS_WINDOW,
        )
    }

    /** Whether station [id] filled at least [StationExpansion.FULL_DAYS_NEEDED] of the last 7 days (`GameWorld.stationWasFullLately(_:)`). */
    fun stationWasFullLately(world: StationExpWorld, id: Long): Boolean =
        stationFullDays(world, id) >= StationExpansion.FULL_DAYS_NEEDED

    /**
     * Next expansion for station [id], or `null` when unknown, a depot, a signal
     * station (decision 1153), or maxed out (`GameWorld.nextStationExpansion(of:)`).
     */
    fun nextStationExpansion(world: StationExpWorld, id: Long): StationExpansion? {
        val station = world.station(id) ?: return null
        if (station.isDepot || station.isSignal) return null
        val current = station.expansion ?: return StationExpansion.FIRST
        return current.next
    }

    /**
     * Expands station [id] one step (`GameWorld.expandStation(at:)`), checking
     * refusals in exact Swift order:
     * 1. `unknownStation`
     * 2. `stationIsDepot`
     * 3. `stationIsSignal`
     * 4. `stationExpansionMaxedOut`
     * 5. `stationTooQuietToExpand`
     * 6. `stationNotFullToExpand`
     * 7. `insufficientFunds`
     */
    fun expandStation(
        world: StationExpWorld,
        id: Long,
        commercePeople: (stationId: Long, day: Long) -> Long,
    ): StationExpResult<StationExpWorld> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return StationExpResult.Refused(StationExpRefusal.UnknownStation(id))
        val station = world.stations[index]
        if (station.isDepot) return StationExpResult.Refused(StationExpRefusal.StationIsDepot(id))
        if (station.isSignal) return StationExpResult.Refused(StationExpRefusal.StationIsSignal(id))
        val next = if (station.expansion != null) {
            station.expansion.next ?: return StationExpResult.Refused(StationExpRefusal.StationExpansionMaxedOut)
        } else {
            StationExpansion.FIRST
        }
        if (stationExpansionPeople(world, id, commercePeople) < next.threshold) {
            return StationExpResult.Refused(StationExpRefusal.StationTooQuietToExpand(needed = next.threshold))
        }
        if (!stationWasFullLately(world, id)) {
            return StationExpResult.Refused(StationExpRefusal.StationNotFullToExpand)
        }
        val price = world.ruleModifiers.constructionCost(next.price)
        val spent = when (val outcome = world.economy.spend(price)) {
            is GameEconSpendOutcome.Done -> outcome.economy
            is GameEconSpendOutcome.InsufficientFunds -> return StationExpResult.Refused(
                StationExpRefusal.InsufficientFunds(required = outcome.required, available = outcome.available),
            )
        }
        val updatedStations = world.stations.toMutableList()
        updatedStations[index] = station.copy(expansion = next)
        val assetsWorld = AssetsEngine.acquireAsset(
            world = AssetsWorld(clock = world.clock, economy = spent, accounts = world.accounts),
            kind = BuildingSaleAssetKind.STATION_EXPANSION,
            owner = id,
            cost = price,
        )
        return StationExpResult.Done(
            world.copy(
                stations = updatedStations,
                economy = spent,
                accounts = assetsWorld.accounts,
            ),
        )
    }
}
