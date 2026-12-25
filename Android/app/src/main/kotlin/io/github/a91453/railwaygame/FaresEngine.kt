package io.github.a91453.railwaygame

/*
 * Decision 2182 (iOS decisions 36 and 499): economy modes, metro fare rules,
 * distance bands, the legacy minimum fare, and the demand-elasticity table. A
 * 1:1 port of GameCore's `Economy/Fares.swift`.
 *
 * Every amount is whole cents of the New Taiwan dollar; no floating point is
 * used. Pure values: GameCore remains the one authority for a world; nothing in
 * the app reads this yet. Where Swift traps on precondition or overflow, this
 * throws [IllegalArgumentException] or [ArithmeticException]. Change iOS first:
 * the tests read the Swift source.
 */

/** Whether the company keeps accounts (iOS `EconomyMode`): `free` builds without fares or running costs, `management` charges both. */
internal enum class EconomyMode(override val rawValue: String) : MultiRegionRawValue {
    FREE("free"),
    MANAGEMENT("management"),
}

/** One step of a distance fare (iOS `FareBand`): trips from [fromMeters] up to (not including) [toMeters] pay [fare]; the last has no end. */
internal data class FareBand(
    val fromMeters: Long,
    val toMeters: Long?,
    val fare: Money,
) : MultiRegionEncodable {
    /** Leaves out `"toMeters"` when open-ended. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "fromMeters" to MultiRegionJson.number(fromMeters),
        "toMeters" to toMeters?.let(MultiRegionJson::number),
        "fare" to fare.toJson(),
    )

    companion object {
        /**
         * Reads a step, scaling [fare] by [scale] (see [MoneyEngine]). One
         * without an end has no `"toMeters"` (an explicit `null` is rejected,
         * matching Swift's `container.contains(.toMeters)`).
         */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): FareBand {
            val members = MultiRegionJsonObject(json)
            return FareBand(
                fromMeters = members.long("fromMeters"),
                toMeters = if ("toMeters" in members.keys) members.long("toMeters") else null,
                fare = MoneyEngine.required(members, "fare", scale),
            )
        }
    }
}

/** How the network's metro trips are priced (iOS `FareRules`): one fare for every trip, or a fare by straight-line distance. */
internal sealed interface FareRules : MultiRegionEncodable {
    data class Flat(val fare: Money) : FareRules

    data class Distance(val bands: List<FareBand>) : FareRules

    /**
     * Whether the engine would take these rules: fares from 0 to
     * [MAXIMUM_FARE]; for distance steps, 1 to [MAXIMUM_BANDS] of them, the
     * first from 0, each starting where the one before ends and ending no
     * earlier than it starts, all within [MAXIMUM_METERS], and only the last
     * without an end.
     */
    val isValid: Boolean
        get() = when (this) {
            is Flat -> fare in Money.ZERO..MAXIMUM_FARE
            is Distance -> {
                if (bands.size !in 1..MAXIMUM_BANDS || bands[0].fromMeters != 0L) {
                    false
                } else {
                    var ok = true
                    for (index in bands.indices) {
                        val band = bands[index]
                        if (band.fare !in Money.ZERO..MAXIMUM_FARE || band.fromMeters !in 0L..MAXIMUM_METERS) {
                            ok = false
                            break
                        }
                        if (index == bands.size - 1) {
                            if (band.toMeters != null) {
                                ok = false
                                break
                            }
                        } else {
                            val to = band.toMeters
                            if (to == null || to < band.fromMeters || to > MAXIMUM_METERS || bands[index + 1].fromMeters != to) {
                                ok = false
                                break
                            }
                        }
                    }
                    ok
                }
            }
        }

    /**
     * The fare of a trip whose straight-line distance is `√squaredDistance`
     * world units (1/64 m): the flat fare, or the step whose
     * `fromMeters <= distance < toMeters`, compared exactly on the squares.
     */
    fun fare(squaredDistance: Long): Money = when (this) {
        is Flat -> fare
        is Distance -> {
            var matched: Money? = null
            for (band in bands) {
                val to = band.toMeters
                if (to == null) {
                    matched = band.fare
                    break
                }
                val limit = Math.multiplyExact(to, WorldCoordinate.UNITS_PER_METRE)
                if (squaredDistance < Math.multiplyExact(limit, limit)) {
                    matched = band.fare
                    break
                }
            }
            matched ?: bands.lastOrNull()?.fare ?: Money.ZERO
        }
    }

    /** Converts to decision 2140's [DayPassFareRules] for interop with [DayPassEngine]. */
    fun toDayPassFareRules(): DayPassFareRules = when (this) {
        is Flat -> DayPassFareRules.Flat(fare)
        is Distance -> DayPassFareRules.Distance(bands.map { DayPassFareBand(it.fromMeters, it.toMeters, it.fare) })
    }

    override fun toJson(): JsonValue = when (this) {
        is Flat -> MultiRegionJson.obj(
            "mode" to MultiRegionJson.text("flat"),
            "fare" to fare.toJson(),
        )
        is Distance -> MultiRegionJson.obj(
            "mode" to MultiRegionJson.text("distance"),
            "bands" to MultiRegionJson.array(bands),
        )
    }

    companion object {
        /** The editor's flat fare: NT$15 (iOS decision 499). */
        val STANDARD_FARE = Money(1_500L)

        /** What trips pay until the player sets fares: [STANDARD_FARE] for any distance. */
        val STANDARD: FareRules = Flat(STANDARD_FARE)

        /** The editor's default distance steps for a city whose baseline is [STANDARD_FARE]: NT$11, 14, 17, 20 and 24. */
        val STANDARD_BANDS: List<FareBand> = listOf(
            FareBand(fromMeters = 0L, toMeters = 6_000L, fare = Money(1_100L)),
            FareBand(fromMeters = 6_000L, toMeters = 12_000L, fare = Money(1_400L)),
            FareBand(fromMeters = 12_000L, toMeters = 22_000L, fare = Money(1_700L)),
            FareBand(fromMeters = 22_000L, toMeters = 32_000L, fare = Money(2_000L)),
            FareBand(fromMeters = 32_000L, toMeters = null, fare = Money(2_400L)),
        )

        /** The most steps the engine takes. */
        const val MAXIMUM_BANDS: Int = 64

        /** The highest fare and distance a rule may name. */
        val MAXIMUM_FARE = Money(3_000_000_000L)
        const val MAXIMUM_METERS: Long = 10_000_000L

        /** The minimum fare charged when a rule's fare is 0 or less: NT$15. */
        val STANDARD_MINIMUM = Money(1_500L)

        /** The default city's fare baseline for demand: NT$2.25. */
        val DEMAND_BASELINE = Money(225L)

        /** Demand multiplier at ratios 0, 0.05, …, 4.7, in thousandths rounded half up. */
        val DEMAND_TABLE: List<Long> = listOf(
            1080L, 1076L, 1072L, 1068L, 1064L, 1060L, 1056L, 1052L, 1048L, 1044L,
            1040L, 1036L, 1032L, 1028L, 1024L, 1020L, 1016L, 1012L, 1008L, 1004L,
            1000L, 987L, 968L, 946L, 921L, 895L, 868L, 840L, 811L, 783L,
            754L, 725L, 697L, 669L, 641L, 614L, 587L, 561L, 536L, 511L,
            487L, 463L, 441L, 419L, 398L, 378L, 358L, 340L, 322L, 305L,
            288L, 272L, 257L, 243L, 229L, 216L, 204L, 192L, 180L, 170L,
            160L, 150L, 141L, 132L, 124L, 116L, 109L, 102L, 96L, 89L,
            84L, 78L, 73L, 68L, 64L, 60L, 56L, 52L, 48L, 45L,
            42L, 37L, 33L, 30L, 26L, 24L, 21L, 19L, 17L, 15L,
            13L, 12L, 10L, 10L, 10L,
        )

        /**
         * [STANDARD_BANDS] for a city whose fare baseline is [baseline]: each
         * fare times `baseline / STANDARD_FARE`, to the nearest whole New
         * Taiwan dollar but never below NT$1.
         */
        fun standardBands(baseline: Money): List<FareBand> {
            require(baseline in Money(1L)..MAXIMUM_FARE) {
                "standardBands(for:) requires a baseline from 1 to maximumFare"
            }
            val stdAmount = STANDARD_FARE.amount
            return STANDARD_BANDS.map { band ->
                val numerator = Math.addExact(
                    Math.multiplyExact(Math.multiplyExact(2L, band.fare.amount), baseline.amount),
                    Math.multiplyExact(stdAmount, 100L),
                )
                val fare = Math.multiplyExact(maxOf(1L, numerator / Math.multiplyExact(stdAmount, 200L)), 100L)
                FareBand(fromMeters = band.fromMeters, toMeters = band.toMeters, fare = Money(fare))
            }
        }

        /** The fare charged for a trip of the rule's fare [fare]: 0 or less is charged as [STANDARD_MINIMUM]. */
        fun charged(fare: Money): Money = if (fare > Money.ZERO) fare else STANDARD_MINIMUM

        /**
         * How much of a pair's demand a fare of [fare] keeps against
         * [baseline], in thousandths: 1,000 for 0 or less, linearly
         * interpolated from [DEMAND_TABLE] at 0.05 ratio steps, floored at 10.
         */
        fun demandFactor(fare: Money, baseline: Money = DEMAND_BASELINE): Long {
            require(baseline > Money.ZERO) { "demandFactor(fare:baseline:) requires a positive baseline" }
            if (fare <= Money.ZERO) return 1_000L
            val ratio = Math.multiplyExact(fare.amount, 1_000L) / baseline.amount
            val index = ratio / 50L
            if (index >= (DEMAND_TABLE.size - 1).toLong()) return DEMAND_TABLE[DEMAND_TABLE.size - 1]
            val into = ratio % 50L
            val lower = DEMAND_TABLE[index.toInt()]
            val upper = DEMAND_TABLE[index.toInt() + 1]
            return Math.addExact(Math.multiplyExact(lower, 50L - into), Math.multiplyExact(upper, into)) / 50L
        }

        /** Reads `{"mode": "flat", "fare"}` or `{"mode": "distance", "bands"}`, rejecting rules [isValid] refuses. */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): FareRules {
            val members = MultiRegionJsonObject(json)
            val mode = members.text("mode")
            val rules: FareRules = when (mode) {
                "flat" -> Flat(MoneyEngine.required(members, "fare", scale))
                "distance" -> Distance(members.list("bands") { FareBand.fromJson(it, scale) })
                else -> throw MultiRegionDecodingException("Unknown fare mode \"$mode\".")
            }
            if (!rules.isValid) {
                throw MultiRegionDecodingException("Fare rules out of range or with gaps.")
            }
            return rules
        }
    }
}
