import Foundation
import GameCore
import GameCoreC
import XCTest

/// Decision 1736 (ANDROID-P32-GAMECOREC-ADVISOR-TELEMETRY): the four
/// read-only advisor snapshots answer what GameCore answers, byte for byte
/// the same each time, with sorted keys, and never write past the caller's
/// buffer.
final class AdvisorTelemetryBridgeTests: XCTestCase {
    private static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: Self.root.appendingPathComponent("SaveFixtures/\(name).json"))
    }

    /// The fixture's handle, and its world as GameCore reads it.
    private func load(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> (UnsafeMutableRawPointer, GameWorld) {
        let data = try fixture(name)
        var error = [CChar](repeating: 0, count: 512)
        let handle = data.withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), &error, Int64(error.count))
        }
        let unwrapped = try XCTUnwrap(handle, String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self), file: file, line: line)
        return (unwrapped, try JSONDecoder().decode(SavedGame.self, from: data).world)
    }

    /// Asks a C export for its length, then reads the snapshot into a buffer
    /// exactly one byte longer, checking the closing zero.
    private func read(
        _ call: (UnsafeMutablePointer<CChar>?, Int32) -> Int32, file: StaticString = #filePath, line: UInt = #line
    ) throws -> String {
        let length = call(nil, 0)
        XCTAssertGreaterThanOrEqual(length, 0, file: file, line: line)
        var buffer = [CChar](repeating: 0x55, count: Int(length) + 1)
        let written = buffer.withUnsafeMutableBufferPointer { call($0.baseAddress, length + 1) }
        XCTAssertEqual(written, length, file: file, line: line)
        XCTAssertEqual(buffer[Int(length)], 0, file: file, line: line)
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(text.utf8))
    }

    private func object(_ text: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    // MARK: - Decoded shapes

    private struct LineCapacity: Decodable {
        struct Leg: Decodable {
            let fromStation: Int
            let fromStationName: String?
            let toStation: Int
            let toStationName: String?
            let lengthMetres: Int64?
            let tracks: Int
            let isSingleTrack: Bool
            let travelSeconds: Int64?
        }

        let schema: Int
        let lineId: Int
        let lineIndex: Int
        let name: String
        let code: String?
        let isLoop: Bool
        let isFreight: Bool
        let hasFixedTimetable: Bool
        let trafficControl: Bool
        let assignedTrains: Int
        let maximumTrains: Int?
        let roundTripSeconds: Int64?
        let dwellSeconds: Int64?
        let terminalDwellSeconds: Int64?
        let currentHeadwayMinutes: Int64?
        let singleTrackLegCount: Int
        let isSingleTrackBottleneck: Bool
        let legs: [Leg]
    }

    private struct StationDwell: Decodable {
        struct Next: Decodable {
            let trainId: Int64
            let lineId: Int?
            let lineIndex: Int64?
            let cars: Int
            let boardedPassengers: Int64
            let capacity: Int64
            let ratedCapacity: Int64
            let atPlatform: Bool
            let etaSeconds: Int64
            let latenessSeconds: Int64
            let isFreight: Bool
            let freightCarCount: Int
            let cargoTons: Int64
            let cargoCapacityTons: Int64
        }

        let schema: Int
        let stationId: Int
        let stationIndex: Int
        let name: String
        let isDepot: Bool
        let isSignal: Bool
        let waitingPassengers: Int64
        let servedLineCount: Int
        let platformCount: Int
        let upcomingTrainCount: Int
        let nextTrain: Next?
    }

    private struct BusRoutes: Decodable {
        struct Route: Decodable {
            let id: Int
            let stationId: Int?
            let stationName: String?
            let feedsStationId: Int?
            let feedsStationName: String?
            let stopCount: Int
            let lengthMetres: Int64
            let vehicleKind: String
            let vehicleCapacity: Int64
            let busCount: Int
            let headwayMinutes: Int64?
            let roundTripMinutes: Int64
            let dailyDepartures: Int64
            let dailyCapacity: Int64
            let ridersToday: Int64
            let localTrips: Int64
            let feederTrips: Int64
            let satisfactionScore: Int
            let farePerRider: Int64
            let dailyCost: Int64
            let lastDay: Int64?
            let dailyFare: Int64?
            let dailySubsidy: Int64?
        }

        let schema: Int
        let routes: [Route]
    }

    private struct AirFreight: Decodable {
        struct Airport: Decodable {
            let id: Int
            let name: String
            let englishName: String
            let firstHour: Int
            let lastHour: Int
            let dailyFlights: Int64
            let dailyPassengers: Int64
            let longestRunwayMetres: Int64?
            let yesterdayFlights: Int64
            let yesterdayPassengers: Int64
        }

        struct Route: Decodable {
            struct Day: Decodable {
                let day: Int64
                let passengers: Int64
                let fares: Int64
                let running: Int64
                let landingFees: Int64
                let closed: Bool
            }

            let id: Int
            let airport: Int
            let airportName: String?
            let destination: String
            let farAirport: Int?
            let metres: Int64
            let realDepartures: Int64
            let frequency: String
            let aircraftSize: String
            let seats: Int64
            let aircraft: Int
            let departures: Int64
            let flightMinutes: Int64
            let turnaroundMinutes: Int64
            let groundMinutes: Int64
            let dailySeats: Int64
            let fare: Int64
            let flightCost: Int64
            let boughtDay: Int64
            let lastDay: Day?
        }

        struct FreightLine: Decodable {
            struct Train: Decodable {
                let trainId: Int
                let cars: Int
                let capacityTons: Int64
                let cargoTons: Int64
            }

            let lineId: Int
            let lineIndex: Int
            let lineName: String
            let assignedTrains: Int
            let maxTrainCars: Int
            let capacityTons: Int64
            let cargoTons: Int64
            let trains: [Train]
        }

        let schema: Int
        let airports: [Airport]
        let airRoutes: [Route]
        let freightEnabled: Bool
        let tonsPerCar: Int64
        let freightLines: [FreightLine]
    }

    // MARK: - Key order

    /// Every object's keys in `text`, in the order written, outermost first.
    private func objectKeySequences(_ text: String) -> [[String]] {
        let bytes = Array(text.utf8)
        var stack: [(isObject: Bool, keys: [String], expectsKey: Bool)] = []
        var done: [[String]] = []
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            switch byte {
            case UInt8(ascii: "{"):
                stack.append((true, [], true))
            case UInt8(ascii: "["):
                stack.append((false, [], false))
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                let top = stack.removeLast()
                if top.isObject { done.append(top.keys) }
            case UInt8(ascii: ","):
                if stack.last?.isObject == true { stack[stack.count - 1].expectsKey = true }
            case UInt8(ascii: "\""):
                var end = index + 1
                var raw: [UInt8] = []
                while bytes[end] != UInt8(ascii: "\"") {
                    if bytes[end] == UInt8(ascii: "\\") {
                        raw.append(bytes[end])
                        end += 1
                    }
                    raw.append(bytes[end])
                    end += 1
                }
                if stack.last?.isObject == true, stack[stack.count - 1].expectsKey {
                    stack[stack.count - 1].keys.append(String(decoding: raw, as: UTF8.self))
                    stack[stack.count - 1].expectsKey = false
                }
                index = end
            default:
                break
            }
            index += 1
        }
        XCTAssertTrue(stack.isEmpty)
        return done
    }

    private func assertDeterministicAndSorted(_ text: String, again: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(text, again, file: file, line: line)
        XCTAssertFalse(text.contains(" "), "no whitespace outside strings expected in this fixture", file: file, line: line)
        let sequences = objectKeySequences(text)
        XCTAssertFalse(sequences.isEmpty, file: file, line: line)
        for keys in sequences {
            XCTAssertEqual(keys, keys.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }, file: file, line: line)
            XCTAssertEqual(Set(keys).count, keys.count, file: file, line: line)
        }
    }

    // MARK: - Invalid handles and indices

    func testNoWorldAndIndicesOutOfRangeAnswerMinusOneAndWriteNothing() throws {
        var buffer = [CChar](repeating: 0x55, count: 64)
        buffer.withUnsafeMutableBufferPointer { pointer in
            let base = pointer.baseAddress
            XCTAssertEqual(worldLineCapacityJSON(nil, 0, base, 64), -1)
            XCTAssertEqual(worldStationDwellJSON(nil, 0, base, 64), -1)
            XCTAssertEqual(worldBusRoutesJSON(nil, base, 64), -1)
            XCTAssertEqual(worldAirFreightJSON(nil, base, 64), -1)
            XCTAssertEqual(worldLineCapacityJSON(nil, 0, nil, 0), -1)
        }
        XCTAssertNil(advisorLineCapacityJSON(nil, lineIndex: 0))
        XCTAssertNil(advisorStationDwellJSON(nil, stationIndex: 0))
        XCTAssertNil(advisorBusRoutesJSON(nil))
        XCTAssertNil(advisorAirFreightJSON(nil))

        let (handle, world) = try load("v107-terminal-platform-wait")
        defer { worldFree(handle) }
        buffer.withUnsafeMutableBufferPointer { pointer in
            let base = pointer.baseAddress
            for index in [Int32(-1), Int32(world.lines.count), Int32.max, Int32.min] {
                XCTAssertEqual(worldLineCapacityJSON(handle, index, base, 64), -1)
                XCTAssertEqual(worldLineCapacityJSON(handle, index, nil, 0), -1)
            }
            for index in [Int32(-1), Int32(world.stations.count), Int32.max, Int32.min] {
                XCTAssertEqual(worldStationDwellJSON(handle, index, base, 64), -1)
                XCTAssertEqual(worldStationDwellJSON(handle, index, nil, 0), -1)
            }
        }
        XCTAssertTrue(buffer.allSatisfy { $0 == 0x55 })
    }

    // MARK: - Buffer protocol

    func testLengthQueryTruncationAndExactFitNeverWritePastTheBuffer() throws {
        let (handle, _) = try load("v107-terminal-platform-wait")
        defer { worldFree(handle) }
        let calls: [(UnsafeMutablePointer<CChar>?, Int32) -> Int32] = [
            { worldLineCapacityJSON(handle, 0, $0, $1) },
            { worldStationDwellJSON(handle, 0, $0, $1) },
            { worldBusRoutesJSON(handle, $0, $1) },
            { worldAirFreightJSON(handle, $0, $1) },
        ]
        for call in calls {
            let length = call(nil, 0)
            XCTAssertGreaterThan(length, 0)
            let guardBytes = 16
            let sentinel: CChar = 0x55

            // A buffer but no room: only the length.
            var buffer = [CChar](repeating: sentinel, count: Int(length) + 1 + guardBytes)
            XCTAssertEqual(buffer.withUnsafeMutableBufferPointer { call($0.baseAddress, 0) }, length)
            XCTAssertEqual(buffer.withUnsafeMutableBufferPointer { call($0.baseAddress, -5) }, length)
            XCTAssertTrue(buffer.allSatisfy { $0 == sentinel })
            XCTAssertEqual(call(nil, 1_000_000), length)

            // Too short by one, and far too short: an empty string, nothing past it.
            for capacity in [length, 1, length / 2] where capacity > 0 {
                buffer = [CChar](repeating: sentinel, count: Int(length) + 1 + guardBytes)
                XCTAssertEqual(buffer.withUnsafeMutableBufferPointer { call($0.baseAddress, capacity) }, length)
                XCTAssertEqual(buffer[0], 0)
                XCTAssertTrue(buffer[1...].allSatisfy { $0 == sentinel }, "capacity \(capacity)")
            }

            // Exact fit (length + 1) and a larger buffer: the whole snapshot and its zero.
            for capacity in [length + 1, length + 9] {
                buffer = [CChar](repeating: sentinel, count: Int(length) + 1 + guardBytes)
                XCTAssertEqual(buffer.withUnsafeMutableBufferPointer { call($0.baseAddress, capacity) }, length)
                XCTAssertEqual(buffer[Int(length)], 0)
                XCTAssertFalse(buffer[..<Int(length)].contains(0))
                XCTAssertTrue(buffer[(Int(length) + 1)...].allSatisfy { $0 == sentinel })
                XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) })))
            }
        }
    }

    // MARK: - Empty world

    func testAnEmptyWorldHasNoLinesStationsBusesAirRoutesOrFreightLines() throws {
        let handle = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(handle) }
        let count = Int(worldSave(handle, nil, 0))
        var bytes = [UInt8](repeating: 0, count: count)
        _ = worldSave(handle, &bytes, Int64(count))
        let world = try JSONDecoder().decode(SavedGame.self, from: Data(bytes)).world
        XCTAssertTrue(world.lines.isEmpty)
        XCTAssertTrue(world.stations.isEmpty)

        XCTAssertEqual(worldLineCapacityJSON(handle, 0, nil, 0), -1)
        XCTAssertEqual(worldStationDwellJSON(handle, 0, nil, 0), -1)

        let bus = try read { worldBusRoutesJSON(handle, $0, $1) }
        XCTAssertEqual(bus, #"{"routes":[],"schema":1}"#)
        XCTAssertEqual(bus, advisorBusRoutesJSON(handle))

        let air = try decode(AirFreight.self, try read { worldAirFreightJSON(handle, $0, $1) })
        XCTAssertEqual(air.schema, 1)
        XCTAssertEqual(air.airports.map(\.id), world.airports.map(\.id))
        XCTAssertTrue(air.airRoutes.isEmpty)
        XCTAssertTrue(air.freightLines.isEmpty)
        XCTAssertEqual(air.freightEnabled, world.freight != nil)
        XCTAssertEqual(air.tonsPerCar, Freight.tonsPerCar)
    }

    // MARK: - Line capacity

    private func assertLineCapacity(_ fixtureName: String, file: StaticString = #filePath, line sourceLine: UInt = #line) throws {
        let (handle, world) = try load(fixtureName, file: file, line: sourceLine)
        defer { worldFree(handle) }
        XCTAssertFalse(world.lines.isEmpty, file: file, line: sourceLine)
        for (index, line) in world.lines.enumerated() {
            let text = try read({ worldLineCapacityJSON(handle, Int32(index), $0, $1) }, file: file, line: sourceLine)
            XCTAssertEqual(text, advisorLineCapacityJSON(handle, lineIndex: index), file: file, line: sourceLine)
            assertDeterministicAndSorted(text, again: try read { worldLineCapacityJSON(handle, Int32(index), $0, $1) })
            let snapshot = try decode(LineCapacity.self, text)
            let journey = world.lineJourney(line.id)
            let tracks = try XCTUnwrap(world.lineTrackCounts(line.id))

            XCTAssertEqual(snapshot.schema, 1, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.lineId, line.id.rawValue, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.lineIndex, index, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.name, line.name, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.code, line.code?.text, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.isLoop, line.isRing, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.isFreight, line.isFreight, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.hasFixedTimetable, line.hasRuns, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.trafficControl, world.isTrafficControlEnabled, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.assignedTrains, line.assignedTrains.count, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.maximumTrains, world.lineMaximumTrains(line.id), file: file, line: sourceLine)
            XCTAssertEqual(snapshot.roundTripSeconds, journey?.roundTripSeconds, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.dwellSeconds, journey?.dwellSeconds, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.terminalDwellSeconds, journey?.terminalDwellSeconds, file: file, line: sourceLine)
            if snapshot.maximumTrains == nil {
                XCTAssertTrue(text.contains(#""maximumTrains":null"#), file: file, line: sourceLine)
            }

            // The headway rg_world_line_info shows (-1 for none).
            var info = [Int64](repeating: 0, count: lineInfoStride)
            XCTAssertEqual(rg_world_line_info(handle, Int32(index), &info, Int32(lineInfoStride), nil, 0, nil, 0) >= 0, true)
            XCTAssertEqual(snapshot.currentHeadwayMinutes ?? -1, info[8], file: file, line: sourceLine)

            let expectedLegs = line.isRing && line.stops.count > 2 ? line.stops.count : line.stops.count - 1
            XCTAssertEqual(snapshot.legs.count, expectedLegs, file: file, line: sourceLine)
            for (legIndex, leg) in snapshot.legs.enumerated() {
                let from = legIndex
                let to = legIndex + 1 == line.stops.count ? 0 : legIndex + 1
                XCTAssertEqual(leg.fromStation, line.stops[from].rawValue, file: file, line: sourceLine)
                XCTAssertEqual(leg.toStation, line.stops[to].rawValue, file: file, line: sourceLine)
                XCTAssertEqual(leg.fromStationName, world.station(id: line.stops[from])?.name, file: file, line: sourceLine)
                XCTAssertEqual(leg.toStationName, world.station(id: line.stops[to])?.name, file: file, line: sourceLine)
                let expectedTracks = legIndex < tracks.count ? tracks[legIndex] : world.parallelTracks(between: line.stops[from], and: line.stops[to])
                XCTAssertEqual(leg.tracks, expectedTracks, file: file, line: sourceLine)
                XCTAssertEqual(leg.isSingleTrack, expectedTracks == 1, file: file, line: sourceLine)
                let driven = journey?.legs.first { $0.from == from && $0.to == to }
                XCTAssertEqual(leg.travelSeconds, driven?.seconds, file: file, line: sourceLine)
                XCTAssertEqual(leg.lengthMetres, driven.map { ($0.path.distance + 32) / 64 }, file: file, line: sourceLine)
                if journey != nil, line.stops[from] != line.stops[to] {
                    XCTAssertNotNil(driven, file: file, line: sourceLine)
                }
            }
            let singles = snapshot.legs.count { $0.isSingleTrack }
            XCTAssertEqual(snapshot.singleTrackLegCount, singles, file: file, line: sourceLine)
            XCTAssertEqual(snapshot.isSingleTrackBottleneck, singles > 0, file: file, line: sourceLine)
        }
    }

    func testLineCapacityOfARealDoubleTrackLineMatchesGameCore() throws {
        try assertLineCapacity("v107-terminal-platform-wait")
        let (handle, world) = try load("v107-terminal-platform-wait")
        defer { worldFree(handle) }
        let snapshot = try decode(LineCapacity.self, try read { worldLineCapacityJSON(handle, 0, $0, $1) })
        XCTAssertEqual(snapshot.name, "桃園機場捷運")
        XCTAssertEqual(snapshot.assignedTrains, 32)
        XCTAssertNotNil(snapshot.roundTripSeconds)
        XCTAssertEqual(snapshot.legs.count, world.lines[0].stops.count - 1)
        XCTAssertTrue(snapshot.legs.allSatisfy { ($0.travelSeconds ?? 0) > 0 && ($0.lengthMetres ?? 0) > 0 })
    }

    func testLineCapacityOfSmallPassengerAndFreightLinesMatchesGameCore() throws {
        try assertLineCapacity("v76-nt-dollar")
        try assertLineCapacity("v127-freight-export")
        try assertLineCapacity("v80-ring-runs")
    }

    // MARK: - Station dwell

    private func assertStationDwell(_ fixtureName: String, file: StaticString = #filePath, line: UInt = #line) throws -> [StationDwell] {
        let (handle, world) = try load(fixtureName, file: file, line: line)
        defer { worldFree(handle) }
        var all: [StationDwell] = []
        for (index, station) in world.stations.enumerated() {
            let text = try read({ worldStationDwellJSON(handle, Int32(index), $0, $1) }, file: file, line: line)
            XCTAssertEqual(text, advisorStationDwellJSON(handle, stationIndex: index), file: file, line: line)
            assertDeterministicAndSorted(text, again: try read { worldStationDwellJSON(handle, Int32(index), $0, $1) })
            let snapshot = try decode(StationDwell.self, text)

            var detail = [Int64](repeating: 0, count: stationDetailStride)
            XCTAssertEqual(rg_world_station_detail(handle, Int32(index), &detail, Int32(stationDetailStride), nil), 1)
            var arrivals = [Int64](repeating: 0, count: stationArrivalStride)
            let arrivalCount = rg_world_station_arrivals(handle, Int32(index), &arrivals, Int32(stationArrivalStride), 1)

            XCTAssertEqual(snapshot.schema, 1, file: file, line: line)
            XCTAssertEqual(snapshot.stationId, station.id.rawValue, file: file, line: line)
            XCTAssertEqual(snapshot.stationIndex, index, file: file, line: line)
            XCTAssertEqual(snapshot.name, station.name, file: file, line: line)
            XCTAssertEqual(snapshot.isDepot, station.isDepot, file: file, line: line)
            XCTAssertEqual(snapshot.isSignal, station.isSignal, file: file, line: line)
            XCTAssertEqual(snapshot.waitingPassengers, world.waitingPassengers(at: station.id).reduce(0) { $0 + $1.count }, file: file, line: line)
            XCTAssertEqual(Int64(snapshot.platformCount), detail[3], file: file, line: line)
            XCTAssertEqual(snapshot.waitingPassengers, detail[4], file: file, line: line)
            XCTAssertEqual(Int64(snapshot.servedLineCount), detail[14], file: file, line: line)
            XCTAssertEqual(Int64(snapshot.upcomingTrainCount), detail[15], file: file, line: line)

            if arrivalCount == 0 {
                XCTAssertNil(snapshot.nextTrain, file: file, line: line)
                XCTAssertTrue(text.contains(#""nextTrain":null"#), file: file, line: line)
                continue
            }
            let next = try XCTUnwrap(snapshot.nextTrain, file: file, line: line)
            let train = try XCTUnwrap(world.trains.first { Int64($0.id.rawValue) == next.trainId })
            let isFreight = world.isFreightTrain(train.id)
            XCTAssertEqual(next.trainId, arrivals[0], file: file, line: line)
            XCTAssertEqual(next.lineIndex ?? -1, arrivals[1], file: file, line: line)
            XCTAssertEqual(next.etaSeconds, arrivals[3], file: file, line: line)
            XCTAssertEqual(next.latenessSeconds, arrivals[4], file: file, line: line)
            XCTAssertEqual(Int64(next.cars), arrivals[6], file: file, line: line)
            XCTAssertEqual(next.atPlatform, arrivals[7] == 1, file: file, line: line)
            XCTAssertEqual(next.lineId, world.assignedLine(of: train.id)?.rawValue, file: file, line: line)
            XCTAssertEqual(next.cars, train.cars, file: file, line: line)
            XCTAssertEqual(next.isFreight, isFreight, file: file, line: line)
            let riders = world.riders.first { $0.train == train.id }?.count ?? 0
            XCTAssertEqual(next.boardedPassengers, isFreight ? 0 : riders, file: file, line: line)
            XCTAssertEqual(next.capacity, isFreight ? 0 : train.capacity, file: file, line: line)
            XCTAssertEqual(next.ratedCapacity, isFreight ? 0 : train.ratedCapacity, file: file, line: line)
            XCTAssertEqual(next.freightCarCount, isFreight ? train.cars : 0, file: file, line: line)
            XCTAssertEqual(next.cargoTons, isFreight ? world.cargoOnBoard(of: train.id) : 0, file: file, line: line)
            XCTAssertEqual(next.cargoCapacityTons, isFreight ? GameWorld.freightCapacity(cars: train.cars) : 0, file: file, line: line)
            all.append(snapshot)
        }
        return all
    }

    func testStationDwellOfARealLineMatchesGameCoreAndThePIDS() throws {
        let withTrains = try assertStationDwell("v107-terminal-platform-wait")
        XCTAssertFalse(withTrains.isEmpty)
        XCTAssertTrue(withTrains.allSatisfy { $0.nextTrain?.isFreight == false })
        XCTAssertTrue(withTrains.contains { $0.nextTrain?.capacity ?? 0 > 0 })
    }

    func testStationDwellOfAFreightTrainReportsItsCars() throws {
        let withTrains = try assertStationDwell("v127-freight-export")
        let next = try XCTUnwrap(withTrains.first?.nextTrain)
        XCTAssertTrue(next.isFreight)
        XCTAssertEqual(next.freightCarCount, 4)
        XCTAssertEqual(next.cargoCapacityTons, 4 * Freight.tonsPerCar)
        XCTAssertEqual(next.boardedPassengers, 0)
        _ = try assertStationDwell("v76-nt-dollar")
    }

    // MARK: - Bus routes

    func testBusRoutesMatchGameCoreFieldByField() throws {
        let (handle, world) = try load("v76-nt-dollar")
        defer { worldFree(handle) }
        let text = try read { worldBusRoutesJSON(handle, $0, $1) }
        XCTAssertEqual(text, advisorBusRoutesJSON(handle))
        assertDeterministicAndSorted(text, again: try read { worldBusRoutesJSON(handle, $0, $1) })
        let snapshot = try decode(BusRoutes.self, text)
        XCTAssertEqual(snapshot.schema, 1)
        XCTAssertEqual(snapshot.routes.count, 3)
        XCTAssertEqual(snapshot.routes.count, world.busRoutes.count)
        for (decoded, route) in zip(snapshot.routes, world.busRoutes) {
            XCTAssertEqual(decoded.id, route.id.rawValue)
            XCTAssertEqual(decoded.stationId, route.station?.rawValue)
            XCTAssertEqual(decoded.stationName, route.station.flatMap { world.station(id: $0)?.name })
            XCTAssertEqual(decoded.feedsStationId, route.feeds?.rawValue)
            XCTAssertEqual(decoded.feedsStationName, route.feeds.flatMap { world.station(id: $0)?.name })
            XCTAssertEqual(decoded.stopCount, route.stops.count)
            XCTAssertEqual(decoded.lengthMetres, route.metres)
            XCTAssertEqual(decoded.vehicleKind, route.vehicle.rawValue)
            XCTAssertEqual(decoded.vehicleCapacity, route.vehicle.capacity)
            XCTAssertEqual(decoded.busCount, route.buses)
            XCTAssertEqual(decoded.headwayMinutes, route.headway)
            XCTAssertEqual(decoded.roundTripMinutes, route.roundTripMinutes)
            XCTAssertEqual(decoded.dailyDepartures, route.dailyDepartures)
            XCTAssertEqual(decoded.dailyCapacity, route.dailyCapacity)
            XCTAssertEqual(decoded.ridersToday, route.ridersToday)
            XCTAssertEqual(decoded.localTrips, route.localTrips)
            XCTAssertEqual(decoded.feederTrips, route.feederTrips)
            XCTAssertEqual(decoded.satisfactionScore, route.satisfactionScore())
            XCTAssertEqual(decoded.farePerRider, BusRoute.fare.amount)
            XCTAssertEqual(decoded.dailyCost, route.dailyCost.amount)
            XCTAssertEqual(decoded.lastDay, route.days.last?.day)
            XCTAssertEqual(decoded.dailyFare, route.days.last?.fares.amount)
            XCTAssertEqual(decoded.dailySubsidy, route.days.last?.subsidy.amount)
        }
        // A feeder (route 3, to station 1), a city route meeting station 2, and one meeting none.
        XCTAssertEqual(snapshot.routes[2].stationId, 1)
        XCTAssertNil(snapshot.routes[1].stationId)
        XCTAssertEqual(snapshot.routes[1].feedsStationId, 2)
        XCTAssertNil(snapshot.routes[0].feedsStationId)
        XCTAssertTrue(text.contains(#""stationId":null"#))
        XCTAssertEqual(snapshot.routes[0].dailyFare, 120_000)
        XCTAssertEqual(snapshot.routes[0].vehicleKind, "standard")
    }

    // MARK: - Air and freight

    func testAirRoutesAndAirportsMatchGameCore() throws {
        let (handle, world) = try load("v103-air-routes")
        defer { worldFree(handle) }
        let text = try read { worldAirFreightJSON(handle, $0, $1) }
        XCTAssertEqual(text, advisorAirFreightJSON(handle))
        assertDeterministicAndSorted(text, again: try read { worldAirFreightJSON(handle, $0, $1) })
        XCTAssertTrue(text.contains("香港"), "non-ASCII names stay UTF-8, unescaped")
        let snapshot = try decode(AirFreight.self, text)
        XCTAssertEqual(snapshot.schema, 1)
        XCTAssertEqual(snapshot.airports.count, 2)
        XCTAssertEqual(snapshot.airRoutes.count, 2)
        for (decoded, airport) in zip(snapshot.airports, world.airports) {
            XCTAssertEqual(decoded.id, airport.id)
            XCTAssertEqual(decoded.name, airport.name)
            XCTAssertEqual(decoded.englishName, airport.englishName)
            XCTAssertEqual(decoded.firstHour, airport.firstHour)
            XCTAssertEqual(decoded.lastHour, airport.lastHour)
            XCTAssertEqual(decoded.dailyFlights, airport.dailyFlights)
            XCTAssertEqual(decoded.dailyPassengers, airport.dailyPassengers)
            XCTAssertEqual(decoded.longestRunwayMetres, airport.longestRunwayMetres)
            XCTAssertEqual(decoded.yesterdayFlights, airport.yesterdayFlights)
            XCTAssertEqual(decoded.yesterdayPassengers, airport.yesterdayPassengers)
        }
        for (decoded, route) in zip(snapshot.airRoutes, world.airRoutes) {
            XCTAssertEqual(decoded.id, route.id.rawValue)
            XCTAssertEqual(decoded.airport, route.airport)
            XCTAssertEqual(decoded.airportName, world.airports.first { $0.id == route.airport }?.name)
            XCTAssertEqual(decoded.destination, route.destination)
            XCTAssertEqual(decoded.farAirport, route.farAirport)
            XCTAssertEqual(decoded.metres, route.metres)
            XCTAssertEqual(decoded.realDepartures, route.realDepartures)
            XCTAssertEqual(decoded.frequency, route.frequency.rawValue)
            XCTAssertEqual(decoded.aircraftSize, route.size.rawValue)
            XCTAssertEqual(decoded.seats, route.size.seats)
            XCTAssertEqual(decoded.aircraft, route.aircraft)
            XCTAssertEqual(decoded.departures, route.departures)
            XCTAssertEqual(decoded.flightMinutes, route.flightMinutes)
            XCTAssertEqual(decoded.turnaroundMinutes, AirRoute.turnaroundMinutes)
            XCTAssertEqual(decoded.groundMinutes, AirRoute.groundMinutes)
            XCTAssertEqual(decoded.dailySeats, route.dailySeats)
            XCTAssertEqual(decoded.fare, route.fare.amount)
            XCTAssertEqual(decoded.flightCost, route.flightCost.amount)
            XCTAssertEqual(decoded.boughtDay, route.day)
            let day = try XCTUnwrap(route.days.last)
            let decodedDay = try XCTUnwrap(decoded.lastDay)
            XCTAssertEqual(decodedDay.day, day.day)
            XCTAssertEqual(decodedDay.passengers, day.passengers)
            XCTAssertEqual(decodedDay.fares, day.fares.amount)
            XCTAssertEqual(decodedDay.running, day.running.amount)
            XCTAssertEqual(decodedDay.landingFees, day.landingFees.amount)
            XCTAssertEqual(decodedDay.closed, day.closed)
        }
        XCTAssertEqual(snapshot.airRoutes[0].destination, "香港")
        XCTAssertNil(snapshot.airRoutes[0].farAirport)
        XCTAssertTrue(text.contains(#""farAirport":null"#))
        XCTAssertEqual(snapshot.airRoutes[1].farAirport, 2)
        XCTAssertEqual(snapshot.airRoutes[1].lastDay?.passengers, 2_100)
        XCTAssertTrue(snapshot.freightLines.isEmpty)
    }

    func testFreightLinesMatchGameCore() throws {
        let (handle, world) = try load("v127-freight-export")
        defer { worldFree(handle) }
        let text = try read { worldAirFreightJSON(handle, $0, $1) }
        XCTAssertEqual(text, advisorAirFreightJSON(handle))
        assertDeterministicAndSorted(text, again: try read { worldAirFreightJSON(handle, $0, $1) })
        let snapshot = try decode(AirFreight.self, text)
        XCTAssertTrue(snapshot.freightEnabled)
        XCTAssertEqual(snapshot.tonsPerCar, Freight.tonsPerCar)
        let freightLines = world.lines.enumerated().filter { $0.element.isFreight }
        XCTAssertEqual(snapshot.freightLines.count, freightLines.count)
        XCTAssertEqual(snapshot.freightLines.count, 1)
        for (decoded, (index, line)) in zip(snapshot.freightLines, freightLines) {
            let trains = line.assignedTrains.compactMap { id in world.trains.first { $0.id == id } }
            XCTAssertEqual(decoded.lineId, line.id.rawValue)
            XCTAssertEqual(decoded.lineIndex, index)
            XCTAssertEqual(decoded.lineName, line.name)
            XCTAssertEqual(decoded.assignedTrains, line.assignedTrains.count)
            XCTAssertEqual(decoded.maxTrainCars, trains.map(\.cars).max() ?? 0)
            XCTAssertEqual(decoded.capacityTons, trains.reduce(0) { $0 + GameWorld.freightCapacity(cars: $1.cars) })
            XCTAssertEqual(decoded.cargoTons, trains.reduce(0) { $0 + world.cargoOnBoard(of: $1.id) })
            XCTAssertEqual(decoded.trains.map(\.trainId), trains.map(\.id.rawValue))
            for (decodedTrain, train) in zip(decoded.trains, trains) {
                XCTAssertEqual(decodedTrain.cars, train.cars)
                XCTAssertEqual(decodedTrain.capacityTons, GameWorld.freightCapacity(cars: train.cars))
                XCTAssertEqual(decodedTrain.cargoTons, world.cargoOnBoard(of: train.id))
            }
        }
        XCTAssertEqual(snapshot.freightLines[0].lineName, "Goods")
        XCTAssertEqual(snapshot.freightLines[0].maxTrainCars, 4)
        XCTAssertEqual(snapshot.freightLines[0].capacityTons, 160)
        XCTAssertTrue(snapshot.airRoutes.isEmpty)
    }

    // MARK: - Read-only

    func testSnapshotsLeaveTheWorldAndItsSaveUnchanged() throws {
        let (handle, _) = try load("v107-terminal-platform-wait")
        defer { worldFree(handle) }
        func saved() -> [UInt8] {
            let count = Int(worldSave(handle, nil, 0))
            var bytes = [UInt8](repeating: 0, count: count)
            _ = worldSave(handle, &bytes, Int64(count))
            return bytes
        }
        let before = saved()
        let seconds = worldSeconds(handle)
        _ = try read { worldLineCapacityJSON(handle, 0, $0, $1) }
        _ = try read { worldStationDwellJSON(handle, 3, $0, $1) }
        _ = try read { worldBusRoutesJSON(handle, $0, $1) }
        _ = try read { worldAirFreightJSON(handle, $0, $1) }
        XCTAssertEqual(saved(), before)
        XCTAssertEqual(worldSeconds(handle), seconds)
    }
}
