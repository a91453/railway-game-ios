import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 370 (step 2): Taipei 101 and Taipei Main Station in the model
/// look, where they stand; decision 431's Kaohsiung Main Station and
/// decision 457's central Taipei.
final class Map3DTaipeiLandmarksTests: XCTestCase {
    /// Taipei Main Station: the middle of the map, so of the scene; 101 is
    /// 4.8 km off, outside a new game's scene.
    private let anchor = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!

    private func builder(_ world: GameWorld) -> Map3DScene.Builder {
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        return Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
    }

    private func triangles(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Int {
        meshes.values.reduce(0) { $0 + $1.indices.count / 3 }
    }

    private static let wall = Map3DColor.rgb(0xF5F1E9)
    /// Decision 1900: the silver trim of Taipei Main Station's crown, which
    /// nothing else in a new game's scene there has: the tests know the
    /// station by it. (Its pale blue panes are the Shin Kong Life Tower's
    /// store windows too since decision 1910.)
    private static let crownTrim = Map3DPalette.tymetroSilver
    private static let canopyGrass = Map3DColor.rgb(0xCFE0C8)
    private static let flatRoof = Map3DColor.rgb(0xE6E4E0)

    /// OSM specifications (ODbL):
    /// - Taipei 101: relation 11551064, spire way 615183623 (height = 508 m).
    /// - Taipei Main Station: way 23641610 (height = 30 m to its eaves,
    ///   roof:height = 18 m over them: 48 m, decision 1900).
    /// - Kaohsiung Main Station: relation 14940189, outer canopy way 1298938821
    ///   (664.78 m east-west × 333.87 m north-south; canopy crest 23 m); the
    ///   old station on its plaza is `Map3DKaohsiungOldStationTests`' (decision
    ///   1898).
    private static let kaohsiungCanopyLength: Float = 664.78
    private static let kaohsiungCanopyWidth: Float = 333.87
    private static let kaohsiungCanopyHeight: Float = 23.0
    /// Decision 457 (later): the joint-development towers, 10 and 11
    /// floors by the news, 3.5 m a floor.
    private static let kaohsiungOfficesHeight: Float = 35
    private static let kaohsiungHotelHeight: Float = 38.5
    /// Decision 548: Kaohsiung 85 Sky Tower (OSM way 34170948 podium
    /// 143.00 m × 68.21 m, height = 50 m; twin wings ways 344740871 &
    /// 344740872 height = 190 m; central tower way 344740874 min_height = 145 m,
    /// height = 330 m; pyramidal crown way 345038766 height = 347.5 m; spire
    /// way 345038767 height = 378 m).
    private static let kaohsiung85Length: Float = 143.00
    private static let kaohsiung85Width: Float = 68.21
    private static let kaohsiung85Height: Float = 378.0
    private static let kaohsiung85CrownHeight: Float = 347.5
    /// Decision 550, the studio's model since decision 1910: Taipei Shin
    /// Kong Life Tower along its own axes, x its length (north): OSM way
    /// 204711206 is 85.32 m x 40.23 m, but its northern 3.6 m is the porch
    /// OSM also draws as a building of its own (way 616097083), which the
    /// model leaves out: 81.15 m x 40.20 m, its windows' edges; on the
    /// ground 80.8 m x 36.09 m, the hall drawn in 2 m each side. Stepped
    /// podium 46.56 m, 63.20 m and 78.56 m, the northern bay (way
    /// 644774185) 86.24 m, the shaft (way 644774181) 211.04 m, the crown's
    /// pyramid (way 644774171) 237.67 m, the mast 244.15 m.
    private static let shinKongLength: Float = 81.15
    private static let shinKongWidth: Float = 40.20
    private static let shinKongGroundLength: Float = 80.80
    private static let shinKongGroundWidth: Float = 36.09
    private static let shinKongHeight: Float = 244.15
    private static let shinKongShaftHeight: Float = 211.04
    private static let shinKongCrownHeight: Float = 237.67
    /// Decision 1154: Changhua Roundhouse (OSM way 220285047 outer footprint
    /// 85.03 m × 49.79 m, railway = roundhouse, building = garages,
    /// building:levels = 1; turntable way 220285048; 12 radial stall tracks
    /// ways 307329549..307329565 & 966441326): the old model's low roof
    /// over the front 7.06 m, its main roof behind the clerestory 8.43 m,
    /// 12 smokejack caps 10.28 m.
    private static let changhuaRoundhouseLength: Float = 85.03
    private static let changhuaRoundhouseWidth: Float = 49.79
    private static let changhuaRoundhouseHeight: Float = 10.28
    private static let changhuaRoundhouseRoofHeight: Float = 8.43
    private static let changhuaRoundhouseCorniceHeight: Float = 7.06
    /// Decision 592: Kaohsiung Great Harbor Bridge (OSM relation 15430334,
    /// bridge outline way 1137765107: 126.44 m × 15.38 m with 110 m swing
    /// span way 840552016; elevated observation deck 6.95 m, asymmetric
    /// shell arch canopy 11.20 m, inclined central mast spire 36.0 m),
    /// Kaohsiung Music Center (OSM relation 6459914, Wave Tower & Hi-Ing
    /// Auditorium Hall way 913343429, nodes 11082673815, 12287197434 &
    /// 13354524802: 183.30 m × 99.39 m; Hi-Ing Auditorium Hall honeycomb
    /// roof 27.93 m, Low Wave Tower 58 m, High Wave Tower 85 m, decision 1884),
    /// Gushan Ferry Terminal (OSM node 3921289758, waiting gallery way
    /// 205060865, floating pier way 388956314 & main entrance building way
    /// 588103933: combined 35.02 m × 56.60 m; wave-arched gallery roof
    /// 6.20 m, 2-storey louver facade roof 10.50 m, navigation mast 12.0 m),
    /// and Cijin Ferry Terminal (OSM node 3921289548, red-brick terminal
    /// building way 255744758 & piers ways 388956315, 388956316: combined
    /// 72.83 m × 34.26 m; main tile roof 10.20 m, flanking 3-storey turrets
    /// 14.80 m, central octagonal clock tower roof 21.50 m & finial 23.0 m).
    private static let greatHarborBridgeLength: Float = 126.44
    private static let greatHarborBridgeWidth: Float = 15.38
    private static let greatHarborBridgeHeight: Float = 36.0
    private static let greatHarborBridgeShellHeight: Float = 11.20
    private static let greatHarborBridgeObservationHeight: Float = 6.95
    private static let kaohsiungMusicCenterLength: Float = 183.30
    private static let kaohsiungMusicCenterWidth: Float = 99.39
    private static let kaohsiungMusicCenterHeight: Float = 85.0
    private static let kaohsiungMusicCenterLowTowerHeight: Float = 58.0
    private static let kaohsiungMusicCenterAuditoriumHeight: Float = 27.93
    private static let gushanFerryWidth: Float = 35.02
    private static let gushanFerryLength: Float = 56.60
    private static let gushanFerryHeight: Float = 12.0
    private static let gushanFerryRoofHeight: Float = 10.50
    private static let gushanFerryWaveHeight: Float = 6.20
    private static let cijinFerryLength: Float = 72.83
    private static let cijinFerryWidth: Float = 34.26
    private static let cijinFerryBuildingWidth: Float = 19.52
    private static let cijinFerryHeight: Float = 23.0
    private static let cijinFerryTowerRoofHeight: Float = 21.50
    private static let cijinFerryTurretHeight: Float = 14.80

    /// The landmarks as OSM has their plans and heights: 101 508 m to its
    /// spire, Taipei Main Station's roof 48 m, Kaohsiung Main Station's
    /// canopy 23 m (way 1298938821), Kaohsiung 85 Sky Tower 378 m to its spire (way
    /// 345038767), Taipei Shin Kong Life Tower 244.15 m to its spire (way
    /// 204711206), Changhua Roundhouse 10.28 m to its 12 smokejack caps
    /// (way 220285047), and Decision 592's Kaohsiung Harbor landmarks;
    /// each within the ground it clears, lit by finite unit outward
    /// normals, drawn with the line patterns; from afar, fewer triangles.
    func testTheModels() {
        let layers: Set<Float> = [Map3DVertex.plain, Map3DVertex.curtainGlass, Map3DVertex.roofTiles, Map3DVertex.floorLines,
                                  Map3DVertex.towerGlass, Map3DVertex.floodlit, Map3DVertex.glowing]
        for landmark in Map3DTaipeiLandmark.allCases {
            let full = landmark.model(full: true), far = landmark.model(full: false)
            XCTAssertLessThan(far.indices.count, full.indices.count * 2 / 3, "\(landmark)")
            XCTAssertGreaterThanOrEqual(landmark.clearing.x, landmark.body.x, "\(landmark)")
            XCTAssertGreaterThanOrEqual(landmark.clearing.y, landmark.body.y, "\(landmark)")
            let expectedTop: Float = switch landmark {
            case .taipei101: 508
            case .taipeiMainStation: 48
            case .kaohsiungMainStation: Self.kaohsiungHotelHeight
            case .kaohsiung85SkyTower: Self.kaohsiung85Height
            case .shinKongLifeTower: Self.shinKongHeight
            case .changhuaRoundhouse: Self.changhuaRoundhouseHeight
            case .greatHarborBridge: Self.greatHarborBridgeHeight
            case .kaohsiungMusicCenter: Self.kaohsiungMusicCenterHeight
            case .gushanFerryTerminal: Self.gushanFerryHeight
            case .cijinFerryTerminal: Self.cijinFerryHeight
            case .chiangKaiShekMemorialHall: 70
            case .libertySquareGate, .sunYatSenMemorialHall: 30
            case .nationalTheater, .nationalConcertHall: 37
            case .presidentialOffice: 60
            case .ximenRedHouse: 15.4
            case .grandHotel: 87
            case .northGate: 15.2
            case .eastGate: 16.5
            case .southGate: 19
            case .smallSouthGate: 14.5
            }
            for model in [full, far] {
                let top = model.vertices.map(\.z).max() ?? 0
                XCTAssertEqual(top, expectedTop, accuracy: 0.01, "\(landmark)")
                XCTAssertEqual(model.vertices.map(\.z).min(), 0)
                for vertex in model.vertices {
                    XCTAssertTrue(vertex.x.isFinite && vertex.y.isFinite && vertex.z.isFinite)
                    XCTAssertTrue(vertex.nx.isFinite && vertex.ny.isFinite && vertex.nz.isFinite)
                    XCTAssertTrue(vertex.u.isFinite && vertex.v.isFinite)
                    XCTAssertLessThanOrEqual(abs(vertex.x), landmark.clearing.x)
                    XCTAssertLessThanOrEqual(abs(vertex.y), landmark.clearing.y)
                    XCTAssertEqual(Map3DPoint(vertex.nx, vertex.ny, vertex.nz).length, 1, accuracy: 0.001)
                    XCTAssertTrue(layers.contains(vertex.layer), "\(vertex.layer)")
                }
                XCTAssertTrue(model.indices.allSatisfy { Int($0) < model.vertices.count })
            }
            let used = Set(full.vertices.map(\.layer))
            let expectedLayers: Set<Float> = switch landmark {
            case .taipei101, .kaohsiung85SkyTower:
                [Map3DVertex.curtainGlass, Map3DVertex.towerGlass, Map3DVertex.floodlit, Map3DVertex.glowing]
            // Decision 1910's: its windows, its crown and its mast's tip.
            case .shinKongLifeTower: [Map3DVertex.plain, Map3DVertex.curtainGlass, Map3DVertex.floodlit, Map3DVertex.glowing]
            // Decision 1900's models: their windows' panes, where they have
            // any, and the Presidential Office's floodlit tower.
            case .taipeiMainStation, .ximenRedHouse, .grandHotel: [Map3DVertex.plain, Map3DVertex.curtainGlass]
            case .chiangKaiShekMemorialHall, .libertySquareGate: [Map3DVertex.plain]
            case .kaohsiungMainStation: [Map3DVertex.curtainGlass, Map3DVertex.floorLines]
            case .changhuaRoundhouse: [Map3DVertex.plain]
            // Decision 1884's model: its canyon's panes.
            case .kaohsiungMusicCenter: [Map3DVertex.plain, Map3DVertex.curtainGlass]
            case .greatHarborBridge:
                [Map3DVertex.curtainGlass, Map3DVertex.floodlit, Map3DVertex.glowing]
            case .gushanFerryTerminal, .cijinFerryTerminal:
                [Map3DVertex.curtainGlass, Map3DVertex.roofTiles, Map3DVertex.floorLines, Map3DVertex.floodlit, Map3DVertex.glowing]
            case .northGate, .eastGate, .southGate, .smallSouthGate:
                [Map3DVertex.plain, Map3DVertex.roofTiles]
            // Decision 1902's and 1910's models: their doors and panes, and
            // the walls behind their columns.
            case .nationalTheater, .nationalConcertHall, .sunYatSenMemorialHall:
                [Map3DVertex.plain, Map3DVertex.curtainGlass, Map3DVertex.floodlit]
            case .presidentialOffice: [Map3DVertex.plain, Map3DVertex.curtainGlass, Map3DVertex.floodlit]
            }
            XCTAssertTrue(used.isSuperset(of: expectedLayers), "\(landmark)")
        }
        // Pin Taipei 101 and Taipei Main Station triangle counts so adding
        // new landmarks never alters them; check Kaohsiung's, Shin Kong's and Changhua's budgets.
        XCTAssertEqual(Map3DTaipeiLandmark.taipei101.model(full: true).indices.count / 3, 6_000)
        XCTAssertEqual(Map3DTaipeiLandmark.taipei101.model(full: false).indices.count / 3, 2_498)
        XCTAssertEqual(Map3DTaipeiLandmark.taipeiMainStation.model(full: true).indices.count / 3, 5_964)
        XCTAssertEqual(Map3DTaipeiLandmark.taipeiMainStation.model(full: false).indices.count / 3, 2_500)
        for landmark in [Map3DTaipeiLandmark.taipei101, .kaohsiungMainStation, .kaohsiung85SkyTower, .shinKongLifeTower,
                         .changhuaRoundhouse, .greatHarborBridge, .kaohsiungMusicCenter, .gushanFerryTerminal, .cijinFerryTerminal] {
            let full = landmark.model(full: true), far = landmark.model(full: false)
            XCTAssertLessThanOrEqual(full.indices.count / 3, 6_000, "\(landmark)")
            XCTAssertLessThanOrEqual(far.indices.count / 3, 2_500, "\(landmark)")
            XCTAssertLessThan(far.indices.count, full.indices.count, "\(landmark)")
        }
    }

    /// Decision 457: the Chinese roof is a part of its own: any plan, any
    /// number of eaves, only the caller's colours, its top where asked.
    func testTheChineseRoofPart() {
        let colours = ChineseRoofColours(tile: 1, ridge: 2, underside: 3, gable: nil, wall: 4)
        for kind in [LandmarkMesh.RoofKind.hipped, .hipGable] {
            for tiers in 1...3 {
                for full in [true, false] {
                    var mesh = LandmarkMesh(full: full)
                    mesh.chineseRoof(9, 6, eaves: 4, over: 1.5, rise: 3.5, sweep: 0.8, kind: kind, tiers: tiers, tierRise: 2,
                                     tierInset: 1.2, colours: colours)
                    let zs = mesh.vertices.map(\.z)
                    XCTAssertEqual(zs.max() ?? 0, 4 + Float(tiers - 1) * 2 + 3.5, accuracy: 0.001, "\(kind) \(tiers)")
                    XCTAssertGreaterThanOrEqual(zs.min() ?? 0, 4 - 0.5 - 0.001)
                    XCTAssertTrue(mesh.vertices.allSatisfy { abs($0.x) <= 9 + 1.5 + 0.4 && abs($0.y) <= 6 + 1.5 + 0.4 })
                    XCTAssertTrue(Set(mesh.vertices.map(\.color)).isSubset(of: [1, 2, 3, 4]))
                    XCTAssertEqual(mesh.vertices.contains { $0.color == 4 }, tiers > 1)
                    for v in mesh.vertices {
                        XCTAssertEqual(Map3DPoint(v.nx, v.ny, v.nz).length, 1, accuracy: 0.001)
                    }
                }
            }
        }
        // Decision 457 (later): the flat-topped roof (盝頂) leaves its
        // middle open, with a ridge round it at the full height.
        for full in [true, false] {
            var mesh = LandmarkMesh(full: full)
            mesh.chineseRoof(9, 6, eaves: 4, over: 1.5, rise: 3.5, sweep: 0.8, kind: .flat(x: 5, y: 3), colours: colours)
            XCTAssertEqual(mesh.vertices.map(\.z).max() ?? 0, 7.5, accuracy: 0.001)
            XCTAssertFalse(mesh.vertices.contains { abs($0.x) < 4.9 && abs($0.y) < 2.9 })
            XCTAssertTrue(mesh.vertices.allSatisfy { abs($0.x) <= 9 + 1.5 + 0.4 && abs($0.y) <= 6 + 1.5 + 0.4 })
        }
    }

    /// Decision 457: each part chosen on its own, the colours paled
    /// together; every hall keeps its parts' order of light to dark.
    func testThePaleColoursKeepTheirOrder() {
        func lightness(_ name: String) -> Float {
            let c = Map3DTaipeiLandmark.palette[name]!
            return (0.2126 * Float(c & 0xFF) + 0.7152 * Float((c >> 8) & 0xFF) + 0.0722 * Float((c >> 16) & 0xFF)) / 255
        }
        for order in [["goldTile", "bracket"], ["hallWhite", "blueTile", "doorway"],
                      // Decision 457 (later): the station's trim, walls and
                      // tiles; the towers' frame and glass.
                      ["trim", "wall", "stationRoof"], ["frame", "glass"]] {
            for (lighter, darker) in zip(order, order.dropFirst()) {
                XCTAssertGreaterThan(lightness(lighter), lightness(darker), "\(lighter) over \(darker)")
            }
        }
        XCTAssertGreaterThan(lightness("bracket"), 0.5)
        var thick = LandmarkMesh(full: true)
        thick.chineseRoof(9, 6, eaves: 4, over: 1.5, rise: 3.5, sweep: 0.8, tiers: 2, tierRise: 2, tierInset: 1.2, lip: 1.2,
                          colours: ChineseRoofColours(tile: 1, ridge: 2, underside: 3, gable: nil, wall: 4))
        XCTAssertEqual(thick.vertices.map(\.z).min() ?? 0, 4 - 1.2, accuracy: 0.001)
    }

    /// Decision 457: central Taipei's landmarks stand on OpenStreetMap's
    /// plans (the minimum box of each way, ODbL), within 2 m at the
    /// ground; each within the landmark budget. The ways of Liberty
    /// Square's gate, its two halls (decision 1902) and the Grand Hotel are
    /// drawn round their eaves, so theirs are measured there, and the Presidential Office Building's
    /// leaves out its front porch (way 548610154), decision 1900. The Sun
    /// Yat-sen Memorial Hall's way is its eaves too, and its five flights
    /// of steps lie outside it: the hall is measured over its terrace
    /// (3.05 m), the steps by ``testTheMemorialHallsStepsReachPastItsEaves``.
    func testCentralTaipeiOnOSMsPlans() {
        let plans: [Map3DTaipeiLandmark: (x: Float, y: Float)] = [
            .chiangKaiShekMemorialHall: (124.4, 147.4), // way 1052759757
            .libertySquareGate: (74.7, 17.0), // way 1052759782
            .nationalTheater: (107.9, 103.3), // way 1052759776
            .nationalConcertHall: (102.9, 103.3), // way 1052759775
            .presidentialOffice: (131.9, 92.9), // relation 206817, way 39239021
            .ximenRedHouse: (91.7, 47.8), // way 222080307
            .sunYatSenMemorialHall: (108.7, 112.5), // way 189788192
            .grandHotel: (109.8, 74.2), // way 25202548
            .northGate: (15.1, 11.4), // way 238316480
            .eastGate: (17.7, 13.5), // way 209580573
            .southGate: (33.8, 19.6), // way 245993047
            .smallSouthGate: (13.5, 12.5), // way 246651384
        ]
        for (landmark, plan) in plans {
            for model in [landmark.model(full: true), landmark.model(full: false)] {
                let ground = model.vertices.filter {
                    switch landmark {
                    case .libertySquareGate, .nationalTheater, .nationalConcertHall, .grandHotel: true
                    case .presidentialOffice: $0.z < 0.01 && !(abs($0.x) < 10 && $0.y < -40)
                    case .sunYatSenMemorialHall: $0.z > Self.memorialHallTerrace
                    default: $0.z < 0.01
                    }
                }
                let xs = ground.map(\.x), ys = ground.map(\.y)
                XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), plan.x, accuracy: 2, "\(landmark)")
                XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), plan.y, accuracy: 2, "\(landmark)")
                XCTAssertEqual(((xs.max() ?? 0) + (xs.min() ?? 0)) / 2, 0, accuracy: 2, "\(landmark)")
                XCTAssertEqual(((ys.max() ?? 0) + (ys.min() ?? 0)) / 2, 0, accuracy: 2, "\(landmark)")
            }
            XCTAssertLessThanOrEqual(landmark.model(full: true).indices.count / 3, 6_000, "\(landmark)")
            XCTAssertLessThanOrEqual(landmark.model(full: false).indices.count / 3, 2_500, "\(landmark)")
        }
        XCTAssertEqual(Set(plans.keys).count, Map3DTaipeiLandmark.allCases.count - 10)
        // Each stands within 2 m of its way's minimum box's middle.
        let middles: [Map3DTaipeiLandmark: (Double, Double)] = [
            .chiangKaiShekMemorialHall: (25.03468, 121.52172), .libertySquareGate: (25.03665, 121.51772),
            .nationalTheater: (25.03532, 121.51822), .nationalConcertHall: (25.03700, 121.51922),
            .presidentialOffice: (25.03999, 121.51198), .ximenRedHouse: (25.04208, 121.50651),
            .sunYatSenMemorialHall: (25.04000, 121.56029), .grandHotel: (25.07856, 121.52626),
            .northGate: (25.04773, 121.51122), .eastGate: (25.03902, 121.51768),
            .southGate: (25.03513, 121.51502), .smallSouthGate: (25.03691, 121.50809),
        ]
        XCTAssertEqual(Set(middles.keys), Set(plans.keys))
        for (landmark, (latitude, longitude)) in middles {
            XCTAssertEqual(landmark.latitude, latitude, accuracy: 2 / 110_774, "\(landmark)")
            XCTAssertEqual(landmark.longitude, longitude, accuracy: 2 / 100_870, "\(landmark)")
        }
        // None in the colour of Taipei Main Station's crown, which the tests
        // below count the station by.
        for landmark in Set(plans.keys).union([.shinKongLifeTower]) {
            XCTAssertFalse(landmark.model(full: true).vertices.contains { $0.color == Self.crownTrim }, "\(landmark)")
        }
    }

    /// Just over the Sun Yat-sen Memorial Hall's terrace (3.05 m) and the
    /// walls of its stairs: what is higher is the hall itself.
    private static let memorialHallTerrace: Float = 3.2

    /// Decision 1910: the Sun Yat-sen Memorial Hall's five flights of steps
    /// (OSM's `highway=steps` ways 312174840 to the south, 1334831338 and
    /// 1334831362 east and west, 312174837 and 312174838 to the north) are
    /// all that stands past its eaves (way 189788192): each comes down to
    /// the ground 4.9 m to 6.5 m past the corners of its eaves, close by and
    /// far off.
    func testTheMemorialHallsStepsReachPastItsEaves() throws {
        for full in [true, false] {
            let vertices = Map3DTaipeiLandmark.sunYatSenMemorialHall.model(full: full).vertices
            let hall = vertices.filter { $0.z > Self.memorialHallTerrace }, low = vertices.filter { $0.z <= Self.memorialHallTerrace }
            let west = try XCTUnwrap(hall.map(\.x).min()), east = try XCTUnwrap(hall.map(\.x).max())
            let south = try XCTUnwrap(hall.map(\.y).min()), north = try XCTUnwrap(hall.map(\.y).max())
            let past: [(name: String, reach: Float, foot: [Map3DVertex])] = [
                ("south", south - (low.map(\.y).min() ?? 0), low.filter { $0.y < south - 0.5 }),
                ("north", (low.map(\.y).max() ?? 0) - north, low.filter { $0.y > north + 0.5 }),
                ("west", west - (low.map(\.x).min() ?? 0), low.filter { $0.x < west - 0.5 }),
                ("east", (low.map(\.x).max() ?? 0) - east, low.filter { $0.x > east + 0.5 }),
            ]
            for (name, reach, foot) in past {
                let expected: Float = name == "south" ? 4.95 : name == "north" ? 6.46 : 6.35
                XCTAssertEqual(reach, expected, accuracy: 0.1, "\(name) \(full)")
                // Steps alone, down to the ground: lower than the terrace.
                XCTAssertEqual(foot.map(\.z).min() ?? 1, 0, accuracy: 0.001, "\(name) \(full)")
                XCTAssertLessThan(foot.map(\.z).max() ?? 9, 3.05, "\(name) \(full)")
            }
            // One flight in front, 26.8 m wide between its walls; two
            // behind, clear of each other in the middle.
            let front = past[0].foot.map(\.x), back = past[1].foot.map(\.x)
            XCTAssertEqual((front.max() ?? 0) - (front.min() ?? 0), 28, accuracy: 1.5, "\(full)")
            XCTAssertTrue(back.contains { $0 < -5 } && back.contains { $0 > 5 } && !back.contains { abs($0) < 5 }, "\(full)")
        }
    }

    /// Decisions 1900, 1902 and 1910: standing, each point of the studio's eleven models is
    /// where its survey has it, metres east and north of the landmark's
    /// place, not turned; in their materials' colours, close by and far off
    /// the same size; the Grand Hotel's entrance is its porte-cochère's
    /// front, 13.90 m west and 34.40 m south.
    func testTheStudiosModelsStandAsSurveyed() throws {
        // West, east, south, north, top (metres).
        let bounds: [Map3DTaipeiLandmark: [Float]] = [
            .chiangKaiShekMemorialHall: [-74.09, 94.09, -89.54, 78.66, 70],
            .libertySquareGate: [-23.66, 23.66, -34.44, 34.44, 30],
            .taipeiMainStation: [-88.82, 88.82, -76.86, 76.86, 48],
            .presidentialOffice: [-51.88, 52.69, -68.50, 69.81, 60],
            .ximenRedHouse: [-46.35, 46.12, -20.98, 31.47, 15.4],
            .grandHotel: [-58.49, 63.96, -41.83, 54.31, 87],
            .nationalTheater: [-63.57, 58.42, -62.85, 52.80, 37],
            .nationalConcertHall: [-56.08, 61.70, -51.46, 61.51, 37],
            .kaohsiung85SkyTower: [-54.66, 54.66, -78.35, 78.35, 378],
            .shinKongLifeTower: [-20.32, 20.42, -42.26, 39.03, 244.15],
            .sunYatSenMemorialHall: [-60.85, 60.98, -61.83, 63.77, 30],
        ]
        XCTAssertEqual(Set(bounds.keys), Set(Map3DTaipeiLandmark.allCases.filter { $0.studio != nil }))
        for (landmark, expected) in bounds {
            let studio = try XCTUnwrap(landmark.studio)
            for full in [true, false] {
                let name = full ? studio.name : studio.name + "-far"
                let data = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(studio.encoded[name]), options: .ignoreUnknownCharacters))
                let surveyed = try XCTUnwrap(LandmarkMesh.decodedLandmark(Array(data), full: full, palette: studio.palette, glass: studio.glass))
                let placed = landmark.model(full: full).placed(origin: .zero, ground: 0, rotation: landmark.rotation)
                XCTAssertEqual(placed.vertices.count, surveyed.vertices.count, name)
                for (a, b) in zip(placed.vertices, surveyed.vertices) {
                    XCTAssertLessThan((Map3DPoint(a.x, a.y, a.z) - Map3DPoint(b.x, b.z, -b.y)).length, 0.001, name)
                    XCTAssertGreaterThan(Map3DPoint(a.nx, a.ny, a.nz).dot(Map3DPoint(b.nx, b.nz, -b.ny)), 0.9999, name)
                }
                let east = placed.vertices.map(\.x), north = placed.vertices.map { -$0.z }, up = placed.vertices.map(\.y)
                let measured = [east.min(), east.max(), north.min(), north.max(), up.max()].map { $0 ?? 0 }
                for (m, e) in zip(measured, expected) { XCTAssertEqual(m, e, accuracy: 0.02, name) }
            }
            XCTAssertEqual(Set(landmark.model(full: true).vertices.map(\.color)), Set(studio.palette), studio.name)
        }
        // Decision 1902: the two halls' doors, windows and the walls behind
        // their columns are lit, the passages under their terraces are not.
        for hall in [Map3DTaipeiLandmark.nationalTheater, .nationalConcertHall] {
            for full in [true, false] {
                let lit = hall.model(full: full).vertices.filter { $0.layer == Map3DVertex.curtainGlass }
                XCTAssertEqual(Set(lit.map(\.color)), [Map3DPalette.tymetroDark, Map3DPalette.paneSky], "\(hall)")
                let walls = hall.model(full: full).vertices.filter { $0.layer == Map3DVertex.floodlit }
                XCTAssertEqual(Set(walls.map(\.color)), [Map3DPalette.limestoneWarm], "\(hall)")
                XCTAssertTrue((lit + walls).allSatisfy { $0.z >= 3.5 && $0.z < 20 }, "\(hall)")
            }
        }
        // Decision 1910: the Memorial Hall's windows, doors and brick walls
        // behind its columns are lit, its name board on the front beam is
        // no window.
        for full in [true, false] {
            let vertices = Map3DTaipeiLandmark.sunYatSenMemorialHall.model(full: full).vertices
            let lit = vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertEqual(Set(lit.map(\.color)), [Map3DPalette.tymetroDark, Map3DPalette.paneSky])
            XCTAssertTrue(lit.allSatisfy { $0.y > -45 && $0.z > 3 })
            XCTAssertEqual(Set(vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color)), [Map3DPalette.heritageBrick])
            let board = vertices.filter { $0.color == Map3DPalette.tymetroDark && $0.y < -45 }
            XCTAssertFalse(board.isEmpty)
            XCTAssertTrue(board.allSatisfy { $0.layer == Map3DVertex.plain && $0.z > 17 })
        }
        let hotel = Map3DTaipeiLandmark.grandHotel, entrance = try XCTUnwrap(hotel.hillsideEntrance)
        let r = hotel.rotation * .pi / 180
        XCTAssertEqual(entrance.x * cos(r) - entrance.y * sin(r), -13.90, accuracy: 0.01)
        XCTAssertEqual(entrance.x * sin(r) + entrance.y * cos(r), -34.40, accuracy: 0.01)
    }

    /// Decision 431: Kaohsiung Main Station's canopy (OSM relation 14940189,
    /// way 1298938821) matches OpenStreetMap's dimensions within 2 m, with
    /// outward normals, and stands clear of surface track while allowing
    /// underground track.
    func testKaohsiungMainStation() throws {
        let station = Map3DTaipeiLandmark.kaohsiungMainStation
        for model in [station.model(full: true), station.model(full: false)] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            let length = (xs.max() ?? 0) - (xs.min() ?? 0)
            let width = (ys.max() ?? 0) - (ys.min() ?? 0)
            let height = (zs.max() ?? 0) - (zs.min() ?? 0)
            XCTAssertEqual(length, Self.kaohsiungCanopyLength, accuracy: 2.0)
            XCTAssertEqual(width, Self.kaohsiungCanopyWidth, accuracy: 2.0)
            XCTAssertEqual(height, Self.kaohsiungHotelHeight, accuracy: 0.01)
            XCTAssertEqual(model.vertices.filter { $0.color == Self.canopyGrass }.map(\.z).max() ?? 0, Self.kaohsiungCanopyHeight, accuracy: 2.0)
            // The towers on OSM's plans (ways 1298938833, 1298938834:
            // 58.7 m × 104.2 m and 54.2 m × 57.5 m), the offices west of
            // the hotel.
            for (plan, top, size) in [(LandmarkMesh.kaohsiungOffices, Self.kaohsiungOfficesHeight, (x: Float(58.7), y: Float(104.2))),
                                      (LandmarkMesh.kaohsiungHotel, Self.kaohsiungHotelHeight, (x: 54.2, y: 57.5))] {
                let xs = plan.map(\.x), ys = plan.map(\.y)
                XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), size.x, accuracy: 0.5)
                XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), size.y, accuracy: 0.5)
                let roof = model.vertices.filter { abs($0.z - top) < 0.01 && $0.color == Self.flatRoof }
                XCTAssertTrue(roof.contains { $0.x >= (xs.min() ?? 0) && $0.x <= (xs.max() ?? 0) })
            }
            // Canopy grass faces upward; canopy soffit faces downward.
            let grass = model.vertices.filter { $0.color == Self.canopyGrass }
            XCTAssertFalse(grass.isEmpty)
            XCTAssertTrue(grass.allSatisfy { $0.nz > 0 })
        }
        let kaohsiungAnchor = GeoAnchor(latitudeDegrees: station.latitude, longitudeDegrees: station.longitude)!
        let world = GameWorld.newGame(anchor: kaohsiungAnchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let built = builder.addTaipeiLandmarks(frame: frame)
        XCTAssertEqual(Set(built.keys), [station])
        XCTAssertEqual(triangles(builder.nearMeshes), station.model(full: true).indices.count / 3)
        XCTAssertEqual(triangles(builder.farMeshes), station.model(full: false).indices.count / 3)
        XCTAssertTrue(builder.keptColours.contains(Self.canopyGrass))
        let middle = builder.point(x: frame.middleX, y: frame.middleY, height: 0)
        let line = stride(from: Float(-300), through: 300, by: 2).map { middle + Map3DPoint($0, 0, 20) }
        var blocked = self.builder(world)
        blocked.state.track.trackLines = [(line, .surface)]
        XCTAssertTrue(blocked.addTaipeiLandmarks(frame: frame).isEmpty)
        var tunnel = self.builder(world)
        tunnel.state.track.trackLines = [(line, .tunnel)]
        XCTAssertEqual(Set(tunnel.addTaipeiLandmarks(frame: frame).keys), [station])
    }

    /// Kaohsiung Main Station clears the ground under its canopy, halls and
    /// towers, not the whole rectangle round its arms (672 m by 340 m,
    /// 66 cells, which left the blocks between the arms with no building,
    /// real or the game's own).
    func testKaohsiungMainStationLeavesTheBlocksBetweenItsArms() throws {
        let station = Map3DTaipeiLandmark.kaohsiungMainStation
        let world = GameWorld.newGame(anchor: GeoAnchor(latitudeDegrees: station.latitude, longitudeDegrees: station.longitude)!)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let cleared = try XCTUnwrap(builder.addTaipeiLandmarks(frame: frame)[station])
        let middle = builder.point(x: frame.middleX, y: frame.middleY, height: 0)
        let whole = builder.cells(under: LandmarkMesh.corners(station.clearing, origin: middle, rotation: station.rotation))
        XCTAssertTrue(cleared.isSubset(of: whole))
        XCTAssertLessThan(cleared.count * 3, whole.count * 2, "\(cleared.count) of \(whole.count) cells")
        // Nothing of the model stands on ground left to the city.
        let model = station.model(full: true).placed(origin: middle, ground: 0, rotation: station.rotation)
        XCTAssertTrue(model.vertices.allSatisfy { cleared.contains(builder.chunk(of: Map3DPoint($0.x, 0, $0.z))) })
        // Under the east arm, cleared; the block north of it, the city's.
        XCTAssertTrue(cleared.contains(builder.chunk(of: middle + Map3DPoint(250, 0, 10))))
        XCTAssertFalse(cleared.contains(builder.chunk(of: middle + Map3DPoint(250, 0, -150))))
        XCTAssertFalse(cleared.contains(builder.chunk(of: middle + Map3DPoint(-250, 0, 150))))
        // The others keep their whole clearing: Taipei Main Station's.
        let taipei = GameWorld.newGame(anchor: anchor)
        let taipeiFrame = try XCTUnwrap(RealWorldFrame(world: taipei))
        var other = self.builder(taipei)
        let place = taipeiFrame.worldPosition(latitude: Map3DTaipeiLandmark.taipeiMainStation.latitude,
                                              longitude: Map3DTaipeiLandmark.taipeiMainStation.longitude)
        let corners = LandmarkMesh.corners(Map3DTaipeiLandmark.taipeiMainStation.clearing, origin: other.point(x: place.x, y: place.y, height: 0),
                                           rotation: Map3DTaipeiLandmark.taipeiMainStation.rotation)
        XCTAssertEqual(other.addTaipeiLandmarks(frame: taipeiFrame)[.taipeiMainStation], other.cells(under: corners))
    }

    /// A triangle and a square across the ground: apart only when a side
    /// of either parts them.
    func testATriangleReachesASquare() {
        typealias B = Map3DScene.Builder
        let box: (minX: Float, minZ: Float, maxX: Float, maxZ: Float) = (0, 0, 64, 64)
        XCTAssertTrue(B.triangle([(10, 10), (20, 10), (10, 20)], reaches: box))                // inside it
        XCTAssertTrue(B.triangle([(-100, -100), (300, -100), (-100, 300)], reaches: box))      // round it
        XCTAssertTrue(B.triangle([(-10, 32), (32, -10), (-10, -10)], reaches: box))            // across a corner
        XCTAssertFalse(B.triangle([(70, 0), (90, 0), (70, 20)], reaches: box))                 // beside it
        // Its span reaches the square's corner, its long side does not.
        XCTAssertFalse(B.triangle([(-40, 60), (60, -40), (-40, -40)], reaches: (40, 40, 64, 64)))
    }

    /// Decision 548, the studio's model since decision 1902: Kaohsiung 85
    /// Sky Tower's podium (OSM way 34170948), twin wings either side of the
    /// open gate (ways 344740871 & 344740872), the tower standing over them
    /// (way 344740874), pyramidal crown (way 345038766) and spire (way
    /// 345038767) match OpenStreetMap's dimensions within 2 m, keep the gate
    /// open, and stand clear of surface track while allowing underground
    /// track.
    func testKaohsiung85SkyTower() throws {
        let tower = Map3DTaipeiLandmark.kaohsiung85SkyTower
        let green = Map3DPalette.patinaGreen
        for model in [tower.model(full: true), tower.model(full: false)] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), Self.kaohsiung85Length, accuracy: 2.0)
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), Self.kaohsiung85Width, accuracy: 2.0)
            XCTAssertEqual((zs.max() ?? 0) - (zs.min() ?? 0), Self.kaohsiung85Height, accuracy: 0.01)
            let ground = model.vertices.filter { $0.z < 0.01 }
            let gxs = ground.map(\.x), gys = ground.map(\.y)
            XCTAssertEqual((gxs.max() ?? 0) - (gxs.min() ?? 0), Self.kaohsiung85Length, accuracy: 2.0)
            XCTAssertEqual((gys.max() ?? 0) - (gys.min() ?? 0), Self.kaohsiung85Width, accuracy: 2.0)
            XCTAssertEqual(((gxs.max() ?? 0) + (gxs.min() ?? 0)) / 2, 0, accuracy: 2.0)
            XCTAssertEqual(((gys.max() ?? 0) + (gys.min() ?? 0)) / 2, 0, accuracy: 2.0)
            // The gate between the wings (ways 344740871 & 344740872), 28.9 m
            // wide, is open from the podium's stepped gable (71 m) up to the
            // tower's lintel.
            XCTAssertFalse(model.vertices.contains { abs($0.x) < 14 && abs($0.y) < 24 && $0.z > 71 && $0.z < 142 })
            XCTAssertTrue(model.vertices.contains { $0.x < -30 && $0.z > 100 && $0.z < 185 })
            XCTAssertTrue(model.vertices.contains { $0.x > 30 && $0.z > 100 && $0.z < 185 })
            // The tower over the gate (way 344740874): its underside at 145 m
            // looks down, and it rises to the pyramidal crown (way 345038766).
            let underside = model.vertices.filter { $0.color == Map3DPalette.tymetroDark && abs($0.z - 145) < 0.1 }
            XCTAssertFalse(underside.isEmpty)
            XCTAssertTrue(underside.allSatisfy { $0.nz < -0.9 })
            let crown = model.vertices.filter { $0.color == green && $0.z > 334 }
            XCTAssertEqual(crown.map(\.z).max() ?? 0, Self.kaohsiung85CrownHeight, accuracy: 2.0)
            XCTAssertFalse(model.vertices.contains { $0.color == Self.wall })
            // After dark: the green glass of the wings and the tower glows up
            // to its top, the crown is floodlit and the mast's tip is a light.
            let glowing = model.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertEqual(glowing.map(\.z).max() ?? 0, Self.kaohsiung85Height, accuracy: 0.01)
            XCTAssertTrue(glowing.allSatisfy { $0.z >= Map3DKaohsiung85Tower.tipFrom })
            XCTAssertTrue(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.allSatisfy { $0.z >= Map3DKaohsiung85Tower.crownFrom })
            let glass = model.vertices.filter { $0.layer == Map3DVertex.towerGlass }
            XCTAssertTrue(glass.allSatisfy { $0.color == green && abs($0.nz) < 0.7 && $0.v <= 0 })
            XCTAssertTrue(glass.contains { $0.z > 290 } && glass.contains { $0.z < 100 }, "\(glass.map(\.z).min() ?? 0) to \(glass.map(\.z).max() ?? 0)")
        }
        let towerAnchor = GeoAnchor(latitudeDegrees: tower.latitude, longitudeDegrees: tower.longitude)!
        let world = GameWorld.newGame(anchor: towerAnchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let built = builder.addTaipeiLandmarks(frame: frame)
        let baySet: Set<Map3DTaipeiLandmark> = [tower, .kaohsiungMusicCenter]
        XCTAssertEqual(Set(built.keys), baySet)
        XCTAssertEqual(triangles(builder.nearMeshes), baySet.reduce(0) { $0 + $1.model(full: true).indices.count / 3 })
        XCTAssertEqual(triangles(builder.farMeshes), baySet.reduce(0) { $0 + $1.model(full: false).indices.count / 3 })
        XCTAssertTrue(builder.keptColours.contains(green))
        let middle = builder.point(x: frame.middleX, y: frame.middleY, height: 0)
        let line = stride(from: Float(-120), through: 120, by: 2).map { middle + Map3DPoint($0, 0, 10) }
        var blocked = self.builder(world)
        blocked.state.track.trackLines = [(line, .surface)]
        XCTAssertEqual(Set(blocked.addTaipeiLandmarks(frame: frame).keys), [.kaohsiungMusicCenter])
        var tunnel = self.builder(world)
        tunnel.state.track.trackLines = [(line, .tunnel)]
        XCTAssertEqual(Set(tunnel.addTaipeiLandmarks(frame: frame).keys), baySet)
    }

    /// Decision 550, the studio's model since decision 1910: Taipei Shin
    /// Kong Life Tower's size over all and on the ground (OSM way
    /// 204711206 without its porch), the roofs of its stepped podium, the
    /// northern bay's and the shaft's, and its crown, each by itself, lit
    /// after dark, and it stands clear of surface track while allowing
    /// underground track.
    func testShinKongLifeTower() throws {
        let tower = Map3DTaipeiLandmark.shinKongLifeTower
        let brown = Map3DPalette.timber
        for model in [tower.model(full: true), tower.model(full: false)] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), Self.shinKongLength, accuracy: 0.1)
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), Self.shinKongWidth, accuracy: 0.1)
            XCTAssertEqual((zs.max() ?? 0) - (zs.min() ?? 0), Self.shinKongHeight, accuracy: 0.01)
            let ground = model.vertices.filter { $0.z < 0.01 }
            let gxs = ground.map(\.x), gys = ground.map(\.y)
            XCTAssertEqual((gxs.max() ?? 0) - (gxs.min() ?? 0), Self.shinKongGroundLength, accuracy: 0.1)
            XCTAssertEqual((gys.max() ?? 0) - (gys.min() ?? 0), Self.shinKongGroundWidth, accuracy: 0.1)
            XCTAssertEqual(((gxs.max() ?? 0) + (gxs.min() ?? 0)) / 2, 0, accuracy: 2.0)
            XCTAssertEqual(((gys.max() ?? 0) + (gys.min() ?? 0)) / 2, 0, accuracy: 2.0)
            // The podium's three roofs, the northern bay's and the shaft's,
            // each looking up; the bay stands north of the shaft.
            let roofs = model.vertices.filter { $0.nz > 0.99 }
            for height: Float in [46.56, 63.20, 78.56, 86.24, Self.shinKongShaftHeight] {
                XCTAssertTrue(roofs.contains { abs($0.z - height) < 0.02 }, "\(height)")
            }
            let bay = roofs.filter { abs($0.z - 86.24) < 0.02 }
            XCTAssertGreaterThan(bay.map(\.x).min() ?? 0, 15)
            // It stands in steps: the store, the shaft over it and the
            // crown over that, each shorter than what carries it.
            func length(_ heights: ClosedRange<Float>) -> Float {
                let xs = model.vertices.filter { heights.contains($0.z) }.map(\.x)
                return (xs.max() ?? 0) - (xs.min() ?? 0)
            }
            XCTAssertGreaterThan(length(30...46), 70)
            XCTAssertEqual(length(100...180), 46.1, accuracy: 0.3)
            XCTAssertLessThan(length(220...244.15), 24)
            // The crown: its red granite, the slate pyramid and the mast.
            let pyramid = model.vertices.filter { $0.color == Map3DPalette.slateRoofTile }
            XCTAssertEqual(pyramid.map(\.z).max() ?? 0, Self.shinKongCrownHeight, accuracy: 0.1)
            XCTAssertTrue(model.vertices.filter { $0.color == Map3DPalette.heritageBrick }.allSatisfy { $0.z > 200 })
            XCTAssertFalse(model.vertices.contains { $0.color == Self.wall })
            // After dark: the crown floodlit, the mast's tip a light, and
            // windows up the store and the shaft.
            let glowing = model.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertEqual(glowing.map(\.z).max() ?? 0, Self.shinKongHeight, accuracy: 0.01)
            XCTAssertTrue(glowing.allSatisfy { $0.z >= Map3DShinKongLifeTower.tipFrom })
            XCTAssertTrue(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.allSatisfy { $0.z >= Map3DShinKongLifeTower.crownFrom })
            let glass = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertEqual(Set(glass.map(\.color)), [Map3DPalette.glazing, Map3DPalette.paneSky, Map3DPalette.commPanelGlass])
            XCTAssertTrue(glass.contains { $0.z > 190 } && glass.contains { $0.z < 40 })
        }
        let towerAnchor = GeoAnchor(latitudeDegrees: tower.latitude, longitudeDegrees: tower.longitude)!
        let world = GameWorld.newGame(anchor: towerAnchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let built = builder.addTaipeiLandmarks(frame: frame)
        let taken = try XCTUnwrap(built[tower])
        XCTAssertGreaterThanOrEqual(taken.count, 4)
        let middle = builder.point(x: frame.middleX, y: frame.middleY, height: 0)
        XCTAssertTrue(taken.contains(builder.chunk(of: middle)))
        XCTAssertTrue(builder.keptColours.contains(brown))
        let line = stride(from: Float(-120), through: 120, by: 2).map { middle + Map3DPoint($0, 0, 10) }
        var blocked = self.builder(world)
        blocked.state.track.trackLines = [(line, .surface)]
        XCTAssertNil(blocked.addTaipeiLandmarks(frame: frame)[tower])
        var tunnel = self.builder(world)
        tunnel.state.track.trackLines = [(line, .tunnel)]
        XCTAssertNotNil(tunnel.addTaipeiLandmarks(frame: frame)[tower])
    }

    /// Decision 1154: Changhua Roundhouse's fan (OSM way 220285047:
    /// 85.03 m × 49.79 m) in its walls within 2 m, its low roof over the
    /// front (7.06 m), its main roof (8.43 m), its 12 smokejack caps
    /// (10.28 m) and the white roof over stalls 5–8's addition reaching
    /// the outline's back; the turntable's courtyard round the focus open
    /// above the tracks; clear of surface track while allowing underground
    /// track.
    func testChanghuaRoundhouse() throws {
        let roundhouse = Map3DTaipeiLandmark.changhuaRoundhouse
        let wall = Map3DPalette.hallWalls[1], roof = Map3DPalette.steel, whiteRoof = Map3DPalette.hallWalls[0]
        let focus = LandmarkMesh.roundhouseFocus
        for model in [roundhouse.model(full: true), roundhouse.model(full: false)] {
            let zs = model.vertices.map(\.z)
            XCTAssertEqual((zs.max() ?? 0) - (zs.min() ?? 0), Self.changhuaRoundhouseHeight, accuracy: 0.01)
            let walls = model.vertices.filter { $0.color == wall }
            let xs = walls.map(\.x), ys = walls.map(\.y)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), Self.changhuaRoundhouseLength, accuracy: 2.0)
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), Self.changhuaRoundhouseWidth, accuracy: 2.0)
            XCTAssertEqual(((xs.max() ?? 0) + (xs.min() ?? 0)) / 2, 0, accuracy: 2.0)
            XCTAssertEqual(((ys.max() ?? 0) + (ys.min() ?? 0)) / 2, 0, accuracy: 2.0)
            XCTAssertEqual(walls.map(\.z).max() ?? 0, Self.changhuaRoundhouseHeight, accuracy: 0.01)
            let roofs = model.vertices.filter { $0.color == roof }.map(\.z)
            XCTAssertTrue(roofs.contains { abs($0 - Self.changhuaRoundhouseCorniceHeight) < 0.02 })
            XCTAssertTrue(roofs.contains { abs($0 - Self.changhuaRoundhouseRoofHeight) < 0.02 })
            let white = model.vertices.filter { $0.color == whiteRoof }
            XCTAssertEqual(white.map(\.y).max() ?? 0, ys.max() ?? 0, accuracy: 0.01)
            XCTAssertFalse(model.vertices.contains {
                (($0.x - focus.x) * ($0.x - focus.x) + ($0.y - focus.y) * ($0.y - focus.y)).squareRoot() < 13.5 && $0.z > 0.5
            })
            XCTAssertFalse(model.vertices.contains { $0.color == Self.wall })
        }
        let roundhouseAnchor = GeoAnchor(latitudeDegrees: roundhouse.latitude, longitudeDegrees: roundhouse.longitude)!
        let world = GameWorld.newGame(anchor: roundhouseAnchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let built = builder.addTaipeiLandmarks(frame: frame)
        XCTAssertEqual(Set(built.keys), [roundhouse])
        // With decision 581's later parked locomotives (Map3DRoundhouseStockTests).
        XCTAssertEqual(triangles(builder.nearMeshes),
                       roundhouse.trianglesWithYard(full: true) + Map3DRoundhouseStock.model(full: true).indices.count / 3)
        XCTAssertEqual(triangles(builder.farMeshes),
                       roundhouse.trianglesWithYard(full: false) + Map3DRoundhouseStock.model(full: false).indices.count / 3)
        XCTAssertTrue(builder.keptColours.contains(Map3DPalette.hallWalls[0]))
        let middle = builder.point(x: frame.middleX, y: frame.middleY, height: 0)
        let line = stride(from: Float(-120), through: 120, by: 2).map { middle + Map3DPoint($0, 0, 10) }
        var blocked = self.builder(world)
        blocked.state.track.trackLines = [(line, .surface)]
        XCTAssertTrue(blocked.addTaipeiLandmarks(frame: frame).isEmpty)
        var tunnel = self.builder(world)
        tunnel.state.track.trackLines = [(line, .tunnel)]
        XCTAssertEqual(Set(tunnel.addTaipeiLandmarks(frame: frame).keys), [roundhouse])
    }

    /// Decision 592: Kaohsiung Great Harbor Bridge (OSM relation 15430334,
    /// bridge outline way 1137765107 & swing span way 840552016: 126.44 m ×
    /// 15.38 m × 36.0 m), Kaohsiung Music Center (OSM relation 6459914 &
    /// Wave Tower / Hi-Ing Auditorium Hall way 913343429: 184.57 m × 99.39 m
    /// × 68.0 m), Gushan Ferry Terminal (OSM node 3921289758, ways 205060865,
    /// 388956314 & 588103933: 35.02 m × 56.60 m × 12.0 m), and Cijin Ferry
    /// Terminal (OSM node 3921289548, ways 255744758, 388956315 & 388956316:
    /// 72.83 m × 34.26 m × 23.0 m) match OpenStreetMap's dimensions within
    /// 2 m, and stand clear of surface track while allowing underground track.
    func testKaohsiungHarborLandmarks() throws {
        let bridge = Map3DTaipeiLandmark.greatHarborBridge
        let musicCenter = Map3DTaipeiLandmark.kaohsiungMusicCenter
        let gushan = Map3DTaipeiLandmark.gushanFerryTerminal
        let cijin = Map3DTaipeiLandmark.cijinFerryTerminal
        let vermilion = Map3DColor.rgb(0xDC968A)
        let hallWhite = Map3DColor.rgb(0xF8F7F3)
        let brick = Map3DColor.rgb(0xDDA996)

        for model in [bridge.model(full: true), bridge.model(full: false)] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), Self.greatHarborBridgeLength, accuracy: 2.0)
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), Self.greatHarborBridgeWidth, accuracy: 2.0)
            XCTAssertEqual((zs.max() ?? 0) - (zs.min() ?? 0), Self.greatHarborBridgeHeight, accuracy: 0.01)
            let ground = model.vertices.filter { $0.z < 0.01 }
            let gxs = ground.map(\.x), gys = ground.map(\.y)
            XCTAssertEqual((gxs.max() ?? 0) - (gxs.min() ?? 0), Self.greatHarborBridgeLength, accuracy: 2.0)
            XCTAssertEqual((gys.max() ?? 0) - (gys.min() ?? 0), Self.greatHarborBridgeWidth, accuracy: 2.0)
            XCTAssertEqual(((gxs.max() ?? 0) + (gxs.min() ?? 0)) / 2, 0, accuracy: 2.0)
            XCTAssertEqual(((gys.max() ?? 0) + (gys.min() ?? 0)) / 2, 0, accuracy: 2.0)
            // Elevated whale-back observation deck (6.95 m) & shell arch canopy (11.20 m).
            XCTAssertTrue(model.vertices.contains { $0.color == brick && abs($0.z - Self.greatHarborBridgeObservationHeight) < 0.1 })
            let shell = model.vertices.filter { $0.color == hallWhite && $0.z > 9.0 && $0.z < 12.0 }
            XCTAssertEqual(shell.map(\.z).max() ?? 0, Self.greatHarborBridgeShellHeight, accuracy: 0.2)
            XCTAssertFalse(model.vertices.contains { $0.color == Self.wall })
        }

        for model in [musicCenter.model(full: true), musicCenter.model(full: false)] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), Self.kaohsiungMusicCenterLength, accuracy: 2.0)
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), Self.kaohsiungMusicCenterWidth, accuracy: 2.0)
            XCTAssertEqual((zs.max() ?? 0) - (zs.min() ?? 0), Self.kaohsiungMusicCenterHeight, accuracy: 0.01)
            let ground = model.vertices.filter { $0.z < 0.01 }
            let gxs = ground.map(\.x), gys = ground.map(\.y)
            XCTAssertEqual((gxs.max() ?? 0) - (gxs.min() ?? 0), 180.46, accuracy: 0.05)
            XCTAssertEqual((gys.max() ?? 0) - (gys.min() ?? 0), 95.02, accuracy: 0.05)
            XCTAssertEqual(((gxs.max() ?? 0) + (gxs.min() ?? 0)) / 2, 0, accuracy: 2.0)
            XCTAssertEqual(((gys.max() ?? 0) + (gys.min() ?? 0)) / 2, 0, accuracy: 2.0)
            // Decision 1884: the hall's dome (27.93 m) and the low tower (58 m).
            let hall = model.vertices.filter { $0.x > 25.0 }
            XCTAssertEqual(hall.map(\.z).max() ?? 0, Self.kaohsiungMusicCenterAuditoriumHeight, accuracy: 0.1)
            let low = model.vertices.filter { $0.x < -50.0 }
            XCTAssertEqual(low.map(\.z).max() ?? 0, Self.kaohsiungMusicCenterLowTowerHeight, accuracy: 0.1)
            XCTAssertFalse(model.vertices.contains { $0.color == Self.wall })
        }

        for model in [gushan.model(full: true), gushan.model(full: false)] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), Self.gushanFerryWidth, accuracy: 2.0)
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), Self.gushanFerryLength, accuracy: 2.0)
            XCTAssertEqual((zs.max() ?? 0) - (zs.min() ?? 0), Self.gushanFerryHeight, accuracy: 0.01)
            let ground = model.vertices.filter { $0.z < 0.01 }
            let gxs = ground.map(\.x), gys = ground.map(\.y)
            XCTAssertEqual((gxs.max() ?? 0) - (gxs.min() ?? 0), Self.gushanFerryWidth, accuracy: 2.0)
            XCTAssertEqual((gys.max() ?? 0) - (gys.min() ?? 0), Self.gushanFerryLength, accuracy: 2.0)
            XCTAssertEqual(((gxs.max() ?? 0) + (gxs.min() ?? 0)) / 2, 0, accuracy: 2.0)
            XCTAssertEqual(((gys.max() ?? 0) + (gys.min() ?? 0)) / 2, 0, accuracy: 2.0)
            // Wave-arched waiting gallery roof (way 205060865: 6.20 m) & 2-storey terminal parapet (way 588103933: 10.50 m).
            let galleryWave = model.vertices.filter { $0.y > 0 && $0.z > 5.5 }
            XCTAssertEqual(galleryWave.map(\.z).max() ?? 0, Self.gushanFerryWaveHeight, accuracy: 0.1)
            XCTAssertTrue(model.vertices.contains { $0.color == Self.flatRoof && abs($0.z - Self.gushanFerryRoofHeight) < 0.1 })
            XCTAssertFalse(model.vertices.contains { $0.color == Self.wall })
        }

        for model in [cijin.model(full: true), cijin.model(full: false)] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), Self.cijinFerryLength, accuracy: 2.0)
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), Self.cijinFerryWidth, accuracy: 2.0)
            XCTAssertEqual((zs.max() ?? 0) - (zs.min() ?? 0), Self.cijinFerryHeight, accuracy: 0.01)
            let ground = model.vertices.filter { $0.z < 0.01 }
            let gxs = ground.map(\.x), gys = ground.map(\.y)
            XCTAssertEqual((gxs.max() ?? 0) - (gxs.min() ?? 0), Self.cijinFerryLength, accuracy: 2.0)
            XCTAssertEqual((gys.max() ?? 0) - (gys.min() ?? 0), Self.cijinFerryWidth, accuracy: 2.0)
            XCTAssertEqual(((gxs.max() ?? 0) + (gxs.min() ?? 0)) / 2, 0, accuracy: 2.0)
            XCTAssertEqual(((gys.max() ?? 0) + (gys.min() ?? 0)) / 2, 0, accuracy: 2.0)
            // Main red-brick building (way 255744758: 72.83 m × 19.52 m), flanking turrets (14.80 m) & octagonal tower roof (21.50 m).
            let buildingGround = ground.filter { $0.y < 3.0 }
            XCTAssertEqual((buildingGround.map(\.y).max() ?? 0) - (buildingGround.map(\.y).min() ?? 0), Self.cijinFerryBuildingWidth, accuracy: 2.0)
            XCTAssertTrue(model.vertices.contains { $0.color == vermilion && abs($0.z - Self.cijinFerryTurretHeight) < 0.1 })
            XCTAssertTrue(model.vertices.contains { $0.color == vermilion && abs($0.z - Self.cijinFerryTowerRoofHeight) < 0.1 })
            XCTAssertFalse(model.vertices.contains { $0.color == Self.wall })
        }

        let harborAnchor = GeoAnchor(latitudeDegrees: bridge.latitude, longitudeDegrees: bridge.longitude)!
        let world = GameWorld.newGame(anchor: harborAnchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let built = builder.addTaipeiLandmarks(frame: frame)
        let harborSet: Set<Map3DTaipeiLandmark> = [bridge, musicCenter, gushan, cijin]
        XCTAssertEqual(Set(built.keys), harborSet)
        XCTAssertEqual(triangles(builder.nearMeshes), harborSet.reduce(0) { $0 + $1.model(full: true).indices.count / 3 })
        XCTAssertEqual(triangles(builder.farMeshes), harborSet.reduce(0) { $0 + $1.model(full: false).indices.count / 3 })
        let middle = builder.point(x: frame.middleX, y: frame.middleY, height: 0)
        let line = stride(from: Float(-120), through: 120, by: 2).map { middle + Map3DPoint($0, 0, 5) }
        var blocked = self.builder(world)
        blocked.state.track.trackLines = [(line, .surface)]
        XCTAssertEqual(Set(blocked.addTaipeiLandmarks(frame: frame).keys), [musicCenter, gushan, cijin])
        var tunnel = self.builder(world)
        tunnel.state.track.trackLines = [(line, .tunnel)]
        XCTAssertEqual(Set(tunnel.addTaipeiLandmarks(frame: frame).keys), harborSet)
    }

    /// Stood where it is, the station is in full close by and simpler from
    /// afar, in its own colours, and clears the ground under it.
    func testWhereItStands() throws {
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let built = builder.addTaipeiLandmarks(frame: frame)
        let station = Map3DTaipeiLandmark.taipeiMainStation
        // With it, decision 457's central Taipei and decision 550's Shin
        // Kong Life Tower within the scene; 101, the Sun Yat-sen Memorial
        // Hall and the Grand Hotel are not.
        XCTAssertTrue(Set(built.keys).isSuperset(of: [station, .shinKongLifeTower, .northGate, .presidentialOffice, .chiangKaiShekMemorialHall]))
        XCTAssertTrue(built.keys.allSatisfy {
            ![.taipei101, .sunYatSenMemorialHall, .grandHotel, .kaohsiungMainStation, .kaohsiung85SkyTower,
              .changhuaRoundhouse, .greatHarborBridge, .kaohsiungMusicCenter, .gushanFerryTerminal, .cijinFerryTerminal].contains($0)
        })
        let taken = try XCTUnwrap(built[station])
        XCTAssertEqual(triangles(builder.nearMeshes), built.keys.reduce(0) { $0 + $1.model(full: true).indices.count / 3 })
        XCTAssertEqual(triangles(builder.farMeshes), built.keys.reduce(0) { $0 + $1.model(full: false).indices.count / 3 })
        XCTAssertTrue(builder.closeMeshes.isEmpty)
        XCTAssertTrue(builder.keptColours.contains(Self.crownTrim))
        // Its 184 m by 160 m of ground: three 64 m cells each way at least.
        XCTAssertGreaterThanOrEqual(taken.count, 9)
        let middle = builder.point(x: frame.middleX, y: frame.middleY, height: 0)
        XCTAssertTrue(taken.contains(builder.chunk(of: middle)))
        let crown = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.color == Self.crownTrim }
        let xs = crown.map(\.x), zs = crown.map(\.z)
        XCTAssertEqual(((xs.min() ?? 0) + (xs.max() ?? 0)) / 2, middle.x, accuracy: 15)
        XCTAssertEqual(((zs.min() ?? 0) + (zs.max() ?? 0)) / 2, middle.z, accuracy: 15)
    }

    /// Track on the ground through it: not built. Under it, in a tunnel as
    /// the real station's: built.
    func testNotOnTheTrack() throws {
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = builder(world)
        let middle = builder.point(x: frame.middleX, y: frame.middleY, height: 0)
        let line = stride(from: Float(-300), through: 300, by: 2).map { middle + Map3DPoint($0, 0, 30) }
        builder.state.track.trackLines = [(line, .surface)]
        XCTAssertNil(builder.addTaipeiLandmarks(frame: frame)[.taipeiMainStation])
        XCTAssertFalse(builder.nearMeshes.values.contains { $0.vertices.contains { $0.color == Self.crownTrim } })
        var under = self.builder(world)
        under.state.track.trackLines = [(line, .tunnel)]
        XCTAssertNotNil(under.addTaipeiLandmarks(frame: frame)[.taipeiMainStation])
        // 120 m off, clear of it.
        var beside = self.builder(world)
        beside.state.track.trackLines = [(line.map { $0 + Map3DPoint(0, 0, 90) }, .surface)]
        XCTAssertNotNil(beside.addTaipeiLandmarks(frame: frame)[.taipeiMainStation])
    }

    /// A station of the player's beside it is built as Taipei Main
    /// Station, so the station kit would draw its own Taipei there: where
    /// the landmark stands, it draws none.
    func testTheKitsTaipeiGivesWay() throws {
        let start = GameWorld.newGame(anchor: anchor)
        let empty = Map3DScene(world: start)
        let off = Int64(150 * WorldCoordinate.unitsPerMetre), across = Int64(3_000 * WorldCoordinate.unitsPerMetre)
        let y = Int64(empty.originY) - off, x = Int64(empty.originX)
        let world = try newGameLine(through: [PlanPoint(x: x - across, y: y), PlanPoint(x: x, y: y), PlanPoint(x: x + across, y: y)], in: start)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        // The kit's buildings: Taipei's, and the line's two other
        // stations' 3 km off.
        var kit = builder
        let all = kit.addStations(snapshot, frame: frame)
        XCTAssertNotNil(builder.addTaipeiLandmarks(frame: frame)[.taipeiMainStation])
        let others = builder.addStations(snapshot, frame: frame, drawnElsewhere: [.taipei])
        XCTAssertTrue(others.isStrictSubset(of: all))
        let middle = builder.chunk(of: builder.point(x: frame.middleX, y: frame.middleY, height: 0))
        // Within 8 cells (512 m) of the middle's.
        func near(_ cells: Set<Map3DScene.ChunkKey>) -> Bool {
            cells.contains { abs($0.column - middle.column) <= 8 && abs($0.row - middle.row) <= 8 }
        }
        XCTAssertTrue(near(all), "the kit's Taipei, by the middle")
        XCTAssertFalse(near(others))
        // The scene: the landmark's crown, all of it.
        let station = Map3DTaipeiLandmark.taipeiMainStation
        let expected = (station.model(full: true).vertices + station.model(full: false).vertices).filter { $0.color == Self.crownTrim }.count
        XCTAssertEqual(crowns(Map3DScene(world: world)), expected)
    }

    /// KAOHSIUNG-KIT-OVERLAP: a station at or beside Kaohsiung Main Station
    /// takes the `.kaohsiung` kit profile, whose 148 × 138 m green-canopy
    /// house must give way where the Kaohsiung Main Station landmark stands
    /// (both for a surface station beside its body and an underground station
    /// beneath it).
    func testTheKitsKaohsiungGivesWay() throws {
        let kaohsiungAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: Map3DTaipeiLandmark.kaohsiungMainStation.latitude,
                                                      longitudeDegrees: Map3DTaipeiLandmark.kaohsiungMainStation.longitude))
        let start = GameWorld.newGame(anchor: kaohsiungAnchor)
        let empty = Map3DScene(world: start)
        // 200 m south of the landmark's centre: clear of its 142 m half-width
        // body so the landmark stands, yet within the kit's 300 m realReach.
        let off = Int64(200 * WorldCoordinate.unitsPerMetre), across = Int64(3_000 * WorldCoordinate.unitsPerMetre)
        let y = Int64(empty.originY) - off, x = Int64(empty.originX)
        let world = try newGameLine(through: [PlanPoint(x: x - across, y: y), PlanPoint(x: x, y: y), PlanPoint(x: x + across, y: y)], in: start)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        // Without drawnElsewhere, the kit builds its own Kaohsiung house near
        // the middle; with `.kaohsiung` in drawnElsewhere, it gives way.
        var kit = builder
        let all = kit.addStations(snapshot, frame: frame)
        XCTAssertNotNil(builder.addTaipeiLandmarks(frame: frame)[.kaohsiungMainStation])
        let others = builder.addStations(snapshot, frame: frame, drawnElsewhere: [.kaohsiung])
        XCTAssertTrue(others.isStrictSubset(of: all))
        let middle = builder.chunk(of: builder.point(x: frame.middleX, y: frame.middleY, height: 0))
        func near(_ cells: Set<Map3DScene.ChunkKey>) -> Bool {
            cells.contains { abs($0.column - middle.column) <= 8 && abs($0.row - middle.row) <= 8 }
        }
        XCTAssertTrue(near(all), "the kit's Kaohsiung, by the middle")
        XCTAssertFalse(near(others))

        // In the assembled scene, the landmark stands and the kit's green
        // canopy does not overlap it.
        let scene = Map3DScene(world: world)
        let landmark = Map3DTaipeiLandmark.kaohsiungMainStation
        let expectedCanopy = (landmark.model(full: true).vertices + landmark.model(full: false).vertices)
            .filter { $0.color == Self.canopyGrass }.count
        let actualCanopy = scene.chunks.reduce(0) {
            $0 + ($1.mesh.vertices + $1.farWithBoxes.vertices).filter { $0.color == Self.canopyGrass }.count
        }
        XCTAssertEqual(actualCanopy, expectedCanopy)

        let kitCanopyColor = Map3DLook.colour(Map3DPalette.gymGreen, strength: Map3DStationKit.houseLook)
        let nearChunks = scene.chunks.filter { abs($0.column) <= 1 && abs($0.row) <= 1 }
        XCTAssertFalse(nearChunks.isEmpty)
        let kitCanopyVertices = nearChunks.reduce(0) { total, chunk in
            let near = chunk.mesh.vertices.filter { $0.color == kitCanopyColor }.count
            let far = chunk.farWithBoxes.vertices.filter { $0.color == kitCanopyColor }.count
            return total + near + far
        }
        XCTAssertEqual(kitCanopyVertices, 0, "the kit's Kaohsiung green canopy must not be drawn when the landmark stands")
    }

    private func crowns(_ scene: Map3DScene) -> Int {
        scene.chunks.reduce(0) { $0 + ($1.mesh.vertices + $1.farWithBoxes.vertices).filter { $0.color == Self.crownTrim }.count }
    }

    /// The scene draws it on a real-world map, its colours as they are
    /// (not paled), and none on a map of nowhere.
    func testTheSceneTakesIt() {
        let station = Map3DTaipeiLandmark.taipeiMainStation
        let expected = (station.model(full: true).vertices + station.model(full: false).vertices).filter { $0.color == Self.crownTrim }.count
        XCTAssertGreaterThan(expected, 0)
        XCTAssertEqual(crowns(Map3DScene(world: GameWorld.newGame(anchor: anchor))), expected)
        XCTAssertEqual(crowns(Map3DScene(world: GameWorld.newGame())), 0)
    }
}
