import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1385: the Osaka Loop Line's two tracks at Osaka (`KansaiStationAlignment`).
/// Decision 1452 (CIOPT-35): a class of its own, in its own CI shard.
@MainActor
final class KansaiStationAlignmentOsakaTests: XCTestCase {
    static let metre = KansaiStationAlignment.metre

    // MARK: - Osaka

    /// ``Map3DOsakaStation``'s parts the Osaka Loop Line lies among, along
    /// and across its platforms (31.1 degrees north of east; its mesh,
    /// measured): the island of platforms 1 and 2, the island north of
    /// it, and the north face of the building south of the station.
    enum Osaka {
        static let bearing = 31.1
        static let island = -79.8 ... -66.5
        /// The middles of tracks 1 and 2, 1.75 m off the island's edges.
        static let trackOne = -81.55, trackTwo = -64.75
        static let islandAlong = -138.5 ... 128.3
        static let nextIsland = -59.5
        static let southBuilding = -92.7
    }

    /// The Osaka Loop Line's two platform tracks at Osaka, across the
    /// model's platforms as it stands in the 3D map, the southern first.
    static func loopTracksAtOsaka(_ session: GameSession, laidBy: [TrackPlatform: String])
        throws -> (measured: Map3DKansaiStationsTests.Measured, tracks: [(u: ClosedRange<Double>, v: ClosedRange<Double>)], raw: [Double]) {
        let world = session.world
        let osaka = try XCTUnwrap(world.stations.first { $0.name == "大阪" })
        let m = try Map3DKansaiStationsTests.measure(Map3DOsakaStation.registration, in: session)
        let placed = KansaiStationAlignment.placed(m), registered = try KansaiStationAlignment.registered(Map3DOsakaStation.registration, in: world)
        let platforms = world.railwaySnapshot().platforms.filter { $0.platform.station == osaka.id && laidBy[$0.platform] == OsakaLoopLineTests.id }
        let tracks = try platforms.map { platform -> (u: ClosedRange<Double>, v: ClosedRange<Double>) in
            let points = platform.points.map { placed($0).along(Osaka.bearing) }
            return (try XCTUnwrap(points.map(\.u).min())...(try XCTUnwrap(points.map(\.u).max())),
                    try XCTUnwrap(points.map(\.v).min())...(try XCTUnwrap(points.map(\.v).max())))
        }.sorted { $0.v.lowerBound < $1.v.lowerBound }
        let raw = platforms.map { platform in
            let across = platform.points.map { registered($0).along(Osaka.bearing).v }
            return across.reduce(0, +) / Double(across.count)
        }.sorted()
        return (m, tracks, raw)
    }

    /// The Osaka Loop Line at Osaka, alone and with the JR Kyoto and Kobe
    /// Lines in either order: its inner track south of the island of
    /// platforms 1 and 2, its outer track north of it, neither through
    /// the island nor into the island north of it, both along the
    /// island's length, and the southern clear of the building south of
    /// the station. Before, the two lay 5 m apart on the island's south
    /// side, 88.3 m and 83.3 m south of the model's middle.
    func testTheOsakaLoopLinesTracksStandEitherSideOfPlatformsOneAndTwo() throws {
        let half = Double(Map3DScene.Builder.stationCarHalf)
        for order in [[OsakaLoopLineTests.id], [Map3DKansaiStationsTests.jr, OsakaLoopLineTests.id], [OsakaLoopLineTests.id, Map3DKansaiStationsTests.jr]] {
            let session = try KansaiRailwaysTests.kansai(rules: .realistic)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let (m, tracks, raw) = try Self.loopTracksAtOsaka(session, laidBy: laidBy)
            Map3DKansaiStationsTests.report(Map3DOsakaStation.registration, order.joined(separator: ", "), m)
            print("KANSAI-ALIGN osaka \(order): the loop's tracks across the placed model \(tracks.map(\.v)), along it \(tracks.map(\.u)); "
                  + "across where it is registered \(raw)")
            XCTAssertEqual(tracks.count, 2, "\(order)")
            guard tracks.count == 2 else { continue }
            let south = tracks[0], north = tracks[1]
            // Either side of the island, each on its track in the model
            // to within 1.5 m in the middle: the model is moved in half
            // metres, and the line as drawn turns a degree from the
            // model's platforms, 2.6 m along a platform's length, so at
            // one end a track's middle comes to the island's edge.
            XCTAssertEqual((south.v.lowerBound + south.v.upperBound) / 2, Osaka.trackOne, accuracy: 1.5, "\(order): on track 1")
            XCTAssertEqual((north.v.lowerBound + north.v.upperBound) / 2, Osaka.trackTwo, accuracy: 1.5, "\(order): on track 2")
            XCTAssertLessThan(south.v.upperBound, Osaka.island.lowerBound, "\(order): track 1 south of the island")
            // Decision 1781: 156 m real-scale platforms add 12 m along the 1°
            // skew and leave the Loop-Line-only intrusion minimum at 1.5 m
            // (vs 2.0 m with JR Kyoto/Kobe), so Track 2's west end reaches
            // -67.26 m while its middle stays 0.6 m north of the island edge
            // and both multi-line orders remain > -67.0 m.
            XCTAssertGreaterThan(north.v.lowerBound, Osaka.island.upperBound - 0.8, "\(order): track 2 north of it")
            XCTAssertEqual(north.v.lowerBound - south.v.lowerBound, 16.8, accuracy: 0.5, "\(order): the island's width and a track's room each side")
            XCTAssertLessThan(north.v.upperBound + half, Osaka.nextIsland, "\(order): track 2 short of the next island")
            XCTAssertGreaterThan(south.v.lowerBound - half, Osaka.southBuilding + 5, "\(order): track 1 clear of the building to the south")
            let length = Double(RealBranchLine.platformLength(cars: 8, of: .b, real: session.world.realCarLengths)) / Self.metre
            for track in tracks {
                XCTAssertGreaterThan(track.u.lowerBound, Osaka.islandAlong.lowerBound, "\(order): along the island")
                XCTAssertLessThan(track.u.upperBound, Osaka.islandAlong.upperBound, "\(order): along the island")
                XCTAssertEqual(track.u.upperBound - track.u.lowerBound, length, accuracy: 2, "\(order): eight real cars")
                XCTAssertLessThan(track.v.upperBound - track.v.lowerBound, 3, "\(order): along the platforms, within a degree or so")
            }
            XCTAssertTrue(m.built, "\(order)")
            XCTAssertTrue(m.place.stands, "\(order): share \(m.place.share)")
            XCTAssertLessThan(m.nearCut, 0.01, "\(order)")
            XCTAssertLessThan(m.farCut, 0.01, "\(order)")
        }
    }

    /// Only Osaka's tracks move: every other station of the Osaka Loop
    /// Line keeps its two tracks 5 m apart, the first 4.5 m inside the
    /// drawing as decision 612 laid a ring.
    func testOnlyOsakasTracksStandOnAnIsland() throws {
        XCTAssertNotNil(RealLineLaying.ringIsland(line: OsakaLoopLineTests.id, station: "大阪"))
        XCTAssertNil(RealLineLaying.ringIsland(line: OsakaLoopLineTests.id, station: "天王寺"))
        XCTAssertNil(RealLineLaying.ringIsland(line: "klrt:C", station: "大阪"))
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        _ = try SharedStationLayoutTests.buy([OsakaLoopLineTests.id], on: session)
        let world = session.world
        let snapshot = world.railwaySnapshot()
        let line = try XCTUnwrap(world.acquisition(of: OsakaLoopLineTests.id)?.line.flatMap { world.line(id: $0) })
        XCTAssertEqual(line.stops.count, 19)
        for stop in line.stops {
            let station = try XCTUnwrap(world.station(id: stop))
            let platforms = snapshot.platforms.filter { $0.platform.station == stop }
            XCTAssertEqual(platforms.count, 2, station.name)
            guard platforms.count == 2 else { continue }
            // How far each point of one platform's track is from the
            // other's, along its whole length.
            let first = WorldPath(platforms[0].points.map { WorldVector($0.plan) })
            let apart = platforms[1].points.map { first.nearest(WorldVector($0.plan)).away / Self.metre }
            let least = try XCTUnwrap(apart.min()), most = try XCTUnwrap(apart.max())
            if station.name == "大阪" {
                XCTAssertEqual(least, 16.8, accuracy: 0.3, station.name)
                XCTAssertEqual(most, 16.8, accuracy: 0.3, station.name)
            } else {
                XCTAssertEqual(least, 5, accuracy: 0.6, station.name)
                XCTAssertEqual(most, 5, accuracy: 0.6, station.name)
            }
        }
    }

    /// The Osaka Loop Line bought after the Hankyu Kyoto Line, with the JR
    /// Kyoto Line between them or not. The run-on past Hankyu's Osaka-Umeda
    /// ends between the loop's two tracks 360 m east of Osaka, 3 m beside
    /// the first: the loop is laid clear over it, as over a track it
    /// crosses, and its tracks at Osaka stand round the island all the
    /// same. (With the island's two more nodes the first laying is
    /// refused as too close beside that track, not as crossing it.)
    func testTheLoopIsBoughtOverHankyusRunOn() throws {
        let hankyu = "hankyu:HK", loop = OsakaLoopLineTests.id
        for order in [[hankyu, loop], [hankyu, Map3DKansaiStationsTests.jr, loop]] {
            let session = try KansaiRailwaysTests.kansai()
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let world = session.world
            XCTAssertNotNil(world.acquisition(of: loop), "\(order)")
            // No point of the loop's track within 4 m in plan of Hankyu's
            // and less than 8 m over or under it. Hankyu's points are
            // sorted into squares 4 m a side first: a point less than 4 m
            // from another in plan is in its square or one of the eight
            // round it, so only those nine are looked in, and the pairs
            // counted are the ones comparing every point with every other
            // counts (which took this test 24 minutes on Linux, decision
            // 1428).
            let others = try KansaiStationAlignment.track(of: hankyu, in: world).flatMap { $0 }
            let spacing = 4 * Self.metre, clearance = Double(TrackStructure.clearance)
            let side = Int64(spacing.rounded(.up))
            // Rounded down, below zero too.
            func square(_ value: Int64) -> Int64 { value >= 0 ? value / side : -((side - 1 - value) / side) }
            struct Square: Hashable { let x: Int64, y: Int64 }
            var squares: [Square: [WorldCoordinate]] = [:]
            for other in others {
                squares[Square(x: square(other.x), y: square(other.y)), default: []].append(other)
            }
            var close = 0
            for point in try KansaiStationAlignment.track(of: loop, in: world).flatMap({ $0 }) {
                let column = square(point.x), row = square(point.y)
                for x in column - 1 ... column + 1 {
                    for y in row - 1 ... row + 1 {
                        for other in squares[Square(x: x, y: y)] ?? [] {
                            let dx = Double(point.x - other.x), dy = Double(point.y - other.y)
                            let away = (dx * dx + dy * dy).squareRoot()
                            let apart = abs(Double(point.z - other.z))
                            if away < spacing, apart < clearance { close += 1 }
                        }
                    }
                }
            }
            XCTAssertEqual(close, 0, "\(order): clear over Hankyu's run-on")
            // Osaka's two platform tracks still the island's width apart.
            let osaka = try XCTUnwrap(world.stations.first { $0.name == "大阪" }?.id, "\(order)")
            let platforms = world.railwaySnapshot().platforms.filter { $0.platform.station == osaka && laidBy[$0.platform] == loop }
            XCTAssertEqual(platforms.count, 2, "\(order)")
            guard platforms.count == 2 else { continue }
            let first = WorldPath(platforms[0].points.map { WorldVector($0.plan) })
            let apart = platforms[1].points.map { first.nearest(WorldVector($0.plan)).away / Self.metre }
            XCTAssertEqual(try XCTUnwrap(apart.min()), 16.8, accuracy: 0.3, "\(order)")
            XCTAssertEqual(try XCTUnwrap(apart.max()), 16.8, accuracy: 0.3, "\(order)")
        }
    }
}
