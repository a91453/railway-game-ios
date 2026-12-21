package io.github.a91453.railwaygame

/**
 * Decision 1732, a port of iOS `StationDwellAdvisor` (decision 1314):
 * what-if estimates for the busiest door at one stop. Independent of service
 * dwell, timetable holds and station waiting capacity. Fixed point, 64-bit
 * integers as Swift's `Int64`; the two power tables are iOS's, value for value.
 */
object StationDwellAdvisor {
    /** The 3.2 m platform in the station scene, expressed in centimetres. */
    const val DEFAULT_WIDTH_CM: Long = 320

    enum class Boarding { SINGLE_SIDE, DUAL_SIDE }

    /** The largest passenger contribution to the single-side baseline. */
    enum class Bottleneck { NONE, ALIGHTING, BOARDING, OPPOSING_FLOW, STANDING }

    data class Comparison(
        /** Single-side boarding at the existing width. */
        val baselineSeconds: Long,
        /** Widening alone, with single-side boarding. */
        val widenedSeconds: Long,
        /** Dual-side boarding alone, at the existing width. */
        val dualSideSeconds: Long,
        /** The proposed width and boarding arrangement together. */
        val proposedSeconds: Long,
        val bottleneck: Bottleneck,
    ) {
        val isAdvisory: Boolean get() = true

        /** Negative when the proposal shortens the stop. */
        val deltaSeconds: Long get() = proposedSeconds - baselineSeconds
    }

    /**
     * Counts are at the same door. Standing riders stay on board past this
     * stop. Use equal widths to try dual-side boarding on its own. Alighting
     * and boarding each accept 0..1,000,000 people. Standing accepts any
     * nonnegative count and contributes up to 40. Widths are in
     * 1..1,000,000 cm. Invalid inputs, narrowing or overflow return `null`.
     */
    fun compare(
        alighting: Long,
        boarding: Long,
        standing: Long,
        baselineWidthCM: Long = DEFAULT_WIDTH_CM,
        proposedWidthCM: Long,
        proposedBoarding: Boarding = Boarding.SINGLE_SIDE,
    ): Comparison? {
        // Bound the lookup arguments before any arithmetic. Even the
        // largest opposing-flow term then fits in 5 × 10^15 microseconds.
        val limit = 1_000_000L
        val a = alighting
        val b = boarding
        val s = standing
        if (a !in 0..limit || b !in 0..limit || s < 0 ||
            baselineWidthCM !in 1..limit || proposedWidthCM !in baselineWidthCM..limit
        ) {
            return null
        }

        val alightingTerm = 19 * power(a, PASSENGER_POWERS) / 10
        val boardingTerm = 14 * power(b, PASSENGER_POWERS) / 10
        val opposing = 5_000 * a * b
        val standingTerm = 7_000 * (a + b) * minOf(s, 40)
        val dual = 10 * SCALE + alightingTerm + boardingTerm + standingTerm
        val single = dual + opposing

        // Width scales the entire dwell. Divide by the actual width's
        // power before rounding to seconds, then clamp each case separately.
        val reference = power(DEFAULT_WIDTH_CM, WIDTH_POWERS)
        val singleScaled = try {
            Math.multiplyExact(single, reference)
        } catch (_: ArithmeticException) {
            return null
        }
        val dualScaled = dual * reference // No larger than singleScaled.
        val baseline = power(baselineWidthCM, WIDTH_POWERS)
        val proposed = power(proposedWidthCM, WIDTH_POWERS)
        fun seconds(scaled: Long, widthPower: Long): Long {
            val rounded = (scaled / widthPower + SCALE / 2) / SCALE
            return minOf(300, maxOf(10, rounded))
        }

        // The same width factor applies to every term. Break ties in
        // formula order so changing the proposal never changes the diagnosis.
        val bottleneck = when (maxOf(maxOf(alightingTerm, boardingTerm), maxOf(opposing, standingTerm))) {
            0L -> Bottleneck.NONE
            alightingTerm -> Bottleneck.ALIGHTING
            boardingTerm -> Bottleneck.BOARDING
            opposing -> Bottleneck.OPPOSING_FLOW
            else -> Bottleneck.STANDING
        }
        val widened = seconds(singleScaled, proposed)
        return Comparison(
            baselineSeconds = seconds(singleScaled, baseline),
            widenedSeconds = widened,
            dualSideSeconds = seconds(dualScaled, baseline),
            proposedSeconds = if (proposedBoarding == Boarding.DUAL_SIDE) seconds(dualScaled, proposed) else widened,
            bottleneck = bottleneck,
        )
    }

    // Tables hold round(n^p × 10^6) for n = 0...128. For a larger n,
    // interpolate between adjacent entries in the upper half of the table,
    // then undo each halving with 2^p from the same table.
    private const val SCALE: Long = 1_000_000

    private fun power(n: Long, table: LongArray): Long {
        var step = 1L
        while (n > (table.size - 1).toLong() * step) step *= 2
        val index = (n / step).toInt()
        val remainder = n % step
        var value = table[index]
        if (remainder > 0) {
            value += ((table[index + 1] - value) * remainder + step / 2) / step
        }
        while (step > 1) {
            value = (value * table[2] + SCALE / 2) / SCALE
            step /= 2
        }
        return value
    }

    // p = 0.7
    private val PASSENGER_POWERS = longArrayOf(
        0, 1_000_000, 1_624_505, 2_157_669, 2_639_016, 3_085_169, 3_505_144, 3_904_529,
        4_287_094, 4_655_537, 5_011_872, 5_357_657, 5_694_123, 6_022_272, 6_342_926, 6_656_775,
        6_964_405, 7_266_315, 7_562_942, 7_854_662, 8_141_811, 8_424_682, 8_703_539, 8_978_618,
        9_250_131, 9_518_270, 9_783_209, 10_045_109, 10_304_113, 10_560_357, 10_813_963, 11_065_045,
        11_313_708, 11_560_051, 11_804_164, 12_046_132, 12_286_035, 12_523_947, 12_759_937, 12_994_071,
        13_226_410, 13_457_014, 13_685_936, 13_913_229, 14_138_941, 14_363_119, 14_585_808, 14_807_049,
        15_026_882, 15_245_345, 15_462_475, 15_678_306, 15_892_870, 16_106_201, 16_318_327, 16_529_278,
        16_739_081, 16_947_764, 17_155_350, 17_361_866, 17_567_335, 17_771_778, 17_975_219, 18_177_677,
        18_379_174, 18_579_728, 18_779_359, 18_978_084, 19_175_921, 19_372_888, 19_569_000, 19_764_273,
        19_958_723, 20_152_364, 20_345_211, 20_537_278, 20_728_578, 20_919_125, 21_108_930, 21_298_007,
        21_486_367, 21_674_022, 21_860_984, 22_047_262, 22_232_869, 22_417_813, 22_602_106, 22_785_758,
        22_968_777, 23_151_173, 23_332_956, 23_514_133, 23_694_714, 23_874_708, 24_054_121, 24_232_963,
        24_411_241, 24_588_963, 24_766_136, 24_942_767, 25_118_864, 25_294_434, 25_469_482, 25_644_017,
        25_818_044, 25_991_570, 26_164_600, 26_337_142, 26_509_200, 26_680_782, 26_851_891, 27_022_535,
        27_192_718, 27_362_446, 27_531_723, 27_700_556, 27_868_949, 28_036_907, 28_204_435, 28_371_538,
        28_538_219, 28_704_485, 28_870_339, 29_035_785, 29_200_829, 29_365_474, 29_529_724, 29_693_583,
        29_857_056,
    )

    // p = 0.4
    private val WIDTH_POWERS = longArrayOf(
        0, 1_000_000, 1_319_508, 1_551_846, 1_741_101, 1_903_654, 2_047_673, 2_177_906,
        2_297_397, 2_408_225, 2_511_886, 2_609_499, 2_701_920, 2_789_827, 2_873_765, 2_954_177,
        3_031_433, 3_105_844, 3_177_672, 3_247_143, 3_314_454, 3_379_774, 3_443_254, 3_505_025,
        3_565_205, 3_623_898, 3_681_199, 3_737_193, 3_791_955, 3_845_557, 3_898_060, 3_949_523,
        4_000_000, 4_049_539, 4_098_185, 4_145_980, 4_192_963, 4_239_169, 4_284_631, 4_329_381,
        4_373_448, 4_416_859, 4_459_639, 4_501_812, 4_543_401, 4_584_426, 4_624_908, 4_664_866,
        4_704_316, 4_743_276, 4_781_762, 4_819_789, 4_857_372, 4_894_523, 4_931_255, 4_967_582,
        5_003_515, 5_039_065, 5_074_242, 5_109_058, 5_143_521, 5_177_641, 5_211_427, 5_244_888,
        5_278_032, 5_310_866, 5_343_399, 5_375_637, 5_407_588, 5_439_258, 5_470_654, 5_501_782,
        5_532_647, 5_563_257, 5_593_617, 5_623_731, 5_653_605, 5_683_244, 5_712_653, 5_741_837,
        5_770_800, 5_799_546, 5_828_080, 5_856_407, 5_884_529, 5_912_451, 5_940_177, 5_967_710,
        5_995_054, 6_022_211, 6_049_187, 6_075_983, 6_102_603, 6_129_050, 6_155_327, 6_181_437,
        6_207_382, 6_233_166, 6_258_791, 6_284_259, 6_309_573, 6_334_736, 6_359_750, 6_384_618,
        6_409_340, 6_433_921, 6_458_361, 6_482_664, 6_506_831, 6_530_863, 6_554_764, 6_578_535,
        6_602_178, 6_625_694, 6_649_086, 6_672_355, 6_695_503, 6_718_531, 6_741_442, 6_764_237,
        6_786_916, 6_809_483, 6_831_938, 6_854_283, 6_876_519, 6_898_648, 6_920_671, 6_942_590,
        6_964_405,
    )
}
