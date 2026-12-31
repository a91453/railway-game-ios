package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.sqrt
import io.github.a91453.railwaygame.Map3DRoadBedEngine as Bed
import io.github.a91453.railwaygame.Map3DRoadBridgeBuilderEngine as Bridge
import io.github.a91453.railwaygame.Map3DRoadBridgePiersEngine as Piers

/**
 * Decision 2425: [Map3DRoadBridgePiersEngine] and the narrow water of [Map3DRoadBridgeBuilderEngine] against
 * `Map3DRoadBridgePiers.swift` and `Map3DRoadBridgeBuilder.swift`. The three sweeps are Swift's
 * `Map3DRoadBridgePiersAndroidSweepTests`, which locks the same hashes.
 */
class Map3DRoadBridgePiersEngineTest {
    private val look = Bed.ElevatedLook.ROAD_BRIDGE

    // region What both platforms share

    /** Numbers in a fixed order, the same in Swift. */
    private class Dice(var state: UInt) {
        fun next(count: Int): Int {
            state = state * 1_664_525u + 1_013_904_223u
            return ((state shr 8) % count.toUInt()).toInt()
        }
    }

    /** FNV-1a, 64 bits, of whole words. */
    private class Words {
        var hash = 0xcbf29ce484222325uL
        fun add(word: UInt) {
            hash = (hash xor word.toULong()) * 0x100000001b3uL
        }

        fun add(number: Float) = add(number.toRawBits().toUInt())
        override fun toString(): String = hash.toString(16)
    }

    private fun bits(v: Float): UInt = v.toRawBits().toUInt()
    private fun bits(v: Double): ULong = v.toRawBits().toULong()
    private fun bits(p: Bed.Vec3): String = "${bits(p.x)} ${bits(p.y)} ${bits(p.z)}"

    private fun check(name: String, lines: List<String>, count: Int, locked: String) {
        var hash = 0xcbf29ce484222325uL
        for (byte in lines.joinToString("\n").encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        println("[2425] $name: ${lines.size} lines, ${hash.toString(16)}")
        System.getenv("PIER_SWEEP_DUMP")?.let { File(it, "$name-kotlin.txt").writeText(lines.joinToString("\n")) }
        assertEquals(name, count, lines.size)
        assertEquals("$name: change Swift's sweep with it", locked, hash.toString(16))
    }

    // endregion

    // region The Swift source

    @Test
    fun swiftSourceIsTheOnePorted() {
        assertEquals(
            "Map3DRoadBridgePiers.swift changed: port the change, then these",
            "c2dc6cb52304f0718e869131f2c468465f341db3268edd8399f18224480cdf93" to "245f02ade49199898325409f450752e67b3473f38df50d87b232122927cdb968",
            ElevatedRoadScenes.hashes("Map3DRoadBridgePiers.swift"),
        )
    }

    /** Every `static let` of `Map3DRoadBridgePiers`, and every number of `Map3DElevatedLook.roadBridge`, read from Swift. */
    @Test
    fun constantsAreSwifts() {
        val source = ElevatedRoadScenes.swift("Map3DRoadBridgePiers.swift")
        fun constant(name: String) = ElevatedRoadScenes.constant(source, name)
        val numbers = mapOf(
            "nearest" to Piers.NEAREST, "parallel" to Piers.PARALLEL, "twinMergeReach" to Piers.TWIN_MERGE_REACH, "twinParallel" to Piers.TWIN_PARALLEL,
            "twinMaxHeightDiff" to Piers.TWIN_MAX_HEIGHT_DIFF, "minUnderside" to Piers.MIN_UNDERSIDE, "maxTwinColumn" to Piers.MAX_TWIN_COLUMN,
            "minPierSpacing" to Piers.MIN_PIER_SPACING, "twinDedupeSpacing" to Piers.TWIN_DEDUPE_SPACING, "waterClear" to Piers.WATER_CLEAR, "cell" to Piers.CELL,
        )
        for ((name, value) in numbers) assertEquals(name, constant(name).toFloat(), value, 0f)
        val derived = mapOf(
            "reach" to "Float = Map3DViaduct.neighbourReach",
            "slideOffsets" to "[Float] = [${Piers.SLIDE_OFFSETS.joinToString(", ") { it.toInt().toString() }}]",
            "widestReach" to "= (Map3DElevatedLook.roadBridge.column + reach) / 2 + waterClear",
            "maxSpan" to "= 2 * Double(Map3DElevatedLook.roadBridge.pierSpacing)",
            "roadClearance" to "Double = Map3DPierRoads.clear",
        )
        for ((name, text) in derived) assertTrue(name, Regex("""static let $name:? ${Regex.escape(text)}\n""").containsMatchIn(source))
        assertEquals(ElevatedRoadScenes.constant(ElevatedRoadScenes.swift("Map3DViaducts.swift"), "neighbourReach").toFloat(), Piers.REACH, 0f)
        assertEquals(ElevatedRoadScenes.constant(ElevatedRoadScenes.swift("Map3DPierRoads.swift"), "clear"), Piers.ROAD_CLEARANCE, 0.0)
        assertEquals(6.5f, Piers.WIDEST_REACH, 0f)
        assertEquals(76.0, Piers.MAX_SPAN, 0.0)
        val all = Regex("""static let (\w+)""").findAll(source).map { it.groupValues[1] }.toSet()
        assertEquals("a constant with no lock", numbers.keys + derived.keys + "roadBridge", all)

        val made = checkNotNull(Regex("""static let roadBridge = Map3DElevatedLook\(([^)]*)\)""").find(source)).groupValues[1]
        val parts = made.split(",").associate { it.substringBefore(":").trim() to it.substringAfter(":").trim() }
        val looks = mapOf(
            "girderDepth" to look.girderDepth, "parapet" to look.parapet, "pierSpacing" to look.pierSpacing, "column" to look.column,
            "capHeight" to look.capHeight, "capShare" to look.capShare, "capAlong" to look.capAlong,
        )
        for ((name, value) in looks) assertEquals(name, parts.getValue(name).toFloat(), value, 0f)
        assertEquals("Map3DPalette.concrete", parts["colour"])
        assertTrue(ElevatedRoadScenes.swift("Map3DKit/Map3DPalette.swift").contains("static let concrete = Map3DColor.rgb(0xCFCBC2)"))
        assertEquals(Bed.Color.rgb(0xCFCBC2u), look.colour)
        assertEquals("Map3DScene.Builder.concrete", parts["paint"])
        assertTrue(ElevatedRoadScenes.swift("Map3DSceneBuilder.swift").contains("static let concrete = Map3DPaint.tile(.concrete, 6)"))
        assertEquals(Bed.Paint.tile(Bed.Surface.CONCRETE, 6f), look.paint)
        assertEquals(looks.keys + listOf("colour", "paint"), parts.keys)

        val bridge = ElevatedRoadScenes.swift("Map3DRoadBridge.swift")
        assertEquals(ElevatedRoadScenes.constant(bridge, "narrowWater"), Bridge.NARROW_WATER, 0.0)
        assertTrue(bridge.contains("static let channelSide = Double(Map3DRoadBridgePiers.twinMergeReach) / 2"))
        assertEquals(11.0, Bridge.CHANNEL_SIDE, 0.0)
    }

    /** One `internal object`, nothing whose order or value differs from run to run, and what is left out says why. */
    @Test
    fun theEngineIsPure() {
        val source = StringsAndWiringTestSources.repositoryFile(
            "Android/app/src/main/kotlin/io/github/a91453/railwaygame/Map3DRoadBridgePiersEngine.kt",
        ).readText()
        assertEquals(1, Regex("""(?m)^internal object """).findAll(source).count())
        val code = source.replace(Regex("""(?s)/\*.*?\*/"""), "").replace(Regex("""//.*"""), "")
        for (banned in listOf("""(?<!Linked)Hash(Map|Set)\b""", """java\.util""", """System\.""", """Random""", """com\.google\.android\.filament""", """android\.""")) {
            assertFalse(banned, Regex(banned).containsMatchIn(code))
        }
        assertFalse("the joints are laid by their own rule", code.contains("xpansionJoint"))
        assertTrue("why the night lighting's mark is not ported", source.contains("`markRaisedDeck(along:)`: it only tells iOS's night lighting"))
    }

    // endregion

    // region G1: which piers stand, and where

    private class Strip(val low: Float, val high: Float) {
        fun holds(along: Float, room: Float): Boolean = along > low - room && along < high + room
    }

    private class DeckOfSet(val aside: Float, val back: Boolean, val over: Float, val link: Boolean, val level: Int)

    /** Swift's `testStandingIsAndroids`: 300 sets of piers, bit for bit. */
    @Test
    fun swiftGoldenSweepStanding() {
        val lines = mutableListOf<String>()
        val dice = Dice(2_425u)
        val seen = LinkedHashMap<String, Int>()
        fun count(what: String, holds: Boolean) {
            if (holds) seen[what] = (seen[what] ?: 0) + 1
        }
        for (number in 0 until 300) {
            val scene = number % 7
            val (hx, hz) = listOf(4f to 0f, 0f to 4f, 3f to 4f, -3f to 4f, 12f to 5f, 4f to -1f)[dice.next(6)]
            val length = sqrt(hx * hx + hz * hz)
            val ux = hx / length
            val uz = hz / length
            val startX = (100 + dice.next(800)).toFloat()
            val startZ = (100 + dice.next(800)).toFloat()
            val kind = listOf(Bed.RoadKind.MOTORWAY, Bed.RoadKind.TRUNK, Bed.RoadKind.PRIMARY, Bed.RoadKind.SECONDARY)[dice.next(4)]
            val top = (24 + dice.next(20)).toFloat()
            val slope = (dice.next(3) - 1).toFloat() * 0.03125f
            val decks = mutableListOf(DeckOfSet(0f, false, 0f, false, 1))
            when (scene) {
                1 -> decks.add(DeckOfSet((6 + dice.next(25)).toFloat() / 4f, dice.next(2) == 1, dice.next(5).toFloat() / 4f, false, 1))
                2 -> decks.add(DeckOfSet((28 + dice.next(64)).toFloat() / 4f, true, dice.next(11).toFloat() / 4f, false, 1))
                3 -> decks.add(DeckOfSet((20 + dice.next(28)).toFloat() / 4f, dice.next(2) == 1, dice.next(3).toFloat(), true, 1))
                4 -> decks.add(DeckOfSet(dice.next(3).toFloat(), dice.next(2) == 1, 6f, false, 2))
                5, 6 -> {
                    if (dice.next(3) > 0) decks.add(DeckOfSet((8 + dice.next(64)).toFloat() / 4f, true, 0f, false, 1))
                    if (dice.next(3) == 0) decks.add(DeckOfSet((-12 - dice.next(8)).toFloat() / 2f, false, 0f, false, 1))
                }
            }
            val count = 3 + dice.next(4)
            val total = (38 * count).toFloat()
            val tracks = mutableListOf<Strip>()
            val waters = mutableListOf<Strip>()
            val streets = mutableListOf<Strip>()
            if (dice.next(3) == 0) {
                val low = dice.next(38 * count).toFloat()
                tracks.add(Strip(low, low + 3f))
            }
            if (scene == 5) {
                val low = dice.next(38 * count).toFloat()
                waters.add(Strip(low, low + (5 + dice.next(76)).toFloat()))
            }
            if (scene == 6 || dice.next(4) == 0) {
                repeat(1 + dice.next(3)) {
                    val low = dice.next(38 * count).toFloat()
                    streets.add(Strip(low, low + (5 + dice.next(9)).toFloat()))
                }
            }
            fun along(p: Bed.Vec3): Float = (p.x - startX) * ux + (p.z - startZ) * uz
            fun height(p: Bed.Vec3): Float {
                val square = Bed.SwiftMath.floorFloatToInt(p.x / 16f) + 3 * Bed.SwiftMath.floorFloatToInt(p.z / 16f)
                return 20f + ((square % 5 + 5) % 5).toFloat() * 0.25f
            }
            fun wet(p: Bed.Vec3, column: Float): Float? = if (tracks.any { it.holds(along(p), column / 2f + 3f) }) null else height(p)
            fun dry(p: Bed.Vec3, column: Float): Float? = if (waters.any { it.holds(along(p), column / 2f + 2f) }) null else wet(p, column)
            val piers = Piers.Piers()
            val asked = mutableListOf<Piers.Request>()
            for ((row, deck) in decks.withIndex()) {
                val phase = dice.next(38).toFloat()
                val sign = if (deck.back) -1f else 1f
                val width = (6 + dice.next(12)).toFloat()
                fun place(s: Float): Bed.Vec3 = Bed.Vec3(startX + ux * s - uz * deck.aside, 0f, startZ + uz * s + ux * deck.aside)
                fun heightAt(s: Float): Float = top + deck.over + slope * s
                val forward = Bed.Vec3(hx * sign, slope * length * sign, hz * sign)
                if (number % 2 == 0) {
                    val from = place(-19f)
                    val to = place(total + 19f)
                    val a = Bed.Vec3(from.x, heightAt(-19f), from.z)
                    val b = Bed.Vec3(to.x, heightAt(total + 19f), to.z)
                    piers.addDeckSegment(Piers.DeckSegment(if (deck.back) b else a, if (deck.back) a else b, width, kind, deck.link, deck.level, row))
                }
                for (step in 0 until count) {
                    val s = phase + (38 * step).toFloat()
                    val foot = place(s)
                    val ground = dry(foot, look.column)
                    val slides = mutableListOf<Piers.Slide>()
                    for (offset in Piers.SLIDE_OFFSETS) {
                        if (dice.next(4) == 0) continue
                        val at = place(s + offset * sign)
                        slides.add(Piers.Slide(offset, at, heightAt(s + offset * sign), forward, at))
                    }
                    val isStill = dice.next(40) == 0
                    val request = Piers.Request(
                        foot = Bed.Vec3(foot.x, ground ?: 20f, foot.z), deckTop = heightAt(s), forward = if (isStill) Bed.Vec3(0f, 0f, 0f) else forward, width = width,
                        anchor = foot, kind = if (dice.next(8) == 0) null else kind, isRamp = deck.link, level = deck.level, deckId = row,
                        nominalValid = ground != null, slides = slides, blockedByWaterOnly = ground == null && wet(foot, look.column) != null,
                        station = (if (deck.back) total - s else s).toDouble(), stretch = if (number % 3 == 0) null else -38.0..total.toDouble() + 38.0,
                    )
                    piers.ask(request)
                    asked.add(request)
                }
            }
            val standing = piers.standing(look, ::dry, ::wet) { foot, _, halfAlong, halfAcross ->
                streets.none { it.holds(along(foot), maxOf(halfAlong, halfAcross)) }
            }
            lines.add("A $number ${asked.size} ${standing.size}")
            for (pier in standing) {
                lines.add(
                    "S $number ${bits(pier.foot)} ${bits(pier.deckTop)} ${bits(pier.lowTop)} ${bits(pier.forward)} " +
                        "${bits(pier.column)} ${bits(pier.cap)} ${bits(pier.anchor)} " +
                        "${pier.requests.joinToString(",")} ${if (pier.isTwinMerged) 1 else 0} ${bits(pier.slideOffset)}",
                )
                count("own", pier.requests.size == 1 && !pier.isTwinMerged && pier.slideOffset == 0f)
                count("own, slid", pier.requests.size == 1 && !pier.isTwinMerged && pier.slideOffset != 0f)
                count("wall", pier.requests.size == 2 && !pier.isTwinMerged && pier.slideOffset == 0f)
                count("wall, slid", pier.requests.size == 2 && !pier.isTwinMerged && pier.slideOffset != 0f)
                count("middle, by the deck", pier.isTwinMerged && pier.requests.size == 1 && pier.slideOffset == 0f)
                count("middle, slid", pier.isTwinMerged && pier.slideOffset != 0f)
                count("middle, by the pair", pier.isTwinMerged && pier.requests.size == 2)
                count("in the water", dry(pier.foot, pier.column) == null)
            }
            count("left out", standing.sumOf { it.requests.size } < asked.size)
        }
        println("[2425] standing: $seen")
        for (what in listOf("own", "own, slid", "wall", "wall, slid", "middle, by the deck", "middle, slid", "middle, by the pair", "in the water", "left out")) {
            assertTrue("the sweep has too few '$what': $seen", (seen[what] ?: 0) >= 5)
        }
        check("standing", lines, 2_287, "1e293c91aa75a36f")
    }

    // endregion

    // region G2: whole scenes

    /** The grounds of Swift's `Map3DRoadLevelDeckTests`. */
    private val grounds: List<(col: Int, row: Int) -> Int> = listOf(
        { _, _ -> 20 },
        { col, _ -> 20 + col },
        { col, _ -> 20 + 10 * col },
        { col, _ -> 20 + 25 * abs(col - 8) },
        { col, row -> 20 + (col * 7 + row * 13) % 29 },
    )

    /** Swift's `drawnGround(x:z:)` on one ground block, its corners 64 m apart. */
    private fun drawn(height: (col: Int, row: Int) -> Int): (Float, Float) -> Float {
        fun corner(row: Int, col: Int): Float = height(col.coerceIn(0, 16), row.coerceIn(0, 16)).toFloat()
        return { x, z ->
            val worldX = x.toDouble() * Bed.METRE / Bed.LAND_CELL_LENGTH
            val worldY = z.toDouble() * Bed.METRE / Bed.LAND_CELL_LENGTH
            val col = Bed.SwiftMath.floorInt(worldX)
            val row = Bed.SwiftMath.floorInt(worldY)
            val fx = (worldX - col.toDouble()).toFloat()
            val fy = (worldY - row.toDouble()).toFloat()
            val a = corner(row, col)
            val b = corner(row + 1, col)
            val c = corner(row + 1, col + 1)
            val d = corner(row, col + 1)
            if (fy >= fx) a + fx * (c - b) + fy * (b - a) else a + fx * (d - a) + fy * (c - d)
        }
    }

    /** A road, its line inside its tile ([laid]; its own points when `null`) and that line's points over water. */
    private class Way(
        val points: List<Pair<Double, Double>>,
        val level: Int = 0,
        val kind: Bed.RoadKind = Bed.RoadKind.TRUNK,
        val link: Boolean = false,
        val west: Double = 0.0,
        val east: Double = 1_024.0,
        val laid: List<Pair<Double, Double>>? = null,
        val wet: List<Pair<Double, Double>> = emptyList(),
    )

    private fun way(vararg points: Pair<Double, Double>, level: Int = 1, kind: Bed.RoadKind = Bed.RoadKind.TRUNK, link: Boolean = false, wet: List<Pair<Double, Double>> = emptyList()) =
        Way(points.toList(), level, kind, link, wet = wet)

    private fun streets(vararg xs: Double, kind: Bed.RoadKind = Bed.RoadKind.MINOR): List<Way> = xs.map { Way(listOf(it to 120.0, it to 900.0), kind = kind) }

    private fun run(from: Int, to: Int, z: Double): List<Pair<Double, Double>> = (from..to step 10).map { it.toDouble() to z }

    /** A creek 50 m wide and a river 110 m wide along [z]. */
    private fun rivers(z: Double) = run(440, 480, z) + run(600, 700, z)

    private val networks: List<List<Way>> = run {
        val motorway = Bed.RoadKind.MOTORWAY
        val primary = Bed.RoadKind.PRIMARY
        val tertiary = Bed.RoadKind.TERTIARY
        listOf(
            listOf(way(60.0 to 500.0, 940.0 to 500.0)) + streets(180.0, 300.0, 420.0, 540.0, 660.0, 780.0, 900.0),
            listOf(way(60.0 to 480.0, 940.0 to 480.0, kind = motorway), way(940.0 to 494.0, 60.0 to 494.0, kind = motorway)) + streets(200.0, 400.0, 600.0, 800.0),
            listOf(way(60.0 to 300.0, 900.0 to 700.0, kind = tertiary), way(60.0 to 305.0, 900.0 to 705.0, kind = tertiary)) + streets(150.0, 350.0, 550.0, 750.0),
            listOf(
                way(60.0 to 500.0, 940.0 to 500.0, level = 2, kind = motorway),
                way(560.0 to 500.0, 700.0 to 470.0, 860.0 to 400.0, level = 2, kind = motorway, link = true),
                way(860.0 to 400.0, 930.0 to 360.0, level = 0, kind = motorway, link = true),
            ) + streets(350.0, 500.0),
            listOf(way(60.0 to 500.0, 940.0 to 500.0, kind = primary), way(60.0 to 503.0, 940.0 to 503.0, level = 2, kind = motorway)) + streets(250.0, 500.0, 750.0),
            listOf(way(60.0 to 700.0, 940.0 to 700.0, wet = rivers(700.0)), way(940.0 to 716.0, 60.0 to 716.0, wet = rivers(716.0).reversed())) +
                streets(200.0, 400.0, 560.0, 800.0),
            listOf(way(60.0 to 340.0, 500.0 to 340.0, 940.0 to 420.0), way(60.0 to 341.0, 500.0 to 341.0, level = 0, kind = Bed.RoadKind.SECONDARY)) +
                streets(155.0, 231.0, 421.0, 700.0, kind = primary) + streets(439.0, kind = Bed.RoadKind.TRUNK),
            listOf(way(60.0 to 520.0, 940.0 to 480.0, kind = primary), way(60.0 to 300.0, 940.0 to 300.0, level = 0, kind = Bed.RoadKind.SECONDARY)) +
                streets(200.0, 450.0, 800.0),
            listOf(
                way(100.0 to 200.0, 100.0 to 200.0, 400.0 to 200.0, 400.0 to 200.0, 800.0 to 260.0), way(300.0 to 300.0),
                way(100.0 to 600.0, 900.0 to 600.0, kind = primary), way(100.0 to 600.0, 900.0 to 600.0, kind = primary),
                Way(listOf(60.0 to 800.0, 520.0 to 800.0), 1, east = 500.0, laid = listOf(60.0 to 800.0, 500.0 to 800.0)),
                Way(listOf(485.0 to 800.0, 940.0 to 800.0), 1, west = 500.0, laid = listOf(500.0 to 800.0, 940.0 to 800.0)),
            ) + streets(170.0, 370.0, 570.0, 770.0),
        )
    }

    private fun map(ways: List<Way>): Bed.BaseMapInput {
        fun line(points: List<Pair<Double, Double>>) = points.map { Bed.Point(it.first, it.second) }
        val laid = ways.filter { it.points.size >= 2 }
        return Bed.BaseMapInput(
            roads = ways.map { Bed.Road(it.kind, it.link, line(it.points), Bed.Bounds(it.west, 0.0, it.east, 1_024.0), it.level) },
            groundRoads = laid.filter { it.level == 0 }.map { Bed.GroundRoad(it.kind, line(it.laid ?: it.points), it.link) },
            bridges = laid.filter { it.level > 0 }.map { Bed.BridgeInput(it.kind, it.level, line(it.laid ?: it.points), it.link, line(it.wet)) },
        )
    }

    /** Track north to south: on the ground at x = 300, on a viaduct 12 m up at x = 620. */
    private fun track(ground: (Float, Float) -> Float): Bed.TrackCover = Bed.TrackCover.fromPieces(
        listOf(300f to 0.85f, 620f to 12f).flatMap { (x, over) ->
            List(50) { step ->
                val from = (100 + step * 16).toFloat()
                val to = from + 16f
                Bed.TrackPiece(
                    Bed.Vec3(x, ground(x, from) + over, from), Bed.Vec3(x, ground(x, to) + over, to), ground(x, from), ground(x, to),
                    opensBefore = step == 0, opensAfter = step == 49, isViaduct = over > 1f,
                )
            }
        },
    )

    /** What [ways] stand on, built as `addBaseMap` builds it. */
    private fun built(
        map: Bed.BaseMapInput,
        ground: (Float, Float) -> Float = { _, _ -> 20f },
        track: Bed.TrackCover = Bed.TrackCover(),
        bedded: Boolean = false,
        arches: List<Bridge.ArchBridgeInput> = emptyList(),
        cables: (Float, Float) -> Boolean = { _, _ -> false },
    ): Pair<Piers.Builder, Bridge.Builder> {
        val bed = Bed.Builder(drawnGround = ground, trackCover = track)
        if (bedded) bed.roadBed = bed.buildRoadBed(map)
        val bridges = Bridge.Builder(drawnGround = ground, trackCover = track, roadBed = bed.roadBed, archBridges = { arches }, hangsFromCables = cables)
        bridges.roadBridges = bridges.bridgeDecks(map)
        val piers = Piers.Builder(bridges, bed)
        piers.addRoadBridges(map.roads)
        return piers to bridges
    }

    /** Swift's `testRoadBridgesAreAndroids`: every chunk's vertices and every pier's foot, bit for bit. */
    @Test
    fun swiftGoldenSweepScenes() {
        val lines = mutableListOf<String>()
        var sunk = 0
        var faces = 0
        for ((ground, height) in grounds.withIndex()) {
            val drawn = drawn(height)
            for ((number, ways) in networks.withIndex()) {
                for (bedded in 0..1) {
                    val (made, _) = built(map(ways), drawn, if (number == 7) track(drawn) else Bed.TrackCover(), bedded == 1)
                    val feet = Words()
                    for (foot in made.pierFeet) for (v in listOf(foot.x, foot.y, foot.z)) feet.add(v)
                    lines.add("N $ground $number $bedded ${made.pierFeet.size} $feet")
                    for (key in made.meshes.keys.sorted()) {
                        val mesh = made.meshes.getValue(key)
                        val words = Words()
                        for (v in mesh.vertices) {
                            for (value in listOf(v.x, v.y, v.z, v.nx, v.ny, v.nz, v.u, v.v, v.layer)) words.add(value)
                            words.add(v.color)
                        }
                        for (index in mesh.indices) words.add(index)
                        lines.add("M $ground $number $bedded ${key.column} ${key.row} ${mesh.vertices.size} ${mesh.indices.size} $words")
                        sunk += checkFaces(mesh, "$ground $number $bedded $key")
                        faces += mesh.indices.size / 3
                    }
                }
            }
        }
        println("[2425] scenes: $sunk of $faces faces are of a wall sunk in the ground")
        check("scenes", lines, 308, "be2f4b192466d12d")
    }

    /**
     * Every face is wound the way its normal looks: nothing is drawn from behind. But for a ramp's wall where the
     * ground beside it is higher than the ramp's edge: its foot is over its top there, as on iOS, and that part of it
     * lies in the ground. Returns how many of those there are.
     */
    private fun checkFaces(mesh: Bed.Mesh, name: String): Int {
        var sunk = 0
        for (start in mesh.indices.indices step 3) {
            val (a, b, c) = List(3) { mesh.vertices[mesh.indices[start + it].toInt()] }
            val turn = (b.position - a.position).cross(c.position - a.position)
            if (turn.dot(Bed.Vec3(a.nx, a.ny, a.nz)) >= 0f) continue
            val quad = mesh.vertices.subList(start / 6 * 4, start / 6 * 4 + 4)
            assertTrue("$name: a face looks the other way at $a", quad[0].y > quad[3].y || quad[1].y > quad[2].y)
            sunk += 1
        }
        return sunk
    }

    // endregion

    // region G3: narrow water

    private val creeks: List<Way> = listOf(
        way(60.0 to 300.0, 460.0 to 300.0, wet = run(410, 460, 300.0)), way(460.0 to 300.0, 900.0 to 300.0, wet = run(460, 480, 300.0)),
        way(60.0 to 400.0, 460.0 to 400.0, wet = run(430, 460, 400.0)), way(900.0 to 400.0, 460.0 to 400.0, wet = run(460, 480, 400.0).reversed()),
        way(60.0 to 500.0, 460.0 to 500.0, wet = run(440, 460, 500.0)), way(460.0 to 500.0, 490.0 to 500.0, wet = run(460, 480, 500.0)),
        way(490.0 to 500.0, 900.0 to 500.0, wet = run(490, 490, 500.0)),
        way(100.0 to 600.0, 300.0 to 600.0, 300.0 to 800.0, wet = run(280, 300, 600.0) + listOf(300.0 to 610.0, 300.0 to 620.0)),
        way(400.0 to 620.0, 940.0 to 620.0, wet = run(420, 490, 620.0) + run(600, 680, 620.0) + run(800, 800, 620.0)),
        way(500.0 to 700.0, 680.0 to 940.0, wet = (4..8).map { 500.0 + it * 6.0 to 700.0 + it * 8.0 }),
        way(800.0 to 800.0, 820.0 to 800.0, wet = run(800, 820, 800.0)), way(820.0 to 800.0, 810.0 to 815.0, wet = listOf(820.0 to 800.0, 815.0 to 808.0)),
        way(810.0 to 815.0, 800.0 to 800.0, wet = listOf(810.0 to 815.0, 805.0 to 807.0)),
    )

    /** Swift's `testNarrowWaterIsAndroids`: each stretch of it, and whether 2,000 points are over it. */
    @Test
    fun swiftGoldenSweepNarrowWater() {
        val lines = mutableListOf<String>()
        val bridges = Bridge.Builder(drawnGround = { _, _ -> 20f }).bridgeDecks(map(creeks))
        for (key in bridges.channels.keys.sorted()) {
            for (channel in bridges.channels.getValue(key)) {
                lines.add("C ${key.column} ${key.row} ${bits(channel.a.x)} ${bits(channel.a.z)} ${bits(channel.b.x)} ${bits(channel.b.z)}")
            }
        }
        val dice = Dice(3u)
        for (number in 0 until 2_000) {
            val way = creeks[dice.next(creeks.size)]
            val near = way.wet[dice.next(way.wet.size)]
            val x = near.first.toFloat() + (dice.next(161) - 80).toFloat() / 4f
            val z = near.second.toFloat() + (dice.next(161) - 80).toFloat() / 4f
            val within = listOf(0f, 3f, 3.8f, 6.5f)[dice.next(4)]
            lines.add("W $number ${if (bridges.isOverNarrowWater(x, z, within)) 1 else 0}")
        }
        check("water", lines, 2_067, "e631014e534ed784")
    }

    /** A river a tile's edge cuts in two is one river, a creek so cut is one creek, and a wide one is none. */
    @Test
    fun narrowWaterIsEightyMetresOrLess() {
        fun wet(vararg ways: Way) = Bridge.Builder().bridgeDecks(map(ways.toList())).channels.values.flatten().toSet()
        assertTrue("90 m in two", wet(creeks[0], creeks[1]).isEmpty())
        assertEquals("70 m in two", 2, wet(creeks[2], creeks[3]).size)
        assertEquals("one bridge's part alone is narrow", 1, wet(creeks[0]).size)
        assertEquals(run(420, 490, 0.0), Bridge.narrowWater((run(420, 490, 0.0) + run(600, 680, 0.0)).map { Bed.Point(it.first, it.second) }).map { it.x to it.z })
        assertFalse(Bridge.RoadBridges().isOverNarrowWater(0f, 0f, 100f))
    }

    // endregion

    // region What a deck costs, and which way it faces

    /** A straight kilometre on level ground is one long piece in each chunk: at most 400 vertices of girder and parapets. */
    @Test
    fun aStraightKilometreIsAFewPieces() {
        // Held level all along: it has a street under it every 100 m.
        val bounds = Bed.Bounds(0.0, 0.0, 1_400.0, 1_024.0)
        val deck = ElevatedRoadScenes.road(listOf(100.0 to 500.0, 1_300.0 to 500.0), 1, bounds = bounds)
        val roads = listOf(deck) + (100..1_300 step 100).map { ElevatedRoadScenes.road(listOf(it.toDouble() to 20.0, it.toDouble() to 1_000.0), kind = Bed.RoadKind.MINOR, bounds = bounds) }
        val bridges = ElevatedRoadScenes.builder(roads)
        val made = Piers.Builder(bridges, Bed.Builder())
        made.addRoadBridges(roads)
        val total = made.meshes.values.sumOf { it.vertices.size }
        val piers = made.pierFeet.size * 36
        val length = 1_200.0
        println("[2425] a straight ${length.toInt()} m: ${total - piers} vertices of girder and parapets, ${made.pierFeet.size} piers of 36")
        assertTrue("$total", (total - piers) / length * 1_000 <= 400.0)
        assertEquals("one every 38 m from 19 m on", 32, made.pierFeet.size)
    }

    @Test
    fun aPierIsThirtySixVerticesAndAPieceOfDeckForty() {
        val girder = Bed.Mesh()
        Piers.addGirder(girder, listOf(Bed.Vec3(0f, 10f, 0f), Bed.Vec3(100f, 10f, 0f)), 13f, look)
        assertEquals(16 + 24, girder.vertices.size)
        assertEquals((8 + 12) * 3, girder.indices.size)
        assertEquals(0, checkFaces(girder, "girder"))
        // Its underside looks down, where the street sees it.
        val under = 10f - 0.04f - look.girderDepth
        assertTrue(girder.vertices.any { it.ny < -0.99f && abs(it.y - under) < 1e-3f })
        assertTrue(girder.vertices.none { it.ny < -0.99f && abs(it.y - under) > 1e-3f })
        val pier = Bed.Mesh()
        val standing = Piers.Standing(Bed.Vec3(0f, 0f, 0f), 10f, 10f, Bed.Vec3(1f, 0f, 0f), 2f, 11f, Bed.Vec3(0f, 0f, 0f), listOf(0))
        assertTrue(Piers.addPier(pier, standing, look))
        assertEquals(36, pier.vertices.size)
        assertEquals(54, pier.indices.size)
        assertEquals(0, checkFaces(pier, "pier"))
        // Every side of the column looks away from its middle.
        for (v in pier.vertices) if (abs(v.ny) < 0.1f) assertTrue("$v", v.x * v.nx + v.z * v.nz > 0f)
        assertFalse("no room for it", Piers.addPier(pier, standing.copy(deckTop = 3f, lowTop = 3f), look))
        assertEquals(36, pier.vertices.size)
    }

    /** A ramp's walls look out from the road on both sides, their feet 0.3 m in the ground. */
    @Test
    fun aRampsWallsFaceOut() {
        val roads = listOf(ElevatedRoadScenes.road(listOf(300.0 to 500.0, 700.0 to 500.0), 1)) +
            listOf(ElevatedRoadScenes.road(listOf(700.0 to 500.0, 1_000.0 to 500.0))) + ElevatedRoadScenes.streets
        val made = Piers.Builder(ElevatedRoadScenes.builder(roads), Bed.Builder())
        made.addRoadBridges(roads)
        val walls = made.meshes.values.flatMap { it.vertices }.filter { abs(it.y - (ElevatedRoadScenes.GROUND - 0.3f)) < 1e-3f }
        assertTrue(walls.any { it.z < 500f } && walls.any { it.z > 500f })
        for (v in walls) assertTrue("$v", (v.z - 500f) * v.nz > 0f)
    }

    // endregion

    // region Where Swift's rules are easily copied wrong

    private fun distance(a: Bed.Vec3, b: Bed.Vec3): Float = hypot(a.x - b.x, a.z - b.z)

    /** Two decks meet one pier only when both are laid before any stands. */
    @Test
    fun twoCarriagewaysShareTheirPiersOnlyInOneCall() {
        val map = map(networks[1])
        val (together, bridges) = built(map)
        val apart = Piers.Builder(bridges, Bed.Builder())
        for (road in map.roads) apart.addRoadBridges(listOf(road))
        assertTrue(together.pierFeet.all { abs(it.z - 487f) < 0.1f })
        assertEquals(2 * together.pierFeet.size, apart.pierFeet.size)
    }

    /** A pier slid over a chunk's edge is drawn by the chunk it moved to, once, wherever its road was cut. */
    @Test
    fun aPierSlidIntoTheNextChunkIsDrawnThereAlone() {
        // Piers at 66 + 19 + 38 n: the one at 503 over a street slides 10 m, past the edge at 512.
        val ways = listOf(way(66.0 to 300.0, 940.0 to 300.0)) + streets(200.0, 350.0, 650.0, 800.0) + streets(500.0, kind = Bed.RoadKind.TRUNK)
        val (made, bridges) = built(map(ways))
        val slid = made.pierFeet.single { it.x > 500f && it.x < 530f }
        assertEquals(513f, slid.x, 0.01f)
        fun drawnIn(meshes: Map<Bed.ChunkKey, Bed.Mesh>) = meshes.filterValues { mesh -> mesh.vertices.any { it.y == slid.y && abs(it.x - slid.x) < 1.1f } }.keys
        assertEquals(setOf(Bed.ChunkKey(1, 0)), drawnIn(made.meshes))
        // Each chunk of a scene built with only what lies round it draws the same.
        val again = Piers.Builder(bridges, Bed.Builder())
        again.addRoadBridges(map(ways).roads.filterNot { it.points[0].x == 200.0 })
        assertEquals(made.pierFeet, again.pierFeet)
        assertEquals(made.meshes.getValue(Bed.ChunkKey(1, 0)).vertices, again.meshes.getValue(Bed.ChunkKey(1, 0)).vertices)
    }

    /**
     * A viaduct cut where a tile ends: each part counts its piers from its own first point, as Swift's do, so the two
     * nearest the cut may stand closer than [Piers.MIN_PIER_SPACING]. How often, measured and not wished for: a mend is
     * for both platforms at once (decision 2425), and changes these numbers.
     */
    @Test
    fun piersAtATilesEdgeAreAsSwiftsNotSpacedAnew() {
        var nearest = Float.POSITIVE_INFINITY
        var close = 0
        for (past in 0 until 38) {
            val ways = listOf(
                Way(listOf(60.0 to 800.0, 520.0 to 800.0), 1, east = 500.0, laid = listOf(60.0 to 800.0, 500.0 to 800.0)),
                Way(listOf(480.0 - past to 800.0, 940.0 to 800.0), 1, west = 500.0, laid = listOf(500.0 to 800.0, 940.0 to 800.0)),
            ) + streets(170.0, 370.0, 570.0, 770.0)
            val xs = built(map(ways)).first.pierFeet.map { it.x }.sorted()
            val gap = xs.zipWithNext { a, b -> b - a }.min()
            nearest = minOf(nearest, gap)
            if (gap < Piers.MIN_PIER_SPACING) close += 1
        }
        println("[2425] at a tile's edge: the nearest two piers $nearest m apart, under 12 m in $close of 38 phases")
        assertEquals(3f, nearest, 0.01f)
        assertEquals(9, close)
    }

    /** Points drawn twice, a road of one point or of no length, and a road drawn twice draw nothing broken. */
    @Test
    fun oddRoadsAreNoTrouble() {
        val plain = listOf(way(100.0 to 200.0, 800.0 to 200.0)) + streets(170.0, 370.0, 570.0, 770.0)
        val twice = listOf(way(100.0 to 200.0, 100.0 to 200.0, 800.0 to 200.0, 800.0 to 200.0)) + streets(170.0, 370.0, 570.0, 770.0)
        assertEquals(built(map(plain)).first.pierFeet, built(map(twice)).first.pierFeet)
        val odd = built(map(plain + way(300.0 to 200.0) + way(300.0 to 200.0, 300.0 to 200.0) + Way(emptyList(), 1))).first
        assertEquals(built(map(plain)).first.pierFeet, odd.pierFeet)
        val same = built(map(listOf(plain[0]) + plain)).first
        // The second of two on one line has piers of its own in the same places, as Swift's has.
        assertEquals(36 to 18, same.pierFeet.size to same.pierFeet.toSet().size)
        for (mesh in odd.meshes.values + same.meshes.values) {
            checkFaces(mesh, "odd")
            assertTrue(mesh.vertices.all { it.x.isFinite() && it.y.isFinite() && it.z.isFinite() })
        }
    }

    /** No pier stands under a landmark's deck or one hung from cables, once the engine is told of it. */
    @Test
    fun noneStandsUnderALandmarksBridge() {
        val map = map(networks[0])
        val arch = Bridge.ArchBridgeInput(100f, 29f, Bed.Vec3(400f, 0f, 500f), pointAt = { Bed.Vec3(400f + it, 0f, 500f) }, covers = { x, _ -> abs(x - 400f) <= 100f })
        fun between(made: Pair<Piers.Builder, Bridge.Builder>) = made.first.pierFeet.count { it.x > 300f && it.x < 500f }
        assertTrue(between(built(map)) >= 5)
        assertEquals(0, between(built(map, arches = listOf(arch))))
        assertEquals(0, between(built(map, cables = { x, _ -> abs(x - 400f) <= 100f })))
    }

    /** A road bed of another scene is refused: the piers would stand on one ground and the deck on another. */
    @Test(expected = IllegalArgumentException::class)
    fun oneSceneHasOneRoadBed() {
        val map = map(networks[0])
        val bed = Bed.Builder(drawnGround = { _, _ -> 20f })
        val bridges = Bridge.Builder(drawnGround = { _, _ -> 20f }, roadBed = bed.buildRoadBed(map))
        bridges.roadBridges = bridges.bridgeDecks(map)
        Piers.Builder(bridges, bed).addRoadBridges(map.roads)
    }

    /** One deck with many ends: what its ends' limits cost while they are copied one by one. */
    @Test
    fun aDeckOfManyEndsIsNotSlow() {
        fun millis(ends: Int): Double {
            // One street-long bridge and others joined to it, each with an open end of its own.
            val spine = Way((0..ends).map { it * 4.0 to 500.0 }, 1, east = 20_000.0)
            val ribs = (0 until ends).map { Way(listOf(it * 4.0 to 500.0, it * 4.0 to 560.0), 1, Bed.RoadKind.SERVICE, east = 20_000.0) }
            val map = map(listOf(spine) + ribs)
            val start = System.nanoTime()
            val made = Bridge.Builder(drawnGround = { _, _ -> 20f }).bridgeDecks(map)
            assertEquals(1, made.decks.size)
            assertTrue(made.decks[0].limits.size >= ends)
            return (System.nanoTime() - start) / 1e6
        }
        millis(50)
        fun copies(ends: Int): Double {
            var deck = Bridge.Deck(emptyList(), 0.05f, emptyList())
            val start = System.nanoTime()
            repeat(ends) { deck = deck.copy(limits = deck.limits + Bridge.Limit(Bed.Point(it.toDouble(), 0.0), 0f)) }
            assertEquals(ends, deck.limits.size)
            return (System.nanoTime() - start) / 1e6
        }
        copies(500)
        for (ends in listOf(100, 400)) println("[2425] $ends ends: ${millis(ends)} ms in all, ${copies(ends)} ms copying their limits")
        val most = copies(4_000)
        println("[2425] 4000 ends: $most ms copying their limits")
        assertTrue("$most ms", most < 1_000)
    }

    // endregion
}
