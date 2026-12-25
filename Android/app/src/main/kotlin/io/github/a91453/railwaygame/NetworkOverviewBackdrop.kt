package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditLanguage
import java.io.IOException
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.log2
import kotlin.math.max
import kotlin.math.min

// Decision 2012: the real place under the network overview (iOS decision
// 1999): its coast, water, main roads and towns, faint, read from the base map
// on the device. A tile lies in the scene by one scale and one shift, both
// maps being Web Mercator (SceneGeoFrame), so it is drawn with the view the
// lines are drawn with and cannot slip from them. Pure Kotlin. Reading takes
// milliseconds a tile, off the main thread; what is read is kept
// (NetworkOverviewBackdropTiles), so a drag or a pinch reads nothing twice.

/** A tile of the base map: column [x] from the west and row [y] from the north among the 2^[zoom] across the Earth. */
data class MapTileId(val zoom: Int, val x: Int, val y: Int) {
    /** The tile it is a quarter of, `null` for the whole Earth. */
    val parent: MapTileId? get() = if (zoom > 0) MapTileId(zoom - 1, x shr 1, y shr 1) else null
}

/** A road by how much of the map it carries, the least first: so they are drawn. */
enum class OverviewRoad {
    LOCAL, MAIN, MOTORWAY;

    companion object {
        /** Of the tiles' class [name], on a tile of [zoom] of a map with motorways or without; `null` for one too small to help there. */
        fun of(name: String?, zoom: Int, hasMotorways: Boolean): OverviewRoad? = when (name) {
            "motorway" -> MOTORWAY
            "trunk" -> MOTORWAY.takeIf { zoom >= 10 || !hasMotorways }
            "primary" -> MAIN.takeIf { zoom >= 11 }
            "secondary" -> MAIN.takeIf { zoom >= 12 }
            "tertiary" -> LOCAL.takeIf { zoom >= 13 }
            "minor" -> LOCAL.takeIf { zoom >= 14 }
            else -> null
        }
    }
}

/** A map's geography, tile by tile; made by [open]. */
class NetworkOverviewBackdrop private constructor(
    private val archives: List<PmtilesArchive>,
    geo: SceneGeoFrame,
    /** Where the base map is known, in scene metres: past it its tiles call land sea, so nothing there is read or to be drawn. */
    val region: MiniMapBounds,
    /** Decision 2186: whether the map is of Japan, whose places' own names are Japanese. */
    private val isJapan: Boolean,
    private val people: (MiniMapPoint) -> Long,
) {
    /** How wide the Earth's square of tiles is, and where its north-west corner lies, in scene metres. */
    private val earth = geo.sceneX(180.0) - geo.sceneX(-180.0)
    private val west = geo.sceneX(-180.0)
    private val north = geo.sceneZ(0.0) - earth / 2
    private val zooms = archives.minOf { it.minimumZoom }..archives.maxOf { it.maximumZoom }

    /** Whether the map has a motorway: round Rovaniemi the largest road is less. */
    private var hasMotorways = true

    /** The few tiles the whole map lies on, read first and kept: what stands in for a tile not read yet. */
    val wholeMap: List<MapTileId> = tilesOver(
        region,
        floor(log2(earth / max(max(region.width, region.height), 1.0))).toInt().coerceIn(zooms),
    )

    /** Where [tile] lies in the scene. */
    fun area(tile: MapTileId): MiniMapBounds {
        val side = earth / (1L shl tile.zoom)
        return MiniMapBounds(west + tile.x * side, north + tile.y * side, west + (tile.x + 1) * side, north + (tile.y + 1) * side)
    }

    /** The level to draw at a scale: its tiles between half of [LONGEST_TILE_SIDE_DP] and all of it. */
    fun zoom(dpPerMetre: Double): Int {
        val level = log2(earth * dpPerMetre / LONGEST_TILE_SIDE_DP)
        return if (level.isFinite()) ceil(level).toInt().coerceIn(zooms) else zooms.first
    }

    /** The tiles to draw in [view], and a little past its edges. */
    fun tiles(view: NetworkOverviewViewport): List<MapTileId> {
        val seen = view.visible
        if (!seen.isFinite) return emptyList()
        val moreX = seen.width * MARGIN
        val moreY = seen.height * MARGIN
        return tilesOver(MiniMapBounds(seen.minX - moreX, seen.minY - moreY, seen.maxX + moreX, seen.maxY + moreY), zoom(view.scale))
    }

    /** Whether all of [view] is where the base map is known. */
    fun holds(view: NetworkOverviewViewport): Boolean = view.visible.let {
        it.minX >= region.minX && it.minY >= region.minY && it.maxX <= region.maxX && it.maxY <= region.maxY
    }

    private fun tilesOver(area: MiniMapBounds, zoom: Int): List<MapTileId> {
        val minX = max(area.minX, region.minX)
        val minY = max(area.minY, region.minY)
        val maxX = min(area.maxX, region.maxX)
        val maxY = min(area.maxY, region.maxY)
        if (!(minX < maxX) || !(minY < maxY)) return emptyList()
        val count = 1L shl zoom
        val side = earth / count
        fun index(value: Double) = floor(value / side).coerceIn(0.0, count - 1.0).toInt()
        val columns = index(minX - west)..index(maxX - west)
        return (index(minY - north)..index(maxY - north)).flatMap { y -> columns.map { MapTileId(zoom, it, y) } }
    }

    /** What is drawn of a tile. Every line is x, y pairs in [SIDE]ths of the tile's side from its north-west corner. */
    class Tile(val id: MapTileId) {
        /** The parts the base map has, each its corner's x and y and its side. */
        val squares = ArrayList<FloatArray>()

        /** The outlines of the sea, lakes and wide rivers, their islands' the other way round: filled by the winding rule. */
        val water = ArrayList<FloatArray>()

        /** Their edge, without where the tile cuts them. */
        val coast = ArrayList<FloatArray>()
        val rivers = ArrayList<FloatArray>()
        val roads = LinkedHashMap<OverviewRoad, List<FloatArray>>()
        val places = ArrayList<NetworkOverviewPlace>()

        val isEmpty: Boolean get() = squares.isEmpty()

        /** Whether the base map has all of it: under one it has not, something else must be drawn. */
        val isWhole: Boolean get() = squares.sumOf { it[2].toDouble() * it[2] } >= SIDE.toDouble() * SIDE

        /** How many points it is drawn with: what it costs to keep and to draw. */
        val pointCount: Int get() = (water + coast + rivers + roads.values.flatten()).sumOf { it.size / 2 }

        companion object {
            /** The tile's side in the units of its points. */
            const val SIDE = 4096f
        }
    }

    /** [id] read, unpacked and sorted out; empty where the base map has nothing, or nothing that can be read. */
    fun read(id: MapTileId): Tile = Tile(id).also { add(id, below = 0, shiftX = 0, shiftY = 0, to = it) }

    /** Puts what [id] holds, [below] levels under [to] and the shift of its own sides into it, into [to]. */
    private fun add(id: MapTileId, below: Int, shiftX: Int, shiftY: Int, to: Tile) {
        val layers = archives.firstNotNullOfOrNull { layers(it, id) }
        if (layers == null) {
            // A city's first download has none of the levels far out: put together from smaller ones.
            if (below >= DEEPEST || id.zoom >= zooms.last) return
            for (y in 0..1) for (x in 0..1) {
                add(MapTileId(id.zoom + 1, id.x * 2 + x, id.y * 2 + y), below + 1, shiftX * 2 + x, shiftY * 2 + y, to)
            }
            return
        }
        val side = Tile.SIDE / (1 shl below)
        val left = shiftX * side
        val top = shiftY * side
        to.squares.add(floatArrayOf(left, top, side))
        fun placed(points: IntArray, extent: Int): FloatArray {
            val scale = side / max(extent, 1)
            return FloatArray(points.size) { i -> points[i] * scale + if (i % 2 == 0) left else top }
        }
        layers["water"]?.let { addWater(it, to, left, top, side, ::placed) }
        layers["waterway"]?.let { addRivers(it, to, ::placed) }
        layers["transportation"]?.let { addRoads(it, to, ::placed) }
        layers["place"]?.let { addPlaces(it, to, ::placed) }
    }

    /** `null` where [archive] has no tile, or one that is damaged. */
    private fun layers(archive: PmtilesArchive, id: MapTileId): Map<String, VectorTile.Layer>? = try {
        archive.tile(id.zoom, id.x, id.y)?.let { VectorTile.read(it, LAYERS).layers }
    } catch (_: IOException) {
        null
    }

    private fun addWater(
        layer: VectorTile.Layer, to: Tile, left: Float, top: Float, side: Float, placed: (IntArray, Int) -> FloatArray,
    ) {
        val isFar = to.id.zoom < 12
        for (feature in layer.features) {
            if (feature.kind != VectorTile.Kind.POLYGON) continue
            if (feature.string("class") == "swimming_pool" || feature.string("brunnel") == "tunnel") continue
            for (part in feature.parts) {
                val ring = placed(part, layer.extent)
                if (reach(ring) < (if (isFar) 24 else 8)) continue
                val isClosed = ring[0] == ring[ring.size - 2] && ring[1] == ring[ring.size - 1]
                val outline = simplified(if (isClosed) ring else ring + floatArrayOf(ring[0], ring[1]), if (isFar) 6f else 2f)
                to.water.add(outline)
                to.coast += edges(outline, left, top, side)
            }
        }
    }

    private fun addRivers(layer: VectorTile.Layer, to: Tile, placed: (IntArray, Int) -> FloatArray) {
        // By name, so a river is followed past those that join it.
        val lines = LinkedHashMap<String, MutableList<FloatArray>>()
        for (feature in layer.features) {
            if (feature.kind != VectorTile.Kind.LINE) continue
            if (feature.string("class") != "river" || feature.string("brunnel") == "tunnel") continue
            val named = lines.getOrPut(feature.string("name").orEmpty()) { ArrayList() }
            feature.parts.mapTo(named) { placed(it, layer.extent) }
        }
        // The tiles call every stream a river: far out only the long ones, or
        // as much of one as there is before it leaves the tile.
        val least = when {
            to.id.zoom < 12 -> 512f
            to.id.zoom < 14 -> 256f
            else -> 0f
        }
        for (river in lines.values.flatMap(::joined)) {
            val leaves = river.any { it !in 0f..Tile.SIDE }
            if (reach(river) >= (if (leaves) least / 4 else least)) to.rivers.add(river)
        }
    }

    private fun addRoads(layer: VectorTile.Layer, to: Tile, placed: (IntArray, Int) -> FloatArray) {
        val lines = LinkedHashMap<OverviewRoad, MutableList<FloatArray>>()
        for (feature in layer.features) {
            if (feature.kind != VectorTile.Kind.LINE) continue
            val road = OverviewRoad.of(feature.string("class"), to.id.zoom, hasMotorways) ?: continue
            // The loops of an interchange are knots until close up.
            if (to.id.zoom < 13 && feature.number("ramp") == 1.0) continue
            val alike = lines.getOrPut(road) { ArrayList() }
            feature.parts.mapTo(alike) { placed(it, layer.extent) }
        }
        for ((road, parts) in lines) to.roads[road] = to.roads[road].orEmpty() + joined(parts)
    }

    private fun addPlaces(layer: VectorTile.Layer, to: Tile, placed: (IntArray, Int) -> FloatArray) {
        val area = area(to.id)
        for (feature in layer.features) {
            // Its own tile's only, not those in the overlap.
            val at = feature.parts.firstOrNull()?.takeIf { it[0] in 0 until layer.extent && it[1] in 0 until layer.extent } ?: continue
            val point = placed(at, layer.extent)
            val here = MiniMapPoint(area.minX + point[0] / Tile.SIDE * area.width, area.minY + point[1] / Tile.SIDE * area.height)
            NetworkOverviewPlace.of(feature, here, isJapan, people)?.let(to.places::add)
        }
    }

    companion object {
        /** The longest side a tile is drawn at: longer, and a coast shows its corners; shorter, and there is more to draw than to see. */
        const val LONGEST_TILE_SIDE_DP = 640.0

        /** How much of the view's own size is read past each of its edges, so a slow drag finds the ground there. */
        private const val MARGIN = 0.25

        /** How many levels down a missing tile is looked for in parts. */
        private const val DEEPEST = 2
        private val LAYERS = setOf("water", "waterway", "transportation", "place")

        /**
         * The geography [archives] have of [region], placed by [geo]; [people]
         * says how many live round a place; [isJapan] whether the map is of
         * Japan (`WorldRegionInfo.isJapan`). `null` where they have none that
         * can be read: the overview then keeps its plain ground. Never throws
         * for damaged tiles. Reads the whole map's few: call off the main thread.
         */
        fun open(
            archives: List<PmtilesArchive>,
            geo: SceneGeoFrame,
            region: MiniMapBounds,
            isJapan: Boolean,
            people: (MiniMapPoint) -> Long = { 0L },
        ): NetworkOverviewBackdrop? {
            if (archives.isEmpty() || !region.isFinite) return null
            val backdrop = NetworkOverviewBackdrop(archives, geo, region, isJapan, people)
            val whole = backdrop.wholeMap.map(backdrop::read)
            if (whole.all { it.isEmpty }) return null
            backdrop.hasMotorways = whole.any { OverviewRoad.MOTORWAY in it.roads }
            return backdrop
        }

        /** How far [line] goes, east to west or north to south. */
        private fun reach(line: FloatArray): Float {
            if (line.isEmpty()) return 0f
            var minX = line[0]
            var maxX = minX
            var minY = line[1]
            var maxY = minY
            for (i in line.indices step 2) {
                minX = min(minX, line[i])
                maxX = max(maxX, line[i])
                minY = min(minY, line[i + 1])
                maxY = max(maxY, line[i + 1])
            }
            return max(maxX - minX, maxY - minY)
        }

        /**
         * The parts of a closed [ring] in the square its tile is of: outside
         * it are the lines along which the tile was cut, and what the next
         * tile draws itself.
         */
        internal fun edges(ring: FloatArray, left: Float, top: Float, side: Float): List<FloatArray> {
            val edges = ArrayList<FloatArray>()
            var from = -1
            fun end(last: Int) {
                if (from >= 0) edges.add(ring.copyOfRange(from, last + 2))
                from = -1
            }
            for (i in 0 until ring.size - 2 step 2) {
                val isOutside = max(ring[i], ring[i + 2]) < left || min(ring[i], ring[i + 2]) > left + side ||
                    max(ring[i + 1], ring[i + 3]) < top || min(ring[i + 1], ring[i + 3]) > top + side
                if (isOutside) end(i) else if (from < 0) from = i
            }
            end(ring.size - 2)
            return edges
        }

        /** Its bits, 0 and -0 alike. */
        private fun key(x: Float, y: Float): Long = ((x + 0f).toRawBits().toLong() shl 32) or ((y + 0f).toRawBits().toLong() and 0xFFFFFFFFL)

        private fun startOf(line: FloatArray) = key(line[0], line[1])

        private fun endOf(line: FloatArray) = key(line[line.size - 2], line[line.size - 1])

        private fun reversed(line: FloatArray) = FloatArray(line.size) { i -> line[line.size - 2 - i + 2 * (i % 2)] }

        /**
         * [lines] with those that meet end to end made one, the points a
         * straight line passes close by left out: the tiles cut a road at
         * every bridge and change of name.
         */
        internal fun joined(lines: List<FloatArray>): List<FloatArray> {
            val ends = HashMap<Long, MutableList<Int>>()
            lines.forEachIndexed { index, line ->
                if (line.size >= 4) {
                    ends.getOrPut(startOf(line)) { ArrayList(2) }.add(index)
                    ends.getOrPut(endOf(line)) { ArrayList(2) }.add(index)
                }
            }
            val used = BooleanArray(lines.size)

            // The one unused line that goes on from a point, from there on; none at a junction.
            fun next(from: Long): FloatArray? {
                val index = ends[from]?.takeIf { it.size == 2 }?.firstOrNull { !used[it] } ?: return null
                used[index] = true
                return lines[index].let { if (startOf(it) == from) it else reversed(it) }
            }

            val joined = ArrayList<FloatArray>()
            lines.forEachIndexed { index, line ->
                if (line.size < 4 || used[index]) return@forEachIndexed
                used[index] = true
                val pieces = ArrayDeque(listOf(line))
                while (true) pieces.addLast(next(endOf(pieces.last())) ?: break)
                while (true) pieces.addFirst(reversed(next(startOf(pieces.first())) ?: break))
                // Each piece begins with the point the one before it ends with.
                val whole = FloatArray(pieces.sumOf { it.size - 2 } + 2)
                whole[0] = pieces.first()[0]
                whole[1] = pieces.first()[1]
                var at = 2
                for (piece in pieces) {
                    piece.copyInto(whole, at, 2)
                    at += piece.size - 2
                }
                joined.add(simplified(whole))
            }
            return joined
        }

        /**
         * Douglas and Peucker's, [width] units of [Tile.SIDE] wide: two are a
         * third of a dp at most, up to the last level, and six under one.
         */
        internal fun simplified(line: FloatArray, width: Float = 2f): FloatArray {
            val count = line.size / 2
            if (count <= 2) return line
            val keeps = BooleanArray(count)
            keeps[0] = true
            keeps[count - 1] = true
            val stack = ArrayDeque(listOf(0 to count - 1))
            while (stack.isNotEmpty()) {
                val (first, last) = stack.removeLast()
                val ax = line[first * 2]
                val ay = line[first * 2 + 1]
                val dx = line[last * 2] - ax
                val dy = line[last * 2 + 1] - ay
                val length = dx * dx + dy * dy
                var worst = width * width
                var at = -1
                for (index in first + 1 until last) {
                    val px = line[index * 2] - ax
                    val py = line[index * 2 + 1] - ay
                    val t = if (length > 0) ((px * dx + py * dy) / length).coerceIn(0f, 1f) else 0f
                    val ex = px - t * dx
                    val ey = py - t * dy
                    val off = ex * ex + ey * ey
                    if (off > worst) {
                        worst = off
                        at = index
                    }
                }
                if (at < 0) continue
                keeps[at] = true
                stack.addLast(first to at)
                stack.addLast(at to last)
            }
            val out = FloatArray(keeps.count { it } * 2)
            var used = 0
            for (index in 0 until count) {
                if (!keeps[index]) continue
                out[used++] = line[index * 2]
                out[used++] = line[index * 2 + 1]
            }
            return out
        }
    }
}

// The tiles kept.

/**
 * The tiles read so far, as the screen draws them ([D]): the few of the whole
 * map always, and of the others those last looked at, as many as
 * [MOST_POINTS] points allow. For one thread.
 */
class NetworkOverviewBackdropTiles<D : Any>(wholeMap: List<MapTileId> = emptyList()) {
    /** A tile to draw; with [within], in place of those of its parts that are not read, or that the base map has not whole. */
    data class Piece<D>(val id: MapTileId, val drawing: D, val within: List<MapTileId> = emptyList())

    private class Kept<D>(val drawing: D, val points: Int, val isEmpty: Boolean, val isWhole: Boolean, var used: Int)

    private val kept = HashMap<MapTileId, Kept<D>>()
    private val wholeMap = wholeMap.toSet()
    private var clock = 0

    var pointCount = 0
        private set

    fun has(id: MapTileId): Boolean = id in kept

    /**
     * Keeps [drawing] of [tile], and lets go of the tiles longest unseen that
     * are now too many; never of those [shown] nor of the whole map's.
     */
    fun keep(tile: NetworkOverviewBackdrop.Tile, drawing: D, shown: List<MapTileId>) {
        clock += 1
        kept[tile.id]?.let { pointCount -= it.points }
        kept[tile.id] = Kept(drawing, tile.pointCount, tile.isEmpty, tile.isWhole, clock).also { pointCount += it.points }
        for (id in shown) kept[id]?.used = clock
        if (pointCount <= MOST_POINTS) return
        val stays = wholeMap + shown + tile.id
        for ((id, old) in kept.entries.filter { it.key !in stays }.sortedBy { it.value.used }.map { it.toPair() }) {
            if (pointCount <= MOST_POINTS) return
            kept.remove(id)
            pointCount -= old.points
        }
    }

    /**
     * What to draw for [tiles], in the order to draw it: the larger tiles
     * first, each once, then those read over them, which cover them.
     */
    fun pieces(tiles: List<MapTileId>): List<Piece<D>> {
        val whole = ArrayList<Piece<D>>()
        val larger = LinkedHashMap<MapTileId, MutableList<MapTileId>>()
        for (id in tiles) {
            val tile = kept[id]
            if (tile != null && !tile.isEmpty) whole.add(Piece(id, tile.drawing))
            if (tile?.isWhole != true) standIn(id)?.let { larger.getOrPut(it) { ArrayList() }.add(id) }
        }
        return larger.entries.sortedBy { it.key.zoom }.map { (id, within) -> Piece(id, kept.getValue(id).drawing, within) } + whole
    }

    /** Whether [pieces] leaves no ground of [tiles] bare. */
    fun covers(tiles: List<MapTileId>): Boolean = tiles.all { id -> generateSequence(id) { it.parent }.any { kept[it]?.isWhole == true } }

    /** The nearest larger tile with something on it. */
    private fun standIn(id: MapTileId): MapTileId? =
        generateSequence(id.parent) { it.parent }.firstOrNull { kept[it]?.isEmpty == false }

    companion object {
        /** Some 5 MB of outlines. */
        const val MOST_POINTS = 200_000
    }
}

// The places' names.

/** A town or an island of the base map. */
data class NetworkOverviewPlace(
    val kind: Kind,
    val point: MiniMapPoint,
    /** What it comes before others of its kind by: how many live round it, a seat by its place in [SEATS]. */
    val weight: Long,
    private val names: Map<CreditLanguage, String>,
) {
    /** From the one named first. [closest]: how many dp a kilometre takes before it is named. */
    enum class Kind(val closest: Double) {
        /** A large city its region is run from. */
        SEAT(0.0),
        CITY(0.0),
        COUNTY(0.0),
        TOWN(3.0),
        ISLAND(3.0),
        SUBURB(14.0),
        VILLAGE(40.0),
    }

    fun name(language: CreditLanguage): String = names[language].orEmpty()

    companion object {
        /**
         * Taiwan's special municipalities, and Japan's prefectural capitals and
         * Kitakyushu, on the maps there are, in the order they are named: the
         * tiles tell them from no other city, and a crowded suburb has as many
         * people round it.
         */
        internal val SEATS = listOf(
            "臺北市", "高雄市", "臺中市", "臺南市", "桃園市", "新北市",
            "大阪市", "京都市", "神戸市", "奈良市", "大津市", "和歌山市",
            "福岡市", "北九州市", "佐賀市", "長崎市", "熊本市", "大分市", "宮崎市", "鹿児島市", "山口市",
        )

        /** The tiles' names in the order each language takes them: iOS's 2D map's own choice (`OpenStreetMapBase.labelText`). */
        private fun nameKeys(language: CreditLanguage, isJapan: Boolean): List<String> = when (language) {
            CreditLanguage.ENGLISH -> listOf("name:en", "name_en", "name:latin", "name")
            CreditLanguage.CHINESE -> listOf("name:zh-Hant", "name:zh", "name")
            // Decision 2186: a map of Japan has its local names in Japanese already.
            CreditLanguage.JAPANESE ->
                if (isJapan) listOf("name:ja", "name", "name:en", "name_en", "name:latin")
                else listOf("name:ja", "name:en", "name_en", "name:latin", "name")
        }

        /** `null` for a place of no use to find one's way by, or with no name. */
        fun of(feature: VectorTile.Feature, at: MiniMapPoint, isJapan: Boolean, people: (MiniMapPoint) -> Long): NetworkOverviewPlace? {
            val local = feature.string("name") ?: return null
            val seat = SEATS.indexOf(local)
            val kind = when (feature.string("class")) {
                "city" -> if (seat >= 0) Kind.SEAT else Kind.CITY
                "county" -> Kind.COUNTY
                "town" -> Kind.TOWN
                "island" -> Kind.ISLAND
                "suburb", "quarter" -> Kind.SUBURB
                "village" -> Kind.VILLAGE
                else -> return null
            }
            // A Japanese county (郡) is a name on paper; a rock with a number is a rock.
            if (local.endsWith("郡") || local.any { it in '0'..'9' }) return null
            val names = CreditLanguage.entries.associateWith { language -> nameKeys(language, isJapan).firstNotNullOfOrNull(feature::string).orEmpty() }
            return NetworkOverviewPlace(kind, at, if (seat >= 0) -seat.toLong() else people(at), names)
        }

        /** How far round a place its people are counted: what makes one city larger than the next, all of one class in the tiles. */
        private const val PEOPLE_WITHIN_METRES = 3_000.0

        /** How many live in the few kilometres round [point]. */
        fun peopleNear(point: MiniMapPoint, population: PlacedPopulation): Long {
            val reach = PEOPLE_WITHIN_METRES
            val cells = population.grid.levels.first()
            var people = 0L
            population.forEachTile(cells, MiniMapBounds(point.x - reach, point.y - reach, point.x + reach, point.y + reach)) { index, _, _, _, _ ->
                people += cells.people[index]
            }
            return people
        }
    }
}

/** Which places are named on the overview's map: the larger first, with room round each and clear of the stations' dots. */
object NetworkOverviewPlaceNames {
    /** [name] in letters [size] dp tall, its middle at [point] (dp). */
    data class Label(val name: String, val kind: NetworkOverviewPlace.Kind, val point: MiniMapPoint, val size: Double)

    const val MOST = 18

    /** Free dp round a name. */
    internal const val ROOM = 12.0

    /** How far past the view's edge a name is still placed, so none jumps in while the map is dragged. */
    private const val PAST_X = 60.0
    private const val PAST_Y = 20.0
    private val SIDES = listOf(0 to 0, 0 to -1, 0 to 1, 1 to 0, -1 to 0)

    private fun fontSize(kind: NetworkOverviewPlace.Kind): Double = if (kind <= NetworkOverviewPlace.Kind.COUNTY) 13.0 else 11.0

    /** About how wide [name] is in letters [size] tall: a Han or kana character is a square, a Latin one some 0.6 of it. */
    internal fun width(name: String, size: Double): Double =
        name.codePoints().mapToDouble { if (it < 0x2E80) 0.62 * size else size }.sum()

    /** The names [pieces] bring, in the order they are named, each once: for when tiles are read, not for every frame. */
    fun <D> ranked(
        pieces: List<NetworkOverviewBackdropTiles.Piece<D>>,
        backdrop: NetworkOverviewBackdrop,
        places: (D) -> List<NetworkOverviewPlace>,
    ): List<NetworkOverviewPlace> {
        val all = LinkedHashSet<NetworkOverviewPlace>()
        for (piece in pieces) {
            // Of a larger tile only where it stands in: elsewhere its places are said by those over it.
            val areas = piece.within.map(backdrop::area)
            places(piece.drawing).filterTo(all) { place -> areas.isEmpty() || areas.any { place.point in it } }
        }
        return all.sortedWith(compareBy({ it.kind }, { -it.weight }, { it.point.x }, { it.point.y }))
    }

    /**
     * The names for [ranked] in [view] among [stations]. [isQuiet]: under a
     * layer only the cities'. [textScale] is how much larger the player has
     * set text; [taken] is where other text is (dp).
     */
    fun labels(
        ranked: List<NetworkOverviewPlace>,
        stations: List<NetworkOverviewStation>,
        view: NetworkOverviewViewport,
        isQuiet: Boolean,
        language: CreditLanguage,
        textScale: Double = 1.0,
        taken: List<MiniMapBounds> = emptyList(),
    ): List<Label> {
        val dpPerKilometre = view.scale * 1_000
        val inView = MiniMapBounds(-PAST_X, -PAST_Y, view.size.width + PAST_X, view.size.height + PAST_Y)
        val dots = stations.map { view.screenPoint(it.x, it.y) }.filter { it in inView }
        val full = taken.toMutableList()
        val labels = ArrayList<Label>()
        for (place in ranked) {
            if (labels.size >= MOST) break
            if (place.kind.closest > dpPerKilometre || (isQuiet && place.kind > NetworkOverviewPlace.Kind.COUNTY)) continue
            val middle = view.screenPoint(place.point.x, place.point.y)
            val name = place.name(language)
            if (middle !in inView || name.isEmpty()) continue
            val size = fontSize(place.kind) * textScale
            val halfX = width(name, size) / 2
            val halfY = size * 0.7
            // On the place, or beside it where fewer stations are in the way.
            var best: MiniMapPoint? = null
            var fewest = Int.MAX_VALUE
            for ((dx, dy) in SIDES) {
                val at = MiniMapPoint(middle.x + dx * (halfX + 6), middle.y + dy * (halfY + 6))
                if (full.any { it.meets(around(at, halfX, halfY)) }) continue
                val near = around(at, halfX + 3, halfY + 3)
                val covered = dots.count { it in near }
                if (covered < fewest) {
                    best = at
                    fewest = covered
                }
                if (covered == 0) break
            }
            if (best == null) continue
            full.add(around(best, halfX + ROOM, halfY + ROOM))
            labels.add(Label(name, place.kind, best, size))
        }
        return labels
    }

    private fun around(at: MiniMapPoint, halfX: Double, halfY: Double) =
        MiniMapBounds(at.x - halfX, at.y - halfY, at.x + halfX, at.y + halfY)

    private operator fun MiniMapBounds.contains(point: MiniMapPoint) = point.x in minX..maxX && point.y in minY..maxY

    private fun MiniMapBounds.meets(other: MiniMapBounds) =
        minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
}

// The colours.

/**
 * The backdrop's colours (RGB) and widths, iOS's own: close to the ground, so
 * the lines, the stations and a layer stay what is seen first. [isQuiet]:
 * under a layer, nearer still to the ground. [isStrong]: a coast told by its
 * line and not by the sea's colour alone, for a player who asks for contrast.
 */
class NetworkOverviewBackdropStyle(isDark: Boolean, isQuiet: Boolean = false, isStrong: Boolean = false) {
    val land: Int = if (isDark) 0x262C57 else 0xF3F2EE
    val water: Int = faint(if (isDark) 0x171B3E else 0xCBD9EC, isQuiet, 0.35)

    /** The edge of the water, on the land's side. */
    val coast: Int = when {
        isStrong -> if (isDark) 0x7F8CC8 else 0x6E85AE
        else -> faint(if (isDark) 0x47528F else 0x9DB2D3, isQuiet, 0.35)
    }
    val coastWidthDp: Double = if (isStrong) 1.5 else 0.75

    /** The names, read over land and water alike. */
    val name: Int = if (isDark) 0xAEB5DB else 0x525B7E
    private val roads = mapOf(
        OverviewRoad.MOTORWAY to faint(if (isDark) 0x4C558C else 0xC9C5BB, isQuiet, 0.5),
        OverviewRoad.MAIN to faint(if (isDark) 0x3D4579 else 0xD9D6CD, isQuiet, 0.5),
        OverviewRoad.LOCAL to faint(if (isDark) 0x333A6A else 0xE4E2DB, isQuiet, 0.5),
    )

    private fun faint(rgb: Int, isQuiet: Boolean, share: Double): Int = if (isQuiet) mixRgb(rgb, land, share) else rgb

    fun color(road: OverviewRoad): Int = roads.getValue(road)

    companion object {
        /** How wide a road is drawn on tiles of [zoom]. */
        fun widthDp(road: OverviewRoad, zoom: Int): Double {
            val close = (zoom.coerceIn(7, 14) - 7) / 7.0
            return when (road) {
                OverviewRoad.MOTORWAY -> 0.8 + 2.2 * close
                OverviewRoad.MAIN -> 0.5 + 2 * close
                OverviewRoad.LOCAL -> 0.4 + 1.1 * close
            }
        }

        fun riverWidthDp(zoom: Int): Double = 0.6 + 2.4 * (zoom.coerceIn(8, 14) - 8) / 6.0

        /** Android's own setting for more contrast, -1 to 1: from "medium" on the coast is drawn strong. */
        fun isStrong(systemContrast: Float): Boolean = systemContrast >= 0.5f
    }
}
