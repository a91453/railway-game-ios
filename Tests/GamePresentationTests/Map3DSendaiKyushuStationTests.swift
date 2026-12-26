import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2225: JR Sendai Station in Kagoshima, the studio's model of the
/// whole station with both its forecourts, the building a landmark that goes
/// up with the Shinkansen's rails and the rest one that stays on the ground:
/// as it was passed, where it was surveyed, its floors on the ground wherever
/// the game began, and only its own outlines not drawn again. Over the Kyushu
/// Shinkansen: `Map3DStationLandmarksTests`; its hashes, size and budgets:
/// `Map3DLandmarkRegistryTests`.
@MainActor
final class Map3DSendaiKyushuStationTests: XCTestCase {
    private static let building = Map3DSendaiKyushuStation.registration, grounds = Map3DSendaiKyushuStation.grounds

    /// Every triangle of the studio's two models kept in one part or the
    /// other (and the buried box of ``testNoHouseInTheRoundabout``), both parts from one origin and together within two centimetres
    /// of where the studio measured it; only upright panes are glass.
    func testItStandsAsSurveyed() throws {
        let building = Self.building, grounds = Self.grounds
        for landmark in [building, grounds] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.fukuoka.packFolder)
            XCTAssertEqual(Set(landmark.palette).count, landmark.palette.count, "the studio's materials keep apart")
        }
        XCTAssertEqual(building.latitude, grounds.latitude)
        XCTAssertEqual(building.longitude, grounds.longitude)
        XCTAssertEqual(Set(building.palette + grounds.palette).count, 18, "the studio's eighteen")
        for (full, triangles) in [(true, 5_500 + 12), (false, 2_296)] {
            let high = building.model(full: full), low = grounds.model(full: full), name = "\(full)"
            XCTAssertEqual((high.indices.count + low.indices.count) / 3, triangles, name)
            let both = high.vertices + low.vertices, over = high.vertices.map { height($0, building) } + low.vertices.map { height($0, grounds) }
            XCTAssertEqual(Set(both.map(\.color)), Set(building.palette + grounds.palette), name)
            let east = both.map(\.x), north = both.map(\.y)
            for (found, wanted) in [(east.min(), -85.83), (east.max(), 85.81), (north.min(), -109.10), (north.max(), 109.09),
                                    (over.min(), -2.5), (over.max(), 25.40)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            // The Shinkansen's platforms 1.25 m over its rails at 3.80 m,
            // the JR lines' on the ground.
            let raised = Set(Self.top(high, Map3DPalette.platform).map { height($0, building) }), level = Set(Self.top(low, Map3DPalette.platform).map { height($0, grounds) })
            XCTAssertTrue(raised.contains(5.05) && !raised.contains(1.22), "\(name): \(raised)")
            XCTAssertTrue(level.contains(1.22) && !level.contains(5.05), "\(name): \(level)")
            // What stands on those starts inside them: it still reaches them
            // with the building raised (the foot of its keeps, half its rails).
            let keeps = try XCTUnwrap(building.station?.railHeight) / 2
            let reaching = high.vertices.filter { abs(height($0, building) - 0.6) < 0.02 }
            XCTAssertGreaterThan(reaching.count, full ? 16 : 4, name)
            XCTAssertTrue(reaching.allSatisfy { $0.z < keeps }, name)
            XCTAssertFalse(high.vertices.contains { abs(height($0, building) - 1.12) < 0.02 }, "\(name): left standing on the platform")
            let glass = both.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit && $0.layer != Map3DVertex.glowing }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 && $0.color == Map3DPalette.paneSky }, name)
        }
    }

    /// From each of the map's beginnings every foot of it, near and far, is
    /// well in the ground; the paving at its doors and its platforms are over
    /// the ground, and no pane of glass is in it.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let units = [Self.building, Self.grounds]
        /// Every corner, near and far, as a height over the studio's 0.
        let all = units.map { unit in [true, false].flatMap { unit.model(full: $0).vertices }.map { SIMD3($0.x, $0.y, height($0, unit)) } }
        let feet = zip(units, all).flatMap { unit, points in points.filter { $0.z < 0.01 - unit.sink } }
        XCTAssertGreaterThan(feet.count, 300)
        func tops(_ unit: Map3DLandmarkRegistration, _ colour: UInt32) -> [SIMD3<Float>] {
            Self.top(unit.model(full: true), colour).map { SIMD3($0.x, $0.y, height($0, unit)) }
        }
        let paving = tops(Self.building, Map3DPalette.plaza).filter { $0.z < 0.2 }
        let platforms = tops(Self.grounds, Map3DPalette.platform).filter { abs($0.z - 1.22) < 0.02 }
        let glass = [true, false].flatMap { Self.building.model(full: $0).vertices }.filter { $0.layer == Map3DVertex.curtainGlass }
            .map { SIMD3($0.x, $0.y, height($0, Self.building)) }
        for part in [paving, platforms, glass] { XCTAssertGreaterThan(part.count, 5) }
        let starts = try FukuokaRailwaysTests.ground().layout.starts.indices
        XCTAssertGreaterThanOrEqual(starts.count, 6)
        for start in starts {
            let session = try FukuokaRailwaysTests.fukuoka(start: start)
            let m = try Map3DKansaiStationsTests.measure(Self.building, in: session)
            let low = try Map3DKansaiStationsTests.measure(Self.grounds, in: session)
            for unit in [m, low] {
                XCTAssertTrue(unit.built)
                XCTAssertNil(unit.place.rails, "nothing bought")
            }
            let zero = m.place.ground + Self.building.sink
            XCTAssertEqual(zero, low.place.ground + Self.grounds.sink, accuracy: 0.001, "one ground under both")
            var builder = m.builder
            let place = m.place
            /// The drawn ground over `points`, lowest and highest.
            func ground(over points: [SIMD3<Float>]) throws -> ClosedRange<Float> {
                let over = points.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - zero - $0.z }
                return try XCTUnwrap(over.min())...XCTUnwrap(over.max())
            }
            let deep = try ground(over: feet), doors = try ground(over: paving), local = try ground(over: platforms), panes = try ground(over: glass)
            print("DECISION-2225 start \(start): its 0 at \(zero), over its feet \(deep), the paving \(doors), the platforms \(local), its glass \(panes)")
            XCTAssertGreaterThan(deep.lowerBound, 1, "in the air")
            XCTAssertLessThan(doors.upperBound, Map3DLandmarkGroundTests.sunk, "the paving in the ground")
            XCTAssertGreaterThan(doors.lowerBound, -1, "the paving too high")
            XCTAssertLessThan(local.upperBound, -0.4, "a platform in the ground")
            XCTAssertLessThan(panes.upperBound, 0, "a pane in the ground")
        }
    }

    /// Of the map's buildings only those the model stands on are not drawn
    /// again; every neighbour is.
    func testOnTheMap() throws {
        let landmark = Self.building, session = try FukuokaRailwaysTests.fukuoka()
        let m = try Map3DKansaiStationsTests.measure(landmark, in: session)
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
            } else {
                drawn += 1
            }
        }
        print("DECISION-2225 not drawn \(gone), \(drawn) drawn")
        XCTAssertEqual(gone.count, 3, "the station and its two platform roofs, and no neighbour")
        XCTAssertGreaterThan(drawn, 60)
        XCTAssertEqual(kept.count, landmark.keeps.count, "a neighbour it keeps is not there")
        XCTAssertEqual(landmark.keeps.map { [$0.east, $0.north] }, Self.grounds.keeps.map { [$0.east, $0.north] })
    }

    /// The game lays houses along every road but on the ground a landmark
    /// covers: a box in the ground under the island of the eastern
    /// forecourt's roundabout keeps them from between its flower beds. It is
    /// out of sight wherever the game began.
    func testNoHouseInTheRoundabout() throws {
        let grounds = Self.grounds, model = grounds.model(full: true)
        let cover = try XCTUnwrap(LandmarkGround(model.placed(origin: .zero, ground: 0, rotation: 0)))
        for east: Float in [62, 66, 70] {
            for north: Float in [60, 64, 68] {
                XCTAssertTrue(cover.touches([(x: east - 2, z: 2 - north), (x: east + 2, z: 2 - north), (x: east + 2, z: -2 - north), (x: east - 2, z: -2 - north)]),
                              "\(east), \(north)")
            }
        }
        let lid = model.vertices.filter { $0.nz > 0.99 && height($0, grounds) < -0.5 }
        XCTAssertFalse(lid.isEmpty)
        let m = try Map3DKansaiStationsTests.measure(grounds, in: try FukuokaRailwaysTests.fukuoka())
        var builder = m.builder
        for corner in lid {
            let drawn = builder.drawnGround(x: m.place.centre.x + corner.x, z: m.place.centre.z - corner.y)
            XCTAssertGreaterThan(drawn, m.place.ground + corner.z + 0.3)
        }
    }

    /// The game sells no JR line here. A player's own, laid on the ground
    /// along a real JR track, runs through between the platforms with and
    /// without the Shinkansen: nothing to speak of is cut, the stop uses the
    /// model's platforms, and only the Shinkansen's rails move the building.
    func testAPlayersLineOnTheJRTracks() throws {
        for bundles in [[], [[KyushuShinkansenTests.id]]] {
            let name = bundles.isEmpty ? "alone" : "beside the Shinkansen"
            let session = try Map3DStationLandmarksTests.fukuokaSessionBuying(round: Self.building, coverTiles: true, bundles: bundles)
            var world = session.world
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
            let origin = frame.worldPosition(latitude: Self.building.latitude, longitude: Self.building.longitude)
            // The Geospatial Information Authority's track east of platform
            // 1 to 4, metres from the origin: a point on it, and its way.
            func spot(_ along: Double) -> PlanPoint {
                PlanPoint(x: Int64((origin.x + (-2.13 - 0.2469 * along) * metre).rounded()), y: Int64((origin.y - (1.14 + 0.9690 * along) * metre).rounded()))
            }
            let line = stride(from: -110.0, through: 110, by: 10).map(spot)
            try world.readGround(under: line, from: session.heights)
            let level = try XCTUnwrap(world.groundHeight(at: spot(0)))
            let ends = try [line[0], line[line.count - 1]].map { try world.buildTrackNode(at: WorldCoordinate(x: $0.x, y: $0.y, z: level)) }
            let edge = try world.buildTrackEdge(from: ends[0], to: ends[1])
            let stop = try world.buildStation(named: "川內在來線", at: spot(0)).id
            try world.addTrackPlatform(stop, on: edge, from: Int64(60 * metre), to: Int64(160 * metre))
            let snapshot = world.railwaySnapshot()
            var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.building, world: world, heights: session.heights, railways: session.railways)
            for unit in [Self.building, Self.grounds] {
                let place = builder.stationLandmarkPlace(unit, snapshot: snapshot, frame: frame)
                print("DECISION-2225 a player's line \(name), \(unit.id): \(place.intrusion) m² (\(place.share * 100) %) cut, rails \(String(describing: place.rails)), stands \(place.stands)")
                XCTAssertTrue(place.stands, name)
                XCTAssertTrue(built.contains(unit.id), name)
                XCTAssertLessThan(place.share, 0.03, name)
                if bundles.isEmpty || unit.id == Self.grounds.id {
                    XCTAssertNil(place.rails, "\(name): \(unit.id) moved by the track on the ground")
                } else {
                    XCTAssertEqual(try XCTUnwrap(place.rails).drawn, 9.83, accuracy: 0.1, name)
                }
            }
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), name)
            XCTAssertTrue(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, name)
        }
    }

    // MARK: -

    /// The height of `vertex` of `unit`'s model over the studio's 0 (its
    /// forecourts' ground, 7.00 m over the sea), to the centimetre.
    private func height(_ vertex: Map3DVertex, _ unit: Map3DLandmarkRegistration) -> Float {
        ((vertex.z - unit.sink) * 100).rounded() / 100
    }

    /// The corners of `model`'s level tops of `colour`.
    private static func top(_ model: LandmarkMesh, _ colour: UInt32) -> [Map3DVertex] {
        model.vertices.filter { $0.color == colour && $0.nz > 0.99 }
    }
}
