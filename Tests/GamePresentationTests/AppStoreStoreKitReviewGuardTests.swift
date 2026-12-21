import Foundation
import GamePresentation
import XCTest

final class AppStoreStoreKitReviewGuardTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    // Keep only the identifier literal among strings. Comments, sample strings
    // and the project's test-only compilation branches cannot supply evidence.
    private func releaseCode(_ source: String) -> String {
        let marked = source.replacingOccurrences(
            of: #""settings.purchases.restore""#, with: "RESTORE_IDENTIFIER_LITERAL"
        )
        let stripped = marked.replacingOccurrences(
            of: #"(?s)/\*.*?\*/|//[^\n]*|""".*?"""|"(?:\\.|[^"\\])*""#,
            with: " ", options: .regularExpression
        )
        var branches = [(excluded: Bool, skipElse: Bool)]()
        var code = ""
        for line in stripped.components(separatedBy: "\n") {
            let compact = line.filter { !$0.isWhitespace }
            if compact.hasPrefix("#if") {
                let testOnly = ["#ifDEBUG", "#ifTEST_SWITCHES", "#ifDEBUG||TEST_SWITCHES",
                                 "#ifTEST_SWITCHES||DEBUG"].contains(compact)
                branches.append((testOnly, compact == "#if!DEBUG" || compact == "#if!TEST_SWITCHES"))
            } else if compact == "#else" || compact.hasPrefix("#elseif") {
                if let branch = branches.popLast() {
                    branches.append((branch.skipElse, branch.skipElse))
                }
            } else if compact == "#endif" {
                _ = branches.popLast()
            } else if !branches.contains(where: \.excluded) {
                code += line + "\n"
            }
        }
        return code
    }

    private func appCode() throws -> String {
        let base = Self.root.appendingPathComponent("RailwayGameApp")
        let files = try XCTUnwrap(FileManager.default.enumerator(atPath: base.path))
            .compactMap { $0 as? String }.filter { path in
                path.hasSuffix(".swift") && !path.hasSuffix("Tests.swift")
                    && !path.split(separator: "/").contains { $0.hasSuffix("Tests") }
            }.sorted()
        XCTAssertTrue(files.contains("Views/SettingsView.swift"))
        return try files.map { releaseCode(try read("RailwayGameApp/\($0)")) }.joined(separator: "\n")
    }

    private func missingRestoreRequirements(_ code: String) -> [String] {
        guard code.range(of: #"\.\s*purchase(?:AllRegions)?\s*\("#, options: .regularExpression) != nil
        else { return [] }
        var missing = [String]()
        let hasAppStoreSync = code.range(of: #"\bAppStore\s*\.\s*sync\s*\(\s*\)"#, options: .regularExpression) != nil
        let hasCoordinatorRestore = code.range(of: #"\.\s*restorePurchases\s*\("#, options: .regularExpression) != nil
        if !hasAppStoreSync && !hasCoordinatorRestore {
            missing.append("AppStore.sync()")
        }
        if code.range(of: #"\.\s*accessibilityIdentifier\s*\(\s*RESTORE_IDENTIFIER_LITERAL\s*\)"#,
                      options: .regularExpression) == nil {
            missing.append("settings.purchases.restore")
        }
        return missing
    }

    func testLivePurchasesRequireRestore() throws {
        XCTAssertEqual(missingRestoreRequirements(try appCode()), [])
    }

    /// Decision 1791: because the app delegates restore to
    /// `coordinator.restorePurchases()`, verify that `LiveStoreKit2Client.syncAndRestore()`
    /// inside `AppStoreIAPCoordinator.swift` actually calls `AppStore.sync()`.
    func testCoordinatorLiveRestoreCallsAppStoreSync() throws {
        let coordinator = try read("Sources/GamePresentation/AppStoreIAPCoordinator.swift")
        let clientStart = try XCTUnwrap(coordinator.range(of: "public actor LiveStoreKit2Client"))
        let syncStart = try XCTUnwrap(coordinator.range(of: "public func syncAndRestore()", range: clientStart.upperBound..<coordinator.endIndex))
        let syncEnd = coordinator.range(of: "public func currentVerifiedEntitlements()", range: syncStart.upperBound..<coordinator.endIndex)?.lowerBound
            ?? coordinator.endIndex
        let body = String(coordinator[syncStart.lowerBound..<syncEnd])
        XCTAssertNotNil(body.range(of: #"\bAppStore\s*\.\s*sync\s*\(\s*\)"#, options: .regularExpression))
    }

    func testRestoreRequirementsAreIndependent() {
        let purchase = "try await product.purchase (options: [])\n"
        let coordinatorPurchase = "await coordinator.purchaseAllRegions()\n"
        let sync = "try await AppStore.sync()\n"
        let coordinatorRestore = "await coordinator.restorePurchases()\n"
        let button = #".accessibilityIdentifier("settings.purchases.restore")"#
        XCTAssertEqual(missingRestoreRequirements(releaseCode("#if DEBUG\n" + purchase + "#endif")), [])
        let live = "#if !DEBUG\n" + purchase + "#else\n" + sync + button + "\n#endif"
        XCTAssertEqual(missingRestoreRequirements(releaseCode(live)), ["AppStore.sync()", "settings.purchases.restore"])
        XCTAssertEqual(missingRestoreRequirements(releaseCode(purchase + sync + "// " + button)),
                       ["settings.purchases.restore"])
        XCTAssertEqual(missingRestoreRequirements(releaseCode(purchase + button)), ["AppStore.sync()"])
        XCTAssertEqual(missingRestoreRequirements(releaseCode(purchase + sync + button)), [])
        XCTAssertEqual(missingRestoreRequirements(releaseCode(coordinatorPurchase + coordinatorRestore + button)), [])
        XCTAssertEqual(missingRestoreRequirements(releaseCode(coordinatorPurchase + button)), ["AppStore.sync()"])
    }

    func testPaywallDefaultsOffUntilApproval() {
        let current = IAPStoreConfiguration.current
        XCTAssertFalse(current.isPaywallEnabled)
        XCTAssertFalse(IAPStoreConfiguration(
            allRegionsProductID: current.allRegionsProductID,
            familySharingEnabled: current.familySharingEnabled,
            firstLockedBuild: current.firstLockedBuild
        ).isPaywallEnabled)
    }

    func testNoUnreviewedRemoteFlagsOrArbitraryLoads() throws {
        // No URLSession endpoints are documented yet. Review each new use.
        XCTAssertNil(try appCode().range(of: #"\bURLSession\b"#, options: .regularExpression))
        for path in ["Info.plist", "MapPackDownloader/Info.plist", "project.yml"] {
            XCTAssertFalse(try read("RailwayGameApp/\(path)").contains("NSAllowsArbitraryLoads"), path)
        }
    }

    func testDecisionHasNumberAndTitle() throws {
        let decision = try read("docs/decisions/1684.md")
        XCTAssertNotNil(decision.range(of: #"^### 1684\. [^\s]"#, options: .regularExpression))
    }
}
