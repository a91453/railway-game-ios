import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1660: cross-platform pure-value verification for
/// `AppStoreOriginalBuildGate` (leading decimal `AppTransaction` build gate +
/// evidence-based offline cache protection) and
/// `AppStoreStarterRegionInferenceEngine` (five-layer free starter inference +
/// `SaveLibrary.Entry.row` UTC creation timestamp ordering fix).
final class AppStoreStarterInferenceAndBuildGateTests: XCTestCase {
    typealias BuildGate = AppStoreOriginalBuildGate
    typealias StarterEngine = AppStoreStarterRegionInferenceEngine

    // MARK: - Component A: Build number parsing

    func testParseValidLeadingBuildNumbers() {
        XCTAssertEqual(BuildGate.parseBuildNumber("175"), .valid(175))
        XCTAssertEqual(BuildGate.parseBuildNumber("176"), .valid(176))
        XCTAssertEqual(BuildGate.parseBuildNumber("175.0"), .valid(175))
        XCTAssertEqual(BuildGate.parseBuildNumber("175.2"), .valid(175))
        XCTAssertEqual(BuildGate.parseBuildNumber("175.2.9"), .valid(175))
        XCTAssertEqual(BuildGate.parseBuildNumber("175 (debug)"), .valid(175))
        XCTAssertEqual(BuildGate.parseBuildNumber("175(beta)"), .valid(175))
        XCTAssertEqual(BuildGate.parseBuildNumber("175-rc1"), .valid(175))
        XCTAssertEqual(BuildGate.parseBuildNumber("175+meta"), .valid(175))
        XCTAssertEqual(BuildGate.parseBuildNumber(" 174 "), .valid(174))
        XCTAssertEqual(BuildGate.parseBuildNumber("\t2\n"), .valid(2))
        XCTAssertEqual(BuildGate.parseBuildNumber("148"), .valid(148))
        XCTAssertEqual(BuildGate.parseBuildNumber("1"), .valid(1))
        XCTAssertEqual(BuildGate.parseLeadingBuildNumber(" 174 "), 174)
        XCTAssertEqual(BuildGate.parseLeadingBuildNumber("175.2"), 175)
    }

    func testParseRejectsSandboxPlaceholderVersion() {
        XCTAssertEqual(BuildGate.parseBuildNumber("1.0"), .sandboxPlaceholder)
        XCTAssertEqual(BuildGate.parseBuildNumber(" 1.0 "), .sandboxPlaceholder)
        XCTAssertEqual(BuildGate.parseBuildNumber("\n1.0\t"), .sandboxPlaceholder)
        XCTAssertNil(BuildGate.parseLeadingBuildNumber("1.0"))
        XCTAssertNil(BuildGate.parseLeadingBuildNumber(" 1.0 "))
    }

    func testParseRejectsMissingEmptyZeroNegativeMalformedAndOverflow() {
        XCTAssertEqual(BuildGate.parseBuildNumber(nil), .missing)
        XCTAssertEqual(BuildGate.parseBuildNumber(""), .empty)
        XCTAssertEqual(BuildGate.parseBuildNumber("   \t\n "), .empty)
        XCTAssertEqual(BuildGate.parseBuildNumber("0"), .nonPositive(0))
        XCTAssertEqual(BuildGate.parseBuildNumber("00"), .nonPositive(0))
        XCTAssertEqual(BuildGate.parseBuildNumber("0.0"), .nonPositive(0))
        XCTAssertEqual(BuildGate.parseBuildNumber("-5"), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("+175"), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("abc"), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("175abc"), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("175."), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("175.abc"), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("v175"), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("١٧٥"), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("１７５"), .invalidFormat)
        XCTAssertEqual(BuildGate.parseBuildNumber("99999999999999999999999999999"), .overflow)

        for rejected in [nil, "", "   ", "0", "-5", "abc", "175abc", "99999999999999999999999999999"] {
            XCTAssertNil(BuildGate.parseLeadingBuildNumber(rejected))
        }
    }

    // MARK: - Component A: Legacy free migration gate

    func testLegacyGateDisabledWhenCutoffIsNilOrInvalid() {
        let nilCutoff = BuildGate.evaluateLegacyBuild(
            originalAppVersion: "175",
            environment: .production,
            firstLockedBuild: nil
        )
        XCTAssertEqual(nilCutoff, .standardLocked(reason: .gateDisabledNoCutoff, parsedBuild: nil))
        XCTAssertFalse(nilCutoff.isLegacyFreeAccess)

        for badCutoff in [1, 0, -5] {
            let verdict = BuildGate.evaluateLegacyBuild(
                originalAppVersion: "175",
                environment: .production,
                firstLockedBuild: badCutoff
            )
            XCTAssertEqual(verdict, .standardLocked(reason: .invalidCutoffThreshold, parsedBuild: nil))
            XCTAssertFalse(verdict.isLegacyFreeAccess)
        }
    }

    func testLegacyGateEnvironmentIsolationProductionVsSandboxVsXcode() {
        let prod = BuildGate.evaluateLegacyBuild(
            originalAppVersion: "175",
            environment: .production,
            firstLockedBuild: 176
        )
        XCTAssertEqual(prod, .legacyFreeAccess(parsedBuild: 175, firstLockedBuild: 176))
        XCTAssertTrue(prod.isLegacyFreeAccess)

        for nonProd in [AppStoreTransactionEnvironment.sandbox, .xcode] {
            let sandboxSentinel = BuildGate.evaluateLegacyBuild(
                originalAppVersion: "1.0",
                environment: nonProd,
                firstLockedBuild: 176
            )
            XCTAssertEqual(sandboxSentinel, .standardLocked(reason: .nonProductionEnvironment, parsedBuild: nil))
            XCTAssertFalse(sandboxSentinel.isLegacyFreeAccess)

            let numericInNonProd = BuildGate.evaluateLegacyBuild(
                originalAppVersion: "175",
                environment: nonProd,
                firstLockedBuild: 176
            )
            XCTAssertEqual(numericInNonProd, .standardLocked(reason: .nonProductionEnvironment, parsedBuild: 175))
            XCTAssertFalse(numericInNonProd.isLegacyFreeAccess)
        }
    }

    func testLegacyGateBoundaryAtFirstLockedBuildMinusOneAndExactCutoff() {
        let cutoff = 176

        for eligible in ["175", "175.0", "175.2", "175 (debug)", " 174 "] {
            let verdict = BuildGate.evaluateLegacyBuild(
                originalAppVersion: eligible,
                environment: .production,
                firstLockedBuild: cutoff
            )
            XCTAssertTrue(verdict.isLegacyFreeAccess, "Expected legacy access for \(eligible)")
            XCTAssertLessThan(verdict.parsedBuild ?? Int.max, cutoff)
        }

        let exactCutoff = BuildGate.evaluateLegacyBuild(
            originalAppVersion: "176",
            environment: .production,
            firstLockedBuild: cutoff
        )
        XCTAssertEqual(exactCutoff, .standardLocked(reason: .buildAtOrAboveCutoff, parsedBuild: 176))
        XCTAssertFalse(exactCutoff.isLegacyFreeAccess)

        let aboveCutoff = BuildGate.evaluateLegacyBuild(
            originalAppVersion: "177",
            environment: .production,
            firstLockedBuild: cutoff
        )
        XCTAssertEqual(aboveCutoff, .standardLocked(reason: .buildAtOrAboveCutoff, parsedBuild: 177))
        XCTAssertFalse(aboveCutoff.isLegacyFreeAccess)
    }

    /// Decision 1791: explicit 0.7.0 (177) / 0.8.0 (178) boundary coverage,
    /// plus sandbox `"1.0"` and disabled (`nil`) cutoff checks.
    func testLegacyGateBoundaryAt177And178Cutoff() {
        for eligible in ["177", "177.1"] {
            let verdict = BuildGate.evaluateLegacyBuild(
                originalAppVersion: eligible,
                environment: .production,
                firstLockedBuild: 178
            )
            XCTAssertEqual(verdict, .legacyFreeAccess(parsedBuild: 177, firstLockedBuild: 178))
            XCTAssertTrue(verdict.isLegacyFreeAccess)
        }
        for locked in ["178", "179"] {
            let verdict = BuildGate.evaluateLegacyBuild(
                originalAppVersion: locked,
                environment: .production,
                firstLockedBuild: 178
            )
            XCTAssertFalse(verdict.isLegacyFreeAccess)
            XCTAssertEqual(verdict, .standardLocked(reason: .buildAtOrAboveCutoff, parsedBuild: Int(locked)))
        }
        XCTAssertFalse(
            BuildGate.evaluateLegacyBuild(originalAppVersion: "1.0", environment: .sandbox, firstLockedBuild: 178)
                .isLegacyFreeAccess
        )
        XCTAssertEqual(
            BuildGate.evaluateLegacyBuild(originalAppVersion: "177", environment: .production, firstLockedBuild: nil),
            .standardLocked(reason: .gateDisabledNoCutoff, parsedBuild: nil)
        )
    }

    func testLegacyGateUsesIntegerComparisonNotLexicographicalStringOrder() {
        // String comparison would falsely consider "148" < "2".
        let build2Before148 = BuildGate.evaluateLegacyBuild(
            originalAppVersion: "2",
            environment: .production,
            firstLockedBuild: 148
        )
        XCTAssertEqual(build2Before148, .legacyFreeAccess(parsedBuild: 2, firstLockedBuild: 148))

        let build148AtCutoff2 = BuildGate.evaluateLegacyBuild(
            originalAppVersion: "148",
            environment: .production,
            firstLockedBuild: 2
        )
        XCTAssertEqual(build148AtCutoff2, .standardLocked(reason: .buildAtOrAboveCutoff, parsedBuild: 148))
    }

    func testLegacyGateDoubleDefendsAgainstSandboxPlaceholderInProduction() {
        let verdict = BuildGate.evaluateLegacyBuild(
            originalAppVersion: "1.0",
            environment: .production,
            firstLockedBuild: 176
        )
        XCTAssertEqual(verdict, .standardLocked(reason: .sandboxPlaceholderVersion, parsedBuild: nil))
        XCTAssertFalse(verdict.isLegacyFreeAccess)
    }

    func testLegacyGateRejectsMissingEmptyZeroNegativeOverflowInProduction() {
        for badVersion in [nil, "", "0", "-5", "abc", "99999999999999999999999999999"] {
            let verdict = BuildGate.evaluateLegacyBuild(
                originalAppVersion: badVersion,
                environment: .production,
                firstLockedBuild: 176
            )
            XCTAssertEqual(verdict, .standardLocked(reason: .missingOrUnparseableVersion, parsedBuild: nil))
            XCTAssertFalse(verdict.isLegacyFreeAccess)
        }
    }

    // MARK: - Component A: Evidence-based downgrade & offline cache protection

    func testReconcileOfflinePreservesCachedPaidFamilyAndLegacyAccess() {
        let cachedStates: [AppStoreCachedUnlockState] = [
            AppStoreCachedUnlockState(paidOwnership: .purchased, legacyFreeAccessVerified: false),
            AppStoreCachedUnlockState(paidOwnership: .familyShared, legacyFreeAccessVerified: false),
            AppStoreCachedUnlockState(paidOwnership: nil, legacyFreeAccessVerified: true),
            AppStoreCachedUnlockState(paidOwnership: nil, legacyFreeAccessVerified: false),
        ]

        for cached in cachedStates {
            let result = BuildGate.reconcileEntitlement(
                cached: cached,
                evidence: .unavailableOffline,
                firstLockedBuild: 176
            )
            XCTAssertEqual(result.nextState, cached)
            XCTAssertEqual(result.transition, .preservedCacheOffline)
            XCTAssertFalse(result.downgraded)
            XCTAssertTrue(result.existingSavesRemainPlayable)
        }
    }

    func testReconcileUnverifiedSignatureAndPendingNeverGrantOrDowngrade() {
        let locked = AppStoreCachedUnlockState()
        let purchased = AppStoreCachedUnlockState(paidOwnership: .purchased)

        let unverifiedLocked = BuildGate.reconcileEntitlement(cached: locked, evidence: .unverifiedSignature)
        XCTAssertFalse(unverifiedLocked.nextState.isUnlocked)
        XCTAssertEqual(unverifiedLocked.transition, .preservedCacheUnverified)
        XCTAssertFalse(unverifiedLocked.downgraded)

        let unverifiedPurchased = BuildGate.reconcileEntitlement(cached: purchased, evidence: .unverifiedSignature)
        XCTAssertEqual(unverifiedPurchased.nextState, purchased)
        XCTAssertEqual(unverifiedPurchased.transition, .preservedCacheUnverified)
        XCTAssertFalse(unverifiedPurchased.downgraded)

        let pendingLocked = BuildGate.reconcileEntitlement(cached: locked, evidence: .pendingAskToBuy)
        XCTAssertFalse(pendingLocked.nextState.isUnlocked)
        XCTAssertEqual(pendingLocked.transition, .preservedCachePending)

        let pendingPurchased = BuildGate.reconcileEntitlement(cached: purchased, evidence: .pendingAskToBuy)
        XCTAssertEqual(pendingPurchased.nextState, purchased)
        XCTAssertEqual(pendingPurchased.transition, .preservedCachePending)
        XCTAssertFalse(pendingPurchased.downgraded)
    }

    func testReconcileExplicitRevocationDowngradesPaidAccessWith4ASaveProtection() {
        let purchased = AppStoreCachedUnlockState(paidOwnership: .purchased)
        let refunded = BuildGate.reconcileEntitlement(cached: purchased, evidence: .revoked(cause: .refunded))
        XCTAssertFalse(refunded.nextState.isUnlocked)
        XCTAssertEqual(refunded.nextState.effectiveOrigin, .locked)
        XCTAssertEqual(refunded.transition, .downgradedByRevocation(.refunded))
        XCTAssertTrue(refunded.downgraded)
        XCTAssertTrue(refunded.existingSavesRemainPlayable)

        let family = AppStoreCachedUnlockState(paidOwnership: .familyShared)
        let exited = BuildGate.reconcileEntitlement(cached: family, evidence: .revoked(cause: .familySharingExited))
        XCTAssertFalse(exited.nextState.isUnlocked)
        XCTAssertEqual(exited.transition, .downgradedByRevocation(.familySharingExited))
        XCTAssertTrue(exited.downgraded)
        XCTAssertTrue(exited.existingSavesRemainPlayable)
    }

    func testReconcileConfirmedNotOwnedDowngradesPaidAccess() {
        let family = AppStoreCachedUnlockState(paidOwnership: .familyShared)
        let confirmed = BuildGate.reconcileEntitlement(cached: family, evidence: .notOwnedConfirmed)
        XCTAssertFalse(confirmed.nextState.isUnlocked)
        XCTAssertEqual(confirmed.transition, .downgradedByConfirmedNotOwned)
        XCTAssertTrue(confirmed.downgraded)
        XCTAssertTrue(confirmed.existingSavesRemainPlayable)

        let alreadyLocked = AppStoreCachedUnlockState()
        let noChange = BuildGate.reconcileEntitlement(cached: alreadyLocked, evidence: .notOwnedConfirmed)
        XCTAssertFalse(noChange.nextState.isUnlocked)
        XCTAssertEqual(noChange.transition, .preservedCacheNoChange)
        XCTAssertFalse(noChange.downgraded)
    }

    func testReconcileLegacyAccessSurvivesPaidRevocationAndNotOwnedConfirmed() {
        let both = AppStoreCachedUnlockState(paidOwnership: .purchased, legacyFreeAccessVerified: true)

        let revoked = BuildGate.reconcileEntitlement(cached: both, evidence: .revoked(cause: .refunded))
        XCTAssertNil(revoked.nextState.paidOwnership)
        XCTAssertTrue(revoked.nextState.legacyFreeAccessVerified)
        XCTAssertTrue(revoked.nextState.isUnlocked)
        XCTAssertEqual(revoked.nextState.effectiveOrigin, .legacyFreeAccess)
        XCTAssertEqual(revoked.transition, .paidRevokedRetainedLegacy(.refunded))
        XCTAssertFalse(revoked.downgraded)

        let syncedEmpty = BuildGate.reconcileEntitlement(cached: both, evidence: .notOwnedConfirmed)
        XCTAssertNil(syncedEmpty.nextState.paidOwnership)
        XCTAssertTrue(syncedEmpty.nextState.legacyFreeAccessVerified)
        XCTAssertTrue(syncedEmpty.nextState.isUnlocked)
        XCTAssertEqual(syncedEmpty.transition, .paidClearedRetainedLegacy)
        XCTAssertFalse(syncedEmpty.downgraded)
    }

    func testReconcileAppTransactionGrantsLegacyInProductionAndPreservesCacheOnFailure() {
        let locked = AppStoreCachedUnlockState()
        let granted = BuildGate.reconcileEntitlement(
            cached: locked,
            evidence: .appTransaction(originalAppVersion: "175", environment: .production),
            firstLockedBuild: 176
        )
        XCTAssertTrue(granted.nextState.legacyFreeAccessVerified)
        XCTAssertTrue(granted.nextState.isUnlocked)
        XCTAssertEqual(granted.transition, .grantedLegacyFreeAccess(parsedBuild: 175))
        XCTAssertEqual(granted.legacyVerdict, .legacyFreeAccess(parsedBuild: 175, firstLockedBuild: 176))
        XCTAssertFalse(granted.downgraded)

        let purchased = AppStoreCachedUnlockState(paidOwnership: .purchased)
        let deniedSandbox = BuildGate.reconcileEntitlement(
            cached: purchased,
            evidence: .appTransaction(originalAppVersion: "1.0", environment: .sandbox),
            firstLockedBuild: 176
        )
        XCTAssertEqual(deniedSandbox.nextState, purchased)
        XCTAssertEqual(deniedSandbox.transition, .preservedCacheNoChange)
        XCTAssertEqual(deniedSandbox.legacyVerdict, .standardLocked(reason: .nonProductionEnvironment, parsedBuild: nil))
        XCTAssertFalse(deniedSandbox.downgraded)
    }

    // MARK: - Component B: Map ID normalization & SaveLibrary.Entry.row parsing

    func testRegionMapIDNormalizationMatchesRegistryAndExcludesRovaniemiAndUnlaunched() {
        XCTAssertEqual(StarterEngine.eligibleRegions, AppStoreIAPEntitlementRegistry.regions)
        XCTAssertEqual(StarterEngine.region(forMapID: "taiwan"), .taiwan)
        XCTAssertEqual(StarterEngine.region(forMapID: "hongKong"), .hongKong)
        XCTAssertEqual(StarterEngine.region(forMapID: "fukuoka"), .kyushuYamaguchi)
        XCTAssertEqual(StarterEngine.region(forMapID: "kyushuYamaguchi"), .kyushuYamaguchi)
        XCTAssertEqual(StarterEngine.region(forMapID: "kansai"), .kansai)

        for region in AppStoreIAPEntitlementRegistry.regions {
            let airID = StarterEngine.canonicalAirMapID(for: region)
            XCTAssertEqual(StarterEngine.region(forMapID: airID), region)
        }

        XCTAssertNil(StarterEngine.region(forMapID: "rovaniemi"))
        XCTAssertTrue(StarterEngine.isAlwaysFreeNonStarterMapID("rovaniemi"))
        XCTAssertFalse(StarterEngine.isAlwaysFreeNonStarterMapID("taiwan"))

        for excluded in ["", " taiwan ", "tokyo", "japanTokyo", "nagoya", "japanNagoya", "japanKansai", "blank", "tutorial"] {
            XCTAssertNil(StarterEngine.region(forMapID: excluded), "Should reject \(excluded)")
        }
    }

    func testParseSaveRowCreationStampValidLeapYearsAndCollisionSuffixes() {
        let base = StarterEngine.parseSaveRowCreationStamp("save-2026-11-10 083000.json")
        XCTAssertEqual(
            base,
            AppStoreSaveRowCreationStamp(year: 2026, month: 11, day: 10, hour: 8, minute: 30, second: 0, sequenceNumber: 1)
        )

        let second = StarterEngine.parseSaveRowCreationStamp("save-2026-11-10 083000-2.json")
        XCTAssertEqual(second?.sequenceNumber, 2)

        let tenth = StarterEngine.parseSaveRowCreationStamp("save-2026-11-10 083000-10.json")
        XCTAssertEqual(tenth?.sequenceNumber, 10)

        let leap = StarterEngine.parseSaveRowCreationStamp("save-2024-02-29 235959.json")
        XCTAssertEqual(
            leap,
            AppStoreSaveRowCreationStamp(year: 2024, month: 2, day: 29, hour: 23, minute: 59, second: 59, sequenceNumber: 1)
        )

        let invalidRows: [String?] = [
            nil,
            "",
            "autosave.json",
            "autosave-1.json",
            "save-2026-02-29 120000.json",
            "save-2026-13-01 120000.json",
            "save-2026-11-31 120000.json",
            "save-2026-11-10 240000.json",
            "save-2026-11-10 086000.json",
            "save-2026-11-10 083060.json",
            "save-2026-11-10 083000-0.json",
            "save-2026-11-10 083000-1.json",
            "save-2026-11-10 083000-02.json",
            "save-2026-11-10 083000-.json",
            "custom-save.json",
        ]
        for row in invalidRows {
            XCTAssertNil(StarterEngine.parseSaveRowCreationStamp(row), "Expected nil for \(String(describing: row))")
        }
    }

    // MARK: - Component B: Entry.row vs savedAt ordering fixes

    func testSaveRowOrderingFixesLegacySavedAtBug() {
        // Taiwan was started first (Nov 1) and kept being played/saved until Dec 20.
        // Hong Kong was started later (Nov 15) and abandoned on Nov 15.
        // Sorting by `savedAt` would wrongly pick Hong Kong; sorting by `Entry.row` picks Taiwan.
        let taiwan = AppStoreSaveCandidate(
            id: "save-2026-11-01 080000.json",
            row: "save-2026-11-01 080000.json",
            savedAtUnixSec: 1_797_724_800, // Dec 20
            isRealWorld: true,
            isReadable: true,
            mapID: "taiwan"
        )
        let hongKong = AppStoreSaveCandidate(
            id: "save-2026-11-15 100000.json",
            row: "save-2026-11-15 100000.json",
            savedAtUnixSec: 1_794_736_800, // Nov 15 (earlier savedAt, newer row!)
            isRealWorld: true,
            isReadable: true,
            mapID: "hongKong"
        )

        let result = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(saveCandidates: [hongKong, taiwan])
        )
        XCTAssertEqual(result.outcome, .inferred(region: .taiwan, source: .earliestRealWorldSave))
        XCTAssertEqual(result.matchedSaveID, taiwan.id)
        XCTAssertEqual(result.resolution, AppStoreIAPEntitlementEngine.resolveStarter(from: result.fallbackInput))
    }

    func testSaveRowOrderingFixesASCIICollisionSuffixAndNumericOrdering() {
        // ASCII '-' (0x2D) < '.' (0x2E) and "10" < "2" in plain string sort.
        // Structural stamp ordering must place base (1) < -2 < -10.
        let base = AppStoreSaveCandidate(
            id: "save-2026-11-01 080000.json",
            row: "save-2026-11-01 080000.json",
            savedAtUnixSec: 3000,
            mapID: "kansai"
        )
        let second = AppStoreSaveCandidate(
            id: "save-2026-11-01 080000-2.json",
            row: "save-2026-11-01 080000-2.json",
            savedAtUnixSec: 2000,
            mapID: "hongKong"
        )
        let tenth = AppStoreSaveCandidate(
            id: "save-2026-11-01 080000-10.json",
            row: "save-2026-11-01 080000-10.json",
            savedAtUnixSec: 1000,
            mapID: "taiwan"
        )

        let ordered = StarterEngine.orderedRealWorldSaves([tenth, second, base])
        XCTAssertEqual(ordered.map(\.id), [base.id, second.id, tenth.id])

        let inferred = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(saveCandidates: [tenth, second, base])
        )
        XCTAssertEqual(inferred.outcome, .inferred(region: .kansai, source: .earliestRealWorldSave))
        XCTAssertEqual(inferred.matchedSaveID, base.id)
    }

    func testSaveRowOrderingTiersRowlessAutosavesLastAndDeduplicatesSharedRow() {
        let sharedRow = "save-2026-10-01 090000.json"
        let rovManual = AppStoreSaveCandidate(
            id: sharedRow,
            row: sharedRow,
            savedAtUnixSec: 1000,
            mapID: "rovaniemi"
        )
        let rovAuto1 = AppStoreSaveCandidate(
            id: "autosave-1.json",
            row: sharedRow,
            savedAtUnixSec: 1100,
            mapID: "rovaniemi"
        )
        let rovAuto2 = AppStoreSaveCandidate(
            id: "autosave-2.json",
            row: sharedRow,
            savedAtUnixSec: 1200,
            mapID: "rovaniemi"
        )
        let rovAutoLatest = AppStoreSaveCandidate(
            id: "autosave.json",
            row: sharedRow,
            savedAtUnixSec: 1300,
            mapID: "rovaniemi"
        )
        let customRow = AppStoreSaveCandidate(
            id: "imported-legacy.json",
            row: "imported-legacy.json",
            savedAtUnixSec: 500,
            mapID: "fukuoka"
        )
        let rowlessOlder = AppStoreSaveCandidate(
            id: "autosave-3.json",
            row: nil,
            savedAtUnixSec: 100,
            mapID: "hongKong"
        )
        let rowlessNewer = AppStoreSaveCandidate(
            id: "autosave-4.json",
            row: nil,
            savedAtUnixSec: 200,
            mapID: "taiwan"
        )

        let ordered = StarterEngine.orderedRealWorldSaves([
            rowlessNewer, rovAutoLatest, customRow, rovAuto2, rowlessOlder, rovAuto1, rovManual,
        ])
        // Shared Rovaniemi row collapses to 1 entry (Tier 0), followed by customRow (Tier 1), then rowless autosaves by savedAt ascending (Tier 2).
        XCTAssertEqual(ordered.map(\.id), [sharedRow, customRow.id, rowlessOlder.id, rowlessNewer.id])

        // Because the 4 Rovaniemi entries collapsed to 1 row, customRow is #2 (within limit 3) and resolves to kyushuYamaguchi!
        let result = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                saveCandidates: [rowlessNewer, rovAutoLatest, customRow, rovAuto2, rowlessOlder, rovAuto1, rovManual]
            )
        )
        XCTAssertEqual(result.outcome, .inferred(region: .kyushuYamaguchi, source: .earliestRealWorldSave))
        XCTAssertEqual(result.matchedSaveID, customRow.id)
    }

    // MARK: - Component B: Five-layer inference hierarchy & exclusions

    func testFiveLayerPriorityHierarchyMatchesDecision1649() {
        let saveKansai = AppStoreSaveCandidate(
            id: "save-2026-11-01 080000.json",
            row: "save-2026-11-01 080000.json",
            savedAtUnixSec: 1000,
            mapID: "kansai"
        )

        // Layer 5: no evidence -> needsUserSelection
        let l5 = StarterEngine.inferStarterRegion(from: AppStoreStarterInferenceInput())
        XCTAssertEqual(l5.outcome, .needsUserSelection)
        XCTAssertTrue(l5.outcome.needsUserSelection)
        XCTAssertEqual(l5.outcome.source, .unselectedFirstLaunch)
        XCTAssertNil(l5.outcome.region)
        XCTAssertNil(l5.matchedSaveID)
        XCTAssertEqual(l5.resolution, AppStoreIAPEntitlementEngine.resolveStarter(from: l5.fallbackInput))

        // Layer 4: earliest real-world save
        let l4 = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(saveCandidates: [saveKansai])
        )
        XCTAssertEqual(l4.outcome, .inferred(region: .kansai, source: .earliestRealWorldSave))
        XCTAssertEqual(l4.matchedSaveID, saveKansai.id)
        XCTAssertEqual(l4.resolution, AppStoreIAPEntitlementEngine.resolveStarter(from: l4.fallbackInput))

        // Layer 3 overrides Layer 4
        let l3 = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                airRoutesOpenedMapIDs: ["fukuoka"],
                saveCandidates: [saveKansai]
            )
        )
        XCTAssertEqual(l3.outcome, .inferred(region: .kyushuYamaguchi, source: .airRoutesOpenedFirst))
        XCTAssertNil(l3.matchedSaveID)
        XCTAssertEqual(l3.resolution, AppStoreIAPEntitlementEngine.resolveStarter(from: l3.fallbackInput))

        // Layer 2 overrides Layer 3 and 4
        let l2 = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                keychainFreeMapID: "hongKong",
                airRoutesOpenedMapIDs: ["fukuoka"],
                saveCandidates: [saveKansai]
            )
        )
        XCTAssertEqual(l2.outcome, .inferred(region: .hongKong, source: .keychainFreeMap))
        XCTAssertNil(l2.matchedSaveID)
        XCTAssertEqual(l2.resolution, AppStoreIAPEntitlementEngine.resolveStarter(from: l2.fallbackInput))

        // Layer 1 overrides Layer 2, 3, and 4
        let l1 = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                launcherPreferencesFreeMapID: "taiwan",
                keychainFreeMapID: "hongKong",
                airRoutesOpenedMapIDs: ["fukuoka"],
                saveCandidates: [saveKansai]
            )
        )
        XCTAssertEqual(l1.outcome, .inferred(region: .taiwan, source: .launcherPreferencesFreeMap))
        XCTAssertNil(l1.matchedSaveID)
        XCTAssertEqual(l1.resolution, AppStoreIAPEntitlementEngine.resolveStarter(from: l1.fallbackInput))
    }

    func testSkipsRovaniemiAndUnknownMapIDsAcrossAllFourLayers() {
        let rovSave = AppStoreSaveCandidate(
            id: "save-2026-10-01 080000.json",
            row: "save-2026-10-01 080000.json",
            savedAtUnixSec: 1000,
            mapID: "rovaniemi"
        )
        let tokyoSave = AppStoreSaveCandidate(
            id: "save-2026-10-02 080000.json",
            row: "save-2026-10-02 080000.json",
            savedAtUnixSec: 2000,
            mapID: "japanTokyo"
        )
        let hkSave = AppStoreSaveCandidate(
            id: "save-2026-10-03 080000.json",
            row: "save-2026-10-03 080000.json",
            savedAtUnixSec: 3000,
            mapID: "hongKong"
        )

        let result = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                launcherPreferencesFreeMapID: "rovaniemi",
                keychainFreeMapID: "japanTokyo",
                airRoutesOpenedMapIDs: ["rovaniemi", "japanNagoya"],
                saveCandidates: [hkSave, tokyoSave, rovSave]
            )
        )

        XCTAssertEqual(result.outcome, .inferred(region: .hongKong, source: .earliestRealWorldSave))
        XCTAssertEqual(result.matchedSaveID, hkSave.id)
        XCTAssertEqual(
            result.skippedCandidates.map { "\($0.layer.rawValue):\($0.reason.rawValue)" },
            [
                "launcherPreferencesFreeMap:alwaysFreeNonStarterRegion",
                "keychainFreeMap:unknownOrUnlaunchedMapID",
                "airRoutesOpenedFirst:alwaysFreeNonStarterRegion",
                "airRoutesOpenedFirst:unknownOrUnlaunchedMapID",
                "earliestRealWorldSave:alwaysFreeNonStarterRegion",
                "earliestRealWorldSave:unknownOrUnlaunchedMapID",
            ]
        )
    }

    func testExcludesRevokedRegionsAcrossAllLayers() {
        let saveTaiwan = AppStoreSaveCandidate(
            id: "save-2026-10-01 080000.json",
            row: "save-2026-10-01 080000.json",
            savedAtUnixSec: 1000,
            mapID: "taiwan"
        )
        let saveKansai = AppStoreSaveCandidate(
            id: "save-2026-10-02 080000.json",
            row: "save-2026-10-02 080000.json",
            savedAtUnixSec: 2000,
            mapID: "kansai"
        )

        // Taiwan, Hong Kong, Kyushu revoked -> skips Layers 1–3 and Taiwan save, picks Kansai from Layer 4.
        let partial = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                launcherPreferencesFreeMapID: "taiwan",
                keychainFreeMapID: "hongKong",
                airRoutesOpenedMapIDs: ["fukuoka"],
                saveCandidates: [saveTaiwan, saveKansai],
                revokedRegions: [.taiwan, .hongKong, .kyushuYamaguchi]
            )
        )
        XCTAssertEqual(partial.outcome, .inferred(region: .kansai, source: .earliestRealWorldSave))
        XCTAssertEqual(partial.matchedSaveID, saveKansai.id)
        XCTAssertEqual(partial.skippedCandidates.filter { $0.reason == .revokedRegionExcluded }.count, 4)

        // All 4 launch regions revoked -> returns needsUserSelection.
        let allRevoked = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                launcherPreferencesFreeMapID: "taiwan",
                keychainFreeMapID: "hongKong",
                airRoutesOpenedMapIDs: ["fukuoka", "kansai"],
                saveCandidates: [saveTaiwan, saveKansai],
                revokedRegions: Set(AppStoreIAPEntitlementRegistry.regions)
            )
        )
        XCTAssertEqual(allRevoked.outcome, .needsUserSelection)
        XCTAssertNil(allRevoked.matchedSaveID)
    }

    func testLayer4ScanLimitEnforcedAndNonRealWorldOrUnreadableSavesDoNotConsumeBudget() {
        let blankSave = AppStoreSaveCandidate(
            id: "save-2026-01-01 000000.json",
            row: "save-2026-01-01 000000.json",
            savedAtUnixSec: 10,
            isRealWorld: false,
            isReadable: true,
            mapID: "taiwan"
        )
        let unreadableSave = AppStoreSaveCandidate(
            id: "save-2026-01-02 000000.json",
            row: "save-2026-01-02 000000.json",
            savedAtUnixSec: 20,
            isRealWorld: true,
            isReadable: false,
            mapID: "taiwan"
        )
        let rov1 = AppStoreSaveCandidate(id: "save-2026-02-01 000000.json", row: "save-2026-02-01 000000.json", mapID: "rovaniemi")
        let rov2 = AppStoreSaveCandidate(id: "save-2026-02-02 000000.json", row: "save-2026-02-02 000000.json", mapID: "rovaniemi")
        let freeCoord = AppStoreSaveCandidate(id: "save-2026-02-03 000000.json", row: "save-2026-02-03 000000.json", mapID: nil)
        let fourthTaiwan = AppStoreSaveCandidate(id: "save-2026-02-04 000000.json", row: "save-2026-02-04 000000.json", mapID: "taiwan")

        // With default limit 3: blank & unreadable do not count, so rov1, rov2, freeCoord consume slots 1..3;
        // fourthTaiwan is #4 and skipped via exceededSaveScanLimit.
        let limited = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                saveCandidates: [fourthTaiwan, blankSave, unreadableSave, rov1, rov2, freeCoord]
            )
        )
        XCTAssertEqual(limited.outcome, .needsUserSelection)
        XCTAssertTrue(limited.skippedCandidates.contains { $0.candidateID == blankSave.id && $0.reason == .nonRealWorldSave })
        XCTAssertTrue(limited.skippedCandidates.contains { $0.candidateID == unreadableSave.id && $0.reason == .unreadableSave })
        XCTAssertTrue(limited.skippedCandidates.contains { $0.candidateID == freeCoord.id && $0.reason == .missingMapID })
        XCTAssertTrue(limited.skippedCandidates.contains { $0.candidateID == fourthTaiwan.id && $0.reason == .exceededSaveScanLimit })

        // With limit 4 (or without freeCoord): fourthTaiwan is found.
        let expanded = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(
                saveCandidates: [fourthTaiwan, blankSave, unreadableSave, rov1, rov2, freeCoord],
                maxRealWorldSavesToScan: 4
            )
        )
        XCTAssertEqual(expanded.outcome, .inferred(region: .taiwan, source: .earliestRealWorldSave))
        XCTAssertEqual(expanded.matchedSaveID, fourthTaiwan.id)
    }

    func testLayer4InferenceIsPermutationInvariant() {
        let saves = [
            AppStoreSaveCandidate(id: "save-2026-10-01 080000.json", row: "save-2026-10-01 080000.json", savedAtUnixSec: 5000, mapID: "rovaniemi"),
            AppStoreSaveCandidate(id: "save-2026-10-02 080000.json", row: "save-2026-10-02 080000.json", savedAtUnixSec: 9000, mapID: "fukuoka"),
            AppStoreSaveCandidate(id: "save-2026-10-03 080000.json", row: "save-2026-10-03 080000.json", savedAtUnixSec: 1000, mapID: "taiwan"),
            AppStoreSaveCandidate(id: "broken.json", row: "broken.json", savedAtUnixSec: 100, isRealWorld: true, isReadable: false, mapID: "hongKong"),
            AppStoreSaveCandidate(id: "blank.json", row: "blank.json", savedAtUnixSec: 50, isRealWorld: false, isReadable: true, mapID: "kansai"),
        ]

        let baseline = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(saveCandidates: saves)
        )
        XCTAssertEqual(baseline.outcome, .inferred(region: .kyushuYamaguchi, source: .earliestRealWorldSave))

        let permutations: [[AppStoreSaveCandidate]] = [
            saves.reversed(),
            [saves[2], saves[4], saves[0], saves[3], saves[1]],
            [saves[4], saves[3], saves[2], saves[1], saves[0]],
            [saves[1], saves[0], saves[4], saves[2], saves[3]],
        ]
        for permutation in permutations {
            let result = StarterEngine.inferStarterRegion(
                from: AppStoreStarterInferenceInput(saveCandidates: permutation)
            )
            XCTAssertEqual(result, baseline)
        }
    }

    func testSaveCandidateBridgesFromSaveLibraryEntry() throws {
        let summaryData = Data("""
        {"seconds":120,"balance":50000,"stations":3,"lines":1,"trains":1,"realWorld":true,"newTaiwanDollars":true}
        """.utf8)
        let realWorldSummary = try JSONDecoder().decode(SaveSummary.self, from: summaryData)

        let manualEntry = SaveLibrary.Entry(
            id: "save-2026-11-05 142000.json",
            kind: .manual,
            savedAt: Date(timeIntervalSince1970: 1_795_000_000),
            summary: realWorldSummary,
            problem: nil
        )
        let candidate = AppStoreSaveCandidate(entry: manualEntry, mapID: "kansai")
        XCTAssertEqual(candidate.id, "save-2026-11-05 142000.json")
        XCTAssertEqual(candidate.row, "save-2026-11-05 142000.json")
        XCTAssertEqual(candidate.savedAtUnixSec, 1_795_000_000)
        XCTAssertTrue(candidate.isRealWorld)
        XCTAssertTrue(candidate.isReadable)
        XCTAssertEqual(candidate.mapID, "kansai")

        let unreadableEntry = SaveLibrary.Entry(
            id: "save-2026-11-01 000000.json",
            kind: .manual,
            savedAt: nil,
            summary: nil,
            problem: .damaged
        )
        let unreadableCandidate = AppStoreSaveCandidate(entry: unreadableEntry, mapID: "taiwan")
        XCTAssertFalse(unreadableCandidate.isReadable)
        XCTAssertFalse(unreadableCandidate.isRealWorld)

        let result = StarterEngine.inferStarterRegion(
            from: AppStoreStarterInferenceInput(saveCandidates: [unreadableCandidate, candidate])
        )
        XCTAssertEqual(result.outcome, .inferred(region: .kansai, source: .earliestRealWorldSave))
        XCTAssertEqual(result.matchedSaveID, manualEntry.id)
    }

    func testCodableRoundTripOfPublicValueTypes() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let reconciliation = BuildGate.reconcileEntitlement(
            cached: AppStoreCachedUnlockState(paidOwnership: .purchased, legacyFreeAccessVerified: false),
            evidence: .revoked(cause: .refunded),
            firstLockedBuild: 176
        )
        let decodedRec = try decoder.decode(
            AppStoreEntitlementReconciliation.self,
            from: encoder.encode(reconciliation)
        )
        XCTAssertEqual(decodedRec, reconciliation)

        let input = AppStoreStarterInferenceInput(
            launcherPreferencesFreeMapID: "rovaniemi",
            keychainFreeMapID: "hongKong",
            airRoutesOpenedMapIDs: ["fukuoka"],
            saveCandidates: [
                AppStoreSaveCandidate(
                    id: "save-2026-11-01 080000.json",
                    row: "save-2026-11-01 080000.json",
                    savedAtUnixSec: 1_793_520_000,
                    mapID: "kansai"
                ),
            ],
            revokedRegions: [.taiwan]
        )
        let decodedInput = try decoder.decode(
            AppStoreStarterInferenceInput.self,
            from: encoder.encode(input)
        )
        XCTAssertEqual(decodedInput, input)

        let inference = StarterEngine.inferStarterRegion(from: input)
        let decodedInference = try decoder.decode(
            AppStoreStarterInferenceResult.self,
            from: encoder.encode(inference)
        )
        XCTAssertEqual(decodedInference, inference)
    }
}
