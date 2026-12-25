package io.github.a91453.railwaygame

import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DPassengerWindowSeatEngine as SeatEngine
import io.github.a91453.railwaygame.Map3DScenicWindowCatalogRegistry as Spec

/*
 * Decision 2085: the Android mirror of iOS's pure-presentation Japanese famous
 * train scenic window-side recommendation engine
 * (Sources/GamePresentation/Map3DScenicWindowCatalogEngine.swift).
 *
 * Operates exclusively on 64-bit integers (`Long` / `ULong`) and deterministic
 * enums, with zero floating-point values, zero mutable state, and 1:1 bit-exact
 * parity with Swift.
 */

/** Deterministic scenic window-side recommendation resolved for one car query. */
internal data class Map3DScenicWindowRecommendation(
    val matchStatus: Map3DScenicRecommendationMatchStatus,
    val trainKey: String,
    val region: Map3DScenicTrainRegion?,
    val routeGroup: Map3DScenicRouteGroup?,
    val realCarCount: Long,
    val clampedCarIndex: Long,
    val wasCarIndexClamped: Boolean,
    val scenicSidePattern: Map3DScenicSidePattern?,
    val recommendedWindowSide: Map3DWindowSide,
    val physicalCarSide: Map3DWindowSide,
    val isBothSidesPanoramic: Boolean,
    val junctionReversalApplied: Boolean,
    val junctionKey: String?,
    val scenicFocus: Map3DScenicFocus?,
    val suggestedSeatColumn: String,
    val isRecommendedCar: Boolean,
    val nearestRecommendedCarIndex: Long,
    val recommendedCarIndices: List<Long>,
    val recommendedSeatBand: Map3DScenicSeatBand?,
    val scenicPriorityScore: Long,
    val labelKey: String,
    val focusLabelKey: String,
    val sideLabelKey: String,
    val seatBandLabelKey: String,
)

/** Decision 2085's pure scenic window catalog query and recommendation engine. */
internal object Map3DScenicWindowCatalogEngine {
    private val entriesByKey: Map<String, Map3DScenicTrainEntry> = Spec.ENTRIES.associateBy { it.trainKey }

    // Catalog lookup helpers

    fun lookup(trainKey: String): Map3DScenicTrainEntry? = entriesByKey[trainKey]

    fun entries(region: Map3DScenicTrainRegion): List<Map3DScenicTrainEntry> =
        Spec.ENTRIES.filter { it.region == region }

    fun entries(focus: Map3DScenicFocus): List<Map3DScenicTrainEntry> =
        Spec.ENTRIES.filter { it.scenicFocus == focus }

    fun entries(routeGroup: Map3DScenicRouteGroup): List<Map3DScenicTrainEntry> =
        Spec.ENTRIES.filter { it.routeGroup == routeGroup }

    // Core pure-integer recommendation rule

    /** Returns the index in [recommendedCars] closest to [carIndex], breaking ties toward lower index. */
    fun nearestRecommendedCar(carIndex: Long, recommendedCars: List<Long>): Long {
        if (recommendedCars.isEmpty()) return max(0L, carIndex)
        var bestCar = recommendedCars[0]
        val firstDiff = bestCar - carIndex
        var bestDist = if (firstDiff < 0L) -firstDiff else firstDiff
        for (i in 1 until recommendedCars.size) {
            val candidate = recommendedCars[i]
            val diff = candidate - carIndex
            val dist = if (diff < 0L) -diff else diff
            if (dist < bestDist || (dist == bestDist && candidate < bestCar)) {
                bestDist = dist
                bestCar = candidate
            }
        }
        return bestCar
    }

    /**
     * Resolves the optimal travel-relative window side, physical car wall, Decision 2064 column label,
     * nearest scenic car, priority score, and trilingual label keys.
     */
    fun recommend(query: Map3DScenicWindowQuery): Map3DScenicWindowRecommendation {
        val entry = lookup(query.trainKey)
        if (entry == null) {
            val fallbackSide = if (query.travelDirection == Map3DScenicTravelDirection.OUTBOUND) {
                Map3DWindowSide.LEFT
            } else {
                Map3DWindowSide.RIGHT
            }
            return Map3DScenicWindowRecommendation(
                matchStatus = Map3DScenicRecommendationMatchStatus.UNKNOWN_TRAIN_FALLBACK,
                trainKey = query.trainKey,
                region = null,
                routeGroup = null,
                realCarCount = 1L,
                clampedCarIndex = 0L,
                wasCarIndexClamped = query.carIndex != 0L,
                scenicSidePattern = null,
                recommendedWindowSide = fallbackSide,
                physicalCarSide = Map3DWindowSide.LEFT,
                isBothSidesPanoramic = false,
                junctionReversalApplied = false,
                junctionKey = null,
                scenicFocus = null,
                suggestedSeatColumn = "A",
                isRecommendedCar = false,
                nearestRecommendedCarIndex = 0L,
                recommendedCarIndices = emptyList(),
                recommendedSeatBand = null,
                scenicPriorityScore = 0L,
                labelKey = Spec.FALLBACK_LABEL_KEY,
                focusLabelKey = Spec.FOCUS_NONE_LABEL_KEY,
                sideLabelKey = Spec.sideLabelKey(fallbackSide, isBothPanoramic = false, junctionReversalApplied = false),
                seatBandLabelKey = Spec.SEAT_BAND_DEFAULT_LABEL_KEY,
            )
        }

        val clampedCar = min(max(query.carIndex, 0L), entry.realCarCount - 1L)
        val wasClamped = clampedCar != query.carIndex
        val junctionReversalApplied =
            entry.scenicSidePattern == Map3DScenicSidePattern.REVERSES_AT_JUNCTION && query.isReversedAfterJunction
        val baseTravelSide = if (query.travelDirection == Map3DScenicTravelDirection.OUTBOUND) {
            entry.outboundScenicSide
        } else {
            entry.inboundScenicSide
        }
        val recommendedSide = if (junctionReversalApplied) baseTravelSide.opposite else baseTravelSide
        val isCarBodyReversed = if (entry.scenicSidePattern == Map3DScenicSidePattern.REVERSES_AT_JUNCTION) {
            query.isReversedAfterJunction
        } else {
            query.travelDirection == Map3DScenicTravelDirection.INBOUND
        }
        val physicalSide = if (isCarBodyReversed) recommendedSide.opposite else recommendedSide
        val isPanoramic = entry.scenicSidePattern == Map3DScenicSidePattern.BOTH_PANORAMIC

        val rowFormat = SeatEngine.rowFormat(entry.seatLayout, entry.carWidthMm)
        val columns = SeatEngine.columnLabels(rowFormat)
        val seatColumn = if (physicalSide == Map3DWindowSide.LEFT) columns.first else columns.second

        val isRecCar = entry.recommendedCarIndices.contains(clampedCar)
        val nearestRecCar = nearestRecommendedCar(clampedCar, entry.recommendedCarIndices)
        val status = if (isRecCar) {
            Map3DScenicRecommendationMatchStatus.MATCHED_RECOMMENDED_CAR
        } else {
            Map3DScenicRecommendationMatchStatus.MATCHED_STANDARD_CAR
        }

        val sideScore = if (isPanoramic) {
            Spec.PANORAMIC_SIDE_BONUS_SCORE + Spec.PRIMARY_PANORAMIC_TIE_BONUS_SCORE
        } else {
            Spec.SCENIC_SIDE_MATCH_BONUS_SCORE
        }
        val focusScore = Spec.focusBonusScore(entry.scenicFocus)
        val carScore = if (isRecCar) Spec.RECOMMENDED_CAR_BONUS_SCORE else 0L
        val totalScore = sideScore + focusScore + carScore

        return Map3DScenicWindowRecommendation(
            matchStatus = status,
            trainKey = entry.trainKey,
            region = entry.region,
            routeGroup = entry.routeGroup,
            realCarCount = entry.realCarCount,
            clampedCarIndex = clampedCar,
            wasCarIndexClamped = wasClamped,
            scenicSidePattern = entry.scenicSidePattern,
            recommendedWindowSide = recommendedSide,
            physicalCarSide = physicalSide,
            isBothSidesPanoramic = isPanoramic,
            junctionReversalApplied = junctionReversalApplied,
            junctionKey = entry.junctionKey,
            scenicFocus = entry.scenicFocus,
            suggestedSeatColumn = seatColumn,
            isRecommendedCar = isRecCar,
            nearestRecommendedCarIndex = nearestRecCar,
            recommendedCarIndices = entry.recommendedCarIndices,
            recommendedSeatBand = entry.recommendedSeatBand,
            scenicPriorityScore = totalScore,
            labelKey = entry.labelKey,
            focusLabelKey = Spec.focusLabelKey(entry.scenicFocus),
            sideLabelKey = Spec.sideLabelKey(
                side = recommendedSide,
                isBothPanoramic = isPanoramic,
                junctionReversalApplied = junctionReversalApplied,
            ),
            seatBandLabelKey = Spec.seatBandLabelKey(entry.recommendedSeatBand),
        )
    }

    /** Convenience wrapper accepting the four scalar query arguments directly. */
    fun recommend(
        trainKey: String,
        travelDirection: Map3DScenicTravelDirection,
        carIndex: Long,
        isReversedAfterJunction: Boolean = false,
    ): Map3DScenicWindowRecommendation = recommend(
        Map3DScenicWindowQuery(
            trainKey = trainKey,
            travelDirection = travelDirection,
            carIndex = carIndex,
            isReversedAfterJunction = isReversedAfterJunction,
        ),
    )

    // Decision 2064 scoring & scenic hint bridge

    /**
     * Pure-integer bonus score for a candidate `(windowSide, carIndex)` ready to add to
     * `Map3DPassengerWindowSeatEngine.recommendationScore(...)`.
     */
    fun combinedSeatBonusScore(
        recommendation: Map3DScenicWindowRecommendation,
        candidateWindowSide: Map3DWindowSide,
        candidateCarIndex: Long,
    ): Long {
        val focus = recommendation.scenicFocus
        if (recommendation.matchStatus == Map3DScenicRecommendationMatchStatus.UNKNOWN_TRAIN_FALLBACK || focus == null) {
            return 0L
        }
        val sideMatched = recommendation.isBothSidesPanoramic ||
            candidateWindowSide == recommendation.recommendedWindowSide
        val sideScore = if (recommendation.isBothSidesPanoramic) {
            Spec.PANORAMIC_SIDE_BONUS_SCORE +
                if (candidateWindowSide == recommendation.recommendedWindowSide) Spec.PRIMARY_PANORAMIC_TIE_BONUS_SCORE else 0L
        } else {
            if (sideMatched) Spec.SCENIC_SIDE_MATCH_BONUS_SCORE else 0L
        }
        val focusScore = if (sideMatched) Spec.focusBonusScore(focus) else 0L
        val carScore = if (recommendation.recommendedCarIndices.contains(candidateCarIndex)) Spec.RECOMMENDED_CAR_BONUS_SCORE else 0L
        return sideScore + focusScore + carScore
    }

    /** Projects a catalog scenic focus onto Decision 2064's [Map3DScenicWindowHint]. */
    fun scenicHintBridge(focus: Map3DScenicFocus?): Map3DScenicWindowHint =
        if (focus == Map3DScenicFocus.OCEAN) Map3DScenicWindowHint.OCEAN else Map3DScenicWindowHint.NONE

    // Pure-spec trilingual badge formatting (zero localization table edits)

    fun trilingualBadge(
        recommendation: Map3DScenicWindowRecommendation,
        locale: Map3DSeatTextLocale,
    ): String {
        val entry = lookup(recommendation.trainKey)
        if (entry == null) {
            return when (locale) {
                Map3DSeatTextLocale.ZH_HANT -> if (recommendation.recommendedWindowSide == Map3DWindowSide.LEFT) "標準靠窗・左窗" else "標準靠窗・右窗"
                Map3DSeatTextLocale.EN -> if (recommendation.recommendedWindowSide == Map3DWindowSide.LEFT) "Standard Window · Left" else "Standard Window · Right"
                Map3DSeatTextLocale.JA -> if (recommendation.recommendedWindowSide == Map3DWindowSide.LEFT) "標準窓側・左窓" else "標準窓側・右窓"
            }
        }
        val carNumber = recommendation.clampedCarIndex + 1L
        return when (locale) {
            Map3DSeatTextLocale.ZH_HANT -> {
                val sideText = if (recommendation.isBothSidesPanoramic) {
                    "雙側全景"
                } else if (recommendation.recommendedWindowSide == Map3DWindowSide.LEFT) {
                    "左窗"
                } else {
                    "右窗"
                }
                "${entry.titleZh}・第 ${carNumber} 節・$sideText（${recommendation.suggestedSeatColumn} 席）・${entry.scenicTagZh}"
            }
            Map3DSeatTextLocale.EN -> {
                val sideText = if (recommendation.isBothSidesPanoramic) {
                    "Panoramic Both Sides"
                } else if (recommendation.recommendedWindowSide == Map3DWindowSide.LEFT) {
                    "Left Window"
                } else {
                    "Right Window"
                }
                "${entry.titleEn} · Car $carNumber · $sideText (Seat ${recommendation.suggestedSeatColumn}) · ${entry.scenicTagEn}"
            }
            Map3DSeatTextLocale.JA -> {
                val sideText = if (recommendation.isBothSidesPanoramic) {
                    "両側パノラマ"
                } else if (recommendation.recommendedWindowSide == Map3DWindowSide.LEFT) {
                    "左窓"
                } else {
                    "右窓"
                }
                "${entry.titleJa}・${carNumber}号車・$sideText（${recommendation.suggestedSeatColumn}席）・${entry.scenicTagJa}"
            }
        }
    }

    // Worked cases & parity lines

    fun line(item: Map3DScenicCatalogCase): String {
        val r = recommend(item.query)
        val reg = r.region?.rawValue ?: "none"
        val grp = r.routeGroup?.rawValue ?: "none"
        val pat = r.scenicSidePattern?.rawValue ?: "none"
        val junc = r.junctionKey ?: "none"
        val foc = r.scenicFocus?.rawValue ?: "none"
        val band = r.recommendedSeatBand?.rawValue ?: "none"
        return "${item.id} status=${r.matchStatus.rawValue} key=${r.trainKey} reg=$reg grp=$grp " +
            "cars=${r.realCarCount} car=${r.clampedCarIndex} clamped=${r.wasCarIndexClamped} " +
            "pat=$pat side=${r.recommendedWindowSide.rawValue} phys=${r.physicalCarSide.rawValue} " +
            "col=${r.suggestedSeatColumn} pano=${r.isBothSidesPanoramic} rev=${r.junctionReversalApplied} " +
            "junc=$junc foc=$foc recCar=${r.isRecommendedCar} nearCar=${r.nearestRecommendedCarIndex} " +
            "band=$band score=${r.scenicPriorityScore} lbl=${r.labelKey}"
    }

    fun allLines(): List<String> = Spec.CASES.map(::line)

    fun mismatches(cases: List<Map3DScenicCatalogCase> = Spec.CASES): List<String> = cases.mapNotNull { item ->
        val computed = line(item)
        if (computed == item.expectedLine) null else "${item.expectedLine} / $computed"
    }

    fun fnv1a64(text: String): ULong = SeatEngine.fnv1a64(text)
}
