import Foundation
import XCTest

/// Decision 2271 (TestFlight 182, a saved game opened on an iPad): each
/// modifier wraps the view's type once more, and the runtime works a type
/// out from its name by recursion. A screen written as one long expression
/// ran out of the main thread's 1 MB of stack there: 139 calls deep in
/// `decodeMangledType`, under a view builder whose own frame was 99 KB.
///
/// The app's target does not build on Linux, so this reads the views as
/// text: how many modifiers stand in one chain, and whether the parts split
/// off are still used as types of their own. What it cannot see, the length
/// of the types' names in the built app, is measured by hand
/// (`docs/decisions/2271.md`).
final class SwiftUIManglerDepthGuardTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    /// The most modifiers one chain may have, in any view.
    private static let limit = 15
    /// The chains longer than that before this guard, by file: they may
    /// only get shorter, and then leave this list.
    private static let longer = ["MiniMapView.swift": 24]
    /// The most modifiers in one group split off a screen.
    private static let groupLimit = 8
    /// The screens split into types of their own, with how many parts at
    /// least each is in.
    private static let split = [
        "Map3D/Map3DPreviewScreen.swift": 15, "Map3D/Map3DOverlayViews.swift": 9, "MapView.swift": 20,
        "ContentView.swift": 6, "LinesPanel.swift": 30, "StationPanel.swift": 25, "SettingsView.swift": 15,
        "EconomyPanel.swift": 16, "NetworkControls.swift": 6, "MelodyWorkshopView.swift": 3,
        "RealWorldPicker.swift": 2, "FleetOverviewSheet.swift": 2,
    ]

    /// A chain of modifiers: how many, and the line of the first.
    private struct Chain: Equatable {
        var count: Int
        let line: Int
    }

    func testNoViewChainsTooManyModifiers() throws {
        let files = try XCTUnwrap(FileManager.default.enumerator(at: Self.views, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 100, "the scan finds the app's views")
        var longest: [String: Int] = [:]
        for file in files {
            let name = file.lastPathComponent
            for chain in Self.chains(in: try String(contentsOf: file, encoding: .utf8)) where chain.count > Self.limit {
                longest[name] = max(longest[name] ?? 0, chain.count)
                XCTAssertLessThanOrEqual(chain.count, Self.longer[name] ?? Self.limit, """
                    \(name):\(chain.line) chains \(chain.count) modifiers: move groups of them \
                    into `ViewModifier`s of their own (decision 2271)
                    """)
            }
        }
        XCTAssertEqual(longest, Self.longer, "a chain listed got shorter: write its new length, or take it off the list")
    }

    /// Each group split off holds few modifiers, and each part is used only
    /// as a type of its own: called straight from another builder, all of
    /// its type would be part of that one's again.
    func testTheSplitScreensStaySplit() throws {
        for (file, least) in Self.split {
            let lines = try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8).components(separatedBy: "\n")
            let parts = Self.parts(in: lines)
            XCTAssertGreaterThanOrEqual(parts.count, least, "\(file): parts of their own")
            for (index, line) in lines.enumerated() {
                let text = line.trimmingCharacters(in: .whitespaces)
                let use = text.hasPrefix("case ") ? text.components(separatedBy: ": ").last ?? text : text
                let name = String(use.prefix { $0.isLetter || $0.isNumber })
                let rest = use.dropFirst(name.count)
                if parts.contains(name), rest.isEmpty || (rest.hasPrefix("(") && rest.hasSuffix(")")) {
                    XCTFail("\(file):\(index + 1) uses \(name) as it is: use the view that holds it (decision 2271)")
                }
            }
            for name in parts {
                guard let start = lines.firstIndex(where: { $0.contains("private func \(name)(_ content: some View") }) else { continue }
                let end = try XCTUnwrap(lines[start...].firstIndex(of: "    }"), "\(file): \(name)")
                let most = Self.chains(in: lines[start...end].joined(separator: "\n")).map(\.count).max() ?? 0
                XCTAssertLessThanOrEqual(most, Self.groupLimit, "\(file): \(name) has \(most) modifiers: split it (decision 2271)")
            }
        }
    }

    /// The scan itself: what counts as one chain.
    func testTheScanCountsAChain() {
        let text = """
            Color.clear
                // A comment, and a blank line.

                .padding(4)
                #if DEBUG
                .task { await work() }
                #endif
                .onChange(of: value) { _, new in
                    Text(verbatim: "a")
                        .font(.body)
                }
                .sheet(item: $item, onDismiss: {
                    item = nil
                }) { item in
                    show(item)
                }
                .hidden()
            Text(verbatim: "b")
                .bold()
            """
        XCTAssertEqual(Self.chains(in: text).map(\.count).sorted(), [1, 1, 5])
        XCTAssertEqual(Self.parts(in: ["        var body: some View { host.stopsSection(line) }", "        host.other()"]), ["stopsSection"])
    }

    /// The runs of modifiers at one indentation, each to the next line
    /// there that is not one of them or the end of one.
    private static func chains(in text: String) -> [Chain] {
        var found: [Chain] = []
        var open: [Int: Chain] = [:]
        for (index, line) in text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).enumerated() {
            let indent = line.prefix { $0 == UInt8(ascii: " ") }.count
            let code = line.dropFirst(indent)
            guard let first = code.first, first != UInt8(ascii: "#"), !code.starts(with: "//".utf8) else { continue }
            for deeper in open.keys where deeper > indent {
                if let chain = open.removeValue(forKey: deeper) { found.append(chain) }
            }
            if isModifier(code) {
                open[indent, default: Chain(count: 0, line: index + 1)].count += 1
            } else if !"})]".utf8.contains(first), let chain = open.removeValue(forKey: indent) {
                found.append(chain)
            }
        }
        return found + open.values
    }

    /// Whether `code` starts with `.name(`, `.name {` or is `.name`.
    private static func isModifier(_ code: Substring.UTF8View) -> Bool {
        guard code.first == UInt8(ascii: "."), let letter = code.dropFirst().first,
              (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(letter) else { return false }
        let rest = code.dropFirst().drop { byte in
            byte == UInt8(ascii: "_") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20)
        }.drop { $0 == UInt8(ascii: " ") }
        return rest.first.map { $0 == UInt8(ascii: "(") || $0 == UInt8(ascii: "{") } ?? true
    }

    /// The members of a screen that a view or modifier of its own shows
    /// (`{ host.name… }`).
    private static func parts(in lines: [String]) -> Set<String> {
        Set(lines.compactMap { line in
            guard line.contains("some View {"), let host = line.range(of: "{ host.", options: .backwards) else { return nil }
            return String(line[host.upperBound...].prefix { $0.isLetter || $0.isNumber })
        })
    }
}
