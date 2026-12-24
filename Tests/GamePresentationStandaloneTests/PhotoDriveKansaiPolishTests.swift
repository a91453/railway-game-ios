import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1348 (`UI-PHOTO-DRIVE-KANSAI-POLISH`): unit and source-level
/// checks covering the five release-polish UX fixes:
/// 1. Drive result card responsive horizontal/stacked layout without `ForEach`
///    (CRASH101) and without truncating figure lines.
/// 2. Explicit camera flights exit trackside steering before taking control.
/// 3. 3D view rebuilds or scene relocations reset stale trackside active UI
///    state via ``TracksideCameraSync``.
/// 4. Japanese trackside photography terminology unified to「沿線撮影」.
/// 5. Kansai map summary lists the Hanshin Main, Hanshin Namba and Kintetsu
///    Namba & Nara lines across EN / ZH-Hant / JA.
final class PhotoDriveKansaiPolishTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let map3D = repoRoot.appendingPathComponent("RailwayGameApp/Views/Map3D")
    private static let translations = repoRoot.appendingPathComponent("Sources/GamePresentation/Translations")

    private func map3DSource(_ file: String) throws -> String {
        try String(contentsOf: Self.map3D.appendingPathComponent(file), encoding: .utf8)
    }

    private func typeBody(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), opening)
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    private func functionBody(_ name: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "func \(name)("), name)
        let line = text[..<start.lowerBound].components(separatedBy: "\n").last ?? ""
        let indent = String(line.prefix { $0 == " " })
        let end = try XCTUnwrap(text.range(of: "\n\(indent)}\n", range: start.upperBound..<text.endIndex), name)
        return String(text[start.lowerBound..<end.upperBound])
    }

    // MARK: - 1. Presentation-layer TracksideCameraSync state transitions

    func testExplicitFlightClearsActiveTracksideState() {
        let active = TracksideCameraSync.State<Int>(
            isPhotoModeOpen: true,
            boundViewID: 1,
            tracksideTrain: TrainID(rawValue: 42)
        )
        let outcome = TracksideCameraSync.apply(.explicitFlight, to: active)
        XCTAssertNil(outcome.state.tracksideTrain)
        XCTAssertTrue(outcome.stopTrackside)
        XCTAssertTrue(outcome.clearSteering)
        XCTAssertFalse(outcome.rebindPreview)

        let inactive = TracksideCameraSync.State<Int>(
            isPhotoModeOpen: true,
            boundViewID: 1,
            tracksideTrain: nil
        )
        let idleOutcome = TracksideCameraSync.apply(.explicitFlight, to: inactive)
        XCTAssertNil(idleOutcome.state.tracksideTrain)
        XCTAssertFalse(idleOutcome.stopTrackside)
        XCTAssertTrue(idleOutcome.clearSteering)
    }

    func testViewRebuildOrDismantleResetsTracksideActiveFlag() {
        let train = TrainID(rawValue: 7)
        let active = TracksideCameraSync.State<Int>(
            isPhotoModeOpen: true,
            boundViewID: 1,
            tracksideTrain: train
        )

        // New Metal view instance created while photo mode is open.
        let rebuilt = TracksideCameraSync.apply(.viewSynced(currentViewID: 2, isViewSteering: false), to: active)
        XCTAssertEqual(rebuilt.state.boundViewID, 2)
        XCTAssertNil(rebuilt.state.tracksideTrain)
        XCTAssertTrue(rebuilt.stopTrackside)
        XCTAssertTrue(rebuilt.clearSteering)
        XCTAssertTrue(rebuilt.rebindPreview)

        // Metal view dismantled (nil).
        let dismantled = TracksideCameraSync.apply(.viewSynced(currentViewID: nil, isViewSteering: false), to: active)
        XCTAssertNil(dismantled.state.boundViewID)
        XCTAssertNil(dismantled.state.tracksideTrain)
        XCTAssertTrue(dismantled.stopTrackside)
        XCTAssertTrue(dismantled.clearSteering)

        // Same view, but steering closure was already cleared externally.
        let lostSteering = TracksideCameraSync.apply(.viewSynced(currentViewID: 1, isViewSteering: false), to: active)
        XCTAssertEqual(lostSteering.state.boundViewID, 1)
        XCTAssertNil(lostSteering.state.tracksideTrain)
        XCTAssertTrue(lostSteering.stopTrackside)
        XCTAssertFalse(lostSteering.rebindPreview)

        // Same view, still actively steering: keep trackside active.
        let steady = TracksideCameraSync.apply(.viewSynced(currentViewID: 1, isViewSteering: true), to: active)
        XCTAssertEqual(steady.state, active)
        XCTAssertFalse(steady.stopTrackside)
        XCTAssertFalse(steady.clearSteering)
        XCTAssertFalse(steady.rebindPreview)
    }

    func testSceneRelocationStopsTracksideOnlyWhenRelockFailsOrSceneMissing() {
        let train = TrainID(rawValue: 9)
        let active = TracksideCameraSync.State<Int>(
            isPhotoModeOpen: true,
            boundViewID: 1,
            tracksideTrain: train
        )

        let relocked = TracksideCameraSync.apply(.sceneRelocated(hasScene: true, relockSucceeded: true), to: active)
        XCTAssertEqual(relocked.state.tracksideTrain, train)
        XCTAssertFalse(relocked.stopTrackside)

        let failed = TracksideCameraSync.apply(.sceneRelocated(hasScene: true, relockSucceeded: false), to: active)
        XCTAssertNil(failed.state.tracksideTrain)
        XCTAssertTrue(failed.stopTrackside)
        XCTAssertTrue(failed.clearSteering)

        let noScene = TracksideCameraSync.apply(.sceneRelocated(hasScene: false, relockSucceeded: false), to: active)
        XCTAssertNil(noScene.state.tracksideTrain)
        XCTAssertTrue(noScene.stopTrackside)
        XCTAssertTrue(noScene.clearSteering)
    }

    // MARK: - 2. Kansai map summary lists Hanshin & Kintetsu lines

    func testKansaiMapSummaryListsHanshinAndKintetsuInAllLanguages() {
        let english = OverseasMap.kansai.mapSummary(in: .english)
        XCTAssertTrue(english.contains("Hanshin Main Line"), english)
        XCTAssertTrue(english.contains("Hanshin Namba Line"), english)
        XCTAssertTrue(english.contains("Kintetsu Namba and Nara Line"), english)
        XCTAssertTrue(english.contains("Osaka Metro's Midosuji Line"), english)
        XCTAssertTrue(english.contains("Haruka"), english)

        let chinese = OverseasMap.kansai.mapSummary(in: .traditionalChinese)
        XCTAssertTrue(chinese.contains("阪神本線"), chinese)
        XCTAssertTrue(chinese.contains("阪神難波線"), chinese)
        XCTAssertTrue(chinese.contains("近鐵難波・奈良線"), chinese)
        XCTAssertTrue(chinese.contains("大阪地鐵御堂筋線"), chinese)

        let japanese = OverseasMap.kansai.mapSummary(in: .japanese)
        XCTAssertNotEqual(japanese, english, "Kansai mapSummary must not fall back to English in Japanese")
        XCTAssertTrue(japanese.contains("阪神本線"), japanese)
        XCTAssertTrue(japanese.contains("阪神なんば線"), japanese)
        XCTAssertTrue(japanese.contains("近鉄難波線・奈良線"), japanese)
        XCTAssertTrue(japanese.contains("Osaka Metro御堂筋線"), japanese)
    }

    // MARK: - 3. Japanese trackside photography terminology unified to「沿線撮影」

    func testJapaneseTracksideTermsUnifyToEnsenSatsuei() throws {
        let checks: [(english: String, chinese: String)] = [
            ("Trackside", "路側追焦"),
            ("Trackside Camera", "路側追焦相機"),
            ("Move the Trackside Camera", "路側相機換位"),
            ("Puts the trackside camera away and follows the train again.", "收起路側相機，回到跟著列車的鏡頭。"),
            (
                "Photo mode can set the light of the hour and the lens, and has a trackside camera that waits by the line ahead of the train you follow.",
                "拍照模式可調晨昏光線與焦距，還能在列車前方的路旁定點追焦。"
            ),
        ]
        for pair in checks {
            let ja = DisplayLanguage.japanese.text(pair.english, pair.chinese)
            XCTAssertNotEqual(ja, pair.english, "Missing Japanese translation for \(pair.english)")
            XCTAssertTrue(ja.contains("沿線撮影"), "Expected「沿線撮影」in: \(ja)")
            XCTAssertFalse(ja.contains("沿線カメラ"), "Legacy term「沿線カメラ」must not appear in: \(ja)")
        }

        let files = try FileManager.default.contentsOfDirectory(atPath: Self.translations.path)
            .filter { $0.hasPrefix("Japanese_") && $0.hasSuffix(".swift") }
            .sorted()
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let text = try String(contentsOf: Self.translations.appendingPathComponent(file), encoding: .utf8)
            XCTAssertFalse(text.contains("沿線カメラ"), "\(file) still contains legacy term「沿線カメラ」")
        }
    }

    private func stripComments(_ text: String) -> String {
        text.components(separatedBy: "\n").filter {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }.joined(separator: "\n")
    }

    // MARK: - 4. Source-level hookups for App UI fixes

    func testDriveResultCardStacksResponsivelyWithoutTruncationOrForEach() throws {
        let text = try map3DSource("Map3DDriveControls.swift")
        let card = stripComments(try typeBody("private struct Map3DDriveResultCard: View {", in: text))
        XCTAssertTrue(card.contains("ViewThatFits(in: .horizontal)"))
        XCTAssertTrue(card.contains("ViewThatFits(in: .vertical)"))
        XCTAssertTrue(card.contains("ScrollView(.vertical)"))
        XCTAssertFalse(card.contains("ForEach("), "ViewThatFits must stay free of ForEach (CRASH101)")

        let figures = stripComments(try typeBody("private struct Map3DDriveResultFigures: View {", in: text))
        XCTAssertFalse(figures.contains("ForEach("), "measured in ViewThatFits (CRASH101)")
        let lineHelper = try functionBody("line", in: figures)
        XCTAssertFalse(lineHelper.contains(".lineLimit("), "report lines wrap instead of truncating")
        XCTAssertTrue(lineHelper.contains(".fixedSize(horizontal: false, vertical: true)"))
    }

    func testExplicitFlightsAndViewRebuildsSyncTracksideState() throws {
        let metalView = try map3DSource("Map3DMetalView.swift")
        XCTAssertTrue(metalView.contains("var onSteerCameraCleared: (@MainActor () -> Void)?"))
        let fly = try functionBody("fly", in: metalView)
        XCTAssertTrue(fly.contains("clearSteering()"), "explicit camera flights clear trackside steering")

        let representable = try map3DSource("Map3DViewRepresentable.swift")
        XCTAssertTrue(representable.contains("cameraLink.attach(view)"))
        XCTAssertTrue(representable.contains("static func dismantleUIView("))
        XCTAssertTrue(representable.contains("coordinator.cameraLink?.attach(nil)"))

        let photoMode = try map3DSource("Map3DPhotoMode.swift")
        let state = try typeBody("final class Map3DPhotoModeState {", in: photoMode)
        XCTAssertTrue(try functionBody("startTrackside", in: state).contains("mapView.onSteerCameraCleared ="))
        let stop = try functionBody("stopTrackside", in: state)
        XCTAssertTrue(stop.contains("tracksideTrain != nil"))
        XCTAssertTrue(stop.contains("mapView?.onSteerCameraCleared = nil"))
        XCTAssertTrue(try functionBody("sync", in: state).contains("TracksideCameraSync.apply("))

        let screen = try map3DSource("Map3DPreviewScreen.swift")
        XCTAssertTrue(screen.contains("session.closeAirFlightWindow()\n                    photoMode.stopTrackside()"))
        XCTAssertTrue(screen.contains("map3DScreen.panel = nil\n            photoMode.stopTrackside()"))
        XCTAssertTrue(screen.contains(".onChange(of: departure)"))
        XCTAssertTrue(screen.contains("cameraLink.onViewChanged ="))
        XCTAssertTrue(screen.contains("syncPhotoModeTrackside()"))
    }
}
