package io.github.a91453.railwaygame

import android.app.Activity
import android.content.Context
import androidx.core.content.edit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

// Decision 2556 (docs/decisions/2556.md): Google Play Billing behind decision 1862's
// state machine, iOS's `AppStoreIAPCoordinator` (decision 1673) for Android. It
// decides nothing itself: it asks [PlayBillingGateway], hands the answers to
// [PlayEntitlementStateMachine] and carries out the effects that come back, in
// their order.
//
// - Paywall off, or a configuration that fails validation: everything is open, no
//   gateway is made, nothing is read or written.
// - One purchase or restore at a time; a second tap starts nothing.
// - A purchase is stored before it is acknowledged, and never written to a log.
// - A store that cannot be reached takes nothing away.
// - An acknowledgement that failed is tried again while the game runs (decision 2573): Play
//   returns the money after three days without one.
// - What comes after the player left the page is carried out but not told (iOS decision 1801).

/** Where the machine's record is kept. */
interface PlayEntitlementStorage {
    fun load(): String?

    /** Returns once it is written, or its writing was tried. */
    suspend fun save(record: String)
}

/** What is known of the product's price (iOS `IAPProductAvailability`). */
sealed interface PlayProductState {
    data object NotLoaded : PlayProductState
    data object Loading : PlayProductState
    data class Available(val formattedPrice: String) : PlayProductState

    /** Play answered and does not sell it here. */
    data object NotFound : PlayProductState

    data object Unavailable : PlayProductState
}

/** What the screens read (iOS `IAPCoordinatorSnapshot`). */
data class PlayBillingSnapshot(
    val isPaywallActive: Boolean,
    val regions: List<PlayRegionAccess>,
    val phase: PlayStorePhase = PlayStorePhase.Idle,
    val isBusy: Boolean = false,
    /** Every map is open through a purchase. `false` with the paywall off, where nothing needs one. */
    val unlockedAll: Boolean = false,
    val starterRegion: IapRegion? = null,
    /** Whether a free first map can still be chosen. */
    val needsStarterSelection: Boolean = false,
    /** What [NewRegionPicker] judges by; `null` with the paywall off. */
    val ledger: IapLedger? = null,
    /** A purchase waits to be paid or approved. */
    val isAwaitingApproval: Boolean = false,
    val purchaseVerdict: IapPurchaseVerdict = IapPurchaseVerdict.NOT_PURCHASABLE,
    val product: PlayProductState = PlayProductState.NotLoaded,
    /** Paid access was lost; shown once, until [PlayBillingCoordinator.dismissLossNotice]. */
    val lossNotice: PlayEntitlementLossCause? = null,
) {
    val canPurchase: Boolean get() = isPaywallActive && !isBusy && purchaseVerdict == IapPurchaseVerdict.ALLOWED_PURCHASE
    val canRestore: Boolean get() = isPaywallActive && !isBusy
}

/** Used on one thread, [scope]'s: the main thread in the app. */
class PlayBillingCoordinator(
    configuration: PlayStoreConfiguration,
    private val storage: PlayEntitlementStorage,
    private val gatewayFactory: PlayBillingGatewayFactory,
    private val scope: CoroutineScope,
    private val nowSec: () -> Long = { System.currentTimeMillis() / 1_000 },
    private val sleepSec: suspend (Long) -> Unit = { delay(it * 1_000) },
) {
    private val machine = PlayEntitlementStateMachine(configuration)
    private val timeoutSec = configuration.purchaseTimeoutSeconds
    private val productId = configuration.allRegionsProductId
    private val isActive = configuration.isPaywallActive

    private var state = PlayEntitlementState()
    private var product: PlayProductState = PlayProductState.NotLoaded
    private var gateway: PlayBillingGateway? = null
    private var isStarted = false
    private var isRefreshing = false

    /** The purchase the sheet was last opened for: Play's callback does not say which it answers. */
    private var launchedOperationId = 0

    /** Decision 2573: the operation the player left the page on. */
    private var leftOperationId: Int? = null
    private var isAcknowledgementWatched = false

    /** Hashes of the tokens being acknowledged now: the sheet's answer and a refresh may both ask. */
    private val acknowledging = HashSet<Long>()
    private val writing = Mutex()

    private val _snapshot = MutableStateFlow(snapshotNow())
    val snapshot: StateFlow<PlayBillingSnapshot> = _snapshot.asStateFlow()

    /** Once, when the game opens. [evidence] is what the device knows of the free first map. */
    fun start(evidence: IapStarterFallbackInput = IapStarterFallbackInput()) {
        if (!isActive || isStarted) return
        isStarted = true
        state = PlayEntitlementCodec.decode(storage.load())
        apply(machine.start(state, evidence))
    }

    /**
     * Decision 2593 (AUD-08): supplies starter evidence inferred off the main thread after
     * [start] (such as [IapStarterFallbackInput.earliestRealWorldSave] scanned from existing
     * saves). Safe to call from any background thread: dispatches onto [scope], delegates
     * resolution to [PlayEntitlementStateMachine.start] (so explicit picks and purchase/refund
     * records always take precedence), and persists only when the starter fallback changes.
     */
    fun applyStarterEvidence(evidence: IapStarterFallbackInput) {
        if (!isActive) return
        scope.launch {
            if (!isStarted) return@launch
            val before = state.starterFallback
            val step = machine.start(state, evidence)
            if (step.state.starterFallback == before) return@launch
            // Initial start already launched QueryPurchases(null); only persist the newly latched starter.
            val persistOnly = step.effects.filterIsInstance<PlayEntitlementEffect.Persist>()
            apply(PlayEntitlementStep(step.state, persistOnly))
        }
    }

    /** Whenever the game comes back to the front: a purchase may have been paid, approved or refunded meanwhile. */
    fun refresh() {
        if (!isStarted) return
        scope.launch { carryOut(PlayEntitlementEffect.QueryPurchases(null), activity = null) }
    }

    /** The product's price, for the purchase page. */
    fun loadProduct() {
        if (!isActive || product == PlayProductState.Loading) return
        val known = product as? PlayProductState.Available
        product = PlayProductState.Loading
        publish()
        scope.launch {
            product = when (val answer = asking(PlayProductAnswer.Unreachable) { store().queryProduct(productId) }) {
                is PlayProductAnswer.Found -> PlayProductState.Available(answer.formattedPrice)
                PlayProductAnswer.NotFound -> PlayProductState.NotFound
                PlayProductAnswer.Unreachable -> known ?: PlayProductState.Unavailable
            }
            publish()
        }
    }

    /** Buys the all-maps unlock; Play's sheet opens over [activity]. Starts nothing while something else runs. */
    fun purchase(activity: Activity?) {
        if (!isStarted) return
        apply(machine.beginPurchase(state, nowSec()).step, activity)
    }

    fun restorePurchases() {
        if (!isStarted) return
        apply(machine.beginRestore(state, nowSec()))
    }

    /** The free first map, recorded when its game has opened. */
    fun claimStarter(region: IapRegion) {
        if (!isStarted) return
        apply(machine.claimStarter(state, region).step)
    }

    /** The player read the result, or left the page before there was one: then it is not told on the next visit. */
    fun dismissPhase() {
        leftOperationId = state.operation?.id
        apply(PlayEntitlementStep(machine.dismissPhase(state)))
    }

    fun dismissLossNotice() = apply(machine.dismissLossNotice(state))

    /** The screen is gone for good. What Play still has to say is read at the next start. */
    fun close() {
        gateway?.close()
        gateway = null
        scope.cancel()
    }

    private fun apply(step: PlayEntitlementStep, activity: Activity? = null) {
        val before = state.operation?.id
        state = step.state
        if (before != null && before == leftOperationId && state.operation?.id != before) {
            // "Already owned" goes on as a restore, which was left as well.
            leftOperationId = state.operation?.id
            state = machine.dismissPhase(state)
        }
        publish()
        state.operation?.id?.takeIf { it != before }?.let(::watch)
        if (step.effects.isNotEmpty()) scope.launch { for (effect in step.effects) carryOut(effect, activity) }
    }

    private suspend fun carryOut(effect: PlayEntitlementEffect, activity: Activity?) {
        when (effect) {
            PlayEntitlementEffect.Persist -> writing.withLock {
                // The newest state, whichever step asked: an older one never lands on top of it.
                asking(Unit) { storage.save(PlayEntitlementCodec.encode(state)) }
            }
            is PlayEntitlementEffect.LaunchPurchase -> {
                launchedOperationId = effect.operationId
                val refused = asking<PlayPurchaseAnswer?>(PlayPurchaseAnswer.Unreachable) {
                    store().launchPurchase(activity, effect.productId) {
                        state.operation?.id == effect.operationId && leftOperationId != effect.operationId
                    }
                }
                if (refused != null) apply(machine.purchaseAnswered(state, effect.operationId, refused, nowSec()))
            }
            is PlayEntitlementEffect.QueryPurchases -> {
                val isQuiet = effect.operationId == null
                if (isQuiet && isRefreshing) return
                if (isQuiet) isRefreshing = true
                try {
                    val answer = asking(PlayQueryAnswer.Unreachable) { store().queryPurchases() }
                    apply(machine.queryAnswered(state, answer, nowSec(), effect.operationId))
                    if (answer == PlayQueryAnswer.Unreachable) watchAcknowledgement()
                } finally {
                    if (isQuiet) isRefreshing = false
                }
            }
            is PlayEntitlementEffect.Acknowledge -> {
                val hash = PlayEntitlementStateMachine.tokenHash(effect.purchaseToken)
                if (!acknowledging.add(hash)) return
                try {
                    val confirmed = asking(false) { store().acknowledge(effect.purchaseToken) }
                    if (confirmed) apply(machine.acknowledged(state, effect.purchaseToken))
                } finally {
                    acknowledging.remove(hash)
                }
                // Not now: the next answer that lists it asks again, within Play's three days.
                watchAcknowledgement()
            }
        }
    }

    private val owesAcknowledgement: Boolean get() = state.purchases.any { !it.isRefunded && !it.isAcknowledged }

    /**
     * Decision 2573: reads the purchases again, less and less often, until the one that is owed an
     * acknowledgement has it. The token is not kept, so only Play's list can bring it back.
     */
    private fun watchAcknowledgement() {
        if (isAcknowledgementWatched || !owesAcknowledgement) return
        isAcknowledgementWatched = true
        scope.launch {
            var tries = 0
            while (owesAcknowledgement) {
                sleepSec(ACKNOWLEDGE_AGAIN_SECONDS[minOf(tries++, ACKNOWLEDGE_AGAIN_SECONDS.lastIndex)])
                if (owesAcknowledgement) carryOut(PlayEntitlementEffect.QueryPurchases(null), activity = null)
            }
            isAcknowledgementWatched = false
        }
    }

    /** Releases the screen when operation [id] is not answered in time. */
    private fun watch(id: Int) {
        scope.launch {
            while (true) {
                val startedAt = state.operation?.takeIf { it.id == id }?.startedAtUnixSec ?: return@launch
                sleepSec((startedAt + timeoutSec - nowSec()).coerceIn(1, timeoutSec))
                if (state.operation?.id != id) return@launch
                apply(PlayEntitlementStep(machine.tick(state, nowSec())))
            }
        }
    }

    private fun store(): PlayBillingGateway = gateway ?: gatewayFactory.create { answer ->
        scope.launch { apply(machine.purchaseAnswered(state, launchedOperationId, answer, nowSec())) }
    }.also { gateway = it }

    /** A store or a disk that throws is one that did not answer. The reason goes nowhere: it might name the purchase. */
    private suspend fun <T> asking(unanswered: T, ask: suspend () -> T): T = try {
        ask()
    } catch (stopped: CancellationException) {
        throw stopped
    } catch (_: Exception) {
        unanswered
    }

    private fun publish() {
        _snapshot.value = snapshotNow()
    }

    private fun snapshotNow(): PlayBillingSnapshot {
        val regions = IapRegion.entries.map { machine.access(state, it) }
        if (!isActive) return PlayBillingSnapshot(isPaywallActive = false, regions = regions)
        val known = machine.snapshot(state)
        return PlayBillingSnapshot(
            isPaywallActive = true,
            regions = regions,
            phase = state.phase,
            isBusy = state.isBusy,
            unlockedAll = known.bundleActive,
            starterRegion = known.starterRegion,
            needsStarterSelection = IapRegion.entries.any {
                machine.claimStarter(state, it).verdict == IapPurchaseVerdict.ALLOWED_FREE_CLAIM
            },
            ledger = state.evaluationLedger,
            isAwaitingApproval = state.pendingSinceUnixSec != null && !known.bundleActive,
            purchaseVerdict = machine.purchaseVerdict(state),
            product = product,
            lossNotice = state.lossNotice,
        )
    }

    companion object {
        /** The waits before an acknowledgement is tried again; the last one repeats. */
        internal val ACKNOWLEDGE_AGAIN_SECONDS = listOf(15L, 60L, 300L, 900L, 3_600L)

        /** The app's own: on the main thread, against Google Play, its record in a preferences file of its own. */
        fun create(context: Context, configuration: PlayStoreConfiguration): PlayBillingCoordinator {
            val app = context.applicationContext
            return PlayBillingCoordinator(
                configuration = configuration,
                storage = SharedPreferencesPlayEntitlementStorage(app),
                gatewayFactory = { onAnswer -> GooglePlayBillingGateway(app, configuration.licensingPublicKey, onAnswer) },
                scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate),
            )
        }
    }
}

/** The record holds no purchase token ([PlayEntitlementCodec]); the file is opened at the first use, never with the paywall off. */
internal class SharedPreferencesPlayEntitlementStorage(private val context: Context) : PlayEntitlementStorage {
    private val prefs by lazy { context.getSharedPreferences(FILE_NAME, Context.MODE_PRIVATE) }

    override fun load(): String? = prefs.getString(KEY_RECORD, null)

    override suspend fun save(record: String) = withContext(Dispatchers.IO) {
        // commit, not apply: the purchase is acknowledged right after.
        prefs.edit(commit = true) { putString(KEY_RECORD, record) }
    }

    private companion object {
        const val FILE_NAME = "play_entitlement"
        const val KEY_RECORD = "record"
    }
}
