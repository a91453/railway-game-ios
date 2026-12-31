package io.github.a91453.railwaygame

import java.text.Normalizer

/*
 * Decision 2202 (Android 1:1 port of iOS decisions 1089 and 1278):
 * `Sources/GamePresentation/RailDiscovery.swift`, rule for rule: the curated
 * railway viewpoints of the five real-world maps, the guided tour, and the
 * searchable list of lines and stations with who owns them and how many trains
 * run there.
 *
 * Pure presentation over a snapshot ([World]): nothing here reads or changes a
 * running game, and nothing in the app shows it yet. What other Swift files
 * decide is handed in: the map projection ([Frame]), the country borders
 * ([Countries]), the real railways' data ([RealRailways]) and the Japanese
 * sentences ([JapaneseSentences]). Every type lives inside the object. Change
 * iOS first: the tests lock the Swift source.
 */
internal object RailDiscoveryEngine {
    // region Text

    /** The player's language (`DisplayLanguage`). */
    enum class Language {
        ENGLISH,
        TRADITIONAL_CHINESE,
        JAPANESE,
    }

    /** One name in each language. */
    data class Names(val english: String, val traditionalChinese: String, val japanese: String) {
        operator fun get(language: Language): String = when (language) {
            Language.ENGLISH -> english
            Language.TRADITIONAL_CHINESE -> traditionalChinese
            Language.JAPANESE -> japanese
        }
    }

    /**
     * The Japanese table (`TranslationTable.japanese`): the sentence for an
     * English one, by its key (each value written `{0}`, `{1}`, ...) with its
     * [arguments] put in, or `null` when it has none.
     */
    fun interface JapaneseSentences {
        fun sentence(key: String, arguments: List<String>): String?
    }

    /** What the player reads in [language] (`DisplayLanguage.text(_:_:)`). */
    class Words(val language: Language, private val japanese: JapaneseSentences) {
        /** [english] with [arguments] in place of its `{n}`, [chinese], or the Japanese, which is the English when there is none. */
        fun text(english: String, chinese: String, vararg arguments: Any): String = when (language) {
            Language.ENGLISH -> filled(english, arguments)
            Language.TRADITIONAL_CHINESE -> chinese
            Language.JAPANESE -> japanese.sentence(english, arguments.map { it.toString() }) ?: filled(english, arguments)
        }

        private fun filled(sentence: String, arguments: Array<out Any>): String {
            val out = StringBuilder()
            var at = 0
            while (at < sentence.length) {
                val close = if (sentence[at] == '{') sentence.indexOf('}', at) else -1
                val index = if (close > at) sentence.substring(at + 1, close).toIntOrNull() else null
                if (index != null && index in arguments.indices) {
                    out.append(arguments[index])
                    at = close + 1
                } else {
                    out.append(sentence[at])
                    at += 1
                }
            }
            return out.toString()
        }
    }

    /**
     * Swift's strings where Kotlin's answer differently. Swift takes two ways
     * of writing one character (`é` whole, or `e` and an accent) as the same,
     * and never finds part of a character.
     */
    object SwiftText {
        /** `CharacterSet.whitespacesAndNewlines`, measured in Swift 6.4.4: with U+200B, without U+180E. */
        fun isWhitespace(character: Char): Boolean = when (character) {
            in '\u0009'..'\u000D', ' ', '\u0085', '\u00A0', '\u1680', in '\u2000'..'\u200B',
            '\u2028', '\u2029', '\u202F', '\u205F', '\u3000',
            -> true
            else -> false
        }

        /** `trimmingCharacters(in: .whitespacesAndNewlines)`. */
        fun trimmed(text: String): String = text.trim(::isWhitespace)

        /** The one spelling of [text] that Swift's `==` and `hash` go by. */
        fun canonical(text: String): String = Normalizer.normalize(text, Normalizer.Form.NFC)

        /** Swift's `==`. */
        fun same(a: String, b: String): Boolean = a == b || canonical(a) == canonical(b)

        /** `lowercased()`: a letter at a time, so a sigma ending a word stays σ. */
        fun lowercased(text: String): String {
            val out = StringBuilder(text.length)
            var at = 0
            while (at < text.length) {
                val point = text.codePointAt(at)
                if (point == 0x130) out.append("i\u0307") else out.appendCodePoint(Character.toLowerCase(point))
                at += Character.charCount(point)
            }
            return out.toString()
        }

        /** Swift's `replacingOccurrences(of:with:)` for a single character: leaves one followed by a combining mark alone. */
        fun replace(text: String, target: Char, replacement: Char): String {
            if (target !in text) return text
            val out = StringBuilder(text.length)
            for (i in text.indices) {
                val ch = text[i]
                val followedByMark = i + 1 < text.length && joinsMark(text.codePointAt(i + 1))
                out.append(if (ch == target && !followedByMark) replacement else ch)
            }
            return out.toString()
        }

        private fun joinsMark(point: Int): Boolean = point != ZERO_WIDTH_JOINER && point != 0x200C && joins(point)

        /** Swift's `contains(_:)` of a string that is not empty: whole characters only. */
        fun contains(text: String, part: String): Boolean {
            if (part.isEmpty()) return false
            val whole = canonical(text)
            val wanted = canonical(part)
            var at = whole.indexOf(wanted)
            while (at >= 0) {
                if (isBoundary(whole, at) && isBoundary(whole, at + wanted.length)) return true
                at = whole.indexOf(wanted, at + 1)
            }
            return false
        }

        /** Whether a character ends and another begins at [index]: the marks of the scripts the maps' names use, and emoji. */
        private fun isBoundary(text: String, index: Int): Boolean {
            if (index <= 0 || index >= text.length) return true
            if (Character.isLowSurrogate(text[index]) && Character.isHighSurrogate(text[index - 1])) return false
            val next = text.codePointAt(index)
            val before = text.codePointBefore(index)
            if (joins(next) || before == ZERO_WIDTH_JOINER) return false
            if (!isFlagHalf(next) || !isFlagHalf(before)) return true
            // A flag is two halves: a boundary lies after every second one.
            var halves = 0
            var at = index
            while (at > 0 && isFlagHalf(text.codePointBefore(at))) {
                halves += 1
                at -= 2
            }
            return halves % 2 == 0
        }

        private const val ZERO_WIDTH_JOINER = 0x200D

        private fun isFlagHalf(point: Int): Boolean = point in 0x1F1E6..0x1F1FF

        /** Whether [point] belongs to the character before it. */
        private fun joins(point: Int): Boolean = when (point) {
            in 0x0300..0x036F, in 0x0483..0x0489, 0x0E31, in 0x0E33..0x0E3A, in 0x0E47..0x0E4E,
            in 0x1AB0..0x1ACE, in 0x1DC0..0x1DFF, 0x200C, ZERO_WIDTH_JOINER, in 0x20D0..0x20F0,
            in 0x302A..0x302F, in 0x3099..0x309A, in 0xFE00..0xFE0F, in 0xFE20..0xFE2F, in 0xFF9E..0xFF9F,
            in 0x1F3FB..0x1F3FF, in 0xE0020..0xE007F, in 0xE0100..0xE01EF,
            -> true
            else -> false
        }
    }

    // endregion

    // region Regions, categories and filters

    /** Degrees a region's viewpoints lie within (`coordinateBounds`). */
    data class CoordinateBounds(
        val minLatitude: Double,
        val maxLatitude: Double,
        val minLongitude: Double,
        val maxLongitude: Double,
    )

    /** One of the real-world maps with curated viewpoints (`RailDiscoveryRegion`). */
    enum class Region(
        val rawValue: String,
        /** ISO 3166-1 alpha-2, as [Countries] answers. */
        val countryCode: String,
        val coordinateBounds: CoordinateBounds,
        private val names: Names,
    ) {
        TAIWAN("taiwan", "TW", CoordinateBounds(21.8, 25.5, 119.3, 122.2), Names("Taiwan", "台灣", "台湾")),
        KYUSHU("kyushu", "JP", CoordinateBounds(30.8, 34.2, 129.3, 132.1), Names("Kyushu, Japan", "日本九州", "日本・九州")),

        /** Decision 1278: Japan's Kansai map, apart from Kyushu's. */
        KANSAI("kansai", "JP", CoordinateBounds(34.1, 35.9, 134.9, 136.5), Names("Kansai, Japan", "日本京阪神", "日本・京阪神")),
        HONG_KONG("hongKong", "HK", CoordinateBounds(22.1, 22.6, 113.8, 114.5), Names("Hong Kong", "香港", "香港")),
        ROVANIEMI(
            "rovaniemi",
            "FI",
            CoordinateBounds(66.1, 67.0, 25.0, 26.8),
            Names("Rovaniemi, Finland", "芬蘭羅瓦涅米", "フィンランド・ロヴァニエミ"),
        ),
        ;

        val id: String get() = rawValue

        fun name(language: Language): String = names[language]
    }

    /** Which country a point lies in (`CountryLookup.country(at:)`). */
    fun interface Countries {
        fun country(anchor: GeoAnchor): String
    }

    /** Decision 1278: the longitude between Japan's two maps (`japanEastOfKyushu`). */
    const val JAPAN_EAST_OF_KYUSHU: Double = 133.75

    /** The region of a map whose middle is at [anchor], or `null` on a blank map or outside them all (`detect(for:)`). */
    fun detect(anchor: GeoAnchor?, countries: Countries): Region? {
        if (anchor == null) return null
        return when (countries.country(anchor)) {
            "TW" -> Region.TAIWAN
            "JP" -> if (anchor.longitude.toDouble() / 10_000_000.0 >= JAPAN_EAST_OF_KYUSHU) Region.KANSAI else Region.KYUSHU
            "HK" -> Region.HONG_KONG
            "FI" -> Region.ROVANIEMI
            else -> null
        }
    }

    /** What a viewpoint is about (`RailScenicCategory`). */
    enum class ScenicCategory(val rawValue: String, val symbolName: String, private val titles: Names) {
        HUB("hub", "arrow.triangle.branch", Names("Rail Hubs", "樞紐匯流", "ターミナル")),
        SCENIC("scenic", "mountain.2.fill", Names("Mountains & Coast", "山海絕景", "山海絶景")),
        ELEVATED("elevated", "building.2.fill", Names("Urban Elevated", "都會高架", "都市高架")),
        HERITAGE("heritage", "clock.fill", Names("Heritage Stations", "歷史名站", "歴史名駅")),
        ;

        val id: String get() = rawValue

        fun title(language: Language): String = titles[language]
    }

    /** Whose lines and stations the search lists (`RailDiscoveryOwnershipFilter`). */
    enum class OwnershipFilter(val rawValue: String) {
        ALL("all"),
        OWNED("owned"),
        UNACQUIRED("unacquired"),
        ;

        val id: String get() = rawValue

        fun title(words: Words): String = when (this) {
            ALL -> words.text("All", "全部")
            OWNED -> words.text("In service", "營運中")
            UNACQUIRED -> words.text("Unacquired", "未收購")
        }

        internal fun passes(owned: Boolean): Boolean = when (this) {
            ALL -> true
            OWNED -> owned
            UNACQUIRED -> !owned
        }
    }

    // endregion

    // region What the rules read

    /** A point on the Earth in degrees (`RealRailways.Coordinate`). */
    data class Coordinate(val latitude: Double, val longitude: Double)

    /** A point of the world in world units, with a fraction. */
    data class WorldPoint(val x: Double, val y: Double)

    /** How the world lies over the Earth (`RealWorldFrame`). */
    interface Frame {
        fun worldPosition(latitude: Double, longitude: Double): WorldPoint

        fun coordinate(worldX: Double, worldY: Double): Coordinate
    }

    /** A railway operator's network (`RealRailways.System`): its key and its name in each language. */
    data class RealSystem(val id: String, val names: Names) {
        fun name(language: Language): String = names[language]
    }

    /** One piece of a real line (`RealRailways.Line`). */
    data class RealLine(val system: RealSystem, val name: String, val lineKey: String, val points: List<Coordinate>)

    /** A real station (`RealRailways.Station`). */
    data class RealStation(
        val system: RealSystem,
        val chinese: String,
        val english: String?,
        val japanese: String?,
        val coordinate: Coordinate,
    ) {
        val id: String get() = "${system.id}|$chinese"

        /** [english] as the player reads it: "Zhongli_Yilan" is "Zhongli (Yilan)" (`Station.shown(_:)`). */
        val englishShown: String?
            get() {
                val cut = english?.indexOf('_') ?: return null
                return if (cut < 0) english else "${english.substring(0, cut)} (${english.substring(cut + 1).replace('_', ' ')})"
            }

        fun name(language: Language): String = when (language) {
            Language.TRADITIONAL_CHINESE -> chinese
            Language.ENGLISH -> englishShown ?: chinese
            Language.JAPANESE -> japanese ?: englishShown ?: chinese
        }
    }

    /** The real railways round the map (`RealRailways`, with `RealStationData`). */
    interface RealRailways {
        val lines: List<RealLine>

        val stations: List<RealStation>

        /** The Chinese names of a line's stations, end to end; none for a line the data has no stations of. */
        fun stops(lineKey: String): List<String>

        fun nearestStation(to: Coordinate, maximumDistanceMetres: Double): RealStation?

        /** The Taiwan Railway class of the station of this Chinese name, by name. */
        fun stationClass(chinese: String): Names?
    }

    /** What the rules read of a `GameWorld`. */
    data class World(
        val bounds: CatalogWorldBounds,
        val stations: List<Station> = emptyList(),
        val lines: List<ServiceLineEngine.ServiceLine> = emptyList(),
        val trains: List<Train> = emptyList(),
        val acquisitions: List<LineAcquisitionEngine.LineAcquisition> = emptyList(),
        /** Where the middle of a real-world map lies; `null` on a blank one. */
        val geoAnchor: GeoAnchor? = null,
        /** `null` on a blank map. */
        val frame: Frame? = null,
    ) {
        /** Whether [point] lies in the world or on its edge, as `WorldRegion(bounds:)` is compared with. */
        internal fun holds(point: WorldPoint): Boolean =
            point.x >= 0.0 && point.x <= bounds.width.toDouble() && point.y >= 0.0 && point.y <= bounds.height.toDouble()
    }

    /** A viewpoint to fly to: what iOS gives `CameraSpot.init`, which limits the distance, turn and tilt to the camera's. */
    data class CameraFlight(
        val name: String,
        val worldX: Double,
        val worldY: Double,
        /** Metres. */
        val distance: Double,
        /** Radians clockwise from north. */
        val heading: Double,
        /** Radians from straight down. */
        val pitch: Double,
        val targetElevation: Double = 0.0,
        val lean: Double = 0.0,
        val savedIn3D: Boolean = true,
    )

    /** Whole degrees to radians, in Swift's order. */
    private fun radians(degrees: Double): Double = degrees * Math.PI / 180.0

    // endregion

    // region Viewpoints

    /** A curated railway viewpoint (`RailScenicSpot`). */
    data class ScenicSpot(
        val id: String,
        val region: Region,
        val category: ScenicCategory,
        val latitude: Double,
        val longitude: Double,
        /** The camera's distance in metres. */
        val distance: Double,
        /** Clockwise from north. */
        val headingDegrees: Double,
        /** From straight down. */
        val pitchDegrees: Double,
        val titles: Names,
        val guides: Names,
    ) {
        val coordinate: Coordinate get() = Coordinate(latitude, longitude)

        val headingRadians: Double get() = radians(headingDegrees)

        val pitchRadians: Double get() = radians(pitchDegrees)

        fun title(language: Language): String = titles[language]

        fun guideNote(language: Language): String = guides[language]

        fun cameraFlight(frame: Frame, language: Language): CameraFlight {
            val at = frame.worldPosition(latitude, longitude)
            return CameraFlight(title(language), at.x, at.y, distance, headingRadians, pitchRadians)
        }

        /** Whether it lies on the map (`isWithinMap(world:)`). */
        fun isWithinMap(world: World): Boolean {
            val frame = world.frame ?: return false
            return world.holds(frame.worldPosition(latitude, longitude))
        }

        /** Whether a query [normalize] has been through is in any title, guide, category or region name. */
        fun matches(normalizedQuery: String): Boolean {
            if (normalizedQuery.isEmpty()) return true
            return Language.entries.any { language ->
                listOf(title(language), guideNote(language), category.title(language), region.name(language))
                    .any { SwiftText.contains(normalize(it), normalizedQuery) }
            }
        }
    }

    /** How near a saved camera is to a viewpoint for the viewpoint to be saved already, in metres. */
    const val BOOKMARK_MATCH_RADIUS_METRES: Double = 120.0

    /** A search's text: 臺 as 台, in lower case, without white space (`normalize(_:)`). */
    fun normalize(text: String): String = SwiftText.lowercased(SwiftText.replace(text, '臺', '台')).filterNot(SwiftText::isWhitespace)

    fun curatedSpots(region: Region): List<ScenicSpot> = when (region) {
        Region.TAIWAN -> TAIWAN_SPOTS
        Region.KYUSHU -> KYUSHU_SPOTS
        Region.KANSAI -> KANSAI_SPOTS
        Region.HONG_KONG -> HONG_KONG_SPOTS
        Region.ROVANIEMI -> ROVANIEMI_SPOTS
    }

    /** The viewpoints of [region] that match, those on the map first (`curatedSpots(for:region:category:query:)`). */
    fun curatedSpots(world: World, region: Region?, category: ScenicCategory? = null, query: String = ""): List<ScenicSpot> {
        if (region == null) return emptyList()
        val normalized = normalize(query)
        val (onMap, offMap) = curatedSpots(region)
            .filter { (category == null || it.category == category) && it.matches(normalized) }
            .partition { it.isWithinMap(world) }
        return onMap + offMap
    }

    /** The guided tour: the viewpoints on the map, or the whole region's when none is (`tour(for:category:startingAt:)`). */
    fun tour(world: World, region: Region?, category: ScenicCategory? = null, startingAt: String? = null): Tour {
        val all = curatedSpots(world, region, category)
        val tour = Tour.of(all.filter { it.isWithinMap(world) }.ifEmpty { all })
        return startingAt?.let(tour::select) ?: tour
    }

    /** Whether one of the [saved] cameras, by where they look, is at [spot] (`isBookmarked(_:in:frame:)`). */
    fun isBookmarked(spot: ScenicSpot, saved: List<WorldPoint>, frame: Frame): Boolean {
        val at = frame.worldPosition(spot.latitude, spot.longitude)
        return saved.any { metres(it.x - at.x, it.y - at.y) <= BOOKMARK_MATCH_RADIUS_METRES }
    }

    private fun metres(dx: Double, dy: Double): Double = StrictMath.hypot(dx, dy) / WorldCoordinate.UNITS_PER_METRE.toDouble()

    /** The guided tour from viewpoint to viewpoint, round and round (`RailDiscoveryTour`); each step answers a new tour. */
    @ConsistentCopyVisibility
    data class Tour private constructor(val spots: List<ScenicSpot>, val currentIndex: Int) {
        val isEmpty: Boolean get() = spots.isEmpty()

        val currentSpot: ScenicSpot? get() = spots.getOrNull(currentIndex)

        /** "1 / 6". */
        val progressText: String get() = if (isEmpty) "0 / 0" else "${currentIndex + 1} / ${spots.size}"

        fun next(): Tour = of(spots, currentIndex + 1)

        fun previous(): Tour = of(spots, currentIndex - 1)

        /** The tour at the viewpoint [id], or `null` when it is not in it. */
        fun select(id: String): Tour? = spots.indexOfFirst { it.id == id }.takeIf { it >= 0 }?.let { copy(currentIndex = it) }

        companion object {
            fun of(spots: List<ScenicSpot>, startingAt: Int = 0): Tour =
                Tour(spots, if (spots.isEmpty()) 0 else Math.floorMod(startingAt, spots.size))
        }
    }

    // endregion

    // region The network search

    /** A line in the search (`RailDiscoveryRoute`). */
    data class Route(
        val id: String,
        val name: String,
        val subtitle: String,
        val systemName: String,
        val isAcquired: Boolean,
        /** Built by the player rather than bought. */
        val isPlayerBuilt: Boolean,
        val activeTrainCount: Int,
        val stationCount: Int,
        val worldX: Double,
        val worldY: Double,
        val searchTerms: List<String>,
    ) {
        fun cameraFlight(distance: Double = 650.0): CameraFlight =
            CameraFlight(name, worldX, worldY, distance, heading = 0.0, pitch = radians(56.0))

        fun statusSummary(words: Words): String {
            val parts = ArrayList<String>()
            if (isAcquired) {
                parts += if (isPlayerBuilt) words.text("Company Line", "自建路線") else words.text("Acquired", "已收購")
                parts += words.text("{0} trains", "$activeTrainCount 列運行中", activeTrainCount)
            } else {
                parts += words.text("Unacquired", "未收購")
            }
            if (stationCount > 0) parts += words.text("{0} stops", "$stationCount 站", stationCount)
            return parts.joinToString(" · ")
        }
    }

    /** A station in the search (`RailDiscoveryStation`). */
    data class StationEntry(
        val id: String,
        val name: String,
        val secondaryName: String?,
        val systemName: String,
        val categoryBadge: String,
        val isOwned: Boolean,
        /** The trains of the lines that call there. */
        val activeTrainCount: Int,
        val worldX: Double,
        val worldY: Double,
        val searchTerms: List<String>,
    ) {
        fun cameraFlight(distance: Double = 360.0): CameraFlight =
            CameraFlight(name, worldX, worldY, distance, heading = radians(20.0), pitch = radians(58.0))

        fun statusSummary(words: Words): String {
            val parts = ArrayList<String>()
            if (categoryBadge.isNotEmpty()) parts += categoryBadge
            if (isOwned) {
                parts += words.text("In service", "營運中")
                if (activeTrainCount > 0) parts += words.text("{0} trains", "$activeTrainCount 列運行中", activeTrainCount)
            } else {
                parts += words.text("Unacquired", "未收購")
            }
            return parts.joinToString(" · ")
        }
    }

    /** The lists, built once and then filtered (`RailDiscoveryNetwork`); build another only when [NetworkKey] changes. */
    class Network(world: World, railways: RealRailways?, words: Words) {
        val routes: List<Route> = allRoutes(world, railways, words)
        val stations: List<StationEntry> = allStations(world, railways, words)
        private val routeTerms = routes.map { route -> route.searchTerms.map(::normalize) }
        private val stationTerms = stations.map { station -> station.searchTerms.map(::normalize) }

        fun routes(ownership: OwnershipFilter = OwnershipFilter.ALL, query: String = ""): List<Route> {
            val normalized = normalize(query)
            return routes.filterIndexed { index, route -> passes(route.isAcquired, ownership, routeTerms[index], normalized) }
        }

        fun stations(ownership: OwnershipFilter = OwnershipFilter.ALL, query: String = ""): List<StationEntry> {
            val normalized = normalize(query)
            return stations.filterIndexed { index, station -> passes(station.isOwned, ownership, stationTerms[index], normalized) }
        }

        private fun passes(owned: Boolean, ownership: OwnershipFilter, terms: List<String>, query: String): Boolean =
            ownership.passes(owned) && (query.isEmpty() || terms.any { SwiftText.contains(it, query) })
    }

    /** What the lists are built from, cheap to compare (`RailDiscoveryNetwork.Key`). */
    data class NetworkKey(
        val language: Language,
        val hasRailways: Boolean,
        val lines: List<ServiceLineEngine.LineID>,
        val stops: Int,
        val stations: Int,
        val acquisitions: Int,
        val trains: Int,
        val placedTrains: Int,
    ) {
        companion object {
            fun of(world: World, hasRailways: Boolean, language: Language): NetworkKey = NetworkKey(
                language = language,
                hasRailways = hasRailways,
                lines = world.lines.map { it.id },
                stops = world.lines.sumOf { it.stops.size },
                stations = world.stations.size,
                acquisitions = world.acquisitions.size,
                trains = world.trains.size,
                placedTrains = world.trains.count { it.position != null },
            )
        }
    }

    /** "West ↔ East", the one name when both ends are the same, or `null` for none. */
    private fun ends(names: List<String>): String? {
        val first = names.firstOrNull() ?: return null
        return if (SwiftText.same(first, names.last())) null else "$first ↔ ${names.last()}"
    }

    /** The company's lines, then the real ones on the map it has not bought (`allRoutes(in:railways:language:)`). */
    private fun allRoutes(world: World, railways: RealRailways?, words: Words): List<Route> {
        val stationById = world.stations.associateBy { it.id }
        val railwaysBought = world.acquisitions.filter { it.kind == LineAcquisitionEngine.Kind.RAILWAY }
        val acquisitionByLine = HashMap<Long, LineAcquisitionEngine.LineAcquisition>()
        for (acquisition in railwaysBought) {
            val line = acquisition.line ?: continue
            // Swift's `Dictionary(uniqueKeysWithValues:)` stops the game here.
            require(acquisitionByLine.put(line, acquisition) == null) { "line $line was bought twice" }
        }
        val boughtKeys = railwaysBought.mapTo(HashSet()) { SwiftText.canonical(normalize(it.realLine)) }

        val results = ArrayList<Route>()
        for (line in world.lines) {
            val stops = line.stops.mapNotNull { stationById[it] }
            if (stops.isEmpty()) continue
            val middle = stops[stops.size / 2].location
            val acquisition = acquisitionByLine[line.id.rawValue]
            val names = stops.map { it.name }
            val subtitle = ends(names) ?: names.first()
            val systemName = if (acquisition == null) words.text("Company", "本公司") else words.text("Acquired Rail", "收購路線")
            results += Route(
                id = "world-line:${line.id.rawValue}",
                name = line.name,
                subtitle = subtitle,
                systemName = systemName,
                isAcquired = true,
                isPlayerBuilt = acquisition == null,
                activeTrainCount = activeTrainCount(line, world),
                stationCount = line.stops.size,
                worldX = middle.x.toDouble(),
                worldY = middle.y.toDouble(),
                searchTerms = listOf(line.name, subtitle, systemName, acquisition?.realLine ?: "") + names,
            )
        }

        val frame = world.frame
        if (frame == null || railways == null) return results
        val seenKeys = HashSet<String>()
        val ownedNames = world.lines.mapTo(HashSet()) { SwiftText.canonical(normalize(it.name)) }
        for (line in railways.lines) {
            if (!seenKeys.add(SwiftText.canonical(line.lineKey))) continue
            if (SwiftText.canonical(normalize(line.lineKey.replace('|', ':'))) in boughtKeys) continue
            if (SwiftText.canonical(normalize(line.name)) in ownedNames) continue
            val onMap = line.points.map { frame.worldPosition(it.latitude, it.longitude) }.filter(world::holds)
            if (onMap.isEmpty()) continue
            val focus = onMap[onMap.size / 2]
            val stops = railways.stops(line.lineKey)
            val systemName = line.system.name(words.language)
            val subtitle = ends(stops) ?: systemName
            results += Route(
                id = "real-line:${line.lineKey}",
                name = line.name,
                subtitle = subtitle,
                systemName = systemName,
                isAcquired = false,
                isPlayerBuilt = false,
                activeTrainCount = 0,
                stationCount = stops.size,
                worldX = focus.x,
                worldY = focus.y,
                searchTerms = listOf(line.name, line.lineKey, systemName, subtitle) + stops,
            )
        }
        return results
    }

    /** How near a company's station a real one is taken for it, in metres. */
    private const val SAME_STATION_METRES: Double = 350.0

    /** The company's stations, then the real ones on the map it does not have (`allStations(in:railways:language:)`). */
    private fun allStations(world: World, railways: RealRailways?, words: Words): List<StationEntry> {
        val frame = world.frame
        val trainsAtStation = HashMap<StationID, Int>()
        for (line in world.lines) {
            val count = activeTrainCount(line, world)
            if (count > 0) line.stops.toSet().forEach { trainsAtStation.merge(it, count, Math::addExact) }
        }

        class Owned(val x: Double, val y: Double, val key: String)

        val results = ArrayList<StationEntry>()
        val owned = ArrayList<Owned>()
        for (station in world.stations) {
            val x = station.location.x.toDouble()
            val y = station.location.y.toDouble()
            val real = if (frame == null) null else railways?.nearestStation(frame.coordinate(x, y), SAME_STATION_METRES)
            val badge = categoryBadge(station, real, railways, words)
            val secondary = secondaryName(station.name, real, words.language)
            val systemName = real?.system?.name(words.language) ?: words.text("Company", "本公司")
            results += StationEntry(
                id = "world-station:${station.id.rawValue}",
                name = station.name,
                secondaryName = secondary,
                systemName = systemName,
                categoryBadge = badge,
                isOwned = true,
                activeTrainCount = trainsAtStation[station.id] ?: 0,
                worldX = x,
                worldY = y,
                searchTerms = listOfNotNull(station.name, systemName, badge, secondary, real?.chinese, real?.english, real?.japanese),
            )
            owned += Owned(x, y, normalize(station.name))
        }

        if (frame == null || railways == null) return results
        for (real in railways.stations) {
            val at = frame.worldPosition(real.coordinate.latitude, real.coordinate.longitude)
            if (!world.holds(at)) continue
            val key = normalize(real.chinese)
            if (owned.any { metres(it.x - at.x, it.y - at.y) <= SAME_STATION_METRES || SwiftText.same(it.key, key) }) continue
            val primary = real.name(words.language)
            val systemName = real.system.name(words.language)
            val badge = categoryBadge(null, real, railways, words)
            results += StationEntry(
                id = "real-station:${real.id}",
                name = primary,
                secondaryName = secondaryName(primary, real, words.language),
                systemName = systemName,
                categoryBadge = badge,
                isOwned = false,
                activeTrainCount = 0,
                worldX = at.x,
                worldY = at.y,
                searchTerms = listOfNotNull(primary, real.chinese, systemName, badge, real.english, real.japanese),
            )
        }
        return results
    }

    /** The line's trains on the track, or all of them when none is (`activeTrainCount(for:in:)`). */
    private fun activeTrainCount(line: ServiceLineEngine.ServiceLine, world: World): Int {
        val ids = HashSet(line.trains)
        line.patterns.forEach { ids += it.trains }
        if (ids.isEmpty()) return 0
        val placed = world.trains.count { it.id in ids && it.position != null }
        return if (placed > 0) placed else ids.size
    }

    private fun categoryBadge(station: Station?, real: RealStation?, railways: RealRailways?, words: Words): String {
        if (station != null && station.isDepot) return words.text("Depot", "機廠")
        val grade = real?.let { railways?.stationClass(it.chinese) }
        return when {
            grade != null -> grade[words.language]
            station != null && station.transferPoints > 0L -> words.text("Transfer Hub", "轉乘樞紐")
            real != null -> real.system.name(words.language)
            else -> words.text("Station", "車站")
        }
    }

    /** The station's name in another language, where it is another name (`secondaryStationName`). */
    private fun secondaryName(primary: String, real: RealStation?, language: Language): String? {
        if (real == null) return null
        val candidate = when (language) {
            Language.TRADITIONAL_CHINESE -> real.englishShown
            Language.ENGLISH -> real.chinese
            Language.JAPANESE -> real.englishShown ?: real.chinese
        }
        return candidate?.takeIf { it.isNotEmpty() && !SwiftText.same(normalize(it), normalize(primary)) }
    }

    // endregion

    // region The curated viewpoints

    private val TAIWAN_SPOTS: List<ScenicSpot> = listOf(
        ScenicSpot(
            id = "tw-taipei-hub",
            region = Region.TAIWAN,
            category = ScenicCategory.HUB,
            latitude = 25.0478,
            longitude = 121.5170,
            distance = 680.0,
            headingDegrees = 25.0,
            pitchDegrees = 56.0,
            titles = Names(
                "Taipei Main Rail Hub",
                "台北車站三鐵共構",
                "台北駅トリプルハブ",
            ),
            guides = Names(
                "Where TRA, High Speed Rail, and Taipei Metro converge beneath Taiwan's busiest rail hub.",
                "台鐵、高鐵與多條捷運在此交會，俯瞰全台最繁忙的地下與站前軌道心臟。",
                "台鉄・高鉄・MRTが交差する台湾最大の鉄道ハブを上空から一望できます。",
            ),
        ),
        ScenicSpot(
            id = "tw-banqiao-viaduct",
            region = Region.TAIWAN,
            category = ScenicCategory.ELEVATED,
            latitude = 25.0143,
            longitude = 121.4637,
            distance = 560.0,
            headingDegrees = 40.0,
            pitchDegrees = 58.0,
            titles = Names(
                "Banqiao Urban Viaduct",
                "板橋都會立體匯流",
                "板橋・都市立体交差",
            ),
            guides = Names(
                "Elevated Circular Line viaducts weave through New Taipei's high-rise rail interchange.",
                "環狀線高架與三鐵走廊穿行新板特區大樓群，適合觀賞都會列車密集交會。",
                "環状線の高架と幹線が高層ビル群を縫うように交差する都会の鉄道風景です。",
            ),
        ),
        ScenicSpot(
            id = "tw-pingxi-shifen",
            region = Region.TAIWAN,
            category = ScenicCategory.SCENIC,
            latitude = 25.0423,
            longitude = 121.7768,
            distance = 420.0,
            headingDegrees = 120.0,
            pitchDegrees = 62.0,
            titles = Names(
                "Shifen Pingxi Valley",
                "十分老街平溪山谷",
                "十分・平渓渓谷ライン",
            ),
            guides = Names(
                "The Pingxi Branch Line winds along the Keelung River gorge right beside Shifen Old Street.",
                "平溪支線沿基隆河谷貼著老街屋簷慢行，是台灣最具代表性的山城鐵道景緻。",
                "基隆河の渓谷と老街の軒先を縫うように走る、平渓線の名撮影ポイントです。",
            ),
        ),
        ScenicSpot(
            id = "tw-ruifang-coast",
            region = Region.TAIWAN,
            category = ScenicCategory.HERITAGE,
            latitude = 25.1089,
            longitude = 121.8062,
            distance = 480.0,
            headingDegrees = 70.0,
            pitchDegrees = 60.0,
            titles = Names(
                "Ruifang Mountain Junction",
                "瑞芳山城與東北角分岔",
                "瑞芳・山間の分岐駅",
            ),
            guides = Names(
                "Historic mining-town junction where the Shen'ao Line leaves the Yilan Line, and where many Pingxi Line trains begin and end.",
                "宜蘭線在此分出深澳線，平溪線列車也多開到這裡，昔日礦業山城的鐵道咽喉至今列車往來不息。",
                "宜蘭線から深澳線が分岐し、平渓線の列車も多くが発着する、かつての炭鉱町の要衝です。",
            ),
        ),
        ScenicSpot(
            id = "tw-danhai-bay",
            region = Region.TAIWAN,
            category = ScenicCategory.SCENIC,
            latitude = 25.1852,
            longitude = 121.4180,
            distance = 620.0,
            headingDegrees = 225.0,
            pitchDegrees = 58.0,
            titles = Names(
                "Danhai Coastal Light Rail",
                "淡海輕軌河口視野",
                "淡海ライトレール河口",
            ),
            guides = Names(
                "The Blue Ocean light rail runs at street level along the Shalun shore to Tamsui Fisherman's Wharf, looking out over the river mouth.",
                "藍海線沿沙崙海岸平面行駛到淡水漁人碼頭，可遠眺淡水河出海口與夕陽海灣。",
                "藍海線が沙崙の海沿いを地上で走り、淡水漁人碼頭へ。淡水河の河口と夕日の湾を望めます。",
            ),
        ),
        ScenicSpot(
            id = "tw-kaohsiung-canopy",
            region = Region.TAIWAN,
            category = ScenicCategory.HUB,
            latitude = 22.6396,
            longitude = 120.3021,
            distance = 520.0,
            headingDegrees = 15.0,
            pitchDegrees = 55.0,
            titles = Names(
                "Kaohsiung Station Green Hill Canopy",
                "高雄車站綠之丘天棚",
                "高雄駅「緑の丘」大屋根",
            ),
            guides = Names(
                "The Green Hill Canopy spans the undergrounded station precinct beside the historic imperial-crown station hall.",
                "綠之丘天棚橫跨鐵道地下化後的站區，與帝冠式舊站體並立，是南台灣的嶄新鐵道門戶。",
                "地下化された駅エリアを覆う『緑の丘』大屋根が帝冠様式の旧駅舎と並び立つ、南台湾の新たな玄関口です。",
            ),
        ),
    )

    private val KYUSHU_SPOTS: List<ScenicSpot> = listOf(
        ScenicSpot(
            id = "jp-hakata-hub",
            region = Region.KYUSHU,
            category = ScenicCategory.HUB,
            latitude = 33.5897,
            longitude = 130.4207,
            distance = 640.0,
            headingDegrees = 20.0,
            pitchDegrees = 56.0,
            titles = Names(
                "Hakata Shinkansen Hub",
                "博多新幹線匯流",
                "博多新幹線ターミナル",
            ),
            guides = Names(
                "Where the Sanyo and Kyushu Shinkansen meet JR Kyushu express trains and Fukuoka Subway.",
                "山陽與九州新幹線在此直通銜接，加上在來線與福岡市地鐵，構成九州最強軌道樞紐。",
                "山陽・九州新幹線とJR九州在来線、福岡市地下鉄が集う九州最大のターミナルです。",
            ),
        ),
        ScenicSpot(
            id = "jp-mojiko-retro",
            region = Region.KYUSHU,
            category = ScenicCategory.HERITAGE,
            latitude = 33.9451,
            longitude = 130.9619,
            distance = 460.0,
            headingDegrees = 330.0,
            pitchDegrees = 60.0,
            titles = Names(
                "Mojiko Strait Terminus",
                "門司港海峽復古終點",
                "門司港レトロ終着駅",
            ),
            guides = Names(
                "Taisho-era wooden terminus facing the Kanmon Strait with classic bay platforms by the harbour.",
                "大正時期新文藝復興木造站房面向關門海峽，港灣梳形月台充滿懷舊鐵道氣息。",
                "関門海峡を望む大正建築の頭端式ホームが、九州鉄道の起点を今に伝えます。",
            ),
        ),
        ScenicSpot(
            id = "jp-kumamoto-castle",
            region = Region.KYUSHU,
            category = ScenicCategory.ELEVATED,
            latitude = 32.8032,
            longitude = 130.7079,
            distance = 520.0,
            headingDegrees = 350.0,
            pitchDegrees = 58.0,
            titles = Names(
                "Kumamoto Tram & Castle",
                "熊本市電與城下街景",
                "熊本市電と城下町",
            ),
            guides = Names(
                "Streetcars glide along tree-lined boulevards beneath the stone walls of Kumamoto Castle.",
                "路面電車沿護城河與林蔭大道穿梭，與熊本城石垣構成獨一無二的九州街景。",
                "熊本城の石垣と並木道に沿って路面電車が行き交う、風情ある城下町の風景です。",
            ),
        ),
        ScenicSpot(
            id = "jp-nagasaki-harbor",
            region = Region.KYUSHU,
            category = ScenicCategory.SCENIC,
            latitude = 32.7525,
            longitude = 129.8705,
            distance = 580.0,
            headingDegrees = 240.0,
            pitchDegrees = 60.0,
            titles = Names(
                "Nagasaki Harbor Terminus",
                "長崎港灣西九州新幹線",
                "長崎港と西九州新幹線",
            ),
            guides = Names(
                "Elevated Shinkansen platforms overlook Nagasaki's deep harbour and hillside terraces.",
                "高架新站房正對長崎港灣與坂道山城，西九州新幹線海鷗號從山海之間緩緩進站。",
                "長崎港と坂の街を望む高架ホームへ、西九州新幹線かもめが滑り込みます。",
            ),
        ),
        ScenicSpot(
            id = "jp-kagoshima-sakurajima",
            region = Region.KYUSHU,
            category = ScenicCategory.SCENIC,
            latitude = 31.5838,
            longitude = 130.5413,
            distance = 680.0,
            headingDegrees = 95.0,
            pitchDegrees = 62.0,
            titles = Names(
                "Kagoshima-Chuo & Sakurajima",
                "鹿兒島中央眺望櫻島",
                "鹿児島中央と桜島",
            ),
            guides = Names(
                "Southern terminus of the Kyushu Shinkansen with streetcars below and Sakurajima across the bay.",
                "九州新幹線最南端總站與路面電車交織，向東望去便是錦江灣與雄偉的櫻島火山。",
                "九州新幹線最南端の終着駅。東に錦江湾と雄大な桜島を望む絶景スポットです。",
            ),
        ),
    )

    private val KANSAI_SPOTS: List<ScenicSpot> = listOf(
        ScenicSpot(
            id = "jp-shin-osaka-three-levels",
            region = Region.KANSAI,
            category = ScenicCategory.HUB,
            latitude = 34.7334,
            longitude = 135.5002,
            distance = 620.0,
            headingDegrees = 30.0,
            pitchDegrees = 55.0,
            titles = Names(
                "Shin-Osaka on Three Levels",
                "新大阪三層立體交會",
                "新大阪・三層の立体交差",
            ),
            guides = Names(
                "JR's Kyoto Line on the ground, the Midosuji Line above it and the Shinkansen on top cross at Shin-Osaka.",
                "JR 京都線在地面、御堂筋線在高架、新幹線月台在最上層，三條路線在新大阪上下交會。",
                "地上のJR京都線、高架の御堂筋線、最上階の新幹線ホームが新大阪で上下に交差します。",
            ),
        ),
        ScenicSpot(
            id = "jp-umeda-osaka",
            region = Region.KANSAI,
            category = ScenicCategory.HUB,
            latitude = 34.7027,
            longitude = 135.4970,
            distance = 700.0,
            headingDegrees = 350.0,
            pitchDegrees = 58.0,
            titles = Names(
                "Umeda & Osaka Station",
                "梅田・大阪站",
                "梅田・大阪駅",
            ),
            guides = Names(
                "JR's Osaka, the Midosuji Line's Umeda and Hankyu's Osaka-umeda stand side by side in northern Osaka's busiest rail hub.",
                "JR 大阪站、御堂筋線梅田站與阪急大阪梅田站緊鄰，是大阪北邊最大的轉乘樞紐。",
                "JR大阪駅、御堂筋線梅田駅、阪急大阪梅田駅が隣り合う、大阪北部・梅田最大のターミナルです。",
            ),
        ),
        ScenicSpot(
            id = "jp-midosuji-yodogawa",
            region = Region.KANSAI,
            category = ScenicCategory.ELEVATED,
            latitude = 34.7188,
            longitude = 135.4985,
            distance = 560.0,
            headingDegrees = 90.0,
            pitchDegrees = 60.0,
            titles = Names(
                "Midosuji Line over the Yodo",
                "御堂筋線跨越淀川",
                "淀川を渡る御堂筋線",
            ),
            guides = Names(
                "Between Nakatsu and Nishinakajima-Minamigata the subway comes up and crosses the wide Yodo River on a long bridge.",
                "地下鐵御堂筋線在中津與西中島南方之間鑽出地面，以長橋跨越淀川。",
                "中津〜西中島南方間で地下鉄が地上に出て、長い橋で淀川を渡ります。",
            ),
        ),
        ScenicSpot(
            id = "jp-yamazaki-tennozan",
            region = Region.KANSAI,
            category = ScenicCategory.SCENIC,
            latitude = 34.8913,
            longitude = 135.6792,
            distance = 760.0,
            headingDegrees = 240.0,
            pitchDegrees = 60.0,
            titles = Names(
                "Yamazaki below Tennozan",
                "山崎・天王山並行路段",
                "山崎・天王山の並走区間",
            ),
            guides = Names(
                "In the narrow pass between Tennozan and the Yodo, JR's Kyoto Line and Hankyu's Kyoto Line run side by side.",
                "天王山與淀川之間的狹窄走廊，JR 京都線與阪急京都本線緊貼著並行。",
                "天王山と淀川に挟まれた狭い回廊を、JR京都線と阪急京都線が並んで走ります。",
            ),
        ),
        ScenicSpot(
            id = "jp-kyoto-station",
            region = Region.KANSAI,
            category = ScenicCategory.HERITAGE,
            latitude = 34.9858,
            longitude = 135.7587,
            distance = 640.0,
            headingDegrees = 0.0,
            pitchDegrees = 56.0,
            titles = Names(
                "Kyoto Station & Kyoto Tower",
                "京都站與京都塔",
                "京都駅と京都タワー",
            ),
            guides = Names(
                "The old capital's gateway, where JR's Kyoto and Kobe Lines begin, with Kyoto Tower across the square.",
                "古都的玄關，JR 京都・神戶線從這裡出發，站前就是京都塔。",
                "古都の玄関口。JR京都・神戸線の起点で、駅前に京都タワーがそびえます。",
            ),
        ),
        ScenicSpot(
            id = "jp-kobe-rokko-sea",
            region = Region.KANSAI,
            category = ScenicCategory.SCENIC,
            latitude = 34.6946,
            longitude = 135.1953,
            distance = 720.0,
            headingDegrees = 200.0,
            pitchDegrees = 58.0,
            titles = Names(
                "Sannomiya between Rokko and the Sea",
                "三之宮：六甲山與神戶港之間",
                "三ノ宮・六甲山と神戸港のあいだ",
            ),
            guides = Names(
                "JR's Kobe Line threads between the Rokko mountains and the sea, with Kobe's harbour and Port Tower to the south.",
                "JR 神戶線夾在六甲山與大海之間，往南望去是神戶港與港塔。",
                "六甲山と海に挟まれてJR神戸線が走り、南に神戸港とポートタワーを望みます。",
            ),
        ),
    )

    private val HONG_KONG_SPOTS: List<ScenicSpot> = listOf(
        ScenicSpot(
            id = "hk-victoria-central",
            region = Region.HONG_KONG,
            category = ScenicCategory.HUB,
            latitude = 22.2820,
            longitude = 114.1585,
            distance = 640.0,
            headingDegrees = 20.0,
            pitchDegrees = 58.0,
            titles = Names(
                "Central & Victoria Harbour",
                "中環與維港跨海幹線",
                "セントラル・ビクトリア港",
            ),
            guides = Names(
                "High-density MTR lines and Airport Express link Central's skyline across Victoria Harbour.",
                "港島綫、荃灣綫與機場快綫交織於摩天樓與維多利亞港岸之間，展現極致高密度軌道都會。",
                "超高層ビル群とビクトリア港を結ぶ、香港MTRの中枢ネットワークを一望できます。",
            ),
        ),
        ScenicSpot(
            id = "hk-tsingma-bridge",
            region = Region.HONG_KONG,
            category = ScenicCategory.SCENIC,
            latitude = 22.3514,
            longitude = 114.0742,
            distance = 780.0,
            headingDegrees = 280.0,
            pitchDegrees = 62.0,
            titles = Names(
                "Tsing Ma Airport Express",
                "青馬大橋機場快綫",
                "青馬大橋エアポートエクスプレス",
            ),
            guides = Names(
                "Double-deck suspension bridge carrying the Airport Express and Tung Chung Line over Ma Wan Channel.",
                "雙層公路鐵路懸索橋橫跨馬灣海峽，機場快綫與東涌綫列車疾馳於蔚藍海面之上。",
                "馬湾海峡を跨ぐ二層吊り橋を、エアポートエクスプレスと東涌線が駆け抜けます。",
            ),
        ),
        ScenicSpot(
            id = "hk-west-kowloon",
            region = Region.HONG_KONG,
            category = ScenicCategory.ELEVATED,
            latitude = 22.3037,
            longitude = 114.1650,
            distance = 560.0,
            headingDegrees = 160.0,
            pitchDegrees = 56.0,
            titles = Names(
                "West Kowloon Waterfront Hub",
                "西九龍高鐵與海濱天際線",
                "西九龍ウォーターフロント",
            ),
            guides = Names(
                "Sculpted station roofline rises beside Kowloon's towers overlooking Victoria Harbour.",
                "曲面屋頂總站與九龍站上蓋高樓相映，南望維港兩岸燈火與跨海渡輪航道。",
                "流線型の駅舎と高層ビル群が並ぶ西九龍から、維港のスカイラインを望めます。",
            ),
        ),
        ScenicSpot(
            id = "hk-hung-hom-heritage",
            region = Region.HONG_KONG,
            category = ScenicCategory.HERITAGE,
            latitude = 22.3029,
            longitude = 114.1816,
            distance = 520.0,
            headingDegrees = 45.0,
            pitchDegrees = 57.0,
            titles = Names(
                "Hung Hom Rail Junction",
                "紅磡跨界鐵道樞紐",
                "紅磡鉄道ジャンクション",
            ),
            guides = Names(
                "Historic Kowloon-Canton Railway hub, where the East Rail Line now continues under the harbour and meets the Tuen Ma Line.",
                "百年九廣鐵路南端要衝，如今東鐵綫從這裡延伸過海，屯馬綫也在此轉乘。",
                "伝統ある九広鉄道の要衝。東鉄線はここから海底を越え、屯馬線と乗り換えられます。",
            ),
        ),
    )

    private val ROVANIEMI_SPOTS: List<ScenicSpot> = listOf(
        ScenicSpot(
            id = "fi-rovaniemi-station",
            region = Region.ROVANIEMI,
            category = ScenicCategory.HERITAGE,
            latitude = 66.4979,
            longitude = 25.7058,
            distance = 460.0,
            headingDegrees = 35.0,
            pitchDegrees = 58.0,
            titles = Names(
                "Rovaniemi Arctic Station",
                "羅瓦涅米極圈車站",
                "ロヴァニエミ北極圏駅",
            ),
            guides = Names(
                "Gateway station for VR's Arctic night expresses, framed by Nordic pines and Lapland snow.",
                "芬蘭國鐵極地快車停靠的北極圈門戶，1953 年完工的暖黃灰泥與紅磚站房在冬雪與針葉林映襯下格外溫潤。",
                "フィンランド国鉄の夜行列車が発着する、北極圏ラプランドの玄関口です。",
            ),
        ),
        ScenicSpot(
            id = "fi-kemijoki-bridge",
            region = Region.ROVANIEMI,
            category = ScenicCategory.SCENIC,
            latitude = 66.4960,
            longitude = 25.7374,
            distance = 540.0,
            headingDegrees = 350.0,
            pitchDegrees = 60.0,
            titles = Names(
                "Kemijoki River Rail Bridge",
                "凱米河鐵路大橋",
                "ケミヨキ川鉄道橋",
            ),
            guides = Names(
                "Rail bridge spanning the broad confluence of the Kemijoki and Ounasjoki rivers.",
                "單線鐵橋筆直橫跨寬闊的凱米河與奧納斯河匯流處，冬季河面冰封景致壯闊。",
                "広大なケミヨキ川を渡る単線鉄道橋。冬は凍結した川面と列車が美しい絶景です。",
            ),
        ),
        ScenicSpot(
            id = "fi-arctic-circle-line",
            region = Region.ROVANIEMI,
            category = ScenicCategory.SCENIC,
            latitude = 66.5634,
            longitude = 26.3895,
            distance = 620.0,
            headingDegrees = 50.0,
            pitchDegrees = 62.0,
            titles = Names(
                "Arctic Forest Corridor",
                "北極圈林海鐵道走廊",
                "北極圏の森の鉄道回廊",
            ),
            guides = Names(
                "Tracks stretch northeast across 66.5°N through quiet Lapland boreal forests.",
                "鐵軌向東北延伸穿越北緯 66.5° 針葉林海，感受北歐極地長途鐵道的靜謐與遼闊。",
                "北緯66.5度の針葉樹林を貫く、静謐で雄大な北極圏の鉄道回廊です。",
            ),
        ),
        ScenicSpot(
            id = "fi-rovaniemi-yard",
            region = Region.ROVANIEMI,
            category = ScenicCategory.HUB,
            latitude = 66.4980,
            longitude = 25.7078,
            distance = 500.0,
            headingDegrees = 210.0,
            pitchDegrees = 56.0,
            titles = Names(
                "Arctic Night-Train Yard",
                "極地夜車與貨運調車場",
                "極地夜行列車操車場",
            ),
            guides = Names(
                "Double-deck sleeper coaches and car-carrier wagons assemble here for the overnight run south.",
                "雙層臥鋪客車與汽車載運車廂在此編組整備，為南下赫爾辛基的長途夜行做好準備。",
                "二階建て寝台車やカートレインが組成される、長距離夜行列車の基地です。",
            ),
        ),
    )

    /** Every viewpoint, in iOS's order (`allScenicSpots`). */
    val ALL_SCENIC_SPOTS: List<ScenicSpot> = TAIWAN_SPOTS + KYUSHU_SPOTS + KANSAI_SPOTS + HONG_KONG_SPOTS + ROVANIEMI_SPOTS

    // endregion
}
