import Foundation
import GamePresentation
import XCTest

/// Decision 1522: the App Store 1.0 region-unlock entitlement contract
/// (`AppStoreIAPEntitlementRegistry`, `AppStoreIAPEntitlementEngine`).
final class AppStoreIAPEntitlementTests: XCTestCase {
    typealias Engine = AppStoreIAPEntitlementEngine
    typealias Registry = AppStoreIAPEntitlementRegistry

    /// The same number `tools/ui-checks/iap_entitlement_restore_audit.py --check`
    /// recomputes from its Python copy of the engine.
    static let pythonAuditDigest: UInt64 = 0x3615_a153_0267_89bc

    private func ledger(_ events: [IAPTransactionEvent], verifiedAt: Int64 = 0) -> IAPLedger {
        IAPLedger(events: events, lastVerifiedAtUnixSec: verifiedAt)
    }

    // MARK: Registry

    func testRegistryIsComplete() {
        XCTAssertEqual(Registry.decisionNumber, 1522)
        XCTAssertEqual(Registry.regions, [.taiwan, .japanKansai, .japanTokyo, .japanNagoya, .hongKong])
        XCTAssertEqual(Registry.regions.map(\.order), [0, 1, 2, 3, 4])
        XCTAssertEqual(Registry.productKinds, [.starterFreeRegion, .regionPack, .allRegionsBundle])
        XCTAssertEqual(
            Registry.transactionStates,
            [.verifiedActive, .pendingAskToBuy, .revokedRefunded, .unverifiedSignatureRejected]
        )
        XCTAssertEqual(Registry.offlineGraceDays, 36500)
        XCTAssertEqual(Registry.offlineGraceSeconds, 3_153_600_000)
        XCTAssertEqual(Registry.saveFilesDeletedByEngine, 0)
        XCTAssertEqual(IAPSaveFileAction.allCases, [.keepUntouched])

        let caseIDs = Registry.standardCases.map(\.id)
        XCTAssertEqual(caseIDs, (1...16).map { String(format: "C%02d", $0) })
        XCTAssertEqual(Registry.reviewScenarios.map(\.id), (1...12).map { String(format: "S%02d", $0) })
        for scenario in Registry.reviewScenarios {
            XCTAssertTrue(caseIDs.contains(scenario.caseID), scenario.id)
        }
        let pendingKeys = Set(Registry.pendingOwnerDecisions.map(\.key))
        XCTAssertTrue(pendingKeys.isSuperset(of: ["regionPackPriceMinorUnits", "allRegionsBundlePriceMinorUnits", "appStoreProductIdentifiers"]))
        XCTAssertTrue(Registry.pendingOwnerDecisions.allSatisfy { !$0.gameDefault.isEmpty })
    }

    func testProductKeysRoundTrip() {
        let products = IAPRegion.allCases.flatMap { [IAPProduct.starter($0), .pack($0)] } + [.bundle]
        for product in products {
            XCTAssertTrue(product.isWellFormed)
            XCTAssertEqual(IAPProduct(key: product.key), product)
        }
        XCTAssertEqual(Set(products.map(\.sortIndex)).count, 11)
        XCTAssertNil(IAPProduct(key: "regionPack"))
        XCTAssertNil(IAPProduct(key: "allRegionsBundle.taiwan"))
        XCTAssertNil(IAPProduct(key: "regionPack.osaka"))
        XCTAssertFalse(IAPProduct(kind: .allRegionsBundle, region: .taiwan).isWellFormed)
        XCTAssertFalse(IAPProduct(kind: .regionPack, region: nil).isWellFormed)
    }

    // MARK: Starter

    func testStarterRegionIsClaimedOnceAndLocked() {
        let first = Engine.claimStarter(.taiwan, originalTransactionID: 1, purchaseTimestampSec: 10, ledger: IAPLedger())
        XCTAssertEqual(first.verdict, .allowedFreeClaim)
        let snap = Engine.snapshot(of: first.ledger)
        XCTAssertEqual(snap.starterRegion, .taiwan)
        XCTAssertTrue(snap.starterRegionLocked)
        XCTAssertEqual(snap.ownedRegions, [.taiwan])

        let again = Engine.claimStarter(.japanTokyo, originalTransactionID: 2, purchaseTimestampSec: 20, ledger: first.ledger)
        XCTAssertEqual(again.verdict, .starterAlreadyLockedBlocked)
        XCTAssertEqual(again.ledger, first.ledger)
        XCTAssertEqual(
            Engine.claimStarter(.taiwan, originalTransactionID: 3, purchaseTimestampSec: 30, ledger: first.ledger).verdict,
            .alreadyOwnedBlocked
        )
        // A revoked starter still keeps the free pick spent.
        let revoked = ledger(first.ledger.events + [IAPTransactionEvent(id: 1, at: 10, .starter(.taiwan), .revokedRefunded)])
        XCTAssertTrue(Engine.snapshot(of: revoked).starterRegionLocked)
        XCTAssertEqual(
            Engine.claimStarter(.hongKong, originalTransactionID: 4, purchaseTimestampSec: 40, ledger: revoked).verdict,
            .starterAlreadyLockedBlocked
        )
        // An owned region does not spend the free pick.
        let packOwner = ledger([IAPTransactionEvent(id: 9, at: 5, .pack(.hongKong), .verifiedActive)])
        XCTAssertEqual(
            Engine.claimStarter(.hongKong, originalTransactionID: 5, purchaseTimestampSec: 50, ledger: packOwner).verdict,
            .alreadyOwnedBlocked
        )
        XCTAssertFalse(Engine.snapshot(of: packOwner).starterRegionLocked)
    }

    func testTwoStarterRecordsGrantOnlyTheEarliest() {
        let snap = Engine.snapshot(of: ledger([
            IAPTransactionEvent(id: 2, at: 100, .starter(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 1, at: 100, .starter(.hongKong), .verifiedActive),
            IAPTransactionEvent(id: 3, at: 90, .starter(.japanKansai), .verifiedActive),
        ]))
        XCTAssertEqual(snap.starterRegion, .japanKansai)
        XCTAssertEqual(snap.ownedRegions, [.japanKansai])
    }

    // MARK: Duplicate purchase guard

    func testOwnedRegionIsNeverChargedTwice() {
        let starter = ledger([IAPTransactionEvent(id: 1, at: 1, .starter(.taiwan), .verifiedActive)])
        let blocked = Engine.evaluatePurchase(.pack(.taiwan), ledger: starter)
        XCTAssertEqual(blocked.verdict, .alreadyOwnedBlocked)
        XCTAssertEqual(blocked.chargeMinorUnits, 0)
        XCTAssertEqual(Engine.evaluatePurchase(.starter(.japanKansai), ledger: starter).verdict, .notPurchasable)

        let allowed = Engine.evaluatePurchase(.pack(.japanKansai), ledger: starter)
        XCTAssertEqual(allowed.verdict, .allowedPurchase)
        XCTAssertEqual(allowed.chargeMinorUnits, Registry.regionPackPriceMinorUnits)

        let bundled = ledger([IAPTransactionEvent(id: 7, at: 7, .bundle, .verifiedActive)])
        for region in IAPRegion.allCases {
            let decision = Engine.evaluatePurchase(.pack(region), ledger: bundled)
            XCTAssertEqual(decision.verdict, .alreadyOwnedBlocked, region.rawValue)
            XCTAssertEqual(decision.chargeMinorUnits, 0)
        }
        XCTAssertEqual(Engine.evaluatePurchase(.bundle, ledger: bundled).verdict, .alreadyOwnedBlocked)
    }

    func testBundleIsBlockedOnceEverySinglePackIsOwned() {
        var events: [IAPTransactionEvent] = []
        for (index, region) in IAPRegion.allCases.enumerated() {
            let decision = Engine.evaluatePurchase(.bundle, ledger: ledger(events))
            XCTAssertEqual(decision.verdict, .allowedPurchase)
            let remaining = Int64(IAPRegion.allCases.count - index)
            XCTAssertEqual(
                decision.bundleCostPermilleOfRemainingPacks,
                Registry.allRegionsBundlePriceMinorUnits * 1000 / (remaining * Registry.regionPackPriceMinorUnits)
            )
            events.append(IAPTransactionEvent(id: Int64(100 + index), at: 1000, .pack(region), .verifiedActive))
        }
        let decision = Engine.evaluatePurchase(.bundle, ledger: ledger(events))
        XCTAssertEqual(decision.verdict, .alreadyOwnedBlocked)
        XCTAssertEqual(decision.chargeMinorUnits, 0)
        XCTAssertNil(decision.bundleCostPermilleOfRemainingPacks)
    }

    // MARK: Ask to Buy and signatures

    func testAskToBuyKeepsLockedAndDoesNotAskTwice() {
        let pending = ledger([IAPTransactionEvent(id: 5, at: 5, .pack(.hongKong), .pendingAskToBuy)])
        let snap = Engine.snapshot(of: pending)
        XCTAssertEqual(snap.ownedRegions, [])
        XCTAssertEqual(snap.pendingProducts, [.pack(.hongKong)])
        XCTAssertEqual(Engine.evaluatePurchase(.pack(.hongKong), ledger: pending).verdict, .awaitingApprovalBlocked)
        XCTAssertEqual(Engine.evaluatePurchase(.pack(.hongKong), ledger: pending).chargeMinorUnits, 0)
        XCTAssertEqual(Engine.evaluatePurchase(.pack(.japanTokyo), ledger: pending).verdict, .allowedPurchase)

        let approved = ledger(pending.events + [IAPTransactionEvent(id: 5, at: 5, .pack(.hongKong), .verifiedActive)])
        XCTAssertEqual(Engine.snapshot(of: approved).ownedRegions, [.hongKong])
        XCTAssertEqual(Engine.snapshot(of: approved).pendingProducts, [])
    }

    func testUnverifiedSignaturesNeitherGrantNorRevoke() {
        let forgedGrant = ledger([IAPTransactionEvent(id: 8, at: 8, .bundle, .unverifiedSignatureRejected)])
        let snap = Engine.snapshot(of: forgedGrant)
        XCTAssertEqual(snap.ownedRegions, [])
        XCTAssertEqual(snap.rejectedKeyCount, 1)

        let forgedRevoke = ledger([
            IAPTransactionEvent(id: 9, at: 9, .pack(.japanNagoya), .verifiedActive),
            IAPTransactionEvent(id: 9, at: 9, .pack(.japanNagoya), .unverifiedSignatureRejected),
        ])
        XCTAssertEqual(Engine.snapshot(of: forgedRevoke).ownedRegions, [.japanNagoya])
        XCTAssertEqual(Engine.snapshot(of: forgedRevoke).rejectedKeyCount, 0)

        let malformed = ledger([
            IAPTransactionEvent(id: 0, at: 9, .pack(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 3, at: -1, .pack(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 4, at: 9, IAPProduct(kind: .regionPack, region: nil), .verifiedActive),
        ])
        XCTAssertEqual(Engine.snapshot(of: malformed).ownedRegions, [])
        XCTAssertEqual(Engine.snapshot(of: malformed).rejectedKeyCount, 3)

        let conflicting = ledger([
            IAPTransactionEvent(id: 6, at: 6, .pack(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 6, at: 6, .pack(.hongKong), .verifiedActive),
        ])
        XCTAssertEqual(Engine.snapshot(of: conflicting).ownedRegions, [])
        XCTAssertEqual(Engine.snapshot(of: conflicting).conflictingKeyCount, 1)
    }

    // MARK: Refunds

    func testRefundKeepsTheSaveReadOnlyAndRepurchaseRestoresIt() {
        let refunded = ledger([
            IAPTransactionEvent(id: 1, at: 1, .starter(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanKansai), .verifiedActive),
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanKansai), .revokedRefunded),
        ])
        let snap = Engine.snapshot(of: refunded)
        XCTAssertEqual(snap.ownedRegions, [.taiwan])
        XCTAssertEqual(snap.revokedProducts, [.pack(.japanKansai)])
        XCTAssertEqual(snap.saves.map(\.status), [.playable, .readOnlyLockedUntilRepurchased, .notOwned, .notOwned, .notOwned])
        XCTAssertTrue(snap.saves.allSatisfy { $0.fileAction == .keepUntouched })
        XCTAssertEqual(Engine.evaluatePurchase(.pack(.japanKansai), ledger: refunded).verdict, .allowedPurchase)

        let rebought = ledger(refunded.events + [IAPTransactionEvent(id: 3, at: 50, .pack(.japanKansai), .verifiedActive)])
        XCTAssertEqual(Engine.snapshot(of: rebought).saves[1].status, .playable)
    }

    func testRefundedPackStaysOwnedThroughTheBundle() {
        let union = ledger([
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanTokyo), .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanTokyo), .revokedRefunded),
        ])
        let snap = Engine.snapshot(of: union)
        XCTAssertEqual(snap.ownedRegions, IAPRegion.allCases)
        XCTAssertTrue(snap.saves.allSatisfy { $0.status == .playable })
        let tokyo = snap.ownership[IAPRegion.japanTokyo.order]
        XCTAssertFalse(tokyo.viaRegionPack)
        XCTAssertTrue(tokyo.viaBundle)

        let bundleRefund = ledger([
            IAPTransactionEvent(id: 1, at: 1, .starter(.hongKong), .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .bundle, .revokedRefunded),
        ])
        XCTAssertEqual(
            Engine.snapshot(of: bundleRefund).saves.map(\.status),
            [.readOnlyLockedUntilRepurchased, .readOnlyLockedUntilRepurchased, .readOnlyLockedUntilRepurchased,
             .readOnlyLockedUntilRepurchased, .playable]
        )
    }

    // MARK: Offline

    func testOfflineNeverLocksBoughtRegions() {
        let cache = ledger([
            IAPTransactionEvent(id: 1, at: 1, .starter(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanTokyo), .verifiedActive),
        ], verifiedAt: 10_000)
        let times: [Int64] = [0, 9_999, 10_000, 10_000 + 3 * 86_400, 10_000 + Registry.offlineGraceSeconds,
                              10_000 + Registry.offlineGraceSeconds + 1, Int64.max, Int64.min]
        for now in times {
            let result = Engine.evaluateAccess(ledger: cache, network: .offline, nowSec: now)
            XCTAssertEqual(result.playableRegions, [.taiwan, .japanTokyo], "now \(now)")
            XCTAssertEqual(result.ledger, cache, "offline never rewrites the cache")
            XCTAssertGreaterThanOrEqual(result.elapsedDays, 0)
        }
        XCTAssertEqual(Engine.evaluateAccess(ledger: cache, network: .offline, nowSec: 5_000).access, .cachedPlayable)
        XCTAssertEqual(
            Engine.evaluateAccess(ledger: cache, network: .offline, nowSec: 10_000 + Registry.offlineGraceSeconds).access,
            .cachedPlayable
        )
        XCTAssertEqual(
            Engine.evaluateAccess(ledger: cache, network: .offline, nowSec: 10_000 + Registry.offlineGraceSeconds + 1).access,
            .cachedPlayableReverifyWhenOnline
        )
        let online = Engine.evaluateAccess(ledger: cache, network: .online, nowSec: 20_000)
        XCTAssertEqual(online.access, .verifiedOnline)
        XCTAssertEqual(online.ledger.lastVerifiedAtUnixSec, 20_000)
        XCTAssertEqual(Engine.evaluateAccess(ledger: cache, network: .online, nowSec: 5).ledger.lastVerifiedAtUnixSec, 10_000)
    }

    // MARK: Restore

    func testRestoreHasExactlyThreeOutcomes() {
        let local = ledger([IAPTransactionEvent(id: 1, at: 1, .starter(.taiwan), .verifiedActive)], verifiedAt: 100)
        let fetched = [
            IAPTransactionEvent(id: 1, at: 1, .starter(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanKansai), .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .pack(.hongKong), .revokedRefunded),
            IAPTransactionEvent(id: 4, at: 4, .pack(.japanNagoya), .pendingAskToBuy),
            IAPTransactionEvent(id: 5, at: 5, .bundle, .unverifiedSignatureRejected),
        ]
        let restored = Engine.restorePurchases(ledger: IAPLedger(), network: .online, fetched: fetched, nowSec: 500)
        XCTAssertEqual(restored.outcome, .restoredCount(2))
        XCTAssertEqual(restored.outcome.label, "restoredCount(2)")
        XCTAssertEqual(Engine.snapshot(of: restored.ledger).ownedRegions, [.taiwan, .japanKansai])
        XCTAssertEqual(restored.ledger.lastVerifiedAtUnixSec, 500)

        let none = Engine.restorePurchases(ledger: IAPLedger(), network: .online, fetched: [], nowSec: 500)
        XCTAssertEqual(none.outcome, .noPurchasesFound)
        XCTAssertEqual(none.outcome.label, "noPurchasesFound")

        let offline = Engine.restorePurchases(ledger: local, network: .offline, fetched: fetched, nowSec: 500)
        XCTAssertEqual(offline.outcome, .networkUnavailableKeptLocalCache)
        XCTAssertEqual(offline.ledger, local)
        XCTAssertEqual(Engine.snapshot(of: offline.ledger).ownedRegions, [.taiwan])

        let twice = Engine.restorePurchases(ledger: restored.ledger, network: .online, fetched: fetched, nowSec: 600)
        XCTAssertEqual(Engine.snapshot(of: twice.ledger), Engine.snapshot(of: restored.ledger))
    }

    // MARK: Idempotency

    func testMergeIgnoresOrderAndRepetition() {
        let events = [
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanKansai), .pendingAskToBuy),
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanKansai), .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .pack(.hongKong), .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .pack(.hongKong), .revokedRefunded),
            IAPTransactionEvent(id: 4, at: 4, .bundle, .unverifiedSignatureRejected),
        ]
        let reference = Engine.merge(events)
        let permutations = Self.permutations(of: Array(events.indices))
        XCTAssertEqual(permutations.count, 120)
        for order in permutations {
            let shuffled = order.map { events[$0] }
            XCTAssertEqual(Engine.merge(shuffled), reference, "\(order)")
            XCTAssertEqual(Engine.merge(shuffled + shuffled), reference, "replayed \(order)")
        }
        XCTAssertEqual(Engine.snapshot(of: ledger(events)), Engine.snapshot(of: ledger(events + events.reversed())))
        XCTAssertEqual(reference.records.map(\.state), [.verifiedActive, .revokedRefunded])
        XCTAssertEqual(reference.rejectedKeyCount, 1)
    }

    /// Every order of `items`, in a fixed sequence (no randomness).
    static func permutations(of items: [Int]) -> [[Int]] {
        guard items.count > 1 else { return [items] }
        var result: [[Int]] = []
        for (index, item) in items.enumerated() {
            var rest = items
            rest.remove(at: index)
            for tail in permutations(of: rest) {
                result.append([item] + tail)
            }
        }
        return result
    }

    // MARK: Standard cases

    func testSixteenStandardCasesMatchVerbatim() throws {
        let lines = try Engine.standardCaseLines()
        XCTAssertEqual(lines.count, 16)
        for (line, item) in zip(lines, Registry.standardCases) {
            XCTAssertEqual(line, item.expected, item.id)
        }
        XCTAssertEqual(Engine.selfCheck(), [])
    }

    func testDigestMatchesThePythonAudit() throws {
        XCTAssertEqual(Engine.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Engine.fnv1a64("foobar"), 0x8594_4171_f739_67e8)
        let lines = try Engine.standardCaseLines()
        XCTAssertEqual(Engine.fnv1a64(lines.joined(separator: "\n")), Registry.standardCasesDigestFNV1a64)
        XCTAssertEqual(Registry.standardCasesDigestFNV1a64, Self.pythonAuditDigest)
    }

    func testScriptErrorsAreReported() {
        XCTAssertThrowsError(try Engine.run(caseID: "X", script: "teleport taiwan"))
        XCTAssertThrowsError(try Engine.run(caseID: "X", script: "buy regionPack.osaka"))
        XCTAssertThrowsError(try Engine.run(caseID: "X", script: "ev 1 1 regionPack.taiwan maybe"))
        XCTAssertEqual(try Engine.run(caseID: "X", script: "snap"), "X|snap owned=- starter=- locked=0 bundle=0 pending=- revoked=- saves=- rejected=0 conflicts=0")
    }

    // MARK: Codable

    func testValuesRoundTripThroughJSON() throws {
        let cache = ledger([
            IAPTransactionEvent(id: 1, at: 1, .starter(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 2, at: 2, .pack(.japanKansai), .revokedRefunded),
            IAPTransactionEvent(id: 3, at: 3, .bundle, .pendingAskToBuy),
        ], verifiedAt: 77)
        let decodedLedger = try JSONDecoder().decode(IAPLedger.self, from: JSONEncoder().encode(cache))
        XCTAssertEqual(decodedLedger, cache)
        let snap = Engine.snapshot(of: cache)
        XCTAssertEqual(try JSONDecoder().decode(IAPEntitlementSnapshot.self, from: JSONEncoder().encode(snap)), snap)
        for outcome in [IAPRestoreOutcome.restoredCount(3), .noPurchasesFound, .networkUnavailableKeptLocalCache] {
            XCTAssertEqual(try JSONDecoder().decode(IAPRestoreOutcome.self, from: JSONEncoder().encode(outcome)), outcome)
        }
        let cases = Registry.standardCases
        XCTAssertEqual(try JSONDecoder().decode([IAPStandardCase].self, from: JSONEncoder().encode(cases)), cases)
    }
}
