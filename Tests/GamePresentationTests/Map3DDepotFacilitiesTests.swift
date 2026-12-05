import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 441: a depot's maintenance shed beside its sidings, and the
/// Changhua Roundhouse's turntable, from the private reference's Railway
/// Facilities Pack 01 laid again as native recipes.
@MainActor
final class Map3DDepotFacilitiesTests: XCTestCase {
    private func triangles(_ mesh: Map3DMesh) -> Int { mesh.indices.count / 3 }

    private func triangles(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Int {
        meshes.values.reduce(0) { $0 + triangles($1) }
    }

    private func builder(_ world: GameWorld) -> Map3DScene.Builder {
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        return Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
    }

    /// The shed is the pack's 408 triangles, 36 m long (its roof 0.35 m
    /// over each end), 16 m wide and 9 m to its ridge (its vent on top);
    /// the turntable's pit 13 m round, its bridge 24 m. Far off, a box
    /// each, and the turntable's pit.
    func testTheModels() throws {
        XCTAssertEqual(triangles(Map3DDepotFacilities.shed), 408)
        let shed = try XCTUnwrap(Map3DDepotFacilities.shed.bounds)
        XCTAssertEqual(shed.min.x, -18.35, accuracy: 0.01)
        XCTAssertEqual(shed.max.x, 18.35, accuracy: 0.01)
        XCTAssertEqual(shed.max.z - shed.min.z, 16, accuracy: 0.6)
        XCTAssertEqual(shed.min.y, 0, accuracy: 0.001)
        XCTAssertEqual(shed.max.y, 9.28, accuracy: 0.05)
        XCTAssertEqual(triangles(Map3DDepotFacilities.turntable), 860)
        let turntable = try XCTUnwrap(Map3DDepotFacilities.turntable.bounds)
        XCTAssertEqual(turntable.max.x, 13, accuracy: 0.01)
        XCTAssertEqual(turntable.min.z, -13, accuracy: 0.05)
        XCTAssertEqual(turntable.min.y, 0, accuracy: 0.001)
        XCTAssertEqual(turntable.max.y, 2.48, accuracy: 0.01)
        XCTAssertEqual(triangles(Map3DDepotFacilities.shedFar), 10)
        XCTAssertEqual(triangles(Map3DDepotFacilities.turntableFar), 22)
        // Every face lit from outside: no normal pointing into the floor.
        for mesh in [Map3DDepotFacilities.shed, Map3DDepotFacilities.turntable] {
            for vertex in mesh.vertices {
                let length = (vertex.nx * vertex.nx + vertex.ny * vertex.ny + vertex.nz * vertex.nz).squareRoot()
                XCTAssertEqual(length, 1, accuracy: 0.01)
            }
        }
    }

    /// The bays open towards the end more track runs on from.
    func testTheBaysFaceTheThroat() {
        XCTAssertEqual(Map3DDepotFacilities.baysFacing(beyondStart: 12, beyondEnd: 0), -1)
        XCTAssertEqual(Map3DDepotFacilities.baysFacing(beyondStart: 0, beyondEnd: 5), 1)
        XCTAssertEqual(Map3DDepotFacilities.baysFacing(beyondStart: 3, beyondEnd: 3), -1)
    }

    /// The depot tool's yard at the east end of a line (DepotToolsTests'):
    /// its depot has the shed, not a station building, beside its
    /// sidings, clear of their track, its bays west towards the line; no
    /// stop boards or bins on its platforms. As a plain station, it has
    /// its building and they again.
    func testADepotHasItsShed() throws {
        var world = GameWorld(
            bounds: try WorldBounds(width: 65_536, height: 16_384), economy: GameEconomy(balance: 10_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .paused)
        )
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: 8_192))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 8_704)).id
        try world.addTrackPlatform(west, on: edge, from: 1_024, to: 5_120)
        let session = GameSession(world: world)
        session.selectTool(.network)
        session.setNetworkMode(.depot)
        session.tapNetwork(at: PlanPoint(x: 16_400, y: 8_200), reach: 64)
        session.addDepotYard()
        let withDepot = session.world
        let depot = try XCTUnwrap(withDepot.stations.first(where: \.isDepot))
        var plain = withDepot
        try plain.setStationDepot(depot.id, to: false)

        func built(_ world: GameWorld) -> Map3DScene.Builder {
            var builder = builder(world)
            let snapshot = world.railwaySnapshot()
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot)
            _ = builder.addStations(snapshot, frame: nil)
            builder.addPlatformProps()
            return builder
        }
        let shed = built(withDepot), house = built(plain)
        XCTAssertEqual(shed.state.stations.houseFootprints.count, 2)
        XCTAssertEqual(house.state.stations.houseFootprints.count, 2)
        // Decision 785: the depot yard kit's shed, as many 12 m bays along
        // the sidings (east–west) as fit them, two tracks wide.
        let corners = try XCTUnwrap(shed.state.stations.houseFootprints.last)
        let along = corners[0] - corners[3], across = corners[1] - corners[0]
        let sidings = try XCTUnwrap(withDepot.railwaySnapshot().platforms.filter { $0.platform.station == depot.id }
            .compactMap { Map3DStreetLife.Path($0.points.map { shed.point($0) })?.length }.max())
        let bays = Map3DDepotYardKit.bays(forSiding: sidings)
        XCTAssertGreaterThanOrEqual(bays, 3)
        XCTAssertEqual(along.length, Float(bays) * 12, accuracy: 0.01)
        XCTAssertLessThanOrEqual(along.length, sidings + 0.01)
        XCTAssertEqual(across.length, Map3DDepotYardKit.part(.shedHead, system: .taiwanRail, tracks: 2).width, accuracy: 0.01)
        // Its bays (the footprint's front) to the west, towards the line.
        XCTAssertLessThan(try XCTUnwrap(along.normalized).x, -0.99)
        // No track within it.
        let middle = corners.reduce(Map3DPoint.zero) { $0 + $1 } * 0.25
        let inside = shed.state.track.trackLines.flatMap(\.points).filter { p in
            let d = p - middle
            return abs(d.dot(along.normalized!)) < along.length / 2 - 1 && abs(d.dot(across.normalized!)) < across.length / 2 - 1
        }
        XCTAssertTrue(inside.isEmpty, "\(inside.prefix(3))")
        XCTAssertNotEqual(house.state.stations.houseFootprints.last, corners)
        // Close up, only West's platform things at the depot's world.
        XCTAssertLessThan(triangles(shed.closeMeshes), triangles(house.closeMeshes))
    }

    /// Decision 785: the shed's system is tall enough for every train its
    /// lines keep there; its bays fit the sidings, 3 to 27.
    func testTheShedFitsItsTrainsAndSidings() {
        XCTAssertEqual(Map3DDepotFacilities.system(for: []), .taiwanRail)
        XCTAssertEqual(Map3DDepotFacilities.system(for: [.apm, .apm]), .wenhu)
        XCTAssertEqual(Map3DDepotFacilities.system(for: [.apm, .c]), .lightRail)
        XCTAssertEqual(Map3DDepotFacilities.system(for: [.a, .apm]), .metro)
        XCTAssertEqual(Map3DDepotFacilities.system(for: [.a, .c]), .lightRail)
        XCTAssertEqual(Map3DDepotFacilities.system(for: [.a, TrainType(rawValue: "HSR")]), .taiwanRail)
        XCTAssertEqual(Map3DDepotFacilities.system(for: [nil]), .taiwanRail)
        XCTAssertEqual(Map3DDepotYardKit.bays(forSiding: 10), 3)
        XCTAssertEqual(Map3DDepotYardKit.bays(forSiding: 150), 12)
        XCTAssertEqual(Map3DDepotYardKit.bays(forSiding: 2_000), Map3DDepotYardKit.maxBays)
        // REVIEW-L23 P3-3: a length that is not a number, or too long for
        // an Int, is counted, not trapped on.
        XCTAssertEqual(Map3DDepotYardKit.bays(forSiding: .nan), 3)
        XCTAssertEqual(Map3DDepotYardKit.bays(forSiding: .infinity), Map3DDepotYardKit.maxBays)
        XCTAssertEqual(Map3DDepotYardKit.bays(forSiding: -.infinity), 3)
        XCTAssertEqual(Map3DDepotYardKit.bays(forSiding: .greatestFiniteMagnitude), Map3DDepotYardKit.maxBays)
        // The longest shed stays within an app model's 15,000 triangles.
        for system in Map3DDepotYardKit.System.allCases {
            let near = Map3DDepotYardKit.shedMesh(system: system, tracks: 4, bays: Map3DDepotYardKit.maxBays)
            XCTAssertLessThan(triangles(near), 15_000, system.rawValue)
            let bounds = near.bounds!
            XCTAssertEqual(bounds.max.x - bounds.min.x, Float(Map3DDepotYardKit.maxBays) * 12 + 0.7, accuracy: 0.05)
            XCTAssertEqual(bounds.min.y, 0, accuracy: 0.001)
            XCTAssertEqual(triangles(Map3DDepotYardKit.shedFarMesh(system: system, tracks: 4, bays: 5)), 10)
        }
    }

    /// MODEL_PALETTE_REVIEW §3 #2 (decision 785, later): each depot's
    /// shed is clad above its concrete dado in one of the big halls' wall
    /// colours, by its station's number; the far box's sides too.
    func testEachDepotPicksItsCladding() {
        let claddings = Map3DDepotFacilities.claddings
        XCTAssertEqual(claddings.count, 4)
        XCTAssertTrue(claddings.allSatisfy(Map3DPalette.hallWalls.contains))
        XCTAssertFalse(claddings.contains(Map3DPalette.hallWalls[3]), "brick is masonry, not cladding")
        let picked = (1...4).map { Map3DDepotFacilities.cladding(for: StationID(rawValue: $0)) }
        XCTAssertEqual(Set(picked).count, 4)
        XCTAssertEqual(Map3DDepotFacilities.cladding(for: StationID(rawValue: 7)), Map3DDepotFacilities.cladding(for: StationID(rawValue: 7)))
        XCTAssertTrue(claddings.contains(Map3DDepotFacilities.cladding(for: StationID(rawValue: -3))))
        for cladding in claddings {
            let colours = Set(Map3DDepotYardKit.shedMesh(system: .metro, tracks: 2, bays: 3, cladding: cladding).vertices.map(\.color))
            XCTAssertTrue(colours.contains(cladding))
            XCTAssertTrue(colours.contains(Map3DDepotFacilities.wall))
            for other in claddings where other != cladding { XCTAssertFalse(colours.contains(other)) }
        }
        // Far off the sides (shaded) are each cladding's own.
        let far = claddings.map { Set(Map3DDepotYardKit.shedFarMesh(system: .metro, tracks: 2, bays: 3, cladding: $0).vertices.map(\.color)) }
        XCTAssertEqual(Set(far).count, claddings.count)
    }

    /// No two faces of the shed of different colours face the same way
    /// within 5 cm of each other and overlap (the map would flicker
    /// there), flush ones included: what `tools/hk-landmarks/coplanar_check.py`
    /// counts, for the shed's faces square to its axes (all but the
    /// roof's two sides).
    func testTheShedHasNoCoplanarFacesOfTwoColours() {
        struct Face { let axis: Int, sign: Bool, plane: Float, lo: [Float], hi: [Float], color: UInt32 }
        for system in Map3DDepotYardKit.System.allCases {
            for tracks in 2...4 {
                let mesh = Map3DDepotYardKit.shedMesh(system: system, tracks: tracks, bays: 4)
                var faces: [Face] = []
                for t in stride(from: 0, to: mesh.indices.count, by: 3) {
                    let v = (0..<3).map { mesh.vertices[Int(mesh.indices[t + $0])] }
                    let p = v.map { [$0.x, $0.y, $0.z] }
                    let e1 = (0..<3).map { p[1][$0] - p[0][$0] }, e2 = (0..<3).map { p[2][$0] - p[0][$0] }
                    let n = [e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]]
                    let length = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).squareRoot()
                    guard length > 1e-6, let axis = (0..<3).first(where: { abs(n[$0]) / length > 0.999 }) else { continue }
                    let others = (0..<3).filter { $0 != axis }
                    faces.append(Face(axis: axis, sign: n[axis] > 0, plane: p[0][axis],
                                      lo: others.map { k in p.map { $0[k] }.min()! }, hi: others.map { k in p.map { $0[k] }.max()! },
                                      color: v[0].color))
                }
                var pairs = 0
                let groups = Dictionary(grouping: faces) { "\($0.axis)\($0.sign)" }
                for group in groups.values {
                    let sorted = group.sorted { $0.plane < $1.plane }
                    for i in sorted.indices {
                        var j = i + 1
                        while j < sorted.count, sorted[j].plane - sorted[i].plane < 0.05 {
                            let a = sorted[i], b = sorted[j]
                            let w = min(a.hi[0], b.hi[0]) - max(a.lo[0], b.lo[0]), h = min(a.hi[1], b.hi[1]) - max(a.lo[1], b.lo[1])
                            if a.color != b.color, w > 0.001, h > 0.001, w * h > 1e-4 { pairs += 1 }
                            j += 1
                        }
                    }
                }
                XCTAssertEqual(pairs, 0, "\(system.rawValue) \(tracks) tracks")
            }
        }
    }

    /// A new game round the Changhua Roundhouse has its turntable where
    /// it stands, its bridge towards the roundhouse; in full close by, its
    /// pit and a box far off. None in Taipei, on a map of nowhere, or
    /// where the player's track runs.
    func testTheRoundhouseTurntable() throws {
        let world = GameWorld.newGame(anchor: GeoAnchor(latitudeDegrees: 24.0857, longitudeDegrees: 120.5401)!)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let cells = builder.addRoundhouseTurntable(frame: frame)
        XCTAssertFalse(cells.isEmpty)
        // Decision 1162: and its gravel pad, a capped box.
        XCTAssertEqual(triangles(builder.nearMeshes), triangles(Map3DDepotFacilities.turntable) + 10)
        XCTAssertEqual(triangles(builder.farMeshes), triangles(Map3DDepotFacilities.turntableFar) + 10)
        let place = Map3DDepotFacilities.turntablePlace, house = Map3DDepotFacilities.roundhouse
        let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        let centre = builder.point(x: at.x, y: at.y, height: 0)
        let bounds = try XCTUnwrap(builder.nearMeshes.values.first?.bounds)
        XCTAssertEqual((bounds.min.x + bounds.max.x) / 2, centre.x, accuracy: 0.5)
        XCTAssertEqual((bounds.min.z + bounds.max.z) / 2, centre.z, accuracy: 0.5)
        // Decision 1154: on OpenStreetMap's turntable, 33.6 m from the
        // roundhouse's middle (6.64 m east, 32.91 m south).
        let toward = frame.worldPosition(latitude: house.latitude, longitude: house.longitude)
        let middle = builder.point(x: toward.x, y: toward.y, height: 0)
        XCTAssertEqual((middle - centre).length, 33.6, accuracy: 0.5)
        // The bridge's yellow plates lie along the line to the roundhouse.
        let way = try XCTUnwrap((middle - centre).normalized)
        let plates = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.platformEdge }
        XCTAssertFalse(plates.isEmpty)
        for plate in plates {
            let d = plate.position - centre
            XCTAssertGreaterThan(abs(Map3DPoint(d.x, 0, d.z).dot(way)), 11.5)
        }

        var blocked = self.builder(world)
        blocked.state.track.trackLines = [(stride(from: Float(-200), through: 200, by: 2).map { centre + Map3DPoint($0, 0, 3) }, .surface)]
        XCTAssertTrue(blocked.addRoundhouseTurntable(frame: frame).isEmpty)
        XCTAssertTrue(blocked.nearMeshes.isEmpty)

        let taipei = GameWorld.newGame(anchor: GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!)
        var far = self.builder(taipei)
        XCTAssertTrue(far.addRoundhouseTurntable(frame: try XCTUnwrap(RealWorldFrame(world: taipei))).isEmpty)
        XCTAssertNil(RealWorldFrame(world: GameWorld.newGame()))
    }

    /// The triangles each adds: printed for the decision.
    func testTheTriangleReport() {
        let kit = Map3DDepotYardKit.System.allCases.map { "\($0.rawValue) \(triangles(Map3DDepotYardKit.shedMesh(system: $0, tracks: 2, bays: 3)))–\(triangles(Map3DDepotYardKit.shedMesh(system: $0, tracks: 4, bays: Map3DDepotYardKit.maxBays)))" }
        let parts = Map3DDepotParts.Part.allCases.map { part in
            let near = (Map3DDepotParts.model(part, far: false)?.vertices.count ?? 0) / 3
            let far = (Map3DDepotParts.model(part, far: true)?.vertices.count ?? 0) / 3
            return "\(part.rawValue) \(near)/\(far)"
        }
        print("depot yard shed near \(kit.joined(separator: ", "));",
              "turntable near \(triangles(Map3DDepotFacilities.turntable)), far \(triangles(Map3DDepotFacilities.turntableFar));",
              "depot parts \(parts.joined(separator: ", "))")
    }

    /// Decision 785 (continued): the four studio depot parts
    /// (`depot-parts-2026-11/revision-2`) decode with exact triangle counts,
    /// bounds, unit normals, and palette slots, and their through-track
    /// envelopes clear trains when aligned by `trackAlignedOriginY`.
    func testTheStudioDepotParts() throws {
        let expected: [(part: Map3DDepotParts.Part, near: Int, far: Int, height: Float)] = [
            (.trainWash, 688, 324, 5.6),
            (.inspectionShed, 1180, 392, 8.1),
            (.crewDorm, 1700, 672, 12.6),
            (.trackBase, 1856, 604, 7.1),
        ]
        let palette = Set(Map3DDepotParts.meshPalette)
        for item in expected {
            let near = try XCTUnwrap(Map3DDepotParts.model(item.part, far: false), item.part.rawValue)
            let far = try XCTUnwrap(Map3DDepotParts.model(item.part, far: true), "\(item.part.rawValue)-far")
            XCTAssertEqual(near.vertices.count / 3, item.near, item.part.rawValue)
            XCTAssertEqual(far.vertices.count / 3, item.far, "\(item.part.rawValue)-far")
            XCTAssertLessThan(far.vertices.count * 2, near.vertices.count, "\(item.part.rawValue) far < half near")
            let b = item.part.planBounds
            for (tag, model) in [("near", near), ("far", far)] {
                XCTAssertEqual(model.minimum.x, b.minX, accuracy: 0.02, "\(item.part.rawValue) \(tag) minX")
                XCTAssertEqual(model.maximum.x, b.maxX, accuracy: 0.02, "\(item.part.rawValue) \(tag) maxX")
                XCTAssertEqual(model.minimum.y, b.minY, accuracy: 0.02, "\(item.part.rawValue) \(tag) minY")
                XCTAssertEqual(model.maximum.y, b.maxY, accuracy: 0.02, "\(item.part.rawValue) \(tag) maxY")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, "\(item.part.rawValue) \(tag) minZ")
                XCTAssertEqual(model.maximum.z, item.height, accuracy: 0.02, "\(item.part.rawValue) \(tag) maxZ")
                for v in model.vertices {
                    let n = (v.nx * v.nx + v.ny * v.ny + v.nz * v.nz).squareRoot()
                    XCTAssertEqual(n, 1, accuracy: 0.01)
                    XCTAssertTrue(palette.contains(v.color))
                }
            }
        }

        // Ruling d75575c68069: through-track alignment keeps inspection shed
        // floor (0.15 m) and pit (0.17 m) below rail top while clearing trains.
        let railTop = Map3DScene.railLift
        let originY = Map3DDepotParts.trackAlignedOriginY(railTop: railTop)
        XCTAssertLessThan(originY + Map3DDepotParts.inspectionShedFloorTop, railTop - 0.15)
        XCTAssertLessThan(originY + Map3DDepotParts.inspectionShedPitTop, railTop - 0.15)
        XCTAssertGreaterThan(originY + Map3DDepotParts.inspectionShedClearHeight, railTop + Map3DTrains.carHeight + 1.0)
        XCTAssertGreaterThan(originY + Map3DDepotParts.inspectionShedClearHeight, railTop + 4.2)
        XCTAssertGreaterThan(originY + Map3DDepotParts.trainWashClearHeight, railTop + Map3DTrains.carHeight + 0.5)
        XCTAssertGreaterThan(originY + Map3DDepotParts.trainWashClearHeight, railTop + 4.2)
        XCTAssertGreaterThan(Map3DDepotParts.trainWashClearHalfWidth, Map3DTrains.carWidth / 2 + 0.5)
        XCTAssertGreaterThan(Map3DDepotParts.inspectionShedClearHalfWidth, Map3DTrains.carWidth / 2 + 0.5)

        // Verify no triangle of trainWash enters its clear envelope |y| < 2.1, z < 4.8.
        for far in [false, true] {
            let wash = try XCTUnwrap(Map3DDepotParts.model(.trainWash, far: far))
            for i in stride(from: 0, to: wash.vertices.count, by: 3) {
                let tri = wash.vertices[i..<(i + 3)]
                let cx = tri.map(\.x).reduce(0, +) / 3
                let cy = tri.map(\.y).reduce(0, +) / 3
                let cz = tri.map(\.z).reduce(0, +) / 3
                XCTAssertFalse(abs(cx) < 8.0 && abs(cy) < Map3DDepotParts.trainWashClearHalfWidth - 0.01 && cz < Map3DDepotParts.trainWashClearHeight - 0.01,
                               "trainWash far=\(far) intrudes clear corridor at (\(cx), \(cy), \(cz))")
            }
            // Verify no triangle of inspectionShed enters doorways (z 0..5.2) or interior above pit (z 0.17..5.2).
            let shed = try XCTUnwrap(Map3DDepotParts.model(.inspectionShed, far: far))
            for i in stride(from: 0, to: shed.vertices.count, by: 3) {
                let tri = shed.vertices[i..<(i + 3)]
                let cx = tri.map(\.x).reduce(0, +) / 3
                let cy = tri.map(\.y).reduce(0, +) / 3
                let cz = tri.map(\.z).reduce(0, +) / 3
                let inDoor = abs(cx) >= 12.7 && abs(cy) < Map3DDepotParts.inspectionShedClearHalfWidth - 0.01 && cz < Map3DDepotParts.inspectionShedClearHeight - 0.01
                let inInterior = abs(cx) < 12.7 && abs(cy) < Map3DDepotParts.inspectionShedClearHalfWidth - 0.01
                    && cz > Map3DDepotParts.inspectionShedPitTop + 0.01 && cz < Map3DDepotParts.inspectionShedClearHeight - 0.01
                XCTAssertFalse(inDoor || inInterior,
                               "inspectionShed far=\(far) intrudes clear envelope at (\(cx), \(cy), \(cz))")
            }
        }
    }

    /// Decision 785 (continued): a depot scene places the four studio parts
    /// (near and far LODs) around the yard and on its clear lead track.
    func testADepotPlacesItsStudioParts() throws {
        var world = GameWorld(
            bounds: try WorldBounds(width: 65_536, height: 16_384), economy: GameEconomy(balance: 10_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .paused)
        )
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: 8_192))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 8_704)).id
        try world.addTrackPlatform(west, on: edge, from: 1_024, to: 5_120)
        let session = GameSession(world: world)
        session.selectTool(.network)
        session.setNetworkMode(.depot)
        session.tapNetwork(at: PlanPoint(x: 16_400, y: 8_200), reach: 64)
        session.addDepotYard()
        let withDepot = session.world
        let depot = try XCTUnwrap(withDepot.stations.first(where: \.isDepot))

        var builder = builder(withDepot)
        let snapshot = withDepot.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let beforeNear = triangles(builder.nearMeshes)
        let beforeFar = triangles(builder.farMeshes)
        _ = builder.addStations(snapshot, frame: nil)

        let sidings = try XCTUnwrap(snapshot.platforms.filter { $0.platform.station == depot.id }
            .compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) })?.length }.max())
        let bays = Map3DDepotYardKit.bays(forSiding: sidings)
        let mainShedNear = triangles(Map3DDepotYardKit.shedMesh(system: .taiwanRail, tracks: 2, bays: bays))
        let partsNear = 688 + 1180 + 1700 + 1856
        let partsFar = 324 + 392 + 672 + 604
        // Near and far meshes include the main shed, West station, and all four depot parts.
        XCTAssertGreaterThanOrEqual(triangles(builder.nearMeshes) - beforeNear, mainShedNear + partsNear)
        XCTAssertGreaterThanOrEqual(triangles(builder.farMeshes) - beforeFar, partsFar)
    }
}
