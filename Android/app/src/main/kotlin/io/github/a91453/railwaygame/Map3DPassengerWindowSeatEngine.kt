package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DPassengerWindowSeatRegistry as Spec

/*
 * Decision 2064: the Android mirror of iOS's pure-presentation passenger
 * window-seat engine (Sources/GamePresentation/Map3DPassengerWindowSeatEngine.swift).
 *
 * Every core rule works exclusively on 64-bit integers (`Long` / `ULong`),
 * matching Swift bit for bit with truncation toward zero, no state and no
 * thread affinity. Floating-point boundary sanitizers at the bottom guard
 * `NaN`, `±Infinity` and extreme values before entering the integer core.
 */

/** Derived car-body seating profile for a train consist. */
internal data class Map3DSeatLayoutProfile(
    val layout: Map3DPassengerSeatLayout,
    val rowFormat: Map3DSeatRowFormat,
    val clampedCarCount: Long,
    val clampedCarLengthMm: Long,
    val clampedCarWidthMm: Long,
    val clampedCarGapMm: Long,
    val baysPerSide: Long,
    val seatsPerCar: Long,
    val totalWindowSeats: Long,
    val leftColumnLabel: String,
    val rightColumnLabel: String,
    val trainLengthMm: Long,
    val windowAcrossMm: Long,
    val seatLateralOffsetMm: Long,
    val wasInputClamped: Boolean,
)

/** Scenic hints in both travel-relative and physical car-side frames. */
internal data class Map3DScenicHintsResult(
    val travelLeft: Map3DScenicWindowHint,
    val travelRight: Map3DScenicWindowHint,
    val carLeft: Map3DScenicWindowHint,
    val carRight: Map3DScenicWindowHint,
)

/** One legal window seat slot inside a car. */
internal data class Map3DWindowSeatSlot(
    val carIndex: Long,
    val bayIndex: Long,
    val side: Map3DWindowSide,
    val effectiveWindowSide: Map3DWindowSide,
    val seatCode: String,
    val isOccupied: Boolean,
    val facing: Map3DSeatFacing,
    val scenicHint: Map3DScenicWindowHint,
    val recommendationScore: Long,
    val localSeatMm: Map3DCarLocalPointMm,
    val localEyeMm: Map3DCarLocalPointMm,
)

/** All window seats of one car with deterministic occupancy and best vacant pick. */
internal data class Map3DCarSeatMap(
    val carIndex: Long,
    val travelCarIndex: Long,
    val baysPerSide: Long,
    val effectiveLoadPermille: Long,
    val leftOccupiedCount: Long,
    val rightOccupiedCount: Long,
    val leftVacantCount: Long,
    val rightVacantCount: Long,
    val leftOccupiedMaskHex: String,
    val rightOccupiedMaskHex: String,
    val leftScenicHint: Map3DScenicWindowHint,
    val rightScenicHint: Map3DScenicWindowHint,
    val seats: List<Map3DWindowSeatSlot>,
    val recommendedVacant: Map3DWindowSeatSlot,
)

/** Resolved window-seat camera eye pose in car-local, train-relative and 3D world frames. */
internal data class Map3DWindowEyePoseOutput(
    val clampedSelection: Map3DPassengerWindowSeatSelection,
    val travelCarIndex: Long,
    val effectiveWindowSide: Map3DWindowSide,
    val seatCode: String,
    val facing: Map3DSeatFacing,
    val scenicHint: Map3DScenicWindowHint,
    val isSelectedOccupied: Boolean,
    val fallbackVacantSelection: Map3DPassengerWindowSeatSelection,
    val poseSource: Map3DSeatPoseSource,
    val inTunnel: Boolean,
    val aheadOfTrainMiddleMm: Long,
    val aheadOfCarCenterMm: Long,
    val acrossMm: Long,
    val eyeHeightMm: Long,
    val lookDownDecideg: Long,
    val carHeadingDecideg: Long,
    val lookHeadingDecideg: Long,
    val localSeatMm: Map3DCarLocalPointMm,
    val localEyeMm: Map3DCarLocalPointMm,
    val worldSeatMm: Map3DPointMm,
    val worldEyeMm: Map3DPointMm,
    val wasSelectionClamped: Boolean,
)

/** Combined output of a full window-seat query. */
internal data class Map3DPassengerWindowSeatResult(
    val profile: Map3DSeatLayoutProfile,
    val scenicHints: Map3DScenicHintsResult,
    val carMap: Map3DCarSeatMap,
    val pose: Map3DWindowEyePoseOutput,
)

/** Finite metre/radian parameters mirroring iOS's `Map3DFollow.Pose.Window`. */
internal data class Map3DWindowPoseFloatParams(
    val acrossMetres: Double,
    val heightMetres: Double,
    val lookDownRadians: Double,
    val aheadOfTrainMiddleMetres: Double,
    val aheadOfCarCenterMetres: Double,
    val isLeftWindow: Boolean,
)

/** Decision 2064's engine. */
internal object Map3DPassengerWindowSeatEngine {
    private const val FNV1A64_OFFSET_BASIS: ULong = 0xcbf2_9ce4_8422_2325uL
    private const val FNV1A64_PRIME: ULong = 0x0000_0100_0000_01b3uL
    private const val SPLIT_MIX_MUL1: ULong = 0xbf58_476d_1ce4_e5b9uL
    private const val SPLIT_MIX_MUL2: ULong = 0x94d0_49bb_1331_11ebuL

    // Deterministic hashing & pure integer math

    fun fnv1a64(text: String): ULong {
        var hash = FNV1A64_OFFSET_BASIS
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * FNV1A64_PRIME
        }
        return hash
    }

    private fun mixUInt64(seed: ULong, value: ULong): ULong {
        var hash = seed
        var shift = 0
        while (shift < 64) {
            val byte = (value shr shift) and 0xffuL
            hash = (hash xor byte) * FNV1A64_PRIME
            shift += 8
        }
        return hash
    }

    /** Deterministic 64-bit hash for one window seat slot at a given stop sequence. */
    fun seatOccupancyHash(
        trainSeed: ULong,
        stopSequenceIndex: Long,
        carIndex: Long,
        bayIndex: Long,
        side: Map3DWindowSide,
    ): ULong {
        var h = FNV1A64_OFFSET_BASIS
        h = mixUInt64(h, trainSeed)
        h = mixUInt64(h, max(0L, stopSequenceIndex).toULong())
        h = mixUInt64(h, max(0L, carIndex).toULong())
        h = mixUInt64(h, max(0L, bayIndex).toULong())
        h = mixUInt64(h, if (side == Map3DWindowSide.LEFT) 0uL else 1uL)
        h = h xor (h shr 30)
        h *= SPLIT_MIX_MUL1
        h = h xor (h shr 27)
        h *= SPLIT_MIX_MUL2
        h = h xor (h shr 31)
        return h
    }

    /** Exact integer square root `floor(sqrt(value))` for `value >= 0`; `0` for `value <= 0`. */
    fun isqrt64(value: Long): Long {
        if (value <= 0L) return 0L
        val shift = (64 - value.countLeadingZeroBits() + 1) / 2
        var x = 1L shl shift
        while (true) {
            val next = (x + value / x) shr 1
            if (next >= x) return x
            x = next
        }
    }

    /** Heading normalized into `0 until 3600` decidegrees, safe for all `Long` values. */
    fun normalizeHeading(decideg: Long): Long {
        val rest = decideg % Spec.FULL_CIRCLE_DECIDEG
        return if (rest < 0L) rest + Spec.FULL_CIRCLE_DECIDEG else rest
    }

    /** Relative bearing normalized into `-1799..1800` decidegrees, safe for all `Long` values. */
    fun normalizeSignedBearing(decideg: Long): Long {
        val normalized = normalizeHeading(decideg)
        return if (normalized > Spec.HALF_CIRCLE_DECIDEG) normalized - Spec.FULL_CIRCLE_DECIDEG else normalized
    }

    private fun sinQuarterMillionths(decideg: Long): Long {
        val clamped = min(max(decideg, 0L), Spec.QUARTER_CIRCLE_DECIDEG)
        val deg = (clamped / 10L).toInt()
        if (deg >= 90) return Spec.FIXED_UNIT_SCALE
        val rem = clamped % 10L
        val s0 = Spec.SIN_MILLIONTHS[deg]
        val s1 = Spec.SIN_MILLIONTHS[deg + 1]
        return s0 + (s1 - s0) * rem / 10L
    }

    /** Pure-integer `(sin, cos)` scaled by 1,000,000 for any heading in decidegrees. */
    fun sinCosMillionths(headingDecideg: Long): Pair<Long, Long> {
        val h = normalizeHeading(headingDecideg)
        if (h < Spec.QUARTER_CIRCLE_DECIDEG) {
            return sinQuarterMillionths(h) to sinQuarterMillionths(Spec.QUARTER_CIRCLE_DECIDEG - h)
        }
        if (h < Spec.HALF_CIRCLE_DECIDEG) {
            return sinQuarterMillionths(Spec.HALF_CIRCLE_DECIDEG - h) to -sinQuarterMillionths(h - Spec.QUARTER_CIRCLE_DECIDEG)
        }
        if (h < 3L * Spec.QUARTER_CIRCLE_DECIDEG) {
            return -sinQuarterMillionths(h - Spec.HALF_CIRCLE_DECIDEG) to -sinQuarterMillionths(3L * Spec.QUARTER_CIRCLE_DECIDEG - h)
        }
        return -sinQuarterMillionths(Spec.FULL_CIRCLE_DECIDEG - h) to sinQuarterMillionths(h - 3L * Spec.QUARTER_CIRCLE_DECIDEG)
    }

    private fun atanOctantDecideg(minor: Long, major: Long): Long {
        val ratio = minor * Spec.FIXED_UNIT_SCALE / major
        var lo = 0
        var hi = 45
        while (lo < hi) {
            val mid = (lo + hi + 1) / 2
            if (Spec.TAN_MILLIONTHS[mid] <= ratio) {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        if (lo >= 45) return 450L
        val t0 = Spec.TAN_MILLIONTHS[lo]
        val t1 = Spec.TAN_MILLIONTHS[lo + 1]
        val span = t1 - t0
        val tenths = ((ratio - t0) * 10L + span / 2L) / span
        return min(450L, lo.toLong() * 10L + tenths)
    }

    /** Clockwise heading from north `(0, -1)` in `0 until 3600` decidegrees for vector `(dx, dz)`. */
    fun atan2HeadingDecideg(dx: Long, dz: Long): Long {
        if (dx == 0L && dz == 0L) return 0L
        var sx = dx
        var sz = dz
        val safeLimit = 1_000_000_000L
        while (sx < -safeLimit || sx > safeLimit || sz < -safeLimit || sz > safeLimit) {
            sx /= 2L
            sz /= 2L
        }
        val ax = if (sx < 0L) -sx else sx
        val az = if (sz < 0L) -sz else sz
        if (ax == 0L && az == 0L) return 0L
        val octant = if (ax <= az) {
            atanOctantDecideg(minor = ax, major = az)
        } else {
            Spec.QUARTER_CIRCLE_DECIDEG - atanOctantDecideg(minor = az, major = ax)
        }
        if (sx >= 0L && sz <= 0L) {
            return octant % Spec.FULL_CIRCLE_DECIDEG
        }
        if (sx >= 0L && sz > 0L) {
            return (Spec.HALF_CIRCLE_DECIDEG - octant) % Spec.FULL_CIRCLE_DECIDEG
        }
        if (sx < 0L && sz > 0L) {
            return (Spec.HALF_CIRCLE_DECIDEG + octant) % Spec.FULL_CIRCLE_DECIDEG
        }
        return (Spec.FULL_CIRCLE_DECIDEG - octant) % Spec.FULL_CIRCLE_DECIDEG
    }

    // Rule 1, layout & seat derivation

    fun rowFormat(layout: Map3DPassengerSeatLayout, carWidthMm: Long): Map3DSeatRowFormat = when (layout) {
        Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL -> Map3DSeatRowFormat.LONGITUDINAL_BENCH
        Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE -> Map3DSeatRowFormat.TRANSVERSE2X2
        Map3DPassengerSeatLayout.EXPRESS_RESERVED ->
            if (carWidthMm >= Spec.WIDE_BODY_WIDTH_THRESHOLD_MM) Map3DSeatRowFormat.RESERVED3X2 else Map3DSeatRowFormat.RESERVED2X2
    }

    fun columnLabels(format: Map3DSeatRowFormat): Pair<String, String> = when (format) {
        Map3DSeatRowFormat.LONGITUDINAL_BENCH -> "L" to "R"
        Map3DSeatRowFormat.TRANSVERSE2X2, Map3DSeatRowFormat.RESERVED2X2 -> "A" to "D"
        Map3DSeatRowFormat.RESERVED3X2 -> "A" to "E"
    }

    fun seatCode(rowFormat: Map3DSeatRowFormat, bayIndex: Long, side: Map3DWindowSide): String {
        val clampedBay = max(0L, bayIndex)
        val labels = columnLabels(rowFormat)
        val column = if (side == Map3DWindowSide.LEFT) labels.first else labels.second
        return if (rowFormat == Map3DSeatRowFormat.LONGITUDINAL_BENCH) {
            "$column${clampedBay + 1L}"
        } else {
            "${clampedBay + 1L}$column"
        }
    }

    fun baysPerSide(layout: Map3DPassengerSeatLayout, carLengthMm: Long): Long {
        val clampedLength = min(max(carLengthMm, Spec.MIN_CAR_LENGTH_MM), Spec.MAX_CAR_LENGTH_MM)
        val usable = max(0L, clampedLength - 2L * Spec.endVestibuleMm(layout))
        val raw = usable / Spec.bayPitchMm(layout)
        return min(max(raw, Spec.minBaysPerSide(layout)), Spec.maxBaysPerSide(layout))
    }

    /** Physical longitudinal offset from the car's own midpoint (`+` toward car #1 end, mm). */
    fun bayLocalLongitudinalMm(
        layout: Map3DPassengerSeatLayout,
        carLengthMm: Long,
        bayCount: Long,
        bayIndex: Long,
    ): Long {
        val clampedLength = min(max(carLengthMm, Spec.MIN_CAR_LENGTH_MM), Spec.MAX_CAR_LENGTH_MM)
        val count = max(1L, bayCount)
        if (count <= 1L) return 0L
        val clampedBay = min(max(bayIndex, 0L), count - 1L)
        val usableHalf = max(0L, clampedLength / 2L - Spec.END_CLEARANCE_GUARD_MM)
        val pitch = Spec.bayPitchMm(layout)
        val naturalHalfSpan = (count - 1L) * pitch / 2L
        val numerator = (count - 1L) - 2L * clampedBay
        return if (naturalHalfSpan <= usableHalf) {
            numerator * pitch / 2L
        } else {
            numerator * usableHalf / (count - 1L)
        }
    }

    fun seatFacing(
        layout: Map3DPassengerSeatLayout,
        bayIndex: Long,
        isReversed: Boolean,
        seatsAlignedToTravel: Boolean,
    ): Map3DSeatFacing = when (layout) {
        Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL -> Map3DSeatFacing.SIDE_FACING
        Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE -> {
            if (seatsAlignedToTravel) {
                Map3DSeatFacing.FORWARD_FACING
            } else {
                val facesCarFront = (max(0L, bayIndex) % 2L) == 0L
                if (facesCarFront != isReversed) Map3DSeatFacing.FORWARD_FACING else Map3DSeatFacing.BACKWARD_FACING
            }
        }
        Map3DPassengerSeatLayout.EXPRESS_RESERVED -> {
            if (seatsAlignedToTravel) {
                Map3DSeatFacing.FORWARD_FACING
            } else {
                if (isReversed) Map3DSeatFacing.BACKWARD_FACING else Map3DSeatFacing.FORWARD_FACING
            }
        }
    }

    fun layoutProfile(input: Map3DSeatLayoutInput): Map3DSeatLayoutProfile {
        val clampedCars = min(max(input.carCount, Spec.MIN_CAR_COUNT), Spec.MAX_CAR_COUNT)
        val clampedLength = min(max(input.carLengthMm, Spec.MIN_CAR_LENGTH_MM), Spec.MAX_CAR_LENGTH_MM)
        val clampedWidth = min(max(input.carWidthMm, Spec.MIN_CAR_WIDTH_MM), Spec.MAX_CAR_WIDTH_MM)
        val clampedGap = min(max(input.carGapMm, Spec.MIN_CAR_GAP_MM), Spec.MAX_CAR_GAP_MM)
        val wasClamped = clampedCars != input.carCount ||
            clampedLength != input.carLengthMm ||
            clampedWidth != input.carWidthMm ||
            clampedGap != input.carGapMm
        val format = rowFormat(input.layout, clampedWidth)
        val labels = columnLabels(format)
        val bays = baysPerSide(input.layout, clampedLength)
        val seatsPerCar = bays * 2L
        val trainLength = clampedCars * clampedLength + (clampedCars - 1L) * clampedGap
        val across = clampedWidth / 2L + Spec.WINDOW_BODY_CLEARANCE_MM
        val seatLat = max(0L, clampedWidth / 2L - Spec.SEAT_WALL_INSET_MM)
        return Map3DSeatLayoutProfile(
            layout = input.layout,
            rowFormat = format,
            clampedCarCount = clampedCars,
            clampedCarLengthMm = clampedLength,
            clampedCarWidthMm = clampedWidth,
            clampedCarGapMm = clampedGap,
            baysPerSide = bays,
            seatsPerCar = seatsPerCar,
            totalWindowSeats = seatsPerCar * clampedCars,
            leftColumnLabel = labels.first,
            rightColumnLabel = labels.second,
            trainLengthMm = trainLength,
            windowAcrossMm = across,
            seatLateralOffsetMm = seatLat,
            wasInputClamped = wasClamped,
        )
    }

    // Rule 2, deterministic occupancy with 90% cap & >= 1 vacant seat per side

    fun clampLoadPermille(rawPermille: Long): Long = min(max(rawPermille, 0L), Spec.PERMILLE_SCALE)

    fun effectiveLoadPermille(rawPermille: Long): Long = min(Spec.MAX_OCCUPANCY_PERMILLE, clampLoadPermille(rawPermille))

    /** Overflow-safe conversion from onboard passengers & rated capacity into capped occupancy permille. */
    fun effectiveLoadPermille(onboardPassengers: Long, ratedCapacity: Long): Long {
        if (onboardPassengers <= 0L) return 0L
        if (ratedCapacity <= 0L || onboardPassengers >= ratedCapacity) return Spec.MAX_OCCUPANCY_PERMILLE
        val safeThreshold = Long.MAX_VALUE / Spec.PERMILLE_SCALE
        val raw = if (onboardPassengers <= safeThreshold) {
            onboardPassengers * Spec.PERMILLE_SCALE / ratedCapacity
        } else {
            val scaledOnboard = onboardPassengers / Spec.PERMILLE_SCALE
            val scaledCapacity = max(1L, ratedCapacity / Spec.PERMILLE_SCALE)
            scaledOnboard * Spec.PERMILLE_SCALE / scaledCapacity
        }
        return min(Spec.MAX_OCCUPANCY_PERMILLE, raw)
    }

    /**
     * Computes occupied flags for one side of one car. Guarantees
     * `occupiedCount <= floor(bayCount * 900 / 1000)` and `bayCount - occupiedCount >= 1`
     * for every `bayCount >= 1`.
     */
    fun sideOccupancyFlags(
        trainSeed: ULong,
        stopSequenceIndex: Long,
        carIndex: Long,
        bayCount: Long,
        side: Map3DWindowSide,
        loadPermille: Long,
    ): List<Boolean> {
        val count = max(1L, bayCount).toInt()
        val effLoad = effectiveLoadPermille(loadPermille)
        if (effLoad <= 0L) return List(count) { false }
        val maxOccupiedByCap = count.toLong() * Spec.MAX_OCCUPANCY_PERMILLE / Spec.PERMILLE_SCALE
        val maxOccupied = max(0L, min(count.toLong() - Spec.MIN_VACANT_SEATS_PER_SIDE, maxOccupiedByCap)).toInt()
        if (maxOccupied <= 0) return List(count) { false }

        val hashes = ArrayList<ULong>(count)
        val rolls = LongArray(count)
        for (bay in 0 until count) {
            val h = seatOccupancyHash(
                trainSeed = trainSeed,
                stopSequenceIndex = stopSequenceIndex,
                carIndex = carIndex,
                bayIndex = bay.toLong(),
                side = side,
            )
            hashes.add(h)
            rolls[bay] = (h % Spec.PERMILLE_SCALE.toULong()).toLong()
        }

        val ranked = (0 until count).sortedWith { a, b ->
            when {
                rolls[a] != rolls[b] -> rolls[a].compareTo(rolls[b])
                hashes[a] != hashes[b] -> hashes[a].compareTo(hashes[b])
                else -> a.compareTo(b)
            }
        }
        val flags = BooleanArray(count)
        for ((rank, bay) in ranked.withIndex()) {
            if (rank >= maxOccupied) break
            if (rolls[bay] < effLoad) {
                flags[bay] = true
            }
        }
        return flags.toList()
    }

    fun occupancyBitmask(flags: List<Boolean>): Long {
        var mask = 0L
        for ((index, occupied) in flags.withIndex()) {
            if (occupied && index < 62) {
                mask = mask or (1L shl index)
            }
        }
        return mask
    }

    // Rule 3, scenic window hints & seat recommendation scoring

    private fun singleSideScenicHint(
        waterPermille: Long,
        oppositeWaterPermille: Long,
        hasSunset: Boolean,
    ): Map3DScenicWindowHint {
        val isOcean = waterPermille >= Spec.OCEAN_MIN_WATER_SHARE_PERMILLE &&
            oppositeWaterPermille <= Spec.OCEAN_MAX_OPPOSITE_WATER_SHARE_PERMILLE &&
            (waterPermille - oppositeWaterPermille) >= Spec.OCEAN_MIN_LEAD_PERMILLE
        return when {
            isOcean && hasSunset -> Map3DScenicWindowHint.OCEAN_AND_SUNSET
            isOcean -> Map3DScenicWindowHint.OCEAN
            hasSunset -> Map3DScenicWindowHint.SUNSET
            else -> Map3DScenicWindowHint.NONE
        }
    }

    fun evaluateScenicHints(input: Map3DScenicHintInput): Map3DScenicHintsResult {
        val leftWater = clampLoadPermille(input.leftWaterSharePermille)
        val rightWater = clampLoadPermille(input.rightWaterSharePermille)

        var leftSunset = false
        var rightSunset = false
        val elevation = input.sunElevationDecideg
        val bearingRaw = input.sunRelativeBearingDecideg
        if (elevation != null && bearingRaw != null &&
            elevation >= Spec.SUNSET_MIN_ELEVATION_DECIDEG &&
            elevation <= Spec.SUNSET_MAX_ELEVATION_DECIDEG
        ) {
            val bearing = normalizeSignedBearing(bearingRaw)
            val absBearing = if (bearing < 0L) -bearing else bearing
            if (absBearing >= Spec.SUNSET_MIN_ABS_BEARING_DECIDEG && absBearing <= Spec.SUNSET_MAX_ABS_BEARING_DECIDEG) {
                if (bearing < 0L) {
                    leftSunset = true
                } else {
                    rightSunset = true
                }
            }
        }

        val travelLeft = singleSideScenicHint(leftWater, rightWater, leftSunset)
        val travelRight = singleSideScenicHint(rightWater, leftWater, rightSunset)
        return Map3DScenicHintsResult(
            travelLeft = travelLeft,
            travelRight = travelRight,
            carLeft = if (input.isReversed) travelRight else travelLeft,
            carRight = if (input.isReversed) travelLeft else travelRight,
        )
    }

    fun recommendationScore(
        scenicHint: Map3DScenicWindowHint,
        facing: Map3DSeatFacing,
        bayIndex: Long,
        bayCount: Long,
    ): Long {
        var score = 0L
        score += when (scenicHint) {
            Map3DScenicWindowHint.NONE -> 0L
            Map3DScenicWindowHint.OCEAN -> Spec.OCEAN_BONUS_SCORE
            Map3DScenicWindowHint.SUNSET -> Spec.SUNSET_BONUS_SCORE
            Map3DScenicWindowHint.OCEAN_AND_SUNSET -> Spec.OCEAN_BONUS_SCORE + Spec.SUNSET_BONUS_SCORE
        }
        score += when (facing) {
            Map3DSeatFacing.FORWARD_FACING -> Spec.FORWARD_FACING_BONUS_SCORE
            Map3DSeatFacing.SIDE_FACING -> Spec.SIDE_FACING_BONUS_SCORE
            Map3DSeatFacing.BACKWARD_FACING -> Spec.BACKWARD_FACING_BONUS_SCORE
        }
        val count = max(1L, bayCount)
        val clampedBay = min(max(bayIndex, 0L), count - 1L)
        val distFromMid = 2L * clampedBay - (count - 1L)
        val absDist = if (distFromMid < 0L) -distFromMid else distFromMid
        val midBonus = max(0L, Spec.MID_CAR_MAX_BONUS_SCORE - absDist * Spec.MID_CAR_DECAY_STEP_SCORE)
        return score + midBonus
    }

    fun buildCarSeatMap(
        trainSeed: ULong,
        stopSequenceIndex: Long,
        profile: Map3DSeatLayoutProfile,
        carIndex: Long,
        loadPermille: Long,
        isReversed: Boolean,
        seatsAlignedToTravel: Boolean,
        scenicHints: Map3DScenicHintsResult,
    ): Map3DCarSeatMap {
        val clampedCar = min(max(carIndex, 0L), profile.clampedCarCount - 1L)
        val travelCar = if (isReversed) profile.clampedCarCount - 1L - clampedCar else clampedCar
        val bays = profile.baysPerSide
        val effLoad = effectiveLoadPermille(loadPermille)

        val leftFlags = sideOccupancyFlags(trainSeed, stopSequenceIndex, clampedCar, bays, Map3DWindowSide.LEFT, loadPermille)
        val rightFlags = sideOccupancyFlags(trainSeed, stopSequenceIndex, clampedCar, bays, Map3DWindowSide.RIGHT, loadPermille)

        val seats = ArrayList<Map3DWindowSeatSlot>((bays * 2L).toInt())
        for (bay in 0 until bays.toInt()) {
            val bayLong = bay.toLong()
            val localLong = bayLocalLongitudinalMm(profile.layout, profile.clampedCarLengthMm, bays, bayLong)
            val facing = seatFacing(profile.layout, bayLong, isReversed, seatsAlignedToTravel)
            for (side in Map3DWindowSide.entries) {
                val occupied = if (side == Map3DWindowSide.LEFT) leftFlags[bay] else rightFlags[bay]
                val effSide = if (isReversed) side.opposite else side
                val hint = if (side == Map3DWindowSide.LEFT) scenicHints.carLeft else scenicHints.carRight
                val code = seatCode(profile.rowFormat, bayLong, side)
                val score = recommendationScore(hint, facing, bayLong, bays)
                val sideSign = if (side == Map3DWindowSide.LEFT) 1L else -1L
                val localSeat = Map3DCarLocalPointMm(
                    longitudinalMm = localLong,
                    lateralMm = sideSign * profile.seatLateralOffsetMm,
                    verticalMm = Spec.SEAT_INTERIOR_HEIGHT_MM,
                )
                val localEye = Map3DCarLocalPointMm(
                    longitudinalMm = localLong,
                    lateralMm = sideSign * profile.windowAcrossMm,
                    verticalMm = Spec.DEFAULT_WINDOW_EYE_HEIGHT_MM,
                )
                seats.add(
                    Map3DWindowSeatSlot(
                        carIndex = clampedCar,
                        bayIndex = bayLong,
                        side = side,
                        effectiveWindowSide = effSide,
                        seatCode = code,
                        isOccupied = occupied,
                        facing = facing,
                        scenicHint = hint,
                        recommendationScore = score,
                        localSeatMm = localSeat,
                        localEyeMm = localEye,
                    ),
                )
            }
        }

        var best = seats[0]
        var foundVacant = false
        for (slot in seats) {
            if (slot.isOccupied) continue
            if (!foundVacant) {
                best = slot
                foundVacant = true
                continue
            }
            if (slot.recommendationScore != best.recommendationScore) {
                if (slot.recommendationScore > best.recommendationScore) best = slot
            } else if (slot.effectiveWindowSide != best.effectiveWindowSide) {
                if (slot.effectiveWindowSide == Map3DWindowSide.LEFT) best = slot
            } else if (slot.bayIndex < best.bayIndex) {
                best = slot
            }
        }

        val leftOcc = leftFlags.count { it }.toLong()
        val rightOcc = rightFlags.count { it }.toLong()
        return Map3DCarSeatMap(
            carIndex = clampedCar,
            travelCarIndex = travelCar,
            baysPerSide = bays,
            effectiveLoadPermille = effLoad,
            leftOccupiedCount = leftOcc,
            rightOccupiedCount = rightOcc,
            leftVacantCount = bays - leftOcc,
            rightVacantCount = bays - rightOcc,
            leftOccupiedMaskHex = occupancyBitmask(leftFlags).toString(16),
            rightOccupiedMaskHex = occupancyBitmask(rightFlags).toString(16),
            leftScenicHint = scenicHints.carLeft,
            rightScenicHint = scenicHints.carRight,
            seats = seats,
            recommendedVacant = best,
        )
    }

    fun evaluateOccupancy(input: Map3DSeatOccupancyInput): Map3DCarSeatMap {
        val profile = layoutProfile(
            Map3DSeatLayoutInput(
                layout = input.layout,
                carCount = input.carCount,
                carLengthMm = input.carLengthMm,
                carWidthMm = input.carWidthMm,
                carGapMm = Spec.DEFAULT_CAR_GAP_MM,
                isReversed = input.isReversed,
                seatsAlignedToTravel = input.seatsAlignedToTravel,
            ),
        )
        val neutralHints = Map3DScenicHintsResult(
            travelLeft = Map3DScenicWindowHint.NONE,
            travelRight = Map3DScenicWindowHint.NONE,
            carLeft = Map3DScenicWindowHint.NONE,
            carRight = Map3DScenicWindowHint.NONE,
        )
        return buildCarSeatMap(
            trainSeed = input.trainSeed,
            stopSequenceIndex = input.stopSequenceIndex,
            profile = profile,
            carIndex = input.carIndex,
            loadPermille = input.loadPermille,
            isReversed = input.isReversed,
            seatsAlignedToTravel = input.seatsAlignedToTravel,
            scenicHints = neutralHints,
        )
    }

    // Rule 4, local + world coordinate resolution & pose output

    private fun isCoordInRange(value: Long): Boolean = value >= -Spec.MAX_WORLD_COORD_MM && value <= Spec.MAX_WORLD_COORD_MM

    private fun clampWorldCoord(value: Long): Long = min(max(value, -Spec.MAX_WORLD_COORD_MM), Spec.MAX_WORLD_COORD_MM)

    private fun isValidSegment(seg: Map3DCarSegmentMm): Boolean {
        if (!isCoordInRange(seg.frontXMm) || !isCoordInRange(seg.frontYMm) || !isCoordInRange(seg.frontZMm) ||
            !isCoordInRange(seg.backXMm) || !isCoordInRange(seg.backYMm) || !isCoordInRange(seg.backZMm)
        ) {
            return false
        }
        val dx = seg.frontXMm - seg.backXMm
        val dy = seg.frontYMm - seg.backYMm
        val dz = seg.frontZMm - seg.backZMm
        val absDx = if (dx < 0L) -dx else dx
        val absDy = if (dy < 0L) -dy else dy
        val absDz = if (dz < 0L) -dz else dz
        if (absDx > Spec.MAX_VALID_SEGMENT_LENGTH_MM ||
            absDy > Spec.MAX_VALID_SEGMENT_LENGTH_MM ||
            absDz > Spec.MAX_VALID_SEGMENT_LENGTH_MM
        ) {
            return false
        }
        val horizSq = dx * dx + dz * dz
        val minSq = Spec.MIN_VALID_SEGMENT_LENGTH_MM * Spec.MIN_VALID_SEGMENT_LENGTH_MM
        return horizSq >= minSq
    }

    private fun nearestVacantOnSameSide(
        carMap: Map3DCarSeatMap,
        targetBay: Long,
        side: Map3DWindowSide,
    ): Map3DPassengerWindowSeatSelection {
        var bestBay = targetBay
        var bestDist = Long.MAX_VALUE
        for (slot in carMap.seats) {
            if (slot.side != side || slot.isOccupied) continue
            val diff = slot.bayIndex - targetBay
            val dist = if (diff < 0L) -diff else diff
            if (dist < bestDist || (dist == bestDist && slot.bayIndex < bestBay)) {
                bestDist = dist
                bestBay = slot.bayIndex
            }
        }
        return Map3DPassengerWindowSeatSelection(carIndex = carMap.carIndex, bayIndex = bestBay, side = side)
    }

    fun resolve(input: Map3DPassengerWindowSeatInput): Map3DPassengerWindowSeatResult {
        val profile = layoutProfile(
            Map3DSeatLayoutInput(
                layout = input.layout,
                carCount = input.carCount,
                carLengthMm = input.carLengthMm,
                carWidthMm = input.carWidthMm,
                carGapMm = input.carGapMm,
                isReversed = input.isReversed,
                seatsAlignedToTravel = input.seatsAlignedToTravel,
            ),
        )
        val scenicHints = evaluateScenicHints(
            Map3DScenicHintInput(
                leftWaterSharePermille = input.leftWaterSharePermille,
                rightWaterSharePermille = input.rightWaterSharePermille,
                sunElevationDecideg = input.sunElevationDecideg,
                sunRelativeBearingDecideg = input.sunRelativeBearingDecideg,
                isReversed = input.isReversed,
            ),
        )
        val clampedCar = min(max(input.selection.carIndex, 0L), profile.clampedCarCount - 1L)
        val clampedBay = min(max(input.selection.bayIndex, 0L), profile.baysPerSide - 1L)
        val wasSelectionClamped = clampedCar != input.selection.carIndex || clampedBay != input.selection.bayIndex
        val clampedSelection = Map3DPassengerWindowSeatSelection(
            carIndex = clampedCar,
            bayIndex = clampedBay,
            side = input.selection.side,
        )

        val carMap = buildCarSeatMap(
            trainSeed = input.trainSeed,
            stopSequenceIndex = input.stopSequenceIndex,
            profile = profile,
            carIndex = clampedCar,
            loadPermille = input.loadPermille,
            isReversed = input.isReversed,
            seatsAlignedToTravel = input.seatsAlignedToTravel,
            scenicHints = scenicHints,
        )

        val slotIndex = (clampedBay * 2L + if (clampedSelection.side == Map3DWindowSide.LEFT) 0L else 1L).toInt()
        val slot = carMap.seats[slotIndex]
        val fallbackVacant = if (slot.isOccupied) {
            nearestVacantOnSameSide(carMap, clampedBay, clampedSelection.side)
        } else {
            clampedSelection
        }

        val aheadOfCarCenter = if (input.isReversed) -slot.localSeatMm.longitudinalMm else slot.localSeatMm.longitudinalMm
        val carPitch = profile.clampedCarLengthMm + profile.clampedCarGapMm
        val carCenterAheadOfTrainMiddle = ((profile.clampedCarCount - 1L) - 2L * carMap.travelCarIndex) * carPitch / 2L
        val rawAheadOfTrainMiddle = carCenterAheadOfTrainMiddle + aheadOfCarCenter
        val maxTrainAhead = max(0L, profile.trainLengthMm / 2L - Spec.END_CLEARANCE_GUARD_MM)
        val aheadOfTrainMiddle = min(max(rawAheadOfTrainMiddle, -maxTrainAhead), maxTrainAhead)

        val poseSource: Map3DSeatPoseSource
        val inTunnel: Boolean
        val anchorX: Long
        val anchorY: Long
        val anchorZ: Long
        val fwdX: Long
        val fwdY: Long
        val fwdZ: Long
        val leftX: Long
        val leftZ: Long
        val alongMm: Long
        val carHeadingDecideg: Long

        val travelIdx = carMap.travelCarIndex.toInt()
        if (travelIdx < input.carSegments.size && isValidSegment(input.carSegments[travelIdx])) {
            val seg = input.carSegments[travelIdx]
            poseSource = Map3DSeatPoseSource.CAR_SEGMENT
            inTunnel = seg.inTunnel
            val dx = seg.frontXMm - seg.backXMm
            val dy = seg.frontYMm - seg.backYMm
            val dz = seg.frontZMm - seg.backZMm
            anchorX = seg.backXMm + dx / 2L
            anchorY = seg.backYMm + dy / 2L
            anchorZ = seg.backZMm + dz / 2L
            val hLen = isqrt64(dx * dx + dz * dz)
            val segLen = isqrt64(dx * dx + dy * dy + dz * dz)
            fwdX = dx * Spec.FIXED_UNIT_SCALE / segLen
            fwdY = dy * Spec.FIXED_UNIT_SCALE / segLen
            fwdZ = dz * Spec.FIXED_UNIT_SCALE / segLen
            leftX = dz * Spec.FIXED_UNIT_SCALE / hLen
            leftZ = -dx * Spec.FIXED_UNIT_SCALE / hLen
            alongMm = aheadOfCarCenter
            carHeadingDecideg = atan2HeadingDecideg(dx, dz)
        } else {
            poseSource = Map3DSeatPoseSource.TRAIN_MIDDLE_FALLBACK
            inTunnel = input.fallbackInTunnel
            anchorX = clampWorldCoord(input.fallbackTrainMiddleMm.xMm)
            anchorY = clampWorldCoord(input.fallbackTrainMiddleMm.yMm)
            anchorZ = clampWorldCoord(input.fallbackTrainMiddleMm.zMm)
            carHeadingDecideg = normalizeHeading(input.fallbackHeadingDecideg)
            val trig = sinCosMillionths(carHeadingDecideg)
            fwdX = trig.first
            fwdY = 0L
            fwdZ = -trig.second
            leftX = -trig.second
            leftZ = -trig.first
            alongMm = aheadOfTrainMiddle
        }

        val lateralSign = if (slot.effectiveWindowSide == Map3DWindowSide.LEFT) 1L else -1L
        val outX = leftX * lateralSign
        val outZ = leftZ * lateralSign
        val lookHeadingDecideg = normalizeHeading(
            carHeadingDecideg + if (slot.effectiveWindowSide == Map3DWindowSide.LEFT) {
                3L * Spec.QUARTER_CIRCLE_DECIDEG
            } else {
                Spec.QUARTER_CIRCLE_DECIDEG
            },
        )

        val worldSeat = Map3DPointMm(
            xMm = anchorX + (fwdX * alongMm + outX * profile.seatLateralOffsetMm) / Spec.FIXED_UNIT_SCALE,
            yMm = anchorY + (fwdY * alongMm) / Spec.FIXED_UNIT_SCALE + Spec.SEAT_INTERIOR_HEIGHT_MM,
            zMm = anchorZ + (fwdZ * alongMm + outZ * profile.seatLateralOffsetMm) / Spec.FIXED_UNIT_SCALE,
        )
        val worldEye = Map3DPointMm(
            xMm = anchorX + (fwdX * alongMm + outX * profile.windowAcrossMm) / Spec.FIXED_UNIT_SCALE,
            yMm = anchorY + (fwdY * alongMm) / Spec.FIXED_UNIT_SCALE + Spec.DEFAULT_WINDOW_EYE_HEIGHT_MM,
            zMm = anchorZ + (fwdZ * alongMm + outZ * profile.windowAcrossMm) / Spec.FIXED_UNIT_SCALE,
        )

        val pose = Map3DWindowEyePoseOutput(
            clampedSelection = clampedSelection,
            travelCarIndex = carMap.travelCarIndex,
            effectiveWindowSide = slot.effectiveWindowSide,
            seatCode = slot.seatCode,
            facing = slot.facing,
            scenicHint = slot.scenicHint,
            isSelectedOccupied = slot.isOccupied,
            fallbackVacantSelection = fallbackVacant,
            poseSource = poseSource,
            inTunnel = inTunnel,
            aheadOfTrainMiddleMm = aheadOfTrainMiddle,
            aheadOfCarCenterMm = aheadOfCarCenter,
            acrossMm = profile.windowAcrossMm,
            eyeHeightMm = Spec.DEFAULT_WINDOW_EYE_HEIGHT_MM,
            lookDownDecideg = Spec.DEFAULT_WINDOW_LOOK_DOWN_DECIDEG,
            carHeadingDecideg = carHeadingDecideg,
            lookHeadingDecideg = lookHeadingDecideg,
            localSeatMm = slot.localSeatMm,
            localEyeMm = slot.localEyeMm,
            worldSeatMm = worldSeat,
            worldEyeMm = worldEye,
            wasSelectionClamped = wasSelectionClamped,
        )

        return Map3DPassengerWindowSeatResult(
            profile = profile,
            scenicHints = scenicHints,
            carMap = carMap,
            pose = pose,
        )
    }

    // Accessibility & player-facing summary text

    fun accessibilitySummary(slot: Map3DWindowSeatSlot, locale: Map3DSeatTextLocale): String {
        val carNumber = slot.carIndex + 1L
        return when (locale) {
            Map3DSeatTextLocale.ZH_HANT -> {
                val sideText = if (slot.effectiveWindowSide == Map3DWindowSide.LEFT) "左窗" else "右窗"
                val faceText = when (slot.facing) {
                    Map3DSeatFacing.FORWARD_FACING -> "順向"
                    Map3DSeatFacing.BACKWARD_FACING -> "逆向"
                    Map3DSeatFacing.SIDE_FACING -> "長條椅"
                }
                val statusText = if (slot.isOccupied) "已入座" else "空位"
                val hintText = when (slot.scenicHint) {
                    Map3DScenicWindowHint.NONE -> null
                    Map3DScenicWindowHint.OCEAN -> "靠海"
                    Map3DScenicWindowHint.SUNSET -> "夕陽"
                    Map3DScenicWindowHint.OCEAN_AND_SUNSET -> "靠海夕陽"
                }
                listOfNotNull("第 $carNumber 節", sideText, slot.seatCode, faceText, hintText, statusText).joinToString("・")
            }
            Map3DSeatTextLocale.EN -> {
                val sideText = if (slot.effectiveWindowSide == Map3DWindowSide.LEFT) "Left Window" else "Right Window"
                val faceText = when (slot.facing) {
                    Map3DSeatFacing.FORWARD_FACING -> "Forward"
                    Map3DSeatFacing.BACKWARD_FACING -> "Backward"
                    Map3DSeatFacing.SIDE_FACING -> "Bench"
                }
                val statusText = if (slot.isOccupied) "Occupied" else "Available"
                val hintText = when (slot.scenicHint) {
                    Map3DScenicWindowHint.NONE -> null
                    Map3DScenicWindowHint.OCEAN -> "Ocean"
                    Map3DScenicWindowHint.SUNSET -> "Sunset"
                    Map3DScenicWindowHint.OCEAN_AND_SUNSET -> "Ocean & Sunset"
                }
                listOfNotNull("Car $carNumber", sideText, slot.seatCode, faceText, hintText, statusText).joinToString(" · ")
            }
            Map3DSeatTextLocale.JA -> {
                val sideText = if (slot.effectiveWindowSide == Map3DWindowSide.LEFT) "左窓" else "右窓"
                val faceText = when (slot.facing) {
                    Map3DSeatFacing.FORWARD_FACING -> "進行方向"
                    Map3DSeatFacing.BACKWARD_FACING -> "逆向き"
                    Map3DSeatFacing.SIDE_FACING -> "ロングシート"
                }
                val statusText = if (slot.isOccupied) "着席中" else "空席"
                val hintText = when (slot.scenicHint) {
                    Map3DScenicWindowHint.NONE -> null
                    Map3DScenicWindowHint.OCEAN -> "海側"
                    Map3DScenicWindowHint.SUNSET -> "夕日"
                    Map3DScenicWindowHint.OCEAN_AND_SUNSET -> "海と夕日"
                }
                listOfNotNull("${carNumber}号車", sideText, slot.seatCode, faceText, hintText, statusText).joinToString("・")
            }
        }
    }

    // Worked cases & parity lines

    fun line(item: Map3DPassengerWindowSeatCase): String = when (val input = item.input) {
        is Map3DSeatLayoutInput -> {
            val r = layoutProfile(input)
            "${item.id} layout kind=${r.layout.rawValue} fmt=${r.rowFormat.rawValue} " +
                "cars=${r.clampedCarCount} len=${r.clampedCarLengthMm} wid=${r.clampedCarWidthMm} " +
                "gap=${r.clampedCarGapMm} bays=${r.baysPerSide} seats=${r.seatsPerCar} " +
                "total=${r.totalWindowSeats} cols=${r.leftColumnLabel}/${r.rightColumnLabel} " +
                "trainLen=${r.trainLengthMm} across=${r.windowAcrossMm} seatLat=${r.seatLateralOffsetMm} " +
                "clamped=${r.wasInputClamped}"
        }
        is Map3DSeatOccupancyInput -> {
            val m = evaluateOccupancy(input)
            "${item.id} occupancy car=${m.carIndex} travelCar=${m.travelCarIndex} bays=${m.baysPerSide} " +
                "effLoad=${m.effectiveLoadPermille} occ=${m.leftOccupiedCount},${m.rightOccupiedCount} " +
                "vac=${m.leftVacantCount},${m.rightVacantCount} mask=${m.leftOccupiedMaskHex},${m.rightOccupiedMaskHex} " +
                "rec=${m.recommendedVacant.seatCode}"
        }
        is Map3DScenicHintInput -> {
            val r = evaluateScenicHints(input)
            "${item.id} scenic travel=${r.travelLeft.rawValue},${r.travelRight.rawValue} " +
                "car=${r.carLeft.rawValue},${r.carRight.rawValue} rev=${input.isReversed}"
        }
        is Map3DPassengerWindowSeatInput -> {
            val r = resolve(input)
            val p = r.pose
            "${item.id} pose sel=${p.clampedSelection.carIndex}:${p.clampedSelection.bayIndex}:${p.clampedSelection.side.rawValue} " +
                "travelCar=${p.travelCarIndex} winSide=${p.effectiveWindowSide.rawValue} code=${p.seatCode} " +
                "face=${p.facing.rawValue} hint=${p.scenicHint.rawValue} occ=${p.isSelectedOccupied} " +
                "fb=${p.fallbackVacantSelection.bayIndex}:${p.fallbackVacantSelection.side.rawValue} " +
                "rec=${r.carMap.recommendedVacant.seatCode} src=${p.poseSource.rawValue} tun=${p.inTunnel} " +
                "aheadTrain=${p.aheadOfTrainMiddleMm} aheadCar=${p.aheadOfCarCenterMm} across=${p.acrossMm} " +
                "eyeH=${p.eyeHeightMm} lookDown=${p.lookDownDecideg} carHdg=${p.carHeadingDecideg} " +
                "lookHdg=${p.lookHeadingDecideg} locSeat=${p.localSeatMm.longitudinalMm},${p.localSeatMm.lateralMm},${p.localSeatMm.verticalMm} " +
                "wSeat=${p.worldSeatMm.xMm},${p.worldSeatMm.yMm},${p.worldSeatMm.zMm} " +
                "wEye=${p.worldEyeMm.xMm},${p.worldEyeMm.yMm},${p.worldEyeMm.zMm} clamped=${p.wasSelectionClamped}"
        }
    }

    fun allLines(): List<String> = Spec.CASES.map(::line)

    fun mismatches(cases: List<Map3DPassengerWindowSeatCase> = Spec.CASES): List<String> = cases.mapNotNull { item ->
        val computed = line(item)
        if (computed == item.expectedLine) null else "${item.expectedLine} / $computed"
    }

    // Floating-point boundary sanitizers (NaN / ±Infinity / extreme guard)

    private fun roundHalfAwayFromZero(value: Double): Long =
        if (value >= 0.0) floor(value + 0.5).toLong() else ceil(value - 0.5).toLong()

    /** Converts finite metres into clamped integer millimetres; non-finite (`NaN`, `±Inf`) returns [fallbackMm]. */
    fun sanitizeMetresToMm(
        metres: Double,
        fallbackMm: Long,
        minMm: Long = -Spec.MAX_WORLD_COORD_MM,
        maxMm: Long = Spec.MAX_WORLD_COORD_MM,
    ): Long {
        val lo = min(minMm, maxMm)
        val hi = max(minMm, maxMm)
        val safeFallback = min(max(fallbackMm, lo), hi)
        if (!metres.isFinite()) return safeFallback
        val safeMetreLimit = 9_000_000_000_000.0
        if (metres <= -safeMetreLimit) return lo
        if (metres >= safeMetreLimit) return hi
        val scaled = metres * Spec.MM_PER_METRE.toDouble()
        val loBound = max(lo, -9_000_000_000_000_000L).toDouble()
        val hiBound = min(hi, 9_000_000_000_000_000L).toDouble()
        if (scaled <= loBound) return lo
        if (scaled >= hiBound) return hi
        return min(max(roundHalfAwayFromZero(scaled), lo), hi)
    }

    /** Converts finite degrees into decidegrees; non-finite (`NaN`, `±Inf`) returns [fallbackDecideg]. */
    fun sanitizeDegreesToDecideg(degrees: Double, fallbackDecideg: Long = 0L): Long {
        if (!degrees.isFinite()) return fallbackDecideg
        val wrapped = degrees % 360.0
        val scaled = wrapped * 10.0
        if (!scaled.isFinite()) return fallbackDecideg
        return roundHalfAwayFromZero(scaled)
    }

    /** Converts finite ratio in `0..1` into integer permille `0..1000`; non-finite returns `0`. */
    fun sanitizeRatioToPermille(ratio: Double): Long {
        if (!ratio.isFinite()) return 0L
        val clamped = min(max(ratio, 0.0), 1.0)
        return min(max(roundHalfAwayFromZero(clamped * Spec.PERMILLE_SCALE.toDouble()), 0L), Spec.PERMILLE_SCALE)
    }

    /** Sanitizes a 3D car segment given in metres; returns `null` if any coordinate is non-finite or out of bounds. */
    fun sanitizeSegment(
        frontXMetres: Double,
        frontYMetres: Double,
        frontZMetres: Double,
        backXMetres: Double,
        backYMetres: Double,
        backZMetres: Double,
        inTunnel: Boolean,
    ): Map3DCarSegmentMm? {
        val coords = doubleArrayOf(frontXMetres, frontYMetres, frontZMetres, backXMetres, backYMetres, backZMetres)
        val limitMetres = (Spec.MAX_WORLD_COORD_MM / Spec.MM_PER_METRE).toDouble()
        for (value in coords) {
            if (!value.isFinite() || value < -limitMetres || value > limitMetres) return null
        }
        val seg = Map3DCarSegmentMm(
            frontXMm = roundHalfAwayFromZero(frontXMetres * Spec.MM_PER_METRE.toDouble()),
            frontYMm = roundHalfAwayFromZero(frontYMetres * Spec.MM_PER_METRE.toDouble()),
            frontZMm = roundHalfAwayFromZero(frontZMetres * Spec.MM_PER_METRE.toDouble()),
            backXMm = roundHalfAwayFromZero(backXMetres * Spec.MM_PER_METRE.toDouble()),
            backYMm = roundHalfAwayFromZero(backYMetres * Spec.MM_PER_METRE.toDouble()),
            backZMm = roundHalfAwayFromZero(backZMetres * Spec.MM_PER_METRE.toDouble()),
            inTunnel = inTunnel,
        )
        return if (isValidSegment(seg)) seg else null
    }

    /** Converts integer pose output into finite parameters mirroring iOS's `Map3DFollow.Pose.Window`. */
    fun windowPoseFloatParams(pose: Map3DWindowEyePoseOutput): Map3DWindowPoseFloatParams = Map3DWindowPoseFloatParams(
        acrossMetres = pose.acrossMm.toDouble() / Spec.MM_PER_METRE.toDouble(),
        heightMetres = pose.eyeHeightMm.toDouble() / Spec.MM_PER_METRE.toDouble(),
        lookDownRadians = pose.lookDownDecideg.toDouble() * PI / Spec.HALF_CIRCLE_DECIDEG.toDouble(),
        aheadOfTrainMiddleMetres = pose.aheadOfTrainMiddleMm.toDouble() / Spec.MM_PER_METRE.toDouble(),
        aheadOfCarCenterMetres = pose.aheadOfCarCenterMm.toDouble() / Spec.MM_PER_METRE.toDouble(),
        isLeftWindow = pose.effectiveWindowSide == Map3DWindowSide.LEFT,
    )
}
