import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2081: JR Maibara Station, the studio's model of the whole
/// station: as it was passed, where it was surveyed, its feet in the ground
/// and its entrances out of it wherever the game began, only its own two
/// outlines not drawn again, the streets and the neighbours clear of it, and
/// over the Tokaido Shinkansen once that is bought.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DMaibaraStationTests: XCTestCase {
    fileprivate static let landmark = Map3DMaibaraStation.registration
    /// The studio's origin, among the platforms, from which it measured
    /// everything, and the way its tracks run there.
    private static let origin = (latitude: 35.314766408785374, longitude: 136.28988987537898)
    fileprivate static let bearing = Float(15.6 * Double.pi / 180)
    /// The studio's 0 (the west plaza) over the model's foot.
    private static let base: Float = 3
    /// The Shinkansen as the game sells it, both sections together.
    fileprivate static let shinkansen = ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK"]

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, though it is registered at the middle of its
    /// footprint; only its upright panes are glass.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark, shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.kansai.packFolder)
        XCTAssertEqual(Set(landmark.palette).count, 17, "the studio's seventeen materials keep apart")
        for (full, triangles) in [(true, 4_500), (false, 1_888)] {
            let model = landmark.model(full: full), name = "\(full)"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), name)
            let east = model.vertices.map { $0.x + shift.east }, north = model.vertices.map { $0.y + shift.north }
            let up = model.vertices.map { $0.z - Self.base }
            for (found, wanted) in [(east.min(), -107.66), (east.max(), 84.21), (north.min(), -214.37), (north.max(), 231.48),
                                    (up.min(), -3), (up.max(), 16.25)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            // The Shinkansen station's copper-green roof, 14.42 m up.
            let green = zip(model.vertices, up).filter { $0.0.color == Map3DPalette.patinaGreen }.map(\.1)
            XCTAssertEqual(try XCTUnwrap(green.max()), 14.42, accuracy: 0.02, name)
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02
                && [Map3DPalette.paneSky, Map3DPalette.signBracket].contains($0.color) }, name)
        }
    }

    /// From each of Kansai's beginnings every foot of it, near and far, is
    /// well in the ground, and the ground before its two entrances is over
    /// their floor by less than their doors are high.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark, shift = try Self.shift()
        let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
        XCTAssertGreaterThan(feet.count, 300)
        var least = Float.infinity, entrances: [Float] = []
        for start in try KansaiRailwaysTests.ground().layout.starts.indices {
            let session = try Map3DKansaiStationsTests.session(start: start, buying: [])
            let m = try Map3DKansaiStationsTests.measure(landmark, in: session)
            XCTAssertTrue(m.built)
            XCTAssertNil(m.place.rails, "nothing bought")
            var builder = m.builder
            let place = m.place
            for foot in feet {
                least = min(least, builder.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - place.ground)
            }
            // The west entrance's and the east one's fronts, along the tracks
            // and across them from the studio's origin.
            for (along, across) in [(-35, -72), (-15, -72), (-15, 72), (5, 72)] as [(Float, Float)] {
                let east = along * sin(Self.bearing) + across * cos(Self.bearing) - shift.east
                let north = along * cos(Self.bearing) - across * sin(Self.bearing) - shift.north
                entrances.append(builder.drawnGround(x: place.centre.x + east, z: place.centre.z - north) - place.ground - Self.base)
            }
        }
        print("DECISION-2081 its feet at least \(least) m in the ground, the ground over its entrances' floors \(entrances.min()!) to \(entrances.max()!) m")
        XCTAssertGreaterThan(least, 1.5, "in the air")
        XCTAssertGreaterThan(try XCTUnwrap(entrances.min()), 0, "an entrance over the ground")
        XCTAssertLessThan(try XCTUnwrap(entrances.max()), 1, "an entrance in the ground")
    }

    /// Of the map's buildings its own two outlines (the station with its
    /// passage and the shop at the east entrance) are not drawn again;
    /// every neighbour is, clear of it, and no street on the ground runs
    /// through it.
    func testOnTheMap() throws {
        let landmark = Self.landmark, session = try Map3DKansaiStationsTests.session(buying: [])
        let m = try Map3DKansaiStationsTests.measure(landmark, in: session)
        let builder = m.builder, centre = m.place.centre
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let edges = Self.edges(landmark.model(full: true), at: centre)
        var gone: [SIMD2<Float>] = [], drawn = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x - centre.x) < 250, abs(middle.z - centre.z) < 330 else { continue }
            if builder.underLandmark(middle) || builder.underLandmark(outline: ring) {
                gone.append(SIMD2(middle.x - centre.x, centre.z - middle.z))
                continue
            }
            drawn += 1
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) { neighbour = min(neighbour, Self.apart(edges, a, b)) }
        }
        let ground = try KansaiRailwaysTests.ground()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var street = Float.infinity
        for road in map.groundRoads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                street = min(street, Self.apart(edges, Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z))) - half)
            }
        }
        print("DECISION-2081 not drawn \(gone), \(drawn) drawn, the nearest \(neighbour) m away, the nearest street's edge \(street) m")
        XCTAssertEqual(gone.count, 2, "way 265185402 and way 823662823, and no neighbour")
        XCTAssertGreaterThan(drawn, 200)
        XCTAssertGreaterThan(neighbour, 3)
        XCTAssertGreaterThan(street, 0.2, "a street through it")
    }

    // MARK: -

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    fileprivate static func shift() throws -> (east: Float, north: Float) {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try KansaiRailwaysTests.ground())))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The model's edges on the ground, each once.
    private static func edges(_ model: LandmarkMesh, at centre: Map3DPoint) -> [(Map3DPoint, Map3DPoint)] {
        var seen = Set<[Int32]>(), edges: [(Map3DPoint, Map3DPoint)] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            for (a, b) in [(t[0], t[1]), (t[1], t[2]), (t[2], t[0])] {
                let ends = [[a.x, a.y], [b.x, b.y]].map { $0.map { Int32(($0 * 100).rounded()) } }.sorted { $0.lexicographicallyPrecedes($1) }
                guard ends[0] != ends[1], seen.insert(ends.flatMap { $0 }).inserted else { continue }
                edges.append((Map3DPoint(centre.x + a.x, 0, centre.z - a.y), Map3DPoint(centre.x + b.x, 0, centre.z - b.y)))
            }
        }
        return edges
    }

    /// How far `a` to `b` is from the nearest of `edges` on the ground, 0
    /// where it crosses one.
    private static func apart(_ edges: [(Map3DPoint, Map3DPoint)], _ a: Map3DPoint, _ b: Map3DPoint) -> Float {
        func side(_ p: Map3DPoint, _ q: Map3DPoint, _ r: Map3DPoint) -> Float { (q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x) }
        var least = Float.infinity
        for (c, d) in edges {
            // Too far off to matter: 40 m between their boxes.
            guard max(min(a.x, b.x) - max(c.x, d.x), min(c.x, d.x) - max(a.x, b.x)) < 40,
                  max(min(a.z, b.z) - max(c.z, d.z), min(c.z, d.z) - max(a.z, b.z)) < 40 else { continue }
            if side(a, b, c) * side(a, b, d) < 0, side(c, d, a) * side(c, d, b) < 0 { return 0 }
            least = min(least, Map3DScene.Builder.distance(a, c, d), Map3DScene.Builder.distance(b, c, d),
                        Map3DScene.Builder.distance(c, a, b), Map3DScene.Builder.distance(d, a, b))
        }
        return least
    }
}

/// Its line bought, with the checks of Kansai's other stations.
extension Map3DKansaiStationsTests {
    /// With the Shinkansen bought, on the real ground and on flat ground, it
    /// stands where it was surveyed, its rails on the drawn ones, the game's
    /// own station and platforms left out. Its foot is 3 m under its plazas
    /// by design (`testItStandsOnTheGroundWhereverTheGameBegan` holds the
    /// ground at its entrances), so the ground is held to its sink. Three of the game's four tracks
    /// lie between its two Shinkansen platforms; the fourth, 6 m further
    /// east, runs through the eastern one (番線 11), whose room is cut out.
    func testMaibaraStandsOverTheTokaidoShinkansen() throws {
        typealias M = Map3DMaibaraStationTests
        for flat in [false, true] {
            let m = try verify(M.landmark, over: "米原", buying: M.shinkansen, flat: flat, sinking: M.landmark.sink)
            let place = m.place, name = flat ? "flat" : "real ground"
            XCTAssertNotNil(place.rails, name)
            XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "\(name): moved off its tracks")
            XCTAssertLessThan(place.share, 0.07, name)
            // The tracks' middles where they pass its middle, across the
            // corridor between the platforms' edges (17.5 m).
            let shift = try M.shift()
            var across = Set<Float>()
            for stretch in place.room.stretches where stretch.half == Map3DScene.Builder.stationCarHalf {
                let ends = [stretch.a, stretch.b].map { end -> (along: Float, across: Float) in
                    let east = end.x - place.centre.x + shift.east, north = place.centre.z - end.z + shift.north
                    return (east * sin(M.bearing) + north * cos(M.bearing), east * cos(M.bearing) - north * sin(M.bearing))
                }
                guard (ends[0].along < 0) != (ends[1].along < 0) else { continue }
                let share = ends[0].along / (ends[0].along - ends[1].along)
                across.insert(ends[0].across + (ends[1].across - ends[0].across) * share)
            }
            let tracks = across.sorted()
            print("DECISION-2081 \(name): tracks \(tracks) m across, between platform edges at -42.6 and -25.1 m")
            XCTAssertEqual(tracks.count, 4, name)
            for track in tracks.dropLast() {
                XCTAssertGreaterThan(track - Map3DScene.Builder.stationCarHalf, -42.6, "\(name): into the western platform")
                XCTAssertLessThan(track + Map3DScene.Builder.stationCarHalf, -25.1, "\(name): into the eastern platform")
            }
        }
    }
}
