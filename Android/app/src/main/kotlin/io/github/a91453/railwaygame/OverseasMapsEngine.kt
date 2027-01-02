package io.github.a91453.railwaygame

import java.io.File
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.text.Normalizer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

/** Decision 2208. Pure map selection, pack, layout and expansion rules from OverseasMaps.swift. */
internal object OverseasMapsEngine {
    data class Coordinate(val latitude: Double, val longitude: Double)

    enum class OverseasMap(
        val system: String, val packFolder: String, val arrival: Coordinate, vararg others: String,
    ) {
        hongKong("hkmtr", "hongkong", Coordinate(22.315901, 113.936517)),
        rovaniemi("vr", "rovaniemi", Coordinate(66.498045, 25.705274)),
        fukuoka(
            "fksubway", "fukuoka", Coordinate(33.597347, 130.448069),
            "kyushushinkansen", "jrkyushu", "sanyoshinkansen", "kumamotocity", "nagasakitram",
            "kagoshimatram", "kitakyushumonorail",
        ),
        kansai(
            "osakametro", "kansai", Coordinate(34.703411, 135.497588),
            "sanyoshinkansen", "tokaidoshinkansen", "jrwest", "hankyu", "hanshin", "kintetsu", "keihan", "nankai",
        ),
        tokyo("jreast", "tokyo", Coordinate(35.6812588, 139.7662166));

        val systems = listOf(system, *others)
        val namesInLatin get() = this == rovaniemi
        val opensByFlights get() = this != rovaniemi

        companion object {
            val sectionStations = mapOf(
                kansai to mapOf("sanyoshinkansen" to listOf("新大阪", "新神戶", "新神戸", "西明石", "姬路", "姫路")),
            )

            fun map(id: String): OverseasMap? = entries.firstOrNull { id in it.systems }

            fun map(id: String, station: String): OverseasMap? {
                val holders = entries.filter { id in it.systems }
                if (holders.size < 2) return holders.firstOrNull()
                var key = Normalizer.normalize(station, Normalizer.Form.NFKC).replace('臺', '台')
                if (key.startsWith("高鐵") || key.startsWith("台鐵")) key = key.drop(2)
                for (suffix in listOf("火車站", "車站", "站")) key = key.removeSuffix(suffix)
                key = RailDiscoveryEngine.SwiftText.trimmed(key).filterNot { it.isWhitespace() || it == '\u0085' }
                return holders.firstOrNull { sectionStations[it]?.get(id)?.contains(key) == true } ?: holders.first()
            }
        }
    }

    val open = setOf(OverseasMap.hongKong, OverseasMap.rovaniemi, OverseasMap.fukuoka, OverseasMap.kansai)

    class Bundle(private val resources: File) {
        private fun folder(city: OverseasMap) = File(resources, "MapPacks/${city.packFolder}")
        private val carried by lazy {
            OverseasMap.entries.mapNotNull { city ->
                folder(city).takeIf(MapPack::isWhole)?.let { city to MapPack(it) }
            }.toMap()
        }

        fun bundled(city: OverseasMap) = carried[city]
        fun carriedManifest(city: OverseasMap) = optional { File(folder(city), "pack.json").readBytes() }
        val openForDebug get() = open + carried.keys
    }

    private inline fun <T> optional(read: () -> T): T? = try {
        read()
    } catch (_: Exception) {
        null
    }

    private fun Any?.members() = this as? Map<*, *> ?: throw IllegalArgumentException("Expected JSON object")
    private fun Map<*, *>.number(key: String) =
        (get(key) as? StyleJsonNumber)?.text?.toDouble()?.takeIf { it.isFinite() }
            ?: throw IllegalArgumentException("Expected finite $key")

    private fun Map<*, *>.objects(key: String): List<Map<*, *>> =
        when (val value = get(key)) {
            null -> emptyList()
            is List<*> -> value.map { it.members() }
            else -> throw IllegalArgumentException("Expected array $key")
        }

    private fun parse(data: ByteArray) = StyleJson.parse(data.decodeToString(throwOnInvalidSequence = true)).members()

    class MapPack(
        val root: File, val locatedFiles: Map<String, File> = emptyMap(), val activeParts: Set<String>? = null,
    ) {
        fun url(name: String) = locatedFiles[name] ?: place(name, root)
        fun file(name: String, ext: String) = url("$name.$ext").readBytes()
        val listedFiles get() = optional { listedFiles(file("pack", "json")) }.orEmpty()

        fun files(name: String): List<File> {
            val parts = listedFiles.filter {
                '/' in it && File(it).name == name && (activeParts == null || it.substringBefore('/') in activeParts)
            }
            return (listOf(name) + parts).map(::url).filter(File::exists)
        }

        val baseMapFile get() = url("basemap.pmtiles").takeIf(File::exists)
        val baseMapFiles get() = files("basemap.pmtiles")
        val buildingsFile get() = url("buildings.pmtiles").takeIf(File::exists)
        val buildingsFiles get() = files("buildings.pmtiles")
        val terrainFile get() = url("terrain.pmtiles").takeIf(File::exists)
        fun extent() = extent(file("pack", "json"))

        fun <T> airfields(decode: (ByteArray) -> T) = optional { decode(file("airfields", "json")) }

        fun <T, A> noBuildLand(
            decode: (ByteArray) -> T, airfields: ((ByteArray) -> A)? = null, attach: (T, A?) -> T,
        ): T? {
            val land = optional { decode(file("no_build", "json")) } ?: return null
            return if (airfields == null) land else attach(land, this.airfields(airfields))
        }

        companion object {
            fun place(name: String, root: File) = File(if ('/' in name) root.absoluteFile.parentFile else root, name)
            fun listedFiles(manifest: ByteArray): List<String> {
                val json = parse(manifest)
                if ("files" !in json) return emptyList()
                // Swift's empty FileEntry decodes any value, including null. Only the keys matter.
                return json["files"].members().keys.map { it as String }.sorted()
            }

            fun isWhole(folder: File): Boolean {
                val names = optional { listedFiles(File(folder, "pack.json").readBytes()) } ?: return false
                return names.isNotEmpty() && names.all { place(it, folder).exists() }
            }

            fun checkGrowth(earlier: List<Extent>, extent: Extent) {
                for ((a, b) in (earlier + extent).zipWithNext()) {
                    require(a.north == b.north && a.west == b.west && a.south >= b.south && a.east <= b.east &&
                        (a.south != b.south || a.east != b.east)) { "Expected north-west growth" }
                }
            }

            fun extent(manifest: ByteArray) = extents(manifest).extent
            fun extents(manifest: ByteArray): Stages {
                val data = parse(manifest)
                val current = stages(data)
                starts(data)
                data.objects("older").forEach { stages(it) }
                return current.checked()
            }
        }
    }

    data class Stages(val extent: Extent, val earlier: List<Extent>) {
        fun checked() = apply { MapPack.checkGrowth(earlier, extent) }
    }

    private fun stages(data: Map<*, *>): Stages {
        fun read(m: Map<*, *>) = Extent(m.number("north"), m.number("south"), m.number("west"), m.number("east"))
        return Stages(read(data["extent"].members()), data.objects("earlier").map(::read))
    }

    private fun starts(data: Map<*, *>) = data.objects("starts").map {
        Start(it["name"] as String, it["english"] as String, Coordinate(it.number("latitude"), it.number("longitude")))
    }

    private const val POINTS = 268_435_456.0
    private const val DEGREE = 10_000_000.0
    private const val LENGTH = MapExpansion.TILE_LENGTH
    private fun x(lon: Double) = (lon + 180) / 360 * POINTS
    private fun y(lat: Double): Double {
        val sine = sin(lat * PI / 180)
        return (0.5 - ln((1 + sine) / (1 - sine)) / (4 * PI)) * POINTS
    }

    private fun latitude(y: Double) = asin(tanh((0.5 - y / POINTS) * 2 * PI)) * 180 / PI
    private fun rounded(value: Double) = if (value < 0) ceil(value - 0.5).toLong() else floor(value + 0.5).toLong()

    private class Frame(anchor: GeoAnchor, bounds: CatalogWorldBounds) {
        val midX = bounds.width / 2.0
        val midY = bounds.height / 2.0
        private val lat = anchor.latitude / DEGREE
        private val lon = anchor.longitude / DEGREE
        private val scale = POINTS / (2 * PI * 6_378_137.0 * cos(lat * PI / 180))
        fun position(latitude: Double, longitude: Double) =
            midX + (x(longitude) - x(lon)) / scale * 64 to midY + (y(latitude) - y(lat)) / scale * 64

        fun coordinate(wx: Double, wy: Double) = Coordinate(
            latitude(y(lat) + (wy - midY) / 64 * scale),
            (x(lon) + (wx - midX) / 64 * scale) / POINTS * 360 - 180,
        )
    }

    data class Extent(val north: Double, val south: Double, val west: Double, val east: Double) {
        fun holds(latitude: Double, longitude: Double) = latitude in south..north && longitude in west..east

        val anchor: GeoAnchor? get() {
            if (!(north > south && east > west && north < 85 && south > -85 && west >= -180 && east <= 180)) return null
            val lon = rounded((west + east) / 2 * DEGREE)
            return GeoAnchor.create(
                rounded(latitude((y(north) + y(south)) / 2) * DEGREE),
                if (lon == GeoAnchor.LONGITUDE_LIMIT) -lon else lon,
            )
        }

        val bounds: CatalogWorldBounds? get() {
            val frame = Frame(anchor ?: return null, CatalogWorldBounds.STANDARD)
            val (left, top) = frame.position(north, west)
            val (right, bottom) = frame.position(south, east)
            fun size(a: Double, b: Double, mid: Double) = ceil(2 * maxOf(abs(a - mid), abs(b - mid))).toLong()
            return optional { CatalogWorldBounds(size(left, right, frame.midX), size(top, bottom, frame.midY)) }
        }
    }

    data class Start(val name: String, val englishName: String, val coordinate: Coordinate)

    data class Layout(
        val anchor: GeoAnchor, val bounds: CatalogWorldBounds, val earlier: List<CatalogWorldBounds>,
        val starts: List<Start>, val older: List<Layout>,
    ) {
        val start get() = starts.firstOrNull()?.coordinate
        val anchorBounds get() = earlier.firstOrNull()
        fun holds(world: MapRulesWorld) = layout(world) != null
        fun layout(world: MapRulesWorld): Layout? {
            if (world.geoAnchor == anchor) {
                if (world.bounds == bounds && world.geoAnchorBounds == anchorBounds) return this
                if (earlier.indices.any {
                        world.bounds == earlier[it] && world.geoAnchorBounds == (if (it == 0) null else anchorBounds)
                    }) return this
            }
            return older.firstNotNullOfOrNull { it.layout(world) }
        }

        val startTiles get() = startTiles(0)
        fun startTiles(index: Int): List<ZoningTile> {
            val point = (starts.getOrNull(index) ?: starts.firstOrNull())?.coordinate
            val size = if (point == null) anchorBounds ?: bounds else bounds
            val rows = (size.height + LENGTH - 1) / LENGTH
            val columns = (size.width + LENGTH - 1) / LENGTH
            fun tiles(r: LongRange, c: LongRange) = r.flatMap { row -> c.map { ZoningTile(row, it) } }
            if (point == null) return tiles(0L until rows, 0L until columns)
            val (x, y) = Frame(anchor, bounds).position(point.latitude, point.longitude)
            fun pair(at: Double, count: Long): LongRange {
                val first = (rounded(at / LENGTH) - 1).coerceIn(0L, maxOf(0L, count - 2))
                return first until minOf(first + 2, count)
            }
            return tiles(pair(y, rows), pair(x, columns))
        }

        companion object {
            fun fromManifest(manifest: ByteArray): Layout? = optional {
                val data = parse(manifest)
                val older = data.objects("older").map { requireNotNull(create(stages(it).checked())) }
                create(stages(data).checked(), starts(data), older)
            }

            fun create(stages: Stages, starts: List<Start> = emptyList(), older: List<Layout> = emptyList()): Layout? {
                val all = stages.earlier + stages.extent
                val anchor = all.first().anchor ?: return null
                var bounds = all.first().bounds ?: return null
                val frame = Frame(anchor, bounds)
                val earlier = mutableListOf<CatalogWorldBounds>()
                for (stage in all.drop(1)) {
                    val (x, y) = frame.position(stage.south, stage.east)
                    if (!x.isFinite() || !y.isFinite()) return null
                    earlier.add(bounds)
                    bounds = optional {
                        CatalogWorldBounds(maxOf(bounds.width, ceil(x).toLong()), maxOf(bounds.height, ceil(y).toLong()))
                    } ?: return null
                }
                return Layout(anchor, bounds, earlier, starts, older)
            }
        }
    }

    data class OverseasPlace(val city: OverseasMap, val layout: Layout) {
        val anchor get() = layout.anchor
        val bounds get() = layout.bounds
        fun holds(world: MapRulesWorld) = layout.holds(world)

        companion object {
            fun fromManifest(city: OverseasMap, manifest: ByteArray) =
                Layout.fromManifest(manifest)?.let { OverseasPlace(city, it) }
        }
    }

    data class Cell(val centerLatitude: Double, val centerLongitude: Double, val count: Long)

    fun interface Population {
        fun cells(extent: Extent): Sequence<Cell>
    }

    /** The grid implementations live outside OverseasMaps.swift. Their decoders may reject corrupt data. */
    interface GridReader<T : Any> {
        fun population(data: ByteArray): Population
        fun decode(file: String, data: ByteArray): T
        fun streetLevels(files: List<File>): T?
    }

    data class Heights<T>(val grid: T, val streetLevels: T?, val footbridges: T?, val slopes: T?)

    class OverseasGround<T : Any>(
        val city: OverseasMap, val layout: Layout, val extent: Extent, val population: Population?,
        val baseMaps: List<ByteBuffer>, val water: T?, val heights: Heights<T>?, val landCover: T?, val placeNames: T?,
    ) {
        val anchor get() = layout.anchor
        val bounds get() = layout.bounds
        val baseMap get() = baseMaps.firstOrNull()
        fun covers(anchor: GeoAnchor) = extent.holds(anchor.latitude / DEGREE, anchor.longitude / DEGREE)
        fun holds(world: MapRulesWorld) = layout.holds(world)

        fun grown(world: MapRulesWorld): MapRulesWorld? {
            val target = layout.layout(world) ?: return null
            if (world.bounds == target.bounds) return null
            val grown = (MapGrowthEngine.growMap(world, target.bounds) as? GameErrorOutcome.Done)?.value ?: return null
            return if (grown.mapExpansion == null && !grown.wholeMapOpen) grant(grown, target.startTiles) else grown
        }

        internal fun grant(world: MapRulesWorld, tiles: List<ZoningTile>) =
            (MapExpansionEngine.enableMapExpansion(world, tiles, null, ridersStep(tiles, world)) as? GameErrorOutcome.Done)?.value

        fun ridersStep(tiles: List<ZoningTile>, world: MapRulesWorld): Long {
            val anchor = world.geoAnchor
            if (population == null || anchor == null || tiles.isEmpty()) return MapExpansion.STANDARD_RIDERS_STEP
            val frame = Frame(anchor, world.geoAnchorBounds ?: world.bounds)
            val length = LENGTH.toDouble()
            val nw = frame.coordinate(tiles.minOf { it.column } * length, tiles.minOf { it.row } * length)
            val se = frame.coordinate(
                minOf((tiles.maxOf { it.column } + 1) * length, world.bounds.width.toDouble()),
                minOf((tiles.maxOf { it.row } + 1) * length, world.bounds.height.toDouble()),
            )
            val area = Extent(nw.latitude, se.latitude, nw.longitude, se.longitude)
            val residents = population.cells(area).filter { area.holds(it.centerLatitude, it.centerLongitude) }
                .fold(0L) { sum, cell -> Math.addExact(sum, cell.count) }
            val trips = residents.coerceIn(0L, 1L shl 40) * 40 / 100
            return (100 * sqrt(trips.toDouble()).toLong() / 1000 * 1000).coerceIn(5000L, MapExpansion.STANDARD_RIDERS_STEP)
        }

        companion object {
            fun <T : Any> load(city: OverseasMap, pack: MapPack, reader: GridReader<T>): OverseasGround<T> {
                val manifest = pack.file("pack", "json")
                val extent = MapPack.extent(manifest)
                val layout = requireNotNull(Layout.fromManifest(manifest)) { "MapPacks/${city.packFolder}/pack.json: extent" }
                val listed = MapPack.listedFiles(manifest).toSet()

                fun <G> grid(file: String, required: Boolean, decode: (ByteArray) -> G): G? {
                    val path = pack.url(file)
                    if (file !in listed) return optional { decode(path.readBytes()) }
                    if (!required && !path.exists()) return null
                    return try {
                        decode(path.readBytes())
                    } catch (error: Exception) {
                        throw IllegalArgumentException("MapPacks/${city.packFolder}/$file", error)
                    }
                }

                fun layer(file: String, required: Boolean = false) = grid(file, required) { reader.decode(file, it) }
                val population = grid("population.json", true, reader::population)
                // The pack can contain several large PMTiles archives. Keep them off the JVM heap.
                val baseMaps = pack.baseMapFiles.mapNotNull { file ->
                    optional {
                        file.inputStream().channel.use { it.map(FileChannel.MapMode.READ_ONLY, 0L, it.size()) }
                    }
                }
                val water = layer("water.json", true)
                val heights = layer("heights.dat", true)?.let {
                    Heights(it, reader.streetLevels(pack.files("road_levels.dat")), layer("footbridges.dat"), layer("slopes.dat"))
                }
                return OverseasGround(
                    city, layout, extent, population, baseMaps, water, heights, layer("landcover.dat"), layer("place_names.json"),
                )
            }
        }
    }

    /** Map state plus the parameters passed on to the game's new-world factory. */
    data class NewGame(val world: MapRulesWorld, val eventSeed: UInt, val farDemand: Boolean, val outsideConnections: Boolean)

    fun newOverseasGame(
        ground: OverseasGround<*>, balance: Money = Money(900_000_000L), eventSeed: UInt = 1u, start: Int = 0,
    ): NewGame {
        val layout = ground.layout
        val world = MapRulesWorld(
            layout.anchorBounds ?: layout.bounds, layout.anchor, economy = GameEconomy(balance), landBlocks = emptyList(),
        )
        // Growth grants the first start before the explicit start index is consulted.
        val opened = ground.grown(world) ?: if (layout.starts.isEmpty()) world else ground.grant(world, layout.startTiles(start)) ?: world
        // Decision 2565: not Rovaniemi, a town of 60,000 with forest round it.
        return NewGame(opened, eventSeed, farDemand = true, outsideConnections = ground.city != OverseasMap.rovaniemi)
    }

    data class RailwaySystem(val id: String, val english: String, val chinese: String, val lineColors: Map<String, Int>) {
        val namesInLatin get() = OverseasMap.map(id)?.namesInLatin == true
    }

    enum class Tier { branch, lightRail, metro }

    data class BranchLine(
        val system: String, val network: String, val english: String, val chinese: String,
        val shares: String?, val tier: Tier, val leavesALine: Boolean,
    ) {
        val id get() = "$system:$network"
        val sharesALane get() = sharesALane(id)
    }

    data class RealLineLane(
        val beside: String, val offset: Double, val turnCosine: Double = 0.8, val sharesIslands: Boolean = false,
        /** Decision 2305: the stretch it shares the other's track along. */
        val shared: Shared? = null,
    ) {
        /**
         * Decision 2305: two lines on one pair of tracks between two stations both call at (iOS `RealLineLane.Shared`):
         * where short of [from] the second track moves off the first ([spreads]) and the height it goes under the
         * other's at, how far past the platforms the tracks have closed onto the other's drawing, where short of [to]
         * they part from it ([opens]) and where the second comes back over the other's no lower than [over]. In metres.
         */
        data class Shared(
            val from: String, val to: String, val spreads: Stretch, val under: Double, val closes: Double,
            val opens: Stretch, val returns: Stretch, val over: Double,
        )

        data class Stretch(val begins: Double, val ends: Double)
    }

    val overseas = mapOf(
        OverseasMap.hongKong to RailwaySystem("hkmtr", "MTR", "港鐵", mapOf(
            "hkmtr|AEL" to 0x00888A, "hkmtr|TCL" to 0xF7943E,
            "hkmtr|TML" to 0x923011, "hkmtr|EAL" to 0x53B7E8,
            "hkmtr|EAL_LMC" to 0x53B7E8, "hkmtr|TWL" to 0xED1D24,
            "hkmtr|ISL" to 0x007DC5, "hkmtr|KTL" to 0x00AB4E,
            "hkmtr|TKL" to 0x7D499D, "hkmtr|TKL_LHP" to 0x7D499D,
            "hkmtr|SIL" to 0xB6BD00, "hkmtr|DRL" to 0xF173AC,
        )),
        OverseasMap.rovaniemi to RailwaySystem("vr", "VR", "芬蘭國鐵", mapOf(
            "vr|KJA" to 0x3FA535, "vr|MUL" to 0x1E6B3A,
        )),
        OverseasMap.fukuoka to RailwaySystem("fksubway", "Fukuoka City Subway", "福岡市地鐵", mapOf(
            "fksubway|K" to 0xFF4500, "fksubway|H" to 0x0077CC,
            "fksubway|N" to 0x008000,
        )),
        OverseasMap.kansai to RailwaySystem("osakametro", "Osaka Metro", "大阪地鐵", mapOf(
            "osakametro|M" to 0xE5171F,
        )),
        OverseasMap.tokyo to RailwaySystem("jreast", "JR East", "JR 東日本", emptyMap()),
    )

    val overseasOthers = listOf(
        RailwaySystem("kyushushinkansen", "JR Kyushu", "JR九州", mapOf(
            "kyushushinkansen|KS" to 0xC8102E,
            "kyushushinkansen|NK" to 0xA6192E,
        )),
        RailwaySystem("jrkyushu", "JR Kyushu conventional lines", "JR九州在來線", mapOf(
            "jrkyushu|RK" to 0xFAAF18,
            "jrkyushu|HH" to 0x9C5B34,
            "jrkyushu|NP" to 0x2E6DB4,
            "jrkyushu|NS" to 0xD9381E,
        )),
        RailwaySystem("sanyoshinkansen", "JR West", "JR西日本", mapOf(
            "sanyoshinkansen|SY" to 0x0072BC,
            "sanyoshinkansen|SYK" to 0x0072BC,
        )),
        RailwaySystem("kumamotocity", "Kumamoto City Tram", "熊本市電", mapOf(
            "kumamotocity|A" to 0xE50014,
            "kumamotocity|B" to 0x005BAC,
        )),
        RailwaySystem("nagasakitram", "Nagasaki Electric Tramway", "長崎電氣軌道", mapOf(
            "nagasakitram|1" to 0x0079C3,
            "nagasakitram|3" to 0xE60012,
            "nagasakitram|5" to 0x6FBA2C,
        )),
        RailwaySystem("kagoshimatram", "Kagoshima City Tram", "鹿兒島市電", mapOf(
            "kagoshimatram|1" to 0x0888C4,
            "kagoshimatram|2" to 0xE04C2A,
        )),
        RailwaySystem("kitakyushumonorail", "Kitakyushu Monorail", "北九州單軌電車", mapOf(
            "kitakyushumonorail|KM" to 0x3333FF,
        )),
        RailwaySystem("tokaidoshinkansen", "JR Central", "JR東海", mapOf(
            "tokaidoshinkansen|TK" to 0x0F4C9C,
        )),
        RailwaySystem("jrwest", "JR West conventional lines", "JR西日本在來線", mapOf(
            "jrwest|A" to 0x2D9CDB,
            "jrwest|O" to 0xEB6100,
            "jrwest|R" to 0xF39800,
            "jrwest|S" to 0x00A0E9,
            "jrwest|HRK" to 0x1D4E89,
        )),
        RailwaySystem("hankyu", "Hankyu Railway", "阪急電鐵", mapOf(
            "hankyu|HK" to 0x21AB36,
        )),
        RailwaySystem("hanshin", "Hanshin Electric Railway", "阪神電鐵", mapOf(
            "hanshin|HS" to 0x0073BC,
            "hanshin|HSN" to 0x00A7A0,
        )),
        RailwaySystem("kintetsu", "Kintetsu Railway", "近畿日本鐵道", mapOf(
            "kintetsu|A" to 0xD71920,
        )),
        RailwaySystem("keihan", "Keihan Electric Railway", "京阪電鐵", mapOf(
            "keihan|KH" to 0x008C60,
            "keihan|KHN" to 0x49AB89,
        )),
        RailwaySystem("nankai", "Nankai Electric Railway", "南海電鐵", mapOf(
            "nankai|NK" to 0x0065AF,
            "nankai|NKA" to 0x8549A3,
        )),
    )

    val everyOverseas = OverseasMap.entries.mapNotNull { overseas[it] } + overseasOthers

    val overseasLines = listOf(
        BranchLine("hkmtr", "TCL", "Tung Chung Line", "東涌綫", null, Tier.metro, false),
        BranchLine("hkmtr", "AEL", "Airport Express", "機場快綫", null, Tier.metro, false),
        BranchLine("hkmtr", "TML", "Tuen Ma Line", "屯馬綫", null, Tier.metro, false),
        BranchLine("hkmtr", "EAL", "East Rail Line", "東鐵綫", null, Tier.metro, false),
        BranchLine("hkmtr", "EAL_LMC", "East Rail Line (Lok Ma Chau)", "東鐵綫（落馬洲）", null, Tier.metro, true),
        BranchLine("hkmtr", "TWL", "Tsuen Wan Line", "荃灣綫", null, Tier.metro, false),
        BranchLine("hkmtr", "ISL", "Island Line", "港島綫", null, Tier.metro, false),
        BranchLine("hkmtr", "KTL", "Kwun Tong Line", "觀塘綫", null, Tier.metro, false),
        BranchLine("hkmtr", "TKL", "Tseung Kwan O Line", "將軍澳綫", null, Tier.metro, false),
        BranchLine("hkmtr", "TKL_LHP", "Tseung Kwan O Line (LOHAS Park)", "將軍澳綫（康城）", null, Tier.metro, true),
        BranchLine("hkmtr", "SIL", "South Island Line", "南港島綫", null, Tier.metro, false),
        BranchLine("hkmtr", "DRL", "Disneyland Resort Line", "迪士尼綫", null, Tier.metro, false),
        BranchLine("vr", "KJA", "Kemijärvi Line", "凱米耶爾維線", null, Tier.branch, false),
        BranchLine("vr", "MUL", "Rovaniemi–Muurola", "羅瓦涅米—穆羅拉", null, Tier.branch, false),
        BranchLine("fksubway", "K", "Kuko Line", "空港線", null, Tier.metro, false),
        BranchLine("fksubway", "H", "Hakozaki Line", "箱崎線", "fksubway:K", Tier.metro, false),
        BranchLine("fksubway", "N", "Nanakuma Line", "七隈線", null, Tier.metro, false),
        BranchLine("kyushushinkansen", "KS", "Kyushu Shinkansen", "九州新幹線", null, Tier.metro, false),
        BranchLine("kyushushinkansen", "KS2", "Kyushu Shinkansen (Shin-Minamata)", "九州新幹線（新水俁）", null, Tier.metro, false),
        BranchLine("kyushushinkansen", "NK", "Nishi-Kyushu Shinkansen", "西九州新幹線", null, Tier.metro, false),
        BranchLine("jrkyushu", "RK", "Relay Kamome", "海鷗接力號", null, Tier.branch, false),
        BranchLine("jrkyushu", "HH", "Hohi Line", "豐肥本線", null, Tier.branch, false),
        BranchLine("jrkyushu", "NP", "Nippo Line (Kokura–Oita)", "日豐本線（小倉—大分）", null, Tier.branch, false),
        BranchLine("jrkyushu", "NS", "Nippo Line (Oita–Miyazaki Airport)", "日豐本線（大分—宮崎機場）", null, Tier.branch, false),
        BranchLine("sanyoshinkansen", "SY", "Sanyo Shinkansen", "山陽新幹線", "kyushushinkansen:KS", Tier.metro, false),
        BranchLine("kumamotocity", "A", "Kumamoto City Tram Line A", "熊本市電A系統", null, Tier.lightRail, false),
        BranchLine("kumamotocity", "B", "Kumamoto City Tram Line B", "熊本市電B系統", "kumamotocity:A", Tier.lightRail, false),
        BranchLine("nagasakitram", "1", "Nagasaki Tram Route 1", "長崎電車1號系統", null, Tier.lightRail, false),
        BranchLine("nagasakitram", "3", "Nagasaki Tram Route 3", "長崎電車3號系統", "nagasakitram:1", Tier.lightRail, false),
        BranchLine("kagoshimatram", "1", "Kagoshima Tram Route 1", "鹿兒島市電1系統", null, Tier.lightRail, false),
        BranchLine("kagoshimatram", "2", "Kagoshima Tram Route 2", "鹿兒島市電2系統", "kagoshimatram:1", Tier.lightRail, false),
        BranchLine("kitakyushumonorail", "KM", "Kitakyushu Monorail", "北九州單軌電車", null, Tier.metro, false),
        BranchLine("osakametro", "M", "Midosuji Line", "御堂筋線", null, Tier.metro, false),
        BranchLine("sanyoshinkansen", "SYK", "Sanyo Shinkansen (Shin-Kobe–Shin-Osaka)", "山陽新幹線（新神戶—新大阪）", null, Tier.metro, false),
        BranchLine("tokaidoshinkansen", "TK", "Tokaido Shinkansen", "東海道新幹線", "sanyoshinkansen:SYK", Tier.metro, false),
        BranchLine("jrwest", "A", "JR Kyoto and Kobe Lines", "JR 京都・神戶線", null, Tier.metro, false),
        BranchLine("jrwest", "O", "Osaka Loop Line", "大阪環狀線", null, Tier.metro, false),
        BranchLine("hankyu", "HK", "Hankyu Kyoto Main Line", "阪急京都本線", null, Tier.metro, false),
        BranchLine("jrwest", "R", "Hanwa Line", "阪和線", null, Tier.metro, false),
        BranchLine("jrwest", "S", "Kansai Airport Line", "關西機場線", "jrwest:R", Tier.metro, false),
        BranchLine("jrwest", "HRK", "Limited Express Haruka", "關空特急遙", null, Tier.metro, false),
        BranchLine("hanshin", "HS", "Hanshin Main Line", "阪神本線", null, Tier.metro, false),
        BranchLine("hanshin", "HSN", "Hanshin Namba Line", "阪神難波線", "hanshin:HS", Tier.metro, false),
        BranchLine("kintetsu", "A", "Kintetsu Namba and Nara Line", "近鐵難波・奈良線", "hanshin:HSN", Tier.metro, false),
        BranchLine("keihan", "KH", "Keihan Main and Oto Lines", "京阪本線・鴨東線", null, Tier.metro, false),
        BranchLine("keihan", "KHN", "Keihan Nakanoshima Line", "京阪中之島線", null, Tier.metro, false),
        BranchLine("nankai", "NK", "Nankai Main Line", "南海本線", null, Tier.metro, false),
        BranchLine("nankai", "NKA", "Nankai Airport Line", "南海空港線", "nankai:NK", Tier.metro, true),
    )

    val overseasLanes = mapOf(
        "hkmtr:AEL" to RealLineLane(beside = "hkmtr:TCL", offset = 25.0, sharesIslands = true),
        "hkmtr:DRL" to RealLineLane(beside = "hkmtr:TCL", offset = -45.0, sharesIslands = true),
    )

    val overseasCorridors = mapOf(
        "jrwest:HRK" to listOf(
            // Decision 2549: its nearer track 21 m off, 5 m clear of the JR Kyoto Line's fast track.
            RealLineLane(beside = "jrwest:A", offset = -26.0),
            RealLineLane(beside = "jrwest:O", offset = 25.0),
            // Decision 2416: along the Hanwa Line it runs on that line's track (`SharedCorridorSpec.HARUKA_ON_HANWA`).
            RealLineLane(beside = "jrwest:S", offset = 30.0, turnCosine = 0.5),
        ),
        "nankai:NKA" to listOf(
            RealLineLane(
                beside = "jrwest:S", offset = 25.0, turnCosine = 0.5, sharesIslands = true,
                shared = RealLineLane.Shared(
                    from = "臨空城", to = "關西機場", spreads = RealLineLane.Stretch(900.0, 640.0), under = 10.2, closes = 450.0,
                    opens = RealLineLane.Stretch(2_350.0, 1_950.0), returns = RealLineLane.Stretch(1_640.0, 1_340.0), over = 7.4,
                ),
            ),
        ),
    )

    val declaredLanes = (overseasLanes.keys + overseasCorridors.keys).associateWith {
        listOfNotNull(overseasLanes[it]) + overseasCorridors[it].orEmpty()
    }

    fun lanes(lineID: String) = declaredLanes[lineID].orEmpty()
    fun sharesALane(id: String) = id in declaredLanes || declaredLanes.values.any { lanes -> lanes.any { it.beside == id } } ||
        RealLineJoiningEngine.SharedCorridorSpec.DECLARED.any { it.approach != null && it.host == id }

    // JSONSerialization orders numeric portions of line IDs by value (e.g. L2 before L10).
    private fun compareKeys(a: String, b: String): Int {
        var i = 0
        var j = 0
        while (i < a.length && j < b.length) {
            if (a[i] in '0'..'9' && b[j] in '0'..'9') {
                val left = i
                val right = j
                while (i < a.length && a[i] in '0'..'9') i++
                while (j < b.length && b[j] in '0'..'9') j++
                val x = a.substring(left, i).trimStart('0')
                val y = b.substring(right, j).trimStart('0')
                if (x.length != y.length) return x.length.compareTo(y.length)
                if (x != y) return x.compareTo(y)
            } else {
                val order = a[i++].lowercaseChar().compareTo(b[j++].lowercaseChar())
                if (order != 0) return order
            }
        }
        val remaining = (a.length - i).compareTo(b.length - j)
        return if (remaining == 0) a.compareTo(b) else remaining
    }

    private fun sortedJson(value: Any?): Any? = when (value) {
        is Map<*, *> -> value.entries.associate { it.key as String to sortedJson(it.value) }.toSortedMap(::compareKeys)
        is StyleJsonNumber -> {
            val number = value.text.toBigDecimal().stripTrailingZeros()
            if (number.scale() in -15..15) StyleJsonNumber(number.toPlainString()) else value
        }
        is List<*> -> value.map(::sortedJson)
        else -> value
    }

    fun joinedLines(first: ByteArray, second: ByteArray): ByteArray {
        val joined = parse(first).entries.associate { it.key as String to it.value }.toMutableMap()
        val lines = joined["lines"]
        val more = parse(second)["lines"]
        if (lines is List<*> && more is List<*> && lines.all { it is Map<*, *> } && more.all { it is Map<*, *> }) {
            val held = lines.mapNotNull { it.members()["id"] as? String }.toSet()
            joined["lines"] = lines + more.filter { (it.members()["id"] as? String)?.let { id -> id !in held } == true }
        } else if (lines is Map<*, *> && more is Map<*, *>) {
            joined["lines"] = more.entries.associate { it.key to it.value } + lines.entries.associate { it.key to it.value }
        }
        return StyleJson.write(sortedJson(joined)).replace("/", "\\/").encodeToByteArray()
    }
}
