package io.github.a91453.railwaygame

// Decision 1741 (ANDROID-P35-LIVE-ADVISORS-MULTIREGION): the four read-only
// advisor snapshots of decision 1736 (`rg_world_line_capacity_json`,
// `rg_world_station_dwell_json`, `rg_world_bus_routes_json`,
// `rg_world_air_freight_json`), read into typed Kotlin, and what each advisor
// card takes from them. Pure Kotlin, no `org.json` (Android's is a stub in JVM
// unit tests) and no dependency: [MiniJson] reads the small, whole-number JSON
// GameCore writes. Anything it cannot read gives `null`, and the cards then
// keep their estimates (decision 1734), so an empty world, an old library or a
// JVM test without the native library changes nothing.

/** A JSON value as [MiniJson] reads it. Numbers are whole (decision 1736 writes no fractions). */
sealed interface JsonValue {
    data object Null : JsonValue
    data class Bool(val value: Boolean) : JsonValue
    data class Number(val value: Long) : JsonValue
    data class Text(val value: String) : JsonValue
    data class Array(val items: List<JsonValue>) : JsonValue
    data class Object(val members: Map<String, JsonValue>) : JsonValue {
        fun long(key: String): Long? = (members[key] as? Number)?.value
        fun int(key: String): Int? = long(key)?.takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }?.toInt()
        fun bool(key: String): Boolean? = (members[key] as? Bool)?.value
        fun string(key: String): String? = (members[key] as? Text)?.value
        fun obj(key: String): Object? = members[key] as? Object
        fun array(key: String): List<JsonValue>? = (members[key] as? Array)?.items
        fun objects(key: String): List<Object>? = array(key)?.map { it as? Object ?: return null }
    }
}

/**
 * A strict reader of RFC 8259 JSON limited to what GameCore writes: whole
 * numbers within a Long (a fraction or exponent is refused), strings with
 * every escape, nesting up to [MAX_DEPTH]. `null` for anything malformed,
 * never an exception.
 */
object MiniJson {
    const val MAX_DEPTH = 32

    fun parse(text: String?): JsonValue? {
        if (text.isNullOrEmpty()) return null
        val reader = Reader(text)
        return try {
            val value = reader.value(0)
            reader.skipSpace()
            if (reader.atEnd()) value else null
        } catch (_: Malformed) {
            null
        }
    }

    fun parse(bytes: ByteArray?): JsonValue? = bytes?.let { parse(String(it, Charsets.UTF_8)) }

    fun parseObject(bytes: ByteArray?): JsonValue.Object? = parse(bytes) as? JsonValue.Object

    fun parseObject(text: String?): JsonValue.Object? = parse(text) as? JsonValue.Object

    private class Malformed : Exception() {
        override fun fillInStackTrace(): Throwable = this
    }

    private class Reader(val text: String) {
        var at = 0

        fun atEnd() = at >= text.length

        fun skipSpace() {
            while (at < text.length && text[at] in " \t\r\n") at++
        }

        fun fail(): Nothing = throw Malformed()

        fun expect(word: String) {
            if (!text.startsWith(word, at)) fail()
            at += word.length
        }

        fun value(depth: Int): JsonValue {
            if (depth > MAX_DEPTH) fail()
            skipSpace()
            if (atEnd()) fail()
            return when (text[at]) {
                '{' -> obj(depth)
                '[' -> array(depth)
                '"' -> JsonValue.Text(string())
                't' -> { expect("true"); JsonValue.Bool(true) }
                'f' -> { expect("false"); JsonValue.Bool(false) }
                'n' -> { expect("null"); JsonValue.Null }
                else -> number()
            }
        }

        fun obj(depth: Int): JsonValue.Object {
            at++
            val members = LinkedHashMap<String, JsonValue>()
            skipSpace()
            if (!atEnd() && text[at] == '}') {
                at++
                return JsonValue.Object(members)
            }
            while (true) {
                skipSpace()
                if (atEnd() || text[at] != '"') fail()
                val key = string()
                skipSpace()
                if (atEnd() || text[at] != ':') fail()
                at++
                if (members.put(key, value(depth + 1)) != null) fail()
                skipSpace()
                if (atEnd()) fail()
                when (text[at++]) {
                    ',' -> continue
                    '}' -> return JsonValue.Object(members)
                    else -> fail()
                }
            }
        }

        fun array(depth: Int): JsonValue.Array {
            at++
            val items = ArrayList<JsonValue>()
            skipSpace()
            if (!atEnd() && text[at] == ']') {
                at++
                return JsonValue.Array(items)
            }
            while (true) {
                items.add(value(depth + 1))
                skipSpace()
                if (atEnd()) fail()
                when (text[at++]) {
                    ',' -> continue
                    ']' -> return JsonValue.Array(items)
                    else -> fail()
                }
            }
        }

        fun string(): String {
            at++
            val out = StringBuilder()
            while (true) {
                if (atEnd()) fail()
                val c = text[at++]
                when {
                    c == '"' -> return out.toString()
                    c == '\\' -> {
                        if (atEnd()) fail()
                        when (text[at++]) {
                            '"' -> out.append('"')
                            '\\' -> out.append('\\')
                            '/' -> out.append('/')
                            'b' -> out.append('\b')
                            'f' -> out.append('\u000C')
                            'n' -> out.append('\n')
                            'r' -> out.append('\r')
                            't' -> out.append('\t')
                            'u' -> {
                                if (at + 4 > text.length) fail()
                                val code = text.substring(at, at + 4).toIntOrNull(16) ?: fail()
                                out.append(code.toChar())
                                at += 4
                            }
                            else -> fail()
                        }
                    }
                    c < ' ' -> fail()
                    else -> out.append(c)
                }
            }
        }

        fun number(): JsonValue.Number {
            val start = at
            if (text[at] == '-') at++
            if (atEnd() || !text[at].isAsciiDigit()) fail()
            if (text[at] == '0' && at + 1 < text.length && text[at + 1].isAsciiDigit()) fail()
            while (at < text.length && text[at].isAsciiDigit()) at++
            if (at < text.length && text[at] in ".eE") fail()
            return JsonValue.Number(text.substring(start, at).toLongOrNull() ?: fail())
        }

        private fun Char.isAsciiDigit() = this in '0'..'9'
    }
}

// MARK: - Decision 1736 §3.1: a line's capacity

data class LineCapacityLegTelemetry(
    val fromStation: Long,
    val fromStationName: String?,
    val toStation: Long,
    val toStationName: String?,
    val lengthMetres: Long?,
    val tracks: Int,
    val isSingleTrack: Boolean,
    val travelSeconds: Long?,
)

data class LineCapacityTelemetry(
    val lineId: Long,
    val lineIndex: Int,
    val name: String,
    val code: String?,
    val isLoop: Boolean,
    val isFreight: Boolean,
    val hasFixedTimetable: Boolean,
    val trafficControl: Boolean,
    val assignedTrains: Int,
    val maximumTrains: Int?,
    val roundTripSeconds: Long?,
    val dwellSeconds: Long?,
    val terminalDwellSeconds: Long?,
    val currentHeadwayMinutes: Long?,
    val singleTrackLegCount: Int,
    val isSingleTrackBottleneck: Boolean,
    val legs: List<LineCapacityLegTelemetry>,
)

// MARK: - Decision 1736 §3.2: a station's dwell

data class StationNextTrainTelemetry(
    val trainId: Long,
    val lineId: Long?,
    val lineIndex: Int?,
    val cars: Int,
    val boardedPassengers: Long,
    val capacity: Long,
    val ratedCapacity: Long,
    val atPlatform: Boolean,
    val etaSeconds: Long,
    val latenessSeconds: Long,
    val isFreight: Boolean,
    val freightCarCount: Long,
    val cargoTons: Long,
    val cargoCapacityTons: Long,
)

data class StationDwellTelemetry(
    val stationId: Long,
    val stationIndex: Int,
    val name: String,
    val isDepot: Boolean,
    val isSignal: Boolean,
    val waitingPassengers: Long,
    val servedLineCount: Int,
    val platformCount: Int,
    val upcomingTrainCount: Int,
    val nextTrain: StationNextTrainTelemetry?,
)

// MARK: - Decision 1736 §3.3: bus routes

data class BusRouteTelemetry(
    val id: Long,
    val stationId: Long?,
    val stationName: String?,
    val feedsStationId: Long?,
    val feedsStationName: String?,
    val stopCount: Int,
    val lengthMetres: Long,
    val vehicleKind: String,
    val vehicleCapacity: Long,
    val busCount: Long,
    val headwayMinutes: Long?,
    val roundTripMinutes: Long,
    val dailyDepartures: Long,
    val dailyCapacity: Long,
    val ridersToday: Long,
    val localTrips: Long,
    val feederTrips: Long,
    val satisfactionScore: Long,
    val farePerRider: Long,
    val dailyCost: Long,
    val lastDay: Long?,
    val dailyFare: Long?,
    val dailySubsidy: Long?,
)

// MARK: - Decision 1736 §3.4: airports, air routes, freight lines

data class AirportTelemetry(
    val id: Long,
    val name: String,
    val englishName: String,
    val firstHour: Int,
    val lastHour: Int,
    val dailyFlights: Long,
    val dailyPassengers: Long,
    val longestRunwayMetres: Long?,
    val yesterdayFlights: Long,
    val yesterdayPassengers: Long,
)

data class AirRouteDayTelemetry(
    val day: Long,
    val passengers: Long,
    val fares: Long,
    val running: Long,
    val landingFees: Long,
    val closed: Boolean,
)

data class AirRouteTelemetry(
    val id: Long,
    val airport: Long,
    val airportName: String?,
    val destination: String,
    val farAirport: Long?,
    val metres: Long,
    val realDepartures: Long,
    val frequency: String,
    val aircraftSize: String,
    val seats: Long,
    val aircraft: Long,
    val departures: Long,
    val flightMinutes: Long,
    val turnaroundMinutes: Long,
    val groundMinutes: Long,
    val dailySeats: Long,
    val fare: Long,
    val flightCost: Long,
    val boughtDay: Long,
    val lastDay: AirRouteDayTelemetry?,
)

data class FreightTrainTelemetry(val trainId: Long, val cars: Int, val capacityTons: Long, val cargoTons: Long)

data class FreightLineTelemetry(
    val lineId: Long,
    val lineIndex: Int,
    val lineName: String,
    val assignedTrains: Int,
    val maxTrainCars: Int,
    val capacityTons: Long,
    val cargoTons: Long,
    val trains: List<FreightTrainTelemetry>,
)

data class AirFreightTelemetry(
    val airports: List<AirportTelemetry>,
    val airRoutes: List<AirRouteTelemetry>,
    val freightEnabled: Boolean,
    val tonsPerCar: Long,
    val freightLines: List<FreightLineTelemetry>,
)

/** What one refresh of the world thread read from GameCore for the advisor cards; each part `null` when it gave none. */
data class LiveAdvisorTelemetry(
    /** The selected line's capacity. */
    val lineCapacity: LineCapacityTelemetry? = null,
    /** The selected station's dwell. */
    val stationDwell: StationDwellTelemetry? = null,
    val busRoutes: List<BusRouteTelemetry>? = null,
    val airFreight: AirFreightTelemetry? = null,
) {
    val isEmpty: Boolean get() = lineCapacity == null && stationDwell == null && busRoutes == null && airFreight == null
}

/** Reads decision 1736's snapshots (schema [SCHEMA]); `null` for no snapshot, another schema, or a missing key. */
object AdvisorTelemetryJson {
    /** `advisorTelemetrySchema`. */
    const val SCHEMA = 1L

    private fun root(bytes: ByteArray?): JsonValue.Object? =
        MiniJson.parseObject(bytes)?.takeIf { it.long("schema") == SCHEMA }

    private fun root(text: String?): JsonValue.Object? =
        MiniJson.parseObject(text)?.takeIf { it.long("schema") == SCHEMA }

    fun lineCapacity(bytes: ByteArray?): LineCapacityTelemetry? = root(bytes)?.let(::lineCapacity)
    fun lineCapacity(text: String?): LineCapacityTelemetry? = root(text)?.let(::lineCapacity)
    fun stationDwell(bytes: ByteArray?): StationDwellTelemetry? = root(bytes)?.let(::stationDwell)
    fun stationDwell(text: String?): StationDwellTelemetry? = root(text)?.let(::stationDwell)
    fun busRoutes(bytes: ByteArray?): List<BusRouteTelemetry>? = root(bytes)?.let(::busRoutes)
    fun busRoutes(text: String?): List<BusRouteTelemetry>? = root(text)?.let(::busRoutes)
    fun airFreight(bytes: ByteArray?): AirFreightTelemetry? = root(bytes)?.let(::airFreight)
    fun airFreight(text: String?): AirFreightTelemetry? = root(text)?.let(::airFreight)

    private fun lineCapacity(o: JsonValue.Object): LineCapacityTelemetry? {
        val legs = o.objects("legs")?.map { leg ->
            LineCapacityLegTelemetry(
                fromStation = leg.long("fromStation") ?: return null,
                fromStationName = leg.string("fromStationName"),
                toStation = leg.long("toStation") ?: return null,
                toStationName = leg.string("toStationName"),
                lengthMetres = leg.long("lengthMetres"),
                tracks = leg.int("tracks") ?: return null,
                isSingleTrack = leg.bool("isSingleTrack") ?: return null,
                travelSeconds = leg.long("travelSeconds"),
            )
        } ?: return null
        return LineCapacityTelemetry(
            lineId = o.long("lineId") ?: return null,
            lineIndex = o.int("lineIndex") ?: return null,
            name = o.string("name") ?: return null,
            code = o.string("code"),
            isLoop = o.bool("isLoop") ?: return null,
            isFreight = o.bool("isFreight") ?: return null,
            hasFixedTimetable = o.bool("hasFixedTimetable") ?: return null,
            trafficControl = o.bool("trafficControl") ?: return null,
            assignedTrains = o.int("assignedTrains") ?: return null,
            maximumTrains = o.int("maximumTrains"),
            roundTripSeconds = o.long("roundTripSeconds"),
            dwellSeconds = o.long("dwellSeconds"),
            terminalDwellSeconds = o.long("terminalDwellSeconds"),
            currentHeadwayMinutes = o.long("currentHeadwayMinutes"),
            singleTrackLegCount = o.int("singleTrackLegCount") ?: return null,
            isSingleTrackBottleneck = o.bool("isSingleTrackBottleneck") ?: return null,
            legs = legs,
        )
    }

    private fun stationDwell(o: JsonValue.Object): StationDwellTelemetry? {
        val next = when (val raw = o.members["nextTrain"]) {
            null -> return null
            JsonValue.Null -> null
            is JsonValue.Object -> nextTrain(raw) ?: return null
            else -> return null
        }
        return StationDwellTelemetry(
            stationId = o.long("stationId") ?: return null,
            stationIndex = o.int("stationIndex") ?: return null,
            name = o.string("name") ?: return null,
            isDepot = o.bool("isDepot") ?: return null,
            isSignal = o.bool("isSignal") ?: return null,
            waitingPassengers = o.long("waitingPassengers") ?: return null,
            servedLineCount = o.int("servedLineCount") ?: return null,
            platformCount = o.int("platformCount") ?: return null,
            upcomingTrainCount = o.int("upcomingTrainCount") ?: return null,
            nextTrain = next,
        )
    }

    private fun nextTrain(o: JsonValue.Object): StationNextTrainTelemetry? = StationNextTrainTelemetry(
        trainId = o.long("trainId") ?: return null,
        lineId = o.long("lineId"),
        lineIndex = o.int("lineIndex"),
        cars = o.int("cars") ?: return null,
        boardedPassengers = o.long("boardedPassengers") ?: return null,
        capacity = o.long("capacity") ?: return null,
        ratedCapacity = o.long("ratedCapacity") ?: return null,
        atPlatform = o.bool("atPlatform") ?: return null,
        etaSeconds = o.long("etaSeconds") ?: return null,
        latenessSeconds = o.long("latenessSeconds") ?: return null,
        isFreight = o.bool("isFreight") ?: return null,
        freightCarCount = o.long("freightCarCount") ?: return null,
        cargoTons = o.long("cargoTons") ?: return null,
        cargoCapacityTons = o.long("cargoCapacityTons") ?: return null,
    )

    private fun busRoutes(o: JsonValue.Object): List<BusRouteTelemetry>? = o.objects("routes")?.map { r ->
        BusRouteTelemetry(
            id = r.long("id") ?: return null,
            stationId = r.long("stationId"),
            stationName = r.string("stationName"),
            feedsStationId = r.long("feedsStationId"),
            feedsStationName = r.string("feedsStationName"),
            stopCount = r.int("stopCount") ?: return null,
            lengthMetres = r.long("lengthMetres") ?: return null,
            vehicleKind = r.string("vehicleKind") ?: return null,
            vehicleCapacity = r.long("vehicleCapacity") ?: return null,
            busCount = r.long("busCount") ?: return null,
            headwayMinutes = r.long("headwayMinutes"),
            roundTripMinutes = r.long("roundTripMinutes") ?: return null,
            dailyDepartures = r.long("dailyDepartures") ?: return null,
            dailyCapacity = r.long("dailyCapacity") ?: return null,
            ridersToday = r.long("ridersToday") ?: return null,
            localTrips = r.long("localTrips") ?: return null,
            feederTrips = r.long("feederTrips") ?: return null,
            satisfactionScore = r.long("satisfactionScore") ?: return null,
            farePerRider = r.long("farePerRider") ?: return null,
            dailyCost = r.long("dailyCost") ?: return null,
            lastDay = r.long("lastDay"),
            dailyFare = r.long("dailyFare"),
            dailySubsidy = r.long("dailySubsidy"),
        )
    }

    private fun airFreight(o: JsonValue.Object): AirFreightTelemetry? {
        val airports = o.objects("airports")?.map { a ->
            AirportTelemetry(
                id = a.long("id") ?: return null,
                name = a.string("name") ?: return null,
                englishName = a.string("englishName") ?: return null,
                firstHour = a.int("firstHour") ?: return null,
                lastHour = a.int("lastHour") ?: return null,
                dailyFlights = a.long("dailyFlights") ?: return null,
                dailyPassengers = a.long("dailyPassengers") ?: return null,
                longestRunwayMetres = a.long("longestRunwayMetres"),
                yesterdayFlights = a.long("yesterdayFlights") ?: return null,
                yesterdayPassengers = a.long("yesterdayPassengers") ?: return null,
            )
        } ?: return null
        val routes = o.objects("airRoutes")?.map { r ->
            val lastDay = when (val raw = r.members["lastDay"]) {
                null -> return null
                JsonValue.Null -> null
                is JsonValue.Object -> AirRouteDayTelemetry(
                    day = raw.long("day") ?: return null,
                    passengers = raw.long("passengers") ?: return null,
                    fares = raw.long("fares") ?: return null,
                    running = raw.long("running") ?: return null,
                    landingFees = raw.long("landingFees") ?: return null,
                    closed = raw.bool("closed") ?: return null,
                )
                else -> return null
            }
            AirRouteTelemetry(
                id = r.long("id") ?: return null,
                airport = r.long("airport") ?: return null,
                airportName = r.string("airportName"),
                destination = r.string("destination") ?: return null,
                farAirport = r.long("farAirport"),
                metres = r.long("metres") ?: return null,
                realDepartures = r.long("realDepartures") ?: return null,
                frequency = r.string("frequency") ?: return null,
                aircraftSize = r.string("aircraftSize") ?: return null,
                seats = r.long("seats") ?: return null,
                aircraft = r.long("aircraft") ?: return null,
                departures = r.long("departures") ?: return null,
                flightMinutes = r.long("flightMinutes") ?: return null,
                turnaroundMinutes = r.long("turnaroundMinutes") ?: return null,
                groundMinutes = r.long("groundMinutes") ?: return null,
                dailySeats = r.long("dailySeats") ?: return null,
                fare = r.long("fare") ?: return null,
                flightCost = r.long("flightCost") ?: return null,
                boughtDay = r.long("boughtDay") ?: return null,
                lastDay = lastDay,
            )
        } ?: return null
        val freight = o.objects("freightLines")?.map { f ->
            FreightLineTelemetry(
                lineId = f.long("lineId") ?: return null,
                lineIndex = f.int("lineIndex") ?: return null,
                lineName = f.string("lineName") ?: return null,
                assignedTrains = f.int("assignedTrains") ?: return null,
                maxTrainCars = f.int("maxTrainCars") ?: return null,
                capacityTons = f.long("capacityTons") ?: return null,
                cargoTons = f.long("cargoTons") ?: return null,
                trains = f.objects("trains")?.map { t ->
                    FreightTrainTelemetry(
                        trainId = t.long("trainId") ?: return null,
                        cars = t.int("cars") ?: return null,
                        capacityTons = t.long("capacityTons") ?: return null,
                        cargoTons = t.long("cargoTons") ?: return null,
                    )
                } ?: return null,
            )
        } ?: return null
        return AirFreightTelemetry(
            airports = airports,
            airRoutes = routes,
            freightEnabled = o.bool("freightEnabled") ?: return null,
            tonsPerCar = o.long("tonsPerCar") ?: return null,
            freightLines = freight,
        )
    }
}

/**
 * What the advisor cards take from [LiveAdvisorTelemetry]: each answer is
 * `null` when the snapshot is missing, for another line or station, or holds
 * no record, and the card then keeps decision 1734's estimate.
 */
object LiveAdvisorInputs {
    /**
     * GameCore's own journey of [line] as the capacity advisor's snapshot:
     * the legs out in stop order and the same legs back, the tracks of each
     * leg, the line's maximum and its dwell times. `null` for another line,
     * no round trip, or a leg GameCore has no time for.
     */
    fun lineCapacity(line: LineSummary, live: LineCapacityTelemetry?): LineCapacitySnapshot? {
        val t = live ?: return null
        if (t.lineIndex != line.index || t.lineId != line.id) return null
        val roundTrip = t.roundTripSeconds?.takeIf { it > 0L } ?: return null
        if (t.legs.isEmpty() || t.assignedTrains <= 0) return null
        val out = t.legs.map { it.travelSeconds?.takeIf { s -> s >= 0L } ?: return null }
        val stops = if (t.isLoop) t.legs.size else t.legs.size + 1
        return LineCapacitySnapshot(
            hasRuns = t.hasFixedTimetable,
            isRing = t.isLoop,
            assignedTrainsets = t.assignedTrains,
            maximumTrainsets = t.maximumTrains,
            roundTripSeconds = roundTrip,
            legSeconds = out + out.asReversed(),
            dwellSeconds = t.dwellSeconds ?: LineCapacityPresenter.ESTIMATE_DWELL_SECONDS,
            terminalDwellSeconds = t.terminalDwellSeconds ?: LineCapacityPresenter.ESTIMATE_TERMINAL_DWELL_SECONDS,
            trafficControlEnabled = t.trafficControl,
            trackCounts = t.legs.map { it.tracks.coerceAtLeast(1) },
            canMeetAtStop = List(stops) { true },
        )
    }

    /** The dwell snapshot of the station [detail] shows; `null` for another station. */
    fun stationDwell(detail: StationDetail, live: StationDwellTelemetry?): StationDwellTelemetry? =
        live?.takeIf { it.stationIndex == detail.stationIndex && it.stationId == detail.stationId }

    /** The busiest bus route today (then the lowest number): the one the bus card prices. */
    fun primaryBusRoute(routes: List<BusRouteTelemetry>?): BusRouteTelemetry? =
        routes.orEmpty()
            .filter { it.lengthMetres > 0L && it.dailyDepartures > 0L && it.busCount > 0L }
            .minWithOrNull(compareByDescending<BusRouteTelemetry> { it.ridersToday }.thenBy { it.id })

    /** The air route with the most departures (then the lowest number): the one the rotation card flies. */
    fun primaryAirRoute(air: AirFreightTelemetry?): AirRouteTelemetry? =
        air?.airRoutes.orEmpty()
            .filter { it.departures > 0L && it.flightMinutes > 0L }
            .minWithOrNull(compareByDescending<AirRouteTelemetry> { it.departures }.thenBy { it.id })

    /** [line]'s freight snapshot; `null` for another line or one with no train. */
    fun freightLine(line: LineSummary, air: AirFreightTelemetry?): FreightLineTelemetry? =
        air?.freightLines?.firstOrNull { it.lineIndex == line.index && it.lineId == line.id }
            ?.takeIf { it.maxTrainCars > 0 && it.trains.isNotEmpty() }
}

/**
 * Decision 1741: one read of the four snapshots on the GameCore thread. Each
 * source is asked at most once; one that throws (no native library in a JVM
 * test, an old library without the export) or answers with nothing readable
 * leaves its part `null`. `null` when no part was read.
 */
object LiveAdvisorTelemetryReader {
    fun read(
        lineIndex: Int?,
        stationIndex: Int?,
        lineCapacity: (Int) -> ByteArray?,
        stationDwell: (Int) -> ByteArray?,
        busRoutes: () -> ByteArray?,
        airFreight: () -> ByteArray?,
    ): LiveAdvisorTelemetry? {
        val telemetry = LiveAdvisorTelemetry(
            lineCapacity = lineIndex?.let { index -> safely { lineCapacity(index) }?.let(AdvisorTelemetryJson::lineCapacity) },
            stationDwell = stationIndex?.let { index -> safely { stationDwell(index) }?.let(AdvisorTelemetryJson::stationDwell) },
            busRoutes = safely(busRoutes)?.let(AdvisorTelemetryJson::busRoutes),
            airFreight = safely(airFreight)?.let(AdvisorTelemetryJson::airFreight),
        )
        return telemetry.takeUnless { it.isEmpty }
    }

    private inline fun safely(source: () -> ByteArray?): ByteArray? = try {
        source()
    } catch (_: LinkageError) {
        null
    } catch (_: RuntimeException) {
        null
    }
}
