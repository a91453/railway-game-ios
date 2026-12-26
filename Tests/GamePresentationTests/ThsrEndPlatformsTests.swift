@testable import GameCore
@testable import GamePresentation
import XCTest

/// THSR-ZUOYING-ISLANDS (decision 993, 2026-11-29): the Taiwan High Speed
/// Rail's two ends, bought, have three islands and a side platform each,
/// as the railway's own platform plans have (decision 741), and the 3D map
/// draws every one of them: before, two of Zuoying's seven tracks had no
/// platform drawn, the loops between them having bowed to 2.5 m apart.
/// THSR-NANGANG-ISLANDS (§11): Nangang's three all south of the line's
/// track, as the real ones; one stood north of it before.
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
            // Decision 993 §11: every loop straight beside its platform.
            let offsets = LoopsStraightBesidePlatformsTests.offsets(of: stop, in: world)
            for offset in offsets {
                XCTAssertLessThanOrEqual(offset.spread, 0.5, "\(station.name): the track \(offset.middle) m out strays \(offset.spread) m")
            }
            if station.name == "南港" {
                // THSR-NANGANG-ISLANDS: the three islands south of the
                // line's track, 5.5, 23.5 and 41.5 m out (OpenStreetMap's
                // 5.3, 23.3 and 43.7 m), the seventh track north of it.
                // ``LoopsStraightBesidePlatformsTests/offsets(of:in:)``
                // counts its offsets positive on the right of the track
                // nearest the station, which is south going east.
                let platforms = snapshot.platforms.filter { $0.platform.station == stop }
                let reference = try XCTUnwrap(platforms.min { a, b in
                    func away(_ p: RailwaySnapshot.Platform) -> Double {
                        let middle = p.points[p.points.count / 2]
                        return hypot(Double(middle.x) - Double(station.location.x), Double(middle.y) - Double(station.location.y))
                    }
                    return away(a) < away(b)
                })
                let south: Double = (reference.points.last?.x ?? 0) > (reference.points.first?.x ?? 0) ? 1 : -1
                XCTAssertEqual(offsets.count { $0.middle * south > 3 }, 5, "the five loops south of the line's track")
                XCTAssertEqual(offsets.count { $0.middle * south < -3 }, 1, "the seventh north of it")
                let out = offsets.map { abs($0.middle) }.sorted()
                for (laid, real) in zip(out, [0.0, 5, 11, 18, 29, 36, 47]) {
                    XCTAssertEqual(laid, real, accuracy: 0.5, "Nangang's tracks")
                }
            }
            let frame = Map3DScene.frame(world: world, focus: (x: Double(station.location.x), y: Double(station.location.y)))
            var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
            _ = builder.addTrack(snapshot)
            // Decision 2235: the map draws the studio's platforms at Zuoying;
            // these are the game's own, as without its model.
            builder.addPlatforms(snapshot, suppressed: [:])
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
