package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DegradedSignalSingleTrackConstants as Rules
import io.github.a91453.railwaygame.DegradedSignalSingleTrackEngine as Engine

/**
 * Decision 1635: the single-track and degraded signalling advisor, a port of
 * iOS `Sources/GamePresentation/DegradedSignalSingleTrackAdvisor.swift` on
 * decision 1559's engine ([DegradedSignalSingleTrackEngine]). Only the
 * selected track and its availability are observations; occupied and
 * reserved blocks are healthy signals. The faults and the dispatcher's
 * confirmation are comparisons, never commands or live alarms.
 *
 * Pure Kotlin: iOS copies the network, anchor, purchases and lines out of a
 * `GameWorld`; here the caller hands in the same as a value
 * ([DegradedSignalNetwork]). The view's request built from the session's
 * selection and the task cancellation are not ported; the selection arrives
 * as a [DegradedSignalSingleTrackAdvisor.Target].
 */

/** A point in GameCore's world units (`WorldCoordinate`). */
data class DegradedSignalPoint(val x: Long, val y: Long, val z: Long = 0)

/** A track node: where it is and the edges that end there, in ascending order (`TrackNode.ends`). */
data class DegradedSignalNode(val id: Long, val position: DegradedSignalPoint, val ends: List<Long>)

/** One track edge as the advisor reads it (GameCore `TrackEdge`). */
data class DegradedSignalTrack(
    val id: Long,
    val from: Long,
    val to: Long,
    /** `TrackEdge.length`, world units. */
    val lengthUnits: Long,
    /** The speeds of `TrackEdge.speedLimits`, km/h; empty on a straight edge. */
    val speedLimitsKmh: List<Long> = emptyList(),
    /** `TrackSystem` raw value; anything but "conventional" is a guideway. */
    val system: String = DegradedSignalNetwork.CONVENTIONAL,
    /** `TrackGauge`, compared only for equality. */
    val gauge: String = "standard",
    /**
     * `TrackGeometry(from:to:curve:profile:)?.location(at: length / 2).position`,
     * as GameCore computes it; null when GameCore builds no geometry.
     */
    val midpoint: DegradedSignalPoint?,
) {
    val isGuideway: Boolean get() = system != DegradedSignalNetwork.CONVENTIONAL
}

/** A railway purchase (GameCore `LineAcquisition` of kind `.railway`). */
data class DegradedSignalPurchase(
    /** The edges the purchase laid, or null. */
    val track: List<Long>?,
    /** The service line it runs, or null. */
    val line: Long?,
    /** `LineAcquisition.realLine`, "system:line". */
    val realLine: String,
)

/** What the advisor reads of a service line (GameCore `ServiceLine`). */
data class DegradedSignalServiceLine(val id: Long, val topSpeedKmh: Long, val isHighSpeed: Boolean)

/** A value snapshot of the world the advisor reads (iOS `DegradedSignalSingleTrackAdvisor.Snapshot`). */
data class DegradedSignalNetwork(
    val nodes: List<DegradedSignalNode> = emptyList(),
    /** In the network's order. */
    val edges: List<DegradedSignalTrack> = emptyList(),
    /** `RailwayNetwork.closedEdges`, ascending. */
    val closedEdges: List<Long> = emptyList(),
    /** `RailwayNetwork.closingEdges`, ascending. */
    val closingEdges: List<Long> = emptyList(),
    /** Each station's platform edges, in order along the track (`platforms(of:)`). */
    val platforms: Map<Long, List<Long>> = emptyMap(),
    /**
     * ISO country of the map: `CountryLookup.country(at:)` of the anchor,
     * else the disruptions' country, else [HOME_COUNTRY].
     */
    val country: String = HOME_COUNTRY,
    /** The railway purchases, in the world's order. */
    val purchases: List<DegradedSignalPurchase> = emptyList(),
    val lines: List<DegradedSignalServiceLine> = emptyList(),
) {
    private val nodeById by lazy { nodes.associateBy { it.id } }
    private val edgeById by lazy { edges.associateBy { it.id } }

    fun node(id: Long): DegradedSignalNode? = nodeById[id]

    fun edge(id: Long): DegradedSignalTrack? = edgeById[id]

    fun isClosed(id: Long): Boolean = closedEdges.contains(id)

    fun isClosing(id: Long): Boolean = closingEdges.contains(id)

    companion object {
        const val CONVENTIONAL = "conventional"

        /** GameCore's `HolidayCalendar.home`. */
        const val HOME_COUNTRY = "TW"

        /** GameCore's `WorldCoordinate.unitsPerMetre`. */
        const val UNITS_PER_METRE = 64L

        /** GameCore's `RailwayNetwork.trackSpacing`, 4 m. */
        const val TRACK_SPACING = 256L

        /** The double-track tool's spacing (`DoubleTrack.spacing`, a side platform's 5 m). */
        const val DOUBLE_TRACK_SPACING = 5 * UNITS_PER_METRE

        /** `DoubleTrack.joinReach`, 1 m. */
        const val DOUBLE_TRACK_JOIN_REACH = UNITS_PER_METRE

        /** GameCore's `TrainPerformance.standard.topSpeed`. */
        const val STANDARD_TOP_SPEED_KMH = 110L

        /** GameCore's `TrainPerformance.metro.topSpeed`. */
        const val METRO_TOP_SPEED_KMH = 80L
    }
}

data class DegradedSignalSingleTrackAdvisor(
    val title: String,
    val section: String,
    val current: Estimate,
    val comparisonTitle: String,
    val comparisons: List<Estimate>,
    val token: String,
    val bus: String,
    val edge: Long,
    val sightKmh: Long,
    val activationMin: Long,
) {
    /** What the inspector has selected. */
    sealed class Target {
        data class Edge(val id: Long) : Target()
        data class Station(val id: Long) : Target()
        data class Node(val id: Long) : Target()
        data object Network : Target()
    }

    data class Estimate(
        val title: String,
        val metrics: String,
        val mode: DegradedSignalMode,
        val speedKmh: Long,
        val traverseSec: Long?,
        val pairsPerHour: Long,
    ) {
        val id: String get() = mode.raw
    }

    /** One section, compared at short sight distance with C03's three-train convoys; the capacity is for ONE track. */
    data class Section(
        val region: DegradedSignalRegion,
        val lineClass: DegradedSignalLineClass,
        val lengthM: Long,
        val lineSpeedKmh: Long,
        val usableTracks: Long,
    ) {
        fun estimate(
            language: AdvisorLanguage,
            failed: Long = 0,
            confirmed: Boolean = false,
            closed: Boolean = false,
        ): Estimate {
            val result = Engine.escalate(
                DegradedSignalFault(
                    region, lineClass, lineSpeedKmh, failed, 0, if (closed) 0 else usableTracks,
                    false, confirmed, 0, lengthM,
                ),
            )
            val title = when (result.mode) {
                DegradedSignalMode.NORMAL -> language.pick("Normal operation", "正常行車", "通常運転")
                DegradedSignalMode.RESTRICTIVE_SIGHT -> language.pick(
                    "Automatic block failure · run on sight", "自動閉塞失效 · 目視行車", "自動閉塞故障・見通し運転",
                )
                DegradedSignalMode.SUBSTITUTE_BLOCK -> {
                    val sight = Rules.SUBSTITUTE_BLOCK_CLEAR_SIGHT_M
                    language.pick(
                        "Confirmed single-track token · visibility under $sight m",
                        "指導通信單線路籤 · 已人工確認，視距不足 $sight 公尺",
                        "指令確認済みの指導通信式・視距離$sight m未満",
                    )
                }
                DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE -> language.pick("Full closure for repairs", "全線封閉搶修", "復旧作業のため全線閉鎖")
            }
            val metrics: String
            val pairs: Long
            val margin = result.marginSec
            val seconds = result.traverseSec
            if (margin != null && seconds != null) {
                val cycle = Engine.singleTrackCycle(
                    DegradedSignalSingleTrackWorkingSection(
                        lengthM, result.capKmh, margin, Rules.MAX_CONVOY_COUNT, Rules.MAX_CONVOY_COUNT, 180, 240,
                    ),
                )
                pairs = cycle.pairsPerHour
                val speed = result.capKmh
                metrics = language.pick(
                    "$speed km/h · $seconds s · single track up to $pairs pairs/h",
                    "$speed km/h · 通過 $seconds 秒 · 單線每小時最多 $pairs 對",
                    "$speed km/h・通過に${seconds}秒・単線で毎時最大${pairs}往復",
                )
            } else {
                pairs = 0
                metrics = language.pick("No through trains · 0 pairs/h", "禁止通行 · 每小時 0 對", "通行不可・毎時0往復")
            }
            return Estimate(title, metrics, result.mode, result.capKmh, result.traverseSec, pairs)
        }
    }

    companion object {
        /** iOS `advisory(_:request:)` without the task: the card, or null where `make` has none or throws. */
        fun advisory(network: DegradedSignalNetwork, target: Target, language: AdvisorLanguage): DegradedSignalSingleTrackAdvisor? =
            try {
                make(network, target, language)
            } catch (error: DegradedSignalSingleTrackError) {
                null
            }

        private fun selectedEdge(target: Target, network: DegradedSignalNetwork): DegradedSignalTrack? {
            fun rail(id: Long): DegradedSignalTrack? {
                val edge = network.edge(id) ?: return null
                return if (edge.isGuideway) null else edge
            }
            val candidates: List<Long> = when (target) {
                is Target.Edge -> return rail(target.id)
                is Target.Station -> network.platforms[target.id] ?: emptyList()
                is Target.Node -> network.node(target.id)?.ends ?: emptyList()
                Target.Network -> {
                    // A labelled example from this network, never an unrelated edge
                    // substituted for an invalid track or a station without rails.
                    for (ids in listOf(network.closedEdges, network.closingEdges)) {
                        for (id in ids) rail(id)?.let { return it }
                    }
                    return network.edges.firstOrNull { !it.isGuideway }
                }
            }
            var first: DegradedSignalTrack? = null
            for (id in candidates) {
                val edge = rail(id) ?: continue
                if (network.isClosed(id) || network.isClosing(id)) return edge
                if (first == null) first = edge
            }
            return first
        }

        /** A matching second edge laid by the double-track tool in either direction; a crossing or another gauge is not one. */
        private fun parallel(edge: DegradedSignalTrack, network: DegradedSignalNetwork): DegradedSignalTrack? {
            val start = network.node(edge.from)?.position ?: return null
            val end = network.node(edge.to)?.position ?: return null
            fun beside(a: DegradedSignalPoint, b: DegradedSignalPoint): Boolean {
                val dx = a.x - b.x
                val dy = a.y - b.y
                val reach = DegradedSignalNetwork.DOUBLE_TRACK_SPACING + DegradedSignalNetwork.DOUBLE_TRACK_JOIN_REACH
                if (!(kotlin.math.abs(dx) <= reach && kotlin.math.abs(dy) <= reach &&
                        kotlin.math.abs(a.z - b.z) <= DegradedSignalNetwork.DOUBLE_TRACK_JOIN_REACH)
                ) {
                    return false
                }
                val squared = dx * dx + dy * dy
                val spacing = DegradedSignalNetwork.TRACK_SPACING
                return squared >= spacing * spacing && squared <= reach * reach
            }
            // Scan nodes once. Only edges ending beside the selection can match.
            for (node in network.nodes) {
                if (!beside(start, node.position)) continue
                for (connection in node.ends) {
                    if (connection == edge.id) continue
                    val other = network.edge(connection) ?: continue
                    if (other.system != edge.system || other.gauge != edge.gauge) continue
                    val a = network.node(other.from)?.position ?: continue
                    val b = network.node(other.to)?.position ?: continue
                    if (!beside(end, if (other.from == node.id) b else a)) continue
                    val main = edge.midpoint ?: continue
                    val second = other.midpoint ?: continue
                    if (!beside(main, second)) continue
                    return other
                }
            }
            return null
        }

        /** The card for `target`, or null: no rail track there, or a map outside the four regions. */
        fun make(network: DegradedSignalNetwork, target: Target, language: AdvisorLanguage): DegradedSignalSingleTrackAdvisor? {
            val selected = selectedEdge(target, network) ?: return null
            val region: DegradedSignalRegion
            val place: String
            when (network.country) {
                "TW" -> {
                    region = DegradedSignalRegion.TAIWAN
                    place = language.pick("Taiwan", "台灣", "台湾")
                }
                "HK" -> {
                    region = DegradedSignalRegion.HONG_KONG
                    place = language.pick("Hong Kong", "香港", "香港")
                }
                "JP" -> {
                    region = DegradedSignalRegion.JAPAN
                    place = language.pick("Japan", "日本", "日本")
                }
                "FI" -> {
                    region = DegradedSignalRegion.FINLAND
                    place = language.pick("Finland", "芬蘭", "フィンランド")
                }
                else -> return null
            }
            val other = parallel(selected, network)
            val tracks = listOfNotNull(selected, other)
            val usable = tracks.filter { !network.isClosed(it.id) && !network.isClosing(it.id) }
            val edge = usable.firstOrNull() ?: selected
            var lineClass = if (region == DegradedSignalRegion.HONG_KONG) DegradedSignalLineClass.METRO else DegradedSignalLineClass.CONVENTIONAL
            var speed = if (region == DegradedSignalRegion.HONG_KONG) {
                DegradedSignalNetwork.METRO_TOP_SPEED_KMH
            } else {
                DegradedSignalNetwork.STANDARD_TOP_SPEED_KMH
            }
            for (purchase in network.purchases) {
                if (purchase.track?.contains(edge.id) != true) continue
                val id = purchase.line ?: continue
                val line = network.lines.firstOrNull { it.id == id } ?: continue
                speed = line.topSpeedKmh
                // Swift's `split(separator:)` drops empty pieces.
                val system = purchase.realLine.split(':').firstOrNull { it.isNotEmpty() }
                if (region == DegradedSignalRegion.JAPAN && (line.isHighSpeed || system?.endsWith("shinkansen") == true)) {
                    lineClass = DegradedSignalLineClass.SHINKANSEN
                }
                break
            }
            val limit = minOf(speed, edge.speedLimitsKmh.minOrNull() ?: speed)
            val metres = Engine.ceilDiv(edge.lengthUnits, DegradedSignalNetwork.UNITS_PER_METRE)
            val profile = Section(region, lineClass, metres, limit, usable.size.toLong())
            val current = profile.estimate(language)
            val sight = Engine.regionalSightCapKmh(region, lineClass)
            val activation = DegradedSignalSingleTrackSpec.busActivations.firstOrNull { it.region == region } ?: return null
            val comparisons = if (usable.isEmpty()) {
                emptyList()
            } else {
                listOf(
                    profile.estimate(language, failed = 1),
                    profile.estimate(language, failed = Rules.SUBSTITUTE_BLOCK_TRACK_CIRCUIT_THRESHOLD, confirmed = true),
                    profile.estimate(language, closed = true),
                )
            }
            val parts = mutableListOf(
                place,
                language.pick("Track #${edge.id}", "軌段 #${edge.id}", "区間 #${edge.id}"),
                language.pick("$metres m", "$metres 公尺", "$metres m"),
            )
            if (target == Target.Network) parts.add(0, language.pick("Network example", "路網範例", "路線網の例"))
            if (tracks.any { network.isClosing(it.id) }) {
                parts.add(language.pick("Closing after trains clear", "列車出清後封閉", "列車が抜け次第、線路閉鎖"))
            }
            if (usable.size == 2) {
                parts.add(language.pick("Both tracks open", "雙線通車", "上下線とも通行可"))
            } else if (tracks.size == 2 && usable.size == 1) {
                parts.add(language.pick("One track remains open", "僅剩一線通車", "片線のみ通行可"))
            } else if (usable.size == 1) {
                parts.add(language.pick("Single track", "單線", "単線"))
            }
            parts.add(language.pick("Regional sight limit $sight km/h", "區域目視限速 $sight km/h", "この地域の見通し運転の上限 $sight km/h"))
            val percent = Rules.SPEED_RESTRICTION_ONLY_PERMILLE * 100 / Rules.PERMILLE_DENOMINATOR
            val minutes = Rules.SHORT_REPAIR_MIN
            val batch = Rules.MAX_CONVOY_COUNT
            val first = activation.minutes
            return DegradedSignalSingleTrackAdvisor(
                title = language.pick(
                    "Single-track and degraded signalling advisor", "單線區間與號誌降級保安顧問", "単線区間と信号故障時の保安ガイド",
                ),
                section = parts.joinToString(" · "),
                current = current,
                comparisonTitle = language.pick(
                    "If signalling fails or the section closes", "號誌失效或封閉時的試算", "信号故障・線路閉鎖時の試算",
                ),
                comparisons = comparisons,
                token = language.pick(
                    "One token allows up to $batch trains in one direction. Reverse only after all trains clear and the token returns.",
                    "一區間一支路籤，同向最多連發 $batch 列。全數出清並交還路籤後才能換向。",
                    "通票は一区間に1つ。同じ方向に最大${batch}本まで続行できます。全列車が区間を出て通票を返却してから方向を切り替えます。",
                ),
                bus = language.pick(
                    "Plan buses on full closure, or below $percent% capacity if repairs exceed $minutes min and trains cannot turn back. First bus after $first min.",
                    "全線封閉，或運能低於 $percent%、搶修超過 $minutes 分鐘且無法折返時，建議接駁。首班巴士預計 $first 分鐘後發車。",
                    "全面運休時、または輸送力が$percent%未満で復旧に${minutes}分を超え、折り返せない場合はバス代行を推奨します。初便は${first}分後の見込みです。",
                ),
                edge = edge.id,
                sightKmh = sight,
                activationMin = first,
            )
        }
    }
}
