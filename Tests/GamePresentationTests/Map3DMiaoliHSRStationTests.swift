import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2290: high-speed Miaoli, the studio's model: as it was passed;
/// its feet in the ground and its floor out of it wherever the game began;
/// of the real buildings only its own not drawn again, and no street under
/// its deck lower than a lorry; whole over the real tracks, the line bought,
/// its station bought alone and the demo's line, each laid over the real
/// tracks there (``HighSpeedMiaoliTracks``), with none of the game's own
/// buildings and platforms in it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DMiaoliHSRStationTests: XCTestCase {
    private static let station = Map3DMiaoliHSRStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// The studio's 0, the street, over the model's foot.
    private static let floor: Float = 4.1
    /// Where the real tracks lie across the station from its middle, metres
    /// to the south-east.
    private static let tracks = [-17.115, -10.615, -5.615, 0.885]

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only its upright panes are
    /// glass; and no other model of the station.
    func testTheModelIsTheStudios() throws {
        XCTAssertNil(Map3DExteriorStudy.allCases.first { hypot($0.origin.latitude - Self.station.latitude, $0.origin.longitude - Self.station.longitude) < 0.005 },
                     "the study it replaces")
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == Self.station.id }.count, 1)
        for (full, triangles) in [(true, 9_688), (false, 4_100)] {
            let model = Self.station.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Self.station.palette))
            XCTAssertTrue(model.vertices.allSatisfy { $0.z > Self.floor - 0.02 || $0.color == Map3DPalette.concrete }, "its feet")
            let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
            let found = [east.min(), east.max(), north.min(), north.max(), up.min(), up.max()]
            for (found, wanted) in zip(found, [-159.24, 145.03, -81.54, 88.36, 0, 29.81] as [Float]) {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02)
            }
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
            XCTAssertFalse(glass.isEmpty)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.02 })
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart: every foot goes
    /// on down into the ground, no floor or paving is under it (one corner
    /// of the forecourt's, 10 cm), and its rails are the unbought line's,
    /// which follow the ground, 3 m lower at the platforms' ends: 3 % of
    /// the deck there is cut away for the trains.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var least = Float.infinity, covered = -Float.infinity, cut: Float = 0
        for step in 0..<16 {
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.station, world: world, heights: heights, railways: railways)
            XCTAssertTrue(built.contains(Self.station.id))
            let place = builder.stationLandmarkPlace(Self.station, snapshot: world.railwaySnapshot(), frame: frame)
            XCTAssertEqual(try XCTUnwrap(place.rails).drawn, 16.5, accuracy: 0.2)
            cut = max(cut, place.share)
            func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
            least = min(least, Self.feet.map(ground).min()!)
            covered = max(covered, Self.floors.map { ground($0) - $0.z }.max()!)
        }
        print("DECISION-2290 feet \(least) m in the ground, the ground \(covered) m over a floor, \(cut) cut away")
        XCTAssertGreaterThan(least, 0.5, "in the air")
        XCTAssertLessThan(covered, 0.15, "the ground over its floors")
        XCTAssertLessThan(cut, 0.03, "cut away for the trains")
    }

    /// The bought line's four tracks and the demo's lie where the real ones
    /// do all along the platforms, and the trains there touch nothing.
    func testTheTracksLieWhereTheRealOnesAre() throws {
        let bought = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: bought)
        for (name, world) in [("bought", bought.world), ("demo", try HighSpeedDemoTests.opened.get())] {
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let origin = WorldVector(frame.worldPosition(latitude: Self.station.latitude, longitude: Self.station.longitude))
            var across: [Int: [Double]] = [:]
            for edge in world.railwaySnapshot().edges {
                for point in edge.geometry.points {
                    let from = WorldVector(x: Double(point.x), y: Double(point.y)) - origin
                    guard abs(from.dot(HighSpeedMiaoliTracks.along)) < 163 * Self.metre, from.length < 170 * Self.metre else { continue }
                    let out = from.dot(HighSpeedMiaoliTracks.across) / Self.metre
                    let nearest = try XCTUnwrap(Self.tracks.indices.min { abs(Self.tracks[$0] - out) < abs(Self.tracks[$1] - out) })
                    across[nearest, default: []].append(out)
                    XCTAssertEqual(out, Self.tracks[nearest], accuracy: 0.6, name)
                }
            }
            XCTAssertEqual(across.count, 4, "\(name): \(across.keys)")
        }
    }

    /// A line that does not run south past the station, and the line itself
    /// further than 1.3 km from it, are as they were.
    func testOnlyMiaoliIsMoved() throws {
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let origin = WorldVector(frame.worldPosition(latitude: Self.station.latitude, longitude: Self.station.longitude))
        let along = HighSpeedMiaoliTracks.along, across = HighSpeedMiaoliTracks.across, far = 5_000 * Self.metre
        let south = WorldPath([origin + along * far + across * (7 * Self.metre), origin - along * far])
        let moved = HighSpeedMiaoliTracks.aligned(south, frame: frame, track: HighSpeedMiaoliTracks.boughtTrack)
        XCTAssertGreaterThan(moved.points.count, 90)
        for point in moved.points {
            let from = point - origin, by = abs(from.dot(along)) / Self.metre
            if by <= 400 { XCTAssertEqual(from.dot(across), HighSpeedMiaoliTracks.boughtTrack, accuracy: 0.01) }
            if by >= 1_200 { XCTAssertLessThan(south.nearest(point).away, 0.01) }
        }
        XCTAssertEqual(moved.length, south.length, accuracy: Self.metre)
        for other in [WorldPath(south.points.reversed()), WorldPath(south.points.map { $0 + across * (40 * Self.metre) }),
                      WorldPath([origin + across * far, origin - across * far])] {
            XCTAssertEqual(HighSpeedMiaoliTracks.aligned(other, frame: frame, track: HighSpeedMiaoliTracks.boughtTrack).points.map(\.plan),
                           other.points.map(\.plan))
        }
    }

    /// Of the map's buildings only its own are not drawn again, none of the
    /// others is under anything of it, and the streets that run under its
    /// deck have no part of it lower than 4.5 m over them.
    func testOnTheMap() throws {
        let world = try Self.world(east: 0, north: 0)
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Self.station, world: world,
                                                               heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                               railways: try BundledRealData.railways())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = builder.stationLandmarkPlace(Self.station, snapshot: world.railwaySnapshot(), frame: frame)
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - place.centre.x, place.centre.z - p.z) }
        let stood = [true, false].map { place.stood(Self.station.model(full: $0)) }
        let points = Set(stood.flatMap(\.vertices).map { local($0.position) })

        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        var under = 0, least = Float.infinity
        for road in Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                    guard abs(local(at).x) < 165, abs(local(at).y) < 95,
                          let lowest = stood.compactMap({ Self.lowest(of: $0, over: at) }).min() else { continue }
                    let room = lowest - builder.drawnGround(x: at.x, z: at.z)
                    under += 1
                    least = min(least, room)
                    XCTAssertGreaterThan(room, 4.5, "a street through it at \(local(at)): \(road.kind)")
                }
            }
        }
        print("DECISION-2290 streets under it: \(under) places, \(least) m")
        XCTAssertGreaterThan(under, 0)

        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [SIMD2<Float>] = [], drawn = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { local(builder.point(x: $0.x, y: $0.y, height: 0)) }, middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 350, abs(middle.y) < 350 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if triangles(alone) == placed {
                gone.append(middle)
            } else {
                drawn += 1
                XCTAssertFalse(points.contains { Self.inside($0, ring) }, "the building round \(middle) stands in it")
            }
        }
        print("DECISION-2290 buildings: gone \(gone), drawn \(drawn)")
        XCTAssertFalse(gone.isEmpty)
        XCTAssertTrue(gone.allSatisfy { abs($0.x) < 165 && abs($0.y) < 95 }, "\(gone)")
    }

    /// With the line bought, its station bought alone, the demo's line: it
    /// stands where the real one does, clear of the trains, nothing of the
    /// game's own station in it.
    func testItStandsOverTheLineAndTheStation() throws {
        let heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), railways = try BundledRealData.railways()
        let bought = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: bought)
        let alone = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        alone.selectTool(.network)
        alone.setNetworkMode(.platform)
        let real = try BundledRealData.station("苗栗", in: "thsr_sched")
        let pin = try XCTUnwrap(alone.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: alone.world)))
        XCTAssertTrue(alone.buyRealStation(alone.realStationOffer(for: pin, system: "thsr_sched")), alone.message?.text ?? "")
        for (name, world) in [("the line", bought.world), ("the station alone", alone.world), ("the demo", try HighSpeedDemoTests.opened.get())] {
            let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.station, world: world, heights: heights, railways: railways)
            let place = builder.stationLandmarkPlace(Self.station, snapshot: snapshot, frame: frame)
            print("DECISION-2290 \(name): rails \(place.rails?.drawn ?? -1) share \(place.share) stands \(place.stands)")
            XCTAssertTrue(built.contains(Self.station.id), name)
            let spot = frame.worldPosition(latitude: Self.station.latitude, longitude: Self.station.longitude)
            let origin = builder.point(x: spot.x, y: spot.y, height: 0)
            XCTAssertLessThan(hypot(place.centre.x - origin.x, place.centre.z - origin.z), 0.55, "\(name): moved")
            XCTAssertLessThan(place.share, 0.001, "\(name): cut away for the trains")
            for full in [true, false] {
                XCTAssertEqual(place.room.intrusion(of: place.mesh(Self.station.model(full: full))), 0, accuracy: 0.05, "\(name): in the trains' room")
            }
            let games = world.stations.filter { station in
                !station.isDepot && snapshot.platforms.contains { platform in
                    platform.platform.station == station.id && platform.points.contains { let p = builder.point($0); return hypot(p.x, p.z) < 150 }
                }
            }
            XCTAssertEqual(games.map(\.name), [name == "the demo" ? "Miaoli" : "苗栗"], name)
            for station in games {
                XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
                XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
            }
            XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        }
    }

    /// On rails lower than 9.9 m over its foot its deck would leave the
    /// streets no room, and it is not drawn.
    func testNotOnLowRails() throws {
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world))
        for (height, stands) in [(16.5, true), (9.95, true), (9.8, false), (8.0, true)] as [(Float, Bool)] {
            var (builder, _) = try Map3DStationLandmarksTests.built(round: Self.station, world: world,
                                                                    heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
            let ground = builder.stationLandmarkPlace(Self.station, snapshot: nil, frame: frame)
            XCTAssertNil(ground.rails)
            let way = Map3DPoint(0.9018, 0, -0.4321), middle = ground.centre + Map3DPoint(-0.4321, 0, -0.9018) * 8.1
            builder.state.realTrains.realTrackLines = [([-300, 300] as [Float]).map { let p = middle + way * $0; return Map3DPoint(p.x, ground.ground + height, p.z) }]
            builder.state.landmarks.stationPlaces.removeAll()
            let place = builder.stationLandmarkPlace(Self.station, snapshot: nil, frame: frame)
            // Under half its own height they are another storey's.
            XCTAssertEqual(place.rails != nil, height > 8.25, "\(height)")
            XCTAssertEqual(place.rails.map { $0.drawn >= 9.9 } ?? true, stands, "\(height)")
            if place.rails != nil { XCTAssertEqual(place.stands, stands, "\(height)") }
        }
    }

    // MARK: -

    /// Where it stands on the ground.
    private static let feet: [Map3DVertex] = [true, false].flatMap { station.model(full: $0).vertices.filter { $0.z < 0.01 } }

    /// Its floors and paving near the ground.
    private static let floors: [Map3DVertex] = station.model(full: true).vertices.filter { $0.nz > 0.9 && $0.z > 3.9 && $0.z < 6.5 }

    /// A new game begun `east` and `north` metres from it.
    private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: station.latitude + north / degree,
                                             longitudeDegrees: station.longitude + east / (degree * cos(station.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    /// The lowest of `mesh` right over `at` that is over the street (upright
    /// faces are over nothing).
    private static func lowest(of mesh: Map3DMesh, over at: Map3DPoint) -> Float? {
        var lowest: Float?
        for i in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let a = mesh.vertices[Int(mesh.indices[i])], b = mesh.vertices[Int(mesh.indices[i + 1])], c = mesh.vertices[Int(mesh.indices[i + 2])]
            guard min(a.x, b.x, c.x) <= at.x, max(a.x, b.x, c.x) >= at.x, min(a.z, b.z, c.z) <= at.z, max(a.z, b.z, c.z) >= at.z else { continue }
            let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
            guard abs(area) > 1e-4 else { continue }
            let v = ((at.x - a.x) * (c.z - a.z) - (at.z - a.z) * (c.x - a.x)) / area, w = ((b.x - a.x) * (at.z - a.z) - (b.z - a.z) * (at.x - a.x)) / area
            guard v >= 0, w >= 0, v + w <= 1 else { continue }
            lowest = min(lowest ?? .infinity, a.y + (b.y - a.y) * v + (c.y - a.y) * w)
        }
        return lowest
    }

    private static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }
}
