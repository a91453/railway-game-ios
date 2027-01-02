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
            "three": [3, 2, 2], "highSpeed": [12, 2, 2], "taipei": [46, 31, 32], "kansai": [23, 3, 3],
            "hongKong": [29, 17, 17], "composite": [27, 8, 8], "stress": [45, 41, 50],
        ]
        for network in Self.networks {
            let named = Set(network.schematic.labels.map(\.station))
            let hubs = Set(network.schematic.dots.filter(\.isInterchange).map(\.station)).union(network.schematic.badges.map(\.station))
            XCTAssertEqual([named.count, named.intersection(hubs).count, hubs.count], expected[network.name], network.name)
            for label in network.schematic.labels {
                guard let leader = label.leader else { continue }
                XCTAssertTrue(hubs.contains(label.station) || label.isHub, "\(network.name): only an end or an interchange has a leader")
                let density = network.schematic.density
                XCTAssertLessThanOrEqual(
                    Self.distance(leader[0], leader[1]), (density.leadsOverLines ? PostcardSchematic.farLeaderLimit : density.leaderLimit) + 1e-6
                )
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
        let density = taipei.density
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
                    XCTAssertEqual(apart, density.lineSpacing, accuracy: 0.8)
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
        XCTAssertEqual((1...3).map { PostcardSchematic.cornerRadius(lines: $0) }, [4.0, 5.7, 7.4])
        XCTAssertEqual([40, 41, 80, 81, 150, 151].map { PostcardSchematic.Density(stations: $0).labelSize }, [8.5, 7.5, 7.5, 7.0, 7.0, 6.8])
        XCTAssertEqual([40, 41, 80, 81, 150, 151].map { PostcardSchematic.Density(stations: $0).minimumSpacing }, [9.0, 7.0, 7.0, 5.5, 5.5, 4.5])
        XCTAssertEqual([40, 41, 81, 151].map { PostcardSchematic.Density(stations: $0).names }, [.all, .all, .alternate, .keyOnly])
    }

    /// Decision 2610: a small map keeps the postcard's measures, and a larger
    /// one's are finer step by step; a plain station's mark stays within its
    /// line on the largest.
    func testALargerNetworksMeasuresAreFiner() {
        let tiers = [40, 80, 150, 285].map { PostcardSchematic.Density(stations: $0) }
        XCTAssertEqual(tiers[0].sharedLineWidth, PostcardSchematic.sharedLineWidth)
        XCTAssertEqual(tiers[0].lineSpacing, PostcardSchematic.lineSpacing)
        XCTAssertEqual(tiers[0].singleLineWidth, PostcardSchematic.singleLineWidth)
        XCTAssertEqual(tiers[0].hubDotRadius, PostcardSchematic.dotRadius)
        XCTAssertEqual(tiers[0].hubDotEdge, PostcardSchematic.dotEdge)
        XCTAssertEqual(tiers[0].plainDotRadius, PostcardSchematicPoster.plainDotRadius)
        XCTAssertEqual(tiers[0].plainDotEdge, PostcardSchematicPoster.plainDotEdge)
        XCTAssertEqual(tiers[0].badgeSize, PostcardSchematic.badgeSize)
        XCTAssertEqual(tiers[0].leaderLimit, PostcardSchematic.leaderLimit)
        for (larger, smaller) in zip(tiers, tiers.dropFirst()) {
            XCTAssertLessThan(smaller.sharedLineWidth, larger.sharedLineWidth)
            XCTAssertLessThan(smaller.lineSpacing, larger.lineSpacing)
            XCTAssertLessThan(smaller.hubDotRadius, larger.hubDotRadius)
            XCTAssertLessThan(smaller.plainDotRadius, larger.plainDotRadius)
            XCTAssertLessThan(smaller.badgeSize, larger.badgeSize)
            XCTAssertGreaterThan(smaller.leaderLimit, larger.leaderLimit)
        }
        XCTAssertEqual(tiers.map(\.plainDotRadius), [2.0, 1.65, 1.25, 0.95])
        XCTAssertEqual(tiers.map(\.leaderLimit), [12, 14, 16, 18])
        XCTAssertLessThanOrEqual(2 * tiers[3].plainDotRadius, tiers[3].sharedLineWidth)
    }

    /// Decision 2610: twelve lines through one large interchange, 180
    /// stations. The interchange has its name, in bold, and no badge: every
    /// line's stands at its quiet end.
    func testALargeInterchangeIsNamedAndTheBadgesStandAtTheQuietEnds() throws {
        // The middle has the greatest ID, so that the order of IDs would name it last.
        var stations = [station(999, 0, 0)]
        let lines = (0..<12).map { index -> Input.Line in
            let ways = [(1.0, 0.0), (1, 0.5), (1, 1), (0.5, 1), (0, 1), (-0.5, 1), (-1, 1), (-1, 0.5), (-1, 0), (-1, -1), (0, -1), (1, -1)]
            let stops = (1...15).map { index * 15 + $0 }
            for (out, id) in stops.enumerated() {
                stations.append(station(id, ways[index].0 * Double(out + 1) * 2_000, ways[index].1 * Double(out + 1) * 2_000))
            }
            return line(index + 1, [999] + stops)
        }
        let drawn = draw(stations, lines)
        let middle = try XCTUnwrap(drawn.dots.first { $0.station == 999 })
        XCTAssertEqual(middle.lineCount, 12)
        XCTAssertTrue(middle.isHub)
        XCTAssertFalse(drawn.badges.contains { $0.station == 999 })
        XCTAssertEqual(drawn.badges.map(\.station).sorted(), (1...12).map { $0 * 15 })
        XCTAssertEqual(drawn.labels.first { $0.station == 999 }?.isHub, true)
        XCTAssertEqual(drawn.dots.filter(\.isHub).count, 13, "the middle and every line's other end")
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
                    Self.gap(plate, [dot.from, dot.to]), drawn.density.hubDotRadius + drawn.density.hubDotEdge / 2 - 1e-6, "\(name): \(what) on \(dot.station)"
                )
            }
            for stroke in drawn.strokes {
                for (a, b) in Self.sides(stroke) {
                    XCTAssertGreaterThanOrEqual(Self.gap(plate, [a, b]), stroke.width / 2 - 1e-6, "\(name): \(what) on line \(stroke.line)")
                }
            }
        }
        for leader in leaders where !drawn.density.leadsOverLines {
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
    26427273,20690909,25309091,19572727,25309091,18454545,26427273,17336364,26427273,11745455,27545455,10627273,0,40
    0000,400000,400000,400000,0,29781818,18454545,16363636,18454545,16363636,15100000,18600000,12863636,18600000,106
    27273,14127273,6154545,13009091,6154545,10772727,3918182,0,400000,400000,400000,400000,400000,400000,0,10772727,
    3918182,11890909,2800000,0,0,26427273,26281818,20836364,20690909,18600000,20690909,14127273,16218182,17481818,12
    863636,26427273,12863636,27545455,13981818,32018182,13981818,0,400000,400000,400000,400000,400000,400000,0,26427
    273,26281818,25309091,27400000,21954545,27400000,0,400000,0,13009091,24205455,16429911,24205455,20996364,1963900
    1,20996364,18520820,22020820,17496364,23139001,17496364,24350909,16284456,24350909,12797362,22020820,10467273,15
    325455,10467273,15165455,10627273,11890909,10627273,5181818,17336364,0,560000,559091,559091,559091,559091,560000
    ,560000,560000,113137,113137,400000,0,13009091,23885455,16297362,23885455,20676364,19506453,20676364,18388271,21
    888271,17176364,23006453,17176364,24030909,16151908,24030909,12929911,21888271,10787273,15405455,10787273,130090
    91,8390909,8536364,8390909,0,560000,559091,559091,559091,559091,560000,560000,560000,560000,400000,0,6300000,218
    09091,11890909,16218182,15245455,16218182,16363636,15100000,23072727,15100000,24190909,16218182,29781818,1621818
    2,30900000,17336364,0,400000,400000,400000,400000,400000,400000,0,25309091,25163636,18600000,25163636,16363636,2
    7400000,11890909,22927273,9654545,22927273,0,400000,400000,400000,0;26427273,20690909,0,0,25309091,18454545,1600
    00,0,26427273,16218182,160000,0,26427273,12863636,160000,0,26427273,11745455,0,0,27545455,10627273,0,0,29781818,
    18454545,0,0,28290909,18454545,0,0,26800000,18454545,0,0,23072727,18454545,0,0,20836364,18454545,160000,0,163636
    36,18454545,0,-160000,16363636,16777273,0,0,16363636,15100000,160000,0,18600000,12863636,113137,113137,18600000,
    11745455,0,0,18600000,10627273,0,-160000,17766693,9793966,0,0,16933386,8960658,0,0,16100078,8127351,0,0,15266771
    ,7294044,0,0,14433464,6460737,0,0,13381818,6154545,0,0,12439342,5584796,0,0,11606034,4751489,0,0,10772727,391818
    2,113137,-113137,11890909,2800000,0,0,26427273,26281818,-113137,113137,25309091,25163636,113137,-113137,24256411
    ,24110956,0,0,23203730,23058276,0,0,22151050,22005596,0,0,21098370,20952915,0,0,19718182,20690909,-113137,-11313
    7,15245455,17336364,0,0,14127273,16218182,113137,-113137,16199882,14145572,0,0,24190909,12863636,-113137,113137,
    27982132,13981818,0,0,30000157,13981818,0,0,32018182,13981818,0,0,21954545,27400000,0,0,13009091,24045455,0,-160
    000,15708621,24045455,0,160000,17809326,22599765,113137,113137,24190909,16218182,113137,113137,22654781,11327508
    ,113137,-113137,20772414,10627273,0,-160000,15245455,10627273,0,-160000,12676928,10627273,0,0,10630486,11887696,
    0,0,8814263,13703919,0,0,6998041,15520141,0,0,5181818,17336364,0,0,12354075,8390909,0,0,8536364,8390909,0,0,6300
    000,21809091,0,0,8093064,20016027,0,0,9886128,18222962,0,0,11679193,16429898,0,0,20508856,15100000,0,0,27661246,
    16218182,0,0,28895219,16218182,0,0,30027449,16463813,0,0,30900000,17336364,0,0,21655133,25163636,0,0,18176567,25
    587069,0,0,15592829,26629193,0,0,11563401,22927273,0,0,9654545,22927273,0,0;27828297,9164430,1416000,1180000,301
    81818,17864545,1180000,1180000,12173752,1337157,1416000,1180000,32418182,13391818,1180000,1180000,20138545,26810
    000,1416000,1180000,3718975,17619206,1180000,1180000,6720364,7800909,1416000,1180000,4601157,22091934,1416000,11
    80000,8074545,22337273,1180000,1180000,24728430,20973752,1416000,1180000,8677905,4597004,1416000,1180000,3146568
    5,17902049,1416000,1180000;18401805,16869987,2100000,1250000,0,19175558,21723285,2100000,1250000,0,20043451,2101
    6178,20750558,21723285,20223214,13231332,3600000,1250000,0,12904091,22275455,2100000,1250000,0,22927512,19161124
    ,2100000,1250000,4500000,27002247,14393207,3600000,1250000,0,26719405,15926050,27002247,15643207,26947273,119261
    36,3600000,1250000,0,12231136,18974545,4350000,1250000,0,16938611,15612475,3600000,1250000,0,16655768,15392132,1
    6938611,15674975,19094975,11118662,2100000,1250000,0,18812132,12651504,19094975,12368662,11772714,14713623,21000
    00,1250000,0,25782228,23976136,2850000,1250000,0,13820455,11147273,2850000,1250000,0,8199590,3293182,2100000,125
    0000,0,26900410,25656818,2100000,1250000,0,13908621,20935455,3600000,1250000,0,15708621,23585455,15708621,221854
    55,18304301,23094740,2100000,1250000,0,23127918,10140008,2850000,1250000,0,18972414,8857273,3600000,1250000,0,17
    700000,7517273,3600000,1250000,0,18600000,10167273,18600000,8767273,26787273,20065909,3600000,1250000,0,27905455
    ,10564773,3600000,1250000,0,27786818,16844545,2100000,1250000,0,12250909,2737500,2850000,1250000,0,30968182,1201
    1818,2100000,1250000,0,21812045,25790000,2850000,1250000,0,5541818,17273864,2850000,1250000,0,8356364,6780909,36
    00000,1250000,0,3840000,20621591,2100000,1250000,0,31260000,16398864,2100000,1250000,0,9549545,21317273,2100000,
    1250000,0,15626771,6106544,2100000,1250000,0,12856818,4544545,2100000,1250000,0,20743730,22995776,2100000,125000
    0,0,18536567,25524569,2850000,1250000,0,10990486,11825196,2100000,1250000,0,7358041,15457641,2850000,1250000,0,1
    2035455,17273864,2850000,1250000,0,13739882,12958072,2100000,1250000,0,12078906,6715295,2100000,1250000,0,245109
    69,22606398,2100000,1250000,0,13132829,26566693,2100000,1250000,0,5633064,18828527,2100000,1250000,0,9568401,232
    87273,2100000,1250000,0,10539428,9017273,2850000,1250000,0,6354263,12516419,2100000,1250000,0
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
    20264861,22454516,21346207,21373171,21346207,16294483,19117241,14065517,14979310,14065517,14979310,7858621,98068
    97,7858621,3600000,14065517,0,560000,560000,400000,400000,400000,400000,0,20038587,22228242,21026207,21240622,21
    026207,16214483,21186207,16054483,21186207,14065517,14979310,7858621,10841379,11996552,8772414,11996552,4634483,
    16134483,4634483,19237931,0,560000,113137,113137,400000,400000,400000,400000,400000,0,20038587,23488999,21119933
    ,24570345,22060690,24570345,23255172,23375862,23255172,17168966,25211001,15213137,23198604,13200740,23198604,129
    74466,20151724,9927586,17048276,9927586,17048276,6824138,16013793,5789655,0,470378,470378,400000,400000,560000,1
    13137,113137,400000,400000,400000,0,20264861,23262725,21252481,24250345,22140690,24250345,22300690,24410345,2428
    9655,24410345,24289655,22341379,28314449,18316585,30383415,20385551,0,444104,113137,113137,400000,400000,560000,
    0,25437275,14986863,23481447,13031034,29462069,13031034,33600000,17168966,0,560000,400000,0,28540723,18090311,30
    609689,20159277,33600000,17168966,0,560000,0,8772414,11996552,10841379,14065517,0,0;20151724,22341379,-113137,-1
    13137,21186207,16134483,160000,0,14979310,7858621,160000,0,3600000,14065517,0,0,20782216,13661527,0,0,18915246,1
    1794556,0,0,17048276,9927586,113137,-113137,8772414,11996552,0,-160000,4634483,19237931,0,0,20151724,23375862,11
    3137,-113137,22220690,24410345,0,160000,23255172,21306897,0,0,23255172,17774951,0,0,25324138,15100000,-113137,11
    3137,24289655,14065517,-113137,113137,23255172,13031034,113137,-113137,22195589,11971451,0,0,21136005,10911867,0
    ,0,20045231,9927586,0,0,18546753,9927586,0,0,17048276,8785979,0,0,17048276,7644372,0,0,16821031,6596893,0,0,1601
    3793,5789655,0,0,24218659,24410345,0,0,24289655,22483371,0,0,25602030,21029004,0,0,27014808,19616226,0,0,2842758
    6,18203448,113137,-113137,30496552,20272414,-113137,113137,24351428,13031034,0,0,25447684,13031034,0,0,26543940,
    13031034,0,0,27640196,13031034,0,0,28736452,13031034,0,0,29724150,13293116,0,0,30499320,14068286,0,0,31274490,14
    843456,0,0,32049660,15618626,0,0,32824830,16393796,0,0,33600000,17168966,-113137,113137,10841379,14065517,0,0;17
    648902,20482557,1824000,1180000,1493157,14348360,1824000,1180000,21264861,21751379,1824000,1180000,3722483,19637
    931,1824000,1180000,17366059,24337527,1824000,1180000,13906950,4326812,1824000,1180000,19239724,24888999,1824000
    ,1180000,28276572,20668394,1824000,1180000,26031245,15807107,1824000,1180000,34278823,15310143,1824000,1180000,2
    5690449,17613448,1824000,1180000,34307107,17876072,1824000,1180000,7860414,13156552,1824000,1180000,11124222,143
    48360,1824000,1180000;12544752,6274062,2100000,1250000,0,15473276,10760723,2100000,1250000,0,7722414,10226552,21
    00000,1250000,0,21170690,24930345,2100000,1250000,0,23150172,11307897,2100000,1250000,0,25797275,14475000,285000
    0,1250000,0,28900723,17015948,2100000,1250000,0,30969689,20209914,2850000,1250000,0,34073137,16543966,2100000,12
    50000,0,17578587,21716379,2100000,1250000,0,17578587,23063362,2100000,1250000,0,21716518,14003017,2100000,125000
    0,0,18566207,15821983,2100000,1250000,0,1140000,12878017,2100000,1250000,0,4994483,18300431,2100000,1250000,0,16
    373793,4602155,2100000,1250000,0,11201379,12878017,2850000,1250000,0,16560688,12049115,2100000,1250000,0,1862023
    1,8317586,2850000,1250000,0,22053089,10001451,2850000,1250000,0,17408276,7019372,2100000,1250000,0,23509731,1802
    9510,2100000,1250000,0,24649655,22170871,2850000,1250000,0,25305184,11421034,2850000,1250000,0,30084150,12105616
    ,2100000,1250000,0,31634490,13655956,2850000,1250000,0,23693659,24770345,2100000,1250000,0,23607030,19419004,210
    0000,1250000,0,29589660,15556126,2100000,1250000,0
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
    ,25382375,0,0,9533333,24196932,0,0,9533333,22908333,145000,0,9533333,19200000,145000,0,10144663,18588671,0,0,106
    94859,18038475,0,0,11016667,17004629,0,0,11016667,16356217,0,0,11016667,15491667,0,0,11016667,14627117,0,0,11016
    667,13762567,0,0,11016667,12898017,0,0,11016667,12033467,0,0,11016667,11168917,0,0,10495317,10520317,0,0,9883988
    ,9908988,0,0,9272658,9297658,0,0,8661329,8686329,0,0,8050000,8075000,0,0,3600000,24391667,-102530,-102530,516816
    7,22908333,0,0,7350750,22908333,0,0,10484775,22908333,0,0,11436217,22908333,0,0,12007082,22908333,0,0,13339100,2
    2908333,0,0,14290542,22908333,0,0,15241983,22908333,0,0,16193425,22908333,0,0,17087792,23046125,0,0,17760562,237
    18896,0,0,18433333,24391667,0,0,12152433,26222567,0,0,11726521,26648479,0,0,11016667,27358333,0,0,10230712,27358
    333,0,0,9444758,27358333,0,0,8658803,27358333,0,0,7872848,27358333,0,0,7086894,27358333,0,0,6378769,27170436,0,0
    ,5823015,26614682,0,0,5267261,26058928,0,0,4711508,25503174,0,0,4155754,24947420,0,0,3600000,23135560,0,0,360000
    0,21879454,0,0,3600000,20623347,0,0,3600000,19367241,0,0,3600000,18111134,0,0,3600000,16855028,0,0,4048597,15784
    736,0,0,4936799,14896535,0,0,5825000,14008333,0,0,7020891,14008333,0,0,7950703,14650703,0,0,8796325,15496325,0,0
    ,9641948,16341948,0,0,10487570,17187570,0,0,11333193,18033193,0,0,12178815,18878815,0,0,12500000,19941667,-10253
    0,102530,12500000,20744775,0,0,12500000,21547883,0,0,12500000,22350992,0,0,12500000,23354877,0,0,12500000,239572
    08,0,0,12500000,24760317,0,0,12500000,25563425,0,0,11170271,19200000,0,0,13845542,21287208,0,0,15691350,21425000
    ,0,0,17594233,21425000,0,0,19497117,21425000,0,0,21400000,21425000,0,0;15844167,29755000,1368000,1140000,6415067
    ,6668067,1368000,1140000,1862537,22882203,1368000,1140000,18700266,24658599,1368000,1140000,9872766,19539433,175
    2000,1140000,21777500,20855000,1752000,1140000;6281768,21156768,2700000,1200000,0,9264611,22639611,8981768,22356
    768,12940030,18801667,2700000,1200000,0,5650833,18600000,3400000,1200000,0,661351,24630315,2700000,1200000,0,135
    66667,30662500,2000000,1200000,0,8387500,6935000,3400000,1200000,0,18770833,23251667,2000000,1200000,0,19500000,
    19887500,2000000,1200000,0,7786667,27695833,3400000,1200000,0,2087500,12868333,3400000,1200000,0,13764583,278870
    83,2000000,1200000,0,5864875,24782375,3400000,1200000,0,5033167,23245833,2700000,1200000,0,13891983,23245833,270
    0000,1200000,0,17425292,21906125,2000000,1200000,0,11354167,15756217,3400000,1200000,0,11354167,14027117,2000000
    ,1200000,0,11354167,12298017,4800000,1200000,0,11354167,10568917,3400000,1200000,0,10221488,8768988,3400000,1200
    000,0,4923829,8626329,3400000,1200000,0,1570778,26343904,3400000,1200000,4500000,2682285,27455412,3400000,120000
    0,4500000,1262500,18767241,2000000,1200000,0,3937500,16255028,4100000,1200000,0,12489933,26162567,2700000,120000
    0,0,12837500,24460317,3400000,1200000,0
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
    30101299,22607792,28184416,22607792,25628571,20051948,26587013,19093506,26587013,16218182,26906494,15898701,2722
    5974,15898701,27545455,15579221,27545455,15259740,26906494,14620779,26906494,14301299,30420779,14301299,32657143
    ,16537662,0,400000,400000,400000,225907,159740,159740,159740,159740,159740,159740,400000,0,30420779,19732468,301
    01299,20051948,24350649,20051948,23711688,19412987,23072727,20051948,22433766,20051948,22433766,18135065,2339220
    8,17176623,23392208,13662338,20197403,10467532,19877922,10787013,18280519,10787013,17002597,9509091,17002597,855
    0649,16044156,7592208,0,225907,400000,400000,319481,319481,400000,400000,400000,225907,225907,400000,400000,4000
    00,0,20197403,10467532,20516883,10148052,20516883,9828571,0,159740,0,25309091,26441558,26587013,25163636,2626753
    2,24844156,25948052,24844156,25628571,24524675,25628571,22288312,24031169,20690909,23072727,20690909,22433766,20
    051948,22114286,20051948,21155844,19093506,21155844,18454545,22753247,16857143,26587013,16857143,26906494,171766
    23,29462338,17176623,0,225907,159740,159740,225907,400000,400000,400000,159740,159740,319481,319481,400000,22590
    7,225907,0,26587013,25163636,26267532,25163636,25948052,25483117,24670130,25483117,0,159740,225907,0,21249536,23
    472542,20968864,23191870,20968864,22982156,22488650,21462370,23447091,21462370,24483149,20426312,24483149,197873
    51,25122110,19148390,25122110,16802260,23766572,15446721,21607825,15446721,20516883,16537662,19238961,16537662,1
    7322078,18454545,17322078,19412987,15724675,21010390,10612987,21010390,0,104857,104857,479221,479221,319481,3194
    81,451814,532500,532500,532500,400000,400000,400000,400000,400000,0,21062153,23659925,20703864,23301637,20703864
    ,22872389,22378883,21197370,23337324,21197370,24218149,20316545,24218149,19677584,24857110,19038623,24857110,169
    12026,23656805,15711721,21541575,15711721,21409075,15579221,20197403,15579221,17961039,13342857,0,214624,214624,
    479221,479221,319481,319481,451814,532500,532500,93692,93692,400000,0,32657143,16537662,31698701,16537662,291428
    57,19093506,23392208,19093506,22433766,18135065,22114286,18135065,21155844,19093506,20197403,19093506,14127273,2
    5163636,14127273,26441558,0,400000,400000,400000,159740,159740,400000,400000,400000,0,25628571,24524675,24989610
    ,24524675,23392208,22927273,20836364,22927273,19558442,21649351,17641558,21649351,17322078,21329870,17322078,194
    12987,16683117,18774026,16683117,16537662,17002597,16218182,0,319481,400000,400000,400000,225907,225907,400000,4
    00000,225907,0,22433766,18135065,21794805,17496104,20197403,17496104,18919481,16218182,6140260,16218182,4542857,
    14620779,0,400000,400000,400000,400000,0,14127273,26441558,13488312,25802597,7098701,25802597,0,400000,0,1687009
    7,8550649,16870097,6049688,15085714,4265305,15085714,3119481,15405195,2800000,0,532500,532500,225907,0,17135097,
    8550649,17135097,5939922,15179406,3984230,14127273,5036364,14127273,6633766,0,532500,532500,400000,0,24350649,23
    885714,22433766,23885714,19558442,26761039,19558442,27400000,0,400000,319481,0;30101299,22607792,0,0,29462338,22
    607792,0,0,28823377,22607792,0,0,28184416,22607792,0,0,27673247,22096623,0,0,27162078,21585455,0,0,26650909,2107
    4286,0,0,26139740,20563117,0,0,25628571,20051948,93692,-93692,26587013,19093506,93692,93692,26587013,16857143,13
    2500,0,26587013,16218182,0,0,27545455,15579221,0,0,26906494,14301299,0,0,27574192,14301299,0,0,28241890,14301299
    ,0,0,28909588,14301299,0,0,29577286,14301299,0,0,30244984,14301299,0,0,30768607,14649127,0,0,31240741,15121261,0
    ,0,31712875,15593395,0,0,32185009,16065528,0,0,32657143,16537662,0,132500,30420779,19732468,0,0,29321977,2005194
    8,0,0,28090842,20051948,0,0,26859707,20051948,0,0,24989610,20051948,0,0,24350649,20051948,132500,0,22433766,2005
    1948,0,-132500,22433766,19412987,0,0,22433766,18135065,132500,0,23392208,16857143,132500,0,23392208,16218182,0,0
    ,23392208,15579221,0,-132500,23392208,14864219,0,0,23392208,14149216,0,0,23230900,13501030,0,0,22725317,12995447
    ,0,0,22219734,12489864,0,0,21714151,11984281,0,0,21208568,11478698,0,0,20702986,10973115,0,0,20197403,10467532,9
    3692,-93692,19646664,10787013,0,0,18963592,10787013,0,0,18280519,10787013,0,0,17302698,9809192,0,0,17002597,8550
    649,-132500,0,16044156,7592208,0,0,20516883,9828571,0,0,25309091,26441558,0,0,25820260,25930390,0,0,26587013,251
    63636,93692,93692,25628571,24524675,93692,-93692,25628571,23625589,0,0,25628571,22726503,0,0,25302669,21962409,0
    ,0,24666919,21326659,0,0,24031169,20690909,-93692,-93692,21748018,19685681,0,0,21155844,19093506,93692,-93692,21
    641917,17968473,0,0,24989610,16857143,-93692,93692,27457232,17176623,0,0,28459785,17176623,0,0,29462338,17176623
    ,0,0,24670130,25483117,0,0,21155844,23566234,-93692,93692,20836364,22927273,-93692,-93692,21807725,21955911,9369
    2,93692,22922123,21329870,0,132500,24989610,19093506,93692,93692,24488334,16355867,93692,-93692,23987058,1585459
    0,93692,-93692,21475325,15579221,0,-132500,20854635,16199910,0,0,20116749,16537662,0,0,19238961,16537662,93692,-
    93692,17941659,17834964,0,0,17322078,19412987,-132500,0,16019100,20715965,0,0,14298365,21010390,0,0,12455676,210
    10390,0,0,10612987,21010390,0,0,20587201,15579221,0,0,19845034,15226852,0,0,19217035,14598854,0,0,18589037,13970
    855,0,0,17961039,13342857,0,0,14127273,26441558,-132500,0,14127273,25400246,0,0,14696283,24594626,0,0,15432602,2
    3858307,0,0,16168921,23121988,0,0,16905240,22385669,0,0,17641558,21649351,-93692,-93692,18449950,20840959,0,0,19
    258341,20032568,0,0,20066732,19224177,0,0,24005329,19093506,0,0,27478112,19093506,0,0,28369212,19093506,0,0,2922
    5910,19010454,0,0,29856012,18380352,0,0,30486115,17750249,0,0,31116217,17120147,0,0,31766043,16537662,0,0,243506
    49,23885714,93692,-93692,23428751,22963816,0,0,22140125,22927273,0,0,20309691,22400600,0,0,19783018,21873927,0,0
    ,19131214,21649351,0,0,18386386,21649351,0,0,17322078,20597335,0,0,16683117,17881751,0,0,17002597,16218182,0,-13
    2500,15690457,16218182,0,0,14378316,16218182,0,0,13066176,16218182,0,0,11754035,16218182,0,0,10441894,16218182,0
    ,0,9129754,16218182,0,0,7817613,16218182,0,0,6505473,16218182,0,0,5470681,15548603,0,0,4542857,14620779,0,0,1365
    8446,25972731,0,0,13065896,25802597,0,0,12402874,25802597,0,0,11739853,25802597,0,0,11076831,25802597,0,0,104138
    09,25802597,0,0,9750788,25802597,0,0,9087766,25802597,0,0,8424745,25802597,0,0,7761723,25802597,0,0,7098701,2580
    2597,0,0,17002597,7892309,-132500,0,17002597,7233968,-132500,0,17002597,6575627,-132500,0,16947783,5939991,-9369
    2,93692,16482266,5474474,-93692,93692,16016749,5008957,-93692,93692,15551232,4543439,-93692,93692,15085714,40779
    22,93692,-93692,15085714,3372794,0,0,15405195,2800000,0,0,14493540,4670096,0,0,14127273,5355844,0,0,14127273,663
    3766,0,0,19558442,27400000,0,0,19581933,26737547,0,0,20057239,26262242,0,0,20532544,25786936,0,0,21007850,253116
    31,0,0,21483155,24836325,0,0,21958461,24361020,0,0,22433766,23885714,0,0;30466299,22057792,1320000,1100000,30678
    873,18374374,1100000,1100000,20774977,8470477,1320000,1100000,25567185,26699652,1100000,1100000,22809193,2602405
    4,1320000,1100000,9147987,20460390,1100000,1100000,16382945,11984763,1320000,1100000,32981487,15113318,1320000,1
    100000,25980357,23072890,1100000,1100000,3184763,13262685,1100000,1100000,5413701,25252597,1320000,1100000,15663
    289,1441906,1100000,1100000,13467273,8198766,1320000,1100000,19008442,27765000,1100000,1100000,18242774,11102161
    ,1320000,1100000,13467273,27206558,1320000,1100000;19113766,13090065,3320000,1180000,0,22433766,17870065,2243376
    6,14270065,27291288,22992587,1960000,1180000,0,24604283,20305581,27291288,22992587,19912477,20100909,1960000,118
    0000,0,23672477,20690909,21872477,20690909,18457672,22868273,1960000,1180000,0,27863999,15629117,3320000,1180000
    ,0,25176994,18906123,27863999,16219117,17460097,7960649,2640000,1180000,0,27858037,20364531,3320000,1180000,0,26
    868088,19374581,27858037,20364531,18966034,17683697,1960000,1180000,0,17298735,14887436,1960000,1180000,0,190515
    78,16350279,18768735,16067436,13884578,18822987,2640000,1180000,0,16924578,19412987,16524578,19412987,14522867,2
    1354351,1960000,1180000,0,17282867,21649351,16482867,21649351,20956094,9582532,1960000,1180000,0,20556094,104675
    32,20956094,10467532,26987263,24229675,2640000,1180000,0,25987263,24524675,26987263,24524675,12556597,14580682,4
    680000,1180000,0,11347023,2956922,3320000,1180000,0,31657143,16995162,4000000,1180000,0,14584773,25851558,196000
    0,1180000,0,17951926,24130151,2640000,1180000,0,20874769,23847309,20591926,24130151,21942123,24727370,1960000,11
    80000,0,22922123,21727370,22922123,24727370,26389453,12272195,3320000,1180000,0,24268133,15573515,26389453,13452
    195,23037426,11600003,3320000,1180000,0,23645841,15325587,26191426,12780003,17460097,6771309,2640000,1180000,0,1
    2285097,6938968,3320000,1180000,0,16605097,7233968,15605097,7233968,17460097,5454627,3320000,1180000,0,17525843,
    4181931,3320000,1180000,0,15652266,2935782,3320000,1180000,0,16482266,5115782,16482266,4115782,9178057,4418957,4
    680000,1180000,0,15658057,5008957,13858057,5008957,29969299,23292792,2640000,1180000,0,31285779,19673468,4408000
    ,1180000,0,30685779,19732468,31285779,19732468,14574156,9457208,1960000,1180000,0,16044156,7857208,16044156,9457
    208,20384883,7183571,2640000,1180000,0,20516883,9563571,20516883,8363571,27032112,17646849,1960000,1180000,0,292
    74954,17364007,28992112,17646849,22162130,27148117,2640000,1180000,0,24670130,25748117,24670130,27148117,2481909
    1,27906558,1960000,1180000,0,25309091,26706558,25309091,27906558,10514987,19505390,1960000,1180000,0,15676039,13
    283857,1960000,1180000,0,4867857,13499779,4680000,1180000,0,6932701,24297597,3320000,1180000,0,13120195,1679000,
    1960000,1180000,0,9122273,5748766,4680000,1180000,0,17273442,26515000,1960000,1180000,0,27083617,26618682,264000
    0,1180000,0,24538033,24073098,27083617,26618682,27150931,25432554,1960000,1180000,0,26868088,25444711,27150931,2
    5727554,24876440,14761352,1960000,1180000,4500000,15995519,10728013,1960000,1180000,0
    """
}
