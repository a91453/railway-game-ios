import Foundation
@testable import GameCore
import GamePresentation
import XCTest

/// Decision 1654 (`D1`): presentation-layer "Real Train Appearance Picker"
/// pure-value engine, entitlement gating, revocation fallback, preference
/// persistence, and trademark compliance tests.
final class TrainAppearanceOverrideTests: XCTestCase {
    typealias Engine = TrainAppearanceOverrideEngine
    typealias Registry = TrainAppearanceOverrideRegistry

    // MARK: - Helpers

    private func target(
        line: Int,
        region: IAPRegion? = .taiwan,
        isCustom: Bool = true,
        isFreight: Bool = false,
        trainType: TrainType? = nil
    ) -> TrainAppearanceLineTarget {
        TrainAppearanceLineTarget(
            lineID: LineID(rawValue: line),
            region: region,
            isCustomLine: isCustom,
            isFreightLine: isFreight,
            trainType: trainType
        )
    }

    // MARK: - 1. Registry & Catalog Integrity

    func testRegistryBoundariesAndCatalogIntegrity() {
        XCTAssertEqual(Registry.decisionNumber, 1654)
        XCTAssertFalse(Registry.touchesGameCore)
        XCTAssertNil(Registry.saveFormatVersionImpacted)
        XCTAssertEqual(Registry.preferencesSchemaVersion, 1)
        XCTAssertEqual(Registry.storeProductKind, .allRegionsBundle)
        XCTAssertTrue(Registry.userDefaultsKey().hasPrefix(Registry.userDefaultsKeyPrefix))
        XCTAssertEqual(Registry.catalog.count, 46)

        for region in IAPRegion.allCases {
            XCTAssertFalse(Registry.options(in: region).isEmpty, "Missing options for \(region.rawValue)")
        }

        let issues = Engine.catalogIntegrityIssues()
        XCTAssertEqual(issues, [], "Catalog integrity issues: \(issues.joined(separator: "\n"))")
    }

    // MARK: - 2. Free Single-Region Gating

    func testFreeRegionAllowsSameRegionAcquiredRealLineOnCustomLine() {
        let entitlement = TrainAppearanceEntitlementContext.freeStarter(.taiwan)
        let customLine = target(line: 10, region: .taiwan, trainType: .c381)
        let acquired: Set<String> = ["trtc:BL"]

        let option = try! XCTUnwrap(Registry.option(id: "tw.metro.c341"))
        let verdict = Engine.evaluateOption(
            option,
            for: customLine,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(verdict, .allowedSameRegion)
        XCTAssertTrue(verdict.isAllowed)
        XCTAssertNil(verdict.upsellProductKind)

        let applied = Engine.applyOverride(
            appearanceID: option.id,
            to: customLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(applied.didApply)
        XCTAssertEqual(applied.verdict, .allowedSameRegion)
        XCTAssertEqual(applied.preferences[LineID(rawValue: 10)], "tw.metro.c341")

        let resolved = Engine.resolvedAppearance(
            for: customLine,
            preferences: applied.preferences,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(resolved.effectiveOption?.id, "tw.metro.c341")
        XCTAssertEqual(resolved.effectiveTrainSetKey, "metroC341")
        XCTAssertEqual(resolved.verdict, .allowedSameRegion)
        XCTAssertFalse(resolved.usesSystemDefault)
        XCTAssertFalse(resolved.didFallbackToSystemDefault)
        XCTAssertNil(resolved.fallbackReason)
    }

    func testFreeRegionUnlocksViaAlternateSameRegionRealLine() {
        let entitlement = TrainAppearanceEntitlementContext.freeStarter(.taiwan)
        let customLine = target(line: 11, region: .taiwan, trainType: .emu800)
        // Acquired alternate TRA line (`tra:宜蘭線`) unlocks `tw.commuter.emu800`.
        let acquired: Set<String> = ["tra:宜蘭線"]

        let applied = Engine.applyOverride(
            appearanceID: "tw.commuter.emu800",
            to: customLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(applied.didApply)
        XCTAssertEqual(applied.verdict, .allowedSameRegion)
        XCTAssertEqual(applied.appliedOption?.trainSetKey, "emu800")
    }

    func testFreeRegionRejectsUnacquiredSameRegionRealLine() {
        let entitlement = TrainAppearanceEntitlementContext.freeStarter(.taiwan)
        let customLine = target(line: 12, region: .taiwan, trainType: .c381)
        let acquired: Set<String> = ["trtc:BL"] // Does not include trtc:R or trtc:G.

        let applied = Engine.applyOverride(
            appearanceID: "tw.metro.c381",
            to: customLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(applied.didApply)
        XCTAssertEqual(applied.verdict, .lockedRequiresRealLineAcquisition)
        XCTAssertTrue(applied.verdict.isLocked)
        XCTAssertNil(applied.verdict.upsellProductKind)
        XCTAssertEqual(applied.preferences, .empty)
    }

    func testFreeRegionRejectsCrossRegionAppearanceEvenIfRealLineAcquired() {
        let entitlement = TrainAppearanceEntitlementContext.freeStarter(.taiwan)
        let customLine = target(line: 13, region: .taiwan, trainType: .a)
        let acquired: Set<String> = ["trtc:BL", "osakametro:M", "hkmtr:AEL"]

        let kansaiResult = Engine.applyOverride(
            appearanceID: "kansai.subway.series30000",
            to: customLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(kansaiResult.didApply)
        XCTAssertEqual(kansaiResult.verdict, .lockedRequiresAllRegionsBundle)
        XCTAssertEqual(kansaiResult.verdict.upsellProductKind, .allRegionsBundle)
        XCTAssertEqual(kansaiResult.preferences, .empty)

        let hkResult = Engine.applyOverride(
            appearanceID: "hk.airport.express8",
            to: customLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(hkResult.didApply)
        XCTAssertEqual(hkResult.verdict, .lockedRequiresAllRegionsBundle)
        XCTAssertEqual(hkResult.preferences, .empty)
    }

    func testUnselectedFirstLaunchCannotApplyRegionalOverrides() {
        let entitlement = TrainAppearanceEntitlementContext.unselectedFirstLaunch
        let customLine = target(line: 14, region: .taiwan, trainType: .c381)
        let applied = Engine.applyOverride(
            appearanceID: "tw.metro.c341",
            to: customLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: ["trtc:BL"]
        )
        XCTAssertFalse(applied.didApply)
        XCTAssertEqual(applied.verdict, .lockedRequiresAllRegionsBundle)
    }

    // MARK: - 3. All-Regions Bundle Cross-Region Mixing

    func testAllRegionsBundleAllowsCrossRegionMixOfAcquiredLines() {
        let entitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(starterRegion: .taiwan)
        let taiwanMetroLine = target(line: 20, region: .taiwan, trainType: .a)
        let taiwanHSRLine = target(line: 21, region: .taiwan, trainType: .highSpeed)
        let rovaniemiLine = target(line: 22, region: nil, trainType: .a)
        let acquired: Set<String> = ["osakametro:M", "kyushushinkansen:KS", "hkmtr:AEL"]

        let mix1 = Engine.applyOverride(
            appearanceID: "kansai.subway.series30000",
            to: taiwanMetroLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(mix1.didApply)
        XCTAssertEqual(mix1.verdict, .allowedCrossRegionMix)
        XCTAssertEqual(mix1.appliedOption?.trainSetKey, "osakaMetro30000")

        let mix2 = Engine.applyOverride(
            appearanceID: "kyushu.hsr.n700_8",
            to: taiwanHSRLine,
            in: mix1.preferences,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(mix2.didApply)
        XCTAssertEqual(mix2.verdict, .allowedCrossRegionMix)
        XCTAssertEqual(mix2.appliedOption?.trainSetKey, "kyushuN700")

        // Rovaniemi / sandbox (region == nil) also allows cross-region mix when bundle active.
        let mix3 = Engine.applyOverride(
            appearanceID: "hk.airport.express8",
            to: rovaniemiLine,
            in: mix2.preferences,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(mix3.didApply)
        XCTAssertEqual(mix3.verdict, .allowedCrossRegionMix)
        XCTAssertEqual(mix3.preferences.count, 3)
    }

    func testAllRegionsBundleStillRejectsUnacquiredRealLines() {
        let entitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(starterRegion: .taiwan)
        let customLine = target(line: 23, region: .taiwan, trainType: .a)
        let acquired: Set<String> = ["trtc:BL"] // Does NOT include hankyu:HK.

        let result = Engine.applyOverride(
            appearanceID: "kansai.interurban.series2300",
            to: customLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(result.didApply)
        XCTAssertEqual(result.verdict, .lockedRequiresRealLineAcquisition)
        XCTAssertNil(result.verdict.upsellProductKind)
    }

    // MARK: - 4. Train-Class, Freight & Non-Custom Line Compatibility

    func testCompatibilityRulesBlockMismatchedClassesFreightAndAcquiredRealLines() {
        let entitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(starterRegion: .taiwan)
        let acquired: Set<String> = [
            "thsr_sched:THSR",
            "trtc:BL",
            "kitakyushumonorail:KM",
            "afr:AFR_ALISHAN",
        ]

        // HSR appearance rejected on metro line (never prompts for IAP).
        let hsrOnMetro = Engine.applyOverride(
            appearanceID: "tw.hsr.700t",
            to: target(line: 30, region: .taiwan, trainType: .a),
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(hsrOnMetro.verdict, .lockedIncompatibleLineOrTrainType)
        XCTAssertNil(hsrOnMetro.verdict.upsellProductKind)

        // Monorail appearance allowed ONLY on TrainType.monorail, not maglev/skyRail/metro.
        let monorailOnMaglev = Engine.applyOverride(
            appearanceID: "kyushu.monorail.straddle4",
            to: target(line: 31, region: .kyushuYamaguchi, trainType: .maglev),
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(monorailOnMaglev.verdict, .lockedIncompatibleLineOrTrainType)

        let monorailOnMonorail = Engine.applyOverride(
            appearanceID: "kyushu.monorail.straddle4",
            to: target(line: 31, region: .kyushuYamaguchi, trainType: .monorail),
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(monorailOnMonorail.didApply)
        XCTAssertEqual(monorailOnMonorail.verdict, .allowedSameRegion)

        // Narrow-gauge mountain appearance allowed ONLY on TrainType.alishan.
        let mountainOnEMU800 = Engine.applyOverride(
            appearanceID: "tw.mountain.narrow762",
            to: target(line: 32, region: .taiwan, trainType: .emu800),
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(mountainOnEMU800.verdict, .lockedIncompatibleLineOrTrainType)

        let mountainOnAlishan = Engine.applyOverride(
            appearanceID: "tw.mountain.narrow762",
            to: target(line: 32, region: .taiwan, trainType: .alishan),
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(mountainOnAlishan.didApply)

        // Freight lines and acquired real lines cannot receive custom-line overrides.
        let onFreight = Engine.applyOverride(
            appearanceID: "tw.metro.c341",
            to: target(line: 33, region: .taiwan, isCustom: true, isFreight: true, trainType: .a),
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(onFreight.verdict, .lockedIncompatibleLineOrTrainType)

        let onAcquiredRealLine = Engine.applyOverride(
            appearanceID: "tw.metro.c341",
            to: target(line: 34, region: .taiwan, isCustom: false, isFreight: false, trainType: .a),
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(onAcquiredRealLine.verdict, .lockedIncompatibleLineOrTrainType)
    }

    // MARK: - 5. Revocation, Family Sharing Exit & Safe Fallback

    func testIAPBundleRevocationRevertsCrossRegionOverridesAndPreservesSameRegion() {
        // Step 1: Claim Taiwan starter + buy allRegionsBundle via Decision 1522/1649 engine.
        let claimed = AppStoreIAPEntitlementEngine.claimStarter(.taiwan, ledger: IAPLedger())
        var activeLedger = claimed.ledger
        activeLedger.events.append(
            IAPTransactionEvent(id: 9001, at: 1000, .bundle, .verifiedActive)
        )
        let activeContext = TrainAppearanceEntitlementContext(
            snapshot: AppStoreIAPEntitlementEngine.snapshot(of: activeLedger)
        )
        XCTAssertTrue(activeContext.allRegionsBundleActive)

        let acquired: Set<String> = ["trtc:BL", "osakametro:M", "hkmtr:AEL"]
        let line1 = target(line: 1, region: .taiwan, trainType: .c381)
        let line2 = target(line: 2, region: .taiwan, trainType: .a)
        let line3 = target(line: 3, region: .taiwan, trainType: .a)
        let targets: [LineID: TrainAppearanceLineTarget] = [
            line1.lineID: line1,
            line2.lineID: line2,
            line3.lineID: line3,
        ]

        var prefs = TrainAppearancePreferenceSnapshot.empty
        prefs = Engine.applyOverride(
            appearanceID: "tw.metro.c341",
            to: line1, in: prefs, entitlement: activeContext, acquiredRealLineIDs: acquired
        ).preferences
        prefs = Engine.applyOverride(
            appearanceID: "kansai.subway.series30000",
            to: line2, in: prefs, entitlement: activeContext, acquiredRealLineIDs: acquired
        ).preferences
        prefs = Engine.applyOverride(
            appearanceID: "hk.airport.express8",
            to: line3, in: prefs, entitlement: activeContext, acquiredRealLineIDs: acquired
        ).preferences
        XCTAssertEqual(prefs.count, 3)

        // Step 2: Refund allRegionsBundle -> downgraded back to Taiwan starter only.
        var revokedLedger = activeLedger
        revokedLedger.events.append(
            IAPTransactionEvent(id: 9001, at: 1000, .bundle, .revokedRefunded)
        )
        let revokedContext = TrainAppearanceEntitlementContext(
            snapshot: AppStoreIAPEntitlementEngine.snapshot(of: revokedLedger)
        )
        XCTAssertFalse(revokedContext.allRegionsBundleActive)
        XCTAssertEqual(revokedContext.entitledRegions, [.taiwan])
        XCTAssertTrue(revokedContext.hasRevocation)

        // Resolution checks: Line 1 stays active; Lines 2 & 3 safely fall back to system default.
        let r1 = Engine.resolvedAppearance(
            for: line1, preferences: prefs, entitlement: revokedContext, acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(r1.effectiveOption?.id, "tw.metro.c341")
        XCTAssertEqual(r1.verdict, .allowedSameRegion)
        XCTAssertFalse(r1.didFallbackToSystemDefault)

        let r2 = Engine.resolvedAppearance(
            for: line2, preferences: prefs, entitlement: revokedContext, acquiredRealLineIDs: acquired
        )
        XCTAssertNil(r2.effectiveOption)
        XCTAssertNil(r2.effectiveTrainSetKey)
        XCTAssertTrue(r2.usesSystemDefault)
        XCTAssertTrue(r2.didFallbackToSystemDefault)
        XCTAssertEqual(r2.verdict, .fallbackToSystemDefaultAfterRevocation)
        XCTAssertEqual(r2.fallbackReason, .entitlementRevokedOrDowngraded)

        // Sanitization (per-line targets overload): preserves Line 1, strips Lines 2 & 3.
        let sanitized = Engine.sanitizedPreferences(
            prefs,
            targets: targets,
            entitlement: revokedContext,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(sanitized.didModifyPreferences)
        XCTAssertEqual(sanitized.preservedLineIDs, [LineID(rawValue: 1)])
        XCTAssertEqual(sanitized.preferences.overridesByLineID, [LineID(rawValue: 1): "tw.metro.c341"])
        XCTAssertEqual(sanitized.revertedEntries.count, 2)
        XCTAssertTrue(sanitized.revertedEntries.allSatisfy { $0.reason == .entitlementRevokedOrDowngraded })

        // Region-only sanitization overload also preserves Line 1 and reverts Lines 2 & 3.
        let regionSanitized = Engine.sanitizedPreferences(
            prefs,
            currentRegion: .taiwan,
            entitlement: revokedContext,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(regionSanitized.preferences, sanitized.preferences)
        XCTAssertEqual(regionSanitized.preservedLineIDs, [LineID(rawValue: 1)])
    }

    func testFamilySharingExitRevertsCrossRegionOverridesWhileKeepingStarter() {
        // Bridge directly from Decision 1569/1649 Family Revocation Engine.
        let starterGrant = StoreKitFamilyRevocationGrant(
            transactionID: "pick-tw",
            accountToken: "acct-member",
            origin: .freeStarterPick,
            scope: .region(.taiwan),
            purchasedAtSec: 100,
            verifiedAtSec: 100,
            deviceID: "iphone-1"
        )
        let familyGrant = StoreKitFamilyRevocationGrant(
            transactionID: "fam-all",
            accountToken: "acct-member",
            origin: .familyShared,
            scope: .allRegions,
            purchasedAtSec: 200,
            verifiedAtSec: 200
        )
        let activeLedger = StoreKitFamilyRevocationLedger(
            accountToken: "acct-member",
            effectiveNowSec: 1000,
            grants: [starterGrant, familyGrant],
            revocations: []
        )
        let activeSnap = AppStoreStoreKitFamilyRevocationEngine.snapshot(of: activeLedger)
        let activeEntitlement = TrainAppearanceEntitlementContext(familyRevocationSnapshot: activeSnap)
        XCTAssertTrue(activeEntitlement.allRegionsBundleActive)

        let acquired: Set<String> = ["trtc:BL", "hankyu:HK"]
        let twLine = target(line: 40, region: .taiwan, trainType: .a)
        let mixLine = target(line: 41, region: .taiwan, trainType: .a)

        var prefs = TrainAppearancePreferenceSnapshot.empty
        prefs = Engine.applyOverride(
            appearanceID: "tw.metro.c341", to: twLine, in: prefs,
            entitlement: activeEntitlement, acquiredRealLineIDs: acquired
        ).preferences
        prefs = Engine.applyOverride(
            appearanceID: "kansai.interurban.series2300", to: mixLine, in: prefs,
            entitlement: activeEntitlement, acquiredRealLineIDs: acquired
        ).preferences
        XCTAssertEqual(prefs.count, 2)

        // Member exits Family Sharing -> reverts cross-region Hankyu override, keeps Taiwan C341.
        let exitRevocation = StoreKitFamilyRevocationRevocation(
            transactionID: "fam-all",
            revokedAtSec: 2000,
            reason: .familySharingExited
        )
        let exitedLedger = StoreKitFamilyRevocationLedger(
            accountToken: "acct-member",
            effectiveNowSec: 2500,
            grants: [starterGrant, familyGrant],
            revocations: [exitRevocation]
        )
        let exitedSnap = AppStoreStoreKitFamilyRevocationEngine.snapshot(of: exitedLedger)
        let exitedEntitlement = TrainAppearanceEntitlementContext(familyRevocationSnapshot: exitedSnap)
        XCTAssertFalse(exitedEntitlement.allRegionsBundleActive)
        XCTAssertEqual(exitedEntitlement.entitledRegions, [.taiwan])
        XCTAssertTrue(exitedEntitlement.hasRevocation)

        let sanitized = Engine.sanitizedPreferences(
            prefs,
            targets: [twLine.lineID: twLine, mixLine.lineID: mixLine],
            entitlement: exitedEntitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(sanitized.preservedLineIDs, [LineID(rawValue: 40)])
        XCTAssertEqual(sanitized.revertedEntries.map(\.lineID), [LineID(rawValue: 41)])
        XCTAssertEqual(sanitized.revertedEntries.first?.reason, .entitlementRevokedOrDowngraded)
    }

    func testFreeRegionSwitchRetiredIDUnacquiredAndIncompatibleSafeFallback() {
        let acquired: Set<String> = ["hkmtr:AEL", "trtc:BL"]
        let hkLine = target(line: 50, region: .hongKong, trainType: .a)
        let twOverrideOnHKLine = target(line: 51, region: .hongKong, trainType: .a)
        let retiredLine = target(line: 52, region: .hongKong, trainType: .a)
        let unacquiredLine = target(line: 53, region: .hongKong, trainType: .a)
        let changedTypeLine = target(line: 54, region: .hongKong, trainType: .highSpeed)

        // Switched free starter from Taiwan -> Hong Kong.
        let hkStarter = TrainAppearanceEntitlementContext.freeStarter(.hongKong)
        let rawPrefs = TrainAppearancePreferenceSnapshot(overridesByLineKey: [
            "50": "hk.airport.express8",        // valid same-region acquired -> keep
            "51": "tw.metro.c341",              // Taiwan override now cross-region -> fallback
            "52": "retired.legacy.train.v0",    // removed/retired ID -> fallback
            "53": "hk.metro.urban8",            // not acquired (hkmtr:TWL missing) -> fallback
            "54": "hk.airport.express8",        // line switched to HSR -> incompatible fallback
            "99": "hk.airport.express8",        // deleted line -> lineNotFound
            "bad-key": "hk.airport.express8",   // malformed line key -> invalidLineKey
        ])

        let targets: [LineID: TrainAppearanceLineTarget] = [
            hkLine.lineID: hkLine,
            twOverrideOnHKLine.lineID: twOverrideOnHKLine,
            retiredLine.lineID: retiredLine,
            unacquiredLine.lineID: unacquiredLine,
            changedTypeLine.lineID: changedTypeLine,
        ]

        let sanitized = Engine.sanitizedPreferences(
            rawPrefs,
            targets: targets,
            entitlement: hkStarter,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(sanitized.preservedLineIDs, [LineID(rawValue: 50)])
        XCTAssertEqual(sanitized.preferences.overridesByLineID, [LineID(rawValue: 50): "hk.airport.express8"])

        let reasonsByKey = Dictionary(
            uniqueKeysWithValues: sanitized.revertedEntries.map { ($0.lineKey, $0.reason) }
        )
        XCTAssertEqual(reasonsByKey["51"], .crossRegionRequiresAllRegionsBundle)
        XCTAssertEqual(reasonsByKey["52"], .unknownOrRetiredAppearanceID)
        XCTAssertEqual(reasonsByKey["53"], .sourceRealLineNotAcquired)
        XCTAssertEqual(reasonsByKey["54"], .incompatibleLineOrTrainType)
        XCTAssertEqual(reasonsByKey["99"], .lineNotFound)
        XCTAssertEqual(reasonsByKey["bad-key"], .invalidLineKey)

        // Applying an unknown/retired ID directly never mutates preferences.
        let unknownApply = Engine.applyOverride(
            appearanceID: "does.not.exist",
            to: hkLine,
            in: sanitized.preferences,
            entitlement: hkStarter,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(unknownApply.didApply)
        XCTAssertEqual(unknownApply.verdict, .fallbackToSystemDefaultAfterRevocation)
        XCTAssertEqual(unknownApply.preferences, sanitized.preferences)
    }

    // MARK: - 6. Menu Snapshot Query API

    func testMenuSnapshotOrderingAvailabilityAndUpsellSignal() {
        let customLine = target(line: 60, region: .taiwan, trainType: .a)
        let acquired: Set<String> = ["trtc:BL", "osakametro:M"]

        // Free tier: Taiwan C341 available, other Taiwan metro locked for acquisition,
        // cross-region compatible options locked for allRegionsBundle -> shows upsell.
        let freeEntitlement = TrainAppearanceEntitlementContext.freeStarter(.taiwan)
        var prefs = TrainAppearancePreferenceSnapshot.empty
        prefs[LineID(rawValue: 60)] = "tw.metro.c341"

        let freeMenu = Engine.menuSnapshot(
            for: customLine,
            preferences: prefs,
            entitlement: freeEntitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(freeMenu.availableOptions.map(\.id), ["tw.metro.c341"])
        XCTAssertTrue(freeMenu.availableOptions.first?.isSelected == true)
        XCTAssertTrue(freeMenu.showsAllRegionsUpsell)
        XCTAssertEqual(freeMenu.storeUpsellProductTitle, Registry.storeProductTitle)

        // Same-region entries come first in `allOptions`.
        let firstTaiwanCount = Registry.options(in: .taiwan).count
        XCTAssertTrue(freeMenu.allOptions.prefix(firstTaiwanCount).allSatisfy { $0.option.region == .taiwan })

        // Bundle active: both Taiwan C341 (same-region) and Kansai 30000 (cross-region) available;
        // upsell banner no longer shown.
        let bundleEntitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(starterRegion: .taiwan)
        let bundleMenu = Engine.menuSnapshot(
            for: customLine,
            preferences: prefs,
            entitlement: bundleEntitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(bundleMenu.availableOptions.map(\.id), ["tw.metro.c341", "kansai.subway.series30000"])
        XCTAssertEqual(bundleMenu.availableOptions.map(\.verdict), [.allowedSameRegion, .allowedCrossRegionMix])
        XCTAssertFalse(bundleMenu.showsAllRegionsUpsell)
        XCTAssertEqual(
            Engine.availableOptions(
                for: customLine,
                entitlement: bundleEntitlement,
                acquiredRealLineIDs: acquired
            ).map(\.id),
            ["tw.metro.c341", "kansai.subway.series30000"]
        )
        XCTAssertEqual(
            Engine.lockedOptions(
                for: customLine,
                entitlement: bundleEntitlement,
                acquiredRealLineIDs: acquired
            ).count,
            Registry.catalog.count - 2
        )
    }

    // MARK: - 7. Preference Codec, Corrupt JSON Recovery & Store Implementations

    func testPreferenceCodecRoundTripCorruptJSONAndUnsupportedSchemaFallback() throws {
        var snapshot = TrainAppearancePreferenceSnapshot.empty
        snapshot.setOverride("tw.metro.c341", for: LineID(rawValue: 7))
        snapshot.setOverride("kansai.subway.series30000", for: LineID(rawValue: 12))

        let encoded = try TrainAppearancePreferenceCodec.encode(snapshot)
        let decoded = TrainAppearancePreferenceCodec.decode(encoded)
        XCTAssertEqual(decoded.status, .loaded)
        XCTAssertFalse(decoded.didRecoverWithFallback)
        XCTAssertEqual(decoded.snapshot, snapshot)

        // Clear one override & verify round-trip.
        let clearedOne = Engine.clearOverride(for: LineID(rawValue: 7), in: decoded.snapshot)
        XCTAssertNil(clearedOne[LineID(rawValue: 7)])
        XCTAssertEqual(clearedOne[LineID(rawValue: 12)], "kansai.subway.series30000")

        // Empty payload -> .empty.
        let emptyResult = TrainAppearancePreferenceCodec.decode(Data())
        XCTAssertEqual(emptyResult.status, .empty)
        XCTAssertEqual(emptyResult.snapshot, .empty)
        XCTAssertFalse(emptyResult.didRecoverWithFallback)

        // Corrupt JSON bytes -> safe fallback to .empty.
        let corrupt = TrainAppearancePreferenceCodec.decode(Data("{not valid json!!!".utf8))
        XCTAssertEqual(corrupt.status, .recoveredCorruptPayload)
        XCTAssertTrue(corrupt.didRecoverWithFallback)
        XCTAssertEqual(corrupt.snapshot, .empty)

        // Unsupported future schema version -> safe fallback to .empty.
        let futureJSON = Data(#"{"schemaVersion":99,"overridesByLineKey":{"1":"tw.metro.c341"}}"#.utf8)
        let futureResult = TrainAppearancePreferenceCodec.decode(futureJSON)
        XCTAssertEqual(futureResult.status, .recoveredUnsupportedSchemaVersion(99))
        XCTAssertTrue(futureResult.didRecoverWithFallback)
        XCTAssertEqual(futureResult.snapshot, .empty)

        // Valid v1 JSON containing non-integer key or blank value drops malformed entries cleanly.
        let mixedJSON = Data(
            #"{"schemaVersion":1,"overridesByLineKey":{"4":"tw.metro.c341","abc":"tw.metro.c381","5":"   "}}"#.utf8
        )
        let mixedResult = TrainAppearancePreferenceCodec.decode(mixedJSON)
        XCTAssertEqual(mixedResult.status, .loaded)
        XCTAssertEqual(mixedResult.snapshot.overridesByLineID, [LineID(rawValue: 4): "tw.metro.c341"])
    }

    func testInMemoryAndUserDefaultsPreferenceStoresRoundTripClearAndCorruptRecovery() {
        // In-memory store (side-effect-free).
        let memoryStore = InMemoryTrainAppearancePreferenceStore()
        XCTAssertEqual(memoryStore.load().status, .empty)

        let snapshot = TrainAppearancePreferenceSnapshot(overrides: [
            LineID(rawValue: 3): "tw.metro.c341",
            LineID(rawValue: 8): "hk.airport.express8",
        ])
        memoryStore.save(snapshot)
        let loadedMemory = memoryStore.load()
        XCTAssertEqual(loadedMemory.status, .loaded)
        XCTAssertEqual(loadedMemory.snapshot, snapshot)

        // Inject corrupt bytes directly into in-memory store.
        memoryStore.setRawPayload(Data("<<<corrupt>>>".utf8))
        let corruptMemory = memoryStore.load()
        XCTAssertEqual(corruptMemory.status, .recoveredCorruptPayload)
        XCTAssertEqual(corruptMemory.snapshot, .empty)

        // Saving empty snapshot clears payload.
        memoryStore.save(.empty)
        XCTAssertNil(memoryStore.rawPayload())
        XCTAssertEqual(memoryStore.load().status, .empty)

        // Isolated UserDefaults suite store.
        let suiteName = "TrainAppearanceOverrideTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let udStore = UserDefaultsTrainAppearancePreferenceStore(defaults: defaults)
        XCTAssertEqual(udStore.load(for: "save-alpha").status, .empty)

        udStore.save(snapshot, for: "save-alpha")
        let loadedUD = udStore.load(for: "save-alpha")
        XCTAssertEqual(loadedUD.status, .loaded)
        XCTAssertEqual(loadedUD.snapshot, snapshot)

        // Non-Data value written at the versioned key safely recovers without crash.
        defaults.set("wrong-type-string", forKey: udStore.defaultsKey(for: "save-alpha"))
        let wrongTypeUD = udStore.load(for: "save-alpha")
        XCTAssertEqual(wrongTypeUD.status, .recoveredCorruptPayload)
        XCTAssertEqual(wrongTypeUD.snapshot, .empty)

        udStore.clear(for: "save-alpha")
        XCTAssertEqual(udStore.load(for: "save-alpha").status, .empty)
    }

    // MARK: - 8. Trademark Compliance Guardrails (3A + 5A, Decision 1110 §7)

    func testAllProductNamesPromptsDisplayKeysAndCatalogLabelsContainNoForbiddenTrademarks() {
        let languages = DisplayLanguage.allCases

        func assertClean(_ text: String, context: String) {
            let hits = Engine.trademarkViolations(in: text)
            XCTAssertTrue(hits.isEmpty, "Forbidden trademark(s) [\(hits.joined(separator: ", "))] in \(context): '\(text)'")
        }

        for language in languages {
            assertClean(Registry.storeProductTitle.text(in: language), context: "storeProductTitle.\(language)")
            assertClean(Registry.defaultAppearanceTitle.text(in: language), context: "defaultAppearanceTitle.\(language)")
            assertClean(Registry.pickerSectionTitle.text(in: language), context: "pickerSectionTitle.\(language)")

            for verdict in TrainAppearanceGateVerdict.allCases {
                assertClean(verdict.message(in: language), context: "verdict.\(verdict.rawValue).\(language)")
            }
            for propulsion in TrainAppearancePropulsion.allCases {
                assertClean(propulsion.label(in: language), context: "propulsion.\(propulsion.rawValue).\(language)")
            }
        }

        for option in Registry.catalog {
            assertClean(option.id, context: "\(option.id).id")
            assertClean(option.displayKey, context: "\(option.id).displayKey")
            for language in languages {
                assertClean(option.displayName(in: language), context: "\(option.id).title.\(language)")
                assertClean(option.formationSummary(in: language), context: "\(option.id).formation.\(language)")
            }
        }
    }

    func testTrademarkGuardrailCatchesCommercialOperatorPackNamesWithoutFalsePositives() {
        let forbiddenSamples: [String] = [
            "JR西日本列車包",
            "JR East Shinkansen Pack",
            "TRA Commuter Train Pack",
            "台鐵限定外觀包",
            "台灣高鐵 700T 付費包",
            "THSR 700T Bundle",
            "MTR Airport Express Pack",
            "港鐵全車系禮包",
            "Disneyland Resort Train Pack",
            "迪士尼列車包",
            "阪急 2300 系列車包",
            "Hanshin Commuter Pack",
            "近鐵火之鳥特典",
            "Osaka Metro 30000 Pack",
            "北捷 C381 專屬外觀",
        ]
        for sample in forbiddenSamples {
            XCTAssertFalse(
                Engine.trademarkViolations(in: sample).isEmpty,
                "Expected trademark guardrail to reject '\(sample)'"
            )
        }

        let safeSamples: [String] = [
            "Unlock All Maps",
            "全地圖解鎖",
            "Train Appearance",
            "Low-Floor Articulated Street Tram",
            "700T High-Speed Set",
            "Series 2300 Maroon Interurban Express",
            "Bay Resort Shuttle 4-Car Set",
        ]
        for sample in safeSamples {
            XCTAssertEqual(
                Engine.trademarkViolations(in: sample),
                [],
                "Unexpected false positive on safe string '\(sample)'"
            )
        }
    }

    // MARK: - 9. Read-Only GameWorld Bridge

    func testGameWorldReadOnlyBridgeResolvesCustomLineAndProtectsAcquiredLine() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 10_000_000, speed: .normal)
        let track = TestLine(tiles: 7, row: 1)
        try track.build(in: &world)
        let alpha = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        let beta = try track.buildStation(named: "Beta", beside: 3, at: 0, in: &world)

        let boughtLine = try world.createLine(named: "Neiwan", stops: [alpha, beta])
        world.acquisitions.append(
            LineAcquisition(realLine: "tra:NEIWAN", line: boughtLine.id, day: 0, value: .zero)
        )

        let customLine = try world.createLine(named: "Custom Branch", stops: [alpha, beta])
        let customTrain = try world.purchaseTrain(named: "T1").id
        try world.assignTrain(customTrain, to: customLine.id)

        let worldBefore = world
        let acquired = Engine.acquiredRealLineIDs(in: world)
        XCTAssertEqual(acquired, ["tra:NEIWAN"])

        let targets = Engine.lineTargets(in: world, region: .taiwan)
        XCTAssertEqual(targets[boughtLine.id]?.isCustomLine, false)
        XCTAssertEqual(targets[customLine.id]?.isCustomLine, true)

        let freeTaiwan = TrainAppearanceEntitlementContext.freeStarter(.taiwan)
        let prefs = TrainAppearancePreferenceSnapshot(overrides: [
            customLine.id: "tw.branch.dr1000",
            boughtLine.id: "tw.branch.dr1000",
        ])

        XCTAssertEqual(
            Engine.resolvedTrainSetKey(
                for: customLine.id,
                in: world,
                region: .taiwan,
                preferences: prefs,
                entitlement: freeTaiwan
            ),
            "dieselRailcar"
        )
        XCTAssertNil(
            Engine.resolvedTrainSetKey(
                for: boughtLine.id,
                in: world,
                region: .taiwan,
                preferences: prefs,
                entitlement: freeTaiwan
            )
        )
        // Confirm zero mutation to GameCore world or save version.
        XCTAssertEqual(world, worldBefore)
        XCTAssertEqual(SavedGame.currentVersion, 130)
    }
}
