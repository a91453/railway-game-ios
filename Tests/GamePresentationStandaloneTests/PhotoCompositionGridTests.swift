import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2333: the photo mode's composition lines: which come next, where
/// they lie, that they show on any sky, and that the app draws them where
/// neither a finger nor the shutter finds them. The app's target does not
/// build on Linux, so its part is read as text.
final class PhotoCompositionGridTests: XCTestCase {
    private typealias Line = PhotoCompositionGrid.Line

    // MARK: - The kinds

    func testATapGoesRoundTheThreeKinds() {
        XCTAssertEqual(PhotoCompositionGrid.allCases, [.off, .thirds, .thirdsAndCross])
        XCTAssertEqual(PhotoCompositionGrid.allCases.map(\.next), [.thirds, .thirdsAndCross, .off])
    }

    // MARK: - The lines

    /// `PhotoCompositionGridTest.kt` holds Android to the same figures.
    func testTheLinesLieOnTheThirdsAndTheCentre() {
        let third = 0.333333333333, twoThirds = 0.666666666667
        let thirds = [
            Line(third, 0, third, 1), Line(twoThirds, 0, twoThirds, 1),
            Line(0, third, 1, third), Line(0, twoThirds, 1, twoThirds),
        ]
        let crosses: [(width: Double, height: Double, cross: [Line])] = [
            (390, 844, [Line(0.465, 0.5, 0.535, 0.5), Line(0.5, 0.483827014218, 0.5, 0.516172985782)]),
            (844, 390, [Line(0.483827014218, 0.5, 0.516172985782, 0.5), Line(0.5, 0.465, 0.5, 0.535)]),
            (1_024, 1_024, [Line(0.465, 0.5, 0.535, 0.5), Line(0.5, 0.465, 0.5, 0.535)]),
        ]
        for (width, height, cross) in crosses {
            XCTAssertEqual(PhotoCompositionGrid.off.lines(width: width, height: height), [])
            assertLines(PhotoCompositionGrid.thirds.lines(width: width, height: height), thirds)
            assertLines(PhotoCompositionGrid.thirdsAndCross.lines(width: width, height: height), thirds + cross)
        }
    }

    private func assertLines(_ lines: [Line], _ expected: [Line], line: UInt = #line) {
        XCTAssertEqual(lines.count, expected.count, line: line)
        for (a, b) in zip(lines, expected) {
            for side in [\Line.x1, \.y1, \.x2, \.y2] {
                XCTAssertEqual(a[keyPath: side], b[keyPath: side], accuracy: 1e-11, line: line)
            }
        }
    }

    func testTheCrossIsAsLongEitherWayAndInTheMiddleCell() {
        for (width, height) in [(320.0, 568.0), (956, 440), (1_376, 1_032), (300, 2_000)] {
            let cross = PhotoCompositionGrid.thirdsAndCross.lines(width: width, height: height).suffix(2)
            let level = cross.first!, upright = cross.last!
            XCTAssertEqual((level.x2 - level.x1) * width, (upright.y2 - upright.y1) * height, accuracy: 1e-9)
            XCTAssertEqual((level.x2 - level.x1) * width, 0.07 * min(width, height), accuracy: 1e-9)
            for line in cross {
                for share in [line.x1, line.y1, line.x2, line.y2] { XCTAssertTrue((0.34...0.66).contains(share)) }
            }
        }
    }

    func testThereAreNoLinesWithoutAPicture() {
        for (width, height) in [(0.0, 400.0), (400, 0), (-1, 400), (.nan, 400), (400, .infinity)] {
            for grid in PhotoCompositionGrid.allCases {
                XCTAssertEqual(grid.lines(width: width, height: height), [], "\(width) x \(height)")
            }
        }
    }

    // MARK: - How they are drawn

    /// Over every grey, a night's to a white sky's: the line, its edge and
    /// what is behind them, two of the three 3:1 apart or more.
    func testTheLinesShowOnAnySky() {
        let strokes = PhotoCompositionGrid.strokes
        XCTAssertEqual(strokes.map(\.width), strokes.map(\.width).sorted(by: >), "each over the wider one before it")
        XCTAssertEqual(strokes.last?.width, 1, "a hairline")
        XCTAssertTrue(strokes.allSatisfy { $0.opacity < 0.8 }, "the picture shows through")
        for grey in 0...255 {
            let behind = [Double](repeating: Double(grey) / 255, count: 3)
            let edge = strokes.dropLast().reduce(behind, over)
            let line = over(edge, strokes.last!)
            let most = max(contrast(line, edge), contrast(edge, behind), contrast(line, behind))
            XCTAssertGreaterThanOrEqual(most, 3, "grey \(grey)")
        }
    }

    private func over(_ behind: [Double], _ stroke: PhotoCompositionGrid.Stroke) -> [Double] {
        zip(behind, [16, 8, 0]).map { own, shift in
            own + (Double((stroke.rgb >> shift) & 0xFF) / 255 - own) * stroke.opacity
        }
    }

    private func contrast(_ a: [Double], _ b: [Double]) -> Double {
        func luminance(_ colour: [Double]) -> Double {
            zip([0.2126, 0.7152, 0.0722], colour).reduce(0) { $0 + $1.0 * ($1.1 <= 0.04045 ? $1.1 / 12.92 : pow(($1.1 + 0.055) / 1.055, 2.4)) }
        }
        let (one, other) = (luminance(a), luminance(b))
        return (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }

    // MARK: - Words

    func testTheButtonIsSaidInThreeLanguages() {
        let said = [DisplayLanguage.english, .traditionalChinese, .japanese].map { language in
            [PhotoCompositionGrid.name(in: language), PhotoCompositionGrid.hint(in: language)]
                + PhotoCompositionGrid.allCases.map { $0.title(in: language) }
        }
        XCTAssertEqual(said[1].first, "構圖格線")
        XCTAssertEqual(said[2], ["構図グリッド", "構図を決めるための線を切り替えます。線は写真に写りません。", "オフ", "三分割", "三分割と中央の十字"])
        for index in said[0].indices {
            XCTAssertEqual(Set(said.map { $0[index] }).count, 3, said[0][index])
        }
        for words in said { XCTAssertEqual(Set(words).count, words.count) }
    }

    // MARK: - The app

    private func photoMode() throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DPhotoMode.swift"), encoding: .utf8)
    }

    /// The text of the declaration opened by `opening` at the file's top level.
    private func type(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), opening)
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    func testTheLinesTakeNoTouchAndAreNotInThePicture() throws {
        let text = try photoMode()
        let grid = try type("private struct Map3DPhotoGrid: View {", in: text)
        for part in ["Canvas { @Sendable context, size in", ".allowsHitTesting(false)", ".accessibilityHidden(true)"] {
            XCTAssertTrue(grid.contains(part), part)
        }
        // Behind the bar's own `if state.showsControls`, so they stay as the
        // buttons go; over the whole view, as the map is.
        let bar = try type("struct Map3DPhotoBar: View {", in: text)
        let lines = try XCTUnwrap(bar.range(of: ".background { if state.grid != .off { Map3DPhotoGrid(grid: state.grid).ignoresSafeArea() } }"))
        let edge = try XCTUnwrap(bar.range(of: ".padding(CGFloat(HUDMargins.edge))"))
        XCTAssertLessThan(edge.upperBound, lines.lowerBound, "round the whole bar, whatever it shows")
        // The shutter saves what the Metal view draws, no view over it.
        let screen = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DPreviewScreen.swift"), encoding: .utf8)
        let shoot = try XCTUnwrap(screen.range(of: "private func shootPhoto() {"))
        XCTAssertTrue(screen[shoot.upperBound...].prefix(900).contains("view.capture { image in"))
        for file in [screen, text] {
            for word in ["drawHierarchy", "ImageRenderer(content", "layer.render(in"] { XCTAssertFalse(file.contains(word), word) }
        }
    }

    func testTheButtonIsFortyFourPointsAndSaysWhatIsShown() throws {
        let text = try photoMode()
        let button = try type("private struct Map3DPhotoGridButton: View {", in: text)
        for part in [".frame(width: 44, height: 44)", ".accessibilityLabel(Text(verbatim: PhotoCompositionGrid.name(in: language)))",
                     ".accessibilityValue(Text(verbatim: grid.title(in: language)))", "\"map3D.photoMode.grid\""] {
            XCTAssertTrue(button.contains(part), part)
        }
        let state = try type("final class Map3DPhotoModeState {", in: text)
        XCTAssertTrue(state.contains("private(set) var grid = PhotoCompositionGrid.off"))
        XCTAssertTrue(state.contains("if cameraReturn == .whole { grid = .off }"), "off again once the 3D map closes")
        XCTAssertFalse(text.contains("AppStorage"), "never saved")
    }
}
