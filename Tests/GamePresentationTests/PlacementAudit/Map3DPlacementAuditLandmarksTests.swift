import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// LANDMARK-PLINTH-DEFAULT (decision 1053): the count gate of the audit's
/// classes O2 (landmarks) and O3 (the kit's temples): how many stand with
/// their uphill side in the ground, measured on the real maps' drawn
/// ground. The numbers here are this ticket's own; a later ticket that
/// lowers one lowers it here.
final class Map3DPlacementAuditLandmarksTests: XCTestCase {
    static let taiwanHeights = Result {
        try HeightGrid(data: Data(contentsOf: BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld/taiwan_heights.dat")))
    }
    static let overseas: [String: Result<OverseasGround, Error>] = Dictionary(uniqueKeysWithValues: OverseasMap.allCases.map { city in
        (city.packFolder, Result { try OverseasGround(city: city, pack: XCTUnwrap(HongKongRailwaysTests.pack(city))) })
    })

    /// Sunk this far or more counts as in the ground (the audit's 0.5 m).
    static let sunk: Float = 0.5
    /// What the ground may be higher or lower by between the points the
    /// rule reads it at (2 m apart) and those the test does (1 m).
    static let between: Float = 0.1

    /// The landmarks the rule reaches that are still sunk ``sunk`` or more
    /// after it, each for LANDMARK-PLINTH-B2: the ground under them falls
    /// more than ``LandmarkMesh/plinthMost``, so their base stops there
    /// and the rest of their uphill side stays in the ground.
    static let stillSunk: Set<String> = [
        "hk-chi-lin-nunnery", "hk-che-kung-temple", "hk-po-lin-hall", "fgs-main-hall", "tw-cien-pagoda",
        // Decision 1070: Japan's re-centred terrain grid shifted gas-holder-701217745 out and kumamoto-castle-keep in.
        "fukuoka-gas-holder-701217744", "kumamoto-castle-keep", "jp-shrines-yutoku-inari", "fgs-big-buddha",
    ]

    /// A new game's builder `half` metres round a place of `map`.
    static func scene(map: String, latitude: Double, longitude: Double, half: Double) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        var world: GameWorld
        let heights: HeightGrid?
        if map == "taiwan" {
            world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
            heights = try taiwanHeights.get()
        } else {
            let ground = try XCTUnwrap(overseas[map]).get()
            world = GameWorld.newOverseasGame(ground)
            heights = ground.heights
        }
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: latitude, longitude: longitude)
        let region = WorldRegion(minX: at.x - half * metre, minY: at.y - half * metre, maxX: at.x + half * metre, maxY: at.y + half * metre)
        return (Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: heights), frame)
    }

    /// How a registered landmark that is no station stands on its map.
    struct Standing {
        let landmark: Map3DLandmarkRegistration
        /// How far the highest ground under its foot is over its foot, as
        /// it stands now and as it stood before the rule (on the lowest
        /// ground at its body's corners).
        let sunk: Float, sunkBefore: Float
        /// How far its foot is over the lowest ground under it.
        let shown: Float
        /// Whether it stands on a base, and how far that reaches under the
        /// lowest ground.
        let based: Bool, tucked: Float
        /// Its model's 0 now and before.
        let ground: Float, groundBefore: Float
    }

    static let standings = Result { () throws -> [Standing] in
        try Map3DLandmarkRegistry.landmarks.filter { $0.station == nil }.map { landmark in
            var (builder, _) = try scene(map: landmark.map, latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            let model = landmark.model(full: true)
            let foot = try XCTUnwrap(model.footOutline(), landmark.id)
            let body = landmark.body.map { $0.map { Map3DPoint($0.x, 0, -$0.y) } }
                ?? LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: .zero, rotation: 0)
            let footing = builder.landmarkFooting(of: model, body: body, centre: .zero, baseHeight: landmark.baseHeight, sink: landmark.sink,
                                                  deck: landmark.deck, registration: landmark)
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 1).map { builder.drawnGround(x: $0.x, z: -$0.y) }
            let high = try XCTUnwrap(heights.max()), low = try XCTUnwrap(heights.min())
            let before = body.map { builder.drawnGround(x: $0.x, z: $0.z) }.min() ?? 0
            return Standing(landmark: landmark, sunk: high - (footing.ground + foot.z), sunkBefore: high - (before + foot.z),
                            shown: footing.ground + foot.z - low, based: footing.plinth != nil,
                            tucked: footing.plinth.map { low - (footing.ground + $0.bottom) } ?? 0,
                            ground: footing.ground, groundBefore: before)
        }
    }

    /// O2: of the landmarks the rule reaches (no station, bridge deck,
    /// sunk floor or raised foot of their own), those sunk half a metre or
    /// more were 41 of 60; they are the eight whose ground falls more than
    /// the tallest base.
    func testNoLandmarkTheRuleReachesIsSunkButTheSteepest() throws {
        let reached = try Self.standings.get().filter(\.landmark.takesDefaultPlinth)
        XCTAssertGreaterThanOrEqual(reached.count, 60)
        let before = reached.filter { $0.sunkBefore >= Self.sunk }, after = reached.filter { $0.sunk >= Self.sunk }
        XCTAssertGreaterThanOrEqual(before.count, 40, "the measure: \(before.count) were sunk before")
        XCTAssertEqual(Set(after.map(\.landmark.id)), Self.stillSunk)
        XCTAssertLessThanOrEqual(after.count, 14)
        for standing in reached {
            let id = standing.landmark.id
            if standing.based {
                XCTAssertGreaterThanOrEqual(standing.sunkBefore, LandmarkMesh.plinthLeast - Self.between, id)
                XCTAssertLessThanOrEqual(standing.shown, LandmarkMesh.plinthMost + Self.between, "\(id): its base no taller than the most")
                XCTAssertGreaterThanOrEqual(standing.tucked, LandmarkMesh.plinthTuck - Self.between, "\(id): its base down under the lowest ground")
                XCTAssertGreaterThanOrEqual(standing.ground, standing.groundBefore, id)
                // Sunk still only where its base is as tall as it may be.
                if standing.sunk >= Self.sunk { XCTAssertEqual(standing.shown, LandmarkMesh.plinthMost, accuracy: Self.between, id) }
            } else {
                // On level ground it stands where it stood.
                XCTAssertEqual(standing.ground, standing.groundBefore, id)
                XCTAssertLessThan(standing.sunk, Self.sunk + 0.1, id)
            }
        }
    }

    /// The landmarks the rule leaves as they were: a sunk floor, a bridge
    /// deck or a raised foot of their own, the three that stand low
    /// (``LandmarkMesh/standingLow``), and those with a base of their own
    /// colour, which stand on the highest ground as before.
    func testTheOthersStandWhereTheyStood() throws {
        let others = try Self.standings.get().filter { !$0.landmark.takesDefaultPlinth }
        XCTAssertTrue(Set(others.map(\.landmark.id)).isSuperset(of: LandmarkMesh.standingLow))
        for standing in others {
            let landmark = standing.landmark
            if landmark.plinth != nil {
                XCTAssertTrue(standing.based, landmark.id)
                XCTAssertLessThan(standing.sunk, 0.1, landmark.id)
            } else {
                XCTAssertFalse(standing.based, landmark.id)
                if landmark.sink == 0, landmark.deck == nil { XCTAssertEqual(standing.ground, max(standing.groundBefore, landmark.baseHeight), landmark.id) }
            }
        }
    }

    /// Taiwan's temples by 8 km tile, each with the tile's builder.
    static func eachTemple(_ body: (RealTemples.Temple, Map3DPoint, inout Map3DScene.Builder) throws -> Void) throws {
        let temples = try RealTemples(data: Data(contentsOf: Map3DLandmarksTests.templesFile))
        var tiles: [[Int]: [RealTemples.Temple]] = [:]
        for temple in temples.temples { tiles[[Int((temple.latitude / 0.07).rounded(.down)), Int((temple.longitude / 0.08).rounded(.down))], default: []].append(temple) }
        for (key, group) in tiles.sorted(by: { ($0.key[0], $0.key[1]) < ($1.key[0], $1.key[1]) }) {
            var (builder, frame) = try scene(map: "taiwan", latitude: (Double(key[0]) + 0.5) * 0.07, longitude: (Double(key[1]) + 0.5) * 0.08, half: 6_000)
            for temple in group {
                let place = frame.worldPosition(latitude: temple.latitude, longitude: temple.longitude)
                guard builder.contains(x: place.x, y: place.y) else { XCTFail("outside \(temple)"); continue }
                try body(temple, builder.point(x: place.x, y: place.y, height: 0), &builder)
            }
        }
    }

    /// The highest and lowest drawn ground under `footprint`, read twice
    /// as closely as ``Map3DScene/Builder/templeFooting(_:)`` reads it.
    static func ground(under footprint: [Map3DPoint], _ builder: inout Map3DScene.Builder) -> (high: Float, low: Float) {
        var high = -Float.infinity, low = Float.infinity
        for i in 0...16 {
            let near = footprint[0] + (footprint[1] - footprint[0]) * (Float(i) / 16), far = footprint[3] + (footprint[2] - footprint[3]) * (Float(i) / 16)
            for j in 0...16 {
                let at = near + (far - near) * (Float(j) / 16), height = builder.drawnGround(x: at.x, z: at.z)
                high = max(high, height)
                low = min(low, height)
            }
        }
        return (high, low)
    }

    /// O3: every one of Taiwan's 19,201 temples as the rule stands it on
    /// the ground alone (the first size and way round it can stand, no
    /// road or track in its way): none sunk half a metre, no base taller
    /// than the most. Before, 8,284 stood sunk that far facing south, and
    /// the ground under 2,943 falls more than 3 m whichever way they face.
    func testNoKitTempleIsSunk() throws {
        let models = Map3DScene.Builder.templeModels
        var temples = 0, sunkBefore = 0, based = 0, smaller = 0, notStood = 0, deepest: Float = 0, tallest: Float = 0
        try Self.eachTemple { temple, centre, builder in
            temples += 1
            let own = try XCTUnwrap(models[temple.size])
            let south = Map3DScene.Builder.templeFootprint(own, centre: centre, facing: Map3DScene.Builder.templeFacings[0])
            if Self.ground(under: south, &builder).high - south.map({ builder.drawnGround(x: $0.x, z: $0.z) }).min()! >= Self.sunk { sunkBefore += 1 }
            for size in Map3DScene.Builder.templeSizes(from: temple.size) {
                let model = try XCTUnwrap(models[size])
                for facing in Map3DScene.Builder.templeFacings {
                    let footprint = Map3DScene.Builder.templeFootprint(model, centre: centre, facing: facing)
                    guard let footing = builder.templeFooting(footprint) else { continue }
                    let ground = Self.ground(under: footprint, &builder)
                    deepest = max(deepest, ground.high - footing.floor)
                    if let bottom = footing.bottom {
                        based += 1
                        tallest = max(tallest, footing.floor - ground.low)
                        XCTAssertLessThanOrEqual(bottom, ground.low - LandmarkMesh.plinthTuck + Self.sunk, "\(temple)")
                    }
                    if size != temple.size { smaller += 1 }
                    return
                }
            }
            notStood += 1
        }
        print("TEMPLES \(temples): sunk before \(sunkBefore), on a base \(based), smaller \(smaller), not stood \(notStood), deepest \(deepest), tallest base \(tallest)")
        XCTAssertGreaterThan(temples, 19_000)
        XCTAssertGreaterThan(sunkBefore, 5_000, "the measure: \(sunkBefore) were sunk before")
        XCTAssertLessThan(deepest, Self.sunk, "no temple's uphill side is in the ground")
        XCTAssertLessThanOrEqual(tallest, LandmarkMesh.plinthMost + Self.sunk, "no base taller than the most")
        // Those the ground is too steep for at every size and way round
        // are not drawn (LANDMARK-PLINTH-B2's): no more of them than today.
        XCTAssertLessThanOrEqual(notStood, Self.templesNotStood)
        XCTAssertLessThanOrEqual(smaller, Self.templesSmaller)
    }

    /// The scene's own meshes: a large temple on Zhinan temple's hillside,
    /// too steep for its 30 m square whichever way it faces, drawn a size
    /// smaller on its stone base, the far box on its own.
    func testATempleOnAHillsideIsBuiltOnItsBase() throws {
        let place = (latitude: Map3DTaipeiTemple.zhinan.latitude, longitude: Map3DTaipeiTemple.zhinan.longitude)
        var (builder, frame) = try Self.scene(map: "taiwan", latitude: place.latitude, longitude: place.longitude, half: 300)
        let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        let centre = builder.point(x: at.x, y: at.y, height: 0), models = Map3DScene.Builder.templeModels
        // What the rule says of this ground.
        var ruled: (size: RealTemples.Size, floor: Float, bottom: Float?)?
        sizes: for size in Map3DScene.Builder.templeSizes(from: .large) {
            for facing in Map3DScene.Builder.templeFacings {
                let footprint = Map3DScene.Builder.templeFootprint(try XCTUnwrap(models[size]), centre: centre, facing: facing)
                if let footing = builder.templeFooting(footprint) {
                    ruled = (size, footing.floor, footing.bottom)
                    break sizes
                }
            }
        }
        let stood = try XCTUnwrap(ruled), bottom = try XCTUnwrap(stood.bottom, "on a base")
        XCTAssertNotEqual(stood.size, .large, "too steep for the large square")
        let temples = RealTemples(temples: [RealTemples.Temple(latitude: place.latitude, longitude: place.longitude, size: .large)])
        XCTAssertFalse(builder.addTemples(temples, frame: frame, clearOf: [], animals: false).isEmpty)
        func triangles(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Int { meshes.values.reduce(0) { $0 + $1.indices.count / 3 } }
        func lowest(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Float { meshes.values.flatMap { $0.vertices.map(\.y) }.min() ?? .nan }
        XCTAssertEqual(triangles(builder.closeMeshes), try XCTUnwrap(models[stood.size]).triangles + Map3DScene.Builder.templePlinthTriangles)
        XCTAssertEqual(triangles(builder.nearMeshes), 10 + Map3DScene.Builder.templePlinthTriangles)
        XCTAssertEqual(triangles(builder.farMeshes), 10 + Map3DScene.Builder.templePlinthTriangles)
        for meshes in [builder.closeMeshes, builder.nearMeshes, builder.farMeshes] {
            XCTAssertEqual(lowest(meshes), bottom, accuracy: 0.01, "its base down under the lowest ground")
        }
        XCTAssertGreaterThan(stood.floor - bottom, 1, "a base to see")
        XCTAssertLessThanOrEqual(stood.floor - bottom, LandmarkMesh.plinthMost + LandmarkMesh.plinthTuck + 0.01)
    }

    /// The temples no size stands (of 19,201) and those drawn smaller
    /// than their own size, as measured on 2026-11-29.
    static let templesNotStood = 240
    static let templesSmaller = 850

    /// Taipei's own temples: Huiji temple (5.6 m in the rock) on a base;
    /// Zhinan temple's ground falls more than the tallest base, so it is
    /// LANDMARK-PLINTH-B2's.
    func testTaipeisTemples() throws {
        var sunk = Set<Map3DTaipeiTemple>(), based = Set<Map3DTaipeiTemple>()
        for temple in Map3DTaipeiTemple.allCases {
            let model = try XCTUnwrap(Map3DTaipeiTemplesTests.models[temple])
            var (builder, _) = try Self.scene(map: "taiwan", latitude: temple.latitude, longitude: temple.longitude, half: 300)
            let body = [(model.minimum.x, model.minimum.y), (model.maximum.x, model.minimum.y), (model.maximum.x, model.maximum.y),
                        (model.minimum.x, model.maximum.y)].map { Map3DPoint($0.0, 0, -$0.1) }
            let footing = builder.taipeiTempleFooting(model, body: body, centre: .zero)
            let ring = LandmarkMesh.convexHull(model.vertices.filter { $0.z <= model.minimum.z + 0.5 }.map { (x: $0.x, y: $0.y) })
            let heights = LandmarkMesh.plinthSamples(ring, step: 1).map { builder.drawnGround(x: $0.x, z: -$0.y) }
            let high = try XCTUnwrap(heights.max()), low = try XCTUnwrap(heights.min())
            let floor = footing.ground + model.minimum.z
            if high - floor >= Self.sunk { sunk.insert(temple) }
            if let plinth = footing.plinth {
                based.insert(temple)
                XCTAssertLessThanOrEqual(floor - low, LandmarkMesh.plinthMost + Self.between, "\(temple)")
                XCTAssertLessThanOrEqual(footing.ground + plinth.bottom, low - LandmarkMesh.plinthTuck + Self.between, "\(temple)")
            } else {
                XCTAssertEqual(footing.ground, body.map { builder.drawnGround(x: $0.x, z: $0.z) }.min(), "\(temple)")
            }
        }
        XCTAssertEqual(sunk, [.zhinan])
        XCTAssertTrue(based.isSuperset(of: [.zhinan, .huiji]), "\(based)")
    }

    /// The table behind the numbers above (`PLACEMENT_REPORT=1`).
    func testReport() throws {
        guard ProcessInfo.processInfo.environment["PLACEMENT_REPORT"] != nil else { throw XCTSkip("set PLACEMENT_REPORT") }
        var rows: [String] = []
        for standing in try Self.standings.get() {
            let landmark = standing.landmark
            let flags = [landmark.sink > 0 ? "sink" : nil, landmark.deck != nil ? "deck" : nil, landmark.plinth != nil ? "plinth" : nil,
                         landmark.baseHeight > 0 ? "base" : nil, LandmarkMesh.standingLow.contains(landmark.id) ? "low" : nil]
                .compactMap { $0 }.joined(separator: "+")
            rows.append(String(format: "LM\t%@\t%@\t%@\tbefore=%.2f\tafter=%.2f\tshown=%.2f\t%@", landmark.map, landmark.id, flags.isEmpty ? "-" : flags,
                               standing.sunkBefore, standing.sunk, standing.shown, standing.based ? "based" : "-"))
        }
        for temple in Map3DTaipeiTemple.allCases {
            let model = try XCTUnwrap(Map3DTaipeiTemplesTests.models[temple])
            var (builder, _) = try Self.scene(map: "taiwan", latitude: temple.latitude, longitude: temple.longitude, half: 300)
            let body = [(model.minimum.x, model.minimum.y), (model.maximum.x, model.minimum.y), (model.maximum.x, model.maximum.y),
                        (model.minimum.x, model.maximum.y)].map { Map3DPoint($0.0, 0, -$0.1) }
            let footing = builder.taipeiTempleFooting(model, body: body, centre: .zero)
            let ring = LandmarkMesh.convexHull(model.vertices.filter { $0.z <= model.minimum.z + 0.5 }.map { (x: $0.x, y: $0.y) })
            let heights = LandmarkMesh.plinthSamples(ring, step: 1).map { builder.drawnGround(x: $0.x, z: -$0.y) }
            let before = body.map { builder.drawnGround(x: $0.x, z: $0.z) }.min() ?? 0
            rows.append(String(format: "TPE\t%@\tbefore=%.2f\tafter=%.2f\tshown=%.2f", temple.rawValue, (heights.max() ?? 0) - before,
                               (heights.max() ?? 0) - footing.ground, footing.ground - (heights.min() ?? 0)))
        }
        print(rows.joined(separator: "\n"))
    }
}
