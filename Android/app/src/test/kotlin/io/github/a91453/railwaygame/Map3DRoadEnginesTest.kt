package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine as Bed
import io.github.a91453.railwaygame.Map3DRoadBridgeBuilderEngine as Bridge
import io.github.a91453.railwaygame.Map3DRoadMarkingsEngine as Markings
import io.github.a91453.railwaygame.Map3DRoadSlopeEngine as Slope
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/**
 * Decision 2219: 1:1 Android ports of three Map3D road rule files in `Sources/GamePresentation/`:
 *
 * - `Map3DRoadBed.swift` -> [Map3DRoadBedEngine]
 * - `Map3DRoadSlope.swift` -> [Map3DRoadSlopeEngine] (decision 2255)
 * - `Map3DRoadMarkings.swift` -> [Map3DRoadMarkingsEngine]
 * - `Map3DRoadBridgeBuilder.swift` -> [Map3DRoadBridgeBuilderEngine]
 *
 * Includes:
 * 1. Raw and comment/whitespace-stripped SHA-256 source locks for all four Swift files;
 * 2. Constant locks directly parsed from the Swift sources;
 * 3. Single top-level `internal object` and JDK 17 deterministic API guards;
 * 4. Three cross-language Swift 6.4.4 golden sweeps against the unmodified `GamePresentation`
 *    module (exact IEEE-754 bit patterns, UTF-8 + LF SHA-256);
 * 5. Focused unit tests covering geometry, building guards, retaining walls, regional markings,
 *    roundabouts, street furniture, bridge clearances, multi-level hand-over, and preserved Swift
 *    edge cases.
 */
class Map3DRoadEnginesTest {
    private fun repoFile(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun swiftFile(name: String): String =
        repoFile("Sources/GamePresentation/$name")

    private fun bareSwift(source: String): String =
        source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

    private fun sha256(text: String): String = sha256(text.encodeToByteArray())

    private fun fBits(v: Float): UInt = v.toRawBits().toUInt()
    private fun dBits(v: Double): ULong = v.toRawBits().toULong()

    /** Matches Swift `Map3DScene.Builder.drawnGround(x:z:)` on a 1,024 m `GroundBlock` (17×17 corners at 64 m spacing). */
    private fun makeDrawnGround(cornerHeight: (col: Int, row: Int) -> Int): (Float, Float) -> Float {
        val side = 17
        val heights = IntArray(side * side) { idx -> cornerHeight(idx % side, idx / side) }
        fun corner(row: Int, col: Int): Float {
            val c = col.coerceIn(0, side - 1)
            val r = row.coerceIn(0, side - 1)
            return heights[r * side + c].toFloat()
        }
        return { x, z ->
            val cell = Bed.LAND_CELL_LENGTH
            val worldX = x.toDouble() * Bed.METRE
            val worldY = z.toDouble() * Bed.METRE
            val col = Bed.SwiftMath.floorInt(worldX / cell)
            val row = Bed.SwiftMath.floorInt(worldY / cell)
            val fx = (worldX / cell - col.toDouble()).toFloat()
            val fy = (worldY / cell - row.toDouble()).toFloat()
            val a = corner(row, col)
            val b = corner(row + 1, col)
            val c = corner(row + 1, col + 1)
            val d = corner(row, col + 1)
            if (fy >= fx) a + fx * (c - b) + fy * (b - a) else a + fx * (d - a) + fy * (c - d)
        }
    }

    /** Clips road segments to [bounds] and populates `groundRoads` / `bridges`, matching `Map3DBaseMap.init(roads:)`. */
    private fun baseMapFrom(
        roads: List<Bed.Road>,
        wetByBridgeIndex: Map<Int, List<Bed.Point>> = emptyMap(),
    ): Bed.BaseMapInput {
        val groundRoads = mutableListOf<Bed.GroundRoad>()
        val bridges = mutableListOf<Bed.BridgeInput>()
        for (road in roads) {
            if (road.points.size < 2) continue
            if (road.bridgeLevel > 0) {
                val idx = bridges.size
                bridges.add(
                    Bed.BridgeInput(
                        kind = road.kind,
                        level = road.bridgeLevel,
                        points = road.points,
                        isRamp = road.isRamp,
                        wet = wetByBridgeIndex[idx].orEmpty(),
                    ),
                )
            } else {
                groundRoads.add(Bed.GroundRoad(road.kind, road.points, road.isRamp))
            }
        }
        return Bed.BaseMapInput(roads = roads, groundRoads = groundRoads, bridges = bridges)
    }

    /** Samples a straight track in 16 m steps with `railLift = 0.85`, matching Swift `Map3DTrackCover`. */
    private fun straightTrackPieces(
        x0: Float,
        z0: Float,
        x1: Float,
        z1: Float,
        railZMetres: Float,
        drawnGround: (Float, Float) -> Float,
        isViaduct: Boolean = false,
        step: Float = 16f,
    ): List<Bed.TrackPiece> {
        val dx = x1 - x0
        val dz = z1 - z0
        val total = kotlin.math.sqrt(dx * dx + dz * dz)
        val railY = railZMetres + 0.85f
        val pts = mutableListOf<Bed.Vec3>()
        var d = 0f
        while (d < total - 1e-4f) {
            val t = d / total
            pts.add(Bed.Vec3(x0 + dx * t, railY, z0 + dz * t))
            d += step
        }
        pts.add(Bed.Vec3(x1, railY, z1))
        val out = mutableListOf<Bed.TrackPiece>()
        for (i in 1 until pts.size) {
            val a = pts[i - 1]
            val b = pts[i]
            val rawA = drawnGround(a.x, a.z)
            val rawB = drawnGround(b.x, b.z)
            val gA = if (isViaduct) rawA else minOf(rawA, railY - Bed.BED_DROP)
            val gB = if (isViaduct) rawB else minOf(rawB, railY - Bed.BED_DROP)
            out.add(
                Bed.TrackPiece(
                    a = a,
                    b = b,
                    groundA = gA,
                    groundB = gB,
                    opensBefore = i == 1,
                    opensAfter = i == pts.size - 1,
                    isTunnel = false,
                    isViaduct = isViaduct,
                    girderDepth = 1.8f,
                    isEmbedded = false,
                ),
            )
        }
        return out
    }

    // region 1. Source SHA-256 locks, constants, and JDK 17 / single-object guards

    @Test
    fun swiftSourcesMatchRawAndBareSha256Locks() {
        val locks = mapOf(
            "Map3DRoadBed.swift" to (
                "17f46c0edf45c3798c778601e6eab8e952a1292a5af6a64d0f20dbf27ccf4c0a" to
                    "30049fabfa4cc839e091426d57df325fb359489fd1c50226c5440bc5f69b6553"
                ),
            "Map3DRoadSlope.swift" to (
                "fbcff500195417e0862ec4d52dd99f620b95fff117089972225909b98d761797" to
                    "bd25e81f2f7c5b6d790d025e81a339d49451723f18197f2f2e5f7e98107b990b"
                ),
            "Map3DRoadMarkings.swift" to (
                "1ee30aa0257ddb91f5b0d9baf582b63438fac1b17bb716eb6e77a24d6eace97f" to
                    "85305dfcb967ee80a2fe7a5665e811dab31befe0f72cfbd880f69e220703bf59"
                ),
            "Map3DRoadBridgeBuilder.swift" to (
                "551884bac90816d98fca9e6a41ba1e22534f35cb1a2d9db7b0ba607efc560f63" to
                    "90698c2c00c4c6159efeceff3d26eb0a62566e3dc433bb35151cc5559508c4cf"
                ),
        )
        for ((file, expected) in locks) {
            val rawBytes = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$file").readBytes()
            val text = rawBytes.decodeToString()
            assertEquals("$file raw SHA-256 changed: sync Kotlin engine", expected.first, sha256(rawBytes))
            assertEquals("$file bare SHA-256 changed: sync Kotlin engine", expected.second, sha256(bareSwift(text)))
        }
    }

    @Test
    fun constantsMatchSwiftSources() {
        fun swiftDouble(src: String, name: String): Double {
            val m = checkNotNull(Regex("""static let $name(?:\s*:\s*(?:Double|Float|Int))?\s*=\s*(-?[\d_]+(?:\.[\d_]+)?)""").find(src)) {
                "missing static let $name"
            }
            return m.groupValues[1].replace("_", "").toDouble()
        }

        val bedSwift = swiftFile("Map3DRoadBed.swift")
        assertEquals(swiftDouble(bedSwift, "step"), Bed.STEP, 0.0)
        assertEquals(swiftDouble(bedSwift, "underDeck").toFloat(), Bed.UNDER_DECK, 0f)
        assertEquals(swiftDouble(bedSwift, "slack").toFloat(), Bed.SLACK, 0f)
        assertEquals(swiftDouble(bedSwift, "ramp").toFloat(), Bed.RAMP, 0f)
        assertEquals(swiftDouble(bedSwift, "tallest").toFloat(), Bed.TALLEST, 0f)
        assertEquals(swiftDouble(bedSwift, "streetRamp").toFloat(), Bed.STREET_RAMP, 0f)
        assertEquals(swiftDouble(bedSwift, "merged").toFloat(), Bed.MERGED, 0f)
        assertEquals(swiftDouble(bedSwift, "join"), Bed.JOIN, 0.0)
        assertEquals(swiftDouble(bedSwift, "passes").toInt(), Bed.PASSES)
        assertEquals(swiftDouble(bedSwift, "reach"), Bed.REACH, 0.0)
        assertEquals(swiftDouble(bedSwift, "wall").toFloat(), Bed.WALL, 0f)
        assertEquals(swiftDouble(bedSwift, "cutWall").toFloat(), Bed.CUT_WALL, 0f)
        assertEquals(swiftDouble(bedSwift, "tolerance").toFloat(), Bed.TOLERANCE, 0f)
        assertEquals(swiftDouble(bedSwift, "wallFoot").toFloat(), Bed.WALL_FOOT, 0f)
        assertEquals(swiftDouble(bedSwift, "wallThickness").toFloat(), Bed.WALL_THICKNESS, 0f)
        assertEquals(swiftDouble(bedSwift, "coping").toFloat(), Bed.COPING, 0f)
        assertEquals(swiftDouble(bedSwift, "railDrop").toFloat(), Bed.RAIL_DROP, 0f)
        assertEquals(swiftDouble(bedSwift, "railHeight").toFloat(), Bed.RAIL_HEIGHT, 0f)
        assertEquals(swiftDouble(bedSwift, "dropFoot").toFloat(), Bed.DROP_FOOT, 0f)
        assertEquals(swiftDouble(bedSwift, "dropCoping").toFloat(), Bed.DROP_COPING, 0f)
        assertEquals(swiftDouble(bedSwift, "setback"), Bed.SETBACK, 0.0)
        assertEquals(swiftDouble(bedSwift, "tight"), Bed.TIGHT, 0.0)
        assertEquals(swiftDouble(bedSwift, "smoothRadius"), Bed.SMOOTH_RADIUS, 0.0)
        assertEquals(swiftDouble(bedSwift, "smoothSigma"), Bed.SMOOTH_SIGMA, 0.0)
        assertEquals(swiftDouble(bedSwift, "surveyRadius"), Bed.SURVEY_RADIUS, 0.0)
        assertEquals(swiftDouble(bedSwift, "surveySigma"), Bed.SURVEY_SIGMA, 0.0)
        assertEquals(swiftDouble(bedSwift, "junctionMinReach"), Bed.JUNCTION_MIN_REACH, 0.0)
        assertEquals(swiftDouble(bedSwift, "junctionMaxReach"), Bed.JUNCTION_MAX_REACH, 0.0)
        assertEquals(swiftDouble(bedSwift, "maxSurveyCut").toFloat(), Bed.MAX_SURVEY_CUT, 0f)
        assertEquals(swiftDouble(bedSwift, "maxSurveyFill").toFloat(), Bed.MAX_SURVEY_FILL, 0f)
        assertEquals(swiftDouble(bedSwift, "parallelSyncLimit").toFloat(), Bed.PARALLEL_SYNC_LIMIT, 0f)
        assertEquals(swiftDouble(bedSwift, "cell"), Bed.CELL, 0.0)

        val slopeSwift = swiftFile("Map3DRoadSlope.swift")
        assertEquals(swiftDouble(slopeSwift, "block"), Slope.BLOCK, 0.0)
        assertEquals(swiftDouble(slopeSwift, "blockMargin"), Slope.BLOCK_MARGIN, 0.0)
        assertEquals(swiftDouble(slopeSwift, "deepestCut").toFloat(), Slope.DEEPEST_CUT, 0f)
        assertEquals(swiftDouble(slopeSwift, "tallestFill").toFloat(), Slope.TALLEST_FILL, 0f)
        assertEquals(swiftDouble(slopeSwift, "surveyedCut").toFloat(), Slope.SURVEYED_CUT, 0f)
        assertEquals(swiftDouble(slopeSwift, "steepening").toFloat(), Slope.STEEPENING, 0f)
        assertEquals(swiftDouble(slopeSwift, "steepenings").toInt(), Slope.STEEPENINGS)
        assertEquals(swiftDouble(slopeSwift, "steepeningEase").toFloat(), Slope.STEEPENING_EASE, 0f)
        assertEquals(swiftDouble(slopeSwift, "slopeGive").toFloat(), Slope.SLOPE_GIVE, 0f)
        assertEquals(swiftDouble(slopeSwift, "levelGive").toFloat(), Slope.LEVEL_GIVE, 0f)
        assertEquals(swiftDouble(slopeSwift, "spikeWidth"), Slope.SPIKE_WIDTH, 0.0)
        assertEquals(swiftDouble(slopeSwift, "spikeKept").toFloat(), Slope.SPIKE_KEPT, 0f)
        assertEquals(swiftDouble(slopeSwift, "cornerReach"), Slope.CORNER_REACH, 0.0)
        assertEquals(swiftDouble(slopeSwift, "cornerShare"), Slope.CORNER_SHARE, 0.0)
        assertEquals(swiftDouble(slopeSwift, "tunnelLevel"), Slope.TUNNEL_LEVEL, 0.0)
        assertEquals(swiftDouble(slopeSwift, "tunnelEase"), Slope.TUNNEL_EASE, 0.0)

        val markSwift = swiftFile("Map3DRoadMarkings.swift")
        assertEquals(swiftDouble(markSwift, "crosswalkDepth"), Markings.CROSSWALK_DEPTH, 0.0)
        assertEquals(swiftDouble(markSwift, "kerbGap"), Markings.KERB_GAP, 0.0)
        assertEquals(swiftDouble(markSwift, "stopGap"), Markings.STOP_GAP, 0.0)
        assertEquals(swiftDouble(markSwift, "stopDepth"), Markings.STOP_DEPTH, 0.0)
        assertEquals(swiftDouble(markSwift, "crosswalkPitch"), Markings.CROSSWALK_PITCH, 0.0)
        assertEquals(swiftDouble(markSwift, "scooterBoxDepth"), Markings.SCOOTER_BOX_DEPTH, 0.0)
        assertEquals(swiftDouble(markSwift, "scooterBoxFront"), Markings.SCOOTER_BOX_FRONT, 0.0)
        assertEquals(swiftDouble(markSwift, "scooterBoxSide"), Markings.SCOOTER_BOX_SIDE, 0.0)
        assertEquals(swiftDouble(markSwift, "turnBoxHalf"), Markings.TURN_BOX_HALF, 0.0)
        assertEquals(swiftDouble(markSwift, "turnBoxDepth"), Markings.TURN_BOX_DEPTH, 0.0)
        assertEquals(swiftDouble(markSwift, "turnBoxWidth"), Markings.TURN_BOX_WIDTH, 0.0)
        assertEquals(swiftDouble(markSwift, "turnBoxGap"), Markings.TURN_BOX_GAP, 0.0)
        assertEquals(swiftDouble(markSwift, "kerbWidth"), Markings.KERB_WIDTH, 0.0)
        assertEquals(swiftDouble(markSwift, "kerbInset"), Markings.KERB_INSET, 0.0)
        assertEquals(swiftDouble(markSwift, "redNearJunction"), Markings.RED_NEAR_JUNCTION, 0.0)
        assertEquals(swiftDouble(markSwift, "arrowLength"), Markings.ARROW_LENGTH, 0.0)
        assertEquals(swiftDouble(markSwift, "arrowWidth"), Markings.ARROW_WIDTH, 0.0)
        assertEquals(swiftDouble(markSwift, "arrowGap"), Markings.ARROW_GAP, 0.0)
        assertEquals(swiftDouble(markSwift, "walkGap"), Markings.WALK_GAP, 0.0)
        assertEquals(swiftDouble(markSwift, "approachChord"), Markings.APPROACH_CHORD, 0.0)
        assertEquals(swiftDouble(markSwift, "laneStopClear"), Markings.LANE_STOP_CLEAR, 0.0)
        assertEquals(swiftDouble(markSwift, "walkwayBand"), Markings.WALKWAY_BAND, 0.0)
        assertEquals(swiftDouble(markSwift, "walkwayLine"), Markings.WALKWAY_LINE, 0.0)
        assertEquals(swiftDouble(markSwift, "walkwayInset"), Markings.WALKWAY_INSET, 0.0)
        assertEquals(swiftDouble(markSwift, "kerbPiece"), Markings.KERB_PIECE, 0.0)
        assertEquals(swiftDouble(markSwift, "ringSame"), Markings.RING_SAME, 0.0)
        assertEquals(swiftDouble(markSwift, "ringApproach"), Markings.RING_APPROACH, 0.0)
        assertEquals(swiftDouble(markSwift, "ringReach"), Markings.RING_REACH, 0.0)
        assertEquals(swiftDouble(markSwift, "ringSamples").toInt(), Markings.RING_SAMPLES)
        assertEquals(swiftDouble(markSwift, "ringFound").toInt(), Markings.RING_FOUND)
        assertEquals(swiftDouble(markSwift, "laneLineWidth"), Markings.LANE_LINE_WIDTH, 0.0)
        assertEquals(swiftDouble(markSwift, "laneShortfall"), Markings.LANE_SHORTFALL, 0.0)
        assertEquals(swiftDouble(markSwift, "linkReach"), Markings.LINK_REACH, 0.0)
        assertEquals(swiftDouble(markSwift, "capRadius"), Markings.CAP_RADIUS, 0.0)
        assertEquals(swiftDouble(markSwift, "streetNameBack"), Markings.STREET_NAME_BACK, 0.0)
        assertEquals(swiftDouble(markSwift, "streetNameOut"), Markings.STREET_NAME_OUT, 0.0)
        assertEquals(swiftDouble(markSwift, "streetNameApart"), Markings.STREET_NAME_APART, 0.0)
        assertEquals(swiftDouble(markSwift, "giveWayWidth"), Markings.GIVE_WAY_WIDTH, 0.0)
        assertEquals(swiftDouble(markSwift, "giveWayLength"), Markings.GIVE_WAY_LENGTH, 0.0)
        assertEquals(swiftDouble(markSwift, "giveWayGapAcross"), Markings.GIVE_WAY_GAP_ACROSS, 0.0)
        assertEquals(swiftDouble(markSwift, "giveWayGap"), Markings.GIVE_WAY_GAP, 0.0)
        assertEquals(swiftDouble(markSwift, "giveWayInset"), Markings.GIVE_WAY_INSET, 0.0)
        assertEquals(swiftDouble(markSwift, "finnishShelterPavement"), Markings.FINNISH_SHELTER_PAVEMENT, 0.0)
        assertEquals(swiftDouble(markSwift, "finnishShelterBack"), Markings.FINNISH_SHELTER_BACK, 0.0)
        assertEquals(swiftDouble(markSwift, "finnishShelterAhead"), Markings.FINNISH_SHELTER_AHEAD, 0.0)
        assertEquals(swiftDouble(markSwift, "stopClearOfJunctions"), Markings.STOP_CLEAR_OF_JUNCTIONS, 0.0)
        assertEquals(swiftDouble(markSwift, "postBoxShare").toFloat(), Markings.POST_BOX_SHARE, 0f)
        assertEquals(swiftDouble(markSwift, "streetNamePlateHeight").toFloat(), Markings.STREET_NAME_PLATE_HEIGHT, 0f)
        assertEquals(swiftDouble(markSwift, "streetNamePlateDepth").toFloat(), Markings.STREET_NAME_PLATE_DEPTH, 0f)
        assertEquals(swiftDouble(markSwift, "streetNamePlateFoot").toFloat(), Markings.STREET_NAME_PLATE_FOOT, 0f)
        assertEquals(swiftDouble(markSwift, "streetNamePlateLongest").toFloat(), Markings.STREET_NAME_PLATE_LONGEST, 0f)
        assertEquals(swiftDouble(markSwift, "streetNamePlateShortest").toFloat(), Markings.STREET_NAME_PLATE_SHORTEST, 0f)
        assertEquals(swiftDouble(markSwift, "streetNameLetters").toFloat(), Markings.STREET_NAME_LETTERS, 0f)
        assertEquals(swiftDouble(markSwift, "streetNameEdge").toFloat(), Markings.STREET_NAME_EDGE, 0f)
        assertEquals(swiftDouble(markSwift, "streetNameMargin").toFloat(), Markings.STREET_NAME_MARGIN, 0f)

        val bridgeSwift = swiftFile("Map3DRoadBridge.swift")
        assertEquals(swiftDouble(bridgeSwift, "embankment").toFloat(), Bridge.EMBANKMENT, 0f)
        assertEquals(swiftDouble(bridgeSwift, "cell"), Bridge.CELL, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "join"), Bridge.JOIN, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "alongside"), Bridge.ALONGSIDE, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "levelGap").toFloat(), Bridge.LEVEL_GAP, 0f)
        assertEquals(swiftDouble(bridgeSwift, "longestLevel"), Bridge.LONGEST_LEVEL, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "rampSample"), Bridge.RAMP_SAMPLE, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "crossingSine"), Bridge.CROSSING_SINE, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "levelRise").toFloat(), Bridge.LEVEL_RISE, 0f)
        assertEquals(swiftDouble(bridgeSwift, "firstLevel").toFloat(), Bridge.FIRST_LEVEL, 0f)
        assertEquals(swiftDouble(bridgeSwift, "maxLevel").toInt(), Bridge.MAX_LEVEL)
        assertEquals(swiftDouble(bridgeSwift, "culvert"), Bridge.CULVERT, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "plateau").toFloat(), Bridge.PLATEAU, 0f)
        assertEquals(swiftDouble(bridgeSwift, "absoluteCap").toFloat(), Bridge.ABSOLUTE_CAP, 0f)
        assertEquals(swiftDouble(bridgeSwift, "absoluteKeep").toFloat(), Bridge.ABSOLUTE_KEEP, 0f)
        assertEquals(swiftDouble(bridgeSwift, "slackMost").toFloat(), Bridge.SLACK_MOST, 0f)
        assertEquals(swiftDouble(bridgeSwift, "slackGrade"), Bridge.SLACK_GRADE, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "liftSpacing"), Bridge.LIFT_SPACING, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "wetSquare"), Bridge.WET_SQUARE, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "wetFlat").toFloat(), Bridge.WET_FLAT, 0f)
        assertEquals(swiftDouble(bridgeSwift, "overWater").toFloat(), Bridge.OVER_WATER, 0f)
        assertEquals(swiftDouble(bridgeSwift, "wideWater"), Bridge.WIDE_WATER, 0.0)
        assertEquals(swiftDouble(swiftFile("Map3DBaseMap.swift"), "wetSpacing"), Bridge.WET_SPACING, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "dipClear"), Bridge.DIP_CLEAR, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "linkStep").toFloat(), Bridge.LINK_STEP, 0f)
        assertEquals(swiftDouble(bridgeSwift, "linkLands"), Bridge.LINK_LANDS, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "linkStorey").toFloat(), Bridge.LINK_STOREY, 0f)
        assertEquals(swiftDouble(bridgeSwift, "controlReach"), Bridge.CONTROL_REACH, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "controlFlat").toFloat(), Bridge.CONTROL_FLAT, 0f)
        assertEquals(swiftDouble(bridgeSwift, "longestRamp").toFloat(), Bridge.LONGEST_RAMP, 0f)
        assertEquals(swiftDouble(bridgeSwift, "beside").toFloat(), Bridge.BESIDE, 0f)
        assertEquals(swiftDouble(bridgeSwift, "sameLine"), Bridge.SAME_LINE, 0.0)
        assertEquals(swiftDouble(bridgeSwift, "alongTrack"), Bridge.ALONG_TRACK, 0.0)
        val junctionSwift = swiftFile("Map3DRoadJunctions.swift")
        assertEquals(swiftDouble(junctionSwift, "spreadRise").toFloat(), Bridge.SPREAD_RISE, 0f)
        assertEquals(swiftDouble(junctionSwift, "longestTaper"), Bridge.LONGEST_TAPER, 0.0)
        assertEquals(swiftDouble(junctionSwift, "underDeck").toFloat(), Bridge.UNDER_DECK, 0f)
        assertEquals(swiftDouble(junctionSwift, "steepestSpread").toFloat(), Bridge.STEEPEST_SPREAD, 0f)
        assertEquals(swiftDouble(junctionSwift, "sideStreetStep").toFloat(), Bridge.SIDE_STREET_STEP, 0f)
        assertTrue(junctionSwift.contains("sideStreetRise: ClosedRange<Float> = ${Bridge.SIDE_STREET_RISE_MIN}...${Bridge.SIDE_STREET_RISE_MAX}"))
        assertEquals(5, Bridge.TALLEST_FREEWAY_BRIDGES.size)
        for (tb in Bridge.TALLEST_FREEWAY_BRIDGES) {
            assertTrue("Missing tallest bridge ${tb.name}", bridgeSwift.contains("\"${tb.name}\""))
        }
    }

    @Test
    fun enginesKeepToSingleTopLevelInternalObjectAndJdk17DeterministicApis() {
        val bannedSubstrings = listOf(
            "BreakIterator",
            "java.time",
            "java.text",
            "Locale",
            "String.format",
            ".format(",
            "java.util.Random",
            "kotlin.random",
            "currentTimeMillis",
            "nanoTime",
            "UUID",
            "removeFirst()",
            "removeLast()",
            "getFirst()",
            "getLast()",
            "import android",
        )
        val bannedPatterns = listOf(
            Regex("""(?<!Linked)\bHashMap\b"""),
            Regex("""(?<!Linked)\bHashSet\b"""),
            Regex("""\bhashMapOf\b"""),
            Regex("""\bhashSetOf\b"""),
        )
        val topDecl = Regex("""^(internal |private |public )?(data |sealed |enum |value )?(class|object|interface|fun|val|var|typealias)\b.*""")

        for (name in listOf("Map3DRoadBedEngine", "Map3DRoadSlopeEngine", "Map3DRoadMarkingsEngine", "Map3DRoadBridgeBuilderEngine")) {
            val raw = repoFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$name.kt")
            val top = raw.lines().filter { topDecl.matches(it) }
            assertEquals("$name must expose exactly one top-level internal object", listOf("internal object $name {"), top)

            val codeOnly = raw
                .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("""//.*"""), "")
            for (word in bannedSubstrings) {
                assertFalse("$name uses banned API: $word", codeOnly.contains(word))
            }
            for (pat in bannedPatterns) {
                assertFalse("$name uses unordered collection: ${pat.pattern}", pat.containsMatchIn(codeOnly))
            }
        }
    }

    // endregion

    // region 2. Cross-language Swift 6.4.4 golden sweeps

    /**
     * Swift 6.4.4, unmodified `GamePresentation.Map3DScene.Builder` (`roadBed`, `level`, `found`,
     * `tops`, `bedCuts`, `appendOwnRoadBeds`, `addRoadBedWalls`), 1,245 lines, IEEE-754 decimal
     * bit patterns + LF, UTF-8 SHA-256.
     */
    @Test
    fun swiftGoldenSweepRoadBed() {
        val lines = mutableListOf<String>()
        fun emit(vararg parts: Any) {
            lines.add(parts.joinToString(" "))
        }

        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        fun road(pts: List<Pair<Double, Double>>, kind: Bed.RoadKind, ramp: Boolean = false, level: Int = 0): Bed.Road =
            Bed.Road(kind = kind, isRamp = ramp, points = pts.map { Bed.Point(it.first, it.second) }, bounds = bounds, bridgeLevel = level)

        val drawnGround = makeDrawnGround { col, row -> 20 + 6 * col + ((row % 3) - 1) * 2 }
        val trackPieces = straightTrackPieces(220f, 200f, 220f, 420f, 40f, drawnGround, isViaduct = false)
        val trackCover = Bed.TrackCover.fromPieces(trackPieces)

        val r0 = road(listOf(100.0 to 300.0, 300.0 to 300.0), Bed.RoadKind.PRIMARY)
        val r1 = road(listOf(300.0 to 300.0, 520.0 to 300.0), Bed.RoadKind.PRIMARY)
        val r2 = road(listOf(100.0 to 312.0, 520.0 to 312.0), Bed.RoadKind.PRIMARY)
        val r3 = road(listOf(300.0 to 120.0, 300.0 to 500.0), Bed.RoadKind.SECONDARY)
        val r4 = road(listOf(300.0 to 312.0, 420.0 to 460.0), Bed.RoadKind.MINOR)
        val r5 = road(listOf(520.0 to 300.0, 700.0 to 300.0), Bed.RoadKind.PRIMARY, level = 1)
        val r6 = road(listOf(120.0 to 620.0, 420.0 to 620.0), Bed.RoadKind.TERTIARY)
        val r7 = road(listOf(160.0 to 180.0, 420.0 to 440.0), Bed.RoadKind.SECONDARY, ramp = true)

        val builder = Bed.Builder(
            originX = 0.0,
            originY = 0.0,
            region = Bed.WorldRegion(0.0, 0.0, 65_536.0, 65_536.0),
            drawnGround = drawnGround,
            trackCover = trackCover,
        )
        builder.roadBed.buildingGuard.add(
            listOf(Bed.Point(200.0, 626.0), Bed.Point(230.0, 626.0), Bed.Point(230.0, 640.0), Bed.Point(200.0, 640.0)),
        )
        builder.roadBed.buildingGuard.add(
            listOf(Bed.Point(280.0, 615.5), Bed.Point(295.0, 615.5), Bed.Point(295.0, 618.0), Bed.Point(280.0, 618.0)),
        )

        val map = baseMapFrom(listOf(r0, r1, r2, r3, r4, r5, r6, r7))
        val bed = builder.buildRoadBed(map)
        builder.roadBed = bed

        emit("RB|META", bed.pieces.size, bed.cuts.pieces.size, bed.buildingGuard.entries.size)
        for ((idx, p) in bed.pieces.withIndex()) {
            emit(
                "RB|P", idx, p.onBridge, p.kind.rawValue, p.isRamp, p.priority,
                p.along.joinToString(",") { dBits(it).toString() },
                p.levels.joinToString(",") { fBits(it).toString() },
                p.bent.joinToString("") { if (it) "1" else "0" },
            )
        }
        for ((idx, tp) in bed.cuts.pieces.withIndex()) {
            emit("RB|CUT", idx, fBits(tp.floor), tp.ring.size, fBits(tp.along.x), fBits(tp.along.z))
        }

        val probes = listOf(
            Triple(150.0, 300.0, false), Triple(300.0, 300.0, false), Triple(300.0, 312.0, false), Triple(360.0, 386.0, false),
            Triple(520.0, 300.0, true), Triple(600.0, 300.0, true), Triple(220.0, 300.0, false), Triple(220.0, 620.0, false),
            Triple(285.0, 620.0, false), Triple(300.0, 304.0, false), Triple(100.0, 300.0, false), Triple(900.0, 900.0, false),
        )
        for ((x, z, deck) in probes) {
            val pt = Bed.Point(x, z)
            val lv = bed.level(pt, null, deck)
            val fnd = bed.found(pt, null, deck)
            val tops = bed.tops(pt, deck)
            emit(
                "RB|Q", dBits(x), dBits(z), deck,
                lv?.let { fBits(it).toString() } ?: "-",
                fnd?.let { "${it.piece}:${it.index}:${dBits(it.travelled)}:${fBits(it.level)}" } ?: "-",
                tops.size,
                tops.joinToString(";") { "${fBits(it.height)}:${if (it.past) 1 else 0}:${if (it.lane != null) 1 else 0}" },
            )
        }

        val cuts1 = builder.bedCuts(Bed.Point(100.0, 300.0), Bed.Point(300.0, 300.0), Bed.Dir(1.0, 0.0), onDeck = false, turning = false)
        val cuts2 = builder.bedCuts(Bed.Point(100.0, 300.0), Bed.Point(300.0, 300.0), Bed.Dir(1.0, 0.0), onDeck = false, turning = true)
        emit("RB|BC", cuts1.joinToString(",") { dBits(it).toString() }, "|", cuts2.joinToString(",") { dBits(it).toString() })

        builder.appendOwnRoadBeds(listOf(road(listOf(700.0 to 700.0, 760.0 to 700.0), Bed.RoadKind.MINOR)))
        emit("RB|OWN1", builder.roadBed.pieces.size, builder.roadBed.pieces.last().levels.joinToString(",") { fBits(it).toString() })
        builder.appendOwnRoadBeds(
            listOf(
                road(listOf(700.0 to 750.0, 760.0 to 750.0), Bed.RoadKind.MINOR, level = 1),
                road(listOf(700.0 to 800.0, 760.0 to 800.0), Bed.RoadKind.MINOR),
            ),
        )
        emit("RB|OWN2", builder.roadBed.pieces.size)

        data class WallCase(val drop: Float, val endDrop: Float?, val hk: Boolean, val withBldg: Boolean)
        val wallCases = listOf(
            WallCase(-3f, null, hk = false, withBldg = false),
            WallCase(1f, null, hk = false, withBldg = false),
            WallCase(3f, null, hk = false, withBldg = false),
            WallCase(1.25f, 3.25f, hk = false, withBldg = false),
            WallCase(-3f, null, hk = true, withBldg = false),
            WallCase(3f, null, hk = false, withBldg = true),
        )
        val flatGround = makeDrawnGround { _, _ -> 20 }
        for ((ci, wc) in wallCases.withIndex()) {
            val line = road(listOf(500.0 to 256.0, 500.0 to 280.0), Bed.RoadKind.SECONDARY)
            val wb = Bed.Builder(
                originX = 0.0,
                originY = 0.0,
                region = Bed.WorldRegion(0.0, 0.0, 65_536.0, 65_536.0),
                streetsRegion = if (wc.hk) Bed.StreetRegion.HONG_KONG else Bed.StreetRegion.TAIWAN,
                drawnGround = flatGround,
            )
            val wbed = wb.buildRoadBed(baseMapFrom(listOf(line)))
            val piece = wbed.pieces[0]
            val lift = Bed.SIDEWALK_LIFT - 0.02f
            piece.levels = piece.along.map { dist ->
                val over = wc.drop + ((wc.endDrop ?: wc.drop) - wc.drop) * (dist / 24.0).toFloat()
                (20f + over) - lift
            }
            if (wc.withBldg) {
                wbed.buildingGuard.add(
                    listOf(Bed.Point(506.7, 266.0), Bed.Point(510.0, 266.0), Bed.Point(510.0, 268.0), Bed.Point(506.7, 268.0)),
                )
            }
            wb.roadBed = wbed
            wb.addRoadBedWalls(listOf(line))
            val keys = wb.meshes.keys.sorted()
            val verts = keys.flatMap { wb.meshes[it]!!.vertices }
            val idxs = keys.flatMap { wb.meshes[it]!!.indices }
            emit("RB|W", ci, verts.size, idxs.size)
            for (v in verts) {
                emit("RB|WV", fBits(v.x), fBits(v.y), fBits(v.z), fBits(v.nx), fBits(v.ny), fBits(v.nz), v.color, fBits(v.u), fBits(v.v), fBits(v.layer))
            }
        }

        assertEquals("RoadBed sweep lines", 1_245, lines.size)
        val payload = lines.joinToString("\n") + "\n"
        assertEquals("85b9975017742608cc88be24a00aaddc25a22e4ba25c77fcd1414b5bf6334013", sha256(payload))
    }

    /**
     * Decision 2378: Swift 6.4.3, `BuildingGuard.clampReaches` beside buildings that all but reach a road's
     * middle line, the cuts of roads whose sides rise by turns (each piece's outline and floor), and
     * `lowerBed` and `addRoadBedWalls` along a road over a lower one: IEEE-754 decimal bit patterns + LF,
     * UTF-8 SHA-256.
     */
    @Test
    fun swiftGoldenSweepRoadCutsBesideBuildingsAndLowerRoads() {
        val lines = mutableListOf<String>()
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        fun road(kind: Bed.RoadKind, vararg pts: Pair<Double, Double>): Bed.Road =
            Bed.Road(kind = kind, isRamp = false, points = pts.map { Bed.Point(it.first, it.second) }, bounds = bounds)
        fun ring(vararg pts: Pair<Double, Double>): List<Bed.Point> = pts.map { Bed.Point(it.first, it.second) }

        val roads = listOf(
            road(Bed.RoadKind.SECONDARY, 100.0 to 300.0, 500.0 to 330.0),
            road(Bed.RoadKind.MINOR, 100.0 to 420.0, 600.0 to 500.0, 900.0 to 430.0),
            road(Bed.RoadKind.SERVICE, 300.0 to 100.0, 340.0 to 700.0),
            road(Bed.RoadKind.TERTIARY, 620.0 to 120.0, 640.0 to 380.0),
        )
        val builder = Bed.Builder(drawnGround = makeDrawnGround { col, row -> (col * 5 + row * 3) % 7 * 4 + 20 })
        for (building in listOf(
            ring(200.0 to 307.9, 212.0 to 312.0, 205.0 to 320.0),
            ring(300.0 to 314.7, 306.0 to 305.0, 294.0 to 305.0),
            ring(380.0 to 310.0, 400.0 to 310.0, 400.0 to 340.0, 380.0 to 340.0),
            ring(220.0 to 438.0, 240.0 to 441.3, 238.0 to 452.0, 218.0 to 449.0),
            ring(330.0 to 440.0, 352.0 to 450.0, 350.0 to 460.0, 331.0 to 456.3),
            ring(700.0 to 470.0, 712.0 to 474.0, 708.0 to 482.0),
            ring(420.0 to 471.4, 424.0 to 460.0, 416.0 to 460.0),
            ring(420.0 to 471.9, 424.0 to 483.0, 416.0 to 483.0),
            ring(630.4 to 250.0, 640.0 to 246.0, 640.0 to 262.0),
            ring(311.0 to 260.0, 330.0 to 260.0, 330.0 to 275.0, 311.0 to 275.0),
        )) {
            builder.roadBed.buildingGuard.add(building)
        }
        val bed = builder.buildRoadBed(baseMapFrom(roads))
        for ((number, piece) in bed.pieces.withIndex()) {
            var at = 0.5
            while (at < piece.distances.last()) {
                val p = piece.point(at)
                val q = piece.point(at + 0.25)
                val length = kotlin.math.sqrt((q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z))
                if (length > 0.01) {
                    val c = bed.buildingGuard.clampReaches(p, Bed.Dir((q.x - p.x) / length, (q.z - p.z) / length), piece.half, piece.half, 1.0)
                    lines.add("RD|C $number ${c.blocked} ${c.tight} ${dBits(c.minus)} ${dBits(c.plus)}")
                }
                at += 1.5
            }
            lines.add("RD|P $number ${piece.levels.joinToString(",") { fBits(it).toString() }}")
        }
        for ((piece, floor) in bed.cuts.pieces.zip(bed.cuts.floors)) {
            lines.add(
                "RD|CUT ${fBits(piece.floor)} ${fBits(floor.from.y)} ${fBits(floor.to.y)} " +
                    piece.ring.joinToString(",") { "${dBits(it.x)}:${dBits(it.z)}" },
            )
        }

        for (hongKong in listOf(false, true)) {
            for ((number, gap) in listOf(-2.0, 0.0, 0.5, 1.2, 3.0).withIndex()) {
                for (drop in listOf(2.4f, 2.6f, 5f)) {
                    for ((high, isCut) in listOf(20f to true, 20f to false, 23f to true, 18f to true)) {
                        val x = 500.0 + Bed.half(Bed.RoadKind.SECONDARY, false) + Bed.half(Bed.RoadKind.MINOR, false) + gap
                        val upper = road(Bed.RoadKind.SECONDARY, 500.0 to 256.0, 500.0 to 276.0, 503.0 to 300.0)
                        val lower = road(Bed.RoadKind.MINOR, x to 250.0, x to 310.0)
                        val b = Bed.Builder(
                            streetsRegion = if (hongKong) Bed.StreetRegion.HONG_KONG else Bed.StreetRegion.TAIWAN,
                            drawnGround = { _, _ -> 20f },
                        )
                        val beds = b.buildRoadBed(baseMapFrom(listOf(upper, lower)))
                        beds.pieces[0].levels = beds.pieces[0].levels.map { high }
                        beds.pieces[1].levels = beds.pieces[1].along.map { high - drop - (it / 60).toFloat() * 0.5f }
                        if (isCut) {
                            val half = beds.pieces[1].half.toFloat()
                            beds.cuts = Bed.Trenches.fromRuns(
                                emptyList(), emptyList(),
                                listOf(
                                    (250..310 step 10).map { z ->
                                        Bed.Trenches.Section(
                                            rail = Bed.Vec3(x.toFloat(), high - drop + Bed.BED_DROP + Bed.Trenches.FLOOR_DROP, z.toFloat()),
                                            across = Bed.Vec3(1f, 0f, 0f),
                                            floorMinus = half, floorPlus = half, rimMinus = half, rimPlus = half,
                                        )
                                    },
                                ),
                            )
                        }
                        b.roadBed = beds
                        val below = listOf(493.0, 507.0).map { at -> beds.lowerBed(Bed.Point(at, 270.0), high)?.let { fBits(it).toString() } ?: "-" }
                        b.addRoadBedWalls(listOf(upper, lower))
                        val vertices = b.meshes.keys.sorted().flatMap { b.meshes[it]!!.vertices }
                        lines.add("RD|W $hongKong $number ${fBits(drop)} ${fBits(high)} $isCut ${below.joinToString(" ")} ${b.meshes.size} ${vertices.size}")
                        for (v in vertices) {
                            lines.add(
                                "RD|V " + listOf(v.x, v.y, v.z, v.nx, v.ny, v.nz).joinToString(" ") { fBits(it).toString() } +
                                    " ${v.color} " + listOf(v.u, v.v, v.layer).joinToString(" ") { fBits(it).toString() },
                            )
                        }
                    }
                }
            }
        }
        val payload = lines.joinToString("\n") + "\n"
        assertEquals("Road cut sweep lines", 51_370, lines.size)
        assertEquals("68f4933b8502e2d140f578a12bb3a2c51370604094fc8aa79f5a14c407e2b952", sha256(payload))
    }

    /**
     * Decision 2255: Swift 6.4.4, unmodified `Map3DRoadSlope.withoutSpikes` and `Map3DScene.Builder.roadBed`
     * over ground too steep for the roads (every class, crossings, a tile's edge, a tunnel's limits, a bridge,
     * a level crossing, buildings beside the road): IEEE-754 decimal bit patterns + LF, UTF-8 SHA-256.
     */
    @Test
    fun swiftGoldenSweepRoadSlope() {
        val lines = mutableListOf<String>()
        for (seed in 0 until 40) {
            val count = 3 + seed * 4
            val along = List(count) { it * (0.5 + (seed % 5) * 0.75) }
            val levels = List(count) { (((it * 37 + seed * 11) % 23) * 0.25f) + it * (seed % 7) * 0.1f }
            lines.add("RS|SP $seed " + Slope.withoutSpikes(levels, along).joinToString(",") { fBits(it).toString() })
        }
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        fun road(pts: List<Pair<Double, Double>>, kind: Bed.RoadKind, ramp: Boolean = false, level: Int = 0): Bed.Road =
            Bed.Road(kind = kind, isRamp = ramp, points = pts.map { Bed.Point(it.first, it.second) }, bounds = bounds, bridgeLevel = level)
        val roads = listOf(
            road(listOf(60.0 to 200.0, 512.0 to 200.0), Bed.RoadKind.TRUNK),
            road(listOf(512.0 to 200.0, 960.0 to 200.0), Bed.RoadKind.TRUNK),
            road(listOf(60.0 to 212.0, 960.0 to 212.0), Bed.RoadKind.TRUNK),
            road(listOf(300.0 to 60.0, 300.0 to 900.0), Bed.RoadKind.PRIMARY),
            road(listOf(120.0 to 460.0, 700.0 to 640.0), Bed.RoadKind.SECONDARY),
            road(listOf(80.0 to 700.0, 480.0 to 420.0, 940.0 to 560.0), Bed.RoadKind.TERTIARY),
            road(listOf(300.0 to 330.0, 620.0 to 330.0), Bed.RoadKind.MINOR),
            road(listOf(620.0 to 330.0, 700.0 to 420.0, 900.0 to 420.0), Bed.RoadKind.MINOR),
            road(listOf(300.0 to 760.0, 560.0 to 800.0), Bed.RoadKind.SERVICE),
            road(listOf(560.0 to 800.0, 700.0 to 800.0), Bed.RoadKind.SERVICE, level = 1),
            road(listOf(700.0 to 800.0, 960.0 to 760.0), Bed.RoadKind.SERVICE),
            road(listOf(60.0 to 940.0, 960.0 to 900.0), Bed.RoadKind.MOTORWAY),
            road(listOf(120.0 to 215.0, 260.0 to 600.0), Bed.RoadKind.SECONDARY, ramp = true),
        )
        for (steepness in 1..4) {
            val drawnGround = makeDrawnGround { col, row -> 30 + ((col * 5 + row * 3) % 7) * steepness * 2 + col * steepness }
            val tracks = straightTrackPieces(420f, 260f, 420f, 700f, drawnGround(420f, 455f), drawnGround)
            val builder = Bed.Builder(drawnGround = drawnGround, trackCover = Bed.TrackCover.fromPieces(tracks))
            builder.roadBed.buildingGuard.add(
                listOf(Bed.Point(306.0, 520.0), Bed.Point(330.0, 520.0), Bed.Point(330.0, 560.0), Bed.Point(306.0, 560.0)),
            )
            val map = baseMapFrom(roads).copy(tunnelEnds = listOf(Bed.Point(960.0, 760.0), Bed.Point(60.0, 200.0)))
            for ((idx, p) in builder.buildRoadBed(map).pieces.withIndex()) {
                lines.add(
                    "RS|P $steepness $idx ${p.along.joinToString(",") { dBits(it).toString() }} " +
                        "${p.levels.joinToString(",") { fBits(it).toString() }} ${p.bent.joinToString("") { if (it) "1" else "0" }}",
                )
            }
        }
        assertEquals("RoadSlope sweep lines", 92, lines.size)
        val payload = lines.joinToString("\n") + "\n"
        assertEquals("6b87bc5134c763d70795f72668e99ca102d427e3d8ad097fd2b4fea67dd99e7c", sha256(payload))
    }

    /**
     * Swift 6.4.4, unmodified `GamePresentation.Map3DRoadMarkings` & `Map3DScene.Builder`
     * (`addRoadMarkings`, `addStreetNameSign`, `vendingColours`, `laneLines`), 2,704 lines,
     * IEEE-754 decimal bit patterns + LF, UTF-8 SHA-256. Decision 2313 moved its 40 one-way
     * lane arrows (Swift 6.4.3); every other line is as it was. Decision 2351, all of it anew (Swift 6.4.3): Taiwan's
     * scooter boxes are 4 m deep, on the tertiary roads and no longer on the trunk ones.
     */
    @Test
    fun swiftGoldenSweepRoadMarkings() {
        val lines = mutableListOf<String>()
        fun emit(vararg parts: Any) {
            lines.add(parts.joinToString(" "))
        }

        val everywhere = Bed.Bounds(-10_000.0, -10_000.0, 10_000.0, 10_000.0)
        fun road(kind: Bed.RoadKind, pts: List<Pair<Double, Double>>, oneway: Boolean = false, level: Int = 0, name: String? = null): Bed.Road =
            Bed.Road(kind = kind, isRamp = false, points = pts.map { Bed.Point(it.first, it.second) }, bounds = everywhere, bridgeLevel = level, oneway = oneway, name = name)

        val baseRoads = listOf(
            road(Bed.RoadKind.TRUNK, listOf(-200.0 to 0.0, 0.0 to 0.0, 200.0 to 0.0), name = "Main St"),
            road(Bed.RoadKind.SECONDARY, listOf(0.0 to -200.0, 0.0 to 0.0, 0.0 to 200.0), name = "Cross Ave"),
            road(Bed.RoadKind.MINOR, listOf(100.0 to 0.0, 100.0 to 120.0), name = "Alley"),
            road(Bed.RoadKind.PRIMARY, listOf(500.0 to -100.0, 500.0 to 0.0, 500.0 to 100.0), oneway = true, name = "Blvd N"),
            road(Bed.RoadKind.PRIMARY, listOf(520.0 to 100.0, 520.0 to 0.0, 520.0 to -100.0), oneway = true, name = "Blvd S"),
            road(Bed.RoadKind.SECONDARY, listOf(400.0 to 0.0, 500.0 to 0.0, 520.0 to 0.0, 620.0 to 0.0), name = "Cross 2"),
        )
        val ringPts = (0..16).map { k ->
            val a = (k % 16).toDouble() / 16.0 * 2.0 * Math.PI
            (1000.0 + Bed.SwiftMath.roundHalfAwayDouble(cos(a) * 320.0) / 16.0) to
                (Bed.SwiftMath.roundHalfAwayDouble(sin(a) * 320.0) / 16.0)
        }
        val rbRoads = listOf(
            road(Bed.RoadKind.SECONDARY, ringPts, oneway = true, name = "Ring Rd"),
            road(Bed.RoadKind.SECONDARY, listOf(1020.0 to 0.0, 1050.0 to 0.0, 1200.0 to 0.0), name = "East Rd"),
            road(Bed.RoadKind.SECONDARY, listOf(980.0 to 0.0, 800.0 to 0.0), name = "West Rd"),
            road(Bed.RoadKind.SECONDARY, listOf(1000.0 to 20.0, 1000.0 to 200.0), name = "South Rd"),
            road(Bed.RoadKind.SECONDARY, listOf(1000.0 to -20.0, 1000.0 to -200.0), name = "North Rd"),
            road(Bed.RoadKind.TERTIARY, listOf(1050.0 to 0.0, 1050.0 to 120.0), name = "Split Rd"),
        )
        val allRoads = baseRoads + rbRoads

        val regions = listOf(
            "tw" to Bed.StreetRegion.TAIWAN,
            "hk" to Bed.StreetRegion.HONG_KONG,
            "fi" to Bed.StreetRegion.FINLAND,
            "jp" to Bed.StreetRegion.JAPAN,
        )
        for ((tag, region) in regions) {
            for (joining in listOf(true, false)) {
                val m = Markings.build(allRoads, origin = Bed.Point(120.0, -80.0), region = region, joining = joining)
                emit(
                    "RM|H", tag, joining, m.junctions.size, m.roundabouts.size, m.marks.size, m.signals.size,
                    m.walks.size, m.stops.size, m.crossings.size, m.crossingSigns.size, m.giveWaySigns.size,
                    m.streetNames.size, m.caps.size,
                )
                for (j in m.junctions) emit("RM|J", dBits(j.x), dBits(j.z))
                for (rb in m.roundabouts) emit("RM|RB", dBits(rb.centre.x), dBits(rb.centre.z), dBits(rb.radius))
                for (mk in m.marks) {
                    val kindTag = when (val k = mk.kind) {
                        Markings.Kind.Crosswalk -> "CW"
                        Markings.Kind.StopLine -> "SL"
                        is Markings.Kind.Arrow -> "AR:${if (k.left) 1 else 0}:${if (k.mirrored) 1 else 0}"
                        is Markings.Kind.ScooterBox -> "SB:${if (k.turn) 1 else 0}"
                        is Markings.Kind.Kerb -> "KB:${if (k.red) 1 else 0}"
                        is Markings.Kind.WalkwayMark -> "WW:${if (k.line) 1 else 0}"
                        Markings.Kind.GiveWay -> "GW"
                    }
                    emit(
                        "RM|M", kindTag, dBits(mk.centre.x), dBits(mk.centre.z), dBits(mk.along.x), dBits(mk.along.z),
                        dBits(mk.length), dBits(mk.width), if (mk.onDeck) 1 else 0,
                        mk.anchor?.let { "${dBits(it.x)}:${dBits(it.z)}" } ?: "-",
                    )
                }
                for (s in m.signals) emit("RM|S", dBits(s.foot.x), dBits(s.foot.z), dBits(s.along.x), dBits(s.along.z), if (s.road == Markings.SignalRoad.MAIN) "M" else "C", s.group)
                for (w in m.walks) emit("RM|W", dBits(w.foot.x), dBits(w.foot.z), dBits(w.facing.x), dBits(w.facing.z), if (w.road == Markings.SignalRoad.MAIN) "M" else "C", w.group)
                for (st in m.stops) emit("RM|ST", dBits(st.point.x), dBits(st.point.z), dBits(st.along.x), dBits(st.along.z), if (st.road == Markings.SignalRoad.MAIN) "M" else "C", st.group)
                for (cr in m.crossings) emit("RM|CR", dBits(cr.centre.x), dBits(cr.centre.z), dBits(cr.out.x), dBits(cr.out.z), dBits(cr.half), if (cr.road == Markings.SignalRoad.MAIN) "M" else "C", cr.group)
                for (cs in m.crossingSigns) emit("RM|CS", dBits(cs.foot.x), dBits(cs.foot.z), dBits(cs.along.x), dBits(cs.along.z))
                for (gw in m.giveWaySigns) emit("RM|GWS", dBits(gw.foot.x), dBits(gw.foot.z), dBits(gw.along.x), dBits(gw.along.z))
                for (sn in m.streetNames) emit("RM|SN", dBits(sn.foot.x), dBits(sn.foot.z), dBits(sn.along.x), dBits(sn.along.z), sn.name)
                for (cap in m.caps) {
                    emit(
                        "RM|CAP", dBits(cap.centre.x), dBits(cap.centre.z), cap.kind.rawValue,
                        cap.ring.joinToString(",") { "${dBits(it.x)}:${dBits(it.z)}" },
                    )
                }
                for ((idx, r) in allRoads.withIndex()) {
                    val cl = m.centreLines(r, idx)
                    val ll = m.laneLinePieces(r, idx)
                    emit(
                        "RM|PL", idx, cl.size, cl.joinToString(",") { it.size.toString() },
                        ll.size, ll.joinToString(",") { it.size.toString() },
                    )
                }
            }
            val dashes = Markings.laneLines(
                listOf(Bed.Point(10.0, 20.0), Bed.Point(95.0, 20.0), Bed.Point(140.0, 55.0)),
                width = 10.0,
                region = region,
            )
            emit(
                "RM|DASH", tag, dashes.size,
                dashes.joinToString(";") { "${dBits(it[0].x)}:${dBits(it[0].z)}>${dBits(it[1].x)}:${dBits(it[1].z)}" },
            )
        }

        emit("RM|VEND", Markings.VENDING_COLOURS.joinToString(",") { it.toString() })
        val mb = Markings.SceneBuilder(drawnGround = { _, _ -> 10f })
        val smallRoads = listOf(
            road(Bed.RoadKind.TRUNK, listOf(-80.0 to 0.0, 0.0 to 0.0, 80.0 to 0.0)),
            road(Bed.RoadKind.SECONDARY, listOf(0.0 to -80.0, 0.0 to 0.0, 0.0 to 80.0)),
        )
        mb.addRoadMarkings(Markings.build(smallRoads, region = Bed.StreetRegion.TAIWAN))
        val nearKeys = mb.nearMeshes.keys.sorted()
        val nearVerts = nearKeys.flatMap { mb.nearMeshes[it]!!.vertices }
        val nearIdxs = nearKeys.flatMap { mb.nearMeshes[it]!!.indices }
        emit("RM|MESH", nearVerts.size, nearIdxs.size)
        for (v in nearVerts) {
            emit("RM|MV", fBits(v.x), fBits(v.y), fBits(v.z), fBits(v.nx), fBits(v.ny), fBits(v.nz), v.color, fBits(v.u), fBits(v.v), fBits(v.layer))
        }

        val signMesh = Bed.Mesh()
        val glyphRects = listOf(Markings.GlyphRect(1, 2, 4, 10), Markings.GlyphRect(8, 2, 3, 10))
        Markings.addStreetNameSign(signMesh, Bed.Vec3(12f, 10.26f, -5f), Bed.Vec3(1f, 0f, 0f), Markings.GlyphLayout(14, glyphRects))
        emit("RM|SIGN", signMesh.vertices.size, signMesh.indices.size)
        for (v in signMesh.vertices) {
            emit("RM|SV", fBits(v.x), fBits(v.y), fBits(v.z), fBits(v.nx), fBits(v.ny), fBits(v.nz), v.color, fBits(v.u), fBits(v.v), fBits(v.layer))
        }

        assertEquals("RoadMarkings sweep lines", 2_662, lines.size)
        val payload = lines.joinToString("\n") + "\n"
        assertEquals("6888db9bfdf52d3023ebbf5b9946435aa65e5bced794051426dc6f90e481ba27", sha256(payload))
    }

    /**
     * Decision 2313: Swift 6.4.3, unmodified `Map3DStreetRegion.laneWidth(_:)` and `Map3DRoadMarkings`
     * (`lanes(oneWayWidth:region:kind:)`, `laneLines(along:width:region:kind:)`), every region and
     * road kind, IEEE-754 decimal bit patterns + LF, UTF-8 SHA-256.
     */
    @Test
    fun swiftGoldenSweepRegionalLanes() {
        val lines = mutableListOf<String>()
        val along = listOf(Bed.Point(10.0, 20.0), Bed.Point(95.0, 20.0), Bed.Point(140.0, 55.0))
        val regions = listOf(
            "tw" to Bed.StreetRegion.TAIWAN,
            "hk" to Bed.StreetRegion.HONG_KONG,
            "fi" to Bed.StreetRegion.FINLAND,
            "jp" to Bed.StreetRegion.JAPAN,
        )
        for ((tag, region) in regions) {
            for (kind in Bed.RoadKind.entries) {
                lines.add("LW $tag ${kind.rawValue} ${fBits(region.laneWidth(kind))}")
                for (width in listOf(kind.width(false).toDouble(), 2.0, 5.3, 6.4, 7.0, 9.7, 10.0, 20.0)) {
                    val lanes = Markings.lanes(width, region, kind)
                    val dashes = Markings.laneLines(along, width, region, kind)
                    lines.add(
                        "LN $tag ${kind.rawValue} ${dBits(width)} ${lanes.count} ${dBits(lanes.width)} ${dashes.size} " +
                            dashes.joinToString(";") { "${dBits(it[0].x)}:${dBits(it[0].z)}>${dBits(it[1].x)}:${dBits(it[1].z)}" },
                    )
                }
            }
        }
        assertEquals("Regional lanes sweep lines", 252, lines.size)
        assertEquals("0607f8cce4ba9bbdff6cf1cd187d70b5a9b4f183b8f5a0c4da0aaf65a967dbba", sha256(lines.joinToString("\n") + "\n"))
    }

    /** Decision 2313: a one-way road's lanes stand in its middle, the rest its shoulders; two-way arrows stay where they were. */
    @Test
    fun oneWayLanesTakeTheRegionsWidth() {
        val motorway = Markings.lanes(13.0, Bed.StreetRegion.TAIWAN, Bed.RoadKind.MOTORWAY)
        assertEquals(Markings.Lanes(3, 3.5), motorway)
        // Finland's 11 m carriageway: three lanes a little narrower than 3.75 m, not two of 5.5 m.
        assertEquals(Markings.Lanes(3, 11.0 / 3.0), Markings.lanes(11.0, Bed.StreetRegion.FINLAND, Bed.RoadKind.TRUNK))
        assertEquals(1, Markings.lanes(3.5, Bed.StreetRegion.JAPAN, Bed.RoadKind.SERVICE).count)

        val straight = listOf(Bed.Point(0.0, 0.0), Bed.Point(100.0, 0.0))
        fun offsets(kind: Bed.RoadKind?): List<Double> =
            Markings.laneLines(straight, 13.0, Bed.StreetRegion.TAIWAN, kind).map { abs(it[0].z) }.distinct()
        assertEquals(1.75, offsets(Bed.RoadKind.MOTORWAY).single(), 1e-9)
        assertEquals("with no kind, the whole width shared", 13.0 / 6.0, offsets(null).first(), 1e-9)

        val bounds = Bed.Bounds(-1_000.0, -1_000.0, 1_000.0, 1_000.0)
        fun arrows(oneway: Boolean): List<Double> {
            val main = Bed.Road(Bed.RoadKind.TRUNK, false, listOf(Bed.Point(-200.0, 0.0), Bed.Point(0.0, 0.0), Bed.Point(200.0, 0.0)), bounds, oneway = oneway)
            val cross = Bed.Road(Bed.RoadKind.SECONDARY, false, listOf(Bed.Point(0.0, -200.0), Bed.Point(0.0, 0.0), Bed.Point(0.0, 200.0)), bounds)
            return Markings.build(listOf(main, cross)).marks
                .filter { it.kind is Markings.Kind.Arrow && abs(it.along.x) > 0.9 && it.along.x > 0 }.map { it.centre.z }.sorted()
        }
        val oneWay = arrows(oneway = true)
        assertEquals(3, oneWay.size)
        assertEquals("in the middle of the road", 0.0, oneWay.sum(), 1e-9)
        assertEquals(3.5, oneWay[1] - oneWay[0], 1e-9)
        assertEquals(listOf(2.75 / 2.0, 2.75 * 1.5), arrows(oneway = false).map { abs(it) }.sorted())
    }

    /**
     * Swift 6.4.4, unmodified `GamePresentation.Map3DScene.Builder` (`bridgeDecks`, `roadRise`,
     * `underHigherDeck`, `roadBeside`, `nearRaisedRoad`), 57 lines, IEEE-754 decimal bit patterns
     * + LF, UTF-8 SHA-256.
     */
    @Test
    fun swiftGoldenSweepRoadBridgeBuilder() {
        val lines = mutableListOf<String>()
        fun emit(vararg parts: Any) {
            lines.add(parts.joinToString(" "))
        }

        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        fun road(pts: List<Pair<Double, Double>>, kind: Bed.RoadKind = Bed.RoadKind.SECONDARY, ramp: Boolean = false, level: Int = 0): Bed.Road =
            Bed.Road(kind = kind, isRamp = ramp, points = pts.map { Bed.Point(it.first, it.second) }, bounds = bounds, bridgeLevel = level)

        val flatGround: (Float, Float) -> Float = { _, _ -> 20f }
        val trackPieces = buildList {
            addAll(straightTrackPieces(64f, 512f, 960f, 512f, 20f, flatGround, isViaduct = false))
            addAll(straightTrackPieces(64f, 750f, 400f, 750f, 23f, flatGround, isViaduct = false))
            addAll(straightTrackPieces(64f, 850f, 400f, 850f, 28f, flatGround, isViaduct = false))
            addAll(straightTrackPieces(64f, 300f, 400f, 300f, 32f, flatGround, isViaduct = true))
        }
        val trackCover = Bed.TrackCover.fromPieces(trackPieces)

        val roads = listOf(
            road(listOf(512.0 to 260.0, 512.0 to 470.0), Bed.RoadKind.SECONDARY),
            road(listOf(512.0 to 470.0, 512.0 to 554.0), Bed.RoadKind.SECONDARY, level = 1),
            road(listOf(512.0 to 554.0, 512.0 to 760.0), Bed.RoadKind.SECONDARY),
            road(listOf(450.0 to 660.0, 512.0 to 660.0, 580.0 to 660.0), Bed.RoadKind.MINOR),
            road(listOf(200.0 to 200.0, 200.0 to 920.0), Bed.RoadKind.PRIMARY),
            road(listOf(600.0 to 380.0, 920.0 to 380.0), Bed.RoadKind.MOTORWAY, level = 2),
            road(listOf(760.0 to 280.0, 760.0 to 480.0), Bed.RoadKind.SECONDARY, level = 1),
            road(listOf(680.0 to 380.0, 720.0 to 420.0, 800.0 to 420.0), Bed.RoadKind.MOTORWAY, ramp = true, level = 1),
            road(listOf(800.0 to 420.0, 960.0 to 420.0), Bed.RoadKind.MOTORWAY, ramp = true, level = 0),
            road(listOf(700.0 to 340.0, 700.0 to 460.0), Bed.RoadKind.MINOR, level = 0),
            road(listOf(560.0 to 180.0, 740.0 to 180.0), Bed.RoadKind.PRIMARY, level = 1),
            road(listOf(820.0 to 180.0, 835.0 to 180.0), Bed.RoadKind.SECONDARY, level = 1),
            road(listOf(100.0 to 100.0, 260.0 to 100.0), Bed.RoadKind.PRIMARY, level = 1),
            road(listOf(100.0 to 118.0, 260.0 to 118.0), Bed.RoadKind.PRIMARY, level = 1),
            road(listOf(180.0 to 60.0, 180.0 to 160.0), Bed.RoadKind.MINOR, level = 0),
        )
        // Bridge index 4 is the river bridge (560,180)-(740,180) crossing water polygon x in [600,700], z in [100,260].
        val riverWet = (0 until 10).map { Bed.Point(600.0 + it * 10.0, 180.0) }
        val map = baseMapFrom(roads, wetByBridgeIndex = mapOf(4 to riverWet))

        val builder = Bridge.Builder(
            originX = 0.0,
            originY = 0.0,
            drawnGround = flatGround,
            trackCover = trackCover,
        )
        val rb = builder.bridgeDecks(map, worldPositionOfLatLon = null)
        builder.roadBridges = rb

        emit("BB|META", rb.pieces.size, rb.decks.size, rb.ends.size, rb.joins.size, rb.openings.size, rb.meetings.size)
        for ((i, d) in rb.decks.withIndex()) {
            emit(
                "BB|D", i, fBits(d.grade), d.lifts.size, d.bounds.size,
                d.lifts.joinToString(";") { "${dBits(it.point.x)}:${dBits(it.point.z)}:${fBits(it.rise)}" },
                d.bounds.joinToString(";") { "${dBits(it.point.x)}:${dBits(it.point.z)}:${fBits(it.height)}:${if (it.isFloor) 1 else 0}:${fBits(it.flat)}" },
            )
        }
        for ((i, p) in rb.pieces.withIndex()) {
            emit(
                "BB|P", i, p.deck, p.level, if (p.isRamp) 1 else 0, if (p.opensFirst) 1 else 0, if (p.opensLast) 1 else 0,
                p.ceiling?.let { fBits(it).toString() } ?: "-",
                p.lifted.size,
                p.lifted.joinToString(";") { "${dBits(it.along)}:${fBits(it.rise)}" },
                p.dips.size,
                p.dips.joinToString(";") { "${dBits(it.from)}:${fBits(it.drop)}:${dBits(it.flat)}:${fBits(it.grade)}" },
                p.ramp?.samples?.size ?: -1,
            )
        }
        for ((i, e) in rb.ends.withIndex()) {
            emit(
                "BB|E", i, dBits(e.point.x), dBits(e.point.z), dBits(e.outward.x), dBits(e.outward.z),
                fBits(e.half), fBits(e.rise), fBits(e.grade), fBits(e.plateau), e.roads.size, e.ways.size,
            )
        }
        for ((i, j) in rb.joins.withIndex()) {
            emit(
                "BB|J", i, dBits(j.point.x), dBits(j.point.z), fBits(j.half), fBits(j.height), fBits(j.plateau),
                fBits(j.grade), fBits(j.reach), if (j.isBridge) 1 else 0, j.roads.size, j.ways.size,
            )
        }
        for (o in rb.openings) {
            emit("BB|O", dBits(o.point.x), dBits(o.point.z), fBits(o.half))
        }
        fun crossingName(c: Bridge.Crossing): String = when (c) {
            Bridge.Crossing.LEVEL -> "level"
            Bridge.Crossing.UNDER_VIADUCT -> "underViaduct"
            Bridge.Crossing.OVER_DEEP_CUTTING -> "overDeepCutting"
            Bridge.Crossing.OVER_CUTTING -> "overCutting"
            Bridge.Crossing.OVER_EMBANKMENT -> "overEmbankment"
            Bridge.Crossing.UNDER_EMBANKMENT -> "underEmbankment"
            Bridge.Crossing.ALONGSIDE -> "alongside"
        }
        for (m in rb.meetings) {
            emit("BB|MT", crossingName(m.crossing), dBits(m.point.x), dBits(m.point.z), fBits(m.rail), fBits(m.ground))
        }

        data class RiseProbe(val x: Double, val z: Double, val deck: Boolean, val level: Int?)
        val riseProbes = listOf(
            RiseProbe(512.0, 512.0, true, null), RiseProbe(512.0, 470.0, true, null),
            RiseProbe(512.0, 580.0, false, null), RiseProbe(512.0, 660.0, false, null),
            RiseProbe(490.0, 660.0, false, null), RiseProbe(200.0, 750.0, false, null),
            RiseProbe(200.0, 850.0, false, null), RiseProbe(200.0, 300.0, false, null),
            RiseProbe(760.0, 380.0, true, 2), RiseProbe(760.0, 380.0, true, 1),
            RiseProbe(760.0, 380.0, true, null), RiseProbe(740.0, 420.0, true, 1),
            RiseProbe(840.0, 420.0, false, null), RiseProbe(650.0, 180.0, true, null),
            RiseProbe(827.0, 180.0, true, null), RiseProbe(180.0, 100.0, true, null),
            RiseProbe(180.0, 118.0, true, null), RiseProbe(900.0, 900.0, false, null),
        )
        for (rp in riseProbes) {
            val r = builder.roadRise(Bed.Point(rp.x, rp.z), along = null, onDeck = rp.deck, requestedLevel = rp.level)
            emit("BB|RR", dBits(rp.x), dBits(rp.z), if (rp.deck) 1 else 0, rp.level ?: 0, fBits(r.rise), if (r.onBridge) 1 else 0)
        }
        emit(
            "BB|UH",
            if (builder.underHigherDeck(Bed.Point(685.0, 382.0), Bed.Dir(1.0, 0.0), 11f)) 1 else 0,
            if (builder.underHigherDeck(Bed.Point(685.0, 382.0), Bed.Dir(1.0, 0.0), 15f)) 1 else 0,
        )
        emit(
            "BB|RB",
            if (builder.roadBeside(Bed.Point(180.0, 118.0), Bed.Point(180.0, 100.0), 20f + Bed.RoadKind.PRIMARY.lift() + 9f, 1.5f)) 1 else 0,
            if (builder.roadBeside(Bed.Point(180.0, 118.0), Bed.Point(180.0, 100.0), 50f, 1.5f)) 1 else 0,
        )
        emit(
            "BB|NR",
            if (builder.nearRaisedRoad(Bed.Point(500.0, 500.0), Bed.Point(520.0, 520.0))) 1 else 0,
            if (builder.nearRaisedRoad(Bed.Point(900.0, 900.0), Bed.Point(950.0, 950.0))) 1 else 0,
        )

        assertEquals("RoadBridgeBuilder sweep lines", 57, lines.size)
        val payload = lines.joinToString("\n") + "\n"
        assertEquals("a998702b7b44d55d178111d59c97b1e5d249db5b1dd6ae7681bab6f0b15107c5", sha256(payload))
    }

    // endregion

    // region 3. Focused unit tests

    @Test
    fun roadBedBuildingGuardClampsCutReachesAndBisectsWalls() {
        val guard = Bed.BuildingGuard()
        guard.add(listOf(Bed.Point(10.0, 5.0), Bed.Point(20.0, 5.0), Bed.Point(20.0, 15.0), Bed.Point(10.0, 15.0)))
        assertTrue(guard.contains(Bed.Point(15.0, 10.0)))
        assertTrue(guard.contains(Bed.Point(9.9, 10.0), margin = 0.2))
        assertFalse(guard.contains(Bed.Point(5.0, 10.0)))

        val clamped = guard.clampReaches(
            at = Bed.Point(15.0, 0.0),
            along = Bed.Dir(1.0, 0.0),
            half = 6.0,
            minusReach = 8.0,
            plusReach = 8.0,
        )
        // For along = (1, 0), across = (-along.z, along.x) = (0, 1), so building edge at z = 5
        // (within half + 0.35 = 6.35) clamps plusReach to 5.0 - 0.20 = 4.80.
        assertFalse(clamped.blocked)
        assertEquals(8.0, clamped.minus, 1e-6)
        assertEquals(4.8, clamped.plus, 1e-6)

        val blocked = guard.clampReaches(
            at = Bed.Point(15.0, 10.0),
            along = Bed.Dir(1.0, 0.0),
            half = 4.0,
            minusReach = 4.0,
            plusReach = 4.0,
        )
        assertTrue(blocked.blocked)

        // Decision 2378: a corner 0.3 m from the middle line narrows its own side to the setback; one on
        // each side leaves 0.4 m; ground asked for on a corner's side alone leaves no room.
        val corners = Bed.BuildingGuard()
        corners.add(listOf(Bed.Point(50.0, 0.3), Bed.Point(56.0, 8.0), Bed.Point(44.0, 8.0)))
        val near = corners.clampReaches(Bed.Point(50.0, 0.0), Bed.Dir(1.0, 0.0), 6.0, 6.0, 6.0)
        assertEquals(Bed.ClampResult(blocked = false, minus = 6.0, plus = 0.2, tight = true), near)
        assertTrue(corners.clampReaches(Bed.Point(50.0, 0.0), Bed.Dir(1.0, 0.0), 6.0, -1.0, 6.0).blocked)
        corners.add(listOf(Bed.Point(50.0, -0.3), Bed.Point(56.0, -8.0), Bed.Point(44.0, -8.0)))
        val between = corners.clampReaches(Bed.Point(50.0, 0.0), Bed.Dir(1.0, 0.0), 6.0, 6.0, 6.0)
        assertEquals(Bed.ClampResult(blocked = false, minus = 0.2, plus = 0.2, tight = true), between)

        // Verify cut vs fill wall colours, rail threshold, and Hong Kong paved cut colour
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        val line = Bed.Road(Bed.RoadKind.SECONDARY, false, listOf(Bed.Point(500.0, 256.0), Bed.Point(500.0, 280.0)), bounds)
        fun wallVertices(drop: Float, hk: Boolean = false, withBldg: Boolean = false): List<Bed.Vertex> {
            val b = Bed.Builder(
                streetsRegion = if (hk) Bed.StreetRegion.HONG_KONG else Bed.StreetRegion.TAIWAN,
                drawnGround = { _, _ -> 20f },
            )
            val bed = b.buildRoadBed(baseMapFrom(listOf(line)))
            val p = bed.pieces[0]
            val lift = Bed.SIDEWALK_LIFT - 0.02f
            p.levels = p.along.map { (20f + drop) - lift }
            if (withBldg) {
                bed.buildingGuard.add(
                    listOf(Bed.Point(506.7, 266.0), Bed.Point(510.0, 266.0), Bed.Point(510.0, 268.0), Bed.Point(506.7, 268.0)),
                )
            }
            b.roadBed = bed
            b.addRoadBedWalls(listOf(line))
            return b.meshes.values.flatMap { it.vertices }
        }

        val cutTw = wallVertices(-3f, hk = false)
        val cutHk = wallVertices(-3f, hk = true)
        assertEquals(2 * 8 * 4, cutTw.size)
        assertTrue(cutTw.any { it.color == Bed.Color.CONCRETE })
        assertTrue(cutHk.any { it.color == Bed.Color.PAVED })
        assertFalse(cutTw.any { it.color == Bed.Color.RAIL })

        val lowFill = wallVertices(1f)
        val tallFill = wallVertices(3f)
        assertFalse(lowFill.any { it.color == Bed.Color.RAIL })
        assertTrue(tallFill.any { it.color == Bed.Color.RAIL })

        val bisected = wallVertices(3f, withBldg = true)
        assertTrue("Bisecting around a building should produce multiple panels", bisected.size > tallFill.size)
    }

    @Test
    fun roadBedAppendOwnRoadBedsSnapsEndpointsAndPreservesSwiftOffsetQuirk() {
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        val main = Bed.Road(Bed.RoadKind.PRIMARY, false, listOf(Bed.Point(100.0, 200.0), Bed.Point(300.0, 200.0)), bounds)
        val b = Bed.Builder(drawnGround = { x, _ -> 20f + x * 0.05f })
        b.roadBed = b.buildRoadBed(baseMapFrom(listOf(main)))
        val snapLevel = requireNotNull(b.roadBed.level(Bed.Point(200.0, 200.0), null, onDeck = false))

        // Own road meeting the main street snaps its start to the existing bed level.
        val own = Bed.Road(Bed.RoadKind.MINOR, false, listOf(Bed.Point(200.0, 200.0), Bed.Point(200.0, 260.0)), bounds)
        b.appendOwnRoadBeds(listOf(own))
        assertEquals(2, b.roadBed.pieces.size)
        assertEquals(snapLevel, b.roadBed.pieces[1].levels.first(), 1e-5f)

        // Preserved Swift quirk: skipping a bridge road at offset 0 causes `startIndex + offset != pieces.count`
        // for subsequent ground roads in the same batch, so none are appended.
        val bridgeThenGround = listOf(
            Bed.Road(Bed.RoadKind.MINOR, false, listOf(Bed.Point(400.0, 200.0), Bed.Point(460.0, 200.0)), bounds, bridgeLevel = 1),
            Bed.Road(Bed.RoadKind.MINOR, false, listOf(Bed.Point(400.0, 240.0), Bed.Point(460.0, 240.0)), bounds, bridgeLevel = 0),
        )
        b.appendOwnRoadBeds(bridgeThenGround)
        assertEquals(2, b.roadBed.pieces.size)
    }

    @Test
    fun roadBedBendsAndParallelJunctionHierarchy() {
        // Douglas-Peucker keeps fixed points and bends exceeding tolerance (0.05 m).
        val along = listOf(0.0, 10.0, 20.0, 30.0, 40.0)
        val levels = listOf(10f, 10.26f, 10.50f, 10.24f, 10f)
        val fixed = listOf(true, false, false, false, true)
        assertEquals(listOf(0, 2, 4), Bed.bends(along, levels, fixed))
        assertEquals(listOf(0, 1, 2, 4), Bed.bends(along, listOf(10f, 10.02f, 10.50f, 10.24f, 10f), fixed))

        // Higher-class road (primary) dominates junction elevation over minor road.
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        val primary = Bed.Road(Bed.RoadKind.PRIMARY, false, listOf(Bed.Point(100.0, 300.0), Bed.Point(500.0, 300.0)), bounds)
        val minor = Bed.Road(Bed.RoadKind.MINOR, false, listOf(Bed.Point(300.0, 300.0), Bed.Point(300.0, 460.0)), bounds)
        val b = Bed.Builder(drawnGround = makeDrawnGround { col, row -> 20 + 4 * col + 2 * row })
        val bed = b.buildRoadBed(baseMapFrom(listOf(primary, minor)))
        b.roadBed = bed
        val atPrimary = Bed.level(bed.pieces[0].along, bed.pieces[0].levels, 200.0)
        val atMinorStart = bed.pieces[1].levels.first()
        assertEquals(atPrimary, atMinorStart, 1e-4f)
        assertNotNull(bed.level(Bed.Point(300.0, 300.0), null, onDeck = false))
    }

    @Test
    fun roadMarkingsCrossroadsAllFourRegionsAndRoundabout() {
        val everywhere = Bed.Bounds(-1_000.0, -1_000.0, 1_000.0, 1_000.0)
        fun r(kind: Bed.RoadKind, pts: List<Pair<Double, Double>>, oneway: Boolean = false, name: String? = null) =
            Bed.Road(kind, false, pts.map { Bed.Point(it.first, it.second) }, everywhere, oneway = oneway, name = name)

        val crossroads = listOf(
            r(Bed.RoadKind.PRIMARY, listOf(-200.0 to 0.0, 0.0 to 0.0, 200.0 to 0.0), name = "Main"),
            r(Bed.RoadKind.SECONDARY, listOf(0.0 to -200.0, 0.0 to 0.0, 0.0 to 200.0), name = "Cross"),
        )
        val tw = Markings.build(crossroads, region = Bed.StreetRegion.TAIWAN)
        assertEquals(1, tw.junctions.size)
        assertEquals(4, tw.marks.count { it.kind == Markings.Kind.Crosswalk })
        assertEquals(4, tw.marks.count { it.kind == Markings.Kind.StopLine })
        assertEquals(4, tw.signals.size)
        assertEquals(2, tw.signals.count { it.road == Markings.SignalRoad.MAIN })
        assertEquals(2, tw.signals.count { it.road == Markings.SignalRoad.CROSS })
        assertTrue(tw.marks.any { it.kind is Markings.Kind.ScooterBox })
        assertTrue(tw.marks.any { it.kind is Markings.Kind.Kerb })
        assertTrue(tw.streetNames.isEmpty())

        val hk = Markings.build(crossroads, region = Bed.StreetRegion.HONG_KONG)
        assertFalse(hk.marks.any { it.kind is Markings.Kind.ScooterBox })
        assertTrue(hk.marks.any { it.kind == Markings.Kind.Kerb(red = false) })
        val jp = Markings.build(crossroads, region = Bed.StreetRegion.JAPAN)
        assertFalse(jp.marks.any { it.kind is Markings.Kind.Kerb })
        val fi = Markings.build(crossroads, region = Bed.StreetRegion.FINLAND)
        assertTrue("Finland places street-name signs", fi.streetNames.isNotEmpty())
        assertFalse(fi.marks.any { it.kind is Markings.Kind.ScooterBox })

        // Roundabout in Finland yields give-way triangles & give-way signs, no traffic signals at ring junctions.
        val ringPts = (0..16).map { k ->
            val a = (k % 16).toDouble() / 16.0 * 2.0 * Math.PI
            (cos(a) * 20.0) to (sin(a) * 20.0)
        }
        val rbRoads = listOf(
            r(Bed.RoadKind.SECONDARY, ringPts, oneway = true),
            r(Bed.RoadKind.SECONDARY, listOf(20.0 to 0.0, 160.0 to 0.0)),
            r(Bed.RoadKind.SECONDARY, listOf(-20.0 to 0.0, -160.0 to 0.0)),
            r(Bed.RoadKind.SECONDARY, listOf(0.0 to 20.0, 0.0 to 160.0)),
            r(Bed.RoadKind.SECONDARY, listOf(0.0 to -20.0, 0.0 to -160.0)),
        )
        val fiRb = Markings.build(rbRoads, region = Bed.StreetRegion.FINLAND)
        assertEquals(1, fiRb.roundabouts.size)
        assertTrue(fiRb.signals.isEmpty())
        assertTrue(fiRb.marks.any { it.kind == Markings.Kind.GiveWay })
        assertTrue(fiRb.giveWaySigns.isNotEmpty())

        // Divided boulevard cluster merging (`joining = true` vs `joining = false`).
        val blvd = listOf(
            r(Bed.RoadKind.PRIMARY, listOf(0.0 to -100.0, 0.0 to 0.0, 0.0 to 100.0), oneway = true),
            r(Bed.RoadKind.PRIMARY, listOf(20.0 to 100.0, 20.0 to 0.0, 20.0 to -100.0), oneway = true),
            r(Bed.RoadKind.SECONDARY, listOf(-100.0 to 0.0, 0.0 to 0.0, 20.0 to 0.0, 120.0 to 0.0)),
        )
        val joined = Markings.build(blvd, region = Bed.StreetRegion.TAIWAN, joining = true)
        val split = Markings.build(blvd, region = Bed.StreetRegion.TAIWAN, joining = false)
        assertTrue("Joining a divided boulevard suppresses inner crosswalks/signals", joined.signals.size < split.signals.size)
    }

    /** Decision 2288: a viaduct's fork, or a bridge over a street, is no junction and has no bus stop along it. */
    @Test
    fun roadMarkingsMakeNoJunctionOfRoadsOnBridges() {
        val bounds = Bed.Bounds(-10_000.0, -10_000.0, 10_000.0, 10_000.0)
        fun road(kind: Bed.RoadKind, vararg pts: Pair<Double, Double>, level: Int = 0): Bed.Road =
            Bed.Road(kind = kind, isRamp = false, points = pts.map { Bed.Point(it.first, it.second) }, bounds = bounds, bridgeLevel = level)
        fun signalsAndWalks(roads: List<Bed.Road>): Pair<Int, Int> = Markings.build(roads).let { it.signals.size to it.walks.size }

        val street = road(Bed.RoadKind.PRIMARY, -200.0 to 0.0, 0.0 to 0.0, 200.0 to 0.0)
        val cross = road(Bed.RoadKind.SECONDARY, 0.0 to -200.0, 0.0 to 0.0, 0.0 to 200.0)
        val deck = road(Bed.RoadKind.TRUNK, -150.0 to -150.0, 0.0 to 0.0, 150.0 to 150.0, level = 1)
        val branch = road(Bed.RoadKind.PRIMARY, 0.0 to 0.0, 0.0 to 200.0, level = 1)
        assertEquals("a viaduct's fork", 0 to 0, signalsAndWalks(listOf(deck, branch)))
        assertEquals("a viaduct over one street", 0 to 0, signalsAndWalks(listOf(street, deck)))
        assertEquals("the streets' crossroads under it", 4 to 8, signalsAndWalks(listOf(deck, street, cross)))

        // A bridge ending at a junction: its centre line stops at the primary road's half + the gap + the crossing.
        val tee = listOf(street, road(Bed.RoadKind.SECONDARY, 0.0 to 0.0, 0.0 to 200.0))
        val landing = road(Bed.RoadKind.SECONDARY, 0.0 to -200.0, 0.0 to 0.0, level = 1)
        val line = Markings.build(tee + landing).centreLines(landing, 2).single()
        assertEquals(-(4.5 + Markings.KERB_GAP + Markings.CROSSWALK_DEPTH), line.last().z, 1e-9)

        val long = road(Bed.RoadKind.PRIMARY, -3_000.0 to 0.0, 3_000.0 to 0.0, level = 1)
        val builder = Markings.SceneBuilder(drawnGround = { _, _ -> 10f }, models = Markings.StreetModelCatalog(busStopShelter = 20, vending = 26))
        builder.addStreetStops(listOf(long), Markings.build(listOf(long)))
        assertTrue(builder.props.values.flatten().isEmpty())
    }

    @Test
    fun roadMarkingsStreetStopsFurnitureAndStreetNameSignGeometry() {
        val bounds = Bed.Bounds(0.0, 0.0, 1_000.0, 1_000.0)
        val road = Bed.Road(Bed.RoadKind.PRIMARY, false, listOf(Bed.Point(0.0, 200.0), Bed.Point(900.0, 200.0)), bounds, name = "Avenue")
        val catalog = Markings.StreetModelCatalog(
            signalGo = 1,
            signalStop = 2,
            finlandBusStop = 10,
            finlandShelter = 11,
            japanBusStop = 12,
            busStopShelter = 20,
            busStopPole = 21,
            postBoxes = 22,
            bikeRack = 23,
            bicycleModels = mapOf(Markings.BicycleUnit.BICYCLE to 24, Markings.BicycleUnit.PUBLIC_BIKE to 25),
            vending = 26,
        )
        val twBuilder = Markings.SceneBuilder(
            streetLifeRegion = Bed.StreetRegion.TAIWAN,
            drawnGround = { _, _ -> 10f },
            models = catalog,
        )
        val twMarkings = Markings.build(listOf(road), region = Bed.StreetRegion.TAIWAN)
        twBuilder.addStreetStops(listOf(road), twMarkings)
        val placed = twBuilder.props.values.flatten()
        assertTrue("Taiwan primary road should place bus stop shelters", placed.any { it.model == 20 })

        // Preserved Swift behavior: Japan `ownSign` leaves `sheltered == false`, so vending machines
        // bypass the 40% shelter gate and appear at every Japan stop.
        val jpBuilder = Markings.SceneBuilder(
            streetLifeRegion = Bed.StreetRegion.JAPAN,
            drawnGround = { _, _ -> 10f },
            models = catalog,
        )
        jpBuilder.addStreetStops(listOf(road), Markings.build(listOf(road), region = Bed.StreetRegion.JAPAN))
        val jpPlaced = jpBuilder.props.values.flatten()
        val jpStops = jpPlaced.count { it.model == 12 }
        val jpVending = jpPlaced.count { it.model == 26 }
        assertTrue(jpStops > 0)
        assertEquals(jpStops, jpVending)

        // Street-name sign builds post + plate (2 five-face boxes = 10 quads = 40 verts) +
        // 2 faces × (4 border quads + 1 glyph quad) (10 quads = 40 verts) = 80 verts, 120 indices.
        val signMesh = Bed.Mesh()
        val glyphs = Markings.GlyphLayout(10, listOf(Markings.GlyphRect(0, 0, 4, 8)))
        Markings.addStreetNameSign(signMesh, Bed.Vec3(0f, 0f, 0f), Bed.Vec3(1f, 0f, 0f), glyphs)
        assertEquals(80, signMesh.vertices.size)
        assertEquals(120, signMesh.indices.size)

        // Junction cap is skipped when roadRise reports elevated/onBridge.
        val capBuilder = Markings.SceneBuilder(
            drawnGround = { _, _ -> 10f },
            roadRise = { _, _, _ -> Bed.RoadRiseResult(5f, true) },
        )
        capBuilder.addJunctionCaps(
            listOf(
                Markings.JunctionCap(
                    Bed.Point(0.0, 0.0),
                    listOf(Bed.Point(5.0, 0.0), Bed.Point(0.0, 5.0), Bed.Point(-5.0, 0.0)),
                    Bed.RoadKind.PRIMARY,
                ),
            ),
        )
        assertTrue(capBuilder.nearMeshes.isEmpty())
    }

    /**
     * Decision 2256: high roads over a low viaduct and links beside their main road, against Swift 6.4's own
     * `pieceRise` every 20 m of every bridge: scene, piece, step and the IEEE-754 bit pattern + LF, UTF-8 SHA-256.
     */
    @Test
    fun swiftGoldenSweepElevatedRoadHeights() {
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        fun road(pts: List<Pair<Double, Double>>, level: Int, kind: Bed.RoadKind = Bed.RoadKind.MOTORWAY, link: Boolean = false): Bed.Road =
            Bed.Road(kind = kind, isRamp = link, points = pts.map { Bed.Point(it.first, it.second) }, bounds = bounds, bridgeLevel = level)
        val flatGround: (Float, Float) -> Float = { _, _ -> 20f }
        val scenes = mutableListOf(
            listOf(512f to 32f) to listOf(
                road(listOf(300.0 to 60.0, 300.0 to 964.0), 3),
                road(listOf(300.0 to 60.0, 700.0 to 60.0, 700.0 to 964.0), 1, Bed.RoadKind.SECONDARY),
            ),
            listOf(500f to 33f, 520f to 34f) to listOf(road(listOf(500.0 to 60.0, 500.0 to 964.0), 2)),
            listOf(512f to 32f) to listOf(
                road(listOf(400.0 to 60.0, 620.0 to 964.0), 2),
                road(listOf(300.0 to 700.0, 800.0 to 700.0), 0, Bed.RoadKind.MINOR),
            ),
        )
        for (run in listOf(90.0, 150.0, 260.0)) {
            scenes.add(
                emptyList<Pair<Float, Float>>() to listOf(
                    road(listOf(60.0 to 500.0, 964.0 to 500.0), 1),
                    road(listOf(400.0 to 500.0, 400.0 + run to 500.0 + run / 10.0), 1, link = true),
                    road(listOf(400.0 + run to 500.0 + run / 10.0, 900.0 to 500.0 + run / 10.0), 0, link = true),
                    road(listOf(520.0 to 200.0, 520.0 to 800.0), 0, Bed.RoadKind.MINOR),
                ),
            )
        }
        val lines = mutableListOf<String>()
        for ((index, scene) in scenes.withIndex()) {
            val pieces = scene.first.flatMap { (z, rail) -> straightTrackPieces(64f, z, 960f, z, rail, flatGround, isViaduct = true) }
            val builder = Bridge.Builder(originX = 0.0, originY = 0.0, drawnGround = flatGround, trackCover = Bed.TrackCover.fromPieces(pieces))
            val bridges = builder.bridgeDecks(baseMapFrom(scene.second))
            for ((number, piece) in bridges.pieces.withIndex()) {
                for (step in 0..40) {
                    val rise = builder.pieceRise(bridges, number, piece.point(step * 20.0))
                    lines.add("BC $index $number $step ${fBits(rise)}")
                }
            }
        }
        assertEquals("elevated road sweep lines", 410, lines.size)
        assertEquals("44106ef1aa0d49f0e32b1cf541dbd97d5bb7f3981cc8948a3e7bf9b2cfa1e50c", sha256(lines.joinToString("\n") + "\n"))
    }

    /**
     * Decision 2342 (LINK-ON-LINK): a link road lying on another link stays level with it. Every piece's
     * height each 20 m, bit for bit as Swift's `testALinkRoadStaysLevelWithTheLinkItLiesOn` lays them.
     */
    @Test
    fun swiftGoldenSweepLinkOnLinkHeights() {
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        fun road(pts: List<Pair<Double, Double>>, level: Int, kind: Bed.RoadKind = Bed.RoadKind.MOTORWAY, link: Boolean = false): Bed.Road =
            Bed.Road(kind = kind, isRamp = link, points = pts.map { Bed.Point(it.first, it.second) }, bounds = bounds, bridgeLevel = level)
        val roads = listOf(
            road(listOf(60.0 to 500.0, 964.0 to 500.0), 1),
            road(listOf(300.0 to 500.0, 420.0 to 530.0, 900.0 to 700.0), 1, link = true),
            road(listOf(420.0 to 530.0, 520.0 to 562.0, 600.0 to 620.0), 1, link = true),
            road(listOf(350.0 to 200.0, 350.0 to 900.0), 0, Bed.RoadKind.MINOR),
        )
        val builder = Bridge.Builder(originX = 0.0, originY = 0.0, drawnGround = { _, _ -> 20f }, trackCover = Bed.TrackCover.fromPieces(emptyList()))
        val bridges = builder.bridgeDecks(baseMapFrom(roads))
        val lines = mutableListOf<String>()
        for ((number, piece) in bridges.pieces.withIndex()) {
            for (step in 0..40) {
                lines.add("LL $number $step ${fBits(builder.pieceRise(bridges, number, piece.point(step * 20.0)))}")
            }
        }
        assertTrue("the short link is held up", bridges.pieces.any { it.isRamp && it.held.isNotEmpty() })
        assertEquals("link on link sweep lines", 123, lines.size)
        assertEquals("fa3e55554efa22410c798c778be6f824570b3c301a41d11b1d7dd9bbc887d91b", sha256(lines.joinToString("\n") + "\n"))
    }

    /** The grounds [swiftGoldenSweepLevelDecks] lays its decks on, as Swift's `Map3DRoadLevelDeckTests` has them. */
    private val levelDeckGrounds: List<(col: Int, row: Int) -> Int> = listOf(
        { _, _ -> 20 },
        { col, _ -> 20 + col },
        { col, _ -> 20 + 10 * col },
        { col, _ -> 20 + 25 * abs(col - 8) },
        { col, row -> 20 + (col * 7 + row * 13) % 29 },
    )

    /** Numbers in a fixed order, the same in Swift. */
    private class Dice(var state: UInt) {
        fun next(count: Int): Int {
            state = state * 1_664_525u + 1_013_904_223u
            return ((state shr 8) % count.toUInt()).toInt()
        }
    }

    private fun levelDeck(dice: Dice, ground: (Bed.Point) -> Float, bounds: Boolean): Bridge.Deck {
        fun place(): Bed.Point {
            val x = (64 + dice.next(3_585)).toDouble() / 4.0
            return Bed.Point(x, (64 + dice.next(3_585)).toDouble() / 4.0)
        }
        val lifts = List(1 + dice.next(3)) {
            val p = place()
            Bridge.Lift(p, Bridge.rise(1 + dice.next(5)), ground(p))
        }
        val controls = List(dice.next(3)) {
            val p = place()
            Bridge.Lift(p, (4 + dice.next(20)).toFloat(), ground(p))
        }
        val held = List(if (bounds) 1 + dice.next(3) else 0) {
            val p = place()
            val isFloor = dice.next(3) > 0
            val level = dice.next(4)
            val height = ground(p) + dice.next(24).toFloat()
            Bridge.Bound(p, height, isFloor, (dice.next(3) * 15).toFloat(), if (level == 0) null else level)
        }
        val grade = listOf(0.05f, 0.06f, 0.08f)[dice.next(3)]
        val limits = List(dice.next(3)) {
            val p = place()
            Bridge.Limit(p, ground(p) + dice.next(12).toFloat())
        }
        return Bridge.Deck(lifts, grade, held, controls, limits)
    }

    /**
     * Decision 2384: decks held at their height over the sea, on level ground, two slopes, a steep valley and
     * broken ground, with what holds them up and down: every number bit for bit as Swift's
     * `Map3DRoadLevelDeckTests.testTheSweepAndroidLocks` (which locks the same hash) gives it.
     */
    @Test
    fun swiftGoldenSweepLevelDecks() {
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        fun road(pts: List<Pair<Double, Double>>, level: Int = 0, kind: Bed.RoadKind = Bed.RoadKind.TRUNK, link: Boolean = false): Bed.Road =
            Bed.Road(kind = kind, isRamp = link, points = pts.map { Bed.Point(it.first, it.second) }, bounds = bounds, bridgeLevel = level)
        val lines = mutableListOf<String>()
        for ((index, height) in levelDeckGrounds.withIndex()) {
            val drawn = makeDrawnGround(height)
            val builder = Bridge.Builder(originX = 0.0, originY = 0.0, drawnGround = drawn, trackCover = Bed.TrackCover.fromPieces(emptyList()))
            fun ground(p: Bed.Point): Float = drawn(p.x.toFloat(), p.z.toFloat())
            val dice = Dice(7u + index.toUInt())
            for (number in 0 until 60) {
                val deck = levelDeck(dice, ::ground, bounds = number % 2 == 1)
                val level = 1 + dice.next(4)
                repeat(8) {
                    val x = dice.next(3_840).toDouble() / 4.0
                    val p = Bed.Point(x, dice.next(3_840).toDouble() / 4.0)
                    val bed = if (dice.next(2) == 0) null else ground(p) + (dice.next(5) - 2).toFloat()
                    lines.add("D $index $number ${fBits(builder.deckRise(deck, p, level, bed))}")
                }
            }
            val roads = listOf(
                road(listOf(60.0 to 500.0, 964.0 to 500.0), 2, Bed.RoadKind.MOTORWAY),
                road(listOf(300.0 to 500.0, 420.0 to 530.0, 900.0 to 700.0), 1, Bed.RoadKind.PRIMARY),
                road(listOf(350.0 to 200.0, 350.0 to 900.0), kind = Bed.RoadKind.MINOR),
                road(listOf(700.0 to 200.0, 700.0 to 900.0), kind = Bed.RoadKind.MINOR),
                road(listOf(120.0 to 120.0, 120.0 to 900.0), 1),
                // A link road off the motorway down to the ground.
                road(listOf(560.0 to 500.0, 700.0 to 470.0, 860.0 to 400.0), 2, Bed.RoadKind.MOTORWAY, link = true),
            )
            val bridges = builder.bridgeDecks(baseMapFrom(roads))
            for ((number, piece) in bridges.pieces.withIndex()) {
                for (step in 0..48) {
                    lines.add("P $index $number $step ${fBits(builder.pieceRise(bridges, number, piece.point(step * 20.0)))}")
                }
            }
            for (end in bridges.ends) lines.add("E $index ${fBits(end.rise)} ${fBits(end.grade)}")
            // And over the roads' beds, cut and filled off the ground.
            builder.roadBed = Bed.Builder(originX = 0.0, originY = 0.0, drawnGround = drawn).buildRoadBed(baseMapFrom(roads))
            val bedded = builder.bridgeDecks(baseMapFrom(roads))
            for ((number, piece) in bedded.pieces.withIndex()) {
                for (step in 0..48) {
                    lines.add("B $index $number $step ${fBits(builder.pieceRise(bedded, number, piece.point(step * 20.0)))}")
                }
            }
            for (end in bedded.ends) lines.add("F $index ${fBits(end.rise)} ${fBits(end.grade)}")
        }
        var hash = 0xcbf29ce484222325uL
        for (byte in lines.joinToString("\n").encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        assertEquals("level deck sweep lines", 4_390, lines.size)
        assertEquals("change Swift's sweep with it", "3caae13bcfa96caf", hash.toString(16))
    }

    /** Decision 2384: on level ground the deck stands as it did; on a slope it is level round what it crosses. */
    @Test
    fun aViaductRunsLevelAcrossASlope() {
        val lift = Bed.Point(512.0, 500.0)
        val slope: (Float, Float) -> Float = { x, _ -> 20f + x / 64f }
        val deck = Bridge.Deck(listOf(Bridge.Lift(lift, 9f, slope(512f, 500f))), 0.05f, emptyList())
        val builder = Bridge.Builder(drawnGround = slope)
        for (x in 362..662 step 10) {
            assertEquals("level at $x", 37f, slope(x.toFloat(), 500f) + builder.deckRise(deck, Bed.Point(x.toDouble(), 500.0), 1), 0.002f)
        }
        // 1 in 4: 40 m up at most downhill, and still 5 m over the ground uphill.
        val cliff: (Float, Float) -> Float = { x, _ -> x / 4f }
        val steep = Bridge.Deck(listOf(Bridge.Lift(lift, 9f, cliff(512f, 500f))), 0.05f, emptyList())
        val hill = Bridge.Builder(drawnGround = cliff)
        assertEquals(Bridge.ABSOLUTE_CAP, hill.deckRise(steep, Bed.Point(362.0, 500.0), 1), 0.002f)
        assertEquals(Bridge.ABSOLUTE_KEEP, hill.deckRise(steep, Bed.Point(662.0, 500.0), 1), 0.002f)
        assertEquals(9f, hill.deckRise(steep, lift, 1), 0.002f)
        // Where it comes down to the ground downhill it stands as high as it did, and goes up from there at its grade.
        val ended = steep.copy(limits = listOf(Bridge.Limit(Bed.Point(362.0, 500.0), cliff(362f, 500f) + 9f)))
        assertEquals(9f, hill.deckRise(ended, Bed.Point(362.0, 500.0), 1), 0.002f)
        assertEquals(9f, hill.deckRise(ended, lift, 1), 0.002f)
        // A road's lights stand on it from this height up.
        assertEquals(Bridge.ABSOLUTE_KEEP, Map3DRoadParapetLampsEngine.LOWEST, 0f)
    }

    /** Decision 2256: a reference point holds a viaduct up at its own level at most, and never a link road. */
    @Test
    fun referencePointsHoldAViaductUpAtItsOwnLevel() {
        val bounds = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
        val builder = Bridge.Builder(originX = 0.0, originY = 0.0, drawnGround = { _, _ -> 20f }, trackCover = Bed.TrackCover.fromPieces(emptyList()))
        fun decks(link: Boolean, references: List<Bridge.Lift>): Bridge.RoadBridges {
            val line = listOf(Bed.Point(112.0, 512.0), Bed.Point(912.0, 512.0))
            val road = Bed.Road(kind = Bed.RoadKind.MOTORWAY, isRamp = link, points = line, bounds = bounds, bridgeLevel = 1)
            return builder.bridgeDecks(baseMapFrom(listOf(road)), references = references)
        }
        val middle = Bed.Point(512.0, 512.0)
        val near = listOf(Bridge.Lift(Bed.Point(512.0, 515.0), 16f))
        assertEquals(0f, builder.pieceRise(decks(false, emptyList()), 0, middle), 0f)
        assertEquals(Bridge.rise(1), builder.pieceRise(decks(false, near), 0, middle), 0f)
        assertTrue(decks(false, listOf(Bridge.Lift(Bed.Point(512.0, 530.0), 16f))).decks.all { it.controls.isEmpty() })
        assertTrue(decks(true, near).decks.all { it.controls.isEmpty() })
    }

    @Test
    fun roadBridgeBuilderTrackClearancesRidesOverAndRoadMeetsTrack() {
        val girder = Bridge.OVER_TRACK - 0.04f - Bed.ElevatedLook.ROAD_BRIDGE.girderDepth
        assertTrue(girder >= Bed.Trenches.BRIDGE_DEPTH)

        val viaductTrack = Bed.TrackPiece(
            a = Bed.Vec3(0f, 30f, 0f),
            b = Bed.Vec3(16f, 30f, 0f),
            groundA = 15f,
            groundB = 15f,
            isViaduct = true,
        )
        val a = Bed.Point(0.0, 2.0)
        val b = Bed.Point(16.0, 3.0)
        for (room in listOf(0f, 3f, 8.1f, 9.4f)) {
            assertFalse("level 1 with $room m room passes under viaduct", Bridge.ridesOver(a, b, 1, viaductTrack, room))
        }
        assertTrue(Bridge.ridesOver(a, b, 1, viaductTrack, -2f))
        assertTrue(Bridge.ridesOver(a, b, 2, viaductTrack, 8.1f))
        assertFalse(Bridge.ridesOver(a, b, 2, viaductTrack, 16f))
        // Decision 2256: one crossing the track goes the way nearer its own level.
        val across = Bed.Point(2.0, 20.0)
        assertTrue(Bridge.ridesOver(a, across, 2, viaductTrack, 3f))
        assertFalse(Bridge.ridesOver(a, across, 2, viaductTrack, 12f))
        assertTrue(Bridge.ridesOver(a, across, 3, viaductTrack, 12f))
        assertFalse(Bridge.ridesOver(a, across, 1, viaductTrack, 3f))

        // All 7 Crossing classifications in roadMeetsTrack:
        assertEquals(Bridge.Crossing.ALONGSIDE, Bridge.roadMeetsTrack(0.2f, false, 20f, 20f, 0.27f) { false })
        assertEquals(Bridge.Crossing.UNDER_VIADUCT, Bridge.roadMeetsTrack(1f, true, 30f, 20f, 0.27f) { false })
        assertEquals(Bridge.Crossing.OVER_DEEP_CUTTING, Bridge.roadMeetsTrack(1f, false, 10f, 20f, 0.27f) { true })
        assertEquals(Bridge.Crossing.OVER_CUTTING, Bridge.roadMeetsTrack(1f, false, 18f, 20f, 0.27f) { true })
        assertEquals(Bridge.Crossing.UNDER_EMBANKMENT, Bridge.roadMeetsTrack(1f, false, 28f, 20f, 0.27f) { false })
        assertEquals(Bridge.Crossing.OVER_EMBANKMENT, Bridge.roadMeetsTrack(1f, false, 22f, 20f, 0.27f) { false })
        assertEquals(Bridge.Crossing.LEVEL, Bridge.roadMeetsTrack(1f, false, 20f, 20f, 0.27f) { false })

        // wideWater keeps runs >= 50 m and drops narrow channels.
        val narrow = listOf(Bed.Point(0.0, 0.0), Bed.Point(10.0, 0.0), Bed.Point(20.0, 0.0))
        val wide = (0..6).map { Bed.Point(200.0 + it * 10.0, 0.0) }
        assertEquals(wide, Bridge.wideWater(narrow + wide))

        // handsOver fires at the shared endpoint of two pieces of different levels in the same deck.
        val rb = Bridge.RoadBridges(
            pieces = mutableListOf(
                Bridge.Piece(Bed.RoadKind.MOTORWAY, listOf(Bed.Point(0.0, 0.0), Bed.Point(100.0, 0.0)), deck = 0, level = 4),
                Bridge.Piece(Bed.RoadKind.MOTORWAY, listOf(Bed.Point(100.0, 0.0), Bed.Point(200.0, 0.0)), deck = 0, level = 2),
            ),
        )
        val c4 = Bridge.DeckCandidate(deck = 0, distance = 0.0, piece = 0)
        val c2 = Bridge.DeckCandidate(deck = 0, distance = 0.0, piece = 1)
        assertTrue(Bridge.handsOver(listOf(c4), listOf(c4, c2), rb, Bed.Point(100.0, 0.0)))
        assertFalse(Bridge.handsOver(listOf(c4), listOf(c4, c2), rb, Bed.Point(50.0, 0.0)))

        // merged ramp grade clamps to at least base grade and responds to close merge distance.
        assertEquals(0.06f, Bridge.merged(0.06f, 6f, 0f, null), 0f)
        assertTrue(Bridge.merged(0.06f, 6f, 0f, 40.0) > 0.06f)
        assertEquals(0.06f, Bridge.merged(0.06f, 6f, 0f, 200.0), 0f)
        assertTrue(abs(Bridge.rise(1) - 9f) < 1e-6f)
        assertTrue(abs(Bridge.rise(2) - 15f) < 1e-6f)
        assertNull(Bridge.bridgesNear(Bridge.RoadBridges(), Bed.ChunkKey(0, 0), decks = true, ends = true, joins = true).segments[Bed.ChunkKey(0, 0)])
    }

    // endregion
}
