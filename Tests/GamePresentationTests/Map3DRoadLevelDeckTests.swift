import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2384: a viaduct on a hillside runs level, held at its height over
/// the sea, and its piers stand out of the narrow water it crosses. The
/// decks' heights are Android's too, bit for bit
/// (`Map3DRoadEnginesTest.swiftGoldenSweepLevelDecks`).
final class Map3DRoadLevelDeckTests: XCTestCase {
    typealias Point = Map3DBaseMap.Point
    typealias Deck = Map3DRoadBridges.Deck
    private static let all = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    /// A scene 1,024 m square, its ground `height` metres at each corner of
    /// the 64 m grid.
    private func scene(_ height: (_ column: Int, _ row: Int) -> Int = { _, _ in 20 }) throws -> Map3DScene.Builder {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        let heights = (0..<side * side).map { Int16(height($0 % side, $0 / side)) }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        return Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
    }

    private func road(_ points: [(Double, Double)], level: Int = 0, kind: Map3DBaseMap.RoadKind = .trunk,
                      bounds: Map3DBaseMap.Bounds = all) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Point(x: $0.0, z: $0.1) }, bounds: bounds, bridgeLevel: level)
    }

    /// The deck's height over the ground until decision 2384: over the
    /// ground under each point.
    private static func before(_ deck: Deck, at p: Point, level: Int, ground: Float) -> Float {
        func away(_ q: Point) -> Float { Float(((p.x - q.x) * (p.x - q.x) + (p.z - q.z) * (p.z - q.z)).squareRoot()) }
        var height = ground
        for lift in deck.lifts { height = max(height, ground + lift.rise - deck.grade * max(0, away(lift.point) - Map3DRoadBridges.plateau)) }
        for held in deck.controls { height = max(height, ground + held.rise - deck.grade * max(0, away(held.point) - Map3DRoadBridges.controlFlat)) }
        for bound in deck.bounds where bound.isFloor { height = max(height, bound.height - deck.grade * max(0, away(bound.point) - bound.flat)) }
        for bound in deck.bounds where !bound.isFloor && level < bound.level ?? .max { height = min(height, bound.height + deck.grade * away(bound.point)) }
        return max(0, height - ground)
    }

    // MARK: The decks

    /// Numbers in a fixed order, the same in Kotlin.
    private struct Dice {
        var state: UInt32
        mutating func next(_ count: Int) -> Int {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Int((state >> 8) % UInt32(count))
        }
    }

    /// The grounds the sweep lays its decks on: level, 1 in 64, 1 in 6.4, a
    /// steep valley, and one no plane fits.
    private static let grounds: [(name: String, height: @Sendable (Int, Int) -> Int)] = [
        ("level", { _, _ in 20 }),
        ("gentle", { column, _ in 20 + column }),
        ("hillside", { column, _ in 20 + 10 * column }),
        ("valley", { column, _ in 20 + 25 * abs(column - 8) }),
        ("broken", { column, row in 20 + (column * 7 + row * 13) % 29 }),
    ]

    /// A deck of `dice`'s throws on `builder`'s ground: `bounds` tells
    /// whether anything holds it up or down besides.
    private func deck(_ dice: inout Dice, on builder: inout Map3DScene.Builder, bounds: Bool) -> Deck {
        func place() -> Point { Point(x: Double(64 + dice.next(3_585)) / 4, z: Double(64 + dice.next(3_585)) / 4) }
        func ground(_ p: Point) -> Float { builder.drawnGround(x: Float(p.x), z: Float(p.z)) }
        var lifts: [(point: Point, rise: Float, base: Float)] = [], controls = lifts, held: [Map3DRoadBridges.Bound] = []
        for _ in 0..<(1 + dice.next(3)) {
            let p = place()
            lifts.append((p, Map3DRoadBridges.rise(ofLevel: 1 + dice.next(5)), ground(p)))
        }
        for _ in 0..<dice.next(3) {
            let p = place()
            controls.append((p, Float(4 + dice.next(20)), ground(p)))
        }
        for _ in 0..<(bounds ? 1 + dice.next(3) : 0) {
            let p = place(), isFloor = dice.next(3) > 0, level = dice.next(4)
            held.append(.init(point: p, height: ground(p) + Float(dice.next(24)), isFloor: isFloor, flat: Float(dice.next(3) * 15), level: level == 0 ? nil : level))
        }
        let grade: Float = [0.05, 0.06, 0.08][dice.next(3)]
        var limits: [(point: Point, height: Float)] = []
        for _ in 0..<dice.next(3) {
            let p = place()
            limits.append((p, ground(p) + Float(dice.next(12))))
        }
        return Deck(lifts: lifts, grade: grade, bounds: held, controls: controls, limits: limits)
    }

    /// Bit for bit what it was on level ground; on any other, no more than
    /// 40 m up where it was not, still up wherever it was, its clearance
    /// kept where it crosses and over water.
    func testADeckKeepsWhatItClearsAndIsAsItWasOnLevelGround() throws {
        for (name, height) in Self.grounds {
            var builder = try scene(height), dice = Dice(state: 2_384)
            for number in 0..<120 {
                let deck = deck(&dice, on: &builder, bounds: number % 2 == 1), level = 1 + dice.next(4)
                let floors = deck.bounds.filter(\.isFloor), isHeldDown = floors.count < deck.bounds.count
                for _ in 0..<12 {
                    let p = Point(x: Double(dice.next(4_097)) / 4, z: Double(dice.next(4_097)) / 4)
                    let ground = builder.drawnGround(x: Float(p.x), z: Float(p.z))
                    let rise = builder.deckRise(deck, at: p, level: level), before = Self.before(deck, at: p, level: level, ground: ground)
                    if name == "level" { XCTAssertEqual(rise.bitPattern, before.bitPattern, "deck \(number) at \(p)") }
                    XCTAssertGreaterThanOrEqual(rise, min(before, Map3DRoadBridges.absoluteKeep) - 0.001, "\(name) \(number): still up at \(p)")
                    XCTAssertLessThanOrEqual(rise, max(before, Map3DRoadBridges.absoluteCap) + 0.001, "\(name) \(number): not too high at \(p)")
                    XCTAssertGreaterThanOrEqual(rise, 0)
                }
                guard !isHeldDown else { continue }
                for held in deck.lifts + deck.controls {
                    XCTAssertGreaterThanOrEqual(builder.deckRise(deck, at: held.point, level: level), held.rise - 0.001, "\(name) \(number): clears what it crosses")
                }
                for floor in floors {
                    let ground = builder.drawnGround(x: Float(floor.point.x), z: Float(floor.point.z))
                    XCTAssertGreaterThanOrEqual(ground + builder.deckRise(deck, at: floor.point, level: level), floor.height - 0.001, "\(name) \(number): over the water")
                }
            }
        }
    }

    /// A viaduct across a slope over one street: level 150 m each way of it,
    /// where it climbed with the ground, up to there at its grade from where
    /// it leaves the ground; on a slope too steep for that, it stays 5 m
    /// over the ground uphill.
    func testAViaductRunsLevelAcrossASlope() throws {
        for (climb, level) in [(1, 150.0), (6, 30)] {
            var builder = try scene { column, _ in 20 + climb * column }
            let map = Map3DBaseMap(roads: [road([(64, 500), (960, 500)], level: 1), road([(512, 300), (512, 700)], kind: .minor)])
            let bridges = builder.bridgeDecks(of: map, frame: nil), deck = bridges.decks[0]
            XCTAssertEqual(deck.lifts.map(\.base), [builder.drawnGround(x: 512, z: 500)], "the ground where it crosses")
            func ground(_ x: Double) -> Float { builder.drawnGround(x: Float(x), z: 500) }
            func top(_ x: Double) -> Float { ground(x) + builder.deckRise(deck, at: Point(x: x, z: 500), level: 1) }
            func before(_ x: Double) -> Float { ground(x) + Self.before(deck, at: Point(x: x, z: 500), level: 1, ground: ground(x)) }
            let over = ground(512) + 9
            for x in stride(from: 512 - 150.0, through: 512 + level, by: 10) {
                let up = ground(64) + deck.grade * Float(x - 64)
                XCTAssertEqual(top(x), min(over, max(before(x), up)), accuracy: 0.002, "level at \(x), 1 in \(64 / climb)")
            }
            XCTAssertEqual(before(512 + 150) - before(512 - 150), Float(climb) * 300 / 64, accuracy: 0.01, "it climbed with the ground")
            for x in stride(from: 512 + level, through: 512 + 150, by: 10) { XCTAssertGreaterThanOrEqual(top(x) - ground(x), 5 - 0.002, "up at \(x)") }
        }
    }

    /// Where a viaduct comes down to the ground on a slope falling away from
    /// the street it crosses, its end stands no higher than it did: held
    /// level to there, it stood 23 m up (on a hillside in Hong Kong 37 m,
    /// 6.9 m before), with a ramp too long to come down on. From the end it
    /// climbs at its grade, or as the ground does.
    func testAViaductsEndStandsNoHigherOverAFallingSlope() throws {
        var builder = try scene { column, _ in 20 + 8 * column }
        let map = Map3DBaseMap(roads: [road([(400, 500), (700, 500)], level: 1), road([(512, 300), (512, 700)], kind: .minor)])
        let bridges = builder.bridgeDecks(of: map, frame: nil), deck = bridges.decks[0]
        XCTAssertEqual(deck.limits.map(\.point.x).sorted(), [400, 700])
        func ground(_ x: Double) -> Float { builder.drawnGround(x: Float(x), z: 500) }
        func rise(_ x: Double) -> Float { builder.deckRise(deck, at: Point(x: x, z: 500), level: 1) }
        XCTAssertEqual(ground(512) + 9 - ground(400), 23, accuracy: 0.01, "level it would stand this high")
        XCTAssertEqual(rise(400), 9, accuracy: 0.002, "as it did")
        XCTAssertEqual(rise(512), 9, accuracy: 0.002, "clears the street")
        for x in stride(from: 400.0, through: 502, by: 10) {
            let climbs = ground(x + 10) + rise(x + 10) - ground(x) - rise(x)
            XCTAssertLessThanOrEqual(climbs, max(deck.grade * 10, ground(x + 10) - ground(x)) + 0.002, "no steeper than it was at \(x)")
        }
        for end in bridges.ends { XCTAssertLessThanOrEqual(end.rise, 9.002) }
    }

    /// Down a hillside steeper than its grade, a viaduct held level from the
    /// top would stand more than 40 m up: it leaves that height at its grade
    /// and does not run along it with the ground, nor as steeply as it did.
    func testAViaductAtItsHighestDoesNotClimbWithTheGround() throws {
        var builder = try scene { column, _ in 20 + 9 * min(max(column - 4, 0), 7) }
        let streets = [280.0, 420, 560, 700, 840].map { road([($0, 300), ($0, 700)], kind: .minor) }
        let bridges = builder.bridgeDecks(of: Map3DBaseMap(roads: [road([(64, 500), (960, 500)], level: 4)] + streets), frame: nil), deck = bridges.decks[0]
        XCTAssertGreaterThan(deck.limits.count, 2, "its ends and where it is as high as it may be")
        func top(_ x: Double, old: Bool = false) -> Float {
            builder.drawnGround(x: Float(x), z: 500) + builder.deckRise(deck, at: Point(x: x, z: 500), level: 4, overGround: old)
        }
        var highest: Float = 0
        for x in stride(from: 64.0, through: 940, by: 10) {
            let ground = builder.drawnGround(x: Float(x), z: 500)
            highest = max(highest, top(x) - ground)
            XCTAssertLessThanOrEqual(top(x) - ground, 40.01)
            XCTAssertLessThanOrEqual(abs(top(x + 10) - top(x)), max(deck.grade * 10, abs(top(x + 10, old: true) - top(x, old: true))) + 0.35, "at \(x)")
        }
        XCTAssertGreaterThan(highest, 28, "level from uphill")
    }

    /// On a road's bed cut or filled off the drawn ground, the deck's height
    /// over the sea is the same.
    func testADeckIsAtOneHeightWhateverBedAsks() throws {
        var builder = try scene { column, _ in 20 + 2 * column }
        let p = Point(x: 460, z: 500), lift = Point(x: 512, z: 500)
        let deck = Deck(lifts: [(lift, 9, builder.drawnGround(x: 512, z: 500))], grade: 0.05, bounds: [])
        let ground = builder.drawnGround(x: 460, z: 500)
        for bed in [ground - 2, ground, ground + 2] {
            XCTAssertEqual(bed + builder.deckRise(deck, at: p, level: 1, ground: bed), ground + builder.deckRise(deck, at: p, level: 1), accuracy: 0.001)
        }
    }

    /// The sweep Android's port gives bit for bit: `deckRise` of 60 decks on
    /// each ground, 8 points of each, and every piece of a hillside's
    /// bridges, its dips and its lifts included, each 20 m.
    func testTheSweepAndroidLocks() throws {
        var lines: [String] = []
        for (index, (_, height)) in Self.grounds.enumerated() {
            var builder = try scene(height), dice = Dice(state: 7 + UInt32(index))
            for number in 0..<60 {
                let deck = deck(&dice, on: &builder, bounds: number % 2 == 1), level = 1 + dice.next(4)
                // Short of the map's last square, whose far corner is the next block's.
                for _ in 0..<8 {
                    let p = Point(x: Double(dice.next(3_840)) / 4, z: Double(dice.next(3_840)) / 4)
                    let bed = dice.next(2) == 0 ? nil : builder.drawnGround(x: Float(p.x), z: Float(p.z)) + Float(dice.next(5) - 2)
                    lines.append("D \(index) \(number) \(builder.deckRise(deck, at: p, level: level, ground: bed).bitPattern)")
                }
            }
            let roads = [road([(60, 500), (964, 500)], level: 2, kind: .motorway), road([(300, 500), (420, 530), (900, 700)], level: 1, kind: .primary),
                         road([(350, 200), (350, 900)], kind: .minor), road([(700, 200), (700, 900)], kind: .minor), road([(120, 120), (120, 900)], level: 1),
                         // A link road off the motorway down to the ground.
                         Map3DBaseMap.Road(kind: .motorway, isRamp: true, points: [Point(x: 560, z: 500), Point(x: 700, z: 470), Point(x: 860, z: 400)], bounds: Self.all, bridgeLevel: 2)]
            let bridges = builder.bridgeDecks(of: Map3DBaseMap(roads: roads), frame: nil)
            for (number, piece) in bridges.pieces.enumerated() {
                for step in 0...48 {
                    lines.append("P \(index) \(number) \(step) \(builder.pieceRise(bridges, piece: number, at: piece.point(along: Double(step) * 20)).bitPattern)")
                }
            }
            for end in bridges.ends { lines.append("E \(index) \(end.rise.bitPattern) \(end.grade.bitPattern)") }
            // And over the roads' beds, cut and filled off the ground.
            let map = Map3DBaseMap(roads: roads)
            builder.state.roadBed = builder.roadBed(of: map)
            let bedded = builder.bridgeDecks(of: map, frame: nil)
            for (number, piece) in bedded.pieces.enumerated() {
                for step in 0...48 {
                    lines.append("B \(index) \(number) \(step) \(builder.pieceRise(bedded, piece: number, at: piece.point(along: Double(step) * 20)).bitPattern)")
                }
            }
            for end in bedded.ends { lines.append("F \(index) \(end.rise.bitPattern) \(end.grade.bitPattern)") }
        }
        // FNV-1a, 64 bits, of the lines, each with its line feed.
        let hash = lines.joined(separator: "\n").utf8.reduce(into: UInt64(0xcbf2_9ce4_8422_2325)) { $0 = ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        print("[2384] sweep: \(lines.count) lines, \(String(hash, radix: 16))")
        XCTAssertEqual(lines.count, Self.sweep.lines)
        XCTAssertEqual(String(hash, radix: 16), Self.sweep.hash, "change Android's port and its test with it")
    }

    private static let sweep = (lines: 4_390, hash: "3caae13bcfa96caf")

    // MARK: The real maps

    /// Two hillsides 2 km square, over the base map and the measured ground:
    /// 馬鞍山 in Hong Kong and 長崎 in Kyushu. Their viaducts climb and fall
    /// steeply at less than two thirds of the places they did, come down
    /// nowhere they did not, keep their height over what they cross, and
    /// end no higher.
    func testRealHillsidesRunLevel() throws {
        for (city, latitude, longitude) in [(OverseasMap.hongKong, 22.4238, 114.2510), (.fukuoka, 32.7163, 129.8854)] {
            let ground = try OverseasGround(city: city, pack: try XCTUnwrap(HongKongRailwaysTests.pack(city))), heights = try XCTUnwrap(ground.heights)
            var world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000))
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), at = frame.worldPosition(latitude: latitude, longitude: longitude)
            let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
            let half = 1_000 * Map3DScene.Builder.metre
            let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: heights)
            let bridges = builder.bridgeDecks(of: map, frame: frame)
            builder.state.roadBridges = bridges
            var samples = 0, steep = 0, steepBefore = 0
            for piece in bridges.pieces where !piece.isRamp {
                let deck = bridges.decks[piece.deck], length = piece.travelled(to: piece.points[piece.points.count - 1])
                var tops: [(now: Float, before: Float)] = []
                for along in stride(from: 0, through: length, by: 10) {
                    let p = piece.point(along: along), drawn = builder.drawnGround(x: Float(p.x), z: Float(p.z))
                    let now = builder.deckRise(deck, at: p, level: piece.level), before = builder.deckRise(deck, at: p, level: piece.level, overGround: true)
                    XCTAssertGreaterThanOrEqual(now, min(before, Map3DRoadBridges.absoluteKeep) - 0.01, "\(city) down at \(p)")
                    XCTAssertLessThanOrEqual(now, max(before, Map3DRoadBridges.absoluteCap) + 0.01, "\(city) too high at \(p)")
                    tops.append((drawn + now, drawn + before))
                    guard tops.count >= 3, before >= 1 else { continue }
                    samples += 1
                    if abs(tops[tops.count - 1].now - tops[tops.count - 3].now) > 0.08 * 20 { steep += 1 }
                    if abs(tops[tops.count - 1].before - tops[tops.count - 3].before) > 0.08 * 20 { steepBefore += 1 }
                }
            }
            print("[2384] \(city): over 8 % at \(steepBefore) -> \(steep) of \(samples)")
            XCTAssertGreaterThan(samples, 50, "\(city)")
            XCTAssertGreaterThan(steepBefore, 10, "\(city): a hillside")
            XCTAssertLessThan(steep * 3, steepBefore * 2, "\(city)")
            for (number, deck) in bridges.decks.enumerated() {
                let level = bridges.pieces.filter { $0.deck == number }.map(\.level).max() ?? 1
                for held in deck.lifts + deck.controls {
                    let before = builder.deckRise(deck, at: held.point, level: level, overGround: true)
                    XCTAssertGreaterThanOrEqual(builder.deckRise(deck, at: held.point, level: level), min(before, held.rise) - 0.01, "\(city) clears \(held.point)")
                }
                for piece in bridges.pieces where piece.deck == number {
                    for end in (piece.opens.first ? [piece.points[0]] : []) + (piece.opens.last ? [piece.points[piece.points.count - 1]] : []) {
                        XCTAssertLessThanOrEqual(builder.deckRise(deck, at: end, level: level), builder.deckRise(deck, at: end, level: level, overGround: true) + 0.01,
                                                 "\(city) its end at \(end)")
                    }
                }
            }
        }
    }

    /// Where roads run on from a bridge's end on their beds, cut into the
    /// hills (熊本站's west, and 馬鞍山), each starts as high as the bridge's
    /// deck stands there: not 2.2 m under it, planned over the drawn ground.
    func testRoadsRunOnFromABridgesEndAtItsHeight() throws {
        for (city, latitude, longitude) in [(OverseasMap.fukuoka, 32.7900, 130.6894), (.hongKong, 22.4238, 114.2510)] {
            let ground = try OverseasGround(city: city, pack: try XCTUnwrap(HongKongRailwaysTests.pack(city))), heights = try XCTUnwrap(ground.heights)
            var world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000))
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), at = frame.worldPosition(latitude: latitude, longitude: longitude)
            let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
            let half = 1_000 * Map3DScene.Builder.metre
            let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: heights)
            if let grid = heights.streetLevels { builder.state.streets.levels = Map3DStreetLevels(grid: grid, frame: frame, originX: at.x, originY: at.y) }
            builder.state.roadBed = builder.roadBed(of: map)
            let bridges = builder.bridgeDecks(of: map, frame: frame)
            var checked = 0, offBed = 0
            for (number, piece) in bridges.pieces.enumerated() {
                for end in (piece.opens.first ? [piece.points[0]] : []) + (piece.opens.last ? [piece.points[piece.points.count - 1]] : []) {
                    // Only one bridge ends there.
                    guard !bridges.pieces.indices.contains(where: { $0 != number && bridges.pieces[$0].points.contains { hypot($0.x - end.x, $0.z - end.z) < 2 } }) else { continue }
                    let bed = builder.roadGround(at: end, onDeck: false), rise = builder.pieceRise(bridges, piece: number, at: end, ground: bed)
                    for on in bridges.ends where on.point == end {
                        checked += 1
                        if abs(bed - builder.drawnGround(x: Float(end.x), z: Float(end.z))) > 1 { offBed += 1 }
                        XCTAssertEqual(on.rise, rise, accuracy: 0.1, "\(city) at \(end)")
                    }
                }
            }
            XCTAssertGreaterThan(checked, 10, "\(city)")
            XCTAssertGreaterThan(offBed, 0, "\(city): a bed off the ground")
        }
    }

    // MARK: The piers

    private func water(_ minX: Double, _ maxX: Double, tile: Map3DBaseMap.Bounds = all) -> Map3DBaseMap.Area {
        Map3DBaseMap.Area(cover: .water, rings: [[Point(x: minX, z: 0), Point(x: maxX, z: 0), Point(x: maxX, z: 1_024), Point(x: minX, z: 1_024)]], bounds: tile)
    }

    /// The road piers under `roads` over `areas`, by how far east they are.
    private func piers(_ roads: [Map3DBaseMap.Road], over areas: [Map3DBaseMap.Area]) throws -> [Map3DPoint] {
        var builder = try scene()
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(areas: areas, roads: roads))
        return builder.state.elevated.roadBridgePiers.sorted { ($0.x, $0.z) < ($1.x, $1.z) }
    }

    /// A street under each end holds the viaduct up all along.
    private var streets: [Map3DBaseMap.Road] {
        [180.0, 300, 420, 540, 660, 780].map { road([($0, 300), ($0, 380)], kind: .minor) }
    }

    private func viaduct(_ from: Double = 100, _ to: Double = 860, z: Double = 340) -> Map3DBaseMap.Road { road([(from, z), (to, z)], level: 1) }

    /// The gaps between piers one row has.
    private func spans(_ piers: [Map3DPoint]) -> [Float] { zip(piers, piers.dropFirst()).map { $1.x - $0.x } }

    /// Its piers stand at x = 100 + 19 + 38 n: one of them in a creek moves
    /// onto its bank, and none is lost.
    func testAPierInACreekMovesOntoItsBank() throws {
        let dry = try piers([viaduct()] + streets, over: [])
        XCTAssertGreaterThan(dry.count, 15)
        // Round the pier at 461 (100 + 19 + 9 * 38).
        let creek = (low: 445.0, high: 475.0)
        XCTAssertTrue(dry.contains { Double($0.x) > creek.low && Double($0.x) < creek.high }, "one stood in it")
        let wet = try piers([viaduct()] + streets, over: [water(creek.low, creek.high)])
        XCTAssertEqual(wet.count, dry.count)
        for pier in wet { XCTAssertFalse((creek.low - 2...creek.high + 2).contains(Double(pier.x)), "a pier in the creek: \(pier)") }
        XCTAssertLessThanOrEqual(try XCTUnwrap(spans(wet).max()), 76.01)
    }

    /// Two carriageways' middle pier too, which stands on neither one's line.
    func testAMiddlePierMovesOutOfTheCreekAsWell() throws {
        let roads = [viaduct(), road([(860, 354), (100, 354)], level: 1)] + streets.map { road([($0.points[0].x, 300), ($0.points[0].x, 390)], kind: .minor) }
        let dry = try piers(roads, over: []), wet = try piers(roads, over: [water(445, 475)])
        XCTAssertTrue(dry.allSatisfy { abs($0.z - 347) < 0.1 }, "in the middle")
        XCTAssertTrue(dry.contains { (445...475).contains($0.x) })
        XCTAssertTrue(wet.allSatisfy { abs($0.z - 347) < 0.1 }, "still in the middle: \(wet)")
        XCTAssertFalse(wet.contains { (443...477).contains($0.x) }, "\(wet)")
        XCTAssertLessThanOrEqual(try XCTUnwrap(spans(wet).max()), 76.01)
        XCTAssertLessThanOrEqual(wet.count, dry.count)
        XCTAssertGreaterThanOrEqual(wet.count, dry.count - 1)
    }

    /// A river wider than 80 m keeps its piers in it, though a tile's edge
    /// cuts the bridge over it in two short ones.
    func testARiversPiersStayInIt() throws {
        let river = [water(400, 500)]
        XCTAssertEqual(try piers([viaduct()] + streets, over: river), try piers([viaduct()] + streets, over: []).map { $0 })
        let west = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 440, maxZ: 1_024), east = Map3DBaseMap.Bounds(minX: 440, minZ: 0, maxX: 1_024, maxZ: 1_024)
        let cut = [road([(100, 340), (440, 340)], level: 1, bounds: west), road([(440, 340), (860, 340)], level: 1, bounds: east)]
        let builder = try { () -> Map3DScene.Builder in
            var builder = try scene()
            builder.state.roadBridges = builder.bridgeDecks(of: Map3DBaseMap(areas: river, roads: cut + streets), frame: nil)
            return builder
        }()
        XCTAssertTrue(builder.state.roadBridges.channels.isEmpty, "one river, not two creeks")
        XCTAssertEqual(try piers(cut + streets, over: river), try piers(cut + streets, over: []))
    }

    /// Over a canal no dry place reaches across, the least piers stand in
    /// it that leave no span over 76 m; the others leave.
    func testNoSpanOverACanalIsLongerThanTwo() throws {
        var kept = 0, moved = 0
        for low in stride(from: 380.0, through: 456, by: 4) {
            for width in [30.0, 50, 70, 78] {
                let dry = try piers([viaduct()] + streets, over: []), wet = try piers([viaduct()] + streets, over: [water(low, low + width)])
                XCTAssertLessThanOrEqual(try XCTUnwrap(spans(wet).max()), 76.01, "\(width) m from \(low): \(wet.map(\.x))")
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(spans(wet).min()), 11.9)
                let before = dry.filter { ($0.x > Float(low)) && ($0.x < Float(low + width)) }.count
                let after = wet.filter { ($0.x > Float(low)) && ($0.x < Float(low + width)) }.count
                XCTAssertLessThanOrEqual(after, before, "\(width) m from \(low)")
                for index in wet.indices.dropFirst().dropLast() where wet[index].x > Float(low + 6) && wet[index].x < Float(low + width - 6) {
                    XCTAssertGreaterThan(wet[index + 1].x - wet[index - 1].x, 76, "\(width) m from \(low): the one at \(wet[index].x) need not stand in it")
                }
                kept += after
                moved += before - after
            }
        }
        XCTAssertGreaterThan(moved, kept)
        XCTAssertGreaterThan(kept, 0, "some spans need one")
    }

    /// A pier that would step out of the creek onto a street there goes
    /// further, and one only the street stops moves as it did.
    func testAPierLeavesTheCreekAndTheStreetBesideIt() throws {
        let street = road([(471, 200), (471, 500)], kind: .primary)
        let wet = try piers([viaduct(), street] + streets, over: [water(454, 464)])
        for pier in wet {
            XCTAssertFalse((453...465).contains(pier.x), "in the creek: \(pier)")
            XCTAssertGreaterThan(abs(pier.x - 471), 4.5 + 1, "in the street: \(pier)")
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(spans(wet).max()), 76.01)
    }

    /// The runs of water: 80 m is narrow, 90 m is not, and 50 m and over
    /// still holds a deck up.
    func testNarrowWaterIsEightyMetresOrLess() {
        func run(_ count: Int, from x: Double) -> [Point] { (0..<count).map { Point(x: x + Double($0) * 10, z: 0) } }
        let eight = run(8, from: 0), nine = run(9, from: 200), one = run(1, from: 400)
        XCTAssertEqual(Map3DRoadBridges.narrowWater(eight + nine + one), eight + one)
        XCTAssertEqual(Map3DRoadBridges.wideWater(eight + nine + one), eight + nine)
        XCTAssertTrue(Map3DRoadBridges.narrowWater([]).isEmpty)
        XCTAssertEqual(Map3DRoadBridgePiers.maxSpan, 76)
        XCTAssertEqual(Map3DRoadBridges.absoluteKeep, Map3DRoadParapetLamps.lowest, "the least a parapet's light stands at")
    }
}
