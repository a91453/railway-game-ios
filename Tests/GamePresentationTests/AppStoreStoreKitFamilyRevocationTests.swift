import Foundation
import XCTest
import GamePresentation

/// Decision 1569: StoreKit 2 family sharing, the cross-device free pick, Ask
/// to Buy, an account switch and the lossless read-only preservation after a
/// revocation (`AppStoreStoreKitFamilyRevocationEngine`).
final class AppStoreStoreKitFamilyRevocationTests: XCTestCase {
    private typealias Engine = AppStoreStoreKitFamilyRevocationEngine
    private typealias Spec = AppStoreStoreKitFamilyRevocationSpec
    private typealias Ledger = StoreKitFamilyRevocationLedger
    private typealias Grant = StoreKitFamilyRevocationGrant

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private static let decisionPath = "docs/decisions/1569.md"
    private static let auditPath = "tools/ui-checks/appstore_storekit_family_revocation_audit.py"

    private func grant(
        _ id: String, _ origin: StoreKitFamilyRevocationOrigin, _ scope: StoreKitFamilyRevocationScope,
        at time: Int64, account: String = "A", device: String = ""
    ) -> Grant {
        Grant(transactionID: id, accountToken: account, origin: origin, scope: scope,
              purchasedAtSec: time, verifiedAtSec: time, deviceID: device)
    }

    private func status(_ snapshot: StoreKitFamilyRevocationSnapshot, _ region: StoreKitFamilyRevocationRegion)
        -> StoreKitFamilyRevocationRegionStatus? {
        snapshot.state(of: region)?.status
    }

    // MARK: - Registry

    func testRegistryShape() {
        XCTAssertEqual(StoreKitFamilyRevocationRegion.allCases.count, 5)
        XCTAssertEqual(StoreKitFamilyRevocationOrigin.allCases.map(\.rawValue),
                       ["directPurchase", "bundleAllRegions", "familyShared", "promoOrTestFlight", "freeStarterPick"])
        XCTAssertEqual(StoreKitFamilyRevocationOrigin.allCases.map(\.rank), [0, 1, 2, 3, 4])
        XCTAssertEqual(StoreKitFamilyRevocationOrigin.allCases.filter(\.isOwnPaid), [.directPurchase, .bundleAllRegions])
        XCTAssertEqual(Spec.secondsPerDay, 86_400)
        XCTAssertEqual(Spec.askToBuyHoldWindowSec, 86_400)
        XCTAssertEqual(Spec.familyExitCooldownSec, 259_200)
        XCTAssertEqual(Spec.freePickConflictWindowSec, 600)
        XCTAssertEqual(Spec.scenarios.map(\.id), (1...12).map { index in String(format: "S%02d", index) })
        XCTAssertEqual(Spec.standardCases.map(\.id), (1...16).map { index in String(format: "C%02d", index) })
        let linked = Set(Spec.scenarios.flatMap(\.caseIDs))
        XCTAssertEqual(linked, Set(Spec.standardCases.map(\.id)))
        XCTAssertTrue(Spec.scenarios.allSatisfy { scenario in !scenario.caseIDs.isEmpty })
    }

    func testPendingAssumptionsSeparateExactMathFromGameDefaults() {
        let byKey = Dictionary(uniqueKeysWithValues: Spec.pendingAssumptions.map { entry in (entry.key, entry) })
        XCTAssertEqual(byKey.count, Spec.pendingAssumptions.count)
        for key in ["monotonicEffectiveTime", "entitlementUnion", "originHierarchy", "earliestVerifiedPickWins",
                    "singleFreeHolder", "paidRegionNeverRevertsToFree", "revocationEarliestSticky", "saveFilesNeverDeleted"] {
            XCTAssertEqual(byKey[key]?.basis, .exactMath, key)
        }
        XCTAssertEqual(byKey["askToBuyHoldWindowSec"]?.value, String(Spec.askToBuyHoldWindowSec))
        XCTAssertEqual(byKey["familyExitCooldownSec"]?.value, String(Spec.familyExitCooldownSec))
        XCTAssertEqual(byKey["freePickConflictWindowSec"]?.value, String(Spec.freePickConflictWindowSec))
        XCTAssertEqual(Spec.pendingAssumptions.filter { entry in entry.basis == .gameDefault }.count, 3)
    }

    // MARK: - Family sharing and lossless read-only preservation

    func testFamilyExitPreservesSavesReadOnlyAndNeverDeletes() {
        var ledger = Ledger(accountToken: "A", effectiveNowSec: 1000,
                            grants: [grant("f1", .familyShared, .allRegions, at: 100)],
                            savesWithContent: [.taiwan, .japanKansai])
        var snapshot = Engine.snapshot(of: ledger)
        XCTAssertTrue(snapshot.regions.allSatisfy { entry in entry.primaryOrigin == .familyShared })
        ledger.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "f1", revokedAtSec: 2000, reason: .familySharingExited))
        ledger = Engine.advance(ledger, to: 2000).0
        snapshot = Engine.snapshot(of: ledger)
        for region in [StoreKitFamilyRevocationRegion.taiwan, .japanKansai] {
            let state = snapshot.state(of: region)
            XCTAssertEqual(state?.status, .preservedReadOnly)
            XCTAssertEqual(state?.unsavedTrialFlushAllowed, true)
            XCTAssertEqual(state?.status.canOpenSave, true)
            XCTAssertEqual(state?.status.canOperateExistingLines, true)
            XCTAssertEqual(state?.status.keepsHistoryAndRecords, true)
            XCTAssertEqual(state?.status.canBuyNewLine, false)
            XCTAssertEqual(state?.status.canBuyNewTrain, false)
            XCTAssertEqual(state?.status.canExpandNetwork, false)
        }
        XCTAssertEqual(status(snapshot, .hongKong), .locked)
        XCTAssertEqual(snapshot.saveFilesDeletedByEngine, 0)
        ledger = Engine.advance(ledger, to: 2000 + Spec.familyExitCooldownSec).0
        snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.state(of: .taiwan)?.status, .preservedReadOnly)
        XCTAssertEqual(snapshot.state(of: .taiwan)?.unsavedTrialFlushAllowed, false)
    }

    func testFamilyDoesNotReleaseTheFreePick() {
        var ledger = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: [
            grant("p1", .freeStarterPick, .region(.taiwan), at: 100, device: "iPhone"),
            grant("f1", .familyShared, .allRegions, at: 150),
        ])
        XCTAssertEqual(Engine.snapshot(of: ledger).pickHolder, .taiwan)
        XCTAssertEqual(Engine.snapshot(of: ledger).state(of: .taiwan)?.origins, [.familyShared, .freeStarterPick])
        ledger.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "f1", revokedAtSec: 900, reason: .familySharingExited))
        XCTAssertEqual(Engine.snapshot(of: ledger).state(of: .taiwan)?.primaryOrigin, .freeStarterPick)
    }

    // MARK: - Free pick across devices

    func testEarliestVerifiedPickWinsAcrossDevices() {
        let ledger = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: [
            grant("p1", .freeStarterPick, .region(.taiwan), at: 100, device: "iPhone"),
            grant("p2", .freeStarterPick, .region(.japanKansai), at: 103, device: "iPad"),
        ], savesWithContent: [.japanKansai])
        let snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.pickHolder, .taiwan)
        XCTAssertEqual(snapshot.picks.map(\.verdict), [.winner, .concurrentLost])
        XCTAssertEqual(status(snapshot, .japanKansai), .preservedReadOnly)
        XCTAssertEqual(Engine.pickGate(for: .hongKong, in: ledger), .slotLocked)
    }

    func testTieBreaksByDeviceThenTransactionAndWindowEdge() {
        let ledger = Ledger(accountToken: "A", effectiveNowSec: 2000, grants: [
            grant("z", .freeStarterPick, .region(.taiwan), at: 0, device: "iPhone"),
            grant("y", .freeStarterPick, .region(.hongKong), at: 0, device: "iPad"),
            grant("x", .freeStarterPick, .region(.japanTokyo), at: Spec.freePickConflictWindowSec, device: "Mac"),
            grant("w", .freeStarterPick, .region(.japanNagoya), at: Spec.freePickConflictWindowSec + 1, device: "Mac"),
        ])
        let snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.pickHolder, .hongKong)
        XCTAssertEqual(snapshot.picks.map(\.transactionID), ["y", "z", "x", "w"])
        XCTAssertEqual(snapshot.picks.map(\.verdict), [.winner, .concurrentLost, .concurrentLost, .lateDuplicate])
    }

    func testPaidOwnershipReleasesTheFreeSlot() {
        var ledger = Ledger(accountToken: "A", effectiveNowSec: 300, grants: [
            grant("p1", .freeStarterPick, .region(.japanKansai), at: 100, device: "iPad"),
            grant("d1", .directPurchase, .region(.japanKansai), at: 200),
        ], savesWithContent: [.japanKansai])
        XCTAssertNil(Engine.snapshot(of: ledger).pickHolder)
        let (picked, gate) = Engine.pickFree(ledger, region: .japanTokyo, deviceID: "iPhone")
        XCTAssertEqual(gate, .allowed)
        ledger = picked
        XCTAssertEqual(Engine.snapshot(of: ledger).pickHolder, .japanTokyo)
        // The refund of Kansai never turns it into the free region.
        ledger.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "d1", revokedAtSec: 400, reason: .refunded))
        ledger = Engine.advance(ledger, to: 500).0
        let snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.pickHolder, .japanTokyo)
        XCTAssertEqual(status(snapshot, .japanKansai), .preservedReadOnly)
        XCTAssertEqual(Engine.pickGate(for: .japanKansai, in: ledger), .refundedRegionNotEligible)
        XCTAssertEqual(Engine.purchaseGate(for: .region(.japanKansai), in: ledger), .allowed)
    }

    // MARK: - Bundle revocation

    func testBundlePartialAndWholeRevocation() {
        var partial = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: [
            grant("d1", .directPurchase, .region(.japanKansai), at: 100),
            grant("b1", .bundleAllRegions, .allRegions, at: 200),
        ], savesWithContent: [.taiwan, .japanKansai, .hongKong])
        XCTAssertEqual(Engine.snapshot(of: partial).state(of: .japanKansai)?.origins, [.directPurchase, .bundleAllRegions])
        partial.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 1000, reason: .refunded))
        let afterPartial = Engine.snapshot(of: partial)
        XCTAssertEqual(status(afterPartial, .japanKansai), .playable)
        XCTAssertEqual(status(afterPartial, .taiwan), .preservedReadOnly)
        XCTAssertEqual(status(afterPartial, .hongKong), .preservedReadOnly)
        XCTAssertEqual(status(afterPartial, .japanTokyo), .locked)

        var whole = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: [
            grant("p1", .freeStarterPick, .region(.taiwan), at: 100, device: "iPhone"),
            grant("b1", .bundleAllRegions, .allRegions, at: 200),
        ], savesWithContent: [.taiwan, .japanTokyo])
        XCTAssertEqual(Engine.snapshot(of: whole).picks.map(\.verdict), [.released])
        whole.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 500, reason: .refunded))
        let afterWhole = Engine.snapshot(of: whole)
        XCTAssertEqual(afterWhole.pickHolder, .taiwan)
        XCTAssertEqual(afterWhole.state(of: .taiwan)?.primaryOrigin, .freeStarterPick)
        XCTAssertEqual(status(afterWhole, .japanTokyo), .preservedReadOnly)
    }

    // MARK: - Ask to Buy and outcomes

    func testAskToBuyNeverReportsAFailure() {
        var ledger = Ledger(accountToken: "kid", effectiveNowSec: 1000, grants: [
            grant("p1", .freeStarterPick, .region(.taiwan), at: 100, account: "kid", device: "iPad"),
        ])
        let (asked, gate) = Engine.submitAsk(ledger, scope: .allRegions)
        XCTAssertEqual(gate, .allowed)
        ledger = asked
        XCTAssertEqual(Engine.notice(for: .pending), .awaitingParentApproval)
        XCTAssertFalse(Engine.notice(for: .pending).isError)
        XCTAssertFalse(Engine.notice(for: .userCancelled).isError)
        XCTAssertTrue(Engine.notice(for: .failed).isError)
        XCTAssertEqual(Engine.purchaseGate(for: .allRegions, in: ledger), .awaitingParentBlocked)
        XCTAssertEqual(Engine.submitAsk(ledger, scope: .allRegions).1, .awaitingParentBlocked)
        XCTAssertEqual(Engine.snapshot(of: ledger).state(of: .taiwan)?.status, .playable)
        XCTAssertEqual(Engine.snapshot(of: ledger).asks.map(\.state), [.awaitingParent])
        ledger.grants.append(grant("b1", .bundleAllRegions, .allRegions, at: 5000, account: "kid"))
        ledger = Engine.advance(ledger, to: 5000).0
        XCTAssertEqual(Engine.snapshot(of: ledger).asks.map(\.state), [.approved])
        XCTAssertEqual(Engine.purchaseGate(for: .allRegions, in: ledger), .alreadyEntitled)
    }

    func testAskToBuyExpiresAtTheWindowEdgeAndStaysExpired() {
        var ledger = Engine.submitAsk(Ledger(accountToken: "A", effectiveNowSec: 1000), scope: .region(.hongKong)).0
        ledger = Engine.advance(ledger, to: 1000 + Spec.askToBuyHoldWindowSec - 1).0
        XCTAssertEqual(Engine.snapshot(of: ledger).asks.map(\.state), [.awaitingParent])
        ledger = Engine.advance(ledger, to: 1000 + Spec.askToBuyHoldWindowSec).0
        XCTAssertEqual(Engine.snapshot(of: ledger).asks.map(\.state), [.expired])
        XCTAssertEqual(Engine.purchaseGate(for: .region(.hongKong), in: ledger), .allowed)
        ledger = Engine.advance(ledger, to: 2000).0
        XCTAssertEqual(ledger.effectiveNowSec, 1000 + Spec.askToBuyHoldWindowSec)
        XCTAssertEqual(Engine.snapshot(of: ledger).asks.map(\.state), [.expired])
    }

    // MARK: - Account switch

    func testAccountSwitchIsolatesPoolsButKeepsSaves() {
        var ledger = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: [
            grant("d1", .directPurchase, .region(.taiwan), at: 100),
            grant("f1", .familyShared, .allRegions, at: 100),
        ], savesWithContent: [.taiwan, .hongKong])
        ledger.accountToken = "B"
        var snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.isolatedTransactionCount, 2)
        XCTAssertEqual(snapshot.regions.filter { entry in entry.status == .playable }.count, 0)
        XCTAssertEqual(status(snapshot, .taiwan), .preservedReadOnly)
        XCTAssertEqual(status(snapshot, .hongKong), .preservedReadOnly)
        XCTAssertEqual(snapshot.state(of: .taiwan)?.unsavedTrialFlushAllowed, false)
        ledger = Engine.pickFree(ledger, region: .japanTokyo, deviceID: "iPad").0
        ledger.accountToken = "A"
        snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.isolatedTransactionCount, 1)
        XCTAssertNil(snapshot.pickHolder)
        XCTAssertEqual(snapshot.state(of: .japanTokyo)?.primaryOrigin, .familyShared)
    }

    // MARK: - Validation, idempotence and time

    func testRejectsMalformedDeliveries() {
        let base = grant("t", .directPurchase, .region(.taiwan), at: 10)
        XCTAssertNil(Engine.validate(base))
        var blank = base
        blank.transactionID = "  "
        XCTAssertEqual(Engine.validate(blank), .emptyTransactionID)
        var noAccount = base
        noAccount.accountToken = ""
        XCTAssertEqual(Engine.validate(noAccount), .emptyAccountToken)
        var negative = base
        negative.purchasedAtSec = -1
        XCTAssertEqual(Engine.validate(negative), .negativeTimestamp)
        var early = base
        early.verifiedAtSec = 9
        XCTAssertEqual(Engine.validate(early), .verifiedBeforePurchase)
        var wrongScope = base
        wrongScope.origin = .bundleAllRegions
        XCTAssertEqual(Engine.validate(wrongScope), .scopeMismatch)
        let merged = Engine.merge(grants: [base], revocations: [
            StoreKitFamilyRevocationRevocation(transactionID: "t", revokedAtSec: 5, reason: .refunded),
            StoreKitFamilyRevocationRevocation(transactionID: "", revokedAtSec: 5, reason: .refunded),
            StoreKitFamilyRevocationRevocation(transactionID: "t", revokedAtSec: -1, reason: .refunded),
            StoreKitFamilyRevocationRevocation(transactionID: "nope", revokedAtSec: 50, reason: .refunded),
        ])
        XCTAssertTrue(merged.revocations.isEmpty)
        XCTAssertEqual(merged.rejected.map(\.reason), [.emptyTransactionID, .unknownTransaction, .negativeTimestamp, .revocationBeforePurchase])
        XCTAssertEqual(Engine.advance(Ledger(accountToken: "A", effectiveNowSec: 7), to: -1).1, .negativeTimestamp)
    }

    func testDeliveryOrderAndRepetitionChangeNothing() {
        let deliveries = [
            grant("d1", .directPurchase, .region(.taiwan), at: 100),
            grant("p1", .freeStarterPick, .region(.japanKansai), at: 120, device: "iPad"),
            grant("b1", .bundleAllRegions, .allRegions, at: 300),
            grant("p2", .freeStarterPick, .region(.hongKong), at: 125, device: "iPhone"),
        ]
        let revocations = [
            StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 400, reason: .refunded),
            StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 350, reason: .familySharingExited),
        ]
        let reference = Engine.snapshot(of: Ledger(accountToken: "A", effectiveNowSec: 1000, grants: deliveries,
                                                   revocations: revocations, savesWithContent: [.japanTokyo]))
        XCTAssertEqual(reference.revoked.map(\.revokedAtSec), [350])
        for order in permutations(Array(deliveries.indices)) {
            let shuffled = order.map { index in deliveries[index] }
            for repeated in [shuffled, shuffled + shuffled.reversed()] {
                for revocationOrder in [revocations, revocations.reversed()] {
                    let ledger = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: repeated,
                                        revocations: revocationOrder, savesWithContent: [.japanTokyo])
                    XCTAssertEqual(Engine.snapshot(of: ledger), reference)
                }
            }
        }
    }

    func testEffectiveTimeIsMonotonic() {
        var ledger = Ledger(accountToken: "A")
        for (input, expected) in [(Int64(50), Int64(50)), (10, 50), (-3, 50), (60, 60)] {
            ledger = Engine.advance(ledger, to: input).0
            XCTAssertEqual(ledger.effectiveNowSec, expected)
        }
    }

    // MARK: - Standard cases, invariants and the Python audit

    func testStandardCasesMatchTheRegistryVerbatim() throws {
        let lines = try Engine.standardCaseLines()
        XCTAssertEqual(lines.count, 16)
        XCTAssertEqual(lines, Spec.standardCases.map(\.expected))
        XCTAssertEqual(Engine.fnv1a64(lines.joined(separator: "\n")), Spec.standardCasesDigestFNV1a64)
        XCTAssertEqual(Engine.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(try Engine.run(caseID: "C02"), Spec.standardCases[1].expected)
        XCTAssertThrowsError(try Engine.run(caseID: "C99"))
        for line in lines {
            XCTAssertFalse(line.contains("replay=unstable"), line)
            XCTAssertFalse(line.contains("deleted=1"), line)
        }
    }

    func testEveryStepOfEveryCaseKeepsTheInvariants() throws {
        for entry in Spec.standardCases {
            for ledger in try Engine.ledgers(afterEachCommandOf: entry.script) {
                let snapshot = Engine.snapshot(of: ledger)
                XCTAssertEqual(Engine.invariantViolations(of: snapshot, ledger: ledger), [], entry.id)
            }
        }
    }

    func testMalformedScriptsThrow() {
        for script in ["fly", "now x", "now 1 2", "save mars", "grant a A gift taiwan 1 1 -", "pick taiwan -",
                       "acct <blank>", "revoke a 1 lost", "outcome maybe", "snap now", "ask europe"] {
            XCTAssertThrowsError(try Engine.run(caseID: "X", script: script), script)
        }
    }

    func testDecisionQuotesTheSixteenLinesVerbatim() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent(Self.decisionPath), encoding: .utf8)
        XCTAssertTrue(decision.hasPrefix("### 1569. "))
        let block = try XCTUnwrap(decision.components(separatedBy: "```text\n").dropFirst().first?
            .components(separatedBy: "```").first)
        XCTAssertEqual(block.split(separator: "\n").map(String.init), try Engine.standardCaseLines())
    }

    /// The Python audit recomputes the same lines on its own and passes `--check`;
    /// run when a `python3` is installed.
    func testPythonAuditAgrees() throws {
        #if os(macOS) || os(Linux)
        let candidates = ["/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3"]
        guard let python = candidates.first(where: { path in FileManager.default.isExecutableFile(atPath: path) }) else {
            throw XCTSkip("python3 is not installed")
        }
        let script = Self.root.appendingPathComponent(Self.auditPath).path
        func run(_ flag: String) throws -> (Int32, [String]) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: python)
            process.arguments = ["-I", "-B", script, flag]
            let pipe = Pipe()
            process.standardOutput = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init))
        }
        let (linesStatus, lines) = try run("--print-lines")
        XCTAssertEqual(linesStatus, 0)
        XCTAssertEqual(lines, try Engine.standardCaseLines())
        let (checkStatus, report) = try run("--check")
        XCTAssertEqual(checkStatus, 0, report.joined(separator: "\n"))
        #else
        throw XCTSkip("no subprocess on this platform")
        #endif
    }

    // MARK: - Values

    func testCodableRoundTrip() throws {
        let ledger = try XCTUnwrap(try Engine.ledgers(afterEachCommandOf: Spec.standardCases[7].script).last)
        let snapshot = Engine.snapshot(of: ledger)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        XCTAssertEqual(try JSONDecoder().decode(Ledger.self, from: encoder.encode(ledger)), ledger)
        XCTAssertEqual(try JSONDecoder().decode(StoreKitFamilyRevocationSnapshot.self, from: encoder.encode(snapshot)), snapshot)
        XCTAssertEqual(StoreKitFamilyRevocationScope(token: "all"), .allRegions)
        XCTAssertEqual(StoreKitFamilyRevocationScope(token: "hongKong"), .region(.hongKong))
        XCTAssertNil(StoreKitFamilyRevocationScope(token: "mars"))
    }

    private func permutations(_ items: [Int]) -> [[Int]] {
        guard items.count > 1 else { return [items] }
        return items.indices.flatMap { index -> [[Int]] in
            var rest = items
            let head = rest.remove(at: index)
            return permutations(rest).map { tail in [head] + tail }
        }
    }
}
