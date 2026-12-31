package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of decisions 236, 237, 252, 286, 952 and 986,
 * plus the `TrainPerformance` value type of Stage W1 / decision 33): the
 * built-in train performance catalog of
 * `Sources/GameCore/Railway/TrainPerformanceCatalog.swift` (and its presets,
 * validity and JSON from `RunningCurve.swift`), rule for rule.
 *
 * All 27 built-in rows appear in the exact menu order of iOS's
 * `TrainPerformanceCatalog.builtIn`. No two rows run alike (decision 952).
 * Interop helpers connect with decision 2126's [RollingStockPerformance]
 * (which only holds the 22 presets used by train types).
 *
 * Pure values, exact 64-bit integers. GameCore stays the one authority for a
 * running game; nothing in the app reads this yet. Change iOS first: the tests
 * lock the Swift source.
 */

/**
 * How a train accelerates, brakes and coasts, and how fast it may run
 * (`TrainPerformance`, Stage W1 / decision 33).
 */
internal data class TrainPerformance(
    /** Thousandths of a km/h per second. */
    val acceleration: Long,
    /** Thousandths of a km/h per second. */
    val braking: Long,
    /** Top speed in km/h. */
    val topSpeed: Long,
    /** Alternative acceleration tried when no curve fits with [acceleration]. */
    val alternativeAcceleration: Long? = null,
    /** Alternative braking tried when no curve fits with [braking]. */
    val alternativeBraking: Long? = null,
    /** Optional coasting phase between cruise and braking. */
    val coast: Coast? = null,
) : MultiRegionEncodable {
    /** Coasting between cruising and braking (`TrainPerformance.Coast`). */
    data class Coast(
        /** Thousandths of a km/h per second. */
        val deceleration: Long,
        /** Thousandths of the cruise speed. */
        val speedRatio: Long,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "deceleration" to MultiRegionJson.number(deceleration),
            "speedRatio" to MultiRegionJson.number(speedRatio),
        )

        companion object {
            fun fromJson(json: JsonValue): Coast {
                val members = MultiRegionJsonObject(json)
                return Coast(
                    deceleration = members.long("deceleration"),
                    speedRatio = members.long("speedRatio"),
                )
            }
        }
    }

    /**
     * Whether a train or line may have this performance
     * (`TrainPerformance.isValid`): every rate and top speed in
     * `1..MAXIMUM_RATE`, and any coast slower than braking with speed ratio in
     * `0..<1000`.
     */
    val isValid: Boolean
        get() {
            val range = 1L..MAXIMUM_RATE
            if (acceleration !in range || braking !in range || topSpeed !in range) return false
            if (alternativeAcceleration != null && alternativeAcceleration !in range) return false
            if (alternativeBraking != null && alternativeBraking !in range) return false
            val c = coast ?: return true
            return c.deceleration in range && c.deceleration < braking && c.speedRatio in 0L until 1_000L
        }

    /**
     * Whether this accelerates, brakes and coasts as [HIGH_SPEED] does,
     * whatever its top speed (`TrainPerformance.isHighSpeed`, decision 168).
     */
    val isHighSpeed: Boolean
        get() = copy(topSpeed = HIGH_SPEED.topSpeed) == HIGH_SPEED

    /** Encodes required fields and omits null optional fields (sorted keys). */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "acceleration" to MultiRegionJson.number(acceleration),
        "braking" to MultiRegionJson.number(braking),
        "topSpeed" to MultiRegionJson.number(topSpeed),
        "alternativeAcceleration" to alternativeAcceleration?.let(MultiRegionJson::number),
        "alternativeBraking" to alternativeBraking?.let(MultiRegionJson::number),
        "coast" to coast?.toJson(),
    )

    /** Converts to decision 2126's [RollingStockPerformance]. */
    fun toRollingStockPerformance(): RollingStockPerformance = RollingStockPerformance(
        acceleration = acceleration,
        braking = braking,
        topSpeed = topSpeed,
        alternativeAcceleration = alternativeAcceleration,
        alternativeBraking = alternativeBraking,
        coast = coast?.let { RollingStockPerformance.Coast(it.deceleration, it.speedRatio) },
    )

    companion object {
        /** Largest accepted acceleration, braking, coast deceleration or top speed (`RunningCurve.maximumRate`). */
        const val MAXIMUM_RATE: Long = 1L shl 20

        val STANDARD = TrainPerformance(acceleration = 1_500L, braking = 2_500L, topSpeed = 110L)
        val HIGH_SPEED = TrainPerformance(
            acceleration = 1_400L,
            braking = 1_500L,
            topSpeed = 300L,
            alternativeAcceleration = 2_000L,
            alternativeBraking = 2_700L,
            coast = Coast(deceleration = 450L, speedRatio = 450L),
        )
        val DIESEL_RAILCAR = TrainPerformance(acceleration = 1_500L, braking = 2_448L, topSpeed = 110L)
        val FOREST_RAILWAY = TrainPerformance(acceleration = 700L, braking = 1_100L, topSpeed = 45L)
        val ORDINARY = TrainPerformance(acceleration = 1_300L, braking = 2_400L, topSpeed = 100L)
        val TILTING_TAROKO = TrainPerformance(acceleration = 1_880L, braking = 3_600L, topSpeed = 135L)
        val TILTING_PUYUMA = TrainPerformance(acceleration = 1_840L, braking = 3_600L, topSpeed = 135L)
        val PUSH_PULL = TrainPerformance(acceleration = 1_600L, braking = 2_800L, topSpeed = 130L)
        val EMU3000 = TrainPerformance(acceleration = 2_520L, braking = 3_600L, topSpeed = 135L)
        val DIESEL_EXPRESS = TrainPerformance(acceleration = 500L, braking = 3_000L, topSpeed = 110L)
        val EXPRESS = TrainPerformance(acceleration = 1_800L, braking = 2_900L, topSpeed = 130L)
        val SEMI_EXPRESS = TrainPerformance(acceleration = 1_500L, braking = 2_600L, topSpeed = 120L)
        val LOCAL = TrainPerformance(acceleration = 2_500L, braking = 3_000L, topSpeed = 120L)
        val METRO = TrainPerformance(acceleration = 3_960L, braking = 4_680L, topSpeed = 80L)
        val STEAM = TrainPerformance(acceleration = 400L, braking = 1_200L, topSpeed = 40L)
        val METRO_C381 = TrainPerformance(acceleration = 3_600L, braking = 3_600L, topSpeed = 80L)
        val KEIKYU_NEW1000 = TrainPerformance(acceleration = 3_500L, braking = 4_000L, topSpeed = 120L)
        val EMU800 = TrainPerformance(acceleration = 1_456L, braking = 4_320L, topSpeed = 130L)
        val EMU100 = TrainPerformance(acceleration = 670L, braking = 2_500L, topSpeed = 120L)
        val HAI_FENG = TrainPerformance(acceleration = 2_880L, braking = 2_840L, topSpeed = 110L)
        val E200_CHU_KUANG = TrainPerformance(acceleration = 1_256L, braking = 2_600L, topSpeed = 110L)
        val E500_CHU_KUANG = TrainPerformance(acceleration = 1_657L, braking = 2_600L, topSpeed = 120L)
        val R100_CHU_KUANG = TrainPerformance(acceleration = 583L, braking = 2_600L, topSpeed = 100L)
        val R200_CHU_KUANG = TrainPerformance(acceleration = 920L, braking = 2_600L, topSpeed = 110L)
        val MING_RI = TrainPerformance(acceleration = 2_481L, braking = 2_600L, topSpeed = 110L)
        val FORMOSA_STAR = TrainPerformance(acceleration = 2_182L, braking = 2_600L, topSpeed = 110L)
        val MIDSUMMER_FORMOSA = TrainPerformance(acceleration = 502L, braking = 2_600L, topSpeed = 100L)

        /** Converts from decision 2126's [RollingStockPerformance]. */
        fun fromRollingStockPerformance(performance: RollingStockPerformance): TrainPerformance = TrainPerformance(
            acceleration = performance.acceleration,
            braking = performance.braking,
            topSpeed = performance.topSpeed,
            alternativeAcceleration = performance.alternativeAcceleration,
            alternativeBraking = performance.alternativeBraking,
            coast = performance.coast?.let { Coast(it.deceleration, it.speedRatio) },
        )

        /**
         * Decodes `TrainPerformance` JSON matching Swift's `init(from:)`:
         * explicit `null` for optional keys is rejected, and invalid values
         * are rejected.
         */
        fun fromJson(json: JsonValue): TrainPerformance {
            val members = MultiRegionJsonObject(json)
            val perf = TrainPerformance(
                acceleration = members.long("acceleration"),
                braking = members.long("braking"),
                topSpeed = members.long("topSpeed"),
                alternativeAcceleration = if ("alternativeAcceleration" in members.keys) {
                    members.long("alternativeAcceleration")
                } else {
                    null
                },
                alternativeBraking = if ("alternativeBraking" in members.keys) {
                    members.long("alternativeBraking")
                } else {
                    null
                },
                coast = if ("coast" in members.keys) Coast.fromJson(members.value("coast")) else null,
            )
            if (!perf.isValid) {
                throw MultiRegionDecodingException(
                    "A performance's rates and top speed must be 1 to $MAXIMUM_RATE, with a coast below its braking.",
                )
            }
            return perf
        }

        fun fromJson(text: String): TrainPerformance = fromJson(MultiRegionJson.parse(text))
    }
}

/** One performance the menus offer by name (`TrainPerformanceSpec`, decision 236). */
internal data class TrainPerformanceSpec(
    val code: String,
    val performance: TrainPerformance,
)

/** The built-in performances (`TrainPerformanceCatalog`, decision 236). */
internal object TrainPerformanceCatalog {
    /**
     * Every performance, in the exact order the menus list them
     * (`TrainPerformanceCatalog.builtIn`).
     */
    val builtIn: List<TrainPerformanceSpec> = listOf(
        TrainPerformanceSpec(code = "standard", performance = TrainPerformance.STANDARD),
        TrainPerformanceSpec(code = "metro", performance = TrainPerformance.METRO),
        TrainPerformanceSpec(code = "local", performance = TrainPerformance.LOCAL),
        TrainPerformanceSpec(code = "ordinary", performance = TrainPerformance.ORDINARY),
        TrainPerformanceSpec(code = "semiExpress", performance = TrainPerformance.SEMI_EXPRESS),
        TrainPerformanceSpec(code = "express", performance = TrainPerformance.EXPRESS),
        TrainPerformanceSpec(code = "emu3000", performance = TrainPerformance.EMU3000),
        TrainPerformanceSpec(code = "pushPull", performance = TrainPerformance.PUSH_PULL),
        TrainPerformanceSpec(code = "taroko", performance = TrainPerformance.TILTING_TAROKO),
        TrainPerformanceSpec(code = "puyuma", performance = TrainPerformance.TILTING_PUYUMA),
        TrainPerformanceSpec(code = "dieselExpress", performance = TrainPerformance.DIESEL_EXPRESS),
        TrainPerformanceSpec(code = "dieselRailcar", performance = TrainPerformance.DIESEL_RAILCAR),
        TrainPerformanceSpec(code = "forestRailway", performance = TrainPerformance.FOREST_RAILWAY),
        TrainPerformanceSpec(code = "highSpeed", performance = TrainPerformance.HIGH_SPEED),
        TrainPerformanceSpec(code = "steam", performance = TrainPerformance.STEAM),
        TrainPerformanceSpec(code = "metroC381", performance = TrainPerformance.METRO_C381),
        TrainPerformanceSpec(code = "emu800", performance = TrainPerformance.EMU800),
        TrainPerformanceSpec(code = "emu100", performance = TrainPerformance.EMU100),
        TrainPerformanceSpec(code = "e200ChuKuang", performance = TrainPerformance.E200_CHU_KUANG),
        TrainPerformanceSpec(code = "e500ChuKuang", performance = TrainPerformance.E500_CHU_KUANG),
        TrainPerformanceSpec(code = "r100ChuKuang", performance = TrainPerformance.R100_CHU_KUANG),
        TrainPerformanceSpec(code = "r200ChuKuang", performance = TrainPerformance.R200_CHU_KUANG),
        TrainPerformanceSpec(code = "haiFeng", performance = TrainPerformance.HAI_FENG),
        TrainPerformanceSpec(code = "mingRi", performance = TrainPerformance.MING_RI),
        TrainPerformanceSpec(code = "formosaStar", performance = TrainPerformance.FORMOSA_STAR),
        TrainPerformanceSpec(code = "midsummerFormosa", performance = TrainPerformance.MIDSUMMER_FORMOSA),
        TrainPerformanceSpec(code = "keikyuNew1000", performance = TrainPerformance.KEIKYU_NEW1000),
    )

    /** Each code's row (`TrainPerformanceCatalog.rowByCode`). Fails if a code appears twice. */
    internal val rowByCode: Map<String, Int> = buildMap {
        for ((index, spec) in builtIn.withIndex()) {
            val previous = put(spec.code, index)
            check(previous == null) { "Duplicate train performance code: ${spec.code}" }
        }
    }

    /** The row with [code], or `null` for a code no row has (`TrainPerformanceCatalog.spec(_:)`). */
    fun spec(code: String): TrainPerformanceSpec? = rowByCode[code]?.let { builtIn[it] }
}
