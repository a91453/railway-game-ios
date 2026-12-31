package io.github.a91453.railwaygame

import java.lang.reflect.Modifier
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2115: [NagoyaWave1WiringSpec] and [NagoyaWave1WiringChecker], the
 * Android copy of iOS's decision 1476.
 *
 * Part 1 mirrors every test of
 * `Tests/GamePresentationStandaloneTests/NagoyaWave1WiringTests.swift`, reading
 * the same two JSON files (`tools/nagoya-map/nagoya_wave1_spec.json` and
 * `nagoya_wave1_readiness.json`) row by row. Part 2 reads the Swift source and
 * holds every table, constant, enum and struct to it. Part 3 breaks the spec on
 * purpose until the checker has found every kind of problem it knows.
 */
class NagoyaWave1WiringSpecTest {
    private val lineIDs = listOf("meitetsu:TA", "jrcentral:CA", "jrcentral:CF", "kintetsu:E", "nagoyasubway:H", "nagoyasubway:M", "aonami:AN")
    private val contract = NagoyaWave1Sources.json("tools/nagoya-map/nagoya_wave1_spec.json")
    private val readiness = NagoyaWave1Sources.json("tools/nagoya-map/nagoya_wave1_readiness.json")
    private val swift = NagoyaWave1Sources.text("Sources/GamePresentation/NagoyaWave1WiringSpec.swift")
    private val specStations = NagoyaWave1WiringSpec.lines.flatMap { it.stations }

    /** The checker as iOS runs it, held against the announcer's own table. */
    private val checker = NagoyaWave1WiringChecker(announcerJapanese = NagoyaWave1Sources.announcerJapanese)

    // region Part 1: the iOS tests. Lines

    private fun jsonPoint(node: NagoyaWave1Json) = NagoyaWave1Airport.Point(node["lat"].double, node["lon"].double)

    private fun jsonStation(node: NagoyaWave1Json) = NagoyaWave1Station(
        code = node["code"].text, zhName = node["zh"].text, jaName = node["ja"].text, enName = node["en"].text,
        hiraganaReading = node["kana"].text,
        ttsRisk = when {
            node["hardReading"].boolOrNull == true -> NagoyaWave1TTSRisk.HIGH
            listOf("note", "zhAlt", "enAlt").any { node[it].textOrNull != null } -> NagoyaWave1TTSRisk.MEDIUM
            else -> NagoyaWave1TTSRisk.LOW
        },
        hub = node["hub"].textOrNull, hardReading = node["hardReading"].boolOrNull ?: false,
        zhAlt = node["zhAlt"].textOrNull, enAlt = node["enAlt"].textOrNull, note = node["note"].textOrNull,
    )

    private fun jsonLine(node: NagoyaWave1Json): NagoyaWave1Line {
        val id = node["id"].text
        val service = node["service"]
        val traction = readiness["traction"]["lines"][id]["class"].text
        return NagoyaWave1Line(
            id = id, operatorJA = node["operatorJA"].text, zhName = node["nameZH"].text, enName = node["nameEN"].text, jaName = node["nameJA"].text,
            topology = when (node["topology"].text) {
                "linear" -> NagoyaWave1Topology.Linear(node["termini"].texts)
                "loop" -> NagoyaWave1Topology.Loop(node["loop"]["totalStations"].int, node["loop"]["closingVia"].texts, node["loop"]["closesAt"].text)
                else -> error(node["topology"].text)
            },
            lengthKm = node["lengthKm"].double,
            service = NagoyaWave1Service(
                service["peakTph"].int, service["peakHeadwayMin"].double, service["offpeakTph"].int, service["offpeakHeadwayMin"].double,
            ),
            gameServices = node["gameServices"].texts,
            rollingStock = node["rollingStock"].items.map { car ->
                NagoyaWave1RollingStock(car["series"].text, car["use"].text, car["cars"].items.map { it.int }, car["maxKmh"].intOrNull)
            },
            traction = NagoyaWave1Traction.entries.single { it.rawValue == traction },
            stations = contract["stations"].items.filter { it["line"].text == id }.map(::jsonStation),
        )
    }

    @Test
    fun theSevenLinesMatchTheContract() {
        assertEquals(1, contract["version"].int)
        assertEquals(1405, contract["decision"].int)
        val lines = contract["lines"].items
        assertEquals(lineIDs, lines.map { it["id"].text })
        assertEquals(lineIDs, NagoyaWave1WiringSpec.lines.map { it.id })
        for ((json, line) in lines.zip(NagoyaWave1WiringSpec.lines)) {
            assertEquals(line.id, jsonLine(json), line)
            assertEquals(line.id, "planned", json["status"].text)
            assertEquals(line.id, json["stations"].texts, line.stations.map { it.code })
        }
    }

    @Test
    fun theMeijoLineClosesRoundItsLoop() {
        val meijo = NagoyaWave1WiringSpec.meijo
        assertEquals("M01", meijo.loopOrder.first())
        assertEquals("M01", meijo.loopOrder.last())
        assertEquals(listOf("M24", "M25", "M26", "M27", "M28", "M01"), meijo.loopOrder.takeLast(6))
        assertEquals(listOf("M01", "M05", "M12", "M17"), meijo.stations.filter { it.hub != null }.map { it.code })
        assertEquals(listOf("nagoyasubway:M"), NagoyaWave1WiringSpec.lines.filter { it.topology is NagoyaWave1Topology.Loop }.map { it.id })
    }

    // Stations

    @Test
    fun theEightyStationsMatchTheContractRowByRow() {
        val rows = NagoyaWave1WiringSpec.lines.flatMap { line -> line.stations.map { line to it } }
        val json = contract["stations"].items
        assertEquals(80, json.size)
        assertEquals(json.size, rows.size)
        for ((node, row) in json.zip(rows)) {
            val (line, station) = row
            val at = line.row(station)
            assertEquals(at, node["line"].text, line.id)
            assertEquals(at, jsonStation(node), station)
            assertEquals(at, station.derivedRisk, station.ttsRisk)
        }
    }

    @Test
    fun countsAndRisks() {
        assertEquals(NagoyaWave1WiringSpec.EXPECTED_ROWS, specStations.size)
        assertEquals(listOf(12, 12, 11, 11, 14, 12, 8), NagoyaWave1WiringSpec.lines.map { it.stations.size })
        assertEquals(15, specStations.count { it.ttsRisk == NagoyaWave1TTSRisk.HIGH })
        assertEquals(7, specStations.count { it.ttsRisk == NagoyaWave1TTSRisk.MEDIUM })
        val keys = NagoyaWave1Voice.keys
        assertEquals(70, keys.size)
        assertEquals("Japanese and English, one take each", 140, keys.size * 2)
        for (risk in NagoyaWave1TTSRisk.entries) {
            assertEquals(risk.rawValue, NagoyaWave1WiringSpec.expectedRiskCounts[risk], keys.count { it.risk == risk })
        }
    }

    @Test
    fun renamesAreMarked() {
        val byCode = specStations.associateBy { it.code }
        assertEquals(80, byCode.size)
        assertEquals(listOf("M07", "AN07"), NagoyaWave1WiringSpec.renames.map { it.code })
        assertEquals("名古屋城", byCode["M07"]?.jaName)
        assertEquals("Nagoyajo", byCode["M07"]?.enAlt)
        assertEquals(NagoyaWave1TTSRisk.MEDIUM, byCode["M07"]?.ttsRisk)
        assertEquals("港北", byCode["AN07"]?.jaName)
        assertEquals(NagoyaWave1TTSRisk.MEDIUM, byCode["AN07"]?.ttsRisk)
        for (rename in NagoyaWave1WiringSpec.renames) {
            val note = byCode[rename.code]?.note.orEmpty()
            assertTrue(rename.code, rename.former in note && rename.since in note)
        }
    }

    // Voice

    /** Decision 1472's ledger, rebuilt from the JSON as its Python builds it. */
    @Test
    fun voiceKeysMatchTheReadinessLedger() {
        fun risk(node: NagoyaWave1Json) = when {
            node["hardReading"].boolOrNull == true -> "高"
            node["note"].textOrNull != null || node["zhAlt"].textOrNull != null || node["enAlt"].textOrNull != null -> "中"
            else -> "低"
        }
        val order = ArrayList<String>()
        val groups = HashMap<String, MutableList<NagoyaWave1Json>>()
        for (node in contract["stations"].items) {
            val ja = node["ja"].text
            if (ja !in groups) order.add(ja)
            groups.getOrPut(ja) { ArrayList() }.add(node)
        }
        val rank = listOf("高", "中", "低")
        val keys = NagoyaWave1Voice.keys
        assertEquals(order, keys.map { it.jaName })
        for ((ja, key) in order.zip(keys)) {
            val group = groups.getValue(ja)
            val first = group.first()
            assertEquals(ja, first["zh"].text, key.zhKey)
            assertEquals(ja, first["en"].text, key.enName)
            assertEquals(ja, first["kana"].text, key.hiraganaReading)
            assertEquals(ja, first["hub"].textOrNull, key.hub)
            assertEquals(ja, group.map { it["code"].text }, key.codes)
            assertEquals(ja, group.map(::risk).minBy(rank::indexOf), key.risk.rawValue)
            assertEquals(ja, if (key.risk == NagoyaWave1TTSRisk.LOW) ja else first["kana"].text, key.writtenTextJa)
        }
        for (station in specStations) {
            assertEquals(station.code, if (station.ttsRisk == NagoyaWave1TTSRisk.LOW) station.jaName else station.hiraganaReading, station.writtenTextJa)
        }
        // The ten merged rows: Nagoya on four lines, Kanayama on four, Sakae,
        // Ozone, Chikusa and Motoyama on two.
        assertEquals(
            listOf(
                listOf("NH34", "CA66", "CF01", "M01"), listOf("CA68", "CF00", "H08", "AN01"), listOf("CF03", "H12"), listOf("CF04", "M12"),
                listOf("H10", "M05"), listOf("H16", "M17"),
            ),
            keys.filter { it.codes.size > 1 }.map { it.codes },
        )
    }

    @Test
    fun theFifteenHardReadings() {
        val hard = contract["stations"].items.filter { it["hardReading"].boolOrNull == true }
        assertEquals(hard.map { NagoyaWave1HardReading(it["ja"].text, it["kana"].text) }, NagoyaWave1Voice.hardReadings)
        assertEquals(
            setOf("稲永", "蒲郡", "大府", "鶴舞", "勝川", "神領", "近鉄富田", "白子", "高畑", "上社", "上前津", "八事", "新瑞橋", "聚楽園", "常滑"),
            NagoyaWave1Voice.hardReadings.map { it.jaName }.toSet(),
        )
        val table = NagoyaWave1Voice.japanese
        val samples = mapOf(
            "鶴舞" to "つるまい", "勝川" to "かちがわ", "八事" to "やごと", "新瑞橋" to "あらたまばし", "稲永" to "いなえい", "稻永" to "いなえい",
            "白子" to "しろこ", "上社" to "かみやしろ", "聚楽園" to "しゅうらくえん", "聚樂園" to "しゅうらくえん", "名古屋城" to "なごやじょう",
        )
        for ((name, reading) in samples) assertEquals(name, reading, table[name])
        for ((name, reading) in table) {
            assertTrue(name, NagoyaWave1Voice.isHiragana(reading))
            assertNull("$name reads as another key", table[reading])
        }
        assertNull("a low-risk name is read as written", table["名古屋"])
        assertEquals("ささしまらいぶ", NagoyaWave1Voice.hiragana("ささしまライブ"))
    }

    /**
     * The announcer's tables serve every map: where one already reads a Nagoya
     * name, it reads it the Nagoya way.
     */
    @Test
    fun readingsAgreeWithTheAnnouncer() {
        // The table is read from the Swift, so make sure it is there.
        assertEquals("こくら", NagoyaWave1Sources.announcerJapanese("小倉"))
        assertEquals("ひめじま", NagoyaWave1Sources.announcerJapanese("姬島"))
        for ((name, reading) in NagoyaWave1Voice.japanese) {
            val spoken = NagoyaWave1Sources.announcerJapanese(name)
            if (spoken != name) assertEquals(name, reading, spoken)
        }
    }

    // Interchanges

    @Test
    fun theNineInterchangesMatchTheContract() {
        val hubs = NagoyaWave1Interchange.wave1
        assertEquals(9, hubs.size)
        assertEquals(contract["interchanges"].keys, hubs.map { it.id }.toSet())
        for (hub in hubs) {
            val json = contract["interchanges"][hub.id]
            val expected = NagoyaWave1Interchange(
                id = hub.id, jaName = json["ja"].text, zhName = json["zh"].text, members = json["members"].texts,
                distinctNames = json["distinctNames"].keys.associateWith { json["distinctNames"][it].text },
                externalLinks = json["externalLinks"].texts,
            )
            assertEquals(hub.id, expected, hub)
        }
    }

    @Test
    fun nagoyaKeepsMeitetsuAndKintetsuNamesApart() {
        val nagoya = NagoyaWave1Interchange.wave1.first { it.id == "nagoya" }
        assertEquals(listOf("E01", "NH36"), nagoya.distinctNames.keys.sorted())
        val keys = NagoyaWave1Voice.keys
        assertEquals(listOf("NH36"), keys.first { "NH36" in it.codes }.codes)
        assertEquals("名鉄名古屋", keys.first { "NH36" in it.codes }.jaName)
        assertEquals(listOf("E01"), keys.first { "E01" in it.codes }.codes)
        assertEquals("近鉄名古屋", keys.first { "E01" in it.codes }.jaName)
        assertEquals(listOf("CA68", "CF00", "H08", "AN01"), keys.first { it.jaName == "名古屋" }.codes)
    }

    // Traction

    @Test
    fun tractionMatchesTheReadinessTables() {
        assertEquals(1, readiness["version"].int)
        assertEquals(1472, readiness["decision"].int)
        assertEquals("nagoya_wave1_spec.json", readiness["spec"].text)
        val classes = readiness["traction"]["classes"]
        assertEquals(classes.keys, NagoyaWave1Traction.entries.map { it.rawValue }.toSet())
        for (traction in NagoyaWave1Traction.entries) {
            val json = classes[traction.rawValue]
            assertEquals(traction.rawValue, json["gaugeMm"].int, traction.gaugeMm)
            assertEquals(traction.rawValue, "DC", json["current"].text)
            assertEquals(traction.rawValue, json["volts"].int, traction.volts)
            assertEquals(traction.rawValue, json["collection"].text, traction.collection.rawValue)
        }
        val lines = readiness["traction"]["lines"]
        assertEquals(lineIDs.toSet(), lines.keys)
        val stock = HashMap<String, String>()
        for (line in NagoyaWave1WiringSpec.lines) {
            assertEquals(line.id, lines[line.id]["class"].text, line.traction.rawValue)
            assertTrue(line.id, lines[line.id]["sources"].items.size >= 2)
            for (car in line.rollingStock) stock["${line.id}|${car.series}"] = line.traction.rawValue
        }
        val rollingStock = readiness["traction"]["rollingStock"]
        assertEquals(rollingStock.keys.associateWith { rollingStock[it].text }, stock)
    }

    @Test
    fun theCompatibilityMatrix() {
        val gauge = NagoyaWave1Traction.Mismatch.GAUGE
        val power = NagoyaWave1Traction.Mismatch.POWER
        val collection = NagoyaWave1Traction.Mismatch.COLLECTION
        val byID = NagoyaWave1WiringSpec.lines.associate { it.id to it.traction }
        fun mismatches(a: String, b: String) = byID.getValue(a).mismatches(byID.getValue(b))
        // Kintetsu and the subway: one gauge, but not one current or rail.
        assertEquals(listOf(power, collection), mismatches("kintetsu:E", "nagoyasubway:H"))
        assertEquals(listOf(power, collection), mismatches("kintetsu:E", "nagoyasubway:M"))
        assertEquals(listOf(gauge), mismatches("meitetsu:TA", "kintetsu:E"))
        assertEquals(listOf(gauge, power, collection), mismatches("aonami:AN", "nagoyasubway:H"))
        assertEquals(emptyList<Any>(), mismatches("jrcentral:CA", "jrcentral:CF"))
        assertEquals(emptyList<Any>(), mismatches("meitetsu:TA", "aonami:AN"))
        assertEquals(emptyList<Any>(), mismatches("nagoyasubway:H", "nagoyasubway:M"))
        // The pairs the game's gauge-only dispatch cannot tell apart, as decision
        // 1472 derives them from its classes, are the forbidden.
        val traction = readiness["traction"]
        val blind = ArrayList<NagoyaWave1LinePair>()
        for ((index, a) in lineIDs.withIndex()) {
            for (b in lineIDs.drop(index + 1)) {
                val ca = traction["classes"][traction["lines"][a]["class"].text]
                val cb = traction["classes"][traction["lines"][b]["class"].text]
                val oneGauge = ca["gaugeMm"].int == cb["gaugeMm"].int
                val onePower = ca["volts"].int == cb["volts"].int && ca["collection"].text == cb["collection"].text
                if (oneGauge && !onePower) blind.add(NagoyaWave1LinePair(a, b))
            }
        }
        assertEquals(blind, NagoyaWave1TrackJoin.forbidden)
        assertEquals(emptyList<NagoyaWave1TrackJoin>(), NagoyaWave1TrackJoin.planned)
        // Kintetsu Nagoya and the Higashiyama Line's Nagoya are one interchange.
        val nagoya = NagoyaWave1Interchange.wave1.first { it.id == "nagoya" }
        assertTrue("E01" in nagoya.members && "H08" in nagoya.members)
    }

    @Test
    fun theGameGaugeAgreesWhereItKnowsTheSystem() {
        assertEquals(NagoyaWave1TrackGauge.STANDARD, NagoyaWave1TrackGauge.ofRealLine("kintetsu:E"))
        for (line in NagoyaWave1WiringSpec.lines) {
            val gauge = NagoyaWave1TrackGauge.ofRealLine(line.id) ?: continue
            assertEquals(line.id, line.traction.trackGauge, gauge)
        }
        assertEquals(NagoyaWave1TrackGauge.CAPE, NagoyaWave1Traction.CAPE_DC1500_OVERHEAD.trackGauge)
        assertEquals(NagoyaWave1TrackGauge.STANDARD, NagoyaWave1Traction.STANDARD_DC600_THIRD_RAIL.trackGauge)
    }

    // Airport

    @Test
    fun theAirportMatchesTheContract() {
        val json = contract["airport"]
        val airport = NagoyaWave1Airport.chubuCentrair
        fun runway(node: NagoyaWave1Json) = NagoyaWave1Airport.Runway(node["designator"].textOrNull.orEmpty(), node["lengthM"].int, node["widthM"].int)
        val position = json["railStationPosition"]
        assertNull(json["plannedRunway"]["designator"].textOrNull)
        assertEquals(position["station"].text, airport.railStation)
        val expected = NagoyaWave1Airport(
            iata = json["iata"].text, icao = json["icao"].text, nameJA = json["nameJA"].text, nameZH = json["nameZH"].text, nameEN = json["nameEN"].text,
            referencePoint = jsonPoint(json["referencePoint"]),
            elevationM = json["elevationM"].double, elevationFt = json["elevationFt"].int,
            runwayElevationM = json["runwayElevationM"].double, runwayElevationFt = json["runwayElevationFt"].int,
            runways = json["runways"].items.map(::runway),
            plannedRunway = runway(json["plannedRunway"]), plannedRunwayOpeningBy = json["plannedRunway"]["plannedOpeningBy"].text,
            railStation = json["railStation"].text, railLine = json["railLine"].text,
            fastestRailToMeitetsuNagoyaMin = json["fastestRailToMeitetsuNagoyaMin"].int,
            railStationCandidates = position["candidates"].items.map(::jsonPoint),
            railStationDifferenceM = position["differenceM"].int, railStationPositionPending = position["status"].text == "pending",
        )
        assertEquals(expected, airport)
        // The two candidates are some 54 m apart, both about 1 km east of the
        // reference point.
        val candidates = airport.railStationCandidates
        assertEquals(54.0, NagoyaWave1WiringChecker.distanceM(candidates[0], candidates[1]), 5.0)
        for (candidate in candidates) assertEquals(1_000.0, NagoyaWave1WiringChecker.distanceM(candidate, airport.referencePoint), 100.0)
        // TA24 has no point of its own until the map settles it.
        val ta24 = specStations.first { it.code == "TA24" }
        assertEquals("chubu-airport", ta24.hub)
        assertTrue("54 m" in ta24.note.orEmpty())
    }

    // PLATEAU stations

    private fun jsonPlateau(node: NagoyaWave1Json): NagoyaWave1PlateauStation {
        fun level(raw: String) = NagoyaWave1PlateauStation.Level.entries.single { it.rawValue == raw }
        return NagoyaWave1PlateauStation(
            id = node["id"].text, nameJA = node["nameJA"].text, nameZH = node["nameZH"].text, nameEN = node["nameEN"].text,
            region = JapanCorridorRegionID.fromRawValue(node["region"].text)!!,
            modelOrigin = jsonPoint(node["modelOrigin"]),
            bboxCentreOffsetEastM = node["bboxCentreOffsetM"]["east"].double, bboxCentreOffsetNorthM = node["bboxCentreOffsetM"]["north"].double,
            registration = jsonPoint(node["registration"]), gsi = jsonPoint(node["gsi"]),
            bboxEastM = node["bboxM"]["east"].double, bboxNorthM = node["bboxM"]["north"].double, bboxHeightM = node["bboxM"]["height"].double,
            nearTriangles = node["triangles"]["near"].int, farTriangles = node["triangles"]["far"].int,
            levels = node["levels"].items.map {
                NagoyaWave1PlateauStation.Tracks(
                    it["tracks"].text, level(it["real"].text), level(it["model"].text), it["modelRailHeightM"].doubleOrNull, it["mismatch"].textOrNull,
                )
            },
            landmark = node["stationLandmark"].items.map {
                NagoyaWave1PlateauStation.LandmarkOption(
                    it["railHeightM"].doubleOrNull, it["suppressesPlatforms"].text, it["keepsBelowM"].doubleOrNull, it["when"].textOrNull,
                )
            },
            plateauDataset = node["plateau"]["dataset"].text, plateauFiscalYear = node["plateau"]["fiscalYear"].int,
        )
    }

    @Test
    fun theSevenPlateauStationsMatchTheContract() {
        val stations = NagoyaWave1PlateauStation.wave1
        assertEquals(listOf("nagoya", "toyohashi", "hamamatsu", "tokyo", "shinagawa", "shin-yokohama", "kanazawa"), stations.map { it.id })
        val json = contract["plateau_stations"].items
        assertEquals(json.size, stations.size)
        for ((node, station) in json.zip(stations)) assertEquals(station.id, jsonPlateau(node), station)
        // Nagoya's conventional lines: raised in reality, on the ground in the
        // model.
        val nagoya = stations.first()
        assertEquals(1, nagoya.levels.count { it.mismatch != null })
        assertEquals(NagoyaWave1PlateauStation.Level.ELEVATED, nagoya.levels[1].real)
        assertEquals(NagoyaWave1PlateauStation.Level.GROUND, nagoya.levels[1].model)
        // Shinagawa: two landmark heights, by how the Tokyo map draws the Keikyu.
        val shinagawa = stations.first { it.id == "shinagawa" }
        assertEquals(listOf(7.0, 0.5), shinagawa.landmark.map { it.railHeightM })
        assertTrue(shinagawa.landmark.all { it.whenDrawn != null })
        assertEquals(listOf("shinagawa"), stations.filter { it.landmark.size > 1 }.map { it.id })
    }

    // Pending

    /** Decision 1472's `--pending`, rebuilt from the JSON and the game. */
    @Test
    fun pendingItemsMatchTheContract() {
        val game = contract["game"]
        val items = arrayListOf(NagoyaWave1PendingItem("stations", "lat/lon"))
        fun item(scope: String, field: String) = items.add(NagoyaWave1PendingItem(scope, field))
        for (station in contract["plateau_stations"].items) {
            val scope = "plateau:${station["id"].text}"
            if (!game[station["packFlag"].text].bool) item(scope, "map")
            item(scope, "groundElevationM")
            for (level in station["levels"].items) {
                val tracks = level["tracks"].text
                if (level["model"].text in setOf("ground", "elevated", "elevatedUpper") && level["modelRailHeightM"].doubleOrNull == null) {
                    item(scope, "levels[$tracks].modelRailHeightM")
                }
                if (level["mismatch"].textOrNull != null) item(scope, "levels[$tracks]")
            }
            if ("接回時" in station["plateau"]["note"].textOrNull.orEmpty()) item(scope, "plateau.provider")
            if (station["stationLandmark"].items.size > 1) item(scope, "stationLandmark")
        }
        val airport = contract["airport"]
        if (airport["railStationPosition"]["status"].text == "pending") item("airport:NGO", "railStationPosition")
        for (runway in airport["runways"].items) item("airport:NGO", "runways[${runway["designator"].textOrNull.orEmpty()}].thresholds")
        if (airport["plannedRunway"]["designator"].textOrNull == null) item("airport:NGO", "plannedRunway.designator")
        if ("AIP" in airport["verification"].text && "沒有直接開啟" in airport["verification"].text) item("airport:NGO", "elevationM/runwayElevationM")
        if (!game["nagoya_pack_in_game"].bool) {
            if (lineIDs.any { NagoyaWave1TrackGauge.ofRealLine(it) == null }) item("game", "TrackGauge.ofRealLine")
            item("game", "electrification")
        }
        assertEquals(items, NagoyaWave1PendingItem.wave1)
        assertEquals(27, NagoyaWave1PendingItem.wave1.size)
    }

    @Test
    fun noMapIsOpenYet() {
        val game = contract["game"]
        assertFalse(NagoyaWave1WiringSpec.MAP_PACK_IN_GAME)
        assertEquals(game["nagoya_pack_in_game"].bool, NagoyaWave1WiringSpec.MAP_PACK_IN_GAME)
        assertEquals(setOf("jp-nagoya", "jp-tokyo", "jp-hokuriku"), game["regionsOpen"].keys)
        for (region in game["regionsOpen"].keys) {
            assertEquals(region, game["regionsOpen"][region].bool, JapanCorridorRegionID.fromRawValue(region)?.isOpenForGameplay)
        }
        val packs = StringsAndWiringTestSources.repositoryFile(game["mapPacksDir"].text)
        assertTrue(packs.isDirectory)
        for (alias in game["packFolderAliases"]["nagoya_pack_in_game"].texts) assertFalse(alias, packs.resolve(alias).exists())
    }

    // Checker

    private fun assertFinds(problems: List<NagoyaWave1WiringProblem>, vararg expected: NagoyaWave1WiringProblem) {
        for (problem in expected) assertTrue("$problem in $problems", problem in problems)
    }

    @Test
    fun theCheckerFindsNothingInTheSpec() {
        assertEquals(emptyList<NagoyaWave1WiringProblem>(), checker.problems())
        assertEquals(emptyList<NagoyaWave1WiringProblem>(), NagoyaWave1WiringChecker().problems())
    }

    private fun NagoyaWave1WiringChecker.replacing(code: String, change: (NagoyaWave1Station) -> NagoyaWave1Station) =
        copy(lines = lines.map { line -> line.copy(stations = line.stations.map { if (it.code == code) change(it) else it }) })

    private fun NagoyaWave1WiringChecker.line(id: String, change: (NagoyaWave1Line) -> NagoyaWave1Line) =
        copy(lines = lines.map { if (it.id == id) change(it) else it })

    private fun NagoyaWave1WiringChecker.station(index: Int, change: (NagoyaWave1PlateauStation) -> NagoyaWave1PlateauStation) =
        copy(plateau = plateau.changing(index, change))

    private fun NagoyaWave1WiringChecker.joining(a: String, b: String) = copy(joins = listOf(NagoyaWave1TrackJoin(a, b, "nagoya")))

    @Test
    fun mergingMeitetsuNagoyaIntoNagoyaIsCaught() {
        val problems = NagoyaWave1WiringChecker().replacing("NH36") {
            it.copy(jaName = "名古屋", zhName = "名古屋", enName = "Nagoya", hiraganaReading = "なごや")
        }.problems()
        assertFinds(
            problems, NagoyaWave1WiringProblem.Merged("NH36", "nagoya"), NagoyaWave1WiringProblem.Merged("NH36", "名古屋"),
            NagoyaWave1WiringProblem.CountMismatch("voice keys 69"),
        )
    }

    @Test
    fun mergingKintetsuNagoyaIntoNagoyaIsCaught() {
        val problems = NagoyaWave1WiringChecker().replacing("E01") {
            it.copy(jaName = "名古屋", zhName = "名古屋", hiraganaReading = "なごや")
        }.problems()
        assertFinds(problems, NagoyaWave1WiringProblem.Merged("E01", "nagoya"))
    }

    @Test
    fun joiningKintetsuToTheSubwayIsCaught() {
        for (subway in listOf("nagoyasubway:H", "nagoyasubway:M")) {
            for ((a, b) in listOf("kintetsu:E" to subway, subway to "kintetsu:E")) {
                assertEquals(
                    listOf(NagoyaWave1WiringProblem.TractionMismatch(a, b), NagoyaWave1WiringProblem.ForbiddenJoin(a, b)),
                    checker.joining(a, b).problems(),
                )
            }
        }
    }

    @Test
    fun otherJoins() {
        assertEquals(
            listOf(NagoyaWave1WiringProblem.TractionMismatch("meitetsu:TA", "kintetsu:E")), checker.joining("meitetsu:TA", "kintetsu:E").problems(),
        )
        assertEquals(emptyList<NagoyaWave1WiringProblem>(), checker.joining("jrcentral:CA", "jrcentral:CF").problems())
        assertEquals(
            listOf(NagoyaWave1WiringProblem.UnknownLine("jrcentral:CA|meitetsu:NH")), checker.joining("jrcentral:CA", "meitetsu:NH").problems(),
        )
    }

    @Test
    fun anUnlistedBlindSpotIsCaught() {
        // Were the Aonami Line third-rail 1,435 mm, it and Kintetsu would be a
        // pair the game could not tell apart.
        val problems = checker.line("aonami:AN") { it.copy(traction = NagoyaWave1Traction.STANDARD_DC600_THIRD_RAIL) }.problems()
        assertEquals(listOf(NagoyaWave1WiringProblem.BlindSpotUnlisted("kintetsu:E", "aonami:AN")), problems)
    }

    @Test
    fun coordinatesOutsideTheRegionAreCaught() {
        val osaka = checker.station(0) { it.copy(registration = NagoyaWave1Airport.Point(34.6937, 135.5023)) }
        assertFinds(
            osaka.problems(), NagoyaWave1WiringProblem.OutsideRegion("nagoya.registration"), NagoyaWave1WiringProblem.RegistrationOff("nagoya"),
        )
        val airport = checker.airport
        val narita = checker.copy(
            airport = airport.copy(
                referencePoint = NagoyaWave1Airport.Point(35.7720, 140.3929),
                railStationCandidates = airport.railStationCandidates.changing(1) { NagoyaWave1Airport.Point(34.4, 136.8) },
            ),
        )
        assertEquals(
            listOf(NagoyaWave1WiringProblem.OutsideRegion("airport:NGO"), NagoyaWave1WiringProblem.OutsideRegion("airport:TA24")), narita.problems(),
        )
        // A Tokyo station checked against the Tokyo box, not Nagoya's.
        val tokyo = NagoyaWave1PlateauStation.wave1[3].registration
        assertTrue(NagoyaWave1WiringChecker.inside(tokyo, JapanCorridorRegionID.JP_TOKYO))
        assertFalse(NagoyaWave1WiringChecker.inside(tokyo, JapanCorridorRegionID.JP_NAGOYA))
        assertFalse("a region with no box", NagoyaWave1WiringChecker.inside(tokyo, JapanCorridorRegionID.JP_KANSAI))
    }

    @Test
    fun aRegistrationOffTheBoxCentreIsCaught() {
        assertEquals(
            listOf(NagoyaWave1WiringProblem.RegistrationOff("tokyo")), checker.station(3) { it.copy(bboxCentreOffsetEastM = 0.0) }.problems(),
        )
    }

    @Test
    fun plateauShapeErrorsAreCaught() {
        val problems = checker
            .station(4) { station -> station.copy(bboxNorthM = 700.0, landmark = station.landmark.changing(1) { it.copy(whenDrawn = null) }) }
            .station(5) { it.copy(farTriangles = 9_000) }
            .station(0) { station -> station.copy(landmark = station.landmark.changing(0) { it.copy(railHeightM = null) }) }
            .station(2) { station -> station.copy(levels = station.levels.changing(0) { it.copy(modelRailHeightM = 3.0) }) }
            .problems()
        assertEquals(
            setOf(
                NagoyaWave1WiringProblem.BoundingBox("shinagawa"), NagoyaWave1WiringProblem.Landmark("shinagawa"),
                NagoyaWave1WiringProblem.Triangles("shin-yokohama"), NagoyaWave1WiringProblem.Landmark("nagoya"),
                NagoyaWave1WiringProblem.Landmark("hamamatsu|東海道新幹線（相對式 2 面 2 線＋通過線 2）"),
            ),
            problems.toSet(),
        )
    }

    @Test
    fun airportErrorsAreCaught() {
        val airport = checker.airport
        val planned = airport.plannedRunway.copy(designator = "18R/36L")
        val problems = checker.copy(
            airport = airport.copy(runwayElevationM = 3.0, plannedRunway = planned, runways = airport.runways + planned, railStation = "TA23"),
        ).problems()
        assertEquals(
            setOf(
                NagoyaWave1WiringProblem.Airport("runway below aerodrome"), NagoyaWave1WiringProblem.Airport("plannedRunway.designator"),
                NagoyaWave1WiringProblem.Airport("runways"), NagoyaWave1WiringProblem.Airport("railStation"),
            ),
            problems.toSet(),
        )
    }

    @Test
    fun rowErrorsAreCaught() {
        val problems = NagoyaWave1WiringChecker()
            .replacing("CA47") { it.copy(ttsRisk = NagoyaWave1TTSRisk.LOW) }
            .replacing("AN02") { it.copy(hiraganaReading = "ささしまらいぶ・") }
            .replacing("H09") { it.copy(code = "H08") }
            .replacing("M07") { it.copy(note = null) }
            .problems()
        assertFinds(
            problems, NagoyaWave1WiringProblem.RiskMismatch("jrcentral:CA|CA47"), NagoyaWave1WiringProblem.NotHiragana("aonami:AN|AN02"),
            NagoyaWave1WiringProblem.KanaMismatch("aonami:AN|AN02"), NagoyaWave1WiringProblem.DuplicateCode("nagoyasubway:H|H08"),
            NagoyaWave1WiringProblem.RenameMissing("M07"),
        )
        // Its alternate English spelling keeps the row at medium risk.
        assertFalse("$problems", NagoyaWave1WiringProblem.RiskMismatch("nagoyasubway:M|M07") in problems)
    }

    @Test
    fun aBrokenLoopIsCaught() {
        val loop = NagoyaWave1Topology.Loop(totalStations = 28, closingVia = listOf("M24", "M25", "M26", "M27"), closesAt = "M01")
        assertEquals(
            listOf(NagoyaWave1WiringProblem.TopologyBroken("nagoyasubway:M")), checker.line("nagoyasubway:M") { it.copy(topology = loop) }.problems(),
        )
    }

    @Test
    fun aHubMemberOutOfStepIsCaught() {
        val broken = checker.copy(interchanges = checker.interchanges.changing(1) { it.copy(members = it.members.dropLast(1)) })
        assertEquals(listOf(NagoyaWave1WiringProblem.HubMismatch("kanayama")), broken.problems())
    }

    // endregion

    // region Part 2: the Swift source

    private fun swiftStation(call: NagoyaWave1SwiftCall) = NagoyaWave1Station(
        code = call.at(0) as String, zhName = call.at(1) as String, jaName = call.at(2) as String, enName = call.at(3) as String,
        hiraganaReading = call.at(4) as String, ttsRisk = NagoyaWave1TTSRisk.valueOf(call.at(5).constant),
        hub = call["hub"] as String?, hardReading = call["hardReading"] as Boolean? ?: false,
        zhAlt = call["zhAlt"] as String?, enAlt = call["enAlt"] as String?, note = call["note"] as String?,
    )

    private fun swiftLine(call: NagoyaWave1SwiftCall): NagoyaWave1Line {
        val topology = call["topology"] as NagoyaWave1SwiftCall
        val service = call["service"] as NagoyaWave1SwiftCall
        return NagoyaWave1Line(
            id = call["id"] as String, operatorJA = call["operatorJA"] as String, zhName = call["zhName"] as String,
            enName = call["enName"] as String, jaName = call["jaName"] as String,
            topology = when (topology.name) {
                ".linear" -> NagoyaWave1Topology.Linear(topology["termini"].strings)
                ".loop" -> NagoyaWave1Topology.Loop(topology["totalStations"].int, topology["closingVia"].strings, topology["closesAt"] as String)
                else -> error(topology.name)
            },
            lengthKm = call["lengthKm"].double,
            service = NagoyaWave1Service(
                service["peakTph"].int, service["peakHeadwayMin"].double, service["offpeakTph"].int, service["offpeakHeadwayMin"].double,
            ),
            gameServices = call["gameServices"].strings,
            rollingStock = call["rollingStock"].calls.map { car ->
                NagoyaWave1RollingStock(car.at(0) as String, car.at(1) as String, car["cars"].list.map { it.int }, car["maxKmh"]?.int)
            },
            traction = NagoyaWave1Traction.valueOf(call["traction"].constant),
            stations = call["stations"].calls.map(::swiftStation),
        )
    }

    private fun swiftPoint(value: Any?): NagoyaWave1Airport.Point =
        (value as NagoyaWave1SwiftCall).let { NagoyaWave1Airport.Point(it["lat"].double, it["lon"].double) }

    @Test
    fun theSwiftLinesAreTheseLines() {
        val names = NagoyaWave1Sources.swiftValue(swift, "static let lines").list.map { (it as SwiftName).name }
        assertEquals(listOf("meitetsuTA", "tokaido", "chuo", "kintetsuNagoya", "higashiyama", "meijo", "aonami"), names)
        val lines = names.map { swiftLine(NagoyaWave1Sources.swiftValue(swift, "static let $it") as NagoyaWave1SwiftCall) }
        for ((ios, line) in lines.zip(NagoyaWave1WiringSpec.lines)) assertEquals(line.id, ios, line)
        assertEquals(names.size, NagoyaWave1WiringSpec.lines.size)
    }

    @Test
    fun theSwiftInterchangesAirportAndPendingItemsAreThese() {
        val hubs = NagoyaWave1Sources.swiftValue(swift, "static let wave1: [NagoyaWave1Interchange]").calls.map {
            NagoyaWave1Interchange(
                id = it["id"] as String, jaName = it["jaName"] as String, zhName = it["zhName"] as String, members = it["members"].strings,
                distinctNames = it["distinctNames"].stringMap, externalLinks = it["externalLinks"].strings,
            )
        }
        assertEquals(hubs, NagoyaWave1Interchange.wave1)

        fun runway(call: NagoyaWave1SwiftCall) = NagoyaWave1Airport.Runway(call["designator"] as String, call["lengthM"].int, call["widthM"].int)
        val airport = NagoyaWave1Sources.swiftValue(swift, "static let chubuCentrair") as NagoyaWave1SwiftCall
        assertEquals(
            NagoyaWave1Airport(
                iata = airport["iata"] as String, icao = airport["icao"] as String, nameJA = airport["nameJA"] as String,
                nameZH = airport["nameZH"] as String, nameEN = airport["nameEN"] as String, referencePoint = swiftPoint(airport["referencePoint"]),
                elevationM = airport["elevationM"].double, elevationFt = airport["elevationFt"].int,
                runwayElevationM = airport["runwayElevationM"].double, runwayElevationFt = airport["runwayElevationFt"].int,
                runways = airport["runways"].calls.map(::runway), plannedRunway = runway(airport["plannedRunway"] as NagoyaWave1SwiftCall),
                plannedRunwayOpeningBy = airport["plannedRunwayOpeningBy"] as String,
                railStation = airport["railStation"] as String, railLine = airport["railLine"] as String,
                fastestRailToMeitetsuNagoyaMin = airport["fastestRailToMeitetsuNagoyaMin"].int,
                railStationCandidates = airport["railStationCandidates"].list.map(::swiftPoint),
                railStationDifferenceM = airport["railStationDifferenceM"].int,
                railStationPositionPending = airport["railStationPositionPending"] as Boolean,
            ),
            NagoyaWave1Airport.chubuCentrair,
        )

        val pending = NagoyaWave1Sources.swiftValue(swift, "static let wave1: [NagoyaWave1PendingItem]").calls
        assertEquals(pending.map { NagoyaWave1PendingItem(it.at(0) as String, it.at(1) as String) }, NagoyaWave1PendingItem.wave1)
        assertEquals(emptyList<Any?>(), NagoyaWave1Sources.swiftValue(swift, "static let planned: [NagoyaWave1TrackJoin]"))
        val forbidden = NagoyaWave1Sources.swiftValue(swift, "static let forbidden: [(lineA: String, lineB: String)]").calls
        assertEquals(forbidden.map { NagoyaWave1LinePair(it.at(0) as String, it.at(1) as String) }, NagoyaWave1TrackJoin.forbidden)
    }

    @Test
    fun theSwiftPlateauStationsAreThese() {
        fun level(value: Any?) = NagoyaWave1PlateauStation.Level.valueOf(value.constant)
        val stations = NagoyaWave1Sources.swiftValue(swift, "static let wave1: [NagoyaWave1PlateauStation]").calls.map { call ->
            NagoyaWave1PlateauStation(
                id = call["id"] as String, nameJA = call["nameJA"] as String, nameZH = call["nameZH"] as String, nameEN = call["nameEN"] as String,
                region = JapanCorridorRegionID.valueOf(call["region"].constant), modelOrigin = swiftPoint(call["modelOrigin"]),
                bboxCentreOffsetEastM = call["bboxCentreOffsetEastM"].double, bboxCentreOffsetNorthM = call["bboxCentreOffsetNorthM"].double,
                registration = swiftPoint(call["registration"]), gsi = swiftPoint(call["gsi"]),
                bboxEastM = call["bboxEastM"].double, bboxNorthM = call["bboxNorthM"].double, bboxHeightM = call["bboxHeightM"].double,
                nearTriangles = call["nearTriangles"].int, farTriangles = call["farTriangles"].int,
                levels = call["levels"].calls.map {
                    NagoyaWave1PlateauStation.Tracks(
                        it.at(0) as String, level(it["real"]), level(it["model"]), it["railHeightM"]?.double, it["mismatch"] as String?,
                    )
                },
                landmark = call["landmark"].calls.map {
                    NagoyaWave1PlateauStation.LandmarkOption(
                        it["railHeightM"]?.double, it["suppresses"] as String, it["keepsBelowM"]?.double, it["when"] as String?,
                    )
                },
                plateauDataset = call["plateauDataset"] as String, plateauFiscalYear = call["plateauFiscalYear"].int,
            )
        }
        assertEquals(7, stations.size)
        for ((ios, station) in stations.zip(NagoyaWave1PlateauStation.wave1)) assertEquals(station.id, ios, station)
        assertEquals(stations.size, NagoyaWave1PlateauStation.wave1.size)
    }

    @Test
    fun theSwiftConstantsAreThese() {
        fun number(name: String) = NagoyaWave1Sources.swiftValue(swift, "static let $name")
        assertEquals(number("expectedRows").int, NagoyaWave1WiringSpec.EXPECTED_ROWS)
        assertEquals(number("expectedVoiceKeys").int, NagoyaWave1WiringSpec.EXPECTED_VOICE_KEYS)
        assertEquals(number("mapPackInGame"), NagoyaWave1WiringSpec.MAP_PACK_IN_GAME)
        val risks = NagoyaWave1Sources.swiftValue(swift, "static let expectedRiskCounts: [NagoyaWave1TTSRisk: Int]") as Map<*, *>
        assertEquals(risks.entries.associate { NagoyaWave1TTSRisk.valueOf(it.key.constant) to it.value.int }, NagoyaWave1WiringSpec.expectedRiskCounts)
        val renames = NagoyaWave1Sources.swiftValue(swift, "static let renames: [(code: String, former: String, since: String)]").calls
        assertEquals(
            renames.map { NagoyaWave1Rename(it.at(0) as String, it.at(1) as String, it.at(2) as String) }, NagoyaWave1WiringSpec.renames,
        )
        val boxes = NagoyaWave1Sources.swiftValue(swift, "static let regionBoxes: [RegionID: (south: Double, north: Double, west: Double, east: Double)]")
        assertEquals(
            (boxes as Map<*, *>).entries.associate { (region, box) ->
                val call = box as NagoyaWave1SwiftCall
                JapanCorridorRegionID.valueOf(region.constant) to
                    NagoyaWave1RegionBox(call.at(0).double, call.at(1).double, call.at(2).double, call.at(3).double)
            },
            NagoyaWave1WiringChecker.regionBoxes,
        )
        val checker = swift.substringAfter("struct NagoyaWave1WiringChecker")
        val scalars = Regex("""(?m)^ {4}static let (\w+) = (-?[\d_.]+)$""").findAll(checker)
            .associate { NagoyaWave1Sources.upper(it.groupValues[1]) to it.groupValues[2].replace("_", "").toDouble() }
        assertEquals(
            scalars,
            mapOf(
                "OFFSET_TOLERANCE_M" to NagoyaWave1WiringChecker.OFFSET_TOLERANCE_M, "GSI_TOLERANCE_M" to NagoyaWave1WiringChecker.GSI_TOLERANCE_M,
                "INT16_CENTIMETRE_RANGE_M" to NagoyaWave1WiringChecker.INT16_CENTIMETRE_RANGE_M, "CELL_M" to NagoyaWave1WiringChecker.CELL_M,
                "CELL_TRIANGLES" to NagoyaWave1WiringChecker.CELL_TRIANGLES.toDouble(), "VIADUCT_M" to NagoyaWave1WiringChecker.VIADUCT_M,
                "GROUND_MAX_M" to NagoyaWave1WiringChecker.GROUND_MAX_M, "EARTH_M" to NagoyaWave1WiringChecker.EARTH_M,
            ),
        )
    }

    @Test
    fun theSwiftEnumsAreThese() {
        fun cases(name: String) = NagoyaWave1Sources.enumCases(swift, name)
        assertEquals(cases("NagoyaWave1TTSRisk"), NagoyaWave1TTSRisk.entries.map { it.name to it.rawValue })
        assertEquals(cases("NagoyaWave1Traction"), NagoyaWave1Traction.entries.map { it.name to it.rawValue })
        assertEquals(cases("CurrentCollection"), NagoyaWave1Traction.CurrentCollection.entries.map { it.name to it.rawValue })
        assertEquals(cases("Mismatch").map { it.first }, NagoyaWave1Traction.Mismatch.entries.map { it.name })
        assertEquals(cases("Level"), NagoyaWave1PlateauStation.Level.entries.map { it.name to it.rawValue })
        assertEquals(
            cases("NagoyaWave1WiringProblem").map { it.first },
            NagoyaWave1Sources.problemKinds(NagoyaWave1WiringProblem::class.java, inOrderOf = cases("NagoyaWave1WiringProblem").map { it.first }),
        )
    }

    /** The structs' fields, in order, with the two that Kotlin names otherwise. */
    @Test
    fun theSwiftStructsAreThese() {
        val structs = NagoyaWave1Sources.structs(swift)
        assertEquals(15, structs.size)
        val renamed = mapOf("LandmarkOption.when" to "whenDrawn", "NagoyaWave1WiringChecker.checksAnnouncer" to "announcerJapanese")
        for ((name, fields) in structs) {
            assertEquals(name, fields.map { renamed["$name.$it"] ?: it }, NagoyaWave1Sources.fields(kotlinType(name)))
        }
    }

    private fun kotlinType(name: String): Class<*> {
        val outer = when (name) {
            "Runway", "Point" -> "NagoyaWave1Airport$"
            "Tracks", "LandmarkOption" -> "NagoyaWave1PlateauStation$"
            else -> ""
        }
        return Class.forName("${javaClass.packageName}.$outer$name")
    }

    /** GameCore's gauges, read only: the same five and the same line for line. */
    @Test
    fun theGameGaugesAreGameCores() {
        val gauges = NagoyaWave1Sources.text("Sources/GameCore/Railway/TrackGauge.swift")
        val rails = NagoyaWave1Sources.enumCases(gauges, "RailGauge", rawValue = """[\d_]+""").associate { it.first to it.second.replace("_", "").toInt() }
        val offered = Regex("""public static let (\w+) = TrackGauge\(\.(\w+)(, loading: \.shinkansen)?\)""").findAll(gauges)
            .associate { NagoyaWave1Sources.upper(it.groupValues[1]) to (rails.getValue(it.groupValues[2].uppercase()) to it.groupValues[3].isNotEmpty()) }
        assertEquals(offered, NagoyaWave1TrackGauge.entries.associate { it.name to (it.railMillimetres to it.shinkansenLoading) })

        val body = gauges.substringAfter("func ofRealLine(").substringBefore("\n    }\n").replace(Regex("""\s+"""), " ")
        val rules = Regex("""case ("[^:]+"): return (.+?)(?= case "| default:)""").findAll(body).associate { rule ->
            Regex("\"(\\w+)\"").findAll(rule.groupValues[1]).map { it.groupValues[1] }.toList() to rule.groupValues[2]
        }
        assertEquals(8, rules.size)
        assertTrue(body.endsWith("default: return nil }"))
        for ((systems, rule) in rules) {
            val plain = Regex("""\.(\w+)""").matchEntire(rule)
            for (system in systems) {
                for (line in listOf("", ":", ":E", ":F", ":N", ":O", ":P", ":F:N")) {
                    val part = line.drop(1)
                    val expected = when {
                        plain != null -> plain.groupValues[1].uppercase()
                        rule == """parts.count > 1 && ["F", "N", "O", "P"].contains(parts[1]) ? .cape : .standard""" ->
                            if (part in setOf("F", "N", "O", "P")) "CAPE" else "STANDARD"
                        rule == """parts.count > 1 && parts[1] == "N" ? .standard : .cape""" -> if (part == "N") "STANDARD" else "CAPE"
                        else -> error("A rule not ported: $rule")
                    }
                    assertEquals("$system$line", expected, NagoyaWave1TrackGauge.ofRealLine("$system$line")?.name)
                }
            }
        }
        for (unknown in listOf("", ":", "meitetsu:TA", "jrcentral:CA", "nagoyasubway:H", "aonami:AN")) {
            assertNull(unknown, NagoyaWave1TrackGauge.ofRealLine(unknown))
        }
        // Swift's split drops an empty first part.
        assertEquals(NagoyaWave1TrackGauge.CAPE, NagoyaWave1TrackGauge.ofRealLine(":kintetsu:F"))
    }

    @Test
    fun everyIosTestIsHereByItsName() {
        NagoyaWave1Sources.assertMirrors(30, "Tests/GamePresentationStandaloneTests/NagoyaWave1WiringTests.swift", javaClass)
    }

    /**
     * Drift lock on iOS's Swift source (comments and whitespace stripped). Red when
     * iOS changes a rule: port the change to Kotlin first, then update the digest.
     */
    @Test
    fun theSwiftSourceIsTheOnePorted() {
        assertEquals("ac290bc248d2663a", NagoyaWave1Sources.digest(swift))
    }

    // endregion

    // region Part 3: broken on purpose, until every kind of problem was found

    @Test
    fun everyKindOfProblemIsFound() {
        val point = NagoyaWave1Airport.Point(0.0, 0.0)
        val interchanges = checker.interchanges
        val loop = NagoyaWave1WiringSpec.meijo.topology as NagoyaWave1Topology.Loop
        fun hub(index: Int, change: (NagoyaWave1Interchange) -> NagoyaWave1Interchange) = checker.copy(interchanges = interchanges.changing(index, change))
        fun meijo(change: (NagoyaWave1Topology.Loop) -> NagoyaWave1Topology.Loop) = checker.line("nagoyasubway:M") { it.copy(topology = change(loop)) }
        val broken: List<Pair<NagoyaWave1WiringChecker, NagoyaWave1WiringProblem>> = listOf(
            // Rows.
            checker.replacing("H09") { it.copy(code = "H08") } to NagoyaWave1WiringProblem.DuplicateCode("nagoyasubway:H|H08"),
            checker.replacing("H09") { it.copy(code = " ") } to NagoyaWave1WiringProblem.EmptyField("nagoyasubway:H| "),
            checker.replacing("H09") { it.copy(zhName = "") } to NagoyaWave1WiringProblem.EmptyField("nagoyasubway:H|H09"),
            checker.replacing("H09") { it.copy(jaName = "　") } to NagoyaWave1WiringProblem.EmptyField("nagoyasubway:H|H09"),
            checker.replacing("H09") { it.copy(enName = "\t") } to NagoyaWave1WiringProblem.EmptyField("nagoyasubway:H|H09"),
            checker.replacing("H09") { it.copy(hiraganaReading = "") } to NagoyaWave1WiringProblem.NotHiragana("nagoyasubway:H|H09"),
            checker.replacing("H09") { it.copy(hiraganaReading = "フシミ") } to NagoyaWave1WiringProblem.NotHiragana("nagoyasubway:H|H09"),
            checker.replacing("H09") { it.copy(hardReading = true) } to NagoyaWave1WiringProblem.RiskMismatch("nagoyasubway:H|H09"),
            checker.replacing("AN02") { it.copy(hiraganaReading = "ささしま") } to NagoyaWave1WiringProblem.KanaMismatch("aonami:AN|AN02"),
            checker.line("aonami:AN") { it.copy(stations = it.stations.dropLast(1)) } to NagoyaWave1WiringProblem.CountMismatch("rows 79"),
            checker.line("aonami:AN") { it.copy(stations = it.stations.dropLast(1)) } to NagoyaWave1WiringProblem.CountMismatch("voice keys 69"),
            checker.replacing("H09") { it.copy(note = "x", ttsRisk = NagoyaWave1TTSRisk.MEDIUM) } to NagoyaWave1WiringProblem.CountMismatch("risk 中"),
            checker.replacing("H09") { it.copy(note = "x", ttsRisk = NagoyaWave1TTSRisk.MEDIUM) } to NagoyaWave1WiringProblem.CountMismatch("risk 低"),
            // Topology.
            checker.line("aonami:AN") { it.copy(stations = it.stations.reversed()) } to NagoyaWave1WiringProblem.TopologyBroken("aonami:AN"),
            checker.line("aonami:AN") { it.copy(stations = emptyList()) } to NagoyaWave1WiringProblem.TopologyBroken("aonami:AN"),
            meijo { it.copy(closesAt = "M03") } to NagoyaWave1WiringProblem.TopologyBroken("nagoyasubway:M"),
            meijo { it.copy(totalStations = 27) } to NagoyaWave1WiringProblem.TopologyBroken("nagoyasubway:M"),
            meijo { it.copy(closingVia = emptyList(), totalStations = 23) } to NagoyaWave1WiringProblem.TopologyBroken("nagoyasubway:M"),
            meijo { it.copy(closingVia = listOf("M25", "M24", "M26", "M27", "M28")) } to NagoyaWave1WiringProblem.TopologyBroken("nagoyasubway:M"),
            meijo { it.copy(closingVia = listOf("M24", "M24", "M28")) } to NagoyaWave1WiringProblem.TopologyBroken("nagoyasubway:M"),
            checker.line("nagoyasubway:M") { line -> line.copy(stations = line.stations.map { it.copy(hub = null) }) } to
                NagoyaWave1WiringProblem.TopologyBroken("nagoyasubway:M"),
            // Interchanges.
            checker.replacing("H09") { it.copy(hub = "sakae") } to NagoyaWave1WiringProblem.HubMismatch("sakae"),
            checker.replacing("H09") { it.copy(hub = "fushimi") } to NagoyaWave1WiringProblem.HubMismatch("nagoyasubway:H|H09"),
            hub(0) { it.copy(distinctNames = it.distinctNames + ("NH34" to "")) } to NagoyaWave1WiringProblem.HubMismatch("nagoya|NH34"),
            hub(0) { it.copy(distinctNames = it.distinctNames + ("X01" to "")) } to NagoyaWave1WiringProblem.HubMismatch("nagoya|X01"),
            hub(7) { it.copy(externalLinks = emptyList()) } to NagoyaWave1WiringProblem.HubMismatch("gifu"),
            hub(0) { it.copy(zhName = "近鐵名古屋") } to NagoyaWave1WiringProblem.Merged("E01", "nagoya"),
            // Voice.
            checker.replacing("H09") { it.copy(zhName = "今池") } to NagoyaWave1WiringProblem.Merged("今池", "今池"),
            checker.replacing("H13") { it.copy(enName = "Fushimi") } to NagoyaWave1WiringProblem.Merged("Fushimi", "今池"),
            hub(1) { it.copy(distinctNames = mapOf("M01" to "")) } to NagoyaWave1WiringProblem.Merged("M01", "金山"),
            checker.replacing("CF01") { it.copy(hiraganaReading = "きんざん") } to NagoyaWave1WiringProblem.ReadingConflict("jrcentral:CF|CF01"),
            checker.copy(announcerJapanese = { if (it == "鶴舞") "つるま" else it }) to NagoyaWave1WiringProblem.AnnouncerConflict("鶴舞"),
            // Traction.
            checker.joining("x", "y") to NagoyaWave1WiringProblem.UnknownLine("x|y"),
            checker.joining("aonami:AN", "nagoyasubway:H") to NagoyaWave1WiringProblem.TractionMismatch("aonami:AN", "nagoyasubway:H"),
            checker.joining("nagoyasubway:M", "kintetsu:E") to NagoyaWave1WiringProblem.ForbiddenJoin("nagoyasubway:M", "kintetsu:E"),
            checker.copy(lines = checker.lines.reversed()) to NagoyaWave1WiringProblem.BlindSpotUnlisted("nagoyasubway:M", "kintetsu:E"),
            checker.line("kintetsu:E") { it.copy(traction = NagoyaWave1Traction.CAPE_DC1500_OVERHEAD) } to
                NagoyaWave1WiringProblem.GameGaugeMismatch("kintetsu:E"),
            // Airport.
            checker.copy(airport = checker.airport.copy(referencePoint = point)) to NagoyaWave1WiringProblem.OutsideRegion("airport:NGO"),
            checker.copy(airport = checker.airport.copy(runways = emptyList())) to NagoyaWave1WiringProblem.Airport("runways"),
            checker.copy(airport = checker.airport.copy(railStation = "X01")) to NagoyaWave1WiringProblem.Airport("railStation"),
            checker.copy(airport = checker.airport.copy(railLine = "aonami:AN")) to NagoyaWave1WiringProblem.Airport("railStation"),
            hub(6) { it.copy(externalLinks = listOf("airport:HND")) } to NagoyaWave1WiringProblem.Airport("interchange"),
            checker.copy(interchanges = interchanges.filter { it.id != "chubu-airport" }) to NagoyaWave1WiringProblem.Airport("interchange"),
            // PLATEAU stations.
            checker.station(6) { it.copy(modelOrigin = point) } to NagoyaWave1WiringProblem.OutsideRegion("kanazawa.modelOrigin"),
            checker.station(6) { it.copy(gsi = point) } to NagoyaWave1WiringProblem.OutsideRegion("kanazawa.gsi"),
            checker.station(6) { it.copy(region = JapanCorridorRegionID.JP_KANSAI) } to NagoyaWave1WiringProblem.OutsideRegion("kanazawa.registration"),
            checker.station(6) { it.copy(gsi = it.gsi.copy(lat = it.gsi.lat + 0.002)) } to NagoyaWave1WiringProblem.RegistrationOff("kanazawa"),
            checker.station(6) { it.copy(bboxHeightM = 0.0) } to NagoyaWave1WiringProblem.BoundingBox("kanazawa"),
            checker.station(6) { it.copy(bboxEastM = 655.4) } to NagoyaWave1WiringProblem.BoundingBox("kanazawa"),
            checker.station(6) { it.copy(farTriangles = 0) } to NagoyaWave1WiringProblem.Triangles("kanazawa"),
            checker.station(6) { it.copy(landmark = emptyList()) } to NagoyaWave1WiringProblem.Landmark("kanazawa"),
            checker.station(6) { station -> station.copy(levels = station.levels.changing(0) { it.copy(modelRailHeightM = 4.0) }) } to
                NagoyaWave1WiringProblem.Landmark("kanazawa|北陸新幹線（2 面 4 線）"),
            checker.station(1) { station -> station.copy(levels = station.levels.changing(0) { it.copy(modelRailHeightM = 1.6) }) } to
                NagoyaWave1WiringProblem.Landmark("toyohashi|東海道新幹線（2 面 3 線）"),
            // Renames.
            checker.replacing("AN07") { it.copy(note = "2022-03-12") } to NagoyaWave1WiringProblem.RenameMissing("AN07"),
            checker.replacing("AN07") { it.copy(note = "名古屋競馬場前") } to NagoyaWave1WiringProblem.RenameMissing("AN07"),
            checker.replacing("AN07") { it.copy(code = "AN99") } to NagoyaWave1WiringProblem.RenameMissing("AN07"),
        )
        for ((change, expected) in broken) {
            val problems = change.problems()
            assertFinds(problems, expected)
            assertEquals("each problem once", problems.distinct(), problems)
        }
        val kinds = NagoyaWave1WiringProblem::class.java.declaredClasses.map { it.simpleName }.toSet()
        assertEquals(23, kinds.size)
        assertEquals(kinds, broken.map { it.second.javaClass.simpleName }.toSet())
    }

    /** What the limits still let through. */
    @Test
    fun theLimitsThemselvesPass() {
        fun level(index: Int, height: Double) =
            checker.station(index) { station -> station.copy(levels = station.levels.changing(0) { it.copy(modelRailHeightM = height) }) }
        val none = emptyList<NagoyaWave1WiringProblem>()
        assertEquals(none, level(1, 1.5).problems())
        assertEquals(none, level(6, 4.01).problems())
        assertEquals(none, checker.station(6) { it.copy(bboxEastM = 655.34) }.problems())
        assertEquals(none, checker.copy(airport = checker.airport.copy(runwayElevationM = checker.airport.elevationM)).problems())
        // The announcer may leave a name as it is, or read it the Nagoya way.
        assertEquals(none, checker.copy(announcerJapanese = { NagoyaWave1Voice.japanese[it] ?: it }).problems())
    }

    /** Several stations in one 8.192 km cell share its triangles. */
    @Test
    fun aCellOverItsTrianglesIsCaught() {
        val heavy = checker.plateau[6].copy(nearTriangles = 60_000)
        assertEquals(emptyList<NagoyaWave1WiringProblem>(), checker.copy(plateau = listOf(heavy, heavy)).problems())
        val cell = checker.copy(plateau = listOf(heavy, heavy.copy(nearTriangles = 60_001))).problems().single()
        assertTrue("$cell", cell is NagoyaWave1WiringProblem.Triangles && Regex("""\d+,\d+""").matches(cell.at))
    }

    @Test
    fun kanaAndIdsAreReadAsSwiftReadsThem() {
        assertFalse(NagoyaWave1Voice.isHiragana(""))
        assertTrue(NagoyaWave1Voice.isHiragana("なごやどーむ"))
        assertFalse(NagoyaWave1Voice.isHiragana("なごや・"))
        assertFalse("a scalar outside the BMP", NagoyaWave1Voice.isHiragana("な\uD83D\uDE83"))
        assertEquals("ゔゕゖーヷ\uD83D\uDE83", NagoyaWave1Voice.hiragana("ヴヵヶーヷ\uD83D\uDE83"))
        val line = NagoyaWave1WiringSpec.aonami
        assertEquals("aonami", line.system)
        assertEquals("plain", line.copy(id = "plain").system)
        assertEquals(":", line.copy(id = ":").system)
        assertEquals("aonami:AN|AN01", line.row(line.stations.first()))
        assertEquals(line.stations.map { it.code }, line.loopOrder)
    }

    // endregion
}

/** The list with one element changed. */
internal fun <T> List<T>.changing(index: Int, change: (T) -> T): List<T> = mapIndexed { at, value -> if (at == index) change(value) else value }

/** The files the two Nagoya Wave 1 tests are held to, and how they are read. */
internal object NagoyaWave1Sources {
    fun text(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    fun json(path: String): NagoyaWave1Json = NagoyaWave1Json(NagoyaWave1Reader(text(path)).json(), path)

    /** What [declaration] is set to in the Swift [source]. */
    fun swiftValue(source: String, declaration: String): Any? {
        val found = Regex("""(?m)^ {4}${Regex.escape(declaration)} = """).findAll(source).toList()
        assertEquals("$declaration in the Swift source", 1, found.size)
        return NagoyaWave1Reader(source, found.single().range.last + 1).swift()
    }

    /** `gb12Plus` as Kotlin writes a constant: `GB12_PLUS`. */
    fun upper(name: String): String = name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase()

    /** A Swift enum's cases in order, as Kotlin names them, each with its raw value. */
    fun enumCases(source: String, name: String, rawValue: String = "\"[^\"]*\""): List<Pair<String, String>> {
        val block = Regex("""(?ms)^( *)(?:public )?enum $name\b[^\n]*\{\n(.*?)^\1\}""").find(source)!!
        val indent = block.groupValues[1].length + 4
        return Regex("""(?m)^ {$indent}case (\w+)(?:\([^)]*\))?(?: = ($rawValue))?$""").findAll(block.groupValues[2])
            .map { upper(it.groupValues[1]) to it.groupValues[2].removeSurrounding("\"").ifEmpty { it.groupValues[1] } }.toList()
    }

    /** The kinds of a sealed problem type, sorted as [inOrderOf] has them. */
    fun problemKinds(type: Class<*>, inOrderOf: List<String>): List<String> =
        type.declaredClasses.map { upper(it.simpleName) }.sortedBy { inOrderOf.indexOf(it) }

    /** Each Swift struct with its stored properties, in order. */
    fun structs(source: String): Map<String, List<String>> =
        Regex("""(?m)^( *)struct (\w+)[^\n]*\{\n""").findAll(source).associate { start ->
            val indent = start.groupValues[1]
            val body = source.substring(start.range.last + 1).substringBefore("\n$indent}\n")
            start.groupValues[2] to Regex("""(?m)^$indent {4}var (\w+)(?::| =) [^{\n]*$""").findAll(body).map { it.groupValues[1] }.toList()
        }

    fun fields(type: Class<*>): List<String> =
        type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }.map { it.name }

    /** Every `testX` of the Swift test file is a test `x` of [type]. */
    fun assertMirrors(count: Int, path: String, type: Class<*>) {
        val ios = Regex("""(?m)^ {4}func test(\w+)\(\)""").findAll(text(path)).map { it.groupValues[1].replaceFirstChar(Char::lowercase) }.toList()
        val here = type.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(path, count, ios.size)
        assertEquals("iOS tests with no counterpart", emptyList<String>(), ios.filter { it !in here })
    }

    /** FNV-1a 64 of Swift source without its comments and white space. */
    fun digest(source: String): String {
        var digest = 0xCBF2_9CE4_8422_2325uL
        val code = source.lines().joinToString("") { line -> line.substringBefore("//").filterNot(Char::isWhitespace) }
        for (byte in code.encodeToByteArray()) digest = (digest xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        return digest.toString(16)
    }

    /** iOS's `CabAnnouncerPronunciation.spoken(_:for: .japanese)`, its tables read from the Swift. */
    val announcerJapanese: (String) -> String by lazy {
        val source = text("Sources/GamePresentation/CabAnnouncerPronunciation.swift")
        val quoted = """"([^"]*)""""
        val table = HashMap<String, String>()
        val base = source.substringAfter("private static let japaneseOverrides").substringBefore("], japanese: true)")
        for (row in Regex("$quoted: $quoted").findAll(base)) table[row.groupValues[1]] = row.groupValues[2]
        val kansai = source.substringAfter("private static let kansai:").substringBefore("\n    ]")
        for (row in Regex("""\($quoted, $quoted, $quoted, $quoted, $quoted\)""").findAll(kansai)) {
            val reading = row.groupValues[4]
            for (name in row.groupValues.subList(1, 4)) if (name != reading) table[name] = reading
        }
        assertNotEquals(0, table.size)
        val spoken = { name: String -> name.trim().let { table[it] ?: it } }
        spoken
    }
}

/** A value of a JSON file; asking for what is not there fails with its path. */
internal class NagoyaWave1Json(private val value: Any?, private val path: String) {
    operator fun get(key: String) = NagoyaWave1Json((value as? Map<*, *> ?: error("$path is no object"))[key], "$path.$key")

    val keys: Set<String> get() = (value as? Map<*, *> ?: error("$path is no object")).keys.map { it as String }.toSet()
    val items: List<NagoyaWave1Json>
        get() = (value as? List<*> ?: error("$path is no array")).mapIndexed { index, item -> NagoyaWave1Json(item, "$path[$index]") }
    val texts: List<String> get() = items.map { it.text }
    val textOrNull: String? get() = value?.let { it as? String ?: error("$path is no string") }
    val text: String get() = textOrNull ?: error("$path is missing")
    val doubleOrNull: Double? get() = value?.let { (it as? SwiftNumber ?: error("$path is no number")).text.toDouble() }
    val double: Double get() = doubleOrNull ?: error("$path is missing")
    val intOrNull: Int? get() = value?.let { (it as? SwiftNumber ?: error("$path is no number")).text.toInt() }
    val int: Int get() = intOrNull ?: error("$path is missing")
    val boolOrNull: Boolean? get() = value?.let { it as? Boolean ?: error("$path is no truth value") }
    val bool: Boolean get() = boolOrNull ?: error("$path is missing")
}

/** A number as it is written, without Swift's `_`. */
internal data class SwiftNumber(val text: String)

/** A name standing alone: `.low`, `meitetsuTA`, `NagoyaWave1WiringSpec.meijo.loopOrder`. */
internal data class SwiftName(val name: String)

/** `.init("NH36", hub: nil)`, or a tuple when [name] is empty. */
internal data class NagoyaWave1SwiftCall(val name: String, val arguments: List<Pair<String?, Any?>>) {
    operator fun get(label: String): Any? = arguments.firstOrNull { it.first == label }?.second

    /** The [index]th argument, which must have no label unless it is a tuple's or an array's. */
    fun at(index: Int): Any? = arguments[index].also { if (name.isNotEmpty()) assertNull("$name $index", it.first) }.second
}

internal val Any?.list: List<Any?> get() = this as List<*>
internal val Any?.strings: List<String> get() = list.map { it as String }
internal val Any?.calls: List<NagoyaWave1SwiftCall> get() = list.map { it as NagoyaWave1SwiftCall }
internal val Any?.stringMap: Map<String, String> get() = (this as Map<*, *>).entries.associate { it.key as String to it.value as String }
internal val Any?.int: Int get() = (this as SwiftNumber).text.toInt()
internal val Any?.double: Double get() = (this as SwiftNumber).text.toDouble()

/** `.elevatedUpper` as the Kotlin enum constant, `ELEVATED_UPPER`. */
internal val Any?.constant: String get() = NagoyaWave1Sources.upper((this as SwiftName).name.removePrefix("."))

/** Reads JSON (fractions too, which [MiniJson] refuses) and the literals Swift tables are written in. */
internal class NagoyaWave1Reader(private val text: String, private var at: Int = 0) {
    private fun fail(): Nothing = error("Unreadable at $at: ${text.substring(at, minOf(at + 60, text.length))}")

    private fun peek(): Char {
        while (true) {
            while (at < text.length && text[at].isWhitespace()) at++
            if (!text.startsWith("//", at)) break
            at = text.indexOf('\n', at)
        }
        return text.getOrNull(at) ?: '\u0000'
    }

    private fun take(expected: Char): Boolean = (peek() == expected).also { if (it) at++ }

    private fun match(pattern: Regex): String? = pattern.matchAt(text, at)?.value?.also { at += it.length }

    private fun string(): String {
        if (!take('"')) fail()
        val out = StringBuilder()
        while (text[at] != '"') {
            if (text[at] != '\\') {
                out.append(text[at++])
                continue
            }
            val escaped = text[at + 1]
            at += 2
            when (escaped) {
                '"', '\\', '/' -> out.append(escaped)
                'n' -> out.append('\n')
                't' -> out.append('\t')
                else -> fail()
            }
        }
        at++
        return out.toString()
    }

    private fun number(): SwiftNumber? = match(NUMBER)?.let { SwiftNumber(it.replace("_", "")) }

    /** The whole text as one JSON value. */
    fun json(): Any? = jsonValue().also { if (peek() != '\u0000') fail() }

    private fun jsonValue(): Any? = when (peek()) {
        '"' -> string()
        '{' -> {
            at++
            val members = LinkedHashMap<String, Any?>()
            while (!take('}')) {
                val key = string()
                if (key in members || !take(':')) fail()
                members[key] = jsonValue()
                if (!take(',') && peek() != '}') fail()
            }
            members
        }
        '[' -> {
            at++
            val items = ArrayList<Any?>()
            while (!take(']')) {
                items.add(jsonValue())
                if (!take(',') && peek() != ']') fail()
            }
            items
        }
        else -> number() ?: when (match(NAME)) {
            "true" -> true
            "false" -> false
            "null" -> null
            else -> fail()
        }
    }

    /** One Swift expression made of literals, names and calls. */
    fun swift(): Any? {
        val next = peek()
        if (next == '"') return string()
        if (next == '[') return collection()
        if (next == '(') return NagoyaWave1SwiftCall("", arguments())
        number()?.let { return it }
        val name = match(NAME) ?: fail()
        if (text.getOrNull(at) == '(') return NagoyaWave1SwiftCall(name, arguments())
        return when (name) {
            "true" -> true
            "false" -> false
            "nil" -> null
            else -> SwiftName(name)
        }
    }

    private fun collection(): Any {
        at++
        if (take(':')) return if (take(']')) emptyMap<Any?, Any?>() else fail()
        val items = ArrayList<Any?>()
        val entries = LinkedHashMap<Any?, Any?>()
        while (!take(']')) {
            val item = swift()
            if (take(':')) entries[item] = swift() else items.add(item)
            if (!take(',') && peek() != ']') fail()
        }
        if (items.isNotEmpty() && entries.isNotEmpty()) fail()
        return entries.ifEmpty { items }
    }

    private fun arguments(): List<Pair<String?, Any?>> {
        at++
        val arguments = ArrayList<Pair<String?, Any?>>()
        while (!take(')')) {
            peek()
            val label = match(LABEL)?.removeSuffix(":")
            arguments.add(label to swift())
            if (!take(',') && peek() != ')') fail()
        }
        return arguments
    }

    private companion object {
        val NUMBER = Regex("""-?\d[\d_]*(?:\.\d+)?(?:[eE][-+]?\d+)?""")
        val NAME = Regex("""\.?[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*""")
        val LABEL = Regex("""[A-Za-z_]\w*:""")
    }
}
