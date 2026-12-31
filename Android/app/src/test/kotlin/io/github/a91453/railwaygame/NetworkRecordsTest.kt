package io.github.a91453.railwaygame

import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import io.github.a91453.railwaygame.NetworkExtremes.Direction
import io.github.a91453.railwaygame.ui.panels.NetworkExtremesPresentation.Kind
import io.github.a91453.railwaygame.ui.panels.NetworkExtremesPresentation.Target
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardModel
import io.github.a91453.railwaygame.ui.panels.buildNetworkExtremesPresentation
import io.github.a91453.railwaygame.ui.panels.buildNetworkPostcardModel
import java.io.File
import java.io.IOException
import java.lang.reflect.Proxy
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.coroutines.cancellation.CancellationException
import kotlin.math.cos
import kotlin.math.sin
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Decision 2034: from the running game to its records, the map, the postcard and another app. */
class NetworkRecordsTest {
    @get:Rule
    val cache = TemporaryFolder()

    // A small game: a trunk of three stations, a branch from its middle, a freight line and a depot.

    private fun place(index: Int, name: String, x: Float, z: Float, isDepot: Boolean = false) =
        StationPlace(name, longitude = 121.5 + x / 100_000, latitude = 25.0 - z / 110_000, isDepot = isDepot, sceneX = x, sceneZ = z, index = index)

    private val north = place(0, "North", 0f, -9_000f)
    private val middle = place(1, "Middle", 500f, 0f)
    private val south = place(2, "South", 0f, 5_000f)
    private val east = place(3, "East", 4_000f, 100f)
    private val depot = place(4, "Depot", -90_000f, 90_000f, isDepot = true)
    private val stations = listOf(north, middle, south, east, depot)

    private fun line(
        index: Int, id: Long, name: String, yesterday: Long = 0, today: Long = 0, isFreight: Boolean = false, code: String = "", rgb: Int = -1,
    ) = LineSummary(
        index = index, id = id, name = name, code = code, colorRgb = rgb, isRing = false, isFreight = isFreight, isHighSpeed = false,
        hasRuns = false, isOpenNow = false, stopCount = 0, assignedTrains = 0, activeTrains = 0, lateTrains = 0, maxLatenessSeconds = 0,
        headwayMinutes = -1, currentRiders = 0, waitingAlongLine = 0, todayBoardings = today, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayBoardings = yesterday, yesterdayRevenueCents = 0, yesterdayCostCents = 0, recordedPunctualityPermille = -1, runCount = 0,
        serviceLevel = ServiceLevelKind.CLOSED,
    )

    private val trunk = line(0, 11, "Trunk", yesterday = 20, today = 9_999, code = "T", rgb = 0x112233)
    private val branch = line(1, 12, "Branch", yesterday = 1_500)
    private val freight = line(2, 13, "Freight", yesterday = 90_000, isFreight = true)

    private val stops = mapOf(0 to listOf(0, 1, 2), 1 to listOf(1, 3), 2 to listOf(0, 3))
    private val legs = mapOf<Int, List<Long?>>(0 to listOf(9_100, 5_100), 1 to listOf(3_600), 2 to listOf(99_000))

    /** [GameCoreNative.lineStops]: six numbers a stop, the station's index first. */
    private fun stopRows(line: Int): LongArray = stops.getValue(line).flatMap { listOf(it.toLong(), 7L, 7L, 7L, 7L, 7L) }.toLongArray()

    /** [GameCoreNative.lineCapacityJson], as decision 1736 writes it. */
    private fun capacity(index: Int, lengths: List<Long?>): ByteArray = """
        {"schema":1,"lineId":1,"lineIndex":$index,"name":"L","code":null,"isLoop":false,"isFreight":false,"hasFixedTimetable":false,
        "trafficControl":true,"assignedTrains":0,"maximumTrains":null,"roundTripSeconds":null,"dwellSeconds":null,"terminalDwellSeconds":null,
        "currentHeadwayMinutes":null,"singleTrackLegCount":0,"isSingleTrackBottleneck":false,"legs":[${
        lengths.joinToString(",") {
            """{"fromStation":1,"fromStationName":"A","toStation":2,"toStationName":"B","lengthMetres":$it,"tracks":2,"isSingleTrack":false,"travelSeconds":null}"""
        }
    }]}""".trimIndent().toByteArray()

    private fun economy(yesterday: Long = 0, stations: Int = 0, trains: Int = 0) = WorldEconomySummary(
        balanceCents = 0, unlimitedFunds = false, managementMode = true, loanCents = 0, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayRevenueCents = 0, yesterdayCostCents = 0, ridersInTransit = 0, waitingTotal = 0, todayFareTrips = 77, yesterdayFareTrips = yesterday,
        lineCount = 0, passengerStationCount = stations, depotCount = 0, trainCount = trains,
    )

    /** Taiwan's, at the middle of [stations]. */
    private val taiwan = WorldRegionInfo(
        regionId = "taiwan", isJapan = false, isOpenForGameplay = true, boundsWidth = 0, boundsHeight = 0,
        anchorLatitudeE7 = 250_000_000, anchorLongitudeE7 = 1_215_000_000, portalCount = 0, neighbourCount = 0,
    )

    private fun snapshot(
        places: List<StationPlace> = stations,
        lines: List<LineSummary> = listOf(trunk, branch, freight),
        tracks: DoubleArray = DoubleArray(0),
        region: WorldRegionInfo? = null,
        seconds: Long = 0,
        economy: WorldEconomySummary? = economy(),
        stopsOf: (Int) -> LongArray? = ::stopRows,
        capacityOf: (Int) -> ByteArray? = { capacity(it, legs.getValue(it)) },
    ) = NetworkSnapshot.read(WorldMap(121.5, 25.0, tracks, places), region, seconds, economy, lines, stopsOf, capacityOf)

    private val records = NetworkRecords.of(snapshot())

    private fun postcard(records: NetworkRecords, language: AdvisorLanguage = ENGLISH, name: String = "") =
        buildNetworkPostcardModel(records.postcardInput(name, "Taiwan", "Game", "© OSM"), language)

    // The game's answers, read

    @Test
    fun aLinesStopsAndItsWholeLengthAreRead() {
        val read = snapshot()
        assertEquals(listOf(listOf(0, 1, 2), listOf(1, 3), listOf(0, 3)), read.lines.map { it.stationIndices })
        assertEquals("every stretch, once", listOf(14_200L, 3_600L, 99_000L), read.lines.map { it.lengthMetres })
        assertEquals(listOf(11L, 12L, 13L), read.lines.map { it.summary.id })
    }

    @Test
    fun aLineWithAStretchOfNoKnownLengthHasNoneRatherThanLess() {
        val read = snapshot(capacityOf = { capacity(it, listOf(9_000, null, 50)) })
        assertEquals(listOf(0L, 0L, 0L), read.lines.map { it.lengthMetres })
        assertNull(NetworkRecords.of(read).extremes.longestLine)
    }

    @Test
    fun aStopThatIsNoStationIsLeftOut() {
        val read = snapshot(lines = listOf(trunk), stopsOf = { longArrayOf(-1, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 5) })
        assertEquals(listOf(2), read.lines.single().stationIndices)
    }

    @Test
    fun aGameThatDoesNotAnswerCostsTheFigureAndNotTheGame() {
        val refusals = listOf<() -> Nothing?>({ null }, { throw UnsatisfiedLinkError("older") }, { throw IllegalStateException("no") })
        for (refuse in refusals) {
            val read = snapshot(stopsOf = { refuse() }, capacityOf = { refuse() })
            assertTrue(read.lines.all { it.stationIndices.isEmpty() && it.lengthMetres == 0L })
            val extremes = NetworkRecords.of(read).extremes
            assertNull(extremes.span)
            assertEquals("the riders are known all the same", listOf("Branch", "Trunk"), extremes.busiestLines.map { it.name })
        }
        assertEquals(0L, snapshot(lines = listOf(trunk), capacityOf = { "not JSON".toByteArray() }).lines.single().lengthMetres)
    }

    // The records of it

    @Test
    fun theRecordsAreThoseOfTheGame() {
        val extremes = records.extremes
        assertEquals(
            mapOf(Direction.NORTH to "North", Direction.SOUTH to "South", Direction.EAST to "East", Direction.WEST to "North"),
            extremes.farthest.mapValues { it.value.name },
        )
        assertEquals("not the freight line's 99 km", "Trunk" to 14_200L, extremes.longestLine?.let { it.name to it.figure })
        assertEquals("Trunk" to 3L, extremes.mostStations?.let { it.name to it.figure })
        assertEquals("yesterday's, not today's, and no freight", listOf("Branch" to 1_500L, "Trunk" to 20L), extremes.busiestLines.map { it.name to it.figure })
        assertEquals("North" to "South", extremes.span?.let { it.from.name to it.to.name })
        assertEquals("Middle" to 2, extremes.hub?.let { it.station.name to it.lines })
        assertEquals(25.0 + 9_000 / 110_000.0, extremes.farthest.getValue(Direction.NORTH).coordinate!!.latitude, 1e-7)
    }

    @Test
    fun ofTwoAsGoodTheOneBuiltFirstHoldsTheRecord() {
        val square = listOf(place(0, "A", 0f, 0f), place(1, "B", 100f, 0f), place(2, "C", 0f, 100f), place(3, "D", 100f, 100f))
        val read = snapshot(
            square.reversed(), listOf(line(0, 1, "L")),
            stopsOf = { longArrayOf(3, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) }, capacityOf = { null },
        )
        assertEquals(
            mapOf(Direction.NORTH to "A", Direction.SOUTH to "C", Direction.EAST to "B", Direction.WEST to "A"),
            NetworkRecords.of(read).extremes.farthest.mapValues { it.value.name },
        )
    }

    @Test
    fun aStationWithNoPlaceOnTheMapStopsNothing() {
        val read = snapshot(places = stations + place(5, "Lost", Float.NaN, 0f), lines = listOf(trunk), stopsOf = { stopRows(0) + longArrayOf(5, 0, 0, 0, 0, 0) })
        assertEquals("North", NetworkRecords.of(read).extremes.farthest.getValue(Direction.WEST).name)
    }

    @Test
    fun aLinesOwnColourStandsBesideIt() {
        assertEquals("a line with none has none", mapOf(11L to 0x112233), records.lineColors)
    }

    // From a record to the map

    private fun targets(kind: Kind) = buildNetworkExtremesPresentation(records.extremes, ENGLISH).blocks.single { it.kind == kind }.rows.map { it.targets }

    @Test
    fun everyRecordSaysWhereItIs() {
        assertEquals(listOf(0L, 2L, 3L, 0L), targets(Kind.FARTHEST).map { (it.single() as Target.Station).stationId })
        assertEquals("both ends", listOf(listOf(Target.Station(0, "North"), Target.Station(2, "South"))), targets(Kind.SPAN))
        assertEquals(listOf(listOf(Target.Station(1, "Middle"))), targets(Kind.HUB))
        assertEquals(listOf(listOf(Target.Line(11, "Trunk"))), targets(Kind.LONGEST_LINE))
        assertEquals(listOf(listOf(Target.Line(11, "Trunk"))), targets(Kind.MOST_STATIONS))
        assertEquals(listOf(listOf(Target.Line(12, "Branch")), listOf(Target.Line(11, "Trunk"))), targets(Kind.BUSIEST_LINES))
    }

    @Test
    fun aRecordIsFoundInTheGameAsItIsNow() {
        // A line sold before it moved the others up; the records were read earlier.
        val now = listOf(branch.copy(index = 0), trunk.copy(index = 1))
        for (row in Kind.entries.flatMap(::targets).flatten()) {
            when (val found = networkRecordPlace(row, stations, now)) {
                is NetworkRecordPlace.Station -> assertEquals(row.name, found.station.name)
                is NetworkRecordPlace.Line -> assertEquals(row.name, found.line.name)
                null -> error("${row.name} is not found")
            }
        }
        assertEquals(1, (networkRecordPlace(Target.Line(11, "Trunk"), stations, now) as NetworkRecordPlace.Line).line.index)
    }

    @Test
    fun aRecordWhoseHolderIsGoneLeadsNowhere() {
        assertNull(networkRecordPlace(Target.Line(99, "Gone"), stations, listOf(trunk)))
        assertNull(networkRecordPlace(Target.Station(99, "Gone"), stations, listOf(trunk)))
        assertNull("another station has its number", networkRecordPlace(Target.Station(1, "Gone"), stations, listOf(trunk)))
        val unplaced = listOf(place(0, "North", 0f, Float.POSITIVE_INFINITY))
        assertNull("nowhere to fly to", networkRecordPlace(Target.Station(0, "North"), unplaced, listOf(trunk)))
    }

    // The pages

    @Test
    fun theRecordsOpenedFromThePostcardGoBackToIt() {
        val postcard = NetworkRecordsPages(HudPanel.FINANCE).postcardOpened()
        assertEquals(HudPanel.POSTCARD, postcard.panel)
        val records = postcard.recordsOpened()
        assertEquals(HudPanel.RECORDS, records.panel)
        fun back(pages: NetworkRecordsPages) =
            resolveBackAction(BackNavigationState(activePanel = pages.panel, recordsOverPostcard = pages.recordsOverPostcard))
        assertEquals(BackAction.BACK_TO_POSTCARD, back(records))
        assertEquals(postcard, records.closed())
        assertEquals(BackAction.CLOSE_PANEL, back(postcard))
        assertEquals(NetworkRecordsPages(), postcard.closed())
    }

    @Test
    fun theRecordsOpenedByThemselvesCloseToTheMap() {
        val records = NetworkRecordsPages(HudPanel.FINANCE, recordsOverPostcard = true).recordsOpened()
        assertEquals("what was open an earlier time is forgotten", NetworkRecordsPages(HudPanel.RECORDS), records)
        assertEquals(NetworkRecordsPages(), records.closed())
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(BackNavigationState(activePanel = HudPanel.RECORDS)))
        // Another panel chosen from the dock over the records.
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(BackNavigationState(activePanel = HudPanel.FINANCE, recordsOverPostcard = true)))
        assertEquals(BackAction.STOP_FOLLOW, resolveBackAction(BackNavigationState(activePanel = HudPanel.RECORDS, recordsOverPostcard = true, followingTrain = true)))
    }

    @Test
    fun theGameIsReadForTheseTwoPanelsOnly() {
        assertEquals(listOf(HudPanel.RECORDS, HudPanel.POSTCARD), HudPanel.entries.filter { it.showsNetworkRecords })
    }

    // The postcard

    @Test
    fun thePostcardTellsOfTheSameMoment() {
        val read = snapshot(seconds = 11 * 86_400L + 5, economy = economy(yesterday = 12_345, stations = 4, trains = 8))
        val card = postcard(NetworkRecords.of(read), name = " Mountain Line ")
        assertEquals("Mountain Line", card.title)
        assertEquals(NetworkPostcardModel.Postmark("Taiwan", "Day 12"), card.postmark)
        assertEquals(listOf("12,345 riders yesterday", "4 stations", "3 lines", "8 trains"), card.figures.map { it.sentence })
        assertEquals(listOf("T" to "Trunk", "L12" to "Branch", "L13" to "Freight"), card.badges.map { it.code to it.name })
        assertEquals(listOf("Trunk", "North ↔ South", "Middle"), card.highlights.map { it.holder })
        assertEquals("© OSM", card.credit)
        assertEquals("Game", card.signature)
        assertNull(card.emptyNote)
        assertEquals(1L, records.postcardInput("", "", "", "").day)
    }

    @Test
    fun theAppsOwnCodeIsOnTheBadgeOfALineWithNone() {
        val read = snapshot(lines = listOf(trunk.copy(automaticCode = "HSR"), branch.copy(automaticCode = "HSR")))
        assertEquals("the player's own goes first", listOf("T", "HSR"), postcard(NetworkRecords.of(read)).badges.map { it.code })
    }

    @Test
    fun allTheTrackIsMeasuredOnTheGamesOwnMap() {
        // Two tracks side by side and a bent one, from their places on the Earth.
        val geo = SceneGeoFrame.of(taiwan, stations)!!
        fun piece(vararg points: Pair<Double, Double>) =
            listOf(points.size.toDouble()) + points.flatMap { (x, z) -> listOf(geo.longitude(x), geo.latitude(z)) }
        val tracks = piece(0.0 to 0.0, 3_000.0 to 4_000.0) + piece(10.0 to 0.0, 3_010.0 to 4_000.0) + piece(0.0 to 0.0, 1_000.0 to 0.0, 1_000.0 to 1_500.0)
        val read = NetworkRecords.of(snapshot(tracks = tracks.toDoubleArray(), region = taiwan))
        assertEquals(12_500.0, read.trackMetres, 0.5)
        assertEquals("12.5 km of track", postcard(read).figures.first().sentence)
        assertEquals("nothing laid", 0.0, records.trackMetres, 0.0)
    }

    // Its route map (decision 2353)

    @Test
    fun theRouteMapIsDrawnFromTheGamesOwnStationsAndLines() {
        val input = records.schematicInput()
        assertEquals(listOf("North", "Middle", "South", "East", "Depot"), input.stations.map { it.name })
        assertEquals("north is up: the scene's z runs south, as the picture's y", listOf(-9_000.0, 0.0, 5_000.0), input.stations.take(3).map { it.y })
        assertEquals(listOf(listOf(0L, 1L, 2L), listOf(1L, 3L), listOf(0L, 3L)), input.lines.map { it.stops })
        assertEquals("as on the key", postcard(records).badges.map { it.code }, input.lines.map { it.code })
        assertEquals("a line with no colour has the app's", listOf(0x112233, 0x1273E0, 0x219E5C), input.lines.map { it.rgb })
        assertEquals(input.lines.map { it.rgb }, postcard(records).badges.map { it.colorRgb })
        assertTrue(NetworkRecords.of(snapshot(lines = listOf(trunk.copy(isRing = true)))).schematicInput().lines.single().isRing)
        val ios = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/LineBadge.swift").readText()
        assertTrue(LineBadge.AUTOMATIC_COLORS.joinToString(", ", "automaticColors = [", "]") { "0x%06X".format(it) } in ios)

        val poster = records.workOutPoster()
        assertEquals(listOf(0L, 1L, 2L, 3L), poster.drawing.dots.map { it.station })
        val at = poster.drawing.dots.associate { it.station to it.center }
        assertTrue(at.getValue(0).y < at.getValue(1).y && at.getValue(1).y < at.getValue(2).y && at.getValue(3).x > at.getValue(1).x)
    }

    @Test
    fun theRouteMapIsWorkedOutOnceAndNotBeforeItIsAsked() {
        val fresh = NetworkRecords.of(snapshot())
        assertNull(fresh.posterOrNull)
        val poster = fresh.workOutPoster()
        assertTrue(poster === fresh.posterOrNull && poster === fresh.workOutPoster())
        val panel = StringsAndWiringTestSources.source("ui/panels/NetworkRecordsPanels.kt")
        val chosen = StringsAndWiringTestSources.source("ui/panels/PostcardModeToggle.kt")
        assertTrue("withContext(Dispatchers.Default) {" in chosen && "records.workOutPoster()" in chosen)
        assertTrue("no picture is sent without its map", "canShare = !isSharing && poster != null," in panel)
    }

    @Test
    fun theOtherMapIsWorkedOutOnceAndNotBeforeItIsAsked() {
        // Decision 2413: the track of a trunk with a bend, on the Earth.
        val geo = SceneGeoFrame.of(taiwan, stations)!!
        val bend = listOf(0.0 to -9_000.0, 500.0 to 0.0, 0.0 to 5_000.0)
        val tracks = listOf(bend.size.toDouble()) + bend.flatMap { (x, z) -> listOf(geo.longitude(x), geo.latitude(z)) }
        val fresh = NetworkRecords.of(snapshot(lines = listOf(trunk), tracks = tracks.toDoubleArray(), region = taiwan))
        var reads = 0
        val map = fresh.also { assertNull(it.mapOrNull(PostcardMapStyle.GEOGRAPHIC)) }.workOutGeographic { reads += 1; null }
        assertTrue(map === fresh.mapOrNull(PostcardMapStyle.GEOGRAPHIC) && map === fresh.workOutGeographic { reads += 1; null })
        assertEquals("the water is read once", 1, reads)
        assertNull("the one is not worked out for the other", fresh.mapOrNull(PostcardMapStyle.SCHEMATIC))
        val network = map.network!!
        assertEquals(listOf("North", "Middle", "South", "East"), network.labels.map { it.name })
        assertEquals("along the track", 3, network.strokes.single().points.size)
        assertNull(map.sea)
        assertTrue(NetworkRecords.of(snapshot(emptyList(), emptyList())).workOutGeographic { null }.isEmpty)
    }

    @Test
    fun aGameWithNothingToDrawHasAnEmptyMap() {
        for (read in listOf(snapshot(emptyList(), emptyList()), snapshot(listOf(depot), emptyList()), snapshot(emptyList(), listOf(trunk)), snapshot(listOf(depot), listOf(trunk), stopsOf = { null }))) {
            assertTrue(NetworkRecords.of(read).workOutPoster().isEmpty)
        }
        assertFalse("a station with no line yet", NetworkRecords.of(snapshot(listOf(north), emptyList())).workOutPoster().isEmpty)
    }

    // Nothing built yet, and a great deal

    @Test
    fun anEmptyGameSaysWhatToDoFirst() {
        val empty = NetworkRecords.of(snapshot(places = emptyList(), lines = emptyList(), region = taiwan))
        assertTrue(empty.extremes.isEmpty)
        for (language in listOf(ENGLISH, TRADITIONAL_CHINESE, JAPANESE)) {
            val panel = buildNetworkExtremesPresentation(empty.extremes, language)
            val card = postcard(empty, language)
            assertEquals(panel.guide!!.text, card.emptyNote)
            assertTrue(panel.blocks.isEmpty() && card.figures.isEmpty() && card.badges.isEmpty() && card.highlights.isEmpty())
            assertTrue(card.shareCaption().isNotBlank())
        }
        assertNotNull("nor does a game that says nothing of its money", postcard(NetworkRecords.of(snapshot(emptyList(), emptyList(), economy = null))).emptyNote)
    }

    @Test
    fun stationsWithoutALineHoldNoRecord() {
        assertTrue(NetworkRecords.of(snapshot(lines = emptyList())).extremes.isEmpty)
    }

    @Test(timeout = 20_000)
    fun aThousandStationsAndAHundredLinesAreComparedWhole() {
        // Round a circle, but for one far out in the south and one in the north.
        val places = List(1_000) { i ->
            val turn = i * 2 * Math.PI / 1_000
            when (i) {
                250 -> place(i, "S$i", 0f, 60_000f)
                750 -> place(i, "S$i", 0f, -30_000f)
                else -> place(i, "S$i", (cos(turn) * 20_000).toFloat(), (sin(turn) * 20_000).toFloat())
            }
        }
        val lines = List(100) { line(it, it + 1L, "Line $it", yesterday = it.toLong()) }
        val read = snapshot(
            places, lines,
            stopsOf = { index -> LongArray(60) { if (it % 6 == 0) (index * 10 + it / 6).toLong() else 0 } },
            capacityOf = { capacity(it, listOf(1_000L + it)) },
        )
        val extremes = NetworkRecords.of(read).extremes
        assertEquals("S250", extremes.farthest.getValue(Direction.SOUTH).name)
        assertEquals("S250", extremes.span!!.from.name)
        assertEquals("S750", extremes.span.to.name)
        assertEquals(listOf("Line 99", "Line 98", "Line 97"), extremes.busiestLines.map { it.name })
        assertEquals("Line 99", extremes.longestLine!!.name)
        val card = postcard(NetworkRecords.of(read))
        assertEquals("five and the rest", "+95", card.moreLines)
    }

    // The picture

    @Test
    fun thePictureIsAsWideOnEveryDevice() {
        for (width in listOf(320f, 760f, 1_080f, 2_400f)) assertEquals(1_200f, width * PostcardPicture.scale(width, width * 1.5f), 0.01f)
        assertEquals("not cut, but smaller", 4_096f, 9_000f * PostcardPicture.scale(600f, 9_000f), 0.01f)
        assertEquals(1f, PostcardPicture.scale(0f, 0f), 0f)
        val ios = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/PostcardView.swift").readText()
        assertTrue("(${"%,d".format(PostcardPicture.WIDTH_PX).replace(",", "")} by 1500 pixels)" in ios)
    }

    private fun pictures() = File(cache.root, PostcardPicture.FOLDER).listFiles().orEmpty().map { it.name }.sorted()

    @Test
    fun thePictureIsWrittenWholeAndTheOldOnesGo() {
        // The tenth is newer than the ninth, though its name sorts first.
        for (stamp in listOf(7L, 8L, 9L, 10L, 11L)) {
            val file = PostcardPicture.write(cache.root, stamp) { it.write(stamp.toInt()); true }!!
            assertEquals("network-postcard-$stamp.png", file.name)
            assertEquals(listOf(stamp.toByte()), file.readBytes().toList())
        }
        assertEquals(listOf("network-postcard-10.png", "network-postcard-11.png", "network-postcard-9.png"), pictures())
    }

    @Test
    fun aPictureThatCannotBeWrittenLeavesNothingBehind() {
        assertNull(PostcardPicture.write(cache.root, 1) { it.write(1); false })
        assertNull(PostcardPicture.write(cache.root, 2) { throw IOException("full") })
        assertEquals(emptyList<String>(), pictures())
        val file = cache.newFile("a file")
        assertNull("no folder can be made there", PostcardPicture.write(file, 3) { true })
    }

    @Test
    fun sharingSaysWhetherItWentAndNeverStopsTheGame() = runBlocking {
        val file = cache.newFile("card.png")
        val sent = mutableListOf<File>()
        assertTrue(PostcardPicture.share({ file }) { sent += it })
        assertEquals(listOf(file), sent)
        assertFalse("nothing was written", PostcardPicture.share({ null }) { sent += it })
        assertFalse(PostcardPicture.share({ throw IOException() }) { sent += it })
        assertFalse("not drawn yet", PostcardPicture.share({ throw IllegalArgumentException() }) { sent += it })
        assertFalse("no app takes it", PostcardPicture.share({ file }) { throw SecurityException() })
        assertEquals(1, sent.size)
        val left = runCatching { PostcardPicture.share({ throw CancellationException("the panel closed") }) { sent += it } }
        assertTrue("closing the panel is no failure to tell of", left.exceptionOrNull() is CancellationException)
    }

    // The name

    @Test
    fun theCompanysNameIsKeptOnTheDevice() {
        val kept = mutableMapOf<String, String?>()
        lateinit var editor: SharedPreferences.Editor
        editor = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences.Editor::class.java)) { _, method, args ->
            when (method.name) {
                "putString" -> editor.also { kept[args[0] as String] = args[1] as String? }
                "apply" -> null
                else -> error("not kept here: ${method.name}")
            }
        } as SharedPreferences.Editor
        val preferences = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) { _, method, args ->
            when (method.name) {
                "getString" -> kept[args[0] as String] ?: args[1]
                "edit" -> editor
                else -> error("not kept here: ${method.name}")
            }
        } as SharedPreferences
        val device = object : ContextWrapper(null) {
            override fun getApplicationContext(): Context = this
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences = preferences
        }
        assertEquals("", AppPreferencesStore(device).loadPostcardCompanyName())
        AppPreferencesStore(device).savePostcardCompanyName("山線鐵道")
        assertEquals("山線鐵道", AppPreferencesStore(device).loadPostcardCompanyName())
        assertEquals(mapOf("postcard_company_name" to "山線鐵道"), kept.toMap())
    }

    // The screens (no device runs here: these read how they are wired)

    private fun section(source: String, from: String, to: String): String =
        source.substringAfter(from, "").substringBefore(to).also { assertTrue("$from is not there", it.isNotEmpty()) }

    @Test
    fun thePlayerFindsBothUnderWhatTheNetworkCounts() {
        val finance = section(StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt"), "fun FinancePanelLeaf(", "private fun FinanceKeyValueRow")
        val counts = finance.indexOf("R.string.finance_network_assets_fmt")
        val records = finance.indexOf("R.string.network_records_title")
        val postcard = finance.indexOf("R.string.postcard_make")
        assertTrue(counts in 1..<records && records < postcard)
        val body = section(StringsAndWiringTestSources.source("GameScreen.kt"), "private fun PanelBody(", "private class SettingsStorageState")
        assertTrue("onOpenRecords = ops.networkRecords?.onOpenRecords," in body && "onOpenPostcard = ops.networkRecords?.onOpenPostcard," in body)
        assertTrue("HudPanel.RECORDS -> ops.networkRecords?.let { NetworkRecordsPanelLeaf(it) }" in body)
        assertTrue("HudPanel.POSTCARD -> ops.networkRecords?.let { NetworkPostcardPanelLeaf(it) }" in body)
    }

    @Test
    fun theScreenReadsOnceAsEitherOpensAndComparesOffTheMainThread() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue("LaunchedEffect(session, networkRecordsOpen) { if (networkRecordsOpen) session.requestNetworkSnapshot() }" in screen)
        assertTrue("withContext(Dispatchers.Default) { NetworkRecords.of(it) }" in screen)
        for (step in listOf("postcardOpened()", "recordsOpened()", "closed()")) assertTrue(step, "showRecordsPage(networkRecordsPages().$step)" in screen)
        assertTrue("BackAction.BACK_TO_POSTCARD -> showRecordsPage(networkRecordsPages().closed())" in screen)
        val locate = section(screen, "val locateNetworkRecord:", "val toggleFollow:")
        assertTrue("performNetworkStep(stations, networkOverviewStep(NetworkOverviewStage.HALF, hit))" in locate)
        assertTrue("activePanel = HudPanel.STATIONS" in locate && "showLineOnOverview(place.line)" in locate)
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue("another world shows none of the last one's", "_networkSnapshot.value = null" in section(session, "private fun swapActiveWorld(", "private fun run()"))
    }

    @Test
    fun aLetterOfTheNameIsNotAShortcut() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val keys = section(screen, ".onPreviewKeyEvent { event ->", "Key.Spacebar ->")
        assertTrue("if (writingText && event.key != Key.Escape) return@onPreviewKeyEvent false" in keys)
        assertTrue("onWritingChange = { writingText = it }" in screen)
        val field = section(StringsAndWiringTestSources.source("ui/panels/NetworkRecordsPanels.kt"), "private fun CompanyNameField(", "private fun PostcardLook(")
        assertTrue(".onFocusChanged { latestOnWritingChange(it.isFocused) }" in field)
        assertTrue("onDispose { latestOnWritingChange(false) }" in field)
    }

    @Test
    fun onlyThePostcardsFolderIsLentAndOnlyToTheAppChosen() {
        val main = StringsAndWiringTestSources.mainDir()
        val provider = section(File(main, "AndroidManifest.xml").readText(), "<provider", "</provider>")
        assertTrue("""android:exported="false"""" in provider && """android:grantUriPermissions="true"""" in provider)
        assertTrue("""android:authorities="${'$'}{applicationId}.shared"""" in provider)
        val paths = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File(main, "res/xml/shared_files.xml")).documentElement
        val lent = (0 until paths.childNodes.length).map { paths.childNodes.item(it) }.filterIsInstance<org.w3c.dom.Element>()
        assertEquals(listOf("cache-path" to "${PostcardPicture.FOLDER}/"), lent.map { it.tagName to it.getAttribute("path") })
        val panel = StringsAndWiringTestSources.source("ui/panels/NetworkRecordsPanels.kt")
        assertTrue("""FileProvider.getUriForFile(this, "${'$'}packageName.shared", picture)""" in panel)
        assertTrue("addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)" in panel && "WRITE_URI" !in panel)
    }

    @Test
    fun neitherPanelScrollsInsideTheHudsOwnScroller() {
        // A second scroller of the same direction inside the HUD's stops the app.
        assertFalse("verticalScroll" in StringsAndWiringTestSources.source("ui/panels/NetworkRecordsPanels.kt"))
        assertFalse("verticalScroll" in StringsAndWiringTestSources.source("ui/panels/NetworkPostcard.kt"))
    }

    @Test
    fun theWordsAreIosOwn() {
        fun strings(folder: String): Map<String, String> {
            val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
                .parse(File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings.xml")).getElementsByTagName("string")
            return (0 until nodes.length).associate { nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent }
        }
        val (english, chinese, japanese) = listOf("values", "values-zh-rTW", "values-ja").map(::strings)
        val ios = listOf("RailwayGameApp/Views/PostcardView.swift", "RailwayGameApp/Views/HUDView.swift", "Sources/GamePresentation/NetworkPostcard.swift", "Sources/GamePresentation/NetworkExtremes.swift")
            .joinToString("\n") { StringsAndWiringTestSources.repositoryFile(it).readText() }
        val translations = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations").listFiles()!!
            .filter { it.name.startsWith("Japanese_") }.flatMap { it.readLines() }.toSet()
        for (name in listOf(
            "network_records_title", "postcard_make", "postcard_title", "postcard_company_name", "postcard_company_name_default",
            "postcard_appearance", "postcard_light", "postcard_dark",
        )) {
            assertTrue(name, "language.text(\"${english[name]}\", \"${chinese[name]}\")" in ios)
            assertTrue("$name in Japanese", "${english[name]}\t${japanese[name]}" in translations)
        }
    }
}
