package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import java.math.BigDecimal
import java.math.RoundingMode
import java.util.Locale

/**
 * Decision 2125: the Android ports of iOS decisions 1480
 * ([ShinkansenCorridorSpec]) and 1484 ([TokyoWave12TimetableSpec]) against their
 * JSON twins (`tools/japan-corridor/shinkansen_corridor_spec.json`,
 * `tools/tokyo-map/tokyo_wave12_timetable_spec.json`), the Swift sources,
 * GameCore's portals and decision 1478's wiring. Every test of
 * `ShinkansenCorridorTests.swift` and `TokyoWave12TimetableTests.swift` is here
 * by its name; the drift locks come last.
 */
class ShinkansenCorridorAndTokyoTimetableSpecTest {
    // Reading the repository

    private fun repositoryText(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val corridorSwift by lazy { repositoryText(CORRIDOR_SWIFT) }
    private val timetableSwift by lazy { repositoryText(TIMETABLE_SWIFT) }
    private val wiringSwift by lazy { repositoryText("Sources/GamePresentation/TokyoWave12WiringSpec.swift") }
    private val contractsSwift by lazy { repositoryText("Sources/GameCore/World/MultiRegionContracts.swift") }
    private val corridorJson by lazy { obj(StyleJson.parse(repositoryText("tools/japan-corridor/shinkansen_corridor_spec.json"))) }
    private val timetableText by lazy { repositoryText("tools/tokyo-map/tokyo_wave12_timetable_spec.json") }

    @Suppress("UNCHECKED_CAST")
    private fun obj(value: Any?): Map<String, Any?> = value as Map<String, Any?>

    @Suppress("UNCHECKED_CAST")
    private fun objs(value: Any?): List<Map<String, Any?>> = value as List<Map<String, Any?>>

    @Suppress("UNCHECKED_CAST")
    private fun strs(value: Any?): List<String> = value as List<String>

    private fun number(value: Any?): BigDecimal = BigDecimal((value as StyleJsonNumber).text)
    private fun int(value: Any?): Int = number(value).intValueExact()
    private fun long(value: Any?): Long = number(value).longValueExact()

    /** [value] times ten to the [places], which must come out whole: nothing is rounded away. */
    private fun scaled(value: Any?, places: Int): Long = number(value).movePointRight(places).longValueExact()
    private fun tenths(km: Any?): Int = scaled(km, 1).toInt()

    private fun rounded(value: Any?, places: Int): Long =
        number(value).movePointRight(places).setScale(0, RoundingMode.HALF_UP).longValueExact()

    /** The object has these keys and no others, so that no field of the JSON goes unread. */
    private fun assertKeys(what: String, map: Map<String, Any?>, vararg keys: String) =
        assertEquals(what, keys.toSet(), map.keys)

    private fun assertText(what: String, value: Any?) = assertTrue(what, (value as String).isNotBlank())

    private fun matches(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private fun <T> List<T>.replaced(index: Int, change: (T) -> T): List<T> =
        mapIndexed { i, item -> if (i == index) change(item) else item }

    private fun <T> List<T>.swapped(a: Int, b: Int): List<T> = toMutableList().also {
        it[a] = this[b]
        it[b] = this[a]
    }

    // Decision 1480: stations and lines

    @Test
    fun theStationsMatchTheJSONFieldByField() {
        val json = corridorJson
        assertKeys(
            "corridor", json, "_readme", "decision", "version", "asOf", "sources", "corridor", "lines", "stations",
            "layoutClasses", "templateStations", "portals", "services", "plateau", "pending",
        )
        // Not in Swift either: what the file is, when and from where.
        assertText("_readme", json["_readme"])
        assertText("asOf", json["asOf"])
        assertTrue(strs(json["sources"]).all { it.isNotBlank() })
        assertEquals(1480, int(json["decision"]))
        assertEquals(1, int(json["version"]))
        val rows = objs(json["stations"])
        val stations = ShinkansenCorridorSpec.STATIONS
        assertEquals(rows.map { it["id"] }, stations.map { it.id })
        assertEquals(ShinkansenCorridorSpec.EXPECTED_STATIONS, stations.size)
        for ((row, station) in rows.zip(stations)) {
            val id = station.id
            assertKeys(
                id, row, "id", "ja", "kana", "zh", "en", "regionID", "lines", "corridorKm", "kmGrade", "layout",
                "layoutClass", "layoutCertainty", "building",
            )
            assertEquals(id, row["ja"], station.jaName)
            assertEquals(id, row["kana"], station.kana)
            assertEquals(id, row["zh"], station.zhName)
            assertEquals(id, row["en"], station.enName)
            assertEquals(id, row["regionID"], station.region.rawValue)
            val lines = obj(row["lines"])
            assertEquals(id, lines.keys, station.lines.map { it.rawValue }.toSet())
            for (line in station.lines) {
                val stop = obj(lines[line.rawValue])
                assertKeys(id, stop, "code", "operatingKm", "actualKm")
                assertEquals(
                    id,
                    ShinkansenCorridorLineStop(stop["code"] as String, tenths(stop["operatingKm"]), tenths(stop["actualKm"])),
                    station.stop(line),
                )
            }
            val km = obj(row["corridorKm"])
            assertKeys(id, km, "operating", "actual")
            assertEquals(id, tenths(km["operating"]), station.corridorOperatingKmTenths)
            assertEquals(id, tenths(km["actual"]), station.corridorActualKmTenths)
            assertEquals(id, row["kmGrade"], station.kmCertainty.rawValue)
            val layout = row["layout"]?.let { value ->
                val map = obj(value)
                assertKeys(id, map, "faces", "platformTracks", "passTracks", "trackNumbers")
                ShinkansenPlatformLayout(
                    int(map["faces"]), int(map["platformTracks"]), int(map["passTracks"]), map["trackNumbers"] as String?,
                )
            }
            assertEquals(id, layout, station.layout)
            assertEquals(id, row["layoutClass"], station.layoutClass?.rawValue)
            assertEquals(id, row["layoutCertainty"], station.layoutCertainty.rawValue)
            assertEquals(id, row["building"], station.building.rawValue)
        }
    }

    @Test
    fun theLinesAndTheCorridorMatchTheJSON() {
        val rows = objs(corridorJson["lines"])
        assertEquals(rows.map { it["id"] }, ShinkansenCorridorLine.entries.map { it.rawValue })
        for ((row, line) in rows.zip(ShinkansenCorridorLine.entries)) {
            assertKeys(
                line.rawValue, row, "id", "ja", "zh", "en", "operatorJa", "from", "to", "stations", "operatingKm",
                "actualKm", "maxSpeedKmh", "gaugeMm", "electrification",
            )
            // Swift does not carry these two.
            assertText(line.rawValue, row["zh"])
            assertText(line.rawValue, row["operatorJa"])
            val members = ShinkansenCorridorSpec.stationsOn(line)
            assertEquals(row["ja"], line.jaName)
            assertEquals(row["en"], line.enName)
            assertEquals(row["from"], members.first().id)
            assertEquals(row["to"], members.last().id)
            assertEquals(int(row["stations"]), line.stationCount)
            assertEquals(members.size, line.stationCount)
            assertEquals(tenths(row["operatingKm"]), line.operatingKmTenths)
            assertEquals(tenths(row["actualKm"]), line.actualKmTenths)
            assertEquals(int(row["maxSpeedKmh"]), line.maxSpeedKmh)
            assertEquals(int(row["gaugeMm"]), line.gaugeMm)
            assertEquals(row["electrification"], line.electrification)
        }
        val totals = obj(corridorJson["corridor"])
        assertKeys("corridor", totals, "regions", "sharedStation", "operatingKm", "actualKm")
        assertEquals(totals["regions"], ShinkansenCorridorSpec.REGIONS.map { it.rawValue })
        assertEquals(totals["sharedStation"], ShinkansenCorridorSpec.SHARED_STATION_ID)
        assertEquals(tenths(totals["operatingKm"]), ShinkansenCorridorSpec.OPERATING_KM_TENTHS)
        assertEquals(tenths(totals["actualKm"]), ShinkansenCorridorSpec.ACTUAL_KM_TENTHS)
        // 552.6 + 622.3 and 515.4 + 553.7.
        assertEquals(11_749, ShinkansenCorridorSpec.OPERATING_KM_TENTHS)
        assertEquals(10_691, ShinkansenCorridorSpec.ACTUAL_KM_TENTHS)
    }

    @Test
    fun regionsFollowTheRepositorysPortals() {
        assertEquals(listOf(5, 9, 4, 10, 7), ShinkansenCorridorSpec.REGIONS.map { ShinkansenCorridorSpec.stationsIn(it).size })
        assertEquals(
            listOf("maibara", "kyoto", "shin-osaka", "shin-kobe"),
            ShinkansenCorridorSpec.stationsIn(Map3DCorridorRegion.JP_KANSAI).map { it.id },
        )
        // Decision 1245: Shin-Kobe is Kansai's, and Yamaguchi stays in
        // Kyushu's map, so Shin-Iwakuni is fukuoka's.
        assertEquals(Map3DCorridorRegion.JP_KANSAI, ShinkansenCorridorSpec.station("shin-kobe")?.region)
        assertEquals(Map3DCorridorRegion.FUKUOKA, ShinkansenCorridorSpec.station("shin-iwakuni")?.region)
        assertTrue(ShinkansenCorridorSpec.REGIONS.all { it.isJapanRegion })
        val open = matches("""case ([.\w, ]+): true""", contractsSwift.substringAfter("var isOpenForGameplay")).first().first()
            .split(", ").map { it.removePrefix(".") }
        assertEquals(listOf("fukuoka"), ShinkansenCorridorSpec.REGIONS.map { it.rawValue }.filter { it in open })
        assertEquals(emptyList<Any>(), ShinkansenCorridorSpec.stationsIn(Map3DCorridorRegion.JP_HOKURIKU))
        val shinOsaka = ShinkansenCorridorSpec.station("shin-osaka")
        assertEquals("TK17", shinOsaka?.tokaido?.code)
        assertEquals("SY19", shinOsaka?.sanyo?.code)
        assertEquals("tokyo", ShinkansenCorridorSpec.STATIONS.first().id)
        assertEquals("hakata", ShinkansenCorridorSpec.STATIONS.last().id)
    }

    // Decision 1480: portals

    @Test
    fun thePortalsMatchTheJSONAndGameCore() {
        val rows = objs(corridorJson["portals"])
        val portals = ShinkansenCorridorPortal.CORRIDOR
        assertEquals(4, portals.size)
        assertEquals(rows.map { it["id"] }, portals.map { it.id })
        for ((row, portal) in rows.zip(portals)) {
            val id = portal.id
            assertKeys(
                id, row, "id", "line", "eastStation", "westStation", "fromRegion", "toRegion", "latitude", "longitude",
                "headingDegrees", "eastboundHeadingDegrees", "westboundHeadingDegrees", "tunnelSectionID", "tunnelJa",
                "handoverSpeedLimitKmh",
            )
            assertEquals(id, row["line"], portal.line.rawValue)
            assertEquals(id, row["eastStation"], portal.eastStation)
            assertEquals(id, row["westStation"], portal.westStation)
            assertEquals(id, row["tunnelJa"], portal.tunnelJa)
            val speeds = obj(row["handoverSpeedLimitKmh"])
            assertKeys(id, speeds, "eastbound", "westbound")
            for (direction in ShinkansenCorridorDirection.entries) {
                assertEquals(id, int(speeds[direction.rawValue]), portal.speedLimitKmh(direction))
                assertEquals(id, int(row["${direction.rawValue}HeadingDegrees"]), portal.heading(direction))
            }
            val spec = checkNotNull(ShinkansenCorridorBorderPortalCatalog.portal(id)) { id }
            assertEquals(spec, portal.catalogEntry())
            assertEquals(id, row["fromRegion"], spec.fromRegion.rawValue)
            assertEquals(id, row["toRegion"], spec.toRegion.rawValue)
            assertEquals(id, long(row["latitude"]), spec.position.latitude)
            assertEquals(id, long(row["longitude"]), spec.position.longitude)
            assertEquals(id, int(row["headingDegrees"]), spec.headingDegrees)
            assertEquals(id, row["tunnelSectionID"], spec.tunnelSectionID)
            assertTrue(id, portal.line.rawValue in spec.systemIDs)
            assertEquals(id, spec.handoverSpeedLimitKmh, portal.eastboundSpeedLimitKmh)
            assertEquals(id, spec.handoverSpeedLimitKmh, portal.westboundSpeedLimitKmh)
            assertTrue(id, spec.handoverSpeedLimitKmh <= portal.line.maxSpeedKmh)
            // GameCore's `fromRegion` is the Hakata side, `toRegion` Tokyo's.
            assertEquals(id, spec.fromRegion, ShinkansenCorridorSpec.station(portal.westStation)?.region)
            assertEquals(id, spec.toRegion, ShinkansenCorridorSpec.station(portal.eastStation)?.region)
            assertNull(id, portal.heading(ShinkansenCorridorDirection.EASTBOUND, emptyList()))
        }
        val systems = ShinkansenCorridorLine.entries.map { it.rawValue }.toSet()
        val catalogIDs = ShinkansenCorridorBorderPortalCatalog.ALL.filter { portal -> portal.systemIDs.any { it in systems } }
        assertEquals(catalogIDs.map { it.id }.toSet(), portals.map { it.id }.toSet())
        assertFalse(portals.any { it.id == "portal-hokuriku-south" })
    }

    @Test
    fun portalsCrossedAlongTheCorridor() {
        fun crossed(from: String, to: String) = ShinkansenCorridorSpec.portalsCrossed(from, to).map { it.id }
        assertEquals(
            listOf("portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"),
            crossed("tokyo", "hakata"),
        )
        assertEquals(listOf("portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central"), crossed("hakata", "nagoya"))
        assertEquals(emptyList<String>(), crossed("shin-osaka", "shin-kobe"))
        assertEquals(emptyList<String>(), crossed("kumamoto", "hakata"))
        assertEquals(ShinkansenCorridorSpec.REGIONS, ShinkansenCorridorSpec.regionsCrossed("tokyo", "hakata"))
        assertEquals(
            listOf(Map3DCorridorRegion.FUKUOKA, Map3DCorridorRegion.JP_SANYO),
            ShinkansenCorridorSpec.regionsCrossed("hakata", "okayama"),
        )
        assertEquals(listOf("kokura", "hakata"), ShinkansenCorridorSpec.span("kokura", "hakata").map { it.id })
        assertEquals(listOf("hakata", "kokura"), ShinkansenCorridorSpec.span("hakata", "kokura").map { it.id })
    }

    // Decision 1480: train types

    @Test
    fun theServicesMatchTheJSON() {
        val rows = objs(corridorJson["services"])
        val rules = ShinkansenServiceRule.CORRIDOR
        assertEquals(rows.map { it["id"] }, ShinkansenServiceType.entries.map { it.rawValue })
        assertEquals(ShinkansenServiceType.entries.toList(), rules.map { it.type })
        for ((row, rule) in rows.zip(rules)) {
            val name = rule.type.rawValue
            assertKeys(
                name, row, "id", "ja", "kana", "zh", "en", "through", "range", "segments", "requiredStops",
                "optionalStops", "continuesOnto",
            )
            assertEquals(name, row["ja"], rule.type.jaName)
            assertEquals(name, row["kana"], rule.type.kana)
            assertEquals(name, row["zh"], rule.type.zhName)
            assertEquals(name, row["en"], rule.type.enName)
            assertEquals(name, row["through"], rule.isThrough)
            assertEquals(name, row["range"], listOf(rule.rangeStart, rule.rangeEnd))
            assertEquals(name, row["requiredStops"], rule.requiredStops)
            assertEquals(name, row["optionalStops"], rule.optionalStops)
            val segments = objs(row["segments"]).map { segment ->
                assertKeys(name, segment, "line", "from", "to", "formations")
                ShinkansenServiceSegment(
                    line = checkNotNull(ShinkansenCorridorLine.fromRaw(segment["line"] as String)),
                    from = segment["from"] as String,
                    to = segment["to"] as String,
                    formations = objs(segment["formations"]).map {
                        assertKeys(name, it, "model", "cars")
                        ShinkansenFormation(it["model"] as String, int(it["cars"]))
                    },
                )
            }
            assertEquals(name, segments, rule.segments)
            val onto = row["continuesOnto"]?.let { value ->
                val map = obj(value)
                assertKeys(name, map, "system", "realLineID", "terminusJa")
                ShinkansenKyushuContinuation(map["system"] as String, map["realLineID"] as String, map["terminusJa"] as String)
            }
            assertEquals(name, onto, rule.continuesOnto)
        }
    }

    @Test
    fun formationsAreTheGamesTrains() {
        fun model(name: String): Pair<String, Int> {
            val swift = repositoryText("Sources/GamePresentation/Map3D$name.swift")
            return matches("""public static let key = "(\w+)"""", swift).first().first() to
                matches("""public static let cars = (\d+)""", swift).first().first().toInt()
        }
        val n700s = ShinkansenFormation(model("N700S").first, cars = 16)
        val kyushuN700 = model("KyushuN700").let { ShinkansenFormation(it.first, it.second) }
        val series500 = model("Shinkansen500").let { ShinkansenFormation(it.first, it.second) }
        fun rule(type: ShinkansenServiceType) = checkNotNull(ShinkansenCorridorSpec.rule(type))
        val nozomi = rule(ShinkansenServiceType.NOZOMI)
        assertEquals(listOf(n700s), nozomi.formations(ShinkansenCorridorLine.TOKAIDO))
        assertEquals(listOf(n700s), nozomi.formations(ShinkansenCorridorLine.SANYO))
        assertEquals(setOf(n700s), rule(ShinkansenServiceType.HIKARI).segments.flatMap { it.formations }.toSet())
        val kodama = rule(ShinkansenServiceType.KODAMA)
        assertEquals(listOf(n700s), kodama.formations(ShinkansenCorridorLine.TOKAIDO))
        assertEquals(listOf(series500, kyushuN700), kodama.formations(ShinkansenCorridorLine.SANYO))
        val throughID = matches(
            """enum ShinkansenThroughRuns \{[\s\S]*?static let realLineID = "([^"]+)"""",
            repositoryText("Sources/GamePresentation/ShinkansenThroughRuns.swift"),
        ).first().first()
        assertEquals("kyushushinkansen:THROUGH", throughID)
        for (type in listOf(ShinkansenServiceType.MIZUHO, ShinkansenServiceType.SAKURA)) {
            assertEquals(type.rawValue, emptyList<Any>(), rule(type).formations(ShinkansenCorridorLine.TOKAIDO))
            assertEquals(type.rawValue, listOf(kyushuN700), rule(type).formations(ShinkansenCorridorLine.SANYO))
            assertEquals(type.rawValue, throughID, rule(type).continuesOnto?.realLineID)
        }
        // Decision 1301: the game's own Tokaido and Sanyo trains are these models.
        assertEquals(8, kyushuN700.cars)
        assertEquals(8, series500.cars)
        assertEquals(
            listOf("N700S", "N700A", "KyushuN700", "Shinkansen500", "Series700").map { model(it).first }.toSet(),
            ShinkansenFormation.KNOWN_MODEL_KEYS,
        )
        for (rule in ShinkansenServiceRule.CORRIDOR) {
            for (formation in rule.segments.flatMap { it.formations }) {
                assertTrue(rule.type.rawValue, formation.modelKey in ShinkansenFormation.KNOWN_MODEL_KEYS)
            }
        }
    }

    @Test
    fun stopsAndThroughRunning() {
        val ids = ShinkansenCorridorSpec.STATIONS.map { it.id }.toSet()
        for (rule in ShinkansenServiceRule.CORRIDOR) {
            assertTrue(rule.type.rawValue, ids.containsAll(rule.stops))
            assertTrue(rule.type.rawValue, rule.requiredStops.none { it in rule.optionalStops })
        }
        fun runs(type: ShinkansenServiceType, from: String, to: String) = ShinkansenCorridorSpec.runsThrough(type, from, to)
        assertTrue(runs(ShinkansenServiceType.NOZOMI, "tokyo", "hakata"))
        assertTrue(runs(ShinkansenServiceType.NOZOMI, "hakata", "shin-yokohama"))
        assertFalse(runs(ShinkansenServiceType.NOZOMI, "tokyo", "atami"))
        assertTrue(runs(ShinkansenServiceType.HIKARI, "tokyo", "okayama"))
        assertFalse(runs(ShinkansenServiceType.HIKARI, "tokyo", "hiroshima"))
        // Kodama change at Shin-Osaka.
        assertTrue(runs(ShinkansenServiceType.KODAMA, "atami", "shin-osaka"))
        assertTrue(runs(ShinkansenServiceType.KODAMA, "shin-osaka", "asa"))
        assertFalse(runs(ShinkansenServiceType.KODAMA, "kyoto", "shin-kobe"))
        assertTrue(runs(ShinkansenServiceType.MIZUHO, "shin-osaka", "hakata"))
        assertFalse(runs(ShinkansenServiceType.MIZUHO, "kyoto", "hakata"))
        assertFalse(runs(ShinkansenServiceType.MIZUHO, "shin-osaka", "fukuyama"))
        assertTrue(runs(ShinkansenServiceType.SAKURA, "shin-kobe", "fukuyama"))
        assertFalse(runs(ShinkansenServiceType.SAKURA, "hakata", "hakata"))
        fun calling(id: String) = ShinkansenCorridorSpec.servicesCallingAt(id).map { it.rawValue }
        assertEquals(listOf("hikari", "kodama"), calling("atami"))
        assertEquals(listOf("nozomi", "kodama", "mizuho", "sakura"), calling("hakata"))
        assertEquals(listOf("nozomi", "hikari", "kodama", "mizuho", "sakura"), calling("himeji"))
        assertEquals(emptyList<String>(), calling("kumamoto"))
    }

    // Decision 1480: layouts, PLATEAU stations and pending

    @Test
    fun layoutClassesAndTemplatesMatchTheJSON() {
        val classes = obj(corridorJson["layoutClasses"])
        assertEquals(classes.keys, ShinkansenStationLayoutClass.TEMPLATES.map { it.rawValue }.toSet())
        for (layoutClass in ShinkansenStationLayoutClass.TEMPLATES) {
            val row = obj(classes[layoutClass.rawValue])
            assertKeys(layoutClass.rawValue, row, "faces", "platformTracks", "passTracks", "ja")
            assertText(layoutClass.rawValue, row["ja"])
            assertEquals(
                ShinkansenPlatformLayout(int(row["faces"]), int(row["platformTracks"]), int(row["passTracks"])),
                layoutClass.shape,
            )
        }
        assertNull(ShinkansenStationLayoutClass.BESPOKE.shape)
        assertEquals(corridorJson["templateStations"], ShinkansenCorridorSpec.templateStations.map { it.id })
        assertEquals(
            listOf(
                "odawara", "atami", "mishima", "shin-fuji", "kakegawa", "mikawa-anjo", "gifu-hashima", "maibara",
                "nishi-akashi", "aioi", "shin-kurashiki", "shin-onomichi", "mihara", "higashi-hiroshima", "shin-iwakuni",
            ),
            ShinkansenCorridorSpec.templateStations.map { it.id },
        )
        for (station in ShinkansenCorridorSpec.templateStations) {
            assertEquals(station.id, true, station.layoutClass?.isTemplate)
        }
    }

    @Test
    fun plateauStationsMatchTheJSONAndDecision1405() {
        val rows = objs(corridorJson["plateau"])
        val plateau = ShinkansenCorridorPlateauStation.CORRIDOR
        assertEquals(rows.map { it["id"] }, plateau.map { it.id })
        assertEquals(listOf("tokyo", "shinagawa", "shin-yokohama", "hamamatsu", "toyohashi", "nagoya"), plateau.map { it.id })
        val nagoya = obj(StyleJson.parse(repositoryText("tools/nagoya-map/nagoya_wave1_spec.json")))
        val source = objs(nagoya["plateau_stations"]).associateBy { it["id"] }
        for ((row, entry) in rows.zip(plateau)) {
            val id = entry.id
            assertKeys(id, row, "id", "latitude", "longitude", "railHeightM", "level", "tracks", "layoutJa")
            assertEquals(id, scaled(row["latitude"], 7), entry.latitude)
            assertEquals(id, scaled(row["longitude"], 7), entry.longitude)
            assertEquals(id, scaled(row["railHeightM"], 2), entry.railHeightCm.toLong())
            assertEquals(id, row["level"], if (entry.isElevated) "elevated" else "ground")
            assertEquals(id, row["tracks"], entry.trackNumbers)
            assertEquals(id, row["layoutJa"], entry.layoutJa)
            assertNotNull(id, entry.anchor)
            val origin = checkNotNull(source[id]) { id }
            val registration = obj(origin["registration"])
            assertEquals(id, rounded(registration["lat"], 7), entry.latitude)
            assertEquals(id, rounded(registration["lon"], 7), entry.longitude)
            assertEquals(id, origin["region"], ShinkansenCorridorSpec.station(id)?.region?.rawValue)
            val shinkansen = objs(origin["levels"]).filter { "新幹線" in it["tracks"] as String }
            assertEquals(id, 1, shinkansen.size)
            assertEquals(id, rounded(shinkansen.first()["modelRailHeightM"], 2), entry.railHeightCm.toLong())
            assertEquals(id, row["level"], shinkansen.first()["real"])
        }
    }

    @Test
    fun pendingMatchesTheJSON() {
        val rows = objs(corridorJson["pending"])
        assertEquals(
            rows.map { ShinkansenCorridorPending(it["scope"] as String, it["field"] as String) },
            ShinkansenCorridorPending.corridor,
        )
        for (row in rows) {
            assertKeys("pending", row, "scope", "field", "resolveWhen")
            assertText("${row["scope"]}|${row["field"]}", row["resolveWhen"])
        }
        val pending = ShinkansenCorridorPending.corridor.toSet()
        assertTrue(ShinkansenCorridorPending("portal-tokaido-central", "tunnelSectionID") in pending)
        assertTrue(ShinkansenCorridorPending("hakata", "layout") in pending)
        assertFalse(ShinkansenCorridorPending("tokyo", "layout") in pending)
        // Every km was read from the operator-sourced table (decision 1480 §2).
        assertTrue(ShinkansenCorridorSpec.STATIONS.all { it.kmCertainty == ShinkansenCorridorCertainty.VERIFIED })
        assertEquals(29, pending.size)
        val sanyoOnly = ShinkansenCorridorPending.corridor.filter { item ->
            ShinkansenCorridorSpec.station(item.scope)?.let { it.tokaido == null } ?: false
        }
        assertEquals(15, sanyoOnly.size)
    }

    // Decision 1480: the checker

    private val corridorChecker = ShinkansenCorridorChecker()

    private fun ShinkansenCorridorChecker.station(
        id: String,
        change: (ShinkansenCorridorSpecStation) -> ShinkansenCorridorSpecStation,
    ): ShinkansenCorridorChecker {
        val index = stations.indexOfFirst { it.id == id }
        check(index >= 0) { id }
        return copy(stations = stations.replaced(index, change))
    }

    private fun ShinkansenCorridorChecker.rule(
        type: ShinkansenServiceType,
        change: (ShinkansenServiceRule) -> ShinkansenServiceRule,
    ): ShinkansenCorridorChecker {
        val index = rules.indexOfFirst { it.type == type }
        check(index >= 0) { type }
        return copy(rules = rules.replaced(index, change))
    }

    private fun assertFinds(checker: ShinkansenCorridorChecker, vararg expected: ShinkansenCorridorProblem) {
        val found = checker.problems()
        for (problem in expected) assertTrue("$problem not in $found", problem in found)
    }

    @Test
    fun theCheckerFindsNothingInTheSpec() {
        assertEquals(emptyList<ShinkansenCorridorProblem>(), corridorChecker.problems())
    }

    @Test
    fun theCheckerCatchesBrokenStations() {
        assertFinds(
            corridorChecker.station("shinagawa") { it.copy(tokaido = it.tokaido?.copy(code = "TK01")) },
            ShinkansenCorridorProblem.DuplicateCode("TK01"),
            ShinkansenCorridorProblem.CodeOutOfOrder("shinagawa"),
        )
        assertFinds(
            corridorChecker.station("kyoto") { it.copy(kana = "キョウト") },
            ShinkansenCorridorProblem.NotHiragana("kyoto"),
        )
        assertFinds(corridorChecker.station("mihara") { it.copy(zhName = " ") }, ShinkansenCorridorProblem.EmptyField("mihara"))
        assertFinds(
            corridorChecker.copy(stations = corridorChecker.stations.filter { it.id != "shin-fuji" }),
            ShinkansenCorridorProblem.CountMismatch("stations 34"),
            ShinkansenCorridorProblem.CountMismatch("tokaidoshinkansen 16"),
        )
        assertFinds(
            corridorChecker.station("kakegawa") { it.copy(tokaido = it.tokaido?.copy(actualKmTenths = 1_600)) },
            ShinkansenCorridorProblem.KmNotIncreasing("tokaidoshinkansen TK09"),
            ShinkansenCorridorProblem.KmNotIncreasing("kakegawa"),
        )
        assertFinds(
            corridorChecker.station("hakata") { it.copy(sanyo = it.sanyo?.copy(actualKmTenths = 5_530)) },
            ShinkansenCorridorProblem.LineTotal("sanyoshinkansen"),
            ShinkansenCorridorProblem.LineTotal("corridor"),
        )
        assertFinds(
            corridorChecker.station("kakegawa") { it.copy(region = Map3DCorridorRegion.JP_TOKYO) },
            ShinkansenCorridorProblem.RegionOrder("jp-tokyo,jp-nagoya,jp-tokyo,jp-nagoya,jp-kansai,jp-sanyo,fukuoka"),
        )
        assertFinds(
            corridorChecker.station("shin-kobe") {
                it.copy(tokaido = ShinkansenCorridorLineStop("TK18", operatingKmTenths = 6_000, actualKmTenths = 5_600))
            },
            ShinkansenCorridorProblem.SharedStation("shin-osaka,shin-kobe"),
        )
        // Beyond the iOS cases: a station twice, one on no line, no stations at all.
        assertFinds(
            corridorChecker.station("kyoto") { it.copy(id = "maibara") },
            ShinkansenCorridorProblem.DuplicateID("maibara"),
        )
        assertFinds(
            corridorChecker.station("asa") { it.copy(sanyo = null) },
            ShinkansenCorridorProblem.SharedStation("asa on no line"),
            ShinkansenCorridorProblem.KmNotIncreasing("asa"),
            ShinkansenCorridorProblem.KmNotIncreasing("shin-shimonoseki"),
        )
        assertFinds(
            corridorChecker.copy(stations = emptyList()),
            ShinkansenCorridorProblem.CountMismatch("stations 0"),
            ShinkansenCorridorProblem.SharedStation(""),
            ShinkansenCorridorProblem.LineTotal("tokaidoshinkansen"),
            ShinkansenCorridorProblem.LineTotal("corridor"),
        )
    }

    @Test
    fun theCheckerCatchesBrokenPortals() {
        // Shin-Kobe moved to jp-sanyo: Kansai's boundary is then Shin-Osaka
        // to Shin-Kobe, where no portal is, and the portal's sides disagree.
        assertFinds(
            corridorChecker.station("shin-kobe") { it.copy(region = Map3DCorridorRegion.JP_SANYO) },
            ShinkansenCorridorProblem.PortalMissing("shin-osaka|shin-kobe"),
            ShinkansenCorridorProblem.PortalBroken("portal-sanyo-kansai"),
            ShinkansenCorridorProblem.PortalCatalogMismatch("portal-sanyo-kansai"),
        )
        // Shin-Iwakuni moved to jp-sanyo, as the brief had it.
        assertFinds(
            corridorChecker.station("shin-iwakuni") { it.copy(region = Map3DCorridorRegion.JP_SANYO) },
            ShinkansenCorridorProblem.PortalMissing("shin-iwakuni|tokuyama"),
            ShinkansenCorridorProblem.PortalCatalogMismatch("portal-kanmon"),
        )
        fun portal(index: Int, change: (ShinkansenCorridorPortal) -> ShinkansenCorridorPortal) =
            corridorChecker.copy(portals = corridorChecker.portals.replaced(index, change))
        assertFinds(
            portal(2) { it.copy(westboundSpeedLimitKmh = 300) },
            ShinkansenCorridorProblem.PortalCatalogMismatch("portal-sanyo-kansai"),
        )
        assertFinds(
            portal(0) { it.copy(eastboundSpeedLimitKmh = 300) },
            ShinkansenCorridorProblem.PortalBroken("portal-tokaido-east"),
            ShinkansenCorridorProblem.PortalCatalogMismatch("portal-tokaido-east"),
        )
        assertFinds(
            portal(1) { it.copy(line = ShinkansenCorridorLine.SANYO) },
            ShinkansenCorridorProblem.PortalBroken("portal-tokaido-central"),
        )
        assertFinds(portal(1) { it.copy(eastStation = "gifu") }, ShinkansenCorridorProblem.PortalBroken("portal-tokaido-central"))
        assertFinds(
            corridorChecker.copy(portals = corridorChecker.portals.dropLast(1)),
            ShinkansenCorridorProblem.PortalMissing("hiroshima|shin-iwakuni"),
            ShinkansenCorridorProblem.PortalCatalogMismatch("portal-sanyo-kansai,portal-tokaido-central,portal-tokaido-east"),
        )
        // GameCore's catalog without the Kanmon portal.
        assertFinds(
            corridorChecker.copy(catalog = corridorChecker.catalog.filter { it.id != "portal-kanmon" }),
            ShinkansenCorridorProblem.PortalCatalogMismatch("portal-kanmon"),
        )
        assertFinds(
            portal(1) { it.copy(tunnelJa = "米原トンネル") },
            ShinkansenCorridorProblem.PortalCatalogMismatch("portal-tokaido-central"),
        )
    }

    @Test
    fun theCheckerCatchesBrokenLayouts() {
        assertFinds(
            corridorChecker.station("atami") { it.copy(layoutClass = ShinkansenStationLayoutClass.BESPOKE) },
            ShinkansenCorridorProblem.TemplateBroken("atami"),
        )
        assertFinds(
            corridorChecker.station("mihara") { it.copy(layout = it.layout?.copy(passTracks = 0)) },
            ShinkansenCorridorProblem.LayoutBroken("mihara"),
        )
        assertFinds(
            corridorChecker.station("hakata") { it.copy(layoutCertainty = ShinkansenCorridorCertainty.VERIFIED) },
            ShinkansenCorridorProblem.LayoutBroken("hakata"),
            ShinkansenCorridorProblem.PendingSettled("hakata|layout"),
        )
        assertFinds(corridorChecker.station("kyoto") { it.copy(layoutClass = null) }, ShinkansenCorridorProblem.LayoutBroken("kyoto"))
    }

    @Test
    fun theCheckerCatchesBrokenServices() {
        fun broken(detail: String) = ShinkansenCorridorProblem.ServiceBroken(detail)
        fun formation(detail: String) = ShinkansenCorridorProblem.FormationBroken(detail)
        fun ShinkansenServiceRule.segment(index: Int, change: (ShinkansenServiceSegment) -> ShinkansenServiceSegment) =
            copy(segments = segments.replaced(index, change))
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.NOZOMI) { it.copy(optionalStops = it.optionalStops + "kumamoto") },
            broken("nozomi kumamoto"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.MIZUHO) { it.copy(optionalStops = it.optionalStops + "nagoya") },
            broken("mizuho nagoya"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.SAKURA) { it.copy(optionalStops = it.optionalStops + "okayama") },
            broken("sakura stops twice"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.KODAMA) { rule ->
                rule.segment(0) { it.copy(formations = listOf(ShinkansenFormation.KYUSHU_N700)) }
            },
            formation("kodama tokaido 8"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.NOZOMI) { rule ->
                rule.segment(1) { it.copy(formations = listOf(ShinkansenFormation.KYUSHU_N700)) }
            },
            formation("nozomi through"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.HIKARI) { rule ->
                rule.segment(1) { it.copy(formations = listOf(ShinkansenFormation("n700-8000", cars = 16))) }
            },
            formation("hikari n700-8000"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.KODAMA) { it.copy(requiredStops = it.requiredStops - "atami") },
            broken("kodama all stops"),
        )
        // Mizuho run from Nagoya over the Tokaido.
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.MIZUHO) {
                val tokaido = ShinkansenServiceSegment(
                    line = ShinkansenCorridorLine.TOKAIDO,
                    from = "nagoya",
                    to = "shin-osaka",
                    formations = listOf(ShinkansenFormation(ShinkansenFormation.KYUSHU_N700_KEY, cars = 16)),
                )
                it.copy(
                    rangeStart = "nagoya",
                    requiredStops = listOf("nagoya") + it.requiredStops,
                    segments = listOf(tokaido) + it.segments,
                )
            },
            broken("mizuho kyushu"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.NOZOMI) { rule -> rule.segment(1) { it.copy(from = "kyoto") } },
            broken("nozomi segments"),
            broken("nozomi sanyoshinkansen kyoto"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.HIKARI) { it.copy(optionalStops = it.optionalStops - "okayama") },
            broken("hikari ends"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.NOZOMI) { it.copy(requiredStops = it.requiredStops.swapped(1, 2)) },
            broken("nozomi order"),
        )
        assertFinds(
            corridorChecker.copy(rules = corridorChecker.rules.reversed()),
            ShinkansenCorridorProblem.CountMismatch("services sakura,mizuho,kodama,hikari,nozomi"),
        )
        // Beyond the iOS cases: a range the wrong way round, a through train
        // on one line, a segment with no train and a continuation elsewhere.
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.SAKURA) { it.copy(rangeStart = "hakata", rangeEnd = "shin-osaka") },
            broken("sakura range"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.HIKARI) { it.copy(segments = it.segments.take(1)) },
            broken("hikari through"),
            broken("hikari segments"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.KODAMA) { rule -> rule.segment(1) { it.copy(formations = emptyList()) } },
            formation("kodama sanyoshinkansen"),
        )
        assertFinds(
            corridorChecker.rule(ShinkansenServiceType.SAKURA) {
                it.copy(continuesOnto = it.continuesOnto?.copy(realLineID = "tokaidoshinkansen:THROUGH"))
            },
            broken("sakura kyushu"),
        )
    }

    @Test
    fun theCheckerCatchesBrokenPlateauAndPending() {
        fun plateau(index: Int, change: (ShinkansenCorridorPlateauStation) -> ShinkansenCorridorPlateauStation) =
            corridorChecker.copy(plateau = corridorChecker.plateau.replaced(index, change))
        assertFinds(
            plateau(1) { it.copy(railHeightCm = 700, isElevated = false) },
            ShinkansenCorridorProblem.PlateauBroken("shinagawa"),
        )
        assertFinds(plateau(5) { it.copy(trackNumbers = "13–17") }, ShinkansenCorridorProblem.PlateauBroken("nagoya"))
        assertFinds(plateau(0) { it.copy(latitude = 1_000_000_000L) }, ShinkansenCorridorProblem.PlateauBroken("tokyo"))
        assertFinds(
            corridorChecker.station("kyoto") { it.copy(building = ShinkansenStationBuilding.PLATEAU) },
            ShinkansenCorridorProblem.PlateauBroken("tokyo,shinagawa,shin-yokohama,hamamatsu,toyohashi,nagoya"),
        )
        // 4 m is not yet elevated; 1.5 m is still ground.
        assertFinds(plateau(0) { it.copy(railHeightCm = 400) }, ShinkansenCorridorProblem.PlateauBroken("tokyo"))
        assertEquals(emptyList<Any>(), plateau(0) { it.copy(railHeightCm = 401) }.problems())
        assertEquals(emptyList<Any>(), plateau(1) { it.copy(railHeightCm = 150) }.problems())
        assertFinds(plateau(1) { it.copy(railHeightCm = 151) }, ShinkansenCorridorProblem.PlateauBroken("shinagawa"))

        assertFinds(
            corridorChecker.copy(pending = corridorChecker.pending - ShinkansenCorridorPending("hakata", "layout")),
            ShinkansenCorridorProblem.PendingMissing("hakata|layout"),
        )
        assertFinds(
            corridorChecker.station("okayama") { it.copy(kmCertainty = ShinkansenCorridorCertainty.PENDING_VERIFICATION) },
            ShinkansenCorridorProblem.PendingMissing("okayama|km"),
        )
        assertFinds(
            corridorChecker.copy(pending = corridorChecker.pending.filter { it.scope != "portal-tokaido-central" }),
            ShinkansenCorridorProblem.PendingMissing("portal-tokaido-central|tunnelSectionID"),
        )
        assertFinds(
            corridorChecker.copy(pending = corridorChecker.pending + ShinkansenCorridorPending("tokyo", "layout")),
            ShinkansenCorridorProblem.PendingSettled("tokyo|layout"),
        )
    }

    // Decision 1484: the JSON

    /** JSON numbers by value (`5` and `5.0` alike), everything else as it is. */
    private fun normalized(value: Any?): Any? = when (value) {
        is StyleJsonNumber -> BigDecimal(value.text).stripTrailingZeros()
        is Map<*, *> -> value.mapValues { normalized(it.value) }
        is List<*> -> value.map(::normalized)
        else -> value
    }

    @Test
    fun theJSONMatchesTheSwiftTablesFieldByField() {
        val json = TokyoWave12TimetableDocument.decodeFromJson(timetableText)
        val kotlin = TokyoWave12TimetableSpec.document
        assertEquals(1484, json.decision)
        assertEquals(1, json.version)
        assertEquals("TOKYO-WAVE12-TIMETABLE-OPERATIONS-SPEC", json.task)
        assertEquals(json.basis, kotlin.basis)
        assertEquals(TOKYO_LINE_IDS, json.lines.map { it.lineID })
        assertEquals(TOKYO_LINE_IDS, kotlin.lines.map { it.lineID })
        for ((a, b) in json.lines.zip(kotlin.lines)) {
            assertEquals(a.lineID, a.topology, b.topology)
            assertEquals(a.lineID, a.headwayMilliMinutes, b.headwayMilliMinutes)
            assertEquals(a.lineID, a.patterns.map { it.id }, b.patterns.map { it.id })
            for ((p, q) in a.patterns.zip(b.patterns)) assertEquals(p.id, p, q)
        }
        assertEquals(json.loop, kotlin.loop)
        assertEquals(json.airport, kotlin.airport)
        assertEquals(json.shinkansen, kotlin.shinkansen)
        assertEquals(json.transfers, kotlin.transfers)
        assertEquals(json.pendingItems, kotlin.pendingItems)
        assertEquals(json, kotlin)
        // And the other way, key for key: the JSON holds nothing the port leaves out.
        assertEquals(normalized(StyleJson.parse(timetableText)), normalized(StyleJson.parse(kotlin.encodeToJson())))
    }

    @Test
    fun theTimetableAgreesWithDecision1478sWiring() {
        assertEquals(emptyList<TokyoWave12TimetableProblem>(), TokyoWave12TimetableSpec.validateAgainstWiringSpec())
        assertEquals(TokyoWave12TimetableWiring.LINES.map { it.id }, TokyoWave12TimetableSpec.LINES.map { it.lineID })
        val codes = TokyoWave12TimetableWiring.LINES.flatMap { line -> line.allStations.map { it.code } }.toSet()
        for ((timetable, wiring) in TokyoWave12TimetableSpec.LINES.zip(TokyoWave12TimetableWiring.LINES)) {
            assertEquals(wiring.id, wiring.topology.rawValue, timetable.topology)
            assertEquals(wiring.id, wiring.peakHeadwayMilliMinutes, timetable.headwayMilliMinutes.peak)
            assertEquals(wiring.id, wiring.offpeakHeadwayMilliMinutes, timetable.headwayMilliMinutes.offpeak)
            assertTrue(wiring.id, timetable.headwayMilliMinutes.lateNight >= wiring.offpeakHeadwayMilliMinutes)
            for (pattern in timetable.patterns) {
                assertTrue(pattern.id, codes.containsAll(pattern.stops))
                assertTrue(pattern.id, codes.containsAll(pattern.overtakeAt))
            }
        }
    }

    @Test
    fun servicePatternsByLine() {
        fun ids(line: String) = TokyoWave12TimetableSpec.servicePatterns(line).map { it.id }
        assertEquals(listOf("jreast:JY|outer", "jreast:JY|inner"), ids("jreast:JY"))
        assertEquals(listOf("keikyu:KK-airport|airportRapid", "keikyu:KK-airport|local"), ids("keikyu:KK-airport"))
        for (id in TOKYO_LINE_IDS) assertFalse(id, ids(id).isEmpty())
        assertTrue(ids("metro:F").isEmpty())
        assertEquals("快特", TokyoWave12TimetableSpec.pattern("keikyu:KK|kaitoku")?.jaName)
        assertNull(TokyoWave12TimetableSpec.pattern("keikyu:KK|tokkyu"))
    }

    @Test
    fun partsOfTheDayMapOntoGameCores() {
        assertEquals(
            listOf(TokyoWave12TimetableServicePeriod.MORNING_PEAK, TokyoWave12TimetableServicePeriod.EVENING_PEAK),
            TokyoWave12TimetablePeriod.PEAK.servicePeriods,
        )
        assertEquals(listOf(TokyoWave12TimetableServicePeriod.OFF_PEAK), TokyoWave12TimetablePeriod.OFFPEAK.servicePeriods)
        assertEquals(listOf(TokyoWave12TimetableServicePeriod.LATE_NIGHT), TokyoWave12TimetablePeriod.LATE_NIGHT.servicePeriods)
        for (period in TokyoWave12TimetableServicePeriod.entries) {
            assertTrue(period.rawValue, period in TokyoWave12TimetablePeriod.of(period).servicePeriods)
        }
        assertEquals(
            TokyoWave12TimetableServicePeriod.entries.toSet(),
            TokyoWave12TimetablePeriod.entries.flatMap { it.servicePeriods }.toSet(),
        )
    }

    // Decision 1484: the Yamanote Line

    @Test
    fun theYamanoteLineClosesBothWaysRound() {
        val loop = TokyoWave12TimetableSpec.LOOP
        val yamanote = TokyoWave12TimetableWiring.LINES.first()
        val codes = yamanote.stations.map { it.code }
        assertEquals(yamanote.id, loop.lineID)
        for (direction in TokyoWave12LoopDirection.entries) {
            val order = loop.order(direction)
            assertEquals(direction.rawValue, "JY24", order.first())
            assertEquals(direction.rawValue, "JY24", order.last())
            assertEquals(direction.rawValue, codes.size + 1, order.size)
            assertEquals(direction.rawValue, codes.toSet(), order.toSet())
        }
        // 内回り follows the station numbers up, 外回り down.
        assertEquals(listOf("JY24", "JY25", "JY26"), loop.counterClockwiseOrder.take(3))
        assertEquals(listOf("JY24", "JY23", "JY22"), loop.clockwiseOrder.take(3))
        assertEquals(loop.counterClockwiseOrder, loop.clockwiseOrder.reversed())
        assertEquals("外回り", loop.jaName(TokyoWave12LoopDirection.CLOCKWISE))
        assertEquals("内回り", loop.jaName(TokyoWave12LoopDirection.COUNTER_CLOCKWISE))
        assertEquals(listOf("JY24", "JY25", "JY13", "JY09"), loop.depotNodes.map { it.code })
        assertEquals(listOf("大崎", "品川", "池袋", "田端"), loop.depotNodes.map { it.jaName })
        // No track count is filled in before the map pack lays them.
        assertTrue(loop.depotNodes.all { it.sidingTracks == null })
        for (pattern in TokyoWave12TimetableSpec.servicePatterns(loop.lineID)) {
            val direction = checkNotNull(pattern.direction) { pattern.id }
            assertEquals(pattern.id, loop.order(direction).dropLast(1), pattern.stops)
            assertEquals(pattern.id, loop.circuitMinutes, pattern.planningRunMinutes)
            assertEquals(pattern.id, loop.circuitMinutes, pattern.roundTripMinutes)
            assertNull(pattern.id, pattern.minTurnaroundSeconds)
        }
    }

    @Test
    fun bothWaysRoundLeaveHalfAHeadwayApart() {
        val offsets = TokyoWave12TimetableSpec.LOOP.counterClockwiseOffsetSeconds
        for (period in TokyoWave12TimetablePeriod.entries) {
            val outer = TokyoWave12TimetableSpec.loopDispatchSchedule(TokyoWave12LoopDirection.CLOCKWISE, period)
            val inner = TokyoWave12TimetableSpec.loopDispatchSchedule(TokyoWave12LoopDirection.COUNTER_CLOCKWISE, period)
            assertFalse(period.rawValue, outer.isEmpty())
            assertEquals(period.rawValue, outer.size, inner.size)
            assertTrue(period.rawValue, outer.none { it in inner })
            for ((a, b) in outer.zip(inner)) assertEquals(period.rawValue, offsets[period], b - a)
            val gaps = outer.zipWithNext { a, b -> b - a }
            assertEquals(period.rawValue, 1, gaps.toSet().size)
            assertEquals(period.rawValue, 3_600, gaps.first() * outer.size)
            assertTrue(period.rawValue, (outer + inner).all { it in 0 until 3_600 })
        }
        assertEquals(
            (0 until 3_600 step 150).toList(),
            TokyoWave12TimetableSpec.loopDispatchSchedule(TokyoWave12LoopDirection.CLOCKWISE, TokyoWave12TimetablePeriod.PEAK),
        )
        assertEquals(
            listOf(75, 225, 375),
            TokyoWave12TimetableSpec
                .loopDispatchSchedule(TokyoWave12LoopDirection.COUNTER_CLOCKWISE, TokyoWave12TimetablePeriod.PEAK).take(3),
        )
        assertEquals(emptyList<Int>(), TokyoWave12TimetableSpec.dispatchSchedule(headwaySeconds = 0, offsetSeconds = 0))
        assertEquals(emptyList<Int>(), TokyoWave12TimetableSpec.dispatchSchedule(headwaySeconds = 600, offsetSeconds = 3_600))
        assertEquals(emptyList<Int>(), TokyoWave12TimetableSpec.dispatchSchedule(headwaySeconds = 600, offsetSeconds = -1))
    }

    // Decision 1484: stops and frequency

    @Test
    fun expressStopsAreStrictSubsetsInRouteOrder() {
        val checker = TokyoWave12TimetableChecker()
        var expresses = 0
        for (pattern in TokyoWave12TimetableSpec.LINES.flatMap { it.patterns }) {
            val route = checkNotNull(checker.route(pattern)) { pattern.id }
            val positions = pattern.stops.map { route.indexOf(it) }
            assertFalse(pattern.id, -1 in positions)
            assertEquals(pattern.id, positions.sorted(), positions)
            assertEquals(pattern.id, positions.size, positions.toSet().size)
            if (pattern.kind.stopsEverywhere) {
                assertEquals(pattern.id, route, pattern.stops)
            } else {
                expresses += 1
                assertTrue(pattern.id, route.containsAll(pattern.stops) && pattern.stops.size < route.size)
                assertEquals(pattern.id, route.first(), pattern.stops.first())
                assertEquals(pattern.id, route.last(), pattern.stops.last())
            }
        }
        assertEquals(4, expresses)
        assertEquals(
            listOf("KK00", "KK01", "KK16", "KK17"),
            TokyoWave12TimetableSpec.pattern("keikyu:KK-airport|airportRapid")?.stops,
        )
    }

    @Test
    fun trunkTrainsAddUpToTheLinesHeadway() {
        for (line in TokyoWave12TimetableSpec.LINES) {
            val trunk = line.patterns.filter { it.trunk }
            val streams = if (line.topology == "loop") {
                TokyoWave12LoopDirection.entries.map { direction -> trunk.filter { it.direction == direction } }
            } else {
                listOf(trunk)
            }
            for (period in TokyoWave12TimetablePeriod.entries) {
                val headway = checkNotNull(TokyoWave12TimetableSpec.wholeSeconds(line.headwayMilliMinutes[period])) { line.lineID }
                assertEquals(line.lineID, 0, 3_600 % headway)
                for (stream in streams) {
                    assertEquals("${line.lineID}|${period.rawValue}", 3_600 / headway, stream.sumOf { it.trainsPerHour(period) })
                }
            }
        }
    }

    // Decision 1484: trains in service

    @Test
    fun trainsInServiceAreWholeNumbersRoundedUp() {
        fun byMinutes(roundTrip: Int, headwayMilli: Int, turnaround: Int) =
            TokyoWave12TimetableSpec.requiredActiveConsistsByMinutes(roundTrip, headwayMilli, turnaround)
        fun bySeconds(roundTrip: Int, headway: Int, turnaround: Int) =
            TokyoWave12TimetableSpec.requiredActiveConsists(roundTrip, headway, turnaround)
        assertEquals(24, byMinutes(60, 2_500, 0))
        assertEquals(78, byMinutes(224, 3_000, 300))
        assertEquals(24, byMinutes(64, 3_000, 180))
        assertEquals(1, bySeconds(1, 3_600, 0))
        assertEquals(1, bySeconds(3_600, 3_600, 0))
        assertEquals(2, bySeconds(3_601, 3_600, 0))
        // 2.501 minutes is 150.06 seconds. (Swift's NaN case has no whole number.)
        assertNull(byMinutes(60, 2_501, 0))
        assertNull(byMinutes(60, 0, 0))
        assertNull(byMinutes(0, 5_000, 0))
        assertNull(byMinutes(60, 5_000, -1))
        assertEquals(150, TokyoWave12TimetableSpec.wholeSeconds(2_500))
        assertNull(TokyoWave12TimetableSpec.wholeSeconds(-2_500))
        assertEquals(86_400, TokyoWave12TimetableSpec.wholeSeconds(1_440_000))
        assertNull(TokyoWave12TimetableSpec.wholeSeconds(1_441_000))
        assertNull(TokyoWave12TimetableSpec.wholeSeconds(Int.MAX_VALUE))
        assertNull(bySeconds(86_401, 60, 0))
        assertNull(bySeconds(60, 86_401, 0))
        assertNull(bySeconds(60, 60, 86_401))
        assertEquals(259_200, bySeconds(86_400, 1, 86_400))
        var peak = 0
        for (pattern in TokyoWave12TimetableSpec.LINES.flatMap { it.patterns }) {
            for (period in TokyoWave12TimetablePeriod.entries) {
                val service = pattern.service(period) ?: continue
                val name = "${pattern.id}|${period.rawValue}"
                val cycle = pattern.roundTripMinutes * 60 + 2 * (pattern.minTurnaroundSeconds ?: 0)
                assertEquals(name, service.activeConsists, TokyoWave12TimetableSpec.requiredActiveConsists(pattern, period))
                // Rounded up: one train fewer could not keep the headway.
                assertTrue(name, service.activeConsists * service.headwaySeconds >= cycle)
                assertTrue(name, (service.activeConsists - 1) * service.headwaySeconds < cycle)
                if (period == TokyoWave12TimetablePeriod.PEAK) peak += service.activeConsists
            }
            if (pattern.direction == null) {
                assertTrue(pattern.id, (pattern.minTurnaroundSeconds ?: 0) >= TokyoWave12TimetableSpec.MINIMUM_TURNAROUND_SECONDS)
            }
        }
        assertEquals(392, peak)
        // A run far past a day is refused, not wrapped round into one.
        val long = checkNotNull(TokyoWave12TimetableSpec.pattern("metro:G|local")).copy(planningRunMinutes = 35_791_395)
        assertNull(TokyoWave12TimetableSpec.requiredActiveConsists(long, TokyoWave12TimetablePeriod.PEAK))
    }

    // Decision 1484: Haneda and the Shinkansen

    @Test
    fun theAirportLinesThroughTrains() {
        val airport = TokyoWave12TimetableSpec.AIRPORT
        val haneda = TokyoWave12TimetableHaneda
        assertEquals(haneda.AIRPORT_KEY, airport.airportKey)
        assertEquals(haneda.LINE, airport.lineID)
        assertEquals(haneda.HUB, airport.hub)
        assertEquals(listOf(haneda.TERMINAL_3, haneda.TERMINAL_1_AND_2), airport.terminals)
        assertEquals(TokyoWave12TimetableWiring.LINES.first { it.id == airport.lineID }.joins, airport.junction)
        val through = checkNotNull(TokyoWave12TimetableSpec.pattern(airport.throughPatterns.first()))
        assertEquals(TokyoWave12PatternKind.AIRPORT_THROUGH, through.kind)
        val route = checkNotNull(TokyoWave12TimetableChecker().route(through))
        assertTrue(TokyoWave12TimetableWiring.THROUGH_RUNS.any { it.node == route.first() && it.hub == airport.throughFromHub })
        assertTrue(airport.junction in route)
        assertEquals(haneda.TERMINAL_1_AND_2, route.last())
        for (window in airport.peakWindows) {
            val trains = TokyoWave12TimetableSpec.servicePatterns(airport.lineID)
                .filter { haneda.TERMINAL_1_AND_2 in it.stops }
                .sumOf { it.trainsPerHour(window.period) }
            assertTrue(window.id, trains >= window.minTrainsPerHour)
            assertTrue(window.id, window.fromMinute < window.toMinute)
        }
        assertEquals(TokyoWave12AirportDirection.entries.toSet(), airport.peakWindows.map { it.direction }.toSet())
    }

    @Test
    fun theShinkansenTurnsWithinTheCleaningBufferAndRunsWest() {
        val link = TokyoWave12TimetableSpec.SHINKANSEN
        assertEquals(720, link.cleaningTurnaroundSeconds)
        val tokyo = link.hubs.first { it.hub == "tokyo" }
        val shinagawa = link.hubs.first { it.hub == "shinagawa" }
        assertEquals(TokyoWave12ShinkansenRole.TERMINAL, tokyo.role)
        assertNull(tokyo.minDwellSeconds)
        assertEquals(TokyoWave12ShinkansenRole.THROUGH, shinagawa.role)
        assertEquals(60, shinagawa.minDwellSeconds)
        for (hub in link.hubs) {
            assertTrue(hub.hub, hub.minTurnaroundSeconds >= link.cleaningTurnaroundSeconds)
            assertTrue(hub.hub, hub.minTurnaroundSeconds >= TokyoWave12TimetableSpec.MINIMUM_TURNAROUND_SECONDS)
            assertEquals(hub.hub, TokyoWave12TimetableWiring.INTERCHANGES.first { it.id == hub.hub }.jaName, hub.jaName)
        }
        val portal = checkNotNull(ShinkansenCorridorBorderPortalCatalog.portal(link.portal))
        assertTrue(portal.connects(Map3DCorridorRegion.JP_TOKYO, Map3DCorridorRegion.JP_NAGOYA))
        assertTrue(link.system in portal.systemIDs)
        assertEquals(link.westboundRegion, portal.regionAcross(link.region))
        assertNull(portal.regionAcross(Map3DCorridorRegion.FUKUOKA))
        assertNull(portal.headingLeaving(Map3DCorridorRegion.FUKUOKA))
        assertEquals(listOf("tokyo", "shinagawa"), link.westboundCalls)
        val peak = TokyoWave12TimetablePeriod.PEAK
        assertEquals(3, TokyoWave12TimetableSpec.shinkansenPlatformsNeeded("tokyo", peak))
        assertEquals(1, TokyoWave12TimetableSpec.shinkansenPlatformsNeeded("shinagawa", peak))
        assertNull(TokyoWave12TimetableSpec.shinkansenPlatformsNeeded("shibuya", peak))
        // The corridor of decision 1480 and this link are one railway.
        assertEquals(ShinkansenCorridorLine.TOKAIDO.rawValue, link.system)
        assertEquals(link.westboundCalls, ShinkansenCorridorSpec.STATIONS.take(2).map { it.id })
        val headways = TokyoWave12TimetableSpec.tokaidoPortalHeadways()
        // In the order of the day, each part once, as GameCore's `PortalFlow` takes them.
        assertEquals(TokyoWave12TimetableServicePeriod.entries.toList(), headways.map { it.period })
        assertEquals(listOf(300L, 360L, 300L, 1_200L), headways.map { it.outboundHeadwaySeconds })
        assertEquals(headways.map { it.outboundHeadwaySeconds }, headways.map { it.inboundHeadwaySeconds })
        assertNull(TokyoWave12TimetablePortalHeadway.orNull(TokyoWave12TimetableServicePeriod.OFF_PEAK, -1L, 0L))
        assertNull(TokyoWave12TimetablePortalHeadway.orNull(TokyoWave12TimetableServicePeriod.OFF_PEAK, 0L, -1L))
    }

    // Decision 1484: walks

    @Test
    fun walksAreTheSameBothWays() {
        fun walk(hub: String, a: String, b: String) = TokyoWave12TimetableSpec.transferWalkSeconds(hub, a, b)
        for (row in TokyoWave12TimetableSpec.TRANSFERS) {
            val (a, b) = row.lines
            assertEquals(row.seconds, walk(row.hub, a, b))
            assertEquals(row.seconds, walk(row.hub, b, a))
            assertTrue("${row.hub}|$a~$b", row.seconds in TokyoWave12TimetableChecker.WALK_SECONDS)
        }
        assertNull(walk("tokyo", "jreast:JY", "jreast:JY"))
        assertNull(walk("shibuya", "jreast:JY", "metro:G"))
        assertEquals(240, walk("tokyo", "tokaidoshinkansen", "jreast:JY"))
        val checker = TokyoWave12TimetableChecker()
        assertEquals(7, checker.linesAtHub("tokyo").size)
        assertEquals(6, checker.linesAtHub("shinagawa").size)
        for (hub in listOf("tokyo", "shinagawa")) {
            val lines = checker.linesAtHub(hub)
            assertTrue(hub, "tokaidoshinkansen" in lines)
            for ((index, a) in lines.withIndex()) {
                for (b in lines.drop(index + 1)) assertNotNull("$hub|$a~$b", walk(hub, a, b))
            }
        }
        assertEquals(21 + 15, TokyoWave12TimetableSpec.TRANSFERS.size)
    }

    // Decision 1484: JSON and pending

    @Test
    fun theTablesRoundTripThroughJSON() {
        val document = TokyoWave12TimetableSpec.document
        assertEquals(document, TokyoWave12TimetableDocument.decodeFromJson(document.encodeToJson()))
        val local = checkNotNull(TokyoWave12TimetableSpec.pattern("metro:G|local"))
        assertNull(local.direction)
        assertNotNull(local.lateNight)
        // What cannot be read is refused, not guessed.
        fun refuses(from: String, to: String) {
            assertTrue(from, from in timetableText)
            assertThrows(IllegalArgumentException::class.java) {
                TokyoWave12TimetableDocument.decodeFromJson(timetableText.replaceFirst(from, to))
            }
        }
        refuses("\"topology\"", "\"topologie\"")
        refuses("\"clockwise\"", "\"widdershins\"")
        refuses("\"jp-tokyo\"", "\"jp-kanto\"")
        refuses("2.5", "2.5004")
    }

    @Test
    fun thePendingListOwesWhatNobodyHasMeasured() {
        val keys = TokyoWave12TimetableSpec.PENDING.map { "${it.scope}|${it.field}" }
        assertEquals(keys.size, keys.toSet().size)
        for (owed in listOf(
            "timetable|officialStationSeconds", "jreast:JY|depotTracks", "shinkansen|portalRun", "transfers|otherHubs",
            "airport:NRT|scope", "airport:HND|tokyoMonorail", "shinkansen:tokyo|minTurnaroundSeconds",
        )) {
            assertTrue(owed, owed in keys)
        }
        assertTrue(TokyoWave12TimetableSpec.PENDING.all { it.resolveWhen.isNotEmpty() })
    }

    // Decision 1484: the checker

    private val timetableChecker = TokyoWave12TimetableChecker()

    private fun edit(change: (TokyoWave12TimetableDocument) -> TokyoWave12TimetableDocument): TokyoWave12TimetableChecker =
        timetableChecker.copy(document = change(timetableChecker.document))

    private fun editPattern(id: String, change: (TokyoWave12ServicePattern) -> TokyoWave12ServicePattern): TokyoWave12TimetableChecker {
        checkNotNull(TokyoWave12TimetableSpec.pattern(id)) { id }
        return edit { document ->
            document.copy(
                lines = document.lines.map { line ->
                    line.copy(patterns = line.patterns.map { if (it.id == id) change(it) else it })
                },
            )
        }
    }

    private fun editLoop(change: (TokyoWave12LoopRule) -> TokyoWave12LoopRule) = edit { it.copy(loop = change(it.loop)) }
    private fun editAirport(change: (TokyoWave12AirportRule) -> TokyoWave12AirportRule) = edit { it.copy(airport = change(it.airport)) }
    private fun editShinkansen(change: (TokyoWave12ShinkansenLink) -> TokyoWave12ShinkansenLink) =
        edit { it.copy(shinkansen = change(it.shinkansen)) }

    /** The cases of the iOS test, then the branches it leaves out. */
    private fun timetableCases(): List<Pair<TokyoWave12TimetableProblem, TokyoWave12TimetableChecker>> {
        val chuo = TokyoWave12TimetableWiring.LINES.first { it.id == "jreast:JC" }.stations.map { it.code }
        return listOf(
            // An express that stops everywhere is not an express.
            TokyoWave12TimetableProblem.StopsNotSubset("jreast:JC|specialRapid") to
                editPattern("jreast:JC|specialRapid") { it.copy(stops = chuo) },
            TokyoWave12TimetableProblem.StopsOutOfOrder("keikyu:KK|kaitoku") to
                editPattern("keikyu:KK|kaitoku") { it.copy(stops = it.stops.swapped(1, 2)) },
            TokyoWave12TimetableProblem.StopsNotSubset("tokyu:TY|limitedExpress") to
                editPattern("tokyu:TY|limitedExpress") { it.copy(stops = it.stops.replaced(2) { "TY99" }) },
            TokyoWave12TimetableProblem.TurnaroundTooShort("metro:G|local") to
                editPattern("metro:G|local") { it.copy(minTurnaroundSeconds = 119) },
            TokyoWave12TimetableProblem.TurnaroundTooShort("jreast:JY|inner") to
                editPattern("jreast:JY|inner") { it.copy(minTurnaroundSeconds = 120) },
            TokyoWave12TimetableProblem.ConsistsMismatch("jreast:JK|local|peak") to
                editPattern("jreast:JK|local") { it.copy(peak = TokyoWave12PeriodService(180, 77)) },
            TokyoWave12TimetableProblem.FrequencyMismatch("keikyu:KK|offpeak") to
                editPattern("keikyu:KK|kaitoku") { it.copy(offpeak = TokyoWave12PeriodService(1_200, 3)) },
            TokyoWave12TimetableProblem.RouteBroken("metro:M|branchShuttle") to
                editPattern("metro:M|branchShuttle") { it.copy(segments = it.segments.replaced(0) { s -> s.copy(from = "M03") }) },
            TokyoWave12TimetableProblem.OffsetBroken("peak") to
                editLoop { it.copy(counterClockwiseOffsetSeconds = it.counterClockwiseOffsetSeconds.copy(peak = 0)) },
            TokyoWave12TimetableProblem.LoopBroken("clockwiseOrder") to
                editLoop { it.copy(clockwiseOrder = it.clockwiseOrder.dropLast(1)) },
            TokyoWave12TimetableProblem.LoopBroken("jaName") to editLoop { it.copy(clockwiseJaName = "内回り") },
            TokyoWave12TimetableProblem.DepotBroken("JY09") to
                editLoop { it.copy(depotNodes = it.depotNodes.replaced(3) { node -> node.copy(jaName = "駒込") }) },
            TokyoWave12TimetableProblem.HeadwayMismatch("metro:G|peak") to edit { document ->
                document.copy(
                    lines = document.lines.replaced(4) { it.copy(headwayMilliMinutes = it.headwayMilliMinutes.copy(peak = 2_250)) },
                )
            },
            // The wiring moves and the timetable has not followed.
            TokyoWave12TimetableProblem.HeadwayMismatch("metro:G|peak") to timetableChecker.copy(
                wiringLines = timetableChecker.wiringLines.map {
                    if (it.id == "metro:G") it.copy(peakHeadwayMilliMinutes = 2_500) else it
                },
            ),
            TokyoWave12TimetableProblem.LineMismatch("lines") to edit { it.copy(lines = it.lines.dropLast(1)) },
            TokyoWave12TimetableProblem.AirportBroken("junction") to editAirport { it.copy(junction = "KK10") },
            TokyoWave12TimetableProblem.AirportBroken("keikyu:KK-airport|airportRapid") to
                editPattern("keikyu:KK-airport|airportRapid") { it.copy(stops = it.stops - "KK16") },
            TokyoWave12TimetableProblem.AirportBroken("morningToAirport") to
                editAirport { it.copy(peakWindows = it.peakWindows.replaced(0) { w -> w.copy(minTrainsPerHour = 13) }) },
            TokyoWave12TimetableProblem.ShinkansenBroken("tokyo") to
                editShinkansen { it.copy(hubs = it.hubs.replaced(0) { hub -> hub.copy(minTurnaroundSeconds = 600) }) },
            TokyoWave12TimetableProblem.PortalBroken("portal-tokaido-east") to
                timetableChecker.copy(portals = timetableChecker.portals.filter { it.id != "portal-tokaido-east" }),
            TokyoWave12TimetableProblem.PortalBroken("portal-tokaido-central") to
                editShinkansen { it.copy(portal = "portal-tokaido-central") },
            TokyoWave12TimetableProblem.TransferBroken("tokyo|jreast:JK~jreast:JY") to edit { document ->
                val walk = document.transfers.first()
                document.copy(transfers = document.transfers + walk.copy(lines = walk.lines.reversed()))
            },
            TokyoWave12TimetableProblem.TransferBroken("shinagawa|jreast:JO~tokaidoshinkansen") to
                edit { it.copy(transfers = it.transfers.dropLast(1)) },
            TokyoWave12TimetableProblem.TransferBroken("tokyo|jreast:JY~metro:G") to
                edit { it.copy(transfers = it.transfers.replaced(0) { walk -> walk.copy(lines = listOf("jreast:JY", "metro:G")) }) },
            TokyoWave12TimetableProblem.PendingBroken("jreast:JY|depotTracks") to
                edit { document -> document.copy(pendingItems = document.pendingItems.filter { it.field != "depotTracks" }) },
            TokyoWave12TimetableProblem.Header("decision") to edit { it.copy(decision = 1478) },
            // Beyond the iOS cases.
            TokyoWave12TimetableProblem.Header("version") to edit { it.copy(version = 2) },
            TokyoWave12TimetableProblem.Header("task") to edit { it.copy(task = "") },
            TokyoWave12TimetableProblem.Header("basis") to edit { it.copy(basis = " ") },
            TokyoWave12TimetableProblem.LineMismatch("metro:G|topology") to
                edit { document -> document.copy(lines = document.lines.replaced(4) { it.copy(topology = "loop") }) },
            TokyoWave12TimetableProblem.HeadwayMismatch("metro:G|lateNight") to edit { document ->
                document.copy(
                    lines = document.lines.replaced(4) { it.copy(headwayMilliMinutes = it.headwayMilliMinutes.copy(lateNight = 60_000)) },
                )
            },
            TokyoWave12TimetableProblem.HeadwayMismatch("metro:G|local|peak") to
                editPattern("metro:G|local") { it.copy(peak = TokyoWave12PeriodService(0, 1)) },
            TokyoWave12TimetableProblem.PatternBroken("metro:G|local") to editPattern("metro:G|local") { it.copy(peak = null) },
            TokyoWave12TimetableProblem.PatternBroken("metro:G|local|planningRunMinutes") to
                editPattern("metro:G|local") { it.copy(planningRunMinutes = 0) },
            TokyoWave12TimetableProblem.PatternBroken("metro:G") to
                edit { document -> document.copy(lines = document.lines.replaced(4) { it.copy(patterns = emptyList()) }) },
            TokyoWave12TimetableProblem.StopsNotSubset("keikyu:KK|kaitoku|overtakeAt") to
                editPattern("keikyu:KK|kaitoku") { it.copy(overtakeAt = listOf("KK00")) },
            // The Airport Line's second segment must leave where the first ends.
            TokyoWave12TimetableProblem.RouteBroken("keikyu:KK-airport|airportRapid") to
                editPattern("keikyu:KK-airport|airportRapid") { it.copy(segments = it.segments.replaced(0) { s -> s.copy(to = "KK10") }) },
            TokyoWave12TimetableProblem.LoopBroken("metro:G") to editLoop { it.copy(lineID = "metro:G") },
            TokyoWave12TimetableProblem.LoopBroken("JY99") to editLoop { it.copy(referenceStation = "JY99") },
            TokyoWave12TimetableProblem.LoopBroken("clockwise") to
                editPattern("jreast:JY|outer") { it.copy(direction = TokyoWave12LoopDirection.COUNTER_CLOCKWISE) },
            TokyoWave12TimetableProblem.LoopBroken("jreast:JY|outer|circuitMinutes") to editLoop { it.copy(circuitMinutes = 61) },
            TokyoWave12TimetableProblem.DepotBroken("JY24") to
                editLoop { it.copy(depotNodes = it.depotNodes.replaced(0) { node -> node.copy(role = "stabling") }) },
            TokyoWave12TimetableProblem.DepotBroken("JY25") to
                editLoop { it.copy(depotNodes = it.depotNodes.replaced(1) { node -> node.copy(sidingTracks = 0) }) },
            TokyoWave12TimetableProblem.AirportBroken("keikyu:KK") to editAirport { it.copy(lineID = "keikyu:KK") },
            TokyoWave12TimetableProblem.AirportBroken("airportKey") to editAirport { it.copy(airportKey = "nrt") },
            TokyoWave12TimetableProblem.AirportBroken("hub") to editAirport { it.copy(hub = "tokyo") },
            TokyoWave12TimetableProblem.AirportBroken("terminals") to editAirport { it.copy(terminals = it.terminals.reversed()) },
            TokyoWave12TimetableProblem.AirportBroken("throughPatterns") to editAirport { it.copy(throughPatterns = emptyList()) },
            TokyoWave12TimetableProblem.AirportBroken("peakWindows") to
                editAirport { it.copy(peakWindows = it.peakWindows.take(1)) },
            TokyoWave12TimetableProblem.AirportBroken("keikyu:KK-airport|airportRapid") to
                timetableChecker.copy(throughRuns = emptyList()),
            TokyoWave12TimetableProblem.ShinkansenBroken("westboundCalls") to
                editShinkansen { it.copy(westboundCalls = it.westboundCalls.reversed()) },
            TokyoWave12TimetableProblem.ShinkansenBroken("cleaningTurnaroundSeconds") to
                editShinkansen { it.copy(cleaningTurnaroundSeconds = 119) },
            TokyoWave12TimetableProblem.ShinkansenBroken("shinagawa") to
                editShinkansen { it.copy(hubs = it.hubs.replaced(1) { hub -> hub.copy(minDwellSeconds = null) }) },
            TokyoWave12TimetableProblem.ShinkansenBroken("portalHeadwaySeconds") to
                editShinkansen { it.copy(portalHeadwaySeconds = it.portalHeadwaySeconds.copy(peak = 420)) },
            TokyoWave12TimetableProblem.TransferBroken("tokyo|jreast:JY~jreast:JK") to
                edit { it.copy(transfers = it.transfers.replaced(0) { walk -> walk.copy(seconds = 901) }) },
            TokyoWave12TimetableProblem.TransferBroken("tokyo|jreast:JY") to
                edit { it.copy(transfers = it.transfers + TokyoWave12TransferWalk("tokyo", listOf("jreast:JY"), 60)) },
            TokyoWave12TimetableProblem.PendingBroken("metro:M|branchThrough") to edit { document ->
                document.copy(
                    pendingItems = document.pendingItems.map { if (it.field == "branchThrough") it.copy(resolveWhen = " ") else it },
                )
            },
        )
    }

    @Test
    fun theCheckerCatchesBrokenTables() {
        assertEquals(emptyList<TokyoWave12TimetableProblem>(), timetableChecker.problems())
        for ((expected, checker) in timetableCases()) {
            val found = checker.problems()
            assertTrue("$expected not in $found", expected in found)
            assertEquals("each problem once", found.distinct(), found)
        }
        // Every kind of problem is among the cases.
        assertEquals(
            TokyoWave12TimetableProblem::class.java.declaredClasses.map { it.simpleName }.toSet(),
            timetableCases().map { it.first.javaClass.simpleName }.toSet(),
        )
    }

    // Drift locks

    /** Without comments and white space: only a change of code moves the digest. */
    private fun digest(swift: String): String {
        val code = swift.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in code.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        return hash.toString(16).padStart(16, '0')
    }

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        // The published FNV-1a 64-bit value of "a", so the digests are what they say.
        assertEquals("af63dc4c8601ec8c", digest("a // comment"))
        val again = "changed: port the change to Kotlin, then lock the new digest"
        assertEquals("$CORRIDOR_SWIFT $again", CORRIDOR_SWIFT_DIGEST, digest(corridorSwift))
        assertEquals("$TIMETABLE_SWIFT $again", TIMETABLE_SWIFT_DIGEST, digest(timetableSwift))
    }

    @Test
    fun everyIosTestIsHereByItsName() {
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name.lowercase(Locale.ROOT) }
        val tests = mapOf(
            "Tests/GamePresentationTests/ShinkansenCorridorTests.swift" to 17,
            "Tests/GamePresentationStandaloneTests/TokyoWave12TimetableTests.swift" to 15,
        )
        for ((path, count) in tests) {
            val ios = matches("""func test(\w+)\(""", repositoryText(path)).map { it.first().lowercase(Locale.ROOT) }
            assertEquals(path, count, ios.size)
            assertEquals(path, emptyList<String>(), ios.filter { it !in here })
        }
    }

    /** The body of a top-level Swift type. */
    private fun swiftBody(source: String, declaration: String): String {
        val start = Regex("(?m)^(public )?$declaration\\b[^\\n]*\\{\\n").find(source) ?: error("No $declaration")
        return source.substring(start.range.last + 1).substringBefore("\n}")
    }

    private fun swiftCases(source: String, name: String): List<String> =
        matches("""(?m)^    case (\w+)(?: = "([^"]+)")?$""", swiftBody(source, "enum $name")).map { (case, raw) -> raw.ifEmpty { case } }

    @Test
    fun enumsHaveTheSwiftCasesInOrder() {
        val corridor = mapOf(
            "ShinkansenCorridorLine" to ShinkansenCorridorLine.entries.map { it.rawValue },
            "ShinkansenCorridorCertainty" to ShinkansenCorridorCertainty.entries.map { it.rawValue },
            "ShinkansenStationLayoutClass" to ShinkansenStationLayoutClass.entries.map { it.rawValue },
            "ShinkansenStationBuilding" to ShinkansenStationBuilding.entries.map { it.rawValue },
            "ShinkansenCorridorDirection" to ShinkansenCorridorDirection.entries.map { it.rawValue },
            "ShinkansenServiceType" to ShinkansenServiceType.entries.map { it.rawValue },
        )
        val timetable = mapOf(
            "TokyoWave12TimetablePeriod" to TokyoWave12TimetablePeriod.entries.map { it.rawValue },
            "TokyoWave12LoopDirection" to TokyoWave12LoopDirection.entries.map { it.rawValue },
            "TokyoWave12PatternKind" to TokyoWave12PatternKind.entries.map { it.rawValue },
            "TokyoWave12AirportDirection" to TokyoWave12AirportDirection.entries.map { it.rawValue },
            "TokyoWave12ShinkansenRole" to TokyoWave12ShinkansenRole.entries.map { it.rawValue },
        )
        for ((source, enums) in listOf(corridorSwift to corridor, timetableSwift to timetable)) {
            assertEquals(matches("""(?m)^enum (\w+): String\b""", source).map { it.first() }, enums.keys.toList())
            for ((name, raws) in enums) assertEquals(name, swiftCases(source, name), raws)
        }
        assertEquals(swiftCases(contractsSwift, "ServicePeriod"), TokyoWave12TimetableServicePeriod.entries.map { it.rawValue })
        assertEquals(swiftCases(wiringSwift, "TokyoWave12Topology"), TokyoWave12TimetableTopology.entries.map { it.rawValue })
        for ((source, kotlin) in listOf(
            corridorSwift to ShinkansenCorridorProblem::class.java,
            timetableSwift to TokyoWave12TimetableProblem::class.java,
        )) {
            val cases = matches("""(?m)^    case (\w+)\(String\)$""", swiftBody(source, "enum ${kotlin.simpleName}"))
            assertEquals(
                cases.map { (name) -> name.replaceFirstChar(Char::uppercase) }.toSet(),
                kotlin.declaredClasses.map { it.simpleName }.toSet(),
            )
        }
    }

    @Test
    fun structsHaveTheSwiftFieldsInOrder() {
        val corridor = listOf(
            ShinkansenPlatformLayout::class.java, ShinkansenCorridorLineStop::class.java,
            ShinkansenCorridorSpecStation::class.java, ShinkansenCorridorPortal::class.java,
            ShinkansenFormation::class.java, ShinkansenServiceSegment::class.java,
            ShinkansenKyushuContinuation::class.java, ShinkansenServiceRule::class.java,
            ShinkansenCorridorPlateauStation::class.java, ShinkansenCorridorPending::class.java,
            ShinkansenCorridorChecker::class.java,
        )
        val timetable = listOf(
            TokyoWave12LineHeadways::class.java, TokyoWave12PeriodSeconds::class.java,
            TokyoWave12RouteSegment::class.java, TokyoWave12PeriodService::class.java,
            TokyoWave12ServicePattern::class.java, TokyoWave12LineTimetable::class.java,
            TokyoWave12DepotNode::class.java, TokyoWave12LoopRule::class.java,
            TokyoWave12AirportWindow::class.java, TokyoWave12AirportRule::class.java,
            TokyoWave12ShinkansenHub::class.java, TokyoWave12ShinkansenLink::class.java,
            TokyoWave12TransferWalk::class.java, TokyoWave12TimetablePending::class.java,
            TokyoWave12TimetableDocument::class.java, TokyoWave12TimetableChecker::class.java,
        )
        // The two names that differ: one was taken, one says its unit.
        val typeNames = mapOf("ShinkansenCorridorSpecStation" to "ShinkansenCorridorStation")
        val fieldNames = mapOf("headwayMilliMinutes" to "headwayMinutes")
        for ((source, types) in listOf(corridorSwift to corridor, timetableSwift to timetable)) {
            val names = types.map { typeNames[it.simpleName] ?: it.simpleName }
            assertEquals(matches("""(?m)^struct (\w+)\b""", source).map { it.first() }, names)
            for ((type, name) in types.zip(names)) {
                val swift = matches("""(?m)^    var (\w+): [^{\n]+$""", swiftBody(source, "struct $name")).map { it.first() }
                val kotlin = type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                    .map { fieldNames[it.name] ?: it.name }
                assertEquals(name, swift, kotlin)
            }
        }
    }

    @Test
    fun portalsAreGameCoresCatalog() {
        val body = contractsSwift.substringAfter("static let japan: [BorderPortalSpec] = [").substringBefore("\n    ]")
        val rows = matches(
            """portal\("([^"]+)", \.(\w+), \.(\w+), ([\d_]+), ([\d_]+), heading: (\d+),\s*\[([^\]]+)\], tunnel: (nil|"[^"]+"), kmh: (\d+)\)""",
            body,
        )
        val regions = matches("""(?m)^    case (\w+)(?: = "([^"]+)")?$""", swiftBody(contractsSwift, "enum RegionID"))
            .associate { (case, raw) -> case to checkNotNull(shinkansenRegionFromRaw(raw.ifEmpty { case })) }
        val swift = rows.map { row ->
            ShinkansenCorridorBorderPortal(
                id = row[0],
                fromRegion = regions.getValue(row[1]),
                toRegion = regions.getValue(row[2]),
                position = ShinkansenCorridorGeoAnchor(row[3].replace("_", "").toLong(), row[4].replace("_", "").toLong()),
                headingDegrees = row[5].toInt(),
                systemIDs = row[6].split(", ").map { it.trim('"') },
                tunnelSectionID = row[7].trim('"').takeIf { it != "nil" },
                handoverSpeedLimitKmh = row[8].toInt(),
            )
        }
        assertEquals(5, swift.size)
        assertEquals(swift, ShinkansenCorridorBorderPortalCatalog.ALL)
        assertTrue("static var all: [BorderPortalSpec] { japan }" in contractsSwift)
        // The snapshot decision 2110 keeps for the depots says the same.
        assertEquals(
            ShinkansenBorderPortalCatalog.ALL,
            ShinkansenCorridorBorderPortalCatalog.ALL.map {
                ShinkansenBorderPortalSpec(it.id, it.fromRegion, it.toRegion, it.systemIDs, it.handoverSpeedLimitKmh)
            },
        )
    }

    @Test
    fun placesAreInGameCoresRange() {
        val swift = repositoryText("Sources/GameCore/World/GeoAnchor.swift")
        fun limit(name: String) = matches("""static let $name: Int64 = ([\d_]+)""", swift).first().first().replace("_", "").toLong()
        assertEquals(limit("maximumLatitude"), ShinkansenCorridorGeoAnchor.MAXIMUM_LATITUDE)
        assertEquals(limit("longitudeLimit"), ShinkansenCorridorGeoAnchor.LONGITUDE_LIMIT)
        assertNotNull(ShinkansenCorridorGeoAnchor.orNull(900_000_000L, -1_800_000_000L))
        assertNull(ShinkansenCorridorGeoAnchor.orNull(900_000_001L, 0L))
        assertNull(ShinkansenCorridorGeoAnchor.orNull(0L, 1_800_000_000L))
        assertThrows(IllegalArgumentException::class.java) { ShinkansenCorridorGeoAnchor(0L, -1_800_000_001L) }
    }

    @Test
    fun wiringIsDecision1478s() {
        fun milli(minutes: String) = BigDecimal(minutes).movePointRight(3).intValueExact()
        val order = matches("""static let lines = \[([^\]]+)\]""", wiringSwift).first().first().split(", ")
        val station = """\.init\("([^"]+)", "([^"]+)", """"
        val swift = order.map { name ->
            val body = wiringSwift.substringAfter("static let $name = TokyoWave12Line(").substringBefore("\n    )\n")
            val main = body.substringBefore("\n        ],")
            val rest = body.substringAfter("\n        ],")
            val branch = if ("branch: [" in rest) rest.substringBefore("\n        ],") else ""
            fun stations(text: String) = matches(station, text).map { (code, ja) -> TokyoWave12TimetableWiringStation(code, ja) }
            val (peak, offpeak) = matches("""peakHeadwayMinutes: ([\d.]+), offpeakHeadwayMinutes: ([\d.]+)""", rest).first()
            TokyoWave12TimetableWiringLine(
                id = matches("""id: "([^"]+)"""", main).first().first(),
                topology = TokyoWave12TimetableTopology.valueOf(matches("""topology: \.(\w+)""", main).first().first().uppercase(Locale.ROOT)),
                stations = stations(main),
                branch = stations(branch),
                joins = matches("""(?m)^        joins: "(\w+)"""", rest).firstOrNull()?.first(),
                peakHeadwayMilliMinutes = milli(peak),
                offpeakHeadwayMilliMinutes = milli(offpeak),
            )
        }
        assertEquals(swift, TokyoWave12TimetableWiring.LINES)
        assertEquals(11, swift.size)
        // `TokyoWave12WiringSpec.expectedRows`.
        assertEquals(238, swift.sumOf { it.allStations.size })
        assertEquals(
            matches("""\.init\(id: "([^"]+)", jaName: "([^"]+)", members: \[([^\]]+)\]\)""", wiringSwift)
                .map { (id, ja, members) -> TokyoWave12TimetableInterchange(id, ja, members.split(", ").map { it.trim('"') }) },
            TokyoWave12TimetableWiring.INTERCHANGES,
        )
        assertEquals(
            matches("""\.init\(node: "([^"]+)", peer: "([^"]+)", hub: "([^"]+)"\)""", wiringSwift)
                .map { (node, peer, hub) -> TokyoWave12TimetableThroughRun(node, peer, hub) },
            TokyoWave12TimetableWiring.THROUGH_RUNS,
        )
        val haneda = matches("""static let (\w+) = "([^"]+)"""", swiftBody(wiringSwift, "enum TokyoWave12Haneda"))
            .associate { (name, value) -> name to value }
        assertEquals(
            mapOf(
                "airportKey" to TokyoWave12TimetableHaneda.AIRPORT_KEY,
                "line" to TokyoWave12TimetableHaneda.LINE,
                "hub" to TokyoWave12TimetableHaneda.HUB,
                "terminal1And2" to TokyoWave12TimetableHaneda.TERMINAL_1_AND_2,
                "terminal3" to TokyoWave12TimetableHaneda.TERMINAL_3,
            ),
            haneda,
        )
    }

    @Test
    fun checkerLimitsAreSwifts() {
        assertTrue("static let walkSeconds = 30...900" in timetableSwift)
        assertEquals(30..900, TokyoWave12TimetableChecker.WALK_SECONDS)
        assertTrue("static let longestHeadwayMinutes = 30.0" in timetableSwift)
        assertEquals(30_000, TokyoWave12TimetableChecker.LONGEST_HEADWAY_MILLI_MINUTES)
        assertTrue("static let minimumTurnaroundSeconds = 120" in timetableSwift)
        assertEquals(120, TokyoWave12TimetableSpec.MINIMUM_TURNAROUND_SECONDS)
        assertTrue("static let secondsPerHour = 3_600" in timetableSwift)
        assertEquals(3_600, TokyoWave12TimetableSpec.SECONDS_PER_HOUR)
    }

    @Test
    fun kotlinSpecsAreWholeNumbersAndPlainKotlin() {
        for (file in listOf("ShinkansenCorridorSpec.kt", "TokyoWave12TimetableSpec.kt")) {
            val code = StringsAndWiringTestSources.source(file).replace(Regex("""(?s)/\*.*?\*/"""), "").replace(Regex("//.*"), "")
            assertFalse(file, Regex("""\b(Double|Float|toDouble|toFloat)\b|\b\d+\.\d+\b""").containsMatchIn(code.replace(Regex("\"[^\"]*\""), "")))
            assertFalse(file, Regex("""\b(android|androidx|org\.json)\.""").containsMatchIn(code))
        }
    }

    private companion object {
        const val CORRIDOR_SWIFT = "Sources/GamePresentation/ShinkansenCorridorSpec.swift"
        const val TIMETABLE_SWIFT = "Sources/GamePresentation/TokyoWave12TimetableSpec.swift"
        const val CORRIDOR_SWIFT_DIGEST = "05fd5f95c0c87614"
        const val TIMETABLE_SWIFT_DIGEST = "4817db09b44834fd"

        val TOKYO_LINE_IDS = listOf(
            "jreast:JY", "jreast:JK", "jreast:JC", "jreast:JT", "metro:G", "metro:M", "toei:A", "keikyu:KK",
            "keikyu:KK-airport", "jreast:JO", "tokyu:TY",
        )
    }
}
