package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CabAnnouncerEngine.Announcement
import io.github.a91453.railwaygame.CabAnnouncerEngine.Key
import io.github.a91453.railwaygame.CabAnnouncerEngine.Phase
import io.github.a91453.railwaygame.CabAnnouncerEngine.Phrase
import io.github.a91453.railwaygame.CabAnnouncerEngine.Segment
import io.github.a91453.railwaygame.CabAnnouncerEngine.SpeechLanguage
import io.github.a91453.railwaygame.CabAnnouncerEngine.StationAudioContext
import io.github.a91453.railwaygame.RailDiscoveryEngine.Coordinate
import io.github.a91453.railwaygame.RailDiscoveryEngine.Region
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.RandomAccessFile
import java.util.Collections
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Decision 2487: cross-platform real-asset manifest integrity across all 5
 * regions + 87 common PA phrases, pure Kotlin playback queue scheduling,
 * deduplication, priority/target interruption, click-free BGM ducking envelope,
 * and Android-free [CabAnnouncerAudioPlayer] lifecycle verification.
 */
class CabAnnouncerPlaybackTest {
    private data class RegionDiskFixture(
        val region: Region,
        val manifestRepoPath: String,
        val localLanguage: SpeechLanguage,
        val expectedCount: Int,
        val expectedTotalBytes: Long,
        val storage: CabAnnouncerManifest.StorageKind,
    )

    private val fiveRegionFixtures = listOf(
        RegionDiskFixture(
            region = Region.TAIWAN,
            manifestRepoPath = "Sources/GamePresentation/Resources/CabStations/taiwan/manifest.json",
            localLanguage = SpeechLanguage.ZH_TW,
            expectedCount = 1_034,
            expectedTotalBytes = 8_731_219L,
            storage = CabAnnouncerManifest.StorageKind.BUNDLE_FILES,
        ),
        RegionDiskFixture(
            region = Region.KYUSHU,
            manifestRepoPath = "RailwayGameApp/Resources/MapPacks/fukuoka/cab_stations_index.json",
            localLanguage = SpeechLanguage.JA_JP,
            expectedCount = 472,
            expectedTotalBytes = 4_155_853L,
            storage = CabAnnouncerManifest.StorageKind.PACKED_BINARY,
        ),
        RegionDiskFixture(
            region = Region.HONG_KONG,
            manifestRepoPath = "RailwayGameApp/Resources/MapPacks/hongkong/cab_stations_index.json",
            localLanguage = SpeechLanguage.ZH_HK,
            expectedCount = 194,
            expectedTotalBytes = 1_360_286L,
            storage = CabAnnouncerManifest.StorageKind.PACKED_BINARY,
        ),
        RegionDiskFixture(
            region = Region.KANSAI,
            manifestRepoPath = "RailwayGameApp/Resources/MapPacks/kansai/cab_stations_index.json",
            localLanguage = SpeechLanguage.JA_JP,
            expectedCount = 544,
            expectedTotalBytes = 4_309_515L,
            storage = CabAnnouncerManifest.StorageKind.PACKED_BINARY,
        ),
        RegionDiskFixture(
            region = Region.ROVANIEMI,
            manifestRepoPath = "RailwayGameApp/Resources/MapPacks/rovaniemi/cab_stations_index.json",
            localLanguage = SpeechLanguage.FI_FI,
            expectedCount = 8,
            expectedTotalBytes = 59_824L,
            storage = CabAnnouncerManifest.StorageKind.PACKED_BINARY,
        ),
    )

    private fun loadAllFiveRealRegions(): CabAnnouncerManifestLibrary {
        val manifests = LinkedHashMap<Region, CabAnnouncerManifest.StationManifest>()
        for (fixture in fiveRegionFixtures) {
            val file = StringsAndWiringTestSources.repositoryFile(fixture.manifestRepoPath)
            assertTrue("missing manifest file ${file.path}", file.isFile)
            manifests[fixture.region] = CabAnnouncerManifest.parseManifest(file.readBytes())
        }
        return CabAnnouncerManifestLibrary.fromManifests(manifests)
    }

    // region Pure Kotlin & zero-bang-bang architecture guards

    @Test
    fun manifestAndQueue_arePureKotlin_andAllThreeFilesHaveZeroBangBang() {
        val androidImport = Regex("""^import\s+android[x]?\.""", RegexOption.MULTILINE)
        for (pureFile in listOf("CabAnnouncerManifest.kt", "CabAnnouncerPlaybackQueue.kt")) {
            val src = StringsAndWiringTestSources.source(pureFile)
            assertFalse("$pureFile must not import android.* or androidx.*", androidImport.containsMatchIn(src))
        }
        for (file in listOf("CabAnnouncerManifest.kt", "CabAnnouncerPlaybackQueue.kt", "CabAnnouncerAudioPlayer.kt")) {
            val src = StringsAndWiringTestSources.source(file)
            assertFalse("$file must not use !!", src.contains("!!"))
        }
    }

    // endregion

    // region Real 5-region manifests & 87 common phrases verification

    @Test
    fun allFiveRealRegionManifests_parseCompletely_andEveryFileOrSliceExistsWithMatchingSha256() {
        var grandTotalEntries = 0
        for (fixture in fiveRegionFixtures) {
            val manifestFile = StringsAndWiringTestSources.repositoryFile(fixture.manifestRepoPath)
            assertTrue("missing ${fixture.manifestRepoPath}", manifestFile.isFile)

            val manifest = CabAnnouncerManifest.parseManifest(manifestFile.readBytes())
            assertEquals("${fixture.region} version", 1, manifest.version)
            assertEquals("${fixture.region} storage", fixture.storage, manifest.storage)
            assertEquals("${fixture.region} resolvedRegion", fixture.region, manifest.resolvedRegion)
            assertEquals("${fixture.region} entry count", fixture.expectedCount, manifest.entries.size)
            assertEquals("${fixture.region} fileCount", fixture.expectedCount, manifest.fileCount)
            assertEquals("${fixture.region} totalBytes", fixture.expectedTotalBytes, manifest.totalBytes)
            assertEquals(
                "${fixture.region} local language count",
                fixture.expectedCount / 2,
                manifest.entries.count { it.language == fixture.localLanguage },
            )
            assertEquals(
                "${fixture.region} en-US count",
                fixture.expectedCount / 2,
                manifest.entries.count { it.language == SpeechLanguage.EN_US },
            )

            val baseDir = requireNotNull(manifestFile.parentFile)
            when (fixture.storage) {
                CabAnnouncerManifest.StorageKind.BUNDLE_FILES -> {
                    var sumBytes = 0L
                    for (entry in manifest.entries) {
                        val audioFile = File(baseDir, entry.file)
                        assertTrue("missing audio file on disk: ${audioFile.path}", audioFile.isFile)
                        val bytes = audioFile.readBytes()
                        assertEquals("byte size mismatch for ${entry.file}", entry.sizeBytes, bytes.size.toLong())
                        assertTrue("${entry.file} missing MP4 ftyp header", bytes.size >= 8 && String(bytes, 4, 4, Charsets.US_ASCII) == "ftyp")
                        assertEquals("sha256 mismatch for ${entry.file}", entry.sha256, CabAnnouncerManifest.sha256Hex(bytes))
                        sumBytes += bytes.size.toLong()
                    }
                    assertEquals("${fixture.region} sumBytes", fixture.expectedTotalBytes, sumBytes)
                }
                CabAnnouncerManifest.StorageKind.PACKED_BINARY -> {
                    val binFile = File(baseDir, CabAnnouncerManifest.OVERSEAS_BINARY_FILE_NAME)
                    assertTrue("missing packed binary ${binFile.path}", binFile.isFile)
                    val binSize = binFile.length()
                    assertEquals("${fixture.region} cab_stations.bin size", fixture.expectedTotalBytes, binSize)
                    RandomAccessFile(binFile, "r").use { raf ->
                        for (entry in manifest.entries) {
                            assertTrue("invalid slice for ${entry.file}", entry.hasValidPackedSlice(binSize))
                            val offset = requireNotNull(entry.offset)
                            val length = entry.effectiveLengthBytes.toInt()
                            val slice = ByteArray(length)
                            raf.seek(offset)
                            raf.readFully(slice)
                            assertTrue("${entry.file} slice missing ftyp header", slice.size >= 8 && String(slice, 4, 4, Charsets.US_ASCII) == "ftyp")
                            assertEquals("sha256 mismatch for packed ${entry.file}", entry.sha256, CabAnnouncerManifest.sha256Hex(slice))
                        }
                    }
                }
            }
            grandTotalEntries += manifest.entries.size
        }
        assertEquals("total station clips across 5 regions", 2_252, grandTotalEntries)
    }

    @Test
    fun allFiveRealRegions_spotCheckStationsAliasesHomographsAndCrossRegionIsolation() {
        val library = loadAllFiveRealRegions()
        assertEquals(5, library.loadedRegions.size)

        // Taiwan: 台北 vs 臺北, 文心櫻花 (exact + English + case-insensitive), 左營 vs 左營(舊城)
        val twCtx = StationAudioContext(region = Region.TAIWAN)
        assertEquals(
            "CabStations/taiwan/zh-TW/tw_taipei_8008e5.m4a",
            library.resolveStation("台北", SpeechLanguage.ZH_TW, twCtx)?.assetPath,
        )
        assertEquals(
            "CabStations/taiwan/zh-TW/tw_taipei_139097.m4a",
            library.resolveStation("臺北", SpeechLanguage.ZH_TW, twCtx)?.assetPath,
        )
        assertEquals(
            "CabStations/taiwan/zh-TW/tw_wenxin_yinghua_f57783.m4a",
            library.resolveStation("文心櫻花", SpeechLanguage.ZH_TW, twCtx)?.assetPath,
        )
        assertEquals(
            "CabStations/taiwan/en-US/en_wenxin_yinghua_f57783.m4a",
            library.resolveStation("wenxin yinghua", SpeechLanguage.EN_US, twCtx)?.assetPath,
        )
        assertEquals(
            "zh-TW/tw_zuoying_b1d690.m4a",
            library.resolveStation("左營", SpeechLanguage.ZH_TW, twCtx)?.relativeFile,
        )
        assertEquals(
            "zh-TW/tw_zuoying_c45b90.m4a",
            library.resolveStation("左營(舊城)", SpeechLanguage.ZH_TW, twCtx)?.relativeFile,
        )

        // Taiwan homographs: 市政府 (Taipei trtc/mrt vs Taichung tmrt + coordinate fallback) and 美術館 (krtc vs tra)
        assertEquals(
            "en-US/en_taipei_city_hall_154c04.m4a",
            library.resolveStation("市政府", SpeechLanguage.EN_US, StationAudioContext(region = Region.TAIWAN, systemId = "trtc"))?.relativeFile,
        )
        assertEquals(
            "en-US/en_taichung_city_hall_70bb68.m4a",
            library.resolveStation("市政府", SpeechLanguage.EN_US, StationAudioContext(region = Region.TAIWAN, systemId = "tmrt"))?.relativeFile,
        )
        assertEquals(
            "en-US/en_taichung_city_hall_70bb68.m4a",
            library.resolveStation(
                "市政府",
                SpeechLanguage.EN_US,
                StationAudioContext(region = Region.TAIWAN, stationCoordinates = mapOf("市政府" to Coordinate(24.1620, 120.6490))),
            )?.relativeFile,
        )
        assertEquals(
            "zh-TW/tw_kaohsiung_museum_of_fine_arts_54a694.m4a",
            library.resolveStation("美術館", SpeechLanguage.ZH_TW, StationAudioContext(region = Region.TAIWAN, systemId = "krtc"))?.relativeFile,
        )
        assertEquals(
            "zh-TW/tw_museum_of_fine_arts_be1075.m4a",
            library.resolveStation("美術館", SpeechLanguage.ZH_TW, StationAudioContext(region = Region.TAIWAN, systemId = "tra_sched"))?.relativeFile,
        )

        // Hong Kong: 香港, 金鐘, 中環, Kangxi variant 茘景 / 荔景
        val hkCtx = StationAudioContext(region = Region.HONG_KONG)
        assertEquals("zh-HK/hk_hong_kong_a2e27d.m4a", library.resolveStation("香港", SpeechLanguage.ZH_HK, hkCtx)?.relativeFile)
        assertEquals("en-US/en_hong_kong_a2e27d.m4a", library.resolveStation("hong kong", SpeechLanguage.EN_US, hkCtx)?.relativeFile)
        assertEquals("zh-HK/hk_admiralty_28c471.m4a", library.resolveStation("金鐘", SpeechLanguage.ZH_HK, hkCtx)?.relativeFile)
        assertEquals("zh-HK/hk_lai_king_cf3386.m4a", library.resolveStation("茘景", SpeechLanguage.ZH_HK, hkCtx)?.relativeFile)
        assertEquals("zh-HK/hk_lai_king_cf3386.m4a", library.resolveStation("荔景", SpeechLanguage.ZH_HK, hkCtx)?.relativeFile)

        // Kansai: 大阪, 梅田, 難波 (alias なんば)
        val kansaiCtx = StationAudioContext(region = Region.KANSAI)
        assertEquals("ja-JP/ja_osaka_6df977.m4a", library.resolveStation("大阪", SpeechLanguage.JA_JP, kansaiCtx)?.relativeFile)
        assertEquals("en-US/en_osaka_6df977.m4a", library.resolveStation("Osaka", SpeechLanguage.EN_US, kansaiCtx)?.relativeFile)
        assertEquals("ja-JP/ja_namba_0e6799.m4a", library.resolveStation("なんば", SpeechLanguage.JA_JP, kansaiCtx)?.relativeFile)

        // Kyushu (Fukuoka): 博多, homograph 別府 (fksubway Befu vs jrkyushu Beppu + coordinates)
        val kyushuCtx = StationAudioContext(region = Region.KYUSHU)
        assertEquals("ja-JP/ja_hakata_91c721.m4a", library.resolveStation("博多", SpeechLanguage.JA_JP, kyushuCtx)?.relativeFile)
        assertEquals("en-US/en_hakata_91c721.m4a", library.resolveStation("hakata", SpeechLanguage.EN_US, kyushuCtx)?.relativeFile)
        assertEquals(
            "ja-JP/ja_befu_c47700.m4a",
            library.resolveStation("別府", SpeechLanguage.JA_JP, StationAudioContext(region = Region.KYUSHU, systemId = "fksubway"))?.relativeFile,
        )
        assertEquals(
            "ja-JP/ja_beppu_54d8ef.m4a",
            library.resolveStation("別府", SpeechLanguage.JA_JP, StationAudioContext(region = Region.KYUSHU, systemId = "jrkyushu"))?.relativeFile,
        )
        assertEquals(
            "ja-JP/ja_beppu_54d8ef.m4a",
            library.resolveStation(
                "別府",
                SpeechLanguage.JA_JP,
                StationAudioContext(region = Region.KYUSHU, stationCoordinates = mapOf("別府" to Coordinate(33.2799, 131.5005))),
            )?.relativeFile,
        )

        // Rovaniemi: 羅瓦涅米 / Rovaniemi and Kemijärvi including NFD decomposed Unicode
        val rovCtx = StationAudioContext(region = Region.ROVANIEMI)
        assertEquals("fi-FI/fi_rovaniemi_4be0da.m4a", library.resolveStation("羅瓦涅米", SpeechLanguage.FI_FI, rovCtx)?.relativeFile)
        assertEquals("en-US/en_rovaniemi_4be0da.m4a", library.resolveStation("rovaniemi", SpeechLanguage.EN_US, rovCtx)?.relativeFile)
        assertEquals("fi-FI/fi_kemij_rvi_282302.m4a", library.resolveStation("Kemija\u0308rvi", SpeechLanguage.FI_FI, rovCtx)?.relativeFile)

        // Cross-region isolation & custom/blank stations safely return null
        assertNull(library.resolveStation("Central", SpeechLanguage.EN_US, twCtx))
        assertNull(library.resolveStation("博多", SpeechLanguage.JA_JP, twCtx))
        assertNull(library.resolveStation("Rovaniemi", SpeechLanguage.EN_US, twCtx))
        assertNull(library.resolveStation("風鈴谷", SpeechLanguage.ZH_TW, twCtx))
        assertNull(library.resolveStation("   \n", SpeechLanguage.EN_US, twCtx))

        // Region-less fallback order matches iOS CabStationAudioLibrary.searchRegions
        assertEquals(Region.TAIWAN, library.resolveStation("文心櫻花", SpeechLanguage.ZH_TW)?.region)
        assertEquals(Region.HONG_KONG, library.resolveStation("金鐘", SpeechLanguage.ZH_HK)?.region)
        assertEquals(Region.KYUSHU, library.resolveStation("博多", SpeechLanguage.JA_JP)?.region)
        assertEquals(Region.KANSAI, library.resolveStation("大阪", SpeechLanguage.JA_JP)?.region)
        assertEquals(Region.ROVANIEMI, library.resolveStation("羅瓦涅米", SpeechLanguage.FI_FI)?.region)
        assertEquals(Region.ROVANIEMI, library.resolveStation("Kemijärvi", SpeechLanguage.EN_US)?.region)
    }

    @Test
    fun everyIosCommonPhraseId_resolvesToAnExistingBundledM4aFile_andUnsafeInputsAreRejected() {
        val swiftSource = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/CabAnnouncerAudio.swift").readText()
        val phraseBlock = swiftSource
            .substringAfter("public enum CabSpeechPhrase:")
            .substringBefore("/// Language directory and voice locale")
        val swiftPhraseIds = Regex("""case\s+\w+\s*=\s*"([^"]+)"""").findAll(phraseBlock)
            .map { it.groupValues[1] }
            .toList()

        assertEquals("iOS CabSpeechPhrase must declare 87 phrases", 87, swiftPhraseIds.size)
        assertEquals(
            "Kotlin Phrase enum must match iOS CabSpeechPhrase 1:1",
            swiftPhraseIds,
            Phrase.entries.map { it.rawValue },
        )

        val phraseRootOnDisk = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Resources/CabAnnouncer")
        assertTrue("CabAnnouncer resources folder missing", phraseRootOnDisk.isDirectory)

        for (rawId in swiftPhraseIds) {
            val phrase = requireNotNull(CabAnnouncerManifest.phraseByRawValue(rawId)) { "unmapped iOS phrase $rawId" }
            val expectedAsset = "CabAnnouncer/${phrase.language.bcp47}/$rawId.m4a"
            assertEquals(expectedAsset, CabAnnouncerManifest.phraseAssetPath(phrase))
            assertEquals(expectedAsset, CabAnnouncerManifest.phraseAssetPath(rawId, phrase.language))

            val diskFile = File(phraseRootOnDisk, CabAnnouncerManifest.phraseRelativePath(phrase))
            assertTrue("missing phrase clip on disk: ${diskFile.path}", diskFile.isFile)
            val header = diskFile.readBytes()
            assertTrue("${diskFile.name} missing ftyp header", header.size >= 8 && String(header, 4, 4, Charsets.US_ASCII) == "ftyp")
        }

        // Reject blank and traversal slot IDs & malformed manifests cleanly
        assertNull(CabAnnouncerManifest.phraseAssetPath("", SpeechLanguage.EN_US))
        assertNull(CabAnnouncerManifest.phraseAssetPath("../en_next", SpeechLanguage.EN_US))
        assertNull(CabAnnouncerManifest.phraseAssetPath("en_next/../../etc", SpeechLanguage.EN_US))
        assertNull(CabAnnouncerManifest.parseManifestOrNull(null as String?))
        assertNull(CabAnnouncerManifest.parseManifestOrNull("{not json"))
        assertNull(CabAnnouncerManifest.parseManifestOrNull("""{"version":0,"region":"taiwan","storage":"bundleFiles","entries":[]}"""))

        // Malicious traversal / negative-offset entries inside an otherwise valid manifest are skipped safely
        val mixedManifest = CabAnnouncerManifest.parseManifest(
            """
            {
              "version": 1,
              "region": "taiwan",
              "storage": "bundleFiles",
              "entries": [
                {"stationKey":"壞檔","language":"zh-TW","file":"../escape.m4a","writtenText":"壞檔","aliases":[],"sizeBytes":100,"durationSec":0.5,"sha256":""},
                {"stationKey":"空大小","language":"zh-TW","file":"zh-TW/zero.m4a","writtenText":"空大小","aliases":[],"sizeBytes":0,"durationSec":0.5,"sha256":""},
                {"stationKey":"台北","language":"zh-TW","file":"zh-TW/tw_taipei.m4a","writtenText":"台北","aliases":["Taipei"],"sizeBytes":4096,"durationSec":0.7,"sha256":"abcd"}
              ]
            }
            """.trimIndent(),
        )
        assertEquals(1, mixedManifest.entries.size)
        assertEquals("台北", mixedManifest.entries[0].stationKey)

        // CJK script fallback matches iOS CabVoiceSelection
        assertTrue(CabAnnouncerManifest.containsCJKScript("桃園"))
        assertTrue(CabAnnouncerManifest.containsCJKScript("なんば"))
        assertFalse(CabAnnouncerManifest.containsCJKScript("Rovaniemi"))
        assertEquals(
            SpeechLanguage.ZH_TW,
            CabAnnouncerManifest.effectiveSpeechLanguage(SpeechLanguage.EN_US, "風鈴谷", SpeechLanguage.ZH_TW),
        )
        assertEquals(
            SpeechLanguage.EN_US,
            CabAnnouncerManifest.effectiveSpeechLanguage(SpeechLanguage.EN_US, "Taipei", SpeechLanguage.ZH_TW),
        )
    }

    @Test
    fun manifestLibrary_resolvesFullBilingualAnnouncementSegmentsIntoClips() {
        val library = loadAllFiveRealRegions()
        val announcement = Announcement(
            key = Key(TrainID(42L), cycle = 1L, stopIndex = 3, phase = Phase.DEPARTURE),
            text = "下一站，文心櫻花。",
            voiceLanguage = "zh-TW",
            stationName = "文心櫻花",
            isTerminus = false,
            transferLines = emptyList(),
            segments = listOf(
                Segment.Phrase(Phrase.ZH_TW_NEXT),
                Segment.Pause(CabAnnouncerEngine.PREFIX_TO_STATION_MS),
                Segment.StationName("文心櫻花", "文心櫻花", SpeechLanguage.ZH_TW),
                Segment.Pause(CabAnnouncerEngine.LANGUAGE_SWITCH_MS),
                Segment.Phrase(Phrase.EN_NEXT),
                Segment.Pause(CabAnnouncerEngine.PREFIX_TO_STATION_MS),
                Segment.StationName("文心櫻花", "Wenxin Yinghua", SpeechLanguage.EN_US),
                Segment.Pause(0),
                Segment.StationName("風鈴谷", "風鈴谷", SpeechLanguage.EN_US),
            ),
            speechLanguages = listOf(SpeechLanguage.ZH_TW, SpeechLanguage.EN_US),
            stationAudioContext = StationAudioContext(region = Region.TAIWAN),
        )

        val clips = library.resolveClips(announcement)
        assertEquals(8, clips.size)
        assertEquals(
            CabAnnouncementClip.AssetAudio("CabAnnouncer/zh-TW/zh_tw_next.m4a", SpeechLanguage.ZH_TW),
            clips[0],
        )
        assertEquals(CabAnnouncementClip.Pause(50L), clips[1])
        val twStation = clips[2] as CabAnnouncementClip.AssetAudio
        assertEquals("CabStations/taiwan/zh-TW/tw_wenxin_yinghua_f57783.m4a", twStation.assetPath)
        assertTrue(twStation.estimatedDurationMs > 0L)
        assertEquals(CabAnnouncementClip.Pause(320L), clips[3])
        assertEquals(
            CabAnnouncementClip.AssetAudio("CabAnnouncer/en-US/en_next.m4a", SpeechLanguage.EN_US),
            clips[4],
        )
        assertEquals(CabAnnouncementClip.Pause(50L), clips[5])
        val enStation = clips[6] as CabAnnouncementClip.AssetAudio
        assertEquals("CabStations/taiwan/en-US/en_wenxin_yinghua_f57783.m4a", enStation.assetPath)
        // Custom unrecorded station with CJK text on en-US track delegates to primary zh-TW voice
        assertEquals(CabAnnouncementClip.SpokenText("風鈴谷", SpeechLanguage.ZH_TW), clips[7])
    }

    // endregion

    // region Playback queue state machine, dedup, interruption & BGM ducking

    @Test
    fun queue_playsClipsSequentiallyWithPauses_dedupsWithinCooldown_andPreemptsHighPriority() {
        val queue = CabAnnouncerPlaybackQueue(
            cooldownMs = 15_000L,
            maxPendingAnnouncements = 2,
            duckConfig = BgmDuckConfig(duckedGain = 0.5f, attackMs = 200L, releaseMs = 400L),
        )
        val clip1 = CabAnnouncementClip.AssetAudio("CabAnnouncer/zh-TW/zh_tw_next.m4a", SpeechLanguage.ZH_TW)
        val clip2 = CabAnnouncementClip.AssetAudio("CabStations/taiwan/zh-TW/tw_taipei_8008e5.m4a", SpeechLanguage.ZH_TW)
        val safetyClip = CabAnnouncementClip.AssetAudio("CabAnnouncer/zh-TW/zh_tw_door_closing.m4a", SpeechLanguage.ZH_TW)

        // Empty / pause-only request is rejected and never activates ducking.
        val emptyOutcome = queue.enqueue(
            CabAnnouncementRequest("empty", listOf(CabAnnouncementClip.Pause(200L))),
            nowMs = 1_000L,
        )
        assertEquals(EnqueueStatus.REJECTED_EMPTY, emptyOutcome.status)
        assertFalse(queue.isActive)
        assertEquals(1.0f, queue.duckGain(1_000L), 1e-6f)

        // Leading/trailing pauses are stripped; middle pause plays between clip1 and clip2.
        val first = queue.enqueue(
            CabAnnouncementRequest(
                id = "dep-taipei",
                dedupKey = CabAnnouncerPlaybackQueue.dedupKeyFor("台北", "departure"),
                clips = listOf(
                    CabAnnouncementClip.Pause(100L),
                    clip1,
                    CabAnnouncementClip.Pause(50L),
                    clip2,
                    CabAnnouncementClip.Pause(100L),
                ),
                followTrainId = 10L,
            ),
            nowMs = 1_000L,
        )
        assertEquals(EnqueueStatus.STARTED, first.status)
        val cmd1 = first.command as PlaybackCommand.PlayClip
        assertEquals(clip1, cmd1.clip)
        assertTrue(queue.isDucking)

        // Duplicate same station/event inside 15 s cooldown is rejected.
        val dup = queue.enqueue(
            CabAnnouncementRequest(
                id = "dep-taipei-again",
                dedupKey = CabAnnouncerPlaybackQueue.dedupKeyFor("台北", "departure"),
                clips = listOf(clip1),
                followTrainId = 10L,
            ),
            nowMs = 2_000L,
        )
        assertEquals(EnqueueStatus.REJECTED_DUPLICATE, dup.status)

        // Stale token completion is ignored.
        assertEquals(PlaybackCommand.None, queue.onClipCompleted(cmd1.token - 1L, nowMs = 1_500L))
        assertEquals(PlaybackPhase.PLAYING_CLIP, queue.phase)

        // Finish clip1 -> WaitPause(50 ms) -> tick before 50 ms is None -> tick at 50 ms plays clip2.
        val waitCmd = queue.onClipCompleted(cmd1.token, nowMs = 1_600L) as PlaybackCommand.WaitPause
        assertEquals(50L, waitCmd.durationMs)
        assertEquals(PlaybackPhase.WAITING_PAUSE, queue.phase)
        assertEquals(PlaybackCommand.None, queue.tick(1_649L))
        val cmd2 = queue.tick(1_650L) as PlaybackCommand.PlayClip
        assertEquals(clip2, cmd2.clip)

        // Enqueue a normal approaching announcement behind current playback, then preempt everything with HIGH safety prompt.
        val queuedNormal = queue.enqueue(
            CabAnnouncementRequest("app-taipei", listOf(clip2), followTrainId = 10L),
            nowMs = 1_700L,
        )
        assertEquals(EnqueueStatus.QUEUED, queuedNormal.status)
        assertEquals(1, queue.pendingCount)

        val urgent = queue.enqueue(
            CabAnnouncementRequest(
                id = "door-closing",
                clips = listOf(safetyClip),
                priority = CabAnnouncementPriority.HIGH,
                followTrainId = 10L,
            ),
            nowMs = 1_800L,
        )
        assertEquals(EnqueueStatus.PREEMPTED_AND_STARTED, urgent.status)
        assertTrue(urgent.stopActive)
        assertEquals(0, queue.pendingCount)
        val urgentCmd = urgent.command as PlaybackCommand.PlayClip
        assertEquals(safetyClip, urgentCmd.clip)
        assertTrue(urgentCmd.token > cmd2.token)

        // Old clip2 completion is ignored because token bumped; finishing safety clip returns to IDLE.
        assertEquals(PlaybackCommand.None, queue.onClipCompleted(cmd2.token, nowMs = 1_900L))
        assertEquals(PlaybackCommand.None, queue.onClipCompleted(urgentCmd.token, nowMs = 2_200L))
        assertEquals(PlaybackPhase.IDLE, queue.phase)
        assertFalse(queue.isDucking)

        // Once 15 s cooldown has elapsed (1_000 + 15_000 = 16_000), same key is accepted again.
        val afterCooldown = queue.enqueue(
            CabAnnouncementRequest(
                id = "dep-taipei-2",
                dedupKey = CabAnnouncerPlaybackQueue.dedupKeyFor("台北", "departure"),
                clips = listOf(clip1),
                followTrainId = 10L,
            ),
            nowMs = 16_000L,
        )
        assertEquals(EnqueueStatus.STARTED, afterCooldown.status)

        // Switching followed train stops active playback and resets dedup history immediately.
        assertTrue(queue.onFollowTargetChanged(trainId = 20L, nowMs = 16_200L))
        assertEquals(PlaybackPhase.IDLE, queue.phase)
        val newTrainSameKey = queue.enqueue(
            CabAnnouncementRequest(
                id = "dep-taipei-new-train",
                dedupKey = CabAnnouncerPlaybackQueue.dedupKeyFor("台北", "departure"),
                clips = listOf(clip1),
                followTrainId = 20L,
            ),
            nowMs = 16_300L,
        )
        assertEquals(EnqueueStatus.STARTED, newTrainSameKey.status)

        // Backwards clock jump must not permanently wedge cooldown deduplication.
        queue.interruptAll(16_400L)
        val afterClockJump = queue.enqueue(
            CabAnnouncementRequest(
                id = "dep-taipei-clock-reset",
                dedupKey = CabAnnouncerPlaybackQueue.dedupKeyFor("台北", "departure"),
                clips = listOf(clip1),
                followTrainId = 20L,
            ),
            nowMs = 1_000L,
        )
        assertEquals(EnqueueStatus.STARTED, afterClockJump.status)

        // Default interClipPauseMs inserts pauses automatically when raw audio clips carry none.
        val autoGapQueue = CabAnnouncerPlaybackQueue(interClipPauseMs = CabAnnouncerEngine.PREFIX_TO_STATION_MS.toLong())
        val gapStart = autoGapQueue.enqueue(CabAnnouncementRequest("gap", listOf(clip1, clip2)), nowMs = 100L)
        val gapToken1 = (gapStart.command as PlaybackCommand.PlayClip).token
        val insertedPause = autoGapQueue.onClipCompleted(gapToken1, nowMs = 300L) as PlaybackCommand.WaitPause
        assertEquals(CabAnnouncerEngine.PREFIX_TO_STATION_MS.toLong(), insertedPause.durationMs)
        val gapClip2 = autoGapQueue.onPauseCompleted(insertedPause.token, nowMs = 350L) as PlaybackCommand.PlayClip
        assertEquals(clip2, gapClip2.clip)
    }

    @Test
    fun bgmDuckEnvelope_rampsSmoothly_handlesRepeatedStopsAndAbnormalNegativeTimestamps() {
        val duckTarget = BgmDuckConfig.IOS_MUSIC_DUCK_GAIN
        val queue = CabAnnouncerPlaybackQueue(
            duckConfig = BgmDuckConfig(duckedGain = duckTarget, attackMs = 200L, releaseMs = 400L),
        )
        val clip = CabAnnouncementClip.AssetAudio("CabAnnouncer/en-US/en_next.m4a", SpeechLanguage.EN_US)

        // Idle starts at 1.0f even for abnormal negative timestamps.
        assertEquals(1.0f, queue.duckGain(0L), 1e-6f)
        assertEquals(1.0f, queue.duckGain(-5_000L), 1e-6f)

        // Start playback at t = 1_000 -> monotonic smooth attack down to duckTarget over 200 ms.
        val start = queue.enqueue(CabAnnouncementRequest("a", listOf(clip)), nowMs = 1_000L)
        val token = (start.command as PlaybackCommand.PlayClip).token
        val gStart = queue.duckGain(1_000L)
        val gQuarter = queue.duckGain(1_050L)
        val gMid = queue.duckGain(1_100L)
        val gEnd = queue.duckGain(1_200L)
        assertEquals(1.0f, gStart, 1e-6f)
        assertTrue("expected monotonic drop: $gStart > $gQuarter > $gMid > $gEnd", gStart > gQuarter && gQuarter > gMid && gMid > gEnd)
        assertEquals((1.0f + duckTarget) / 2f, gMid, 1e-5f)
        assertEquals(duckTarget, gEnd, 1e-6f)
        assertEquals(duckTarget, queue.duckGain(5_000L), 1e-6f)

        // Complete at t = 2_000 -> smooth release over 400 ms; repeated interruptAll() MUST NOT reset or stall recovery.
        queue.onClipCompleted(token, nowMs = 2_000L)
        assertEquals(duckTarget, queue.duckGain(2_000L), 1e-6f)
        val midRecovery = queue.duckGain(2_200L)
        assertEquals((duckTarget + 1.0f) / 2f, midRecovery, 1e-5f)
        assertFalse("already idle", queue.interruptAll(2_250L))
        assertFalse("already idle again", queue.interruptAll(2_300L))
        assertTrue("recovery must keep progressing past repeated stops", queue.duckGain(2_300L) > midRecovery)
        assertEquals(1.0f, queue.duckGain(2_400L), 1e-6f)
        assertEquals(1.0f, queue.duckGain(10_000L), 1e-6f)

        // Backwards / abnormal negative timestamp while releasing fails open to 1.0f (never stuck quiet).
        val start2 = queue.enqueue(CabAnnouncementRequest("b", listOf(clip), bypassCooldown = true), nowMs = 3_000L)
        queue.onClipCompleted((start2.command as PlaybackCommand.PlayClip).token, nowMs = 3_500L)
        assertEquals(1.0f, queue.duckGain(-100L), 1e-6f)
        assertEquals(1.0f, queue.duckGain(Long.MIN_VALUE), 1e-6f)
        assertEquals(1.0f, queue.duckGain(2_000L), 1e-6f)

        // Mid-attack interruption reverses smoothly from instantaneous gain without jumping.
        queue.enqueue(CabAnnouncementRequest("c", listOf(clip), bypassCooldown = true), nowMs = 4_000L)
        val gainAtInterrupt = queue.duckGain(4_100L)
        assertTrue(gainAtInterrupt in duckTarget..1.0f)
        assertTrue(queue.interruptAll(4_100L))
        assertEquals("zero step discontinuity on mid-ramp reversal", gainAtInterrupt, queue.duckGain(4_100L), 1e-5f)
        assertEquals(1.0f, queue.duckGain(4_300L), 1e-6f)
    }

    // endregion

    // region CabAnnouncerAudioPlayer full lifecycle & fault tolerance without Android framework

    private class FakePlaybackBackend : ClipPlaybackBackend {
        val startedClips = mutableListOf<Pair<CabAnnouncementClip, Float>>()
        val missingPaths = HashSet<String>()
        var failNextAsync = false
        var completeSynchronously = false
        var pauseCalls = 0
        var resumeCalls = 0
        var stopCalls = 0
        var releaseCalls = 0
        val liveVolumes = mutableListOf<Float>()

        private var onCompleted: (() -> Unit)? = null
        private var onFailed: ((Throwable?) -> Unit)? = null

        override fun start(
            clip: CabAnnouncementClip,
            volume: Float,
            onCompleted: () -> Unit,
            onFailed: (Throwable?) -> Unit,
        ): Boolean {
            if (clip is CabAnnouncementClip.AssetAudio && clip.assetPath in missingPaths) {
                return false
            }
            if (clip is CabAnnouncementClip.SpokenText) {
                return false
            }
            startedClips += clip to volume
            this.onCompleted = onCompleted
            this.onFailed = onFailed
            if (failNextAsync) {
                failNextAsync = false
                onFailed(IllegalStateException("simulated decode error"))
                return true
            }
            if (completeSynchronously) {
                onCompleted()
            }
            return true
        }

        fun finishCurrent() {
            val cb = onCompleted
            onCompleted = null
            onFailed = null
            cb?.invoke()
        }

        fun finishCurrentTwice() {
            val cb = onCompleted
            onCompleted = null
            onFailed = null
            cb?.invoke()
            cb?.invoke()
        }

        fun failCurrent() {
            val cb = onFailed
            onCompleted = null
            onFailed = null
            cb?.invoke(IllegalStateException("async playback error"))
        }

        override fun pause() {
            pauseCalls += 1
        }

        override fun resume() {
            resumeCalls += 1
        }

        override fun stop() {
            stopCalls += 1
            onCompleted = null
            onFailed = null
        }

        override fun setVolume(volume: Float) {
            liveVolumes += volume
        }

        override fun release() {
            releaseCalls += 1
            onCompleted = null
            onFailed = null
        }
    }

    // region The players' own thread, and the system's voice in place of a recording (decision 2615)

    /** A thread of its own, as on the device; [Later] work is run by hand. */
    private class TestWorker : ClipWorker {
        private val thread = Executors.newSingleThreadExecutor { Thread(it, NAME) }
        override fun run(work: () -> Unit) {
            if (!thread.isShutdown) thread.execute(work)
        }
        override fun runLater(delayMs: Long, work: () -> Unit) = Unit
        override fun quit() = thread.shutdown()

        /** Until all that was given to it has run, and what that gave it in turn. */
        fun settle() = repeat(4) { thread.submit {}.get(10, TimeUnit.SECONDS) }
        fun hasEnded() = thread.awaitTermination(10, TimeUnit.SECONDS)

        companion object {
            const val NAME = "cab-worker"
        }
    }

    /** Plays every clip [plays] says it can, and notes each call with the thread it came on. */
    private class TestSource(private val name: String, private val calls: MutableList<String>, private val plays: (CabAnnouncementClip) -> Boolean) :
        ClipVoiceSource {
        val threads = Collections.synchronizedSet(HashSet<String>())
        @Volatile var finish: () -> Unit = {}
        @Volatile var fail: () -> Unit = {}
        @Volatile var beforeOpen: () -> Unit = {}

        private fun note(what: String) {
            threads += Thread.currentThread().name
            calls += "$name $what"
        }

        override fun open(
            clip: CabAnnouncementClip,
            volume: Float,
            onCompleted: () -> Unit,
            onFailed: (Throwable?) -> Unit,
        ): ClipVoice? {
            beforeOpen()
            note("open " + if (clip is CabAnnouncementClip.SpokenText) "${clip.text}/${clip.language.bcp47}" else "clip")
            if (!plays(clip)) return null
            finish = onCompleted
            fail = { onFailed(null) }
            return object : ClipVoice {
                override fun play() = note("play")
                override fun pause() = note("pause")
                override fun setVolume(volume: Float) = note("volume $volume")
                override fun release() = note("release")
            }
        }

        override fun close() = note("close")
    }

    private val calls: MutableList<String> = Collections.synchronizedList(ArrayList())
    private val answers: MutableList<String> = Collections.synchronizedList(ArrayList())
    private val station = CabAnnouncementClip.AssetAudio("CabStations/taiwan/zh-TW/a.m4a", SpeechLanguage.ZH_TW, spoken = "風鈴谷")

    private fun WorkerClipBackend.startNoted(clip: CabAnnouncementClip) =
        start(clip, 0.5f, onCompleted = { answers += "completed" }, onFailed = { answers += "failed" })

    @Test
    fun callerThread_neverOpensPreparesOrReleases_evenWhileAFileIsSlow() {
        val worker = TestWorker()
        val recorded = TestSource("recorded", calls) { true }
        val isOpen = CountDownLatch(1)
        recorded.beforeOpen = { isOpen.await(10, TimeUnit.SECONDS) }
        val backend = WorkerClipBackend(worker, recorded, TestSource("speech", calls) { true }, deliver = { it() })
        // All of it answers while the first file is still being read.
        assertTrue(backend.startNoted(station))
        backend.setVolume(0.25f)
        backend.pause()
        backend.resume()
        assertEquals(emptyList<String>(), calls)
        isOpen.countDown()
        worker.settle()
        assertEquals(listOf("open clip", "play", "volume 0.25", "pause", "play").map { "recorded $it" }, calls.toList())
        recorded.finish()
        worker.settle()
        assertEquals("recorded release", calls.last())
        assertEquals(listOf("completed"), answers.toList())
        backend.release()
        backend.release()
        assertTrue(worker.hasEnded())
        assertEquals(listOf("recorded close", "speech close"), calls.takeLast(2))
        assertEquals(setOf(TestWorker.NAME), recorded.threads.toSet())
        assertFalse("released", backend.startNoted(station))
    }

    @Test
    fun stoppedWhileItsFileIsRead_aClipIsNeverHeard_andTheNextOneIs() {
        val worker = TestWorker()
        val recorded = TestSource("recorded", calls) { true }
        val isOpen = CountDownLatch(1)
        recorded.beforeOpen = { isOpen.await(10, TimeUnit.SECONDS) }
        val backend = WorkerClipBackend(worker, recorded, TestSource("speech", calls) { true }, deliver = { it() })
        backend.startNoted(station)
        backend.stop()
        backend.startNoted(station)
        backend.startNoted(station)
        isOpen.countDown()
        worker.settle()
        assertEquals("only the last is heard", 1, calls.count { it == "recorded play" })
        assertEquals("recorded play", calls.last())
        assertEquals(emptyList<String>(), answers)
        backend.release()
        assertTrue(worker.hasEnded())
        assertEquals("every player made is given back", calls.count { it == "recorded open clip" }, calls.count { it == "recorded release" })
    }

    @Test
    fun aNameWithNoRecording_orWhoseRecordingIsGoneOrBroken_isSpoken() {
        val worker = TestWorker()
        for (way in listOf("text", "absent", "broken")) {
            calls.clear()
            answers.clear()
            val recorded = TestSource("recorded", calls) { way == "broken" }
            val speech = TestSource("speech", calls) { true }
            val backend = WorkerClipBackend(worker, recorded, speech, deliver = { it() })
            assertTrue(way, backend.startNoted(if (way == "text") station.spokenFallback!! else station))
            worker.settle()
            if (way == "broken") recorded.fail()
            worker.settle()
            assertTrue(way, "speech open 風鈴谷/zh-TW" in calls)
            assertEquals(way, "speech play", calls.last())
            assertEquals("$way: not over until it has been said", emptyList<String>(), answers)
            speech.finish()
            speech.finish()
            speech.fail()
            worker.settle()
            assertEquals(way, listOf("completed"), answers.toList())
            backend.stop()
        }
        worker.quit()
    }

    @Test
    fun withNoVoiceEither_orNoWords_itFailsOnce_soTheQueueGoesOn() {
        val worker = TestWorker()
        val backend = WorkerClipBackend(
            worker, TestSource("recorded", calls) { false }, TestSource("speech", calls) { error("no voice") }, deliver = { it() },
        )
        backend.startNoted(station)
        worker.settle()
        assertEquals(listOf("failed"), answers.toList())
        backend.startNoted(station.copy(spoken = null))
        worker.settle()
        assertEquals(listOf("failed", "failed"), answers.toList())
        assertFalse("a pause is the queue's", backend.startNoted(CabAnnouncementClip.Pause(100)))
        backend.release()
    }

    @Test
    fun everyStationClip_carriesTheWordsToSayInItsPlace() {
        val segment = CabAnnouncerEngine.Segment.StationName("台北", "台北", SpeechLanguage.ZH_TW)
        val clip = loadAllFiveRealRegions().resolveSegment(segment)
        assertTrue(clip is CabAnnouncementClip.AssetAudio)
        assertEquals(CabAnnouncementClip.SpokenText("台北", SpeechLanguage.ZH_TW), clip!!.spokenFallback)
    }

    @Test
    fun theDevicesVoice_isAskedForInTheManifest_andThePlayersLiveOffTheMainThread() {
        val manifest = File(StringsAndWiringTestSources.mainDir(), "AndroidManifest.xml").readText()
        assertTrue(manifest.substringAfter("<queries>").substringBefore("</queries>").contains("android.intent.action.TTS_SERVICE"))
        val player = StringsAndWiringTestSources.source("CabAnnouncerAudioPlayer.kt")
        assertTrue(player.contains("HandlerThread(\"CabAnnouncerAudio\")"))
        assertEquals("the one place that waits for a player", 1, Regex("""\.prepare\(\)""").findAll(player).count())
        assertTrue(player.substringAfter("class MediaPlayerClipSource").contains("player.prepare()"))
    }

    // endregion

    private class ManualPauseScheduler(private val nowProvider: () -> Long) : PauseScheduler {
        private data class ScheduledTask(val dueMs: Long, val action: () -> Unit, var cancelled: Boolean = false)

        private val tasks = ArrayList<ScheduledTask>()
        val activeTaskCount: Int get() = tasks.count { !it.cancelled }

        override fun schedule(delayMs: Long, action: () -> Unit): PauseScheduler.Cancellable {
            val task = ScheduledTask(dueMs = nowProvider() + delayMs.coerceAtLeast(0L), action = action)
            tasks += task
            return PauseScheduler.Cancellable { task.cancelled = true }
        }

        fun runDueTasks() {
            while (true) {
                val now = nowProvider()
                val nextIndex = tasks.indexOfFirst { !it.cancelled && it.dueMs <= now }
                if (nextIndex < 0) return
                val task = tasks.removeAt(nextIndex)
                task.action()
            }
        }
    }

    @Test
    fun player_playsSequence_skipsMissingAndFailedClipsWithoutStalling_andRestoresDuck() {
        var now = 10_000L
        val backend = FakePlaybackBackend()
        val scheduler = ManualPauseScheduler { now }
        val duckEvents = mutableListOf<Boolean>()
        val player = CabAnnouncerAudioPlayer(
            backend = backend,
            pauseScheduler = scheduler,
            clockMs = { now },
            onDuckStateChanged = duckEvents::add,
        )

        val good1 = CabAnnouncementClip.AssetAudio("CabAnnouncer/zh-TW/zh_tw_next.m4a", SpeechLanguage.ZH_TW)
        val missing = CabAnnouncementClip.AssetAudio("CabStations/taiwan/zh-TW/missing.m4a", SpeechLanguage.ZH_TW)
        val asyncBad = CabAnnouncementClip.AssetAudio("CabAnnouncer/en-US/en_next.m4a", SpeechLanguage.EN_US)
        val good2 = CabAnnouncementClip.AssetAudio("CabStations/taiwan/en-US/en_taipei_8008e5.m4a", SpeechLanguage.EN_US)
        backend.missingPaths += missing.assetPath

        val result = player.playClips(
            id = "seq-1",
            clips = listOf(
                good1,
                CabAnnouncementClip.Pause(50L),
                missing,
                asyncBad,
                CabAnnouncementClip.Pause(200L),
                good2,
            ),
        )
        assertEquals(PlayerEnqueueResult.STARTED, result)
        assertTrue(player.isPlaying)
        assertTrue(player.isDucking)
        assertEquals(listOf(true), duckEvents)
        assertEquals(listOf(good1), backend.startedClips.map { it.first })

        // Finish good1 -> enters 50 ms pause; duplicate completion callback is ignored.
        now += 300L
        backend.finishCurrentTwice()
        assertEquals(1, scheduler.activeTaskCount)

        // Advance 50 ms -> missing clip skips synchronously -> asyncBad starts -> fails async -> 200 ms pause -> good2.
        now += 50L
        scheduler.runDueTasks()
        assertEquals(listOf(good1, asyncBad), backend.startedClips.map { it.first })

        now += 40L
        backend.failCurrent()
        assertEquals(1, scheduler.activeTaskCount)
        now += 199L
        scheduler.runDueTasks()
        assertEquals(2, backend.startedClips.size)
        now += 1L
        scheduler.runDueTasks()
        assertEquals(listOf(good1, asyncBad, good2), backend.startedClips.map { it.first })

        // Finish good2 -> idle + BGM duck restored cleanly.
        now += 400L
        backend.finishCurrent()
        assertFalse(player.isPlaying)
        assertFalse(player.isDucking)
        assertEquals(listOf(true, false), duckEvents)
        assertEquals(1.0f, player.duckGain(now + 500L), 1e-6f)

        // 200 consecutive missing clips skip iteratively without stack overflow or stuck ducking.
        val allMissing = (1..200).map { idx ->
            val path = "CabAnnouncer/en-US/missing_$idx.m4a"
            backend.missingPaths += path
            CabAnnouncementClip.AssetAudio(path, SpeechLanguage.EN_US)
        }
        val missingOutcome = player.playClips("all-missing", allMissing, bypassCooldown = true)
        assertEquals(PlayerEnqueueResult.STARTED, missingOutcome)
        assertFalse(player.isPlaying)
        assertFalse(player.isDucking)
        assertEquals(1.0f, player.duckGain(now + 1_000L), 1e-6f)
    }

    @Test
    fun player_enforcesZeroVolumeMuteDisableGates_andLifecyclePauseResumeReleaseWithZeroLeaks() {
        var now = 5_000L
        val backend = FakePlaybackBackend()
        val scheduler = ManualPauseScheduler { now }
        val player = CabAnnouncerAudioPlayer(
            backend = backend,
            pauseScheduler = scheduler,
            clockMs = { now },
        )
        val clip1 = CabAnnouncementClip.AssetAudio("CabAnnouncer/ja-JP/ja_next.m4a", SpeechLanguage.JA_JP)
        val clip2 = CabAnnouncementClip.AssetAudio("CabAnnouncer/ja-JP/ja_desu.m4a", SpeechLanguage.JA_JP)

        // Volume 0 / NaN / muted / disabled never start audio or duck BGM.
        player.setVolume(0f)
        assertEquals(PlayerEnqueueResult.REJECTED_MUTED, player.playClips("v0", listOf(clip1)))
        player.setVolume(Float.NaN)
        assertEquals(0f, player.volume, 0f)
        assertEquals(PlayerEnqueueResult.REJECTED_MUTED, player.playClips("vnan", listOf(clip1)))
        player.setVolume(0.8f)
        player.setMuted(true)
        assertEquals(PlayerEnqueueResult.REJECTED_MUTED, player.playClips("muted", listOf(clip1)))
        player.setMuted(false)
        player.setEnabled(false)
        assertEquals(PlayerEnqueueResult.REJECTED_MUTED, player.playClips("disabled", listOf(clip1)))
        assertTrue(backend.startedClips.isEmpty())
        assertEquals(1.0f, player.duckGain(now), 1e-6f)

        // Enable and play [clip1, Pause(200), clip2]; test live volume update + pause/resume across audio and pause timer.
        player.setEnabled(true)
        assertEquals(
            PlayerEnqueueResult.STARTED,
            player.playClips("ja-seq", listOf(clip1, CabAnnouncementClip.Pause(200L), clip2), followTrainId = 7L),
        )
        assertEquals(0.8f, backend.startedClips.single().second, 1e-6f)
        player.setVolume(0.6f)
        assertEquals(listOf(0.6f), backend.liveVolumes)

        // Pause during audio -> blocks new enqueues -> resume continues clip1.
        player.pause()
        assertEquals(1, backend.pauseCalls)
        assertEquals(PlayerEnqueueResult.REJECTED_PAUSED, player.playClips("while-paused", listOf(clip2)))
        player.resume()
        assertEquals(1, backend.resumeCalls)

        // Finish clip1 -> enters Pause(200 ms); pause after 80 ms -> timer cancelled -> resume 5 s later waits remaining 120 ms.
        now += 500L
        backend.finishCurrent()
        assertEquals(1, scheduler.activeTaskCount)
        now += 80L
        player.pause()
        assertEquals("pause timer must be cancelled while paused", 0, scheduler.activeTaskCount)

        now += 5_000L
        scheduler.runDueTasks()
        assertEquals("clip2 must not fire while paused", 1, backend.startedClips.size)

        player.resume()
        assertEquals(1, scheduler.activeTaskCount)
        now += 119L
        scheduler.runDueTasks()
        assertEquals(1, backend.startedClips.size)
        now += 1L
        scheduler.runDueTasks()
        assertEquals(2, backend.startedClips.size)
        assertEquals(clip2, backend.startedClips[1].first)

        // Switching follow train stops playback immediately.
        player.onFollowTargetChanged(trainId = 99L)
        assertFalse(player.isPlaying)
        assertTrue(backend.stopCalls >= 1)

        // Synchronous backend completion inside start() advances cleanly without deadlocking.
        backend.completeSynchronously = true
        assertEquals(
            PlayerEnqueueResult.STARTED,
            player.playClips("sync-chain", listOf(clip1, clip2), bypassCooldown = true),
        )
        assertFalse(player.isPlaying)
        backend.completeSynchronously = false

        // Pause-boundary race: clip completes while paused -> next clip deferred -> resume starts deferred clip cleanly.
        assertEquals(
            PlayerEnqueueResult.STARTED,
            player.playClips("race-chain", listOf(clip1, clip2), bypassCooldown = true),
        )
        player.pause()
        val resumeCallsBeforeRace = backend.resumeCalls
        backend.finishCurrent() // Completes right on pause boundary -> clip2 deferred, not started while paused!
        assertEquals("clip2 must stay deferred until resume", clip1, backend.startedClips.last().first)
        player.resume()
        assertEquals("deferred clip starts fresh instead of calling backend.resume", resumeCallsBeforeRace, backend.resumeCalls)
        assertEquals(clip2, backend.startedClips.last().first)

        // Release stops audio, cancels timers, releases backend exactly once, and rejects all later calls.
        player.release()
        player.release()
        assertTrue(player.isReleased)
        assertEquals(1, backend.releaseCalls)
        assertEquals(0, scheduler.activeTaskCount)
        assertEquals(PlayerEnqueueResult.REJECTED_RELEASED, player.playClips("after-release", listOf(clip1), bypassCooldown = true))
    }

    @Test
    fun player_speaksEndToEndBilingualAnnouncementUsingRealFiveRegionLibrary() {
        var now = 20_000L
        val library = loadAllFiveRealRegions()
        val backend = FakePlaybackBackend()
        val scheduler = ManualPauseScheduler { now }
        val player = CabAnnouncerAudioPlayer(
            backend = backend,
            manifestLibrary = library,
            pauseScheduler = scheduler,
            clockMs = { now },
        )

        val kyushuAnnouncement = Announcement(
            key = Key(TrainID(88L), cycle = 0L, stopIndex = 2, phase = Phase.APPROACHING),
            text = "まもなく、別府に到着します。",
            voiceLanguage = "ja-JP",
            stationName = "別府",
            isTerminus = false,
            transferLines = emptyList(),
            segments = listOf(
                Segment.Phrase(Phrase.JA_APPROACHING),
                Segment.Pause(CabAnnouncerEngine.PREFIX_TO_STATION_MS),
                Segment.StationName("別府", "別府", SpeechLanguage.JA_JP),
                Segment.Pause(CabAnnouncerEngine.PREFIX_TO_STATION_MS),
                Segment.Phrase(Phrase.JA_ARRIVING_AT),
                Segment.Pause(CabAnnouncerEngine.LANGUAGE_SWITCH_MS),
                Segment.Phrase(Phrase.EN_APPROACHING),
                Segment.Pause(CabAnnouncerEngine.PREFIX_TO_STATION_MS),
                Segment.StationName("別府", "Beppu", SpeechLanguage.EN_US),
            ),
            speechLanguages = listOf(SpeechLanguage.JA_JP, SpeechLanguage.EN_US),
            stationAudioContext = StationAudioContext(region = Region.KYUSHU, systemId = "jrkyushu"),
        )

        assertEquals(PlayerEnqueueResult.STARTED, player.speak(kyushuAnnouncement))
        // Duplicate announcement key inside cooldown is rejected.
        assertEquals(PlayerEnqueueResult.REJECTED_DUPLICATE, player.speak(kyushuAnnouncement))

        // Walk all 5 audio clips separated by 4 pauses.
        val expectedPauses = listOf(50L, 50L, 320L, 50L)
        for (pauseMs in expectedPauses) {
            now += 250L
            backend.finishCurrent()
            now += pauseMs
            scheduler.runDueTasks()
        }
        now += 250L
        backend.finishCurrent()
        assertFalse(player.isPlaying)
        assertEquals(5, backend.startedClips.size)
        assertEquals(
            CabAnnouncementClip.AssetAudio("CabAnnouncer/ja-JP/ja_approaching.m4a", SpeechLanguage.JA_JP),
            backend.startedClips[0].first,
        )
        val jaBeppu = backend.startedClips[1].first as CabAnnouncementClip.PackedAudio
        assertEquals("mappacks/fukuoka/cab_stations.bin", jaBeppu.binaryAssetPath)
        assertEquals("ja-JP/ja_beppu_54d8ef.m4a", jaBeppu.relativeFile)
        assertEquals(
            CabAnnouncementClip.AssetAudio("CabAnnouncer/ja-JP/ja_arriving_at.m4a", SpeechLanguage.JA_JP),
            backend.startedClips[2].first,
        )
        assertEquals(
            CabAnnouncementClip.AssetAudio("CabAnnouncer/en-US/en_approaching.m4a", SpeechLanguage.EN_US),
            backend.startedClips[3].first,
        )
        val enBeppu = backend.startedClips[4].first as CabAnnouncementClip.PackedAudio
        assertEquals("en-US/en_beppu_54d8ef.m4a", enBeppu.relativeFile)
    }

    // endregion
}
