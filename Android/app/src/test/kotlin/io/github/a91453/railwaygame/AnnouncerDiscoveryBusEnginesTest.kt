package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailDiscoveryEngine.Coordinate
import io.github.a91453.railwaygame.RailDiscoveryEngine.Countries
import io.github.a91453.railwaygame.RailDiscoveryEngine.Frame
import io.github.a91453.railwaygame.RailDiscoveryEngine.Language
import io.github.a91453.railwaygame.RailDiscoveryEngine.Names
import io.github.a91453.railwaygame.RailDiscoveryEngine.OwnershipFilter
import io.github.a91453.railwaygame.RailDiscoveryEngine.RealLine
import io.github.a91453.railwaygame.RailDiscoveryEngine.RealRailways
import io.github.a91453.railwaygame.RailDiscoveryEngine.RealStation
import io.github.a91453.railwaygame.RailDiscoveryEngine.RealSystem
import io.github.a91453.railwaygame.RailDiscoveryEngine.Region
import io.github.a91453.railwaygame.RailDiscoveryEngine.ScenicCategory
import io.github.a91453.railwaygame.RailDiscoveryEngine.SwiftText
import io.github.a91453.railwaygame.RailDiscoveryEngine.Words
import io.github.a91453.railwaygame.RailDiscoveryEngine.WorldPoint
import java.io.ByteArrayInputStream
import java.security.MessageDigest
import java.util.Base64
import java.util.zip.GZIPInputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2202: [CabAnnouncerEngine], [RailDiscoveryEngine] and
 * [BusRouteEditorEngine] against the Swift they are ported from, and the
 * empty runs of [EmptyRunTurnBackEngine] on lines that keep right.
 *
 * Each sweep draws its questions from the same seeded generator Swift drew
 * them from and writes one row an answer; the SHA-256 of all rows is the one of
 * the unchanged `Sources/`, compiled with Swift 6.4.4. The worlds asked about,
 * and what the Swift files not ported here answer about them, are Swift's own,
 * recorded in [Golden].
 */
class AnnouncerDiscoveryBusEnginesTest {
    // region The sweeps' tools

    /** SplitMix64, as the Swift side draws. */
    private class Rng(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun below(bound: Int): Int = (next() % bound.toULong()).toInt()

        fun <T> pick(items: List<T>): T = items[below(items.size)]
    }

    private class Rows(private val name: String) {
        private val rows = ArrayList<String>()

        fun add(row: String) {
            rows += row
        }

        fun check(count: Int, sha256: String) {
            val text = rows.joinToString("") { "$it\n" }
            assertEquals("$name: rows", count, rows.size)
            assertEquals("$name: SHA-256 of the rows", sha256, sha256(text))
        }
    }

    private companion object {
        fun sha256(text: String): String =
            MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

        fun hex(value: Double): String = value.toRawBits().toULong().toString(16)

        fun bit(value: Boolean): String = if (value) "1" else "0"

        fun orDash(value: String?): String = value ?: "-"

        val LANGUAGES = listOf(Language.ENGLISH, Language.TRADITIONAL_CHINESE, Language.JAPANESE)

        /** The Japanese sentences the three engines ask for, as the game has them. */
        val JAPANESE: Map<String, String> = Golden["japanese"].obj().members.mapValues { it.value.text() }

        val SENTENCES = RailDiscoveryEngine.JapaneseSentences { key, arguments ->
            fun render(template: String, args: List<String>): String =
                Regex("\\{(\\d+)}").replace(template) { Regex.escapeReplacement(args[it.groupValues[1].toInt()]).replace("\\", "") }
            // Swift's `DisplayLanguage.text` resolves string interpolations through the String overload
            // (`TranslationTable.translate(_: String)`), where `{0} stops` (6 fixed chars) beats `{0} · {1}` (3 fixed chars).
            if (key == "{0} · {1}" && arguments.size == 2 && arguments[1].endsWith(" stops")) {
                JAPANESE["{0} stops"]?.let { return@JapaneseSentences render(it, listOf("${arguments[0]} · ${arguments[1].removeSuffix(" stops")}")) }
            }
            JAPANESE[key]?.let { render(it, arguments) }
        }

        fun words(language: Language) = Words(language, SENTENCES)

        fun JsonValue.obj(): JsonValue.Object = this as JsonValue.Object

        fun JsonValue.list(): List<JsonValue> = (this as JsonValue.Array).items

        fun JsonValue.text(): String = (this as JsonValue.Text).value

        fun JsonValue.long(): Long = (this as JsonValue.Number).value

        fun JsonValue.int(): Int = Math.toIntExact(long())

        /** A `Double`, written as its bits. */
        fun JsonValue.double(): Double = Double.fromBits(long())

        fun JsonValue.Object.at(key: String): JsonValue = members.getValue(key)

        fun JsonValue.names(): Names = list().let { Names(it[0].text(), it[1].text(), it[2].text()) }

        fun JsonValue.anchor(): GeoAnchor = checkNotNull(GeoAnchor.create(list()[0].long(), list()[1].long()))
    }

    // endregion

    // region Rail discovery

    /** A frame that knows the places Swift's answered for. */
    private class PlacesFrame(private val places: Map<Coordinate, WorldPoint>) : Frame {
        override fun worldPosition(latitude: Double, longitude: Double): WorldPoint = places.getValue(Coordinate(latitude, longitude))

        /** A world point as a coordinate that only [RecordedRailways] reads. */
        override fun coordinate(worldX: Double, worldY: Double): Coordinate = Coordinate(worldX, worldY)
    }

    @Test
    fun curatedSpotsAreSwiftsToTheLastBit() {
        val rows = Rows("railStatic")
        for (region in Region.entries) {
            val box = region.coordinateBounds
            val edges = listOf(box.minLatitude, box.maxLatitude, box.minLongitude, box.maxLongitude).map(::hex)
            rows.add((listOf(region.id, region.countryCode) + edges + LANGUAGES.map(region::name)).joinToString("|"))
            for (spot in RailDiscoveryEngine.curatedSpots(region)) {
                val numbers = listOf(
                    spot.latitude, spot.longitude, spot.distance, spot.headingDegrees, spot.pitchDegrees, spot.headingRadians, spot.pitchRadians,
                    spot.coordinate.latitude, spot.coordinate.longitude,
                )
                rows.add(
                    (listOf(spot.id, spot.region.rawValue, spot.category.rawValue) + numbers.map(::hex) + LANGUAGES.map(spot::title) + LANGUAGES.map(spot::guideNote))
                        .joinToString("|"),
                )
            }
        }
        for (category in ScenicCategory.entries) rows.add((listOf(category.id, category.symbolName) + LANGUAGES.map(category::title)).joinToString("|"))
        for (filter in OwnershipFilter.entries) rows.add((listOf(filter.id) + LANGUAGES.map { filter.title(words(it)) }).joinToString("|"))
        rows.add(
            RailDiscoveryEngine.ALL_SCENIC_SPOTS.joinToString(",") { it.id } + "|" + hex(RailDiscoveryEngine.BOOKMARK_MATCH_RADIUS_METRES) + "|" +
                hex(RailDiscoveryEngine.JAPAN_EAST_OF_KYUSHU),
        )
        rows.check(38, "be92a4e00f12e34dff0de27989835e7b69899dc51a3cdbfc11958a133439c98f")
    }

    @Test
    fun searchToursPlacesAndMapsAreSwifts() {
        val rng = Rng(2202uL)
        val all = RailDiscoveryEngine.ALL_SCENIC_SPOTS
        searches(rng, all)
        tours(rng, all)
        val rows = Rows("railDetect")
        val countries = Golden["countries"].list().map { it.text() }
        for (i in 0 until 600) {
            val base = ANCHORS[rng.below(5)]
            val wide = rng.below(3) == 0
            val latitude = base.latitude + rng.below(if (wide) 80_000_000 else 8_000_000) - (if (wide) 40_000_000 else 4_000_000)
            val longitude = base.longitude + rng.below(if (wide) 120_000_000 else 8_000_000) - (if (wide) 60_000_000 else 4_000_000)
            val region = RailDiscoveryEngine.detect(GeoAnchor.create(latitude, longitude), Countries { countries[i] })
            rows.add("$i|$latitude|$longitude|${orDash(region?.rawValue)}")
        }
        rows.check(600, "92fdb78104bde22bdb946c5b5ef951095c7edd73f3954e3151971807fabedc7e")
        maps(rng, all)
        assertNull(RailDiscoveryEngine.detect(null, Countries { "TW" }))
    }

    private fun searches(rng: Rng, all: List<RailDiscoveryEngine.ScenicSpot>) {
        val rows = Rows("railSearch")
        fun word(most: Int): String = (0 until rng.below(most + 1)).joinToString("") { rng.pick(CHARACTERS) }
        repeat(3_000) {
            val text = word(8)
            val part = word(2)
            val a = RailDiscoveryEngine.normalize(text)
            val b = RailDiscoveryEngine.normalize(part)
            rows.add("$a|$b|${bit(SwiftText.contains(a, b))}${bit(SwiftText.same(a, b))}|${SwiftText.trimmed(text)}")
        }
        repeat(1_500) {
            val spot = rng.pick(all)
            val language = LANGUAGES[rng.below(3)]
            // Every character of these is one unit of UTF-16.
            val text = if (rng.below(2) == 0) spot.title(language) else spot.guideNote(language)
            val at = rng.below(text.length)
            val query = RailDiscoveryEngine.normalize(text.substring(at, minOf(text.length, at + 1 + rng.below(4))))
            rows.add("$query|${all.filter { it.matches(query) }.joinToString(",") { it.id }}")
        }
        rows.check(4500, "ea7a2fa8faf09801c5d544e6eae43ca39fbee82cc2d3a23a567439bf866d2000")
    }

    private fun tours(rng: Rng, all: List<RailDiscoveryEngine.ScenicSpot>) {
        val rows = Rows("railTours")
        repeat(300) { round ->
            val spots = List(rng.below(6)) { rng.pick(all) }
            var tour = RailDiscoveryEngine.Tour.of(spots, rng.below(12) - 4)
            val out = arrayListOf("$round", tour.progressText, orDash(tour.currentSpot?.id))
            repeat(6) {
                when (rng.below(3)) {
                    0 -> {
                        tour = tour.next()
                        out += "n" + orDash(tour.currentSpot?.id)
                    }
                    1 -> {
                        tour = tour.previous()
                        out += "p" + orDash(tour.currentSpot?.id)
                    }
                    else -> {
                        val chosen = tour.select(rng.pick(all).id)
                        out += "s" + orDash(chosen?.currentSpot?.id)
                        tour = chosen ?: tour
                    }
                }
                out += tour.progressText
            }
            rows.add(out.joinToString("|"))
        }
        rows.check(300, "925ba0af71a110c22d6f7a4804dbf301869ae6ee757b97962e14fb8c5ee6dc79")
    }

    private fun maps(rng: Rng, all: List<RailDiscoveryEngine.ScenicSpot>) {
        val rows = Rows("railMaps")
        val maps = Golden["maps"].list().iterator()
        for ((index, anchor) in ANCHORS.withIndex()) {
            for (side in listOf(1L shl 20, 1L shl 23, 1L shl 25)) {
                val places = maps.next().list().map { it.double() }.chunked(2)
                val frame = PlacesFrame(all.indices.associate { all[it].coordinate to WorldPoint(places[it][0], places[it][1]) })
                val country = listOf("JP", "JP", "TW", "HK", "FI")[index]
                val world = RailDiscoveryEngine.World(CatalogWorldBounds(side, side / 2), geoAnchor = anchor, frame = frame)
                val region = RailDiscoveryEngine.detect(anchor, Countries { country })
                for (language in LANGUAGES) {
                    val query = rng.pick(listOf("", "臺", "station", "海", "駅", "Main ", "zz"))
                    val category = if (rng.below(2) == 0) null else rng.pick(ScenicCategory.entries)
                    rows.add(
                        "$index|$side|${orDash(region?.rawValue)}|" +
                            RailDiscoveryEngine.curatedSpots(world, region, category, query).joinToString(",") { it.id } + "|" +
                            all.filter { it.isWithinMap(world) }.joinToString(",") { it.id },
                    )
                    rows.add(orDash(RailDiscoveryEngine.tour(world, region, category, rng.pick(all).id).currentSpot?.id))
                    repeat(4) {
                        val spot = rng.pick(all)
                        val view = spot.cameraFlight(frame, language)
                        val dx = (rng.below(20_001) - 10_000).toDouble()
                        val dy = (rng.below(20_001) - 10_000).toDouble()
                        val saved = listOf(WorldPoint(view.worldX + dx, view.worldY + dy))
                        val numbers = listOf(view.worldX, view.worldY, view.distance, view.heading, view.pitch, view.targetElevation, view.lean)
                        rows.add(
                            (listOf(view.name) + numbers.map(::hex) + bit(view.savedIn3D) + bit(RailDiscoveryEngine.isBookmarked(spot, saved, frame)))
                                .joinToString("|"),
                        )
                    }
                }
            }
        }
        rows.check(270, "35c807c8b8171477a9b08078e0f99d2946c4a5a0573279141ed92e88a9dd4b8c")
    }

    /** Real railways as Swift read them; the nearest station is asked only of the world's own stations. */
    private class RecordedRailways(fixture: JsonValue.Object, world: List<Station>) : RealRailways {
        private val systems = fixture.at("systems").list().map { row ->
            row.list().let { RealSystem(it[0].text(), Names(it[1].text(), it[2].text(), it[3].text())) }
        }
        val places = HashMap<Coordinate, WorldPoint>()

        /** A place on the Earth, by its world point: only [PlacesFrame] reads either. */
        private fun place(x: Double, y: Double): Coordinate = Coordinate(x, y).also { places[it] = WorldPoint(x, y) }

        override val lines = fixture.at("realLines").list().map { row ->
            val (system, name, key, points) = row.list()
            RealLine(systems[system.int()], name.text(), key.text(), points.list().map { it.double() }.chunked(2) { (x, y) -> place(x, y) })
        }
        private val classes = HashMap<String, Names>()
        override val stations = fixture.at("realStations").list().map { row ->
            val cells = row.list()
            val at = cells[6].list().map { it.double() }
            if (cells[7].list().isNotEmpty()) classes[cells[1].text()] = cells[7].names()
            RealStation(
                systems[cells[0].int()], cells[1].text(), cells[2].text().takeIf { cells[3].int() == 1 }, cells[4].text().takeIf { cells[5].int() == 1 },
                place(at[0], at[1]),
            )
        }
        private val stops = fixture.at("stops").obj().members.mapValues { entry -> entry.value.list().map { it.text() } }
        private val nearest = fixture.at("nearest").list().mapIndexed { index, at ->
            val point = world[index].point
            Coordinate(point.x.toDouble(), point.y.toDouble()) to stations.getOrNull(at.int())
        }.toMap()

        override fun stops(lineKey: String): List<String> = stops[lineKey].orEmpty()

        override fun nearestStation(to: Coordinate, maximumDistanceMetres: Double): RealStation? {
            assertEquals(350.0, maximumDistanceMetres, 0.0)
            check(to in nearest)
            return nearest[to]
        }

        override fun stationClass(chinese: String): Names? = classes[chinese]
    }

    @Test
    fun theNetworkSearchListsWhatSwiftLists() {
        val rows = Rows("railNetworks")
        // The questions' own generator: the fixture's worlds took their part of Swift's.
        val chosen = Golden["queries"].list().map { it.text() }.iterator()
        for (fixture in Golden["networks"].list().map { it.obj() }) {
            fixture.at("skipped").list().forEach { rows.add(it.text()) }
            val stations = fixture.at("stations").list().map(Station::fromJson)
            val railways = RecordedRailways(fixture, stations)
            val world = RailDiscoveryEngine.World(
                bounds = CatalogWorldBounds(1L shl 21, 1L shl 21),
                stations = stations,
                lines = fixture.at("lines").list().map(ServiceLineEngine.ServiceLine::fromJson),
                trains = fixture.at("trains").list().map(Train::fromJson),
                acquisitions = fixture.at("acquisitions").list().map { LineAcquisitionEngine.LineAcquisition.fromJson(it, 1L) },
                geoAnchor = fixture.at("anchor").anchor(),
                frame = PlacesFrame(railways.places),
            )
            for (language in LANGUAGES) {
                for (real in listOf(railways, null)) network(world, real, language, chosen, rows)
            }
        }
        rows.check(1745, "1a6331413951916767ee868d803f12481ed63f677666216408a62c1a458b6862")
    }

    private fun network(world: RailDiscoveryEngine.World, real: RealRailways?, language: Language, chosen: Iterator<String>, rows: Rows) {
        val words = words(language)
        val network = RailDiscoveryEngine.Network(world, real, words)
        for (x in network.routes) {
            val view = x.cameraFlight()
            rows.add(
                listOf(
                    x.id, x.name, x.subtitle, x.systemName, bit(x.isAcquired), bit(x.isPlayerBuilt), x.activeTrainCount, x.stationCount, hex(x.worldX),
                    hex(x.worldY), x.searchTerms.joinToString("~"), x.statusSummary(words), view.name, hex(view.distance), hex(view.pitch),
                ).joinToString("|"),
            )
        }
        for (x in network.stations) {
            val view = x.cameraFlight()
            rows.add(
                listOf(
                    x.id, x.name, orDash(x.secondaryName), x.systemName, x.categoryBadge, bit(x.isOwned), x.activeTrainCount, hex(x.worldX), hex(x.worldY),
                    x.searchTerms.joinToString("~"), x.statusSummary(words), view.name, hex(view.distance), hex(view.pitch),
                ).joinToString("|"),
            )
        }
        for (filter in OwnershipFilter.entries) {
            for (query in listOf("", "臺", "a", "line", "站", " 駅", "tra", "Company", chosen.next())) {
                rows.add(
                    network.routes(filter, query).joinToString(",") { it.id } + "|" + network.stations(filter, query).joinToString(",") { it.id },
                )
            }
        }
        val key = RailDiscoveryEngine.NetworkKey.of(world, real != null, language)
        rows.add(
            "${bit(key.hasRailways)}|${key.lines.joinToString(",") { it.rawValue.toString() }}|${key.stops}|${key.stations}|${key.acquisitions}|" +
                "${key.trains}|${key.placedTrains}",
        )
    }

    // endregion


    // region Cab announcer

    private fun fmtCabSeg(segment: CabAnnouncerEngine.Segment): String = when (segment) {
        is CabAnnouncerEngine.Segment.Phrase -> "P:${segment.phrase.rawValue}"
        is CabAnnouncerEngine.Segment.StationName -> "S:${segment.rawName}/${segment.spokenText}/${segment.language.bcp47}"
        is CabAnnouncerEngine.Segment.SpokenText -> "T:${segment.text}/${segment.language.bcp47}"
        is CabAnnouncerEngine.Segment.Pause -> "Z:${segment.milliseconds}"
    }

    private fun fmtCabSegs(segments: List<CabAnnouncerEngine.Segment>): String = segments.joinToString(",", transform = ::fmtCabSeg)

    private fun fmtCabAnn(a: CabAnnouncerEngine.Announcement?): String {
        if (a == null) return "nil"
        val coords = a.stationAudioContext.stationCoordinates.keys.sorted().joinToString(";") { k ->
            val c = a.stationAudioContext.stationCoordinates.getValue(k)
            "$k=${hex(c.latitude)},${hex(c.longitude)}"
        }
        return listOf(
            "${a.key.trainId.rawValue}:${a.key.cycle}:${a.key.stopIndex}:${a.key.phase.rawValue}",
            a.text, a.voiceLanguage, a.stationName, bit(a.isTerminus),
            a.transferLines.joinToString("~"),
            fmtCabSegs(a.segments),
            a.speechLanguages.joinToString(",") { it.bcp47 },
            orDash(a.stationAudioContext.region?.rawValue),
            orDash(a.stationAudioContext.systemId),
            coords,
        ).joinToString("|")
    }

    private fun cabCatalog(): CabAnnouncerEngine.Catalog {
        val obj = Golden["cabCatalog"].obj()
        val through = obj.at("throughRuns").list().map { row ->
            val items = row.list()
            items[0].text() to items[1].names()
        }
        val lines = obj.at("lines").list().map { row ->
            val items = row.list()
            CabAnnouncerEngine.CatalogLine(items[0].text(), items[1].text(), items[2].names())
        }
        val tra = obj.at("tra").obj().members.mapValues { it.value.names() }
        return CabAnnouncerEngine.Catalog(through, lines, tra)
    }

    private fun cabSpokenMap(): Map<String, Names> =
        Golden["cabSpoken"].obj().members.mapValues { it.value.names() }

    private fun cabTrainTitles(): Map<String, Names> =
        Golden["cabTrainTitles"].obj().members.mapValues { it.value.names() }

    @Test
    fun cabAnnouncerModePhrasesCatalogAndSafetyAreSwifts() {
        val rows = Rows("cabStatic")
        rows.add(
            listOf(
                CabAnnouncerEngine.Mode.STORAGE_KEY, bit(CabAnnouncerEngine.Mode.DEFAULT_ENABLED),
                CabAnnouncerEngine.Mode.MAXIMUM_SPEED.tenthsPerTick.toString(),
                hex(CabAnnouncerEngine.DEPARTURE_START_METRES), hex(CabAnnouncerEngine.DEPARTURE_WINDOW_METRES),
                hex(CabAnnouncerEngine.APPROACH_METRES), hex(CabAnnouncerEngine.HIGH_SPEED_APPROACH_METRES),
                hex(CabAnnouncerEngine.MINIMUM_REMAINING_METRES),
                CabAnnouncerEngine.PREFIX_TO_STATION_MS.toString(), CabAnnouncerEngine.CLAUSE_PAUSE_MS.toString(),
                CabAnnouncerEngine.LANGUAGE_SWITCH_MS.toString(),
            ).joinToString("|"),
        )
        val views = listOf(
            CabAnnouncerEngine.FollowView.CAB to "cab",
            CabAnnouncerEngine.FollowView.WINDOW to "window",
            CabAnnouncerEngine.FollowView.BACK to "back",
            CabAnnouncerEngine.FollowView.ABOVE_BACK to "aboveBack",
            CabAnnouncerEngine.FollowView.SIDE to "side",
            CabAnnouncerEngine.FollowView.STATION to "station",
        )
        for ((v, name) in views) rows.add("view|$name|${bit(CabAnnouncerEngine.Mode.allows(v))}")
        for (sp in GameSpeed.entries) {
            for (paused in listOf(false, true)) {
                rows.add("speed|${sp.tenthsPerTick}|${bit(paused)}|${bit(CabAnnouncerEngine.Mode.allows(sp, paused))}")
            }
        }
        val optViews = listOf<CabAnnouncerEngine.FollowView?>(null) + views.map { it.first }
        for (fol in listOf(false, true)) {
            for ((vi, v) in optViews.withIndex()) {
                for (sp in listOf(GameSpeed.PAUSED, GameSpeed.X1, GameSpeed.X10, GameSpeed.X60, GameSpeed.NORMAL, GameSpeed.FAST)) {
                    for (paused in listOf(false, true)) {
                        for (en in listOf(false, true)) {
                            for (snd in listOf(false, true)) {
                                rows.add(
                                    "sil|${bit(fol)}|$vi|${sp.tenthsPerTick}|${bit(paused)}|${bit(en)}|${bit(snd)}|" +
                                        bit(CabAnnouncerEngine.Mode.shouldSilence(fol, v, sp, paused, en, snd)),
                                )
                            }
                        }
                    }
                }
            }
        }
        for (lang in LANGUAGES) {
            val w = words(lang)
            rows.add(
                listOf(
                    "mode", CabAnnouncerEngine.voiceLanguage(lang), CabAnnouncerEngine.Mode.toggleTitle(w),
                    CabAnnouncerEngine.Mode.statusText(true, w), CabAnnouncerEngine.Mode.statusText(false, w),
                    CabAnnouncerEngine.Mode.hint(true, w), CabAnnouncerEngine.Mode.hint(false, w),
                ).joinToString("|"),
            )
        }
        for (sl in CabAnnouncerEngine.SpeechLanguage.entries) {
            rows.add("sl|${sl.bcp47}|${LANGUAGES.indexOf(CabAnnouncerEngine.displayLanguage(sl))}")
        }
        val optRegions = listOf<Region?>(null) + Region.entries
        for (r in optRegions) {
            for ((li, l) in LANGUAGES.withIndex()) {
                rows.add("pair|${orDash(r?.rawValue)}|$li|${CabAnnouncerEngine.SpeechLanguage.pair(r, l).joinToString(",") { it.bcp47 }}")
            }
        }
        for (p in CabAnnouncerEngine.Phrase.entries) rows.add("phr|${p.rawValue}|${p.language.bcp47}")
        for (k in CabAnnouncerEngine.SPOKEN_JAPANESE_ROUTE_NAMES.keys.sorted()) {
            rows.add("jaRoute|$k|${CabAnnouncerEngine.SPOKEN_JAPANESE_ROUTE_NAMES.getValue(k)}")
        }
        val catalog = cabCatalog()
        for (qid in Golden["cabBuyIds"].list().map { it.text() }) {
            val found = CabAnnouncerEngine.purchasedName(catalog, qid)
            rows.add("buy|$qid|${found?.let { LANGUAGES.joinToString("~") { l -> it[l] } } ?: "nil"}")
        }
        val langLists = listOf(
            emptyList(),
            listOf(CabAnnouncerEngine.SpeechLanguage.JA_JP),
            listOf(CabAnnouncerEngine.SpeechLanguage.ZH_TW),
            listOf(CabAnnouncerEngine.SpeechLanguage.ZH_HK),
            listOf(CabAnnouncerEngine.SpeechLanguage.FI_FI),
            listOf(CabAnnouncerEngine.SpeechLanguage.EN_US),
            listOf(CabAnnouncerEngine.SpeechLanguage.JA_JP, CabAnnouncerEngine.SpeechLanguage.EN_US),
            listOf(CabAnnouncerEngine.SpeechLanguage.ZH_TW, CabAnnouncerEngine.SpeechLanguage.EN_US),
            listOf(CabAnnouncerEngine.SpeechLanguage.ZH_HK, CabAnnouncerEngine.SpeechLanguage.EN_US),
            listOf(CabAnnouncerEngine.SpeechLanguage.FI_FI, CabAnnouncerEngine.SpeechLanguage.EN_US),
            listOf(
                CabAnnouncerEngine.SpeechLanguage.FI_FI, CabAnnouncerEngine.SpeechLanguage.EN_US,
                CabAnnouncerEngine.SpeechLanguage.FI_FI, CabAnnouncerEngine.SpeechLanguage.JA_JP, CabAnnouncerEngine.SpeechLanguage.EN_US,
            ),
            listOf(CabAnnouncerEngine.SpeechLanguage.ZH_HK, CabAnnouncerEngine.SpeechLanguage.ZH_HK),
        )
        for (kind in CabAnnouncerEngine.SafetyKind.entries) {
            for (ll in langLists) {
                rows.add("safe|${kind.rawValue}|${ll.joinToString(",") { it.bcp47 }}|${fmtCabSegs(CabAnnouncerEngine.safetySegments(kind, ll))}")
            }
        }
        rows.check(914, "1ae5695b4ef0ba482d5ac84c519fcf46faa5df3d064494f10d80ee3102d0ad12")
    }

    @Test
    fun cabAnnouncerScriptsAndSegmentsAreSwifts() {
        val rows = Rows("cabScripts")
        val rng = Rng(22021uL)
        val spoken = cabSpokenMap()
        val queries = object : CabAnnouncerEngine.Queries {
            override fun spoken(name: String, language: Language): String {
                val trimmed = SwiftText.trimmed(name)
                return spoken[trimmed]?.get(language) ?: trimmed
            }

            override fun title(type: TrainType): Names = Names(type.rawValue, type.rawValue, type.rawValue)
            override fun distance(run: ServiceDwellRun, performance: TrainPerformance, milliseconds: Long): Long? = null
            override fun pathDistanceLeft(train: Train): Long? = null
            override fun speedKmh(train: TrainID): Double = 0.0
        }
        val stationPool = listOf(
            "台北", "桃園", "新竹", "唭哩岸", "鰂魚涌", "茘景", "茘枝角", "いづろ通",
            "淀川", "尼崎泳池前", "Rovaniemi", "Kemijärvi", "  新竹  ", "   ", "",
            "東京", "福岡機場", "大阪難波", "新水俁", "臺北", "e\u0301站", "é站",
            "茘\u0301景", "中正紀念堂",
        )
        val servicePool = listOf(null, "", "   ", "縱貫線", "機場捷運直達車", "Kansai Express", "九州新幹線", "Tsuen Wan Line", "IC 273")
        val transferPool = listOf("機場捷運", "板南線", "淡水信義線", "   ", "", "JR Kyoto Line", "御堂筋線", "East Rail Line")
        val optRegions = listOf<Region?>(null) + Region.entries
        val phases = listOf(CabAnnouncerEngine.Phase.DEPARTURE, CabAnnouncerEngine.Phase.APPROACHING)
        val speechAll = CabAnnouncerEngine.SpeechLanguage.entries

        for (i in 0 until 600) {
            val phase = rng.pick(phases)
            val svc = rng.pick(servicePool)
            val dst = if (rng.below(4) == 0) null else rng.pick(stationPool)
            val stn = rng.pick(stationPool)
            val term = rng.below(3) == 0
            val tc = rng.below(4)
            val xfers = List(tc) { rng.pick(transferPool) }
            val realX = rng.below(2) == 0
            val lang = rng.pick(LANGUAGES)
            val reg = rng.pick(optRegions)
            val txt = CabAnnouncerEngine.script(phase, svc, dst, stn, term, xfers, realX, lang, queries)
            val segReg = CabAnnouncerEngine.segments(phase, svc, dst, stn, term, xfers, realX, reg, lang, queries)
            val lc = rng.below(5)
            val lseq = List(lc) { rng.pick(speechAll) }
            val svcByLang = HashMap<CabAnnouncerEngine.SpeechLanguage, String>()
            val xferByLang = HashMap<CabAnnouncerEngine.SpeechLanguage, List<String>>()
            for (sl in speechAll) {
                rng.pick(servicePool)?.let { svcByLang[sl] = it }
                xferByLang[sl] = List(rng.below(3)) { rng.pick(transferPool) }
            }
            val segMap = CabAnnouncerEngine.segments(phase, svcByLang, dst, stn, term, xferByLang, realX, lseq, queries)
            rows.add("$i|$txt|${fmtCabSegs(segReg)}|${fmtCabSegs(segMap)}")
        }
        rows.check(600, "1c104d6abdcabca9231692428c1e0a5e021051b6d1cd0cbbc60d1ac1c4b356b3")
    }

    @Test
    fun cabAnnouncerWorldEvaluationAndPlannerAreSwifts() {
        val rows = Rows("cabEval")
        val catalog = cabCatalog()
        val spoken = cabSpokenMap()
        val titles = cabTrainTitles()
        val scenarios = Golden["cabEval"].list().map { it.obj() }
        for ((si, scenario) in scenarios.withIndex()) {
            val planner = CabAnnouncerEngine.Planner()
            val snaps = scenario.at("snaps").list().map { it.obj() }
            for ((k, sfx) in snaps.withIndex()) {
                val clock = GameClock.fromJson(sfx.at("clock"))
                val stations = sfx.at("stations").list().map(Station::fromJson)
                val lines = sfx.at("lines").list().map(ServiceLineEngine.ServiceLine::fromJson)
                val train = Train.fromJson(sfx.at("train"))
                val transferGroups = sfx.at("transferGroups").list().map(TransferGroup::fromJson)
                val acquisitions = sfx.at("acquisitions").list().map { LineAcquisitionEngine.LineAcquisition.fromJson(it, 1L) }
                val country = sfx.at("country").text()
                val anchor = sfx.members["anchor"]?.anchor()
                val coordsMap = sfx.at("coords").obj().members.mapValues { (_, v) ->
                    val pair = v.list()
                    Coordinate(pair[0].double(), pair[1].double())
                }
                val frame: Frame? = if (anchor == null) {
                    null
                } else {
                    object : Frame {
                        override fun worldPosition(latitude: Double, longitude: Double): WorldPoint = WorldPoint(0.0, 0.0)
                        override fun coordinate(worldX: Double, worldY: Double): Coordinate =
                            coordsMap.getValue("${worldX.toLong()},${worldY.toLong()}")
                    }
                }
                val runDist = (sfx.at("runDist") as? JsonValue.Number)?.value
                val pathLeft = (sfx.at("pathLeft") as? JsonValue.Number)?.value
                val speedKmh = sfx.at("speedKmh").double()
                val queries = object : CabAnnouncerEngine.Queries {
                    override fun spoken(name: String, language: Language): String {
                        val trimmed = SwiftText.trimmed(name)
                        return spoken[trimmed]?.get(language) ?: trimmed
                    }

                    override fun title(type: TrainType): Names = titles.getValue(type.rawValue)
                    override fun distance(run: ServiceDwellRun, performance: TrainPerformance, milliseconds: Long): Long? = runDist
                    override fun pathDistanceLeft(train: Train): Long? = pathLeft
                    override fun speedKmh(train: TrainID): Double = speedKmh
                }
                val world = CabAnnouncerEngine.World(
                    clock = clock,
                    stations = stations,
                    lines = lines,
                    queries = queries,
                    transferGroups = transferGroups,
                    acquisitions = acquisitions,
                    catalog = catalog,
                    geoAnchor = anchor,
                    frame = frame,
                    countries = Countries { country },
                )
                for ((li, l) in LANGUAGES.withIndex()) {
                    val a = CabAnnouncerEngine.evaluate(train, world, CabAnnouncerEngine.FollowView.CAB, l, compact = false)
                    rows.add("eval|$si|$k|$li|${fmtCabAnn(a)}")
                }
                if (k == 0) {
                    val progs = listOf(
                        0.0 to 2000.0, 34.9 to 1965.1, 35.0 to 1965.0, 400.0 to 1600.0, 400.1 to 1599.9,
                        1449.9 to 550.1, 1450.0 to 550.0, 800.0 to 1200.0, 1985.0 to 15.0, 1985.1 to 14.9,
                        20.0 to 180.0, 119.0 to 81.0, 120.0 to 80.0, -5.0 to 500.0,
                    )
                    for ((pi, dp) in progs.withIndex()) {
                        val a = CabAnnouncerEngine.evaluate(
                            train, world, CabAnnouncerEngine.FollowView.WINDOW, Language.TRADITIONAL_CHINESE,
                            drivenProgress = CabAnnouncerEngine.Progress(dp.first, dp.second),
                            compact = false,
                        )
                        rows.add("drv|$si|$pi|${fmtCabAnn(a)}")
                    }
                }
                val p1 = planner.nextAnnouncement(train, world, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, compact = false)
                val p2 = planner.nextAnnouncement(train, world, CabAnnouncerEngine.FollowView.WINDOW, Language.ENGLISH, compact = false)
                rows.add("pln|$si|$k|${fmtCabAnn(p1)}|${fmtCabAnn(p2)}")
            }
        }
        rows.check(266, "aaa56ac175998ec4bfbb203b20382aada97a0767ef535757627d1729989081ec")

        // Decision 2393: verify 10x compact mode rules match iOS 1:1.
        assertFalse(CabAnnouncerEngine.Mode.isCompact(GameSpeed.X1))
        assertTrue(CabAnnouncerEngine.Mode.isCompact(GameSpeed.X10))
        assertFalse(CabAnnouncerEngine.Mode.isCompact(GameSpeed.X60))
        val compactQueries = object : CabAnnouncerEngine.Queries {
            override fun spoken(name: String, language: Language): String =
                cabSpokenMap()[SwiftText.trimmed(name)]?.get(language) ?: SwiftText.trimmed(name)
            override fun title(type: TrainType): Names = titles.getValue(type.rawValue)
            override fun distance(run: ServiceDwellRun, performance: TrainPerformance, milliseconds: Long): Long? = null
            override fun pathDistanceLeft(train: Train): Long? = null
            override fun speedKmh(train: TrainID): Double = 0.0
        }
        assertEquals("下一站，台北。", CabAnnouncerEngine.compactScript("台北", false, Language.TRADITIONAL_CHINESE, compactQueries))
        assertEquals("下一站是終點站，新竹。", CabAnnouncerEngine.compactScript("新竹", true, Language.TRADITIONAL_CHINESE, compactQueries))
        assertEquals("Next stop, Taipei.", CabAnnouncerEngine.compactScript("Taipei", false, Language.ENGLISH, compactQueries))
        assertEquals("次は、終点、台北です。", CabAnnouncerEngine.compactScript("台北", true, Language.JAPANESE, compactQueries))
        for (sl in CabAnnouncerEngine.SpeechLanguage.entries) {
            for (term in listOf(false, true)) {
                val segs = CabAnnouncerEngine.compactSegments("台北", term, sl, compactQueries)
                assertTrue("compact segments non-empty for $sl", segs.isNotEmpty() && segs.size <= 5)
                assertFalse("no language switch pause in compact $sl", segs.any { it == CabAnnouncerEngine.Segment.Pause(CabAnnouncerEngine.LANGUAGE_SWITCH_MS) })
            }
        }

        // Edge suppressions & Planner reset / train-switch / >32 bounded history
        val sfx = scenarios.first().at("snaps").list().map { it.obj() }
            .first { Train.fromJson(it.at("train")).timetable.size >= 2 }
        val baseTrain = Train.fromJson(sfx.at("train")).copy(execution = ServiceDwellExecution.TravellingToStop(1, 0L))
        val baseStations = sfx.at("stations").list().map(Station::fromJson)
        val baseLines = sfx.at("lines").list().map(ServiceLineEngine.ServiceLine::fromJson)
        val dummyQueries = object : CabAnnouncerEngine.Queries {
            override fun spoken(name: String, language: Language): String = SwiftText.trimmed(name)
            override fun title(type: TrainType): Names = titles.getValue(type.rawValue)
            override fun distance(run: ServiceDwellRun, performance: TrainPerformance, milliseconds: Long): Long? = null
            override fun pathDistanceLeft(train: Train): Long? = null
            override fun speedKmh(train: TrainID): Double = 0.0
        }
        val baseWorld = CabAnnouncerEngine.World(GameClock(GameTime(100), GameSpeed.X10), baseStations, baseLines, dummyQueries)
        val progress = CabAnnouncerEngine.Progress(100.0, 2000.0)
        assertNull(CabAnnouncerEngine.evaluate(baseTrain, baseWorld, CabAnnouncerEngine.FollowView.SIDE, Language.ENGLISH, drivenProgress = progress))
        assertNull(CabAnnouncerEngine.evaluate(baseTrain, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, enabled = false, drivenProgress = progress))
        assertNull(CabAnnouncerEngine.evaluate(baseTrain.copy(isDeadheading = true), baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress))
        assertNull(CabAnnouncerEngine.evaluate(baseTrain, baseWorld.copy(clock = GameClock(GameTime(100), GameSpeed.X60)), CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress))
        val targetId = baseTrain.timetable[(baseTrain.execution as ServiceDwellExecution.TravellingToStop).stop].station
        val signalWorld = baseWorld.copy(stations = baseStations.map { if (it.id == targetId) it.copy(isSignal = true) else it })
        assertNull(CabAnnouncerEngine.evaluate(baseTrain, signalWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress))
        val depotWorld = baseWorld.copy(stations = baseStations.map { if (it.id == targetId) it.copy(isDepot = true) else it })
        assertNull(CabAnnouncerEngine.evaluate(baseTrain, depotWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress))

        val planner = CabAnnouncerEngine.Planner()
        val first = checkNotNull(planner.nextAnnouncement(baseTrain, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress))
        assertEquals(1, first.speechLanguages.size)
        assertTrue(first.transferLines.isEmpty())
        assertEquals(CabAnnouncerEngine.Phase.DEPARTURE, first.key.phase)
        // Ultra-short leg (< 350 m) and final 30% of leg stay silent at 10x
        assertNull(CabAnnouncerEngine.evaluate(baseTrain, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = CabAnnouncerEngine.Progress(40.0, 200.0)))
        assertNull(CabAnnouncerEngine.evaluate(baseTrain, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = CabAnnouncerEngine.Progress(750.0, 250.0)))
        assertNull(planner.nextAnnouncement(baseTrain, baseWorld, CabAnnouncerEngine.FollowView.WINDOW, Language.ENGLISH, drivenProgress = progress))
        planner.reset()
        assertEquals(first.key, planner.nextAnnouncement(baseTrain, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress)?.key)
        // A later run of the train has the same stop and cycle numbers, and speaks again (decision 2412).
        val nextRun = baseTrain.copy(
            timetable = baseTrain.timetable.map {
                it.copy(arrival = GameTime(it.arrival.seconds + 3_600), departure = GameTime(it.departure.seconds + 3_600))
            },
        )
        assertEquals(first.key, planner.nextAnnouncement(nextRun, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress)?.key)
        assertNull(planner.nextAnnouncement(nextRun, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress))
        // Switching train clears history; >32 distinct cycles prune old keys
        for (cycle in 1L..34L) {
            val cycled = baseTrain.copy(execution = ServiceDwellExecution.TravellingToStop(1, cycle))
            checkNotNull(planner.nextAnnouncement(cycled, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress))
        }
        // Cycle 1 was evicted once announced size exceeded 32
        val cycle1 = baseTrain.copy(execution = ServiceDwellExecution.TravellingToStop(1, 1L))
        assertEquals(1L, planner.nextAnnouncement(cycle1, baseWorld, CabAnnouncerEngine.FollowView.CAB, Language.ENGLISH, drivenProgress = progress)?.key?.cycle)
    }

    // endregion

    // region Bus route editor

    private fun fmtBusService(service: BusRouteEditorEngine.Service): String = when (service) {
        is BusRouteEditorEngine.Service.Every -> "E:${service.minutes}"
        is BusRouteEditorEngine.Service.Runs -> "R:${service.minutes.joinToString(",")}"
        is BusRouteEditorEngine.Service.Schedule -> "S:${service.peak},${service.offPeak},${service.low?.toString() ?: "-"}"
    }

    private fun parseBusService(text: String): BusRouteEditorEngine.Service = when {
        text.startsWith("E:") -> BusRouteEditorEngine.Service.Every(text.removePrefix("E:").toLong())
        text.startsWith("R:") -> {
            val body = text.removePrefix("R:")
            BusRouteEditorEngine.Service.Runs(if (body.isEmpty()) emptyList() else body.split(",").map { it.toLong() })
        }
        text.startsWith("S:") -> {
            val parts = text.removePrefix("S:").split(",")
            BusRouteEditorEngine.Service.Schedule(parts[0].toLong(), parts[1].toLong(), parts[2].takeIf { it != "-" }?.toLong())
        }
        else -> error("Unknown service: $text")
    }

    private fun parseVehicle(raw: String): BusVehicleKind = BusVehicleKind.entries.first { it.raw == raw }

    private fun fmtCell(c: LandBlockPosition): String = "${c.row},${c.column}"

    private fun fmtPlanPt(p: CatalogPlanPoint): String = "${p.x},${p.y}"

    @Test
    fun busRouteStaticTextPresetsAndRoadPathAreSwifts() {
        val rows = Rows("busStatic")
        rows.add(
            listOf(
                BusRouteEditorEngine.Draft.DEFAULT_HEADWAY,
                BusRouteEditorEngine.Draft.DEFAULT_BUSES,
                BusRouteEditorEngine.Draft.HEADWAY_CHOICES.joinToString(","),
                BusRouteEditorEngine.LONGEST_HEADWAY,
                BusRouteEditorEngine.MAXIMUM_STOPS,
                BusRouteEditorEngine.MAXIMUM_BUSES,
                BusRouteEditorEngine.STOP_REACH,
                hex(BusRouteEditorEngine.SNAP_REACH),
                BusRouteEditorEngine.RoadPath.SEARCH_LIMIT,
            ).joinToString("|"),
        )
        val peaks = listOf(-5L, 0L, 1L, 5L, 10L, 15L, 20L, 21L, 30L, 60L, 100L, 720L, 999L)
        for (preset in BusRouteEditorEngine.SchedulePreset.entries) {
            for (pk in peaks) {
                val s = preset.service(pk)
                rows.add("pre|${preset.rawValue}|$pk|${fmtBusService(s)}|${BusRouteEditorEngine.SchedulePreset.of(s).rawValue}|${s.averageMinutes}")
            }
        }
        val runLists = listOf(emptyList(), listOf(360L), listOf(360L, 420L), listOf(360L, 395L, 421L), listOf(0L, 300L, 600L, 900L, 1439L))
        for (rl in runLists) {
            val s = BusRouteEditorEngine.Service.Runs(rl)
            rows.add("runs|${rl.joinToString(",")}|${BusRouteEditorEngine.SchedulePreset.of(s).rawValue}|${s.averageMinutes}")
        }
        val metresList = listOf(0L, 1L, 50L, 249L, 250L, 500L, 999L, 1000L, 1049L, 1050L, 1344L, 1849L, 1850L, 12345L, 100_000L)
        for (v in BusVehicleKind.entries) {
            for (m in metresList) {
                rows.add("ride|${v.raw}|$m|${BusRouteEditorEngine.rideMinutes(m, v)}")
            }
        }
        for ((li, l) in LANGUAGES.withIndex()) {
            val w = words(l)
            for (m in metresList) rows.add("dist|$li|$m|${BusRouteEditorEngine.Text.distance(m, w)}")
            for (n in listOf(0, 1, 2, 10)) rows.add("cnt|$n|${BusRouteEditorEngine.Text.stops(n)}|${BusRouteEditorEngine.Text.buses(n)}")
            for (id in listOf(1L, 3L, 42L)) {
                for (city in listOf(false, true)) {
                    rows.add("nm|$li|$id|${bit(city)}|${BusRouteEditorEngine.Text.name(BusRouteEditorEngine.RouteID(id), city, w)}")
                }
            }
            for (v in BusVehicleKind.entries) {
                rows.add("veh|$li|${v.raw}|${BusRouteEditorEngine.Text.vehicleName(v, w)}|${BusRouteEditorEngine.Text.vehicleSpec(v, w)}")
            }
            for (pr in BusRouteEditorEngine.SchedulePreset.entries) {
                rows.add("prn|$li|${pr.rawValue}|${BusRouteEditorEngine.Text.schedulePresetName(pr, w)}")
            }
        }
        for ((r, c) in listOf(0L to 0L, 8L to 5L, 15L to 63L, 100L to 250L)) {
            val cp = LandBlockPosition(r, c)
            val mid = BusRouteEditorEngine.middle(cp)
            val back = BusRouteEditorEngine.cell(mid)
            rows.add("cell|$r|$c|${fmtPlanPt(mid)}|${fmtCell(back)}")
        }

        val rng = Rng(22022uL)
        for (round in 0 until 120) {
            val w = 6 + rng.below(10)
            val h = 6 + rng.below(10)
            val roads = HashSet<LandBlockPosition>()
            for (r in 0 until h) {
                for (c in 0 until w) {
                    if (rng.below(10) < 6) roads.add(LandBlockPosition(r.toLong(), c.toLong()))
                }
            }
            val a = LandBlockPosition(rng.below(h).toLong(), rng.below(w).toLong())
            val z = LandBlockPosition(rng.below(h).toLong(), rng.below(w).toLong())
            val path = BusRouteEditorEngine.RoadPath.cells(a, z, roads)
            val stopCount = 1 + rng.below(4)
            val stops = List(stopCount) { LandBlockPosition(rng.below(h).toLong(), rng.below(w).toLong()) }
            val stationPt = if (rng.below(2) == 0) {
                null
            } else {
                BusRouteEditorEngine.middle(LandBlockPosition(rng.below(h).toLong(), rng.below(w).toLong()))
            }
            val pts = BusRouteEditorEngine.RoadPath.points(stops, stationPt, roads)
            val joins = BusRouteEditorEngine.RoadPath.joins(stops, stationPt, roads)
            rows.add("path|$round|${path?.joinToString(";", transform = ::fmtCell) ?: "nil"}|${pts.joinToString(";", transform = ::fmtPlanPt)}|${bit(joins)}")
        }
        rows.check(343, "1b762e5901da5ef7b8c0d149b747de2180baa2af6ebd5fde6483687d5c90b17b")
    }

    @Test
    fun busRoutePreviewsCardsAndSessionAreSwifts() {
        val rows = Rows("busSession")
        val fx = Golden["busFixtures"].obj()
        val moneyMap = fx.at("money").obj().members.mapValues { it.value.text() }
        val errorMap = fx.at("errors").obj().members.mapValues { it.value.names() }
        val deltas = Golden["busSessionDeltas"].obj()

        fun texts(language: Language): BusRouteEditorEngine.Texts = object : BusRouteEditorEngine.Texts {
            override val words: Words = words(language)
            override fun money(amount: Money): String = moneyMap.getValue(amount.amount.toString())
            override fun problem(error: GameError): String = when (error) {
                is GameError.BusStopsNotConnected -> errorMap.getValue("notConn:${error.leg}")[language]
                is GameError.InsufficientFunds -> errorMap["insuf:${error.required.amount}:${error.available.amount}"]?.get(language) ?: error.toString()
                else -> errorMap.getValue("invalid")[language]
            }
        }

        val cellLen = LandBlocksEngine.CELL_LENGTH
        val bounds = CatalogWorldBounds(64L * cellLen, 16L * cellLen)
        val stA = Station(StationID(1L), "台北", BusRouteEditorEngine.middle(LandBlockPosition(8L, 5L)))
        val stB = Station(StationID(2L), "山腰", BusRouteEditorEngine.middle(LandBlockPosition(12L, 50L)))
        val stC = Station(StationID(3L), "板橋", BusRouteEditorEngine.middle(LandBlockPosition(8L, 6L)))
        val baseStations = listOf(stA, stB, stC)
        val baseRoads = RoadGrid(
            cells = ((5L..30L).map { LandBlockPosition(8L, it) } + (40L..42L).map { LandBlockPosition(2L, it) }).toSet(),
        )
        val mainPaint = BusRouteEditorEngine.LinePaint(ServiceLineEngine.LineID(1L), checkNotNull(ServiceLineEngine.LineColor.of(0xCC_0000L)))

        // 1. Previews (including pricingCopy() balance delta & insufficientFunds!)
        for (pc in fx.at("previews").list().map { it.obj() }) {
            val tagParts = pc.at("tag").text().split(":", limit = 2)
            val balIdx = tagParts[0]
            val tag = tagParts[1]
            val balance = Money(pc.at("balance").long())
            val stationId = (pc.at("station") as? JsonValue.Number)?.value?.let(::StationID)
            val city = (pc.at("city") as JsonValue.Bool).value
            val stops = pc.at("stops").list().map { pair -> pair.list().let { LandBlockPosition(it[0].long(), it[1].long()) } }
            val service = parseBusService(pc.at("service").text())
            val buses = pc.at("buses").int()
            val vehicle = parseVehicle(pc.at("vehicle").text())
            val brokenLeg = (pc.at("brokenLeg") as? JsonValue.Number)?.value?.toInt()
            val outcome = pc.at("outcome").obj()
            val copyBefore = Money(outcome.at("copyBefore").long())
            val ok = (outcome.at("ok") as JsonValue.Bool).value
            val draft = BusRouteEditorEngine.Draft(
                station = stationId, city = city, stops = stops, service = service, buses = buses, vehicle = vehicle,
            )

            class PreviewWorld(
                override val balance: Money,
                override val busRoutes: List<BusRouteEditorEngine.Route> = emptyList(),
            ) : BusRouteEditorEngine.World {
                override val bounds: CatalogWorldBounds = bounds
                override val roads: RoadGrid = baseRoads
                override val stations: List<Station> = baseStations
                override val isManagement: Boolean = true
                override val landBlocks: Set<LandBlock>? = null
                override fun canAfford(price: Money): Boolean = balance >= price
                override fun pricingCopy(): BusRouteEditorEngine.World = PreviewWorld(copyBefore, busRoutes)
                override fun createBusRoute(
                    station: StationID?, stops: List<LandBlockPosition>, legMetres: List<Long>?,
                    service: BusRouteEditorEngine.Service, buses: Int, vehicle: BusVehicleKind,
                ): GameErrorOutcome<BusRouteEditorEngine.Created> {
                    if (!ok) {
                        val kind = outcome.at("errKind").text()
                        return if (kind == "notConnected") {
                            GameErrorOutcome.Refused(GameError.BusStopsNotConnected(outcome.at("errLeg").long()))
                        } else {
                            GameErrorOutcome.Refused(GameError.InvalidBusRoute)
                        }
                    }
                    val ro = outcome.at("route").obj()
                    val rid = BusRouteEditorEngine.RouteID(ro.at("id").long())
                    val route = BusRouteEditorEngine.Route(
                        id = rid,
                        station = (ro.at("station") as? JsonValue.Number)?.value?.let(::StationID),
                        stops = ro.at("stops").list().map { pair -> pair.list().let { LandBlockPosition(it[0].long(), it[1].long()) } },
                        legMetres = ro.at("legMetres").list().map { it.long() },
                        service = service,
                        buses = ro.at("buses").int(),
                        vehicle = parseVehicle(ro.at("vehicle").text()),
                        headway = (ro.at("headway") as? JsonValue.Number)?.value,
                        dailyDepartures = ro.at("dailyDepartures").long(),
                        dailyCost = Money(ro.at("dailyCost").long()),
                        feederTrips = ro.at("feederTrips").long(),
                        feederMinutes = ro.at("feederMinutes").long(),
                        localTrips = ro.at("localTrips").long(),
                        localMinutes = ro.at("localMinutes").long(),
                        transfer = (ro.at("transfer") as? JsonValue.Number)?.value?.let(::StationID),
                    )
                    return GameErrorOutcome.Done(BusRouteEditorEngine.Created(PreviewWorld(Money(outcome.at("copyAfter").long()), listOf(route)), rid))
                }

                override fun setBusRouteStops(id: BusRouteEditorEngine.RouteID, stops: List<LandBlockPosition>, legMetres: List<Long>?) =
                    GameErrorOutcome.Refused(GameError.InvalidBusRoute)

                override fun setBusRuns(id: BusRouteEditorEngine.RouteID, service: BusRouteEditorEngine.Service) =
                    GameErrorOutcome.Refused(GameError.InvalidBusRoute)

                override fun setBusVehicle(id: BusRouteEditorEngine.RouteID, vehicle: BusVehicleKind) =
                    GameErrorOutcome.Refused(GameError.InvalidBusRoute)

                override fun setBusCount(id: BusRouteEditorEngine.RouteID, buses: Int) =
                    GameErrorOutcome.Refused(GameError.InvalidBusRoute)

                override fun firstLine(station: StationID): BusRouteEditorEngine.LinePaint? =
                    if (station == stA.id || station == stC.id) mainPaint else null
            }

            val world = PreviewWorld(balance)
            for ((li, l) in LANGUAGES.withIndex()) {
                val p = BusRouteEditorEngine.Preview.make(draft, world, texts(l), brokenLeg)
                val formatted = if (p == null) {
                    "nil"
                } else {
                    val ls = LANGUAGES.joinToString("||") { ll -> p.lines(draft, texts(ll)).joinToString(";;") }
                    listOf(
                        p.price.amount, p.metres, p.headway?.toString() ?: "-", p.departures,
                        p.dailyCost.amount, p.riders, p.minutes, p.localTrips, p.localMinutes,
                        orDash(p.transfer), orDash(p.problem), p.brokenLeg.joinToString(";", transform = ::fmtPlanPt),
                        bit(p.isUnchanged), bit(p.canOpen), ls,
                    ).joinToString("|")
                }
                rows.add("prev|$balIdx|$tag|$li|$formatted")
            }
        }

        // 2. Cards
        val cardRoutes = fx.at("cards").list().map { it.obj() }.map { ro ->
            val lastDay = (ro.at("lastDay") as? JsonValue.Object)?.let { d ->
                BusRouteEditorEngine.Day(
                    riders = d.at("riders").long(),
                    fares = Money(d.at("fares").long()),
                    cost = Money(d.at("cost").long()),
                    subsidy = Money(d.at("subsidy").long()),
                    satisfaction = (d.at("satisfaction") as? JsonValue.Number)?.value,
                )
            }
            BusRouteEditorEngine.Route(
                id = BusRouteEditorEngine.RouteID(ro.at("id").long()),
                station = (ro.at("station") as? JsonValue.Number)?.value?.let(::StationID),
                stops = ro.at("stops").list().map { pair -> pair.list().let { LandBlockPosition(it[0].long(), it[1].long()) } },
                legMetres = ro.at("legMetres").list().map { it.long() },
                service = parseBusService(ro.at("service").text()),
                buses = ro.at("buses").int(),
                vehicle = parseVehicle(ro.at("vehicle").text()),
                headway = (ro.at("headway") as? JsonValue.Number)?.value,
                transfer = (ro.at("transfer") as? JsonValue.Number)?.value?.let(::StationID),
                lastDay = lastDay,
            )
        }
        val cardWorld = object : BusRouteEditorEngine.World {
            override val bounds: CatalogWorldBounds = bounds
            override val roads: RoadGrid = baseRoads
            override val stations: List<Station> = baseStations
            override val busRoutes: List<BusRouteEditorEngine.Route> = cardRoutes
            override val balance: Money = Money(200_000_000L)
            override val isManagement: Boolean = true
            override val landBlocks: Set<LandBlock>? = null
            override fun canAfford(price: Money): Boolean = true
            override fun pricingCopy(): BusRouteEditorEngine.World = this
            override fun createBusRoute(
                station: StationID?, stops: List<LandBlockPosition>, legMetres: List<Long>?,
                service: BusRouteEditorEngine.Service, buses: Int, vehicle: BusVehicleKind,
            ) = GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun setBusRouteStops(id: BusRouteEditorEngine.RouteID, stops: List<LandBlockPosition>, legMetres: List<Long>?) =
                GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun setBusRuns(id: BusRouteEditorEngine.RouteID, service: BusRouteEditorEngine.Service) =
                GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun setBusVehicle(id: BusRouteEditorEngine.RouteID, vehicle: BusVehicleKind) =
                GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun setBusCount(id: BusRouteEditorEngine.RouteID, buses: Int) =
                GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun firstLine(station: StationID): BusRouteEditorEngine.LinePaint? = null
        }
        fun fmtCard(c: BusRouteEditorEngine.Card): String = listOf(
            c.id.rawValue, c.title, c.wayText, c.serviceText, c.dayText,
            c.net?.amount?.toString() ?: "-", c.headway, c.buses,
            c.vehicle.raw, c.vehicleText, c.schedulePreset.rawValue, c.satisfaction?.toString() ?: "-",
        ).joinToString("|")
        for ((li, l) in LANGUAGES.withIndex()) {
            for (c in BusRouteEditorEngine.cards(cardWorld, stA.id, texts(l))) rows.add("cardF|$li|${fmtCard(c)}")
            for (c in BusRouteEditorEngine.cards(cardWorld, null, texts(l))) rows.add("cardC|$li|${fmtCard(c)}")
        }

        // 3. Full Session flow in all 3 languages
        val stepDeltas = listOf(
            deltas.at("d1").long(), deltas.at("d2").long(), deltas.at("d3").long(), deltas.at("d4").long(), deltas.at("d5").long(),
        )
        for ((li, l) in LANGUAGES.withIndex()) {
            var nextId = 1L
            var currentBalance = Money(200_000_000L)
            var routes = emptyList<BusRouteEditorEngine.Route>()
            var lastMessage: BusRouteEditorEngine.Message? = null
            var deltaIdx = 0

            fun makeWorld(bal: Money, rts: List<BusRouteEditorEngine.Route>): BusRouteEditorEngine.World = object : BusRouteEditorEngine.World {
                override val bounds: CatalogWorldBounds = bounds
                override val roads: RoadGrid = baseRoads
                override val stations: List<Station> = baseStations
                override val busRoutes: List<BusRouteEditorEngine.Route> = rts
                override val balance: Money = bal
                override val isManagement: Boolean = true
                override val landBlocks: Set<LandBlock>? = null
                override fun canAfford(price: Money): Boolean = bal >= price
                override fun pricingCopy(): BusRouteEditorEngine.World = makeWorld(Money(9_999_999_999L), rts)
                override fun createBusRoute(
                    station: StationID?, stops: List<LandBlockPosition>, legMetres: List<Long>?,
                    service: BusRouteEditorEngine.Service, buses: Int, vehicle: BusVehicleKind,
                ): GameErrorOutcome<BusRouteEditorEngine.Created> {
                    val rid = BusRouteEditorEngine.RouteID(nextId)
                    val r = BusRouteEditorEngine.Route(rid, station, stops, listOf(1_344L), service, buses, vehicle, headway = service.averageMinutes)
                    val cost = Money(stops.size.toLong() * 3_000_000L + buses.toLong() * vehicle.priceCents)
                    return GameErrorOutcome.Done(BusRouteEditorEngine.Created(makeWorld(bal - cost, rts + r), rid))
                }

                override fun setBusRouteStops(id: BusRouteEditorEngine.RouteID, stops: List<LandBlockPosition>, legMetres: List<Long>?) =
                    GameErrorOutcome.Done(makeWorld(bal - Money(1_000L), rts.map { if (it.id == id) it.copy(stops = stops) else it }))

                override fun setBusRuns(id: BusRouteEditorEngine.RouteID, service: BusRouteEditorEngine.Service) =
                    GameErrorOutcome.Done(makeWorld(bal, rts.map { if (it.id == id) it.copy(service = service) else it }))

                override fun setBusVehicle(id: BusRouteEditorEngine.RouteID, vehicle: BusVehicleKind) =
                    GameErrorOutcome.Done(makeWorld(bal, rts.map { if (it.id == id) it.copy(vehicle = vehicle) else it }))

                override fun setBusCount(id: BusRouteEditorEngine.RouteID, buses: Int) =
                    GameErrorOutcome.Done(makeWorld(bal, rts.map { if (it.id == id) it.copy(buses = buses) else it }))

                override fun firstLine(station: StationID): BusRouteEditorEngine.LinePaint? =
                    if (station == stA.id || station == stC.id) mainPaint else null
            }

            val host = object : BusRouteEditorEngine.Host {
                override val texts: BusRouteEditorEngine.Texts = texts(l)
                override val world: BusRouteEditorEngine.World get() = makeWorld(currentBalance, routes)
                override val isBusTool: Boolean = true
                override val mode: BusRouteEditorEngine.ToolMode = BusRouteEditorEngine.ToolMode.ROUTES
                override val offersBusTool: Boolean = true
                override val roads: BusRouteEditorEngine.Roads? = null
                override val realStops: BusRouteEditorEngine.RealStops? = null
                override fun show(message: BusRouteEditorEngine.Message?) {
                    lastMessage = message
                }

                override fun selectBusTool() {}
                override fun selectRoutesMode() {}
                override fun tapRoad(point: CatalogPlanPoint) {}
                override fun tapFerry(point: CatalogPlanPoint) {}
                override fun clearFerryDraft() {}
                override fun readLand(reach: Long, point: CatalogPlanPoint) {}
                override fun readAhead(station: CatalogPlanPoint, serial: Int) {}
                override fun perform(
                    edit: BusRouteEditorEngine.Edit,
                    message: (before: BusRouteEditorEngine.World, after: BusRouteEditorEngine.World) -> String,
                ): Boolean {
                    val before = world
                    when (edit) {
                        is BusRouteEditorEngine.Edit.Create -> {
                            val rid = BusRouteEditorEngine.RouteID(nextId++)
                            routes = routes + BusRouteEditorEngine.Route(rid, edit.station, edit.stops, listOf(1_344L), edit.service, edit.buses, edit.vehicle)
                            currentBalance -= Money(stepDeltas[deltaIdx++])
                        }
                        is BusRouteEditorEngine.Edit.Revise -> {
                            routes = routes.map {
                                if (it.id == edit.route) it.copy(stops = edit.stops, service = edit.service, buses = edit.buses, vehicle = edit.vehicle) else it
                            }
                            currentBalance -= Money(stepDeltas[deltaIdx++])
                        }
                        is BusRouteEditorEngine.Edit.SetCount -> {
                            routes = routes.map { if (it.id == edit.route) it.copy(buses = edit.buses) else it }
                            currentBalance -= Money(stepDeltas[deltaIdx++])
                        }
                        is BusRouteEditorEngine.Edit.SetRuns -> {
                            routes = routes.map { if (it.id == edit.route) it.copy(service = edit.service) else it }
                        }
                        is BusRouteEditorEngine.Edit.SetVehicle -> {
                            routes = routes.map { if (it.id == edit.route) it.copy(vehicle = edit.vehicle) else it }
                            currentBalance -= Money(stepDeltas[deltaIdx++])
                        }
                        is BusRouteEditorEngine.Edit.Remove -> {
                            routes = routes.filterNot { it.id == edit.route }
                        }
                    }
                    lastMessage = BusRouteEditorEngine.Message(isFailure = false, text = message(before, world))
                    return true
                }
            }
            val session = BusRouteEditorEngine.Session(host)
            fun snap(step: String) {
                val ov = session.overlay()
                val ovRoutes = ov?.routes?.joinToString("/") { r ->
                    "${r.id.rawValue}:${r.line?.id?.rawValue ?: -1}:${bit(r.runs)}:${r.stops.joinToString(";", transform = ::fmtPlanPt)}:" +
                        r.labels.joinToString(",") { "${it.number}=${orDash(it.name)}" }
                } ?: "nil"
                val ovDraft = ov?.draft?.let { d ->
                    "${d.stops.joinToString(";", transform = ::fmtPlanPt)}:${d.station?.let(::fmtPlanPt) ?: "-"}:${bit(d.isBuildable)}:" +
                        d.labels.joinToString(",") { "${it.number}=${orDash(it.name)}" }
                } ?: "nil"
                rows.add(
                    listOf(
                        "ses", li, step, bit(session.allowsBusTool), bit(session.allowsFerryMode),
                        session.draft.station?.rawValue ?: -1L, bit(session.draft.city),
                        session.draft.stops.joinToString(";", transform = ::fmtCell),
                        fmtBusService(session.draft.service), session.draft.buses, session.draft.vehicle.raw,
                        orDash(lastMessage?.text), bit(lastMessage?.isFailure == true), ovRoutes, ovDraft,
                    ).joinToString("|"),
                )
            }
            val reach = cellLen
            snap("init")
            session.tap(BusRouteEditorEngine.middle(LandBlockPosition(9L, 20L)), reach); snap("tapEmpty")
            session.tap(stB.location, reach); snap("tapNoRoadStation")
            session.tap(stA.location, reach); snap("tapStationA")
            session.tap(BusRouteEditorEngine.middle(LandBlockPosition(9L, 26L)), reach); snap("tapOffRoad")
            session.tap(BusRouteEditorEngine.middle(LandBlockPosition(8L, 26L)), reach); snap("tapStop1")
            session.setDraftHeadway(15L); snap("setHeadway15")
            session.setDraftSchedulePreset(BusRouteEditorEngine.SchedulePreset.DAYTIME_ONLY); snap("setPresetDay")
            session.setDraftBuses(0); snap("setBuses0")
            session.setDraftBuses(120); snap("setBuses120")
            session.setDraftBuses(3); snap("setBuses3")
            session.setDraftVehicle(BusVehicleKind.ELECTRIC); snap("setVehElec")
            val ok1 = session.confirm(); snap("confirm1:${bit(ok1)}")
            val rId = routes.first().id
            session.edit(rId); snap("edit1")
            session.tap(BusRouteEditorEngine.middle(LandBlockPosition(8L, 20L)), reach); snap("editAddStop")
            val ok2 = session.confirm(); snap("confirmEdit:${bit(ok2)}")
            session.setBusCount(rId, 4); snap("cardBuses4")
            session.setBusHeadway(rId, 20L); snap("cardHeadway20")
            session.setBusSchedulePreset(rId, BusRouteEditorEngine.SchedulePreset.PEAK_OFF_PEAK_NIGHT); snap("cardPresetNight")
            session.setBusVehicle(rId, BusVehicleKind.COACH); snap("cardVehCoach")
            session.tap(BusRouteEditorEngine.middle(LandBlockPosition(8L, 12L)), reach); snap("cityTap1")
            session.tap(BusRouteEditorEngine.middle(LandBlockPosition(8L, 24L)), reach); snap("cityTap2")
            val ok3 = session.confirm(); snap("confirmCity:${bit(ok3)}")
            val cityId = routes.last().id
            session.remove(cityId); snap("removeCity")
            session.start(stC.id); snap("startFromC")
            session.removeLast(); snap("removeStationC")
        }
        rows.check(159, "b15020b9dc91666e0e365aceff5d0916e21f0ad6967c541b81665b25eeb3c989")
    }

    @Test
    fun busRouteSessionBaseMapRoadsReadAheadModesAndStopCap() {
        val cellLen = LandBlocksEngine.CELL_LENGTH
        val bounds = CatalogWorldBounds(128L * cellLen, 16L * cellLen)
        val stA = Station(StationID(1L), "A", BusRouteEditorEngine.middle(LandBlockPosition(8L, 5L)))
        val roadCells = (1L..80L).map { LandBlockPosition(8L, it) }.toSet()
        val roadGrid = RoadGrid(cells = roadCells, built = setOf(LandBlockPosition(8L, 70L)))
        var roadCalls = 0
        var ferryCalls = 0
        var readLandCalls = 0
        var readAheadSerial = 0
        var roadNameLookups = 0
        var mode = BusRouteEditorEngine.ToolMode.FERRIES
        var isTool = true
        var lastMessage: BusRouteEditorEngine.Message? = null
        val snappedStop = CatalogPlanPoint(10L * cellLen + 100L, 8L * cellLen + 200L)

        val baseMapRoads = object : BusRouteEditorEngine.Roads {
            override val ownVersion: Int = 1
            override fun useOwnRoads(cells: Set<LandBlockPosition>) {}
            override fun place(
                point: CatalogPlanPoint, within: Double, accepting: (CatalogPlanPoint) -> Boolean,
                leadingTo: BusRouteEditorEngine.End?, from: BusRouteEditorEngine.End?,
            ): CatalogPlanPoint? = snappedStop.takeIf(accepting)

            override fun way(stops: List<CatalogPlanPoint>, station: CatalogPlanPoint?): BusRouteEditorEngine.Way {
                val all = stops + listOfNotNull(station)
                return BusRouteEditorEngine.Way(all, List(maxOf(0, all.size - 1)) { 640L }, all)
            }

            override fun wayOfSaved(stops: List<LandBlockPosition>, station: CatalogPlanPoint?): BusRouteEditorEngine.Way {
                val all = stops.map(BusRouteEditorEngine::middle) + listOfNotNull(station)
                return BusRouteEditorEngine.Way(all, List(maxOf(0, all.size - 1)) { 640L }, all)
            }

            override fun roadName(point: CatalogPlanPoint, language: Language): String? {
                roadNameLookups += 1
                return if (point == snappedStop) null else "Zhongxiao Rd"
            }
        }
        val realRound = BusRouteEditorEngine.RealStopsRound { pt ->
            if (pt == snappedStop) BusRouteEditorEngine.RealStop("Real Stop 1", snappedStop) else null
        }
        val world = object : BusRouteEditorEngine.World {
            override val bounds: CatalogWorldBounds = bounds
            override val roads: RoadGrid = roadGrid
            override val stations: List<Station> = listOf(stA)
            override val busRoutes: List<BusRouteEditorEngine.Route> = emptyList()
            override val balance: Money = Money(100_000_000L)
            override val isManagement: Boolean = false
            override val landBlocks: Set<LandBlock> = emptySet()
            override fun canAfford(price: Money): Boolean = true
            override fun pricingCopy(): BusRouteEditorEngine.World = this
            override fun createBusRoute(
                station: StationID?, stops: List<LandBlockPosition>, legMetres: List<Long>?,
                service: BusRouteEditorEngine.Service, buses: Int, vehicle: BusVehicleKind,
            ) = GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun setBusRouteStops(id: BusRouteEditorEngine.RouteID, stops: List<LandBlockPosition>, legMetres: List<Long>?) =
                GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun setBusRuns(id: BusRouteEditorEngine.RouteID, service: BusRouteEditorEngine.Service) =
                GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun setBusVehicle(id: BusRouteEditorEngine.RouteID, vehicle: BusVehicleKind) =
                GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun setBusCount(id: BusRouteEditorEngine.RouteID, buses: Int) =
                GameErrorOutcome.Refused(GameError.InvalidBusRoute)

            override fun firstLine(station: StationID): BusRouteEditorEngine.LinePaint? = null
        }
        val host = object : BusRouteEditorEngine.Host {
            override val texts: BusRouteEditorEngine.Texts = object : BusRouteEditorEngine.Texts {
                override val words: Words = words(Language.ENGLISH)
                override fun money(amount: Money): String = "$${amount.amount}"
                override fun problem(error: GameError): String = error.toString()
            }
            override val world: BusRouteEditorEngine.World = world
            override val isBusTool: Boolean get() = isTool
            override val mode: BusRouteEditorEngine.ToolMode get() = mode
            override val offersBusTool: Boolean = true
            override val roads: BusRouteEditorEngine.Roads = baseMapRoads
            override val realStops: BusRouteEditorEngine.RealStops = BusRouteEditorEngine.RealStops { realRound }
            override fun show(message: BusRouteEditorEngine.Message?) {
                lastMessage = message
            }

            override fun selectBusTool() {
                isTool = true
            }

            override fun selectRoutesMode() {
                mode = BusRouteEditorEngine.ToolMode.ROUTES
            }

            override fun tapRoad(point: CatalogPlanPoint) {
                roadCalls += 1
            }

            override fun tapFerry(point: CatalogPlanPoint) {
                ferryCalls += 1
            }

            override fun clearFerryDraft() {}
            override fun readLand(reach: Long, point: CatalogPlanPoint) {
                readLandCalls += 1
            }

            override fun readAhead(station: CatalogPlanPoint, serial: Int) {
                readAheadSerial = serial
            }

            override fun perform(
                edit: BusRouteEditorEngine.Edit,
                message: (before: BusRouteEditorEngine.World, after: BusRouteEditorEngine.World) -> String,
            ): Boolean = true
        }
        val session = BusRouteEditorEngine.Session(host)
        session.tap(stA.location, cellLen)
        assertEquals(1, ferryCalls)
        mode = BusRouteEditorEngine.ToolMode.ROADS
        session.tap(stA.location, cellLen)
        assertEquals(1, roadCalls)
        mode = BusRouteEditorEngine.ToolMode.ROUTES
        session.tap(stA.location, cellLen)
        assertEquals(1, readLandCalls)
        assertEquals(1, readAheadSerial)
        session.finishReadAhead(readAheadSerial, stA.location, realRound)
        session.tap(snappedStop, cellLen)
        assertEquals(listOf(snappedStop), session.draft.pins)
        assertEquals("Real Stop 1", session.stopName(snappedStop, stA.location))
        val otherPin = CatalogPlanPoint(12L * cellLen, 8L * cellLen)
        assertEquals("Zhongxiao Rd", session.stopName(otherPin, stA.location))
        assertEquals("Zhongxiao Rd", session.stopName(otherPin, stA.location))
        assertEquals(1, roadNameLookups)
        val draftOverlay = checkNotNull(session.overlay()?.draft)
        assertEquals(draftOverlay.points.reversed(), draftOverlay.arrowWay)
        session.forgetReads()
        assertEquals("Zhongxiao Rd", session.stopName(otherPin, stA.location))
        assertEquals(2, roadNameLookups)
        assertNull(lastMessage)
    }

    // endregion

    // region EmptyRunTurnBack keeping-right regression (decision 2202)

    /**
     * Regression for the keeping-right drift fixed in [EmptyRunTurnBackEngine]
     * (lines 209, 250 and 338): Swift's 4-argument `path(from:toStation:length:memo:)`
     * defaults `keepingLeft` to `true`, which `ServicePath.swift` mirrors into
     * keeping right whenever `keepsRight(toward:)` is true. Passing `keepingLeft = false`
     * disabled right-hand running and routed onto the shorter left-hand track.
     *
     * Verified against unmodified Swift 6.4.4 (`turnRight` sweep): on the
     * double-track right-hand-running depot branch, `keepingLeft = true` takes
     * the right-hand track (244,674 units, 187 s -> `onward = 229 s`), whereas
     * the old `keepingLeft = false` drifted onto the left-hand track (241,504
     * units, 183 s -> `onward = 225 s`).
     */
    @Test
    fun emptyRunTurnBackKeepsRightMatchesSwiftAndAlwaysPassesKeepingLeftTrue() {
        // Topology matching Swift 6.4.4 `turnRight`:
        //   B (edge 1, len 80000) -- n1 -- M (edge 2, len 80000) -- C (edge 3, len 80000)
        //   Off n1 heading backward from M: lead edge 4 -> split -> right track (edges 5,6: 83170) vs left track (edges 7,8: 80000) -> Depot D (edge 9)
        val forward = InterlockingDirection.FORWARD
        val backward = InterlockingDirection.BACKWARD
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2)), InterlockingNodeEnd(2, listOf(1, 4)), InterlockingNodeEnd(4, listOf(2)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, listOf(3)), InterlockingNodeEnd(3, listOf(2)))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
            InterlockingNode(5, listOf(InterlockingNodeEnd(4, listOf(5, 7)), InterlockingNodeEnd(5, listOf(4)), InterlockingNodeEnd(7, listOf(4)))),
            InterlockingNode(6, listOf(InterlockingNodeEnd(5, listOf(6)), InterlockingNodeEnd(6, listOf(5)))),
            InterlockingNode(7, listOf(InterlockingNodeEnd(7, listOf(8)), InterlockingNodeEnd(8, listOf(7)))),
            InterlockingNode(8, listOf(InterlockingNodeEnd(6, listOf(9)), InterlockingNodeEnd(8, listOf(9)), InterlockingNodeEnd(9, listOf(6, 8)))),
            InterlockingNode(9, listOf(InterlockingNodeEnd(9, emptyList()))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, 80_000L),
            InterlockingEdge(2, 2, 3, 80_000L),
            InterlockingEdge(3, 3, 4, 80_000L),
            InterlockingEdge(4, 2, 5, 61_504L),
            InterlockingEdge(5, 5, 6, 41_585L),
            InterlockingEdge(6, 6, 8, 41_585L),
            InterlockingEdge(7, 5, 7, 40_000L),
            InterlockingEdge(8, 7, 8, 40_000L),
            InterlockingEdge(9, 8, 9, 80_000L),
        )
        val pB = EmptyRunPlatPlatform(1, 1, 20_000L, 40_000L)
        val pM = EmptyRunPlatPlatform(2, 2, 20_000L, 40_000L)
        val pC = EmptyRunPlatPlatform(3, 3, 20_000L, 40_000L)
        val pD = EmptyRunPlatPlatform(4, 9, 20_000L, 60_000L)
        val network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listOf(pB, pM, pC, pD))
        val line = EmptyTurnBackLine(id = 1, stops = listOf(1, 2, 3), depots = listOf(4), trains = listOf(1), hasRuns = true)
        val trainAtB = EmptyTurnBackTrain(
            id = 1, length = 7_680L,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, forward), 40_000L),
            movementRate = 1_000L, movementEnd = 40_000L,
        )
        val world = EmptyTurnBackWorld(
            network = network,
            stationIsDepot = mapOf(1L to false, 2L to false, 3L to false, 4L to true),
            lines = listOf(line),
            trains = listOf(trainAtB),
            now = GameTime(0L),
            isTrafficControlEnabled = true,
        )

        val observedKeepingLeft = ArrayList<Boolean>()
        // Right-hand-running path oracle matching Swift 6.4.4 `turnRight`:
        //   - M->D with keepingLeft=true (mirrored to keep right): right track [4,5,6,9], 244,674 units -> 187 s
        //   - M->D with keepingLeft=false (old drift): left track [4,7,8,9], 241,504 units -> 183 s
        val rightTrack = EmptyRunPlatPath(
            traversals = listOf(
                InterlockingTraversal(2, backward), InterlockingTraversal(4, forward),
                InterlockingTraversal(5, forward), InterlockingTraversal(6, forward), InterlockingTraversal(9, forward),
            ),
            end = 60_000L, distance = 244_674L,
        )
        val leftTrack = EmptyRunPlatPath(
            traversals = listOf(
                InterlockingTraversal(2, backward), InterlockingTraversal(4, forward),
                InterlockingTraversal(7, forward), InterlockingTraversal(8, forward), InterlockingTraversal(9, forward),
            ),
            end = 60_000L, distance = 241_504L,
        )
        val bToM = EmptyRunPlatPath(
            traversals = listOf(InterlockingTraversal(1, forward), InterlockingTraversal(2, forward)),
            end = 40_000L, distance = 80_000L,
        )
        val mToB = EmptyRunPlatPath(
            traversals = listOf(InterlockingTraversal(2, backward), InterlockingTraversal(1, backward)),
            end = 60_000L, distance = 80_000L,
        )
        val dToC = EmptyRunPlatPath(
            traversals = listOf(
                InterlockingTraversal(9, backward), InterlockingTraversal(6, backward), InterlockingTraversal(5, backward),
                InterlockingTraversal(4, backward), InterlockingTraversal(2, forward), InterlockingTraversal(3, forward),
            ),
            end = 40_000L, distance = 244_674L,
        )

        val ctx = object : EmptyTurnBackContext {
            override fun path(
                from: EmptyRunPlatPosition, toStation: Long, length: Long, eligible: Set<EmptyRunPlatBerth>?,
                keepingLeft: Boolean, memo: EmptyTurnBackMemo,
            ): EmptyRunPlatPath? {
                observedKeepingLeft += keepingLeft
                return when {
                    from.traversal == InterlockingTraversal(1, forward) && toStation == 2L -> bToM
                    from.traversal == InterlockingTraversal(2, backward) && toStation == 4L -> if (keepingLeft) rightTrack else leftTrack
                    from.traversal == InterlockingTraversal(2, backward) && toStation == 1L -> mToB
                    from.traversal == InterlockingTraversal(9, backward) && toStation == 3L -> dToC
                    else -> null
                }
            }

            override fun plannedSeconds(from: EmptyRunPlatPlacement, along: EmptyRunPlatPath, line: EmptyTurnBackLine): Long = when (along.distance) {
                80_000L -> 98L
                244_674L -> 187L
                241_504L -> 183L
                else -> 200L
            }

            override fun freeEndBerths(station: Long, train: EmptyTurnBackTrain, memo: EmptyTurnBackMemo) = network.berths(station, train.length)
            override fun firstDeparture(train: EmptyTurnBackTrain, trip: EmptyTurnBackTrip, stops: List<Long>) = null
            override fun emptyRun(line: EmptyTurnBackLine, train: EmptyTurnBackTrain, to: List<Long>, memo: EmptyTurnBackMemo) = null
        }

        val memo = EmptyTurnBackMemo()
        val mBerths = EmptyRunTurnBackEngine.turnBackBerths(world, 2L, listOf(4L), trainAtB.length, memo, ctx)
        val trip = checkNotNull(EmptyRunTurnBackEngine.turnBackRun(world, line, trainAtB, listOf(4L), memo, ctx))
        val dh = checkNotNull(trip.deadhead)

        // Verify exact Swift 6.4.4 `turnRight` sweep output!
        val rows = Rows("turnRight")
        rows.add("keepsRight|1|83170|80000|4|5,6|7,8")
        rows.add("pTrue|4,5,6,9|244674|187")
        rows.add("pFalse|4,7,8,9|241504|183")
        rows.add("pDefault|4,5,6,9|244674")
        rows.add("berths|" + mBerths.map { "${it.traversal.edge}:${if (it.traversal.direction == forward) "+" else "-"}@${it.offset}" }.sorted().joinToString(","))
        rows.add("trip|${bit(trip.turnsFirst)}|${dh.from}|${dh.to}|${dh.seconds}|${dh.onward}|${dh.bound ?: -1L}")
        rows.check(6, "3c13e8a55992c741ae6bb29eb07949f375c5f6f1f03176e730e49261ab545fcf")

        // With keepingLeft=true fixed, onward is 42 + 187 = 229 (NOT the drifted 42 + 183 = 225).
        assertEquals(229L, dh.onward)
        assertNotEquals(225L, dh.onward)

        // Also exercise line 338: `turnBackBerths(of:leaving:to:from:memo:)` leaving depot -> M
        val leavingOutOfDepot = trainAtB.copy(
            isDeadheading = true,
            timetable = listOf(
                EmptyRunPlatScheduledStop(4L, GameTime(0L), GameTime(42L), reverses = true),
                EmptyRunPlatScheduledStop(2L, GameTime(140L), GameTime(140L), reverses = true),
            ),
        )
        val outBerths = EmptyRunTurnBackEngine.turnBackBerths(
            world, leavingOutOfDepot, leavingStop = 0, toCall = 2L,
            fromStart = EmptyRunPlatPosition(InterlockingTraversal(9, backward), 60_000L),
            memo = memo, context = ctx,
        )
        assertEquals(setOf(EmptyRunPlatBerth(InterlockingTraversal(2, forward), 40_000L)), outBerths)

        // Every single `context.path` call across lines 209, 245, 250, and 338 must pass `keepingLeft == true`!
        assertTrue("expected multiple path queries", observedKeepingLeft.size >= 6)
        assertTrue("every EmptyRunTurnBack path query must pass keepingLeft = true", observedKeepingLeft.all { it })
    }

    // endregion

    // region Swift source SHA-256 locks and engine hygiene

    @Test
    fun threeGamePresentationSwiftSourcesMatchTheirLocks() {
        val locks = mapOf(
            "CabAnnouncer.swift" to "ed463913c18051604305a6519051ab5d81d92f1dabf6898c2a9530abc2cf97d2",
            "RailDiscovery.swift" to "1b996373d4fdc2b92466461b48bc9b11f5d578393ba1bd54fddcb3cd0cb934e6",
            "BusRouteEditor.swift" to "50642eb3a5a34472de10f67cc72fc80656fc8ee4844c4d199891e7dbf5bb8abf",
        )
        for ((file, expected) in locks) {
            val bare = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$file")
                .readText()
                .replace(Regex("//.*"), "")
                .replace(Regex("\\s+"), "")
            assertEquals("$file changed: update the Kotlin port first, then this lock", expected, sha256(bare))
        }
    }

    @Test
    fun newEnginesExposeOneTopLevelObjectAndAvoidLocaleOrJdk21Apis() {
        val forbidden = Regex("""BreakIterator|java\.time|Locale|\.format\(|Math\.clamp""")
        val declaration = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:(?:data|sealed|enum|value|abstract)\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        for (engine in listOf("CabAnnouncerEngine", "RailDiscoveryEngine", "BusRouteEditorEngine")) {
            val source = StringsAndWiringTestSources
                .repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$engine.kt").readText()
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "").replace(Regex("//.*"), "")
            assertNull("$engine: ${forbidden.find(source)?.value}", forbidden.find(source))
            assertEquals(listOf(engine), declaration.findAll(source).map { it.groupValues[1] }.toList())
        }
    }

    // endregion
}

private val ANCHORS: List<GeoAnchor> = listOf(
    335_897_000L to 1_304_207_000L, 347_034_000L to 1_354_976_000L, 250_478_000L to 1_215_170_000L, 222_820_000L to 1_141_585_000L,
    664_979_000L to 257_058_000L,
).map { (latitude, longitude) -> checkNotNull(GeoAnchor.create(latitude, longitude)) }

/** Characters Swift and Kotlin take apart differently, among plain ones. */
private val CHARACTERS: List<String> = listOf(
    "臺", "台", "北", "A", "é", "e\u0301", "\u0301", "İ", "Σ", "Ω", " ", "\u3000", "\u200B", "\n", "\u00A0", "ß", "か\u309A", "が", "か\u3099",
    "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67", "\uD83D\uDC69", "\uD83C\uDDF9\uD83C\uDDFC", "\uD83C\uDDEF\uD83C\uDDF5", "葛\uDB40\uDD00", "Main",
    "ﬁ", "Å", "1", "-", "\uFEFF", "ǅ", "\uD83D\uDC4D\uD83C\uDFFD",
)

/** What Swift 6.4.4 recorded: gzip of one JSON object, in Base64. */
private object Golden {
    private val values: JsonValue.Object by lazy {
        val bytes = Base64.getMimeDecoder().decode(listOf(
            """
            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
            """,
        ).joinToString(""))
        checkNotNull(MiniJson.parseObject(GZIPInputStream(ByteArrayInputStream(bytes)).readBytes()))
    }

    operator fun get(key: String): JsonValue = values.members.getValue(key)
}
