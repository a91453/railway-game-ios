package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFarGroundEngine.GroundKind
import io.github.a91453.railwaygame.Map3DFieldSeasonEngine.HalfMonth
import io.github.a91453.railwaygame.Map3DFieldSeasonEngine.Region
import io.github.a91453.railwaygame.Map3DFieldSeasonEngine.TaiwanSubZone
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLightEngine.NorthernGroundSeason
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
 * Decision 2590: Cross-platform 3D parity static guard and fixed-seed golden
 * suite for Android Kotlin <-> Swift `Sources/GamePresentation/Map3D*.swift`.
 *
 * Covers:
 * 1. Unlocked cross-platform 3D constants directly against Swift source files
 *    and `Android/materials/map3d_vertex.mat`.
 * 2. Static hygiene across Android 3D engines: zero `!!`, zero `.single()`,
 *    zero `GlobalScope`, and bounded executor shutdown in `FilamentMap3D.kt`.
 * 3. Five-point bug-hunt & fixed-seed golden vectors shared 1:1 with Swift's
 *    `Tests/GamePresentationStandaloneTests/CrossPlatform3DParityGoldenTests.swift`:
 *    Y-south coordinate signs, cross-region boundary clamps, NaN/Inf/empty
 *    guards, and deterministic fixed-seed outputs.
 */
class CrossPlatform3DParityGuardTest {
    private val mainKotlinDir: File by lazy {
        File(StringsAndWiringTestSources.mainDir(), "kotlin/io/github/a91453/railwaygame")
    }

    private fun swiftFile(relativePath: String): String =
        StringsAndWiringTestSources.repositoryFile(relativePath).readText()

    private fun stripCommentsAndStrings(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        val n = source.length
        while (i < n) {
            val c = source[i]
            val next = if (i + 1 < n) source[i + 1] else '\u0000'
            when {
                c == '/' && next == '/' -> {
                    i += 2
                    while (i < n && source[i] != '\n') i++
                }
                c == '/' && next == '*' -> {
                    i += 2
                    var depth = 1
                    while (i + 1 < n && depth > 0) {
                        if (source[i] == '/' && source[i + 1] == '*') {
                            depth++
                            i += 2
                        } else if (source[i] == '*' && source[i + 1] == '/') {
                            depth--
                            i += 2
                        } else {
                            i++
                        }
                    }
                    if (depth > 0) i = n
                }
                c == '"' && i + 2 < n && source[i + 1] == '"' && source[i + 2] == '"' -> {
                    out.append("\"\"")
                    i += 3
                    while (i + 2 < n && !(source[i] == '"' && source[i + 1] == '"' && source[i + 2] == '"')) {
                        i++
                    }
                    i = minOf(i + 3, n)
                }
                c == '"' -> {
                    out.append("\"\"")
                    i++
                    while (i < n && source[i] != '"') {
                        if (source[i] == '\\') i++
                        i++
                    }
                    if (i < n) i++
                }
                else -> {
                    out.append(c)
                    i++
                }
            }
        }
        return out.toString()
    }

    private fun android3DEngineFiles(): List<File> {
        val explicitCore = setOf(
            "ChristmasSleighEngine.kt",
            "FilamentMap3D.kt",
            "FollowTunnelGuard3D.kt",
            "GroundEngine.kt",
            "Map3DAdaptiveDrapeEngine.kt",
            "Map3DCameraFollowClippingEngine.kt",
            "Map3DEdgeFade.kt",
            "Map3DFarGroundEngine.kt",
            "Map3DFieldSeasonEngine.kt",
            "Map3DFollowEngine.kt",
            "Map3DHorizonKeeper.kt",
            "Map3DHorizonRingsEngine.kt",
            "Map3DMotionBudget.kt",
            "Map3DNewYearFireworks.kt",
            "Map3DNightTunnelFacadeEngine.kt",
            "Map3DRealGroundEngine.kt",
            "Map3DRideAdaptiveQuality.kt",
            "Map3DRoadBedEngine.kt",
            "Map3DRoadBridgeBuilderEngine.kt",
            "Map3DRoadBridgePiersEngine.kt",
            "Map3DRoadMarkingsEngine.kt",
            "Map3DScenicPresetCatalog.kt",
            "Map3DSkylineBeaconsEngine.kt",
            "Map3DStreetLifeEngine.kt",
            "Map3DStreetLightEngine.kt",
            "Map3DStreetStopsEngine.kt",
            "Map3DTilt.kt",
            "Map3DTrafficDensity.kt",
            "Map3DTrafficSignalQueueEngine.kt",
            "NewYearFireworkScene3DBatch.kt",
            "NightStreets3D.kt",
            "PhotoCameraPresetsEngine.kt",
            "PhotoCompositionGrid.kt",
            "PhotoLighting3D.kt",
            "PhotoMode.kt",
            "PlatformScreenDoors3D.kt",
            "SantaSleighMesh.kt",
            "SeamlessTunnelTransitionState.kt",
            "SkyboxGradientBuilder.kt",
            "SpeedSense3D.kt",
            "StreetRegionalVehicles.kt",
            "StreetRoads3D.kt",
            "StreetVehicleMeshes.kt",
            "TerrainHeights3D.kt",
            "TrainFollowPolicy.kt",
            "Tunnels3D.kt",
        )
        return mainKotlinDir.walkTopDown()
            .filter { it.isFile && it.extension == "kt" }
            .filter { it.name in explicitCore || it.name.startsWith("Map3D") || it.name.endsWith("3D.kt") }
            .sortedBy { it.name }
            .toList()
    }

    // region 1. Static hygiene guards (zero !!, zero .single(), zero GlobalScope, bounded executors)

    @Test fun android3DEnginesContainZeroForceUnwrapsAndZeroSingleCalls() {
        val files = android3DEngineFiles()
        assertTrue("Expected substantial 3D engine coverage", files.size >= 45)
        val bangHits = mutableListOf<String>()
        val singleHits = mutableListOf<String>()
        for (file in files) {
            val cleaned = stripCommentsAndStrings(file.readText())
            if ("!!" in cleaned) bangHits.add(file.name)
            if (Regex("\\.single\\s*\\(").containsMatchIn(cleaned)) singleHits.add(file.name)
        }
        assertEquals("Android 3D engines must not use `!!`", emptyList<String>(), bangHits)
        assertEquals("Android 3D engines must not use `.single()`", emptyList<String>(), singleHits)
    }

    @Test fun androidMainSourcesContainZeroGlobalScopeAndShutdownFilamentExecutors() {
        val allMainKt = mainKotlinDir.walkTopDown().filter { it.isFile && it.extension == "kt" }.toList()
        assertTrue(allMainKt.size >= 100)
        val globalScopeHits = allMainKt.filter {
            Regex("\\bGlobalScope\\b").containsMatchIn(stripCommentsAndStrings(it.readText()))
        }.map { it.name }
        assertEquals("Android main code must not use GlobalScope", emptyList<String>(), globalScopeHits)

        val filament = File(mainKotlinDir, "FilamentMap3D.kt").readText()
        for (executor in listOf("boardWork", "mountainWork", "boreWork")) {
            assertTrue("Missing executor declaration $executor", executor in filament)
            assertTrue(
                "FilamentMap3D.destroy must shut down $executor",
                Regex("$executor\\??\\.shutdownNow\\(\\)").containsMatchIn(filament),
            )
        }
    }

    // endregion

    // region 2. Unlocked Swift <-> Kotlin 3D constant parity locks

    @Test fun cameraTiltAndPhotoRangeConstantsMatchSwift() {
        val swift = swiftFile("Sources/GamePresentation/Map3DCamera.swift")
        assertTrue("public static let nearest: Float = 60" in swift)
        assertTrue("public static let farthest: Float = 12_000" in swift)
        assertTrue("public static let fieldOfView: Float = 35 * .pi / 180" in swift)
        assertTrue("public static let mostLean: Float = 80 * .pi / 180" in swift)
        assertTrue("public static let leanHoldsTo: Float = 1_200" in swift)
        assertTrue("public static let leanGoneFrom: Float = 2_400" in swift)
        assertTrue("public static let leanPerPoint: Float = 0.5 * .pi / 180" in swift)
        assertTrue("public static let leanClearance: Float = 10" in swift)

        assertEquals(60f, Map3DFollowEngine.Camera.NEAREST, 0f)
        assertEquals(12_000f, Map3DFollowEngine.Camera.FARTHEST, 0f)
        assertEquals(35f * Map3DFollowEngine.PI_FLOAT / 180f, Map3DFollowEngine.Camera.FIELD_OF_VIEW, 1e-6f)
        assertEquals(80.0, Map3DTilt.MOST_TILT, 0.0)
        assertEquals(1_200.0, Map3DTilt.LEAN_HOLDS_TO, 0.0)
        assertEquals(2_400.0, Map3DTilt.LEAN_GONE_FROM, 0.0)
        assertEquals(0.5, Map3DTilt.LEAN_DEGREES_PER_DP, 0.0)
        assertEquals(10.0, Map3DTilt.CLEARANCE, 0.0)
        assertEquals(60.0, PhotoCamera3D.PHOTO_DISTANCES.start, 0.0)
        assertEquals(12_000.0, PhotoCamera3D.PHOTO_DISTANCES.endInclusive, 0.0)
        assertEquals(60.0, Map3DScenicCameraPose.CAMERA_NEAREST_METERS, 0.0)
        assertEquals(12_000.0, Map3DScenicCameraPose.CAMERA_FARTHEST_METERS, 0.0)
    }

    @Test fun speedSenseSharedConstantsMatchSwift() {
        val swift = swiftFile("Sources/GamePresentation/Map3DSpeedSense.swift")
        assertTrue("public static let referenceTopSpeed: Float = 300 / 3.6" in swift)
        assertTrue("public static let defaultTopSpeed: Float = 130 / 3.6" in swift)
        assertTrue("public static let absoluteShare: Float = 0.6" in swift)
        assertTrue("public static let relativeShare: Float = 0.4" in swift)
        assertTrue("public static let lensStartSpeed: Float = 50 / 3.6" in swift)
        assertTrue("public static let widestLensLandscape: Float = 84 * .pi / 180" in swift)
        assertTrue("public static let widestLensPortrait: Float = 90 * .pi / 180" in swift)
        assertTrue("public static let accelerations: ClosedRange<Float> = -2...1.5" in swift)
        assertTrue("public static let accelerationTimeConstant: Float = 0.25" in swift)
        assertTrue("public static let backPerAcceleration: Float = 0.1 / 1.2" in swift)
        assertTrue("public static let mostBack: Float = 0.12" in swift)
        assertTrue("public static let forwardPerBraking: Float = 0.04" in swift)
        assertTrue("public static let mostForward: Float = 0.08" in swift)
        assertTrue("public static let mostNod: Float = 0.4 * .pi / 180" in swift)
        assertTrue("public static let trembleStartSpeed: Float = 3" in swift)
        assertTrue("static let trembleUp: Float = 0.0068" in swift)
        assertTrue("static let trembleAcross: Float = 0.0042" in swift)
        assertTrue("static let trembleNod: Float = 0.08 * .pi / 180" in swift)
        assertTrue("static let trembleLean: Float = 0.1 * .pi / 180" in swift)
        assertTrue("public static let lowCabTremble: Float = 1.15" in swift)
        assertTrue("public static let knockSpeeds: ClosedRange<Float> = 4...120" in swift)
        assertTrue("public static let knockCurvature: Float = 0.001" in swift)
        assertTrue("static let knockMetres: Float = 12" in swift)
        assertTrue("public static let knockRest: Float = 1.2" in swift)
        assertTrue("public static let knockSeconds: Float = 0.2" in swift)
        assertTrue("public static let knockUp: Float = 0.01" in swift)
        assertTrue("public static let knockLean: Float = 0.18 * .pi / 180" in swift)

        assertEquals(300f / 3.6f, SpeedSense3D.REFERENCE_TOP_SPEED, 1e-6f)
        assertEquals(130f / 3.6f, SpeedSense3D.DEFAULT_TOP_SPEED, 1e-6f)
        assertEquals(0.6f, SpeedSense3D.ABSOLUTE_SHARE, 0f)
        assertEquals(0.4f, SpeedSense3D.RELATIVE_SHARE, 0f)
        assertEquals(50f / 3.6f, SpeedSense3D.LENS_START_SPEED, 1e-6f)
        assertEquals(84f, SpeedSense3D.WIDEST_LENS_LANDSCAPE, 0f)
        assertEquals(90f, SpeedSense3D.WIDEST_LENS_PORTRAIT, 0f)
        assertEquals(2f, SpeedSense3D.MOST_BRAKING, 0f)
        assertEquals(1.5f, SpeedSense3D.MOST_DRAWING_AWAY, 0f)
        assertEquals(0.25f, SpeedSense3D.ACCELERATION_SECONDS, 0f)
        assertEquals(0.1f / 1.2f, SpeedSense3D.BACK_PER_ACCELERATION, 1e-7f)
        assertEquals(0.12f, SpeedSense3D.MOST_BACK, 0f)
        assertEquals(0.04f, SpeedSense3D.FORWARD_PER_BRAKING, 0f)
        assertEquals(0.08f, SpeedSense3D.MOST_FORWARD, 0f)
        assertEquals(0.4f, SpeedSense3D.MOST_NOD, 0f)
        assertEquals(3f, SpeedSense3D.TREMBLE_START_SPEED, 0f)
        assertEquals(0.0068f, SpeedSense3D.TREMBLE_UP, 0f)
        assertEquals(0.0042f, SpeedSense3D.TREMBLE_ACROSS, 0f)
        assertEquals(0.08f, SpeedSense3D.TREMBLE_NOD, 0f)
        assertEquals(0.1f, SpeedSense3D.TREMBLE_LEAN, 0f)
        assertEquals(1.15f, SpeedSense3D.RAIL_LEVEL_TREMBLE, 0f)
        assertEquals(4f, SpeedSense3D.KNOCK_FROM_SPEED, 0f)
        assertEquals(120f, SpeedSense3D.KNOCK_TO_SPEED, 0f)
        assertEquals(0.001f, SpeedSense3D.KNOCK_CURVATURE, 0f)
        assertEquals(12f, SpeedSense3D.KNOCK_METRES, 0f)
        assertEquals(1.2f, SpeedSense3D.KNOCK_REST, 0f)
        assertEquals(0.2f, SpeedSense3D.KNOCK_SECONDS, 0f)
        assertEquals(0.01f, SpeedSense3D.KNOCK_UP, 0f)
        assertEquals(0.18f, SpeedSense3D.KNOCK_LEAN, 0f)
    }

    @Test fun skylineBeaconsCatalogAndConstantsMatchSwiftExact() {
        val swift = swiftFile("Sources/GamePresentation/Map3DSkylineBeacons.swift")
        assertTrue("public static let leastHeight: Float = 120" in swift)
        assertTrue("public static let mostOnAMap = 18" in swift)
        assertTrue("public static let mostTriangles = 16_000" in swift)
        assertTrue("public static let clearTo: Float = 1_500" in swift)
        assertTrue("public static let airScale: Float = 7_250" in swift)
        assertTrue("public static let fadesFrom: Float = 11_000" in swift)
        assertTrue("public static let farthest: Float = 12_000" in swift)
        assertTrue("public static let ownAir: (from: Float, whole: Float) = (1_000, 2_500)" in swift)
        assertTrue("public static let looksTo: Float = 12_500" in swift)
        assertTrue("public static let mistSlope: Float = 0.03" in swift)

        assertEquals(120f, Map3DSkylineBeaconsEngine.LEAST_HEIGHT, 0f)
        assertEquals(18, Map3DSkylineBeaconsEngine.MOST_ON_A_MAP)
        assertEquals(16_000, Map3DSkylineBeaconsEngine.MOST_TRIANGLES)
        assertEquals(1_500f, Map3DSkylineBeaconsEngine.CLEAR_TO, 0f)
        assertEquals(7_250f, Map3DSkylineBeaconsEngine.AIR_SCALE, 0f)
        assertEquals(11_000f, Map3DSkylineBeaconsEngine.FADES_FROM, 0f)
        assertEquals(12_000f, Map3DSkylineBeaconsEngine.FARTHEST, 0f)
        assertEquals(1_000f, Map3DSkylineBeaconsEngine.OWN_AIR_FROM, 0f)
        assertEquals(2_500f, Map3DSkylineBeaconsEngine.OWN_AIR_WHOLE, 0f)
        assertEquals(12_500f, Map3DSkylineBeaconsEngine.LOOKS_TO, 0f)
        assertEquals(0.03f, Map3DSkylineBeaconsEngine.MIST_SLOPE, 0f)

        val pattern = Regex(
            """Beacon\("([^"]+)",\s*"([^"]+)",\s*([-0-9.]+),\s*([-0-9.]+),\s*height:\s*([-0-9.]+),\s*floor:\s*([-0-9.]+)\)""",
        )
        val swiftBeacons = pattern.findAll(swift).map { m ->
            Map3DSkylineBeaconsEngine.Beacon(
                id = m.groupValues[1],
                map = m.groupValues[2],
                latitude = m.groupValues[3].toDouble(),
                longitude = m.groupValues[4].toDouble(),
                height = m.groupValues[5].toFloat(),
                floor = m.groupValues[6].toFloat(),
            )
        }.toList()
        assertEquals("Skyline beacon catalog must stay 1:1 with Swift", swiftBeacons, Map3DSkylineBeaconsEngine.catalog)
    }

    @Test fun horizonRingsTunnelsTrafficWeatherAndSleighConstantsMatchSwift() {
        val horizonSwift = swiftFile("Sources/GamePresentation/Map3DHorizonRings.swift")
        assertTrue("public static let radius: Double = 45_000" in horizonSwift)
        assertTrue("public static let side = 4" in horizonSwift)
        assertTrue("public static let edgeFade: Double = 2_000" in horizonSwift)
        assertTrue("public static let segments = 128" in horizonSwift)
        assertTrue("public static let raysPerSegment = 4" in horizonSwift)
        assertTrue("public static let rowsPerColumn = 3" in horizonSwift)
        assertTrue("public static let peakKept: Double = 0.85" in horizonSwift)
        assertTrue("public static let nearestPlace: Double = 3_300" in horizonSwift)
        assertTrue("public static let builtMargin: Double = 300" in horizonSwift)
        assertTrue("static let furthestPlace: Double = 39_000" in horizonSwift)
        assertTrue("public static let farPlane: Double = 40_000" in horizonSwift)
        assertTrue("public static let ringSlack: Double = 800" in horizonSwift)
        assertTrue("public static let ringSlackUp: Double = 200" in horizonSwift)
        assertTrue("public static let windowSlack: Double = 10_000" in horizonSwift)
        assertTrue("public static let lowestTopRay: Double = -2" in horizonSwift)

        assertEquals(45_000.0, Map3DHorizonWindow.RADIUS, 0.0)
        assertEquals(4, Map3DHorizonWindow.SIDE)
        assertEquals(2_000.0, Map3DHorizonWindow.EDGE_FADE, 0.0)
        assertEquals(128, Map3DHorizonRingsEngine.SEGMENTS)
        assertEquals(4, Map3DHorizonRingsEngine.RAYS_PER_SEGMENT)
        assertEquals(3, Map3DHorizonRingsEngine.ROWS_PER_COLUMN)
        assertEquals(0.85, Map3DHorizonRingsEngine.PEAK_KEPT, 0.0)
        assertEquals(3_300.0, Map3DHorizonRingsEngine.NEAREST_PLACE, 0.0)
        assertEquals(300.0, Map3DHorizonRingsEngine.BUILT_MARGIN, 0.0)
        assertEquals(39_000.0, Map3DHorizonRingsEngine.FURTHEST_PLACE, 0.0)
        assertEquals(40_000.0, Map3DHorizonRingsEngine.FAR_PLANE, 0.0)
        assertEquals(800.0, Map3DHorizonRingsEngine.RING_SLACK, 0.0)
        assertEquals(200.0, Map3DHorizonRingsEngine.RING_SLACK_UP, 0.0)
        assertEquals(10_000.0, Map3DHorizonRingsEngine.WINDOW_SLACK, 0.0)
        assertEquals(-2.0, Map3DHorizonRingsEngine.LOWEST_TOP_RAY, 0.0)

        val tunnelLayoutSwift = swiftFile("Sources/Map3DTrackLayout/Map3DTunnelLayout.swift")
        val tunnelSwift = swiftFile("Sources/GamePresentation/Map3DTunnels.swift")
        assertTrue("public static let boreHalfWidth: Float = 3.2" in tunnelLayoutSwift)
        assertTrue("public static let boreSpring: Float = 2.8" in tunnelLayoutSwift)
        assertTrue("public static let boreCrown: Float = 6" in tunnelLayoutSwift)
        assertTrue("public static let boreSlope: Float = 1.4" in tunnelLayoutSwift)
        assertTrue("public static let boreFloor: Float = 1.2" in tunnelLayoutSwift)
        assertTrue("public static let coverThickness: Float = 0.6" in tunnelLayoutSwift)
        assertTrue("static let stackedCrown: Float = 5.1" in tunnelSwift)
        assertTrue("static let stackedFloor: Float = 0.8" in tunnelSwift)
        assertTrue("static let closeStack: Float = 7.5" in tunnelSwift)
        assertTrue("static let lampSpacing: Float = 24" in tunnelSwift)
        assertTrue("static let lampHeight: Float = 2.2" in tunnelSwift)

        assertEquals(3.2f, Tunnels3D.HALF_WIDTH, 0f)
        assertEquals(2.8f, Tunnels3D.SPRING, 0f)
        assertEquals(6f, Tunnels3D.CROWN, 0f)
        assertEquals(1.4f, Tunnels3D.SLOPE, 0f)
        assertEquals(1.2f, Tunnels3D.FLOOR, 0f)
        assertEquals(0.6f, Tunnels3D.COVER, 0f)
        assertEquals(5.1f, Tunnels3D.STACKED_CROWN, 0f)
        assertEquals(0.8f, Tunnels3D.STACKED_FLOOR, 0f)
        assertEquals(7.5f, Tunnels3D.CLOSE_STACK, 0f)
        assertEquals(24f, Tunnels3D.LAMP_SPACING, 0f)
        assertEquals(2.2f, Tunnels3D.LAMP_HEIGHT, 0f)

        val queueSwift = swiftFile("Sources/GamePresentation/Map3DTrafficSignalQueue.swift")
        assertTrue("static let heavyLength = 6.0" in queueSwift)
        assertTrue("static let scooterColumnWidth = 0.9" in queueSwift)
        assertTrue("static let scooterRows = 2" in queueSwift)
        assertTrue("static let afterScooterBoxDelay = 1.0" in queueSwift)
        assertEquals(6.0, Map3DTrafficSignalQueueEngine.HEAVY_LENGTH, 0.0)
        assertEquals(0.9, Map3DTrafficSignalQueueEngine.SCOOTER_COLUMN_WIDTH, 0.0)
        assertEquals(2, Map3DTrafficSignalQueueEngine.SCOOTER_ROWS)
        assertEquals(1.0, Map3DTrafficSignalQueueEngine.AFTER_SCOOTER_BOX_DELAY, 0.0)

        val weatherSwift = swiftFile("Sources/GamePresentation/Map3DWeather.swift")
        val surfaceSwift = swiftFile("Sources/GamePresentation/Map3DSurfaceWeather.swift")
        assertTrue("public static let wettingSeconds = 40.0" in weatherSwift)
        assertTrue("public static let dryingSeconds = 90.0" in weatherSwift)
        assertTrue("public static let settlingSeconds = 60.0" in weatherSwift)
        assertTrue("public static let meltingSeconds = 120.0" in weatherSwift)
        assertTrue("public static let longestStep = 0.5" in weatherSwift)
        assertTrue("public static let smoothDarkening: Float = 0.34" in surfaceSwift)
        assertTrue("public static let sheenHeadOn: Float = 0.03" in surfaceSwift)
        assertTrue("public static let sheenShare: Float = 0.55" in surfaceSwift)
        assertTrue("public static let nightShare: Float = 0.5" in surfaceSwift)
        assertTrue("public static let snowOnRoad: Float = 0.45" in surfaceSwift)
        assertEquals(40.0, Map3DStreetLightEngine.WETTING_SECONDS, 0.0)
        assertEquals(90.0, Map3DStreetLightEngine.DRYING_SECONDS, 0.0)
        assertEquals(60.0, Map3DStreetLightEngine.SETTLING_SECONDS, 0.0)
        assertEquals(120.0, Map3DStreetLightEngine.MELTING_SECONDS, 0.0)
        assertEquals(0.5, Map3DStreetLightEngine.LONGEST_STEP, 0.0)
        assertEquals(0.34f, Map3DStreetLightEngine.SMOOTH_DARKENING, 0f)
        assertEquals(0.03f, Map3DStreetLightEngine.SHEEN_HEAD_ON, 0f)
        assertEquals(0.55f, Map3DStreetLightEngine.SHEEN_SHARE, 0f)
        assertEquals(0.5f, Map3DStreetLightEngine.NIGHT_SHARE, 0f)
        assertEquals(0.45f, Map3DStreetLightEngine.SNOW_ON_ROAD, 0f)

        val santaSwift = swiftFile("Sources/GamePresentation/SantaFlight.swift")
        assertTrue("public static let firstHour = 18" in santaSwift)
        assertTrue("public static let every: Double = 360" in santaSwift)
        assertTrue("public static let homeEvery: Double = 1_200" in santaSwift)
        assertTrue("public static let speed: Float = 40" in santaSwift)
        assertTrue("public static let cruise: Float = 110" in santaSwift)
        assertTrue("public static let clearance: Float = 55" in santaSwift)
        assertTrue("public static let reach: Float = 3_600" in santaSwift)
        assertEquals(18, ChristmasSleighEngine.SHOW_HOUR)
        assertEquals(360L, ChristmasSleighEngine.SHOW_EVERY)
        assertEquals(1_200L, ChristmasSleighEngine.QUIET_EVERY)
        assertEquals(40.0, ChristmasSleighEngine.SPEED, 0.0)
        assertEquals(110.0, ChristmasSleighEngine.CRUISE, 0.0)
        assertEquals(55.0, ChristmasSleighEngine.CLEARANCE, 0.0)
        assertEquals(3_600.0, ChristmasSleighEngine.REACH, 0.0)

        val gridSwift = swiftFile("Sources/GamePresentation/PhotoCompositionGrid.swift")
        assertTrue("public static let crossReach = 0.035" in gridSwift)
        assertEquals(0.035, PhotoCompositionGrid.CROSS_REACH, 0.0)

        val scenicSwift = swiftFile("Sources/GamePresentation/Map3DScenicPresetCatalog.swift")
        val swiftPresetIds = Regex("""id:\s*"([^"]+)"""").findAll(scenicSwift).map { it.groupValues[1] }.toList()
        assertEquals(swiftPresetIds, Map3DScenicPresetCatalog.all.map { it.id })

        val mat = swiftFile("Android/materials/map3d_vertex.mat")
        assertTrue("const highp float PATTERN_WRAP = 7488.0;" in mat)
        assertEquals(7488f, Map3DShaderContract.PATTERN_WRAP, 0f)
        assertEquals(0.80f, Map3DEdgeFade.START_SHARE, 0f)
        assertEquals(800f, Map3DEdgeFade.EYE_NEAR, 0f)
        assertEquals(1700f, Map3DEdgeFade.EYE_FAR, 0f)
        assertEquals(0.72f, Map3DEdgeFade.SLOPE_WHOLE, 0f)
        assertEquals(0.86f, Map3DEdgeFade.SLOPE_NONE, 0f)
        assertEquals(1484f, Map3DEdgeFade.CLEAR_ROUND_TARGET, 0f)

        val paletteSwift = swiftFile("Sources/GamePresentation/Map3DKit/Map3DPalette.swift")
        assertEquals(
            listOf("PLAIN", "YARD", "PAVED", "FOREST", "FIELD", "MEADOW", "BARE_GROUND", "MARSH"),
            GroundKind.entries.map { it.name },
        )
        assertTrue("case plain, yard, paved" in paletteSwift)
        assertTrue("case forest, field, meadow, bareGround, marsh" in paletteSwift)
    }

    // endregion

    // region 3. Five-point bug-hunt & fixed-seed golden tables (1:1 with CrossPlatform3DParityGoldenTests.swift)

    @Test fun coordinateYSouthAndCameraHeadingSignsMatchSwift() {
        // Right-handed Y-up: +X east, +Y up, +Z south, -Z north.
        val projection = Map3DHorizonProjection(
            anchorLatitude = 25.033946307135494,
            anchorLongitude = 121.56455513294843,
            anchorX = 0.0,
            anchorZ = 0.0,
        )
        assertTrue("Higher latitude (north) must map to negative Z", projection.z(25.133946307135494) < 0.0)
        assertTrue("Lower latitude (south) must map to positive Z", projection.z(24.933946307135494) > 0.0)
        assertTrue("Higher longitude (east) must map to positive X", projection.x(121.66455513294843) > 0.0)
        assertTrue("Lower longitude (west) must map to negative X", projection.x(121.46455513294843) < 0.0)
        assertEquals(25.08, projection.latitude(projection.z(25.08)), 1e-9)
        assertEquals(121.62, projection.longitude(projection.x(121.62)), 1e-9)

        // Camera looking north (heading 0): forward = (0, 0, -1), eye sits SOUTH (+Z) of target.
        val northCam = Map3DScenicCamera(
            target = Map3DScenicPoint(100f, 20f, 200f),
            distance = 500f,
            heading = 0f,
            pitch = (PI / 3.0).toFloat(),
        )
        assertEquals(0f, northCam.forward.x, 1e-5f)
        assertEquals(-1f, northCam.forward.z, 1e-5f)
        assertTrue("Looking north puts eye south (+Z) of target", northCam.eye.z > northCam.target.z)
        assertEquals(100f, northCam.eye.x, 1e-4f)

        // Camera looking east (heading +pi/2): forward = (+1, 0, 0), eye sits WEST (-X) of target.
        val eastCam = northCam.copy(heading = (PI / 2.0).toFloat())
        assertEquals(1f, eastCam.forward.x, 1e-5f)
        assertEquals(0f, eastCam.forward.z, 1e-5f)
        assertTrue("Looking east puts eye west (-X) of target", eastCam.eye.x < eastCam.target.x)
    }

    @Test fun crossRegionBoundaryClampsMatchSwift() {
        // Hong Kong box: 22.1..22.6 N, 113.8..114.5 E
        assertEquals(StreetRegion.HONG_KONG, Map3DStreetLightEngine.region(221_000_000L, 1_138_000_000L))
        assertEquals(StreetRegion.HONG_KONG, Map3DStreetLightEngine.region(226_000_000L, 1_145_000_000L))
        assertEquals(StreetRegion.TAIWAN, Map3DStreetLightEngine.region(226_000_001L, 1_145_000_000L))
        // Kinmen: 24.4 N, 118.3 E -> Taiwan (not HK, not Japan)
        assertEquals(StreetRegion.TAIWAN, Map3DStreetLightEngine.region(244_000_000L, 1_183_000_000L))
        // Taiwan east vs Yonaguni (Japan): 122.5 E cutoff
        assertEquals(StreetRegion.TAIWAN, Map3DStreetLightEngine.region(240_000_000L, 1_224_999_999L))
        assertEquals(StreetRegion.JAPAN, Map3DStreetLightEngine.region(240_000_000L, 1_225_000_000L))
        // Finland box & 60 N snow line
        assertEquals(StreetRegion.FINLAND, Map3DStreetLightEngine.region(595_000_000L, 190_000_000L))
        assertFalse(Map3DStreetLightEngine.hasSnowAt(599_999_999L, 0L))
        assertTrue(Map3DStreetLightEngine.hasSnowAt(600_000_000L, 0L))
        // Northern ground season months
        assertEquals(NorthernGroundSeason.SNOW, NorthernGroundSeason.forMonth(5))
        assertEquals(NorthernGroundSeason.SUMMER, NorthernGroundSeason.forMonth(6))
        assertEquals(NorthernGroundSeason.SUMMER, NorthernGroundSeason.forMonth(8))
        assertEquals(NorthernGroundSeason.RUSKA, NorthernGroundSeason.forMonth(9))
        assertEquals(NorthernGroundSeason.SNOW, NorthernGroundSeason.forMonth(10))

        // Farmland calendar region routing
        assertEquals(Region.TAIWAN, Map3DFieldSeasonEngine.region(250_339_463L, 1_215_645_551L))
        assertEquals(Region.KYUSHU, Map3DFieldSeasonEngine.region(335_900_000L, 1_304_000_000L))
        assertEquals(Region.KANSAI, Map3DFieldSeasonEngine.region(346_900_000L, 1_355_000_000L))
        assertNull(Map3DFieldSeasonEngine.region(223_033_380L, 1_141_602_056L))
        assertNull(Map3DFieldSeasonEngine.region(665_039_477L, 257_293_906L))
    }

    @Test fun fixedSeedGoldenVectorsMatchSwiftBitForBit() {
        // 1. Seasonal farmland 64 m tone hash & Taiwan winter flower selection (salt = 2582).
        val expectedTones = listOf(
            Triple(0, 0, 1),
            Triple(1, 0, 3),
            Triple(-1, -1, 3),
            Triple(17, -23, 0),
            Triple(100, 200, 2),
            Triple(-512, 777, 3),
            Triple(2590, -2590, 0),
            Triple(-2590, 2590, 0),
        )
        for ((col, row, expectedTone) in expectedTones) {
            assertEquals("toneIndex($col, $row)", expectedTone, Map3DFieldSeasonEngine.toneIndex(col, row))
        }
        val jan15 = HalfMonth.ofDay(1, 15)
        assertEquals(
            Map3DFieldSeasonEngine.TAIWAN_WINTER_FLOWER_COLOR,
            Map3DFieldSeasonEngine.cellColor(Region.TAIWAN, jan15, TaiwanSubZone.CENTRAL_SOUTH, 2590, -2590).packed,
        )
        assertEquals(
            Map3DFieldSeasonEngine.blended(Map3DFarmlandShadingSpec.tones(TaiwanFarmlandSeasonStage.TILLED_FALLOW)[1]),
            Map3DFieldSeasonEngine.cellColor(Region.TAIWAN, jan15, TaiwanSubZone.CENTRAL_SOUTH, 0, 0),
        )

        // 2. Adaptive drape grid (row 0 north -> row 2 south: +Z increases height) & rect feather weight.
        val grid = Map3DDrapeGrid.of(
            originX = -100.0,
            originZ = 200.0,
            stepX = 50.0,
            stepZ = 40.0,
            columns = 3,
            rows = 3,
            heights = shortArrayOf(10, 20, 30, 40, 50, 60, 70, 80, 90),
        )
        assertNotNull(grid)
        val g = grid ?: return
        assertEquals(10.0, g.height(-100.0, 200.0), 1e-9)
        assertEquals(30.0, g.height(-75.0, 220.0), 1e-9)
        assertEquals(50.0, g.height(-50.0, 240.0), 1e-9)
        assertEquals(90.0, g.height(0.0, 280.0), 1e-9)
        assertEquals(10.0, g.height(-1_000.0, -1_000.0), 1e-9)
        assertEquals(90.0, g.height(1_000.0, 1_000.0), 1e-9)
        // NaN clamping parity with Swift: non-finite axis clamps to 0.
        assertEquals(25.0, g.height(Double.NaN, 220.0), 1e-9)
        assertEquals(15.0, g.height(-75.0, Double.NaN), 1e-9)
        assertEquals(10.0, g.height(Double.NaN, Double.NaN), 1e-9)

        val rect = Map3DDrapeRect(minX = -60.0, minZ = 200.0, maxX = 150.0, maxZ = 430.0)
        assertEquals(1.0, rect.weight(0.0, 300.0, 60.0), 1e-9)
        assertEquals(0.5, rect.weight(180.0, 300.0, 60.0), 1e-9)
        assertEquals(0.0, rect.weight(250.0, 300.0, 60.0), 1e-9)
        assertEquals(0.0, rect.weight(Double.NaN, 300.0, 60.0), 1e-9)
        assertEquals(0.0, rect.weight(0.0, Double.NaN, 60.0), 1e-9)
        assertEquals(0.0, rect.weight(Double.POSITIVE_INFINITY, 300.0, 60.0), 1e-9)
        assertEquals(0.0, rect.weight(180.0, 300.0, Double.NaN), 1e-9)

        // 3. Skyline beacon visibility / clarity / overMist / fog golden table.
        assertEquals(0.5776f, Map3DSkylineBeaconsEngine.visibility(0.76f), 1e-6f)
        assertEquals(0.7056f, Map3DSkylineBeaconsEngine.visibility(0.84f), 1e-6f)
        assertEquals(0.01f, Map3DSkylineBeaconsEngine.visibility(0.05f), 1e-6f)
        assertEquals(1.0f, Map3DSkylineBeaconsEngine.visibility(Float.NaN), 1e-6f)
        assertEquals(1.0f, Map3DSkylineBeaconsEngine.clarity(1_000f, 1f), 1e-6f)
        assertEquals(0.6170788f, Map3DSkylineBeaconsEngine.clarity(5_000f, 1f), 1e-5f)
        assertEquals(0.3726540f, Map3DSkylineBeaconsEngine.clarity(5_000f, 0.5776f), 1e-5f)
        assertEquals(0.1258761f, Map3DSkylineBeaconsEngine.clarity(11_500f, 1f), 1e-5f)
        assertEquals(0.0f, Map3DSkylineBeaconsEngine.clarity(12_000f, 1f), 1e-6f)
        assertEquals(0.0f, Map3DSkylineBeaconsEngine.clarity(Float.NaN, 1f), 1e-6f)
        assertEquals(0.5f, Map3DSkylineBeaconsEngine.overMist(-0.015f), 1e-6f)
        assertEquals(0.0f, Map3DSkylineBeaconsEngine.overMist(Float.NaN), 1e-6f)
        assertEquals(0.9f, Map3DSkylineBeaconsEngine.fog(0.9f, 1_000f, 0f, 1f), 1e-6f)
        assertEquals(0.3829212f, Map3DSkylineBeaconsEngine.fog(0.9f, 5_000f, 0f, 1f), 1e-5f)
        assertEquals(0.8136730f, Map3DSkylineBeaconsEngine.fog(0.9f, 5_000f, -0.015f, 0.5776f), 1e-5f)
        assertEquals(0.8741239f, Map3DSkylineBeaconsEngine.fog(0.9f, 11_500f, 0f, 1f), 1e-5f)

        // 4. SpeedSense blended / strength golden table.
        val from = SpeedSense3D.LENS_START_SPEED
        assertEquals(0.0f, SpeedSense3D.blended(10f, null, from), 1e-6f)
        assertEquals(0.296f, SpeedSense3D.blended(25f, null, from), 1e-5f)
        assertEquals(0.2109793f, SpeedSense3D.strength(25f, null, from), 1e-5f)
        assertEquals(0.52f, SpeedSense3D.blended(50f, 300f / 3.6f, from), 1e-5f)
        assertEquals(0.5299840f, SpeedSense3D.strength(50f, 300f / 3.6f, from), 1e-5f)
        assertEquals(1.0f, SpeedSense3D.blended(300f / 3.6f, 300f / 3.6f, from), 1e-5f)
        assertEquals(0.6256f, SpeedSense3D.blended(40f, 130f / 3.6f, from), 1e-5f)
        assertEquals(0.6844372f, SpeedSense3D.strength(40f, 130f / 3.6f, from), 1e-5f)
    }

    // endregion

    // region 4. Regression tests for Decision 2590 bug fixes (NaN / Inf / empty / overflow)

    @Test fun decision2590DefensiveGuardsPreventCrashesOnNonFiniteAndEmptyInputs() {
        // Fix 1 & 2: Map3DFieldSeasonEngine.cellCoordinate NaN / Inf / Int32 clamp.
        assertEquals(0, Map3DFieldSeasonEngine.cellCoordinate(Float.NaN, 0.0))
        assertEquals(0, Map3DFieldSeasonEngine.cellCoordinate(Float.POSITIVE_INFINITY, 0.0))
        assertEquals(0, Map3DFieldSeasonEngine.cellCoordinate(10f, Double.NaN))
        assertEquals(Int.MAX_VALUE, Map3DFieldSeasonEngine.cellCoordinate(1e20f, 0.0))
        assertEquals(Int.MIN_VALUE, Map3DFieldSeasonEngine.cellCoordinate(-1e20f, 0.0))

        // Fix 5: Map3DTrafficDensity.places NaN / Inf / negative safety.
        assertNull(Map3DTrafficDensity.NORMAL.places(Float.NaN, 2f, buses = false))
        assertNull(Map3DTrafficDensity.NORMAL.places(Float.POSITIVE_INFINITY, 2f, buses = false))
        assertNull(Map3DTrafficDensity.NORMAL.places(100f, Float.NaN, buses = true))
        assertNull(Map3DTrafficDensity.NORMAL.places(100f, Float.POSITIVE_INFINITY, buses = true))
        assertNull(Map3DTrafficDensity.NORMAL.places(-50f, 2f, buses = false))

        // Fix 6: PlatformScreenDoors3D.shaded NaN safety.
        assertEquals(0, PlatformScreenDoors3D.shaded(0xFFFFFF, Float.NaN))
        assertEquals(0, PlatformScreenDoors3D.shaded(0xFFFFFF, Float.NEGATIVE_INFINITY))
        assertEquals(0xFFFFFF, PlatformScreenDoors3D.shaded(0xFFFFFF, Float.POSITIVE_INFINITY))

        // Fix 8: Tunnels3D empty Run.points never throws NoSuchElementException.
        val emptyTunnels = Tunnels3D(listOf(Tunnels3D.Run(emptyList(), opensAtStart = true, opensAtEnd = true)))
        assertNull(emptyTunnels.boreAround(Map3DFollowEngine.Point(0f, 0f, 0f)))
        assertNull(emptyTunnels.openingInSight(0.0, 0.0))

        // Fix 9: Map3DNewYearFireworks empty FireworkStage.points safety.
        val emptyStage = FireworkStage(FireworkShow.TAIPEI_101, emptyList(), tower = null)
        assertTrue(emptyStage.centre.x.isFinite() && emptyStage.centre.y.isFinite() && emptyStage.centre.z.isFinite())
        assertEquals(emptyList<FireworkShell>(), Map3DNewYearFireworks.salvo(FireworkMode.GALA, emptyStage, 0L))
        assertEquals(emptyList<FireworkShell>(), Map3DNewYearFireworks.finale(emptyStage, 1_767_225_600_000L))

        // Fix 10: PhotoMode.goToScenic with NaN / invalid stand.lensDegrees produces finite clamped camera.
        var shown: PhotoCamera3D? = null
        val port = object : PhotoMapPort {
            override fun stand(): PhotoStand = PhotoStand(
                camera = PhotoCamera3D(0.0, 0.0, 0.0, 0.0, 500.0),
                seenPitchDeg = 45.0,
                lensDegrees = Double.NaN,
                viewport = Map3DFollowEngine.Viewport(1080f, 2400f),
            )
            override fun show(camera: PhotoCamera3D) { shown = camera }
            override fun leaveTrain() = Unit
            override fun light(light: PhotoLightingOverride, exposure: PhotoExposureBias) = Unit
            override fun end() = Unit
            override fun sight(): PhotoSight? = null
        }
        val mode = PhotoMode().apply { open(port) }
        val spot = PhotoScenicSpot(
            preset = Map3DScenicPresetCatalog.all.first(),
            x = 120.0,
            z = -80.0,
        )
        mode.goToScenic(listOf(spot), AdvisorLanguage.TRADITIONAL_CHINESE)
        val resultCam = shown
        assertNotNull(resultCam)
        if (resultCam != null) {
            assertTrue("Distance must stay finite when lensDegrees is NaN", resultCam.distance.isFinite())
            assertTrue("Distance must stay in PHOTO_DISTANCES", resultCam.distance in PhotoCamera3D.PHOTO_DISTANCES)
        }

        // Fix 11: StreetRoads3D.of skips avenues with empty heights instead of crashing.
        val emptyAvenue = RoadLand3D.Avenue(
            ax = 0f, az = 0f, bx = 100f, bz = 0f, half = 4f, along = FloatArray(0), heights = FloatArray(0),
        )
        val dummySolid = StreetRoads3D.Solid(java.nio.ByteBuffer.allocate(0), 0, java.nio.ByteBuffer.allocate(0), 0)
        val builtRoads = StreetRoads3D.of(dummySolid, ground = null, laid = listOf(emptyAvenue))
        assertTrue(builtRoads.isEmpty)

        // Fix 12: TrainFollowPolicy.trainIdAt NaN / Inf / out-of-bounds safety.
        val stride = GameCoreNative.TRAIN_3D_STRIDE
        val raw = FloatArray(stride * 2) { 0f }
        raw[0] = Float.NaN
        raw[stride] = Float.POSITIVE_INFINITY
        assertEquals(Long.MIN_VALUE, trainIdAt(raw, 0))
        assertEquals(Long.MIN_VALUE, trainIdAt(raw, 1))
        assertEquals(Long.MIN_VALUE, trainIdAt(raw, -1))
        assertEquals(Long.MIN_VALUE, trainIdAt(raw, 99))
    }

    // endregion
}
