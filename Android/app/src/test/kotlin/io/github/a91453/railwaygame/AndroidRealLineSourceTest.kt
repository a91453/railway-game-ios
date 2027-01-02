package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.hypot

/**
 * Decision 2291: the real lines Android sells, from the files the app and its packs carry: which are
 * for sale on each map's new game, that they are bought and kept by the save, and what is sold where
 * the files are not there.
 */
class AndroidRealLineSourceTest {
    @get:Rule val folder = TemporaryFolder()

    private companion object {
        val repository: File = generateSequence(File("").absoluteFile) { it.parentFile }.first { it.resolve("Sources/GamePresentation").isDirectory }
        val resources = repository.resolve("RailwayGameApp/Resources")
        val chinese = { AdvisorLanguage.TRADITIONAL_CHINESE }

        /** The files read once for all of the tests, as the packs hold them. */
        private val read = ConcurrentHashMap<String, ByteArray>()
        val files = RealRailwayFiles { map, name ->
            val at = (map.folder?.let { "MapPacks/$it" } ?: "RealRailways") + "/$name"
            read.getOrPut(at) { resources.resolve(at).readBytes() }
        }

        fun swift(name: String) = repository.resolve("Sources/GamePresentation/$name.swift").readText()
    }

    /** A new game's map: its middle in ten-millionths of a degree and its size in world units, and a new game's rules. */
    private fun world(latitude: Long, longitude: Long, width: Long, height: Long) =
        GameWorld(
            CatalogWorldBounds(width, height),
            GameEconomy(Money(900_000_000_000_000), WorldRuleConstructionCosts(Money(480_000), Money(60_000_000), Money(45_000_000), Money(12_000_000))),
        ).apply {
            geoAnchor = GeoAnchor.create(latitude, longitude)
            ground = Ground.FLAT.adding(emptyList())
            isTrafficControlEnabled = true
            keepLeft = true
            realisticOperation = true
            blockSections = true
            curveSpeedLimits = true
            realCarLengths = true
            rollingStockEconomics = true
            flexDispatch = true
        }

    // As GameCoreC starts them.
    private fun taiwan() = world(250_414_751, 1_213_111_694, 4_194_304, 4_194_304)
    private fun hongKong() = world(223_543_496, 1_141_375_000, 4_008_773, 2_909_631)
    private fun kyushu() = world(328_594_971, 1_307_950_000, 17_415_075, 26_505_660)
    private fun kansai() = world(349_791_555, 1_357_300_000, 8_522_739, 11_755_547)
    private fun rovaniemi() = world(665_512_574, 264_000_000, 6_804_050, 3_562_176)

    /** The whole of Taiwan: an iOS game's save, larger than a new Android game's map. */
    private fun wholeTaiwan() = world(236_500_000, 1_209_500_000, 26_000_000, 26_000_000)

    private fun source(files: RealRailwayFiles = AndroidRealLineSourceTest.files, problems: MutableList<String> = mutableListOf()) =
        AndroidRealLineSource(files, chinese, { it() }, { problems += it })

    private fun opened(world: GameWorld) = source().also { assertTrue(it.prepare(world) {}) }
    private fun AndroidRealLineSource.sold(world: GameWorld) = sale(world).bundles.map { bundle -> bundle.map { it.id } }

    /** Buys the group [id] is sold in, on [world], and reads the save it makes as the app's next start does. */
    private fun buy(world: GameWorld, id: String, source: AndroidRealLineSource = opened(world)): GameWorld {
        val bundle = source.sale(world).bundles.first { bundle -> bundle.any { it.id == id } }
        val offers = RealLineBundles.offers(world, bundle, source.environment, source::offer)
        val price = requireNotNull(RealLineBundles.price(bundle, offers)) { "${offers.map { "${it.line.id} ${it.problem} ${it.error}" }}" }
        val bought = when (val result = RealLineAcquisitionSession().purchase(offers, world, source.environment)) {
            is GameErrorOutcome.Done -> result.value.purchase.world
            is GameErrorOutcome.Refused -> throw AssertionError("$id ${result.error}")
        }
        assertEquals(id, world.economy.balance - price.total, bought.economy.balance)
        assertNull(id, GameWorldCodableEngine.invariantViolation(bought))
        val save = SavedGameEngine.encodeToString(SavedGameEngine.SavedGame(bought)) { GameWorldCodableEngine.encodeToJson(it) }
        val again = requireNotNull(RealLineHandover.open(save.encodeToByteArray())) { "$id is not read again" }.world
        assertEquals(id, bought.acquisitions, again.acquisitions)
        for (line in bundle) {
            val owned = again.acquisitions.single { it.realLine == line.id }
            val service = again.lines.single { it.id.rawValue == owned.line }
            assertTrue("${line.id} runs", service.runs.isNotEmpty())
            assertTrue("${line.id} trains", service.assignedTrains.isNotEmpty())
            val names = service.stops.map { stop -> again.stations.first { it.id == stop }.name }.toSet()
            assertTrue("${line.id} $names", names.size == service.stops.toSet().size && names.size >= 2)
        }
        // What is bought is no longer for sale.
        assertTrue(source.sale(again).lines.none { line -> bundle.any { it.id == line.id } })
        return again
    }

    // The files

    @Test fun whatIsPackedIsWhatIsRead() {
        val gradle = repository.resolve("Android/app/build.gradle.kts").readText()
        val packed = gradle.substringAfter("from(repository.resolve(\"RailwayGameApp/Resources/RealRailways\")) {").substringBefore("into(\"realrailways\")")
        fun String.names() = Regex("\"([a-z_]+\\.(?:geo)?json)\"").findAll(this).map { it.groupValues[1] }.toList()
        assertEquals(RealRailwayData.TAIWAN_FILES.sorted(), packed.names().sorted())
        assertEquals("realrailways", RealRailwayFiles.ASSETS)
        for (name in RealRailwayData.TAIWAN_FILES) assertTrue(name, resources.resolve("RealRailways/$name").isFile)

        val staged = repository.resolve("tools/android-probe/stage-pad-packs.py").readText()
        assertEquals(RealRailwayData.MAP_FILES.sorted(), staged.substringAfter("REAL_RAILWAY_FILES = {").substringBefore("\n}").names().sorted())
        for (map in RealRailwayMap.entries) for (name in RealRailwayData.MAP_FILES) {
            val at = map.folder ?: continue
            assertTrue("$at/$name", resources.resolve("MapPacks/$at/$name").isFile)
            assertNotNull("$at has a pack", PlayRegionalAssetPack.ofBasemapFolder(BasemapPackFolder(at)))
        }
    }

    @Test fun aPhoneReadsTheAppsAssetsThePlayPackAndTheCopiedPack() {
        val play = folder.newFolder("play")
        val managed = folder.newFolder("managed")
        val pack = requireNotNull(PlayRegionalAssetPack.ofBasemapFolder(BasemapPackFolder("hongkong"))).packName
        var there = emptyMap<String, File>()
        val asked = mutableListOf<String>()
        val files = RealRailwayFiles.onDevice({ asked += it; byteArrayOf(1) }, managed) { there }
        assertEquals(1, files.read(RealRailwayMap.TAIWAN, "a.json")?.size)
        assertEquals(listOf("realrailways/a.json"), asked)
        assertNull(files.read(RealRailwayMap.HONG_KONG, "a.json"))
        managed.resolve("hongkong").mkdirs()
        managed.resolve("hongkong/a.json").writeBytes(ByteArray(2))
        assertEquals(2, files.read(RealRailwayMap.HONG_KONG, "a.json")?.size)
        // Found as soon as Play has it, without another start.
        play.resolve("mappacks/hongkong").mkdirs()
        play.resolve("mappacks/hongkong/a.json").writeBytes(ByteArray(3))
        there = mapOf(pack to play)
        assertEquals(3, files.read(RealRailwayMap.HONG_KONG, "a.json")?.size)
        assertNull(RealRailwayFiles.onDevice({ throw IOException("gone") }, null) { there }.read(RealRailwayMap.TAIWAN, "a.json"))
    }

    // The tables written from Swift

    @Test fun coloursAndIslandPlatformsAreIOSs() {
        val swift = swift("RealRailways") + swift("OverseasMaps")
        val lines = Regex("\"([a-z]+\\|[A-Z0-9_]+)\": (?:RealRailways\\.)?RGB\\(0x([0-9A-F]{6})\\)").findAll(swift).associate { it.groupValues[1] to it.groupValues[2].toInt(16) }
        assertTrue("${lines.size}", lines.size >= RealRailwayColours.lines.size)
        for ((key, colour) in lines) assertEquals(key, colour, RealRailwayColours.lines[key])
        val systems = Regex("System\\(id: \"([a-z_]+)\"[^\\n]*operatorColor: RGB\\(0x([0-9A-F]{6})\\)").findAll(swift)
            .associate { it.groupValues[1] to it.groupValues[2].toInt(16) }
        for ((system, colour) in RealRailwayColours.systems) assertEquals(system, colour, systems[system])
        val island = Regex("\"(tra_sched\\|[^\"]+)\"").findAll(swift("RealStationPlatformTypes").substringAfter("static let island: Set<String> = [").substringBefore("\n    ]"))
            .map { it.groupValues[1] }.toSet()
        assertEquals(island, RealStationPlatformTypes.island)
    }

    @Test fun theEightDepotsAreLaidOnIOSsTracks() {
        val waveE1 = swift("RealLineDepotTracesTaiwanWaveE1")
        val tandem = swift("RealLineDepotTracesTandem")
        for ((name, file, site) in listOf(
            Triple("danhai", tandem, RealLineDepotTracesTandemEngine.danhaiOnRealTracks), Triple("muzha", tandem, RealLineDepotTracesTandemEngine.muzhaOnRealTracks),
            Triple("neihu", tandem, RealLineDepotTracesTandemEngine.neihuOnRealTracks),
            Triple("tomiai", swift("RealLineDepotTracesPhase2g2i"), RealLineDepotTracesTandemEngine.tomiaiOnRealTracks),
            Triple("hineno", swift("RealLineDepotTracesKansaiPhase2h"), RealLineDepotTracesTandemEngine.hinenoOnRealTracks),
            Triple("thsrWuri", waveE1, RealLineDepotTracesTHSREngine.thsrWuriOnRealTracks),
            Triple("thsrYanchao", waveE1, RealLineDepotTracesTHSREngine.thsrYanchaoOnRealTracks),
            Triple("thsrZuoying", swift("RealLineDepotTracesTHSRZuoying"), RealLineDepotTracesTHSREngine.thsrZuoyingOnRealTracks),
        )) {
            val text = file.substringAfter("static let $name = RealLineDepotTrace(").substringBefore("static let ")
            val nodes = Regex("Node\\(([0-9.]+), ([0-9.]+), \\.([a-z]+)\\)").findAll(text).map { it.groupValues.drop(1) }.toList()
            assertTrue(name, nodes.size > 20)
            assertEquals(name, nodes.map { (latitude, longitude, level) -> Triple(latitude.toDouble(), longitude.toDouble(), level) }, site.traced.nodes.map { Triple(it.latitude, it.longitude, it.level.name) })
            val berths = Regex("Berth\\(way: (\\d+), nodes: \\[([^]]+)]").findAll(text).map { it.groupValues[1].toLong() to it.groupValues[2].split(", ").map(String::toInt) }.toList()
            assertEquals(name, berths, site.traced.berths.map { it.way to it.nodes })
        }
    }

    /** `testOfficialFaresAndOperatingDistance`, whose table is read from the Swift test. */
    @Test fun theKyushuShinkansensFaresAreIOSs() {
        val table = repository.resolve("Tests/GamePresentationTests/KyushuShinkansenSouthTests.swift").readText().substringAfter("let expectedJpy").substringBefore("\n        ]")
        val fares = Regex("\\(\"([^\"]+)\", \"([^\"]+)\", ([0-9_]+)\\)").findAll(table).map { it.groupValues.drop(1) }.toList()
        assertEquals(23, fares.size)
        for ((a, b, yen) in fares) {
            val fare = KyushuShinkansenFaresEngine.money(yen.replace("_", "").toLong())
            assertEquals("$a-$b", fare, KyushuShinkansenFaresEngine.fare(a, b))
            assertEquals("$b-$a", fare, KyushuShinkansenFaresEngine.fare(b, a))
        }
    }

    // What each map sells

    @Test fun aNewTaiwanGameSellsTheTenLinesOnItsMap() {
        val world = taiwan()
        val source = opened(world)
        assertEquals(
            listOf(
                listOf("tra:LIUJIA"), listOf("ntdlrt:V", "ntdlrt:VB"), listOf("ntalrt:K"), listOf("trtc:R_XBT"), listOf("trtc:G_XBT"),
                listOf("sanying:LB"), listOf("trtc:BR"), listOf("trtc:Y"), listOf("tymc:A"),
            ),
            source.sold(world),
        )
        assertEquals(listOf("tra:NEIWAN", "thsr_sched:THSR"), source.sale(world).partlyOnTheMap.map { it.id })
        // One after another in one game, as a player does.
        var game = world
        for (id in listOf("tra:LIUJIA", "ntdlrt:V", "trtc:R_XBT", "trtc:BR", "trtc:Y")) game = buy(game, id, source)
        assertEquals(6, game.acquisitions.size)
        assertEquals(listOf(listOf("ntalrt:K"), listOf("trtc:G_XBT"), listOf("sanying:LB"), listOf("tymc:A")), source.sold(game))
    }

    @Test fun theBranchLinesAndTheRingAreBoughtOnTheWholeOfTaiwan() {
        val world = wholeTaiwan()
        val source = opened(world)
        assertEquals(26, source.sale(world).lines.size)
        assertTrue(source.sale(world).partlyOnTheMap.isEmpty())
        val jiji = buy(world, "tra:JIJI", source)
        assertEquals(setOf("二水", "源泉", "濁水", "龍泉", "集集", "水里", "車埕"), jiji.lines.single().stops.mapTo(HashSet()) { stop -> jiji.stations.first { it.id == stop }.name })
        buy(world, "tra:PINGXI", source)
        // Both rings stand on a strip yard (`RealLineDepotStrip`).
        buy(world, "krtc:C", source)
    }

    /** The longest line sold on Taiwan, station names in three languages. */
    @Test fun theHighSpeedRailIsBoughtOnTheWholeOfTaiwan() {
        val bought = buy(wholeTaiwan(), "thsr_sched:THSR")
        assertEquals(12, bought.lines.single().stops.size)
        assertTrue(bought.trains.all { bought.lines.single().assignedTrains.contains(it.id) })

        // Decision 2548: with its three depots on their real tracks, as iOS lays them, Yanchao's once.
        val yards = bought.stations.filter { it.isDepot }
        assertEquals(
            mapOf("南港留置線" to 10, "烏日基地" to 10, "左營機廠" to 21, "燕巢總機廠" to 6),
            yards.associate { yard -> yard.name to bought.network.platforms.count { it.station == yard.id.rawValue } },
        )
        assertEquals(4, yards.size)
        assertEquals(4, bought.lines.single().depots.size)

        // Decisions 2290 and 2377: over the real tracks at Miaoli and Changhua, and beside Chiayi's
        // platforms, metres to the south-east of the station's middle, as iOS's `HighSpeedStationTracks`.
        val frame = CatalogWorldFrame(CatalogGeoAnchor(236_500_000, 1_209_500_000), CatalogWorldBounds(26_000_000, 26_000_000))
        val nodes = bought.network.nodes.associate { it.id to it.position }
        val edges = bought.network.edges.associateBy { it.id }
        for ((name, middle, across, tracks) in listOf(
            Tracks("苗栗", 24.605436 to 120.825565, 23.0 to 48.0, listOf(-17.115, -10.615, -5.615, 0.885)),
            Tracks("彰化", 23.8743 to 120.5747, 2.0 to 3.0, listOf(31.76, 39.76, 44.76, 49.76)),
            Tracks("嘉義", 23.459199 to 120.323273, 329.55 to 15.28, listOf(46.01, 52.01, 57.01, 63.01)),
        )) {
            val origin = frame.worldPosition(middle.first, middle.second)
            val station = bought.stations.single { it.name == name && !it.isDepot }
            val found = bought.network.platforms.filter { it.station == station.id.rawValue }.map { platform ->
                val edge = edges.getValue(platform.edge)
                val out = listOf(edge.from, edge.to).map { nodes.getValue(it) }.map { at ->
                    ((at.x - origin.x) * across.first + (at.y - origin.y) * across.second) / hypot(across.first, across.second) / 64
                }
                assertEquals("$name: straight along its platform", out.first(), out.last(), 0.5)
                out.average()
            }.sorted()
            assertEquals(name, 4, found.size)
            for ((at, real) in found.zip(tracks)) assertEquals("$name $found", real, at, 0.6)
        }
    }

    private data class Tracks(val name: String, val middle: Pair<Double, Double>, val across: Pair<Double, Double>, val tracks: List<Double>)

    // The high-speed demo (decision 2354)

    /** A new whole-Taiwan game for the demo, and what was asked of it. */
    private inner class DemoHost : HighSpeedDemoEngine.DemoHost {
        val calls = ArrayList<String>()

        override fun newGame(cost: Money, eventSeed: UInt) = world(236_116_811, 1_206_500_000, 18_278_391, 24_938_704).apply {
            economy = economy.copy(balance = Money(900_000_000) + cost)
            cityRequests = CityRequests(eventSeed)
        }

        override fun advance(world: GameWorld, ticks: Int): GameErrorOutcome<Unit> {
            calls += "advance $ticks ${world.clock.speed.rawValue}"
            return GameErrorOutcome.Done(Unit)
        }

        override fun readLand(world: GameWorld) {
            calls += "land"
        }
    }

    private fun demoSource(realDepots: Boolean = true, files: RealRailwayFiles = AndroidRealLineSourceTest.files) =
        AndroidRealLineSource(files, chinese, { it() }, {}, HighSpeedDemoEngine.FreeOfMonthlyFee(AndroidRealLineEnvironment, realDepots))

    /** Decision 2576: the demo uses the bought line's real OSM depots by default, as iOS's `testTheDemoHasTheBoughtLinesRealDepots`. */
    @Test fun theHighSpeedDemoHasTheBoughtLinesRealDepots() {
        val host = DemoHost()
        val source = demoSource().also { assertTrue(it.prepare(host.newGame(Money(0), 7u)) {}) }
        val demo = (HighSpeedDemoEngine.bought(host, source, 7u) as HighSpeedDemoEngine.Outcome.Done).value
        assertEquals(
            mapOf("南港留置線" to 10, "烏日基地" to 10, "燕巢總機廠" to 6, "左營機廠" to 21),
            demo.stations.filter { it.isDepot }.associate { yard -> yard.name to demo.network.platforms.count { it.station == yard.id.rawValue } },
        )
        assertEquals(4, demo.lines.single().depots.size)
        assertEquals(40, demo.trains.size)
    }

    /** iOS's `HighSpeedDemoIsTheBoughtLineTests`: the demo is the line as the player buys it, to the last node. */
    @Test fun theHighSpeedDemoIsTheLineAsBought() {
        val host = DemoHost()
        val source = demoSource().also { assertTrue(it.prepare(host.newGame(Money(0), 7u)) {}) }
        val demo = (HighSpeedDemoEngine.make(host, source, 7u) as HighSpeedDemoEngine.Outcome.Done).value
        val game = host.newGame(Money(900_000_000_000_000), 7u)
        val bought = buy(game, "thsr_sched:THSR")

        assertEquals(bought.stations, demo.stations)
        assertEquals(listOf("南港留置線", "烏日基地", "左營機廠", "燕巢總機廠").sorted(), demo.stations.filter { it.isDepot }.map { it.name }.sorted())
        assertEquals(bought.network.nodes, demo.network.nodes)
        assertEquals(bought.network.edges, demo.network.edges)
        assertEquals(bought.network.platforms, demo.network.platforms)
        assertTrue("${demo.network.edges.size}", demo.network.edges.size > 1_000)
        assertEquals("stops, runs, depots and sets", bought.lines, demo.lines)
        assertEquals(202, demo.lines.single().runs.size)
        assertEquals(bought.trains, demo.trains)
        assertEquals(40, demo.trains.size)

        // The same rules, but for traffic control and the city's requests.
        fun rules(world: GameWorld) = listOf(
            world.blockSections, world.realisticOperation, world.curveSpeedLimits, world.keepLeft, world.realCarLengths, world.rollingStockEconomics, world.flexDispatch,
        )
        assertEquals(rules(bought), rules(demo))
        assertTrue(rules(demo).all { it })
        assertTrue(bought.isTrafficControlEnabled)
        assertFalse(demo.isTrafficControlEnabled)
        assertNotNull(bought.cityRequests)
        assertNull(demo.cityRequests)

        // For nothing: a new game's money, no monthly fee, and the real fares.
        assertEquals(Money(900_000_000), demo.economy.balance)
        assertEquals(Money(0), demo.acquisitions.single().monthlyFee)
        assertEquals(Money(RealLineAcquisitionEngine.monthlyFee("thsr_sched:THSR")), bought.acquisitions.single().monthlyFee)
        assertTrue(bought.acquisitions.single().monthlyFee > Money(0))
        assertEquals("each two of the twelve", 66, demo.accounts.highSpeedFares.size)

        // Opened at 07:00, its land read in before the first set leaves.
        assertEquals(listOf("advance 33 fast", "land", "advance 9 fast"), host.calls)
        assertEquals(GameSpeed.NORMAL, demo.clock.speed)
        assertNull(GameWorldCodableEngine.invariantViolation(demo))
    }

    @Test fun thereIsNoHighSpeedDemoWithoutItsData() {
        val host = DemoHost()
        val source = demoSource { _, _ -> null }
        source.prepare(host.newGame(Money(0), 1u)) {}
        assertEquals(HighSpeedDemoEngine.Failure.NO_HIGH_SPEED_RAIL, (HighSpeedDemoEngine.make(host, source) as HighSpeedDemoEngine.Outcome.Failed).failure)
        assertTrue(host.calls.isEmpty())
    }

    @Test fun hongKongSellsFiveAndKeepsTheAirportExpressPlain() {
        val world = hongKong()
        val source = opened(world)
        assertEquals(
            listOf(listOf("hkmtr:TCL"), listOf("hkmtr:EAL_LMC"), listOf("hkmtr:TKL_LHP"), listOf("hkmtr:SIL"), listOf("hkmtr:DRL")),
            source.sold(world),
        )
        var game = world
        for (id in listOf("hkmtr:TCL", "hkmtr:DRL")) game = buy(game, id, source)
        assertEquals(2, game.acquisitions.size)
        val catalog = listOf(plain("hkmtr:TCL"), plain("hkmtr:AEL"))
        assertEquals(listOf("hkmtr:AEL"), RealLineDesk.State(source.sale(world).bundles).listed(catalog).map { it.key })
    }

    @Test fun kyushuSellsSeventeenAndSanyoFollowsTheKyushuShinkansen() {
        val world = kyushu()
        val source = opened(world)
        assertEquals(17, source.sale(world).lines.size)
        buy(world, "fksubway:K", source)
        buy(world, "nagasakitram:1", source)
        val sanyo = source.sale(world).lines.first { it.id == "sanyoshinkansen:SY" }
        assertEquals(RealLineAcquisitionPlanning.Problem.NEEDS_HOST, source.offer(world, sanyo).problem)
    }

    @Test fun kansaiSellsFifteenAndLaysItsLoopLine() {
        val world = kansai()
        val source = opened(world)
        assertEquals(15, source.sale(world).lines.size)
        assertTrue(source.sale(world).lines.none { it.id == "jrwest:HRK" })
        buy(world, "jrwest:O", source)
        buy(world, "hanshin:HS", source)
    }

    /** Decision 2549: whichever is bought first, the JR Kyoto and Kobe Lines have four tracks, and the special rapids run on the outer two. */
    @Test fun theKyotoAndKobeLinesHaveFourTracks() {
        for (order in listOf(listOf("jrwest:A"), listOf("hankyu:HK", "jrwest:A"), listOf("jrwest:O", "jrwest:A"))) {
            val world = order.fold(kansai()) { world, id -> buy(world, id) }
            val owned = world.acquisitions.single { it.realLine == "jrwest:A" }
            val line = world.lines.single { it.id.rawValue == owned.line }
            val (expresses, stopping) = line.runs.partition { it.lane == LineRunsEngine.RunLane.EXPRESS }
            assertEquals("$order", listOf(150, 346), listOf(expresses.size, stopping.size))
            val track = owned.track.orEmpty().toSet()
            fun platforms(name: String) = world.stations.single { it.name == name && it.id in line.stops }.let { station ->
                world.network.platforms.filter { it.station == station.id.rawValue && it.edge in track }
            }
            for (name in listOf("高槻", "新大阪", "大阪", "尼崎", "三之宮")) assertEquals("$order $name", 4, platforms(name).size)
            for (name in listOf("桂川", "山崎", "摩耶")) assertEquals("$order $name", 2, platforms(name).size)
            // Every leg of a special rapid ends at a platform no stopping train is sent to.
            val (fast, others) = line.routePreferences.partition { it.lane == LineRunsEngine.RunLane.EXPRESS }
            val legs = expresses.flatMap { it.calls.zipWithNext() }.toSet()
            assertEquals("$order", legs, fast.map { it.from to it.to }.toSet())
            val kept = fast.map { it.platform }.toSet()
            assertTrue("$order", others.none { it.platform in kept || it.alternates.any(kept::contains) })
            // All four tracks are at one height.
            val height = platforms("高槻").map { requireNotNull(world.network.node(requireNotNull(world.network.edge(it.edge)).from)).position.z }
            assertEquals("$order", 1, height.toSet().size)
        }
    }

    /** Decision 2459: whichever is bought first, Hankyu's tunnel is under the JR Kyoto Line at Oyamazaki. */
    @Test fun hankyuPassesUnderTheKyotoLineAtOyamazaki() {
        for (order in listOf(listOf("jrwest:A", "hankyu:HK"), listOf("hankyu:HK", "jrwest:A"))) {
            val world = order.fold(kansai()) { world, id -> buy(world, id) }
            val anchor = requireNotNull(world.geoAnchor)
            val place = CatalogWorldFrame(CatalogGeoAnchor(anchor.latitude, anchor.longitude), world.geoAnchorBounds ?: world.bounds)
                .worldPosition(34.89438, 135.68294)
            fun heights(id: String) = world.acquisitions.single { it.realLine == id }.track.orEmpty().flatMap { track ->
                val edge = requireNotNull(world.network.edge(track))
                val (from, to) = listOf(edge.from, edge.to).map { requireNotNull(world.network.node(it)).position }
                val geometry = requireNotNull(TrackGeometry.of(from, to, edge.curve, edge.profile))
                (0L..geometry.length step 256L).map { geometry.location(it).position }
                    .filter { hypot(it.x - place.x, it.y - place.y) < 40 * 64 }.map { it.z }
            }
            val over = (heights("jrwest:A").min() - heights("hankyu:HK").max()) / 64.0
            assertTrue("$order: $over m", over >= 7.9)
        }
    }

    @Test fun rovaniemiSellsBothItsLinesTogether() {
        val world = rovaniemi()
        val source = opened(world)
        assertEquals(listOf(listOf("vr:KJA", "vr:MUL")), source.sold(world))
        buy(world, "vr:KJA", source)
    }

    // Without the files

    @Test fun aMapWithoutItsPackSellsNothing() {
        val world = kyushu()
        for (broken in listOf<(String) -> ByteArray?>(
            { null },
            { name -> if (name == RealRailwayData.METRO_RUNS) null else files.read(RealRailwayMap.KYUSHU, name) },
            { name -> files.read(RealRailwayMap.KYUSHU, name)?.let { it.copyOf(it.size / 2) } },
            { ByteArray(0) }, { "[]".encodeToByteArray() }, { throw IllegalStateException("unreadable") },
        )) {
            val problems = mutableListOf<String>()
            val source = source({ map, name -> if (map == RealRailwayMap.KYUSHU) broken(name) else files.read(map, name) }, problems)
            var done = 0
            assertTrue(source.prepare(world) { done++ })
            assertEquals(1, done)
            assertEquals(problems.toString(), 1, problems.size)
            assertTrue(source.sale(world).bundles.isEmpty())
            val line = RealLineAcquisitionEngine.overseasLines.first { it.network == "KM" }.line(emptyList(), null)
            assertEquals(RealLineAcquisitionPlanning.Problem.MISSING_DATA, source.offer(world, line).problem)
        }
        // A pack that comes in later is read the next time the lines are looked at.
        var there = false
        val source = source({ map, name -> if (there) files.read(map, name) else null })
        source.prepare(world) {}
        there = true
        assertTrue(source.prepare(world) {})
        assertEquals(17, source.sale(world).lines.size)
        assertFalse(source.prepare(world) {})
    }

    @Test fun aBlankMapAndAnotherPlaceAreNotRead() {
        val source = source({ _, _ -> throw AssertionError("read") })
        val blank = GameWorld(CatalogWorldBounds(400_000, 400_000), GameEconomy(Money(1)))
        assertFalse(source.prepare(blank) {})
        assertFalse(source.prepare(world(356_800_000, 1_397_600_000, 4_194_304, 4_194_304)) {})
        assertTrue(source.sale(blank).bundles.isEmpty())
    }

    @Test fun onlyTheMapInPlayIsKept() {
        val waiting = mutableListOf<() -> Unit>()
        val source = AndroidRealLineSource(files, chinese, { waiting += it })
        val told = mutableListOf<String>()
        assertTrue(source.prepare(rovaniemi()) { told += "Rovaniemi" })
        assertTrue(source.prepare(rovaniemi()) { told += "again" })
        assertTrue(source.prepare(hongKong()) { told += "Hong Kong" })
        assertEquals(2, waiting.size)
        waiting.reversed().forEach { it() }
        assertEquals(listOf("Hong Kong"), told)
        assertEquals(1L, source.railways)
        assertEquals(5, source.sale(hongKong()).lines.size)
        assertTrue(source.sale(rovaniemi()).lines.isEmpty())
    }

    // In place of the plainer lines

    private fun plain(key: String, owned: Boolean = false) = BuyableLineSummary(
        key = key, code = "", defaultName = key, colorRgb = 0, stationCount = 2, trackLengthMetres = 1, costCents = 1, isOwned = owned,
        isAffordable = true, isElevated = false, isLightRail = false, isUnderground = false, initialTrains = 1, carsPerTrain = 1, defaultHeadwayMinutes = 10,
    )

    /** The world handed over as a save, always the same. */
    private class Bridge(world: GameWorld) : SaveBridge {
        val save = SavedGameEngine.encodeToString(SavedGameEngine.SavedGame(world)) { GameWorldCodableEngine.encodeToJson(it) }.encodeToByteArray()
        override fun load(save: ByteArray) = error("load")
        override fun free(world: Long) = Unit
        override fun hasMap(world: Long) = true
        override fun suspendedImport(world: Long, sidecar: ByteArray) = -2
        override fun saveWorld(world: Long) = save
        override fun suspendedExport(world: Long): ByteArray? = null
    }

    @Test fun aRealLineTakesThePlaceOfThePlainOneOfItsName() {
        val waiting = mutableListOf<() -> Unit>()
        val desk = RealLineDesk(AndroidRealLineSource(files, chinese, { waiting += it }), Bridge(taiwan()), { it() }, { it() })
        val catalog = listOf("tymc:A", "trtc:BL", "trtc:R", "trtc:BR").map { plain(it) }
        // Nothing asked for yet, then on their way: the lines about to be sold for real are not shown plain first.
        assertEquals(catalog, desk.state.value.listed(catalog))
        desk.look(1)
        assertTrue(desk.state.value.preparing)
        assertEquals(listOf("trtc:BL", "trtc:R"), desk.state.value.listed(catalog).map { it.key })
        waiting.removeAt(0)()
        val state = desk.state.value
        assertFalse(state.preparing)
        assertEquals(listOf("trtc:BL", "trtc:R"), state.listed(catalog).map { it.key })
        assertEquals(9, state.forSale(catalog).size)
        // One the company built from the plain list stays, and is not sold again beside it.
        val built = catalog.map { if (it.key == "trtc:BR") it.copy(isOwned = true) else it }
        assertEquals(listOf("trtc:BL", "trtc:R", "trtc:BR"), state.listed(built).map { it.key })
        assertTrue(state.forSale(built).flatten().none { it.id == "trtc:BR" })
        for (list in listOf(catalog, built)) {
            val shown = state.listed(list).map { it.key } + state.forSale(list).flatten().map { it.id }
            assertEquals(shown.toSet().size, shown.size)
        }
    }

    @Test fun withoutItsPackAMapKeepsThePlainList() {
        val desk = RealLineDesk(source({ _, _ -> null }), Bridge(kansai()), { it() }, { it() })
        val catalog = listOf(plain("jrwest:O"), plain("hankyu:HK", owned = true))
        desk.look(1)
        assertFalse(desk.state.value.preparing)
        assertEquals(catalog, desk.state.value.listed(catalog))
        assertTrue(desk.state.value.forSale(catalog).isEmpty())
    }

    @Test fun railwaysReadForAGameSinceLeftListNothing() {
        val waiting = mutableListOf<() -> Unit>()
        val desk = RealLineDesk(AndroidRealLineSource(files, chinese, { waiting += it }), Bridge(rovaniemi()), { it() }, { it() })
        desk.look(1)
        desk.worldChanged()
        waiting.removeAt(0)()
        assertEquals(RealLineDesk.State(), desk.state.value)
        desk.look(2)
        assertEquals(listOf(listOf("vr:KJA", "vr:MUL")), desk.state.value.bundles.map { bundle -> bundle.map { it.id } })
    }

    /** The shapes kept while a line is laid are those worked out afresh. */
    @Test fun aShapeKeptIsTheShapeWorkedOut() {
        val world = buy(rovaniemi(), "vr:KJA")
        val shapes = GameWorldEngine.TrackShapes()
        repeat(2) {
            val kept = GameWorldEngine.toClearanceNetwork(world.network, shapes)
            val fresh = GameWorldEngine.toClearanceNetwork(world.network)
            for (edge in world.network.edges) {
                assertEquals(fresh.shape(edge.id.number)?.geometry?.length, kept.shape(edge.id.number)?.geometry?.length)
                assertEquals(world.network.geometry(edge.id)?.length, shapes.track(world.network, edge.id)?.length)
            }
        }
    }
}
