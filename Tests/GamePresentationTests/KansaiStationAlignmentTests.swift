import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1385 (KANSAI-STATION-ALIGNMENT-PHASE2-AND-HARUKA-KYOTO): where
/// the track the game lays stands in three of Kansai's station models,
/// measured in each model's own metres (east and north of the point it is
/// registered at, and along and across its platforms):
///
/// - Kyoto: the Limited Express Haruka's bay (track 30) ends at its buffer
///   stop at the west end of platform 0, short of the building; before, the
///   track ran on 260 m east through the west tower and the hall.
/// - Osaka: the Osaka Loop Line's two tracks stand either side of the
///   island of platforms 1 and 2; before, both lay on its south side, the
///   first 4.5 m further toward the building south of the station.
/// - Shin-Osaka (decision 1415): the Shinkansen's six tracks stand in the
///   trackways of the model's three middle islands; before (decision
///   1385, measured only), across the islands 35 m north and 128 m east
///   of them. The JR Kyoto Line's platforms against its ground platforms.
@MainActor
final class KansaiStationAlignmentTests: XCTestCase {
    static let metre = RealLineAcquisition.metre

    /// Metres round a model: east and north of `centre`, and along (`u`)
    /// and across (`v`, to the left of `u`) an axis `bearing` degrees
    /// north of east.
    struct Local {
        let east: Double, north: Double

        func along(_ bearing: Double) -> (u: Double, v: Double) {
            let a = bearing * .pi / 180
            return (east * cos(a) + north * sin(a), -east * sin(a) + north * cos(a))
        }
    }

    /// World points as metres round where `landmark` is registered.
    static func registered(_ landmark: Map3DLandmarkRegistration, in world: GameWorld) throws -> (WorldCoordinate) -> Local {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = WorldVector(frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude))
        return { Local(east: (Double($0.x) - centre.x) / metre, north: (centre.y - Double($0.y)) / metre) }
    }

    /// World points as metres round where `landmark` stands in the 3D map
    /// (``Map3DScene/Builder/stationLandmarkPlace(_:snapshot:frame:)``,
    /// which may move it up to 6 m across its track).
    static func placed(_ measured: Map3DKansaiStationsTests.Measured) -> (WorldCoordinate) -> Local {
        let builder = measured.builder, centre = measured.place.centre
        return {
            let point = builder.point($0)
            return Local(east: Double(point.x - centre.x), north: Double(centre.z - point.z))
        }
    }

    /// The centre lines of the track `id` laid, each edge's points.
    static func track(of id: String, in world: GameWorld) throws -> [[WorldCoordinate]] {
        try XCTUnwrap(world.acquisition(of: id)?.track, id).compactMap { world.trackAlignment(of: $0)?.geometry.points }
    }

    /// The bearing of the line from `a` to `b`, in degrees north of east,
    /// from 0 up to 180.
    static func bearing(_ a: Local, _ b: Local) -> Double {
        let degrees = atan2(b.north - a.north, b.east - a.east) * 180 / .pi
        return degrees < 0 ? degrees + 180 : degrees >= 180 ? degrees - 180 : degrees
    }

    // MARK: - Kyoto

    /// ``Map3DKyotoStation``'s parts the Haruka's bay lies among, in its
    /// own metres (its mesh, measured): platform 0's slab from 135.7 m
    /// west of the middle, the west tower from the ground (its south wall
    /// 28.9 m north, from 162.9 m to 123.6 m west), and the west block
    /// from 245.2 m to 161.0 m west, open under 7.2 m: the recess of
    /// tracks 30 to 34.
    enum Kyoto {
        static let platformZeroWestEnd = -135.7
        static let towerSouthWall = 28.9
        static let towerWest = -162.9
        static let recess = -245.2 ... -161.0
        static let modelWest = -254.8
        /// Where the bay's buffer stop stands.
        static let buffer = (east: -138.0, north: 25.0)
    }

    /// The Haruka's track at Kyoto ends at its buffer stop, 138 m west and
    /// 25 m north of the model's middle: no track in the building (the
    /// west tower and the hall east of it), its other tracks on the south
    /// side, its platform over the whole recess of track 30.
    func testTheHarukaEndsAtItsBufferStopShortOfKyotosBuilding() throws {
        let bundle = KansaiHanwaKankuTests.bundle
        for (order, ground) in [(bundle, false), (bundle, true), ([Map3DKansaiStationsTests.jr] + bundle, false)] {
            let flat = "\(ground), \(order.count) lines"
            let session = try KansaiRailwaysTests.kansai(flat: ground, rules: .realistic)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let world = session.world
            let local = try Self.registered(Map3DKyotoStation.registration, in: world)
            let lines = try Self.track(of: "jrwest:HRK", in: world).map { $0.map(local) }
            let near = lines.flatMap { $0 }.filter { abs($0.east) < 600 && abs($0.north) < 300 }
            let north = try XCTUnwrap(near.filter { $0.east > -300 }.map(\.north).max())
            let south = try XCTUnwrap(near.filter { $0.east > -300 }.map(\.north).min())
            // The bay's own track is the northernmost; the track beside it
            // ends level with it, 6 m south.
            let end = try XCTUnwrap(near.filter { $0.north > north - 1 }.max { $0.east < $1.east })
            let furthest = try XCTUnwrap(near.map(\.east).max())
            print("KANSAI-ALIGN kyoto flat=\(flat): the bay ends \(end.east) m east, \(end.north) m north; no track past \(furthest) m east; "
                  + "within 300 m its tracks \(south)...\(north) m north")

            // The buffer stop, short of platform 0's slab.
            XCTAssertEqual(end.east, Kyoto.buffer.east, accuracy: 1.5, "flat=\(flat)")
            XCTAssertEqual(end.north, Kyoto.buffer.north, accuracy: 1, "flat=\(flat)")
            XCTAssertLessThan(furthest, Kyoto.platformZeroWestEnd - 1, "flat=\(flat): short of platform 0")
            // Before: on 260 m east, through the tower and the hall.
            XCTAssertFalse(near.contains { $0.east > -120 && $0.north > 25 }, "flat=\(flat): no track in the building")
            XCTAssertFalse(near.contains { $0.east > -120 }, "flat=\(flat): no track past the buffer")
            XCTAssertGreaterThan(south, 0, "flat=\(flat): nor south of the model's middle, where the JR Kyoto Line's are")
            // A car's half width clear of the tower's south wall, and no
            // track north of the bay's own.
            XCTAssertLessThan(north + Double(Map3DScene.Builder.stationCarHalf), Kyoto.towerSouthWall, "flat=\(flat)")

            // The platforms: each ends a platform's margin short of the
            // buffer and lies over the whole recess; the bay's own, the
            // northernmost, beside the building.
            let tracks = try XCTUnwrap(session.railways?.metroRuns["jrwest:HRK"]?.tracks["京都"])
            let platforms = world.railwaySnapshot().platforms.filter { laidBy[$0.platform] == "jrwest:HRK" }.map { $0.points.map(local) }
                .filter { $0.contains { abs($0.east) < 600 && abs($0.north) < 300 } }
            XCTAssertEqual(tracks, 2, "the bay and one track beside it")
            XCTAssertEqual(platforms.count, tracks, "flat=\(flat): a platform for each track its timetable stands a train on")
            let length = Double(Int64(6 + 1) * Train.carLength) / Self.metre
            for platform in platforms {
                let east = try XCTUnwrap(platform.map(\.east).max()), west = try XCTUnwrap(platform.map(\.east).min())
                let across = try XCTUnwrap(platform.map(\.north).max())
                print("KANSAI-ALIGN kyoto flat=\(flat): platform \(west)...\(east) m east, \(across) m north, middle \((west + east) / 2), "
                      + "\(max(0, Kyoto.modelWest - west)) m of it past the model's west end")
                XCTAssertEqual(end.east - east, Double(RealWorldDemo.platformMargin) / Self.metre, accuracy: 1.5, "flat=\(flat)")
                XCTAssertEqual(east - west, length, accuracy: 1.5, "flat=\(flat): six cars and one more")
                XCTAssertGreaterThan(east, Kyoto.recess.upperBound, "flat=\(flat): to the recess's east end")
                XCTAssertLessThan(west, Kyoto.recess.lowerBound, "flat=\(flat): and its west end")
                // Before, its middle 254.6 m west, half of it past the
                // model's west end; now a tenth.
                XCTAssertEqual((west + east) / 2, -210, accuracy: 3, "flat=\(flat)")
                XCTAssertLessThan(Kyoto.modelWest - west, length / 5, "flat=\(flat)")
                XCTAssertLessThanOrEqual(across, end.north + 0.5, "flat=\(flat): the other track on the south side")
            }
        }
    }

    /// Kyoto Station still stands over the Haruka's bay, bought with the
    /// JR Kyoto Line or without it: what the bay and its platforms need
    /// of the model is cut clear, and little of it.
    func testKyotoStandsOverTheHarukasBay() throws {
        for order in [KansaiHanwaKankuTests.bundle, [Map3DKansaiStationsTests.jr] + KansaiHanwaKankuTests.bundle] {
            let session = try KansaiRailwaysTests.kansai(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(order, on: session)
            let m = try Map3DKansaiStationsTests.measure(Map3DKyotoStation.registration, in: session)
            Map3DKansaiStationsTests.report(Map3DKyotoStation.registration, order.joined(separator: ", "), m)
            XCTAssertTrue(m.built, "\(order)")
            XCTAssertTrue(m.place.stands, "\(order): share \(m.place.share)")
            XCTAssertLessThan(m.nearCut, 0.01, "\(order)")
            XCTAssertLessThan(m.farCut, 0.01, "\(order)")
        }
    }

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
        let placed = Self.placed(m), registered = try Self.registered(Map3DOsakaStation.registration, in: world)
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
            XCTAssertGreaterThan(north.v.lowerBound, Osaka.island.upperBound - 0.5, "\(order): track 2 north of it")
            XCTAssertEqual(north.v.lowerBound - south.v.lowerBound, 16.8, accuracy: 0.5, "\(order): the island's width and a track's room each side")
            XCTAssertLessThan(north.v.upperBound + half, Osaka.nextIsland, "\(order): track 2 short of the next island")
            XCTAssertGreaterThan(south.v.lowerBound - half, Osaka.southBuilding + 5, "\(order): track 1 clear of the building to the south")
            let length = Double(Int64(8 + 1) * Train.carLength) / Self.metre
            for track in tracks {
                XCTAssertGreaterThan(track.u.lowerBound, Osaka.islandAlong.lowerBound, "\(order): along the island")
                XCTAssertLessThan(track.u.upperBound, Osaka.islandAlong.upperBound, "\(order): along the island")
                XCTAssertEqual(track.u.upperBound - track.u.lowerBound, length, accuracy: 2, "\(order): eight cars and one more")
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
            let others = try Self.track(of: hankyu, in: world).flatMap { $0 }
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
            for point in try Self.track(of: loop, in: world).flatMap({ $0 }) {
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

    // MARK: - Shin-Osaka

    /// ``Map3DShinOsakaStation``'s platforms (its mesh, measured, decision
    /// 1415): the Shinkansen's five islands along 21.9 degrees north of
    /// east, each island's south and north faces across them (metres north
    /// of the model's middle) as straight lines `a + b * along` over their
    /// full width, from 175 m west to 100 m east (they narrow toward their
    /// ends, so they are no nearer the tracks there); the three middle
    /// islands from 216.5 m west to 192 m east, the five across from
    /// 59.9 m south to 25.2 m north; the JR lines' on the ground 78.5
    /// degrees north of east.
    enum ShinOsaka {
        static let shinkansenBearing = 21.9
        static let islands: [(south: (a: Double, b: Double), north: (a: Double, b: Double))] = [
            ((-59.91, -0.00457), (-52.52, -0.00442)),
            ((-41.95, -0.00464), (-30.85, -0.00386)),
            ((-22.56, -0.00362), (-11.41, -0.00464)),
            ((-1.45, -0.00004), (8.41, -0.00497)),
            ((17.29, -0.00466), (25.21, 0.00058)),
        ]
        static let fullWidth = -175.0 ... 100.0
        static let shinkansenAcross = -59.91 ... 25.21
        static let middleIslandsAlong = -216.5 ... 192.0
        /// The six tracks' trackways (decision 1415, ``RealBranchLine/platformTrack(system:network:name:)``
        /// and ``RealBranchLine/realLoops(system:network:name:end:)``):
        /// across at the model's middle, south first, each 0.0037 m
        /// further south a metre east, as the trackways run.
        static let tracks = [-44.085, -29.085, -24.085, -8.885, -3.885, 11.115]
        static let tilt = -0.0037
        static let groundBearing = 78.5
    }

    /// How far `point` (along, across ``ShinOsaka/shinkansenBearing``) is
    /// from the nearest face of ``ShinOsaka/islands``, negative inside one.
    static func clearOfShinOsakasIslands(_ point: (u: Double, v: Double)) -> Double {
        ShinOsaka.islands.map { island in
            let south = island.south.a + island.south.b * point.u, north = island.north.a + island.north.b * point.u
            return point.v < south ? south - point.v : point.v > north ? point.v - north : -min(point.v - south, north - point.v)
        }.min() ?? .infinity
    }

    /// Shin-Osaka's Shinkansen in the model's trackways (decision 1415),
    /// the Sanyo bought first (the bundle's order: the Tokaido runs onto
    /// its tracks) and the Tokaido first (the Sanyo then ends at its own
    /// platforms beside them): the six tracks the first lays stand in the
    /// trackways either side of the three middle islands, a metre or so
    /// off their faces and none over an island, their platforms along the
    /// islands' length; and the JR Kyoto Line's platforms lie along the
    /// model's ground platforms to within a degree. Before (decision
    /// 1385), the six stood across the islands from 4.5 m south of the
    /// model's middle to 38.5 m north (their middle 35.2 m north of the
    /// islands', two past the north island), and their platforms' middle
    /// 127.8 m east of the islands'.
    func testShinOsakasTracksAreMeasuredAgainstItsModel() throws {
        let sanyo = KansaiShinkansenThroughTests.sanyo, tokaido = KansaiShinkansenThroughTests.tokaido
        for order in [[sanyo, tokaido, Map3DKansaiStationsTests.jr], [tokaido, sanyo, Map3DKansaiStationsTests.jr]] {
            let said = order.joined(separator: ", ")
            let session = try KansaiRailwaysTests.kansai(rules: .realistic)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let world = session.world
            let local = try Self.registered(Map3DShinOsakaStation.registration, in: world)
            let station = try XCTUnwrap(world.stations.first { $0.name == "新大阪" })
            let platforms = world.railwaySnapshot().platforms.filter { $0.platform.station == station.id }

            // The station's six, laid by the Shinkansen bought first.
            let fast = platforms.filter { laidBy[$0.platform] == order[0] }.map { $0.points.map(local) }
            XCTAssertEqual(fast.count, 6, "\(said): the Shinkansen's six platform tracks")
            var acrosses: [Double] = [], alongs: [Double] = []
            var ends: [ClosedRange<Double>] = []
            for platform in fast {
                guard let first = platform.first, let last = platform.last else { continue }
                let turn = Self.bearing(first, last) - ShinOsaka.shinkansenBearing
                let points = platform.map { $0.along(ShinOsaka.shinkansenBearing) }
                let across = points.map(\.v).reduce(0, +) / Double(points.count), along = points.map(\.u).reduce(0, +) / Double(points.count)
                let clear = points.filter { ShinOsaka.fullWidth.contains($0.u) }.map(Self.clearOfShinOsakasIslands).min() ?? .infinity
                acrosses.append(across)
                alongs.append(along)
                ends.append((points.map(\.u).min() ?? 0)...(points.map(\.u).max() ?? 0))
                print("KANSAI-ALIGN shin-osaka \(said) Shinkansen track: across \(across) m, along \(along) m (\(ends[ends.count - 1])), "
                      + "turned \(turn) degrees from the model's platforms, \(clear) m clear of its islands")
                // Along the trackways, 0.21 degrees clockwise of the islands' axis.
                XCTAssertLessThan(abs(turn), 0.6, "\(said): along the model's islands")
                // The two main tracks, 5 m apart in a trackway 8.2 to 8.4 m
                // wide, some 1.45 m off its islands' faces (the cut
                // clear of a car, 1.9 m, takes a strip of their edges);
                // the others 1.9 m and more.
                XCTAssertGreaterThan(clear, 1.3, "\(said): in a trackway, clear of the islands")
            }
            acrosses.sort()
            let middle = acrosses.reduce(0, +) / Double(max(1, acrosses.count))
            let band = ShinOsaka.shinkansenAcross, bandMiddle = (band.lowerBound + band.upperBound) / 2
            let outside = acrosses.count { !band.contains($0) }
            let alongMiddle = alongs.reduce(0, +) / Double(max(1, alongs.count))
            let islandsAlong = (ShinOsaka.middleIslandsAlong.lowerBound + ShinOsaka.middleIslandsAlong.upperBound) / 2
            print("KANSAI-ALIGN shin-osaka \(said) Shinkansen: tracks across \(acrosses), their middle \(middle) m against the islands' \(bandMiddle) m "
                  + "(\(middle - bandMiddle) m north), \(outside) outside the islands; along \(alongMiddle) m against \(islandsAlong) m (\(alongMiddle - islandsAlong) m east)")
            for (found, planned) in zip(acrosses, ShinOsaka.tracks) {
                XCTAssertEqual(found, planned + ShinOsaka.tilt * alongMiddle, accuracy: 0.75, "\(said): on its trackway")
            }
            // Before: 35.2 m north, 127.8 m east, two outside.
            XCTAssertLessThan(abs(middle - bandMiddle), 2, "\(said): across the islands' middle")
            XCTAssertLessThan(abs(alongMiddle - islandsAlong), 5, "\(said): along it")
            XCTAssertEqual(outside, 0, said)
            for end in ends {
                XCTAssertGreaterThan(end.lowerBound, ShinOsaka.middleIslandsAlong.lowerBound - 5, "\(said): along the islands")
                XCTAssertLessThan(end.upperBound, ShinOsaka.middleIslandsAlong.upperBound + 5, "\(said): along the islands")
            }
            // The other Shinkansen's own, where it lays any (the Sanyo
            // bought after the Tokaido): printed.
            for platform in platforms.filter({ laidBy[$0.platform] == order[1] }) {
                let points = platform.points.map(local).map { $0.along(ShinOsaka.shinkansenBearing) }
                print("KANSAI-ALIGN shin-osaka \(said) \(order[1]) track: across \(points.map(\.v).reduce(0, +) / Double(points.count)) m, "
                      + "along \(points.map(\.u).reduce(0, +) / Double(points.count)) m")
            }

            let ground = platforms.filter { laidBy[$0.platform] == Map3DKansaiStationsTests.jr }.map { $0.points.map(local) }
            XCTAssertFalse(ground.isEmpty, said)
            for platform in ground {
                guard let first = platform.first, let last = platform.last else { continue }
                let turn = Self.bearing(first, last) - ShinOsaka.groundBearing
                print("KANSAI-ALIGN shin-osaka \(said) JR Kyoto Line track: \(Self.bearing(first, last)) degrees north of east, turned \(turn) degrees from the model's ground platforms")
                XCTAssertLessThan(abs(turn), 2, "\(said): no further from the model's ground platforms than measured on 2026-12-13")
            }
        }
    }
}
