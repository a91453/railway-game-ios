import Foundation
import XCTest

/// Decision 1340: the app's controls for decisions 1310 (the photo mode's
/// light and lens), 1319 (``TracksideSpotterCamera``) and 1313
/// (``DriveShiftSummary``). The app's target does not build on Linux, so
/// this reads `Map3DPhotoBar`, `Map3DPhotoModeState`, `Map3DMetalView`,
/// `Map3DPreviewScreen` and `Map3DDriveResultCard` as text.
final class PhotoDriveHookupSourceTests: XCTestCase {
    private static let map3D = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.map3D.appendingPathComponent(file), encoding: .utf8)
    }

    /// The text of the declaration opened by `opening` (a line at the
    /// file's top level) to its closing brace in the first column.
    private func type(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), opening)
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    /// The body of `func name(` within `text`, to the first closing brace
    /// at its own indentation.
    private func function(_ name: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "func \(name)("), name)
        let line = text[..<start.lowerBound].components(separatedBy: "\n").last ?? ""
        let indent = String(line.prefix { $0 == " " })
        let end = try XCTUnwrap(text.range(of: "\n\(indent)}\n", range: start.upperBound..<text.endIndex), name)
        return String(text[start.lowerBound..<end.upperBound])
    }

    func testTheTracksideCameraTurnsAfterTheTrainsAndBeforeTheLens() throws {
        let view = try source("Map3DMetalView.swift")
        XCTAssertTrue(view.contains("var steerCamera: (@MainActor (Map3DTrains.Frame, Map3DCamera, CFTimeInterval) -> Map3DCamera)?"))
        let draw = try function("draw", in: view)
        let move = try XCTUnwrap(draw.range(of: "moveCamera(heads:"))
        let steer = try XCTUnwrap(draw.range(of: "steerCamera(drawn, camera, start)"))
        // Decision 1310's lens is set on the camera in onCamera.
        let lens = try XCTUnwrap(draw.range(of: "onCamera?(camera, start)"))
        XCTAssertLessThan(move.lowerBound, steer.lowerBound)
        XCTAssertLessThan(steer.lowerBound, lens.lowerBound)
        XCTAssertTrue(draw.contains("if following == nil, let steerCamera, let drawn = frame {"), "never over a follow")
    }

    func testThePhotoModeSetsUpAndPutsAwayTheTracksideCamera() throws {
        let text = try source("Map3DPhotoMode.swift")
        let state = try type("final class Map3DPhotoModeState {", in: text)
        XCTAssertTrue(try function("startTrackside", in: state).contains("mapView.steerCamera = { [weak self]"))
        XCTAssertTrue(try function("stopTrackside", in: state).contains("mapView?.steerCamera = nil"))
        XCTAssertTrue(try function("turn", in: state).contains("spotter.camera(in: frame, from: camera, elapsed: elapsed, reduceMotion: still)"))
        for name in ["open", "close"] {
            XCTAssertTrue(try function(name, in: state).contains("stopTrackside()"), "\(name) leaves no trackside camera")
        }
        let bar = try type("struct Map3DPhotoBar: View {", in: text)
        XCTAssertTrue(bar.contains("tracksideButtons(language: language, named: named)"))
        for identifier in ["map3D.photoMode.trackside", "map3D.photoMode.tracksideMove"] {
            XCTAssertTrue(bar.contains("\"\(identifier)\""), identifier)
        }
        XCTAssertTrue(bar.contains(".onChange(of: session.isFollowingVehicle)"), "a follow begun elsewhere takes the camera back")
        // Decision 1310's controls stay on one line at any type size.
        let settings = try type("private struct Map3DPhotoSettings: View {", in: text)
        XCTAssertTrue(try function("menuLabel", in: settings).contains(".minimumScaleFactor("))
    }

    func testTheScreenGoesBackToTheTrainItFollowed() throws {
        let screen = try source("Map3DPreviewScreen.swift")
        let close = try function("closePhotoMode", in: screen)
        let stop = try XCTUnwrap(close.range(of: "photoMode.stopTrackside()"))
        let closed = try XCTUnwrap(close.range(of: "photoMode.close()"))
        XCTAssertLessThan(stop.lowerBound, closed.lowerBound, "what the camera goes back to is read before the mode closes")
        XCTAssertTrue(close.contains("session.followTrain(back.train)"))
        let trackside = try function("tracksideCamera", in: screen)
        XCTAssertTrue(trackside.contains("TracksideSpotterCamera(train: train, in: session.map3DWorld, scene: scene)"))
        XCTAssertTrue(trackside.contains("spotter.spot != nil"), "no clear spot leaves the follow as it was")
        XCTAssertTrue(try function("leavePhotoFollow", in: screen).contains("photoMode.stopTrackside()"))
        XCTAssertTrue(screen.contains(".onChange(of: scene.map { [$0.originX, $0.originY] }) { _, _ in relockTrackside() }"))
    }

    func testTheResultCardOffersTheNextStopAndTheShiftReport() throws {
        let text = try source("Map3DDriveControls.swift")
        let card = try type("private struct Map3DDriveResultCard: View {", in: text)
        for read in ["session.canContinueManualDrive", "session.driveShiftSummary", "report(in: language)", "progressText(in: language)",
                     "session.continueManualDrive()", "session.startManualDrive(assist: assist)"] {
            XCTAssertTrue(card.contains(read), read)
        }
        for identifier in ["map3D.drive.continue", "map3D.drive.again", "map3D.drive.done"] {
            XCTAssertTrue(card.contains("\"\(identifier)\""), identifier)
        }
        // The handle's frames do not check the shift again.
        let panel = try type("struct Map3DDrivePanel: View {", in: text)
        XCTAssertFalse(panel.contains("canContinueManualDrive"))
        XCTAssertTrue(panel.contains("Map3DDriveResultCard(session: session"))
        let figures = try type("private struct Map3DDriveResultFigures: View {", in: text)
        XCTAssertFalse(figures.contains("ForEach"), "measured in a ViewThatFits (CRASH101)")
        XCTAssertTrue(text.contains("DriveShiftSummary.stopNumberText(settled:"), "the heading names the stop of the shift")
    }
}
