package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.JapanCrossRegionTransferConstants as Constants
import io.github.a91453.railwaygame.JapanCrossRegionTransferRegistry as Registry

/*
 * Decision 2100: Android 1:1 deterministic counterpart of
 * Sources/GamePresentation/JapanCrossRegionTransferEngine.swift (decision 1511,
 * JAPAN-CROSS-REGION-TRANSFER-TIMETABLE-SPEC).
 *
 * Three parts: the walk a connection needs at a hub and whether a late
 * connection is comfortable, tight, held for or missed; the fare of a journey
 * across operators (connection discount rounded down to 10 yen, IC transfer
 * discounts, through-running deductions) settled between the operators so that
 * the shares add up to the fare to the yen; and the sixteen standard cases,
 * compared character for character.
 *
 * Whole numbers only (64-bit `Long`, matching Swift's 64-bit `Int`), no
 * randomness and no clock: the same input always gives the same output on
 * every platform.
 */

// MARK: - Results

enum class JapanCrossRegionConnectionOutcome(val rawValue: String) {
    /** The margin is at least [Constants.COMFORTABLE_MARGIN_SEC]. */
    COMFORTABLE_CONNECTION("comfortableConnection"),

    /** The passenger makes it with less margin than that. */
    TIGHT_CONNECTION("tightConnection"),

    /** Short, but the outbound train waits for the passenger. */
    HOLD_TRIGGERED("holdTriggered"),

    /** Short, and the train cannot wait: the passenger takes the next one. */
    MISSED_REBOOK_NEXT("missedRebookNext"),
}

data class JapanCrossRegionConnectionResult(
    val outcome: JapanCrossRegionConnectionOutcome,
    val availableSec: Long,
    val requiredSec: Long,
    /** `availableSec - requiredSec`; negative when short. */
    val marginSec: Long,
    /** How long the outbound train is held (only [JapanCrossRegionConnectionOutcome.HOLD_TRIGGERED]). */
    val holdSec: Long,
    /** When the passenger actually leaves the hub. */
    val departureSec: Long,
    /** From the actual arrival to that departure. */
    val passengerWaitSec: Long,
    /** How much later than planned the passenger leaves. */
    val netDelaySec: Long,
)

/** One operator's share of a fare. */
data class JapanCrossRegionOperatorShare(
    val operatorID: String,
    val amountJPY: Long,
)

data class JapanCrossRegionFareSettlement(
    val kind: JapanCrossRegionFareKind,
    /** What the passenger pays. */
    val netPassengerFareJPY: Long,
    /** How much less than the legs' and charges' full amounts that is. */
    val discountJPY: Long,
    /** Per operator, in the order operators first appear among the legs. */
    val shares: List<JapanCrossRegionOperatorShare>,
)

enum class JapanCrossRegionTransferError(val code: String) {
    UNKNOWN_HUB("unknownHub"),
    UNKNOWN_LINK("unknownLink"),
    LINK_NOT_AT_HUB("linkNotAtHub"),
    TIME_OUT_OF_RANGE("timeOutOfRange"),
    DEPARTURE_BEFORE_ARRIVAL("departureBeforeArrival"),
    INVALID_NEXT_DEPARTURE("invalidNextDeparture"),
    NO_NEXT_DEPARTURE("noNextDeparture"),
    NO_REACHABLE_DEPARTURE("noReachableDeparture"),
    INVALID_LEG_COUNT("invalidLegCount"),
    NEGATIVE_AMOUNT("negativeAmount"),
    AMOUNT_OUT_OF_RANGE("amountOutOfRange"),
    INVALID_DISTANCE("invalidDistance"),
    NOT_TEN_YEN_UNIT("notTenYenUnit"),
    MISSING_BASE_FARE("missingBaseFare"),
    MISSING_JR_LEG("missingJRLeg"),
    UNEXPECTED_LEG_FARE("unexpectedLegFare"),
    UNEXPECTED_JR_CHARGE("unexpectedJRCharge"),
    EXPRESS_CHARGE_MISMATCH("expressChargeMismatch"),
    NO_THROUGH_RUNNING_RULE("noThroughRunningRule"),
}

/** Typed outcome mirroring Swift's `Result<T, JapanCrossRegionTransferError>`. */
sealed class JapanCrossRegionEvalResult<out T> {
    data class Success<T>(val value: T) : JapanCrossRegionEvalResult<T>()
    data class Failure(val error: JapanCrossRegionTransferError) : JapanCrossRegionEvalResult<Nothing>()

    fun getOrThrow(): T = when (this) {
        is Success -> value
        is Failure -> error("JapanCrossRegionTransferError.${error.code}")
    }

    fun errorOrNull(): JapanCrossRegionTransferError? = (this as? Failure)?.error
}

/** A case's result: a connection, a fare, or a rejection. */
sealed class JapanCrossRegionCaseResult {
    data class Connection(val result: JapanCrossRegionConnectionResult) : JapanCrossRegionCaseResult()
    data class Fare(val settlement: JapanCrossRegionFareSettlement) : JapanCrossRegionCaseResult()
    data class Rejected(val error: JapanCrossRegionTransferError) : JapanCrossRegionCaseResult()
}

/** One standard case whose actual signature differs from its expected one. */
data class JapanCrossRegionCaseMismatch(
    val id: String,
    val expected: String,
    val actual: String,
)

// MARK: - Engine

object JapanCrossRegionTransferEngine {
    // MARK: Transfer time

    /**
     * The seconds a link needs: the walk, plus the peak penalty at the
     * peak and the step-free extra in accessible mode.
     */
    fun requiredSec(link: JapanCrossRegionTransferLink, peak: Boolean, accessible: Boolean): Long =
        link.minTransferSec + (if (peak) link.peakPenaltySec else 0L) + (if (accessible) link.accessibleExtraSec else 0L)

    /** Whether a connection is comfortable, tight, held for or missed. */
    fun evaluateConnection(
        request: JapanCrossRegionConnectionRequest,
        hubs: List<JapanCrossRegionHub> = Registry.hubs,
        links: List<JapanCrossRegionTransferLink> = Registry.links,
        holdRules: List<JapanCrossRegionHoldRule> = Registry.holdRules,
    ): JapanCrossRegionEvalResult<JapanCrossRegionConnectionResult> {
        if (hubs.none { it.id == request.hubID }) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.UNKNOWN_HUB)
        }
        val link = links.firstOrNull { it.id == request.linkID }
            ?: return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.UNKNOWN_LINK)
        if (link.hubID != request.hubID) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.LINK_NOT_AT_HUB)
        }
        val times = mutableListOf(request.scheduledArrivalSec, request.actualArrivalSec, request.scheduledDepartureSec)
        request.nextDepartureSec?.let { times.add(it) }
        if (times.any { it !in 0L..Constants.MAX_TIME_SEC }) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.TIME_OUT_OF_RANGE)
        }
        if (request.scheduledDepartureSec < request.scheduledArrivalSec) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.DEPARTURE_BEFORE_ARRIVAL)
        }
        val nextDeparture = request.nextDepartureSec
        if (nextDeparture != null && nextDeparture <= request.scheduledDepartureSec) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.INVALID_NEXT_DEPARTURE)
        }

        val available = request.scheduledDepartureSec - request.actualArrivalSec
        val required = requiredSec(link = link, peak = request.peak, accessible = request.accessible)
        val margin = available - required

        fun result(outcome: JapanCrossRegionConnectionOutcome, hold: Long, departure: Long) =
            JapanCrossRegionConnectionResult(
                outcome = outcome,
                availableSec = available,
                requiredSec = required,
                marginSec = margin,
                holdSec = hold,
                departureSec = departure,
                passengerWaitSec = departure - request.actualArrivalSec,
                netDelaySec = departure - request.scheduledDepartureSec,
            )

        if (margin >= Constants.COMFORTABLE_MARGIN_SEC) {
            return JapanCrossRegionEvalResult.Success(
                result(JapanCrossRegionConnectionOutcome.COMFORTABLE_CONNECTION, hold = 0L, departure = request.scheduledDepartureSec),
            )
        }
        if (margin >= 0L) {
            return JapanCrossRegionEvalResult.Success(
                result(JapanCrossRegionConnectionOutcome.TIGHT_CONNECTION, hold = 0L, departure = request.scheduledDepartureSec),
            )
        }
        val shortfall = -margin
        val maxHold = minOf(
            holdRules.firstOrNull { it.holdClass == request.outboundClass }?.maxHoldSec ?: 0L,
            Constants.MAX_HOLD_CAP_SEC,
        )
        if (maxHold > 0L && shortfall <= maxHold) {
            return JapanCrossRegionEvalResult.Success(
                result(
                    JapanCrossRegionConnectionOutcome.HOLD_TRIGGERED,
                    hold = shortfall,
                    departure = request.scheduledDepartureSec + shortfall,
                ),
            )
        }
        if (nextDeparture == null) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.NO_NEXT_DEPARTURE)
        }
        if (nextDeparture - request.actualArrivalSec < required) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.NO_REACHABLE_DEPARTURE)
        }
        return JapanCrossRegionEvalResult.Success(
            result(JapanCrossRegionConnectionOutcome.MISSED_REBOOK_NEXT, hold = 0L, departure = nextDeparture),
        )
    }

    // MARK: Fares

    /** `amount` rounded down to a whole 10 yen (`amount >= 0`). */
    fun roundDown10JPY(amount: Long): Long = amount - amount % Constants.YEN_ROUNDING_UNIT

    /**
     * The index of the main-haul leg among [indices]: the longest, the
     * first of equals. `null` for none.
     */
    fun primaryIndex(indices: List<Int>, legs: List<JapanCrossRegionFareLeg>): Int? {
        var best: Int? = null
        for (index in indices) {
            if (best == null || legs[index].distanceM > legs[best].distanceM) {
                best = index
            }
        }
        return best
    }

    /**
     * [total] split in proportion to [weights] with whole-yen floors; what
     * the floors leave goes to [primary]. The shares always add up to
     * [total]. With no weight at all (or no total) every share is 0.
     */
    fun zeroLeakSplit(total: Long, weights: List<Long>, primary: Int): List<Long> {
        val sum = weights.sum()
        if (total <= 0L || sum <= 0L) return List(weights.size) { 0L }
        val shares = MutableList(weights.size) { index -> total * weights[index] / sum }
        shares[primary] += total - shares.sum()
        return shares
    }

    /** The fare of a journey and each operator's share of it. */
    fun settleFare(
        request: JapanCrossRegionFareRequest,
        hubs: List<JapanCrossRegionHub> = Registry.hubs,
        links: List<JapanCrossRegionTransferLink> = Registry.links,
        discountRules: List<JapanCrossRegionTransferDiscountRule> = Registry.transferDiscountRules,
        throughRules: List<JapanCrossRegionThroughRunningRule> = Registry.throughRunningRules,
    ): JapanCrossRegionEvalResult<JapanCrossRegionFareSettlement> {
        val hub = hubs.firstOrNull { it.id == request.hubID }
            ?: return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.UNKNOWN_HUB)
        val legs = request.legs
        val minLegs = if (request.kind == JapanCrossRegionFareKind.JR_THROUGH_TICKET) 1 else 2
        if (legs.size !in minLegs..Constants.MAX_LEGS) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.INVALID_LEG_COUNT)
        }
        val amounts = listOf(request.baseFareJPY, request.shinkansenExpressJPY, request.conventionalExpressJPY) + legs.map { it.fareJPY }
        if (amounts.any { it < 0L }) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.NEGATIVE_AMOUNT)
        }
        if (amounts.any { it > Constants.MAX_AMOUNT_JPY }) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.AMOUNT_OUT_OF_RANGE)
        }
        if (legs.any { it.distanceM !in 1L..Constants.MAX_LEG_DISTANCE_M }) {
            return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.INVALID_DISTANCE)
        }

        // Per-leg shares, summed per operator at the end.
        val legShares = LongArray(legs.size)
        fun add(total: Long, indices: List<Int>, weight: (JapanCrossRegionFareLeg) -> Long) {
            val primary = primaryIndex(indices = indices, legs = legs) ?: return
            val primaryPos = indices.indexOf(primary).coerceAtLeast(0)
            val split = zeroLeakSplit(total = total, weights = indices.map { weight(legs[it]) }, primary = primaryPos)
            for ((position, index) in indices.withIndex()) {
                legShares[index] += split[position]
            }
        }
        val all = legs.indices.toList()
        val fullAmount: Long
        val net: Long

        when (request.kind) {
            JapanCrossRegionFareKind.JR_THROUGH_TICKET -> {
                val jr = all.filter { legs[it].role != JapanCrossRegionLegRole.OTHER_OPERATOR }
                val shinkansen = all.filter { legs[it].role == JapanCrossRegionLegRole.JR_SHINKANSEN }
                val limitedExpress = all.filter { legs[it].role == JapanCrossRegionLegRole.JR_LIMITED_EXPRESS }
                val other = all.filter { legs[it].role == JapanCrossRegionLegRole.OTHER_OPERATOR }
                if (jr.isEmpty()) {
                    return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.MISSING_JR_LEG)
                }
                if (request.baseFareJPY <= 0L) {
                    return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.MISSING_BASE_FARE)
                }
                val unit = Constants.YEN_ROUNDING_UNIT
                if (listOf(request.baseFareJPY, request.shinkansenExpressJPY, request.conventionalExpressJPY).any { it % unit != 0L }) {
                    return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.NOT_TEN_YEN_UNIT)
                }
                if (jr.any { legs[it].fareJPY != 0L }) {
                    return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.UNEXPECTED_LEG_FARE)
                }
                if (shinkansen.isEmpty() != (request.shinkansenExpressJPY == 0L) ||
                    limitedExpress.isEmpty() != (request.conventionalExpressJPY == 0L)
                ) {
                    return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.EXPRESS_CHARGE_MISMATCH)
                }

                val eligible = request.sameDayTransfer &&
                    shinkansen.isNotEmpty() &&
                    limitedExpress.isNotEmpty() &&
                    hub.shinkansenHub &&
                    links.any { it.hubID == hub.id && it.type == JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE }
                val conventional = if (eligible) {
                    roundDown10JPY(
                        request.conventionalExpressJPY *
                            (Constants.PERMILLE_DENOMINATOR - Constants.CONNECTION_DISCOUNT_PERMILLE) /
                            Constants.PERMILLE_DENOMINATOR,
                    )
                } else {
                    request.conventionalExpressJPY
                }
                val otherFares = other.sumOf { legs[it].fareJPY }
                val otherPart = maxOf(0L, otherFares - boundaryDiscount(legs = legs, rules = discountRules))

                add(request.baseFareJPY, jr) { it.distanceM }
                add(request.shinkansenExpressJPY, shinkansen) { it.distanceM }
                add(conventional, limitedExpress) { it.distanceM }
                add(otherPart, other) { it.fareJPY }
                fullAmount = request.baseFareJPY + request.shinkansenExpressJPY + request.conventionalExpressJPY + otherFares
                net = request.baseFareJPY + request.shinkansenExpressJPY + conventional + otherPart
            }

            JapanCrossRegionFareKind.IC_MULTI_OPERATOR -> {
                if (request.baseFareJPY != 0L || request.shinkansenExpressJPY != 0L || request.conventionalExpressJPY != 0L) {
                    return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.UNEXPECTED_JR_CHARGE)
                }
                fullAmount = legs.sumOf { it.fareJPY }
                net = maxOf(0L, fullAmount - boundaryDiscount(legs = legs, rules = discountRules))
                add(net, all) { it.fareJPY }
            }

            JapanCrossRegionFareKind.PHYSICAL_THROUGH_RUNNING -> {
                if (request.baseFareJPY != 0L || request.shinkansenExpressJPY != 0L || request.conventionalExpressJPY != 0L) {
                    return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.UNEXPECTED_JR_CHARGE)
                }
                var deduction = 0L
                for (index in 1 until legs.size) {
                    val rule = throughRule(legs[index - 1].lineID, legs[index].lineID, rules = throughRules)
                        ?: return JapanCrossRegionEvalResult.Failure(JapanCrossRegionTransferError.NO_THROUGH_RUNNING_RULE)
                    deduction += rule.duplicateBaseDeductionJPY
                }
                fullAmount = legs.sumOf { it.fareJPY }
                net = roundDown10JPY(maxOf(0L, fullAmount - deduction))
                add(net, all) { it.fareJPY }
            }
        }

        val shares = mutableListOf<JapanCrossRegionOperatorShare>()
        for ((index, leg) in legs.withIndex()) {
            val position = shares.indexOfFirst { it.operatorID == leg.operatorID }
            if (position >= 0) {
                shares[position] = shares[position].copy(amountJPY = shares[position].amountJPY + legShares[index])
            } else {
                shares.add(JapanCrossRegionOperatorShare(operatorID = leg.operatorID, amountJPY = legShares[index]))
            }
        }
        return JapanCrossRegionEvalResult.Success(
            JapanCrossRegionFareSettlement(
                kind = request.kind,
                netPassengerFareJPY = net,
                discountJPY = fullAmount - net,
                shares = shares,
            ),
        )
    }

    /**
     * The IC transfer discounts at every change of operator between
     * consecutive legs (0 where no rule names the pair).
     */
    fun boundaryDiscount(
        legs: List<JapanCrossRegionFareLeg>,
        rules: List<JapanCrossRegionTransferDiscountRule>,
    ): Long {
        if (legs.size <= 1) return 0L
        var total = 0L
        for (index in 1 until legs.size) {
            val a = legs[index - 1].operatorID
            val b = legs[index].operatorID
            if (a == b) continue
            total += rules.firstOrNull {
                (it.operatorA == a && it.operatorB == b) || (it.operatorA == b && it.operatorB == a)
            }?.discountJPY ?: 0L
        }
        return total
    }

    fun throughRule(
        a: String,
        b: String,
        rules: List<JapanCrossRegionThroughRunningRule>,
    ): JapanCrossRegionThroughRunningRule? = rules.firstOrNull {
        (it.lineA == a && it.lineB == b) || (it.lineA == b && it.lineB == a)
    }

    // MARK: Standard cases

    fun run(input: JapanCrossRegionCaseInput): JapanCrossRegionCaseResult = when (input) {
        is JapanCrossRegionCaseInput.Connection -> when (val eval = evaluateConnection(input.request)) {
            is JapanCrossRegionEvalResult.Success -> JapanCrossRegionCaseResult.Connection(eval.value)
            is JapanCrossRegionEvalResult.Failure -> JapanCrossRegionCaseResult.Rejected(eval.error)
        }
        is JapanCrossRegionCaseInput.Fare -> when (val eval = settleFare(input.request)) {
            is JapanCrossRegionEvalResult.Success -> JapanCrossRegionCaseResult.Fare(eval.value)
            is JapanCrossRegionEvalResult.Failure -> JapanCrossRegionCaseResult.Rejected(eval.error)
        }
    }

    /**
     * The one-line text a case's result is compared by (the audit script
     * builds the same text).
     */
    fun signature(result: JapanCrossRegionCaseResult): String = when (result) {
        is JapanCrossRegionCaseResult.Connection -> {
            val r = result.result
            "${r.outcome.rawValue}|available=${r.availableSec}|required=${r.requiredSec}|margin=${r.marginSec}" +
                "|hold=${r.holdSec}|departure=${r.departureSec}|wait=${r.passengerWaitSec}|delay=${r.netDelaySec}"
        }
        is JapanCrossRegionCaseResult.Fare -> {
            val s = result.settlement
            (listOf("fare", "net=${s.netPassengerFareJPY}", "discount=${s.discountJPY}") +
                s.shares.map { "${it.operatorID}=${it.amountJPY}" }).joinToString("|")
        }
        is JapanCrossRegionCaseResult.Rejected -> "reject|${result.error.code}"
    }

    /**
     * Every standard case whose result differs from its expected
     * signature, with what it gave instead.
     */
    fun mismatches(cases: List<JapanCrossRegionStandardCase> = Registry.cases): List<JapanCrossRegionCaseMismatch> =
        cases.mapNotNull { item ->
            val actual = signature(run(item.input))
            if (actual == item.expected) null else JapanCrossRegionCaseMismatch(item.id, item.expected, actual)
        }

    /**
     * FNV-1a (64-bit) of the sixteen signatures joined by newlines, as 16
     * hex digits; the audit script and the decision pin the same digest.
     */
    fun signatureDigest(cases: List<JapanCrossRegionStandardCase> = Registry.cases): String {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in cases.joinToString("\n") { it.expected }.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return hash.toString(16).padStart(16, '0')
    }
}
