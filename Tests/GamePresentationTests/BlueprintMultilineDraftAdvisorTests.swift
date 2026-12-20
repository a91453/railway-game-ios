import Foundation
import GameCore
import GamePresentation
import XCTest

@MainActor
final class BlueprintMultilineDraftAdvisorTests: XCTestCase {
    private typealias Advisor = BlueprintMultilineDraftAdvisor
    private typealias Spec = BlueprintMultilineDraftSpec

    func testAllCataloguePlansLoadWithTheirPhaseAndOptionalSampleFunding() throws {
        XCTAssertEqual(Spec.scenarios.count, 12)
        XCTAssertNil(Advisor(scenarioID: "unknown"))
        for scenario in Spec.scenarios {
            var advisor = try XCTUnwrap(Advisor(scenarioID: scenario.id))
            XCTAssertEqual(advisor.draft.lines.map(\.id), scenario.lineIDs)
            XCTAssertEqual(advisor.draft.stations.map(\.id), scenario.stationIDs)
            XCTAssertEqual(advisor.selection, scenario.selection)
            XCTAssertFalse(advisor.usesScenarioFunds)
            XCTAssertNil(advisor.trial)
            advisor.usesScenarioFunds = true
            advisor.simulate(balance: .zero)
            XCTAssertEqual(advisor.trial?.codes, scenario.expected, scenario.id)
        }
    }

    func testAllFiveCostsAndTheRidershipUseTheSameSelection() throws {
        var advisor = try XCTUnwrap(Advisor.initial)
        let full = advisor.quote(balance: .zero)
        XCTAssertEqual(full.cost.trackCredits, 14_175_945_000)
        XCTAssertEqual(full.cost.landCredits, 753_812_500)
        XCTAssertEqual(full.cost.buildingCredits, 675_000_000)
        XCTAssertEqual(full.cost.stationCredits, 7_320_000_000)
        XCTAssertEqual(full.cost.crossoverCredits, 310_000_000)
        XCTAssertEqual(full.cost.totalCredits, 23_234_757_500)
        XCTAssertEqual(full.estimate.ridersPerDay, 118_620)
        XCTAssertEqual(full.estimate.paybackDays, 13_767)
        let atGrade = try XCTUnwrap(Advisor(scenarioID: "seaBridgeAtGrade"))
        XCTAssertEqual(
            Set((advisor.stretches + atGrade.stretches).map { $0.segment.tier }),
            Set(BlueprintMultilineDraftElevationTier.allCases)
        )
        XCTAssertEqual(Set(advisor.stretches.map { $0.segment.water }), Set(BlueprintMultilineDraftWaterCrossing.allCases))
        XCTAssertEqual(Set(advisor.stretches.map { $0.segment.tracks }), Set(BlueprintMultilineDraftTrackCount.allCases))

        advisor.selectPhase(.phase1Only)
        let first = advisor.quote(balance: .zero)
        XCTAssertEqual(first.cost.lineIDs, ["L1", "L2", "L4"])
        XCTAssertEqual(first.estimate.ridersPerDay, 97_344)
        XCTAssertTrue(advisor.stretches.allSatisfy { $0.phase == .phase1 })
        advisor.selectPhase(.phase2AfterPhase1)
        let second = advisor.quote(balance: .zero)
        XCTAssertEqual(second.cost.lineIDs, ["L3", "L5", "L6"])
        XCTAssertEqual(second.cost.stationCount, 2)
        XCTAssertEqual(second.cost.stationCredits, 1_520_000_000)
        XCTAssertEqual(second.estimate.paybackDays, 5_874)
        XCTAssertEqual(advisor.stretches.map(\.lineID), second.cost.lineIDs)
        XCTAssertEqual(first.cost.totalCredits + second.cost.totalCredits, full.cost.totalCredits)
        advisor.selectScenario("phase1Core")
        advisor.selectPhase(.phase2AfterPhase1)
        XCTAssertTrue(advisor.stretches.isEmpty)
        XCTAssertEqual(advisor.quote(balance: .zero).blockers, [.emptySelection])
    }

    func testChangingAnUnderwaterTunnelToAQuadrupleSeaBridgeRepricesTheNetwork() throws {
        var advisor = try XCTUnwrap(Advisor.initial)
        let tunnel = try XCTUnwrap(advisor.stretches.first { $0.lineID == "L3" })
        XCTAssertEqual(tunnel.trackCredits, 6_347_250_000)
        XCTAssertEqual(tunnel.landCredits, 0)
        var choice = tunnel.construction
        choice.water = .baySeaBridge
        advisor.revise(tunnel.id, to: choice)
        advisor.simulate(balance: 40_000_000_000)
        XCTAssertEqual(advisor.trial?.blockers, [.waterTier(line: "L3", segment: 0)])
        XCTAssertNil(advisor.trial?.receipt)
        advisor.selectPhase(.phase1Only)
        XCTAssertTrue(advisor.hasHiddenConstructionIssue(advisor.quote(balance: .zero)))
        advisor.selectPhase(.allPhases)
        XCTAssertFalse(advisor.hasHiddenConstructionIssue(advisor.quote(balance: .zero)))
        advisor.simulate(balance: 40_000_000_000)

        choice.tier = .highViaduct
        choice.tracks = .quadruple
        advisor.revise(tunnel.id, to: choice)
        XCTAssertNil(advisor.trial)
        let bridge = try XCTUnwrap(advisor.stretches.first { $0.id == tunnel.id })
        XCTAssertEqual(bridge.trackCredits, 7_027_020_000)
        XCTAssertEqual(bridge.landCredits, 0)
        let result = advisor.quote(balance: 40_000_000_000)
        XCTAssertTrue(result.isApproved)
        XCTAssertEqual(result.cost.totalCredits, 23_914_527_500)
        XCTAssertEqual(result.estimate.paybackDays, 14_343)
        XCTAssertEqual(advisor.stretches.reduce(0) { $0 + $1.trackCredits }, result.cost.trackCredits)
        XCTAssertEqual(advisor.stretches.reduce(0) { $0 + $1.landCredits }, result.cost.landCredits)
    }

    func testSharedTrackHasOneEditorAndTheSameConstructionOnBothLines() throws {
        var advisor = try XCTUnwrap(Advisor(scenarioID: "gaugeClash"))
        XCTAssertEqual(advisor.stretches.count, 2)
        let shared = try XCTUnwrap(advisor.stretches.first { $0.id == "S04~S07" })
        var choice = shared.construction
        choice.tracks = .single
        advisor.revise(shared.id, to: choice)
        let result = advisor.quote(balance: .zero)
        XCTAssertEqual(result.blockers, [.crossoverSingle(line: "L4", segment: 0), .gaugeMix(pair: "S04~S07")])
        XCTAssertEqual(advisor.stretches.reduce(0) { $0 + $1.trackCredits }, result.cost.trackCredits)
    }

    func testCashOnlyIsAtomicEvenOneMinorUnitShortAndUndoRestoresExactly() throws {
        var advisor = try XCTUnwrap(Advisor.initial)
        let cash: Money = 23_234_757_499
        let ledger = advisor.ledger(balance: cash)
        XCTAssertEqual(ledger.cashCredits, 23_234_757_499)
        XCTAssertEqual(ledger.creditLimitCredits, 0)
        XCTAssertEqual(ledger.reserveBufferCredits, 0)
        XCTAssertEqual(advisor.ledger(balance: Money(Int64.min)).cashCredits, 0)
        advisor.simulate(balance: cash)
        XCTAssertEqual(advisor.trial?.blockers, [.insufficientFunds(shortfallCredits: 1)])
        XCTAssertEqual(advisor.trial?.ledgerAfter, ledger)
        XCTAssertNil(advisor.trial?.receipt)
        advisor.previewUndo()
        XCTAssertNil(advisor.undoOutcome)

        advisor.simulate(balance: 23_234_757_500)
        let receipt = try XCTUnwrap(advisor.trial?.receipt)
        XCTAssertEqual(receipt.lineIDs, ["L1", "L2", "L3", "L4", "L5", "L6"])
        XCTAssertEqual(receipt.after.cashCredits, 0)
        XCTAssertEqual(receipt.creditDrawnCredits, 0)
        advisor.previewUndo()
        XCTAssertEqual(Spec.undoFeeCredits, 0)
        XCTAssertEqual(advisor.undoOutcome, .restored(advisor.ledger(balance: 23_234_757_500)))
    }

    func testEveryChangeInvalidatesTheReceiptAndUndo() throws {
        var advisor = try XCTUnwrap(Advisor.initial)
        advisor.usesScenarioFunds = true
        advisor.simulate(balance: .zero)
        XCTAssertEqual(advisor.trial?.receipt?.creditDrawnCredits, 3_234_757_500)
        advisor.previewUndo()
        XCTAssertEqual(advisor.undoOutcome, .restored(advisor.scenario.ledger))
        advisor.selectPhase(.phase1Only)
        XCTAssertNil(advisor.trial)
        XCTAssertNil(advisor.undoOutcome)
        advisor.simulate(balance: .zero)
        advisor.selectScenario("airportExpress")
        XCTAssertNil(advisor.trial)
        XCTAssertEqual(advisor.selection, .allPhases)
        XCTAssertTrue(advisor.usesScenarioFunds)
        advisor.simulate(balance: .zero)
        advisor.previewUndo()
        advisor.usesScenarioFunds = false
        XCTAssertNil(advisor.trial)
        XCTAssertNil(advisor.undoOutcome)
    }

    func testAllPickerLabelsAndReachableBlockersAreTranslated() throws {
        func check(_ text: (DisplayLanguage) -> String) {
            for language in DisplayLanguage.allCases {
                let rendered = text(language)
                XCTAssertFalse(rendered.isEmpty)
                XCTAssertFalse(rendered.contains("{0}"))
                if language != .english { XCTAssertNotEqual(rendered, text(.english)) }
            }
        }
        check { Advisor.title(in: $0) }
        for item in Spec.scenarios {
            check { Advisor.scenarioTitle(item.id, in: $0) }
            var advisor = try XCTUnwrap(Advisor(scenarioID: item.id))
            advisor.usesScenarioFunds = true
            for phase in BlueprintMultilineDraftSelection.allCases {
                advisor.selectPhase(phase)
                for issue in advisor.quote(balance: .zero).blockers {
                    check { Advisor.reason(issue, in: $0) }
                }
            }
        }
        for phase in BlueprintMultilineDraftSelection.allCases { check { Advisor.phaseTitle(phase, in: $0) } }
        for tier in BlueprintMultilineDraftElevationTier.allCases { check { Advisor.tierTitle(tier, in: $0) } }
        for water in BlueprintMultilineDraftWaterCrossing.allCases { check { Advisor.waterTitle(water, in: $0) } }
        for tracks in BlueprintMultilineDraftTrackCount.allCases { check { Advisor.trackTitle(tracks, in: $0) } }
    }

    func testOpeningSimulatingAndUndoingLeaveTheWorldAndSingleLineDraftAlone() throws {
        let session = GameSession(world: .newGame(balance: 30_000_000_000, land: []))
        let before = session.world
        let revision = session.commandRevision
        let draft = session.lineDraft
        let path = LinesPanelPage.path([.blueprint], opened: false)
        XCTAssertEqual(path, [.blueprint])
        session.linesPanelPathChanged(to: path)
        var advisor = try XCTUnwrap(Advisor.initial)
        advisor.simulate(balance: session.world.economy.balance)
        XCTAssertEqual(advisor.trial?.ledgerAfter.cashCredits, 6_765_242_500)
        advisor.previewUndo()
        XCTAssertEqual(advisor.undoOutcome, .restored(advisor.ledger(balance: before.economy.balance)))
        session.linesPanelPathChanged(to: [])
        XCTAssertEqual(session.lineDraft, draft)
        XCTAssertEqual(session.commandRevision, revision)
        XCTAssertEqual(session.world, before)
    }

    func testPanelWiresTheReadOnlyControls() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let panel = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/LinesPanel.swift"), encoding: .utf8)
        XCTAssertTrue(panel.contains("NavigationLink(value: LinesPanelPage.blueprint)"))
        XCTAssertTrue(panel.contains("case .blueprint:"))
        let page = try XCTUnwrap(panel.components(separatedBy: "private struct BlueprintMultilinePanel: View").dropFirst().first)
        for id in ["scenario", "phase", "simulate", "undo", "total", "balance", "riders", "payback", "verdict", "undoFee"] {
            XCTAssertTrue(page.contains(".accessibilityIdentifier(\"blueprint.\(id)\")"), id)
        }
        XCTAssertTrue(page.contains("advisor.simulate(balance: session.world.economy.balance)"))
        XCTAssertTrue(page.contains("advisor.previewUndo()"))
        XCTAssertFalse(page.contains("session.apply("))
        XCTAssertFalse(page.contains("session.undo("))
    }

    /// Decision 1687: SwiftUI `Form` / `List` treats an opaque `EquatableView`
    /// (`TickStable`) or `AnyView` as a single row cell. Wrapping a `Section`
    /// (or multiple sections) inside `TickStable` squashes all text and
    /// controls onto one overlapping row on iPad/iOS. Guard every view file
    /// under `RailwayGameApp/Views` so this layout collapse cannot recur.
    func testTickStableNeverWrapsFormSections() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let viewsDir = root.appendingPathComponent("RailwayGameApp/Views")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(
            at: viewsDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ))

        let tickStablePattern = try NSRegularExpression(pattern: #"TickStable\s*\("#)
        let formOrListPattern = try NSRegularExpression(pattern: #"\b(?:Form|List)\s*(?:\([^)]*\))?\s*\{"#)
        let sectionWordPattern = try NSRegularExpression(pattern: #"\bSection\b"#)

        func balancedBraceBody(in source: String, from openBraceIndex: String.Index) -> String? {
            var depth = 0
            var cursor = openBraceIndex
            let bodyStart = source.index(after: openBraceIndex)
            while cursor < source.endIndex {
                let ch = source[cursor]
                if ch == "{" { depth += 1 }
                else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(source[bodyStart..<cursor])
                    }
                }
                cursor = source.index(after: cursor)
            }
            return nil
        }

        func balancedParenEnd(in source: String, from openParenIndex: String.Index) -> String.Index? {
            var depth = 0
            var cursor = openParenIndex
            while cursor < source.endIndex {
                let ch = source[cursor]
                if ch == "(" { depth += 1 }
                else if ch == ")" {
                    depth -= 1
                    if depth == 0 {
                        return cursor
                    }
                }
                cursor = source.index(after: cursor)
            }
            return nil
        }

        var scannedFiles = 0
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            scannedFiles += 1
            let relative = fileURL.path.replacingOccurrences(of: viewsDir.path + "/", with: "")
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            let fullRange = NSRange(source.startIndex..<source.endIndex, in: source)

            // 1. No TickStable closure outside a native Menu may contain Section.
            for match in tickStablePattern.matches(in: source, range: fullRange) {
                guard let matchRange = Range(match.range, in: source),
                      let openParen = source[matchRange].lastIndex(of: "("),
                      let closeParen = balancedParenEnd(in: source, from: openParen),
                      let openBrace = source[closeParen...].firstIndex(of: "{"),
                      let body = balancedBraceBody(in: source, from: openBrace)
                else { continue }
                let firstCodeLine = body
                    .split(separator: "\n", omittingEmptySubsequences: true)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .first { !$0.hasPrefix("//") } ?? ""
                if firstCodeLine.hasPrefix("Menu") { continue }
                let bodyRange = NSRange(body.startIndex..<body.endIndex, in: body)
                XCTAssertNil(
                    sectionWordPattern.firstMatch(in: body, range: bodyRange),
                    "\(relative) wraps a Form/List Section inside TickStable; keep Section directly under Form/List and wrap only the individual Picker/Menu row."
                )
            }

            // 2. No Form/List may place TickStable or AnyView directly at top level.
            for match in formOrListPattern.matches(in: source, range: fullRange) {
                guard let matchRange = Range(match.range, in: source),
                      let openBrace = source[matchRange].lastIndex(of: "{"),
                      let body = balancedBraceBody(in: source, from: openBrace)
                else { continue }
                var braceDepth = 0
                for rawLine in body.split(separator: "\n", omittingEmptySubsequences: false) {
                    let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                    if braceDepth == 0 && !trimmed.hasPrefix("//") {
                        XCTAssertFalse(
                            trimmed.contains("TickStable(") || trimmed.contains("AnyView("),
                            "\(relative) puts TickStable/AnyView directly inside Form/List (`\(trimmed)`), which collapses rows on top of each other."
                        )
                    }
                    for ch in rawLine {
                        if ch == "{" { braceDepth += 1 }
                        else if ch == "}" { braceDepth -= 1 }
                    }
                }
            }
        }
        XCTAssertGreaterThan(scannedFiles, 20)

        // 3. Explicit regression assertions on the two previously broken screens.
        let mapLayerSheetCode = try String(contentsOf: viewsDir.appendingPathComponent("MapLayerSheet.swift"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        XCTAssertFalse(mapLayerSheetCode.contains("AnyView"), "MapLayerSheet must stay generic over @ViewBuilder MapStyle instead of erasing its top Section to AnyView.")

        let mapView = try String(contentsOf: viewsDir.appendingPathComponent("MapView.swift"), encoding: .utf8)
        let storedSheet = try XCTUnwrap(mapView.components(separatedBy: "struct StoredMapLayerSheet: View").dropFirst().first)
            .components(separatedBy: "private struct MapFrameReadout").first ?? ""
        XCTAssertFalse(storedSheet.contains("AnyView("), "StoredMapLayerSheet.mapStyleSection must not erase Section to AnyView.")
    }
}
