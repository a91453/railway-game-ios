import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2300: Nagai's athletics stadium in Osaka, the Hyogo Prefectural
/// Museum of Art in Kobe, Usuki Castle's site in Oita and the Shin-Aso
/// Bridge in Kumamoto, from the studio's models: each where it was surveyed,
/// its ground the same wherever the game began, under its floors and over
/// the foot of its walls; no neighbour taken with it, no street or tree of
/// the map's in it; its light after dark; the bridge's roads at its own two
/// ends. (`Map3DLandmarkRegistryTests` holds their hashes, sizes and
/// budgets, `Map3DLandmarkBridgeDeckTests` the bridge's feet and grades.)
@MainActor
final class Map3DDecision2300LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests

    private static let nagai = Checks.Site(landmark: Map3DNagaiStadium.registration, origin: (34.6141101, 135.5185144), shift: (0.01, 0.99),
                                           faces: (8_316, 3_584), box: [-109.64, 109.64, -141.64, 141.64], foot: 6.50, covered: 0, bare: 0, own: 1, neighbours: 30)
    private static let hyogo = Checks.Site(landmark: Map3DHyogoMuseumOfArt.registration, origin: (34.69913684, 135.21815337), shift: (0, 0),
                                           faces: (5_594, 2_384), box: [-73.62, 73.63, -83.62, 83.61], foot: -1.05, covered: 0, bare: 0, own: 1, neighbours: 6)
    private static let usuki = Checks.Site(landmark: Map3DUsukiCastle.registration, origin: (33.1215063, 131.8033195), shift: (0, 0),
                                           faces: (5_590, 2_388), box: [-224.66, 224.64, -121.50, 121.73], foot: -2, covered: 0, bare: 0, own: 22, neighbours: 200)
    private static let aso = Checks.Site(landmark: Map3DShinAsoOhashi.registration, origin: (32.8779, 130.98618), shift: (-3.15, -2.03),
                                         faces: (4_404, 1_724), box: [-219.42, 219.43, -147.36, 147.36], foot: 250, covered: 0, bare: 0, own: 2, neighbours: 0)
    private static let sites = [nagai, hyogo, usuki, aso]

    func testTheyAreTheStudiosWhereItSurveyedThem() throws { try Checks.checkModels(Self.sites) }

    func testNagaiStadiumsGround() throws { try Checks.checkGround(Self.nagai, of: Map3DNagaiStadium.ground) }
    func testTheMuseumsGround() throws { try Checks.checkGround(Self.hyogo, of: Map3DHyogoMuseumOfArt.ground) }
    func testUsukiCastlesGround() throws { try Checks.checkGround(Self.usuki, of: Map3DUsukiCastle.ground) }

    func testNagaiStadiumOnTheMap() throws { try Checks.checkMap(Self.nagai) }
    func testTheMuseumOnTheMap() throws { try Checks.checkMap(Self.hyogo) }
    func testUsukiCastleOnTheMap() throws { try Checks.checkMap(Self.usuki) }
    func testShinAsoBridgeOnTheMap() throws { try Checks.checkMap(Self.aso) }

    /// Usuki's walls stand out of the ground at their foot: the shelf along
    /// their top is 8 m or more over it all round the hill, where the map's
    /// own mound came up to it.
    func testUsukisWallsAreNotBuried() throws {
        let (builder, _) = try Sites.scene(Self.site(Self.usuki))
        let ring = try XCTUnwrap(Self.usuki.landmark.body)
        var highest = -Float.infinity
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
            for step in 0..<20 {
                let t = Float(step) / 20
                highest = max(highest, builder.steadyGround(x: a.x + (b.x - a.x) * t, z: -(a.y + (b.y - a.y) * t)))
            }
        }
        print("DECISION-2300 usuki: the ground round it \(highest) m over the sea at most")
        XCTAssertLessThan(highest, 4)
    }

    /// After dark: Nagai's fins and eave, Usuki's plaster, the bridge's
    /// railings and lamps, and a part of the museum's glass; the rest is dark.
    func testTheirLights() {
        let lit: [(Checks.Site, floodlit: Set<UInt32>, glowing: Set<UInt32>, glass: Set<UInt32>, dark: Set<UInt32>)] = [
            (Self.nagai, [Map3DPalette.concrete], [], [], [Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.paneSky, Map3DPalette.crown]),
            (Self.hyogo, [], [], [Map3DPalette.paneSky], [Map3DPalette.concrete, Map3DPalette.railTop, Map3DPalette.slateRoofTile]),
            (Self.usuki, [Map3DPalette.ground, Map3DPalette.paved], [], [], [Map3DPalette.arcade, Map3DPalette.park, Map3DPalette.slateRoofTile]),
            (Self.aso, [Map3DPalette.rail], [Map3DPalette.ground], [], [Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.slateRoofTile]),
        ]
        for (site, floodlit, glowing, glass, dark) in lit {
            for full in [true, false] {
                let model = site.landmark.model(full: full), name = "\(site.landmark.id) \(full)"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), floodlit, name)
                // The bridge's lamps are drawn near only.
                XCTAssertEqual(colours(Map3DVertex.glowing), full ? glowing : [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), glass, name)
                XCTAssertTrue(colours(LandmarkMesh.plain).isSuperset(of: dark), name)
                print("DECISION-2300 \(name): floodlit \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)) of it")
            }
        }
    }

    /// No street for cars runs into any of the three that stand on the
    /// ground, and in a scene as the game builds it no tree or lamp of the
    /// map's stands in them; those round them stay.
    func testNoStreetOrTreeIsInThem() throws {
        for checked in [Self.nagai, Self.hyogo, Self.usuki] {
            let site = Self.site(checked), id = checked.landmark.id, (builder, frame) = try Sites.scene(site)
            let model = checked.landmark.model(full: true), foot = checked.foot
            let body = Map3DWenwuTempleTests.Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
                (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }
            })
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var into: Set<String> = [], streets = 0
            for road in map.groundRoads where road.kind != .service {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z).rounded(.up)))
                    for step in 0...steps {
                        let t = Double(step) / Double(steps), x = Float(a.x + (b.x - a.x) * t), z = Float(a.z + (b.z - a.z) * t)
                        guard hypot(x, z) < 320 else { continue }
                        streets += 1
                        if !body.heights(x, z).isEmpty { into.insert("\(road.kind) near \(Int(x)) \(Int(-z))") }
                    }
                }
            }
            let half = 260 * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [],
                                   heights: try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[checked.landmark.map]).get().heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let standing = props.filter { !body.heights($0.x, $0.z).isEmpty }
            print("DECISION-2300 \(id): \(streets) m of street round it, into it \(into); \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertGreaterThan(streets, 100, id)
            XCTAssertTrue(into.isEmpty, "\(id): a street in it")
            XCTAssertTrue(standing.isEmpty, "\(id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(id): nothing round it")
        }
    }

    /// The bridge's own ends are its roadway's: at each the model's road is
    /// at the height registered, 20 m higher at Kawayo than at Tateno, and
    /// the ground under each end is under its deck.
    func testShinAsoBridgeClimbs() throws {
        let bridge = Self.aso.landmark, ends = bridge.deckEnds, deck = try XCTUnwrap(bridge.deck)
        XCTAssertEqual(ends.count, 2)
        XCTAssertEqual((ends[0].height + ends[1].height) / 2, deck, accuracy: 0.01)
        XCTAssertEqual(ends[1].height - ends[0].height, 20.4, accuracy: 0.01)
        XCTAssertEqual(hypot(ends[1].east - ends[0].east, ends[1].north - ends[0].north), 510, accuracy: 0.1)
        let (builder, _) = try Sites.scene(Self.site(Self.aso))
        for full in [true, false] {
            let road = bridge.model(full: full).vertices.filter { $0.color == Map3DPalette.slateRoofTile }
            for (end, other) in [(ends[0], ends[1]), (ends[1], ends[0])] {
                // Its road's last edge, along the way out over this end.
                let out = SIMD2(end.east - other.east, end.north - other.north) / 510
                let last = road.filter { abs(($0.x - end.east) * out.x + ($0.y - end.north) * out.y) < 0.05 }
                XCTAssertGreaterThanOrEqual(last.count, 2, "\(full)")
                XCTAssertEqual(last.map(\.x).reduce(0, +) / Float(max(last.count, 1)), end.east, accuracy: 1, "\(full)")
                XCTAssertEqual(try XCTUnwrap(last.map(\.z).max()), end.height, accuracy: 0.1, "\(full)")
                let under = Self.aso.foot + end.height - builder.steadyGround(x: end.east, z: -end.north)
                print("DECISION-2300 the bridge \(full): its end at \(Self.aso.foot + end.height) m, \(under) m over the ground")
                XCTAssertGreaterThan(under, 0.5)
                XCTAssertLessThan(under, 7)
            }
        }
    }

    // MARK: -

    private static func site(_ checked: Checks.Site) -> Sites.Site {
        Sites.Site(landmark: checked.landmark, origin: checked.origin, middle: SIMD2(checked.shift.east, checked.shift.north),
                   triangles: checked.faces, floor: 0)
    }
}
