package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.lang.reflect.Modifier
import java.util.concurrent.TimeUnit
import io.github.a91453.railwaygame.AppStoreIAPEntitlementEngine as Engine
import io.github.a91453.railwaygame.AppStoreIAPEntitlementRegistry as Registry
import io.github.a91453.railwaygame.AppStoreIAPLedger as Ledger
import io.github.a91453.railwaygame.AppStoreIAPNetwork as Network
import io.github.a91453.railwaygame.AppStoreIAPOfflineAccess as Access
import io.github.a91453.railwaygame.AppStoreIAPProduct as Product
import io.github.a91453.railwaygame.AppStoreIAPProductKind as Kind
import io.github.a91453.railwaygame.AppStoreIAPPurchaseVerdict as Verdict
import io.github.a91453.railwaygame.AppStoreIAPRegion as Region
import io.github.a91453.railwaygame.AppStoreIAPRestoreOutcome as Outcome
import io.github.a91453.railwaygame.AppStoreIAPSaveStatus as SaveStatus
import io.github.a91453.railwaygame.AppStoreIAPStarterFallbackInput as Fallback
import io.github.a91453.railwaygame.AppStoreIAPStarterRegionSource as Source
import io.github.a91453.railwaygame.AppStoreIAPTransactionEvent as Event
import io.github.a91453.railwaygame.AppStoreIAPTransactionState as State

/**
 * Decision 2120: the 1:1 Android port of
 * `Tests/GamePresentationTests/AppStoreIAPEntitlementTests.swift` (iOS
 * decisions 1522 / 1649 / 1656 / 1856). Every iOS test has a test of the same
 * name here, with the same inputs and the same answers; the tests after them
 * read the Swift sources, decision 1656 and the Python audit so that a change
 * on either side turns this file red.
 */
class AppStoreIAPEntitlementEngineTest {
    private companion object {
        const val SPEC_PATH = "Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift"
        const val ENGINE_PATH = "Sources/GamePresentation/AppStoreIAPEntitlementEngine.swift"
        const val TESTS_PATH = "Tests/GamePresentationTests/AppStoreIAPEntitlementTests.swift"
        const val DECISION_PATH = "docs/decisions/1656.md"
        const val ANDROID_DECISION_PATH = "docs/decisions/2120.md"
        const val AUDIT_PATH = "tools/ui-checks/iap_entitlement_restore_audit.py"

        /** The number `tools/ui-checks/iap_entitlement_restore_audit.py --check` recomputes. */
        const val PYTHON_AUDIT_DIGEST: ULong = 0x1f79_ddca_b9e3_6764uL

        /**
         * FNV-1a 64 of the iOS files with whole-line comments and every
         * whitespace removed. When one turns red, port the iOS change first,
         * then update the lock.
         */
        val SWIFT_SOURCE_LOCKS: Map<String, ULong> = mapOf(
            SPEC_PATH to 0x8ec4_f75f_1886_8643uL,
            ENGINE_PATH to 0xb35c_6f51_0417_78b3uL,
            TESTS_PATH to 0x9823_48c8_ab5c_14dbuL,
        )

        fun repositoryText(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()
    }

    private fun ledger(events: List<Event>, fallback: Fallback = Fallback(), verifiedAt: Long = 0): Ledger =
        Ledger(events = events, starterFallback = fallback, lastVerifiedAtUnixSec = verifiedAt)

    private fun ev(id: Long, at: Long, product: Product, state: State) = Event(id, at, product, state)

    private val bundle get() = Product.bundle

    private fun starter(region: Region) = Product.starter(region)

    private val allRegions get() = Region.entries.toList()

    // region Registry

    @Test
    fun testRegistryIsComplete() {
        assertEquals(1522, Registry.DECISION_NUMBER)
        assertEquals(1649, Registry.ALIGNED_DECISION_NUMBER)
        assertEquals(listOf(Region.TAIWAN, Region.HONG_KONG, Region.KYUSHU_YAMAGUCHI, Region.KANSAI), Registry.regions)
        assertEquals(listOf(0, 1, 2, 3), Registry.regions.map { it.order })
        assertEquals(listOf(Kind.STARTER_FREE_REGION, Kind.ALL_REGIONS_BUNDLE), Registry.productKinds)
        assertEquals(listOf(Kind.ALL_REGIONS_BUNDLE), Registry.storeKitProductKinds)
        assertEquals(
            listOf(
                Source.LAUNCHER_PREFERENCES_FREE_MAP,
                Source.KEYCHAIN_FREE_MAP,
                Source.AIR_ROUTES_OPENED_FIRST,
                Source.EARLIEST_REAL_WORLD_SAVE,
                Source.UNSELECTED_FIRST_LAUNCH,
            ),
            Registry.starterRegionSources,
        )
        assertEquals(
            listOf(State.VERIFIED_ACTIVE, State.PENDING_ASK_TO_BUY, State.REVOKED_REFUNDED, State.UNVERIFIED_SIGNATURE_REJECTED),
            Registry.transactionStates,
        )
        assertEquals(
            listOf(
                Verdict.ALLOWED_PURCHASE,
                Verdict.ALLOWED_FREE_CLAIM,
                Verdict.ALREADY_OWNED_BLOCKED,
                Verdict.AWAITING_APPROVAL_BLOCKED,
                Verdict.REFUNDED_REGION_NOT_ELIGIBLE,
                Verdict.STARTER_ALREADY_LOCKED_BLOCKED,
                Verdict.NOT_PURCHASABLE,
            ),
            Verdict.entries.toList(),
        )
        assertEquals(36500L, Registry.OFFLINE_GRACE_DAYS)
        assertEquals(3_153_600_000L, Registry.OFFLINE_GRACE_SECONDS)
        assertEquals(15000L, Registry.ALL_REGIONS_BUNDLE_EARLY_BIRD_PRICE_MINOR_UNITS)
        assertEquals(22000L, Registry.ALL_REGIONS_BUNDLE_EXPANSION_PRICE_MINOR_UNITS)
        assertEquals(15000L, Registry.ALL_REGIONS_BUNDLE_PRICE_MINOR_UNITS)
        assertEquals(0, Registry.SAVE_FILES_DELETED_BY_ENGINE)
        assertEquals(listOf(AppStoreIAPSaveFileAction.KEEP_UNTOUCHED), AppStoreIAPSaveFileAction.entries.toList())

        val caseIDs = Registry.standardCases.map { it.id }
        assertEquals((1..16).map { "C%02d".format(it) }, caseIDs)
        assertEquals((1..12).map { "S%02d".format(it) }, Registry.reviewScenarios.map { it.id })
        for (scenario in Registry.reviewScenarios) {
            assertTrue(scenario.id, scenario.caseID in caseIDs)
        }
        val resolvedKeys = Registry.resolvedOwnerDecisions.map { it.key }.toSet()
        assertEquals(
            setOf("productLineup", "allRegionsBundlePriceMinorUnits", "trainCatalogAndTrademarkPolicy", "revokedSavePolicy", "starterRegionChoice"),
            resolvedKeys,
        )
        val pendingKeys = Registry.pendingOwnerDecisions.map { it.key }.toSet()
        assertTrue(pendingKeys.containsAll(listOf("appStoreProductIdentifiers", "familySharingEnrollment", "legacyFreeUpgradeFirstLockedBuild")))
        assertTrue(Registry.pendingOwnerDecisions.all { it.gameDefault.isNotEmpty() })
    }

    @Test
    fun testProductKeysRoundTripAndRejectRetiredCatalogEntries() {
        val products = Region.entries.map { starter(it) } + bundle
        for (product in products) {
            assertTrue(product.isWellFormed)
            assertEquals(product, Product.fromKey(product.key))
            assertEquals(product.kind == Kind.ALL_REGIONS_BUNDLE, product.isStoreKitProduct)
        }
        assertEquals(5, products.map { it.sortIndex }.toSet().size)
        assertNull(Product.fromKey("regionPack.taiwan"))
        assertNull(Product.fromKey("regionPack.kansai"))
        assertNull(Product.fromKey("starterFreeRegion.japanTokyo"))
        assertNull(Product.fromKey("starterFreeRegion.japanNagoya"))
        assertNull(Product.fromKey("starterFreeRegion.japanKansai"))
        assertNull(Product.fromKey("starterFreeRegion.rovaniemi"))
        assertNull(Product.fromKey("allRegionsBundle.taiwan"))
        assertFalse(Product(Kind.ALL_REGIONS_BUNDLE, Region.TAIWAN).isWellFormed)
        assertFalse(Product(Kind.STARTER_FREE_REGION, null).isWellFormed)
    }

    // endregion
    // region Five-layer local/keystore free starter

    @Test
    fun testFiveLayerStarterFallbackPriorityOrder() {
        val empty = Engine.resolveStarter(Fallback())
        assertNull(empty.region)
        assertEquals(Source.UNSELECTED_FIRST_LAUNCH, empty.source)
        assertFalse(empty.isLocked)

        val layer4 = Engine.resolveStarter(Fallback(earliestRealWorldSave = Region.KANSAI))
        assertEquals(Region.KANSAI, layer4.region)
        assertEquals(Source.EARLIEST_REAL_WORLD_SAVE, layer4.source)
        assertTrue(layer4.isLocked)

        val layer3 = Engine.resolveStarter(Fallback(airRoutesOpenedFirst = Region.KYUSHU_YAMAGUCHI, earliestRealWorldSave = Region.KANSAI))
        assertEquals(Region.KYUSHU_YAMAGUCHI, layer3.region)
        assertEquals(Source.AIR_ROUTES_OPENED_FIRST, layer3.source)

        val layer2 = Engine.resolveStarter(
            Fallback(keychainFreeMap = Region.HONG_KONG, airRoutesOpenedFirst = Region.KYUSHU_YAMAGUCHI, earliestRealWorldSave = Region.KANSAI),
        )
        assertEquals(Region.HONG_KONG, layer2.region)
        assertEquals(Source.KEYCHAIN_FREE_MAP, layer2.source)

        val layer1 = Engine.resolveStarter(
            Fallback(
                launcherPreferencesFreeMap = Region.TAIWAN,
                keychainFreeMap = Region.HONG_KONG,
                airRoutesOpenedFirst = Region.KYUSHU_YAMAGUCHI,
                earliestRealWorldSave = Region.KANSAI,
            ),
        )
        assertEquals(Region.TAIWAN, layer1.region)
        assertEquals(Source.LAUNCHER_PREFERENCES_FREE_MAP, layer1.source)
    }

    @Test
    fun testStarterRegionIsClaimedLocallyWithoutTierZeroIAP() {
        val first = Engine.claimStarter(Region.TAIWAN, Ledger())
        assertEquals(Verdict.ALLOWED_FREE_CLAIM, first.verdict)
        assertTrue("Free starter must not require a zero-price store transaction", first.ledger.events.isEmpty())
        assertEquals(Region.TAIWAN, first.ledger.starterFallback.launcherPreferencesFreeMap)
        assertEquals(Region.TAIWAN, first.ledger.starterFallback.keychainFreeMap)

        val snap = Engine.snapshot(first.ledger)
        assertEquals(Region.TAIWAN, snap.starterRegion)
        assertEquals(Source.LAUNCHER_PREFERENCES_FREE_MAP, snap.starterSource)
        assertTrue(snap.starterRegionLocked)
        assertEquals(listOf(Region.TAIWAN), snap.ownedRegions)
        assertEquals(0, snap.verifiedActiveCount)

        val again = Engine.claimStarter(Region.KYUSHU_YAMAGUCHI, first.ledger)
        assertEquals(Verdict.STARTER_ALREADY_LOCKED_BLOCKED, again.verdict)
        assertEquals(first.ledger, again.ledger)
        assertEquals(Verdict.ALREADY_OWNED_BLOCKED, Engine.claimStarter(Region.TAIWAN, first.ledger).verdict)

        // A bundle owner does not spend or mutate the free pick.
        val bundleOwner = ledger(listOf(ev(9, 5, bundle, State.VERIFIED_ACTIVE)))
        assertEquals(Verdict.ALREADY_OWNED_BLOCKED, Engine.claimStarter(Region.HONG_KONG, bundleOwner).verdict)
        assertFalse(Engine.snapshot(bundleOwner).starterRegionLocked)
    }

    @Test
    fun testTwoLegacyStarterRecordsGrantOnlyTheEarliest() {
        val snap = Engine.snapshot(
            ledger(
                listOf(
                    ev(2, 100, starter(Region.TAIWAN), State.VERIFIED_ACTIVE),
                    ev(1, 100, starter(Region.HONG_KONG), State.VERIFIED_ACTIVE),
                    ev(3, 90, starter(Region.KANSAI), State.VERIFIED_ACTIVE),
                ),
            ),
        )
        assertEquals(Region.KANSAI, snap.starterRegion)
        assertEquals(Source.KEYCHAIN_FREE_MAP, snap.starterSource)
        assertEquals(listOf(Region.KANSAI), snap.ownedRegions)
    }

    // endregion
    // region Single-bundle 1A purchase guard

    @Test
    fun testBundleIsSinglePurchasableProductAndNeverChargedTwice() {
        val starterLedger = Engine.claimStarter(Region.TAIWAN, Ledger()).ledger
        assertEquals(Verdict.NOT_PURCHASABLE, Engine.evaluatePurchase(starter(Region.TAIWAN), starterLedger).verdict)
        assertEquals(Verdict.NOT_PURCHASABLE, Engine.evaluatePurchase(starter(Region.KANSAI), starterLedger).verdict)
        assertEquals(0L, Engine.evaluatePurchase(starter(Region.KANSAI), starterLedger).chargeMinorUnits)

        val allowed = Engine.evaluatePurchase(bundle, starterLedger)
        assertEquals(Verdict.ALLOWED_PURCHASE, allowed.verdict)
        assertEquals(Registry.ALL_REGIONS_BUNDLE_EARLY_BIRD_PRICE_MINOR_UNITS, allowed.chargeMinorUnits)

        val bundled = ledger(listOf(ev(7, 7, bundle, State.VERIFIED_ACTIVE)), fallback = starterLedger.starterFallback)
        val blocked = Engine.evaluatePurchase(bundle, bundled)
        assertEquals(Verdict.ALREADY_OWNED_BLOCKED, blocked.verdict)
        assertEquals(0L, blocked.chargeMinorUnits)
    }

    // endregion
    // region Ask to Buy and signatures

    @Test
    fun testAskToBuyKeepsLockedAndDoesNotAskTwice() {
        val pending = ledger(listOf(ev(5, 5, bundle, State.PENDING_ASK_TO_BUY)))
        val snap = Engine.snapshot(pending)
        assertEquals(emptyList<Region>(), snap.ownedRegions)
        assertEquals(listOf(bundle), snap.pendingProducts)
        assertEquals(Verdict.AWAITING_APPROVAL_BLOCKED, Engine.evaluatePurchase(bundle, pending).verdict)
        assertEquals(0L, Engine.evaluatePurchase(bundle, pending).chargeMinorUnits)

        val approved = ledger(pending.events + ev(5, 5, bundle, State.VERIFIED_ACTIVE))
        assertEquals(allRegions, Engine.snapshot(approved).ownedRegions)
        assertEquals(emptyList<Product>(), Engine.snapshot(approved).pendingProducts)
    }

    @Test
    fun testUnverifiedSignaturesNeitherGrantNorRevoke() {
        val forgedGrant = ledger(listOf(ev(8, 8, bundle, State.UNVERIFIED_SIGNATURE_REJECTED)))
        val snap = Engine.snapshot(forgedGrant)
        assertEquals(emptyList<Region>(), snap.ownedRegions)
        assertEquals(1, snap.rejectedKeyCount)

        val forgedRevoke = ledger(
            listOf(ev(9, 9, bundle, State.VERIFIED_ACTIVE), ev(9, 9, bundle, State.UNVERIFIED_SIGNATURE_REJECTED)),
        )
        assertEquals(allRegions, Engine.snapshot(forgedRevoke).ownedRegions)
        assertEquals(0, Engine.snapshot(forgedRevoke).rejectedKeyCount)

        val malformed = ledger(
            listOf(
                ev(0, 9, bundle, State.VERIFIED_ACTIVE),
                ev(3, -1, bundle, State.VERIFIED_ACTIVE),
                ev(4, 9, Product(Kind.ALL_REGIONS_BUNDLE, Region.TAIWAN), State.VERIFIED_ACTIVE),
            ),
        )
        assertEquals(emptyList<Region>(), Engine.snapshot(malformed).ownedRegions)
        assertEquals(3, Engine.snapshot(malformed).rejectedKeyCount)

        val conflicting = ledger(
            listOf(ev(6, 6, bundle, State.VERIFIED_ACTIVE), ev(6, 6, starter(Region.HONG_KONG), State.VERIFIED_ACTIVE)),
        )
        assertEquals(emptyList<Region>(), Engine.snapshot(conflicting).ownedRegions)
        assertEquals(1, Engine.snapshot(conflicting).conflictingKeyCount)
    }

    // endregion
    // region 4A refunds

    @Test
    fun testRefund4AKeepsExistingSavesPlayableAndSaveableAndOnlyLocksNewGames() {
        val refunded = ledger(
            listOf(ev(2, 2, bundle, State.VERIFIED_ACTIVE), ev(2, 2, bundle, State.REVOKED_REFUNDED)),
            fallback = Fallback(launcherPreferencesFreeMap = Region.TAIWAN, keychainFreeMap = Region.TAIWAN),
        )
        val snap = Engine.snapshot(refunded)
        assertEquals(listOf(Region.TAIWAN), snap.ownedRegions)
        assertEquals(listOf(bundle), snap.revokedProducts)
        assertEquals(
            listOf(
                SaveStatus.PLAYABLE,
                SaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED,
                SaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED,
                SaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED,
            ),
            snap.saves.map { it.status },
        )
        assertTrue(snap.saves.all { it.fileAction == AppStoreIAPSaveFileAction.KEEP_UNTOUCHED })
        for (save in snap.saves.filter { it.region != Region.TAIWAN }) {
            assertTrue(save.region.rawValue, save.status.canLoadAndPlayExistingSave)
            assertTrue(save.region.rawValue, save.status.canSaveExistingGame)
            assertFalse(save.region.rawValue, save.status.canStartNewGame)
        }
        assertTrue(snap.saves[0].status.canStartNewGame)
        assertEquals(Verdict.ALLOWED_PURCHASE, Engine.evaluatePurchase(bundle, refunded).verdict)

        val rebought = ledger(refunded.events + ev(3, 50, bundle, State.VERIFIED_ACTIVE), fallback = refunded.starterFallback)
        assertTrue(Engine.snapshot(rebought).saves.all { it.status == SaveStatus.PLAYABLE && it.status.canStartNewGame })
    }

    @Test
    fun testRevokedOlderBundleStillProtectedByActiveRepurchasedBundle() {
        val union = ledger(
            listOf(
                ev(2, 2, bundle, State.VERIFIED_ACTIVE),
                ev(2, 2, bundle, State.REVOKED_REFUNDED),
                ev(3, 3, bundle, State.VERIFIED_ACTIVE),
            ),
        )
        val snap = Engine.snapshot(union)
        assertEquals(allRegions, snap.ownedRegions)
        assertTrue(snap.saves.all { it.status == SaveStatus.PLAYABLE })
        assertTrue(snap.ownership.all { it.viaBundle })
    }

    @Test
    fun testRefundedBundleWithoutStarterBlocksClaimStarterForAllRegionsAndAllowsRepurchase() {
        val refunded = ledger(listOf(ev(3001, 1000, bundle, State.VERIFIED_ACTIVE), ev(3001, 1000, bundle, State.REVOKED_REFUNDED)))
        val snap = Engine.snapshot(refunded)
        assertEquals(emptyList<Region>(), snap.ownedRegions)
        assertNull(snap.starterRegion)
        assertFalse(snap.starterRegionLocked)
        assertEquals(allRegions, snap.revokedRegions)

        for (region in Region.entries) {
            val attempt = Engine.claimStarter(region, refunded)
            assertEquals(region.rawValue, Verdict.REFUNDED_REGION_NOT_ELIGIBLE, attempt.verdict)
            assertEquals("Blocked claim must not mutate ledger for ${region.rawValue}", refunded, attempt.ledger)
        }

        // Repurchasing the bundle remains allowed and restores all regions.
        val repurchase = Engine.evaluatePurchase(bundle, refunded)
        assertEquals(Verdict.ALLOWED_PURCHASE, repurchase.verdict)
        assertEquals(Registry.ALL_REGIONS_BUNDLE_PRICE_MINOR_UNITS, repurchase.chargeMinorUnits)

        // Restoring only the refunded bundle finds zero paid purchases and keeps starter claims blocked.
        val restoreRefundedOnly = Engine.restorePurchases(Ledger(), Network.ONLINE, refunded.events, 5000)
        assertEquals(Outcome.NoPurchasesFound, restoreRefundedOnly.outcome)
        assertEquals(Verdict.REFUNDED_REGION_NOT_ELIGIBLE, Engine.claimStarter(Region.TAIWAN, restoreRefundedOnly.ledger).verdict)

        // Restoring a fresh repurchased bundle unlocks all 4 regions; a claim then reports alreadyOwnedBlocked.
        val restored = Engine.restorePurchases(refunded, Network.ONLINE, listOf(ev(3002, 4000, bundle, State.VERIFIED_ACTIVE)), 6000)
        assertEquals(Outcome.RestoredCount(1), restored.outcome)
        assertEquals(allRegions, Engine.snapshot(restored.ledger).ownedRegions)
        assertEquals(Verdict.ALREADY_OWNED_BLOCKED, Engine.claimStarter(Region.KANSAI, restored.ledger).verdict)
    }

    @Test
    fun testRefundedBundlePreservesPriorStarterAndBlocksOtherRefundedRegions() {
        val claimed = Engine.claimStarter(Region.TAIWAN, Ledger()).ledger
        val refunded = ledger(
            listOf(ev(3001, 2000, bundle, State.VERIFIED_ACTIVE), ev(3001, 2000, bundle, State.REVOKED_REFUNDED)),
            fallback = claimed.starterFallback,
        )
        val snap = Engine.snapshot(refunded)
        assertEquals(listOf(Region.TAIWAN), snap.ownedRegions)
        assertEquals(Region.TAIWAN, snap.starterRegion)
        assertTrue(snap.starterRegionLocked)
        assertEquals(allRegions, snap.revokedRegions)

        // The claimed starter stays owned and reports alreadyOwnedBlocked.
        assertEquals(Verdict.ALREADY_OWNED_BLOCKED, Engine.claimStarter(Region.TAIWAN, refunded).verdict)
        // Other regions covered by the refunded bundle report refundedRegionNotEligible.
        for (region in listOf(Region.HONG_KONG, Region.KYUSHU_YAMAGUCHI, Region.KANSAI)) {
            val attempt = Engine.claimStarter(region, refunded)
            assertEquals(region.rawValue, Verdict.REFUNDED_REGION_NOT_ELIGIBLE, attempt.verdict)
            assertEquals(refunded, attempt.ledger)
        }
    }

    @Test
    fun testSingleRegionRevokedStarterBlocksRefundedRegionAndLocksUnrefundedRegionPerSpec() {
        val singleRevoked = ledger(listOf(ev(1001, 1000, starter(Region.TAIWAN), State.REVOKED_REFUNDED)))
        val snap = Engine.snapshot(singleRevoked)
        assertEquals(emptyList<Region>(), snap.ownedRegions)
        assertEquals(listOf(Region.TAIWAN), snap.revokedRegions)
        assertTrue(snap.starterRegionLocked)

        val refundedAttempt = Engine.claimStarter(Region.TAIWAN, singleRevoked)
        assertEquals(Verdict.REFUNDED_REGION_NOT_ELIGIBLE, refundedAttempt.verdict)
        assertEquals(singleRevoked, refundedAttempt.ledger)

        // Unrefunded other regions follow the starter-slot-locked rule without mutating the ledger.
        for (other in listOf(Region.HONG_KONG, Region.KYUSHU_YAMAGUCHI, Region.KANSAI)) {
            val attempt = Engine.claimStarter(other, singleRevoked)
            assertEquals(other.rawValue, Verdict.STARTER_ALREADY_LOCKED_BLOCKED, attempt.verdict)
            assertEquals(singleRevoked, attempt.ledger)
        }
    }

    @Test
    fun testPendingOrUnverifiedBundleDoesNotBlockFreeStarterClaim() {
        val pending = ledger(listOf(ev(2001, 1000, bundle, State.PENDING_ASK_TO_BUY)))
        assertEquals(emptyList<Region>(), Engine.snapshot(pending).revokedRegions)
        val claimedPending = Engine.claimStarter(Region.KANSAI, pending)
        assertEquals(Verdict.ALLOWED_FREE_CLAIM, claimedPending.verdict)
        assertEquals(listOf(Region.KANSAI), Engine.snapshot(claimedPending.ledger).ownedRegions)

        val forged = ledger(listOf(ev(2002, 1000, bundle, State.UNVERIFIED_SIGNATURE_REJECTED)))
        assertEquals(emptyList<Region>(), Engine.snapshot(forged).revokedRegions)
        val claimedForged = Engine.claimStarter(Region.HONG_KONG, forged)
        assertEquals(Verdict.ALLOWED_FREE_CLAIM, claimedForged.verdict)
        assertEquals(listOf(Region.HONG_KONG), Engine.snapshot(claimedForged.ledger).ownedRegions)
    }

    @Test
    fun testPostPurchaseLegacyStarterEventCannotReclaimRefundedBundleRegion() {
        // A legacy starter record at or after a paid bundle is ignored.
        val postPurchase = ledger(
            listOf(
                ev(3001, 100, bundle, State.VERIFIED_ACTIVE),
                ev(3001, 100, bundle, State.REVOKED_REFUNDED),
                ev(9001, 250, starter(Region.KANSAI), State.VERIFIED_ACTIVE),
            ),
        )
        val postSnap = Engine.snapshot(postPurchase)
        assertEquals(emptyList<Region>(), postSnap.ownedRegions)
        assertNull(postSnap.starterRegion)
        assertFalse(postSnap.starterRegionLocked)
        assertEquals(Verdict.REFUNDED_REGION_NOT_ELIGIBLE, Engine.claimStarter(Region.KANSAI, postPurchase).verdict)

        // Contrast: a legacy starter record strictly before the bundle is still preserved after the refund.
        val prePurchase = ledger(
            listOf(
                ev(1001, 50, starter(Region.TAIWAN), State.VERIFIED_ACTIVE),
                ev(3001, 100, bundle, State.VERIFIED_ACTIVE),
                ev(3001, 100, bundle, State.REVOKED_REFUNDED),
            ),
        )
        val preSnap = Engine.snapshot(prePurchase)
        assertEquals(listOf(Region.TAIWAN), preSnap.ownedRegions)
        assertEquals(Region.TAIWAN, preSnap.starterRegion)
        assertTrue(preSnap.starterRegionLocked)
        assertEquals(Verdict.ALREADY_OWNED_BLOCKED, Engine.claimStarter(Region.TAIWAN, prePurchase).verdict)
        assertEquals(Verdict.REFUNDED_REGION_NOT_ELIGIBLE, Engine.claimStarter(Region.KANSAI, prePurchase).verdict)
    }

    /** iOS decision 1856: a family share that ended is no refund: the regions lock, saves go on, the free pick stays. */
    @Test
    fun testAnEndedFamilyShareCostsNoFreePick() {
        var shared = ledger(listOf(ev(3001, 100, bundle, State.VERIFIED_ACTIVE), ev(3001, 100, bundle, State.REVOKED_REFUNDED)))
        assertEquals("not marked: a refund", Verdict.REFUNDED_REGION_NOT_ELIGIBLE, Engine.claimStarter(Region.KANSAI, shared).verdict)

        shared = shared.copy(familySharedOriginalIDs = setOf(3001L))
        val snap = Engine.snapshot(shared)
        assertEquals(emptyList<Region>(), snap.ownedRegions)
        assertEquals(emptyList<Product>(), snap.revokedProducts)
        assertFalse(snap.starterRegionLocked)
        assertEquals(setOf(SaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED), snap.saves.map { it.status }.toSet())
        assertEquals(Verdict.ALLOWED_PURCHASE, Engine.evaluatePurchase(bundle, shared).verdict)
        val claim = Engine.claimStarter(Region.KANSAI, shared)
        assertEquals(Verdict.ALLOWED_FREE_CLAIM, claim.verdict)
        assertEquals(listOf(Region.KANSAI), Engine.snapshot(claim.ledger).ownedRegions)

        // With a refund of the account's own beside it, still refused.
        shared = shared.copy(events = shared.events + ev(1001, 50, bundle, State.REVOKED_REFUNDED))
        assertEquals(Verdict.REFUNDED_REGION_NOT_ELIGIBLE, Engine.claimStarter(Region.KANSAI, shared).verdict)
    }

    /** iOS decision 1856: an older ledger reads as one with no family share, and one without is written as before. */
    @Test
    fun testLedgersWithoutFamilySharesKeepTheirFormat() {
        val old = """{"events":[],"lastVerifiedAtUnixSec":7,"starterFallback":{"keychainFreeMap":"taiwan"}}"""
        var decoded = assertNotNullAndGet(AppStoreIAPEntitlementCodec.decodeLedger(old))
        assertEquals(emptySet<Long>(), decoded.familySharedOriginalIDs)
        assertEquals(old, AppStoreIAPEntitlementCodec.encode(decoded))
        decoded = decoded.copy(familySharedOriginalIDs = setOf(9L, 3L))
        assertEquals(decoded, AppStoreIAPEntitlementCodec.decodeLedger(AppStoreIAPEntitlementCodec.encode(decoded)))
        assertTrue(AppStoreIAPEntitlementCodec.encode(decoded).contains(""""familySharedOriginalIDs":[3,9]"""))
    }

    // endregion
    // region Offline

    @Test
    fun testOfflineNeverLocksBoughtRegions() {
        val cache = ledger(
            listOf(ev(2, 2, bundle, State.VERIFIED_ACTIVE)),
            fallback = Fallback(launcherPreferencesFreeMap = Region.TAIWAN, keychainFreeMap = Region.TAIWAN),
            verifiedAt = 10_000,
        )
        val times = listOf(
            0L, 9_999L, 10_000L, 10_000L + 3 * 86_400L, 10_000L + Registry.OFFLINE_GRACE_SECONDS,
            10_000L + Registry.OFFLINE_GRACE_SECONDS + 1, Long.MAX_VALUE, Long.MIN_VALUE,
        )
        for (now in times) {
            val result = Engine.evaluateAccess(cache, Network.OFFLINE, now)
            assertEquals("now $now", allRegions, result.playableRegions)
            assertEquals("offline never rewrites the cache", cache, result.ledger)
            assertTrue(result.elapsedDays >= 0)
        }
        assertEquals(Access.CACHED_PLAYABLE, Engine.evaluateAccess(cache, Network.OFFLINE, 5_000).access)
        assertEquals(
            Access.CACHED_PLAYABLE,
            Engine.evaluateAccess(cache, Network.OFFLINE, 10_000 + Registry.OFFLINE_GRACE_SECONDS).access,
        )
        assertEquals(
            Access.CACHED_PLAYABLE_REVERIFY_WHEN_ONLINE,
            Engine.evaluateAccess(cache, Network.OFFLINE, 10_000 + Registry.OFFLINE_GRACE_SECONDS + 1).access,
        )
        val online = Engine.evaluateAccess(cache, Network.ONLINE, 20_000)
        assertEquals(Access.VERIFIED_ONLINE, online.access)
        assertEquals(20_000L, online.ledger.lastVerifiedAtUnixSec)
        assertEquals(10_000L, Engine.evaluateAccess(cache, Network.ONLINE, 5).ledger.lastVerifiedAtUnixSec)
    }

    // endregion
    // region Restore

    @Test
    fun testRestoreHasExactlyThreeOutcomesAndCountsOnlyStoreKitProducts() {
        val local = ledger(
            emptyList(),
            fallback = Fallback(launcherPreferencesFreeMap = Region.TAIWAN, keychainFreeMap = Region.TAIWAN),
            verifiedAt = 100,
        )
        val fetched = listOf(
            ev(1, 1, starter(Region.TAIWAN), State.VERIFIED_ACTIVE),
            ev(2, 2, bundle, State.VERIFIED_ACTIVE),
            ev(3, 3, bundle, State.REVOKED_REFUNDED),
            ev(4, 4, bundle, State.PENDING_ASK_TO_BUY),
            ev(5, 5, bundle, State.UNVERIFIED_SIGNATURE_REJECTED),
        )
        val restored = Engine.restorePurchases(Ledger(), Network.ONLINE, fetched, 500)
        assertEquals(Outcome.RestoredCount(1), restored.outcome)
        assertEquals("restoredCount(1)", restored.outcome.label)
        assertEquals(allRegions, Engine.snapshot(restored.ledger).ownedRegions)
        assertEquals(500L, restored.ledger.lastVerifiedAtUnixSec)

        val starterOnly = Engine.restorePurchases(Ledger(), Network.ONLINE, listOf(ev(1, 1, starter(Region.HONG_KONG), State.VERIFIED_ACTIVE)), 500)
        assertEquals(Outcome.NoPurchasesFound, starterOnly.outcome)

        val none = Engine.restorePurchases(Ledger(), Network.ONLINE, emptyList(), 500)
        assertEquals(Outcome.NoPurchasesFound, none.outcome)
        assertEquals("noPurchasesFound", none.outcome.label)

        val offline = Engine.restorePurchases(local, Network.OFFLINE, fetched, 500)
        assertEquals(Outcome.NetworkUnavailableKeptLocalCache, offline.outcome)
        assertEquals(local, offline.ledger)
        assertEquals(listOf(Region.TAIWAN), Engine.snapshot(offline.ledger).ownedRegions)

        val twice = Engine.restorePurchases(restored.ledger, Network.ONLINE, fetched, 600)
        assertEquals(Engine.snapshot(restored.ledger), Engine.snapshot(twice.ledger))
    }

    // endregion
    // region Idempotency

    @Test
    fun testMergeIgnoresOrderAndRepetition() {
        val events = listOf(
            ev(2, 2, bundle, State.PENDING_ASK_TO_BUY),
            ev(2, 2, bundle, State.VERIFIED_ACTIVE),
            ev(3, 3, bundle, State.VERIFIED_ACTIVE),
            ev(3, 3, bundle, State.REVOKED_REFUNDED),
            ev(4, 4, bundle, State.UNVERIFIED_SIGNATURE_REJECTED),
        )
        val reference = Engine.merge(events)
        val orders = permutations(events.indices.toList())
        assertEquals(120, orders.size)
        for (order in orders) {
            val shuffled = order.map { events[it] }
            assertEquals("$order", reference, Engine.merge(shuffled))
            assertEquals("replayed $order", reference, Engine.merge(shuffled + shuffled))
        }
        assertEquals(Engine.snapshot(ledger(events)), Engine.snapshot(ledger(events + events.reversed())))
        assertEquals(listOf(State.VERIFIED_ACTIVE, State.REVOKED_REFUNDED), reference.records.map { it.state })
        assertEquals(1, reference.rejectedKeyCount)
    }

    /** Every order of [items], in a fixed sequence (no randomness). */
    private fun permutations(items: List<Int>): List<List<Int>> {
        if (items.size <= 1) return listOf(items)
        val result = ArrayList<List<Int>>()
        for ((index, item) in items.withIndex()) {
            val rest = items.toMutableList().also { it.removeAt(index) }
            for (tail in permutations(rest)) result.add(listOf(item) + tail)
        }
        return result
    }

    // endregion
    // region Standard cases

    @Test
    fun testSixteenStandardCasesMatchVerbatim() {
        val lines = Engine.standardCaseLines()
        assertEquals(16, lines.size)
        for ((line, item) in lines.zip(Registry.standardCases)) {
            assertEquals(item.id, item.expected, line)
        }
        assertEquals(emptyList<String>(), Engine.selfCheck())
    }

    @Test
    fun testDigestMatchesThePythonAuditAndDecisionDoc() {
        assertEquals(0xcbf2_9ce4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals(0xaf63_dc4c_8601_ec8cuL, Engine.fnv1a64("a"))
        assertEquals(0x8594_4171_f739_67e8uL, Engine.fnv1a64("foobar"))
        val lines = Engine.standardCaseLines()
        assertEquals(Registry.STANDARD_CASES_DIGEST_FNV1A64, Engine.fnv1a64(lines.joinToString("\n")))
        assertEquals(PYTHON_AUDIT_DIGEST, Registry.STANDARD_CASES_DIGEST_FNV1A64)

        val decision = repositoryText(DECISION_PATH)
        assertTrue(decision.startsWith("### 1656. "))
        val block = decision.split("```text-iap-entitlement\n").drop(1).firstOrNull()?.split("```")?.firstOrNull()
        assertNotNull(block)
        assertEquals(lines, block!!.split("\n").filter { it.isNotEmpty() })
    }

    @Test
    fun testPythonAuditAgrees() {
        val candidates = listOf("/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3")
        val python = candidates.firstOrNull { File(it).canExecute() }
        assumeTrue("python3 is not installed", python != null)
        val script = StringsAndWiringTestSources.repositoryFile(AUDIT_PATH).path
        fun run(flag: String): Pair<Int, List<String>> {
            val process = ProcessBuilder(python, "-I", "-B", script, flag).redirectErrorStream(false).start()
            val output = process.inputStream.bufferedReader(Charsets.UTF_8).readText()
            assertTrue("audit timed out", process.waitFor(60, TimeUnit.SECONDS))
            return process.exitValue() to output.split("\n").filter { it.isNotEmpty() }
        }
        val (linesStatus, printed) = run("--print-lines")
        assertEquals(0, linesStatus)
        assertEquals(Engine.standardCaseLines(), printed.dropLast(1))
        assertEquals("digest 0x%016x".format(Registry.STANDARD_CASES_DIGEST_FNV1A64.toLong()), printed.last())
        val (checkStatus, report) = run("--check")
        assertEquals(report.joinToString("\n"), 0, checkStatus)
    }

    @Test
    fun testScriptErrorsAreReported() {
        assertThrows(AppStoreIAPScriptError::class.java) { Engine.run("X", "teleport taiwan") }
        assertThrows(AppStoreIAPScriptError::class.java) { Engine.run("X", "buy regionPack.taiwan") }
        assertThrows(AppStoreIAPScriptError::class.java) { Engine.run("X", "claim japanTokyo") }
        assertThrows(AppStoreIAPScriptError::class.java) { Engine.run("X", "fallback unknown taiwan") }
        assertThrows(AppStoreIAPScriptError::class.java) { Engine.run("X", "ev 1 1 allRegionsBundle maybe") }
        assertEquals(
            "X|snap owned=- starter=- source=unselectedFirstLaunch locked=0 bundle=0 pending=- revoked=- saves=- rejected=0 conflicts=0",
            Engine.run("X", "snap"),
        )
    }

    // endregion
    // region Codable

    @Test
    fun testValuesRoundTripThroughJSON() {
        val cache = ledger(
            listOf(ev(2, 2, bundle, State.REVOKED_REFUNDED), ev(3, 3, bundle, State.PENDING_ASK_TO_BUY)),
            fallback = Fallback(launcherPreferencesFreeMap = Region.TAIWAN, keychainFreeMap = Region.TAIWAN),
            verifiedAt = 77,
        )
        assertEquals(cache, AppStoreIAPEntitlementCodec.decodeLedger(AppStoreIAPEntitlementCodec.encode(cache)))
        val snap = Engine.snapshot(cache)
        assertEquals(snap, AppStoreIAPEntitlementCodec.decodeSnapshot(AppStoreIAPEntitlementCodec.encode(snap)))
        for (outcome in listOf(Outcome.RestoredCount(1), Outcome.NoPurchasesFound, Outcome.NetworkUnavailableKeptLocalCache)) {
            assertEquals(outcome, AppStoreIAPEntitlementCodec.decodeRestoreOutcome(AppStoreIAPEntitlementCodec.encode(outcome)))
        }
        val cases = Registry.standardCases
        assertEquals(cases, AppStoreIAPEntitlementCodec.decodeStandardCases(AppStoreIAPEntitlementCodec.encode(cases)))
    }

    // endregion
    // region Android only: the JSON form, as Swift's Codable writes it

    @Test
    fun codecWritesSwiftsKeysAndRefusesWhatSwiftRefuses() {
        assertEquals("""{"restoredCount":{"_0":1}}""", AppStoreIAPEntitlementCodec.encode(Outcome.RestoredCount(1)))
        assertEquals("""{"noPurchasesFound":{}}""", AppStoreIAPEntitlementCodec.encode(Outcome.NoPurchasesFound))
        assertEquals(
            """{"events":[{"key":{"originalTransactionID":5,"purchaseTimestampSec":6},"product":{"kind":"allRegionsBundle"},""" +
                """"state":"verifiedActive"},{"key":{"originalTransactionID":7,"purchaseTimestampSec":8},""" +
                """"product":{"kind":"starterFreeRegion","region":"hongKong"},"state":"pendingAskToBuy"}],""" +
                """"lastVerifiedAtUnixSec":0,"starterFallback":{}}""",
            AppStoreIAPEntitlementCodec.encode(
                ledger(listOf(ev(5, 6, bundle, State.VERIFIED_ACTIVE), ev(7, 8, starter(Region.HONG_KONG), State.PENDING_ASK_TO_BUY))),
            ),
        )
        // A null optional reads as absent, as Swift's decodeIfPresent does.
        assertEquals(
            Ledger(lastVerifiedAtUnixSec = 1),
            AppStoreIAPEntitlementCodec.decodeLedger("""{"events":[],"lastVerifiedAtUnixSec":1,"starterFallback":{"keychainFreeMap":null}}"""),
        )
        for (refused in listOf(
            "",
            "[]",
            """{"events":[],"starterFallback":{}}""",
            """{"events":[],"lastVerifiedAtUnixSec":1}""",
            """{"events":[],"lastVerifiedAtUnixSec":1,"starterFallback":{"keychainFreeMap":"rovaniemi"}}""",
            """{"events":[],"lastVerifiedAtUnixSec":"1","starterFallback":{}}""",
            """{"events":[{"key":{"originalTransactionID":1,"purchaseTimestampSec":1},"product":{"kind":"regionPack"},"state":"verifiedActive"}],"lastVerifiedAtUnixSec":1,"starterFallback":{}}""",
        )) {
            assertNull(refused, AppStoreIAPEntitlementCodec.decodeLedger(refused))
        }
        assertNull(AppStoreIAPEntitlementCodec.decodeRestoreOutcome("""{"noPurchasesFound":{},"restoredCount":{"_0":1}}"""))
        assertNull(AppStoreIAPEntitlementCodec.decodeRestoreOutcome("""{"restoredCount":{}}"""))
        assertEquals("\"a\\/b\\\"c\\\\d\\n\\u0001\"", AppStoreIAPEntitlementCodec.write(JsonValue.Text("a/b\"c\\d\n\u0001")))
    }

    // endregion
    // region Android only: drift against the iOS sources and decision 1672's port

    private fun swiftBlock(text: String, header: String): String {
        val start = text.indexOf(header)
        assertTrue("$header is not in the Swift source", start >= 0)
        val end = text.indexOf("\n}\n", start)
        assertTrue("$header has no end", end > start)
        return text.substring(start, end)
    }

    private fun swiftEnumCases(text: String, name: String): List<String> =
        Regex("""(?m)^\s*case ([a-zA-Z]\w*)""").findAll(swiftBlock(text, "public enum $name:")).map { it.groupValues[1] }.toList()

    private fun swiftStoredFields(text: String, name: String): List<String> =
        Regex("""(?m)^\s*public var (\w+): [^{=\n]+$""").findAll(swiftBlock(text, "public struct $name:")).map { it.groupValues[1] }.toList()

    private fun kotlinFields(type: Class<*>): List<String> =
        type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }.map { it.name }

    @Test
    fun swiftEnumsStructsAndConstantsMatchThePort() {
        val spec = repositoryText(SPEC_PATH)
        val engine = repositoryText(ENGINE_PATH)
        val enums: List<Pair<String, List<String>>> = listOf(
            "IAPRegion" to Region.entries.map { it.rawValue },
            "IAPProductKind" to Kind.entries.map { it.rawValue },
            "IAPStarterRegionSource" to Source.entries.map { it.rawValue },
            "IAPTransactionState" to State.entries.map { it.rawValue },
            "IAPPurchaseVerdict" to Verdict.entries.map { it.rawValue },
            "IAPSaveStatus" to SaveStatus.entries.map { it.rawValue },
            "IAPSaveFileAction" to AppStoreIAPSaveFileAction.entries.map { it.rawValue },
            "IAPNetwork" to Network.entries.map { it.rawValue },
            "IAPOfflineAccess" to Access.entries.map { it.rawValue },
            "IAPRestoreOutcome" to listOf("restoredCount", "noPurchasesFound", "networkUnavailableKeptLocalCache"),
        )
        for ((name, raws) in enums) assertEquals(name, swiftEnumCases(spec, name), raws)
        assertEquals(Outcome::class.java.permittedSubclasses?.size ?: 3, 3)

        val structs: List<Triple<String, String, Class<*>>> = listOf(
            Triple(spec, "IAPProduct", Product::class.java),
            Triple(spec, "IAPStarterFallbackInput", Fallback::class.java),
            Triple(spec, "IAPStarterResolution", AppStoreIAPStarterResolution::class.java),
            Triple(spec, "IAPTransactionKey", AppStoreIAPTransactionKey::class.java),
            Triple(spec, "IAPTransactionEvent", Event::class.java),
            Triple(spec, "IAPLedger", Ledger::class.java),
            Triple(spec, "IAPResolvedOwnerDecision", AppStoreIAPResolvedOwnerDecision::class.java),
            Triple(spec, "IAPPendingOwnerDecision", AppStoreIAPPendingOwnerDecision::class.java),
            Triple(spec, "IAPReviewScenario", AppStoreIAPReviewScenario::class.java),
            Triple(spec, "IAPStandardCase", AppStoreIAPStandardCase::class.java),
            Triple(engine, "IAPMergedRecord", AppStoreIAPMergedRecord::class.java),
            Triple(engine, "IAPMergeResult", AppStoreIAPMergeResult::class.java),
            Triple(engine, "IAPRegionOwnership", AppStoreIAPRegionOwnership::class.java),
            Triple(engine, "IAPRegionSave", AppStoreIAPRegionSave::class.java),
            Triple(engine, "IAPEntitlementSnapshot", AppStoreIAPEntitlementSnapshot::class.java),
            Triple(engine, "IAPPurchaseDecision", AppStoreIAPPurchaseDecision::class.java),
            Triple(engine, "IAPStarterClaimResult", AppStoreIAPStarterClaimResult::class.java),
            Triple(engine, "IAPRestoreResult", AppStoreIAPRestoreResult::class.java),
            Triple(engine, "IAPAccessResult", AppStoreIAPAccessResult::class.java),
        )
        for ((source, name, type) in structs) {
            val swift = swiftStoredFields(source, name)
            assertTrue("$name has no stored fields in Swift", swift.isNotEmpty())
            assertEquals(name, swift, kotlinFields(type))
        }
        assertEquals(listOf("unknownCommand", "badArguments"), Regex("""(?m)^\s*case (\w+)\(String\)""").findAll(engine).map { it.groupValues[1] }.toList())

        val ints = Regex("""static let (\w+)(?:: Int64)? = (\d+)\n""").findAll(spec).associate { it.groupValues[1] to it.groupValues[2].toLong() }
        assertEquals(
            mapOf(
                "decisionNumber" to Registry.DECISION_NUMBER.toLong(),
                "alignedDecisionNumber" to Registry.ALIGNED_DECISION_NUMBER.toLong(),
                "offlineGraceDays" to Registry.OFFLINE_GRACE_DAYS,
                "secondsPerDay" to Registry.SECONDS_PER_DAY,
                "allRegionsBundleEarlyBirdPriceMinorUnits" to Registry.ALL_REGIONS_BUNDLE_EARLY_BIRD_PRICE_MINOR_UNITS,
                "allRegionsBundleExpansionPriceMinorUnits" to Registry.ALL_REGIONS_BUNDLE_EXPANSION_PRICE_MINOR_UNITS,
                "allRegionsBundlePriceMinorUnits" to Registry.ALL_REGIONS_BUNDLE_PRICE_MINOR_UNITS,
                "saveFilesDeletedByEngine" to Registry.SAVE_FILES_DELETED_BY_ENGINE.toLong(),
            ),
            ints,
        )
        assertTrue(spec.contains("static let offlineGraceSeconds: Int64 = offlineGraceDays * secondsPerDay"))
        val digest = Regex("""standardCasesDigestFNV1a64: UInt64 = 0x([0-9a-f_]+)""").find(spec)!!.groupValues[1].replace("_", "")
        assertEquals(Registry.STANDARD_CASES_DIGEST_FNV1A64, digest.toULong(16))

        val ranks = Regex("""case \.(\w+): return (\d)""").findAll(engine.substringAfter("// stateRank:begin").substringBefore("// stateRank:end"))
            .associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(State.entries.associate { it.rawValue to Engine.stateRank(it) }, ranks)
    }

    @Test
    fun swiftTablesMatchThePortVerbatim() {
        val spec = repositoryText(SPEC_PATH)
        val cases = Regex("""IAPStandardCase\(id: "([^"]*)", title: "([^"]*)", script: "([^"]*)", expected: "([^"]*)"\)""")
            .findAll(spec).map { AppStoreIAPStandardCase(it.groupValues[1], it.groupValues[2], it.groupValues[3], it.groupValues[4]) }.toList()
        assertEquals(Registry.standardCases, cases)
        val scenarios = Regex("""IAPReviewScenario\(id: "([^"]*)", title: "([^"]*)", caseID: "([^"]*)"\)""")
            .findAll(spec).map { AppStoreIAPReviewScenario(it.groupValues[1], it.groupValues[2], it.groupValues[3]) }.toList()
        assertEquals(Registry.reviewScenarios, scenarios)
        val resolved = Regex("""IAPResolvedOwnerDecision\(key: "([^"]*)", option: "([^"]*)", value: "([^"]*)", note: "([^"]*)"\)""")
            .findAll(spec).map { AppStoreIAPResolvedOwnerDecision(it.groupValues[1], it.groupValues[2], it.groupValues[3], it.groupValues[4]) }.toList()
        assertEquals(Registry.resolvedOwnerDecisions, resolved)
        val pending = Regex("""IAPPendingOwnerDecision\(key: "([^"]*)", gameDefault: "([^"]*)", note: "([^"]*)"\)""")
            .findAll(spec).map { AppStoreIAPPendingOwnerDecision(it.groupValues[1], it.groupValues[2], it.groupValues[3]) }.toList()
        assertEquals(Registry.pendingOwnerDecisions, pending)
    }

    @Test
    fun everyIOSTestHasATwinOfTheSameName() {
        val swiftTests = Regex("""func (test\w+)\(""").findAll(repositoryText(TESTS_PATH)).map { it.groupValues[1] }.toList()
        assertEquals(25, swiftTests.size)
        val here = AppStoreIAPEntitlementEngineTest::class.java.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        for (name in swiftTests) assertTrue("$name has no Kotlin twin", name in here)

        val swiftEngineFunctions = Regex("""(?m)^    (?:public )?static func (\w+)""").findAll(repositoryText(ENGINE_PATH)).map { it.groupValues[1] }.toSet()
        val kotlinFunctions = Engine::class.java.declaredMethods.map { it.name.substringBefore('$').substringBefore('-') }.toSet()
        for (name in swiftEngineFunctions) assertTrue("Engine.$name is not ported", name in kotlinFunctions)
    }

    @Test
    fun swiftSourcesAreTheOnesThisPortFollows() {
        val actual = SWIFT_SOURCE_LOCKS.keys.associateWith { path ->
            val stripped = repositoryText(path).lines()
                .filterNot { it.trimStart().startsWith("//") }
                .joinToString("") { line -> line.filterNot { it.isWhitespace() } }
            Engine.fnv1a64(stripped)
        }
        val report = actual.entries.joinToString("\n") { (path, hash) -> "$path 0x%016x".format(hash.toLong()) }
        assertEquals(report, SWIFT_SOURCE_LOCKS, actual)
    }

    @Test
    fun agreesWithDecision1672sPortOnEveryScript() {
        assertEquals(IapEntitlementRegistry.standardCases.map { it.expected }, Registry.standardCases.map { it.expected })
        assertEquals(IapEntitlementRegistry.STANDARD_CASES_DIGEST_FNV1A64, Registry.STANDARD_CASES_DIGEST_FNV1A64)
        assertEquals(IapEntitlementEngine.standardCaseLines(), Engine.standardCaseLines())

        // A fixed linear congruential sequence of scripts (no randomness), run by both engines.
        val verbs = listOf(
            "claim taiwan", "claim hongKong", "claim kansai", "claim kyushuYamaguchi",
            "buy allRegionsBundle", "buy starterFreeRegion.kansai", "snap", "replay",
            "ev 3001 3000 allRegionsBundle verifiedActive", "ev 3001 3000 allRegionsBundle revokedRefunded",
            "ev 3002 1000 allRegionsBundle pendingAskToBuy", "ev 3002 1000 allRegionsBundle verifiedActive",
            "ev 1001 500 starterFreeRegion.hongKong verifiedActive", "ev 1001 500 starterFreeRegion.hongKong revokedRefunded",
            "ev 1001 500 allRegionsBundle verifiedActive", "ev 0 5 allRegionsBundle verifiedActive",
            "ev 3003 4000 allRegionsBundle unverifiedSignatureRejected", "fetch 3004 6000 allRegionsBundle verifiedActive",
            "fetch 1002 100 starterFreeRegion.taiwan verifiedActive", "restore online 7000", "restore offline 7000",
            "verified 10000", "access offline 5000", "access offline 3153610001", "access online 9223372036854775807",
            "access offline -9223372036854775808", "fallback keychain kansai", "fallback airroute taiwan",
            "fallback save hongKong", "fallback prefs kyushuYamaguchi", "teleport taiwan",
        )
        var seed = 2120L
        repeat(400) { round ->
            val commands = (0 until 8).map {
                seed = seed * 6364136223846793005L + 1442695040888963407L
                verbs[((seed ushr 33) % verbs.size).toInt()]
            }
            val script = commands.joinToString("; ")
            val ours = runCatching { Engine.run("R$round", script) }
            val theirs = runCatching { IapEntitlementEngine.run("R$round", script) }
            assertEquals(script, theirs.isFailure, ours.isFailure)
            if (ours.isSuccess) assertEquals(script, theirs.getOrNull(), ours.getOrNull())
        }
    }

    @Test
    fun portIsIntegerOnlyClockFreeAndHasNoClassNameClash() {
        val sources = listOf("AppStoreIAPEntitlementSpec.kt", "AppStoreIAPEntitlementEngine.kt")
            .map { StringsAndWiringTestSources.source(it) }
        for (text in sources) {
            val code = text.lines().filterNot { it.trimStart().startsWith("//") || it.trimStart().startsWith("*") }.joinToString("\n")
            assertFalse(Regex("""\b(Float|Double|BigDecimal|toFloat|toDouble)\b""").containsMatchIn(code))
            assertFalse(Regex("""System\.(currentTimeMillis|nanoTime)|Instant\.now|Random\b|import android""").containsMatchIn(code))
        }
        // Two top-level class files whose names differ only in case cannot share a package on a case-insensitive disk.
        val declared = Regex("""(?m)^(?:(?:data |enum |sealed |abstract |open |internal |private |value |annotation )*)(?:class|object|interface) (\w+)""")
        val all = File(StringsAndWiringTestSources.mainDir(), "kotlin/io/github/a91453/railwaygame")
            .listFiles { file -> file.extension == "kt" }!!
            .flatMap { file -> declared.findAll(file.readText()).map { it.groupValues[1] to file.name }.toList() }
        val ours = all.filter { it.second in setOf("AppStoreIAPEntitlementSpec.kt", "AppStoreIAPEntitlementEngine.kt") }.map { it.first }.toSet()
        val others = all.filter { it.second !in setOf("AppStoreIAPEntitlementSpec.kt", "AppStoreIAPEntitlementEngine.kt") }
            .map { it.first.lowercase() }.toSet()
        assertTrue(ours.contains("AppStoreIAPLedger"))
        for (name in ours) assertFalse("$name clashes with another class", name.lowercase() in others)

        val doc = repositoryText(ANDROID_DECISION_PATH)
        assertTrue(doc.startsWith("### 2120. "))
        assertTrue(doc.contains("0x1f79ddcab9e36764"))
    }

    private fun <T> assertNotNullAndGet(value: T?): T {
        assertNotNull(value)
        return value!!
    }

    // endregion
}
