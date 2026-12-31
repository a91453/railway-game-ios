package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2098 (Android port of iOS decision 1566): the gate state machine of
 * [RailICFareClearingRegistry], line for line the same as
 * `Sources/GamePresentation/RailICFareClearingGateEngine.swift`.
 *
 * One event at a time, deterministic, whole numbers only: a tap-in opens a trip
 * (or is turned away), a tap-out closes it and charges the card, a top-up or a
 * counter changes the card's lock. A rejected event leaves the card exactly as it
 * was. Every charge keeps `sum(allocations) + clearingFeeMinor == netPaidMinor`.
 */

// Results

/** What kind of event a step was. */
internal enum class RailICFareClearingStepKind(val rawValue: String) {
    /** A tap-in with no trip open. */
    ENTRY("entry"),

    /** A tap-in while a trip was still open: the forgotten tap-out is charged first. */
    MISSED_OUT("missedOut"),

    /** A tap-out on the tap-in operator's own line. */
    SINGLE("single"),

    /** A tap-out on another operator's line, reached by through running. */
    THROUGH("through"),

    /** A tap-out at the tap-in station within the window: free. */
    SAME_FREE("sameFree"),

    /** A tap-out at the tap-in station after the window: the starting fare. */
    SAME_CHARGED("sameCharged"),

    /** A tap-out with no tap-in. */
    NO_ENTRY("noEntry"),

    TOP_UP("topUp"),
    COUNTER("counter"),
}

/** What the gate did. */
internal enum class RailICFareClearingGateVerdict(val rawValue: String) {
    OPEN("open"),

    /** The card is locked (below zero, or waiting for a counter). */
    BLOCKED_LOCKED("blockedLocked"),

    /** The balance is below what a tap-in needs. */
    BLOCKED_BALANCE("blockedBalance"),

    /** No tap-in, and the card system shuts the gate for that. */
    BLOCKED_NO_ENTRY("blockedNoEntry"),

    /** The fare would take the balance past the overdraft limit. */
    BLOCKED_TOP_UP("blockedTopUp"),

    /** Not a gate: a top-up or a counter. */
    SERVICE("service"),
}

/** Why an event was refused outright. */
internal enum class RailICFareClearingRejection(val rawValue: String) {
    INVALID_CARD("invalidCard"),
    UNKNOWN_STATION("unknownStation"),
    CARD_NOT_ACCEPTED("cardNotAccepted"),
    NEGATIVE_TIME("negativeTime"),
    TIME_OUT_OF_RANGE("timeOutOfRange"),
    TIME_WENT_BACKWARDS("timeWentBackwards"),
    NON_POSITIVE_AMOUNT("nonPositiveAmount"),
    AMOUNT_OUT_OF_RANGE("amountOutOfRange"),
    NO_THROUGH_ROUTE("noThroughRoute"),
}

/** One party's share of a charge. */
internal data class RailICFareClearingAllocation(
    val partyID: String,
    val minorUnits: Int,
)

/** What one charge took and who gets it. */
internal data class RailICFareClearingCharge(
    /** The legs' fares added up (or the penalty's base). */
    val grossMinor: Int,
    val throughDiscountMinor: Int,
    /** After the through discount and the rider's concession. */
    val concessionMinor: Int,
    val transferDiscountMinor: Int,
    /** Seconds from the last trip's exit to this trip's entry, if there was one. */
    val transferGapSec: Int?,
    val netPaidMinor: Int,
    val clearingFeeMinor: Int,
    val allocations: List<RailICFareClearingAllocation>,
    /** How far this charge took the balance below zero. */
    val overdraftUsedMinor: Int,
) {
    /** `sum(allocations) + clearingFeeMinor == netPaidMinor`, nothing negative. */
    val conserves: Boolean
        get() = allocations.sumOf { it.minorUnits.toLong() } + clearingFeeMinor.toLong() == netPaidMinor.toLong() &&
            allocations.all { it.minorUnits >= 0 } &&
            throughDiscountMinor >= 0 &&
            transferDiscountMinor >= 0 &&
            clearingFeeMinor >= 0 &&
            transferDiscountMinor <= concessionMinor

    val signature: String
        get() {
            val gap = transferGapSec?.toString() ?: "none"
            val parts = allocations.joinToString(",") { "${it.partyID}:${it.minorUnits}" }
            return "gross=$grossMinor thr=$throughDiscountMinor conc=$concessionMinor xfer=$transferDiscountMinor gap=$gap " +
                "net=$netPaidMinor fee=$clearingFeeMinor alloc=$parts od=$overdraftUsedMinor"
        }
}

/** One processed event. */
internal data class RailICFareClearingStep(
    val kind: RailICFareClearingStepKind,
    val gate: RailICFareClearingGateVerdict,
    val charge: RailICFareClearingCharge?,
    /** The least top-up that would let a [RailICFareClearingGateVerdict.BLOCKED_TOP_UP] gate open. */
    val needMinor: Int,
    val balanceAfterMinor: Int,
    val lockAfter: RailICFareClearingLock,
) {
    val signature: String
        get() {
            val parts = mutableListOf(kind.rawValue, gate.rawValue)
            if (charge != null) parts.add(charge.signature)
            if (needMinor > 0) parts.add("need=$needMinor")
            parts.add("bal=$balanceAfterMinor lock=${lockAfter.rawValue}")
            return parts.joinToString(" ")
        }
}

/** A whole case: its steps, the card at the end and the rejection that stopped it. */
internal data class RailICFareClearingRun(
    val steps: List<RailICFareClearingStep>,
    val finalState: RailICFareClearingCardState?,
    val rejection: RailICFareClearingRejection?,
) {
    val signature: String
        get() {
            val parts = steps.map { it.signature }.toMutableList()
            if (rejection != null) parts.add("reject:${rejection.rawValue}")
            return parts.joinToString(" ; ")
        }
}

/** The updated card state and the step produced by [RailICFareClearingGateEngine.process]. */
internal data class RailICFareClearingProcessOutcome(
    val state: RailICFareClearingCardState,
    val step: RailICFareClearingStep,
)

/** Outcome of an operation that can fail with a [RailICFareClearingRejection] (Swift's `Result`). */
internal sealed interface RailICFareClearingResult<out T> {
    data class Success<out T>(val value: T) : RailICFareClearingResult<T>
    data class Failure(val reason: RailICFareClearingRejection) : RailICFareClearingResult<Nothing>
}

// Engine

internal object RailICFareClearingGateEngine {
    // Arithmetic

    /** `ceil(n / d)` for `n >= 0`, `d > 0`. */
    fun ceilDiv(n: Int, d: Int): Int = ((n.toLong() + d.toLong() - 1L) / d.toLong()).toInt()

    private fun ceilDivLong(n: Long, d: Long): Long = (n + d - 1L) / d

    /** One leg's fare over [meters] on [op]'s line. */
    fun legFare(op: RailICFareClearingOperator, meters: Int): Int {
        val extra = maxOf(0L, meters.toLong() - op.baseMeters.toLong())
        val raw = op.baseFareMinor.toLong() + ceilDivLong(extra, op.stepMeters.toLong()) * op.stepFareMinor.toLong()
        return minOf(op.maxFareMinor.toLong(), raw).toInt()
    }

    /** The rider's fare for [amount]: floor by per-mille, then the cap. */
    fun concession(
        amount: Int,
        system: RailICFareClearingCardSystem,
        profile: RailICFareClearingRiderProfile,
        registry: RailICFareClearingRegistry,
    ): Int {
        val rule = registry.profileRule(system, profile) ?: return amount
        val fare = (amount.toLong() * rule.permille.toLong() / RailICFareClearingConstants.PERMILLE_DENOMINATOR.toLong()).toInt()
        return if (rule.capMinor > 0) minOf(fare, rule.capMinor) else fare
    }

    /**
     * Largest-remainder split of [total] by [weights]: floors first, then one unit
     * each by largest remainder, ties to the earlier index; all to the first when
     * the weights add up to 0. The result always sums to [total].
     */
    fun allocate(total: Int, weights: List<Int>): List<Int> {
        if (weights.isEmpty()) return emptyList()
        val whole = weights.sumOf { it.toLong() }
        if (whole <= 0L) return List(weights.size) { index -> if (index == 0) total else 0 }
        val totalL = total.toLong()
        val shares = MutableList(weights.size) { index -> (totalL * weights[index].toLong() / whole).toInt() }
        val remainders = LongArray(weights.size) { index -> totalL * weights[index].toLong() % whole }
        val left = (totalL - shares.sumOf { it.toLong() }).toInt()
        val order = weights.indices.sortedWith(
            compareByDescending<Int> { remainders[it] }.thenBy { it },
        )
        for (index in order.take(left)) {
            shares[index] += 1
        }
        return shares
    }

    /** FNV-1a 64 of [text]'s UTF-8, as 16 lowercase hex digits. */
    fun fnv1a64(text: String): String {
        var hash: ULong = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    // Charging

    private data class SettleOutcome(
        val state: RailICFareClearingCardState,
        val charge: RailICFareClearingCharge?,
        val need: Int,
    )

    /**
     * Charges [net] to [state], or returns the shortfall when it would pass
     * the overdraft limit (the card unchanged).
     */
    private fun settle(
        state: RailICFareClearingCardState,
        rule: RailICFareClearingCardRule,
        net: Int,
        parties: List<String>,
        weights: List<Int>,
        gross: Int,
        through: Int,
        concession: Int,
        transfer: Int,
        gap: Int?,
    ): SettleOutcome {
        val limit = rule.overdraftLimitMinor
        if (state.balanceMinor.toLong() - net.toLong() < -limit.toLong()) {
            val need = (net.toLong() - limit.toLong() - state.balanceMinor.toLong()).toInt()
            return SettleOutcome(state = state, charge = null, need = need)
        }
        val fee = (net.toLong() * rule.clearingFeePermille.toLong() / RailICFareClearingConstants.PERMILLE_DENOMINATOR.toLong()).toInt()
        val shares = allocate(net - fee, weights = weights)
        val old = state.balanceMinor
        val nextBalance = old - net
        val overdraft = maxOf(0, -nextBalance) - maxOf(0, -old)
        val charge = RailICFareClearingCharge(
            grossMinor = gross,
            throughDiscountMinor = through,
            concessionMinor = concession,
            transferDiscountMinor = transfer,
            transferGapSec = gap,
            netPaidMinor = net,
            clearingFeeMinor = fee,
            allocations = parties.zip(shares) { party, share -> RailICFareClearingAllocation(partyID = party, minorUnits = share) },
            overdraftUsedMinor = overdraft,
        )
        return SettleOutcome(state = state.copy(balanceMinor = nextBalance), charge = charge, need = 0)
    }

    /** The lock after a charge: a review stays (or is set); otherwise below zero locks until a top-up. */
    private fun relock(state: RailICFareClearingCardState, review: Boolean = false): RailICFareClearingCardState {
        val nextLock = if (review || state.lock == RailICFareClearingLock.REVIEW) {
            RailICFareClearingLock.REVIEW
        } else if (state.balanceMinor < 0) {
            RailICFareClearingLock.TOP_UP
        } else {
            RailICFareClearingLock.NONE
        }
        return state.copy(lock = nextLock)
    }

    private fun step(
        kind: RailICFareClearingStepKind,
        gate: RailICFareClearingGateVerdict,
        state: RailICFareClearingCardState,
        charge: RailICFareClearingCharge? = null,
        need: Int = 0,
    ): RailICFareClearingStep = RailICFareClearingStep(
        kind = kind,
        gate = gate,
        charge = charge,
        needMinor = need,
        balanceAfterMinor = state.balanceMinor,
        lockAfter = state.lock,
    )

    // Cards

    /** A fresh card for [seed], or why it cannot be issued. */
    fun issue(
        seed: RailICFareClearingCardSeed,
        registry: RailICFareClearingRegistry = RailICFareClearingRegistry.standard,
    ): RailICFareClearingResult<RailICFareClearingCardState> {
        if (seed.cardID.isEmpty() ||
            seed.balanceMinor !in 0..RailICFareClearingConstants.MAX_AMOUNT_MINOR ||
            registry.cardRule(seed.system) == null ||
            registry.profileRule(seed.system, seed.profile) == null
        ) {
            return RailICFareClearingResult.Failure(RailICFareClearingRejection.INVALID_CARD)
        }
        return RailICFareClearingResult.Success(RailICFareClearingCardState(seed))
    }

    /**
     * One event on [state]: the new card and what the gate did, or a rejection
     * with the card left as it was.
     */
    fun process(
        state: RailICFareClearingCardState,
        event: RailICFareClearingEvent,
        registry: RailICFareClearingRegistry = RailICFareClearingRegistry.standard,
    ): RailICFareClearingResult<RailICFareClearingProcessOutcome> {
        val rule = registry.cardRule(state.system)
            ?: return RailICFareClearingResult.Failure(RailICFareClearingRejection.INVALID_CARD)
        val time = event.timeSec
        if (time < 0) return RailICFareClearingResult.Failure(RailICFareClearingRejection.NEGATIVE_TIME)
        if (time > RailICFareClearingConstants.MAX_TIME_SEC) {
            return RailICFareClearingResult.Failure(RailICFareClearingRejection.TIME_OUT_OF_RANGE)
        }
        if (time < state.lastEventSec) {
            return RailICFareClearingResult.Failure(RailICFareClearingRejection.TIME_WENT_BACKWARDS)
        }
        var card = state.copy(lastEventSec = time)

        when (event.kind) {
            RailICFareClearingEventKind.TOP_UP -> {
                if (event.amountMinor <= 0) {
                    return RailICFareClearingResult.Failure(RailICFareClearingRejection.NON_POSITIVE_AMOUNT)
                }
                if (card.balanceMinor.toLong() + event.amountMinor.toLong() > RailICFareClearingConstants.MAX_AMOUNT_MINOR.toLong()) {
                    return RailICFareClearingResult.Failure(RailICFareClearingRejection.AMOUNT_OUT_OF_RANGE)
                }
                val nextBalance = card.balanceMinor + event.amountMinor
                val nextLock = if (card.lock == RailICFareClearingLock.TOP_UP && nextBalance >= 0) {
                    RailICFareClearingLock.NONE
                } else {
                    card.lock
                }
                card = card.copy(balanceMinor = nextBalance, lock = nextLock)
                return RailICFareClearingResult.Success(
                    RailICFareClearingProcessOutcome(card, step(RailICFareClearingStepKind.TOP_UP, RailICFareClearingGateVerdict.SERVICE, card)),
                )
            }
            RailICFareClearingEventKind.COUNTER_CLEAR -> {
                if (card.lock == RailICFareClearingLock.REVIEW) {
                    val nextLock = if (card.balanceMinor >= 0) RailICFareClearingLock.NONE else RailICFareClearingLock.TOP_UP
                    card = card.copy(lock = nextLock)
                }
                return RailICFareClearingResult.Success(
                    RailICFareClearingProcessOutcome(card, step(RailICFareClearingStepKind.COUNTER, RailICFareClearingGateVerdict.SERVICE, card)),
                )
            }
            RailICFareClearingEventKind.TAP_IN, RailICFareClearingEventKind.TAP_OUT -> Unit
        }

        val station = registry.station(event.stationID)
            ?: return RailICFareClearingResult.Failure(RailICFareClearingRejection.UNKNOWN_STATION)
        val op = registry.operatorRecord(station.operatorID)
            ?: return RailICFareClearingResult.Failure(RailICFareClearingRejection.UNKNOWN_STATION)
        if (op.system != card.system) {
            return RailICFareClearingResult.Failure(RailICFareClearingRejection.CARD_NOT_ACCEPTED)
        }

        if (event.kind == RailICFareClearingEventKind.TAP_IN) {
            return RailICFareClearingResult.Success(tapIn(card, untouched = state, time = time, station = station, op = op, rule = rule, registry = registry))
        }
        return tapOut(card, time = time, station = station, op = op, rule = rule, registry = registry)
    }

    private fun tapIn(
        start: RailICFareClearingCardState,
        untouched: RailICFareClearingCardState,
        time: Int,
        station: RailICFareClearingStation,
        op: RailICFareClearingOperator,
        rule: RailICFareClearingCardRule,
        registry: RailICFareClearingRegistry,
    ): RailICFareClearingProcessOutcome {
        var card = start
        var kind = RailICFareClearingStepKind.ENTRY
        var charge: RailICFareClearingCharge? = null
        val open = card.openEntry
        val previous = if (open != null) registry.operatorRecord(open.operatorID) else null
        if (open != null && previous != null) {
            val gross = previous.maxFareMinor
            val fare = concession(gross, system = card.system, profile = card.profile, registry = registry)
            val settled = settle(
                state = card,
                rule = rule,
                net = fare,
                parties = listOf(previous.id),
                weights = listOf(gross),
                gross = gross,
                through = 0,
                concession = fare,
                transfer = 0,
                gap = null,
            )
            val paid = settled.charge
            if (paid == null) {
                val blocked = untouched.copy(lastEventSec = time)
                return RailICFareClearingProcessOutcome(
                    blocked,
                    step(RailICFareClearingStepKind.MISSED_OUT, RailICFareClearingGateVerdict.BLOCKED_TOP_UP, blocked, need = settled.need),
                )
            }
            card = relock(settled.state).copy(openEntry = null, lastTrip = null)
            kind = RailICFareClearingStepKind.MISSED_OUT
            charge = paid
        }
        if (card.lock != RailICFareClearingLock.NONE) {
            return RailICFareClearingProcessOutcome(card, step(kind, RailICFareClearingGateVerdict.BLOCKED_LOCKED, card, charge = charge))
        }
        val floor = if (rule.entryNeedsBaseFare) maxOf(rule.entryMinimumMinor, op.baseFareMinor) else rule.entryMinimumMinor
        if (card.balanceMinor < floor) {
            return RailICFareClearingProcessOutcome(card, step(kind, RailICFareClearingGateVerdict.BLOCKED_BALANCE, card, charge = charge))
        }
        card = card.copy(openEntry = RailICFareClearingOpenEntry(stationID = station.id, operatorID = op.id, timeSec = time))
        return RailICFareClearingProcessOutcome(card, step(kind, RailICFareClearingGateVerdict.OPEN, card, charge = charge))
    }

    private fun tapOut(
        start: RailICFareClearingCardState,
        time: Int,
        station: RailICFareClearingStation,
        op: RailICFareClearingOperator,
        rule: RailICFareClearingCardRule,
        registry: RailICFareClearingRegistry,
    ): RailICFareClearingResult<RailICFareClearingProcessOutcome> {
        var card = start
        val entry = card.openEntry
        val entryStation = if (entry != null) registry.station(entry.stationID) else null
        val entryOp = if (entry != null) registry.operatorRecord(entry.operatorID) else null
        if (entry == null || entryStation == null || entryOp == null) {
            return RailICFareClearingResult.Success(noEntry(card, op = op, rule = rule, registry = registry))
        }

        if (entry.stationID == station.id) {
            if (time - entry.timeSec <= rule.sameStationWindowSec) {
                card = card.copy(openEntry = null, lastTrip = null)
                return RailICFareClearingResult.Success(
                    RailICFareClearingProcessOutcome(card, step(RailICFareClearingStepKind.SAME_FREE, RailICFareClearingGateVerdict.OPEN, card)),
                )
            }
            val gross = op.baseFareMinor
            val fare = concession(gross, system = card.system, profile = card.profile, registry = registry)
            val settled = settle(
                state = card,
                rule = rule,
                net = fare,
                parties = listOf(op.id),
                weights = listOf(gross),
                gross = gross,
                through = 0,
                concession = fare,
                transfer = 0,
                gap = null,
            )
            val paid = settled.charge
                ?: return RailICFareClearingResult.Success(
                    RailICFareClearingProcessOutcome(
                        card,
                        step(RailICFareClearingStepKind.SAME_CHARGED, RailICFareClearingGateVerdict.BLOCKED_TOP_UP, card, need = settled.need),
                    ),
                )
            card = relock(settled.state).copy(openEntry = null, lastTrip = null)
            return RailICFareClearingResult.Success(
                RailICFareClearingProcessOutcome(
                    card,
                    step(RailICFareClearingStepKind.SAME_CHARGED, RailICFareClearingGateVerdict.OPEN, card, charge = paid),
                ),
            )
        }

        // Cut the trip into legs.
        val kind: RailICFareClearingStepKind
        val legs: List<Pair<String, Int>>
        var throughDiscount = 0
        if (entryOp.id == op.id) {
            kind = RailICFareClearingStepKind.SINGLE
            legs = listOf(op.id to legFare(op, meters = abs(entryStation.positionMeters - station.positionMeters)))
        } else {
            val link = registry.throughRule(entryOp.id, op.id)
                ?: return RailICFareClearingResult.Failure(RailICFareClearingRejection.NO_THROUGH_ROUTE)
            val entryIsA = link.operatorA == entryOp.id
            val boundaryIn = registry.station(if (entryIsA) link.boundaryStationA else link.boundaryStationB)
                ?: return RailICFareClearingResult.Failure(RailICFareClearingRejection.UNKNOWN_STATION)
            val boundaryOut = registry.station(if (entryIsA) link.boundaryStationB else link.boundaryStationA)
                ?: return RailICFareClearingResult.Failure(RailICFareClearingRejection.UNKNOWN_STATION)
            kind = RailICFareClearingStepKind.THROUGH
            legs = listOf(
                entryOp.id to legFare(entryOp, meters = abs(entryStation.positionMeters - boundaryIn.positionMeters)),
                op.id to legFare(op, meters = abs(boundaryOut.positionMeters - station.positionMeters)),
            )
            throughDiscount = minOf(link.throughDiscountMinor, legs.minOfOrNull { it.second } ?: 0)
        }
        val gross = legs.sumOf { it.second }
        val fare = concession(gross - throughDiscount, system = card.system, profile = card.profile, registry = registry)

        // The transfer discount.
        var gap: Int? = null
        var transfer = 0
        var eligible = false
        val previousTrip = card.lastTrip
        if (previousTrip != null) {
            val measured = entry.timeSec - previousTrip.exitTimeSec
            gap = measured
            val transferLink = registry.transferRule(from = previousTrip.exitOperatorID, to = entryOp.id)
            if (transferLink != null && previousTrip.chainLength < transferLink.maxChain && measured >= 0) {
                val within = when (transferLink.anchor) {
                    RailICFareClearingTransferAnchor.PREVIOUS_EXIT -> measured <= transferLink.windowSec
                    RailICFareClearingTransferAnchor.JOURNEY_START -> entry.timeSec - previousTrip.chainStartSec <= transferLink.windowSec
                }
                if (within) {
                    eligible = true
                    transfer = when (transferLink.mode) {
                        RailICFareClearingTransferMode.FIXED_DISCOUNT,
                        RailICFareClearingTransferMode.WAIVE_UP_TO_CAP,
                        -> minOf(transferLink.discountMinor, fare)
                        RailICFareClearingTransferMode.UPGRADE_DIFFERENCE -> minOf(fare, previousTrip.chainBestFareMinor)
                    }
                }
            }
        }
        val net = fare - transfer
        val settled = settle(
            state = card,
            rule = rule,
            net = net,
            parties = legs.map { it.first },
            weights = legs.map { it.second },
            gross = gross,
            through = throughDiscount,
            concession = fare,
            transfer = transfer,
            gap = gap,
        )
        val paid = settled.charge
            ?: return RailICFareClearingResult.Success(
                RailICFareClearingProcessOutcome(card, step(kind, RailICFareClearingGateVerdict.BLOCKED_TOP_UP, card, need = settled.need)),
            )
        card = relock(settled.state)
        val updatedLastTrip = if (eligible && previousTrip != null) {
            RailICFareClearingLastTrip(
                exitOperatorID = op.id,
                exitTimeSec = time,
                chainStartSec = previousTrip.chainStartSec,
                chainLength = previousTrip.chainLength + 1,
                chainBestFareMinor = maxOf(previousTrip.chainBestFareMinor, fare),
            )
        } else {
            RailICFareClearingLastTrip(
                exitOperatorID = op.id,
                exitTimeSec = time,
                chainStartSec = entry.timeSec,
                chainLength = 0,
                chainBestFareMinor = fare,
            )
        }
        card = card.copy(lastTrip = updatedLastTrip, openEntry = null)
        return RailICFareClearingResult.Success(
            RailICFareClearingProcessOutcome(card, step(kind, RailICFareClearingGateVerdict.OPEN, card, charge = paid)),
        )
    }

    private fun noEntry(
        start: RailICFareClearingCardState,
        op: RailICFareClearingOperator,
        rule: RailICFareClearingCardRule,
        registry: RailICFareClearingRegistry,
    ): RailICFareClearingProcessOutcome {
        var card = start
        val gross: Int
        val fare: Int
        when (rule.missingEntryPolicy) {
            RailICFareClearingMissingEntryPolicy.BLOCK_AT_GATE ->
                return RailICFareClearingProcessOutcome(card, step(RailICFareClearingStepKind.NO_ENTRY, RailICFareClearingGateVerdict.BLOCKED_NO_ENTRY, card))
            RailICFareClearingMissingEntryPolicy.CHARGE_MINIMUM_PENALTY -> {
                gross = op.baseFareMinor + rule.missingEntryPenaltyMinor
                fare = concession(op.baseFareMinor, system = card.system, profile = card.profile, registry = registry) +
                    rule.missingEntryPenaltyMinor
            }
            RailICFareClearingMissingEntryPolicy.CHARGE_MAX_FARE,
            RailICFareClearingMissingEntryPolicy.MAX_FARE_LOCK_PENDING,
            -> {
                gross = op.maxFareMinor
                fare = concession(gross, system = card.system, profile = card.profile, registry = registry)
            }
        }
        val settled = settle(
            state = card,
            rule = rule,
            net = fare,
            parties = listOf(op.id),
            weights = listOf(gross),
            gross = gross,
            through = 0,
            concession = fare,
            transfer = 0,
            gap = null,
        )
        val paid = settled.charge
            ?: return RailICFareClearingProcessOutcome(
                card,
                step(RailICFareClearingStepKind.NO_ENTRY, RailICFareClearingGateVerdict.BLOCKED_TOP_UP, card, need = settled.need),
            )
        card = relock(settled.state, review = rule.missingEntryPolicy == RailICFareClearingMissingEntryPolicy.MAX_FARE_LOCK_PENDING)
            .copy(lastTrip = null)
        return RailICFareClearingProcessOutcome(
            card,
            step(RailICFareClearingStepKind.NO_ENTRY, RailICFareClearingGateVerdict.OPEN, card, charge = paid),
        )
    }

    // Cases

    /** Plays a case's events in order, stopping at the first rejection. */
    fun run(
        testCase: RailICFareClearingCase,
        registry: RailICFareClearingRegistry = RailICFareClearingRegistry.standard,
    ): RailICFareClearingRun {
        var card = when (val issued = issue(testCase.card, registry = registry)) {
            is RailICFareClearingResult.Success -> issued.value
            is RailICFareClearingResult.Failure -> return RailICFareClearingRun(steps = emptyList(), finalState = null, rejection = issued.reason)
        }
        val steps = mutableListOf<RailICFareClearingStep>()
        for (event in testCase.events) {
            when (val outcome = process(card, event, registry = registry)) {
                is RailICFareClearingResult.Success -> {
                    card = outcome.value.state
                    steps.add(outcome.value.step)
                }
                is RailICFareClearingResult.Failure -> {
                    return RailICFareClearingRun(steps = steps, finalState = card, rejection = outcome.reason)
                }
            }
        }
        return RailICFareClearingRun(steps = steps, finalState = card, rejection = null)
    }

    val allStandardCases: List<RailICFareClearingCase>
        get() = RailICFareClearingRegistry.standardScenarios + RailICFareClearingRegistry.standardAuditCases

    /** FNV-1a 64 of every standard case's signature, joined by newlines. */
    fun signatureDigest(registry: RailICFareClearingRegistry = RailICFareClearingRegistry.standard): String =
        fnv1a64(allStandardCases.joinToString("\n") { testCase -> run(testCase, registry = registry).signature })

    /** The standard cases whose signature is not the pinned one, as `id: got` lines. */
    fun mismatches(registry: RailICFareClearingRegistry = RailICFareClearingRegistry.standard): List<String> =
        allStandardCases.mapNotNull { testCase ->
            val got = run(testCase, registry = registry).signature
            if (got == testCase.expected) null else "${testCase.id}: $got"
        }

    /** Problems with the registry's own data (empty when it is sound). */
    fun selfCheck(registry: RailICFareClearingRegistry = RailICFareClearingRegistry.standard): List<String> {
        val problems = mutableListOf<String>()
        for (system in RailICFareClearingCardSystem.entries) {
            if (registry.cardRule(system) == null) {
                problems.add("no card rule for ${system.rawValue}")
            }
        }
        for (rule in registry.cardRules) {
            if (rule.minorPerMajor <= 0 ||
                rule.clearingFeePermille < 0 ||
                rule.clearingFeePermille > RailICFareClearingConstants.PERMILLE_DENOMINATOR ||
                rule.entryMinimumMinor < 0 ||
                rule.overdraftLimitMinor < 0 ||
                rule.sameStationWindowSec < 0 ||
                rule.missingEntryPenaltyMinor < 0
            ) {
                problems.add("card rule ${rule.system.rawValue} has a value out of range")
            }
        }
        for (op in registry.operators) {
            if (op.baseFareMinor < 0 ||
                op.baseMeters < 0 ||
                op.stepMeters <= 0 ||
                op.stepFareMinor < 0 ||
                op.maxFareMinor < op.baseFareMinor
            ) {
                problems.add("operator ${op.id} has a fare out of range")
            }
        }
        for (station in registry.stations) {
            if (registry.operatorRecord(station.operatorID) == null) {
                problems.add("station ${station.id} has no operator")
            }
            if (station.positionMeters !in 0..RailICFareClearingConstants.MAX_METERS) {
                problems.add("station ${station.id} is out of range")
            }
        }
        val ids = registry.stations.map { it.id }
        if (ids.toSet().size != ids.size) {
            problems.add("a station id is used twice")
        }
        for (rule in registry.throughRules) {
            val a = registry.station(rule.boundaryStationA)
            val b = registry.station(rule.boundaryStationB)
            if (a?.operatorID != rule.operatorA || b?.operatorID != rule.operatorB || rule.throughDiscountMinor < 0) {
                problems.add("through rule ${rule.id} is inconsistent")
            }
        }
        for (rule in registry.transferRules) {
            val from = registry.operatorRecord(rule.fromOperatorID)
            val to = registry.operatorRecord(rule.toOperatorID)
            if (from == null ||
                to == null ||
                from.system != to.system ||
                rule.windowSec < 0 ||
                rule.discountMinor < 0 ||
                rule.maxChain !in 1..RailICFareClearingConstants.MAX_CHAIN_LIMIT
            ) {
                problems.add("transfer rule ${rule.id} is inconsistent")
            }
        }
        for (system in RailICFareClearingCardSystem.entries) {
            for (profile in RailICFareClearingRiderProfile.entries) {
                val rule = registry.profileRule(system, profile)
                if (rule == null) {
                    problems.add("no profile rule for ${system.rawValue} ${profile.rawValue}")
                    continue
                }
                if (rule.permille !in 0..RailICFareClearingConstants.PERMILLE_DENOMINATOR || rule.capMinor < 0) {
                    problems.add("profile rule ${system.rawValue} ${profile.rawValue} is out of range")
                }
            }
        }
        return problems
    }
}
