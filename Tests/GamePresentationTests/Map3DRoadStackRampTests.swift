import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// ROAD-STACK-RAMP (decision 391, later): the road audit of 2026-11-29
/// (the private assets repository's `docs/audits/road-height-placement-2026-11-29/`,
/// its P0-1): a road on a stacked viaduct took the height of whichever
/// deck over the same spot stood highest (五楊高架 at 泰山林口雙層橋 P328
/// rose 30 m in 12 m), and a road running on from a bridge's end lost
/// its ramp where it turned more than 25.8° off the bridge's line,
/// dropping 7–15 m at the turn (台中's 站區一路, Hong Kong's Cotton Tree
/// Drive, 熊本's 新代継橋, Rovaniemi's Poromiehentie). Each site's roads,
/// looked at every 2 m along them as the scene lays them, rise and fall
/// no more than a ramp's grade between two looks, over what the ground
/// itself does.
final class Map3DRoadStackRampTests: XCTestCase {
    enum Map { case taiwan, hongKong, fukuoka, rovaniemi }

    private static let taiwanHeights = Result {
        try HeightGrid(data: Data(contentsOf: BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld/taiwan_heights.dat")))
    }

    /// A new game's builder `reach` metres round a place, its base map's
    /// roads laid as a scene lays them (``Map3DScene/Builder/addBaseMap(_:)``,
    /// the motorways on their grade), the place in its metres.
    static func site(_ map: Map, _ latitude: Double, _ longitude: Double, reach: Double = 800) throws
        -> (builder: Map3DScene.Builder, roads: [Map3DBaseMap.Road], at: Map3DBaseMap.Point) {
        var world: GameWorld
        let heights: HeightGrid
        let tiles: BaseMapTiles
        switch map {
        case .taiwan:
            world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
            heights = try taiwanHeights.get()
            tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped))
        case .hongKong, .fukuoka, .rovaniemi:
            let city: OverseasMap = map == .hongKong ? .hongKong : map == .fukuoka ? .fukuoka : .rovaniemi
            let ground = try OverseasGround(city: city, pack: XCTUnwrap(HongKongRailwaysTests.pack(city)))
            world = GameWorld.newOverseasGame(ground)
            heights = try XCTUnwrap(ground.heights)
            tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
        }
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: latitude, longitude: longitude)
        let region = WorldRegion(minX: at.x - reach * metre, minY: at.y - reach * metre, maxX: at.x + reach * metre, maxY: at.y + reach * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: heights)
        let base = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y).leavingOut(builder.landmarkDecks(frame: frame))
        builder.state.roadGrade = builder.gradeMotorways(of: base)
        _ = builder.addBaseMap(base)
        return (builder, base.roads, Map3DBaseMap.Point(x: 0, z: 0))
    }

    /// One look at a road: where, its top over the sea, its rise over its
    /// bed, its bed.
    struct Look { let at: Map3DBaseMap.Point; let top: Float; let rise: Float; let bed: Float; let ground: Float }

    /// Every 2 m along `road` inside its tile, how the builder lays it
    /// (``Map3DScene/Builder/addRoadBridges(_:look:)``'s heights).
    static func looks(_ road: Map3DBaseMap.Road, builder: inout Map3DScene.Builder, step: Double = 2) -> [[Look]] {
        typealias Point = Map3DBaseMap.Point
        var runs: [[Look]] = [], run: [Look] = []
        for (a, b) in zip(road.points, road.points.dropFirst()) {
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01 else { continue }
            let along = (x: dx / length, z: dz / length)
            let steps = max(1, Int((length / step).rounded(.up)))
            for number in (run.isEmpty ? 0 : 1)...steps {
                let t = Double(number) / Double(steps)
                let p = Point(x: a.x + dx * t, z: a.z + dz * t)
                guard Map3DRoadMarkings.inside(p, road.bounds) else {
                    if run.count > 1 { runs.append(run) }
                    run = []
                    continue
                }
                let onDeck = road.bridgeLevel > 0
                let raised = builder.roadRise(at: p, along: along, onDeck: onDeck)
                let bed = builder.roadGround(at: p, along: along, onDeck: onDeck)
                run.append(Look(at: p, top: bed + raised.rise, rise: raised.rise, bed: bed, ground: builder.drawnGround(x: Float(p.x), z: Float(p.z))))
            }
        }
        if run.count > 1 { runs.append(run) }
        return runs
    }

    /// The steepest steps of the roads within `near` metres of `at`: two
    /// looks' tops apart by more than `grade` of the way between them
    /// over what the bed does there, half a metre spare.
    static func steps(_ roads: [Map3DBaseMap.Road], builder: inout Map3DScene.Builder, near at: Map3DBaseMap.Point, within near: Double = 150)
        -> [(road: Int, at: Map3DBaseMap.Point, jump: Float, bed: Float, detail: String)] {
        var found: [(road: Int, at: Map3DBaseMap.Point, jump: Float, bed: Float, detail: String)] = []
        for (number, road) in roads.enumerated() where road.points.count >= 2 {
            guard zip(road.points, road.points.dropFirst()).contains(where: { Map3DRoadBridges.nearest(at, $0.0, $0.1).distance <= near }) else { continue }
            // Its ends meet other roads: a junction there is theirs too.
            let ends = [road.points[0], road.points[road.points.count - 1]]
            let junction = Double(Map3DRoadBridges.half(road.kind)) + 2
            func inJunction(_ p: Map3DBaseMap.Point) -> Bool {
                ends.contains { ($0.x - p.x) * ($0.x - p.x) + ($0.z - p.z) * ($0.z - p.z) <= junction * junction }
            }
            for run in looks(road, builder: &builder) {
                for (a, b) in zip(run, run.dropFirst()) {
                    guard (b.at.x - at.x) * (b.at.x - at.x) + (b.at.z - at.z) * (b.at.z - at.z) <= near * near, !inJunction(a.at), !inJunction(b.at) else { continue }
                    let jump = abs(b.rise - a.rise)
                    let way = Float(((b.at.x - a.at.x) * (b.at.x - a.at.x) + (b.at.z - a.at.z) * (b.at.z - a.at.z)).squareRoot())
                    guard jump > Map3DRoadBridges.rampGrade(road.kind) * 2 * way + 0.5 else { continue }
                    found.append((number, b.at, b.top - a.top, b.bed - a.bed,
                                  "\(road.kind)\(road.isRamp ? " ramp" : "") L\(road.bridgeLevel) rise \(a.rise)→\(b.rise) at (\(Int(b.at.x)), \(Int(b.at.z)))"))
                }
            }
        }
        return found.sorted { abs($0.jump) > abs($1.jump) }
    }

    /// Asserts no road within 150 m of the place steps.
    private func assertNoSteps(_ map: Map, _ latitude: Double, _ longitude: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        var (builder, roads, at) = try Self.site(map, latitude, longitude)
        let found = Self.steps(roads, builder: &builder, near: at)
        XCTAssertEqual(found.count, 0, found.prefix(6).map { "road \($0.road) \($0.detail), \($0.jump) m" }.joined(separator: "; "), file: file, line: line)
    }

    /// 五楊高架 at 泰山林口雙層橋 P328: its lower deck took the upper's
    /// height, 43 m higher 2 m on, where the two cross over each other.
    func testTheWuyangViaductsLowerDeckKeepsItsOwnHeight() throws {
        try assertNoSteps(.taiwan, 25.06221, 121.39478)
    }

    /// 台中's 站區一路: a frontage road beside a ramp's foot was lifted
    /// where their surfaces overlapped and dropped where they parted.
    func testTaichungsStationRoadStaysOnTheGroundBesideTheRamp() throws {
        try assertNoSteps(.taiwan, 24.11507, 120.61677)
    }

    /// Hong Kong's Cotton Tree Drive: its approaches turning off the
    /// flyover's line, and a link merging into Garden Road under it.
    func testCottonTreeDrivesApproachesComeDownRoundTheirBends() throws {
        try assertNoSteps(.hongKong, 22.28030, 114.16360)
    }

    /// 熊本's 新代継橋: the bridge ends on a link road's point between its
    /// ends, and the link stood 8 m under the deck there.
    func testShinyotsugiBridgesLinkMeetsItsEnd() throws {
        try assertNoSteps(.fukuoka, 32.79751, 130.70935)
    }

    /// Rovaniemi's Poromiehentie: a link branching off a road running on
    /// from the bridge, at a point between that road's ends, 13 m down.
    func testPoromiehentiesLinkComesDownFromTheBridge() throws {
        try assertNoSteps(.rovaniemi, 66.50526, 25.72947)
    }
}
