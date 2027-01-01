@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2525: ``Map3DUndergroundStations`` passes over what is nowhere
/// near a box by its bounds, and walks a line by index. What it works out
/// is what it did before to the bit: held here against the rules as they
/// stood (``Old``), at the bounds' very edge and on lines drawn at random.
final class UndergroundStationsBoundsTests: XCTestCase {
    typealias Stations = Map3DUndergroundStations
    typealias Box = Stations.Box
    typealias Tunnel = Stations.Tunnel

    private static let bore = Map3DScene.Builder.boreHalfWidth

    /// A straight box 200 m along +x (its right towards +z), its sides 8 m
    /// either side, its rails at `y`.
    private func box(y: Float = -15, z: Float = 0, x: Float = 0) -> Box {
        Box(station: StationID(rawValue: 1), path: [Map3DPoint(x, y, z), Map3DPoint(x + 100, y, z), Map3DPoint(x + 200, y, z)],
            left: -8, right: 8, platforms: [0])
    }

    private func tunnel(_ ax: Float, _ ay: Float, _ az: Float, _ bx: Float, _ by: Float, _ bz: Float) -> Tunnel {
        Tunnel(from: Map3DPoint(ax, ay, az), to: Map3DPoint(bx, by, bz))
    }

    private func stacking(_ box: Box, _ tunnels: [Tunnel]) -> Stations.Stacking {
        let found = Stations.stacking(of: 0, among: [box], tunnels: tunnels)
        XCTAssertEqual(found, Old.stacking(of: 0, among: [box], tunnels: tunnels))
        return found
    }

    private func openings(_ box: Box, _ tunnels: [Tunnel]) -> (start: [Float], end: [Float]) {
        let found = Stations.openings(of: box, tunnels: tunnels), old = Old.openings(of: box, tunnels: tunnels)
        XCTAssertEqual(found.start.map(\.bitPattern), old.start.map(\.bitPattern))
        XCTAssertEqual(found.end.map(\.bitPattern), old.end.map(\.bitPattern))
        return found
    }

    // MARK: Pieces of track

    /// A long piece with both its ends far outside a box and its middle
    /// through it counts, across the box, along it and corner to corner.
    func testALongPieceWithBothEndsOutsideStillCounts() {
        let below = Stations.Stacking(above: false, below: true)
        XCTAssertEqual(stacking(box(), [tunnel(100, -20, -900, 100, -20, 900)]), below, "across it")
        XCTAssertEqual(stacking(box(), [tunnel(-700, -20, 0, 900, -20, 0)]), below, "along it")
        XCTAssertEqual(stacking(box(), [tunnel(-400, -20, -500, 600, -20, 500)]), below, "corner to corner")
        XCTAssertEqual(stacking(box(), [tunnel(-400, -10, -500, 600, -10, 500)]), Stations.Stacking(above: true, below: false))
        // Its bounds meet the box's, the piece itself does not.
        XCTAssertEqual(stacking(box(), [tunnel(-200, -20, -100, 50, -20, 150)]), Stations.Stacking())

        // Let through both head walls, its ends 50 m past them.
        let through = openings(box(), [tunnel(-50, -15, 3, 250, -15, 3)])
        XCTAssertEqual(through.start, [3])
        XCTAssertEqual(through.end, [3])
        // Aslant: 40 m to one side before it, 40 m to the other after.
        let aslant = openings(box(), [tunnel(-50, -15, -40, 50, -15, 40)])
        XCTAssertEqual(aslant.start.count, 1)
        XCTAssertEqual(try XCTUnwrap(aslant.start.first), 0, accuracy: 0.001)
        // An end more than 60 m past the box's: none, as before.
        XCTAssertTrue(openings(box(), [tunnel(-61, -15, 3, 50, -15, 3)]).start.isEmpty)
        XCTAssertEqual(openings(box(), [tunnel(-60, -15, 3, 50, -15, 3)]).start, [3])
    }

    /// At the very edge of what a box reaches to, the last `Float` in
    /// counts and the next out does not.
    func testTheEdgeItselfCounts() {
        let edge = 8 + Self.bore, out = edge.nextUp
        for side: Float in [1, -1] {
            XCTAssertTrue(stacking(box(), [tunnel(50, -20, side * edge, 60, -20, side * edge)]).below)
            XCTAssertFalse(stacking(box(), [tunnel(50, -20, side * out, 60, -20, side * out)]).below)
        }
        XCTAssertTrue(stacking(box(), [tunnel(-Self.bore, -20, 0, -Self.bore, -20, 1)]).below, "a bore's half width before its start")
        XCTAssertFalse(stacking(box(), [tunnel(-Self.bore.nextUp, -20, 0, -Self.bore.nextUp, -20, 1)]).below)

        for margin: Float in [0, Self.bore, 40] {
            for (point, inside) in [
                (Map3DPoint(100, 0, 8 + margin), true), (Map3DPoint(100, 0, (8 + margin).nextUp), false),
                (Map3DPoint(100, 0, -8 - margin), true), (Map3DPoint(100, 0, (-8 - margin).nextDown), false),
                (Map3DPoint(-margin, 0, 8 + margin), true), (Map3DPoint(200 + margin, 0, -8 - margin), true),
                (Map3DPoint(-margin - 0.01, 0, 0), false), (Map3DPoint(200.01 + margin, 0, 0), false),
            ] {
                XCTAssertEqual(Stations.footprint(of: box(), contains: point, margin: margin), inside, "\(point), \(margin)")
                XCTAssertEqual(Old.footprint(of: box(), contains: point, margin: margin), inside, "\(point), \(margin)")
            }
        }

        // The bounds: touching is no miss, the next `Float` out is.
        let bounds = box().bounds
        XCTAssertFalse(bounds.misses(Map3DPoint(210, 0, 10), by: 10))
        XCTAssertTrue(bounds.misses(Map3DPoint(Float(210).nextUp, 0, 0), by: 10))
        XCTAssertTrue(bounds.misses(Map3DPoint(0, 0, Float(-10).nextDown), by: 10))
        XCTAssertFalse(bounds.misses(Stations.Bounds(from: Map3DPoint(500, 0, 10), to: Map3DPoint(-500, 0, 10)), by: 10))
        XCTAssertTrue(bounds.misses(Stations.Bounds(from: Map3DPoint(500, 0, 10.001), to: Map3DPoint(-500, 0, 10.001)), by: 10))
    }

    /// Nothing, a single point, and a piece with no length.
    func testNothingAndSinglePoints() {
        XCTAssertNil(Stations.locate(.zero, along: []))
        XCTAssertNil(Stations.locate(.zero, along: [.zero]))
        XCTAssertNil(Stations.locate(.zero, along: [.zero, .zero, .zero]))
        XCTAssertEqual(Stations.length([]), 0)
        XCTAssertEqual(Stations.length([.zero]), 0)
        XCTAssertEqual(stacking(box(), []), Stations.Stacking())
        XCTAssertTrue(openings(box(), []).start.isEmpty)
        XCTAssertTrue(stacking(box(), [tunnel(50, -20, 0, 50, -20, 0)]).below)
        XCTAssertTrue(openings(box(), [tunnel(0, -15, 0, 0, -15, 0)]).start.isEmpty)
        XCTAssertTrue(Stations.Bounds([]).misses(.zero, by: 1_000), "nothing is nowhere")
        XCTAssertFalse(Stations.Bounds.runsOneWay([]))
        XCTAssertFalse(Stations.Bounds.runsOneWay([.zero]))
        // A place that is none is left to the full rule.
        XCTAssertFalse(box().bounds.misses(Map3DPoint(.nan, 0, .nan), by: 10))
        XCTAssertFalse(Stations.footprint(of: box(), contains: Map3DPoint(.nan, 0, .nan), margin: 0))
    }

    // MARK: Stations over each other

    /// Three levels 5 m apart crossing at one place, a station beside
    /// them and one far off at the same heights: each stacked with those
    /// it crosses within ``Map3DScene/Builder/closeStack``, and no other.
    func testLevelsOverEachOther() {
        func across(y: Float) -> Box {
            Box(station: StationID(rawValue: 2), path: [Map3DPoint(100, y, -90), Map3DPoint(100, y, 90)], left: -5, right: 5, platforms: [0])
        }
        let boxes = [box(y: -10), across(y: -15), box(y: -20), box(y: -15, z: 16.01), box(y: -15, x: 90_000)]
        let stacked = boxes.indices.map { Stations.stacking(of: $0, among: boxes, tunnels: []) }
        XCTAssertEqual(stacked, boxes.indices.map { Old.stacking(of: $0, among: boxes, tunnels: []) })
        XCTAssertEqual(stacked[0], Stations.Stacking(above: false, below: true))
        XCTAssertEqual(stacked[1], Stations.Stacking(above: true, below: true))
        XCTAssertEqual(stacked[2], Stations.Stacking(above: true, below: false))
        XCTAssertEqual(stacked[3], Stations.Stacking(), "16 m beside them, their walls apart")
        XCTAssertEqual(stacked[4], Stations.Stacking())
        // Side against side, they share the wall's line.
        let touching = [box(y: -10), box(y: -15, z: 16)]
        XCTAssertEqual(Stations.stacking(of: 0, among: touching, tunnels: []), Stations.Stacking(above: false, below: true))
    }

    // MARK: Paths that bend

    /// Out from a sharp corner, a place far off is still no way across
    /// (``Map3DUndergroundStations/locate(_:along:beyond:)`` measures
    /// across the nearest piece): such a path's box leaves nothing out.
    func testASharpBendLeavesNothingOut() {
        let bent = Box(station: StationID(rawValue: 1), path: [Map3DPoint(0, -15, 0), Map3DPoint(100, -15, 0), Map3DPoint(60, -15, 90)],
                       left: -8, right: 8, platforms: [0])
        XCTAssertFalse(bent.runsOneWay)
        XCTAssertEqual(bent.reach(past: 0), .infinity)
        let far = Map3DPoint(600, -20, 5)
        XCTAssertTrue(Old.footprint(of: bent, contains: far, margin: 0))
        XCTAssertTrue(Stations.footprint(of: bent, contains: far, margin: 0))
        // Gentle bends, a whole quarter turn of them, are told apart.
        let curve = (0...9).map { Map3DPoint(200 * Float.sine(Float($0) / 9), -15, 200 * (1 - Float.sine(1 - Float($0) / 9))) }
        XCTAssertTrue(Stations.Bounds.runsOneWay(curve))
    }

    // MARK: Points that come twice

    /// A line whose first or last point comes twice (two places closer
    /// than a `Float` can tell apart far from the scene's middle) is the
    /// line without the second: before, every point straight behind it,
    /// however far, was at its very end, inside its station's box.
    func testAPointThatComesTwiceIsOne() throws {
        let line = [Map3DPoint(0, 0, 0), Map3DPoint(50, 0, 0), Map3DPoint(100, 0, 10)]
        let twice = [line[0], line[0], line[1], line[1], line[2], line[2], line[2]]
        for point in [Map3DPoint(-1_000, 0, 2), Map3DPoint(1_000, 0, 200), Map3DPoint(30, 0, -4), Map3DPoint(-3, 0, 0), Map3DPoint(102, 0, 11)] {
            for beyond: Float in [0, 4, 5_000] {
                let one = Stations.locate(point, along: line, beyond: beyond), other = Stations.locate(point, along: twice, beyond: beyond)
                XCTAssertEqual(one?.along, other?.along, "\(point)")
                XCTAssertEqual(one?.across, other?.across, "\(point)")
            }
        }
        XCTAssertNil(Stations.locate(Map3DPoint(-1_000, 0, 2), along: twice))
        XCTAssertNotNil(Old.locate(Map3DPoint(-1_000, 0, 2), along: twice), "the fault")
        // Run on the way it goes, not north.
        let longer = Stations.extend(line, before: 4, after: 4), same = Stations.extend(twice, before: 4, after: 4)
        XCTAssertEqual(same.first, longer.first)
        XCTAssertEqual(same.last, longer.last)
        XCTAssertEqual(same.first, Map3DPoint(-4, 0, 0))
    }

    // MARK: Against the rules as they stood

    /// 400 boxes on lines at random, straight, bending and doubling back,
    /// near the scene's middle and 300 km from it, each with pieces of
    /// track short and long round it and among other boxes: the same
    /// openings, stacking, places and footprints to the bit.
    func testRandomBoxesAreTheSameToTheBit() {
        var random = Random(seed: 2525)
        var opened = 0, stacked = 0, passedOver = 0, sharp = 0, places = 0
        for round in 0..<400 {
            let far: Float = round % 4 == 0 ? 300_000 : 500
            let middle = Map3DPoint(random.next(-far, far), random.next(-30, -10), random.next(-far, far))
            let bend: Float = [0, 0.1, 0.7, 2.5][round % 4 == 0 ? round / 4 % 3 : round % 4]
            let boxes = (0..<4).map { number -> Box in
                let away = Map3DPoint(random.next(-300, 300), random.next(-9, 9), random.next(-300, 300))
                return randomBox(&random, from: number == 0 ? middle : middle + away, bend: bend)
            }
            var tunnels: [Tunnel] = []
            for number in 0..<30 {
                let near = boxes[0].path[number % boxes[0].path.count]
                let spread: Float = number % 3 == 0 ? 2_000 : 60, long: Float = number % 5 == 0 ? 1_500 : 40
                let a = near + Map3DPoint(random.next(-spread, spread), random.next(-9, 9), random.next(-spread, spread))
                tunnels.append(Tunnel(from: a, to: a + Map3DPoint(random.next(-long, long), random.next(-2, 2), random.next(-long, long))))
            }
            // And some along it through either end, near its level.
            for number in 0..<8 {
                let path = boxes[0].path, starts = number % 2 == 0
                let end = starts ? path[0] : path[path.count - 1], next = starts ? path[1] : path[path.count - 2]
                let along = (next - end).normalized ?? Map3DPoint(1, 0, 0), side = Map3DPoint(-along.z, 0, along.x)
                let from = end + side * random.next(-25, 25) - along * random.next(1, 70), to = end + side * random.next(-25, 25) + along * random.next(1, 40)
                let height = Map3DPoint(0, random.next(-4, 4), 0)
                tunnels.append(Tunnel(from: from + height, to: to + height))
            }
            let box = boxes[0]
            if !box.runsOneWay { sharp += 1 }
            passedOver += tunnels.filter { box.bounds.misses($0.bounds, by: box.reach(past: Stations.openingReach) + 80) }.count
            let new = Stations.openings(of: box, tunnels: tunnels), old = Old.openings(of: box, tunnels: tunnels)
            XCTAssertEqual(new.start.map(\.bitPattern), old.start.map(\.bitPattern), "\(round)")
            XCTAssertEqual(new.end.map(\.bitPattern), old.end.map(\.bitPattern), "\(round)")
            opened += old.start.count + old.end.count
            for some in [[], tunnels] {
                let was = Old.stacking(of: 0, among: boxes, tunnels: some)
                XCTAssertEqual(Stations.stacking(of: 0, among: boxes, tunnels: some), was, "\(round)")
                if was != Stations.Stacking() { stacked += 1 }
            }
            XCTAssertEqual(Stations.length(box.path).bitPattern, Old.length(box.path).bitPattern)
            for tunnel in tunnels {
                for beyond: Float in [0, 60] {
                    let place = Stations.locate(tunnel.a, along: box.path, beyond: beyond), was = Old.locate(tunnel.a, along: box.path, beyond: beyond)
                    XCTAssertEqual(place?.along.bitPattern, was?.along.bitPattern)
                    XCTAssertEqual(place?.across.bitPattern, was?.across.bitPattern)
                    let within = Old.footprint(of: box, contains: tunnel.a, margin: beyond)
                    XCTAssertEqual(Stations.footprint(of: box, contains: tunnel.a, margin: beyond), within)
                    if within { places += 1 }
                }
            }
        }
        // It tried what it is for.
        XCTAssertGreaterThan(opened, 300)
        XCTAssertGreaterThan(stacked, 100)
        XCTAssertGreaterThan(passedOver, 1_000)
        XCTAssertGreaterThan(sharp, 20)
        XCTAssertGreaterThan(places, 1_000)
    }

    /// The bores cut away along a real island station's box, by lines at
    /// random through it, past it and far from it: the same pieces.
    func testBoresAreCutTheSameToTheBit() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 81_920, height: 32_768),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        for y: Int64 in [16_384, 17_024] {
            let from = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: y, z: -960))
            let to = try world.buildTrackNode(at: WorldCoordinate(x: 61_440, y: y, z: -960))
            try world.buildTrackEdge(from: from, to: to, structure: .tunnel)
        }
        let station = try world.buildStation(named: "Deep", at: PlanPoint(x: 40_000, y: 16_700))
        try world.addTrackPlatform(station.id, on: .edge(1), from: 360 * 64, to: 580 * 64)
        try world.addTrackPlatform(station.id, on: .edge(2), from: 360 * 64, to: 580 * 64)
        let scene = Map3DScene(world: world)
        let stations = Stations(world.railwaySnapshot(), point: scene.point, cover: scene.trackCover)
        let box = try XCTUnwrap(stations.boxes.first), middle = box.path[box.path.count / 2]
        XCTAssertEqual(box.openings.start.count, 2)
        var random = Random(seed: 860), cut = 0
        for round in 0..<150 {
            let spread: Float = round % 5 == 0 ? 3_000 : 200
            var point = middle + Map3DPoint(random.next(-spread, spread), random.next(-4, 4), random.next(-spread, spread) / 5)
            var line = [point]
            for _ in 0..<(1 + round % 5) {
                point = point + Map3DPoint(random.next(-200, 200), random.next(-1, 1), random.next(-40, 40))
                line.append(point)
            }
            let pieces = stations.outside(line)
            XCTAssertEqual(pieces, Old.outside(line, boxes: stations.boxes), "\(round)")
            if pieces != [line] { cut += 1 }
        }
        XCTAssertGreaterThan(cut, 30)
        XCTAssertLessThan(cut, 140)
    }

    // MARK: At random

    private struct Random {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next(_ from: Float, _ to: Float) -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return from + (to - from) * Float(state >> 40) / Float(1 << 24)
        }
    }

    /// A box along a line of up to 12 pieces, each turning up to `bend`
    /// radians (as near as the sine's first terms) from the one before.
    private func randomBox(_ random: inout Random, from start: Map3DPoint, bend: Float) -> Box {
        var way = Map3DPoint(random.next(-1, 1), 0, random.next(-1, 1)).normalized ?? Map3DPoint(1, 0, 0)
        var path = [start]
        for _ in 0..<Int(random.next(1, 12)) {
            path.append(path[path.count - 1] + way * random.next(5, 40))
            let side = Map3DPoint(-way.z, 0, way.x)
            way = (way + side * random.next(-bend, bend)).normalized ?? way
            if bend > 2, random.next(0, 1) < 0.2 { way = way * -1 }
        }
        path.append(path[path.count - 1] + way * 20)
        return Box(station: StationID(rawValue: 1), path: path, left: random.next(-20, -3), right: random.next(3, 20), platforms: [0])
    }

    // MARK: The rules as they stood

    /// ``Map3DUndergroundStations``'s rules before decision 2525, word for
    /// word but for a list of tunnel pieces in place of the track cover.
    private enum Old {
        static func length(_ line: [Map3DPoint]) -> Float {
            zip(line, line.dropFirst()).reduce(0) { $0 + Map3DPoint($1.1.x - $1.0.x, 0, $1.1.z - $1.0.z).length }
        }

        static func locate(_ point: Map3DPoint, along line: [Map3DPoint], beyond: Float = 0) -> (along: Float, across: Float)? {
            var best: (along: Float, across: Float, distance: Float)?
            var travelled: Float = 0
            for (number, (a, b)) in zip(line, line.dropFirst()).enumerated() {
                let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), length = ab.length
                guard length > 0 else { continue }
                let way = ab * (1 / length), right = Map3DPoint(-way.z, 0, way.x)
                let ap = Map3DPoint(point.x - a.x, 0, point.z - a.z)
                var t = ap.dot(way)
                if number > 0 { t = max(t, 0) }
                if number < line.count - 2 { t = min(t, length) }
                let foot = a + way * t
                let distance = Map3DPoint(point.x - foot.x, 0, point.z - foot.z).length
                if best == nil || distance < best!.distance { best = (travelled + t, ap.dot(right), distance) }
                travelled += length
            }
            guard let best, best.along >= -beyond, best.along <= travelled + beyond else { return nil }
            return (best.along, best.across)
        }

        static func openings(of box: Box, tunnels: [Tunnel]) -> (start: [Float], end: [Float]) {
            let total = length(box.path), level = box.path[box.path.count / 2].y, sameLevel = Stations.sameLevel
            var start: [Float] = [], end: [Float] = []
            for piece in tunnels where abs(piece.a.y - level) <= sameLevel && abs(piece.b.y - level) <= sameLevel {
                guard let a = locate(piece.a, along: box.path, beyond: 60), let b = locate(piece.b, along: box.path, beyond: 60) else { continue }
                for (plane, list) in [(Float(0), 0), (total, 1)] where (a.along - plane) * (b.along - plane) <= 0 && a.along != b.along {
                    let share = (plane - a.along) / (b.along - a.along)
                    let across = a.across + (b.across - a.across) * share
                    guard across > box.left, across < box.right else { continue }
                    if list == 0 { start.append(across) } else { end.append(across) }
                }
            }
            func merged(_ list: [Float]) -> [Float] {
                list.sorted().reduce(into: [Float]()) { kept, across in
                    if let previous = kept.last, across - previous < 0.5 { return }
                    kept.append(across)
                }
            }
            return (merged(start), merged(end))
        }

        static func footprint(of box: Box, contains point: Map3DPoint, margin: Float) -> Bool {
            guard let at = locate(point, along: box.path, beyond: margin) else { return false }
            return at.across >= box.left - margin && at.across <= box.right + margin
        }

        static func stacking(of index: Int, among boxes: [Box], tunnels: [Tunnel]) -> Stations.Stacking {
            let box = boxes[index], level = box.path[box.path.count / 2].y
            let margin = Map3DScene.Builder.boreHalfWidth
            let pad = max(-box.left, box.right) + margin
            let xs = box.path.map(\.x), zs = box.path.map(\.z)
            let minX = xs.min()! - pad, maxX = xs.max()! + pad, minZ = zs.min()! - pad, maxZ = zs.max()! + pad
            var stacking = Stations.Stacking()
            func note(_ rise: Float) {
                guard Map3DScene.Builder.isStacked(rise: rise) else { return }
                if rise > 0 { stacking.above = true } else { stacking.below = true }
            }
            for piece in tunnels {
                guard max(piece.a.x, piece.b.x) >= minX, min(piece.a.x, piece.b.x) <= maxX,
                      max(piece.a.z, piece.b.z) >= minZ, min(piece.a.z, piece.b.z) <= maxZ,
                      Map3DScene.Builder.isStacked(rise: piece.a.y - level) || Map3DScene.Builder.isStacked(rise: piece.b.y - level) else { continue }
                let steps = max(1, Int((Map3DPoint(piece.b.x - piece.a.x, 0, piece.b.z - piece.a.z).length / 2).rounded(.up)))
                for step in 0...steps {
                    let point = piece.a + (piece.b - piece.a) * (Float(step) / Float(steps))
                    if footprint(of: box, contains: point, margin: margin) { note(point.y - level) }
                }
            }
            let own = Stations.floorPoints(of: box)
            for (number, other) in boxes.enumerated() where number != index {
                let rise = other.path[other.path.count / 2].y - level
                guard Map3DScene.Builder.isStacked(rise: rise) else { continue }
                if own.contains(where: { footprint(of: other, contains: $0, margin: 0) })
                    || Stations.floorPoints(of: other).contains(where: { footprint(of: box, contains: $0, margin: 0) }) {
                    note(rise)
                }
            }
            return stacking
        }

        static func outside(_ original: [Map3DPoint], boxes: [Box]) -> [[Map3DPoint]] {
            guard !boxes.isEmpty, original.count > 1 else { return [original] }
            let near = boxes.filter { box in
                let level = box.path[box.path.count / 2].y
                return original.contains { abs($0.y - level) <= Stations.sameLevel }
            }
            guard !near.isEmpty else { return [original] }
            func inside(_ point: Map3DPoint) -> Bool {
                near.contains { box in
                    guard abs(point.y - box.path[box.path.count / 2].y) <= Stations.sameLevel,
                          let at = locate(point, along: box.path) else { return false }
                    return at.across > box.left && at.across < box.right
                }
            }
            func nearBox(_ a: Map3DPoint, _ b: Map3DPoint) -> Bool {
                near.contains { box in
                    let pad = max(-box.left, box.right) + Stations.endRoom
                    let xs = box.path.map(\.x), zs = box.path.map(\.z)
                    return max(a.x, b.x) >= xs.min()! - pad && min(a.x, b.x) <= xs.max()! + pad
                        && max(a.z, b.z) >= zs.min()! - pad && min(a.z, b.z) <= zs.max()! + pad
                }
            }
            var line = [original[0]]
            for (a, b) in zip(original, original.dropFirst()) {
                let steps = nearBox(a, b) ? max(1, Int((Map3DPoint(b.x - a.x, 0, b.z - a.z).length / 2).rounded(.up))) : 1
                for step in 1...steps { line.append(step == steps ? b : a + (b - a) * (Float(step) / Float(steps))) }
            }
            var pieces: [[Map3DPoint]] = [], current: [Map3DPoint] = []
            var wasInside = inside(line[0])
            if !wasInside { current.append(line[0]) }
            for index in 1..<line.count {
                let a = line[index - 1], b = line[index], isInside = inside(b)
                if isInside != wasInside {
                    var low: Float = 0, high: Float = 1
                    for _ in 0..<12 {
                        let middle = (low + high) / 2
                        if inside(a + (b - a) * middle) == wasInside { low = middle } else { high = middle }
                    }
                    let cross = a + (b - a) * (wasInside ? high : low)
                    if wasInside {
                        current = [cross]
                    } else {
                        current.append(cross)
                        if current.count > 1 { pieces.append(current) }
                        current = []
                    }
                }
                if !isInside { current.append(b) }
                wasInside = isInside
            }
            if current.count > 1 { pieces.append(current) }
            if pieces.count == 1, !line.contains(where: inside) { return [original] }
            return pieces
        }
    }
}

private extension Float {
    /// The sine of `share` of a quarter turn, near enough for a curve.
    static func sine(_ share: Float) -> Float { share * (1.5708 - share * share * (0.6460 - 0.0797 * share * share)) }
}
