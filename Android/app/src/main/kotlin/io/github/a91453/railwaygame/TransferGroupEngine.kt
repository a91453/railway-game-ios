package io.github.a91453.railwaygame

/*
 * Decision 2157 (iOS decision 81): stations passengers change trains between
 * as if they were one, however far apart. A 1:1 port of GameCore's
 * `Passenger/TransferGroup.swift`.
 *
 * Pure values: what Swift does to a `GameWorld` in place, [TransferGroupEngine]
 * answers as a new [TransferGroupWorld]. GameCore stays the one authority, and
 * nothing in the app reads this yet. IDs are `Long`, as Swift's `Int` is 64
 * bits wide. Change iOS first: the tests read the Swift source.
 */

/** Stations linked for transfers (iOS `TransferGroup`). */
internal data class TransferGroup(
    val id: Long,
    /** At least two, by ascending ID; a station is in one group at most. */
    val stations: List<Long>,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj("id" to MultiRegionJson.number(id), "stations" to MultiRegionJson.numbers(stations))

    companion object {
        /** Reads a group; [TransferGroupEngine.problem] checks it against its world. */
        fun fromJson(json: JsonValue): TransferGroup {
            val members = MultiRegionJsonObject(json)
            return TransferGroup(members.long("id"), members.longs("stations"))
        }
    }
}

/** The part of a world [TransferGroupEngine] reads and changes. */
internal data class TransferGroupWorld(
    /** The stations that exist. */
    val stations: Set<Long>,
    /** By ascending ID. */
    val groups: List<TransferGroup> = emptyList(),
    /** The next group's ID; one is never handed out again (iOS `nextTransferGroupID`). */
    val nextID: Long = 1L,
)

/** Why a command on transfer groups changes nothing (iOS `GameError`). */
internal sealed interface TransferGroupRefusal {
    data class UnknownStation(val station: Long) : TransferGroupRefusal

    /** Both are the same station. */
    data object InvalidTransferGroup : TransferGroupRefusal

    data object IDsExhausted : TransferGroupRefusal
}

/** What a command on transfer groups did. */
internal sealed interface TransferGroupResult {
    data class Refused(val reason: TransferGroupRefusal) : TransferGroupResult

    /** Nothing to change; [group] is the one the stations are in, `null` for a station in none. */
    data class Unchanged(val group: Long?) : TransferGroupResult

    /**
     * The world after. The caller forgets the passengers' plan, and after an
     * unlink also sends away those whose journey can no longer be taken (iOS
     * `abandonUnservedPassengers`).
     */
    data class Changed(val world: TransferGroupWorld, val group: Long) : TransferGroupResult
}

/** What `TransferGroup.swift` adds to `GameWorld`, on values. */
internal object TransferGroupEngine {
    /** The transfer group station [id] is in, or `null`. */
    fun group(world: TransferGroupWorld, id: Long): TransferGroup? = world.groups.firstOrNull { id in it.stations }

    /** Whether [a] and [b] are two stations of one transfer group. */
    fun areLinked(world: TransferGroupWorld, a: Long, b: Long): Boolean =
        a != b && world.groups.any { a in it.stations && b in it.stations }

    /**
     * Links stations [a] and [b]: a new group of the two, the other joins the
     * one's group, or the two groups become one under the larger's ID ([a]'s
     * when they are as large). Refused, in this order, for a station that does
     * not exist, the same station twice, or no ID left.
     */
    fun link(world: TransferGroupWorld, a: Long, b: Long): TransferGroupResult {
        for (id in listOf(a, b)) if (id !in world.stations) return refused(TransferGroupRefusal.UnknownStation(id))
        if (a == b) return refused(TransferGroupRefusal.InvalidTransferGroup)
        val first = world.groups.indexOfFirst { a in it.stations }
        val second = world.groups.indexOfFirst { b in it.stations }
        val groups = world.groups.toMutableList()
        if (first >= 0 && first == second) return TransferGroupResult.Unchanged(groups[first].id)
        if (first >= 0 && second >= 0) {
            val keep = if (groups[first].stations.size >= groups[second].stations.size) first else second
            val drop = if (keep == first) second else first
            val merged = joined(groups[keep], groups[drop].stations)
            groups[keep] = merged
            groups.removeAt(drop)
            return TransferGroupResult.Changed(world.copy(groups = groups), merged.id)
        }
        if (first >= 0 || second >= 0) {
            val index = maxOf(first, second)
            groups[index] = joined(groups[index], listOf(if (first >= 0) b else a))
            return TransferGroupResult.Changed(world.copy(groups = groups), groups[index].id)
        }
        val id = world.nextID
        if (id == Long.MAX_VALUE) return refused(TransferGroupRefusal.IDsExhausted)
        groups += TransferGroup(id, listOf(a, b).sorted())
        return TransferGroupResult.Changed(world.copy(groups = groups, nextID = id + 1L), id)
    }

    /** Takes station [id] out of its transfer group; a group left with one station goes. */
    fun unlink(world: TransferGroupWorld, id: Long): TransferGroupResult {
        if (id !in world.stations) return refused(TransferGroupRefusal.UnknownStation(id))
        val index = world.groups.indexOfFirst { id in it.stations }
        if (index < 0) return TransferGroupResult.Unchanged(null)
        val groups = world.groups.toMutableList()
        val left = groups[index].copy(stations = groups[index].stations.filter { it != id })
        if (left.stations.size < 2) groups.removeAt(index) else groups[index] = left
        return TransferGroupResult.Changed(world.copy(groups = groups), left.id)
    }

    /**
     * Why the transfer groups break the world's rules, or `null`: IDs ascending
     * and below the next, at least two stations each, in ascending order, every
     * one of them existing and in one group only.
     */
    fun problem(world: TransferGroupWorld): String? {
        val ids = world.groups.map { it.id }
        if (!isAscending(ids) || (ids.lastOrNull() ?: 0L) >= world.nextID || (ids.firstOrNull() ?: 1L) < 1L) {
            return "Transfer group IDs must be unique, ascending and below nextTransferGroupID."
        }
        val grouped = HashSet<Long>()
        for (group in world.groups) {
            if (group.stations.size < 2 || !isAscending(group.stations)) {
                return "Transfer group ${group.id} needs two stations or more, in ascending order."
            }
            for (id in group.stations) {
                if (id !in world.stations) return "Transfer group ${group.id} has station $id, which does not exist."
                if (!grouped.add(id)) return "Station $id is in two transfer groups."
            }
        }
        return null
    }

    private fun refused(reason: TransferGroupRefusal) = TransferGroupResult.Refused(reason)

    private fun joined(group: TransferGroup, stations: List<Long>) = group.copy(stations = (group.stations + stations).sorted())

    private fun isAscending(ids: List<Long>): Boolean = ids.zipWithNext().all { (one, next) -> one < next }
}
