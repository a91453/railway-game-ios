package io.github.a91453.railwaygame

import android.app.Activity
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.Purchase
import io.github.a91453.railwaygame.ui.panels.MapUnlockAction
import io.github.a91453.railwaygame.ui.panels.MapUnlockNotice
import io.github.a91453.railwaygame.ui.panels.MapUnlockPresenter
import io.github.a91453.railwaygame.ui.panels.mapUnlockControls
import java.security.KeyPairGenerator
import java.security.Signature
import java.util.Base64
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2580: a paywall is active only with a usable key; one key for every test of a run. */
internal val TEST_LICENSING_KEY: String by lazy { PlayPurchaseSignature.throwawayKey() }

/** Decision 2556: the coordinator between Google Play and decision 1862's state machine, against a Play of the test's own. */
class PlayBillingCoordinatorTest {
    private val on = PlayStoreConfiguration(PlayStoreConfiguration.PLACEHOLDER_ALL_REGIONS_PRODUCT_ID, isPaywallEnabled = true, licensingPublicKey = TEST_LICENSING_KEY)
    private val day = 86_400L
    private val token = "secret-purchase-token"
    private val paid = purchase()

    private fun purchase(state: PlayPurchaseState = PlayPurchaseState.PURCHASED, acknowledged: Boolean = false, valid: Boolean = true) =
        PlayPurchaseSummary(listOf(on.allRegionsProductId), token, 1_000_000, state, acknowledged, valid)

    /** Play, the disk and the clock in one, with everything that was asked of them in order. */
    private inner class World(val configuration: PlayStoreConfiguration = on, var record: String? = null) {
        val log = ArrayList<String>()
        var now = 1_000L

        /** What the account holds; `null` while Play cannot be reached. */
        var account: List<PlayPurchaseSummary>? = emptyList()
        var price: PlayProductAnswer = PlayProductAnswer.Found("NT$150")
        var refusal: PlayPurchaseAnswer? = null
        var confirms = true
        var throws = false

        /** Set to hold Play's answers back until it is completed. */
        var gate: CompletableDeferred<Unit>? = null
        var sleeper = CompletableDeferred<Unit>()
        lateinit var answer: (PlayPurchaseAnswer) -> Unit

        private suspend fun asked(what: String) {
            log += what
            if (throws) error("Play failed on $token")
            gate?.await()
        }

        private val gateway = object : PlayBillingGateway {
            override suspend fun queryProduct(productId: String): PlayProductAnswer {
                asked("product $productId")
                return price
            }

            override suspend fun queryPurchases(): PlayQueryAnswer {
                asked("query")
                return account?.let { PlayQueryAnswer.Listed(it) } ?: PlayQueryAnswer.Unreachable
            }

            override suspend fun launchPurchase(activity: Activity?, productId: String, isStillWanted: () -> Boolean): PlayPurchaseAnswer? {
                asked("launch $productId")
                if (!isStillWanted()) return PlayPurchaseAnswer.UserCancelled
                if (refusal == null) log += "sheet"
                return refusal
            }

            override suspend fun acknowledge(purchaseToken: String): Boolean {
                assertEquals(token, purchaseToken)
                asked("acknowledge")
                if (confirms) account = account?.map { it.copy(isAcknowledged = true) }
                return confirms
            }

            override fun close() {
                log += "close"
            }
        }

        fun open(evidence: IapStarterFallbackInput = IapStarterFallbackInput()) = PlayBillingCoordinator(
            configuration = configuration,
            storage = object : PlayEntitlementStorage {
                override fun load(): String? {
                    log += "load"
                    return record
                }

                override suspend fun save(record: String) {
                    log += "save"
                    this@World.record = record
                }
            },
            gatewayFactory = { onAnswer ->
                log += "connect"
                answer = onAnswer
                gateway
            },
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined),
            nowSec = { now },
            sleepSec = { sleeper.await() },
        ).also { it.start(evidence) }

        /** What was asked since the last time. */
        fun since(): List<String> = log.toList().also { log.clear() }

        fun timeUp() {
            now += configuration.purchaseTimeoutSeconds
            val sleeping = sleeper
            sleeper = CompletableDeferred()
            sleeping.complete(Unit)
        }
    }

    private val PlayBillingCoordinator.now get() = snapshot.value
    private val PlayBillingSnapshot.canStartAll get() = regions.all { it.canStartNewGame }
    private fun failed(failure: PlayPurchaseFailure) = PlayStorePhase.Failed(failure)
    private fun restored(outcome: IapRestoreOutcome) = PlayStorePhase.RestoreCompleted(outcome)

    // Paywall off

    @Test
    fun paywallOff_asksNothing_readsNothing_andEverythingIsOpen() {
        assertFalse("the shipped configuration", PlayStoreConfiguration.current.isPaywallEnabled)
        for (configuration in listOf(
            PlayStoreConfiguration.current, on.copy(allRegionsProductId = ""), on.copy(purchaseTimeoutSeconds = 0), on.copy(licensingPublicKey = ""),
        )) {
            val world = World(configuration, record = "never read")
            val billing = world.open(IapStarterFallbackInput(launcherPreferencesFreeMap = IapRegion.TAIWAN))
            val first = billing.now
            billing.refresh()
            billing.loadProduct()
            billing.purchase(null)
            billing.restorePurchases()
            billing.claimStarter(IapRegion.KANSAI)
            billing.dismissPhase()
            billing.dismissLossNotice()
            billing.close()
            assertEquals(emptyList<String>(), world.log)
            assertEquals("never read", world.record)
            assertEquals(first, billing.now)
            assertFalse(first.isPaywallActive)
            assertTrue(first.canStartAll)
            assertTrue(first.regions.all { it.origin == PlayRegionAccessOrigin.PAYWALL_DISABLED })
            assertFalse(first.canPurchase || first.canRestore)
            assertNull(first.ledger)
            assertNull(mapUnlockControls(billing, first, isPageOpen = false) {})
        }
    }

    // Purchases

    @Test
    fun purchase_opensThePlaySheet_stores_thenAcknowledges() {
        val world = World()
        val billing = world.open()
        assertEquals(listOf("load", "connect", "query", "save"), world.since())
        assertFalse(billing.now.canStartAll)
        assertTrue(billing.now.canPurchase)

        billing.purchase(null)
        assertEquals(PlayStorePhase.Purchasing, billing.now.phase)
        assertFalse(billing.now.canPurchase || billing.now.canRestore)
        // Double taps start nothing.
        billing.purchase(null)
        billing.restorePurchases()
        assertEquals(listOf("launch unlock_all_maps", "sheet"), world.since())

        world.account = listOf(paid)
        world.answer(PlayPurchaseAnswer.Delivered(listOf(paid)))
        assertEquals("stored before it is acknowledged, and the acknowledgement stored too", listOf("save", "acknowledge", "save"), world.since())
        assertEquals(PlayStorePhase.PurchaseCompleted, billing.now.phase)
        assertTrue(billing.now.unlockedAll && billing.now.canStartAll)
        assertEquals(MapUnlockAction.PLAY, MapUnlockPresenter.action(billing.now))
        billing.purchase(null)
        assertEquals("never charged twice", emptyList<String>(), world.since())
        billing.dismissPhase()
        assertEquals(PlayStorePhase.Idle, billing.now.phase)

        // The next start: open at once from the record, and nothing left to acknowledge.
        world.account = null
        assertTrue(world.open().now.unlockedAll)
        assertEquals(listOf("load", "connect", "query"), world.since())
    }

    @Test
    fun cancelled_isSilent_andOtherAnswersSayWhatHappened() {
        fun after(answer: PlayPurchaseAnswer, refused: Boolean): PlayBillingSnapshot {
            val world = World()
            val billing = world.open()
            if (refused) world.refusal = answer
            billing.purchase(null)
            if (!refused) world.answer(answer)
            assertFalse(billing.now.isBusy)
            assertFalse(billing.now.unlockedAll)
            assertTrue("can try again", billing.now.canPurchase)
            assertFalse("acknowledge" in world.log)
            return billing.now
        }
        // From the sheet's callback, or at once because the sheet did not open.
        for (refused in listOf(false, true)) {
            val cancelled = after(PlayPurchaseAnswer.UserCancelled, refused)
            assertEquals(PlayStorePhase.Idle, cancelled.phase)
            assertNull(MapUnlockPresenter.notice(cancelled))
            assertEquals(failed(PlayPurchaseFailure.STORE_UNREACHABLE), after(PlayPurchaseAnswer.Unreachable, refused).phase)
            assertEquals(failed(PlayPurchaseFailure.PURCHASE_NOT_GRANTED), after(PlayPurchaseAnswer.Delivered(emptyList()), refused).phase)
            val forged = after(PlayPurchaseAnswer.Delivered(listOf(purchase(valid = false))), refused)
            assertEquals(failed(PlayPurchaseFailure.VERIFICATION_FAILED), forged.phase)
        }
    }

    @Test
    fun pending_grantsNothing_andOpensByItselfOnceApproved() {
        val world = World()
        val billing = world.open()
        billing.purchase(null)
        world.account = listOf(purchase(PlayPurchaseState.PENDING))
        world.answer(PlayPurchaseAnswer.Delivered(world.account!!))
        assertEquals(PlayStorePhase.AwaitingApproval, billing.now.phase)
        assertTrue(billing.now.isAwaitingApproval)
        assertFalse(billing.now.unlockedAll || billing.now.canPurchase)
        assertFalse("acknowledge" in world.log)
        // Read and closed: it still says so, and after a restart too. Restore does not say "nothing found".
        billing.dismissPhase()
        assertEquals(R.string.unlock_result_pending, MapUnlockPresenter.notice(billing.now)?.text)
        val again = world.open()
        assertTrue(again.now.isAwaitingApproval)
        again.restorePurchases()
        assertEquals(R.string.unlock_result_pending, MapUnlockPresenter.notice(again.now)?.text)
        world.since()

        // Approved while the game is open: Play calls unasked.
        world.account = listOf(paid)
        world.answer(PlayPurchaseAnswer.Delivered(listOf(paid)))
        assertEquals(PlayStorePhase.PurchaseCompleted, again.now.phase)
        assertTrue(again.now.unlockedAll)
        assertEquals(listOf("save", "acknowledge", "save"), world.since())
    }

    @Test
    fun alreadyOwned_readsThePurchasesAgain_andSaysWhatItFound() {
        val world = World()
        val billing = world.open()
        world.since()
        world.refusal = PlayPurchaseAnswer.AlreadyOwned
        world.account = listOf(purchase(acknowledged = true))
        billing.purchase(null)
        assertEquals(listOf("launch unlock_all_maps", "query", "save"), world.since())
        assertTrue(billing.now.unlockedAll)
        assertEquals(restored(IapRestoreOutcome.RestoredCount(1)), billing.now.phase)
        // Play's callback says it again: nothing changes.
        val before = billing.now
        world.answer(PlayPurchaseAnswer.AlreadyOwned)
        assertEquals(before, billing.now)

        val offline = World()
        val stuck = offline.open()
        offline.refusal = PlayPurchaseAnswer.AlreadyOwned
        offline.account = null
        stuck.purchase(null)
        assertEquals("never a silent end", restored(IapRestoreOutcome.NetworkUnavailableKeptLocalCache), stuck.now.phase)
    }

    @Test
    fun timeout_releasesTheScreen_andWhatComesLateStillCounts() {
        val world = World()
        val billing = world.open()
        billing.purchase(null)
        world.timeUp()
        assertEquals(failed(PlayPurchaseFailure.TIMED_OUT), billing.now.phase)
        assertFalse(billing.now.isBusy)
        world.answer(PlayPurchaseAnswer.UserCancelled)
        assertEquals("closed after all: Play is no longer at work", PlayStorePhase.Idle, billing.now.phase)

        billing.purchase(null)
        world.timeUp()
        world.answer(PlayPurchaseAnswer.Delivered(listOf(paid)))
        assertEquals(PlayStorePhase.PurchaseCompleted, billing.now.phase)
        assertTrue(billing.now.unlockedAll)
    }

    @Test
    fun acknowledgement_thatFails_isTriedAgainAtTheNextAnswer_andNeverTwiceAtOnce() {
        val world = World()
        val billing = world.open()
        world.confirms = false
        billing.purchase(null)
        world.account = listOf(paid)
        world.answer(PlayPurchaseAnswer.Delivered(listOf(paid)))
        assertTrue("the player has it all the same", billing.now.unlockedAll)
        world.since()

        world.confirms = true
        world.gate = CompletableDeferred()
        billing.refresh()
        billing.refresh()
        assertEquals("one refresh at a time", listOf("query"), world.since())
        // While the answer is on its way the sheet delivers the same purchase.
        world.answer(PlayPurchaseAnswer.Delivered(listOf(paid)))
        world.gate!!.complete(Unit)
        assertEquals(1, world.since().count { it == "acknowledge" })
        world.gate = null
        billing.refresh()
        assertEquals("confirmed", listOf("query"), world.since())
    }

    /** Decision 2573: Play gives the money back after three days, and the player may not come back before. */
    @Test
    fun acknowledgement_thatFails_isTriedAgainWhileTheGameRuns_offlineToo() {
        val world = World()
        val billing = world.open()
        world.confirms = false
        billing.purchase(null)
        world.account = listOf(paid)
        world.answer(PlayPurchaseAnswer.Delivered(listOf(paid)))
        world.since()
        world.timeUp()
        assertEquals("the game was never left", listOf("query", "save", "acknowledge"), world.since())
        // Offline, nothing lists it: asked again all the same.
        world.account = null
        world.timeUp()
        world.timeUp()
        assertEquals(listOf("query", "query"), world.since())
        world.account = listOf(paid)
        world.confirms = true
        world.timeUp()
        assertEquals(listOf("query", "save", "acknowledge", "save"), world.since())
        repeat(3) { world.timeUp() }
        assertEquals("confirmed: nothing more is asked", emptyList<String>(), world.since())

        // Owed since the last time the game ran, which now starts offline.
        val later = World()
        later.confirms = false
        later.account = listOf(paid)
        later.open()
        later.account = null
        val again = later.open()
        assertTrue(again.now.unlockedAll)
        later.account = listOf(paid)
        later.confirms = true
        later.since()
        later.timeUp()
        assertTrue("acknowledge" in later.since())
        // Less and less often, and well within the three days.
        val waits = PlayBillingCoordinator.ACKNOWLEDGE_AGAIN_SECONDS
        assertEquals(waits.sorted(), waits)
        assertTrue(waits.first() > 0 && waits.last() < day)
    }

    // Leaving the page (iOS decision 1801)

    @Test
    fun resultAfterThePageWasLeft_countsButIsNotToldOnTheNextVisit() {
        val offline = World()
        val restoring = offline.open()
        offline.account = null
        offline.gate = CompletableDeferred()
        restoring.restorePurchases()
        restoring.dismissPhase()
        assertTrue("still one at a time", restoring.now.isBusy)
        offline.gate!!.complete(Unit)
        assertFalse(restoring.now.isBusy)
        assertNull(MapUnlockPresenter.notice(restoring.now))
        // The next one is told.
        restoring.restorePurchases()
        assertEquals(restored(IapRestoreOutcome.NetworkUnavailableKeptLocalCache), restoring.now.phase)

        for (answer in listOf(PlayPurchaseAnswer.Unreachable, PlayPurchaseAnswer.Delivered(emptyList()), PlayPurchaseAnswer.AlreadyOwned)) {
            val world = World()
            val billing = world.open()
            billing.purchase(null)
            billing.dismissPhase()
            world.answer(answer)
            assertEquals("$answer", PlayStorePhase.Idle, billing.now.phase)
            assertTrue(billing.now.canPurchase)
        }

        // Its time up, then paid after all: open, without a word of it.
        val world = World()
        val billing = world.open()
        billing.purchase(null)
        billing.dismissPhase()
        world.timeUp()
        assertEquals(PlayStorePhase.Idle, billing.now.phase)
        world.answer(PlayPurchaseAnswer.Delivered(listOf(paid)))
        assertTrue(billing.now.unlockedAll)
        assertEquals(PlayStorePhase.Idle, billing.now.phase)
        assertTrue("acknowledge" in world.log)
    }

    @Test
    fun paySheet_neverOpensForAPlayerWhoLeft_orAfterItsTime() {
        for (leave in listOf(true, false)) {
            val world = World()
            val billing = world.open()
            world.gate = CompletableDeferred()
            billing.purchase(null)
            if (leave) billing.dismissPhase() else world.timeUp()
            world.gate!!.complete(Unit)
            assertFalse("sheet" in world.log)
            assertEquals("nothing is being paid", PlayStorePhase.Idle, billing.now.phase)
            assertTrue(billing.now.canPurchase)
            billing.purchase(null)
            assertTrue("asked again, it opens", "sheet" in world.log)
        }
        // The real gateway asks right before it opens the sheet, with nothing to wait for in between.
        val gateway = StringsAndWiringTestSources.source("GooglePlayBillingGateway.kt")
        val beforeTheSheet = gateway.substringAfter("!isStillWanted()").substringBefore("client.launchBillingFlow(")
        assertTrue(beforeTheSheet.length in 1..800)
        for (wait in listOf("connect()", "queryProduct(", "await")) assertFalse(wait, beforeTheSheet.contains(wait))
    }

    @Test
    fun settingsMadeAnewUnderThePage_keepItsResult() {
        val world = World()
        val billing = world.open()
        billing.restorePurchases()
        val result = billing.now.phase
        mapUnlockControls(billing, billing.now, isPageOpen = true) {}!!.onResultRead()
        assertEquals(result, billing.now.phase)
        mapUnlockControls(billing, billing.now, isPageOpen = false) {}!!.onResultRead()
        assertEquals(PlayStorePhase.Idle, billing.now.phase)
    }

    // Restore

    @Test
    fun restore_withAndWithoutAPurchase() {
        val world = World()
        val billing = world.open()
        billing.restorePurchases()
        assertEquals(restored(IapRestoreOutcome.NoPurchasesFound), billing.now.phase)
        assertEquals(R.string.unlock_result_none, MapUnlockPresenter.notice(billing.now)?.text)

        // Another phone of the same account.
        world.account = listOf(purchase(acknowledged = true))
        billing.restorePurchases()
        assertEquals(restored(IapRestoreOutcome.RestoredCount(1)), billing.now.phase)
        assertTrue(billing.now.unlockedAll)
        assertEquals(R.string.unlock_result_restored, MapUnlockPresenter.notice(billing.now)?.text)

        val silent = World()
        val waiting = silent.open()
        silent.gate = CompletableDeferred()
        waiting.restorePurchases()
        assertEquals(PlayStorePhase.Restoring, waiting.now.phase)
        silent.timeUp()
        assertEquals(restored(IapRestoreOutcome.NetworkUnavailableKeptLocalCache), waiting.now.phase)
    }

    @Test
    fun restore_ofAForgedPurchase_neitherUnlocksNorSaysThereIsNone() {
        val world = World()
        val billing = world.open()
        world.account = listOf(purchase(valid = false))
        billing.restorePurchases()
        assertFalse(billing.now.unlockedAll)
        assertEquals(restored(IapRestoreOutcome.NetworkUnavailableKeptLocalCache), billing.now.phase)
        assertFalse("acknowledge" in world.log)
    }

    // Losing it

    private fun World.owner(): PlayBillingCoordinator {
        account = listOf(purchase(acknowledged = true))
        return open().also { assertTrue(it.now.unlockedAll) }
    }

    @Test
    fun offlineOrBrokenStore_neverTakesAnythingAway() {
        val world = World()
        world.owner()
        world.account = null
        for (broken in listOf(false, true)) {
            world.throws = broken
            val billing = world.open()
            repeat(5) {
                world.now += 2 * day
                billing.refresh()
                billing.restorePurchases()
            }
            assertTrue(billing.now.unlockedAll && billing.now.canStartAll)
            assertNull(billing.now.lossNotice)
            assertEquals(restored(IapRestoreOutcome.NetworkUnavailableKeptLocalCache), billing.now.phase)
        }
        // A store that throws is one that does not answer, for a purchase and a price too.
        val throwing = World().apply { throws = true }
        val billing = throwing.open()
        billing.purchase(null)
        assertEquals(failed(PlayPurchaseFailure.STORE_UNREACHABLE), billing.now.phase)
        billing.loadProduct()
        assertEquals(PlayProductState.Unavailable, billing.now.product)
    }

    @Test
    fun refund_needsTwoAnswersADayApart_andIsToldOnceEvenAcrossARestart() {
        val world = World()
        val billing = world.owner()
        world.account = emptyList()
        world.now = 10_000
        billing.refresh()
        world.now += day - 1
        billing.refresh()
        assertTrue(billing.now.unlockedAll)
        world.now += 1
        billing.refresh()
        assertFalse(billing.now.unlockedAll)
        assertEquals(PlayEntitlementLossCause.REFUNDED, billing.now.lossNotice)
        assertTrue("saves stay open", billing.now.regions.all { it.canOpenExistingSave && it.canSaveExistingGame })

        // Closed before it was read.
        val next = world.open()
        assertEquals(PlayEntitlementLossCause.REFUNDED, next.now.lossNotice)
        next.dismissLossNotice()
        assertNull(next.now.lossNotice)
        assertNull("once", world.open().now.lossNotice)

        // The new-game maps know of it: no free map in its place, but it can be bought again.
        val maps = RegionEntitlement(storeLedger = next.now.ledger, paywallActive = true)
        assertEquals(RegionLaunchDecision.Locked, NewRegionPicker.decide("taiwan", maps))
        assertEquals(RegionLaunchDecision.Launch("rovaniemi", null), NewRegionPicker.decide("rovaniemi", maps))
        val picker = NewRegionPicker.state(LaunchRegions.FALLBACK, maps)
        assertTrue(picker.rows.none { it.status == RegionPickStatus.FREE_PICK_AVAILABLE })
        assertFalse("none chosen, and none to choose", picker.freePickOpen)
        assertEquals(R.string.unlock_status_refunded, MapUnlockPresenter.status(next.now))
        assertTrue(TrainAppearanceAccess.of(maps).entitlement.hasRevocation)
        assertTrue(next.now.canPurchase)
    }

    // The free first map

    @Test
    fun freeMap_ofThePreferences_orClaimedNow_isKept() {
        val world = World()
        val known = world.open(IapStarterFallbackInput(launcherPreferencesFreeMap = IapRegion.KANSAI))
        assertEquals(IapRegion.KANSAI, known.now.starterRegion)
        assertFalse(known.now.needsStarterSelection)
        assertEquals(listOf(IapRegion.KANSAI), known.now.regions.filter { it.canStartNewGame }.map { it.region })

        val fresh = World()
        val billing = fresh.open()
        assertTrue(billing.now.needsStarterSelection)
        assertEquals(R.string.unlock_status_unselected, MapUnlockPresenter.status(billing.now))
        billing.claimStarter(IapRegion.HONG_KONG)
        billing.claimStarter(IapRegion.TAIWAN)
        assertEquals(IapRegion.HONG_KONG, billing.now.starterRegion)
        assertEquals(IapRegion.HONG_KONG, fresh.open().now.starterRegion)
        assertEquals(R.string.unlock_status_locked_fmt, MapUnlockPresenter.status(billing.now))
    }

    // The price, and what the page shows

    @Test
    fun price_isLoaded_kept_andReloadable() {
        val world = World()
        val billing = world.open()
        assertEquals(MapUnlockAction.PRICE_LOADING, MapUnlockPresenter.action(billing.now))
        world.price = PlayProductAnswer.Unreachable
        billing.loadProduct()
        assertEquals(MapUnlockAction.RELOAD_PRICE, MapUnlockPresenter.action(billing.now))
        assertEquals(R.string.unlock_result_offline, MapUnlockPresenter.priceNotice(billing.now)?.text)
        world.price = PlayProductAnswer.Found("NT$150")
        world.since()
        world.gate = CompletableDeferred()
        billing.loadProduct()
        billing.loadProduct()
        assertEquals(PlayProductState.Loading, billing.now.product)
        world.gate!!.complete(Unit)
        assertEquals(listOf("product unlock_all_maps"), world.since())
        assertEquals(PlayProductState.Available("NT$150"), billing.now.product)
        assertEquals(MapUnlockAction.BUY, MapUnlockPresenter.action(billing.now))
        // Offline later, the price read before stands.
        world.price = PlayProductAnswer.Unreachable
        billing.loadProduct()
        assertEquals(MapUnlockAction.BUY, MapUnlockPresenter.action(billing.now))
        world.price = PlayProductAnswer.NotFound
        billing.loadProduct()
        assertEquals(MapUnlockAction.NONE, MapUnlockPresenter.action(billing.now))
        assertEquals(R.string.unlock_result_unavailable, MapUnlockPresenter.priceNotice(billing.now)?.text)
    }

    @Test
    fun everyPhase_hasItsWords() {
        val store = World().open().now
        fun notice(phase: PlayStorePhase) = MapUnlockPresenter.notice(store.copy(phase = phase))
        val good = MapUnlockNotice.Tone.GOOD
        assertNull(notice(PlayStorePhase.Idle))
        assertEquals(R.string.unlock_waiting, MapUnlockPresenter.notice(store.copy(phase = PlayStorePhase.Purchasing, isBusy = true))?.text)
        assertEquals(MapUnlockNotice(R.string.unlock_result_bought, good), notice(PlayStorePhase.PurchaseCompleted))
        assertEquals(MapUnlockNotice(R.string.unlock_result_restored, good), notice(restored(IapRestoreOutcome.RestoredCount(1))))
        // Nothing was lost: not in the colour of an error, as on iOS.
        assertEquals(
            MapUnlockNotice(R.string.unlock_result_offline_restore, MapUnlockNotice.Tone.NEUTRAL),
            notice(restored(IapRestoreOutcome.NetworkUnavailableKeptLocalCache)),
        )
        // Nothing for sale to an owner, and the page says why.
        assertEquals(R.string.unlock_result_bought, MapUnlockPresenter.priceNotice(store.copy(unlockedAll = true))?.text)
        val failures = PlayPurchaseFailure.entries.map { notice(failed(it))?.text }
        assertEquals(PlayPurchaseFailure.entries.size, failures.filterNotNull().toSet().size)
        assertEquals(PlayEntitlementLossCause.entries.size, PlayEntitlementLossCause.entries.map(MapUnlockPresenter::lossText).toSet().size)
        // The purchase page names four maps.
        assertEquals(4, IapRegion.entries.size)
    }

    // Play's own values

    @Test
    fun playsCodes_becomeTheMachinesAnswers() {
        fun answer(code: Int) = PlayBillingCodes.purchaseAnswer(code, listOf(paid))
        assertEquals(PlayPurchaseAnswer.Delivered(listOf(paid)), answer(BillingResponseCode.OK))
        assertEquals(PlayPurchaseAnswer.UserCancelled, answer(BillingResponseCode.USER_CANCELED))
        assertEquals(PlayPurchaseAnswer.AlreadyOwned, answer(BillingResponseCode.ITEM_ALREADY_OWNED))
        for (code in listOf(BillingResponseCode.ITEM_UNAVAILABLE, BillingResponseCode.DEVELOPER_ERROR, BillingResponseCode.FEATURE_NOT_SUPPORTED)) {
            assertEquals("a refusal never delivers", PlayPurchaseAnswer.Delivered(emptyList()), answer(code))
        }
        for (code in listOf(
            BillingResponseCode.SERVICE_UNAVAILABLE, BillingResponseCode.SERVICE_DISCONNECTED, BillingResponseCode.BILLING_UNAVAILABLE,
            BillingResponseCode.NETWORK_ERROR, BillingResponseCode.ERROR, 9_999,
        )) assertEquals(PlayPurchaseAnswer.Unreachable, answer(code))
        for (none in listOf(null, "", " ")) assertEquals("no price, nothing to buy", PlayProductAnswer.NotFound, PlayBillingCodes.productAnswer(none))
        assertEquals(PlayProductAnswer.Found("NT$150"), PlayBillingCodes.productAnswer("NT$150"))
        assertEquals(PlayPurchaseState.PURCHASED, PlayBillingCodes.purchaseState(Purchase.PurchaseState.PURCHASED))
        assertEquals(PlayPurchaseState.PENDING, PlayBillingCodes.purchaseState(Purchase.PurchaseState.PENDING))
        assertEquals(PlayPurchaseState.UNSPECIFIED, PlayBillingCodes.purchaseState(Purchase.PurchaseState.UNSPECIFIED_STATE))
    }

    @Test
    fun signature_isCheckedWithTheLicensingKey() {
        val keys = KeyPairGenerator.getInstance("RSA").apply { initialize(2_048) }.generateKeyPair()
        val key = Base64.getEncoder().encodeToString(keys.public.encoded)
        val json = """{"productId":"unlock_all_maps","purchaseState":0}"""
        val signed = Signature.getInstance("SHA1withRSA").run {
            initSign(keys.private)
            update(json.encodeToByteArray())
            Base64.getEncoder().encodeToString(sign())
        }
        assertTrue(PlayPurchaseSignature.isUsableKey(key))
        assertTrue(PlayPurchaseSignature.isValid(key, json, signed))
        assertFalse(PlayPurchaseSignature.isValid(key, json.replace(":0", ":1"), signed))
        for (broken in listOf("", "not base64 !", signed.dropLast(8))) assertFalse(broken, PlayPurchaseSignature.isValid(key, json, broken))
        for (noKey in listOf("", " ", "not base64 !", "AAAA")) {
            assertFalse(PlayPurchaseSignature.isUsableKey(noKey))
            assertFalse("nothing is trusted without a key", PlayPurchaseSignature.isValid(noKey, json, signed))
        }
    }

    /** Turned on without the key, Play would take the money and the game would unlock nothing. */
    @Test
    fun theShippedPaywall_isNeverOnWithoutAUsableLicensingKey() {
        val shipped = PlayStoreConfiguration.current
        assertTrue(!shipped.isPaywallEnabled || PlayPurchaseSignature.isUsableKey(shipped.licensingPublicKey))
    }

    // Nothing leaks

    @Test
    fun noTokenIsStoredShownOrLogged() {
        val world = World()
        val billing = world.open()
        billing.purchase(null)
        world.answer(PlayPurchaseAnswer.Delivered(listOf(paid)))
        assertNotNull(world.record)
        for (text in listOf(world.record!!, billing.now.toString(), PlayPurchaseAnswer.Delivered(listOf(paid)).toString())) {
            assertFalse(text.contains(token))
        }
        for (file in listOf(
            "PlayBillingCoordinator.kt", "PlayBillingGateway.kt", "GooglePlayBillingGateway.kt", "PlayEntitlementStateMachine.kt",
            "EntitlementCacheSigner.kt", "ui/panels/MapUnlockPanel.kt",
        )) {
            val source = StringsAndWiringTestSources.source(file)
            for (writer in listOf("util.Log", "Log.", "println", "printStackTrace", "System.err")) assertFalse("$file: $writer", source.contains(writer))
        }
    }

    // Wiring

    @Test
    fun theGame_readsTheCoordinator_andOffersBothButtons() {
        val activity = StringsAndWiringTestSources.source("MainActivity.kt")
        for (call in listOf("PlayBillingCoordinator.create(applicationContext, storeConfiguration)", "billing.refresh()", "billing.close()", "billing = billing,")) {
            assertTrue(call, activity.contains(call))
        }
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        for (wire in listOf(
            "unlockedAll = mapStore?.unlockedAll == true,", "storeLedger = mapStore?.ledger,", "billing?.claimStarter(region)",
            "MapUnlockDialogs(billing, mapStore,", "LocalMapUnlock provides mapUnlockControls(billing, mapStore, isPageOpen = mapUnlockOpen)",
        )) assertTrue(wire, screen.contains(wire))
        val panels = StringsAndWiringTestSources.source("ui/panels/InteractivePanels.kt")
        assertTrue(panels.contains("LocalMapUnlock.current?.let { MapUnlockSettingsSection(it) }"))
        val page = StringsAndWiringTestSources.source("ui/panels/MapUnlockPanel.kt")
        assertTrue(page.contains("billing.purchase(activity)"))
        assertEquals("on the page and in the settings", 2, Regex("WideButton\\(R\\.string\\.unlock_restore").findAll(page).count())
    }
}
