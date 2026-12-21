import GameCore

// Decision 1736 (ANDROID-P32-GAMECOREC-ADVISOR-TELEMETRY): read-only
// snapshots of the world, as UTF-8 JSON, for the Android advisor cards that
// decision 1732 ported to pure Kotlin (line capacity, station dwell, bus
// operating, air rotation) and for freight lines. Nothing here changes the
// world, a save or any cache another export reads; each answer is computed
// from GameCore's public API on every call.
//
// The JSON is written by hand (no JSONEncoder, no Foundation at all): object
// keys in byte order, whole numbers only, `null` for a value GameCore does
// not have, so the same world always gives the same bytes and Android's
// libGameCoreC.so keeps no ICU.
//
// Buffer convention of all four exports (decision 1736 §2):
// - the return value is the snapshot's length in UTF-8 bytes, without the
//   closing zero; -1 for no world, an index out of range, or a snapshot too
//   long for an Int32;
// - `out == NULL` or `capacity <= 0`: nothing is written (ask the length);
// - `capacity > length`: the whole snapshot and a closing zero are written;
// - `0 < capacity <= length`: only a closing zero at `out[0]` (an empty
//   string, never a cut JSON), and the length is returned, so the caller
//   grows its buffer to `length + 1` and asks again.
// So a snapshot is complete exactly when `0 <= result < capacity`. Nothing is
// ever written at or beyond `out[capacity]`.

/// The format of every snapshot here; the `schema` key of each.
public let advisorTelemetrySchema: Int64 = 1

// MARK: - JSON

/// A JSON value written deterministically: objects' keys in byte order,
/// whole numbers only.
indirect enum TelemetryJSON {
    case null
    case bool(Bool)
    case int(Int64)
    case string(String)
    case array([TelemetryJSON])
    case object([(String, TelemetryJSON)])

    static func optional(_ value: Int64?) -> TelemetryJSON {
        value.map { .int($0) } ?? .null
    }

    static func optional(_ value: Int?) -> TelemetryJSON {
        value.map { .int(Int64($0)) } ?? .null
    }

    static func optional(_ value: String?) -> TelemetryJSON {
        value.map { .string($0) } ?? .null
    }

    var text: String {
        var out = ""
        append(to: &out)
        return out
    }

    func append(to out: inout String) {
        switch self {
        case .null:
            out += "null"
        case .bool(let value):
            out += value ? "true" : "false"
        case .int(let value):
            out += String(value)
        case .string(let value):
            Self.appendString(value, to: &out)
        case .array(let values):
            out += "["
            for (index, value) in values.enumerated() {
                if index > 0 { out += "," }
                value.append(to: &out)
            }
            out += "]"
        case .object(let members):
            let sorted = members.sorted { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }
            out += "{"
            for (index, member) in sorted.enumerated() {
                if index > 0 { out += "," }
                Self.appendString(member.0, to: &out)
                out += ":"
                member.1.append(to: &out)
            }
            out += "}"
        }
    }

    static func appendString(_ value: String, to out: inout String) {
        out += "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    var hex = String(scalar.value, radix: 16)
                    while hex.count < 4 { hex = "0" + hex }
                    out += "\\u" + hex
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }
}

/// Copies `json` into `out` under decision 1736's buffer convention (see
/// the top of this file). -1 when `json` is `nil` or too long.
func emitTelemetry(_ json: String?, to out: UnsafeMutablePointer<CChar>?, capacity: Int32) -> Int32 {
    guard let json else { return -1 }
    let bytes = Array(json.utf8)
    guard bytes.count < Int(Int32.max) else { return -1 }
    let length = Int32(bytes.count)
    guard let out, capacity > 0 else { return length }
    guard Int(capacity) > bytes.count else {
        out[0] = 0
        return length
    }
    for index in bytes.indices {
        out[index] = CChar(bitPattern: bytes[index])
    }
    out[bytes.count] = 0
    return length
}

private func metres(fromUnits units: Int64) -> Int64 {
    let perMetre = WorldCoordinate.unitsPerMetre
    return (units + perMetre / 2) / perMetre
}

private func stationName(_ world: GameWorld, _ id: StationID?) -> TelemetryJSON {
    .optional(id.flatMap { world.station(id: $0)?.name })
}

// MARK: - Snapshots (pure Swift)

/// Line `lineIndex`'s capacity snapshot (decision 1736 §3.1), or `nil` for
/// no world or an index out of range.
public func advisorLineCapacityJSON(_ handle: UnsafeMutableRawPointer?, lineIndex: Int) -> String? {
    guard let box = WorldBox.from(handle), box.world.lines.indices.contains(lineIndex) else { return nil }
    let world = box.world
    let line = world.lines[lineIndex]
    let journey = world.lineJourney(line.id)
    let level = world.serviceLevel(of: line.id, at: world.clock.now)
    let headway = timetableHeadwayMinutes(for: box, line: line, level: level)

    // Stop to stop in the line's order; a ring also closes from its last
    // stop back to its first.
    var pairs: [(from: Int, to: Int)] = zip(line.stops.indices, line.stops.indices.dropFirst()).map { ($0, $1) }
    if line.isRing, line.stops.count > 2 {
        pairs.append((line.stops.count - 1, 0))
    }
    var singleTrackLegs: Int64 = 0
    let legs: [TelemetryJSON] = pairs.map { pair in
        let from = line.stops[pair.from]
        let to = line.stops[pair.to]
        let tracks = world.parallelTracks(between: from, and: to)
        if tracks == 1 { singleTrackLegs += 1 }
        let leg = journey?.legs.first { $0.from == pair.from && $0.to == pair.to }
        return .object([
            ("fromStation", .int(Int64(from.rawValue))),
            ("fromStationName", stationName(world, from)),
            ("toStation", .int(Int64(to.rawValue))),
            ("toStationName", stationName(world, to)),
            ("lengthMetres", .optional(leg.map { metres(fromUnits: $0.path.distance) })),
            ("tracks", .int(Int64(tracks))),
            ("isSingleTrack", .bool(tracks == 1)),
            ("travelSeconds", .optional(leg?.seconds)),
        ])
    }

    let json = TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("lineId", .int(Int64(line.id.rawValue))),
        ("lineIndex", .int(Int64(lineIndex))),
        ("name", .string(line.name)),
        ("code", .optional(line.code?.text)),
        ("isLoop", .bool(line.isRing)),
        ("isFreight", .bool(line.isFreight)),
        ("hasFixedTimetable", .bool(line.hasRuns)),
        ("trafficControl", .bool(world.isTrafficControlEnabled)),
        ("assignedTrains", .int(Int64(line.assignedTrains.count))),
        ("maximumTrains", .optional(world.lineMaximumTrains(line.id))),
        ("roundTripSeconds", .optional(journey?.roundTripSeconds)),
        ("dwellSeconds", .optional(journey?.dwellSeconds)),
        ("terminalDwellSeconds", .optional(journey?.terminalDwellSeconds)),
        ("currentHeadwayMinutes", .optional(headway)),
        ("singleTrackLegCount", .int(singleTrackLegs)),
        ("isSingleTrackBottleneck", .bool(singleTrackLegs > 0)),
        ("legs", .array(legs)),
    ])
    return json.text
}

/// Station `stationIndex`'s dwell snapshot (decision 1736 §3.2), or `nil`
/// for no world or an index out of range.
public func advisorStationDwellJSON(_ handle: UnsafeMutableRawPointer?, stationIndex: Int) -> String? {
    guard let box = WorldBox.from(handle), box.world.stations.indices.contains(stationIndex) else { return nil }
    let world = box.world
    let station = world.stations[stationIndex]
    let waiting = world.waitingPassengers(at: station.id).reduce(Int64(0)) { $0 + $1.count }
    let servedLines = world.lines.count { line in
        line.stops.contains(station.id) || (station.isDepot && line.depots.contains(station.id))
    }
    let arrivals = collectStationArrivals(world: world, station: station)

    var nextTrain = TelemetryJSON.null
    if let first = arrivals.first, let train = world.trains.first(where: { Int64($0.id.rawValue) == first.trainId }) {
        let lineID = world.assignedLine(of: train.id)
        let isFreight = world.isFreightTrain(train.id)
        let riders = world.riders.first { $0.train == train.id }?.count ?? 0
        nextTrain = .object([
            ("trainId", .int(first.trainId)),
            ("lineId", .optional(lineID.map { Int64($0.rawValue) })),
            ("lineIndex", .optional(first.lineIndex >= 0 ? first.lineIndex : nil)),
            ("cars", .int(Int64(train.cars))),
            ("boardedPassengers", .int(isFreight ? 0 : riders)),
            ("capacity", .int(isFreight ? 0 : train.capacity)),
            ("ratedCapacity", .int(isFreight ? 0 : train.ratedCapacity)),
            ("atPlatform", .bool(first.isAtStation != 0)),
            ("etaSeconds", .int(first.etaSeconds)),
            ("latenessSeconds", .int(first.latenessSeconds)),
            ("isFreight", .bool(isFreight)),
            ("freightCarCount", .int(isFreight ? Int64(train.cars) : 0)),
            ("cargoTons", .int(isFreight ? world.cargoOnBoard(of: train.id) : 0)),
            ("cargoCapacityTons", .int(isFreight ? GameWorld.freightCapacity(cars: train.cars) : 0)),
        ])
    }

    let json = TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("stationId", .int(Int64(station.id.rawValue))),
        ("stationIndex", .int(Int64(stationIndex))),
        ("name", .string(station.name)),
        ("isDepot", .bool(station.isDepot)),
        ("isSignal", .bool(station.isSignal)),
        ("waitingPassengers", .int(waiting)),
        ("servedLineCount", .int(Int64(servedLines))),
        ("platformCount", .int(Int64(world.trackPlatforms(of: station.id).count))),
        ("upcomingTrainCount", .int(Int64(arrivals.count))),
        ("nextTrain", nextTrain),
    ])
    return json.text
}

/// Every bus route's summary (decision 1736 §3.3), or `nil` for no world.
public func advisorBusRoutesJSON(_ handle: UnsafeMutableRawPointer?) -> String? {
    guard let box = WorldBox.from(handle) else { return nil }
    let world = box.world
    let routes: [TelemetryJSON] = world.busRoutes.map { route in
        let last = route.days.last
        return .object([
            ("id", .int(Int64(route.id.rawValue))),
            ("stationId", .optional(route.station.map { Int64($0.rawValue) })),
            ("stationName", stationName(world, route.station)),
            ("feedsStationId", .optional(route.feeds.map { Int64($0.rawValue) })),
            ("feedsStationName", stationName(world, route.feeds)),
            ("stopCount", .int(Int64(route.stops.count))),
            ("lengthMetres", .int(route.metres)),
            ("vehicleKind", .string(route.vehicle.rawValue)),
            ("vehicleCapacity", .int(route.vehicle.capacity)),
            ("busCount", .int(Int64(route.buses))),
            ("headwayMinutes", .optional(route.headway)),
            ("roundTripMinutes", .int(route.roundTripMinutes)),
            ("dailyDepartures", .int(route.dailyDepartures)),
            ("dailyCapacity", .int(route.dailyCapacity)),
            ("ridersToday", .int(route.ridersToday)),
            ("localTrips", .int(route.localTrips)),
            ("feederTrips", .int(route.feederTrips)),
            ("satisfactionScore", .int(Int64(route.satisfactionScore()))),
            ("farePerRider", .int(BusRoute.fare.amount)),
            ("dailyCost", .int(route.dailyCost.amount)),
            ("lastDay", .optional(last.map { Int64($0.day) })),
            ("dailyFare", .optional(last.map { $0.fares.amount })),
            ("dailySubsidy", .optional(last.map { $0.subsidy.amount })),
        ])
    }
    return TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("routes", .array(routes)),
    ]).text
}

/// The world's airports, air routes and freight lines (decision 1736
/// §3.4), or `nil` for no world.
public func advisorAirFreightJSON(_ handle: UnsafeMutableRawPointer?) -> String? {
    guard let box = WorldBox.from(handle) else { return nil }
    let world = box.world
    let airports: [TelemetryJSON] = world.airports.map { airport in
        .object([
            ("id", .int(Int64(airport.id))),
            ("name", .string(airport.name)),
            ("englishName", .string(airport.englishName)),
            ("firstHour", .int(Int64(airport.firstHour))),
            ("lastHour", .int(Int64(airport.lastHour))),
            ("dailyFlights", .int(airport.dailyFlights)),
            ("dailyPassengers", .int(airport.dailyPassengers)),
            ("longestRunwayMetres", .optional(airport.longestRunwayMetres)),
            ("yesterdayFlights", .int(airport.yesterdayFlights)),
            ("yesterdayPassengers", .int(airport.yesterdayPassengers)),
        ])
    }
    let airRoutes: [TelemetryJSON] = world.airRoutes.map { route in
        let last = route.days.last
        return .object([
            ("id", .int(Int64(route.id.rawValue))),
            ("airport", .int(Int64(route.airport))),
            ("airportName", .optional(world.airports.first { $0.id == route.airport }?.name)),
            ("destination", .string(route.destination)),
            ("farAirport", .optional(route.farAirport)),
            ("metres", .int(route.metres)),
            ("realDepartures", .int(route.realDepartures)),
            ("frequency", .string(route.frequency.rawValue)),
            ("aircraftSize", .string(route.size.rawValue)),
            ("seats", .int(route.size.seats)),
            ("aircraft", .int(Int64(route.aircraft))),
            ("departures", .int(route.departures)),
            ("flightMinutes", .int(route.flightMinutes)),
            ("turnaroundMinutes", .int(AirRoute.turnaroundMinutes)),
            ("groundMinutes", .int(AirRoute.groundMinutes)),
            ("dailySeats", .int(route.dailySeats)),
            ("fare", .int(route.fare.amount)),
            ("flightCost", .int(route.flightCost.amount)),
            ("boughtDay", .int(route.day)),
            ("lastDay", last.map { day in
                TelemetryJSON.object([
                    ("day", .int(day.day)),
                    ("passengers", .int(day.passengers)),
                    ("fares", .int(day.fares.amount)),
                    ("running", .int(day.running.amount)),
                    ("landingFees", .int(day.landingFees.amount)),
                    ("closed", .bool(day.closed)),
                ])
            } ?? .null),
        ])
    }
    let trainByID = Dictionary(uniqueKeysWithValues: world.trains.map { ($0.id, $0) })
    let freightLines: [TelemetryJSON] = world.lines.enumerated().compactMap { index, line in
        guard line.isFreight else { return nil }
        var maxCars: Int64 = 0
        var capacityTons: Int64 = 0
        var cargoTons: Int64 = 0
        let trains: [TelemetryJSON] = line.assignedTrains.compactMap { id in
            guard let train = trainByID[id] else { return nil }
            let capacity = GameWorld.freightCapacity(cars: train.cars)
            let cargo = world.cargoOnBoard(of: id)
            maxCars = max(maxCars, Int64(train.cars))
            capacityTons += capacity
            cargoTons += cargo
            return .object([
                ("trainId", .int(Int64(id.rawValue))),
                ("cars", .int(Int64(train.cars))),
                ("capacityTons", .int(capacity)),
                ("cargoTons", .int(cargo)),
            ])
        }
        return .object([
            ("lineId", .int(Int64(line.id.rawValue))),
            ("lineIndex", .int(Int64(index))),
            ("lineName", .string(line.name)),
            ("assignedTrains", .int(Int64(line.assignedTrains.count))),
            ("maxTrainCars", .int(maxCars)),
            ("capacityTons", .int(capacityTons)),
            ("cargoTons", .int(cargoTons)),
            ("trains", .array(trains)),
        ])
    }
    return TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("airports", .array(airports)),
        ("airRoutes", .array(airRoutes)),
        ("freightEnabled", .bool(world.freight != nil)),
        ("tonsPerCar", .int(Freight.tonsPerCar)),
        ("freightLines", .array(freightLines)),
    ]).text
}

// MARK: - C exports

/// Line `lineIndex`'s capacity snapshot as UTF-8 JSON, under the buffer
/// convention at the top of this file.
@c(rg_world_line_capacity_json)
public func worldLineCapacityJSON(
    _ handle: UnsafeMutableRawPointer?, _ lineIndex: Int32, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    emitTelemetry(advisorLineCapacityJSON(handle, lineIndex: Int(lineIndex)), to: out, capacity: capacity)
}

/// Station `stationIndex`'s dwell snapshot as UTF-8 JSON, under the buffer
/// convention at the top of this file.
@c(rg_world_station_dwell_json)
public func worldStationDwellJSON(
    _ handle: UnsafeMutableRawPointer?, _ stationIndex: Int32, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    emitTelemetry(advisorStationDwellJSON(handle, stationIndex: Int(stationIndex)), to: out, capacity: capacity)
}

/// Every bus route's summary as UTF-8 JSON, under the buffer convention at
/// the top of this file.
@c(rg_world_bus_routes_json)
public func worldBusRoutesJSON(
    _ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    emitTelemetry(advisorBusRoutesJSON(handle), to: out, capacity: capacity)
}

/// Airports, air routes and freight lines as UTF-8 JSON, under the buffer
/// convention at the top of this file.
@c(rg_world_air_freight_json)
public func worldAirFreightJSON(
    _ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    emitTelemetry(advisorAirFreightJSON(handle), to: out, capacity: capacity)
}
