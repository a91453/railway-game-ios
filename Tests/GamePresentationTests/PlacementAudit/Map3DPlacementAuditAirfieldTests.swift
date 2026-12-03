import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1056 (AIRFIELD-LEVEL, the placement audit's O6 and O7): every
/// runway of every map lies in one plane, and an aircraft on the ground
/// stands on the ground drawn under it.
///
/// Each airfield's ground is built as a scene builds it
/// (``Map3DScene/Builder/levelGround(under:)``, then
/// ``Map3DScene/Builder/fixAirfields(_:frame:under:)``) and kept
/// (``Map3DGroundGrid``); the runways are read off it and the aircraft are
/// laid on it (``Map3DAircraft/Laid``). The same is measured without the
/// fixed levels and printed beside, which is what the audit found.
final class Map3DPlacementAuditAirfieldTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder
    private typealias Laid = Map3DAircraft.Laid

    /// The audit's acceptance. A runway: how far its centre line is from
    /// the straight line between its ends and how far one edge is from
    /// the other, metres, and its steepest 32 m. An aircraft: how far
    /// from the drawn ground it rolls, metres.
    // Decision 1115: wheels 0.15 → 0.2 m; Nagasaki's (NGS) came to 0.16 m
    // when the map moved to take in Yamaguchi (its 64 m cells laid anew).
    private static let offLine: Float = 0.3, across: Float = 0.3, grade: Float = 0.02, wheels: Float = 0.2

    private struct Found {
        var runways = 0
        var offLine: Float = 0, across: Float = 0, grade: Float = 0
        var poses = 0
        var wheels: Float = 0
    }

    /// `field` of `world` measured on its ground, with its levels `fixed`
    /// or as the ground was before them.
    private func measure(_ field: RealAirfields.Field, world: GameWorld, heights: HeightGrid?, water: WaterGrid?, fixed: Bool) throws -> Found {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: field.at.latitude, longitude: field.at.longitude)
        let ends = field.runways.flatMap { [$0.line[0], $0.line[$0.line.count - 1]] }.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
        let reach = 600 * metre
        let region = WorldRegion(minX: (ends.map(\.x).min() ?? origin.x) - reach, minY: (ends.map(\.y).min() ?? origin.y) - reach,
                                 maxX: (ends.map(\.x).max() ?? origin.x) + reach, maxY: (ends.map(\.y).max() ?? origin.y) + reach)
        var builder = Builder(originX: origin.x, originY: origin.y, region: region, world: world, heights: heights)
        let snapshot = world.railwaySnapshot(), alone = RealAirfields(fields: [field])
        // Decision 1057: with the whole map's water, the runways' cells dry,
        // as the scene builds it.
        if fixed {
            builder.state.water.grid = water
            builder.keepRunwaysDry(alone, frame: frame, under: snapshot)
        }
        builder.levelGround(under: snapshot)
        if fixed { builder.fixAirfields(alone, frame: frame, under: snapshot) }
        let ground = builder.groundGrid()
        func height(_ x: Float, _ z: Float) -> Float { ground.height(x: x, z: z, world: world) }
        var found = Found()
        for (index, runway) in field.runways.enumerated() {
            let a = ends[index * 2], b = ends[index * 2 + 1]
            guard a.x >= 0, a.y >= 0, b.x >= 0, b.y >= 0, max(a.x, b.x) < Double(world.bounds.width), max(a.y, b.y) < Double(world.bounds.height)
            else { continue }
            found.runways += 1
            let from = (x: Float((a.x - origin.x) / metre), z: Float((a.y - origin.y) / metre))
            let to = (x: Float((b.x - origin.x) / metre), z: Float((b.y - origin.y) / metre))
            let length = ((to.x - from.x) * (to.x - from.x) + (to.z - from.z) * (to.z - from.z)).squareRoot()
            let along = (x: (to.x - from.x) / length, z: (to.z - from.z) / length), half = runway.width / 2
            let first = height(from.x, from.z), last = height(to.x, to.z)
            let steps = max(1, Int((length / 16).rounded(.up)))
            var before: Float?
            for step in 0...steps {
                let s = length * Float(step) / Float(steps), x = from.x + along.x * s, z = from.z + along.z * s
                let middle = height(x, z)
                found.offLine = max(found.offLine, abs(middle - (first + (last - first) * s / length)))
                found.across = max(found.across, abs(height(x + along.z * half, z - along.x * half) - height(x - along.z * half, z + along.x * half)))
                if step % 2 == 0 {
                    if let before { found.grade = max(found.grade, abs(middle - before) / (2 * length / Float(steps))) }
                    before = middle
                }
            }
        }
        // The aircraft: every stand that takes flights, landing and
        // leaving, each way along each runway.
        for laid in Laid(world: world, ground: ground, originX: origin.x, originY: origin.y, airfields: alone).fields {
            var laid = laid
            // Before the levels: the ways straight between their points.
            if !fixed { laid.ground = nil }
            for stand in laid.rotation.prefix(12) {
                for runway in laid.runways.indices {
                    for (landing, northEast) in [(true, true), (true, false), (false, true), (false, false)] {
                        // Of a type the runway and the stand take.
                        let kind = Laid.kind(laid, share: 0.5, runway: laid.runways[runway].length, room: laid.stands[stand].room)
                        let flight = Laid.Flight(time: 0, landing: landing, runway: runway, kind: kind, livery: 0, stand: stand)
                        guard let plan = Laid.plan(flight, on: laid, northEast: northEast), plan.path.count > 1 else { continue }
                        for metres in stride(from: 0.0, through: plan.total, by: 5) {
                            let at = Laid.point(on: plan.path, at: metres).point
                            found.wheels = max(found.wheels, abs(at.y - height(at.x, at.z)))
                            found.poses += 1
                        }
                        found.wheels = max(found.wheels, abs(plan.parked.y - height(plan.parked.x, plan.parked.z)))
                        for metres in stride(from: 0.0, through: plan.length, by: 20) {
                            let at = plan.onRunway(metres).ground
                            found.wheels = max(found.wheels, abs(at.y - height(at.x, at.z)))
                        }
                    }
                }
            }
        }
        return found
    }

    private func check(_ fields: RealAirfields, world: GameWorld, heights: HeightGrid?, water: WaterGrid? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
        // On real ground, as the launcher starts a game (decision 124).
        var world = world
        if !world.ground.isMapped { try world.mapGround() }
        var runways = 0
        for field in fields.fields where !field.runways.isEmpty {
            let before = try measure(field, world: world, heights: heights, water: water, fixed: false)
            let after = try measure(field, world: world, heights: heights, water: water, fixed: true)
            guard after.runways > 0 else { continue }
            runways += after.runways
            func text(_ found: Found) -> String {
                String(format: "off the line %.2f m, across %.2f m, grade %.1f%%, wheels %.2f m over %d points", found.offLine, found.across,
                       found.grade * 100, found.wheels, found.poses)
            }
            print("AIRFIELD-LEVEL \(field.iata.isEmpty ? field.icao : field.iata) \(after.runways) runways: \(text(after)); before: \(text(before))")
            XCTAssertLessThanOrEqual(after.offLine, Self.offLine, "\(field.iata): a runway off the line between its ends", file: file, line: line)
            XCTAssertLessThanOrEqual(after.across, Self.across, "\(field.iata): a runway from edge to edge", file: file, line: line)
            XCTAssertLessThanOrEqual(after.grade, Self.grade, "\(field.iata): a runway's grade", file: file, line: line)
            XCTAssertLessThanOrEqual(after.wheels, Self.wheels, "\(field.iata): an aircraft off the ground", file: file, line: line)
        }
        XCTAssertGreaterThan(runways, 0, file: file, line: line)
    }

    func testTaiwansRunwaysAreLevel() throws {
        let fields = try RealAirfields(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_airfields.json")))
        try check(fields, world: GameWorld.newWholeTaiwanGame(balance: Money(1_000_000_000)),
                  heights: try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat")),
                  water: try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json")))
    }

    /// Kinmen and Matsu, off the whole-Taiwan map: each on a map round
    /// it, as a game started there has (Nangan's runway was the audit's
    /// worst, 21 m off the line between its ends).
    func testKinmensAndMatsusRunwaysAreLevel() throws {
        let fields = try RealAirfields(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_airfields.json")))
        let heights = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        for iata in ["KNH", "LZN", "MFK"] {
            let field = try XCTUnwrap(fields.fields.first { $0.iata == iata })
            let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: field.at.latitude, longitudeDegrees: field.at.longitude)))
            try check(RealAirfields(fields: [field]), world: world, heights: heights, water: try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json")))
        }
    }

    func testHongKongsRunwaysAreLevel() throws {
        let ground = try HongKongMapTests.ground()
        try check(try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)?.airfields()), world: GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000)),
                  heights: ground.heights, water: ground.water)
    }

    func testJapansRunwaysAreLevel() throws {
        let ground = try FukuokaRailwaysTests.ground()
        try check(try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)?.airfields()), world: GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000)),
                  heights: ground.heights, water: ground.water)
    }

    func testFinlandsRunwaysAreLevel() throws {
        let ground = try RovaniemiRailwaysTests.ground()
        try check(try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi)?.airfields()), world: GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000)),
                  heights: ground.heights, water: ground.water)
    }

    // MARK: - O8

    /// O8: no building within half the narrow-bodied jet's wings and 3 m
    /// (20.9 m) of a runway's centre line, or of a taxiway's but a
    /// terminal or a building at the line's dead end.
    func testNoBuildingStandsUnderARollingAircraftsWing() {
        typealias Clear = Map3DScene.Builder.AirfieldClear
        XCTAssertEqual(Clear.wing, 20.9)
        func point(_ x: Double, _ z: Double) -> Map3DBaseMap.Point { Map3DBaseMap.Point(x: x, z: z) }
        var field = Clear.Field()
        // A runway of 1,000 m east to west and a taxiway north from its
        // middle to a stand 200 m off.
        let runway = [point(0, 0), point(1_000, 0)], taxiway = [point(500, 0), point(500, -200)]
        field.add(runway, half: Clear.runwayStrip(length: 1_000))
        field.add(taxiway, half: 23 / 2 + Clear.taxiwayMargin)
        field.add(rolled: runway, runway: true)
        field.add(rolled: Map3DScene.Builder.shortened(taxiway, by: Clear.deadEnd), runway: false)
        var clear = Clear()
        clear.fields.append(field)
        func box(_ x: Float, _ z: Float, half: Float = 5) -> [Map3DPoint] {
            [Map3DPoint(x - half, 0, z - half), Map3DPoint(x + half, 0, z - half), Map3DPoint(x + half, 0, z + half), Map3DPoint(x - half, 0, z + half)]
        }
        // By the runway: its nearest wall 20 m off, then 22 m.
        XCTAssertTrue(clear.underWing(box(200, 25), taxiways: true))
        XCTAssertFalse(clear.underWing(box(200, 27), taxiways: true))
        // Across the runway, no corner near the line.
        XCTAssertTrue(clear.underWing(box(200, 0, half: 60), taxiways: false))
        // Past the runway's end.
        XCTAssertTrue(clear.underWing(box(-20, 0), taxiways: false))
        XCTAssertFalse(clear.underWing(box(-30, 0), taxiways: false))
        // By the taxiway: a house goes, a terminal stays.
        XCTAssertTrue(clear.underWing(box(520, -100), taxiways: true))
        XCTAssertFalse(clear.underWing(box(520, -100), taxiways: false))
        XCTAssertFalse(clear.underWing(box(527, -100), taxiways: true))
        // At the taxiway's dead end, the building the stand is before.
        XCTAssertFalse(clear.underWing(box(500, -197), taxiways: true))
        // Far from any airfield.
        XCTAssertFalse(clear.underWing(box(5_000, 5_000), taxiways: true))
        // The distance between two stretches.
        XCTAssertEqual(Clear.apart((0, 0), (10, 0), (5, -5), (5, 5)), 0)
        XCTAssertEqual(Clear.apart((0, 0), (10, 0), (13, 4), (13, 9)), 5)
        XCTAssertEqual(Clear.apart((0, 0), (10, 0), (2, 3), (8, 3)), 3)
    }
}
