package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import io.github.a91453.railwaygame.IapRegion.HONG_KONG
import io.github.a91453.railwaygame.IapRegion.KANSAI
import io.github.a91453.railwaygame.IapRegion.KYUSHU_YAMAGUCHI
import io.github.a91453.railwaygame.IapRegion.TAIWAN
import io.github.a91453.railwaygame.TrainAppearanceFallbackReason as Reason
import io.github.a91453.railwaygame.TrainAppearanceGateVerdict as Verdict
import io.github.a91453.railwaygame.TrainAppearanceOverrideEngine as Engine
import io.github.a91453.railwaygame.TrainAppearanceOverrideRegistry as Registry

/**
 * Decision 2090: Android verification and cross-platform drift lock for
 * [TrainAppearanceOverrideEngine] and TrainAppearanceOverrideSpec.kt, the copy
 * of iOS's decisions 1654 and 1796.
 *
 * Every pure test of iOS's TrainAppearanceOverrideTests is here with the same
 * values (the StoreKit coordinator, family engine and game world are given as
 * the plain values the bridges read). The last part reads the two Swift files,
 * the Swift files their symbolic keys point at, GameCore's train types and
 * iOS's test as text, and holds the 56-entry catalogue field by field, every
 * word, constant, enum case and guardrail term to them.
 */
class TrainAppearanceOverrideEngineTest {
    // GameCore's train types the tests use (held to TrainType.swift below).
    private val typeA = TrainAppearanceTrainType("A", TrainAppearanceTrainFamily.METRO)
    private val typeC381 = TrainAppearanceTrainType("C381", TrainAppearanceTrainFamily.METRO)
    private val typeEMU800 = TrainAppearanceTrainType("EMU800", TrainAppearanceTrainFamily.RAILWAY)
    private val typeHighSpeed = TrainAppearanceTrainType("HSR", TrainAppearanceTrainFamily.HIGH_SPEED)
    private val typeMaglev = TrainAppearanceTrainType("MAGLEV", TrainAppearanceTrainFamily.SPECIAL)
    private val typeMonorail = TrainAppearanceTrainType.MONORAIL
    private val typeAlishan = TrainAppearanceTrainType.ALISHAN

    private fun target(
        line: Long,
        region: IapRegion? = TAIWAN,
        isCustom: Boolean = true,
        isFreight: Boolean = false,
        trainType: TrainAppearanceTrainType? = null,
    ) = TrainAppearanceLineTarget.of(line, region, isCustom, isFreight, trainType)

    private fun apply(
        id: String,
        to: TrainAppearanceLineTarget,
        prefs: TrainAppearancePreferenceSnapshot = TrainAppearancePreferenceSnapshot.EMPTY,
        entitlement: TrainAppearanceEntitlementContext,
        acquired: Set<String>,
    ) = Engine.applyOverride(id, to, prefs, entitlement, acquired)

    private fun bytes(text: String) = text.toByteArray(Charsets.UTF_8)

    private fun accesses(vararg origins: Pair<IapRegion, PlayRegionAccessOrigin>) = origins.map { PlayRegionAccess(it.first, it.second) }

    // 1. Registry & catalogue integrity

    @Test
    fun registryBoundariesCatalogBreakdownAndProductNameAlignment() {
        assertEquals(1654, Registry.DECISION_NUMBER)
        assertFalse(Registry.TOUCHES_GAME_CORE)
        assertNull(Registry.SAVE_FORMAT_VERSION_IMPACTED)
        assertEquals(1L, Registry.PREFERENCES_SCHEMA_VERSION)
        assertEquals(IapProductKind.ALL_REGIONS_BUNDLE, Registry.STORE_PRODUCT_KIND)
        assertTrue(Registry.userDefaultsKey().startsWith(Registry.USER_DEFAULTS_KEY_PREFIX))
        assertEquals(Registry.USER_DEFAULTS_KEY_PREFIX + "default", Registry.userDefaultsKey("  \n"))
        assertEquals(Registry.USER_DEFAULTS_KEY_PREFIX + "row:7", Registry.userDefaultsKey(" row:7 "))

        // Exact 56-entry catalogue counts across the four launch regions: 17 / 7 / 17 / 15.
        assertEquals(56, Registry.CATALOG.size)
        assertEquals(17, Registry.options(TAIWAN).size)
        assertEquals(7, Registry.options(HONG_KONG).size)
        assertEquals(17, Registry.options(KYUSHU_YAMAGUCHI).size)
        assertEquals(15, Registry.options(KANSAI).size)

        // The product name in all three languages, as the store copy names it (Japanese: 全地図解放).
        assertEquals("Unlock All Maps", Registry.STORE_PRODUCT_TITLE.english)
        assertEquals("全地圖解鎖", Registry.STORE_PRODUCT_TITLE.traditionalChinese)
        assertEquals("全地図解放", Registry.STORE_PRODUCT_TITLE.japanese)
        assertTrue("""language.text("Unlock All Maps", "全地圖解鎖")""" in swift("Sources/GamePresentation/MapUnlockCopy.swift"))
        for ((folder, name) in listOf("values" to "Unlock All Maps", "values-zh-rTW" to "全地圖解鎖", "values-ja" to "全地図解放")) {
            assertTrue(folder, name in File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings.xml").readText())
        }

        assertEquals(emptyList<String>(), Engine.catalogIntegrityIssues())
        assertEquals(emptyList<String>(), Engine.catalogIntegrityIssues(trainSetKeyExists = { it in swiftTrainSetKeys }))
    }

    @Test
    fun aBrokenCatalogIsReported() {
        val first = Registry.CATALOG[0]
        val broken = listOf(
            first,
            first.copy(displayKey = "trainAppearance.other"),
            first.copy(id = "", displayKey = ""),
            first.copy(id = "tw.pack", trainSetKey = "nowhere", title = first.title.copy(english = "JR Pack"), displayKey = "trainAppearance.tw.pack"),
        )
        assertEquals(
            listOf(
                "Duplicate option ID: tw.hsr.700t",
                "Empty option ID",
                "Empty displayKey for ",
                "Unknown Map3DTrainSet key 'nowhere' on tw.pack",
                "RealLineStock mismatch for tw.pack / thsr_sched:THSR: expected 'nowhere', got 'highSpeed'",
                "Trademark violation in tw.pack.title.en: jr",
                "Missing catalog options for region hongKong",
                "Missing catalog options for region kyushuYamaguchi",
                "Missing catalog options for region kansai",
            ),
            Engine.catalogIntegrityIssues(
                broken,
                trainSetKeyExists = { it != "nowhere" },
                realLineSetKeys = { if (it == "thsr_sched:THSR") listOf("highSpeed") else emptyList() },
            ),
        )
        assertEquals("trainAppearance.tw.hsr.700t", first.displayKey)
        assertEquals(listOf("tra:LIUJIA", "tra:SHALUN", "tra:宜蘭線", "tra:北迴線", "tra:臺東線", "tra:南迴線", "tra:屏東線"),
            Registry.option("tw.commuter.emu800")!!.allSourceRealLineIDs)
        assertEquals(listOf("x", "y"), first.copy(sourceRealLineID = "x", alternateSourceRealLineIDs = listOf("y", "x", "y")).allSourceRealLineIDs)
    }

    // 2. Free single-region gating

    @Test
    fun freeRegionAllowsSameRegionAcquiredRealLineOnCustomLine() {
        val entitlement = TrainAppearanceEntitlementContext.freeStarter(TAIWAN)
        val customLine = target(10, TAIWAN, trainType = typeC381)
        val acquired = setOf("trtc:BL")

        val option = Registry.option("tw.metro.c341")!!
        val verdict = Engine.evaluateOption(option, customLine, entitlement, acquired)
        assertEquals(Verdict.ALLOWED_SAME_REGION, verdict)
        assertTrue(verdict.isAllowed)
        assertNull(verdict.upsellProductKind)

        val applied = apply(option.id, customLine, entitlement = entitlement, acquired = acquired)
        assertTrue(applied.didApply)
        assertEquals(Verdict.ALLOWED_SAME_REGION, applied.verdict)
        assertEquals("tw.metro.c341", applied.preferences[10])

        val resolved = Engine.resolvedAppearance(customLine, applied.preferences, entitlement, acquired)
        assertEquals("tw.metro.c341", resolved.effectiveOption?.id)
        assertEquals("metroC341", resolved.effectiveTrainSetKey)
        assertEquals(Verdict.ALLOWED_SAME_REGION, resolved.verdict)
        assertFalse(resolved.usesSystemDefault)
        assertFalse(resolved.didFallbackToSystemDefault)
        assertNull(resolved.fallbackReason)
    }

    @Test
    fun freeRegionUnlocksViaAlternateSameRegionRealLine() {
        val entitlement = TrainAppearanceEntitlementContext.freeStarter(TAIWAN)
        val customLine = target(11, TAIWAN, trainType = typeEMU800)
        // The bought alternate line (`tra:宜蘭線`) unlocks `tw.commuter.emu800`.
        val applied = apply("tw.commuter.emu800", customLine, entitlement = entitlement, acquired = setOf("tra:宜蘭線"))
        assertTrue(applied.didApply)
        assertEquals(Verdict.ALLOWED_SAME_REGION, applied.verdict)
        assertEquals("emu800", applied.appliedOption?.trainSetKey)
    }

    @Test
    fun freeRegionRejectsUnacquiredSameRegionRealLine() {
        val entitlement = TrainAppearanceEntitlementContext.freeStarter(TAIWAN)
        val customLine = target(12, TAIWAN, trainType = typeC381)
        val applied = apply("tw.metro.c381", customLine, entitlement = entitlement, acquired = setOf("trtc:BL"))
        assertFalse(applied.didApply)
        assertEquals(Verdict.LOCKED_REQUIRES_REAL_LINE_ACQUISITION, applied.verdict)
        assertTrue(applied.verdict.isLocked)
        assertNull(applied.verdict.upsellProductKind)
        assertEquals(TrainAppearancePreferenceSnapshot.EMPTY, applied.preferences)
    }

    @Test
    fun freeRegionRejectsCrossRegionAndSandboxOrRovaniemiOptions() {
        val entitlement = TrainAppearanceEntitlementContext.freeStarter(TAIWAN)
        val taiwanLine = target(13, TAIWAN, trainType = typeA)
        val sandboxOrRovaniemiLine = target(14, null, trainType = typeA)
        val acquired = setOf("trtc:BL", "osakametro:M", "hkmtr:AEL")

        val kansai = apply("kansai.subway.series30000", taiwanLine, entitlement = entitlement, acquired = acquired)
        assertFalse(kansai.didApply)
        assertEquals(Verdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE, kansai.verdict)
        assertEquals(IapProductKind.ALL_REGIONS_BUNDLE, kansai.verdict.upsellProductKind)
        assertEquals(TrainAppearancePreferenceSnapshot.EMPTY, kansai.preferences)

        val hk = apply("hk.airport.express8", taiwanLine, entitlement = entitlement, acquired = acquired)
        assertFalse(hk.didApply)
        assertEquals(Verdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE, hk.verdict)
        assertEquals(TrainAppearancePreferenceSnapshot.EMPTY, hk.preferences)

        // Free tier on sandbox or Rovaniemi (no region) requires Unlock All Maps.
        val sandbox = apply("tw.metro.c341", sandboxOrRovaniemiLine, entitlement = entitlement, acquired = acquired)
        assertFalse(sandbox.didApply)
        assertEquals(Verdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE, sandbox.verdict)
        assertEquals(IapProductKind.ALL_REGIONS_BUNDLE, sandbox.verdict.upsellProductKind)
    }

    @Test
    fun unselectedFirstLaunchCannotApplyRegionalOverrides() {
        val applied = apply(
            "tw.metro.c341", target(15, TAIWAN, trainType = typeC381),
            entitlement = TrainAppearanceEntitlementContext.UNSELECTED_FIRST_LAUNCH, acquired = setOf("trtc:BL"),
        )
        assertFalse(applied.didApply)
        assertEquals(Verdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE, applied.verdict)
    }

    // 3. All-regions bundle cross-region mixing (no acquisition required)

    @Test
    fun allRegionsBundleAllowsSameRegionCrossRegionSandboxAndRovaniemiWithoutAcquisition() {
        val entitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(TAIWAN)
        val taiwanMetroLine = target(20, TAIWAN, trainType = typeA)
        val taiwanHSRLine = target(21, TAIWAN, trainType = typeHighSpeed)
        val sandboxOrRovaniemiLine = target(22, null, trainType = typeA)
        val taiwanSameRegionLine = target(23, TAIWAN, trainType = typeA)
        val acquired = emptySet<String>()

        val mix1 = apply("kansai.subway.series30000", taiwanMetroLine, entitlement = entitlement, acquired = acquired)
        assertTrue(mix1.didApply)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, mix1.verdict)
        assertEquals("osakaMetro30000", mix1.appliedOption?.trainSetKey)

        val mix2 = apply("kyushu.hsr.n700_8", taiwanHSRLine, mix1.preferences, entitlement, acquired)
        assertTrue(mix2.didApply)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, mix2.verdict)
        assertEquals("kyushuN700", mix2.appliedOption?.trainSetKey)

        val mix3 = apply("hk.airport.express8", sandboxOrRovaniemiLine, mix2.preferences, entitlement, acquired)
        assertTrue(mix3.didApply)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, mix3.verdict)

        val sameRegion = apply("tw.metro.c381", taiwanSameRegionLine, mix3.preferences, entitlement, acquired)
        assertTrue(sameRegion.didApply)
        assertEquals(Verdict.ALLOWED_SAME_REGION, sameRegion.verdict)
        assertEquals(4, sameRegion.preferences.count)

        val hankyu = apply("kansai.interurban.series2300", taiwanMetroLine, entitlement = entitlement, acquired = setOf("trtc:BL"))
        assertTrue(hankyu.didApply)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, hankyu.verdict)
        assertNull(hankyu.verdict.upsellProductKind)
    }

    // 4. The store coordinator bridge

    @Test
    fun coordinatorBridgePaywallDisabledLegacyFreeAccessLockedStarterAndFamily() {
        // 1. Paywall off: treated as all regions unlocked.
        val offContext = TrainAppearanceEntitlementContext.fromCoordinator(
            TrainAppearanceCoordinatorView(
                isPaywallActive = false, unlockOrigin = TrainAppearanceUnlockOrigin.LOCKED,
                regions = IapRegion.entries.map { PlayRegionAccess(it, PlayRegionAccessOrigin.PAYWALL_DISABLED) },
                starterRegion = null, revokedRegions = emptyList(),
            ),
        )
        assertTrue(offContext.allRegionsBundleActive)
        assertEquals(IapRegion.entries, offContext.entitledRegions)
        assertFalse(offContext.hasRevocation)
        val offApply = apply("kansai.subway.series30000", target(101, null, trainType = typeA), entitlement = offContext, acquired = emptySet())
        assertTrue(offApply.didApply)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, offApply.verdict)

        // 2. Legacy free access: all regions unlocked.
        val locked = accesses(TAIWAN to PlayRegionAccessOrigin.LOCKED, HONG_KONG to PlayRegionAccessOrigin.LOCKED,
            KYUSHU_YAMAGUCHI to PlayRegionAccessOrigin.LOCKED, KANSAI to PlayRegionAccessOrigin.LOCKED)
        val legacyContext = TrainAppearanceEntitlementContext.fromCoordinator(
            TrainAppearanceCoordinatorView(true, TrainAppearanceUnlockOrigin.LEGACY_FREE_ACCESS, locked, null, emptyList()),
        )
        assertTrue(legacyContext.allRegionsBundleActive)
        assertEquals(IapRegion.entries, legacyContext.entitledRegions)
        assertFalse(legacyContext.hasRevocation)

        // 3. Locked with the Taiwan free starter: only Taiwan, no bundle.
        val starter = accesses(TAIWAN to PlayRegionAccessOrigin.FREE_STARTER, HONG_KONG to PlayRegionAccessOrigin.LOCKED,
            KYUSHU_YAMAGUCHI to PlayRegionAccessOrigin.LOCKED, KANSAI to PlayRegionAccessOrigin.LOCKED)
        val lockedContext = TrainAppearanceEntitlementContext.fromCoordinator(
            TrainAppearanceCoordinatorView(true, TrainAppearanceUnlockOrigin.LOCKED, starter, TAIWAN, emptyList()),
        )
        assertFalse(lockedContext.allRegionsBundleActive)
        assertEquals(listOf(TAIWAN), lockedContext.entitledRegions)
        assertEquals(TAIWAN, lockedContext.starterRegion)
        assertFalse(lockedContext.hasRevocation)

        // 4. A family-shared bundle: all regions unlocked.
        val familyContext = TrainAppearanceEntitlementContext.fromCoordinator(
            TrainAppearanceCoordinatorView(true, TrainAppearanceUnlockOrigin.FAMILY_SHARED,
                IapRegion.entries.map { PlayRegionAccess(it, PlayRegionAccessOrigin.FAMILY_SHARED_BUNDLE) }, null, emptyList()),
        )
        assertTrue(familyContext.allRegionsBundleActive)
        assertEquals(IapRegion.entries, familyContext.entitledRegions)
        assertFalse(familyContext.hasRevocation)
    }

    @Test
    fun coordinatorUnreachableStoreKeepsCachedEntitlementAndResolvedAppearance() {
        val purchased = TrainAppearanceCoordinatorView(true, TrainAppearanceUnlockOrigin.PURCHASED,
            IapRegion.entries.map { PlayRegionAccess(it, PlayRegionAccessOrigin.PURCHASED_BUNDLE) }, null, emptyList())
        val activeContext = TrainAppearanceEntitlementContext.fromCoordinator(purchased)
        assertTrue(activeContext.allRegionsBundleActive)
        val taiwanLine = target(110, TAIWAN, trainType = typeA)
        val applied = apply("kansai.subway.series30000", taiwanLine, entitlement = activeContext, acquired = emptySet())
        assertTrue(applied.didApply)
        val before = Engine.resolvedAppearance(taiwanLine, applied.preferences, activeContext, emptySet())
        assertEquals("kansai.subway.series30000", before.effectiveOption?.id)
        // The store unreachable: the cached access stands, so the same view and the same appearance.
        val offlineContext = TrainAppearanceEntitlementContext.fromCoordinator(purchased.copy())
        assertTrue(offlineContext.allRegionsBundleActive)
        assertEquals(before, Engine.resolvedAppearance(taiwanLine, applied.preferences, offlineContext, emptySet()))
    }

    @Test
    fun coordinatorRefundOnNonFreeExistingSaveRevertsDisplayWithoutMutatingBytesAndRestoresOnRepurchase() {
        val bought = TrainAppearanceCoordinatorView(true, TrainAppearanceUnlockOrigin.PURCHASED,
            IapRegion.entries.map { PlayRegionAccess(it, PlayRegionAccessOrigin.PURCHASED_BUNDLE) }, TAIWAN, emptyList())
        val boughtContext = TrainAppearanceEntitlementContext.fromCoordinator(bought)
        assertTrue(boughtContext.allRegionsBundleActive)

        val kansaiLine = target(120, KANSAI, trainType = typeA)
        val applied = apply("kansai.subway.series30000", kansaiLine, entitlement = boughtContext, acquired = setOf("osakametro:M"))
        assertTrue(applied.didApply)
        val originalBytes = TrainAppearancePreferenceCodec.encode(applied.preferences)

        // Refunded: Kansai's existing save stays openable (4A) but cannot start a new game.
        val refunded = accesses(TAIWAN to PlayRegionAccessOrigin.FREE_STARTER,
            HONG_KONG to PlayRegionAccessOrigin.REVOKED_EXISTING_SAVES_ONLY,
            KYUSHU_YAMAGUCHI to PlayRegionAccessOrigin.REVOKED_EXISTING_SAVES_ONLY,
            KANSAI to PlayRegionAccessOrigin.REVOKED_EXISTING_SAVES_ONLY)
        val kansaiAccess = refunded.first { it.region == KANSAI }
        assertFalse(kansaiAccess.canStartNewGame)
        assertTrue(kansaiAccess.canOpenExistingSave)
        val revokedContext = TrainAppearanceEntitlementContext.fromCoordinator(
            TrainAppearanceCoordinatorView(true, TrainAppearanceUnlockOrigin.LOCKED, refunded, TAIWAN, listOf(HONG_KONG, KYUSHU_YAMAGUCHI, KANSAI)),
        )
        assertFalse(revokedContext.allRegionsBundleActive)
        assertEquals(listOf(TAIWAN), revokedContext.entitledRegions)
        assertTrue(revokedContext.hasRevocation)

        val revokedResolution = Engine.resolvedAppearance(kansaiLine, applied.preferences, revokedContext, setOf("osakametro:M"))
        assertNull(revokedResolution.effectiveOption)
        assertNull(revokedResolution.effectiveTrainSetKey)
        assertTrue(revokedResolution.usesSystemDefault)
        assertEquals(Verdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION, revokedResolution.verdict)
        assertEquals(Reason.ENTITLEMENT_REVOKED_OR_DOWNGRADED, revokedResolution.fallbackReason)

        val audited = Engine.sanitizedPreferences(applied.preferences, mapOf(kansaiLine.lineID to kansaiLine), revokedContext, setOf("osakametro:M"))
        assertFalse(audited.didModifyPreferences)
        assertTrue(originalBytes.contentEquals(TrainAppearancePreferenceCodec.encode(audited.preferences)))

        // Bought again: the override comes back verbatim from the untouched record.
        val restoredContext = TrainAppearanceEntitlementContext.fromCoordinator(bought)
        val restored = Engine.resolvedAppearance(kansaiLine, audited.preferences, restoredContext, setOf("osakametro:M"))
        assertEquals("kansai.subway.series30000", restored.effectiveOption?.id)
        assertEquals("osakaMetro30000", restored.effectiveTrainSetKey)
        assertEquals(Verdict.ALLOWED_SAME_REGION, restored.verdict)
        assertNull(restored.fallbackReason)
    }

    // 5. Train class, freight & non-custom line compatibility

    @Test
    fun compatibilityRulesBlockMismatchedClassesFreightAndAcquiredRealLines() {
        val entitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(TAIWAN)
        val acquired = emptySet<String>()

        val hsrOnMetro = apply("tw.hsr.700t", target(30, TAIWAN, trainType = typeA), entitlement = entitlement, acquired = acquired)
        assertEquals(Verdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE, hsrOnMetro.verdict)
        assertNull(hsrOnMetro.verdict.upsellProductKind)

        val monorailOnMaglev = apply("kyushu.monorail.straddle4", target(31, KYUSHU_YAMAGUCHI, trainType = typeMaglev), entitlement = entitlement, acquired = acquired)
        assertEquals(Verdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE, monorailOnMaglev.verdict)
        val monorailOnMonorail = apply("kyushu.monorail.straddle4", target(31, KYUSHU_YAMAGUCHI, trainType = typeMonorail), entitlement = entitlement, acquired = acquired)
        assertTrue(monorailOnMonorail.didApply)
        assertEquals(Verdict.ALLOWED_SAME_REGION, monorailOnMonorail.verdict)

        val mountainOnEMU800 = apply("tw.mountain.narrow762", target(32, TAIWAN, trainType = typeEMU800), entitlement = entitlement, acquired = acquired)
        assertEquals(Verdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE, mountainOnEMU800.verdict)
        val mountainOnAlishan = apply("tw.mountain.narrow762", target(32, TAIWAN, trainType = typeAlishan), entitlement = entitlement, acquired = acquired)
        assertTrue(mountainOnAlishan.didApply)
        // Decision 2450: the forest railway's two trains, on its bought line as on one laid by hand.
        for (id in listOf("tw.mountain.narrow762", "tw.mountain.evi762")) {
            val onBoughtForestRailway = apply(id, target(35, TAIWAN, isCustom = false, trainType = typeAlishan), entitlement = entitlement, acquired = acquired)
            assertTrue(id, onBoughtForestRailway.didApply)
        }

        val onFreight = apply("tw.metro.c341", target(33, TAIWAN, isCustom = true, isFreight = true, trainType = typeA), entitlement = entitlement, acquired = acquired)
        assertEquals(Verdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE, onFreight.verdict)
        val onAcquiredRealLine = apply("tw.metro.c341", target(34, TAIWAN, isCustom = false, trainType = typeA), entitlement = entitlement, acquired = acquired)
        assertEquals(Verdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE, onAcquiredRealLine.verdict)

        // The rule's own convenience form and its normalized lists.
        assertTrue(TrainAppearanceCompatibilityRule.MONORAIL_ONLY.isCompatible(typeMonorail))
        assertFalse(TrainAppearanceCompatibilityRule.MONORAIL_ONLY.isCompatible(null))
        assertFalse(TrainAppearanceCompatibilityRule.RAILWAY_ONLY.isCompatible(null, isFreightLine = true))
        assertFalse(TrainAppearanceCompatibilityRule.RAILWAY_ONLY.isCompatible(null, isCustomLine = false))
        assertTrue(TrainAppearanceCompatibilityRule.RAILWAY_ONLY.isCompatible(null))
        val messy = TrainAppearanceCompatibilityRule(
            listOf(TrainAppearanceTrainClass.STANDARD_CAR, TrainAppearanceTrainClass.METRO, TrainAppearanceTrainClass.METRO), listOf("B", "A", "B"),
        )
        assertEquals(listOf(TrainAppearanceTrainClass.METRO, TrainAppearanceTrainClass.STANDARD_CAR), messy.allowedClasses)
        assertEquals(listOf("A", "B"), messy.allowedTrainTypeCodes)
        assertEquals(TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL, TrainAppearanceCompatibilityRule(
            listOf(TrainAppearanceTrainClass.STANDARD_CAR, TrainAppearanceTrainClass.METRO),
        ))
    }

    // 6. Non-destructive revocation, Family Sharing exit & pruning

    @Test
    fun iapBundleRevocationFallsBackWithoutDeletingPreferencesAndRestoresOnRepurchase() {
        val claimed = IapEntitlementEngine.claimStarter(TAIWAN, IapLedger())
        val activeLedger = claimed.ledger.copy(
            events = claimed.ledger.events + IapTransactionEvent(9001, 1000, IapProduct.BUNDLE, IapTransactionState.VERIFIED_ACTIVE),
        )
        val activeContext = TrainAppearanceEntitlementContext.fromSnapshot(IapEntitlementEngine.snapshot(activeLedger))
        assertTrue(activeContext.allRegionsBundleActive)

        val acquired = setOf("trtc:BL")
        val line1 = target(1, TAIWAN, trainType = typeC381)
        val line2 = target(2, TAIWAN, trainType = typeA)
        val line3 = target(3, TAIWAN, trainType = typeA)
        val targets = mapOf(line1.lineID to line1, line2.lineID to line2, line3.lineID to line3)

        var prefs = TrainAppearancePreferenceSnapshot.EMPTY
        prefs = apply("tw.metro.c341", line1, prefs, activeContext, acquired).preferences
        prefs = apply("kansai.subway.series30000", line2, prefs, activeContext, acquired).preferences
        prefs = apply("hk.airport.express8", line3, prefs, activeContext, acquired).preferences
        assertEquals(3, prefs.count)
        val bytesBeforeRevocation = TrainAppearancePreferenceCodec.encode(prefs)

        val revokedLedger = activeLedger.copy(
            events = activeLedger.events + IapTransactionEvent(9001, 1000, IapProduct.BUNDLE, IapTransactionState.REVOKED_REFUNDED),
        )
        val revokedContext = TrainAppearanceEntitlementContext.fromSnapshot(IapEntitlementEngine.snapshot(revokedLedger))
        assertFalse(revokedContext.allRegionsBundleActive)
        assertEquals(listOf(TAIWAN), revokedContext.entitledRegions)
        assertTrue(revokedContext.hasRevocation)

        val r1 = Engine.resolvedAppearance(line1, prefs, revokedContext, acquired)
        assertEquals("tw.metro.c341", r1.effectiveOption?.id)
        assertEquals(Verdict.ALLOWED_SAME_REGION, r1.verdict)
        assertFalse(r1.didFallbackToSystemDefault)

        val r2 = Engine.resolvedAppearance(line2, prefs, revokedContext, acquired)
        assertNull(r2.effectiveOption)
        assertNull(r2.effectiveTrainSetKey)
        assertTrue(r2.usesSystemDefault)
        assertTrue(r2.didFallbackToSystemDefault)
        assertEquals(Verdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION, r2.verdict)
        assertEquals(Reason.ENTITLEMENT_REVOKED_OR_DOWNGRADED, r2.fallbackReason)

        val sanitized = Engine.sanitizedPreferences(prefs, targets, revokedContext, acquired)
        assertFalse(sanitized.didModifyPreferences)
        assertEquals(emptyList<String>(), sanitized.removedLineKeys)
        assertEquals(prefs, sanitized.preferences)
        assertTrue(bytesBeforeRevocation.contentEquals(TrainAppearancePreferenceCodec.encode(sanitized.preferences)))
        assertEquals(listOf(1L, 2L, 3L), sanitized.preservedLineIDs)
        assertEquals(2, sanitized.revertedEntries.size)
        assertTrue(sanitized.revertedEntries.all { it.reason == Reason.ENTITLEMENT_REVOKED_OR_DOWNGRADED })

        val regionSanitized = Engine.sanitizedPreferences(prefs, TAIWAN, revokedContext, acquired)
        assertFalse(regionSanitized.didModifyPreferences)
        assertEquals(prefs, regionSanitized.preferences)
        assertEquals(2, regionSanitized.revertedEntries.size)

        val r2Restored = Engine.resolvedAppearance(line2, sanitized.preferences, activeContext, acquired)
        val r3Restored = Engine.resolvedAppearance(line3, sanitized.preferences, activeContext, acquired)
        assertEquals("kansai.subway.series30000", r2Restored.effectiveOption?.id)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, r2Restored.verdict)
        assertEquals("hk.airport.express8", r3Restored.effectiveOption?.id)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, r3Restored.verdict)
    }

    @Test
    fun familySharingExitFallsBackWithoutDeletingPreferencesAndRestoresWhenRegained() {
        val family = TrainAppearanceFamilyOrigin.FAMILY_SHARED
        val pick = TrainAppearanceFamilyOrigin.FREE_STARTER_PICK
        val playable = TrainAppearanceFamilyRegionStatus.PLAYABLE
        // What the family engine reports with the shared bundle, then after leaving the family.
        val active = TrainAppearanceFamilyRevocationView(
            listOf(
                TrainAppearanceFamilyRegionState(TAIWAN, playable, listOf(family, pick)),
                TrainAppearanceFamilyRegionState(HONG_KONG, playable, listOf(family)),
                TrainAppearanceFamilyRegionState(KYUSHU_YAMAGUCHI, playable, listOf(family)),
                TrainAppearanceFamilyRegionState(KANSAI, playable, listOf(family)),
            ),
            pickHolder = TAIWAN, revokedCount = 0,
        )
        val activeEntitlement = TrainAppearanceEntitlementContext.fromFamilyRevocation(active)
        assertTrue(activeEntitlement.allRegionsBundleActive)

        val acquired = setOf("trtc:BL")
        val twLine = target(40, TAIWAN, trainType = typeA)
        val mixLine = target(41, TAIWAN, trainType = typeA)
        var prefs = TrainAppearancePreferenceSnapshot.EMPTY
        prefs = apply("tw.metro.c341", twLine, prefs, activeEntitlement, acquired).preferences
        prefs = apply("kansai.interurban.series2300", mixLine, prefs, activeEntitlement, acquired).preferences
        assertEquals(2, prefs.count)

        val exited = TrainAppearanceFamilyRevocationView(
            listOf(
                TrainAppearanceFamilyRegionState(TAIWAN, playable, listOf(pick)),
                TrainAppearanceFamilyRegionState(HONG_KONG, TrainAppearanceFamilyRegionStatus.LOCKED, emptyList()),
                TrainAppearanceFamilyRegionState(KYUSHU_YAMAGUCHI, TrainAppearanceFamilyRegionStatus.LOCKED, emptyList()),
                TrainAppearanceFamilyRegionState(KANSAI, TrainAppearanceFamilyRegionStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, listOf(family)),
            ),
            pickHolder = TAIWAN, revokedCount = 1,
        )
        val exitedEntitlement = TrainAppearanceEntitlementContext.fromFamilyRevocation(exited)
        assertFalse(exitedEntitlement.allRegionsBundleActive)
        assertEquals(listOf(TAIWAN), exitedEntitlement.entitledRegions)
        assertTrue(exitedEntitlement.hasRevocation)

        val sanitized = Engine.sanitizedPreferences(prefs, mapOf(twLine.lineID to twLine, mixLine.lineID to mixLine), exitedEntitlement, acquired)
        assertFalse(sanitized.didModifyPreferences)
        assertEquals(prefs, sanitized.preferences)
        assertEquals(listOf(40L, 41L), sanitized.preservedLineIDs)
        assertEquals(listOf<Long?>(41L), sanitized.revertedEntries.map { it.lineID })
        assertEquals(Reason.ENTITLEMENT_REVOKED_OR_DOWNGRADED, sanitized.revertedEntries.first().reason)

        val recovered = Engine.resolvedAppearance(mixLine, sanitized.preferences, activeEntitlement, acquired)
        assertEquals("kansai.interurban.series2300", recovered.effectiveOption?.id)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, recovered.verdict)

        // A promotional grant of every region also counts as the unlock; one region short does not.
        val promo = active.copy(regions = active.regions.map { it.copy(origins = listOf(TrainAppearanceFamilyOrigin.PROMO_OR_TEST_FLIGHT)) })
        assertTrue(TrainAppearanceEntitlementContext.fromFamilyRevocation(promo).allRegionsBundleActive)
        val short = active.copy(regions = active.regions.dropLast(1))
        assertFalse(TrainAppearanceEntitlementContext.fromFamilyRevocation(short).allRegionsBundleActive)
        assertEquals(listOf(TAIWAN, HONG_KONG, KYUSHU_YAMAGUCHI), TrainAppearanceEntitlementContext.fromFamilyRevocation(short).entitledRegions)
    }

    @Test
    fun prunedPreferencesAndNonDestructiveFallbackForRetiredUnknownIncompatibleAndDeletedLines() {
        val acquired = setOf("hkmtr:AEL", "trtc:BL")
        val hkLine = target(50, HONG_KONG, trainType = typeA)
        val twOverrideOnHKLine = target(51, HONG_KONG, trainType = typeA)
        val retiredLine = target(52, HONG_KONG, trainType = typeA)
        val unacquiredLine = target(53, HONG_KONG, trainType = typeA)
        val changedTypeLine = target(54, HONG_KONG, trainType = typeHighSpeed)

        val hkStarter = TrainAppearanceEntitlementContext.freeStarter(HONG_KONG)
        val rawPrefs = TrainAppearancePreferenceSnapshot(
            overridesByLineKey = mapOf(
                "50" to "hk.airport.express8",
                "51" to "tw.metro.c341",
                "52" to "retired.legacy.train.v0",
                "53" to "hk.metro.urban8",
                "54" to "hk.airport.express8",
                "99" to "hk.airport.express8",
                "bad-key" to "hk.airport.express8",
            ),
        )
        val targets = listOf(hkLine, twOverrideOnHKLine, retiredLine, unacquiredLine, changedTypeLine).associateBy { it.lineID }

        val pruned = Engine.prunedPreferencesForLineIDs(rawPrefs, targets.keys)
        assertNull(pruned.overridesByLineKey["99"])
        assertEquals("hk.airport.express8", pruned.overridesByLineKey["50"])
        assertEquals("tw.metro.c341", pruned.overridesByLineKey["51"])
        assertEquals("retired.legacy.train.v0", pruned.overridesByLineKey["52"])
        assertEquals("hk.metro.urban8", pruned.overridesByLineKey["53"])
        assertEquals("hk.airport.express8", pruned.overridesByLineKey["54"])
        assertEquals("hk.airport.express8", pruned.overridesByLineKey["bad-key"])

        val sanitized = Engine.sanitizedPreferences(rawPrefs, targets, hkStarter, acquired)
        assertTrue(sanitized.didModifyPreferences)
        assertEquals(listOf("99"), sanitized.removedLineKeys)
        assertEquals(pruned, sanitized.preferences)
        assertEquals(listOf(50L, 51L, 52L, 53L, 54L), sanitized.preservedLineIDs)

        val reasonsByKey = sanitized.revertedEntries.associate { it.lineKey to it.reason }
        assertEquals(Reason.CROSS_REGION_REQUIRES_ALL_REGIONS_BUNDLE, reasonsByKey["51"])
        assertEquals(Reason.UNKNOWN_OR_RETIRED_APPEARANCE_ID, reasonsByKey["52"])
        assertEquals(Reason.SOURCE_REAL_LINE_NOT_ACQUIRED, reasonsByKey["53"])
        assertEquals(Reason.INCOMPATIBLE_LINE_OR_TRAIN_TYPE, reasonsByKey["54"])
        assertEquals(Reason.LINE_NOT_FOUND, reasonsByKey["99"])
        assertEquals(Reason.INVALID_LINE_KEY, reasonsByKey["bad-key"])
        // In Swift's order: the keys sorted.
        assertEquals(listOf("51", "52", "53", "54", "99", "bad-key"), sanitized.revertedEntries.map { it.lineKey })

        // The region-only audit keeps every entry, and reads no line's class.
        val regionOnly = Engine.sanitizedPreferences(rawPrefs, HONG_KONG, hkStarter, acquired)
        assertEquals(rawPrefs, regionOnly.preferences)
        assertEquals(emptyList<String>(), regionOnly.removedLineKeys)
        assertEquals(listOf(50L, 51L, 52L, 53L, 54L, 99L), regionOnly.preservedLineIDs)
        assertEquals(
            listOf("51" to Reason.CROSS_REGION_REQUIRES_ALL_REGIONS_BUNDLE, "52" to Reason.UNKNOWN_OR_RETIRED_APPEARANCE_ID,
                "53" to Reason.SOURCE_REAL_LINE_NOT_ACQUIRED, "bad-key" to Reason.INVALID_LINE_KEY),
            regionOnly.revertedEntries.map { it.lineKey to it.reason },
        )

        val restoredTypeLine = target(54, HONG_KONG, trainType = typeA)
        val restored = Engine.resolvedAppearance(restoredTypeLine, pruned, hkStarter, acquired)
        assertEquals("hk.airport.express8", restored.effectiveOption?.id)
        assertEquals(Verdict.ALLOWED_SAME_REGION, restored.verdict)

        val unknownApply = apply("does.not.exist", hkLine, pruned, hkStarter, acquired)
        assertFalse(unknownApply.didApply)
        assertEquals(Verdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION, unknownApply.verdict)
        assertEquals(pruned, unknownApply.preferences)
    }

    // 7. Menu snapshot query API

    @Test
    fun menuSnapshotOrderingAvailabilityAndUpsellSignal() {
        val customLine = target(60, TAIWAN, trainType = typeA)
        val acquired = setOf("trtc:BL")
        val freeEntitlement = TrainAppearanceEntitlementContext.freeStarter(TAIWAN)
        val prefs = TrainAppearancePreferenceSnapshot.EMPTY.settingOverride("tw.metro.c341", 60)

        val freeMenu = Engine.menuSnapshot(customLine, prefs, freeEntitlement, acquired)
        assertEquals(listOf("tw.metro.c341"), freeMenu.availableOptions.map { it.id })
        assertTrue(freeMenu.availableOptions.first().isSelected)
        assertTrue(freeMenu.showsAllRegionsUpsell)
        assertEquals(Registry.STORE_PRODUCT_TITLE, freeMenu.storeUpsellProductTitle)

        val firstTaiwanCount = Registry.options(TAIWAN).size
        assertTrue(freeMenu.allOptions.take(firstTaiwanCount).all { it.option.region == TAIWAN })

        val bundleEntitlement = TrainAppearanceEntitlementContext.allRegionsUnlocked(TAIWAN)
        val bundleMenu = Engine.menuSnapshot(customLine, prefs, bundleEntitlement, emptySet())
        val expectedCompatibleCount = Registry.CATALOG.count { it.compatibility.isCompatible(customLine) }
        assertEquals(expectedCompatibleCount, bundleMenu.availableOptions.size)
        assertEquals(expectedCompatibleCount, bundleMenu.compatibleOptions.size)
        assertFalse(bundleMenu.showsAllRegionsUpsell)
        assertTrue(bundleMenu.lockedOptions.all { it.verdict == Verdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE })
        assertEquals(Verdict.ALLOWED_SAME_REGION, bundleMenu.availableOptions.first { it.option.region == TAIWAN }.verdict)
        assertEquals(Verdict.ALLOWED_CROSS_REGION_MIX, bundleMenu.availableOptions.first { it.option.region == KANSAI }.verdict)
        assertEquals(expectedCompatibleCount, Engine.availableOptions(customLine, bundleEntitlement, emptySet()).size)
        assertEquals(Registry.CATALOG.size - expectedCompatibleCount, Engine.lockedOptions(customLine, bundleEntitlement, emptySet()).size)

        // Decision 1834: the rows by region, this map's first, in the same order.
        assertEquals(TAIWAN, freeMenu.regionGroups.first().region)
        assertEquals(freeMenu.compatibleOptions.map { it.id }, freeMenu.regionGroups.flatMap { it.entries }.map { it.id })
        assertTrue(freeMenu.compatibleOptions.all { !it.isSelectable || it.id == "tw.metro.c341" })
        assertTrue(freeMenu.compatibleOptions.all { it.statusText(JAPANESE).isNotEmpty() })
        val kansaiMenu = Engine.menuSnapshot(target(61, KANSAI, trainType = typeA), TrainAppearancePreferenceSnapshot.EMPTY, bundleEntitlement, emptySet())
        assertEquals(listOf(KANSAI, TAIWAN, HONG_KONG, KYUSHU_YAMAGUCHI), kansaiMenu.regionGroups.map { it.region })
        val noRegion = Engine.menuSnapshot(target(62, null, trainType = typeA), TrainAppearancePreferenceSnapshot.EMPTY, bundleEntitlement, emptySet())
        assertEquals(listOf(TAIWAN, HONG_KONG, KYUSHU_YAMAGUCHI, KANSAI), noRegion.regionGroups.map { it.region })
        // A catalogue other than the built-in one is ordered the same way, by search.
        val copy = Registry.CATALOG.toList()
        assertEquals(kansaiMenu.allOptions.map { it.id },
            Engine.menuSnapshot(target(61, KANSAI, trainType = typeA), TrainAppearancePreferenceSnapshot.EMPTY, bundleEntitlement, emptySet(), copy).allOptions.map { it.id })
    }

    // 8. Preference codec, corrupt recovery & future schema read-only guard

    @Test
    fun preferenceCodecRoundTripCorruptJSONAndReadOnlyFutureSchemaGuard() {
        val snapshot = TrainAppearancePreferenceSnapshot.EMPTY
            .settingOverride("tw.metro.c341", 7)
            .settingOverride("kansai.subway.series30000", 12)

        val encoded = TrainAppearancePreferenceCodec.encode(snapshot)
        val decoded = TrainAppearancePreferenceCodec.decode(encoded)
        assertEquals(TrainAppearancePreferenceLoadStatus.Loaded, decoded.status)
        assertFalse(decoded.didRecoverWithFallback)
        assertFalse(decoded.isReadOnly)
        assertTrue(decoded.allowsWriteBack)
        assertEquals(snapshot, decoded.snapshot)

        val clearedOne = Engine.clearOverride(7, decoded.snapshot)
        assertNull(clearedOne[7])
        assertEquals("kansai.subway.series30000", clearedOne[12])

        val emptyResult = TrainAppearancePreferenceCodec.decode(ByteArray(0))
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, emptyResult.status)
        assertEquals(TrainAppearancePreferenceSnapshot.EMPTY, emptyResult.snapshot)
        assertFalse(emptyResult.didRecoverWithFallback)
        assertFalse(emptyResult.isReadOnly)

        val corrupt = TrainAppearancePreferenceCodec.decode(bytes("{not valid json!!!"))
        assertEquals(TrainAppearancePreferenceLoadStatus.RecoveredCorruptPayload, corrupt.status)
        assertTrue(corrupt.didRecoverWithFallback)
        assertFalse(corrupt.isReadOnly)
        assertEquals(TrainAppearancePreferenceSnapshot.EMPTY, corrupt.snapshot)

        val oldResult = TrainAppearancePreferenceCodec.decode(bytes("""{"schemaVersion":0,"overridesByLineKey":{"1":"tw.metro.c341"}}"""))
        assertEquals(TrainAppearancePreferenceLoadStatus.RecoveredUnsupportedSchemaVersion(0), oldResult.status)
        assertTrue(oldResult.didRecoverWithFallback)
        assertFalse(oldResult.isReadOnly)
        assertEquals(TrainAppearancePreferenceSnapshot.EMPTY, oldResult.snapshot)

        val futureJSON = bytes("""{"schemaVersion":99,"overridesByLineKey":{"1":"tw.metro.c341"},"extraField":true}""")
        val futureResult = TrainAppearancePreferenceCodec.decode(futureJSON)
        assertEquals(TrainAppearancePreferenceLoadStatus.UnsupportedFutureSchemaVersion(99), futureResult.status)
        assertTrue(futureResult.isReadOnly)
        assertFalse(futureResult.allowsWriteBack)
        assertFalse(futureResult.didRecoverWithFallback)
        assertEquals(99L, futureResult.snapshot.schemaVersion)
        assertNotEquals(TrainAppearancePreferenceSnapshot.EMPTY, futureResult.snapshot)
        assertTrue(futureResult.snapshot.isEmpty)
        assertTrue(futureJSON.contentEquals(futureResult.rawPayloadData))

        val futureRedesignJSON = bytes("""{"schemaVersion":2,"entries":[{"line":1,"look":"tw.metro.c341"}]}""")
        val futureRedesign = TrainAppearancePreferenceCodec.decode(futureRedesignJSON)
        assertEquals(TrainAppearancePreferenceLoadStatus.UnsupportedFutureSchemaVersion(2), futureRedesign.status)
        assertTrue(futureRedesign.isReadOnly)
        assertTrue(futureRedesignJSON.contentEquals(futureRedesign.rawPayloadData))

        try {
            TrainAppearancePreferenceCodec.encode(futureResult.snapshot)
            fail("a future schema must not be written")
        } catch (error: TrainAppearancePreferenceCodecError) {
            assertEquals(TrainAppearancePreferenceCodecError.UnsupportedFutureSchemaVersion(99), error)
        }

        val mixed = TrainAppearancePreferenceCodec.decode(
            bytes("""{"schemaVersion":1,"overridesByLineKey":{"4":"tw.metro.c341","abc":"tw.metro.c381","5":"   "}}"""),
        )
        assertEquals(TrainAppearancePreferenceLoadStatus.Loaded, mixed.status)
        assertEquals(mapOf(4L to "tw.metro.c341"), mixed.snapshot.overridesByLineID)
        assertEquals("tw.metro.c381", mixed.snapshot.overridesByLineKey["abc"])
        assertNull(mixed.snapshot.overridesByLineKey["5"])
    }

    @Test
    fun theCodecWritesAndReadsWhatSwiftsJSONDoes() {
        // Swift 6.4.4's JSONEncoder with sorted keys, run on this snapshot, wrote these bytes.
        val snapshot = TrainAppearancePreferenceSnapshot(
            overridesByLineKey = mapOf("7" to "a/b", "12" to "x\"y\u0001é", "abc" to "z", "B" to "q", "a10" to "1", "a9" to "2", "-3" to "m", "+4" to "n"),
        )
        assertEquals(
            """{"overridesByLineKey":{"+4":"n","-3":"m","12":"x\"y\u0001é","7":"a\/b","B":"q","a10":"1","a9":"2","abc":"z"},"schemaVersion":1}""",
            String(TrainAppearancePreferenceCodec.encode(snapshot), Charsets.UTF_8),
        )
        assertEquals(snapshot, TrainAppearancePreferenceCodec.decode(TrainAppearancePreferenceCodec.encode(snapshot)).snapshot)
        assertEquals(mapOf(-3L to "m", 4L to "n", 12L to "x\"y\u0001é", 7L to "a/b"), snapshot.overridesByLineID)
        assertEquals("""{"overridesByLineKey":{},"schemaVersion":1}""", String(TrainAppearancePreferenceCodec.encode(TrainAppearancePreferenceSnapshot.EMPTY), Charsets.UTF_8))

        // Swift's decoder: a whole-valued number is an integer, a fraction is not, the first of two keys wins.
        assertEquals(2L, TrainAppearancePreferenceCodec.schemaVersion(bytes("""{"schemaVersion":2.0}""")))
        assertEquals(1L, TrainAppearancePreferenceCodec.schemaVersion(bytes("""{"schemaVersion":1e0}""")))
        assertNull(TrainAppearancePreferenceCodec.schemaVersion(bytes("""{"schemaVersion":1.5}""")))
        assertEquals(1L, TrainAppearancePreferenceCodec.schemaVersion(bytes("""{"schemaVersion":1,"schemaVersion":3}""")))
        assertNull(TrainAppearancePreferenceCodec.schemaVersion(bytes("""{"schemaVersion":"1"}""")))
        assertNull(TrainAppearancePreferenceCodec.schemaVersion(bytes("""[1]""")))
        assertNull(TrainAppearancePreferenceCodec.schemaVersion(bytes("""{"schemaVersion":1} x""")))
        assertTrue(TrainAppearancePreferenceCodec.isFutureSchemaPayload(bytes("""{"schemaVersion":2}""")))
        assertFalse(TrainAppearancePreferenceCodec.isFutureSchemaPayload(bytes("""{"schemaVersion":1}""")))

        val corrupt = TrainAppearancePreferenceLoadStatus.RecoveredCorruptPayload
        assertEquals(corrupt, TrainAppearancePreferenceCodec.decode(bytes("""{"schemaVersion":1.5,"overridesByLineKey":{}}""")).status)
        assertEquals(corrupt, TrainAppearancePreferenceCodec.decode(bytes("""{"schemaVersion":1}""")).status)
        assertEquals(corrupt, TrainAppearancePreferenceCodec.decode(bytes("""{"overridesByLineKey":{}}""")).status)
        assertEquals(corrupt, TrainAppearancePreferenceCodec.decode(bytes("""{"schemaVersion":1,"overridesByLineKey":{"1":null}}""")).status)
        assertEquals(corrupt, TrainAppearancePreferenceCodec.decode(byteArrayOf(0x7B, 0xFF.toByte(), 0x7D)).status)
        assertEquals(corrupt, TrainAppearancePreferenceCodec.decode(bytes("[".repeat(600) + "]".repeat(600))).status)
        val escaped = TrainAppearancePreferenceCodec.decode(bytes("""{ "schemaVersion" : 1 , "overridesByLineKey" : { "3" : "tw.metro\u002ec341\/x" } }"""))
        assertEquals(TrainAppearancePreferenceLoadStatus.Loaded, escaped.status)
        assertEquals("tw.metro.c341/x", escaped.snapshot[3])
        assertEquals(TrainAppearancePreferenceSnapshot.EMPTY, TrainAppearancePreferenceCodec.decodeSnapshotOrEmpty(bytes("nope")))
    }

    @Test
    fun theRecordTrimsAndReadsLineKeysAsSwiftDoes() {
        val snapshot = TrainAppearancePreferenceSnapshot(
            overridesByLineKey = mapOf(" 5 " to " tw.metro.c341\n", "\u3000" to "x", "6" to "\u00A0", "+8" to "a", "٣" to "b", "9 9" to "c"),
        )
        assertEquals(mapOf("5" to "tw.metro.c341", "+8" to "a", "٣" to "b", "9 9" to "c"), snapshot.overridesByLineKey)
        assertEquals(mapOf(5L to "tw.metro.c341", 8L to "a"), snapshot.overridesByLineID)
        assertEquals(snapshot, snapshot.settingOverride("  ", 77))
        assertEquals(snapshot.clearingOverride(5), snapshot.settingOverride(null, 5))
        assertTrue(snapshot.clearingAll().isEmpty)
        assertEquals(TrainAppearancePreferenceSnapshot.of(mapOf(1L to " a ", 2L to " ")), TrainAppearancePreferenceSnapshot(overridesByLineKey = mapOf("1" to "a")))
        assertEquals("row:abc", TrainAppearancePreferenceStore.saveRowStorageKey(" abc\t"))
    }

    @Test
    fun inMemoryPreferenceStoreProtectsFutureSchemaPayloadsFromOverwrite() {
        val futureJSON = bytes("""{"schemaVersion":2,"overridesByLineKey":{"1":"tw.metro.c341"}}""")
        val v1Snapshot = TrainAppearancePreferenceSnapshot.of(mapOf(3L to "tw.metro.c341", 8L to "hk.airport.express8"))

        val store = InMemoryTrainAppearancePreferenceStore()
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, store.load().status)
        store.save(v1Snapshot)
        val loaded = store.load()
        assertEquals(TrainAppearancePreferenceLoadStatus.Loaded, loaded.status)
        assertEquals(v1Snapshot, loaded.snapshot)

        store.setRawPayload(futureJSON)
        val future = store.load()
        assertEquals(TrainAppearancePreferenceLoadStatus.UnsupportedFutureSchemaVersion(2), future.status)
        assertTrue(future.isReadOnly)
        store.save(TrainAppearancePreferenceSnapshot.EMPTY)
        store.save(future.snapshot)
        store.save(v1Snapshot)
        assertTrue(futureJSON.contentEquals(store.rawPayload()))

        store.setRawPayload(bytes("<<<corrupt>>>"))
        val corrupt = store.load()
        assertEquals(TrainAppearancePreferenceLoadStatus.RecoveredCorruptPayload, corrupt.status)
        assertEquals(TrainAppearancePreferenceSnapshot.EMPTY, corrupt.snapshot)
        store.save(TrainAppearancePreferenceSnapshot.EMPTY)
        assertNull(store.rawPayload())
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, store.load().status)

        store.save(v1Snapshot, "save-alpha")
        assertEquals(v1Snapshot, store.load(" save-alpha ").snapshot)
        store.clear("save-alpha")
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, store.load("save-alpha").status)
    }

    /**
     * Decision 1801: overrides are kept by save row, never by map, so two
     * saves on the same map keep their own, and pruning one never touches the
     * other.
     */
    @Test
    fun saveRowScopedPreferencesIsolateTwoSavesOnSameMapAndPreserveLineIDsDuringPruning() {
        val rowA = "taiwan-1790000000"
        val rowB = "taiwan-1790000120"
        assertEquals("row:$rowA", TrainAppearancePreferenceStore.saveRowStorageKey(rowA))
        assertEquals("row:$rowA", TrainAppearancePreferenceStore.saveRowStorageKey("row:$rowA"))
        assertNull(TrainAppearancePreferenceStore.saveRowStorageKey(null))
        assertNull(TrainAppearancePreferenceStore.saveRowStorageKey("   "))

        val prefsA = TrainAppearancePreferenceSnapshot.of(mapOf(1L to "tw.metro.c341", 3L to "tw.commuter.emu800"))
        val prefsB = TrainAppearancePreferenceSnapshot.of(mapOf(1L to "tw.metro.c381", 9L to "kansai.subway.series30000"))
        val store: TrainAppearancePreferenceStore = InMemoryTrainAppearancePreferenceStore()
        store.saveForSaveRow(prefsA, rowA)
        store.saveForSaveRow(prefsB, rowB)

        store.saveForSaveRow(prefsB, null)
        store.saveForSaveRow(prefsB, "   ")
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, store.loadForSaveRow(null).status)
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, store.loadForSaveRow("   ").status)
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, store.load().status)

        val loadedB = store.loadForSaveRow(rowB)
        assertEquals(TrainAppearancePreferenceLoadStatus.Loaded, loadedB.status)
        assertEquals(prefsB, loadedB.snapshot)
        val prunedB = Engine.prunedPreferencesForLineIDs(loadedB.snapshot, setOf(1L))
        assertEquals(mapOf(1L to "tw.metro.c381"), prunedB.overridesByLineID)
        store.saveForSaveRow(prunedB, rowB)

        val loadedA = store.loadForSaveRow(rowA)
        assertEquals(TrainAppearancePreferenceLoadStatus.Loaded, loadedA.status)
        assertEquals(prefsA, loadedA.snapshot)
        assertEquals("tw.metro.c341", loadedA.snapshot[1])
        assertEquals("tw.commuter.emu800", loadedA.snapshot[3])
        assertEquals(prefsA, store.loadForSaveRow("row:$rowA").snapshot)

        store.clearForSaveRow(rowB)
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, store.loadForSaveRow(rowB).status)
        assertEquals(prefsA, store.loadForSaveRow(rowA).snapshot)
        store.clearForSaveRow(null)
        assertEquals(prefsA, store.loadForSaveRow(rowA).snapshot)
    }

    // 9. Formation summary & neutral naming rules

    @Test
    fun formationSummariesFollowGaugeCommasMonorailGuidewayAndStreetTramRules() {
        val monorail = Registry.option("kyushu.monorail.straddle4")!!
        val guideway = Registry.option("tw.metro.type370")!!
        for (option in listOf(monorail, guideway)) {
            for (language in AdvisorLanguage.entries) {
                val text = option.formationSummary(language)
                assertFalse("${option.id} ($language) must omit gauge mm: $text", text.contains("mm"))
            }
        }
        assertEquals("4-car · Straddle Monorail", monorail.formationSummary(ENGLISH))
        assertEquals("4 節編組・跨座式單軌電車", monorail.formationSummary(TRADITIONAL_CHINESE))
        assertEquals("4両編成・跨座式モノレール", monorail.formationSummary(JAPANESE))

        val tramOptions = Registry.CATALOG.filter { it.formation.propulsion == TrainAppearancePropulsion.STREET_TRAM }
        assertEquals(9, tramOptions.size)
        for (option in tramOptions) {
            val en = option.formationSummary(ENGLISH)
            val zh = option.formationSummary(TRADITIONAL_CHINESE)
            val ja = option.formationSummary(JAPANESE)
            assertTrue("${option.id} en: $en", en.startsWith("Single Set · 1,435 mm"))
            assertFalse(en.contains("-car"))
            assertTrue("${option.id} zh: $zh", zh.startsWith("單組・1,435 mm"))
            assertFalse(zh.contains("節"))
            assertTrue("${option.id} ja: $ja", ja.startsWith("1編成・1,435 mm"))
            assertFalse(ja.contains("両"))
        }

        val hsr = Registry.option("tw.hsr.700t")!!
        val emu800 = Registry.option("tw.commuter.emu800")!!
        val hkAirport = Registry.option("hk.airport.express8")!!
        val mountain = Registry.option("tw.mountain.narrow762")!!
        for (language in AdvisorLanguage.entries) {
            assertTrue(hsr.formationSummary(language).contains("1,435 mm"))
            assertTrue(emu800.formationSummary(language).contains("1,067 mm"))
            assertTrue(hkAirport.formationSummary(language).contains("1,432 mm"))
            assertTrue(mountain.formationSummary(language).contains("762 mm"))
            assertFalse(mountain.formationSummary(language).contains(",762"))
        }
        assertEquals("12-car · 1,435 mm · High-Speed EMU", hsr.formationSummary(ENGLISH))
        assertEquals("8 節編組・1,067 mm・電聯車", emu800.formationSummary(TRADITIONAL_CHINESE))
        assertEquals("6両編成・762 mm・狭軌登山列車", mountain.formationSummary(JAPANESE))
        assertEquals(listOf("0 mm", "1 mm", "999 mm", "1,000 mm", "1,234,567 mm"),
            listOf(-5, 1, 999, 1000, 1_234_567).map(TrainAppearanceFormation::formattedGauge))

        // The formation's counts are clamped as Swift's init does.
        val clamped = TrainAppearanceFormation(0, minCars = 9, maxCars = null, gaugeMillimeters = -1, propulsion = TrainAppearancePropulsion.DIESEL_RAILCAR)
        assertEquals(listOf(1, 1, 1, 1), listOf(clamped.standardCarCount, clamped.minCars, clamped.maxCars, clamped.gaugeMillimeters))
        val wide = TrainAppearanceFormation(4, minCars = -3, maxCars = 2, gaugeMillimeters = 1067, propulsion = TrainAppearancePropulsion.DIESEL_RAILCAR)
        assertEquals(listOf(4, 1, 4), listOf(wide.standardCarCount, wide.minCars, wide.maxCars))

        val nagasakiTram = Registry.option("kyushu.tram.port1")!!
        val kagoshimaTram = Registry.option("kyushu.tram.volcano1")!!
        for (tram in listOf(nagasakiTram, kagoshimaTram)) {
            for (variant in tram.title.allVariants) {
                assertFalse(variant.contains("Single-Car"))
                assertFalse(variant.contains("單節"))
                assertFalse(variant.contains("単車"))
            }
        }
        assertEquals("Airport Rail Link 8-Car Set", hkAirport.title.english)
        assertEquals("機場聯絡 8 節編組列車", hkAirport.title.traditionalChinese)
        assertEquals("空港連絡 8両編成", hkAirport.title.japanese)
        val series2300 = Registry.option("kansai.interurban.series2300")!!
        assertEquals("Series 2300 Interurban Express", series2300.title.english)
        assertEquals("2300 系城際特急列車", series2300.title.traditionalChinese)
        assertEquals("2300系 都市間特急", series2300.title.japanese)
    }

    // 10. Trademark compliance & player copy hygiene

    @Test
    fun allProductNamesPromptsDisplayKeysAndCatalogLabelsAreTrademarkAndJargonFree() {
        val forbiddenInternalJargon = listOf("實線", "実路線", "權限", "権限", "安全回退", "全マップ解放")
        val forbiddenPricingWords = listOf(
            "subscribe", "subscription", "monthly", "yearly", "trial",
            "訂閱", "試用", "サブスクリプション", "トライアル",
            "NT$", "US$", "HK$", "¥", "€",
        )
        fun assertClean(text: String, context: String) {
            val hits = Engine.trademarkViolations(text)
            assertTrue("Forbidden trademark(s) $hits in $context: '$text'", hits.isEmpty())
            for (jargon in forbiddenInternalJargon) assertFalse("Internal jargon '$jargon' in $context", text.contains(jargon))
            val lowered = text.lowercase()
            for (banned in forbiddenPricingWords) assertFalse("'$banned' in $context", lowered.contains(banned.lowercase()))
        }
        for (language in AdvisorLanguage.entries) {
            assertClean(Registry.STORE_PRODUCT_TITLE.text(language), "storeProductTitle.$language")
            assertClean(Registry.DEFAULT_APPEARANCE_TITLE.text(language), "defaultAppearanceTitle.$language")
            assertClean(Registry.PICKER_SECTION_TITLE.text(language), "pickerSectionTitle.$language")
            for (verdict in Verdict.entries) {
                val message = verdict.message(language)
                assertFalse(message.isEmpty())
                assertClean(message, "verdict.${verdict.rawValue}.$language")
            }
            for (propulsion in TrainAppearancePropulsion.entries) assertClean(propulsion.label(language), "propulsion.${propulsion.rawValue}.$language")
        }
        for (option in Registry.CATALOG) {
            assertClean(option.id, "${option.id}.id")
            assertClean(option.displayKey, "${option.id}.displayKey")
            for (language in AdvisorLanguage.entries) {
                assertClean(option.displayName(language), "${option.id}.title.$language")
                assertClean(option.formationSummary(language), "${option.id}.formation.$language")
            }
        }
        // The D1 catalogue stays at zero hits.
        assertTrue(Registry.CATALOG.none { option -> AdvisorLanguage.entries.any { Engine.trademarkViolations(option.displayName(it)).isNotEmpty() } })
    }

    @Test
    fun expandedTrademarkGuardrailCatchesOperatorsTouristTrainsAndManufacturersWithoutFalsePositives() {
        val forbiddenSamples = listOf(
            "JR西日本列車包", "JR East Shinkansen Pack", "TRA Commuter Train Pack", "台鐵限定外觀包", "台灣高鐵 700T 付費包",
            "THSR 700T Bundle", "MTR Airport Express Pack", "港鐵全車系禮包", "Disneyland Resort Train Pack", "迪士尼列車包",
            "阪急 2300 系列車包", "Hanshin Commuter Pack", "近鐵火之鳥特典", "Osaka Metro 30000 Pack", "北捷 C381 專屬外觀",
            "Keio 5000 series", "小田急 5000 形", "東急 2020系", "Tokyo Metro 1000 series", "都営地下鉄パック",
            "名古屋市営 2000形", "あおなみ線 1000形", "Seibu Commuter Pack", "相鉄パック",
            "N700S Kamome", "JR Kyushu ASO BOY!", "ゆふいんの森", "指宿のたまて箱", "ななつ星 in 九州",
            "Meitetsu Series 2000 Mu-Sky", "名鉄2000系 ミュースカイ", "JR West 281 series Haruka", "近鉄 80000系 ひのとり",
            "南海 50000系 ラピート", "京都市営地下鉄 20系", "鹿児島市電 1000形", "熊本市電低地板電車", "長崎電気軌道 5000形",
            "EMU3000 Tze-Chiang", "EMU3000 新自強號", "TEMU2000 普悠瑪號", "TEMU1000 太魯閣號", "莒光號（E500 電力機車）",
            "環島之星觀光列車", "鳴日號", "藍皮解憂號", "海風號", "山嵐號", "仲夏寶島號", "桃園機場捷運 1000 型", "阿里山林鐵登山列車",
            "Peak Tram car (2022)", "山頂纜車", "香港機場快綫列車", "機場快線 8 節編組列車", "香港エアポート・エクスプレス",
            "Kaohsiung Light Rail Citadis 305", "Kaohsiung Light Rail Urbos 3",
        )
        for (sample in forbiddenSamples) assertFalse("Expected the guardrail to reject '$sample'", Engine.trademarkViolations(sample).isEmpty())

        val safeSamples = listOf(
            "Unlock All Maps", "全地圖解鎖", "全地図解放", "Train Appearance", "Low-Floor Articulated Street Tram",
            "Port City Low-Floor Street Tram", "Bayfront Low-Floor Street Tram", "700T High-Speed Set",
            "Airport Rail Link 8-Car Set", "Series 2300 Interurban Express", "Bay Resort Shuttle 4-Car Set", "Classic Alishan (DL-38)", "Alishan Evi (Senli)",
        )
        for (sample in safeSamples) assertEquals("False positive on '$sample'", emptyList<String>(), Engine.trademarkViolations(sample))
        // Every matched term, in the lists' order, acronyms last.
        assertEquals(listOf("thsr", "tra"), Engine.trademarkViolations("THSR TRA"))
        assertEquals(listOf("jr"), Engine.trademarkViolations("(JR)"))
        assertEquals(emptyList<String>(), Engine.trademarkViolations("Jrx trams extra"))
    }

    // 11. The world bridge, given each line's target and the bought lines

    @Test
    fun worldBridgeResolvesCustomLineAndProtectsAcquiredLine() {
        // iOS's world: line 1 is "tra:NEIWAN" as bought, line 2 a custom branch with a standard car.
        val acquired = setOf("tra:NEIWAN")
        val bought = target(1, TAIWAN, isCustom = false)
        val custom = target(2, TAIWAN, trainType = null)
        val targets = mapOf(1L to bought, 2L to custom)
        val freeTaiwan = TrainAppearanceEntitlementContext.freeStarter(TAIWAN)
        val prefs = TrainAppearancePreferenceSnapshot.of(mapOf(2L to "tw.branch.dr1000", 1L to "tw.branch.dr1000"))

        assertEquals("dieselRailcar", Engine.resolvedTrainSetKey(2, custom, acquired, prefs, freeTaiwan))
        assertNull(Engine.resolvedTrainSetKey(1, bought, acquired, prefs, freeTaiwan))
        assertNull(Engine.resolvedTrainSetKey(3, null, acquired, prefs.settingOverride("tw.branch.dr1000", 3), freeTaiwan))
        assertNull(Engine.resolvedTrainSetKey(2, custom, acquired, TrainAppearancePreferenceSnapshot.EMPTY, freeTaiwan))
        // With the unlock the bought lines are not read.
        assertEquals("dieselRailcar", Engine.resolvedTrainSetKey(2, custom, emptySet(), prefs, TrainAppearanceEntitlementContext.allRegionsUnlocked()))
        assertNull(Engine.resolvedTrainSetKey(2, custom, emptySet(), prefs, freeTaiwan))

        assertEquals(mapOf(2L to "dieselRailcar"), Engine.lineSetKeys(targets, acquired, prefs.overridesByLineID, freeTaiwan))
        assertEquals(emptyMap<Long, String>(), Engine.lineSetKeys(targets, acquired, emptyMap(), freeTaiwan))
    }

    // 12. The enum surfaces

    @Test
    fun verdictFlagsAndEntitlementContextNormalize() {
        assertEquals(listOf(true, true, false, false, false, false), Verdict.entries.map { it.isAllowed })
        assertEquals(listOf(false, false, true, true, true, false), Verdict.entries.map { it.isLocked })
        assertEquals(listOf(false, false, false, false, false, true), Verdict.entries.map { it.isFallback })
        assertEquals(listOf(null, null, IapProductKind.ALL_REGIONS_BUNDLE, null, null, null), Verdict.entries.map { it.upsellProductKind })
        val context = TrainAppearanceEntitlementContext(false, listOf(KANSAI, TAIWAN, KANSAI))
        assertEquals(listOf(TAIWAN, KANSAI), context.entitledRegions)
        assertTrue(context.entitles(KANSAI))
        assertFalse(context.entitles(HONG_KONG))
        assertEquals(IapRegion.entries, TrainAppearanceEntitlementContext(true, emptyList()).entitledRegions)
        assertEquals(TrainAppearanceTrainClass.STANDARD_CAR, TrainAppearanceTrainClass.of(null as TrainAppearanceTrainType?))
        assertEquals(TrainAppearanceTrainClass.HIGH_SPEED, TrainAppearanceTrainClass.of(typeHighSpeed))
        val menuEntry = TrainAppearanceMenuEntry(Registry.CATALOG[0], Verdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE, false)
        assertEquals(IapProductKind.ALL_REGIONS_BUNDLE, menuEntry.upsellProductKind)
        assertFalse(menuEntry.isSelectable)
        assertEquals(Verdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE.message(ENGLISH), menuEntry.statusText(ENGLISH))
    }

    // Cross-platform Swift text & structure drift lock

    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val spec = swift("Sources/GamePresentation/TrainAppearanceOverrideSpec.swift")
    private val engine = swift("Sources/GamePresentation/TrainAppearanceOverrideEngine.swift")
    private val iosTest = swift("Tests/GamePresentationTests/TrainAppearanceOverrideTests.swift")

    private fun kotlinName(swift: String) = swift.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    private val gamePresentation = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation")

    /** A Swift name the catalogue uses for a real line or a set key, written out from where Swift defines it. */
    private fun resolve(expression: String): String {
        val text = expression.trim()
        if (text.startsWith("\"")) return text.removeSurrounding("\"")
        val (owner, member) = text.split(".", limit = 2)
        val source = when (owner) {
            "RealBranchLine" -> swift("Sources/GamePresentation/RealLineAcquisition.swift")
            "Map3DTrainSet" -> swift("Sources/GamePresentation/Map3DTrainSets.swift")
            else -> {
                val own = File(gamePresentation, "$owner.swift")
                val file = if (own.isFile && Regex("""(enum|struct) $owner\b""").containsMatchIn(own.readText())) {
                    own
                } else {
                    gamePresentation.listFiles { f -> f.name.endsWith(".swift") }!!.sorted()
                        .first { Regex("""(enum|struct) $owner\b""").containsMatchIn(it.readText()) }
                }
                file.readText().substringAfter(Regex("""(enum|struct) $owner\b""").find(file.readText())!!.value)
            }
        }
        val value = Regex("""static let $member(?:: String)? = (.+)""").find(source)?.groupValues?.get(1)?.substringBefore(" //")?.trim()
            ?: error("$expression is not defined")
        if (value.startsWith("\"")) return value.removeSurrounding("\"")
        val unit = Regex("""Unit\.(\w+)\.key""").find(value)?.groupValues?.get(1) ?: error("$expression = $value")
        return Regex("""case \.$unit: "([^"]+)"""").find(source.substringAfter("public var key: String {"))!!.groupValues[1]
    }

    private class SwiftOption(val fields: Map<String, String>, val alternates: List<String>)

    private val swiftCatalog: List<SwiftOption> by lazy {
        val body = spec.substringAfter("public static let catalog: [TrainAppearanceOption] = [")
            .substringBefore("public static let catalogByID")
            .replace(Regex("(?m)^\\s*//.*$"), "")
        body.split("TrainAppearanceOption(").drop(1).map { raw ->
            val flat = raw.replace(Regex("\\s+"), " ")
            fun string(name: String) = Regex("""$name: "([^"]*)"""").find(flat)!!.groupValues[1]
            fun expression(name: String) = Regex("""$name: ([^,]+),""").find(flat)!!.groupValues[1]
            val formation = Regex("""standardCarCount: (\d+), minCars: (\d+), maxCars: (\d+), gaugeMillimeters: (\d+), propulsion: \.(\w+)""")
                .find(flat)!!.groupValues
            val alternates = Regex("""alternateSourceRealLineIDs: \[(.*?)]""").find(flat)?.groupValues?.get(1)
                ?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() }?.map(::resolve) ?: emptyList()
            SwiftOption(
                mapOf(
                    "id" to string("id"),
                    "region" to kotlinName(Regex("""region: \.(\w+)""").find(flat)!!.groupValues[1]),
                    "source" to resolve(expression("sourceRealLineID")),
                    "key" to resolve(expression("trainSetKey")),
                    "english" to string("english"),
                    "traditionalChinese" to string("traditionalChinese"),
                    "japanese" to string("japanese"),
                    "formation" to formation.drop(1).take(4).joinToString(",") + "," + kotlinName(formation[5]),
                    "compatibility" to kotlinName(Regex("""compatibility: \.(\w+)""").find(flat)!!.groupValues[1]),
                ),
                alternates,
            )
        }
    }

    /** Every set key the catalogue names, as Swift's 3D sets define it. */
    private val swiftTrainSetKeys: Set<String> by lazy {
        val sets = swift("Sources/GamePresentation/Map3DTrainSets.swift")
        swiftCatalog.map { it.fields.getValue("key") }.filter { key ->
            "\"$key\"" in sets || Regex("""static let \w+ = "$key"""").containsMatchIn(sets) || symbolicKeys.contains(key)
        }.toSet()
    }

    /** The keys the catalogue names by a Swift constant (each read from its own definition by [resolve]). */
    private val symbolicKeys: Set<String> by lazy {
        val body = spec.substringAfter("public static let catalog: [TrainAppearanceOption] = [").substringBefore("public static let catalogByID")
        Regex("""trainSetKey: ([A-Z][\w.]+),""").findAll(body).map { resolve(it.groupValues[1]) }.toSet()
    }

    @Test
    fun everySwiftCatalogueEntryIsTheSameFieldByField() {
        assertEquals(56, swiftCatalog.size)
        for ((swiftOption, option) in swiftCatalog.zip(Registry.CATALOG)) {
            val kotlin = mapOf(
                "id" to option.id,
                "region" to option.region.name,
                "source" to option.sourceRealLineID,
                "key" to option.trainSetKey,
                "english" to option.title.english,
                "traditionalChinese" to option.title.traditionalChinese,
                "japanese" to option.title.japanese,
                "formation" to with(option.formation) { "$standardCarCount,$minCars,$maxCars,$gaugeMillimeters,${propulsion.name}" },
                "compatibility" to listOf(
                    "HIGH_SPEED_ONLY" to TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY,
                    "METRO_AND_LIGHT_RAIL" to TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL,
                    "RAILWAY_ONLY" to TrainAppearanceCompatibilityRule.RAILWAY_ONLY,
                    "COMMUTER_RAIL_OR_METRO" to TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO,
                    "MONORAIL_ONLY" to TrainAppearanceCompatibilityRule.MONORAIL_ONLY,
                    "MOUNTAIN_NARROW_GAUGE_ONLY" to TrainAppearanceCompatibilityRule.MOUNTAIN_NARROW_GAUGE_ONLY,
                ).first { it.second === option.compatibility }.first,
            )
            assertEquals(option.id, swiftOption.fields, kotlin)
            assertEquals(option.id, swiftOption.alternates, option.alternateSourceRealLineIDs)
            assertEquals("trainAppearance.${option.id}", option.displayKey)
        }
        // Every set key is one of Swift's 3D sets.
        assertEquals(Registry.CATALOG.map { it.trainSetKey }.toSet(), swiftTrainSetKeys)
        assertTrue("""self.displayKey = displayKey ?? "trainAppearance.\(id)"""" in spec)
    }

    @Test
    fun everySwiftRuleWordAndConstantIsTheSame() {
        // Compatibility rules.
        val rules = Regex("""public static let (\w+) = TrainAppearanceCompatibilityRule\(\s*allowedClasses: \[([^\]]*)](?:,\s*allowedTrainTypeCodes: \[TrainType\.(\w+)\.rawValue])?(,\s*allowsAcquiredRealLineOverride: true)?\s*\)""")
            .findAll(spec).associate { m ->
                kotlinName(m.groupValues[1]) to Triple(
                    m.groupValues[2].split(",").map { kotlinName(it.trim().removePrefix(".")) },
                    m.groupValues[3], m.groupValues[4].isNotEmpty(),
                )
            }
        val kotlinRules = mapOf(
            "HIGH_SPEED_ONLY" to TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY,
            "METRO_AND_LIGHT_RAIL" to TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL,
            "RAILWAY_ONLY" to TrainAppearanceCompatibilityRule.RAILWAY_ONLY,
            "COMMUTER_RAIL_OR_METRO" to TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO,
            "MONORAIL_ONLY" to TrainAppearanceCompatibilityRule.MONORAIL_ONLY,
            "MOUNTAIN_NARROW_GAUGE_ONLY" to TrainAppearanceCompatibilityRule.MOUNTAIN_NARROW_GAUGE_ONLY,
        )
        assertEquals(kotlinRules.keys, rules.keys)
        val trainType = swift("Sources/GameCore/Railway/TrainType.swift")
        for ((name, rule) in kotlinRules) {
            val (classes, type, bought) = rules.getValue(name)
            assertEquals(name, classes.map { TrainAppearanceTrainClass.valueOf(it) }.sortedBy { it.order }, rule.allowedClasses)
            val codes = if (type.isEmpty()) emptyList() else listOf(Regex("""static let $type = TrainType\(listed: "([^"]+)"\)""").find(trainType)!!.groupValues[1])
            assertEquals(name, codes, rule.allowedTrainTypeCodes)
            assertFalse(rule.allowsFreightLine)
            assertEquals(name, bought, rule.allowsAcquiredRealLineOverride)
        }

        // GameCore's train types: codes and families.
        val catalog = swift("Sources/GameCore/Railway/TrainTypeCatalog.swift")
        val types = mapOf("a" to typeA, "c381" to typeC381, "emu800" to typeEMU800, "highSpeed" to typeHighSpeed,
            "maglev" to typeMaglev, "monorail" to typeMonorail, "alishan" to typeAlishan)
        for ((name, type) in types) {
            assertEquals(name, Regex("""static let $name = TrainType\(listed: "([^"]+)"\)""").find(trainType)!!.groupValues[1], type.code)
            assertEquals(name, Regex(""".init\(code: "${type.code}", family: \.(\w+)""").find(catalog)!!.groupValues[1].let(::kotlinName), type.family.name)
        }
        assertTrue("case metro, railway, highSpeed, special" in catalog)

        // Words: titles, propulsion labels, verdict messages.
        fun texts(source: String, anchor: String): List<TrainAppearanceLocalizedText> =
            Regex("""TrainAppearanceLocalizedText\(\s*english: "([^"]*)",\s*traditionalChinese: "([^"]*)",\s*japanese: "([^"]*)"\s*\)""")
                .findAll(source.substringAfter(anchor)).map { TrainAppearanceLocalizedText(it.groupValues[1], it.groupValues[2], it.groupValues[3]) }.toList()
        assertEquals(TrainAppearancePropulsion.entries.map { prop -> AdvisorLanguage.entries.map { prop.label(it) } },
            texts(spec, "public func label(in language: DisplayLanguage)").take(7).map { it.allVariants })
        assertEquals(Verdict.entries.map { v -> AdvisorLanguage.entries.map { v.message(it) } },
            texts(spec, "public func message(in language: DisplayLanguage)").take(6).map { it.allVariants })
        assertEquals(listOf(Registry.STORE_PRODUCT_TITLE, Registry.DEFAULT_APPEARANCE_TITLE, Registry.PICKER_SECTION_TITLE),
            texts(spec, "public static let storeProductTitle").take(3))

        // Enums: every case, in order.
        fun cases(enum: String) = Regex("""public enum $enum: String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL).find(spec + engine)!!
            .groupValues[1].let { body -> Regex("""(?m)^ {4}case (\w+)$""").findAll(body).map { it.groupValues[1] }.toList() }
        assertEquals(TrainAppearancePropulsion.entries.map { it.rawValue }, cases("TrainAppearancePropulsion"))
        assertEquals(TrainAppearanceTrainClass.entries.map { it.rawValue }, cases("TrainAppearanceTrainClass"))
        assertEquals(Verdict.entries.map { it.rawValue }, cases("TrainAppearanceGateVerdict"))
        assertEquals(Reason.entries.map { it.rawValue }, cases("TrainAppearanceFallbackReason"))
        for (entry in TrainAppearancePropulsion.entries + TrainAppearanceTrainClass.entries + Verdict.entries + Reason.entries) {
            val raw = entry.javaClass.getMethod("getRawValue").invoke(entry) as String
            assertEquals(kotlinName(raw), entry.name)
        }
        assertEquals(TrainAppearanceTrainClass.entries.map { "case .${it.rawValue}: return ${it.order}" }.filter { it in spec },
            TrainAppearanceTrainClass.entries.map { "case .${it.rawValue}: return ${it.order}" })
        val presentation = swift("Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift")
        assertEquals(IapRegion.entries.map { it.rawValue }, Regex("""(?m)^ {4}case (\w+)$""")
            .findAll(presentation.substringAfter("public enum IAPRegion").substringBefore("public var order")).map { it.groupValues[1] }.toList())
        fun swiftCases(file: String, enum: String) = Regex("""(?m)^ {4}case (\w+)$""")
            .findAll(swift("Sources/GamePresentation/$file").substringAfter("public enum $enum").substringBefore("\n}")).map { it.groupValues[1] }.toList()
        assertEquals(TrainAppearanceUnlockOrigin.entries.map { it.rawValue }, swiftCases("AppStoreStarterInferenceAndBuildGate.swift", "AppStoreEffectiveUnlockOrigin"))
        assertEquals(TrainAppearanceFamilyOrigin.entries.map { it.rawValue }, swiftCases("AppStoreStoreKitFamilyRevocationSpec.swift", "StoreKitFamilyRevocationOrigin"))
        assertEquals(TrainAppearanceFamilyRegionStatus.entries.map { it.rawValue }, swiftCases("AppStoreStoreKitFamilyRevocationSpec.swift", "StoreKitFamilyRevocationRegionStatus"))

        // Constants.
        assertTrue("public static let decisionNumber = ${Registry.DECISION_NUMBER}\n" in spec)
        assertTrue("public static let touchesGameCore = false\n" in spec)
        assertTrue("public static let saveFormatVersionImpacted: Int? = nil\n" in spec)
        assertTrue("public static let currentSchemaVersion = ${TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION}\n" in spec)
        assertTrue("""public static let userDefaultsKeyPrefix = "${Registry.USER_DEFAULTS_KEY_PREFIX}"""" in spec)
        assertTrue("""public static let defaultStorageKey = "${Registry.DEFAULT_STORAGE_KEY}"""" in spec)
        assertTrue("public static let storeProductKind: IAPProductKind = .allRegionsBundle" in spec)
        assertTrue("""return trimmed.hasPrefix("row:") ? trimmed : "row:\(trimmed)"""" in engine)

        // The formation's words, as Swift writes them.
        for (shape in listOf(
            """return "\(standardCarCount)-car · \(unit)"""", """return "\(standardCarCount) 節編組・\(unit)"""",
            """return "\(standardCarCount)両編成・\(unit)"""", """return "Single Set · \(gaugeText) · \(unit)"""",
            """return "單組・\(gaugeText)・\(unit)"""", """return "1編成・\(gaugeText)・\(unit)"""",
            """return "\(standardCarCount)-car · \(gaugeText) · \(unit)"""", """return "\(standardCarCount) 節編組・\(gaugeText)・\(unit)"""",
            """return "\(standardCarCount)両編成・\(gaugeText)・\(unit)"""", """return "\(grouped) mm"""",
        )) assertTrue(shape, shape in spec)
    }

    @Test
    fun everySwiftGuardrailTermIsTheSame() {
        fun strings(name: String) = Regex(""""((?:[^"\\]|\\.)*)"""").findAll(
            spec.substringAfter("public static let $name: [String] = [").substringBefore("\n    ]").replace(Regex("(?m)^\\s*//.*$"), ""),
        ).map { it.groupValues[1] }.toList()
        assertEquals(strings("forbiddenTrademarkSubstrings"), Registry.FORBIDDEN_TRADEMARK_SUBSTRINGS)
        assertEquals(strings("forbiddenTrademarkAcronyms"), Registry.FORBIDDEN_TRADEMARK_ACRONYMS)
        assertEquals(Registry.FORBIDDEN_TRADEMARK_SUBSTRINGS.size, Registry.FORBIDDEN_TRADEMARK_SUBSTRINGS.toSet().size)
        assertTrue("(scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)" in engine)
    }

    @Test
    fun iOSsCountsAndSamplesAreTheOnesHeldHere() {
        for (fragment in listOf(
            "XCTAssertEqual(Registry.catalog.count, 56)", "XCTAssertEqual(Registry.options(in: .taiwan).count, 17)",
            "XCTAssertEqual(Registry.options(in: .hongKong).count, 7)", "XCTAssertEqual(Registry.options(in: .kyushuYamaguchi).count, 17)",
            "XCTAssertEqual(Registry.options(in: .kansai).count, 15)", "XCTAssertEqual(tramOptions.count, 9)",
            "XCTAssertEqual(monorail.formationSummary(in: .english), \"4-car · Straddle Monorail\")",
            "XCTAssertEqual(resolved.effectiveTrainSetKey, \"metroC341\")", "XCTAssertEqual(mix1.appliedOption?.trainSetKey, \"osakaMetro30000\")",
            "XCTAssertEqual(mix2.appliedOption?.trainSetKey, \"kyushuN700\")", "XCTAssertEqual(sanitized.removedLineKeys, [\"99\"])",
            "XCTAssertEqual(futureResult.status, .unsupportedFutureSchemaVersion(99))", "XCTAssertEqual(mapped, 56)",
        )) assertTrue(fragment, fragment in iosTest)
        // The trademark samples of iOS's test, all of them.
        fun samples(name: String) = Regex(""""((?:[^"\\]|\\.)*)"""").findAll(
            iosTest.substringAfter("let $name: [String] = [").substringBefore("\n        ]").replace(Regex("(?m)^\\s*//.*$"), ""),
        ).map { it.groupValues[1] }.toList()
        val forbidden = samples("forbiddenSamples")
        val safe = samples("safeSamples")
        assertEquals(58, forbidden.size)
        assertEquals(13, safe.size)
        for (sample in forbidden) assertFalse(sample, Engine.trademarkViolations(sample).isEmpty())
        for (sample in safe) assertEquals(sample, emptyList<String>(), Engine.trademarkViolations(sample))
    }
}
