package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1862: the Google Play state machine around the entitlement engine.
 * The iOS standard cases are played through it as Play would deliver them, and
 * the refund inference, family sharing, order of effects and stored record are
 * tested on their own.
 */
class PlayEntitlementStateMachineTest {
    private val on = PlayStoreConfiguration(PlayStoreConfiguration.PLACEHOLDER_ALL_REGIONS_PRODUCT_ID, isPaywallEnabled = true, licensingPublicKey = TEST_LICENSING_KEY)
    private val machine = PlayEntitlementStateMachine(on)
    private val sharing = PlayEntitlementStateMachine(on.copy(familySharingEnabled = true))
    private val all = IapRegion.entries.toList()
    private val day = 86_400L

    private fun purchase(
        token: String = "token-a",
        at: Long = 1_000,
        state: PlayPurchaseState = PlayPurchaseState.PURCHASED,
        acknowledged: Boolean = true,
        valid: Boolean = true,
        ownership: PlayPurchaseOwnership = PlayPurchaseOwnership.PURCHASED,
        product: String = on.allRegionsProductId,
    ) = PlayPurchaseSummary(listOf(product), token, at * 1_000, state, acknowledged, valid, ownership)

    private fun PlayEntitlementStateMachine.list(state: PlayEntitlementState, now: Long, vararg purchases: PlayPurchaseSummary) =
        queryAnswered(state, PlayQueryAnswer.Listed(purchases.toList()), now)

    private fun PlayEntitlementStateMachine.owner(ownership: PlayPurchaseOwnership = PlayPurchaseOwnership.PURCHASED) =
        list(PlayEntitlementState(), 1_000, purchase(ownership = ownership)).state

    private fun PlayEntitlementStateMachine.goneForADay(state: PlayEntitlementState, from: Long = 10_000) =
        list(list(state, from).state, from + day).state

    private fun origins(state: PlayEntitlementState, by: PlayEntitlementStateMachine = machine) =
        all.map { by.access(state, it).origin }

    // The standard cases, delivered the way Play delivers

    /**
     * Plays a standard script through the machine. `ev` changes what the
     * account holds and asks again; a refund is the purchase no longer listed
     * in two answers a day apart. Play cannot sell the free pick, so a store
     * record of it is ignored, and the store never repeats an older state.
     */
    private fun play(case: IapStandardCase): String {
        var state = machine.start(PlayEntitlementState()).state
        val account = LinkedHashMap<String, PlayPurchaseSummary>()
        val fetched = LinkedHashMap<String, PlayPurchaseSummary>()
        var now = 0L
        val out = arrayListOf(case.id)
        fun ask() { state = machine.list(state, now, *account.values.toTypedArray()).state }
        for (command in case.script.split(";")) {
            val words = command.trim().split(" ")
            when (words[0]) {
                "ev", "fetch" -> {
                    val (_, token, sec, product, raw) = words
                    val target = if (words[0] == "ev") account else fetched
                    if (words[0] == "ev") now = maxOf(now, sec.toLong())
                    val play = purchase(token, sec.toLong(), product = if (product == "allRegionsBundle") on.allRegionsProductId else product)
                    when (IapTransactionState.fromRaw(raw)!!) {
                        IapTransactionState.VERIFIED_ACTIVE -> target[token] = play
                        IapTransactionState.PENDING_ASK_TO_BUY -> target[token] = play.copy(state = PlayPurchaseState.PENDING)
                        IapTransactionState.UNVERIFIED_SIGNATURE_REJECTED -> {
                            target[token] = play.copy(isSignatureValid = false)
                            ask()
                            // The forged entry is not something the account holds.
                            target.remove(token)
                            continue
                        }
                        IapTransactionState.REVOKED_REFUNDED -> {
                            target.remove(token)
                            ask()
                            now += day
                        }
                    }
                    if (words[0] == "ev") ask()
                }
                "verified" -> { now = words[1].toLong(); ask() }
                "fallback" -> {
                    assertEquals("keychain", words[1])
                    state = machine.start(state, IapStarterFallbackInput(keychainFreeMap = IapRegion.fromRaw(words[2]))).state
                }
                "claim" -> {
                    val claim = machine.claimStarter(state, IapRegion.fromRaw(words[1])!!)
                    state = claim.step.state
                    out += "claim ${words[1]}=${claim.verdict.rawValue}"
                }
                "buy" -> out += IapEntitlementEngine.format(
                    IapEntitlementEngine.evaluatePurchase(IapProduct.fromKey(words[1])!!, state.evaluationLedger),
                )
                "restore" -> {
                    account.putAll(fetched)
                    val begun = machine.beginRestore(state, words[2].toLong())
                    val id = (begun.effects.single() as PlayEntitlementEffect.QueryPurchases).operationId
                    val answer = if (words[1] == "online") PlayQueryAnswer.Listed(account.values.toList()) else PlayQueryAnswer.Unreachable
                    state = machine.queryAnswered(begun.state, answer, words[2].toLong(), id).state
                    out += "restore=${(state.phase as PlayStorePhase.RestoreCompleted).outcome.label}"
                }
                "access" -> out += IapEntitlementEngine.format(
                    IapEntitlementEngine.evaluateAccess(state.evaluationLedger, IapNetwork.fromRaw(words[1])!!, words[2].toLong()),
                )
                "replay" -> {
                    val before = machine.snapshot(state)
                    ask()
                    ask()
                    out += if (machine.snapshot(state) == before) "replay=stable" else "replay=diverged"
                }
                "snap" -> out += IapEntitlementEngine.format(machine.snapshot(state))
                else -> error(command)
            }
        }
        return out.joinToString("|")
    }

    @Test
    fun standardCases_playedThroughTheMachine_giveTheIosLines() {
        // C13 (the machine fixes an inferred pick at once) and C16 (two store
        // records of a free pick, one id for two products) cannot come from
        // Play: the engine alone answers them, in EntitlementContractTest, and
        // the five layers have their own test below.
        val notFromPlay = setOf("C13", "C16")
        val cases = IapEntitlementRegistry.standardCases.filter { it.id !in notFromPlay }
        assertEquals(14, cases.size)
        for (case in cases) {
            val played = when (case.id) {
                // Play lists the present, so the late "active" and "pending" of a refunded purchase never come.
                "C12" -> case.copy(
                    script = "claim kyushuYamaguchi; ev 3001 2000 allRegionsBundle verifiedActive; " +
                        "ev 3001 2000 allRegionsBundle revokedRefunded; ev 3002 2100 allRegionsBundle pendingAskToBuy; snap; replay; snap",
                )
                else -> case
            }
            // A forged purchase is counted beside the ledger, not in it.
            assertEquals(case.id, case.expected.replace("rejected=1", "rejected=0"), play(played))
        }
    }

    @Test
    fun fiveLayers_theInferredOnesCountOnlyWithoutAPurchase_andAreFixedAtOnce() {
        val evidence = IapStarterFallbackInput(airRoutesOpenedFirst = IapRegion.HONG_KONG, earliestRealWorldSave = IapRegion.KANSAI)
        val fresh = machine.start(PlayEntitlementState(), evidence)
        assertEquals(IapRegion.HONG_KONG, machine.snapshot(fresh.state).starterRegion)
        assertEquals(listOf(PlayEntitlementEffect.Persist, PlayEntitlementEffect.QueryPurchases(null)), fresh.effects)
        // Other evidence later does not move it.
        val again = machine.start(fresh.state, IapStarterFallbackInput(earliestRealWorldSave = IapRegion.TAIWAN))
        assertEquals(IapRegion.HONG_KONG, machine.snapshot(again.state).starterRegion)
        assertEquals(listOf(PlayEntitlementEffect.QueryPurchases(null)), again.effects)
        // What was played under a purchase never becomes the free pick, refunded or not.
        for (state in listOf(machine.owner(), machine.goneForADay(machine.owner()))) {
            assertNull(machine.snapshot(machine.start(state, evidence).state).starterRegion)
        }
        // The two explicit layers do count.
        val explicit = machine.start(machine.goneForADay(machine.owner()), evidence.copy(launcherPreferencesFreeMap = IapRegion.TAIWAN))
        assertEquals(PlayRegionAccessOrigin.FREE_STARTER, machine.access(explicit.state, IapRegion.TAIWAN).origin)
        assertEquals(IapRegion.TAIWAN, explicit.state.starterFallback.keychainFreeMap)
    }

    // Paywall off

    @Test
    fun paywallOff_everythingIsOpen_andNothingIsAskedOrChanged() {
        val shipped = PlayEntitlementStateMachine()
        assertFalse(shipped.configuration.isPaywallEnabled)
        assertFalse(shipped.configuration.familySharingEnabled)
        assertEquals("unlock_all_maps", shipped.configuration.allRegionsProductId)
        val badProduct = PlayEntitlementStateMachine(on.copy(allRegionsProductId = ""))
        val badKey = PlayEntitlementStateMachine(on.copy(licensingPublicKey = "not a key"))
        val badTimeout = PlayEntitlementStateMachine(on.copy(purchaseTimeoutSeconds = 0))
        for (inert in listOf(shipped, badProduct, badKey, badTimeout)) {
            val state = PlayEntitlementState()
            val nothing = PlayEntitlementStep(state)
            assertEquals(nothing, inert.start(state, IapStarterFallbackInput(earliestRealWorldSave = IapRegion.KANSAI)))
            assertEquals(nothing, inert.beginPurchase(state, 1).step)
            assertEquals(nothing, inert.beginRestore(state, 1))
            assertEquals(nothing, inert.claimStarter(state, IapRegion.TAIWAN).step)
            assertEquals(nothing, inert.list(state, 1, purchase(acknowledged = false)))
            assertEquals(nothing, inert.purchaseAnswered(state, 1, PlayPurchaseAnswer.Delivered(listOf(purchase())), 1))
            assertEquals(nothing, inert.acknowledged(state, "token-a"))
            assertEquals(List(4) { PlayRegionAccessOrigin.PAYWALL_DISABLED }, origins(state, inert))
            assertTrue(all.all { inert.access(state, it).canStartNewGame })
        }
    }

    // Purchases

    @Test
    fun purchase_grants_thenStores_thenAcknowledges() {
        val start = machine.beginPurchase(PlayEntitlementState(), 100)
        assertEquals(IapPurchaseVerdict.ALLOWED_PURCHASE, start.verdict)
        assertEquals(PlayStorePhase.Purchasing, start.step.state.phase)
        assertEquals(listOf(PlayEntitlementEffect.LaunchPurchase(1, "unlock_all_maps")), start.step.effects)
        // One at a time.
        assertTrue(machine.beginPurchase(start.step.state, 101).step.effects.isEmpty())
        assertTrue(machine.beginRestore(start.step.state, 101).effects.isEmpty())

        val bought = machine.purchaseAnswered(start.step.state, 1, PlayPurchaseAnswer.Delivered(listOf(purchase(acknowledged = false))), 110)
        assertEquals(listOf(PlayEntitlementEffect.Persist, PlayEntitlementEffect.Acknowledge("token-a")), bought.effects)
        assertEquals(PlayStorePhase.PurchaseCompleted, bought.state.phase)
        assertEquals(List(4) { PlayRegionAccessOrigin.PURCHASED_BUNDLE }, origins(bought.state))
        assertEquals(IapPurchaseVerdict.ALREADY_OWNED_BLOCKED, machine.purchaseVerdict(bought.state))
        assertFalse(bought.state.purchases.single().isAcknowledged)

        // Until Play confirms it, every answer asks again.
        val again = machine.list(bought.state, 200, purchase(acknowledged = false))
        assertTrue(PlayEntitlementEffect.Acknowledge("token-a") in again.effects)
        val confirmed = machine.acknowledged(again.state, "token-a")
        assertTrue(confirmed.state.purchases.single().isAcknowledged)
        assertEquals(listOf(PlayEntitlementEffect.Persist), confirmed.effects)
        assertTrue(machine.acknowledged(confirmed.state, "token-a").effects.isEmpty())
    }

    @Test
    fun cancelledIsNoError_failuresAre_andAlreadyOwnedReadsThePurchases() {
        val begun = machine.beginPurchase(PlayEntitlementState(), 100).step.state
        fun answer(answer: PlayPurchaseAnswer) = machine.purchaseAnswered(begun, 1, answer, 110)
        fun failed(failure: PlayPurchaseFailure) = PlayStorePhase.Failed(failure)
        assertEquals(PlayStorePhase.Idle, answer(PlayPurchaseAnswer.UserCancelled).state.phase)
        assertEquals(failed(PlayPurchaseFailure.STORE_UNREACHABLE), answer(PlayPurchaseAnswer.Unreachable).state.phase)
        // Decision 2556: read again as a restore of its own, which ends with a word to the player.
        val owned = answer(PlayPurchaseAnswer.AlreadyOwned)
        assertEquals(PlayStorePhase.Restoring, owned.state.phase)
        assertEquals(listOf(PlayEntitlementEffect.QueryPurchases(2)), owned.effects)
        // Said twice (Play's own callback and the launch's result): the second only reads.
        val twice = machine.purchaseAnswered(owned.state, 1, PlayPurchaseAnswer.AlreadyOwned, 111)
        assertEquals(PlayEntitlementStep(owned.state, listOf(PlayEntitlementEffect.QueryPurchases(null))), twice)
        val forged = answer(PlayPurchaseAnswer.Delivered(listOf(purchase(valid = false, acknowledged = false))))
        assertEquals(failed(PlayPurchaseFailure.VERIFICATION_FAILED), forged.state.phase)
        assertTrue("never acknowledged", forged.effects.isEmpty())
        assertEquals(1, forged.state.rejectedSignatureCount)
        for (useless in listOf(purchase(product = "another_product"), purchase(state = PlayPurchaseState.UNSPECIFIED), purchase(token = ""), purchase(at = -1))) {
            val result = answer(PlayPurchaseAnswer.Delivered(listOf(useless.copy(isAcknowledged = false))))
            assertEquals(failed(PlayPurchaseFailure.PURCHASE_NOT_GRANTED), result.state.phase)
            assertTrue(result.effects.isEmpty())
        }
        assertEquals(PlayStorePhase.Idle, machine.dismissPhase(forged.state).phase)
        assertEquals(PlayStorePhase.Purchasing, machine.dismissPhase(begun).phase)
    }

    @Test
    fun timeout_releasesTheScreen_andALateAnswerStillGrants() {
        val begun = machine.beginPurchase(PlayEntitlementState(), 100).step.state
        assertEquals(begun, machine.tick(begun, 219))
        // A clock set back starts the wait again instead of making it endless.
        assertEquals(50L, machine.tick(begun, 50).operation?.startedAtUnixSec)
        val timedOut = machine.tick(begun, 220)
        assertEquals(PlayStorePhase.Failed(PlayPurchaseFailure.TIMED_OUT), timedOut.phase)
        assertFalse(timedOut.isBusy)
        val late = machine.purchaseAnswered(timedOut, 1, PlayPurchaseAnswer.Delivered(listOf(purchase(acknowledged = false))), 900)
        assertEquals(PlayStorePhase.PurchaseCompleted, late.state.phase)
        assertTrue(machine.snapshot(late.state).bundleActive)
        // Decision 2556: whatever comes late replaces "still working on it" while that is on screen.
        assertEquals(PlayStorePhase.Idle, machine.purchaseAnswered(timedOut, 1, PlayPurchaseAnswer.UserCancelled, 900).state.phase)
        val latePending = PlayPurchaseAnswer.Delivered(listOf(purchase(state = PlayPurchaseState.PENDING, acknowledged = false)))
        assertEquals(PlayStorePhase.AwaitingApproval, machine.purchaseAnswered(timedOut, 1, latePending, 900).state.phase)
        val read = machine.dismissPhase(timedOut)
        assertEquals("already read: nothing to replace", read, machine.purchaseAnswered(read, 1, PlayPurchaseAnswer.Unreachable, 900).state)
        // A late answer to the first does not end the second.
        val second = machine.beginPurchase(timedOut, 300).step.state
        assertEquals(second, machine.purchaseAnswered(second, 1, PlayPurchaseAnswer.UserCancelled, 310).state)
        val restoring = machine.beginRestore(PlayEntitlementState(), 0).state
        assertEquals(
            PlayStorePhase.RestoreCompleted(IapRestoreOutcome.NetworkUnavailableKeptLocalCache),
            machine.tick(restoring, 120).phase,
        )
    }

    @Test
    fun pending_grantsNothing_isNotAskedTwice_andEndsEitherWay() {
        val begun = machine.beginPurchase(PlayEntitlementState(), 100).step.state
        val waiting = purchase(state = PlayPurchaseState.PENDING, acknowledged = false)
        val pending = machine.purchaseAnswered(begun, 1, PlayPurchaseAnswer.Delivered(listOf(waiting)), 110)
        assertEquals(PlayStorePhase.AwaitingApproval, pending.state.phase)
        assertEquals("never acknowledged", listOf(PlayEntitlementEffect.Persist), pending.effects)
        assertFalse(machine.snapshot(pending.state).bundleActive)
        assertEquals(IapPurchaseVerdict.AWAITING_APPROVAL_BLOCKED, machine.beginPurchase(pending.state, 120).verdict)
        // The free pick is still there.
        assertEquals(IapPurchaseVerdict.ALLOWED_FREE_CLAIM, machine.claimStarter(pending.state, IapRegion.TAIWAN).verdict)

        val paid = machine.list(pending.state, 5 * day, purchase(acknowledged = false))
        assertEquals(PlayStorePhase.PurchaseCompleted, paid.state.phase)
        assertNull(paid.state.pendingSinceUnixSec)

        val unreachable = machine.queryAnswered(pending.state, PlayQueryAnswer.Unreachable, 200)
        assertEquals(pending.state, unreachable.state)
        val declined = machine.list(pending.state, 200)
        assertEquals(PlayStorePhase.Idle, declined.state.phase)
        assertEquals(IapPurchaseVerdict.ALLOWED_PURCHASE, machine.purchaseVerdict(declined.state))
        assertNull("nothing was lost", declined.state.lossNotice)
    }

    /** Decision 2556: iOS says "no purchases" only when the answer could prove it. */
    @Test
    fun restore_saysNoPurchases_onlyWhenTheListProvesIt() {
        fun restored(vararg listed: PlayPurchaseSummary): PlayStorePhase {
            val begun = machine.beginRestore(PlayEntitlementState(), 100).state
            return machine.queryAnswered(begun, PlayQueryAnswer.Listed(listed.toList()), 110, 1).state.phase
        }
        fun completed(outcome: IapRestoreOutcome) = PlayStorePhase.RestoreCompleted(outcome)
        assertEquals(completed(IapRestoreOutcome.NoPurchasesFound), restored())
        assertEquals(completed(IapRestoreOutcome.NoPurchasesFound), restored(purchase(product = "another_product")))
        assertEquals(completed(IapRestoreOutcome.RestoredCount(1)), restored(purchase()))
        assertEquals(completed(IapRestoreOutcome.RestoredCount(1)), restored(purchase("token-b", valid = false), purchase()))
        assertEquals(completed(IapRestoreOutcome.NetworkUnavailableKeptLocalCache), restored(purchase(valid = false)))
        assertEquals(completed(IapRestoreOutcome.NetworkUnavailableKeptLocalCache), restored(purchase(token = "")))
        assertEquals(PlayStorePhase.AwaitingApproval, restored(purchase(state = PlayPurchaseState.PENDING, acknowledged = false)))
    }

    // Refunds

    @Test
    fun refund_needsTwoAnswersADayApart() {
        val owned = machine.owner()
        val once = machine.list(owned, 10_000).state
        assertTrue(machine.snapshot(once).bundleActive)
        val tooSoon = machine.list(once, 10_000 + day - 1).state
        assertTrue(machine.snapshot(tooSoon).bundleActive)
        val refunded = machine.list(tooSoon, 10_000 + day)
        assertEquals(listOf(PlayEntitlementEffect.Persist), refunded.effects)
        assertEquals(PlayEntitlementLossCause.REFUNDED, refunded.state.lossNotice)
        val read = machine.dismissLossNotice(refunded.state)
        assertNull(read.state.lossNotice)
        assertEquals(listOf(PlayEntitlementEffect.Persist), read.effects)
        assertTrue(machine.dismissLossNotice(read.state).effects.isEmpty())
        assertEquals(List(4) { PlayRegionAccessOrigin.REVOKED_EXISTING_SAVES_ONLY }, origins(refunded.state))
        // No free region instead, but it can be bought again.
        for (region in all) assertEquals(IapPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE, machine.claimStarter(refunded.state, region).verdict)
        assertEquals(IapPurchaseVerdict.ALLOWED_PURCHASE, machine.purchaseVerdict(refunded.state))

        // Listed again in between: the count starts over.
        val back = machine.list(once, 20_000, purchase()).state
        assertNull(back.purchases.single().missingSinceUnixSec)
        assertTrue(machine.snapshot(machine.list(back, 10_000 + day).state).bundleActive)
        // The clock set back: the count starts over too.
        val earlier = machine.list(once, 500).state
        assertEquals(500L, earlier.purchases.single().missingSinceUnixSec)
        assertTrue(machine.snapshot(machine.list(earlier, 500 + day - 1).state).bundleActive)
    }

    @Test
    fun anUnreachableStoreOrAnUntrustedListNeverRevokes() {
        var state = machine.owner()
        for (n in 1L..400L) state = machine.queryAnswered(state, PlayQueryAnswer.Unreachable, n * day).state
        assertEquals(machine.owner(), state)
        for (n in 1L..5L) {
            state = machine.list(state, n * day, purchase(token = "token-b", valid = false)).state
            state = machine.list(state, n * day, purchase(token = "", acknowledged = false)).state
            // The answer to a purchase is not the account's list.
            state = machine.purchaseAnswered(state, 9, PlayPurchaseAnswer.Delivered(emptyList()), n * day).state
            // Listed in a state we do not know is still listed.
            state = machine.list(state, n * day, purchase(state = PlayPurchaseState.UNSPECIFIED)).state
        }
        assertTrue(machine.snapshot(state).bundleActive)
        assertNull(state.purchases.single().missingSinceUnixSec)
        assertNull(state.lossNotice)
    }

    @Test
    fun aPurchaseWeNeverAcknowledged_isForgottenNotRefunded() {
        val bought = machine.list(PlayEntitlementState(), 1_000, purchase(acknowledged = false)).state
        val gone = machine.goneForADay(bought)
        assertTrue(gone.purchases.isEmpty())
        assertEquals(PlayEntitlementLossCause.NOT_OWNED_CONFIRMED, gone.lossNotice)
        assertEquals(List(4) { PlayRegionAccessOrigin.LOCKED }, origins(gone))
        assertEquals(IapPurchaseVerdict.ALLOWED_FREE_CLAIM, machine.claimStarter(gone, IapRegion.KANSAI).verdict)
    }

    @Test
    fun aPurchaseListedAgain_comesBackUnderANewKey_everyTime() {
        var state = machine.owner()
        for (round in 1..3) {
            state = machine.goneForADay(state, round * 10 * day)
            assertFalse(machine.snapshot(state).bundleActive)
            state = machine.list(state, (round * 10 + 5) * day, purchase()).state
            assertTrue(machine.snapshot(state).bundleActive)
            assertNull(state.lossNotice)
            assertEquals(round + 1, state.purchases.map { it.key }.toSet().size)
            assertEquals(round, state.purchases.last().generation)
        }
        // Reading the same list again adds nothing.
        assertEquals(state.purchases, machine.list(state, 100 * day, purchase()).state.purchases)
    }

    @Test
    fun aRefundOfOneOfTwoPurchases_keepsTheOther() {
        val both = machine.list(PlayEntitlementState(), 1_000, purchase(), purchase(token = "token-b")).state
        val one = machine.list(machine.list(both, 10_000, purchase()).state, 10_000 + day, purchase()).state
        assertEquals(1, one.purchases.count { it.isRefunded })
        assertEquals(List(4) { PlayRegionAccessOrigin.PURCHASED_BUNDLE }, origins(one))
        assertNull(one.lossNotice)
    }

    // Family sharing

    @Test
    fun leavingAFamilyShare_isNoRefund_butARefundIs() {
        val shared = sharing.owner(PlayPurchaseOwnership.FAMILY_SHARED)
        assertEquals(List(4) { PlayRegionAccessOrigin.FAMILY_SHARED_BUNDLE }, origins(shared, sharing))
        val left = sharing.goneForADay(shared)
        assertEquals(PlayEntitlementLossCause.FAMILY_SHARING_EXITED, left.lossNotice)
        val snapshot = sharing.snapshot(left)
        assertTrue(snapshot.revokedProducts.isEmpty())
        assertTrue(snapshot.revokedRegions.isEmpty())
        // What was played goes on; new games are locked as if never bought.
        assertTrue(snapshot.saves.all { it.status == IapSaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED })
        assertEquals(List(4) { PlayRegionAccessOrigin.LOCKED }, origins(left, sharing))
        // The free pick is still the player's, and buying is open.
        assertEquals(IapPurchaseVerdict.ALLOWED_PURCHASE, sharing.purchaseVerdict(left))
        val claim = sharing.claimStarter(left, IapRegion.HONG_KONG)
        assertEquals(IapPurchaseVerdict.ALLOWED_FREE_CLAIM, claim.verdict)
        assertEquals(PlayRegionAccessOrigin.FREE_STARTER, sharing.access(claim.step.state, IapRegion.HONG_KONG).origin)

        // Bought and shared at once: losing the bought one is a refund, whatever the order.
        for (list in listOf(listOf(purchase(), purchase("token-b", ownership = PlayPurchaseOwnership.FAMILY_SHARED)), listOf(purchase("token-b", ownership = PlayPurchaseOwnership.FAMILY_SHARED), purchase()))) {
            val both = sharing.goneForADay(sharing.list(PlayEntitlementState(), 1_000, *list.toTypedArray()).state)
            assertEquals(PlayEntitlementLossCause.REFUNDED, both.lossNotice)
            assertEquals(IapPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE, sharing.claimStarter(both, IapRegion.TAIWAN).verdict)
        }
        // This account's own purchase never turns into a share.
        val relabelled = sharing.list(sharing.owner(), 2_000, purchase(ownership = PlayPurchaseOwnership.FAMILY_SHARED)).state
        assertEquals(PlayEntitlementLossCause.REFUNDED, sharing.goneForADay(relabelled).lossNotice)
    }

    @Test
    fun familySharingOff_aShareGrantsNothing_andAStoredOneIsNotHonoured() {
        val offered = machine.list(PlayEntitlementState(), 1_000, purchase(acknowledged = false, ownership = PlayPurchaseOwnership.FAMILY_SHARED))
        assertTrue(offered.state.purchases.isEmpty())
        assertTrue(offered.effects.none { it is PlayEntitlementEffect.Acknowledge })
        val stored = machine.start(sharing.owner(PlayPurchaseOwnership.FAMILY_SHARED))
        assertTrue(stored.state.purchases.isEmpty())
        assertEquals(List(4) { PlayRegionAccessOrigin.LOCKED }, origins(stored.state))
    }

    @Test
    fun engine_anEndedFamilyShareIsNoRefund_asOnIos() {
        val events = listOf(
            IapTransactionEvent(7, 7, IapProduct.BUNDLE, IapTransactionState.VERIFIED_ACTIVE),
            IapTransactionEvent(7, 7, IapProduct.BUNDLE, IapTransactionState.REVOKED_REFUNDED),
        )
        val refunded = IapEntitlementEngine.snapshot(IapLedger(events))
        val left = IapEntitlementEngine.snapshot(IapLedger(events, familySharedOriginalIds = setOf(7)))
        assertEquals(refunded.saves, left.saves)
        assertEquals(all, refunded.revokedRegions)
        assertEquals(emptyList<IapRegion>(), left.revokedRegions)
        // While it is active the mark changes nothing.
        assertEquals(
            IapEntitlementEngine.snapshot(IapLedger(events.take(1))),
            IapEntitlementEngine.snapshot(IapLedger(events.take(1), familySharedOriginalIds = setOf(7))),
        )
        // A free pick recorded after the share stays valid; after a purchase it does not.
        val pick = IapTransactionEvent(9, 9, IapProduct.starter(IapRegion.KANSAI), IapTransactionState.VERIFIED_ACTIVE)
        assertNull(IapEntitlementEngine.snapshot(IapLedger(events + pick)).starterRegion)
        assertEquals(IapRegion.KANSAI, IapEntitlementEngine.snapshot(IapLedger(events + pick, familySharedOriginalIds = setOf(7))).starterRegion)
    }

    // Saves

    @Test
    fun everyState_opensAndSavesExistingGames() {
        val states = listOf(
            PlayEntitlementState(),
            machine.owner(),
            machine.goneForADay(machine.owner()),
            machine.goneForADay(machine.list(PlayEntitlementState(), 1, purchase(acknowledged = false)).state),
            sharing.goneForADay(sharing.owner(PlayPurchaseOwnership.FAMILY_SHARED)),
            machine.list(PlayEntitlementState(), 1, purchase(valid = false)).state,
        )
        for (state in states) for (region in all) {
            val access = sharing.access(state, region)
            assertTrue(access.canOpenExistingSave)
            assertTrue(access.canSaveExistingGame)
        }
    }

    /** No file that reads or writes a save may name an entitlement. */
    @Test
    fun savesAreReadAndWrittenWithoutAskingForAnEntitlement() {
        val dir = StringsAndWiringTestSources.repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/SaveSlotRepository.kt").parentFile!!
        for (name in listOf("SaveSlotRepository.kt", "GameSession.kt")) {
            val source = java.io.File(dir, name).readText()
            for (word in listOf("Entitlement", "PlayStoreConfiguration", "paywall")) assertFalse("$name: $word", source.contains(word))
        }
    }

    // The stored record

    @Test
    fun storedRecord_roundTrips_andHoldsNoToken() {
        val secret = "secret-purchase-token"
        val states = listOf(
            PlayEntitlementState(),
            machine.claimStarter(PlayEntitlementState(), IapRegion.KANSAI).step.state,
            machine.list(PlayEntitlementState(), 5_000, purchase(token = secret, state = PlayPurchaseState.PENDING)).state,
            machine.list(machine.list(PlayEntitlementState(), 5_000, purchase(token = secret)).state, 6_000).state,
            machine.goneForADay(machine.list(PlayEntitlementState(), 5_000, purchase(token = secret)).state),
            sharing.owner(PlayPurchaseOwnership.FAMILY_SHARED),
        )
        for (state in states) {
            val text = PlayEntitlementCodec.encode(state)
            assertFalse(text.contains(secret))
            val back = PlayEntitlementCodec.decode(text)
            assertEquals(state.ledger, back.ledger)
            assertEquals(state.purchases, back.purchases)
            assertEquals(state.pendingSinceUnixSec, back.pendingSinceUnixSec)
            // Decision 2556: a refund found as the game closes is still told of at the next start.
            assertEquals(state.lossNotice, back.lossNotice)
            assertEquals(text, PlayEntitlementCodec.encode(back))
        }
        assertFalse(purchase(token = secret).toString().contains(secret))
        assertFalse(PlayEntitlementEffect.Acknowledge(secret).toString().contains(secret))
    }

    @Test
    fun storedRecord_aBadFieldFallsBackAlone() {
        for (nothing in listOf(null, "", "{", "[]", "7", "not json")) assertEquals(PlayEntitlementState(), PlayEntitlementCodec.decode(nothing))
        val state = PlayEntitlementCodec.decode(
            """{"schema":1,"lastVerifiedAt":-5,"pendingSince":"soon","starter":{"preferences":"atlantis","backup":"kansai"},
               "purchases":[{"tokenHash":0,"id":4},7,{"tokenHash":3,"id":${Long.MAX_VALUE}},
               {"tokenHash":3,"generation":-1,"id":3,"purchasedAt":-9,"refunded":"yes","ownership":"aunt"}],"later":1}""",
        )
        assertEquals(0L, state.lastVerifiedAtUnixSec)
        assertNull(state.pendingSinceUnixSec)
        assertEquals(IapStarterFallbackInput(keychainFreeMap = IapRegion.KANSAI), state.starterFallback)
        assertEquals(listOf(PlayTrackedPurchase(3, 0, IapTransactionKey(3, 0))), state.purchases)
        assertFalse(state.isStorageReadOnly)
    }

    @Test
    fun storedRecord_ofANewerVersion_isReadButNeverWrittenOver() {
        val newer = PlayEntitlementCodec.encode(machine.owner()).replace("\"schema\":1", "\"schema\":2")
        val state = PlayEntitlementCodec.decode(newer)
        assertTrue(state.isStorageReadOnly)
        assertTrue(machine.snapshot(state).bundleActive)
        assertEquals(IapPurchaseVerdict.ALREADY_OWNED_BLOCKED, machine.claimStarter(state, IapRegion.TAIWAN).verdict)
        // A purchase is still acknowledged: Play lists it again at every start.
        val bought = machine.list(state, 9_000, purchase(token = "token-b", acknowledged = false))
        assertEquals(listOf(PlayEntitlementEffect.Acknowledge("token-b")), bought.effects)
        assertTrue(machine.goneForADay(state).purchases.single().isRefunded)
    }

    @Test
    fun tokenHash_isAlwaysAUsableId() {
        val hashes = (0..20_000).map { PlayEntitlementStateMachine.tokenHash("token-$it") }
        assertEquals(hashes.size, hashes.toSet().size)
        assertTrue(hashes.all { it in 1 until PlayEntitlementState.PENDING_PLACEHOLDER_ID })
    }
}
