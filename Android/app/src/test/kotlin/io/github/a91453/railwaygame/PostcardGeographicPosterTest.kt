package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import io.github.a91453.railwaygame.PostcardSchematicInput.Line
import io.github.a91453.railwaygame.PostcardSchematicInput.Station
import io.github.a91453.railwaygame.PostcardSchematicResult.Shape
import java.io.File
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2413: the postcard's map of the lines where they really run, against
 * iOS's `NetworkPostcardTests.swift` (the same rules) and its sources (the same
 * numbers and words).
 */
class PostcardGeographicPosterTest {
    private fun track(vararg points: Pair<Double, Double>) = points.flatMap { listOf(it.first, it.second) }.toDoubleArray()

    private fun station(id: Long, x: Double, y: Double, name: String = "S$id", isDepot: Boolean = false) = Station(id, name, x, y, isDepot)

    private fun line(id: Long, vararg stops: Long, isRing: Boolean = false) = Line(id, "L$id", 0x1273E0, isRing, stops.toList())

    private fun poster(stations: List<Station>, lines: List<Line>, vararg tracks: DoubleArray) =
        PostcardGeographicPoster.of(PostcardSchematicInput(stations, lines), tracks.toList(), null, null, hasLegend = lines.isNotEmpty())

    private fun routes(stations: List<Station>, lines: List<Line>, vararg tracks: DoubleArray) = PostcardTrackRoutes.of(tracks.toList(), stations, lines)

    private fun ios(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()

    // The numbers and the words are iOS's

    @Test
    fun theNumbersAreIosOwn() {
        val network = ios("Sources/GamePresentation/PostcardNetwork.swift")
        with(PostcardNetwork) {
            for (line in listOf(
                "sharedLineWidth = $SHARED_LINE_WIDTH", "lineSpacing = $LINE_SPACING", "singleLineWidth = $SINGLE_LINE_WIDTH", "casing = $CASING",
                "trackWidth = $TRACK_WIDTH", "dotRadius = $DOT_RADIUS", "dotEdge = $DOT_EDGE", "labelSize = $LABEL_SIZE",
                "platePadding = (x: $PLATE_PADDING_X, y: $PLATE_PADDING_Y)", "edgeInset = $EDGE_INSET", "tolerance = $TOLERANCE",
                "plateCorner = $PLATE_CORNER", "plateOpacity = $PLATE_OPACITY", "hubPlateCorner = $HUB_PLATE_CORNER",
                "hubPlateOpacity = $HUB_PLATE_OPACITY", "hubPlateEdge = $HUB_PLATE_EDGE", "hubPlateEdgeOpacity = $HUB_PLATE_EDGE_OPACITY",
            )) assertTrue(line, "static let $line\n" in network)
        }
        // Decision 2610: every size's measures.
        for (stations in listOf(40, 100, 285)) with(PostcardNetwork.Density.of(stations)) {
            val case = if (stations == 285) "default:" else "case ...$stations:"
            assertEquals(
                listOf(
                    "(sharedLineWidth, lineSpacing, singleLineWidth, casing) = ($sharedLineWidth, $lineSpacing, $singleLineWidth, $casing)",
                    "(hubDotRadius, hubDotEdge, plainDotRadius, plainDotEdge) = ($hubDotRadius, $hubDotEdge, $plainDotRadius, $plainDotEdge)",
                    "(labelSize, isCompact, plainLabelRoom, plainDotEdgeOpacity) = ($labelSize, $isCompact, $plainLabelRoom, $plainDotEdgeOpacity)",
                ),
                network.substringAfter(case, "").lines().drop(1).take(3).map { it.trim() },
            )
        }
        val postcard = ios("Sources/GamePresentation/NetworkPostcard.swift")
        assertTrue("static let margin = ${PostcardRegion.MARGIN}\n" in postcard)
        assertTrue("static let tallMapNarrowest = ${PostcardPosterLayout.TALL_MAP_NARROWEST}\n" in postcard)
        assertTrue("least = Double(${PostcardRegion.LEAST.toInt()} * WorldCoordinate.unitsPerMetre)" in postcard)
        assertTrue("region.height > region.width * 1.1 ? .tall : .wide" in postcard)
        val scale = ios("Sources/GamePresentation/MapScale.swift")
        assertTrue("largestSize = 64.0" in scale && "referenceLength: Int64 = 1_024" in scale)
        assertEquals(4.0, PostcardProjection.CLOSEST, 0.0)
        val sea = ios("Sources/GamePresentation/PostcardSea.swift")
        assertTrue("cell: Double = ${PostcardSea.CELL}" in sea && "static let leastBeyond = ${PostcardSea.LEAST_BEYOND}\n" in sea)
    }

    @Test
    fun theGroundIsIosOwn() {
        val palette = ios("RailwayGameApp/Views/Palette.swift")
        val drawn = StringsAndWiringTestSources.source("ui/panels/PostcardGeographicMap.kt")
        fun colours(set: String) = Regex("""val $set = PostcardGround\((.*)\)""").find(drawn)!!.groupValues[1]
            .split(", ").map { it.removePrefix("Color(0xFF").removeSuffix(")") }
        val names = listOf("land", "water", "track", "markerFill", "ink")
        for ((i, name) in names.withIndex()) {
            assertTrue(name, "static let $name = hex(light: 0x${colours("Light")[i]}, dark: 0x${colours("Dark")[i]})" in palette)
        }
    }

    @Test
    fun theChoiceIsIosOwnInThreeLanguages() {
        val swift = ios("Sources/GamePresentation/PostcardSchematicPoster.swift")
        val japanese = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations").listFiles()!!
            .filter { it.name.startsWith("Japanese_") }.flatMap(File::readLines).toSet()
        for (say in PostcardMapStyle.entries.map { style -> { language: AdvisorLanguage -> style.title(language) } } + PostcardMapStyle::choiceTitle) {
            assertTrue(say(ENGLISH), "language.text(\"${say(ENGLISH)}\", \"${say(TRADITIONAL_CHINESE)}\")" in swift)
            assertTrue(say(JAPANESE), "${say(ENGLISH)}\t${say(JAPANESE)}" in japanese)
        }
        for (style in PostcardMapStyle.entries) assertTrue(Regex("""case ${style.key}\b""").containsMatchIn(swift))
        assertTrue("standard = PostcardMapStyle.${PostcardMapStyle.STANDARD.key}\n" in swift)
        assertEquals(PostcardMapStyle.entries, PostcardMapStyle.entries.map { PostcardMapStyle.fromKey(it.key) })
        for (unknown in listOf(null, "", "satellite")) assertEquals(PostcardMapStyle.SCHEMATIC, PostcardMapStyle.fromKey(unknown))
    }

    @Test
    fun theChoiceIsOnThePanelKeptAndOutsideThePicture() {
        val panel = StringsAndWiringTestSources.source("ui/panels/NetworkRecordsPanels.kt")
        assertTrue("PostcardModeToggle(props.mapStyle, language, props.onMapStyleChange)" in panel)
        assertTrue("rememberPostcardMap(records, props.mapStyle)" in panel)
        assertTrue("the water's credit with the water", "hasBaseMap = hasSea" in panel)
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue("loadPostcardMapStyle()" in screen && "savePostcardMapStyle(style)" in screen)
        assertTrue("PostcardModeToggle" !in StringsAndWiringTestSources.source("ui/panels/NetworkPostcard.kt"))
    }

    // The part of the world shown

    @Test
    fun theMapShowsTheNetworkWithRoomRoundIt() {
        val region = PostcardRegion.of(listOf(track(0.0 to 0.0, 10_000.0 to 2_000.0)), listOf(station(1, 5_000.0, 4_000.0)))!!
        assertEquals(PostcardRegion(-800.0, -800.0, 10_800.0, 4_800.0), region)
        val one = PostcardRegion.of(emptyList(), listOf(station(1, 100.0, 100.0)))!!
        assertEquals("a station alone is not drawn huge", 256 * 1.16, one.width, 1e-9)
        assertNull(PostcardRegion.of(emptyList(), listOf(station(1, Double.NaN, 0.0))))
    }

    @Test
    fun aTallNetworksMapIsAsNarrowAsItNeedsAndAWideOneFillsTheWidth() {
        fun map(width: Double, height: Double): Pair<Shape, Double> {
            val made = poster(listOf(station(1, 0.0, 0.0), station(2, width, height)), emptyList())
            return made.shape to PostcardPosterLayout.parts(made.shape, 0, 0, made.aspect).map.width
        }
        assertEquals(Shape.TALL to 160.0, map(1_000.0, 90_000.0))
        assertEquals(Shape.TALL to 250.0, map(9_000.0, 11_000.0))
        val (shape, width) = map(5_000.0, 10_000.0)
        assertEquals(Shape.TALL, shape)
        assertEquals(384.0 * 6_600 / 11_600, width, 1e-9)
        assertEquals(Shape.WIDE to 372.0, map(10_000.0, 10_500.0))
        assertEquals("the route map's is as wide as before", 250.0, PostcardPosterLayout.parts(Shape.TALL, 0, 0).map.width, 0.0)
    }

    @Test
    fun northIsUpAndEastIsRight() {
        val made = poster(listOf(station(1, 0.0, -5_000.0), station(2, 0.0, 5_000.0), station(3, 9_000.0, 0.0)), emptyList()).network!!
        val (north, south, east) = made.dots.map { it.from }
        assertTrue(north.y < east.y && east.y < south.y && east.x > north.x)
    }

    // Which track a line takes

    private val three = listOf(station(1, 0.0, 5.0), station(2, 5_000.0, 5.0), station(3, 10_000.0, 5.0))

    @Test
    fun aLineIsDrawnAlongItsTrackAndNotStraight() {
        // Round a bay: the track goes 3 km out of the straight way.
        val bay = track(0.0 to 0.0, 1_000.0 to 3_000.0, 4_000.0 to 3_000.0, 5_000.0 to 0.0)
        val ends = listOf(station(1, 0.0, 0.0), station(2, 5_000.0, 0.0))
        val found = routes(ends, listOf(line(1, 1, 2)), bay)
        assertEquals(listOf(PostcardStretch(1, 0, 0.0, found.pieces[0].length)), found.stretches)
        assertTrue(found.missing.isEmpty())
        val stroke = poster(ends, listOf(line(1, 1, 2)), bay).network!!.strokes.single()
        assertEquals(4, stroke.points.size)
    }

    @Test
    fun onlyThePartBetweenTheStopsIsTheLines() {
        val long = track(-4_000.0 to 0.0, 20_000.0 to 0.0)
        val found = routes(three, listOf(line(1, 1, 2, 3)), long)
        val only = found.stretches.single()
        assertEquals("one stretch through the stop between", 4_000.0 to 14_000.0, only.start to only.end)
    }

    @Test
    fun theShorterWayIsTakenAndTheBranchIsNot() {
        val found = routes(
            three.take(2), listOf(line(1, 1, 2)),
            track(0.0 to 0.0, 2_000.0 to 0.0), track(2_000.0 to 0.0, 5_000.0 to 0.0),
            track(2_000.0 to 0.0, 2_500.0 to 2_000.0, 5_000.0 to 0.0), track(2_000.0 to 0.0, 2_000.0 to -9_000.0),
        )
        assertEquals(setOf(0, 1), found.stretches.map { it.piece }.toSet())
    }

    @Test
    fun aTrainDoesNotTurnBackAtAJunction() {
        // The short way goes up a branch and back down another; the long one keeps on.
        val stations = listOf(station(1, 0.0, 0.0), station(2, 0.0, 1_000.0))
        val found = routes(
            stations, listOf(line(1, 1, 2)),
            track(0.0 to 0.0, 2_000.0 to 500.0), track(0.0 to 1_000.0, 2_000.0 to 500.0),
            track(0.0 to 0.0, -1_500.0 to 0.0, -1_500.0 to 1_000.0, 0.0 to 1_000.0),
        )
        assertEquals(listOf(2), found.stretches.map { it.piece })
    }

    @Test
    fun linesOnOneRailwayTakeOneOfItsTwoTracksAndRunSideBySide() {
        val up = track(0.0 to 0.0, 10_000.0 to 0.0)
        val down = track(10_000.0 to 10.0, 0.0 to 10.0)
        // The second line's stops are nearer the other track.
        val stations = listOf(station(1, 0.0, 4.0), station(3, 10_000.0, 4.0), station(4, 0.0, 6.0), station(5, 10_000.0, 6.0))
        val lines = listOf(line(2, 5, 4), line(1, 1, 3), line(3, 4, 5))
        val found = routes(stations, lines, up, down)
        assertEquals(listOf(0, 0, 0), found.stretches.map { it.piece })
        val network = poster(stations, lines, up, down).network!!
        assertEquals(PostcardNetwork.SHARED_LINE_WIDTH, network.lineWidth, 0.0)
        val heights = network.strokes.sortedBy { it.line }.map { it.points.first().y }
        assertEquals("in the order of their IDs, whichever way each runs", listOf(3.4, 3.4), heights.zipWithNext { a, b -> a - b }.map { Math.round(it * 10) / 10.0 })
    }

    @Test
    fun oneLineByItselfIsDrawnAtItsFullWidth() {
        val network = poster(three, listOf(line(1, 1, 2, 3)), track(0.0 to 0.0, 10_000.0 to 0.0)).network!!
        assertEquals(PostcardNetwork.SINGLE_LINE_WIDTH, network.lineWidth, 0.0)
    }

    @Test
    fun aRingClosesAndAnOpenLineDoesNot() {
        val square = arrayOf(
            track(0.0 to 0.0, 1_000.0 to 0.0), track(1_000.0 to 0.0, 1_000.0 to 1_000.0),
            track(1_000.0 to 1_000.0, 0.0 to 1_000.0), track(0.0 to 1_000.0, 0.0 to 0.0),
        )
        val corners = listOf(station(1, 500.0, 0.0), station(2, 1_000.0, 500.0), station(3, 500.0, 1_000.0), station(4, 0.0, 500.0))
        fun length(isRing: Boolean) = routes(corners, listOf(line(1, 1, 2, 3, 4, isRing = isRing)), *square).stretches.sumOf { it.end - it.start }
        assertEquals(4_000.0, length(true), 1e-6)
        assertEquals(3_000.0, length(false), 1e-6)
    }

    @Test
    fun whereTheTrackIsNotKnownTheLineGoesStraight() {
        // No track; track in two parts; a way round the whole country.
        assertEquals(2, routes(three, listOf(line(1, 1, 2, 3))).missing.size)
        val broken = routes(three, listOf(line(1, 1, 2, 3)), track(0.0 to 0.0, 5_000.0 to 0.0), track(6_000.0 to 0.0, 10_000.0 to 0.0))
        assertEquals(listOf(PostcardMissingLeg(1, 2, 3)), broken.missing)
        val far = routes(three.take(2), listOf(line(1, 1, 2)), track(0.0 to 0.0, 0.0 to 90_000.0, 5_000.0 to 90_000.0, 5_000.0 to 0.0))
        assertEquals(1, far.missing.size)
        val network = poster(three, listOf(line(1, 1, 2, 3)), track(0.0 to 0.0, 5_000.0 to 0.0), track(6_000.0 to 0.0, 10_000.0 to 0.0)).network!!
        assertEquals("the line is whole all the same", 2, network.strokes.size)
    }

    // The drawing

    @Test
    fun aDotSpansTheLinesThatCallAndADepotHasNone() {
        val stations = three + station(9, 200.0, 300.0, isDepot = true)
        val network = poster(stations, listOf(line(1, 1, 2, 3), line(2, 1, 3)), track(0.0 to 0.0, 10_000.0 to 0.0)).network!!
        assertEquals(3, network.dots.size)
        assertEquals(listOf("S1", "S2", "S3"), network.labels.map { it.name })
        fun span(dot: PostcardNetwork.Dot) = hypot(dot.from.x - dot.to.x, dot.from.y - dot.to.y)
        assertEquals("both lines", PostcardNetwork.LINE_SPACING, span(network.dots[0]), 1e-6)
        assertEquals("only one of them stops", 0.0, span(network.dots[1]), 1e-6)
    }

    @Test
    fun aStrokeMovesToItsLeft() {
        val moved = PostcardNetwork.offset(listOf(ScreenPoint(0.0, 0.0), ScreenPoint(10.0, 0.0)), 2.0)
        assertEquals("going east, left is up the screen", listOf(-2.0, -2.0), moved.map { it.y })
    }

    @Test
    fun aStraightTrackKeepsItsEndsOnlyAndABendStays() {
        val straight = List(500) { ScreenPoint(it.toDouble(), if (it % 2 == 0) 0.0 else 0.2) }
        assertEquals(listOf(straight.first(), straight.last()), PostcardNetwork.simplified(straight))
        val bend = listOf(ScreenPoint(0.0, 0.0), ScreenPoint(5.0, 4.0), ScreenPoint(10.0, 0.0))
        assertEquals(bend, PostcardNetwork.simplified(bend))
    }

    @Test
    fun namesStayOnTheMapApartAndNearestTheirOwnStation() {
        val stations = List(12) { i -> station(i + 1L, i * 2_500.0, 3_000 * sin(i / 2.0), if (i % 3 == 0) "新北投" else "Station $i") }
        val along = stations.flatMap { listOf(it.x, it.y) }.toDoubleArray()
        val made = poster(stations, listOf(Line(1, "R", 0xD93D3D, stops = stations.map { it.id })), along)
        val size = PostcardPosterLayout.parts(made.shape, 1, 0, made.aspect).map
        val labels = made.network!!.labels
        assertEquals(stations.size, labels.size)
        val dots = made.network.dots.map { it.from }
        fun box(frame: ScreenFrame) = PostcardNetwork.Box(frame.x, frame.y, frame.x + frame.width, frame.y + frame.height)
        for ((i, label) in labels.withIndex()) {
            assertTrue(label.name, PostcardNetwork.Box(0.0, 0.0, size.width, size.height).contains(box(label.frame)))
            for (other in labels.drop(i + 1)) assertFalse("${label.name} ${other.name}", box(label.frame).intersects(box(other.frame)))
            val own = box(label.frame).distance(dots[i])
            assertTrue(label.name, dots.all { box(label.frame).distance(it) >= own - 0.5 })
        }
    }

    @Test
    fun theOrderOfTheListsChangesNothing() {
        val lines = listOf(line(1, 1, 2, 3), line(2, 1, 3))
        val tracks = track(0.0 to 0.0, 10_000.0 to 0.0)
        val one = poster(three, lines, tracks).network!!
        val other = poster(three, lines.reversed(), tracks).network!!
        assertEquals(one.strokes.sortedBy { it.line }, other.strokes.sortedBy { it.line })
        assertEquals(one.dots, other.dots)
        assertEquals(one.labels, other.labels)
    }

    @Test
    fun nothingToDrawIsNoCrash() {
        assertTrue(poster(emptyList(), emptyList()).isEmpty)
        assertTrue(poster(listOf(station(1, Double.NaN, 0.0)), listOf(line(1, 1, 2))).isEmpty)
        for (made in listOf(
            poster(listOf(station(1, 0.0, 0.0)), listOf(line(1, 1))),
            poster(listOf(station(1, 0.0, 0.0), station(2, 0.0, 0.0)), listOf(line(1, 1, 2, 7)), doubleArrayOf(), doubleArrayOf(1.0, 1.0), doubleArrayOf(0.0, 0.0, 0.0, 0.0)),
            poster(listOf(station(1, 0.0, 0.0, isDepot = true)), emptyList(), doubleArrayOf(0.0, 0.0, Double.NaN, 5.0, 9.0, 9.0)),
        )) assertFalse(made.isEmpty)
    }

    // The sea

    @Test
    fun onlyWaterReachingTheEdgeIsSea() {
        // A lake in the middle of land, the sea along the left: iOS's own case.
        val wet = booleanArrayOf(true, false, false, false, false, true, false, true, false, false, true, false, false, false, false)
        assertEquals(List(3) { PostcardSea.Run(it, 0, 1) }, PostcardSea.runs(PostcardSea.sea(wet, 3, 5), 3, 5))
    }

    private val taiwan = WorldRegionInfo(
        regionId = "taiwan", isJapan = false, isOpenForGameplay = true, boundsWidth = 0, boundsHeight = 0,
        anchorLatitudeE7 = 250_000_000, anchorLongitudeE7 = 1_215_000_000, portalCount = 0, neighbourCount = 0,
    )

    @Test
    fun theSeaIsOnItsSideOfTheShoreAndALakeIsNot() {
        val geo = SceneGeoFrame.of(taiwan, emptyList())!!
        fun ring(west: Double, south: Double, east: Double, north: Double) = doubleArrayOf(west, south, east, south, east, north, west, north)
        // The sea west of 121.45, and a lake within the land.
        val water = NetworkOverviewWater("t", 121.0, 24.5, 122.0, 25.5, listOf(ring(121.0, 24.5, 121.45, 25.5), ring(121.5, 24.98, 121.52, 25.0)))
        val region = PostcardRegion(geo.sceneX(121.4), geo.sceneZ(25.05), geo.sceneX(121.6), geo.sceneZ(24.9))
        val projection = PostcardProjection(region, 372.0, 302.0)
        val sea = PostcardSea.of(water, geo, projection)
        val shore = projection.point(geo.sceneX(121.45), 0.0).x / sea.cell
        assertEquals("one run a row, from the edge to the shore", 604, sea.runs.size)
        assertTrue(sea.runs.all { it.start == 0 && kotlin.math.abs(it.end - shore) <= 1 })
        // Decision 2610: past where the water is known is what its edge is
        // there. Sea runs on, land runs on, and a river at the edge does not.
        fun past(vararg rings: DoubleArray) = PostcardSea.of(NetworkOverviewWater("t", 121.47, 24.95, 121.55, 25.02, rings.toList()), geo, projection)
        assertTrue("land all round", past().runs.isEmpty())
        val west = past(ring(121.47, 24.95, 121.50, 25.02), ring(121.52, 24.95, 121.521, 25.02))
        val coast = projection.point(geo.sceneX(121.50), 0.0).x / west.cell
        for (row in listOf(2, 300, 601)) {
            val run = west.runs.first { it.row == row }
            assertTrue("sea west of the coast, row $row", run.start == 0 && kotlin.math.abs(run.end - coast) <= 1)
        }
        assertTrue("the river ends with what is known", west.runs.none { it.row in listOf(2, 601) && it.start > 0 })
    }

    // Decision 2610: a large network

    @Test
    fun aLargeNetworksNamesAreApartWholeAndTheInterchangesComeFirst() {
        for (each in listOf(6, 14, 41, 90)) {
            val ways = listOf(1.0 to 0.1, 0.8 to 0.9, -0.2 to 1.0, -1.0 to 0.6, -0.9 to -0.5, 0.1 to -1.0, 0.9 to -0.8)
            val stations = mutableListOf(station(1, 0.0, 0.0, "中央"), station(2, 900.0, 900.0, "中央"))
            val lines = ways.mapIndexed { i, (x, y) ->
                val stops = (1..each).map { out ->
                    val id = 100L * (i + 1) + out
                    stations += station(id, x * out * 900, y * out * 900, "車站$id")
                    id
                }
                Line(i + 1L, "L$i", 0x1273E0, stops = listOf(1L) + stops)
            }
            val tracks = lines.map { line -> line.stops.flatMap { id -> stations.first { it.id == id }.let { listOf(it.x, it.y) } }.toDoubleArray() }
            val made = poster(stations, lines, *tracks.toTypedArray())
            val network = made.network!!
            val size = PostcardPosterLayout.parts(made.shape, 1, 0, made.aspect).map
            assertEquals(PostcardNetwork.Density.of(stations.size), network.density)
            assertEquals("中央", network.labels.first().name)
            assertTrue(network.labels.first().isHub)
            assertEquals("a name is written once", 1, network.labels.count { it.name == "中央" })
            assertEquals("the middle and every line's other end", 8, network.dots.count { it.isHub })
            assertTrue("${stations.size}: ${network.labels.size}", network.labels.size in 8..(if (stations.size > 100) 60 else 100))
            fun box(frame: ScreenFrame) = PostcardNetwork.Box(frame.x, frame.y, frame.x + frame.width, frame.y + frame.height)
            val inset = PostcardNetwork.EDGE_INSET
            val map = PostcardNetwork.Box(inset, inset, size.width - inset, size.height - inset).expanded(1e-6)
            for ((i, label) in network.labels.withIndex()) {
                assertTrue(label.name, map.contains(box(label.frame)))
                for (other in network.labels.drop(i + 1)) assertFalse("${label.name} ${other.name}", box(label.frame).intersects(box(other.frame)))
            }
        }
    }

    @Test
    fun aLinesMiddleIsNamedBeforeItsQuarters() {
        assertEquals(listOf(2, 1, 2, 0, 2, 1, 2), PostcardNetwork.halvings(7).toList())
    }

    @Test
    fun taiwansSeaIsOffItsCoastAndNoCityIsInIt() {
        val lines = File(StringsAndWiringTestSources.mainDir(), "assets/$NETWORK_OVERVIEW_WATER_ASSET").readLines().asSequence()
        val water = NetworkOverviewWater.at(121.5, 25.0, lines)!!
        val geo = SceneGeoFrame.of(taiwan, emptyList())!!
        val cities = mapOf("台北" to (121.517 to 25.048), "台中" to (120.685 to 24.137), "左營" to (120.307 to 22.687), "花蓮" to (121.601 to 23.993))
            .entries.mapIndexed { i, (name, at) -> station(i + 1L, geo.sceneX(at.first), geo.sceneZ(at.second), name) }
        val made = PostcardGeographicPoster.of(PostcardSchematicInput(cities, emptyList()), emptyList(), geo, water, hasLegend = false)
        assertEquals(Shape.TALL, made.shape)
        val sea = made.sea!!
        val map = PostcardPosterLayout.parts(made.shape, 0, 0, made.aspect).map
        val cells = sea.runs.sumOf { it.end - it.start }
        val all = map.width / sea.cell * map.height / sea.cell
        assertTrue("a good part, and far from all: $cells of $all", cells > all / 5 && cells < all * 4 / 5)
        for ((city, dot) in cities.zip(made.network!!.dots)) {
            val row = (dot.from.y / sea.cell).toInt()
            val column = (dot.from.x / sea.cell).toInt()
            assertFalse(city.name, sea.runs.any { it.row == row && column in it.start until it.end })
        }
    }

    // A great deal

    @Test(timeout = 60_000)
    fun aWholeCountrysNetworkIsWorkedOut() {
        // 40 lines of 25 stations out from the middle, each on two tracks in pieces a kilometre long.
        val stations = mutableListOf<Station>()
        val tracks = mutableListOf<DoubleArray>()
        val lines = List(40) { i ->
            val turn = i * Math.PI / 20
            val stops = List(25) { j ->
                val id = i * 25L + j
                val out = 2_000.0 + j * 4_000
                stations += station(id, cos(turn) * out, sin(turn) * out)
                id
            }
            for (side in listOf(-5.0, 5.0)) for (k in 0 until 98) {
                fun at(out: Double) = listOf(cos(turn) * out - sin(turn) * side, sin(turn) * out + cos(turn) * side)
                tracks += (0..20).flatMap { at(2_000.0 + k * 1_000 + it * 50) }.toDoubleArray()
            }
            Line(i.toLong(), "L$i", 0x1273E0, stops = stops)
        }
        val started = System.nanoTime()
        val made = PostcardGeographicPoster.of(PostcardSchematicInput(stations, lines), tracks, null, null, hasLegend = true)
        println("postcard map of ${stations.size} stations, ${tracks.size} pieces: ${(System.nanoTime() - started) / 1_000_000} ms")
        assertEquals(1_000, made.network!!.dots.size)
        assertEquals(40, made.network.strokes.map { it.line }.toSet().size)
    }
}
