package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailDiscoveryEngine.Words
import java.util.PriorityQueue

/*
 * Decision 2202 (Android 1:1 port of iOS decisions 400, 424, 438, 474, 585 and
 * 1177): `Sources/GamePresentation/BusRouteEditor.swift`, rule for rule: the
 * route the bus tool draws, what it would be and cost, its way along the road
 * cells, the cards of the routes there are, and what the map draws of them.
 *
 * GameCore's own commands are asked of a [World], the base map's roads of
 * [Roads], the real bus stops of [RealStops], and the rest of the game's
 * session of a [Host]. Nothing here decides whether a route can run or what it
 * costs. Every type lives inside the object. Change iOS first: the tests lock
 * the Swift source.
 */
internal object BusRouteEditorEngine {
    // region GameCore's bus routes, as the editor reads them (`BusRoute.swift`)

    @JvmInline
    value class RouteID(val rawValue: Long)

    /** When a route's buses leave (`BusService`). */
    sealed interface Service {
        data class Every(val minutes: Long) : Service

        /** At these minutes of the day, in order. */
        data class Runs(val minutes: List<Long>) : Service

        /** By time of day; [low] is `null` when it rests overnight. */
        data class Schedule(val peak: Long, val offPeak: Long, val low: Long?) : Service

        /** The headway, the runs' average gap, or a schedule's peak headway (`averageMinutes`). */
        val averageMinutes: Long
            get() = when (this) {
                is Every -> minutes
                is Runs -> if (minutes.size < 2) {
                    MINUTES_PER_DAY
                } else {
                    val gaps = minutes.size - 1L
                    ((minutes.last() - minutes.first()) * 2L + gaps) / (2L * gaps)
                }
                is Schedule -> peak
            }
    }

    /** One day of a route (`BusDay`). */
    data class Day(val riders: Long, val fares: Money, val cost: Money, val subsidy: Money = Money.ZERO, val satisfaction: Long? = null) {
        val net: Money get() = fares + subsidy - cost
    }

    /** A route of the world (`BusRoute`), with what GameCore works out of it. */
    data class Route(
        val id: RouteID,
        /** The station it feeds; `null` for a city route. */
        val station: StationID?,
        /** In GameCore's order: the farthest first, the station after the last. */
        val stops: List<LandBlockPosition>,
        val legMetres: List<Long>,
        val service: Service,
        val buses: Int,
        val vehicle: BusVehicleKind = BusVehicleKind.STANDARD,
        /** The minutes between buses its buses keep; `null` with none. */
        val headway: Long? = null,
        val dailyDepartures: Long = 0L,
        val dailyCost: Money = Money.ZERO,
        val feederTrips: Long = 0L,
        val feederMinutes: Long = 0L,
        val localTrips: Long = 0L,
        val localMinutes: Long = 0L,
        /** The station a city route meets. */
        val transfer: StationID? = null,
        /** The last day of takings; `null` before one. */
        val lastDay: Day? = null,
    ) {
        val metres: Long get() = legMetres.sum()
    }

    data class Created(val world: World, val route: RouteID)

    /** A `GameWorld` as the bus tool reads it, and its commands: each gives the world after it, or why nothing changed. */
    interface World {
        val bounds: CatalogWorldBounds

        /** `null` while the roads are off. */
        val roads: RoadGrid?

        /** By ascending ID. */
        val stations: List<Station>

        /** By ascending ID. */
        val busRoutes: List<Route>
        val balance: Money

        /** Whether the company pays (`accounts.mode == .management`). */
        val isManagement: Boolean

        /** The blocks whose land was read; `null` on a map whose land is all there. */
        val landBlocks: Set<LandBlock>?

        fun canAfford(price: Money): Boolean

        /** A copy to try commands on (`pricingCopy()`). */
        fun pricingCopy(): World

        fun createBusRoute(
            station: StationID?,
            stops: List<LandBlockPosition>,
            legMetres: List<Long>?,
            service: Service,
            buses: Int,
            vehicle: BusVehicleKind,
        ): GameErrorOutcome<Created>

        fun setBusRouteStops(id: RouteID, stops: List<LandBlockPosition>, legMetres: List<Long>?): GameErrorOutcome<World>

        fun setBusRuns(id: RouteID, service: Service): GameErrorOutcome<World>

        fun setBusVehicle(id: RouteID, vehicle: BusVehicleKind): GameErrorOutcome<World>

        fun setBusCount(id: RouteID, buses: Int): GameErrorOutcome<World>

        /** The first line calling at [station], whose colour its routes take (`lines(callingAt:).first`). */
        fun firstLine(station: StationID): LinePaint?
    }

    data class LinePaint(val id: ServiceLineEngine.LineID, val color: ServiceLineEngine.LineColor)

    private fun World.station(id: StationID?): Station? = if (id == null) null else stations.firstOrNull { it.id == id }

    private fun World.route(id: RouteID?): Route? = if (id == null) null else busRoutes.firstOrNull { it.id == id }

    private const val MINUTES_PER_DAY: Long = 1_440L

    /** `BusService.longestHeadway`, `BusRoute.maximumStops`, `maximumBuses` and `stopReach` (400 m). */
    const val LONGEST_HEADWAY: Long = 720L
    const val MAXIMUM_STOPS: Int = 64
    const val MAXIMUM_BUSES: Int = 99
    const val STOP_REACH: Long = 400L * WorldCoordinate.UNITS_PER_METRE

    /** How near a tap is a road or a stop, in metres (`BusRoadNetwork.snapReach`). */
    const val SNAP_REACH: Double = 25.0

    // endregion

    // region Cells

    /** The middle of a land cell, on the plan (`CellPosition.middle`). */
    fun middle(cell: LandBlockPosition): CatalogPlanPoint = CatalogPlanPoint(
        cell.column * LandBlocksEngine.CELL_LENGTH + LandBlocksEngine.CELL_LENGTH / 2L,
        cell.row * LandBlocksEngine.CELL_LENGTH + LandBlocksEngine.CELL_LENGTH / 2L,
    )

    /** The land cell [point] lies in (`CellPosition.init(containing:)`). */
    fun cell(point: CatalogPlanPoint): LandBlockPosition =
        LandBlockPosition(point.y / LandBlocksEngine.CELL_LENGTH, point.x / LandBlocksEngine.CELL_LENGTH)

    private fun squaredDistance(a: CatalogPlanPoint, b: CatalogPlanPoint): Long {
        val dx = a.x - b.x
        val dy = a.y - b.y
        return dx * dx + dy * dy
    }

    // endregion

    // region The route drawn

    /** Headways by time of day (`BusSchedulePreset`). */
    enum class SchedulePreset(val rawValue: String) {
        ALL_DAY("allDay"),
        DAYTIME_ONLY("daytimeOnly"),
        PEAK_OFF_PEAK_NIGHT("peakOffPeakNight"),
        ;

        fun service(peakMinutes: Long): Service {
            val peak = peakMinutes.coerceIn(1L, LONGEST_HEADWAY)
            val offPeak = minOf(60L, peak * 2L)
            return when (this) {
                ALL_DAY -> Service.Every(peak)
                DAYTIME_ONLY -> Service.Schedule(peak, offPeak, null)
                PEAK_OFF_PEAK_NIGHT -> Service.Schedule(peak, offPeak, minOf(60L, maxOf(30L, peak * 3L)))
            }
        }

        companion object {
            fun of(service: Service): SchedulePreset = when (service) {
                is Service.Every, is Service.Runs -> ALL_DAY
                is Service.Schedule -> if (service.low == null) DAYTIME_ONLY else PEAK_OFF_PEAK_NIGHT
            }
        }
    }

    /**
     * The route the bus tool draws (`BusRouteDraft`): the station it feeds, then
     * its stops from the station outwards. A city route feeds none, its stops as
     * tapped.
     */
    data class Draft(
        val station: StationID? = null,
        val city: Boolean = false,
        val stops: List<LandBlockPosition> = emptyList(),
        /** Where each stop was put on its road, as [stops]. */
        val stopPoints: List<CatalogPlanPoint> = emptyList(),
        /** The metres of each leg along the base map's roads, as [coreStops]; `null` where GameCore finds them. */
        val legMetres: List<Long>? = null,
        val service: Service = Service.Every(DEFAULT_HEADWAY),
        val buses: Int = DEFAULT_BUSES,
        val vehicle: BusVehicleKind = BusVehicleKind.STANDARD,
        /** The route it changes; `null` for a new one. */
        val route: RouteID? = null,
    ) {
        /** The stops as GameCore takes them: the farthest first, or a city route's as tapped. */
        val coreStops: List<LandBlockPosition> get() = if (city) stops else stops.reversed()

        /** Where the stops are on the plan, as [stops]. */
        val pins: List<CatalogPlanPoint> get() = if (stopPoints.size == stops.size) stopPoints else stops.map(::middle)

        internal val corePoints: List<CatalogPlanPoint> get() = if (city) pins else pins.reversed()

        val isBegun: Boolean get() = station != null || city

        /** The minutes between buses it sets; a schedule's at the peak. */
        val headway: Long get() = service.averageMinutes

        val schedulePreset: SchedulePreset get() = SchedulePreset.of(service)

        internal fun adding(cell: LandBlockPosition, point: CatalogPlanPoint): Draft = copy(stops = stops + cell, stopPoints = pins + point)

        internal fun removing(index: Int): Draft = copy(
            stops = stops.filterIndexed { at, _ -> at != index },
            stopPoints = pins.filterIndexed { at, _ -> at != index },
        )

        /** A new city route with no stop left is none. */
        internal val released: Draft get() = if (city && stops.isEmpty() && route == null) copy(city = false) else this

        companion object {
            const val DEFAULT_HEADWAY: Long = 10L
            const val DEFAULT_BUSES: Int = 2
            val HEADWAY_CHOICES: List<Long> = listOf(5L, 10L, 15L, 20L, 30L, 60L)
        }
    }

    /** The commands a draft runs (`BusRouteEdits`), shared by the preview and the edit itself. */
    object Edits {
        /** Opens [draft] as a new route, or changes the one it edits. */
        fun run(draft: Draft, world: World): GameErrorOutcome<Created> {
            if (!draft.isBegun) return GameErrorOutcome.Refused(GameError.InvalidBusRoute)
            val id = draft.route ?: return world.createBusRoute(
                if (draft.city) null else draft.station, draft.coreStops, draft.legMetres, draft.service, draft.buses, draft.vehicle,
            )
            return when (val revised = revise(id, draft.coreStops, draft.legMetres, draft.service, draft.buses, draft.vehicle, world)) {
                is GameErrorOutcome.Done -> GameErrorOutcome.Done(Created(revised.value, id))
                is GameErrorOutcome.Refused -> revised
            }
        }

        /** Route [id] with all of these, or as it was; its legs change only with its stops. */
        fun revise(
            id: RouteID,
            stops: List<LandBlockPosition>,
            legMetres: List<Long>?,
            service: Service,
            buses: Int,
            vehicle: BusVehicleKind?,
            world: World,
        ): GameErrorOutcome<World> {
            var done: GameErrorOutcome<World> = GameErrorOutcome.Done(world)
            if (world.route(id)?.stops != stops) done = done.then { it.setBusRouteStops(id, stops, legMetres) }
            done = done.then { it.setBusRuns(id, service) }
            if (vehicle != null) {
                done = done.then { if (it.route(id)?.vehicle != vehicle) it.setBusVehicle(id, vehicle) else GameErrorOutcome.Done(it) }
            }
            return done.then { it.setBusCount(id, buses) }
        }

        private fun GameErrorOutcome<World>.then(next: (World) -> GameErrorOutcome<World>): GameErrorOutcome<World> = when (this) {
            is GameErrorOutcome.Done -> next(value)
            is GameErrorOutcome.Refused -> this
        }
    }

    // endregion

    // region What it would be

    /** The words other Swift files make: money as the player reads it, and why GameCore refused (`moneyText`, `playerMessage(in:)`). */
    interface Texts {
        val words: Words

        fun money(amount: Money): String

        fun problem(error: GameError): String
    }

    /** What the drawn route would be (`BusRoutePreview`). */
    data class Preview(
        val price: Money,
        /** From the farthest stop to the station; 0 when it was refused. */
        val metres: Long,
        /** The minutes between buses its buses keep, or `null`. */
        val headway: Long?,
        /** The buses it runs each way a day. */
        val departures: Long,
        val dailyCost: Money,
        /** The trips a day its stops reach at most, and their minutes from door to station. */
        val riders: Long,
        val minutes: Long,
        /** A city route's trips a day between its own stops, and their minutes from door to door. */
        val localTrips: Long = 0L,
        val localMinutes: Long = 0L,
        /** The station a city route's riders change at, by name. */
        val transfer: String? = null,
        /** Why it cannot open; `null` when it can. */
        val problem: String? = null,
        /** The two ends no road joins, or none. */
        val brokenLeg: List<CatalogPlanPoint> = emptyList(),
        val isUnchanged: Boolean = false,
    ) {
        val canOpen: Boolean get() = problem == null && !isUnchanged

        /** The figures the bus tool shows, a line each (`lines(for:in:)`). */
        fun lines(draft: Draft, texts: Texts): List<String> {
            if (metres <= 0L) return emptyList()
            val words = texts.words
            val wholeRoute = rideMinutes(draft.legMetres?.sum() ?: metres, draft.vehicle)
            val distance = Text.distance(metres, words)
            val lines = arrayListOf(
                words.text(
                    "{0} · {1} · about {2} min", "${draft.stops.size} 個站牌 · $distance · 約 $wholeRoute 分",
                    Text.stops(draft.stops.size), distance, wholeRoute,
                ),
            )
            if (headway != null) {
                val vehicle = Text.vehicleName(draft.vehicle, words)
                var service = words.text(
                    "A bus every {0} min · {1} ({2}, {3} pax)", "每 $headway 分一班 · ${draft.buses} 輛$vehicle（${draft.vehicle.capacity} 人）",
                    headway, Text.buses(draft.buses), vehicle, draft.vehicle.capacity,
                )
                if (headway > draft.headway) {
                    service += words.text(" (too few buses for every {0} min)", "（車不夠每 ${draft.headway} 分一班）", draft.headway)
                }
                lines += service
            } else {
                lines += words.text("No buses: the route does not run.", "沒有車：路線不會開。")
            }
            if (transfer != null) lines += words.text("Riders can change to the trains at {0}.", "在${transfer}站可以轉乘。", transfer)
            if (riders > 0L) {
                lines += words.text(
                    "Its stops reach up to {0} trips a day, about {1} min door to station",
                    "站牌一帶每天最多 ${Text.grouped(riders)} 人次，門口到車站約 $minutes 分", Text.grouped(riders), minutes,
                )
            }
            if (localTrips > 0L) {
                lines += words.text(
                    "About {0} trips a day between its stops, about {1} min door to door",
                    "站牌之間每天約 ${Text.grouped(localTrips)} 人次，門口到門口約 $localMinutes 分", Text.grouped(localTrips), localMinutes,
                )
            }
            if (riders == 0L && localTrips == 0L && headway != null) {
                lines += if (draft.city) {
                    words.text("Few people ride between its stops.", "站牌之間搭的人很少。")
                } else {
                    words.text("Few people live beyond walking distance of a station along it.", "沿線走路到不了車站的地方人很少。")
                }
            }
            val cost = texts.money(dailyCost)
            lines += words.text("Running cost {0} a day", "營運成本每天 $cost", cost)
            return lines
        }

        companion object {
            /**
             * [draft] tried on a copy of [world]; `null` before it has a station
             * and a stop, or a city route two stops. [brokenLeg] is the leg, in
             * GameCore's order, that no road of the base map joins.
             */
            fun make(draft: Draft, world: World, texts: Texts, brokenLeg: Int? = null): Preview? {
                if (!draft.isBegun || draft.stops.size < (if (draft.city) 2 else 1)) return null
                val words = texts.words
                if (brokenLeg != null) {
                    val problem = if (!draft.city && brokenLeg == draft.stops.size - 1) {
                        words.text("No road a bus can take joins this stop to the station.", "這個站牌到車站之間沒有公車能走的路。")
                    } else {
                        words.text("No road a bus can take joins these two stops.", "這兩個站牌之間沒有公車能走的路。")
                    }
                    return refused(problem, ends(draft, world, brokenLeg.toLong()))
                }
                val copy = world.pricingCopy()
                val before = copy.balance
                val created = when (val outcome = Edits.run(draft, copy)) {
                    is GameErrorOutcome.Done -> outcome.value
                    is GameErrorOutcome.Refused -> {
                        val leg = (outcome.error as? GameError.BusStopsNotConnected)?.leg
                        return refused(texts.problem(outcome.error), if (leg == null) emptyList() else ends(draft, world, leg))
                    }
                }
                val after = created.world
                val price = before - after.balance
                val route = after.route(created.route)
                val isShort = world.isManagement && price > Money.ZERO && !world.canAfford(price)
                val saved = world.route(draft.route)
                return Preview(
                    price = price,
                    metres = route?.metres ?: 0L,
                    headway = route?.headway,
                    departures = route?.dailyDepartures ?: 0L,
                    dailyCost = route?.dailyCost ?: Money.ZERO,
                    riders = route?.feederTrips ?: 0L,
                    minutes = route?.feederMinutes ?: 0L,
                    localTrips = route?.localTrips ?: 0L,
                    localMinutes = route?.localMinutes ?: 0L,
                    transfer = after.station(route?.transfer)?.name,
                    problem = if (isShort) texts.problem(GameError.InsufficientFunds(price, world.balance)) else null,
                    isUnchanged = saved != null && saved.stops == draft.coreStops && saved.service == draft.service &&
                        saved.buses == draft.buses && saved.vehicle == draft.vehicle,
                )
            }

            private fun refused(problem: String, broken: List<CatalogPlanPoint>): Preview =
                Preview(Money.ZERO, 0L, null, 0L, Money.ZERO, 0L, 0L, problem = problem, brokenLeg = broken)

            /** The two ends of [leg], or none where there is no such leg. */
            private fun ends(draft: Draft, world: World, leg: Long): List<CatalogPlanPoint> {
                val location = world.station(draft.station)?.location
                if (!draft.city && location == null) return emptyList()
                val ends = draft.corePoints + listOfNotNull(location)
                return if (leg >= 0L && leg + 1L < ends.size) listOf(ends[leg.toInt()], ends[leg.toInt() + 1]) else emptyList()
            }
        }
    }

    /** The minutes a [vehicle] takes to run [metres], rounded (`rideMinutes(metres:vehicle:)`). */
    fun rideMinutes(metres: Long, vehicle: BusVehicleKind = BusVehicleKind.STANDARD): Long =
        (metres * 60L + vehicle.metresPerHour / 2L) / vehicle.metresPerHour

    // endregion

    // region The way along the road cells

    /** The way between two road cells, for drawing a route: GameCore's own search, keeping the cells (`BusRoadPath`). */
    object RoadPath {
        const val SEARCH_LIMIT: Int = 65_536

        private data class Reached(val metres: Long, val cell: LandBlockPosition) : Comparable<Reached> {
            override fun compareTo(other: Reached): Int = if (metres != other.metres) metres.compareTo(other.metres) else cell.compareTo(other.cell)
        }

        /** The cells from [start] to [end], both included, or `null` when no road joins them. */
        fun cells(start: LandBlockPosition, end: LandBlockPosition, roads: Set<LandBlockPosition>): List<LandBlockPosition>? {
            if (start !in roads || end !in roads) return null
            if (start == end) return listOf(start)
            val best = hashMapOf(start to 0L)
            val parent = HashMap<LandBlockPosition, LandBlockPosition>()
            // Equal entries are alike, so a heap's order among them cannot show.
            val heap = PriorityQueue<Reached>()
            heap += Reached(0L, start)
            var settled = 0
            while (true) {
                val (metres, cell) = heap.poll() ?: return null
                if (metres != best[cell]) continue
                if (cell == end) return generateSequence(end) { parent[it] }.toList().reversed()
                settled += 1
                if (settled > SEARCH_LIMIT) return null
                for (dr in -1L..1L) {
                    for (dc in -1L..1L) {
                        val next = LandBlockPosition(cell.row + dr, cell.column + dc)
                        if (next == cell || next !in roads) continue
                        val way = metres + if (dr != 0L && dc != 0L) RoadGrid.DIAGONAL_METRES else RoadGrid.STRAIGHT_METRES
                        val known = best[next]
                        if (known == null || way < known) {
                            best[next] = way
                            parent[next] = cell
                            heap += Reached(way, next)
                        }
                    }
                }
            }
        }

        /** The line from the first stop through each to [station], or to the last stop; straight where no road joins two. */
        fun points(stops: List<LandBlockPosition>, station: CatalogPlanPoint?, roads: Set<LandBlockPosition>): List<CatalogPlanPoint> {
            val points = ArrayList<CatalogPlanPoint>()
            for ((from, to) in ends(stops, station).zipWithNext()) {
                val cells = cells(from, to, roads) ?: listOf(from, to)
                (if (points.isEmpty()) cells else cells.drop(1)).mapTo(points, ::middle)
            }
            if (points.isEmpty()) stops.firstOrNull()?.let { points += middle(it) }
            if (station != null) points += station
            return points
        }

        /** Whether the road cells join each stop to the next, and the last to [station]. */
        fun joins(stops: List<LandBlockPosition>, station: CatalogPlanPoint?, roads: Set<LandBlockPosition>): Boolean =
            ends(stops, station).zipWithNext().all { (from, to) -> cells(from, to, roads) != null }

        private fun ends(stops: List<LandBlockPosition>, station: CatalogPlanPoint?): List<LandBlockPosition> =
            stops + listOfNotNull(station?.let(::cell))
    }

    // endregion

    // region Words and cards

    /** The words for buses (`BusRouteText`). */
    object Text {
        fun distance(metres: Long, words: Words): String {
            if (metres < 1_000L) return words.text("{0} m", "$metres 公尺", metres)
            val tenths = (metres + 50L) / 100L
            return words.text("{0}.{1} km", "${tenths / 10L}.${tenths % 10L} 公里", tenths / 10L, tenths % 10L)
        }

        internal fun stops(count: Int): String = if (count == 1) "1 stop" else "$count stops"

        internal fun buses(count: Int): String = if (count == 1) "1 bus" else "$count buses"

        fun name(id: RouteID, city: Boolean, words: Words): String = if (city) {
            words.text("City bus {0}", "市區公車 ${id.rawValue} 號", id.rawValue)
        } else {
            words.text("Feeder bus {0}", "接駁公車 ${id.rawValue} 號", id.rawValue)
        }

        fun vehicleName(vehicle: BusVehicleKind, words: Words): String = when (vehicle) {
            BusVehicleKind.MINIBUS -> words.text("Minibus", "小巴")
            BusVehicleKind.STANDARD -> words.text("Standard Bus", "標準公車")
            BusVehicleKind.ELECTRIC -> words.text("Electric Bus", "電動公車")
            BusVehicleKind.ARTICULATED -> words.text("Articulated Bus", "雙節公車")
            BusVehicleKind.COACH -> words.text("Express Coach", "城際客運")
        }

        fun vehicleSpec(vehicle: BusVehicleKind, words: Words): String {
            val name = vehicleName(vehicle, words)
            val kmh = vehicle.metresPerHour / 1_000L
            return words.text("{0} ({1} pax · {2} km/h)", "$name（${vehicle.capacity} 人 · $kmh km/h）", name, vehicle.capacity, kmh)
        }

        fun schedulePresetName(preset: SchedulePreset, words: Words): String = when (preset) {
            SchedulePreset.ALL_DAY -> words.text("All day", "全天等距")
            SchedulePreset.DAYTIME_ONLY -> words.text("Peak/Off-peak (no night)", "尖離峰（夜間停駛）")
            SchedulePreset.PEAK_OFF_PEAK_NIGHT -> words.text("Peak/Off-peak + Night", "尖離峰＋夜間")
        }

        /** `groupedText`: a comma every three digits. */
        internal fun grouped(value: Long): String {
            val digits = value.toString().removePrefix("-")
            val text = digits.reversed().chunked(3).joinToString(",").reversed()
            return if (value < 0L) "-$text" else text
        }
    }

    /** A route as the station panel lists it (`BusRouteCard`). */
    data class Card(
        val id: RouteID,
        val title: String,
        val wayText: String,
        val serviceText: String,
        val dayText: String,
        /** The last day's fares and subsidy less its cost; `null` before one. */
        val net: Money?,
        val headway: Long,
        val buses: Int,
        val vehicle: BusVehicleKind,
        val vehicleText: String,
        val schedulePreset: SchedulePreset,
        val satisfaction: Long?,
    )

    /** The cards of the routes feeding [station], or with `null` of the city routes, by number. */
    fun cards(world: World, station: StationID?, texts: Texts): List<Card> =
        world.busRoutes.filter { it.station == station }.map { card(it, world, texts) }

    private fun card(route: Route, world: World, texts: Texts): Card {
        val words = texts.words
        val distance = Text.distance(route.metres, words)
        var way = words.text("{0} · {1}", "$distance · ${route.stops.size} 個站牌", distance, Text.stops(route.stops.size))
        val transfer = if (route.station == null) world.station(route.transfer)?.name else null
        if (transfer != null) way += words.text(" · trains at {0}", " · 可在${transfer}站轉乘", transfer)
        val headway = route.headway
        val service = if (headway != null) {
            words.text("A bus every {0} min · {1}", "每 $headway 分一班 · ${route.buses} 輛車", headway, Text.buses(route.buses))
        } else {
            words.text("No buses: it does not run.", "沒有車：路線停駛中。")
        }
        return Card(
            id = route.id,
            title = Text.name(route.id, route.station == null, words),
            wayText = way,
            serviceText = service,
            dayText = dayText(route.lastDay, texts),
            net = route.lastDay?.net,
            headway = route.service.averageMinutes,
            buses = route.buses,
            vehicle = route.vehicle,
            vehicleText = Text.vehicleName(route.vehicle, words),
            schedulePreset = SchedulePreset.of(route.service),
            satisfaction = route.lastDay?.satisfaction,
        )
    }

    private fun dayText(last: Day?, texts: Texts): String {
        val words = texts.words
        if (last == null) return words.text("No whole day run yet.", "還沒跑滿一天。")
        val riders = Text.grouped(last.riders)
        val fares = texts.money(last.fares)
        val cost = texts.money(last.cost)
        val net = texts.money(last.net)
        val day = if (last.subsidy > Money.ZERO) {
            val subsidy = texts.money(last.subsidy)
            words.text(
                "Last day: {0} riders · fares {1} · subsidy {2} · cost {3} · {4}",
                "前一天：$riders 人搭 · 票收 $fares · 補貼 $subsidy · 成本 $cost · $net", riders, fares, subsidy, cost, net,
            )
        } else {
            words.text(
                "Last day: {0} riders · fares {1} · cost {2} · {3}",
                "前一天：$riders 人搭 · 票收 $fares · 成本 $cost · $net", riders, fares, cost, net,
            )
        }
        val score = last.satisfaction ?: return day
        return day + words.text(" · satisfaction {0}/100", " · 滿意度 $score/100", score)
    }

    // endregion

    // region What the map draws

    /** A stop's number from the station out, and the real stop's name or the road's (`BusStopLabel`). */
    data class StopLabel(val number: Int, val name: String?)

    /** The routes on the map, and the one drawn (`BusMapOverlay`). */
    data class MapOverlay(
        val routes: List<OverlayRoute>,
        val draft: OverlayDraft?,
        /** Whether the stops are numbered pins with their names: while the bus tool is open. */
        val showsLabels: Boolean,
        val realStops: RealStopsRound?,
    )

    data class OverlayRoute(
        val id: RouteID,
        /** The line whose colour it takes, or none. */
        val line: LinePaint?,
        /** The farthest stop first and the station last; a city route's from its first stop. */
        val points: List<CatalogPlanPoint>,
        val stops: List<CatalogPlanPoint>,
        /** A route of no bus is drawn faint. */
        val runs: Boolean,
        val labels: List<StopLabel>,
        /** The two ends no bus road joins any more, or none. */
        val broken: List<CatalogPlanPoint> = emptyList(),
    ) {
        /** The way its arrows point along: to the station (`arrows(every:)`). */
        val arrowWay: List<CatalogPlanPoint> get() = points
    }

    data class OverlayDraft(
        /** From the station out. */
        val points: List<CatalogPlanPoint>,
        val stops: List<CatalogPlanPoint>,
        val station: CatalogPlanPoint?,
        val broken: List<CatalogPlanPoint>,
        val isBuildable: Boolean,
        val labels: List<StopLabel>,
    ) {
        /** The way its arrows point along: to the station (`arrows(every:)`). */
        val arrowWay: List<CatalogPlanPoint> get() = points.reversed()
    }

    // endregion

    // region The rest of the session

    /** An end of a leg (`BusEnd`). */
    data class End(val point: CatalogPlanPoint, val isStation: Boolean = false)

    /** A way along the base map's roads (`BusWay`). */
    data class Way(
        val points: List<CatalogPlanPoint>,
        /** The metres of every leg; `null` when one is broken. */
        val legMetres: List<Long>?,
        /** Every stop, and last the station when there is one. */
        val stops: List<CatalogPlanPoint>,
        val firstBroken: Int? = null,
    ) {
        val broken: List<CatalogPlanPoint> get() = if (firstBroken == null) emptyList() else stops.subList(firstBroken, firstBroken + 2)
    }

    /** The base map's bus roads (`BusRoads`). */
    interface Roads {
        /** Changes with the player's own roads. */
        val ownVersion: Int

        fun useOwnRoads(cells: Set<LandBlockPosition>)

        /** Where on a road a stop at [point] goes, on the side a bus from [from] or on to [leadingTo] takes; `null` where none is near. */
        fun place(point: CatalogPlanPoint, within: Double, accepting: (CatalogPlanPoint) -> Boolean, leadingTo: End?, from: End?): CatalogPlanPoint?

        fun way(stops: List<CatalogPlanPoint>, station: CatalogPlanPoint?): Way

        fun wayOfSaved(stops: List<LandBlockPosition>, station: CatalogPlanPoint?): Way

        fun roadName(point: CatalogPlanPoint, language: RailDiscoveryEngine.Language): String?
    }

    data class RealStop(val name: String, val point: CatalogPlanPoint)

    /** The real stops round a place (`RealBusStops`). */
    fun interface RealStopsRound {
        /** The stop nearest [point] within 25 m. */
        fun nearest(point: CatalogPlanPoint): RealStop?
    }

    /** The app's real bus files (`RealBusLibrary`). */
    fun interface RealStops {
        fun stops(around: CatalogPlanPoint): RealStopsRound?
    }

    enum class ToolMode { ROUTES, ROADS, FERRIES }

    data class Message(val isFailure: Boolean, val text: String)

    /** An edit of the world the player asks for (`PlayerCommand.Edit`). */
    sealed interface Edit {
        data class Create(
            /** `null` for a city route. */
            val station: StationID?,
            val stops: List<LandBlockPosition>,
            val legMetres: List<Long>?,
            val service: Service,
            val buses: Int,
            val vehicle: BusVehicleKind,
        ) : Edit

        data class Revise(
            val route: RouteID,
            val stops: List<LandBlockPosition>,
            val legMetres: List<Long>?,
            val service: Service,
            val buses: Int,
            val vehicle: BusVehicleKind,
        ) : Edit

        data class SetCount(val route: RouteID, val buses: Int) : Edit

        data class SetRuns(val route: RouteID, val service: Service) : Edit

        data class SetVehicle(val route: RouteID, val vehicle: BusVehicleKind) : Edit

        data class Remove(val route: RouteID) : Edit
    }

    /** What the bus tool uses of the rest of `GameSession`. */
    interface Host {
        val texts: Texts
        val world: World
        val isBusTool: Boolean
        val mode: ToolMode

        /** Neither the tutorial nor a lesson (`offersBusTool`). */
        val offersBusTool: Boolean

        /** The base map's roads where it covers the world; `null` on any other map. */
        val roads: Roads?
        val realStops: RealStops?

        /** What the player is told; `null` takes it away. */
        fun show(message: Message?)

        /** `selectTool(.bus)`, only asked for with another tool chosen. */
        fun selectBusTool()

        /** `setBusMode(.routes)`, only asked for in another mode. */
        fun selectRoutesMode()

        fun tapRoad(point: CatalogPlanPoint)

        fun tapFerry(point: CatalogPlanPoint)

        fun clearFerryDraft()

        /** Reads the land within [reach] of [point] into the world (`readLand(within:of:)`). */
        fun readLand(reach: Long, point: CatalogPlanPoint)

        /**
         * Reads what is round [station] off the main thread, dropping any read
         * begun before, then gives its real stops to [Session.finishReadAhead]
         * with [serial].
         */
        fun readAhead(station: CatalogPlanPoint, serial: Int)

        /** Runs [edit]: tells the player [message] of the world before and after it, or why it was refused. Whether it was done. */
        fun perform(edit: Edit, message: (before: World, after: World) -> String): Boolean
    }

    // endregion

    /** The bus tool's part of `GameSession`. */
    class Session(private val host: Host) {
        var draft: Draft = Draft()
            private set
        var preview: Preview? = null
            private set

        /** The drawn route's way, from the station out. */
        var draftPath: List<CatalogPlanPoint> = emptyList()
            private set

        private data class NameKey(val pin: CatalogPlanPoint, val station: CatalogPlanPoint, val language: RailDiscoveryEngine.Language)

        /** A saved route's way, kept for what it was worked out for (`BusPathMemo`). */
        private class PathMemo(
            val stops: List<LandBlockPosition>,
            val station: CatalogPlanPoint?,
            val onRoads: Boolean,
            val ownRoads: Int,
            val points: List<CatalogPlanPoint>,
            val pins: List<CatalogPlanPoint>,
            val broken: List<CatalogPlanPoint> = emptyList(),
        )

        private data class ReadAhead(val station: CatalogPlanPoint, val serial: Int)

        private val pathMemo = HashMap<RouteID, PathMemo>()
        private val realStopsMemo = HashMap<CatalogPlanPoint, RealStopsRound>()
        private val nameMemo = HashMap<NameKey, String?>()
        private var readAhead: ReadAhead? = null
        private var readsStarted = 0

        private val words: Words get() = host.texts.words
        private val world: World get() = host.world

        /** Whether the bus tool draws routes: in a game with roads, outside the tutorial and the lessons. */
        val allowsBusTool: Boolean get() = world.roads != null && host.offersBusTool

        val allowsFerryMode: Boolean get() = host.offersBusTool

        /** For the host, when it opens another map or is given other real stops: what was read is forgotten. */
        fun forgetReads() {
            realStopsMemo.clear()
            nameMemo.clear()
            readAhead = null
        }

        /** The base map's bus roads with the player's own (`busRoads`). */
        private fun busRoads(): Roads? {
            val grid = world.roads ?: return null
            return host.roads?.also { it.useOwnRoads(grid.built) }
        }

        /** A tap with the bus tool: picks the station, puts a stop on a road or takes one away (`tapBusTool(at:reach:)`). */
        fun tap(point: CatalogPlanPoint, reach: Long) {
            if (!LandBlocksEngine.contains(world.bounds, point)) return
            if (host.mode == ToolMode.FERRIES) {
                host.show(null)
                host.tapFerry(point)
                return
            }
            if (world.roads == null) return
            host.show(null)
            if (host.mode == ToolMode.ROADS) {
                host.tapRoad(point)
                return
            }
            readLandUnderTap(point)
            val roads = world.roads ?: return
            if (draft.isBegun) tapStop(point, roads) else begin(point, reach, roads)
        }

        private fun begin(point: CatalogPlanPoint, reach: Long, roads: RoadGrid) {
            val station = stationNear(point, reach)
            if (station != null) {
                if (cell(station.location) !in roads) {
                    fail(
                        "No road reaches {0} yet: build its station road in the station's panel first.",
                        "${station.name} 還沒有路接到：先在車站面板鋪站前路。", station.name,
                    )
                    return
                }
                draft = draft.copy(station = station.id)
            } else {
                draft = draft.copy(city = true)
                if (!placeStop(point, roads)) {
                    draft = draft.copy(city = false)
                    fail("Tap a station for a bus to it, or a road to start a city bus route.", "點車站開接駁公車，或點路面開市區公車。")
                    return
                }
            }
            refreshPreview()
        }

        private fun tapStop(point: CatalogPlanPoint, roads: RoadGrid) {
            val pins = draft.pins
            // From here on a tap reaches 25 m, however far the finger's reach is.
            val reach = SNAP_REACH.toLong() * WorldCoordinate.UNITS_PER_METRE
            val taken = if (busRoads() != null) {
                pins.indices.minByOrNull { squaredDistance(pins[it], point) }?.takeIf { squaredDistance(pins[it], point) <= reach * reach }
            } else {
                draft.stops.indexOf(cell(point)).takeIf { it >= 0 }
            }
            val isEmpty = !draft.city && draft.stops.isEmpty() && draft.route == null
            val other = if (taken == null && isEmpty) stationNear(point, reach / 2L) else null
            if (taken != null) {
                draft = draft.removing(taken).released
            } else if (other != null && other.id != draft.station && cell(other.location) in roads) {
                draft = draft.copy(station = other.id)
            } else {
                if (draft.stops.size >= MAXIMUM_STOPS) {
                    fail("A bus route has at most {0} stops.", "一條公車路線最多 $MAXIMUM_STOPS 個站牌。", MAXIMUM_STOPS)
                    return
                }
                if (!placeStop(point, roads)) {
                    fail("Bus stops go on roads.", "公車站牌要放在路上。")
                    return
                }
            }
            refreshPreview()
        }

        private fun fail(english: String, chinese: String, vararg arguments: Any) =
            host.show(Message(isFailure = true, text = words.text(english, chinese, *arguments)))

        /** The station nearest [point] within [reach], the lower ID of two as near (`station(near:within:)`). */
        private fun stationNear(point: CatalogPlanPoint, reach: Long): Station? {
            if (reach < 0L || reach > WorldCoordinate.LIMIT) return null
            return world.stations.filter {
                Math.abs(it.location.x - point.x) <= reach && Math.abs(it.location.y - point.y) <= reach &&
                    squaredDistance(it.location, point) <= reach * reach
            }.minByOrNull { squaredDistance(it.location, point) }
        }

        /** Puts a stop on the road at [point]: at a real stop near it first (`placeBusStop(at:roads:)`). Whether a road was there. */
        private fun placeStop(point: CatalogPlanPoint, roads: RoadGrid): Boolean {
            val cell = cell(point)
            var place = middle(cell)
            val onRoads = busRoads()
            if (onRoads != null) {
                val station = world.station(draft.station)?.location
                val before = draft.pins.lastOrNull()?.let { End(it) } ?: station?.let { End(it, isStation = true) }
                fun onARoad(near: CatalogPlanPoint): CatalogPlanPoint? = onRoads.place(
                    near, SNAP_REACH, { cell(it) in roads }, leadingTo = if (draft.city) null else before, from = if (draft.city) before else null,
                )
                val real = realStops(draftCentre ?: point)?.nearest(point)
                val pin = real?.let { onARoad(it.point) } ?: onARoad(point)
                if (pin != null) place = pin else if (cell !in roads.built) return false
            } else if (cell !in roads) {
                return false
            }
            draft = draft.adding(cell(place), place)
            return true
        }

        /** Reads the land a stop at [point] would reach, where it is read as it is needed (`readLandUnderBusTap(at:)`). */
        private fun readLandUnderTap(point: CatalogPlanPoint) {
            val read = world.landBlocks ?: return
            if (LandBlocksEngine.blocks(STOP_REACH, point, world.bounds).any { it !in read }) host.readLand(STOP_REACH, point)
        }

        /** Where the drawn route's real stops and names are looked for round. */
        private val draftCentre: CatalogPlanPoint? get() = world.station(draft.station)?.location ?: draft.pins.firstOrNull()

        /** The real bus stops round [station], read when first asked. */
        fun realStops(station: CatalogPlanPoint): RealStopsRound? {
            if (busRoads() == null) return null
            val library = host.realStops ?: return null
            return realStopsMemo[station] ?: library.stops(station)?.also { realStopsMemo[station] = it }
        }

        /** Begins reading what the tool will ask for round station [id]; it changes no result (`readBusesAhead(for:)`). */
        fun readAhead(id: StationID) {
            if (!host.isBusTool || busRoads() == null) return
            val station = world.station(id)?.location ?: return
            if (readAhead?.station == station) return
            readsStarted += 1
            readAhead = ReadAhead(station, readsStarted)
            host.readAhead(station, readsStarted)
        }

        /** Keeps the real stops a read found, unless another has begun since. */
        fun finishReadAhead(serial: Int, station: CatalogPlanPoint, stops: RealStopsRound?) {
            if (readAhead?.serial == serial && stops != null) realStopsMemo.putIfAbsent(station, stops)
        }

        /** A stop's name on the map: the real stop's within 25 m, else the road's (`busStopName(at:near:)`). */
        fun stopName(pin: CatalogPlanPoint, station: CatalogPlanPoint): String? {
            val roads = busRoads() ?: return null
            val key = NameKey(pin, station, words.language)
            if (key !in nameMemo) nameMemo[key] = realStops(station)?.nearest(pin)?.name ?: roads.roadName(pin, words.language)
            return nameMemo[key]
        }

        /** Takes back the last stop, then the station (`removeLastBusStop()`). */
        fun removeLast() {
            if (draft.stops.isEmpty()) {
                if (draft.route != null) return
                draft = draft.copy(station = null)
            } else {
                draft = draft.removing(draft.stops.size - 1).released
            }
            refreshPreview()
        }

        fun clear() {
            draft = Draft()
            preview = null
            draftPath = emptyList()
            host.clearFerryDraft()
        }

        fun setDraftHeadway(minutes: Long) = change(draft.copy(service = draft.schedulePreset.service(minutes)))

        fun setDraftSchedulePreset(preset: SchedulePreset) = change(draft.copy(service = preset.service(draft.headway)))

        fun setDraftBuses(buses: Int) = change(draft.copy(buses = buses.coerceIn(1, MAXIMUM_BUSES)))

        fun setDraftVehicle(vehicle: BusVehicleKind) = change(draft.copy(vehicle = vehicle))

        private fun change(next: Draft) {
            if (next == draft) return
            draft = next
            refreshPreview()
        }

        /** Opens the drawn route, or saves the one edited, and pays for it. Whether it did (`confirmBusRoute()`). */
        fun confirm(): Boolean {
            if (!draft.isBegun || preview?.canOpen != true) return false
            val drawn = draft
            val edit = if (drawn.route != null) {
                Edit.Revise(drawn.route, drawn.coreStops, drawn.legMetres, drawn.service, drawn.buses, drawn.vehicle)
            } else {
                Edit.Create(if (drawn.city) null else drawn.station, drawn.coreStops, drawn.legMetres, drawn.service, drawn.buses, drawn.vehicle)
            }
            val done = host.perform(edit) { before, after ->
                val price = host.texts.money(before.balance - after.balance)
                if (drawn.city) {
                    val name = Text.name(drawn.route ?: after.busRoutes.lastOrNull()?.id ?: RouteID(0L), city = true, words)
                    if (drawn.route == null) {
                        words.text("{0} now runs, for {1}.", "${name}開通了，花費 $price。", name, price)
                    } else {
                        words.text("{0} is changed, for {1}.", "${name}改好了，花費 $price。", name, price)
                    }
                } else {
                    val name = after.station(drawn.station)?.name ?: ""
                    if (drawn.route == null) {
                        words.text("A bus now runs to {0}, for {1}.", "接到${name}的公車開通了，花費 $price。", name, price)
                    } else {
                        words.text("The bus route to {0} is changed, for {1}.", "接到${name}的公車改好了，花費 $price。", name, price)
                    }
                }
            }
            if (done) clear()
            return done
        }

        /** Opens the tool on route [id], to move its stops (`editBusRoute(_:)`). */
        fun edit(id: RouteID) {
            val route = world.route(id) ?: return
            openRoutes()
            val stops = if (route.station == null) route.stops else route.stops.reversed()
            var points = stops.map(::middle)
            if (route.station != null) {
                readAhead(route.station)
                val roads = busRoads()
                val station = world.station(route.station)
                if (roads != null && station != null) points = roads.wayOfSaved(route.stops, station.location).stops.dropLast(1).reversed()
            } else {
                busRoads()?.let { points = it.wayOfSaved(route.stops, null).stops }
            }
            draft = Draft(
                station = route.station, city = route.station == null, stops = stops, stopPoints = points,
                service = route.service, buses = route.buses, vehicle = route.vehicle, route = id,
            )
            refreshPreview()
        }

        /** Opens the tool with a new route from station [id] (`startBusRoute(from:)`). */
        fun start(id: StationID) {
            openRoutes()
            clear()
            draft = draft.copy(station = id)
            refreshPreview()
        }

        /** Another tool or mode chosen lets go of what is drawn. */
        private fun openRoutes() {
            if (!host.isBusTool) {
                host.selectBusTool()
                clear()
            }
            if (host.mode != ToolMode.ROUTES) {
                host.selectRoutesMode()
                clear()
                host.show(null)
            }
        }

        fun setBusCount(id: RouteID, buses: Int) {
            host.perform(Edit.SetCount(id, buses)) { before, after ->
                val price = before.balance - after.balance
                val count = Text.buses(buses)
                if (price > Money.ZERO) {
                    val paid = host.texts.money(price)
                    words.text("{0} now run, for {1}.", "現在跑 $buses 輛車，花費 $paid。", count, paid)
                } else {
                    words.text("{0} now run.", "現在跑 $buses 輛車。", count)
                }
            }
            refreshPreview()
        }

        fun setBusHeadway(id: RouteID, minutes: Long) {
            val preset = world.route(id)?.let { SchedulePreset.of(it.service) } ?: SchedulePreset.ALL_DAY
            host.perform(Edit.SetRuns(id, preset.service(minutes))) { _, _ ->
                words.text("A bus every {0} min from now on.", "之後每 $minutes 分一班。", minutes)
            }
            refreshPreview()
        }

        fun setBusSchedulePreset(id: RouteID, preset: SchedulePreset) {
            val peak = world.route(id)?.service?.averageMinutes ?: Draft.DEFAULT_HEADWAY
            host.perform(Edit.SetRuns(id, preset.service(peak))) { _, _ ->
                val label = Text.schedulePresetName(preset, words)
                words.text("Schedule set to {0}.", "班次模式已改為$label。", label)
            }
            refreshPreview()
        }

        fun setBusVehicle(id: RouteID, vehicle: BusVehicleKind) {
            host.perform(Edit.SetVehicle(id, vehicle)) { before, after ->
                val price = before.balance - after.balance
                val name = Text.vehicleName(vehicle, words)
                if (price > Money.ZERO) {
                    val paid = host.texts.money(price)
                    words.text("Switched to {0}, for {1}.", "已換成$name，花費 $paid。", name, paid)
                } else {
                    words.text("Switched to {0}.", "已換成$name。", name)
                }
            }
            refreshPreview()
        }

        /** Closes route [id]; its stops and buses are not sold back. */
        fun remove(id: RouteID) {
            if (draft.route == id) clear()
            host.perform(Edit.Remove(id)) { _, _ -> words.text("The bus route is closed.", "公車路線停駛了。") }
        }

        /** Works the preview and the way out again (`refreshBusPreview()`). */
        fun refreshPreview() {
            draft.station?.let(::readAhead)
            draft = draft.copy(legMetres = null)
            draftPath = emptyList()
            var broken: Int? = null
            val station = world.station(draft.station)?.location
            val grid = world.roads
            if ((station != null || draft.city) && draft.stops.isNotEmpty() && grid != null) {
                val onRoads = busRoads()
                if (onRoads != null) {
                    val way = onRoads.way(draft.corePoints, station)
                    draft = draft.copy(legMetres = way.legMetres)
                    broken = way.firstBroken
                    draftPath = way.points.reversed()
                } else {
                    draftPath = RoadPath.points(draft.coreStops, station, grid.allCells).reversed()
                }
            }
            preview = Preview.make(draft, world, host.texts, broken)
        }

        /** The routes and the one drawn, for the map; `null` with neither (`busMapOverlay`). */
        fun overlay(): MapOverlay? {
            val roads = world.roads
            if (roads == null || (world.busRoutes.isEmpty() && !draft.isBegun)) return null
            val onRoads = busRoads()
            val isTool = host.isBusTool
            val routes = world.busRoutes.filter { it.id != draft.route || !isTool }.mapNotNull { overlayRoute(it, roads, onRoads, isTool) }
            val centre = if (isTool && host.mode == ToolMode.ROUTES && draft.isBegun) draftCentre else null
            return MapOverlay(
                routes = routes,
                draft = centre?.let(::overlayDraft),
                showsLabels = isTool,
                realStops = centre?.let(::realStops),
            )
        }

        private fun overlayDraft(centre: CatalogPlanPoint): OverlayDraft = OverlayDraft(
            points = draftPath,
            stops = draft.pins,
            station = world.station(draft.station)?.location,
            broken = preview?.brokenLeg.orEmpty(),
            isBuildable = preview?.canOpen == true,
            labels = draft.pins.mapIndexed { index, pin -> StopLabel(index + 1, stopName(pin, centre)) },
        )

        private fun overlayRoute(route: Route, roads: RoadGrid, onRoads: Roads?, isTool: Boolean): OverlayRoute? {
            val station = world.station(route.station)
            if (route.station != null && station == null) return null
            val first = route.stops.firstOrNull() ?: return null
            val at = station?.location
            val ownRoads = onRoads?.ownVersion ?: 0
            val memo = pathMemo[route.id]?.takeIf {
                it.stops == route.stops && it.station == at && it.onRoads == (onRoads != null) && it.ownRoads == ownRoads
            } ?: path(route, at, roads, onRoads, ownRoads).also { pathMemo[route.id] = it }
            val centre = at ?: middle(first)
            return OverlayRoute(
                id = route.id,
                line = station?.let { world.firstLine(it.id) },
                points = memo.points,
                stops = memo.pins,
                runs = route.buses > 0,
                labels = memo.pins.mapIndexed { index, pin ->
                    // GameCore lists the farthest first; the numbers count from the station.
                    StopLabel(if (at != null) memo.pins.size - index else index + 1, if (isTool) stopName(pin, centre) else null)
                },
                broken = memo.broken,
            )
        }

        private fun path(route: Route, station: CatalogPlanPoint?, roads: RoadGrid, onRoads: Roads?, ownRoads: Int): PathMemo {
            if (onRoads == null) {
                return PathMemo(route.stops, station, false, 0, RoadPath.points(route.stops, station, roads.allCells), route.stops.map(::middle))
            }
            val way = onRoads.wayOfSaved(route.stops, station)
            return PathMemo(route.stops, station, true, ownRoads, way.points, if (station == null) way.stops else way.stops.dropLast(1), way.broken)
        }
    }
}
