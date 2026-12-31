import GameCore
@testable import GamePresentation
import XCTest

final class QuadFleetDepotTests: XCTestCase {
    private typealias Face = QuadPlatformLengthSpec
    private typealias Lead = QuadDepotLeadCheck
    private typealias Track = QuadTrackLaying.Track
    private typealias Fleet = QuadFleetDispatcher
    private typealias Ledger = QuadDepotInventoryLedger

    private let metre = WorldCoordinate.unitsPerMetre
    private let day = GameTime.secondsPerDay
    private let eight = QuadFormation(type: .b, cars: 8)
    private let twelve = QuadFormation(type: .b, cars: 12)
    private let east = QuadDepotBerth(depotID: "east", trackID: "1")
    private let west = QuadDepotBerth(depotID: "west", trackID: "1")
    private let spare = QuadDepotBerth(depotID: "east", trackID: "2")
    private let local = Track(lane: .local, up: true)
    private let express = Track(lane: .express, up: true)

    func testTwelveCarPitchEndsAndToleranceInBothModes() throws {
        let old = RealBranchLine.platformLength(cars: 12, of: .b, real: false)
        XCTAssertEqual(old, 208 * metre)
        XCTAssertEqual(RealBranchLine.platformLength(cars: 12, of: .b, real: true), 234 * metre)
        let face = Face(usableLength: old, maxCars: 12)
        let standard = try XCTUnwrap(face.lengths(for: twelve, realCarLengths: false))
        XCTAssertEqual(standard.centreSpan, 176 * metre)
        XCTAssertEqual(standard.operatingLength, old)
        XCTAssertEqual(standard.designLength(), 240 * metre)

        let real = try XCTUnwrap(face.lengths(for: twelve, realCarLengths: true))
        XCTAssertEqual(real.centreSpan, 429 * metre / 2)
        XCTAssertGreaterThan(real.centreSpan, old)
        XCTAssertEqual(real.operatingLength, real.centreSpan + 22 * metre)
        XCTAssertEqual(real.designLength(), 240 * metre)
        XCTAssertEqual(real.designLength(existing: 251 * metre), 251 * metre)
        XCTAssertFalse(face.accepts(twelve, realCarLengths: true))

        // The nominal floor must not hide a larger actual envelope.
        let a = QuadFormation(type: .a, cars: 12)
        let exact = Face(usableLength: 266 * metre, maxCars: 12)
        XCTAssertTrue(exact.accepts(a, realCarLengths: true))
        XCTAssertFalse(Face(usableLength: 266 * metre - 1, maxCars: 12).accepts(a, realCarLengths: true))
        let tight = Face(usableLength: 240 * metre, maxCars: 12, stoppingTolerance: 6 * metre)
        XCTAssertTrue(tight.accepts(twelve, realCarLengths: false))
        XCTAssertFalse(tight.accepts(twelve, realCarLengths: true))
    }

    func testNominalDesignAndTsukamotoOperatingLimitAreIndependent() throws {
        for real in [false, true] {
            for (cars, metres) in [(8, 160), (12, 240), (15, 300)] {
                let train = QuadFormation(type: .b, cars: cars)
                let face = Face(usableLength: Int64(metres) * metre, maxCars: cars)
                let lengths = try XCTUnwrap(face.lengths(for: train, realCarLengths: real))
                XCTAssertEqual(lengths.nominalBody, Int64(metres) * metre)
                XCTAssertTrue(face.accepts(train, realCarLengths: real))
                XCTAssertFalse(Face(usableLength: face.usableLength - 1, maxCars: cars).accepts(train, realCarLengths: real))
            }
            let tsukamoto = Face(usableLength: 300 * metre, maxCars: 8)
            XCTAssertTrue(tsukamoto.accepts(eight, realCarLengths: real))
            XCTAssertFalse(tsukamoto.accepts(twelve, realCarLengths: real))
            XCTAssertFalse(Face(usableLength: 300 * metre, maxCars: 0).accepts(eight, realCarLengths: real))
            for cars in [0, 17, Int.max] {
                XCTAssertNil(tsukamoto.lengths(for: .init(type: nil, cars: cars), realCarLengths: real))
            }
        }
    }

    private func lead(
        to track: Track, foot: Double, side: Lead.Side = .left, corridor: String? = nil,
        section: QuadCrossSection = .of(.through, express: .outer)
    ) -> Lead {
        Lead(section: section, side: side, footOffset: foot * Double(metre), target: track, verifiedCrossingCorridorID: corridor)
    }

    func testFootBeyondWholeSectionOnEitherSide() {
        let reverse = Track(lane: .express, up: false)
        let section = QuadCrossSection.of(.twinIslands, express: .outer)
        XCTAssertEqual(Lead.proposedFoot(in: section, side: .left), -86 * Double(metre))
        XCTAssertEqual(Lead.proposedFoot(in: section, side: .right), 81 * Double(metre))
        XCTAssertEqual(lead(to: express, foot: -10).rejection(for: express), .footInsideClearance)
        XCTAssertEqual(lead(to: reverse, foot: 5, side: .right).rejection(for: reverse), .footInsideClearance)
        XCTAssertEqual(lead(to: express, foot: -15, section: section).rejection(for: express), .footInsideClearance)
        XCTAssertEqual(lead(to: express, foot: 90).rejection(for: express), .footInsideClearance)
        XCTAssertNil(lead(to: express, foot: -20, section: section).rejection(for: express))
        XCTAssertNil(lead(to: reverse, foot: 15, side: .right, section: section).rejection(for: reverse))
    }

    func testCrossingDependsOnPhysicalTrackOrderAndTarget() {
        XCTAssertEqual(lead(to: local, foot: -20).rejection(for: local), .missingCrossingCorridor)
        XCTAssertEqual(lead(to: local, foot: -20, corridor: " ").rejection(for: local), .missingCrossingCorridor)
        XCTAssertNil(lead(to: local, foot: -20, corridor: "bridge").rejection(for: local))
        XCTAssertEqual(lead(to: local, foot: -20, corridor: "bridge").rejection(for: express), .unreachableTrack)
        XCTAssertNil(lead(to: local, foot: -20, section: .of(.through, express: .inner)).rejection(for: local))
        XCTAssertEqual(lead(to: local, foot: -20, section: .init(tracks: [])).rejection(for: local), .invalidSection)
    }

    private func run(from: Int = 0, to: Int = 2, lane: RunLane? = .local, passes: [Int] = []) -> LineRun {
        let times = (0...(abs(to - from) - passes.count)).map {
            LineRunTime(arrival: Int64($0) * 120, departure: Int64($0) * 120 + 30)
        }
        return LineRun(from: from, to: to, times: times, passes: passes, lane: lane)
    }

    private var faces: [Int: Face] {
        let face = Face(usableLength: 240 * metre, maxCars: 12)
        return [0: face, 1: face, 2: face]
    }

    private func candidate(
        _ id: Int, _ formation: QuadFormation, _ source: Fleet.Source = .platform,
        from: Int = 0, next: Int = 1, track: Track? = nil, ready: Int64 = 0
    ) -> Fleet.Candidate {
        .init(id: TrainID(rawValue: id), formation: formation, source: source,
              leg: .init(from: from, next: next, track: track ?? local), readyAt: ready)
    }

    func testFirstActualLegDirectionFormationAndAvailabilityPrecedeID() {
        let fleet = Fleet(realCarLengths: true, exits: [:])
        let fast = run(lane: .express, passes: [1])
        let wrong = [
            candidate(1, twelve, next: 2),
            candidate(2, twelve, next: 2, track: .init(lane: .express, up: false)),
            candidate(3, twelve, track: express),
            candidate(4, eight, next: 2, track: express),
            candidate(5, twelve, next: 2, track: express, ready: 31),
            candidate(6, twelve, from: 1, next: 2, track: express)
        ]
        let pool = wrong + [candidate(20, twelve, next: 2, track: express), candidate(12, twelve, next: 2, track: express)]
        var stops = faces
        stops[1] = nil
        for order in [pool, Array(pool.reversed())] {
            XCTAssertEqual(fleet.select(for: fast, at: 30, faces: stops, allowed: [twelve], among: order), .selected(TrainID(rawValue: 12)))
        }
        XCTAssertEqual(fleet.select(for: fast, at: 30, faces: stops, allowed: [twelve], among: wrong), .shortage)
        XCTAssertEqual(fleet.select(for: run(), at: 30, faces: stops, allowed: [twelve], among: [candidate(1, twelve)]), .shortage)
        XCTAssertEqual(fleet.select(for: run(lane: nil), at: 30, faces: faces, allowed: [twelve], among: [candidate(1, twelve)]), .shortage)
    }

    func testTwoDepotsUnreachableOrShortLeadCannotSupplyRun() {
        let blocked = Fleet.Exit(lead: lead(to: local, foot: -20), usableLength: 300 * metre)
        let clear = lead(to: local, foot: -20, corridor: "flyover")
        let trains = [candidate(1, twelve, .depot(east)), candidate(2, twelve, .depot(west))]
        func select(_ exits: [QuadDepotBerth: Fleet.Exit]) -> Fleet.Selection {
            Fleet(realCarLengths: true, exits: exits).select(for: run(), at: 0, faces: faces, allowed: [twelve], among: trains)
        }
        XCTAssertEqual(select([:]), .noReachableLead)
        XCTAssertEqual(select([east: blocked]), .noReachableLead)
        XCTAssertEqual(select([east: blocked, west: .init(lead: clear, usableLength: 208 * metre)]), .noReachableLead)
        XCTAssertEqual(select([east: blocked, west: .init(lead: clear, usableLength: 240 * metre)]), .selected(TrainID(rawValue: 2)))
    }

    func testTurnbackRechecksOutgoingLegAndEveryFace() {
        let fleet = Fleet(realCarLengths: true, exits: [:])
        let back = run(from: 2, to: 0)
        let reversed = Track(lane: .local, up: false)
        let source = Fleet.Source.turnback(arrived: run())
        let trains = [
            candidate(1, eight, source, from: 2),
            candidate(2, twelve, source, from: 2, track: reversed),
            candidate(3, eight, .turnback(arrived: run(to: 1)), from: 2, track: reversed),
            candidate(4, eight, source, from: 2, track: reversed)
        ]
        var returning = faces
        returning[1] = Face(usableLength: 300 * metre, maxCars: 8)
        XCTAssertEqual(fleet.select(for: back, at: 400, faces: returning, allowed: [eight, twelve], among: trains), .selected(TrainID(rawValue: 4)))
        XCTAssertEqual(fleet.select(for: back, at: 400, faces: returning, allowed: [twelve], among: trains), .shortage)
    }

    private let first = TrainID(rawValue: 1)
    private let second = TrainID(rawValue: 2)
    private var longSet: Ledger.Stock { .init(berth: east, formation: twelve) }
    private var shortSet: Ledger.Stock { .init(berth: spare, formation: eight) }
    private var away: Ledger.Stock { .init(berth: west, formation: twelve) }
    private var ledger: Ledger {
        Ledger(berths: [east, west, spare], opening: [first: longSet, second: shortSet])
    }

    func testTwoDaysCarryActualStockAcrossMidnightAndBalanceEveryRow() throws {
        let moves: [Ledger.Move] = [
            .init(train: first, from: longSet, to: west, departure: day - 300, ready: day + 300, kind: .service),
            .init(train: first, from: away, to: east, departure: day + 300, ready: day + 600, kind: .transfer),
            .init(train: second, from: shortSet, to: west, departure: day + 900, ready: day + 1200, kind: .transfer),
            .init(train: second, from: .init(berth: west, formation: eight), to: spare,
                  departure: day + 1500, ready: day + 1800, kind: .service)
        ]
        let audit = ledger.audit(Array(moves.reversed()))
        XCTAssertEqual(audit.issues, [])
        XCTAssertEqual(audit.days.count, 2)
        let today = try XCTUnwrap(audit.days.first)
        let tomorrow = try XCTUnwrap(audit.days.last)
        XCTAssertEqual(today.awayAtMidnight, [first])
        XCTAssertEqual(tomorrow.awayAtMidnight, [])
        XCTAssertEqual(today.balances[longSet], .init(opening: 1, departures: 1))
        XCTAssertEqual(today.balances[shortSet], .init(opening: 1, closing: 1))
        XCTAssertEqual(tomorrow.balances[longSet], .init(transfersIn: 1, closing: 1))
        XCTAssertEqual(tomorrow.balances[away], .init(arrivals: 1, transfersOut: 1))
        XCTAssertEqual(tomorrow.balances[.init(berth: west, formation: eight)], .init(transfersIn: 1, departures: 1))
        XCTAssertEqual(tomorrow.balances[shortSet], .init(opening: 1, arrivals: 1, transfersOut: 1, closing: 1))
        for stock in Set(today.balances.keys).union(tomorrow.balances.keys) {
            XCTAssertEqual(today.balances[stock]?.closing ?? 0, tomorrow.balances[stock]?.opening ?? 0)
        }
        for record in audit.days { XCTAssertTrue(record.balances.values.allSatisfy(\.isBalanced)) }
    }

    func testMidnightReadyBelongsToNextDayAndEndOfWindowIsExclusive() throws {
        let audit = ledger.audit([
            .init(train: first, from: longSet, to: west, departure: day - 60, ready: day, kind: .transfer),
            .init(train: first, from: away, to: east, departure: day, ready: 2 * day, kind: .service)
        ])
        XCTAssertEqual(audit.days.map(\.awayAtMidnight), [[first], [first]])
        let tomorrow = try XCTUnwrap(audit.days.last)
        XCTAssertEqual(tomorrow.balances[away], .init(transfersIn: 1, departures: 1))
        XCTAssertEqual(audit.issues, [.notReturned(first), .drift(longSet, by: -1)])
    }

    func testShortageNeverCreditsPhantomArrivalsOrCancelsAnotherRun() {
        let audit = ledger.audit([
            .init(train: first, from: longSet, to: east, departure: 10, ready: 60, kind: .service),
            .init(train: first, from: longSet, to: west, departure: 20, ready: 30, kind: .service),
            .init(train: first, from: away, to: east, departure: 40, ready: 50, kind: .transfer),
            .init(train: second, from: longSet, to: west, departure: 70, ready: 80, kind: .service)
        ])
        XCTAssertEqual(audit.issues, [
            .shortage(first, longSet, second: 20),
            .shortage(first, away, second: 40),
            .shortage(second, longSet, second: 70)
        ])
        XCTAssertNil(audit.days.first?.balances[away])
        XCTAssertEqual(audit.days.first?.balances[longSet], .init(opening: 1, arrivals: 1, departures: 1, closing: 1))
    }

    func testDifferentFormationsCompeteForOneTrackEvenWhenBothReturn() {
        let other = Ledger.Stock(berth: spare, formation: twelve)
        let audit = ledger.audit([
            .init(train: first, from: longSet, to: spare, departure: 100, ready: 200, kind: .transfer),
            .init(train: first, from: other, to: east, departure: 300, ready: 400, kind: .transfer)
        ])
        XCTAssertEqual(audit.issues, [.noSpace(spare, second: 200)])
        let missing = Ledger(berths: [east], opening: [first: longSet, second: shortSet])
        XCTAssertEqual(missing.audit([]).issues, [.noSpace(spare, second: 0)])
    }

    func testUnchangedTotalCannotHideStockDriftOrWrongFormation() {
        let wrong = Ledger.Stock(berth: east, formation: eight)
        let audit = ledger.audit([
            .init(train: first, from: wrong, to: west, departure: 5, ready: 9, kind: .service),
            .init(train: first, from: longSet, to: west, departure: 10, ready: 50, kind: .transfer)
        ])
        XCTAssertEqual(audit.issues, [.shortage(first, wrong, second: 5), .drift(longSet, by: -1), .drift(away, by: 1)])
    }

    func testInvalidOpeningAndTimeRangeCannotProduceCleanAudit() {
        let invalid = Ledger.Stock(berth: east, formation: .init(type: .b, cars: 0))
        let bad = Ledger(berths: [east], opening: [first: invalid])
        XCTAssertEqual(bad.audit([]).issues, [.invalidOpening(first)])
        let audit = ledger.audit([
            .init(train: first, from: longSet, to: west, departure: 100, ready: 99, kind: .service),
            .init(train: first, from: longSet, to: west, departure: 2 * day, ready: 2 * day + 60, kind: .transfer)
        ])
        XCTAssertEqual(audit.issues, [.invalidMove(first, second: 100), .invalidMove(first, second: 2 * day)])
    }

    func testPositioningHasExactlyOneOwnerPerOccurrence() {
        let a = Ledger.Positioning(layoutVersion: "v1", stopIDs: ["A", "B"], runID: "p", day: 1)
        let b = Ledger.Positioning(layoutVersion: "v1", stopIDs: ["A", "B"], runID: "p", day: 2)
        let wrongStops = Ledger.Positioning(layoutVersion: "v1", stopIDs: ["B", "A"], runID: "p", day: 2)
        let wrongVersion = Ledger.Positioning(layoutVersion: "v2", stopIDs: ["A", "B"], runID: "p", day: 1)
        XCTAssertEqual(Ledger.positioningIssues(before: [a, b], retained: [b], takenOverByDepot: ["east": [a]]), [])
        XCTAssertEqual(Ledger.positioningIssues(before: [a, b], retained: [a], takenOverByDepot: ["east": [a]]),
                       [.missing(b), .duplicate(a)])
        XCTAssertEqual(Ledger.positioningIssues(before: [a], retained: [], takenOverByDepot: ["east": [a], "west": [a]]),
                       [.duplicate(a)])
        XCTAssertEqual(Ledger.positioningIssues(before: [a, b], retained: [wrongStops], takenOverByDepot: ["east": [wrongVersion]]),
                       [.missing(a), .missing(b), .unexpected(wrongStops), .unexpected(wrongVersion)])
    }
}
