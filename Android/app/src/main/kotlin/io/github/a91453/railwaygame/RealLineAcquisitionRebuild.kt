package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.GameWorldOperationsEngine as Ops
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning as Planning
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Offer
import kotlin.math.abs

internal object RealLineAcquisitionRebuild {
    /** Already excludes edges used by other services, as in RealLineClearing.left. */
    data class Left(val own: List<TrackEdgeID>, val hung: List<TrackEdgeID>, val shared: List<TrackEdgeID>)

    fun clear(world: GameWorld, edges: List<TrackEdgeID>): GameErrorOutcome<Unit> {
        val taken = edges.toSet()
        val platforms = edges.flatMap(world.network::platformsOn)
        val nodes = world.network.nodes.filter { it.ends.isNotEmpty() && it.ends.all { end -> end.edge in taken } }
        val called = world.lines.flatMap { it.stops + it.depots }.toSet() + world.trains.flatMap { t -> t.timetable.map { it.station } }
        val emptied = platforms.map { StationID(it.station) }.toSet()
        val stations = world.stations.filter { s ->
            s.isDepot && s.id in emptied && s.id !in called && world.network.platforms.none { it.station == s.id.rawValue && it.edge !in taken }
        }
        for (p in platforms) {
            val removed = Ops.removeTrackPlatform(world, StationID(p.station), p.edge, p.start)
            if (removed is GameErrorOutcome.Refused) return removed
        }
        var left = edges
        while (left.isNotEmpty()) {
            var failure: GameErrorOutcome.Refused? = null
            val kept = mutableListOf<TrackEdgeID>()
            for (edge in left) {
                val result = Ops.removeTrackEdge(world, edge)
                if (result is GameErrorOutcome.Refused) {
                    if (failure == null) failure = result
                    kept.add(edge)
                }
            }
            if (failure != null && kept.size == left.size) return failure
            left = kept
        }
        for (node in nodes) {
            val removed = Ops.removeTrackNode(world, node.id)
            if (removed is GameErrorOutcome.Refused) return removed
        }
        for (station in stations) {
            val removed = Ops.removeStation(world, station.id)
            if (removed is GameErrorOutcome.Refused) return removed
        }
        return GameErrorOutcome.Done(Unit)
    }

    private fun points(id: TrackEdgeID, world: GameWorld): List<WorldCoordinate> {
        val edge = world.network.edge(id) ?: return emptyList()
        val from = world.network.node(edge.from)?.position ?: return emptyList()
        val to = world.network.node(edge.to)?.position ?: return emptyList()
        return TrackGeometry.of(from, to, edge.curve, edge.profile)?.points ?: listOf(from, to)
    }

    private fun overlapping(candidates: List<TrackEdgeID>, world: GameWorld, laid: GameWorld, before: Set<TrackEdgeID>): List<TrackEdgeID> {
        val reach = 2 * RailwayNetworkEngine.TRACK_SPACING
        val grid = mutableMapOf<Pair<Long, Long>, MutableList<WorldCoordinate>>()
        fun key(p: WorldCoordinate) = Math.floorDiv(p.x, reach) to Math.floorDiv(p.y, reach)
        for (edge in laid.network.edges) if (edge.id !in before) {
            for (p in points(edge.id, laid)) grid.getOrPut(key(p)) { mutableListOf() }.add(p)
        }
        fun near(p: WorldCoordinate): Boolean {
            val (x, y) = key(p)
            for (i in x - 1..x + 1) for (j in y - 1..y + 1) for (q in grid[i to j].orEmpty()) {
                val dx = q.x - p.x
                val dy = q.y - p.y
                if (dx * dx + dy * dy <= reach * reach && abs(q.z - p.z) <= 384) return true
            }
            return false
        }
        return candidates.filter { points(it, world).any(::near) }
    }

    fun offer(
        world: GameWorld, line: RealBranchLine, env: Build.Environment, left: Left?, landCheckOnly: Boolean,
        laying: (GameWorld, Boolean) -> Offer,
    ): Offer {
        val initial = laying(world, false)
        if (landCheckOnly || initial.acquisition != null || left == null) return initial
        val own = left.own + left.hung
        var clearing = own + left.shared
        if (clearing.isEmpty()) return initial
        fun draft() = world.deepCopy().also { it.economy = it.economy.fundedForPricing() }
        fun again(edges: List<TrackEdgeID>): Pair<Offer, GameWorld> {
            val copy = draft()
            val result = clear(copy, edges)
            if (result is GameErrorOutcome.Refused) return Offer(line, problem = Planning.Problem.BUILD, error = result.error) to copy
            val laid = laying(copy, false)
            if (laid.acquisition == null) {
                val stood = laying(copy, true)
                if (stood.acquisition != null) return stood to copy
            }
            return laid to copy
        }
        val (relaid, cleared) = again(clearing)
        var acquisition = relaid.acquisition ?: return relaid
        if (left.shared.isNotEmpty()) {
            val before = cleared.network.edges.map { it.id }.toSet()
            val taking = when (val built = Build.build(acquisition, cleared, env, recording = false)) {
                is GameErrorOutcome.Done -> overlapping(left.shared, world, built.value.world, before)
                is GameErrorOutcome.Refused -> left.shared
            }.toMutableList()
            for (i in 0..left.shared.size) {
                val tried = own + taking
                val probe = draft()
                val removed = clear(probe, tried)
                val result = if (removed is GameErrorOutcome.Refused) removed else Build.build(acquisition, probe, env, recording = false)
                if (result is GameErrorOutcome.Done) {
                    if (tried.isNotEmpty() && tried != clearing) {
                        again(tried).first.acquisition?.let {
                            acquisition = it
                            clearing = tried
                        }
                    }
                    break
                }
                val blocking = when (val error = (result as GameErrorOutcome.Refused).error) {
                    is GameError.TrackConflict -> TrackEdgeID(error.edge)
                    is GameError.TrackTooClose -> TrackEdgeID(error.edge)
                    else -> break
                }
                if (blocking !in left.shared || blocking in taking) break
                taking.add(blocking)
            }
        }
        val bought = acquisition.copy(clearing = clearing)
        return when (val result = Build.build(bought, draft(), env)) {
            is GameErrorOutcome.Done -> Offer(line, bought, result.value.price)
            is GameErrorOutcome.Refused -> Offer(line, problem = Planning.Problem.BUILD, error = result.error)
        }
    }
}
