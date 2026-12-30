import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1706: in the colour-blind-safe palette no two lines of one map
/// share a colour while eight are free (``LinePalette/distinctSafeColors(for:)``),
/// a line hard to tell from the light map's track has a dark edge
/// (``LinePalette/needsTrackContrastOutline(rgb:against:)``), the system's
/// Differentiate Without Colour turns the safe palette on
/// (``LinePalette/effective(differentiateWithoutColor:)``), and the 3D
/// build bar's round buttons take a 44 pt finger.
final class ColorBlindRouteContrastTests: XCTestCase {
    // MARK: - CIEDE2000 and the track's edge

    func testCIEDE2000IsSymmetricAndZeroForOneColour() {
        for (a, b) in [(0x16A085, 0x10917F), (0xE4002B, 0x0072B2), (0xFFFFFF, 0x000000), (0x808080, 0x10917F)] {
            XCTAssertEqual(LinePalette.ciede2000(rgbA: a, rgbB: b), LinePalette.ciede2000(rgbA: b, rgbB: a), accuracy: 1e-9)
        }
        for colour in LinePalette.safeColors + [0x000000, 0xFFFFFF, 0x10917F] {
            XCTAssertEqual(LinePalette.ciede2000(rgbA: colour, rgbB: colour), 0, accuracy: 1e-9)
        }
        // Black and white: 100 in L* alone.
        XCTAssertEqual(LinePalette.ciede2000(rgbA: 0x000000, rgbB: 0xFFFFFF), 100, accuracy: 0.01)
    }

    func testLinesCloseToTheLightTrackHaveAnEdge() {
        XCTAssertEqual(LinePalette.lightTrackRGB, 0x10917F)
        // The Southlink Line's teal and the Keihan Main Line's green.
        let southlink = LinePalette.ciede2000(rgbA: 0x16A085, rgbB: 0x10917F)
        let keihan = LinePalette.ciede2000(rgbA: 0x008C60, rgbB: 0x10917F)
        XCTAssertEqual(southlink, 5.5, accuracy: 0.05)
        XCTAssertEqual(keihan, 8.61, accuracy: 0.05)
        XCTAssertLessThan(southlink, 10)
        XCTAssertLessThan(keihan, 10)
        XCTAssertTrue(LinePalette.needsTrackContrastOutline(rgb: 0x16A085))
        XCTAssertTrue(LinePalette.needsTrackContrastOutline(rgb: 0x008C60))
        // Kaohsiung's red line and the Pingtung Line stand apart.
        XCTAssertGreaterThan(LinePalette.ciede2000(rgbA: 0xE4002B, rgbB: 0x10917F), 20)
        XCTAssertFalse(LinePalette.needsTrackContrastOutline(rgb: 0xE4002B))
        XCTAssertFalse(LinePalette.needsTrackContrastOutline(rgb: 0xC0392B))
        XCTAssertFalse(LinePalette.needsTrackContrastOutline(rgb: 0x3AA76D, against: 0x10917F))
        XCTAssertTrue(LinePalette.needsTrackContrastOutline(rgb: 0x10917F))
    }

    // MARK: - No two lines in one safe colour

    private func assertDistinct(_ colours: [Int], _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Set(colours).count, colours.count, message, file: file, line: line)
        XCTAssertTrue(colours.allSatisfy(LinePalette.safeColors.contains), "only safe colours: \(message)", file: file, line: line)
    }

    func testKaohsiungsLinesTakeFourColours() {
        // Red line, the Western Line's south, orange line, high-speed rail.
        let lines = [0xE4002B, 0xC0392B, 0xF8981D, 0xE85D0D]
        XCTAssertEqual(Set(lines.map(LinePalette.safeColor(for:))).count, 2, "two pairs fell together before")
        let colours = LinePalette.colourBlindSafe.distinctSafeColors(for: lines)
        assertDistinct(colours, "Kaohsiung")
        XCTAssertEqual(colours[0], 0xD55E00, "the first red keeps vermillion")
        XCTAssertEqual(colours[2], 0xE69F00, "the first orange keeps orange")
    }

    func testTaichungsLinesTakeFourColours() {
        // Green line, Coast Line, Mountain Line, high-speed rail.
        let lines = [0x79BB29, 0x3AA76D, 0xE8792B, 0xE85D0D]
        XCTAssertEqual(Set(lines.map(LinePalette.safeColor(for:))).count, 2)
        assertDistinct(LinePalette.colourBlindSafe.distinctSafeColors(for: lines), "Taichung")
    }

    func testSixKeihanshinBluesTakeSixColours() {
        let blues = [0x0065AF, 0x0073BC, 0x0072BC, 0x0068B7, 0x1E5FAF, 0x0081C6]
        XCTAssertEqual(Set(blues.map(LinePalette.safeColor(for:))), [0x0072B2], "all six fell to one blue before")
        let colours = LinePalette.colourBlindSafe.distinctSafeColors(for: blues)
        assertDistinct(colours, "Keihanshin")
        XCTAssertEqual(colours[0], 0x0072B2)
    }

    func testPastEightTheColoursAreSharedEvenly() {
        let lines = Array(repeating: 0x0072BC, count: 11)
        let colours = LinePalette.colourBlindSafe.distinctSafeColors(for: lines)
        assertDistinct(Array(colours.prefix(8)), "the first eight")
        let uses = Dictionary(grouping: colours, by: { $0 }).mapValues(\.count)
        XCTAssertEqual(uses.count, 8)
        XCTAssertLessThanOrEqual(uses.values.max()! - uses.values.min()!, 1)
    }

    func testTheStandardPaletteKeepsEachLinesOwnColour() {
        let lines = [(id: "1", rgb: 0xE4002B), (id: "2", rgb: 0xC0392B), (id: "3", rgb: 0x0072BC)]
        XCTAssertEqual(LinePalette.standard.distinctSafeColors(for: lines), [0xE4002B, 0xC0392B, 0x0072BC])
        XCTAssertEqual(LinePalette.standard.distinctSafeColors(for: [0x123456, 0x123456]), [0x123456, 0x123456])
    }

    func testTheSameLinesInTheSameOrderGiveTheSameColours() {
        let lines = [(id: "a", rgb: 0x79BB29), (id: "b", rgb: 0x3AA76D), (id: "c", rgb: 0x0065AF), (id: "d", rgb: 0x0073BC)]
        let first = LinePalette.colourBlindSafe.distinctSafeColors(for: lines)
        for _ in 0..<5 {
            XCTAssertEqual(LinePalette.colourBlindSafe.distinctSafeColors(for: lines), first)
        }
        // The first of two lines of one colour keeps it, in either order.
        let reversed = LinePalette.colourBlindSafe.distinctSafeColors(for: Array(lines.reversed()))
        XCTAssertEqual(reversed[2], 0x009E73)
        XCTAssertEqual(first[0], 0x009E73)
    }

    func testALineAloneKeepsItsNearestSafeColour() {
        for rgb in LineColor.presets.map(\.rgb) + LineBadge.automaticColors {
            XCTAssertEqual(LinePalette.colourBlindSafe.distinctSafeColors(for: [rgb]), [LinePalette.safeColor(for: rgb)])
        }
        // The app's six own colours were six apart already and stay so.
        XCTAssertEqual(LinePalette.colourBlindSafe.distinctSafeColors(for: LineBadge.automaticColors),
                       LineBadge.automaticColors.map(LinePalette.safeColor(for:)))
    }

    func testDifferentiateWithoutColourTurnsTheSafePaletteOn() {
        XCTAssertEqual(LinePalette.standard.effective(differentiateWithoutColor: true), .colourBlindSafe)
        XCTAssertEqual(LinePalette.colourBlindSafe.effective(differentiateWithoutColor: true), .colourBlindSafe)
        XCTAssertEqual(LinePalette.standard.effective(differentiateWithoutColor: false), .standard)
        XCTAssertEqual(LinePalette.colourBlindSafe.effective(differentiateWithoutColor: false), .colourBlindSafe)
    }

    // MARK: - The world's lines and the 3D bands

    private func makeWorld() throws -> (GameWorld, west: StationID, middle: StationID, east: StationID) {
        var world = try GamePresentationTests.makeWorld(width: 16_384, height: 6_144, balance: 1_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 15_360, y: 3_072))
        try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 2_560, y: 3_584)).id
        let middle = try world.buildStation(named: "Middle", at: PlanPoint(x: 7_168, y: 3_584)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 12_800, y: 3_584)).id
        try world.addTrackPlatform(west, on: .edge(1), from: 1_024, to: 5_120)
        try world.addTrackPlatform(middle, on: .edge(1), from: 5_632, to: 7_680)
        try world.addTrackPlatform(east, on: .edge(1), from: 9_216, to: 13_312)
        return (world, west, middle, east)
    }

    func testTwoRedLinesBandsAreTwoColoursInTheSafePalette() throws {
        var (world, west, middle, east) = try makeWorld()
        let long = try world.createLine(named: "Red", stops: [west, east]).id
        let short = try world.createLine(named: "Western", stops: [middle, east]).id
        try world.setLineColor(long, to: try XCTUnwrap(LineColor(rgb: 0xE4002B)))
        try world.setLineColor(short, to: try XCTUnwrap(LineColor(rgb: 0xC0392B)))

        XCTAssertEqual(Map3DLineBands(world: world, palette: .standard).bands.map(\.rgb), [0xE4002B, 0xC0392B])
        let safe = Map3DLineBands(world: world, palette: .colourBlindSafe).bands.map(\.rgb)
        XCTAssertEqual(safe.count, 2)
        XCTAssertEqual(safe[0], 0xD55E00, "the first red keeps vermillion")
        XCTAssertNotEqual(safe[0], safe[1], "no longer one vermillion")
        // The same from the lines' stretches alone, and as the 2D map draws them.
        XCTAssertEqual(Map3DLineBands(lines: LineMap(world: world), palette: .colourBlindSafe).bands.map(\.rgb), safe)
        let colours = LinePalette.colourBlindSafe.distinctSafeColors(for: world.lines)
        XCTAssertEqual([colours[long], colours[short]], safe)
        XCTAssertTrue(LinePalette.standard.distinctSafeColors(for: world.lines).values.contains(0xE4002B))
    }

    // MARK: - The app's source (no Linux test can build it)

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    func testTheMapsReadDifferentiateWithoutColour() throws {
        for path in ["RailwayGameApp/Views/MapView.swift", "RailwayGameApp/Views/Map3D/Map3DPreviewScreen.swift"] {
            let text = try source(path)
            XCTAssertTrue(text.contains("@Environment(\\.accessibilityDifferentiateWithoutColor)"), path)
            XCTAssertTrue(text.contains("effective(differentiateWithoutColor: differentiateWithoutColor)"), path)
        }
        let art = try source("RailwayGameApp/Views/MapArt.swift")
        // Decision 1751: the track check is now part of the light map's casing.
        XCTAssertTrue(art.contains("LineBadge.needsLightMapContrastCasing(rgb:"))
        // Decision 2452: and the lines' colours are the shared ones.
        XCTAssertTrue(art.contains("palette.mapColours(for: world.lines)"))
    }

    func testTheBuildBarsRoundButtonsTakeAFinger() throws {
        let text = try source("RailwayGameApp/Views/Map3D/Map3DOverlayViews.swift")
        let start = try XCTUnwrap(text.range(of: "struct Map3DBuildBar: View {"))
        let bar = String(text[start.lowerBound...])
        XCTAssertTrue(bar.contains("@Environment(\\.dynamicTypeSize)"))
        XCTAssertTrue(bar.contains("dynamicTypeSize.isAccessibilitySize"))
        let lines = bar.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        for (index, line) in lines.enumerated() where line == ".frame(width: 34, height: 34)" || line == ".frame(width: 30, height: 30)" {
            let next = lines[(index + 1)..<min(index + 4, lines.count)]
            XCTAssertTrue(next.contains(".frame(minWidth: 44, minHeight: 44)"), "line \(index): a round button without a 44 pt finger")
        }
        XCTAssertGreaterThanOrEqual(lines.filter { $0 == ".frame(minWidth: 44, minHeight: 44)" }.count, 7)
    }
}
