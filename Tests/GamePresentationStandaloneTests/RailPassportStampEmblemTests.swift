import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2329: ``RailPassportStampEmblems``. Android's tests hold its
/// table to the same source.
final class RailPassportStampEmblemTests: XCTestCase {
    private typealias Emblem = RailPassportStampEmblem
    private let emblems = RailPassportStampEmblems.emblems

    func testEachStampHasItsEmblemInTheCataloguesOrder() {
        XCTAssertEqual(emblems.count, 15)
        XCTAssertEqual(emblems.map(\.id), RailPassportStampCatalogue.stamps.map(\.id))
        for emblem in emblems { XCTAssertEqual(RailPassportStampEmblems.emblem(stampID: emblem.id), emblem) }
        XCTAssertNil(RailPassportStampEmblems.emblem(stampID: "nowhere"))
    }

    func testEveryPathIsReadAndStaysInItsSquare() {
        XCTAssertEqual(emblems.map(\.layers.count), [3, 3, 4, 2, 3, 2, 2, 4, 3, 3, 2, 3, 4, 2, 4])
        for layer in emblems.flatMap(\.layers) {
            XCTAssertNotNil(Emblem.commands(layer.path), layer.path)
            XCTAssertEqual(layer.commands.count, layer.path.count(where: \.isLetter), layer.path)
            XCTAssertFalse(layer.commands.isEmpty)
            if let width = layer.width { XCTAssertTrue((0.02...0.12).contains(width), layer.path) }
            for point in layer.commands.flatMap(reach) {
                XCTAssertTrue((0...1).contains(point.x) && (0...1).contains(point.y), "\(point) in \(layer.path)")
            }
        }
    }

    /// The points a command names, and how far a round one reaches.
    private func reach(_ command: Emblem.Command) -> [Emblem.Point] {
        func box(_ center: Emblem.Point, _ radius: Double) -> [Emblem.Point] {
            [.init(x: center.x - radius, y: center.y - radius), .init(x: center.x + radius, y: center.y + radius)]
        }
        switch command {
        case .move(let to), .line(let to): return [to]
        case .quad(let control, let to): return [control, to]
        case .cubic(let first, let second, let to): return [first, second, to]
        case .close: return []
        case .arc(let center, let radius, _, _): return box(center, radius)
        case .oval(let center, let radiusX, let radiusY, let degrees):
            return degrees == 0
                ? [.init(x: center.x - radiusX, y: center.y - radiusY), .init(x: center.x + radiusX, y: center.y + radiusY)]
                : box(center, max(radiusX, radiusY))
        }
    }

    func testThePathsAreReadStepByStep() {
        XCTAssertEqual(Emblem.commands("M0 1 L0.5 0.25 Q0.1 0.2 0.3 0.4 C0.1 0.2 0.3 0.4 0.5 0.6 Z"), [
            .move(.init(x: 0, y: 1)), .line(.init(x: 0.5, y: 0.25)), .quad(.init(x: 0.1, y: 0.2), to: .init(x: 0.3, y: 0.4)),
            .cubic(.init(x: 0.1, y: 0.2), .init(x: 0.3, y: 0.4), to: .init(x: 0.5, y: 0.6)), .close,
        ])
        XCTAssertEqual(Emblem.commands("A0.3 0.6 0.2 180 360 O0.5 0.4 0.1 E0.5 0.4 0.2 0.1 -55"), [
            .arc(.init(x: 0.3, y: 0.6), radius: 0.2, start: 180, end: 360),
            .oval(.init(x: 0.5, y: 0.4), radiusX: 0.1, radiusY: 0.1, degrees: 0),
            .oval(.init(x: 0.5, y: 0.4), radiusX: 0.2, radiusY: 0.1, degrees: -55),
        ])
        for wrong in ["", " ", "X0 0", "M0", "M0 0 0", "M0 x", "M0 nan", "M 0 0", "M0  0", "m0 0", "Z", "L0 0", "Z1", "M0 0 Z L1 1", "O0.5 0.5 0.1 L1 1"] {
            XCTAssertNil(Emblem.commands(wrong), wrong)
        }
    }

    func testEachIsInItsInkAndOneAccent() {
        for emblem in emblems {
            let tones = Set(emblem.layers.map(\.tone))
            XCTAssertTrue(tones.contains(.primary), emblem.id)
            XCTAssertEqual(tones.count, 2, emblem.id)
        }
        XCTAssertEqual(Set(emblems.flatMap(\.layers).map(\.tone)), Set(Emblem.Tone.allCases))
    }

    func testAGoldFillHasAnEdgeAndALockedStampIsGreyDashesAlone() throws {
        for emblem in emblems {
            let shown = emblem.marks(isUnlocked: true)
            let goldFills = emblem.layers.count { $0.tone == .goldFill && $0.width == nil }
            XCTAssertEqual(shown.count, emblem.layers.count + goldFills, emblem.id)
            XCTAssertTrue(shown.allSatisfy { !$0.isDashed })
            let locked = emblem.marks(isUnlocked: false)
            XCTAssertEqual(locked.map(\.commands), emblem.layers.map(\.commands), "the whole of it, in outline")
            XCTAssertTrue(locked.allSatisfy { $0.tone == .primary && $0.width == 0.04 && $0.isDashed }, emblem.id)
        }
        XCTAssertEqual([Emblem.lockedDash, Emblem.lockedOpacity], [0.06, 0.35])
        let anchor = try XCTUnwrap(RailPassportStampEmblems.emblem(stampID: "jp-kansai:city:kobe")).marks(isUnlocked: true)
        XCTAssertEqual(anchor.map(\.tone), [.goldFill, .primary, .primary])
        XCTAssertEqual(anchor.map(\.width), [nil, 0.02, 0.07])
        XCTAssertEqual(anchor[0].commands, anchor[1].commands)
    }

    func testItIsInTheMiddleOfItsStampAndLowerInTheGate() {
        for frame in StationPassportFrame.allCases {
            let square = Emblem.square(inStamp: 100, frame: frame)
            XCTAssertEqual(square.side, 56, accuracy: 1e-9)
            XCTAssertEqual(square.x, 22, accuracy: 1e-9)
            XCTAssertEqual(square.y, frame == .vermilionTorii ? 32 : 22, accuracy: 1e-9)
        }
    }

    func testTheLabelsAreShortInThreeLanguagesAndNameNoCompany() {
        let brands = ["JR", "MTR", "MRT", "KTX", "HSBC", "THSR", "TRA", "KCR", "台鐵", "臺鐵", "台鉄", "高鐵", "捷運", "港鐵", "近鐵", "近鉄", "阪急", "阪神", "京阪", "南海", "西鐵", "西鉄", "滙豐"]
        for emblem in emblems {
            for (language, limit) in [(DisplayLanguage.english, 18), (.traditionalChinese, 5), (.japanese, 8)] {
                let label = emblem.label.text(in: language)
                XCTAssertFalse(label.allSatisfy(\.isWhitespace), emblem.id)
                XCTAssertLessThanOrEqual(label.count, limit, label)
                XCTAssertTrue(brands.allSatisfy { !label.uppercased().split(separator: " ").contains(Substring($0)) && ($0.first!.isASCII || !label.contains($0)) }, label)
            }
            XCTAssertTrue(emblem.label.english.allSatisfy(\.isASCII), emblem.id)
        }
        for language in DisplayLanguage.allCases { XCTAssertEqual(Set(emblems.map { $0.label.text(in: language) }).count, 15) }
    }

    func testThePageSaysAndDrawsIt() {
        for language in DisplayLanguage.allCases {
            let stamps = RailPassportPresenter(progress: .init(), language: language).regions.flatMap(\.stamps)
            XCTAssertEqual(stamps.count, 15)
            for stamp in stamps {
                XCTAssertEqual(stamp.emblem?.id, stamp.id)
                XCTAssertEqual(stamp.emblemLabel, stamp.emblem?.label.text(in: language))
            }
        }
    }

    /// The app's target does not build on Linux: its view is read as text.
    func testTheRowReadsTheLabelAndDrawsArcsClockwise() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let view = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/RailPassportView.swift"), encoding: .utf8)
        for line in [
            "[stamp.name, stamp.emblemLabel, stamp.state].compactMap(\\.self)", "Text(verbatim: label)",
            "startAngle: from, endAngle: .degrees(end), clockwise: false",
        ] { XCTAssertTrue(view.contains(line), line) }
    }
}
