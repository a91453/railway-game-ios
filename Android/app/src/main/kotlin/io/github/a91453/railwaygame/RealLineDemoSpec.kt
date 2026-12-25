package io.github.a91453.railwaygame

import kotlin.math.sqrt

/*
 * Decision 2126: the Android copy of iOS's `RealLineDemoSpec.swift`
 * (decision 240): what a demo of a real double-track line running its real
 * day is built from; and the two demos iOS builds from one, the High Speed
 * Rail (`HighSpeedDemo.spec`) and the Taiwan Railway's Yilan Line
 * (`TRADemo.spec`), row for row ([RealLineDemos]).
 *
 * The depots' places come from OpenStreetMap (ODbL 1.0); the High Speed
 * Rail's fares from the Ministry of Transportation and Communications' TDX
 * (Open Government Data License 1.0), as on iOS.
 *
 * Data and pure functions only: laying the track and running the day is
 * GameCore's work, and nothing here builds a world.
 * `CatalogsAndRealLineDemoSpecTest` holds it all to the Swift.
 */

/** The real railways as a demo's path reads them (iOS `RealRailways`): the lines' pieces and the stations. */
internal data class RealLineDemoRailways(val lines: List<Line>, val stations: List<Station>) {
    data class Coordinate(val latitude: Double, val longitude: Double)

    /** One piece of a line; [id] is where it is in the data. */
    data class Line(val id: Int, val name: String, val points: List<Coordinate>)

    /** A station; [id] is its system and Chinese name, `tra_sched|頭城`. */
    data class Station(val id: String, val coordinate: Coordinate)
}

/** A real depot: its name and where OpenStreetMap has its yard tracks (iOS `HighSpeedDemo.RealDepot`). */
internal data class RealLineDemoDepot(
    val english: String,
    val chinese: String,
    val latitude: Double,
    val longitude: Double,
    /** How far along the line, south, the sidings are laid from where the real yard is, in world units. */
    val shift: Double = 0.0,
    /** How many sidings are laid, when that is the real one's number; `null`, one for each set and the spare ones. */
    val sidings: Int? = null,
    /** The lines whose sets it keeps, by [RealLineDemoSpec.Kind.english]; `null`, every line's. */
    val lines: List<String>? = null,
    /** How long the real one's tracks are, in world units, when the sidings end where they do. */
    val trackLength: Double? = null,
) {
    /** iOS has no Japanese for the depots and shows the English. */
    fun title(language: AdvisorLanguage): String = language.pick(english, chinese, english)

    /** The indices in [kinds] of the lines it keeps; `null`, every line's, and also when a name is none of theirs. */
    fun lineIndices(kinds: List<RealLineDemoSpec.Kind>): List<Int>? {
        val indices = lines?.map { name -> kinds.indexOfFirst { it.english == name } } ?: return null
        return indices.takeIf { -1 !in it }
    }
}

/** What a demo of a real line is built from. Lengths are in world units, 64 to a metre. */
internal data class RealLineDemoSpec(
    /** The line's centre line, north to south, in a frame's world; empty when the railways have no such line. */
    val path: (railways: RealLineDemoRailways, frame: CatalogWorldFrame) -> List<CatalogWorldVector>,
    /** How the stations are named in the data, north to south. */
    val stationNames: List<String>,
    /** What their ids begin with (`thsr_sched|`). */
    val stationIDPrefix: String,
    /** The scheduled system whose day it runs (`thsr`). */
    val schedule: String,
    val kinds: List<Kind>,
    /** How many platform tracks each end has beside the down track's, on each side of it. */
    val endTrackSides: Ends<TrackSides>,
    /** The stations between the ends where the expresses call on the through tracks, by index. */
    val islandStations: Set<Int>,
    val depots: List<RealLineDemoDepot>,
    /** How far the track may stray from the real alignment, and how long an edge may be. */
    val tolerance: Double,
    val longestEdge: Double,
    /** The minutes of the first day the land round the stations is read in, and the game opens at. */
    val landAt: Long,
    val opensAt: Long,
    /** Whether the ramps out to the ends' tracks follow the down track through each of its nodes. */
    val rampsFollowTrack: Boolean = false,
    /** The sidings a depot has beyond one for each set that stands there on the first night. */
    val spareSidings: Int = SPARE_SIDINGS,
    /** Whether trains keep left where two ways are nearly as short. */
    val keepLeft: Boolean = false,
    /** Whether the track is laid at the heights of the real line's bridges, viaducts and tunnels. */
    val followsRealStructures: Boolean = false,
    /** How far an edge's straight grade may stray from the heights it is laid at. */
    val heightFit: Double = HEIGHT_FIT,
    /** Whether a depot north of the south end that keeps only its sets has its own track from the end's throat. */
    val depotLeads: Boolean = false,
    /** What a trip between two of its stations pays, by index, in cents; `null` pays by the kilometre. */
    val fares: List<List<Long>>? = null,
    /** The stations between the ends whose real platforms are islands, by index. Not [islandStations]. */
    val islandPlatforms: Set<Int> = emptySet(),
    /** Stations whose real islands stand between the inner and outer loops, by index. */
    val outerIslandPlatforms: Set<Int> = emptySet(),
    /** How many island platforms each end's tracks pair round. */
    val endIslands: Ends<Int> = Ends(0, 0),
) {
    /** One kind of train: a line of the demo, and the sets that run it. */
    data class Kind(
        val english: String,
        val chinese: String,
        /** The stations it calls at, by index, north to south. */
        val stops: List<Int>,
        /** The real trains it takes, by the model the data names; `null` takes any. */
        val models: Set<String>?,
        /** Its sets' type; `null`, the standard car. */
        val type: RollingStockType?,
        val cars: Int,
        val performance: RollingStockPerformance,
        /** What each set is called before its number. */
        val set: SetName,
        /** Whether it takes only the trains that run from one end to the other. */
        val endToEnd: Boolean = false,
        /** What iOS shows in Japanese: its translation table's, or the English. */
        val japanese: String = english,
    ) {
        /** The line's name. */
        fun title(language: AdvisorLanguage): String = language.pick(english, chinese, japanese)
    }

    data class SetName(val english: String, val chinese: String) {
        /** The name of set [number]; iOS has no Japanese for these and shows the English. */
        fun title(number: Int, language: AdvisorLanguage): String =
            language.pick("$english $number", "$chinese $number", "$english $number")
    }

    /** Something each end of the line has. */
    data class Ends<T>(val north: T, val south: T)

    data class TrackSides(val east: Int, val west: Int)

    /** The system its line is of (`thsr_sched`), as its stations' ids name it. */
    val system: String get() = stationIDPrefix.dropLast(1)

    /** The gauge its track is laid at, the real line's; `null` for a system that has none, laid at the default. */
    val gauge: RollingStockTrackGauge? get() = RollingStockTrackGauge.ofRealLine(system)

    /** Cars of the longest sets: every platform takes them. */
    val cars: Int get() = kinds.maxOfOrNull { it.cars } ?: 1

    /** A platform takes a car more than the longest set has. */
    val platformLength: Long get() = (cars + 1) * CAR_LENGTH

    /** How long each siding of a depot runs past its ladder: a platform with a margin either side, and a ramp. */
    val sidingRun: Double get() = platformLength.toDouble() + 2 * PLATFORM_MARGIN + RAMP_LENGTH

    companion object {
        const val METRE = CatalogWorldFrame.UNITS_PER_METRE

        /** A car's length in a world without real car lengths (iOS `Train.carLength`). */
        const val CAR_LENGTH = 1_024L

        /** Room left between a platform and the nearest node (iOS `RealWorldDemo.platformMargin`). */
        const val PLATFORM_MARGIN = 16.0 * METRE

        /** iOS `HighSpeedDemo.rampLength`. */
        const val RAMP_LENGTH = 100.0 * METRE

        /** iOS `HighSpeedDemo.spareSidings`. */
        const val SPARE_SIDINGS = 1

        /** iOS `TrackRise.fit`. */
        const val HEIGHT_FIT = 1.0 * METRE
    }
}

/** A line through surveyed points, measured along its way (iOS `WorldPath`, as far as the demos need it). */
internal class RealLineDemoPath(points: List<CatalogWorldVector>) {
    /** The points, without those that repeat the one before to within a centimetre. */
    val points: List<CatalogWorldVector>

    /** The distance along the path to each point. */
    private val distances: DoubleArray

    init {
        require(points.isNotEmpty()) { "A path has at least one point." }
        val kept = ArrayList<CatalogWorldVector>()
        for (point in points) if (kept.isEmpty() || distance(kept.last(), point) >= 0.64) kept.add(point)
        this.points = kept
        distances = DoubleArray(kept.size)
        for (index in 1 until kept.size) distances[index] = distances[index - 1] + distance(kept[index - 1], kept[index])
    }

    val length: Double get() = distances.last()

    /** The point [along] the path, the ends beyond it. */
    fun point(along: Double): CatalogWorldVector {
        val at = along.coerceIn(0.0, length)
        val index = distances.indexOfLast { it <= at }
        if (index >= points.size - 1) return points.last()
        val a = distances[index]
        val b = distances[index + 1]
        val t = if (b > a) (at - a) / (b - a) else 0.0
        val from = points[index]
        val to = points[index + 1]
        return CatalogWorldVector(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t)
    }

    /** How far along the path its point nearest [point] lies, the first of equals. */
    fun project(point: CatalogWorldVector): Double {
        var along = 0.0
        var away = Double.POSITIVE_INFINITY
        for (index in 0 until points.size - 1) {
            val a = points[index]
            val alongX = points[index + 1].x - a.x
            val alongY = points[index + 1].y - a.y
            val squared = alongX * alongX + alongY * alongY
            val t = if (squared > 0) (((point.x - a.x) * alongX + (point.y - a.y) * alongY) / squared).coerceIn(0.0, 1.0) else 0.0
            val here = distance(CatalogWorldVector(a.x + alongX * t, a.y + alongY * t), point)
            if (here < away) {
                away = here
                along = distances[index] + t * (distances[index + 1] - distances[index])
            }
        }
        return along
    }

    /** The path's points from [start] to [end] along it, the ends included. */
    fun points(start: Double, end: Double): List<CatalogWorldVector> {
        val from = start.coerceIn(0.0, length)
        val to = end.coerceIn(0.0, length)
        return listOf(point(from)) + points.filterIndexed { index, _ -> distances[index] > from && distances[index] < to } + point(to)
    }

    private fun distance(a: CatalogWorldVector, b: CatalogWorldVector): Double {
        val dx = a.x - b.x
        val dy = a.y - b.y
        return sqrt(dx * dx + dy * dy)
    }
}

/** The two demos iOS builds from a [RealLineDemoSpec]. */
internal object RealLineDemos {
    private const val METRE = RealLineDemoSpec.METRE

    /** The world both are laid in: the whole of Taiwan (iOS `WholeTaiwan`'s anchor and bounds). */
    val frame = CatalogWorldFrame(CatalogGeoAnchor(236_116_811, 1_206_500_000), CatalogWorldBounds(18_278_391, 24_938_704))

    /** The High Speed Rail's standard car fares in New Taiwan dollars, by station, north to south (decision 325). */
    val highSpeedFaresInDollars: List<List<Long>> = listOf(
        listOf(0, 40, 70, 200, 330, 480, 750, 870, 970, 1120, 1390, 1530), // 南港
        listOf(40, 0, 40, 160, 290, 430, 700, 820, 930, 1080, 1350, 1490), // 台北
        listOf(70, 40, 0, 130, 260, 400, 670, 790, 900, 1050, 1320, 1460), // 板橋
        listOf(200, 160, 130, 0, 130, 280, 540, 670, 780, 920, 1190, 1330), // 桃園
        listOf(330, 290, 260, 130, 0, 140, 410, 540, 640, 790, 1060, 1200), // 新竹
        listOf(480, 430, 400, 280, 140, 0, 270, 390, 500, 640, 920, 1060), // 苗栗
        listOf(750, 700, 670, 540, 410, 270, 0, 130, 230, 380, 650, 790), // 台中
        listOf(870, 820, 790, 670, 540, 390, 130, 0, 110, 250, 530, 670), // 彰化
        listOf(970, 930, 900, 780, 640, 500, 230, 110, 0, 150, 420, 560), // 雲林
        listOf(1120, 1080, 1050, 920, 790, 640, 380, 250, 150, 0, 280, 410), // 嘉義
        listOf(1390, 1350, 1320, 1190, 1060, 920, 650, 530, 420, 280, 0, 140), // 台南
        listOf(1530, 1490, 1460, 1330, 1200, 1060, 790, 670, 560, 410, 140, 0), // 左營
    )

    private fun highSpeedKind(english: String, chinese: String, stops: List<Int>) = RealLineDemoSpec.Kind(
        english, chinese, stops, models = null, type = RollingStockType.HIGH_SPEED, cars = 12,
        performance = RollingStockPerformance.HIGH_SPEED, set = RealLineDemoSpec.SetName("THSR", "高鐵"),
    )

    /** The High Speed Rail, Nangang to Zuoying (iOS `HighSpeedDemo.spec`). */
    val highSpeed = RealLineDemoSpec(
        path = { railways, frame ->
            // The line's pieces in the data's order, each beginning where the one before ends.
            railways.lines.filter { it.name == "高鐵" }.sortedBy { it.id }
                .flatMap { line -> line.points.map { frame.worldPosition(it.latitude, it.longitude) } }
        },
        stationNames = listOf("南港", "台北", "板橋", "桃園", "新竹", "苗栗", "台中", "彰化", "雲林", "嘉義", "台南", "左營"),
        stationIDPrefix = "thsr_sched|",
        schedule = "thsr",
        kinds = listOf(
            highSpeedKind("THSR All Stops", "高鐵 各站停車", (0 until 12).toList()),
            highSpeedKind("THSR Nine Stops", "高鐵 九站停車", listOf(0, 1, 2, 3, 4, 6, 9, 10, 11)),
            highSpeedKind("THSR Five Stops", "高鐵 五站停車", listOf(0, 1, 2, 6, 11)),
        ),
        // Nangang's six platform tracks and Zuoying's eight, one of each the down track's.
        endTrackSides = RealLineDemoSpec.Ends(
            north = RealLineDemoSpec.TrackSides(east = 3, west = 2), south = RealLineDemoSpec.TrackSides(east = 4, west = 3),
        ),
        islandStations = setOf(1, 2),
        depots = listOf(
            RealLineDemoDepot(
                "Nangang Sidings", "南港留置線", 25.054203, 121.615057, sidings = 8, lines = listOf("THSR All Stops", "THSR Nine Stops"),
            ),
            RealLineDemoDepot(
                "Liujia Depot", "六家基地", 24.798603, 121.042793, sidings = 8, lines = listOf("THSR Five Stops"), trackLength = 420 * METRE,
            ),
            RealLineDemoDepot("Wuri Depot", "烏日機廠", 24.093566, 120.624164),
            RealLineDemoDepot("Zuoying Depot", "左營機廠", 22.696992, 120.318536),
        ),
        tolerance = 10 * METRE,
        longestEdge = 4_000 * METRE,
        landAt = 5 * 60 + 30,
        opensAt = 7 * 60,
        followsRealStructures = true,
        heightFit = 2 * METRE,
        depotLeads = true,
        fares = highSpeedFaresInDollars.map { row -> row.map { it * 100 } },
        islandPlatforms = setOf(1, 2),
        outerIslandPlatforms = setOf(6),
        endIslands = RealLineDemoSpec.Ends(north = 0, south = 3),
    )

    /** How far beyond Toucheng and Su'aoxin the Yilan Line's track runs. */
    val yilanRunOn = RealLineDemoSpec.Ends(north = 3_000 * METRE, south = 1_500 * METRE)

    /** The Taiwan Railway's Yilan Line, Toucheng to Su'aoxin (iOS `TRADemo.spec`). */
    val yilan: RealLineDemoSpec = run {
        val allStops = (0 until 10).toList()
        val localExpress = listOf(0, 2, 4, 7, 8, 9)
        val yilanLuodong = listOf(0, 4, 7, 9)
        val jiaoxi = listOf(0, 2, 4, 7, 9)
        val local = setOf("區間車")
        val expressLocal = setOf("區間快")
        val emu3000 = setOf("自強(3000障)", "自強(3000親障)")
        val puyuma = setOf("自強(普,障)")
        val emu3000Set = RealLineDemoSpec.SetName("EMU3000", "EMU3000")
        val puyumaSet = RealLineDemoSpec.SetName("Puyuma", "普悠瑪")
        RealLineDemoSpec(
            path = ::yilanPath,
            stationNames = listOf("頭城", "頂埔", "礁溪", "四城", "宜蘭", "二結", "中里", "羅東", "冬山", "蘇澳新"),
            stationIDPrefix = "tra_sched|",
            schedule = "tra-yilan",
            kinds = listOf(
                // The local expresses that turn back at Yilan or Luodong run as locals, with the same sets.
                RealLineDemoSpec.Kind(
                    "TRA Local", "台鐵 區間車", allStops, local + expressLocal, null, 8, RollingStockPerformance.EMU800,
                    RealLineDemoSpec.SetName("Local", "區間車"), japanese = "台鉄 Local",
                ),
                RealLineDemoSpec.Kind(
                    "TRA Local Express", "台鐵 區間快", localExpress, expressLocal, null, 8, RollingStockPerformance.EMU800,
                    RealLineDemoSpec.SetName("Local Express", "區間快"), endToEnd = true, japanese = "台鉄 Local Express",
                ),
                RealLineDemoSpec.Kind(
                    "TRA EMU3000 (Yilan, Luodong)", "台鐵 EMU3000（宜蘭、羅東）", yilanLuodong, emu3000, RollingStockType.EMU3000, 12,
                    RollingStockPerformance.EMU3000, emu3000Set, japanese = "台鉄 EMU3000 (Yilan, Luodong)",
                ),
                RealLineDemoSpec.Kind(
                    "TRA EMU3000 (Jiaoxi, Yilan, Luodong)", "台鐵 EMU3000（礁溪、宜蘭、羅東）", jiaoxi, emu3000, RollingStockType.EMU3000, 12,
                    RollingStockPerformance.EMU3000, emu3000Set, japanese = "台鉄 EMU3000 (Jiaoxi, Yilan, Luodong)",
                ),
                RealLineDemoSpec.Kind(
                    "TRA Puyuma (Yilan, Luodong)", "台鐵 普悠瑪（宜蘭、羅東）", yilanLuodong, puyuma, null, 8,
                    RollingStockPerformance.TILTING_PUYUMA, puyumaSet, japanese = "台鉄 Puyuma (Yilan, Luodong)",
                ),
                RealLineDemoSpec.Kind(
                    "TRA Puyuma (Jiaoxi, Yilan, Luodong)", "台鐵 普悠瑪（礁溪、宜蘭、羅東）", jiaoxi, puyuma, null, 8,
                    RollingStockPerformance.TILTING_PUYUMA, puyumaSet, japanese = "台鉄 Puyuma (Jiaoxi, Yilan, Luodong)",
                ),
                RealLineDemoSpec.Kind(
                    "TRA Taroko", "台鐵 太魯閣", yilanLuodong, setOf("自強(太,障)"), null, 8, RollingStockPerformance.TILTING_TAROKO,
                    RealLineDemoSpec.SetName("Taroko", "太魯閣"), japanese = "台鉄 Taroko",
                ),
                RealLineDemoSpec.Kind(
                    "TRA Tze-Chiang", "台鐵 自強／莒光", jiaoxi, setOf("自強(PP障)", "自強(PP障12)", "自強(D31)", "自強(商專)", "莒光"), null, 12,
                    RollingStockPerformance.PUSH_PULL, RealLineDemoSpec.SetName("Tze-Chiang", "自強"), japanese = "台鉄 Tze-Chiang",
                ),
            ),
            endTrackSides = RealLineDemoSpec.Ends(
                north = RealLineDemoSpec.TrackSides(east = 3, west = 1), south = RealLineDemoSpec.TrackSides(east = 4, west = 1),
            ),
            // Jiaoxi, Yilan and Luodong.
            islandStations = setOf(2, 4, 7),
            depots = listOf(
                // The demo's own: OpenStreetMap has no yard by Toucheng. The other two are real yards.
                RealLineDemoDepot("North End Sidings", "北端留置線", 24.867724, 121.829668),
                RealLineDemoDepot("Yilan Sidings", "宜蘭側線", 24.754210, 121.758450, shift = 2_500 * METRE),
                RealLineDemoDepot("Su'aoxin Sidings", "蘇澳新側線", 24.610150, 121.827340, shift = -3_400 * METRE),
            ),
            tolerance = 5 * METRE,
            longestEdge = 2_000 * METRE,
            landAt = 4 * 60 + 30,
            opensAt = 7 * 60,
            rampsFollowTrack = true,
            spareSidings = 4,
            keepLeft = true,
            followsRealStructures = true,
            islandPlatforms = setOf(2, 4, 5, 6),
            endIslands = RealLineDemoSpec.Ends(north = 1, south = 1),
        )
    }

    /** The data's Yilan Line runs from Su'ao north: reversed, from north of Toucheng to south of Su'aoxin. */
    private fun yilanPath(railways: RealLineDemoRailways, frame: CatalogWorldFrame): List<CatalogWorldVector> {
        val line = railways.lines.firstOrNull { it.name.startsWith("宜蘭線") } ?: return emptyList()
        val path = RealLineDemoPath(line.points.reversed().map { frame.worldPosition(it.latitude, it.longitude) })
        fun along(name: String): Double? = railways.stations.firstOrNull { it.id == "tra_sched|$name" }
            ?.let { path.project(frame.worldPosition(it.coordinate.latitude, it.coordinate.longitude)) }
        val north = along("頭城") ?: return emptyList()
        val south = along("蘇澳新") ?: return emptyList()
        return path.points(maxOf(0.0, north - yilanRunOn.north), minOf(path.length, south + yilanRunOn.south))
    }
}
