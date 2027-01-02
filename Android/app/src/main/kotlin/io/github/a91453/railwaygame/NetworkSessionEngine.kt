package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/*
 * Decision 2203 (Android 1:1 port of `Sources/GamePresentation/NetworkSession.swift`,
 * 1,801 lines, Swift 6.4.4): the network building tool's session rules — tap
 * anchor resolution, curve / vertical-profile / turnout edge planning, track
 * preview memoization and building, diamond crossing text, double-track &
 * scissors hooks, platform stretch / levelling / beside-distance / nearest-station
 * / station menu sorting / fitted-span notices, train platform ordering & compass
 * placement, track removal & blocking-platform messages, `NetworkProblem`,
 * `EdgePlan`, `NetworkOverlay` (`previewGlow` / `previewTracks`), `NetworkPreviewMemo`,
 * `TrackStructure.offered` & localized names, `TrackSectionKind.name`,
 * `TrackEdge.structureText`, `GameWorld.trackEdgeSummary`, `GameWorld.platformCarLength`,
 * and `MapScale.worldPoint` / `worldDistance`.
 *
 * All new types are nested inside [NetworkSessionEngine] to guarantee zero
 * top-level symbol collisions with existing engines or parallel branches. Reuses
 * existing GameCore & presentation ports (`GameWorldEngine`,
 * `GameWorldOperationsEngine`, `RailwayNetworkEngine`, `DisplayTextEngine`,
 * `TrackGeometry`, `TrackProfile`, `TrackProfileGrade`, `TrackProfileStructure`,
 * `TrackSectionKind`, `TrackSectionRules`, `TrackClearanceCurve`, `TrackPlatform`,
 * `TrackNodeID`, `TrackEdgeID`, `TrackTraversal`, `TrackEdgeDirection`,
 * `TrackSystem`, `TrackGauge`, `Train`, `TrainID`, `TrainLengthEngine`,
 * `TrainCorePosition`, `Station`, `StationID`, `StationDemand`,
 * `WorldCoordinate`, `CatalogPlanPoint`, `WorldCoordPlanVector`,
 * `CatalogWorldBounds`, `GameError`, `GameErrorOutcome`, `Money`,
 * `GameEconConstructionCosts`, `LandEngine`) without modifying any existing file.
 *
 * Pure JDK 17 deterministic (zero `BreakIterator`, zero `java.time`, zero `Locale`).
 * Swift remains the authoritative source; change iOS first (tests lock the Swift
 * source SHA-256).
 */

internal object NetworkSessionEngine {
    // region Constants

    /** Maximum distance from a new platform's middle to join a station by centre: 2,048 units / 32 m (`GameSession.platformStationReach`). */
    const val PLATFORM_STATION_REACH: Long = 2_048L

    /** Maximum distance beside an existing platform to join its station: 100 m (`GameSession.platformBesideReach`, decision 519). */
    const val PLATFORM_BESIDE_REACH: Long = 100L * WorldCoordinate.UNITS_PER_METRE

    /** Closest a new node may be to the other end: 22 m (`NetworkBuilding.minimumSpacing`). */
    const val MINIMUM_SPACING: Long = 22L * WorldCoordinate.UNITS_PER_METRE

    /** Reference length of the world for `MapScale`: 1,024 units / 16 m (`MapScale.referenceLength`). */
    const val MAP_SCALE_REFERENCE_LENGTH: Long = 1_024L

    /** High pricing balance used on preview copies so cash never stops pricing (`GameWorld.pricingBalance`). */
    val PRICING_BALANCE: Money = Money(1_000_000_000_000_000L)

    /** Structures in the order the network tool offers them (`TrackStructure.offered`, decision 124). */
    val OFFERED_STRUCTURES: List<TrackProfileStructure> = listOf(
        TrackProfileStructure.AUTOMATIC,
        TrackProfileStructure.SURFACE,
        TrackProfileStructure.ELEVATED,
        TrackProfileStructure.BRIDGE,
        TrackProfileStructure.TUNNEL,
    )

    // endregion

    // region Value types & enums

    /** Top-level tool selection relevant to `NetworkSession.swift`. */
    enum class Tool {
        SELECT,
        NETWORK,
        OTHER,
    }

    /** What a tap does with the network tool (`NetworkToolMode`). */
    enum class NetworkToolMode {
        BUILD,
        PLATFORM,
        REMOVE,
        PASSING_LOOP,
        DEPOT,
        CABLEWAY,
    }

    /** A place on an edge of the track network (`NetworkEdgePoint`). */
    data class NetworkEdgePoint(
        val edge: TrackEdgeID,
        val distance: Long,
    )

    /** One end of a stretch of track picked by the network tool (`NetworkAnchor`). */
    sealed interface NetworkAnchor {
        data class Node(val id: TrackNodeID) : NetworkAnchor
        data class Point(val point: CatalogPlanPoint) : NetworkAnchor
        data class Track(val point: NetworkEdgePoint) : NetworkAnchor

        /** Player-facing anchor description (`NetworkAnchor.text(in:)`). */
        fun text(language: DisplayTextEngine.DisplayLanguage): String = when (this) {
            is Node -> language.pick("the end of a track", "既有軌道的端點", "線路の端")
            is Point -> language.pick("a new point", "新的一點", "新しい地点")
            is Track -> {
                val edgeText = DisplayTextEngine.trackEdgeDisplayText(point.edge, language)
                val lowerEdge = with(DisplayTextEngine) { edgeText.lowercaseAscii() }
                language.pick(
                    "a turnout on $lowerEdge",
                    "$edgeText 上的新轉轍器",
                    "${edgeText}上の分岐器",
                )
            }
        }
    }

    /** Per-end vertical raise override in world units (`NetworkRaises`, decision 629). */
    data class NetworkRaises(
        val start: Long = 0L,
        val end: Long = 0L,
    )

    /** Side of the track for double-track / platform-track laying (`PlatformTrackSide`). */
    enum class PlatformTrackSide {
        LEFT,
        RIGHT,
    }

    /** Station track layout mode (`StationLayout`). */
    enum class StationLayout(val isLaidByLayout: Boolean) {
        SIDE(false),
        ISLAND(true),
        DOUBLE_ISLAND(true),
    }

    /** Compass heading for placing trains on a platform (`CompassHeading`). */
    enum class CompassHeading {
        NORTH,
        EAST,
        SOUTH,
        WEST,
    }

    /** Status banner message (`StatusMessage`). */
    data class StatusMessage(
        val kind: Kind,
        val text: String,
        val fundsNeeded: Money? = null,
    ) {
        enum class Kind { SUCCESS, FAILURE, INFO }
    }

    /** Menu item with stable ID and display title (`MenuChoice`). */
    data class MenuChoice<ID>(
        val id: ID,
        val title: String,
    )

    /** Why two ends and a curve make no edge (`NetworkBuilding.GeometryProblem`). */
    enum class GeometryProblem {
        SAME_SPOT,
        OUTSIDE_MAP,
        HEIGHT_GAP,
        TOO_BENT,
        ;

        fun text(language: DisplayTextEngine.DisplayLanguage): String = when (this) {
            SAME_SPOT -> language.pick(
                "The start and end are the same spot. Drag from here to another point.",
                "起點和終點在同一個位置。請從這裡拖到另一個點。",
                "始点と終点が同じ場所です。ここから別の地点へドラッグしてください。",
            )

            OUTSIDE_MAP -> language.pick(
                "The track would run off the map. Pick points farther from the edge.",
                "軌道會超出地圖。請選離邊緣遠一點的位置。",
                "線路が地図の外に出ます。端から離れた地点を選んでください。",
            )

            HEIGHT_GAP -> language.pick(
                "These two points are too far apart in height for one stretch. Pick points at more similar heights.",
                "這兩點的高度落差太大，一段軌道接不起來。請選高度比較接近的兩點。",
                "2地点の高低差が大きすぎて1区間ではつなげません。高さの近い地点を選んでください。",
            )

            TOO_BENT -> language.pick(
                "The track can't bend that tightly. Drag farther out, in the direction the track already runs.",
                "軌道在這裡彎不過去。請拖遠一點，朝軌道原本延伸的方向。",
                "線路をそこまで急に曲げられません。線路の向きに沿ってもっと遠くへドラッグしてください。",
            )
        }

        fun brief(language: DisplayTextEngine.DisplayLanguage): String = when (this) {
            SAME_SPOT -> language.pick("Start and end are the same spot", "起點和終點在同一處", "始点と終点が同じ")
            OUTSIDE_MAP -> language.pick("Runs off the map", "超出地圖", "地図の外に出る")
            HEIGHT_GAP -> language.pick("The ends' heights are too far apart", "兩端高度差太大", "両端の高低差が大きすぎる")
            TOO_BENT -> language.pick("Too tight a bend: drag farther", "彎不過去：拖遠一點", "カーブがきつい：もっと遠くへドラッグ")
        }
    }

    /** Why the network tool refuses a stretch before asking GameCore (`NetworkProblem`). */
    sealed interface NetworkProblem {
        data object MissingNode : NetworkProblem
        data object TooClose : NetworkProblem
        data object TooSharp : NetworkProblem
        data object SteepTurnout : NetworkProblem
        data object TurnoutOnVerticalCurve : NetworkProblem
        data class Geometry(val problem: GeometryProblem) : NetworkProblem

        fun text(language: DisplayTextEngine.DisplayLanguage): String = when (this) {
            is Geometry -> problem.text(language)
            MissingNode -> language.pick(
                "That end of the track is gone. Tap the track again.",
                "那個軌道端點已經不在了。請重新點選軌道。",
                "その線路の端はもうありません。もう一度線路をタップしてください。",
            )

            TooClose -> language.pick(
                "That point is too close to the other end: keep at least 22 m between them.",
                "該位置與另一端太近：兩者至少要相距 22 公尺。",
                "その地点はもう一方の端に近すぎます：22 m以上離してください。",
            )

            TooSharp -> language.pick(
                "That turns too sharply: from the track it continues, new track may turn at most 90° toward the other end.",
                "小於最小轉彎半徑：從相接的軌道朝另一端，新的軌道最多只能轉 90 度。",
                "曲がりが急すぎます：つながる線路から、新しい線路はもう一方の端へ最大90°まで曲がれます。",
            )

            SteepTurnout -> DisplayTextEngine.gameErrorPlayerMessage(GameError.TurnoutTooSteep, language)

            TurnoutOnVerticalCurve -> language.pick(
                "A turnout can't stand where the track's grade is changing, near this end of the slope. Pick a point farther along, or start from its end.",
                "軌道坡度正在變化的地方不能設轉轍器，這裡靠近坡道的端點。請選遠一點的位置，或從端點接出。",
                "勾配が変わる場所、この坂の端の近くには分岐器を置けません。もっと先の地点を選ぶか、坂の端から始めてください。",
            )
        }

        fun brief(language: DisplayTextEngine.DisplayLanguage): String = when (this) {
            is Geometry -> problem.brief(language)
            MissingNode -> language.pick("That end is gone: tap again", "端點不見了，重點一次", "端がなくなった：再タップ")
            TooClose -> language.pick("The ends are too close", "兩端太近", "両端が近すぎる")
            TooSharp -> language.pick("Turns too sharply", "轉太急", "曲がりが急すぎる")
            SteepTurnout -> trackBrief(GameError.TurnoutTooSteep, language) ?: text(language)
            TurnoutOnVerticalCurve -> language.pick(
                "Can't branch off where the slope changes",
                "坡度變化的地方不能分岔",
                "勾配の変わる所では分岐できない",
            )
        }
    }

    /** Curve speed band for preview marks (`TrackSpeedBand`, decision 826). */
    enum class TrackSpeedBand {
        REDUCED,
        SLOW,
    }

    /** Slow stretch of a previewed edge (`TrackPreviewMarks.Stretch`). */
    data class SlowStretch(
        val points: List<WorldCoordinate>,
        val speed: Long,
        val band: TrackSpeedBand,
    )

    /** Labelled tightest-curve / steepest-grade marks (`TrackPreviewMarks`). */
    data class PreviewMarks(
        val stretches: List<SlowStretch> = emptyList(),
        val tightest: NetworkOverlay.Mark? = null,
        val steepest: NetworkOverlay.Mark? = null,
    )

    /** Track & demolition cost breakdown (`NetworkCostParts`, decision 124). */
    data class NetworkCostParts(
        val track: Money,
        val demolition: Money,
    ) {
        val total: Money get() = Money(Math.addExact(track.amount, demolition.amount))
    }

    /** Building clearance rectangle (`PlanRect`). */
    data class PlanRect(
        val minX: Long,
        val minY: Long,
        val maxX: Long,
        val maxY: Long,
    )

    /** A stretch of track as a command value (`PlayerCommand.TrackStretch`). */
    data class TrackStretch(
        val start: NetworkAnchor,
        val end: NetworkAnchor,
        val from: WorldCoordinate,
        val to: WorldCoordinate,
        val curve: TrackClearanceCurve,
        val profile: TrackProfile,
        val structure: TrackProfileStructure,
        val ground: List<CatalogPlanPoint>,
        val mountain: Boolean = false,
        val system: TrackSystem? = null,
        val gauge: TrackGauge? = null,
    ) {
        val geometryPoints: List<WorldCoordinate>
            get() = TrackGeometry.of(from, to, curve, profile)?.points ?: listOf(from, to)

        /** Builds this stretch directly in [world] via [GameWorldOperationsEngine]. */
        fun build(world: GameWorldEngine.GameWorld): GameErrorOutcome<Pair<TrackEdgeID, TrackNodeID>> {
            val first = when (val n = resolveNode(start, from, world)) {
                is GameErrorOutcome.Done -> n.value
                is GameErrorOutcome.Refused -> return n
            }
            val last = when (val n = resolveNode(end, to, world)) {
                is GameErrorOutcome.Done -> n.value
                is GameErrorOutcome.Refused -> return n
            }
            return when (
                val edgeRes = GameWorldOperationsEngine.buildTrackEdge(
                    world = world,
                    from = first,
                    to = last,
                    curve = curve,
                    profile = profile,
                    structure = structure,
                    mountain = mountain,
                    system = system,
                    gauge = gauge,
                )
            ) {
                is GameErrorOutcome.Done -> GameErrorOutcome.Done(edgeRes.value to last)
                is GameErrorOutcome.Refused -> edgeRes
            }
        }

        private fun resolveNode(
            anchor: NetworkAnchor,
            position: WorldCoordinate,
            world: GameWorldEngine.GameWorld,
        ): GameErrorOutcome<TrackNodeID> = when (anchor) {
            is NetworkAnchor.Node -> GameErrorOutcome.Done(anchor.id)
            is NetworkAnchor.Point -> GameWorldOperationsEngine.buildTrackNode(world, position)
            is NetworkAnchor.Track -> {
                val now = if (world.network.edge(anchor.point.edge) != null) {
                    anchor.point
                } else {
                    trackEdgePointNear(world, position.plan, within = 16L)
                }
                if (now == null) {
                    GameErrorOutcome.Refused(GameError.UnknownTrackEdge(anchor.point.edge.number))
                } else {
                    GameWorldOperationsEngine.splitTrackEdge(world, now.edge, now.distance)
                }
            }
        }
    }

    /** One planned stretch of track before execution (`EdgePlan`). */
    data class EdgePlan(
        val start: NetworkAnchor,
        val end: NetworkAnchor,
        val from: WorldCoordinate,
        val to: WorldCoordinate,
        val curve: TrackClearanceCurve,
        val profile: TrackProfile,
        val geometry: TrackGeometry?,
        val joinsStart: Boolean,
        val joinsEnd: Boolean,
    ) {
        val length: Long get() = geometry?.length ?: 0L

        val surveyedPoints: List<CatalogPlanPoint>
            get() = geometry?.let(::surveyedPoints) ?: emptyList()

        fun stretch(
            structure: TrackProfileStructure,
            system: TrackSystem? = null,
            gauge: TrackGauge? = null,
        ): TrackStretch = TrackStretch(
            start = start,
            end = end,
            from = from,
            to = to,
            curve = curve,
            profile = profile,
            structure = structure,
            ground = listOf(from.plan, to.plan) + surveyedPoints,
            system = system,
            gauge = gauge,
        )

        fun build(
            world: GameWorldEngine.GameWorld,
            structure: TrackProfileStructure,
            system: TrackSystem? = null,
            gauge: TrackGauge? = null,
        ): GameErrorOutcome<Pair<TrackEdgeID, TrackNodeID>> =
            stretch(structure = structure, system = system, gauge = gauge).build(world)
    }

    /** Preview of the drafted track stretch (`NetworkPreview`). */
    data class NetworkPreview(
        val curve: TrackClearanceCurve,
        val profile: TrackProfile,
        val points: List<WorldCoordinate>,
        val length: Long,
        val startHeight: Long,
        val endHeight: Long,
        val joinsStart: Boolean,
        val joinsEnd: Boolean,
        val cost: Money?,
        val problem: String?,
        val problemBrief: String? = null,
        val cleared: List<PlanRect> = emptyList(),
        val costParts: NetworkCostParts? = null,
        val crossovers: List<List<WorldCoordinate>> = emptyList(),
        val crossoverNote: String? = null,
        val traced: Int? = null,
        val unbuilt: List<WorldCoordinate> = emptyList(),
        val existing: List<List<WorldCoordinate>> = emptyList(),
        val newPieces: List<List<WorldCoordinate>> = emptyList(),
        val refusal: GameError? = null,
        val marks: PreviewMarks? = null,
    ) {
        /**
         * First-stretch straight hint (`NetworkPreview.freeFirstHint(in:)`, decision 41).
         */
        fun freeFirstHint(language: DisplayTextEngine.DisplayLanguage): String? {
            if (problem != null || traced != null || joinsStart || joinsEnd || curve != TrackClearanceCurve.Straight) {
                return null
            }
            return language.pick(
                "The first stretch is straight. Lay the next one from its end and it bends along.",
                "第一段是直線；從它的尾端接著鋪，就會順著彎過去。",
                "最初の区間は直線です。その端から次を敷くと、なめらかに曲がります。",
            )
        }

        /**
         * Compact preview summary (`NetworkPreview.text(in:)`):
         * `"75 m · 0 m → 8 m · continues the track · NT$ 1,500"`.
         */
        fun text(
            language: DisplayTextEngine.DisplayLanguage,
            currency: DisplayTextEngine.DisplayCurrency = DisplayTextEngine.DisplayCurrency.TWD,
        ): String {
            val parts = ArrayList<String>(4)
            parts.add(DisplayTextEngine.lengthText(length, language))
            if (startHeight != endHeight) {
                val startStr = DisplayTextEngine.lengthText(startHeight, language)
                val endStr = DisplayTextEngine.lengthText(endHeight, language)
                parts.add("$startStr → $endStr")
            }
            when {
                joinsStart && joinsEnd -> parts.add(
                    language.pick("joins the track at both ends", "兩端都與軌道相接", "両端で線路に接続"),
                )

                joinsStart && !joinsEnd -> parts.add(
                    language.pick("continues the track", "延續既有軌道", "線路を延長"),
                )

                !joinsStart && joinsEnd -> parts.add(
                    language.pick("joins the track at its end", "終點與軌道相接", "終端で線路に接続"),
                )
            }
            if (cost != null) {
                parts.add(currency.moneyText(cost))
            }
            return parts.joinToString(" · ")
        }
    }

    /** A platform span along an edge. */
    data class PlatformStretch(
        val edge: TrackEdgeID,
        val start: Long,
        val end: Long,
    )

    /** Fitted platform span when an edge is shorter than requested (`networkPlatformFittedSpan`). */
    data class FittedSpan(
        val cars: Int,
        val length: Long,
    )

    /** Target station for a drafted platform addition (`PlayerCommand.PlatformStation`). */
    sealed interface PlatformStation {
        data class Existing(val id: StationID) : PlatformStation
        data class New(val name: String, val at: CatalogPlanPoint, val demand: StationDemand) : PlatformStation
    }

    /** Paired platform on an adjacent parallel track (`PlayerCommand.BesidePlatform`). */
    data class BesidePlatform(
        val edge: TrackEdgeID,
        val start: Long,
        val end: Long,
        val hasLevelling: Boolean = false,
    )

    /** Platform addition command payload (`PlayerCommand.PlatformAddition`). */
    data class PlatformAddition(
        val edge: TrackEdgeID,
        val start: Long,
        val end: Long,
        val station: PlatformStation,
        val hasLevelling: Boolean = false,
        val beside: BesidePlatform? = null,
        val crossovers: List<TrackStretch> = emptyList(),
    )

    /** Why `networkPlatformDraft` cannot build a platform (`PlatformRefusal`). */
    data class PlatformRefusal(val text: String)

    /** Planned platform draft (`networkPlatformDraft` success tuple). */
    data class PlatformDraft(
        val addition: PlatformAddition,
        val middle: CatalogPlanPoint,
        val chosen: Station?,
        val grade: Long?,
    )

    /** Double-track crossover planning outcome (`DoubleTrack.CrossoverOutcome`). */
    sealed interface CrossoverOutcome {
        data object None : CrossoverOutcome
        data class Added(val count: Int) : CrossoverOutcome
        data class Refused(val error: GameError) : CrossoverOutcome
    }

    /** Drafted track upgrade preview used by `networkOverlay` in `.select` tool. */
    data class TrackUpgradeDraft(
        val track: List<List<WorldCoordinate>>,
        val problem: String?,
    )

    /** Drafted depot yard preview used by `networkOverlay` and `networkDraftText`. */
    data class DepotPreview(
        val tracks: List<List<WorldCoordinate>>,
        val problem: String?,
    )

    /** Drafted passing loop preview used by `networkOverlay` and `networkDraftText`. */
    data class LoopPreview(
        val points: List<WorldCoordinate>,
        val problem: String?,
    )

    /**
     * What the map draws over the track network for the network tool (`NetworkOverlay`, Stage C1).
     */
    data class NetworkOverlay(
        var anchors: List<WorldCoordinate> = emptyList(),
        var preview: List<WorldCoordinate> = emptyList(),
        var crossing: List<WorldCoordinate> = emptyList(),
        var crossovers: List<List<WorldCoordinate>> = emptyList(),
        var previewIsBuildable: Boolean = false,
        var unbuilt: List<WorldCoordinate> = emptyList(),
        var existing: List<List<WorldCoordinate>> = emptyList(),
        var newPieces: List<List<WorldCoordinate>> = emptyList(),
        var traceable: List<List<WorldCoordinate>> = emptyList(),
        var tracedWay: List<WorldCoordinate> = emptyList(),
        var highlight: List<WorldCoordinate> = emptyList(),
        var highlightKind: Highlight = Highlight.REMOVAL,
        var besideHighlight: List<WorldCoordinate> = emptyList(),
        var cleared: List<PlanRect> = emptyList(),
        var slowStretches: List<SlowStretch> = emptyList(),
        var marks: List<Mark> = emptyList(),
        var guides: List<List<WorldCoordinate>> = emptyList(),
    ) {
        enum class Highlight { REMOVAL, PLATFORM }

        data class Mark(
            val position: WorldCoordinate,
            val kind: Kind,
            val text: String,
        ) {
            sealed interface Kind {
                data class Curve(val band: TrackSpeedBand?) : Kind
                data class Grade(val tooSteep: Boolean) : Kind
            }
        }

        /** Lines under the next stretch's soft glow (`NetworkOverlay.previewGlow`). */
        val previewGlow: List<List<WorldCoordinate>>
            get() {
                if (!previewIsBuildable) return emptyList()
                return (listOf(preview, crossing) + crossovers).filter { it.size > 1 }
            }

        /** Solid lines drawn over [previewGlow] (`NetworkOverlay.previewTracks`, decision 468). */
        val previewTracks: List<List<WorldCoordinate>>
            get() {
                if (!previewIsBuildable) return emptyList()
                val centre = if (existing.isEmpty()) listOf(preview) else newPieces
                return (centre + listOf(crossing) + crossovers).filter { it.size > 1 }
            }
    }

    /** Preview memoization key and entry (`NetworkPreviewMemo`). */
    data class NetworkPreviewMemo(
        val key: Key,
        val preview: Pair<NetworkPreview, List<WorldCoordinate>>?,
        val affordable: Boolean?,
    ) {
        data class Key(
            val start: NetworkAnchor,
            val end: NetworkAnchor,
            val structure: TrackProfileStructure,
            val system: TrackSystem,
            val gauge: TrackGauge?,
            val height: Long,
            val startRaise: Long,
            val endRaise: Long,
            val followsTrack: Boolean,
            val buildsScissors: Boolean,
            val easesGrade: Boolean,
            val buildsDouble: Boolean,
            val doubleChosen: Boolean,
            val doubleSide: PlatformTrackSide,
            val traces: Boolean,
            val commandRevision: Int,
        )
    }

    /** Memoization key for platform-beside & station-crossover queries (`PlatformBesideMemo`). */
    data class PlatformBesideMemoKey(
        val edge: TrackEdgeID,
        val start: Long,
        val end: Long,
        val commandRevision: Int,
    )

    // endregion

    // region Pure helpers, formatters, geometry, and GameWorld / MapScale rules

    /** Length in whole metres (`NetworkBuilding.lengthText(_:in:)`). */
    fun lengthText(units: Long, language: DisplayTextEngine.DisplayLanguage): String =
        DisplayTextEngine.lengthText(units, language)

    /** Localized structure name (`TrackStructure.name(in:)`). */
    fun structureName(structure: TrackProfileStructure, language: DisplayTextEngine.DisplayLanguage): String = when (structure) {
        TrackProfileStructure.SURFACE -> language.pick("Surface", "地面", "地平")
        TrackProfileStructure.ELEVATED -> language.pick("Elevated", "高架", "高架")
        TrackProfileStructure.BRIDGE -> language.pick("Bridge", "橋樑", "ブリッジ")
        TrackProfileStructure.TUNNEL -> language.pick("Tunnel", "隧道", "トンネル")
        TrackProfileStructure.AUTOMATIC -> language.pick("Automatic", "自動", "自動")
    }

    /** Localized section kind name (`TrackSectionKind.name(in:)`). */
    fun sectionKindName(kind: TrackSectionKind, language: DisplayTextEngine.DisplayLanguage): String = when (kind) {
        TrackSectionKind.SURFACE -> language.pick("surface", "地面", "地平")
        TrackSectionKind.EMBANKMENT -> language.pick("embankment", "路堤", "盛土")
        TrackSectionKind.CUTTING -> language.pick("cutting", "路塹", "切通し")
        TrackSectionKind.VIADUCT -> language.pick("viaduct", "高架", "高架")
        TrackSectionKind.BRIDGE -> language.pick("bridge", "橋", "橋")
        TrackSectionKind.TUNNEL -> language.pick("tunnel", "隧道", "トンネル")
    }

    /** Edge structure text, including stretch-by-stretch automatic spans (`TrackEdge.structureText(in:)`). */
    fun edgeStructureText(
        edge: RailwayNetworkEngine.TrackEdge,
        language: DisplayTextEngine.DisplayLanguage,
    ): String {
        if (edge.structure != TrackProfileStructure.AUTOMATIC) return structureName(edge.structure, language)
        val stretches = edge.sectionSpans.map { span ->
            "${sectionKindName(span.kind, language)} ${lengthText(span.end - span.start, language)}"
        }
        return language.pick(
            "Automatic: ${stretches.joinToString(", ")}",
            "自動：${stretches.joinToString("、")}",
            "自動：${stretches.joinToString(", ")}",
        )
    }

    /** Full track edge summary (`GameWorld.trackEdgeSummary(_:in:)`). */
    fun trackEdgeSummary(
        world: GameWorldEngine.GameWorld,
        id: TrackEdgeID,
        language: DisplayTextEngine.DisplayLanguage,
    ): String? {
        val edge = world.network.edge(id) ?: return null
        val geometry = world.network.geometry(of = id) ?: return null
        val parts = ArrayList<String>(5)
        parts.add(DisplayTextEngine.trackEdgeDisplayText(id, language))
        parts.add(lengthText(edge.length, language))
        parts.add(edgeStructureText(edge, language))
        val startText = lengthText(geometry.startHeight, language)
        if (geometry.startHeight == geometry.endHeight) {
            parts.add(startText)
        } else {
            val grade = geometry.steepestGrade
            val perMille = (abs(grade.rise) * 1_000L + grade.run / 2L) / grade.run
            val endText = lengthText(geometry.endHeight, language)
            parts.add(
                language.pick(
                    "$startText → $endText, ${perMille}‰ at its steepest",
                    "$startText → $endText，最陡 ${perMille}‰",
                    "$startText → $endText、最急${perMille}‰",
                ),
            )
        }
        val names = world.network.platformsOn(id).map { p ->
            GameWorldEngine.station(world, StationID(p.station))?.name ?: "#${p.station}"
        }
        if (names.isNotEmpty()) {
            parts.add(
                language.pick(
                    "platforms: ${names.joinToString(", ")}",
                    "月台：${names.joinToString("、")}",
                    "ホーム：${names.joinToString(", ")}",
                ),
            )
        }
        return parts.joinToString(" · ")
    }

    /** Platform car unit length (`GameWorld.platformCarLength`, decision 227). */
    fun platformCarLength(world: GameWorldEngine.GameWorld): Long =
        if (world.realCarLengths) TrainLengthEngine.REAL_STANDARD_CAR_LENGTH else TrainLengthEngine.CAR_LENGTH

    /** Two distances along an edge in whole metres `"15–79"` (`GameSession.metresSpanText(_:_:)`). */
    fun metresSpanText(start: Long, end: Long): String {
        val u = WorldCoordinate.UNITS_PER_METRE
        fun metres(units: Long): Long = (units + u / 2L) / u
        return "${metres(start)}–${metres(end)}"
    }

    /** Diamond crossing note (`GameSession.diamondText(_:in:)`, decision 887). */
    fun diamondText(count: Int, language: DisplayTextEngine.DisplayLanguage): String =
        if (count == 1) {
            language.pick(
                "Crosses a track on the flat: trains go straight across.",
                "與 1 條軌道平面交叉：列車只能直行通過。",
                "線路と平面交差します：列車は直進のみです。",
            )
        } else {
            language.pick(
                "Crosses $count tracks on the flat: trains go straight across.",
                "與 $count 條軌道平面交叉：列車只能直行通過。",
                "${count}本の線路と平面交差します：列車は直進のみです。",
            )
        }

    /** Double-track no-room refusal text (`GameSession.noParallelText(in:)`). */
    fun noParallelText(language: DisplayTextEngine.DisplayLanguage): String = language.pick(
        "There is no room for the second track 5 m beside this stretch. Try the other side, or turn double track off.",
        "這段旁邊 5 公尺放不下第二條軌道。請換另一側，或關掉複線。",
        "この区間の5 m横に2本目の線路を置く場所がありません。反対側を試すか、複線をオフにしてください。",
    )

    /** Double-track no-room pill brief (`GameSession.noParallelBrief(in:)`). */
    fun noParallelBrief(language: DisplayTextEngine.DisplayLanguage): String = language.pick(
        "No room for the second track",
        "旁邊放不下第二條軌道",
        "2本目の線路を置く余地がない",
    )

    /** Short-of-cash pill brief (`GameError.shortOfCashBrief(in:)`). */
    fun shortOfCashBrief(language: DisplayTextEngine.DisplayLanguage): String =
        language.pick("Not enough cash", "錢不夠", "現金不足")

    /** One-line pill brief for a [GameError] (`GameError.trackBrief(in:)`). */
    fun trackBrief(error: GameError, language: DisplayTextEngine.DisplayLanguage): String? = when (error) {
        GameError.TrackOverWater -> language.pick("Over water: bridge or tunnel", "要過水：用橋或走隧道", "水上：橋かトンネルで")
        GameError.TrackTooSteep -> language.pick("Too steep", "太陡了", "勾配が急すぎる")
        GameError.StructureTooHigh -> language.pick("Too high above the ground", "離地太高", "地面から高すぎる")
        GameError.InvalidTrackStructure -> language.pick("That structure can't go at this height", "這個高度不能用這種結構", "この高さではその構造にできない")
        is GameError.TrackConflict -> language.pick("Crosses a track: go over, under, or join it", "撞到別的軌道：跨過、鑽過或接上", "線路と交差：越える・くぐる・接続する")
        is GameError.TrackTooClose -> language.pick("Too close to the track beside it", "離旁邊的軌道太近", "隣の線路に近すぎる")
        GameError.TurnoutTooSteep -> language.pick("Too steep here to branch off", "這裡太陡，不能分岔", "急勾配で分岐できない")
        is GameError.MapTileNotOwned -> language.pick("This land isn't yours yet", "這塊地還沒買", "まだ自分の土地ではない")
        is GameError.InsufficientFunds -> shortOfCashBrief(language)
        GameError.InvalidTrackGeometry -> language.pick("Track can't go here", "這裡不能鋪", "ここには敷けない")
        GameError.GroundNotLoaded -> language.pick("Still reading the ground here", "這裡的地面還在讀", "地面データを読み込み中")
        is GameError.TrackReserved -> language.pick("A train is coming: wait for it", "有列車要過，等它通過", "列車が接近中：通過を待つ")
        is GameError.TrackEdgeHasPlatform -> language.pick("A platform is in the way", "這裡有月台", "ホームが邪魔")
        is GameError.BuildingOnTrack, is GameError.BuildingOnStation, is GameError.BuildingOverlaps ->
            language.pick("A building is in the way", "這裡有建物擋著", "建物が邪魔")

        is GameError.UnknownTrackNode -> NetworkProblem.MissingNode.brief(language)
        is GameError.UnknownTrackEdge -> language.pick("That track is gone", "這段軌道不見了", "その線路はもうない")
        else -> null
    }

    /** World plan point under screen coordinates (`MapScale.worldPoint(atX:y:referenceSize:)`). */
    fun worldPoint(x: Double, y: Double, referenceSize: Double): CatalogPlanPoint {
        require(referenceSize > 0.0) { "worldPoint(atX:y:referenceSize:) requires a positive size" }
        val scale = MAP_SCALE_REFERENCE_LENGTH.toDouble() / referenceSize
        return CatalogPlanPoint(
            x = DisplayTextEngine.swiftRoundedToLong(x * scale),
            y = DisplayTextEngine.swiftRoundedToLong(y * scale),
        )
    }

    /** Screen points converted to world units (`MapScale.worldDistance(_:referenceSize:)`). */
    fun worldDistance(points: Double, referenceSize: Double): Long {
        require(referenceSize > 0.0) { "worldDistance(_:referenceSize:) requires a positive size" }
        return DisplayTextEngine.swiftRoundedToLong(points * MAP_SCALE_REFERENCE_LENGTH.toDouble() / referenceSize)
    }

    /** Squared plan distance between two points (`GameSession.squaredDistance`). */
    fun squaredDistance(a: CatalogPlanPoint, b: CatalogPlanPoint): Long {
        val dx = a.x - b.x
        val dy = a.y - b.y
        return dx * dx + dy * dy
    }

    /** Whether [direction] turns at most 90° from [chord] (`NetworkBuilding.turnsAtMostRightAngle`). */
    fun turnsAtMostRightAngle(direction: WorldCoordPlanVector, toward: WorldCoordPlanVector): Boolean =
        direction.dx * toward.dx + direction.dy * toward.dy >= 0L

    private fun offsetPoint(point: CatalogPlanPoint, along: WorldCoordPlanVector, by: Double): CatalogPlanPoint {
        val dx = along.dx.toDouble()
        val dy = along.dy.toDouble()
        val scale = by / sqrt(dx * dx + dy * dy)
        return CatalogPlanPoint(
            x = point.x + DisplayTextEngine.swiftRoundedToLong(dx * scale),
            y = point.y + DisplayTextEngine.swiftRoundedToLong(dy * scale),
        )
    }

    /**
     * Builds the straight or cubic Bézier curve connecting [from] to [to] (`NetworkBuilding.curve`).
     */
    fun curve(
        from: CatalogPlanPoint,
        leavingStart: WorldCoordPlanVector?,
        to: CatalogPlanPoint,
        leavingEnd: WorldCoordPlanVector?,
    ): TrackClearanceCurve? {
        val chord = WorldCoordPlanVector(dx = to.x - from.x, dy = to.y - from.y)
        if (chord.dx == 0L && chord.dy == 0L) return null
        if (leavingStart != null && !turnsAtMostRightAngle(leavingStart, chord)) return null
        if (leavingEnd != null && !turnsAtMostRightAngle(leavingEnd, chord.reversed)) return null
        if (leavingStart == null && leavingEnd == null) return TrackClearanceCurve.Straight
        val third = sqrt(chord.dx.toDouble() * chord.dx.toDouble() + chord.dy.toDouble() * chord.dy.toDouble()) / 3.0
        return TrackClearanceCurve.Cubic(
            control1 = offsetPoint(from, leavingStart ?: chord, third),
            control2 = offsetPoint(to, leavingEnd ?: chord.reversed, third),
        )
    }

    /** Levels [point] to [other]'s height if within `TrackSectionRules.LEVEL` (`NetworkBuilding.levelled`). */
    fun levelled(point: WorldCoordinate, other: WorldCoordinate): WorldCoordinate {
        if (point.z == other.z || abs(point.z - other.z) > TrackSectionRules.LEVEL) return point
        return WorldCoordinate(x = point.x, y = point.y, z = other.z)
    }

    /** Ground survey midpoints along [geometry] (`NetworkBuilding.surveyedPoints(of:)`). */
    fun surveyedPoints(geometry: TrackGeometry): List<CatalogPlanPoint> {
        val priced = GameEconConstructionCosts.TRACK_PRICING_LENGTH
        val points = ArrayList<CatalogPlanPoint>()
        var start = 0L
        while (start < geometry.length) {
            val end = minOf(geometry.length, start + priced)
            points.add(geometry.location((start + end) / 2L).position.plan)
            start = end
        }
        return points
    }

    /** Identifies why `TrackGeometry.of` refused [from], [to], [curve] (`NetworkBuilding.geometryProblem`). */
    fun geometryProblem(
        from: WorldCoordinate,
        to: WorldCoordinate,
        curve: TrackClearanceCurve,
        bounds: CatalogWorldBounds,
    ): GeometryProblem {
        if (from.plan == to.plan) return GeometryProblem.SAME_SPOT
        val handles = when (curve) {
            TrackClearanceCurve.Straight -> emptyList()
            is TrackClearanceCurve.Cubic -> listOf(curve.control1, curve.control2)
        }
        val inside = from.isWithinLimits &&
            to.isWithinLimits &&
            WorldBoundsEngine.contains(bounds, from.plan) &&
            WorldBoundsEngine.contains(bounds, to.plan) &&
            handles.all { WorldBoundsEngine.contains(bounds, it) }
        if (!inside) return GeometryProblem.OUTSIDE_MAP
        val level = WorldCoordinate(x = to.x, y = to.y, z = from.z)
        return if (TrackGeometry.of(from, level, curve) != null) GeometryProblem.HEIGHT_GAP else GeometryProblem.TOO_BENT
    }

    /** Nearest track node within [within] units (`GameWorld.trackNode(near:within:)`). */
    fun trackNodeNear(
        world: GameWorldEngine.GameWorld,
        point: CatalogPlanPoint,
        within: Long,
    ): RailwayNetworkEngine.TrackNode? {
        var bestNode: RailwayNetworkEngine.TrackNode? = null
        var bestDist = 0L
        val limit = within * within
        for (node in world.network.nodes) {
            val dx = node.position.x - point.x
            val dy = node.position.y - point.y
            val squared = dx * dx + dy * dy
            if (squared <= limit && (bestNode == null || squared < bestDist)) {
                bestNode = node
                bestDist = squared
            }
        }
        return bestNode
    }

    /** Nearest point along any edge within [within] units (`GameWorld.trackEdgePoint(near:within:)`). */
    fun trackEdgePointNear(
        world: GameWorldEngine.GameWorld,
        point: CatalogPlanPoint,
        within: Long,
    ): NetworkEdgePoint? {
        val px = point.x.toDouble()
        val py = point.y.toDouble()
        val limit = within.toDouble() * within.toDouble()
        var bestPoint: NetworkEdgePoint? = null
        var bestDist = 0.0
        for (edge in world.network.edges) {
            val from = world.network.node(edge.from)?.position?.plan ?: continue
            val to = world.network.node(edge.to)?.position?.plan ?: continue
            var minX = minOf(from.x, to.x)
            var maxX = maxOf(from.x, to.x)
            var minY = minOf(from.y, to.y)
            var maxY = maxOf(from.y, to.y)
            if (edge.curve is TrackClearanceCurve.Cubic) {
                minX = minOf(minX, edge.curve.control1.x, edge.curve.control2.x)
                maxX = maxOf(maxX, edge.curve.control1.x, edge.curve.control2.x)
                minY = minOf(minY, edge.curve.control1.y, edge.curve.control2.y)
                maxY = maxOf(maxY, edge.curve.control1.y, edge.curve.control2.y)
            }
            val reach = within + 1L
            if (point.x < minX - reach || point.x > maxX + reach || point.y < minY - reach || point.y > maxY + reach) {
                continue
            }
            val geometry = world.network.geometry(of = edge.id) ?: continue
            for (index in 0 until geometry.points.size - 1) {
                val a = geometry.points[index]
                val b = geometry.points[index + 1]
                val ax = a.x.toDouble()
                val ay = a.y.toDouble()
                val dx = b.x.toDouble() - ax
                val dy = b.y.toDouble() - ay
                val span = dx * dx + dy * dy
                val t = if (span > 0.0) min(1.0, max(0.0, ((px - ax) * dx + (py - ay) * dy) / span)) else 0.0
                val ex = ax + t * dx - px
                val ey = ay + t * dy - py
                val squared = ex * ex + ey * ey
                if (squared <= limit && (bestPoint == null || squared < bestDist)) {
                    val start = geometry.distances[index]
                    val end = geometry.distances[index + 1]
                    val distance = start + DisplayTextEngine.swiftRoundedToLong((end - start).toDouble() * t)
                    bestPoint = NetworkEdgePoint(edge = edge.id, distance = distance)
                    bestDist = squared
                }
            }
        }
        return bestPoint
    }

    /** Opposite directions of edges ending at [nodeId] (`GameWorld.joiningDirections(at:)`). */
    fun joiningDirections(world: GameWorldEngine.GameWorld, nodeId: TrackNodeID): List<WorldCoordPlanVector> =
        world.network.node(nodeId)?.ends?.map { it.direction.reversed } ?: emptyList()

    /** Best joining direction at [nodeId] toward [target] within 90° (`GameWorld.joiningDirection(at:toward:)`). */
    fun joiningDirection(
        world: GameWorldEngine.GameWorld,
        nodeId: TrackNodeID,
        toward: CatalogPlanPoint,
    ): WorldCoordPlanVector? {
        val node = world.network.node(nodeId) ?: return null
        val chord = WorldCoordPlanVector(dx = toward.x - node.position.x, dy = toward.y - node.position.y)
        var bestDir: WorldCoordPlanVector? = null
        var bestCos = 0.0
        for (direction in joiningDirections(world, nodeId)) {
            if (!turnsAtMostRightAngle(direction, chord)) continue
            val dx = direction.dx.toDouble()
            val dy = direction.dy.toDouble()
            val cosine = (dx * chord.dx.toDouble() + dy * chord.dy.toDouble()) / sqrt(dx * dx + dy * dy)
            if (bestDir == null || cosine > bestCos) {
                bestDir = direction
                bestCos = cosine
            }
        }
        return bestDir
    }

    /** Best joining direction along an edge at [point] toward [target] within 90° (`GameWorld.joiningDirection(at:toward:)`). */
    fun joiningDirection(
        world: GameWorldEngine.GameWorld,
        point: NetworkEdgePoint,
        toward: CatalogPlanPoint,
    ): WorldCoordPlanVector? {
        val geometry = world.network.geometry(of = point.edge) ?: return null
        if (point.distance !in 0L..geometry.length) return null
        val location = geometry.location(point.distance)
        val chord = WorldCoordPlanVector(
            dx = toward.x - location.position.x,
            dy = toward.y - location.position.y,
        )
        val along = location.direction
        val forward = along.dx * chord.dx + along.dy * chord.dy >= 0L
        val direction = if (forward) along else along.reversed
        return if (turnsAtMostRightAngle(direction, chord)) direction else null
    }

    /** Position of [anchor] at [height] above ground (`GameWorld.position(of:height:)`). */
    fun anchorPosition(
        world: GameWorldEngine.GameWorld,
        anchor: NetworkAnchor,
        height: Long,
    ): WorldCoordinate? = when (anchor) {
        is NetworkAnchor.Node -> world.network.node(anchor.id)?.position
        is NetworkAnchor.Point -> WorldCoordinate(
            x = anchor.point.x,
            y = anchor.point.y,
            z = (GameWorldEngine.groundHeight(world, anchor.point) ?: 0L) + height,
        )

        is NetworkAnchor.Track -> {
            val geometry = world.network.geometry(of = anchor.point.edge)
            if (geometry != null && anchor.point.distance in 0L..geometry.length) {
                geometry.location(anchor.point.distance).position
            } else {
                null
            }
        }
    }

    /**
     * Plan distance from [point] beside the interior of [platform] (`GameSession.besideDistance(from:to:in:)`).
     * Returns `null` when the nearest projection falls on an endpoint or the edge is missing.
     */
    fun besideDistance(
        point: CatalogPlanPoint,
        platform: TrackPlatform,
        world: GameWorldEngine.GameWorld,
    ): Double? {
        val geometry = world.network.geometry(of = platform.edge) ?: return null
        val px = point.x.toDouble()
        val py = point.y.toDouble()
        var bestSquared: Double? = null
        var bestAlong = 0.0
        for (index in 0 until geometry.points.size - 1) {
            val from = geometry.distances[index]
            val to = geometry.distances[index + 1]
            if (to <= from || to < platform.start || from > platform.end) continue
            val a = geometry.points[index]
            val b = geometry.points[index + 1]
            val ax = a.x.toDouble()
            val ay = a.y.toDouble()
            val dx = b.x.toDouble() - ax
            val dy = b.y.toDouble() - ay
            val low = max(0.0, (platform.start - from).toDouble() / (to - from).toDouble())
            val high = min(1.0, (platform.end - from).toDouble() / (to - from).toDouble())
            val span = dx * dx + dy * dy
            val t = if (span > 0.0) min(high, max(low, ((px - ax) * dx + (py - ay) * dy) / span)) else low
            val ex = ax + t * dx - px
            val ey = ay + t * dy - py
            val squared = ex * ex + ey * ey
            if (bestSquared == null || squared < bestSquared) {
                bestSquared = squared
                bestAlong = from.toDouble() + t * (to - from).toDouble()
            }
        }
        val sq = bestSquared ?: return null
        if (bestAlong <= platform.start.toDouble() || bestAlong >= platform.end.toDouble()) return null
        return sqrt(sq)
    }

    /**
     * Platforms of [stationId] ordered for placing [train] (`GameSession.platforms(for:at:in:)`):
     * those at least as long as [train] in track order, then shorter ones longest first.
     */
    fun platformsForTrain(
        train: Train,
        stationId: StationID,
        world: GameWorldEngine.GameWorld,
    ): List<TrackPlatform> {
        val platforms = GameWorldEngine.trackPlatforms(world, stationId)
        val longEnough = platforms.filter { it.length >= train.length }
        val shorter = platforms.filter { it.length < train.length }.sortedByDescending { it.length }
        return longEnough + shorter
    }

    /**
     * Places [trainId] on the first platform of [stationId] that GameCore accepts
     * (`GameSession.place(_:atPlatformOf:heading:in:)`).
     */
    fun placeTrainAtStation(
        trainId: TrainID,
        stationId: StationID,
        heading: CompassHeading,
        world: GameWorldEngine.GameWorld,
    ): GameErrorOutcome<Pair<TrackEdgeID, Boolean>> {
        val train = GameWorldEngine.train(world, trainId)
            ?: return GameErrorOutcome.Refused(GameError.UnknownTrain(trainId.rawValue))
        var refusal: GameError? = null
        for (platform in platformsForTrain(train, stationId, world)) {
            if (world.network.edge(platform.edge) == null || world.network.geometry(of = platform.edge) == null) {
                continue
            }
            when (val res = placeTrainOnPlatform(trainId, platform, heading, world)) {
                is GameErrorOutcome.Done -> return res
                is GameErrorOutcome.Refused -> if (refusal == null) refusal = res.error
            }
        }
        return GameErrorOutcome.Refused(refusal ?: GameError.UnknownStation(stationId.rawValue))
    }

    /**
     * Places [trainId] on [platform] facing [heading], atomically (`GameSession.place(_:on:heading:in:)`).
     */
    fun placeTrainOnPlatform(
        trainId: TrainID,
        platform: TrackPlatform,
        heading: CompassHeading,
        world: GameWorldEngine.GameWorld,
    ): GameErrorOutcome<Pair<TrackEdgeID, Boolean>> {
        if (GameWorldEngine.train(world, trainId) == null) {
            return GameErrorOutcome.Refused(GameError.UnknownTrain(trainId.rawValue))
        }
        val stationId = StationID(platform.station)
        val hasPlatform = GameWorldEngine.trackPlatforms(world, stationId).contains(platform)
        val edge = world.network.edge(platform.edge)
        val geometry = world.network.geometry(of = platform.edge)
        if (!hasPlatform || edge == null || geometry == null) {
            return GameErrorOutcome.Refused(GameError.UnknownStation(platform.station))
        }
        val way = geometry.location((platform.start + platform.end) / 2L).direction
        val forward = when (heading) {
            CompassHeading.NORTH -> way.dy <= 0L
            CompassHeading.EAST -> way.dx >= 0L
            CompassHeading.SOUTH -> way.dy >= 0L
            CompassHeading.WEST -> way.dx <= 0L
        }
        val traversal = TrackTraversal(
            edge = platform.edge,
            direction = if (forward) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD,
        )
        val offset = if (forward) platform.end else edge.length - platform.start
        val draft = world.deepCopy()
        when (val r = GameWorldOperationsEngine.placeTrain(draft, trainId, TrainCorePosition(traversal, offset))) {
            is GameErrorOutcome.Refused -> return r
            is GameErrorOutcome.Done -> Unit
        }
        if (offset < edge.length) {
            when (val r = GameWorldOperationsEngine.setTrainContinuation(draft, trainId, emptyList(), offset)) {
                is GameErrorOutcome.Refused -> return r
                is GameErrorOutcome.Done -> Unit
            }
        }
        when (val r = GameWorldOperationsEngine.useTrainPerformanceForMovement(draft, trainId)) {
            is GameErrorOutcome.Refused -> return r
            is GameErrorOutcome.Done -> Unit
        }
        world.assignFrom(draft)
        return GameErrorOutcome.Done(platform.edge to forward)
    }

    // endregion

    // region Cross-file session hooks

    /** Optional cross-file collaborator hooks for [NetworkSession]. */
    data class SessionHooks(
        val canTraceRealRailway: Boolean = false,
        val tracedPoint: (CatalogPlanPoint, Long) -> CatalogPlanPoint? = { _, _ -> null },
        val tracePreview: (NetworkAnchor, NetworkAnchor) -> Pair<NetworkPreview, List<WorldCoordinate>>? = { _, _ -> null },
        val buildTracedTrack: (NetworkAnchor, NetworkAnchor) -> Boolean = { _, _ -> false },
        val scissorsPlanExists: () -> Boolean = { false },
        val scissorsPreview: () -> Pair<NetworkPreview, List<WorldCoordinate>>? = { null },
        val buildNetworkScissors: () -> Unit = {},
        val doublePlans: (EdgePlan, GameWorldEngine.GameWorld) -> Pair<EdgePlan, EdgePlan?> = { p, _ -> p to null },
        val doubleTrackCrossovers: (
            EdgePlan,
            EdgePlan,
            TrackEdgeID,
            TrackEdgeID,
            GameWorldEngine.GameWorld,
            GameWorldEngine.GameWorld,
        ) -> Pair<List<TrackStretch>, CrossoverOutcome> = { _, _, _, _, _, _ -> emptyList<TrackStretch>() to CrossoverOutcome.None },
        val crossoverText: (CrossoverOutcome, DisplayTextEngine.DisplayLanguage) -> String = { _, _ -> "" },
        val levelCrossingProblem: (TrackEdgeID, TrackSystem, GameWorldEngine.GameWorld) -> Pair<String, String>? = { _, _, _ -> null },
        val diamondChain: (TrackStretch, GameWorldEngine.GameWorld) -> Pair<List<TrackStretch>, List<TrackNodeID>>? = { _, _ -> null },
        val platformGrade: (PlatformStretch) -> Long? = { null },
        val platformLevellingProblem: (PlatformStretch) -> String? = { null },
        val besidePlatformStretch: (PlatformStretch) -> PlatformStretch? = { null },
        val besidePlatform: (PlatformStretch) -> BesidePlatform? = { null },
        val stationCrossovers: (PlatformStretch, GameWorldEngine.GameWorld) -> List<TrackStretch> = { _, _ -> emptyList() },
        /** How many ends of a platform's stretch the crossovers lie past: one each way counts once (decision 2574). */
        val stationCrossoverEnds: (List<TrackStretch>, PlatformStretch) -> Int = { crossovers, _ -> crossovers.size },
        val stationCrossoverText: (Int, Boolean, DisplayTextEngine.DisplayLanguage) -> String = { _, _, _ -> "" },
        val besidePlatformText: (Boolean, DisplayTextEngine.DisplayLanguage) -> String = { _, _ -> "" },
        val stationLayoutText: (StationLayout, DisplayTextEngine.DisplayLanguage) -> String = { _, _ -> "" },
        val newStationDemand: (CatalogPlanPoint, GameWorldEngine.GameWorld) -> StationDemand = { _, _ ->
            StationDemand(kind = SubsidiaryDemandKind.RESIDENTIAL, dailyTrips = 200L)
        },
        val suggestStationName: (CatalogPlanPoint) -> Unit = {},
        val suggestPlatformCars: () -> Unit = {},
        val placementPlatformToUse: (Train, Station) -> TrackPlatform? = { _, _ -> null },
        val isOutsideConnection: (StationID, GameWorldEngine.GameWorld) -> Boolean = { _, _ -> false },
        val outsideConnectionText: (DisplayTextEngine.DisplayLanguage) -> String = { "" },
        val catchmentText: (CityLandTotals, DisplayTextEngine.DisplayLanguage) -> String = { _, _ -> "" },
        val groundElevationMetres: (CatalogPlanPoint) -> Int? = { null },
        val realTrackSectionText: (NetworkAnchor, NetworkAnchor) -> String? = { _, _ -> null },
        val networkDepotPreview: () -> DepotPreview? = { null },
        val networkLoopPreview: () -> LoopPreview? = { null },
        val cablewayDraftText: () -> String = { "" },
        val tapCableway: (CatalogPlanPoint) -> Unit = {},
        val trackUpgradePreview: () -> TrackUpgradeDraft? = { null },
        val traceableRealLines: () -> List<List<WorldCoordinate>> = { emptyList() },
        val networkTracedWay: () -> List<WorldCoordinate> = { emptyList() },
        val networkDragGuideLines: () -> List<List<CatalogPlanPoint>>? = { null },
        val tutorialBuildsAStation: () -> Boolean = { false },
        val computePreviewMarks: (NetworkPreview, Boolean) -> PreviewMarks? = { _, _ -> null },
        val onSound: (String) -> Unit = {},
    )

    // endregion

    // region NetworkSession stateful controller

    /**
     * Stateful controller for the network building tool (`extension GameSession` in `NetworkSession.swift`).
     */
    class NetworkSession(
        val world: GameWorldEngine.GameWorld,
        var language: DisplayTextEngine.DisplayLanguage = DisplayTextEngine.DisplayLanguage.ENGLISH,
        var currency: DisplayTextEngine.DisplayCurrency = DisplayTextEngine.DisplayCurrency.TWD,
        var hooks: SessionHooks = SessionHooks(),
    ) {
        var tool: Tool = Tool.NETWORK
        var networkMode: NetworkToolMode = NetworkToolMode.BUILD
            private set
        var networkStart: NetworkAnchor? = null
        var networkEnd: NetworkAnchor? = null
        var networkEdgePoint: NetworkEdgePoint? = null
        var networkDepotEnd: TrackNodeID? = null
        var networkSnapsToTrack: Boolean = true
        var networkStructure: TrackProfileStructure = TrackProfileStructure.AUTOMATIC
        var networkSystem: TrackSystem = TrackSystem.CONVENTIONAL
        var networkGauge: TrackGauge? = null
        var networkHeight: Long = 0L
        var networkStartRaise: Long = 0L
        var networkEndRaise: Long = 0L
        var networkFollowsTrack: Boolean = true
        var networkBuildsScissors: Boolean = false
        var networkEasesGrade: Boolean = false
        var networkBuildsDouble: Boolean = false
        var networkDoubleChosen: Boolean = false
        var networkDoubleSide: PlatformTrackSide = PlatformTrackSide.LEFT
        var tracesRealRailway: Boolean = false
        var commandRevision: Int = 0
        var platformCars: Int = 4
        var platformStationID: StationID? = null
        var stationName: String = "Station 1"
        var automaticStationName: String = "Station 1"
        var networkStationLayout: StationLayout = StationLayout.SIDE
        var placementHeading: CompassHeading = CompassHeading.EAST
        var networkDepotSidings: Int = 3
        var passingLoopLength: Long = 6_144L
        var networkDragFinger: CatalogPlanPoint? = null
        var message: StatusMessage? = null

        var buildPreviewsWorkedOut: Int = 0
            private set
        var trackSearchesWorkedOut: Int = 0
            private set

        private var networkPreviewMemo: NetworkPreviewMemo? = null
        private var platformBesideMemo: Pair<PlatformBesideMemoKey, PlatformStretch?>? = null
        private var stationCrossoverMemo: Pair<PlatformBesideMemoKey, List<TrackStretch>>? = null

        private fun affords(cost: Money?): Boolean? =
            cost?.let { world.economy.unlimitedFunds || world.economy.balance >= it }

        private fun shortfallText(cost: Money): String? {
            if (world.economy.unlimitedFunds || world.economy.balance >= cost) return null
            return DisplayTextEngine.insufficientFundsText(
                required = cost,
                available = world.economy.balance,
                doing = null,
                language = language,
                currency = currency,
            )
        }

        private fun planPointOf(anchor: NetworkAnchor): CatalogPlanPoint? = when (anchor) {
            is NetworkAnchor.Node -> world.network.node(anchor.id)?.position?.plan
            is NetworkAnchor.Point -> anchor.point
            is NetworkAnchor.Track -> anchorPosition(world, anchor, height = 0L)?.plan
        }

        private fun pricingCopy(source: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld =
            source.deepCopy().also { it.economy = it.economy.copy(balance = PRICING_BALANCE, unlimitedFunds = false) }

        // MARK: Mode and taps

        fun setNetworkMode(mode: NetworkToolMode) {
            if (mode == networkMode) return
            networkMode = mode
            clearNetworkDraft()
        }

        fun clearNetworkDraft() {
            networkStart = null
            networkEnd = null
            networkEdgePoint = null
            networkDepotEnd = null
            message = null
        }

        fun tapNetwork(point: CatalogPlanPoint, reach: Long) {
            if (!WorldBoundsEngine.contains(world.bounds, point)) return
            message = null
            when (networkMode) {
                NetworkToolMode.BUILD -> {
                    val anchor = networkAnchor(point, reach)
                    when {
                        networkStart == null -> networkStart = anchor
                        anchor == networkStart -> {
                            networkStart = null
                            networkEnd = null
                        }

                        else -> networkEnd = anchor
                    }
                }

                NetworkToolMode.PLATFORM -> pickPlatformPlace(trackEdgePointNear(world, point, reach))
                NetworkToolMode.REMOVE, NetworkToolMode.PASSING_LOOP ->
                    networkEdgePoint = trackEdgePointNear(world, point, reach)

                NetworkToolMode.DEPOT -> {
                    val limit = reach * reach
                    var bestNode: RailwayNetworkEngine.TrackNode? = null
                    var bestDist = 0L
                    for (node in world.network.nodes) {
                        if (node.ends.size != 1) continue
                        val d = squaredDistance(node.position.plan, point)
                        if (d <= limit) {
                            if (bestNode == null ||
                                d < bestDist ||
                                (d == bestDist && node.id.number < bestNode.id.number)
                            ) {
                                bestNode = node
                                bestDist = d
                            }
                        }
                    }
                    networkDepotEnd = bestNode?.id
                    if (networkDepotEnd == null) {
                        message = StatusMessage(
                            kind = StatusMessage.Kind.FAILURE,
                            text = language.pick(
                                "Tap the end of a track: the sidings run on from it.",
                                "請點選軌道的盡頭：停車線從那裡接著鋪出去。",
                                "線路の端をタップしてください：そこから留置線を延ばします。",
                            ),
                        )
                    }
                }

                NetworkToolMode.CABLEWAY -> hooks.tapCableway(point)
            }
        }

        fun pickPlatformPlace(place: NetworkEdgePoint?, named: String? = null) {
            networkEdgePoint = place
            platformStationID = place?.let { nearestStation(it) }
            val stretch = networkPlatformStretch
            if (platformStationID == null && stretch != null) {
                val geometry = world.network.geometry(of = stretch.edge)
                if (geometry != null) {
                    val mid = geometry.location((stretch.start + stretch.end) / 2L).position.plan
                    if (named != null) {
                        stationName = named
                        automaticStationName = named
                    } else {
                        hooks.suggestStationName(mid)
                    }
                }
            }
            hooks.suggestPlatformCars()
        }

        fun networkAnchor(point: CatalogPlanPoint, reach: Long): NetworkAnchor {
            val free = NetworkAnchor.Point(hooks.tracedPoint(point, reach) ?: point)
            if (!networkSnapsToTrack) return free
            trackNodeNear(world, point, reach)?.let { return NetworkAnchor.Node(it.id) }
            trackEdgePointNear(world, point, reach)?.let { return trackAnchor(it) }
            return free
        }

        private fun trackAnchor(point: NetworkEdgePoint): NetworkAnchor {
            val edge = world.network.edge(point.edge) ?: return NetworkAnchor.Track(point)
            if (point.distance < MINIMUM_SPACING) return NetworkAnchor.Node(edge.from)
            if (edge.length - point.distance < MINIMUM_SPACING) return NetworkAnchor.Node(edge.to)
            return NetworkAnchor.Track(point)
        }

        // MARK: Preview & Building

        val networkPreview: NetworkPreview?
            get() = networkDraftPreview?.first

        val networkDraftPreview: Pair<NetworkPreview, List<WorldCoordinate>>?
            get() {
                if (networkMode != NetworkToolMode.BUILD) return null
                val start = networkStart ?: return null
                val end = networkEnd ?: return null
                val key = NetworkPreviewMemo.Key(
                    start = start,
                    end = end,
                    structure = networkStructure,
                    system = networkSystem,
                    gauge = networkGauge,
                    height = networkHeight,
                    startRaise = networkStartRaise,
                    endRaise = networkEndRaise,
                    followsTrack = networkFollowsTrack,
                    buildsScissors = networkBuildsScissors,
                    easesGrade = networkEasesGrade,
                    buildsDouble = networkBuildsDouble,
                    doubleChosen = networkDoubleChosen,
                    doubleSide = networkDoubleSide,
                    traces = tracesRealRailway,
                    commandRevision = commandRevision,
                )
                val memo = networkPreviewMemo
                if (memo != null && memo.key == key && memo.affordable == affords(memo.preview?.first?.cost)) {
                    return memo.preview
                }
                return workOutNetworkDraftPreview(start, end, key)
            }

        private fun workOutNetworkDraftPreview(
            start: NetworkAnchor,
            end: NetworkAnchor,
            key: NetworkPreviewMemo.Key,
        ): Pair<NetworkPreview, List<WorldCoordinate>>? {
            var found = hooks.scissorsPreview()
                ?: hooks.tracePreview(start, end)
                ?: preview(start, end)
            if (found != null) {
                val marks = hooks.computePreviewMarks(found.first, world.curveSpeedLimits)
                if (marks != null) {
                    found = found.first.copy(marks = marks) to found.second
                }
            }
            networkPreviewMemo = NetworkPreviewMemo(
                key = key,
                preview = found,
                affordable = affords(found?.first?.cost),
            )
            buildPreviewsWorkedOut += 1
            return found
        }

        fun endPositions(
            start: NetworkAnchor,
            end: NetworkAnchor,
            inWorld: GameWorldEngine.GameWorld = world,
            raises: NetworkRaises? = null,
        ): Pair<WorldCoordinate, WorldCoordinate>? {
            var from = anchorPosition(inWorld, start, networkHeight) ?: return null
            var to = anchorPosition(inWorld, end, networkHeight) ?: return null
            if (inWorld.ground.isMapped) {
                if (end is NetworkAnchor.Point) {
                    to = levelled(to, from)
                } else if (start is NetworkAnchor.Point) {
                    from = levelled(from, to)
                }
            }
            val r = raises ?: NetworkRaises(start = networkStartRaise, end = networkEndRaise)
            if (start is NetworkAnchor.Point && r.start != 0L) {
                from = WorldCoordinate(from.x, from.y, from.z + r.start)
            }
            if (end is NetworkAnchor.Point && r.end != 0L) {
                to = WorldCoordinate(to.x, to.y, to.z + r.end)
            }
            return from to to
        }

        fun edgePlan(
            start: NetworkAnchor,
            end: NetworkAnchor,
            inWorld: GameWorldEngine.GameWorld = world,
            raises: NetworkRaises? = null,
        ): Result<EdgePlan> {
            val ends = endPositions(start, end, inWorld, raises)
                ?: return Result.failure(NetworkProblemException(NetworkProblem.MissingNode))
            val (from, to) = ends
            for (anchor in listOf(start, end)) {
                if (anchor is NetworkAnchor.Track) {
                    val edge = inWorld.network.edge(anchor.point.edge)
                    val geom = inWorld.network.geometry(of = anchor.point.edge)
                    if (edge != null && geom != null) {
                        if (!geom.steepestGrade.isNoSteeper(TrackProfile.MAXIMUM_TURNOUT_GRADE)) {
                            return Result.failure(NetworkProblemException(NetworkProblem.SteepTurnout))
                        }
                        if (anchor.point.distance < edge.profile.startTransition ||
                            anchor.point.distance > geom.length - edge.profile.endTransition
                        ) {
                            return Result.failure(NetworkProblemException(NetworkProblem.TurnoutOnVerticalCurve))
                        }
                    }
                }
            }
            if (start !is NetworkAnchor.Node || end !is NetworkAnchor.Node) {
                val dx = to.x - from.x
                val dy = to.y - from.y
                if (dx * dx + dy * dy < MINIMUM_SPACING * MINIMUM_SPACING) {
                    return Result.failure(NetworkProblemException(NetworkProblem.TooClose))
                }
            }
            var startTangent: WorldCoordPlanVector? = null
            var endTangent: WorldCoordPlanVector? = null
            if (networkFollowsTrack) {
                if (start is NetworkAnchor.Node && joiningDirections(inWorld, start.id).isNotEmpty()) {
                    startTangent = joiningDirection(inWorld, start.id, to.plan)
                        ?: return Result.failure(NetworkProblemException(NetworkProblem.TooSharp))
                }
                if (start is NetworkAnchor.Track) {
                    startTangent = joiningDirection(inWorld, start.point, to.plan)
                        ?: return Result.failure(NetworkProblemException(NetworkProblem.TooSharp))
                }
                if (end is NetworkAnchor.Node && joiningDirections(inWorld, end.id).isNotEmpty()) {
                    endTangent = joiningDirection(inWorld, end.id, from.plan)
                        ?: return Result.failure(NetworkProblemException(NetworkProblem.TooSharp))
                }
                if (end is NetworkAnchor.Track) {
                    endTangent = joiningDirection(inWorld, end.point, from.plan)
                        ?: return Result.failure(NetworkProblemException(NetworkProblem.TooSharp))
                }
            }
            val foundCurve = curve(from.plan, startTangent, to.plan, endTangent)
                ?: return Result.failure(NetworkProblemException(NetworkProblem.TooSharp))
            var profile = TrackProfile.UNIFORM
            var geometry = TrackGeometry.of(from, to, foundCurve)
                ?: return Result.failure(
                    NetworkProblemException(
                        NetworkProblem.Geometry(geometryProblem(from, to, foundCurve, inWorld.bounds)),
                    ),
                )
            if (networkEasesGrade && from.z != to.z) {
                val eased = TrackProfile(startTransition = geometry.length / 4L, endTransition = geometry.length / 4L)
                val easedGeom = TrackGeometry.of(from, to, foundCurve, eased)
                if (easedGeom != null && easedGeom.steepestGrade.isNoSteeper(TrackProfile.MAXIMUM_GRADE)) {
                    profile = eased
                    geometry = easedGeom
                }
            }
            return Result.success(
                EdgePlan(
                    start = start,
                    end = end,
                    from = from,
                    to = to,
                    curve = foundCurve,
                    profile = profile,
                    geometry = geometry,
                    joinsStart = startTangent != null,
                    joinsEnd = endTangent != null,
                ),
            )
        }

        fun stretchProblemText(problem: NetworkProblem, start: NetworkAnchor, end: NetworkAnchor): String {
            val text = problem.text(language)
            if (problem !is NetworkProblem.Geometry || !hooks.canTraceRealRailway) return text
            val nearReal = listOf(start, end).any { anchor ->
                planPointOf(anchor)?.let { hooks.tracedPoint(it, 0L) } != null
            }
            if (!nearReal) return text
            return text + language.pick(
                " To lay a whole line yourself, start a new game on a Blank Map.",
                "想自己鋪整條線，可以開新局選「空白地圖」。",
                "路線全体を自分で敷くには、白紙の地図でニューゲームを始めてください。",
            )
        }

        fun preview(
            start: NetworkAnchor,
            end: NetworkAnchor,
            raises: NetworkRaises? = null,
            structure: TrackProfileStructure? = null,
        ): Pair<NetworkPreview, List<WorldCoordinate>>? {
            val chosenStructure = structure ?: networkStructure
            val draft0 = world.deepCopy()
            val planResult = edgePlan(start, end, draft0, raises)
            var plan = planResult.getOrNull()
            if (plan == null) {
                val problem = (planResult.exceptionOrNull() as NetworkProblemException).problem
                val ends = endPositions(start, end, draft0, raises) ?: return null
                val (from, to) = ends
                val dx = (to.x - from.x).toDouble()
                val dy = (to.y - from.y).toDouble()
                return NetworkPreview(
                    curve = TrackClearanceCurve.Straight,
                    profile = TrackProfile.UNIFORM,
                    points = listOf(from, to),
                    length = DisplayTextEngine.swiftRoundedToLong(sqrt(dx * dx + dy * dy)),
                    startHeight = from.z,
                    endHeight = to.z,
                    joinsStart = false,
                    joinsEnd = false,
                    cost = null,
                    problem = stretchProblemText(problem, start, end),
                    problemBrief = problem.brief(language),
                ) to emptyList()
            }
            var parallel: EdgePlan? = null
            if (networkBuildsDouble) {
                val pair = hooks.doublePlans(plan, draft0)
                plan = pair.first
                parallel = pair.second
            }
            val draft = pricingCopy(draft0)
            val unbuilt = draft.deepCopy()
            var cost: Money? = null
            var problemText: String? = null
            var briefText: String? = null
            var refusal: GameError? = null
            var crossovers: List<List<WorldCoordinate>> = emptyList()
            var crossoverOutcome: CrossoverOutcome = CrossoverOutcome.None

            val buildOutcome: GameError? = run {
                val built = when (val r = plan.build(draft, chosenStructure, networkSystem, networkGauge)) {
                    is GameErrorOutcome.Done -> r.value
                    is GameErrorOutcome.Refused -> return@run r.error
                }
                if (networkBuildsDouble) {
                    val p = parallel ?: return@run GameError.InvalidTrackGeometry
                    val besideGauge = networkGauge ?: draft.network.edge(built.first)
                        ?.takeIf { !it.system.isGuideway }?.gauge
                    val beside = when (val r = p.build(draft, chosenStructure, networkSystem, besideGauge)) {
                        is GameErrorOutcome.Done -> r.value
                        is GameErrorOutcome.Refused -> return@run r.error
                    }
                    val (stretches, outcome) = hooks.doubleTrackCrossovers(plan, p, built.first, beside.first, unbuilt, draft)
                    crossovers = stretches.map { it.geometryPoints }
                    crossoverOutcome = outcome
                    if (outcome is CrossoverOutcome.Refused) return@run outcome.error
                }
                null
            }

            if (buildOutcome == null) {
                val total = Money(PRICING_BALANCE.amount - draft.economy.balance.amount)
                cost = total
                problemText = shortfallText(total)
                briefText = if (problemText == null) null else shortOfCashBrief(language)
            } else {
                if (buildOutcome is GameError.TrackConflict) {
                    val crossing = hooks.levelCrossingProblem(TrackEdgeID.edge(buildOutcome.edge), networkSystem, unbuilt)
                    if (crossing != null) {
                        return NetworkPreview(
                            curve = plan.curve,
                            profile = plan.profile,
                            points = plan.geometry?.points ?: listOf(plan.from, plan.to),
                            length = plan.length,
                            startHeight = plan.from.z,
                            endHeight = plan.to.z,
                            joinsStart = plan.joinsStart,
                            joinsEnd = plan.joinsEnd,
                            cost = null,
                            problem = crossing.first,
                            problemBrief = crossing.second,
                            refusal = buildOutcome,
                        ) to emptyList()
                    }
                    if (!networkBuildsDouble) {
                        val diamond = diamondPreview(plan, chosenStructure, unbuilt)
                        if (diamond != null) return diamond to emptyList()
                    }
                }
                refusal = buildOutcome
                val betweenTunnels = DisplayTextEngine.gameErrorIsBetweenTunnels(
                    error = buildOutcome,
                    geometry = plan.geometry,
                    structure = chosenStructure,
                    world = unbuilt,
                )
                problemText = if (networkBuildsDouble && parallel == null) {
                    noParallelText(language)
                } else {
                    DisplayTextEngine.gameErrorPlayerMessage(buildOutcome, language, betweenTunnels, currency)
                }
                briefText = if (networkBuildsDouble && parallel == null) {
                    noParallelBrief(language)
                } else {
                    trackBrief(buildOutcome, language)
                }
            }
            val besides = parallel?.let { it.geometry?.points ?: listOf(it.from, it.to) } ?: emptyList()
            val note = if (problemText == null && crossoverOutcome != CrossoverOutcome.None) {
                hooks.crossoverText(crossoverOutcome, language).dropWhile { it == ' ' }
            } else {
                null
            }
            return NetworkPreview(
                curve = plan.curve,
                profile = plan.profile,
                points = plan.geometry?.points ?: listOf(plan.from, plan.to),
                length = plan.length,
                startHeight = plan.from.z,
                endHeight = plan.to.z,
                joinsStart = plan.joinsStart,
                joinsEnd = plan.joinsEnd,
                cost = cost,
                problem = problemText,
                problemBrief = briefText,
                crossovers = crossovers,
                crossoverNote = note,
                refusal = refusal,
            ) to besides
        }

        fun diamondPreview(
            plan: EdgePlan,
            structure: TrackProfileStructure,
            unbuilt: GameWorldEngine.GameWorld,
        ): NetworkPreview? {
            val draft = unbuilt.deepCopy()
            val chain = hooks.diamondChain(plan.stretch(structure, networkSystem, networkGauge), draft) ?: return null
            val total = Money(PRICING_BALANCE.amount - draft.economy.balance.amount)
            val problem = shortfallText(total)
            return NetworkPreview(
                curve = plan.curve,
                profile = plan.profile,
                points = plan.geometry?.points ?: listOf(plan.from, plan.to),
                length = plan.length,
                startHeight = plan.from.z,
                endHeight = plan.to.z,
                joinsStart = plan.joinsStart,
                joinsEnd = plan.joinsEnd,
                cost = total,
                problem = problem,
                problemBrief = if (problem == null) null else shortOfCashBrief(language),
                crossoverNote = diamondText(chain.second.size, language),
            )
        }

        fun buildNetworkTrack() {
            if (hooks.scissorsPlanExists()) {
                hooks.buildNetworkScissors()
                return
            }
            val start = networkStart
            val end = networkEnd
            if (start != null && end != null && hooks.buildTracedTrack(start, end)) {
                return
            }
            if (start == null || end == null) {
                message = StatusMessage(
                    kind = StatusMessage.Kind.FAILURE,
                    text = language.pick(
                        "Tap where the track starts, then where it ends.",
                        "請先點軌道的起點，再點終點。",
                        "線路の始点をタップし、次に終点をタップしてください。",
                    ),
                )
                return
            }
            val planResult = edgePlan(start, end, world)
            val plan = planResult.getOrNull()
            if (plan == null) {
                val problem = (planResult.exceptionOrNull() as NetworkProblemException).problem
                message = StatusMessage(
                    kind = StatusMessage.Kind.FAILURE,
                    text = stretchProblemText(problem, start, end),
                )
                return
            }
            val beforeBalance = world.economy.balance.amount
            val beforeBuildings = world.placedBuildings.size
            val draft = world.deepCopy()
            when (val res = plan.build(draft, networkStructure, networkSystem, networkGauge)) {
                is GameErrorOutcome.Done -> {
                    val (edgeId, toNode) = res.value
                    world.assignFrom(draft)
                    commandRevision += 1
                    val cleared = maxOf(0, beforeBuildings - world.placedBuildings.size)
                    val cost = Money(beforeBalance - world.economy.balance.amount)
                    val length = lengthText(plan.length, language)
                    val structure = world.network.edge(edgeId)?.let { edgeStructureText(it, language) }
                        ?: structureName(networkStructure, language)
                    val structureLower = with(DisplayTextEngine) { structure.lowercaseAscii() }
                    val edgeText = DisplayTextEngine.trackEdgeDisplayText(edgeId, language)
                    val costText = currency.moneyText(cost)
                    val demEn = when (cleared) {
                        0 -> ""
                        1 -> ", pulling down 1 of your buildings"
                        else -> ", pulling down $cleared of your buildings"
                    }
                    val demZh = if (cleared == 0) "" else "，拆除自己的建物 $cleared 棟"
                    val metres = (plan.length + (if (plan.length >= 0L) 1L else -1L) * WorldCoordinate.UNITS_PER_METRE / 2L) /
                        WorldCoordinate.UNITS_PER_METRE
                    // Swift 6.4.4 quirk: "Built {0}: {1}, {2}, for {3}{4}." has adjacent {3}{4}
                    // rejected by PatternIndex, so Japanese falls through to "{0}: {1} {2}, for {3}."
                    // -> "{0}：留置線{1}本を{3}で敷設。".
                    message = StatusMessage(
                        kind = StatusMessage.Kind.SUCCESS,
                        text = language.pick(
                            "Built $edgeText: $length, $structureLower, for $costText$demEn.",
                            "已建造$edgeText：$length，$structure，花費 $costText$demZh。",
                            "Built $edgeText：留置線${metres}本を$costText${demEn}で敷設。",
                        ),
                    )
                    networkStart = NetworkAnchor.Node(toNode)
                    networkEnd = null
                    hooks.onSound("track")
                }

                is GameErrorOutcome.Refused -> {
                    message = StatusMessage(
                        kind = StatusMessage.Kind.FAILURE,
                        text = DisplayTextEngine.gameErrorPlayerMessage(res.error, language, currency),
                        fundsNeeded = (res.error as? GameError.InsufficientFunds)?.required,
                    )
                }
            }
        }

        // MARK: Platforms

        val networkPlatformStretch: PlatformStretch?
            get() {
                if (networkMode != NetworkToolMode.PLATFORM) return null
                val point = networkEdgePoint ?: return null
                val edge = world.network.edge(point.edge) ?: return null
                val length = minOf(maxOf(1, platformCars).toLong() * platformCarLength(world), edge.length)
                val start = minOf(maxOf(0L, point.distance - length / 2L), edge.length - length)
                return PlatformStretch(edge = point.edge, start = start, end = start + length)
            }

        val networkPlatformGrade: Long?
            get() = networkPlatformStretch?.let(hooks.platformGrade)

        val networkPlatformBeside: PlatformStretch?
            get() {
                val stretch = networkPlatformStretch ?: return null
                val key = PlatformBesideMemoKey(stretch.edge, stretch.start, stretch.end, commandRevision)
                val memo = platformBesideMemo
                if (memo != null && memo.first == key) return memo.second
                val beside = hooks.besidePlatformStretch(stretch)
                platformBesideMemo = key to beside
                trackSearchesWorkedOut += 1
                return beside
            }

        val networkPlatformCrossovers: List<TrackStretch>
            get() {
                if (networkStationLayout.isLaidByLayout) return emptyList()
                val stretch = networkPlatformStretch ?: return emptyList()
                if (networkPlatformBeside == null) return emptyList()
                val key = PlatformBesideMemoKey(stretch.edge, stretch.start, stretch.end, commandRevision)
                val memo = stationCrossoverMemo
                if (memo != null && memo.first == key) return memo.second
                val crossovers = hooks.stationCrossovers(stretch, world)
                stationCrossoverMemo = key to crossovers
                return crossovers
            }

        val networkPlatformCrossoverCount: Int
            get() = networkPlatformStretch?.let { hooks.stationCrossoverEnds(networkPlatformCrossovers, it) } ?: 0

        fun platformGradeRefusalText(reason: String): String =
            language.pick("No platform built: ", "月台沒有蓋：", "ホーム未建設：") + reason

        fun openingReach(station: Station, inWorld: GameWorldEngine.GameWorld = world): String {
            if (inWorld.land.isEmpty) return ""
            val totals = inWorld.land.totals(radius = CityLand.CATCHMENT_RADIUS, point = station.location)
            if (hooks.isOutsideConnection(station.id, inWorld)) {
                return language.pick(" ", "", " ") + hooks.outsideConnectionText(language)
            }
            if (totals.residents + totals.jobs <= 0L) {
                return language.pick(
                    " No one lives or works within 800 m yet: it will see few passengers.",
                    "800 公尺內還沒有人住或工作，搭車的人會很少。",
                    "800 m以内にまだ住む人も働く人もいないため、乗客は少ないでしょう。",
                )
            }
            return language.pick(" ", "", " ") +
                hooks.catchmentText(totals, language) +
                language.pick(
                    ". Serve it well and the town round it grows.",
                    "。服務好，附近的城市就會長大。",
                    "。よく運べば周りの町が成長します。",
                )
        }

        fun nearestStation(point: NetworkEdgePoint): StationID? {
            val position = world.network.geometry(of = point.edge)?.location(point.distance)?.position ?: return null
            val reachSq = PLATFORM_STATION_REACH * PLATFORM_STATION_REACH
            var bestId: StationID? = null
            var bestDist = 0L
            fun consider(id: StationID, squared: Long) {
                if (bestId == null || squared < bestDist || (squared == bestDist && id.rawValue < bestId!!.rawValue)) {
                    bestId = id
                    bestDist = squared
                }
            }
            for (station in world.stations) {
                val dx = station.location.x - position.x
                val dy = station.location.y - position.y
                val squared = dx * dx + dy * dy
                if (squared <= reachSq) consider(station.id, squared)
            }
            val beside = PLATFORM_BESIDE_REACH.toDouble()
            for (platform in world.network.platforms) {
                val distance = besideDistance(position.plan, platform, world) ?: continue
                if (distance <= beside) {
                    consider(StationID(platform.station), DisplayTextEngine.swiftRoundedToLong(distance * distance))
                }
            }
            return bestId
        }

        val platformStationMenuChoices: List<MenuChoice<StationID>>
            get() {
                val place = networkEdgePoint
                val position = place?.let { world.network.geometry(of = it.edge)?.location(it.distance)?.position }
                if (position == null) {
                    return world.stations.map { MenuChoice(id = it.id, title = it.name) }
                }
                return world.stations
                    .map { s ->
                        val dx = s.location.x - position.x
                        val dy = s.location.y - position.y
                        s to (dx * dx + dy * dy)
                    }
                    .sortedWith(compareBy<Pair<Station, Long>> { it.second }.thenBy { it.first.id.rawValue })
                    .map { (s, sq) ->
                        val units = DisplayTextEngine.swiftRoundedToLong(sqrt(sq.toDouble()))
                        MenuChoice(id = s.id, title = "${s.name} · ${lengthText(units, language)}")
                    }
            }

        fun ownTrackPlatformHelp(station: Station): String = language.pick(
            "For a track of your own to call here, tap it with the network tool's Station mode and choose ${station.name}.",
            "要讓自己拉的軌道停這站：用路網工具的「車站」點那條軌道，車站選「${station.name}」。",
            "自分の線路をこの駅に停めるには、路線網ツールの「駅」モードでその線路をタップし、${station.name}を選んでください。",
        )

        fun addNetworkPlatform() {
            val stretch = networkPlatformStretch
            val geometry = stretch?.let { world.network.geometry(of = it.edge) }
            if (stretch == null || geometry == null) {
                message = StatusMessage(
                    kind = StatusMessage.Kind.FAILURE,
                    text = language.pick(
                        "Tap the track where the station goes.",
                        "請點選要蓋車站的軌道。",
                        "駅を置く線路をタップしてください。",
                    ),
                )
                return
            }
            val levelProblem = hooks.platformLevellingProblem(stretch)
            if (levelProblem != null) {
                message = StatusMessage(kind = StatusMessage.Kind.FAILURE, text = platformGradeRefusalText(levelProblem))
                return
            }
            val middle = geometry.location((stretch.start + stretch.end) / 2L).position.plan
            val chosen = platformStationID?.let { GameWorldEngine.station(world, it) }
            val draft = world.deepCopy()
            val station: Station = if (chosen != null) {
                chosen
            } else {
                when (val built = GameWorldOperationsEngine.buildStation(draft, stationName, middle)) {
                    is GameErrorOutcome.Done -> built.value
                    is GameErrorOutcome.Refused -> {
                        message = StatusMessage(
                            kind = StatusMessage.Kind.FAILURE,
                            text = DisplayTextEngine.gameErrorPlayerMessage(built.error, language, currency),
                            fundsNeeded = (built.error as? GameError.InsufficientFunds)?.required,
                        )
                        return
                    }
                }
            }
            when (
                val added = GameWorldOperationsEngine.addTrackPlatform(
                    world = draft,
                    stationId = station.id,
                    edge = stretch.edge,
                    start = stretch.start,
                    end = stretch.end,
                )
            ) {
                is GameErrorOutcome.Done -> {
                    world.assignFrom(draft)
                    commandRevision += 1
                    val length = lengthText(stretch.end - stretch.start, language)
                    val edgeText = DisplayTextEngine.trackEdgeDisplayText(stretch.edge, language)
                    val edgeLower = with(DisplayTextEngine) { edgeText.lowercaseAscii() }
                    val text = if (chosen == null) {
                        language.pick(
                            "Built station “${station.name}” with a $length platform on $edgeLower.",
                            "已建造車站「${station.name}」，月台 $length，位於$edgeText。",
                            "${edgeText}に${length}のホームを持つ駅「${station.name}」を建設しました。",
                        ) + openingReach(station, world)
                    } else {
                        language.pick(
                            "Added a $length platform to ${station.name} on $edgeLower.",
                            "已在${edgeText}為 ${station.name} 加上 $length 的月台。",
                            "${edgeText}の${station.name}に${length}のホームを追加しました。",
                        )
                    }
                    message = StatusMessage(kind = StatusMessage.Kind.SUCCESS, text = text)
                    networkEdgePoint = null
                    if (chosen == null) {
                        stationName = automaticStationName
                        hooks.suggestStationName(middle)
                        platformStationID = station.id
                    }
                }

                is GameErrorOutcome.Refused -> {
                    message = StatusMessage(
                        kind = StatusMessage.Kind.FAILURE,
                        text = DisplayTextEngine.gameErrorPlayerMessage(added.error, language, currency),
                        fundsNeeded = (added.error as? GameError.InsufficientFunds)?.required,
                    )
                }
            }
        }

        fun removeNetworkPlatform(platform: TrackPlatform) {
            val name = platformStationName(platform)
            when (val res = GameWorldOperationsEngine.removeTrackPlatform(world, StationID(platform.station), platform.edge, platform.start)) {
                is GameErrorOutcome.Done -> {
                    commandRevision += 1
                    message = StatusMessage(
                        kind = StatusMessage.Kind.SUCCESS,
                        text = language.pick(
                            "Removed a platform of $name.",
                            "已拆除 $name 的一座月台。",
                            "${name}のホームを1面撤去しました。",
                        ),
                    )
                    hooks.onSound("dismantled")
                }

                is GameErrorOutcome.Refused -> {
                    message = StatusMessage(
                        kind = StatusMessage.Kind.FAILURE,
                        text = DisplayTextEngine.gameErrorPlayerMessage(res.error, language, currency),
                    )
                }
            }
        }

        // MARK: Trains

        fun placeTrain(train: Train, station: Station) {
            if (platformsForTrain(train, station.id, world).isEmpty()) return
            val picked = hooks.placementPlatformToUse(train, station)
            if (picked != null) {
                val number = GameWorldEngine.trackPlatforms(world, station.id).indexOf(picked).let { if (it < 0) 1 else it + 1 }
                when (val res = placeTrainOnPlatform(train.id, picked, placementHeading, world)) {
                    is GameErrorOutcome.Done -> {
                        val (edge, forward) = res.value
                        commandRevision += 1
                        val edgeText = DisplayTextEngine.trackEdgeDisplayText(edge, language)
                        val edgeLower = with(DisplayTextEngine) { edgeText.lowercaseAscii() }
                        val dirEn = if (forward) "forward" else "backward"
                        val dirZh = if (forward) "正向" else "反向"
                        message = StatusMessage(
                            kind = StatusMessage.Kind.SUCCESS,
                            text = language.pick(
                                "Placed ${train.name} at ${station.name}, platform $number, on $edgeLower going $dirEn.",
                                "已將 ${train.name} 放在 ${station.name} 第 $number 月台，位於$edgeText$dirZh。",
                                "${train.name}を${station.name}の${number}番線、${edgeText}に${dirEn}向きで置きました。",
                            ),
                        )
                    }

                    is GameErrorOutcome.Refused -> {
                        message = StatusMessage(
                            kind = StatusMessage.Kind.FAILURE,
                            text = DisplayTextEngine.gameErrorPlayerMessage(res.error, language, currency),
                        )
                    }
                }
                return
            }
            when (val res = placeTrainAtStation(train.id, station.id, placementHeading, world)) {
                is GameErrorOutcome.Done -> {
                    val (edge, forward) = res.value
                    commandRevision += 1
                    val edgeText = DisplayTextEngine.trackEdgeDisplayText(edge, language)
                    val edgeLower = with(DisplayTextEngine) { edgeText.lowercaseAscii() }
                    val dirEn = if (forward) "forward" else "backward"
                    val dirZh = if (forward) "正向" else "反向"
                    message = StatusMessage(
                        kind = StatusMessage.Kind.SUCCESS,
                        text = language.pick(
                            "Placed ${train.name} at ${station.name}, on $edgeLower going $dirEn.",
                            "已將 ${train.name} 放在 ${station.name}，位於$edgeText$dirZh。",
                            "${train.name}を${station.name}、${edgeText}に${dirEn}向きで置きました。",
                        ),
                    )
                }

                is GameErrorOutcome.Refused -> {
                    message = StatusMessage(
                        kind = StatusMessage.Kind.FAILURE,
                        text = DisplayTextEngine.gameErrorPlayerMessage(res.error, language, currency),
                    )
                }
            }
        }

        // MARK: Removing

        fun removeNetworkEdge() {
            val id = networkEdgePoint?.edge
            val edge = id?.let { world.network.edge(it) }
            if (id == null || edge == null) {
                message = StatusMessage(
                    kind = StatusMessage.Kind.FAILURE,
                    text = language.pick(
                        "Tap the track to remove.",
                        "請點選要拆除的軌道。",
                        "撤去する線路をタップしてください。",
                    ),
                )
                return
            }
            val draft = world.deepCopy()
            val refundText = misbuildRefundText(MisbuildRefundLedger.Kind.TRACK, id.number)
            when (val res = GameWorldOperationsEngine.removeTrackEdge(draft, id)) {
                is GameErrorOutcome.Done -> {
                    for (endNode in listOf(edge.from, edge.to)) {
                        if (draft.network.node(endNode)?.ends?.isEmpty() == true) {
                            GameWorldOperationsEngine.removeTrackNode(draft, endNode)
                        }
                    }
                    world.assignFrom(draft)
                    commandRevision += 1
                    networkEdgePoint = null
                    val edgeText = DisplayTextEngine.trackEdgeDisplayText(id, language)
                    val edgeLower = with(DisplayTextEngine) { edgeText.lowercaseAscii() }
                    message = StatusMessage(
                        kind = StatusMessage.Kind.SUCCESS,
                        text = language.pick("Removed $edgeLower.", "已拆除$edgeText。", "${edgeText}を削除しました。") + refundText,
                    )
                    hooks.onSound("dismantled")
                }

                is GameErrorOutcome.Refused -> {
                    val text = if (res.error is GameError.TrackEdgeHasPlatform) {
                        platformsBlockRemovalText(id)
                    } else {
                        DisplayTextEngine.gameErrorPlayerMessage(res.error, language, currency)
                    }
                    message = StatusMessage(kind = StatusMessage.Kind.FAILURE, text = text)
                }
            }
        }

        /** What demolishing [owner] now gives back, for the message's end; empty when nothing (decision 2257). */
        private fun misbuildRefundText(kind: MisbuildRefundLedger.Kind, owner: Long): String {
            val rules = world.ruleModifiers
            val refund = MisbuildRefundEngine.refund(world.misbuildRefundLedger, rules, kind, owner, world.clock.now.seconds)
            if (refund == null || refund <= Money.ZERO) return ""
            val permille = rules.misbuildRefundPermille
            val share = if (permille % 10L == 0L) "${permille / 10L}%" else "${permille / 10L}.${permille % 10L}%"
            val amount = currency.moneyText(refund)
            return language.pick(" $share of the price came back: $amount.", "已退還 $share 費用：$amount。", "費用の${share}が戻りました：$amount。")
        }

        fun platformsBlockRemovalText(edge: TrackEdgeID): String {
            val names = ArrayList<String>()
            for (platform in world.network.platformsOn(edge)) {
                val name = platformStationName(platform)
                if (name !in names) names.add(name)
            }
            val track = DisplayTextEngine.trackEdgeDisplayText(edge, language)
            val english = names.joinToString(" and ") { "$it station" }
            val chinese = names.joinToString("、") { if (it.endsWith("站")) it else "${it}站" }
            return language.pick(
                "$track has a platform of $english. Tap “Remove platform” below, or remove the whole station in its station panel.",
                "$track 上有${chinese}的月台。請先在下方按「拆除月台」，或在車站面板拆除整個車站。",
                "${track}には${english}のホームがあります。下の「ホームを撤去」をタップするか、駅パネルで駅ごと撤去してください。",
            )
        }

        // MARK: Draft & Hint Text

        fun groundText(anchors: List<NetworkAnchor>): String? {
            if (!world.ground.isMapped || world.geoAnchor == null || anchors.isEmpty()) return null
            val metres = ArrayList<Int>(anchors.size)
            for (anchor in anchors) {
                val pt = planPointOf(anchor) ?: return null
                val h = hooks.groundElevationMetres(pt) ?: return null
                metres.add(h)
            }
            val joined = metres.joinToString(" → ")
            return language.pick("ground $joined m", "地面海拔 $joined 公尺", "地面 標高$joined m")
        }

        val networkHintStandsInOptions: Boolean
            get() {
                if (tool != Tool.NETWORK) return false
                return when (networkMode) {
                    NetworkToolMode.BUILD -> networkStart == null
                    NetworkToolMode.PLATFORM -> networkEdgePoint == null
                    NetworkToolMode.REMOVE, NetworkToolMode.PASSING_LOOP, NetworkToolMode.DEPOT, NetworkToolMode.CABLEWAY -> false
                }
            }

        fun networkDraftText(): String = when (networkMode) {
            NetworkToolMode.BUILD -> {
                val start = networkStart
                if (start == null) {
                    language.pick(
                        "Tap the map where the track starts.",
                        "點地圖選軌道的起點。",
                        "地図で線路の始点をタップしてください。",
                    )
                } else {
                    val end = networkEnd
                    if (end == null) {
                        val ground = groundText(listOf(start))?.let {
                            language.pick(" ($it)", "（$it）", "（$it）")
                        } ?: ""
                        val startText = start.text(language)
                        // Swift 6.4.4 quirk: "From {0}{1}. Tap where it ends, or drag there from the start."
                        // has adjacent {0}{1} rejected by PatternIndex, so Japanese keeps the English frame.
                        language.pick(
                            "From $startText$ground. Tap where it ends, or drag there from the start.",
                            "從$startText${ground}開始。請點終點，或從起點拖曳過去。",
                            "From $startText$ground. Tap where it ends, or drag there from the start.",
                        )
                    } else {
                        val ends = if (start is NetworkAnchor.Point && end is NetworkAnchor.Point) {
                            language.pick("A new stretch of track", "一段新的軌道", "新しい線路区間")
                        } else {
                            "${start.text(language)} → ${end.text(language)}"
                        }
                        listOfNotNull(
                            ends,
                            hooks.realTrackSectionText(start, end),
                            groundText(listOf(start, end)),
                        ).joinToString(" · ")
                    }
                }
            }

            NetworkToolMode.PLATFORM -> {
                val stretch = networkPlatformStretch
                if (stretch == null) {
                    language.pick(
                        "Tap the track where the station goes.",
                        "請點選要蓋車站的軌道。",
                        "駅を置く線路をタップしてください。",
                    )
                } else {
                    val length = lengthText(stretch.end - stretch.start, language)
                    val place = if (networkPlatformBeside == null) {
                        language.pick("$length platform here", "在這裡設 $length 的月台", "ここに${length}のホーム")
                    } else {
                        language.pick(
                            "$length platform here, on both tracks",
                            "在這裡設 $length 的月台（兩條軌道）",
                            "ここに${length}のホーム（両線）",
                        ) + hooks.stationCrossoverText(networkPlatformCrossoverCount, false, language)
                    }
                    val problem = hooks.platformLevellingProblem(stretch)
                    if (problem == null) place else "$place · $problem"
                }
            }

            NetworkToolMode.REMOVE -> {
                val edge = networkEdgePoint?.edge
                if (edge == null) {
                    language.pick(
                        "Tap the track to remove.",
                        "請點選要拆除的軌道。",
                        "撤去する線路をタップしてください。",
                    )
                } else {
                    trackEdgeSummary(world, edge, language) ?: DisplayTextEngine.trackEdgeDisplayText(edge, language)
                }
            }

            NetworkToolMode.DEPOT -> {
                if (networkDepotEnd == null) {
                    language.pick(
                        "Tap the end of a track: $networkDepotSidings sidings for the longest train run on from it, with a depot.",
                        "請點選軌道的盡頭：從那裡鋪出 $networkDepotSidings 股放得下最長列車的停車線與機廠。",
                        "線路の端をタップしてください：そこから最長の列車が入る留置線${networkDepotSidings}本と車両基地を敷きます。",
                    )
                } else {
                    hooks.networkDepotPreview()?.problem ?: language.pick(
                        "$networkDepotSidings sidings and a depot here. Choose it as a line's depot on the line panel.",
                        "在這裡鋪 $networkDepotSidings 股停車線與機廠。之後到路線面板替路線選這個機廠。",
                        "ここに留置線${networkDepotSidings}本と車両基地。路線パネルで路線の車両基地に選んでください。",
                    )
                }
            }

            NetworkToolMode.PASSING_LOOP -> {
                if (networkEdgePoint == null) {
                    val loopLen = lengthText(passingLoopLength, language)
                    language.pick(
                        "Tap a single track: a loop $loopLen long goes beside it, with a signal station.",
                        "請點選單線軌道：旁邊會加上 $loopLen 的待避線與號誌站。",
                        "単線をタップしてください：横に長さ${loopLen}の待避線と信号場を設けます。",
                    )
                } else {
                    hooks.networkLoopPreview()?.problem ?: language.pick(
                        "A passing loop and a signal station here. Lines that stop there can pass each other.",
                        "在這裡加待避線與號誌站。停靠這裡的路線，列車可以在這裡交會。",
                        "ここに待避線と信号場。そこに停まる路線は行き違いができます。",
                    )
                }
            }

            NetworkToolMode.CABLEWAY -> hooks.cablewayDraftText()
        }

        // MARK: Overlay, Height, Platform Length, Picked Edge Platforms

        val networkOverlay: NetworkOverlay?
            get() {
                if (tool == Tool.SELECT) {
                    val draft = hooks.trackUpgradePreview()
                    if (draft != null) {
                        return NetworkOverlay(
                            preview = draft.track.firstOrNull().orEmpty(),
                            crossovers = if (draft.track.size > 1) draft.track.drop(1) else emptyList(),
                            previewIsBuildable = draft.problem == null,
                        )
                    }
                }
                if (tool != Tool.NETWORK) return null
                val overlay = NetworkOverlay()
                when (networkMode) {
                    NetworkToolMode.BUILD -> {
                        overlay.traceable = hooks.traceableRealLines()
                        val draft = networkDraftPreview
                        if (overlay.traceable.isNotEmpty() && draft?.first?.traced == null) {
                            overlay.tracedWay = hooks.networkTracedWay()
                        }
                        val start = networkStart
                        val end = networkEnd
                        val bothEnds = if (start != null && end != null) endPositions(start, end, world) else null
                        overlay.anchors = if (bothEnds != null) {
                            listOf(bothEnds.first, bothEnds.second)
                        } else {
                            listOfNotNull(start, end).mapNotNull { anchorPosition(world, it, networkHeight) }
                        }
                        if (draft != null) {
                            val p = draft.first
                            overlay.preview = p.points
                            overlay.crossing = draft.second
                            overlay.crossovers = p.crossovers
                            overlay.previewIsBuildable = p.problem == null
                            overlay.unbuilt = p.unbuilt
                            overlay.existing = p.existing
                            overlay.newPieces = p.newPieces
                            overlay.cleared = p.cleared
                            val marks = p.marks
                            if (marks != null) {
                                if (overlay.previewIsBuildable) overlay.slowStretches = marks.stretches
                                overlay.marks = listOfNotNull(marks.tightest, marks.steepest)
                            }
                        }
                        if (networkDragFinger != null) {
                            val lines = hooks.networkDragGuideLines()
                            if (lines != null) {
                                overlay.guides = lines.map { line -> line.map { WorldCoordinate(it.x, it.y, 0L) } }
                            }
                        }
                    }

                    NetworkToolMode.PLATFORM -> {
                        val stretch = networkPlatformStretch
                        val geometry = stretch?.let { world.network.geometry(of = it.edge) }
                        if (stretch != null && geometry != null && stretch.start < stretch.end) {
                            overlay.highlight = geometry.points(stretch.start, stretch.end)
                            overlay.highlightKind = NetworkOverlay.Highlight.PLATFORM
                            val beside = networkPlatformBeside
                            val otherGeom = beside?.let { world.network.geometry(of = it.edge) }
                            if (beside != null && otherGeom != null) {
                                overlay.besideHighlight = otherGeom.points(beside.start, beside.end)
                                overlay.crossovers = networkPlatformCrossovers.map { it.geometryPoints }
                                overlay.previewIsBuildable = overlay.crossovers.isNotEmpty()
                            }
                        }
                    }

                    NetworkToolMode.REMOVE -> {
                        val edge = networkEdgePoint?.edge
                        val geometry = edge?.let { world.network.geometry(of = it) }
                        if (geometry != null) overlay.highlight = geometry.points
                    }

                    NetworkToolMode.PASSING_LOOP -> {
                        val loop = hooks.networkLoopPreview()
                        if (loop != null) {
                            overlay.preview = loop.points
                            overlay.previewIsBuildable = loop.problem == null
                        }
                    }

                    NetworkToolMode.DEPOT -> {
                        val endNode = networkDepotEnd?.let { world.network.node(it) }
                        if (endNode != null) overlay.anchors = listOf(endNode.position)
                        val yard = hooks.networkDepotPreview()
                        if (yard != null && yard.tracks.isNotEmpty()) {
                            overlay.preview = yard.tracks.first()
                            overlay.crossovers = yard.tracks.drop(1)
                            overlay.previewIsBuildable = yard.problem == null
                        }
                    }

                    NetworkToolMode.CABLEWAY -> Unit
                }
                return overlay
            }

        fun networkHeightText(): String {
            val height = lengthText(abs(networkHeight), language)
            return when {
                networkHeight > 0L -> language.pick(
                    "New track $height above the ground",
                    "新軌道：地面以上 $height",
                    "新線路：地上$height",
                )

                networkHeight < 0L -> language.pick(
                    "New track $height below the ground",
                    "新軌道：地面以下 $height",
                    "新線路：地下$height",
                )

                else -> language.pick(
                    "New track on the ground",
                    "新軌道：地面",
                    "新線路：地平",
                )
            }
        }

        val networkPlatformFittedSpan: FittedSpan?
            get() {
                val stretch = networkPlatformStretch ?: return null
                val carLen = platformCarLength(world)
                val wanted = maxOf(1, platformCars).toLong() * carLen
                val actual = stretch.end - stretch.start
                if (actual >= wanted) return null
                return FittedSpan(cars = (actual / carLen).toInt(), length = actual)
            }

        fun platformLengthText(): String {
            val fitted = networkPlatformFittedSpan
            if (fitted != null) {
                val actual = lengthText(fitted.length, language)
                if (fitted.cars >= 1) {
                    val carsStr = DisplayTextEngine.carsText(fitted.cars, language)
                    return language.pick(
                        "Fits $carsStr · $actual here (set: $platformCars)",
                        "此段僅 $carsStr · $actual（設為 $platformCars 節）",
                        "この区間は$carsStr · ${actual}まで（設定${platformCars}両）",
                    )
                }
                return language.pick(
                    "Fits $actual here (< 1 car; set: $platformCars)",
                    "此段僅 $actual（不足 1 節，設為 $platformCars 節）",
                    "この区間は${actual}まで（1両未満・設定${platformCars}両）",
                )
            }
            val length = lengthText(platformCars.toLong() * platformCarLength(world), language)
            val carsStr = DisplayTextEngine.carsText(platformCars, language)
            return language.pick(
                "Platform for $carsStr · $length",
                "月台長 $carsStr · $length",
                "${carsStr}分のホーム · $length",
            )
        }

        fun shortPlatformNotice(): String? {
            val fitted = networkPlatformFittedSpan ?: return null
            val actual = lengthText(fitted.length, language)
            if (fitted.cars >= 1) {
                val carsStr = DisplayTextEngine.carsText(fitted.cars, language)
                return language.pick(
                    "Short track: fits $carsStr · $actual",
                    "軌道較短：僅能蓋 $carsStr · $actual",
                    "短い区間：$carsStr · ${actual}まで",
                )
            }
            return language.pick(
                "Short track: fits $actual (< 1 car)",
                "軌道較短：僅 $actual（不足 1 節）",
                "短い区間：${actual}まで（1両未満）",
            )
        }

        val platformsOnPickedEdge: List<TrackPlatform>
            get() {
                if (networkMode != NetworkToolMode.PLATFORM && networkMode != NetworkToolMode.REMOVE) return emptyList()
                val edge = networkEdgePoint?.edge ?: return emptyList()
                if (networkMode == NetworkToolMode.PLATFORM && hooks.tutorialBuildsAStation()) return emptyList()
                return world.network.platformsOn(edge)
            }

        fun platformText(platform: TrackPlatform): String {
            val name = platformStationName(platform)
            val span = metresSpanText(platform.start, platform.end)
            return language.pick(
                "Already on this track: $name’s platform, $span m along",
                "這段軌道上已有：${name}的月台，距起點 $span 公尺",
                "既設：${name}のホーム、$span m地点",
            )
        }

        fun removePlatformTitle(platform: TrackPlatform): String {
            val name = platformStationName(platform)
            return language.pick("Remove platform ($name)", "拆除月台（$name）", "ホームを撤去（$name）")
        }

        private fun platformStationName(platform: TrackPlatform): String =
            GameWorldEngine.station(world, StationID(platform.station))?.name ?: "#${platform.station}"
    }

    private class NetworkProblemException(val problem: NetworkProblem) : Exception()

    // endregion
}
