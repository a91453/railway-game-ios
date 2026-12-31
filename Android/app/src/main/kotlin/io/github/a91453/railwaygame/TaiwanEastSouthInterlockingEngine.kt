package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2098 (Android port of iOS decision 1510, TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC):
 * the integer engine over `TaiwanEastSouthInterlockingSpec.kt`'s corridor, line for
 * line the same as `Sources/GamePresentation/TaiwanEastSouthInterlockingEngine.swift`.
 *
 * Four parts, every one deterministic and in whole numbers:
 *  1. [EastSouthInterlockingValidator]: single-track opposing overlap,
 *     same-direction headway, siding length, station capacity and ended consists
 *     left standing in a terminal throat or on the only meet track.
 *  2. [EastSouthPriorityJudge]: whether a faster, higher-priority follower
 *     overtakes a slower leader, and where.
 *  3. [EastSouthMeetShiftEvaluator]: keep a meet or move it one node north or
 *     south when one of the two trains runs late, by weighted delay.
 *  4. [EastSouthStandardCaseRunner]: the sixteen standard cases, rendered as the
 *     exact strings the registry and the audit tool hold.
 */

/** The rules a timetable can break. */
internal enum class EastSouthIssueKind(val rawValue: String) {
    UNKNOWN_CONSIST("unknownConsist"),
    TOO_FEW_STOPS("tooFewStops"),
    UNKNOWN_NODE("unknownNode"),
    NON_ADJACENT_STOPS("nonAdjacentStops"),
    TIME_RUNS_BACKWARDS("timeRunsBackwards"),
    SINGLE_TRACK_OPPOSING_OVERLAP("singleTrackOpposingOverlap"),
    SAME_DIRECTION_HEADWAY_VIOLATION("sameDirectionHeadwayViolation"),
    SIDING_LENGTH_EXCEEDED("sidingLengthExceeded"),
    STATION_CAPACITY_EXCEEDED("stationCapacityExceeded"),
    TERMINAL_THROAT_OCCUPIED_BY_IDLE_TRAIN("terminalThroatOccupiedByIdleTrain"),
}

/** A broken rule and its details. */
internal data class EastSouthIssue(
    val kind: EastSouthIssueKind,
    val detail: String,
) {
    val rendered: String get() = "${kind.rawValue}($detail)"
}

/** Shared integer helpers. */
internal object EastSouthInterlockingMath {
    /** Bumped whenever a formula below changes. */
    const val FORMULA_VERSION = "east-south-interlocking-v1"

    /** A class's running time over a local's [localRunSec], rounded up. */
    fun runSec(localRunSec: Int, tier: EastSouthTier): Int {
        val denominator = TaiwanEastSouthInterlockingRegistry.percentDenominator.toLong()
        val percent = (TaiwanEastSouthInterlockingRegistry.rule(forTier = tier)?.runPercent ?: denominator.toInt()).toLong()
        return ((localRunSec.toLong() * percent + denominator - 1L) / denominator).toInt()
    }

    fun weight(of: EastSouthTier): Int =
        TaiwanEastSouthInterlockingRegistry.rule(forTier = of)?.weight ?: 0

    /** The direction of a move from one index to the next. */
    fun direction(from: Int, to: Int): EastSouthDirection =
        if (to > from) EastSouthDirection.TOWARD_FANGLIAO else EastSouthDirection.TOWARD_HUALIEN

    /** Whole timetable result: "OK" or the issues joined by "; ". */
    fun render(issues: List<EastSouthIssue>): String =
        if (issues.isEmpty()) "OK" else issues.joinToString("; ") { it.rendered }
}

/** The interlocking and berth rules over a set of runs (decision 1510 §2). */
internal object EastSouthInterlockingValidator {
    /** One train's hold on one segment: from leaving one node to reaching the next. */
    data class Occupancy(
        val order: Int,
        val train: String,
        val direction: EastSouthDirection,
        val segment: Int,
        val enterSec: Int,
        val exitSec: Int,
    )

    fun validate(
        runs: List<EastSouthRun>,
        topology: EastSouthTopology = EastSouthTopology.registry,
    ): List<EastSouthIssue> {
        val issues = mutableListOf<EastSouthIssue>()
        val wellFormed = mutableListOf<EastSouthRun>()
        for (run in runs) {
            val own = structuralIssues(of = run, topology = topology)
            issues.addAll(own)
            if (own.isEmpty()) wellFormed.add(run)
        }
        issues.addAll(blockIssues(of = wellFormed, topology = topology))
        issues.addAll(sidingIssues(of = wellFormed, topology = topology))
        issues.addAll(capacityIssues(of = wellFormed, topology = topology))
        issues.addAll(throatIssues(of = wellFormed, topology = topology))
        return issues
    }

    /** Known consist and nodes, neighbouring nodes in one direction, times that never run backwards. */
    fun structuralIssues(of: EastSouthRun, topology: EastSouthTopology): List<EastSouthIssue> {
        if (TaiwanEastSouthInterlockingRegistry.consist(id = of.consist) == null) {
            return listOf(EastSouthIssue(kind = EastSouthIssueKind.UNKNOWN_CONSIST, detail = "${of.train},${of.consist}"))
        }
        if (of.stops.size < 2) {
            return listOf(EastSouthIssue(kind = EastSouthIssueKind.TOO_FEW_STOPS, detail = of.train))
        }
        val indices = mutableListOf<Int>()
        for (stop in of.stops) {
            val node = topology.node(named = stop.node)
                ?: return listOf(EastSouthIssue(kind = EastSouthIssueKind.UNKNOWN_NODE, detail = "${of.train},${stop.node}"))
            indices.add(node.index)
        }
        val step = indices[1] - indices[0]
        val issues = mutableListOf<EastSouthIssue>()
        for (position in 1 until indices.size) {
            if (abs(step) != 1 || indices[position] - indices[position - 1] != step) {
                issues.add(
                    EastSouthIssue(
                        kind = EastSouthIssueKind.NON_ADJACENT_STOPS,
                        detail = "${of.train},${of.stops[position - 1].node}-${of.stops[position].node}",
                    ),
                )
            }
        }
        for ((position, stop) in of.stops.withIndex()) {
            val late = position > 0 && stop.arrSec < of.stops[position - 1].depSec
            if (stop.depSec < stop.arrSec || late) {
                issues.add(EastSouthIssue(kind = EastSouthIssueKind.TIME_RUNS_BACKWARDS, detail = "${of.train},${stop.node}"))
            }
        }
        return issues
    }

    fun occupancies(of: List<EastSouthRun>, topology: EastSouthTopology): List<Occupancy> {
        val result = mutableListOf<Occupancy>()
        for (run in of) {
            for (position in 1 until run.stops.size) {
                val previous = run.stops[position - 1]
                val next = run.stops[position]
                val first = topology.node(named = previous.node)?.index ?: continue
                val second = topology.node(named = next.node)?.index ?: continue
                result.add(
                    Occupancy(
                        order = result.size,
                        train = run.train,
                        direction = EastSouthInterlockingMath.direction(from = first, to = second),
                        segment = minOf(first, second),
                        enterSec = previous.depSec,
                        exitSec = next.arrSec,
                    ),
                )
            }
        }
        return result
    }

    /**
     * Opposing overlap on single track (`[enter, exit + clearance)`) and
     * same-direction headway on any track, segment by segment.
     */
    fun blockIssues(of: List<EastSouthRun>, topology: EastSouthTopology): List<EastSouthIssue> {
        val clearance = TaiwanEastSouthInterlockingRegistry.opposingClearanceSec
        val headway = TaiwanEastSouthInterlockingRegistry.headwayBufferSec
        val all = occupancies(of = of, topology = topology)
        val issues = mutableListOf<EastSouthIssue>()
        for ((index, segment) in topology.segments.withIndex()) {
            val here = all.filter { it.segment == index }
            val name = "${segment.from}-${segment.to}"
            for (i in here.indices) {
                for (j in (i + 1) until here.size) {
                    val a = here[i]
                    val b = here[j]
                    if (a.direction != b.direction) {
                        if (segment.kind != EastSouthTrackKind.SINGLE_TRACK) continue
                        val overlaps = a.enterSec < b.exitSec + clearance && b.enterSec < a.exitSec + clearance
                        if (!overlaps) continue
                        val overlap = minOf(a.exitSec, b.exitSec) + clearance - maxOf(a.enterSec, b.enterSec)
                        val south = if (a.direction == EastSouthDirection.TOWARD_FANGLIAO) a else b
                        val north = if (a.direction == EastSouthDirection.TOWARD_FANGLIAO) b else a
                        issues.add(
                            EastSouthIssue(
                                kind = EastSouthIssueKind.SINGLE_TRACK_OPPOSING_OVERLAP,
                                detail = "$name,${south.train},${north.train},overlap=$overlap",
                            ),
                        )
                    } else {
                        val aLeads = when {
                            a.enterSec != b.enterSec -> a.enterSec < b.enterSec
                            a.exitSec != b.exitSec -> a.exitSec < b.exitSec
                            else -> a.order < b.order
                        }
                        val leader = if (aLeads) a else b
                        val follower = if (aLeads) b else a
                        val gap = minOf(follower.enterSec - leader.enterSec, follower.exitSec - leader.exitSec)
                        if (gap >= headway) continue
                        issues.add(
                            EastSouthIssue(
                                kind = EastSouthIssueKind.SAME_DIRECTION_HEADWAY_VIOLATION,
                                detail = "$name,${leader.train},${follower.train},gap=$gap",
                            ),
                        )
                    }
                }
            }
        }
        return issues
    }

    /** A consist on a side track must fit its effective length less the berth safety margin. */
    fun sidingIssues(of: List<EastSouthRun>, topology: EastSouthTopology): List<EastSouthIssue> {
        val margin = TaiwanEastSouthInterlockingRegistry.berthSafetyMarginMM
        val issues = mutableListOf<EastSouthIssue>()
        for (run in of) {
            val consist = TaiwanEastSouthInterlockingRegistry.consist(id = run.consist) ?: continue
            for (stop in run.stops) {
                if (stop.track != EastSouthTrackUse.SIDING) continue
                val node = topology.node(named = stop.node) ?: continue
                val need = consist.lengthMM + margin
                val have = if (node.sidingTracks > 0) node.sidingEffectiveLengthMM else 0
                if (need > have) {
                    issues.add(
                        EastSouthIssue(
                            kind = EastSouthIssueKind.SIDING_LENGTH_EXCEEDED,
                            detail = "${node.name},${run.train},need=$need,have=$have",
                        ),
                    )
                }
            }
        }
        return issues
    }

    /** Whether a run's last stop leaves an ended consist standing for good. */
    fun standsForGood(run: EastSouthRun): Boolean = run.isServiceEnded && !run.clearedToStabling

    /**
     * No more trains standing at a node at once than it has tracks. A stand is
     * `[arr, dep)`, a pass `[arr, arr + 1)`, an ended consist that is not cleared `[arr, ∞)`.
     */
    fun capacityIssues(of: List<EastSouthRun>, topology: EastSouthTopology): List<EastSouthIssue> {
        val issues = mutableListOf<EastSouthIssue>()
        for (node in topology.nodes) {
            val events = mutableListOf<Pair<Int, Int>>()
            for (run in of) {
                for ((position, stop) in run.stops.withIndex()) {
                    if (stop.node != node.name) continue
                    val last = position == run.stops.size - 1
                    events.add(stop.arrSec to 1)
                    if (last && standsForGood(run)) continue
                    events.add(maxOf(stop.depSec, stop.arrSec + 1) to -1)
                }
            }
            events.sortWith(compareBy<Pair<Int, Int>> { it.first }.thenBy { it.second })
            var count = 0
            for ((time, delta) in events) {
                count += delta
                if (count > node.totalTracks) {
                    issues.add(
                        EastSouthIssue(
                            kind = EastSouthIssueKind.STATION_CAPACITY_EXCEEDED,
                            detail = "${node.name},at=$time,trains=$count,tracks=${node.totalTracks}",
                        ),
                    )
                    break
                }
            }
        }
        return issues
    }

    /**
     * The clearance point an ended consist at [forNode] must go to: its own, or
     * the nearest terminal's (the lower index on a tie).
     */
    fun clearanceTarget(forNode: EastSouthNode, topology: EastSouthTopology): String {
        if (forNode.isTerminalClearanceStation) {
            return "${forNode.clearanceTarget.rawValue}@${forNode.name}"
        }
        val terminals = topology.nodes.filter { it.isTerminalClearanceStation }
        val nearest = terminals.minWithOrNull(
            compareBy<EastSouthNode> { abs(it.index - forNode.index) }.thenBy { it.index },
        ) ?: return "none"
        return "${nearest.clearanceTarget.rawValue}@${nearest.name}"
    }

    /**
     * An ended consist left on a track blocks a later arrival when the node is
     * a terminal clearance station, or when the tracks left free are fewer than
     * a meet needs.
     */
    fun throatIssues(of: List<EastSouthRun>, topology: EastSouthTopology): List<EastSouthIssue> {
        val minimum = TaiwanEastSouthInterlockingRegistry.minimumMeetTracks
        val issues = mutableListOf<EastSouthIssue>()
        for ((idleOrder, idle) in of.withIndex()) {
            if (!standsForGood(idle)) continue
            val lastStop = idle.stops.lastOrNull() ?: continue
            val node = topology.node(named = lastStop.node) ?: continue
            val idleSince = lastStop.arrSec
            search@ for ((order, other) in of.withIndex()) {
                if (order == idleOrder) continue
                for (stop in other.stops) {
                    if (stop.node != node.name || stop.arrSec < idleSince) continue
                    val idleCount = of.count { candidate ->
                        standsForGood(candidate) &&
                            candidate.stops.lastOrNull()?.node == node.name &&
                            (candidate.stops.lastOrNull()?.arrSec ?: Int.MAX_VALUE) <= stop.arrSec
                    }
                    if (node.isTerminalClearanceStation || node.totalTracks - idleCount < minimum) {
                        issues.add(
                            EastSouthIssue(
                                kind = EastSouthIssueKind.TERMINAL_THROAT_OCCUPIED_BY_IDLE_TRAIN,
                                detail = "${node.name},idle=${idle.train},blocked=${other.train},clearTo=${clearanceTarget(forNode = node, topology = topology)}",
                            ),
                        )
                        break@search
                    }
                    break
                }
            }
        }
        return issues
    }
}

/** What a faster follower does behind a slower leader (decision 1510 §3). */
internal enum class EastSouthOvertakeDecision(val rawValue: String) {
    NO_CONFLICT("noConflict"),
    OVERTAKE_AT("overtakeAt"),
    FOLLOW_BEHIND("followBehind"),
    NO_SIDING_AVAILABLE("noSidingAvailable"),
    INVALID_START_HEADWAY("invalidStartHeadway"),
    INVALID_PATH("invalidPath"),
}

internal data class EastSouthOvertakeResult(
    val decision: EastSouthOvertakeDecision,
    val station: String?,
    /** Overtake: seconds the leader waits; follow: seconds the follower is held back. */
    val seconds: Int,
) {
    val rendered: String
        get() = when (decision) {
            EastSouthOvertakeDecision.OVERTAKE_AT -> "overtakeAt station=${station ?: "none"} hold=$seconds"
            EastSouthOvertakeDecision.FOLLOW_BEHIND,
            EastSouthOvertakeDecision.NO_SIDING_AVAILABLE,
            -> "${decision.rawValue} delay=$seconds"
            EastSouthOvertakeDecision.NO_CONFLICT,
            EastSouthOvertakeDecision.INVALID_START_HEADWAY,
            EastSouthOvertakeDecision.INVALID_PATH,
            -> decision.rawValue
        }
}

/** Priority overtakes on a path of neighbouring nodes. */
internal object EastSouthPriorityJudge {
    data class FreeSchedule(
        val arr: List<Int>,
        val dep: List<Int>,
    )

    /** Arrival and departure at each node of the path, running free. */
    fun freeSchedule(
        path: List<EastSouthNode>,
        departureSec: Int,
        tier: EastSouthTier,
        topology: EastSouthTopology,
    ): FreeSchedule {
        val dwell = TaiwanEastSouthInterlockingRegistry.stationDwellSec
        val arr = mutableListOf(departureSec)
        val dep = mutableListOf(departureSec)
        for (position in 1 until path.size) {
            val local = topology.segment(between = path[position - 1].index, and = path[position].index)?.localRunSec ?: 0
            val arrival = dep[position - 1] + EastSouthInterlockingMath.runSec(localRunSec = local, tier = tier)
            arr.add(arrival)
            dep.add(arrival + dwell)
        }
        return FreeSchedule(arr = arr, dep = dep)
    }

    fun judge(
        scenario: EastSouthOvertakeScenario,
        topology: EastSouthTopology = EastSouthTopology.registry,
    ): EastSouthOvertakeResult {
        val nodes = scenario.path.mapNotNull { topology.node(named = it) }
        val registry = TaiwanEastSouthInterlockingRegistry
        val leaderConsist = registry.consist(id = scenario.leader.consist)
        val followerConsist = registry.consist(id = scenario.follower.consist)
        if (nodes.size != scenario.path.size || nodes.size < 2 || leaderConsist == null || followerConsist == null) {
            return EastSouthOvertakeResult(decision = EastSouthOvertakeDecision.INVALID_PATH, station = null, seconds = 0)
        }
        val step = nodes[1].index - nodes[0].index
        for (position in 1 until nodes.size) {
            if (abs(step) != 1 || nodes[position].index - nodes[position - 1].index != step) {
                return EastSouthOvertakeResult(decision = EastSouthOvertakeDecision.INVALID_PATH, station = null, seconds = 0)
            }
        }
        val headway = registry.headwayBufferSec
        if (scenario.follower.departureSec - scenario.leader.departureSec < headway) {
            return EastSouthOvertakeResult(decision = EastSouthOvertakeDecision.INVALID_START_HEADWAY, station = null, seconds = 0)
        }
        val leader = freeSchedule(path = nodes, departureSec = scenario.leader.departureSec, tier = leaderConsist.tier, topology = topology)
        val follower = freeSchedule(path = nodes, departureSec = scenario.follower.departureSec, tier = followerConsist.tier, topology = topology)
        var conflict: Int? = null
        var followDelay = 0
        for (position in 1 until nodes.size) {
            val shortfall = leader.arr[position] + headway - follower.arr[position]
            if (shortfall > 0) {
                if (conflict == null) conflict = position - 1
                followDelay = maxOf(followDelay, shortfall)
            }
        }
        val block = conflict
            ?: return EastSouthOvertakeResult(decision = EastSouthOvertakeDecision.NO_CONFLICT, station = null, seconds = 0)
        val leaderWeight = EastSouthInterlockingMath.weight(of = leaderConsist.tier)
        val followerWeight = EastSouthInterlockingMath.weight(of = followerConsist.tier)
        if (followerWeight <= leaderWeight) {
            return EastSouthOvertakeResult(decision = EastSouthOvertakeDecision.FOLLOW_BEHIND, station = null, seconds = followDelay)
        }
        val need = leaderConsist.lengthMM + registry.berthSafetyMarginMM
        for (position in block downTo 0) {
            val node = nodes[position]
            if (node.sidingTracks <= 0 || need > node.sidingEffectiveLengthMM) continue
            val hold = follower.dep[position] + headway - leader.dep[position]
            return EastSouthOvertakeResult(decision = EastSouthOvertakeDecision.OVERTAKE_AT, station = node.name, seconds = maxOf(0, hold))
        }
        return EastSouthOvertakeResult(decision = EastSouthOvertakeDecision.NO_SIDING_AVAILABLE, station = null, seconds = followDelay)
    }
}

/** Where a late meet goes (decision 1510 §3). */
internal enum class EastSouthMeetDecision(val rawValue: String) {
    KEEP_ORIGINAL_MEET("keepOriginalMeet"),
    SHIFT_MEET_SOUTH("shiftMeetSouth"),
    SHIFT_MEET_NORTH("shiftMeetNorth"),
    BLOCKED_NO_PASSING_SIDING("blockedNoPassingSiding"),
}

/** One candidate's outcome: no node there, a node that cannot host the meet, or a weighted score. */
internal sealed interface EastSouthMeetCandidate {
    data object Absent : EastSouthMeetCandidate
    data object Blocked : EastSouthMeetCandidate
    data class Score(val score: Int) : EastSouthMeetCandidate

    val rendered: String
        get() = when (this) {
            Absent -> "none"
            Blocked -> "blocked"
            is Score -> "$score"
        }

    val value: Int?
        get() = (this as? Score)?.score
}

internal data class EastSouthMeetShiftResult(
    val decision: EastSouthMeetDecision,
    val meetStation: String?,
    val keep: EastSouthMeetCandidate,
    val north: EastSouthMeetCandidate,
    val south: EastSouthMeetCandidate,
) {
    val bestScore: Int?
        get() = when (decision) {
            EastSouthMeetDecision.KEEP_ORIGINAL_MEET -> keep.value
            EastSouthMeetDecision.SHIFT_MEET_NORTH -> north.value
            EastSouthMeetDecision.SHIFT_MEET_SOUTH -> south.value
            EastSouthMeetDecision.BLOCKED_NO_PASSING_SIDING -> null
        }

    val rendered: String
        get() {
            val score = bestScore?.toString() ?: "none"
            return "${decision.rawValue} meet=${meetStation ?: "none"} score=$score keep=${keep.rendered} north=${north.rendered} south=${south.rendered}"
        }
}

/** Weighted-delay scoring of keeping a meet or moving it one node. */
internal object EastSouthMeetShiftEvaluator {
    /** A train's plan and free (earliest) arrival at a candidate node. */
    data class Timing(
        val plannedArrivalSec: Int,
        val plannedDepartureSec: Int,
        val freeArrivalSec: Int,
    )

    /**
     * The train's timing at the node [offset] away from the meet (−1 north, 0,
     * +1 south). Before the meet the plan is the meet arrival less running and
     * dwell; after it, the free arrival skips any planned wait at the meet.
     */
    fun timing(
        of: EastSouthMeetTrain,
        tier: EastSouthTier,
        direction: EastSouthDirection,
        meetIndex: Int,
        offset: Int,
        topology: EastSouthTopology,
    ): Timing {
        val dwell = TaiwanEastSouthInterlockingRegistry.stationDwellSec
        if (offset == 0) {
            return Timing(
                plannedArrivalSec = of.plannedArrivalSec,
                plannedDepartureSec = of.plannedDepartureSec,
                freeArrivalSec = of.plannedArrivalSec,
            )
        }
        val local = topology.segment(between = meetIndex, and = meetIndex + offset)?.localRunSec ?: 0
        val run = EastSouthInterlockingMath.runSec(localRunSec = local, tier = tier)
        val forward = if (direction == EastSouthDirection.TOWARD_FANGLIAO) 1 else -1
        if (offset == -forward) {
            val departure = of.plannedArrivalSec - run
            val arrival = departure - dwell
            return Timing(plannedArrivalSec = arrival, plannedDepartureSec = departure, freeArrivalSec = arrival)
        }
        val arrival = of.plannedDepartureSec + run
        return Timing(
            plannedArrivalSec = arrival,
            plannedDepartureSec = arrival + dwell,
            freeArrivalSec = of.plannedArrivalSec + dwell + run,
        )
    }

    /**
     * Whether the node can host the meet: two tracks, and the train that takes
     * the side track (the lower weight; on a tie the shorter, then the one
     * toward 花蓮) fits it with the berth margin. A double-track end with no
     * side track holds each train on its own main track.
     */
    fun canHostMeet(
        node: EastSouthNode,
        fangliao: EastSouthConsist,
        hualien: EastSouthConsist,
    ): Boolean {
        val registry = TaiwanEastSouthInterlockingRegistry
        if (node.totalTracks < registry.minimumMeetTracks) return false
        if (node.sidingTracks <= 0) return node.mainTracks >= registry.minimumMeetTracks
        val fangliaoWeight = EastSouthInterlockingMath.weight(of = fangliao.tier)
        val hualienWeight = EastSouthInterlockingMath.weight(of = hualien.tier)
        val sidingTrain = if (fangliaoWeight != hualienWeight) {
            if (fangliaoWeight < hualienWeight) fangliao else hualien
        } else {
            if (fangliao.lengthMM < hualien.lengthMM) fangliao else hualien
        }
        return sidingTrain.lengthMM + registry.berthSafetyMarginMM <= node.sidingEffectiveLengthMM
    }

    fun evaluate(
        scenario: EastSouthMeetShiftScenario,
        delaySec: Int? = null,
        topology: EastSouthTopology = EastSouthTopology.registry,
    ): EastSouthMeetShiftResult {
        val registry = TaiwanEastSouthInterlockingRegistry
        val meet = topology.node(named = scenario.originalMeet)
        val fangliao = registry.consist(id = scenario.towardFangliao.consist)
        val hualien = registry.consist(id = scenario.towardHualien.consist)
        if (meet == null || fangliao == null || hualien == null) {
            return EastSouthMeetShiftResult(
                decision = EastSouthMeetDecision.BLOCKED_NO_PASSING_SIDING,
                meetStation = null,
                keep = EastSouthMeetCandidate.Absent,
                north = EastSouthMeetCandidate.Absent,
                south = EastSouthMeetCandidate.Absent,
            )
        }
        val delay = delaySec ?: scenario.delaySec
        val fangliaoDelay = if (scenario.delayedTrain == EastSouthDirection.TOWARD_FANGLIAO) delay else 0
        val hualienDelay = if (scenario.delayedTrain == EastSouthDirection.TOWARD_HUALIEN) delay else 0
        val dwell = registry.stationDwellSec
        val clearance = registry.opposingClearanceSec
        val fangliaoWeight = EastSouthInterlockingMath.weight(of = fangliao.tier)
        val hualienWeight = EastSouthInterlockingMath.weight(of = hualien.tier)

        fun candidate(offset: Int): EastSouthMeetCandidate {
            val index = meet.index + offset
            val node = topology.nodes.firstOrNull { it.index == index } ?: return EastSouthMeetCandidate.Absent
            if (!canHostMeet(node = node, fangliao = fangliao, hualien = hualien)) return EastSouthMeetCandidate.Blocked
            val f = timing(
                of = scenario.towardFangliao,
                tier = fangliao.tier,
                direction = EastSouthDirection.TOWARD_FANGLIAO,
                meetIndex = meet.index,
                offset = offset,
                topology = topology,
            )
            val h = timing(
                of = scenario.towardHualien,
                tier = hualien.tier,
                direction = EastSouthDirection.TOWARD_HUALIEN,
                meetIndex = meet.index,
                offset = offset,
                topology = topology,
            )
            val fArrival = f.freeArrivalSec + fangliaoDelay
            val hArrival = h.freeArrivalSec + hualienDelay
            val fDeparture = maxOf(f.plannedDepartureSec, fArrival + dwell, hArrival + clearance)
            val hDeparture = maxOf(h.plannedDepartureSec, hArrival + dwell, fArrival + clearance)
            val penalty = if (offset == 0) 0 else registry.meetShiftPenaltyScore
            val score = fangliaoWeight * (fDeparture - f.plannedDepartureSec) +
                hualienWeight * (hDeparture - h.plannedDepartureSec) + penalty
            return EastSouthMeetCandidate.Score(score)
        }

        val keep = candidate(0)
        val north = candidate(-1)
        val south = candidate(1)
        var decision = EastSouthMeetDecision.BLOCKED_NO_PASSING_SIDING
        var station: String? = null
        var best: Int? = null
        val options = listOf(
            Triple(EastSouthMeetDecision.KEEP_ORIGINAL_MEET, keep, 0),
            Triple(EastSouthMeetDecision.SHIFT_MEET_NORTH, north, -1),
            Triple(EastSouthMeetDecision.SHIFT_MEET_SOUTH, south, 1),
        )
        for ((option, outcome, offset) in options) {
            val value = outcome.value ?: continue
            if (best == null || value < best) {
                best = value
                decision = option
                station = topology.nodes.firstOrNull { it.index == meet.index + offset }?.name
            }
        }
        return EastSouthMeetShiftResult(decision = decision, meetStation = station, keep = keep, north = north, south = south)
    }
}

/** The sixteen standard cases (decision 1510 §4). */
internal object EastSouthStandardCaseRunner {
    data class StandardCaseResult(
        val id: String,
        val expected: String,
        val actual: String,
    )

    /** A timetable scenario's runs with a case's overrides applied. */
    fun runs(of: EastSouthTimetableScenario, standard: EastSouthStandardCase): List<EastSouthRun> =
        of.runs.mapIndexed { position, run ->
            val shift = if (position == of.runs.size - 1) standard.timeShiftLastRunSec else 0
            val stops = run.stops.map { stop ->
                EastSouthStop(node = stop.node, arrSec = stop.arrSec + shift, depSec = stop.depSec + shift, track = stop.track)
            }
            EastSouthRun(
                train = run.train,
                consist = run.consist,
                stops = stops,
                isServiceEnded = run.isServiceEnded,
                clearedToStabling = run.clearedToStabling || (standard.clearIdleTrains && run.isServiceEnded),
            )
        }

    fun output(
        of: EastSouthStandardCase,
        topology: EastSouthTopology = EastSouthTopology.registry,
    ): String {
        val registry = TaiwanEastSouthInterlockingRegistry
        registry.timetableScenarios.firstOrNull { it.id == of.scenario }?.let { scenario ->
            val issues = EastSouthInterlockingValidator.validate(runs = runs(of = scenario, standard = of), topology = topology)
            return EastSouthInterlockingMath.render(issues)
        }
        registry.meetShiftScenarios.firstOrNull { it.id == of.scenario }?.let { scenario ->
            return EastSouthMeetShiftEvaluator.evaluate(scenario = scenario, delaySec = of.delaySecOverride, topology = topology).rendered
        }
        registry.overtakeScenarios.firstOrNull { it.id == of.scenario }?.let { scenario ->
            return EastSouthPriorityJudge.judge(scenario = scenario, topology = topology).rendered
        }
        return "unknownScenario(${of.scenario})"
    }

    /** Each case's id, expected and actual output. */
    fun results(): List<StandardCaseResult> =
        TaiwanEastSouthInterlockingRegistry.standardCases.map { standard ->
            StandardCaseResult(id = standard.id, expected = standard.expected, actual = output(of = standard))
        }
}
