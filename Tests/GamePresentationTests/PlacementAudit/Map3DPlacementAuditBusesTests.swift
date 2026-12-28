import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// BUS-ON-ROAD-HEIGHT (the height audit of 2026-11-29's ticket F, O12): a
/// route's bus stands on the road it drives along. In each place the audit
/// named (and one on the flat), bus ways are laid along the base map's
/// roads as a player's routes are, and every metre of each, where the bus
/// would stand, its height is held against the road as the scene draws it
/// there: the road-coloured triangles over or under that point.
///
/// The count that may not come back: points more than half a metre off
/// the road drawn. A point with no road drawn under it at all (a way's end
/// short of a junction, a road the scene leaves out) is counted apart.
@MainActor
final class Map3DPlacementAuditBusesTests: XCTestCase {
    struct Place {
        let map: String
        let name: String
        let latitude: Double
        let longitude: Double
        /// Decision 2358: points put right for good: every bus within
        /// ``mendedReach`` of one is on the road drawn, and steps from one
        /// road to another at most once on its way past.
        var mended: [(latitude: Double, longitude: Double)] = []
    }

    /// How far round a mended point the buses are looked at, metres.
    static let mendedReach: Float = 20

    /// The audit's four places, and central Taipei on the flat.
    static let places = [
        Place(map: "hongkong", name: "Hong Kong Mid-Levels", latitude: 22.27646, longitude: 114.15768),
        // A street at the mouth of a ramp 9 m over it, and a lane crossing
        // a main road.
        Place(map: "rovaniemi", name: "Rovaniemi E75", latitude: 66.50694, longitude: 25.72748,
              mended: [(66.50701, 25.72763), (66.51573, 25.71399)]),
        Place(map: "taiwan", name: "Taipei Muzha", latitude: 24.99145, longitude: 121.56836),
        Place(map: "fukuoka", name: "Fukuoka Tenjin", latitude: 33.58556, longitude: 130.40907),
        Place(map: "taiwan", name: "Taipei Main Station", latitude: 25.0478, longitude: 121.5170),
    ]

    /// What one place's ways measure.
    struct Count {
        var ways = 0
        var points = 0
        /// More than ``allowed`` metres off the road drawn there.
        var off = 0
        /// No road drawn under the point.
        var noRoad = 0
        var worst: (metres: Float, latitude: Double, longitude: Double, bus: Float, road: Float)?
        var gaps: [Float] = []
        /// A metre on, more than ``allowed`` higher or lower.
        var leaps = 0
        /// The bus's ends (half its length ahead and behind) more than
        /// ``allowed`` off the road there, its middle within it.
        var endsOff = 0
        /// The worst points, 60 m or more from each other.
        var spots: [(metres: Float, latitude: Double, longitude: Double, at: Map3DPoint)] = []
        var notes: [String] = []
        /// The points off: on a lane's height within 1.5 m of the road drawn, on a lane's farther from it, on no lane's.
        var offNear = 0, offBare = 0, offBetween = 0
        var bare: [(latitude: Double, longitude: Double)] = []
        /// By each of the place's mended points: the bus's points there, the
        /// farthest off the road drawn, and the most leaps of one bus by it.
        var mended: [(points: Int, worst: Float, leaps: Int)] = []

        func percentile(_ share: Double) -> Float {
            guard !gaps.isEmpty else { return 0 }
            let sorted = gaps.sorted()
            return sorted[min(sorted.count - 1, Int((Double(sorted.count) * share).rounded(.down)))]
        }
    }

    /// The most points off the road in each place: what was left on
    /// 2026-11-29, where the roads drawn themselves part (two roads joined
    /// at different heights, a lane with no road drawn under it). On
    /// `main` before, in the same order: 16,233, 407, 299, 1,159 and 431.
    /// It may only go down. Decision 1764 (2026-12-21): `main` had come to
    /// 1,045, 96, 0, 315 and 58, Fukuoka Tenjin and Taipei Main Station
    /// over (a deck's end cut on one side only, decision 1182; a side
    /// street lifted to a step over another, decision 1065); with both
    /// put right, lowered to what it measured, the nightly run now
    /// holding every place to it.
    /// Decision 2358 (2026-12-29): Rovaniemi 96 and Hong Kong 645 to 9
    /// and 230, a bus stepping from one road to another where the road
    /// drawn does.
    static let ceilings = ["Hong Kong Mid-Levels": 230, "Rovaniemi E75": 9, "Taipei Muzha": 0, "Fukuoka Tenjin": 70, "Taipei Main Station": 30]
    /// The audit's bound on the 99th percentile of the gap, metres.
    static let p99: Float = 0.15

    /// How far off the road a bus may stand, metres.
    static let allowed: Float = 0.5

    /// The road surfaces of a scene, by 16 m square, to look up the
    /// heights over a point.
    struct Surfaces {
        private var squares: [Int64: [[Map3DVertex]]] = [:]
        private static let side: Float = 16

        init(_ scene: Map3DScene) {
            var colours = Set<UInt32>()
            for kind in Map3DBaseMap.RoadKind.allCases { colours.insert(Map3DPalette.road(kind)) }
            for chunk in scene.chunks {
                let mesh = chunk.mesh
                for index in stride(from: 0, to: min(chunk.baseIndexCount, mesh.indices.count) - 2, by: 3) {
                    let triangle = (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] }
                    guard colours.contains(triangle[0].color) else { continue }
                    let xs = triangle.map(\.x), zs = triangle.map(\.z)
                    for column in Int((xs.min()! / Self.side).rounded(.down))...Int((xs.max()! / Self.side).rounded(.down)) {
                        for row in Int((zs.min()! / Self.side).rounded(.down))...Int((zs.max()! / Self.side).rounded(.down)) {
                            squares[Int64(column) &* 1_000_003 &+ Int64(row), default: []].append(triangle)
                        }
                    }
                }
            }
        }

        /// The heights of the roads drawn over (`x`, `z`).
        func heights(over x: Float, _ z: Float) -> [Float] { all(over: x, z).map(\.0) }

        func all(over x: Float, _ z: Float) -> [(Float, UInt32)] {
            let key = Int64((x / Self.side).rounded(.down)) &* 1_000_003 &+ Int64((z / Self.side).rounded(.down))
            var found: [(Float, UInt32)] = []
            for triangle in squares[key] ?? [] {
                let a = triangle[0], b = triangle[1], c = triangle[2]
                let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
                guard abs(d) > 1e-6 else { continue }
                let l1 = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
                let l2 = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
                let l3 = 1 - l1 - l2
                guard l1 >= -1e-4, l2 >= -1e-4, l3 >= -1e-4 else { continue }
                found.append((l1 * a.y + l2 * b.y + l3 * c.y, a.color))
            }
            return found
        }
    }

    /// A game on `map` as the launcher starts it, and what its scenes are
    /// built from.
    struct Map {
        let world: GameWorld
        let tiles: BaseMapTiles
        let heights: HeightGrid
        let frame: RealWorldFrame
        let railways: RealRailways?

        @MainActor
        init(_ map: String) throws {
            let session: GameSession
            switch map {
            case "hongkong": session = try TimetableCheckupAllBoughtTests.hongKong(rules: .realistic)
            case "rovaniemi": session = try TimetableCheckupAllBoughtTests.rovaniemi(rules: .realistic)
            case "fukuoka": session = try FukuokaRailwaysTests.fukuoka()
            default: session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            }
            world = session.world
            let base = Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap")
            let overseas = OverseasMap.allCases.filter { OverseasMaps.open.contains($0) || $0.packFolder == map }
            let grounds = overseas.compactMap { city in HongKongRailwaysTests.pack(city).flatMap { try? OverseasGround(city: city, pack: $0) } }
            let ground = grounds.first { $0.holds(session.world) }
            tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped),
                                     cities: grounds.compactMap(\.baseMap))
            heights = try session.heights ?? ground?.heights ?? HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
            frame = try XCTUnwrap(RealWorldFrame(world: session.world))
            railways = session.railways
        }
    }

    /// The bus ways of `place`: between the points of a grid `spacing`
    /// metres apart within `reach` of it, each put on its nearest bus
    /// road, from each to the next along its row and its column, there and
    /// back.
    static func ways(round at: PlanPoint, roads: BusRoads, reach: Double = 1_000, spacing: Double = 250) -> [BusWay] {
        let metre = Double(WorldCoordinate.unitsPerMetre), steps = Int(reach / spacing)
        var grid: [[PlanPoint?]] = []
        for row in -steps...steps {
            grid.append((-steps...steps).map { column in
                let point = PlanPoint(x: at.x + Int64(Double(column) * spacing * metre), y: at.y + Int64(Double(row) * spacing * metre))
                return roads.place(near: point, within: spacing / 2)
            })
        }
        var ways: [BusWay] = []
        for row in grid.indices {
            for column in grid[row].indices {
                guard let from = grid[row][column] else { continue }
                for (dr, dc) in [(0, 1), (1, 0)] where row + dr < grid.count && column + dc < grid[row].count {
                    guard let to = grid[row + dr][column + dc] else { continue }
                    for (a, b) in [(from, to), (to, from)] {
                        let way = roads.way(stops: [a, b], station: nil)
                        if way.firstBroken == nil, way.points.count >= 2 { ways.append(way) }
                    }
                }
            }
        }
        return ways
    }

    /// Where the buses of the ways round `place` stand against the roads
    /// drawn there.
    static func measure(_ place: Place, in map: Map) throws -> Count {
        let at = map.frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        let world = map.world
        let scene = Map3DScene(world: world, focus: (x: at.x, y: at.y), baseMap: map.tiles, heights: map.heights, railways: map.railways)
        let surfaces = Surfaces(scene)
        let roads = BusRoads(tiles: map.tiles, frame: map.frame)
        let ways = ways(round: PlanPoint(x: Int64(at.x.rounded()), y: Int64(at.y.rounded())), roads: roads)
        var count = Count()
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let mended = place.mended.map { spot -> Map3DPoint in
            let at = map.frame.worldPosition(latitude: spot.latitude, longitude: spot.longitude)
            return scene.point(worldX: at.x, worldY: at.y, height: 0)
        }
        count.mended = mended.map { _ in (0, 0, 0) }
        for way in ways {
            let plan = Map3DBuses.Plan(points: way.points, stops: way.marks, tunnels: way.tunnels)
            let index = Map3DBuses.RoadIndex(lanes: scene.streetLife.lanes,
                                             near: plan.points.map { scene.point(worldX: Double($0.x), worldY: Double($0.y), height: 0) })
            let cells = [way.points[0], way.points[way.points.count - 1]].map { CellPosition(containing: $0) }
            guard let motion = BusMotion(BusRoute(id: BusRouteID(rawValue: 1), station: nil, stops: cells, legMetres: way.legMetres ?? [100],
                                                  service: .every(minutes: 10), buses: 1)),
                  let route = Map3DBuses.lay(motion, plan: plan, station: nil, tint: 0, in: scene, roads: index, snaps: true) else { continue }
            count.ways += 1
            for (path, hidden) in [(route.out, route.outHidden), (route.back, route.backHidden)] {
                var before: Float?
                var leapsBy = mended.map { _ in 0 }
                defer { for spot in mended.indices { count.mended[spot].leaps = max(count.mended[spot].leaps, leapsBy[spot]) } }
                func coordinate(_ point: Map3DPoint) -> (latitude: Double, longitude: Double) {
                    let at = map.frame.coordinate(worldX: scene.originX + Double(point.x) * metre, worldY: scene.originY + Double(point.z) * metre)
                    return (at.latitude, at.longitude)
                }
                for step in stride(from: Float(0), through: path.length, by: 1) {
                    guard !hidden.contains(where: { $0.contains(step / path.length) }) else {
                        before = nil
                        continue
                    }
                    let bus = path.at(step).point
                    count.points += 1
                    let by = mended.indices.filter { Map3DPoint(mended[$0].x - bus.x, 0, mended[$0].z - bus.z).length <= mendedReach }
                    if let before, abs(bus.y - before) > allowed {
                        count.leaps += 1
                        for spot in by { leapsBy[spot] += 1 }
                    }
                    before = bus.y
                    let under = surfaces.heights(over: bus.x, bus.z)
                    guard let road = under.min(by: { abs($0 - bus.y) < abs($1 - bus.y) }) else {
                        count.noRoad += 1
                        if count.bare.count < 400 { count.bare.append(coordinate(bus)) }
                        continue
                    }
                    let gap = bus.y - road
                    count.gaps.append(abs(gap))
                    for spot in by {
                        count.mended[spot].points += 1
                        count.mended[spot].worst = max(count.mended[spot].worst, abs(gap))
                    }
                    if abs(gap) > allowed {
                        count.off += 1
                        if index.levels(at: bus, along: nil).contains(where: { abs($0.height - bus.y) < 0.15 }) {
                            if abs(gap) < 1.5 { count.offNear += 1 } else { count.offBare += 1 }
                        } else {
                            count.offBetween += 1
                        }
                        let at = coordinate(bus)
                        let near = count.spots.firstIndex { abs($0.latitude - at.latitude) < 0.00055 && abs($0.longitude - at.longitude) < 0.00055 }
                        if let near {
                            if abs(gap) > abs(count.spots[near].metres) { count.spots[near] = (gap, at.latitude, at.longitude, bus) }
                        } else {
                            count.spots.append((gap, at.latitude, at.longitude, bus))
                        }
                    } else {
                        // Its ends, the body level as it is drawn.
                        let half = Map3DLowFloorBus.length / 2
                        for end in [step - half, step + half] where end >= 0 && end <= path.length {
                            let point = path.at(end).point
                            if let there = surfaces.heights(over: point.x, point.z).min(by: { abs($0 - bus.y) < abs($1 - bus.y) }),
                               abs(bus.y - there) > allowed {
                                count.endsOff += 1
                                break
                            }
                        }
                    }
                    if abs(gap) > abs(count.worst?.metres ?? 0) {
                        let at = coordinate(bus)
                        count.worst = (gap, at.latitude, at.longitude, bus.y, road)
                    }
                }
            }
        }
        // The lanes themselves against the roads drawn.
        var laneOff = 0, lanePoints = 0, laneWorst: (Float, Map3DPoint) = (0, Map3DPoint(0, 0, 0))
        for lane in scene.streetLife.lanes where !lane.offBusRoads {
            for step in stride(from: Float(0), through: lane.path.length, by: 1) {
                let on = lane.path.at(step).point
                guard let road = surfaces.heights(over: on.x, on.z).min(by: { abs($0 - on.y) < abs($1 - on.y) }) else { continue }
                lanePoints += 1
                if abs(on.y - road) > allowed { laneOff += 1 }
                if abs(on.y - road) > abs(laneWorst.0) { laneWorst = (on.y - road, on) }
            }
        }
        let worstAt = map.frame.coordinate(worldX: scene.originX + Double(laneWorst.1.x) * metre, worldY: scene.originY + Double(laneWorst.1.z) * metre)
        count.notes.append(String(format: "lanes: %d of %d points off, worst %+.2f at (%.5f, %.5f)", laneOff, lanePoints, laneWorst.0,
                                  worstAt.latitude, worstAt.longitude))
        for spot in count.spots.sorted(by: { abs($0.metres) > abs($1.metres) }).prefix(12) {
            let index = Map3DBuses.RoadIndex(lanes: scene.streetLife.lanes, near: [spot.at])
            let levels = index.levels(at: spot.at, along: nil).map { String(format: "%.1f(%.1f)", $0.height, $0.cost) }.joined(separator: " ")
            let drawn = surfaces.heights(over: spot.at.x, spot.at.z).sorted().map { String(format: "%.1f", $0) }.joined(separator: " ")
            let far = index.nearest(to: spot.at, within: 150, anyRoad: true).map { String(format: "%.1f at %.0f m", $0.point.y, $0.distance) } ?? "none"
            count.notes.append(String(format: "off %+.2f m at (%.5f, %.5f) bus %.1f; drawn [%@]; lanes [%@]; nearest %@",
                                      spot.metres, spot.latitude, spot.longitude, spot.at.y, drawn, levels, far))
        }
        return count
    }

    /// The report, run when asked for (it builds five scenes of three maps,
    /// some three minutes): `PLACEMENT_AUDIT_BUSES=all` (or a map's name:
    /// `taiwan`, `hongkong`, `fukuoka`, `rovaniemi`), or the height
    /// audit's own `PLACEMENT_AUDIT=1` with its `PLACEMENT_AUDIT_ONLY`.
    /// Prints each place's counts and its worst spots, and fails when a
    /// place has more points off than ``ceilings`` or its 99th percentile
    /// is over ``p99``.
    func testReport() throws {
        let environment = ProcessInfo.processInfo.environment
        let only = ["taiwan": "taiwan", "hongKong": "hongkong", "japan": "fukuoka", "finland": "rovaniemi"]
        guard let wanted = environment["PLACEMENT_AUDIT_BUSES"]
            ?? (environment["PLACEMENT_AUDIT"] == nil ? nil : environment["PLACEMENT_AUDIT_ONLY"].map { only[$0] ?? $0 } ?? "all")
        else { throw XCTSkip("set PLACEMENT_AUDIT_BUSES") }
        var maps: [String: Map] = [:]
        for place in Self.places where wanted == "all" || wanted == place.map {
            if maps[place.map] == nil { maps[place.map] = try Map(place.map) }
            let count = try Self.measure(place, in: try XCTUnwrap(maps[place.map]))
            let worst = count.worst.map {
                String(format: "worst %+.2f m at (%.5f, %.5f) bus %.1f road %.1f", $0.metres, $0.latitude, $0.longitude, $0.bus, $0.road)
            } ?? "none"
            print(String(format: "BUS-AUDIT %@: %d ways, %d points, %d off by more than %.1f m, %d with no road under, p99 %.2f m, p50 %.2f m; ",
                         place.name, count.ways, count.points, count.off, Self.allowed, count.noRoad, count.percentile(0.99), count.percentile(0.5))
                + worst + String(format: "; %d leaps, %d with an end off; off: %d on a lane near the road, %d on a lane far from it, %d between lanes",
                                 count.leaps, count.endsOff, count.offNear, count.offBare, count.offBetween))
            for note in count.notes { print("BUS-AUDIT   " + note) }
            XCTAssertLessThanOrEqual(count.off, Self.ceilings[place.name] ?? 0, "\(place.name): points more than \(Self.allowed) m off the road")
            XCTAssertLessThanOrEqual(count.percentile(0.99), Self.p99, "\(place.name): the 99th percentile")
            for (spot, found) in zip(place.mended, count.mended) {
                let name = "\(place.name): (\(spot.latitude), \(spot.longitude))"
                print(String(format: "BUS-AUDIT   mended (%.5f, %.5f): %d points, worst %.2f m, at most %d leaps", spot.latitude, spot.longitude,
                             found.points, found.worst, found.leaps))
                XCTAssertGreaterThan(found.points, 0, "\(name): no bus by it")
                XCTAssertLessThanOrEqual(found.worst, Self.allowed, "\(name): a bus off the road")
                XCTAssertLessThanOrEqual(found.leaps, 1, "\(name): a bus from one road to another and back")
            }
            if environment["PLACEMENT_AUDIT_BARE"] != nil {
                for index in stride(from: 0, to: count.bare.count, by: max(1, count.bare.count / 12)) {
                    print(String(format: "BUS-AUDIT   no road under (%.5f, %.5f)", count.bare[index].latitude, count.bare[index].longitude))
                }
            }
        }
    }
}
