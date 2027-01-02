package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.PlatformScreenDoors3D.Doors
import io.github.a91453.railwaygame.PlatformScreenDoors3D.Formation
import io.github.a91453.railwaygame.PlatformScreenDoors3D.Piece
import io.github.a91453.railwaygame.PlatformScreenDoors3D.Stand
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2035: a world's platform screen doors, from its save to the 3D map (iOS's `Map3DScreenDoors.Plan` and `platformPlacing`). */
class FilamentMap3DScreenDoorsWiringTest {
    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()
    private val both = setOf(Stand.FORWARD, Stand.BACKWARD)

    // A world, as GameCore saves it

    private class Track(val z: Double, val runs: Int = 1, val height: Double = 18.0, val section: String = "viaduct")

    /**
     * A line of stations 1 km apart along x, each with the same [tracks] beside its
     * middle, 160 m of platform on each. Edge 100 * station + track, from 1.
     */
    private fun save(
        real: String?, names: List<String>, tracks: List<Track> = listOf(Track(5.0), Track(-5.0)),
        line: String = """"name":"線","code":"X","keepsRight":true""", bought: String = "", more: String = "",
    ): ByteArray {
        fun units(metres: Double) = Math.round(metres * 64)
        val nodes = ArrayList<String>()
        val edges = ArrayList<String>()
        val platforms = ArrayList<String>()
        for (station in names.indices) for ((index, track) in tracks.withIndex()) {
            val edge = 100 * (station + 1) + index + 1
            val from = 50_000 + station * 1_000.0 - 80 * track.runs
            val to = 50_000 + station * 1_000.0 + 80 * track.runs
            for ((end, x) in listOf(from, to).withIndex()) {
                nodes += """{"id":${edge * 2 + end},"x":${units(x)},"y":${units(40_000 + track.z)},"z":${units(track.height)}}"""
            }
            edges += """{"id":$edge,"from":${edge * 2},"to":${edge * 2 + 1},"curve":{"straight":{}},"structure":"automatic",
                "sections":[{"kind":"${track.section}","lengths":10}]}"""
            platforms += """{"station":${station + 1},"edge":$edge,"start":0,"end":${160 * 64}}"""
        }
        val acquisitions = if (real == null) "" else """"acquisitions":[{"realLine":"$real","line":7,"day":0,"value":5$bought}],"""
        return """{"saveVersion":131,"world":{"tripLog":[{"from":1,"note":"a \"quoted\" {["}],"keepLeft":true,$acquisitions
            "stations":[${names.withIndex().joinToString { (at, name) -> """{"id":${at + 1},"name":"$name","point":{"x":${units(50_000 + at * 1_000.0)},"y":${units(40_000.0)}}}""" }}],
            "lines":[{"id":7,$line,"stops":[${names.indices.joinToString { "${it + 1}" }}],"trains":[1,2],"runs":[{"at":[1,2]}]}],
            "trains":[{"id":1,"type":"B","cars":4,"carPitch":1248},{"id":2,"type":"B","cars":4,"carPitch":1248},{"id":3,"type":"A","cars":8}],
            "network":{"nextEdgeID":9,"nodes":[${nodes.joinToString()}],"edges":[${edges.joinToString()}],"platforms":[${platforms.joinToString()}]}$more}}"""
            .toByteArray()
    }

    private fun plan(save: ByteArray?, vararg catalog: CatalogLineName) = ScreenDoorPlan.of(save, catalog.toList())
    private fun fixture(name: String) = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name").readBytes()

    // The land, as GameCoreC draws it

    private class Land {
        private val corners = ArrayList<FloatArray>()
        private val colours = ArrayList<Int>()

        private fun square(hex: Int, vararg points: FloatArray) {
            for (point in points) {
                corners += point
                colours += (hex shr 16 and 0xFF) or (hex and 0xFF00) or (hex and 0xFF shl 16) or (0xFF shl 24)
            }
        }

        /** The top of `Scene3DMesh.addBox`, then one of its walls. */
        fun box(x: Float, z: Float, top: Float, hex: Int = DrawnPaving.PAVING_HEX, yaw: Float = 0f, half: Float = 48f, across: Float = 6.2f) = apply {
            fun at(along: Float, right: Float, y: Float = top) =
                floatArrayOf(x + along * cos(yaw) - right * sin(yaw), y, z + along * sin(yaw) + right * cos(yaw))
            square(hex, at(-half, -across), at(-half, across), at(half, across), at(half, -across))
            square(0xA0A0A0, at(half, -across, top - 2), at(-half, -across, top - 2), at(-half, -across), at(half, -across))
        }

        /** The tops of the two rails of `addTracks`, in 24 m lengths. */
        fun track(z: Float, y: Float, from: Int = -480, to: Int = 480) = apply {
            for (x in from until to step 24) for (rail in listOf(-0.72f, 0.72f)) {
                fun at(along: Int, right: Float) = floatArrayOf(along.toFloat(), y, z + rail + right)
                square(RailTracks3D.RAIL_TOP_HEX, at(x, -0.1f), at(x, 0.1f), at(x + 24, 0.1f), at(x + 24, -0.1f))
            }
        }

        val count get() = corners.size
        val vertices: ByteBuffer
            get() = ByteBuffer.allocateDirect(count * 36).order(ByteOrder.nativeOrder()).also { data ->
                for ((at, corner) in corners.withIndex()) {
                    for (axis in 0..2) data.putFloat(at * 36 + axis * 4, corner[axis])
                    data.putInt(at * 36 + 20, colours[at])
                }
            }
        val paving get() = DrawnPaving.of(vertices, count)
        val rails get() = RailTracks3D.of(vertices, count)
        fun sites(plan: ScreenDoorPlan) = ScreenDoorSite.of(plan, paving, rails)
    }

    /** Where GameCoreC draws the rails of an 18 m high track, and a station's paving over them. */
    private val railY = 18.85f
    private val pavingY = railY + 0.9f

    /** [stations] of [save]'s, their two tracks 5 m either side. */
    private fun island(stations: Int) = Land().apply {
        for (at in 0 until stations) box(at * 1_000f, 0f, pavingY)
        for (z in listOf(5f, -5f)) track(z, railY, to = stations * 1_000)
    }

    private fun corners(mesh: PackedMesh3D): List<FloatArray> = (0 until mesh.vertexCount).map { at ->
        FloatArray(3) { mesh.vertices.getFloat(at * PlatformScreenDoors3D.VERTEX_BYTES + it * 4) }
    }

    private fun meshes(sites: List<ScreenDoorSite>, most: Int = PlatformScreenDoors3D.MOST_TRIANGLES) = ScreenDoorSite.meshes(sites, 0f, 0f, most)

    // Which platforms have doors

    @Test fun aWorldWithNoLineHasNone_andNeitherHasASaveThatCannotBeRead() {
        for (text in listOf("", "{", "[]", "null", "{}", """{"world":{}}""", """{"world":3}""", """{"world":{"lines":[],"stations":[]}}""", """{"world":{"lines":[""")) {
            assertEquals(text, ScreenDoorPlan.EMPTY, plan(text.toByteArray()))
        }
        assertEquals(ScreenDoorPlan.EMPTY, plan(null))
        val whole = save("trtc:BR", listOf("動物園", "麟光"))
        assertNotEquals(ScreenDoorPlan.EMPTY, plan(whole))
        for (size in 0 until whole.size step 61) assertEquals(ScreenDoorPlan.EMPTY, plan(whole.copyOf(size)))
        assertEquals(emptyList<ScreenDoorSite>(), island(2).sites(ScreenDoorPlan.EMPTY))
        assertEquals(emptyList<PackedMesh3D>(), meshes(emptyList()))
    }

    @Test fun aLineWhoseStationsHaveNoneHasNone() {
        for (real in listOf("tra:PINGXI", "jrwest:A", "hankyu:KB", "keihan:KH", "nankai:NK", "kobesubway:S", "vr:KJA")) {
            assertEquals(real, ScreenDoorPlan.EMPTY, plan(save(real, listOf("大阪", "京橋"))))
        }
        assertEquals("the player's own", ScreenDoorPlan.EMPTY, plan(save(null, listOf("台北", "板橋"))))
    }

    @Test fun eachBoughtLineHasItsOwn_byStation() {
        fun doors(real: String, vararg names: String, section: String = "viaduct"): List<Doors?> =
            plan(save(real, names.toList(), listOf(Track(0.0, section = section)))).platforms.map { it.doors }
        assertEquals(listOf(Doors.FULL, Doors.FULL), doors("trtc:BR", "動物園", "麟光"))
        assertEquals(listOf(Doors.FULL, Doors.gate(1.45f)), doors("trtc:BL", "頂埔", "板橋"))
        assertEquals("only the station with gates", listOf(Doors.gate(1.2f)), doors("thsr_sched:THSR", "台北", "板橋"))
        assertEquals(listOf(Doors.gate(1.3f), Doors.gate(1.3f)), doors("osakametro:M", "梅田", "Namba"))
        assertEquals(listOf(Doors.gate(1.3f), Doors.gate(1.1f)), doors("jrwest:O", "大阪", "福島", "西九条"))
        assertEquals(listOf(Doors.gate(1.7f), Doors.gate(1.7f)), doors("hkmtr:SIL", "海洋公園", "黃竹坑"))
        assertEquals(listOf(Doors.FULL, Doors.FULL), doors("hkmtr:SIL", "金鐘", "利東", section = "tunnel"))
    }

    /** Decision 2606: a new game's scene is counted from where it opened, and its first line may be bought far from there. */
    @Test fun theDoorsStandWhereTheStationsDo_whereverTheSceneBegan() {
        val save = save("trtc:BR", listOf("動物園", "麟光"))
        val opened = ScreenDoorPlan.of(save, emptyList())
        assertEquals("a world opened with its stations", opened, ScreenDoorPlan.of(save, emptyList(), floatArrayOf(0f, 18f, 0f, 1_000f, 18f, 0f)))
        // The first station stands 9,500 m east and 4,250.5 m north of the scene's origin.
        val bought = ScreenDoorPlan.of(save, emptyList(), floatArrayOf(9_500f, 18f, -4_250.5f, 10_500f, 18f, -4_250.5f))
        assertEquals(4, bought.platforms.size)
        for ((then, now) in opened.platforms.zip(bought.platforms)) {
            assertEquals(then.stationX + 9_500f, now.stationX, 0.01f)
            assertEquals(then.stationZ - 4_250.5f, now.stationZ, 0.01f)
            assertEquals(then.doors, now.doors)
        }
        val far = Land().apply {
            for (at in 0 until 2) box(9_500f + at * 1_000f, -4_250.5f, pavingY)
            for (z in listOf(5f, -5f)) track(-4_250.5f + z, railY, from = 9_020, to = 11_060)
        }
        assertEquals("nowhere near its platforms", 0, far.sites(opened).size)
        val sites = far.sites(bought)
        assertEquals(island(2).sites(opened).size, sites.size)
        assertTrue(sites.isNotEmpty())
    }

    @Test fun theLineThatLaidTheTrackGoesFirst_thenTheFirstCallingThere() {
        // The Loop Line (8) calls at the two stations of another line (7), which laid Osaka's two tracks.
        val shared = save("jrwest:A", listOf("大阪", "京橋"), bought = ""","track":[101,102]""").decodeToString()
            .replace(""""acquisitions":[""", """"acquisitions":[{"kind":"bus","realLine":"trtc:BR","track":[102]},{"kind":"railway","realLine":"jrwest:O","line":8},""")
            .replace(""""lines":[""", """"lines":[{"id":8,"name":"環","stops":[2,1],"trains":[]},""")
        fun doors(save: String) = plan(save.toByteArray()).platforms.associate { it.edge to it.doors }
        // Nobody bought Kyobashi's: jrwest:A, first in order, has none, and neither has the bus's.
        assertEquals(emptyMap<Long, Doors?>(), doors(shared))
        val gates = Doors.gate(1.3f)
        assertEquals("only the track it laid", mapOf(201L to gates, 202L to null),
            doors(shared.replace(""""realLine":"jrwest:O","line":8""", """"realLine":"jrwest:O","line":8,"track":[201]""")))
        assertEquals("the first in order where nobody laid it", mapOf(201L to gates, 202L to gates), doors(shared.replace("jrwest:A", "jrwest:Z")))
    }

    @Test fun aLineBuiltFromTheCatalogIsKnownByItsNameAndCode() {
        val catalog = arrayOf(CatalogLineName("trtc:BR", "文湖線", "BR"), CatalogLineName("trtc:Y", "環狀線", "Y"))
        fun doors(name: String, code: String?) = plan(
            save(null, listOf("動物園", "麟光"), line = """"name":"$name",${code?.let { """"code":"$it",""" }.orEmpty()}"keepsRight":true"""), *catalog,
        ).platforms.map { it.doors }
        assertEquals(List(4) { Doors.FULL }, doors("文湖線", "BR"))
        assertEquals("the player's own of that name", emptyList<Doors>(), doors("文湖線", null))
        assertEquals(emptyList<Doors>(), doors("我的線", "BR"))
        assertEquals("the purchase tells before the name does", listOf(Doors.gate(1.5f)), plan(
            save("tymc:A", listOf("三重"), listOf(Track(0.0)), line = """"name":"文湖線","code":"BR""""), *catalog,
        ).platforms.map { it.doors })
    }

    // Where they are, and how the trains stand

    @Test fun thePlaceIsTheScenesOwn() {
        val platforms = plan(save("trtc:BR", listOf("動物園", "麟光", "大湖公園"))).platforms
        assertEquals(6, platforms.size)
        val second = platforms.first { it.station == 2L }
        assertEquals(1_000f, second.stationX, 1e-3f)
        assertEquals(0f, second.stationZ, 1e-3f)
        assertEquals(ScenePoint(920f, railY, 5f), second.line.first())
        assertEquals(ScenePoint(1_080f, railY, 5f), second.line.last())
        // A straight track has only its ends: its middle is told all the same.
        assertEquals(ScenePoint(1_000f, railY, 5f), second.line[second.line.size / 2])
        assertEquals("a train of each kind, the line's own", listOf(Formation(4, 19.5f, 4)), second.formations)
    }

    @Test fun aPlatformOnACurveFollowsIt_theLengthTheSaveSays() {
        val platforms = plan(fixture("v107-terminal-platform-wait.json")).platforms
        assertEquals("not the 28 berths of its two depots", 50, platforms.size)
        assertTrue(platforms.none { it.station == 23L || it.station == 24L })
        for (platform in platforms) {
            assertEquals("a point in the middle", 1, platform.line.size % 2)
            assertEquals(80.0, platform.line.zipWithNext().sumOf { (a, b) -> hypot(b.x - a.x, b.z - a.z).toDouble() }, 0.1)
            for ((a, b) in platform.line.zipWithNext()) assertEquals(4f, hypot(b.x - a.x, b.z - a.z), 0.05f)
        }
        // The Airport MRT: gates, and full-height ones under the ground.
        assertEquals(setOf(Doors.FULL, Doors.gate(1.5f)), platforms.map { it.doors }.toSet())
        val atA1 = platforms.first { it.edge == 4L }
        assertEquals(Doors.FULL, atA1.doors)
        assertEquals(-5.84f + 0.85f, atA1.line[atA1.line.size / 2].y, 0.3f)
        // Its middle is by the station, whose own place is the scene's origin.
        assertTrue(platforms.filter { it.station == 1L }.minOf { p -> p.line.minOf { hypot(it.x, it.z) } } < 3f)
    }

    @Test fun trainsStandAtTheEndTheyRunTo() {
        val names = listOf("動物園", "麟光", "大湖公園")
        fun stands(save: ByteArray) = plan(save).platforms.associate { it.edge to it.stands }
        // Heading east, the track on the right (south, z 5) is the eastbound one.
        val right = stands(save("trtc:BR", names))
        assertEquals(setOf(Stand.FORWARD), right[201])
        assertEquals(setOf(Stand.BACKWARD), right[202])
        for (end in listOf(101L, 102L, 301L, 302L)) assertEquals("both ways at a line's ends", both, right[end])
        // On the left where the world keeps left, and either way the edges run.
        val left = stands(save("hkmtr:SIL", names, listOf(Track(5.0), Track(-5.0, runs = -1)), line = """"name":"南港島綫""""))
        assertEquals(setOf(Stand.BACKWARD), left[201])
        assertEquals(setOf(Stand.BACKWARD), left[202])
        val ring = stands(save("jrwest:O", listOf("大阪", "京橋"), line = """"name":"環","ring":true"""))
        assertEquals("a ring has no ends", setOf(Stand.BACKWARD), ring[101])
        assertEquals("one track for both ways", both, stands(save("trtc:BR", names, listOf(Track(0.0))))[201])
        assertEquals("another level's is not beside it", both, stands(save("trtc:BR", names, listOf(Track(5.0), Track(-5.0, height = 30.0))))[201])
    }

    /** The saves hold trains standing and moving at platforms: each the way its platform's doors are laid for. */
    @Test fun everyTrainAtAPlatformInTheSaves_isTheWayThePlanHasIt() {
        var checked = 0
        for (name in listOf("v107-terminal-platform-wait", "v107-depot-ladder-ring", "v107-night-terminal-berths", "v107-full-end-south-island", "v107-full-end-tung-chung")) {
            val save = fixture("$name.json")
            val stands = plan(save).platforms.associate { it.edge to it.stands }
            val trains = MiniJson.parseObject(save)!!.obj("world")!!.objects("trains")!!
            for (train in trains) {
                val at = train.obj("position")?.obj("onEdge") ?: continue
                val expected = stands[at.long("edge")] ?: continue
                val way = if (at.string("direction") == "forward") Stand.FORWARD else Stand.BACKWARD
                assertTrue("$name ${train.long("id")}", way in expected)
                if (expected.size == 1) checked += 1
            }
        }
        assertTrue("$checked trains", checked >= 15)
    }

    // On the drawn land

    @Test fun anIslandsDoorsFaceTheTrackOnEitherSide() {
        val sites = island(3).sites(plan(save("trtc:BR", listOf("動物園", "麟光", "大湖公園"))))
        assertEquals(6, sites.size)
        assertEquals("towards the middle", listOf(-1, 1), sites.take(2).map { it.side })
        for ((index, site) in sites.withIndex()) {
            // 1.6 m from its track to the edge and 0.3 m in: 3.1 m from the station's middle, on the paving.
            val corners = meshes(listOf(site)).single().let(::corners)
            val z = if (index % 2 == 0) 3.1f else -3.1f
            for (corner in corners) assertEquals(z, corner[2], 0.11f)
            assertEquals(pavingY, corners.minOf { it[1] }, 1e-3f)
            assertEquals(pavingY + 2.5f, corners.maxOf { it[1] }, 1e-3f)
            val station = index / 2 * 1_000f
            assertEquals("no farther than the paving", station - 47.9f, corners.minOf { it[0] }, 0.6f)
            assertEquals(station + 47.9f, corners.maxOf { it[0] }, 0.6f)
        }
    }

    @Test fun theirOpeningsAreWhereTheTrainsDoorsStop() {
        val site = island(3).sites(plan(save("trtc:BR", listOf("動物園", "麟光", "大湖公園"))))[2]
        assertEquals(setOf(Stand.FORWARD), site.stands)
        val pieces = PlatformScreenDoors3D.pieces(160f, site.formations, site.stands)
        val shown = PlatformScreenDoors3D.within(pieces, site.from, site.to)
        // Four 19.5 m cars, their head at the platform's far end: from 82 m on, and the paving ends at 128.
        val doors = (0 until 16).map { 82f + 19.5f / 4 * (it + 0.5f) }.filter { it + 1 <= site.to }
        assertTrue(doors.size in 8..10)
        assertEquals(doors.size, shown.count { it.isDoor })
        shown.filter { it.isDoor }.zip(doors).forEach { (piece, door) -> assertEquals(door, (piece.from + piece.to) / 2, 1e-2f) }
    }

    @Test fun anOpeningTheEndOfThePavingCutsThroughIsAPanel() {
        val pieces = listOf(Piece(0.2f, 10f, false), Piece(10f, 12f, true), Piece(12f, 20f, false), Piece(20f, 22f, true), Piece(22f, 30f, false))
        assertEquals(pieces, PlatformScreenDoors3D.within(pieces, 0f, Float.POSITIVE_INFINITY))
        assertEquals(
            listOf(Piece(11f, 12f, false), Piece(12f, 20f, false), Piece(20f, 22f, true), Piece(22f, 25f, false)),
            PlatformScreenDoors3D.within(pieces, 11f, 25f),
        )
        assertEquals(emptyList<Piece>(), PlatformScreenDoors3D.within(pieces, 40f, 50f))
    }

    @Test fun aLoneTracksPlatformIsOnItsLeft_unlessOnlyTheRightHasRoom() {
        val names = listOf("動物園", "麟光")
        val alone = plan(save("trtc:BR", names, listOf(Track(0.0))))
        fun land(vararg others: Float) = Land().box(0f, 0f, pavingY).track(0f, railY).also { land -> others.forEach { land.track(it, railY) } }
        assertEquals(listOf(-1), land().sites(alone).map { it.side })
        assertEquals("a track 4.5 m to the left", listOf(1), land(-4.5f).sites(alone).map { it.side })
        assertEquals("one to the right", listOf(-1), land(4.5f).sites(alone).map { it.side })
        assertEquals("no room on either", emptyList<Int>(), land(-4.5f, 4.5f).sites(alone).map { it.side })
        // Two tracks too near for an island between them: each platform outside.
        val pair = Land().box(0f, 0f, pavingY).track(2f, railY).track(-2f, railY)
        assertEquals(listOf(1, -1), pair.sites(plan(save("trtc:BR", names, listOf(Track(2.0), Track(-2.0))))).map { it.side })
    }

    @Test fun thereAreNoneWhereNothingIsDrawnToStandOn() {
        val names = listOf("動物園", "麟光")
        val plan = plan(save("trtc:BR", names))
        assertEquals(4, island(2).sites(plan).size)
        assertEquals("a station out of the land drawn", 2, island(1).sites(plan).size)
        assertEquals("no paving", 0, Land().track(5f, railY).track(-5f, railY).sites(plan).size)
        assertEquals("no rails", 0, Land().box(0f, 0f, pavingY).sites(plan).size)
        // Under the ground, GameCoreC draws the entrance hall over it.
        val deep = plan(save("trtc:BL", names, listOf(Track(5.0, height = -24.0, section = "tunnel"), Track(-5.0, height = -24.0, section = "tunnel"))))
        assertEquals(4, deep.platforms.count { it.doors != null })
        assertEquals(0, Land().box(0f, 0f, 6.9f).sites(deep).size)
        assertEquals("a surface line's rails beside it", 0, Land().box(0f, 0f, 6.9f).track(5f, 6f).track(-5f, 6f).sites(deep).size)
        // A platform beyond the paving, as the second track 11 m from the first.
        val far = plan(save("trtc:BR", names, listOf(Track(0.0), Track(20.0))))
        assertEquals(listOf(0f), Land().box(0f, 0f, pavingY).track(0f, railY).track(20f, railY).sites(far).map { it.middle.z })
    }

    @Test fun thePavingIsReadBack_howeverItIsTurned() {
        val land = Land().box(10f, 20f, 30f, yaw = 0.7f).box(0f, 0f, 5f, hex = 0x2F6DB5).box(0f, 0f, 5f, half = 30f)
        val paving = land.paving.single()
        assertEquals(10f, paving.x, 1e-3f)
        assertEquals(20f, paving.z, 1e-3f)
        assertEquals(30f, paving.top, 0f)
        assertEquals(cos(0.7f), abs(paving.alongX), 1e-4f)
        assertTrue(paving.holds(10f + 47 * cos(0.7f), 20f + 47 * sin(0.7f)))
        assertFalse(paving.holds(10f + 49 * cos(0.7f), 20f + 49 * sin(0.7f)))
        assertTrue(paving.holds(10f - 6 * sin(0.7f), 20f + 6 * cos(0.7f)))
        assertFalse(paving.holds(10f - 6.3f * sin(0.7f), 20f + 6.3f * cos(0.7f)))
    }

    @Test fun whatRunsBesideATrackIsMeasuredFromItsMiddle() {
        val rails = Land().track(0f, railY).track(-4f, railY).track(9f, railY).track(6f, railY + 8).rails
        val beside = rails.tracksBeside(TrackPoint(0.0, railY.toDouble(), 0.3, 0.0))!!
        assertEquals(4.0, beside.left, 1e-3)
        assertEquals("not the one over it", 9.0, beside.right, 1e-3)
        assertEquals(Double.POSITIVE_INFINITY, rails.tracksBeside(TrackPoint(0.0, railY.toDouble(), -4.0, 0.0))!!.left, 0.0)
        assertNull(rails.tracksBeside(TrackPoint(0.0, 0.0, 0.0, 0.0)))
    }

    // Meshes and when they are made

    @Test fun manyStationsShareOneMesh_theNearestFirstWhenTheyDoNotFit() {
        val names = List(8) { "站$it" }
        val sites = island(8).sites(plan(save("trtc:BR", names)))
        assertEquals(16, sites.size)
        val all = meshes(sites).single()
        assertEquals(sites.sumOf { meshes(listOf(it)).single().indexCount }, all.indexCount)
        val most = all.indexCount / 3 / 3
        val split = meshes(sites, most)
        assertTrue(split.size in 3..4)
        for (mesh in split) assertTrue(mesh.indexCount / 3 <= most)
        assertTrue("from the middle of the land out", split.zipWithNext().all { (a, b) -> a.minX < b.minX })
        val few = ScreenDoorSite.meshes(sites, 7_000f, 0f, meshes(sites.take(1)).single().indexCount / 3)
        assertEquals("no more than so many", ScreenDoorSite.MOST_MESHES, few.size)
        assertTrue(few.all { it.minX > 5_000f })
    }

    private class Gpu {
        val alive = HashSet<Int>()
        var made = 0
        var failsAt = -1
        val layer = ScreenDoorLayer(
            upload = { _: PackedMesh3D ->
                made += 1
                if (made == failsAt) error("no memory")
                made.also(alive::add)
            },
            drop = { part -> assertTrue("given back once", alive.remove(part)) },
        )
    }

    /** As the map does at each land and plan: nothing is built for the doors that stand already. */
    private fun Gpu.show(land: Land, plan: ScreenDoorPlan): Boolean {
        val sites = land.sites(plan)
        if (layer.isStanding(sites)) return false
        layer.stand(sites, meshes(sites))
        return true
    }

    @Test fun theSameDoorsAreNotMadeAgain_andOthersAre() {
        val gpu = Gpu()
        val two = save("trtc:BR", listOf("動物園", "麟光"))
        val three = save("trtc:BR", listOf("動物園", "麟光", "大湖公園"))
        assertFalse("nothing to make", gpu.show(island(1), ScreenDoorPlan.EMPTY))
        assertEquals(0, gpu.made)
        assertTrue(gpu.show(island(3), plan(two)))
        assertEquals(1, gpu.made)
        repeat(100) { assertFalse("the same world read again on the same land built again", gpu.show(island(3), plan(two))) }
        assertEquals(1, gpu.made)
        assertTrue("a station more", gpu.show(island(3), plan(three)))
        assertEquals(2, gpu.made)
        assertEquals(1, gpu.alive.size)
        assertTrue("other doors on the same platforms", gpu.show(island(3), plan(save("tymc:A", listOf("動物園", "麟光", "大湖公園")))))
        assertTrue("longer trains", gpu.show(island(3), plan(three.decodeToString().replace(""""type":"B","cars":4""", """"type":"B","cars":3""").toByteArray())))
        assertTrue("a station fewer", gpu.show(island(3), plan(two)))
        assertEquals(1, gpu.alive.size)
        assertTrue("another world", gpu.show(island(3), ScreenDoorPlan.EMPTY))
        assertTrue(gpu.alive.isEmpty())
        assertTrue("and back", gpu.show(island(3), plan(two)))
        gpu.layer.clear()
        gpu.layer.clear()
        assertTrue("the map closed", gpu.alive.isEmpty())
    }

    @Test fun anUploadThatFailsLeavesNothingBehind_andIsTriedAgain() {
        val gpu = Gpu().apply { failsAt = 3 }
        val sites = island(8).sites(plan(save("trtc:BR", List(8) { "站$it" })))
        val split = meshes(sites, meshes(sites).single().indexCount / 9)
        assertTrue(split.size >= 3)
        val failure = runCatching { gpu.layer.stand(sites, split) }.exceptionOrNull()
        assertNotNull(failure)
        assertTrue(gpu.alive.isEmpty())
        assertFalse(gpu.layer.isStanding(sites))
        gpu.layer.stand(sites, split)
        assertEquals(split.size, gpu.alive.size)
        assertEquals(split.size, gpu.layer.parts.size)
    }

    @Test fun theyAreLeftOutFromFarAway_withNoFlicker() {
        val gpu = Gpu()
        assertFalse("none there", gpu.layer.look(9_000.0, 0.0, 0.0))
        gpu.show(island(2), plan(save("trtc:BR", listOf("動物園", "麟光"))))
        assertFalse(gpu.layer.look(0.0, 300.0, 0.0))
        assertFalse("still, a little past", gpu.layer.look(-1_250.0, 0.0, 0.0))
        assertTrue(gpu.layer.look(-1_400.0, 0.0, 0.0))
        assertFalse(gpu.layer.isShown)
        assertFalse("not yet back", gpu.layer.look(-1_250.0, 0.0, 0.0))
        assertTrue(gpu.layer.look(-1_100.0, 0.0, 0.0))
        assertTrue(gpu.layer.isShown)
        assertFalse("the other station is near", gpu.layer.look(2_000.0, 0.0, 0.0))
    }

    // The numbers and the wiring

    @Test fun theNumbersAreGameCoresAndIoss() {
        val scene = repository("Sources/GameCoreC/Scene3D.swift")
        assertTrue("static let railLift: Float = ${ScreenDoorPlan.RAIL_LIFT}" in scene)
        assertTrue("static let platform = rgb(0x%X)".format(DrawnPaving.PAVING_HEX) in scene)
        val slab = scene.substringAfter("            // Platform slab\n").substringBefore("            )\n")
        assertTrue(slab, "halfW: ${DrawnPaving.LENGTH / 2}, halfD: ${DrawnPaving.WIDTH / 2}," in slab)
        assertTrue(slab, "y1: platY + ${ScreenDoorSite.PAVING_OVER_RAILS}, yaw: bestYaw" in slab)
        assertTrue(slab, "roofColor: Scene3DPalette.platform," in slab)
        assertTrue("addQuad(p0.0, y1, p0.1, p3.0, y1, p3.1, p2.0, y1, p2.1, p1.0, y1, p1.1, color: roofColor," in scene)
        assertTrue("if let first = world.stations.first {\n            return (Double(first.point.x), Double(first.point.y))" in scene)

        val builder = repository("Sources/GamePresentation/Map3DSceneBuilder.swift")
        for ((name, value) in mapOf(
            "platformEdge" to ScreenDoorSite.PLATFORM_EDGE, "platformWidth" to ScreenDoorSite.PLATFORM_WIDTH, "narrowestPlatform" to ScreenDoorSite.NARROWEST,
        )) assertEquals(name, value, Regex("static let $name: Float = ([\\d.]+)").find(builder)!!.groupValues[1].toFloat(), 0f)

        assertTrue("static let carLength: Int64 = 1_024" in repository("Sources/GameCore/Railway/TrainLength.swift"))
        assertEquals(1_024L, ScreenDoorPlan.CAR_PITCH)
        assertTrue("static let trackPricingLength: Int64 = 1_024" in repository("Sources/GameCore/Economy/GameEconomy.swift"))
        assertEquals(1_024L, ScreenDoorPlan.SECTION_UNITS)
        val types = Regex("""\.init\(code: "(\w+)",.*? doors: (\d+),""").findAll(repository("Sources/GameCore/Railway/TrainTypeCatalog.swift"))
            .associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(types, ScreenDoorPlan.DOORS_PER_CAR)
    }

    /** iOS's rule for a platform's side; a change there turns this red until it is ported. */
    @Test fun iossRuleForTheSideIsTheOnePorted() {
        val rule = repository("Sources/GamePresentation/Map3DScenePlatforms.swift").substringAfter("func platformPlacing(").substringBefore("\n    }\n")
        for (line in listOf(
            "let wide = Self.narrowestPlatform / 2 + edge",
            ".filter { abs(\$0.lateral) < 15 && abs(abs(\$0.lateral) - near[\$0.lateral >= 0 ? 1 : 0]) < 1 && abs(\$0.lateral) / 2 >= wide }",
            ".min { abs(\$0.lateral) < abs(\$1.lateral) }",
            "var side: Float = -1, width = Self.platformWidth",
            "func room(_ side: Float) -> Float { min(Self.platformWidth, near[side > 0 ? 1 : 0] - 2 * edge) }",
            "if room(-1) < Self.platformWidth, room(1) > room(-1) { side = 1 }",
        )) assertTrue(line, line in rule)
    }

    private fun body(source: String, start: String) = source.substringAfter(start, "").substringBefore("\n    }\n").also { assertTrue(start, it.isNotEmpty()) }

    @Test fun theMapStandsThemOnEachLand_andGivesThemBack() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        val effect = body(map, "    LaunchedEffect(controller, sceneMesh) {\n")
        val steps = listOf(
            "controller.uploadCorridorMesh(sceneMesh)", "DrawnPaving.of(sceneMesh.vertices", "sceneMesh.screenDoors.collectLatest { plan ->",
            "ScreenDoorSite.of(plan, paving, rails)", "if (controller.hasScreenDoors(sites)) return@collectLatest",
            "ScreenDoorSite.meshes(sites, sceneMesh.centerX, sceneMesh.centerZ)", "controller.standScreenDoors(sites, meshes)",
        ).map(effect::indexOf)
        assertTrue("$steps", steps.all { it >= 0 } && steps == steps.sorted())
        assertEquals("all that takes time is off the main thread", 4, Regex("withContext\\(Dispatchers\\.Default\\)").findAll(effect).count())

        val drop = body(map, "    private fun dropScreenDoors(")
        val order = listOf("destroyEntityIfAlive(part.entity)", "engine.destroyVertexBuffer(part.mesh.vertexBuffer)", "engine.destroyIndexBuffer(part.mesh.indexBuffer)")
        assertTrue(order.map(drop::indexOf).let { at -> at.all { it >= 0 } && at == at.sorted() })
        val destroy = body(map, "    fun destroy() {\n")
        assertTrue(destroy.indexOf("screenDoors.clear()") in 0 until destroy.indexOf("engine.destroyMaterialInstance(matCity)"))
        assertTrue("if (destroyed) return" in body(map, "    fun standScreenDoors("))
        // Nothing of it in a frame: only the half-second look at how far away they are.
        val frame = body(map, "    private fun renderFrame(")
        assertFalse("standScreenDoors" in frame || "ScreenDoorSite" in frame)
        assertTrue(frame.indexOf("showNearScreenDoors()") > frame.indexOf("if (elapsed >= 500_000_000L) {"))
    }

    @Test fun theSessionReadsThemWhenALineIsBuiltOrAWorldOpens_only() {
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        val read = "readScreenDoors(ctx.world)"
        assertEquals(5, session.split(read).size - 1)
        for (start in listOf("    fun buyCatalogLine(", "    internal fun acquireRealLines(", "    internal fun pressTrainCars(", "    private fun swapActiveWorld(", "    private fun openAndRun(load: WorldLoadDesk.Ticket) {\n")) {
            val body = body(session, start)
            // The catalog's names are read first: a line built from it is known by them.
            assertTrue(start, body.indexOf("refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)") in 0 until body.indexOf(read))
        }
        val run = body(session, "    private fun openAndRun(load: WorldLoadDesk.Ticket) {\n")
        assertTrue("not at every tick", run.indexOf(read) < run.indexOf("while (!closed) {"))
        val swap = body(session, "    private fun swapActiveWorld(")
        assertTrue("the last world's are gone before this one's land", swap.indexOf("screenDoors.value = ScreenDoorPlan.EMPTY") in 0 until swap.indexOf("rebuildWorldGeometry(ctx)"))
        assertTrue("GameCoreNative.stationsScenePos(world),\n" in body(session, "    private fun readScreenDoors("))
        assertTrue("elapsed, screenDoors, stationRails(world), tunnels)" in body(session, "    private fun buildScene3D("))
    }
}
