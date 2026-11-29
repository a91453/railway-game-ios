@testable import GameCore
@testable import GamePresentation
import XCTest

/// TRACK-GRADE-CAP (decision 1045, later; height and placement audit item
/// 8, 2026-11-29): a bought real line's track keeps to its grade on every
/// edge, as GameCore measures it (``TrackGeometry/steepestGrade``), not
/// only along the path the heights are planned on: the main line and its
/// second track to the line's ``RealBranchLine/rulingGrade``, a depot's wye
/// and lead to ``RealLineDepotLayout/grade``. Before, the second track on
/// the inside of a bend and a cubic cut across the drawing's corners were
/// shorter than the path and climbed 1 to 5 ‰ steeper (Sanying at Guohua
/// and Longpu, Wenhu at Huzhou and Wanfang Hospital, the Taoyuan Airport
/// MRT past the sports university and Dayuan, the Sanyo Shinkansen out of
/// Hakata, the East Rail's Lok Ma Chau spur), and a depot's lead past the
/// line's end rounded to 30.3 ‰ (Hashimoto, Neihu, Muzha, Nangang,
/// Kumamoto, Kanding).
@MainActor
final class RealLineGradeCapTests: XCTestCase {
    /// An edge steeper than its limit.
    struct Steep: CustomStringConvertible {
        let line: String
        let piece: Int
        let edge: Int
        let grade: Double
        let limit: Double
        var description: String {
            "\(line) piece \(piece) edge \(edge): \((grade * 10_000).rounded() / 10) ‰ over \((limit * 10_000).rounded() / 10) ‰"
        }
    }

    /// Buys `ids` in turn (each must be bought), and returns every edge of
    /// each offer steeper than its limit.
    func steepEdges(_ session: GameSession, buying ids: [String]) -> [Steep] {
        var steep: [Steep] = []
        for id in ids {
            guard let line = session.buyableRealLines.first(where: { $0.id == id }) else {
                XCTFail("\(id) is not for sale")
                continue
            }
            let offer = session.realLineOffer(for: line)
            guard let acquisition = offer.acquisition else {
                XCTFail("\(id): \(offer.problem ?? "no offer")")
                continue
            }
            steep += Self.steepEdges(of: acquisition, line: line)
            XCTAssertTrue(session.acquireRealLine(offer), "\(id) is bought")
        }
        return steep
    }

    /// The edges of `acquisition` steeper than their limit: the depots'
    /// (every piece from the first of a depot's on, laid last) than
    /// ``RealLineDepotLayout/grade``, the rest than the line's grade.
    static func steepEdges(of acquisition: RealLineAcquisition, line: RealBranchLine) -> [Steep] {
        let pieces = acquisition.pieces
        let depots = [acquisition.depot].compactMap { $0 } + (acquisition.moreDepots ?? [])
        let firstDepotPiece = depots.map { depot -> Int in
            let first = depot.platforms.map(\.piece).min() ?? pieces.count
            // A depot beside the line: its wye's two arms before it.
            let wye = first >= 2 && pieces[first - 1].end == RealLineAcquisition.NodeAt(piece: first - 2, node: 1)
            return wye ? first - 2 : first
        }.min() ?? pieces.count
        var steep: [Steep] = []
        for (number, piece) in pieces.enumerated() {
            let limit = number >= firstDepotPiece ? RealLineDepotLayout.grade : line.rulingGrade
            for index in piece.curves.indices {
                guard let geometry = TrackGeometry(from: piece.nodes[index], to: piece.nodes[index + 1], curve: piece.curves[index]) else { continue }
                let grade = geometry.steepestGrade
                guard grade.run > 0 else { continue }
                let slope = abs(Double(grade.rise) / Double(grade.run))
                if slope > limit + 1e-9 {
                    steep.append(Steep(line: line.id, piece: number, edge: index, grade: slope, limit: limit))
                }
            }
        }
        return steep
    }

    /// Taiwan's: Sanying, Wenhu, the Taoyuan Airport MRT and both Danhai
    /// lines (the Blue Coast Line already kept to its grade, and still
    /// does; Kanding's depot lead past the Green Mountain Line's end).
    func testTaiwanLinesKeepToTheirGrade() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        let steep = steepEdges(session, buying: ["ntdlrt:V", "ntdlrt:VB", "sanying:LB", "trtc:BR", "tymc:A"])
        XCTAssertEqual(steep.map(\.description), [])
    }

    /// Fukuoka's map: the Nanakuma Line (Hashimoto's depot lead), both
    /// halves of the Kyushu Shinkansen (Kumamoto's depots) and the Sanyo
    /// Shinkansen, sharing Hakata with it.
    func testFukuokaLinesKeepToTheirGrade() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: Money(1_000_000_000_000))
        let steep = steepEdges(session, buying: ["fksubway:N", "kyushushinkansen:KS", "kyushushinkansen:KS2", "sanyoshinkansen:SY"])
        XCTAssertEqual(steep.map(\.description), [])
    }

    /// Hong Kong's: the Airport Express (it already kept to its grade,
    /// and still does) and the East Rail's Lok Ma Chau spur.
    func testHongKongLinesKeepToTheirGrade() throws {
        let session = try TimetableCheckupAllBoughtTests.hongKong(rules: .realistic)
        let steep = steepEdges(session, buying: ["hkmtr:AEL", "hkmtr:EAL_LMC"])
        XCTAssertEqual(steep.map(\.description), [])
    }

    /// The depot's lead climbs no steeper than its grade, a unit less for
    /// the rounding of the heights at either end.
    func testADepotLeadsClimbKeepsAUnitForRounding() {
        let grade = RealLineDepotLayout.grade
        let fifteen = 15 * RealLineAcquisition.metre
        XCTAssertEqual(RealLineDepotLayout.climb(over: fifteen), grade * fifteen - 1)
        XCTAssertEqual(RealLineDepotLayout.climb(over: 0), 0)
        XCTAssertLessThanOrEqual((RealLineDepotLayout.climb(over: fifteen) + 1) / fifteen, grade)
    }

    /// An edge of a plan shorter than the path between its nodes is
    /// steeper than the path: the stretch under it is laid gentler by as
    /// much, a unit more for the rounding.
    func testAnEdgeShorterThanThePathIsLaidGentler() {
        let metre = RealLineAcquisition.metre
        // The path zigzags 3 m either way every 10 m; the plan's one edge
        // runs straight across, some 4 % shorter.
        let path = WorldPath((0...11).map { WorldVector(x: Double($0) * 10 * metre, y: Double($0 % 2) * 3 * metre) })
        // Level at the start, the ground far above: the track climbs at
        // the grade all the way.
        func rise(_ gentler: [(range: ClosedRange<Double>, share: Double)]) -> TrackRise? {
            TrackRise(
                path: path, ground: { _ in 100 * metre }, water: { _ in false }, levels: [TrackRise.Level(0...0, at: 0)], grade: 0.025, gentler: gentler
            )
        }
        func plan(_ rise: TrackRise) -> RealWorldDemo.TrackPlan {
            RealWorldDemo.TrackPlan(path, forced: [0, path.length], avoiding: [], rise: rise, tolerance: .infinity, longestEdge: .infinity, heightFit: .infinity)
        }
        guard let steepRise = rise([]) else { return XCTFail("no rise") }
        let steepPlan = plan(steepRise)
        XCTAssertEqual(steepPlan.curves.count, 1)
        let steep = RealLineAcquisition.steeperThan(0.025, steepPlan)
        XCTAssertEqual(steep.count, 1)
        guard let stretch = steep.first else { return }
        XCTAssertLessThan(stretch.share, 1)
        guard let gentle = rise([stretch]) else { return XCTFail("no gentler rise") }
        XCTAssertEqual(RealLineAcquisition.steeperThan(0.025, plan(gentle)).map(\.share), [])
    }
}
