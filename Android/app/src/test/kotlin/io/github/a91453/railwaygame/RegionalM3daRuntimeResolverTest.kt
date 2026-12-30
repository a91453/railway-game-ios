package io.github.a91453.railwaygame

import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/**
 * Decision 1721: the live world's region picks its 3D pack (the live
 * regions only, Taiwan split at 24.5° N), a downloaded pack's trains stand in
 * for the bundled ones only when the pack is whole, and the live line flows
 * reach the train models end to end.
 */
class RegionalM3daRuntimeResolverTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val all = BooleanArray(TrainModelVariant.entries.size) { true }

    private fun region(id: String?, lat: Long, lon: Long) =
        WorldRegionInfo(id, id?.startsWith("jp-") == true, true, 0, 0, lat, lon, 0, 0)

    private fun packRoot(): File = RegionalM3daPackLocator.packRoot(tempDir.root).apply { mkdirs() }

    private fun mesh(name: String, vertices: Int = 3, indices: Int = 3) = M3daTestPacks.Mesh(name, vertices, indices)

    private fun line(index: Int, name: String, code: String = "", highSpeed: Boolean = false) = LineSummary(
        index = index, id = index.toLong() + 100L, name = name, code = code, colorRgb = 0x3366CC,
        isRing = false, isFreight = false, isHighSpeed = highSpeed, hasRuns = true, isOpenNow = true,
        stopCount = 8, assignedTrains = 4, activeTrains = 4, lateTrains = 0, maxLatenessSeconds = 0,
        headwayMinutes = 10, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0,
        todayRevenueCents = 0, todayCostCents = 0, yesterdayBoardings = 0, yesterdayRevenueCents = 0,
        yesterdayCostCents = 0, recordedPunctualityPermille = -1, runCount = 0,
        serviceLevel = ServiceLevelKind.entries.first(),
    )

    // MARK: Region to pack

    @Test
    fun theSixLiveRegions_resolveToTheirPacks_andTaiwanSplitsAt24Point5North() {
        val north = listOf(
            250_470_000L to 1_215_170_000L, // Taipei
            248_040_000L to 1_209_670_000L, // Hsinchu
            245_000_000L to 1_208_000_000L, // exactly 24.5° N
        )
        for ((lat, lon) in north) {
            assertEquals("$lat", RegionalM3daPack.TAIPEI, RegionalM3daRuntimeResolver.packFor(region("taiwan", lat, lon)))
        }
        val south = listOf(
            226_300_000L to 1_203_000_000L, // Kaohsiung
            226_700_000L to 1_204_900_000L, // Pingtung
            241_400_000L to 1_206_800_000L, // Taichung
            244_999_999L to 1_208_000_000L, // just south of the edge
        )
        for ((lat, lon) in south) {
            assertEquals("$lat", RegionalM3daPack.TAIWAN_SOUTH, RegionalM3daRuntimeResolver.packFor(region("taiwan", lat, lon)))
        }
        assertEquals(RegionalM3daPack.KANSAI, RegionalM3daRuntimeResolver.packFor(region("jp-kansai", 346_930_000, 1_355_020_000)))
        assertEquals(RegionalM3daPack.KANSAI, RegionalM3daRuntimeResolver.packFor(region("kansai", 346_930_000, 1_355_020_000)))
        assertEquals(RegionalM3daPack.KYUSHU, RegionalM3daRuntimeResolver.packFor(region("fukuoka", 335_900_000, 1_304_200_000)))
        assertEquals(RegionalM3daPack.KYUSHU, RegionalM3daRuntimeResolver.packFor(region("kyushu", 335_900_000, 1_304_200_000)))
        assertEquals(RegionalM3daPack.HONG_KONG, RegionalM3daRuntimeResolver.packFor(region("hongKong", 223_000_000, 1_141_700_000)))
        assertEquals(RegionalM3daPack.ROVANIEMI, RegionalM3daRuntimeResolver.packFor(region("rovaniemi", 664_980_000, 257_190_000)))
        // Every live pack is some region's own or drawn beside it (decision 1983).
        val regions = (north.map { region("taiwan", it.first, it.second) } + south.map { region("taiwan", it.first, it.second) } +
            listOf("jp-kansai", "fukuoka", "hongKong", "rovaniemi").map { region(it, 1, 1) })
        val own = regions.mapNotNull(RegionalM3daRuntimeResolver::packFor).toSet()
        val beside = regions.mapNotNull(RegionalM3daRuntimeResolver::supplementaryPackFor).toSet()
        assertEquals(setOf(RegionalM3daPack.TAIPEI_NORTH), beside)
        assertEquals(RegionalM3daPack.entries.toSet() - beside, own)
    }

    @Test
    fun northernTaiwan_drawsItsOtherLandmarksBesideTheBundledPack_neverInItsPlace() {
        for ((lat, lon) in listOf(250_470_000L to 1_215_170_000L, 248_040_000L to 1_209_670_000L, 245_000_000L to 1_208_000_000L)) {
            val north = region("taiwan", lat, lon)
            assertEquals("$lat", RegionalM3daPack.TAIPEI, RegionalM3daRuntimeResolver.packFor(north))
            assertEquals("$lat", RegionalM3daPack.TAIPEI_NORTH, RegionalM3daRuntimeResolver.supplementaryPackFor(north))
        }
        for (r in listOf(
            null,
            region(null, 250_470_000, 1_215_170_000),
            region("taiwan", 0, 0), // a blank map
            region("taiwan", 244_999_999, 1_208_000_000),
            region("taiwan", 226_300_000, 1_203_000_000),
            region("jp-kansai", 346_930_000, 1_355_020_000),
            region("fukuoka", 335_900_000, 1_304_200_000),
            region("hongKong", 223_000_000, 1_141_700_000),
            region("rovaniemi", 664_980_000, 257_190_000),
            region("tokyo", 356_800_000, 1_397_600_000),
        )) {
            assertNull("${r?.regionId}", RegionalM3daRuntimeResolver.supplementaryPackFor(r))
            assertNull("${r?.regionId}", RegionalM3daRuntimeResolver.supplementarySourceFor(r, packRoot()))
        }

        // Read from the disk only when whole, the external root first; the bundled pack is the same throughout.
        val taipei = region("taiwan", 250_470_000, 1_215_170_000)
        val root = packRoot()
        val bundled = RegionalPackSource.Bundled(RegionalM3daPack.TAIPEI, Scene3DAsset.TAIPEI_PACK_PATH)
        val missing = RegionalPackSource.Unavailable(RegionalM3daPack.TAIPEI_NORTH)
        assertEquals(missing, RegionalM3daRuntimeResolver.supplementarySourceFor(taipei, null))
        assertEquals(missing, RegionalM3daRuntimeResolver.supplementarySourceFor(taipei, root))
        assertEquals(bundled, RegionalM3daRuntimeResolver.sourceFor(taipei, root))
        val whole = M3daTestPacks.encode(listOf(mesh("grandHotel"), mesh("set-emu900Far-head"), mesh("set-emu900Far-car")))
        val local = File(root, RegionalM3daPack.TAIPEI_NORTH.fileName).apply { writeBytes(whole) }
        assertEquals(
            RegionalPackSource.OnDisk(RegionalM3daPack.TAIPEI_NORTH, local),
            RegionalM3daRuntimeResolver.supplementarySourceFor(taipei, root),
        )
        val pad = tempDir.newFolder("pad-taipei-north")
        val external = File(pad, RegionalM3daPack.TAIPEI_NORTH.fileName).apply { writeBytes(whole) }
        assertEquals(
            RegionalPackSource.OnDisk(RegionalM3daPack.TAIPEI_NORTH, external),
            RegionalM3daRuntimeResolver.supplementarySourceFor(taipei, root) { if (it == RegionalM3daPack.TAIPEI_NORTH) pad else null },
        )
        assertEquals(bundled, RegionalM3daRuntimeResolver.sourceFor(taipei, root))
    }

    @Test
    fun unknownAndUnreleasedRegions_haveNoPack_andNeverShowTaipeiLandmarks() {
        val taipeiAnchor = 250_470_000L to 1_215_170_000L
        for (id in listOf("tokyo", "nagoya", "hokuriku", "jp-tokyo", "jp-nagoya", "jp-hokuriku", "jp-sanyo", "", "Taiwan", "japan", "sandbox")) {
            val r = region(id, taipeiAnchor.first, taipeiAnchor.second)
            assertNull(id, RegionalM3daRuntimeResolver.packFor(r))
            assertNull(id, RegionalM3daRuntimeResolver.sourceFor(r, packRoot()))
            assertFalse(id, RegionalM3daRuntimeResolver.showsTaipeiLandmarks(r))
        }
        assertNull(RegionalM3daRuntimeResolver.packFor(null))
        assertNull(RegionalM3daRuntimeResolver.packFor(region(null, taipeiAnchor.first, taipeiAnchor.second)))
        assertNull(RegionalM3daRuntimeResolver.packFor(null, 0, 0))
        // A blank Taiwan map: no anchor to place it north or south.
        assertNull(RegionalM3daRuntimeResolver.packFor(region("taiwan", 0, 0)))
        assertFalse(RegionalM3daRuntimeResolver.showsTaipeiLandmarks(null))
        assertNull(RegionalM3daRuntimeResolver.sourceFor(null as RegionalM3daPack?, packRoot()))
    }

    @Test
    fun taipeiLandmarks_standOnlyInTheTaipeiBasin() {
        assertTrue(RegionalM3daRuntimeResolver.showsTaipeiLandmarks(region("taiwan", 250_470_000, 1_215_170_000)))
        // Hsinchu is inside Scene3DBuilder's Taipei world bounds; a northern anchor
        // west of them has Taipei's pack, but not its landmarks' place.
        assertTrue(RegionalM3daRuntimeResolver.showsTaipeiLandmarks(region("taiwan", 248_040_000, 1_209_670_000)))
        assertEquals(RegionalM3daPack.TAIPEI, RegionalM3daRuntimeResolver.packFor(region("taiwan", 246_000_000, 1_203_000_000)))
        assertFalse(RegionalM3daRuntimeResolver.showsTaipeiLandmarks(region("taiwan", 246_000_000, 1_203_000_000)))
        for (r in listOf(
            region("taiwan", 226_300_000, 1_203_000_000),
            region("jp-kansai", 250_470_000, 1_215_170_000),
            region("fukuoka", 335_900_000, 1_304_200_000),
            region("hongKong", 223_000_000, 1_141_700_000),
            region("rovaniemi", 664_980_000, 257_190_000),
        )) {
            assertFalse(r.regionId, RegionalM3daRuntimeResolver.showsTaipeiLandmarks(r))
        }
    }

    // MARK: Pack to source

    @Test
    fun taipei_isBundled_andTheOthersAreReadOnlyWhenWholeOnTheDisk() {
        val root = packRoot()
        val taipei = RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.TAIPEI, null)
        assertEquals(RegionalPackSource.Bundled(RegionalM3daPack.TAIPEI, Scene3DAsset.TAIPEI_PACK_PATH), taipei)
        assertEquals(taipei, RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.TAIPEI, root))

        val others = RegionalM3daPack.entries.filter { !it.isBundledInApk }
        assertEquals(6, others.size)
        for (pack in others) {
            // No pack root, nothing downloaded.
            assertEquals(RegionalPackSource.Unavailable(pack), RegionalM3daRuntimeResolver.sourceFor(pack, null))
            assertEquals(RegionalPackSource.Unavailable(pack), RegionalM3daRuntimeResolver.sourceFor(pack, root))
        }

        val whole = M3daTestPacks.encode(listOf(mesh("landmark-a", 4, 6), mesh("set-n700s-head"), mesh("set-n700s-car")))
        val kansai = File(root, RegionalM3daPack.KANSAI.fileName).apply { writeBytes(whole) }
        assertEquals(RegionalPackSource.OnDisk(RegionalM3daPack.KANSAI, kansai), RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.KANSAI, root))
        // Damaged: cut short.
        File(root, RegionalM3daPack.KYUSHU.fileName).writeBytes(whole.copyOf(whole.size - 5))
        assertEquals(RegionalPackSource.Unavailable(RegionalM3daPack.KYUSHU), RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.KYUSHU, root))
        // Unfinished: only a `.part`.
        File(root, RegionalM3daPack.HONG_KONG.partFileName).writeBytes(whole)
        assertEquals(RegionalPackSource.Unavailable(RegionalM3daPack.HONG_KONG), RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.HONG_KONG, root))
        // A folder of the pack's name, and bad magic.
        File(root, RegionalM3daPack.ROVANIEMI.fileName).mkdirs()
        assertEquals(RegionalPackSource.Unavailable(RegionalM3daPack.ROVANIEMI), RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.ROVANIEMI, root))
        File(root, RegionalM3daPack.TAIWAN_SOUTH.fileName).writeBytes(M3daTestPacks.encode(listOf(mesh("x")), magic = "M3DB"))
        assertEquals(
            RegionalPackSource.Unavailable(RegionalM3daPack.TAIWAN_SOUTH),
            RegionalM3daRuntimeResolver.sourceFor(region("taiwan", 226_300_000, 1_203_000_000), root),
        )
        // A pack root that is not there.
        val missingRoot = File(tempDir.root, "nowhere")
        assertEquals(RegionalPackSource.Unavailable(RegionalM3daPack.KANSAI), RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.KANSAI, missingRoot))
    }

    // MARK: A pack's trains

    @Test
    fun trainMeshes_pickEachKindsFirstSetInThePack_farOrNear_withCabAndMiddleFallbacks() {
        val names = listOf(
            "osaka-castle", // a landmark
            "set-n700s-head", "set-n700s-car", "set-n700s-tail",
            "set-hankyu2300Far-single", // no middle car: the cab is the middle too
            "set-osakaMetro30000Far-head", "set-osakaMetro30000Far-panto",
            "set-jrWest323Far-head", "set-jrWest323Far-car",
        )
        val picks = RegionalM3daRuntimeResolver.trainMeshes(RegionalM3daPack.KANSAI, names)
        assertEquals(RegionalTrainMeshPair("set-n700s-head", "set-n700s-car"), picks[TrainModelVariant.INTERCITY])
        assertEquals(RegionalTrainMeshPair("set-hankyu2300Far-single", "set-hankyu2300Far-single"), picks[TrainModelVariant.EXPRESS])
        assertEquals(RegionalTrainMeshPair("set-osakaMetro30000Far-head", "set-osakaMetro30000Far-panto"), picks[TrainModelVariant.COMMUTER])

        // A kind none of whose sets is there is left to the bundled model.
        val onlyMetro = RegionalM3daRuntimeResolver.trainMeshes(RegionalM3daPack.KANSAI, listOf("set-osakaMetro30000-head", "set-osakaMetro30000-mid"))
        assertEquals(setOf(TrainModelVariant.COMMUTER), onlyMetro.keys)
        assertEquals("set-osakaMetro30000-mid", onlyMetro.getValue(TrainModelVariant.COMMUTER).mid)
        // A set with no cab is not drawn.
        assertTrue(RegionalM3daRuntimeResolver.trainMeshes(RegionalM3daPack.KANSAI, listOf("set-n700s-car")).isEmpty())
        // Another region's sets are not this region's.
        assertTrue(RegionalM3daRuntimeResolver.trainMeshes(RegionalM3daPack.HONG_KONG, names).isEmpty())
        // Taipei's trains are the bundled ones.
        assertTrue(RegionalM3daRuntimeResolver.trainMeshes(RegionalM3daPack.TAIPEI, names).isEmpty())
        for (variant in TrainModelVariant.entries) {
            assertTrue(RegionalM3daRuntimeResolver.trainSetKeys(RegionalM3daPack.TAIPEI, variant).isEmpty())
        }
    }

    @Test
    fun everyDownloadablePack_offersEveryKind_fromAutoDerivedRegionalTrains() {
        val trainKeys = mapOf(
            RegionalM3daPack.TAIPEI_NORTH to setOf(
                "highSpeed", "puyuma", "emu3000", "emu900", "emu800", "emu700", "emu500",
                "taroko", "pushPull", "pushPullE1000", "dieselRailcar", "dieselExpress", "E200CK",
                "metroC341", "metroC371", "metroC381", "circular610", "wenhu370", "wenhuVAL256",
                "sanying", "taoyuanAirport1000", "taoyuanAirport2000", "danhaiLRT", "ankengLRT",
            ),
            RegionalM3daPack.TAIWAN_SOUTH to setOf(
                "highSpeed", "puyuma", "emu3000", "emu900", "emu800", "emu700", "emu500",
                "taroko", "pushPull", "pushPullE1000", "dieselRailcar", "dieselExpress", "E200CK", "BLUE",
                "kaohsiung", "taichungGreen", "klrtCAF", "klrtCitadis", "ALISHAN", "alishanEvi",
            ),
            RegionalM3daPack.KANSAI to setOf(
                "jrWest323", "osakaMetro30000", "n700s", "hankyu2300",
                "shinkansen500", "nankai50000", "n700a", "kyushuN700",
                "jrWest223", "jrWest225", "jrWest281", "jrWest271",
                "hankyu1300", "hanshin1000", "hanshin5700", "hanshin8000",
                "kintetsu5820", "kintetsu9020", "kintetsu8A",
                "keihan8000", "keihan3000", "keihan13000",
                "nankai8300", "nankai12000", "kitaOsaka9000",
            ),
            RegionalM3daPack.KYUSHU to setOf(
                "n700sKamome", "kyushu883", "kyushu885", "kyushu787", "fukuokaKaizukaLine",
                "shinkansen500", "n700s", "n700a", "kyushuN700", "kyushu800",
                "kyushu783", "kyushu305", "fukuokaAirportLine", "fukuokaNanakumaLine",
                "kyushuKiha185", "kyushuAsoboy", "kyushuKawasemiYamasemi",
                "kyushuKiha200", "kyushuKiha220", "kumamotoTram", "kumamotoTram1200",
                "nagasakiTram3000", "nagasakiTram5000", "nagasakiTram6000", "nagasakiTram300",
                "kagoshimaTram1000", "kagoshimaTram7000", "kagoshimaTram7500", "kagoshimaTram9500",
                "MONORAIL",
            ),
            RegionalM3daPack.HONG_KONG to setOf(
                "mtrUrbanLine", "mtrAirportExpress", "mtrTungChung", "mtrEastRailLine",
                "mtrTuenMaLine", "mtrSouthIslandLine", "mtrDisneylandLine", "hkPeakTram",
            ),
            RegionalM3daPack.ROVANIEMI to setOf(
                "finlandIntercity", "finlandIntercitySr3", "finlandNight", "finlandNightSr3",
            ),
        )
        for ((pack, keys) in trainKeys) {
            val allOffered = LinkedHashSet<String>()
            for (variant in TrainModelVariant.entries) {
                val offered = RegionalM3daRuntimeResolver.trainSetKeys(pack, variant)
                assertTrue("$pack $variant", offered.isNotEmpty())
                assertTrue("$pack $variant: $offered", keys.containsAll(offered))
                allOffered.addAll(offered)
            }
            assertEquals("$pack covers every auto-derived regional train key", keys, allOffered)
            for (key in keys) {
                assertTrue("$pack recognizes near $key", RegionalM3daRuntimeResolver.isTrainMeshOf(pack, "set-$key-head"))
                assertTrue("$pack recognizes far $key", RegionalM3daRuntimeResolver.isTrainMeshOf(pack, "set-${key}Far-car"))
            }
            assertFalse(RegionalM3daRuntimeResolver.isTrainMeshOf(pack, keys.first()))
            assertFalse(RegionalM3daRuntimeResolver.isTrainMeshOf(pack, "set-tymetro_2000-head"))
        }
        // Rovaniemi's Sr3 set is not taken for its Sr2 set, nor the other way.
        assertFalse(RegionalM3daRuntimeResolver.isTrainMeshOf(RegionalM3daPack.ROVANIEMI, "set-finlandIntercitySr4-head"))
        // Nankai 50000 Rapi:t is Kansai's only; Series 500 runs on both Kansai and Kyushu Sanyo Shinkansen sections.
        assertTrue(RegionalM3daRuntimeResolver.isTrainMeshOf(RegionalM3daPack.KANSAI, "set-shinkansen500Far-head"))
        assertTrue(RegionalM3daRuntimeResolver.isTrainMeshOf(RegionalM3daPack.KYUSHU, "set-shinkansen500Far-head"))
        assertTrue(RegionalM3daRuntimeResolver.isTrainMeshOf(RegionalM3daPack.KANSAI, "set-nankai50000Far-head"))
        assertFalse(RegionalM3daRuntimeResolver.isTrainMeshOf(RegionalM3daPack.KYUSHU, "set-nankai50000Far-head"))
    }

    @Test
    fun decision2227_resolvesShinkansen500Nankai50000AndArbitraryFutureTrainKeysDynamically() {
        val kansaiNames = listOf(
            "osaka-castle",
            "set-shinkansen500Far-head", "set-shinkansen500Far-car", "set-shinkansen500Far-tail",
            "set-shinkansen500Far-panto", "set-shinkansen500Far-centre", "set-shinkansen500Far-fourth",
            "set-nankai50000Far-head", "set-nankai50000Far-car", "set-nankai50000Far-tail",
            "set-kintetsu5820Far-head", "set-kintetsu5820Far-car",
            "set-futureSeries999Far-head", "set-futureSeries999Far-panto",
        )
        assertEquals(
            setOf("shinkansen500", "nankai50000", "kintetsu5820", "futureSeries999"),
            RegionalM3daRuntimeResolver.availableTrainSetKeys(kansaiNames),
        )
        assertEquals(
            RegionalTrainMeshPair("set-shinkansen500Far-head", "set-shinkansen500Far-car"),
            RegionalM3daRuntimeResolver.trainMeshPair("shinkansen500", kansaiNames),
        )
        assertEquals(
            RegionalTrainMeshPair("set-nankai50000Far-head", "set-nankai50000Far-car"),
            RegionalM3daRuntimeResolver.trainMeshPair("nankai50000", kansaiNames),
        )
        assertEquals(
            RegionalTrainMeshPair("set-futureSeries999Far-head", "set-futureSeries999Far-panto"),
            RegionalM3daRuntimeResolver.trainMeshPair("futureSeries999", kansaiNames),
        )
        assertNull(RegionalM3daRuntimeResolver.trainMeshPair("", kansaiNames))
        assertNull(RegionalM3daRuntimeResolver.trainMeshPair("missingTrain", kansaiNames))

        // Variant picks fall back cleanly onto Series 500, Nankai 50000 and Kintetsu 5820 when earlier keys are absent.
        val picks = RegionalM3daRuntimeResolver.trainMeshes(RegionalM3daPack.KANSAI, kansaiNames)
        assertEquals(RegionalTrainMeshPair("set-shinkansen500Far-head", "set-shinkansen500Far-car"), picks[TrainModelVariant.INTERCITY])
        assertEquals(RegionalTrainMeshPair("set-nankai50000Far-head", "set-nankai50000Far-car"), picks[TrainModelVariant.EXPRESS])
        assertEquals(RegionalTrainMeshPair("set-kintetsu5820Far-head", "set-kintetsu5820Far-car"), picks[TrainModelVariant.COMMUTER])

        // Kyushu also recognizes Series 500 on its Sanyo Shinkansen section.
        val kyushuPicks = RegionalM3daRuntimeResolver.trainMeshes(
            RegionalM3daPack.KYUSHU,
            listOf("set-shinkansen500Far-head", "set-shinkansen500Far-car", "set-kyushu787Far-head", "set-kyushu787Far-car"),
        )
        assertEquals(RegionalTrainMeshPair("set-kyushu787Far-head", "set-kyushu787Far-car"), kyushuPicks[TrainModelVariant.INTERCITY])
        assertEquals(RegionalTrainMeshPair("set-kyushu787Far-head", "set-kyushu787Far-car"), kyushuPicks[TrainModelVariant.EXPRESS])
        val kyushuOnly500 = RegionalM3daRuntimeResolver.trainMeshes(
            RegionalM3daPack.KYUSHU,
            listOf("set-shinkansen500Far-head", "set-shinkansen500Far-car"),
        )
        assertEquals(RegionalTrainMeshPair("set-shinkansen500Far-head", "set-shinkansen500Far-car"), kyushuOnly500[TrainModelVariant.INTERCITY])
    }

    @Test
    fun anIntactPackOnTheDisk_loadsOnlyItsTrains_andADamagedOrMissingOneLoadsNothing() {
        val root = packRoot()
        val raw = M3daTestPacks.encode(listOf(
            mesh("kix-sky-gate", 40, 60), // a landmark, skipped without a buffer
            mesh("set-n700s-head", 5, 6), mesh("set-n700s-car", 7, 9),
            mesh("set-hankyu2300Far-head", 3, 3),
            mesh("tsutenkaku", 11, 12),
            mesh("set-osakaMetro30000Far-head", 4, 6), mesh("set-osakaMetro30000Far-car", 6, 9),
        ))
        val file = File(root, RegionalM3daPack.KANSAI.fileName).apply { writeBytes(raw) }
        val source = RegionalM3daRuntimeResolver.sourceFor(region("jp-kansai", 346_930_000, 1_355_020_000), root)
        assertEquals(RegionalPackSource.OnDisk(RegionalM3daPack.KANSAI, file), source)

        val loaded = RegionalM3daRuntimeResolver.loadTrainMeshes(source)
        assertNotNull(loaded)
        assertEquals(RegionalM3daPack.KANSAI, loaded!!.pack)
        val intercity = loaded.byVariant.getValue(TrainModelVariant.INTERCITY)
        assertEquals("set-n700s-head" to "set-n700s-car", intercity.first.name to intercity.second.name)
        assertEquals(5 * 36, intercity.first.vertices.remaining())
        assertEquals(9 * 4, intercity.second.indices.remaining())
        val express = loaded.byVariant.getValue(TrainModelVariant.EXPRESS)
        assertSame("a set with one car model is that car both ways", express.first, express.second)
        val commuter = loaded.byVariant.getValue(TrainModelVariant.COMMUTER)
        assertEquals(6, commuter.second.vertexCount)

        // The filtered parse skips other meshes' bytes and still reads the ones after them.
        val onlyTrains = Scene3DAsset.loadPack(file) { RegionalM3daRuntimeResolver.isTrainMeshOf(RegionalM3daPack.KANSAI, it) }
        assertEquals(
            listOf("set-n700s-head", "set-n700s-car", "set-hankyu2300Far-head", "set-osakaMetro30000Far-head", "set-osakaMetro30000Far-car"),
            onlyTrains.keys.toList(),
        )
        val full = Scene3DAsset.loadPack(file)
        for ((name, m) in onlyTrains) assertEquals(name, full.getValue(name).vertexCount, m.vertexCount)

        // Damaged, unfinished, missing, bundled, none: nothing to load, nothing thrown.
        file.writeBytes(raw.copyOf(raw.size - 1))
        assertNull(RegionalM3daRuntimeResolver.loadTrainMeshes(RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.KANSAI, root)))
        // Even a source handed over before the file went bad.
        assertNull(RegionalM3daRuntimeResolver.loadTrainMeshes(RegionalPackSource.OnDisk(RegionalM3daPack.KANSAI, File(root, "gone.m3da"))))
        assertNull(RegionalM3daRuntimeResolver.loadTrainMeshes(RegionalPackSource.Unavailable(RegionalM3daPack.KYUSHU)))
        assertNull(RegionalM3daRuntimeResolver.loadTrainMeshes(RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.TAIPEI, root)))
        assertNull(RegionalM3daRuntimeResolver.loadTrainMeshes(null))
        // A whole pack with none of its region's trains: the bundled trains stay.
        File(root, RegionalM3daPack.HONG_KONG.fileName).writeBytes(M3daTestPacks.encode(listOf(mesh("tian-tan"), mesh("set-n700s-head"))))
        assertNull(RegionalM3daRuntimeResolver.loadTrainMeshes(RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.HONG_KONG, root)))
    }

    @Test
    fun theBundledTaipeiPack_filteredParse_matchesTheFullOne() {
        val asset = File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}")
        val full = Scene3DAsset.loadPack(asset)
        val trains = Scene3DAsset.loadPack(asset) { it.startsWith("emu3000_") }
        assertEquals(setOf("emu3000_cab", "emu3000_mid"), trains.keys)
        for ((name, m) in trains) {
            val f = full.getValue(name)
            assertEquals(f.vertexCount, m.vertexCount)
            assertEquals(f.indexCount, m.indexCount)
            assertEquals(f.vertices, m.vertices)
            assertEquals(f.indices, m.indices)
        }
    }

    // MARK: The live line flows, end to end

    @Test
    fun liveTrainLines_fromTheSessionsDirectory_pickEachTrainsModel() {
        val stride = GameCoreNative.TRAIN_3D_STRIDE
        val ids = longArrayOf(11L, 12L, 13L, 14L, 15L)
        val trains3d = FloatArray(ids.size * stride)
        ids.forEachIndexed { row, id ->
            trains3d[row * stride] = id.toFloat()
            trains3d[row * stride + 6] = if (id == 15L) 12f else 4f
        }
        // GameCore's answer for each train's line, as GameSession asks it.
        val lineOfTrain = mapOf(11L to 0, 12L to 1, 13L to 2, 14L to TrainLineBadgeResolver.NO_LINE)
        val directory = TrainLineDirectory()
        val trainLines = MutableStateFlow<Map<Long, Int>>(emptyMap())
        if (directory.update(trains3d, ids.size) { lineOfTrain[it] }) trainLines.value = directory.snapshot()
        assertEquals(lineOfTrain, trainLines.value)
        for (id in ids) assertEquals("train $id", lineOfTrain[id], trainIdAt(trains3d, ids.indexOf(id)).let { trainLines.value[it] })

        val lines = MutableStateFlow(listOf(
            line(0, "台灣高鐵", "THSR", highSpeed = true),
            line(1, "桃園機場捷運直達車"),
            line(2, "台北捷運板南線", "BL"),
        ))
        val table = TrainVariantTable()
        table.setLines(lines.value)
        table.setTrainLines(trainLines.value)
        fun kindOf(id: Long) = table.variantOf(id, trains3d[ids.indexOf(id) * stride + 6].toInt(), null, all)
        assertEquals(TrainModelVariant.INTERCITY, kindOf(11L)) // emu3000
        assertEquals(TrainModelVariant.EXPRESS, kindOf(12L)) // tymetro_2000
        assertEquals(TrainModelVariant.COMMUTER, kindOf(13L)) // tymetro_1000
        // On no line, and not yet asked: by length.
        assertEquals(TrainModelVariant.COMMUTER, kindOf(14L))
        assertEquals(TrainModelVariant.INTERCITY, kindOf(15L))

        // A pass that learns nothing new gives the screen no new map (nothing made per frame).
        val before = trainLines.value
        if (directory.update(trains3d, ids.size) { lineOfTrain[it] }) trainLines.value = directory.snapshot()
        assertSame(before, trainLines.value)

        // A train moved to another line reaches the map on the next snapshot.
        val moved = lineOfTrain + (13L to 1)
        var changed = false
        repeat(ids.size) { changed = directory.update(trains3d, ids.size) { moved[it] } || changed }
        assertTrue(changed)
        trainLines.value = directory.snapshot()
        table.setTrainLines(trainLines.value)
        assertEquals(TrainModelVariant.EXPRESS, kindOf(13L))

        // A region with no intercity model loaded: the nearest that is.
        val noIntercity = BooleanArray(TrainModelVariant.entries.size) { it != TrainModelVariant.INTERCITY.ordinal }
        assertEquals(TrainModelVariant.EXPRESS, table.variantOf(11L, 4, null, noIntercity))
    }

    // MARK: Wiring

    @Test
    fun theGameScreen_passesTheLiveFlowsAndThePackRoot_andTheMapLoadsOffTheMainThread() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val start = screen.indexOf("FilamentMap3D(")
        val end = screen.indexOf("LeaderPins3DHudSlot(", start)
        val call = screen.substring(start, end)
        assertTrue(call.contains("linesFlow = session.lines,"))
        assertTrue(call.contains("trainLinesFlow = session.trainLines,"))
        assertTrue(call.contains("regionalPackRoot = regionalPackRoot,"))
        assertTrue(screen.contains("RegionalM3daPackLocator.packRoot(context.applicationContext.filesDir)"))

        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        // Every new parameter has a default, so other callers and previews still compile.
        assertTrue(map.contains("linesFlow: StateFlow<List<LineSummary>>? = null,"))
        assertTrue(map.contains("trainLinesFlow: StateFlow<Map<Long, Int>>? = null,"))
        assertTrue(map.contains("regionalPackRoot: File? = null,"))
        assertTrue(map.contains("controller.showTaipeiDecor(RegionalM3daRuntimeResolver.showsTaipeiLandmarks(it))"))
        assertTrue(map.contains("withContext(Dispatchers.IO) {"))
        assertTrue(map.contains("RegionalM3daRuntimeResolver.loadTrainMeshes("))
        assertTrue(map.contains(".distinctUntilChanged()"))
        assertTrue(map.contains(".collectLatest { pack ->"))
        // Outgoing models go before their buffers, on a region switch and on destroy.
        val apply = map.substring(map.indexOf("fun applyRegionalTrains("), map.indexOf("private fun dropLivePool("))
        assertTrue(apply.indexOf("dropLivePool(kind)") < apply.indexOf("destroyRegionalTrainBuffers()"))
        val destroy = map.substring(map.indexOf("    fun destroy() {"))
        assertTrue(destroy.indexOf("for (pool in livePools)") < destroy.indexOf("destroyRegionalTrainBuffers()"))
    }
}
