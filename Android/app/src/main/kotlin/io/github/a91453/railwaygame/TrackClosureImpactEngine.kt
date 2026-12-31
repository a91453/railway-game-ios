package io.github.a91453.railwaygame

/*
 * Decision 2201 (Android 1:1 port of ARCHITECTURE decision 1097,
 * `REF-TRIP-IMPACT-ANALYSIS`): pure, deterministic analyzer for direct line
 * disruption, parallel-track reroutes, rail detour Dijkstra search, cross-line
 * interchange impacts, impacted station-pair counts, multi-tier daily passenger
 * estimation and trilingual player-facing summaries from
 * `Sources/GamePresentation/TrackClosureImpact.swift`.
 *
 * All new types are nested inside [TrackClosureImpactEngine]. Reuses
 * [TrackEdgeID], [StationID], [CatalogPlanPoint], [WorldCoordinate],
 * [TransferGroup], [PaxLegFlow] and [AdvisorLanguage].
 *
 * Floating-point operations are limited to IEEE 754 +, -, *, / and sqrt with
 * Swift-exact half-away-from-zero rounding, matching Swift 6.4.4 bit-for-bit.
 * GameCore remains the sole authority for a running game; change iOS first.
 */

/** Pure track-closure impact analyzer (`TrackClosureImpact.swift`). */
internal object TrackClosureImpactEngine {
    /** Walking transfer threshold in metres (`GameWorld.walkingTransferMetres` = 450 m). */
    const val WALKING_TRANSFER_METRES: Long = 450L

    private const val WALK_LIMIT_UNITS: Long = WALKING_TRANSFER_METRES * WorldCoordinate.UNITS_PER_METRE
    private const val WALK_LIMIT_SQUARED: Long = WALK_LIMIT_UNITS * WALK_LIMIT_UNITS

    // region Public result types

    /** Overall operational severity of closing the target track edges (`TrackClosureImpact.Severity`). */
    enum class Severity(val rawValue: Int) {
        LOW(0),
        MODERATE(1),
        HIGH(2),
        ;

        fun badgeText(language: AdvisorLanguage): String = when (this) {
            LOW -> language.pick("Low Impact", "低衝擊", "影響小")
            MODERATE -> language.pick("Detour Available", "可改道繞行", "迂回可能")
            HIGH -> language.pick("Service Severed", "路線中斷", "区間寸断")
        }
    }

    /** Behavior of one directly affected line after closing target edges (`TrackClosureImpact.LineStatus`). */
    sealed interface LineStatus {
        data class ReroutedOnOwnTrack(val extraDistanceMetres: Long) : LineStatus

        data class Detoured(
            val detourLines: List<Long>,
            val extraHops: Int,
            val extraDistanceMetres: Long,
        ) : LineStatus

        data object Stranded : LineStatus
    }

    /** Interrupted adjacent station pair along an affected line (`TrackClosureImpact.StationPair`). */
    data class StationPair(
        val from: StationID,
        val to: StationID,
        val fromName: String,
        val toName: String,
    )

    /** Breakdown for one directly affected line (`TrackClosureImpact.AffectedLine`). */
    data class AffectedLine(
        val id: Long,
        val name: String,
        val isFreight: Boolean,
        val status: LineStatus,
        val brokenStopPairs: List<StationPair>,
    )

    /** Impact on another passenger line interchanging with a severed line (`TrackClosureImpact.CrossLineImpact`). */
    data class CrossLineImpact(
        val id: Long,
        val name: String,
        val interchangeStations: List<StationID>,
        val isStranded: Boolean,
    )

    /** Complete track-closure impact assessment (`TrackClosureImpact`). */
    data class Impact(
        val edges: List<TrackEdgeID>,
        val severity: Severity,
        val affectedLines: List<AffectedLine>,
        val strandedLines: List<Long>,
        val detourAvailable: Boolean,
        val suggestedDetourLines: List<Long>,
        val suggestedDetourLineNames: List<String>,
        val detourHopDelta: Int,
        val detourDistanceDeltaMetres: Long,
        val crossLineImpacts: List<CrossLineImpact>,
        val estimatedDailyPassengers: Long,
        val impactedStationPairs: Int,
    ) {
        fun headline(language: AdvisorLanguage): String {
            if (affectedLines.isEmpty()) {
                return language.pick(
                    "No active lines use this track.",
                    "目前沒有營運路線行經此軌段。",
                    "この区間を走る運行路線はありません。",
                )
            }
            val affectedNames = joinNames(affectedLines.map { it.name }, language)
            if (strandedLines.isNotEmpty()) {
                val strandedNames = joinNames(
                    affectedLines.filter { it.id in strandedLines }.map { it.name },
                    language,
                )
                return language.pick(
                    "$strandedNames severed with no rail detour.",
                    "$strandedNames 區間中斷，無替代鐵路可繞行。",
                    "${strandedNames}が寸断され、鉄道での迂回経路がありません。",
                )
            }
            val allReroutedOnOwnTrack = affectedLines.all { it.status is LineStatus.ReroutedOnOwnTrack }
            if (allReroutedOnOwnTrack) {
                val delta = if (detourDistanceDeltaMetres > 0L) {
                    " (+${distanceText(detourDistanceDeltaMetres, language)})"
                } else {
                    ""
                }
                return language.pick(
                    "$affectedNames can keep running via parallel track$delta.",
                    "$affectedNames 可改走平行軌道維持運行$delta。",
                    "${affectedNames}は並行線経由で運行を継続できます$delta。",
                )
            }
            if (suggestedDetourLineNames.isNotEmpty()) {
                val detourNames = joinNames(suggestedDetourLineNames, language)
                return language.pick(
                    "$affectedNames interrupted; passengers can detour via $detourNames.",
                    "$affectedNames 區間受阻，旅客可改搭 $detourNames 繞道。",
                    "${affectedNames}が不通になりますが、${detourNames}へ迂回できます。",
                )
            }
            return language.pick(
                "$affectedNames interrupted; passengers can loop the other way.",
                "$affectedNames 區間受阻，旅客可改搭反方向環線繞行。",
                "${affectedNames}が不通になりますが、逆回りの環状ルートで迂回できます。",
            )
        }

        fun detourAdvice(language: AdvisorLanguage): String? {
            if (affectedLines.isEmpty()) return null
            if (suggestedDetourLineNames.isNotEmpty()) {
                val names = joinNames(suggestedDetourLineNames, language)
                val details = detourDeltaParts(language)
                return when (language) {
                    AdvisorLanguage.ENGLISH -> if (details.isEmpty()) "Detour via $names." else "Detour via $names ($details)."
                    AdvisorLanguage.TRADITIONAL_CHINESE -> if (details.isEmpty()) "建議改搭 $names。" else "建議改搭 $names（$details）。"
                    AdvisorLanguage.JAPANESE -> if (details.isEmpty()) "迂回候補：$names" else "迂回候補：$names（$details）"
                }
            }
            val allRerouted = affectedLines.all { it.status is LineStatus.ReroutedOnOwnTrack }
            if (allRerouted) {
                if (detourDistanceDeltaMetres <= 0L) return null
                val dist = distanceText(detourDistanceDeltaMetres, language)
                return language.pick(
                    "Parallel reroute adds $dist.",
                    "改走平行軌道約增加 $dist。",
                    "並行線への振替で距離が約${dist}増加します。",
                )
            }
            if (detourAvailable) {
                val details = detourDeltaParts(language)
                if (details.isEmpty()) return null
                return language.pick(
                    "Alternate loop detour ($details).",
                    "改搭另一方向繞行（$details）。",
                    "別方向の迂回ルート（$details）",
                )
            }
            return language.pick(
                "No rail bypass available — cross-cut riders will be stranded.",
                "目前沒有替代鐵路，跨斷面旅客將被迫滯留。",
                "代替の鉄道路線がなく、区間をまたぐ乗客が移動できません。",
            )
        }

        fun crossLineSummary(language: AdvisorLanguage): String? {
            if (crossLineImpacts.isEmpty()) return null
            val stranded = crossLineImpacts.filter { it.isStranded }
            if (stranded.isNotEmpty()) {
                val names = joinNames(stranded.map { it.name }, language)
                return language.pick(
                    "Cross-line transfers stranded: $names.",
                    "跨線轉乘中斷：$names。",
                    "乗換連絡が寸断：$names",
                )
            }
            val names = joinNames(crossLineImpacts.map { it.name }, language)
            return language.pick(
                "Cross-line transfers must detour: $names.",
                "跨線轉乘需改道：$names。",
                "乗換旅客も迂回が必要：$names",
            )
        }

        fun metricsSummary(language: AdvisorLanguage): String? {
            val parts = mutableListOf<String>()
            if (estimatedDailyPassengers > 0L) {
                val count = groupedInteger(estimatedDailyPassengers)
                parts += language.pick("~$count riders/day", "預估約 $count 人次／日", "1日約${count}人")
            }
            if (impactedStationPairs > 0) {
                val pairs = groupedInteger(impactedStationPairs.toLong())
                val englishUnit = if (impactedStationPairs == 1) "station pair" else "station pairs"
                parts += language.pick("$pairs $englishUnit", "$pairs 組站對受影響", "${pairs}駅ペアに影響")
            }
            if (parts.isEmpty()) return null
            val sep = if (language == AdvisorLanguage.JAPANESE) "・" else " · "
            return parts.joinToString(sep)
        }

        fun summary(language: AdvisorLanguage): String {
            val lines = mutableListOf(headline(language))
            crossLineSummary(language)?.let { lines += it }
            metricsSummary(language)?.let { lines += it }
            return lines.joinToString(" ")
        }

        private fun detourDeltaParts(language: AdvisorLanguage): String {
            val parts = mutableListOf<String>()
            if (detourHopDelta > 0) {
                val unit = if (detourHopDelta == 1) "stop" else "stops"
                parts += language.pick("+$detourHopDelta $unit", "多 $detourHopDelta 站", "+${detourHopDelta}駅")
            }
            if (detourDistanceDeltaMetres > 0L) {
                parts += "+${distanceText(detourDistanceDeltaMetres, language)}"
            }
            val sep = when (language) {
                AdvisorLanguage.ENGLISH -> ", "
                AdvisorLanguage.TRADITIONAL_CHINESE -> "、"
                AdvisorLanguage.JAPANESE -> "・"
            }
            return parts.joinToString(sep)
        }

        companion object {
            fun clear(edges: List<TrackEdgeID>): Impact = Impact(
                edges = edges,
                severity = Severity.LOW,
                affectedLines = emptyList(),
                strandedLines = emptyList(),
                detourAvailable = false,
                suggestedDetourLines = emptyList(),
                suggestedDetourLineNames = emptyList(),
                detourHopDelta = 0,
                detourDistanceDeltaMetres = 0L,
                crossLineImpacts = emptyList(),
                estimatedDailyPassengers = 0L,
                impactedStationPairs = 0,
            )

            private fun distanceText(metres: Long, language: AdvisorLanguage): String {
                if (metres >= 1_000L) {
                    val tenths = (metres + 50L) / 100L
                    val whole = tenths / 10L
                    val frac = tenths % 10L
                    val km = if (frac == 0L) "$whole" else "$whole.$frac"
                    return language.pick("$km km", "$km 公里", "$km km")
                }
                return language.pick("$metres m", "$metres 公尺", "$metres m")
            }

            private fun joinNames(names: List<String>, language: AdvisorLanguage): String {
                val sep = when (language) {
                    AdvisorLanguage.ENGLISH -> ", "
                    AdvisorLanguage.TRADITIONAL_CHINESE -> "、"
                    AdvisorLanguage.JAPANESE -> "・"
                }
                return names.joinToString(sep)
            }

            private fun groupedInteger(value: Long): String = AdvisorText.grouped(value)
        }
    }

    // endregion

    // region World snapshot & routing oracle

    /** One directed leg of a line journey as read by the closure analyzer. */
    data class JourneyLeg(
        val from: Int,
        val to: Int,
        val distanceUnits: Long,
        val traversalEdges: List<TrackEdgeID>,
    )

    /** One line journey (`LineJourney` projection: start edge + legs). */
    data class Journey(
        val startEdge: TrackEdgeID,
        val legs: List<JourneyLeg>,
    )

    /** One edge covered by a line in a baseline `LineMap` (`LineMap.Stretch` projection). */
    data class LineStretch(
        val line: Long,
        val edge: TrackEdgeID,
    )

    /** Line metadata read by the analyzer (`ServiceLine` projection). */
    data class ServiceLineInfo(
        val id: Long,
        val name: String,
        val stops: List<StationID>,
        val isFreight: Boolean = false,
        val isRing: Boolean = false,
        val patternCount: Int = 0,
    )

    /** Station metadata read by the analyzer (`Station` + demand + waiting counts). */
    data class StationInfo(
        val id: StationID,
        val name: String,
        val point: CatalogPlanPoint,
        val dailyTrips: Long = 0L,
        val waitingPassengers: Long = 0L,
    )

    /** Recorded boardings from line accounts (`lineYesterday` / `lineDays.last`). */
    data class LineBoardings(
        val yesterday: Long? = null,
        val lastDay: Long? = null,
    ) {
        val effective: Long get() = yesterday ?: lastDay ?: 0L
    }

    /** Routing queries evaluated on the counterfactual open vs closed worlds. */
    interface RoutingOracle {
        /** Stretches from `LineMap(world: openWorld)`. */
        fun openLineStretches(reopenedEdges: Set<TrackEdgeID>): List<LineStretch>

        /** `openWorld.lineDrivenParts(lineId, pattern)?.journeys ?? []`. */
        fun openLineDrivenParts(lineId: Long, pattern: Int?, reopenedEdges: Set<TrackEdgeID>): List<Journey>

        /** `closedWorld.lineJourney(lineId)`. */
        fun closedLineJourney(lineId: Long, newlyClosedEdges: Set<TrackEdgeID>): Journey?

        /** `closedWorld.lineDrivenParts(lineId)?.journeys ?? []`. */
        fun closedLineDrivenParts(lineId: Long, newlyClosedEdges: Set<TrackEdgeID>): List<Journey>
    }

    /** Read-only world snapshot evaluated by [analyze]. */
    data class World(
        val existingEdges: Set<TrackEdgeID>,
        val closedEdges: Set<TrackEdgeID> = emptySet(),
        val closingEdges: Set<TrackEdgeID> = emptySet(),
        val lines: List<ServiceLineInfo>,
        val stations: List<StationInfo>,
        val transferGroups: List<TransferGroup> = emptyList(),
        val keepsPassengerPlan: Boolean = false,
        val plannedPassengerLegFlows: List<PaxLegFlow>? = null,
        val lineBoardings: Map<Long, LineBoardings> = emptyMap(),
        val routing: RoutingOracle,
    ) {
        private val lineById: Map<Long, ServiceLineInfo> = lines.associateBy { it.id }
        private val stationById: Map<StationID, StationInfo> = stations.associateBy { it.id }

        fun line(id: Long): ServiceLineInfo? = lineById[id]
        fun station(id: StationID): StationInfo? = stationById[id]
        fun isTrackClosed(edge: TrackEdgeID): Boolean = edge in closedEdges
        fun isTrackClosing(edge: TrackEdgeID): Boolean = edge in closingEdges

        fun areLinkedForTransfer(a: StationID, b: StationID): Boolean =
            a != b && transferGroups.any { a.rawValue in it.stations && b.rawValue in it.stations }

        fun hasWalkingTransfer(a: StationInfo, b: StationInfo): Boolean {
            if (a.id == b.id) return false
            val dx = a.point.x - b.point.x
            val dy = a.point.y - b.point.y
            val squared = dx * dx + dy * dy
            return squared < WALK_LIMIT_SQUARED || areLinkedForTransfer(a.id, b.id)
        }
    }

    // endregion

    // region Analyzer engine

    private data class UndirectedPair(val a: StationID, val b: StationID) {
        companion object {
            fun of(first: StationID, second: StationID): UndirectedPair =
                if (first <= second) UndirectedPair(first, second) else UndirectedPair(second, first)
        }
    }

    private data class DrivenLeg(
        val fromIndex: Int,
        val toIndex: Int,
        val fromStation: StationID,
        val toStation: StationID,
        val distanceUnits: Long,
        val edges: Set<TrackEdgeID>,
    )

    private data class GraphEdge(
        val to: StationID,
        val line: Long?,
        val hops: Int,
        val distanceMetres: Long,
    )

    private data class DetourResult(
        val lines: List<Long>,
        val hops: Int,
        val distanceMetres: Long,
    )

    private data class BrokenAdjacentPair(
        val fromIndex: Int,
        val toIndex: Int,
        val baselineMetres: Long,
    )

    private data class LineAnalysis(
        val line: ServiceLineInfo,
        val openLegs: List<DrivenLeg>,
        val affectedLegs: List<DrivenLeg>,
        val survivingLegs: List<DrivenLeg>,
        val brokenAdjacentPairs: List<BrokenAdjacentPair>,
        val reroutedOnOwnTrack: Boolean,
        val ownTrackExtraMetres: Long,
    )

    private data class DirectedStopPair(val from: Int, val to: Int)

    private data class UndirectedIndexPair(val low: Int, val high: Int) {
        companion object {
            fun of(a: Int, b: Int): UndirectedIndexPair = UndirectedIndexPair(minOf(a, b), maxOf(a, b))
        }
    }

    private data class PathCost(val hops: Int, val distanceMetres: Long) : Comparable<PathCost> {
        override fun compareTo(other: PathCost): Int {
            if (hops != other.hops) return hops.compareTo(other.hops)
            return distanceMetres.compareTo(other.distanceMetres)
        }
    }

    private data class SearchState(
        val station: StationID,
        val usedRail: Boolean,
        val lastWasTransfer: Boolean,
    )

    /** Convenience overload for analyzing closing a single track edge (`GameWorld.trackClosureImpact(of:lineMap:)`). */
    fun analyze(
        edge: TrackEdgeID,
        world: World,
        openLineMap: List<LineStretch>? = null,
    ): Impact = analyze(edges = listOf(edge), world = world, openLineMap = openLineMap)

    /** Analyzes closing [edges] on [world] (`TrackClosureImpactAnalyzer.analyze`). */
    fun analyze(
        edges: List<TrackEdgeID>,
        world: World,
        openLineMap: List<LineStretch>? = null,
    ): Impact {
        val targetEdges = edges.filter { it in world.existingEdges }.toSet().sorted()
        if (targetEdges.isEmpty()) return Impact.clear(emptyList())
        val targetSet = targetEdges.toSet()

        val allCurrentlyOpen = targetEdges.all { !world.isTrackClosed(it) && !world.isTrackClosing(it) }
        val reopenedEdges = if (allCurrentlyOpen) {
            emptySet()
        } else {
            targetEdges.filter { world.isTrackClosed(it) || world.isTrackClosing(it) }.toSet()
        }
        val newlyClosedEdges = targetEdges.filter { !world.isTrackClosed(it) && !world.isTrackClosing(it) }.toSet()

        val baselineStretches = (if (allCurrentlyOpen) openLineMap else null)
            ?: world.routing.openLineStretches(reopenedEdges)
        val drivableLines = baselineStretches.mapTo(HashSet()) { it.line }
        val candidateLineIDs = baselineStretches.filter { it.edge in targetSet }.mapTo(HashSet()) { it.line }.sorted()

        if (candidateLineIDs.isEmpty()) return Impact.clear(targetEdges)

        // Step 1: Analyze each directly affected line on open vs closed counterfactual worlds.
        val lineAnalyses = mutableListOf<LineAnalysis>()
        for (lineID in candidateLineIDs) {
            val line = world.line(lineID) ?: continue
            if (line.stops.size < 2) continue
            val analysis = analyzeLine(line, world, targetSet, reopenedEdges, newlyClosedEdges) ?: continue
            lineAnalyses += analysis
        }
        if (lineAnalyses.isEmpty()) return Impact.clear(targetEdges)
        val analysisByLineID = lineAnalyses.associateBy { it.line.id }

        // Step 2: Build baseline (open) and surviving (closed) passenger rail graphs.
        val openGraph = buildPassengerGraph(world, drivableLines, analysisByLineID, useClosedLegs = false)
        val closedGraph = buildPassengerGraph(world, drivableLines, analysisByLineID, useClosedLegs = true)

        // Step 3: Resolve detour vs stranded status for every directly affected line.
        val affectedLines = mutableListOf<AffectedLine>()
        val strandedLineIDs = mutableListOf<Long>()
        val suggestedDetourSet = HashSet<Long>()
        var maxHopDelta = 0
        var maxDistanceDelta = 0L
        var anyDetourAvailable = false

        for (analysis in lineAnalyses) {
            val line = analysis.line
            if (analysis.reroutedOnOwnTrack) {
                anyDetourAvailable = true
                maxDistanceDelta = maxOf(maxDistanceDelta, analysis.ownTrackExtraMetres)
                affectedLines += AffectedLine(
                    id = line.id,
                    name = line.name,
                    isFreight = line.isFreight,
                    status = LineStatus.ReroutedOnOwnTrack(extraDistanceMetres = analysis.ownTrackExtraMetres),
                    brokenStopPairs = emptyList(),
                )
                continue
            }

            val brokenPairs = analysis.brokenAdjacentPairs.map { broken ->
                val fromID = line.stops[broken.fromIndex]
                val toID = line.stops[broken.toIndex]
                StationPair(
                    from = fromID,
                    to = toID,
                    fromName = world.station(fromID)?.name ?: "#${fromID.rawValue}",
                    toName = world.station(toID)?.name ?: "#${toID.rawValue}",
                )
            }

            if (line.isFreight) {
                strandedLineIDs += line.id
                affectedLines += AffectedLine(
                    id = line.id,
                    name = line.name,
                    isFreight = true,
                    status = LineStatus.Stranded,
                    brokenStopPairs = brokenPairs,
                )
                continue
            }

            var allBrokenLegsDetoured = true
            val lineDetourLines = HashSet<Long>()
            var lineHopDelta = 0
            var lineDistanceDelta = 0L

            for (broken in analysis.brokenAdjacentPairs) {
                val u = line.stops[broken.fromIndex]
                val v = line.stops[broken.toIndex]
                val detour = shortestDetour(from = u, to = v, graph = closedGraph)
                if (detour != null) {
                    val externalLines = detour.lines.filter { it != line.id }
                    val reportedLines = externalLines.ifEmpty { detour.lines }
                    lineDetourLines.addAll(reportedLines)
                    lineHopDelta = maxOf(lineHopDelta, maxOf(0, detour.hops - 1))
                    lineDistanceDelta = maxOf(lineDistanceDelta, maxOf(0L, detour.distanceMetres - broken.baselineMetres))
                } else {
                    allBrokenLegsDetoured = false
                    val (sideA, sideB) = splitSides(analysis.survivingLegs, seedA = u, seedB = v)
                    val bypass = shortestBypass(sources = sideA, targets = sideB, graph = closedGraph)
                    if (bypass != null) {
                        val externalLines = bypass.lines.filter { it != line.id }
                        if (externalLines.isNotEmpty()) {
                            suggestedDetourSet.addAll(externalLines)
                            anyDetourAvailable = true
                        }
                    }
                }
            }

            if (allBrokenLegsDetoured) {
                anyDetourAvailable = true
                val externalSuggested = lineDetourLines.filter { it != line.id }
                suggestedDetourSet.addAll(externalSuggested)
                maxHopDelta = maxOf(maxHopDelta, lineHopDelta)
                maxDistanceDelta = maxOf(maxDistanceDelta, lineDistanceDelta)
                affectedLines += AffectedLine(
                    id = line.id,
                    name = line.name,
                    isFreight = false,
                    status = LineStatus.Detoured(
                        detourLines = lineDetourLines.sorted(),
                        extraHops = lineHopDelta,
                        extraDistanceMetres = lineDistanceDelta,
                    ),
                    brokenStopPairs = brokenPairs,
                )
            } else {
                strandedLineIDs += line.id
                affectedLines += AffectedLine(
                    id = line.id,
                    name = line.name,
                    isFreight = false,
                    status = LineStatus.Stranded,
                    brokenStopPairs = brokenPairs,
                )
            }
        }

        val suggestedDetourLines = suggestedDetourSet.sorted()
        val suggestedDetourNames = suggestedDetourLines.mapNotNull { world.line(it)?.name }

        // Step 4: Detect cross-line interchange impacts.
        val openComponents = connectedComponents(openGraph)
        val closedComponents = connectedComponents(closedGraph)
        val affectedIDSet = lineAnalyses.mapTo(HashSet()) { it.line.id }
        val severedPassengerAnalyses = lineAnalyses.filter { !it.line.isFreight && !it.reroutedOnOwnTrack }

        val crossLineImpacts = detectCrossLineImpacts(
            world = world,
            drivableLines = drivableLines,
            affectedIDSet = affectedIDSet,
            suggestedDetourSet = suggestedDetourSet,
            severedAnalyses = severedPassengerAnalyses,
            openGraph = openGraph,
            openComponents = openComponents,
            closedComponents = closedComponents,
        )

        // Step 5: Compute impacted station pairs and estimated daily passenger volume.
        val impactedPairs = computeImpactedStationPairs(
            world = world,
            severedAnalyses = severedPassengerAnalyses,
            crossLineImpacts = crossLineImpacts,
            openComponents = openComponents,
            closedComponents = closedComponents,
        )

        val estimatedPassengers = estimateDailyPassengers(
            world = world,
            allCurrentlyOpen = allCurrentlyOpen,
            lineAnalyses = lineAnalyses,
            crossLineImpacts = crossLineImpacts,
        )

        // Step 6: Overall severity.
        val severity = when {
            strandedLineIDs.isNotEmpty() || crossLineImpacts.any { it.isStranded } -> Severity.HIGH
            affectedLines.any { it.status is LineStatus.Detoured } -> Severity.MODERATE
            else -> Severity.LOW
        }

        return Impact(
            edges = targetEdges,
            severity = severity,
            affectedLines = affectedLines,
            strandedLines = strandedLineIDs.sorted(),
            detourAvailable = anyDetourAvailable,
            suggestedDetourLines = suggestedDetourLines,
            suggestedDetourLineNames = suggestedDetourNames,
            detourHopDelta = maxHopDelta,
            detourDistanceDeltaMetres = maxDistanceDelta,
            crossLineImpacts = crossLineImpacts,
            estimatedDailyPassengers = estimatedPassengers,
            impactedStationPairs = impactedPairs,
        )
    }

    private fun analyzeLine(
        line: ServiceLineInfo,
        world: World,
        targetSet: Set<TrackEdgeID>,
        reopenedEdges: Set<TrackEdgeID>,
        newlyClosedEdges: Set<TrackEdgeID>,
    ): LineAnalysis? {
        val openJourneys = world.routing.openLineDrivenParts(line.id, pattern = null, reopenedEdges = reopenedEdges)
        val openPatternJourneys = (0 until line.patternCount).flatMap { p ->
            world.routing.openLineDrivenParts(line.id, pattern = p, reopenedEdges = reopenedEdges)
        }
        val openLegs = extractLegs(openJourneys, line)
        val openPatternLegs = extractLegs(openPatternJourneys, line)

        val affectedBaseLegs = openLegs.filter { leg -> leg.edges.any { it in targetSet } }
        val affectedPatternLegs = openPatternLegs.filter { leg -> leg.edges.any { it in targetSet } }
        if (affectedBaseLegs.isEmpty() && affectedPatternLegs.isEmpty()) return null

        val closedFullJourney = world.routing.closedLineJourney(line.id, newlyClosedEdges)
        val closedFullLegs = if (closedFullJourney != null) extractLegs(listOf(closedFullJourney), line) else emptyList()
        val closedFullValid = closedFullLegs.isNotEmpty() && closedFullLegs.all { leg -> leg.edges.none { it in targetSet } }

        if (closedFullValid && openJourneys.isNotEmpty()) {
            val openDist = openLegs.fold(0L) { acc, leg -> acc + leg.distanceUnits }
            val closedDist = closedFullLegs.fold(0L) { acc, leg -> acc + leg.distanceUnits }
            val divisor = (if (line.isRing) 1L else 2L) * WorldCoordinate.UNITS_PER_METRE
            val extraMetres = maxOf(0L, (closedDist - openDist) / maxOf(1L, divisor))
            return LineAnalysis(
                line = line,
                openLegs = openLegs,
                affectedLegs = affectedBaseLegs.ifEmpty { affectedPatternLegs },
                survivingLegs = closedFullLegs,
                brokenAdjacentPairs = emptyList(),
                reroutedOnOwnTrack = true,
                ownTrackExtraMetres = extraMetres,
            )
        }

        val closedJourneys = world.routing.closedLineDrivenParts(line.id, newlyClosedEdges)
        val survivingLegs = extractLegs(closedJourneys, line).filter { leg -> leg.edges.none { it in targetSet } }

        val survivingDirected = survivingLegs.mapTo(HashSet()) { DirectedStopPair(it.fromIndex, it.toIndex) }
        val seenBroken = HashSet<UndirectedIndexPair>()
        val brokenPairs = mutableListOf<BrokenAdjacentPair>()

        val sourceLegs = affectedBaseLegs.ifEmpty { affectedPatternLegs }
        for (leg in sourceLegs) {
            val stillRunsForward = DirectedStopPair(leg.fromIndex, leg.toIndex) in survivingDirected
            val stillRunsReverse = DirectedStopPair(leg.toIndex, leg.fromIndex) in survivingDirected
            val broken = if (line.isRing) !stillRunsForward else !(stillRunsForward && stillRunsReverse)
            if (!broken) continue
            val key = UndirectedIndexPair.of(leg.fromIndex, leg.toIndex)
            if (!seenBroken.add(key)) continue
            val metres = maxOf(1L, leg.distanceUnits / WorldCoordinate.UNITS_PER_METRE)
            brokenPairs += BrokenAdjacentPair(fromIndex = key.low, toIndex = key.high, baselineMetres = metres)
        }

        if (brokenPairs.isEmpty()) {
            val openDist = openLegs.fold(0L) { acc, leg -> acc + leg.distanceUnits }
            val closedDist = survivingLegs.fold(0L) { acc, leg -> acc + leg.distanceUnits }
            val divisor = (if (line.isRing) 1L else 2L) * WorldCoordinate.UNITS_PER_METRE
            val extraMetres = maxOf(0L, (closedDist - openDist) / maxOf(1L, divisor))
            return LineAnalysis(
                line = line,
                openLegs = openLegs,
                affectedLegs = sourceLegs,
                survivingLegs = survivingLegs,
                brokenAdjacentPairs = emptyList(),
                reroutedOnOwnTrack = true,
                ownTrackExtraMetres = extraMetres,
            )
        }

        brokenPairs.sortWith(compareBy({ it.fromIndex }, { it.toIndex }))
        return LineAnalysis(
            line = line,
            openLegs = openLegs,
            affectedLegs = sourceLegs,
            survivingLegs = survivingLegs,
            brokenAdjacentPairs = brokenPairs,
            reroutedOnOwnTrack = false,
            ownTrackExtraMetres = 0L,
        )
    }

    private fun extractLegs(journeys: List<Journey>, line: ServiceLineInfo): List<DrivenLeg> {
        val result = mutableListOf<DrivenLeg>()
        for (journey in journeys) {
            var currentEdge = journey.startEdge
            for (leg in journey.legs) {
                if (leg.from >= line.stops.size || leg.to >= line.stops.size) continue
                val edges = HashSet<TrackEdgeID>()
                if (leg.distanceUnits > 0L || leg.traversalEdges.isEmpty()) {
                    edges.add(currentEdge)
                }
                for (edge in leg.traversalEdges) {
                    edges.add(edge)
                }
                leg.traversalEdges.lastOrNull()?.let { currentEdge = it }
                result += DrivenLeg(
                    fromIndex = leg.from,
                    toIndex = leg.to,
                    fromStation = line.stops[leg.from],
                    toStation = line.stops[leg.to],
                    distanceUnits = leg.distanceUnits,
                    edges = edges,
                )
            }
        }
        return result
    }

    private fun buildPassengerGraph(
        world: World,
        drivableLines: Set<Long>,
        affectedAnalyses: Map<Long, LineAnalysis>,
        useClosedLegs: Boolean,
    ): Map<StationID, List<GraphEdge>> {
        val adjacency = HashMap<StationID, MutableList<GraphEdge>>()
        val activeStations = HashSet<StationID>()

        fun addUndirected(a: StationID, b: StationID, line: Long?, hops: Int, distanceMetres: Long) {
            if (a == b) return
            adjacency.getOrPut(a) { mutableListOf() }.add(GraphEdge(to = b, line = line, hops = hops, distanceMetres = distanceMetres))
            adjacency.getOrPut(b) { mutableListOf() }.add(GraphEdge(to = a, line = line, hops = hops, distanceMetres = distanceMetres))
        }

        for (line in world.lines) {
            if (line.isFreight || line.stops.size < 2 || line.id !in drivableLines) continue
            activeStations.addAll(line.stops)

            val analysis = affectedAnalyses[line.id]
            if (analysis != null) {
                val legs = if (useClosedLegs) analysis.survivingLegs else analysis.openLegs
                val addedPairs = HashSet<UndirectedPair>()
                for (leg in legs) {
                    val pair = UndirectedPair.of(leg.fromStation, leg.toStation)
                    if (!addedPairs.add(pair)) continue
                    val metres = maxOf(1L, leg.distanceUnits / WorldCoordinate.UNITS_PER_METRE)
                    addUndirected(leg.fromStation, leg.toStation, line = line.id, hops = 1, distanceMetres = metres)
                }
            } else {
                val stopCount = line.stops.size
                for (idx in 0 until stopCount - 1) {
                    val a = line.stops[idx]
                    val b = line.stops[idx + 1]
                    addUndirected(a, b, line = line.id, hops = 1, distanceMetres = straightLineMetres(a, b, world))
                }
                if (line.isRing && stopCount >= 3) {
                    val a = line.stops[stopCount - 1]
                    val b = line.stops[0]
                    addUndirected(a, b, line = line.id, hops = 1, distanceMetres = straightLineMetres(a, b, world))
                }
            }
        }

        // Transfer groups (interchange complexes).
        for (group in world.transferGroups) {
            val members = group.stations.map(::StationID).filter { it in activeStations }
            if (members.size < 2) continue
            for (i in 0 until members.size) {
                for (j in (i + 1) until members.size) {
                    val a = members[i]
                    val b = members[j]
                    addUndirected(a, b, line = null, hops = 0, distanceMetres = straightLineMetres(a, b, world))
                }
            }
        }

        // Walking transfers between nearby active stations.
        val stationList = activeStations.sorted().mapNotNull { world.station(it) }
        for (i in 0 until stationList.size) {
            val sA = stationList[i]
            for (j in (i + 1) until stationList.size) {
                val sB = stationList[j]
                if (Math.abs(sA.point.x - sB.point.x) >= WALK_LIMIT_UNITS || Math.abs(sA.point.y - sB.point.y) >= WALK_LIMIT_UNITS) {
                    continue
                }
                if (world.hasWalkingTransfer(sA, sB)) {
                    val metres = straightLineMetres(sA.point, sB.point)
                    addUndirected(sA.id, sB.id, line = null, hops = 0, distanceMetres = metres)
                }
            }
        }

        val edgeOrder = compareBy<GraphEdge>({ it.to }, { it.line ?: -1L }, { it.distanceMetres })
        for (list in adjacency.values) {
            list.sortWith(edgeOrder)
        }
        return adjacency
    }

    private fun shortestDetour(
        from: StationID,
        to: StationID,
        graph: Map<StationID, List<GraphEdge>>,
    ): DetourResult? = shortestBypass(setOf(from), setOf(to), graph)

    private fun shortestBypass(
        sources: Set<StationID>,
        targets: Set<StationID>,
        graph: Map<StationID, List<GraphEdge>>,
    ): DetourResult? {
        if (sources.isEmpty() || targets.isEmpty()) return null
        val dist = HashMap<SearchState, PathCost>()
        val previous = HashMap<SearchState, Pair<SearchState, Long?>>()
        val frontier = mutableListOf<SearchState>()

        for (source in sources.sorted()) {
            val start = SearchState(station = source, usedRail = false, lastWasTransfer = false)
            dist[start] = PathCost(hops = 0, distanceMetres = 0L)
            frontier += start
        }

        val settled = HashSet<SearchState>()
        var bestTarget: SearchState? = null

        while (frontier.isNotEmpty()) {
            var bestIdx = 0
            for (idx in 1 until frontier.size) {
                val a = frontier[idx]
                val b = frontier[bestIdx]
                val ca = dist.getValue(a)
                val cb = dist.getValue(b)
                val cmp = ca.compareTo(cb)
                if (cmp < 0 || (cmp == 0 && statePrecedes(a, b))) {
                    bestIdx = idx
                }
            }
            val current = frontier.removeAt(bestIdx)
            if (!settled.add(current)) continue
            val currentCost = dist.getValue(current)

            if (current.usedRail && current.station in targets && current.station !in sources) {
                bestTarget = current
                break
            }

            for (edge in graph[current.station].orEmpty()) {
                val isTransfer = edge.line == null
                if (isTransfer && current.lastWasTransfer) continue
                val nextState = SearchState(
                    station = edge.to,
                    usedRail = current.usedRail || !isTransfer,
                    lastWasTransfer = isTransfer,
                )
                if (nextState in settled) continue
                val nextCost = PathCost(
                    hops = currentCost.hops + edge.hops,
                    distanceMetres = currentCost.distanceMetres + edge.distanceMetres,
                )
                val existing = dist[nextState]
                if (existing != null && existing <= nextCost) continue
                dist[nextState] = nextCost
                previous[nextState] = current to edge.line
                frontier += nextState
            }
        }

        val target = bestTarget ?: return null
        val finalCost = dist[target] ?: return null
        val linesUsed = HashSet<Long>()
        var cursor = target
        while (true) {
            val prev = previous[cursor] ?: break
            prev.second?.let { linesUsed.add(it) }
            cursor = prev.first
        }
        return DetourResult(
            lines = linesUsed.sorted(),
            hops = finalCost.hops,
            distanceMetres = finalCost.distanceMetres,
        )
    }

    private fun statePrecedes(a: SearchState, b: SearchState): Boolean {
        if (a.station != b.station) return a.station < b.station
        val aRail = if (a.usedRail) 1 else 0
        val bRail = if (b.usedRail) 1 else 0
        if (aRail != bRail) return aRail < bRail
        val aTr = if (a.lastWasTransfer) 1 else 0
        val bTr = if (b.lastWasTransfer) 1 else 0
        return aTr < bTr
    }

    private fun splitSides(
        survivingLegs: List<DrivenLeg>,
        seedA: StationID,
        seedB: StationID,
    ): Pair<Set<StationID>, Set<StationID>> {
        val adj = HashMap<StationID, MutableList<StationID>>()
        for (leg in survivingLegs) {
            adj.getOrPut(leg.fromStation) { mutableListOf() }.add(leg.toStation)
            adj.getOrPut(leg.toStation) { mutableListOf() }.add(leg.fromStation)
        }
        fun flood(seed: StationID): Set<StationID> {
            val visited = LinkedHashSet<StationID>()
            visited.add(seed)
            val queue = ArrayList<StationID>()
            queue.add(seed)
            var head = 0
            while (head < queue.size) {
                val cur = queue[head++]
                for (next in adj[cur].orEmpty()) {
                    if (visited.add(next)) queue.add(next)
                }
            }
            return visited
        }
        val sideA = flood(seedA)
        val sideB = flood(seedB).filterTo(LinkedHashSet()) { it !in sideA }
        return sideA to sideB
    }

    private fun connectedComponents(graph: Map<StationID, List<GraphEdge>>): Map<StationID, Int> {
        val component = HashMap<StationID, Int>()
        var nextID = 0
        for (station in graph.keys.sorted()) {
            if (station in component) continue
            val queue = ArrayList<StationID>()
            queue.add(station)
            component[station] = nextID
            var head = 0
            while (head < queue.size) {
                val cur = queue[head++]
                for (edge in graph[cur].orEmpty()) {
                    if (edge.to !in component) {
                        component[edge.to] = nextID
                        queue.add(edge.to)
                    }
                }
            }
            nextID += 1
        }
        return component
    }

    private fun detectCrossLineImpacts(
        world: World,
        drivableLines: Set<Long>,
        affectedIDSet: Set<Long>,
        suggestedDetourSet: Set<Long>,
        severedAnalyses: List<LineAnalysis>,
        openGraph: Map<StationID, List<GraphEdge>>,
        openComponents: Map<StationID, Int>,
        closedComponents: Map<StationID, Int>,
    ): List<CrossLineImpact> {
        if (severedAnalyses.isEmpty()) return emptyList()

        val transferNeighbors = HashMap<StationID, MutableSet<StationID>>()
        for ((station, edges) in openGraph) {
            val set = transferNeighbors.getOrPut(station) { HashSet() }
            set.add(station)
            for (edge in edges) {
                if (edge.line == null) set.add(edge.to)
            }
        }

        val impacts = mutableListOf<CrossLineImpact>()
        for (other in world.lines) {
            if (other.isFreight || other.id !in drivableLines || other.id in affectedIDSet) continue
            val otherStops = other.stops.toSet()
            val interchanges = HashSet<StationID>()
            var isStranded = false
            var isDetoured = false

            for (analysis in severedAnalyses) {
                val severedStops = analysis.line.stops.toSet()
                val sharedWithThisLine = HashSet<StationID>()
                for (stop in otherStops) {
                    if (stop in severedStops) {
                        sharedWithThisLine.add(stop)
                    } else {
                        val neighbors = transferNeighbors[stop]
                        if (neighbors != null && neighbors.any { it in severedStops }) {
                            sharedWithThisLine.add(stop)
                        }
                    }
                }
                if (sharedWithThisLine.isEmpty()) continue
                interchanges.addAll(sharedWithThisLine)

                val otherClosedComponents = otherStops.mapNotNullTo(HashSet()) { closedComponents[it] }
                val otherOpenComponents = otherStops.mapNotNullTo(HashSet()) { openComponents[it] }

                for (stopOnSevered in severedStops) {
                    val openComp = openComponents[stopOnSevered] ?: continue
                    if (openComp !in otherOpenComponents) continue
                    val closedComp = closedComponents[stopOnSevered]
                    if (closedComp != null && closedComp in otherClosedComponents) {
                        if (other.id !in suggestedDetourSet && stopOnSevered !in sharedWithThisLine) {
                            val lineComp = lineSurvivingComponents(analysis.line, analysis.survivingLegs)
                            val interchangeLineComps = HashSet<Int>()
                            for (ic in sharedWithThisLine) {
                                val expanded = transferNeighbors[ic] ?: setOf(ic)
                                for (s in expanded) {
                                    lineComp[s]?.let { interchangeLineComps.add(it) }
                                }
                            }
                            val stopLineComp = lineComp[stopOnSevered]
                            if (stopLineComp != null && stopLineComp !in interchangeLineComps) {
                                isDetoured = true
                            }
                        }
                    } else {
                        isStranded = true
                    }
                }
            }

            if (isStranded || isDetoured) {
                impacts += CrossLineImpact(
                    id = other.id,
                    name = other.name,
                    interchangeStations = interchanges.sorted(),
                    isStranded = isStranded,
                )
            }
        }
        impacts.sortBy { it.id }
        return impacts
    }

    private fun lineSurvivingComponents(
        line: ServiceLineInfo,
        survivingLegs: List<DrivenLeg>,
    ): Map<StationID, Int> {
        val adj = HashMap<StationID, MutableList<StationID>>()
        for (leg in survivingLegs) {
            adj.getOrPut(leg.fromStation) { mutableListOf() }.add(leg.toStation)
            adj.getOrPut(leg.toStation) { mutableListOf() }.add(leg.fromStation)
        }
        val comp = HashMap<StationID, Int>()
        var nextID = 0
        for (stop in line.stops) {
            if (stop in comp) continue
            val queue = ArrayList<StationID>()
            queue.add(stop)
            comp[stop] = nextID
            var head = 0
            while (head < queue.size) {
                val cur = queue[head++]
                for (next in adj[cur].orEmpty()) {
                    if (next !in comp) {
                        comp[next] = nextID
                        queue.add(next)
                    }
                }
            }
            nextID += 1
        }
        return comp
    }

    private fun computeImpactedStationPairs(
        world: World,
        severedAnalyses: List<LineAnalysis>,
        crossLineImpacts: List<CrossLineImpact>,
        openComponents: Map<StationID, Int>,
        closedComponents: Map<StationID, Int>,
    ): Int {
        val pairs = HashSet<UndirectedPair>()
        for (analysis in severedAnalyses) {
            val line = analysis.line
            val lineComp = lineSurvivingComponents(line, analysis.survivingLegs)
            val stops = line.stops.toSet().sorted()
            for (i in 0 until stops.size) {
                val a = stops[i]
                for (j in (i + 1) until stops.size) {
                    val b = stops[j]
                    if (lineComp[a] != lineComp[b]) {
                        pairs.add(UndirectedPair.of(a, b))
                    }
                }
            }
            for (cross in crossLineImpacts) {
                val otherLine = world.line(cross.id) ?: continue
                val interchangeSet = cross.interchangeStations.toSet()
                val otherStops = otherLine.stops.filter { it !in interchangeSet }
                val severedOnOtherSide = stops.filter { stop ->
                    val openA = openComponents[stop] ?: return@filter false
                    cross.interchangeStations.any { ic ->
                        openComponents[ic] == openA && (
                            closedComponents[stop] != closedComponents[ic] ||
                                lineComp[stop] != lineComp[ic]
                            )
                    }
                }
                for (a in severedOnOtherSide) {
                    for (b in otherStops) {
                        if (a != b) pairs.add(UndirectedPair.of(a, b))
                    }
                }
            }
        }
        return pairs.size
    }

    private fun estimateDailyPassengers(
        world: World,
        allCurrentlyOpen: Boolean,
        lineAnalyses: List<LineAnalysis>,
        crossLineImpacts: List<CrossLineImpact>,
    ): Long {
        val passengerAnalyses = lineAnalyses.filter { !it.line.isFreight }
        if (passengerAnalyses.isEmpty()) return 0L

        // Priority 1: Exact planned passenger leg flows when cached.
        if (allCurrentlyOpen && world.keepsPassengerPlan) {
            val flows = world.plannedPassengerLegFlows
            if (!flows.isNullOrEmpty()) {
                val byLine = passengerAnalyses.associateBy { it.line.id }
                var total = 0L
                for (flow in flows) {
                    val analysis = byLine[flow.line] ?: continue
                    if (legCrossesAffectedSpan(StationID(flow.from), StationID(flow.to), analysis)) {
                        total += flow.hourly.fold(0L) { acc, h -> acc + h }
                    }
                }
                if (total > 0L) return total
            }
        }

        // Priority 2: Recorded line daily boardings from line accounts.
        var accountsTotal = 0L
        for (analysis in passengerAnalyses) {
            val boardings = world.lineBoardings[analysis.line.id]?.effective ?: 0L
            if (boardings <= 0L) continue
            val share = affectedPairShare(analysis)
            accountsTotal += swiftRoundedToLong(boardings.toDouble() * share)
        }
        if (accountsTotal > 0L) return accountsTotal

        // Priority 3: Fast proportional demand estimate directly from station dailyTrips.
        var demandTotal = 0L
        val seenStations = HashSet<StationID>()
        for (analysis in passengerAnalyses) {
            val line = analysis.line
            val stops = line.stops.toSet().sorted()
            if (stops.size < 2) continue

            val components = stopComponentsWithoutAffectedLegs(analysis)
            val componentDemand = HashMap<Int, Long>()
            var totalDemand = 0L
            for (stop in stops) {
                val d = world.station(stop)?.dailyTrips ?: 0L
                val c = components[stop]
                if (c != null) componentDemand[c] = (componentDemand[c] ?: 0L) + d
                totalDemand += d
            }

            if (totalDemand > 0L) {
                if (componentDemand.size >= 2) {
                    for (stop in stops) {
                        val d = world.station(stop)?.dailyTrips ?: 0L
                        val c = components[stop]
                        if (d <= 0L || c == null) continue
                        val otherTotal = totalDemand - d
                        val acrossTotal = totalDemand - (componentDemand[c] ?: 0L)
                        if (otherTotal > 0L && acrossTotal > 0L) {
                            demandTotal += d * acrossTotal / otherTotal
                        }
                    }
                } else {
                    demandTotal += maxOf(1L, totalDemand / stops.size.toLong())
                }
            }

            seenStations.addAll(stops)
            for (cross in crossLineImpacts) {
                if (!cross.isStranded) continue
                val otherLine = world.line(cross.id) ?: continue
                val otherDemand = otherLine.stops.filter { it !in seenStations }
                    .fold(0L) { acc, st -> acc + (world.station(st)?.dailyTrips ?: 0L) }
                if (otherDemand <= 0L || totalDemand <= 0L) continue
                val interchangeComps = cross.interchangeStations.mapNotNullTo(HashSet()) { components[it] }
                val severedDemand = stops.filter { stop ->
                    val c = components[stop]
                    c != null && c !in interchangeComps
                }.fold(0L) { acc, st -> acc + (world.station(st)?.dailyTrips ?: 0L) }
                val combined = totalDemand + otherDemand
                if (severedDemand > 0L && combined > 0L) {
                    demandTotal += (severedDemand * otherDemand * 2L) / combined
                }
            }
        }
        if (demandTotal > 0L) return demandTotal

        // Final fallback: waiting passengers currently at affected stations.
        var waiting = 0L
        for (stationID in seenStations) {
            waiting += world.station(stationID)?.waitingPassengers ?: 0L
        }
        return waiting
    }

    private fun legCrossesAffectedSpan(from: StationID, to: StationID, analysis: LineAnalysis): Boolean {
        val stops = analysis.line.stops
        val iFrom = stops.indexOf(from)
        val iTo = stops.indexOf(to)
        if (iFrom < 0 || iTo < 0 || iFrom == iTo) return false
        val low = minOf(iFrom, iTo)
        val high = maxOf(iFrom, iTo)
        return analysis.affectedLegs.any { leg ->
            val legLow = minOf(leg.fromIndex, leg.toIndex)
            val legHigh = maxOf(leg.fromIndex, leg.toIndex)
            if (analysis.line.isRing && legHigh - legLow > 1) {
                true
            } else {
                legLow >= low && legHigh <= high
            }
        }
    }

    private fun affectedPairShare(analysis: LineAnalysis): Double {
        val stops = analysis.line.stops.toSet().toList()
        val n = stops.size
        if (n < 2) return 1.0
        val comps = stopComponentsWithoutAffectedLegs(analysis)
        val totalPairs = n * (n - 1) / 2
        if (totalPairs <= 0) return 1.0
        var crossingPairs = 0
        for (i in 0 until n) {
            for (j in (i + 1) until n) {
                if (comps[stops[i]] != comps[stops[j]]) crossingPairs += 1
            }
        }
        if (crossingPairs == 0) return 1.0 / n.toDouble()
        return crossingPairs.toDouble() / totalPairs.toDouble()
    }

    private fun stopComponentsWithoutAffectedLegs(analysis: LineAnalysis): Map<StationID, Int> {
        val affectedIndexPairs = analysis.affectedLegs.mapTo(HashSet()) { UndirectedIndexPair.of(it.fromIndex, it.toIndex) }
        val line = analysis.line
        val adj = HashMap<StationID, MutableList<StationID>>()
        for (idx in 0 until line.stops.size - 1) {
            if (UndirectedIndexPair.of(idx, idx + 1) in affectedIndexPairs) continue
            val a = line.stops[idx]
            val b = line.stops[idx + 1]
            adj.getOrPut(a) { mutableListOf() }.add(b)
            adj.getOrPut(b) { mutableListOf() }.add(a)
        }
        if (line.isRing && line.stops.size >= 3) {
            val last = line.stops.size - 1
            if (UndirectedIndexPair.of(0, last) !in affectedIndexPairs) {
                val a = line.stops[last]
                val b = line.stops[0]
                adj.getOrPut(a) { mutableListOf() }.add(b)
                adj.getOrPut(b) { mutableListOf() }.add(a)
            }
        }
        val comp = HashMap<StationID, Int>()
        var nextID = 0
        for (stop in line.stops) {
            if (stop in comp) continue
            val queue = ArrayList<StationID>()
            queue.add(stop)
            comp[stop] = nextID
            var head = 0
            while (head < queue.size) {
                val cur = queue[head++]
                for (next in adj[cur].orEmpty()) {
                    if (next !in comp) {
                        comp[next] = nextID
                        queue.add(next)
                    }
                }
            }
            nextID += 1
        }
        return comp
    }

    private fun straightLineMetres(from: StationID, to: StationID, world: World): Long {
        val pA = world.station(from)?.point ?: return 1L
        val pB = world.station(to)?.point ?: return 1L
        return straightLineMetres(pA, pB)
    }

    private fun straightLineMetres(a: CatalogPlanPoint, b: CatalogPlanPoint): Long {
        val dx = (a.x - b.x).toDouble()
        val dy = (a.y - b.y).toDouble()
        val units = Math.sqrt(dx * dx + dy * dy)
        return maxOf(1L, swiftRoundedToLong(units / WorldCoordinate.UNITS_PER_METRE.toDouble()))
    }

    private fun swiftRoundedToLong(value: Double): Long {
        val size = Math.abs(value)
        val whole = Math.floor(size)
        val rounded = Math.copySign(if (size - whole >= 0.5) whole + 1.0 else whole, value)
        require(rounded >= -9.223372036854775808E18 && rounded < 9.223372036854775808E18) {
            "$value does not fit a 64-bit integer"
        }
        return rounded.toLong()
    }

    // endregion
}
