package io.github.a91453.railwaygame

/**
 * Decision 1727: the fleet's traction power and the regional neutral
 * sections, a port of iOS
 * `Sources/GamePresentation/TractionPowerNeutralSectionAdvisor.swift`
 * (decision 1633) with the rows and rules it runs on,
 * `TractionPowerNeutralSectionSpec.swift` and
 * `TractionPowerNeutralSectionEngine.swift` (decision 1501): the ten supply
 * systems, the boundaries and traction profiles, what keeps a family off a
 * system or a boundary, the metre-by-metre coast with the main breaker open
 * and the slowest entry that gets through, all on whole numbers, and the
 * report's sentences.
 *
 * iOS classifies each train by its real stock set or its type; Android knows
 * neither, so a train comes in as the kind its line is ([TractionTrainKind]),
 * the fallback iOS uses for a train with no type (its performance preset).
 * Pure Kotlin.
 */

enum class CurrentCollector { PANTOGRAPH, THIRD_RAIL_SHOE }

enum class ElectrificationSystem(val raw: String, val volts: Int, val hertz: Int) {
    DC1500_OVERHEAD("dc1500Overhead", 1_500, 0),
    DC750_THIRD_RAIL("dc750ThirdRail", 750, 0),
    DC600_THIRD_RAIL("dc600ThirdRail", 600, 0),
    DC750_LIGHT_RAIL("dc750LightRail", 750, 0),
    DC600_TRAMWAY("dc600Tramway", 600, 0),
    AC20K_50HZ("ac20k50Hz", 20_000, 50),
    AC20K_60HZ("ac20k60Hz", 20_000, 60),
    AC25K_50HZ("ac25k50Hz", 25_000, 50),
    AC25K_60HZ("ac25k60Hz", 25_000, 60),
    NON_ELECTRIFIED("nonElectrified", 0, 0),
    ;

    val isAc: Boolean get() = hertz > 0

    val collector: CurrentCollector?
        get() = when (this) {
            DC750_THIRD_RAIL, DC600_THIRD_RAIL -> CurrentCollector.THIRD_RAIL_SHOE
            NON_ELECTRIFIED -> null
            else -> CurrentCollector.PANTOGRAPH
        }
}

enum class PassageMethod { DRIVER_NOTCH_OFF, AUTOMATIC_ONBOARD, GROUND_SWITCHED_CHANGEOVER, SELF_POWERED_ONLY, NOT_PASSABLE }

/** The running resistance `a + b·v + c·v²/100` in thousandths of a per mille. */
enum class RunningResistance(val a: Int, val b: Int, val c: Int) {
    COMMUTER_EMU(1_600, 20, 25),
    INTERCITY_EMU(1_400, 18, 20),
    METRO(1_800, 25, 30),
    TRAM(2_500, 30, 40),
    HIGH_SPEED(1_000, 12, 6),
    LOCOMOTIVE_HAULED(2_000, 20, 30),
    DIESEL_RAILCAR(1_800, 22, 28),
}

data class TractionBoundarySection(
    val id: String,
    val sideA: ElectrificationSystem,
    val sideB: ElectrificationSystem,
    val passage: PassageMethod,
    val neutralSectionMetres: Int,
    /** Tenths of a per mille, positive uphill from side A. */
    val gradeTenthsPermille: Int,
    val lineSpeedKmh: Int,
    val minimumExitKmh: Int,
)

data class TractionProfile(
    val id: String,
    val systems: Set<ElectrificationSystem>,
    val collectors: Set<CurrentCollector>,
    val selfPowered: Boolean,
    val resistance: RunningResistance,
    val rotatingMassPercent: Int,
    val maxKmh: Int,
    val lengthMetres: Int,
)

/** What keeps a train off a system or a boundary (iOS `TractionBlocker`). */
sealed interface TractionBlocker {
    val code: String

    data object MissingPantograph : TractionBlocker { override val code = "missingPantograph" }
    data object MissingThirdRailShoe : TractionBlocker { override val code = "missingThirdRailShoe" }
    data object MissingAcTransformer : TractionBlocker { override val code = "missingACTransformer" }
    data class UnsupportedFrequency(val hertz: Int) : TractionBlocker { override val code get() = "unsupportedFrequency-$hertz" }
    data class UnsupportedVoltage(val volts: Int) : TractionBlocker { override val code get() = "unsupportedVoltage-$volts" }
    data object NeedsSelfPower : TractionBlocker { override val code = "needsSelfPower" }
    data object BoundaryClosed : TractionBlocker { override val code = "boundaryClosed" }
}

/** How a coasting train leaves a section: its speed (whole km/h, rounded down) and the metre it stalled at. */
data class CoastingResult(val exitKmh: Int, val stalledAtMetre: Int?)

object TractionPowerNeutralSectionSpec {
    val boundaries: List<TractionBoundarySection> = listOf(
        TractionBoundarySection("moji", ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_60HZ, PassageMethod.DRIVER_NOTCH_OFF, 400, 50, 85, 10),
        TractionBoundarySection("toride-fujishiro", ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_50HZ, PassageMethod.DRIVER_NOTCH_OFF, 400, 0, 120, 10),
        TractionBoundarySection("tsuruga-minamiimajo", ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_60HZ, PassageMethod.DRIVER_NOTCH_OFF, 350, 115, 120, 10),
        TractionBoundarySection("fujikawa", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.GROUND_SWITCHED_CHANGEOVER, 0, 0, 285, 0),
        TractionBoundarySection("karuizawa-sakudaira", ElectrificationSystem.AC25K_50HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.GROUND_SWITCHED_CHANGEOVER, 0, 0, 260, 0),
        TractionBoundarySection("tra-shulin", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.DRIVER_NOTCH_OFF, 60, 60, 110, 10),
        TractionBoundarySection("tra-qidu", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.DRIVER_NOTCH_OFF, 60, 80, 90, 10),
        TractionBoundarySection("tra-hsinchu", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.DRIVER_NOTCH_OFF, 60, 0, 130, 10),
        TractionBoundarySection("tra-changhua", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.DRIVER_NOTCH_OFF, 60, 30, 130, 10),
        TractionBoundarySection("tra-xinzuoying", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.DRIVER_NOTCH_OFF, 60, -20, 100, 10),
        TractionBoundarySection("tra-hualien", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.DRIVER_NOTCH_OFF, 60, 100, 110, 10),
        TractionBoundarySection("thsr-hsinchu-miaoli", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.AC25K_60HZ, PassageMethod.AUTOMATIC_ONBOARD, 80, 20, 300, 30),
        TractionBoundarySection("ikoma", ElectrificationSystem.DC750_THIRD_RAIL, ElectrificationSystem.DC1500_OVERHEAD, PassageMethod.NOT_PASSABLE, 0, 0, 0, 0),
        TractionBoundarySection("nagoya-fushimi", ElectrificationSystem.DC600_THIRD_RAIL, ElectrificationSystem.DC1500_OVERHEAD, PassageMethod.NOT_PASSABLE, 0, 0, 0, 0),
        TractionBoundarySection("sandiaoling", ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.NON_ELECTRIFIED, PassageMethod.SELF_POWERED_ONLY, 0, 0, 0, 0),
        TractionBoundarySection("kinosakionsen", ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.NON_ELECTRIFIED, PassageMethod.SELF_POWERED_ONLY, 0, 0, 0, 0),
    )

    private val pantograph = setOf(CurrentCollector.PANTOGRAPH)
    private val shoe = setOf(CurrentCollector.THIRD_RAIL_SHOE)

    val profiles: List<TractionProfile> = listOf(
        TractionProfile("dc1500-emu", setOf(ElectrificationSystem.DC1500_OVERHEAD), pantograph, false, RunningResistance.COMMUTER_EMU, 108, 130, 160),
        TractionProfile("third-rail-750", setOf(ElectrificationSystem.DC750_THIRD_RAIL), shoe, false, RunningResistance.METRO, 110, 95, 190),
        TractionProfile("third-rail-600", setOf(ElectrificationSystem.DC600_THIRD_RAIL), shoe, false, RunningResistance.METRO, 110, 65, 95),
        TractionProfile("light-rail-750", setOf(ElectrificationSystem.DC750_LIGHT_RAIL), pantograph, false, RunningResistance.TRAM, 110, 70, 35),
        TractionProfile("tram-600", setOf(ElectrificationSystem.DC600_TRAMWAY), pantograph, false, RunningResistance.TRAM, 110, 40, 30),
        TractionProfile("acdc-60hz-emu", setOf(ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_60HZ), pantograph, false, RunningResistance.INTERCITY_EMU, 108, 110, 80),
        TractionProfile("acdc-50hz-emu", setOf(ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_50HZ), pantograph, false, RunningResistance.COMMUTER_EMU, 108, 130, 300),
        TractionProfile(
            "triple-current-locomotive",
            setOf(ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_50HZ, ElectrificationSystem.AC20K_60HZ),
            pantograph, false, RunningResistance.LOCOMOTIVE_HAULED, 104, 110, 500,
        ),
        TractionProfile("kyushu-ac60-emu", setOf(ElectrificationSystem.AC20K_60HZ), pantograph, false, RunningResistance.INTERCITY_EMU, 108, 130, 120),
        TractionProfile("shinkansen-60hz", setOf(ElectrificationSystem.AC25K_60HZ), pantograph, false, RunningResistance.HIGH_SPEED, 106, 300, 404),
        TractionProfile(
            "shinkansen-dual-frequency", setOf(ElectrificationSystem.AC25K_50HZ, ElectrificationSystem.AC25K_60HZ),
            pantograph, false, RunningResistance.HIGH_SPEED, 106, 260, 300,
        ),
        TractionProfile("shinkansen-50hz", setOf(ElectrificationSystem.AC25K_50HZ), pantograph, false, RunningResistance.HIGH_SPEED, 106, 320, 253),
        TractionProfile("tra-ac25-emu", setOf(ElectrificationSystem.AC25K_60HZ), pantograph, false, RunningResistance.INTERCITY_EMU, 108, 130, 240),
        TractionProfile("thsr-700t", setOf(ElectrificationSystem.AC25K_60HZ), pantograph, false, RunningResistance.HIGH_SPEED, 106, 300, 304),
        TractionProfile("diesel", emptySet(), emptySet(), true, RunningResistance.DIESEL_RAILCAR, 106, 110, 60),
    )

    fun boundary(id: String): TractionBoundarySection? = boundaries.firstOrNull { it.id == id }

    fun profile(id: String): TractionProfile? = profiles.firstOrNull { it.id == id }
}

/** What a train may do at a boundary (iOS `PassageVerdict`). */
sealed interface PassageVerdict {
    data class Blocked(val blockers: List<TractionBlocker>) : PassageVerdict
    data class OverSpeed(val limitKmh: Int) : PassageVerdict
    data object GroundSwitched : PassageVerdict
    data object SelfPowered : PassageVerdict
    data object PoweredInsideNeutralSection : PassageVerdict
    data class Clear(val exitKmh: Int) : PassageVerdict
    data class AccelerateFirst(val requiredEntryKmh: Int) : PassageVerdict
    data class ProhibitedLowSpeedEntry(val requiredEntryKmh: Int?) : PassageVerdict
}

object TractionPowerNeutralSectionEngine {
    /** Standard gravity in µm/s², the factor of the per-metre step. */
    private const val STEP_FACTOR = 196_133L

    /** The fastest entry the search for a required speed tries. */
    const val SEARCH_CEILING_KMH = 400

    fun blockers(profile: TractionProfile, system: ElectrificationSystem): List<TractionBlocker> {
        if (profile.selfPowered) return emptyList()
        val collector = system.collector ?: return listOf(TractionBlocker.NeedsSelfPower)
        val found = ArrayList<TractionBlocker>()
        if (collector !in profile.collectors) {
            found.add(if (collector == CurrentCollector.PANTOGRAPH) TractionBlocker.MissingPantograph else TractionBlocker.MissingThirdRailShoe)
        }
        if (system !in profile.systems) {
            if (system.isAc) {
                // In the order of the enumeration, as Swift's Set filter is read only for emptiness and voltage.
                val ac = profile.systems.filter { it.isAc }
                when {
                    ac.isEmpty() -> found.add(TractionBlocker.MissingAcTransformer)
                    ac.any { it.volts == system.volts } -> found.add(TractionBlocker.UnsupportedFrequency(system.hertz))
                    else -> found.add(TractionBlocker.UnsupportedVoltage(system.volts))
                }
            } else {
                found.add(TractionBlocker.UnsupportedVoltage(system.volts))
            }
        }
        return found
    }

    fun canRun(profile: TractionProfile, system: ElectrificationSystem): Boolean = blockers(profile, system).isEmpty()

    /** Side A's blockers, then side B's not yet listed, then [TractionBlocker.BoundaryClosed] where no track goes through. */
    fun crossingBlockers(profile: TractionProfile, boundary: TractionBoundarySection): List<TractionBlocker> {
        val found = ArrayList(blockers(profile, boundary.sideA))
        for (blocker in blockers(profile, boundary.sideB)) if (blocker !in found) found.add(blocker)
        if (boundary.passage == PassageMethod.NOT_PASSABLE) found.add(TractionBlocker.BoundaryClosed)
        return found
    }

    /** The floor of the square root of a non-negative number. */
    fun isqrt(value: Long): Long {
        require(value >= 0) { "isqrt of a negative number" }
        if (value < 2) return value
        var x = value
        var y = x / 2 + x % 2
        while (y < x) {
            x = y
            y = (x + value / x) / 2
        }
        return x
    }

    private fun speedSquared(kmh: Int): Long = kmh.toLong() * kmh.toLong() * 25_000_000L / 324L

    private fun kmh(speedSquared: Long): Int = isqrt(speedSquared * 324L / 25_000_000L).toInt()

    /** Coasts `metres` metres from `entryKmh` up `gradeTenthsPermille`, a metre at a time. */
    fun coast(
        entryKmh: Int,
        metres: Int,
        gradeTenthsPermille: Int,
        resistance: RunningResistance,
        rotatingMassPercent: Int,
    ): CoastingResult {
        var v2 = speedSquared(maxOf(0, entryKmh))
        if (metres <= 0) return CoastingResult(maxOf(0, entryKmh), null)
        val divisor = 100L * rotatingMassPercent
        for (metre in 1..metres) {
            val v = kmh(v2).toLong()
            val resistanceMilli = resistance.a.toLong() + resistance.b.toLong() * v + resistance.c.toLong() * v * v / 100L
            val total = gradeTenthsPermille.toLong() * 100L + resistanceMilli
            v2 -= total * STEP_FACTOR / divisor
            if (v2 <= 0) return CoastingResult(0, metre)
        }
        return CoastingResult(kmh(v2), null)
    }

    /** The dead wire and the train's own length: its last pantograph must clear it too. */
    fun coastingMetres(profile: TractionProfile, boundary: TractionBoundarySection): Int =
        boundary.neutralSectionMetres + profile.lengthMetres

    fun grade(boundary: TractionBoundarySection, fromSideA: Boolean): Int =
        if (fromSideA) boundary.gradeTenthsPermille else -boundary.gradeTenthsPermille

    fun passes(profile: TractionProfile, boundary: TractionBoundarySection, grade: Int, entryKmh: Int): Boolean {
        val result = coast(entryKmh, coastingMetres(profile, boundary), grade, profile.resistance, profile.rotatingMassPercent)
        return result.stalledAtMetre == null && result.exitKmh >= boundary.minimumExitKmh
    }

    /** The slowest whole km/h that still gets through, `null` if not even [SEARCH_CEILING_KMH] does. */
    fun minimumEntryKmh(profile: TractionProfile, boundary: TractionBoundarySection, grade: Int): Int? {
        if (!passes(profile, boundary, grade, SEARCH_CEILING_KMH)) return null
        var low = 0
        var high = SEARCH_CEILING_KMH
        while (low < high) {
            val middle = (low + high) / 2
            if (passes(profile, boundary, grade, middle)) high = middle else low = middle + 1
        }
        return low
    }

    fun minimumEntryKmh(profile: TractionProfile, boundary: TractionBoundarySection, fromSideA: Boolean): Int? =
        minimumEntryKmh(profile, boundary, grade(boundary, fromSideA))

    fun entryLimitKmh(profile: TractionProfile, boundary: TractionBoundarySection): Int = minOf(boundary.lineSpeedKmh, profile.maxKmh)

    fun assess(
        profile: TractionProfile,
        boundary: TractionBoundarySection,
        fromSideA: Boolean,
        entryKmh: Int,
        poweredInside: Boolean,
        gradeOverride: Int? = null,
    ): PassageVerdict {
        val blockers = crossingBlockers(profile, boundary)
        if (blockers.isNotEmpty()) return PassageVerdict.Blocked(blockers)
        return when (boundary.passage) {
            PassageMethod.NOT_PASSABLE -> PassageVerdict.Blocked(listOf(TractionBlocker.BoundaryClosed))
            PassageMethod.SELF_POWERED_ONLY -> PassageVerdict.SelfPowered
            PassageMethod.GROUND_SWITCHED_CHANGEOVER, PassageMethod.DRIVER_NOTCH_OFF, PassageMethod.AUTOMATIC_ONBOARD -> {
                if (profile.selfPowered) return PassageVerdict.SelfPowered
                val limit = entryLimitKmh(profile, boundary)
                if (entryKmh > limit) return PassageVerdict.OverSpeed(limit)
                if (boundary.passage == PassageMethod.GROUND_SWITCHED_CHANGEOVER) return PassageVerdict.GroundSwitched
                if (poweredInside) return PassageVerdict.PoweredInsideNeutralSection
                val met = gradeOverride ?: grade(boundary, fromSideA)
                val result = coast(entryKmh, coastingMetres(profile, boundary), met, profile.resistance, profile.rotatingMassPercent)
                if (result.stalledAtMetre == null && result.exitKmh >= boundary.minimumExitKmh) {
                    return PassageVerdict.Clear(result.exitKmh)
                }
                val required = minimumEntryKmh(profile, boundary, met)
                if (required != null && required <= limit) PassageVerdict.AccelerateFirst(required)
                else PassageVerdict.ProhibitedLowSpeedEntry(required)
            }
        }
    }

    /** A verdict's short code, as Python writes it and the reference cases hold it. */
    fun verdictCode(verdict: PassageVerdict): String = when (verdict) {
        is PassageVerdict.Blocked -> "blocked:" + verdict.blockers.joinToString(",") { it.code }
        is PassageVerdict.OverSpeed -> "overspeed:${verdict.limitKmh}"
        PassageVerdict.GroundSwitched -> "groundSwitched"
        PassageVerdict.SelfPowered -> "selfPowered"
        PassageVerdict.PoweredInsideNeutralSection -> "powered"
        is PassageVerdict.Clear -> "clear:${verdict.exitKmh}"
        is PassageVerdict.AccelerateFirst -> "accelerate:${verdict.requiredEntryKmh}"
        is PassageVerdict.ProhibitedLowSpeedEntry -> "prohibited:" + (verdict.requiredEntryKmh?.toString() ?: "none")
    }
}

/** What a train is, as far as its supply goes (iOS's performance-preset fallback). */
enum class TractionTrainKind {
    /** A high-speed train: the region's high-speed supply. */
    HIGH_SPEED,

    /** A metro, light rail or tram train: the region's metro supply. */
    METRO,

    /** A conventional train: the region's conventional supply. */
    LOCAL,

    /** A diesel or steam train: no wire needed. */
    DIESEL,

    /** Nothing known: unclassified. */
    UNKNOWN,
}

/** A train of the fleet. */
data class TractionFleetTrain(
    val trainId: Long,
    /** What the report calls it (its line's name on Android). */
    val name: String,
    val kind: TractionTrainKind,
    val cars: Int,
    /** The whole formation, car ends included, whole metres rounded up. */
    val lengthMetres: Int,
    /** Its top speed, `null` when unknown (the profile's own limit then). */
    val topSpeedKmh: Int? = null,
)

/** The map's region as the supply rules see it (iOS `Region`). */
enum class TractionRegion {
    TAIWAN, KYUSHU, SANYO, KANSAI, CHUBU, HOKURIKU, KANTO, TOHOKU, HOKKAIDO, OTHER;

    val highSpeed: ElectrificationSystem?
        get() = when (this) {
            HOKKAIDO, TOHOKU -> ElectrificationSystem.AC25K_50HZ
            OTHER -> null
            else -> ElectrificationSystem.AC25K_60HZ
        }

    val local: ElectrificationSystem?
        get() = when (this) {
            HOKKAIDO, TOHOKU -> ElectrificationSystem.AC20K_50HZ
            KYUSHU, HOKURIKU -> ElectrificationSystem.AC20K_60HZ
            TAIWAN -> ElectrificationSystem.AC25K_60HZ
            OTHER -> null
            else -> ElectrificationSystem.DC1500_OVERHEAD
        }

    val metro: ElectrificationSystem?
        get() = when (this) {
            TAIWAN, KANSAI -> ElectrificationSystem.DC750_THIRD_RAIL
            CHUBU -> ElectrificationSystem.DC600_THIRD_RAIL
            KYUSHU, KANTO -> ElectrificationSystem.DC1500_OVERHEAD
            else -> null
        }

    fun name(language: AdvisorLanguage): String? = when (this) {
        TAIWAN -> language.pick("Taiwan", "台灣", "台湾")
        KYUSHU -> language.pick("Kyushu and Yamaguchi", "九州與山口", "九州・山口")
        SANYO -> language.pick("Sanyo", "山陽", "山陽")
        KANSAI -> language.pick("Kansai", "關西", "関西")
        CHUBU -> language.pick("Chubu", "中部", "中部")
        HOKURIKU -> language.pick("Hokuriku", "北陸", "北陸")
        KANTO -> language.pick("Kanto", "關東", "関東")
        TOHOKU -> language.pick("Tohoku", "東北", "東北")
        HOKKAIDO -> language.pick("Hokkaido", "北海道", "北海道")
        OTHER -> null
    }

    companion object {
        /**
         * iOS `Region(_:)` from the map's centre in ten-millionths of a
         * degree and its country (`"TW"`, `"JP"`, anything else).
         */
        fun of(latitudeE7: Long, longitudeE7: Long, country: String?): TractionRegion {
            if (latitudeE7 in 215_000_000L..265_000_000L && longitudeE7 in 1_180_000_000L..1_225_000_000L && country == "TW") {
                return TAIWAN
            }
            if (country != "JP") return OTHER
            return when {
                latitudeE7 >= 415_000_000L -> HOKKAIDO
                latitudeE7 >= 370_000_000L && longitudeE7 >= 1_390_000_000L -> TOHOKU
                longitudeE7 >= 1_390_000_000L -> KANTO
                latitudeE7 >= 356_000_000L && longitudeE7 >= 1_360_000_000L -> HOKURIKU
                longitudeE7 >= 1_365_000_000L -> CHUBU
                longitudeE7 >= 1_345_000_000L -> KANSAI
                longitudeE7 >= 1_320_000_000L -> SANYO
                latitudeE7 >= 308_000_000L -> KYUSHU
                else -> OTHER
            }
        }

        /** The Android map regions: none follows Taiwan's rules (as decision 1724's cards do). */
        fun of(region: AdvisorRailRegion?): TractionRegion = when (region) {
            null, AdvisorRailRegion.TAIWAN -> TAIWAN
            AdvisorRailRegion.KYUSHU -> KYUSHU
            AdvisorRailRegion.KANSAI -> KANSAI
            AdvisorRailRegion.HONG_KONG, AdvisorRailRegion.ROVANIEMI -> OTHER
        }
    }
}

object TractionPowerNeutralSectionAdvisor {
    data class Supply(val system: ElectrificationSystem?, val label: String, val count: Int) {
        val id: String get() = system?.raw ?: "unknown"
    }

    data class Crossing(
        val id: String,
        val title: String,
        val supply: String,
        val detail: String?,
        val warning: String?,
        val minimumEntryKmh: Int?,
        val breakerOpenMetres: Int?,
        val blockers: Map<ElectrificationSystem, List<TractionBlocker>>,
    )

    data class Report(
        val heading: String,
        val supplies: List<Supply>,
        val caption: String,
        val crossings: List<Crossing>,
    )

    private data class Example(val id: String, val title: String, val profile: String = "", val series: String = "")

    fun title(language: AdvisorLanguage): String = language.pick(
        "Traction power and neutral sections", "電氣化供電制式與中性區間惰行過相顧問", "電化方式とデッドセクションの惰行ガイド",
    )

    /** iOS `supply(of:key:region:)`'s fallback for a train with no set and no type. */
    fun supply(kind: TractionTrainKind, region: TractionRegion): ElectrificationSystem? = when (kind) {
        TractionTrainKind.HIGH_SPEED -> region.highSpeed
        TractionTrainKind.METRO -> region.metro
        TractionTrainKind.LOCAL -> region.local
        TractionTrainKind.DIESEL -> ElectrificationSystem.NON_ELECTRIFIED
        TractionTrainKind.UNKNOWN -> null
    }

    /** iOS `singleSupplyProfiles`: the profile of every single-system family, the diesel one for no wire. */
    private val singleSupplyProfiles: Map<ElectrificationSystem, TractionProfile> by lazy {
        val result = LinkedHashMap<ElectrificationSystem, TractionProfile>()
        for (profile in TractionPowerNeutralSectionSpec.profiles) {
            if (profile.selfPowered) result[ElectrificationSystem.NON_ELECTRIFIED] = profile
            if (profile.systems.size == 1) result[profile.systems.first()] = profile
        }
        result
    }

    /** The fleet's supplies and the region's crossings, `null` with no train (iOS `report(in:language:)`). */
    fun report(trains: List<TractionFleetTrain>, region: TractionRegion, language: AdvisorLanguage): Report? {
        if (trains.isEmpty()) return null
        val counts = HashMap<ElectrificationSystem, Int>()
        val longest = HashMap<String, TractionFleetTrain>()
        var unknown = 0
        for (train in trains) {
            val system = supply(train.kind, region)
            if (system == null) {
                unknown += 1
                continue
            }
            counts[system] = (counts[system] ?: 0) + 1
            // A formation whose length is not known yet leaves the example on its reference train.
            if (region == TractionRegion.TAIWAN && system == ElectrificationSystem.AC25K_60HZ && train.lengthMetres > 0) {
                val family = if (train.kind == TractionTrainKind.HIGH_SPEED) "thsr-700t" else "tra-ac25-emu"
                val previous = longest[family]
                if (previous != null && previous.lengthMetres >= train.lengthMetres) continue
                longest[family] = train
            }
        }
        val supplies = ArrayList<Supply>()
        for (system in ElectrificationSystem.entries) {
            val count = counts[system] ?: continue
            supplies.add(Supply(system, label(system, language), count))
        }
        if (unknown > 0) supplies.add(Supply(null, language.pick("Unclassified stock", "供電制式不明", "電源方式不明"), unknown))

        val crossings = examples(region, language).mapNotNull { example ->
            val boundary = TractionPowerNeutralSectionSpec.boundary(example.id) ?: return@mapNotNull null
            evaluate(boundary, example, longest[example.profile], supplies, language)
        }
        val caption = if (crossings.isEmpty()) {
            language.pick(
                "No representative power boundary for this map.",
                "這張地圖暫無代表供電交界。",
                "このマップには代表的な電源切替区間のデータがありません。",
            )
        } else {
            language.pick(
                "Regional examples only. Speeds and distances are game estimates.",
                "以下為區域代表案例，速度與距離為遊戲估算值。",
                "この地域の代表例です。速度と距離はゲーム内の試算値です。",
            )
        }
        val heading = language.pick("Estimated fleet power systems", "車隊供電制式估算", "保有車両の電源方式（推定）")
        val regionName = region.name(language)
        return Report(
            heading = if (regionName != null) "$heading · $regionName" else heading,
            supplies = supplies,
            caption = caption,
            crossings = crossings,
        )
    }

    private fun examples(region: TractionRegion, language: AdvisorLanguage): List<Example> {
        val tsuruga = Example(
            "tsuruga-minamiimajo",
            language.pick("Tsuruga → Minami-Imajo AC/DC dead section", "敦賀 → 南今庄交直流死區", "敦賀 → 南今庄 交直デッドセクション"),
            "acdc-60hz-emu", "521",
        )
        val karuizawa = Example(
            "karuizawa-sakudaira",
            language.pick("Karuizawa → Sakudaira frequency change", "輕井澤 → 佐久平異頻切換", "軽井沢 → 佐久平 異周波切替"),
        )
        return when (region) {
            TractionRegion.TAIWAN -> listOf(
                Example("tra-qidu", language.pick("Badu → Qidu phase break", "八堵 → 七堵分相區", "八堵 → 七堵 き電区分"), "tra-ac25-emu", "EMU3000"),
                Example(
                    "thsr-hsinchu-miaoli",
                    language.pick("THSR Hsinchu → Miaoli phase break", "高鐵新竹 → 苗栗分相區", "台湾高鉄 新竹 → 苗栗 き電区分"),
                    "thsr-700t", "700T",
                ),
                Example("sandiaoling", language.pick("Sandiaoling · end of electrification", "三貂嶺・電化終點", "三貂嶺・電化区間終端")),
            )
            TractionRegion.KYUSHU, TractionRegion.SANYO -> listOf(
                Example(
                    "moji",
                    language.pick("Shimonoseki → Moji AC/DC dead section", "下關 → 門司交直流死區", "下関 → 門司 交直デッドセクション"),
                    "acdc-60hz-emu", "415",
                ),
            )
            TractionRegion.KANSAI -> listOf(
                Example("ikoma", language.pick("Ikoma · Keihanna and Nara lines", "生駒・京阪奈線與奈良線", "生駒・けいはんな線と奈良線")),
                tsuruga,
                Example("kinosakionsen", language.pick("Kinosaki Onsen · end of electrification", "城崎溫泉・電化終點", "城崎温泉・電化区間終端")),
            )
            TractionRegion.CHUBU -> listOf(
                Example("nagoya-fushimi", language.pick("Fushimi · Higashiyama and Tsurumai lines", "伏見・東山線與鶴舞線", "伏見・東山線と鶴舞線")),
                Example("fujikawa", language.pick("Fujikawa phase break", "富士川分相區", "富士川 切替セクション")),
            )
            TractionRegion.HOKURIKU -> listOf(tsuruga, karuizawa)
            TractionRegion.KANTO -> listOf(
                Example(
                    "toride-fujishiro",
                    language.pick("Toride → Fujishiro AC/DC dead section", "取手 → 藤代交直流死區", "取手 → 藤代 交直デッドセクション"),
                    "acdc-50hz-emu", "E531",
                ),
                karuizawa,
            )
            TractionRegion.HOKKAIDO, TractionRegion.TOHOKU, TractionRegion.OTHER -> emptyList()
        }
    }

    private fun evaluate(
        boundary: TractionBoundarySection,
        example: Example,
        train: TractionFleetTrain?,
        supplies: List<Supply>,
        language: AdvisorLanguage,
    ): Crossing {
        val a = label(boundary.sideA, language)
        val b = if (boundary.sideB == ElectrificationSystem.NON_ELECTRIFIED) {
            language.pick("No wire", "非電化", "非電化")
        } else {
            label(boundary.sideB, language)
        }
        val supply = if (boundary.sideA == boundary.sideB) a else "$a → $b"
        val blockers = LinkedHashMap<ElectrificationSystem, List<TractionBlocker>>()
        var warnings = ArrayList<String>()
        for (row in supplies) {
            val system = row.system ?: continue
            val profile = singleSupplyProfiles[system] ?: continue
            val reasons = TractionPowerNeutralSectionEngine.crossingBlockers(profile, boundary)
            val first = reasons.firstOrNull() ?: continue
            blockers[system] = reasons
            // A physical separation affects every train, diesels too.
            if (TractionBlocker.BoundaryClosed in reasons) continue
            val reason = reasonText(first, language)
            warnings.add(
                language.pick(
                    "${row.label} × ${row.count} cannot cross · $reason",
                    "${row.label} × ${row.count} 無法直通・$reason",
                    "${row.label}の${row.count}編成は直通不可・$reason",
                ),
            )
        }

        var minimum: Int? = null
        var distance: Int? = null
        val detail: String?
        when (boundary.passage) {
            PassageMethod.NOT_PASSABLE -> {
                detail = null
                warnings = arrayListOf(reasonText(TractionBlocker.BoundaryClosed, language))
            }
            PassageMethod.SELF_POWERED_ONLY -> detail = language.pick(
                "Only self-powered trains can continue.", "僅自帶動力的列車可繼續行駛。", "この先は自力走行できる車両のみ通行できます。",
            )
            PassageMethod.GROUND_SWITCHED_CHANGEOVER -> detail = language.pick(
                "Ground switching · no coasting required", "地面切換・無須惰行", "地上切替・惰行不要",
            )
            PassageMethod.DRIVER_NOTCH_OFF, PassageMethod.AUTOMATIC_ONBOARD -> {
                val method = if (boundary.passage == PassageMethod.AUTOMATIC_ONBOARD) {
                    language.pick("Automatic cut-off", "車上自動斷電", "車上で自動遮断")
                } else {
                    language.pick("Manual cut-off", "司機斷電", "運転士が手動で遮断")
                }
                val base = TractionPowerNeutralSectionSpec.profile(example.profile)
                if (base != null) {
                    val profile = train?.let { formation(base, it) } ?: base
                    val source = train?.let { "${it.name} · ${carsText(it.cars, language)}" }
                        ?: language.pick("Reference train · ${example.series}", "參考車型・${example.series}", "参考車両・${example.series}")
                    val speed = TractionPowerNeutralSectionEngine.minimumEntryKmh(profile, boundary, fromSideA = true)
                    if (speed != null && speed <= TractionPowerNeutralSectionEngine.entryLimitKmh(profile, boundary)) {
                        val metres = TractionPowerNeutralSectionEngine.coastingMetres(profile, boundary)
                        minimum = speed
                        distance = metres
                        val figures = language.pick(
                            "Minimum entry $speed km/h · main breaker open for $metres m",
                            "最低進相速度 $speed km/h・主斷路器斷開距離 $metres m",
                            "最低進入速度 $speed km/h・主遮断器の開放距離 $metres m",
                        )
                        detail = "$source · $method\n$figures"
                    } else {
                        detail = source
                        warnings.add(
                            0,
                            language.pick(
                                "Cannot coast through within the speed limit.", "在速限內無法惰行通過。", "制限速度内では惰行で通過できません。",
                            ),
                        )
                    }
                } else {
                    detail = method
                }
            }
        }
        return Crossing(
            id = boundary.id,
            title = example.title,
            supply = supply,
            detail = detail,
            warning = if (warnings.isEmpty()) null else warnings.joinToString("\n"),
            minimumEntryKmh = minimum,
            breakerOpenMetres = distance,
            blockers = blockers,
        )
    }

    /** iOS `formation(_:train:)`: the family's profile at this train's length and top speed. */
    private fun formation(base: TractionProfile, train: TractionFleetTrain): TractionProfile = base.copy(
        maxKmh = train.topSpeedKmh?.let { minOf(base.maxKmh, it) } ?: base.maxKmh,
        // Android may not know a formation's length yet: the family's own then.
        lengthMetres = if (train.lengthMetres > 0) train.lengthMetres else base.lengthMetres,
    )

    /** iOS `Train.carsText(_:in:)`. */
    fun carsText(cars: Int, language: AdvisorLanguage): String =
        if (cars == 1) language.pick("1 car", "1 節車廂", "1両") else language.pick("$cars cars", "$cars 節車廂", "${cars}両")

    fun label(system: ElectrificationSystem, language: AdvisorLanguage): String = when (system) {
        ElectrificationSystem.AC20K_50HZ, ElectrificationSystem.AC20K_60HZ,
        ElectrificationSystem.AC25K_50HZ, ElectrificationSystem.AC25K_60HZ -> {
            val kv = system.volts / 1_000
            language.pick("AC $kv kV ${system.hertz} Hz", "交流 $kv kV ${system.hertz} Hz", "交流 $kv kV ${system.hertz} Hz")
        }
        ElectrificationSystem.DC750_THIRD_RAIL, ElectrificationSystem.DC600_THIRD_RAIL ->
            language.pick("DC ${system.volts} V third rail", "直流 ${system.volts} V 第三軌", "直流 ${system.volts} V 第三軌条")
        ElectrificationSystem.DC750_LIGHT_RAIL -> language.pick("DC 750 V light rail", "直流 750 V 輕軌", "直流 750 V ライトレール")
        ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.DC600_TRAMWAY ->
            language.pick("DC ${system.volts} V overhead", "直流 ${system.volts} V 架空線", "直流 ${system.volts} V 架空線")
        ElectrificationSystem.NON_ELECTRIFIED ->
            language.pick("Diesel · no wire needed", "柴油動力・可行駛非電化路段", "ディーゼル・非電化区間も走行可")
    }

    fun reasonText(blocker: TractionBlocker, language: AdvisorLanguage): String = when (blocker) {
        TractionBlocker.MissingPantograph -> language.pick("No pantograph", "缺少集電弓", "パンタグラフなし")
        TractionBlocker.MissingThirdRailShoe -> language.pick("No third-rail shoe", "缺少第三軌集電靴", "第三軌条用の集電靴なし")
        TractionBlocker.MissingAcTransformer -> language.pick("No AC transformer", "缺少交流變壓器", "交流用変圧器なし")
        is TractionBlocker.UnsupportedFrequency -> language.pick(
            "Unsupported frequency · ${blocker.hertz} Hz", "不支援 ${blocker.hertz} Hz", "周波数 ${blocker.hertz} Hz に非対応",
        )
        is TractionBlocker.UnsupportedVoltage -> language.pick(
            "Unsupported voltage · ${blocker.volts} V", "不支援 ${blocker.volts} V", "電圧 ${blocker.volts} V に非対応",
        )
        TractionBlocker.NeedsSelfPower -> language.pick("Self power required", "需要自帶動力", "自力走行が必要")
        TractionBlocker.BoundaryClosed -> language.pick(
            "Third rail and overhead lines have no through track here.",
            "此處第三軌與架空線路段無法直通。",
            "ここでは第三軌条と架空線の路線は直通できません。",
        )
    }
}
