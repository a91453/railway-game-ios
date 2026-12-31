import Foundation
import XCTest

/// UI review 2026-10-28, C: the app's colours (`RailwayGameApp/Views/
/// Theme.swift`, read as text: the app's target does not build on Linux)
/// keep WCAG AA, 4.5:1, for text on the colours it sits on, in light and
/// dark; and no view puts white text on a status colour, which is pale in
/// dark (white on dark `error` #FF8080 is about 2.4:1).
final class ThemeContrastTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("RailwayGameApp/Views")

    /// Each `static let name = dynamic(light: 0x…, dark: 0x…)` at full
    /// opacity, and `primary` from the `AccentColor` asset.
    private func colours() throws -> [String: (light: UInt32, dark: UInt32)] {
        let source = try String(contentsOf: Self.views.appendingPathComponent("Theme.swift"), encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"static let (\w+) = dynamic\(light: 0x([0-9A-F]{6}), dark: 0x([0-9A-F]{6})\)"#)
        var found: [String: (UInt32, UInt32)] = [:]
        for match in pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            let part = { (index: Int) in String(source[Range(match.range(at: index), in: source)!]) }
            found[part(1)] = (UInt32(part(2), radix: 16)!, UInt32(part(3), radix: 16)!)
        }
        let asset = Self.views.deletingLastPathComponent()
            .appendingPathComponent("Resources/Assets.xcassets/AccentColor.colorset/Contents.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: asset)) as? [String: Any])
        let entries = try XCTUnwrap(json["colors"] as? [[String: Any]])
        let rgb = entries.map { entry -> (UInt32, Bool) in
            let components = (entry["color"] as? [String: Any])?["components"] as? [String: String] ?? [:]
            let channel = { (key: String) in UInt32(components[key]!.dropFirst(2), radix: 16)! }
            return (channel("red") << 16 | channel("green") << 8 | channel("blue"), entry["appearances"] != nil)
        }
        found["primary"] = (try XCTUnwrap(rgb.first { !$0.1 }).0, try XCTUnwrap(rgb.first { $0.1 }).0)
        return found
    }

    private func luminance(_ rgb: UInt32) -> Double {
        func linear(_ value: UInt32) -> Double {
            let c = Double(value) / 255
            return c <= 0.040_45 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb >> 16 & 0xFF) + 0.7152 * linear(rgb >> 8 & 0xFF) + 0.0722 * linear(rgb & 0xFF)
    }

    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testTextOnAColourKeepsAA() throws {
        let colours = try colours()
        let pairs = colours.keys.filter { $0.hasPrefix("on") }.sorted()
        XCTAssertEqual(pairs, ["onAccent", "onError", "onPrimary"])
        for on in pairs {
            let base = on.dropFirst(2).prefix(1).lowercased() + on.dropFirst(3)
            let text = try XCTUnwrap(colours[on]), fill = try XCTUnwrap(colours[base], base)
            XCTAssertGreaterThanOrEqual(contrast(text.light, fill.light), 4.5, "\(on) on \(base), light")
            XCTAssertGreaterThanOrEqual(contrast(text.dark, fill.dark), 4.5, "\(on) on \(base), dark")
        }
        // What the review measured: white on dark error.
        XCTAssertLessThan(contrast(0xFFFFFF, try XCTUnwrap(colours["error"]).dark), 4.5)
    }

    /// Every text colour keeps AA on the screen's ground and on a card, in
    /// both appearances.
    func testTextKeepsAAOnTheGroundAndOnCards() throws {
        let colours = try colours()
        for text in ["primary", "textPrimary", "textSecondary", "success", "warning", "error"] {
            let colour = try XCTUnwrap(colours[text], text)
            for ground in ["background", "panel"] {
                let under = try XCTUnwrap(colours[ground], ground)
                XCTAssertGreaterThanOrEqual(contrast(colour.light, under.light), 4.5, "\(text) on \(ground), light")
                XCTAssertGreaterThanOrEqual(contrast(colour.dark, under.dark), 4.5, "\(text) on \(ground), dark")
            }
        }
        // `onPrimary` is also the text on the good and the warning fills.
        let text = try XCTUnwrap(colours["onPrimary"])
        for fill in ["success", "warning"] {
            let under = try XCTUnwrap(colours[fill], fill)
            XCTAssertGreaterThanOrEqual(contrast(text.light, under.light), 4.5, "onPrimary on \(fill), light")
            XCTAssertGreaterThanOrEqual(contrast(text.dark, under.dark), 4.5, "onPrimary on \(fill), dark")
        }
        // The charts' first three series, and the railway passport's stamps
        // (decision 2329), are marks: 3:1 on a card.
        let panel = try XCTUnwrap(colours["panel"])
        for series in ["chartBlue", "chartOrange", "chartAqua", "chartGreen", "chartViolet"] {
            let colour = try XCTUnwrap(colours[series], series)
            XCTAssertGreaterThanOrEqual(contrast(colour.light, panel.light), 3, "\(series), light")
            XCTAssertGreaterThanOrEqual(contrast(colour.dark, panel.dark), 3, "\(series), dark")
        }
    }

    // MARK: - Decision 1945: one dark palette

    /// Each `name = resolve(0xAARRGGBB, 0xAARRGGBB)` of `AlongColors`.
    private func alongColours() throws -> [String: (light: UInt32, dark: UInt32)] {
        let source = try String(contentsOf: Self.views.appendingPathComponent("AlongTheme.swift"), encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"(\w+) = resolve\(0x([0-9A-F]{8}), 0x([0-9A-F]{8})\)"#)
        var found: [String: (UInt32, UInt32)] = [:]
        for match in pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            let part = { (index: Int) in String(source[Range(match.range(at: index), in: source)!]) }
            found[part(1)] = (UInt32(part(2), radix: 16)!, UInt32(part(3), radix: 16)!)
        }
        XCTAssertGreaterThanOrEqual(found.count, 27, "AlongColors is no longer read whole")
        return found
    }

    /// `argb` over an opaque `ground`.
    private func composite(_ argb: UInt32, over ground: UInt32) -> UInt32 {
        let alpha = Double(argb >> 24) / 255
        return [16, 8, 0].reduce(UInt32(0)) { sum, shift in
            let top = Double(argb >> UInt32(shift) & 0xFF), under = Double(ground >> UInt32(shift) & 0xFF)
            return sum | UInt32((top * alpha + under * (1 - alpha)).rounded()) << UInt32(shift)
        }
    }

    /// A screen that uses both `Theme` and `AlongTheme` shows one dark
    /// palette: the same ground, cards, text, teal and status colours.
    func testTheTwoDarkPalettesAreOne() throws {
        let theme = try colours(), along = try alongColours()
        for (name, token) in [
            ("background", "canvasBackdrop"), ("panel", "surfaceCard"),
            ("textPrimary", "textPrimary"), ("textSecondary", "textSecondary"),
            ("primary", "accentTeal"), ("onPrimary", "onAccentTeal"),
            ("accent", "accentAmber"), ("onAccent", "badgeStationInk"),
            ("success", "statusGreen"), ("warning", "statusOrange"), ("error", "statusRed"),
        ] {
            let one = try XCTUnwrap(theme[name], name).dark, other = try XCTUnwrap(along[token], token).dark & 0xFF_FFFF
            XCTAssertEqual(one, other, "Theme.\(name) is \(String(one, radix: 16)), AlongTheme's \(token) \(String(other, radix: 16))")
        }
        let source = try String(contentsOf: Self.views.appendingPathComponent("Theme.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("static let panelBorder = dynamic(light: 0x262C57, dark: 0x465565, lightAlpha: 0.14, darkAlpha: 0.6)"))
        XCTAssertEqual(along["borderSubtle"]?.dark, 0x9946_5565, "0x99 is 0.6")
        // The light appearance keeps its paper ground and its teal.
        XCTAssertEqual(theme["background"]?.light, 0xECEEF6)
        XCTAssertEqual(theme["panel"]?.light, 0xFFFFFF)
        XCTAssertEqual(theme["primary"]?.light, (along["accentTeal"]?.light).map { $0 & 0xFF_FFFF })
    }

    /// Every text colour of `AlongTheme` on every surface of its appearance
    /// (the two that let the map through, over white and over black), and
    /// each fill's and pill's own text.
    func testAlongThemeTextKeepsAAOnEverySurface() throws {
        let along = try alongColours()
        func check(_ text: String, on surface: String) throws {
            let colour = try XCTUnwrap(along[text], text), under = try XCTUnwrap(along[surface], surface)
            for ground: UInt32 in [0xFFFFFF, 0x000000] {
                for (look, a, b) in [("light", colour.light, under.light), ("dark", colour.dark, under.dark)] {
                    let ratio = contrast(a & 0xFF_FFFF, composite(b, over: ground))
                    XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(text) on \(surface), \(look)")
                }
            }
        }
        for text in ["textPrimary", "textSecondary", "textTertiary", "accentTeal", "statusGreen", "statusRed", "statusOrange", "statusNeutral"] {
            for surface in ["canvasBackdrop", "surfaceHud", "surfaceCard", "surfaceInset", "surfaceChip"] {
                try check(text, on: surface)
            }
        }
        for (text, fill) in [
            ("onAccentTeal", "accentTeal"), ("onAccentAmber", "accentAmber"), ("onAccentGoldCta", "accentGoldCta"),
            ("statusGreen", "statusGreenBg"), ("statusRed", "statusRedBg"), ("statusOrange", "statusOrangeBg"),
            ("statusNeutral", "statusNeutralBg"), ("badgeStationInk", "badgeStationGold"),
        ] {
            try check(text, on: fill)
        }
    }

    /// No white text on a status or theme fill: it is the `on…` colour's
    /// place. A `.white` within the few lines before such a fill is the
    /// same view's text.
    func testNoWhiteTextOnAThemeFill() throws {
        let fill = try NSRegularExpression(pattern: #"(fill|background)\((Capsule\(\)\.fill\()?Theme\.(error|warning|success|primary|accent)\b"#)
        let files = try FileManager.default.subpathsOfDirectory(atPath: Self.views.path).filter { $0.hasSuffix(".swift") }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let lines = try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
                .components(separatedBy: "\n")
            for (index, line) in lines.enumerated()
            where fill.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                let before = lines[max(0, index - 4)...index]
                XCTAssertFalse(
                    before.contains { $0.contains("foregroundStyle(.white)") || $0.contains("foregroundColor(.white)") },
                    "\(file):\(index + 1): white text on a theme fill; use its on… colour"
                )
            }
        }
    }
}
