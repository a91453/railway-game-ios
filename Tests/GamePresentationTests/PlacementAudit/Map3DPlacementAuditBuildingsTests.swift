import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// BUILDING-FOOT-SKIRT (the height audit of 2026-11-29, O1; decision 389's
/// later note): no real building's wall ends in the air over a slope.
///
/// The audit (the private assets repository's
/// `docs/audits/all-objects-height-placement-2026-11-29/`) counted the
/// buildings whose floor, at the ground under their middle, stood 1 m or
/// more over the ground somewhere along their walls: 5,650 in twelve
/// places of four maps. This measures the same places as the game builds
/// them: every footprint's walls against the drawn ground under them,
/// every half metre along each wall, before (the wall's bottom at the
/// floor) and now (at its foundation's foot where it has one,
/// ``Map3DScene/Builder/realFooting(_:floor:)``), and holds the count of
/// buildings with a wall 0.3 m or more over its ground at none.
@MainActor
final class Map3DPlacementAuditBuildingsTests: XCTestCase {
    /// The audit's twelve places: its own worst building's spot where it
    /// names one, the town's middle for the level ones.
    static let places: [(map: String, name: String, latitude: Double, longitude: Double)] = [
        ("taiwan", "Muzha and Maokong", 24.97854, 121.58703),
        ("taiwan", "Beitou", 25.13769, 121.51501),
        ("taiwan", "Keelung harbour", 25.13636, 121.73431),
        ("taiwan", "Taipei Main Station", 25.0478, 121.5170),
        ("hongkong", "Mid-Levels", 22.27562, 114.15262),
        ("hongkong", "the Peak and Pok Fu Lam", 22.2690, 114.1420),
        ("hongkong", "Wong Chuk Hang", 22.24300, 114.16677),
        ("fukuoka", "Nagasaki", 32.75672, 129.87566),
        ("fukuoka", "Kumamoto Castle", 32.80552, 130.70639),
        ("fukuoka", "Kokura Castle", 33.8843, 130.8741),
        ("fukuoka", "Tenjin", 33.5914, 130.3989),
        ("rovaniemi", "Rovaniemi and Ounasvaara", 66.50835, 25.72725),
    ]

    /// The audit's own unit: a wall this far over its ground hangs, m.
    static let hanging: Float = 0.3
    /// How far each side of a place its buildings are measured, m.
    static let reach = 700.0

    struct Measured {
        var buildings = 0, founded = 0
        /// Buildings with a wall ``hanging`` or more, 1 m or more and 3 m or
        /// more over its ground: as they were, and as they are drawn now.
        var before = (hanging: 0, one: 0, three: 0), now = (hanging: 0, one: 0, three: 0)
        var worstBefore: Float = 0, worstNow: Float = 0, deepest: Float = 0
        /// Walls given a foundation, of all the walls.
        var foundedWalls = 0, walls = 0
    }

    /// A game on `map`, its heights and its footprints, as the app reads them.
    static func setting(_ map: String) throws -> (world: GameWorld, heights: HeightGrid?, tiles: FootprintTiles) {
        let session: GameSession
        var packs: [MapPack] = []
        switch map {
        case "hongkong":
            session = try TimetableCheckupAllBoughtTests.hongKong(rules: .realistic)
            packs = HongKongRailwaysTests.pack(.hongKong).map { [$0] } ?? []
        case "fukuoka":
            session = try FukuokaRailwaysTests.fukuoka()
            packs = HongKongRailwaysTests.pack(.fukuoka).map { [$0] } ?? []
        case "rovaniemi":
            session = try TimetableCheckupAllBoughtTests.rovaniemi(rules: .realistic)
            packs = HongKongRailwaysTests.pack(.rovaniemi).map { [$0] } ?? []
        default:
            session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        }
        let base = Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap")
        let tiles = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped),
                                       cities: packs.flatMap(\.buildingsFiles).compactMap { try? Data(contentsOf: $0, options: .alwaysMapped) })
        return (session.world, session.heights, tiles)
    }

    /// The footprints within ``reach`` of a place, each one's walls
    /// against the drawn ground under them.
    static func measure(world: GameWorld, heights: HeightGrid?, tiles: FootprintTiles, latitude: Double, longitude: Double) throws -> Measured {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: latitude, longitude: longitude), reach = Self.reach * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: heights)
        builder.levelGround(under: world.railwaySnapshot())
        let tolerance = Map3DScene.Builder.footTolerance
        var measured = Measured()
        for building in Map3DFootprints(tiles: tiles, frame: frame, region: region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let middle = (x: outline.reduce(0) { $0 + $1.x } / Double(outline.count), y: outline.reduce(0) { $0 + $1.y } / Double(outline.count))
            guard builder.contains(x: middle.x, y: middle.y) else { continue }
            let rings = building.rings.map { $0.map { builder.point(x: $0.x, y: $0.y, height: 0) } }
            let floor = builder.ground(x: middle.x, y: middle.y)
            let footing = builder.realFooting([rings], floor: floor)
            // Each wall's bottom over the lowest ground under it, the
            // ground read every half metre (not where the footing reads it).
            var before: Float = -.infinity, now: Float = -.infinity
            for (index, ring) in rings.enumerated() where ring.count >= 3 {
                for (wall, a) in ring.enumerated() {
                    let b = ring[(wall + 1) % ring.count]
                    let steps = max(1, Int(((b - a).length / 0.5).rounded(.up)))
                    var lowest = Float.infinity
                    for step in 0...steps {
                        let p = a + (b - a) * (Float(step) / Float(steps))
                        lowest = min(lowest, builder.drawnGround(x: p.x, z: p.z))
                    }
                    measured.walls += 1
                    var bottom = floor
                    if let footing, footing.lows[0][index][wall] < floor - tolerance {
                        bottom = footing.foot
                        measured.foundedWalls += 1
                        // The footing's own reading is no higher than this one's.
                        XCTAssertLessThanOrEqual(footing.lows[0][index][wall], lowest + 0.01)
                    }
                    before = max(before, floor - lowest)
                    now = max(now, bottom - lowest)
                    measured.deepest = max(measured.deepest, floor - bottom)
                }
            }
            measured.buildings += 1
            if footing != nil { measured.founded += 1 }
            if before >= hanging { measured.before.hanging += 1 }
            if before >= 1 { measured.before.one += 1 }
            if before >= 3 { measured.before.three += 1 }
            if now >= hanging { measured.now.hanging += 1 }
            if now >= 1 { measured.now.one += 1 }
            if now >= 3 { measured.now.three += 1 }
            measured.worstBefore = max(measured.worstBefore, before)
            measured.worstNow = max(measured.worstNow, now)
        }
        return measured
    }

    static func row(_ name: String, _ m: Measured) -> String {
        func f(_ value: Float) -> String { String(format: "%.2f", value) }
        return "\(name): \(m.buildings) buildings; before \(m.before.hanging) hang 0.3 m or more, \(m.before.one) 1 m, \(m.before.three) 3 m, "
            + "worst \(f(m.worstBefore)) m; now \(m.now.hanging) / \(m.now.one) / \(m.now.three), worst \(f(m.worstNow)) m; "
            + "\(m.founded) founded (\(m.foundedWalls) of \(m.walls) walls), the deepest \(f(m.deepest)) m"
    }

    /// The count the audit asked for, held at none: on the steepest of
    /// Taiwan's three places and of Hong Kong's, no building has a wall
    /// 0.3 m or more over the ground under it; and they are places it
    /// did before (so the count is of something).
    func testNoWallHangsOverASlope() throws {
        for (map, name) in [("taiwan", "Muzha and Maokong"), ("hongkong", "Mid-Levels")] {
            let place = try XCTUnwrap(Self.places.first { $0.name == name })
            let setting = try Self.setting(map)
            let measured = try Self.measure(world: setting.world, heights: setting.heights, tiles: setting.tiles, latitude: place.latitude,
                                            longitude: place.longitude)
            print("PLACEMENT-AUDIT-BUILDINGS", Self.row(name, measured))
            XCTAssertGreaterThan(measured.buildings, 150, name)
            XCTAssertGreaterThan(measured.before.one, 100, "\(name): no slope under these buildings")
            XCTAssertEqual(measured.now.hanging, 0, "\(name): buildings with a wall \(Self.hanging) m or more over its ground")
            XCTAssertLessThan(measured.worstNow, Self.hanging, name)
        }
    }

    /// A level town's buildings stand as they did: next to none of them is
    /// given a foundation.
    func testALevelTownIsLeftAsItWas() throws {
        let place = try XCTUnwrap(Self.places.first { $0.name == "Taipei Main Station" })
        let setting = try Self.setting("taiwan")
        let measured = try Self.measure(world: setting.world, heights: setting.heights, tiles: setting.tiles, latitude: place.latitude,
                                        longitude: place.longitude)
        print("PLACEMENT-AUDIT-BUILDINGS", Self.row(place.name, measured))
        XCTAssertGreaterThan(measured.buildings, 1_000)
        XCTAssertEqual(measured.now.hanging, 0)
        XCTAssertLessThanOrEqual(measured.founded * 100, measured.buildings, "over 1 % of a level town's buildings on foundations")
    }

    /// `PLACEMENT_AUDIT_BUILDINGS=1`: all twelve places, before and now.
    func testReport() throws {
        guard ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_BUILDINGS"] != nil else {
            throw XCTSkip("Set PLACEMENT_AUDIT_BUILDINGS=1 to measure the audit's twelve places (O1).")
        }
        var total = Measured()
        for map in ["taiwan", "hongkong", "fukuoka", "rovaniemi"] {
            let setting = try Self.setting(map)
            for place in Self.places where place.map == map {
                let measured = try Self.measure(world: setting.world, heights: setting.heights, tiles: setting.tiles, latitude: place.latitude,
                                                longitude: place.longitude)
                print("PLACEMENT-AUDIT-BUILDINGS", Self.row(place.name, measured))
                XCTAssertEqual(measured.now.hanging, 0, place.name)
                total.buildings += measured.buildings
                total.founded += measured.founded
                total.walls += measured.walls
                total.foundedWalls += measured.foundedWalls
                total.before = (total.before.hanging + measured.before.hanging, total.before.one + measured.before.one,
                                total.before.three + measured.before.three)
                total.now = (total.now.hanging + measured.now.hanging, total.now.one + measured.now.one, total.now.three + measured.now.three)
                total.worstBefore = max(total.worstBefore, measured.worstBefore)
                total.worstNow = max(total.worstNow, measured.worstNow)
                total.deepest = max(total.deepest, measured.deepest)
            }
        }
        print("PLACEMENT-AUDIT-BUILDINGS", Self.row("all twelve", total))
    }
}
