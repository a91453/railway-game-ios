import Foundation
import XCTest
import GamePresentation

/// Decision 1569, aligned by Decision 1649 (IAP-0b): StoreKit 2 family sharing,
/// cross-device local/Keychain free-pick sync, Ask to Buy, account switch, and
/// IAP-0 option 4A preservation (existing saves stay readable, playable and
/// saveable; only new games in non-free regions lock).
final class AppStoreStoreKitFamilyRevocationTests: XCTestCase {
    private typealias Engine = AppStoreStoreKitFamilyRevocationEngine
    private typealias Spec = AppStoreStoreKitFamilyRevocationSpec
    private typealias Ledger = StoreKitFamilyRevocationLedger
    private typealias Grant = StoreKitFamilyRevocationGrant

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private static let decisionPath = "docs/decisions/1649.md"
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
        XCTAssertEqual(Spec.decisionNumber, 1569)
        XCTAssertEqual(Spec.alignedDecisionNumber, 1649)
        XCTAssertEqual(StoreKitFamilyRevocationRegion.allCases, [.taiwan, .hongKong, .kyushuYamaguchi, .kansai])
        XCTAssertEqual(StoreKitFamilyRevocationOrigin.allCases.map(\.rawValue),
                       ["bundleAllRegions", "familyShared", "promoOrTestFlight", "freeStarterPick"])
        XCTAssertEqual(StoreKitFamilyRevocationOrigin.allCases.map(\.rank), [0, 1, 2, 3])
        XCTAssertEqual(StoreKitFamilyRevocationOrigin.allCases.filter(\.isOwnPaid), [.bundleAllRegions])
        XCTAssertEqual(StoreKitFamilyRevocationRegionStatus.allCases, [.playable, .existingSavePlayableNewGameLocked, .locked])
        XCTAssertEqual(StoreKitFamilyRevocationPurchaseGate.allCases, [.allowed, .alreadyEntitled, .awaitingParentBlocked, .singleRegionPackNotOffered])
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

    func testPendingAssumptionsSeparateExactMathOwnerDecidedAndGameDefaults() {
        let byKey = Dictionary(uniqueKeysWithValues: Spec.pendingAssumptions.map { entry in (entry.key, entry) })
        XCTAssertEqual(byKey.count, Spec.pendingAssumptions.count)
        for key in ["monotonicEffectiveTime", "entitlementUnion", "originHierarchy", "earliestVerifiedPickWins",
                    "singleFreeHolder", "paidRegionNeverRevertsToFree", "revocationEarliestSticky", "saveFilesNeverDeleted"] {
            XCTAssertEqual(byKey[key]?.basis, .exactMath, key)
        }
        XCTAssertEqual(byKey["productLineup"]?.basis, .ownerDecided)
        XCTAssertEqual(byKey["productLineup"]?.value, "singleAllRegionsBundle")
        XCTAssertEqual(byKey["revokedSavePolicy"]?.basis, .ownerDecided)
        XCTAssertEqual(byKey["revokedSavePolicy"]?.value, "existingSavePlayableNewGameLocked")
        XCTAssertEqual(byKey["starterRegionPersistence"]?.basis, .ownerDecided)
        XCTAssertEqual(byKey["starterRegionPersistence"]?.value, "fiveLayerLocalKeychainFallback")
        XCTAssertEqual(byKey["askToBuyHoldWindowSec"]?.value, String(Spec.askToBuyHoldWindowSec))
        XCTAssertEqual(byKey["familyExitCooldownSec"]?.value, String(Spec.familyExitCooldownSec))
        XCTAssertEqual(byKey["freePickConflictWindowSec"]?.value, String(Spec.freePickConflictWindowSec))
        XCTAssertEqual(Spec.pendingAssumptions.filter { entry in entry.basis == .ownerDecided }.count, 3)
        XCTAssertEqual(Spec.pendingAssumptions.filter { entry in entry.basis == .gameDefault }.count, 3)
    }

    // MARK: - Family sharing and 4A existing-save preservation

    func testFamilyExit4AKeepsExistingSavesPlayableAndSaveableAndOnlyLocksNewGames() {
        var ledger = Ledger(accountToken: "A", effectiveNowSec: 1000,
                            grants: [grant("f1", .familyShared, .allRegions, at: 100)],
                            savesWithContent: [.taiwan, .kansai])
        var snapshot = Engine.snapshot(of: ledger)
        XCTAssertTrue(snapshot.regions.allSatisfy { entry in entry.primaryOrigin == .familyShared })
        ledger.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "f1", revokedAtSec: 2000, reason: .familySharingExited))
        ledger = Engine.advance(ledger, to: 2000).0
        snapshot = Engine.snapshot(of: ledger)
        for region in [StoreKitFamilyRevocationRegion.taiwan, .kansai] {
            let state = snapshot.state(of: region)
            XCTAssertEqual(state?.status, .existingSavePlayableNewGameLocked)
            XCTAssertEqual(state?.revocationNoticeWindowActive, true)
            XCTAssertEqual(state?.status.canOpenSave, true)
            XCTAssertEqual(state?.status.canOperateExistingLines, true)
            XCTAssertEqual(state?.status.canSaveExistingGame, true)
            XCTAssertEqual(state?.status.keepsHistoryAndRecords, true)
            XCTAssertEqual(state?.status.canBuyNewLine, true)
            XCTAssertEqual(state?.status.canBuyNewTrain, true)
            XCTAssertEqual(state?.status.canExpandNetwork, true)
            XCTAssertEqual(state?.status.canStartNewGame, false)
        }
        XCTAssertEqual(status(snapshot, .hongKong), .locked)
        XCTAssertEqual(snapshot.state(of: .hongKong)?.revocationNoticeWindowActive, true)
        XCTAssertEqual(snapshot.saveFilesDeletedByEngine, 0)
        ledger = Engine.advance(ledger, to: 2000 + Spec.familyExitCooldownSec).0
        snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.state(of: .taiwan)?.status, .existingSavePlayableNewGameLocked)
        XCTAssertEqual(snapshot.state(of: .taiwan)?.status.canSaveExistingGame, true)
        XCTAssertEqual(snapshot.state(of: .taiwan)?.revocationNoticeWindowActive, false)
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
            grant("p2", .freeStarterPick, .region(.kansai), at: 103, device: "iPad"),
        ], savesWithContent: [.kansai])
        let snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.pickHolder, .taiwan)
        XCTAssertEqual(snapshot.picks.map(\.verdict), [.winner, .concurrentLost])
        XCTAssertEqual(status(snapshot, .kansai), .existingSavePlayableNewGameLocked)
        XCTAssertEqual(Engine.pickGate(for: .hongKong, in: ledger), .slotLocked)
    }

    func testTieBreaksByDeviceThenTransactionAndWindowEdge() {
        let ledger = Ledger(accountToken: "A", effectiveNowSec: 2000, grants: [
            grant("z", .freeStarterPick, .region(.taiwan), at: 0, device: "iPhone"),
            grant("y", .freeStarterPick, .region(.hongKong), at: 0, device: "iPad"),
            grant("x", .freeStarterPick, .region(.kyushuYamaguchi), at: Spec.freePickConflictWindowSec, device: "Mac"),
            grant("w", .freeStarterPick, .region(.kansai), at: Spec.freePickConflictWindowSec + 1, device: "Mac"),
        ])
        let snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.pickHolder, .hongKong)
        XCTAssertEqual(snapshot.picks.map(\.transactionID), ["y", "z", "x", "w"])
        XCTAssertEqual(snapshot.picks.map(\.verdict), [.winner, .concurrentLost, .concurrentLost, .lateDuplicate])
    }

    func testBundleSupersedesFreeSlotAndRefundRestoresPriorStarter() {
        var ledger = Ledger(accountToken: "A", effectiveNowSec: 300, grants: [
            grant("p1", .freeStarterPick, .region(.kansai), at: 100, device: "iPad"),
            grant("b1", .bundleAllRegions, .allRegions, at: 200),
        ], savesWithContent: [.kansai, .kyushuYamaguchi])
        XCTAssertNil(Engine.snapshot(of: ledger).pickHolder)
        XCTAssertEqual(Engine.purchaseGate(for: .allRegions, in: ledger), .alreadyEntitled)
        XCTAssertEqual(Engine.purchaseGate(for: .region(.kansai), in: ledger), .singleRegionPackNotOffered)
        // Refunding the bundle restores prior free Kansai starter and keeps Kyushu-Yamaguchi save playable.
        ledger.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 400, reason: .refunded))
        ledger = Engine.advance(ledger, to: 500).0
        let snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.pickHolder, .kansai)
        XCTAssertEqual(status(snapshot, .kansai), .playable)
        XCTAssertEqual(status(snapshot, .kyushuYamaguchi), .existingSavePlayableNewGameLocked)
        XCTAssertEqual(Engine.pickGate(for: .kyushuYamaguchi, in: ledger), .refundedRegionNotEligible)
        XCTAssertEqual(Engine.purchaseGate(for: .allRegions, in: ledger), .allowed)
    }

    // MARK: - Bundle revocation

    func testBundleFallbackToFamilyAndFreeStarter() {
        var familyFallback = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: [
            grant("f1", .familyShared, .allRegions, at: 100),
            grant("b1", .bundleAllRegions, .allRegions, at: 200),
        ], savesWithContent: [.taiwan, .kansai, .hongKong])
        XCTAssertEqual(Engine.snapshot(of: familyFallback).state(of: .kansai)?.origins, [.bundleAllRegions, .familyShared])
        familyFallback.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 1000, reason: .refunded))
        let afterFamilyFallback = Engine.snapshot(of: familyFallback)
        XCTAssertTrue(afterFamilyFallback.regions.allSatisfy { entry in entry.status == .playable && entry.primaryOrigin == .familyShared })

        var whole = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: [
            grant("p1", .freeStarterPick, .region(.taiwan), at: 100, device: "iPhone"),
            grant("b1", .bundleAllRegions, .allRegions, at: 200),
        ], savesWithContent: [.taiwan, .hongKong])
        XCTAssertEqual(Engine.snapshot(of: whole).picks.map(\.verdict), [.released])
        whole.revocations.append(StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 500, reason: .refunded))
        let afterWhole = Engine.snapshot(of: whole)
        XCTAssertEqual(afterWhole.pickHolder, .taiwan)
        XCTAssertEqual(afterWhole.state(of: .taiwan)?.primaryOrigin, .freeStarterPick)
        XCTAssertEqual(status(afterWhole, .hongKong), .existingSavePlayableNewGameLocked)
    }

    // MARK: - Ask to Buy and outcomes

    func testAskToBuyNeverReportsAFailureAndRejectsSingleRegionPacks() {
        var ledger = Ledger(accountToken: "kid", effectiveNowSec: 1000, grants: [
            grant("p1", .freeStarterPick, .region(.taiwan), at: 100, account: "kid", device: "iPad"),
        ])
        XCTAssertEqual(Engine.purchaseGate(for: .region(.hongKong), in: ledger), .singleRegionPackNotOffered)
        XCTAssertEqual(Engine.submitAsk(ledger, scope: .region(.hongKong)).1, .singleRegionPackNotOffered)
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
        var ledger = Engine.submitAsk(Ledger(accountToken: "A", effectiveNowSec: 1000), scope: .allRegions).0
        ledger = Engine.advance(ledger, to: 1000 + Spec.askToBuyHoldWindowSec - 1).0
        XCTAssertEqual(Engine.snapshot(of: ledger).asks.map(\.state), [.awaitingParent])
        ledger = Engine.advance(ledger, to: 1000 + Spec.askToBuyHoldWindowSec).0
        XCTAssertEqual(Engine.snapshot(of: ledger).asks.map(\.state), [.expired])
        XCTAssertEqual(Engine.purchaseGate(for: .allRegions, in: ledger), .allowed)
        ledger = Engine.advance(ledger, to: 2000).0
        XCTAssertEqual(ledger.effectiveNowSec, 1000 + Spec.askToBuyHoldWindowSec)
        XCTAssertEqual(Engine.snapshot(of: ledger).asks.map(\.state), [.expired])
    }

    // MARK: - Account switch

    func testAccountSwitchIsolatesPoolsButKeepsExistingSavesPlayable() {
        var ledger = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: [
            grant("b1", .bundleAllRegions, .allRegions, at: 100),
            grant("f1", .familyShared, .allRegions, at: 100),
        ], savesWithContent: [.taiwan, .hongKong])
        ledger.accountToken = "B"
        var snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.isolatedTransactionCount, 2)
        XCTAssertEqual(snapshot.regions.filter { entry in entry.status == .playable }.count, 0)
        XCTAssertEqual(status(snapshot, .taiwan), .existingSavePlayableNewGameLocked)
        XCTAssertEqual(status(snapshot, .hongKong), .existingSavePlayableNewGameLocked)
        XCTAssertEqual(snapshot.state(of: .taiwan)?.revocationNoticeWindowActive, false)
        ledger = Engine.pickFree(ledger, region: .kyushuYamaguchi, deviceID: "iPad").0
        ledger.accountToken = "A"
        snapshot = Engine.snapshot(of: ledger)
        XCTAssertEqual(snapshot.isolatedTransactionCount, 1)
        XCTAssertNil(snapshot.pickHolder)
        XCTAssertEqual(snapshot.state(of: .kyushuYamaguchi)?.primaryOrigin, .bundleAllRegions)
    }

    // MARK: - Validation, idempotence and time

    func testRejectsMalformedDeliveries() {
        let base = grant("t", .bundleAllRegions, .allRegions, at: 10)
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
        var wrongBundleScope = base
        wrongBundleScope.scope = .region(.taiwan)
        XCTAssertEqual(Engine.validate(wrongBundleScope), .scopeMismatch)
        var wrongFamilyScope = grant("f", .familyShared, .region(.kansai), at: 10)
        XCTAssertEqual(Engine.validate(wrongFamilyScope), .scopeMismatch)
        wrongFamilyScope.scope = .allRegions
        XCTAssertNil(Engine.validate(wrongFamilyScope))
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
            grant("p1", .freeStarterPick, .region(.kansai), at: 120, device: "iPad"),
            grant("b1", .bundleAllRegions, .allRegions, at: 300),
            grant("p2", .freeStarterPick, .region(.hongKong), at: 125, device: "iPhone"),
            grant("f1", .familyShared, .allRegions, at: 200),
        ]
        let revocations = [
            StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 400, reason: .refunded),
            StoreKitFamilyRevocationRevocation(transactionID: "b1", revokedAtSec: 350, reason: .familySharingExited),
        ]
        let reference = Engine.snapshot(of: Ledger(accountToken: "A", effectiveNowSec: 1000, grants: deliveries,
                                                   revocations: revocations, savesWithContent: [.kyushuYamaguchi]))
        XCTAssertEqual(reference.revoked.map(\.revokedAtSec), [350])
        for order in permutations(Array(deliveries.indices)) {
            let shuffled = order.map { index in deliveries[index] }
            for repeated in [shuffled, shuffled + shuffled.reversed()] {
                for revocationOrder in [revocations, revocations.reversed()] {
                    let ledger = Ledger(accountToken: "A", effectiveNowSec: 1000, grants: repeated,
                                        revocations: revocationOrder, savesWithContent: [.kyushuYamaguchi])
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
        for script in ["fly", "now x", "now 1 2", "save mars", "save japanTokyo", "grant a A directPurchase taiwan 1 1 -",
                       "grant a A gift taiwan 1 1 -", "pick taiwan -", "acct <blank>", "revoke a 1 lost",
                       "outcome maybe", "snap now", "ask europe"] {
            XCTAssertThrowsError(try Engine.run(caseID: "X", script: script), script)
        }
    }

    func testDecisionQuotesTheSixteenLinesVerbatim() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent(Self.decisionPath), encoding: .utf8)
        XCTAssertTrue(decision.hasPrefix("### 1649. "))
        let block = try XCTUnwrap(decision.components(separatedBy: "```text-family-revocation\n").dropFirst().first?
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
        XCTAssertNil(StoreKitFamilyRevocationScope(token: "japanTokyo"))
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
