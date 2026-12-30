package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DStationsEngine.ChunkKey
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationLine
import io.github.a91453.railwaygame.RealTrainMotionEngine.RailwayOperations
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealServiceDay
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainRun
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainTraffic
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import kotlin.math.abs

/*
 * Decision 2221 (Android 1:1 pure-rule port of
 * `Sources/GamePresentation/Map3DRealTrains.swift`, Swift 6.4.4):
 *
 * - `Map3DRealTrains` formation resolution (`Formation`, `fixedCars`,
 *   `carLength`, `cars`, `variantKey`, `formation` across Taiwan / Hong Kong /
 *   Japan / Finland regional rules), `Track` & `Track.Route`, `Leg`, `Stretch`,
 *   `legs`, `stretches`, `PlayerTrack` (eager + lazy spatial hashing),
 *   `railPoint`, `isInTunnel`, per-frame `add(to:...)` (including sight culling,
 *   passing targets, shadows, model/box emission, per-car tunnel immersion)
 * - `Map3DRealTrains.Laid` (`Segment`, `add`, `index`, `lanes`, `routePoint`,
 *   `across`, `track`)
 * - `Map3DScene.Builder` real track laying (`RealTrainState`, `realTrack`,
 *   `realTracks`, `layRealRun`, `pieces(of:along:)`).
 *
 * Single top-level `internal object`; all new types are nested inside. Uses
 * JDK 17 deterministic APIs (`StrictMath`, `LinkedHashMap`, `LinkedHashSet`).
 * Change Swift first: `Map3DStationsGroundTrainsEnginesTest` locks the Swift
 * source and checks cross-language Swift 6.4.4 golden parity.
 */
internal object Map3DRealTrainsEngine {
    // region Constants

    const val METRE: Double = 64.0
    const val CELL_LENGTH: Double = 4_096.0
    const val RAIL_LIFT: Float = 0.85f
    const val BED_TOP: Float = 3.4f
    const val BED_DROP: Float = 0.35f
    const val CAR_WIDTH: Float = 2.9f
    const val CAR_HEIGHT: Float = 3.65f
    const val CAR_GAP: Float = 0.6f
    const val EMBEDDED_FLUSH_LIFT: Float = 0.015f
    const val RULING_GRADE: Double = 0.025

    /** Sample spacing along real track in metres (`Map3DRealTrains.spacing`). */
    const val SPACING: Double = 8.0

    /** Margin past scene region where lines are laid in metres (`Map3DRealTrains.margin`). */
    const val MARGIN: Double = 400.0

    /** Clearance from bought lines or player tracks in metres (`playerClearance`). */
    const val PLAYER_CLEARANCE: Float = 16f

    /** Overlap clearance from player tracks in metres (`overlap = bedTop`). */
    const val OVERLAP: Float = BED_TOP

    /** Parallel corridor clearance beside player track in metres (`corridor`). */
    const val CORRIDOR: Float = PLAYER_CLEARANCE

    /** Parallel corridor clearance beside player platforms in metres (`stationCorridor`). */
    const val STATION_CORRIDOR: Float = 32f

    /** Cosine threshold (30°) for parallel track detection (`alongCosine`). */
    const val ALONG_COSINE: Float = 0.866f

    /** Real-track lane matching constants (`laneReach`, `laneSpread`, `laneAlong`, `laneStep`). */
    const val LANE_REACH: Float = 30f
    const val LANE_SPREAD: Float = 12f
    const val LANE_ALONG: Float = 0.866f
    const val LANE_STEP: Float = 10f

    /** Two tracks one over the other (`stackAcross`, `stackRise`, `stackAlong`, decision 2418). */
    const val STACK_ACROSS: Float = 1.5f
    const val STACK_RISE: Float = 3f
    const val STACK_ALONG: Float = 0.998f

    /** Systems keeping to the right (`Map3DRealTrains.rightHand`). */
    val RIGHT_HAND: Set<String> = linkedSetOf("mrt", "tymc", "ntdlrt", "ntalrt", "sanying", "krtc", "tmrt", "vr")

    /** Tunnel / viaduct / embankment height thresholds in metres. */
    const val TUNNEL_DEPTH: Float = 3f
    const val VIADUCT_HEIGHT: Float = 4f
    const val EMBANKMENT_HEIGHT: Float = 1.2f

    /** Default car pitch & box length in line km (`carPitch`, `carLength`). */
    const val CAR_PITCH: Double = 0.020
    val CAR_LENGTH: Double = CAR_PITCH - CAR_GAP.toDouble() / 1_000.0

    /** Streaming window length and context in km (`window`, `windowContext`, decision 358). */
    const val WINDOW: Double = 4.0
    const val WINDOW_CONTEXT: Double = 0.5

    /** Spatial grid cell sizes (`PlayerTrack.cell`, `PlayerTrack.Lines.cells`, `Laid.cell`). */
    const val PLAYER_TRACK_CELL: Float = 32f
    const val PLAYER_TRACK_LINES_CELLS: Int = 16
    const val LAID_CELL: Float = 48f

    /** Sight culling constants (`Map3DTrains.Sight`). */
    const val SIGHT_CORNER: Float = 0.3f
    const val SIGHT_SPARE: Float = 100f

    /** Tunnel immersion constants (`Map3DTrainTunnelLighting`). */
    const val PORTAL_RAMP_HALF_SPAN: Float = 6f
    const val PORTAL_SEARCH_RADIUS: Float = 8f
    const val BOUNDARY_SEARCH_STEPS: Int = 8

    /** Default train box colours (`Map3DTrains`). */
    val COLOR_BODY: UInt = rgb(0xF3F4F2u)
    val COLOR_ROOF: UInt = rgb(0xC9CDD1u)

    /** Real systems with embedded street-running surface track (`embeddedRealSystems`). */
    val EMBEDDED_REAL_SYSTEMS: Set<String> = linkedSetOf(
        "kumamotocity",
        "nagasakitram",
        "kagoshimatram",
        "ntdlrt",
        "ntalrt",
        "krtc",
    )

    /** Fixed-car sets whose car count overrides the line formation (`Map3DRealTrains.fixedCars`). */
    val FIXED_CARS: Map<String, Int> = linkedMapOf(
        "kyushu800" to 6,
        "hanshin5700" to 4,
        "kyushu883" to 7,
        "kyushu783" to 4,
        "keihan3000" to 8,
        "keihan13000" to 7,
        "kintetsu9020" to 2,
        "nankai12000" to 4,
        "n700a" to 16,
        "kagoshimaTram9500" to 1,
        "kumamotoTram1200" to 1,
        "nagasakiTram300" to 1,
        "kyushu305" to 6,
    )

    const val EMU900_CARS: Int = 10
    const val EMU700_CARS: Int = 8
    const val WENHU_370_KEY: String = "wenhu370"
    const val WENHU_VAL256_KEY: String = "wenhuVAL256"
    const val TAOYUAN_AIRPORT_1000_KEY: String = "taoyuanAirport1000"
    const val TAOYUAN_AIRPORT_2000_KEY: String = "taoyuanAirport2000"
    const val SANYING_KEY: String = "sanying"
    const val BLUE_TRAIN_MODEL: String = "普通車(專)"

    val DIESEL_BRANCHES: List<String> = listOf("平溪線", "深澳線", "集集線", "內灣線")
    val SR3_REMAINDERS: Set<Int> = linkedSetOf(3, 5, 6)

    val HONG_KONG_CARS: Map<String, Int> = linkedMapOf(
        "AEL" to 8,
        "TCL" to 8,
        "TML" to 8,
        "EAL" to 9,
        "EAL_LMC" to 9,
        "TWL" to 8,
        "ISL" to 8,
        "KTL" to 8,
        "TKL" to 8,
        "TKL_LHP" to 8,
        "SIL" to 3,
        "DRL" to 4,
    )

    val SANYO_KODAMA_RUNS: List<Int> = buildList {
        add(0)
        var r = 2
        while (r < 48) {
            add(r)
            r += 3
        }
        r = 49
        while (r < 98) {
            add(r)
            r += 3
        }
    }

    val SANYO_MIZUHO_SAKURA_RUNS: List<Int> = buildList {
        add(1)
        var r = 3
        while (r < 49) {
            add(r)
            r += 3
        }
        r = 50
        while (r < 98) {
            add(r)
            r += 3
        }
    }

    val HOHI_ASOBOY_RUNS: Set<Int> = linkedSetOf(4, 8)
    val HOHI_KAWASEMI_YAMASEMI_RUNS: Set<Int> = linkedSetOf(11, 15)
    val HOHI_KIHA220_RUNS: Set<Int> = linkedSetOf(0, 1, 5, 6, 10, 17, 18, 19)
    val HOHI_KIHA200_RUNS: Set<Int> = linkedSetOf(12, 16)

    val LIFTED: Point = Point(0f, RAIL_LIFT, 0f)

    private val BY_TYPE: Map<String, String> = linkedMapOf(
        "EMU3000" to "emu3000",
        "HSR" to "highSpeed",
        "A" to "metroC381",
        "B" to "metroC381",
        "C" to "greenTram",
        "L" to "metroC381",
        "D" to "metroC381",
        "APM" to WENHU_370_KEY,
        "TAROKO" to "taroko",
        "PUYUMA" to "puyuma",
        "EMU800" to "emu800",
        "PUSHPULL" to "pushPull",
        "DR3100" to "dieselExpress",
        "DR1000" to "dieselRailcar",
        "C381" to "metroC381",
        "KEIKYU1000" to "keikyu1000",
        "JREAST20" to "metroC381",
        "n700sG" to "n700s",
        "n700sGFar" to "n700s",
        "highSpeedFar" to "highSpeed",
    )

    // endregion

    // region Swift-exact numeric helpers

    internal fun rgb(hex: UInt): UInt {
        val red = (hex shr 16) and 0xFFu
        val green = (hex shr 8) and 0xFFu
        val blue = hex and 0xFFu
        return red or (green shl 8) or (blue shl 16) or (0xFFu shl 24)
    }

    internal fun sqrtf(x: Float): Float = StrictMath.sqrt(x.toDouble()).toFloat()

    internal fun swiftMin(x: Float, y: Float): Float = if (y < x) y else x

    internal fun swiftMax(x: Float, y: Float): Float = if (y >= x) y else x

    internal fun swiftMin(x: Double, y: Double): Double = if (y < x) y else x

    internal fun swiftMax(x: Double, y: Double): Double = if (y >= x) y else x

    internal fun swiftFloorInt(value: Double): Int = StrictMath.floor(value).toInt()

    internal fun swiftCeilInt(value: Double): Int = StrictMath.ceil(value).toInt()

    internal fun swiftTruncatingRemainder(x: Double, y: Double): Double = x % y

    // endregion

    // region Formation & train set variant rules

    data class Formation(
        val key: String,
        val cars: Int,
        val alternate: String? = null,
        val runs: Map<Int, Formation> = emptyMap(),
        val runsFollowTrainNumber: Boolean = false,
    )

    data class LaidCar(
        val start: Double,
        val length: Double,
        val model: Int?,
    )

    data class ModelCarLayout(
        val model: Int,
        val length: Float,
        val gap: Float,
    )

    data class ModelBounds(
        val minX: Float,
        val maxX: Float,
    ) {
        val length: Float get() = maxX - minX
    }

    enum class ModelReach { STANDARD, FAR }

    interface ModelPack {
        val locked: Set<String> get() = emptySet()
        fun hasModels(forType: String): Boolean = false
        fun touches(forType: String, count: Int): Boolean = false
        fun layout(forType: String, count: Int): List<ModelCarLayout>? = null
        fun modelIndex(forType: String, carIndex: Int, count: Int): Int? = null
        fun model(near: Int, forType: String, count: Int, distance: Float, reach: ModelReach): Int? = near
        fun isTurned(forType: String, carIndex: Int, count: Int): Boolean = count > 1 && carIndex == count - 1
        fun modelBounds(index: Int): ModelBounds = ModelBounds(-10f, 10f)
    }

    /** Exact port of `Map3DRealTrains.carLength(of:hasModels:models:)`. */
    fun carLength(formation: Formation, hasModels: Boolean, models: ModelPack?): Double =
        if (hasModels && models != null && models.touches(formation.key, formation.cars)) CAR_PITCH else CAR_LENGTH

    /** Exact port of `Map3DRealTrains.cars(of:hasModels:models:)`. */
    fun cars(formation: Formation, hasModels: Boolean, models: ModelPack?): Pair<List<LaidCar>, Double> {
        val laid = if (hasModels && models != null) models.layout(formation.key, formation.cars) else null
        if (laid != null && laid.isNotEmpty()) {
            val out = ArrayList<LaidCar>(laid.size)
            var start = 0.0
            for (car in laid) {
                val len = car.length.toDouble() / 1_000.0
                out.add(LaidCar(start, len, car.model))
                start += len + car.gap.toDouble() / 1_000.0
            }
            return out to start
        }
        val length = carLength(formation, hasModels, models)
        val out = List(formation.cars) { LaidCar(it.toDouble() * CAR_PITCH, length, null) }
        return out to (formation.cars.toDouble() * CAR_PITCH)
    }

    /** Exact port of `Map3DRealTrains.isPushed(_:km:way:)` (decision 2463). */
    fun isPushed(line: RealTrainTraffic.Line, km: Double, way: Double): Boolean =
        line.system == RealForestRailwayEngine.SYSTEM && RealForestRailwayEngine.isPushed(line.line, km, way)

    /** Exact port of `Map3DRealTrains.lastFirst(_:)` (decision 2463). */
    fun lastFirst(cars: List<LaidCar>): List<LaidCar> {
        val end = cars.lastOrNull()?.let { it.start + it.length } ?: 0.0
        return cars.reversed().map { LaidCar(end - it.start - it.length, it.length, it.model) }
    }

    /** Exact port of `Map3DTrainSet.number(ofRealTrain:)`. */
    fun numberOfRealTrain(key: String): Int {
        var i = key.length
        while (i > 0 && Character.isDigit(key[i - 1])) i -= 1
        if (i == key.length) return 0
        return key.substring(i).toLongOrNull()?.toInt() ?: 0
    }

    /** Exact port of `Map3DTrainSet.localTrain(number:)`. */
    fun localTrain(number: Int): String {
        val share = ((number % 20 + 20) % 20) * 7 % 20
        return when {
            share < 8 -> "emu900"
            share < 13 -> "emu500"
            share < 17 -> "emu800"
            else -> "emu700"
        }
    }

    /** Exact port of `Map3DTrainSet.taipeiMetro(number:)`. */
    fun taipeiMetro(number: Int): String {
        val share = ((number % 20 + 20) % 20) * 7 % 20
        return when {
            share < 8 -> "metroC371"
            share < 14 -> "metroC381"
            else -> "metroC341"
        }
    }

    /** Exact port of `Map3DTrainSet.kaohsiungLightRail(number:)`. */
    fun kaohsiungLightRail(number: Int): String {
        val share = ((number % 8 + 8) % 8) * 3 % 8
        return if (share < 3) "klrtCAF" else "klrtCitadis"
    }

    /** Exact port of `Map3DTrainSet.wenhuLine(number:)`. */
    fun wenhuLine(number: Int): String =
        if ((number % 3 + 3) % 3 == 0) WENHU_VAL256_KEY else WENHU_370_KEY

    /** Exact port of `Map3DNagasakiTram.unit(number:).key`. */
    fun nagasakiTramKey(number: Int): String = when (((number % 4) + 4) % 4) {
        0 -> "nagasakiTram3000"
        3 -> "nagasakiTram6000"
        else -> "nagasakiTram5000"
    }

    /** Exact port of `Map3DKagoshimaTram.unit(number:).key`. */
    fun kagoshimaTramKey(number: Int): String = when (((number % 4) + 4) % 4) {
        1 -> "kagoshimaTram7000"
        3 -> "kagoshimaTram7500"
        else -> "kagoshimaTram1000"
    }

    /** Exact port of `Map3DTrainSet.variant(of:number:locked:)`. */
    fun trainSetVariant(key: String, number: Int, locked: Set<String> = emptySet()): String {
        val canonical = BY_TYPE[key] ?: key
        return when {
            canonical == "metroC381" && (key != "L" || "fourCarMetro" in locked) -> taipeiMetro(number)
            canonical == "highSpeed" && key != "highSpeed" && number % 2 != 0 && "n700s" !in locked -> "n700st"
            canonical == "emu800" -> localTrain(number)
            canonical == "klrtCitadis" -> kaohsiungLightRail(number)
            canonical == WENHU_370_KEY -> wenhuLine(number)
            canonical == "nagasakiTram5000" -> nagasakiTramKey(number)
            canonical == "kagoshimaTram1000" -> kagoshimaTramKey(number)
            canonical == "pushPull" && "pushPullE1000" !in locked -> "pushPullE1000"
            else -> key
        }
    }

    /** Exact port of `Map3DRealTrains.variantKey(system:key:number:locked:)`. */
    fun variantKey(system: String, key: String, number: Int, locked: Set<String> = emptySet()): String {
        if (key == WENHU_370_KEY) return wenhuLine(number)
        return if (system == "trtc") key else trainSetVariant(key, number, locked)
    }

    /** Exact port of `Map3DRealTrains.formation(of:system:number:locked:)`. */
    fun formation(line: Formation, system: String, number: Int, locked: Set<String> = emptySet()): Formation {
        val own = line.runs[number]
        if (own != null) return own
        val key = if (line.alternate != null) {
            if (number % 2 != 0) line.alternate else line.key
        } else {
            variantKey(system, line.key, number, locked)
        }
        val cars = when (key) {
            "emu900" -> EMU900_CARS
            "emu700" -> EMU700_CARS
            else -> FIXED_CARS[key] ?: line.cars
        }
        return Formation(key = key, cars = cars)
    }

    /** Exact port of `Map3DRealTrains.formation(of:system:place:train:locked:)`. */
    fun formation(
        line: Formation,
        system: String,
        place: String,
        train: String? = null,
        locked: Set<String> = emptySet(),
    ): Formation {
        if (system == "vr" && train != null) return finlandTrain(train)
        val number = numberOfRealTrain(place)
        if (system == "tymc" && RealTrainTraffic.isExpress(place)) {
            return Formation(key = TAOYUAN_AIRPORT_2000_KEY, cars = 5)
        }
        if (system == "tra") {
            val model = RealTrainTraffic.traModel(place)
            if (model != null) {
                val own = traFormation(model)
                if (own != null) return formation(own, system, number, locked)
            }
        }
        return formation(line, system, number, locked)
    }

    /** Exact port of `Map3DRealTrains.formation(system:line:)`. */
    fun formation(system: String, line: OperationLine): Formation = formation(system, line.id, line.name)

    /** Exact port of `Map3DRealTrains.formation(system:id:name:)`. */
    fun formation(system: String, id: String, name: String): Formation =
        taiwanFormation(system, id, name)
            ?: hongKongFormation(system, id)
            ?: japanFormation(system, id)
            ?: finlandFormation(system)
            ?: Formation(key = "", cars = 3)

    /** Exact port of `Map3DRealTrains.taiwanFormation(system:id:name:)`. */
    fun taiwanFormation(system: String, id: String, name: String): Formation? = when (system) {
        "thsr", "thsr_sched" -> Formation("highSpeed", 12)
        "tra" -> if (DIESEL_BRANCHES.any { name.startsWith(it) }) Formation("dieselRailcar", 3) else Formation("emu800", 8)
        "trtc" -> when (id) {
            "BR" -> Formation(WENHU_370_KEY, 4)
            "Y" -> Formation("circular610", 4)
            "R_XBT", "G_XBT" -> Formation("metroC371", 3)
            "BL" -> Formation("metroC341", 6)
            "R" -> Formation("metroC381", 6)
            "G" -> Formation("metroC381", 6, alternate = "metroC371")
            else -> Formation("metroC371", 6)
        }
        "krtc" -> if (id == "C") Formation("klrtCitadis", 2) else Formation("kaohsiung", 3)
        "tymc" -> Formation(TAOYUAN_AIRPORT_1000_KEY, 4)
        "tmrt" -> Formation("taichungGreen", 2)
        "sanying" -> Formation(SANYING_KEY, 2)
        "ntdlrt" -> Formation("danhaiLRT", 2)
        "ntalrt" -> Formation("ankengLRT", 2)
        // Decision 2450: the main line's (and the bought line's) odd-numbered trains are the new Evi.
        "afr" -> Formation("ALISHAN", 6, alternate = if (id == "AFR_MAIN" || id == "AFR_ALISHAN") "alishanEvi" else null)
        else -> null
    }

    /** Exact port of `Map3DRealTrains.traFormation(model:)`. */
    fun traFormation(model: String): Formation? = when {
        model == BLUE_TRAIN_MODEL -> Formation("BLUE", 6)
        model.startsWith("自強(3000") || model == "110K" || model == "110M" -> Formation("emu3000", 12)
        model.contains("(太,") -> Formation("taroko", 8)
        model.contains("(普,") -> Formation("puyuma", 8)
        model.contains("(PP") -> Formation("pushPull", 14)
        model.contains("(D31") -> Formation("dieselExpress", 3)
        model.contains("莒光") || model.contains("普通車") -> Formation("E200CK", 9)
        else -> null
    }

    /** Exact port of `Map3DRealTrains.hongKongFormation(system:id:name:)`. */
    fun hongKongFormation(system: String, id: String): Formation? {
        if (system != "hkmtr") return null
        return when (id) {
            "AEL" -> Formation("mtrAirportExpress", 8)
            "TCL" -> Formation("mtrTungChung", 8)
            "TWL", "ISL", "KTL", "TKL", "TKL_LHP" -> Formation("mtrUrbanLine", 8)
            "TML" -> Formation("mtrTuenMaLine", 8)
            "EAL", "EAL_LMC" -> Formation("mtrEastRailLine", 9)
            "SIL" -> Formation("mtrSouthIslandLine", 3)
            "DRL" -> Formation("mtrDisneylandLine", 4)
            else -> Formation("metroGeneric", HONG_KONG_CARS[id] ?: 8)
        }
    }

    /** Exact port of `Map3DRealTrains.japanFormation(system:id:name:)`. */
    fun japanFormation(system: String, id: String): Formation? {
        fun everyFourth(limit: Int, form: Formation): Map<Int, Formation> {
            val map = LinkedHashMap<Int, Formation>()
            var run = 2
            while (run < limit) {
                map[run] = form
                run += 4
            }
            return map
        }
        return when (system) {
            "fksubway" -> when (id) {
                "K" -> Formation("fukuokaAirportLine", 6, alternate = "kyushu305")
                "H" -> Formation("fukuokaAirportLine", 6)
                "N" -> Formation("fukuokaNanakumaLine", 4)
                else -> Formation("", 3)
            }
            "kyushushinkansen" -> when (id) {
                "NK" -> Formation("n700sKamome", 6)
                "THROUGH" -> Formation("kyushuN700", 8)
                else -> Formation("kyushuN700", 8, alternate = "kyushu800")
            }
            "jrkyushu" -> when (id) {
                "HH" -> {
                    val asoboy = Formation("kyushuAsoboy", 4)
                    val kawasemi = Formation("kyushuKawasemiYamasemi", 2)
                    val kiha220 = Formation("kyushuKiha220", 1)
                    val kiha200 = Formation("kyushuKiha200", 2)
                    val runs = LinkedHashMap<Int, Formation>()
                    for (r in HOHI_ASOBOY_RUNS) runs[r] = asoboy
                    for (r in HOHI_KAWASEMI_YAMASEMI_RUNS) runs[r] = kawasemi
                    for (r in HOHI_KIHA220_RUNS) runs[r] = kiha220
                    for (r in HOHI_KIHA200_RUNS) runs[r] = kiha200
                    Formation("kyushuKiha185", 2, runs = runs)
                }
                "NS" -> Formation("kyushu787", 4, alternate = "kyushu783")
                "NP" -> Formation("kyushu885", 6, alternate = "kyushu883")
                else -> Formation("kyushu885", 6, alternate = "kyushu787")
            }
            "sanyoshinkansen" -> {
                val kyushuN700 = Formation("kyushuN700", 8)
                val series500 = Formation("shinkansen500", 8)
                val runs = LinkedHashMap<Int, Formation>()
                when (id) {
                    "SYK" -> {
                        var run = 2
                        while (run < 282) {
                            runs[run] = kyushuN700
                            run += 8
                        }
                        run = 6
                        while (run < 282) {
                            runs[run] = series500
                            run += 16
                        }
                    }
                    "SY" -> {
                        for (run in SANYO_KODAMA_RUNS) runs[run] = series500
                        for (run in SANYO_MIZUHO_SAKURA_RUNS) runs[run] = kyushuN700
                    }
                }
                Formation("n700s", 16, alternate = "n700a", runs = runs)
            }
            "tokaidoshinkansen" -> Formation("n700s", 16, alternate = "n700a")
            "kumamotocity" -> Formation("kumamotoTram", 1, alternate = "kumamotoTram1200")
            "nagasakitram" -> Formation("nagasakiTram5000", 1, runs = everyFourth(300, Formation("nagasakiTram300", 1)), runsFollowTrainNumber = true)
            "kagoshimatram" -> Formation("kagoshimaTram1000", 1, runs = everyFourth(300, Formation("kagoshimaTram9500", 1)), runsFollowTrainNumber = true)
            "kitakyushumonorail" -> Formation("MONORAIL", 4)
            "jrwest" -> when (id) {
                "A", "R", "S" -> Formation("jrWest223", 8, alternate = "jrWest225")
                "O" -> Formation("jrWest323", 8)
                "HRK" -> Formation("jrWest281", 6, alternate = "jrWest271")
                "G", "H", "HZ" -> Formation("jrWest321", 7, alternate = "jrWest207")
                else -> null
            }
            "hanshin" -> when (id) {
                "HS" -> Formation("hanshin1000", 6, alternate = "hanshin5700", runs = everyFourth(300, Formation("hanshin8000", 6)), runsFollowTrainNumber = true)
                "HSN" -> Formation("hanshin1000", 6, alternate = "kintetsu5820", runs = everyFourth(300, Formation("kintetsu9020", 2)), runsFollowTrainNumber = true)
                else -> null
            }
            "kintetsu" -> if (id == "A") {
                Formation("kintetsu5820", 6, alternate = "kintetsu9020", runs = everyFourth(300, Formation("kintetsu8A", 4)), runsFollowTrainNumber = true)
            } else {
                null
            }
            "keihan" -> when (id) {
                "KH" -> Formation("keihan8000", 8, alternate = "keihan13000", runs = everyFourth(500, Formation("keihan3000", 8)), runsFollowTrainNumber = true)
                "KHN" -> Formation("keihan3000", 8, alternate = "keihan13000")
                else -> null
            }
            "nankai" -> when (id) {
                "NK" -> Formation("nankai8300", 4, alternate = "nankai12000")
                "NKA" -> Formation("nankai50000", 6)
                else -> null
            }
            "hankyu" -> when (id) {
                "HK" -> Formation("hankyu2300", 8, alternate = "hankyu1300")
                "HKKB" -> Formation("hankyu1000", 8, alternate = "hankyu8000")
                "HKTB" -> Formation("hankyu1000", 8, alternate = "hankyu9000")
                else -> null
            }
            "osakametro" -> when (id) {
                "M" -> Formation("osakaMetro30000", 10, alternate = "kitaOsaka9000")
                "C" -> Formation("osakaMetro400", 6, alternate = "osakaMetro20", runs = everyFourth(300, Formation("osakaMetro30000A", 6)), runsFollowTrainNumber = true)
                "K" -> Formation("osakaMetro66", 8, alternate = "hankyu1300")
                "T" -> Formation("osakaMetro22", 6)
                "Y" -> Formation("osakaMetro23", 6)
                "S" -> Formation("osakaMetro25", 4)
                else -> null
            }
            "kyotosubway" -> if (id == "K") Formation("kyotoSubway20", 6) else null
            "kitaosaka" -> if (id == "NB") {
                Formation("kitaOsaka9000", 10, alternate = "osakaMetro30000", runs = everyFourth(300, Formation("kitaOsaka8000", 10)), runsFollowTrainNumber = true)
            } else {
                null
            }
            else -> null
        }
    }

    /** Exact port of `Map3DRealTrains.finlandFormation(system:id:name:)`. */
    fun finlandFormation(system: String): Formation? =
        if (system == "vr") Formation("finlandIntercity", 7) else null

    /** Exact port of `Map3DRealTrains.finland(train:)`. */
    fun finlandTrain(train: String): Formation {
        val sr3 = (numberOfRealTrain(train) % 8) in SR3_REMAINDERS
        val night = train.startsWith("PYO")
        val key = if (night) {
            if (sr3) "finlandNightSr3" else "finlandNight"
        } else {
            if (sr3) "finlandIntercitySr3" else "finlandIntercity"
        }
        return Formation(key = key, cars = 7)
    }

    // endregion

    // region Track, Route, Leg, Stretch, WorldPath & PlayerTrack

    data class RouteSample(val point: Point, val shown: Boolean, val isTunnel: Boolean)

    class Route(
        val start: Int,
        val points: List<Point?>,
        val shown: List<Boolean>,
        val tunnels: List<Boolean> = List(points.size) { false },
    ) {
        fun at(sample: Int): RouteSample? {
            val index = sample - start
            if (index < 0 || index >= points.size) return null
            val point = points[index] ?: return null
            return RouteSample(point, shown[index], tunnels[index])
        }
    }

    /** Exact port of `Map3DRealTrains.Track`. */
    class Track(
        val km: List<Double>,
        val lanes: List<List<Point>>,
        val shown: List<List<Boolean>>,
        val routes: Map<Int, Route> = emptyMap(),
        tunnels: List<List<Boolean>>? = null,
    ) {
        val tunnels: List<List<Boolean>> = tunnels ?: shown.map { List(it.size) { false } }
        val hasTunnels: Boolean = this.tunnels.any { lane -> lane.any { it } } || routes.values.any { r -> r.tunnels.any { it } }
        val shownKm: ClosedFloatingPointRange<Double>?

        init {
            var firstIdx = -1
            var lastIdx = -1
            for (index in km.indices) {
                val visible = shown.any { it[index] } || routes.values.any { it.at(index)?.shown == true }
                if (visible) {
                    if (firstIdx < 0) firstIdx = index
                    lastIdx = index
                }
            }
            shownKm = if (firstIdx >= 0) km[firstIdx]..km[lastIdx] else null
        }

        fun isInTunnel(atKm: Double, way: Double = 1.0, route: Int? = null): Boolean {
            if (!hasTunnels || km.isEmpty()) return false
            val first = km.first()
            val last = km.last()
            if (atKm < first || atKm > last) return false
            var lo = 0
            var hi = km.size - 1
            while (hi - lo > 1) {
                val mid = (lo + hi) / 2
                if (km[mid] <= atKm) lo = mid else hi = mid
            }
            if (route != null) {
                val path = routes[route]
                val a = path?.at(lo)
                val b = path?.at(hi)
                if (a != null && b != null) return a.isTunnel || b.isTunnel
            }
            val lane = if (way >= 0.0) 0 else 1
            val laneTunnels = tunnels[lane]
            return laneTunnels[lo] || laneTunnels[hi]
        }

        fun point(atKm: Double, way: Double = 1.0, route: Int? = null): Point? {
            if (km.isEmpty()) return null
            val first = km.first()
            val last = km.last()
            if (atKm < first || atKm > last) return null
            var lo = 0
            var hi = km.size - 1
            while (hi - lo > 1) {
                val mid = (lo + hi) / 2
                if (km[mid] <= atKm) lo = mid else hi = mid
            }
            val span = km[hi] - km[lo]
            val share = (if (span > 0.0) (atKm - km[lo]) / span else 0.0).toFloat()
            if (route != null) {
                val path = routes[route]
                val a = path?.at(lo)
                val b = path?.at(hi)
                if (a != null && b != null) {
                    if (!a.shown || !b.shown) return null
                    return a.point + (b.point - a.point) * share
                }
            }
            val lane = if (way >= 0.0) 0 else 1
            val pts = lanes[lane]
            val vis = shown[lane]
            if (!vis[lo] || !vis[hi]) return null
            return pts[lo] + (pts[hi] - pts[lo]) * share
        }

        companion object {
            fun singleTrack(
                km: List<Double>,
                points: List<Point>,
                shown: List<Boolean>,
                tunnels: List<Boolean>? = null,
            ): Track {
                val resolved = tunnels ?: List(shown.size) { false }
                return Track(
                    km = km,
                    lanes = listOf(points, points),
                    shown = listOf(shown, shown),
                    tunnels = listOf(resolved, resolved),
                )
            }
        }
    }

    data class Leg(val km: ClosedFloatingPointRange<Double>, val path: Int, val isUp: Boolean = true)

    data class WorldVec(val x: Double, val y: Double) {
        operator fun minus(b: WorldVec): WorldVec = WorldVec(x - b.x, y - b.y)
        operator fun plus(b: WorldVec): WorldVec = WorldVec(x + b.x, y + b.y)
        operator fun times(s: Double): WorldVec = WorldVec(x * s, y * s)
        val length: Double get() = StrictMath.sqrt(x * x + y * y)
    }

    /** Exact port of `WorldPath` (`RealWorldDemo.swift`). */
    class WorldPath(rawPoints: List<WorldVec>) {
        val points: List<WorldVec>
        val distances: List<Double>
        val length: Double get() = distances.last()

        init {
            val kept = ArrayList<WorldVec>(rawPoints.size)
            for (pt in rawPoints) {
                if (kept.isEmpty() || (kept.last() - pt).length >= 0.64) kept.add(pt)
            }
            points = kept
            val dists = ArrayList<Double>(maxOf(1, kept.size))
            dists.add(0.0)
            for (i in 1 until kept.size) {
                dists.add(dists[i - 1] + (kept[i] - kept[i - 1]).length)
            }
            distances = dists
        }

        fun point(at: Double): WorldVec {
            val d = swiftMin(swiftMax(at, 0.0), length)
            val index = lastIndexAtMost(d)
            if (index == null || index >= points.size - 1) return points.last()
            val a = distances[index]
            val b = distances[index + 1]
            val t = if (b > a) (d - a) / (b - a) else 0.0
            return points[index] + (points[index + 1] - points[index]) * t
        }

        private fun lastIndexAtMost(distance: Double): Int? {
            var low = 0
            var high = distances.size
            while (low < high) {
                val mid = (low + high) / 2
                if (distances[mid] <= distance) low = mid + 1 else high = mid
            }
            return if (low > 0) low - 1 else null
        }
    }

    data class StretchPoint(val point: WorldVec, val km: Double)

    data class Stretch(val points: List<StretchPoint>, val core: ClosedFloatingPointRange<Double>)

    /** Exact port of `Map3DRealTrains.stretches(of:frame:region:)`. */
    fun stretches(line: RealTrainTraffic.Line, frame: WorldFrame, region: WorldRegion): List<Stretch> {
        val margin = MARGIN * METRE
        fun near(p: WorldVec): Boolean =
            p.x >= region.minX - margin && p.x <= region.maxX + margin && p.y >= region.minY - margin && p.y <= region.maxY + margin
        val points = line.shape.points.map {
            val wp = frame.worldPosition(it.latitude, it.longitude)
            WorldVec(wp.x, wp.y)
        }
        val km = line.shape.cumulativeKm
        fun window(index: Int): Int = swiftFloorInt(km[index] / WINDOW)
        val windows = LinkedHashSet<Int>()
        for (index in points.indices) {
            if (!near(points[index])) continue
            val lo = maxOf(0, index - 1)
            val hi = minOf(points.size - 1, index + 1)
            for (neighbour in lo..hi) windows.add(window(neighbour))
        }
        // Decision 2275 (2244 did it only of points two windows apart): and
        // each one a straight stretch between two points crosses near the
        // region, neither of which need be near: the High Speed Rail's shape
        // has none for kilometres either side of seven of its stations.
        val box = Map3DRealGroundEngine.Bounds(
            minX = region.minX - margin,
            minZ = region.minY - margin,
            maxX = region.maxX + margin,
            maxZ = region.maxY + margin,
        )
        for (index in 0 until points.size - 1) {
            val a = points[index]
            val b = points[index + 1]
            // Two points in one place, as real shapes have, are no stretch.
            val length = (b - a).length
            if (length <= 0.0) continue
            val clipped = Map3DRealGroundEngine.clipSegment(
                Map3DRealGroundEngine.Point2D(a.x, a.y),
                Map3DRealGroundEngine.Point2D(b.x, b.y),
                box,
            ) ?: continue
            val (from, to) = clipped
            fun at(p: Map3DRealGroundEngine.Point2D): Int =
                swiftFloorInt((km[index] + (km[index + 1] - km[index]) * (WorldVec(p.x, p.z) - a).length / length) / WINDOW)
            val lo = at(from)
            val hi = maxOf(lo, at(to))
            for (w in lo..hi) windows.add(w)
        }
        val out = ArrayList<Stretch>()
        for (w in windows.sorted()) {
            val core = (w.toDouble() * WINDOW)..((w + 1).toDouble() * WINDOW)
            val reach = (core.start - WINDOW_CONTEXT)..(core.endInclusive + WINDOW_CONTEXT)
            val stretch = ArrayList<StretchPoint>()
            for (index in points.indices) {
                val kept = km[index] in reach ||
                    (index + 1 < points.size && km[index] < reach.start && km[index + 1] >= reach.start) ||
                    (index > 0 && km[index] > reach.endInclusive && km[index - 1] <= reach.endInclusive)
                if (!kept) continue
                if (stretch.isEmpty() || (points[index] - stretch.last().point).length >= 0.64) {
                    stretch.add(StretchPoint(points[index], km[index]))
                }
            }
            if (stretch.size > 1) out.add(Stretch(stretch, core))
        }
        return out
    }

    /** Dispatch interface matching `RealRailDispatch` (`RealRailDispatch.swift`). */
    data class DispatchRun(val track: Int, val from: Int, val to: Int)
    data class DispatchLeg(val from: String, val to: String, val path: Int)

    interface Dispatch {
        val paths: List<List<DispatchRun>>
        fun legs(system: String, number: String, stops: List<Pair<String, Boolean>>, first: Int, last: Int): List<DispatchLeg>?
    }

    /** Exact port of `RealRailDispatch.key(_:)`. */
    fun dispatchStationKey(raw: String): String {
        var name = raw.replace("臺", "台")
        while (true) {
            val open = name.indexOfFirst { it == '(' || it == '（' }
            if (open < 0) break
            val closeRel = name.substring(open).indexOfFirst { it == ')' || it == '）' }
            if (closeRel < 0) break
            val close = open + closeRel
            var start = open
            while (start > 0 && name[start - 1].isWhitespace()) start -= 1
            name = name.removeRange(start..close)
        }
        if (name.endsWith("-環島")) name = name.dropLast(3)
        return name.trim()
    }

    /** Exact port of `Map3DRealTrains.legs(of:traffic:dispatch:operations:)`. */
    fun legs(
        line: RealTrainTraffic.Line,
        dispatch: Dispatch,
        operations: RailwayOperations,
    ): Map<String, List<Leg>> {
        val system = RealTrainMotionEngine.SITE_SYSTEMS[line.system] ?: line.system
        val kmByName = LinkedHashMap<String, Double>()
        for (i in 0 until minOf(line.line.stations.size, line.stationKm.size)) {
            val key = dispatchStationKey(line.line.stations[i].name)
            if (key !in kmByName) kmByName[key] = line.stationKm[i]
        }
        fun onLine(rawLegs: List<DispatchLeg>?): List<Leg>? {
            val found = rawLegs.orEmpty().mapNotNull { leg ->
                val a = kmByName[leg.from]
                val b = kmByName[leg.to]
                if (a == null || b == null || a == b) null else Leg(swiftMin(a, b)..swiftMax(a, b), leg.path, isUp = a < b)
            }
            return found.ifEmpty { null }
        }
        val found = LinkedHashMap<String, List<Leg>>()
        when (val schedule = line.schedule) {
            is RealTrainTraffic.Schedule.Week -> {
                val week = operations.weekSchedule(RealTrainMotionEngine.TRA_SCHEDULE) ?: return found
                val lineKm = LinkedHashMap<String, Double>()
                for (i in 0 until minOf(line.line.stations.size, line.stationKm.size)) {
                    val sName = line.line.stations[i].name
                    if (sName !in lineKm) lineKm[sName] = line.stationKm[i]
                }
                for (train in week.trains) {
                    val key = RealTrainTraffic.traKey(train.model, train.number)
                    if (key in found || RealTrainTraffic.traRun(train, lineKm) == null) continue
                    val first = train.stops.firstOrNull() ?: continue
                    val last = train.stops.lastOrNull() ?: continue
                    val res = onLine(
                        dispatch.legs(
                            system = system,
                            number = train.number,
                            stops = train.stops.map { it.name to it.stops },
                            first = first.departure,
                            last = last.arrival,
                        ),
                    )
                    if (res != null) found[key] = res
                }
            }
            is RealTrainTraffic.Schedule.Daily -> {
                val numbers = schedule.runs.numbers ?: return found
                val day = operations.schedule(line.system) ?: return found
                val trains = LinkedHashMap<String, RealTrainMotionEngine.DailySchedule.Train>()
                for (train in day.trains) {
                    if (train.number !in trains) trains[train.number] = train
                }
                for (index in numbers.indices) {
                    val number = numbers[index]
                    val train = trains[number] ?: continue
                    val first = train.stops.firstOrNull() ?: continue
                    val last = train.stops.lastOrNull() ?: continue
                    val res = onLine(
                        dispatch.legs(
                            system = system,
                            number = number,
                            stops = train.stops.map { it.name to it.stops },
                            first = first.departureSecond,
                            last = last.arrivalSecond,
                        ),
                    )
                    if (res != null) found[schedule.runs.key(index)] = res
                }
            }
            else -> Unit
        }
        return found
    }

    /** Exact port of `Map3DRealTrains.PlayerTrack`. */
    class PlayerTrack private constructor(private val lazyLines: LazyLines?) {
        val segments: MutableMap<Long, MutableList<Pair<Point, Point>>> = LinkedHashMap()

        data class Box(
            val minX: Float,
            val minZ: Float,
            val maxX: Float,
            val maxZ: Float,
        ) {
            companion object {
                fun of(line: List<Point>): Box {
                    var loX = Float.POSITIVE_INFINITY
                    var loZ = Float.POSITIVE_INFINITY
                    var hiX = Float.NEGATIVE_INFINITY
                    var hiZ = Float.NEGATIVE_INFINITY
                    for (p in line) {
                        loX = swiftMin(loX, p.x)
                        hiX = swiftMax(hiX, p.x)
                        loZ = swiftMin(loZ, p.z)
                        hiZ = swiftMax(hiZ, p.z)
                    }
                    return Box(loX, loZ, hiX, hiZ)
                }
            }
        }

        private class LazyLines(
            val boxes: List<Box>,
            val lineProvider: (Int) -> List<Point>,
        ) {
            private val hashed = BooleanArray(boxes.size)
            private val squares = LinkedHashSet<Long>()
            private val track = of(emptyList())

            fun segments(column: Int, row: Int): List<Pair<Point, Point>> {
                val squareColumn = swiftFloorInt(column.toDouble() / PLAYER_TRACK_LINES_CELLS.toDouble())
                val squareRow = swiftFloorInt(row.toDouble() / PLAYER_TRACK_LINES_CELLS.toDouble())
                if (squares.add(key(squareColumn, squareRow))) {
                    val side = PLAYER_TRACK_LINES_CELLS.toFloat() * PLAYER_TRACK_CELL
                    val minX = squareColumn.toFloat() * side
                    val minZ = squareRow.toFloat() * side
                    for (index in boxes.indices) {
                        if (hashed[index]) continue
                        val box = boxes[index]
                        if (box.maxX < minX || box.minX > minX + side || box.maxZ < minZ || box.minZ > minZ + side) continue
                        hashed[index] = true
                        track.add(lineProvider(index))
                    }
                }
                return track.segments[key(column, row)].orEmpty()
            }
        }

        private fun through(column: Int, row: Int): List<Pair<Point, Point>> =
            lazyLines?.segments(column, row) ?: segments[key(column, row)].orEmpty()

        fun add(line: List<Point>) {
            for (i in 0 until line.size - 1) {
                val a = line[i]
                val b = line[i + 1]
                val lowX = swiftMin(a.x, b.x)
                val highX = swiftMax(a.x, b.x)
                val lowZ = swiftMin(a.z, b.z)
                val highZ = swiftMax(a.z, b.z)
                for (column in index(lowX)..index(highX)) {
                    for (row in index(lowZ)..index(highZ)) {
                        segments.getOrPut(key(column, row)) { ArrayList() }.add(a to b)
                    }
                }
            }
        }

        fun isNear(p: Point, reach: Float): Boolean {
            val column = index(p.x)
            val row = index(p.z)
            val reach2 = reach * reach
            for (c in (column - 1)..(column + 1)) {
                for (r in (row - 1)..(row + 1)) {
                    for ((a, b) in through(c, r)) {
                        val ax = b.x - a.x
                        val az = b.z - a.z
                        val squared = ax * ax + az * az
                        val t = if (squared > 0f) swiftMax(0f, swiftMin(1f, ((p.x - a.x) * ax + (p.z - a.z) * az) / squared)) else 0f
                        val dx = a.x + ax * t - p.x
                        val dz = a.z + az * t - p.z
                        if (dx * dx + dz * dz < reach2) return true
                    }
                }
            }
            return false
        }

        fun runsAlong(p: Point, dx: Float, dz: Float, reach: Float): Boolean {
            val way = sqrtf(dx * dx + dz * dz)
            if (way <= 0f) return false
            val column = index(p.x)
            val row = index(p.z)
            val reach2 = reach * reach
            for (c in (column - 1)..(column + 1)) {
                for (r in (row - 1)..(row + 1)) {
                    for ((a, b) in through(c, r)) {
                        val ax = b.x - a.x
                        val az = b.z - a.z
                        val squared = ax * ax + az * az
                        if (squared <= 0f || abs(ax * dx + az * dz) < ALONG_COSINE * sqrtf(squared) * way) continue
                        val t = swiftMax(0f, swiftMin(1f, ((p.x - a.x) * ax + (p.z - a.z) * az) / squared))
                        val ex = a.x + ax * t - p.x
                        val ez = a.z + az * t - p.z
                        if (ex * ex + ez * ez < reach2) return true
                    }
                }
            }
            return false
        }

        companion object {
            fun of(lines: List<List<Point>>): PlayerTrack {
                val track = PlayerTrack(null)
                for (line in lines) track.add(line)
                return track
            }

            fun lazy(boxes: List<Box>, lineProvider: (Int) -> List<Point>): PlayerTrack =
                PlayerTrack(LazyLines(boxes, lineProvider))

            fun index(v: Float): Int = swiftFloorInt((v / PLAYER_TRACK_CELL).toDouble())

            fun key(column: Int, row: Int): Long =
                (column.toLong() shl 32) or (row.toLong() and 0xFFFF_FFFFL)
        }
    }

    // endregion

    // region Per-frame real train rendering (`Sight`, `TunnelLighting`, `Frame`, `RealTrains`)

    /** Exact port of `Map3DTrains.Sight`. */
    data class Sight(
        val eye: Point,
        val look: Point,
        val farthest: Float,
    ) {
        fun mayShow(point: Point, length: Float): Boolean {
            val way = point - eye
            val reach = length + SIGHT_SPARE
            val distance = way.length
            if (distance <= farthest + reach) return true
            val depth = way.dot(look)
            return depth <= farthest + reach && depth + 2f * reach >= distance * SIGHT_CORNER
        }

        companion object {
            fun of(eye: Point, target: Point): Sight? {
                val way = target - eye
                if (!way.length.isFinite()) return null
                val look = way.normalized ?: return null
                val farthest = way.length * 6f + 4_000f
                return Sight(eye, look, farthest)
            }
        }
    }

    /** Exact port of `Map3DTrainTunnelLighting.carImmersion(frontKm:backKm:way:lineLengthKm:isRing:isTunnel:)`. */
    fun carTunnelImmersion(
        frontKm: Double,
        backKm: Double,
        way: Double,
        lineLengthKm: Double,
        isRing: Boolean,
        isTunnel: (Double) -> Boolean,
    ): Float {
        if (lineLengthKm <= 0.0) return 0f
        val stepKm = if (way >= 0.0) 1.0 / 1_000.0 else -1.0 / 1_000.0
        val midKm = (frontKm + backKm) * 0.5
        val carLengthMetres = (abs(frontKm - backKm) * 1_000.0).toFloat()
        if (carLengthMetres <= 0.1f) return if (isTunnel(midKm)) 1f else 0f
        val halfLength = carLengthMetres * 0.5f
        val reach = halfLength + PORTAL_SEARCH_RADIUS
        val totalWindow = 2f * reach
        fun sampleIsTunnel(localDistance: Float): Boolean {
            val offsetMetres = (localDistance - reach).toDouble()
            var km = midKm + offsetMetres * stepKm
            km = if (isRing) {
                swiftTruncatingRemainder(swiftTruncatingRemainder(km, lineLengthKm) + lineLengthKm, lineLengthKm)
            } else {
                swiftMin(swiftMax(km, 0.0), lineLengthKm)
            }
            return isTunnel(km)
        }
        fun smoothstep(low: Float, high: Float, x: Float): Float {
            if (high <= low) return if (x < low) 0f else 1f
            val t = swiftMin(swiftMax((x - low) / (high - low), 0f), 1f)
            return t * t * (3f - 2f * t)
        }
        fun pointImmersion(distance: Float): Float {
            if (!distance.isFinite() || !totalWindow.isFinite() || totalWindow < 0f) return 0f
            val s = swiftMin(swiftMax(distance, 0f), totalWindow)
            val here = sampleIsTunnel(s)
            var foundGap = Float.POSITIVE_INFINITY
            var foundBoundary = 0f
            var foundLeftIsTunnel = false
            var hasFound = false
            for (dir in floatArrayOf(-1f, 1f)) {
                val end = swiftMin(swiftMax(s + dir * PORTAL_SEARCH_RADIUS, 0f), totalWindow)
                if (sampleIsTunnel(end) == here) continue
                var lo = swiftMin(s, end)
                var hi = swiftMax(s, end)
                val leftIsTunnel = sampleIsTunnel(lo)
                for (step in 0 until BOUNDARY_SEARCH_STEPS) {
                    val mid = (lo + hi) * 0.5f
                    if (sampleIsTunnel(mid) == leftIsTunnel) lo = mid else hi = mid
                }
                val boundary = (lo + hi) * 0.5f
                val gap = abs(s - boundary)
                if (!hasFound || gap < foundGap) {
                    hasFound = true
                    foundGap = gap
                    foundBoundary = boundary
                    foundLeftIsTunnel = leftIsTunnel
                }
            }
            if (!hasFound) return if (here) 1f else 0f
            val ramp = smoothstep(-PORTAL_RAMP_HALF_SPAN, PORTAL_RAMP_HALF_SPAN, s - foundBoundary)
            return if (foundLeftIsTunnel) 1f - ramp else ramp
        }
        val a = pointImmersion(reach - halfLength)
        val m = pointImmersion(reach)
        val b = pointImmersion(reach + halfLength)
        return swiftMin(swiftMax(0.25f * a + 0.5f * m + 0.25f * b, 0f), 1f)
    }

    data class PassingTarget(val id: String, val nose: Point, val forward: Point)

    data class ShadowEmit(val centre: Point, val forward: Point, val length: Float, val width: Float, val darkness: Float)

    data class CarInstance(
        val model: Int,
        val transform: FloatArray,
        val stripeR: Float,
        val stripeG: Float,
        val stripeB: Float,
        val lit: Float = 1f,
        val tunnelImmersion: Float = 0f,
    ) {
        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is CarInstance) return false
            return model == other.model && transform.contentEquals(other.transform) &&
                stripeR == other.stripeR && stripeG == other.stripeG && stripeB == other.stripeB &&
                lit == other.lit && tunnelImmersion == other.tunnelImmersion
        }

        override fun hashCode(): Int {
            var r = model
            r = 31 * r + transform.contentHashCode()
            r = 31 * r + stripeR.hashCode()
            r = 31 * r + stripeG.hashCode()
            r = 31 * r + stripeB.hashCode()
            r = 31 * r + lit.hashCode()
            r = 31 * r + tunnelImmersion.hashCode()
            return r
        }

        companion object {
            /** Exact port of `Map3DTrains.instance(of:index:from:to:stripe:)`. */
            fun of(bounds: ModelBounds, index: Int, back: Point, front: Point, stripe: UInt, tunnelImmersion: Float = 0f): CarInstance {
                val along = front - back
                val forward = along.normalized ?: Point(0f, 0f, -1f)
                val left = Point(forward.z, 0f, -forward.x).normalized ?: Point(-1f, 0f, 0f)
                val up = forward.cross(left)
                val stretch = if (bounds.length > 0f) along.length / bounds.length else 1f
                val middle = (bounds.minX + bounds.maxX) / 2f
                val origin = (front + back) * 0.5f - forward * (middle * stretch)
                val x = forward * stretch
                fun ch(shift: Int): Float = ((stripe shr shift) and 0xFFu).toFloat() / 255f
                return CarInstance(
                    model = index,
                    transform = floatArrayOf(
                        x.x, x.y, x.z, 0f,
                        left.x, left.y, left.z, 0f,
                        up.x, up.y, up.z, 0f,
                        origin.x, origin.y, origin.z, 1f,
                    ),
                    stripeR = ch(0),
                    stripeG = ch(8),
                    stripeB = ch(16),
                    lit = 1f,
                    tunnelImmersion = tunnelImmersion,
                )
            }
        }
    }

    data class TrainEnd(val instance: Int, val atFront: Boolean, val isTail: Boolean)

    data class CarBoxEmit(
        val base: Point,
        val forward: Point,
        val length: Float,
        val width: Float,
        val height: Float,
        val top: UInt,
        val side: UInt,
    )

    class Frame {
        val passingTargets: MutableList<PassingTarget> = ArrayList()
        val shadows: MutableList<ShadowEmit> = ArrayList()
        val instances: MutableList<CarInstance> = ArrayList()
        val ends: MutableList<TrainEnd> = ArrayList()
        val boxes: MutableList<CarBoxEmit> = ArrayList()

        fun addEnds(car: Int, count: Int, turned: Boolean) {
            val instance = instances.size - 1
            if (car == 0) ends.add(TrainEnd(instance, atFront = !turned, isTail = false))
            if (car == count - 1) ends.add(TrainEnd(instance, atFront = turned, isTail = true))
        }
    }

    /** Exact port of `Map3DRealTrains` runtime container. */
    class RealTrains(
        val traffic: RealTrainTraffic,
        val tracks: List<List<Track>>,
        val legs: List<Map<String, List<Leg>>>,
        val formations: List<Formation> = traffic.lines.map { formation(it.system, it.line) },
        val stripes: List<UInt> = traffic.lines.map {
            rgb(((it.color.red.toUInt() shl 16) or (it.color.green.toUInt() shl 8) or it.color.blue.toUInt()))
        },
    ) {
        fun railPoint(lineIndex: Int, atKm: Double, way: Double, ring: Double?, bound: List<Leg>?): Point? {
            var km = atKm
            if (ring != null && ring > 0.0) {
                km = swiftTruncatingRemainder(swiftTruncatingRemainder(km, ring) + ring, ring)
            }
            val route = bound?.firstOrNull { km in it.km }?.path
            for (track in tracks[lineIndex]) {
                val p = track.point(km, way, route)
                if (p != null) return p
            }
            return null
        }

        fun isInTunnel(lineIndex: Int, atKm: Double, way: Double, ring: Double?, bound: List<Leg>?): Boolean {
            var km = atKm
            if (ring != null && ring > 0.0) {
                km = swiftTruncatingRemainder(swiftTruncatingRemainder(km, ring) + ring, ring)
            }
            val route = bound?.firstOrNull { km in it.km }?.path
            for (track in tracks[lineIndex]) {
                if (!track.hasTunnels) continue
                if (track.isInTunnel(km, way, route)) return true
            }
            return false
        }

        /** Exact port of `Map3DRealTrains.add(to:second:day:dayBefore:models:eye:reach:sight:)`. */
        fun add(
            frame: Frame,
            second: Double,
            day: RealServiceDay,
            dayBefore: RealServiceDay,
            models: ModelPack? = null,
            eye: Point? = null,
            reach: ModelReach = ModelReach.STANDARD,
            sight: Sight? = null,
        ) {
            var drawn = 0
            for (index in traffic.lines.indices) {
                if (tracks[index].isEmpty()) continue
                val line = traffic.lines[index]
                val lineFormation = formations[index]
                val stripe = stripes[index]
                val lineHasModels = models?.hasModels(lineFormation.key) == true
                val hasTrackTunnels = tracks[index].any { it.hasTunnels }
                val ring = line.ringKm ?: line.shape.lengthKm
                val isRing = line.ringKm != null
                for (place in traffic.places(line, second, day, dayBefore)) {
                    if (drawn >= RealTrainMotionEngine.MOST_DRAWN) return
                    val form = formation(
                        line = lineFormation,
                        system = line.system,
                        place = place.key,
                        train = traffic.trainName(line, place.key),
                        locked = models?.locked.orEmpty(),
                    )
                    val hasModels = if (form.key == lineFormation.key) lineHasModels else models?.hasModels(form.key) == true
                    val way = if (RealTrainRun.way(place.km, place.towardKm, if (isRing) ring else null) >= 0.0) 1.0 else -1.0
                    val (inOrder, length) = cars(form, hasModels, models)
                    val pushed = isPushed(line, place.km, way)
                    val laidCars = if (pushed) lastFirst(inOrder) else inOrder
                    var front = place.km + way * length / 2.0
                    if (!isRing) front = swiftMin(swiftMax(front, 0.0), ring)
                    val spanLo = swiftMin(front, front - way * length)
                    val spanHi = swiftMax(front, front - way * length)
                    if (!isRing && tracks[index].none { t -> t.shownKm?.let { it.start <= spanHi && it.endInclusive >= spanLo } == true }) {
                        continue
                    }
                    var shown = false
                    val boundKey = if (place.key.startsWith("-")) place.key.drop(1) else place.key
                    val bound = legs[index][boundKey]
                    for (car in laidCars.indices) {
                        val laid = laidCars[car]
                        val start = front - way * laid.start
                        val a = railPoint(index, start, way, if (isRing) ring else null, bound) ?: continue
                        val b = railPoint(index, start - way * laid.length, way, if (isRing) ring else null, bound) ?: continue
                        val along = (a - b).length
                        if (along <= 1f) continue
                        if (!shown && sight != null && !sight.mayShow(a, (length * 1_000.0).toFloat())) {
                            shown = true
                            break
                        }
                        if (car == 0) {
                            frame.passingTargets.add(PassingTarget("real:$index:${place.key}", a, a - b))
                        }
                        shown = true
                        val base = (a + b) * 0.5f
                        val bed = Point(0f, 0.05f - BED_DROP, 0f)
                        frame.shadows.add(ShadowEmit(base + bed, a - b, along, CAR_WIDTH, 0.38f))
                        if (models != null && hasModels && eye != null) {
                            val unit = if (pushed) laidCars.size - 1 - car else car
                            val near = laid.model ?: models.modelIndex(form.key, unit, form.cars)
                            val modelIdx = if (near != null) models.model(near, form.key, form.cars, (base - eye).length, reach) else null
                            if (modelIdx != null) {
                                val turned = models.isTurned(form.key, unit, laidCars.size) != pushed
                                val immersion = if (hasTrackTunnels) {
                                    carTunnelImmersion(start, start - way * laid.length, way, ring, isRing) { sampleKm ->
                                        isInTunnel(index, sampleKm, way, if (isRing) ring else null, bound)
                                    }
                                } else {
                                    0f
                                }
                                frame.instances.add(
                                    CarInstance.of(
                                        bounds = models.modelBounds(modelIdx),
                                        index = modelIdx,
                                        back = if (turned) a else b,
                                        front = if (turned) b else a,
                                        stripe = stripe,
                                        tunnelImmersion = immersion,
                                    ),
                                )
                                frame.addEnds(car, laidCars.size, turned)
                                continue
                            }
                        }
                        frame.boxes.add(
                            CarBoxEmit(base + Point(0f, 0.3f, 0f), a - b, along, CAR_WIDTH, CAR_HEIGHT - 0.3f, COLOR_ROOF, COLOR_BODY),
                        )
                        frame.boxes.add(
                            CarBoxEmit(base + Point(0f, 1.0f, 0f), a - b, along + 0.04f, CAR_WIDTH + 0.04f, 0.45f, stripe, stripe),
                        )
                    }
                    if (shown) drawn += 1
                }
            }
        }
    }

    // endregion

    // region Laid OSM real tracks (`Map3DRealTrains.Laid`)

    data class RouteSpec(
        val path: Int,
        val km: ClosedFloatingPointRange<Double>,
        val runs: Map<Int, List<ClosedFloatingPointRange<Float>>>,
        /** The forest railway's: along the path itself (decision 2463). */
        val course: RealForestRailwayEngine.Course? = null,
    )

    /** Exact port of `Map3DRealTrains.Laid`. */
    class Laid {
        data class Segment(
            val a: Point,
            val b: Point,
            val shown: Boolean,
            val track: Int,
            val from: Float = 0f,
            val to: Float = 0f,
            val isService: Boolean = false,
            val isTunnel: Boolean = false,
        )

        val segments: MutableMap<String, MutableMap<Long, MutableList<Segment>>> = LinkedHashMap()

        fun add(segment: Segment, system: String) {
            val lowX = swiftMin(segment.a.x, segment.b.x)
            val highX = swiftMax(segment.a.x, segment.b.x)
            val lowZ = swiftMin(segment.a.z, segment.b.z)
            val highZ = swiftMax(segment.a.z, segment.b.z)
            val sysMap = segments.getOrPut(system) { LinkedHashMap() }
            for (column in index(lowX)..index(highX)) {
                for (row in index(lowZ)..index(highZ)) {
                    sysMap.getOrPut(PlayerTrack.key(column, row)) { ArrayList() }.add(segment)
                }
            }
        }

        /** Exact port of `Map3DRealTrains.Laid.Candidate`. */
        private data class Candidate(
            val track: Int,
            val across: Float,
            val off: Float,
            val point: Point,
            val shown: Boolean,
            val isTunnel: Boolean,
            val wayX: Float,
            val wayZ: Float,
        )

        /** Exact port of `Map3DRealTrains.Laid.decks(of:tx:tz:after:)` (decision 2418). */
        private fun decks(found: List<Candidate>, tx: Float, tz: Float, previous: List<Point?>): Pair<Candidate, Candidate>? {
            val closest = found.firstOrNull() ?: return null
            fun isAlong(candidate: Candidate): Boolean = candidate.wayX * tx + candidate.wayZ * tz > 0f
            fun pair(other: Candidate): Pair<Candidate, Candidate> = if (isAlong(closest)) closest to other else other to closest
            fun runsOn(decks: Pair<Candidate, Candidate>): Boolean {
                val a = previous[0] ?: return false
                val b = previous[1] ?: return false
                return across(a, b) <= STACK_ACROSS && abs(a.y - b.y) > STACK_RISE &&
                    abs(decks.first.point.y - a.y) < STACK_RISE && abs(decks.second.point.y - b.y) < STACK_RISE
            }
            var other: Candidate? = null
            for (candidate in found) {
                if (abs(candidate.across - closest.across) > STACK_ACROSS) continue
                // Beside it, not a way that ended some way back.
                if (candidate.off - closest.off > STACK_ACROSS) continue
                val isOther = abs(candidate.point.y - closest.point.y) > STACK_RISE
                // Each deck is drawn one way.
                if (isOther != (isAlong(candidate) != isAlong(closest))) return null
                if (isOther && other == null &&
                    (abs(candidate.wayX * closest.wayX + candidate.wayZ * closest.wayZ) >= STACK_ALONG || runsOn(pair(candidate)))
                ) {
                    other = candidate
                }
            }
            return other?.let { pair(it) }
        }

        /** Exact port of `Map3DRealTrains.Laid.lanes(at:along:system:after:)`. */
        fun lanes(
            at: Point,
            along: Point,
            system: String,
            after: List<Point?> = listOf(null, null),
        ): List<RouteSample>? {
            val cells = segments[system] ?: return null
            val length = sqrtf(along.x * along.x + along.z * along.z)
            if (length <= 0f) return null
            val tx = along.x / length
            val tz = along.z / length
            val nearest = LinkedHashMap<Int, Candidate>()
            val column = index(at.x)
            val row = index(at.z)
            for (c in (column - 1)..(column + 1)) {
                for (r in (row - 1)..(row + 1)) {
                    for (segment in cells[PlayerTrack.key(c, r)].orEmpty()) {
                        if (segment.isService) continue
                        val dx = segment.b.x - segment.a.x
                        val dz = segment.b.z - segment.a.z
                        val squared = dx * dx + dz * dz
                        val run = sqrtf(squared)
                        if (squared <= 0f || abs(dx * tx + dz * tz) < LANE_ALONG * run) continue
                        val t = swiftMax(0f, swiftMin(1f, ((at.x - segment.a.x) * dx + (at.z - segment.a.z) * dz) / squared))
                        val q = segment.a + (segment.b - segment.a) * t
                        val ox = q.x - at.x
                        val oz = q.z - at.z
                        val off = sqrtf(ox * ox + oz * oz)
                        if (off > LANE_REACH) continue
                        val known = nearest[segment.track]
                        if (known != null && known.off <= off) continue
                        nearest[segment.track] = Candidate(
                            track = segment.track,
                            across = -(tx * oz - tz * ox),
                            off = off,
                            point = q,
                            shown = segment.shown,
                            isTunnel = segment.isTunnel,
                            wayX = dx / run,
                            wayZ = dz / run,
                        )
                    }
                }
            }
            val found = nearest.values.sortedWith { a, b ->
                when {
                    a.off < b.off -> -1
                    a.off > b.off -> 1
                    else -> a.track.compareTo(b.track)
                }
            }
            val closest = found.firstOrNull() ?: return null
            // Decision 406: a train stays on the track it was on a sample before while that runs on.
            fun staying(pick: Candidate, previous: Point?): RouteSample {
                if (previous != null && across(pick.point, previous) > LANE_STEP) {
                    var kept = found[0]
                    var keptDist = across(kept.point, previous)
                    for (i in 1 until found.size) {
                        val d = across(found[i].point, previous)
                        if (d < keptDist) {
                            kept = found[i]
                            keptDist = d
                        }
                    }
                    if (keptDist <= LANE_STEP) return RouteSample(kept.point, kept.shown, kept.isTunnel)
                }
                return RouteSample(pick.point, pick.shown, pick.isTunnel)
            }
            decks(found, tx, tz, after)?.let { (forward, back) ->
                return listOf(staying(forward, after[0]), staying(back, after[1]))
            }
            val line = ArrayList<Candidate>()
            for (candidate in found) {
                if (abs(candidate.across - closest.across) <= LANE_SPREAD) {
                    if (line.none { abs(it.across - candidate.across) < 1.5f }) line.add(candidate)
                }
            }
            var minAcross = line[0].across
            var maxAcross = line[0].across
            for (i in 1 until line.size) {
                minAcross = swiftMin(minAcross, line[i].across)
                maxAcross = swiftMax(maxAcross, line[i].across)
            }
            val middle = (minAcross + maxAcross) / 2f
            val keepsRight = system in RIGHT_HAND
            fun lane(leftward: Boolean, previous: Point?): RouteSample {
                val side = line.filter { if (leftward) it.across > middle else it.across < middle }
                val pool = side.ifEmpty { line }
                var pick = pool[0]
                for (i in 1 until pool.size) {
                    if (abs(pool[i].across - middle) < abs(pick.across - middle)) pick = pool[i]
                }
                return staying(pick, previous)
            }
            return listOf(lane(!keepsRight, after[0]), lane(keepsRight, after[1]))
        }

        /** Exact port of `Map3DRealTrains.Laid.routePoint(at:system:runs:)`. */
        fun routePoint(at: Point, system: String, runs: Map<Int, List<ClosedFloatingPointRange<Float>>>): RouteSample? {
            val cells = segments[system] ?: return null
            var bestOff = Float.POSITIVE_INFINITY
            var best: RouteSample? = null
            val column = index(at.x)
            val row = index(at.z)
            for (c in (column - 1)..(column + 1)) {
                for (r in (row - 1)..(row + 1)) {
                    for (segment in cells[PlayerTrack.key(c, r)].orEmpty()) {
                        val stretches = runs[segment.track] ?: continue
                        val low = swiftMin(segment.from, segment.to)
                        val high = swiftMax(segment.from, segment.to)
                        if (stretches.none { high > it.start + 0.001f && low < it.endInclusive - 0.001f }) continue
                        val dx = segment.b.x - segment.a.x
                        val dz = segment.b.z - segment.a.z
                        val squared = dx * dx + dz * dz
                        if (squared <= 0f) continue
                        val t = swiftMax(0f, swiftMin(1f, ((at.x - segment.a.x) * dx + (at.z - segment.a.z) * dz) / squared))
                        val q = segment.a + (segment.b - segment.a) * t
                        val off = across(q, at)
                        if (off <= LANE_REACH && (best == null || off < bestOff)) {
                            bestOff = off
                            best = RouteSample(q, segment.shown, segment.isTunnel)
                        }
                    }
                }
            }
            return best
        }

        /** Exact port of `Map3DRealTrains.Laid.segments(ofSystem:)` (decision 2463). */
        fun segments(ofSystem: String): Map<Int, List<Segment>> {
            val byTrack = LinkedHashMap<Int, LinkedHashMap<Float, Segment>>()
            for (cell in segments[ofSystem].orEmpty().values) {
                for (segment in cell) byTrack.getOrPut(segment.track) { LinkedHashMap() }[segment.from] = segment
            }
            return byTrack.mapValues { (_, found) -> found.values.sortedBy { it.from } }
        }

        /** Exact port of `Map3DRealTrains.Laid.point(at:in:)` (decision 2463). */
        fun pointOnTrack(at: Float, segments: List<Segment>): RouteSample? {
            var low = 0
            var high = segments.size
            while (low < high) {
                val middle = (low + high) / 2
                if (segments[middle].to < at) low = middle + 1 else high = middle
            }
            val segment = segments.getOrNull(low) ?: return null
            if (segment.from > at || segment.to <= segment.from) return null
            val share = (at - segment.from) / (segment.to - segment.from)
            return RouteSample(segment.a + (segment.b - segment.a) * share, segment.shown, segment.isTunnel)
        }

        /** Exact port of `Map3DRealTrains.Laid.track(along:system:routes:courseSegments:builder:)`. */
        fun track(
            window: Stretch,
            system: String,
            routes: List<RouteSpec> = emptyList(),
            courseSegments: Map<Int, List<Segment>> = emptyMap(),
            pointFromWorld: (Double, Double, Double) -> Point,
        ): Track? {
            if (segments[system] == null) return null
            val stretch = window.points
            val path = WorldPath(stretch.map { it.point })
            if (path.points.size != stretch.size || path.length <= 0.0) return null
            var sampled = ArrayList<Double>()
            var d = 0.0
            val step = SPACING * METRE
            while (d <= path.length) {
                sampled.add(d)
                d += step
            }
            sampled.add(path.length)
            val measured = routes.filter { it.course != null }
            for (route in measured) {
                for (end in listOf(route.km.start, route.km.endInclusive)) {
                    val next = stretch.indexOfFirst { it.km > end }
                    if (next <= 0) continue
                    val a = stretch[next - 1].km
                    val b = stretch[next].km
                    sampled.add(path.distances[next - 1] + (path.distances[next] - path.distances[next - 1]) * (end - a) / (b - a))
                }
            }
            if (measured.isNotEmpty()) sampled = ArrayList(sampled.toSortedSet())
            val along = ArrayList<Double>(sampled.size)
            var seg = 0
            for (distance in sampled) {
                while (seg + 1 < path.distances.size - 1 && path.distances[seg + 1] < distance) seg += 1
                val a = path.distances[seg]
                val b = path.distances[seg + 1]
                val share = if (b > a) swiftMin(swiftMax((distance - a) / (b - a), 0.0), 1.0) else 0.0
                along.add(stretch[seg].km + (stretch[seg + 1].km - stretch[seg].km) * share)
            }
            val first = along.indexOfLast { it <= window.core.start }.let { if (it < 0) 0 else it }
            val last = along.indexOfFirst { it >= window.core.endInclusive }.let { if (it < 0) along.size - 1 else it }
            if (first >= last) return null

            val kmOut = ArrayList<Double>(last - first + 1)
            val lane0 = ArrayList<Point>(last - first + 1)
            val lane1 = ArrayList<Point>(last - first + 1)
            val shown0 = ArrayList<Boolean>(last - first + 1)
            val shown1 = ArrayList<Boolean>(last - first + 1)
            val tunnel0 = ArrayList<Boolean>(last - first + 1)
            val tunnel1 = ArrayList<Boolean>(last - first + 1)
            val previous = arrayOf<Point?>(null, null)
            val windowKmLo = swiftMin(along[first], along[last])
            val windowKmHi = swiftMax(along[first], along[last])
            val wanted = routes.filter { it.km.start <= windowKmHi && it.km.endInclusive >= windowKmLo }

            class RouteAccum(
                val start: Int,
                val points: MutableList<Point?> = ArrayList(),
                val shown: MutableList<Boolean> = ArrayList(),
                val tunnels: MutableList<Boolean> = ArrayList(),
            )
            val found = LinkedHashMap<Int, RouteAccum>()
            for (index in first..last) {
                val at = path.point(sampled[index])
                val ahead = path.point(swiftMin(sampled[index] + METRE, path.length))
                val behind = path.point(swiftMax(sampled[index] - METRE, 0.0))
                val p = pointFromWorld(at.x, at.y, 0.0)
                val direction = pointFromWorld(ahead.x, ahead.y, 0.0) - pointFromWorld(behind.x, behind.y, 0.0)
                kmOut.add(along[index])
                val side = lanes(p, direction, system, listOf(previous[0], previous[1]))
                val s0 = side?.get(0)
                val s1 = side?.get(1)
                lane0.add(s0?.point ?: p)
                lane1.add(s1?.point ?: p)
                shown0.add(s0?.shown ?: false)
                shown1.add(s1?.shown ?: false)
                tunnel0.add(s0?.isTunnel ?: false)
                tunnel1.add(s1?.isTunnel ?: false)
                previous[0] = s0?.point
                previous[1] = s1?.point

                val sample = index - first
                for (route in wanted) {
                    if (route.km.start - SPACING / 1_000.0 <= along[index] && along[index] <= route.km.endInclusive + SPACING / 1_000.0) {
                        val pt = if (route.course != null) {
                            val span = route.km.endInclusive - route.km.start
                            val (on, place) = route.course.place(if (span > 0.0) (along[index] - route.km.start) / span else 0.0)
                            pointOnTrack(place, courseSegments[on].orEmpty())
                        } else {
                            routePoint(p, system, route.runs)
                        }
                        val entry = found.getOrPut(route.path) { RouteAccum(sample) }
                        while (entry.start + entry.points.size < sample) {
                            entry.points.add(null)
                            entry.shown.add(false)
                            entry.tunnels.add(false)
                        }
                        entry.points.add(pt?.point)
                        entry.shown.add(pt?.shown ?: false)
                        entry.tunnels.add(pt?.isTunnel ?: false)
                    }
                }
            }
            val builtRoutes = LinkedHashMap<Int, Route>()
            for ((pathId, acc) in found) {
                if (acc.points.any { it != null }) {
                    builtRoutes[pathId] = Route(acc.start, acc.points, acc.shown, acc.tunnels)
                }
            }
            return Track(
                km = kmOut,
                lanes = listOf(lane0, lane1),
                shown = listOf(shown0, shown1),
                routes = builtRoutes,
                tunnels = listOf(tunnel0, tunnel1),
            )
        }

        companion object {
            fun index(v: Float): Int = swiftFloorInt((v / LAID_CELL).toDouble())

            fun across(a: Point, b: Point): Float = sqrtf((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))
        }
    }

    // endregion

    // region Real track laying (`Map3DScene.Builder` extension)

    enum class ViaductKind {
        RAILWAY,
        HIGH_SPEED,
        METRO;

        val baseSpan: Float
            get() = when (this) {
                RAILWAY -> 32f
                HIGH_SPEED -> 35f
                METRO -> 30f
            }

        companion object {
            const val TALL_SPAN_START_RAIL_HEIGHT: Float = 15f
            const val TALL_SPAN_FULL_RAIL_HEIGHT: Float = 30f
            const val TALL_SPAN_MAX_MULTIPLIER: Float = 1.75f
            const val TALL_SPAN_CAP: Float = 60f

            fun effectiveSpan(base: Float, railHeight: Float, isTruss: Boolean = false): Float {
                if (isTruss || railHeight <= TALL_SPAN_START_RAIL_HEIGHT) return base
                val t = swiftMin(
                    swiftMax((railHeight - TALL_SPAN_START_RAIL_HEIGHT) / (TALL_SPAN_FULL_RAIL_HEIGHT - TALL_SPAN_START_RAIL_HEIGHT), 0f),
                    1f,
                )
                return swiftMin(base * (1f + (TALL_SPAN_MAX_MULTIPLIER - 1f) * t), TALL_SPAN_CAP)
            }

            fun of(system: String): ViaductKind = when (system) {
                "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen" -> HIGH_SPEED
                "tra_sched", "afr_sched", "jrkyushu", "jrwest", "jreast" -> RAILWAY
                else -> METRO
            }
        }
    }

    /** Decision 2466: exact port of `Map3DPierCount.spans(along:railHeights:base:)`. */
    fun pierCountSpans(along: List<Double>, railHeights: List<Float>, base: Float): List<Double>? {
        if (along.size != railHeights.size || railHeights.none { it > ViaductKind.TALL_SPAN_START_RAIL_HEIGHT }) return null
        val counted = ArrayList<Double>(along.size)
        var spans = 0.0
        for (index in along.indices) {
            if (index > 0) {
                val middle = (railHeights[index - 1] + railHeights[index]) * 0.5f
                spans += (along[index] - along[index - 1]) / ViaductKind.effectiveSpan(base, middle).toDouble()
            }
            counted.add(spans)
        }
        return counted
    }

    enum class RailTrackKind { SURFACE, BRIDGE, TUNNEL }

    data class RailTrackEntry(
        val system: String,
        val kind: RailTrackKind,
        val points: List<Coordinate>,
        val heights: List<Double>,
        val isService: Boolean = false,
    )

    data class SharedBox(val minX: Double, val minY: Double, val maxX: Double, val maxY: Double) {
        fun meets(minX: Double, minY: Double, maxX: Double, maxY: Double): Boolean =
            this.maxX >= minX && this.minX <= maxX && this.maxY >= minY && this.minY <= maxY
    }

    data class TrackPieceEmit(
        val points: List<Point>,
        val kind: TrackSectionKind,
        val viaduct: ViaductKind,
        val railsNear: Boolean,
        val from: Float,
        val embedded: Boolean,
        val gauges: List<Float>,
        val flushInStreet: Boolean,
        val isSlab: Boolean = false,
        val spans: List<Double>? = null,
    )

    data class FlushedEmbedded(val points: List<Point>, val inStreet: List<Boolean>)

    class RealTrainState {
        val realSurfaceLines: MutableList<List<Point>> = ArrayList()
        val realLightRailLines: MutableList<List<Point>> = ArrayList()
        val realTrackCells: MutableSet<ChunkKey> = LinkedHashSet()
        val realTrackLines: MutableList<List<Point>> = ArrayList()
    }

    interface RealTrackHooks {
        val mapGauge: Float get() = 1.067f
        val roadBedIsEmpty: Boolean get() = true

        fun ground(x: Double, y: Double): Float = 0f
        fun drawnGround(x: Float, z: Float): Float = 0f
        fun steadyGround(x: Float, z: Float): Float = drawnGround(x, z)

        /** Decision 2424: the drawn ground at a world point with none of the player's track and no site levelled near, metres. */
        fun mapGround(x: Double, y: Double): Double = ground(x, y).toDouble()
        fun isOverWater(p: Point): Boolean = false
        fun carriedStretches(path: WorldPath, system: String): List<RealWorldDemoGroundEngine.Carried> = emptyList()
        fun streetFlushTop(x: Double, z: Double, near: Float): Float? = null
        fun flushEmbeddedLine(points: List<Point>, isOnGround: Boolean): FlushedEmbedded =
            FlushedEmbedded(points, List(points.size) { false })
    }

    /** Exact port of `Map3DTrackGauge.drawn(realLine:map:)`. */
    fun drawnGauges(realLineSystem: String, mapGauge: Float): List<Float> {
        val parts = realLineSystem.split(":", limit = 2)
        val system = parts.firstOrNull() ?: return listOf(mapGauge)
        if (parts.size > 1 && parts[1].startsWith(":")) return listOf(mapGauge)
        val gauge = when (system) {
            "tra", "tra_sched", "jrkyushu", "jrwest", "nankai", "jreast" -> 1.067f
            "thsr", "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen", "hokurikushinkansen",
            "trtc", "mrt", "tmrt", "krtc", "tymc", "ntdlrt", "ntalrt", "sanying", "hkmtr",
            "kumamotocity", "nagasakitram", "kagoshimatram", "osakametro", "hankyu", "hanshin", "keihan", "kyotosubway",
            -> 1.435f
            "afr", "afr_sched" -> 0.762f
            "kintetsu" -> if (parts.size > 1 && parts[1] in setOf("F", "N", "O", "P")) 1.067f else 1.435f
            "vr" -> 1.524f
            "fksubway" -> if (parts.size > 1 && parts[1] == "N") 1.435f else 1.067f
            else -> mapGauge
        }
        return listOf(gauge)
    }

    /** Exact port of `Map3DScene.Builder.pieces(of line:)` (256 m cutting). */
    fun piecesOfLine(line: List<Point>): List<List<Point>> {
        val out = ArrayList<List<Point>>()
        var current = ArrayList<Point>()
        var length = 0f
        for (point in line) {
            if (current.isNotEmpty()) length += (point - current.last()).length
            current.add(point)
            if (length >= 256f && current.size > 1) {
                out.add(current)
                current = arrayListOf(point)
                length = 0f
            }
        }
        if (current.size > 1) out.add(current)
        return out
    }

    /** Exact port of `Map3DScene.Builder.pieces(of kept:along:)` (Review L11-1). */
    fun pieces(kept: List<Int>, along: List<Double>): List<List<Int>> {
        fun stretch(index: Int): Int = swiftFloorInt(along[index] / 256.0)
        val out = ArrayList<List<Int>>()
        var current = ArrayList<Int>()
        for (index in kept) {
            current.add(index)
            if (current.size > 1 && stretch(index) > stretch(current[0])) {
                out.add(current)
                current = arrayListOf(index)
            }
        }
        if (current.size > 1) out.add(current)
        return out
    }

    /** Exact port of `Map3DScene.Builder.splitEmbeddedStreetRuns(points:inStreet:)`. */
    fun splitEmbeddedStreetRuns(points: List<Point>, inStreet: List<Boolean>): List<Pair<List<Point>, Boolean>> {
        if (points.size < 2 || points.size != inStreet.size) return emptyList()
        val runs = ArrayList<Pair<List<Point>, Boolean>>()
        var current = arrayListOf(points[0])
        var currentStreet = inStreet[0] && inStreet[1]
        for (index in 1 until points.size) {
            val segStreet = inStreet[index - 1] && inStreet[index]
            if (segStreet != currentStreet && current.size >= 2) {
                runs.add(current to currentStreet)
                current = arrayListOf(points[index - 1])
                currentStreet = segStreet
            }
            current.add(points[index])
        }
        if (current.size >= 2) runs.add(current to currentStreet)
        return runs
    }

    /** Stateful real-track builder matching `Map3DScene.Builder`'s `Map3DRealTrains.swift` methods 1:1. */
    class Builder(
        val originX: Double,
        val originY: Double,
        val region: WorldRegion,
        val hooks: RealTrackHooks = object : RealTrackHooks {},
    ) {
        val state: RealTrainState = RealTrainState()
        val emittedTrackPieces: MutableList<TrackPieceEmit> = ArrayList()

        fun point(x: Double, y: Double, height: Double): Point = Point(
            ((x - originX) / METRE).toFloat(),
            (height / METRE).toFloat(),
            ((y - originY) / METRE).toFloat(),
        )

        private fun recordRealSurfaceLine(line: List<Point>, isLightRail: Boolean) {
            if (isLightRail) {
                state.realLightRailLines.add(line)
            } else {
                state.realSurfaceLines.add(line)
            }
        }

        private fun TrackSectionKind.isGroundLevel(): Boolean =
            this == TrackSectionKind.SURFACE || this == TrackSectionKind.EMBANKMENT || this == TrackSectionKind.CUTTING

        /** Exact port of `Map3DScene.Builder.realTrack(_:system:structures:frame:clearOf:)`. */
        fun realTrack(window: Stretch, system: String, clearOf: PlayerTrack): Track? {
            val stretch = window.points
            val path = WorldPath(stretch.map { it.point })
            if (path.points.size != stretch.size || path.length <= 0.0) return null
            val carried = hooks.carriedStretches(path, system)
            val viaduct = ViaductKind.of(system)
            val gauges = drawnGauges(system, hooks.mapGauge)
            val smooth = viaduct == ViaductKind.HIGH_SPEED
            val embedded = system in EMBEDDED_REAL_SYSTEMS
            val grades = if (system == "sanyoshinkansen" || system == "tokaidoshinkansen") {
                doubleArrayOf(0.015, RULING_GRADE)
            } else {
                doubleArrayOf(RULING_GRADE)
            }
            val sampleDistances = RealWorldDemoGroundEngine.samples(path.length, emptyList())
            val groundSamples = sampleDistances.map {
                val pt = path.point(it)
                hooks.ground(pt.x, pt.y).toDouble() * METRE
            }
            val wetSamples = List(sampleDistances.size) { false }
            var rise: RealWorldDemoGroundEngine.TrackRise? = null
            for (grade in grades) {
                if (rise != null) break
                rise = RealWorldDemoGroundEngine.trackRise(
                    RealWorldDemoGroundEngine.Asked(
                        distances = sampleDistances,
                        ground = groundSamples,
                        wet = wetSamples,
                        levels = emptyList(),
                        grade = grade,
                        carried = carried,
                        smooth = smooth,
                    ),
                )
            }
            val spacingUnits = SPACING * METRE
            val sampled = rise?.distances ?: buildList {
                var d = 0.0
                while (d <= path.length) {
                    add(d)
                    d += spacingUnits
                }
                add(path.length)
            }
            val along = ArrayList<Double>(sampled.size)
            var segment = 0
            for (distance in sampled) {
                while (segment + 1 < path.distances.size - 1 && path.distances[segment + 1] < distance) segment += 1
                val a = path.distances[segment]
                val b = path.distances[segment + 1]
                val share = if (b > a) swiftMin(swiftMax((distance - a) / (b - a), 0.0), 1.0) else 0.0
                along.add(stretch[segment].km + (stretch[segment + 1].km - stretch[segment].km) * share)
            }
            val first = along.indexOfLast { it <= window.core.start }.let { if (it < 0) 0 else it }
            val last = along.indexOfFirst { it >= window.core.endInclusive }.let { if (it < 0) along.size - 1 else it }
            if (first >= last) return null

            val count = last - first + 1
            val distances = sampled.subList(first, last + 1)
            val kmOut = ArrayList<Double>(count)
            val ptsOut = ArrayList<Point>(count)
            val kinds = ArrayList<TrackSectionKind>(count)
            val shown = ArrayList<Boolean>(count)
            for (offset in 0 until count) {
                val idx = first + offset
                val distance = distances[offset]
                kmOut.add(along[idx])
                val at = path.point(distance)
                val flat = point(at.x, at.y, 0.0)
                val drawn = hooks.drawnGround(flat.x, flat.z)
                val height = rise?.let { (it.heights[idx] / METRE).toFloat() } ?: drawn
                val under = rise?.let { (it.ground[idx] / METRE).toFloat() } ?: drawn
                val inTunnel = height < under - TUNNEL_DEPTH ||
                    carried.any { it.kind == RealWorldDemoGroundEngine.Kind.tunnel && distance in it.range && height < under }
                var rail = Point(flat.x, swiftMax(height, drawn), flat.z) + LIFTED
                val lift = swiftMax(height, drawn) - drawn
                var kind = when {
                    inTunnel -> TrackSectionKind.TUNNEL
                    lift > VIADUCT_HEIGHT -> TrackSectionKind.VIADUCT
                    lift > EMBANKMENT_HEIGHT -> TrackSectionKind.EMBANKMENT
                    else -> TrackSectionKind.SURFACE
                }
                if (embedded && kind.isGroundLevel()) {
                    val top = hooks.streetFlushTop(flat.x.toDouble(), flat.z.toDouble(), rail.y)
                    if (top != null) {
                        rail = Point(rail.x, top + EMBEDDED_FLUSH_LIFT, rail.z)
                        kind = TrackSectionKind.SURFACE
                    }
                }
                if (viaduct == ViaductKind.RAILWAY && (kind == TrackSectionKind.VIADUCT || kind == TrackSectionKind.EMBANKMENT) && hooks.isOverWater(rail)) {
                    kind = TrackSectionKind.BRIDGE
                }
                kinds.add(kind)
                ptsOut.add(rail)
                shown.add(!inTunnel && !clearOf.isNear(rail, PLAYER_CLEARANCE))
            }

            val run = ArrayList<Int>()
            fun lay() {
                if (run.size <= 1) {
                    run.clear()
                    return
                }
                val kind = kinds[run.first()]
                if (kind == TrackSectionKind.TUNNEL) {
                    run.clear()
                    return
                }
                var laidLine = run.map { ptsOut[it] }
                if (embedded && kind.isGroundLevel() && !hooks.roadBedIsEmpty) {
                    val flushed = hooks.flushEmbeddedLine(laidLine, isOnGround = true)
                    laidLine = flushed.points
                    if (flushed.inStreet.any { it }) {
                        for ((subPts, subInStreet) in splitEmbeddedStreetRuns(flushed.points, flushed.inStreet)) {
                            for (piece in piecesOfLine(subPts)) {
                                emittedTrackPieces.add(
                                    TrackPieceEmit(
                                        points = piece,
                                        kind = if (subInStreet) TrackSectionKind.SURFACE else kind,
                                        viaduct = viaduct,
                                        railsNear = false,
                                        from = 0f,
                                        embedded = true,
                                        gauges = gauges,
                                        flushInStreet = subInStreet,
                                    ),
                                )
                            }
                        }
                    } else {
                        val kept = ArrayList<Point>()
                        var k = 0
                        while (k < run.size) {
                            kept.add(ptsOut[run[k]])
                            k += 2
                        }
                        if (run.size % 2 == 0) kept.add(ptsOut[run.last()])
                        for (piece in piecesOfLine(kept)) {
                            emittedTrackPieces.add(
                                TrackPieceEmit(piece, kind, viaduct, railsNear = false, from = 0f, embedded = true, gauges = gauges, flushInStreet = false),
                            )
                        }
                    }
                } else {
                    val kept = ArrayList<Point>()
                    var k = 0
                    while (k < run.size) {
                        kept.add(ptsOut[run[k]])
                        k += 2
                    }
                    if (run.size % 2 == 0) kept.add(ptsOut[run.last()])
                    val isSlab = realTrackIsSlab(viaduct, kind)
                    for (piece in piecesOfLine(kept)) {
                        emittedTrackPieces.add(
                            TrackPieceEmit(piece, kind, viaduct, railsNear = false, from = 0f, embedded = false, gauges = gauges, flushInStreet = false, isSlab = isSlab),
                        )
                    }
                }
                if (kind == TrackSectionKind.SURFACE) recordRealSurfaceLine(laidLine, isLightRail = embedded)
                for (index in run) {
                    val at = path.point(distances[index])
                    state.realTrackCells.add(ChunkKey(swiftFloorInt(at.x / CELL_LENGTH), swiftFloorInt(at.y / CELL_LENGTH)))
                }
                run.clear()
            }

            for (index in distances.indices) {
                if (run.isNotEmpty() && (!shown[index] || kinds[index] != kinds[run.last()])) {
                    if (shown[index]) run.add(index)
                    lay()
                }
                if (shown[index]) run.add(index)
            }
            lay()
            return Track.singleTrack(kmOut, ptsOut, shown, kinds.map { it == TrackSectionKind.TUNNEL })
        }

        /** Exact port of `Map3DScene.Builder.realTracks(...)`. */
        fun realTracks(
            tracks: List<RailTrackEntry>,
            systems: Set<String>,
            frame: WorldFrame,
            clearOf: PlayerTrack,
            platforms: PlayerTrack = PlayerTrack.of(emptyList()),
            bought: Map<String, PlayerTrack> = emptyMap(),
            boxes: List<SharedBox>? = null,
            stationLandmarks: List<Map3DStationLevelsEngine.Station> = emptyList(),
        ): Laid {
            val laid = Laid()
            // Decision 2424: level through the stations on viaducts.
            val levels = Map3DStationLevelsEngine.around(region, tracks, frame, boxes, stationLandmarks, hooks::mapGround)
            val margin = MARGIN * METRE
            val nearMinX = region.minX - margin
            val nearMinY = region.minY - margin
            val nearMaxX = region.maxX + margin
            val nearMaxY = region.maxY + margin
            val windowLength = WINDOW * 1_000.0
            val reach = windowLength * METRE

            for (number in tracks.indices) {
                val track = tracks[number]
                if (track.system !in systems) continue
                if (boxes != null && !boxes[number].meets(nearMinX - reach, nearMinY - reach, nearMaxX + reach, nearMaxY + reach)) {
                    continue
                }
                val world = track.points.map { frame.worldPosition(it.latitude, it.longitude) }
                if (world.none {
                        it.x >= nearMinX - reach && it.x <= nearMaxX + reach && it.y >= nearMinY - reach && it.y <= nearMaxY + reach
                    }
                ) {
                    continue
                }
                data class Sample(val x: Double, val y: Double, val height: Double, val along: Double)
                val samples = ArrayList<Sample>()
                val at = ArrayList<Float>()
                var travelled = 0.0
                for (index in world.indices) {
                    if (index == 0) {
                        samples.add(Sample(world[0].x, world[0].y, track.heights[0], 0.0))
                        at.add(0f)
                        continue
                    }
                    val a = world[index - 1]
                    val b = world[index]
                    val dx = b.x - a.x
                    val dy = b.y - a.y
                    val length = StrictMath.sqrt(dx * dx + dy * dy) / METRE
                    val steps = maxOf(1, swiftCeilInt(length / SPACING))
                    for (step in 1..steps) {
                        val share = step.toDouble() / steps.toDouble()
                        samples.add(
                            Sample(
                                x = a.x + dx * share,
                                y = a.y + dy * share,
                                height = track.heights[index - 1] + (track.heights[index] - track.heights[index - 1]) * share,
                                along = travelled + length * share,
                            ),
                        )
                        at.add((index - 1).toFloat() + share.toFloat())
                    }
                    travelled += length
                }
                fun window(sample: Int): Int = swiftFloorInt(samples[sample].along / windowLength)
                val wanted = LinkedHashSet<Int>()
                for (index in samples.indices) {
                    val s = samples[index]
                    if (s.x >= nearMinX && s.x <= nearMaxX && s.y >= nearMinY && s.y <= nearMaxY) {
                        wanted.add(window(index))
                    }
                }
                if (wanted.isEmpty()) continue
                var bore: ((Double) -> Float)? = null
                if (track.kind == RailTrackKind.TUNNEL && track.heights.all { it > -TUNNEL_DEPTH.toDouble() } &&
                    samples.isNotEmpty() && samples.last().along > 0.0
                ) {
                    val start = samples.first()
                    val end = samples.last()
                    val from = point(start.x, start.y, 0.0)
                    val to = point(end.x, end.y, 0.0)
                    val aH = hooks.steadyGround(from.x, from.z) + start.height.toFloat()
                    val bH = hooks.steadyGround(to.x, to.z) + end.height.toFloat()
                    val endAlong = end.along
                    bore = { dist -> aH + (bH - aH) * (dist / endAlong).toFloat() }
                }
                val siteBought = bought[track.system]
                // Decision 2254: the high-speed stations' own heights.
                val stations = if (track.system == HighSpeedStationHeights.system) {
                    HighSpeedStationHeights.stations.map { frame.worldPosition(it.latitude, it.longitude) to it.track }
                } else {
                    emptyList()
                }
                val isLevelled = track.kind != RailTrackKind.TUNNEL && levels.holds(number)
                val viaduct = ViaductKind.of(track.system)
                val embedded = track.system in EMBEDDED_REAL_SYSTEMS
                val gauges = drawnGauges(track.system, hooks.mapGauge)
                // Decision 2466: how high the whole track is by the map alone, so
                // blocks of chunks built apart count the same spans across 256 m cuts.
                val spans = if (track.kind == RailTrackKind.TUNNEL) {
                    null
                } else {
                    pierCountSpans(
                        along = samples.map { it.along },
                        railHeights = samples.map { sample ->
                            val height = if (stations.isEmpty() || sample.height <= 0.0) {
                                sample.height
                            } else {
                                HighSpeedStationHeights.raised(
                                    sample.height,
                                    stations.map { (place, level) ->
                                        val dx = sample.x - place.x
                                        val dy = sample.y - place.y
                                        StrictMath.sqrt(dx * dx + dy * dy) / METRE to level
                                    },
                                )
                            }
                            swiftMax(height, 0.0).toFloat() + LIFTED.y
                        },
                        base = viaduct.baseSpan,
                    )
                }
                val points = arrayOfNulls<Point>(samples.size)
                val kinds = Array(samples.size) { TrackSectionKind.TUNNEL }
                val shown = BooleanArray(samples.size)
                var first = 0
                while (first < samples.size) {
                    var end = first
                    while (end + 1 < samples.size && window(end + 1) == window(first)) end += 1
                    val range = first..minOf(end + 1, samples.size - 1)
                    val curWindow = window(first)
                    first = end + 1
                    if (curWindow !in wanted) continue
                    for (index in range) {
                        if (points[index] != null) continue
                        val sample = samples[index]
                        val flat = point(sample.x, sample.y, 0.0)
                        val drawn = hooks.drawnGround(flat.x, flat.z)
                        var height = sample.height.toFloat()
                        if (stations.isNotEmpty() && track.kind != RailTrackKind.TUNNEL && sample.height > 0) {
                            height = HighSpeedStationHeights.raised(
                                sample.height,
                                stations.map { (place, level) ->
                                    val dx = sample.x - place.x
                                    val dy = sample.y - place.y
                                    StrictMath.sqrt(dx * dx + dy * dy) / METRE to level
                                },
                            ).toFloat()
                        }
                        if (isLevelled && height > 0) {
                            height = levels.raised(height.toDouble(), number, sample.along, drawn.toDouble()).toFloat()
                        }
                        val inTunnel: Boolean
                        if (bore != null) {
                            height = bore(sample.along) - drawn
                            inTunnel = height < -TUNNEL_DEPTH
                        } else {
                            inTunnel = track.kind == RailTrackKind.TUNNEL || height < -TUNNEL_DEPTH
                        }
                        var rail = Point(flat.x, drawn + (if (inTunnel) height else swiftMax(height, 0f)), flat.z) + LIFTED
                        var kind = when {
                            inTunnel -> TrackSectionKind.TUNNEL
                            height > VIADUCT_HEIGHT -> TrackSectionKind.VIADUCT
                            height > EMBANKMENT_HEIGHT -> TrackSectionKind.EMBANKMENT
                            else -> TrackSectionKind.SURFACE
                        }
                        if (embedded && kind.isGroundLevel()) {
                            val top = hooks.streetFlushTop(flat.x.toDouble(), flat.z.toDouble(), rail.y)
                            if (top != null) {
                                rail = Point(rail.x, top + EMBEDDED_FLUSH_LIFT, rail.z)
                                kind = TrackSectionKind.SURFACE
                            }
                        }
                        points[index] = rail
                        kinds[index] = kind
                        if (viaduct == ViaductKind.RAILWAY && (kind == TrackSectionKind.VIADUCT || kind == TrackSectionKind.EMBANKMENT) && hooks.isOverWater(rail)) {
                            kinds[index] = TrackSectionKind.BRIDGE
                        }
                        val before = samples[maxOf(index - 1, 0)]
                        val after = samples[minOf(index + 1, samples.size - 1)]
                        val dx = ((after.x - before.x) / METRE).toFloat()
                        val dz = ((after.y - before.y) / METRE).toFloat()
                        shown[index] = !inTunnel &&
                            !clearOf.isNear(rail, OVERLAP) &&
                            !clearOf.runsAlong(rail, dx, dz, CORRIDOR) &&
                            !platforms.runsAlong(rail, dx, dz, STATION_CORRIDOR) &&
                            (siteBought == null || !siteBought.isNear(rail, PLAYER_CLEARANCE))
                    }
                    for (index in (range.first + 1)..range.last) {
                        val a = points[index - 1] ?: continue
                        val b = points[index] ?: continue
                        laid.add(
                            Laid.Segment(
                                a = a,
                                b = b,
                                shown = shown[index - 1] && shown[index],
                                track = number,
                                from = at[index - 1],
                                to = at[index],
                                isService = track.isService,
                                isTunnel = kinds[index - 1] == TrackSectionKind.TUNNEL || kinds[index] == TrackSectionKind.TUNNEL,
                            ),
                            track.system,
                        )
                    }
                    layRealRun(
                        range = range,
                        points = points,
                        kinds = kinds,
                        shown = shown,
                        cells = samples.map { it.x to it.y },
                        along = samples.map { it.along },
                        spans = spans,
                        viaduct = viaduct,
                        gauges = gauges,
                        embedded = embedded,
                        isService = track.isService,
                    )
                }
            }
            return laid
        }

        /** Decision 2445: unbought high-speed track uses slab except ground-level yard (`isService`) tracks. */
        fun realTrackIsSlab(viaduct: ViaductKind, kind: TrackSectionKind, isService: Boolean = false): Boolean =
            viaduct == ViaductKind.HIGH_SPEED && !(isService && kind.isGroundLevel())

        private fun layRealRun(
            range: IntRange,
            points: Array<Point?>,
            kinds: Array<TrackSectionKind>,
            shown: BooleanArray,
            cells: List<Pair<Double, Double>>,
            along: List<Double>,
            spans: List<Double>?,
            viaduct: ViaductKind,
            gauges: List<Float>,
            embedded: Boolean,
            isService: Boolean = false,
        ) {
            val run = ArrayList<Int>()
            fun lay() {
                if (run.size <= 1) {
                    run.clear()
                    return
                }
                val first = run.first()
                val last = run.last()
                val kind = kinds[first]
                if (kind == TrackSectionKind.TUNNEL) {
                    run.clear()
                    return
                }
                var laidLine = run.mapNotNull { points[it] }
                if (embedded && kind.isGroundLevel() && !hooks.roadBedIsEmpty) {
                    val flushed = hooks.flushEmbeddedLine(laidLine, isOnGround = true)
                    laidLine = flushed.points
                    if (flushed.inStreet.any { it }) {
                        for ((subPts, subInStreet) in splitEmbeddedStreetRuns(flushed.points, flushed.inStreet)) {
                            for (piece in piecesOfLine(subPts)) {
                                emittedTrackPieces.add(
                                    TrackPieceEmit(
                                        points = piece,
                                        kind = if (subInStreet) TrackSectionKind.SURFACE else kind,
                                        viaduct = viaduct,
                                        railsNear = true,
                                        from = 0f,
                                        embedded = true,
                                        gauges = gauges,
                                        flushInStreet = subInStreet,
                                    ),
                                )
                            }
                        }
                    } else {
                        val kept = run.filter { (it == first || it == last || it % 2 == 0) && points[it] != null }
                        for (piece in pieces(kept, along)) {
                            emittedTrackPieces.add(
                                TrackPieceEmit(
                                    points = piece.mapNotNull { points[it] },
                                    kind = kind,
                                    viaduct = viaduct,
                                    railsNear = true,
                                    from = along[piece[0]].toFloat(),
                                    embedded = true,
                                    gauges = gauges,
                                    flushInStreet = false,
                                    spans = spans?.let { s -> piece.map { s[it] } },
                                ),
                            )
                        }
                    }
                } else {
                    val kept = run.filter { (it == first || it == last || it % 2 == 0) && points[it] != null }
                    val isSlab = realTrackIsSlab(viaduct, kind, isService)
                    for (piece in pieces(kept, along)) {
                        emittedTrackPieces.add(
                            TrackPieceEmit(
                                points = piece.mapNotNull { points[it] },
                                kind = kind,
                                viaduct = viaduct,
                                railsNear = true,
                                from = along[piece[0]].toFloat(),
                                embedded = false,
                                gauges = gauges,
                                flushInStreet = false,
                                isSlab = isSlab,
                                spans = spans?.let { s -> piece.map { s[it] } },
                            ),
                        )
                    }
                }
                if (kind == TrackSectionKind.SURFACE) recordRealSurfaceLine(laidLine, isLightRail = embedded)
                for (index in run) {
                    val c = cells[index]
                    state.realTrackCells.add(ChunkKey(swiftFloorInt(c.first / CELL_LENGTH), swiftFloorInt(c.second / CELL_LENGTH)))
                }
                run.clear()
            }
            for (index in range) {
                if (run.isNotEmpty() && (!shown[index] || kinds[index] != kinds[run.last()])) {
                    if (shown[index]) run.add(index)
                    lay()
                }
                if (shown[index]) run.add(index)
            }
            lay()
        }

        /** Exact port of `Map3DRealTrains.init(...)`. */
        fun buildRealTrains(
            traffic: RealTrainTraffic,
            railTracks: List<RailTrackEntry>? = null,
            dispatch: Dispatch? = null,
            operations: RailwayOperations? = null,
            bought: List<Pair<String, List<Coordinate>>> = emptyList(),
            frame: WorldFrame,
            playerEdges: List<List<Point>> = emptyList(),
            playerPlatforms: List<List<Point>> = emptyList(),
            boxes: List<SharedBox>? = null,
            stationLandmarks: List<Map3DStationLevelsEngine.Station> = emptyList(),
        ): RealTrains {
            val player = PlayerTrack.of(playerEdges)
            val platforms = PlayerTrack.of(playerPlatforms)
            fun site(system: String): String = RealTrainMotionEngine.SITE_SYSTEMS[system] ?: system
            if (railTracks == null) {
                val emptyLegs = traffic.lines.map { emptyMap<String, List<Leg>>() }
                val builtTracks = traffic.lines.map { line ->
                    stretches(line, frame, region).mapNotNull { stretch ->
                        realTrack(stretch, site(line.system), clearOf = player)
                    }
                }
                return RealTrains(traffic, builtTracks, emptyLegs)
            }
            val boughtTrack = LinkedHashMap<String, PlayerTrack>()
            for ((system, shape) in bought) {
                val pts = shape.map { coord ->
                    val at = frame.worldPosition(coord.latitude, coord.longitude)
                    point(at.x, at.y, 0.0)
                }
                boughtTrack.getOrPut(site(system)) { PlayerTrack.of(emptyList()) }.add(pts)
            }
            val systems = traffic.lines.mapTo(LinkedHashSet()) { site(it.system) }
            val laid = realTracks(railTracks, systems, frame, clearOf = player, platforms = platforms, bought = boughtTrack, boxes = boxes, stationLandmarks = stationLandmarks)
            val allLegs = traffic.lines.map { line ->
                if (dispatch != null && operations != null) legs(line, dispatch, operations) else emptyMap()
            }
            val builtTracks = traffic.lines.indices.map { index ->
                val line = traffic.lines[index]
                val system = site(line.system)
                val spans = LinkedHashMap<Int, ClosedFloatingPointRange<Double>>()
                for (legList in allLegs[index].values) {
                    for (leg in legList) {
                        val existing = spans[leg.path]
                        spans[leg.path] = if (existing == null) {
                            leg.km
                        } else {
                            swiftMin(existing.start, leg.km.start)..swiftMax(existing.endInclusive, leg.km.endInclusive)
                        }
                    }
                }
                val routes = if (dispatch != null) {
                    spans.keys.sorted().map { pathId ->
                        val grouped = LinkedHashMap<Int, MutableList<ClosedFloatingPointRange<Float>>>()
                        for (run in dispatch.paths[pathId]) {
                            val lo = minOf(run.from, run.to).toFloat()
                            val hi = maxOf(run.from, run.to).toFloat()
                            grouped.getOrPut(run.track) { ArrayList() }.add(lo..hi)
                        }
                        val course = if (line.system == RealForestRailwayEngine.SYSTEM) {
                            val up = allLegs[index].values.firstNotNullOfOrNull { legs -> legs.firstOrNull { it.path == pathId } }?.isUp ?: true
                            RealForestRailwayEngine.Course.of(dispatch.paths[pathId], railTracks, up)
                        } else {
                            null
                        }
                        RouteSpec(pathId, spans.getValue(pathId), grouped, course)
                    }
                } else {
                    emptyList()
                }
                val courseSegments = if (routes.any { it.course != null }) laid.segments(system) else emptyMap()
                stretches(line, frame, region).mapNotNull { stretch ->
                    laid.track(stretch, system, routes, courseSegments, ::point)
                }
            }
            return RealTrains(traffic, builtTracks, allLegs)
        }
    }

    // endregion
}
