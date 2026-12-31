package io.github.a91453.railwaygame

import java.math.BigInteger

/*
 * Decision 2119 (iOS decision 1486, MULTI-REGION-THROUGH-FARE-SETTLEMENT-SPEC):
 * prices a journey on the tables of `JapanFareSchedule` and splits its takings
 * among the legs and regions it ran through, to the yen. A 1:1 port of
 * GameCore's `MultiRegionFareSettlementEngine.swift`.
 *
 * Every split is the largest remainder (Hamilton) method on whole numbers:
 * each part takes the whole yen of its exact share, and the yen left over go
 * one each to the parts with the largest remainders, the earlier part first on
 * a tie. The parts therefore always add up to the whole, nothing depends on
 * the order of anything but the parts', and no fraction is ever kept.
 */

/** The yen and the game's [Money]. */
internal object JapanFareYen {
    /**
     * [Money] for [yen], at decision 1079's fixed rate (1 New Taiwan dollar to
     * 4.8 yen: 125 ⁄ 6 of [Money]'s cent to the yen), the half cent rounded
     * up; `null` for a negative amount or one that would pass a `Long`.
     */
    fun money(yen: Long): Money? {
        if (yen < 0L) return null
        val scaled = multiplyOrNull(yen, 125L) ?: return null
        val quotient = scaled / 6L
        return Money(if (scaled % 6L * 2L >= 6L) quotient + 1L else quotient)
    }
}

/** Prices journeys and splits their takings (iOS decision 1486). */
internal data class MultiRegionFareSettlementEngine(
    val schedule: JapanFareSchedule = JapanFareSchedule.STANDARD,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj("schedule" to schedule.toJson())

    // region Fares

    /**
     * The ticket for [distanceTenthsKm] in [cabin], on a Nozomi or Mizuho when
     * [isNozomiClass].
     *
     * The fare by distance is the sum of each step's rate over the part of the
     * distance in it, rounded up to the yen and then up to ten yen, and never
     * below the table's minimum; the charges come from their steps. A longer
     * trip never costs less.
     */
    fun calculateFare(distanceTenthsKm: Long, cabin: FareCabinClass, isNozomiClass: Boolean): FareSettlementOutcome<FareBreakdown> {
        if (distanceTenthsKm <= 0L) return failure(FareSettlementError.InvalidDistance)
        if (distanceTenthsKm > MAXIMUM_DISTANCE_TENTHS_KM) return failure(FareSettlementError.DistanceTooLong)
        if (isNozomiClass && !cabin.isShinkansen) return failure(FareSettlementError.NozomiClassRequiresShinkansen)
        if (schedule.validateBrackets().isNotEmpty()) return failure(FareSettlementError.InvalidFareTables)

        val base = if (cabin.isShinkansen) {
            distanceFare(distanceTenthsKm, schedule.shinkansenBase, schedule.shinkansenMinimumYen)
        } else {
            distanceFare(distanceTenthsKm, schedule.conventionalBase, schedule.conventionalMinimumYen)
        } ?: return failure(FareSettlementError.ArithmeticOverflow)

        val express = when (cabin) {
            FareCabinClass.LOCAL -> 0L
            FareCabinClass.LIMITED_EXPRESS -> step(distanceTenthsKm, schedule.limitedExpress)
            FareCabinClass.SHINKANSEN_NON_RESERVED, FareCabinClass.SHINKANSEN_GREEN ->
                step(distanceTenthsKm, schedule.shinkansenNonReserved)
            FareCabinClass.SHINKANSEN_RESERVED ->
                addOrNull(step(distanceTenthsKm, schedule.shinkansenNonReserved), schedule.reservedSeatYen)
                    ?: return failure(FareSettlementError.ArithmeticOverflow)
        }
        val green = if (cabin == FareCabinClass.SHINKANSEN_GREEN) step(distanceTenthsKm, schedule.green) else 0L
        val nozomi = if (isNozomiClass && cabin.paysNozomiSupplement) step(distanceTenthsKm, schedule.nozomiSupplement) else 0L
        val total = sum(listOf(base, express, green, nozomi)) ?: return failure(FareSettlementError.ArithmeticOverflow)
        return FareSettlementOutcome.Success(
            FareBreakdown(
                distanceTenthsKm = distanceTenthsKm,
                cabin = cabin,
                isNozomiClass = isNozomiClass,
                baseFareYen = base,
                expressYen = express,
                greenYen = green,
                nozomiSupplementYen = nozomi,
                totalYen = total,
            ),
        )
    }

    // endregion

    // region Through journeys

    /**
     * The ticket for a journey of [legs] (1 to [MAXIMUM_LEGS]), priced over
     * their whole distance, and each leg's share of it by distance: the fare
     * and the charges are split apart, each by the largest remainder method,
     * so every leg's share and the three kinds' sums add up to the ticket to
     * the yen.
     *
     * A leg in a region not open to the player is a partner's takings
     * ([LegRevenueKind.EXTERNAL_PARTNER_REVENUE]) whoever runs it; one in an
     * open region is the player's when the player runs it, and its operator's
     * otherwise. Refused when a leg is out of shape, a region is outside
     * Japan, two legs one after the other are in regions no portal joins, or
     * the player runs a leg in a region not open to them.
     */
    fun settleThroughJourney(
        legs: List<ThroughJourneyLeg>,
        cabin: FareCabinClass,
        isNozomiClass: Boolean,
    ): FareSettlementOutcome<ThroughFareSettlementResult> {
        if (legs.isEmpty()) return failure(FareSettlementError.NoLegs)
        if (legs.size > MAXIMUM_LEGS) return failure(FareSettlementError.TooManyLegs)
        var totalDistance = 0L
        for ((index, leg) in legs.withIndex()) {
            if (leg.distanceTenthsKm <= 0L) return failure(FareSettlementError.InvalidLegDistance(index))
            if (leg.operatorCode.isEmpty()) return failure(FareSettlementError.EmptyOperatorCode(index))
            if (!leg.region.isJapanRegion) return failure(FareSettlementError.RegionOutsideJapan(index))
            if (!leg.isUnlockedRegion && leg.isPlayerOperated) return failure(FareSettlementError.PlayerOperatedInLockedRegion(index))
            if (index > 0) {
                val previous = legs[index - 1].region
                if (previous != leg.region && leg.region !in BorderPortalCatalog.neighbours(previous)) {
                    return failure(FareSettlementError.RegionsNotAdjacent(index))
                }
            }
            if (leg.distanceTenthsKm > MAXIMUM_DISTANCE_TENTHS_KM - totalDistance) return failure(FareSettlementError.DistanceTooLong)
            totalDistance += leg.distanceTenthsKm
        }

        val fare = when (val priced = calculateFare(totalDistance, cabin, isNozomiClass)) {
            is FareSettlementOutcome.Success -> priced.value
            is FareSettlementOutcome.Failure -> return priced
        }
        val weights = legs.map { it.distanceTenthsKm }
        val baseShares = largestRemainderSplit(fare.baseFareYen, weights) ?: return failure(FareSettlementError.ArithmeticOverflow)
        val surchargeShares = largestRemainderSplit(fare.surchargeYen, weights) ?: return failure(FareSettlementError.ArithmeticOverflow)

        var player = 0L
        var partner = 0L
        var external = 0L
        val allocations = legs.mapIndexed { index, leg ->
            val share = baseShares[index] + surchargeShares[index]
            val kind = when {
                !leg.isUnlockedRegion -> LegRevenueKind.EXTERNAL_PARTNER_REVENUE
                leg.isPlayerOperated -> LegRevenueKind.PLAYER_REVENUE
                else -> LegRevenueKind.PARTNER_OPERATOR_REVENUE
            }
            when (kind) {
                LegRevenueKind.EXTERNAL_PARTNER_REVENUE -> external += share
                LegRevenueKind.PLAYER_REVENUE -> player += share
                LegRevenueKind.PARTNER_OPERATOR_REVENUE -> partner += share
            }
            LegRevenueAllocation(
                legIndex = index,
                region = leg.region,
                operatorCode = leg.operatorCode,
                distanceTenthsKm = leg.distanceTenthsKm,
                baseFareYen = baseShares[index],
                surchargeYen = surchargeShares[index],
                totalYen = share,
                kind = kind,
            )
        }
        return FareSettlementOutcome.Success(
            ThroughFareSettlementResult(
                fare = fare,
                allocations = allocations,
                corridorID = RailOperatorCorridor.catalog.firstOrNull { it.admits(legs) }?.id,
                playerRevenueYen = player,
                partnerOperatorRevenueYen = partner,
                externalPartnerRevenueYen = external,
            ),
        )
    }

    // endregion

    // region Passes

    /**
     * [passPrice] yen split among the regions of [rides] by the distance
     * ridden in each, by the largest remainder method (ties to the region
     * earlier in [RegionID]), in that order; all of it to [issuingRegion] when
     * nothing was ridden. The shares add up to the price to the yen.
     */
    fun settleRailPass(
        passPrice: Long,
        issuingRegion: RegionID,
        rides: List<RailPassRide>,
    ): FareSettlementOutcome<RailPassAllocationResult> {
        if (passPrice !in 0L..MAXIMUM_PASS_PRICE_YEN) return failure(FareSettlementError.InvalidPassPrice)
        if (!issuingRegion.isJapanRegion) return failure(FareSettlementError.IssuingRegionOutsideJapan)
        val ridden = mutableMapOf<RegionID, Long>()
        for ((index, ride) in rides.withIndex()) {
            if (ride.distanceTenthsKm <= 0L) return failure(FareSettlementError.InvalidRideDistance(index))
            if (!ride.region.isJapanRegion) return failure(FareSettlementError.RideRegionOutsideJapan(index))
            ridden[ride.region] = addOrNull(ridden[ride.region] ?: 0L, ride.distanceTenthsKm)
                ?: return failure(FareSettlementError.ArithmeticOverflow)
        }
        if (ridden.isEmpty()) {
            return FareSettlementOutcome.Success(
                RailPassAllocationResult(passPrice, issuingRegion, listOf(RegionPassShare(issuingRegion, distanceTenthsKm = 0L, yen = passPrice))),
            )
        }
        val regions = RegionID.entries.filter { it in ridden }
        val distances = regions.map { ridden.getValue(it) }
        val yen = largestRemainderSplit(passPrice, distances) ?: return failure(FareSettlementError.ArithmeticOverflow)
        return FareSettlementOutcome.Success(
            RailPassAllocationResult(
                passPrice,
                issuingRegion,
                regions.indices.map { RegionPassShare(regions[it], distances[it], yen[it]) },
            ),
        )
    }

    /** [settleRailPass] for [product], refusing a ride in a region it is not good in. */
    fun settleRailPass(product: RailPassProduct, rides: List<RailPassRide>): FareSettlementOutcome<RailPassAllocationResult> {
        val outside = rides.indexOfFirst { it.region !in product.coveredRegions }
        if (outside >= 0) return failure(FareSettlementError.RideOutsidePassArea(outside))
        return settleRailPass(product.priceYen, product.issuingRegion, rides)
    }

    // endregion

    /**
     * What is wrong with the schedule's tables, empty when nothing is: each
     * distance table starts at 0, its starts rise strictly, and its rates are
     * zero or more and never rise further out (cheaper the further); each
     * charge table's ends rise strictly with only the last open, and its
     * amounts are zero or more and never fall further out; the minimums and
     * the reserved seat are zero or more.
     */
    fun validateBrackets(): List<FareTableIssue> = schedule.validateBrackets()

    companion object {
        /** The longest journey priced, in tenths of a kilometre: 5,000 km. */
        const val MAXIMUM_DISTANCE_TENTHS_KM = 50_000L

        /** The most legs a through journey has. */
        const val MAXIMUM_LEGS = 8

        /** The dearest pass split. */
        const val MAXIMUM_PASS_PRICE_YEN = 10_000_000L

        fun fromJson(json: JsonValue): MultiRegionFareSettlementEngine =
            MultiRegionFareSettlementEngine(JapanFareSchedule.fromJson(MultiRegionJsonObject(json).value("schedule")))

        /**
         * [total] split into parts in proportion to [weights] by the largest
         * remainder (Hamilton) method: each part is the whole part of its
         * exact share, and the units left over go one each to the parts with
         * the largest remainders, the earlier on a tie. The parts add up to
         * [total] exactly. `null` when [total] or a weight is below zero, the
         * weights add up to zero, or their sum would pass a `Long`.
         */
        fun largestRemainderSplit(total: Long, weights: List<Long>): List<Long>? {
            if (total < 0L || weights.isEmpty() || weights.any { it < 0L }) return null
            val weightSum = sum(weights) ?: return null
            if (weightSum <= 0L) return null
            // total × weight can pass a Long; the quotient is at most total, as weight is at most weightSum.
            val whole = BigInteger.valueOf(total)
            val divisor = BigInteger.valueOf(weightSum)
            val divided = weights.map { whole.multiply(BigInteger.valueOf(it)).divideAndRemainder(divisor) }
            val parts = divided.map { it[0].longValueExact() }.toMutableList()
            val remainders = divided.map { it[1].longValueExact() }
            val leftOver = (total - parts.sum()).toInt()
            val order = weights.indices.sortedWith(compareByDescending<Int> { remainders[it] }.thenBy { it })
            for (index in order.take(leftOver)) parts[index] += 1L
            return parts.toList()
        }

        /** The fare for [distance] on [brackets], `null` on overflow. */
        fun distanceFare(distance: Long, brackets: List<DistanceFareBracket>, minimum: Long): Long? {
            var milliYen = 0L
            for ((index, bracket) in brackets.withIndex()) {
                val end = if (index + 1 < brackets.size) minOf(distance, brackets[index + 1].fromTenthsKm) else distance
                if (end <= bracket.fromTenthsKm) break
                val part = multiplyOrNull(end - bracket.fromTenthsKm, bracket.milliYenPerTenthKm) ?: return null
                milliYen = addOrNull(milliYen, part) ?: return null
            }
            val yen = milliYen / 1_000L + if (milliYen % 1_000L == 0L) 0L else 1L
            val tens = multiplyOrNull(yen / 10L + if (yen % 10L == 0L) 0L else 1L, 10L) ?: return null
            return maxOf(tens, minimum)
        }

        /** The amount of the step that takes [distance]; 0 for an empty table. */
        fun step(distance: Long, steps: List<ExpressSurchargeStep>): Long =
            steps.firstOrNull { it.upToTenthsKm == null || distance <= it.upToTenthsKm }?.yen ?: 0L

        /** [amounts] added up, `null` on overflow. */
        fun sum(amounts: List<Long>): Long? {
            var total = 0L
            for (amount in amounts) total = addOrNull(total, amount) ?: return null
            return total
        }

        private fun failure(error: FareSettlementError): FareSettlementOutcome.Failure = FareSettlementOutcome.Failure(error)
    }
}

/** What is wrong with its tables, empty when nothing is ([MultiRegionFareSettlementEngine.validateBrackets]). */
internal fun JapanFareSchedule.validateBrackets(): List<FareTableIssue> = buildList {
    addAll(distanceIssues("conventionalBase", conventionalBase))
    addAll(distanceIssues("shinkansenBase", shinkansenBase))
    addAll(chargeIssues("limitedExpress", limitedExpress))
    addAll(chargeIssues("shinkansenNonReserved", shinkansenNonReserved))
    addAll(chargeIssues("green", green))
    addAll(chargeIssues("nozomiSupplement", nozomiSupplement))
    if (conventionalMinimumYen < 0L) add(FareTableIssue("conventionalMinimumYen", 0, FareTableIssue.Problem.NEGATIVE_AMOUNT))
    if (shinkansenMinimumYen < 0L) add(FareTableIssue("shinkansenMinimumYen", 0, FareTableIssue.Problem.NEGATIVE_AMOUNT))
    if (reservedSeatYen < 0L) add(FareTableIssue("reservedSeatYen", 0, FareTableIssue.Problem.NEGATIVE_AMOUNT))
}

private fun distanceIssues(table: String, brackets: List<DistanceFareBracket>): List<FareTableIssue> {
    if (brackets.isEmpty()) return listOf(FareTableIssue(table, 0, FareTableIssue.Problem.EMPTY_TABLE))
    return buildList {
        if (brackets.first().fromTenthsKm != 0L) add(FareTableIssue(table, 0, FareTableIssue.Problem.FIRST_BRACKET_NOT_AT_ZERO))
        brackets.forEachIndexed { index, bracket ->
            if (bracket.milliYenPerTenthKm < 0L) add(FareTableIssue(table, index, FareTableIssue.Problem.NEGATIVE_RATE))
            if (index == 0) return@forEachIndexed
            val previous = brackets[index - 1]
            if (bracket.fromTenthsKm <= previous.fromTenthsKm) {
                add(FareTableIssue(table, index, FareTableIssue.Problem.BOUNDS_NOT_INCREASING))
            }
            if (bracket.milliYenPerTenthKm > previous.milliYenPerTenthKm) {
                add(FareTableIssue(table, index, FareTableIssue.Problem.RATE_INCREASES_WITH_DISTANCE))
            }
        }
    }
}

private fun chargeIssues(table: String, steps: List<ExpressSurchargeStep>): List<FareTableIssue> {
    if (steps.isEmpty()) return listOf(FareTableIssue(table, 0, FareTableIssue.Problem.EMPTY_TABLE))
    return buildList {
        if (steps.last().upToTenthsKm != null) add(FareTableIssue(table, steps.lastIndex, FareTableIssue.Problem.MISSING_OPEN_END))
        steps.forEachIndexed { index, step ->
            val end = step.upToTenthsKm
            if (step.yen < 0L) add(FareTableIssue(table, index, FareTableIssue.Problem.NEGATIVE_AMOUNT))
            if (end == null && index < steps.lastIndex) add(FareTableIssue(table, index, FareTableIssue.Problem.OPEN_END_NOT_LAST))
            if (index == 0) {
                if (end != null && end <= 0L) add(FareTableIssue(table, index, FareTableIssue.Problem.BOUNDS_NOT_INCREASING))
                return@forEachIndexed
            }
            val previous = steps[index - 1]
            if (end != null && previous.upToTenthsKm != null && end <= previous.upToTenthsKm) {
                add(FareTableIssue(table, index, FareTableIssue.Problem.BOUNDS_NOT_INCREASING))
            }
            if (step.yen < previous.yen) add(FareTableIssue(table, index, FareTableIssue.Problem.CHARGE_DECREASES_WITH_DISTANCE))
        }
    }
}

/** `a + b`, `null` when it would pass a `Long`. */
private fun addOrNull(a: Long, b: Long): Long? {
    val sum = a + b
    return if (((a xor sum) and (b xor sum)) < 0L) null else sum
}

/** `a × b`, `null` when it would pass a `Long`. */
private fun multiplyOrNull(a: Long, b: Long): Long? =
    if (Math.multiplyHigh(a, b) == (a * b) shr 63) a * b else null
