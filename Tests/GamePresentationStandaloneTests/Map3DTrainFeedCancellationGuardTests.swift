import Foundation
import XCTest

/// Decision 2585: guards every `Task.detached` site in `Map3DTrainFeed.swift`
/// so background train-board anchor measurement, real coach route loading, and
/// airport traffic counting all check `Task.isCancelled` at safe points and
/// never regress `tools/ui-checks/ui_hygiene_guard.py`.
///
/// `RailwayGameApp` does not build on Linux, so this test inspects the source
/// directly (as `PhotoAndShowcaseUIAuditTests` and `MainThreadStackStepsTests`
/// do) and verifies the three detached tasks and their cancellation handles.
final class Map3DTrainFeedCancellationGuardTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let feedURL = repoRoot.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DTrainFeed.swift")
    private static let guardURL = repoRoot.appendingPathComponent("tools/ui-checks/ui_hygiene_guard.py")

    private func loadSource(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    private func functionBody(startingWith signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: signature), "Missing signature: \(signature)")
        let linePrefix = source[..<start.lowerBound].components(separatedBy: "\n").last ?? ""
        let indent = String(linePrefix.prefix { $0 == " " })
        let end = try XCTUnwrap(
            source.range(of: "\n\(indent)}\n", range: start.upperBound..<source.endIndex),
            "Missing closing brace for: \(signature)"
        )
        return String(source[start.lowerBound..<end.upperBound])
    }

    /// Extracts every `Task.detached(...) { ... }` body from `source` by
    /// brace-matching (ignoring single-line comments).
    private func detachedTaskBodies(in source: String) -> [String] {
        let codeOnly = source
            .components(separatedBy: "\n")
            .map { line -> String in
                if let comment = line.range(of: "//") {
                    return String(line[..<comment.lowerBound])
                }
                return line
            }
            .joined(separator: "\n")

        var bodies: [String] = []
        var searchStart = codeOnly.startIndex
        while let match = codeOnly.range(of: "Task.detached", range: searchStart..<codeOnly.endIndex) {
            guard let openBrace = codeOnly.range(of: "{", range: match.upperBound..<codeOnly.endIndex)?.lowerBound else {
                break
            }
            var depth = 0
            var cursor = openBrace
            var closeBrace: String.Index?
            while cursor < codeOnly.endIndex {
                let ch = codeOnly[cursor]
                if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        closeBrace = cursor
                        break
                    }
                }
                cursor = codeOnly.index(after: cursor)
            }
            guard let end = closeBrace else { break }
            bodies.append(String(codeOnly[openBrace...end]))
            searchStart = codeOnly.index(after: end)
        }
        return bodies
    }

    func testAllDetachedTasksInTrainFeedHaveCancellationGuards() throws {
        let feed = try loadSource(Self.feedURL)
        let bodies = detachedTaskBodies(in: feed)
        XCTAssertEqual(bodies.count, 3, "Expected 3 Task.detached blocks in Map3DTrainFeed.swift")
        for (index, body) in bodies.enumerated() {
            let checks = body.components(separatedBy: "Task.isCancelled").count - 1
            XCTAssertGreaterThanOrEqual(
                checks, 2,
                "Detached task #\(index + 1) must check Task.isCancelled before work and before main-actor handoff"
            )
        }
    }

    func testTrainBoardsCoachRoutesAndAirTrafficCheckCancellationAtSafePoints() throws {
        let feed = try loadSource(Self.feedURL)

        let trainBoards = try functionBody(startingWith: "func trainBoards(", in: feed)
        XCTAssertTrue(trainBoards.contains("measuringTask.replace(with: Task.detached(priority: .utility)"))
        XCTAssertGreaterThanOrEqual(trainBoards.components(separatedBy: "guard !Task.isCancelled else { return }").count - 1, 2)

        let coachRoutes = try functionBody(startingWith: "private static func readCoachRoutes()", in: feed)
        XCTAssertTrue(coachRoutes.contains("Task.detached(priority: .utility)"))
        XCTAssertGreaterThanOrEqual(coachRoutes.components(separatedBy: "!Task.isCancelled").count - 1, 4)

        let aircraft = try functionBody(startingWith: "private func laidAircraft(", in: feed)
        XCTAssertTrue(aircraft.contains("airTrafficTask.cancel()"))
        XCTAssertTrue(aircraft.contains("airTrafficTask.replace(with: Task.detached(priority: .userInitiated)"))
        XCTAssertGreaterThanOrEqual(aircraft.components(separatedBy: "guard !Task.isCancelled else { return }").count - 1, 2)

        let update = try functionBody(startingWith: "func update(session: GameSession, palette: LinePalette)", in: feed)
        XCTAssertTrue(update.contains("airTrafficTask.cancel()"), "Switching sessions must cancel stale air-traffic counting")
    }

    func testUiHygieneGuardAllowlistTightenedTrainFeedToZero() throws {
        let guardSource = try loadSource(Self.guardURL)
        XCTAssertFalse(
            guardSource.contains("RailwayGameApp/Views/Map3D/Map3DTrainFeed.swift"),
            "Map3DTrainFeed.swift should have zero legacy unprotected Task.detached allowance"
        )
    }
}
