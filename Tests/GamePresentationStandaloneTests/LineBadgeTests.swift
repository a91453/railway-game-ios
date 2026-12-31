import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 216: a line's code and the colour-blind-safe palette.
final class LineBadgeTests: XCTestCase {
    private func line(_ id: Int, color: Int? = nil, code: String? = nil) throws -> ServiceLine {
        var json = #"{"id": \#(id), "name": "L\#(id)", "stops": [1, 2], "window": "allDay", "trainsInService": {"peak": 0, "offPeak": 0, "low": 0}"#
        if let color { json += #", "color": \#(color)"# }
        if let code { json += #", "code": "\#(code)""# }
        return try JSONDecoder().decode(ServiceLine.self, from: Data((json + "}").utf8))
    }

    func testEveryPresetAndAutomaticColourHasItsOwnLetters() {
        for color in LineColor.presets.map(\.rgb) + LineBadge.automaticColors {
            XCTAssertNotNil(LineBadge.namedCodes[color], String(color, radix: 16))
        }
        XCTAssertEqual(LineBadge.automaticCode(rgb: 0x42A5F5), "BL")
        XCTAssertEqual(LineBadge.automaticCode(rgb: 0xEF5350), "R")
        XCTAssertEqual(LineBadge.automaticCode(rgb: 0xA1887F), "BR")
        // The app's six own colours are six codes.
        XCTAssertEqual(Set(LineBadge.automaticColors.map(LineBadge.automaticCode(rgb:))).count, 6)
    }

    func testAnyOtherColourIsNamedByItsHue() {
        XCTAssertEqual(LineBadge.hueCode(rgb: 0xE3002C), "R")  // Taipei's Tamsui–Xinyi line
        XCTAssertEqual(LineBadge.hueCode(rgb: 0x0070BD), "BL")  // Bannan
        XCTAssertEqual(LineBadge.hueCode(rgb: 0x008659), "G")  // Songshan–Xindian
        XCTAssertEqual(LineBadge.hueCode(rgb: 0xF8B61C), "O")  // Zhonghe–Xinlu
        XCTAssertEqual(LineBadge.hueCode(rgb: 0x8C5A1E), "BR")
        XCTAssertEqual(LineBadge.hueCode(rgb: 0xDB5009), "O")  // Taiwan High Speed Rail
        XCTAssertEqual(LineBadge.hueCode(rgb: 0xFFDB00), "Y")  // Circular
        XCTAssertEqual(LineBadge.hueCode(rgb: 0x8246AF), "P")  // Taoyuan Airport MRT
        XCTAssertEqual(LineBadge.hueCode(rgb: 0xFAFAFA), "W")
        XCTAssertEqual(LineBadge.hueCode(rgb: 0x808080), "GY")
        XCTAssertEqual(LineBadge.hueCode(rgb: 0x101010), "K")
    }

    func testCodesAreTheLinesOwnOrNumberedAfterTheFirst() throws {
        let lines = [
            try line(1, color: 0xEF5350),
            try line(2, color: 0xEF5350),
            try line(3, color: 0x42A5F5, code: "R3"),
            try line(4, color: 0xEF5350),
            try line(5),
            try line(6, color: 0x42A5F5, code: "R3"),
        ]
        let codes = LineBadge.codes(for: lines)
        XCTAssertEqual(codes[LineID(rawValue: 1)], "R")
        XCTAssertEqual(codes[LineID(rawValue: 2)], "R2")
        // A code the player gave is never given to another line...
        XCTAssertEqual(codes[LineID(rawValue: 3)], "R3")
        XCTAssertEqual(codes[LineID(rawValue: 4)], "R4")
        // ...though two lines the player gave the same keep it.
        XCTAssertEqual(codes[LineID(rawValue: 6)], "R3")
        // No colour: the app's own for line 5, red.
        XCTAssertEqual(LineBadge.automaticColor(of: LineID(rawValue: 5)), 0xD93D3D)
        XCTAssertEqual(codes[LineID(rawValue: 5)], "R5")
    }

    /// Decision 1903: Taiwan High Speed Rail's badge said BR, the Wenhu
    /// Line's code, as its deep orange was taken for brown.
    func testTaiwanHighSpeedRailIsNeverTheBrownLine() throws {
        XCTAssertEqual(RealRailways.System.all.first { $0.id == "thsr_sched" }?.operatorColor,
                       RealRailways.RGB(UInt32(LineBadge.taiwanHighSpeedColor)))
        XCTAssertNotNil(LineCode(LineBadge.taiwanHighSpeedCode), "It fits a badge")
        func fast(_ id: Int, color: Int?, code: String? = nil) throws -> ServiceLine {
            let performance = String(decoding: try JSONEncoder().encode(TrainPerformance.highSpeed), as: UTF8.self)
            var json = #"{"id": \#(id), "name": "L\#(id)", "stops": [1, 2], "window": "allDay", "trainsInService": {"peak": 0, "offPeak": 0, "low": 0}, "performance": \#(performance)"#
            if let color { json += #", "color": \#(color)"# }
            if let code { json += #", "code": "\#(code)""# }
            return try JSONDecoder().decode(ServiceLine.self, from: Data((json + "}").utf8))
        }
        let orange = LineBadge.taiwanHighSpeedColor
        let codes = LineBadge.codes(for: [
            try fast(1, color: orange),
            // A second one keeps to its colour, and never BR; a metro in
            // that orange is no high-speed line; the player's code stays.
            try fast(2, color: orange),
            try line(3, color: orange),
            try fast(4, color: orange, code: "TH"),
            try fast(5, color: 0x42A5F5),
        ])
        XCTAssertEqual((1...5).map { codes[LineID(rawValue: $0)] }, ["HSR", "O", "O2", "TH", "BL"])
        // The code the player gave another line is not taken twice.
        let given = LineBadge.codes(for: [try fast(1, color: orange), try line(2, color: 0x42A5F5, code: "HSR")])
        XCTAssertEqual(given[LineID(rawValue: 1)], "O")
        // Colour-blind safe, it is the orange, not the grey of the browns.
        XCTAssertEqual(LinePalette.safeColor(for: orange), 0xE69F00)
    }

    func testTypedCodesAreReadLeniently() {
        XCTAssertEqual(LineBadge.code(from: "bl")?.text, "BL")
        XCTAssertEqual(LineBadge.code(from: " R 2 ")?.text, "R2")
        XCTAssertEqual(LineBadge.code(from: "ＢＬ１")?.text, "BL1")
        XCTAssertEqual(LineBadge.code(from: "ｂｌ")?.text, "BL")
        XCTAssertNil(LineBadge.code(from: "ABCD"))
        XCTAssertNil(LineBadge.code(from: "板南"))
        XCTAssertNil(LineBadge.code(from: ""))
        XCTAssertTrue(LineBadge.isBlank(" \u{3000}"))
        XCTAssertFalse(LineBadge.isBlank(" a"))
    }

    func testTheSafePaletteKeepsTheAppsOwnColoursApart() {
        XCTAssertEqual(LinePalette.safeColors.count, 8)
        let safe = Set(LinePalette.safeColors)
        for color in LineColor.presets.map(\.rgb) + LineBadge.automaticColors + [0x123456, 0xFAFAFA] {
            XCTAssertTrue(safe.contains(LinePalette.safeColor(for: color)), String(color, radix: 16))
            XCTAssertEqual(LinePalette.standard.color(for: color), color)
        }
        XCTAssertEqual(Set(LineBadge.automaticColors.map(LinePalette.safeColor(for:))).count, 6)
        // Every safe colour is somebody's.
        XCTAssertEqual(Set(LineColor.presets.map { LinePalette.safeColor(for: $0.rgb) }), safe)
        XCTAssertEqual(LinePalette.colourBlindSafe.color(for: 0xEF5350), 0xD55E00)
    }

    /// The lines panel's trains are navy on the light line colours, white
    /// on the rest.
    func testDarkMarksOnLightLineColours() {
        for rgb in [0xF5F5F5, 0xFFD54F, 0xAED581, 0xFFCC02, 0x00E5FF, 0x69F0AE, 0xEEFF41, 0x4DD0E1] {
            XCTAssertTrue(LineBadge.wantsDarkMark(on: rgb), String(rgb, radix: 16))
        }
        for rgb in [0xEF5350, 0x5C6BC0, 0xAB47BC, 0x1273E0, 0x219E5C, 0xD93D3D] + [0x262C57] {
            XCTAssertFalse(LineBadge.wantsDarkMark(on: rgb), String(rgb, radix: 16))
        }
    }
}
