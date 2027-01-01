package io.github.a91453.railwaygame

// Decision 1862 (docs/decisions/1862.md): the Google Play side of the single
// "all maps" unlock, as a pure Kotlin state machine. It is what iOS's
// `AppStoreIAPCoordinator` is to StoreKit 2: it turns what the store says into
// the ledger that [IapEntitlementEngine] judges, and holds no entitlement rule
// of its own.
//
// There is no billing library here. Since decision 2556 [PlayBillingCoordinator]
// drives it: it maps Play's answers into [PlayPurchaseSummary] values and carries
// out the returned [PlayEntitlementEffect]s in order. While the paywall is off
// ([PlayStoreConfiguration.current]) every operation returns the state it was
// given and asks for nothing.
//
// Play has no client call that lists refunds: a refunded purchase just stops
// being listed. So a refund is inferred, and only on evidence:
// - only a purchase this device has seen can be refunded;
// - only an answered query counts, never an unreachable store;
// - a purchase we had acknowledged, missing from two answered queries at least
//   [REFUND_CONFIRMATION_SECONDS] apart, is refunded; one we never managed to
//   acknowledge (Play returns the money by itself after three days) is
//   forgotten as if it was never bought, so the free pick is not lost;
// - a purchase that is listed again comes back, under a new key, because for
//   one key a revocation always wins.
//
// No clock, no randomness, no Android types: every time is passed in, in whole
// Unix seconds. Purchase tokens are never kept: only a hash of them is.

/** One purchase as Play lists it, already reduced to plain values by the adapter. */
data class PlayPurchaseSummary(
    val productIds: List<String>,
    val purchaseToken: String,
    val purchaseTimeMillis: Long,
    val state: PlayPurchaseState,
    val isAcknowledged: Boolean,
    /** Whether the signature check passed; when it did not, nothing in here is trusted. */
    val isSignatureValid: Boolean,
    val ownership: PlayPurchaseOwnership = PlayPurchaseOwnership.PURCHASED,
) {
    /** Without the token, so it cannot reach a log. */
    override fun toString(): String =
        "PlayPurchaseSummary(state=$state, acknowledged=$isAcknowledged, signatureValid=$isSignatureValid, ownership=$ownership)"
}

enum class PlayPurchaseState { PURCHASED, PENDING, UNSPECIFIED }

/** Who bought it. Play lists no family shares for one-time products today; the rule is kept equal to iOS. */
enum class PlayPurchaseOwnership(val rawValue: String) {
    PURCHASED("purchased"),
    FAMILY_SHARED("familyShared"),
    ;

    companion object {
        fun fromRaw(raw: String): PlayPurchaseOwnership? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The answer to "which purchases does this account have now". */
sealed interface PlayQueryAnswer {
    /** The store answered: the list is complete. */
    data class Listed(val purchases: List<PlayPurchaseSummary>) : PlayQueryAnswer

    /** Offline, timed out, or no Play on the device: proves nothing. */
    data object Unreachable : PlayQueryAnswer
}

/** The answer to a purchase the player started. */
sealed interface PlayPurchaseAnswer {
    data class Delivered(val purchases: List<PlayPurchaseSummary>) : PlayPurchaseAnswer

    /** The player closed the sheet: not an error. */
    data object UserCancelled : PlayPurchaseAnswer

    /** Play refuses because the account has it already: the purchases are read again. */
    data object AlreadyOwned : PlayPurchaseAnswer

    data object Unreachable : PlayPurchaseAnswer
}

/** What could not be done (iOS `IAPCoordinatorFailure`). Cancelled and pending are not failures. */
enum class PlayPurchaseFailure { STORE_UNREACHABLE, VERIFICATION_FAILED, PURCHASE_NOT_GRANTED, TIMED_OUT }

/** What a store screen shows (iOS `IAPCoordinatorPhase`). */
sealed interface PlayStorePhase {
    data object Idle : PlayStorePhase
    data object Purchasing : PlayStorePhase
    data object Restoring : PlayStorePhase
    data object AwaitingApproval : PlayStorePhase
    data object PurchaseCompleted : PlayStorePhase
    data class RestoreCompleted(val outcome: IapRestoreOutcome) : PlayStorePhase
    data class Failed(val failure: PlayPurchaseFailure) : PlayStorePhase
}

/** Why paid access was lost, for one notice (iOS `IAPEntitlementLossCause`). */
enum class PlayEntitlementLossCause(val rawValue: String) {
    REFUNDED("refunded"),
    FAMILY_SHARING_EXITED("familySharingExited"),

    /** The store no longer lists a purchase that was never acknowledged: not counted as a refund. */
    NOT_OWNED_CONFIRMED("notOwnedConfirmed"),
    ;

    companion object {
        fun fromRaw(raw: String): PlayEntitlementLossCause? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Why a region is open or closed (iOS `IAPRegionAccessOrigin`). */
enum class PlayRegionAccessOrigin {
    PAYWALL_DISABLED,
    PURCHASED_BUNDLE,
    FAMILY_SHARED_BUNDLE,
    FREE_STARTER,
    REVOKED_EXISTING_SAVES_ONLY,
    LOCKED,
}

/** What a region can do now. Saves have no switch on purpose: they always open and always save. */
data class PlayRegionAccess(val region: IapRegion, val origin: PlayRegionAccessOrigin) {
    val canStartNewGame: Boolean
        get() = origin != PlayRegionAccessOrigin.REVOKED_EXISTING_SAVES_ONLY && origin != PlayRegionAccessOrigin.LOCKED
    val canOpenExistingSave: Boolean get() = true
    val canSaveExistingGame: Boolean get() = true
}

/** A purchase of the all-maps product this device has seen. */
data class PlayTrackedPurchase(
    /** The hash of its token; the token itself is never kept. */
    val tokenHash: Long,
    /** 0 the first time; one more each time it comes back after an inferred refund. */
    val generation: Int,
    val key: IapTransactionKey,
    val isRefunded: Boolean = false,
    val isAcknowledged: Boolean = false,
    /** When an answered query first left it out; `null` while it is listed. */
    val missingSinceUnixSec: Long? = null,
    val ownership: PlayPurchaseOwnership = PlayPurchaseOwnership.PURCHASED,
)

data class PlayStoreOperation(val id: Int, val kind: Kind, val startedAtUnixSec: Long) {
    enum class Kind { PURCHASE, RESTORE }
}

/** Everything the machine remembers. The first four fields and [lossNotice] are stored; the rest live with the process. */
data class PlayEntitlementState(
    val purchases: List<PlayTrackedPurchase> = emptyList(),
    val starterFallback: IapStarterFallbackInput = IapStarterFallbackInput(),
    /** Set while the store holds a purchase that waits for its payment or a parent. */
    val pendingSinceUnixSec: Long? = null,
    /** When the store last answered (0: never). */
    val lastVerifiedAtUnixSec: Long = 0,
    /** A newer version of the game wrote the stored record: it is read, never overwritten. */
    val isStorageReadOnly: Boolean = false,
    val phase: PlayStorePhase = PlayStorePhase.Idle,
    val operation: PlayStoreOperation? = null,
    val lastOperationId: Int = 0,
    /** Decision 2556: kept until the player has read it, as on iOS, though the game is closed in between. */
    val lossNotice: PlayEntitlementLossCause? = null,
    val rejectedSignatureCount: Int = 0,
) {
    val isBusy: Boolean get() = operation != null

    /** The stored purchases as [IapEntitlementEngine] reads them, without the pending one. */
    val ledger: IapLedger
        get() = IapLedger(
            events = purchases.map {
                val state = if (it.isRefunded) IapTransactionState.REVOKED_REFUNDED else IapTransactionState.VERIFIED_ACTIVE
                IapTransactionEvent(it.key, IapProduct.BUNDLE, state)
            },
            starterFallback = starterFallback,
            lastVerifiedAtUnixSec = lastVerifiedAtUnixSec,
            familySharedOriginalIds = purchases
                .filter { it.ownership == PlayPurchaseOwnership.FAMILY_SHARED }
                .map { it.key.originalTransactionId }
                .toSet(),
        )

    /** The ledger every verdict is made from: [ledger] and the one pending request, if any. */
    val evaluationLedger: IapLedger
        get() {
            val since = pendingSinceUnixSec ?: return ledger
            val pending = IapTransactionEvent(
                PENDING_PLACEHOLDER_ID, maxOf(0L, since), IapProduct.BUNDLE, IapTransactionState.PENDING_ASK_TO_BUY,
            )
            return ledger.let { it.copy(events = it.events + pending) }
        }

    companion object {
        /** The key of the pending request in [evaluationLedger]; no real purchase ever gets it. */
        const val PENDING_PLACEHOLDER_ID: Long = Long.MAX_VALUE
    }
}

/** What the adapter does next, in order. An acknowledgement always comes after what it confirms was stored. */
sealed interface PlayEntitlementEffect {
    /** Store [PlayEntitlementCodec.encode] of the new state. */
    data object Persist : PlayEntitlementEffect

    /** Open Play's purchase sheet; answer with [PlayEntitlementStateMachine.purchaseAnswered]. */
    data class LaunchPurchase(val operationId: Int, val productId: String) : PlayEntitlementEffect

    /** Ask for the account's purchases; a restore answers with its [operationId]. */
    data class QueryPurchases(val operationId: Int?) : PlayEntitlementEffect

    /** Acknowledge within Play's three days; then call [PlayEntitlementStateMachine.acknowledged]. */
    data class Acknowledge(val purchaseToken: String) : PlayEntitlementEffect {
        override fun toString(): String = "Acknowledge"
    }
}

data class PlayEntitlementStep(
    val state: PlayEntitlementState,
    val effects: List<PlayEntitlementEffect> = emptyList(),
)

data class PlayPurchaseStart(val verdict: IapPurchaseVerdict, val step: PlayEntitlementStep)

data class PlayStarterClaim(val verdict: IapPurchaseVerdict, val step: PlayEntitlementStep)

class PlayEntitlementStateMachine(val configuration: PlayStoreConfiguration = PlayStoreConfiguration.current) {
    private val engine = IapEntitlementEngine
    private val isActive: Boolean get() = configuration.isPaywallActive

    // Start

    /**
     * The first step after loading. [evidence] is what the device knows now
     * about the free first map; what was resolved before stands where it is
     * silent. The two inferred layers (air routes, saves) only count while no
     * purchase is on record, and are then fixed so they cannot drift.
     */
    fun start(state: PlayEntitlementState, evidence: IapStarterFallbackInput = IapStarterFallbackInput()): PlayEntitlementStep {
        if (!isActive) return PlayEntitlementStep(state)
        val purchases = if (configuration.familySharingEnabled) {
            state.purchases
        } else {
            state.purchases.filter { it.ownership != PlayPurchaseOwnership.FAMILY_SHARED }
        }
        val explicit = IapStarterFallbackInput(
            launcherPreferencesFreeMap = evidence.launcherPreferencesFreeMap ?: state.starterFallback.launcherPreferencesFreeMap,
            keychainFreeMap = evidence.keychainFreeMap ?: state.starterFallback.keychainFreeMap,
        )
        val inferred = if (purchases.isEmpty()) {
            explicit.copy(
                airRoutesOpenedFirst = evidence.airRoutesOpenedFirst,
                earliestRealWorldSave = evidence.earliestRealWorldSave,
            )
        } else {
            explicit
        }
        val resolved = engine.resolveStarter(inferred).region
        val started = state.copy(
            purchases = purchases,
            starterFallback = explicit.copy(keychainFreeMap = explicit.keychainFreeMap ?: resolved),
        )
        return PlayEntitlementStep(started, persistIfChanged(state, started) + PlayEntitlementEffect.QueryPurchases(null))
    }

    // Reading

    fun snapshot(state: PlayEntitlementState): IapEntitlementSnapshot = engine.snapshot(state.evaluationLedger)

    fun access(state: PlayEntitlementState, region: IapRegion): PlayRegionAccess {
        if (!isActive) return PlayRegionAccess(region, PlayRegionAccessOrigin.PAYWALL_DISABLED)
        val snapshot = snapshot(state)
        val origin = when {
            snapshot.bundleActive -> if (hasOwnActivePurchase(state)) {
                PlayRegionAccessOrigin.PURCHASED_BUNDLE
            } else {
                PlayRegionAccessOrigin.FAMILY_SHARED_BUNDLE
            }
            snapshot.starterRegion == region -> PlayRegionAccessOrigin.FREE_STARTER
            region in snapshot.revokedRegions -> PlayRegionAccessOrigin.REVOKED_EXISTING_SAVES_ONLY
            else -> PlayRegionAccessOrigin.LOCKED
        }
        return PlayRegionAccess(region, origin)
    }

    fun purchaseVerdict(state: PlayEntitlementState): IapPurchaseVerdict =
        if (isActive) {
            engine.evaluatePurchase(IapProduct.BUNDLE, state.evaluationLedger).verdict
        } else {
            IapPurchaseVerdict.NOT_PURCHASABLE
        }

    // The player's actions

    /** The free first map. [IapPurchaseVerdict.NOT_PURCHASABLE] with the paywall off: there is nothing to pick. */
    fun claimStarter(state: PlayEntitlementState, region: IapRegion): PlayStarterClaim {
        if (!isActive) return PlayStarterClaim(IapPurchaseVerdict.NOT_PURCHASABLE, PlayEntitlementStep(state))
        val claim = engine.claimStarter(region, state.evaluationLedger)
        val claimed = state.copy(starterFallback = claim.ledger.starterFallback)
        return PlayStarterClaim(claim.verdict, PlayEntitlementStep(claimed, persistIfChanged(state, claimed)))
    }

    /** Starts nothing when the verdict is not [IapPurchaseVerdict.ALLOWED_PURCHASE] or something is already running. */
    fun beginPurchase(state: PlayEntitlementState, nowSec: Long): PlayPurchaseStart {
        val verdict = purchaseVerdict(state)
        if (verdict != IapPurchaseVerdict.ALLOWED_PURCHASE || state.isBusy) {
            return PlayPurchaseStart(verdict, PlayEntitlementStep(state))
        }
        val begun = begin(state, PlayStoreOperation.Kind.PURCHASE, nowSec)
        val launch = PlayEntitlementEffect.LaunchPurchase(begun.lastOperationId, configuration.allRegionsProductId)
        return PlayPurchaseStart(verdict, PlayEntitlementStep(begun, listOf(launch)))
    }

    fun beginRestore(state: PlayEntitlementState, nowSec: Long): PlayEntitlementStep {
        if (!isActive || state.isBusy) return PlayEntitlementStep(state)
        val begun = begin(state, PlayStoreOperation.Kind.RESTORE, nowSec)
        return PlayEntitlementStep(begun, listOf(PlayEntitlementEffect.QueryPurchases(begun.lastOperationId)))
    }

    /** The player read a result: back to idle. Does nothing while something is running. */
    fun dismissPhase(state: PlayEntitlementState): PlayEntitlementState =
        if (state.isBusy) state else state.copy(phase = PlayStorePhase.Idle)

    fun dismissLossNotice(state: PlayEntitlementState): PlayEntitlementStep {
        val read = state.copy(lossNotice = null)
        return PlayEntitlementStep(read, persistIfChanged(state, read))
    }

    // The store's answers

    /**
     * The answer to purchase [operationId]. One that comes after its time was
     * up still grants what it bought, but no longer changes a newer operation.
     */
    fun purchaseAnswered(
        state: PlayEntitlementState,
        operationId: Int,
        answer: PlayPurchaseAnswer,
        nowSec: Long,
    ): PlayEntitlementStep {
        if (!isActive) return PlayEntitlementStep(state)
        val isCurrent = state.operation?.let { it.id == operationId && it.kind == PlayStoreOperation.Kind.PURCHASE } == true
        // Decision 2556: its time was up, but the screen still tells of it: the answer replaces that (iOS
        // `handleLatePurchaseResult`), or a player who then closed the sheet would be told Play is still at work.
        val isLateOnScreen = state.operation == null && operationId == state.lastOperationId &&
            state.phase == PlayStorePhase.Failed(PlayPurchaseFailure.TIMED_OUT)
        val ownsScreen = isCurrent || isLateOnScreen
        fun ended(phase: PlayStorePhase) = if (ownsScreen) state.copy(operation = null, phase = phase) else state
        return when (answer) {
            PlayPurchaseAnswer.UserCancelled -> PlayEntitlementStep(ended(PlayStorePhase.Idle))
            PlayPurchaseAnswer.Unreachable ->
                PlayEntitlementStep(ended(PlayStorePhase.Failed(PlayPurchaseFailure.STORE_UNREACHABLE)))
            // Decision 2556: read again as a restore, so the player is told what came of it, found or not.
            PlayPurchaseAnswer.AlreadyOwned -> if (ownsScreen) {
                beginRestore(state.copy(operation = null), nowSec)
            } else {
                PlayEntitlementStep(state, listOf(PlayEntitlementEffect.QueryPurchases(null)))
            }
            is PlayPurchaseAnswer.Delivered -> {
                val before = if (isCurrent) state.copy(operation = null) else state
                val reading = read(before, answer.purchases, nowSec, isCompleteList = false)
                val phase = when {
                    !ownsScreen -> reading.step.state.phase
                    hasPaidAccess(reading.step.state) -> PlayStorePhase.PurchaseCompleted
                    reading.foundPending -> PlayStorePhase.AwaitingApproval
                    reading.foundBadSignature -> PlayStorePhase.Failed(PlayPurchaseFailure.VERIFICATION_FAILED)
                    else -> PlayStorePhase.Failed(PlayPurchaseFailure.PURCHASE_NOT_GRANTED)
                }
                reading.step.copy(state = reading.step.state.copy(phase = phase))
            }
        }
    }

    /**
     * The account's purchases, asked for when the connection opens, when the
     * app comes back to the front, or by a restore ([operationId]).
     */
    fun queryAnswered(
        state: PlayEntitlementState,
        answer: PlayQueryAnswer,
        nowSec: Long,
        operationId: Int? = null,
    ): PlayEntitlementStep {
        if (!isActive) return PlayEntitlementStep(state)
        val isCurrentRestore = operationId != null &&
            state.operation?.let { it.id == operationId && it.kind == PlayStoreOperation.Kind.RESTORE } == true
        val before = if (isCurrentRestore) state.copy(operation = null) else state
        return when (answer) {
            PlayQueryAnswer.Unreachable -> PlayEntitlementStep(
                if (isCurrentRestore) {
                    before.copy(phase = PlayStorePhase.RestoreCompleted(IapRestoreOutcome.NetworkUnavailableKeptLocalCache))
                } else {
                    before
                },
            )
            is PlayQueryAnswer.Listed -> {
                val reading = read(before, answer.purchases, nowSec, isCompleteList = true)
                if (!isCurrentRestore) return reading.step
                val phase = when {
                    reading.grantedCount > 0 -> PlayStorePhase.RestoreCompleted(IapRestoreOutcome.RestoredCount(reading.grantedCount))
                    // Decision 2556: there is a purchase, still waiting to be paid or approved.
                    reading.foundPending -> PlayStorePhase.AwaitingApproval
                    // "No purchases" is only said when the answer could prove it (iOS `applySyncResult`).
                    !reading.provesAbsence -> PlayStorePhase.RestoreCompleted(IapRestoreOutcome.NetworkUnavailableKeptLocalCache)
                    else -> PlayStorePhase.RestoreCompleted(IapRestoreOutcome.NoPurchasesFound)
                }
                reading.step.copy(state = reading.step.state.copy(phase = phase))
            }
        }
    }

    /** Play confirmed the acknowledgement of [purchaseToken]: from now on its disappearance is a refund. */
    fun acknowledged(state: PlayEntitlementState, purchaseToken: String): PlayEntitlementStep {
        if (!isActive) return PlayEntitlementStep(state)
        val hash = tokenHash(purchaseToken)
        val updated = state.copy(
            purchases = state.purchases.map { if (it.tokenHash == hash && !it.isRefunded) it.copy(isAcknowledged = true) else it },
        )
        return PlayEntitlementStep(updated, persistIfChanged(state, updated))
    }

    /** Releases the screen when an operation has had no answer for [PlayStoreConfiguration.purchaseTimeoutSeconds]. */
    fun tick(state: PlayEntitlementState, nowSec: Long): PlayEntitlementState {
        val operation = state.operation ?: return state
        // The clock was set back: count again from now rather than wait for it to catch up.
        if (nowSec < operation.startedAtUnixSec) return state.copy(operation = operation.copy(startedAtUnixSec = maxOf(0L, nowSec)))
        if (nowSec - operation.startedAtUnixSec < configuration.purchaseTimeoutSeconds) return state
        val phase = when (operation.kind) {
            PlayStoreOperation.Kind.PURCHASE -> PlayStorePhase.Failed(PlayPurchaseFailure.TIMED_OUT)
            PlayStoreOperation.Kind.RESTORE ->
                PlayStorePhase.RestoreCompleted(IapRestoreOutcome.NetworkUnavailableKeptLocalCache)
        }
        return state.copy(operation = null, phase = phase)
    }

    // Reading a list of purchases: the one path every delivery takes

    private class Reading(
        val step: PlayEntitlementStep,
        val grantedCount: Int,
        val foundPending: Boolean,
        val foundBadSignature: Boolean,
        /** The whole list, and every entry in it could be trusted. */
        val provesAbsence: Boolean,
    )

    private fun read(
        state: PlayEntitlementState,
        listed: List<PlayPurchaseSummary>,
        nowSec: Long,
        isCompleteList: Boolean,
    ): Reading {
        val now = maxOf(0L, nowSec)
        val purchases = state.purchases.toMutableList()
        val present = HashSet<Long>()
        val granted = HashSet<Long>()
        val toAcknowledge = LinkedHashSet<String>()
        var foundPending = false
        var rejected = 0
        // One entry that cannot be trusted leaves open which purchase it is, so
        // such a list still grants but no longer proves that anything is gone.
        var provesAbsence = isCompleteList

        for (purchase in listed) {
            if (configuration.allRegionsProductId !in purchase.productIds) continue
            if (!purchase.isSignatureValid) {
                rejected += 1
                provesAbsence = false
                continue
            }
            if (purchase.purchaseToken.isEmpty() || purchase.purchaseTimeMillis < 0) {
                provesAbsence = false
                continue
            }
            if (purchase.ownership == PlayPurchaseOwnership.FAMILY_SHARED && !configuration.familySharingEnabled) continue
            val hash = tokenHash(purchase.purchaseToken)
            present.add(hash)
            when (purchase.state) {
                PlayPurchaseState.UNSPECIFIED -> Unit
                PlayPurchaseState.PENDING -> foundPending = true
                PlayPurchaseState.PURCHASED -> {
                    granted.add(hash)
                    grant(purchases, hash, purchase)
                    if (!purchase.isAcknowledged) toAcknowledge.add(purchase.purchaseToken)
                }
            }
        }

        val hadPaidAccess = hasPaidAccess(state)
        var lossCause: PlayEntitlementLossCause? = null
        if (provesAbsence) {
            val kept = ArrayList<PlayTrackedPurchase>()
            for (purchase in purchases) {
                val missingSince = purchase.missingSinceUnixSec
                when {
                    purchase.isRefunded || purchase.tokenHash in present -> kept.add(purchase)
                    // First miss, or the clock was set back: start counting from now.
                    missingSince == null || now < missingSince -> kept.add(purchase.copy(missingSinceUnixSec = now))
                    now - missingSince < REFUND_CONFIRMATION_SECONDS -> kept.add(purchase)
                    purchase.isAcknowledged -> {
                        kept.add(purchase.copy(isRefunded = true, missingSinceUnixSec = null))
                        lossCause = when (purchase.ownership) {
                            PlayPurchaseOwnership.PURCHASED -> PlayEntitlementLossCause.REFUNDED
                            PlayPurchaseOwnership.FAMILY_SHARED -> lossCause ?: PlayEntitlementLossCause.FAMILY_SHARING_EXITED
                        }
                    }
                    else -> lossCause = lossCause ?: PlayEntitlementLossCause.NOT_OWNED_CONFIRMED
                }
            }
            purchases.clear()
            purchases.addAll(kept)
        }

        val hasPaidAccess = purchases.any { !it.isRefunded }
        val pendingSince = when {
            hasPaidAccess -> null
            foundPending -> state.pendingSinceUnixSec ?: now
            provesAbsence -> null
            else -> state.pendingSinceUnixSec
        }
        val wasWaiting = state.pendingSinceUnixSec != null || state.phase == PlayStorePhase.AwaitingApproval ||
            state.phase == PlayStorePhase.Failed(PlayPurchaseFailure.TIMED_OUT)
        val phase = when {
            state.isBusy -> state.phase
            // An approval, or a late purchase, that arrives in the background.
            hasPaidAccess && !hadPaidAccess && wasWaiting -> PlayStorePhase.PurchaseCompleted
            // The request the screen waited on was declined or ran out.
            pendingSince == null && state.phase == PlayStorePhase.AwaitingApproval -> PlayStorePhase.Idle
            else -> state.phase
        }
        val updated = state.copy(
            purchases = purchases,
            pendingSinceUnixSec = pendingSince,
            lastVerifiedAtUnixSec = if (isCompleteList) maxOf(state.lastVerifiedAtUnixSec, now) else state.lastVerifiedAtUnixSec,
            phase = phase,
            lossNotice = when {
                hasPaidAccess -> null
                hadPaidAccess -> lossCause
                else -> state.lossNotice
            },
            rejectedSignatureCount = state.rejectedSignatureCount + rejected,
        )
        val effects = persistIfChanged(state, updated) + toAcknowledge.map { PlayEntitlementEffect.Acknowledge(it) }
        return Reading(PlayEntitlementStep(updated, effects), granted.size, foundPending, rejected > 0, provesAbsence)
    }

    private fun grant(purchases: MutableList<PlayTrackedPurchase>, hash: Long, purchase: PlayPurchaseSummary) {
        val index = purchases.indexOfLast { it.tokenHash == hash }
        val known = purchases.getOrNull(index)
        if (known != null && !known.isRefunded) {
            purchases[index] = known.copy(
                isAcknowledged = known.isAcknowledged || purchase.isAcknowledged,
                missingSinceUnixSec = null,
                // Once this account's own purchase, always so: its refund never passes for a family share that ended.
                ownership = if (known.ownership == PlayPurchaseOwnership.PURCHASED) known.ownership else purchase.ownership,
            )
            return
        }
        val generation = if (known == null) 0 else known.generation + 1
        val id = if (generation == 0) hash else tokenHash("${purchase.purchaseToken}#$generation")
        purchases.add(
            PlayTrackedPurchase(
                tokenHash = hash,
                generation = generation,
                key = IapTransactionKey(id, purchase.purchaseTimeMillis / 1_000),
                isAcknowledged = purchase.isAcknowledged,
                ownership = purchase.ownership,
            ),
        )
    }

    // Helpers

    private fun begin(state: PlayEntitlementState, kind: PlayStoreOperation.Kind, nowSec: Long): PlayEntitlementState {
        val id = state.lastOperationId + 1
        return state.copy(
            operation = PlayStoreOperation(id, kind, maxOf(0L, nowSec)),
            lastOperationId = id,
            phase = when (kind) {
                PlayStoreOperation.Kind.PURCHASE -> PlayStorePhase.Purchasing
                PlayStoreOperation.Kind.RESTORE -> PlayStorePhase.Restoring
            },
        )
    }

    private fun hasPaidAccess(state: PlayEntitlementState): Boolean = state.purchases.any { !it.isRefunded }

    private fun hasOwnActivePurchase(state: PlayEntitlementState): Boolean =
        state.purchases.any { !it.isRefunded && it.ownership == PlayPurchaseOwnership.PURCHASED }

    private fun persistIfChanged(before: PlayEntitlementState, after: PlayEntitlementState): List<PlayEntitlementEffect> =
        if (after.isStorageReadOnly || PlayEntitlementCodec.encode(before) == PlayEntitlementCodec.encode(after)) {
            emptyList()
        } else {
            listOf(PlayEntitlementEffect.Persist)
        }

    companion object {
        /** How far apart the two answered queries that miss a purchase must be. */
        const val REFUND_CONFIRMATION_SECONDS: Long = 86_400

        /** A positive id for a purchase token (FNV-1a 64), never the pending placeholder. */
        fun tokenHash(purchaseToken: String): Long {
            val hash = (IapEntitlementEngine.fnv1a64(purchaseToken) and Long.MAX_VALUE.toULong()).toLong()
            return hash.coerceIn(1L, PlayEntitlementState.PENDING_PLACEHOLDER_ID - 1)
        }
    }
}

/**
 * The stored form of [PlayEntitlementState]: JSON, schema 1. It holds no
 * purchase token. A field that cannot be read falls back alone; a record of a
 * newer schema is read as far as it is understood and never written over.
 */
object PlayEntitlementCodec {
    const val SCHEMA: Long = 1

    fun encode(state: PlayEntitlementState): String = buildString {
        fun text(value: String?) = if (value == null) "null" else "\"$value\""
        append("{\"schema\":").append(SCHEMA)
        append(",\"lastVerifiedAt\":").append(state.lastVerifiedAtUnixSec)
        append(",\"pendingSince\":").append(state.pendingSinceUnixSec)
        append(",\"starter\":{\"preferences\":").append(text(state.starterFallback.launcherPreferencesFreeMap?.rawValue))
        append(",\"backup\":").append(text(state.starterFallback.keychainFreeMap?.rawValue)).append('}')
        append(",\"purchases\":[")
        state.purchases.forEachIndexed { index, purchase ->
            if (index > 0) append(',')
            append("{\"tokenHash\":").append(purchase.tokenHash)
            append(",\"generation\":").append(purchase.generation)
            append(",\"id\":").append(purchase.key.originalTransactionId)
            append(",\"purchasedAt\":").append(purchase.key.purchaseTimestampSec)
            append(",\"refunded\":").append(purchase.isRefunded)
            append(",\"acknowledged\":").append(purchase.isAcknowledged)
            append(",\"missingSince\":").append(purchase.missingSinceUnixSec)
            append(",\"ownership\":").append(text(purchase.ownership.rawValue)).append('}')
        }
        append("],\"lossNotice\":").append(text(state.lossNotice?.rawValue)).append('}')
    }

    /** Nothing stored, or nothing readable, is a fresh state: the store's next answer fills it again. */
    fun decode(stored: String?): PlayEntitlementState {
        val root = MiniJson.parseObject(stored) ?: return PlayEntitlementState()
        val starter = root.obj("starter")
        val purchases = root.array("purchases").orEmpty().mapNotNull(::purchase)
        return PlayEntitlementState(
            purchases = purchases.distinctBy { it.key },
            starterFallback = IapStarterFallbackInput(
                launcherPreferencesFreeMap = starter?.string("preferences")?.let(IapRegion::fromRaw),
                keychainFreeMap = starter?.string("backup")?.let(IapRegion::fromRaw),
            ),
            pendingSinceUnixSec = root.time("pendingSince"),
            lastVerifiedAtUnixSec = root.time("lastVerifiedAt") ?: 0,
            isStorageReadOnly = (root.long("schema") ?: SCHEMA) > SCHEMA,
            lossNotice = root.string("lossNotice")?.let(PlayEntitlementLossCause::fromRaw),
        )
    }

    private fun purchase(value: JsonValue): PlayTrackedPurchase? {
        val item = value as? JsonValue.Object ?: return null
        val hash = item.long("tokenHash")?.takeIf { it > 0 } ?: return null
        val id = item.long("id")?.takeIf { it > 0 && it != PlayEntitlementState.PENDING_PLACEHOLDER_ID } ?: return null
        return PlayTrackedPurchase(
            tokenHash = hash,
            generation = item.int("generation")?.takeIf { it >= 0 } ?: 0,
            key = IapTransactionKey(id, item.time("purchasedAt") ?: 0),
            // Unreadable: taken as still owned, the reading that costs the player nothing.
            isRefunded = item.bool("refunded") ?: false,
            isAcknowledged = item.bool("acknowledged") ?: false,
            missingSinceUnixSec = item.time("missingSince"),
            ownership = item.string("ownership")?.let(PlayPurchaseOwnership::fromRaw) ?: PlayPurchaseOwnership.PURCHASED,
        )
    }

    private fun JsonValue.Object.time(name: String): Long? = long(name)?.takeIf { it >= 0 }
}
