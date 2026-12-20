package io.github.a91453.railwaygame

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1672: the Android `IAP-0b` entitlement contract ([IapEntitlementEngine])
 * against iOS decision 1649's engine: the same sixteen standard cases verbatim,
 * the same FNV-1a 64 digest, and the cases of
 * `Tests/GamePresentationTests/AppStoreIAPEntitlementTests.swift`.
 */
class EntitlementContractTest {
    private val engine = IapEntitlementEngine
    private val bundle = IapProduct.BUNDLE
    private val all = IapRegion.entries.toList()

    private fun ev(id: Long, at: Long, product: IapProduct, state: IapTransactionState) =
        IapTransactionEvent(id, at, product, state)

    private fun ledger(
        events: List<IapTransactionEvent>,
        fallback: IapStarterFallbackInput = IapStarterFallbackInput(),
        verifiedAt: Long = 0,
    ) = IapLedger(events, fallback, verifiedAt)

    // Registry

    @Test
    fun registry_hasFourRegionsTwoFreeMapsOneStoreProductAndTheIosConstants() {
        assertEquals(listOf("taiwan", "hongKong", "kyushuYamaguchi", "kansai"), IapEntitlementRegistry.regions.map { it.rawValue })
        assertEquals(listOf(0, 1, 2, 3), IapEntitlementRegistry.regions.map { it.order })
        assertEquals(listOf(IapFreeRegion.ROVANIEMI, IapFreeRegion.SANDBOX), IapEntitlementRegistry.freeRegions)
        assertEquals(listOf(IapProductKind.ALL_REGIONS_BUNDLE), IapEntitlementRegistry.storeProductKinds)
        assertEquals(
            listOf("launcherPreferencesFreeMap", "keychainFreeMap", "airRoutesOpenedFirst", "earliestRealWorldSave", "unselectedFirstLaunch"),
            IapEntitlementRegistry.starterRegionSources.map { it.rawValue },
        )
        assertEquals(
            listOf("verifiedActive", "pendingAskToBuy", "revokedRefunded", "unverifiedSignatureRejected"),
            IapEntitlementRegistry.transactionStates.map { it.rawValue },
        )
        assertEquals(36_500L, IapEntitlementRegistry.OFFLINE_GRACE_DAYS)
        assertEquals(3_153_600_000L, IapEntitlementRegistry.OFFLINE_GRACE_SECONDS)
        assertEquals(15_000L, IapEntitlementRegistry.ALL_REGIONS_BUNDLE_EARLY_BIRD_PRICE_MINOR_UNITS)
        assertEquals(22_000L, IapEntitlementRegistry.ALL_REGIONS_BUNDLE_EXPANSION_PRICE_MINOR_UNITS)
        assertEquals(15_000L, IapEntitlementRegistry.ALL_REGIONS_BUNDLE_PRICE_MINOR_UNITS)
        assertEquals(0, IapEntitlementRegistry.SAVE_FILES_DELETED_BY_ENGINE)
        assertEquals(listOf(IapSaveFileAction.KEEP_UNTOUCHED), IapSaveFileAction.entries.toList())
        assertEquals((1..16).map { "C%02d".format(it) }, IapEntitlementRegistry.standardCases.map { it.id })
    }

    @Test
    fun productKeys_roundTrip_andRetiredCatalogEntriesAreRejected() {
        val products = all.map { IapProduct.starter(it) } + bundle
        for (product in products) {
            assertTrue(product.isWellFormed)
            assertEquals(product, IapProduct.fromKey(product.key))
            assertEquals(product.kind == IapProductKind.ALL_REGIONS_BUNDLE, product.isStoreProduct)
        }
        assertEquals(5, products.map { it.sortIndex }.toSet().size)
        for (retired in listOf(
            "regionPack.taiwan", "regionPack.kansai", "starterFreeRegion.japanTokyo", "starterFreeRegion.japanKansai",
            "starterFreeRegion.rovaniemi", "starterFreeRegion.sandbox", "allRegionsBundle.taiwan", "",
        )) {
            assertNull(retired, IapProduct.fromKey(retired))
        }
        assertFalse(IapProduct(IapProductKind.ALL_REGIONS_BUNDLE, IapRegion.TAIWAN).isWellFormed)
        assertFalse(IapProduct(IapProductKind.STARTER_FREE_REGION, null).isWellFormed)
    }

    @Test
    fun freeMaps_areAlwaysPlayable_andUnknownMapsAreNot() {
        val nothing = engine.snapshot(IapLedger())
        assertEquals(IapSaveStatus.PLAYABLE, engine.mapStatus("rovaniemi", nothing))
        assertEquals(IapSaveStatus.PLAYABLE, engine.mapStatus("sandbox", nothing))
        assertEquals(IapSaveStatus.NOT_OWNED, engine.mapStatus("taiwan", nothing))
        assertEquals(IapSaveStatus.NOT_OWNED, engine.mapStatus("japanTokyo", nothing))
        // A refunded bundle does not touch the free maps.
        val refunded = engine.snapshot(ledger(listOf(ev(1, 1, bundle, IapTransactionState.VERIFIED_ACTIVE), ev(1, 1, bundle, IapTransactionState.REVOKED_REFUNDED))))
        assertEquals(IapSaveStatus.PLAYABLE, engine.mapStatus("rovaniemi", refunded))
        assertEquals(IapSaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, engine.mapStatus("kansai", refunded))
        // The free maps cannot be claimed as the starter (no such region).
        assertNull(IapRegion.fromRaw("rovaniemi"))
        assertNull(IapRegion.fromRaw("sandbox"))
    }

    // Five-layer starter

    @Test
    fun fiveLayerStarterFallback_takesTheFirstLayerThatHasARegion() {
        val empty = engine.resolveStarter(IapStarterFallbackInput())
        assertNull(empty.region)
        assertEquals(IapStarterRegionSource.UNSELECTED_FIRST_LAUNCH, empty.source)
        assertFalse(empty.isLocked)

        val layer4 = engine.resolveStarter(IapStarterFallbackInput(earliestRealWorldSave = IapRegion.KANSAI))
        assertEquals(IapRegion.KANSAI, layer4.region)
        assertEquals(IapStarterRegionSource.EARLIEST_REAL_WORLD_SAVE, layer4.source)
        assertTrue(layer4.isLocked)

        val layer3 = engine.resolveStarter(IapStarterFallbackInput(airRoutesOpenedFirst = IapRegion.KYUSHU_YAMAGUCHI, earliestRealWorldSave = IapRegion.KANSAI))
        assertEquals(IapStarterRegionSource.AIR_ROUTES_OPENED_FIRST, layer3.source)
        val layer2 = engine.resolveStarter(IapStarterFallbackInput(keychainFreeMap = IapRegion.HONG_KONG, airRoutesOpenedFirst = IapRegion.KYUSHU_YAMAGUCHI, earliestRealWorldSave = IapRegion.KANSAI))
        assertEquals(IapRegion.HONG_KONG, layer2.region)
        assertEquals(IapStarterRegionSource.KEYCHAIN_FREE_MAP, layer2.source)
        val layer1 = engine.resolveStarter(IapStarterFallbackInput(IapRegion.TAIWAN, IapRegion.HONG_KONG, IapRegion.KYUSHU_YAMAGUCHI, IapRegion.KANSAI))
        assertEquals(IapRegion.TAIWAN, layer1.region)
        assertEquals(IapStarterRegionSource.LAUNCHER_PREFERENCES_FREE_MAP, layer1.source)
    }

    @Test
    fun starterClaim_isLocal_neverAStoreTransaction_andOnlyOnce() {
        val first = engine.claimStarter(IapRegion.TAIWAN, IapLedger())
        assertEquals(IapPurchaseVerdict.ALLOWED_FREE_CLAIM, first.verdict)
        assertTrue(first.ledger.events.isEmpty())
        assertEquals(IapRegion.TAIWAN, first.ledger.starterFallback.launcherPreferencesFreeMap)
        assertEquals(IapRegion.TAIWAN, first.ledger.starterFallback.keychainFreeMap)
        val snap = engine.snapshot(first.ledger)
        assertEquals(listOf(IapRegion.TAIWAN), snap.ownedRegions)
        assertTrue(snap.starterRegionLocked)
        assertEquals(0, snap.verifiedActiveCount)

        val again = engine.claimStarter(IapRegion.KYUSHU_YAMAGUCHI, first.ledger)
        assertEquals(IapPurchaseVerdict.STARTER_ALREADY_LOCKED_BLOCKED, again.verdict)
        assertEquals(first.ledger, again.ledger)
        assertEquals(IapPurchaseVerdict.ALREADY_OWNED_BLOCKED, engine.claimStarter(IapRegion.TAIWAN, first.ledger).verdict)

        val bundleOwner = ledger(listOf(ev(9, 5, bundle, IapTransactionState.VERIFIED_ACTIVE)))
        assertEquals(IapPurchaseVerdict.ALREADY_OWNED_BLOCKED, engine.claimStarter(IapRegion.HONG_KONG, bundleOwner).verdict)
        assertFalse(engine.snapshot(bundleOwner).starterRegionLocked)
    }

    @Test
    fun twoLegacyStarterRecords_grantOnlyTheEarliest() {
        val snap = engine.snapshot(ledger(listOf(
            ev(2, 100, IapProduct.starter(IapRegion.TAIWAN), IapTransactionState.VERIFIED_ACTIVE),
            ev(1, 100, IapProduct.starter(IapRegion.HONG_KONG), IapTransactionState.VERIFIED_ACTIVE),
            ev(3, 90, IapProduct.starter(IapRegion.KANSAI), IapTransactionState.VERIFIED_ACTIVE),
        )))
        assertEquals(IapRegion.KANSAI, snap.starterRegion)
        assertEquals(IapStarterRegionSource.KEYCHAIN_FREE_MAP, snap.starterSource)
        assertEquals(listOf(IapRegion.KANSAI), snap.ownedRegions)
    }

    // Single-bundle purchase guard

    @Test
    fun bundle_isTheOnlyPurchasableProduct_andIsNeverChargedTwice() {
        val starter = engine.claimStarter(IapRegion.TAIWAN, IapLedger()).ledger
        assertEquals(IapPurchaseVerdict.NOT_PURCHASABLE, engine.evaluatePurchase(IapProduct.starter(IapRegion.TAIWAN), starter).verdict)
        assertEquals(0L, engine.evaluatePurchase(IapProduct.starter(IapRegion.KANSAI), starter).chargeMinorUnits)
        val allowed = engine.evaluatePurchase(bundle, starter)
        assertEquals(IapPurchaseVerdict.ALLOWED_PURCHASE, allowed.verdict)
        assertEquals(15_000L, allowed.chargeMinorUnits)
        val owned = ledger(listOf(ev(7, 7, bundle, IapTransactionState.VERIFIED_ACTIVE)), starter.starterFallback)
        assertEquals(IapPurchaseDecision(bundle, IapPurchaseVerdict.ALREADY_OWNED_BLOCKED, 0), engine.evaluatePurchase(bundle, owned))
    }

    @Test
    fun askToBuy_staysLockedAndIsNotAskedTwice_untilApproved() {
        val pending = ledger(listOf(ev(5, 5, bundle, IapTransactionState.PENDING_ASK_TO_BUY)))
        val snap = engine.snapshot(pending)
        assertTrue(snap.ownedRegions.isEmpty())
        assertEquals(listOf(bundle), snap.pendingProducts)
        assertEquals(IapPurchaseDecision(bundle, IapPurchaseVerdict.AWAITING_APPROVAL_BLOCKED, 0), engine.evaluatePurchase(bundle, pending))
        val approved = ledger(pending.events + ev(5, 5, bundle, IapTransactionState.VERIFIED_ACTIVE))
        assertEquals(all, engine.snapshot(approved).ownedRegions)
        assertTrue(engine.snapshot(approved).pendingProducts.isEmpty())
    }

    @Test
    fun unverifiedSignatures_neitherGrantNorRevoke_andMalformedOrConflictingKeysAreNotTrusted() {
        val forgedGrant = engine.snapshot(ledger(listOf(ev(8, 8, bundle, IapTransactionState.UNVERIFIED_SIGNATURE_REJECTED))))
        assertTrue(forgedGrant.ownedRegions.isEmpty())
        assertEquals(1, forgedGrant.rejectedKeyCount)

        val forgedRevoke = engine.snapshot(ledger(listOf(
            ev(9, 9, bundle, IapTransactionState.VERIFIED_ACTIVE),
            ev(9, 9, bundle, IapTransactionState.UNVERIFIED_SIGNATURE_REJECTED),
        )))
        assertEquals(all, forgedRevoke.ownedRegions)
        assertEquals(0, forgedRevoke.rejectedKeyCount)

        val malformed = engine.snapshot(ledger(listOf(
            ev(0, 9, bundle, IapTransactionState.VERIFIED_ACTIVE),
            ev(3, -1, bundle, IapTransactionState.VERIFIED_ACTIVE),
            ev(4, 9, IapProduct(IapProductKind.ALL_REGIONS_BUNDLE, IapRegion.TAIWAN), IapTransactionState.VERIFIED_ACTIVE),
        )))
        assertTrue(malformed.ownedRegions.isEmpty())
        assertEquals(3, malformed.rejectedKeyCount)

        val conflicting = engine.snapshot(ledger(listOf(
            ev(6, 6, bundle, IapTransactionState.VERIFIED_ACTIVE),
            ev(6, 6, IapProduct.starter(IapRegion.HONG_KONG), IapTransactionState.VERIFIED_ACTIVE),
        )))
        assertTrue(conflicting.ownedRegions.isEmpty())
        assertEquals(1, conflicting.conflictingKeyCount)
    }

    // 4A refunds

    @Test
    fun refund4A_keepsExistingSavesPlayableAndSaveable_andLocksOnlyNewGames() {
        val refunded = ledger(
            listOf(ev(2, 2, bundle, IapTransactionState.VERIFIED_ACTIVE), ev(2, 2, bundle, IapTransactionState.REVOKED_REFUNDED)),
            IapStarterFallbackInput(launcherPreferencesFreeMap = IapRegion.TAIWAN, keychainFreeMap = IapRegion.TAIWAN),
        )
        val snap = engine.snapshot(refunded)
        assertEquals(listOf(IapRegion.TAIWAN), snap.ownedRegions)
        assertEquals(listOf(bundle), snap.revokedProducts)
        assertEquals(
            listOf(
                IapSaveStatus.PLAYABLE,
                IapSaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED,
                IapSaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED,
                IapSaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED,
            ),
            snap.saves.map { it.status },
        )
        assertTrue(snap.saves.all { it.fileAction == IapSaveFileAction.KEEP_UNTOUCHED })
        for (save in snap.saves.drop(1)) {
            assertTrue(save.status.canLoadAndPlayExistingSave)
            assertTrue(save.status.canSaveExistingGame)
            assertFalse(save.status.canStartNewGame)
        }
        assertTrue(snap.saves[0].status.canStartNewGame)
        assertEquals(IapPurchaseVerdict.ALLOWED_PURCHASE, engine.evaluatePurchase(bundle, refunded).verdict)

        val rebought = ledger(refunded.events + ev(3, 50, bundle, IapTransactionState.VERIFIED_ACTIVE), refunded.starterFallback)
        assertTrue(engine.snapshot(rebought).saves.all { it.status == IapSaveStatus.PLAYABLE && it.status.canStartNewGame })
    }

    @Test
    fun refundedBundle_blocksAFreeClaimOfItsRegions_keepsAnEarlierStarter_andAllowsRepurchase() {
        val refunded = ledger(listOf(
            ev(3001, 1000, bundle, IapTransactionState.VERIFIED_ACTIVE),
            ev(3001, 1000, bundle, IapTransactionState.REVOKED_REFUNDED),
        ))
        val snap = engine.snapshot(refunded)
        assertTrue(snap.ownedRegions.isEmpty())
        assertFalse(snap.starterRegionLocked)
        assertEquals(all, snap.revokedRegions)
        for (region in all) {
            val attempt = engine.claimStarter(region, refunded)
            assertEquals(IapPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE, attempt.verdict)
            assertEquals(refunded, attempt.ledger)
        }
        assertEquals(IapPurchaseVerdict.ALLOWED_PURCHASE, engine.evaluatePurchase(bundle, refunded).verdict)

        val restoredRefundedOnly = engine.restorePurchases(IapLedger(), IapNetwork.ONLINE, refunded.events, 5000)
        assertEquals(IapRestoreOutcome.NoPurchasesFound, restoredRefundedOnly.outcome)
        assertEquals(IapPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE, engine.claimStarter(IapRegion.TAIWAN, restoredRefundedOnly.ledger).verdict)

        // An older revoked bundle is covered by a newer active one (union).
        val union = engine.snapshot(ledger(refunded.events + ev(3002, 4000, bundle, IapTransactionState.VERIFIED_ACTIVE)))
        assertEquals(all, union.ownedRegions)
        assertTrue(union.ownership.all { it.viaBundle })

        // A starter claimed before the bundle stays after its refund.
        val claimed = engine.claimStarter(IapRegion.TAIWAN, IapLedger()).ledger
        val withStarter = ledger(refunded.events, claimed.starterFallback)
        assertEquals(listOf(IapRegion.TAIWAN), engine.snapshot(withStarter).ownedRegions)
        assertEquals(IapPurchaseVerdict.ALREADY_OWNED_BLOCKED, engine.claimStarter(IapRegion.TAIWAN, withStarter).verdict)
        assertEquals(IapPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE, engine.claimStarter(IapRegion.KANSAI, withStarter).verdict)

        // A legacy starter record dated at or after a paid bundle is ignored.
        val postPurchase = engine.snapshot(ledger(refunded.events + ev(9001, 2500, IapProduct.starter(IapRegion.KANSAI), IapTransactionState.VERIFIED_ACTIVE)))
        assertTrue(postPurchase.ownedRegions.isEmpty())
        assertNull(postPurchase.starterRegion)
    }

    @Test
    fun revokedSingleStarter_blocksItsRegion_andLocksTheStarterSlot() {
        val singleRevoked = ledger(listOf(ev(1001, 1000, IapProduct.starter(IapRegion.TAIWAN), IapTransactionState.REVOKED_REFUNDED)))
        val snap = engine.snapshot(singleRevoked)
        assertEquals(listOf(IapRegion.TAIWAN), snap.revokedRegions)
        assertTrue(snap.starterRegionLocked)
        assertEquals(IapPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE, engine.claimStarter(IapRegion.TAIWAN, singleRevoked).verdict)
        for (other in all.drop(1)) {
            assertEquals(IapPurchaseVerdict.STARTER_ALREADY_LOCKED_BLOCKED, engine.claimStarter(other, singleRevoked).verdict)
        }
        // Pending or forged bundles do not block a free claim.
        assertEquals(IapPurchaseVerdict.ALLOWED_FREE_CLAIM, engine.claimStarter(IapRegion.KANSAI, ledger(listOf(ev(2001, 1000, bundle, IapTransactionState.PENDING_ASK_TO_BUY)))).verdict)
        assertEquals(IapPurchaseVerdict.ALLOWED_FREE_CLAIM, engine.claimStarter(IapRegion.HONG_KONG, ledger(listOf(ev(2002, 1000, bundle, IapTransactionState.UNVERIFIED_SIGNATURE_REJECTED)))).verdict)
    }

    // Offline

    @Test
    fun offline_neverLocksBoughtRegions_evenPastTheGraceOrWithTheClockBackwards() {
        val cache = ledger(
            listOf(ev(2, 2, bundle, IapTransactionState.VERIFIED_ACTIVE)),
            IapStarterFallbackInput(launcherPreferencesFreeMap = IapRegion.TAIWAN, keychainFreeMap = IapRegion.TAIWAN),
            verifiedAt = 10_000,
        )
        val grace = IapEntitlementRegistry.OFFLINE_GRACE_SECONDS
        for (now in listOf(0L, 9_999L, 10_000L, 10_000L + 3 * 86_400, 10_000 + grace, 10_000 + grace + 1, Long.MAX_VALUE, Long.MIN_VALUE)) {
            val result = engine.evaluateAccess(cache, IapNetwork.OFFLINE, now)
            assertEquals("now $now", all, result.playableRegions)
            assertEquals(cache, result.ledger)
            assertTrue(result.elapsedDays >= 0)
        }
        assertEquals(IapOfflineAccess.CACHED_PLAYABLE, engine.evaluateAccess(cache, IapNetwork.OFFLINE, 5_000).access)
        assertEquals(IapOfflineAccess.CACHED_PLAYABLE, engine.evaluateAccess(cache, IapNetwork.OFFLINE, 10_000 + grace).access)
        assertEquals(IapOfflineAccess.CACHED_PLAYABLE_REVERIFY_WHEN_ONLINE, engine.evaluateAccess(cache, IapNetwork.OFFLINE, 10_000 + grace + 1).access)
        val online = engine.evaluateAccess(cache, IapNetwork.ONLINE, 20_000)
        assertEquals(IapOfflineAccess.VERIFIED_ONLINE, online.access)
        assertEquals(20_000L, online.ledger.lastVerifiedAtUnixSec)
        assertEquals(10_000L, engine.evaluateAccess(cache, IapNetwork.ONLINE, 5).ledger.lastVerifiedAtUnixSec)
        // Overflow: a far-past "last verified" with a far-future now saturates, it does not wrap negative.
        val ancient = cache.copy(lastVerifiedAtUnixSec = Long.MIN_VALUE)
        assertEquals(Long.MAX_VALUE / 86_400, engine.evaluateAccess(ancient, IapNetwork.OFFLINE, Long.MAX_VALUE).elapsedDays)
    }

    // Restore

    @Test
    fun restore_hasExactlyThreeOutcomes_andCountsOnlyStorePurchases() {
        val local = ledger(emptyList(), IapStarterFallbackInput(launcherPreferencesFreeMap = IapRegion.TAIWAN, keychainFreeMap = IapRegion.TAIWAN), 100)
        val fetched = listOf(
            ev(1, 1, IapProduct.starter(IapRegion.TAIWAN), IapTransactionState.VERIFIED_ACTIVE),
            ev(2, 2, bundle, IapTransactionState.VERIFIED_ACTIVE),
            ev(3, 3, bundle, IapTransactionState.REVOKED_REFUNDED),
            ev(4, 4, bundle, IapTransactionState.PENDING_ASK_TO_BUY),
            ev(5, 5, bundle, IapTransactionState.UNVERIFIED_SIGNATURE_REJECTED),
        )
        val restored = engine.restorePurchases(IapLedger(), IapNetwork.ONLINE, fetched, 500)
        assertEquals(IapRestoreOutcome.RestoredCount(1), restored.outcome)
        assertEquals("restoredCount(1)", restored.outcome.label)
        assertEquals(all, engine.snapshot(restored.ledger).ownedRegions)
        assertEquals(500L, restored.ledger.lastVerifiedAtUnixSec)

        val starterOnly = engine.restorePurchases(IapLedger(), IapNetwork.ONLINE, listOf(ev(1, 1, IapProduct.starter(IapRegion.HONG_KONG), IapTransactionState.VERIFIED_ACTIVE)), 500)
        assertEquals(IapRestoreOutcome.NoPurchasesFound, starterOnly.outcome)
        assertEquals("noPurchasesFound", engine.restorePurchases(IapLedger(), IapNetwork.ONLINE, emptyList(), 500).outcome.label)

        val offline = engine.restorePurchases(local, IapNetwork.OFFLINE, fetched, 500)
        assertEquals(IapRestoreOutcome.NetworkUnavailableKeptLocalCache, offline.outcome)
        assertEquals(local, offline.ledger)
        assertEquals(listOf(IapRegion.TAIWAN), engine.snapshot(offline.ledger).ownedRegions)

        val twice = engine.restorePurchases(restored.ledger, IapNetwork.ONLINE, fetched, 600)
        assertEquals(engine.snapshot(restored.ledger), engine.snapshot(twice.ledger))
    }

    @Test
    fun playStoreSeam_restoresThroughTheProvider_andANullAnswerIsOffline() = runBlocking {
        class FakeStore(val answer: List<IapTransactionEvent>?) : PlayUnlockStoreProviding {
            override val bundleProductId: String? = null
            override suspend fun queryTransactions(): List<IapTransactionEvent>? = answer
            override suspend fun launchPurchase(product: IapProduct): IapTransactionEvent? = null
        }
        val online = engine.restorePurchases(IapLedger(), FakeStore(listOf(ev(3001, 3000, bundle, IapTransactionState.VERIFIED_ACTIVE))), 90_000)
        assertEquals(IapRestoreOutcome.RestoredCount(1), online.outcome)
        assertEquals(all, engine.snapshot(online.ledger).ownedRegions)
        val claimed = engine.claimStarter(IapRegion.HONG_KONG, IapLedger()).ledger
        val offline = engine.restorePurchases(claimed, FakeStore(null), 90_000)
        assertEquals(IapRestoreOutcome.NetworkUnavailableKeptLocalCache, offline.outcome)
        assertEquals(claimed, offline.ledger)
    }

    // Idempotency

    @Test
    fun merge_ignoresOrderAndRepetition() {
        val events = listOf(
            ev(2, 2, bundle, IapTransactionState.PENDING_ASK_TO_BUY),
            ev(2, 2, bundle, IapTransactionState.VERIFIED_ACTIVE),
            ev(3, 3, bundle, IapTransactionState.VERIFIED_ACTIVE),
            ev(3, 3, bundle, IapTransactionState.REVOKED_REFUNDED),
            ev(4, 4, bundle, IapTransactionState.UNVERIFIED_SIGNATURE_REJECTED),
        )
        val reference = engine.merge(events)
        val orders = permutations(events.indices.toList())
        assertEquals(120, orders.size)
        for (order in orders) {
            val shuffled = order.map { events[it] }
            assertEquals("$order", reference, engine.merge(shuffled))
            assertEquals("replayed $order", reference, engine.merge(shuffled + shuffled))
        }
        assertEquals(engine.snapshot(ledger(events)), engine.snapshot(ledger(events + events.reversed())))
        assertEquals(listOf(IapTransactionState.VERIFIED_ACTIVE, IapTransactionState.REVOKED_REFUNDED), reference.records.map { it.state })
        assertEquals(1, reference.rejectedKeyCount)
    }

    private fun permutations(items: List<Int>): List<List<Int>> {
        if (items.size <= 1) return listOf(items)
        val result = ArrayList<List<Int>>()
        for ((index, item) in items.withIndex()) {
            val rest = items.toMutableList().also { it.removeAt(index) }
            for (tail in permutations(rest)) result.add(listOf(item) + tail)
        }
        return result
    }

    // Standard cases and digest

    @Test
    fun sixteenStandardCases_matchTheIosLinesVerbatim() {
        val lines = engine.standardCaseLines()
        assertEquals(16, lines.size)
        for ((line, item) in lines.zip(IapEntitlementRegistry.standardCases)) assertEquals(item.id, item.expected, line)
        assertEquals(emptyList<String>(), engine.selfCheck())
    }

    @Test
    fun fnv1a64_matchesTheStandardVectors_andTheIosDigest() {
        assertEquals(0xcbf2_9ce4_8422_2325uL, engine.fnv1a64(""))
        assertEquals(0xaf63_dc4c_8601_ec8cuL, engine.fnv1a64("a"))
        assertEquals(0x8594_4171_f739_67e8uL, engine.fnv1a64("foobar"))
        val digest = engine.fnv1a64(engine.standardCaseLines().joinToString("\n"))
        assertEquals(IapEntitlementRegistry.STANDARD_CASES_DIGEST_FNV1A64, digest)
        assertEquals(0x1f79_ddca_b9e3_6764uL, digest)
    }

    /**
     * The iOS registry is read from the repository: when iOS changes a case or
     * its digest, this port fails here until it follows.
     */
    @Test
    fun iosRegistry_hasTheSameExpectedLinesAndDigest() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift").readText()
        val expected = Regex("expected: \"([^\"]*)\"").findAll(swift).map { it.groupValues[1] }.toList()
        assertEquals(IapEntitlementRegistry.standardCases.map { it.expected }, expected)
        val scripts = Regex("script: \"([^\"]*)\"").findAll(swift).map { it.groupValues[1] }.toList()
        assertEquals(IapEntitlementRegistry.standardCases.map { it.script }, scripts)
        val digest = Regex("standardCasesDigestFNV1a64: UInt64 = 0x([0-9a-f_]+)").find(swift)!!.groupValues[1].replace("_", "")
        assertEquals(IapEntitlementRegistry.STANDARD_CASES_DIGEST_FNV1A64, digest.toULong(16))
    }

    @Test
    fun scriptErrors_areReported() {
        for (bad in listOf("teleport taiwan", "buy regionPack.taiwan", "claim japanTokyo", "claim rovaniemi", "fallback unknown taiwan", "ev 1 1 allRegionsBundle maybe", "snap now")) {
            assertThrows(bad, IapScriptException::class.java) { engine.run("X", bad) }
        }
        assertEquals(
            "X|snap owned=- starter=- source=unselectedFirstLaunch locked=0 bundle=0 pending=- revoked=- saves=- rejected=0 conflicts=0",
            engine.run("X", "snap"),
        )
    }
}
