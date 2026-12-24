package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import kotlin.math.abs
import kotlin.math.hypot

/**
 * Decision 1979: a downloaded region's anchors (decision 1977's file) are read,
 * paired with the pack's meshes, kept within the budget nearest first, and set
 * on the ground as iOS sets them.
 */
class RegionalLandmarkAnchorsTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val kyushu = WorldRegionInfo("fukuoka", true, true, 17_415_075, 26_505_660, 328_594_971, 1_307_950_000, 0, 0)

    /** No station: the scene is counted from the anchor. */
    private val frame = SceneGeoFrame.of(kyushu, emptyList())!!

    /** An anchor [east] and [south] metres from the scene's origin. */
    private fun anchorAt(name: String, east: Double, south: Double, baseHeight: Float = 0f) =
        RegionalLandmarkAnchor(name, frame.latitude(south), frame.longitude(east), baseHeight)

    private fun select(
        anchors: List<RegionalLandmarkAnchor>,
        meshes: Map<String, Int>,
        focusX: Double = 0.0,
        focusZ: Double = 0.0,
        memoryDegraded: Boolean = false,
        maxTriangles: Int = MAX_REGIONAL_LANDMARK_TRIANGLES,
        maxCount: Int = MAX_REGIONAL_LANDMARKS,
    ) = selectRegionalLandmarksForRender(anchors, meshes, frame, focusX, focusZ, memoryDegraded, maxTriangles, maxCount)

    private fun List<RegionalLandmarkSpot>.names() = map { it.anchor.name }

    // MARK: The file

    /** As Swift's `JSONEncoder` writes it with `.prettyPrinted`, `.sortedKeys` and `.withoutEscapingSlashes`. */
    private val written = """
        [
          {
            "baseHeight" : -3.5,
            "latitude" : 32.8061532,
            "longitude" : 130.7058624,
            "name" : "kumamoto-castle-keep"
          },
          {
            "baseHeight" : 288.89999389648438,
            "latitude" : -22.5,
            "longitude" : -1.5e2,
            "name" : "高千穂橋梁 / \"北\" \u6a4b"
          },
          {
            "baseHeight" : 0,
            "latitude" : 90,
            "longitude" : -180,
            "name" : "pole"
          }
        ]

    """.trimIndent()

    @Test
    fun theWrittenFormat_isReadWhole() {
        assertEquals(
            listOf(
                RegionalLandmarkAnchor("kumamoto-castle-keep", 32.8061532, 130.7058624, -3.5f),
                RegionalLandmarkAnchor("高千穂橋梁 / \"北\" 橋", -22.5, -150.0, 288.9f),
                RegionalLandmarkAnchor("pole", 90.0, -180.0, 0f),
            ),
            parseRegionalLandmarkAnchors(written),
        )
        assertEquals(emptyList<RegionalLandmarkAnchor>(), parseRegionalLandmarkAnchors("[\n\n]\n"))
    }

    @Test
    fun malformedText_givesNone_andNeverThrows() {
        val bad = listOf(
            "", "   ", "null", "{}", "3", "\"a\"", "[", "[{", "[{\"name\":", "not json", "[1,]", "[] []",
            written.dropLast(8), written.take(written.length / 2), "{\"anchors\":$written}",
            "[".repeat(200_000),
        )
        for (text in bad) assertEquals(text.take(40), 0, parseRegionalLandmarkAnchors(text).size)
    }

    @Test
    fun anAnchorThatIsNotWhole_isLeftOut_andTheOthersKept() {
        fun record(name: String = "\"x\"", lat: String = "33", lon: String = "130", base: String = "0") =
            "{\"name\":$name,\"latitude\":$lat,\"longitude\":$lon,\"baseHeight\":$base}"
        val bad = listOf(
            record(lat = "90.0001"), record(lat = "-90.0001"), record(lon = "180.0001"), record(lon = "-180.0001"),
            record(lat = "1e999"), record(lon = "-1e999"), record(base = "1e99"),
            record(lat = "null"), record(lon = "\"130\""), record(base = "true"),
            record(name = "\"\""), record(name = "\" \\t\""), record(name = "7"), record(name = "null"),
            "{\"latitude\":33,\"longitude\":130,\"baseHeight\":0}",
            "{\"name\":\"x\",\"longitude\":130,\"baseHeight\":0}",
            "{\"name\":\"x\",\"latitude\":33,\"baseHeight\":0}",
            "{\"name\":\"x\",\"latitude\":33,\"longitude\":130}",
            "null", "[]", "5",
        )
        for (item in bad) {
            assertEquals(item, listOf("good"), parseRegionalLandmarkAnchors("[$item,${record(name = "\"good\"")}]").map { it.name })
        }
        // Of two with one name, the first.
        assertEquals(listOf(33.0), parseRegionalLandmarkAnchors("[${record()},${record(lat = "34")}]").map { it.latitude })
    }

    @Test
    fun theAnchorsFile_liesBesideThePack() {
        val folder = File("packs/assets/scene3d")
        assertEquals("taiwanSouth_anchors.json", anchorsFileName("taiwanSouth"))
        for ((pack, anchors) in listOf(
            "taiwanSouth_pack.m3da" to "taiwanSouth_anchors.json",
            "hongKong_pack.m3da" to "hongKong_anchors.json",
            "kansai_pack.m3da" to "kansai_anchors.json",
            "kyushu_pack.m3da" to "kyushu_anchors.json",
            "rovaniemi_pack.m3da" to "rovaniemi_anchors.json",
        )) {
            assertEquals(File(folder, anchors), anchorsFileBeside(File(folder, pack)))
            assertEquals(File(anchors), anchorsFileBeside(File(pack)))
        }
        for (other in listOf("tokyo_pack.m3da", "kansai_pack.m3da.part", "kansai.m3da", "_pack.m3da")) {
            assertNull(other, anchorsFileBeside(File(folder, other)))
        }
    }

    // MARK: Which are drawn

    @Test
    fun onlyAnAnchorWithItsMesh_isDrawn_andNoTrain() {
        val anchors = listOf(
            anchorAt("tower", 100.0, 0.0),
            anchorAt("no-mesh", 50.0, 0.0),
            anchorAt("empty", 60.0, 0.0),
            anchorAt("set-kyushu885Far-head", 10.0, 0.0),
        )
        val meshes = mapOf("tower" to 900, "no-anchor" to 900, "empty" to 0, "set-kyushu885Far-head" to 500, "Tower" to 900)
        val chosen = select(anchors, meshes).single()
        assertEquals("tower", chosen.anchor.name)
        assertEquals(900, chosen.triangles)
        assertEquals(100.0, chosen.sceneX, 1e-3)
        assertEquals(0.0, chosen.sceneZ, 1e-3)
        assertTrue(select(anchors, emptyMap()).isEmpty())
        assertTrue(select(emptyList(), meshes).isEmpty())
    }

    @Test
    fun thoseOffTheBuiltLand_areNotDrawn_whereverItsMiddleIs() {
        assertEquals(5_040.0, REGIONAL_LANDMARK_REACH_METRES, 0.0)
        val anchors = listOf(anchorAt("middle", 0.0, 0.0), anchorAt("corner", 5_000.0, -5_000.0), anchorAt("off", 5_100.0, 0.0))
        val meshes = anchors.associate { it.name to 100 }
        assertEquals(listOf("middle", "corner"), select(anchors, meshes).names())
        assertEquals(listOf("off"), select(anchors, meshes, focusX = 9_000.0, focusZ = 4_000.0).names())
        assertTrue(select(anchors, meshes, focusX = Double.NaN).isEmpty())
    }

    @Test
    fun pastTheBudget_theNearestAreKept_andOneTooLargeMakesWayForTheNext() {
        val anchors = listOf(
            anchorAt("d", 400.0, 0.0), anchorAt("a", 0.0, 100.0), anchorAt("c", 0.0, -300.0), anchorAt("b", -200.0, 0.0),
        )
        val even = anchors.associate { it.name to 100 }
        assertEquals(listOf("a", "b", "c", "d"), select(anchors, even, maxTriangles = 400).names())
        assertEquals(listOf("a", "b", "c"), select(anchors, even, maxTriangles = 399).names())
        assertEquals(listOf("a", "b"), select(anchors, even, maxCount = 2).names())
        assertEquals(listOf("d", "a"), select(anchors, even, focusX = 400.0, focusZ = 0.0, maxCount = 2).names())
        assertEquals(listOf("a", "c", "d"), select(anchors, even + ("b" to 250), maxTriangles = 300).names())
        assertTrue(select(anchors, even, maxTriangles = 0).isEmpty())
        // Equally far: by name, in whatever order the file has them.
        val twins = listOf(anchorAt("y", 10.0, 10.0), anchorAt("x", 10.0, 10.0))
        assertEquals(listOf("x"), select(twins, mapOf("x" to 1, "y" to 1), maxCount = 1).names())
    }

    @Test
    fun aPackOf98Landmarks_staysWithinBothBudgets() {
        // All of them on one land, which no real map asks for: 98 landmarks of 1,000 to 7,000 triangles.
        val anchors = (0 until 98).map { anchorAt("landmark-%02d".format(it), (it % 10) * 900.0 - 4_050, (it / 10) * 900.0 - 4_050) }
        val meshes = anchors.withIndex().associate { (i, a) -> a.name to 1_000 + (i * 37 % 98) * 62 }
        assertTrue(meshes.values.sum() > MAX_REGIONAL_LANDMARK_TRIANGLES * 2)

        val standard = selectRegionalLandmarksForRender(anchors, meshes, frame, 0.0, 0.0, guard = null)
        assertTrue(standard.sumOf { it.triangles } <= MAX_REGIONAL_LANDMARK_TRIANGLES)
        assertTrue(standard.size in 20..MAX_REGIONAL_LANDMARKS)
        // The budget is used, not merely kept: no landmark left out would still fit.
        val left = MAX_REGIONAL_LANDMARK_TRIANGLES - standard.sumOf { it.triangles }
        assertTrue((meshes - standard.names().toSet()).values.all { it > left })
        val away = standard.map { hypot(it.sceneX, it.sceneZ) }
        assertEquals(away.sorted(), away)

        val fourGb = GuardSnapshot(deviceMemoryTier = DeviceMemoryTier.LOW_RAM_4GB)
        val small = selectRegionalLandmarksForRender(anchors, meshes, frame, 0.0, 0.0, fourGb)
        assertTrue(small.sumOf { it.triangles } <= LOW_RAM_REGIONAL_LANDMARK_TRIANGLES)
        assertTrue(small.size in 10..LOW_RAM_REGIONAL_LANDMARKS)

        // Light ones: the count holds instead.
        val light = meshes.mapValues { 10 }
        assertEquals(MAX_REGIONAL_LANDMARKS, selectRegionalLandmarksForRender(anchors, light, frame, 0.0, 0.0, null).size)
        assertEquals(LOW_RAM_REGIONAL_LANDMARKS, selectRegionalLandmarksForRender(anchors, light, frame, 0.0, 0.0, fourGb).size)
    }

    @Test
    fun whileMemoryIsShort_noneIsDrawn_andTheyComeBackAfter() {
        val anchors = listOf(anchorAt("tower", 0.0, 0.0))
        val meshes = mapOf("tower" to 10)
        assertTrue(select(anchors, meshes, memoryDegraded = true).isEmpty())
        fun with(snapshot: GuardSnapshot) = selectRegionalLandmarksForRender(anchors, meshes, frame, 0.0, 0.0, snapshot).size

        val guard = RuntimeMemoryThermalGuard()
        assertEquals(1, with(guard.updateMemoryPressure(3_000, lowMemory = false, nowMs = 0)))
        assertEquals(0, with(guard.updateMemoryPressure(200, lowMemory = true, nowMs = 1_000)))
        // Memory is back, but not yet for long enough.
        assertEquals(0, with(guard.updateMemoryPressure(3_000, lowMemory = false, nowMs = 2_000)))
        assertEquals(1, with(guard.updateMemoryPressure(3_000, lowMemory = false, nowMs = 2_000 + RuntimeMemoryThermalGuard.MEMORY_RECOVERY_COOLDOWN_MS)))
        assertEquals(0, with(guard.onLowMemory(100_000).snapshot))
    }

    // MARK: Where they stand

    @Test
    fun aPlace_isTurnedToSceneMetres_asTheCameraPresetsAre() {
        // Kumamoto Castle's keep, in a world whose station 0 (the origin) is Hakata.
        val hakata = StationPlace("博多", 130.4203736, 33.5895973, false)
        val fromHakata = SceneGeoFrame.of(kyushu, listOf(hakata))!!
        val keep = RegionalLandmarkAnchor("kumamoto-castle-keep", 32.8061532, 130.7058624, 0f)
        val spot = selectRegionalLandmarksForRender(
            listOf(keep), mapOf(keep.name to 10), fromHakata, 27_000.0, 87_000.0, memoryDegraded = false,
        ).single()
        val shot = CameraPresets3D.shot(CameraPreset3D.TAIPEI_101, kyushu, listOf(hakata))!!
        assertEquals(shot.targetX, spot.sceneX, 1e-6)
        assertEquals(shot.targetZ, spot.sceneZ, 1e-6)
        // East of Hakata and south of it: x and z both grow.
        assertTrue(spot.sceneX > 20_000 && spot.sceneZ > 80_000)
        assertTrue(abs(fromHakata.latitude(spot.sceneZ) - keep.latitude) < 1e-9)
    }

    private val box = LandmarkBox(-20f, 0f, -10f, 20f, 10f)

    @Test
    fun theFloor_isOnTheGround_orAtItsOwnHeightWhereThatIsHigher_neverTheirSum() {
        fun floor(base: Float, ground: Double) = regionalLandmarkFloor(0.0, 0.0, base, box) { _, _ -> ground }!!
        assertEquals(42f, floor(0f, 42.0), 1e-4f)
        assertEquals(28.98f, floor(28.98f, 6.0), 1e-4f)
        // Takachiho's bridge is 288.9 m over the sea, not over its gorge.
        assertEquals(288.9f, floor(288.9f, 180.0), 1e-4f)
        assertEquals(300f, floor(288.9f, 300.0), 1e-4f)
        // Under the datum: the ground, unless that is lower still.
        assertEquals(2f, floor(-3.5f, 2.0), 1e-4f)
        assertEquals(-3.5f, floor(-3.5f, -8.0), 1e-4f)
    }

    @Test
    fun onASlope_theLowestCornerCounts_unlessItsFootIsSunk() {
        // One metre up for each metre east.
        val slope = { x: Double, _: Double -> 100.0 + x }
        assertEquals(130f, regionalLandmarkFloor(50.0, 0.0, 0f, box, slope)!!, 1e-4f)
        assertEquals(130f, regionalLandmarkFloor(50.0, 0.0, 0f, box.copy(minY = -0.01f), slope)!!, 1e-4f)
        assertEquals(150f, regionalLandmarkFloor(50.0, 0.0, 0f, box.copy(minY = -8f), slope)!!, 1e-4f)
        // A corner past the land's edge is passed over; a middle past it is nowhere to stand.
        val edge = { x: Double, _: Double -> if (x > 60.0) Double.NaN else 100.0 }
        assertEquals(100f, regionalLandmarkFloor(50.0, 0.0, 0f, box, edge)!!, 1e-4f)
        assertNull(regionalLandmarkFloor(61.0, 0.0, 500f, box, edge))
    }

    // MARK: The two files together

    private fun packRoot(): File = RegionalM3daPackLocator.packRoot(tempDir.root).apply { mkdirs() }

    private fun writeKansai(root: File, anchors: String?) {
        File(root, "kansai_pack.m3da").writeBytes(
            M3daTestPacks.encode(
                listOf(
                    M3daTestPacks.Mesh("大阪城", 40, 60),
                    M3daTestPacks.Mesh("lone-mesh", 4, 6),
                    M3daTestPacks.Mesh("set-n700s-head", 3, 3),
                ),
            ),
        )
        anchors?.let { File(root, "kansai_anchors.json").writeText(it) }
    }

    @Test
    fun aDownloadedPack_isListedWithoutItsMeshes_andGivesThoseAskedFor() {
        val root = packRoot()
        writeKansai(root, """[{"baseHeight":0,"latitude":34.6873729,"longitude":135.5258584,"name":"大阪城"}]""")
        val pack = loadRegionalLandmarkPack(RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.KANSAI, root))!!
        assertEquals(RegionalM3daPack.KANSAI, pack.pack)
        assertEquals(listOf("大阪城"), pack.anchors.map { it.name })
        assertEquals(mapOf("大阪城" to 20, "lone-mesh" to 2, "set-n700s-head" to 1), pack.meshTriangles)

        val meshes = pack.loadMeshes(setOf("大阪城"))
        assertEquals(setOf("大阪城"), meshes.keys)
        assertEquals(60, meshes.getValue("大阪城").indexCount)
        assertEquals(LandmarkBox(-1f, 0f, -2f, 1f, 2f), meshes.getValue("大阪城").landmarkBox)
        assertTrue(pack.loadMeshes(emptySet()).isEmpty())
        // Removed while the map is open.
        assertTrue(File(root, "kansai_pack.m3da").delete())
        assertTrue(pack.loadMeshes(setOf("大阪城")).isEmpty())
    }

    @Test
    fun aMissingOrBrokenPackOrAnchorsFile_givesNoLandmarks() {
        val root = packRoot()
        fun load(pack: RegionalM3daPack?) = loadRegionalLandmarkPack(RegionalM3daRuntimeResolver.sourceFor(pack, root))
        assertNull(load(null))
        for (pack in RegionalM3daPack.entries) assertNull(pack.name, load(pack))
        assertNull(loadRegionalLandmarkPack(null))
        // A pack from before decision 1977: its trains are drawn, no landmark is.
        writeKansai(root, anchors = null)
        assertNull(load(RegionalM3daPack.KANSAI))
        assertNotNull(RegionalM3daRuntimeResolver.loadTrainMeshes(RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.KANSAI, root)))
        for (bad in listOf("", "[", "[]", "{}", """[{"name":"x"}]""", " ".repeat((1 shl 20) + 1))) {
            writeKansai(root, bad)
            assertNull(bad.take(20), load(RegionalM3daPack.KANSAI))
        }
        assertTrue(File(root, "kansai_anchors.json").delete() && File(root, "kansai_anchors.json").mkdirs())
        assertNull(load(RegionalM3daPack.KANSAI))
        // Anchors alone, and a pack gone between being found and being read.
        File(root, "kyushu_anchors.json").writeText(written)
        assertNull(load(RegionalM3daPack.KYUSHU))
        assertNull(loadRegionalLandmarkPack(RegionalPackSource.OnDisk(RegionalM3daPack.KYUSHU, File(root, "kyushu_pack.m3da"))))
    }

    // MARK: The map

    /** What only a device can run, held by its source: they are destroyed on every way out, the entity before its buffers. */
    @Test
    fun theMap_destroysThemWithTheScene_onATrim_andWhenMemoryIsShort() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        fun body(from: String, to: String) = map.substring(map.indexOf(from), map.indexOf(to, map.indexOf(from)))
        val drop = body("private fun dropRegionalLandmark(", "private fun destroyRegionalLandmarks()")
        assertTrue(drop.indexOf("destroyEntityIfAlive(") in 0 until drop.indexOf("destroyVertexBuffer("))
        assertTrue(drop.contains("destroyIndexBuffer("))
        assertTrue(body("fun trimRebuildableCaches()", "fun markRegionalReloadNeeded()").contains("releaseRegionalLandmarks()"))
        assertTrue(map.contains("if (snapshot.memoryDegraded) controller.releaseRegionalLandmarks()"))
        val destroy = body("    fun destroy() {", "engine.destroy()\n")
        assertTrue(destroy.indexOf("destroyRegionalLandmarks()") in 0 until destroy.indexOf("engine.destroyMaterialInstance(matCity)"))
        // Set on the land just uploaded, so after the effect that uploads it.
        assertTrue(map.indexOf("controller.uploadCorridorMesh(sceneMesh)") < map.indexOf("controller.applyRegionalLandmarks(spots, meshes)"))
        assertFalse(StringsAndWiringTestSources.source("RegionalLandmarkAnchors.kt").contains("import android"))
    }
}
