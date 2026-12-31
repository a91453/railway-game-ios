@testable import GameCore
@testable import GamePresentation
import Map3DMeshData
import XCTest

/// Decision 1891: the raised concourse and its 40 m bridge
/// (``Map3DStationHubKit``) beside Taiwan's big stations expanded to a
/// hall: their models, which stations have them, and what they keep clear
/// of.
final class Map3DStationHubKitTests: XCTestCase {
    typealias Kit = Map3DStationHubKit

    // MARK: The models

    /// The four meshes are their GLBs' triangles, none lost, the far ones
    /// under half the near ones and as big; in ``Map3DPalette``'s colours.
    func testTheFourMeshes() throws {
        XCTAssertEqual(Map3DMeshData.Map3DStationHubKitMesh.encoded.count, 4)
        for (piece, near, far) in [(Kit.Piece.concourse, 1_328, 416), (.skybridge, 568, 220)] {
            XCTAssertEqual(Kit.triangleCount(piece), near)
            XCTAssertLessThan(Float(far), Float(near) * 0.5)
            for (isFar, triangles) in [(false, near), (true, far)] {
                let model = try XCTUnwrap(Kit.model(piece, far: isFar), "\(piece) \(isFar)")
                XCTAssertEqual((model.shell.vertices.count + model.roof.vertices.count) / 3, triangles)
                let low = model.shell.minimum, high = model.shell.maximum
                XCTAssertEqual(high.x - low.x, piece.length, accuracy: 0.02)
                XCTAssertEqual(high.y - low.y, piece.width, accuracy: 0.02)
                XCTAssertEqual(high.x + low.x, 0, accuracy: 0.02)
                XCTAssertEqual(high.y + low.y, 0, accuracy: 0.02)
                XCTAssertEqual(low.z, -Kit.footing, accuracy: 0.01)
                XCTAssertEqual(model.roof.maximum.z, piece.height, accuracy: 0.02)
            }
        }
        let palette = Set(Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles()).map { Map3DColor.rgb(UInt32($0, radix: 16)!) })
        XCTAssertTrue(palette.isSuperset(of: Kit.palette))
        XCTAssertEqual(Set(Kit.palette).count, Kit.palette.count)
    }

    /// The roof comes off whole: only its own colour, over all else inside.
    func testTheRoofComesOff() throws {
        for (piece, far, roof) in [(Kit.Piece.concourse, false, 28), (.concourse, true, 12), (.skybridge, false, 16), (.skybridge, true, 16)] {
            let model = try XCTUnwrap(Kit.model(piece, far: far))
            XCTAssertEqual(model.roof.vertices.count / 3, roof)
            XCTAssertEqual(Set(model.roof.vertices.map(\.color)), [Kit.palette[Kit.roofSlot]])
            XCTAssertFalse(model.shell.vertices.contains { $0.color == Kit.palette[Kit.roofSlot] })
            XCTAssertGreaterThan(model.roof.minimum.z, Kit.underside + 4)
        }
    }

    /// The bridge's middle 30 m is clear up to its floor, its feet are where
    /// ``Map3DStationHubKit/pier`` says; the concourse's columns are within
    /// its own ground, so what is kept clear of that is clear of them.
    func testWhatStandsOnTheGround() throws {
        for far in [false, true] {
            let bridge = try XCTUnwrap(Kit.model(.skybridge, far: far)).shell
            for start in stride(from: 0, to: bridge.vertices.count, by: 3) {
                let face = bridge.vertices[start..<start + 3]
                guard face.contains(where: { $0.z < Kit.underside - 0.01 }) else { continue }
                XCTAssertTrue(face.allSatisfy { abs(abs($0.x) - Kit.pier.out) <= Kit.pier.length / 2 + 0.01 && abs($0.y) <= Kit.pier.width / 2 + 0.01 })
            }
            XCTAssertGreaterThan(Kit.pier.out - Kit.pier.length / 2, Kit.clearSpan / 2)
            // The two pieces' floors meet 18 m from the concourse's middle.
            XCTAssertEqual(Kit.spacing - Kit.Piece.skybridge.length / 2, Kit.Piece.concourse.length / 2, accuracy: 0.1)
        }
    }

    // MARK: Which stations

    /// A world round `latitude`, `longitude` with a line of three stations,
    /// the middle one there, expanded as `expansion` says, and the scene
    /// round it up to its stations. With `studied`, the real station's
    /// exterior study may stand for it, as in the game.
    private func built(_ latitude: Double, _ longitude: Double, expansion: StationExpansion? = .hall, studied: Bool = false) throws -> Map3DScene.Builder {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
        let start = GameWorld.newGame(anchor: anchor), frame = try XCTUnwrap(RealWorldFrame(world: start))
        let at = frame.worldPosition(latitude: latitude, longitude: longitude), across = 2_000 * WorldCoordinate.unitsPerMetre
        let middle = PlanPoint(x: Int64(at.x), y: Int64(at.y))
        var world = try newGameLine(through: [PlanPoint(x: middle.x - across, y: middle.y), middle, PlanPoint(x: middle.x + across, y: middle.y)], in: start)
        for index in world.stations.indices where !world.stations[index].isDepot { world.setStationExpansion(expansion, at: index) }
        let reach = 700 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
        var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(), region: region, world: world)
        if !studied { builder.studyRegion = WorldRegion(minX: 0, minY: 0, maxX: 1, maxY: 1) }
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        if studied { _ = builder.addStationExteriors(snapshot, frame: frame) }
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return builder
    }

    /// Hualien's: a big station's building from the kit, expanded to a hall.
    func testABigStationExpandedToAHallHasOne() throws {
        var hall = try built(23.9928, 121.6009)
        XCTAssertEqual(hall.state.stations.bigStations.count, 1)
        XCTAssertEqual(hall.hubHouses(hall.world.railwaySnapshot()).count, 1)
        XCTAssertFalse(hall.addStationHubKit(hall.world.railwaySnapshot(), clearOf: []).isEmpty)

        for expansion in [StationExpansion.concourse, nil] {
            var other = try built(23.9928, 121.6009, expansion: expansion)
            XCTAssertEqual(other.state.stations.bigStations.count, 1)
            XCTAssertTrue(other.addStationHubKit(other.world.railwaySnapshot(), clearOf: []).isEmpty, "\(String(describing: expansion))")
        }
    }

    /// Beside a real station's exterior study too, expanded to a hall: 10 m
    /// and the expansion's wings from the real building, which stays as it
    /// was; on the cells only that building has, on no other's.
    func testBesideTheRealBuildings() throws {
        var real = try built(23.9928, 121.6009, studied: true)
        XCTAssertFalse(real.state.stations.studiedStations.isEmpty)
        XCTAssertTrue(real.state.stations.bigStations.isEmpty)
        let snapshot = real.world.railwaySnapshot(), houses = real.hubHouses(snapshot)
        XCTAssertEqual(houses.count, 1)
        let house = try XCTUnwrap(houses.first)
        XCTAssertFalse(house.studied.isEmpty)
        let own = house.studied.reduce(into: Set<Map3DScene.ChunkKey>()) { $0.formUnion(real.cells(under: $1)) }
        let place = try XCTUnwrap(real.hubPlace(beside: house, clearOf: own))
        for ring in place.outlines {
            for building in house.studied { XCTAssertGreaterThanOrEqual(Kit.distance(of: ring, to: building), Kit.studyClearance) }
        }
        try assertClear(real, place)
        let everywhere = place.outlines.reduce(into: Set<Map3DScene.ChunkKey>()) { $0.formUnion(real.cells(under: $1)) }.subtracting(own)
        if !everywhere.isEmpty { XCTAssertNotEqual(real.hubPlace(beside: house, clearOf: own.union(everywhere))?.concourses.first, place.concourses.first) }

        let near = real.ownColourNear.mapValues(\.vertices), far = real.ownColourFar.mapValues(\.vertices)
        XCTAssertFalse(real.addStationHubKit(snapshot, clearOf: own).isEmpty)
        XCTAssertEqual(real.ownColourNear.mapValues(\.vertices), near)
        XCTAssertEqual(real.ownColourFar.mapValues(\.vertices), far)
        for expansion in [StationExpansion.concourse, nil] {
            var other = try built(23.9928, 121.6009, expansion: expansion, studied: true)
            XCTAssertTrue(other.addStationHubKit(other.world.railwaySnapshot(), clearOf: []).isEmpty)
        }
    }

    /// Decision 2388: none at a big station drawn as a model of its own:
    /// Hsinchu's, Chiayi's and Tainan's studio stations, Taichung's old
    /// station, and the stations under a landmark; with their exterior
    /// study or without.
    func testNoneAtAStationWithAModelOfItsOwn() throws {
        for (name, latitude, longitude) in [("Hsinchu", 24.8016, 120.9717), ("Chiayi", 23.4791, 120.4411), ("Tainan", 22.9971, 120.2126),
                                            ("Taichung", 24.1373, 120.6867)] {
            for studied in [false, true] {
                var own = try built(latitude, longitude, studied: studied)
                XCTAssertTrue(own.hubHouses(own.world.railwaySnapshot()).isEmpty, "\(name) \(studied)")
                XCTAssertTrue(own.addStationHubKit(own.world.railwaySnapshot(), clearOf: []).isEmpty, "\(name) \(studied)")
            }
        }
        // And where a landmark stands over a station that had one.
        var hall = try built(23.9928, 121.6009)
        XCTAssertEqual(hall.hubHouses(hall.world.railwaySnapshot()).count, 1)
        hall.state.stations.underStationLandmarks = Set(hall.world.stations.map(\.id))
        XCTAssertTrue(hall.hubHouses(hall.world.railwaySnapshot()).isEmpty)
    }

    /// None at Minquan West Road (no big station), in Hong Kong, in
    /// Japan or in Finland; nor at the two stations that are landmarks: at Taipei the
    /// kit's building stands where the landmark does not, at Kaohsiung the
    /// canopy stands over the platforms and there is none (decision 2003).
    func testNoneAtOtherStations() throws {
        for (name, latitude, longitude, kit) in [("Taipei", 25.0478, 121.5170, 1), ("Kaohsiung", 22.6394, 120.3024, 0)] {
            var landmark = try built(latitude, longitude)
            XCTAssertEqual(landmark.state.stations.bigStations.count, kit, name)
            XCTAssertTrue(landmark.hubHouses(landmark.world.railwaySnapshot()).isEmpty, name)
        }
        for (name, latitude, longitude) in [("Minquan West Road", 25.0626, 121.5193), ("Hong Kong", 22.3030, 114.1810), ("Hannan", 34.3580, 135.2390),
                                            ("Fukuoka", 33.5897, 130.4207), ("Rovaniemi", 66.4980, 25.7080)] {
            var other = try built(latitude, longitude)
            XCTAssertTrue(other.addStationHubKit(other.world.railwaySnapshot(), clearOf: []).isEmpty, name)
            // Nor with a big station's building set there by hand.
            guard name != "Minquan West Road" else { continue }
            other.state.stations.bigStations = [(Map3DPoint(0, 0, 25), Map3DPoint(0, 0, 1), 30)]
            other.state.stations.stationFronts = [(Map3DPoint(0, 0, 25), Map3DPoint(0, 0, 1), 30, 80, 10, true, [])]
            XCTAssertTrue(other.hubHouses(other.world.railwaySnapshot()).isEmpty, name)
        }
    }

    // MARK: Where

    /// A builder with a track along x at z 0 and a building beside it, 30 m
    /// deep and 80 m wide, its back at z 10, its front away from the track.
    private func builder(road: Float? = nil, half: Float = 6) -> Map3DScene.Builder {
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                                         world: GameWorld.newGame())
        builder.state.track.trackLines = [([Map3DPoint(-300, Map3DScene.railLift, 0), Map3DPoint(300, Map3DScene.railLift, 0)], .surface)]
        builder.state.stations.houseFootprints = [[Map3DPoint(-40, 0, 10), Map3DPoint(40, 0, 10), Map3DPoint(40, 0, 40), Map3DPoint(-40, 0, 40)]]
        if let road { builder.state.baseMap.roadLines = [([Map3DPoint(road, 0, -400), Map3DPoint(road, 0, 400)], half)] }
        return builder
    }

    private let house = Map3DStationHubKit.House(centre: Map3DPoint(0, 0, 25), forward: Map3DPoint(0, 0, 1), depth: 30, wide: 80)
    /// The middle of the bridge on the building's +x side.
    private var bridgeAt: Float { 40 + Kit.gap + Kit.Piece.concourse.length / 2 + Kit.spacing }

    /// With no road or track to cross: one concourse against the building,
    /// its back in line with the building's.
    func testAloneBesideTheBuilding() throws {
        var b = builder()
        let place = try XCTUnwrap(b.hubPlace(beside: house, clearOf: []))
        XCTAssertNil(place.bridge)
        XCTAssertEqual(place.concourses.count, 1)
        XCTAssertEqual(abs(place.concourses[0].x), bridgeAt - Kit.spacing, accuracy: 0.01)
        XCTAssertEqual(place.concourses[0].z, 10 + Kit.Piece.concourse.width / 2, accuracy: 0.01)
        XCTAssertEqual(abs(place.along.x), 1, accuracy: 0.001)
        XCTAssertEqual(place.triangles, 1_328)
    }

    /// Over a road beside it: the bridge 38 m from each concourse, its piers
    /// half the road's width and a metre from its middle; none over a road
    /// too wide for them, on a deck, or with no room beyond it.
    func testTheBridgeGoesOverARoad() throws {
        var b = builder(road: bridgeAt)
        let place = try XCTUnwrap(b.hubPlace(beside: house, clearOf: []))
        let bridge = try XCTUnwrap(place.bridge)
        XCTAssertEqual(bridge.x, bridgeAt, accuracy: 0.01)
        for (at, out) in zip(place.concourses, [-Kit.spacing, Kit.spacing]) { XCTAssertEqual(at.x, bridgeAt + out, accuracy: 0.01) }
        XCTAssertEqual(place.triangles, 2 * 1_328 + 568)
        let road = b.state.baseMap.roadLines[0]
        for ring in Kit.piers(centre: bridge, along: place.along) + place.concourses.map({ Kit.outline(.concourse, centre: $0, along: place.along) }) {
            XCTAssertGreaterThanOrEqual(Kit.distance(of: ring, from: road.points[0], road.points[1]), road.half + 1)
        }

        var wide = builder(road: bridgeAt, half: 15.5)
        XCTAssertNil(try XCTUnwrap(wide.hubPlace(beside: house, clearOf: [])).bridge)
        var deck = builder(road: bridgeAt)
        deck.state.baseMap.roadDecks = [true]
        XCTAssertNil(try XCTUnwrap(deck.hubPlace(beside: house, clearOf: [])).bridge)
        var full = builder(road: bridgeAt)
        full.state.stations.houseFootprints.append(Map3DMesh.footprint(centre: Map3DPoint(bridgeAt + Kit.spacing, 0, 20), forward: Map3DPoint(1, 0, 0),
                                                                      length: 10, width: 10))
        XCTAssertNil(try XCTUnwrap(full.hubPlace(beside: house, clearOf: [])).bridge)
    }

    /// Over track beside it: raised until its floor is 6.5 m over the rails,
    /// its piers and the concourses 4 m from them; not over a viaduct, nor a
    /// platform.
    func testTheBridgeGoesOverTrack() throws {
        func crossing(at height: Float) -> Map3DScene.Builder {
            var b = builder()
            b.state.track.trackLines.append(([Map3DPoint(bridgeAt - 4, height, -300), Map3DPoint(bridgeAt - 4, height, 300)], .surface))
            return b
        }
        var b = crossing(at: Map3DScene.railLift)
        let place = try XCTUnwrap(b.hubPlace(beside: house, clearOf: []))
        XCTAssertNotNil(place.bridge)
        XCTAssertEqual(place.floor + Kit.underside, Map3DScene.railLift + Kit.overRails, accuracy: 0.001)
        XCTAssertLessThanOrEqual(place.floor - place.low, Kit.mostRaised)
        try assertClear(b, place)

        var viaduct = crossing(at: 9)
        XCTAssertNil(try XCTUnwrap(viaduct.hubPlace(beside: house, clearOf: [])).bridge)
        var platform = crossing(at: Map3DScene.railLift)
        platform.state.platforms.laidPlatforms = [.init(station: StationID(rawValue: 1), line: [Map3DPoint(bridgeAt - 4, 1, -80), Map3DPoint(bridgeAt - 4, 1, 80)],
                                                        offset: 3, width: 4, structure: .surface)]
        XCTAssertNil(try XCTUnwrap(platform.hubPlace(beside: house, clearOf: [])).bridge)
    }

    /// Every part standing on the ground of `place` 4 m from each track.
    private func assertClear(_ b: Map3DScene.Builder, _ place: Kit.Place, line: UInt = #line) throws {
        let rings = place.concourses.map { Kit.outline(.concourse, centre: $0, along: place.along) }
            + (place.bridge.map { Kit.piers(centre: $0, along: place.along) } ?? [])
        for track in b.state.track.trackLines {
            for (p, q) in zip(track.points, track.points.dropFirst()) {
                for ring in rings { XCTAssertGreaterThanOrEqual(Kit.distance(of: ring, from: p, q), Kit.trackClearance, line: line) }
            }
        }
    }

    /// Track running close behind the building: the concourse stands farther
    /// out, 4 m from it, the real lines' too; none where track runs through
    /// both sides.
    func testTheConcourseKeepsClearOfTrack() throws {
        for real in [false, true] {
            var b = builder()
            let near = [Map3DPoint(-300, 0.85, 6.5), Map3DPoint(300, 0.85, 6.5)]
            if real { b.state.realTrains.realTrackLines = [near] } else { b.state.track.trackLines.append((near, .surface)) }
            let place = try XCTUnwrap(b.hubPlace(beside: house, clearOf: []))
            XCTAssertEqual(place.concourses[0].z, 11 + Kit.Piece.concourse.width / 2, accuracy: 0.01)
            try assertClear(b, place)
        }
        var through = builder()
        through.state.track.trackLines.append(([Map3DPoint(-300, 0.85, 25), Map3DPoint(300, 0.85, 25)], .surface))
        XCTAssertNil(through.hubPlace(beside: house, clearOf: []))
        // Under the ground it is in no one's way.
        through.state.track.trackLines[1].kind = .tunnel
        XCTAssertNotNil(through.hubPlace(beside: house, clearOf: []))
    }

    /// Track on a viaduct is wider than its rails: 8 m from that.
    func testTheConcourseKeepsFartherFromAViaduct() throws {
        for (height, out) in [(Map3DScene.railLift, Float(11)), (9, 15)] {
            var b = builder()
            b.state.track.trackLines.append(([Map3DPoint(-300, height, 6.5), Map3DPoint(300, height, 6.5)], .surface))
            let place = try XCTUnwrap(b.hubPlace(beside: house, clearOf: []))
            XCTAssertEqual(place.concourses[0].z, out + Kit.Piece.concourse.width / 2, accuracy: 0.01)
        }
    }

    /// Two metres from an underground station's exit, and on no cell taken.
    func testTheConcourseKeepsClearOfExitsAndTakenCells() throws {
        var b = builder()
        let first = try XCTUnwrap(b.hubPlace(beside: house, clearOf: []))
        let centre = first.concourses[0], out = centre.z + Kit.Piece.concourse.width / 2
        func exit(_ z: Float) -> Map3DScene.Builder.UndergroundState.PlannedExit {
            .init(point: Map3DPoint(centre.x, 0, z), forward: Map3DPoint(1, 0, 0), depth: 6, skirtDrop: 0, entryDrop: 0)
        }
        // The exit's pavilion reaches a metre either side of it.
        b.state.underground.exits = [StationID(rawValue: 1): [exit(out + 1 + Kit.exitClearance + 0.1)]]
        XCTAssertEqual(b.hubPlace(beside: house, clearOf: [])?.concourses[0].x, centre.x)
        b.state.underground.exits = [StationID(rawValue: 1): [exit(out + 1 + Kit.exitClearance - 0.1)]]
        XCTAssertEqual(try XCTUnwrap(b.hubPlace(beside: house, clearOf: [])?.concourses[0].x), -centre.x, accuracy: 0.01)

        let taken = b.cells(under: Kit.outline(.concourse, centre: centre, along: first.along))
        let other = b.cells(under: Kit.outline(.concourse, centre: Map3DPoint(-centre.x, 0, centre.z), along: first.along))
        b.state.underground.exits = [:]
        XCTAssertNil(b.hubPlace(beside: house, clearOf: taken.union(other)))
    }

    // MARK: In the scene

    /// Close up the near models, far off the far ones; within the scene's
    /// triangles; a second one off the first.
    func testDrawnNearAndFar() throws {
        var b = try built(23.9928, 121.6009)
        func triangles(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Int { meshes.values.reduce(0) { $0 + $1.triangleCount } }
        let near = triangles(b.nearMeshes), far = triangles(b.farMeshes)
        let house = try XCTUnwrap(b.hubHouses(b.world.railwaySnapshot()).first)
        _ = b.addStationHubKit(b.world.railwaySnapshot(), clearOf: [])
        let own = triangles(b.nearMeshes) - near
        XCTAssertGreaterThanOrEqual(own, 1_328)
        XCTAssertLessThanOrEqual(own, Kit.triangles)
        XCTAssertGreaterThanOrEqual(triangles(b.farMeshes) - far, 416)
        XCTAssertLessThan(triangles(b.farMeshes) - far, own / 2)
        // A second one keeps off the first.
        let first = b.state.stations.houseFootprints.count
        let second = b.hubPlace(beside: house, clearOf: [])
        for ring in second?.outlines ?? [] {
            for other in b.state.stations.houseFootprints.prefix(first) { XCTAssertGreaterThan(Kit.distance(of: ring, to: other), 0) }
        }
    }

    /// No more in a scene than its triangles allow: of ten buildings, the
    /// first nine a concourse each.
    func testTheScenesTriangles() {
        var b = builder()
        b.state.stations.houseFootprints = []
        let houses = (0..<10).map { Kit.House(centre: Map3DPoint(Float($0) * 200 - 900, 0, 125), forward: Map3DPoint(0, 0, 1), depth: 30, wide: 80) }
        _ = b.addStationHubs(beside: houses, clearOf: [])
        let own = b.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
        XCTAssertEqual(own, 9 * 1_328)
        XCTAssertLessThanOrEqual(own, Kit.triangles)
    }
}
