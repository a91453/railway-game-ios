@testable import GameCore
@testable import GamePresentation
import XCTest

/// TEMPORARY survey (THSR-TAICHUNG): every THSR station's drawn platforms
/// and how near each comes to any track's middle.
@MainActor
final class ThsrPlatformSurveyTests: XCTestCase {
    func testSurvey() throws {
        guard ProcessInfo.processInfo.environment["THSR_SURVEY"] != nil else { throw XCTSkip("on request") }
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
        for stop in line.stops {
            let station = try XCTUnwrap(world.station(id: stop))
            let frame = Map3DScene.frame(world: world, focus: (x: Double(station.location.x), y: Double(station.location.y)))
            var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot)
            let offsets = LoopsStraightBesidePlatformsTests.offsets(of: stop, in: world)
            let structures = Set(snapshot.platforms.filter { $0.platform.station == stop }.map { "\($0.structure)" })
            print("SURVEY \(station.name) tracks \(offsets.count) \(structures.sorted()) offsets \(offsets.map { (($0.middle * 10).rounded() / 10, ($0.spread * 10).rounded() / 10) })")
            let all = snapshot.platforms.filter { $0.platform.station == stop }.map(\.platform)
            func which(_ p: TrackPlatform) -> String { all.firstIndex(of: p).map { "\((offsets[$0].middle * 10).rounded() / 10)" } ?? "?" }
            print("SURVEY   prefs \(line.routePreferences.filter { $0.platform.station == stop }.map { "\($0.from)>\($0.to) \(which($0.platform)) alt \($0.alternates.map(which))" }) patterns \(line.patterns.map { $0.routePreferences.filter { $0.platform.station == stop }.map { which($0.platform) } })")
            let tracks = builder.state.track.trackLines.map(\.points)
            let laid = builder.state.platforms.laidPlatforms.filter { $0.station == stop } + builder.state.underground.laidUnderground.filter { $0.station == stop }
            for platform in laid {
                guard let path = Map3DStreetLife.Path(platform.line) else { continue }
                var nearest = Float.infinity, own = Float.infinity, where_: Float = 0
                var d: Float = 0
                while d <= path.length {
                    let at = path.at(d)
                    for shift in [platform.offset - platform.width / 2, platform.offset, platform.offset + platform.width / 2] {
                        let p = at.point + at.right * shift
                        for track in tracks {
                            for (a, b) in zip(track, track.dropFirst()) where abs((a.y + b.y) / 2 - p.y) < 3 {
                                let dx = b.x - a.x, dz = b.z - a.z, l = dx * dx + dz * dz
                                let t = l > 0 ? min(1, max(0, ((p.x - a.x) * dx + (p.z - a.z) * dz) / l)) : 0
                                let distance = hypot(p.x - (a.x + t * dx), p.z - (a.z + t * dz))
                                if distance < nearest { nearest = distance; where_ = d }
                            }
                        }
                    }
                    own = min(own, abs(platform.offset) - platform.width / 2)
                    d += 4
                }
                print("SURVEY   \(platform.structure) island \(platform.island) offset \(platform.offset) width \(platform.width) length \(path.length) nearestTrack \(nearest) at \(where_) ownEdge \(own)")
            }
        }
    }
}
