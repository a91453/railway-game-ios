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
        let station = try XCTUnwrap(world.station(id: stop))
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
        let named = Set(line.routePreferences.filter { $0.platform.station == stop }.map(\.platform))
        XCTAssertEqual(named.count, 2)
        let snapshot = world.railwaySnapshot()
        let middles = Dictionary(uniqueKeysWithValues: zip(snapshot.platforms.filter { $0.platform.station == stop }.map(\.platform), offsets.map(\.middle)))
        let stopping = named.compactMap { middles[$0] }.map { $0 - (out.first ?? 0) }.sorted()
        XCTAssertEqual(stopping.count, 2)
        for (laid, real) in zip(stopping, [11.0, 28]) { XCTAssertEqual(laid, real, accuracy: 0.5, "the inner loops") }

        let frame = Map3DScene.frame(world: world, focus: (x: Double(station.location.x), y: Double(station.location.y)))
        var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        // Each island is laid as two halves, one from each of its tracks.
        let laid = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        XCTAssertEqual(laid.filter(\.island).count, 4, "two islands: \(laid.map { ($0.island, $0.width) })")
        XCTAssertEqual(laid.filter { !$0.island }.count, 0, "no side platform: \(laid.map { ($0.island, $0.width) })")
        for half in laid where half.island {
            XCTAssertGreaterThanOrEqual(half.width, 3, "an island's half \(half.width) m")
        }
    }
}
