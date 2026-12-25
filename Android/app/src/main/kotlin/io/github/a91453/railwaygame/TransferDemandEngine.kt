package io.github.a91453.railwaygame

/*
 * Decision 2151 (iOS decision 298): the trips a station of the player's draws
 * from the real stations it stands by. A 1:1 port of GameCore's
 * `Passenger/TransferDemand.swift`.
 *
 * Pure values: what Swift does to a `GameWorld` in place, this answers as a new
 * value. GameCore stays the one authority for a world, and nothing in the app
 * reads this yet. Stations are their IDs' raw values. Change iOS first: the
 * tests read the Swift source.
 */

/** What the rule reads of a station. */
internal data class TransferDemStation(
    val id: Long,
    /** 0 to [TransferDemandEngine.MAXIMUM_POINTS]. */
    val transferPoints: Long = 0L,
    val isDepot: Boolean = false,
    val isSignal: Boolean = false,
    /** Whether nobody may enter, leave or change there. */
    val isClosed: Boolean = false,
)

/** Whether real transfers are on, and the stations in the world's order. */
internal data class TransferDemNetwork(val realTransfers: Boolean = false, val stations: List<TransferDemStation> = emptyList())

/** What a command does. */
internal sealed interface TransferDemChange {
    /** Everything is so already. */
    data object Unchanged : TransferDemChange

    /** The new state; the passenger plan and the land's demand have to be worked out again. */
    data class Changed(val network: TransferDemNetwork) : TransferDemChange

    /** Refused, nothing changed: there is no such station (iOS `GameError.unknownStation`). */
    data class UnknownStation(val station: Long) : TransferDemChange

    /** Refused, nothing changed: transfers are off, or the points cannot be (iOS `GameError.invalidStationDemand`). */
    data object InvalidStationDemand : TransferDemChange
}

/** The rules of the real network's transfers. */
internal object TransferDemandEngine {
    /** The trips a day each transfer point brings. */
    const val TRIPS_PER_POINT: Long = 100L

    /** The most transfer points a station can have. */
    const val MAXIMUM_POINTS: Long = 100L

    /** Turns the real network's transfers on or off; off, every station's points go. */
    fun setRealTransfers(network: TransferDemNetwork, enabled: Boolean): TransferDemChange {
        if (enabled == network.realTransfers) return TransferDemChange.Unchanged
        val stations = if (enabled) network.stations else network.stations.map { it.copy(transferPoints = 0L) }
        return TransferDemChange.Changed(TransferDemNetwork(enabled, stations))
    }

    /**
     * Sets every station's transfer points: those [points] names to theirs,
     * every other station to none. All or nothing; the refusal is that of the
     * lowest station refused.
     */
    fun setTransfers(network: TransferDemNetwork, points: Map<Long, Long>): TransferDemChange {
        for ((id, value) in points.toSortedMap()) {
            val station = network.stations.firstOrNull { it.id == id } ?: return TransferDemChange.UnknownStation(id)
            val allowed = network.realTransfers && value in 0L..MAXIMUM_POINTS && (value == 0L || !(station.isDepot || station.isSignal))
            if (!allowed) return TransferDemChange.InvalidStationDemand
        }
        val stations = network.stations.map { it.copy(transferPoints = points[it.id] ?: 0L) }
        return if (stations == network.stations) TransferDemChange.Unchanged else TransferDemChange.Changed(network.copy(stations = stations))
    }

    /** The trips a day station [id]'s transfers bring: 0 for an unknown or closed one, and with real transfers off. */
    fun transferTrips(network: TransferDemNetwork, id: Long): Long {
        val station = network.stations.firstOrNull { it.id == id }
        if (!network.realTransfers || station == null || station.isClosed) return 0L
        return Math.multiplyExact(station.transferPoints, TRIPS_PER_POINT)
    }

    /**
     * The trips each of [among] adds to its ridership, those without points
     * left out. The caller leaves out closed stations, as Swift's does. Empty
     * with real transfers off.
     */
    fun transferTrips(realTransfers: Boolean, among: List<TransferDemStation>): Map<Long, Long> {
        if (!realTransfers) return emptyMap()
        return among.filter { it.transferPoints > 0L }.associate { it.id to Math.multiplyExact(it.transferPoints, TRIPS_PER_POINT) }
    }
}
