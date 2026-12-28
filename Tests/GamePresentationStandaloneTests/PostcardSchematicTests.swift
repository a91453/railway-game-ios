import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2350: the postcard's network as an official route map, every
/// stroke level, upright or at 45°. Android's `PostcardSchematicEngineTest.kt`
/// holds the same seven networks and the same golden table, so the two
/// platforms draw the same picture.
final class PostcardSchematicTests: XCTestCase {
    private typealias Input = PostcardSchematicInput

    private struct Network {
        let name: String
        let input: Input
        let size: ScreenSize
        let golden: [[Double]]
        let schematic: PostcardSchematic
        let milliseconds: Double
    }

    /// Each network drawn once for all the tests.
    private static let networks: [Network] = PostcardSchematicFixtures.all.map { name, text, golden in
        let (input, size) = read(text)
        let start = Date()
        let schematic = PostcardSchematic(input: input, size: size)
        return Network(
            name: name, input: input, size: size,
            golden: golden.filter { !$0.isWhitespace }.split(separator: ";", omittingEmptySubsequences: false).map { part in
                part.split(separator: ",").map { Double(Int($0)!) / 100_000 }
            },
            schematic: schematic, milliseconds: Date().timeIntervalSince(start) * 1_000
        )
    }

    /// "map's width and height", "ID,name,east,south" (a D before a depot's)
    /// and "L ID|code|colour|ring|stops", with spaces between.
    private static func read(_ text: String) -> (Input, ScreenSize) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var stations: [Input.Station] = [], lines: [Input.Line] = []
        for word in words.dropFirst(2) {
            if word.hasPrefix("L") {
                let part = word.dropFirst().split(separator: "|").map(String.init)
                lines.append(Input.Line(
                    id: Int(part[0])!, code: part[1], rgb: Int(part[2], radix: 16)!, isRing: part[3] == "1", stops: part[4].split(separator: ",").map { Int($0)! }
                ))
            } else {
                let isDepot = word.hasPrefix("D")
                let part = word.dropFirst(isDepot ? 1 : 0).split(separator: ",").map(String.init)
                stations.append(Input.Station(id: Int(part[0])!, name: part[1], x: Double(part[2])!, y: Double(part[3])!, isDepot: isDepot))
            }
        }
        return (Input(stations: stations, lines: lines), ScreenSize(width: Double(words[0])!, height: Double(words[1])!))
    }

    /// Every coordinate drawn: strokes, dots, badges and names.
    private static func numbers(_ drawn: PostcardSchematic) -> [[Double]] {
        [
            drawn.strokes.flatMap { stroke in stroke.points.flatMap { [$0.x, $0.y] } + stroke.cornerRadii },
            drawn.dots.flatMap { [$0.center.x, $0.center.y, $0.from.x - $0.center.x, $0.from.y - $0.center.y] },
            drawn.badges.flatMap { [$0.frame.x, $0.frame.y, $0.frame.width, $0.frame.height] },
            drawn.labels.flatMap { label in
                [label.frame.x, label.frame.y, label.frame.width, label.frame.height, Double(label.angle)] + (label.leader ?? []).flatMap { [$0.x, $0.y] }
            },
        ]
    }

    // MARK: - The seven networks

    func testEveryCoordinateIsTheOneAndroidDraws() {
        for network in Self.networks {
            let numbers = Self.numbers(network.schematic)
            XCTAssertEqual(numbers.map(\.count), network.golden.map(\.count), network.name)
            var worst = 0.0
            for (part, expected) in zip(numbers, network.golden) {
                for (number, golden) in zip(part, expected) { worst = max(worst, abs(number - golden)) }
            }
            XCTAssertLessThan(worst, 1e-4, network.name)
            print("Schematic \(network.name): \(network.schematic.dots.count) stations, \(String(format: "%.1f", network.milliseconds)) ms, off the table by \(worst)")
        }
    }

    func testNoRuleIsBroken() {
        for network in Self.networks {
            XCTAssertEqual(network.schematic.violations, 0, network.name)
            check(network.schematic, network.size, network.name)
        }
    }

    /// Names, names of ends and interchanges, and how many of those there are.
    func testHowManyStationsAreNamed() {
        let expected: [String: [Int]] = [
            "three": [3, 2, 2], "highSpeed": [12, 2, 2], "taipei": [45, 30, 32], "kansai": [23, 3, 3],
            "hongKong": [29, 17, 17], "composite": [30, 8, 8], "stress": [40, 39, 52],
        ]
        for network in Self.networks {
            let named = Set(network.schematic.labels.map(\.station))
            let hubs = Set(network.schematic.dots.filter(\.isInterchange).map(\.station)).union(network.schematic.badges.map(\.station))
            XCTAssertEqual([named.count, named.intersection(hubs).count, hubs.count], expected[network.name], network.name)
            for label in network.schematic.labels {
                guard let leader = label.leader else { continue }
                XCTAssertTrue(hubs.contains(label.station), "\(network.name): only an end or an interchange has a leader")
                XCTAssertLessThanOrEqual(Self.distance(leader[0], leader[1]), PostcardSchematic.leaderLimit + 1e-6)
            }
        }
    }

    func testTheOrderOfTheInputChangesNothing() {
        for network in Self.networks {
            let turned = Input(
                stations: network.input.stations.reversed(),
                lines: network.input.lines.reversed().map {
                    Input.Line(id: $0.id, code: $0.code, rgb: $0.rgb, isRing: $0.isRing, stops: $0.stops.reversed())
                }
            )
            XCTAssertEqual(PostcardSchematic(input: turned, size: network.size), network.schematic, network.name)
            if network.name != "stress" {
                XCTAssertEqual(PostcardSchematic(input: network.input, size: network.size), network.schematic, "\(network.name) again")
            }
        }
    }

    func testTheShapeFollowsTheNetwork() {
        let shapes = Dictionary(uniqueKeysWithValues: Self.networks.map { ($0.name, $0.schematic.aspectShape) })
        XCTAssertEqual(shapes["highSpeed"], .tall)
        XCTAssertEqual(shapes["taipei"], .wide)
        XCTAssertEqual(shapes["hongKong"], .wide)
    }

    /// Decision 2353: the card each stands on is the one its golden table was
    /// drawn for, where that is the wide one.
    func testASquarishNetworkStandsOnTheWideCard() throws {
        for name in ["taipei", "hongKong"] {
            let network = try XCTUnwrap(Self.networks.first { $0.name == name })
            let poster = PostcardSchematicPoster(input: network.input, hasLegend: true)
            XCTAssertEqual(poster.shape, .wide, name)
            XCTAssertEqual(poster.drawing, network.schematic, name)
        }
        let highSpeed = try XCTUnwrap(Self.networks.first { $0.name == "highSpeed" })
        XCTAssertEqual(PostcardSchematicPoster(input: highSpeed.input, hasLegend: true).drawing, highSpeed.schematic)
    }

    func testLinesSideBySideKeepTheirDistanceAndTheirSides() throws {
        let taipei = try XCTUnwrap(Self.networks.first { $0.name == "taipei" }).schematic
        // The two orange lines share seven stations' track: wherever they run
        // side by side they are one spacing apart, and they cross only within
        // the capsule of the station where they part.
        let a = Self.sides(try XCTUnwrap(taipei.strokes.first { $0.line == 6 })), b = Self.sides(try XCTUnwrap(taipei.strokes.first { $0.line == 7 }))
        // Daqiaotou, where they part for good.
        let parting = try XCTUnwrap(taipei.dots.first { dot in taipei.labels.contains { $0.station == dot.station && $0.name == "大橋頭" } }).center
        var together = 0
        for (from, to) in a {
            for (other, end) in b {
                let cross = abs((to.x - from.x) * (end.y - other.y) - (to.y - from.y) * (end.x - other.x))
                let apart = Self.distance(from, toLeg: other, end)
                if cross < 1e-6, apart < 5 {
                    XCTAssertEqual(apart, PostcardSchematic.lineSpacing, accuracy: 0.8)
                    together += 1
                }
                if Self.gap([from, to], [other, end]) == 0 {
                    XCTAssertLessThan(max(Self.distance(parting, toLeg: from, to), Self.distance(parting, toLeg: other, end)), 5, "the two lines cross")
                }
            }
        }
        XCTAssertGreaterThan(together, 2)
    }

    // MARK: - Which way is up

    func testNorthIsUpAndEastIsRight() throws {
        // The game's y runs south.
        let input = Input(
            stations: [
                Input.Station(id: 1, name: "北", x: 5_000, y: 0), Input.Station(id: 2, name: "南", x: 5_000, y: 9_000),
                Input.Station(id: 3, name: "西", x: 0, y: 4_500), Input.Station(id: 4, name: "東", x: 10_000, y: 4_500),
                Input.Station(id: 5, name: "中", x: 5_000, y: 4_500),
            ],
            lines: [Input.Line(id: 1, code: "R", rgb: 0xE3002C, stops: [1, 5, 2]), Input.Line(id: 2, code: "BL", rgb: 0x0070BD, stops: [3, 5, 4])]
        )
        let drawn = PostcardSchematic(input: input, size: ScreenSize(width: 372, height: 302))
        let at = Dictionary(uniqueKeysWithValues: drawn.dots.map { ($0.station, $0.center) })
        XCTAssertLessThan(at[1]!.y, at[5]!.y)
        XCTAssertGreaterThan(at[2]!.y, at[5]!.y)
        XCTAssertLessThan(at[3]!.x, at[5]!.x)
        XCTAssertGreaterThan(at[4]!.x, at[5]!.x)
        XCTAssertEqual(drawn.dots.first { $0.station == 5 }?.lineCount, 2)
        XCTAssertEqual(drawn.labels.count, 5)
        XCTAssertEqual(drawn.badges.count, 4)
        check(drawn, ScreenSize(width: 372, height: 302), "cross")

        let highSpeed = try XCTUnwrap(Self.networks.first { $0.name == "highSpeed" }).schematic
        // Nangang, the northernmost and easternmost, and Zuoying.
        XCTAssertLessThan(highSpeed.dots[0].center.y, highSpeed.dots[11].center.y)
        XCTAssertGreaterThan(highSpeed.dots[0].center.x, highSpeed.dots[11].center.x)
    }

    // MARK: - The edges of the input

    private let map = ScreenSize(width: 372, height: 302)

    private func station(_ id: Int, _ x: Double, _ y: Double, isDepot: Bool = false) -> Input.Station {
        Input.Station(id: id, name: "站\(id)", x: x, y: y, isDepot: isDepot)
    }

    private func line(_ id: Int, _ stops: [Int], isRing: Bool = false) -> Input.Line {
        Input.Line(id: id, code: "L\(id)", rgb: 0x1273E0, isRing: isRing, stops: stops)
    }

    private func draw(_ stations: [Input.Station], _ lines: [Input.Line]) -> PostcardSchematic {
        PostcardSchematic(input: Input(stations: stations, lines: lines), size: map)
    }

    func testNothingToDraw() {
        for drawn in [
            draw([], []), draw([], [line(1, [1, 2])]),
            draw([station(1, 0, 0, isDepot: true), station(2, 900, 0, isDepot: true)], [line(1, [1, 2])]),
            draw([station(1, .nan, 0), station(2, 0, .infinity)], [line(1, [1, 2])]),
        ] {
            XCTAssertEqual(Self.numbers(drawn).map(\.count), [0, 0, 0, 0])
            XCTAssertEqual(drawn.violations, 0)
            XCTAssertEqual(drawn.bounds, PostcardLayout.Frame(x: 0, y: 0, width: 0, height: 0))
        }
    }

    func testStationsWithNoLineAreStillThere() {
        let one = draw([station(7, 1_234, 5_678)], [])
        XCTAssertEqual(one.dots.map(\.center), [ScreenPoint(x: 186, y: 151)])
        XCTAssertEqual(one.labels.map(\.name), ["站7"])
        // A line left with one stop, or none it can find, is not drawn.
        let lost = draw([station(1, 0, 0), station(2, 3_000, 0)], [line(1, [1, 1, 99]), line(2, [98, 99]), line(3, [])])
        XCTAssertEqual(lost.dots.map(\.lineCount), [0, 0])
        XCTAssertEqual(lost.strokes, [])
        XCTAssertEqual(lost.badges, [])
        check(lost, map, "lost")
    }

    func testARingClosesAndHasNoBadge() {
        // Eight stations round a square, a depot on the way, the first written
        // again at the end.
        let around: [(Double, Double)] = [(0, 0), (1_000, 0), (2_000, 0), (2_000, 1_000), (2_000, 2_000), (1_000, 2_000), (0, 2_000), (0, 1_000)]
        let stations = around.enumerated().map { station($0.offset + 1, $0.element.0, $0.element.1) } + [station(9, 500, 500, isDepot: true)]
        let ring = draw(stations, [line(1, [1, 2, 9, 3, 4, 5, 6, 7, 8, 1], isRing: true)])
        XCTAssertEqual(ring.strokes.map(\.isClosed), [true])
        XCTAssertEqual(ring.badges, [])
        XCTAssertEqual(ring.dots.count, 8)
        XCTAssertEqual(ring.violations, 0)
        check(ring, map, "ring")
        XCTAssertEqual(draw(stations, [line(1, [4, 3, 2, 1, 8, 7, 6, 5], isRing: true)]), ring, "begun elsewhere, the other way round")

        // A ring of three, and one of two, which is only a line.
        let three = draw([station(1, 0, 0), station(2, 1_000, 0), station(3, 0, 1_000)], [line(1, [1, 2, 3], isRing: true)])
        XCTAssertEqual(three.strokes.map(\.isClosed), [true])
        check(three, map, "three")
        let two = draw([station(1, 0, 0), station(2, 1_000, 0)], [line(1, [1, 2], isRing: true)])
        XCTAssertEqual(two.strokes.map(\.isClosed), [false])
        XCTAssertEqual(two.badges.count, 2)
    }

    func testAHubOfMoreWaysThanThereAreDirections() {
        for count in [8, 9, 12] {
            var stations = [station(1, 0, 0)]
            // Round a square, so that no trigonometry is needed here either.
            for index in 0..<count {
                let side = Double(index) * 8.0 / Double(count)
                let x: Double
                let y: Double
                if side < 2 {
                    x = side - 1; y = -1
                } else if side < 4 {
                    x = 1; y = side - 3
                } else if side < 6 {
                    x = 5 - side; y = 1
                } else {
                    x = -1; y = 7 - side
                }
                stations.append(station(10 + index, x * 1_000, y * 1_000))
                stations.append(station(50 + index, x * 2_000, y * 2_000))
            }
            let hub = draw(stations, (0..<count).map { line($0 + 1, [1, 10 + $0, 50 + $0]) })
            XCTAssertEqual(hub.dots.count, 2 * count + 1)
            XCTAssertEqual(hub.dots[0].lineCount, count)
            XCTAssertEqual(hub.strokes.count, count)
            checkStrokes(hub, "\(count) ways")
            // Two ways must share a direction out of nine or more.
            if count == 8 { XCTAssertEqual(hub.violations, 0) }
        }
    }

    func testStationsInOnePlace() {
        let same = draw([station(1, 500, 500), station(2, 500, 500), station(3, 500, 500)], [line(1, [1, 2, 3])])
        XCTAssertEqual(same.violations, 0)
        XCTAssertEqual(same.dots.count, 3)
        check(same, map, "one place")
    }

    func testIslandsApart() {
        let stations: [PostcardSchematicInput.Station] = (0..<12).map { i in
            let x = Double(i % 3) * 900.0 + Double((i / 3) % 2) * 40_000.0
            let y = Double(i / 6) * 30_000.0 + Double(i % 3) * 200.0
            return station(i + 1, x, y)
        }
        let lines: [PostcardSchematicInput.Line] = (0..<4).map { i in
            line(i + 1, [i * 3 + 1, i * 3 + 2, i * 3 + 3])
        }
        let islands = draw(stations, lines)
        XCTAssertEqual(islands.violations, 0)
        XCTAssertEqual(islands.strokes.count, 4)
        XCTAssertEqual(islands.badges.count, 8)
        check(islands, map, "islands")
    }

    func testALineThatTurnsBackAndAnExpress() {
        // 1-2-3 and back to 2 for 4; and an express from 1 to 4 past the rest.
        let stations = [station(1, 0, 0), station(2, 1_000, 0), station(3, 2_000, 0), station(4, 1_000, 1_000), station(5, 1_000, 2_000)]
        let drawn = draw(stations, [line(1, [1, 2, 3, 2, 4, 5]), line(2, [1, 5])])
        XCTAssertEqual(drawn.violations, 0)
        XCTAssertEqual(drawn.dots.count, 5)
        XCTAssertGreaterThanOrEqual(drawn.strokes.filter { $0.line == 1 }.count, 2, "the way back is not drawn twice")
        check(drawn, map, "back")
    }

    func testAMapWithNoRoomBreaksRulesButNotTheApp() {
        let network = Self.networks[1]
        for size in [ScreenSize(width: 0, height: 0), ScreenSize(width: 30, height: 30)] {
            let drawn = PostcardSchematic(input: network.input, size: size)
            XCTAssertGreaterThan(drawn.violations, 0)
            XCTAssertTrue(Self.numbers(drawn).joined().allSatisfy(\.isFinite))
        }
    }

    // MARK: - The world's own

    func testTheWorldsLinesWithoutItsDepots() throws {
        var world = GameWorld(bounds: try WorldBounds(width: 1 << 24, height: 1 << 24), economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        let metre = WorldCoordinate.unitsPerMetre
        var ids: [StationID] = []
        for index in 0..<4 {
            ids.append(try world.buildStation(named: "S\(index)", at: PlanPoint(x: Int64(1_000 + 1_000 * index) * metre, y: Int64(1_000 + 500 * index) * metre)).id)
        }
        let input = PostcardSchematicInput(world: world)
        XCTAssertEqual(input.stations.map(\.id), ids.map(\.rawValue))
        XCTAssertEqual(input.stations.map(\.x), [1_000, 2_000, 3_000, 4_000])
        XCTAssertEqual(input.stations.map(\.y), [1_000, 1_500, 2_000, 2_500])

        let demo = DemoWorld.make(in: .traditionalChinese)
        let lines = PostcardSchematicInput(world: demo).lines
        let codes = LineBadge.codes(for: demo.lines)
        XCTAssertFalse(lines.isEmpty)
        XCTAssertEqual(lines.map(\.code), demo.lines.map { codes[$0.id] ?? "" })
        XCTAssertEqual(lines.map(\.isRing), demo.lines.map(\.isRing))
        let drawn = PostcardSchematic(world: demo, size: map)
        XCTAssertEqual(drawn.dots.map(\.station), demo.stations.filter { !$0.isDepot }.map(\.id.rawValue).sorted())
        XCTAssertEqual(drawn.violations, 0)
        check(drawn, map, "demo")
    }

    // MARK: - The postcard's measures

    func testItsMeasuresAreThePostcardsOwn() {
        XCTAssertEqual(PostcardSchematic.sharedLineWidth, 2.6)
        XCTAssertEqual(PostcardSchematic.lineSpacing, 3.4)
        XCTAssertEqual(PostcardSchematic.singleLineWidth, 4.0)
        XCTAssertEqual(PostcardSchematic.dotRadius, 2.6)
        XCTAssertEqual(PostcardSchematic.dotEdge, 1.1)
        XCTAssertEqual(PostcardNetwork.platePadding.x, 3.0)
        XCTAssertEqual(PostcardNetwork.platePadding.y, 2.5)
        for name in ["台北101/世貿", "Zuoying", "", "櫻之宮"] {
            let own = PostcardSchematic.plateSize(name, at: PostcardNetwork.labelSize), postcard = PostcardNetwork.plateSize(name)
            XCTAssertEqual(own.width, postcard.width)
            XCTAssertEqual(own.height, postcard.height)
        }
        XCTAssertEqual((1...3).map(PostcardSchematic.cornerRadius(lines:)), [4.0, 5.7, 7.4])
        XCTAssertEqual([40, 41, 80, 81, 150, 151].map { PostcardSchematic.Density(stations: $0).labelSize }, [8.5, 7.5, 7.5, 6.5, 6.5, 6.0])
        XCTAssertEqual([40, 41, 80, 81, 150, 151].map { PostcardSchematic.Density(stations: $0).minimumSpacing }, [9.0, 7.0, 7.0, 5.5, 5.5, 4.5])
        XCTAssertEqual([40, 41, 81, 151].map { PostcardSchematic.Density(stations: $0).names }, [.all, .all, .alternate, .keyOnly])
    }

    // MARK: - The rules, measured without the engine's own boxes

    private func checkStrokes(_ drawn: PostcardSchematic, _ name: String) {
        for stroke in drawn.strokes {
            XCTAssertEqual(stroke.points.count, stroke.cornerRadii.count, name)
            for (a, b) in Self.sides(stroke) {
                let dx = abs(b.x - a.x), dy = abs(b.y - a.y)
                XCTAssertTrue(dx < 1e-6 || dy < 1e-6 || abs(dx - dy) < 1e-6, "\(name): line \(stroke.line) runs \(dx) by \(dy)")
            }
        }
        XCTAssertTrue(Self.numbers(drawn).joined().allSatisfy(\.isFinite), name)
    }

    private func check(_ drawn: PostcardSchematic, _ size: ScreenSize, _ name: String) {
        checkStrokes(drawn, name)
        for (index, dot) in drawn.dots.enumerated() {
            for other in drawn.dots.dropFirst(index + 1) {
                XCTAssertGreaterThanOrEqual(
                    Self.distance(dot.center, other.center), drawn.minimumSpacing - 1e-6, "\(name): stations \(dot.station) and \(other.station)"
                )
            }
        }
        let plates = drawn.badges.map { ("badge \($0.code)", Self.corners($0.frame, angle: 0)) }
            + drawn.labels.map { ("name \($0.name)", Self.corners($0.frame, angle: $0.angle)) }
        let leaders = drawn.labels.compactMap(\.leader)
        let inset = PostcardSchematic.edgeInset - 1e-6
        for (index, (what, plate)) in plates.enumerated() {
            for corner in plate {
                XCTAssertTrue(
                    corner.x >= inset && corner.y >= inset && corner.x <= size.width - inset && corner.y <= size.height - inset, "\(name): \(what) is off the map"
                )
            }
            for (other, their) in plates.dropFirst(index + 1) {
                XCTAssertTrue(Self.gap(plate, their) > 0 || Self.onlyTouch(plate, their), "\(name): \(what) and \(other)")
            }
            for dot in drawn.dots {
                XCTAssertGreaterThanOrEqual(
                    Self.gap(plate, [dot.from, dot.to]), PostcardSchematic.dotRadius + PostcardSchematic.dotEdge / 2 - 1e-6, "\(name): \(what) on \(dot.station)"
                )
            }
            for stroke in drawn.strokes {
                for (a, b) in Self.sides(stroke) {
                    XCTAssertGreaterThanOrEqual(Self.gap(plate, [a, b]), stroke.width / 2 - 1e-6, "\(name): \(what) on line \(stroke.line)")
                }
            }
        }
        for leader in leaders {
            for stroke in drawn.strokes {
                for (a, b) in Self.sides(stroke) { XCTAssertGreaterThan(Self.gap(leader, [a, b]), 0, "\(name): a leader over line \(stroke.line)") }
            }
        }
    }

    private static func sides(_ stroke: PostcardSchematic.Stroke) -> [(ScreenPoint, ScreenPoint)] {
        zip(stroke.points, stroke.points.dropFirst()).map { ($0, $1) } + (stroke.isClosed ? [(stroke.points.last!, stroke.points[0])] : [])
    }

    private static func corners(_ frame: PostcardLayout.Frame, angle: Int) -> [ScreenPoint] {
        let x = frame.x + frame.width / 2, y = frame.y + frame.height / 2, turn = angle == 45 ? 0.5.squareRoot() : 0
        return [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { side in
            let along = side.0 * frame.width / 2, down = side.1 * frame.height / 2
            return angle == 0 ? ScreenPoint(x: x + along, y: y + down) : ScreenPoint(x: x + (along + down) * turn, y: y + (down - along) * turn)
        }
    }

    private static func distance(_ a: ScreenPoint, _ b: ScreenPoint) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }

    private static func distance(_ point: ScreenPoint, toLeg a: ScreenPoint, _ b: ScreenPoint) -> Double {
        PostcardNetwork.distance(from: point, toSegment: a, b)
    }

    /// The least distance between two convex shapes (a leg is one of two
    /// corners), 0 where they meet.
    private static func gap(_ a: [ScreenPoint], _ b: [ScreenPoint]) -> Double {
        if contains(a, b[0]) || contains(b, a[0]) { return 0 }
        var least = Double.infinity
        for i in a.indices {
            let from = a[i], to = a[(i + 1) % a.count]
            for j in b.indices {
                let other = b[j], end = b[(j + 1) % b.count]
                if PostcardNetwork.cross(from, to, other, end) { return 0 }
                least = min(least, distance(from, toLeg: other, end), distance(other, toLeg: from, to))
            }
        }
        return least
    }

    private static func contains(_ shape: [ScreenPoint], _ point: ScreenPoint) -> Bool {
        guard shape.count > 2 else { return false }
        return shape.indices.allSatisfy { index in
            let a = shape[index], b = shape[(index + 1) % shape.count]
            return (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) > 1e-6
        }
    }

    /// Two plates side by side share an edge at most: the middle of neither
    /// is within the other, and shrunk by a hair they are apart.
    private static func onlyTouch(_ a: [ScreenPoint], _ b: [ScreenPoint]) -> Bool {
        func shrunk(_ shape: [ScreenPoint]) -> [ScreenPoint] {
            let x = shape.map(\.x).reduce(0, +) / Double(shape.count), y = shape.map(\.y).reduce(0, +) / Double(shape.count)
            return shape.map { ScreenPoint(x: x + ($0.x - x) * (1 - 1e-6), y: y + ($0.y - y) * (1 - 1e-6)) }
        }
        return gap(shrunk(a), shrunk(b)) > 0
    }
}

/// The networks both platforms draw: real stations and lines from the app's
/// own data (some lines cut short), in metres from the network's north-west
/// corner; and, in hundred-thousandths of a point, all that is drawn.
private enum PostcardSchematicFixtures {
    static let all: [(name: String, network: String, golden: String)] = [
        ("three", three, threeGolden),
        ("highSpeed", highSpeed, highSpeedGolden),
        ("taipei", taipei, taipeiGolden),
        ("kansai", kansai, kansaiGolden),
        ("hongKong", hongKong, hongKongGolden),
        ("composite", composite, compositeGolden),
        ("stress", stress, stressGolden),
    ]

    static let three = """
    372 302 1,瑞芳,664,3155 2,海科館,0,0 3,八斗子,291,250 L1|SA|F2A104|0|1,2,3
    """
    static let threeGolden = """
    25980000,27400000,11220000,12640000,11220000,2800000,16140000,2800000,21060000,7720000,0,400000,400000,400000,0;
    25980000,27400000,0,0,16140000,2800000,0,0,21060000,7720000,0,0;24246551,27693449,1440000,1200000,19326551,80134
    49,1440000,1200000;26355000,26725000,2300000,1350000,0,21435000,7045000,3150000,1350000,0,14565000,1075000,31500
    00,1350000,0
    """

    static let highSpeed = """
    250 384 1,南港,134461,0 2,台北,125288,630 3,板橋,119876,4320 4,桃園,94519,4467 5,新竹,76761,27073 6,苗栗,54878,49525
    7,台中,33572,104028 8,彰化,29386,130403 9,雲林,13225,145618 10,嘉義,3828,176232 11,台南,0,235323 12,左營,2184,261626
    D13,機廠,134761,300 L1|HSR|DB5009|0|1,13,2,3,4,5,6,7,8,9,10,11,12
    """
    static let highSpeedGolden = """
    19060000,2800000,5940000,15920000,5940000,35600000,0,400000,0;19060000,2800000,0,0,16602194,5257806,0,0,14144389
    ,7715611,0,0,11686583,10173417,0,0,9228778,12631222,0,0,6770972,15089028,0,0,5940000,18220690,0,0,5940000,216965
    52,0,0,5940000,25172414,0,0,5940000,28648276,0,0,5940000,32124138,0,0,5940000,35600000,0,0;16906551,1306551,1860
    000,1200000,5010000,36415000,1860000,1200000;19435000,2125000,2300000,1350000,0,6315000,34925000,2300000,1350000
    ,0,14519389,7648111,2300000,1350000,0,9603778,12563722,2300000,1350000,0,6315000,17545690,2300000,1350000,0,6315
    000,24497414,2300000,1350000,0,6315000,31449138,2300000,1350000,0,13927194,3975306,2300000,1350000,0,9011583,889
    0917,2300000,1350000,0,4095972,13806528,2300000,1350000,0,3265000,21021552,2300000,1350000,0,3265000,27973276,23
    00000,1350000,0
    """

    static let taipei = """
    372 302 1,科技大樓,8368,12253 2,大安,8258,11458 3,忠孝復興,8393,10596 4,南京復興,8453,9386 5,中山國中,8444,8413
    6,松山機場,9191,8163 7,象山,11053,11512 8,台北101/世貿,10314,11489 9,信義安和,9295,11458 10,大安森林公園,7631,11467
    11,東門,6886,11393 12,中正紀念堂,5828,11518 13,台大醫院,5601,10563 14,台北車站,5742,10020 15,中山,6039,9322
    16,雙連,6072,8775 17,民權西路,5961,8247 18,圓山,6010,7245 19,劍潭,6502,5831 20,士林,6631,4803 21,芝山,6259,3783
    22,明德,5880,2998 23,石牌,5556,2485 24,唭哩岸,4614,1778 25,奇岩,4100,1267 26,北投,3849,565 27,新北投,4247,0
    28,七張,8335,17901 29,大坪林,8154,17052 30,景美,8090,15934 31,萬隆,7919,14922 32,公館,7450,13507 33,台電大樓,6824,12848
    34,古亭,6292,12225 35,小南門,5074,11202 36,西門,4844,10467 37,北門,5013,9662 38,松江南京,7298,9315 39,台北小巨蛋,9285,9444
    40,南京三民,10511,9437 41,松山,11822,9599 42,小碧潭,7069,18250 43,景安,4501,15813 44,永安市場,5118,14821
    45,頂溪,5538,13695 46,忠孝新生,7299,10519 47,行天宮,7329,8591 48,中山國小,6669,8212 49,大橋頭,5297,8151 50,台北橋,4043,8167
    51,菜寮,3123,8528 52,三重,2394,8981 53,先嗇宮,1127,10019 54,頭前庄,0,10733 55,三重國小,3684,7370 56,三和國中,2620,6650
    57,板橋,221,13582 58,新埔,795,12516 59,江子翠,1219,11794 60,龍山寺,4018,11240 61,善導寺,6394,10201 62,忠孝敦化,9073,10552
    63,國父紀念館,9816,10567 64,市政府,10610,10593 65,永春,11670,10624 66,十四張,6769,16857 67,秀朗橋,6510,16210
    68,景平,5627,16010 69,中和,3604,14880 70,橋和,3002,14632 D71,機廠,8668,12553 L1|BR|C48C31|0|1,71,2,3,4,5,6
    L2|R|E3002C|0|7,8,9,2,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26 L3|PK|F48B9F|0|26,27
    L4|G|008659|0|28,29,30,31,32,33,34,12,35,36,37,15,38,4,39,40,41 L5|LG|8CC8A0|0|28,42
    L6|O|F8B61C|0|43,44,45,34,11,46,38,47,48,17,49,50,51,52,53,54
    L7|O2|F8B61C|0|43,44,45,34,11,46,38,47,48,17,49,55,56
    L8|BL|0070BD|0|57,58,59,60,36,14,61,46,3,62,63,64,65 L9|Y|FFDB00|0|29,66,67,68,43,69,70
    """
    static let taipeiGolden = """
    26800000,20371429,25628571,19200000,26800000,18028571,26800000,12171429,27971429,11000000,0,400000,400000,400000
    ,0,30314286,19200000,17428571,19200000,17428571,15685714,18600000,14514286,18600000,11000000,13914286,6314286,12
    742857,6314286,10400000,3971429,0,400000,400000,400000,400000,400000,400000,0,10400000,3971429,11571429,2800000,
    0,0,26800000,26228571,25628571,25057143,24457143,25057143,19771429,20371429,18600000,20371429,17428571,19200000,
    15085714,19200000,13914286,18028571,13914286,16857143,17428571,13342857,26800000,13342857,27971429,14514286,3265
    7143,14514286,0,400000,400000,400000,400000,400000,400000,400000,400000,400000,400000,400000,0,26800000,26228571
    ,25628571,27400000,22114286,27400000,0,400000,0,12742857,24055714,16327559,24055714,22184702,18198571,23356131,1
    8198571,24627143,16927559,24627143,13272441,22184702,10830000,15170714,10830000,15000714,11000000,11571429,11000
    000,4542857,18028571,0,570000,570000,570000,570000,570000,570000,120208,120208,400000,0,12742857,23715714,161867
    27,23715714,22043869,17858571,23215298,17858571,24287143,16786727,24287143,13413273,22043869,11170000,15255714,1
    1170000,12742857,8657143,8057143,8657143,0,570000,570000,570000,570000,570000,570000,570000,400000,0,5714286,215
    42857,10400000,16857143,16257143,16857143,17428571,15685714,23285714,15685714,24457143,16857143,30314286,1685714
    3,31485714,18028571,0,400000,400000,400000,400000,400000,400000,0,25628571,25057143,24457143,26228571,15085714,2
    6228571,11571429,22714286,9228571,22714286,0,400000,400000,400000,0;26800000,20371429,0,0,25628571,19200000,1202
    08,-120208,26800000,16857143,170000,0,26800000,13342857,170000,0,26800000,12171429,0,0,27971429,11000000,0,0,303
    14286,19200000,0,0,28752381,19200000,0,0,27190476,19200000,0,0,23285714,19200000,0,0,20942857,19200000,120208,12
    0208,17428571,19200000,0,-170000,17428571,17442857,0,0,17428571,15685714,170000,0,18600000,13342857,170000,0,186
    00000,12171429,0,0,18600000,11000000,0,-170000,17727011,10127011,0,0,16854023,9254023,0,0,15981034,8381034,0,0,1
    5108046,7508046,0,0,14235057,6635057,0,0,13133333,6314286,0,0,12145977,5717406,0,0,11272989,4844417,0,0,10400000
    ,3971429,120208,-120208,11571429,2800000,0,0,26800000,26228571,-120208,120208,25628571,25057143,120208,-120208,2
    4182660,24782660,0,0,23079852,23679852,0,0,21977044,22577044,0,0,20874236,21474236,0,0,19771429,20371429,-120208
    ,-120208,14914163,19028448,0,0,13914286,16857143,170000,0,16085591,14685837,0,0,24457143,13342857,-120208,120208
    ,28428900,14514286,0,0,30543021,14514286,0,0,32657143,14514286,0,0,22114286,27400000,0,0,12742857,23885714,0,-17
    0000,15570936,23885714,0,170000,17771675,22371182,120208,120208,24457143,16857143,120208,120208,22847865,1173358
    0,120208,-120208,20875862,11000000,0,-170000,15085714,11000000,0,-170000,12394877,11000000,0,0,10250985,12320443
    ,0,0,8348276,14223153,0,0,6445566,16125862,0,0,4542857,18028571,0,0,12056650,8657143,0,0,8057143,8657143,0,0,571
    4286,21542857,0,0,7506958,19750185,0,0,9299630,17957512,0,0,11379064,16857143,0,0,21185468,15685714,0,0,28092734
    ,16857143,0,0,29385468,16857143,0,0,30571613,17114470,0,0,31485714,18028571,0,0,22528448,26228571,0,0,18943103,2
    6228571,0,0,15357759,26228571,0,0,11228325,22714286,0,0,9228571,22714286,0,0;26080000,21186429,1440000,1200000,2
    6096558,9365129,1440000,1200000,30890578,19776292,1200000,1200000,9800000,1836220,1200000,1200000,8263500,466792
    9,1440000,1200000,12289142,882287,1440000,1200000,26200000,27163780,1200000,1200000,32950592,14807735,1200000,12
    00000,27517713,26946285,1440000,1200000,19059286,26800000,1440000,1200000,10727857,23285714,1200000,1200000,3049
    408,18322021,1200000,1200000,10641565,24547006,1440000,1200000,6323694,8950592,1440000,1200000,3980836,21836306,
    1440000,1200000,32203428,18746285,1440000,1200000,25028571,22521935,1200000,1200000,7735122,23007735,1200000,120
    0000;27175000,19746429,3600000,1250000,0,28346429,10375000,3600000,1250000,0,28739286,17575000,2100000,1250000,0
    ,7804792,3346429,2100000,1250000,0,11946429,2175000,2850000,1250000,0,27295208,25603571,2100000,1250000,0,261237
    80,23869643,2850000,1250000,0,31607143,12889286,2100000,1250000,0,20689286,27775000,2850000,1250000,0,12637857,2
    2090714,2100000,1250000,0,4917857,17966071,2850000,1250000,0,6257143,7032143,3600000,1250000,0,6089286,21480357,
    2100000,1250000,0,31860714,17403571,2100000,1250000,0,8703571,21089286,2100000,1250000,0,23633571,19695208,21000
    00,1250000,0,27390581,15016562,3600000,1250000,0,27107739,16549404,27390581,16266562,27345000,12405357,3600000,1
    250000,0,18457484,17564627,2100000,1250000,0,13296071,19745000,4350000,1250000,0,18019153,16276296,3600000,12500
    00,0,17736310,15993453,18019153,16276296,11919286,15232143,2100000,1250000,0,20471770,13728230,3600000,1250000,0
    ,19190581,11502276,2100000,1250000,0,18907739,13035119,19190581,12752276,15390936,24430714,3600000,1250000,0,182
    66883,22308682,2100000,1250000,0,21226027,9399835,3600000,1250000,0,17700000,8065000,3600000,1250000,0,18600000,
    10515000,18600000,9315000,23615076,10653869,2850000,1250000,0,23190812,11390633,23615076,10966369,13660714,11545
    000,2850000,1250000,0,15483046,6320546,2100000,1250000,0,12608333,4689286,2100000,1250000,0,20604852,23617352,21
    00000,1250000,0,15827938,26493736,2850000,1250000,0,9674630,17895012,2850000,1250000,0,10625985,12257943,2100000
    ,1250000,0,6820566,16063362,2850000,1250000,0,13610591,13498337,2100000,1250000,0,11869892,6900223,2100000,12500
    00,0,22352044,21389544,2100000,1250000,0,13362759,26603571,2100000,1250000,0,7881958,19687685,2100000,1250000,0,
    11123325,20729286,2100000,1250000,0,10257377,9375000,2850000,1250000,0,5873276,13035653,2100000,1250000,0
    """

    static let kansai = """
    250 384 1,天王寺,24982,6421 2,寺田町,25662,6331 3,桃谷,26097,5117 4,鶴橋,26294,4382 5,玉造,26537,3519
    6,森之宮,26641,2719 7,大阪城公園,26678,1910 8,京橋,26640,919 9,櫻之宮,25451,0 10,天滿,24653,15 11,大阪,23147,351
    12,福島,22323,866 13,野田,21236,1769 14,西九條,20497,2464 15,弁天町,20028,3841 16,大正,21724,4377 17,蘆原橋,22518,5107
    18,今宮,22852,5581 19,新今宮,23729,6091 20,堺市,23407,14062 21,鳳,19746,19156 22,和泉府中,16558,23983
    23,日根野,8044,34774 24,臨空城,5157,32538 25,關西機場,0,29740
    L1|O|EB6100|1|1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19 L2|R|F39800|0|1,20,21,22,23
    L3|S|00A0E9|0|23,24,25
    """
    static let kansaiGolden = """
    19026667,18606667,21400000,16233333,21400000,10300000,16653333,10300000,13093333,13860000,17840000,18606667,4000
    00,400000,400000,400000,400000,400000,19026667,18606667,9533333,28100000,8346667,28100000,0,400000,0,8346667,281
    00000,3600000,23353333,0,0;19026667,18606667,-120208,-120208,19965071,17668262,0,0,20903476,16729857,0,0,2140000
    0,15608419,0,0,21400000,14281314,0,0,21400000,12954210,0,0,21400000,11627105,0,0,21400000,10300000,0,0,20002676,
    10300000,0,0,18605352,10300000,0,0,17208028,10300000,0,0,16057505,10895828,0,0,15069448,11883886,0,0,14081391,12
    871943,0,0,13093333,13860000,0,0,14280000,15046667,0,0,15466667,16233333,0,0,16537478,17304144,0,0,17608289,1837
    4956,0,0,16443558,21189775,0,0,13860450,23772883,0,0,11277342,26355992,0,0,8346667,28100000,0,-170000,5973333,25
    726667,0,0,3600000,23353333,0,0;18426667,16471459,1200000,1200000,7746667,25915000,1200000,1200000,5531667,27500
    000,1200000,1200000,2106551,21859884,1200000,1200000;19521875,18539167,3150000,1350000,0,6771667,28645000,315000
    0,1350000,0,3975000,22070833,4000000,1350000,0,21775000,9625000,2300000,1350000,0,9568333,13185000,3150000,13500
    00,0,15841667,14950833,3150000,1350000,0,21278476,16662357,2300000,1350000,0,21775000,13606314,2300000,1350000,0
    ,16175000,11289605,4850000,1350000,0,13862478,17236644,2300000,1350000,0,14235450,23705383,1450000,1350000,0,174
    55352,8575000,2300000,1350000,0,13382505,9613328,2300000,1350000,0,14456391,12804443,3150000,1350000,0,21775000,
    15270919,2300000,1350000,0,17875000,12886710,3150000,1350000,0,14193124,18640121,3150000,1350000,0,16818558,2112
    2275,2300000,1350000,0,11652342,26288492,4000000,1350000,0,19845176,8215000,3150000,1350000,0,15023028,8215000,2
    300000,1350000,0,11605000,14979167,2300000,1350000,0,2448333,25659167,3150000,1350000,0
    """

    static let hongKong = """
    372 302 1,香港,22841,9798 2,九龍,23169,7594 3,青衣,17595,1690 4,機場,0,6384 5,奧運,23025,6191 6,南昌,22350,5250
    7,茘景,19506,2802 8,欣澳,9508,4623 9,東涌,499,9340 10,中環,22940,10187 11,金鐘,23559,10428 12,尖沙咀,24262,8453
    13,佐敦,24205,7578 14,油麻地,24098,6698 15,旺角,23968,6014 16,太子,23857,5439 17,深水埗,23255,4762 18,長沙灣,22607,4223
    19,茘枝角,21818,4010 20,美孚,20862,3954 21,葵芳,19696,1849 22,葵興,20040,1172 23,大窩口,19417,324 24,荃灣,18667,0
    25,灣仔,24343,10619 26,銅鑼灣,25482,10343 27,天后,26289,10106 28,炮台山,26448,9521 29,北角,27166,9105
    30,鰂魚涌,28093,9490 31,石硤尾,23915,4496 32,九龍塘,24787,4062 33,樂富,25857,3914 34,黃大仙,26624,3521
    35,鑽石山,27298,3709 36,彩虹,28149,4338 37,九龍灣,28587,5537 38,牛頭角,29105,6435 39,觀塘,29852,6783 40,藍田,30528,7395
    41,油塘,30961,8380 42,迪士尼,11181,6423 L1|AEL|00888A|0|1,2,3,4 L2|TCL|F7943E|0|1,2,5,6,7,3,8,9
    L3|TWL|ED1D24|0|10,11,12,13,14,15,16,17,18,19,20,7,21,22,23,24 L4|ISL|007DC5|0|10,11,25,26,27,28,29,30
    L5|KTL|00AB4E|0|14,15,16,31,32,33,34,35,36,37,38,39,40,41 L6|TKL|7D499D|0|29,30,41 L7|DRL|F173AC|0|42,8
    """
    static let hongKongGolden = """
    20271932,22461587,21356207,21377313,21356207,16304483,19117241,14065517,14979310,14065517,14979310,7858621,98068
    97,7858621,3600000,14065517,0,570000,570000,400000,400000,400000,400000,0,20031516,22221171,21016207,21236480,21
    016207,16219483,21186207,16049483,21186207,14065517,14979310,7858621,10841379,11996552,8772414,11996552,4634483,
    16134483,4634483,19237931,0,570000,120208,120208,400000,400000,400000,400000,400000,0,20031516,23496070,21115791
    ,24580345,22050690,24580345,23255172,23375862,23255172,17168966,25203930,15220208,23195068,13211347,23195068,129
    70930,20151724,9927586,17048276,9927586,17048276,6824138,16013793,5789655,0,467450,467450,400000,400000,570000,1
    20208,120208,400000,400000,400000,0,20271932,23255654,21256623,24240345,22135690,24240345,22305690,24410345,2428
    9655,24410345,24289655,22341379,28307378,18323656,30376344,20392622,0,439533,120208,120208,400000,400000,570000,
    0,25444346,14979792,23495589,13031034,29462069,13031034,33600000,17168966,0,570000,400000,0,28547794,18083240,30
    616760,20152206,33600000,17168966,0,570000,0,8772414,11996552,10841379,14065517,0,0;20151724,22341379,-120208,-1
    20208,21186207,16134483,170000,0,14979310,7858621,170000,0,3600000,14065517,0,0,20782216,13661527,0,0,18915246,1
    1794556,0,0,17048276,9927586,120208,-120208,8772414,11996552,0,-170000,4634483,19237931,0,0,20151724,23375862,12
    0208,-120208,22220690,24410345,0,170000,23255172,21306897,0,0,23255172,17774951,0,0,25324138,15100000,-120208,12
    0208,24289655,14065517,-120208,120208,23255172,13031034,120208,-120208,22195589,11971451,0,0,21136005,10911867,0
    ,0,20045231,9927586,0,0,18546753,9927586,0,0,17048276,8785979,0,0,17048276,7644372,0,0,16821031,6596893,0,0,1601
    3793,5789655,0,0,24218659,24410345,0,0,24289655,22483371,0,0,25602030,21029004,0,0,27014808,19616226,0,0,2842758
    6,18203448,120208,-120208,30496552,20272414,-120208,120208,24351428,13031034,0,0,25447684,13031034,0,0,26543940,
    13031034,0,0,27640196,13031034,0,0,28736452,13031034,0,0,29724150,13293116,0,0,30499320,14068286,0,0,31274490,14
    843456,0,0,32049660,15618626,0,0,32824830,16393796,0,0,33600000,17168966,-120208,120208,10841379,14065517,0,0;17
    595224,20444879,1860000,1200000,1022287,14783231,1860000,1200000,17756516,21741379,1860000,1200000,3704483,20052
    931,1860000,1200000,17312381,24355205,1860000,1200000,13860344,4296206,1860000,1200000,19221724,24711070,1860000
    ,1200000,28222894,20686071,1860000,1200000,26041851,15817713,1860000,1200000,34296500,15272465,1860000,1200000,2
    5632378,17603448,1860000,1200000,34317713,17886679,1860000,1200000,7842414,13181552,1860000,1200000,8546509,1450
    0388,1860000,1200000;1125000,13440517,2100000,1250000,0,7722414,10201552,2100000,1250000,0,5009483,18612931,2100
    000,1250000,0,17556516,23063362,2100000,1250000,0,25819346,14475000,2850000,1250000,0,16388793,4602155,2100000,1
    250000,0,28922794,17015948,2100000,1250000,0,30991760,20209914,2850000,1250000,0,34095208,16543966,2100000,12500
    00,0,11216379,13440517,2850000,1250000,0,12529145,6258456,2100000,1250000,0,15473276,10782794,2100000,1250000,0,
    21170690,24955345,2100000,1250000,0,21694447,14003017,2100000,1250000,0,18541207,15821983,2100000,1250000,0,2315
    0172,11285826,2100000,1250000,0,20918935,22171090,2100000,1250000,0,20494671,22684326,20918935,23108590,16550081
    ,12059721,2100000,1250000,0,18620231,8302586,2850000,1250000,0,22053089,9986451,2850000,1250000,0,17423276,70193
    72,2100000,1250000,0,23520337,18040117,2100000,1250000,0,24664655,22170871,2850000,1250000,0,25305184,11406034,2
    850000,1250000,0,30099150,12105616,2100000,1250000,0,31649490,13655956,2850000,1250000,0,23693659,24785345,21000
    00,1250000,0,23607030,19404004,2100000,1250000,0,29574660,15556126,2100000,1250000,0
    """

    static let composite = """
    250 384 1,小港,8145,25174 2,高雄國際機場,6909,24579 3,草衙,5553,23452 4,前鎮高中,4846,22554 5,凱旋,4171,21638
    6,獅甲,3448,20611 7,三多商圈,3090,19734 8,中央公園,2743,18533 9,美麗島,2823,17809 10,高雄車站,2896,16891 11,後驛,2969,15918
    12,凹子底,2951,14948 13,巨蛋,2963,13965 14,生態園區,3298,12800 15,左營,3531,11508 16,世運,2878,10019
    17,油廠國小,2857,9242 18,楠梓科技園區,3362,8160 19,後勁,4300,7754 20,都會公園,4777,6957 21,青埔,4446,5319
    22,橋頭糖廠,4128,4344 23,橋頭火車站,3746,3561 24,岡山高醫,2811,1306 25,岡山車站,2539,0 26,哈瑪星,0,18904 27,鹽埕埔,952,18681
    28,前金,2081,18081 29,信義國小,3788,17888 30,文化中心,4429,17938 31,五塊厝,5467,18028 32,苓雅運動園區,6177,18272
    33,衛武營,6834,18510 34,鳳山西,7561,18485 35,鳳山,8285,18410 36,大東,9140,18496 37,鳳山國中,9945,18553
    38,大寮,11917,18834 39,籬仔內,5150,20769 40,凱旋瑞田,4652,21332 41,前鎮之星,4197,21777 42,凱旋中華,3699,21981
    43,夢時代,3132,21845 44,經貿園區,2892,21174 45,軟體園區,2704,20651 46,高雄展覽館,2415,20160 47,旅運中心,1943,19999
    48,光榮碼頭,1923,19422 49,真愛碼頭,1536,19144 50,駁二大義,996,19227 51,駁二蓬萊,556,19013 52,壽山公園,420,18345
    53,文武聖殿,636,18008 54,鼓山區公所,828,17301 55,鼓山,674,16632 56,馬卡道,709,16073 57,臺鐵美術館,736,15522
    58,內惟藝術中心,859,15202 59,美術館,1328,15196 60,聯合醫院,1686,15218 61,龍華國小,2109,15254 62,愛河之心,2908,15083
    63,新上國小,3471,15010 64,大順民族,4149,15132 65,灣仔內(大順鼎山),4519,15331 66,高雄高工,5068,15756 67,樹德家商,5309,16393
    68,科工館,5433,17133 69,聖功醫院,5270,17600 70,凱旋公園,4959,18025 71,衛生局,5053,18494 72,五權國小,5207,18935
    73,凱旋武昌,5381,19408 74,凱旋二聖,5412,19894 75,輕軌機廠,5299,20340 76,民族,4169,17001 77,正義,7008,17508
    78,後庄,11970,16806 79,九曲堂,15067,15092 80,屏東,21736,13667 81,麟洛,24629,17444 D82,機廠,8445,25474
    L1|KR|E4002B|0|1,82,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25
    L2|KO|F8981D|0|26,27,28,9,29,30,31,32,33,34,35,36,37,38
    L3|C|77C043|1|39,40,41,42,43,44,45,46,47,48,49,50,51,26,52,53,54,55,56,57,58,59,60,61,62,63,64,65,66,67,68,69,70,71,72,73,74,75
    L4|TRA|8E44AD|0|10,76,68,77,78,79,80,81
    """
    static let compositeGolden = """
    15466667,30325000,14725000,30325000,9533333,25133333,9533333,19200000,11016667,17716667,11016667,11041667,805000
    0,8075000,0,370833,400000,400000,400000,400000,0,3600000,24391667,5083333,22908333,16950000,22908333,18433333,24
    391667,0,400000,400000,0,3600000,24391667,6566667,27358333,11016667,27358333,12500000,25875000,12500000,19200000
    ,7308333,14008333,5825000,14008333,3600000,16233333,400000,400000,400000,400000,400000,400000,400000,400000,9533
    333,19200000,11758333,19200000,13983333,21425000,21400000,21425000,0,400000,400000,0;15466667,30325000,0,0,14338
    260,29938260,0,0,13427083,29027083,0,0,12515906,28115906,0,0,11741406,27341406,0,0,10693552,26293552,0,0,9782375
    ,25382375,0,0,9533333,24196932,0,0,9533333,22908333,170000,0,9533333,19200000,170000,0,10144663,18588671,0,0,106
    33726,18099607,0,0,11016667,17004629,0,0,11016667,16356217,0,0,11016667,15491667,0,0,11016667,14627117,0,0,11016
    667,13762567,0,0,11016667,12898017,0,0,11016667,12033467,0,0,11016667,11168917,0,0,10495317,10520317,0,0,9883988
    ,9908988,0,0,9272658,9297658,0,0,8661329,8686329,0,0,8050000,8075000,0,0,3600000,24391667,-120208,-120208,516816
    7,22908333,0,0,7350750,22908333,0,0,10484775,22908333,0,0,11436217,22908333,0,0,12007082,22908333,0,0,13339100,2
    2908333,0,0,14290542,22908333,0,0,15241983,22908333,0,0,16193425,22908333,0,0,17087792,23046125,0,0,17760562,237
    18896,0,0,18433333,24391667,0,0,12152433,26222567,0,0,11754915,26620085,0,0,11016667,27358333,0,0,10230712,27358
    333,0,0,9444758,27358333,0,0,8658803,27358333,0,0,7872848,27358333,0,0,7086894,27358333,0,0,6378769,27170436,0,0
    ,5823015,26614682,0,0,5267261,26058928,0,0,4711508,25503174,0,0,4155754,24947420,0,0,3600000,23135560,0,0,360000
    0,21879454,0,0,3600000,20623347,0,0,3600000,19367241,0,0,3600000,18111134,0,0,3600000,16855028,0,0,4048597,15784
    736,0,0,4936799,14896535,0,0,5825000,14008333,0,0,7020891,14008333,0,0,7950703,14650703,0,0,8796325,15496325,0,0
    ,9641948,16341948,0,0,10487570,17187570,0,0,11375474,18075474,0,0,12178815,18878815,0,0,12500000,19941667,-12020
    8,120208,12500000,20744775,0,0,12500000,21547883,0,0,12500000,22350992,0,0,12500000,23154100,0,0,12500000,239572
    08,0,0,12500000,24760317,0,0,12500000,25563425,0,0,11170271,19200000,0,0,13845542,21287208,0,0,15691350,21425000
    ,0,0,17594233,21425000,0,0,19497117,21425000,0,0,21400000,21425000,0,0;15760116,30618449,1440000,1200000,6316551
    ,6581551,1440000,1200000,1746343,22778009,1440000,1200000,19009625,24967959,1440000,1200000,9911783,19578449,186
    0000,1200000,21693449,21718449,1860000,1200000;14991667,28800000,1900000,1150000,0,5788333,18625000,3200000,1150
    000,0,8425000,6982500,3200000,1150000,0,784835,24656832,2550000,1150000,0,18808333,23816667,1900000,1150000,0,20
    450000,19900000,1900000,1150000,0,6392752,21167752,2550000,1150000,0,9225595,22600595,8942752,22317752,12995208,
    18849167,2550000,1150000,0,8616667,27733333,3200000,1150000,0,2250000,12915833,3200000,1150000,0,11152083,289695
    83,1900000,1150000,0,6207375,25324875,3200000,1150000,0,5040667,23283333,2550000,1150000,0,13966983,23283333,255
    0000,1150000,0,17462792,21953625,1900000,1150000,0,11391667,15781217,3200000,1150000,0,11391667,14052117,1900000
    ,1150000,0,11391667,12323017,4500000,1150000,0,11391667,10593917,3200000,1150000,0,10258988,8816488,3200000,1150
    000,0,5086329,8628829,3200000,1150000,0,1714972,26324710,3200000,1150000,4500000,2826479,27436218,3200000,115000
    0,4500000,1325000,18792241,1900000,1150000,0,3975000,16280028,3850000,1150000,0,12527433,26165067,2550000,115000
    0,0,12875000,24472817,3200000,1150000,0,11750474,16982974,3200000,1150000,0,15596350,19900000,1900000,1150000,0,
    18547117,19900000,1900000,1150000,0
    """

    static let stress = """
    372 302 1,動物園,35027,22423 2,木柵,34384,22419 3,萬芳社區,33876,22383 4,萬芳醫院,32868,22300 5,辛亥,32762,21622
    6,麟光,32943,20180 7,六張犁,32356,19592 8,科技大樓,31393,19337 9,大安,31283,18541 10,忠孝復興,31417,17680
    11,南京復興,31477,16470 12,中山國中,31469,15496 13,松山機場,32215,15246 14,大直,31728,13442 15,劍南路,32615,12845
    16,西湖,33789,13140 17,港墘,34589,13371 18,文德,35578,13537 19,內湖,36525,12972 20,大湖公園,37317,12958
    21,葫洲,37814,14185 22,東湖,38257,14766 23,南港軟體園區,38693,15600 24,南港展覽館,38794,16152 25,廣慈/奉天宮,35257,18069
    26,象山,34077,18596 27,台北101/世貿,33338,18573 28,信義安和,32319,18541 29,大安森林公園,30655,18551 30,東門,29911,18477
    31,中正紀念堂,28853,18602 32,台大醫院,28626,17647 33,台北車站,28766,17104 34,中山,29064,16406 35,雙連,29096,15858
    36,民權西路,28985,15330 37,圓山,29034,14329 38,劍潭,29527,12914 39,士林,29655,11887 40,芝山,29284,10867
    41,明德,28904,10082 42,石牌,28580,9569 43,唭哩岸,27639,8862 44,奇岩,27125,8351 45,北投,26874,7649 46,復興崗,25544,7024
    47,忠義,24317,7735 48,關渡,23693,8333 49,竹圍,22932,7087 50,紅樹林,22856,5197 51,淡水,21546,3676 52,新北投,27272,7084
    53,新店,30812,26849 54,新店區公所,31175,25825 55,七張,31359,24985 56,大坪林,31179,24135 57,景美,31114,23018
    58,萬隆,30944,22006 59,公館,30475,20590 60,台電大樓,29848,19932 61,古亭,29316,19309 62,小南門,28099,18286
    63,西門,27868,17550 64,北門,28037,16745 65,松江南京,30323,16398 66,台北小巨蛋,32309,16528 67,南京三民,33535,16520
    68,松山,34846,16683 69,小碧潭,30094,25334 70,南勢角,27942,23323 71,景安,27526,22897 72,永安市場,28142,21905
    73,頂溪,28563,20778 74,忠孝新生,30323,17603 75,行天宮,30353,15674 76,中山國小,29693,15296 77,大橋頭,28321,15234
    78,台北橋,27068,15250 79,菜寮,26148,15612 80,三重,25419,16065 81,先嗇宮,24152,17103 82,頭前庄,23025,17817
    83,新莊,22188,18235 84,輔大,20530,18599 85,丹鳳,19188,19010 86,迴龍,18112,19780 87,三重國小,26709,14454
    88,三和國中,25644,13733 89,徐匯中學,24988,13325 90,三民高中,24325,12779 91,蘆洲,23452,12105 92,頂埔,18817,26719
    93,永寧,20570,25894 94,土城,21396,25196 95,海山,21846,23845 96,亞東醫院,22217,22415 97,府中,22904,21289
    98,板橋,23246,20666 99,新埔,23820,19600 100,江子翠,24244,18878 101,龍山寺,27043,18324 102,善導寺,29419,17284
    103,忠孝敦化,32097,17635 104,國父紀念館,32840,17650 105,市政府,33633,17676 106,永春,34694,17707 107,後山埤,35306,17280
    108,昆陽,36411,16645 109,南港,37796,16471 110,十四張,29793,23940 111,秀朗橋,29534,23293 112,景平,28652,23093
    113,中和,26628,21964 114,橋和,26027,21715 115,中原,25425,21321 116,板新,24230,20617 117,新埔民生,23649,19330
    118,幸福,22976,16693 119,新北產業園區,22960,15450 120,新莊副都心,21526,15674 121,泰山,20903,16341 122,泰山貴和,19208,18553
    123,體育大學,15458,17665 124,長庚醫院,13975,15532 125,林口,13029,14949 126,山鼻,5307,13290 127,坑口,3453,12664
    128,機場第一航廈,575,13224 129,機場第二航廈,0,13672 130,媽祖田,18146,27373 131,長壽山,17187,28395 132,橫溪,16044,29139
    133,龍埔,15381,28874 134,三峽,14552,28978 135,臺北大學,13615,28971 136,鶯歌車站,12537,27400 137,陶瓷老街,11833,27468
    138,國華,11124,27238 139,永吉公園,10325,26560 140,鶯桃福德,9854,25897 141,竿蓁林,22597,4266 142,淡金鄧公,23059,3498
    143,淡江大學,22582,2658 144,淡金北新,22207,2196 145,新市一路,21793,1899 146,淡水行政中心,21412,1324 147,濱海義山,20696,1241
    148,濱海沙崙,20112,1160 149,淡海新市鎮,20201,586 150,崁頂,20421,0 151,台北海洋大學,19585,1089 152,沙崙,18674,1488
    153,淡水漁人碼頭,18803,2100 154,雙城,25966,28160 155,玫瑰中國城,26391,27669 156,台北小城,26947,27345
    157,耕莘安康院區,27495,27260 158,景文科大,28058,27145 159,安康,28754,26071 160,陽光運動公園,28977,25282
    161,新和國小,28870,24051 D162,機廠,35327,22723
    L1|BR|C48C31|0|1,162,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24
    L2|R|E3002C|0|25,26,27,28,9,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51
    L3|PK|F48B9F|0|45,52 L4|G|008659|0|53,54,55,56,57,58,59,60,61,31,62,63,64,34,65,11,66,67,68
    L5|LG|8CC8A0|0|55,69 L6|O|F8B61C|0|70,71,72,73,61,30,74,65,75,76,36,77,78,79,80,81,82,83,84,85,86
    L7|O2|F8B61C|0|70,71,72,73,61,30,74,65,75,76,36,77,87,88,89,90,91
    L8|BL|0070BD|0|92,93,94,95,96,97,98,99,100,101,63,33,102,74,10,103,104,105,106,107,108,109,24
    L9|Y|FFDB00|0|56,110,111,112,71,113,114,115,116,98,117,82,118,119
    L10|A|8246AF|0|33,80,119,120,121,122,123,124,125,126,127,128,129
    L11|LB|79BCE8|0|92,130,131,132,133,134,135,136,137,138,139,140
    L12|V|FF2A00|0|50,141,142,143,144,145,146,147,148,149,150
    L13|VB|FF2A00|0|50,141,142,143,144,145,146,147,148,151,152,153
    L14|K|9E925E|0|154,155,156,157,158,159,160,161,110
    """
    static let stressGolden = """
    31100000,22850000,29600000,22850000,27100000,20350000,27100000,19350000,27600000,18850000,27600000,13850000,2810
    0000,13350000,29100000,13350000,29100000,12850000,28600000,12350000,28600000,11850000,31100000,11850000,33600000
    ,14350000,0,400000,400000,353553,353553,353553,353553,250000,250000,250000,250000,400000,0,31600000,19850000,311
    00000,20350000,22100000,20350000,22100000,16850000,23600000,15350000,23600000,13350000,22600000,12350000,2110000
    0,12350000,17600000,8850000,17100000,8850000,16600000,9350000,15600000,9350000,13100000,6850000,13100000,6350000
    ,0,353553,400000,400000,400000,400000,400000,400000,250000,250000,353553,400000,250000,0,17600000,8850000,181000
    00,8350000,0,0,26600000,26850000,26600000,26350000,27600000,25350000,26600000,24350000,26600000,23350000,2410000
    0,20850000,22600000,20850000,21600000,19850000,20100000,19850000,19100000,18850000,19100000,18350000,22600000,14
    850000,30100000,14850000,30600000,15350000,0,250000,400000,400000,400000,400000,400000,400000,400000,250000,2500
    00,400000,353553,0,27600000,25350000,27100000,25350000,26600000,25850000,25100000,25850000,0,250000,353553,0,192
    20208,23729792,18840416,23350000,20170416,22020000,23170416,22020000,26270000,18920416,26270000,14779584,2517041
    6,13680000,24170416,13680000,23670416,13180000,19685000,13180000,19515000,13350000,19100000,13350000,18100000,14
    350000,16600000,14350000,16100000,14850000,16100000,17350000,12100000,21350000,8600000,21350000,0,268553,570000,
    570000,570000,570000,500000,353553,353553,120208,120208,207500,400000,353553,353553,400000,400000,0,18979792,239
    70208,18359584,23350000,20029584,21680000,23029584,21680000,25930000,18779584,25930000,14920416,25029584,1402000
    0,24029584,14020000,23529584,13520000,19770000,13520000,17600000,11350000,15100000,11350000,0,438553,570000,5700
    00,570000,570000,500000,353553,353553,570000,400000,0,33600000,14350000,29600000,18350000,28100000,18350000,2760
    0000,18850000,26100000,18850000,24100000,16850000,22100000,16850000,20100000,18850000,19100000,18850000,18600000
    ,19350000,17100000,19350000,11100000,25350000,11100000,26850000,0,400000,353553,353553,400000,400000,400000,4000
    00,353553,353553,400000,400000,0,27100000,24850000,26600000,24850000,26100000,24350000,24600000,24350000,2360000
    0,23350000,18600000,23350000,18100000,22850000,15600000,22850000,14600000,21850000,14600000,20350000,14100000,19
    850000,14100000,18850000,13600000,18350000,13600000,13850000,0,250000,353553,400000,400000,353553,353553,400000,
    400000,353553,353553,353553,353553,0,22100000,16850000,20600000,15350000,17600000,15350000,16600000,14350000,161
    00000,14350000,15600000,13850000,5100000,13850000,3600000,12350000,0,400000,400000,250000,250000,353553,400000,0
    ,11100000,26850000,10600000,26350000,5600000,26350000,0,353553,0,13479792,7229792,13930000,6779584,13930000,5920
    416,11979792,3970208,12600000,3350000,12600000,2850000,0,318345,429584,438553,250000,0,13720208,7470208,14270000
    ,6920416,14270000,5779584,12220208,3729792,11100000,4850000,11100000,5350000,0,388762,570000,570000,250000,0,246
    00000,24350000,20100000,24350000,17100000,27350000,0,400000,0;31100000,22850000,0,0,30600000,22850000,0,0,301000
    00,22850000,0,0,29600000,22850000,0,0,29100000,22350000,0,0,28600000,21850000,0,0,28100000,21350000,0,0,27600000
    ,20850000,0,0,27100000,20350000,120208,-120208,27600000,18850000,120208,120208,27600000,14850000,170000,0,276000
    00,13850000,0,0,29100000,13350000,0,0,28600000,11850000,0,0,29203553,11850000,0,0,29807107,11850000,0,0,30410660
    ,11850000,0,0,31014214,11850000,0,0,31466117,12216117,0,0,31892893,12642893,0,0,32319670,13069670,0,0,32746447,1
    3496447,0,0,33173223,13923223,0,0,33600000,14350000,120208,120208,31600000,19850000,0,0,30630330,20350000,0,0,29
    453553,20350000,0,0,28276777,20350000,0,0,25850000,20350000,0,0,24600000,20350000,120208,120208,22100000,2035000
    0,0,-170000,22100000,19183333,0,0,22100000,16850000,170000,0,23600000,14850000,170000,0,23600000,14325000,0,0,23
    600000,13350000,120208,-120208,22920364,12670364,0,0,22266667,12350000,0,0,21392893,12350000,0,0,20689256,119392
    56,0,0,20071405,11321405,0,0,19453553,10703553,0,0,18835702,10085702,0,0,18217851,9467851,0,0,17600000,8850000,1
    20208,-120208,16933333,9016667,0,0,16335702,9350000,0,0,15600000,9350000,0,0,14600000,8350000,0,0,13600000,73500
    00,-120208,-120208,13100000,6350000,0,0,18100000,8350000,0,0,26600000,26850000,0,0,26923223,26026777,0,0,2760000
    0,25350000,120208,120208,27100000,24850000,120208,-120208,26600000,24008579,0,0,26324264,23074264,0,0,25582843,2
    2332843,0,0,24841421,21591421,0,0,24100000,20850000,-120208,-120208,20496447,19850000,0,0,19100000,18850000,1202
    08,-120208,20912760,16537240,0,0,26100000,14850000,-120208,120208,28669036,14850000,0,0,29738071,14850000,0,0,30
    600000,15350000,0,0,25100000,25850000,0,0,19100000,23850000,-120208,120208,18600000,23350000,-120208,-120208,201
    57191,21850000,0,170000,22335702,21850000,0,170000,26100000,18850000,120208,120208,25364298,14114298,120208,-120
    208,24433333,13850000,0,-170000,19600000,13350000,0,-170000,18648816,13801184,0,0,17738071,14350000,0,0,16600000
    ,14350000,120208,-120208,16100000,17160660,0,0,14100000,19350000,-120208,-120208,12981282,20468718,0,0,11764214,
    21350000,0,0,10182107,21350000,0,0,8600000,21350000,0,0,18846447,12596447,0,0,18092893,11842893,0,0,17231371,113
    50000,0,0,16165685,11350000,0,0,15100000,11350000,0,0,11100000,26850000,-170000,0,11100000,25775042,0,0,11559560
    ,24890440,0,0,12319670,24130330,0,0,13079780,23370220,0,0,13839890,22610110,0,0,14600000,21850000,-120208,-12020
    8,15615165,20834835,0,0,16630330,19819670,0,0,17871447,19350000,0,0,24961929,17711929,0,0,28375888,18350000,0,0,
    29358883,18350000,0,0,30124587,17825413,0,0,30819670,17130330,0,0,31514752,16435248,0,0,32209835,15740165,0,0,32
    904917,15045083,0,0,24600000,24350000,0,-170000,22876142,23350000,0,0,20738071,23350000,0,0,17882843,22850000,0,
    0,16958579,22850000,0,0,16034315,22850000,0,0,15253553,22503553,0,0,14600000,20496447,0,0,13600000,16703553,0,0,
    13600000,13850000,0,-170000,12537868,13850000,0,0,11475736,13850000,0,0,10413604,13850000,0,0,9351472,13850000,0
    ,0,8289340,13850000,0,0,7227208,13850000,0,0,6165076,13850000,0,0,5102944,13850000,0,0,4351041,13101041,0,0,3600
    000,12350000,0,0,10733133,26483133,0,0,10269451,26350000,0,0,9750623,26350000,0,0,9231795,26350000,0,0,8712967,2
    6350000,0,0,8194139,26350000,0,0,7675312,26350000,0,0,7156484,26350000,0,0,6637656,26350000,0,0,6118828,26350000
    ,0,0,5600000,26350000,0,0,14000888,6949112,-120208,-120208,14100000,6423223,-170000,0,14100000,5856282,-170000,0
    ,13703553,5453553,-120208,120208,13302665,5052665,-120208,120208,12901777,4651777,-120208,120208,12500888,425088
    8,-120208,120208,12100000,3850000,120208,-120208,12590793,3359207,0,0,12600000,2850000,0,0,11600000,4350000,0,0,
    11100000,4850000,0,0,11100000,5350000,0,0,17100000,27350000,0,0,17730602,26719398,0,0,18361204,26088796,0,0,1899
    1806,25458194,0,0,19622408,24827592,0,0,20316388,24350000,0,0,21208194,24350000,0,0,22100000,24350000,0,0;313934
    49,23143449,1440000,1200000,34013657,14763657,1440000,1200000,32176292,18073708,1200000,1200000,11485000,5750000
    ,1200000,1200000,18720764,6529236,1440000,1200000,18515000,7750000,1440000,1200000,24823708,27426292,1200000,120
    0000,30893449,13856551,1200000,1200000,28862186,26612186,1440000,1200000,23366551,26143449,1440000,1200000,19959
    135,24709135,1200000,1200000,7106551,21643449,1200000,1200000,17104921,24405079,1440000,1200000,12645000,1075000
    0,1440000,1200000,32880000,16085208,1440000,1200000,10380000,27465000,1440000,1200000,27513657,23236343,1200000,
    1200000,12021551,14228449,1200000,1200000,22478449,17228449,1200000,1200000,2106551,10856551,1200000,1200000,119
    02713,27652713,1440000,1200000,3866551,26643449,1440000,1200000,13000000,8285208,1200000,1200000,12000000,635000
    ,1200000,1200000,11300865,8209135,1440000,1200000,9083708,5926292,1440000,1200000,24000000,22365000,1200000,1200
    000,15606551,27643449,1200000,1200000;29900000,21375000,2400000,1100000,0,32700000,12014792,3600000,1100000,0,33
    600000,13914792,33600000,13114792,31975000,19300000,3960000,1100000,0,10704792,7075000,2400000,1100000,0,2697500
    0,26575000,1800000,1100000,0,28425000,15295000,1800000,1100000,0,7700000,19875000,1800000,1100000,0,14200000,987
    5000,1800000,1100000,0,11645000,26300000,1800000,1100000,0,21609419,24940581,2400000,1100000,0,24292261,24657739
    ,24009419,24940581,11500000,12205000,4200000,1100000,0,3975000,11305000,4200000,1100000,0,4100000,24875000,30000
    00,1100000,0,6525000,4800000,4200000,1100000,0,17475000,27295000,1800000,1100000,0,28225790,18925790,3000000,110
    0000,0,27942947,19192947,28225790,19475790,25959946,21400054,1800000,1100000,0,26757053,20692947,26049946,214000
    54,22890000,18574792,1800000,1100000,0,17767997,20257003,3600000,1100000,0,21792261,20657739,21367997,21082003,2
    3740581,15440581,1800000,1100000,0,23907739,15157739,24190581,15440581,17034835,17484835,1800000,1100000,0,15964
    792,23295000,1800000,1100000,0,18164792,23350000,17764792,23350000,24433333,11265000,3000000,1100000,0,24433333,
    13365000,24433333,12365000,24790087,12388508,2400000,1100000,0,25707245,13771351,25990087,13488508,21350000,1081
    4792,3000000,1100000,0,23600000,12914792,23600000,11914792,19480000,13895000,2400000,1100000,0,16150000,12754792
    ,1800000,1100000,0,11024792,18525000,2400000,1100000,0,15635208,21300000,1800000,1100000,0,15035208,21850000,156
    35208,21850000,14626678,6749901,2400000,1100000,0,14343835,7292058,14626678,7574901,16250000,9885208,1800000,110
    0000,0,17600000,9285208,17600000,9885208,14645000,5598223,3000000,1100000,0,14753607,3303500,3000000,1100000,0,1
    4046500,5110607,14753607,4403500,14973424,4432858,3000000,1100000,0,14407739,5548543,14973424,4982858,12828759,1
    873017,3000000,1100000,4500000,12843835,3907942,13268099,3483677,10425000,2025000,1800000,1100000,0,8264792,3300
    000,3000000,1100000,0,11664792,3850000,11264792,3850000,28735208,24300000,2400000,1100000,0,27535208,24850000,28
    735208,24850000,28225790,25425790,1800000,1100000,0,27942947,25692947,28225790,25975790,27700000,10375000,180000
    0,1100000,0
    """
}
