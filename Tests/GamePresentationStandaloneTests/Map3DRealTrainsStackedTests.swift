@testable import GamePresentation
import XCTest

/// Decision 2418: where a line's two tracks lie one over the other, its
/// trains take the one drawn their way, across the joints of the ways each
/// is made of; elsewhere they run as they did. The Android port's
/// `Map3DStationsGroundTrainsEnginesTest` lays the same tracks and expects
/// the same ``golden`` lines, bit for bit.
final class Map3DRealTrainsStackedTests: XCTestCase {
    private typealias Sample = (point: Map3DPoint, shown: Bool, isTunnel: Bool)

    /// Tracks numbered from 1, each a line of points the way it is drawn.
    private static func laid(_ tracks: [[Map3DPoint]], system: String = "mrt", tunnel: Bool = false) -> Map3DRealTrains.Laid {
        var laid = Map3DRealTrains.Laid()
        for (index, track) in tracks.enumerated() {
            for (a, b) in zip(track, track.dropFirst()) {
                laid.add(.init(a: a, b: b, shown: !tunnel, track: index + 1, isTunnel: tunnel), system: system)
            }
        }
        return laid
    }

    /// The rails each way at every `xs` along the x axis, one after another.
    private static func walk(_ laid: Map3DRealTrains.Laid, _ xs: [Float], system: String = "mrt", way: Float = 1) -> [[Sample]?] {
        var previous: [Map3DPoint?] = [nil, nil]
        return xs.map { x in
            let lanes = laid.lanes(at: Map3DPoint(x, 0, 0), along: Map3DPoint(way, 0, 0), system: system, after: previous)
            previous = [lanes?[0].point, lanes?[1].point]
            return lanes
        }
    }

    /// The same, each on its own.
    private static func alone(_ laid: Map3DRealTrains.Laid, _ xs: [Float], system: String = "mrt", way: Float = 1) -> [[Sample]?] {
        xs.flatMap { walk(laid, [$0], system: system, way: way) }
    }

    private static let every8: [Float] = (0...25).map { Float($0) * 8 }

    /// The lower deck drawn along, 8 m up, two ways meeting at 96 m; the
    /// upper drawn back, 15 m up, two ways meeting at 100 m; 0.8 m apart.
    private static let decks = [
        [Map3DPoint(0, 8, -0.3), Map3DPoint(96, 8, -0.3)], [Map3DPoint(96, 8, -0.3), Map3DPoint(200, 8, -0.3)],
        [Map3DPoint(200, 15, 0.5), Map3DPoint(100, 15, 0.5)], [Map3DPoint(100, 15, 0.5), Map3DPoint(0, 15, 0.5)],
    ]
    /// The upper deck bends 7.8° over the lower one for 8 m.
    private static let bend = [
        [Map3DPoint(0, 8, 0), Map3DPoint(200, 8, 0)],
        [Map3DPoint(200, 15, 0.5), Map3DPoint(104, 15, 0.5), Map3DPoint(96, 15, -0.6), Map3DPoint(0, 15, -0.6)],
    ]
    /// A track 7 m over another, crossing it at 20°.
    private static let crossing = [
        [Map3DPoint(0, 8, 0.2), Map3DPoint(200, 8, 0.2)], [Map3DPoint(200, 15, -36.4), Map3DPoint(0, 15, 36.4)],
    ]

    func testEachWayKeepsToItsDeck() {
        for system in ["mrt", "tra_sched"] {
            let laid = Self.laid(Self.decks, system: system)
            for lanes in Self.walk(laid, Self.every8, system: system) {
                XCTAssertEqual(lanes?.map(\.point.y), [8, 15], system)
            }
            // The line drawn the other way: up its km is now back.
            for lanes in Self.walk(laid, Self.every8.reversed(), system: system, way: -1) {
                XCTAssertEqual(lanes?.map(\.point.y), [15, 8], system)
            }
        }
    }

    /// Round a joint the two nearest are the two ways of one deck.
    func testTheJointsOfTheWaysMissNoDeck() {
        let laid = Self.laid(Self.decks)
        for step in 0...80 {
            let x = 80 + Float(step) * 0.5
            XCTAssertEqual(Self.alone(laid, [x])[0]?.map(\.point.y), [8, 15], "\(x)")
        }
    }

    /// A bend in one deck does not end the stack its trains are in; met on
    /// its own it is not one.
    func testABendDoesNotEndTheStack() {
        let laid = Self.laid(Self.bend)
        XCTAssertTrue(Self.walk(laid, Self.every8.map { $0 + 4 }.filter { $0 < 200 }).allSatisfy { $0?.map(\.point.y) == [8, 15] })
        XCTAssertEqual(Self.alone(laid, [100])[0]?.map(\.point.y), [8, 8])
    }

    func testStackedTunnels() {
        let tunnels = [[Map3DPoint(0, -16, 0), Map3DPoint(200, -16, 0)], [Map3DPoint(200, -19.1, 1.3), Map3DPoint(0, -19.1, 1.3)]]
        for lanes in Self.walk(Self.laid(tunnels, tunnel: true), Self.every8) {
            XCTAssertEqual(lanes?.map(\.point.y), [-16, -19.1])
            XCTAssertEqual(lanes?.map(\.shown), [false, false])
            XCTAssertEqual(lanes?.map(\.isTunnel), [true, true])
        }
    }

    /// What is no stack runs as before: both ways on the nearest of tracks
    /// within 1.5 m, and side by side on their system's side.
    func testWhatIsNoStackIsAsItWas() {
        let lower = [Map3DPoint(0, 8, 0.2), Map3DPoint(200, 8, 0.2)]
        func over(_ rise: Float, across: Float = 0.8, from: Float = 200, to: Float = 0) -> [Map3DPoint] {
            [Map3DPoint(from, 8 + rise, across), Map3DPoint(to, 8 + rise, across)]
        }
        for (name, other) in [("drawn the same way", over(7, from: 0, to: 200)), ("3 m over", over(3)), ("level", over(0))] {
            for lanes in Self.walk(Self.laid([lower, other]), Self.every8) { XCTAssertEqual(lanes?.map(\.point.y), [8, 8], name) }
        }
        // One deck ends at 100 m: past it there is the other alone.
        let ended = Self.walk(Self.laid([lower, over(7, from: 200, to: 100)]), Self.every8.reversed(), way: 1)
        XCTAssertEqual(ended.map { $0?[1].point.y }, Self.every8.reversed().map { $0 >= 100 - 1.5 ? 15 : 8 })
        // Each deck's two ways meet at 100 m drawn opposite ways: opposite
        // only there, by the joint.
        let flipped = Self.laid([
            [Map3DPoint(100, 8, 0), Map3DPoint(0, 8, 0)], [Map3DPoint(100, 15, 0.6), Map3DPoint(0, 15, 0.6)],
            [Map3DPoint(100, 8, 0), Map3DPoint(200, 8, 0)], [Map3DPoint(100, 15, 0.6), Map3DPoint(200, 15, 0.6)],
        ])
        for lanes in Self.alone(flipped, [96, 99.5, 100, 100.5, 104]) { XCTAssertEqual(lanes?.map(\.point.y), [8, 8]) }
        // Crossing over at 20°: neither is the other's deck.
        for lanes in Self.alone(Self.laid(Self.crossing), [97, 100, 103]) {
            XCTAssertEqual(lanes?[0].point, lanes?[1].point)
        }
        // Nor where each way came to it on the other's height, a metre
        // apart: the two do not change places.
        let crossed = Self.laid(Self.crossing).lanes(at: Map3DPoint(100, 0, 0), along: Map3DPoint(1, 0, 0), system: "mrt",
                                                     after: [Map3DPoint(98, 15, 0.7), Map3DPoint(98, 8, 0.2)])
        XCTAssertEqual(crossed?[0].point, crossed?[1].point)
        // Side by side, at one height or two: right on a metro, left on
        // the Taiwan Railway, whichever way each is drawn.
        for rise: Float in [0, 7] {
            for reversed in [false, true] {
                let left = [Map3DPoint(0, 8, -2), Map3DPoint(200, 8, -2)], right = over(rise, across: 2)
                let tracks = [reversed ? left.reversed() : left, reversed ? right.reversed() : right]
                for (system, sides) in [("mrt", [Float(2), -2]), ("tra_sched", [-2, 2])] {
                    for lanes in Self.walk(Self.laid(tracks, system: system), Self.every8, system: system) {
                        XCTAssertEqual(lanes?.map(\.point.z), sides, "\(system) \(rise) \(reversed)")
                    }
                }
            }
        }
        // Single track; and none.
        XCTAssertEqual(Self.walk(Self.laid([lower]), [40])[0]?.map(\.point.y), [8, 8])
        XCTAssertNil(Self.walk(Self.laid([lower]), [600])[0])
        XCTAssertNil(Self.walk(Self.laid([]), [40])[0])
        XCTAssertNil(Self.laid([lower]).lanes(at: Map3DPoint(40, 0, 0), along: Map3DPoint(0, 0, 0), system: "mrt"))
    }

    /// The lines both platforms print of the same tracks.
    func testTheGoldenLines() {
        func hex(_ value: Float) -> String { String(value.bitPattern, radix: 16) }
        var lines: [String] = []
        func add(_ name: String, _ samples: [[Sample]?]) {
            for (index, lanes) in samples.enumerated() {
                let text = lanes.map { $0.map { "\(hex($0.point.x)),\(hex($0.point.y)),\(hex($0.point.z)):\($0.shown ? "T" : "F")\($0.isTunnel ? "T" : "F")" }.joined(separator: "|") }
                lines.append("\(name)|\(index)|\(text ?? "nil")")
            }
        }
        add("decks", Self.walk(Self.laid(Self.decks), [80, 88, 96, 104, 112]))
        add("back", Self.walk(Self.laid(Self.decks), [104, 96, 88], way: -1))
        add("joint", Self.alone(Self.laid(Self.decks), [95.5, 96, 96.5, 99.5, 100, 100.5]))
        add("bend", Self.walk(Self.laid(Self.bend), [92, 100, 108]))
        add("bendAlone", Self.alone(Self.laid(Self.bend), [100]))
        add("crossing", Self.walk(Self.laid(Self.crossing), [84, 92, 100, 108]))
        add("none", Self.walk(Self.laid(Self.decks), [600]))
        if lines != Self.golden { print(lines.map { "        \"\($0)\"," }.joined(separator: "\n")) }
        XCTAssertEqual(lines, Self.golden)
    }

    private static let golden: [String] = [
        "decks|0|42a00000,41000000,be99999a:TF|42a00000,41700000,3f000000:TF",
        "decks|1|42b00000,41000000,be99999a:TF|42b00000,41700000,3f000000:TF",
        "decks|2|42c00000,41000000,be99999a:TF|42c00000,41700000,3f000000:TF",
        "decks|3|42d00000,41000000,be99999a:TF|42d00000,41700000,3f000000:TF",
        "decks|4|42e00000,41000000,be99999a:TF|42e00000,41700000,3f000000:TF",
        "back|0|42d00000,41700000,3f000000:TF|42d00000,41000000,be99999a:TF",
        "back|1|42c00000,41700000,3f000000:TF|42c00000,41000000,be99999a:TF",
        "back|2|42b00000,41700000,3f000000:TF|42b00000,41000000,be99999a:TF",
        "joint|0|42bf0000,41000000,be99999a:TF|42bf0000,41700000,3f000000:TF",
        "joint|1|42c00000,41000000,be99999a:TF|42c00000,41700000,3f000000:TF",
        "joint|2|42c10000,41000000,be99999a:TF|42c10000,41700000,3f000000:TF",
        "joint|3|42c70000,41000000,be99999a:TF|42c70000,41700000,3f000000:TF",
        "joint|4|42c80000,41000000,be99999a:TF|42c80000,41700000,3f000000:TF",
        "joint|5|42c90000,41000000,be99999a:TF|42c90000,41700000,3f000000:TF",
        "bend|0|42b80000,41000000,0:TF|42b80000,41700000,bf19999a:TF",
        "bend|1|42c80000,41000000,0:TF|42c80374,41700000,bd48fff0:TF",
        "bend|2|42d80001,41000000,0:TF|42d80000,41700000,3f000000:TF",
        "bendAlone|0|42c80000,41000000,0:TF|42c80000,41000000,0:TF",
        "crossing|0|42abbe6b,41700000,40a49060:TF|42a80000,41000000,3e4ccccd:TF",
        "crossing|1|42b9df36,41700000,40249060:TF|42b80000,41000000,3e4ccccd:TF",
        "crossing|2|42c80000,41700000,0:TF|42c80000,41700000,0:TF",
        "crossing|3|42d80001,41000000,3e4ccccd:TF|42d620ca,41700000,c0249060:TF",
        "none|0|nil",
    ]
}
