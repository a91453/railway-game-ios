import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1290: Hong Kong International Airport's ten terminal and
/// tower landmarks (``Map3DHKAirport``) on the `hongkong` map.
final class Map3DHKAirportTests: XCTestCase {
    /// Where the studio built each one (revision 2's `summary.json`): its
    /// anchor, metres east and north of the studio's one origin, and its
    /// footprint's middle, centimetres east and north of that anchor
    /// (`glb_to_swift.py --centre`'s shift).
    static let studio: [String: (east: Double, north: Double, middleEast: Double, middleNorth: Double)] = [
        "hk-airport-t1-east-hall": (-178.4534, -42.8792, -24, -76),
        "hk-airport-t1-north-wing": (-340.739, 207.3288, -350, -56),
        "hk-airport-t1-south-wing": (-148.1877, -340.7146, -257, -241),
        "hk-airport-t1-spine": (-619.9992, -200.8364, 0, 54),
        "hk-airport-t1-nw-wing": (-1170.3327, -168.3434, -170, 131),
        "hk-airport-t1-sw-wing": (-1050.7734, -512.6275, -165, -234),
        "hk-airport-north-satellite": (-586.8604, 43.0574, -71, -256),
        "hk-airport-midfield-north": (-1969.3106, -507.4848, 237, -348),
        "hk-airport-midfield-south": (-1887.5344, -844.5262, 3214, -60),
        "hk-airport-atc-tower": (-1557.6288, -599.7854, 1369, -1389),
    ]
    /// The studio's origin, which its anchors are measured from.
    static let origin = (latitude: 22.3158712, longitude: 113.9365583)

    static func world() throws -> (world: GameWorld, ground: OverseasGround, frame: RealWorldFrame) {
        let ground = try HongKongMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        return (world, ground, try XCTUnwrap(RealWorldFrame(world: world)))
    }

    /// The ten are the registry's, on Hong Kong's map, their glass the four
    /// glass colours they use.
    func testTheTenAreRegistered() {
        XCTAssertEqual(Set(Map3DHKAirport.all.map(\.id)), Set(Self.studio.keys))
        let glass: Set<UInt32> = [Map3DPalette.commPanelGlass, Map3DPalette.paneSky, Map3DPalette.gymGreen, Map3DPalette.taipeiTempleRidgeGreen]
        var used = Set<UInt32>()
        for landmark in Map3DHKAirport.all {
            XCTAssertNotNil(Map3DLandmarkRegistry.registration(landmark.id), landmark.id)
            XCTAssertEqual(landmark.map, "hongkong")
            XCTAssertEqual(Set(landmark.glass.map { landmark.palette[$0] }), Set(landmark.palette.filter(glass.contains)), landmark.id)
            used.formUnion(landmark.glass.map { landmark.palette[$0] })
        }
        XCTAssertEqual(used, glass)
    }

    /// Each stands where the studio built it, within a centimetre: its
    /// middle, laid by the map's frame, is as many metres east and north
    /// of the studio's origin as the studio put it. So the seams between
    /// them close as they did in the studio. (Its own latitudes took the
    /// metre at 22.3193°, where the map's frame takes it at its anchor's,
    /// 22.3543°: 0.025% shorter, the Midfield Concourse's two parts 9 cm
    /// into each other.)
    func testTheyStandWhereTheStudioBuiltThem() throws {
        let frame = try Self.world().frame
        XCTAssertEqual(frame.anchor.latitudeDegrees, 22.3543496, accuracy: 0.0000001, "the map's frame these were laid by")
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        for landmark in Map3DHKAirport.all {
            let studio = try XCTUnwrap(Self.studio[landmark.id])
            let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let east = (middle.x - origin.x) / metre - studio.east - studio.middleEast / 100
            let north = -(middle.y - origin.y) / metre - studio.north - studio.middleNorth / 100
            XCTAssertLessThan(hypot(east, north), 0.01, "\(landmark.id): \(east) m east, \(north) m north")
        }
    }

    /// The Midfield Concourse's two parts meet: the north part's south end
    /// and the south part's north end, laid on the map, are within a
    /// centimetre of each other, the near and far models alike.
    func testTheMidfieldConcoursesSeamIsClosed() throws {
        let frame = try Self.world().frame
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let north = Map3DHKAirport.midfieldNorth, south = Map3DHKAirport.midfieldSouth
        let northAt = frame.worldPosition(latitude: north.latitude, longitude: north.longitude)
        let southAt = frame.worldPosition(latitude: south.latitude, longitude: south.longitude)
        for full in [true, false] {
            let northEnd = try XCTUnwrap(north.model(full: full).vertices.map(\.y).min())
            let southEnd = try XCTUnwrap(south.model(full: full).vertices.map(\.y).max())
            // Metres north of the north part's middle.
            let gap = Double(northEnd) - (Double(southEnd) - (southAt.y - northAt.y) / metre)
            XCTAssertEqual(gap, 0, accuracy: 0.01, "full \(full)")
        }
    }

    /// At the airport: all ten stand, on one floor on the airfield's level
    /// ground, none on a base of its own; the map's 40 m tower is not drawn where Hong Kong's
    /// own stands; and no building of the map's outlines is drawn where
    /// they stand.
    func testTheyStandAtTheAirportInPlaceOfTheMapsOwn() throws {
        let (world, ground, frame) = try Self.world()
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let places = Map3DHKAirport.all.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
        let reach = 600 * metre
        let region = WorldRegion(minX: places.map(\.x).min()! - reach, minY: places.map(\.y).min()! - reach,
                                 maxX: places.map(\.x).max()! + reach, maxY: places.map(\.y).max()! + reach)
        let centre = (x: (region.minX + region.maxX) / 2, y: (region.minY + region.maxY) / 2)
        var builder = Map3DScene.Builder(originX: centre.x, originY: centre.y, region: region, world: world, heights: ground.heights)
        let airfields = try RealAirfields(data: Data(contentsOf: Map3DLandmarkRegistryTests.root
                .appendingPathComponent("RailwayGameApp/Resources/MapPacks/hongkong/airfields.json")))
        // As the game lays them: the airfields' ground level first.
        builder.levelGround(under: world.railwaySnapshot())
        builder.fixAirfields(airfields, frame: frame, under: world.railwaySnapshot())
        builder.addAirfields(airfields, frame: frame)
        // The map's tower, decision 698's 40 m one, is not drawn there.
        let tower = try XCTUnwrap(airfields.fields.first { $0.icao == "VHHH" }?.towers.first)
        let towerAt = frame.worldPosition(latitude: tower.at.latitude, longitude: tower.at.longitude)
        let towerPoint = builder.point(x: towerAt.x, y: towerAt.y, height: 0)
        let foot = builder.drawnGround(x: towerPoint.x, z: towerPoint.z)
        let tall = builder.nearMeshes.values.reduce(0) { count, mesh in
            count + mesh.vertices.filter { hypot($0.x - towerPoint.x, $0.z - towerPoint.z) < 20 && $0.y > foot + 15 }.count
        }
        XCTAssertEqual(tall, 0, "the map's own tower")
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(Set(Map3DHKAirport.all.map(\.id)).isSubset(of: built), "\(Set(Map3DHKAirport.all.map(\.id)).subtracting(built).sorted())")
        // On one floor, the airfield's ground under their foot within half a
        // metre of it, on no base of their own.
        for landmark in Map3DHKAirport.all {
            let placed = try XCTUnwrap(builder.state.landmarks.placedGround[landmark.id], landmark.id)
            XCTAssertEqual(placed, Map3DHKAirport.floor, accuracy: 0.05, landmark.id)
            let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let centre = builder.point(x: at.x, y: at.y, height: 0)
            let model = landmark.model(full: true)
            // The east hall's landside half, 75 m or more in from its back
            // across its body (turned 20° west of north), stands against
            // the departures forecourt.
            let landside: (Map3DVertex) -> Bool = { landmark.id == Map3DHKAirport.eastHall.id && $0.x * 0.940 + $0.y * 0.342 > 75 }
            let feet = model.vertices.filter { $0.z < 0.5 && !landside($0) }
            let grounds = feet.map { builder.drawnGround(x: centre.x + $0.x, z: centre.z - $0.y) }
            XCTAssertLessThan(abs(try XCTUnwrap(grounds.max()) - placed), 0.5, "\(landmark.id): sunk")
            XCTAssertLessThan(abs(try XCTUnwrap(grounds.min()) - placed), 0.5, "\(landmark.id): floating")
            XCTAssertTrue(landmark.plinth == nil && !landmark.takesDefaultPlinth, landmark.id)
        }
        // The map's outlines where they stand are not drawn: none of them
        // covers 100 m² or more of a landmark's plan.
        let footprints = Map3DFootprints(tiles: try HongKongBuildingsTests.tiles(), frame: frame, region: region)
        var overlaps: [String] = []
        var suppressed = 0
        for building in footprints.buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = (x: outline.reduce(0) { $0 + $1.x } / Double(outline.count), y: outline.reduce(0) { $0 + $1.y } / Double(outline.count))
            let spot = builder.point(x: middle.x, y: middle.y, height: 0)
            let replaced = builder.state.landmarks.replacedPlots.contains { $0.minX <= spot.x && spot.x <= $0.maxX && $0.minZ <= spot.z && spot.z <= $0.maxZ }
            guard !builder.underLandmark(spot), !builder.underLandmark(outline: ring), !replaced else {
                if replaced || abs(Map3DScene.Builder.signedArea(ring)) >= 1_000 { suppressed += 1 }
                continue
            }
            let xs = ring.map(\.x), zs = ring.map(\.z)
            var covered = 0
            for x in stride(from: xs.min()!, through: xs.max()!, by: 2) {
                for z in stride(from: zs.min()!, through: zs.max()!, by: 2) where Self.inside(x, z, ring) {
                    if builder.state.landmarks.landmarkPlans.contains(where: { $0.covers(Map3DPoint(x, 0, z)) }) { covered += 4 }
                }
            }
            if covered >= 100 {
                overlaps.append("\(builder.isTerminal(ring) ? "terminal" : "building") at \(Int(spot.x)), \(Int(-spot.z)): \(covered) m²")
            }
        }
        // 2026-12-11: 15 of the outlines are terminal halls, piers and the
        // tower's block, the rest small; 325 outlines round the airport.
        XCTAssertGreaterThan(footprints.buildings.count, 200)
        XCTAssertGreaterThanOrEqual(suppressed, 15, "the halls they stand in the place of")
        XCTAssertEqual(overlaps, [])
    }

    /// With the Tung Chung Line and the Airport Express bought, whose
    /// Airport station stands beside the east hall, all ten still stand:
    /// no track or platform runs within any one's body.
    @MainActor
    func testTheyStandWithTheAirportExpressBought() throws {
        let session = try HongKongMapTests.hongKong()
        for id in ["TCL", "AEL"] {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:\(id)" }, id)
            let offer = session.realLineOffer(for: line)
            XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")")
        }
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let places = Map3DHKAirport.all.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
        let reach = 600 * metre
        let region = WorldRegion(minX: places.map(\.x).min()! - reach, minY: places.map(\.y).min()! - reach,
                                 maxX: places.map(\.x).max()! + reach, maxY: places.map(\.y).max()! + reach)
        var builder = Map3DScene.Builder(originX: ((region.minX + region.maxX) / 2).rounded(), originY: ((region.minY + region.maxY) / 2).rounded(),
                                         region: region, world: session.world, heights: session.heights)
        let snapshot = session.world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        XCTAssertFalse(builder.state.track.trackLines.isEmpty, "the bought lines' track")
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(Set(Map3DHKAirport.all.map(\.id)).isSubset(of: built), "\(Set(Map3DHKAirport.all.map(\.id)).subtracting(built).sorted())")
    }

    static func inside(_ x: Float, _ z: Float, _ ring: [Map3DPoint]) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.z > z) != (b.z > z), x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }
}
