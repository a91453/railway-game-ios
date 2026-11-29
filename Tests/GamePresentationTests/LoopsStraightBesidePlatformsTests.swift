@testable import GameCore
@testable import GamePresentation
import XCTest

/// KYUSHU-LOOPS-STRAIGHT (decision 993 §11, 2026-11-29): a high-speed
/// line's loops run straight beside the platform, as the real ones do.
/// Their first node clear of the platform once stood on the ramp, and the
/// loop left it along the ramp's slant: the Kyushu Shinkansen's bowed out
/// 2 to 3.9 m (Shin-Tosu's 11 m loops 14.9 m out at the middle), the
/// Taiwan High Speed Rail's Zuoying 13.5 m (§10).
@MainActor
final class LoopsStraightBesidePlatformsTests: XCTestCase {
    /// Each platform of `stop`: its track's distance from the track of the
    /// platform nearest the station, in metres, at the platform's middle
    /// (positive on its right going along it, the world's y growing south), and how much it
    /// strays along the platform (largest less smallest).
    static func offsets(of stop: StationID, in world: GameWorld) -> [(middle: Double, spread: Double)] {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let platforms = world.railwaySnapshot().platforms.filter { $0.platform.station == stop }
        guard let station = world.station(id: stop), !platforms.isEmpty else { return [] }
        func xy(_ point: WorldCoordinate) -> (x: Double, y: Double) { (Double(point.x), Double(point.y)) }
        let centre = (x: Double(station.location.x), y: Double(station.location.y))
        func away(_ platform: RailwaySnapshot.Platform) -> Double {
            let middle = xy(platform.points[platform.points.count / 2])
            return hypot(middle.x - centre.x, middle.y - centre.y)
        }
        let reference = platforms.min { away($0) < away($1) }!.points.map(xy)
        func signed(_ point: (x: Double, y: Double)) -> Double {
            var best = Double.infinity, side = 0.0
            for (a, b) in zip(reference, reference.dropFirst()) {
                let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
                let t = length > 0 ? min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / length)) : 0
                let distance = hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy))
                if distance < best {
                    best = distance
                    side = dx * (point.y - a.y) - dy * (point.x - a.x) >= 0 ? 1 : -1
                }
            }
            return best * side / metre
        }
        return platforms.map { platform in
            let points = platform.points.map(xy)
            var samples: [(x: Double, y: Double)] = []
            for (a, b) in zip(points, points.dropFirst()) {
                for step in 0..<10 {
                    let t = Double(step) / 10
                    samples.append((a.x + t * (b.x - a.x), a.y + t * (b.y - a.y)))
                }
            }
            samples.append(points.last!)
            let along = samples.map(signed)
            return (along[along.count / 2], along.max()! - along.min()!)
        }
        .sorted { $0.middle < $1.middle }
    }

    /// Hakata to Kumamoto and on to Shin-Minamata, bought together: every
    /// loop within 0.5 m of straight beside its platform, but
    /// Chikugo-Funagoya's, which leaves the second track (1.3 m, 3.9 m
    /// before) and Shin-Minamata's (0.6 m, 2.2 m before).
    /// KUMAMOTO-LOOPS-STRAIGHT (decision 993 §12): Kumamoto's too (0.06 m,
    /// 1.5 to 3.4 m before), its depot moved 54.5 m on along the line.
    func testTheKyushuShinkansensLoopsRunStraight() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.contains { $0.id == KyushuShinkansenSouthTests.id } })
        XCTAssertTrue(session.acquireRealLines(session.realLineBundleOffer(for: listing.bundle)), session.message?.text ?? "")
        let world = session.world
        let most: [String: Double] = ["筑後船小屋": 1.5, "新水俁": 0.8]
        var checked: Set<String> = []
        for id in [KyushuShinkansenTests.id, KyushuShinkansenSouthTests.id] {
            let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
            for stop in line.stops {
                let name = try XCTUnwrap(world.station(id: stop)?.name)
                // Kumamoto's tracks of the line south lie apart, beside
                // the other's (decision 1030), not along its track.
                let offsets = Self.offsets(of: stop, in: world).filter { abs($0.middle) < 25 }
                for offset in offsets {
                    XCTAssertLessThanOrEqual(offset.spread, most[name] ?? 0.5, "\(name): the track \(offset.middle) m out strays \(offset.spread) m")
                }
                if offsets.count > 2 { checked.insert(name) }
            }
        }
        XCTAssertEqual(checked, ["博多", "新鳥栖", "筑後船小屋", "熊本", "新水俁"])
    }

    /// KUMAMOTO-LOOPS-STRAIGHT (decision 993 §12): Hakata to Kumamoto
    /// bought after the Relay Kamome and the Nishi-Kyushu Shinkansen, the
    /// order Kumamoto's longer loops were refused in (the second loop out
    /// ended within a metre of the line's end, and two nodes stood at one
    /// place), and alone: bought either way, its three loops there within
    /// 0.5 m of straight beside their platforms.
    func testKumamotosLoopsRunStraightBoughtAfterTheRelayKamome() throws {
        for order in [[RelayKamomeTests.id, NishiKyushuShinkansenTests.id, KyushuShinkansenTests.id], [KyushuShinkansenTests.id]] {
            let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
            _ = try SharedStationLayoutTests.buy(order, on: session)
            let world = session.world
            let kumamoto = try XCTUnwrap(world.stations.first { $0.name == "熊本" }?.id)
            let offsets = Self.offsets(of: kumamoto, in: world)
            XCTAssertEqual(offsets.count, 4, "\(order): its four tracks")
            for offset in offsets {
                XCTAssertLessThanOrEqual(offset.spread, 0.5, "\(order): the track \(offset.middle) m out strays \(offset.spread) m")
            }
        }
    }
}
