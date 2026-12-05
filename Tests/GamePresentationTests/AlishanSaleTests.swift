import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// ZIGZAG-REVERSE (decision 1149): the Alishan Forest Railway, Chiayi to
/// Alishan, on sale and laid with its three zigzags, its trains turning
/// back at them.
@MainActor
final class AlishanSaleTests: XCTestCase {
    static let id = "afr:AFR_ALISHAN"
    static let zigzags = ["第一分道", "第二分道", "神木"]

    /// A game round the line, with the real ground and the money for it.
    static func game(rules: NewGameRules = .realistic) throws -> GameSession {
        try RealLineAcquisitionTests.game(round: id, balance: Money(1_000_000_000_000), side: 1 << 22, heights: true, rules: rules)
    }

    /// Bought: its eighteen stations, mountain track all the way, each
    /// zigzag's station at the end of a track no train runs on past.
    func testTheLineIsBoughtWithItsZigzags() throws {
        let session = try Self.game()
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "\(Self.id) on sale")
        XCTAssertEqual(line.stops.first, "嘉義")
        XCTAssertEqual(line.stops.last, "阿里山")
        let offer = session.realLineOffer(for: line)
        let acquisition = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        XCTAssertTrue(acquisition.pieces.allSatisfy { $0.mountain == true }, "mountain track all the way")
        XCTAssertTrue(session.acquireRealLine(offer), offer.problem ?? session.message?.text ?? "")

        let world = session.world
        let bought = try XCTUnwrap(world.acquisition(of: Self.id))
        let built = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
        let names = built.stops.compactMap { world.station(id: $0)?.name }
        XCTAssertEqual(names.count, 18)
        XCTAssertEqual(Set([names.first, names.last]), ["嘉義", "阿里山"])
        XCTAssertEqual(built.runs.count, 26)
        let track = Set(try XCTUnwrap(bought.track))
        let edges = world.network.edges.filter { track.contains($0.id) }
        XCTAssertTrue(edges.allSatisfy(\.mountain))
        XCTAssertEqual(Set(edges.map(\.gauge)), [.forest])

        // Each zigzag's train turns back there, up the line and down it.
        let journey = try XCTUnwrap(world.lineJourney(built.id))
        let turned = Set(journey.intermediateTurnbacks.compactMap { world.station(id: built.stops[journey.legs[$0].from])?.name })
        XCTAssertEqual(journey.intermediateTurnbacks.count, 2 * Self.zigzags.count, "up and down")
        XCTAssertEqual(turned, Set(Self.zigzags))

        // Decision 1153: Dijiu Fendao and Dier Fendao are signal stations,
        // closed to passengers; Shenmu and the rest are not.
        let signals = world.stations.filter(\.isSignal)
        XCTAssertEqual(Set(signals.map(\.name)), ["第一分道", "第二分道"])
        XCTAssertTrue(signals.allSatisfy { $0.operationMode == .closed && built.stops.contains($0.id) })
        XCTAssertEqual(world.stations.filter { $0.operationMode == .closed }.count, 2)
    }

    /// Laid within its own ruling grade, 66 in 1000, on every edge, and
    /// no platform floating or cut into by the ground: the whole placement
    /// audit's R4, R1 and R2 (`Map3DPlacementAuditTests`), which counted
    /// 194 edges at 66.1–66.7‰ and 屏遮那's platform, its upper end in a
    /// tunnel, when the line came on sale (decision 1149's later note).
    func testTheLineHoldsThePlacementAudit() throws {
        try Self.holdsThePlacementAudit(try Self.game())
    }

    /// The same on the whole-Taiwan map, the game players buy it in and
    /// the one the whole placement audit lays it on: its ground is read
    /// at other points than a game round the line's, and ten edges of its
    /// last leg, 神木 to 阿里山, stood at 66.1–67.1‰ there after the game
    /// round the line had none (run 47474848444, `R4 taiwan 12 > 2`;
    /// ``RealLineLaying/zigzagSlack``).
    func testTheLineHoldsThePlacementAuditOnTheWholeTaiwanMap() throws {
        try Self.holdsThePlacementAudit(try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic))
    }

    static func holdsThePlacementAudit(_ session: GameSession, file: StaticString = #filePath, line at: UInt = #line) throws {
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, file: file, line: at)
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "", file: file, line: at)
        let world = session.world
        let snapshot = world.railwaySnapshot()
        let steep = Map3DPlacementAuditTests.overGrade(world: world, snapshot: snapshot, grades: [Self.id: line.rulingGrade])
        XCTAssertEqual(steep, [], "edges steeper than the line's ruling grade", file: file, line: at)
        let bought = try XCTUnwrap(world.acquisition(of: Self.id), file: file, line: at)
        let built = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line, file: file, line: at)), file: file, line: at)
        let platformed = Set(snapshot.platforms.filter { $0.structure == .surface }.map(\.platform.station))
        var faults: [String] = []
        for id in built.stops where platformed.contains(id) {
            let station = try XCTUnwrap(world.station(id: id), file: file, line: at)
            let found = Map3DPlacementAuditTests.platforms(of: id, at: station.point, world: world, session: session, snapshot: snapshot)
            if found.floating { faults.append("\(station.name) R1") }
            if found.buried { faults.append("\(station.name) R2") }
        }
        XCTAssertEqual(faults, [], "platforms floating (R1) or cut into (R2)", file: file, line: at)
    }

    /// A whole day: every run sent, none in a deadlock.
    func testTheLineRunsItsDay() throws {
        let session = try Self.game()
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let built = try XCTUnwrap(session.world.line(id: try XCTUnwrap(session.world.acquisition(of: Self.id)?.line)))
        var played = session.world
        var stuck = 0
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            if !played.deadlockedTrains().isEmpty { stuck += 1 }
        }
        XCTAssertEqual(stuck, 0, "minutes of the day with a deadlock")
        let after = try XCTUnwrap(played.line(id: built.id))
        XCTAssertEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, built.runs.count, "every run of the day sent")
    }
}
