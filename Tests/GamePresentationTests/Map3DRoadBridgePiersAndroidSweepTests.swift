import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2425: what holds up a raised road is Android's too, bit for bit:
/// three sweeps whose hashes `Map3DRoadBridgePiersEngineTest` locks as well.
/// A change here that moves one moves Android's port with it.
final class Map3DRoadBridgePiersAndroidSweepTests: XCTestCase {
    private typealias Point = Map3DBaseMap.Point
    private typealias Piers = Map3DRoadBridgePiers
    private typealias Kind = Map3DBaseMap.RoadKind
    private static let look = Map3DElevatedLook.roadBridge

    // MARK: What both platforms share

    /// Numbers in a fixed order, the same in Kotlin.
    private struct Dice {
        var state: UInt32
        mutating func next(_ count: Int) -> Int {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Int((state >> 8) % UInt32(count))
        }
    }

    /// FNV-1a, 64 bits, of the lines, each but the last with its line feed.
    private static func hash(_ lines: [String]) -> String {
        String(lines.joined(separator: "\n").utf8.reduce(into: UInt64(0xcbf2_9ce4_8422_2325)) { $0 = ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16)
    }

    /// The same of whole words.
    private struct Words {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        mutating func add(_ word: UInt32) { hash = (hash ^ UInt64(word)) &* 0x100_0000_01b3 }
        mutating func add(_ number: Float) { add(number.bitPattern) }
    }

    private static func bits(_ p: Map3DPoint) -> String { "\(p.x.bitPattern) \(p.y.bitPattern) \(p.z.bitPattern)" }

    private func check(_ name: String, _ lines: [String], _ locked: (lines: Int, hash: String)) {
        let hash = Self.hash(lines)
        print("[2425] \(name): \(lines.count) lines, \(hash)")
        if let folder = ProcessInfo.processInfo.environment["PIER_SWEEP_DUMP"] {
            try? lines.joined(separator: "\n").write(toFile: "\(folder)/\(name)-swift.txt", atomically: true, encoding: .utf8)
        }
        XCTAssertEqual(lines.count, locked.lines, name)
        XCTAssertEqual(hash, locked.hash, "\(name): change Android's port and its test with it")
    }

    // MARK: G1: which piers stand, and where

    /// A strip across the way of a set's decks, metres along it.
    private struct Strip {
        let low: Float, high: Float
        func holds(_ along: Float, room: Float) -> Bool { along > low - room && along < high + room }
    }

    /// 300 sets of piers asked for by turns under one deck, two side by
    /// side, two carriageways, a link road beside its main road, one deck
    /// over another, over narrow water and over a street, half of them with
    /// their decks recorded.
    func testStandingIsAndroids() {
        var lines: [String] = [], dice = Dice(state: 2_425)
        for number in 0..<300 {
            let scene = number % 7
            let headings: [(Float, Float)] = [(4, 0), (0, 4), (3, 4), (-3, 4), (12, 5), (4, -1)]
            let (hx, hz) = headings[dice.next(6)]
            let length = (hx * hx + hz * hz).squareRoot(), ux = hx / length, uz = hz / length
            let startX = Float(100 + dice.next(800)), startZ = Float(100 + dice.next(800))
            let kind = [Kind.motorway, .trunk, .primary, .secondary][dice.next(4)]
            let top = Float(24 + dice.next(20)), slope = Float(dice.next(3) - 1) * 0.03125
            // Each deck: how far beside the first, whether it runs the other way, how much higher, a link road, its level.
            var decks: [(aside: Float, back: Bool, over: Float, link: Bool, level: Int)] = [(0, false, 0, false, 1)]
            switch scene {
            case 1: decks.append((Float(6 + dice.next(25)) / 4, dice.next(2) == 1, Float(dice.next(5)) / 4, false, 1))
            case 2: decks.append((Float(28 + dice.next(64)) / 4, true, Float(dice.next(11)) / 4, false, 1))
            case 3: decks.append((Float(20 + dice.next(28)) / 4, dice.next(2) == 1, Float(dice.next(3)), true, 1))
            case 4: decks.append((Float(dice.next(3)), dice.next(2) == 1, 6, false, 2))
            case 5, 6:
                if dice.next(3) > 0 { decks.append((Float(8 + dice.next(64)) / 4, true, 0, false, 1)) }
                if dice.next(3) == 0 { decks.append((Float(-12 - dice.next(8)) / 2, false, 0, false, 1)) }
            default: break
            }
            let count = 3 + dice.next(4), total = Float(38 * count)
            var tracks: [Strip] = [], waters: [Strip] = [], streets: [Strip] = []
            if dice.next(3) == 0 {
                let low = Float(dice.next(38 * count))
                tracks.append(Strip(low: low, high: low + 3))
            }
            if scene == 5 {
                let low = Float(dice.next(38 * count))
                waters.append(Strip(low: low, high: low + Float(5 + dice.next(76))))
            }
            if scene == 6 || dice.next(4) == 0 {
                for _ in 0..<(1 + dice.next(3)) {
                    let low = Float(dice.next(38 * count))
                    streets.append(Strip(low: low, high: low + Float(5 + dice.next(9))))
                }
            }
            func along(_ p: Map3DPoint) -> Float { (p.x - startX) * ux + (p.z - startZ) * uz }
            func height(_ p: Map3DPoint) -> Float {
                let square = Int((p.x / 16).rounded(.down)) + 3 * Int((p.z / 16).rounded(.down))
                return 20 + Float((square % 5 + 5) % 5) * 0.25
            }
            func wet(_ p: Map3DPoint, _ column: Float) -> Float? {
                tracks.contains { $0.holds(along(p), room: column / 2 + 3) } ? nil : height(p)
            }
            func dry(_ p: Map3DPoint, _ column: Float) -> Float? {
                waters.contains { $0.holds(along(p), room: column / 2 + 2) } ? nil : wet(p, column)
            }
            var piers = Piers(), asked = 0
            for (row, deck) in decks.enumerated() {
                let phase = Float(dice.next(38))
                let sign: Float = deck.back ? -1 : 1
                let width = Float(6 + dice.next(12))
                func place(_ s: Float) -> Map3DPoint {
                    Map3DPoint(startX + ux * s - uz * deck.aside, 0, startZ + uz * s + ux * deck.aside)
                }
                func height(_ s: Float) -> Float { top + deck.over + slope * s }
                let forward = Map3DPoint(hx * sign, slope * length * sign, hz * sign)
                if number % 2 == 0 {
                    let from = place(-19), to = place(total + 19)
                    let a = Map3DPoint(from.x, height(-19), from.z), b = Map3DPoint(to.x, height(total + 19), to.z)
                    piers.addDeckSegment(Piers.DeckSegment(a: deck.back ? b : a, b: deck.back ? a : b, width: width, kind: kind, isRamp: deck.link,
                                                           level: deck.level, deckID: row))
                }
                for step in 0..<count {
                    let s = phase + Float(38 * step), foot = place(s), ground = dry(foot, Self.look.column)
                    var slides: [Piers.Slide] = []
                    for offset in Piers.slideOffsets where dice.next(4) > 0 {
                        let at = place(s + offset * sign)
                        slides.append(Piers.Slide(offset: offset, position: at, deckTop: height(s + offset * sign), forward: forward, anchor: at))
                    }
                    let isStill = dice.next(40) == 0
                    piers.ask(Piers.Request(
                        foot: Map3DPoint(foot.x, ground ?? 20, foot.z), deckTop: height(s), forward: isStill ? Map3DPoint(0, 0, 0) : forward, width: width,
                        anchor: foot, kind: dice.next(8) == 0 ? nil : kind, isRamp: deck.link, level: deck.level, deckID: row,
                        nominalValid: ground != nil, slides: slides, blockedByWaterOnly: ground == nil && wet(foot, Self.look.column) != nil,
                        station: Double(deck.back ? total - s : s), stretch: number % 3 == 0 ? nil : -38...Double(total) + 38
                    ))
                    asked += 1
                }
            }
            let standing = piers.standing(look: Self.look, ground: dry, wetGround: wet) { foot, _, halfAlong, halfAcross in
                !streets.contains { $0.holds(along(foot), room: max(halfAlong, halfAcross)) }
            }
            lines.append("A \(number) \(asked) \(standing.count)")
            for pier in standing {
                let shape = "\(Self.bits(pier.foot)) \(pier.deckTop.bitPattern) \(pier.lowTop.bitPattern) \(Self.bits(pier.forward))"
                let size = "\(pier.column.bitPattern) \(pier.cap.bitPattern) \(Self.bits(pier.anchor))"
                let asked = pier.requests.map { String($0) }.joined(separator: ",")
                lines.append("S \(number) \(shape) \(size) \(asked) \(pier.isTwinMerged ? 1 : 0) \(pier.slideOffset.bitPattern)")
            }
        }
        check("standing", lines, Self.standing)
    }

    // MARK: G2: whole scenes

    /// The grounds of `Map3DRoadLevelDeckTests`: level, 1 in 64, 1 in 6.4, a
    /// steep valley, and one no plane fits.
    private static let grounds: [@Sendable (Int, Int) -> Int] = [
        { _, _ in 20 },
        { column, _ in 20 + column },
        { column, _ in 20 + 10 * column },
        { column, _ in 20 + 25 * abs(column - 8) },
        { column, row in 20 + (column * 7 + row * 13) % 29 },
    ]

    /// A scene 1,024 m square, its ground `height` metres at each corner of
    /// the 64 m grid.
    private func scene(_ height: (_ column: Int, _ row: Int) -> Int) throws -> Map3DScene.Builder {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        let heights = (0..<side * side).map { Int16(height($0 % side, $0 / side)) }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        return Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
    }

    /// A road, its line inside its tile (`laid`; its own points when it is
    /// `nil`) and that line's points over water.
    private struct Way {
        var kind = Kind.trunk
        var level = 0
        var link = false
        let points: [(Double, Double)]
        var west = 0.0, east = 1_024.0
        var laid: [(Double, Double)]?
        var wet: [(Double, Double)] = []
    }

    private static func streets(_ xs: [Double], kind: Kind = .minor) -> [Way] {
        xs.map { Way(kind: kind, points: [($0, 120), ($0, 900)]) }
    }

    /// A creek 50 m wide and a river 110 m wide along `z`.
    private static func rivers(_ z: Double) -> [(Double, Double)] {
        let xs: [Double] = Array(stride(from: 440.0, through: 480, by: 10)) + Array(stride(from: 600.0, through: 700, by: 10))
        return xs.map { ($0, z) }
    }

    /// Each made on its own: one literal of them all takes the compiler too long.
    private static let networks: [[Way]] = [
        overStreets, carriageways, sideBySide, linkRoad, stacked, overWater, wideStreets, overTrack, oddRoads,
    ]

    private static func bridge(_ kind: Kind, _ points: [(Double, Double)], level: Int = 1, link: Bool = false, wet: [(Double, Double)] = []) -> Way {
        Way(kind: kind, level: level, link: link, points: points, wet: wet)
    }

    /// One viaduct over streets.
    private static let overStreets: [Way] = [bridge(.trunk, [(60, 500), (940, 500)])] + streets([180, 300, 420, 540, 660, 780, 900])

    /// Two carriageways 14 m apart.
    private static let carriageways: [Way] = {
        let east = bridge(.motorway, [(60, 480), (940, 480)]), west = bridge(.motorway, [(940, 494), (60, 494)])
        return [east, west] + streets([200, 400, 600, 800])
    }()

    /// Two roads side by side, aslant.
    private static let sideBySide: [Way] = {
        let one = bridge(.tertiary, [(60, 300), (900, 700)]), other = bridge(.tertiary, [(60, 305), (900, 705)])
        return [one, other] + streets([150, 350, 550, 750])
    }()

    /// A link road off a motorway of the second level.
    private static let linkRoad: [Way] = {
        let main = bridge(.motorway, [(60, 500), (940, 500)], level: 2)
        let link = bridge(.motorway, [(560, 500), (700, 470), (860, 400)], level: 2, link: true)
        let down = bridge(.motorway, [(860, 400), (930, 360)], level: 0, link: true)
        return [main, link, down] + streets([350, 500])
    }()

    /// One deck over another.
    private static let stacked: [Way] = {
        let low = bridge(.primary, [(60, 500), (940, 500)]), high = bridge(.motorway, [(60, 503), (940, 503)], level: 2)
        return [low, high] + streets([250, 500, 750])
    }()

    /// Two carriageways over a creek and a river.
    private static let overWater: [Way] = {
        let east = bridge(.trunk, [(60, 700), (940, 700)], wet: rivers(700))
        let west = bridge(.trunk, [(940, 716), (60, 716)], wet: rivers(716).reversed())
        return [east, west] + streets([200, 400, 560, 800])
    }()

    /// Wide streets where piers would stand, and one running along under the
    /// deck.
    private static let wideStreets: [Way] = {
        let deck = bridge(.trunk, [(60, 340), (500, 340), (940, 420)]), under = bridge(.secondary, [(60, 341), (500, 341)], level: 0)
        return [deck, under] + streets([155, 231, 421, 700], kind: .primary) + streets([439], kind: .trunk)
    }()

    /// Over the track on the ground and under it on a viaduct
    /// (``track(on:)``).
    private static let overTrack: [Way] = {
        let deck = bridge(.primary, [(60, 520), (940, 480)]), street = bridge(.secondary, [(60, 300), (940, 300)], level: 0)
        return [deck, street] + streets([200, 450, 800])
    }()

    /// Points drawn twice, a road of one point, a road drawn twice, and a
    /// viaduct cut where a tile ends (its two parts count their piers each
    /// from its own first point: two of them stand 7 m apart).
    private static let oddRoads: [Way] = {
        let doubled = bridge(.trunk, [(100, 200), (100, 200), (400, 200), (400, 200), (800, 260)]), point = bridge(.trunk, [(300, 300)])
        let twice = bridge(.primary, [(100, 600), (900, 600)])
        let west = Way(level: 1, points: [(60, 800), (520, 800)], east: 500, laid: [(60, 800), (500, 800)])
        let east = Way(level: 1, points: [(485, 800), (940, 800)], west: 500, laid: [(500, 800), (940, 800)])
        return [doubled, point, twice, twice, west, east] + streets([170, 370, 570, 770])
    }()

    private static func map(_ ways: [Way]) -> Map3DBaseMap {
        func line(_ points: [(Double, Double)]) -> [Point] { points.map { Point(x: $0.0, z: $0.1) } }
        var map = Map3DBaseMap(roads: ways.map {
            Map3DBaseMap.Road(kind: $0.kind, isRamp: $0.link, points: line($0.points),
                              bounds: Map3DBaseMap.Bounds(minX: $0.west, minZ: 0, maxX: $0.east, maxZ: 1_024), bridgeLevel: $0.level)
        })
        map.bridges = []
        map.groundRoads = []
        for way in ways where way.points.count >= 2 {
            let laid = line(way.laid ?? way.points)
            if way.level > 0 {
                map.bridges.append(Map3DBaseMap.Bridge(kind: way.kind, level: way.level, points: laid, isRamp: way.link, wet: line(way.wet)))
            } else {
                map.groundRoads.append((way.kind, laid, way.link))
            }
        }
        return map
    }

    /// Track north to south: on the ground at x = 300, on a viaduct 12 m up
    /// at x = 620.
    private static func track(on builder: inout Map3DScene.Builder) -> Map3DTrackCover {
        var pieces: [Map3DTrackCover.Piece] = []
        for (x, over) in [(Float(300), Float(0.85)), (620, 12)] {
            for step in 0..<50 {
                let from = Float(100 + step * 16), to = from + 16
                let groundA = builder.drawnGround(x: x, z: from), groundB = builder.drawnGround(x: x, z: to)
                pieces.append(Map3DTrackCover.Piece(a: Map3DPoint(x, groundA + over, from), b: Map3DPoint(x, groundB + over, to), groundA: groundA, groundB: groundB,
                                                    opensBefore: step == 0, opensAfter: step == 49, isTunnel: false, isViaduct: over > 1))
            }
        }
        return Map3DTrackCover(pieces: pieces)
    }

    /// Nine networks on five grounds, on the ground and on their roads' beds:
    /// every chunk's vertices and every pier's foot.
    func testRoadBridgesAreAndroids() throws {
        var lines: [String] = []
        for (ground, height) in Self.grounds.enumerated() {
            for (number, ways) in Self.networks.enumerated() {
                for bedded in [0, 1] {
                    let map = Self.map(ways)
                    var builder = try scene(height)
                    if number == 7 { builder.trackCover = Self.track(on: &builder) }
                    if bedded == 1 { builder.state.roadBed = builder.roadBed(of: map) }
                    builder.state.roadBridges = builder.bridgeDecks(of: map, frame: nil)
                    builder.addRoadBridges(map.roads)
                    var feet = Words()
                    for foot in builder.state.elevated.roadBridgePiers { [foot.x, foot.y, foot.z].forEach { feet.add($0) } }
                    lines.append("N \(ground) \(number) \(bedded) \(builder.state.elevated.roadBridgePiers.count) \(String(feet.hash, radix: 16))")
                    for (key, mesh) in builder.meshes.sorted(by: { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }) {
                        var words = Words()
                        for v in mesh.vertices {
                            for number in [v.x, v.y, v.z, v.nx, v.ny, v.nz, v.u, v.v, v.layer] { words.add(number) }
                            words.add(v.color)
                        }
                        for index in mesh.indices { words.add(index) }
                        lines.append("M \(ground) \(number) \(bedded) \(key.column) \(key.row) \(mesh.vertices.count) \(mesh.indices.count) \(String(words.hash, radix: 16))")
                    }
                }
            }
        }
        check("scenes", lines, Self.scenes)
    }

    // MARK: G3: narrow water

    /// Bridges whose water a tile's edge cuts in two or three, goes round a
    /// bend, is 80 m and 90 m wide, aslant, and all of a ring of them.
    private static let creeks: [Way] = {
        func run(_ from: Double, _ to: Double, _ z: Double) -> [(Double, Double)] { stride(from: from, through: to, by: 10).map { ($0, z) } }
        var ways: [Way] = []
        func add(_ points: [(Double, Double)], wet: [(Double, Double)]) { ways.append(bridge(.trunk, points, wet: wet)) }
        // 60 m and 30 m of one river; 40 m and 30 m of one creek.
        add([(60, 300), (460, 300)], wet: run(410, 460, 300))
        add([(460, 300), (900, 300)], wet: run(460, 480, 300))
        add([(60, 400), (460, 400)], wet: run(430, 460, 400))
        add([(900, 400), (460, 400)], wet: run(460, 480, 400).reversed())
        // A short bridge all over water between two.
        add([(60, 500), (460, 500)], wet: run(440, 460, 500))
        add([(460, 500), (490, 500)], wet: run(460, 480, 500))
        add([(490, 500), (900, 500)], wet: run(490, 490, 500))
        // Round a bend.
        add([(100, 600), (300, 600), (300, 800)], wet: run(280, 300, 600) + [(300, 610), (300, 620)])
        // 80 m, 90 m, and one point.
        add([(400, 620), (940, 620)], wet: run(420, 490, 620) + run(600, 680, 620) + run(800, 800, 620))
        // Aslant, 3 to 4.
        add([(500, 700), (680, 940)], wet: [(524, 732), (530, 740), (536, 748), (542, 756), (548, 764)])
        // A ring of short ones, all wet.
        add([(800, 800), (820, 800)], wet: run(800, 820, 800))
        add([(820, 800), (810, 815)], wet: [(820, 800), (815, 808)])
        add([(810, 815), (800, 800)], wet: [(810, 815), (805, 807)])
        return ways
    }()

    func testNarrowWaterIsAndroids() throws {
        var lines: [String] = [], builder = try scene(Self.grounds[0])
        let bridges = builder.bridgeDecks(of: Self.map(Self.creeks), frame: nil)
        for (key, channels) in bridges.channels.sorted(by: { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }) {
            for channel in channels {
                lines.append("C \(key.column) \(key.row) \(channel.a.x.bitPattern) \(channel.a.z.bitPattern) \(channel.b.x.bitPattern) \(channel.b.z.bitPattern)")
            }
        }
        var dice = Dice(state: 3), over = 0
        for number in 0..<2_000 {
            // Near one of the points over water.
            let way = Self.creeks[dice.next(Self.creeks.count)], near = way.wet[dice.next(way.wet.count)]
            let x = Float(near.0) + Float(dice.next(161) - 80) / 4, z = Float(near.1) + Float(dice.next(161) - 80) / 4
            let within = [Float(0), 3, 3.8, 6.5][dice.next(4)]
            let isOver = bridges.isOverNarrowWater(x: x, z: z, within: within)
            if isOver { over += 1 }
            lines.append("W \(number) \(isOver ? 1 : 0)")
        }
        XCTAssertGreaterThan(over, 400)
        XCTAssertLessThan(over, 1_600)
        check("water", lines, Self.water)
    }

    // MARK: Locked with Android

    private static let standing = (lines: 2_287, hash: "1e293c91aa75a36f")
    private static let scenes = (lines: 308, hash: "be2f4b192466d12d")
    private static let water = (lines: 2_067, hash: "e631014e534ed784")
}
