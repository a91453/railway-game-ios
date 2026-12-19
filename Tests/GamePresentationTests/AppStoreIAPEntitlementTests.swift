import Foundation
import GamePresentation
import XCTest

/// Decision 1522, aligned by Decision 1649 (IAP-0b): the App Store 1.0
/// single-bundle region-unlock entitlement contract, five-layer local/Keychain
/// free-starter fallback, and 4A non-read-only revocation preservation
/// (`AppStoreIAPEntitlementRegistry`, `AppStoreIAPEntitlementEngine`).
final class AppStoreIAPEntitlementTests: XCTestCase {
    typealias Engine = AppStoreIAPEntitlementEngine
    typealias Registry = AppStoreIAPEntitlementRegistry

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private static let decisionPath = "docs/decisions/1649.md"

    /// The same number `tools/ui-checks/iap_entitlement_restore_audit.py --check`
    /// recomputes from its Python copy of the engine.
    static let pythonAuditDigest: UInt64 = 0xbf8e_4ec0_dc37_874a

    private func ledger(
        _ events: [IAPTransactionEvent],
        fallback: IAPStarterFallbackInput = IAPStarterFallbackInput(),
        verifiedAt: Int64 = 0
    ) -> IAPLedger {
        IAPLedger(events: events, starterFallback: fallback, lastVerifiedAtUnixSec: verifiedAt)
    }

    // MARK: Registry

    func testRegistryIsComplete() {
        XCTAssertEqual(Registry.decisionNumber, 1522)
        XCTAssertEqual(Registry.alignedDecisionNumber, 1649)
        XCTAssertEqual(Registry.regions, [.taiwan, .hongKong, .kyushuYamaguchi, .kansai])
        XCTAssertEqual(Registry.regions.map(\.order), [0, 1, 2, 3])
        XCTAssertEqual(Registry.productKinds, [.starterFreeRegion, .allRegionsBundle])
        XCTAssertEqual(Registry.storeKitProductKinds, [.allRegionsBundle])
        XCTAssertEqual(
            Registry.starterRegionSources,
            [.launcherPreferencesFreeMap, .keychainFreeMap, .airRoutesOpenedFirst, .earliestRealWorldSave, .unselectedFirstLaunch]
        )
        XCTAssertEqual(
            Registry.transactionStates,
            [.verifiedActive, .pendingAskToBuy, .revokedRefunded, .unverifiedSignatureRejected]
        )
        XCTAssertEqual(Registry.offlineGraceDays, 36500)
        XCTAssertEqual(Registry.offlineGraceSeconds, 3_153_600_000)
        XCTAssertEqual(Registry.allRegionsBundleEarlyBirdPriceMinorUnits, 15000)
        XCTAssertEqual(Registry.allRegionsBundleExpansionPriceMinorUnits, 22000)
        XCTAssertEqual(Registry.allRegionsBundlePriceMinorUnits, 15000)
        XCTAssertEqual(Registry.saveFilesDeletedByEngine, 0)
        XCTAssertEqual(IAPSaveFileAction.allCases, [.keepUntouched])

        let caseIDs = Registry.standardCases.map(\.id)
        XCTAssertEqual(caseIDs, (1...16).map { String(format: "C%02d", $0) })
        XCTAssertEqual(Registry.reviewScenarios.map(\.id), (1...12).map { String(format: "S%02d", $0) })
        for scenario in Registry.reviewScenarios {
            XCTAssertTrue(caseIDs.contains(scenario.caseID), scenario.id)
        }
        let resolvedKeys = Set(Registry.resolvedOwnerDecisions.map(\.key))
        XCTAssertEqual(
            resolvedKeys,
            ["productLineup", "allRegionsBundlePriceMinorUnits", "trainCatalogAndTrademarkPolicy", "revokedSavePolicy", "starterRegionChoice"]
        )
        let pendingKeys = Set(Registry.pendingOwnerDecisions.map(\.key))
        XCTAssertTrue(pendingKeys.isSuperset(of: ["appStoreProductIdentifiers", "familySharingEnrollment", "legacyFreeUpgradeFirstLockedBuild"]))
        XCTAssertTrue(Registry.pendingOwnerDecisions.allSatisfy { !$0.gameDefault.isEmpty })
    }

    func testProductKeysRoundTripAndRejectRetiredCatalogEntries() {
        let products = IAPRegion.allCases.map { IAPProduct.starter($0) } + [.bundle]
        for product in products {
            XCTAssertTrue(product.isWellFormed)
            XCTAssertEqual(IAPProduct(key: product.key), product)
            XCTAssertEqual(product.isStoreKitProduct, product.kind == .allRegionsBundle)
        }
        XCTAssertEqual(Set(products.map(\.sortIndex)).count, 5)
        XCTAssertNil(IAPProduct(key: "regionPack.taiwan"))
        XCTAssertNil(IAPProduct(key: "regionPack.kansai"))
        XCTAssertNil(IAPProduct(key: "starterFreeRegion.japanTokyo"))
        XCTAssertNil(IAPProduct(key: "starterFreeRegion.japanNagoya"))
        XCTAssertNil(IAPProduct(key: "starterFreeRegion.japanKansai"))
        XCTAssertNil(IAPProduct(key: "starterFreeRegion.rovaniemi"))
        XCTAssertNil(IAPProduct(key: "allRegionsBundle.taiwan"))
        XCTAssertFalse(IAPProduct(kind: .allRegionsBundle, region: .taiwan).isWellFormed)
        XCTAssertFalse(IAPProduct(kind: .starterFreeRegion, region: nil).isWellFormed)
    }

    // MARK: Five-layer local/Keychain free starter

    func testFiveLayerStarterFallbackPriorityOrder() {
        let empty = Engine.resolveStarter(from: IAPStarterFallbackInput())
        XCTAssertNil(empty.region)
        XCTAssertEqual(empty.source, .unselectedFirstLaunch)
        XCTAssertFalse(empty.isLocked)

        let layer4 = Engine.resolveStarter(from: IAPStarterFallbackInput(earliestRealWorldSave: .kansai))
        XCTAssertEqual(layer4.region, .kansai)
        XCTAssertEqual(layer4.source, .earliestRealWorldSave)
        XCTAssertTrue(layer4.isLocked)

        let layer3 = Engine.resolveStarter(from: IAPStarterFallbackInput(
            airRoutesOpenedFirst: .kyushuYamaguchi,
            earliestRealWorldSave: .kansai
        ))
        XCTAssertEqual(layer3.region, .kyushuYamaguchi)
        XCTAssertEqual(layer3.source, .airRoutesOpenedFirst)

        let layer2 = Engine.resolveStarter(from: IAPStarterFallbackInput(
            keychainFreeMap: .hongKong,
            airRoutesOpenedFirst: .kyushuYamaguchi,
            earliestRealWorldSave: .kansai
        ))
        XCTAssertEqual(layer2.region, .hongKong)
        XCTAssertEqual(layer2.source, .keychainFreeMap)

        let layer1 = Engine.resolveStarter(from: IAPStarterFallbackInput(
            launcherPreferencesFreeMap: .taiwan,
            keychainFreeMap: .hongKong,
            airRoutesOpenedFirst: .kyushuYamaguchi,
            earliestRealWorldSave: .kansai
        ))
        XCTAssertEqual(layer1.region, .taiwan)
        XCTAssertEqual(layer1.source, .launcherPreferencesFreeMap)
    }

    func testStarterRegionIsClaimedLocallyWithoutTierZeroIAP() {
        let first = Engine.claimStarter(.taiwan, ledger: IAPLedger())
        XCTAssertEqual(first.verdict, .allowedFreeClaim)
        XCTAssertTrue(first.ledger.events.isEmpty, "Free starter must not require a Price Tier 0 StoreKit transaction")
        XCTAssertEqual(first.ledger.starterFallback.launcherPreferencesFreeMap, .taiwan)
        XCTAssertEqual(first.ledger.starterFallback.keychainFreeMap, .taiwan)

        let snap = Engine.snapshot(of: first.ledger)
        XCTAssertEqual(snap.starterRegion, .taiwan)
        XCTAssertEqual(snap.starterSource, .launcherPreferencesFreeMap)
        XCTAssertTrue(snap.starterRegionLocked)
        XCTAssertEqual(snap.ownedRegions, [.taiwan])
        XCTAssertEqual(snap.verifiedActiveCount, 0)

        let again = Engine.claimStarter(.kyushuYamaguchi, ledger: first.ledger)
        XCTAssertEqual(again.verdict, .starterAlreadyLockedBlocked)
        XCTAssertEqual(again.ledger, first.ledger)
        XCTAssertEqual(Engine.claimStarter(.taiwan, ledger: first.ledger).verdict, .alreadyOwnedBlocked)

        // A bundle owner does not spend or mutate the free pick.
        let bundleOwner = ledger([IAPTransactionEvent(id: 9, at: 5, .bundle, .verifiedActive)])
        XCTAssertEqual(Engine.claimStarter(.hongKong, ledger: bundleOwner).verdict, .alreadyOwnedBlocked)
        XCTAssertFalse(Engine.snapshot(of: bundleOwner).starterRegionLocked)
    }

    func testTwoLegacyStarterRecordsGrantOnlyTheEarliest() {
        let snap = Engine.snapshot(of: ledger([
            IAPTransactionEvent(id: 2, at: 100, .starter(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 1, at: 100, .starter(.hongKong), .verifiedActive),
            IAPTransactionEvent(id: 3, at: 90, .starter(.kansai), .verifiedActive),
        ]))
        XCTAssertEqual(snap.starterRegion, .kansai)
        XCTAssertEqual(snap.starterSource, .keychainFreeMap)
        XCTAssertEqual(snap.ownedRegions, [.kansai])
    }

    // MARK: Single-bundle 1A purchase guard

    func testBundleIsSinglePurchasableProductAndNeverChargedTwice() {
        let starter = Engine.claimStarter(.taiwan, ledger: IAPLedger()).ledger
        XCTAssertEqual(Engine.evaluatePurchase(.starter(.taiwan), ledger: starter).verdict, .notPurchasable)
        XCTAssertEqual(Engine.evaluatePurchase(.starter(.kansai), ledger: starter).verdict, .notPurchasable)
        XCTAssertEqual(Engine.evaluatePurchase(.starter(.kansai), ledger: starter).chargeMinorUnits, 0)

        let allowed = Engine.evaluatePurchase(.bundle, ledger: starter)
        XCTAssertEqual(allowed.verdict, .allowedPurchase)
        XCTAssertEqual(allowed.chargeMinorUnits, Registry.allRegionsBundleEarlyBirdPriceMinorUnits)

        let bundled = ledger([IAPTransactionEvent(id: 7, at: 7, .bundle, .verifiedActive)], fallback: starter.starterFallback)
        let blocked = Engine.evaluatePurchase(.bundle, ledger: bundled)
        XCTAssertEqual(blocked.verdict, .alreadyOwnedBlocked)
        XCTAssertEqual(blocked.chargeMinorUnits, 0)
    }

    // MARK: Ask to Buy and signatures

    func testAskToBuyKeepsLockedAndDoesNotAskTwice() {
        let pending = ledger([IAPTransactionEvent(id: 5, at: 5, .bundle, .pendingAskToBuy)])
        let snap = Engine.snapshot(of: pending)
        XCTAssertEqual(snap.ownedRegions, [])
        XCTAssertEqual(snap.pendingProducts, [.bundle])
        XCTAssertEqual(Engine.evaluatePurchase(.bundle, ledger: pending).verdict, .awaitingApprovalBlocked)
        XCTAssertEqual(Engine.evaluatePurchase(.bundle, ledger: pending).chargeMinorUnits, 0)

        let approved = ledger(pending.events + [IAPTransactionEvent(id: 5, at: 5, .bundle, .verifiedActive)])
        XCTAssertEqual(Engine.snapshot(of: approved).ownedRegions, IAPRegion.allCases)
        XCTAssertEqual(Engine.snapshot(of: approved).pendingProducts, [])
    }

    func testUnverifiedSignaturesNeitherGrantNorRevoke() {
        let forgedGrant = ledger([IAPTransactionEvent(id: 8, at: 8, .bundle, .unverifiedSignatureRejected)])
        let snap = Engine.snapshot(of: forgedGrant)
        XCTAssertEqual(snap.ownedRegions, [])
        XCTAssertEqual(snap.rejectedKeyCount, 1)

        let forgedRevoke = ledger([
            IAPTransactionEvent(id: 9, at: 9, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 9, at: 9, .bundle, .unverifiedSignatureRejected),
        ])
        XCTAssertEqual(Engine.snapshot(of: forgedRevoke).ownedRegions, IAPRegion.allCases)
        XCTAssertEqual(Engine.snapshot(of: forgedRevoke).rejectedKeyCount, 0)

        let malformed = ledger([
            IAPTransactionEvent(id: 0, at: 9, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 3, at: -1, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 4, at: 9, IAPProduct(kind: .allRegionsBundle, region: .taiwan), .verifiedActive),
        ])
        XCTAssertEqual(Engine.snapshot(of: malformed).ownedRegions, [])
        XCTAssertEqual(Engine.snapshot(of: malformed).rejectedKeyCount, 3)

        let conflicting = ledger([
            IAPTransactionEvent(id: 6, at: 6, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 6, at: 6, .starter(.hongKong), .verifiedActive),
        ])
        XCTAssertEqual(Engine.snapshot(of: conflicting).ownedRegions, [])
        XCTAssertEqual(Engine.snapshot(of: conflicting).conflictingKeyCount, 1)
    }

    // MARK: 4A Refunds

    func testRefund4AKeepsExistingSavesPlayableAndSaveableAndOnlyLocksNewGames() {
        let refunded = ledger(
            [
                IAPTransactionEvent(id: 2, at: 2, .bundle, .verifiedActive),
                IAPTransactionEvent(id: 2, at: 2, .bundle, .revokedRefunded),
            ],
            fallback: IAPStarterFallbackInput(launcherPreferencesFreeMap: .taiwan, keychainFreeMap: .taiwan)
        )
        let snap = Engine.snapshot(of: refunded)
        XCTAssertEqual(snap.ownedRegions, [.taiwan])
        XCTAssertEqual(snap.revokedProducts, [.bundle])
        XCTAssertEqual(
            snap.saves.map(\.status),
            [.playable, .existingSavePlayableNewGameLocked, .existingSavePlayableNewGameLocked, .existingSavePlayableNewGameLocked]
        )
        XCTAssertTrue(snap.saves.allSatisfy { $0.fileAction == .keepUntouched })
        for save in snap.saves where save.region != .taiwan {
            XCTAssertTrue(save.status.canLoadAndPlayExistingSave, save.region.rawValue)
            XCTAssertTrue(save.status.canSaveExistingGame, save.region.rawValue)
            XCTAssertFalse(save.status.canStartNewGame, save.region.rawValue)
        }
        XCTAssertTrue(snap.saves[0].status.canStartNewGame)
        XCTAssertEqual(Engine.evaluatePurchase(.bundle, ledger: refunded).verdict, .allowedPurchase)

        let rebought = ledger(
            refunded.events + [IAPTransactionEvent(id: 3, at: 50, .bundle, .verifiedActive)],
            fallback: refunded.starterFallback
        )
        XCTAssertTrue(Engine.snapshot(of: rebought).saves.allSatisfy { $0.status == .playable && $0.status.canStartNewGame })
    }

    func testRevokedOlderBundleStillProtectedByActiveRepurchasedBundle() {
        let union = ledger([
            IAPTransactionEvent(id: 2, at: 2, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 2, at: 2, .bundle, .revokedRefunded),
            IAPTransactionEvent(id: 3, at: 3, .bundle, .verifiedActive),
        ])
        let snap = Engine.snapshot(of: union)
        XCTAssertEqual(snap.ownedRegions, IAPRegion.allCases)
        XCTAssertTrue(snap.saves.allSatisfy { $0.status == .playable })
        XCTAssertTrue(snap.ownership.allSatisfy { $0.viaBundle })
    }

    // MARK: Offline

    func testOfflineNeverLocksBoughtRegions() {
        let cache = ledger(
            [IAPTransactionEvent(id: 2, at: 2, .bundle, .verifiedActive)],
            fallback: IAPStarterFallbackInput(launcherPreferencesFreeMap: .taiwan, keychainFreeMap: .taiwan),
            verifiedAt: 10_000
        )
        let times: [Int64] = [0, 9_999, 10_000, 10_000 + 3 * 86_400, 10_000 + Registry.offlineGraceSeconds,
                              10_000 + Registry.offlineGraceSeconds + 1, Int64.max, Int64.min]
        for now in times {
            let result = Engine.evaluateAccess(ledger: cache, network: .offline, nowSec: now)
            XCTAssertEqual(result.playableRegions, IAPRegion.allCases, "now \(now)")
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

    func testRestoreHasExactlyThreeOutcomesAndCountsOnlyStoreKitProducts() {
        let local = ledger(
            [],
            fallback: IAPStarterFallbackInput(launcherPreferencesFreeMap: .taiwan, keychainFreeMap: .taiwan),
            verifiedAt: 100
        )
        let fetched = [
            IAPTransactionEvent(id: 1, at: 1, .starter(.taiwan), .verifiedActive),
            IAPTransactionEvent(id: 2, at: 2, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .bundle, .revokedRefunded),
            IAPTransactionEvent(id: 4, at: 4, .bundle, .pendingAskToBuy),
            IAPTransactionEvent(id: 5, at: 5, .bundle, .unverifiedSignatureRejected),
        ]
        let restored = Engine.restorePurchases(ledger: IAPLedger(), network: .online, fetched: fetched, nowSec: 500)
        XCTAssertEqual(restored.outcome, .restoredCount(1))
        XCTAssertEqual(restored.outcome.label, "restoredCount(1)")
        XCTAssertEqual(Engine.snapshot(of: restored.ledger).ownedRegions, IAPRegion.allCases)
        XCTAssertEqual(restored.ledger.lastVerifiedAtUnixSec, 500)

        let starterOnly = Engine.restorePurchases(
            ledger: IAPLedger(),
            network: .online,
            fetched: [IAPTransactionEvent(id: 1, at: 1, .starter(.hongKong), .verifiedActive)],
            nowSec: 500
        )
        XCTAssertEqual(starterOnly.outcome, .noPurchasesFound)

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
            IAPTransactionEvent(id: 2, at: 2, .bundle, .pendingAskToBuy),
            IAPTransactionEvent(id: 2, at: 2, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .bundle, .verifiedActive),
            IAPTransactionEvent(id: 3, at: 3, .bundle, .revokedRefunded),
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

    func testDigestMatchesThePythonAuditAndDecisionDoc() throws {
        XCTAssertEqual(Engine.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Engine.fnv1a64("foobar"), 0x8594_4171_f739_67e8)
        let lines = try Engine.standardCaseLines()
        XCTAssertEqual(Engine.fnv1a64(lines.joined(separator: "\n")), Registry.standardCasesDigestFNV1a64)
        XCTAssertEqual(Registry.standardCasesDigestFNV1a64, Self.pythonAuditDigest)

        let decision = try String(contentsOf: Self.root.appendingPathComponent(Self.decisionPath), encoding: .utf8)
        XCTAssertTrue(decision.hasPrefix("### 1649. "))
        let block = try XCTUnwrap(decision.components(separatedBy: "```text-iap-entitlement\n").dropFirst().first?
            .components(separatedBy: "```").first)
        XCTAssertEqual(block.split(separator: "\n").map(String.init), lines)
    }

    func testScriptErrorsAreReported() {
        XCTAssertThrowsError(try Engine.run(caseID: "X", script: "teleport taiwan"))
        XCTAssertThrowsError(try Engine.run(caseID: "X", script: "buy regionPack.taiwan"))
        XCTAssertThrowsError(try Engine.run(caseID: "X", script: "claim japanTokyo"))
        XCTAssertThrowsError(try Engine.run(caseID: "X", script: "fallback unknown taiwan"))
        XCTAssertThrowsError(try Engine.run(caseID: "X", script: "ev 1 1 allRegionsBundle maybe"))
        XCTAssertEqual(
            try Engine.run(caseID: "X", script: "snap"),
            "X|snap owned=- starter=- source=unselectedFirstLaunch locked=0 bundle=0 pending=- revoked=- saves=- rejected=0 conflicts=0"
        )
    }

    // MARK: Codable

    func testValuesRoundTripThroughJSON() throws {
        let cache = ledger(
            [
                IAPTransactionEvent(id: 2, at: 2, .bundle, .revokedRefunded),
                IAPTransactionEvent(id: 3, at: 3, .bundle, .pendingAskToBuy),
            ],
            fallback: IAPStarterFallbackInput(launcherPreferencesFreeMap: .taiwan, keychainFreeMap: .taiwan),
            verifiedAt: 77
        )
        let decodedLedger = try JSONDecoder().decode(IAPLedger.self, from: JSONEncoder().encode(cache))
        XCTAssertEqual(decodedLedger, cache)
        let snap = Engine.snapshot(of: cache)
        XCTAssertEqual(try JSONDecoder().decode(IAPEntitlementSnapshot.self, from: JSONEncoder().encode(snap)), snap)
        for outcome in [IAPRestoreOutcome.restoredCount(1), .noPurchasesFound, .networkUnavailableKeptLocalCache] {
            XCTAssertEqual(try JSONDecoder().decode(IAPRestoreOutcome.self, from: JSONEncoder().encode(outcome)), outcome)
        }
        let cases = Registry.standardCases
        XCTAssertEqual(try JSONDecoder().decode([IAPStandardCase].self, from: JSONEncoder().encode(cases)), cases)
    }
}
