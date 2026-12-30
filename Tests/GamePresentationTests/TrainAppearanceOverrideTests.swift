import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1654 & Decision 1796 (`D1`): presentation-layer "Real Train
/// Appearance Picker" pure-value engine, StoreKit 2 coordinator bridge,
/// all-regions cross-region mixing, non-destructive revocation fallback,
/// read-only future schema protection, formation summaries, and trademark
/// compliance tests.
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

    @MainActor
    private func makeCoordinator(
        paywallEnabled: Bool = true,
        familySharing: Bool = false,
        firstLockedBuild: Int? = nil
    ) -> (coordinator: AppStoreIAPCoordinator, client: MockIAPStoreClient, keychain: InMemoryIAPKeychainStore, clock: ManualIAPClock) {
        let config = IAPStoreConfiguration(
            allRegionsProductID: "unlock_all_maps",
            familySharingEnabled: familySharing,
            firstLockedBuild: firstLockedBuild,
            entitlementCacheTTLSeconds: 3600,
            purchaseTimeoutSeconds: 60,
            isPaywallEnabled: paywallEnabled
        )
        let client = MockIAPStoreClient()
        let keychain = InMemoryIAPKeychainStore()
        let clock = ManualIAPClock(now: 100_000)
        let coordinator = AppStoreIAPCoordinator(
            configuration: config,
            client: client,
            keychain: keychain,
            clock: clock
        )
        return (coordinator, client, keychain, clock)
    }

    private func verifiedBundleTransaction(
        id: UInt64 = 5001,
        originalID: UInt64? = nil,
        purchaseDate: Int64 = 5000,
        revocationDate: Int64? = nil,
        ownership: AppStorePaidOwnershipKind = .purchased
    ) -> IAPStoreTransactionEvent {
        .verified(
            IAPVerifiedTransaction(
                productID: "unlock_all_maps",
                transactionID: id,
                originalID: originalID ?? id,
                purchaseDate: purchaseDate,
                revocationDate: revocationDate,
                isUpgraded: false,
                ownershipType: ownership
            )
        )
    }

    // MARK: - 1. Registry & Catalog Integrity

    func testRegistryBoundariesCatalogBreakdownAndProductNameAlignment() {
        XCTAssertEqual(Registry.decisionNumber, 1654)
        XCTAssertFalse(Registry.touchesGameCore)
        XCTAssertNil(Registry.saveFormatVersionImpacted)
        XCTAssertEqual(Registry.preferencesSchemaVersion, 1)
        XCTAssertEqual(Registry.storeProductKind, .allRegionsBundle)
        XCTAssertTrue(Registry.userDefaultsKey().hasPrefix(Registry.userDefaultsKeyPrefix))

        // Exact 56-entry catalog counts across the four launch regions: 17 / 7 / 17 / 15.
        XCTAssertEqual(Registry.catalog.count, 56)
        XCTAssertEqual(Registry.options(in: .taiwan).count, 17)
        XCTAssertEqual(Registry.options(in: .hongKong).count, 7)
        XCTAssertEqual(Registry.options(in: .kyushuYamaguchi).count, 17)
        XCTAssertEqual(Registry.options(in: .kansai).count, 15)

        // Product name aligns with MapUnlockCopy in all three languages (Japanese: 全地図解放).
        XCTAssertEqual(Registry.storeProductTitle.english, "Unlock All Maps")
        XCTAssertEqual(Registry.storeProductTitle.traditionalChinese, "全地圖解鎖")
        XCTAssertEqual(Registry.storeProductTitle.japanese, "全地図解放")
        for language in DisplayLanguage.allCases {
            XCTAssertEqual(
                Registry.storeProductTitle.text(in: language),
                MapUnlockCopy.productName(in: language),
                "Product title drift for \(language)"
            )
        }

        let issues = Engine.catalogIntegrityIssues()
        XCTAssertEqual(issues, [], "Catalog integrity issues: \(issues.joined(separator: "\n"))")
    }

    // MARK: - 2. Free Single-Region Gating

    func testFreeRegionAllowsSameRegionAcquiredRealLineOnCustomLine() throws {
        let entitlement = TrainAppearanceEntitlementContext.freeStarter(.taiwan)
        let customLine = target(line: 10, region: .taiwan, trainType: .c381)
        let acquired: Set<String> = ["trtc:BL"]

        let option = try XCTUnwrap(Registry.option(id: "tw.metro.c341"))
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

    func testFreeRegionRejectsCrossRegionAndSandboxOrRovaniemiOptions() {
        let entitlement = TrainAppearanceEntitlementContext.freeStarter(.taiwan)
        let taiwanLine = target(line: 13, region: .taiwan, trainType: .a)
        let sandboxOrRovaniemiLine = target(line: 14, region: nil, trainType: .a)
        let acquired: Set<String> = ["trtc:BL", "osakametro:M", "hkmtr:AEL"]

        let kansaiResult = Engine.applyOverride(
            appearanceID: "kansai.subway.series30000",
            to: taiwanLine,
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
            to: taiwanLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(hkResult.didApply)
        XCTAssertEqual(hkResult.verdict, .lockedRequiresAllRegionsBundle)
        XCTAssertEqual(hkResult.preferences, .empty)

        // Free tier on sandbox or Rovaniemi (`region == nil`) requires Unlock All Maps.
        let sandboxResult = Engine.applyOverride(
            appearanceID: "tw.metro.c341",
            to: sandboxOrRovaniemiLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(sandboxResult.didApply)
        XCTAssertEqual(sandboxResult.verdict, .lockedRequiresAllRegionsBundle)
        XCTAssertEqual(sandboxResult.verdict.upsellProductKind, .allRegionsBundle)
    }

    func testUnselectedFirstLaunchCannotApplyRegionalOverrides() {
        let entitlement = TrainAppearanceEntitlementContext.unselectedFirstLaunch
        let customLine = target(line: 15, region: .taiwan, trainType: .c381)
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

    // MARK: - 3. All-Regions Bundle Cross-Region Mixing (No Acquisition Required)

    func testAllRegionsBundleAllowsSameRegionCrossRegionSandboxAndRovaniemiWithoutAcquisition() {
        let entitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(starterRegion: .taiwan)
        let taiwanMetroLine = target(line: 20, region: .taiwan, trainType: .a)
        let taiwanHSRLine = target(line: 21, region: .taiwan, trainType: .highSpeed)
        let sandboxOrRovaniemiLine = target(line: 22, region: nil, trainType: .a)
        let taiwanSameRegionLine = target(line: 23, region: .taiwan, trainType: .a)
        // Zero acquired real lines in this world.
        let acquired: Set<String> = []

        // Cross-region Kansai subway on Taiwan map without acquiring any real line.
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

        // Cross-region Kyushu HSR on Taiwan HSR line without acquiring any real line.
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

        // Blank sandbox / Rovaniemi (`region == nil`) allows any compatible appearance.
        let mix3 = Engine.applyOverride(
            appearanceID: "hk.airport.express8",
            to: sandboxOrRovaniemiLine,
            in: mix2.preferences,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(mix3.didApply)
        XCTAssertEqual(mix3.verdict, .allowedCrossRegionMix)

        // Same-region option also unlocks without acquisition and reports `.allowedSameRegion`.
        let sameRegion = Engine.applyOverride(
            appearanceID: "tw.metro.c381",
            to: taiwanSameRegionLine,
            in: mix3.preferences,
            entitlement: entitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(sameRegion.didApply)
        XCTAssertEqual(sameRegion.verdict, .allowedSameRegion)
        XCTAssertEqual(sameRegion.preferences.count, 4)

        // Unacquired Hankyu 2300 is also allowed on Taiwan map when all-regions is active.
        let hankyu = Engine.applyOverride(
            appearanceID: "kansai.interurban.series2300",
            to: taiwanMetroLine,
            in: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: ["trtc:BL"]
        )
        XCTAssertTrue(hankyu.didApply)
        XCTAssertEqual(hankyu.verdict, .allowedCrossRegionMix)
        XCTAssertNil(hankyu.verdict.upsellProductKind)
    }

    // MARK: - 4. StoreKit 2 Coordinator Bridge (`IAPCoordinatorSnapshot`)

    @MainActor
    func testCoordinatorBridgePaywallDisabledLegacyFreeAccessAndLockedStarter() async {
        // 1. Paywall OFF (`isPaywallActive == false`) -> treated as all-regions unlocked.
        let off = makeCoordinator(paywallEnabled: false)
        await off.coordinator.start()
        let offSnap = off.coordinator.snapshot()
        XCTAssertFalse(offSnap.isPaywallActive)
        let offContext = TrainAppearanceEntitlementContext(coordinator: offSnap)
        XCTAssertTrue(offContext.allRegionsBundleActive)
        XCTAssertEqual(offContext.entitledRegions, IAPRegion.allCases)
        XCTAssertFalse(offContext.hasRevocation)

        let sandboxLine = target(line: 101, region: nil, trainType: .a)
        let offApply = Engine.applyOverride(
            appearanceID: "kansai.subway.series30000",
            to: sandboxLine,
            in: .empty,
            entitlement: offContext,
            acquiredRealLineIDs: []
        )
        XCTAssertTrue(offApply.didApply)
        XCTAssertEqual(offApply.verdict, .allowedCrossRegionMix)
        off.coordinator.stop()

        // 2. Legacy free access (`unlockOrigin == .legacyFreeAccess`) -> all-regions unlocked.
        let legacy = makeCoordinator(paywallEnabled: true, firstLockedBuild: 200)
        legacy.client.appTransactionResult = .verified(originalAppVersion: "150", environment: .production)
        await legacy.coordinator.start()
        let legacySnap = legacy.coordinator.snapshot()
        XCTAssertTrue(legacySnap.isPaywallActive)
        XCTAssertEqual(legacySnap.unlockOrigin, .legacyFreeAccess)
        let legacyContext = TrainAppearanceEntitlementContext(coordinator: legacySnap)
        XCTAssertTrue(legacyContext.allRegionsBundleActive)
        XCTAssertEqual(legacyContext.entitledRegions, IAPRegion.allCases)
        XCTAssertFalse(legacyContext.hasRevocation)
        legacy.coordinator.stop()

        // 3. Locked with Taiwan free starter -> only Taiwan entitled, bundle inactive.
        let locked = makeCoordinator(paywallEnabled: true)
        await locked.coordinator.start()
        let claimed = locked.coordinator.claimStarterRegion(.taiwan)
        if case .claimed(let region, _) = claimed {
            XCTAssertEqual(region, .taiwan)
        } else {
            XCTFail("Expected Taiwan starter claim to succeed, got \(claimed)")
        }
        let lockedSnap = locked.coordinator.snapshot()
        XCTAssertEqual(lockedSnap.unlockOrigin, .locked)
        let lockedContext = TrainAppearanceEntitlementContext(coordinator: lockedSnap)
        XCTAssertFalse(lockedContext.allRegionsBundleActive)
        XCTAssertEqual(lockedContext.entitledRegions, [.taiwan])
        XCTAssertEqual(lockedContext.starterRegion, .taiwan)
        XCTAssertFalse(lockedContext.hasRevocation)
        locked.coordinator.stop()

        // 4. Family-shared bundle (`unlockOrigin == .familyShared`) -> all-regions unlocked.
        let family = makeCoordinator(paywallEnabled: true, familySharing: true)
        family.client.entitlementsResult = .entitlements([
            verifiedBundleTransaction(id: 7001, ownership: .familyShared),
        ])
        await family.coordinator.start()
        let familySnap = family.coordinator.snapshot()
        XCTAssertEqual(familySnap.unlockOrigin, .familyShared)
        let familyContext = TrainAppearanceEntitlementContext(coordinator: familySnap)
        XCTAssertTrue(familyContext.allRegionsBundleActive)
        XCTAssertEqual(familyContext.entitledRegions, IAPRegion.allCases)
        XCTAssertFalse(familyContext.hasRevocation)
        family.coordinator.stop()
    }

    @MainActor
    func testCoordinatorNetworkFailureKeepsCachedEntitlementAndResolvedAppearance() async {
        let harness = makeCoordinator(paywallEnabled: true)
        harness.client.entitlementsResult = .entitlements([
            verifiedBundleTransaction(id: 8001, purchaseDate: 5000),
        ])
        await harness.coordinator.start()

        let activeContext = TrainAppearanceEntitlementContext(coordinator: harness.coordinator.snapshot())
        XCTAssertTrue(activeContext.allRegionsBundleActive)

        let taiwanLine = target(line: 110, region: .taiwan, trainType: .a)
        let applied = Engine.applyOverride(
            appearanceID: "kansai.subway.series30000",
            to: taiwanLine,
            in: .empty,
            entitlement: activeContext,
            acquiredRealLineIDs: []
        )
        XCTAssertTrue(applied.didApply)
        let before = Engine.resolvedAppearance(
            for: taiwanLine,
            preferences: applied.preferences,
            entitlement: activeContext,
            acquiredRealLineIDs: []
        )
        XCTAssertEqual(before.effectiveOption?.id, "kansai.subway.series30000")

        // Store becomes unreachable (network error): cached access stands untouched.
        harness.client.entitlementsResult = .networkError
        harness.clock.now += 7200
        let refreshResult = await harness.coordinator.refreshEntitlements()
        XCTAssertEqual(refreshResult, .keptCacheStoreUnreachable)

        let offlineContext = TrainAppearanceEntitlementContext(coordinator: harness.coordinator.snapshot())
        XCTAssertTrue(offlineContext.allRegionsBundleActive)
        let after = Engine.resolvedAppearance(
            for: taiwanLine,
            preferences: applied.preferences,
            entitlement: offlineContext,
            acquiredRealLineIDs: []
        )
        XCTAssertEqual(after, before)
        harness.coordinator.stop()
    }

    @MainActor
    func testCoordinatorRefundOnNonFreeExistingSaveRevertsDisplayWithoutMutatingBytesAndRestoresOnRepurchase() async throws {
        let harness = makeCoordinator(paywallEnabled: true)
        await harness.coordinator.start()
        _ = harness.coordinator.claimStarterRegion(.taiwan)

        // Purchase Unlock All Maps.
        harness.client.purchaseResult = verifiedBundleTransaction(id: 9101, purchaseDate: 10_000)
        let bought = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(bought, .purchased)

        let boughtSnap = harness.coordinator.snapshot()
        let boughtContext = TrainAppearanceEntitlementContext(coordinator: boughtSnap)
        XCTAssertTrue(boughtContext.allRegionsBundleActive)

        // Configure a Kansai custom line override inside a Kansai save.
        let kansaiLine = target(line: 120, region: .kansai, trainType: .a)
        let applied = Engine.applyOverride(
            appearanceID: "kansai.subway.series30000",
            to: kansaiLine,
            in: .empty,
            entitlement: boughtContext,
            acquiredRealLineIDs: ["osakametro:M"]
        )
        XCTAssertTrue(applied.didApply)
        let originalBytes = try TrainAppearancePreferenceCodec.encode(applied.preferences)

        // Refund the bundle: Kansai existing save stays openable (4A) but `canStartNewGame == false`.
        await harness.coordinator.handleTransactionUpdate(
            verifiedBundleTransaction(id: 9101, purchaseDate: 10_000, revocationDate: 20_000)
        )
        let revokedSnap = harness.coordinator.snapshot()
        let kansaiAccess = try XCTUnwrap(revokedSnap.access(for: .kansai))
        XCTAssertFalse(kansaiAccess.canStartNewGame)
        XCTAssertTrue(kansaiAccess.canOpenExistingSave)
        XCTAssertEqual(kansaiAccess.origin, .revokedExistingSavesOnly)

        // Coordinator bridge excludes `.kansai` because `canStartNewGame == false`.
        let revokedContext = TrainAppearanceEntitlementContext(coordinator: revokedSnap)
        XCTAssertFalse(revokedContext.allRegionsBundleActive)
        XCTAssertEqual(revokedContext.entitledRegions, [.taiwan])
        XCTAssertTrue(revokedContext.hasRevocation)

        // Display falls back to system default even though `osakametro:M` is acquired in the save.
        let revokedResolution = Engine.resolvedAppearance(
            for: kansaiLine,
            preferences: applied.preferences,
            entitlement: revokedContext,
            acquiredRealLineIDs: ["osakametro:M"]
        )
        XCTAssertNil(revokedResolution.effectiveOption)
        XCTAssertNil(revokedResolution.effectiveTrainSetKey)
        XCTAssertTrue(revokedResolution.usesSystemDefault)
        XCTAssertEqual(revokedResolution.verdict, .fallbackToSystemDefaultAfterRevocation)
        XCTAssertEqual(revokedResolution.fallbackReason, .entitlementRevokedOrDowngraded)

        // Preferences and encoded bytes remain completely untouched after revocation.
        let audited = Engine.sanitizedPreferences(
            applied.preferences,
            targets: [kansaiLine.lineID: kansaiLine],
            entitlement: revokedContext,
            acquiredRealLineIDs: ["osakametro:M"]
        )
        XCTAssertFalse(audited.didModifyPreferences)
        XCTAssertEqual(try TrainAppearancePreferenceCodec.encode(audited.preferences), originalBytes)

        // Repurchase Unlock All Maps -> original override recovers verbatim from untouched preferences.
        harness.client.purchaseResult = verifiedBundleTransaction(id: 9102, purchaseDate: 30_000)
        let repurchased = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(repurchased, .purchased)
        let restoredContext = TrainAppearanceEntitlementContext(coordinator: harness.coordinator.snapshot())
        XCTAssertTrue(restoredContext.allRegionsBundleActive)

        let restoredResolution = Engine.resolvedAppearance(
            for: kansaiLine,
            preferences: audited.preferences,
            entitlement: restoredContext,
            acquiredRealLineIDs: ["osakametro:M"]
        )
        XCTAssertEqual(restoredResolution.effectiveOption?.id, "kansai.subway.series30000")
        XCTAssertEqual(restoredResolution.effectiveTrainSetKey, "osakaMetro30000")
        XCTAssertEqual(restoredResolution.verdict, .allowedSameRegion)
        XCTAssertNil(restoredResolution.fallbackReason)
        harness.coordinator.stop()
    }

    // MARK: - 5. Train-Class, Freight & Non-Custom Line Compatibility

    func testCompatibilityRulesBlockMismatchedClassesFreightAndAcquiredRealLines() {
        let entitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(starterRegion: .taiwan)
        let acquired: Set<String> = []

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

        // Decision 2450: but the forest railway's two trains, on its bought line
        // as on one laid by hand.
        for id in ["tw.mountain.narrow762", "tw.mountain.evi762"] {
            let onBoughtForestRailway = Engine.applyOverride(
                appearanceID: id,
                to: target(line: 35, region: .taiwan, isCustom: false, isFreight: false, trainType: .alishan),
                in: .empty,
                entitlement: entitlement,
                acquiredRealLineIDs: acquired
            )
            XCTAssertTrue(onBoughtForestRailway.didApply, id)
        }
    }

    // MARK: - 6. Non-Destructive Revocation, Family Sharing Exit & Pruning

    func testIAPBundleRevocationFallsBackWithoutDeletingPreferencesAndRestoresOnRepurchase() throws {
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

        let acquired: Set<String> = ["trtc:BL"]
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
        let bytesBeforeRevocation = try TrainAppearancePreferenceCodec.encode(prefs)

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

        // Display checks: Line 1 stays active; Lines 2 & 3 fall back to system default.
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

        // Non-destructive sanitization preserves ALL three entries and reports display fallbacks.
        let sanitized = Engine.sanitizedPreferences(
            prefs,
            targets: targets,
            entitlement: revokedContext,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(sanitized.didModifyPreferences)
        XCTAssertEqual(sanitized.removedLineKeys, [])
        XCTAssertEqual(sanitized.preferences, prefs)
        XCTAssertEqual(try TrainAppearancePreferenceCodec.encode(sanitized.preferences), bytesBeforeRevocation)
        XCTAssertEqual(sanitized.preservedLineIDs, [LineID(rawValue: 1), LineID(rawValue: 2), LineID(rawValue: 3)])
        XCTAssertEqual(sanitized.revertedEntries.count, 2)
        XCTAssertTrue(sanitized.revertedEntries.allSatisfy { $0.reason == .entitlementRevokedOrDowngraded })

        // Region-only sanitization overload also keeps all stored entries untouched.
        let regionSanitized = Engine.sanitizedPreferences(
            prefs,
            currentRegion: .taiwan,
            entitlement: revokedContext,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(regionSanitized.didModifyPreferences)
        XCTAssertEqual(regionSanitized.preferences, prefs)
        XCTAssertEqual(regionSanitized.revertedEntries.count, 2)

        // Step 3: Repurchase restores all three overrides verbatim without re-selecting anything.
        let r2Restored = Engine.resolvedAppearance(
            for: line2, preferences: sanitized.preferences, entitlement: activeContext, acquiredRealLineIDs: acquired
        )
        let r3Restored = Engine.resolvedAppearance(
            for: line3, preferences: sanitized.preferences, entitlement: activeContext, acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(r2Restored.effectiveOption?.id, "kansai.subway.series30000")
        XCTAssertEqual(r2Restored.verdict, .allowedCrossRegionMix)
        XCTAssertEqual(r3Restored.effectiveOption?.id, "hk.airport.express8")
        XCTAssertEqual(r3Restored.verdict, .allowedCrossRegionMix)
    }

    func testFamilySharingExitFallsBackWithoutDeletingPreferencesAndRestoresWhenRegained() {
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

        let acquired: Set<String> = ["trtc:BL"]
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

        // Member exits Family Sharing -> mixLine falls back to default, preference stays intact.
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
        XCTAssertFalse(sanitized.didModifyPreferences)
        XCTAssertEqual(sanitized.preferences, prefs)
        XCTAssertEqual(sanitized.preservedLineIDs, [LineID(rawValue: 40), LineID(rawValue: 41)])
        XCTAssertEqual(sanitized.revertedEntries.map(\.lineID), [LineID(rawValue: 41)])
        XCTAssertEqual(sanitized.revertedEntries.first?.reason, .entitlementRevokedOrDowngraded)

        // When entitlement returns, line 41 automatically renders the stored override again.
        let recovered = Engine.resolvedAppearance(
            for: mixLine,
            preferences: sanitized.preferences,
            entitlement: activeEntitlement,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(recovered.effectiveOption?.id, "kansai.interurban.series2300")
        XCTAssertEqual(recovered.verdict, .allowedCrossRegionMix)
    }

    func testPrunedPreferencesAndNonDestructiveFallbackForRetiredUnknownIncompatibleAndDeletedLines() {
        let acquired: Set<String> = ["hkmtr:AEL", "trtc:BL"]
        let hkLine = target(line: 50, region: .hongKong, trainType: .a)
        let twOverrideOnHKLine = target(line: 51, region: .hongKong, trainType: .a)
        let retiredLine = target(line: 52, region: .hongKong, trainType: .a)
        let unacquiredLine = target(line: 53, region: .hongKong, trainType: .a)
        let changedTypeLine = target(line: 54, region: .hongKong, trainType: .highSpeed)

        let hkStarter = TrainAppearanceEntitlementContext.freeStarter(.hongKong)
        let rawPrefs = TrainAppearancePreferenceSnapshot(overridesByLineKey: [
            "50": "hk.airport.express8",        // valid same-region acquired -> active
            "51": "tw.metro.c341",              // Taiwan override now cross-region -> display fallback, kept
            "52": "retired.legacy.train.v0",    // unknown/retired ID -> display fallback, kept
            "53": "hk.metro.urban8",            // not acquired (hkmtr:TWL missing) -> display fallback, kept
            "54": "hk.airport.express8",        // line switched to HSR -> display fallback, kept
            "99": "hk.airport.express8",        // deleted line -> pruned!
            "bad-key": "hk.airport.express8",   // non-integer key -> kept untouched, unused
        ])

        let targets: [LineID: TrainAppearanceLineTarget] = [
            hkLine.lineID: hkLine,
            twOverrideOnHKLine.lineID: twOverrideOnHKLine,
            retiredLine.lineID: retiredLine,
            unacquiredLine.lineID: unacquiredLine,
            changedTypeLine.lineID: changedTypeLine,
        ]

        // `prunedPreferences` strips ONLY deleted line "99", keeping every other entry intact.
        let pruned = Engine.prunedPreferences(rawPrefs, existingLineIDs: Set(targets.keys))
        XCTAssertNil(pruned.overridesByLineKey["99"])
        XCTAssertEqual(pruned.overridesByLineKey["50"], "hk.airport.express8")
        XCTAssertEqual(pruned.overridesByLineKey["51"], "tw.metro.c341")
        XCTAssertEqual(pruned.overridesByLineKey["52"], "retired.legacy.train.v0")
        XCTAssertEqual(pruned.overridesByLineKey["53"], "hk.metro.urban8")
        XCTAssertEqual(pruned.overridesByLineKey["54"], "hk.airport.express8")
        XCTAssertEqual(pruned.overridesByLineKey["bad-key"], "hk.airport.express8")

        // `sanitizedPreferences` also removes ONLY deleted line "99" while reporting all fallback reasons.
        let sanitized = Engine.sanitizedPreferences(
            rawPrefs,
            targets: targets,
            entitlement: hkStarter,
            acquiredRealLineIDs: acquired
        )
        XCTAssertTrue(sanitized.didModifyPreferences)
        XCTAssertEqual(sanitized.removedLineKeys, ["99"])
        XCTAssertEqual(sanitized.preferences, pruned)
        XCTAssertEqual(
            sanitized.preservedLineIDs,
            [50, 51, 52, 53, 54].map { LineID(rawValue: $0) }
        )

        let reasonsByKey = Dictionary(
            uniqueKeysWithValues: sanitized.revertedEntries.map { ($0.lineKey, $0.reason) }
        )
        XCTAssertEqual(reasonsByKey["51"], .crossRegionRequiresAllRegionsBundle)
        XCTAssertEqual(reasonsByKey["52"], .unknownOrRetiredAppearanceID)
        XCTAssertEqual(reasonsByKey["53"], .sourceRealLineNotAcquired)
        XCTAssertEqual(reasonsByKey["54"], .incompatibleLineOrTrainType)
        XCTAssertEqual(reasonsByKey["99"], .lineNotFound)
        XCTAssertEqual(reasonsByKey["bad-key"], .invalidLineKey)

        // Switching line 54 back from HSR to a compatible metro train restores its override immediately.
        let restoredTypeLine = target(line: 54, region: .hongKong, trainType: .a)
        let restoredAfterTypeSwitch = Engine.resolvedAppearance(
            for: restoredTypeLine,
            preferences: pruned,
            entitlement: hkStarter,
            acquiredRealLineIDs: acquired
        )
        XCTAssertEqual(restoredAfterTypeSwitch.effectiveOption?.id, "hk.airport.express8")
        XCTAssertEqual(restoredAfterTypeSwitch.verdict, .allowedSameRegion)

        // Applying an unknown/retired ID directly never mutates preferences.
        let unknownApply = Engine.applyOverride(
            appearanceID: "does.not.exist",
            to: hkLine,
            in: pruned,
            entitlement: hkStarter,
            acquiredRealLineIDs: acquired
        )
        XCTAssertFalse(unknownApply.didApply)
        XCTAssertEqual(unknownApply.verdict, .fallbackToSystemDefaultAfterRevocation)
        XCTAssertEqual(unknownApply.preferences, pruned)
    }

    // MARK: - 7. Menu Snapshot Query API

    func testMenuSnapshotOrderingAvailabilityAndUpsellSignal() {
        let customLine = target(line: 60, region: .taiwan, trainType: .a)
        let acquired: Set<String> = ["trtc:BL"]

        // Free tier: Taiwan C341 available, other compatible Taiwan options locked for acquisition,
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

        // Bundle active: every metro-compatible option across all 4 regions is available without acquisition;
        // upsell banner is no longer shown; only structurally incompatible options stay locked.
        let bundleEntitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(starterRegion: .taiwan)
        let bundleMenu = Engine.menuSnapshot(
            for: customLine,
            preferences: prefs,
            entitlement: bundleEntitlement,
            acquiredRealLineIDs: []
        )
        let expectedCompatibleCount = Registry.catalog.filter { $0.compatibility.isCompatible(with: customLine) }.count
        XCTAssertEqual(bundleMenu.availableOptions.count, expectedCompatibleCount)
        XCTAssertEqual(bundleMenu.compatibleOptions.count, expectedCompatibleCount)
        XCTAssertFalse(bundleMenu.showsAllRegionsUpsell)
        XCTAssertTrue(bundleMenu.lockedOptions.allSatisfy { $0.verdict == .lockedIncompatibleLineOrTrainType })
        XCTAssertEqual(
            bundleMenu.availableOptions.first { $0.option.region == .taiwan }?.verdict,
            .allowedSameRegion
        )
        XCTAssertEqual(
            bundleMenu.availableOptions.first { $0.option.region == .kansai }?.verdict,
            .allowedCrossRegionMix
        )
        XCTAssertEqual(
            Engine.availableOptions(
                for: customLine,
                entitlement: bundleEntitlement,
                acquiredRealLineIDs: []
            ).count,
            expectedCompatibleCount
        )
        XCTAssertEqual(
            Engine.lockedOptions(
                for: customLine,
                entitlement: bundleEntitlement,
                acquiredRealLineIDs: []
            ).count,
            Registry.catalog.count - expectedCompatibleCount
        )
    }

    // MARK: - 8. Preference Codec, Corrupt Recovery & Future Schema Read-Only Guard

    func testPreferenceCodecRoundTripCorruptJSONAndReadOnlyFutureSchemaGuard() throws {
        var snapshot = TrainAppearancePreferenceSnapshot.empty
        snapshot.setOverride("tw.metro.c341", for: LineID(rawValue: 7))
        snapshot.setOverride("kansai.subway.series30000", for: LineID(rawValue: 12))

        let encoded = try TrainAppearancePreferenceCodec.encode(snapshot)
        let decoded = TrainAppearancePreferenceCodec.decode(encoded)
        XCTAssertEqual(decoded.status, .loaded)
        XCTAssertFalse(decoded.didRecoverWithFallback)
        XCTAssertFalse(decoded.isReadOnly)
        XCTAssertTrue(decoded.allowsWriteBack)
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
        XCTAssertFalse(emptyResult.isReadOnly)

        // Corrupt JSON bytes -> safe recovery to .empty (writable).
        let corrupt = TrainAppearancePreferenceCodec.decode(Data("{not valid json!!!".utf8))
        XCTAssertEqual(corrupt.status, .recoveredCorruptPayload)
        XCTAssertTrue(corrupt.didRecoverWithFallback)
        XCTAssertFalse(corrupt.isReadOnly)
        XCTAssertEqual(corrupt.snapshot, .empty)

        // Invalid older schema version (< 1) -> safe recovery to .empty.
        let oldJSON = Data(#"{"schemaVersion":0,"overridesByLineKey":{"1":"tw.metro.c341"}}"#.utf8)
        let oldResult = TrainAppearancePreferenceCodec.decode(oldJSON)
        XCTAssertEqual(oldResult.status, .recoveredUnsupportedSchemaVersion(0))
        XCTAssertTrue(oldResult.didRecoverWithFallback)
        XCTAssertFalse(oldResult.isReadOnly)
        XCTAssertEqual(oldResult.snapshot, .empty)

        // Future schema version (> 1) -> READ-ONLY, never returns writable `.empty`, retains raw bytes!
        let futureJSON = Data(#"{"schemaVersion":99,"overridesByLineKey":{"1":"tw.metro.c341"},"extraField":true}"#.utf8)
        let futureResult = TrainAppearancePreferenceCodec.decode(futureJSON)
        XCTAssertEqual(futureResult.status, .unsupportedFutureSchemaVersion(99))
        XCTAssertTrue(futureResult.isReadOnly)
        XCTAssertFalse(futureResult.allowsWriteBack)
        XCTAssertFalse(futureResult.didRecoverWithFallback)
        XCTAssertEqual(futureResult.snapshot.schemaVersion, 99)
        XCTAssertNotEqual(futureResult.snapshot, .empty)
        XCTAssertTrue(futureResult.snapshot.isEmpty)
        XCTAssertEqual(futureResult.rawPayloadData, futureJSON)

        // Future schema with completely different fields still decodes as read-only future schema.
        let futureRedesignJSON = Data(#"{"schemaVersion":2,"entries":[{"line":1,"look":"tw.metro.c341"}]}"#.utf8)
        let futureRedesignResult = TrainAppearancePreferenceCodec.decode(futureRedesignJSON)
        XCTAssertEqual(futureRedesignResult.status, .unsupportedFutureSchemaVersion(2))
        XCTAssertTrue(futureRedesignResult.isReadOnly)
        XCTAssertEqual(futureRedesignResult.rawPayloadData, futureRedesignJSON)

        // Encoding a future-schema snapshot throws instead of silently downgrading/wiping it.
        XCTAssertThrowsError(try TrainAppearancePreferenceCodec.encode(futureResult.snapshot)) { error in
            XCTAssertEqual(
                error as? TrainAppearancePreferenceCodecError,
                .unsupportedFutureSchemaVersion(99)
            )
        }

        // Valid v1 JSON keeps non-integer keys untouched while dropping blank values and ignoring non-integer keys in typed views.
        let mixedJSON = Data(
            #"{"schemaVersion":1,"overridesByLineKey":{"4":"tw.metro.c341","abc":"tw.metro.c381","5":"   "}}"#.utf8
        )
        let mixedResult = TrainAppearancePreferenceCodec.decode(mixedJSON)
        XCTAssertEqual(mixedResult.status, .loaded)
        XCTAssertEqual(mixedResult.snapshot.overridesByLineID, [LineID(rawValue: 4): "tw.metro.c341"])
        XCTAssertEqual(mixedResult.snapshot.overridesByLineKey["abc"], "tw.metro.c381")
        XCTAssertNil(mixedResult.snapshot.overridesByLineKey["5"])
    }

    func testInMemoryAndUserDefaultsPreferenceStoresProtectFutureSchemaPayloadsFromOverwrite() {
        let futureJSON = Data(#"{"schemaVersion":2,"overridesByLineKey":{"1":"tw.metro.c341"}}"#.utf8)
        let v1Snapshot = TrainAppearancePreferenceSnapshot(overrides: [
            LineID(rawValue: 3): "tw.metro.c341",
            LineID(rawValue: 8): "hk.airport.express8",
        ])

        // In-memory store round-trip + future-schema write protection.
        let memoryStore = InMemoryTrainAppearancePreferenceStore()
        XCTAssertEqual(memoryStore.load().status, .empty)

        memoryStore.save(v1Snapshot)
        let loadedMemory = memoryStore.load()
        XCTAssertEqual(loadedMemory.status, .loaded)
        XCTAssertEqual(loadedMemory.snapshot, v1Snapshot)

        // Inject future-schema bytes: load is read-only, and save(.empty / future / v1) MUST NOT wipe or overwrite!
        memoryStore.setRawPayload(futureJSON)
        let futureMemory = memoryStore.load()
        XCTAssertEqual(futureMemory.status, .unsupportedFutureSchemaVersion(2))
        XCTAssertTrue(futureMemory.isReadOnly)
        memoryStore.save(.empty)
        memoryStore.save(futureMemory.snapshot)
        memoryStore.save(v1Snapshot)
        XCTAssertEqual(memoryStore.rawPayload(), futureJSON)

        // Inject corrupt bytes -> recovers and allows saving empty to clear.
        memoryStore.setRawPayload(Data("<<<corrupt>>>".utf8))
        let corruptMemory = memoryStore.load()
        XCTAssertEqual(corruptMemory.status, .recoveredCorruptPayload)
        XCTAssertEqual(corruptMemory.snapshot, .empty)
        memoryStore.save(.empty)
        XCTAssertNil(memoryStore.rawPayload())
        XCTAssertEqual(memoryStore.load().status, .empty)

        // Isolated UserDefaults store round-trip + future-schema write protection.
        let suiteName = "TrainAppearanceOverrideTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let udStore = UserDefaultsTrainAppearancePreferenceStore(defaults: defaults)
        XCTAssertEqual(udStore.load(for: "save-alpha").status, .empty)

        udStore.save(v1Snapshot, for: "save-alpha")
        let loadedUD = udStore.load(for: "save-alpha")
        XCTAssertEqual(loadedUD.status, .loaded)
        XCTAssertEqual(loadedUD.snapshot, v1Snapshot)

        // Write future-schema bytes -> save attempts MUST leave the newer bytes untouched.
        defaults.set(futureJSON, forKey: udStore.defaultsKey(for: "save-alpha"))
        let futureUD = udStore.load(for: "save-alpha")
        XCTAssertEqual(futureUD.status, .unsupportedFutureSchemaVersion(2))
        XCTAssertTrue(futureUD.isReadOnly)
        udStore.save(.empty, for: "save-alpha")
        udStore.save(futureUD.snapshot, for: "save-alpha")
        udStore.save(v1Snapshot, for: "save-alpha")
        XCTAssertEqual(defaults.data(forKey: udStore.defaultsKey(for: "save-alpha")), futureJSON)

        // Non-Data value written at the versioned key safely recovers without crash.
        defaults.set("wrong-type-string", forKey: udStore.defaultsKey(for: "save-alpha"))
        let wrongTypeUD = udStore.load(for: "save-alpha")
        XCTAssertEqual(wrongTypeUD.status, .recoveredCorruptPayload)
        XCTAssertEqual(wrongTypeUD.snapshot, .empty)

        udStore.clear(for: "save-alpha")
        XCTAssertEqual(udStore.load(for: "save-alpha").status, .empty)
    }

    /// Decision 1801 (PATCH-3 / R-03): appearance overrides are keyed by save
    /// row (`GameLauncher.gameRow` / `SaveLibrary.Entry.row`), never by map
    /// key (`CameraSpotStore.mapKey(for:)`). Two separate saves on the exact
    /// same map keep independent per-`LineID` overrides, and opening/pruning
    /// Save B (which lacks Save A's line numbers) never modifies or deletes
    /// Save A's preferences.
    func testSaveRowScopedPreferencesIsolateTwoSavesOnSameMapAndPreserveLineIDsDuringPruning() throws {
        // Two independent saves on the exact same real-world map share an
        // identical `CameraSpotStore.mapKey(for:)`.
        let worldA = GameWorld.newWholeTaiwanGame(balance: Money(12_000_000), eventSeed: 1)
        let worldB = GameWorld.newWholeTaiwanGame(balance: Money(15_000_000), eventSeed: 2)
        XCTAssertEqual(
            CameraSpotStore.mapKey(for: worldA),
            CameraSpotStore.mapKey(for: worldB),
            "precondition: both saves live on the same map"
        )

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrainAppearanceSaveRowTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let library = SaveLibrary(directory: tempDir)
        let entryA = try library.save(worldA, as: .manual, at: Date(timeIntervalSince1970: 1_790_000_000), named: "Taiwan A")
        let entryB = try library.save(worldB, as: .manual, at: Date(timeIntervalSince1970: 1_790_000_120), named: "Taiwan B")
        let rowA = try XCTUnwrap(entryA.row)
        let rowB = try XCTUnwrap(entryB.row)
        XCTAssertNotEqual(rowA, rowB)

        // Canonical row-key normalization matches Decision 1095 `row:<gameRow>`.
        XCTAssertEqual(InMemoryTrainAppearancePreferenceStore.saveRowStorageKey(for: rowA), "row:\(rowA)")
        XCTAssertEqual(InMemoryTrainAppearancePreferenceStore.saveRowStorageKey(for: "row:\(rowA)"), "row:\(rowA)")
        XCTAssertNil(InMemoryTrainAppearancePreferenceStore.saveRowStorageKey(for: nil))
        XCTAssertNil(InMemoryTrainAppearancePreferenceStore.saveRowStorageKey(for: "   "))

        let prefsA = TrainAppearancePreferenceSnapshot(overrides: [
            LineID(rawValue: 1): "tw.metro.c341",
            LineID(rawValue: 3): "tw.commuter.emu800",
        ])
        let prefsB = TrainAppearancePreferenceSnapshot(overrides: [
            LineID(rawValue: 1): "tw.metro.c381",
            LineID(rawValue: 9): "kansai.subway.series30000",
        ])

        func verifyIsolation(using store: any TrainAppearancePreferenceStore) {
            // Save A and Save B persist independent preferences on the same map.
            store.save(prefsA, forSaveEntry: entryA)
            store.save(prefsB, forSaveEntry: entryB)

            // Nil / blank save rows are safe no-ops and never leak into either save or default storage.
            store.save(prefsB, forSaveRow: nil)
            store.save(prefsB, forSaveRow: "   ")
            XCTAssertEqual(store.load(forSaveRow: nil).status, .empty)
            XCTAssertEqual(store.load(forSaveRow: "   ").status, .empty)
            XCTAssertEqual(store.load().status, .empty)

            // Open Save B, where only Line 1 exists (Line 3 from Save A and deleted Line 9 do not exist).
            let loadedB = store.load(forSaveRow: rowB)
            XCTAssertEqual(loadedB.status, .loaded)
            XCTAssertEqual(loadedB.snapshot, prefsB)
            let prunedB = Engine.prunedPreferences(loadedB.snapshot, existingLineIDs: [LineID(rawValue: 1)])
            XCTAssertEqual(prunedB.overridesByLineID, [LineID(rawValue: 1): "tw.metro.c381"])
            store.save(prunedB, forSaveRow: rowB)

            // Save A MUST remain completely untouched: Line 1 still has C341 and Line 3 is NOT deleted!
            let loadedA = store.load(forSaveRow: rowA)
            XCTAssertEqual(loadedA.status, .loaded)
            XCTAssertEqual(loadedA.snapshot, prefsA)
            XCTAssertEqual(loadedA.snapshot[LineID(rawValue: 1)], "tw.metro.c341")
            XCTAssertEqual(loadedA.snapshot[LineID(rawValue: 3)], "tw.commuter.emu800")

            // Reloading via `row:<gameRow>` prefix hits the exact same bucket.
            XCTAssertEqual(store.load(forSaveRow: "row:\(rowA)").snapshot, prefsA)

            // Clearing Save B leaves Save A intact.
            store.clear(forSaveEntry: entryB)
            XCTAssertEqual(store.load(forSaveRow: rowB).status, .empty)
            XCTAssertEqual(store.load(forSaveRow: rowA).snapshot, prefsA)
        }

        verifyIsolation(using: InMemoryTrainAppearancePreferenceStore())

        let suiteName = "TrainAppearanceSaveRowTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }
        verifyIsolation(using: UserDefaultsTrainAppearancePreferenceStore(defaults: defaults))
    }

    // MARK: - 9. Formation Summary & Neutral Naming Rules

    func testFormationSummariesFollowGaugeCommasMonorailGuidewayAndStreetTramRules() throws {
        // Monorail & automated guideway MUST omit gauge ("mm") in all three languages.
        let monorail = try XCTUnwrap(Registry.option(id: "kyushu.monorail.straddle4"))
        let guideway = try XCTUnwrap(Registry.option(id: "tw.metro.type370"))
        for option in [monorail, guideway] {
            for language in DisplayLanguage.allCases {
                let text = option.formationSummary(in: language)
                XCTAssertFalse(text.contains("mm"), "\(option.id) (\(language)) must omit gauge mm: \(text)")
            }
        }
        XCTAssertEqual(monorail.formationSummary(in: .english), "4-car · Straddle Monorail")
        XCTAssertEqual(monorail.formationSummary(in: .traditionalChinese), "4 節編組・跨座式單軌電車")
        XCTAssertEqual(monorail.formationSummary(in: .japanese), "4両編成・跨座式モノレール")

        // Street trams / light rail MUST omit car counts and show Single Set / 單組 / 1編成 + grouped gauge.
        let tramOptions = Registry.catalog.filter { $0.formation.propulsion == .streetTram }
        XCTAssertEqual(tramOptions.count, 9)
        for option in tramOptions {
            let en = option.formationSummary(in: .english)
            let zh = option.formationSummary(in: .traditionalChinese)
            let ja = option.formationSummary(in: .japanese)
            XCTAssertTrue(en.hasPrefix("Single Set · 1,435 mm"), "\(option.id) en: \(en)")
            XCTAssertFalse(en.contains("-car"), "\(option.id) en must omit car count: \(en)")
            XCTAssertTrue(zh.hasPrefix("單組・1,435 mm"), "\(option.id) zh: \(zh)")
            XCTAssertFalse(zh.contains("節"), "\(option.id) zh must omit 節: \(zh)")
            XCTAssertTrue(ja.hasPrefix("1編成・1,435 mm"), "\(option.id) ja: \(ja)")
            XCTAssertFalse(ja.contains("両"), "\(option.id) ja must omit 両: \(ja)")
        }

        // Standard / narrow / HK gauges >= 1,000 mm use thousands commas; 762 mm has no comma.
        let hsr = try XCTUnwrap(Registry.option(id: "tw.hsr.700t"))
        let emu800 = try XCTUnwrap(Registry.option(id: "tw.commuter.emu800"))
        let hkAirport = try XCTUnwrap(Registry.option(id: "hk.airport.express8"))
        let mountain = try XCTUnwrap(Registry.option(id: "tw.mountain.narrow762"))
        for language in DisplayLanguage.allCases {
            XCTAssertTrue(hsr.formationSummary(in: language).contains("1,435 mm"))
            XCTAssertTrue(emu800.formationSummary(in: language).contains("1,067 mm"))
            XCTAssertTrue(hkAirport.formationSummary(in: language).contains("1,432 mm"))
            XCTAssertTrue(mountain.formationSummary(in: language).contains("762 mm"))
            XCTAssertFalse(mountain.formationSummary(in: language).contains(",762"))
        }

        // Nagasaki & Kagoshima low-floor trams do not claim inaccurate single-car wording.
        let nagasakiTram = try XCTUnwrap(Registry.option(id: "kyushu.tram.port1"))
        let kagoshimaTram = try XCTUnwrap(Registry.option(id: "kyushu.tram.volcano1"))
        for tram in [nagasakiTram, kagoshimaTram] {
            for variant in tram.title.allVariants {
                XCTAssertFalse(variant.contains("Single-Car"), "\(tram.id): \(variant)")
                XCTAssertFalse(variant.contains("單節"), "\(tram.id): \(variant)")
                XCTAssertFalse(variant.contains("単車"), "\(tram.id): \(variant)")
            }
        }

        // Neutralized names for HK airport link and Kansai 2300 series.
        XCTAssertEqual(hkAirport.title.english, "Airport Rail Link 8-Car Set")
        XCTAssertEqual(hkAirport.title.traditionalChinese, "機場聯絡 8 節編組列車")
        XCTAssertEqual(hkAirport.title.japanese, "空港連絡 8両編成")

        let series2300 = try XCTUnwrap(Registry.option(id: "kansai.interurban.series2300"))
        XCTAssertEqual(series2300.title.english, "Series 2300 Interurban Express")
        XCTAssertEqual(series2300.title.traditionalChinese, "2300 系城際特急列車")
        XCTAssertEqual(series2300.title.japanese, "2300系 都市間特急")
    }

    // MARK: - 10. Trademark Compliance, Player Copy Hygiene & Showcase Report

    func testAllProductNamesPromptsDisplayKeysAndCatalogLabelsAreTrademarkAndJargonFree() {
        let languages = DisplayLanguage.allCases
        let forbiddenInternalJargon = [
            "實線", "実路線", "權限", "権限", "安全回退", "全マップ解放",
        ]
        let forbiddenSubscriptionOrPricingWords = [
            "subscribe", "subscription", "monthly", "yearly", "trial",
            "訂閱", "試用", "サブスクリプション", "トライアル",
            "NT$", "US$", "HK$", "¥", "€",
        ]

        func assertClean(_ text: String, context: String) {
            let hits = Engine.trademarkViolations(in: text)
            XCTAssertTrue(hits.isEmpty, "Forbidden trademark(s) [\(hits.joined(separator: ", "))] in \(context): '\(text)'")
            for jargon in forbiddenInternalJargon {
                XCTAssertFalse(text.contains(jargon), "Internal jargon '\(jargon)' in \(context): '\(text)'")
            }
            let lowered = text.lowercased()
            for banned in forbiddenSubscriptionOrPricingWords {
                XCTAssertFalse(lowered.contains(banned.lowercased()), "Banned pricing/subscription word '\(banned)' in \(context): '\(text)'")
            }
        }

        for language in languages {
            assertClean(Registry.storeProductTitle.text(in: language), context: "storeProductTitle.\(language)")
            assertClean(Registry.defaultAppearanceTitle.text(in: language), context: "defaultAppearanceTitle.\(language)")
            assertClean(Registry.pickerSectionTitle.text(in: language), context: "pickerSectionTitle.\(language)")

            for verdict in TrainAppearanceGateVerdict.allCases {
                let message = verdict.message(in: language)
                XCTAssertFalse(message.isEmpty)
                assertClean(message, context: "verdict.\(verdict.rawValue).\(language)")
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

    func testExpandedTrademarkGuardrailCatchesOperatorsTouristTrainsAndManufacturersWithoutFalsePositives() {
        let forbiddenSamples: [String] = [
            // Existing core operators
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
            // Expanded Tokyo & Nagoya operators
            "Keio 5000 series",
            "小田急 5000 形",
            "東急 2020系",
            "Tokyo Metro 1000 series",
            "都営地下鉄パック",
            "名古屋市営 2000形",
            "あおなみ線 1000形",
            "Seibu Commuter Pack",
            "相鉄パック",
            // Expanded Kyushu & Kansai tourist trains / operators
            "N700S Kamome",
            "JR Kyushu ASO BOY!",
            "ゆふいんの森",
            "指宿のたまて箱",
            "ななつ星 in 九州",
            "Meitetsu Series 2000 Mu-Sky",
            "名鉄2000系 ミュースカイ",
            "JR West 281 series Haruka",
            "近鉄 80000系 ひのとり",
            "南海 50000系 ラピート",
            "京都市営地下鉄 20系",
            "鹿児島市電 1000形",
            "熊本市電低地板電車",
            "長崎電気軌道 5000形",
            // Expanded Taiwan train brands
            "EMU3000 Tze-Chiang",
            "EMU3000 新自強號",
            "TEMU2000 普悠瑪號",
            "TEMU1000 太魯閣號",
            "莒光號（E500 電力機車）",
            "環島之星觀光列車",
            "鳴日號",
            "藍皮解憂號",
            "海風號",
            "山嵐號",
            "仲夏寶島號",
            "桃園機場捷運 1000 型",
            "阿里山林鐵登山列車",
            // Expanded Hong Kong & rolling-stock manufacturers
            "Peak Tram car (2022)",
            "山頂纜車",
            "香港機場快綫列車",
            "機場快線 8 節編組列車",
            "香港エアポート・エクスプレス",
            "Kaohsiung Light Rail Citadis 305",
            "Kaohsiung Light Rail Urbos 3",
        ]
        for sample in forbiddenSamples {
            XCTAssertFalse(
                Engine.trademarkViolations(in: sample).isEmpty,
                "Expected expanded trademark guardrail to reject '\(sample)'"
            )
        }

        let safeSamples: [String] = [
            "Unlock All Maps",
            "全地圖解鎖",
            "全地図解放",
            "Train Appearance",
            "Low-Floor Articulated Street Tram",
            "Port City Low-Floor Street Tram",
            "Bayfront Low-Floor Street Tram",
            "700T High-Speed Set",
            "Airport Rail Link 8-Car Set",
            "Series 2300 Interurban Express",
            "Bay Resort Shuttle 4-Car Set",
            "Classic Alishan (DL-38)",
            "Alishan Evi (Senli)",
        ]
        for sample in safeSamples {
            XCTAssertEqual(
                Engine.trademarkViolations(in: sample),
                [],
                "Unexpected false positive on safe string '\(sample)'"
            )
        }
    }

    func testGarageShowcaseScanIsReportOnlyWhileD1CatalogIsStrictlyZeroHits() {
        // Garage showcase entries intentionally use descriptive real-world railway names;
        // scanning them with the expanded guardrail must report hits without failing,
        // while D1 catalog entries stay strictly at 0 hits.
        var showcaseHitCount = 0
        for entry in Map3DShowcase.catalog {
            let names = DisplayLanguage.allCases.map { entry.name(in: $0) }
            if names.contains(where: { !Engine.trademarkViolations(in: $0).isEmpty }) {
                showcaseHitCount += 1
            }
        }
        XCTAssertGreaterThan(showcaseHitCount, 0, "Expanded guardrail should detect descriptive operator names in garage showcase")

        let d1Hits = Registry.catalog.filter { option in
            DisplayLanguage.allCases.contains { !Engine.trademarkViolations(in: option.displayName(in: $0)).isEmpty }
        }
        XCTAssertTrue(d1Hits.isEmpty, "D1 catalog must remain 100% free of forbidden trademarks")
    }

    // MARK: - 11. Read-Only GameWorld Bridge & Save Invariance

    func testGameWorldReadOnlyBridgeResolvesCustomLineProtectsAcquiredLineAndKeepsSaveUntouched() throws {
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

        // D3 batch resolver (`lineSetKeys`) resolves only valid custom lines and ignores acquired real lines.
        let batchKeys = Engine.lineSetKeys(
            in: world,
            region: .taiwan,
            chosen: prefs.overridesByLineID,
            entitlement: freeTaiwan
        )
        XCTAssertEqual(batchKeys, [customLine.id: "dieselRailcar"])

        // Confirm zero mutation to GameCore world or save version.
        XCTAssertEqual(world, worldBefore)
        XCTAssertEqual(SavedGame.currentVersion, 131)
    }

    // MARK: - 12. The Picker and the 3D Map (Decision 1834)

    /// A track with four stations and two lines of ordinary trains, `worn`
    /// and `plain`, run on until their trains are out.
    @MainActor
    private func playedSession(ticks: Int = 90) throws -> (session: GameSession, worn: LineID, plain: LineID) {
        let track = TestLine(tiles: 9, row: 1)
        var world = try makeWorld(width: 9_216, height: 4_096, balance: 100_000_000, speed: .normal)
        try track.build(in: &world)
        var stops: [StationID] = []
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5), ("Delta", 7)] {
            stops.append(try track.buildStation(named: name, beside: x, at: 0, in: &world))
        }
        let worn = try world.createLine(named: "Worn", stops: [stops[0], stops[1]]).id
        let plain = try world.createLine(named: "Plain", stops: [stops[2], stops[3]]).id
        for line in [worn, plain] { try world.setLineServiceWindow(line, to: .allDay) }
        let staffing = GameSession(world: world, language: .traditionalChinese)
        for line in [worn, plain] {
            staffing.selectLine(line)
            staffing.staffSelectedLine(headway: 10)
            XCTAssertEqual(staffing.message?.kind, .success, staffing.message?.text ?? "")
        }
        world = staffing.world
        try world.advance(ticks: ticks)
        return (GameSession(world: world, language: .traditionalChinese), worn, plain)
    }

    /// Every appearance of the catalogue is a set the shipped model pack
    /// has, near and far, for a train of any length, and is laid no more
    /// than half a car longer than the train wearing it.
    func testEveryAppearanceIsDrawnWithItsOwnModelsAtAnyLength() throws {
        let pack = Map3DModelPack.standard
        var mapped = 0
        for option in Registry.catalog {
            let set = try XCTUnwrap(option.trainSet, option.id), key = option.trainSetKey
            XCTAssertEqual(set.key, Map3DTrainSet.byKey[key]?.key)
            XCTAssertNotNil(pack.models(forType: key), option.id)
            for count in [1, 2, 3, 4, 6, 8, 12, 16] {
                let drawn = try XCTUnwrap(pack.drawnSet(forKey: key, count: count), option.id)
                XCTAssertEqual(drawn.key, set.key, "\(option.id), \(count) cars: another train's set")
                let length = Float(count) * 20
                let laid = pack.wornLayout(forType: key, count: count, trainLength: length)
                let models = laid?.map(\.model) ?? (0..<count).compactMap { pack.modelIndex(forType: key, carIndex: $0, count: count) }
                XCTAssertEqual(models.count, laid?.count ?? count, option.id)
                XCTAssertEqual(models.first, pack.modelIndex(of: drawn, carIndex: 0, count: models.count), "\(option.id): its own front")
                for model in models {
                    XCTAssertNotNil(drawn.unit(of: pack.models[model].name), "\(option.id): \(pack.models[model].name)")
                    XCTAssertFalse(pack.models[model].vertices.isEmpty, option.id)
                    XCTAssertNotNil(pack.model(model, forType: key, count: count, at: 100), option.id)
                }
                if let laid, let fixed = set.fixedCars, laid.count > 1 {
                    XCTAssertLessThanOrEqual(laid.count, fixed)
                    XCTAssertLessThanOrEqual(laid.reduce(0) { $0 + $1.length }, length + 10, "\(option.id), \(count) cars")
                }
            }
            XCTAssertEqual(option.cabVariant, Map3DCabModels.variant(forModelKey: key))
            mapped += 1
        }
        XCTAssertEqual(mapped, 56)
    }

    /// The frame draws a chosen train as that very set, its cab too, and
    /// leaves the other line's as it was; with the choice taken back the
    /// frame is the one before it. Keys whose own trains are shared out
    /// among several fleets by number stay the one chosen.
    @MainActor
    func testTheFrameDrawsTheChosenSetAndGoesBack() throws {
        let (session, worn, plain) = try playedSession()
        let world = session.world, pack = Map3DModelPack.standard
        let scene = Map3DScene(world: world), motion = TrainMotion(world: world, time: 0), heights = Map3DTrains.Heights(world: world)
        let boxes = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
        let out = boxes.heads.map(\.train)
        let train = try XCTUnwrap(world.line(id: worn)?.assignedTrains.first(where: out.contains), "a train of the line is out")
        let other = try XCTUnwrap(world.line(id: plain)?.assignedTrains.first(where: out.contains), "and one of the other line's")
        let eye = try XCTUnwrap(boxes.heads.first { $0.train == train }).point + Map3DPoint(0, 60, 0)

        /// Each train's cars by model name, from the frame's ends.
        func cars(_ frame: Map3DTrains.Frame) -> [TrainID: [String]] {
            var cars: [TrainID: [String]] = [:]
            let fronts = frame.ends.filter { !$0.isTail }.map(\.instance), tails = frame.ends.filter(\.isTail).map(\.instance)
            for (head, (front, tail)) in zip(frame.heads, zip(fronts, tails)) {
                cars[head.train] = (front...tail).map { pack.models[frame.instances[$0].model].name }
            }
            return cars
        }
        func frame(_ heights: Map3DTrains.Heights) -> Map3DTrains.Frame {
            Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: eye)
        }
        let own = frame(heights), ownCars = cars(own)
        XCTAssertEqual(ownCars.count, out.count, "every train drawn with its models")
        for option in Registry.catalog {
            let set = try XCTUnwrap(option.trainSet)
            let dressed = frame(heights.wearing([train: option.trainSetKey])), drawn = cars(dressed)
            let names = try XCTUnwrap(drawn[train], option.id)
            let units = set.far.flatMap { Map3DTrainSet.byKey[$0] }
            XCTAssertTrue(names.allSatisfy { set.unit(of: $0) != nil || units?.unit(of: $0) != nil }, "\(option.id): \(names)")
            XCTAssertEqual(dressed.heads.first { $0.train == train }?.cabVariant, option.cabVariant, option.id)
            XCTAssertEqual(drawn[other], ownCars[other], "\(option.id): the other line's train")
        }
        let back = frame(heights.wearing([train: "highSpeed"]).wearing([:]))
        XCTAssertEqual(back.instances.map(\.model), own.instances.map(\.model))
        XCTAssertEqual(back.instances.map(\.transform), own.instances.map(\.transform))
        XCTAssertEqual(back.heads, own.heads)

        // Shared-out keys: at some number each of these is another fleet's
        // set, but not when chosen.
        let run = try XCTUnwrap(motion.runs.first { $0.train == train })
        for key in ["emu800", "metroC381", "klrtCitadis", Map3DTrainSet.wenhu370Key, Map3DNagasakiTram.lineKey, Map3DKagoshimaTram.lineKey] {
            XCTAssertTrue((1...40).contains { Map3DTrainSet.variant(of: key, number: $0) != key }, key)
            XCTAssertEqual(Map3DTrains.modelKey(of: run, heights: heights.wearing([train: key]), locked: []), key)
        }
    }

    /// The line page: the free region's player sees locks with their
    /// reasons and cannot put one on; the unlock opens them; the choice is
    /// the line's alone, tells the device once, is no command, and goes back.
    @MainActor
    func testTheLinePagesChoiceLocksAndRestore() throws {
        let (session, worn, plain) = try playedSession()
        var told: [TrainAppearancePreferenceSnapshot] = []
        session.trainAppearanceChanged = { told.append($0) }
        let world = session.world, trains = try XCTUnwrap(world.line(id: worn)?.assignedTrains)

        // Until the launcher says what is unlocked, nothing is.
        XCTAssertTrue(session.offersTrainAppearance(on: worn))
        XCTAssertFalse(session.offersTrainAppearance(on: LineID(rawValue: 999)))
        XCTAssertEqual(session.trainAppearanceMenu(for: worn)?.availableOptions, [])

        session.setTrainAppearanceAccess(.freeStarter(.taiwan), region: .taiwan)
        let menu = try XCTUnwrap(session.trainAppearanceMenu(for: worn))
        XCTAssertEqual(menu.regionGroups.map(\.region).first, .taiwan, "this map's first")
        XCTAssertEqual(menu.regionGroups.flatMap(\.entries).map(\.id), menu.compatibleOptions.map(\.id))
        XCTAssertTrue(menu.compatibleOptions.allSatisfy { !$0.isSelectable && !$0.statusText(in: .japanese).isEmpty })
        XCTAssertEqual(session.chooseTrainAppearance("kansai.subway.series30000", on: worn), .lockedRequiresAllRegionsBundle)
        XCTAssertEqual(session.chooseTrainAppearance("tw.metro.c341", on: worn), .lockedRequiresRealLineAcquisition)
        XCTAssertEqual(session.chooseTrainAppearance("tw.hsr.700t", on: worn), .lockedIncompatibleLineOrTrainType)
        XCTAssertNil(session.chooseTrainAppearance("tw.metro.c341", on: LineID(rawValue: 999)))
        XCTAssertEqual(told, [], "a locked one changes nothing")
        XCTAssertEqual(session.trainAppearanceSetKeys, [:])

        session.setTrainAppearanceAccess(.allRegionsUnlocked(), region: .taiwan)
        XCTAssertEqual(session.chooseTrainAppearance("kansai.subway.series30000", on: worn), .allowedCrossRegionMix)
        XCTAssertEqual(told.count, 1)
        XCTAssertEqual(session.trainAppearance(of: worn)?.effectiveOption?.id, "kansai.subway.series30000")
        XCTAssertEqual(session.trainAppearance(of: plain)?.usesSystemDefault, true)
        XCTAssertEqual(session.trainAppearanceSetKeys, Dictionary(uniqueKeysWithValues: trains.map { ($0, Map3DOsakaMetro30000.key) }))
        XCTAssertEqual(session.trainAppearancePortraitKey(for: worn), Map3DOsakaMetro30000.key)
        XCTAssertNotEqual(session.trainAppearancePortraitKey(for: worn, asDefault: true), Map3DOsakaMetro30000.key)
        session.chooseTrainAppearance("kansai.subway.series30000", on: worn)
        XCTAssertEqual(told.count, 1, "nothing changed, nothing told")

        // The unlock lost: its own trains, the choice kept; and back again.
        session.setTrainAppearanceAccess(.freeStarter(.taiwan, hasRevocation: true), region: .taiwan)
        XCTAssertEqual(session.trainAppearanceSetKeys, [:])
        XCTAssertEqual(session.trainAppearance(of: worn)?.didFallbackToSystemDefault, true)
        session.setTrainAppearanceAccess(.allRegionsUnlocked(), region: .taiwan)
        XCTAssertEqual(session.trainAppearanceSetKeys.count, trains.count)
        XCTAssertEqual(told.count, 1)

        session.restoreDefaultTrainAppearance(on: worn)
        XCTAssertEqual(session.trainAppearancePreferences, .empty)
        XCTAssertEqual(session.trainAppearanceSetKeys, [:])
        XCTAssertEqual(told.count, 2)
        XCTAssertEqual(session.world, world, "no command: the game is as it was")
        XCTAssertEqual(session.undoCount, 0)

        // A real line the company bought keeps its own trains.
        session.world.acquisitions.append(LineAcquisition(realLine: "tra:NEIWAN", line: plain, day: 0, value: .zero))
        XCTAssertFalse(session.offersTrainAppearance(on: plain))
        // A newer build's record is not written over.
        session.takeTrainAppearances(TrainAppearancePreferenceSnapshot(schemaVersion: 2))
        XCTAssertFalse(session.offersTrainAppearance(on: worn))
        XCTAssertNil(session.chooseTrainAppearance("kansai.subway.series30000", on: worn))
        XCTAssertEqual(told.count, 2)
    }

    /// R-14: the table of what is drawn is made once a choice, not once a
    /// frame or a tick, and again when a line it covers gets a train.
    @MainActor
    func testTheTableIsMadeOnceAChange() throws {
        let (session, worn, plain) = try playedSession()
        XCTAssertEqual(session.trainAppearanceSetKeys, [:])
        XCTAssertNil(session.trainAppearanceTable, "none chosen, none made")
        session.setTrainAppearanceAccess(.allRegionsUnlocked(), region: nil)
        session.chooseTrainAppearance("hk.metro.urban8", on: worn)
        let keys = session.trainAppearanceSetKeys
        XCTAssertEqual(Set(keys.keys), Set(session.world.line(id: worn)?.assignedTrains ?? []))
        XCTAssertFalse(keys.isEmpty)
        for _ in 0..<100 { XCTAssertEqual(session.trainAppearanceSetKeys, keys) }
        for _ in 0..<20 {
            try session.world.advance(ticks: 1)
            XCTAssertEqual(session.trainAppearanceSetKeys, keys)
        }
        XCTAssertEqual(session.trainAppearanceTable?.build, 1)
        // A train for the other line leaves it; one for this line does not.
        let another = try session.world.purchaseTrain(named: "Another").id
        try session.world.assignTrain(another, to: plain)
        _ = session.trainAppearanceSetKeys
        XCTAssertEqual(session.trainAppearanceTable?.build, 1)
        let added = try session.world.purchaseTrain(named: "Added").id
        try session.world.assignTrain(added, to: worn)
        XCTAssertEqual(session.trainAppearanceSetKeys[added], Map3DMTRUrbanLine.key)
        XCTAssertEqual(session.trainAppearanceTable?.build, 2)
    }

    /// The device keeps the choice by the game's row, not the save, and the
    /// launcher says what the purchases unlock, as they change.
    @MainActor
    func testTheLauncherKeepsTheChoiceByRowAndFollowsThePurchase() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TrainAppearance-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let (made, worn, _) = try playedSession()
        let day = Date(timeIntervalSince1970: 1_800_000_000), store = InMemoryTrainAppearancePreferenceStore()
        try SaveLibrary(directory: directory).save(made.world, as: .autosave, at: day)

        func launcher(_ coordinator: AppStoreIAPCoordinator?) -> GameLauncher {
            let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
            launcher.trainAppearanceStore = store
            launcher.mapUnlock = coordinator
            coordinator?.onSnapshotChange = { [weak launcher] _ in launcher?.syncSessionAirRoutes() }
            return launcher
        }
        // No paywall: everything on a blank map.
        let first = launcher(nil)
        await first.continueGame(at: day)?.value
        let session = try XCTUnwrap(first.session)
        XCTAssertNil(first.gameRow, "never saved by hand")
        XCTAssertTrue(session.trainAppearanceEntitlement.allRegionsBundleActive)
        XCTAssertNil(session.trainAppearanceRegion)
        XCTAssertEqual(session.chooseTrainAppearance("hk.metro.urban8", on: worn), .allowedCrossRegionMix)
        let row = try XCTUnwrap(first.gameRow, "the first choice gives the game its row")
        XCTAssertEqual(store.load(forSaveRow: row).snapshot.overrideID(for: worn), "hk.metro.urban8")
        XCTAssertTrue(first.autosaveCurrentGame(at: day))
        await first.savesWritten()

        // Reopened with the paywall on and nothing bought: kept, not drawn.
        let harness = makeCoordinator(paywallEnabled: true)
        await harness.coordinator.start()
        defer { harness.coordinator.stop() }
        let second = launcher(harness.coordinator)
        await second.continueGame(at: day.addingTimeInterval(86_400))?.value
        let reopened = try XCTUnwrap(second.session)
        XCTAssertEqual(reopened.trainAppearancePreferences.overrideID(for: worn), "hk.metro.urban8", "the autosave's row keeps it")
        XCTAssertEqual(reopened.trainAppearanceSetKeys, [:])
        let before = reopened.trainAppearanceRevision

        // Bought in the game: drawn at once.
        harness.client.purchaseResult = verifiedBundleTransaction(id: 9_301)
        let bought = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(bought, .purchased)
        XCTAssertGreaterThan(reopened.trainAppearanceRevision, before, "the 3D map sees it, paused too")
        XCTAssertEqual(Set(reopened.trainAppearanceSetKeys.values), [Map3DMTRUrbanLine.key])

        reopened.restoreDefaultTrainAppearance(on: worn)
        XCTAssertNil(store.rawPayload(for: "row:\(row)"), "nothing chosen, nothing kept")
        XCTAssertEqual(SavedGame.currentVersion, 131)
    }
}
