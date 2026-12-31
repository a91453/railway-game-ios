package io.github.a91453.railwaygame

/*
 * Decision 2197 (Android 1:1 port of `Sources/GameCore/World/GameWorld.swift`):
 * authoritative `GameWorld` state, constants, `WorldExtrasBox`,
 * `PlatformLoopExtensionPreview`, `ServiceLine` & service-schedule value types,
 * Stage V3 traffic-plan inputs, core world queries, ID allocation and
 * cross-module adapter hooks (`ExternalOps`).
 *
 * All new types are nested inside [GameWorldEngine] to guarantee zero top-level
 * symbol collisions with existing engines or parallel branches. Reuses existing
 * value types and engines on `main` without modifying any existing file.
 *
 * Pure values, exact 64-bit integer arithmetic only (zero Float/Double, zero
 * java.time or BreakIterator). GameCore stays the sole authority for a running
 * game; change iOS first (tests lock the Swift source SHA-256).
 */

internal object GameWorldEngine {
    // region Constants

    /**
     * Shortest piece either part of a split edge may be: a junction zone
     * (1,024 units / 16 m, `GameWorld.minimumSplitPiece`).
     */
    const val MINIMUM_SPLIT_PIECE: Long = RailwayNetworkEngine.JUNCTION_ZONE

    /**
     * Margin past what a platform's lengthening needs when moving a turnout
     * (2 units / 3 cm, `GameWorld.loopExtensionMargin`, decision 691).
     */
    const val LOOP_EXTENSION_MARGIN: Long = 2L

    /** Switch throw duration in game seconds (`GameWorld.switchThrowSeconds`, decision 756). */
    const val SWITCH_THROW_SECONDS: Long = SwitchInterlockingEngine.SWITCH_THROW_SECONDS

    /** Pre-version-6 legacy grid tile length in world units (`LegacyGrid.tileLength`). */
    const val LEGACY_TILE_LENGTH: Long = 1_024L

    /** Pre-version-6 legacy grid maximum tiles per side (`LegacyGrid.maximumTiles`). */
    const val LEGACY_MAXIMUM_TILES: Int = 1_024

    /**
     * Suffix matched during decode for decision 1101 auto-healing of
     * passengers waiting for an unserved trip (`GameWorld.waitingForNoTrip`).
     */
    const val WAITING_FOR_NO_TRIP: String = "wait for a trip no line takes that way."

    /** Standard intermediate stop dwell in minutes (`ServiceLine.dwellMinutes`). */
    const val LINE_DWELL_MINUTES: Long = 1L

    /** Maximum player-configured dwell in seconds (`ServiceLine.maximumDwellSeconds`). */
    const val LINE_MAXIMUM_DWELL_SECONDS: Long = 600L

    /** Allowed player-configured line dwell range in seconds (`ServiceLine.dwellRange`). */
    val LINE_DWELL_RANGE: LongRange = ServiceDwellEngine.MINIMUM..LINE_MAXIMUM_DWELL_SECONDS

    /** Terminal turnaround dwell in minutes (`ServiceLine.terminalDwellMinutes`). */
    const val LINE_TERMINAL_DWELL_MINUTES: Long = 2L

    /** Shortest headway between two trains of a line in minutes (`ServiceLine.minimumHeadwayMinutes`). */
    const val LINE_MINIMUM_HEADWAY_MINUTES: Long = 2L

    /** Latest minute of day a service window may close (`ServiceWindow.latestClose`). */
    const val SERVICE_WINDOW_LATEST_CLOSE: Int = 1_800

    /** Maximum trains in service at one level (`TrainsInService.maximum`). */
    const val TRAINS_IN_SERVICE_MAXIMUM: Int = 1_000

    /** Maximum characters in a line code (`LineCode.maximumLength`, decision 216). */
    const val LINE_CODE_MAXIMUM_LENGTH: Int = 3

    /** Rolling stock resale percentage of book value (`RollingStock.salePercent`, decision 180). */
    const val ROLLING_STOCK_SALE_PERCENT: Long = 70L

    /** Standard car rolling-stock pricing when a train has no type (`RollingStock.standard`). */
    val STANDARD_ROLLING_STOCK_PRICING: RollingStockPricing = RollingStockPricing(
        firstCar = Money(45_000_000L),
        eachCar = Money(12_000_000L),
        operatingPermille = 1_000L,
    )

    // endregion

    // region WorldExtrasBox & PlatformLoopExtensionPreview

    /**
     * Immutable reference box combining optional deeper-economy state
     * (decision 1802), non-standard rule modifiers (decision 1800) and what
     * is built underground (decision 1854) (`WorldExtrasBox`). Normalized to
     * `null` when all are at defaults.
     */
    data class WorldExtrasBox(
        val economyDepth: EconomyDepth?,
        val ruleModifiers: WorldRuleModifiers,
        val underground: UndergroundLedger,
    ) {
        companion object {
            fun make(economyDepth: EconomyDepth?, ruleModifiers: WorldRuleModifiers, underground: UndergroundLedger): WorldExtrasBox? {
                if (economyDepth == null && ruleModifiers == WorldRuleModifiers.STANDARD && underground == UndergroundLedger.EMPTY) return null
                return WorldExtrasBox(economyDepth = economyDepth, ruleModifiers = ruleModifiers, underground = underground)
            }
        }
    }

    /**
     * What lengthening a station's platforms between its turnouts would do
     * (`PlatformLoopExtensionPreview`, decision 691).
     */
    data class PlatformLoopExtensionPreview(
        val cost: Money,
        val platforms: Int,
        val movesTurnouts: Boolean,
    )

    // endregion

    // region ServiceLine & schedule types

    /** Stable identifier of a service line (`LineID`). */
    @JvmInline
    value class LineID(val rawValue: Long) : Comparable<LineID>, MultiRegionEncodable {
        override fun compareTo(other: LineID): Int = rawValue.compareTo(other.rawValue)

        override fun toJson(): JsonValue = MultiRegionJson.number(rawValue)

        companion object {
            fun of(rawValue: Int): LineID = LineID(rawValue.toLong())

            fun fromJson(json: JsonValue): LineID = LineID(MultiRegionJson.asLong(json))
        }
    }

    /** How busy a time of day is (`ServiceLevel`). */
    enum class ServiceLevel(override val rawValue: String) : MultiRegionRawValue {
        PEAK("peak"),
        OFF_PEAK("offPeak"),
        LOW("low"),
    }

    /** Which way round a ring line's train runs (`RingDirection`). */
    enum class RingDirection(override val rawValue: String) : MultiRegionRawValue {
        INNER("inner"),
        OUTER("outer"),
        ;

        fun toEmptyRun(): EmptyRunPlatRingDirection = when (this) {
            INNER -> EmptyRunPlatRingDirection.INNER
            OUTER -> EmptyRunPlatRingDirection.OUTER
        }

        companion object {
            fun fromEmptyRun(dir: EmptyRunPlatRingDirection): RingDirection = when (dir) {
                EmptyRunPlatRingDirection.INNER -> INNER
                EmptyRunPlatRingDirection.OUTER -> OUTER
            }
        }
    }

    /** Direction along a line (`LineDirection`). */
    enum class LineDirection(override val rawValue: String) : MultiRegionRawValue {
        OUTBOUND("outbound"),
        INBOUND("inbound"),
    }

    /** When a line runs during the day (`ServiceWindow`). */
    sealed interface ServiceWindow {
        data object AllDay : ServiceWindow
        data class Hours(val open: Int, val close: Int) : ServiceWindow

        val isValid: Boolean
            get() = when (this) {
                AllDay -> true
                is Hours -> open in 0..1_439 && open < close && close <= SERVICE_WINDOW_LATEST_CLOSE
            }

        fun contains(minuteOfDay: Int): Boolean = when (this) {
            AllDay -> true
            is Hours -> {
                val counted = if (minuteOfDay < open) minuteOfDay + 1_440 else minuteOfDay
                open <= counted && counted < close
            }
        }

        companion object {
            val STANDARD: ServiceWindow = Hours(open = 360, close = 1_440)
        }
    }

    /** How many trains a line is set to run at each service level (`TrainsInService`). */
    data class TrainsInService(
        val peak: Int,
        val offPeak: Int,
        val low: Int,
    ) {
        operator fun get(level: ServiceLevel): Int = when (level) {
            ServiceLevel.PEAK -> peak
            ServiceLevel.OFF_PEAK -> offPeak
            ServiceLevel.LOW -> low
        }

        val isValid: Boolean
            get() = peak in 0..TRAINS_IN_SERVICE_MAXIMUM &&
                offPeak in 0..TRAINS_IN_SERVICE_MAXIMUM &&
                low in 0..TRAINS_IN_SERVICE_MAXIMUM

        companion object {
            val NONE = TrainsInService(peak = 0, offPeak = 0, low = 0)
        }
    }

    /** Target minutes between trains at each service level (`TargetHeadways`). */
    data class TargetHeadways(
        val peak: Long? = null,
        val offPeak: Long? = null,
        val low: Long? = null,
    ) {
        operator fun get(level: ServiceLevel): Long? = when (level) {
            ServiceLevel.PEAK -> peak
            ServiceLevel.OFF_PEAK -> offPeak
            ServiceLevel.LOW -> low
        }

        val isValid: Boolean
            get() {
                val range = LINE_MINIMUM_HEADWAY_MINUTES..1_440L
                return (peak == null || peak in range) &&
                    (offPeak == null || offPeak in range) &&
                    (low == null || low in range)
            }

        companion object {
            val NONE = TargetHeadways()
        }
    }

    /** Which service level each minute of the day has (`ServiceDay`). */
    data class ServiceDay(
        val bands: List<Band>,
    ) {
        data class Band(
            val start: Int,
            val level: ServiceLevel,
        )

        val isValid: Boolean
            get() {
                if (bands.isEmpty() || bands[0].start != 0 || bands.last().start >= 1_440) return false
                for (i in 0 until bands.size - 1) {
                    if (bands[i].start >= bands[i + 1].start) return false
                }
                return true
            }

        fun level(atMinuteOfDay: Int): ServiceLevel = bands.last { it.start <= atMinuteOfDay }.level

        companion object {
            val STANDARD = ServiceDay(
                bands = listOf(
                    Band(start = 0, level = ServiceLevel.LOW),
                    Band(start = 420, level = ServiceLevel.PEAK),
                    Band(start = 600, level = ServiceLevel.OFF_PEAK),
                    Band(start = 960, level = ServiceLevel.PEAK),
                    Band(start = 1_200, level = ServiceLevel.OFF_PEAK),
                    Band(start = 1_260, level = ServiceLevel.LOW),
                ),
            )
        }
    }

    /** Packed `0xRRGGBB` line colour (`LineColor`). */
    @JvmInline
    value class LineColor private constructor(val rgb: Int) {
        companion object {
            fun of(rgb: Int): LineColor? = if (rgb in 0..0xFF_FFFF) LineColor(rgb) else null
        }
    }

    /** Short badge code (`LineCode`, decision 216): 1..3 ASCII uppercase letters or digits. */
    @JvmInline
    value class LineCode private constructor(val text: String) {
        companion object {
            fun of(text: String): LineCode? {
                if (text.length !in 1..LINE_CODE_MAXIMUM_LENGTH) return null
                val ok = text.all { ch -> ch in 'A'..'Z' || ch in '0'..'9' }
                return if (ok) LineCode(text) else null
            }
        }
    }

    /** A further service of a line (`LinePattern`). */
    data class LinePattern(
        var calls: List<Int>,
        var routePreferences: List<LineRoutePreferenceEngine.LineRoutePreference> = emptyList(),
        var trainsInService: TrainsInService = TrainsInService.NONE,
        var targetHeadways: TargetHeadways = TargetHeadways.NONE,
        var trains: List<TrainID> = emptyList(),
        var lastDispatch: GameTime? = null,
    ) {
        fun deepCopy(): LinePattern = copy(
            calls = calls.toList(),
            routePreferences = routePreferences.toList(),
            trains = trains.toList(),
        )

        companion object {
            fun isCallList(calls: List<Int>, stopCount: Int): Boolean {
                if (calls.size < 2 || calls[0] < 0 || calls.last() >= stopCount) return false
                for (i in 0 until calls.size - 1) {
                    if (calls[i] >= calls[i + 1]) return false
                }
                return true
            }
        }
    }

    /** A service line (`ServiceLine`). */
    data class ServiceLine(
        val id: LineID,
        var name: String,
        var stops: List<StationID>,
        var routePreferences: List<LineRoutePreferenceEngine.LineRoutePreference> = emptyList(),
        var performance: TrainPerformance = TrainPerformance.STANDARD,
        var window: ServiceWindow = ServiceWindow.STANDARD,
        var trainsInService: TrainsInService = TrainsInService.NONE,
        var targetHeadways: TargetHeadways = TargetHeadways.NONE,
        var trains: List<TrainID> = emptyList(),
        var lastDispatch: GameTime? = null,
        var patterns: List<LinePattern> = emptyList(),
        var isRing: Boolean = false,
        var outerLastDispatch: GameTime? = null,
        var color: LineColor? = null,
        var code: LineCode? = null,
        var runs: List<LineRunsEngine.LineRun> = emptyList(),
        var runDays: List<Long?> = List(runs.size) { null },
        var isFreight: Boolean = false,
        var keepsRight: Boolean = false,
        var deadheadDistance: Long = 0L,
        var dwellSeconds: Long? = null,
        var depots: List<StationID> = emptyList(),
        var dispatchPattern: DispatchPattern = DispatchPattern.Even,
        var endLastDispatch: GameTime? = null,
        var opensPair: Boolean = false,
        var runHours: LineRunsEngine.LineRunHours? = null,
        var outboundMelody: AssignedDepartureMelody? = null,
        var inboundMelody: AssignedDepartureMelody? = null,
    ) {
        val depot: StationID? get() = depots.firstOrNull()
        val isHighSpeed: Boolean get() = !isFreight && performance.isHighSpeed
        val hasRuns: Boolean get() = runs.isNotEmpty()
        val serviceCount: Int get() = 1 + patterns.size
        val assignedTrains: List<TrainID> get() = (trains + patterns.flatMap { it.trains }).sorted()

        fun service(pattern: Int?): Int? = when {
            pattern == null -> 0
            pattern in patterns.indices -> pattern + 1
            else -> null
        }

        fun trainsOfService(service: Int): List<TrainID> =
            if (service == 0) trains else patterns[service - 1].trains

        fun lastDispatchOfService(service: Int): GameTime? =
            if (service == 0) lastDispatch else patterns[service - 1].lastDispatch

        fun routesOfService(service: Int): List<LineRoutePreferenceEngine.LineRoutePreference> =
            if (service == 0) routePreferences else patterns[service - 1].routePreferences

        fun toPreferenceSnapshot(): LineRoutePreferenceEngine.ServiceLineSnapshot =
            LineRoutePreferenceEngine.ServiceLineSnapshot(
                id = id.rawValue,
                stops = stops,
                isRing = isRing,
                routePreferences = routePreferences,
                trains = trains,
                patterns = patterns.map {
                    LineRoutePreferenceEngine.PatternSnapshot(
                        calls = it.calls,
                        routePreferences = it.routePreferences,
                        trains = it.trains,
                    )
                },
                runs = runs,
                runDays = runDays,
                runHours = runHours,
            )

        fun toRunsSnapshot(): LineRunsEngine.ServiceLineSnapshot =
            LineRunsEngine.ServiceLineSnapshot(
                id = id.rawValue,
                stops = stops,
                isRing = isRing,
                patternCount = patterns.size,
                trains = trains,
                routePreferences = routePreferences,
                runs = runs,
                runDays = runDays,
                runHours = runHours,
            )

        fun routeOrder(service: Int, direction: RingDirection = RingDirection.INNER): List<Int> =
            toPreferenceSnapshot().routeOrder(service, direction.toEmptyRun())

        fun isValidRoute(route: LineRoutePreferenceEngine.LineRoutePreference, order: List<Int>): Boolean =
            toPreferenceSnapshot().isValidRoute(route, order)

        val validRoutePreferences: Boolean
            get() = toPreferenceSnapshot().validRoutePreferences

        fun movedRoutes(
            routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
            service: Int,
            by: List<Int?>,
        ): List<LineRoutePreferenceEngine.LineRoutePreference> =
            toPreferenceSnapshot().movedRoutes(routes, service, by)

        fun canHave(candidate: List<LineRunsEngine.LineRun>): Boolean =
            toRunsSnapshot().canHave(candidate)

        /** `ServiceLine.removingStation(_:)` (decision 83, 133, 1304). */
        fun removingStation(stationId: StationID): Pair<ServiceLine, List<Int>>? {
            val index = ArrayList<Int?>(stops.size)
            val kept = ArrayList<StationID>(stops.size)
            for (stop in stops) {
                if (stop == stationId) {
                    index.add(null)
                } else {
                    if (kept.lastOrNull() != stop) kept.add(stop)
                    index.add(kept.size - 1)
                }
            }
            if (isRing && kept.size > 1 && kept.first() == kept.last()) {
                kept.removeAt(kept.lastIndex)
                for (i in index.indices) {
                    if (index[i] == kept.size) index[i] = 0
                }
            }
            val validStops = if (isRing) isRingStopList(kept) else isStopList(kept)
            if (!validStops) return null

            fun moved(routes: List<LineRoutePreferenceEngine.LineRoutePreference>): List<LineRoutePreferenceEngine.LineRoutePreference> =
                routes.mapNotNull { route ->
                    if (route.from !in index.indices || route.to !in index.indices) return@mapNotNull null
                    val from = index[route.from] ?: return@mapNotNull null
                    val to = index[route.to] ?: return@mapNotNull null
                    route.between(from, to)
                }

            val updated = deepCopy()
            updated.stops = kept
            updated.routePreferences = moved(routePreferences)
            val dropped = ArrayList<Int>()
            val newPatterns = updated.patterns.map { it.deepCopy() }.toMutableList()
            for (p in newPatterns.indices) {
                val calls = ArrayList<Int>()
                for (call in patterns[p].calls) {
                    val mapped = index[call]
                    if (mapped != null && calls.lastOrNull() != mapped) calls.add(mapped)
                }
                newPatterns[p].calls = calls
                newPatterns[p].routePreferences = moved(patterns[p].routePreferences)
                if (!LinePattern.isCallList(calls, stopCount = kept.size)) dropped.add(p)
            }
            for (p in dropped.asReversed()) {
                newPatterns.removeAt(p)
            }
            updated.patterns = newPatterns
            updated.runs = emptyList()
            updated.runDays = emptyList()
            updated.runHours = null
            for (service in 0 until updated.serviceCount) {
                val order = updated.routeOrder(service)
                val legs = HashSet<LineRoutePreferenceEngine.Leg>()
                val filtered = updated.routesOfService(service).filter { route ->
                    updated.isValidRoute(route, order) && legs.add(route.leg)
                }
                if (service == 0) {
                    updated.routePreferences = filtered
                } else {
                    updated.patterns[service - 1].routePreferences = filtered
                }
            }
            return updated to dropped
        }

        fun deepCopy(): ServiceLine = copy(
            stops = stops.toList(),
            routePreferences = routePreferences.toList(),
            trains = trains.toList(),
            patterns = patterns.map { it.deepCopy() },
            depots = depots.toList(),
            runs = runs.toList(),
            runDays = runDays.toList(),
        )

        companion object {
            fun isStopList(stops: List<StationID>): Boolean {
                if (stops.size < 2) return false
                for (i in 0 until stops.size - 1) {
                    if (stops[i] == stops[i + 1]) return false
                }
                return true
            }

            fun isRingStopList(stops: List<StationID>): Boolean =
                stops.size >= 3 && isStopList(stops) && stops.first() != stops.last()

            fun paired(count: Int): Int = count - (count % 2)

            fun stopIndices(from: List<StationID>, to: List<StationID>): List<Int?> =
                LineRoutePreferenceEngine.stopIndices(from, to)
        }
    }

    // endregion

    // region Transit route records (lossless JSON + GameWorld mutation fields)

    /** Bus route record preserving JSON and fields read/mutated by `GameWorld.swift`. */
    data class BusRouteRecord(
        val id: Long,
        val station: StationID?,
        val raw: JsonValue,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = raw

        companion object {
            fun fromJson(json: JsonValue): BusRouteRecord {
                val obj = MultiRegionJsonObject(json)
                val id = obj.long("id")
                val station = obj.optional("station")?.let { StationID(MultiRegionJson.asLong(it)) }
                return BusRouteRecord(id = id, station = station, raw = json)
            }
        }
    }

    /** Cableway record preserving JSON and transfer fields cleared by `removeStation`. */
    data class CablewayRecord(
        val id: Long,
        val transferStation: StationID?,
        val feederTrips: Long,
        val feederMinutes: Long,
        val raw: JsonValue,
    ) : MultiRegionEncodable {
        fun clearingTransfer(): CablewayRecord {
            val members = (raw as? JsonValue.Object)?.members?.toMutableMap() ?: LinkedHashMap()
            members.remove("transfer")
            members.remove("feederTrips")
            members.remove("feederMinutes")
            return copy(
                transferStation = null,
                feederTrips = 0L,
                feederMinutes = 0L,
                raw = JsonValue.Object(members),
            )
        }

        override fun toJson(): JsonValue = raw

        companion object {
            fun fromJson(json: JsonValue): CablewayRecord {
                val obj = MultiRegionJsonObject(json)
                val id = obj.long("id")
                val transferStation = obj.optional("transfer")?.let {
                    StationID(MultiRegionJsonObject(it).long("station"))
                }
                val feederTrips = obj.optional("feederTrips")?.let(MultiRegionJson::asLong) ?: 0L
                val feederMinutes = obj.optional("feederMinutes")?.let(MultiRegionJson::asLong) ?: 0L
                return CablewayRecord(
                    id = id,
                    transferStation = transferStation,
                    feederTrips = feederTrips,
                    feederMinutes = feederMinutes,
                    raw = json,
                )
            }
        }
    }

    /** Ferry route record preserving JSON and transfer fields cleared by `removeStation`. */
    data class FerryRouteRecord(
        val id: Long,
        val transferStation: StationID?,
        val feederTrips: Long,
        val feederMinutes: Long,
        val raw: JsonValue,
    ) : MultiRegionEncodable {
        fun clearingTransfer(): FerryRouteRecord {
            val members = (raw as? JsonValue.Object)?.members?.toMutableMap() ?: LinkedHashMap()
            members.remove("transfer")
            members.remove("feederTrips")
            members.remove("feederMinutes")
            return copy(
                transferStation = null,
                feederTrips = 0L,
                feederMinutes = 0L,
                raw = JsonValue.Object(members),
            )
        }

        override fun toJson(): JsonValue = raw

        companion object {
            fun fromJson(json: JsonValue): FerryRouteRecord {
                val obj = MultiRegionJsonObject(json)
                val id = obj.long("id")
                val transferStation = obj.optional("transfer")?.let {
                    StationID(MultiRegionJsonObject(it).long("station"))
                }
                val feederTrips = obj.optional("feederTrips")?.let(MultiRegionJson::asLong) ?: 0L
                val feederMinutes = obj.optional("feederMinutes")?.let(MultiRegionJson::asLong) ?: 0L
                return FerryRouteRecord(
                    id = id,
                    transferStation = transferStation,
                    feederTrips = feederTrips,
                    feederMinutes = feederMinutes,
                    raw = json,
                )
            }
        }
    }

    /** Air route record preserving JSON for round-trip fidelity. */
    data class AirRouteRecord(
        val id: Long,
        val raw: JsonValue,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = raw

        companion object {
            fun fromJson(json: JsonValue): AirRouteRecord {
                val obj = MultiRegionJsonObject(json)
                return AirRouteRecord(id = obj.long("id"), raw = json)
            }
        }
    }

    // endregion

    // region Stage V3 traffic plan types

    /** One point of a service in a traffic plan (`GameWorld.TrafficPoint`). */
    data class TrafficPoint(
        val station: StationID,
        val stop: Int,
        val cycle: Long,
        val arrival: Long = 0L,
        val departure: Long = 0L,
        val calls: Boolean,
        val berth: RouteFollowingEngine.Berth? = null,
        val distance: Long = 0L,
        val onward: Long = 0L,
    )

    /** One service in a traffic plan (`GameWorld.TrafficService`). */
    data class TrafficService(
        val train: Train,
        val points: List<TrafficPoint>,
    )

    /** One derived scheduled wait (`ScheduledTrafficWait`). */
    data class ScheduledTrafficWait(
        val train: TrainID,
        val station: StationID,
        val stop: Int,
        val cycle: Long,
        val other: TrainID,
        val otherStop: Int,
        val otherCycle: Long,
        val kind: Kind = Kind.MEET,
        val departure: GameTime = GameTime.ZERO,
        val clearance: Long = 0L,
        val hold: Long? = null,
    ) {
        enum class Kind(val rawValue: String) {
            MEET("meet"),
            OVERTAKE("overtake"),
        }
    }

    /** Minimal traffic plan read by `recordTrafficVisits` (`GameWorld.TrafficPlan`). */
    data class TrafficPlan(
        val services: List<TrafficService> = emptyList(),
        val waits: List<ScheduledTrafficWait> = emptyList(),
    )

    // endregion

    // region GameWorld state

    /**
     * Authoritative game world state (`GameWorld`, `Sources/GameCore/World/GameWorld.swift`).
     *
     * Mirrors every stored property and default value of Swift `GameWorld`.
     * Call [deepCopy] for an independent value snapshot before atomic commands.
     */
    class GameWorld(
        var bounds: CatalogWorldBounds,
        var economy: GameEconomy,
        var clock: GameClock = GameClock(),
        var stations: MutableList<Station> = mutableListOf(),
        var trains: MutableList<Train> = mutableListOf(),
        var lines: MutableList<ServiceLine> = mutableListOf(),
        var serviceDay: ServiceDay = ServiceDay.STANDARD,
        var network: RailwayNetworkEngine.RailwayNetwork = RailwayNetworkEngine.RailwayNetwork(),
        var isTrafficControlEnabled: Boolean = false,
        var passengers: MutableList<StationPassengers> = mutableListOf(),
        var riders: MutableList<BoardingEngine.TrainRiders> = mutableListOf(),
        var passengerRoutingMode: PaxJourneyRoutingMode = PaxJourneyRoutingMode.DIRECT,
        var weeklyDemand: Boolean = false,
        var busSubsidies: Boolean = false,
        var busSatisfactionFeedback: Boolean = false,
        var transitDisruptions: Boolean = false,
        var tidalDemand: Boolean = false,
        var passengerPatience: Boolean = false,
        var annualTaxes: Boolean = false,
        var modeShift: ModeShift? = null,
        var demandEvents: DemandEventSchedule? = null,
        var disruptions: HolidayDisruptions? = null,
        var townGrowth: TownGrowth? = null,
        var passengerRouteBalances: MutableList<PaxJourneyRouteBalance> = mutableListOf(),
        var accounts: CompanyAccounts = CompanyAccounts(),
        var geoAnchor: GeoAnchor? = null,
        var geoAnchorBounds: CatalogWorldBounds? = null,
        var land: CityLand = CityLand(),
        var landBlocks: MutableList<LandBlock>? = null,
        var landDemand: Boolean = false,
        var distanceDemand: Boolean = false,
        var farDemand: Boolean = false,
        var doorCrowding: Boolean = false,
        var keepLeft: Boolean = false,
        var switchInterlocking: Boolean = false,
        var switchLies: MutableMap<TrackNodeID, SwitchLie> = LinkedHashMap(),
        var realisticOperation: Boolean = false,
        var blockSections: Boolean = false,
        var curveSpeedLimits: Boolean = false,
        var realCarLengths: Boolean = false,
        var spacingAllowances: MutableMap<TrainID, DepotEngine.SpacingAllowance> = LinkedHashMap(),
        var passesHeldTrains: Boolean = false,
        var flexDispatch: Boolean = false,
        var rollingStockEconomics: Boolean = false,
        var lineAccounts: LineAccounts? = null,
        var tripLog: MutableList<TrainTrip> = mutableListOf(),
        var tourism: Tourism? = null,
        var driving: DrivingRecord? = null,
        var cityRequests: CityRequests? = null,
        var worldExtrasBox: WorldExtrasBox? = null,
        var outsideConnections: Boolean = false,
        var realTransfers: Boolean = false,
        var acquisitions: MutableList<LineAcquisitionEngine.LineAcquisition> = mutableListOf(),
        var leftTrack: MutableList<LineAcquisitionEngine.LeftTrack> = mutableListOf(),
        var quadTrackBindings: MutableList<QuadTrackBindingEngine.QuadTrackBinding> = mutableListOf(),
        var roads: RoadGrid? = null,
        var busRoutes: MutableList<BusRouteRecord> = mutableListOf(),
        var nextBusRouteID: Long = 1L,
        var cableways: MutableList<CablewayRecord> = mutableListOf(),
        var nextCablewayID: Long = 1L,
        var ferryRoutes: MutableList<FerryRouteRecord> = mutableListOf(),
        var nextFerryRouteID: Long = 1L,
        var airports: MutableList<AirportEngine.Airport> = mutableListOf(),
        var airRoutes: MutableList<AirRouteRecord> = mutableListOf(),
        var nextAirRouteID: Long = 1L,
        var coachStops: MutableList<CoachEngine.Stop> = mutableListOf(),
        var playerMelodies: MutableList<PlayerMelMelody> = mutableListOf(),
        var nextPlayerMelodyID: Long = 1L,
        var cityDemand: CityDemand? = null,
        var freight: FreightEngine.State? = null,
        var cityFootprints: Boolean = false,
        var areaBuyOut: Boolean = false,
        var cityBuildings: Boolean = false,
        var buildings: CityBuildings = CityBuildings.EMPTY,
        var transferGroups: MutableList<TransferGroup> = mutableListOf(),
        var placedBuildings: MutableList<PlacedBldg> = mutableListOf(),
        var zones: Zoning = Zoning(),
        var terrain: LandBlockTerrain = LandBlockTerrain(),
        var landLocations: LandLocations = LandLocations.EMPTY,
        var ground: Ground = Ground.FLAT,
        var scenario: GameGoalScenarioState? = null,
        var careerGoal: CareerGoalState? = null,
        var mapExpansion: MapExpansion? = null,
        var wholeMapOpen: Boolean = false,
        var misbuildRefundLedger: MisbuildRefundLedger = MisbuildRefundLedger(),
        var trackEditDepth: Int = 0,
        var nextStationID: Long = 1L,
        var nextTrainID: Long = 1L,
        var nextLineID: Long = 1L,
        var nextTransferGroupID: Long = 1L,
        var nextPlacedBuildingID: Long = 1L,
    ) {
        /** Non-game-state cache epoch counters for test observability of cache clears. */
        var passengerPlanResets: Int = 0
            internal set
        var passengerRouteMemoResets: Int = 0
            internal set
        var routeMemoResets: Int = 0
            internal set

        /** Deeper economy state via canonical [worldExtrasBox] (`GameWorld.economyDepthState`). */
        var economyDepthState: EconomyDepth?
            get() = worldExtrasBox?.economyDepth
            set(value) {
                worldExtrasBox = WorldExtrasBox.make(economyDepth = value, ruleModifiers = ruleModifiers, underground = underground)
            }

        /** Rule modifiers via canonical [worldExtrasBox] (`GameWorld.ruleModifiers`). */
        var ruleModifiers: WorldRuleModifiers
            get() = worldExtrasBox?.ruleModifiers ?: WorldRuleModifiers.STANDARD
            set(value) {
                worldExtrasBox = WorldExtrasBox.make(
                    economyDepth = worldExtrasBox?.economyDepth,
                    ruleModifiers = value,
                    underground = underground,
                )
                misbuildRefundLedger = misbuildRefundLedger.prune(
                    now = clock.now.seconds,
                    window = value.misbuildRefundWindowSeconds,
                )
            }

        /** What is built underground via canonical [worldExtrasBox] (`GameWorld.underground`, decision 1854). */
        var underground: UndergroundLedger
            get() = worldExtrasBox?.underground ?: UndergroundLedger.EMPTY
            set(value) {
                worldExtrasBox = WorldExtrasBox.make(economyDepth = economyDepthState, ruleModifiers = ruleModifiers, underground = value)
            }

        /** Charged construction costs under current [ruleModifiers] (`GameWorld.chargedCosts`). */
        val chargedCosts: WorldRuleConstructionCosts
            get() = ruleModifiers.chargedCosts(economy.costs)

        /** Era's first train type in a scenario with era types (`GameWorld.eraTrainType`). */
        val eraTrainType: TrainType?
            get() = scenario?.scenario?.trainTypes?.firstOrNull()?.let(TrainType::fromRollingStockType)

        /** Upper exclusive bound on line IDs handed out (`GameWorld.lineIDsHandedOut`). */
        val lineIDsHandedOut: Long get() = nextLineID

        fun clearPassengerPlan() {
            passengerPlanResets += 1
        }

        fun clearRouteCaches() {
            passengerPlanResets += 1
            passengerRouteMemoResets += 1
            routeMemoResets += 1
        }

        /** Deep independent value copy matching Swift `struct GameWorld` value semantics. */
        fun deepCopy(): GameWorld = GameWorld(
            bounds = bounds,
            economy = economy,
            clock = clock,
            stations = stations.toMutableList(),
            trains = trains.toMutableList(),
            lines = lines.map { it.deepCopy() }.toMutableList(),
            serviceDay = serviceDay,
            network = network.copy(),
            isTrafficControlEnabled = isTrafficControlEnabled,
            passengers = passengers.toMutableList(),
            riders = riders.toMutableList(),
            passengerRoutingMode = passengerRoutingMode,
            weeklyDemand = weeklyDemand,
            busSubsidies = busSubsidies,
            busSatisfactionFeedback = busSatisfactionFeedback,
            transitDisruptions = transitDisruptions,
            tidalDemand = tidalDemand,
            passengerPatience = passengerPatience,
            annualTaxes = annualTaxes,
            modeShift = modeShift,
            demandEvents = demandEvents,
            disruptions = disruptions,
            townGrowth = townGrowth,
            passengerRouteBalances = passengerRouteBalances.toMutableList(),
            accounts = accounts,
            geoAnchor = geoAnchor,
            geoAnchorBounds = geoAnchorBounds,
            land = land,
            landBlocks = landBlocks?.toMutableList(),
            landDemand = landDemand,
            distanceDemand = distanceDemand,
            farDemand = farDemand,
            doorCrowding = doorCrowding,
            keepLeft = keepLeft,
            switchInterlocking = switchInterlocking,
            switchLies = LinkedHashMap(switchLies),
            realisticOperation = realisticOperation,
            blockSections = blockSections,
            curveSpeedLimits = curveSpeedLimits,
            realCarLengths = realCarLengths,
            spacingAllowances = LinkedHashMap(spacingAllowances),
            passesHeldTrains = passesHeldTrains,
            flexDispatch = flexDispatch,
            rollingStockEconomics = rollingStockEconomics,
            lineAccounts = lineAccounts,
            tripLog = tripLog.toMutableList(),
            tourism = tourism,
            driving = driving,
            cityRequests = cityRequests,
            worldExtrasBox = worldExtrasBox,
            outsideConnections = outsideConnections,
            realTransfers = realTransfers,
            acquisitions = acquisitions.toMutableList(),
            leftTrack = leftTrack.toMutableList(),
            quadTrackBindings = quadTrackBindings.toMutableList(),
            roads = roads,
            busRoutes = busRoutes.toMutableList(),
            nextBusRouteID = nextBusRouteID,
            cableways = cableways.toMutableList(),
            nextCablewayID = nextCablewayID,
            ferryRoutes = ferryRoutes.toMutableList(),
            nextFerryRouteID = nextFerryRouteID,
            airports = airports.toMutableList(),
            airRoutes = airRoutes.toMutableList(),
            nextAirRouteID = nextAirRouteID,
            coachStops = coachStops.toMutableList(),
            playerMelodies = playerMelodies.toMutableList(),
            nextPlayerMelodyID = nextPlayerMelodyID,
            cityDemand = cityDemand,
            freight = freight,
            cityFootprints = cityFootprints,
            areaBuyOut = areaBuyOut,
            cityBuildings = cityBuildings,
            buildings = buildings,
            transferGroups = transferGroups.toMutableList(),
            placedBuildings = placedBuildings.toMutableList(),
            zones = zones,
            terrain = terrain,
            landLocations = landLocations,
            ground = ground,
            scenario = scenario,
            careerGoal = careerGoal,
            mapExpansion = mapExpansion,
            wholeMapOpen = wholeMapOpen,
            misbuildRefundLedger = misbuildRefundLedger,
            trackEditDepth = trackEditDepth,
            nextStationID = nextStationID,
            nextTrainID = nextTrainID,
            nextLineID = nextLineID,
            nextTransferGroupID = nextTransferGroupID,
            nextPlacedBuildingID = nextPlacedBuildingID,
        )

        /** Replaces every stored property of `this` from [other] (atomic Swift `self = after`). */
        fun assignFrom(other: GameWorld) {
            bounds = other.bounds
            economy = other.economy
            clock = other.clock
            stations = other.stations
            trains = other.trains
            lines = other.lines
            serviceDay = other.serviceDay
            network = other.network
            isTrafficControlEnabled = other.isTrafficControlEnabled
            passengers = other.passengers
            riders = other.riders
            passengerRoutingMode = other.passengerRoutingMode
            weeklyDemand = other.weeklyDemand
            busSubsidies = other.busSubsidies
            busSatisfactionFeedback = other.busSatisfactionFeedback
            transitDisruptions = other.transitDisruptions
            tidalDemand = other.tidalDemand
            passengerPatience = other.passengerPatience
            annualTaxes = other.annualTaxes
            modeShift = other.modeShift
            demandEvents = other.demandEvents
            disruptions = other.disruptions
            townGrowth = other.townGrowth
            passengerRouteBalances = other.passengerRouteBalances
            accounts = other.accounts
            geoAnchor = other.geoAnchor
            geoAnchorBounds = other.geoAnchorBounds
            land = other.land
            landBlocks = other.landBlocks
            landDemand = other.landDemand
            distanceDemand = other.distanceDemand
            farDemand = other.farDemand
            doorCrowding = other.doorCrowding
            keepLeft = other.keepLeft
            switchInterlocking = other.switchInterlocking
            switchLies = other.switchLies
            realisticOperation = other.realisticOperation
            blockSections = other.blockSections
            curveSpeedLimits = other.curveSpeedLimits
            realCarLengths = other.realCarLengths
            spacingAllowances = other.spacingAllowances
            passesHeldTrains = other.passesHeldTrains
            flexDispatch = other.flexDispatch
            rollingStockEconomics = other.rollingStockEconomics
            lineAccounts = other.lineAccounts
            tripLog = other.tripLog
            tourism = other.tourism
            driving = other.driving
            cityRequests = other.cityRequests
            worldExtrasBox = other.worldExtrasBox
            outsideConnections = other.outsideConnections
            realTransfers = other.realTransfers
            acquisitions = other.acquisitions
            leftTrack = other.leftTrack
            quadTrackBindings = other.quadTrackBindings
            roads = other.roads
            busRoutes = other.busRoutes
            nextBusRouteID = other.nextBusRouteID
            cableways = other.cableways
            nextCablewayID = other.nextCablewayID
            ferryRoutes = other.ferryRoutes
            nextFerryRouteID = other.nextFerryRouteID
            airports = other.airports
            airRoutes = other.airRoutes
            nextAirRouteID = other.nextAirRouteID
            coachStops = other.coachStops
            playerMelodies = other.playerMelodies
            nextPlayerMelodyID = other.nextPlayerMelodyID
            cityDemand = other.cityDemand
            freight = other.freight
            cityFootprints = other.cityFootprints
            areaBuyOut = other.areaBuyOut
            cityBuildings = other.cityBuildings
            buildings = other.buildings
            transferGroups = other.transferGroups
            placedBuildings = other.placedBuildings
            zones = other.zones
            terrain = other.terrain
            landLocations = other.landLocations
            ground = other.ground
            scenario = other.scenario
            careerGoal = other.careerGoal
            mapExpansion = other.mapExpansion
            wholeMapOpen = other.wholeMapOpen
            misbuildRefundLedger = other.misbuildRefundLedger
            trackEditDepth = other.trackEditDepth
            nextStationID = other.nextStationID
            nextTrainID = other.nextTrainID
            nextLineID = other.nextLineID
            nextTransferGroupID = other.nextTransferGroupID
            nextPlacedBuildingID = other.nextPlacedBuildingID
        }

        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is GameWorld) return false
            return bounds == other.bounds &&
                stations == other.stations &&
                trains == other.trains &&
                lines == other.lines &&
                serviceDay == other.serviceDay &&
                clock == other.clock &&
                economy == other.economy &&
                network == other.network &&
                isTrafficControlEnabled == other.isTrafficControlEnabled &&
                passengers == other.passengers &&
                riders == other.riders &&
                passengerRoutingMode == other.passengerRoutingMode &&
                weeklyDemand == other.weeklyDemand &&
                busSubsidies == other.busSubsidies &&
                busSatisfactionFeedback == other.busSatisfactionFeedback &&
                transitDisruptions == other.transitDisruptions &&
                tidalDemand == other.tidalDemand &&
                passengerPatience == other.passengerPatience &&
                annualTaxes == other.annualTaxes &&
                modeShift == other.modeShift &&
                demandEvents == other.demandEvents &&
                disruptions == other.disruptions &&
                townGrowth == other.townGrowth &&
                passengerRouteBalances == other.passengerRouteBalances &&
                accounts == other.accounts &&
                geoAnchor == other.geoAnchor &&
                geoAnchorBounds == other.geoAnchorBounds &&
                land == other.land &&
                landBlocks == other.landBlocks &&
                landDemand == other.landDemand &&
                distanceDemand == other.distanceDemand &&
                farDemand == other.farDemand &&
                doorCrowding == other.doorCrowding &&
                keepLeft == other.keepLeft &&
                switchInterlocking == other.switchInterlocking &&
                switchLies == other.switchLies &&
                realisticOperation == other.realisticOperation &&
                blockSections == other.blockSections &&
                curveSpeedLimits == other.curveSpeedLimits &&
                realCarLengths == other.realCarLengths &&
                spacingAllowances == other.spacingAllowances &&
                passesHeldTrains == other.passesHeldTrains &&
                flexDispatch == other.flexDispatch &&
                rollingStockEconomics == other.rollingStockEconomics &&
                lineAccounts == other.lineAccounts &&
                tripLog == other.tripLog &&
                tourism == other.tourism &&
                driving == other.driving &&
                cityRequests == other.cityRequests &&
                worldExtrasBox == other.worldExtrasBox &&
                outsideConnections == other.outsideConnections &&
                realTransfers == other.realTransfers &&
                acquisitions == other.acquisitions &&
                leftTrack == other.leftTrack &&
                quadTrackBindings == other.quadTrackBindings &&
                roads == other.roads &&
                busRoutes == other.busRoutes &&
                nextBusRouteID == other.nextBusRouteID &&
                cableways == other.cableways &&
                nextCablewayID == other.nextCablewayID &&
                ferryRoutes == other.ferryRoutes &&
                nextFerryRouteID == other.nextFerryRouteID &&
                airports == other.airports &&
                airRoutes == other.airRoutes &&
                nextAirRouteID == other.nextAirRouteID &&
                coachStops == other.coachStops &&
                playerMelodies == other.playerMelodies &&
                nextPlayerMelodyID == other.nextPlayerMelodyID &&
                cityDemand == other.cityDemand &&
                freight == other.freight &&
                cityFootprints == other.cityFootprints &&
                areaBuyOut == other.areaBuyOut &&
                cityBuildings == other.cityBuildings &&
                buildings == other.buildings &&
                transferGroups == other.transferGroups &&
                placedBuildings == other.placedBuildings &&
                zones == other.zones &&
                terrain == other.terrain &&
                landLocations == other.landLocations &&
                ground == other.ground &&
                scenario == other.scenario &&
                careerGoal == other.careerGoal &&
                mapExpansion == other.mapExpansion &&
                wholeMapOpen == other.wholeMapOpen &&
                misbuildRefundLedger == other.misbuildRefundLedger &&
                trackEditDepth == other.trackEditDepth &&
                nextStationID == other.nextStationID &&
                nextTrainID == other.nextTrainID &&
                nextLineID == other.nextLineID &&
                nextTransferGroupID == other.nextTransferGroupID &&
                nextPlacedBuildingID == other.nextPlacedBuildingID
        }

        override fun hashCode(): Int {
            var h = bounds.hashCode()
            h = 31 * h + stations.hashCode()
            h = 31 * h + trains.hashCode()
            h = 31 * h + lines.hashCode()
            h = 31 * h + clock.hashCode()
            h = 31 * h + economy.hashCode()
            h = 31 * h + network.hashCode()
            h = 31 * h + nextStationID.hashCode()
            h = 31 * h + nextTrainID.hashCode()
            h = 31 * h + nextLineID.hashCode()
            return h
        }
    }

    // endregion

    // region External cross-module hooks

    /**
     * Cross-module GameCore rules defined outside `GameWorld.swift` (land
     * demand, passenger release/abandonment, route search, journey checks,
     * subsystem invariant validators). [DefaultOps] delegates every ported rule
     * directly to the existing Android engines on `main`.
     */
    interface ExternalOps {
        fun abandonUnservedPassengers(world: GameWorld) {}
        fun refreshLandDemand(world: GameWorld) {}
        fun hasLineJourney(world: GameWorld, line: ServiceLine, service: Int, direction: RingDirection = RingDirection.INNER): Boolean = false
        fun lineJourneyEdges(world: GameWorld, line: ServiceLine, service: Int, direction: RingDirection = RingDirection.INNER): Set<TrackEdgeID>? = null
        fun abandonPassengersWaitingAt(world: GameWorld, stationId: StationID) {}
        fun abandonRiders(world: GameWorld, trainId: TrainID) {}
        fun reindexPassengerJourneys(world: GameWorld, lineId: LineID, removingPattern: Int) {}
        fun sendAwayPassengersWaitingForNoTrip(world: GameWorld) {}
        fun logArrival(world: GameWorld, trainIndex: Int) {}
        fun interruptTrip(world: GameWorld, trainId: TrainID) {}
        fun clearPlacedBuildings(world: GameWorld, cleared: List<PlacedBldg>) {
            val ids = cleared.mapTo(HashSet()) { it.id }
            world.placedBuildings.removeAll { it.id in ids }
        }
        fun routeNeedsOps(world: GameWorld): RouteNeedsEngine.Ops = DefaultRouteNeedsOps
        fun canBuildRunCurve(run: ServiceDwellRun, performance: TrainPerformance): Boolean = true

        // Subsystem invariant validators called from `GameWorld.invariantViolation()`
        fun tripLogProblem(world: GameWorld): String? = null
        fun acquisitionsProblem(world: GameWorld): String? = null
        fun transferGroupProblem(world: GameWorld): String? = null
        fun placedBuildingProblem(world: GameWorld): String? = null
        fun misbuildRefundProblem(world: GameWorld): String? = null
        fun freightProblem(world: GameWorld): String? = null
        fun tourismProblem(world: GameWorld): String? = null
        fun drivingProblem(world: GameWorld): String? = null
        fun cityRequestsProblem(world: GameWorld): String? = null
        fun economyDepthProblem(world: GameWorld): String? = null
        fun passengerProblem(world: GameWorld): String? = null
        fun riderProblem(world: GameWorld): String? = null
        fun accountsProblem(world: GameWorld): String? = null
        fun scenarioProblem(world: GameWorld): String? = null
        fun careerGoalProblem(world: GameWorld): String? = null
        fun demandEventProblem(world: GameWorld): String? = null
        fun townGrowthProblem(world: GameWorld): String? = null
        fun mapGrowthProblem(world: GameWorld): String? = null
        fun landProblem(world: GameWorld): String? = null
        fun landBlocksProblem(world: GameWorld): String? = null
        fun buildingProblem(world: GameWorld): String? = null
        fun zonesProblem(world: GameWorld): String? = null
        fun landLocationsProblem(world: GameWorld): String? = null
        fun terrainProblem(world: GameWorld): String? = null
        fun groundProblem(world: GameWorld): String? = null
        fun mapExpansionProblem(world: GameWorld): String? = null
        fun roadsProblem(world: GameWorld): String? = null
        fun busRoutesProblem(world: GameWorld): String? = null
        fun cablewaysProblem(world: GameWorld): String? = null
        fun ferryRoutesProblem(world: GameWorld): String? = null
        fun airportsProblem(world: GameWorld): String? = null
        fun airRoutesProblem(world: GameWorld): String? = null
        fun coachStopsProblem(world: GameWorld): String? = null
        fun playerMelodiesProblem(world: GameWorld): String? = null
    }

    private object DefaultRouteNeedsOps : RouteNeedsEngine.Ops

    /** Default [ExternalOps] wired directly to the ported Android engines on `main`. */
    open class DefaultOps : ExternalOps {
        override fun abandonUnservedPassengers(world: GameWorld) {
            GameWorldOperationsEngine.releaseTrainsThatCannotClimb(world, this)
            world.clearPassengerPlan()
        }

        override fun clearPlacedBuildings(world: GameWorld, cleared: List<PlacedBldg>) {
            if (cleared.isEmpty()) return
            val cost = clearingCost(world, cleared)
            if (cost > Money.ZERO) {
                world.economy = world.economy.settled(Money(Math.negateExact(cost.amount)))
            }
            val ids = cleared.mapTo(HashSet()) { it.id }
            world.placedBuildings.removeAll { it.id in ids }
            for (building in cleared) {
                demolishAsset(world, MisbuildRefundLedger.Kind.BUILDING, BuildingSaleAssetKind.BUILDING, building.id)
            }
        }

        override fun abandonPassengersWaitingAt(world: GameWorld, stationId: StationID) {
            val idx = world.passengers.indexOfFirst { it.station == stationId.rawValue }
            if (idx < 0) return
            val departure = world.passengers[idx].abandonGroups { false }
            world.passengers[idx] = departure.record
            for (group in departure.left) {
                val origin = group.journey?.origin ?: stationId.rawValue
                val oIdx = world.passengers.indexOfFirst { it.station == origin }
                if (oIdx >= 0) {
                    val rec = world.passengers[oIdx]
                    world.passengers[oIdx] = rec.with(abandoned = Math.addExact(rec.abandoned, group.count))
                }
            }
            if (world.passengers[idx].isEmpty) world.passengers.removeAt(idx)
        }

        override fun abandonRiders(world: GameWorld, trainId: TrainID) {
            val idx = world.riders.indexOfFirst { it.train == trainId.rawValue }
            if (idx < 0) return
            val removed = world.riders.removeAt(idx)
            for (group in removed.groups) {
                val oIdx = world.passengers.indexOfFirst { it.station == group.origin }
                if (oIdx >= 0) {
                    val rec = world.passengers[oIdx]
                    world.passengers[oIdx] = rec.with(abandoned = Math.addExact(rec.abandoned, group.count))
                }
            }
        }

        override fun reindexPassengerJourneys(world: GameWorld, lineId: LineID, removingPattern: Int) {
            for (i in world.passengers.indices.reversed()) {
                val dep = world.passengers[i].reindexJourneys(lineId.rawValue, removingPattern.toLong())
                world.passengers[i] = dep.record
                for (group in dep.left) {
                    val origin = group.journey?.origin ?: world.passengers[i].station
                    val oIdx = world.passengers.indexOfFirst { it.station == origin }
                    if (oIdx >= 0) {
                        val rec = world.passengers[oIdx]
                        world.passengers[oIdx] = rec.with(abandoned = Math.addExact(rec.abandoned, group.count))
                    }
                }
                if (world.passengers[i].isEmpty) world.passengers.removeAt(i)
            }
        }

        override fun tripLogProblem(world: GameWorld): String? {
            if (world.tripLog.isEmpty()) return null
            if (world.lineAccounts == null) return "The trip log is kept only with line accounts on."
            return TrainTripsEngine.problem(log = TrainTripsLog(world.tripLog), next = world.nextTrainID)
        }

        override fun acquisitionsProblem(world: GameWorld): String? =
            LineAcquisitionEngine.acquisitionsProblem(
                LineAcquisitionEngine.WorldSnapshot(
                    acquisitions = world.acquisitions,
                    leftTrack = world.leftTrack,
                    lines = world.lines.map {
                        LineAcquisitionEngine.LineSnapshot(
                            id = it.id.rawValue,
                            runCount = it.runs.size,
                            runDays = it.runDays,
                        )
                    },
                    lineIDsHandedOut = world.nextLineID,
                    nextBusRouteID = world.nextBusRouteID,
                    standingEdges = world.network.edges.mapTo(HashSet()) { it.id },
                    nextEdgeNumber = world.network.nextEdgeNumber,
                ),
            )

        override fun transferGroupProblem(world: GameWorld): String? =
            TransferGroupEngine.problem(
                TransferGroupWorld(
                    stations = world.stations.mapTo(HashSet()) { it.id.rawValue },
                    groups = world.transferGroups,
                    nextID = world.nextTransferGroupID,
                ),
            )

        override fun placedBuildingProblem(world: GameWorld): String? =
            PlacedBuildingEngine.problem(
                placed = world.placedBuildings,
                nextID = world.nextPlacedBuildingID,
                bounds = world.bounds,
            )

        override fun misbuildRefundProblem(world: GameWorld): String? =
            MisbuildRefundEngine.problem(
                ledger = world.misbuildRefundLedger,
                now = world.clock.now.seconds,
            ) { kind, owner ->
                when (kind) {
                    MisbuildRefundLedger.Kind.TRACK -> world.network.edge(TrackEdgeID.edge(owner)) != null
                    MisbuildRefundLedger.Kind.STATION -> station(world, StationID(owner)) != null
                    MisbuildRefundLedger.Kind.BUILDING -> world.placedBuildings.any { it.id == owner }
                }
            }

        override fun careerGoalProblem(world: GameWorld): String? =
            CareerGoalEngine.problem(world.careerGoal, world.clock.now)

        override fun townGrowthProblem(world: GameWorld): String? =
            TownGrowthEngine.problem(world.townGrowth, world.stations.mapTo(HashSet()) { it.id.rawValue })

        override fun mapGrowthProblem(world: GameWorld): String? =
            MapGrowthEngine.problem(
                MapRulesWorld(
                    bounds = world.bounds,
                    geoAnchor = world.geoAnchor,
                    geoAnchorBounds = world.geoAnchorBounds,
                    mapExpansion = world.mapExpansion,
                    wholeMapOpen = world.wholeMapOpen,
                ),
            )

        override fun landProblem(world: GameWorld): String? = world.land.problem(world.bounds)

        override fun landBlocksProblem(world: GameWorld): String? {
            val blocks = world.landBlocks ?: return null
            if (!LandBlocksEngine.isAscending(blocks) || !blocks.all { LandBlocksEngine.contains(world.bounds, it) }) {
                return "Land blocks must lie in the world, in order, once each."
            }
            val blockSet = blocks.toSet()
            if (!world.land.cells.all { LandBlock.ofCell(it.row, it.column) in blockSet }) {
                return "Land lies outside the blocks read."
            }
            return null
        }

        override fun buildingProblem(world: GameWorld): String? {
            if (!world.cityBuildings) {
                return if (world.buildings.isEmpty) null else "City buildings exist while city buildings are off."
            }
            val landCells = world.land.cells.map { cell ->
                CityBuildingLandCell(
                    row = cell.row,
                    column = cell.column,
                    use = CityBuildingUse.entries[cell.use.ordinal],
                    residents = cell.residents,
                    jobs = cell.jobs,
                )
            }
            return world.buildings.problem(landCells)
        }

        override fun zonesProblem(world: GameWorld): String? = world.zones.problem(world.bounds)

        override fun landLocationsProblem(world: GameWorld): String? =
            world.landLocations.problem(world.bounds)

        override fun terrainProblem(world: GameWorld): String? =
            TerrainEngine.terrainProblem(
                TerrainWorld(
                    bounds = world.bounds,
                    terrain = world.terrain,
                    land = world.land,
                    landBlocks = world.landBlocks,
                ),
            )

        override fun groundProblem(world: GameWorld): String? = world.ground.problem(world.bounds)

        override fun mapExpansionProblem(world: GameWorld): String? {
            val expansion = world.mapExpansion ?: return null
            return MapExpansionEngine.problem(
                MapRulesWorld(
                    bounds = world.bounds,
                    mapExpansion = expansion,
                    wholeMapOpen = world.wholeMapOpen,
                    stations = world.stations.map { DistanceDemandStation(id = it.id.rawValue, point = it.point) },
                    trackNodes = world.network.nodes.map { it.position.plan },
                    trackLines = world.network.edges.map { e -> world.network.geometry(e.id)?.points?.map { it.plan } },
                    placedBuildings = world.placedBuildings.map { b ->
                        BuildingSalePlacedBuilding(
                            id = b.id,
                            kind = b.kind,
                            centre = CityPlanPoint(b.centre.x, b.centre.y),
                            residents = b.residents,
                            jobs = b.jobs,
                            buildingCost = b.buildingCost,
                            landCost = b.landCost,
                        )
                    },
                ),
                expansion,
            )
        }

        override fun roadsProblem(world: GameWorld): String? =
            world.roads?.problem(world.bounds)

        override fun playerMelodiesProblem(world: GameWorld): String? =
            PlayerMelodyEngine.problem(
                PlayerMelWorld(
                    playerMelodies = world.playerMelodies,
                    nextPlayerMelodyID = world.nextPlayerMelodyID,
                    stations = world.stations.map { PlayerMelStation(id = it.id.rawValue, playerMelody = it.playerMelody) },
                    lines = world.lines.map {
                        PlayerMelLine(
                            id = it.id.rawValue,
                            outboundMelody = it.outboundMelody?.toPlayerMel(),
                            inboundMelody = it.inboundMelody?.toPlayerMel(),
                        )
                    },
                ),
            )

        companion object {
            val INSTANCE = DefaultOps()
        }
    }

    // endregion

    // region Core queries & helpers

    /** Binary search over `world.stations` (ascending ID, `GameWorld.station(id:)`). */
    fun station(world: GameWorld, id: StationID): Station? {
        val stations = world.stations
        var low = 0
        var high = stations.size
        while (low < high) {
            val middle = (low + high) ushr 1
            if (stations[middle].id < id) low = middle + 1 else high = middle
        }
        return if (low < stations.size && stations[low].id == id) stations[low] else null
    }

    /**
     * Nearest station whose location lies within [reach] world units of [point],
     * exact squared distance, lowest numbered on tie (`GameWorld.station(near:within:)`).
     */
    fun stationNear(world: GameWorld, point: CatalogPlanPoint, within: Long): Station? {
        if (within < 0L || !WorldCoordPlanPoints.isWithinLimits(point) || within > WorldCoordinate.LIMIT) return null
        val reachSquared = Math.multiplyExact(within, within)
        var bestStation: Station? = null
        var bestSquared = 0L
        for (station in world.stations) {
            val loc = station.location
            val dx = Math.subtractExact(loc.x, point.x)
            val dy = Math.subtractExact(loc.y, point.y)
            val absDx = if (dx < 0L) Math.negateExact(dx) else dx
            val absDy = if (dy < 0L) Math.negateExact(dy) else dy
            if (absDx > within || absDy > within) continue
            val squared = Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
            if (squared <= reachSquared && (bestStation == null || squared < bestSquared)) {
                bestStation = station
                bestSquared = squared
            }
        }
        return bestStation
    }

    /** O(1) fast guess for train index (`GameWorld.trainIndexFast(of:)`, decision 1199). */
    fun trainIndexFast(world: GameWorld, id: TrainID): Int? {
        val raw = id.rawValue
        if (raw >= 1L && raw <= world.trains.size.toLong()) {
            val guess = (raw - 1L).toInt()
            if (world.trains[guess].id == id) return guess
        }
        val idx = world.trains.indexOfFirst { it.id == id }
        return if (idx >= 0) idx else null
    }

    /** The train with [id], or `null` (`GameWorld.train(id:)`). */
    fun train(world: GameWorld, id: TrainID): Train? = trainIndexFast(world, id)?.let { world.trains[it] }

    /** The line with [id], or `null` (`GameWorld.line(id:)`). */
    fun line(world: GameWorld, id: LineID): ServiceLine? = world.lines.firstOrNull { it.id == id }

    /** Platforms of station [id] on the network (`GameWorld.trackPlatforms(of:)`). */
    fun trackPlatforms(world: GameWorld, id: StationID): List<TrackPlatform> = world.network.platformsOf(id)

    /** Line train [id] is assigned to, or `null` (`GameWorld.assignedLine(of:)`). */
    fun assignedLine(world: GameWorld, id: TrainID): LineID? =
        world.lines.firstOrNull { line ->
            (0 until line.serviceCount).any { service -> id in line.trainsOfService(service) }
        }?.id

    /** Pattern index train [id] is assigned to, or `null` (`GameWorld.assignedPattern(of:)`). */
    fun assignedPattern(world: GameWorld, id: TrainID): Int? {
        for (line in world.lines) {
            val idx = line.patterns.indexOfFirst { id in it.trains }
            if (idx >= 0) return idx
        }
        return null
    }

    /** Lines sharing a connected track component with station [id] (`GameWorld.linesOnTrack(of:)`, decision 1896). */
    fun linesOnTrack(world: GameWorld, id: StationID): List<ServiceLine> {
        if (world.lines.isEmpty() || world.network.platformsOf(id).isEmpty()) return emptyList()
        val pieces = TrackPieces(toTrackPiecesNetwork(world.network))
        val taken = pieces.pieces(id.rawValue)
        return world.lines.filter { line ->
            val linePieces = pieces.pieces(TrackPiecesLine(stops = line.stops.map { it.rawValue }))
            linePieces.any { piece -> piece in taken }
        }
    }

    /** Ground height at [point]: 0 in a world without ground, else `ground.height(point)` (`GameWorld.groundHeight(at:)`). */
    fun groundHeight(world: GameWorld, point: CatalogPlanPoint): Long? =
        if (!world.ground.isMapped) 0L else world.ground.height(point)

    /** Whether the company owns the ground at [point] (`GameWorld.ownsGround(at:)`, decision 160). */
    fun ownsGround(world: GameWorld, point: CatalogPlanPoint): Boolean {
        val expansion = world.mapExpansion ?: return true
        return MapExpansion.tile(point) in expansion.owned
    }

    /** First map tile along [points] not owned by the company (`GameWorld.firstTileNotOwned(along:)`). */
    fun firstTileNotOwned(world: GameWorld, points: List<CatalogPlanPoint>): ZoningTile? {
        val expansion = world.mapExpansion ?: return null
        val owned = expansion.owned.toHashSet()
        for (point in points) {
            val tile = MapExpansion.tile(point)
            if (tile !in owned) return tile
        }
        return null
    }

    /** Whether [position] lies inside bounds and within heightRange of ground (`GameWorld.isInWorld(_:)`). */
    fun isInWorld(world: GameWorld, position: WorldCoordinate): Boolean {
        if (!WorldBoundsEngine.contains(world.bounds, position.plan)) return false
        val ground = groundHeight(world, position.plan) ?: return false
        return Math.subtractExact(position.z, ground) in RailwayNetworkEngine.HEIGHT_RANGE
    }

    /** Whether [platform] fits its edge and is level (`GameWorld.isValidPlatform(_:)`). */
    fun isValidPlatform(world: GameWorld, platform: TrackPlatform): Boolean {
        val geometry = world.network.geometry(platform.edge) ?: return false
        return platform.start >= 0L &&
            platform.start < platform.end &&
            platform.end <= geometry.length &&
            geometry.height(platform.start) == geometry.height(platform.end)
    }

    /** Whether [position] is well formed and lies on [world]'s network (`GameWorld.isOnTrack(_:)`). */
    fun isOnTrack(world: GameWorld, position: TrainCorePosition): Boolean {
        if (!position.isWellFormed) return false
        val edge = world.network.edge(position.traversal.edge) ?: return false
        return position.offset in 0L..edge.length
    }

    /**
     * Exact Swift `Character.isWhitespace` check (Unicode `PropList.txt`
     * `White_Space`, stable across Unicode versions and JDK 17+) for
     * `GameWorld.isValidName(_:)`.
     */
    fun isValidName(name: String): Boolean {
        var i = 0
        while (i < name.length) {
            val cp = name.codePointAt(i)
            if (!isUnicodeWhitespace(cp)) return true
            i += Character.charCount(cp)
        }
        return false
    }

    private fun isUnicodeWhitespace(cp: Int): Boolean = when (cp) {
        in 0x0009..0x000D,
        0x0020,
        0x0085,
        0x00A0,
        0x1680,
        in 0x2000..0x200A,
        0x2028,
        0x2029,
        0x202F,
        0x205F,
        0x3000,
        -> true
        else -> false
    }

    /**
     * Allocates the next ID from [next] (`GameWorld.allocateID(from:)`).
     * Returns `(id, next + 1)` or refuses with [GameError.IdsExhausted] at `Long.MAX_VALUE`.
     */
    fun allocateID(from: Long): GameErrorOutcome<Pair<Long, Long>> {
        if (from == Long.MAX_VALUE) return GameErrorOutcome.Refused(GameError.IdsExhausted)
        return GameErrorOutcome.Done(from to (from + 1L))
    }

    /**
     * Whether [ids] are strictly increasing, each `>= 1` and `< limit`
     * (`GameWorld.isStrictlyIncreasing(_:below:)`).
     */
    fun isStrictlyIncreasing(ids: List<Long>, below: Long): Boolean {
        for (i in 0 until ids.size - 1) {
            if (ids[i] >= ids[i + 1]) return false
        }
        val last = ids.lastOrNull() ?: 0L
        val first = ids.firstOrNull() ?: 1L
        return last < below && first >= 1L
    }

    /** Saturating addition `time + seconds` (`GameWorld.saturating(_:plus:)`). */
    fun saturatingPlus(time: GameTime, seconds: Long): GameTime {
        val sum = time.seconds + seconds
        val overflow = ((time.seconds xor sum) and (seconds xor sum)) < 0L
        return GameTime(
            if (!overflow) sum else if (seconds < 0L) Long.MIN_VALUE else Long.MAX_VALUE,
        )
    }

    // endregion

    // region Internal adapters to ported Android engines

    internal fun toClearanceStructure(structure: TrackProfileStructure): TrackClearanceStructure = when (structure) {
        TrackProfileStructure.SURFACE -> TrackClearanceStructure.SURFACE
        TrackProfileStructure.ELEVATED -> TrackClearanceStructure.ELEVATED
        TrackProfileStructure.BRIDGE -> TrackClearanceStructure.BRIDGE
        TrackProfileStructure.TUNNEL -> TrackClearanceStructure.TUNNEL
        TrackProfileStructure.AUTOMATIC -> TrackClearanceStructure.AUTOMATIC
    }

    internal fun clearanceGeometry(
        from: WorldCoordinate,
        to: WorldCoordinate,
        curve: TrackClearanceCurve,
        profile: TrackProfile,
    ): TrackClearanceGeometry? = TrackClearanceGeometry.of(
        start = TrackClearancePoint(from.x, from.y, from.z),
        end = TrackClearancePoint(to.x, to.y, to.z),
        curve = curve,
        profile = TrackClearanceProfile(profile.startTransition, profile.endTransition),
    )

    /**
     * Decision 2291: edges' shapes, worked out once each while a line is laid an edge at a time. They
     * are kept by all a shape is made of, so one is right in whichever world the edge is.
     */
    internal class TrackShapes {
        private data class Key(val from: WorldCoordinate, val to: WorldCoordinate, val curve: TrackClearanceCurve, val profile: TrackProfile)

        private val tracks = HashMap<Key, TrackGeometry>()
        private val clearances = HashMap<Key, TrackClearanceGeometry>()

        private fun key(network: RailwayNetworkEngine.RailwayNetwork, id: TrackEdgeID): Key? {
            val edge = network.edge(id) ?: return null
            return Key(network.node(edge.from)?.position ?: return null, network.node(edge.to)?.position ?: return null, edge.curve, edge.profile)
        }

        fun track(network: RailwayNetworkEngine.RailwayNetwork, id: TrackEdgeID): TrackGeometry? {
            val key = key(network, id) ?: return null
            return tracks[key] ?: network.geometry(id)?.also { tracks[key] = it }
        }

        fun clearance(network: RailwayNetworkEngine.RailwayNetwork, id: TrackEdgeID, make: () -> TrackClearanceGeometry?): TrackClearanceGeometry? {
            val key = key(network, id) ?: return make()
            return clearances[key] ?: make()?.also { clearances[key] = it }
        }
    }

    internal fun toClearanceNetwork(network: RailwayNetworkEngine.RailwayNetwork, shapes: TrackShapes? = null): TrackClearanceNetwork {
        val nodes = network.nodes.map { n ->
            TrackClearanceNode(
                id = n.id.number,
                position = TrackClearancePoint(n.position.x, n.position.y, n.position.z),
            )
        }
        val edges = network.edges.map { e ->
            TrackClearanceEdge(
                id = e.id.number,
                from = e.from.number,
                to = e.to.number,
                curve = e.curve,
                profile = TrackClearanceProfile(e.profile.startTransition, e.profile.endTransition),
                structure = toClearanceStructure(e.structure),
                sections = e.sections.map {
                    TrackClearanceSection(it.kind.toClearanceSectionKind(), it.lengths.toLong())
                },
            )
        }
        return TrackClearanceNetwork(nodes = nodes, edges = edges) { id, make -> if (shapes == null) make() else shapes.clearance(network, TrackEdgeID(id), make) }
    }

    internal fun toSpacingNetwork(network: RailwayNetworkEngine.RailwayNetwork): TrackSpacingNetwork =
        TrackSpacingNetwork(track = toClearanceNetwork(network), spacingExemptions = network.spacingExemptions)

    internal fun toTrackPiecesNetwork(network: RailwayNetworkEngine.RailwayNetwork): TrackPiecesNetwork =
        TrackPiecesNetwork(
            nodes = network.nodes.map { n -> TrackPiecesNode(id = n.id) },
            edges = network.edges.map { e ->
                TrackPiecesEdge(
                    id = e.id,
                    from = e.from,
                    to = e.to,
                    system = toRollingStockTrackSystem(e.system),
                    gauge = e.gauge.toRollingStock(),
                )
            },
            platforms = network.platforms,
        )

    internal fun toRollingStockTrackSystem(system: TrackSystem): RollingStockTrackSystem = when (system) {
        TrackSystem.CONVENTIONAL -> RollingStockTrackSystem.CONVENTIONAL
        TrackSystem.STRADDLE -> RollingStockTrackSystem.STRADDLE
        TrackSystem.MAGLEV -> RollingStockTrackSystem.MAGLEV
        TrackSystem.SUSPENDED -> RollingStockTrackSystem.SUSPENDED
    }

    internal fun fromRollingStockTrackSystem(system: RollingStockTrackSystem): TrackSystem = when (system) {
        RollingStockTrackSystem.CONVENTIONAL -> TrackSystem.CONVENTIONAL
        RollingStockTrackSystem.STRADDLE -> TrackSystem.STRADDLE
        RollingStockTrackSystem.MAGLEV -> TrackSystem.MAGLEV
        RollingStockTrackSystem.SUSPENDED -> TrackSystem.SUSPENDED
    }

    internal fun toRouteNeedsWorld(world: GameWorld): RouteNeedsEngine.World = RouteNeedsEngine.World(
        network = world.network,
        trains = world.trains,
        lines = world.lines.map { line ->
            RouteFollowingEngine.ServiceLineSummary(
                id = line.id.rawValue,
                stops = line.stops,
                isRing = line.isRing,
                trains = line.trains,
                depots = line.depots,
                runs = line.runs.map { run -> RouteFollowingEngine.LineRunSummary(passes = run.passes.toSet()) },
            )
        },
        stations = world.stations.associate { it.id to it.isDepot },
        isTrafficControlEnabled = world.isTrafficControlEnabled,
        blockSections = world.blockSections,
        realisticOperation = world.realisticOperation,
        clockNow = world.clock.now,
        spacingAllowances = world.spacingAllowances.mapValues { it.value.left },
    )

    internal fun toTrackSectionsWorld(world: GameWorld, shapes: TrackShapes? = null): TrackSectionsWorld {
        val edgeList = world.network.edges.map { edge ->
            TrackSectionsEdge(
                id = edge.id,
                from = edge.from,
                to = edge.to,
                length = edge.length,
                structure = edge.structure,
                sections = edge.sections,
                system = toRollingStockTrackSystem(edge.system),
                geometry = if (shapes == null) world.network.geometry(edge.id) else shapes.track(world.network, edge.id),
            )
        }
        return TrackSectionsWorld(
            bounds = world.bounds,
            groundIsMapped = world.ground.isMapped,
            groundHeightAt = { pt -> groundHeight(world, pt) },
            isWaterCell = { row, col -> world.terrain.isWater(row, col) },
            baseTrackPrice = world.economy.costs.track.amount,
            chargedTrackPrice = world.chargedCosts.track.amount,
            balance = world.economy.balance,
            edges = edgeList,
        )
    }

    internal fun toTrackClosureWorld(world: GameWorld): TrackClosureWorld = TrackClosureWorld(
        network = TrackClosureNetwork(
            nodes = world.network.nodes.map { n ->
                TrackClosureNode(
                    id = n.id,
                    ends = n.ends.map { TrackClosureNodeEnd(edge = it.edge, exits = it.exits) },
                )
            },
            edges = world.network.edges.map { e ->
                TrackClosureEdge(id = e.id, from = e.from, to = e.to, length = e.length)
            },
            closedEdges = world.network.closedEdges.toList(),
            closingEdges = world.network.closingEdges.toList(),
        ),
        trains = world.trains.map { toTrackClosureTrain(it) },
    )

    internal fun toTrackClosureTrain(train: Train): TrackClosureTrain = TrackClosureTrain(
        id = train.id,
        position = train.position,
        movement = train.movement,
        trailEdges = train.trailEdges,
        length = train.length,
        reservation = train.reservation,
    )

    internal fun toRailwayTrainsNetwork(network: RailwayNetworkEngine.RailwayNetwork): RailwayTrainsNetwork {
        val nodes = network.nodes.map { n ->
            InterlockingNode(
                id = n.id.number,
                ends = n.ends.map { InterlockingNodeEnd(edge = it.edge.number, exits = it.exits.map { e -> e.number }) },
            )
        }
        val edges = network.edges.map { e ->
            InterlockingEdge(id = e.id.number, from = e.from.number, to = e.to.number, length = e.length)
        }
        val ways = EmptyRunPlatNetwork(
            track = InterlockingNetwork(nodes = nodes, edges = edges),
            platforms = network.platforms.map {
                EmptyRunPlatPlatform(station = it.station, edge = it.edge.number, start = it.start, end = it.end)
            },
        )
        return RailwayTrainsNetwork(
            ways = ways,
            positions = network.nodes.associate { it.id.number to it.position },
            shapes = network.edges.associate { it.id.number to RailwayTrainsShape(it.curve, it.profile) },
        )
    }

    internal fun toInterlockingTraversal(t: TrackTraversal): InterlockingTraversal = InterlockingTraversal(
        edge = t.edge.number,
        direction = if (t.direction == TrackEdgeDirection.FORWARD) {
            InterlockingDirection.FORWARD
        } else {
            InterlockingDirection.BACKWARD
        },
    )

    internal fun fromInterlockingTraversal(t: InterlockingTraversal): TrackTraversal = TrackTraversal(
        edge = TrackEdgeID.edge(t.edge),
        direction = if (t.direction == InterlockingDirection.FORWARD) {
            TrackEdgeDirection.FORWARD
        } else {
            TrackEdgeDirection.BACKWARD
        },
    )

    internal fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    internal fun rollingStockPricing(type: TrainType?): RollingStockPricing =
        type?.pricing ?: STANDARD_ROLLING_STOCK_PRICING

    internal fun rollingStockPrice(type: TrainType?, cars: Int): Money {
        val p = rollingStockPricing(type)
        val extra = maxOf(0, cars - 1).toLong()
        return Money(Math.addExact(p.firstCar.amount, Math.multiplyExact(p.eachCar.amount, extra)))
    }

    internal fun rollingStockSalePrice(bookValue: Money): Money =
        Money(Math.multiplyExact(maxOf(0L, bookValue.amount), ROLLING_STOCK_SALE_PERCENT) / 100L)

    internal fun rollingStockRefitFee(price: Money, tradeIn: Money): Money =
        Money(maxOf(0L, Math.subtractExact(price.amount, tradeIn.amount)))

    internal fun purchaseCost(world: GameWorld, type: TrainType?, cars: Int): Money {
        val base = if (world.rollingStockEconomics) {
            rollingStockPrice(type, cars)
        } else {
            val extra = maxOf(0, cars - 1).toLong()
            Money(Math.addExact(world.economy.costs.train.amount, Math.multiplyExact(world.economy.costs.car.amount, extra)))
        }
        return world.ruleModifiers.constructionCost(base)
    }

    internal fun bookValue(world: GameWorld, kind: BuildingSaleAssetKind, owner: Long): Money =
        world.accounts.assets.fold(Money.ZERO) { sum, record ->
            if (record.kind == kind && record.owner == owner) sum + record.bookValue else sum
        }

    internal fun trainSaleQuote(world: GameWorld, id: TrainID): Money {
        if (train(world, id) == null || world.accounts.mode != EconomyMode.MANAGEMENT) return Money.ZERO
        val owner = id.rawValue
        return rollingStockSalePrice(bookValue(world, BuildingSaleAssetKind.TRAIN, owner)) +
            rollingStockSalePrice(bookValue(world, BuildingSaleAssetKind.CARS, owner))
    }

    internal fun canSellTrain(world: GameWorld, id: TrainID): Boolean {
        val t = train(world, id) ?: return false
        return t.position == null && t.execution == null && assignedLine(world, id) == null
    }

    private fun bookCapital(
        accounts: CompanyAccounts,
        day: Long,
        update: (BuildingSaleCapitalDay) -> BuildingSaleCapitalDay,
    ): CompanyAccounts {
        val list = accounts.capitalDays.toMutableList()
        val existingIdx = list.indexOfFirst { it.day == day }
        if (existingIdx >= 0) {
            list[existingIdx] = update(list[existingIdx])
        } else {
            val insertAt = list.indexOfFirst { it.day > day }.let { if (it >= 0) it else list.size }
            list.add(insertAt, update(BuildingSaleCapitalDay(day = day)))
        }
        val cutoff = Math.subtractExact(day, CompanyAccounts.KEPT_DAYS.toLong())
        return accounts.copy(capitalDays = list.filter { it.day > cutoff })
    }

    internal fun acquireAsset(
        world: GameWorld,
        kind: BuildingSaleAssetKind,
        owner: Long,
        cars: Int = 0,
        cost: Money,
    ) {
        if (world.accounts.mode != EconomyMode.MANAGEMENT) return
        val totalCost = world.accounts.assets.fold(0L) { s, r -> Math.addExact(s, r.cost.amount) }
        val room = Math.subtractExact(AssetsEngine.MAXIMUM_ASSET_COST, totalCost)
        val recorded = Money(maxOf(0L, minOf(cost.amount, room)))
        val nextRecord = AssetRecord(
            kind = kind,
            owner = owner,
            cars = cars.toLong(),
            acquired = world.clock.now,
            cost = recorded,
        )
        var acc = world.accounts.copy(assets = world.accounts.assets + nextRecord)
        if (cost > Money.ZERO) {
            acc = bookCapital(acc, dayIndex(world.clock.now)) { it.copy(capitalSpending = it.capitalSpending + cost) }
        }
        world.accounts = acc
    }

    internal fun extendTrackAsset(world: GameWorld, edge: Long, cost: Money) {
        if (world.accounts.mode != EconomyMode.MANAGEMENT || cost <= Money.ZERO) return
        val idx = world.accounts.assets.indexOfFirst { it.kind == BuildingSaleAssetKind.TRACK && it.owner == edge }
        if (idx < 0) {
            acquireAsset(world, BuildingSaleAssetKind.TRACK, owner = edge, cost = cost)
            return
        }
        val totalCost = world.accounts.assets.fold(0L) { s, r -> Math.addExact(s, r.cost.amount) }
        val room = Math.subtractExact(AssetsEngine.MAXIMUM_ASSET_COST, totalCost)
        val added = Money(maxOf(0L, minOf(cost.amount, room)))
        val updated = world.accounts.assets.toMutableList()
        updated[idx] = updated[idx].extended(added)
        val acc = bookCapital(world.accounts.copy(assets = updated), dayIndex(world.clock.now)) {
            it.copy(capitalSpending = it.capitalSpending + cost)
        }
        world.accounts = acc
    }

    internal fun disposeAsset(world: GameWorld, kind: BuildingSaleAssetKind, owner: Long) {
        var lost = Money.ZERO
        val kept = ArrayList<AssetRecord>(world.accounts.assets.size)
        for (record in world.accounts.assets) {
            if (record.kind == kind && record.owner == owner) {
                lost += record.bookValue
            } else {
                kept.add(record)
            }
        }
        var acc = world.accounts.copy(assets = kept)
        if (acc.mode == EconomyMode.MANAGEMENT && lost > Money.ZERO) {
            acc = bookCapital(acc, dayIndex(world.clock.now)) { it.copy(writeOff = it.writeOff + lost) }
        }
        world.accounts = acc
    }

    internal fun sellAsset(world: GameWorld, kind: BuildingSaleAssetKind, owner: Long, price: Money) {
        var sold = Money.ZERO
        val kept = ArrayList<AssetRecord>(world.accounts.assets.size)
        for (record in world.accounts.assets) {
            if (record.kind == kind && record.owner == owner) {
                sold += record.bookValue
            } else {
                kept.add(record)
            }
        }
        var acc = world.accounts.copy(assets = kept)
        if (acc.mode != EconomyMode.MANAGEMENT) {
            world.accounts = acc
            return
        }
        world.economy = world.economy.earn(price)
        acc = bookCapital(acc, dayIndex(world.clock.now)) {
            it.copy(
                saleProceeds = it.saleProceeds + price,
                saleBookValue = it.saleBookValue + sold,
            )
        }
        world.accounts = acc
    }

    internal fun splitTrackAsset(
        world: GameWorld,
        edge: Long,
        firstEdge: Long,
        firstLength: Long,
        secondEdge: Long,
        secondLength: Long,
    ) {
        val idx = world.accounts.assets.indexOfFirst { it.kind == BuildingSaleAssetKind.TRACK && it.owner == edge }
        if (idx < 0) return
        val whole = world.accounts.assets[idx]
        val total = Math.addExact(firstLength, secondLength)
        val firstCost = WorldRuleModifiers.share(whole.cost, numerator = firstLength, denominator = total)
        val firstDepr = WorldRuleModifiers.share(whole.depreciation, numerator = firstLength, denominator = total)
        val first = AssetRecord(
            kind = BuildingSaleAssetKind.TRACK,
            owner = firstEdge,
            acquired = whole.acquired,
            cost = firstCost,
            depreciation = firstDepr,
            days = whole.days,
        )
        val second = AssetRecord(
            kind = BuildingSaleAssetKind.TRACK,
            owner = secondEdge,
            acquired = whole.acquired,
            cost = whole.cost - firstCost,
            depreciation = whole.depreciation - firstDepr,
            days = whole.days,
        )
        val next = world.accounts.assets.toMutableList()
        next.removeAt(idx)
        next.add(idx, second)
        next.add(idx, first)
        world.accounts = world.accounts.copy(assets = next)
    }

    internal fun removeCarAssets(world: GameWorld, trainOwner: Long, count: Int) {
        var left = count.toLong()
        var lost = Money.ZERO
        val assets = world.accounts.assets.toMutableList()
        for (i in assets.indices.reversed()) {
            if (left <= 0L) break
            val rec = assets[i]
            if (rec.kind != BuildingSaleAssetKind.CARS || rec.owner != trainOwner) continue
            val taken = minOf(left, rec.cars)
            left -= taken
            val cost = WorldRuleModifiers.share(rec.cost, numerator = taken, denominator = rec.cars)
            val depr = WorldRuleModifiers.share(rec.depreciation, numerator = taken, denominator = rec.cars)
            lost = lost + cost - depr
            assets[i] = rec.copy(
                cars = rec.cars - taken,
                cost = rec.cost - cost,
                depreciation = rec.depreciation - depr,
            )
        }
        assets.removeAll { it.kind == BuildingSaleAssetKind.CARS && it.cars == 0L }
        var acc = world.accounts.copy(assets = assets)
        if (acc.mode == EconomyMode.MANAGEMENT && lost > Money.ZERO) {
            acc = bookCapital(acc, dayIndex(world.clock.now)) { it.copy(writeOff = it.writeOff + lost) }
        }
        world.accounts = acc
    }

    internal fun recordMisbuildPayment(world: GameWorld, kind: MisbuildRefundLedger.Kind, owner: Long, paid: Money) {
        world.misbuildRefundLedger = MisbuildRefundEngine.recordPayment(
            ledger = world.misbuildRefundLedger,
            rules = world.ruleModifiers,
            kind = kind,
            owner = owner,
            paid = paid,
            now = world.clock.now.seconds,
            unlimitedFunds = world.economy.unlimitedFunds,
        )
    }

    internal fun demolishAsset(
        world: GameWorld,
        refundKind: MisbuildRefundLedger.Kind,
        assetKind: BuildingSaleAssetKind,
        owner: Long,
    ) {
        val refund = MisbuildRefundEngine.refund(
            ledger = world.misbuildRefundLedger,
            rules = world.ruleModifiers,
            kind = refundKind,
            owner = owner,
            now = world.clock.now.seconds,
        )
        world.misbuildRefundLedger = world.misbuildRefundLedger.forget(refundKind, owner)
        if (refund != null && refund > Money.ZERO) {
            if (world.accounts.mode == EconomyMode.MANAGEMENT) {
                sellAsset(world, assetKind, owner, refund)
            } else {
                world.economy = world.economy.earn(refund)
            }
        } else {
            disposeAsset(world, assetKind, owner)
        }
    }

    internal fun clearingCost(world: GameWorld, cleared: List<PlacedBldg>): Money {
        if (world.accounts.mode != EconomyMode.MANAGEMENT) return Money.ZERO
        var sum = Money.ZERO
        for (building in cleared) {
            val refund = MisbuildRefundEngine.refund(
                ledger = world.misbuildRefundLedger,
                rules = world.ruleModifiers,
                kind = MisbuildRefundLedger.Kind.BUILDING,
                owner = building.id,
                now = world.clock.now.seconds,
            )
            if (refund != null) continue
            val tenth = (Math.multiplyExact(building.cost.amount, CompanyBldgRules.DEMOLITION_PERCENT) + 99L) / 100L
            sum += world.ruleModifiers.otherCost(Money(tenth))
        }
        return sum
    }

    internal fun placedBuildingsInTheWayOf(world: GameWorld, points: List<CatalogPlanPoint>): List<PlacedBldg> =
        world.placedBuildings.filter { PlacedBuildingEngine.comesNear(points, it) }

    internal fun openStretchesOf(
        edge: RailwayNetworkEngine.TrackEdge,
        geometry: TrackGeometry,
    ): List<List<CatalogPlanPoint>> {
        if (edge.structure == TrackProfileStructure.TUNNEL) return emptyList()
        if (edge.sections.isEmpty()) return listOf(geometry.points.map { it.plan })
        val clearanceGeom = clearanceGeometry(
            from = geometry.points.first(),
            to = geometry.points.last(),
            curve = edge.curve,
            profile = edge.profile,
        ) ?: return listOf(geometry.points.map { it.plan })
        return edge.sectionSpans
            .filter { it.kind != TrackSectionKind.TUNNEL }
            .map { span -> clearanceGeom.stretch(span.start, span.end).points }
    }

    internal fun AssignedDepartureMelody.toPlayerMel(): PlayerMelAssignedDepartureMelody = when (this) {
        is AssignedDepartureMelody.Official -> PlayerMelAssignedDepartureMelody.Official(
            PlayerMelOfficialMelody.entries.first { it.rawValue == melody.rawValue },
        )
        is AssignedDepartureMelody.Player -> PlayerMelAssignedDepartureMelody.Player(id)
    }

    // endregion
}
