package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.util.UUID

/**
 * Decision 2108: Android unit and cross-platform zero-drift tests for
 * [MapPackCopyBudget], ported 1:1 from iOS
 * `Tests/GamePresentationTests/MapPackCopyBudgetTests.swift` plus direct Swift
 * source parity & FNV-1a hash-lock verification.
 */
class MapPackCopyBudgetTest {
    private val swiftBudget: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/MapPackCopyBudget.swift").readText()
    }

    private fun utcInstant(year: Int, month: Int, day: Int, hour: Int = 12): Instant =
        LocalDateTime.of(year, month, day, hour, 0, 0).toInstant(ZoneOffset.UTC)

    // MARK: - F4: Per-pack 2× manifest and 800 MB app-wide daily budget

    @Test
    fun perPackCapEnforcesTwiceManifestBytes() {
        val budget = MapPackCopyBudget()
        val day1 = utcInstant(2026, 12, 22)
        val manifestBytes = 100_000_000L // 100 MB -> 200 MB/day cap

        assertTrue(budget.canWrite(100_000_000L, "fukuoka", manifestBytes, day1))
        budget.recordWrite(100_000_000L, "fukuoka", day1)
        assertFalse(budget.isExhausted("fukuoka", manifestBytes, day1))

        assertTrue(budget.canWrite(100_000_000L, "fukuoka", manifestBytes, day1))
        budget.recordWrite(100_000_000L, "fukuoka", day1)
        assertTrue(budget.isExhausted("fukuoka", manifestBytes, day1))

        // Even 1 extra byte for this pack is blocked today.
        assertFalse(budget.canWrite(1L, "fukuoka", manifestBytes, day1))
        // Another pack still has room under the 800 MB app-wide ceiling.
        assertTrue(budget.canWrite(15_000_000L, "rovaniemi", 15_600_000L, day1))
    }

    @Test
    fun appWideDailyCapEnforces800MegabytesAcrossPacks() {
        val budget = MapPackCopyBudget()
        val day1 = utcInstant(2026, 12, 22)

        assertEquals(800_000_000L, MapPackCopyBudget.APP_WIDE_DAILY_LIMIT_BYTES)
        budget.recordWrite(400_000_000L, "fukuoka", day1)
        budget.recordWrite(350_000_000L, "kansai", day1)
        assertTrue(budget.canWrite(50_000_000L, "fukuoka-kumamoto", 50_000_000L, day1))
        assertFalse(budget.canWrite(50_000_001L, "fukuoka-kumamoto", 50_000_000L, day1))

        budget.recordWrite(50_000_000L, "fukuoka-kumamoto", day1)
        assertTrue(budget.isExhausted("hongkong", 22_000_000L, day1))
        assertFalse(budget.canWrite(1L, "hongkong", 22_000_000L, day1))
    }

    @Test
    fun budgetResetsOnNextCalendarDayAndPersistsInStore() {
        val store = InMemoryMapPackCopyBudgetStore()
        val day1 = utcInstant(2026, 12, 22, hour = 23)
        val day2 = utcInstant(2026, 12, 23, hour = 0)

        val budget = MapPackCopyBudget()
        budget.recordWrite(800_000_000L, "fukuoka", day1)
        budget.save(store)

        val loaded = MapPackCopyBudget.load(store)
        assertEquals(budget, loaded)
        assertEquals(800_000_000L, loaded.bytesWritten("fukuoka", day1))
        assertTrue(loaded.isExhausted("fukuoka", 100_000_000L, day1))

        // Next UTC day resets counters cleanly.
        assertEquals(0L, loaded.bytesWritten("fukuoka", day2))
        assertFalse(loaded.isExhausted("fukuoka", 100_000_000L, day2))
        assertTrue(loaded.canWrite(100_000_000L, "fukuoka", 100_000_000L, day2))
        assertEquals(0L, loaded.appWideBytes)
        assertEquals("2026-12-23", loaded.dayKey)

        // Malformed persistence falls back safely to an empty ledger.
        store.save(MapPackCopyBudget.DEFAULTS_KEY, "{not valid json")
        assertEquals(MapPackCopyBudget(), MapPackCopyBudget.load(store))
        assertNull(MapPackCopyBudget.decodeJson("""{"dayKey":"2026-12-22"}"""))
    }

    @Test
    fun overflowAndNegativeBoundariesAreHandledSafely() {
        val day1 = utcInstant(2026, 12, 22)
        val budget = MapPackCopyBudget()

        assertEquals(MapPackCopyBudget.APP_WIDE_DAILY_LIMIT_BYTES, MapPackCopyBudget.perPackLimit(0L))
        assertEquals(MapPackCopyBudget.APP_WIDE_DAILY_LIMIT_BYTES, MapPackCopyBudget.perPackLimit(-10L))
        assertEquals(MapPackCopyBudget.APP_WIDE_DAILY_LIMIT_BYTES, MapPackCopyBudget.perPackLimit(Long.MAX_VALUE))
        assertEquals(200_000_000L, MapPackCopyBudget.perPackLimit(100_000_000L))

        assertFalse(budget.canWrite(-1L, "fukuoka", 100_000_000L, day1))
        assertTrue(budget.canWrite(0L, "fukuoka", 100_000_000L, day1))
        assertFalse(budget.canWrite(Long.MAX_VALUE, "fukuoka", 100_000_000L, day1))

        budget.recordWrite(0L, "fukuoka", day1)
        budget.recordWrite(-5L, "fukuoka", day1)
        assertEquals(0L, budget.appWideBytes)

        budget.recordWrite(Long.MAX_VALUE - 10L, "fukuoka", day1)
        budget.recordWrite(100L, "fukuoka", day1)
        assertEquals(Long.MAX_VALUE, budget.appWideBytes)
        assertEquals(Long.MAX_VALUE, budget.bytesWritten("fukuoka", day1))
        assertFalse(budget.canWrite(1L, "fukuoka", 0L, day1))
    }

    // MARK: - Decision 2266: every pack of a release in one day

    @Test
    fun everyShippedPackCopiesInOneDay() {
        val budget = MapPackCopyBudget()
        val day = utcInstant(2026, 12, 26)
        for (folder in listOf("fukuoka", "kansai", "hongkong", "rovaniemi")) {
            val text = StringsAndWiringTestSources
                .repositoryFile("RailwayGameApp/Resources/MapPacks/$folder/pack.json")
                .readText()
            val parts = MapPackCopyBudget.listedFileSizes(text).keys
                .mapNotNull { if ('/' in it) it.substringBefore('/') else null }.toSortedSet()
            val whole = listOf(folder to MapPackCopyBudget.baseBytes(text) + text.encodeToByteArray().size) +
                parts.map { it to MapPackCopyBudget.partBytes(it, text) }
            for ((pack, bytes) in whole) {
                assertTrue(pack, budget.canWrite(bytes, pack, bytes, day))
                budget.recordWrite(bytes, pack, day)
            }
        }
        assertTrue("what the limit before decision 2266 cut off", budget.appWideBytes > 450_000_000L)
        assertTrue(budget.appWideBytes < MapPackCopyBudget.APP_WIDE_DAILY_LIMIT_BYTES)
    }

    // MARK: - F5: Unused copy 24-hour retention

    @Test
    fun unusedCopyPruningWaits24Hours() {
        val modified = utcInstant(2026, 12, 22, hour = 10)
        assertFalse(MapPackCopyBudget.shouldPruneUnusedCopy(modified, modified.plusSeconds(3_600L)))
        assertFalse(MapPackCopyBudget.shouldPruneUnusedCopy(modified, modified.plusSeconds(86_399L)))
        assertTrue(MapPackCopyBudget.shouldPruneUnusedCopy(modified, modified.plusSeconds(86_400L)))
        assertTrue(MapPackCopyBudget.shouldPruneUnusedCopy(null, modified))
    }

    // MARK: - Decision 1828 (L3-01): an update fits whole, or is not begun

    @Test
    fun updateThatDoesNotFitWholeIsRefusedBeforeAnyCopyGoes() {
        val budget = MapPackCopyBudget()
        val day1 = utcInstant(2026, 12, 22)
        val day2 = utcInstant(2026, 12, 23)
        val whole = 104_000_000L
        budget.recordWrite(730_000_000L, "kansai", day1)

        assertTrue(budget.canWrite(60_000L, "fukuoka", whole, day1))
        assertFalse(budget.canWrite(whole, "fukuoka", whole, day1))
        assertTrue(budget.canWrite(whole, "fukuoka", whole, day2))
    }

    @Test
    fun bytesToUpdateCountsWhatIsLeftOfTheSameFolder() {
        val listed = mapOf(
            "basemap.pmtiles" to 1_000L,
            "heights.dat" to 500L,
            "fukuoka-saga/basemap.pmtiles" to 90L,
            "fukuoka-saga/buildings.pmtiles" to 40L,
            "fukuoka-saga/road_levels.dat" to 7L,
            "fukuoka-oita/basemap.pmtiles" to 10_000L,
        )
        val held = mapOf(
            "fukuoka-saga/basemap.pmtiles" to 80L,
            "fukuoka-saga/buildings.pmtiles" to 40L,
            "heights.dat" to 500L,
        )
        fun bytes(name: String, own: Long): Long =
            MapPackCopyBudget.bytesToUpdate(name, own, listed) { held[it] }

        assertEquals(
            "with the road levels not held yet, not the buildings held",
            97L,
            bytes("fukuoka-saga/basemap.pmtiles", 90L),
        )
        assertEquals(
            "a file of the base pack counts the base pack alone",
            1_500L,
            bytes("heights.dat", 500L),
        )
        assertEquals(500L, MapPackCopyBudget.bytesToUpdate("heights.dat", 500L, emptyMap()) { null })
    }

    // MARK: - Decision 1828 (L3-06): whole copies of the right version

    @Test
    fun copyCutShortIsNotWhole() {
        assertTrue(MapPackCopyBudget.isWholeCopy(514L, 514L))
        assertFalse(MapPackCopyBudget.isWholeCopy(513L, 514L))
        assertFalse(MapPackCopyBudget.isWholeCopy(515L, 514L))
        assertTrue(MapPackCopyBudget.isWholeCopy(514L, null))
    }

    @Test
    fun heldCopyOfTheSameSizeFromAnotherVersionIsCompared() {
        fun held(heldBytes: Long?, sourceBytes: Long?, heldVersion: Int?, currentVersion: Int?): MapPackCopyBudget.HeldCopy =
            MapPackCopyBudget.heldCopy(heldBytes, sourceBytes, heldVersion, currentVersion)

        assertEquals(MapPackCopyBudget.HeldCopy.REUSE, held(100L, 100L, 9, 9))
        assertEquals(MapPackCopyBudget.HeldCopy.COMPARE_CONTENTS, held(100L, 100L, 9, 10))
        assertEquals("copied before the version was kept", MapPackCopyBudget.HeldCopy.COMPARE_CONTENTS, held(100L, 100L, null, 10))
        assertEquals("the system does not say its version", MapPackCopyBudget.HeldCopy.REUSE, held(100L, 100L, 9, null))
        assertEquals(MapPackCopyBudget.HeldCopy.REUSE, held(100L, 100L, null, null))
        assertEquals(MapPackCopyBudget.HeldCopy.REPLACE, held(100L, 101L, 9, 9))
        assertEquals(MapPackCopyBudget.HeldCopy.REPLACE, held(null, 100L, null, 9))
        assertEquals(MapPackCopyBudget.HeldCopy.REPLACE, held(100L, null, 9, 9))
        assertEquals(MapPackCopyBudget.HeldCopy.REPLACE, held(0L, 0L, 9, 9))
    }

    @Test
    fun onlyEarlierLaunchesStagingsAreLeftovers() {
        val run = "RUN"
        val own = MapPackCopyBudget.stagingName(run)
        val earlier = MapPackCopyBudget.stagingName("BEFORE")
        val decision1812 = "staging-${UUID.randomUUID()}"
        assertNotEquals(own, MapPackCopyBudget.stagingName(run))
        assertEquals(
            listOf(earlier, decision1812),
            MapPackCopyBudget.leftoverStagings(listOf("MapPacks", own, earlier, decision1812), run),
        )
    }

    // MARK: - Manifest byte helpers & trilingual copy

    @Test
    fun manifestBaseAndPartBytesMatchShippedFukuokaAndOtherPacks() {
        val fukuokaManifest = StringsAndWiringTestSources
            .repositoryFile("RailwayGameApp/Resources/MapPacks/fukuoka/pack.json")
            .readText()
        val baseBytes = MapPackCopyBudget.baseBytes(fukuokaManifest)
        assertTrue("fukuoka base bytes > 50 MB: $baseBytes", baseBytes > 50_000_000L)
        val sagaBytes = MapPackCopyBudget.partBytes("fukuoka-saga", fukuokaManifest)
        assertTrue("fukuoka-saga bytes > 5 MB: $sagaBytes", sagaBytes > 5_000_000L)
        val listed = MapPackCopyBudget.listedFileSizes(fukuokaManifest)
        val listedSum = listed.values.sum()
        val partFolders = listed.keys.mapNotNull { key ->
            if ('/' in key) key.substringBefore('/') else null
        }.toSet()
        val partsSum = partFolders.sumOf { MapPackCopyBudget.partBytes(it, fukuokaManifest) }
        assertEquals(listedSum, baseBytes + partsSum)

        // All four shipped overseas packs parse cleanly and sum consistently.
        for (folder in listOf("hongkong", "fukuoka", "kansai", "rovaniemi")) {
            val text = StringsAndWiringTestSources
                .repositoryFile("RailwayGameApp/Resources/MapPacks/$folder/pack.json")
                .readText()
            val files = MapPackCopyBudget.listedFileSizes(text)
            assertTrue("$folder must list files", files.isNotEmpty())
            val base = MapPackCopyBudget.baseBytes(text)
            assertTrue("$folder base bytes > 0", base > 0L)
            val subFolders = files.keys.mapNotNull { if ('/' in it) it.substringBefore('/') else null }.toSet()
            assertEquals(files.values.sum(), base + subFolders.sumOf { MapPackCopyBudget.partBytes(it, text) })
        }

        // Malformed manifest yields empty / 0.
        assertEquals(emptyMap<String, Long>(), MapPackCopyBudget.listedFileSizes("not json"))
        assertEquals(0L, MapPackCopyBudget.baseBytes("{}"))
        assertEquals(0L, MapPackCopyBudget.partBytes("fukuoka-saga", "{}"))
    }

    @Test
    fun exhaustedNoteIsTrilingual() {
        assertEquals("今天已重試多次，暫停複製地圖資料。請明天再試。", MapPackCopyBudget.exhaustedNote(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("Too many map retries today. Copy paused until tomorrow.", MapPackCopyBudget.exhaustedNote(AdvisorLanguage.ENGLISH))
        assertEquals(
            "本日の地図データの再試行上限に達したため、コピーを一時停止しています。明日もう一度お試しください。",
            MapPackCopyBudget.exhaustedNote(AdvisorLanguage.JAPANESE),
        )
    }

    @Test
    fun dailyCopyLimitNoteIsTrilingualAndSaysNothingOfRetries() {
        assertEquals("今日地圖複製額度已達上限，剩餘更新請明天再試。", MapPackCopyBudget.dailyCopyLimitNote(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("Daily map copy limit reached. Remaining updates will resume tomorrow.", MapPackCopyBudget.dailyCopyLimitNote(AdvisorLanguage.ENGLISH))
        assertEquals("本日の地図データのコピー上限に達しました。残りの更新は明日再開します。", MapPackCopyBudget.dailyCopyLimitNote(AdvisorLanguage.JAPANESE))
    }

    // MARK: - Cross-Platform Zero-Drift Checks Against Swift Original

    @Test
    fun constantsEnumsJsonSchemaAndTranslationsMatchSwiftOriginal() {
        assertTrue("public static let perPackMultiplier: Int64 = 2" in swiftBudget)
        assertTrue("public static let appWideDailyLimitBytes: Int64 = 800_000_000" in swiftBudget)
        assertTrue("public static let unusedCopyRetentionSeconds: TimeInterval = 86_400" in swiftBudget)
        assertTrue("public static let defaultsKey = \"mapPacks.copyBudget.v1\"" in swiftBudget)

        assertEquals(2L, MapPackCopyBudget.PER_PACK_MULTIPLIER)
        assertEquals(800_000_000L, MapPackCopyBudget.APP_WIDE_DAILY_LIMIT_BYTES)
        assertEquals(86_400L, MapPackCopyBudget.UNUSED_COPY_RETENTION_SECONDS)
        assertEquals("mapPacks.copyBudget.v1", MapPackCopyBudget.DEFAULTS_KEY)

        // HeldCopy cases in exact order.
        val heldSection = swiftBudget.substringAfter("public enum HeldCopy:").substringBefore("\n    }\n")
        val swiftHeldCases = Regex("""(?m)^\s*case\s+(\w+)$""").findAll(heldSection).map { it.groupValues[1] }.toList()
        assertEquals(swiftHeldCases, MapPackCopyBudget.HeldCopy.entries.map { it.rawValue })

        // Codable stored properties match JSON keys emitted by encodeJson().
        for (prop in listOf("dayKey", "appWideBytes", "bytesByPack")) {
            assertTrue("public private(set) var $prop:" in swiftBudget)
            assertTrue("\"$prop\":" in MapPackCopyBudget().encodeJson())
        }

        // Trilingual exhaustedNote matches Swift + Japanese translation table.
        val en = MapPackCopyBudget.exhaustedNote(AdvisorLanguage.ENGLISH)
        val zh = MapPackCopyBudget.exhaustedNote(AdvisorLanguage.TRADITIONAL_CHINESE)
        val ja = MapPackCopyBudget.exhaustedNote(AdvisorLanguage.JAPANESE)
        assertTrue("\"$en\"" in swiftBudget)
        assertTrue("\"$zh\"" in swiftBudget)
        val jaTable = StringsAndWiringTestSources
            .repositoryFile("Sources/GamePresentation/Translations/Japanese_T_Z.swift")
            .readText()
        assertTrue("$en\t$ja" in jaTable)

        // Decision 2266: and dailyCopyLimitNote.
        assertTrue("\"${MapPackCopyBudget.dailyCopyLimitNote(AdvisorLanguage.ENGLISH)}\"" in swiftBudget)
        assertTrue("\"${MapPackCopyBudget.dailyCopyLimitNote(AdvisorLanguage.TRADITIONAL_CHINESE)}\"" in swiftBudget)
        val dailyTable = StringsAndWiringTestSources
            .repositoryFile("Sources/GamePresentation/Translations/Japanese_D_K.swift")
            .readText()
        val daily = MapPackCopyBudget.dailyCopyLimitNote(AdvisorLanguage.ENGLISH) + "\t" +
            MapPackCopyBudget.dailyCopyLimitNote(AdvisorLanguage.JAPANESE)
        assertTrue(daily in dailyTable)

        // Pure Kotlin check.
        val ktSource = StringsAndWiringTestSources.source("MapPackCopyBudget.kt")
        assertFalse(Regex("""(?m)^import (android|androidx|com\.google)\.""").containsMatchIn(ktSource))
    }

    @Test
    fun swiftCopyBudgetSourceHashLockMatchesPortedContract() {
        assertEquals(
            "MapPackCopyBudget.swift changed on iOS — port the diff to Kotlin before updating this hash lock.",
            IOS_SWIFT_HASH,
            fnv1a64(stripSwiftCommentsAndWhitespace(swiftBudget)),
        )
    }

    private fun stripSwiftCommentsAndWhitespace(text: String): String {
        val out = StringBuilder(text.length)
        var i = 0
        val n = text.length
        var inStr = false
        while (i < n) {
            val c = text[i]
            if (inStr) {
                out.append(c)
                if (c == '\\' && i + 1 < n) {
                    out.append(text[i + 1])
                    i += 2
                    continue
                }
                if (c == '"') inStr = false
                i++
                continue
            }
            if (c == '/' && i + 1 < n && text[i + 1] == '/') {
                while (i < n && text[i] != '\n') i++
                continue
            }
            if (c == '/' && i + 1 < n && text[i + 1] == '*') {
                var depth = 1
                i += 2
                while (i < n && depth > 0) {
                    if (text[i] == '/' && i + 1 < n && text[i + 1] == '*') {
                        depth++
                        i += 2
                    } else if (text[i] == '*' && i + 1 < n && text[i + 1] == '/') {
                        depth--
                        i += 2
                    } else {
                        i++
                    }
                }
                continue
            }
            if (c == '"') {
                inStr = true
                out.append(c)
                i++
                continue
            }
            if (!c.isWhitespace()) out.append(c)
            i++
        }
        return out.toString()
    }

    private fun fnv1a64(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) {
            digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        }
        return digest.toString(16).padStart(16, '0')
    }

    private companion object {
        const val IOS_SWIFT_HASH = "79e16f624c165a2d"
    }
}
