package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Area
import io.github.a91453.railwaygame.Map3DRealGroundEngine.BaseMap
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Bounds
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Cover
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Earcut
import io.github.a91453.railwaygame.Map3DRealGroundEngine.GroundHooks
import io.github.a91453.railwaygame.Map3DRealGroundEngine.JapanPoleKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.LampLens
import io.github.a91453.railwaygame.Map3DRealGroundEngine.LampLight
import io.github.a91453.railwaygame.Map3DRealGroundEngine.NatureTreeSpecies
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Point2D
import io.github.a91453.railwaygame.Map3DRealGroundEngine.PropFreePlan
import io.github.a91453.railwaygame.Map3DRealGroundEngine.PropInstance
import io.github.a91453.railwaygame.Map3DRealGroundEngine.PropKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Road
import io.github.a91453.railwaygame.Map3DRealGroundEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.RoadRise
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Waterway
import io.github.a91453.railwaygame.Map3DRealGroundEngine.WaterwayKind
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.Dispatch
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.DispatchLeg
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.DispatchRun
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.Formation
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.Frame
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.Laid
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.ModelBounds
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.ModelCarLayout
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.ModelPack
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.ModelReach
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.PlayerTrack
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.RailTrackEntry
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.RailTrackKind
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.RealTrackHooks
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.RealTrains
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.Route
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.RouteSample
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.Sight
import io.github.a91453.railwaygame.Map3DRealTrainsEngine.Track
import io.github.a91453.railwaygame.Map3DStationsEngine.BuildingsLook
import io.github.a91453.railwaygame.Map3DStationsEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DStationsEngine.GameStationInfo
import io.github.a91453.railwaygame.Map3DStationsEngine.KitHooks
import io.github.a91453.railwaygame.Map3DStationsEngine.KitStation
import io.github.a91453.railwaygame.Map3DStationsEngine.LaidPlatform
import io.github.a91453.railwaygame.Map3DStationsEngine.Layout
import io.github.a91453.railwaygame.Map3DStationsEngine.Path
import io.github.a91453.railwaygame.Map3DStationsEngine.PlannedElevatedStation
import io.github.a91453.railwaygame.Map3DStationsEngine.PlannedOvertrack
import io.github.a91453.railwaygame.Map3DStationsEngine.Profile
import io.github.a91453.railwaygame.Map3DStationsEngine.SceneHooks
import io.github.a91453.railwaygame.Map3DStationsEngine.Snapshot
import io.github.a91453.railwaygame.Map3DStationsEngine.SnapshotEdgeSpan
import io.github.a91453.railwaygame.Map3DStationsEngine.SnapshotPlatform
import io.github.a91453.railwaygame.Map3DStationsEngine.StationKitBuilder
import io.github.a91453.railwaygame.Map3DStationsEngine.StationOutline
import io.github.a91453.railwaygame.Map3DStationsEngine.StudioStationInfo
import io.github.a91453.railwaygame.Map3DStationsEngine.TrackLine
import io.github.a91453.railwaygame.Map3DStationsEngine.TrackStructure
import io.github.a91453.railwaygame.Map3DStationsEngine.UndergroundBox
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.DailySchedule
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationLine
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationStation
import io.github.a91453.railwaygame.RealTrainMotionEngine.RGB
import io.github.a91453.railwaygame.RealTrainMotionEngine.RailwayOperations
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealLineShape
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealServiceDay
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainRun
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainTraffic
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import kotlin.math.abs

/**
 * Decision 2221: Android 1:1 pure-rule port of:
 * 1. `Sources/GamePresentation/Map3DStations.swift` -> [Map3DStationsEngine]
 * 2. `Sources/GamePresentation/Map3DRealGround.swift` -> [Map3DRealGroundEngine]
 * 3. `Sources/GamePresentation/Map3DRealTrains.swift` -> [Map3DRealTrainsEngine]
 *
 * Verifies:
 * - Raw & bare (comment/whitespace-stripped) SHA-256 locks + constant parity
 * - Single top-level `internal object` isolation & JDK 17 deterministic APIs
 * - Three Swift 6.4.4 cross-language golden sweeps generated from the
 *   unmodified `Sources/GamePresentation/` sources
 * - Unit tests covering every branch, edge case, and preserved Swift quirk.
 */
class Map3DStationsGroundTrainsEnginesTest {
    private class Rng(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun double(low: Double, high: Double): Double =
            low + (high - low) * ((next() shr 11).toDouble() / 9_007_199_254_740_992.0)

        fun float(low: Double, high: Double): Float = double(low, high).toFloat()
    }

    private fun swift(file: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$file").readText()

    private fun sha256(text: String): String {
        val hex = "0123456789abcdef"
        val digest = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
        val out = StringBuilder(digest.size * 2)
        for (b in digest) {
            val v = b.toInt() and 0xFF
            out.append(hex[v ushr 4])
            out.append(hex[v and 0x0F])
        }
        return out.toString()
    }

    private fun bare(source: String): String =
        source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun hf(x: Float): String = if (x.isNaN()) "nan" else x.toRawBits().toUInt().toString(16)
    private fun hd(x: Double): String = if (x.isNaN()) "nan" else x.toRawBits().toULong().toString(16)
    private fun hu(x: UInt): String = x.toString(16)
    private fun tf(b: Boolean): String = if (b) "T" else "F"
    private fun hp(p: Point?): String = if (p == null) "nil" else "${hf(p.x)},${hf(p.y)},${hf(p.z)}"
    private fun h2(p: Point2D): String = "${hd(p.x)},${hd(p.z)}"
    private fun round3(x: Float): String {
        if (!x.isFinite()) return "odd"
        return Map3DRealGroundEngine.swiftRoundedLong(x.toDouble() * 1_000.0).toString()
    }

    private fun round3p(p: Point?): String =
        if (p == null) "nil" else "${round3(p.x)},${round3(p.y)},${round3(p.z)}"

    private fun loadSwiftStationCatalog(): List<KitStation> {
        val text = swift("Map3DStationKitCatalog.swift")
        val regex = Regex(
            """Station\(id:"([^"]+)",name:"([^"]*)",system:"([^"]+)",latitude:([^,]+),longitude:([^,]+),lines:\[([^\]]*)\],profile:\.(\w+),tier:(\d+),seed:(\d+),planned:(true|false),isLandmark:(true|false)\)""",
        )
        val byRaw = Profile.entries.associateBy { it.rawValue }
        return regex.findAll(text).map { m ->
            val rawLines = m.groupValues[6]
            val lines = if (rawLines.isEmpty()) {
                emptyList()
            } else {
                Regex(""""([^"]+)"""").findAll(rawLines).map { it.groupValues[1] }.toList()
            }
            KitStation(
                id = m.groupValues[1],
                name = m.groupValues[2],
                system = m.groupValues[3],
                latitude = m.groupValues[4].toDouble(),
                longitude = m.groupValues[5].toDouble(),
                lines = lines,
                profile = requireNotNull(byRaw[m.groupValues[7]]) { "Unknown profile ${m.groupValues[7]}" },
                tier = m.groupValues[8].toInt(),
                seed = m.groupValues[9].toUInt(),
                planned = m.groupValues[10] == "true",
                isLandmark = m.groupValues[11] == "true",
            )
        }.toList()
    }

    // region 1. Source locks, constants, single top-level object & determinism guards

    @Test
    fun swiftSourcesMatchRawAndBareSha256Locks() {
        data class Lock(val file: String, val raw: String, val bare: String)
        val locks = listOf(
            Lock(
                file = "Map3DStations.swift",
                raw = "35cd60d89e801df1a319194b2bcc080786823f3e36de03eab0d536592eb40913",
                bare = "0ab6b3bd3f8ec3fa593859d2d331d4a2d1412c49b07258865972805aa4a77ef7",
            ),
            Lock(
                file = "Map3DRealGround.swift",
                raw = "e9dbd35d12c9e71c4d268fad90eeb3fd4770b4477f5efc3967025fbab2d75eea",
                bare = "5f5642edc0d972a6d51a6e67d4e7e32daa5e791f23fc0c694707f58d5837feac",
            ),
            Lock(
                file = "Map3DRealTrains.swift",
                raw = "88e52d1c53e92b0a231cc7cb2fee8dbcf19334d6c63cdfcdc3fc29e1a3b287df",
                bare = "698a390e1ee64d19fe06f6d56aa2bfb5d480350e70c16fbcb89dc67460452681",
            ),
        )
        for (lock in locks) {
            val source = swift(lock.file)
            assertEquals("${lock.file} raw SHA-256 changed: update Kotlin port first", lock.raw, sha256(source))
            assertEquals("${lock.file} bare SHA-256 changed: update Kotlin port first", lock.bare, sha256(bare(source)))
        }
    }

    @Test
    fun constantsMatchSwiftSources() {
        val st = swift("Map3DStations.swift")
        assertTrue(st.contains("static let realReach: Double = 300"))
        assertTrue(st.contains("static let stationOutlineMargin: Float = 2.8"))
        assertTrue(st.contains("static let trackClearance: Float = 4.5"))
        assertTrue(st.contains("private static let alignedHouseTrackClearance: Float = 2.2"))
        assertEquals(300.0, Map3DStationsEngine.REAL_REACH, 0.0)
        assertEquals(2.8f, Map3DStationsEngine.STATION_OUTLINE_MARGIN, 0f)
        assertEquals(4.5f, Map3DStationsEngine.TRACK_CLEARANCE, 0f)
        assertEquals(2.2f, Map3DStationsEngine.ALIGNED_HOUSE_TRACK_CLEARANCE, 0f)
        assertEquals(0.6f, Map3DStationsEngine.canopyShare(null), 0f)
        assertEquals(0.8f, Map3DStationsEngine.canopyShare(StationExpansion.CONCOURSE), 0f)
        assertEquals(0.95f, Map3DStationsEngine.canopyShare(StationExpansion.HALL), 0f)
        assertEquals(0.25, Map3DStationsEngine.HOUSE_LOOK.floor, 0.0)
        assertEquals(0.73, Map3DStationsEngine.HOUSE_LOOK.share, 0.0)
        assertEquals(0.95, Map3DStationsEngine.HOUSE_LOOK.saturation, 0.0)

        val gr = swift("Map3DRealGround.swift")
        assertTrue(gr.contains("static let islandLift: Float = 0.0175"))
        assertTrue(gr.contains("static let sidewalkLift: Float = 0.26"))
        assertTrue(gr.contains("static let centreLineLift: Float = 0.280"))
        assertTrue(gr.contains("static let lotReach: Float = 20"))
        assertTrue(gr.contains("static let propRise: Float = 0.3"))
        assertTrue(gr.contains("static let smallestLot = 16"))
        assertTrue(gr.contains("static let joinedBend = 0.999_847_695_156_391_3"))
        assertTrue(gr.contains("static let mitredBend = 0.939_692_620_785_908_4"))
        assertTrue(gr.contains("static let mitreLimit = 2.0"))
        assertTrue(gr.contains("static let raisedStep: Double = 4"))
        assertTrue(gr.contains("static let leapRise: Float = 1"))
        assertTrue(gr.contains("static let leapFound = 0.002"))
        assertTrue(gr.contains("static let bendScales = [1, 4, 16]"))
        assertTrue(gr.contains("static let median = 1.0"))
        assertTrue(gr.contains("static let farthest = 30.0"))
        assertTrue(gr.contains("static let doubleLampReach: Float = 2.25"))
        val palette = swift("Map3DKit/Map3DPalette.swift")
        assertTrue(palette.contains("static let lampCoolWhite = Map3DColor.rgb(0xD9EDFF)"))
        assertTrue(palette.contains("static let lampSodiumPool = Map3DColor.rgb(0xFFB62B)"))
        assertTrue(palette.contains("static let lampSodiumHead = Map3DColor.rgb(0xFFA01A)"))
        val lighting = swift("Map3DStreetLighting.swift")
        assertTrue(lighting.contains("static let lampStretchBits: Int32 = ${Map3DRealGroundEngine.LAMP_STRETCH_BITS}"))
        assertTrue(lighting.contains("static let below: Float = ${LampLens.BELOW}"))
        assertTrue(lighting.contains("static let wider: Float = ${LampLens.WIDER}"))
        assertTrue(gr.contains("static let lampPoolRadius: Float = 9"))
        assertTrue(gr.contains("static let lampPoolStrength: Float = 0.55"))
        assertEquals(0.0175f, Map3DRealGroundEngine.ISLAND_LIFT, 0f)
        assertEquals(0.26f, Map3DRealGroundEngine.SIDEWALK_LIFT, 0f)
        assertEquals(0.280f, Map3DRealGroundEngine.CENTRE_LINE_LIFT, 0f)
        assertEquals(20f, Map3DRealGroundEngine.LOT_REACH, 0f)
        assertEquals(0.3f, Map3DRealGroundEngine.PROP_RISE, 0f)
        assertEquals(16, Map3DRealGroundEngine.SMALLEST_LOT)
        assertEquals(0.999_847_695_156_391_3, Map3DRealGroundEngine.JOINED_BEND, 0.0)
        assertEquals(0.939_692_620_785_908_4, Map3DRealGroundEngine.MITRED_BEND, 0.0)
        assertEquals(2.0, Map3DRealGroundEngine.MITRE_LIMIT, 0.0)
        assertEquals(4.0, Map3DRealGroundEngine.RAISED_STEP, 0.0)
        assertEquals(1f, Map3DRealGroundEngine.LEAP_RISE, 0f)
        assertEquals(0.002, Map3DRealGroundEngine.LEAP_FOUND, 0.0)
        assertEquals(listOf(1, 4, 16), Map3DRealGroundEngine.BEND_SCALES)
        assertEquals(1.0, Map3DRealGroundEngine.CARRIAGEWAY_MEDIAN, 0.0)
        assertEquals(30.0, Map3DRealGroundEngine.CARRIAGEWAY_FARTHEST, 0.0)
        assertEquals(2.25f, Map3DRealGroundEngine.DOUBLE_LAMP_REACH, 0f)
        assertEquals(9f, Map3DRealGroundEngine.LAMP_POOL_RADIUS, 0f)
        assertEquals(0.55f, Map3DRealGroundEngine.LAMP_POOL_STRENGTH, 0f)

        val rt = swift("Map3DRealTrains.swift")
        assertTrue(rt.contains("static let spacing = 8.0"))
        assertTrue(rt.contains("static let margin = 400.0"))
        assertTrue(rt.contains("static let playerClearance: Float = 16"))
        assertTrue(rt.contains("static let overlap: Float = Map3DScene.Builder.bedTop"))
        assertTrue(rt.contains("static let corridor: Float = playerClearance"))
        assertTrue(rt.contains("static let stationCorridor: Float = 32"))
        assertTrue(rt.contains("static let alongCosine: Float = 0.866"))
        assertTrue(rt.contains("static let laneReach: Float = 30"))
        assertTrue(rt.contains("static let laneSpread: Float = 12"))
        assertTrue(rt.contains("static let laneAlong: Float = 0.866"))
        assertTrue(rt.contains("static let laneStep: Float = 10"))
        assertTrue(rt.contains("static let stackAcross: Float = 1.5"))
        assertTrue(rt.contains("static let stackRise: Float = 3"))
        assertTrue(rt.contains("static let stackAlong: Float = 0.998"))
        assertTrue(rt.contains("static let tunnelDepth: Float = 3"))
        assertTrue(rt.contains("static let viaductHeight: Float = 4"))
        assertTrue(rt.contains("static let embankmentHeight: Float = 1.2"))
        assertTrue(rt.contains("static let carPitch = 0.020"))
        assertTrue(rt.contains("static let window = 4.0"))
        assertTrue(rt.contains("static let windowContext = 0.5"))
        assertTrue(rt.contains("static let cell: Float = 32"))
        assertTrue(rt.contains("static let cells = 16"))
        assertTrue(rt.contains("static let cell: Float = 48"))
        assertEquals(8.0, Map3DRealTrainsEngine.SPACING, 0.0)
        assertEquals(400.0, Map3DRealTrainsEngine.MARGIN, 0.0)
        assertEquals(16f, Map3DRealTrainsEngine.PLAYER_CLEARANCE, 0f)
        assertEquals(3.4f, Map3DRealTrainsEngine.OVERLAP, 0f)
        assertEquals(16f, Map3DRealTrainsEngine.CORRIDOR, 0f)
        assertEquals(32f, Map3DRealTrainsEngine.STATION_CORRIDOR, 0f)
        assertEquals(0.866f, Map3DRealTrainsEngine.ALONG_COSINE, 0f)
        assertEquals(30f, Map3DRealTrainsEngine.LANE_REACH, 0f)
        assertEquals(12f, Map3DRealTrainsEngine.LANE_SPREAD, 0f)
        assertEquals(0.866f, Map3DRealTrainsEngine.LANE_ALONG, 0f)
        assertEquals(10f, Map3DRealTrainsEngine.LANE_STEP, 0f)
        assertEquals(1.5f, Map3DRealTrainsEngine.STACK_ACROSS, 0f)
        assertEquals(3f, Map3DRealTrainsEngine.STACK_RISE, 0f)
        assertEquals(0.998f, Map3DRealTrainsEngine.STACK_ALONG, 0f)
        assertEquals(setOf("mrt", "tymc", "ntdlrt", "ntalrt", "sanying", "krtc", "tmrt", "vr"), Map3DRealTrainsEngine.RIGHT_HAND)
        assertEquals(3f, Map3DRealTrainsEngine.TUNNEL_DEPTH, 0f)
        assertEquals(4f, Map3DRealTrainsEngine.VIADUCT_HEIGHT, 0f)
        assertEquals(1.2f, Map3DRealTrainsEngine.EMBANKMENT_HEIGHT, 0f)
        assertEquals(0.020, Map3DRealTrainsEngine.CAR_PITCH, 0.0)
        assertEquals(0.020 - 0.6f.toDouble() / 1_000.0, Map3DRealTrainsEngine.CAR_LENGTH, 0.0)
        assertEquals(4.0, Map3DRealTrainsEngine.WINDOW, 0.0)
        assertEquals(0.5, Map3DRealTrainsEngine.WINDOW_CONTEXT, 0.0)
        assertEquals(32f, Map3DRealTrainsEngine.PLAYER_TRACK_CELL, 0f)
        assertEquals(16, Map3DRealTrainsEngine.PLAYER_TRACK_LINES_CELLS)
        assertEquals(48f, Map3DRealTrainsEngine.LAID_CELL, 0f)
        assertEquals(13, Map3DRealTrainsEngine.FIXED_CARS.size)
    }

    @Test
    fun eachEngineDeclaresSingleTopLevelObjectAndUsesJdk17DeterministicApis() {
        val engineFiles = listOf(
            "Map3DStationsEngine.kt" to "Map3DStationsEngine",
            "Map3DRealGroundEngine.kt" to "Map3DRealGroundEngine",
            "Map3DRealTrainsEngine.kt" to "Map3DRealTrainsEngine",
        )
        val topLevelDecl = Regex(
            """^(?:public |internal |private )?(?:sealed |data |enum |value |abstract )?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        val forbiddenTokens = listOf(
            "HashMap",
            "HashSet",
            "hashMapOf",
            "hashSetOf",
            "LocalDate",
            "LocalDateTime",
            "Instant",
            "java.time",
            "UUID",
            "BreakIterator",
            "Locale.",
            "System.currentTimeMillis",
            "System.nanoTime",
            "java.util.Random",
            "kotlin.random",
            "Math.sin(",
            "Math.cos(",
            "Math.tan(",
            "Math.hypot(",
            "kotlin.math.sin",
            "kotlin.math.cos",
            "kotlin.math.hypot",
        )
        val blockComment = Regex("""/\*[\s\S]*?\*/""")
        val lineComment = Regex("""//[^\n]*""")
        for ((file, expectedObject) in engineFiles) {
            val text = StringsAndWiringTestSources.source(file)
            val codeOnly = lineComment.replace(blockComment.replace(text, ""), "")
            val decls = topLevelDecl.findAll(codeOnly).map { it.groupValues[1] }.toList()
            assertEquals("$file must declare only $expectedObject at top level", listOf(expectedObject), decls)
            for (token in forbiddenTokens) {
                val stripped = when {
                    token == "HashMap" || token == "HashSet" ->
                        codeOnly.replace("LinkedHashMap", "").replace("LinkedHashSet", "")
                    token.startsWith("Math.") ->
                        codeOnly.replace("StrictMath.", "")
                    else -> codeOnly
                }
                assertFalse("$file must not reference $token", stripped.contains(token))
            }
        }
    }

    // endregion

    // region 2. Cross-language Swift 6.4.4 Golden Sweeps (G1, G2, G3)

    @Test
    fun goldenSweepG1Map3DStationsMatchesSwift644() {
        val lines = ArrayList<String>()
        val rng = Rng(0x2221_0001uL)
        val catalog = loadSwiftStationCatalog()
        assertTrue("catalog loaded", catalog.size > 500)

        val layouts = listOf(
            Layout.Surface(platforms = 1, longest = 80f),
            Layout.Surface(platforms = 1, longest = 100f),
            Layout.Surface(platforms = 2, longest = 120f),
            Layout.Elevated,
            Layout.Underground,
        )
        for (profile in Profile.entries) {
            val suitStr = layouts.joinToString("") { tf(Map3DStationsEngine.suits(profile, it)) }
            val fc = Map3DStationsEngine.farColours(profile)
            val dummy = KitStation("s", "", "game", 0.0, 0.0, emptyList(), profile, 1, 0u, planned = false, isLandmark = false)
            lines += "PROF|${profile.rawValue}|$suitStr|${tf(Map3DStationsEngine.hasHouse(profile))}|${tf(Map3DStationsEngine.isBig(dummy))}|${hu(fc.wall)}|${hu(fc.roof)}"
        }
        for (exp in listOf(null, StationExpansion.CONCOURSE, StationExpansion.HALL)) {
            lines += "CANOPY|${exp?.rawValue ?: 0}|${hf(Map3DStationsEngine.canopyShare(exp))}"
        }
        for (idRaw in longArrayOf(1L, 7L, 42L, 999L, 123_456L)) {
            for ((li, layout) in layouts.withIndex()) {
                val r = Map3DStationsEngine.recipe(StationID(idRaw), 0.0, 0.0, layout, frame = null, catalog = catalog)
                lines += "REC|$idRaw|$li|${r.id}|${r.profile.rawValue}|${r.tier}|${r.seed}"
            }
        }

        val taipeiFrame = WorldFrame.of(
            requireNotNull(GeoAnchor.create(latitude = 250_478_000L, longitude = 1_215_170_000L)),
            CatalogWorldBounds(262_144L, 262_144L),
        )
        val kaohsiungFrame = WorldFrame.of(
            requireNotNull(GeoAnchor.create(latitude = 226_314_000L, longitude = 1_203_020_000L)),
            CatalogWorldBounds(262_144L, 262_144L),
        )
        data class Probe(val tag: String, val frame: WorldFrame, val lat: Double, val lon: Double)
        val probes = listOf(
            Probe("tpe-center", taipeiFrame, 25.0478, 121.5170),
            Probe("tpe-near", taipeiFrame, 25.0485, 121.5175),
            Probe("tpe-far", taipeiFrame, 25.0550, 121.5300),
            Probe("khh-formosa", kaohsiungFrame, 22.6314, 120.3020),
            Probe("khh-cpark", kaohsiungFrame, 22.6248, 120.3011),
        )
        val realLayouts = listOf(Layout.Surface(2, 140f), Layout.Elevated, Layout.Underground)
        for (probe in probes) {
            val wp = probe.frame.worldPosition(probe.lat, probe.lon)
            for ((li, layout) in realLayouts.withIndex()) {
                val r = Map3DStationsEngine.recipe(StationID(11L), wp.x, wp.y, layout, probe.frame, catalog)
                lines += "REALREC|${probe.tag}|$li|${r.id}|${r.profile.rawValue}|${r.system}|${r.tier}|${r.seed}"
            }
        }

        val codeProfiles = listOf(Profile.BANQIAO, Profile.NANGANG, Profile.HUALIEN, Profile.TAITUNG, Profile.KEELUNG)
        for (profile in codeProfiles) {
            for (exp in listOf(null, StationExpansion.CONCOURSE, StationExpansion.HALL)) {
                val kit = StationKitBuilder()
                val st = KitStation("synth-${profile.rawValue}", "", "tra", 0.0, 0.0, emptyList(), profile, 0, 13u, planned = false, isLandmark = false)
                kit.house(st, exp)
                val b = requireNotNull(kit.bounds)
                lines += "KIT|${profile.rawValue}|${exp?.rawValue ?: 0}|${kit.triangleCount}|${round3p(b.min)}|${round3p(b.max)}"
            }
        }
        for ((len, wid, last) in listOf(Triple(8.3f, 3.5f, false), Triple(8.3f, 3.5f, true), Triple(6.5f, 7.0f, true))) {
            val kit = StationKitBuilder()
            kit.platformCanopy(len, wid, last)
            val b = requireNotNull(kit.bounds)
            lines += "PCAN|${hf(len)}|${hf(wid)}|${tf(last)}|${kit.triangleCount}|${round3p(b.min)}|${round3p(b.max)}"
        }

        for (i in 0 until 40) {
            val cx = rng.float(-200.0, 200.0)
            val cz = rng.float(-200.0, 200.0)
            val halfW = rng.float(5.0, 25.0)
            val halfD = rng.float(4.0, 18.0)
            val footprint = listOf(
                Point(cx - halfD, 0f, cz - halfW),
                Point(cx + halfD, 0f, cz - halfW),
                Point(cx + halfD, 0f, cz + halfW),
                Point(cx - halfD, 0f, cz + halfW),
            )
            val outline = StationOutline.of(footprint, Map3DStationsEngine.STATION_OUTLINE_MARGIN)
            val rx = cx + rng.float(-40.0, 40.0)
            val rz = cz + rng.float(-40.0, 40.0)
            val rw = rng.float(3.0, 15.0)
            val rd = rng.float(3.0, 15.0)
            val ring = listOf(
                Point(rx - rd, 0f, rz - rw),
                Point(rx + rd, 0f, rz - rw),
                Point(rx + rd, 0f, rz + rw),
                Point(rx - rd, 0f, rz + rw),
            )
            val p = Point(rng.float(-50.0, 50.0), 0f, rng.float(-50.0, 50.0))
            val a = Point(rng.float(-50.0, 50.0), 0f, rng.float(-50.0, 50.0))
            val b = if (i == 0) a else Point(rng.float(-50.0, 50.0), 0f, rng.float(-50.0, 50.0))
            val d = Map3DStationsEngine.distance(p, a, b)
            val cr = StationOutline.cross(footprint[0], footprint[2], ring[0], ring[2])
            lines += "OUT|$i|${hp(outline.corners[0])}|${hf(outline.minX)},${hf(outline.maxX)},${hf(outline.minZ)},${hf(outline.maxZ)}|${tf(outline.overlaps(ring))}|${tf(cr)}|${round3(d)}"
        }
        val cA = Point(0f, 0f, 0f)
        val cB = Point(10f, 0f, 0f)
        lines += "CROSSZERO|${tf(StationOutline.cross(cA, cB, Point(5f, 0f, 0f), Point(5f, 0f, 5f)))}|${tf(StationOutline.cross(cA, cB, Point(5f, 0f, 0f), Point(5f, 0f, -5f)))}"

        fun hLine(z: Float, from: Float = -60f, to: Float = 60f): List<Point> {
            val out = ArrayList<Point>()
            var x = from
            while (x <= to) {
                out.add(Point(x, Map3DStationsEngine.RAIL_LIFT, z))
                x += 20f
            }
            return out
        }
        val region = WorldRegion(-64_000.0, -64_000.0, 64_000.0, 64_000.0)
        val builder = Map3DStationsEngine.Builder(
            originX = 0.0,
            originY = 0.0,
            region = region,
            laidPlatforms = arrayListOf(
                LaidPlatform(StationID(7L), hLine(0f), offset = 3.5f, width = 3.2f, structure = TrackStructure.SURFACE),
                LaidPlatform(StationID(7L), hLine(10f), offset = -3.5f, width = 3.2f, structure = TrackStructure.SURFACE),
            ),
            trackLines = arrayListOf(
                TrackLine(hLine(0f), TrackSectionKind.SURFACE),
                TrackLine(hLine(10f), TrackSectionKind.SURFACE),
                TrackLine(hLine(-6f), TrackSectionKind.SURFACE),
                TrackLine(listOf(Point(100f, 0.85f, 0f), Point(120f, 0.85f, 0f)), TrackSectionKind.SURFACE),
            ),
        )
        builder.indexTrackOutline()
        val trackTestRings = listOf(
            "near-track" to listOf(Point(0f, 0f, 1f), Point(4f, 0f, 1f), Point(4f, 0f, 5f), Point(0f, 0f, 5f)),
            "far-clear" to listOf(Point(0f, 0f, 30f), Point(10f, 0f, 30f), Point(10f, 0f, 40f), Point(0f, 0f, 40f)),
            "dead-end-b-only" to listOf(Point(121f, 0f, -2f), Point(130f, 0f, -2f), Point(130f, 0f, 2f), Point(121f, 0f, 2f)),
            "dead-end-b-inside" to listOf(Point(115f, 0f, -10f), Point(130f, 0f, -10f), Point(130f, 0f, 10f), Point(115f, 0f, 10f)),
        )
        for ((tag, ring) in trackTestRings) {
            lines += "TRK|$tag|onTrack=${tf(builder.onTrack(ring))}|clear=${tf(builder.isClearOfOpenTrack(ring))}"
        }
        val path = requireNotNull(Path.of(hLine(0f)))
        val mid = path.at(path.length / 2f)
        for ((depth, wide) in listOf(16f to 24f, 20f to 40f, 12f to 18f)) {
            val best = builder.bestBeside(depth, wide, builder.laidPlatforms, mid)
            lines += "BESIDE|${hf(depth)}|${hf(wide)}|${hp(best.forward)}|${hp(best.back)}|${best.blocked}"
        }
        val emptyBest = builder.bestBeside(16f, 24f, emptyList(), mid, sides = listOf(-1f))
        lines += "BESIDE_EMPTY|${hp(emptyBest.forward)}|${hp(emptyBest.back)}|${emptyBest.blocked}"

        for (len in floatArrayOf(10f, 20f, 35f, 60f, 115f, 200f)) {
            for (share in floatArrayOf(0.6f, 0.8f, 0.95f)) {
                val u = Map3DStationsEngine.oldCanopyUnits(len, share)
                lines += "OLDUNIT|${hf(len)}|${hf(share)}|${hf(u.from)}|${hf(u.step)}|${u.count}|${hf(u.stretch)}"
            }
        }
        for (i in 0 until 15) {
            val samples = List(8) { rng.float(-5.0, 25.0) }
            val entry = rng.float(-5.0, 25.0)
            val f = Map3DStationsEngine.streetFooting(samples, entry)
            lines += "FOOT|$i|${hf(f.streetGround)}|${hf(f.skirtDrop)}|${hf(f.entryDrop)}"
        }

        // Generic house bounds for addStations golden check match regional station footprint.
        val genericKitHooks = object : KitHooks {
            override fun emitGenericHouse(builder: StationKitBuilder, station: KitStation, expansion: StationExpansion?, far: Boolean) {
                builder.box(7.5f, 0f, 0f, 15f, 24f, 6f, Map3DStationsEngine.COLOR_TILE_WHITE)
            }
            override fun emitStairHead(builder: StationKitBuilder) {
                builder.box(0f, 0f, 0f, 6f, 3f, 3.2f, Map3DStationsEngine.COLOR_CONCRETE)
            }
        }
        val b2 = Map3DStationsEngine.Builder(
            originX = 0.0,
            originY = 0.0,
            region = region,
            laidPlatforms = arrayListOf(
                LaidPlatform(StationID(7L), hLine(0f), offset = 3.5f, width = 3.2f, structure = TrackStructure.SURFACE),
                LaidPlatform(StationID(8L), hLine(80f), offset = 3.5f, width = 3.2f, structure = TrackStructure.ELEVATED),
            ),
            trackLines = arrayListOf(
                TrackLine(hLine(0f), TrackSectionKind.SURFACE),
                TrackLine(hLine(-5f), TrackSectionKind.SURFACE),
                TrackLine(hLine(80f), TrackSectionKind.VIADUCT),
            ),
            hooks = object : SceneHooks {
                override val kitHooks: KitHooks = genericKitHooks
            },
        )
        val takenCells = b2.addStations(Snapshot(), frame = null)
        val sortedCells = takenCells.sorted().joinToString(";") { "${it.column},${it.row}" }
        val sortedOutlineOnly = b2.state.outlineOnlyCells.sorted().joinToString(";") { "${it.column},${it.row}" }
        val sysStr = b2.state.stationSystems.entries.sortedBy { it.key }.joinToString(",") { "${it.key.rawValue}:${it.value}" }
        lines += "ADDST|cells=[$sortedCells]|only=[$sortedOutlineOnly]|fronts=${b2.state.stationFronts.size}|outlines=${b2.state.stationOutlines.size}|exitLights=${b2.state.exitLights.size}|systems=$sysStr"

        assertEquals("G1 line count", G1_EXPECTED_COUNT, lines.size)
        assertEquals("G1 SHA-256", G1_EXPECTED_SHA, sha256(lines.joinToString("\n")))
    }

    @Test
    fun goldenSweepG2Map3DRealGroundMatchesSwift644() {
        val lines = ArrayList<String>()
        val rng = Rng(0x2221_0002uL)

        for (c in Cover.entries) {
            lines += "COV|${c.rawValue}|${hf(Map3DRealGroundEngine.lift(c))}|${hu(Map3DRealGroundEngine.coverColor(c))}"
        }
        for (r in RoadKind.entries) {
            val roadNoRamp = Road(r, isRamp = false, points = emptyList(), bounds = Bounds(0.0, 0.0, 0.0, 0.0))
            val roadRamp = Road(r, isRamp = true, points = emptyList(), bounds = Bounds(0.0, 0.0, 0.0, 0.0))
            val rules = Map3DRealGroundEngine.propRules(r).joinToString(";") {
                val propName = when (it.prop) {
                    PropKind.TREE -> "tree"
                    PropKind.LAMP -> "lamp"
                    PropKind.POLE -> "pole"
                }
                "$propName:${hd(it.spacing)}:${tf(it.bothSides)}:${hd(it.offset(r.width(ramp = false).toDouble()))}"
            }
            lines += "RD|${r.rawValue}|${hf(Map3DRealGroundEngine.lift(r))}|${hf(Map3DRealGroundEngine.sidewalk(r))}|${tf(Map3DRealGroundEngine.hasCentreLine(roadNoRamp))}|${tf(Map3DRealGroundEngine.hasCentreLine(roadRamp))}|${hu(Map3DRealGroundEngine.roadColor(r))}|[$rules]"
        }
        lines += "GREENS|" + Map3DRealGroundEngine.PROP_GREENS.joinToString(",") { hu(it) }
        for (i in 0 until 30) {
            val x = rng.next().toInt()
            val y = rng.next().toInt()
            val salt = i - 5
            lines += "RND|$i|${hf(Map3DRealGroundEngine.map3DRandom(x, y, salt))}"
        }
        val bendCases = listOf(
            Triple(0f, 0.009f, 0f),
            Triple(0f, 0.01f, 0f),
            Triple(0f, 0.011f, 0f),
            Triple(1f, 1.5f, 2f),
            Triple(1f, 1.52f, 2f),
            Triple(Float.NaN, 0f, 0f),
        )
        for ((a, b, c) in bendCases) {
            lines += "BEND|${hf(a)}|${hf(b)}|${hf(c)}|${tf(Map3DRealGroundEngine.bends(listOf(a, b, c)))}"
        }
        fun jpName(k: JapanPoleKind): String = when (k) {
            JapanPoleKind.POLE -> "jp-pole"
            JapanPoleKind.POLE_TRANSFORMER -> "jp-pole-transformer"
            JapanPoleKind.POLE_TRANSFORMERS -> "jp-pole-transformers"
            JapanPoleKind.POLE_PLAIN -> "jp-pole-plain"
            JapanPoleKind.POLE_LAMP -> "jp-pole-lamp"
        }
        fun spName(s: NatureTreeSpecies?): String = when (s) {
            null -> "nil"
            NatureTreeSpecies.SAKURA -> "prop-tree-sakura"
            NatureTreeSpecies.ICHO -> "prop-tree-icho"
            NatureTreeSpecies.BROADLEAF -> "prop-tree-broadleaf"
            NatureTreeSpecies.SPRUCE -> "prop-tree-spruce"
            NatureTreeSpecies.CYPRESS -> "prop-tree-cypress"
            NatureTreeSpecies.PALM -> "prop-tree-palm"
        }
        for (i in 0 until 20) {
            val r = i.toFloat() / 20f
            val jp = jpName(Map3DRealGroundEngine.japanPole(r))
            val spTw = spName(Map3DRealGroundEngine.streetTreeSpecies(StreetRegion.TAIWAN, snow = false, random = r))
            val spJp = spName(Map3DRealGroundEngine.streetTreeSpecies(StreetRegion.JAPAN, snow = false, random = r))
            val spFi = spName(Map3DRealGroundEngine.streetTreeSpecies(StreetRegion.FINLAND, snow = false, random = r))
            val sc = Map3DRealGroundEngine.treeScale(r, sized = true, otherwise = 1f)
            lines += "NAT|$i|$jp|$spTw|$spJp|$spFi|${hf(sc)}"
        }

        val bounds = Bounds(-50.0, -40.0, 80.0, 70.0)
        for (i in 0 until 30) {
            val a = Point2D(rng.double(-100.0, 120.0), rng.double(-90.0, 110.0))
            val b = Point2D(rng.double(-100.0, 120.0), rng.double(-90.0, 110.0))
            val seg = Map3DRealGroundEngine.clipSegment(a, b, bounds)
            lines += "CSEG|$i|" + (seg?.let { "${h2(it.first)}|${h2(it.second)}" } ?: "nil")
        }
        val boundaryCases = listOf(
            Triple("on-minX", Point2D(-50.0, 0.0), Point2D(-50.0, 20.0)),
            Triple("corner", Point2D(-60.0, -50.0), Point2D(-50.0, -40.0)),
            Triple("outside", Point2D(-60.0, 0.0), Point2D(-55.0, 10.0)),
        )
        for ((tag, a, b) in boundaryCases) {
            val seg = Map3DRealGroundEngine.clipSegment(a, b, bounds)
            lines += "CSEGX|$tag|" + (seg?.let { "${h2(it.first)}|${h2(it.second)}" } ?: "nil")
        }

        val polyOuter = listOf(Point2D(-20.0, -10.0), Point2D(130.0, -10.0), Point2D(140.0, 50.0), Point2D(90.0, 120.0), Point2D(-10.0, 110.0))
        val polyHole = listOf(Point2D(20.0, 20.0), Point2D(50.0, 20.0), Point2D(50.0, 50.0), Point2D(20.0, 50.0))
        lines += "AREA|${hd(Map3DRealGroundEngine.area(polyOuter))}|${hd(Map3DRealGroundEngine.area(polyHole))}"
        val cz = Map3DRealGroundEngine.clipRingsZ(listOf(polyOuter, polyHole), 0.0, 64.0)
        val cx = Map3DRealGroundEngine.clipRingsX(cz, 0.0, 64.0)
        val cd1 = Map3DRealGroundEngine.clipRingsDiagonal(cx, 0.0, 0.0, 1.0)
        val cd2 = Map3DRealGroundEngine.clipRingsDiagonal(cx, 0.0, 0.0, -1.0)
        lines += "CLIP|cz=${cz.map { it.size }}|cx=${cx.map { it.size }}|cd1=${cd1.map { it.size }}|cd2=${cd2.map { it.size }}"
        val ear = Earcut.triangulate(listOf(polyOuter, polyHole))
        lines += "EAR|${ear.size}|" + ear.joinToString(",")

        val quadConv = listOf(Point2D(0.0, 0.0), Point2D(10.0, 0.0), Point2D(10.0, 10.0), Point2D(0.0, 10.0))
        val quadConc = listOf(Point2D(0.0, 0.0), Point2D(10.0, 0.0), Point2D(2.0, 2.0), Point2D(0.0, 10.0))
        lines += "QUAD|${tf(Map3DRealGroundEngine.isConvexQuad(quadConv))}|${tf(Map3DRealGroundEngine.isConvexQuad(quadConc))}"

        val b = Map3DRealGroundEngine.Builder(originX = 1_024.0, originY = -512.0)
        for (idx in intArrayOf(-2, 0, 1, 5)) {
            lines += "GRID|$idx|${hd(b.gridLine(idx, b.originX))}|${b.gridCell(idx.toDouble() * 37.5 - 20.0, b.originY)}"
        }
        for (diag in booleanArrayOf(true, false)) {
            val sp = b.splits(Point2D(-20.0, -15.0), Point2D(150.0, 110.0), diagonals = diag)
            lines += "SPL|${tf(diag)}|${sp.size}|" + sp.joinToString(",") { hd(it) }
        }
        val mrg = b.merged(listOf(0.0, 0.25, 0.5, 1.0), listOf(0.5 + 5e-10, 0.75, 0.25 - 1e-10))
        lines += "MRG|${mrg.size}|" + mrg.joinToString(",") { hd(it) }

        val takenArea = LinkedHashSet<ChunkKey>()
        val bigBounds = Bounds(-200.0, -200.0, 200.0, 200.0)
        val waterOuter = listOf(Point2D(10.0, 10.0), Point2D(150.0, 10.0), Point2D(150.0, 140.0), Point2D(10.0, 140.0))
        val waterHole = listOf(Point2D(40.0, 40.0), Point2D(75.0, 40.0), Point2D(75.0, 75.0), Point2D(40.0, 75.0))
        b.addArea(Area(Cover.WATER, listOf(waterOuter, waterHole), bigBounds, isLake = true), taken = takenArea)
        b.addArea(Area(Cover.WOOD, listOf(listOf(Point2D(-80.0, -80.0), Point2D(-5.0, -80.0), Point2D(-5.0, -5.0), Point2D(-80.0, -5.0))), bigBounds), taken = takenArea)
        val waterTriCount = b.meshes.sumOf { it.triangles.size / 3 }
        val lakeCovStr = b.state.lakeCoverage.entries.sortedBy { it.key }.joinToString(";") { "${it.key.column},${it.key.row}:${hd(it.value)}" }
        lines += "ADDAREA|tris=$waterTriCount|taken=${takenArea.sorted().joinToString(";") { "${it.column},${it.row}" }}|lake=$lakeCovStr"
        for (i in 0 until 25) {
            val pt = Point(rng.float(-90.0, 160.0), 0f, rng.float(-90.0, 150.0))
            lines += "INW|$i|${tf(b.isOverWater(pt))}|${tf(b.isInside(pt, b.state.woodCells))}"
        }

        val bStrip = Map3DRealGroundEngine.Builder(originX = 0.0, originY = 0.0)
        val takenStrip = LinkedHashSet<ChunkKey>()
        val stripPts = listOf(
            Point2D(0.0, 0.0),
            Point2D(50.0, 0.0),
            Point2D(100.0, 0.4),
            Point2D(140.0, 12.0),
            Point2D(140.0, 60.0),
            Point2D(130.0, 20.0),
        )
        bStrip.addStrip(stripPts, bigBounds, 8f, Map3DRealGroundEngine.lift(RoadKind.SECONDARY), Map3DRealGroundEngine.roadColor(RoadKind.SECONDARY), taken = takenStrip)
        val stripTris = bStrip.meshes.sumOf { it.triangles.size / 3 }
        lines += "STRIP|tris=$stripTris|taken=${takenStrip.sorted().joinToString(";") { "${it.column},${it.row}" }}"

        val bRoom = Map3DRealGroundEngine.Builder(originX = 0.0, originY = 0.0)
        bRoom.state.roadLines.add(listOf(Point(0f, 0f, 10f), Point(200f, 0f, 10f)) to 6.5f)
        bRoom.state.roadLines.add(listOf(Point(30f, 0f, -20f), Point(30f, 0f, 200f)) to 5.5f)
        bRoom.state.roadLines.add(listOf(Point(80f, 0f, 0f), Point(140f, 0f, 130f)) to 7.0f)
        val roomCells = linkedSetOf(
            ChunkKey(0, 0), ChunkKey(1, 0), ChunkKey(2, 0),
            ChunkKey(0, 1), ChunkKey(1, 1), ChunkKey(2, 1),
        )
        val piecesByCell = bRoom.roadPieces(roomCells)
        for (cell in roomCells.sorted()) {
            val pcs = piecesByCell[cell].orEmpty()
            for (side in intArrayOf(20, 48, 64)) {
                val room = bRoom.roomBesideRoads(cell.column, cell.row, side, pcs)
                lines += "ROOM|${cell.column},${cell.row}|$side|${pcs.size}|" + (room?.let { "${hd(it.x)},${hd(it.y)},${it.side}" } ?: "nil")
            }
        }

        val divRoads = listOf(
            Road(RoadKind.PRIMARY, isRamp = false, listOf(Point2D(0.0, 0.0), Point2D(120.0, 0.0)), bigBounds, oneway = true),
            Road(RoadKind.PRIMARY, isRamp = false, listOf(Point2D(120.0, 14.0), Point2D(0.0, 14.0)), bigBounds, oneway = true),
            Road(RoadKind.SECONDARY, isRamp = false, listOf(Point2D(60.0, -40.0), Point2D(60.0, 0.0), Point2D(60.0, 50.0)), bigBounds, oneway = false),
        )
        val ways = Map3DRealGroundEngine.carriageways(divRoads)
        val gap1 = ways.gap(Point2D(20.0, 0.0), Point2D(1.0, 0.0), Point2D(0.0, 1.0), 4.5)
        val gap2 = ways.gap(Point2D(20.0, 0.0), Point2D(1.0, 0.0), Point2D(0.0, -1.0), 4.5)
        val juncs = Map3DRealGroundEngine.junctions(divRoads)
        val juncPoints = juncs.values.flatten().sortedWith(compareBy<Point2D>({ it.x }, { it.z })).joinToString(";") { h2(it) }
        lines += "CARR|${gap1?.let { hd(it) } ?: "nil"}|${gap2?.let { hd(it) } ?: "nil"}|juncs=[$juncPoints]"

        assertEquals("G2 line count", G2_EXPECTED_COUNT, lines.size)
        assertEquals("G2 SHA-256", G2_EXPECTED_SHA, sha256(lines.joinToString("\n")))
    }

    /**
     * Decision 2313: Swift 6.4.3, unmodified `Map3DLampLight`, `Map3DStreetRegion.sodiumShare(_:)` and
     * `lampLight(_:at:)`, and `Map3DLampLens`' two faces and their corners (IEEE-754 hex bits).
     */
    @Test
    fun goldenSweepG4RegionalStreetLightsMatchesSwift643() {
        val lines = ArrayList<String>()
        for (light in LampLight.entries) lines += "LIGHT|${light.kelvin}|${hu(light.colour)}|${hu(light.head)}"
        val rng = Rng(0x2313_0001uL)
        val places = List(200) { (rng.next().toInt() shr 12) to (rng.next().toInt() shr 12) }
        for (region in listOf(StreetRegion.TAIWAN, StreetRegion.HONG_KONG, StreetRegion.FINLAND, StreetRegion.JAPAN)) {
            for (kind in RoadKind.entries) {
                lines += "SODIUM|$region|${kind.rawValue}|${region.mainLampLight.kelvin}|${hf(region.sodiumShare(kind))}|" +
                    places.joinToString("") { (x, z) -> LampLight.entries.indexOf(region.lampLight(kind, x, z)).toString() }
            }
        }
        for ((name, lens) in listOf("street" to STREET_LENS, "japan" to JAPAN_POLE_LENS)) {
            for (forward in listOf(Point(1f, 0f, 0f), Point(0f, 0f, -1f), Point(0.6f, 0f, 0.8f))) {
                val instance = Map3DRealGroundEngine.PropInstance.prop(0, Point(10f, 1f, 20f), forward, 1f, LampLight.SODIUM.head)
                lines += "LENS|$name|" + lens.corners(instance).joinToString(";") { hp(it) }
            }
        }
        assertEquals("G4 line count", 37, lines.size)
        assertEquals("G4 SHA-256", "94d9047c157c9f984fa3b8bbaa56cbbecab17848ba11ffcd5b7dcdf38a4fea1f", sha256(lines.joinToString("\n")))
    }

    /** Decision 2450: the forest railway's main line runs the DL-38 and, odd-numbered, Evi; its short lines the DL-38 alone. */
    @Test
    fun theForestRailwaysMainLineRunsBothItsTrains() {
        val source = swift("Map3DRealTrainsTaiwan.swift")
        assertTrue(source.contains("let main = id == \"AFR_MAIN\" || id == \"AFR_ALISHAN\""))
        assertTrue(source.contains("return Formation(key: \"ALISHAN\", cars: 6, alternate: main ? Map3DAlishanEvi.key : nil)"))
        assertTrue(swift("Map3DAlishanEvi.swift").contains("public static let key = \"alishanEvi\""))
        for ((id, odd) in listOf("AFR_MAIN" to "alishanEvi", "AFR_ALISHAN" to "alishanEvi", "AFR_SHENMU" to "ALISHAN", "AFR_ZHUSHAN" to "ALISHAN")) {
            val line = Map3DRealTrainsEngine.formation("afr", id, "")
            for (number in 0..7) {
                val train = Map3DRealTrainsEngine.formation(line, "afr", number)
                assertEquals("$id $number", if (number % 2 == 0) "ALISHAN" else odd, train.key)
                assertEquals("$id $number", 6, train.cars)
            }
        }
    }

    @Test
    fun goldenSweepG3Map3DRealTrainsMatchesSwift644() {
        val lines = ArrayList<String>()
        val rng = Rng(0x2221_0003uL)

        val sysLines = listOf(
            Triple("thsr", "THSR", "高鐵"), Triple("thsr_sched", "THSR", "高鐵"),
            Triple("tra", "WL", "縱貫線"), Triple("tra", "PX", "平溪線"), Triple("tra", "SA", "深澳線"), Triple("tra", "JJ", "集集線"), Triple("tra", "NW", "內灣線"),
            Triple("trtc", "BR", "文湖線"), Triple("trtc", "Y", "環狀線"), Triple("trtc", "R_XBT", "新北投"), Triple("trtc", "G_XBT", "小碧潭"),
            Triple("trtc", "BL", "板南線"), Triple("trtc", "R", "淡水信義"), Triple("trtc", "G", "松山新店"), Triple("trtc", "O", "中和新蘆"),
            Triple("krtc", "C", "環狀輕軌"), Triple("krtc", "R", "紅線"), Triple("tymc", "A", "機捷"), Triple("tmrt", "G", "綠線"),
            Triple("sanying", "LB", "三鶯線"), Triple("ntdlrt", "V", "淡海輕軌"), Triple("ntalrt", "K", "安坑輕軌"), Triple("afr", "AFR", "阿里山"),
            Triple("hkmtr", "AEL", ""), Triple("hkmtr", "TCL", ""), Triple("hkmtr", "TWL", ""), Triple("hkmtr", "TML", ""),
            Triple("hkmtr", "EAL", ""), Triple("hkmtr", "EAL_LMC", ""), Triple("hkmtr", "SIL", ""), Triple("hkmtr", "DRL", ""), Triple("hkmtr", "OTHER", ""),
            Triple("fksubway", "K", ""), Triple("fksubway", "H", ""), Triple("fksubway", "N", ""), Triple("fksubway", "X", ""),
            Triple("kyushushinkansen", "NK", ""), Triple("kyushushinkansen", "THROUGH", ""), Triple("kyushushinkansen", "KS", ""),
            Triple("jrkyushu", "HH", ""), Triple("jrkyushu", "NS", ""), Triple("jrkyushu", "NP", ""), Triple("jrkyushu", "RK", ""),
            Triple("sanyoshinkansen", "SYK", ""), Triple("sanyoshinkansen", "SY", ""), Triple("sanyoshinkansen", "OTHER", ""),
            Triple("tokaidoshinkansen", "TK", ""), Triple("kumamotocity", "A", ""), Triple("nagasakitram", "1", ""), Triple("kagoshimatram", "1", ""),
            Triple("kitakyushumonorail", "M", ""),
            Triple("jrwest", "A", ""), Triple("jrwest", "O", ""), Triple("jrwest", "HRK", ""), Triple("jrwest", "G", ""), Triple("jrwest", "Z", ""),
            Triple("hanshin", "HS", ""), Triple("hanshin", "HSN", ""), Triple("kintetsu", "A", ""), Triple("kintetsu", "B", ""),
            Triple("keihan", "KH", ""), Triple("keihan", "KHN", ""), Triple("nankai", "NK", ""), Triple("nankai", "NKA", ""),
            Triple("hankyu", "HK", ""), Triple("hankyu", "HKKB", ""), Triple("hankyu", "HKTB", ""),
            Triple("osakametro", "M", ""), Triple("osakametro", "C", ""), Triple("osakametro", "K", ""), Triple("osakametro", "T", ""), Triple("osakametro", "Y", ""), Triple("osakametro", "S", ""),
            Triple("kyotosubway", "K", ""), Triple("kyotosubway", "T", ""), Triple("kitaosaka", "NB", ""),
            Triple("vr", "IC", ""), Triple("unknown", "X", ""),
        )
        for ((sys, id, name) in sysLines) {
            val f = Map3DRealTrainsEngine.formation(sys, id, name)
            lines += "FORM|$sys|$id|${f.key}|${f.cars}|${f.alternate ?: "nil"}|${f.runs.size}|${tf(f.runsFollowTrainNumber)}"
            for (num in intArrayOf(0, 1, 2, 4, 6, 8, 11, 12, 15, 19)) {
                val r = Map3DRealTrainsEngine.formation(f, sys, num)
                lines += "FNUM|$sys|$id|$num|${r.key}|${r.cars}"
            }
        }

        val traBase = Map3DRealTrainsEngine.formation("tra", "WL", "縱貫線")
        val traPlaces = listOf("普通車(專)#5898", "自強(3000)#101", "110K#102", "110M#103", "自強(太,1000)#201", "自強(普,2000)#202", "自強(PP)#105", "自強(D31)#301", "莒光#501", "普通車#601", "區間#1123", "區間#1124")
        for (p in traPlaces) {
            val u = Map3DRealTrainsEngine.formation(traBase, "tra", p)
            val l = Map3DRealTrainsEngine.formation(traBase, "tra", p, locked = setOf("pushPullE1000"))
            lines += "TRA|$p|${u.key}:${u.cars}|${l.key}:${l.cars}"
        }
        val tymcBase = Map3DRealTrainsEngine.formation("tymc", "A", "機捷")
        for (p in listOf("0", "E1", "-E2", "3")) {
            val f = Map3DRealTrainsEngine.formation(tymcBase, "tymc", p)
            lines += "TYMC|$p|${f.key}:${f.cars}"
        }
        val vrBase = Map3DRealTrainsEngine.formation("vr", "IC", "VR")
        for (t in listOf("PYO 265", "PYO 267", "PYO 274", "IC 24", "IC 27", "IC 29", "S 30", "MUS 1")) {
            val f = Map3DRealTrainsEngine.formation(vrBase, "vr", "0", train = t)
            lines += "VR|$t|${f.key}:${f.cars}"
        }

        for (carsCount in intArrayOf(1, 2, 4, 8, 12)) {
            val (cs, len) = Map3DRealTrainsEngine.cars(Formation("emu800", carsCount), hasModels = false, models = null)
            lines += "CARS|$carsCount|${cs.size}|${hd(len)}|${hd(cs.first().start)}|${hd(cs.first().length)}|${hd(cs.last().start)}"
        }

        val km = listOf(0.0, 0.5, 1.0, 1.5, 2.0, 2.5)
        val lane0 = km.map { Point((it * 1000.0).toFloat(), 1.0f, -2.0f) }
        val lane1 = km.map { Point((it * 1000.0).toFloat(), 1.0f, 2.0f) }
        val routePts = listOf(null, Point(1000f, 1.0f, -6.0f), Point(1500f, 1.0f, -6.0f), Point(2000f, 1.0f, -6.0f))
        val route = Route(1, routePts, listOf(false, true, true, true), listOf(false, false, true, false))
        val track = Track(
            km = km,
            lanes = listOf(lane0, lane1),
            shown = listOf(listOf(false, true, true, true, false, false), listOf(true, true, false, true, true, false)),
            routes = mapOf(3 to route),
            tunnels = listOf(listOf(false, false, false, true, true, false), listOf(false, false, true, true, false, false)),
        )
        lines += "TRKMETA|${tf(track.hasTunnels)}|${track.shownKm?.let { "${hd(it.start)}..${hd(it.endInclusive)}" } ?: "nil"}"
        for (i in 0 until 25) {
            val qkm = rng.double(-0.2, 2.7)
            val way = if (i % 2 == 0) 1.0 else -1.0
            val rt: Int? = if (i % 3 == 0) 3 else null
            val pt = track.point(qkm, way, rt)
            val tun = track.isInTunnel(qkm, way, rt)
            lines += "TRKQ|$i|${hp(pt)}|${tf(tun)}"
        }

        val edgeLines = listOf(
            listOf(Point(0f, 0f, 0f), Point(100f, 0f, 0f), Point(200f, 0f, 20f)),
            listOf(Point(50f, 0f, -50f), Point(50f, 0f, 80f)),
            listOf(Point(-300f, 0f, 400f), Point(-200f, 0f, 400f)),
        )
        val eager = PlayerTrack.of(edgeLines)
        val lazyPT = PlayerTrack.lazy(edgeLines.map { PlayerTrack.Box.of(it) }) { edgeLines[it] }
        for (i in 0 until 30) {
            val p = Point(rng.float(-350.0, 250.0), 0f, rng.float(-70.0, 450.0))
            val dx = rng.float(-10.0, 10.0)
            val dz = rng.float(-10.0, 10.0)
            val reach = rng.float(2.0, 30.0)
            lines += "PT|$i|${tf(eager.isNear(p, reach))}|${tf(lazyPT.isNear(p, reach))}|${tf(eager.runsAlong(p, dx, dz, reach))}|${tf(lazyPT.runsAlong(p, dx, dz, reach))}"
        }

        val laid = Laid()
        laid.add(Laid.Segment(Point(0f, 1f, -2f), Point(100f, 1f, -2f), shown = true, track = 1, from = 0f, to = 10f, isService = false, isTunnel = false), "tra_sched")
        laid.add(Laid.Segment(Point(0f, 1f, 2f), Point(100f, 1f, 2f), shown = true, track = 2, from = 0f, to = 10f, isService = false, isTunnel = false), "tra_sched")
        laid.add(Laid.Segment(Point(0f, 1f, 8f), Point(100f, 1f, 8f), shown = true, track = 3, from = 0f, to = 10f, isService = true, isTunnel = false), "tra_sched")
        laid.add(Laid.Segment(Point(0f, 1f, -2f), Point(100f, 1f, -2f), shown = true, track = 1, from = 0f, to = 10f, isService = false, isTunnel = false), "mrt")
        laid.add(Laid.Segment(Point(0f, 1f, 2f), Point(100f, 1f, 2f), shown = true, track = 2, from = 0f, to = 10f, isService = false, isTunnel = true), "mrt")
        for (sys in listOf("tra_sched", "mrt")) {
            val ls = requireNotNull(laid.lanes(Point(50f, 0f, 0f), Point(1f, 0f, 0f), sys))
            lines += "LANES|$sys|${hp(ls[0].point)}:${tf(ls[0].shown)}:${tf(ls[0].isTunnel)}|${hp(ls[1].point)}:${tf(ls[1].shown)}:${tf(ls[1].isTunnel)}"
        }
        val rp = laid.routePoint(Point(50f, 0f, 7f), "tra_sched", mapOf(3 to listOf(2f..8f)))
        lines += "RPT|" + (rp?.let { "${hp(it.point)}:${tf(it.shown)}:${tf(it.isTunnel)}" } ?: "nil")

        val alongSamples = List(40) { it.toDouble() * 23.0 }
        val keptIdx = (0 until 40).filter { it % 2 == 0 || it == 39 }
        val pcs = Map3DRealTrainsEngine.pieces(keptIdx, alongSamples)
        lines += "PCS|${pcs.size}|" + pcs.joinToString(";") { it.joinToString(",") }

        val frame = WorldFrame.of(
            requireNotNull(GeoAnchor.create(latitude = 250_000_000L, longitude = 1_215_000_000L)),
            CatalogWorldBounds(262_144L, 262_144L),
        )
        val shapeCoords = List(21) { i -> Coordinate(25.0, 121.45 + i.toDouble() * 0.005) }
        val shape = requireNotNull(RealLineShape.of(shapeCoords))
        val opLine = OperationLine(
            id = "WL",
            name = "縱貫線",
            peakHeadwaySec = 600,
            offpeakHeadwaySec = 600,
            stations = listOf(
                OperationStation("A", 25.0, 121.45),
                OperationStation("B", 25.0, 121.55),
            ),
            segmentRunSec = listOf(900),
            shape = shapeCoords,
        )
        val run = requireNotNull(
            RealTrainRun.of(
                listOf(
                    RealTrainRun.Stop(0.0, 3600, 3600),
                    RealTrainRun.Stop(shape.lengthKm, 4500, 4500),
                ),
            ),
        )
        val trafficLine = RealTrainTraffic.Line(
            system = "tra",
            line = opLine,
            color = RGB(0x00, 0x57, 0x92),
            shape = shape,
            stationKm = listOf(0.0, shape.lengthKm),
            ringKm = null,
            schedule = RealTrainTraffic.Schedule.Daily(RealTrainTraffic.Runs.numbered(listOf(run), listOf("101"))),
        )
        val region = WorldRegion(100_000.0, 100_000.0, 162_144.0, 162_144.0)
        val stList = Map3DRealTrainsEngine.stretches(trafficLine, frame, region)
        lines += "STR|${stList.size}|" + stList.joinToString(";") { "${it.points.size}:${hd(it.core.start)}..${hd(it.core.endInclusive)}" }

        val builder = Map3DRealTrainsEngine.Builder(131_072.0, 131_072.0, region)
        val firstStretch = stList.firstOrNull()
        val rt = if (firstStretch != null) builder.realTrack(firstStretch, "tra_sched", PlayerTrack.of(emptyList())) else null
        if (rt != null) {
            lines += "RTRK|${rt.km.size}|${tf(rt.hasTunnels)}|${hp(rt.lanes[0].firstOrNull())}|${hp(rt.lanes[0].lastOrNull())}|cells=${builder.state.realTrackCells.size}|surf=${builder.state.realSurfaceLines.size}"
        }

        val sight = requireNotNull(Sight.of(Point(0f, 100f, 0f), Point(0f, 0f, -500f)))
        val sightCases = listOf(
            Triple("near", Point(0f, 0f, -200f), 160f),
            Triple("far-front", Point(0f, 0f, -6000f), 160f),
            Triple("far-behind", Point(0f, 0f, 9000f), 160f),
            Triple("far-side", Point(8000f, 0f, -1000f), 160f),
        )
        for ((tag, pt, len) in sightCases) {
            lines += "SIGHT|$tag|${tf(sight.mayShow(pt, len))}"
        }
        for (frontKm in doubleArrayOf(0.990, 0.998, 1.005, 1.015, 1.030)) {
            val imm = Map3DRealTrainsEngine.carTunnelImmersion(frontKm, frontKm - 0.020, 1.0, 2.0, isRing = false) { it in 1.0..1.5 }
            lines += "IMM|${hd(frontKm)}|${hf(imm)}"
        }

        assertEquals("G3 line count", G3_EXPECTED_COUNT, lines.size)
        assertEquals("G3 SHA-256", G3_EXPECTED_SHA, sha256(lines.joinToString("\n")))
    }

    // region Decision 2418: a line's two tracks one over the other
    //
    // The same tracks, cases and golden lines as Swift's `Map3DRealTrainsStackedTests`.

    /** Tracks numbered from 1, each a line of points the way it is drawn. */
    private fun stackLaid(tracks: List<List<Point>>, system: String = "mrt", tunnel: Boolean = false): Laid {
        val laid = Laid()
        tracks.forEachIndexed { index, track ->
            for (i in 1 until track.size) {
                laid.add(Laid.Segment(track[i - 1], track[i], shown = !tunnel, track = index + 1, isTunnel = tunnel), system)
            }
        }
        return laid
    }

    /** The rails each way at every `xs` along the x axis, one after another. */
    private fun stackWalk(laid: Laid, xs: List<Float>, system: String = "mrt", way: Float = 1f): List<List<RouteSample>?> {
        var previous: List<Point?> = listOf(null, null)
        return xs.map { x ->
            val lanes = laid.lanes(Point(x, 0f, 0f), Point(way, 0f, 0f), system, previous)
            previous = listOf(lanes?.get(0)?.point, lanes?.get(1)?.point)
            lanes
        }
    }

    /** The same, each on its own. */
    private fun stackAlone(laid: Laid, xs: List<Float>): List<List<RouteSample>?> = xs.flatMap { stackWalk(laid, listOf(it)) }

    private fun heights(lanes: List<RouteSample>?): List<Float>? = lanes?.map { it.point.y }

    private val every8: List<Float> = List(26) { it * 8f }

    private val decks = listOf(
        listOf(Point(0f, 8f, -0.3f), Point(96f, 8f, -0.3f)), listOf(Point(96f, 8f, -0.3f), Point(200f, 8f, -0.3f)),
        listOf(Point(200f, 15f, 0.5f), Point(100f, 15f, 0.5f)), listOf(Point(100f, 15f, 0.5f), Point(0f, 15f, 0.5f)),
    )
    private val bend = listOf(
        listOf(Point(0f, 8f, 0f), Point(200f, 8f, 0f)),
        listOf(Point(200f, 15f, 0.5f), Point(104f, 15f, 0.5f), Point(96f, 15f, -0.6f), Point(0f, 15f, -0.6f)),
    )
    private val crossing = listOf(
        listOf(Point(0f, 8f, 0.2f), Point(200f, 8f, 0.2f)), listOf(Point(200f, 15f, -36.4f), Point(0f, 15f, 36.4f)),
    )

    @Test
    fun stackedDecksKeepEachWayToItsOwnAcrossJointsAndBends() {
        for (system in listOf("mrt", "tra_sched")) {
            val laid = stackLaid(decks, system)
            for (lanes in stackWalk(laid, every8, system)) assertEquals(system, listOf(8f, 15f), heights(lanes))
            for (lanes in stackWalk(laid, every8.reversed(), system, way = -1f)) assertEquals(system, listOf(15f, 8f), heights(lanes))
        }
        for (step in 0..80) {
            val x = 80f + step * 0.5f
            assertEquals("$x", listOf(8f, 15f), heights(stackAlone(stackLaid(decks), listOf(x))[0]))
        }
        for (lanes in stackWalk(stackLaid(bend), every8.map { it + 4f }.filter { it < 200f })) assertEquals(listOf(8f, 15f), heights(lanes))
        assertEquals(listOf(8f, 8f), heights(stackAlone(stackLaid(bend), listOf(100f))[0]))
        val tunnels = listOf(listOf(Point(0f, -16f, 0f), Point(200f, -16f, 0f)), listOf(Point(200f, -19.1f, 1.3f), Point(0f, -19.1f, 1.3f)))
        for (lanes in stackWalk(stackLaid(tunnels, tunnel = true), every8)) {
            assertEquals(listOf(-16f, -19.1f), heights(lanes))
            assertEquals(listOf(false, false), lanes?.map { it.shown })
            assertEquals(listOf(true, true), lanes?.map { it.isTunnel })
        }
    }

    @Test
    fun whatIsNoStackRunsAsItDid() {
        val lower = listOf(Point(0f, 8f, 0.2f), Point(200f, 8f, 0.2f))
        fun over(rise: Float, across: Float = 0.8f, from: Float = 200f, to: Float = 0f): List<Point> =
            listOf(Point(from, 8f + rise, across), Point(to, 8f + rise, across))
        for ((name, other) in listOf("drawn the same way" to over(7f, from = 0f, to = 200f), "3 m over" to over(3f), "level" to over(0f))) {
            for (lanes in stackWalk(stackLaid(listOf(lower, other)), every8)) assertEquals(name, listOf(8f, 8f), heights(lanes))
        }
        val ended = stackWalk(stackLaid(listOf(lower, over(7f, from = 200f, to = 100f))), every8.reversed())
        assertEquals(every8.reversed().map { if (it >= 100f - 1.5f) 15f else 8f }, ended.map { it?.get(1)?.point?.y })
        val flipped = stackLaid(
            listOf(
                listOf(Point(100f, 8f, 0f), Point(0f, 8f, 0f)), listOf(Point(100f, 15f, 0.6f), Point(0f, 15f, 0.6f)),
                listOf(Point(100f, 8f, 0f), Point(200f, 8f, 0f)), listOf(Point(100f, 15f, 0.6f), Point(200f, 15f, 0.6f)),
            ),
        )
        for (lanes in stackAlone(flipped, listOf(96f, 99.5f, 100f, 100.5f, 104f))) assertEquals(listOf(8f, 8f), heights(lanes))
        for (lanes in stackAlone(stackLaid(crossing), listOf(97f, 100f, 103f))) assertEquals(lanes?.get(0)?.point, lanes?.get(1)?.point)
        val crossed = stackLaid(crossing).lanes(Point(100f, 0f, 0f), Point(1f, 0f, 0f), "mrt", listOf(Point(98f, 15f, 0.7f), Point(98f, 8f, 0.2f)))
        assertNotNull(crossed)
        assertEquals(crossed?.get(0)?.point, crossed?.get(1)?.point)
        for (rise in listOf(0f, 7f)) {
            for (reversed in listOf(false, true)) {
                val left = listOf(Point(0f, 8f, -2f), Point(200f, 8f, -2f))
                val right = over(rise, across = 2f)
                val tracks = listOf(if (reversed) left.reversed() else left, if (reversed) right.reversed() else right)
                for ((system, sides) in listOf("mrt" to listOf(2f, -2f), "tra_sched" to listOf(-2f, 2f))) {
                    for (lanes in stackWalk(stackLaid(tracks, system), every8, system)) {
                        assertEquals("$system $rise $reversed", sides, lanes?.map { it.point.z })
                    }
                }
            }
        }
        assertEquals(listOf(8f, 8f), heights(stackWalk(stackLaid(listOf(lower)), listOf(40f))[0]))
        assertNull(stackWalk(stackLaid(listOf(lower)), listOf(600f))[0])
        assertNull(stackWalk(stackLaid(emptyList()), listOf(40f))[0])
        assertNull(stackLaid(listOf(lower)).lanes(Point(40f, 0f, 0f), Point(0f, 0f, 0f), "mrt"))
    }

    @Test
    fun stackedTracksGoldenLinesMatchSwift() {
        val lines = ArrayList<String>()
        fun add(name: String, samples: List<List<RouteSample>?>) {
            samples.forEachIndexed { index, lanes ->
                val text = lanes?.joinToString("|") { "${hp(it.point)}:${tf(it.shown)}${tf(it.isTunnel)}" } ?: "nil"
                lines += "$name|$index|$text"
            }
        }
        add("decks", stackWalk(stackLaid(decks), listOf(80f, 88f, 96f, 104f, 112f)))
        add("back", stackWalk(stackLaid(decks), listOf(104f, 96f, 88f), way = -1f))
        add("joint", stackAlone(stackLaid(decks), listOf(95.5f, 96f, 96.5f, 99.5f, 100f, 100.5f)))
        add("bend", stackWalk(stackLaid(bend), listOf(92f, 100f, 108f)))
        add("bendAlone", stackAlone(stackLaid(bend), listOf(100f)))
        add("crossing", stackWalk(stackLaid(crossing), listOf(84f, 92f, 100f, 108f)))
        add("none", stackWalk(stackLaid(decks), listOf(600f)))
        assertEquals(STACK_GOLDEN.joinToString("\n"), lines.joinToString("\n"))
    }

    private val STACK_GOLDEN = listOf(
        "decks|0|42a00000,41000000,be99999a:TF|42a00000,41700000,3f000000:TF",
        "decks|1|42b00000,41000000,be99999a:TF|42b00000,41700000,3f000000:TF",
        "decks|2|42c00000,41000000,be99999a:TF|42c00000,41700000,3f000000:TF",
        "decks|3|42d00000,41000000,be99999a:TF|42d00000,41700000,3f000000:TF",
        "decks|4|42e00000,41000000,be99999a:TF|42e00000,41700000,3f000000:TF",
        "back|0|42d00000,41700000,3f000000:TF|42d00000,41000000,be99999a:TF",
        "back|1|42c00000,41700000,3f000000:TF|42c00000,41000000,be99999a:TF",
        "back|2|42b00000,41700000,3f000000:TF|42b00000,41000000,be99999a:TF",
        "joint|0|42bf0000,41000000,be99999a:TF|42bf0000,41700000,3f000000:TF",
        "joint|1|42c00000,41000000,be99999a:TF|42c00000,41700000,3f000000:TF",
        "joint|2|42c10000,41000000,be99999a:TF|42c10000,41700000,3f000000:TF",
        "joint|3|42c70000,41000000,be99999a:TF|42c70000,41700000,3f000000:TF",
        "joint|4|42c80000,41000000,be99999a:TF|42c80000,41700000,3f000000:TF",
        "joint|5|42c90000,41000000,be99999a:TF|42c90000,41700000,3f000000:TF",
        "bend|0|42b80000,41000000,0:TF|42b80000,41700000,bf19999a:TF",
        "bend|1|42c80000,41000000,0:TF|42c80374,41700000,bd48fff0:TF",
        "bend|2|42d80001,41000000,0:TF|42d80000,41700000,3f000000:TF",
        "bendAlone|0|42c80000,41000000,0:TF|42c80000,41000000,0:TF",
        "crossing|0|42abbe6b,41700000,40a49060:TF|42a80000,41000000,3e4ccccd:TF",
        "crossing|1|42b9df36,41700000,40249060:TF|42b80000,41000000,3e4ccccd:TF",
        "crossing|2|42c80000,41700000,0:TF|42c80000,41700000,0:TF",
        "crossing|3|42d80001,41000000,3e4ccccd:TF|42d620ca,41700000,c0249060:TF",
        "none|0|nil",
    )

    // endregion

    // endregion

    // region 3. Deep unit tests & preserved Swift quirks

    @Test
    fun stationsEngineExpansionSignatureQuirksAndOrchestration() {
        // expansionSignature counts concourse (+1), hall (+2), mall (+1000).
        val sig = Map3DStationsEngine.expansionSignature(
            listOf(
                GameStationInfo(StationID(1L), expansion = null, commerce = null),
                GameStationInfo(StationID(2L), expansion = StationExpansion.CONCOURSE, commerce = StationCommerceLevel.ARCADE),
                GameStationInfo(StationID(3L), expansion = StationExpansion.HALL, commerce = StationCommerceLevel.MALL),
            ),
        )
        assertEquals(1_003, sig)

        // Preserved Swift quirk: suits() returns true for surface profiles (e.g. TAIPEI) on underground/elevated layouts.
        assertTrue(Map3DStationsEngine.suits(Profile.TAIPEI, Layout.Underground))
        assertTrue(Map3DStationsEngine.suits(Profile.TAIPEI, Layout.Elevated))
        assertFalse(Map3DStationsEngine.suits(Profile.UNDERGROUND, Layout.Elevated))
        assertFalse(Map3DStationsEngine.suits(Profile.LIGHT_RAIL, Layout.Underground))

        // Preserved Swift quirk: StationOutline.cross treats collinear zero asymmetrically.
        val segA = Point(0f, 0f, 0f)
        val segB = Point(10f, 0f, 0f)
        assertTrue(StationOutline.cross(segA, segB, Point(5f, 0f, 0f), Point(5f, 0f, 5f)))
        assertFalse(StationOutline.cross(segA, segB, Point(5f, 0f, 0f), Point(5f, 0f, -5f)))

        // Preserved Swift quirk: onTrack omits distance(b, c, d) < reach, missing a dead-end stopping near a long wall's middle.
        val b = Map3DStationsEngine.Builder(
            originX = 0.0,
            originY = 0.0,
            region = WorldRegion(-64_000.0, -64_000.0, 64_000.0, 64_000.0),
            trackLines = arrayListOf(TrackLine(listOf(Point(100f, 0.85f, 0f), Point(120f, 0.85f, 0f)), TrackSectionKind.SURFACE)),
        )
        b.indexTrackOutline()
        val nearEndB = listOf(Point(121f, 0f, -20f), Point(130f, 0f, -20f), Point(130f, 0f, 20f), Point(121f, 0f, 20f))
        assertFalse(b.onTrack(nearEndB))
        assertFalse(b.isClearOfOpenTrack(nearEndB))
    }

    @Test
    fun stationsEngineJapanOvertrackOldCanopyAndUndergroundExits() {
        val lineA = listOf(Point(-50f, 0.85f, 0f), Point(0f, 0.85f, 0f), Point(50f, 0.85f, 0f))
        val lineB = listOf(Point(-50f, 0.85f, 8f), Point(0f, 0.85f, 8f), Point(50f, 0.85f, 8f))
        val elevatedLine = listOf(Point(-40f, 6.85f, 40f), Point(40f, 6.85f, 40f))
        val tunnelWorld = listOf(WorldCoordinate(0L, 6400L, -960L), WorldCoordinate(6400L, 6400L, -960L))

        val addedOvertracks = ArrayList<String>()
        val addedElevated = ArrayList<String>()
        val builder = Map3DStationsEngine.Builder(
            originX = 0.0,
            originY = 0.0,
            region = WorldRegion(-64_000.0, -64_000.0, 64_000.0, 64_000.0),
            buildingsLook = BuildingsLook.JAPAN,
            stationsById = mapOf(
                StationID(1L) to GameStationInfo(StationID(1L), name = "S1"),
                StationID(2L) to GameStationInfo(StationID(2L), name = "S2"),
                StationID(3L) to GameStationInfo(StationID(3L), name = "S3", expansion = StationExpansion.CONCOURSE),
            ),
            laidPlatforms = arrayListOf(
                LaidPlatform(StationID(1L), lineA, offset = 2.4f, width = 3.2f, structure = TrackStructure.SURFACE, island = true),
                LaidPlatform(StationID(1L), lineB, offset = -2.4f, width = 3.2f, structure = TrackStructure.SURFACE, island = true),
                LaidPlatform(StationID(2L), elevatedLine, offset = 2.4f, width = 3.2f, structure = TrackStructure.ELEVATED),
            ),
            trackLines = arrayListOf(
                TrackLine(lineA, TrackSectionKind.SURFACE),
                TrackLine(lineB, TrackSectionKind.SURFACE),
                TrackLine(elevatedLine, TrackSectionKind.VIADUCT),
            ),
            hooks = object : SceneHooks {
                override val undergroundBoxes = listOf(
                    UndergroundBox(StationID(3L), left = -8f, right = 8f, platformCount = 2, path = listOf(Point(50f, -15f, 100f))),
                )
                override fun drawnGround(x: Float, z: Float): Float = 0f
                override fun planOvertrack(id: StationID, indices: List<Int>, tracks: List<Path>): PlannedOvertrack =
                    PlannedOvertrack("ot-${id.rawValue}", keepOut = mapOf(indices[0] to 40f..60f))
                override fun chooseOvertrack(plan: PlannedOvertrack, expansion: StationExpansion?, roomBeside: Boolean): Boolean = true
                override fun addOvertrack(placed: PlannedOvertrack): Set<ChunkKey> {
                    addedOvertracks += placed.id
                    return setOf(ChunkKey(0, 0))
                }
                override fun planElevatedStation(
                    id: StationID,
                    indices: List<Int>,
                    tracks: List<Path>,
                    highSpeed: Boolean,
                    expansion: StationExpansion?,
                ): PlannedElevatedStation = PlannedElevatedStation("el-${id.rawValue}", isRoofed = true, pierExclusion = "pe-${id.rawValue}")
                override fun addElevatedStation(placed: PlannedElevatedStation): Set<ChunkKey> {
                    addedElevated += placed.id
                    return setOf(ChunkKey(0, 1))
                }
            },
        )
        val snap = Snapshot(
            platforms = listOf(
                SnapshotPlatform(StationID(3L), TrackEdgeID(10L), TrackStructure.TUNNEL, tunnelWorld),
            ),
            edgeSpans = listOf(
                SnapshotEdgeSpan(TrackSectionKind.SURFACE, 0L, 6400L, listOf(WorldCoordinate(1000L, 6400L, 0L))),
            ),
        )
        builder.planUndergroundExits(snap, frame = null)
        // Extra = 1 (concourse) => 4 planned exits and 4 ground cutouts; cover = 15 >= 13 => vault depth formula.
        val planned = requireNotNull(builder.state.plannedExits[StationID(3L)])
        assertEquals(4, planned.size)
        assertEquals(4, builder.state.exitCutouts.size)
        assertEquals(8.04f, planned.first().depth, 0.01f)

        val cells = builder.addStations(snap, frame = null)
        assertEquals(listOf("ot-1"), addedOvertracks)
        assertEquals(listOf("el-2"), addedElevated)
        assertTrue(StationID(2L) in builder.state.shellRoofed)
        assertTrue(builder.emittedCanopyPieces.any { it.oldCanopy && it.island })
        assertTrue(ChunkKey(0, 0) in cells)
        assertTrue(ChunkKey(0, 1) in cells)
        assertEquals(8, builder.state.exitLights.size)
    }

    @Test
    fun stationsEngineStudioAlignedHousePlinthAndFallback() {
        val frame = WorldFrame.of(
            requireNotNull(GeoAnchor.create(latitude = 250_000_000L, longitude = 1_215_000_000L)),
            CatalogWorldBounds(262_144L, 262_144L),
        )
        val center = frame.worldPosition(25.0, 121.5)
        val line = listOf(Point(-50f, 0.85f, 0f), Point(0f, 0.85f, 0f), Point(50f, 0.85f, 0f))
        val studioInfo = StudioStationInfo(
            id = "studio-1",
            keepsKitForecourt = true,
            realHouseCoordinate = Coordinate(24.9997, 121.5002),
            alignsAlongRealHouse = true,
            excludedRealStationFootprints = listOf(
                listOf(Coordinate(24.9996, 121.5001), Coordinate(24.9996, 121.5003), Coordinate(24.9998, 121.5003)),
            ),
        )
        val builder = Map3DStationsEngine.Builder(
            originX = center.x,
            originY = center.y,
            region = WorldRegion(center.x - 64_000.0, center.y - 64_000.0, center.x + 64_000.0, center.y + 64_000.0),
            laidPlatforms = arrayListOf(LaidPlatform(StationID(5L), line, offset = 3.5f, width = 3.2f, structure = TrackStructure.SURFACE)),
            trackLines = arrayListOf(TrackLine(line, TrackSectionKind.SURFACE)),
            hooks = object : SceneHooks {
                override val kitHooks = object : KitHooks {
                    override fun studioStationInfo(id: String): StudioStationInfo? = if (id == "studio-1") studioInfo else null
                    override fun emitGenericHouse(builder: StationKitBuilder, station: KitStation, expansion: StationExpansion?, far: Boolean) {
                        builder.box(6f, 0f, 0f, 12f, 20f, 5f, Map3DStationsEngine.COLOR_TILE_WHITE)
                    }
                }
                override fun drawnGround(x: Float, z: Float): Float = x * 0.05f
            },
        )
        val st = KitStation("studio-1", "Test", "tra", 25.0, 121.5, emptyList(), Profile.REGIONAL, 1, 1u, false, false)
        val mid = requireNotNull(Path.of(line)).at(50f)
        val cells = builder.addHouse(st, StationID(5L), builder.laidPlatforms, mid, frame)
        assertTrue(cells.isNotEmpty())
        val house = builder.emittedHouses.single()
        assertNotNull(house.plinth)
        assertEquals("studio", house.farKind)
        assertEquals(2, builder.state.houseFootprints.size) // house + excluded real footprint
    }

    @Test
    fun realGroundEngineBaseMapIslandsPropsLampPoolsAndRemovals() {
        val b = Bounds(-200.0, -200.0, 200.0, 200.0)
        val lakeOuter = listOf(Point2D(0.0, 0.0), Point2D(128.0, 0.0), Point2D(128.0, 128.0), Point2D(0.0, 128.0))
        val island = listOf(Point2D(32.0, 32.0), Point2D(96.0, 32.0), Point2D(96.0, 96.0), Point2D(32.0, 96.0))
        val map = BaseMap(
            areas = listOf(Area(Cover.WATER, listOf(lakeOuter, island), b, isSea = false, isLake = true)),
            roads = listOf(
                Road(RoadKind.PRIMARY, isRamp = false, listOf(Point2D(-100.0, 0.0), Point2D(-100.0, 100.0)), b, oneway = true),
                Road(RoadKind.PRIMARY, isRamp = false, listOf(Point2D(-86.0, 100.0), Point2D(-86.0, 0.0)), b, oneway = true),
                Road(RoadKind.MINOR, isRamp = false, listOf(Point2D(-150.0, 10.0), Point2D(-150.0, 90.0)), b),
            ),
            waterways = listOf(Waterway(WaterwayKind.CANAL, listOf(Point2D(-50.0, -50.0), Point2D(-50.0, 50.0)), b)),
        )
        val finlandBuilder = Map3DRealGroundEngine.Builder(
            streets = StreetRegion.FINLAND,
            hooks = object : GroundHooks {
                override val finlandLampModel = 101
                override val finlandDoubleLampModel = 102
                override val standsByTheTrack = setOf(102)
                override val propFreePlans = listOf(PropFreePlan { it.x > -95f && it.z < 50f })
            },
        )
        val taken = finlandBuilder.addBaseMap(map)
        // Island under non-sea water is drawn as grass and recorded in grassCells.
        assertTrue(finlandBuilder.state.grassCells.isNotEmpty())
        assertTrue(finlandBuilder.isOverWater(Point(10f, 0f, 10f)))
        assertFalse(finlandBuilder.isOverWater(Point(64f, 0f, 64f)))
        assertTrue(taken.byRoads.none { it in taken.whole })

        // Finland divided road places double lamps (model 102), emitting two pools per double lamp.
        val allProps = finlandBuilder.props.values.flatten()
        assertTrue(allProps.any { it.model == 102 })
        // Finland omits utility poles on minor roads.
        assertTrue(allProps.none { it.model == 3 })
        finlandBuilder.addLampPools()
        val doubleCount = allProps.count { it.model == 102 }
        assertTrue(finlandBuilder.pools.size >= doubleCount * 2)

        // removeProps respects standsByTheTrack (102 stays) while removing normal props on cleared cells.
        finlandBuilder.removeProps(setOf(ChunkKey(-2, 0), ChunkKey(-2, 1)))
        assertEquals(doubleCount, finlandBuilder.props.values.flatten().count { it.model == 102 })
        finlandBuilder.removePropsOnLandmarks()
        assertTrue(finlandBuilder.props.values.flatten().none { it.transform[12] > -95f && it.transform[14] < 50f })
    }

    /** Decision 2313: each street light's pool in its own colour, and a lit face under each head that is not warm. */
    @Test
    fun realGroundEngineStreetLightsTakeTheirRegionsColour() {
        val b = Bounds(-4_000.0, -4_000.0, 4_000.0, 4_000.0)
        val roads = (0 until 12).flatMap { i ->
            val z = i * 300.0 - 1_800.0
            listOf(
                Road(RoadKind.PRIMARY, isRamp = false, listOf(Point2D(-3_000.0, z), Point2D(3_000.0, z)), b),
                Road(RoadKind.MINOR, isRamp = false, listOf(Point2D(-3_000.0, z + 150.0), Point2D(3_000.0, z + 150.0)), b),
            )
        }
        fun built(region: StreetRegion): Map3DRealGroundEngine.Builder = Map3DRealGroundEngine.Builder(
            streets = region,
            hooks = object : GroundHooks {
                override val finlandLampModel = 101
                override val japanPoleModels = JapanPoleKind.entries.associateWith { 200 + it.ordinal }
                override val streetLampLens = STREET_LENS
                override val japanPoleLampLens = JAPAN_POLE_LENS
            },
        ).also {
            it.addStreetProps(roads)
            it.addLampPools()
        }
        for (region in StreetRegion.entries) {
            val builder = built(region)
            val pools = builder.pools.groupingBy { it.colour }.eachCount()
            val lit = setOf(region.mainLampLight, LampLight.SODIUM).filter { it != LampLight.SODIUM || region != StreetRegion.FINLAND }
            assertEquals("$region", lit.map { it.colour }.toSet(), pools.keys)
            val old = pools[LampLight.SODIUM.colour] ?: 0
            assertTrue("$region", old * 4 < (pools[region.mainLampLight.colour] ?: 0))
            // A face under every head but the warm white's.
            val cold = builder.pools.count { it.colour != LampLight.WARM_LED.colour }
            assertEquals("$region", cold, builder.lenses.size)
            assertEquals("$region", lit.filter { it != LampLight.WARM_LED }.map { it.head }.toSet(), builder.lenses.map { it.colour }.toSet())
            for (lens in builder.lenses) {
                val normal = requireNotNull((lens.corners[1] - lens.corners[0]).cross(lens.corners[2] - lens.corners[0]).normalized)
                assertTrue("seen from below", normal.y < -0.99f)
            }
            // The trees and plain poles keep their own tints.
            val others = builder.props.values.flatten().filter { it.model == 3 }
            assertTrue(others.all { it.stripeR == 1f && it.stripeG == 1f && it.stripeB == 1f })
        }
        assertNull("a model with no light", LampLens.of(emptyList()))
        val lens = requireNotNull(LampLens.of(listOf(Point(1f, 2f, 5f), Point(3f, 2.5f, 5.1f))))
        assertEquals(LampLens(1f - 0.04f, 2f - 0.04f, 3f + 0.04f, 2.5f + 0.04f, 5f - 0.03f), lens)
    }

    @Test
    fun realGroundEngineRaisedCutsLeapAndUncoveredBinarySearch() {
        val builder = Map3DRealGroundEngine.Builder(
            hooks = object : GroundHooks {
                override val roadBridgesIsEmpty = false
                override fun nearRaisedRoad(from: Point2D, to: Point2D): Boolean = true
                override fun roadRise(at: Point2D, alongX: Double, alongZ: Double, onDeck: Boolean, level: Int?): RoadRise =
                    if (at.x >= 21.5) RoadRise(6f, true) else RoadRise(0f, false)
                override fun underHigherDeck(at: Point2D, alongX: Double, alongZ: Double, rise: Float): Boolean = at.z > 1.0
            },
        )
        val cuts = builder.raisedCuts(Point2D(0.0, 0.0), Point2D(40.0, 0.0), Point2D(0.0, 0.0), 1.0, 0.0, onDeck = false)
        // Leap at x = 21.5 => cut tightly bracketing 21.5 / 40.0 = 0.5375.
        assertTrue(cuts.any { abs(it - 0.5375) < 0.001 })

        // Uncovered binary search trims left/right edge lying under a higher deck.
        val u = builder.uncovered(Point2D(0.0, 0.0), rise = 2f, alongX = 0.0, alongZ = 1.0, half = 4.0)
        assertEquals(4.0, u.left, 0.0)
        assertEquals(4.0, u.right, 0.0)
        val uCut = builder.uncovered(Point2D(0.0, 0.0), rise = 2f, alongX = -1.0, alongZ = 0.0, half = 4.0)
        assertTrue(uCut.left < 4.0 && abs(uCut.left - 1.0) < 0.1)
        assertEquals(4.0, uCut.right, 0.0)
    }

    @Test
    fun realTrainsEngineFrameEmissionSightCapTunnelImmersionAndRealTracks() {
        val frameGeo = WorldFrame.of(
            requireNotNull(GeoAnchor.create(latitude = 250_000_000L, longitude = 1_215_000_000L)),
            CatalogWorldBounds(262_144L, 262_144L),
        )
        val shapeCoords = List(21) { i -> Coordinate(25.0, 121.48 + i.toDouble() * 0.002) }
        val shape = requireNotNull(RealLineShape.of(shapeCoords))
        val opLine = OperationLine(
            id = "BL",
            name = "板南線",
            peakHeadwaySec = 300,
            offpeakHeadwaySec = 300,
            stations = listOf(
                OperationStation("台北車站", 25.0, 121.48),
                OperationStation("南港", 25.0, 121.52),
            ),
            segmentRunSec = listOf(600),
            shape = shapeCoords,
        )
        val run = requireNotNull(
            RealTrainRun.of(
                listOf(
                    RealTrainRun.Stop(0.0, 3600, 3600),
                    RealTrainRun.Stop(shape.lengthKm, 4200, 4200),
                ),
            ),
        )
        val tLine = RealTrainTraffic.Line(
            system = "trtc",
            line = opLine,
            color = RGB(0x00, 0x70, 0xBD),
            shape = shape,
            stationKm = listOf(0.0, shape.lengthKm),
            ringKm = null,
            schedule = RealTrainTraffic.Schedule.Daily(RealTrainTraffic.Runs.numbered(listOf(run), listOf("201"))),
        )
        val traffic = RealTrainTraffic(listOf(tLine))
        val region = WorldRegion(100_000.0, 100_000.0, 162_144.0, 162_144.0)

        // Dispatch legs & station key normalization
        assertEquals("台北", Map3DRealTrainsEngine.dispatchStationKey("臺北 (地下)"))
        assertEquals("花蓮", Map3DRealTrainsEngine.dispatchStationKey("花蓮-環島"))
        val dispatch = object : Dispatch {
            override val paths = listOf(listOf(DispatchRun(0, 0, 10)))
            override fun legs(system: String, number: String, stops: List<Pair<String, Boolean>>, first: Int, last: Int): List<DispatchLeg> =
                listOf(DispatchLeg("台北車站", "南港", 0))
        }
        val ops = RailwayOperations(
            systems = emptyMap(),
            timetables = emptyMap(),
            schedules = mapOf(
                "trtc" to DailySchedule(
                    system = "trtc",
                    trains = listOf(
                        DailySchedule.Train(
                            number = "201",
                            stops = listOf(
                                DailySchedule.Stop("台北車站", Coordinate(25.0, 121.48), 3600, 3600, true),
                                DailySchedule.Stop("南港", Coordinate(25.0, 121.52), 4200, 4200, true),
                            ),
                        ),
                    ),
                ),
            ),
            weekSchedules = emptyMap(),
        )
        val legsMap = Map3DRealTrainsEngine.legs(tLine, dispatch, ops)
        assertEquals(1, legsMap.size)

        // Build RealTrains with OSM railTracks (surface + viaduct + tunnel bore)
        val railTracks = listOf(
            RailTrackEntry(
                system = "mrt",
                kind = RailTrackKind.SURFACE,
                points = shapeCoords,
                heights = List(shapeCoords.size) { 0.0 },
            ),
            RailTrackEntry(
                system = "mrt",
                kind = RailTrackKind.TUNNEL,
                points = listOf(Coordinate(25.001, 121.48), Coordinate(25.001, 121.52)),
                heights = listOf(0.0, 0.0),
            ),
        )
        val builder = Map3DRealTrainsEngine.Builder(
            originX = 131_072.0,
            originY = 131_072.0,
            region = region,
            hooks = object : RealTrackHooks {
                override fun drawnGround(x: Float, z: Float): Float = if (abs(x) < 200f) 10f else 0f
                override fun steadyGround(x: Float, z: Float): Float = 0f
            },
        )
        val rt = builder.buildRealTrains(
            traffic = traffic,
            railTracks = railTracks,
            dispatch = dispatch,
            operations = ops,
            frame = frameGeo,
        )
        assertTrue(rt.tracks.single().isNotEmpty())

        // Frame emission with boxes (no models) & with models (with custom layout)
        val day = RealServiceDay.ofDay(0L, false)
        val boxFrame = Frame()
        rt.add(boxFrame, second = 3900.0, day = day, dayBefore = day, models = null, eye = null)
        assertEquals(1, boxFrame.passingTargets.size)
        assertEquals(6, boxFrame.shadows.size)
        assertEquals(12, boxFrame.boxes.size) // body + stripe per car

        val pack = object : ModelPack {
            override fun hasModels(forType: String): Boolean = true
            override fun touches(forType: String, count: Int): Boolean = true
            override fun layout(forType: String, count: Int): List<ModelCarLayout> =
                List(count) { ModelCarLayout(model = it, length = 23.6f, gap = 0f) }
            override fun modelBounds(index: Int): ModelBounds = ModelBounds(-11.8f, 11.8f)
        }
        val modelFrame = Frame()
        rt.add(modelFrame, second = 3900.0, day = day, dayBefore = day, models = pack, eye = Point(0f, 50f, 0f))
        assertEquals(6, modelFrame.instances.size)
        assertEquals(2, modelFrame.ends.size) // front headlamp + rear tail lamp
        assertTrue(modelFrame.boxes.isEmpty())

        // Sight culling skips cars when out of sight.
        val culledFrame = Frame()
        val farSight = requireNotNull(Sight.of(Point(0f, 50f, 50_000f), Point(0f, 50f, 50_500f)))
        rt.add(culledFrame, second = 3900.0, day = day, dayBefore = day, models = pack, eye = Point(0f, 50f, 50_000f), sight = farSight)
        assertTrue(culledFrame.instances.isEmpty())
        assertTrue(culledFrame.passingTargets.isEmpty())
    }

    @Test
    fun realTrainsStretchesCoversStraightSpanAcrossRegion() {
        // Decision 2244: a long straight segment between two far endpoints
        // (> 1 window apart) crossing the region still emits the crossed windows.
        val frame = WorldFrame.of(
            requireNotNull(GeoAnchor.create(latitude = 241_500_000L, longitude = 1_206_500_000L)),
            CatalogWorldBounds(262_144L, 262_144L),
        )
        val a = Coordinate(24.02, 120.65)
        val b = Coordinate(24.28, 120.65)
        val shape = requireNotNull(RealLineShape.of(listOf(a, b)))
        assertTrue(shape.cumulativeKm.last() > 20.0)
        val opLine = OperationLine(
            id = "THSR",
            name = "THSR",
            peakHeadwaySec = 600,
            offpeakHeadwaySec = 600,
            stations = listOf(
                OperationStation("South", a.latitude, a.longitude),
                OperationStation("North", b.latitude, b.longitude),
            ),
            segmentRunSec = listOf(600),
            shape = listOf(a, b),
        )
        val run = requireNotNull(
            RealTrainRun.of(
                listOf(
                    RealTrainRun.Stop(0.0, 3600, 3600),
                    RealTrainRun.Stop(shape.lengthKm, 4200, 4200),
                ),
            ),
        )
        val line = RealTrainTraffic.Line(
            system = "thsr",
            line = opLine,
            color = RGB(240, 100, 0),
            shape = shape,
            stationKm = listOf(0.0, shape.lengthKm),
            ringKm = null,
            schedule = RealTrainTraffic.Schedule.Daily(RealTrainTraffic.Runs.numbered(listOf(run), listOf("101"))),
        )
        val mid = frame.worldPosition(24.15, 120.65)
        val region = WorldRegion(mid.x - 1_000.0, mid.y - 1_000.0, mid.x + 1_000.0, mid.y + 1_000.0)
        val stretches = Map3DRealTrainsEngine.stretches(line, frame, region)
        assertTrue("Expected crossed windows for long straight segment", stretches.isNotEmpty())
        assertTrue(stretches.any { it.core.start >= 8.0 && it.core.endInclusive <= 24.0 })
    }

    /** Decision 2275: a line due north through points at these kilometres, on a map there. */
    private class Northward(vararg km: Double) {
        val frame: WorldFrame = WorldFrame.of(
            requireNotNull(GeoAnchor.create(latitude = 240_000_000L, longitude = 1_206_500_000L)),
            CatalogWorldBounds(262_144L, 262_144L),
        )
        val points = km.map { Coordinate(latitude(it), 120.65) }
        val opLine = OperationLine(id = "T", name = "T", shape = points)
        val line = RealTrainTraffic.Line(
            system = "thsr",
            line = opLine,
            color = RGB(0, 0, 0),
            shape = requireNotNull(RealLineShape.of(points)),
            stationKm = emptyList(),
            ringKm = null,
            schedule = RealTrainTraffic.Schedule.Daily(RealTrainTraffic.Runs.numbered(emptyList(), emptyList())),
        )

        fun latitude(km: Double): Double = 24.0 + km / (6_371.0 * Math.PI / 180.0)

        /** The windows laid in the scene 700 m round the place this far along, or beside it. */
        fun windows(km: Double, longitude: Double = 120.65): List<Int> {
            val at = frame.worldPosition(latitude(km), longitude)
            val half = 700.0 * Map3DRealTrainsEngine.METRE
            return Map3DRealTrainsEngine.stretches(line, frame, WorldRegion(at.x - half, at.y - half, at.x + half, at.y + half))
                .map { Math.round(it.core.start / Map3DRealTrainsEngine.WINDOW).toInt() }
        }
    }

    @Test
    fun aStraightStretchBetweenFarPointsIsLaid() {
        val next = Northward(0.0, 1.0, 6.5)
        assertEquals("windows 0 and 1", listOf(0, 1), next.windows(3.5))
        assertEquals("only the window it crosses in", listOf(0), next.windows(2.5))
        assertEquals("one window", listOf(0), Northward(0.0, 0.2, 3.8).windows(2.0))
        assertEquals("three windows apart or more", listOf(3), Northward(0.0, 1.0, 21.0).windows(14.0))
        assertEquals("3 km to the side", emptyList<Int>(), next.windows(3.5, longitude = 120.68))
    }

    @Test
    fun aPointTwiceInOnePlaceIsNoStretch() {
        val line = Northward(0.0, 2.0, 2.0, 6.5)
        assertEquals(listOf(0, 1), line.windows(2.0))
        assertEquals(listOf(0, 1), line.windows(4.0))
    }

    @Test
    fun aLineCrossingWithNoPointNearIsKeptWhenAskedTo() {
        val far = Northward(0.0, 1.0, 6.5)
        val operations = RailwayOperations(
            systems = mapOf("thsr" to RealTrainMotionEngine.OperationSystem("thsr", "THSR", listOf(far.opLine))),
        )
        val low = far.latitude(2.4)
        val high = far.latitude(4.6)
        fun kept(crosses: ((Coordinate, Coordinate) -> Boolean)?): Int = RealTrainTraffic.create(
            operations = operations,
            bought = emptySet(),
            mayBeNear = { _, _ -> true },
            made = { _, _ -> far.line },
            isNear = { it.latitude in low..high },
            crossesNear = crosses,
        ).lines.size
        assertEquals(0, kept(null))
        assertEquals(0, kept { _, _ -> false })
        val box = Bounds(minX = 120.6, minZ = low, maxX = 120.7, maxZ = high)
        assertEquals(1, kept { a, b ->
            Map3DRealGroundEngine.clipSegment(Point2D(a.longitude, a.latitude), Point2D(b.longitude, b.latitude), box) != null
        })
    }

    @Test
    fun tallRealTracksEmitContinuousPierSpanCountsAcross256MetreCuts() {
        val base = Map3DRealTrainsEngine.ViaductKind.HIGH_SPEED.baseSpan
        assertNull(Map3DRealTrainsEngine.pierCountSpans(listOf(0.0, 100.0, 200.0), listOf(12f, 15f, 9f), base))

        // Unbought THSR track passing Taichung station (raised to 17.55 m + 0.85 m lift > 15 m):
        // emitted 256 m pieces share exact cumulative span counts across each cut.
        val anchor = requireNotNull(GeoAnchor.create(latitude = 241_124_840L, longitude = 1_206_159_670L))
        val frame = WorldFrame.of(anchor, CatalogWorldBounds(262_144L, 262_144L))
        val coords = List(41) { i -> Coordinate(24.104 + i * 0.0004, 120.615967) }
        val heights = List(coords.size) { 8.0 }
        val track = RailTrackEntry("thsr_sched", RailTrackKind.BRIDGE, coords, heights)
        val center = frame.worldPosition(24.112484, 120.615967)
        val half = 1_200.0 * Map3DRealTrainsEngine.METRE
        val builder = Map3DRealTrainsEngine.Builder(
            originX = center.x,
            originY = center.y,
            region = WorldRegion(center.x - half, center.y - half, center.x + half, center.y + half),
        )
        builder.realTracks(listOf(track), setOf("thsr_sched"), frame, PlayerTrack.of(emptyList()))
        val pieces = builder.emittedTrackPieces.filter { it.viaduct == Map3DRealTrainsEngine.ViaductKind.HIGH_SPEED }
        assertTrue("Expected multiple 256 m pieces, got ${pieces.size}", pieces.size >= 4)
        for (piece in pieces) {
            val sp = requireNotNull(piece.spans)
            assertEquals(piece.points.size, sp.size)
            for (i in 1 until sp.size) assertTrue(sp[i] > sp[i - 1])
        }
        // Adjacent pieces share the exact boundary span count with zero jump.
        for (i in 1 until pieces.size) {
            val prevSpans = requireNotNull(pieces[i - 1].spans)
            val nextSpans = requireNotNull(pieces[i].spans)
            assertEquals(prevSpans.last(), nextSpans.first(), 1e-12)
        }
    }

    // endregion

    companion object {
        private const val G1_EXPECTED_COUNT = 173
        private const val G1_EXPECTED_SHA = "806f9dd6d0b421bb7c21f08060c669c6a38f23c90d1e01589dfa187c04f2965c"
        /** `Map3DLampLens.street` and `.japanesePole`, as Swift measures them on the locked lamp models. */
        private val STREET_LENS = LampLens(-0.14f, 1.94f, 0.14f, 2.56f, 8.45f)
        private val JAPAN_POLE_LENS = LampLens(-0.134f, 0.331f, 0.134f, 0.869f, 6.3599997f)

        private const val G2_EXPECTED_COUNT = 161
        // Decision 2429 moved the NAT lines' street species alone: with the old three tables put back the hash is a4eba126….
        private const val G2_EXPECTED_SHA = "240e2c550d8f5c81e044de3c3805ccacd823039b03267b101e2b0dba71bfd6c2"
        private const val G3_EXPECTED_COUNT = 958
        private const val G3_EXPECTED_SHA = "c8131a5dda02476bb84b28b233a46e45e09a24c58e26317a41dabd8aca8cea85"
    }
}
