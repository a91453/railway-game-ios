import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1448: the Hohi Line bridges Route 57 and the Kumamoto City
/// Tram in it east of Shin-Suizenji. Bought before the tram on Fukuoka's
/// map on the real ground, the line lay on the ground across the street
/// (its real bridge is two OpenStreetMap ways, each too short to bound the
/// track), and the tram was refused: 「這段軌道會與另一段軌道交叉，但兩者的
/// 高度差不到 8 公尺」. Now the Hohi Line is held over the street in either
/// order, and both are bought with the tram 8 m and more under it.
@MainActor
final class KumamotoTramCrossingTests: XCTestCase {
    static let hohi = "jrkyushu:HH"
    static let tram = [KumamotoTramTests.a, KumamotoTramTests.b]

    /// The Hohi Line first, then the tram (the order the every-line
    /// census of decision 1445 bought them in).
    func testTramAfterTheHohiLine() throws {
        try check(first: [Self.hohi], then: Self.tram)
    }

    /// The tram first, then the Hohi Line, as before.
    func testHohiLineAfterTheTram() throws {
        try check(first: Self.tram, then: [Self.hohi])
    }

    /// The Hohi Line first on flat ground (decision 198), where every
    /// track starts at 0 m.
    func testTramAfterTheHohiLineOnFlatGround() throws {
        try check(first: [Self.hohi], then: Self.tram, flat: true)
    }

    private func check(first: [String], then: [String], flat: Bool = false) throws {
        let session = try RealLineDualGroundTests.game(.fukuoka, flat: flat, everything: true)
        try TimetableCheckupAllBoughtTests.buyAsSold(first, in: session)
        let before = Set(session.world.network.edges.map(\.id))
        try TimetableCheckupAllBoughtTests.buyAsSold(then, in: session)
        for id in first + then {
            XCTAssertNotNil(session.world.acquisition(of: id), "\(id) bought")
        }
        // Where the Hohi Line's track crosses the tram's, the Hohi Line's
        // is the higher, 8 m and more over the tram's.
        let network = session.world.network
        func segment(_ edge: TrackEdge) -> (a: WorldCoordinate, b: WorldCoordinate)? {
            guard let from = network.node(edge.from), let to = network.node(edge.to) else { return nil }
            return (from.position, to.position)
        }
        let old = network.edges.filter { before.contains($0.id) }.compactMap(segment)
        let new = network.edges.filter { !before.contains($0.id) }.compactMap(segment)
        let (hohi, tram) = first == [Self.hohi] ? (old, new) : (new, old)
        var crossings: [(hohi: Double, tram: Double)] = []
        for h in hohi {
            for t in tram {
                if let heights = Self.heights(where: h, crosses: t) { crossings.append(heights) }
            }
        }
        XCTAssertFalse(crossings.isEmpty, "the Hohi Line crosses the tram")
        let metre = Double(WorldCoordinate.unitsPerMetre)
        for crossing in crossings {
            XCTAssertGreaterThanOrEqual(
                crossing.hohi - crossing.tram, Double(TrackStructure.clearance),
                "Hohi Line at \(crossing.hohi / metre) m, tram at \(crossing.tram / metre) m"
            )
        }
    }

    /// The heights of the straight segments `a` and `b` where they cross
    /// on the plan; `nil` where they do not.
    private static func heights(
        where a: (a: WorldCoordinate, b: WorldCoordinate), crosses b: (a: WorldCoordinate, b: WorldCoordinate)
    ) -> (hohi: Double, tram: Double)? {
        let (px, py) = (Double(a.a.x), Double(a.a.y)), (dx, dy) = (Double(a.b.x - a.a.x), Double(a.b.y - a.a.y))
        let (qx, qy) = (Double(b.a.x), Double(b.a.y)), (ex, ey) = (Double(b.b.x - b.a.x), Double(b.b.y - b.a.y))
        let det = dx * ey - dy * ex
        guard det != 0 else { return nil }
        let t = ((qx - px) * ey - (qy - py) * ex) / det
        let s = ((qx - px) * dy - (qy - py) * dx) / det
        guard (0...1).contains(t), (0...1).contains(s) else { return nil }
        return (Double(a.a.z) + t * Double(a.b.z - a.a.z), Double(b.a.z) + s * Double(b.b.z - b.a.z))
    }
}
