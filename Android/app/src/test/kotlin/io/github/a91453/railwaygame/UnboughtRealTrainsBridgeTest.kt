package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.RealTrainID
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.DailySchedule
import io.github.a91453.railwaygame.RealTrainMotionEngine.LineTimetable
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationLine
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationStation
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationSystem
import io.github.a91453.railwaygame.RealTrainMotionEngine.RGB
import io.github.a91453.railwaygame.RealTrainMotionEngine.RailwayOperations
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealLineShape
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealServiceDay
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainClock
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainRun
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainTraffic
import io.github.a91453.railwaygame.RealTrainMotionEngine.SystemTimetable
import io.github.a91453.railwaygame.RealTrainMotionEngine.TimetableTrip
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.PI
import kotlin.math.abs

/**
 * Decision 2488 (`[G-03]`): cross-platform regression tests for
 * [UnboughtRealTrainsBridge] and [IdleFollowTargetSelector] covering
 * acquired-line deduplication (including THSR site-system alias and Alishan
 * compound expansion), Y-south / Z-south coordinate fidelity, Filament-native
 * 1–16 car 3D consist projection, degenerate/NaN guards, and sticky idle-follow
 * target transitions.
 */
class UnboughtRealTrainsBridgeTest {

    // region Fixtures

    private fun taipeiFrame(): WorldFrame {
        val anchor = requireNotNull(GeoAnchor.create(250_478_000L, 1_215_170_000L))
        val bounds = CatalogWorldBounds(width = 2_000_000L, height = 2_000_000L)
        return WorldFrame.of(anchor, bounds)
    }

    private fun taipeiBounds(): CatalogWorldBounds = CatalogWorldBounds(width = 2_000_000L, height = 2_000_000L)

    private val weekday = RealServiceDay(weekday = 1, isHoliday = false)
    private val dayBefore = RealServiceDay(weekday = 0, isHoliday = false)

    /** Builds a north-south or east-west synthetic straight line with an explicit daily train run. */
    private fun makeStraightLine(
        system: String,
        lineId: String,
        lineName: String,
        colorHex: String,
        startCoord: Coordinate,
        endCoord: Coordinate,
        trainNumber: String = "101",
        departSec: Int = 28_800,
        arriveSec: Int = 29_400,
        dwellEndSec: Int = 29_460,
        intermediateDwell: Boolean = false,
        steps: Int = 10,
    ): Pair<OperationLine, DailySchedule.Train> {
        val shape = List(steps + 1) { i ->
            val t = i.toDouble() / steps.toDouble()
            Coordinate(
                latitude = startCoord.latitude + (endCoord.latitude - startCoord.latitude) * t,
                longitude = startCoord.longitude + (endCoord.longitude - startCoord.longitude) * t,
            )
        }
        val builtShape = requireNotNull(RealLineShape.of(shape))
        val midCoord = shape[steps / 2]
        val stations = if (intermediateDwell) {
            listOf(
                OperationStation("Start", startCoord.latitude, startCoord.longitude, distanceKm = 0.0),
                OperationStation("Mid", midCoord.latitude, midCoord.longitude, distanceKm = builtShape.cumulativeKm[steps / 2]),
                OperationStation("End", endCoord.latitude, endCoord.longitude, distanceKm = builtShape.lengthKm),
            )
        } else {
            listOf(
                OperationStation("Start", startCoord.latitude, startCoord.longitude, distanceKm = 0.0),
                OperationStation("End", endCoord.latitude, endCoord.longitude, distanceKm = builtShape.lengthKm),
            )
        }
        val opLine = OperationLine(
            id = lineId,
            name = lineName,
            color = colorHex,
            stations = stations,
            shape = shape,
        )
        val stops = if (intermediateDwell) {
            val midArr = (departSec + arriveSec) / 2 - 30
            val midDep = (departSec + arriveSec) / 2 + 30
            listOf(
                DailySchedule.Stop("Start", startCoord, departSec - 30, departSec, stops = true),
                DailySchedule.Stop("Mid", midCoord, midArr, midDep, stops = true),
                DailySchedule.Stop("End", endCoord, arriveSec, dwellEndSec, stops = true),
            )
        } else {
            listOf(
                DailySchedule.Stop("Start", startCoord, departSec - 30, departSec, stops = true),
                DailySchedule.Stop("End", endCoord, arriveSec, dwellEndSec, stops = true),
            )
        }
        return opLine to DailySchedule.Train(number = trainNumber, stops = stops)
    }

    /** Constructs a multi-system operations dataset with TRTC BL, TRTC R, THSR, and Alishan lines. */
    private fun makeMultiSystemOperations(): RailwayOperations {
        val (blLine, _) = makeStraightLine(
            system = "trtc",
            lineId = "BL",
            lineName = "板南線（頂埔–南港展覽館）",
            colorHex = "#0070BD",
            startCoord = Coordinate(25.0478, 121.5000),
            endCoord = Coordinate(25.0478, 121.5350),
        )
        val (rLine, _) = makeStraightLine(
            system = "trtc",
            lineId = "R",
            lineName = "淡水信義線",
            colorHex = "#E3002C",
            startCoord = Coordinate(25.0600, 121.5170),
            endCoord = Coordinate(25.0350, 121.5170),
        )
        val (thsrLine, thsrTrain) = makeStraightLine(
            system = "thsr",
            lineId = "THSR",
            lineName = "台灣高鐵",
            colorHex = "#DB5009",
            startCoord = Coordinate(25.0550, 121.5100),
            endCoord = Coordinate(25.0400, 121.5250),
            trainNumber = "601",
        )
        val trtcTimetable = SystemTimetable(
            system = "trtc",
            lines = mapOf(
                "BL" to LineTimetable(
                    days = List(7) { "wd" },
                    sets = mapOf(
                        "wd" to listOf(
                            TimetableTrip(
                                calls = listOf(
                                    TimetableTrip.Call(stationIndex = 0, second = 28_800),
                                    TimetableTrip.Call(stationIndex = 1, second = 29_400),
                                ),
                            ),
                        ),
                    ),
                ),
                "R" to LineTimetable(
                    days = List(7) { "wd" },
                    sets = mapOf(
                        "wd" to listOf(
                            TimetableTrip(
                                calls = listOf(
                                    TimetableTrip.Call(stationIndex = 0, second = 28_800),
                                    TimetableTrip.Call(stationIndex = 1, second = 29_400),
                                ),
                            ),
                        ),
                    ),
                ),
            ),
        )
        return RailwayOperations(
            systems = mapOf(
                "trtc" to OperationSystem("trtc", "台北捷運", listOf(blLine, rLine)),
                "thsr" to OperationSystem("thsr", "台灣高鐵", listOf(thsrLine)),
            ),
            timetables = mapOf("trtc" to trtcTimetable),
            schedules = mapOf("thsr" to DailySchedule("thsr", listOf(thsrTrain))),
        )
    }

    private fun makeDirectTrafficLine(
        system: String,
        lineId: String,
        lineName: String,
        color: RGB,
        shapePoints: List<Coordinate>,
        stops: List<RealTrainRun.Stop>,
        isLoop: Boolean = false,
        trainKey: String = "0",
    ): RealTrainTraffic.Line {
        val shape = requireNotNull(RealLineShape.of(shapePoints))
        val opStations = listOf(
            OperationStation("A", shapePoints.first().latitude, shapePoints.first().longitude, 0.0),
            OperationStation("B", shapePoints.last().latitude, shapePoints.last().longitude, shape.lengthKm),
        )
        val opLine = OperationLine(
            id = lineId,
            name = lineName,
            stations = opStations,
            isLoop = isLoop,
            shape = shapePoints,
        )
        val run = requireNotNull(RealTrainRun.of(stops, performance = RealTrainMotionEngine.RealTrainPerformance.of(system)))
        return RealTrainTraffic.Line(
            system = system,
            line = opLine,
            color = color,
            shape = shape,
            stationKm = listOf(0.0, shape.lengthKm),
            ringKm = if (isLoop) shape.lengthKm else null,
            schedule = RealTrainTraffic.Schedule.Daily(RealTrainTraffic.Runs.keyed(listOf(trainKey to run))),
        )
    }

    private fun determinant3x3(m: FloatArray): Float {
        val a00 = m[0]
        val a10 = m[1]
        val a20 = m[2]
        val a01 = m[4]
        val a11 = m[5]
        val a21 = m[6]
        val a02 = m[8]
        val a12 = m[9]
        val a22 = m[10]
        return a00 * (a11 * a22 - a12 * a21) -
            a01 * (a10 * a22 - a12 * a20) +
            a02 * (a10 * a21 - a11 * a20)
    }

    // endregion

    // region 1. Acquired-line deduplication & aliasing

    @Test
    fun acquiredFilter_handlesEmptyPartialAndFullAcquisitions() {
        val ops = makeMultiSystemOperations()
        val frame = taipeiFrame()
        val bounds = taipeiBounds()

        // Empty acquisitions: all 3 lines present
        val allTraffic = UnboughtRealTrainsBridge.buildUnboughtTraffic(ops, frame, bounds, emptySet())
        assertEquals(3, allTraffic.lines.size)
        val snapAll = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = allTraffic,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            acquiredRealLineIds = emptySet(),
        )
        assertEquals(3, snapAll.activeLineCount)
        assertEquals(3, snapAll.markers2D.size)
        assertEquals(3, snapAll.consists3D.size)

        // Partial acquisition: acquire trtc:BL -> only trtc:R and thsr:THSR remain
        val snapPartial = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = allTraffic,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            acquiredRealLineIds = setOf("trtc:BL"),
        )
        assertEquals(2, snapPartial.activeLineCount)
        assertEquals(setOf("trtc:R", "thsr:THSR"), snapPartial.markers2D.map { it.lineKey }.toSet())
        assertEquals(setOf("trtc:R", "thsr:THSR"), snapPartial.consists3D.map { it.lineKey }.toSet())
        assertTrue(snapPartial.markers2D.none { it.lineKey == "trtc:BL" })
        assertTrue(snapPartial.consists3D.none { it.lineKey == "trtc:BL" })

        // Instant traffic filter matches
        val filteredTraffic = UnboughtRealTrainsBridge.filterUnboughtTraffic(allTraffic, setOf("trtc:BL"))
        assertEquals(setOf("trtc:R", "thsr:THSR"), filteredTraffic.lines.map { "${it.system}:${it.line.id}" }.toSet())

        // All acquired: zero markers, zero consists
        val snapNone = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = allTraffic,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            acquiredRealLineIds = setOf("trtc:BL", "trtc:R", "thsr:THSR"),
        )
        assertEquals(0, snapNone.activeLineCount)
        assertTrue(snapNone.markers2D.isEmpty())
        assertTrue(snapNone.consists3D.isEmpty())
    }

    @Test
    fun acquiredFilter_expandsSiteSystemAliasesAndAlishanCompoundLines() {
        val ops = makeMultiSystemOperations()
        val frame = taipeiFrame()
        val bounds = taipeiBounds()

        // GameCore acquisitions record Taiwan High Speed Rail as "thsr_sched:THSR",
        // while RealRailwayOperations keys it as "thsr:THSR". Acquiring "thsr_sched:THSR"
        // and "mrt:BL" must suppress BOTH "thsr:THSR" and "trtc:BL" so no double train appears.
        val traffic = UnboughtRealTrainsBridge.buildUnboughtTraffic(
            operations = ops,
            frame = frame,
            bounds = bounds,
            acquiredRealLineIds = setOf("  thsr_sched:THSR  ", "mrt:BL", "", "   "),
        )
        assertEquals(listOf("trtc:R"), traffic.lines.map { "${it.system}:${it.line.id}" })

        // Per-frame suppression also handles site-system keys directly on unfiltered traffic
        val fullTraffic = UnboughtRealTrainsBridge.buildUnboughtTraffic(ops, frame, bounds, emptySet())
        val snap = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = fullTraffic,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            acquiredRealLineIds = setOf("thsr_sched:THSR"),
            quietLineIds = setOf("trtc:BL"),
            quadPreviewLineIds = setOf("trtc:R"),
        )
        assertEquals(0, snap.activeLineCount)
        assertTrue(snap.markers2D.isEmpty())
        assertTrue(snap.consists3D.isEmpty())

        // Alishan compound line expansion: both "afr:AFR_ALISHAN" and "afr_sched:AFR_ALISHAN"
        // suppress AFR_MAIN and AFR_SHENMU, leaving AFR_ZHAOPING untouched.
        for (alishanKey in listOf("afr:AFR_ALISHAN", "afr_sched:AFR_ALISHAN")) {
            val expanded = UnboughtRealTrainsBridge.expandAcquiredLineKeys(setOf(alishanKey))
            assertTrue("expected afr:AFR_MAIN in $expanded", "afr:AFR_MAIN" in expanded)
            assertTrue("expected afr:AFR_SHENMU in $expanded", "afr:AFR_SHENMU" in expanded)
            assertTrue("expected afr_sched:AFR_MAIN in $expanded", "afr_sched:AFR_MAIN" in expanded)
            assertTrue(UnboughtRealTrainsBridge.isLineSuppressed("afr", "AFR_MAIN", expanded))
            assertTrue(UnboughtRealTrainsBridge.isLineSuppressed("afr", "AFR_SHENMU", expanded))
            assertFalse(UnboughtRealTrainsBridge.isLineSuppressed("afr", "AFR_ZHAOPING", expanded))
        }
    }

    // endregion

    // region 2. Coordinate signs (Y-south / Z-south), heading, yaw, bearing & Filament matrix parity

    @Test
    fun ySouthAndZSoutSigns_matchAcrossAllFourCardinalDirections() {
        val frame = taipeiFrame()
        val anchorLat = 25.0478
        val anchorLon = 121.5170
        val spanDeg = 0.015

        data class CardinalCase(
            val name: String,
            val start: Coordinate,
            val end: Coordinate,
            val expectHx: Double,
            val expectHy: Double,
            val expectYaw: Double,
            val expectBearing: Double,
            val expectRightX: Float,
            val expectRightZ: Float,
        )

        val cases = listOf(
            CardinalCase(
                name = "Southbound (+Y/+Z)",
                start = Coordinate(anchorLat + spanDeg, anchorLon),
                end = Coordinate(anchorLat - spanDeg, anchorLon),
                expectHx = 0.0,
                expectHy = 1.0,
                expectYaw = PI / 2.0,
                expectBearing = 180.0,
                expectRightX = -1f,
                expectRightZ = 0f,
            ),
            CardinalCase(
                name = "Northbound (-Y/-Z)",
                start = Coordinate(anchorLat - spanDeg, anchorLon),
                end = Coordinate(anchorLat + spanDeg, anchorLon),
                expectHx = 0.0,
                expectHy = -1.0,
                expectYaw = -PI / 2.0,
                expectBearing = 0.0,
                expectRightX = 1f,
                expectRightZ = 0f,
            ),
            CardinalCase(
                name = "Eastbound (+X)",
                start = Coordinate(anchorLat, anchorLon - spanDeg),
                end = Coordinate(anchorLat, anchorLon + spanDeg),
                expectHx = 1.0,
                expectHy = 0.0,
                expectYaw = 0.0,
                expectBearing = 90.0,
                expectRightX = 0f,
                expectRightZ = 1f,
            ),
            CardinalCase(
                name = "Westbound (-X)",
                start = Coordinate(anchorLat, anchorLon + spanDeg),
                end = Coordinate(anchorLat, anchorLon - spanDeg),
                expectHx = -1.0,
                expectHy = 0.0,
                expectYaw = PI,
                expectBearing = 270.0,
                expectRightX = 0f,
                expectRightZ = -1f,
            ),
        )

        for (c in cases) {
            val shape = requireNotNull(RealLineShape.of(listOf(c.start, c.end)))
            val line = makeDirectTrafficLine(
                system = "trtc",
                lineId = "BL",
                lineName = "板南線",
                color = RGB(0, 0x70, 0xBD),
                shapePoints = listOf(c.start, c.end),
                stops = listOf(
                    RealTrainRun.Stop(0.0, 28_800, 28_800),
                    RealTrainRun.Stop(shape.lengthKm, 29_400, 29_400),
                ),
            )
            val traffic = RealTrainTraffic(listOf(line))
            val snap = UnboughtRealTrainsBridge.generateFrameSnapshot(
                traffic = traffic,
                atSecond = 29_100.0,
                day = weekday,
                dayBefore = dayBefore,
                frame = frame,
            )
            assertEquals(c.name, 1, snap.markers2D.size)
            assertEquals(c.name, 1, snap.consists3D.size)

            val m = snap.markers2D[0]
            assertEquals("${c.name} hx", c.expectHx, m.headingX, 1e-4)
            assertEquals("${c.name} hy", c.expectHy, m.headingY, 1e-4)
            assertEquals("${c.name} bearing", c.expectBearing, m.bearingDegrees, 0.05)
            // Westbound atan2 can be +PI or -PI; verify cos/sin match
            assertEquals("${c.name} cos(yaw)", StrictMath.cos(c.expectYaw), StrictMath.cos(m.yawRadians), 1e-4)
            assertEquals("${c.name} sin(yaw)", StrictMath.sin(c.expectYaw), StrictMath.sin(m.yawRadians), 1e-4)
            assertEquals(
                "${c.name} bearingFromYaw",
                c.expectBearing,
                UnboughtRealTrainsBridge.bearingDegreesFromYaw(m.yawRadians),
                0.05,
            )

            // 3D Filament verification
            val consist = snap.consists3D[0]
            assertEquals("${c.name} 3D bearing", c.expectBearing, consist.bearingDegrees, 0.05)
            assertEquals("${c.name} cars", 6, consist.cars.size)

            val lead = consist.cars[0]
            val second = consist.cars[1]
            // Second car must trail behind lead car opposite to forward direction
            val deltaX = lead.centerX - second.centerX
            val deltaZ = lead.centerZ - second.centerZ
            val dotForward = deltaX * consist.forwardX + deltaZ * consist.forwardZ
            assertTrue("${c.name} lead must be ahead of second car: dot=$dotForward", dotForward > 10f)

            // Check Filament matrix orientation & right-handed det == +1
            val mat = lead.filamentMatrix
            assertEquals("${c.name} col0.x", c.expectHx.toFloat(), mat[0], 1e-3f)
            assertEquals("${c.name} col0.y", 0f, mat[1], 1e-3f)
            assertEquals("${c.name} col0.z", c.expectHy.toFloat(), mat[2], 1e-3f)
            assertEquals("${c.name} col1 (up)", 1f, mat[5], 1e-3f)
            assertEquals("${c.name} col2.x (right)", c.expectRightX, mat[8], 1e-3f)
            assertEquals("${c.name} col2.z (right)", c.expectRightZ, mat[10], 1e-3f)
            assertEquals("${c.name} det=+1", 1f, determinant3x3(mat), 1e-4f)

            // Exact parity with CarPose3DV1 + writeCarPoseTransform
            val poseV1 = lead.toCarPose3DV1(syntheticTrainId = 42)
            val fromWrite = FloatArray(16)
            writeCarPoseTransform(poseV1, flipped = lead.isFlipped, out = fromWrite)
            for (i in 0 until 16) {
                assertEquals("${c.name} matrix[$i]", fromWrite[i], mat[i], 1e-4f)
            }
        }
    }

    @Test
    fun slopedCarMatrixAndMetalConversion_matchWriteCarPoseTransformAndPreserveHandedness() {
        // Climbing ramp heading SE (+X, +Y, +Z)
        val back = Point(10f, 5f, 20f)
        val front = Point(24f, 6.2f, 34f)
        val carMatrixUnflipped = requireNotNull(
            UnboughtRealTrainsBridge.buildFilamentCarMatrix(
                frontX = front.x, frontY = front.y, frontZ = front.z,
                backX = back.x, backY = back.y, backZ = back.z,
                flipped = false,
            ),
        )
        val carMatrixFlipped = requireNotNull(
            UnboughtRealTrainsBridge.buildFilamentCarMatrix(
                frontX = front.x, frontY = front.y, frontZ = front.z,
                backX = back.x, backY = back.y, backZ = back.z,
                flipped = true,
            ),
        )
        assertEquals(1f, determinant3x3(carMatrixUnflipped), 1e-4f)
        assertEquals(1f, determinant3x3(carMatrixFlipped), 1e-4f)

        val pose = CarPose3DV1(
            trainId = 1,
            carIndex = 0,
            carRoleRaw = CarRole.CAB_FRONT.rawValue,
            tunnelVisibilityRaw = TunnelVisibility.VISIBLE.rawValue,
            modelClass = 0,
            flags = 0,
            frontX = front.x, frontY = front.y, frontZ = front.z,
            backX = back.x, backY = back.y, backZ = back.z,
        )
        val expectedUnflipped = FloatArray(16)
        writeCarPoseTransform(pose, flipped = false, out = expectedUnflipped)
        val expectedFlipped = FloatArray(16)
        writeCarPoseTransform(pose, flipped = true, out = expectedFlipped)
        for (i in 0 until 16) {
            assertEquals("unflipped[$i]", expectedUnflipped[i], carMatrixUnflipped[i], 1e-4f)
            assertEquals("flipped[$i]", expectedFlipped[i], carMatrixFlipped[i], 1e-4f)
        }

        // Verify Metal CarInstance.of -> Filament swizzle conversion (det > 0, col1 = up, col2 = right)
        val metalBounds = Map3DRealTrainsEngine.ModelBounds(-10f, 10f)
        val metalInst = Map3DRealTrainsEngine.CarInstance.of(
            bounds = metalBounds,
            index = 0,
            back = Point(0f, 1f, 0f),
            front = Point(0f, 1f, 20f), // heading South (+Z)
            stripe = 0xFF0070BDu,
        )
        // Metal puts left=(+1,0,0) in col1 and up=(0,1,0) in col2!
        assertEquals(1f, metalInst.transform[4], 1e-4f)
        assertEquals(1f, metalInst.transform[9], 1e-4f)
        val converted = requireNotNull(UnboughtRealTrainsBridge.convertMetalInstanceMatrixToFilament(metalInst.transform))
        // Filament puts up=(0,1,0) in col1 and right=-left=(-1,0,0) in col2!
        assertEquals(0f, converted[4], 1e-4f)
        assertEquals(1f, converted[5], 1e-4f)
        assertEquals(0f, converted[6], 1e-4f)
        assertEquals(-1f, converted[8], 1e-4f)
        assertEquals(0f, converted[9], 1e-4f)
        assertEquals(0f, converted[10], 1e-4f)
        assertTrue("Converted matrix must stay right-handed", determinant3x3(converted) > 0.5f)
    }

    @Test
    fun stationDwellDetection_distinguishesDwellingFromCruising() {
        val frame = taipeiFrame()
        val (opLine, train) = makeStraightLine(
            system = "thsr",
            lineId = "THSR",
            lineName = "台灣高鐵",
            colorHex = "#DB5009",
            startCoord = Coordinate(25.0550, 121.5100),
            endCoord = Coordinate(25.0350, 121.5300),
            departSec = 28_800,
            arriveSec = 29_400,
            dwellEndSec = 29_460,
            intermediateDwell = true,
        )
        val ops = RailwayOperations(
            systems = mapOf("thsr" to OperationSystem("thsr", "台灣高鐵", listOf(opLine))),
            schedules = mapOf("thsr" to DailySchedule("thsr", listOf(train))),
        )
        val traffic = UnboughtRealTrainsBridge.buildUnboughtTraffic(ops, frame, taipeiBounds())

        // Dwelling at Start (28_780 in [28_770, 28_800])
        val atStart = UnboughtRealTrainsBridge.generateFrameSnapshot(traffic, 28_780.0, weekday, dayBefore, frame)
        assertEquals(1, atStart.markers2D.size)
        assertTrue(atStart.markers2D[0].isDwelling)
        assertTrue(atStart.consists3D[0].isDwelling)
        assertEquals(0f, atStart.consists3D[0].speedMps, 1e-6f)

        // Cruising between Start and Mid (28_950)
        val cruising = UnboughtRealTrainsBridge.generateFrameSnapshot(traffic, 28_950.0, weekday, dayBefore, frame)
        assertEquals(1, cruising.markers2D.size)
        assertFalse(cruising.markers2D[0].isDwelling)
        assertFalse(cruising.consists3D[0].isDwelling)
        assertTrue("Expected positive cruise speed", cruising.consists3D[0].speedMps > 0f)

        // Dwelling at Mid station (29_100 in [29_070, 29_130])
        val atMid = UnboughtRealTrainsBridge.generateFrameSnapshot(traffic, 29_100.0, weekday, dayBefore, frame)
        assertTrue(atMid.markers2D[0].isDwelling)
        assertTrue(atMid.consists3D[0].isDwelling)

        // Dwelling at End terminus (29_430 in [29_400, 29_460])
        val atEnd = UnboughtRealTrainsBridge.generateFrameSnapshot(traffic, 29_430.0, weekday, dayBefore, frame)
        assertTrue(atEnd.markers2D[0].isDwelling)
    }

    // endregion

    // region 3. 1–16 car consist consistency, track-backed tunnels & follow pose integration

    @Test
    fun consistSizing_supportsOneCarThroughSixteenCarsAndClampsBounds() {
        val frame = taipeiFrame()
        // 5 km straight line so even a 16-car Shinkansen (320 m) fits comfortably
        val shapePoints = listOf(Coordinate(25.0600, 121.4900), Coordinate(25.0600, 121.5450))
        val shape = requireNotNull(RealLineShape.of(shapePoints))
        val stops = listOf(
            RealTrainRun.Stop(0.0, 28_800, 28_800),
            RealTrainRun.Stop(shape.lengthKm, 29_400, 29_400),
        )

        data class FormationCase(
            val system: String,
            val lineId: String,
            val expectedCars: Int,
            val expectedVariant: TrainModelVariant,
        )

        val cases = listOf(
            FormationCase("kumamotocity", "A", 1, TrainModelVariant.COMMUTER),
            FormationCase("krtc", "C", 2, TrainModelVariant.COMMUTER),
            FormationCase("trtc", "R_XBT", 3, TrainModelVariant.COMMUTER),
            FormationCase("trtc", "BR", 4, TrainModelVariant.COMMUTER),
            FormationCase("trtc", "BL", 6, TrainModelVariant.COMMUTER),
            FormationCase("hkmtr", "TWL", 8, TrainModelVariant.COMMUTER),
            FormationCase("hkmtr", "EAL", 9, TrainModelVariant.COMMUTER),
            FormationCase("thsr", "THSR", 12, TrainModelVariant.INTERCITY),
            FormationCase("tokaidoshinkansen", "TK", 16, TrainModelVariant.INTERCITY),
        )

        for (c in cases) {
            val line = makeDirectTrafficLine(
                system = c.system,
                lineId = c.lineId,
                lineName = c.lineId,
                color = RGB(0x20, 0x60, 0xC0),
                shapePoints = shapePoints,
                stops = stops,
                trainKey = "2", // even number to avoid alternate car-count overrides
            )
            val traffic = RealTrainTraffic(listOf(line))
            val consistsNoTail = UnboughtRealTrainsBridge.project3DConsistsFromTraffic(
                traffic = traffic,
                atSecond = 29_100.0,
                day = weekday,
                dayBefore = dayBefore,
                frame = frame,
                originX = frame.middleX,
                originY = frame.middleY,
                hasOwnTailForSet = { false },
            )
            assertEquals("${c.system}:${c.lineId}", 1, consistsNoTail.size)
            val consist = consistsNoTail[0]
            assertEquals("${c.system}:${c.lineId} desired", c.expectedCars, consist.desiredCarCount)
            assertEquals("${c.system}:${c.lineId} cars", c.expectedCars, consist.cars.size)
            assertEquals("${c.system}:${c.lineId} variant", c.expectedVariant, consist.fallbackVariant)

            if (c.expectedCars == 1) {
                assertEquals(CarRole.SINGLE, consist.cars[0].carRole)
                assertFalse("1-car train must never flip", consist.cars[0].isFlipped)
            } else {
                assertEquals(CarRole.CAB_FRONT, consist.cars.first().carRole)
                assertEquals(CarRole.CAB_REAR, consist.cars.last().carRole)
                assertFalse(consist.cars.first().isFlipped)
                assertTrue("Multi-car without own tail flips rear cab", consist.cars.last().isFlipped)
                for (i in 1 until consist.cars.size - 1) {
                    assertEquals(CarRole.MIDDLE, consist.cars[i].carRole)
                    assertFalse(consist.cars[i].isFlipped)
                }
            }

            // Own-tail set keeps rear car unflipped
            val consistsOwnTail = UnboughtRealTrainsBridge.project3DConsistsFromTraffic(
                traffic = traffic,
                atSecond = 29_100.0,
                day = weekday,
                dayBefore = dayBefore,
                frame = frame,
                originX = frame.middleX,
                originY = frame.middleY,
                hasOwnTailForSet = { true },
            )
            assertFalse("Own-tail set must not flip rear car", consistsOwnTail[0].cars.last().isFlipped)

            // Follow pose plugs cleanly into Map3DFollowEngine
            val followPose = requireNotNull(consist.toFollowPose())
            val follow = Map3DFollowEngine.Follow.realTrain(consist.realTrainId, Map3DFollowEngine.View.SIDE)
            val cam = follow.camera(followPose, Map3DFollowEngine.Camera.of(), elapsed = 0.016, turnsAtOnce = true)
            assertTrue(cam.target.x.isFinite() && cam.target.y.isFinite() && cam.target.z.isFinite())
            assertTrue(cam.distance.isFinite() && cam.heading.isFinite())
        }

        // DynamicConsistSizing clamping on extreme Formation values
        val clampedHigh = UnboughtRealTrainsBridge.resolveFormation(
            Map3DRealTrainsEngine.Formation("custom", cars = 24),
            system = "custom",
            placeKey = "1",
        )
        assertEquals(MAX_LIVE_CONSIST_CARS, clampedHigh.cars)
        val clampedZero = UnboughtRealTrainsBridge.resolveFormation(
            Map3DRealTrainsEngine.Formation("custom", cars = 0),
            system = "custom",
            placeKey = "1",
        )
        assertEquals(DEFAULT_LIVE_CONSIST_CARS, clampedZero.cars)
    }

    @Test
    fun trackBackedRealTrains_emitsTunnelImmersionAndHonoursLateAcquisition() {
        val frame = taipeiFrame()
        val shapePoints = List(21) { i -> Coordinate(25.0478, 121.5000 + i * 0.002) }
        val shape = requireNotNull(RealLineShape.of(shapePoints))
        val line = makeDirectTrafficLine(
            system = "trtc",
            lineId = "BL",
            lineName = "板南線",
            color = RGB(0, 0x70, 0xBD),
            shapePoints = shapePoints,
            stops = listOf(
                RealTrainRun.Stop(0.0, 28_800, 28_800),
                RealTrainRun.Stop(shape.lengthKm, 29_400, 29_400),
            ),
        )
        val traffic = RealTrainTraffic(listOf(line))
        // Build a synthetic elevated + tunnel track along the line (first half surface, second half tunnel)
        val samples = 101
        val kmList = List(samples) { i -> shape.lengthKm * i.toDouble() / (samples - 1).toDouble() }
        val pts = kmList.map { km ->
            val c = shape.coordinate(km)
            val wp = frame.worldPosition(c.latitude, c.longitude)
            Point(
                ((wp.x - frame.middleX) / Map3DRealTrainsEngine.METRE).toFloat(),
                10f + Map3DRealTrainsEngine.RAIL_LIFT,
                ((wp.y - frame.middleY) / Map3DRealTrainsEngine.METRE).toFloat(),
            )
        }
        val midKm = shape.lengthKm * 0.5
        val tunnels = kmList.map { it >= midKm }
        val shown = List(samples) { true }
        val track = Map3DRealTrainsEngine.Track.singleTrack(kmList, pts, shown, tunnels)
        val realTrains = Map3DRealTrainsEngine.RealTrains(
            traffic = traffic,
            tracks = listOf(listOf(track)),
            legs = listOf(emptyMap()),
        )

        // At midpoint, consist straddles the tunnel portal -> cars transition from VISIBLE/PARTIAL to HIDDEN
        val consists = UnboughtRealTrainsBridge.project3DConsistsFromRealTrains(
            realTrains = realTrains,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
        )
        assertEquals(1, consists.size)
        val cars = consists[0].cars
        assertEquals(6, cars.size)
        assertTrue("Leading car should have high tunnel immersion", cars.first().tunnelImmersion > cars.last().tunnelImmersion)
        assertTrue("All car elevations should include viaduct + RAIL_LIFT", cars.all { abs(it.centerY - 10.85f) < 0.05f })

        // Acquiring trtc:BL immediately suppresses it even on the prebuilt RealTrains instance
        val suppressed = UnboughtRealTrainsBridge.project3DConsistsFromRealTrains(
            realTrains = realTrains,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
            acquiredRealLineIds = setOf("trtc:BL"),
        )
        assertTrue(suppressed.isEmpty())
    }

    @Test
    fun realTrainClockOverload_glidesAndHonoursVisibilityAndDrawCap() {
        val frame = taipeiFrame()
        val ops = makeMultiSystemOperations()
        val traffic = UnboughtRealTrainsBridge.buildUnboughtTraffic(ops, frame, taipeiBounds())

        val prevClock = RealTrainClock.create(
            nowSeconds = 29_090L,
            isHolidayOnDay = { false },
            previous = null,
            time = 100.0,
        )
        val clock = RealTrainClock.create(
            nowSeconds = 29_100L,
            isHolidayOnDay = { false },
            previous = prevClock,
            time = 101.0,
        )
        val snapMid = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = traffic,
            clock = clock,
            atWallTimeSeconds = 101.5,
            glides = true,
            frame = frame,
        )
        assertEquals(29_095.0, snapMid.secondOfDay, 1e-6)
        assertEquals(3, snapMid.markers2D.size)
        assertTrue(snapMid.consists3D.all { it.speedMps > 0f })

        // Paused / reduce-motion (glides = false): snaps to tick second, speed = 0
        val snapStill = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = traffic,
            clock = clock,
            atWallTimeSeconds = 101.5,
            glides = false,
            frame = frame,
        )
        assertEquals(29_100.0, snapStill.secondOfDay, 1e-6)
        assertTrue(snapStill.consists3D.all { it.speedMps == 0f })

        // Zoomed out past SHOWN_FROM_REFERENCE_SIZE hides 2D markers
        val snapZoomedOut = UnboughtRealTrainsBridge.project2DMarkers(
            traffic = traffic,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            referenceSize = 0.2,
        )
        assertTrue(snapZoomedOut.isEmpty())

        // maxDrawn caps both 2D and 3D cleanly
        val snapCapped = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = traffic,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            maxDrawn = 2,
        )
        assertEquals(2, snapCapped.markers2D.size)
        assertEquals(2, snapCapped.consists3D.size)
    }

    // endregion

    // region 4. Degenerate / zero-length polylines & NaN / Infinity safety

    @Test
    fun degenerateZeroLengthAndNanPolylines_neverProduceNaNOrCrash() {
        val frame = taipeiFrame()
        val samePoint = Coordinate(25.0478, 121.5170)

        // Zero-length polyline (2 coincident vertices)
        val zeroLine = makeDirectTrafficLine(
            system = "trtc",
            lineId = "ZERO",
            lineName = "Zero",
            color = RGB(100, 100, 100),
            shapePoints = listOf(samePoint, samePoint),
            stops = listOf(RealTrainRun.Stop(0.0, 28_800, 28_800), RealTrainRun.Stop(0.0, 29_400, 29_400)),
        )

        // NaN coordinate polyline (tests immunity to RealTrainMotionEngine.trains()'s inverted NaN < min bug!)
        val nanLine = makeDirectTrafficLine(
            system = "trtc",
            lineId = "NAN",
            lineName = "NaN",
            color = RGB(100, 100, 100),
            shapePoints = listOf(Coordinate(Double.NaN, 121.5), Coordinate(25.05, 121.5)),
            stops = listOf(RealTrainRun.Stop(0.0, 28_800, 28_800), RealTrainRun.Stop(1.0, 29_400, 29_400)),
        )

        // Polar singularity polyline (latitude = 90.0 produces Infinite mercatorY)
        val poleLine = makeDirectTrafficLine(
            system = "trtc",
            lineId = "POLE",
            lineName = "Pole",
            color = RGB(100, 100, 100),
            shapePoints = listOf(Coordinate(90.0, 121.5), Coordinate(89.9, 121.5)),
            stops = listOf(RealTrainRun.Stop(0.0, 28_800, 28_800), RealTrainRun.Stop(5.0, 29_400, 29_400)),
        )

        val traffic = RealTrainTraffic(listOf(zeroLine, nanLine, poleLine))
        val snap = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = traffic,
            atSecond = 29_100.0,
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            visibleRegion2D = WorldRegion(0.0, 0.0, 2_000_000.0, 2_000_000.0),
        )
        assertTrue("Degenerate/NaN/pole lines must emit 0 2D markers", snap.markers2D.isEmpty())
        assertTrue("Degenerate/NaN/pole lines must emit 0 3D consists", snap.consists3D.isEmpty())

        // Single-point line yields null from RealLineShape.of
        assertNull(RealLineShape.of(listOf(samePoint)))

        // Valid short line (< 50 m) with repeated interior vertex produces finite southbound heading
        val shortSouthPoints = listOf(
            Coordinate(25.0480, 121.5170),
            Coordinate(25.04785, 121.5170),
            Coordinate(25.04785, 121.5170), // duplicate vertex
            Coordinate(25.0477, 121.5170),
        )
        val shortShape = requireNotNull(RealLineShape.of(shortSouthPoints))
        assertTrue(shortShape.lengthKm in 0.02..0.045)
        val shortLine = makeDirectTrafficLine(
            system = "kumamotocity",
            lineId = "A",
            lineName = "Short",
            color = RGB(255, 0, 0),
            shapePoints = shortSouthPoints,
            stops = listOf(RealTrainRun.Stop(0.0, 28_800, 28_800), RealTrainRun.Stop(shortShape.lengthKm, 29_400, 29_400)),
        )
        val shortSnap = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = RealTrainTraffic(listOf(shortLine)),
            atSecond = 28_800.0, // right at km == 0.0
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            groundHeightAt = { _, _ -> Float.NaN }, // NaN ground must safely fall back to 0f!
        )
        assertEquals(1, shortSnap.markers2D.size)
        assertEquals(180.0, shortSnap.markers2D[0].bearingDegrees, 0.5)
        assertTrue(shortSnap.markers2D[0].headingY > 0.99)
        assertEquals(1, shortSnap.consists3D.size)
        assertTrue(shortSnap.consists3D[0].cars.all { c -> c.filamentMatrix.all { it.isFinite() } })

        // Non-finite arguments return empty safely
        val validTraffic = UnboughtRealTrainsBridge.buildUnboughtTraffic(makeMultiSystemOperations(), frame, taipeiBounds())
        assertTrue(UnboughtRealTrainsBridge.project2DMarkers(validTraffic, Double.NaN, weekday, dayBefore, frame).isEmpty())
        assertTrue(UnboughtRealTrainsBridge.project2DMarkers(validTraffic, 29_100.0, weekday, dayBefore, frame, referenceSize = Double.NaN).isEmpty())
        assertTrue(
            UnboughtRealTrainsBridge.project2DMarkers(
                validTraffic,
                29_100.0,
                weekday,
                dayBefore,
                frame,
                visibleRegion = WorldRegion(Double.NaN, 0.0, 100.0, 100.0),
            ).isEmpty(),
        )
        assertTrue(
            UnboughtRealTrainsBridge.project3DConsistsFromTraffic(
                validTraffic, 29_100.0, weekday, dayBefore, frame, originX = Double.NaN, originY = 0.0,
            ).isEmpty(),
        )

        // Matrix guards reject coincident, NaN, vertical-only, and zero-column matrices
        assertNull(UnboughtRealTrainsBridge.buildFilamentCarMatrix(1f, 0f, 1f, 1f, 0f, 1f, false))
        assertNull(UnboughtRealTrainsBridge.buildFilamentCarMatrix(Float.NaN, 0f, 0f, 0f, 0f, 0f, false))
        assertNull(UnboughtRealTrainsBridge.buildFilamentCarMatrix(0f, 20f, 0f, 0f, 0f, 0f, false))
        assertNull(UnboughtRealTrainsBridge.convertMetalInstanceMatrixToFilament(FloatArray(16)))
        assertNull(UnboughtRealTrainsBridge.convertMetalInstanceMatrixToFilament(FloatArray(16) { Float.NaN }))
    }

    // endregion

    // region 5. IdleFollowTargetSelector state machine

    private fun candidate(
        system: String,
        lineId: String,
        place: String,
        x: Double,
        y: Double,
        inTunnel: Boolean = false,
    ): IdleFollowCandidate = IdleFollowCandidate(
        trainKey = UnboughtRealTrainsBridge.canonicalTrainKey(system, lineId, place),
        realTrainId = RealTrainID(system, lineId, place),
        lineKey = UnboughtRealTrainsBridge.canonicalLineKey(system, lineId),
        x = x,
        y = y,
        isInTunnel = inTunnel,
    )

    @Test
    fun idleFollowSelector_keepsStickyLockAndSwitchesSeamlesslyOnAcquisitionOrOffline() {
        val selector = IdleFollowTargetSelector()

        val cA = candidate("trtc", "BL", "wd#1", x = 100.0, y = 0.0)
        val cB = candidate("trtc", "R", "wd#2", x = 300.0, y = 0.0)
        val cC = candidate("thsr", "THSR", "601", x = 500.0, y = 0.0)

        // 1. Initial pick chooses nearest to focus (0, 0) -> cA
        val s1 = requireNotNull(selector.select(listOf(cB, cC, cA), focusX = 0.0, focusY = 0.0))
        assertEquals(cA.trainKey, s1.candidate.trainKey)
        assertEquals(IdleFollowSelectionReason.INITIAL_PICK, s1.reason)
        assertEquals(100.0, s1.distanceToFocus, 1e-6)

        // 2. Sticky lock: even if cA moves far away and cB passes right over focus (0, 0), keep cA!
        val cAFar = cA.copy(x = 900.0, y = 0.0)
        val cBNear = cB.copy(x = 5.0, y = 0.0)
        val s2 = requireNotNull(selector.select(listOf(cAFar, cBNear, cC), focusX = 0.0, focusY = 0.0))
        assertEquals(cA.trainKey, s2.candidate.trainKey)
        assertEquals(IdleFollowSelectionReason.KEPT_CURRENT, s2.reason)

        // 3. Player buys trtc:BL (even using site alias "mrt:BL") -> seamless switch to nearest remaining (cBNear)
        val s3 = requireNotNull(
            selector.select(
                candidates = listOf(cAFar, cBNear, cC),
                focusX = 0.0,
                focusY = 0.0,
                acquiredRealLineIds = setOf("mrt:BL"),
            ),
        )
        assertEquals(cB.trainKey, s3.candidate.trainKey)
        assertEquals(IdleFollowSelectionReason.SWITCHED_TARGET_ACQUIRED, s3.reason)

        // 4. cB goes offline (no longer in candidates) -> switches to cC with SWITCHED_TARGET_OFFLINE
        val s4 = requireNotNull(
            selector.select(
                candidates = listOf(cC),
                focusX = 0.0,
                focusY = 0.0,
                acquiredRealLineIds = setOf("mrt:BL"),
            ),
        )
        assertEquals(cC.trainKey, s4.candidate.trainKey)
        assertEquals(IdleFollowSelectionReason.SWITCHED_TARGET_OFFLINE, s4.reason)

        // 5. Player buys THSR via "thsr_sched:THSR" -> no unbought trains remain -> null & lock cleared
        val s5 = selector.select(
            candidates = listOf(cC),
            focusX = 0.0,
            focusY = 0.0,
            acquiredRealLineIds = setOf("mrt:BL", "thsr_sched:THSR"),
        )
        assertNull(s5)
        assertNull(selector.currentTargetKey)
        assertNull(selector.currentLineKey)

        // 6. Empty candidate list -> safely null
        assertNull(selector.select(emptyList(), focusX = 0.0, focusY = 0.0))
    }

    @Test
    fun idleFollowSelector_breaksExactDistanceTiesByLexicographicalTrainKeyDeterministically() {
        val cZ = candidate("trtc", "R", "wd#9", x = 100.0, y = 0.0)
        val cA = candidate("thsr", "THSR", "101", x = -100.0, y = 0.0)
        val cM = candidate("trtc", "BL", "wd#1", x = 0.0, y = 100.0)
        val cNan = candidate("afr", "AFR_MAIN", "1", x = Double.NaN, y = 0.0)

        val permutations = listOf(
            listOf(cZ, cM, cA, cNan),
            listOf(cA, cZ, cM, cNan),
            listOf(cM, cA, cZ, cNan),
            listOf(cZ, cA, cM),
        )
        for (order in permutations) {
            val selector = IdleFollowTargetSelector()
            val picked = requireNotNull(selector.select(order, focusX = 0.0, focusY = 0.0))
            assertEquals("thsr|THSR|101", picked.candidate.trainKey)
            assertEquals(100.0, picked.distanceToFocus, 1e-6)
        }

        // Non-finite focus still resolves deterministically by lexicographical trainKey
        val nonFiniteFocusSelector = IdleFollowTargetSelector()
        val pickedNonFinite = requireNotNull(
            nonFiniteFocusSelector.select(listOf(cZ, cM, cA), focusX = Double.NaN, focusY = Double.POSITIVE_INFINITY),
        )
        assertEquals("thsr|THSR|101", pickedNonFinite.candidate.trainKey)
        assertEquals(0.0, pickedNonFinite.distanceToFocus, 1e-6)
    }

    @Test
    fun idleFollowSelector_endToEndWithUnifiedFrameSnapshot() {
        val ops = makeMultiSystemOperations()
        val frame = taipeiFrame()
        val traffic = UnboughtRealTrainsBridge.buildUnboughtTraffic(ops, frame, taipeiBounds())
        val selector2D = IdleFollowTargetSelector()
        val selector3D = IdleFollowTargetSelector()

        // Frame 1: no lines acquired
        val snap1 = UnboughtRealTrainsBridge.generateFrameSnapshot(traffic, 29_100.0, weekday, dayBefore, frame)
        val pick2D = requireNotNull(selector2D.selectFrom2D(snap1.markers2D, frame.middleX, frame.middleY))
        val pick3D = requireNotNull(selector3D.selectFrom3D(snap1.consists3D, 0.0, 0.0))
        assertEquals(IdleFollowSelectionReason.INITIAL_PICK, pick2D.reason)
        assertEquals(IdleFollowSelectionReason.INITIAL_PICK, pick3D.reason)
        assertEquals(pick2D.candidate.trainKey, pick3D.candidate.trainKey)

        // Frame 2: player acquires the locked train's line
        val boughtLine = pick2D.candidate.lineKey
        val snap2 = UnboughtRealTrainsBridge.generateFrameSnapshot(
            traffic = traffic,
            atSecond = 29_110.0,
            day = weekday,
            dayBefore = dayBefore,
            frame = frame,
            acquiredRealLineIds = setOf(boughtLine),
        )
        val next2D = requireNotNull(
            selector2D.selectFrom2D(snap2.markers2D, frame.middleX, frame.middleY, acquiredRealLineIds = setOf(boughtLine)),
        )
        val next3D = requireNotNull(
            selector3D.selectFrom3D(snap2.consists3D, 0.0, 0.0, acquiredRealLineIds = setOf(boughtLine)),
        )
        assertEquals(IdleFollowSelectionReason.SWITCHED_TARGET_ACQUIRED, next2D.reason)
        assertEquals(IdleFollowSelectionReason.SWITCHED_TARGET_ACQUIRED, next3D.reason)
        assertTrue(next2D.candidate.lineKey != boughtLine)
        assertTrue(next3D.candidate.lineKey != boughtLine)

        // Key round-trip sanity check
        val parsed = requireNotNull(UnboughtRealTrainsBridge.parseTrainKey(next2D.candidate.trainKey))
        assertEquals(next2D.candidate.realTrainId, parsed)
        assertNull(UnboughtRealTrainsBridge.parseTrainKey("invalid-key"))
    }

    // endregion

    // region 6. Pure-Kotlin boundary & zero bang-operator guard

    @Test
    fun pureKotlinBoundary_zeroAndroidImportsAndZeroBangOperator() {
        val candidates = listOf(
            File("src/main/kotlin/io/github/a91453/railwaygame/UnboughtRealTrainsBridge.kt"),
            File("app/src/main/kotlin/io/github/a91453/railwaygame/UnboughtRealTrainsBridge.kt"),
            File("Android/app/src/main/kotlin/io/github/a91453/railwaygame/UnboughtRealTrainsBridge.kt"),
        )
        val sourceFile = requireNotNull(candidates.firstOrNull { it.isFile }) {
            "Could not locate UnboughtRealTrainsBridge.kt from ${File(".").absolutePath}"
        }
        val text = sourceFile.readText()
        val bangBang = "!" + "!"
        assertFalse("Must have zero android.* imports", text.contains("import android."))
        assertFalse("Must have zero androidx.* imports", text.contains("import androidx."))
        assertFalse("Must have zero double-bang non-null assertions", text.contains(bangBang))
    }

    // endregion
}
