@testable import GameCore
@testable import GamePresentation
import XCTest

/// THSR-ZUOYING-ISLANDS (decision 993, 2026-11-29): the Taiwan High Speed
/// Rail's two ends, bought, have three islands and a side platform each,
/// as the railway's own platform plans have (decision 741), and the 3D map
/// draws every one of them: before, two of Zuoying's seven tracks had no
/// platform drawn, the loops between them having bowed to 2.5 m apart.
@MainActor
final class ThsrEndPlatformsTests: XCTestCase {
    func testEndsHaveThreeIslandsEach() throws {
        let session = try ThsrSaleTests.game(at: 25.047882, 121.517219)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == ThsrSaleTests.id })
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let line = try XCTUnwrap(world.lines.max { $0.stops.count < $1.stops.count })
        let snapshot = world.railwaySnapshot()
        var checked: Set<String> = []
        for stop in line.stops {
            let station = try XCTUnwrap(world.station(id: stop))
            guard ["南港", "左營"].contains(station.name) else { continue }
            checked.insert(station.name)
            XCTAssertEqual(world.network.platforms(of: stop).count, 7, station.name)
            let frame = Map3DScene.frame(world: world, focus: (x: Double(station.location.x), y: Double(station.location.y)))
            var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot)
            // Each island is laid as two halves, one from each of its tracks.
            let widths: [(island: Bool, width: Float)]
            if station.name == "左營" {
                widths = builder.state.platforms.laidPlatforms.filter { $0.station == stop }.map { ($0.island, $0.width) }
            } else {
                // Nangang is under the ground, laid by its own rule.
                widths = Map3DUndergroundStations.lay(snapshot, point: builder.point).filter { $0.station == stop }.map { ($0.island, $0.width) }
            }
            XCTAssertEqual(widths.count, 7, "\(station.name): every track's platform drawn")
            XCTAssertEqual(widths.filter(\.island).count, 6, "\(station.name): three islands")
            XCTAssertEqual(widths.filter { !$0.island }.count, 1, "\(station.name): one side platform")
            // An island 6 m wide at least, as the real ones (6.6 to 8.2 m).
            for half in widths where half.island {
                XCTAssertGreaterThanOrEqual(half.width, 3, "\(station.name): an island's half \(half.width) m")
            }
            for side in widths where !side.island {
                XCTAssertGreaterThanOrEqual(side.width, Map3DScene.Builder.narrowestPlatform, station.name)
            }
        }
        XCTAssertEqual(checked, ["南港", "左營"])
    }
}
