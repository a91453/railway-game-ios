package io.github.a91453.railwaygame

import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// Decision 2108: Android 1:1 pure-Kotlin port of iOS `Map3DMotionBudget.swift`
// (Decisions 417, 445, 460, 1062, 1208, 1244, 1451) and its direct pure-rule
// collaborators (`Map3DStreetDetail`, `Map3DDrawScale`, `Map3DSceneBudget`,
// `Map3DQuality`, `GameSpeed`).
// Reuses Android's existing `Map3DDeviceTier` (`Map3DRideAdaptiveQuality.kt`),
// `DeviceMemoryTier` / `ThermalLevel` (`RuntimeMemoryThermalGuard.kt`),
// `Speed` (`GameSession.kt`), and `AdvisorLanguage` (`AdvisorText.kt`).
// Zero Android/Compose/Filament imports, zero GameCore or save mutations.

/** Simulation clock speed matching iOS `GameCore.GameSpeed` (all 7 speeds). */
internal enum class GameSpeed(
    val rawValue: String,
    val tenthsPerTick: Long,
) {
    PAUSED("paused", 0L),
    X1("x1", 1L),
    X10("x10", 10L),
    X60("x60", 60L),
    NORMAL("normal", 600L),
    DOUBLE("double", 1_200L),
    FAST("fast", 6_000L),
    ;

    companion object {
        /** Bridges Android's `GameSession.Speed` to the full 7-speed contract. */
        fun fromSessionSpeed(speed: Speed): GameSpeed = when (speed) {
            Speed.PAUSED -> PAUSED
            Speed.X1 -> X1
            Speed.X10 -> X10
            Speed.X60 -> X60
            Speed.X600 -> NORMAL
        }
    }
}

/**
 * How much street life a device draws (iOS Decision 259, trimmed in
 * Decision 1208): maximum people and vehicles per frame.
 */
internal enum class Map3DStreetDetail(
    val rawValue: String,
    val people: Int,
    val vehicles: Int,
) {
    OFF("off", 0, 0),
    REDUCED("reduced", 300, 90),
    FULL("full", 700, 180),
    ;

    val lowered: Map3DStreetDetail
        get() = entries[(ordinal - 1).coerceAtLeast(0)]

    companion object {
        /** Mirrors iOS `Map3DStreetLife.mostBuses`. */
        const val MOST_BUSES: Int = 30

        fun forGPUFamily(family: Int): Map3DStreetDetail = when {
            family >= 8 -> FULL
            family >= 5 -> REDUCED
            else -> OFF
        }
    }
}

/**
 * How many of the streets' figures and vehicles a frame draws at most:
 * people, vehicles (including the player's buses), and buses.
 */
internal data class Map3DStreetLimits(
    val people: Int,
    val vehicles: Int,
    val buses: Int,
) {
    /**
     * Decision 1208: halves decorative [people] and [vehicles] when [speed] is
     * `60×` or above while leaving [buses] untouched.
     */
    fun scaledForSpeed(speed: GameSpeed): Map3DStreetLimits =
        if (!trimsStreets(speed)) this else Map3DStreetLimits(people = people / 2, vehicles = vehicles / 2, buses = buses)

    companion object {
        /** Simulation speed from which decorative street crowds halve. */
        val HIGH_SPEED_THRESHOLD: GameSpeed = GameSpeed.X60

        fun from(detail: Map3DStreetDetail): Map3DStreetLimits = Map3DStreetLimits(
            people = detail.people,
            vehicles = detail.vehicles,
            buses = if (detail == Map3DStreetDetail.OFF) 0 else Map3DStreetDetail.MOST_BUSES,
        )

        fun trimsStreets(at: GameSpeed): Boolean =
            at.tenthsPerTick >= HIGH_SPEED_THRESHOLD.tenthsPerTick
    }
}

/** When the 3D map draws fewer pixels than the screen has (mirrors iOS `Map3DDrawScale`). */
internal object Map3DDrawScale {
    const val LOWERED: Double = 2.0
    const val BUDGET: Double = 0.6
    const val MOST_LOWERED_PIXELS: Double = 1_700_000.0

    fun scale(display: Double, lowered: Boolean, points: Double = 0.0): Double {
        if (!lowered) return display
        val byArea = if (points > 0.0) max(1.0, sqrt(MOST_LOWERED_PIXELS / points)) else LOWERED
        return min(display, min(LOWERED, byArea))
    }

    fun isOver(gpuMilliseconds: Double, aim: Double): Boolean =
        aim > 0.0 && gpuMilliseconds > 1_000.0 / aim * BUDGET
}

/** Still-scene triangle budget by device tier (mirrors iOS `Map3DSceneBudget.triangles(tier:)`). */
internal object Map3DSceneBudget {
    fun triangles(tier: Map3DDeviceTier?): Int = when (tier) {
        Map3DDeviceTier.HIGHER -> 2_400_000
        Map3DDeviceTier.STANDARD -> 1_600_000
        Map3DDeviceTier.LOWER, null -> 1_000_000
    }
}

/**
 * The 3D map's look chosen in Settings (mirrors iOS `Map3DQuality`, Decisions
 * 238, 365, 417, 1062).
 */
internal enum class Map3DQuality(val rawValue: String) {
    AUTOMATIC("automatic"),
    SAVING("saving"),
    HIGH("high"),
    OFF("off"),
    ;

    /** Device thermal steps matching iOS `Map3DQuality.Heat`. */
    enum class Heat(val rawValue: String) {
        NOMINAL("nominal"),
        FAIR("fair"),
        SERIOUS("serious"),
        CRITICAL("critical"),
        ;

        companion object {
            /** Bridges Android's `ThermalLevel` to iOS's 4-step thermal ladder. */
            fun fromThermalLevel(level: ThermalLevel): Heat = when (level) {
                ThermalLevel.NONE, ThermalLevel.LIGHT -> NOMINAL
                ThermalLevel.MODERATE -> FAIR
                ThermalLevel.SEVERE -> SERIOUS
                ThermalLevel.CRITICAL, ThermalLevel.EMERGENCY, ThermalLevel.SHUTDOWN -> CRITICAL
            }
        }
    }

    data class Plan(
        val framesPerSecond: Int,
        val fewerPixels: Boolean,
        val lowersWhenOver: Boolean,
    )

    val shows3D: Boolean get() = this != OFF

    val drawn: Map3DQuality get() = if (this == OFF) SAVING else this

    val samplesPerPixel: Int get() = if (drawn == SAVING) 1 else 4

    fun samplesPerPixel(device: Map3DDeviceTier?): Int {
        if (this != AUTOMATIC) return samplesPerPixel
        return if (device == Map3DDeviceTier.HIGHER) 4 else 2
    }

    fun name(language: AdvisorLanguage): String = when (this) {
        AUTOMATIC -> language.pick("Automatic", "自動", "自動")
        SAVING -> language.pick("Battery Saver", "省電", "省電力")
        HIGH -> language.pick("High Quality", "高畫質", "高画質")
        OFF -> language.pick("Off", "關", "オフ")
    }

    fun explanation(language: AdvisorLanguage): String = when (this) {
        AUTOMATIC -> language.pick(
            english = "Adjusts to what this device can do: more while it runs smoothly, a little less when it struggles.",
            chinese = "依手機的能力調整，順的時候畫得多、卡的時候少一點。",
            japanese = "端末の性能に合わせます：なめらかなときは多めに、重いときは少し控えめにします。",
        )
        SAVING -> language.pick(
            english = "30 frames a second, fewer shadows, cars and people: cooler and easier on the battery.",
            chinese = "每秒 30 格、陰影與街景較少，比較不燙、比較省電。",
            japanese = "毎秒30フレーム、影・車・人を減らし、発熱と電池消費を抑えます。",
        )
        HIGH -> language.pick(
            english = "The richest picture; the phone may run hot and use more battery.",
            chinese = "畫面最豐富，手機可能發燙、耗電。",
            japanese = "最も豊かな画面です。端末が熱くなり、電池を多く使うことがあります。",
        )
        OFF -> language.pick(
            english = "Puts the 3D buttons away so the flat map runs smoothly on older devices.",
            chinese = "收起 3D 鈕，舊機型玩 2D 地圖更順。",
            japanese = "3Dボタンをしまい、古い端末でも2D地図をなめらかにします。",
        )
    }

    fun tier(device: Map3DDeviceTier?): Map3DDeviceTier? {
        if (device == null) return null
        return when (this) {
            AUTOMATIC -> device
            SAVING, OFF -> Map3DDeviceTier.LOWER
            HIGH -> Map3DDeviceTier.HIGHER
        }
    }

    fun plan(lowPower: Boolean, heat: Heat): Plan = when (this) {
        AUTOMATIC -> {
            if (lowPower || heat >= Heat.SERIOUS) {
                SAVING.plan(lowPower = lowPower, heat = heat)
            } else {
                Plan(framesPerSecond = 60, fewerPixels = false, lowersWhenOver = true)
            }
        }
        SAVING, OFF -> Plan(framesPerSecond = 30, fewerPixels = true, lowersWhenOver = true)
        HIGH -> Plan(framesPerSecond = 60, fewerPixels = heat >= Heat.CRITICAL, lowersWhenOver = lowPower)
    }

    companion object {
        const val KEY: String = "map3D.quality"
        const val LOWEST_FAMILY_FOR_3D: Int = 7

        fun startingChoice(gpuFamily: Int): Map3DQuality =
            if (gpuFamily >= LOWEST_FAMILY_FOR_3D) AUTOMATIC else OFF

        fun supportedSamples(asked: Int, supports: (Int) -> Boolean): Int =
            listOf(asked, 4, 1).firstOrNull(supports) ?: 1
    }
}

// Extensions on Android's existing `Map3DDeviceTier` (`Map3DRideAdaptiveQuality.kt`)
// and `DeviceMemoryTier` (`RuntimeMemoryThermalGuard.kt`) so the motion budget
// shares the exact same tier enums with zero duplicate types.

internal val DeviceMemoryTier.startsLower: Boolean
    get() = this == DeviceMemoryTier.LOW_RAM_4GB

internal val Map3DDeviceTier.swiftName: String
    get() = when (this) {
        Map3DDeviceTier.LOWER -> "lower"
        Map3DDeviceTier.STANDARD -> "standard"
        Map3DDeviceTier.HIGHER -> "higher"
    }

internal fun Map3DDeviceTier.Companion.forGPUFamily(family: Int): Map3DDeviceTier? = when {
    family >= 9 -> Map3DDeviceTier.HIGHER
    family >= 8 -> Map3DDeviceTier.STANDARD
    family >= 5 -> Map3DDeviceTier.LOWER
    else -> null
}

internal fun Map3DDeviceTier.Companion.isMSeries(name: String): Boolean {
    val prefix = "Apple M"
    if (!name.startsWith(prefix) || name.length <= prefix.length) return false
    return name[prefix.length].isDigit()
}

internal fun Map3DDeviceTier.Companion.forGPU(family: Int, name: String): Map3DDeviceTier? {
    val tier = forGPUFamily(family) ?: return null
    return if (isMSeries(name)) Map3DDeviceTier.entries.getOrNull(tier.ordinal + 1) ?: tier else tier
}

internal val Map3DDeviceTier.streetDetail: Map3DStreetDetail
    get() = if (this == Map3DDeviceTier.LOWER) Map3DStreetDetail.REDUCED else Map3DStreetDetail.FULL

internal val Map3DDeviceTier.triangles: Int
    get() = when (this) {
        Map3DDeviceTier.LOWER -> 250_000
        Map3DDeviceTier.STANDARD -> 600_000
        Map3DDeviceTier.HIGHER -> 1_000_000
    }

internal val Map3DDeviceTier.streetLimits: Map3DStreetLimits
    get() = when (this) {
        Map3DDeviceTier.LOWER -> Map3DStreetLimits(
            people = Map3DStreetDetail.REDUCED.people,
            vehicles = Map3DStreetDetail.REDUCED.vehicles,
            buses = 10,
        )
        Map3DDeviceTier.STANDARD -> Map3DStreetLimits.from(streetDetail)
        Map3DDeviceTier.HIGHER -> Map3DStreetLimits(people = 1_000, vehicles = 280, buses = 45)
    }

internal val Map3DDeviceTier.farModelReach: Float
    get() = if (this == Map3DDeviceTier.HIGHER) 1.5f else 1f

internal val Map3DDeviceTier.boxReach: Float
    get() = if (this == Map3DDeviceTier.HIGHER) 1.25f else 1f

internal fun Map3DDeviceTier.streetShare(at: Map3DLoadStep): Float =
    if (this == Map3DDeviceTier.LOWER && at >= Map3DLoadStep.FEWEST_ON_STREETS) 0f else at.streetShare

/**
 * Decision 417: how far, against the baseline, a train car keeps its own model
 * before its far set's model, and any model before a box.
 */
internal data class Map3DModelReach(
    val farModel: Float = 1f,
    val box: Float = 1f,
) {
    companion object {
        val STANDARD: Map3DModelReach = Map3DModelReach()
    }
}

/**
 * Decision 417: how far a device that cannot keep up has stepped down, in order:
 * fewer on streets, fewest on streets, nearer far models, fewer pixels.
 */
internal enum class Map3DLoadStep(val rawValue: String) {
    FULL("full"),
    FEWER_ON_STREETS("fewerOnStreets"),
    FEWEST_ON_STREETS("fewestOnStreets"),
    NEARER_FAR_MODELS("nearerFarModels"),
    FEWER_PIXELS("fewerPixels"),
    ;

    val streetShare: Float
        get() = when (this) {
            FULL -> 1f
            FEWER_ON_STREETS -> 0.5f
            FEWEST_ON_STREETS, NEARER_FAR_MODELS, FEWER_PIXELS -> 0.2f
        }

    val farModelReach: Float
        get() = if (this >= NEARER_FAR_MODELS) 0.5f else 1f

    val boxReach: Float
        get() = if (this >= NEARER_FAR_MODELS) 0.8f else 1f

    fun reach(on: Map3DDeviceTier?): Map3DModelReach {
        val far = on?.farModelReach ?: 1f
        val box = on?.boxReach ?: 1f
        return if (this >= NEARER_FAR_MODELS) {
            Map3DModelReach(farModel = farModelReach, box = boxReach)
        } else {
            Map3DModelReach(farModel = far, box = box)
        }
    }

    val fewerPixels: Boolean get() = this == FEWER_PIXELS

    val lowered: Map3DLoadStep get() = entries.getOrNull(ordinal + 1) ?: this

    val raised: Map3DLoadStep get() = entries.getOrNull(ordinal - 1) ?: this
}

/**
 * Decision 417: the triangles a frame's moving things may take, and how many
 * of the streets' figures and vehicles it leaves room for.
 */
internal data class Map3DMotionBudget(
    var tier: Map3DDeviceTier?,
    var step: Map3DLoadStep = Map3DLoadStep.FULL,
    var trainTriangles: Int = 0,
    var signalTriangles: Int = 0,
    var simulationSpeed: GameSpeed = GameSpeed.X1,
) {
    /** Decision 445: pedestrian signals draw as long as the streets' people do. */
    val drawsPedestrianSignals: Boolean
        get() = (tier?.streetShare(step) ?: 0f) > 0f

    /**
     * Computes street limits given [routeBuses] player buses to draw: player
     * trains and route buses always come first; street vehicles yield before
     * street people; at least [LEAST_SHARE] of each stays unless the tier's
     * [Map3DDeviceTier.streetShare] is lower.
     *
     * Decision 2330: with no traffic chosen ([Map3DTrafficDensity.NONE]) the
     * player's buses alone; the other densities never move the device's limit,
     * as on iOS, only how many vehicles each road has within it
     * ([Map3DTrafficDensity.places]).
     */
    fun limits(routeBuses: Int = 0, trafficDensity: Map3DTrafficDensity = Map3DTrafficDensity.NORMAL): Map3DStreetLimits {
        val limits = limitsOfDevice(routeBuses)
        return if (trafficDensity == Map3DTrafficDensity.NONE) limits.copy(vehicles = routeBuses, buses = routeBuses) else limits
    }

    private fun limitsOfDevice(routeBuses: Int): Map3DStreetLimits {
        val deviceTier = tier ?: return Map3DStreetLimits(people = 0, vehicles = routeBuses, buses = routeBuses)
        val full = deviceTier.streetLimits.scaledForSpeed(simulationSpeed)
        val streetBuses = max(full.buses - routeBuses, 0)
        val left = (deviceTier.triangles - trainTriangles - signalTriangles - routeBuses * BUS_TRIANGLES).toFloat()
        val vehicles = (full.vehicles * VEHICLE_TRIANGLES + streetBuses * BUS_TRIANGLES).toFloat()
        val people = (full.people * PERSON_TRIANGLES).toFloat()
        fun share(room: Float, cost: Float): Float =
            if (cost > 0f) min(max(room / cost, LEAST_SHARE), 1f) else 1f
        val most = deviceTier.streetShare(step)
        val vehicleShare = min(share(left - people, vehicles), most)
        val peopleShare = min(share(left - LEAST_SHARE * vehicles, people), most)
        fun part(count: Int, share: Float): Int = swiftRoundToInt(count.toFloat() * share)
        return Map3DStreetLimits(
            people = part(full.people, peopleShare),
            vehicles = routeBuses + part(full.vehicles, vehicleShare),
            buses = routeBuses + part(streetBuses, vehicleShare),
        )
    }

    companion object {
        const val PERSON_TRIANGLES: Int = 70
        const val VEHICLE_TRIANGLES: Int = 300
        const val BUS_TRIANGLES: Int = 2_300
        const val LEAST_SHARE: Float = 0.1f

        /**
         * Pure-rule mirror of iOS `Map3DTrains.Frame.triangles(in:)`: sums
         * model triangles (when the pack provides a model at that index) plus
         * box and shadow triangles.
         */
        fun frameTriangles(
            modelTrianglesByIndex: IntArray?,
            instanceModelIndices: IntArray,
            boxTriangles: Int,
            shadowTriangles: Int = 0,
        ): Int {
            var modelled = 0
            if (modelTrianglesByIndex != null) {
                for (index in instanceModelIndices) {
                    if (index in modelTrianglesByIndex.indices) {
                        modelled += modelTrianglesByIndex[index]
                    }
                }
            }
            return modelled + boxTriangles + shadowTriangles
        }

        /** Swift `Float.rounded()` (`.toNearestOrAwayFromZero`). */
        private fun swiftRoundToInt(value: Float): Int =
            if (value >= 0f) {
                val f = floor(value)
                if (value - f >= 0.5f) (f + 1f).toInt() else f.toInt()
            } else {
                val c = ceil(value)
                if (c - value >= 0.5f) (c - 1f).toInt() else c.toInt()
            }
    }
}

/**
 * Decision 417: a rung of the ladder of what moves ([ALL]) plus how the GPU is
 * spared ([drawing]).
 */
internal data class Map3DLoadLevel(
    val tier: Map3DDeviceTier,
    val streets: Map3DLoadStep,
    val drawing: Map3DLoadStep = Map3DLoadStep.FULL,
) {
    val reach: Map3DModelReach get() = drawing.reach(tier)

    val summary: String
        get() = "${tier.swiftName} ${streets.rawValue}${if (drawing == Map3DLoadStep.FULL) "" else " ${drawing.rawValue}"} · moving ${tier.triangles} + scene ${Map3DSceneBudget.triangles(tier)} triangles"

    fun debugLine(lowPower: Boolean): String =
        "${tier.swiftName} ${streets.rawValue}${if (drawing == Map3DLoadStep.FULL) "" else " ${drawing.rawValue}"} · moving ${tier.triangles} + scene ${Map3DSceneBudget.triangles(tier)}${if (lowPower) " · low power" else ""}"

    companion object {
        val ALL: List<Map3DLoadLevel> = listOf(
            Map3DLoadStep.FEWEST_ON_STREETS,
            Map3DLoadStep.FEWER_ON_STREETS,
            Map3DLoadStep.FULL,
        ).map { Map3DLoadLevel(tier = Map3DDeviceTier.LOWER, streets = it) } + listOf(
            Map3DLoadLevel(tier = Map3DDeviceTier.STANDARD, streets = Map3DLoadStep.FULL),
            Map3DLoadLevel(tier = Map3DDeviceTier.HIGHER, streets = Map3DLoadStep.FULL),
        )

        val DRAWING_STEPS: List<Map3DLoadStep> = listOf(
            Map3DLoadStep.FULL,
            Map3DLoadStep.NEARER_FAR_MODELS,
            Map3DLoadStep.FEWER_PIXELS,
        )

        fun top(of: Map3DDeviceTier): Int =
            ALL.indexOf(Map3DLoadLevel(tier = of, streets = Map3DLoadStep.FULL)).coerceAtLeast(0)
    }
}

/**
 * Decision 417: climbs a device up [Map3DLoadLevel] while it keeps up and
 * steps it down while it cannot, measured every half second.
 */
internal class Map3DLoadGovernor(
    top: Int = Map3DLoadLevel.ALL.size - 1,
    start: Int? = null,
) {
    /** A half second's measurement. */
    data class Sample(
        val framesPerSecond: Double,
        val aim: Double,
        val cpuMilliseconds: Double = 0.0,
        val gpuMilliseconds: Double,
        val drawingStreets: Boolean,
    ) {
        val isGPUOver: Boolean
            get() = gpuMilliseconds > 0.0 && Map3DDrawScale.isOver(gpuMilliseconds, aim)

        val isCPUOver: Boolean
            get() = aim > 0.0 && cpuMilliseconds > 1_000.0 / aim * Map3DDrawScale.BUDGET

        val isHeavy: Boolean
            get() = aim > 0.0 && (framesPerSecond < aim * 0.75 || isGPUOver)

        val isLight: Boolean
            get() = aim > 0.0 &&
                framesPerSecond >= aim * 0.92 &&
                gpuMilliseconds < 1_000.0 / aim * Map3DDrawScale.BUDGET * 0.75

        val sparesTheGPUFirst: Boolean
            get() = (isGPUOver && !isCPUOver) || !drawingStreets
    }

    var rung: Int = min(max(start ?: top, 0), top)
        private set

    var drawing: Map3DLoadStep = Map3DLoadStep.FULL
        private set

    val top: Int = top

    var deepest: Map3DLoadStep = Map3DLoadStep.FEWER_PIXELS
        set(value) {
            field = value
            drawing = minOf(drawing, field)
        }

    var highest: Int = Map3DLoadLevel.ALL.size - 1
        set(value) {
            field = value
            rung = min(rung, allowedTop)
        }

    var stepsDownForLoad: Boolean = true

    var raiseWindows: Int = FIRST_RAISE_WINDOWS
        private set

    private var heavy: Int = 0
    private var light: Int = 0
    private var sinceRaise: Int? = null

    val level: Map3DLoadLevel
        get() = Map3DLoadLevel.ALL[rung].copy(drawing = drawing)

    private val allowedTop: Int get() = min(top, highest)

    /**
     * Decision 1451: takes [sample] only when [shouldSample] says so; returns
     * whether the level changed (never while nothing is drawn or throttled).
     */
    fun record(sample: Sample, chunks: Int, framePacingThrottled: Boolean = false): Boolean {
        if (!shouldSample(chunks = chunks, framePacingThrottled = framePacingThrottled)) return false
        return record(sample)
    }

    /** Takes a half second's measurement; returns whether the level changed. */
    fun record(sample: Sample): Boolean {
        val since = sinceRaise
        if (since != null) {
            sinceRaise = if (since + 1 < RELAPSE_WINDOWS) since + 1 else null
        }
        heavy = if (sample.isHeavy) heavy + 1 else 0
        light = if (sample.isLight) light + 1 else 0
        if (stepsDownForLoad && heavy >= HEAVY_WINDOWS && stepDown(sparingTheGPUFirst = sample.sparesTheGPUFirst)) {
            if (sinceRaise != null) {
                raiseWindows = min(raiseWindows * 2, MOST_RAISE_WINDOWS)
            }
            sinceRaise = null
            heavy = 0
            light = 0
            return true
        }
        if (light >= raiseWindows && (drawing > Map3DLoadStep.FULL || rung < allowedTop)) {
            if (drawing > Map3DLoadStep.FULL) {
                drawing = drawingBy(drawing, -1)
            } else {
                rung += 1
            }
            sinceRaise = 0
            heavy = 0
            light = 0
            return true
        }
        return false
    }

    /**
     * Memory runs short: two steps down at once (streets first, then GPU
     * spared), and doubles [raiseWindows] up to [MOST_RAISE_WINDOWS].
     */
    fun relieve() {
        repeat(2) { stepDown(sparingTheGPUFirst = false) }
        raiseWindows = min(raiseWindows * 2, MOST_RAISE_WINDOWS)
        sinceRaise = null
        heavy = 0
        light = 0
    }

    private fun stepDown(sparingTheGPUFirst: Boolean): Boolean {
        val canSpare = drawing < deepest
        val canThin = rung > 0
        if (if (sparingTheGPUFirst) canSpare else !canThin && canSpare) {
            drawing = drawingBy(drawing, 1)
        } else if (canThin) {
            rung -= 1
        } else {
            return false
        }
        return true
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is Map3DLoadGovernor) return false
        return rung == other.rung &&
            drawing == other.drawing &&
            top == other.top &&
            deepest == other.deepest &&
            highest == other.highest &&
            stepsDownForLoad == other.stepsDownForLoad &&
            raiseWindows == other.raiseWindows &&
            heavy == other.heavy &&
            light == other.light &&
            sinceRaise == other.sinceRaise
    }

    override fun hashCode(): Int {
        var result = rung
        result = 31 * result + drawing.hashCode()
        result = 31 * result + top
        result = 31 * result + deepest.hashCode()
        result = 31 * result + highest
        result = 31 * result + stepsDownForLoad.hashCode()
        result = 31 * result + raiseWindows
        result = 31 * result + heavy
        result = 31 * result + light
        result = 31 * result + (sinceRaise ?: -1)
        return result
    }

    override fun toString(): String =
        "Map3DLoadGovernor(rung=$rung, drawing=$drawing, top=$top, deepest=$deepest, highest=$highest, raiseWindows=$raiseWindows)"

    companion object {
        const val HEAVY_WINDOWS: Int = 3
        const val FIRST_RAISE_WINDOWS: Int = 20
        const val MOST_RAISE_WINDOWS: Int = 240
        const val RELAPSE_WINDOWS: Int = 30

        fun start(
            quality: Map3DQuality,
            device: Map3DDeviceTier?,
            remembered: Int? = null,
            memory: DeviceMemoryTier = DeviceMemoryTier.STANDARD,
        ): Int {
            val tier = quality.tier(device) ?: return 0
            val top = Map3DLoadLevel.top(tier)
            if (quality != Map3DQuality.AUTOMATIC) return top
            if (remembered != null) return min(max(remembered, 0), top)
            val base = if (tier == Map3DDeviceTier.LOWER) 0 else top - 1
            return max(base - if (memory.startsLower) 1 else 0, 0)
        }

        fun remembered(stored: String?, quality: Map3DQuality, system: String): Int? {
            val parts = stored?.split('|') ?: return null
            if (parts.size != 3) return null
            if (parts[0] != quality.rawValue || parts[1] != system) return null
            val rung = parts[2].toIntOrNull() ?: return null
            return if (rung in Map3DLoadLevel.ALL.indices) rung else null
        }

        fun remembering(rung: Int, quality: Map3DQuality, system: String): String =
            "${quality.rawValue}|$system|$rung"

        fun report(stored: String?): String? {
            val parts = stored?.split('|') ?: return null
            if (parts.size != 3) return null
            val rung = parts[2].toIntOrNull() ?: return null
            if (rung !in Map3DLoadLevel.ALL.indices) return null
            return "${parts[0]}, ${Map3DLoadLevel.ALL[rung].summary}"
        }

        fun shouldSample(chunks: Int, framePacingThrottled: Boolean = false): Boolean =
            chunks > 0 && !framePacingThrottled

        fun highest(heat: Map3DQuality.Heat): Int =
            if (heat >= Map3DQuality.Heat.CRITICAL) 0 else Map3DLoadLevel.ALL.size - 1

        fun deepest(lowersWhenOver: Boolean): Map3DLoadStep =
            if (lowersWhenOver) Map3DLoadStep.FEWER_PIXELS else Map3DLoadStep.NEARER_FAR_MODELS

        private fun drawingBy(step: Map3DLoadStep, delta: Int): Map3DLoadStep {
            val index = Map3DLoadLevel.DRAWING_STEPS.indexOf(step).coerceAtLeast(0)
            val clamped = min(max(index + delta, 0), Map3DLoadLevel.DRAWING_STEPS.size - 1)
            return Map3DLoadLevel.DRAWING_STEPS[clamped]
        }
    }
}
