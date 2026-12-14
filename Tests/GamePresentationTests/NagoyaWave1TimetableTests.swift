import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1483: ``NagoyaWave1TimetableSpec`` against
/// `tools/nagoya-map/nagoya_wave1_timetable_spec.json` field by field, and
/// against decision 1476's ``NagoyaWave1WiringSpec`` through
/// ``NagoyaWave1TimetableSpec/validateAgainstWiringSpec()``.
final class NagoyaWave1TimetableTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let path = "tools/nagoya-map/nagoya_wave1_timetable_spec.json"
    private static let lineIDs = ["meitetsu:TA", "jrcentral:CA", "jrcentral:CF", "kintetsu:E", "nagoyasubway:H", "nagoyasubway:M", "aonami:AN"]

    // MARK: - The JSON's derived tables

    private struct Derived: Decodable {
        struct Fleet: Decodable {
            var basisPattern: String
            var roundTripSeconds: Int
            var peak: Int
            var offpeak: Int
            var lateNight: Int
        }

        struct Stabling: Decodable {
            var consists: Int
            var depot: String
            var trackCount: Int?
        }

        struct Pattern: Decodable {
            var id: String
            var oneWayBasis: String
            var modelStatus: String
        }

        struct Line: Decodable {
            var id: String
            var topology: String
            var lateNightBasis: String
            var departureTemplate: [String: [Int]]
            var patterns: [Pattern]
            var fleet: Fleet
            var nightStabling: Stabling
        }

        struct Dispatch: Decodable {
            var tph: Int
            var clockwise: [Int]
            var counterClockwise: [Int]
        }

        struct Loop: Decodable {
            var clockwiseJA: String
            var counterClockwiseJA: String
            var lapSeconds: Int
            var recoverySecondsPerLap: Int
            var dispatch: [String: Dispatch]
        }

        struct Pending: Decodable {
            var scope: String
            var field: String
            var reason: String
        }

        var task: String
        var spec: String
        var buildsOn: [Int]
        var lines: [Line]
        var meijoLoop: Loop
        var pendingItems: [Pending]
    }

    private static func data() throws -> Data { try Data(contentsOf: root.appendingPathComponent(path)) }
    private static func json() throws -> NagoyaWave1Timetable { try JSONDecoder().decode(NagoyaWave1Timetable.self, from: data()) }
    private static func derived() throws -> Derived { try JSONDecoder().decode(Derived.self, from: data()) }

    private static var spec: NagoyaWave1Timetable { NagoyaWave1TimetableSpec.timetable }

    private func pattern(_ id: String) throws -> NagoyaWave1ServicePattern {
        try XCTUnwrap(NagoyaWave1TimetableSpec.lines.flatMap(\.patterns).first { $0.id == id }, id)
    }

    // MARK: - JSON and Swift

    func testTheJSONDecodesToTheSwiftTable() throws {
        let json = try Self.json()
        XCTAssertEqual(json, Self.spec)
        XCTAssertEqual(json.version, 1)
        XCTAssertEqual(json.decision, 1483)
        XCTAssertEqual(json.minTurnaroundFloorSeconds, 120)
        let derived = try Self.derived()
        XCTAssertEqual(derived.task, "NAGOYA-WAVE1-TIMETABLE-OPERATIONS-SPEC")
        XCTAssertEqual(derived.spec, "nagoya_wave1_spec.json")
        XCTAssertEqual(derived.buildsOn, [1405, 1436, 1472, 1476])
    }

    func testEveryLineAndPatternFieldByField() throws {
        let json = try Self.json()
        XCTAssertEqual(json.lines.map(\.id), Self.lineIDs)
        XCTAssertEqual(NagoyaWave1TimetableSpec.lines.map(\.id), Self.lineIDs)
        for (a, b) in zip(json.lines, NagoyaWave1TimetableSpec.lines) {
            XCTAssertEqual(a.peakTph, b.peakTph, b.id)
            XCTAssertEqual(a.peakHeadwayMin, b.peakHeadwayMin, b.id)
            XCTAssertEqual(a.offpeakTph, b.offpeakTph, b.id)
            XCTAssertEqual(a.offpeakHeadwayMin, b.offpeakHeadwayMin, b.id)
            XCTAssertEqual(a.lateNightTph, b.lateNightTph, b.id)
            XCTAssertEqual(a.offpeakVerified, b.offpeakVerified, b.id)
            XCTAssertEqual(a.minTurnaroundSeconds, b.minTurnaroundSeconds, b.id)
            XCTAssertEqual(a.overtakes, b.overtakes, b.id)
            XCTAssertEqual(a.patterns.map(\.id), b.patterns.map(\.id), b.id)
            for (p, q) in zip(a.patterns, b.patterns) {
                XCTAssertEqual(p.gameService, q.gameService, q.id)
                XCTAssertEqual(p.stops, q.stops, q.id)
                XCTAssertEqual(p.partialStops, q.partialStops, q.id)
                XCTAssertEqual(p.peakTph, q.peakTph, q.id)
                XCTAssertEqual(p.offpeakTph, q.offpeakTph, q.id)
                XCTAssertEqual(p.lateNightTph, q.lateNightTph, q.id)
                XCTAssertEqual(p.oneWaySeconds, q.oneWaySeconds, q.id)
                XCTAssertEqual(p.planningSpeedKmh, q.planningSpeedKmh, q.id)
                XCTAssertEqual(p.series, q.series, q.id)
                XCTAssertEqual(p.cars, q.cars, q.id)
                XCTAssertEqual(p.modelKey, q.modelKey, q.id)
                XCTAssertEqual(q.lineID, b.id)
            }
        }
        XCTAssertEqual(json.meijoLoop, NagoyaWave1TimetableSpec.meijoLoop)
        XCTAssertEqual(json.airportExpress, NagoyaWave1TimetableSpec.airportExpress)
        XCTAssertEqual(json.transfers, NagoyaWave1TimetableSpec.transfers)
        XCTAssertEqual(json.shinkansen, NagoyaWave1TimetableSpec.shinkansen)
        XCTAssertEqual(json.pendingItems, NagoyaWave1TimetableSpec.pendingItems)
    }

    func testTheJSONsDerivedTablesAreRecomputed() throws {
        let derived = try Self.derived()
        XCTAssertEqual(derived.lines.map(\.id), Self.lineIDs)
        for line in derived.lines {
            let operations = try XCTUnwrap(NagoyaWave1TimetableSpec.lineOperations(line.id))
            let slowest = try XCTUnwrap(operations.slowestPattern)
            XCTAssertEqual(line.fleet.basisPattern, slowest.id, line.id)
            XCTAssertEqual(line.fleet.roundTripSeconds, NagoyaWave1TimetableSpec.roundTripSeconds(pattern: slowest), line.id)
            XCTAssertEqual(line.fleet.peak, NagoyaWave1TimetableSpec.fleet(lineID: line.id, period: .peak), line.id)
            XCTAssertEqual(line.fleet.offpeak, NagoyaWave1TimetableSpec.fleet(lineID: line.id, period: .offpeak), line.id)
            XCTAssertEqual(line.fleet.lateNight, NagoyaWave1TimetableSpec.fleet(lineID: line.id, period: .lateNight), line.id)
            XCTAssertEqual(line.nightStabling.consists, NagoyaWave1TimetableSpec.nightStablingConsists(lineID: line.id), line.id)
            XCTAssertEqual(line.nightStabling.depot, "pending", line.id)
            XCTAssertNil(line.nightStabling.trackCount, line.id)
            XCTAssertEqual(line.lateNightBasis, "gameDefault", line.id)
            XCTAssertEqual(line.topology, line.id == "nagoyasubway:M" ? "loop" : "linear")
            for period in NagoyaWave1ServicePeriod.allCases {
                XCTAssertEqual(line.departureTemplate[period.rawValue], NagoyaWave1TimetableSpec.departureTemplate(lineID: line.id, period: period), line.id)
            }
            for pattern in line.patterns {
                XCTAssertEqual(pattern.modelStatus, "pendingWave1Model", pattern.id)
                XCTAssertEqual(pattern.oneWayBasis, pattern.id == "meitetsu:TA|musky" ? "spec" : "gameDefault", pattern.id)
            }
        }
        XCTAssertEqual(derived.pendingItems.map { NagoyaWave1TimetablePendingItem($0.scope, $0.field) }, NagoyaWave1TimetableSpec.pendingItems)
        XCTAssertTrue(derived.pendingItems.allSatisfy { !$0.reason.isEmpty })
    }

    // MARK: - Decision 1476

    func testTheTimetableAgreesWithTheWiringSpec() {
        XCTAssertEqual(NagoyaWave1TimetableSpec.validateAgainstWiringSpec(), [])
        for (operations, line) in zip(NagoyaWave1TimetableSpec.lines, NagoyaWave1WiringSpec.lines) {
            XCTAssertEqual(operations.id, line.id)
            XCTAssertEqual(operations.peakTph, line.service.peakTph, line.id)
            XCTAssertEqual(operations.offpeakTph, line.service.offpeakTph, line.id)
            XCTAssertEqual(operations.peakHeadwayMin, line.service.peakHeadwayMin, line.id)
            XCTAssertEqual(operations.offpeakHeadwayMin, line.service.offpeakHeadwayMin, line.id)
            XCTAssertEqual(operations.lateNightTph, (operations.offpeakTph + 1) / 2, line.id)
            XCTAssertEqual(Set(operations.patterns.map(\.gameService)), Set(line.gameServices), line.id)
            let codes = line.stations.map(\.code)
            for pattern in operations.patterns {
                let positions = pattern.stops.compactMap { codes.firstIndex(of: $0) }
                XCTAssertEqual(positions.count, pattern.stops.count, pattern.id)
                XCTAssertEqual(positions, positions.sorted(), pattern.id)
                XCTAssertTrue(Set(pattern.partialStops).isSubset(of: codes), pattern.id)
            }
        }
    }

    func testTurnaroundsAndRunTimes() throws {
        for line in NagoyaWave1TimetableSpec.lines {
            XCTAssertGreaterThanOrEqual(line.minTurnaroundSeconds, 120, line.id)
            let wiring = try XCTUnwrap(NagoyaWave1WiringSpec.lines.first { $0.id == line.id })
            for pattern in line.patterns {
                if let speed = pattern.planningSpeedKmh {
                    XCTAssertEqual(pattern.oneWaySeconds, NagoyaWave1TimetableSpec.oneWaySeconds(lengthKm: wiring.lengthKm, planningSpeedKmh: speed), pattern.id)
                }
            }
        }
        XCTAssertEqual(NagoyaWave1TimetableSpec.oneWaySeconds(lengthKm: 15.2, planningSpeedKmh: 38), 1_440)
        XCTAssertEqual(NagoyaWave1TimetableSpec.oneWaySeconds(lengthKm: 102.7, planningSpeedKmh: 70), 5_282)
    }

    // MARK: - Consists

    func testRequiredActiveConsists() throws {
        let musky = try pattern("meitetsu:TA|musky")
        XCTAssertEqual(NagoyaWave1TimetableSpec.roundTripSeconds(pattern: musky), 2 * (1_680 + 300))
        XCTAssertEqual(NagoyaWave1TimetableSpec.requiredActiveConsists(pattern: musky, period: .offpeak), 3)
        XCTAssertNil(NagoyaWave1TimetableSpec.requiredActiveConsists(pattern: musky, period: .peak))
        XCTAssertEqual(NagoyaWave1TimetableSpec.requiredActiveConsists(pattern: musky, period: .lateNight), 0)

        let higashiyama = try pattern("nagoyasubway:H|local")
        XCTAssertEqual(NagoyaWave1TimetableSpec.roundTripSeconds(pattern: higashiyama), 4_996)
        XCTAssertEqual(NagoyaWave1TimetableSpec.requiredActiveConsists(pattern: higashiyama, period: .peak), 28)
        XCTAssertEqual(NagoyaWave1TimetableSpec.requiredActiveConsists(pattern: higashiyama, period: .offpeak), 14)

        // The loop counts both ways round.
        let meijo = try pattern("nagoyasubway:M|loop")
        XCTAssertEqual(NagoyaWave1TimetableSpec.roundTripSeconds(pattern: meijo), 2_970 + 120)
        XCTAssertEqual(NagoyaWave1TimetableSpec.requiredActiveConsists(pattern: meijo, period: .peak), 2 * 17)
        XCTAssertEqual(NagoyaWave1TimetableSpec.requiredActiveConsists(pattern: meijo, period: .lateNight), 2 * 3)

        // ceil(roundTripMinutes / headwayMinutes) with headway 60 / tph, in
        // whole numbers.
        for line in NagoyaWave1TimetableSpec.lines {
            for pattern in line.patterns {
                for period in NagoyaWave1ServicePeriod.allCases {
                    guard let tph = pattern.tph(period), let trip = NagoyaWave1TimetableSpec.roundTripSeconds(pattern: pattern) else { continue }
                    let directions = line.id == "nagoyasubway:M" ? 2 : 1
                    XCTAssertEqual(
                        NagoyaWave1TimetableSpec.requiredActiveConsists(pattern: pattern, period: period),
                        directions * ((trip * tph + 3_599) / 3_600), "\(pattern.id) \(period)"
                    )
                }
            }
        }
        XCTAssertEqual(NagoyaWave1TimetableSpec.ceilDiv(0, 3_600), 0)
        XCTAssertEqual(NagoyaWave1TimetableSpec.ceilDiv(3_600, 3_600), 1)
        XCTAssertEqual(NagoyaWave1TimetableSpec.ceilDiv(3_601, 3_600), 2)
    }

    // MARK: - Meijo loop

    func testTheMeijoLoopClosesBothWays() {
        let loop = NagoyaWave1TimetableSpec.meijoLoop
        XCTAssertEqual(loop.clockwise, NagoyaWave1WiringSpec.meijo.loopOrder)
        XCTAssertEqual(loop.counterClockwise, Array(loop.clockwise.reversed()))
        for direction in NagoyaWave1LoopDirection.allCases {
            let ring = loop.order(direction)
            XCTAssertEqual(ring.first, "M01", direction.rawValue)
            XCTAssertEqual(ring.last, "M01", direction.rawValue)
            XCTAssertEqual(ring.count, 18, direction.rawValue)
        }
        XCTAssertEqual(loop.referenceStation, "M01")
        XCTAssertFalse(loop.meikoThroughRunningInWave1)
        XCTAssertEqual(NagoyaWave1LoopDirection.clockwise.nameJA, "右回り")
        XCTAssertEqual(NagoyaWave1LoopDirection.counterClockwise.nameJA, "左回り")
    }

    func testLoopDispatchIsOffsetBothWays() throws {
        let derived = try Self.derived()
        XCTAssertEqual(derived.meijoLoop.clockwiseJA, NagoyaWave1LoopDirection.clockwise.nameJA)
        XCTAssertEqual(derived.meijoLoop.counterClockwiseJA, NagoyaWave1LoopDirection.counterClockwise.nameJA)
        let meijo = try pattern("nagoyasubway:M|loop")
        XCTAssertEqual(derived.meijoLoop.lapSeconds, meijo.oneWaySeconds)
        XCTAssertEqual(derived.meijoLoop.recoverySecondsPerLap, NagoyaWave1TimetableSpec.meijo.minTurnaroundSeconds)
        let expectedGap: [NagoyaWave1ServicePeriod: Int] = [.peak: 94, .offpeak: 300, .lateNight: 600]
        for period in NagoyaWave1ServicePeriod.allCases {
            let dispatch = try XCTUnwrap(derived.meijoLoop.dispatch[period.rawValue])
            let clockwise = NagoyaWave1TimetableSpec.loopDispatchSchedule(direction: .clockwise, period: period)
            let counter = NagoyaWave1TimetableSpec.loopDispatchSchedule(direction: .counterClockwise, period: period)
            XCTAssertEqual(dispatch.tph, NagoyaWave1TimetableSpec.meijo.tph(period))
            XCTAssertEqual(dispatch.clockwise, clockwise, period.rawValue)
            XCTAssertEqual(dispatch.counterClockwise, counter, period.rawValue)
            XCTAssertEqual(clockwise.count, dispatch.tph)
            XCTAssertEqual(counter.count, dispatch.tph)
            XCTAssertTrue(Set(clockwise).isDisjoint(with: counter), period.rawValue)
            XCTAssertTrue(clockwise.allSatisfy { (0..<3_600).contains($0) })
            XCTAssertTrue(counter.allSatisfy { (0..<3_600).contains($0) })
            XCTAssertEqual(clockwise, clockwise.sorted())
            let gap = NagoyaWave1TimetableSpec.closestLoopDepartureGapSeconds(period: period)
            XCTAssertEqual(gap, expectedGap[period], period.rawValue)
            XCTAssertGreaterThanOrEqual(gap, NagoyaWave1TimetableSpec.meijoLoop.antiSimultaneousGuardSeconds, period.rawValue)
        }
        XCTAssertEqual(NagoyaWave1TimetableSpec.loopDispatchSchedule(direction: .counterClockwise, period: .peak).first, 3_600 / 38)
    }

    // MARK: - Airport express

    func testTheAirportExpressIsAStrictSubset() throws {
        let express = NagoyaWave1TimetableSpec.airportExpress
        let airport = NagoyaWave1Airport.chubuCentrair
        XCTAssertEqual(express.lineID, airport.railLine)
        XCTAssertEqual(express.railStation, airport.railStation)
        XCTAssertEqual(express.airportIATA, airport.iata)
        let musky = try pattern(express.pattern)
        XCTAssertEqual(musky.gameService, "μSKY")
        XCTAssertEqual(musky.stops.first, express.origin)
        XCTAssertEqual(musky.stops.last, express.railStation)
        XCTAssertEqual(musky.oneWaySeconds, airport.fastestRailToMeitetsuNagoyaMin * 60)
        XCTAssertNil(musky.planningSpeedKmh)
        for id in express.strictSubsetOf {
            let other = try pattern(id)
            XCTAssertTrue(musky.served.isStrictSubset(of: other.served), id)
            XCTAssertLessThan(musky.oneWaySeconds, other.oneWaySeconds, id)
        }
        // Off the peak: μSKY 2, limited express 2, local 4 (the contract's
        // semi-express folded into the game's local).
        let line = try XCTUnwrap(NagoyaWave1TimetableSpec.lineOperations("meitetsu:TA"))
        XCTAssertEqual(line.patterns.map(\.offpeakTph), [2, 2, 4])
        XCTAssertEqual(line.patterns.compactMap(\.offpeakTph).reduce(0, +), line.offpeakTph)
        XCTAssertEqual(line.overtakes.count, 3)
    }

    // MARK: - Transfers

    func testTransferHubsAreTheNineInterchanges() {
        XCTAssertEqual(NagoyaWave1TimetableSpec.transfers.map(\.hub), NagoyaWave1Interchange.wave1.map(\.id))
        XCTAssertEqual(NagoyaWave1TimetableSpec.transfers.map(\.pairs.count), [15, 6, 1, 1, 1, 1, 0, 0, 0])
    }

    func testTransferBuffersAreSymmetric() {
        let lineOf = Dictionary(NagoyaWave1WiringSpec.lines.flatMap { line in line.stations.map { ($0.code, line.id) } }, uniquingKeysWith: { a, _ in a })
        for hub in NagoyaWave1Interchange.wave1 {
            let lines = hub.members.compactMap { lineOf[$0] }
            for a in lines {
                XCTAssertNil(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: hub.id, fromLine: a, toLine: a), hub.id)
                for b in lines where a != b {
                    let there = NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: hub.id, fromLine: a, toLine: b)
                    XCTAssertNotNil(there, "\(hub.id) \(a)→\(b)")
                    XCTAssertEqual(there, NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: hub.id, fromLine: b, toLine: a), "\(hub.id) \(a)↔\(b)")
                    XCTAssertGreaterThanOrEqual(there ?? 0, NagoyaWave1TimetableSpec.minWalkSeconds)
                }
            }
        }
        XCTAssertEqual(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: "nagoya", fromLine: "jrcentral:CA", toLine: "jrcentral:CF"), 120)
        XCTAssertEqual(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: "kanayama", fromLine: "nagoyasubway:M", toLine: "meitetsu:TA"), 240)
        XCTAssertNil(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: "sakae", fromLine: "nagoyasubway:H", toLine: "aonami:AN"))
        XCTAssertNil(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: "nowhere", fromLine: "nagoyasubway:H", toLine: "nagoyasubway:M"))
    }

    func testShinkansenWalksAndConnectionWindows() {
        let shinkansen = NagoyaWave1TimetableSpec.shinkansenSystem
        XCTAssertEqual(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: "nagoya", fromLine: "jrcentral:CA", toLine: shinkansen), 180)
        XCTAssertEqual(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: "nagoya", fromLine: shinkansen, toLine: "kintetsu:E"), 420)
        XCTAssertEqual(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: "toyohashi", fromLine: "jrcentral:CA", toLine: shinkansen), 180)
        XCTAssertNil(NagoyaWave1TimetableSpec.transferBufferSeconds(atHub: "kanayama", fromLine: "jrcentral:CA", toLine: shinkansen))
        // From the walk to the walk plus one gap of the train caught.
        XCTAssertEqual(NagoyaWave1TimetableSpec.connectionWindow(atHub: "nagoya", fromLine: "jrcentral:CA", toLine: "nagoyasubway:H", period: .offpeak), 300...660)
        XCTAssertEqual(NagoyaWave1TimetableSpec.connectionWindow(atHub: "nagoya", fromLine: "nagoyasubway:H", toLine: "aonami:AN", period: .peak), 420...1_020)
        XCTAssertNil(NagoyaWave1TimetableSpec.connectionWindow(atHub: "nagoya", fromLine: "jrcentral:CA", toLine: shinkansen, period: .peak))
        XCTAssertEqual(NagoyaWave1TimetableSpec.shinkansen.services.map(\.name), ["のぞみ", "ひかり", "こだま"])
        XCTAssertFalse(NagoyaWave1TimetableSpec.shinkansen.inWave1)
    }

    func testTheShinkansenLeavesThroughTheGamesBorderPortals() throws {
        for id in NagoyaWave1TimetableSpec.shinkansen.portals {
            let portal = try XCTUnwrap(BorderPortalCatalog.portal(id: id), id)
            XCTAssertTrue(portal.connects(.jpNagoya, portal.fromRegion == .jpNagoya ? portal.toRegion : portal.fromRegion), id)
            XCTAssertTrue(portal.systemIDs.contains(NagoyaWave1TimetableSpec.shinkansenSystem), id)
        }
        XCTAssertEqual(Set(BorderPortalCatalog.portals(touching: .jpNagoya).map(\.id)), Set(NagoyaWave1TimetableSpec.portalIDs))
    }

    // MARK: - Pending and Codable

    func testThePendingLedgerFollowsTheData() {
        XCTAssertEqual(NagoyaWave1TimetableSpec.pendingItems, NagoyaWave1TimetableSpec.requiredPendingItems(for: Self.spec))
        XCTAssertEqual(NagoyaWave1TimetableSpec.pendingItems.count, 48)
        XCTAssertTrue(NagoyaWave1TimetableSpec.pendingItems.contains(.init("timetable", "departureSecondsByStation")))
        XCTAssertTrue(NagoyaWave1TimetableSpec.pendingItems.contains(.init("airportExpress", "flightBankWindows")))
        XCTAssertTrue(NagoyaWave1TimetableSpec.pendingItems.contains(.init("meijoLoop", "directionNames")))
        for line in Self.lineIDs {
            XCTAssertTrue(NagoyaWave1TimetableSpec.pendingItems.contains(.init(line, "nightStabling.depot")), line)
        }
    }

    func testCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Self.spec)
        XCTAssertEqual(try JSONDecoder().decode(NagoyaWave1Timetable.self, from: data), Self.spec)
        let again = try encoder.encode(JSONDecoder().decode(NagoyaWave1Timetable.self, from: data))
        XCTAssertEqual(again, data)
        for period in NagoyaWave1ServicePeriod.allCases {
            XCTAssertEqual(try JSONDecoder().decode(NagoyaWave1ServicePeriod.self, from: encoder.encode(period)), period)
        }
    }

    // MARK: - Broken on purpose

    private func problems(_ change: (inout NagoyaWave1Timetable) -> Void) -> [NagoyaWave1TimetableProblem] {
        var timetable = Self.spec
        change(&timetable)
        return NagoyaWave1TimetableSpec.problems(in: timetable)
    }

    func testABadStationCode() {
        let found = problems { $0.lines[0].patterns[0].stops[1] = "NH35" }
        XCTAssertTrue(found.contains(.stop("meitetsu:TA|musky|NH35")), "\(found)")
    }

    func testStopsOutOfOrder() {
        let found = problems { $0.lines[1].patterns[0].stops.swapAt(1, 2) }
        XCTAssertTrue(found.contains(.stop("jrcentral:CA|newrapid|order")), "\(found)")
    }

    func testAPatternThatStopsShort() {
        let found = problems { _ = $0.lines[3].patterns[0].stops.removeLast() }
        XCTAssertTrue(found.contains(.termini("kintetsu:E|express")), "\(found)")
    }

    func testALoopDirectionMissing() {
        let found = problems { $0.meijoLoop.counterClockwise = [] }
        XCTAssertTrue(found.contains(.loop("counterClockwise")), "\(found)")
        XCTAssertTrue(found.contains(.loop("counterClockwise|closed")), "\(found)")
    }

    func testTheMeikoLineStaysOut() {
        XCTAssertTrue(problems { $0.meijoLoop.meikoThroughRunningInWave1 = true }.contains(.loop("meiko")))
    }

    func testAGuardLongerThanThePeakGap() {
        let found = problems { $0.meijoLoop.antiSimultaneousGuardSeconds = 120 }
        XCTAssertTrue(found.contains(.loopGuard("peak")), "\(found)")
        XCTAssertFalse(found.contains(.loopGuard("offpeak")), "\(found)")
    }

    func testTrainsAnHourThatDisagreeWithTheContract() {
        let found = problems { $0.lines[6].peakTph = 7 }
        XCTAssertTrue(found.contains(.period("aonami:AN|peak")), "\(found)")
    }

    func testTheContractChangingUnderTheTimetable() {
        var wiring = NagoyaWave1WiringSpec.lines
        wiring[4].service.offpeakTph = 12
        let found = NagoyaWave1TimetableSpec.problems(in: Self.spec, lines: wiring)
        XCTAssertTrue(found.contains(.period("nagoyasubway:H|offpeak")), "\(found)")
    }

    func testALateNightFigureOffTheRule() {
        let found = problems { $0.lines[4].lateNightTph = 6 }
        XCTAssertTrue(found.contains(.period("nagoyasubway:H|lateNight")), "\(found)")
    }

    func testAPatternSplitThatDoesNotAddUp() {
        let found = problems { $0.lines[0].patterns[2].offpeakTph = 5 }
        XCTAssertTrue(found.contains(.tph("meitetsu:TA|offpeak|sum")), "\(found)")
    }

    func testATurnaroundUnderTwoMinutes() {
        let found = problems { $0.lines[6].minTurnaroundSeconds = 119 }
        XCTAssertTrue(found.contains(.turnaround("aonami:AN")), "\(found)")
    }

    func testARunTimeOffThePlanningSpeed() {
        let found = problems { $0.lines[6].patterns[0].oneWaySeconds = 1_400 }
        XCTAssertTrue(found.contains(.oneWay("aonami:AN|local")), "\(found)")
    }

    func testAFormationTheLineDoesNotRun() {
        let found = problems { $0.lines[4].patterns[0].cars = 8 }
        XCTAssertTrue(found.contains(.stock("nagoyasubway:H|local")), "\(found)")
    }

    func testAnAirportExpressThatIsNotASubset() {
        let found = problems { $0.lines[0].patterns[0].partialStops.append("TA03") }
        XCTAssertTrue(found.contains(.airport("subset|meitetsu:TA|ltdexp")), "\(found)")
    }

    func testAnOvertakeByASlowerTrain() {
        let found = problems { $0.lines[2].patterns[0].oneWaySeconds = 3_500 }
        XCTAssertTrue(found.contains(.overtake("jrcentral:CF|sectrapid>jrcentral:CF|local")), "\(found)")
        XCTAssertTrue(found.contains(.oneWay("jrcentral:CF|sectrapid")), "\(found)")
    }

    func testAHubMissing() {
        XCTAssertTrue(problems { _ = $0.transfers.remove(at: 2) }.contains(.hub("set")))
    }

    func testAHubPairMissing() {
        let found = problems { _ = $0.transfers[0].pairs.removeLast() }
        XCTAssertTrue(found.contains(.hub("nagoya")), "\(found)")
    }

    func testAWalkTooShort() {
        let found = problems { $0.transfers[4].pairs[0].walkSeconds = 30 }
        XCTAssertTrue(found.contains(.transfer("chikusa|CF03-H12|walk")), "\(found)")
    }

    func testAPortalMissingFromTheGame() {
        let portals = BorderPortalCatalog.all.filter { $0.id != "portal-tokaido-east" }
        let found = NagoyaWave1TimetableSpec.problems(in: Self.spec, portals: portals)
        XCTAssertEqual(found, [.portal("portal-tokaido-east")])
    }

    func testAPendingItemDropped() {
        XCTAssertTrue(problems { _ = $0.pendingItems.removeLast() }.contains(.pending))
    }

    func testALineMissing() {
        XCTAssertTrue(problems { _ = $0.lines.removeLast() }.contains(.lineSet))
    }
}
