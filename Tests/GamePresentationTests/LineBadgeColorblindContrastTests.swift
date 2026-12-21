import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1751: the colour-blind-safe palette gives the lines of one map
/// distinct colours taken by line ID, whatever order they come in
/// (``LinePalette/distinctSafeColors(byLine:)``), and a line faint on the
/// light map, against its ground or its track, gets a dark edge
/// (``LineBadge/needsLightMapContrastCasing(rgb:)``).
final class LineBadgeColorblindContrastTests: XCTestCase {
    private func ids(_ colours: [Int]) -> [LineID: Int] {
        Dictionary(uniqueKeysWithValues: colours.enumerated().map { (LineID(rawValue: $0.offset + 1), $0.element) })
    }

    private func assertDistinctSafe(_ colours: [LineID: Int], _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Set(colours.values).count, colours.count, message, file: file, line: line)
        XCTAssertTrue(colours.values.allSatisfy(LinePalette.safeColors.contains), message, file: file, line: line)
    }

    // MARK: - One map, distinct safe colours

    func testKaohsiungsFourLinesAreFourColours() {
        // Red line, Western Line south, orange line, high-speed rail.
        let own = ids([0xE4002B, 0xC0392B, 0xF8981D, 0xE85D0D])
        let safe = LinePalette.colourBlindSafe.distinctSafeColors(byLine: own)
        assertDistinctSafe(safe, "Kaohsiung")
        XCTAssertEqual(safe[LineID(rawValue: 1)], 0xD55E00, "the red line keeps vermillion")
        XCTAssertEqual(safe[LineID(rawValue: 3)], 0xE69F00, "the orange line keeps orange")
    }

    func testTaichungsFourLinesAreFourColours() {
        // Green line, Coast Line, Mountain Line, high-speed rail.
        let safe = LinePalette.colourBlindSafe.distinctSafeColors(byLine: ids([0x79BB29, 0x3AA76D, 0xE8792B, 0xE85D0D]))
        assertDistinctSafe(safe, "Taichung")
        XCTAssertEqual(safe[LineID(rawValue: 1)], 0x009E73, "the green line keeps bluish green")
    }

    func testKansaisLinesTakeAllEightColoursBeforeAnyIsShared() {
        // Six blues, four greens, Kintetsu's and Midosuji's reds.
        let kansai = [0x0065AF, 0x0073BC, 0x0072BC, 0x0068B7, 0x1E5FAF, 0x0081C6,
                      0x008C60, 0x00A040, 0x3AA76D, 0x00A88F, 0xE4002B, 0xD8262C]
        // Any eight of them are eight colours.
        let eight = LinePalette.colourBlindSafe.distinctSafeColors(byLine: ids(Array(kansai.prefix(8))))
        assertDistinctSafe(eight, "eight lines")
        XCTAssertEqual(Set(eight.values), Set(LinePalette.safeColors))
        let safe = LinePalette.colourBlindSafe.distinctSafeColors(byLine: ids(kansai))
        let uses = Dictionary(grouping: safe.values, by: { $0 }).mapValues(\.count)
        XCTAssertEqual(uses.count, 8)
        XCTAssertLessThanOrEqual(uses.values.max()! - uses.values.min()!, 1, "past eight, shared evenly")
    }

    func testTheOrderTheLinesComeInDoesNotMatter() throws {
        var world = try GamePresentationTests.makeWorld(width: 16_384, height: 6_144, balance: 1_000_000)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 2_560, y: 3_584)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 12_800, y: 3_584)).id
        for rgb in [0xE4002B, 0xC0392B, 0xF8981D, 0xE85D0D] {
            let line = try world.createLine(named: "L", stops: [a, b]).id
            try world.setLineColor(line, to: try XCTUnwrap(LineColor(rgb: rgb)))
        }
        let inOrder = LinePalette.colourBlindSafe.distinctSafeColors(for: world.lines)
        XCTAssertEqual(LinePalette.colourBlindSafe.distinctSafeColors(for: Array(world.lines.reversed())), inOrder)
        XCTAssertEqual(LinePalette.colourBlindSafe.distinctSafeColors(for: [world.lines[2], world.lines[0], world.lines[3], world.lines[1]]), inOrder)
        assertDistinctSafe(inOrder, "the world's lines")
        // The small map gives each line the big map's colour.
        XCTAssertEqual(MiniMap(world: world).lineColours(palette: .colourBlindSafe), inOrder)
        XCTAssertEqual(MiniMap(world: world).lineColours(palette: .standard), [:])
        // A single line keeps the safe colour it always had.
        XCTAssertEqual(LinePalette.safeColor(for: 0xC0392B), 0xD55E00)
    }

    // MARK: - The light map's dark edge

    func testFaintLinesOnTheLightMapGetAnEdge() {
        let faint = [
            0xFFDB00, // Taipei Circular
            0xF8981D, // Kaohsiung orange line
            0x77C043, // Kaohsiung Circular light rail
            0x79BB29, // Taichung green line
            0xB6BD00, // Hong Kong South Island
            0x16A085, // South-Link Line, on the teal track
            0x008C60, // Keihan Main Line, on the teal track
        ]
        for rgb in faint {
            XCTAssertTrue(LineBadge.needsLightMapContrastCasing(rgb: rgb), String(rgb, radix: 16))
        }
        for rgb in [0x003399, 0x8E44AD, 0xE4002B, 0x0070BD, 0xC0392B] {
            XCTAssertFalse(LineBadge.needsLightMapContrastCasing(rgb: rgb), String(rgb, radix: 16))
        }
    }

    func testWCAGContrast() {
        XCTAssertEqual(LineBadge.contrastRatio(0x000000, 0xFFFFFF), 21, accuracy: 1e-9)
        XCTAssertEqual(LineBadge.contrastRatio(0x123456, 0x123456), 1, accuracy: 1e-9)
        XCTAssertEqual(LineBadge.contrastRatio(0xFFDB00, LineBadge.lightLandRGB), LineBadge.contrastRatio(LineBadge.lightLandRGB, 0xFFDB00), accuracy: 1e-12)
        XCTAssertEqual(LineBadge.contrastRatio(0xFFDB00, LineBadge.lightLandRGB), 1.18, accuracy: 0.01)
        XCTAssertEqual(LineBadge.contrastRatio(0xF8981D, LineBadge.lightLandRGB), 1.91, accuracy: 0.01)
        XCTAssertEqual(LineBadge.contrastRatio(0x003399, LineBadge.lightLandRGB), 9.38, accuracy: 0.01)
    }
}
