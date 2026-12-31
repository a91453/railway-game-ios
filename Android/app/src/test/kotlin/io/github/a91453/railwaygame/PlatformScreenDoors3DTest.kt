package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.PlatformScreenDoors3D.Doors
import io.github.a91453.railwaygame.PlatformScreenDoors3D.Formation
import io.github.a91453.railwaygame.PlatformScreenDoors3D.Platform
import io.github.a91453.railwaygame.PlatformScreenDoors3D.Stand
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.sqrt

/** Decision 2024: Android's platform screen doors, held to iOS's `Map3DScreenDoors.swift`. */
class PlatformScreenDoors3DTest {
    private val swift = repository("Sources/GamePresentation/Map3DScreenDoors.swift")

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun doors(line: String, station: String, underground: Boolean = false) = PlatformScreenDoors3D.doors(line, station, underground)
    private fun quoted(text: String) = Regex("\"([^\"]+)\"").findAll(text).map { it.groupValues[1] }.toList()

    /** What follows [name] in [text] up to its closing bracket on a line of its own or the line's end. */
    private fun table(name: String, isLong: Boolean): String {
        val from = swift.substringAfter("static let $name", "")
        assertTrue(name, from.isNotEmpty())
        return from.substringAfter("= ").substringBefore(if (isLong) "\n    ]" else "\n")
    }

    // iOS's own rules

    @Test fun everyAssertionOfTheIosTestHoldsHere() {
        val test = repository("Tests/GamePresentationTests/Map3DScreenDoorsTests.swift")
        val gates = mapOf(
            "taipeiGate" to PlatformScreenDoors3D.TAIPEI_GATE, "otherGate" to PlatformScreenDoors3D.OTHER_GATE,
            "osakaMetroGate" to PlatformScreenDoors3D.OSAKA_METRO_GATE, "highSpeedGate" to PlatformScreenDoors3D.HIGH_SPEED_GATE,
        )
        val call = """doors\("([^"]+)", "([^"]+)"(?:, underground: (true|false))?\)"""
        var checked = 0
        for (match in Regex("""XCTAssertEqual\($call, (?:Doors\.(\w+)|\.gate\(([\d.]+)\)|\.(full))""").findAll(test)) {
            val (line, station, underground, named, height, _) = match.destructured
            val expected = when {
                named.isNotEmpty() -> gates.getValue(named)
                height.isNotEmpty() -> Doors.gate(height.toFloat())
                else -> Doors.FULL
            }
            assertEquals(match.value, expected, doors(line, station, underground == "true"))
            checked += 1
        }
        for (match in Regex("""XCTAssertNil\($call""").findAll(test)) {
            val (line, station, underground) = match.destructured
            assertNull(match.value, doors(line, station, underground == "true"))
            checked += 1
        }
        assertTrue("$checked assertions read", checked >= 40)
    }

    /** A new line, station or height on iOS turns this red until it is ported here. */
    @Test fun theRulesAreTheOnesPorted() {
        val body = swift.substringAfter("public static func doors(realLine: String, station: String, underground: Bool) -> Doors? {")
            .substringBefore("\n    }\n")
        val rules = body.lines().map { it.substringBefore("//").trim() }.filter { it.isNotEmpty() }.joinToString("\n")
        assertEquals(IOS_RULES, rules)
    }

    @Test fun theTablesAreIoss() {
        assertEquals(PlatformScreenDoors3D.HIGH_SPEED_GATE_STATIONS.toList(), quoted(table("highSpeedGateStations", isLong = false)))
        val loop = Regex("\"([^\"]+)\": ([\\d.]+)").findAll(table("osakaLoopGates", isLong = true))
            .associate { it.groupValues[1] to it.groupValues[2].toFloat() }
        assertEquals(PlatformScreenDoors3D.OSAKA_LOOP_GATES, loop)
        val built = Regex("\"(\\w+)\": \\[([^]]+)]").findAll(table("taipeiBuiltWith", isLong = true))
            .associate { it.groupValues[1] to quoted(it.groupValues[2]).toSet() }
        assertEquals(PlatformScreenDoors3D.TAIPEI_BUILT_WITH, built)
        assertEquals(PlatformScreenDoors3D.WEST_RAIL.toList(), quoted(table("westRail", isLong = false)))
    }

    @Test fun theHeightsMeasuresAndColoursAreIoss() {
        fun number(text: String, name: String) =
            Regex("""static let $name(?:: Float)? = (?:Doors\.gate\()?([\d.]+)""").find(text)?.groupValues?.get(1)?.toFloat() ?: error(name)
        for ((name, gate) in mapOf(
            "taipeiGate" to PlatformScreenDoors3D.TAIPEI_GATE, "otherGate" to PlatformScreenDoors3D.OTHER_GATE,
            "osakaMetroGate" to PlatformScreenDoors3D.OSAKA_METRO_GATE, "highSpeedGate" to PlatformScreenDoors3D.HIGH_SPEED_GATE,
        )) {
            assertEquals(name, number(swift, name), gate.height, 0f)
            assertFalse(name, gate.isFull)
        }
        assertTrue("static let full = Doors(height: ${Doors.FULL.height}, full: ${Doors.FULL.isFull})" in swift)
        assertEquals(number(swift, "opening"), PlatformScreenDoors3D.OPENING, 0f)
        assertEquals(number(swift, "setBack"), PlatformScreenDoors3D.SET_BACK, 0f)
        assertEquals(number(swift, "doorHeader"), PlatformScreenDoors3D.DOOR_HEADER, 0f)
        assertEquals(number(swift, "gateRail"), PlatformScreenDoors3D.GATE_RAIL, 0f)
        assertTrue("let start: Float = ${PlatformScreenDoors3D.END_GAP}, end = length - ${PlatformScreenDoors3D.END_GAP}" in swift)

        fun colour(path: String, name: String) =
            Regex("""static let $name = [\w.]+\(0x([0-9A-F]{6})\)""").find(repository(path))?.groupValues?.get(1)?.toInt(16)
        assertEquals(colour("Sources/GamePresentation/Map3DBuildings.swift", "glazing"), PlatformScreenDoors3D.GLASS)
        assertEquals(colour("Sources/GamePresentation/Map3DBuildings.swift", "tankStand"), PlatformScreenDoors3D.STEEL)
        assertEquals(colour("Sources/GamePresentation/Map3DKit/Map3DPalette.swift", "canopy"), PlatformScreenDoors3D.CANOPY)
        val material = StringsAndWiringTestSources.repositoryFile("Android/materials/map3d_vertex.mat").readText()
        assertTrue(Regex("""SURF_PLAIN\s+= ${PlatformScreenDoors3D.PLAIN};""") in material)
        assertTrue(Regex("""SURF_NIGHT_LIT\s+= ${PlatformScreenDoors3D.NIGHT_LIT};""") in material)
        val metro = Regex("""code: "A", family: \.metro.*?doors: (\d+).*?carMetres: \((\d+), 0\)""", RegexOption.DOT_MATCHES_ALL)
            .find(repository("Sources/GameCore/Railway/TrainTypeCatalog.swift"))!!.groupValues
        assertEquals(Formation(6, metro[2].toFloat(), metro[1].toInt()), PlatformScreenDoors3D.METRO_DEFAULT)
    }

    // Decision 1959's three lines, by the names their data has

    /** The stops of [line] in a staged map file, and each one's names in the three languages. */
    private fun kansai(system: String, line: String): Map<String, List<String>> {
        val stops = Regex("\"name\":\"([^\"]+)\"").findAll(
            repository("tools/kansai-map/staged/$system/$system.json").substringAfter("{\"id\":\"$line\"").substringBefore("{\"id\":")
                .substringAfter("\"stations\":[").substringBefore("]"),
        ).map { it.groupValues[1] }.toList()
        val names = repository("tools/kansai-map/staged/$system/station_names.json")
        return stops.associateWith { stop ->
            val found = Regex("\"${Regex.escape(stop)}\":\\{\"en\":\"([^\"]+)\",\"ja\":\"([^\"]+)\"\\}").find(names) ?: error(stop)
            listOf(stop) + found.groupValues.drop(1)
        }
    }

    @Test fun theHighSpeedRailHasGatesAtTaipeiOnly() {
        val timetable = repository("RailwayGameApp/Resources/RealRailways/thsr-schedule.json")
        val stops = Regex("\\{\"name\":\"([^\"]+)\",\"lat\"").findAll(timetable).map { it.groupValues[1] }.toSet()
        assertEquals(12, stops.size)
        for (underground in listOf(false, true)) {
            for (stop in stops) assertEquals(stop, if (stop == "台北") Doors.gate(1.2f) else null, doors("thsr_sched:THSR", stop, underground))
            assertEquals(Doors.gate(1.2f), doors("thsr_sched:THSR", "Taipei", underground))
        }
        assertNull("the TRA's Taipei", doors("tra:宜蘭線", "臺北"))
        assertNull("the line's common name is not its code", doors("thsr:HSR", "台北"))
    }

    @Test fun theMidosujiLineHasGatesAtAllTwentyStations() {
        val stops = kansai("osakametro", "M")
        assertEquals(20, stops.size)
        for (name in stops.values.flatten()) for (underground in listOf(false, true)) {
            assertEquals(name, Doors.gate(1.3f), doors("osakametro:M", name, underground))
        }
    }

    @Test fun theOsakaLoopLineHasGatesAtFiveStations() {
        val stops = kansai("jrwest", "O")
        assertEquals(19, stops.size)
        val gates = mapOf("大阪" to 1.3f, "京橋" to 1.3f, "鶴橋" to 1.3f, "新今宮" to 1.3f, "西九條" to 1.1f)
        assertTrue(stops.keys.containsAll(gates.keys))
        for ((stop, names) in stops) for (name in names) assertEquals(name, gates[stop]?.let(Doors::gate), doors("jrwest:O", name))
        // The other lines at the same stations.
        for (stop in gates.keys) assertNull(stop, doors("jrwest:A", stop))
    }

    @Test fun theTaipeiCircularLineIsFullHeightEverywhere() {
        for (station in listOf("大坪林", "十四張", "景安", "板橋", "新北產業園區", "")) assertEquals(Doors.FULL, doors("trtc:Y", station))
    }

    @Test fun aCodeThatIsNotOneHasNone() {
        for (line in listOf("", ":", "::", "trtc", "trtc:", ":BL", "osakametro", "OSAKAMETRO:M", " osakametro:M", "player:1", "tra:PINGXI")) {
            assertNull(line, doors(line, "台北"))
        }
        // As Swift's split leaves out what is empty before the system.
        assertEquals(PlatformScreenDoors3D.TAIPEI_GATE, doors(":trtc:BL", "板橋"))
    }

    // Along the platform

    private val six = Formation(cars = 6, carLength = 22f, doors = 4)

    @Test fun anOpeningStandsAtEachDoorBetweenFixedPanels() {
        val pieces = PlatformScreenDoors3D.pieces(150f, listOf(six))
        val openings = pieces.filter { it.isDoor }
        val centres = PlatformScreenDoors3D.doorCentres(150f, listOf(six))
        assertEquals(24, openings.size)
        assertEquals(24, centres.size)
        assertEquals(9f + 2.75f, centres.first(), 1e-3f)
        openings.zip(centres).forEach { (opening, centre) ->
            assertEquals(centre, (opening.from + opening.to) / 2, 1e-3f)
            assertEquals(2f, opening.to - opening.from, 1e-3f)
        }
        for ((a, b) in pieces.zipWithNext()) {
            assertEquals(a.to, b.from, 1e-3f)
            assertFalse(a.isDoor && b.isDoor)
        }
        assertEquals(0.2f, pieces.first().from, 1e-3f)
        assertEquals(149.8f, pieces.last().to, 1e-3f)
        assertTrue("no train fits", PlatformScreenDoors3D.pieces(60f, listOf(six)).isEmpty())
    }

    @Test fun theDoorsAreAtTheEndTheTrainsComeInTowards() {
        val four = listOf(Formation(cars = 4, carLength = 12.5f, doors = 2))
        fun centres(vararg stands: Stand) = PlatformScreenDoors3D.doorCentres(80f, four, stands.toSet())
        assertEquals(15 + 3.125f, centres().first(), 1e-3f)
        assertEquals(30 + 3.125f, centres(Stand.FORWARD).first(), 1e-3f)
        assertEquals(80 - 3.125f, centres(Stand.FORWARD).last(), 1e-3f)
        assertEquals(3.125f, centres(Stand.BACKWARD).first(), 1e-3f)
        val both = PlatformScreenDoors3D.pieces(80f, four, setOf(Stand.FORWARD, Stand.BACKWARD)).filter { it.isDoor }
        assertTrue(both.size < 16)
        for (door in centres(Stand.FORWARD) + centres(Stand.BACKWARD)) {
            assertTrue("$door", both.any { it.from <= door - 0.65f && door + 0.65f <= it.to })
        }
        assertEquals("the same place either way", 8, PlatformScreenDoors3D.doorCentres(50f, four, Stand.entries.toSet()).size)
    }

    @Test fun trainsThatCannotBeAreLeftOut() {
        val nonsense = listOf(
            Formation(0, 20f, 4), Formation(-3, 20f, 4), Formation(6, Float.NaN, 4), Formation(6, Float.POSITIVE_INFINITY, 4),
            Formation(6, -20f, 4), Formation(6, 0f, 4), Formation(6, 20f, 0), Formation(Int.MAX_VALUE, 1e-9f, Int.MAX_VALUE),
        )
        assertEquals(PlatformScreenDoors3D.pieces(150f, listOf(six)), PlatformScreenDoors3D.pieces(150f, nonsense + six))
        // None known: six of the catalogue's metro car, as on iOS.
        assertEquals(30, PlatformScreenDoors3D.pieces(150f, nonsense).count { it.isDoor })
        for (length in listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, -150f, 0f, 2f)) {
            assertTrue("$length", PlatformScreenDoors3D.pieces(length, listOf(six)).isEmpty())
            assertTrue("$length", PlatformScreenDoors3D.pieces(length, listOf(Formation(1, 1f, 1))).isEmpty())
        }
    }

    // The mesh

    private class Face(val corners: List<FloatArray>, val normal: FloatArray, val colour: Int, val surface: Int) {
        val middle = FloatArray(3) { axis -> corners.map { it[axis] }.average().toFloat() }
        val area: Float get() = cross(corners[0], corners[1], corners[3]).let { sqrt(it[0] * it[0] + it[1] * it[1] + it[2] * it[2]) }
    }

    private fun straight(length: Float = 150f, y: Float = 0f) = floatArrayOf(0f, y, 0f, length, y, 0f)

    private fun platform(
        line: FloatArray = straight(), doors: Doors = Doors.FULL, open: Float = 0f, edge: Float = 1.6f, top: Float = 1.15f,
        isOnRight: Boolean = edge >= 0,
    ) = Platform(line, doors, listOf(six), edge = edge, isOnRight = isOnRight, top = top, openFraction = open)

    /** The mesh of [platforms], every number and index of it looked at. */
    private fun faces(vararg platforms: Platform): List<Face> {
        val batch = PlatformScreenDoors3D.build(platforms.toList())
        assertEquals(platforms.size, batch.taken)
        return faces(batch.mesh ?: return emptyList())
    }

    private fun faces(mesh: PackedMesh3D): List<Face> {
        val stride = PlatformScreenDoors3D.VERTEX_BYTES
        assertEquals(mesh.vertexCount * stride, mesh.vertices.remaining())
        assertEquals(mesh.indexCount * 4, mesh.indices.remaining())
        assertTrue(mesh.vertices.isDirect && mesh.indices.isDirect)
        assertEquals(mesh.vertexCount / 4 * 6, mesh.indexCount)
        for (at in 0 until mesh.indexCount) {
            val face = at / 6
            assertEquals(face * 4 + intArrayOf(0, 1, 2, 0, 2, 3)[at % 6], mesh.indices.getInt(at * 4))
        }
        val low = floatArrayOf(mesh.minX, mesh.minY, mesh.minZ)
        val high = floatArrayOf(mesh.maxX, mesh.maxY, mesh.maxZ)
        return (0 until mesh.vertexCount / 4).map { face ->
            val corners = (0..3).map { corner ->
                val at = (face * 4 + corner) * stride
                FloatArray(3) { axis -> mesh.vertices.getFloat(at + axis * 4) }.also {
                    for (axis in 0..2) assertTrue(it[axis].isFinite() && it[axis] >= low[axis] && it[axis] <= high[axis])
                }
            }
            val at = face * 4 * stride
            val (x, y, z, w) = (0..3).map { mesh.vertices.getShort(at + 12 + it * 2) / 32_767f }
            assertEquals(1f, x * x + y * y + z * z + w * w, 1e-3f)
            val normal = floatArrayOf(2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y))
            // The way it is lit is the way it is seen from. The map's encoding turns
            // what is within a degree of -z to -z itself.
            val wound = cross(corners[0], corners[1], corners[3])
            val size = sqrt(wound[0] * wound[0] + wound[1] * wound[1] + wound[2] * wound[2])
            for (axis in 0..2) assertEquals(wound[axis] / size, normal[axis], 0.015f)
            val packed = mesh.vertices.getInt(at + 20)
            assertEquals(0xFF, packed ushr 24)
            val colour = (packed and 0xFF shl 16) or (packed and 0xFF00) or (packed shr 16 and 0xFF)
            Face(corners, normal, colour, mesh.vertices.getInt(at + 32))
        }
    }

    private val Face.isGlass get() = colour == PlatformScreenDoors3D.GLASS
    private fun List<Face>.glassArea() = filter { it.isGlass }.map { it.area }.sum() / 2

    @Test fun theDoorsStandBehindTheEdgeOnThePlatform() {
        for ((doors, glassHeight) in listOf(Doors.FULL to 2.25f, Doors.gate(1.1f) to 1.02f, Doors.gate(1.2f) to 1.12f, Doors.gate(1.3f) to 1.22f)) {
            val faces = faces(platform(doors = doors))
            val glass = faces.filter { it.isGlass }
            for (corner in glass.flatMap { it.corners }) {
                assertEquals(1.9f, corner[2], 1e-3f)
                assertTrue(corner[1] >= 1.15f - 1e-3f && corner[1] <= 1.15f + glassHeight + 1e-3f)
            }
            // A run of glass 0.2 m short of each end, seen from both sides.
            assertEquals(149.6f * glassHeight, faces.glassArea(), 0.05f)
            assertEquals(glass.count { it.normal[2] > 0.99f }, glass.count { it.normal[2] < -0.99f })
            assertEquals(1.15f + doors.height, faces.maxOf { face -> face.corners.maxOf { it[1] } }, 1e-3f)
            assertEquals(1.15f, faces.minOf { face -> face.corners.minOf { it[1] } }, 1e-3f)
            // Only the glass shows the light after dark.
            for (face in faces) assertEquals(if (face.isGlass) PlatformScreenDoors3D.NIGHT_LIT else PlatformScreenDoors3D.PLAIN, face.surface)
            // Two steel frames an opening.
            assertEquals(24 * 2, faces.count { it.colour == PlatformScreenDoors3D.shaded(PlatformScreenDoors3D.STEEL, 0.92f) })
        }
    }

    @Test fun thePlatformMayBeOnEitherSide() {
        val left = faces(platform(edge = -1.6f)).filter { it.isGlass }.flatMap { it.corners }
        assertTrue(left.isNotEmpty() && left.all { abs(it[2] + 1.9f) < 1e-3f })
        // The line is the edge itself: 0.3 m in from it, whichever side the paving is.
        for ((isOnRight, z) in listOf(true to 0.3f, false to -0.3f)) {
            val glass = faces(platform(edge = 0f, isOnRight = isOnRight)).filter { it.isGlass }.flatMap { it.corners }
            assertTrue(glass.isNotEmpty() && glass.all { abs(it[2] - z) < 1e-3f })
        }
    }

    @Test fun theLeavesSlideOpen() {
        for (doors in listOf(Doors.FULL, Doors.gate(1.3f))) {
            val glassTop = doors.height - if (doors.isFull) 0.25f else 0.08f
            val fixed = (149.6f - 24 * 2f) * glassTop
            fun area(open: Float) = faces(platform(doors = doors, open = open)).glassArea()
            assertEquals(fixed + 48 * glassTop, area(0f), 0.05f)
            assertEquals(fixed + 24 * glassTop, area(0.5f), 0.05f)
            assertEquals(fixed, area(1f), 0.05f)
            val areas = (0..20).map { area(it / 20f) }
            for ((a, b) in areas.zipWithNext()) assertTrue("$a then $b", b < a)
        }
    }

    @Test fun nothingIsAcrossAnOpenGateAndTheHeaderStaysOverAnOpenDoor() {
        val opening = PlatformScreenDoors3D.pieces(150f, listOf(six)).first { it.isDoor }
        val middle = (opening.from + opening.to) / 2
        fun across(doors: Doors, open: Float) = faces(platform(doors = doors, open = open)).filter { face ->
            face.corners.minOf { it[0] } < middle + 0.3f && face.corners.maxOf { it[0] } > middle - 0.3f
        }
        assertTrue(across(Doors.gate(1.3f), 0f).isNotEmpty())
        assertTrue(across(Doors.gate(1.3f), 0.5f).isEmpty())
        assertTrue(across(Doors.gate(1.3f), 1f).isEmpty())
        val header = across(Doors.FULL, 1f)
        assertTrue(header.isNotEmpty())
        assertTrue(header.all { face -> face.corners.all { it[1] >= 1.15f + 2.25f - 1e-3f } })
    }

    @Test fun anOpeningShareThatIsNotOneIsKeptInRange() {
        fun bytes(open: Float) = PlatformScreenDoors3D.build(listOf(platform(open = open))).mesh!!.vertices.let { ByteArray(it.remaining()).also(it::get) }
        for (closed in listOf(-1f, -0f, Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)) assertArrayEquals("$closed", bytes(0f), bytes(closed))
        assertArrayEquals(bytes(1f), bytes(7f))
        assertArrayEquals("the same every time", bytes(0.37f), bytes(0.37f))
    }

    @Test fun thePanelsFollowABentPlatform() {
        // 150 m round a curve of 180 m, a point every 5 m, rising 1 in 50.
        val curve = FloatArray(31 * 3) { at ->
            val turn = at / 3 * 5.0 / 180
            when (at % 3) {
                0 -> (180 * kotlin.math.sin(turn)).toFloat()
                1 -> at / 3 * 0.1f
                else -> (180 * (1 - kotlin.math.cos(turn))).toFloat()
            }
        }
        for (edge in listOf(1.6f, -1.6f)) {
            val radius = 180 - if (edge > 0) 1.9f else -1.9f
            for (face in faces(platform(curve, edge = edge)).filter { it.isGlass }) {
                assertEquals(radius, hypot(face.middle[0], face.middle[2] - 180f), 0.12f)
            }
        }
        // A corner of 60 degrees in a long fixed panel: along both sides of it, not across.
        val corner = floatArrayOf(0f, 0f, 0f, 20f, 0f, 0f, 30f, 0f, 17.3205f)
        val short = Platform(corner, Doors.gate(1.3f), listOf(Formation(1, 10f, 1)), setOf(Stand.BACKWARD), edge = 0f)
        val glass = faces(short).filter { it.isGlass }.flatMap { it.corners }
        assertTrue(glass.any { hypot(it[0] - 20f, it[2]) < 0.4f })
        for (at in glass) {
            val first = at[2]
            val second = -(at[0] - 20f) * 0.8660254f + at[2] * 0.5f
            assertTrue("${at.toList()}", abs(first - 0.3f) < 0.01f || abs(second - 0.3f) < 0.01f)
        }
    }

    @Test fun aStraightPlatformInManyPiecesIsTheSameAsInOne() {
        val many = FloatArray(31 * 3) { if (it % 3 == 0) it / 3 * 5f else 0f }
        assertEquals(faces(platform()).size, faces(platform(many)).size)
    }

    @Test fun brokenPlatformsAreLeftOut() {
        val nan = Float.NaN
        val broken = listOf(
            platform(FloatArray(0)), platform(floatArrayOf(1f, 2f)), platform(floatArrayOf(5f, 0f, 5f)),
            platform(floatArrayOf(5f, 0f, 5f, 5f, 0f, 5f)), platform(floatArrayOf(0f, 0f, 0f, 0f, 150f, 0f)),
            platform(floatArrayOf(nan, 0f, 0f, 150f, nan, 0f)), platform(floatArrayOf(-3e38f, 0f, 0f, 3e38f, 0f, 0f)),
            platform(FloatArray(3 * 5_000) { it.toFloat() }),
            platform(edge = nan), platform(top = Float.POSITIVE_INFINITY),
            platform(doors = Doors.gate(-1.3f)), platform(doors = Doors.gate(0f)), platform(doors = Doors.gate(0.08f)),
            platform(doors = Doors.gate(nan)), platform(doors = Doors(0.2f, isFull = true)), platform(doors = Doors.gate(1e30f)),
        )
        for ((at, one) in broken.withIndex()) {
            val batch = PlatformScreenDoors3D.build(listOf(one))
            assertNull("$at", batch.mesh)
            assertEquals("$at", 1, batch.taken)
        }
        assertEquals(faces(platform()).size, faces(*broken.toTypedArray(), platform()).size)
        assertNull(PlatformScreenDoors3D.build(emptyList()).mesh)
        // A broken point, one told twice, one straight up and an odd number at the end are passed over.
        val patched = floatArrayOf(0f, 0f, 0f, 0f, 0f, 0f, nan, 0f, 0f, 75f, 0f, 0f, 75f, 0f, 0f, 150f, 0f, 0f, 9f, 9f)
        assertEquals(149.6f * 2.25f, faces(platform(patched)).glassArea(), 0.05f)
        val step = floatArrayOf(0f, 0f, 0f, 75f, 0f, 0f, 75f, 1f, 0f, 150f, 1f, 0f)
        assertFalse(faces(platform(step)).isEmpty())
    }

    // What it costs

    @Test fun aPlatformIsLightEnough() {
        for (doors in listOf(Doors.FULL, Doors.gate(1.3f))) for (open in listOf(0f, 0.5f, 1f)) {
            val triangles = faces(platform(doors = doors, open = open)).size * 2
            assertTrue("$triangles", triangles <= 24 * 62 + 20)
            if (open == 0f) assertTrue("$triangles", triangles <= 24 * 45 + 20)
        }
    }

    @Test fun aBatchStopsAtItsBudgetWithWholePlatforms() {
        val one = PlatformScreenDoors3D.build(listOf(platform())).mesh!!
        val each = one.indexCount / 3
        val many = List(100) { platform(straight(y = it * 10f)) }
        for ((budget, whole) in listOf(each * 3 to 3, each * 4 - 1 to 3, each to 1, each - 1 to 0, 0 to 0, -5 to 0)) {
            val batch = PlatformScreenDoors3D.build(many, budget)
            assertEquals("$budget", whole, batch.taken)
            assertEquals("$budget", whole * each, (batch.mesh?.indexCount ?: 0) / 3)
        }
        val most = PlatformScreenDoors3D.build(many, Int.MAX_VALUE)
        assertEquals(PlatformScreenDoors3D.MOST_TRIANGLES / each, most.taken)
        assertNotNull(most.mesh)
        assertTrue(most.mesh!!.indexCount / 3 <= PlatformScreenDoors3D.MOST_TRIANGLES)
        assertTrue(most.mesh.vertexCount <= 65_536)
        faces(most.mesh)
        // The first ones are the ones drawn.
        assertEquals((most.taken - 1) * 10f + 1.15f + 2.5f, most.mesh.maxY, 1e-3f)
    }

    private companion object {
        /** Twice the area of the triangle, along its normal. */
        fun cross(a: FloatArray, b: FloatArray, d: FloatArray): FloatArray {
            val u = FloatArray(3) { b[it] - a[it] }
            val v = FloatArray(3) { d[it] - a[it] }
            return floatArrayOf(u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        }

        /** `Map3DScreenDoors.doors` without its comments, as ported. */
        val IOS_RULES = """
            let parts = realLine.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            let (system, line) = (parts[0], parts[1])
            switch system {
            case "trtc":
            switch line {
            case "BR", "Y": return .full
            case "R_XBT", "G_XBT": return taipeiGate
            default: return (taipeiBuiltWith[line] ?? []).contains(station) ? .full : taipeiGate
            }
            case "hkmtr":
            if underground { return .full }
            switch line {
            case "AEL", "TCL": return station == "欣澳" ? .gate(1.55) : .full
            case "TKL", "TKL_LHP": return .full
            case "DRL": return .gate(1.2)
            case "SIL": return .gate(1.7)
            case "TML": return westRail.contains(station) ? .full : .gate(1.7)
            case "EAL", "EAL_LMC": return station == "紅磡" ? .full : .gate(1.8)
            default: return .gate(1.55)
            }
            case "krtc":
            guard line == "KR" || line == "KO" else { return nil }
            if underground { return .full }
            return station == "大寮" ? otherGate : nil
            case "tymc", "tmrt":
            return underground ? .full : otherGate
            case "fksubway":
            return otherGate
            case "osakametro":
            return osakaMetroGate
            case "thsr_sched":
            return highSpeedGateStations.contains(station) ? highSpeedGate : nil
            case "jrwest":
            guard line == "O" else { return nil }
            return osakaLoopGates[station].map(Doors.gate)
            default:
            return nil
            }
        """.trimIndent().trim()
    }
}
