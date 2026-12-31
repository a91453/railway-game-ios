@testable import GameCore
@testable import GamePresentation
import XCTest

/// THSR-TAICHUNG (decision 1060, 2026-11-30): the Taiwan High Speed Rail's
/// Taichung, bought, has six tracks and two islands, the two tracks in the
/// middle with no platform, as the real station (the railway's own plan,
/// decision 741's table; the author's 0.6.0 (155) recording showed two
/// side platforms, the station laid as the line's stations of four tracks
/// are), and the 3D map draws both islands.
@MainActor
final class ThsrTaichungPlatformsTests: XCTestCase {
    func testTaichungHasTwoIslandsAndSixTracks() throws {
        let session = try ThsrSaleTests.game(at: 25.047882, 121.517219)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == ThsrSaleTests.id })
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let line = try XCTUnwrap(world.lines.max { $0.stops.count < $1.stops.count })
        let stop = try XCTUnwrap(line.stops.first { world.station(id: $0)?.name == "台中" })
        XCTAssertNotNil(world.station(id: stop))
        XCTAssertEqual(world.network.platforms(of: stop).count, 6)
        // The two main tracks 5 m apart, a loop 6 m outside each and a
        // second an island's width (11 m) beyond it, each straight beside
        // its platform.
        let offsets = LoopsStraightBesidePlatformsTests.offsets(of: stop, in: world)
        for offset in offsets {
            XCTAssertLessThanOrEqual(offset.spread, 0.5, "the track \(offset.middle) m out strays \(offset.spread) m")
        }
        let out = offsets.map(\.middle).sorted()
        let nearest = try XCTUnwrap(out.min { abs($0) < abs($1) })
        let across = out.map { $0 - (out.first ?? 0) }
        for (laid, real) in zip(across, [0.0, 11, 17, 22, 28, 39]) {
            XCTAssertEqual(laid, real, accuracy: 0.5, "Taichung's tracks, from one side to the other: \(out), nearest \(nearest)")
        }
        // The stopping trains' platforms: the inner loops, either side of
        // the through tracks (1B and 2A).
        let named = Set(line.routePreferences.filter { $0.platform.station == stop }.map(\.platform.edge))
        XCTAssertEqual(named.count, 2)
        let snapshot = world.railwaySnapshot()
        let stopping = Map3DStoppingTracks(world: world)
        // Every station of the line: its platforms as the real one's
        // (two islands at Taichung; a side platform outside each loop at
        // the other stations of four tracks, none beside the through
        // tracks between), and none within a train's half width of any
        // track's middle (the author, 2026-11-30: at Taoyuan the trains
        // seemed to hit the platform; under the ground each track's
        // island was laid over the track beside it).
        let shared = Map3DSharedBuild()
        let samples = shared.samples(of: snapshot)
        for id in line.stops {
            let station = try XCTUnwrap(world.station(id: id))
            let frame = Map3DScene.frame(world: world, focus: (x: Double(station.location.x), y: Double(station.location.y)))
            var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
            builder.shared = shared
            // Decision 2244: the map draws the studio's platforms at Taichung;
            // these are the game's own, as without its model.
            builder.addPlatforms(snapshot, suppressed: [:])
            let buried = Map3DUndergroundStations.lay(snapshot, point: builder.point, stopping: stopping).filter { $0.station == id }
            let surface = builder.state.platforms.laidPlatforms.filter { $0.station == id }
            let all: [(line: [Map3DPoint], offset: Float, width: Float, island: Bool, edge: TrackEdgeID?)] =
                surface.map { ($0.line, $0.offset, $0.width, $0.island, $0.edge) } + buried.map { ($0.line, $0.offset, $0.width, $0.island, $0.edge) }
            let shape = all.map { "\($0.island ? "island" : "side") \($0.width)" }
            let rawTracks = samples.edges.flatMap { $0 }
                .filter { $0.end > $0.start && $0.reaches(frame.region) && $0.line.count > 1 }
                .map { $0.line.map { builder.point($0) + Map3DScene.Builder.lifted } }
                + snapshot.platforms.filter { $0.platform.station == id }.map { $0.points.map { builder.point($0) + Map3DScene.Builder.lifted } }
            let tracks: [(points: [Map3DPoint], minX: Float, maxX: Float, minZ: Float, maxZ: Float)] = rawTracks.compactMap { pts in
                guard let first = pts.first else { return nil }
                var minX = first.x, maxX = first.x, minZ = first.z, maxZ = first.z
                for p in pts {
                    minX = min(minX, p.x); maxX = max(maxX, p.x)
                    minZ = min(minZ, p.z); maxZ = max(maxZ, p.z)
                }
                return (pts, minX, maxX, minZ, maxZ)
            }
            var nearest = Float.infinity
            for platform in all {
                guard let path = Map3DStreetLife.Path(platform.line) else { continue }
                var d: Float = 0
                while d <= path.length {
                    let at = path.at(d)
                    for shift in [platform.offset - platform.width / 2, platform.offset, platform.offset + platform.width / 2] {
                        let p = at.point + at.right * shift
                        for track in tracks {
                            if p.x < track.minX - nearest || p.x > track.maxX + nearest
                                || p.z < track.minZ - nearest || p.z > track.maxZ + nearest { continue }
                            for (a, b) in zip(track.points, track.points.dropFirst()) where abs((a.y + b.y) / 2 - p.y) < 3 {
                                let dx = b.x - a.x, dz = b.z - a.z, l = dx * dx + dz * dz
                                let t = l > 0 ? min(1, max(0, ((p.x - a.x) * dx + (p.z - a.z) * dz) / l)) : 0
                                nearest = min(nearest, hypot(p.x - (a.x + t * dx), p.z - (a.z + t * dz)))
                            }
                        }
                    }
                    d += 4
                }
            }
            print("THSR-PLATFORMS \(station.name) tracks \(world.network.platforms(of: id).count) \(shape) nearest track \(nearest)")
            XCTAssertGreaterThanOrEqual(nearest, Map3DScene.Builder.highSpeedPlatformEdge - 0.03, "\(station.name): a platform \(nearest) m from a track's middle, \(shape)")
            let tracksHere = world.network.platforms(of: id).count
            if id == stop {
                // Each island is laid as two halves, one from each of its tracks.
                XCTAssertEqual(all.filter(\.island).count, 4, "two islands: \(shape)")
                XCTAssertEqual(all.filter { !$0.island }.count, 0, "no side platform: \(shape)")
                XCTAssertTrue(Set(all.compactMap(\.edge)).isSuperset(of: named), "the stopping trains' tracks beside the islands")
                for half in all { XCTAssertGreaterThanOrEqual(half.width, 3, "an island's half \(half.width) m") }
            } else if tracksHere == 4 {
                XCTAssertEqual(all.filter(\.island).count, 0, "\(station.name): \(shape)")
                XCTAssertEqual(all.filter { !$0.island && $0.width >= 3 }.count, 2, "\(station.name), a side platform outside each loop: \(shape)")
            }
        }
    }
}
