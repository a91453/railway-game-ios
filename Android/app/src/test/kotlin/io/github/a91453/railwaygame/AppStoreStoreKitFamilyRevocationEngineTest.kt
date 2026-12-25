package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.AppStoreStoreKitFamilyRevocationEngine as Engine
import io.github.a91453.railwaygame.AppStoreStoreKitFamilyRevocationSpec as Spec
import io.github.a91453.railwaygame.StoreKitFamilyRevocationAskState as AskState
import io.github.a91453.railwaygame.StoreKitFamilyRevocationGrant as Grant
import io.github.a91453.railwaygame.StoreKitFamilyRevocationLedger as Ledger
import io.github.a91453.railwaygame.StoreKitFamilyRevocationNotice as Notice
import io.github.a91453.railwaygame.StoreKitFamilyRevocationOrigin as Origin
import io.github.a91453.railwaygame.StoreKitFamilyRevocationPickGate as PickGate
import io.github.a91453.railwaygame.StoreKitFamilyRevocationPickVerdict as Verdict
import io.github.a91453.railwaygame.StoreKitFamilyRevocationPurchaseGate as PurchaseGate
import io.github.a91453.railwaygame.StoreKitFamilyRevocationPurchaseOutcome as Outcome
import io.github.a91453.railwaygame.StoreKitFamilyRevocationReason as Reason
import io.github.a91453.railwaygame.StoreKitFamilyRevocationRegion as Region
import io.github.a91453.railwaygame.StoreKitFamilyRevocationRegionStatus as Status
import io.github.a91453.railwaygame.StoreKitFamilyRevocationRejection as Rejection
import io.github.a91453.railwaygame.StoreKitFamilyRevocationRevocation as Revocation
import io.github.a91453.railwaygame.StoreKitFamilyRevocationScope as Scope
import io.github.a91453.railwaygame.StoreKitFamilyRevocationScriptError as ScriptError
import io.github.a91453.railwaygame.StoreKitFamilyRevocationValueBasis as Basis

/**
 * Decision 2107: the Android copy of iOS's decisions 1569 and 1649. First iOS's
 * own cases (`Tests/GamePresentationTests/AppStoreStoreKitFamilyRevocationTests.swift`),
 * then Android's: the Swift files read as text and held to the Kotlin tables, and
 * a checksum of what the independent audit tool answers to 30,000 random scripts.
 */
class AppStoreStoreKitFamilyRevocationEngineTest {
    private val all = Scope.AllRegions

    private fun only(region: Region) = Scope.Region(region)

    private fun grant(id: String, origin: Origin, scope: Scope, at: Long, account: String = "A", device: String = "") =
        Grant(id, account, origin, scope, purchasedAtSec = at, verifiedAtSec = at, deviceID = device)

    private fun Ledger.revoking(id: String, at: Long, reason: Reason) = copy(revocations = revocations + Revocation(id, at, reason))

    private fun Ledger.at(now: Long) = Engine.advance(this, to = now).first

    private fun ids(prefix: String, count: Int) = (1..count).map { prefix + it.toString().padStart(2, '0') }

    // iOS: registry

    @Test
    fun registryShape() {
        assertEquals(1569L, Spec.DECISION_NUMBER)
        assertEquals(1649L, Spec.ALIGNED_DECISION_NUMBER)
        assertEquals(listOf(Region.TAIWAN, Region.HONG_KONG, Region.KYUSHU_YAMAGUCHI, Region.KANSAI), Region.entries)
        assertEquals(listOf("bundleAllRegions", "familyShared", "promoOrTestFlight", "freeStarterPick"), Origin.entries.map { it.rawValue })
        assertEquals(listOf(0, 1, 2, 3), Origin.entries.map { it.rank })
        assertEquals(listOf(Origin.BUNDLE_ALL_REGIONS), Origin.entries.filter { it.isOwnPaid })
        assertEquals(listOf(Status.PLAYABLE, Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, Status.LOCKED), Status.entries)
        assertEquals(
            listOf(PurchaseGate.ALLOWED, PurchaseGate.ALREADY_ENTITLED, PurchaseGate.AWAITING_PARENT_BLOCKED, PurchaseGate.SINGLE_REGION_PACK_NOT_OFFERED),
            PurchaseGate.entries,
        )
        assertEquals(86_400L, Spec.SECONDS_PER_DAY)
        assertEquals(86_400L, Spec.ASK_TO_BUY_HOLD_WINDOW_SEC)
        assertEquals(259_200L, Spec.FAMILY_EXIT_COOLDOWN_SEC)
        assertEquals(600L, Spec.FREE_PICK_CONFLICT_WINDOW_SEC)
        assertEquals(ids("S", 12), Spec.scenarios.map { it.id })
        assertEquals(ids("C", 16), Spec.standardCases.map { it.id })
        assertEquals(Spec.standardCases.map { it.id }.toSet(), Spec.scenarios.flatMap { it.caseIDs }.toSet())
        assertTrue(Spec.scenarios.all { it.caseIDs.isNotEmpty() })
    }

    @Test
    fun pendingAssumptionsSeparateExactMathOwnerDecidedAndGameDefaults() {
        val byKey = Spec.pendingAssumptions.associateBy { it.key }
        assertEquals(Spec.pendingAssumptions.size, byKey.size)
        for (key in listOf(
            "monotonicEffectiveTime", "entitlementUnion", "originHierarchy", "earliestVerifiedPickWins",
            "singleFreeHolder", "paidRegionNeverRevertsToFree", "revocationEarliestSticky", "saveFilesNeverDeleted",
        )) {
            assertEquals(key, Basis.EXACT_MATH, byKey[key]?.basis)
        }
        for ((key, value) in mapOf(
            "productLineup" to "singleAllRegionsBundle", "revokedSavePolicy" to "existingSavePlayableNewGameLocked",
            "starterRegionPersistence" to "fiveLayerLocalKeychainFallback",
        )) {
            assertEquals(key, Basis.OWNER_DECIDED, byKey[key]?.basis)
            assertEquals(key, value, byKey[key]?.value)
        }
        assertEquals("${Spec.ASK_TO_BUY_HOLD_WINDOW_SEC}", byKey["askToBuyHoldWindowSec"]?.value)
        assertEquals("${Spec.FAMILY_EXIT_COOLDOWN_SEC}", byKey["familyExitCooldownSec"]?.value)
        assertEquals("${Spec.FREE_PICK_CONFLICT_WINDOW_SEC}", byKey["freePickConflictWindowSec"]?.value)
        assertEquals(3, Spec.pendingAssumptions.count { it.basis == Basis.OWNER_DECIDED })
        assertEquals(3, Spec.pendingAssumptions.count { it.basis == Basis.GAME_DEFAULT })
    }

    // iOS: family sharing and the saves that go on (4A)

    @Test
    fun familyExit4AKeepsExistingSavesPlayableAndSaveableAndOnlyLocksNewGames() {
        var ledger = Ledger(
            "A", effectiveNowSec = 1000, grants = listOf(grant("f1", Origin.FAMILY_SHARED, all, at = 100)),
            savesWithContent = setOf(Region.TAIWAN, Region.KANSAI),
        )
        assertTrue(Engine.snapshot(ledger).regions.all { it.primaryOrigin == Origin.FAMILY_SHARED })
        ledger = ledger.revoking("f1", 2000, Reason.FAMILY_SHARING_EXITED).at(2000)
        var snapshot = Engine.snapshot(ledger)
        for (region in listOf(Region.TAIWAN, Region.KANSAI)) {
            val state = snapshot.state(of = region)!!
            assertEquals(Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, state.status)
            assertTrue(state.revocationNoticeWindowActive)
            assertTrue(state.status.canOpenSave)
            assertTrue(state.status.canOperateExistingLines)
            assertTrue(state.status.canSaveExistingGame)
            assertTrue(state.status.keepsHistoryAndRecords)
            assertTrue(state.status.canBuyNewLine)
            assertTrue(state.status.canBuyNewTrain)
            assertTrue(state.status.canExpandNetwork)
            assertFalse(state.status.canStartNewGame)
        }
        assertEquals(Status.LOCKED, snapshot.state(of = Region.HONG_KONG)?.status)
        assertEquals(true, snapshot.state(of = Region.HONG_KONG)?.revocationNoticeWindowActive)
        assertEquals(0, snapshot.saveFilesDeletedByEngine)
        ledger = ledger.at(2000 + Spec.FAMILY_EXIT_COOLDOWN_SEC)
        snapshot = Engine.snapshot(ledger)
        assertEquals(Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, snapshot.state(of = Region.TAIWAN)?.status)
        assertEquals(true, snapshot.state(of = Region.TAIWAN)?.status?.canSaveExistingGame)
        assertEquals(false, snapshot.state(of = Region.TAIWAN)?.revocationNoticeWindowActive)
    }

    @Test
    fun familyDoesNotReleaseTheFreePick() {
        val ledger = Ledger(
            "A", effectiveNowSec = 1000,
            grants = listOf(
                grant("p1", Origin.FREE_STARTER_PICK, only(Region.TAIWAN), at = 100, device = "iPhone"),
                grant("f1", Origin.FAMILY_SHARED, all, at = 150),
            ),
        )
        assertEquals(Region.TAIWAN, Engine.snapshot(ledger).pickHolder)
        assertEquals(listOf(Origin.FAMILY_SHARED, Origin.FREE_STARTER_PICK), Engine.snapshot(ledger).state(of = Region.TAIWAN)?.origins)
        val left = ledger.revoking("f1", 900, Reason.FAMILY_SHARING_EXITED)
        assertEquals(Origin.FREE_STARTER_PICK, Engine.snapshot(left).state(of = Region.TAIWAN)?.primaryOrigin)
    }

    // iOS: the free pick across devices

    @Test
    fun earliestVerifiedPickWinsAcrossDevices() {
        val ledger = Ledger(
            "A", effectiveNowSec = 1000,
            grants = listOf(
                grant("p1", Origin.FREE_STARTER_PICK, only(Region.TAIWAN), at = 100, device = "iPhone"),
                grant("p2", Origin.FREE_STARTER_PICK, only(Region.KANSAI), at = 103, device = "iPad"),
            ),
            savesWithContent = setOf(Region.KANSAI),
        )
        val snapshot = Engine.snapshot(ledger)
        assertEquals(Region.TAIWAN, snapshot.pickHolder)
        assertEquals(listOf(Verdict.WINNER, Verdict.CONCURRENT_LOST), snapshot.picks.map { it.verdict })
        assertEquals(Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, snapshot.state(of = Region.KANSAI)?.status)
        assertEquals(PickGate.SLOT_LOCKED, Engine.pickGate(Region.HONG_KONG, ledger))
    }

    @Test
    fun tieBreaksByDeviceThenTransactionAndWindowEdge() {
        val window = Spec.FREE_PICK_CONFLICT_WINDOW_SEC
        val ledger = Ledger(
            "A", effectiveNowSec = 2000,
            grants = listOf(
                grant("z", Origin.FREE_STARTER_PICK, only(Region.TAIWAN), at = 0, device = "iPhone"),
                grant("y", Origin.FREE_STARTER_PICK, only(Region.HONG_KONG), at = 0, device = "iPad"),
                grant("x", Origin.FREE_STARTER_PICK, only(Region.KYUSHU_YAMAGUCHI), at = window, device = "Mac"),
                grant("w", Origin.FREE_STARTER_PICK, only(Region.KANSAI), at = window + 1, device = "Mac"),
            ),
        )
        val snapshot = Engine.snapshot(ledger)
        assertEquals(Region.HONG_KONG, snapshot.pickHolder)
        assertEquals(listOf("y", "z", "x", "w"), snapshot.picks.map { it.transactionID })
        assertEquals(listOf(Verdict.WINNER, Verdict.CONCURRENT_LOST, Verdict.CONCURRENT_LOST, Verdict.LATE_DUPLICATE), snapshot.picks.map { it.verdict })
    }

    @Test
    fun bundleSupersedesFreeSlotAndRefundRestoresPriorStarter() {
        var ledger = Ledger(
            "A", effectiveNowSec = 300,
            grants = listOf(
                grant("p1", Origin.FREE_STARTER_PICK, only(Region.KANSAI), at = 100, device = "iPad"),
                grant("b1", Origin.BUNDLE_ALL_REGIONS, all, at = 200),
            ),
            savesWithContent = setOf(Region.KANSAI, Region.KYUSHU_YAMAGUCHI),
        )
        assertNull(Engine.snapshot(ledger).pickHolder)
        assertEquals(PurchaseGate.ALREADY_ENTITLED, Engine.purchaseGate(all, ledger))
        assertEquals(PurchaseGate.SINGLE_REGION_PACK_NOT_OFFERED, Engine.purchaseGate(only(Region.KANSAI), ledger))
        ledger = ledger.revoking("b1", 400, Reason.REFUNDED).at(500)
        val snapshot = Engine.snapshot(ledger)
        assertEquals(Region.KANSAI, snapshot.pickHolder)
        assertEquals(Status.PLAYABLE, snapshot.state(of = Region.KANSAI)?.status)
        assertEquals(Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, snapshot.state(of = Region.KYUSHU_YAMAGUCHI)?.status)
        assertEquals(PickGate.REFUNDED_REGION_NOT_ELIGIBLE, Engine.pickGate(Region.KYUSHU_YAMAGUCHI, ledger))
        assertEquals(PurchaseGate.ALLOWED, Engine.purchaseGate(all, ledger))
    }

    // iOS: the bundle revoked

    @Test
    fun bundleFallbackToFamilyAndFreeStarter() {
        val family = Ledger(
            "A", effectiveNowSec = 1000,
            grants = listOf(grant("f1", Origin.FAMILY_SHARED, all, at = 100), grant("b1", Origin.BUNDLE_ALL_REGIONS, all, at = 200)),
            savesWithContent = setOf(Region.TAIWAN, Region.KANSAI, Region.HONG_KONG),
        )
        assertEquals(listOf(Origin.BUNDLE_ALL_REGIONS, Origin.FAMILY_SHARED), Engine.snapshot(family).state(of = Region.KANSAI)?.origins)
        val afterFamily = Engine.snapshot(family.revoking("b1", 1000, Reason.REFUNDED))
        assertTrue(afterFamily.regions.all { it.status == Status.PLAYABLE && it.primaryOrigin == Origin.FAMILY_SHARED })

        val whole = Ledger(
            "A", effectiveNowSec = 1000,
            grants = listOf(
                grant("p1", Origin.FREE_STARTER_PICK, only(Region.TAIWAN), at = 100, device = "iPhone"),
                grant("b1", Origin.BUNDLE_ALL_REGIONS, all, at = 200),
            ),
            savesWithContent = setOf(Region.TAIWAN, Region.HONG_KONG),
        )
        assertEquals(listOf(Verdict.RELEASED), Engine.snapshot(whole).picks.map { it.verdict })
        val afterWhole = Engine.snapshot(whole.revoking("b1", 500, Reason.REFUNDED))
        assertEquals(Region.TAIWAN, afterWhole.pickHolder)
        assertEquals(Origin.FREE_STARTER_PICK, afterWhole.state(of = Region.TAIWAN)?.primaryOrigin)
        assertEquals(Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, afterWhole.state(of = Region.HONG_KONG)?.status)
    }

    // iOS: Ask to Buy and outcomes

    @Test
    fun askToBuyNeverReportsAFailureAndRejectsSingleRegionPacks() {
        var ledger = Ledger(
            "kid", effectiveNowSec = 1000,
            grants = listOf(grant("p1", Origin.FREE_STARTER_PICK, only(Region.TAIWAN), at = 100, account = "kid", device = "iPad")),
        )
        assertEquals(PurchaseGate.SINGLE_REGION_PACK_NOT_OFFERED, Engine.purchaseGate(only(Region.HONG_KONG), ledger))
        assertEquals(ledger to PurchaseGate.SINGLE_REGION_PACK_NOT_OFFERED, Engine.submitAsk(ledger, only(Region.HONG_KONG)))
        val (asked, gate) = Engine.submitAsk(ledger, all)
        assertEquals(PurchaseGate.ALLOWED, gate)
        ledger = asked
        assertEquals(Notice.UNLOCKED, Engine.notice(Outcome.SUCCESS))
        assertEquals(Notice.AWAITING_PARENT_APPROVAL, Engine.notice(Outcome.PENDING))
        assertFalse(Engine.notice(Outcome.PENDING).isError)
        assertFalse(Engine.notice(Outcome.USER_CANCELLED).isError)
        assertTrue(Engine.notice(Outcome.FAILED).isError)
        assertEquals(PurchaseGate.AWAITING_PARENT_BLOCKED, Engine.purchaseGate(all, ledger))
        assertEquals(ledger to PurchaseGate.AWAITING_PARENT_BLOCKED, Engine.submitAsk(ledger, all))
        assertEquals(Status.PLAYABLE, Engine.snapshot(ledger).state(of = Region.TAIWAN)?.status)
        assertEquals(listOf(AskState.AWAITING_PARENT), Engine.snapshot(ledger).asks.map { it.state })
        ledger = ledger.copy(grants = ledger.grants + grant("b1", Origin.BUNDLE_ALL_REGIONS, all, at = 5000, account = "kid")).at(5000)
        assertEquals(listOf(AskState.APPROVED), Engine.snapshot(ledger).asks.map { it.state })
        assertEquals(PurchaseGate.ALREADY_ENTITLED, Engine.purchaseGate(all, ledger))
    }

    @Test
    fun askToBuyExpiresAtTheWindowEdgeAndStaysExpired() {
        val window = Spec.ASK_TO_BUY_HOLD_WINDOW_SEC
        var ledger = Engine.submitAsk(Ledger("A", effectiveNowSec = 1000), all).first.at(1000 + window - 1)
        assertEquals(listOf(AskState.AWAITING_PARENT), Engine.snapshot(ledger).asks.map { it.state })
        ledger = ledger.at(1000 + window)
        assertEquals(listOf(AskState.EXPIRED), Engine.snapshot(ledger).asks.map { it.state })
        assertEquals(PurchaseGate.ALLOWED, Engine.purchaseGate(all, ledger))
        ledger = ledger.at(2000)
        assertEquals(1000 + window, ledger.effectiveNowSec)
        assertEquals(listOf(AskState.EXPIRED), Engine.snapshot(ledger).asks.map { it.state })
    }

    // iOS: account switch

    @Test
    fun accountSwitchIsolatesPoolsButKeepsExistingSavesPlayable() {
        var ledger = Ledger(
            "B", effectiveNowSec = 1000,
            grants = listOf(grant("b1", Origin.BUNDLE_ALL_REGIONS, all, at = 100), grant("f1", Origin.FAMILY_SHARED, all, at = 100)),
            savesWithContent = setOf(Region.TAIWAN, Region.HONG_KONG),
        )
        var snapshot = Engine.snapshot(ledger)
        assertEquals(2, snapshot.isolatedTransactionCount)
        assertEquals(0, snapshot.regions.count { it.status == Status.PLAYABLE })
        assertEquals(Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, snapshot.state(of = Region.TAIWAN)?.status)
        assertEquals(Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED, snapshot.state(of = Region.HONG_KONG)?.status)
        assertEquals(false, snapshot.state(of = Region.TAIWAN)?.revocationNoticeWindowActive)
        ledger = Engine.pickFree(ledger, Region.KYUSHU_YAMAGUCHI, deviceID = "iPad").first.copy(accountToken = "A")
        snapshot = Engine.snapshot(ledger)
        assertEquals(1, snapshot.isolatedTransactionCount)
        assertNull(snapshot.pickHolder)
        assertEquals(Origin.BUNDLE_ALL_REGIONS, snapshot.state(of = Region.KYUSHU_YAMAGUCHI)?.primaryOrigin)
    }

    // iOS: validation, repetition and time

    @Test
    fun rejectsMalformedDeliveries() {
        val base = grant("t", Origin.BUNDLE_ALL_REGIONS, all, at = 10)
        assertNull(Engine.validate(base))
        assertEquals(Rejection.EMPTY_TRANSACTION_ID, Engine.validate(base.copy(transactionID = "  ")))
        assertEquals(Rejection.EMPTY_ACCOUNT_TOKEN, Engine.validate(base.copy(accountToken = "")))
        assertEquals(Rejection.NEGATIVE_TIMESTAMP, Engine.validate(base.copy(purchasedAtSec = -1)))
        assertEquals(Rejection.VERIFIED_BEFORE_PURCHASE, Engine.validate(base.copy(verifiedAtSec = 9)))
        assertEquals(Rejection.SCOPE_MISMATCH, Engine.validate(base.copy(scope = only(Region.TAIWAN))))
        val family = grant("f", Origin.FAMILY_SHARED, only(Region.KANSAI), at = 10)
        assertEquals(Rejection.SCOPE_MISMATCH, Engine.validate(family))
        assertNull(Engine.validate(family.copy(scope = all)))
        // Not among iOS's assertions: the other two origins.
        assertEquals(Rejection.SCOPE_MISMATCH, Engine.validate(base.copy(origin = Origin.FREE_STARTER_PICK)))
        for (scope in listOf(all, only(Region.KANSAI))) assertNull(Engine.validate(base.copy(origin = Origin.PROMO_OR_TEST_FLIGHT, scope = scope)))
        val merged = Engine.merge(
            grants = listOf(base),
            revocations = listOf(
                Revocation("t", 5, Reason.REFUNDED), Revocation("", 5, Reason.REFUNDED),
                Revocation("t", -1, Reason.REFUNDED), Revocation("nope", 50, Reason.REFUNDED),
            ),
        )
        assertTrue(merged.revocations.isEmpty())
        assertEquals(
            listOf(Rejection.EMPTY_TRANSACTION_ID, Rejection.UNKNOWN_TRANSACTION, Rejection.NEGATIVE_TIMESTAMP, Rejection.REVOCATION_BEFORE_PURCHASE),
            merged.rejected.map { it.reason },
        )
        val ledger = Ledger("A", effectiveNowSec = 7)
        assertEquals(ledger to Rejection.NEGATIVE_TIMESTAMP, Engine.advance(ledger, to = -1))
    }

    private fun <T> permutations(items: List<T>): List<List<T>> =
        if (items.size <= 1) listOf(items) else items.indices.flatMap { i -> permutations(items - items[i]).map { listOf(items[i]) + it } }

    @Test
    fun deliveryOrderAndRepetitionChangeNothing() {
        val deliveries = listOf(
            grant("p1", Origin.FREE_STARTER_PICK, only(Region.KANSAI), at = 120, device = "iPad"),
            grant("b1", Origin.BUNDLE_ALL_REGIONS, all, at = 300),
            grant("p2", Origin.FREE_STARTER_PICK, only(Region.HONG_KONG), at = 125, device = "iPhone"),
            grant("f1", Origin.FAMILY_SHARED, all, at = 200),
        )
        val revocations = listOf(Revocation("b1", 400, Reason.REFUNDED), Revocation("b1", 350, Reason.FAMILY_SHARING_EXITED))
        val ledger = Ledger("A", 1000, deliveries, revocations, savesWithContent = setOf(Region.KYUSHU_YAMAGUCHI))
        val reference = Engine.snapshot(ledger)
        assertEquals(listOf(350L), reference.revoked.map { it.revokedAtSec })
        val orders = permutations(deliveries)
        assertEquals(24, orders.size)
        for (shuffled in orders) {
            for (repeated in listOf(shuffled, shuffled + shuffled.reversed())) {
                for (order in listOf(revocations, revocations.reversed())) {
                    assertEquals(reference, Engine.snapshot(ledger.copy(grants = repeated, revocations = order)))
                }
            }
        }
    }

    @Test
    fun effectiveTimeIsMonotonic() {
        var ledger = Ledger("A")
        for ((input, expected) in listOf(50L to 50L, 10L to 50L, -3L to 50L, 60L to 60L)) {
            ledger = ledger.at(input)
            assertEquals(expected, ledger.effectiveNowSec)
        }
    }

    // iOS: standard cases and invariants

    @Test
    fun standardCasesMatchTheRegistryVerbatim() {
        val lines = Engine.standardCaseLines()
        assertEquals(16, lines.size)
        for ((entry, line) in Spec.standardCases.zip(lines)) assertEquals(entry.id, entry.expected, line)
        assertEquals(Spec.STANDARD_CASES_DIGEST_FNV1A64, Engine.fnv1a64(lines.joinToString("\n")))
        assertEquals(0xcbf2_9ce4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals(Spec.standardCases[1].expected, Engine.run(caseID = "C02"))
        assertThrows(ScriptError.UnknownCase::class.java) { Engine.run(caseID = "C99") }
        for (line in lines) {
            assertFalse(line, "replay=unstable" in line)
            assertFalse(line, "deleted=1" in line)
        }
    }

    @Test
    fun everyStepOfEveryCaseKeepsTheInvariants() {
        for (entry in Spec.standardCases) {
            for (ledger in Engine.ledgers(afterEachCommandOf = entry.script)) {
                assertEquals(entry.id, emptyList<String>(), Engine.invariantViolations(Engine.snapshot(ledger), ledger))
            }
        }
    }

    @Test
    fun malformedScriptsThrow() {
        val scripts = mapOf(
            "fly" to ScriptError.UnknownCommand::class, "now x" to ScriptError.NotAnInteger::class, "now 1 2" to ScriptError.WrongArgumentCount::class,
            "save mars" to ScriptError.UnknownToken::class, "save japanTokyo" to ScriptError.UnknownToken::class,
            "grant a A directPurchase taiwan 1 1 -" to ScriptError.UnknownToken::class, "grant a A gift taiwan 1 1 -" to ScriptError.UnknownToken::class,
            "pick taiwan -" to ScriptError.UnknownToken::class, "acct <blank>" to ScriptError.UnknownToken::class,
            "revoke a 1 lost" to ScriptError.UnknownToken::class, "outcome maybe" to ScriptError.UnknownToken::class,
            "snap now" to ScriptError.WrongArgumentCount::class, "ask europe" to ScriptError.UnknownToken::class,
            // Not among iOS's: what each language's own number reader would let through.
            "now +5" to ScriptError.NotAnInteger::class, "now -" to ScriptError.NotAnInteger::class, "now ５" to ScriptError.NotAnInteger::class,
            "now 9223372036854775808" to ScriptError.NotAnInteger::class, "" to ScriptError.UnknownCommand::class,
        )
        for ((script, error) in scripts) assertThrows(script, error.java) { Engine.run(caseID = "X", script = script) }
        assertEquals(Long.MAX_VALUE, Engine.ledgers(afterEachCommandOf = "now 9223372036854775807").single().effectiveNowSec)
    }

    @Test
    fun decisionQuotesTheSixteenLinesVerbatim() {
        val decision = StringsAndWiringTestSources.repositoryFile("docs/decisions/1649.md").readText()
        assertTrue(decision.startsWith("### 1649. "))
        val block = decision.substringAfter("```text-family-revocation\n", "").substringBefore("```")
        assertEquals(block.trim().lines(), Engine.standardCaseLines())
    }

    /** What is left of iOS's `testCodableRoundTrip`: Android stores none of these values. */
    @Test
    fun scopeTokensRoundTrip() {
        assertEquals(all, Scope.fromToken("all"))
        assertEquals(only(Region.HONG_KONG), Scope.fromToken("hongKong"))
        assertNull(Scope.fromToken("japanTokyo"))
        assertNull(Scope.fromToken("mars"))
        for (scope in listOf(all) + Region.entries.map(::only)) assertEquals(scope, Scope.fromToken(scope.token))
    }

    // Android: rules no iOS case reaches

    /** Every rule of [Engine.invariantViolations] can fire: each broken snapshot is named for what is wrong with it. */
    @Test
    fun aBrokenSnapshotIsNamed() {
        val ledger = Ledger(
            "A", effectiveNowSec = 1000, savesWithContent = setOf(Region.KANSAI),
            grants = listOf(grant("p1", Origin.FREE_STARTER_PICK, only(Region.TAIWAN), at = 100)),
        )
        val good = Engine.snapshot(ledger)
        assertEquals(emptyList<String>(), Engine.invariantViolations(good, ledger))
        fun broken(region: Region, change: (StoreKitFamilyRevocationRegionState) -> StoreKitFamilyRevocationRegionState) =
            Engine.invariantViolations(good.copy(regions = good.regions.map { if (it.region == region) change(it) else it }), ledger).toSet()

        val free = listOf(Origin.FREE_STARTER_PICK)
        assertEquals(
            setOf("singleFreeHolder", "entitlementUnion", "orderIndependence"),
            broken(Region.HONG_KONG) { it.copy(status = Status.PLAYABLE, origins = free) },
        )
        assertEquals(setOf("holderMismatch", "entitlementUnion", "orderIndependence"), Engine.invariantViolations(good.copy(pickHolder = null), ledger).toSet())
        assertEquals(setOf("saveFilesNeverDeleted:kansai", "orderIndependence"), broken(Region.KANSAI) { it.copy(status = Status.LOCKED) })
        assertEquals(
            setOf("existingSaveStatusMismatch:hongKong", "orderIndependence"),
            broken(Region.HONG_KONG) { it.copy(status = Status.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED) },
        )
        assertEquals(setOf("entitlementUnion:taiwan", "orderIndependence"), broken(Region.TAIWAN) { it.copy(origins = emptyList()) })
        assertEquals(setOf("noticeOnPlayable:taiwan", "orderIndependence"), broken(Region.TAIWAN) { it.copy(revocationNoticeWindowActive = true) })
        assertEquals(setOf("monotonicEffectiveTime", "orderIndependence"), Engine.invariantViolations(good.copy(nowSec = 999), ledger).toSet())
        val paid = ledger.copy(grants = ledger.grants + grant("b1", Origin.BUNDLE_ALL_REGIONS, all, at = 200))
        assertTrue(Engine.invariantViolations(good, paid).containsAll(Region.entries.map { "paidRegionNeverRevertsToFree:${it.rawValue}" }))
    }

    /** Swift takes "é" in one character and in two for the same text, and orders texts by code point. */
    @Test
    fun textsAreComparedAsSwiftComparesThem() {
        val one = grant("caf\u00E9", Origin.FREE_STARTER_PICK, only(Region.TAIWAN), at = 100, account = "\u00E9", device = "\u00E9")
        val two = one.copy(transactionID = "cafe\u0301", accountToken = "e\u0301", deviceID = "e\u0301", verifiedAtSec = 90 + 11)
        val merged = Engine.merge(listOf(two, one), listOf(Revocation("cafe\u0301", 300, Reason.REFUNDED)))
        assertEquals(listOf(100L), merged.grants.values.map { it.verifiedAtSec })
        assertEquals(1, merged.revocations.size)
        assertTrue(merged.rejected.isEmpty())
        val ledger = Ledger("e\u0301", effectiveNowSec = 200, grants = listOf(two, one), asks = listOf(StoreKitFamilyRevocationAskRequest("\u00E9", all, 150)))
        assertEquals(Region.TAIWAN, Engine.snapshot(ledger).pickHolder)
        assertEquals(0, Engine.snapshot(ledger).isolatedTransactionCount)
        assertEquals(listOf(AskState.AWAITING_PARENT), Engine.snapshot(ledger).asks.map { it.state })
        assertEquals(emptyList<String>(), Engine.invariantViolations(Engine.snapshot(ledger), ledger))

        // U+1F689 is after U+FF21 by code point and before it by UTF-16 unit.
        val ordered = listOf("a", "a\uFF21", "a\uFF21b", "a\uD83D\uDE89", "a\uD83D\uDE8A", "b")
        val rejected = Engine.merge(emptyList(), ordered.reversed().map { Revocation(it, 1, Reason.REFUNDED) }).rejected
        assertEquals(ordered.map { "revoke.$it" }, rejected.map { it.id })
        val picks = ordered.map { grant("t", Origin.FREE_STARTER_PICK, only(Region.KANSAI), at = 5, device = it).copy(transactionID = "t$it") }
        assertEquals(ordered, Engine.snapshot(Ledger("A", 10, picks.reversed())).picks.map { it.deviceID })
    }

    // Android: held to the Swift files

    /** Swift code with its comments gone. No file read here has `//` in a string. */
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private val spec = swift("Sources/GamePresentation/AppStoreStoreKitFamilyRevocationSpec.swift")
    private val engine = swift("Sources/GamePresentation/AppStoreStoreKitFamilyRevocationEngine.swift")

    /** `bundleAllRegions` is `BUNDLE_ALL_REGIONS`. */
    private fun kotlinName(swiftName: String) = swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    /** What stands between a type's `{` and its closing brace at the line's start. */
    private fun body(name: String): String =
        Regex("""^public (?:enum|struct) $name\b[^{]*\{\n(.*?)^\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE))
            .findAll(spec + "\n" + engine).single().groupValues[1]

    /** iOS's tests, each here under its own name but the two that need what a JVM test does not have. */
    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""").findAll(swift("Tests/GamePresentationTests/AppStoreStoreKitFamilyRevocationTests.swift"))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }.toSet()
        assertEquals(20, swiftTests.size)
        val here = javaClass.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        // scopeTokensRoundTrip and theAuditToolGivesTheSameAnswers stand in for them.
        assertEquals(setOf("codableRoundTrip", "pythonAuditAgrees"), swiftTests - here)
    }

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val declared = Regex("""public static let (\w+): (?:Int64|UInt64) = (\w+)""").findAll(body("AppStoreStoreKitFamilyRevocationSpec"))
            .associate { kotlinName(it.groupValues[1]) to it.groupValues[2].replace("_", "") }
        val here = mapOf(
            "DECISION_NUMBER" to "${Spec.DECISION_NUMBER}", "ALIGNED_DECISION_NUMBER" to "${Spec.ALIGNED_DECISION_NUMBER}",
            "SECONDS_PER_DAY" to "${Spec.SECONDS_PER_DAY}", "ASK_TO_BUY_HOLD_WINDOW_SEC" to "${Spec.ASK_TO_BUY_HOLD_WINDOW_SEC}",
            "FAMILY_EXIT_COOLDOWN_SEC" to "${Spec.FAMILY_EXIT_COOLDOWN_SEC}", "FREE_PICK_CONFLICT_WINDOW_SEC" to "${Spec.FREE_PICK_CONFLICT_WINDOW_SEC}",
            "STANDARD_CASES_DIGEST_FNV1A64" to "0x" + Spec.STANDARD_CASES_DIGEST_FNV1A64.toString(16).padStart(16, '0'),
        )
        assertEquals(here, declared)
        assertEquals("a constant or table this test does not know", here.size + 3, Regex("""\bstatic (let|var)\b""").findAll(spec).count())
    }

    /** Every row of the three tables, written out as Swift and compared with the file. */
    @Test
    fun everySwiftRowIsTheSame() {
        fun table(name: String) = Regex("""static let $name: \[\w+] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL).find(spec)!!.groupValues[1]
        assertEquals(
            table("pendingAssumptions"),
            Spec.pendingAssumptions.joinToString("\n") {
                "        StoreKitFamilyRevocationPendingAssumption(key: \"${it.key}\", basis: .${it.basis.rawValue}, value: \"${it.value}\", note: \"${it.note}\"),"
            },
        )
        assertEquals(
            table("scenarios"),
            Spec.scenarios.joinToString("\n") {
                "        StoreKitFamilyRevocationScenario(id: \"${it.id}\", title: \"${it.title}\", caseIDs: [${it.caseIDs.joinToString { id -> "\"$id\"" }}]),"
            },
        )
        assertEquals(
            table("standardCases"),
            Spec.standardCases.joinToString("\n") {
                "        StoreKitFamilyRevocationStandardCase(\n            id: \"${it.id}\",\n            title: \"${it.title}\",\n" +
                    "            script: \"${it.script}\",\n            expected: \"${it.expected}\"\n        ),"
            },
        )
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val prefix = "StoreKitFamilyRevocation"
        val kotlin = mapOf(
            "Region" to Region.entries.map { it.name to it.rawValue }, "Origin" to Origin.entries.map { it.name to it.rawValue },
            "Reason" to Reason.entries.map { it.name to it.rawValue }, "Rejection" to Rejection.entries.map { it.name to it.rawValue },
            "RegionStatus" to Status.entries.map { it.name to it.rawValue }, "PickVerdict" to Verdict.entries.map { it.name to it.rawValue },
            "AskState" to AskState.entries.map { it.name to it.rawValue }, "PurchaseGate" to PurchaseGate.entries.map { it.name to it.rawValue },
            "PickGate" to PickGate.entries.map { it.name to it.rawValue }, "PurchaseOutcome" to Outcome.entries.map { it.name to it.rawValue },
            "Notice" to Notice.entries.map { it.name to it.rawValue }, "ValueBasis" to Basis.entries.map { it.name to it.rawValue },
        )
        assertEquals(Regex("""(?m)^public enum $prefix(\w+): String""").findAll(spec + "\n" + engine).map { it.groupValues[1] }.toList(), kotlin.keys.toList())
        for ((name, cases) in kotlin) {
            val swift = Regex("""(?m)^ {4}case (\w+) *$""").findAll(body(prefix + name)).map { it.groupValues[1] }.toList()
            assertEquals(name, swift, cases.map { it.second })
            for ((kotlinCase, rawValue) in cases) assertEquals(kotlinName(rawValue), kotlinCase)
        }
        val ranks = Regex("""case \.(\w+): return (\d)""").findAll(body(prefix + "Origin")).map { it.groupValues[1] to it.groupValues[2].toInt() }.toList()
        assertEquals(ranks, Origin.entries.map { it.rawValue to it.rank })
        val errors = Regex("""case (\w+)\(String\)""").findAll(body(prefix + "ScriptError")).map { it.groupValues[1].replaceFirstChar(Char::uppercase) }.toSet()
        assertEquals(errors, ScriptError::class.java.declaredClasses.map { it.simpleName }.toSet())
    }

    /** The stored fields of every type, in Swift's order; `StandardCase` is the entitlement contract's. */
    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val prefix = "StoreKitFamilyRevocation"
        val types = listOf(
            Grant::class, Revocation::class, StoreKitFamilyRevocationAskRequest::class, Ledger::class, StoreKitFamilyRevocationRegionState::class,
            StoreKitFamilyRevocationPickRecord::class, StoreKitFamilyRevocationAskRecord::class, StoreKitFamilyRevocationRejectedRecord::class,
            StoreKitFamilyRevocationRevokedRecord::class, StoreKitFamilyRevocationSnapshot::class, StoreKitFamilyRevocationPendingAssumption::class,
            StoreKitFamilyRevocationScenario::class, StoreKitFamilyRevocationStandardCase::class, StoreKitFamilyRevocationMergeResult::class,
        )
        val declared = Regex("""(?m)^public struct (\w+)""").findAll(spec + "\n" + engine).map { it.groupValues[1] }.toList()
        assertEquals(declared, types.map { if (it == IapStandardCase::class) prefix + "StandardCase" else it.java.simpleName })
        for ((name, type) in declared.zip(types)) {
            val stored = Regex("""(?m)^ {4}public var (\w+): [^{\n]+$""").findAll(body(name)).map { it.groupValues[1] }.toList()
            assertEquals(name, stored, type.java.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }.map { it.name })
        }
    }

    /**
     * What no table shows: the rules. Without comments and white space the two
     * files have these FNV-1a: when they do not, iOS has changed. Carry the change
     * over, work out [auditAnswers] again (decision 2107 §4) and only then write the
     * new numbers here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        fun lock(code: String) = Engine.fnv1a64(code.replace(Regex("\\s+"), "")).toString(16)
        assertEquals("AppStoreStoreKitFamilyRevocationSpec.swift changed: port it, then update this lock", "e417176d3bfcc7f1", lock(spec))
        assertEquals("AppStoreStoreKitFamilyRevocationEngine.swift changed: port it, then update this lock", "229d89e45d5e53c3", lock(engine))
    }

    // Android: the answers of the independent audit

    /** What `tools/ui-checks/appstore_storekit_family_revocation_audit.py` answers to the scripts [script] draws. */
    private val auditAnswers = "d6034ede887c0ffe"

    /** The generator of the program in decision 2107 §4; the draws come in its order. */
    private class Draw(private var state: ULong) {
        fun below(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun <T> one(vararg of: T): T = of[below(of.size)]

        fun near(of: IntArray): Int = of[below(of.size)] + below(3) - 1
    }

    private val regions = arrayOf("taiwan", "hongKong", "kyushuYamaguchi", "kansai")
    private val times = intArrayOf(1, 100, 100, 700, 700, 1_300, 87_100, 259_900, 300_000)

    private fun command(r: Draw): String = when (val kind = r.below(16)) {
        in 0..5 -> {
            val id = r.one("t1", "t2", "t3", "t4", "T5", "<blank>")
            val account = r.one("A", "A", "A", "B", "<blank>")
            val origin = r.one(
                "bundleAllRegions", "bundleAllRegions", "familyShared", "promoOrTestFlight", "freeStarterPick", "freeStarterPick", "freeStarterPick",
            )
            val fits = if (origin == "bundleAllRegions" || origin == "familyShared") "all" else r.one(*regions)
            val scope = if (r.below(6) == 0) r.one("all", *regions) else fits
            val bought = r.near(times)
            "grant $id $account $origin $scope $bought ${bought + r.one(0, 0, 0, 1, 600, -1)} ${r.one("-", "iPhone", "iPad")}"
        }
        in 6..8 -> "revoke ${r.one("t1", "t2", "t3", "t4", "T5", "t9", "<blank>")} ${r.near(times)} " +
            r.one("refunded", "familySharingExited", "entitlementExpired")
        9 -> "now ${r.near(intArrayOf(0) + times)}"
        10 -> "save ${r.one(*regions)}"
        11 -> "ask ${r.one("all", "all", "all", "kansai")}"
        12 -> "buy ${r.one("all", "all", "taiwan")}"
        13 -> "pick ${r.one(*regions)} ${r.one("iPhone", "iPad")}"
        14 -> "acct ${r.one("A", "A", "B")}"
        else -> {
            check(kind == 15)
            if (r.below(4) == 0) r.one("snap", "outcome pending", "outcome failed", "replay", "now 1e3", "snap now", "save mars", "fly") else "snap"
        }
    }

    private fun script(r: Draw): String = (List(3 + r.below(14)) { command(r) } + listOf("snap", "buy all", "pick taiwan Mac", "replay")).joinToString("; ")

    @Test
    fun theAuditToolGivesTheSameAnswers() {
        val r = Draw(2107uL)
        val lines = StringBuilder()
        val scripts = List(30_000) { script(r) }
        for (script in scripts) {
            val line = try {
                Engine.run(caseID = "R", script = script)
            } catch (_: ScriptError) {
                "R|error"
            }
            lines.append(line).append('\n')
        }
        val words = Verdict.entries.map { ":${it.rawValue}" } + AskState.entries.map { "all:${it.rawValue}" } + Reason.entries.map { ":${it.rawValue}" } +
            Rejection.entries.map { ":${it.rawValue}" } + PurchaseGate.entries.map { "buy all=${it.rawValue}" }.dropLast(1) +
            PickGate.entries.map { "pick taiwan=${it.rawValue}" } + Origin.entries.map { "/${it.rawValue}" } + "R|error"
        for (word in words) assertTrue("no script reaches $word", lines.contains(word))
        assertFalse(lines.contains("unstable"))
        assertEquals(auditAnswers, Engine.fnv1a64(lines.toString()).toString(16))
    }

    @Test
    fun randomLedgersKeepTheInvariantsAtEveryStep() {
        val r = Draw(1649uL)
        repeat(1_500) {
            val script = script(r)
            val ledgers = try {
                Engine.ledgers(afterEachCommandOf = script)
            } catch (_: ScriptError) {
                emptyList()
            }
            for (ledger in ledgers) assertEquals(script, emptyList<String>(), Engine.invariantViolations(Engine.snapshot(ledger), ledger))
        }
    }
}
