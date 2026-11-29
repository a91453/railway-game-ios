import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// The placement audit of 2026-11-29, cable cars (O11; decision 575 續,
/// CABLEWAY-FOOT-CLEARANCE): the four real gondolas laid as they are on
/// the app's own ground and buildings. No hall floats or is buried, no
/// cabin's floor comes within ``ground`` of the ground or ``roof`` of a
/// real building's roof, and every hall stands within ``station`` of its
/// station in OpenStreetMap.
///
/// `PLACEMENT_AUDIT_REPORT=1` prints each line's numbers, and beside them
/// what the layout before this audit gave (halls at their cells' middles,
/// every tower 14 m, evenly apart), measured the same way.
final class Map3DPlacementAuditCablewaysTests: XCTestCase {
    // The audit's thresholds, metres.
    static let hall: Float = 0.5
    static let ground: Float = 3
    static let roof: Float = 2
    static let approachGround: Float = 0.5
    static let station: Double = 15
    /// How far apart along a span the audit looks (its plan's 8 m).
    static let step: Float = 8

    /// OpenStreetMap's `aerialway=station` nodes of each line's stops
    /// (osmtoday.com's Taiwan extract of 2026-11-29; Hong Kong's as
    /// decision 897 read them), in the stops' order.
    static let stations: [String: [(latitude: Double, longitude: Double)]] = [
        "Maokong Gondola": [(24.9959573, 121.5762884), (24.9919382, 121.5829967), (24.9901573, 121.5874945),
                            (24.9882953, 121.5921614), (24.9789312, 121.5896828), (24.9691386, 121.5881712)],
        "Sun Moon Lake Ropeway": [(23.852257, 120.9348179), (23.8601457, 120.950941)],
        "Wulai Cable Car": [(24.8489501, 121.5512864), (24.845975, 121.5531608)],
        "Ngong Ping Cable Car": [(22.2902758, 113.9385089), (22.2917448, 113.9327026), (22.2691908, 113.9079404), (22.2563956, 113.9014311)]
    ]

    struct Measured {
        var floating: Float = 0, buried: Float = 0, hallsOff = 0
        var groundShort = 0, groundWorst = Float.infinity
        var roofShort = 0, roofWorst = Float.infinity
        var farthest: Double = 0
        var towers = 0, tallest: Float = 0

        var text: String {
            func f(_ value: Float) -> String { value.isFinite ? String(format: "%.2f", value) : "none" }
            return "halls off \(hallsOff) (floating \(f(floating)), buried \(f(buried))); ground short at \(groundShort) (least \(f(groundWorst)));"
                + " roofs short at \(roofShort) (least \(f(roofWorst))); station \(String(format: "%.1f", farthest)) m;"
                + " \(towers) towers, tallest \(f(tallest))"
        }
    }

    /// `line` measured on `scene`'s ground against `roofs`.
    static func measure(_ line: Map3DCableways.Line, real: RealCableway, world: GameWorld, scene: Map3DScene, roofs: Map3DCableRoofs) throws
        -> Measured {
        var m = Measured()
        func ground(_ p: Map3DPoint) -> Float { scene.drawnGround.height(x: p.x, z: p.z, world: world) }
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let stations = try XCTUnwrap(stations[real.englishName], real.englishName)
        for (hall, station) in zip(line.halls, stations) {
            let plan = Map3DCableCar.plinthPlan(hall.kind), left = Map3DPoint(hall.along.z, 0, -hall.along.x)
            var low = Float.infinity, high = -Float.infinity
            for i in 0...10 {
                for j in 0...6 {
                    let u = plan.along.lowerBound + (plan.along.upperBound - plan.along.lowerBound) * Float(i) / 10
                    let v = plan.left.lowerBound + (plan.left.upperBound - plan.left.lowerBound) * Float(j) / 6
                    let height = ground(hall.foot + hall.along * u + left * v)
                    (low, high) = (min(low, height), max(high, height))
                }
            }
            // A plinth under it reaches the lowest ground; with none the
            // floor hangs over it.
            let floating = hall.low.map { max($0 - low, 0) } ?? hall.foot.y - low, buried = high - hall.foot.y
            (m.floating, m.buried) = (max(m.floating, floating), max(m.buried, buried))
            if floating >= Self.hall || buried >= Self.hall { m.hallsOff += 1 }
            let place = frame.worldPosition(latitude: station.latitude, longitude: station.longitude), at = scene.worldPosition(of: hall.foot)
            m.farthest = max(m.farthest, ((place.0 - at.x) * (place.0 - at.x) + (place.1 - at.y) * (place.1 - at.y)).squareRoot() / metre)
        }
        let hallEnd = Map3DCableCar.plinthPlan(.terminal).along.upperBound
        for span in line.spans {
            let a = span.supports[0], b = span.supports[span.supports.count - 1]
            let length = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
            m.towers += span.towers.count
            m.tallest = max(m.tallest, span.towerHeights.max() ?? 0)
            var at: Float = 0
            while at <= length {
                defer { at += step }
                let fromHall = min(at, length - at)
                guard fromHall > hallEnd else { continue }
                let rope = Map3DCableways.ropePoint(span, share: at / length)
                let floor = rope.y - Map3DCableCar.cabinDrop
                var over = Float.infinity, overRoof = Float.infinity
                for side: Float in [-1, 1] {
                    for edge: Float in [-1, 0, 1] {
                        let p = rope + span.left * (side * Map3DCableCar.ropeSpacing / 2 + edge * Map3DCableCar.cabinWidth / 2)
                        over = min(over, floor - ground(p))
                        if let top = roofs.top(x: p.x, z: p.z) { overRoof = min(overRoof, floor - top) }
                    }
                }
                m.groundWorst = min(m.groundWorst, fromHall < Map3DCableways.approachReach ? .infinity : over)
                if over < (fromHall < Map3DCableways.approachReach ? approachGround : Self.ground) { m.groundShort += 1 }
                m.roofWorst = min(m.roofWorst, overRoof)
                if overRoof < roof { m.roofShort += 1 }
            }
        }
        return m
    }

    /// The layout before the audit: halls at their cells' middles on the
    /// ground there, towers of 14 m evenly apart.
    static func before(_ cableway: Cableway, world: GameWorld, scene: Map3DScene) -> Map3DCableways.Line {
        func foot(_ plan: PlanPoint) -> Map3DPoint {
            let flat = scene.point(worldX: Double(plan.x), worldY: Double(plan.y), height: 0)
            return Map3DPoint(flat.x, scene.drawnGround.height(x: flat.x, z: flat.z, world: world), flat.z)
        }
        let feet = cableway.stops.map { foot($0.cell.middle) }
        func direction(_ leg: Int) -> Map3DPoint { Map3DPoint(feet[leg + 1].x - feet[leg].x, 0, feet[leg + 1].z - feet[leg].z).normalized! }
        let last = feet.count - 1
        let halls = feet.indices.map { stop -> Map3DCableways.Hall in
            if stop == 0 { return .init(foot: feet[0], along: -direction(0), kind: .terminal) }
            if stop == last { return .init(foot: feet[last], along: direction(last - 1), kind: .terminal) }
            return cableway.stops[stop].boards
                ? .init(foot: feet[stop], along: (direction(stop - 1) + direction(stop)).normalized!, kind: .through)
                : .init(foot: feet[stop], along: direction(stop - 1), kind: .corner)
        }
        let spans = (0..<last).map { leg -> Map3DCableways.Span in
            let a = feet[leg], b = feet[leg + 1], along = direction(leg)
            let pieces = max(1, Int((Map3DPoint(b.x - a.x, 0, b.z - a.z).length / Map3DCableways.towerSpacing).rounded(.up)))
            let towers = (1..<pieces).map { i -> Map3DPoint in
                let p = a + (b - a) * (Float(i) / Float(pieces))
                return Map3DPoint(p.x, scene.drawnGround.height(x: p.x, z: p.z, world: world), p.z)
            }
            let supports = [a + Map3DPoint(0, Map3DCableCar.stationRopeHeight, 0)]
                + towers.map { $0 + Map3DPoint(0, Map3DCableCar.ropeHeight(ofTower: Map3DCableCar.towerHeight), 0) }
                + [b + Map3DPoint(0, Map3DCableCar.stationRopeHeight, 0)]
            return .init(supports: supports, shares: (0...pieces).map { Float($0) / Float(pieces) }, towers: towers,
                         towerHeights: towers.map { _ in Map3DCableCar.towerHeight }, along: along, left: Map3DPoint(along.z, 0, -along.x))
        }
        return .init(id: cableway.id, cableway: cableway, halls: halls, spans: spans, look: .maokong)
    }

    func audit(_ real: RealCableway, file: StaticString = #filePath, line: UInt = #line) throws {
        let base = Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap")
        var world: GameWorld, heights: HeightGrid?, cities: [Data] = []
        if real == .ngongPing {
            let ground = try HongKongMapTests.ground()
            world = GameWorld.newOverseasGame(ground)
            heights = ground.heights
            if let file = HongKongRailwaysTests.pack(.hongKong)?.buildingsFile { cities = [try Data(contentsOf: file, options: .alwaysMapped)] }
        } else {
            let middle = (latitude: real.stops.map(\.latitude).reduce(0, +) / Double(real.stops.count),
                          longitude: real.stops.map(\.longitude).reduce(0, +) / Double(real.stops.count))
            world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: middle.latitude, longitudeDegrees: middle.longitude)))
            heights = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        }
        // On the map's own ground, as the launcher starts a game (decision
        // 726): what the world has not read the scene reads from the file.
        world.setUnlimitedFunds(true)
        try world.mapGround()
        let stops = try XCTUnwrap(real.stops(in: world), real.englishName)
        _ = try world.createCableway(stops: stops, legMetres: real.legMetres, meetsNear: real.meetsNear(in: world))
        let cableway = try XCTUnwrap(world.cableways.first)
        XCTAssertEqual(RealCableway.matching(cableway, in: world), real, file: file, line: line)
        let tiles = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped),
                                       cities: cities)
        let places = Map3DCableways.stopPlaces(of: cableway, in: world)
        let focus = (x: places.map(\.x).reduce(0, +) / Double(places.count), y: places.map(\.y).reduce(0, +) / Double(places.count))
        let scene = Map3DScene(world: world, focus: focus, heights: heights)
        let laid = Map3DCableways(world: world, scene: scene, footprints: tiles)
        let drawn = try XCTUnwrap(laid.lines.first)
        let flat = drawn.halls.map(\.foot)
        let squares = Map3DCableways.hallSquares(world, region: WorldRegion(bounds: world.bounds), originX: scene.originX, originY: scene.originY)
        let roofs = Map3DCableRoofs(tiles: tiles, world: world, scene: scene, legs: zip(flat, flat.dropFirst()).map { ($0, $1) }, squares: squares)
        let now = try Self.measure(drawn, real: real, world: world, scene: scene, roofs: roofs)
        if ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_REPORT"] != nil {
            let old = Self.before(cableway, world: world, scene: scene)
            let oldFlat = old.halls.map(\.foot)
            let every = Map3DCableRoofs(tiles: tiles, world: world, scene: scene, legs: zip(oldFlat, oldFlat.dropFirst()).map { ($0, $1) }, squares: [])
            print("PLACEMENT-AUDIT cableway \(real.englishName) before: \(try Self.measure(old, real: real, world: world, scene: scene, roofs: every).text)")
            print("PLACEMENT-AUDIT cableway \(real.englishName) now:    \(now.text) (\(roofs.roofs.count) roofs read)")
        }
        XCTAssertEqual(now.hallsOff, 0, "\(real.englishName): \(now.text)", file: file, line: line)
        XCTAssertEqual(now.groundShort, 0, "\(real.englishName): \(now.text)", file: file, line: line)
        XCTAssertEqual(now.roofShort, 0, "\(real.englishName): \(now.text)", file: file, line: line)
        XCTAssertLessThanOrEqual(now.farthest, Self.station, real.englishName, file: file, line: line)
    }

    func testMaokong() throws { try audit(.maokong) }
    func testSunMoonLake() throws { try audit(.sunMoonLake) }
    func testWulai() throws { try audit(.wulai) }
    func testNgongPing() throws { try audit(.ngongPing) }
}
