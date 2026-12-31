import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 607 (ROADIX-2): the interchange screenshot's streets
/// (`ScreenshotScene.interchange`, 24.1489, 120.6233, the camera of
/// `testInterchange`) keep their trees, bus stops and buses' lanes when the
/// decks' link roads are raised. Built as the app builds it, with its files.
final class Map3DInterchangeStreetTests: XCTestCase {
    func testTheInterchangesStreetsKeepTheirTreesBusStopsAndBuses() throws {
        let world = ScreenshotScene.interchange.make(in: .traditionalChinese)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let focus = frame.worldPosition(latitude: 24.1489, longitude: 120.6233)
        let baseMap = Map3DFrameCostReportTests.baseMap
        let tiles = try BaseMapTiles(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let temples = try RealTemples(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan_temples.json")))
        let noBuild = try RealNoBuildLand(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_no_build.json")))
        let scene = Map3DScene(world: world, skyline: CitySkyline(world: world), focus: (focus.x, focus.y), baseMap: tiles,
                               cityTiles: CityTileArea.areas(in: baseMap.appendingPathComponent("city")), footprints: footprints,
                               heights: HighSpeedDemoTests.heights, lineBands: Map3DLineBands(world: world, palette: .standard),
                               railways: try HighSpeedDemoTests.railways(), temples: temples, noBuild: noBuild)
        let metre = Map3DScene.Builder.metre
        let cx = Float((focus.x - scene.originX) / metre), cz = Float((focus.y - scene.originY) / metre)
        let pack = Map3DModelPack.standard
        let tree = try XCTUnwrap(pack.index(of: Map3DProp.tree.modelName)), busStop = try XCTUnwrap(pack.index(of: Map3DProp.busStop.modelName))
        let trees = Set([tree] + Map3DNatureTrees.treeUnits.compactMap { pack.index(of: $0.modelName) })
        let camera = try XCTUnwrap(Map3DScreenshotView("320,200,40")?.camera(at: (24.1489, 120.6233), in: scene, of: world, viewport: (874, 402)))
        // The chunks the screenshot draws in full, and their props.
        let shown = scene.chunks.filter { camera.wantsDetail(minimum: $0.minimum, maximum: $0.maximum) }.flatMap(\.props)
        // The street across the bottom of the picture, between the camera
        // (north of the place, looking south-south-west) and the place.
        let front = shown.filter { $0.transform[14] - cz > -260 && $0.transform[14] - cz < -40 && abs($0.transform[12] - cx) < 450 }
        let near = shown.filter { hypot($0.transform[12] - cx, $0.transform[14] - cz) < 600 }
        var busLanes: Float = 0
        for lane in scene.streetLife.lanes where lane.buses {
            for (a, b) in zip(lane.path.points, lane.path.points.dropFirst()) where hypot((a.x + b.x) / 2 - cx, (a.z + b.z) / 2 - cz) < 1_500 {
                busLanes += hypot(b.x - a.x, b.z - a.z)
            }
        }
        let countAny = { (props: [Map3DInstance], models: Set<Int>) in props.filter { models.contains($0.model) }.count }
        let count = { (props: [Map3DInstance], model: Int) in countAny(props, [model]) }
        print(String(format: "ROADIX2 front trees %d, bus stops %d; within 600 m trees %d, bus stops %d; bus lanes %.0f m",
                      countAny(front, trees), count(front, busStop), countAny(near, trees), count(near, busStop), busLanes))
        // `ROADIX2_TREES=1` prints where each tree within 600 m stands
        // (metres east and south of the place), to compare two builds.
        if ProcessInfo.processInfo.environment["ROADIX2_TREES"] != nil {
            for prop in near where trees.contains(prop.model) { print(String(format: "TREE %.1f %.1f", prop.transform[12] - cx, prop.transform[14] - cz)) }
        }
        // main 4e244db0 and this branch alike: front 31 trees and 2 bus
        // stops, within 600 m 300 trees and 8 bus stops, 25,738 m of
        // buses' lanes within 1.5 km.
        // Decision 391's later note (ELEVATED-ROAD-HEIGHT): with the first
        // level at 9 m, 288 trees within 600 m and the rest as it was. No
        // tree stands on a ramp (decision 391), and the ramps that cannot
        // come down inside their bridge start 3 m higher and run 60 m
        // further along the street: docs/decisions/391.md.
        // Decision 865's later note (STREET-FURNITURE-FOOT): 277 trees
        // within 600 m and 30 in front. The 12 left out (one of them in
        // front) were planned 2.4 to 3.4 m inside the lanes of the road
        // beside their own, the other carriageway of a divided street:
        // nothing stands in a road's lanes. The bus stop under the raised
        // link road stays (a deck overhead).
        // Decision 1065 (amending decision 607): 276 trees within 600 m
        // and 29 in front (1 tree on a side street lifted to meet a ramp;
        // bus stops 2 / 8 and bus lanes 25,912 m unchanged).
        // Decision 1815 (Dec 2026 OSM basemap refresh): 274 trees within
        // 600 m (2 fewer after OSM road edits; front trees >= 29, bus stops
        // 2 / 8 and bus lanes >= 25,700 m unchanged).
        // Decision 2288: 6 bus stops within 600 m; the 2 left out stood
        // along roads on a bridge, which have none now.
        XCTAssertGreaterThanOrEqual(countAny(front, trees), 29, "the trees along the street across the picture")
        XCTAssertGreaterThanOrEqual(count(front, busStop), 2, "its bus stops")
        XCTAssertGreaterThanOrEqual(countAny(near, trees), 274)
        XCTAssertGreaterThanOrEqual(count(near, busStop), 6)
        XCTAssertGreaterThanOrEqual(busLanes, 25_700, "the buses' lanes")
    }
}
