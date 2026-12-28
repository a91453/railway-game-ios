import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1285: the 3D map's trees in the wind and through the seasons
/// (`Map3DFoliage`, `Map3DSeason`): the rules, the numbers the shader holds
/// beside them, and the wiring of `Map3DShaders.metal` and
/// `Map3DMetalView.swift` read as text (Metal is not built on Linux, so
/// these say the wiring is whole, not that it draws).
final class Map3DFoliageTests: XCTestCase {
    private static let map3DDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func shader() throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
    }

    private func metalView() throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
    }

    /// The numbers of the shader's `constant <type> <name> = …;`.
    private func constant(_ name: String, in source: String) throws -> [Float] {
        let pattern = try NSRegularExpression(pattern: "constant float[234]? \(name) = ([^;]+);")
        let match = try XCTUnwrap(pattern.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)), name)
        let text = String(source[try XCTUnwrap(Range(match.range(at: 1), in: source))])
        return text.split(whereSeparator: { "{}, ".contains($0) }).compactMap { Float($0) }
    }

    /// The body of the shader's function that starts `head`.
    private func body(of head: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: head), head)
        let open = try XCTUnwrap(source.range(of: "{", range: start.upperBound..<source.endIndex))
        var depth = 0
        var index = open.lowerBound
        while index < source.endIndex {
            if source[index] == "{" { depth += 1 } else if source[index] == "}" {
                depth -= 1
                if depth == 0 { return String(source[open.lowerBound...index]) }
            }
            index = source.index(after: index)
        }
        XCTFail("no end of \(head)")
        return ""
    }

    private let kinds = Map3DFoliage.Kind.allCases
    private func day(_ month: Int, _ dayOfMonth: Int) -> Double {
        Double(Map3DSunPath.monthStarts[month - 1] + dayOfMonth - 1) + 0.5
    }

    // MARK: Which models

    /// Every vegetation model sways and turns, and nothing else is on the
    /// list: the same models decision 1233 clears from by the eye, with
    /// the same heights.
    func testTheTreesAreTheVegetationModels() {
        let heights = Map3DTrackClearance.vegetationModelHeights
        XCTAssertFalse(heights.isEmpty)
        XCTAssertEqual(Set(Map3DFoliage.models.keys), Set(heights.keys))
        for (index, model) in Map3DFoliage.models {
            XCTAssertEqual(model.height, heights[index])
            XCTAssertGreaterThanOrEqual(model.height, 1)
            XCTAssertTrue(model.crownFrom == Map3DFoliage.leavesByInstance || (0...0.7).contains(model.crownFrom))
        }
        let catalog = Map3DModelCatalog.standard
        let street = try? XCTUnwrap(catalog.index(of: Map3DProp.tree.modelName))
        XCTAssertEqual(street.flatMap { Map3DFoliage.models[$0]?.kind }, .broadleaf)
        XCTAssertEqual(street.flatMap { Map3DFoliage.models[$0]?.crownFrom }, Map3DFoliage.leavesByInstance,
                       "its leaves take the instance's colour, its trunk its own")
        XCTAssertEqual(Set(Map3DFoliage.models.values.map(\.kind)), Set(kinds), "every kind has a model")
        // A street light, a bench, a signal: no row, so the shader moves nothing.
        for name in [Map3DProp.lamp.modelName, Map3DProp.busStop.modelName, Map3DProp.signalGo.modelName] {
            let index = try? XCTUnwrap(catalog.index(of: name))
            XCTAssertNil(index.flatMap { Map3DFoliage.models[$0] }, name)
        }
    }

    // MARK: The seasons

    /// The year from the game's own date, every year the same, running on
    /// through each day and closing on itself.
    func testTheSeasonFollowsTheGamesDate() {
        let perDay = GameTime.secondsPerDay
        XCTAssertEqual(Map3DSeason(gameSecond: 0).yearDay, Double(Map3DSunPath.realDayOfYear(gameDay: 0) - 1), accuracy: 1e-9)
        XCTAssertEqual(Map3DSeason(gameSecond: perDay / 2).yearDay - Map3DSeason(gameSecond: 0).yearDay, 0.5, accuracy: 1e-9)
        for day in stride(from: Int64(0), to: 800, by: 37) {
            let season = Map3DSeason(gameSecond: day * perDay + perDay / 4)
            XCTAssertEqual(season.yearDay, Double(Map3DSunPath.realDayOfYear(gameDay: day) - 1) + 0.25, accuracy: 1e-9)
            XCTAssertTrue((0..<365).contains(season.yearDay))
        }
        XCTAssertEqual(Map3DSeason(yearDay: 365 + 12).yearDay, 12, accuracy: 1e-9)
        XCTAssertEqual(Map3DSeason(yearDay: -1).yearDay, 364, accuracy: 1e-9)
    }

    /// No colour changes at a step: a quarter of a day on, a crown has
    /// turned by next to nothing, on New Year's Eve as on any day.
    func testTheLeavesTurnWithoutAStep() {
        let leafGreen = SIMD3<Float>(0.44, 0.63, 0.35)
        for kind in kinds {
            var last = Map3DSeason.turned(leafGreen, by: Map3DSeason(yearDay: 0).tintRow(kind, strength: 1))
            var most: Float = 0
            for step in 1...(365 * 4) {
                let now = Map3DSeason.turned(leafGreen, by: Map3DSeason(yearDay: Double(step) / 4).tintRow(kind, strength: 1))
                let moved = now - last
                most = max(most, max(abs(moved.x), max(abs(moved.y), abs(moved.z))))
                last = now
            }
            XCTAssertLessThan(most, 0.012, "\(kind)")
            let eve = Map3DSeason(yearDay: 364.999).tintRow(kind, strength: 1), newYear = Map3DSeason(yearDay: 0).tintRow(kind, strength: 1)
            for index in 0..<4 { XCTAssertEqual(eve[index], newYear[index], accuracy: 1e-3, "\(kind)") }
        }
    }

    /// The cherry is modelled in blossom and shows it when the cherries
    /// are out (the weather agency's normals: in flower 22 and 27 March,
    /// in full bloom 31 March and 4 April), green in summer, bare in
    /// winter; the ginkgo is modelled gold and shows it late in November
    /// (turning 20 November), green in summer.
    func testTheCherryAndTheGinkgoKeepTheirWeeks() {
        for bloom in [day(3, 27), day(3, 31), day(4, 4), day(4, 7)] {
            XCTAssertEqual(Map3DSeason(yearDay: bloom).leaf(.sakura).share, 0, "the model's own blossom")
        }
        XCTAssertGreaterThan(Map3DSeason(yearDay: day(3, 5)).leaf(.sakura).share, 0.5, "bare before it flowers")
        let summerCherry = Map3DSeason(yearDay: day(7, 20)).leaf(.sakura)
        XCTAssertGreaterThan(summerCherry.share, 0.8)
        XCTAssertGreaterThan(summerCherry.colour.y, summerCherry.colour.x, "green")
        XCTAssertGreaterThan(summerCherry.colour.y, summerCherry.colour.z)
        let winterCherry = Map3DSeason(yearDay: day(1, 20)).leaf(.sakura)
        XCTAssertEqual(winterCherry.share, 0.7, accuracy: 0.02)
        XCTAssertEqual(winterCherry.colour.x, Float(0x95) / 255, accuracy: 0.01, "bare wood")

        for gold in [day(11, 14), day(11, 20), day(12, 5)] {
            XCTAssertEqual(Map3DSeason(yearDay: gold).leaf(.ginkgo).share, 0, "the model's own gold")
        }
        let summerGinkgo = Map3DSeason(yearDay: day(8, 1)).leaf(.ginkgo)
        XCTAssertEqual(summerGinkgo.share, 0.8, accuracy: 1e-4)
        XCTAssertGreaterThan(summerGinkgo.colour.y, summerGinkgo.colour.x, "green")
    }

    /// A broadleaf is modelled green, which is its summer: untouched from
    /// mid May to mid October, warmer in November, thin in winter, light
    /// green in April. A conifer hardly changes; a palm never.
    func testTheOtherTreesThroughTheYear() {
        for summer in [day(5, 20), day(7, 1), day(9, 30)] {
            XCTAssertEqual(Map3DSeason(yearDay: summer).leaf(.broadleaf).share, 0)
            XCTAssertEqual(Map3DSeason(yearDay: summer).tintRow(.broadleaf, strength: 1), [1, 1, 1, 0])
            XCTAssertEqual(Map3DSeason(yearDay: summer).leaf(.shrub).share, 0)
            XCTAssertEqual(Map3DSeason(yearDay: summer).leaf(.conifer).share, 0)
        }
        let autumn = Map3DSeason(yearDay: day(11, 22)).leaf(.broadleaf)
        XCTAssertGreaterThan(autumn.share, 0.5)
        XCTAssertGreaterThan(autumn.colour.x, autumn.colour.y, "orange, not green")
        XCTAssertGreaterThan(autumn.colour.y, autumn.colour.z)
        let spring = Map3DSeason(yearDay: day(4, 6)).leaf(.broadleaf)
        XCTAssertGreaterThan(spring.share, 0.3)
        XCTAssertGreaterThan(spring.colour.y, spring.colour.x, "a bud's light green")
        XCTAssertGreaterThan(Map3DSeason(yearDay: day(1, 31)).leaf(.broadleaf).share, 0.5)
        for step in 0..<365 {
            let season = Map3DSeason(yearDay: Double(step))
            XCTAssertLessThanOrEqual(season.leaf(.conifer).share, 0.12 + 1e-5)
            XCTAssertEqual(season.tintRow(.evergreen, strength: 1), [1, 1, 1, 0])
            XCTAssertLessThanOrEqual(season.leaf(.shrub).share, 0.3 + 1e-5, "a hedge is mostly evergreen")
        }
    }

    /// A map under snow keeps its trees as its own look made them, all
    /// year; Japan's maps show the seasons in full, Taiwan's and Hong
    /// Kong's less on the trees that are green all year there, the cherry
    /// and the ginkgo in full wherever they stand.
    func testWhichMapsTurn() {
        for kind in kinds {
            XCTAssertEqual(Map3DSeason.strength(region: .japan, snow: true, kind: kind), 0)
            XCTAssertEqual(Map3DSeason.strength(region: .finland, snow: true, kind: kind), 0)
        }
        XCTAssertEqual(Map3DSeason.strength(region: .japan, snow: false, kind: .broadleaf), 1)
        XCTAssertEqual(Map3DSeason.strength(region: .taiwan, snow: false, kind: .broadleaf), 0.5)
        XCTAssertEqual(Map3DSeason.strength(region: .hongKong, snow: false, kind: .broadleaf), 0.4)
        XCTAssertEqual(Map3DSeason.strength(region: .taiwan, snow: false, kind: .sakura), 1)
        XCTAssertEqual(Map3DSeason.strength(region: .hongKong, snow: false, kind: .ginkgo), 1)
        for step in stride(from: 0.0, to: 365, by: 5) {
            let table = Map3DFoliage.table(wind: 1, seconds: 3, season: Map3DSeason(yearDay: step), region: .japan, snow: true)
            XCTAssertEqual(table.count, Map3DFoliage.models.count)
            for row in table.values { XCTAssertEqual(Array(row[4..<8]), [1, 1, 1, 0], "under snow no crown is turned") }
        }
        let november = Map3DSeason(yearDay: day(11, 22))
        XCTAssertEqual(november.tintRow(.broadleaf, strength: 0.5)[3], november.tintRow(.broadleaf, strength: 1)[3] / 2, accuracy: 1e-6)
        XCTAssertEqual(november.tintRow(.broadleaf, strength: 0), [1, 1, 1, 0])
    }

    /// A turned leaf is as bright as it was, never brighter (the map is
    /// not washed out, and the track and the trains stand out as before),
    /// and stays a colour the screen can show.
    func testATurnedLeafIsNoBrighter() {
        let leaves: [SIMD3<Float>] = [SIMD3(0.44, 0.63, 0.35), SIMD3(0.30, 0.45, 0.25), SIMD3(0.96, 0.72, 0.80), SIMD3(0.85, 0.65, 0.24),
                                      SIMD3(0.2, 0.3, 0.2)]
        for kind in kinds {
            for step in stride(from: 0.0, to: 365, by: 1.5) {
                let row = Map3DSeason(yearDay: step).tintRow(kind, strength: 1)
                XCTAssertEqual(row.count, 4)
                XCTAssertTrue((0...1).contains(row[3]))
                XCTAssertLessThanOrEqual(row[0...2].max() ?? 0, Map3DSeason.brightestChannel)
                if row[3] > 0 {
                    XCTAssertLessThanOrEqual(Map3DSeason.brightness(SIMD3(row[0], row[1], row[2])), 1 + 1e-4, "taken to a brightness of 1")
                }
                for leaf in leaves {
                    let turned = Map3DSeason.turned(leaf, by: row)
                    XCTAssertLessThanOrEqual(Map3DSeason.brightness(turned), Map3DSeason.brightness(leaf) + 1e-4, "\(kind) day \(step)")
                    XCTAssertGreaterThanOrEqual(Map3DSeason.brightness(turned), Map3DSeason.brightness(leaf) * 0.8, "nor much darker")
                    XCTAssertLessThanOrEqual(max(turned.x, max(turned.y, turned.z)), 1.0001, "\(kind) day \(step)")
                    XCTAssertGreaterThanOrEqual(min(turned.x, min(turned.y, turned.z)), 0)
                    XCTAssertEqual(Map3DSeason.turned(leaf, by: row, leaf: 0), leaf, "a trunk is not turned")
                }
            }
        }
    }

    // MARK: The wind

    /// The foot of a tree stays where it stands and the top moves most: a
    /// breeze, 2 cm for each metre of the tree, inside a texel of the
    /// sun's shadow map, so the crown stays in the shadow drawn for it.
    func testTheFootStaysAndTheTopSways() throws {
        let model = Map3DFoliage.Model(kind: .broadleaf, height: 8, crownFrom: 0.3)
        var furthest: Float = 0
        for step in 0..<600 {
            let row = Map3DFoliage.rows(model, wind: 1, seconds: Double(step) * 0.1, season: Map3DSeason(yearDay: 180), region: .japan, snow: false)
            XCTAssertEqual(row.count, Map3DFoliage.uniformFloats)
            XCTAssertEqual(row[0], 0.16, accuracy: 1e-6)
            XCTAssertEqual(Array(row[2..<4]), [8, 0.3])
            let foot = Map3DFoliage.sway(height: 0, footX: 120, footZ: -340, row: row)
            XCTAssertEqual(foot.x, 0)
            XCTAssertEqual(foot.z, 0)
            let middle = Map3DFoliage.sway(height: 4, footX: 120, footZ: -340, row: row)
            let top = Map3DFoliage.sway(height: 8, across: (1.2, -0.7), footX: 120, footZ: -340, row: row)
            let reach = (top.x * top.x + top.z * top.z).squareRoot()
            furthest = max(furthest, reach)
            XCTAssertLessThanOrEqual((middle.x * middle.x + middle.z * middle.z).squareRoot(),
                                     0.16 * (0.25 * (1 + Map3DFoliage.gustShare) + 0.5 * Map3DFoliage.flutterShare) + 1e-5)
            // Above the model's height (a scaled instance's rounding) as the top.
            let over = Map3DFoliage.sway(height: 9, across: (1.2, -0.7), footX: 120, footZ: -340, row: row)
            XCTAssertEqual(over.x, top.x)
            XCTAssertEqual(over.z, top.z)
        }
        XCTAssertGreaterThan(furthest, 0.12, "it does move")
        XCTAssertLessThanOrEqual(furthest, 0.16 * (1 + Map3DFoliage.gustShare + Map3DFoliage.flutterShare) + 1e-5)
        let finestTexel = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 60, sun: Map3DPoint(0.4, 0.8, 0.3), size: 2_048)).texel
        XCTAssertLessThan(Map3DFoliage.topPerMetre * 8, finestTexel, "an 8 m tree's top, within a texel of its shadow")
        // A tree twice the size sways twice as far; a conifer less, a palm more.
        let row = Map3DFoliage.rows(model, wind: 1, seconds: 2.5, season: Map3DSeason(yearDay: 180), region: .japan, snow: false)
        let one = Map3DFoliage.sway(height: 8, footX: 5, footZ: 9, row: row), two = Map3DFoliage.sway(height: 8, footX: 5, footZ: 9, scale: 2, row: row)
        XCTAssertEqual(two.x, one.x * 2, accuracy: 1e-6)
        XCTAssertEqual(two.z, one.z * 2, accuracy: 1e-6)
        func top(_ kind: Map3DFoliage.Kind) -> Float {
            Map3DFoliage.rows(Map3DFoliage.Model(kind: kind, height: 8, crownFrom: 0), wind: 1, seconds: 0, season: Map3DSeason(yearDay: 0),
                              region: .japan, snow: false)[0]
        }
        XCTAssertLessThan(top(.conifer), top(.broadleaf))
        XCTAssertGreaterThan(top(.evergreen), top(.broadleaf))
        XCTAssertEqual(top(.sakura), top(.broadleaf))
    }

    /// The sway's clock closes on itself, so nothing jumps when it starts
    /// again, and stays exact however long the map has been open; the
    /// trees of a wood are not all at the same point of their sway.
    func testTheSwayRunsOnWithoutAJump() {
        let model = Map3DFoliage.Model(kind: .broadleaf, height: 10, crownFrom: 0.3)
        func top(_ seconds: Double, x: Float = 300, z: Float = 80) -> (x: Float, z: Float) {
            let row = Map3DFoliage.rows(model, wind: 1, seconds: seconds, season: Map3DSeason(yearDay: 100), region: .japan, snow: false)
            return Map3DFoliage.sway(height: 10, across: (0.4, 0.9), footX: x, footZ: z, row: row)
        }
        for turns in [1.0, 2, 1_000, 123_456] {
            let before = top(turns * Map3DFoliage.clockPeriod - 0.0005), after = top(turns * Map3DFoliage.clockPeriod + 0.0005)
            XCTAssertEqual(before.x, after.x, accuracy: 2e-3)
            XCTAssertEqual(before.z, after.z, accuracy: 2e-3)
            let whole = top(turns * Map3DFoliage.clockPeriod + 7.25), first = top(7.25)
            XCTAssertEqual(whole.x, first.x, accuracy: 2e-3, "the same a whole number of rounds later")
        }
        for seconds in [0.0, 59.99, 60, 86_400.5, 9_999_999.25] {
            let shown = Map3DFoliage.shaderSeconds(seconds)
            XCTAssertTrue((0..<Float(Map3DFoliage.clockPeriod)).contains(shown) || shown == Float(Map3DFoliage.clockPeriod), "\(seconds)")
        }
        XCTAssertEqual(Map3DFoliage.shaderSeconds(60 * 1_000 + 12.5), 12.5, accuracy: 1e-4)
        // A frame at 120 a second moves the top by a few millimetres at most.
        var most: Float = 0
        for frame in 0..<1_200 {
            let now = top(Double(frame) / 120), next = top(Double(frame + 1) / 120)
            most = max(most, abs(next.x - now.x), abs(next.z - now.z))
        }
        XCTAssertLessThan(most, 0.008)
        let here = top(4), there = top(4, x: 340, z: 95)
        XCTAssertNotEqual(here.x, there.x)
        for motion in [Map3DFoliage.swayTurns, Map3DFoliage.gustTurns, Map3DFoliage.flutterTurns] {
            XCTAssertEqual(motion, motion.rounded(), "a whole number of times round the clock")
        }
    }

    /// Paused, or with Reduce Motion, the trees come to rest upright over
    /// a little more than half a second, and start again as gently; a
    /// storm's wind is stronger than a clear day's.
    func testTheWindComesToRest() {
        var wind = Map3DFoliage.Wind()
        XCTAssertEqual(wind.shown, 1)
        XCTAssertEqual(Map3DFoliage.Wind(still: true).shown, 0)
        var last = wind.shown
        for _ in 0..<40 {
            wind.advance(still: true, elapsed: 1.0 / 60)
            XCTAssertLessThanOrEqual(wind.shown, last)
            XCTAssertLessThan(last - wind.shown, 0.05, "no step")
            last = wind.shown
        }
        XCTAssertEqual(wind.shown, 0, "at rest after \(Map3DFoliage.Wind.settleSeconds) s")
        let model = Map3DFoliage.Model(kind: .broadleaf, height: 8, crownFrom: 0.3)
        let still = Map3DFoliage.rows(model, wind: wind.shown * 2.5, seconds: 3, season: Map3DSeason(yearDay: 0), region: .japan, snow: false)
        XCTAssertEqual(still[0], 0)
        let top = Map3DFoliage.sway(height: 8, footX: 1, footZ: 2, row: still)
        XCTAssertEqual(top.x, 0)
        XCTAssertEqual(top.z, 0)
        for _ in 0..<40 { wind.advance(still: false, elapsed: 1.0 / 60) }
        XCTAssertEqual(wind.shown, 1)
        wind.advance(still: true, elapsed: 30)
        XCTAssertEqual(wind.shown, 0, "a long frame is a whole step at most")

        var weather = Map3DSurfaceWeather()
        weather.advance(to: 0, rain: .none, gameSecond: 0, paused: false, reduceMotion: false, drawnLooksDown: nil)
        XCTAssertEqual(weather.wind.shown, 1)
        for frame in 1...60 { weather.advance(to: Double(frame) / 60, rain: .none, gameSecond: 0, paused: true, reduceMotion: false, drawnLooksDown: nil) }
        XCTAssertEqual(weather.wind.shown, 0, "paused")
        for frame in 61...120 { weather.advance(to: Double(frame) / 60, rain: .none, gameSecond: 0, paused: false, reduceMotion: true, drawnLooksDown: nil) }
        XCTAssertEqual(weather.wind.shown, 0, "Reduce Motion")
        for frame in 121...180 { weather.advance(to: Double(frame) / 60, rain: .none, gameSecond: 0, paused: false, reduceMotion: false, drawnLooksDown: nil) }
        XCTAssertEqual(weather.wind.shown, 1)
        var opened = Map3DSurfaceWeather()
        opened.advance(to: 5, rain: .none, gameSecond: 0, paused: true, reduceMotion: false, drawnLooksDown: nil)
        XCTAssertEqual(opened.wind.shown, 0, "opened on a paused game, the trees are still from the first frame")

        let clear = Map3DRain.none.wind, rain = Map3DRain(MapWeather(sky: .rain)).wind
        let storm = Map3DRain(MapWeather(sky: .thunderstorm)).wind, typhoon = Map3DRain(MapWeather(sky: .typhoon)).wind
        XCTAssertEqual(clear, 1)
        XCTAssertLessThan(clear, rain)
        XCTAssertLessThan(rain, storm)
        XCTAssertLessThan(storm, typhoon)
        XCTAssertLessThanOrEqual(typhoon, 2.5, "a typhoon's 8 m tree moves 40 cm at its top, not more")
    }

    // MARK: What the shader reads

    /// Only a draw of trees carries the rows: the frame's own are 0 (so
    /// the buildings, the platforms, the trains and the signals do not
    /// move), a tree's fill the two rows and nothing else, and decision
    /// 1233's last row is set as before.
    func testOnlyADrawOfTreesCarriesTheRows() {
        let frame = (0..<172).map { Float($0) + 0.5 }
        XCTAssertEqual(Map3DFoliage.uniforms(frame, nearTree: nil, foliage: nil), frame)
        let rows: [Float] = [0.16, 3, 8, 0.3, 1.2, 0.9, 0.4, 0.6]
        let tree = Map3DFoliage.uniforms(frame, nearTree: nil, foliage: rows)
        XCTAssertEqual(Array(tree[148..<156]), rows)
        XCTAssertEqual(Array(tree[..<148]), Array(frame[..<148]))
        XCTAssertEqual(Array(tree[156...]), Array(frame[156...]))
        let near = Map3DFoliage.uniforms(frame, nearTree: Map3DCamera.nearTreeRow(height: 9), foliage: rows)
        XCTAssertEqual(Array(near[168...]), Map3DCamera.nearTreeRow(height: 9))
        XCTAssertEqual(Array(near[..<168]), Array(tree[..<168]))
        XCTAssertEqual(Map3DFoliage.uniforms(frame, nearTree: [1, 2], foliage: [1, 2, 3]), frame, "a row of the wrong length changes nothing")
        XCTAssertEqual(Map3DFoliage.uniformOffset, 148)
        XCTAssertEqual(Array(Map3DSurfaceWeather().rows(mapDrawn: true)[4...]), [Float](repeating: 0, count: 8), "the frame's own: no tree")
    }

    /// The uniforms' three new rows stand where the rules count them:
    /// after the sun's, before the colour grade.
    func testTheUniformsRows() throws {
        let source = try shader()
        let start = try XCTUnwrap(source.range(of: "struct Map3DUniforms {"))
        let end = try XCTUnwrap(source.range(of: "};", range: start.upperBound..<source.endIndex))
        let fields = source[start.upperBound..<end.lowerBound].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("float4") }
        var offsets: [String: Int] = [:]
        var floats = 0
        for field in fields {
            offsets[field] = floats
            floats += field.hasPrefix("float4x4") ? 16 : field.contains("[16]") ? 64 : 4
        }
        XCTAssertEqual(floats, 192)
        XCTAssertEqual(offsets["float4 sunShadow;"], 140)
        XCTAssertEqual(offsets["float4 surface;"], Map3DSurfaceWeather.uniformOffset)
        XCTAssertEqual(offsets["float4 foliage;"], Map3DFoliage.uniformOffset)
        XCTAssertEqual(offsets["float4 leafTint;"], Map3DFoliage.uniformOffset + 4)
        XCTAssertEqual(offsets["float4 colourGrade;"], 156)
        XCTAssertEqual(offsets["float4 inkOutline;"], 168)
        XCTAssertEqual(offsets["float4 inkColour;"], 172)
        XCTAssertEqual(offsets["float4 clayOverview;"], Map3DClayOverviewConfig.uniformOffset)
        XCTAssertEqual(offsets["float4 trackSpeed;"], Map3DSpeedSense.uniformOffset)
        XCTAssertEqual(offsets["float4 streetLamp;"], Map3DStreetLight.uniformOffset)
        XCTAssertEqual(offsets["float4 nearTree;"], 188)
        XCTAssertEqual(Map3DSurfaceWeather.uniformOffset + 4, Map3DFoliage.uniformOffset)
        XCTAssertEqual(Map3DSurfaceWeather().rows(mapDrawn: false).count, 12)
        // What the view writes before them comes to the same count.
        let before = 16 + 8 * 4 + Map3DLighting.nightWindowRows.count
            + Map3DReflection.rows(sky: Map3DSky(Map3DLighting(minute: 720)), sunLight: SIMD3(1, 1, 1), quality: .automatic, seconds: 0,
                                   reduceMotion: false).count
            + Map3DSunShadow.rows(nil, lighting: Map3DLighting(minute: 720)).count
        XCTAssertEqual(before, Map3DSurfaceWeather.uniformOffset)
    }

    /// The shader holds the same numbers as the rules.
    func testTheShaderHoldsTheSameNumbers() throws {
        let source = try shader()
        XCTAssertEqual(try constant("foliageClock", in: source), [Float(Map3DFoliage.clockPeriod)])
        XCTAssertEqual(try constant("foliageTurns", in: source), [Map3DFoliage.swayTurns, Map3DFoliage.gustTurns, Map3DFoliage.flutterTurns])
        XCTAssertEqual(try constant("foliageGust", in: source), [Map3DFoliage.gustShare])
        XCTAssertEqual(try constant("foliageFlutter", in: source), [Map3DFoliage.flutterShare])
        XCTAssertEqual(try constant("foliageWind", in: source), [Map3DFoliage.windWay.x, Map3DFoliage.windWay.z])
        XCTAssertEqual(try constant("foliagePhaseRuns", in: source), [Map3DFoliage.phaseRuns.x, Map3DFoliage.phaseRuns.z])
        let way = Map3DFoliage.windWay
        XCTAssertEqual((way.x * way.x + way.z * way.z).squareRoot(), 1, accuracy: 1e-6, "one metre long")
        // The sums the tests' Swift mirrors.
        let vertex = try body(of: "vertex Map3DVertexOut map3dInstancedVertex(", in: source)
        for line in [
            "float up = saturate(in.position.z / uniforms.foliage.z);",
            "leaf = in.color.a < 0.5 ? 1.0 : smoothstep(uniforms.foliage.w, uniforms.foliage.w + 0.25, up);",
            "float phase = fract(dot(stands.xz, foliagePhaseRuns)) * 2.0 * M_PI_F;",
            "float lean = sin(t * foliageTurns.x + phase) + foliageGust * sin(t * foliageTurns.y + phase * 1.6);",
            "float tremble = sin(t * foliageTurns.z + phase * 3.1 + in.position.x * 2.3 + in.position.y * 1.9) * up * foliageFlutter;",
            "float reach = uniforms.foliage.x * length(float3(car.c0));",
            "world.xz += (foliageWind * (lean * up * up) + float2(-foliageWind.y, foliageWind.x) * tremble) * reach;",
            "float3 turned = uniforms.leafTint.rgb * dot(rgb, float3(0.2126, 0.7152, 0.0722));",
            "turned /= max(1.0, max(turned.r, max(turned.g, turned.b)));",
            "rgb = mix(rgb, turned, uniforms.leafTint.a * leaf);",
        ] {
            XCTAssertTrue(vertex.contains(line), line)
        }
    }

    /// The sway and the tint are in the one vertex function that draws
    /// street furniture, behind the trees' own row, before decision 1233's
    /// clearing and the one place the vertex is put on the screen; no
    /// other function reads the rows; the instances and the vertices are
    /// laid out as they were.
    func testOnlyTheTreesMoveInTheShader() throws {
        let source = try shader()
        let vertex = try body(of: "vertex Map3DVertexOut map3dInstancedVertex(", in: source)
        let guarded = try XCTUnwrap(vertex.range(of: "if (uniforms.foliage.z > 0.0) {"))
        let still = try XCTUnwrap(vertex.range(of: "if (uniforms.foliage.x > 0.0) {"))
        let sway = try XCTUnwrap(vertex.range(of: "world.xz += "))
        let cleared = try XCTUnwrap(vertex.range(of: "if (uniforms.nearTree.y > 0.0) {"))
        let placed = try XCTUnwrap(vertex.range(of: "out.position = map3dClip(uniforms, world);"))
        let tint = try XCTUnwrap(vertex.range(of: "if (uniforms.leafTint.a > 0.0 && leaf > 0.0) {"))
        XCTAssertLessThan(guarded.lowerBound, still.lowerBound)
        XCTAssertLessThan(still.lowerBound, sway.lowerBound)
        XCTAssertLessThan(sway.lowerBound, cleared.lowerBound, "a tree by the eye is drawn in after it has swayed")
        XCTAssertLessThan(cleared.lowerBound, placed.lowerBound)
        XCTAssertLessThan(placed.lowerBound, tint.lowerBound)
        XCTAssertEqual(vertex.components(separatedBy: "world.xz += ").count - 1, 1)
        XCTAssertTrue(vertex.contains("float leaf = 0.0;"), "no leaf unless the draw is of trees")
        XCTAssertEqual(source.components(separatedBy: "uniforms.foliage").count - 1, vertex.components(separatedBy: "uniforms.foliage").count - 1,
                       "no other function reads the trees' row")
        XCTAssertEqual(source.components(separatedBy: "uniforms.leafTint").count - 1, vertex.components(separatedBy: "uniforms.leafTint").count - 1)
        XCTAssertEqual(source.components(separatedBy: "world.xz += ").count - 1, 1)
        // The sun's map draws the trees at rest (their shadows do not sway).
        let sunDepth = try body(of: "vertex float4 map3dSunDepthInstancedVertex(", in: source)
        XCTAssertFalse(sunDepth.contains("foliage"))
        XCTAssertTrue(source.contains("""
        struct Map3DPackedVertexIn {
            float3 position [[attribute(0)]];
            float2 octNormal [[attribute(1)]];
            float4 color [[attribute(2)]];
            float2 uv [[attribute(3)]];
            short layer [[attribute(4)]];
        };
        """))
    }

    /// The Metal view works the rows out once a frame from the game's own
    /// clock and weather, still when paused or with Reduce Motion, and
    /// hands each draw of trees its own without reallocating per frame or draw.
    func testTheViewHandsEachTreeItsRows() throws {
        let view = try metalView()
        for line in [
            "private var surfaceWeather = Map3DSurfaceWeather()",
            "private var drawUniformScratch: [Float] = []",
            "let stillTrees = reduceMotion || UIAccessibility.isReduceMotionEnabled",
            "surfaceWeather.advance(to: start, rain: rain, gameSecond: signalClock?.second, paused: signalClock?.paused ?? framePacingPaused,",
            "reduceMotion: stillTrees, drawnLooksDown: sunDrawn.map { Map3DShelter.looksDown($0) }, nightOverhead: nightOverhead)",
            "Map3DFoliage.updateTable(&foliageRows, wind: surfaceWeather.wind.shown * rain.wind, seconds: start,",
            "season: Map3DSeason(gameSecond: signalClock?.second ?? 0),",
            "region: signalClock?.region ?? .taiwan, snow: rain.snow)",
            "let row = foliageRows[draw.model]",
            "if tall != treesTall || row != treesRow {",
            "Map3DFoliage.writeUniforms(into: &drawUniformScratch, base: uniforms, nearTree: tall.map { Map3DCamera.nearTreeRow(height: $0) }, foliage: row)",
            "bindVertexUniforms(drawUniformScratch)",
            "if treesTall != nil { bindVertexUniforms(uniforms) } else if treesRow != nil { bindVertexUniforms(uniforms) }",
        ] {
            XCTAssertTrue(view.contains(line), line)
        }
        let bound = try XCTUnwrap(view.range(of: "let row = foliageRows[draw.model]"))
        let restored = try XCTUnwrap(view.range(of: "if treesTall != nil { bindVertexUniforms(uniforms) }"))
        XCTAssertLessThan(bound.lowerBound, restored.lowerBound, "the draws after the trees are not trees")
    }

    /// Decision 1295: in-place `updateTable` and `writeUniforms` produce the
    /// exact same floats as `table` and `uniforms` while reusing storage.
    func testInPlaceTableAndUniformsMatchValueCopies() {
        var table: [Int: [Float]] = [:]
        let seasonA = Map3DSeason(yearDay: 100)
        let seasonB = Map3DSeason(yearDay: 310)
        Map3DFoliage.updateTable(&table, wind: 0.7, seconds: 12.5, season: seasonA, region: .japan, snow: false)
        XCTAssertEqual(table, Map3DFoliage.table(wind: 0.7, seconds: 12.5, season: seasonA, region: .japan, snow: false))
        Map3DFoliage.updateTable(&table, wind: 1.4, seconds: 33.25, season: seasonB, region: .taiwan, snow: false)
        XCTAssertEqual(table, Map3DFoliage.table(wind: 1.4, seconds: 33.25, season: seasonB, region: .taiwan, snow: false))

        let base = [Float](repeating: 0.25, count: Map3DFoliage.uniformOffset + Map3DFoliage.uniformFloats + 8)
        let nearTree: [Float] = [1, 2, 3, 4]
        let sampleRow = table.values.first
        var scratch: [Float] = []
        Map3DFoliage.writeUniforms(into: &scratch, base: base, nearTree: nearTree, foliage: sampleRow)
        XCTAssertEqual(scratch, Map3DFoliage.uniforms(base, nearTree: nearTree, foliage: sampleRow))
        let warmedCapacity = scratch.capacity
        Map3DFoliage.writeUniforms(into: &scratch, base: base, nearTree: nil, foliage: sampleRow)
        XCTAssertEqual(scratch, Map3DFoliage.uniforms(base, nearTree: nil, foliage: sampleRow))
        XCTAssertGreaterThanOrEqual(scratch.capacity, warmedCapacity)
    }
}
