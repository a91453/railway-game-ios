package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.TrainBoardSign.Place
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.sqrt
import io.github.a91453.railwaygame.Map3DTrainBoardLOD.Point

/** Decision 2376: where the signs of the trains in the APK sit, on the meshes the APK draws. */
class TrainBoardAnchorsTest {
    private companion object {
        val meshes by lazy {
            Scene3DAsset.loadPack(StringsAndWiringTestSources.repositoryFile("Android/app/src/main/assets/${Scene3DAsset.TAIPEI_PACK_PATH}").readBytes()) {
                it in TrainBoardAnchors.DOORS
            }
        }
        val signs by lazy { meshes.mapValues { (name, mesh) -> TrainBoardAnchors.of(mesh, isCab = name.endsWith("_cab")) } }

        fun Point.dot(o: Point) = x * o.x + y * o.y + z * o.z
        fun Point.minus(o: Point) = Point(x - o.x, y - o.y, z - o.z)

        /** [mesh]'s triangles' corners, with the surface each is of. */
        fun triangles(mesh: PackedMesh3D): List<Pair<Int, List<Point>>> {
            val vertices = mesh.vertices.slice().order(ByteOrder.nativeOrder())
            val indices = mesh.indices.slice().order(ByteOrder.nativeOrder())
            return List(mesh.indexCount / 3) { triangle ->
                val at = List(3) { indices.getInt((triangle * 3 + it) * 4) * 36 }
                (vertices.get(at[0] + 32).toInt() and 0xFF) to at.map { Point(vertices.getFloat(it), vertices.getFloat(it + 4), vertices.getFloat(it + 8)) }
            }
        }
    }

    @Test
    fun allThreeKindsHaveTheirSigns() {
        assertEquals(TrainBoardAnchors.DOORS.keys, signs.keys)
        for ((name, found) in signs) {
            // Decision 2387: the EMU3000's streamlined nose has none in front.
            val hasFront = name.endsWith("_cab") && !name.startsWith("emu3000")
            assertEquals(name, if (hasFront) listOf(Place.FRONT, Place.LEFT, Place.RIGHT) else listOf(Place.LEFT, Place.RIGHT), found.map { it.place })
            println("Decision 2387: $name ${found.joinToString { "${it.place} w${it.width} h${it.height} c(${it.centre.x}, ${it.centre.y}, ${it.centre.z}) n${it.normal.y}" }}")
        }
    }

    /**
     * iOS measured the same trains' near models (decision 2387: side signs in built-in dark panels or over the windows,
     * EMU3000 with no front sign) to the centimetre: x ahead, y up, z right here. One is the APK's own: its airport
     * trains are the far models, whose windscreen leans 18.1° and not 21.4° (the mean of the glass itself, taken apart
     * from this code).
     */
    @Test
    fun theyAreWhereIosPutsThem() {
        class Told(val name: String, val place: Place, val width: Float, val height: Float, val x: Float, val y: Float, val z: Float, val lean: Double)
        val told = listOf("tymetro_2000", "tymetro_1000").flatMap {
            listOf(
                Told("${it}_cab", Place.FRONT, 1.40f, 0.22f, 9.76f, 3.315f, 0f, 18.1),
                Told("${it}_cab", Place.LEFT, 0.90f, 0.18f, 1.54f, 2.98f, -1.521f, 0.0), Told("${it}_cab", Place.RIGHT, 0.90f, 0.18f, 1.54f, 2.98f, 1.521f, 0.0),
                Told("${it}_mid", Place.LEFT, 0.90f, 0.18f, 1.54f, 2.98f, -1.521f, 0.0), Told("${it}_mid", Place.RIGHT, 0.90f, 0.18f, 1.54f, 2.98f, 1.521f, 0.0),
            )
        } + listOf(
            Told("emu3000_cab", Place.LEFT, 0.76f, 0.167f, 2.65f, 2.966f, -1.386f, 0.0), Told("emu3000_cab", Place.RIGHT, 0.76f, 0.167f, 2.65f, 2.966f, 1.386f, 0.0),
            Told("emu3000_mid", Place.LEFT, 0.76f, 0.167f, -6.65f, 2.966f, -1.386f, 0.0), Told("emu3000_mid", Place.RIGHT, 0.76f, 0.167f, -6.65f, 2.966f, 1.386f, 0.0),
        )
        for (one in told) {
            val sign = signs.getValue(one.name).first { it.place == one.place }
            val what = "${one.name} ${one.place}: $sign"
            assertEquals(what, one.width, sign.width, 0.03f)
            assertEquals(what, one.height, sign.height, 0.02f)
            assertEquals(what, one.x, sign.centre.x, 0.05f)
            assertEquals(what, one.y, sign.centre.y, 0.05f)
            assertEquals(what, one.z, sign.centre.z, 0.03f)
            assertEquals(what, one.lean, Math.toDegrees(asin(sign.normal.y.toDouble())), 1.0)
        }
    }

    @Test
    fun aSignIsOnTheCarAndFacesOut() {
        for ((name, found) in signs) for (sign in found) {
            val mesh = meshes.getValue(name)
            val what = "$name ${sign.place}"
            for (corner in sign.corners) {
                assertTrue(what, corner.x in mesh.minX..mesh.maxX + 0.02f)
                assertTrue(what, corner.y in 1.5f..mesh.maxY)
                assertTrue("$what $corner", abs(corner.z) <= maxOf(mesh.maxZ, -mesh.minZ) + TrainBoardAnchors.STAND_OFF + 0.01f)
            }
            for (way in listOf(sign.right, sign.up, sign.normal)) assertEquals(what, 1f, sqrt(way.dot(way)), 1e-4f)
            assertEquals(what, 0f, sign.right.dot(sign.up), 1e-4f)
            assertEquals(what, 0f, sign.right.dot(sign.normal), 1e-4f)
            assertTrue("$what the right way up", sign.up.y > 0.5f)
            // Read from left to right by one who faces it: z grows to the car's right.
            when (sign.place) {
                Place.FRONT -> assertTrue(what, sign.normal.x > 0.5f && sign.right.z < -0.99f)
                Place.LEFT -> assertTrue(what, sign.normal.z < -0.9f && sign.right.x < -0.99f)
                Place.RIGHT -> assertTrue(what, sign.normal.z > 0.9f && sign.right.x > 0.99f)
            }
        }
    }

    /** Nothing of the car comes through a sign: the whole of the car behind it is 6 mm or more behind, and the nearest of it no more. */
    @Test
    fun aSignStands6MillimetresOffTheCar() {
        for ((name, found) in signs) {
            val all = triangles(meshes.getValue(name))
            for (sign in found) {
                var nearest = Float.POSITIVE_INFINITY
                for ((_, corners) in all) {
                    val own = corners.map { p -> p.minus(sign.centre).let { Point(it.dot(sign.right), it.dot(sign.up), it.dot(sign.normal)) } }
                    if (own.all { it.z < -0.5f } || own.any { it.z > 1f }) continue
                    for (row in 0..20) for (column in 0..40) {
                        val x = sign.width * (column / 40f - 0.5f)
                        val y = sign.height * (row / 20f - 0.5f)
                        val (a, b, c) = own
                        val turn = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
                        if (abs(turn) < 1e-9f) continue
                        val u = ((x - a.x) * (c.y - a.y) - (c.x - a.x) * (y - a.y)) / turn
                        val v = ((b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y)) / turn
                        if (u < 0 || v < 0 || u + v > 1) continue
                        nearest = minOf(nearest, -(a.z + (b.z - a.z) * u + (c.z - a.z) * v))
                    }
                }
                assertTrue("$name ${sign.place}: ${nearest * 1000} mm", nearest in 0.0055f..0.012f)
                assertTrue("$name ${sign.place}: ${sign.depth}", sign.depth in 0.006f..TrainBoardAnchors.DEEPEST + 0.006f)
            }
        }
    }

    /**
     * Decision 2375's rule: looked at straight on, every lamp ahead is [TrainBoardAnchors.FROM_LAMP] or more
     * outside a front sign. Worked out here by itself: places all over each lamp's triangles.
     */
    @Test
    fun aSignCoversNoLamp() {
        for ((name, found) in signs) {
            if (!name.endsWith("_cab") || !TrainBoardAnchors.hasFront(name)) continue
            val sign = found.first { it.place == Place.FRONT }
            val mesh = meshes.getValue(name)
            val vertices = mesh.vertices.slice().order(ByteOrder.nativeOrder())
            val indices = mesh.indices.slice().order(ByteOrder.nativeOrder())
            var lamps = 0
            var nearest = Float.POSITIVE_INFINITY
            for ((triangle, one) in triangles(mesh).withIndex()) {
                val (surface, corners) = one
                val at = indices.getInt(triangle * 12) * 36
                // How far its normal is towards the front.
                val ahead = 2 * (vertices.getShort(at + 18) / 32_767f) * (vertices.getShort(at + 14) / 32_767f)
                if (!TrainBoardAnchors.isLamp(name, surface, vertices.getInt(at + 20)) || corners.any { it.x < sign.centre.x - 3 } || ahead <= 0.01f) continue
                lamps += 1
                for (u in 0..8) for (v in 0..8 - u) {
                    val (a, b, c) = corners
                    fun mix(p: Float, q: Float, r: Float) = p + (q - p) * (u / 8f) + (r - p) * (v / 8f)
                    val p = Point(mix(a.x, b.x, c.x), mix(a.y, b.y, c.y), mix(a.z, b.z, c.z)).minus(sign.centre)
                    nearest = minOf(nearest, maxOf(abs(p.dot(sign.right)) - sign.width / 2, abs(p.dot(sign.up)) - sign.height / 2))
                }
            }
            assertTrue("$name has lamps ahead", lamps > 0)
            assertTrue("$name: ${nearest * 100} cm from a lamp", nearest >= TrainBoardAnchors.FROM_LAMP - 1e-4f)
            println("$name: $lamps lamp triangles, the nearest ${nearest * 100} cm from its sign")
        }
    }

    /** What is taken for a lamp is what iOS takes for one, by its own source. */
    @Test
    fun aLampIsWhatIosSaysItIs() {
        fun source(name: String) = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name.swift").readText()
        fun colour(file: String, name: String) = Regex("""static let $name = (?:Map3DColor\.rgb|rgbColor)\(0x([0-9A-F]{6})\)""").find(source(file))!!.groupValues[1].toInt(16)
        fun packed(hex: Int, share: Float = 1f) = listOf(16, 8, 0).withIndex().sumOf { (n, shift) -> Math.round((hex shr shift and 0xFF) * share) shl (8 * n) } or (0xFF shl 24)
        val lights = source("Map3DTrainLights")
        assertTrue("Map3DTrainStyle.headlamp, Map3DColor.shaded(Map3DTrainStyle.headlamp, 0.72)," in lights)
        assertTrue("Map3DPalette.lantern, Map3DColor.shaded(Map3DPalette.lantern, 0.6), Map3DPalette.tunnelLamp," in lights)
        val head = colour("Map3DModels", "headlamp")
        val red = colour("Map3DBuildings", "lantern")
        val lenses = setOf(packed(head), packed(head, 0.72f), packed(red), packed(red, 0.6f), packed(colour("Map3DKit/Map3DPalette", "tunnelLamp")))
        assertEquals(lenses, TrainBoardAnchors.LENS_COLOURS)
        val glowing = Map3DShaderContract.SURF_GLOWING
        for (lens in lenses) assertTrue(TrainBoardAnchors.isLamp("set-emu900-head", 0, lens) && TrainBoardAnchors.isLamp("emu3000_cab", 0, lens))
        assertFalse(TrainBoardAnchors.isLamp("set-emu900-head", 0, packed(0x141414)))
        // Sets that paint their doors or a band in a lens's red: what glows alone.
        for (set in listOf(Regex("""key = "(\w+)"""").find(source("Map3DFukuokaKaizukaLine"))!!.groupValues[1], Regex("""key = "(\w+)"""").find(source("Map3DHanshin1000"))!!.groupValues[1], "BLUE")) {
            for (name in listOf("set-$set-head", "set-${set}Far-head")) {
                assertFalse(name, TrainBoardAnchors.isLamp(name, 0, packed(red)))
                assertTrue(name, TrainBoardAnchors.isLamp(name, glowing, packed(red)))
            }
        }
    }

    /**
     * Decision 2387: no side sign lies over a passenger window, not by a centimetre. Worked out here by itself, in
     * Double: what of each window's triangles is inside a sign, looked at straight on, has no area.
     */
    @Test
    fun aSideSignCoversNoPassengerWindow() {
        var near = 0
        for ((name, found) in signs) for (sign in found) {
            if (sign.place == Place.FRONT) continue
            val out = if (sign.place == Place.LEFT) 1 else -1
            // The sign in iOS's axes, as the windows are: x ahead, y left, z up.
            fun ios(p: Point) = Point(p.x, -p.z, p.y)
            val centre = ios(sign.centre)
            val right = ios(sign.right)
            val up = ios(sign.up)
            val w = sign.width / 2.0
            val h = sign.height / 2.0
            for (corners in TrainBoardAnchors.passengerWindows(meshes.getValue(name), out)) {
                var part = corners.map { p -> p.minus(centre).let { doubleArrayOf(it.dot(right).toDouble(), it.dot(up).toDouble()) } }
                if (part.none { it[0] < w } || part.none { it[0] > -w } || part.none { it[1] < h } || part.none { it[1] > -h }) continue
                near += 1
                for (cut in listOf<(DoubleArray) -> Double>({ w - it[0] }, { it[0] + w }, { h - it[1] }, { it[1] + h })) {
                    val kept = ArrayList<DoubleArray>()
                    for ((index, a) in part.withIndex()) {
                        val b = part[(index + 1) % part.size]
                        val here = cut(a)
                        val there = cut(b)
                        if (here >= 0) kept += a
                        if ((here >= 0) != (there >= 0)) kept += (here / (here - there)).let { t -> doubleArrayOf(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t) }
                    }
                    part = kept
                    if (part.isEmpty()) break
                }
                var area = 0.0
                for ((index, a) in part.withIndex()) part[(index + 1) % part.size].let { b -> area += a[0] * b[1] - b[0] * a[1] }
                assertTrue("$name ${sign.place}: over a window by ${abs(area) / 2} m²", abs(area) / 2 <= 1e-6)
            }
        }
        println("Decision 2387: $near window triangles near a side sign, none under one")
    }

    /** Decision 2387: which trains have no sign in front and which show every colour is iOS's, by its own source. */
    @Test
    fun theRulesAreWhatIosSays() {
        val source = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DTrainBoardAnchors.swift").readText()
        fun list(name: String): Set<String> {
            val body = Regex("""static let $name = \[([^\]]*)\]""").find(source)!!.groupValues[1]
            return Regex(""""(\w+)"""").findAll(body).map { it.groupValues[1] }.toSet()
        }
        assertEquals(list("noFront") + list("hauled") + setOf("finlandIntercity", "finlandIntercitySr3"), TrainBoardAnchors.NO_FRONT)
        assertEquals(list("fullColour"), TrainBoardAnchors.FULL_COLOUR)
        for (key in TrainBoardAnchors.FULL_COLOUR) {
            assertTrue(key, TrainBoardAnchors.isFullColour("set-$key-head") && TrainBoardAnchors.isFullColour("set-${key}Far-tail"))
        }
        assertTrue(TrainBoardAnchors.isFullColour("emu3000_cab") && TrainBoardAnchors.isFullColour("emu3000_mid"))
        assertFalse(TrainBoardAnchors.isFullColour("tymetro_2000_cab") || TrainBoardAnchors.isFullColour("set-taroko-head") || TrainBoardAnchors.isFullColour("x"))
        // The APK's EMU3000 is drawn with white letters, its airport trains with amber.
        for ((name, found) in signs) for (sign in found) assertEquals(name, name.startsWith("emu3000"), sign.isFullColour)
        assertEquals(0xFFF6E8, TrainBoardMesh.WHITE)
        assertTrue(Regex("""static let boardWhite = Map3DColor\.rgb\(0xFFF6E8\)""").containsMatchIn(
            StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DTrainBoards.swift").readText(),
        ))
        // White box and white letters carry `0xFFF6E8` (RGB in vertex bytes 20..22).
        for (mesh in listOf(TrainBoardMesh.box(TrainBoardMesh.WHITE), TrainBoardMesh.letters(TrainBoardGlyphFileTest.glyphs.layout("左營"), TrainBoardMesh.WHITE))) {
            val vertices = mesh.vertices.slice().order(ByteOrder.nativeOrder())
            assertEquals(mesh.name, listOf(0xFF, 0xF6, 0xE8), (20..22).map { vertices.get(it).toInt() and 0xFF })
        }
    }

    @Test
    fun aSignsMatrixKeepsItsHand() {
        val sign = signs.getValue("emu3000_cab").first()
        val m = FloatArray(16)
        sign.write(m, 2f, 3f, 0.5f, off = 0.25f)
        fun column(at: Int) = Point(m[at], m[at + 1], m[at + 2])
        assertEquals(2f, sqrt(column(0).dot(column(0))), 1e-4f)
        assertEquals(3f, sqrt(column(4).dot(column(4))), 1e-4f)
        assertEquals(0.5f, column(8).dot(sign.normal), 1e-4f)
        assertEquals(0.25f, column(12).minus(sign.centre).dot(sign.normal), 1e-4f)
        assertEquals(1f, m[15], 0f)
        val (r, u) = sign.right to sign.up
        val out = Point(r.y * u.z - r.z * u.y, r.z * u.x - r.x * u.z, r.x * u.y - r.y * u.x)
        assertEquals("not mirrored", 1f, out.dot(sign.normal), 1e-4f)
    }

    @Test
    fun aCarWithNoClearPlaceHasNone() {
        val empty = ByteBuffer.allocateDirect(0)
        assertEquals(emptyList<TrainBoardSign>(), TrainBoardAnchors.of(PackedMesh3D("set-x-head", 0, 0, 0f, 0f, 0f, 0f, 0f, 0f, empty, empty), isCab = true))
        val cab = meshes.getValue("tymetro_2000_cab")
        assertEquals("no doors known", listOf(Place.FRONT), TrainBoardAnchors.of(cab, isCab = true, doors = emptyList()).map { it.place })
        assertEquals(emptyList<TrainBoardSign>(), TrainBoardAnchors.of(cab, isCab = false, doors = emptyList()))
        for (name in listOf("set-highSpeed-head", "set-STEAMFar-single", "set-finlandIntercityFar-head", "emu3000_cab", "set-emu3000Far-head", "set-taroko-head", "set-n700s-head")) {
            assertFalse(name, TrainBoardAnchors.hasFront(name))
        }
        for (name in listOf("tymetro_2000_cab", "set-emu900Far-head", "set-taoyuanAirport2000-head")) assertTrue(name, TrainBoardAnchors.hasFront(name))
        assertEquals("the EMU3000's cab, as iOS's", listOf(Place.LEFT, Place.RIGHT), signs.getValue("emu3000_cab").map { it.place })
    }
}
