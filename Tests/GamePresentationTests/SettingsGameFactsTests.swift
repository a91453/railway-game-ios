import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1920: the settings are drawn again only when what they show of
/// the game changes. Drawn again on every tick, they lost most presses of
/// their switches while the game ran.
@MainActor
final class SettingsGameFactsTests: XCTestCase {
    func testTheClockLeavesTheFactsAsTheyAre() {
        let session = GameSession(world: DemoWorld.make(in: .english))
        let before = SettingsGameFacts(of: session)
        let note = session.problemReportGame
        session.setSpeed(.fastest)
        session.advance(ticks: 600)
        XCTAssertNotEqual(session.problemReportGame, note, "The game ran on")
        XCTAssertEqual(SettingsGameFacts(of: session), before)
    }

    func testAChoiceInTheSettingsChangesThem() throws {
        let session = GameSession(world: DemoWorld.make(in: .english))
        let before = SettingsGameFacts(of: session)
        XCTAssertFalse(before.eventsAreFixed)
        let other: DisruptionLevel = before.disruptionLevel == .light ? .standard : .light
        session.setDisruptionLevel(other)
        let after = SettingsGameFacts(of: session)
        XCTAssertNotEqual(after, before)
        XCTAssertEqual(after.disruptionLevel, other)
        XCTAssertEqual(after.holidayCountry, session.world.disruptions?.country)
        XCTAssertEqual(after.rules, NewGameRules(of: session.world))
        XCTAssertEqual(after.language, session.language)
    }

    /// The pages draw nothing from the world: only the part round them reads
    /// it. The three places left run when something is opened or pressed.
    func testTheSettingsPageDrawsNothingFromTheWorld() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/SettingsView.swift"), encoding: .utf8)
        let lines = source.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(lines.filter { $0.contains("session.world") && !$0.hasPrefix("///") }, [
            "draft: MelodyDraft(newIn: session.world, language: DisplayLanguage.app),",
            "if let session { airportDays = await AirCollection.airportDays(of: session.world) }",
            "let world = session.world",
        ])
        XCTAssertFalse(lines.contains { $0.contains("session.problemReportGame") && !$0.hasPrefix("///") })
        for page in ["TickStable(StableKey(facts, session.map(ObjectIdentifier.init))) {", "TickStable(ObjectIdentifier(session)) {"] {
            XCTAssertTrue(lines.contains(page), page)
        }
    }
}
