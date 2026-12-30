import Foundation
import XCTest

/// Decision 2432: the 2D map's comparisons and the 3D trains' frame run on
/// the app's main thread, whose stack is 1 MB. Each is in steps that are
/// never inlined, and the comparisons use no `&&` or `||`: what is right of
/// one is a closure, which in a Debug build keeps the canvas's every input
/// on the stack once more. The app is not built here, so this reads its
/// source; the frames themselves are measured with
/// `tools/stack-frames/frames.py` on the app's Debug build.
final class MainThreadStackStepsTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    /// The code from `start` to the next `end`, without its comments.
    private func code(_ file: String, from start: String, to end: String) throws -> String {
        let text = try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
        let from = try XCTUnwrap(text.range(of: start), start)
        let to = try XCTUnwrap(text.range(of: end, range: from.upperBound..<text.endIndex), end)
        return text[from.lowerBound..<to.lowerBound].components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
    }

    /// The inputs `code` compares, in order.
    private func compared(_ code: String) throws -> [String] {
        let pattern = try NSRegularExpression(pattern: #"lhs\.(\w+(?:\.stations)?) [!=]= rhs\.\1\b|MapRedraw\.(\w+)\(lhs\.world, rhs\.world"#)
        return pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            (Range(match.range(at: 1), in: code) ?? Range(match.range(at: 2), in: code)).map { String(code[$0]) }
        }
    }

    /// Every step after the first function is kept out of its caller.
    private func assertNeverInlined(_ code: String, _ function: String, steps: Int, line: UInt = #line) {
        let lines = code.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let found = lines.indices.filter { lines[$0].hasPrefix(function) }
        XCTAssertEqual(found.count, steps, "steps", line: line)
        for index in found { XCTAssertEqual(lines[index - 1], "@inline(never)", lines[index], line: line) }
    }

    func testTheMapCanvasComparesInSteps() throws {
        let code = try code("MapView.swift", from: "nonisolated static func == (lhs: MapCanvas,", to: "    var body: some View {")
        XCTAssertNil(code.range(of: #"&&|\|\|"#, options: .regularExpression), "a comma or an `if` instead")
        assertNeverInlined(code, "nonisolated private static func ", steps: 8)
        // As before the steps, in the same order: what is drawn again and
        // the reason the readout gives do not change.
        XCTAssertEqual(try compared(code), [
            "part", "drawsLabels", "camera", "layers", "linePalette", "differentiateWithoutColor",
            "drawsLabels", "camera", "layers", "linePalette",
            "sameRailway", "network", "expansion", "expansionClear", "edges",
            "lines", "routePreview", "flowVersion", "lineCodes", "journey", "journeyProgress",
            "buses", "roads", "cableways", "ferries", "airRoutes",
            "waitingCounts", "labels",
            "sameStations", "selectedTrainID", "highlightedTrainID", "selectedStationID", "network", "building", "traffic",
            "edges", "lines", "routePreview", "lights", "lineCodes",
        ])
    }

    func testTheLabelCanvasComparesInSteps() throws {
        let code = try code("MapView.swift", from: "nonisolated static func == (lhs: MapLabelCanvas,", to: "    var body: some View {")
        XCTAssertNil(code.range(of: #"&&|\|\|"#, options: .regularExpression), "a comma or an `if` instead")
        assertNeverInlined(code, "nonisolated private static func ", steps: 3)
        XCTAssertEqual(try compared(code), [
            "part", "camera", "layers", "clearBottom",
            "sameNames", "labels", "lineCodes", "linePalette",
            "world.stations", "waitingCounts",
            "sameNames", "network", "routePreview", "edges",
        ])
    }

    /// The trains' frame adds its parts in the order it always has.
    func testTheTrainFrameIsLaidInSteps() throws {
        let file = "Map3D/Map3DTrainFeed.swift"
        let frame = try code(file, from: "    func frame(in scene: Map3DScene,", to: "    // MARK: The steps of a frame")
        var at = frame.startIndex
        for step in ["manualDrive?(now)", "laidTrains(", "steamTravelTracker.step(", "readFollowedSpeed(", "addTrackMarks(", "addRealTrains(",
                     "hearPassingTrains(", "addCableways(", "addFerries(", "addMuseum(", "addAircraft(", "addSanta(", "addCoaches(",
                     "addSceneDetails(", "addMicroAnimations(", "addCutaways(", "addYellowTit("] {
            let found = try XCTUnwrap(frame.range(of: step, range: at..<frame.endIndex), step)
            at = found.upperBound
        }
        XCTAssertFalse(frame.contains("if let models"), "a copy of the models in the frame itself")
        let steps = try code(file, from: "    // MARK: The steps of a frame", to: "    func trainBoards(")
        assertNeverInlined(steps, "private func ", steps: 14)
    }
}
