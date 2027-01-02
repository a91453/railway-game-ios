import Foundation
import XCTest
@testable import GamePresentation

/// Decisions 2572 and 2607: with Reduce Transparency or Increase Contrast on,
/// every word over the map reads at 4.5:1 on the whitest and the blackest map, as the Android app's `AlongThemeContrastTest` holds its
/// high contrast glass. The app's colours are read from `Theme.swift` and `Palette.swift` as
/// text (the app's target does not build on Linux).
final class MapSurfaceContrastTests: XCTestCase {
    private typealias Pair = (light: Int, dark: Int)
    private static let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    /// Each `static let name = maker(light: 0x…, dark: 0x…)`, and the tint.
    private func colours(_ file: String, maker: String) throws -> [String: Pair] {
        let text = try source(file)
        let pattern = try NSRegularExpression(pattern: #"static let (\w+) = "# + maker + #"\(light: 0x([0-9A-F]{6}), dark: 0x([0-9A-F]{6})\)"#)
        var found: [String: Pair] = ["primary": (0x0D766A, 0x45D3C0)]
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let part = { (index: Int) in String(text[Range(match.range(at: index), in: text)!]) }
            found[part(1)] = (Int(part(2), radix: 16)!, Int(part(3), radix: 16)!)
        }
        return found
    }

    private func check(_ ink: Pair, _ grounds: (light: [Int], dark: [Int]), _ what: String) {
        for (look, ink, grounds) in [("light", ink.light, grounds.light), ("dark", ink.dark, grounds.dark)] {
            let ratio = MapSurfaceContrast.lowest(ink, on: grounds)
            XCTAssertGreaterThanOrEqual(ratio, MapSurfaceContrast.textMinimum, "\(what), \(look): \(ratio)")
        }
    }

    private func veiled(_ panel: Pair) -> (light: [Int], dark: [Int]) {
        (MapSurfaceContrast.grounds(panel: panel.light), MapSurfaceContrast.grounds(panel: panel.dark))
    }

    func testCompositeIsSourceOver() {
        XCTAssertEqual(MapSurfaceContrast.composite(0xFFFFFF, opacity: 1, over: 0), 0xFFFFFF)
        XCTAssertEqual(MapSurfaceContrast.composite(0xFFFFFF, opacity: 0, over: 0x123456), 0x123456)
        XCTAssertEqual(MapSurfaceContrast.composite(0xFF0000, opacity: 0.5, over: 0x0000FF), 0x800080)
        XCTAssertEqual(LineBadge.contrastRatio(0xFFFFFF, 0), 21, accuracy: 1e-9)
    }

    /// Decision 2607: clear glass as it comes, the veil for either setting.
    func testOnlyAnAccessibilitySettingVeilsTheGlass() throws {
        XCTAssertFalse(MapSurfaceContrast.usesOpaqueVeil(reduceTransparency: false, increasedContrast: false))
        XCTAssertTrue(MapSurfaceContrast.usesOpaqueVeil(reduceTransparency: true, increasedContrast: false))
        XCTAssertTrue(MapSurfaceContrast.usesOpaqueVeil(reduceTransparency: false, increasedContrast: true))
        XCTAssertTrue(MapSurfaceContrast.usesOpaqueVeil(reduceTransparency: true, increasedContrast: true))

        let text = try source("Theme.swift")
        let glass = try XCTUnwrap(text.components(separatedBy: "private struct GlassBackground<").last?
            .components(separatedBy: "\n}\n").first)
        XCTAssertTrue(glass.contains(#"@Environment(\.accessibilityReduceTransparency) private var reduceTransparency"#))
        XCTAssertTrue(glass.contains(#"@Environment(\.colorSchemeContrast) private var contrast"#))
        let rule = try XCTUnwrap(glass.range(of: "if MapSurfaceContrast.usesOpaqueVeil(reduceTransparency: reduceTransparency, increasedContrast: contrast == .increased) {"))
        let veil = try XCTUnwrap(glass.range(of: "shape.fill("))
        XCTAssertLessThan(rule.lowerBound, veil.lowerBound, "no veil but under the rule")
        XCTAssertEqual(glass.components(separatedBy: ".fill(").count, 2, "nothing else dims the glass")
        XCTAssertTrue(glass.contains(".glassEffect(.regular.interactive(interactive), in: shape)"))
    }

    /// The status bar, the buttons, the messages, the 3D map's cards: the
    /// words on `glassBackground`, veiled.
    func testWordsOnTheGlassReadOverAnyMap() throws {
        let theme = try colours("Theme.swift", maker: "dynamic")
        let grounds = veiled(try XCTUnwrap(theme["panel"]))
        for ink in ["textPrimary", "textSecondary", "primary", "success", "warning", "error"] {
            check(try XCTUnwrap(theme[ink], ink), grounds, "\(ink) on the glass")
        }
        let text = try source("Theme.swift")
        XCTAssertTrue(text.contains("shape.fill(Theme.panel.opacity(MapSurfaceContrast.veilOpacity))"), "the veil under the words")
        XCTAssertEqual(text.components(separatedBy: "glassEffect(").count, 2, "the one place glass is made")
    }

    /// Without the veil: what the Simulator showed (iOS 27.3, decision 2572).
    func testTheGlassAloneDoesNot() {
        XCTAssertLessThan(LineBadge.contrastRatio(0x5B6189, 0x848484), 1.7)
        XCTAssertLessThan(LineBadge.contrastRatio(0xFFFFFF, 0xB9B9B9), 2)
    }

    /// Nobody draws glass of their own past the one that can be veiled.
    func testAllGlassIsMadeInOnePlace() throws {
        let files = try FileManager.default.subpathsOfDirectory(atPath: Self.views.path).filter { $0.hasSuffix(".swift") }
        for file in files where file != "Theme.swift" {
            XCTAssertFalse(try source(file).contains(".glassEffect("), "\(file): use glassBackground")
        }
    }

    /// A label in its own colour on a tint of it: on a card and on the glass.
    func testWordsOnATintOfTheirOwnColourRead() throws {
        let theme = try colours("Theme.swift", maker: "dynamic")
        let panel = try XCTUnwrap(theme["panel"]), glass = veiled(panel)
        for name in ["primary", "success", "warning", "error"] {
            let tint = try XCTUnwrap(theme[name]), ink = try XCTUnwrap(theme[name + "OnTint"], name)
            for opacity in [0.10, 0.12, 0.14, MapSurfaceContrast.strongestTint] {
                check(ink, (
                    (glass.light + [panel.light]).map { MapSurfaceContrast.composite(tint.light, opacity: opacity, over: $0) },
                    (glass.dark + [panel.dark]).map { MapSurfaceContrast.composite(tint.dark, opacity: opacity, over: $0) }
                ), "\(name) on \(opacity) of itself")
            }
        }
    }

    /// A livery can be any colour, and so can the building card's blue.
    func testWordsInAnyColourReadOnATintOfIt() throws {
        let panel = try XCTUnwrap(colours("Theme.swift", maker: "dynamic")["panel"])
        let steps = stride(from: 0, through: 255, by: 51)
        let all = steps.flatMap { r in steps.flatMap { g in steps.map { b in r << 16 | g << 8 | b } } } + [0x33ADEB]
        for tint in all {
            for (isDark, panel) in [(false, panel.light), (true, panel.dark)] {
                let ink = MapSurfaceContrast.ink(onTintOf: tint, panel: panel, isDark: isDark)
                for opacity in [0.14, MapSurfaceContrast.strongestTint] {
                    let under = (MapSurfaceContrast.grounds(panel: panel) + [panel])
                        .map { MapSurfaceContrast.composite(tint, opacity: opacity, over: $0) }
                    XCTAssertGreaterThanOrEqual(
                        MapSurfaceContrast.lowest(ink, on: under), 4.5, "\(String(tint, radix: 16)) at \(opacity), dark: \(isDark)"
                    )
                }
            }
        }
        XCTAssertEqual(MapSurfaceContrast.ink(onTintOf: 0x095E54, panel: panel.light, isDark: false), 0x095E54, "one that reads is kept")
        // What it was: the blue on its own tint.
        let before = MapSurfaceContrast.composite(0x33ADEB, opacity: 0.14, over: 0xFFFFFF)
        XCTAssertLessThan(LineBadge.contrastRatio(0x33ADEB, before), 2.5)
    }

    /// The map's credit ("© OpenStreetMap"), on the 2D map and the overview.
    func testTheMapsCreditReadsOverAnyMap() throws {
        let theme = try colours("Theme.swift", maker: "dynamic")
        let secondary = try XCTUnwrap(theme["textSecondary"])
        check(secondary, veiled(try XCTUnwrap(theme["panel"])), "the 2D map's credit")
        let marker = try XCTUnwrap(colours("Palette.swift", maker: "hex")["markerFill"])
        check(secondary, veiled(marker), "the overview's credit")
        check(try XCTUnwrap(colours("Palette.swift", maker: "hex")["ink"]), veiled(marker), "the overview's station names")
        let credit = try source("AppleMapBackground.swift")
        XCTAssertTrue(credit.contains("label.textColor = UIColor(Theme.textSecondary)"))
        XCTAssertTrue(credit.contains("UIColor(Theme.panel).withAlphaComponent(MapSurfaceContrast.veilOpacity)"))
        XCTAssertFalse(try source("MiniMapView.swift").contains("Palette.markerFill.opacity(0."))
    }

    /// Decision 2575: the amount that drifts from the cash, green or red,
    /// until it fades: on the veil, not on a material that takes the map's
    /// own colour.
    func testTheFloatingAmountReadsOverAnyMap() throws {
        let theme = try colours("Theme.swift", maker: "dynamic")
        let grounds = veiled(try XCTUnwrap(theme["panel"]))
        for ink in ["success", "error"] {
            check(try XCTUnwrap(theme[ink], ink), grounds, "\(ink), the floating amount")
        }
        let text = try source("FeedbackViews.swift")
        let float = try XCTUnwrap(text.components(separatedBy: "struct IncomeFloat: View").last?
            .components(separatedBy: "struct FareFloatMarks").first)
        XCTAssertTrue(float.contains(".foregroundStyle(shown.isLoss ? Theme.error : Theme.success)"))
        XCTAssertTrue(float.contains(".background(Theme.panel.opacity(MapSurfaceContrast.veilOpacity), in: Capsule())"))
        XCTAssertFalse(text.contains("Material, in:"), "no words on a bare material")
    }

    /// The labels this decision moved stay on the readable colours.
    func testNoThemeColourIsWrittenOnATintOfItself() throws {
        let tint = try NSRegularExpression(pattern: #"\.background\(.*Theme\.(primary|success|warning|error)\.opacity\(0\.1\d?\)"#)
        for file in try FileManager.default.subpathsOfDirectory(atPath: Self.views.path)
        where file.hasSuffix(".swift") {
            let lines = try source(file).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() {
                guard let match = tint.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let name = Range(match.range(at: 1), in: line).map({ line[$0] }) else { continue }
                let near = lines[max(0, index - 7)...min(lines.count - 1, index + 3)]
                let words = near.contains { $0.contains("Text(") }
                let plain = near.contains { line in
                    line.contains("foregroundStyle(") && ["Theme.\(name))", "? Theme.\(name) :"].contains { line.contains($0) }
                }
                XCTAssertFalse(words && plain, "\(file):\(index + 1): use Theme.\(name)OnTint")
            }
        }
    }
}
