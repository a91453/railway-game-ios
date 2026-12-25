package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.TimetableAnomalyRerouteConstants as C

/**
 * Decision 2097 (Android 1:1 port of iOS decision 1521,
 * `Sources/GamePresentation/TimetableAnomalyRerouteEngine.swift`): the pure,
 * deterministic engine over `TimetableAnomalyRerouteSpec.kt`. Delegates anomaly
 * detection, severity, refund tiers, compensation, and anomaly/refund line
 * formatting to the existing [TimetableAnomalyEngine] in
 * `TrainDiagramAnomalyAdvisor.kt` and adds the detour ranking engine and full
 * pinned-case formatter/self-check.
 */

/** Why the engine refused an input. */
sealed class TimetableAnomalyRerouteError(message: String) : Exception(message) {
    /** A numeric field outside `0 ... maximumInputValue`. */
    data class OutOfRange(val field: String) : TimetableAnomalyRerouteError("outOfRange $field")

    /** The original trip or fare is 0 (it divides). */
    data class NonPositiveOriginal(val field: String) : TimetableAnomalyRerouteError("nonPositiveOriginal $field")

    /** A route id empty or not lower-case ASCII letters, digits and hyphens. */
    data class InvalidRouteId(val routeId: String) : TimetableAnomalyRerouteError("invalidRouteID $routeId")

    /** Two candidates share a route id. */
    data class DuplicateRouteId(val routeId: String) : TimetableAnomalyRerouteError("duplicateRouteID $routeId")

    /** A service category used outside its regions. */
    data class RegionCategoryMismatch(
        val region: TimetableDelayRegion,
        val category: TimetableDelayServiceCategory,
    ) : TimetableAnomalyRerouteError("regionCategoryMismatch ${region.raw} ${category.raw}")

    /** No reputation rule for a category. */
    data class MissingReputationRule(val category: TimetableDelayServiceCategory) :
        TimetableAnomalyRerouteError("missingReputationRule ${category.raw}")

    /** Two refund tiers of one category overlap at this minute. */
    data class OverlappingTiers(val category: TimetableDelayServiceCategory, val minute: Long) :
        TimetableAnomalyRerouteError("overlappingTiers ${category.raw} $minute")
}

object TimetableAnomalyRerouteEngine {
    // 1. Anomaly detection and severity (reusing TimetableAnomalyEngine)

    fun detect(observation: TimetableAnomalyObservation): TimetableAnomalyEngine.DetectedAnomaly? =
        try {
            TimetableAnomalyEngine.detect(observation)
        } catch (error: TimetableAnomalyError) {
            throw mapError(error)
        }

    fun severity(anomalies: List<TimetableAnomalyEngine.DetectedAnomaly>): TimetableAnomalySeverity =
        TimetableAnomalyEngine.severity(anomalies)

    fun classify(observations: List<TimetableAnomalyObservation>): TimetableAnomalyEngine.AnomalyReport =
        try {
            TimetableAnomalyEngine.classify(observations)
        } catch (error: TimetableAnomalyError) {
            throw mapError(error)
        }

    // 2. Detour ranking

    enum class UnviableReason(val rawValue: String) {
        TRANSFERS("transfers"),
        DURATION("duration"),
    }

    data class RankedDetour(
        val routeId: String,
        val generalizedMinutes: Long,
        val transferCount: Long,
    )

    data class UnviableDetour(
        val routeId: String,
        val reason: UnviableReason,
    )

    sealed class RerouteDecision {
        /** Neither interrupted nor late enough to look for detours. */
        data object NotTriggered : RerouteDecision()

        /** The best viable detour. */
        data class Recommend(val routeId: String) : RerouteDecision()

        /** No viable detour: wait for the original route. */
        data object HoldAndWaitOriginal : RerouteDecision()
    }

    data class RerouteResult(
        val decision: RerouteDecision,
        /** Viable detours, best first. */
        val ranked: List<RankedDetour>,
        /** Unviable detours, in the candidates' order. */
        val unviable: List<UnviableDetour>,
    )

    /** Whether a request asks for detours at all. */
    fun isTriggered(request: TimetableRerouteRequest): Boolean =
        request.isInterrupted || request.delaySec >= C.REROUTE_TRIGGER_DELAY_SEC

    /**
     * The extra fare in minutes: `fareExcessPenaltyMinPerFullFare` for an
     * extra fare as large as the original one, pro rata, rounded down.
     */
    fun extraFarePenaltyMin(extraFareMinor: Long, originalFareMinor: Long): Long =
        extraFareMinor * C.FARE_EXCESS_PENALTY_MIN_PER_FULL_FARE / originalFareMinor

    fun generalizedMinutes(candidate: TimetableDetourCandidate, originalFareMinor: Long): Long {
        val penalty = extraFarePenaltyMin(candidate.extraFareMinor, originalFareMinor)
        return candidate.inVehicleMin +
            candidate.waitMin * C.WAIT_MINUTE_WEIGHT +
            candidate.transferCount * C.TRANSFER_PENALTY_MIN +
            penalty
    }

    /**
     * Why a candidate is unviable, or `null` when it is viable. Too many
     * transfers is checked first.
     */
    fun unviableReason(candidate: TimetableDetourCandidate, originalTripMin: Long): UnviableReason? {
        if (candidate.transferCount > C.MAX_TRANSFERS) return UnviableReason.TRANSFERS
        val total = candidate.inVehicleMin + candidate.waitMin
        if (total * C.PERMILLE_DENOMINATOR > originalTripMin * C.MAX_DURATION_PERMILLE) {
            return UnviableReason.DURATION
        }
        return null
    }

    /**
     * The deterministic order: fewer generalized minutes, then fewer
     * transfers, then the route id's byte order.
     */
    fun ranksBefore(lhs: RankedDetour, rhs: RankedDetour): Boolean {
        if (lhs.generalizedMinutes != rhs.generalizedMinutes) {
            return lhs.generalizedMinutes < rhs.generalizedMinutes
        }
        if (lhs.transferCount != rhs.transferCount) {
            return lhs.transferCount < rhs.transferCount
        }
        return lhs.routeId < rhs.routeId
    }

    fun rank(request: TimetableRerouteRequest): RerouteResult {
        validate(request)
        if (!isTriggered(request)) {
            return RerouteResult(
                decision = RerouteDecision.NotTriggered,
                ranked = emptyList(),
                unviable = emptyList(),
            )
        }
        val ranked = mutableListOf<RankedDetour>()
        val unviable = mutableListOf<UnviableDetour>()
        for (candidate in request.candidates) {
            val reason = unviableReason(candidate, request.originalTripMin)
            if (reason != null) {
                unviable.add(UnviableDetour(candidate.routeId, reason))
            } else {
                ranked.add(
                    RankedDetour(
                        routeId = candidate.routeId,
                        generalizedMinutes = generalizedMinutes(candidate, request.originalFareMinor),
                        transferCount = candidate.transferCount,
                    ),
                )
            }
        }
        ranked.sortWith { lhs, rhs ->
            when {
                ranksBefore(lhs, rhs) -> -1
                ranksBefore(rhs, lhs) -> 1
                else -> 0
            }
        }
        val decision = ranked.firstOrNull()?.let { RerouteDecision.Recommend(it.routeId) }
            ?: RerouteDecision.HoldAndWaitOriginal
        return RerouteResult(decision, ranked, unviable)
    }

    // 3. Refund and reputation (reusing TimetableAnomalyEngine)

    fun refundTier(
        category: TimetableDelayServiceCategory,
        delayMin: Long,
        tiers: List<TimetableRefundTier> = TimetableAnomalyRerouteRegistry.refundTiers,
    ): TimetableRefundTier? = try {
        TimetableAnomalyEngine.refundTier(category, delayMin, tiers)
    } catch (error: TimetableAnomalyError) {
        throw mapError(error)
    }

    fun compensate(incident: TimetableDelayIncident): TimetableAnomalyEngine.CompensationResult =
        try {
            TimetableAnomalyEngine.compensate(incident)
        } catch (error: TimetableAnomalyError) {
            throw mapError(error)
        }

    // 4. Pinned cases

    fun format(verificationCase: TimetableAnomalyVerificationCase): String {
        val id = verificationCase.id
        return when (val input = verificationCase.input) {
            is TimetableAnomalyCaseInput.Anomaly -> try {
                TimetableAnomalyEngine.formatAnomalies(id, input.observations)
            } catch (error: TimetableAnomalyError) {
                throw mapError(error)
            }
            is TimetableAnomalyCaseInput.Reroute -> {
                val request = input.request
                val result = rank(request)
                var text = "$id reroute delay=${request.delaySec}s interrupted=${if (request.isInterrupted) "yes" else "no"}"
                text += when (val decision = result.decision) {
                    RerouteDecision.NotTriggered -> " decision=notTriggered"
                    RerouteDecision.HoldAndWaitOriginal -> " decision=holdAndWaitOriginal"
                    is RerouteDecision.Recommend -> {
                        val best = result.ranked[0]
                        " decision=recommend route=${decision.routeId} gen=${best.generalizedMinutes}min transfers=${best.transferCount}"
                    }
                }
                val ranked = result.ranked.joinToString(", ") { "${it.routeId}:${it.generalizedMinutes}" }
                val unviable = result.unviable.joinToString(", ") { "${it.routeId}:${it.reason.rawValue}" }
                "$text ranked=[$ranked] unviable=[$unviable]"
            }
            is TimetableAnomalyCaseInput.Refund -> try {
                TimetableAnomalyEngine.formatRefund(id, input.incident)
            } catch (error: TimetableAnomalyError) {
                throw mapError(error)
            }
        }
    }

    /**
     * Every pinned case whose computed line differs from its expected one
     * (or that throws), as `id: computed != expected`. Empty when all agree.
     */
    fun selfCheck(
        cases: List<TimetableAnomalyVerificationCase> = TimetableAnomalyRerouteRegistry.cases,
    ): List<String> = cases.mapNotNull { verificationCase ->
        try {
            val line = format(verificationCase)
            if (line == verificationCase.expected) null else "${verificationCase.id}: $line != ${verificationCase.expected}"
        } catch (error: Throwable) {
            "${verificationCase.id}: $error"
        }
    }

    // Validation

    private fun checkRange(value: Long, field: String) {
        if (value < 0L || value > C.MAXIMUM_INPUT_VALUE) {
            throw TimetableAnomalyRerouteError.OutOfRange(field)
        }
    }

    private fun isValidRouteId(routeId: String): Boolean =
        routeId.isNotEmpty() && routeId.all { it in 'a'..'z' || it in '0'..'9' || it == '-' }

    private fun validate(request: TimetableRerouteRequest) {
        checkRange(request.originalTripMin, "originalTripMin")
        checkRange(request.originalFareMinor, "originalFareMinor")
        checkRange(request.delaySec, "delaySec")
        if (request.originalTripMin <= 0L) {
            throw TimetableAnomalyRerouteError.NonPositiveOriginal("originalTripMin")
        }
        if (request.originalFareMinor <= 0L) {
            throw TimetableAnomalyRerouteError.NonPositiveOriginal("originalFareMinor")
        }
        val seen = HashSet<String>()
        for (candidate in request.candidates) {
            if (!isValidRouteId(candidate.routeId)) {
                throw TimetableAnomalyRerouteError.InvalidRouteId(candidate.routeId)
            }
            if (!seen.add(candidate.routeId)) {
                throw TimetableAnomalyRerouteError.DuplicateRouteId(candidate.routeId)
            }
            checkRange(candidate.inVehicleMin, "inVehicleMin")
            checkRange(candidate.waitMin, "waitMin")
            checkRange(candidate.transferCount, "transferCount")
            checkRange(candidate.extraFareMinor, "extraFareMinor")
        }
    }

    private fun mapError(error: TimetableAnomalyError): TimetableAnomalyRerouteError = when (error) {
        is TimetableAnomalyError.OutOfRange ->
            TimetableAnomalyRerouteError.OutOfRange(error.field)
        is TimetableAnomalyError.RegionCategoryMismatch ->
            TimetableAnomalyRerouteError.RegionCategoryMismatch(error.region, error.category)
        is TimetableAnomalyError.MissingReputationRule ->
            TimetableAnomalyRerouteError.MissingReputationRule(error.category)
        is TimetableAnomalyError.OverlappingTiers ->
            TimetableAnomalyRerouteError.OverlappingTiers(error.category, error.minute)
    }
}
