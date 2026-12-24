import Foundation
import XCTest

/// Decision 1260 (FOLLOW-FPS-SWIFTUI, decisions 377 and 471): what a tick
/// changes on the status bar and the follow bar (the cash, the clock, the
/// followed train's speed, its trip's progress, the minutes to its next
/// stop) is read in a small view of its own, so a tick works that view out
/// again and not the bar's layouts round it, nor the 3D map. The app's
/// target does not build on Linux, so this reads the two views as text:
/// the bars themselves read none of it, and each leaf is still there,
/// reading what it shows.
final class HUDLeafIsolationSourceTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    /// What changes at most ticks: the world itself, and what the session
    /// keeps apart for the leaves.
    private static let tickReads = [
        "session.world", "session.map3DWorld", "session.shownClock", "session.viewingSpeed",
        "session.followProgress", "session.followNextStop", "session.incomePulse",
    ]

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    /// The text of the type declared by `opening` (a line at the file's
    /// top level), to its closing brace in the first column, without its
    /// comments.
    private func type(_ opening: String, in text: String, file: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), "\(file): \(opening)")
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), "\(file): \(opening)")
        return text[start.lowerBound..<end.upperBound]
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    func testTheStatusBarReadsNothingATickChanges() throws {
        let text = try source("HUDView.swift")
        let bar = try type("struct HUDView: View {", in: text, file: "HUDView.swift")
        XCTAssertTrue(bar.contains("ViewThatFits"), "the bar's four layouts")
        for read in Self.tickReads {
            XCTAssertFalse(bar.contains(read), "HUDView reads \(read): read it in a view of its own (decision 377)")
        }
        // The leaves, each reading what it shows.
        for (leaf, read) in [
            ("struct HUDCash: View {", "session.world.economy"),
            ("private struct HUDTime: View {", "session.world.clock"),
            ("struct SpeedControl: View {", "session.shownClock"),
            ("private struct ViewingReadout: View {", "session.viewingSpeed"),
        ] {
            XCTAssertTrue(try type(leaf, in: text, file: "HUDView.swift").contains(read), "\(leaf) reads \(read)")
        }
        // The two native menus are equatable views of what they show: one
        // drawn again while it is open is rebuilt (TestFlight 54.1).
        for menu in ["struct GameMenu: View, Equatable {", "private struct GameMenuRows: View {", "private struct SpeedMenu: View, Equatable {"] {
            let body = try type(menu, in: text, file: "HUDView.swift")
            for read in Self.tickReads {
                XCTAssertFalse(body.contains(read), "\(menu) reads \(read)")
            }
        }
    }

    /// Decision 1920: the game menu's value is the same bytes on every pass.
    /// SwiftUI compares bytes until it has worked out how to compare the
    /// view's type, so a closure made anew each pass, or an `@Environment`
    /// kept in it, drew the menu open on the 3D map again with every pass.
    func testTheGameMenuHoldsNoClosureAndNoEnvironment() throws {
        let text = try source("HUDView.swift")
        let menu = try type("struct GameMenu: View, Equatable {", in: text, file: "HUDView.swift")
        XCTAssertFalse(menu.contains(") -> Void"), "a closure: ask GameMenuPrompts instead")
        XCTAssertFalse(menu.contains("@Environment"), "read it in GameMenuRows or GameMenuLabel")
        // A flag before a reference leaves padding between them, whose bytes
        // are of no value and differ from pass to pass.
        let fields = menu.components(separatedBy: "\n").filter { $0.hasPrefix("    let ") }.map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(fields, [
            "let session: GameSession", "let launcher: GameLauncher", "let screen: GameScreenState", "let prompts: GameMenuPrompts",
            "let showsGoals: Bool", "let showsTourism: Bool", "let language: DisplayLanguage",
        ], "references first, then the one-byte values")
        let rows = try type("private struct GameMenuRows: View {", in: text, file: "HUDView.swift")
        XCTAssertFalse(rows.contains("alongTheme"), "the theme is GameMenuLabel's, so it does not rebuild the open menu")
    }

    func testTheFollowBarReadsNothingATickChanges() throws {
        let text = try source("FollowBar.swift")
        let bar = try type("struct FollowBar: View {", in: text, file: "FollowBar.swift")
        XCTAssertTrue(bar.contains("ViewThatFits"), "the bar's five layouts")
        for read in Self.tickReads {
            XCTAssertFalse(bar.contains(read), "FollowBar reads \(read): read it in a view of its own (decision 471)")
        }
        XCTAssertTrue(try type("private struct FollowBarProgress: View {", in: text, file: "FollowBar.swift").contains("session.followProgress"))
        XCTAssertTrue(try type("private struct FollowBarNextStop: View {", in: text, file: "FollowBar.swift").contains("session.followNextStop"))
    }

    /// Decision 1260: the bars take their colours from the environment's
    /// theme, so a chosen appearance reaches them; the two red counts keep
    /// `Theme`'s `error` pair (4.5:1 on the solid fill, ``ThemeContrastTests``).
    func testTheBarsTakeTheirColoursFromTheEnvironmentsTheme() throws {
        for file in ["HUDView.swift", "FollowBar.swift", "Map3D/Map3DFollowBars.swift"] {
            XCTAssertTrue(try source(file).contains(#"@Environment(\.alongTheme)"#), file)
        }
        let status = try source("HUDView.swift")
        let left = status.components(separatedBy: "\n").filter { $0.contains("Theme.") && !$0.contains("AlongTheme") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(left, [
            ".foregroundStyle(Theme.onError)", ".background(Capsule().fill(Theme.error))",
            ".foregroundStyle(Theme.onError)", ".background(Capsule().fill(Theme.error))",
        ])
        XCTAssertFalse(try source("FollowBar.swift").contains("Theme."), "the follow bar's colours are the theme's")
    }
}
