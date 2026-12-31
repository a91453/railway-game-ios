import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1484: ``TokyoWave12TimetableSpec`` against its JSON twin
/// (`tools/tokyo-map/tokyo_wave12_timetable_spec.json`), decision 1478's
/// wiring (``TokyoWave12WiringSpec``) and GameCore's
/// ``BorderPortalCatalog``; the Yamanote Line both ways round, express
/// stops, the Shinkansen's turnaround, trains in service, walks and the
/// checker (``TokyoWave12TimetableChecker``).
final class TokyoWave12TimetableTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func json() throws -> TokyoWave12TimetableDocument {
        let data = try Data(contentsOf: root.appendingPathComponent("tools/tokyo-map/tokyo_wave12_timetable_spec.json"))
        return try JSONDecoder().decode(TokyoWave12TimetableDocument.self, from: data)
    }

    private static let lineIDs = [
        "jreast:JY", "jreast:JK", "jreast:JC", "jreast:JT", "metro:G", "metro:M", "toei:A", "keikyu:KK", "keikyu:KK-airport",
        "jreast:JO", "tokyu:TY",
    ]

    // MARK: - The JSON

    func testTheJSONMatchesTheSwiftTablesFieldByField() throws {
        let json = try Self.json()
        let swift = TokyoWave12TimetableSpec.document
        XCTAssertEqual(json.decision, 1484)
        XCTAssertEqual(json.version, 1)
        XCTAssertEqual(json.task, "TOKYO-WAVE12-TIMETABLE-OPERATIONS-SPEC")
        XCTAssertEqual(json.basis, swift.basis)
        XCTAssertEqual(json.lines.map(\.lineID), Self.lineIDs)
        XCTAssertEqual(swift.lines.map(\.lineID), Self.lineIDs)
        for (a, b) in zip(json.lines, swift.lines) {
            XCTAssertEqual(a.topology, b.topology, a.lineID)
            XCTAssertEqual(a.headwayMinutes, b.headwayMinutes, a.lineID)
            XCTAssertEqual(a.patterns.map(\.id), b.patterns.map(\.id), a.lineID)
            for (p, q) in zip(a.patterns, b.patterns) {
                XCTAssertEqual(p.lineID, q.lineID, p.id)
                XCTAssertEqual(p.jaName, q.jaName, p.id)
                XCTAssertEqual(p.kind, q.kind, p.id)
                XCTAssertEqual(p.direction, q.direction, p.id)
                XCTAssertEqual(p.trunk, q.trunk, p.id)
                XCTAssertEqual(p.segments, q.segments, p.id)
                XCTAssertEqual(p.stops, q.stops, p.id)
                XCTAssertEqual(p.overtakeAt, q.overtakeAt, p.id)
                XCTAssertEqual(p.planningRunMinutes, q.planningRunMinutes, p.id)
                XCTAssertEqual(p.minTurnaroundSeconds, q.minTurnaroundSeconds, p.id)
                for period in TokyoWave12TimetablePeriod.allCases {
                    XCTAssertEqual(p.service(in: period), q.service(in: period), "\(p.id)|\(period.rawValue)")
                }
            }
        }
        XCTAssertEqual(json.loop, swift.loop)
        XCTAssertEqual(json.airport, swift.airport)
        XCTAssertEqual(json.shinkansen, swift.shinkansen)
        XCTAssertEqual(json.transfers, swift.transfers)
        XCTAssertEqual(json.pendingItems, swift.pendingItems)
        XCTAssertEqual(json, swift)
    }

    func testTheTimetableAgreesWithDecision1478sWiring() {
        XCTAssertEqual(TokyoWave12TimetableSpec.validateAgainstWiringSpec(), [])
        XCTAssertEqual(TokyoWave12TimetableSpec.lines.map(\.lineID), TokyoWave12WiringSpec.lines.map(\.id))
        let codes = Set(TokyoWave12WiringSpec.lines.flatMap { $0.allStations.map(\.code) })
        for (timetable, wiring) in zip(TokyoWave12TimetableSpec.lines, TokyoWave12WiringSpec.lines) {
            XCTAssertEqual(timetable.topology, wiring.topology.rawValue, wiring.id)
            XCTAssertEqual(timetable.headwayMinutes.peak, wiring.peakHeadwayMinutes, wiring.id)
            XCTAssertEqual(timetable.headwayMinutes.offpeak, wiring.offpeakHeadwayMinutes, wiring.id)
            XCTAssertGreaterThanOrEqual(timetable.headwayMinutes.lateNight, wiring.offpeakHeadwayMinutes, wiring.id)
            for pattern in timetable.patterns {
                XCTAssertTrue(Set(pattern.stops).isSubset(of: codes), pattern.id)
                XCTAssertTrue(Set(pattern.overtakeAt).isSubset(of: codes), pattern.id)
            }
        }
    }

    func testServicePatternsByLine() {
        XCTAssertEqual(TokyoWave12TimetableSpec.servicePatterns(forLineID: "jreast:JY").map(\.id), ["jreast:JY|outer", "jreast:JY|inner"])
        XCTAssertEqual(
            TokyoWave12TimetableSpec.servicePatterns(forLineID: "keikyu:KK-airport").map(\.id),
            ["keikyu:KK-airport|airportRapid", "keikyu:KK-airport|local"]
        )
        for id in Self.lineIDs {
            XCTAssertFalse(TokyoWave12TimetableSpec.servicePatterns(forLineID: id).isEmpty, id)
        }
        XCTAssertTrue(TokyoWave12TimetableSpec.servicePatterns(forLineID: "metro:F").isEmpty)
        XCTAssertEqual(TokyoWave12TimetableSpec.pattern(id: "keikyu:KK|kaitoku")?.jaName, "快特")
        XCTAssertNil(TokyoWave12TimetableSpec.pattern(id: "keikyu:KK|tokkyu"))
    }

    func testPartsOfTheDayMapOntoGameCores() {
        XCTAssertEqual(TokyoWave12TimetablePeriod.peak.servicePeriods, [.morningPeak, .eveningPeak])
        XCTAssertEqual(TokyoWave12TimetablePeriod.offpeak.servicePeriods, [.offPeak])
        XCTAssertEqual(TokyoWave12TimetablePeriod.lateNight.servicePeriods, [.lateNight])
        for period in ServicePeriod.allCases {
            XCTAssertTrue(TokyoWave12TimetablePeriod.of(period).servicePeriods.contains(period), period.rawValue)
        }
        XCTAssertEqual(Set(TokyoWave12TimetablePeriod.allCases.flatMap(\.servicePeriods)), Set(ServicePeriod.allCases))
    }

    // MARK: - The Yamanote Line

    func testTheYamanoteLineClosesBothWaysRound() throws {
        let loop = TokyoWave12TimetableSpec.loop
        let codes = TokyoWave12WiringSpec.yamanote.stations.map(\.code)
        XCTAssertEqual(loop.lineID, TokyoWave12WiringSpec.yamanote.id)
        for direction in TokyoWave12LoopDirection.allCases {
            let order = loop.order(direction)
            XCTAssertEqual(order.first, "JY24", direction.rawValue)
            XCTAssertEqual(order.last, "JY24", direction.rawValue)
            XCTAssertEqual(order.count, codes.count + 1, direction.rawValue)
            XCTAssertEqual(Set(order), Set(codes), direction.rawValue)
        }
        // 内回り follows the station numbers up, 外回り down.
        XCTAssertEqual(Array(loop.counterClockwiseOrder.prefix(3)), ["JY24", "JY25", "JY26"])
        XCTAssertEqual(Array(loop.clockwiseOrder.prefix(3)), ["JY24", "JY23", "JY22"])
        XCTAssertEqual(Array(loop.clockwiseOrder.reversed()), loop.counterClockwiseOrder)
        XCTAssertEqual(loop.jaName(.clockwise), "外回り")
        XCTAssertEqual(loop.jaName(.counterClockwise), "内回り")
        XCTAssertEqual(loop.depotNodes.map(\.code), ["JY24", "JY25", "JY13", "JY09"])
        XCTAssertEqual(loop.depotNodes.map(\.jaName), ["大崎", "品川", "池袋", "田端"])
        // No track count is filled in before the map pack lays them.
        XCTAssertTrue(loop.depotNodes.allSatisfy { $0.sidingTracks == nil })
        for pattern in TokyoWave12TimetableSpec.servicePatterns(forLineID: loop.lineID) {
            let direction = try XCTUnwrap(pattern.direction, pattern.id)
            XCTAssertEqual(pattern.stops, Array(loop.order(direction).dropLast()), pattern.id)
            XCTAssertEqual(pattern.planningRunMinutes, loop.circuitMinutes, pattern.id)
            XCTAssertEqual(pattern.roundTripMinutes, loop.circuitMinutes, pattern.id)
            XCTAssertNil(pattern.minTurnaroundSeconds, pattern.id)
        }
    }

    func testBothWaysRoundLeaveHalfAHeadwayApart() {
        let offsets = TokyoWave12TimetableSpec.loop.counterClockwiseOffsetSeconds
        for period in TokyoWave12TimetablePeriod.allCases {
            let outer = TokyoWave12TimetableSpec.loopDispatchSchedule(direction: .clockwise, period: period)
            let inner = TokyoWave12TimetableSpec.loopDispatchSchedule(direction: .counterClockwise, period: period)
            XCTAssertFalse(outer.isEmpty, period.rawValue)
            XCTAssertEqual(outer.count, inner.count, period.rawValue)
            XCTAssertTrue(Set(outer).isDisjoint(with: inner), period.rawValue)
            for (a, b) in zip(outer, inner) {
                XCTAssertEqual(b - a, offsets[period], period.rawValue)
            }
            let gaps = zip(outer, outer.dropFirst()).map { $1 - $0 }
            XCTAssertEqual(Set(gaps).count, 1, period.rawValue)
            XCTAssertEqual((gaps.first ?? 0) * outer.count, 3_600, period.rawValue)
            XCTAssertTrue(outer.allSatisfy { (0..<3_600).contains($0) } && inner.allSatisfy { (0..<3_600).contains($0) }, period.rawValue)
        }
        XCTAssertEqual(
            TokyoWave12TimetableSpec.loopDispatchSchedule(direction: .clockwise, period: .peak), Array(stride(from: 0, to: 3_600, by: 150))
        )
        XCTAssertEqual(Array(TokyoWave12TimetableSpec.loopDispatchSchedule(direction: .counterClockwise, period: .peak).prefix(3)), [75, 225, 375])
        XCTAssertEqual(TokyoWave12TimetableSpec.dispatchSchedule(headwaySeconds: 0, offsetSeconds: 0), [])
        XCTAssertEqual(TokyoWave12TimetableSpec.dispatchSchedule(headwaySeconds: 600, offsetSeconds: 3_600), [])
    }

    // MARK: - Stops and frequency

    func testExpressStopsAreStrictSubsetsInRouteOrder() throws {
        let checker = TokyoWave12TimetableChecker()
        var expresses = 0
        for line in TokyoWave12TimetableSpec.lines {
            for pattern in line.patterns {
                let route = try XCTUnwrap(checker.route(of: pattern), pattern.id)
                let positions = pattern.stops.compactMap { route.firstIndex(of: $0) }
                XCTAssertEqual(positions.count, pattern.stops.count, pattern.id)
                XCTAssertEqual(positions, positions.sorted(), pattern.id)
                XCTAssertEqual(Set(positions).count, positions.count, pattern.id)
                if pattern.kind.stopsEverywhere {
                    XCTAssertEqual(pattern.stops, route, pattern.id)
                } else {
                    expresses += 1
                    XCTAssertTrue(Set(pattern.stops).isStrictSubset(of: route), pattern.id)
                    XCTAssertEqual(pattern.stops.first, route.first, pattern.id)
                    XCTAssertEqual(pattern.stops.last, route.last, pattern.id)
                }
            }
        }
        XCTAssertEqual(expresses, 4)
        XCTAssertEqual(TokyoWave12TimetableSpec.pattern(id: "keikyu:KK-airport|airportRapid")?.stops, ["KK00", "KK01", "KK16", "KK17"])
    }

    func testTrunkTrainsAddUpToTheLinesHeadway() throws {
        for line in TokyoWave12TimetableSpec.lines {
            let trunk = line.patterns.filter(\.trunk)
            for period in TokyoWave12TimetablePeriod.allCases {
                let headway = try XCTUnwrap(TokyoWave12TimetableSpec.wholeSeconds(minutes: line.headwayMinutes[period]), line.lineID)
                XCTAssertEqual(3_600 % headway, 0, line.lineID)
                let streams: [[TokyoWave12ServicePattern]] = line.topology == "loop"
                    ? TokyoWave12LoopDirection.allCases.map { direction in trunk.filter { $0.direction == direction } }
                    : [trunk]
                for stream in streams {
                    XCTAssertEqual(stream.reduce(0) { $0 + $1.trainsPerHour(in: period) }, 3_600 / headway, "\(line.lineID)|\(period.rawValue)")
                }
            }
        }
    }

    // MARK: - Trains in service

    func testTrainsInServiceAreWholeNumbersRoundedUp() {
        XCTAssertEqual(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripMinutes: 60, headwayMinutes: 2.5, minTurnaroundSeconds: 0), 24)
        XCTAssertEqual(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripMinutes: 224, headwayMinutes: 3, minTurnaroundSeconds: 300), 78)
        XCTAssertEqual(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripMinutes: 64, headwayMinutes: 3, minTurnaroundSeconds: 180), 24)
        XCTAssertEqual(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripSeconds: 1, headwaySeconds: 3_600, turnaroundSeconds: 0), 1)
        XCTAssertEqual(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripSeconds: 3_600, headwaySeconds: 3_600, turnaroundSeconds: 0), 1)
        XCTAssertEqual(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripSeconds: 3_601, headwaySeconds: 3_600, turnaroundSeconds: 0), 2)
        XCTAssertNil(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripMinutes: 60, headwayMinutes: 2.501, minTurnaroundSeconds: 0))
        XCTAssertNil(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripMinutes: 60, headwayMinutes: .nan, minTurnaroundSeconds: 0))
        XCTAssertNil(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripMinutes: 60, headwayMinutes: 0, minTurnaroundSeconds: 0))
        XCTAssertNil(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripMinutes: 0, headwayMinutes: 5, minTurnaroundSeconds: 0))
        XCTAssertNil(TokyoWave12TimetableSpec.requiredActiveConsists(roundTripMinutes: 60, headwayMinutes: 5, minTurnaroundSeconds: -1))
        XCTAssertEqual(TokyoWave12TimetableSpec.wholeSeconds(minutes: 2.5), 150)
        XCTAssertNil(TokyoWave12TimetableSpec.wholeSeconds(minutes: -2.5))
        var peak = 0
        for line in TokyoWave12TimetableSpec.lines {
            for pattern in line.patterns {
                for period in TokyoWave12TimetablePeriod.allCases {
                    guard let service = pattern.service(in: period) else { continue }
                    let name = "\(pattern.id)|\(period.rawValue)"
                    let cycle = pattern.roundTripMinutes * 60 + 2 * (pattern.minTurnaroundSeconds ?? 0)
                    XCTAssertEqual(TokyoWave12TimetableSpec.requiredActiveConsists(of: pattern, in: period), service.activeConsists, name)
                    // Rounded up: one train fewer could not keep the headway.
                    XCTAssertGreaterThanOrEqual(service.activeConsists * service.headwaySeconds, cycle, name)
                    XCTAssertLessThan((service.activeConsists - 1) * service.headwaySeconds, cycle, name)
                    if period == .peak { peak += service.activeConsists }
                }
                if pattern.direction == nil {
                    XCTAssertGreaterThanOrEqual(pattern.minTurnaroundSeconds ?? 0, TokyoWave12TimetableSpec.minimumTurnaroundSeconds, pattern.id)
                }
            }
        }
        XCTAssertEqual(peak, 392)
    }

    // MARK: - Haneda and the Shinkansen

    func testTheAirportLinesThroughTrains() throws {
        let airport = TokyoWave12TimetableSpec.airport
        XCTAssertEqual(airport.airportKey, TokyoWave12Haneda.airportKey)
        XCTAssertEqual(airport.lineID, TokyoWave12Haneda.line)
        XCTAssertEqual(airport.hub, TokyoWave12Haneda.hub)
        XCTAssertEqual(airport.terminals, [TokyoWave12Haneda.terminal3, TokyoWave12Haneda.terminal1And2])
        XCTAssertEqual(airport.junction, TokyoWave12WiringSpec.keikyuAirport.joins)
        let id = try XCTUnwrap(airport.throughPatterns.first)
        let through = try XCTUnwrap(TokyoWave12TimetableSpec.pattern(id: id))
        XCTAssertEqual(through.kind, .airportThrough)
        let route = try XCTUnwrap(TokyoWave12TimetableChecker().route(of: through))
        XCTAssertTrue(TokyoWave12ThroughRun.wave12.contains { $0.node == route.first && $0.hub == airport.throughFromHub })
        XCTAssertTrue(route.contains(airport.junction))
        XCTAssertEqual(route.last, TokyoWave12Haneda.terminal1And2)
        for window in airport.peakWindows {
            let trains = TokyoWave12TimetableSpec.servicePatterns(forLineID: airport.lineID)
                .filter { $0.stops.contains(TokyoWave12Haneda.terminal1And2) }
                .reduce(0) { $0 + $1.trainsPerHour(in: window.period) }
            XCTAssertGreaterThanOrEqual(trains, window.minTrainsPerHour, window.id)
            XCTAssertLessThan(window.fromMinute, window.toMinute, window.id)
        }
        XCTAssertEqual(Set(airport.peakWindows.map(\.direction)), Set(TokyoWave12AirportDirection.allCases))
    }

    func testTheShinkansenTurnsWithinTheCleaningBufferAndRunsWest() throws {
        let link = TokyoWave12TimetableSpec.shinkansen
        XCTAssertEqual(link.cleaningTurnaroundSeconds, 720)
        let tokyo = try XCTUnwrap(link.hubs.first { $0.hub == "tokyo" })
        let shinagawa = try XCTUnwrap(link.hubs.first { $0.hub == "shinagawa" })
        XCTAssertEqual(tokyo.role, .terminal)
        XCTAssertNil(tokyo.minDwellSeconds)
        XCTAssertEqual(shinagawa.role, .through)
        XCTAssertEqual(shinagawa.minDwellSeconds, 60)
        for hub in link.hubs {
            XCTAssertGreaterThanOrEqual(hub.minTurnaroundSeconds, link.cleaningTurnaroundSeconds, hub.hub)
            XCTAssertGreaterThanOrEqual(hub.minTurnaroundSeconds, TokyoWave12TimetableSpec.minimumTurnaroundSeconds, hub.hub)
            XCTAssertEqual(TokyoWave12Interchange.wave12.first { $0.id == hub.hub }?.jaName, hub.jaName, hub.hub)
        }
        let portal = try XCTUnwrap(BorderPortalCatalog.portal(id: link.portal))
        XCTAssertTrue(portal.connects(.jpTokyo, .jpNagoya))
        XCTAssertTrue(portal.systemIDs.contains(link.system))
        XCTAssertEqual(portal.region(across: link.region), link.westboundRegion)
        XCTAssertEqual(link.westboundCalls, ["tokyo", "shinagawa"])
        XCTAssertEqual(TokyoWave12TimetableSpec.shinkansenPlatformsNeeded(atHub: "tokyo", period: .peak), 3)
        XCTAssertEqual(TokyoWave12TimetableSpec.shinkansenPlatformsNeeded(atHub: "shinagawa", period: .peak), 1)
        XCTAssertNil(TokyoWave12TimetableSpec.shinkansenPlatformsNeeded(atHub: "shibuya", period: .peak))
        let headways = TokyoWave12TimetableSpec.tokaidoPortalHeadways()
        XCTAssertEqual(headways.map(\.period), ServicePeriod.allCases)
        XCTAssertEqual(headways.map(\.outboundHeadwaySeconds), [300, 360, 300, 1_200])
        XCTAssertEqual(headways.map(\.inboundHeadwaySeconds), headways.map(\.outboundHeadwaySeconds))
        XCTAssertNotNil(
            RegionStatisticalSnapshot.PortalFlow(portalID: link.portal, outboundPassengers: 0, inboundPassengers: 0, headways: headways)
        )
    }

    // MARK: - Walks

    func testWalksAreTheSameBothWays() {
        for walk in TokyoWave12TimetableSpec.transfers {
            let a = walk.lines[0]
            let b = walk.lines[1]
            XCTAssertEqual(TokyoWave12TimetableSpec.transferWalkSeconds(atHub: walk.hub, fromLine: a, toLine: b), walk.seconds)
            XCTAssertEqual(TokyoWave12TimetableSpec.transferWalkSeconds(atHub: walk.hub, fromLine: b, toLine: a), walk.seconds)
            XCTAssertTrue(TokyoWave12TimetableChecker.walkSeconds.contains(walk.seconds), "\(walk.hub)|\(a)~\(b)")
        }
        XCTAssertNil(TokyoWave12TimetableSpec.transferWalkSeconds(atHub: "tokyo", fromLine: "jreast:JY", toLine: "jreast:JY"))
        XCTAssertNil(TokyoWave12TimetableSpec.transferWalkSeconds(atHub: "shibuya", fromLine: "jreast:JY", toLine: "metro:G"))
        XCTAssertEqual(TokyoWave12TimetableSpec.transferWalkSeconds(atHub: "tokyo", fromLine: "tokaidoshinkansen", toLine: "jreast:JY"), 240)
        let checker = TokyoWave12TimetableChecker()
        XCTAssertEqual(checker.lines(atHub: "tokyo").count, 7)
        XCTAssertEqual(checker.lines(atHub: "shinagawa").count, 6)
        for hub in ["tokyo", "shinagawa"] {
            let lines = checker.lines(atHub: hub)
            XCTAssertTrue(lines.contains("tokaidoshinkansen"), hub)
            for (index, a) in lines.enumerated() {
                for b in lines[(index + 1)...] {
                    XCTAssertNotNil(TokyoWave12TimetableSpec.transferWalkSeconds(atHub: hub, fromLine: a, toLine: b), "\(hub)|\(a)~\(b)")
                }
            }
        }
        XCTAssertEqual(TokyoWave12TimetableSpec.transfers.count, 21 + 15)
    }

    // MARK: - Codable and pending

    func testTheTablesRoundTripThroughJSON() throws {
        let document = TokyoWave12TimetableSpec.document
        XCTAssertEqual(try JSONDecoder().decode(TokyoWave12TimetableDocument.self, from: JSONEncoder().encode(document)), document)
        let inner = try XCTUnwrap(TokyoWave12TimetableSpec.pattern(id: "jreast:JY|inner"))
        XCTAssertEqual(try JSONDecoder().decode(TokyoWave12ServicePattern.self, from: JSONEncoder().encode(inner)), inner)
        let local = try XCTUnwrap(TokyoWave12TimetableSpec.pattern(id: "metro:G|local"))
        XCTAssertNil(local.direction)
        XCTAssertNotNil(local.lateNight)
    }

    func testThePendingListOwesWhatNobodyHasMeasured() {
        let keys = TokyoWave12TimetableSpec.pending.map { "\($0.scope)|\($0.field)" }
        XCTAssertEqual(Set(keys).count, keys.count)
        for owed in [
            "timetable|officialStationSeconds", "jreast:JY|depotTracks", "shinkansen|portalRun", "transfers|otherHubs",
            "airport:NRT|scope", "airport:HND|tokyoMonorail", "shinkansen:tokyo|minTurnaroundSeconds",
        ] {
            XCTAssertTrue(keys.contains(owed), owed)
        }
        XCTAssertTrue(TokyoWave12TimetableSpec.pending.allSatisfy { !$0.resolveWhen.isEmpty })
    }

    // MARK: - The checker

    private static func edit(_ id: String, in checker: inout TokyoWave12TimetableChecker, _ change: (inout TokyoWave12ServicePattern) -> Void) {
        for line in checker.document.lines.indices {
            if let index = checker.document.lines[line].patterns.firstIndex(where: { $0.id == id }) {
                change(&checker.document.lines[line].patterns[index])
                return
            }
        }
        XCTFail(id)
    }

    private static func problems(_ change: (inout TokyoWave12TimetableChecker) -> Void) -> [TokyoWave12TimetableProblem] {
        var checker = TokyoWave12TimetableChecker()
        change(&checker)
        return checker.problems()
    }

    func testTheCheckerCatchesBrokenTables() {
        XCTAssertEqual(Self.problems { _ in }, [])
        let cases: [(TokyoWave12TimetableProblem, (inout TokyoWave12TimetableChecker) -> Void)] = [
            // An express that stops everywhere is not an express.
            (.stopsNotSubset("jreast:JC|specialRapid"), { checker in
                let all = TokyoWave12WiringSpec.chuoRapid.stations.map(\.code)
                Self.edit("jreast:JC|specialRapid", in: &checker) { $0.stops = all }
            }),
            (.stopsOutOfOrder("keikyu:KK|kaitoku"), { checker in
                Self.edit("keikyu:KK|kaitoku", in: &checker) { $0.stops.swapAt(1, 2) }
            }),
            (.stopsNotSubset("tokyu:TY|limitedExpress"), { checker in
                Self.edit("tokyu:TY|limitedExpress", in: &checker) { $0.stops[2] = "TY99" }
            }),
            (.turnaroundTooShort("metro:G|local"), { checker in
                Self.edit("metro:G|local", in: &checker) { $0.minTurnaroundSeconds = 119 }
            }),
            (.turnaroundTooShort("jreast:JY|inner"), { checker in
                Self.edit("jreast:JY|inner", in: &checker) { $0.minTurnaroundSeconds = 120 }
            }),
            (.consistsMismatch("jreast:JK|local|peak"), { checker in
                Self.edit("jreast:JK|local", in: &checker) { $0.peak = .init(headwaySeconds: 180, activeConsists: 77) }
            }),
            (.frequencyMismatch("keikyu:KK|offpeak"), { checker in
                Self.edit("keikyu:KK|kaitoku", in: &checker) { $0.offpeak = .init(headwaySeconds: 1_200, activeConsists: 3) }
            }),
            (.routeBroken("metro:M|branchShuttle"), { checker in
                Self.edit("metro:M|branchShuttle", in: &checker) { $0.segments[0].from = "M03" }
            }),
            (.offsetBroken("peak"), { checker in checker.document.loop.counterClockwiseOffsetSeconds.peak = 0 }),
            (.loopBroken("clockwiseOrder"), { checker in checker.document.loop.clockwiseOrder.removeLast() }),
            (.loopBroken("jaName"), { checker in checker.document.loop.clockwiseJaName = "内回り" }),
            (.depotBroken("JY09"), { checker in checker.document.loop.depotNodes[3].jaName = "駒込" }),
            (.headwayMismatch("metro:G|peak"), { checker in checker.document.lines[4].headwayMinutes.peak = 2.25 }),
            // The wiring moves and the timetable has not followed.
            (.headwayMismatch("metro:G|peak"), { checker in
                if let index = checker.wiringLines.firstIndex(where: { $0.id == "metro:G" }) { checker.wiringLines[index].peakHeadwayMinutes = 2.5 }
            }),
            (.lineMismatch("lines"), { checker in checker.document.lines.removeLast() }),
            (.airportBroken("junction"), { checker in checker.document.airport.junction = "KK10" }),
            (.airportBroken("keikyu:KK-airport|airportRapid"), { checker in
                Self.edit("keikyu:KK-airport|airportRapid", in: &checker) { $0.stops.removeAll { $0 == "KK16" } }
            }),
            (.airportBroken("morningToAirport"), { checker in checker.document.airport.peakWindows[0].minTrainsPerHour = 13 }),
            (.shinkansenBroken("tokyo"), { checker in checker.document.shinkansen.hubs[0].minTurnaroundSeconds = 600 }),
            (.portalBroken("portal-tokaido-east"), { checker in checker.portals = BorderPortalCatalog.all.filter { $0.id != "portal-tokaido-east" } }),
            (.portalBroken("portal-tokaido-central"), { checker in checker.document.shinkansen.portal = "portal-tokaido-central" }),
            (.transferBroken("tokyo|jreast:JK~jreast:JY"), { checker in
                var walk = checker.document.transfers[0]
                walk.lines.reverse()
                checker.document.transfers.append(walk)
            }),
            (.transferBroken("shinagawa|jreast:JO~tokaidoshinkansen"), { checker in checker.document.transfers.removeLast() }),
            (.transferBroken("tokyo|jreast:JY~metro:G"), { checker in checker.document.transfers[0].lines[1] = "metro:G" }),
            (.pendingBroken("jreast:JY|depotTracks"), { checker in checker.document.pendingItems.removeAll { $0.field == "depotTracks" } }),
            (.header("decision"), { checker in checker.document.decision = 1478 }),
        ]
        for (expected, change) in cases {
            let found = Self.problems(change)
            XCTAssertTrue(found.contains(expected), "\(expected) not in \(found)")
        }
    }
}
