import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2234: Izumi Station in Kagoshima, the studio's model of the
/// Kyushu Shinkansen's hall and the Hisatsu Orange Railway's station beside
/// it: as it was passed, where it was surveyed, its floors on the ground
/// wherever the game began, only its own outlines not drawn again, and over
/// a player's own line on the Hisatsu Orange Railway's tracks. Over the
/// Kyushu Shinkansen: `Map3DStationLandmarksTests`; its hashes, size and
/// budgets: `Map3DLandmarkRegistryTests`.
@MainActor
final class Map3DIzumiStationTests: XCTestCase {
    private static let hall = Map3DIzumiStation.registration, grounds = Map3DIzumiStation.grounds
    /// The studio's 0 (the western forecourt, 14.60 m over the sea) over the
    /// feet of both.
    private static let base: Float = 2.5

    /// Every triangle of the studio's two models is kept in one part or the
    /// other, both parts from one origin and together within two centimetres
    /// of where the studio measured it; only upright panes are glass.
    func testItStandsAsSurveyed() throws {
        let hall = Self.hall, grounds = Self.grounds
        for landmark in [hall, grounds] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.fukuoka.packFolder)
            XCTAssertEqual(Set(landmark.palette).count, landmark.palette.count, "the studio's materials keep apart")
        }
        XCTAssertEqual(hall.latitude, grounds.latitude)
        XCTAssertEqual(hall.longitude, grounds.longitude)
        XCTAssertEqual(hall.sink, grounds.sink)
        XCTAssertEqual(Set(hall.palette + grounds.palette).count, 22, "the studio's twenty-two")
        // The far one has two pines of 60 more than the studio's 2,196, from
        // the near one: it had none, and they reach furthest east.
        for (full, triangles) in [(true, 5_600), (false, 2_196 + 120)] {
            let high = hall.model(full: full), low = grounds.model(full: full), name = "\(full)"
            XCTAssertEqual((high.indices.count + low.indices.count) / 3, triangles, name)
            let both = high.vertices + low.vertices
            let east = both.map(\.x), north = both.map(\.y), up = both.map { $0.z - Self.base }
            for (found, wanted) in [(east.min(), -93.05), (east.max(), 68.69), (north.min(), -88.74), (north.max(), 113.45),
                                    (up.min(), -2.5), (up.max(), 22.64)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            // The Shinkansen's platforms, 1.25 m over its rails at 11.30 m,
            // and the Hisatsu Orange Railway's on the ground.
            XCTAssertEqual(Self.heights(high, Map3DPalette.platform), [12.55], name)
            XCTAssertEqual(Self.heights(low, Map3DPalette.platform), [1.27], name)
            // The way over the tracks ends inside the service hall.
            XCTAssertEqual(try XCTUnwrap(low.vertices.map(\.z).max()) - Self.base, 16.18, accuracy: 0.02, name)
            let glass = both.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 && $0.color == Map3DPalette.paneSky }, name)
        }
    }

    /// From each of the map's beginnings every foot of it, near and far, is
    /// well in the ground; its paving and platforms are over the ground, and
    /// no pane of glass is in it.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let units = [Self.hall, Self.grounds]
        let all = units.flatMap { unit in [true, false].flatMap { unit.model(full: $0).vertices } }
        let feet = all.filter { $0.z < 0.01 }, near = Self.grounds.model(full: true)
        XCTAssertGreaterThan(feet.count, 300)
        let paving = Self.top(near, Map3DPalette.plaza), platforms = Self.top(near, Map3DPalette.platform)
        let glass = all.filter { $0.layer == Map3DVertex.curtainGlass }
        for part in [paving, platforms, glass] { XCTAssertGreaterThan(part.count, 3) }
        let starts = try FukuokaRailwaysTests.ground().layout.starts.indices
        XCTAssertGreaterThanOrEqual(starts.count, 6)
        for start in starts {
            let session = try FukuokaRailwaysTests.fukuoka(start: start)
            let m = try Map3DKansaiStationsTests.measure(Self.hall, in: session), low = try Map3DKansaiStationsTests.measure(Self.grounds, in: session)
            for unit in [m, low] {
                XCTAssertTrue(unit.built)
                XCTAssertNil(unit.place.rails, "nothing bought")
                XCTAssertEqual(unit.place.intrusion, 0, "nothing in the way")
            }
            XCTAssertEqual(m.place.ground, low.place.ground, accuracy: 0.001, "one ground under both")
            var builder = m.builder
            builder.state.water.grid = session.water
            let place = m.place
            /// The drawn ground over `points`, lowest and highest.
            func ground(over points: [Map3DVertex]) throws -> ClosedRange<Float> {
                let over = points.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground - $0.z }
                return try XCTUnwrap(over.min())...XCTUnwrap(over.max())
            }
            let deep = try ground(over: feet), doors = try ground(over: paving), local = try ground(over: platforms), panes = try ground(over: glass)
            print("DECISION-2234 start \(start): its 0 at \(place.ground + Self.base), over its feet \(deep), the paving \(doors), "
                  + "the platforms \(local), its glass \(panes)")
            XCTAssertGreaterThan(deep.lowerBound, 1.5, "in the air")
            XCTAssertLessThan(doors.upperBound, 0, "the paving in the ground")
            XCTAssertGreaterThan(doors.lowerBound, -1, "the paving too high")
            XCTAssertLessThan(local.upperBound, -0.5, "a platform in the ground")
            XCTAssertLessThan(panes.upperBound, 0, "a pane in the ground")
        }
    }

    /// Of the map's buildings only those the model stands on are not drawn
    /// again; every neighbour is.
    func testOnTheMap() throws {
        let landmark = Self.grounds, session = try FukuokaRailwaysTests.fukuoka()
        let m = try Map3DKansaiStationsTests.measure(Self.hall, in: session)
        let builder = m.builder, centre = m.place.centre
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        var gone: [SIMD2<Float>] = [], drawn = 0, kept = Set<Int>()
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x - centre.x) < 200, abs(middle.z - centre.z) < 220 else { continue }
            let corners = ring.map { (x: Double($0.x - centre.x), y: Double(centre.z - $0.z)) }
            for (index, spot) in landmark.keeps.enumerated()
            where Map3DOceanParkRides.contains(corners, x: Double(spot.east), y: Double(spot.north)) { kept.insert(index) }
            if !builder.keptByLandmark(outline: ring), builder.underLandmark(middle) || builder.underLandmark(outline: ring) {
                gone.append(SIMD2(middle.x - centre.x, centre.z - middle.z))
                print("DECISION-2234 gone \(corners.map { "\(Int($0.x.rounded())),\(Int($0.y.rounded()))" })")
            } else {
                drawn += 1
            }
        }
        print("DECISION-2234 not drawn \(gone), \(drawn) drawn")
        XCTAssertEqual(gone.count, 3, "the station's own outlines, and no neighbour")
        XCTAssertGreaterThan(drawn, 60)
        XCTAssertEqual(kept.count, landmark.keeps.count, "a neighbour it keeps is not there")
    }

    /// The game does not sell the Hisatsu Orange Railway. A player's own
    /// line, laid on the ground along its real tracks, between the two
    /// platforms and east of the island, runs through with and without the
    /// Shinkansen.
    func testAPlayersLineOnTheHisatsuOrangeTracks() throws {
        for bundles in [[], [[KyushuShinkansenTests.id]]] {
            let session = try Map3DStationLandmarksTests.fukuokaSessionBuying(round: Self.hall, coverTiles: true, bundles: bundles)
            for (track, across) in [("between the platforms", -28.7), ("east of the island", -18.2)] {
                let name = "\(track), \(bundles.isEmpty ? "alone" : "beside the Shinkansen")"
                var world = session.world
                let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
                let origin = frame.worldPosition(latitude: Self.hall.latitude, longitude: Self.hall.longitude)
                /// Along the real track: `along` metres north-west of the
                /// island's southern end, in the studio's axes (25.4° off
                /// the map's).
                func spot(_ along: Double) -> PlanPoint {
                    let u = across + 0.1322 * (along + 34), v = along, turn = 25.4 * Double.pi / 180
                    let east = cos(turn) * u - sin(turn) * v, north = sin(turn) * u + cos(turn) * v
                    return PlanPoint(x: Int64((origin.x + east * metre).rounded()), y: Int64((origin.y - north * metre).rounded()))
                }
                let line = stride(from: -110.0, through: 110, by: 10).map(spot)
                try world.readGround(under: line, from: session.heights)
                let level = try XCTUnwrap(world.groundHeight(at: spot(0)))
                let ends = try [line[0], line[line.count - 1]].map { try world.buildTrackNode(at: WorldCoordinate(x: $0.x, y: $0.y, z: level)) }
                let edge = try world.buildTrackEdge(from: ends[0], to: ends[1])
                let stop = try world.buildStation(named: "出水在來線", at: spot(0)).id
                try world.addTrackPlatform(stop, on: edge, from: Int64(60 * metre), to: Int64(140 * metre))
                let snapshot = world.railwaySnapshot()
                var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.hall, world: world, heights: session.heights, railways: session.railways)
                XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), name)
                XCTAssertTrue(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "\(name): the model's platforms, not the game's")
                for unit in [Self.hall, Self.grounds] {
                    let place = builder.stationLandmarkPlace(unit, snapshot: snapshot, frame: frame)
                    print("DECISION-2234 a player's line \(name), \(unit.id): \(place.intrusion) m² (\(place.share * 100) %) cut, "
                          + "rails \(String(describing: place.rails)), stands \(place.stands)")
                    XCTAssertTrue(place.stands, name)
                    XCTAssertTrue(built.contains(unit.id), name)
                    if unit.id == Self.grounds.id {
                        XCTAssertNil(place.rails, "\(name): moved by the track on the ground")
                        XCTAssertLessThan(place.share, 0.005, name)
                    } else if bundles.isEmpty {
                        XCTAssertNil(place.rails, "\(name): moved by the track on the ground")
                        XCTAssertEqual(place.intrusion, 0, name)
                    } else {
                        XCTAssertEqual(try XCTUnwrap(place.rails).drawn, 17.85, accuracy: 0.1, name)
                    }
                }
            }
        }
    }

    // MARK: -

    /// The corners of `model`'s level tops of `colour`.
    private static func top(_ model: LandmarkMesh, _ colour: UInt32) -> [Map3DVertex] {
        model.vertices.filter { $0.color == colour && $0.nz > 0.99 }
    }

    /// The heights over the studio's 0 of `model`'s level tops of `colour`.
    private static func heights(_ model: LandmarkMesh, _ colour: UInt32) -> Set<Float> {
        Set(top(model, colour).map { (($0.z - base) * 100).rounded() / 100 })
    }
}
