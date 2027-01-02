package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.MapPackDownloadsEngine.Choices
import io.github.a91453.railwaygame.MapPackDownloadsEngine.FileCheck
import io.github.a91453.railwaygame.MapPackDownloadsEngine.Locator
import io.github.a91453.railwaygame.MapPackDownloadsEngine.MapPack
import io.github.a91453.railwaygame.MapPackDownloadsEngine.MapPackPart
import io.github.a91453.railwaygame.MapPackDownloadsEngine.MapPackStatus
import io.github.a91453.railwaygame.MapPackDownloadsEngine.OverseasMap
import io.github.a91453.railwaygame.MapPackDownloadsEngine.Refusal
import io.github.a91453.railwaygame.MapPackDownloadsEngine.RefusalObservation
import io.github.a91453.railwaygame.MapPackDownloadsEngine.Store
import io.github.a91453.railwaygame.MapPackDownloadsEngine.Trouble
import java.io.File
import java.nio.file.Files
import java.nio.file.attribute.FileTime
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2209: 1:1 parity tests for [MapPackDownloadsEngine] against
 * `Sources/GamePresentation/MapPackDownloads.swift` compiled with
 * Apple Swift 6.4.4.
 *
 * Includes 6 golden sweeps (2,955 rows total), real shipped map pack checks,
 * concurrency & listener tests, Swift source SHA-256 locks, and engine hygiene
 * guards (single top-level object, no locale/JDK 21 APIs).
 */
class MapPackDownloadsEngineTest {
    private class Rng(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun below(bound: Int): Int = (next() % bound.toULong()).toInt()
    }

    private class Rows(private val name: String) {
        private val items = ArrayList<String>()

        fun add(row: String) {
            items.add(row)
        }

        fun check(expectedCount: Int, expectedSha256: String) {
            val text = items.joinToString("") { "$it\n" }
            assertEquals("$name: row count", expectedCount, items.size)
            assertEquals("$name: SHA-256", expectedSha256, sha256Hex(text))
        }
    }

    private companion object {
        val LANGUAGES = listOf(
            AdvisorLanguage.ENGLISH,
            AdvisorLanguage.TRADITIONAL_CHINESE,
            AdvisorLanguage.JAPANESE,
        )
        val LANG_CODES = listOf("en", "tc", "ja")

        fun sha256Hex(text: String): String =
            sha256Hex(text.encodeToByteArray())

        fun sha256Hex(bytes: ByteArray): String {
            val digest = TaiwanOverlayCrypto.sha256(bytes)
            val hexChars = "0123456789abcdef"
            val out = CharArray(digest.size * 2)
            for (i in digest.indices) {
                val b = digest[i].toInt() and 0xFF
                out[i * 2] = hexChars[b ushr 4]
                out[i * 2 + 1] = hexChars[b and 0x0F]
            }
            return String(out)
        }

        fun bit(value: Boolean): String = if (value) "1" else "0"
        fun opt(value: String?): String = value ?: "-"
        fun optInt(value: Int?): String = value?.toString() ?: "-"
        fun optLong(value: Long?): String = value?.toString() ?: "-"

        fun swiftStep(step: Choices.LaunchStep): String = when (step) {
            Choices.LaunchStep.READ -> "read"
            Choices.LaunchStep.FETCH -> "fetch"
            Choices.LaunchStep.WAIT -> "wait"
        }

        fun swiftOffer(offer: Choices.Offer): String = when (offer) {
            Choices.Offer.NONE -> "none"
            Choices.Offer.REMOVE -> "remove"
            Choices.Offer.IN_USE -> "inUse"
            Choices.Offer.DOWNLOAD -> "download"
            Choices.Offer.GET -> "get"
            Choices.Offer.UPDATE -> "update"
            Choices.Offer.CANCEL -> "cancel"
            Choices.Offer.RETRY -> "retry"
        }

        fun swiftTrouble(trouble: Trouble?): String = when (trouble) {
            null -> "nil"
            Trouble.STALLED -> "Optional(GamePresentation.MapPackTrouble.stalled)"
            Trouble.SYSTEM_CACHE -> "Optional(GamePresentation.MapPackTrouble.systemCache)"
            Trouble.INSUFFICIENT_STORAGE -> "Optional(GamePresentation.MapPackTrouble.insufficientStorage)"
        }

        fun makeJSON(bytes: Int): ByteArray {
            val prefix = "{\"ok\":true,\"pad\":\""
            val suffix = "\"}"
            val pad = maxOf(0, bytes - prefix.length - suffix.length)
            return (prefix + "a".repeat(pad) + suffix).encodeToByteArray()
        }

        fun makePMTiles(bytes: Int, fill: Byte = 7, dirComp: Int = 2, tileComp: Int = 1): ByteArray {
            val n = maxOf(200, bytes)
            val d = ByteArray(n)
            "PMTiles".encodeToByteArray().copyInto(d, 0)
            d[7] = 3
            fun putU64(offset: Int, v: ULong) {
                for (i in 0 until 8) d[offset + i] = ((v shr (8 * i)) and 0xFFuL).toByte()
            }
            putU64(8, 127uL); putU64(16, 20uL)
            putU64(24, 147uL); putU64(32, 10uL)
            putU64(40, 157uL); putU64(48, 0uL)
            putU64(56, 157uL); putU64(64, (n - 157).toULong())
            d[97] = dirComp.toByte()
            d[98] = tileComp.toByte()
            if (dirComp == 2) {
                d[127] = 0x1F
                d[128] = 0x8B.toByte()
            } else {
                d[127] = 0xAA.toByte()
                d[128] = 0xBB.toByte()
            }
            for (i in 157 until n) d[i] = fill
            return d
        }

        fun makeGrid(bytes: Int, magic: String, version: Int, rows: Int = 4, cols: Int = 8): ByteArray {
            val header = 40
            val table = 4 * (rows + 1)
            val start = header + table
            fun encodeVarint(v: Int): List<Byte> {
                var x = v
                val out = ArrayList<Byte>()
                do {
                    var b = x and 0x7F
                    x = x ushr 7
                    if (x != 0) b = b or 0x80
                    out.add(b.toByte())
                } while (x != 0)
                return out
            }
            val minPerRow = 3
            val targetPayload = maxOf(rows * minPerRow, bytes - start)
            val extra = targetPayload - rows * minPerRow
            val rowBytes = ArrayList<List<Byte>>()
            for (r in 0 until rows) {
                if (r == 1 && rows >= 4 && extra > 0) {
                    rowBytes.add(List(minPerRow + extra) { 0x02.toByte() })
                } else {
                    rowBytes.add(listOf(2.toByte(), 0.toByte()) + encodeVarint(cols - 1))
                }
            }
            val payload = ArrayList<Byte>()
            val offsets = ArrayList<Int>()
            offsets.add(0)
            for (rb in rowBytes) {
                payload.addAll(rb)
                offsets.add(payload.size)
            }
            val d = ByteArray(start + payload.size)
            magic.encodeToByteArray().copyInto(d, 0)
            fun putU16(at: Int, v: Int) {
                d[at] = (v and 0xFF).toByte()
                d[at + 1] = ((v ushr 8) and 0xFF).toByte()
            }
            fun putU32(at: Int, v: UInt) {
                for (i in 0 until 4) d[at + i] = ((v shr (8 * i)) and 0xFFu).toByte()
            }
            fun putU64(at: Int, v: Long) {
                for (i in 0 until 8) d[at + i] = ((v ushr (8 * i)) and 0xFFL).toByte()
            }
            putU16(4, version)
            putU64(8, 25.0.toRawBits())
            putU64(16, 121.0.toRawBits())
            putU64(24, 0.001.toRawBits())
            putU32(32, rows.toUInt())
            putU32(36, cols.toUInt())
            for ((idx, off) in offsets.withIndex()) putU32(header + 4 * idx, off.toUInt())
            for (i in payload.indices) d[start + i] = payload[i]
            return d
        }

        fun makeRecord(bytes: Int, magic: String, version: Int = 1): ByteArray {
            val d = ByteArray(maxOf(40, bytes)) { 0x2A }
            magic.encodeToByteArray().copyInto(d, 0)
            d[4] = (version and 0xFF).toByte()
            d[5] = ((version ushr 8) and 0xFF).toByte()
            return d
        }

        fun makeTWX(
            layer: Int,
            chunks: Int = 1,
            extraBody: Int = 32,
            flags: Int = 0,
            version: Int = 1,
            badChecksum: Boolean = false,
        ): ByteArray {
            val bodyLen = 12 + chunks * 16 + extraBody
            val body = ByteArray(bodyLen) { 0x33 }
            "TWX1".encodeToByteArray().copyInto(body, 0)
            body[4] = (version and 0xFF).toByte()
            body[5] = ((version ushr 8) and 0xFF).toByte()
            body[6] = layer.toByte()
            body[7] = flags.toByte()
            for (i in 0 until 4) body[8 + i] = ((chunks ushr (8 * i)) and 0xFF).toByte()
            val sum = TaiwanOverlayCrypto.sha256(body)
            if (badChecksum) sum[0] = (sum[0].toInt() xor 0xFF).toByte()
            return body + sum
        }

        fun makeBoxes(bytes: Int, use64BitSecond: Boolean = false): ByteArray {
            val total = maxOf(48, bytes)
            val firstSize = 24
            val secondSize = total - firstSize
            val d = ByteArray(total) { 0x55 }
            fun putBE32(at: Int, v: Int) {
                for (i in 0 until 4) d[at + i] = ((v ushr (24 - 8 * i)) and 0xFF).toByte()
            }
            fun putBE64(at: Int, v: Long) {
                for (i in 0 until 8) d[at + i] = ((v ushr (56 - 8 * i)) and 0xFFL).toByte()
            }
            putBE32(0, firstSize)
            "ftyp".encodeToByteArray().copyInto(d, 4)
            if (use64BitSecond && secondSize >= 16) {
                putBE32(firstSize, 1)
                "mdat".encodeToByteArray().copyInto(d, firstSize + 4)
                putBE64(firstSize + 8, secondSize.toLong())
            } else {
                putBE32(firstSize, secondSize)
                "mdat".encodeToByteArray().copyInto(d, firstSize + 4)
            }
            return d
        }
    }

    // region Swift 6.4.4 Golden Sweeps (6 sweeps, 2,955 rows)

    @Test
    fun sweep1StaticMetaAndTextsMatchesSwift644() {
        val rows = Rows("staticMetaAndTexts")
        rows.add("OPEN|" + OverseasMap.entries.filter { it in MapPackDownloadsEngine.OPEN_CITIES }.joinToString(",") { it.rawValue })
        rows.add("NOTIF|${MapPackDownloadsEngine.STATUS_CHANGED}|${MapPackDownloadsEngine.PROGRESS_CHANGED}")
        for (city in OverseasMap.entries) {
            rows.add(
                listOf(
                    "CITY", city.rawValue, city.packFolder, bit(city.downloadsOnDemand), bit(city.supportsPartDownloads),
                    city.assetPackID, city.assetPackFolderPath, city.assetPackManifestPath,
                    city.assetPackPath("pack.json"), city.assetPackPath("fukuoka-saga/basemap.pmtiles"),
                    city.partFolders.joinToString(","),
                    city.parts.joinToString(",") { it.assetPackID },
                    city.assetPackIDs.joinToString(","),
                    bit(city.isCarried()), optInt(city.downloadMegabytes()), optInt(city.baseDownloadMegabytes()),
                    optInt(city.partDownloadMegabytes("fukuoka-saga")),
                ).joinToString("|"),
            )
            for ((li, lang) in LANGUAGES.withIndex()) {
                val lc = LANG_CODES[li]
                rows.add(
                    listOf(
                        "CITYTXT", city.rawValue, lc,
                        city.name(lang), city.pickerName(lang), city.mapPackTitle(lang),
                        city.unreadableText(lang), city.outdatedText(lang),
                        city.partsStillComingText(lang), city.notSavedText(lang),
                        city.downloadedReopenText(lang), city.downloadedText(lang),
                    ).joinToString("|"),
                )
                for (folder in city.partFolders + "unknown-part") {
                    rows.add("PARTTITLE|${city.rawValue}|$lc|$folder|${city.partTitle(folder, lang)}")
                }
            }
        }
        val shortStatuses = listOf(
            MapPackStatus.Bundled,
            MapPackStatus.Downloading,
            MapPackStatus.Downloaded,
            MapPackStatus.Refused(Refusal.NoManifest),
            MapPackStatus.Refused(Refusal.OtherCity("kinmen")),
            MapPackStatus.Refused(Refusal.Incomplete("basemap.pmtiles")),
            MapPackStatus.Refused(Refusal.DiffersFromBundled),
            MapPackStatus.Refused(Refusal.Damaged("hkmtr.json")),
            MapPackStatus.Refused(Refusal.Damaged("a\"b\\c\nd\te\u0000\u0001\u007F臺")),
            MapPackStatus.Failed("offline"),
            MapPackStatus.Failed("stalled: no progress for 60 s at 1%"),
            MapPackStatus.Failed("NSCocoaErrorDomain (513)"),
            MapPackStatus.Failed("Domain=Commerce Code=-88404"),
            MapPackStatus.Failed("0x90008000"),
            MapPackStatus.Failed("Staged Subpaths.plist"),
            MapPackStatus.Failed("x".repeat(599)),
            MapPackStatus.Failed("x".repeat(600)),
            MapPackStatus.Failed("x".repeat(601)),
            MapPackStatus.Failed("x".repeat(800)),
            MapPackStatus.Failed("e\u0301".repeat(605)),
            MapPackStatus.Failed("\uD83C\uDDEF\uD83C\uDDF5".repeat(605)),
            MapPackStatus.Earlier,
            MapPackStatus.Removed,
            MapPackStatus.NotAsked,
        )
        for ((si, st) in shortStatuses.withIndex()) {
            rows.add("ST|$si|${bit(st.isWaiting)}|${bit(st.canBeAsked)}|${st.reportText}")
        }
        val textStatuses = listOf(
            MapPackStatus.Bundled,
            MapPackStatus.Downloading,
            MapPackStatus.Downloaded,
            MapPackStatus.Refused(Refusal.NoManifest),
            MapPackStatus.Failed("offline"),
            MapPackStatus.Failed("stalled: no progress for 60 s at 1%"),
            MapPackStatus.Failed("NSCocoaErrorDomain (513)"),
            MapPackStatus.Earlier,
            MapPackStatus.Removed,
            MapPackStatus.NotAsked,
        )
        for ((si, st) in textStatuses.withIndex()) {
            for ((li, lang) in LANGUAGES.withIndex()) {
                for (carried in listOf(false, true)) {
                    for (pct in listOf(null, 0, 42, 99)) {
                        for (queued in listOf(false, true)) {
                            rows.add("STTXT|$si|${LANG_CODES[li]}|${bit(carried)}|${optInt(pct)}|${bit(queued)}|${st.text(lang, carried, pct, queued)}")
                        }
                    }
                }
            }
        }
        for (city in OverseasMap.entries) {
            for ((si, st) in textStatuses.withIndex()) {
                for ((li, lang) in LANGUAGES.withIndex()) {
                    val pcts = if (st == MapPackStatus.Downloading || st == MapPackStatus.Earlier) listOf(null, 7, 99) else listOf(null)
                    val mbs = if (st == MapPackStatus.NotAsked) listOf(null, 153) else listOf(null)
                    val qs = if (st == MapPackStatus.Downloading) listOf(false, true) else listOf(false)
                    val taps = if (
                        st == MapPackStatus.Failed("offline") ||
                        st == MapPackStatus.Failed("stalled: no progress for 60 s at 1%") ||
                        st == MapPackStatus.Failed("NSCocoaErrorDomain (513)") ||
                        st == MapPackStatus.Refused(Refusal.NoManifest)
                    ) {
                        listOf(false, true)
                    } else {
                        listOf(false)
                    }
                    for (pct in pcts) {
                        for (mb in mbs) {
                            for (q in qs) {
                                for (tap in taps) {
                                    rows.add(
                                        "ND|${city.rawValue}|$si|${LANG_CODES[li]}|${optInt(pct)}|${optInt(mb)}|${bit(q)}|${bit(tap)}|" +
                                            city.notDownloadedText(st, lang, pct, mb, q, tap),
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        rows.check(916, "20865f94fb0bbea90d40dfb1a976fec4ffcae0be1d0d67b12f40afc615ecdcfd")
    }

    @Test
    fun sweep2ChoicesAndOffersMatchesSwift644() {
        val rows = Rows("choicesAndOffers")
        rows.add(
            "KEYS|${Choices.KEY}|${Choices.WANTED_KEY}|${Choices.REMOVED_PARTS_KEY}|${Choices.WANTED_PARTS_KEY}|" +
                "${Choices.TRIES_WHILE_EARLIER}|${Choices.LOOK_AGAIN_SECONDS}",
        )
        val allRefusals = listOf(
            null,
            Refusal.NoManifest,
            Refusal.OtherCity("kinmen"),
            Refusal.Incomplete("basemap.pmtiles"),
            Refusal.DiffersFromBundled,
            Refusal.Damaged("hkmtr.json"),
            Refusal.Damaged("a\"b\\c\nd\te\u0000\u0001\u007F臺"),
        )
        for ((ri, r) in allRefusals.withIndex()) {
            for (wanted in listOf(false, true)) {
                for (onDevice in listOf(false, true)) {
                    rows.add("LSTEP|$ri|${bit(wanted)}|${bit(onDevice)}|${swiftStep(Choices.launchStep(r, wanted, onDevice))}")
                }
            }
        }
        val offerStatuses = listOf(
            MapPackStatus.Bundled,
            MapPackStatus.Downloading,
            MapPackStatus.Downloaded,
            MapPackStatus.Refused(Refusal.NoManifest),
            MapPackStatus.Refused(Refusal.Damaged("hkmtr.json")),
            MapPackStatus.Failed("offline"),
            MapPackStatus.Failed("stalled: no progress for 60 s at 1%"),
            MapPackStatus.Failed("NSCocoaErrorDomain (513)"),
            MapPackStatus.Earlier,
            MapPackStatus.Removed,
            MapPackStatus.NotAsked,
        )
        for (city in OverseasMap.entries) {
            for ((si, st) in offerStatuses.withIndex()) {
                for (carried in listOf(false, true)) {
                    for (playing in listOf(false, true)) {
                        for (queued in listOf(false, true)) {
                            val o = Choices.offer(city, st, carried, playing, queued)
                            rows.add("COFFER|${city.rawValue}|$si|${bit(carried)}|${bit(playing)}|${bit(queued)}|${swiftOffer(o)}")
                        }
                    }
                }
            }
        }
        val sampleParts = listOf(
            MapPackPart(OverseasMap.FUKUOKA, "fukuoka-saga"),
            MapPackPart(OverseasMap.FUKUOKA, "fukuoka-yamaguchi"),
            MapPackPart(OverseasMap.KANSAI, "kansai-kyoto"),
            MapPackPart(OverseasMap.TOKYO, "tokyo-kanagawa"),
            MapPackPart(OverseasMap.HONG_KONG, "custom-part"),
        )
        for (part in sampleParts) {
            for ((si, st) in offerStatuses.withIndex()) {
                for (carried in listOf(false, true)) {
                    for (playing in listOf(false, true)) {
                        val o = Choices.offer(part, st, carried, playing, queued = false)
                        rows.add("POFFER|${part.city.rawValue}|${part.folder}|$si|${bit(carried)}|${bit(playing)}|${swiftOffer(o)}")
                    }
                }
            }
        }
        val allOffers = listOf(
            Choices.Offer.NONE,
            Choices.Offer.REMOVE,
            Choices.Offer.IN_USE,
            Choices.Offer.DOWNLOAD,
            Choices.Offer.GET,
            Choices.Offer.UPDATE,
            Choices.Offer.CANCEL,
            Choices.Offer.RETRY,
        )
        for ((li, lang) in LANGUAGES.withIndex()) {
            val lc = LANG_CODES[li]
            rows.add(
                "BULK|$lc|${Choices.updatedReopenNote(lang)}|${Choices.queuedNote(lang)}|" +
                    "${Choices.downloadAllPartsTitle(lang)}|${Choices.removeAllPartsTitle(lang)}",
            )
            for ((d, t) in listOf(0 to 7, 2 to 7, 5 to 5)) {
                rows.add("PTITLE|$lc|$d|$t|${Choices.prefecturePacksTitle(d, t, lang)}")
            }
            for (o in allOffers) {
                rows.add("BTN|$lc|${swiftOffer(o)}|${opt(Choices.buttonTitle(o, lang))}")
                for (mb in listOf(null, 31)) {
                    for (still in listOf(false, true)) {
                        for (q in listOf(false, true)) {
                            for (ref in listOf(false, true)) {
                                val cn = Choices.note(o, OverseasMap.FUKUOKA, lang, mb, still, q, ref)
                                val pn = Choices.note(o, sampleParts[0], lang, mb, still, q, ref)
                                rows.add("NOTE|$lc|${swiftOffer(o)}|${optInt(mb)}|${bit(still)}|${bit(q)}|${bit(ref)}|${opt(cn)}|${opt(pn)}")
                            }
                        }
                    }
                }
            }
            for (city in OverseasMap.entries) {
                rows.add(
                    "CCONF|$lc|${city.rawValue}|${Choices.removalFailedNote(city, lang)}|" +
                        "${Choices.confirmation(city, lang)}|${Choices.removeAllPartsConfirmation(city, lang)}",
                )
            }
            for (part in sampleParts) {
                rows.add(
                    "PCONF|$lc|${part.city.rawValue}|${part.folder}|${Choices.removalFailedNote(part, lang)}|" +
                        Choices.confirmation(part, lang),
                )
            }
        }
        val baseTime = 1_000_000.0
        val deltas = listOf(null, -10.0, 0.0, 599.0, 599.999, 600.0, 600.001, 10_000.0)
        for ((si, st) in offerStatuses.withIndex()) {
            for (delta in deltas) {
                val last = delta?.let { baseTime - it }
                rows.add("LOOK|$si|${delta?.toString() ?: "nil"}|${bit(Choices.looksAgain(st, last, baseTime))}")
            }
        }
        val defaults = Choices.InMemoryDefaults()
        defaults.setStringArray(listOf("unknown", "tokyo", "hongKong"), Choices.KEY)
        rows.add("DEF0|" + Choices.removed(defaults).map { it.rawValue }.sorted().joinToString(","))
        Choices.setRemoved(OverseasMap.ROVANIEMI, true, defaults)
        rows.add("DEF1|" + (defaults.stringArray(Choices.KEY) ?: emptyList()).joinToString(","))
        Choices.setRemoved(OverseasMap.HONG_KONG, false, defaults)
        rows.add("DEF2|" + (defaults.stringArray(Choices.KEY) ?: emptyList()).joinToString(","))
        Choices.setWanted(OverseasMap.FUKUOKA, true, defaults)
        Choices.setWanted(OverseasMap.KANSAI, true, defaults)
        rows.add("DEF3|" + (defaults.stringArray(Choices.WANTED_KEY) ?: emptyList()).joinToString(","))
        Choices.setWanted(sampleParts[0], true, defaults)
        Choices.setRemoved(sampleParts[1], true, defaults)
        rows.add(
            "DEF4|" + (defaults.stringArray(Choices.WANTED_PARTS_KEY) ?: emptyList()).joinToString(",") + "|" +
                (defaults.stringArray(Choices.REMOVED_PARTS_KEY) ?: emptyList()).joinToString(","),
        )
        rows.check(1232, "c3bbe9c3ac39d6d0ff722f6c742ce9926f0ede91684aea1fc4883f174b8ff443")
    }

    @Test
    fun sweep3ManifestSizesAndHelpersMatchesSwift644() {
        val rows = Rows("manifestSizesAndHelpers")
        for (city in OverseasMap.entries) {
            if (city !in MapPackDownloadsEngine.OPEN_CITIES) continue
            val packFile = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/MapPacks/${city.packFolder}/pack.json")
            val data = packFile.readBytes()
            val sizes = MapPackDownloadsEngine.listedFileSizes(data)
            val mb = MapPackDownloadsEngine.megabytes(data)
            val bmb = MapPackDownloadsEngine.baseMegabytes(data)
            val bb = MapPackDownloadsEngine.baseBytes(data)
            val partInfo = (city.partFolders + "no-such-part").joinToString(",") { f ->
                "$f=${optInt(MapPackDownloadsEngine.partMegabytes(f, data))}/${MapPackDownloadsEngine.partBytes(f, data)}"
            }
            rows.add("REAL|${city.packFolder}|${sizes.size}|${optInt(mb)}|${optInt(bmb)}|$bb|$partInfo")
        }
        val syntheticManifests = listOf(
            "emptyObj" to "{}".encodeToByteArray(),
            "emptyFiles" to """{"id":"hongkong","files":{}}""".encodeToByteArray(),
            "zeroBytes" to """{"id":"hongkong","files":{"a.json":{"bytes":0}}}""".encodeToByteArray(),
            "belowHalf" to """{"id":"hongkong","files":{"a.json":{"bytes":499999}}}""".encodeToByteArray(),
            "atHalf" to """{"id":"hongkong","files":{"a.json":{"bytes":500000}}}""".encodeToByteArray(),
            "below1p5" to """{"id":"hongkong","files":{"a.json":{"bytes":1499999}}}""".encodeToByteArray(),
            "at1p5" to """{"id":"hongkong","files":{"a.json":{"bytes":1500000}}}""".encodeToByteArray(),
            "partsOnly" to """{"id":"fukuoka","files":{"fukuoka-saga/a":{"bytes":2500000},"fukuoka-saga/b":{"bytes":1000000}}}""".encodeToByteArray(),
            "mixed" to """{"id":"fukuoka","files":{"a":{"bytes":600000},"b":{"bytes":900000},"fukuoka-saga/c":{"bytes":2499999},"fukuoka-oita/d":{"bytes":2500000}}}""".encodeToByteArray(),
            "bom" to (byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + """{"id":"hongkong","files":{"a":{"bytes":2000000}}}""".encodeToByteArray()),
            "floatExact" to """{"id":"hongkong","files":{"a":{"bytes":2000000.0},"b":{"bytes":1e6}}}""".encodeToByteArray(),
            "floatFrac" to """{"id":"hongkong","files":{"a":{"bytes":10.5}}}""".encodeToByteArray(),
            "dupKey" to """{"id":"a","id":"b","files":{"x":{"bytes":1000000},"x":{"bytes":9000000}}}""".encodeToByteArray(),
            "negBytes" to """{"id":"hongkong","files":{"a":{"bytes":-100}}}""".encodeToByteArray(),
            "badEntry" to """{"id":"hongkong","files":{"a":{"bytes":"100"}}}""".encodeToByteArray(),
            "badJson" to "{".encodeToByteArray(),
        )
        for ((name, data) in syntheticManifests) {
            val sizes = MapPackDownloadsEngine.listedFileSizes(data).entries
                .sortedBy { it.key }
                .joinToString(",") { "${it.key}:${it.value}" }
            rows.add(
                listOf(
                    "SYN", name,
                    optInt(MapPackDownloadsEngine.megabytes(data)),
                    optInt(MapPackDownloadsEngine.baseMegabytes(data)),
                    optInt(MapPackDownloadsEngine.partMegabytes("fukuoka-saga", data)),
                    MapPackDownloadsEngine.baseBytes(data).toString(),
                    MapPackDownloadsEngine.partBytes("fukuoka-saga", data).toString(),
                    sizes,
                ).joinToString("|"),
            )
        }
        val earlierPairs = listOf(
            0L to 0L, 0L to 100L, -1L to 100L, 1L to 0L, 1L to 1L, 1L to 2L, 1L to 3L,
            49L to 100L, 50L to 100L, 51L to 100L, 50L to 101L, 51L to 101L, 100L to 100L, 200L to 100L,
        )
        for ((b, l) in earlierPairs) {
            rows.add("EARLIER|$b|$l|${bit(MapPackDownloadsEngine.mayBeEarlierVersion(b, l))}")
        }
        val descCases = listOf(
            emptyMap(),
            mapOf("MapPacks/hongkong/pack.json" to File("/x")),
            mapOf(
                "MapPacks/fukuoka-saga/basemap.pmtiles" to File("/x"),
                "MapPacks/hongkong/pack.json" to File("/y"),
                "MapPacks/fukuoka/pack.json" to File("/z"),
                "MapPacks/fukuoka/water.json" to File("/w"),
            ),
            mapOf("MapPacks" to File("/a"), "MapPacks//kansai/pack.json" to File("/b")),
        )
        for ((di, map) in descCases.withIndex()) {
            rows.add("DESC|$di|${MapPackDownloadsEngine.describeMapPackFiles(map)}")
        }
        // Decision 2406: Hong Kong's three track files are 649 bytes longer (22,084,800 to 22,085,449); no other row moved.
        // Decision 2416: Kansai's timetables are 43,224 bytes shorter (66,441,685 to 66,398,461); no other row moved.
        // Decision 2549: Kansai's timetables are 174,241 bytes longer with the special rapids (66,398,461 to 66,572,702: 67 MB, was 66); no other row moved.
        // Decision 2615: Rovaniemi's station names are 132 bytes longer with the Japanese ones (15,466,141 to 15,466,273); no other row moved.
        rows.check(38, "8b5d98170bf4cf59a7908d7a0d6a116c1d21ead06c59b350f5f1fe3f959713bc")
    }

    @Test
    fun sweep4FileCheckExhaustiveAndAllRealPacksMatchSwift644() {
        val rows = Rows("fileCheckExhaustive")
        val check = FileCheck()
        val packsDir = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/MapPacks")
        var realCount = 0
        for (city in OverseasMap.entries) {
            val root = File(packsDir, city.packFolder)
            val manifestFile = File(root, "pack.json")
            if (!manifestFile.isFile) continue
            val manifest = manifestFile.readBytes()
            for (name in MapPackDownloadsEngine.listedFileSizes(manifest).keys.sorted()) {
                val file = MapPack.place(name, root)
                if (!file.exists()) continue
                val p = check.problem(name, file)
                assertNull("${city.packFolder}/$name unexpectedly flagged: $p", p)
                rows.add("REALCHK|${city.packFolder}|$name|${opt(p)}")
                realCount += 1
            }
        }
        assertTrue("expected >= 130 real pack files", realCount >= 130)
        rows.add("REALCOUNT|$realCount")

        val cases = ArrayList<Triple<String, String, ByteArray>>()
        cases.add(Triple("empty", "a.json", ByteArray(0)))
        cases.add(Triple("extUpperJson", "A.JSON", """{"a":1}""".encodeToByteArray()))
        cases.add(Triple("extUpperGeo", "A.GEOJSON", "[1,2]".encodeToByteArray()))
        cases.add(Triple("extDotHidden", ".json", "not-json-nonzero".encodeToByteArray()))
        cases.add(Triple("extDirDotHidden", "dir/.json", "not-json-nonzero".encodeToByteArray()))
        cases.add(Triple("extDoubleDot", "a..json", "not-json".encodeToByteArray()))
        cases.add(Triple("extTrailSlash", "a.json/", "not-json".encodeToByteArray()))
        cases.add(Triple("extTrailDot", "a.", "not-json-nonzero".encodeToByteArray()))
        cases.add(Triple("extZeroedDefault", "notes.txt", ByteArray(100)))
        cases.add(Triple("extZeroedSmall", "notes.txt", ByteArray(10)))
        cases.add(Triple("extNonZeroHeadOnly", "notes.txt", ByteArray(100).also { it[0] = 1 }))
        cases.add(Triple("extNonZeroTailOnly", "notes.txt", ByteArray(100).also { it[99] = 1 }))
        cases.add(Triple("extNonZeroMidOnly", "notes.txt", ByteArray(129).also { it[64] = 1 }))
        cases.add(Triple("jsonObj", "a.json", makeJSON(200)))
        cases.add(Triple("jsonArr", "a.geojson", """[1, true, false, null, "hi", {"k":-3.5e2}]""".encodeToByteArray()))
        cases.add(Triple("jsonBom", "a.json", byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + """{"a":1}""".encodeToByteArray()))
        cases.add(Triple("jsonTrailComma", "a.json", "[1,]".encodeToByteArray()))
        cases.add(Triple("jsonTrailObjComma", "a.json", """{"a":1,}""".encodeToByteArray()))
        cases.add(Triple("jsonTopStr", "a.json", "\"str\"".encodeToByteArray()))
        cases.add(Triple("jsonTopNum", "a.json", "123".encodeToByteArray()))
        cases.add(Triple("jsonBadUtf8", "a.json", byteArrayOf(0x7B, 0x22, 0xFF.toByte(), 0x22, 0x3A, 0x31, 0x7D)))
        cases.add(Triple("jsonLoneSurr", "a.json", """["\uD800"]""".encodeToByteArray()))
        cases.add(Triple("jsonSurrPair", "a.json", """["\uD83D\uDE00"]""".encodeToByteArray()))
        cases.add(Triple("jsonBigExp", "a.json", "[1e999]".encodeToByteArray()))
        cases.add(Triple("jsonCtrl", "a.json", "[\"a\u0001b\"]".encodeToByteArray()))
        cases.add(Triple("jsonZeroTail", "a.json", makeJSON(200).also { it.fill(0, 120, 200) }))

        val pm = makePMTiles(300)
        cases.add(Triple("pmOkGzip", "b.pmtiles", pm))
        cases.add(Triple("pmOkNone", "b.pmtiles", makePMTiles(300, dirComp = 1, tileComp = 4)))
        cases.add(Triple("pmShort", "b.pmtiles", ByteArray(126)))
        cases.add(Triple("pmBadVer", "b.pmtiles", pm.copyOf().also { it[7] = 2 }))
        cases.add(Triple("pmBadRootSec", "b.pmtiles", pm.copyOf().also { it[16] = 0xFF.toByte(); it[17] = 0xFF.toByte() }))
        cases.add(Triple("pmBadMetaSec", "b.pmtiles", pm.copyOf().also { it[32] = 0xFF.toByte(); it[33] = 0xFF.toByte() }))
        cases.add(Triple("pmBadLeafSec", "b.pmtiles", pm.copyOf().also { it[48] = 0xFF.toByte(); it[49] = 0xFF.toByte() }))
        cases.add(Triple("pmBadTileSec", "b.pmtiles", pm.copyOf().also { it[64] = 0xFF.toByte(); it[65] = 0xFF.toByte() }))
        cases.add(Triple("pmRootLow", "b.pmtiles", pm.copyOf().also { it[8] = 100 }))
        cases.add(Triple("pmRootZero", "b.pmtiles", pm.copyOf().also { it[16] = 0 }))
        cases.add(Triple("pmTilesZero", "b.pmtiles", pm.copyOf().also { it[64] = 0; it[65] = 0 }))
        cases.add(Triple("pmBadComp", "b.pmtiles", pm.copyOf().also { it[97] = 5 }))
        cases.add(Triple("pmBadTileComp", "b.pmtiles", pm.copyOf().also { it[98] = 5 }))
        cases.add(Triple("pmGzip1ByteMid", "b.pmtiles", pm.copyOf().also { it[16] = 1 }))
        cases.add(
            Triple(
                "pmGzip1ByteEnd",
                "b.pmtiles",
                makePMTiles(200).also {
                    it[8] = 199.toByte(); it[16] = 1; it[56] = 127; it[64] = 72; it[199] = 0x1F
                },
            ),
        )
        cases.add(Triple("pmBadGzipBytes", "b.pmtiles", pm.copyOf().also { it[127] = 0 }))
        cases.add(Triple("pmZeroTail", "b.pmtiles", pm.copyOf().also { it.fill(0, 236, 300) }))

        for (m in listOf("HKFB", "HKSL")) {
            cases.add(Triple("recOk_$m", "f.dat", makeRecord(120, m)))
            cases.add(Triple("recShort_$m", "f.dat", m.encodeToByteArray()))
            cases.add(Triple("recBadVer_$m", "f.dat", makeRecord(120, m, version = 2)))
            cases.add(Triple("recZeroTail_$m", "f.dat", makeRecord(120, m).also { it.fill(0, 56, 120) }))
        }
        for ((m, v) in listOf("TWHG" to 1, "TWLC" to 1, "TWCV" to 1, "TWLP" to 1, "HKRL" to 1, "STRL" to 2)) {
            cases.add(Triple("gridOk_$m", "h.dat", makeGrid(200, m, v)))
            cases.add(Triple("gridBadVer_$m", "h.dat", makeGrid(200, m, v + 1)))
        }
        cases.add(Triple("gridShort", "h.dat", ByteArray(39) { 0x41 }))
        cases.add(Triple("gridUnknownAsciiOk", "h.dat", "ABCD".encodeToByteArray() + ByteArray(80) { 0x01 }))
        cases.add(Triple("gridUnknownAsciiZero", "h.dat", "ABCD".encodeToByteArray() + ByteArray(80)))
        cases.add(Triple("gridBadMagic", "h.dat", "abcd".encodeToByteArray() + ByteArray(80) { 0x01 }))

        val gBase = makeGrid(120, "TWHG", 1)
        cases.add(Triple("gridZeroCell", "h.dat", gBase.copyOf().also { it.fill(0, 24, 32) }))
        cases.add(
            Triple(
                "gridNaN",
                "h.dat",
                gBase.copyOf().also {
                    val b = Double.NaN.toRawBits()
                    for (i in 0 until 8) it[8 + i] = ((b ushr (8 * i)) and 0xFFL).toByte()
                },
            ),
        )
        cases.add(Triple("gridZeroRows", "h.dat", gBase.copyOf().also { it.fill(0, 32, 36) }))
        cases.add(
            Triple(
                "gridTooManyRows",
                "h.dat",
                gBase.copyOf().also {
                    val x = (1 shl 20) + 1
                    for (i in 0 until 4) it[32 + i] = ((x ushr (8 * i)) and 0xFF).toByte()
                },
            ),
        )
        cases.add(Triple("gridOffsetsShort", "h.dat", gBase.copyOf(50)))
        cases.add(Triple("gridOffsetsBadFirst", "h.dat", gBase.copyOf().also { it[40] = 1 }))
        cases.add(Triple("gridOffsetsNonMono", "h.dat", gBase.copyOf().also { it[44] = 9; it[48] = 5 }))
        cases.add(Triple("gridOffsetsBadLast", "h.dat", gBase.copyOf().also { it[56] = 1 }))
        cases.add(Triple("gridRow0Zeroed", "h.dat", gBase.copyOf().also { it[60] = 0; it[61] = 0 }))
        cases.add(Triple("gridRowLastZeroed", "h.dat", gBase.copyOf().also { it.fill(0, it.size - 3, it.size) }))
        cases.add(
            Triple(
                "grid5ByteVarint",
                "h.dat",
                ByteArray(40 + 8 + 5).also { d ->
                    "TWHG".encodeToByteArray().copyInto(d, 0)
                    d[4] = 1
                    fun putU32(at: Int, v: Int) {
                        for (i in 0 until 4) d[at + i] = ((v ushr (8 * i)) and 0xFF).toByte()
                    }
                    fun putU64(at: Int, v: Long) {
                        for (i in 0 until 8) d[at + i] = ((v ushr (8 * i)) and 0xFFL).toByte()
                    }
                    putU64(8, 25.0.toRawBits()); putU64(16, 121.0.toRawBits()); putU64(24, 0.001.toRawBits())
                    putU32(32, 1); putU32(36, 2)
                    putU32(40, 0); putU32(44, 5)
                    byteArrayOf(0x80.toByte(), 0x80.toByte(), 0x80.toByte(), 0x80.toByte(), 0x01).copyInto(d, 48)
                },
            ),
        )

        for (layer in 1..5) {
            cases.add(Triple("twxOk_$layer", "overlay.twx", makeTWX(layer)))
        }
        cases.add(Triple("twxShort", "overlay.twx", ByteArray(43)))
        cases.add(Triple("twxNoMagic", "overlay.twx", makeTWX(1).also { it[0] = 0 }))
        cases.add(Triple("twxBadVer", "overlay.twx", makeTWX(1, version = 2)))
        cases.add(Triple("twxBadLayer0", "overlay.twx", makeTWX(0)))
        cases.add(Triple("twxBadLayer6", "overlay.twx", makeTWX(6)))
        cases.add(Triple("twxBadFlags", "overlay.twx", makeTWX(1, flags = 1)))
        cases.add(Triple("twxIdxPastEnd", "overlay.twx", makeTWX(1, chunks = 1, extraBody = 0).also { it[8] = 2 }))
        cases.add(Triple("twxBadSum", "overlay.twx", makeTWX(1, badChecksum = true)))

        cases.add(Triple("binBoxesOk", "cab.bin", makeBoxes(120)))
        cases.add(Triple("binBoxes64Ok", "cab.bin", makeBoxes(120, use64BitSecond = true)))
        cases.add(Triple("binBoxesCut8", "cab.bin", makeBoxes(120).copyOf(28)))
        cases.add(Triple("binBoxesBadType", "cab.bin", makeBoxes(120).also { it[28] = 0x01 }))
        cases.add(
            Triple(
                "binBoxes64Cut16",
                "cab.bin",
                makeBoxes(36, use64BitSecond = false).also { it[24] = 0; it[25] = 0; it[26] = 0; it[27] = 1 },
            ),
        )
        cases.add(Triple("binBoxesZeroSize", "cab.bin", makeBoxes(120).also { it.fill(0, 24, 28) }))
        cases.add(Triple("binBoxesPastEnd", "cab.bin", makeBoxes(120).copyOf(110)))
        cases.add(Triple("binNoFtypOk", "other.bin", ByteArray(80) { 0x05 }))
        cases.add(Triple("binNoFtypZero", "other.bin", ByteArray(80)))

        for ((tag, name, data) in cases) {
            rows.add("CHK|$tag|$name|${opt(FileCheck.problem(name, data))}")
        }
        rows.check(246, "39cb1cbed4f545d4bf02b2cfb6d9983f31f6e6482e3c5a245e4af37dc3b34d6f")
    }

    @Test
    fun sweep5StateAndFilesystemLifecycleMatchesSwift644() {
        val rows = Rows("stateAndFilesystemLifecycle")
        val store = Store()
        val baseTmp = Files.createTempDirectory("gold2209-fs-").toFile()
        try {
            fun norm(s: String?): String {
                if (s == null) return "-"
                val canon = baseTmp.canonicalPath
                val raw = baseTmp.absoluteFile.toPath().normalize().toString()
                return s.replace(canon, "<TMP>")
                    .replace(raw, "<TMP>")
                    .replace(baseTmp.name, "<TMPNAME>")
            }

            fun fmtObs(o: RefusalObservation?): String {
                if (o == null) return "-"
                return "${o.refusal.swiftDescription}:${bit(o.manifestMatchedBundled)}:${opt(o.fileName)}:" +
                    "${optLong(o.listedBytes)}:${optLong(o.actualBytes)}:${bit(o.isManifestServerMismatch)}"
            }

            val root = File(baseTmp, "p1/fukuoka").apply { mkdirs() }
            val sagaDir = File(baseTmp, "p1/fukuoka-saga").apply { mkdirs() }
            val kumaDir = File(baseTmp, "p1/fukuoka-kumamoto").apply { mkdirs() }

            val manifestText =
                """{"id":"fukuoka","files":{"basemap.pmtiles":{"bytes":200},"water.json":{"bytes":150},"fukuoka-saga/basemap.pmtiles":{"bytes":300},"fukuoka-kumamoto/basemap.pmtiles":{"bytes":400}}}"""
            val manifestData = manifestText.encodeToByteArray()
            File(root, "pack.json").writeBytes(manifestData)
            File(root, "basemap.pmtiles").writeBytes(makePMTiles(200, fill = 1))
            File(root, "water.json").writeBytes(makeJSON(150))

            val locRoot = Locator { MapPack.place(it, root) }
            val saga = MapPackPart(OverseasMap.FUKUOKA, "fukuoka-saga")
            val kuma = MapPackPart(OverseasMap.FUKUOKA, "fukuoka-kumamoto")

            File(root, "water.json").writeBytes(ByteArray(120) { 0x41 })
            val rMismatch = store.use(OverseasMap.FUKUOKA, listOf(locRoot), manifestData)
            rows.add("STEP1|${rMismatch?.swiftDescription ?: "nil"}|${norm(store.clue(OverseasMap.FUKUOKA))}|${fmtObs(store.refusalObservation(OverseasMap.FUKUOKA))}")

            File(root, "water.json").writeBytes(makeJSON(150))
            store.fileCheck.forget(File(root, "water.json"))
            val c0 = store.changes
            val cc0 = store.changeCount(OverseasMap.FUKUOKA)
            store.noteRead()
            val rOk1 = store.use(OverseasMap.FUKUOKA, listOf(locRoot), manifestData)
            rows.add(
                "STEP2|${rOk1?.swiftDescription ?: "nil"}|${store.changes - c0}|${store.changeCount(OverseasMap.FUKUOKA) - cc0}|" +
                    "${bit(store.hasUnread)}|${(store.pack(OverseasMap.FUKUOKA)?.activeParts ?: emptySet()).sorted().joinToString(",")}",
            )

            val rOk2 = store.use(OverseasMap.FUKUOKA, listOf(locRoot), manifestData)
            rows.add("STEP3|${rOk2?.swiftDescription ?: "nil"}|${store.changes - c0}|${store.changeCount(OverseasMap.FUKUOKA) - cc0}")

            val staleRoot = File(baseTmp, "stale/fukuoka").apply { mkdirs() }
            File(staleRoot, "pack.json").writeBytes("""{"id":"fukuoka","files":{"basemap.pmtiles":{"bytes":200},"water.json":{"bytes":150}}}""".encodeToByteArray())
            val locStale = Locator { MapPack.place(it, staleRoot) }
            val rStale = store.use(OverseasMap.FUKUOKA, listOf(locStale, locRoot), manifestData)
            rows.add("STEP4|${rStale?.swiftDescription ?: "nil"}|${norm(store.root(OverseasMap.FUKUOKA)?.path)}")

            val rDiff = store.use(OverseasMap.FUKUOKA, listOf(locStale), manifestData)
            rows.add("STEP5|${rDiff?.swiftDescription ?: "nil"}|${norm(store.clue(OverseasMap.FUKUOKA))}|${fmtObs(store.refusalObservation(OverseasMap.FUKUOKA))}")

            val dmgRoot = File(baseTmp, "dmg/fukuoka").apply { mkdirs() }
            File(dmgRoot, "pack.json").writeBytes(manifestData)
            File(dmgRoot, "water.json").writeBytes(ByteArray(150))
            val locDmg = Locator { MapPack.place(it, dmgRoot) }
            val rBypass = store.use(OverseasMap.FUKUOKA, listOf(locDmg, locRoot), manifestData)
            rows.add(
                "STEP6|${rBypass?.swiftDescription ?: "nil"}|" +
                    "${store.damagedFiles(OverseasMap.FUKUOKA).joinToString(",") { norm(it.path) }}|" +
                    norm(store.pack(OverseasMap.FUKUOKA)?.url("water.json")?.path),
            )

            val cleanupFail = store.removeDamagedFiles(OverseasMap.FUKUOKA, listOf(dmgRoot)) { }
            rows.add("STEP7A|${bit(cleanupFail.isComplete)}|${cleanupFail.removed.size}|${cleanupFail.failed.size}|${cleanupFail.notOwned.size}|${opt(cleanupFail.note)}|${norm(store.clue(OverseasMap.FUKUOKA))}")
            val cleanupNotOwned = store.removeDamagedFiles(OverseasMap.FUKUOKA, listOf(root))
            rows.add("STEP7B|${bit(cleanupNotOwned.isComplete)}|${cleanupNotOwned.removed.size}|${cleanupNotOwned.failed.size}|${cleanupNotOwned.notOwned.size}|${opt(cleanupNotOwned.note)}")
            val cleanupOk = store.removeDamagedFiles(OverseasMap.FUKUOKA, listOf(dmgRoot))
            rows.add("STEP7C|${bit(cleanupOk.isComplete)}|${cleanupOk.removed.size}|${cleanupOk.failed.size}|${cleanupOk.notOwned.size}|${opt(cleanupOk.note)}|${store.damagedFiles(OverseasMap.FUKUOKA).size}")

            val pMiss = store.usePart(saga, root, manifestData)
            rows.add("STEP8A|${pMiss?.swiftDescription ?: "nil"}|${norm(store.clue(saga))}|${fmtObs(store.refusalObservation(saga))}")
            File(sagaDir, "basemap.pmtiles").writeBytes(ByteArray(100) { 0x33 })
            store.fileCheck.forget(File(sagaDir, "basemap.pmtiles"))
            val pDiff = store.usePart(saga, root, manifestData)
            val pShortNil = store.usePart(saga, root, null)
            rows.add("STEP8B|${pDiff?.swiftDescription ?: "nil"}|${pShortNil?.swiftDescription ?: "nil"}|${fmtObs(store.refusalObservation(saga))}")

            val altSagaDir = File(baseTmp, "p2/fukuoka-saga").apply { mkdirs() }
            File(altSagaDir, "basemap.pmtiles").writeBytes(makePMTiles(220, fill = 3))
            val locAltRoot = Locator { MapPack.place(it, File(baseTmp, "p2/fukuoka")) }
            val pShadow = store.usePart(saga, listOf(locRoot, locAltRoot), null)
            rows.add("STEP8C|${pShadow?.swiftDescription ?: "nil"}")

            val pEarlierOk = store.usePart(saga, listOf(locAltRoot), null)
            rows.add("STEP8D|${pEarlierOk?.swiftDescription ?: "nil"}|${(store.pack(OverseasMap.FUKUOKA)?.activeParts ?: emptySet()).sorted().joinToString(",")}")

            val rDropEarlier = store.use(OverseasMap.FUKUOKA, listOf(locRoot), expected = null)
            rows.add("STEP8E|${rDropEarlier?.swiftDescription ?: "nil"}|${(store.pack(OverseasMap.FUKUOKA)?.activeParts ?: emptySet()).sorted().joinToString(",")}")

            File(sagaDir, "basemap.pmtiles").writeBytes(makePMTiles(300, fill = 4))
            store.fileCheck.forget(File(sagaDir, "basemap.pmtiles"))
            val pExact = store.usePart(saga, root, manifestData)
            rows.add("STEP8F|${pExact?.swiftDescription ?: "nil"}|${(store.pack(OverseasMap.FUKUOKA)?.activeParts ?: emptySet()).sorted().joinToString(",")}")

            File(kumaDir, "basemap.pmtiles").writeBytes(ByteArray(400))
            val pDmg = store.usePart(kuma, root, manifestData)
            rows.add("STEP8G|${pDmg?.swiftDescription ?: "nil"}|${norm(store.clue(kuma))}|${fmtObs(store.refusalObservation(kuma))}")

            store.note(OverseasMap.FUKUOKA, MapPackStatus.Downloading)
            store.noteProgress(OverseasMap.FUKUOKA, 0.416)
            store.noteProgress(OverseasMap.FUKUOKA, 0.2)
            store.noteProgress(OverseasMap.FUKUOKA, Double.NaN)
            store.noteQueued(OverseasMap.FUKUOKA, true)
            store.note(saga, MapPackStatus.Downloading)
            store.noteProgress(saga, 0.77)
            store.noteQueued(saga, true)
            store.note(kuma, MapPackStatus.Earlier)
            store.noteUpdateStillEarlier(kuma, true)
            store.noteRemoval(OverseasMap.FUKUOKA, failed = true)
            store.noteRemoval(kuma, failed = true)
            rows.add(
                "STEP9A|${optInt(store.percent(OverseasMap.FUKUOKA))}|${bit(store.isQueued(OverseasMap.FUKUOKA))}|" +
                    "${optInt(store.percent(saga))}|${opt(store.report(setOf(OverseasMap.FUKUOKA)))}",
            )

            store.note(OverseasMap.FUKUOKA, MapPackStatus.Downloaded)
            store.noteRefreshed(OverseasMap.FUKUOKA, true)
            store.noteFuseBlocked(OverseasMap.FUKUOKA, true)
            store.noteCopyBudgetExceeded(OverseasMap.FUKUOKA, true)
            rows.add(
                "STEP9B|${optInt(store.percent(OverseasMap.FUKUOKA))}|${bit(store.isQueued(OverseasMap.FUKUOKA))}|" +
                    "${bit(store.wasRefreshed(OverseasMap.FUKUOKA))}|${bit(store.isFuseBlocked(OverseasMap.FUKUOKA))}|" +
                    bit(store.isCopyBudgetExceeded(OverseasMap.FUKUOKA)),
            )

            val cBeforeUnr = store.changes
            store.noteUnreadable(OverseasMap.FUKUOKA)
            val cAfterUnr1 = store.changes
            store.noteUnreadable(OverseasMap.FUKUOKA)
            val cAfterUnr2 = store.changes
            rows.add(
                "STEP9C|${store.status(OverseasMap.FUKUOKA).reportText}|${cAfterUnr1 - cBeforeUnr}|${cAfterUnr2 - cBeforeUnr}|" +
                    bit(store.wasRefreshed(OverseasMap.FUKUOKA)),
            )

            store.note(OverseasMap.HONG_KONG, MapPackStatus.Failed("stalled: no progress for 60 s at 1%"))
            val nrStall = store.needsReinstall(setOf(OverseasMap.HONG_KONG))
            store.note(OverseasMap.ROVANIEMI, MapPackStatus.Failed("NSCocoaErrorDomain (513)"))
            val nrCache = store.needsReinstall(setOf(OverseasMap.HONG_KONG, OverseasMap.ROVANIEMI))
            rows.add(
                "STEP9D|${swiftTrouble(store.trouble(OverseasMap.HONG_KONG))}|${swiftTrouble(store.trouble(OverseasMap.ROVANIEMI))}|" +
                    "${bit(nrStall)}|${bit(nrCache)}",
            )

            val askedCities = ArrayList<String>()
            val askedParts = ArrayList<String>()
            store.setAsker { askedCities.add(it.packFolder) }
            store.setPartAsker { askedParts.add(it.folder) }
            store.note(OverseasMap.FUKUOKA, MapPackStatus.Removed)
            store.note(saga, MapPackStatus.NotAsked)
            val a1 = store.ask(OverseasMap.FUKUOKA)
            val a2 = store.ask(saga)
            store.note(OverseasMap.FUKUOKA, MapPackStatus.Downloading)
            val a3 = store.ask(saga)
            rows.add("STEP9E|${bit(a1)}|${bit(a2)}|${bit(a3)}|${askedCities.joinToString(",")}|${askedParts.joinToString(",")}")

            val sharedDir = File(baseTmp, "shared")
            val olderMP = File(sharedDir, "v1/Payload/MapPacks/hongkong").apply { mkdirs() }
            val newerMP = File(sharedDir, "v2/x/MapPacks/hongkong").apply { mkdirs() }
            val olderPack = File(olderMP, "pack.json").apply { writeBytes("""{"id":"hongkong","files":{}}""".encodeToByteArray()) }
            val newerPack = File(newerMP, "pack.json").apply { writeBytes("""{"id":"hongkong","files":{}}""".encodeToByteArray()) }
            File(sharedDir, "unrelated.txt").writeBytes("ignore".encodeToByteArray())
            Files.setLastModifiedTime(olderPack.toPath(), FileTime.fromMillis(1_700_000_000_000L))
            Files.setLastModifiedTime(newerPack.toPath(), FileTime.fromMillis(1_700_003_600_000L))
            val scanned = MapPackDownloadsEngine.mapPackFiles(sharedDir)
            val scannedSorted = scanned.entries.sortedBy { it.key }.joinToString(",") { (k, v) ->
                "$k=${norm(v.absoluteFile.toPath().normalize().toString())}"
            }
            rows.add("STEP10A|$scannedSorted|${MapPackDownloadsEngine.describeMapPackFiles(scanned)}")

            val rA = File("/tmp/a/hongkong")
            val rB = File("/tmp/b/hongkong")
            val fX = File("/tmp/x/basemap.pmtiles")
            val pk1 = MapPack(root = rA, locatedFiles = mapOf("basemap.pmtiles" to fX), activeParts = emptySet())
            val pk2 = MapPack(root = rB, locatedFiles = mapOf("basemap.pmtiles" to fX), activeParts = emptySet())
            val pk3 = MapPack(root = rA, locatedFiles = emptyMap(), activeParts = emptySet())
            val pk4 = MapPack(root = rA, locatedFiles = mapOf("basemap.pmtiles" to fX), activeParts = setOf("x"))
            val pk5 = MapPack(root = rA, locatedFiles = mapOf("basemap.pmtiles" to fX), activeParts = null)
            val j1 = "{}".encodeToByteArray()
            val j2 = "{ }".encodeToByteArray()
            val sameBits = listOf(
                MapPackDownloadsEngine.readsTheSame(pk1, j1, pk1, j1),
                MapPackDownloadsEngine.readsTheSame(null, j1, pk1, j1),
                MapPackDownloadsEngine.readsTheSame(pk1, null, pk1, j1),
                MapPackDownloadsEngine.readsTheSame(pk1, j1, pk1, null),
                MapPackDownloadsEngine.readsTheSame(pk1, j1, pk1, j2),
                MapPackDownloadsEngine.readsTheSame(pk1, j1, pk2, j1),
                MapPackDownloadsEngine.readsTheSame(pk1, j1, pk3, j1),
                MapPackDownloadsEngine.readsTheSame(pk1, j1, pk4, j1),
                MapPackDownloadsEngine.readsTheSame(pk1, j1, pk5, j1),
            ).joinToString("") { bit(it) }
            rows.add("STEP10B|$sameBits")

            rows.check(23, "3c4cbebf1e0518a612613e3f62fdb65d1029dfe68f329d3c513715f0055289a5")
        } finally {
            baseTmp.deleteRecursively()
        }
    }

    @Test
    fun sweep6SeededStateMachineMatchesSwift644() {
        val rows = Rows("seededStateMachine")
        val store = Store()
        val rng = Rng(2209uL)
        val cities = OverseasMap.entries
        val allParts = cities.flatMap { it.parts }
        val statusPool = listOf(
            MapPackStatus.Bundled,
            MapPackStatus.Downloading,
            MapPackStatus.Downloaded,
            MapPackStatus.Earlier,
            MapPackStatus.Removed,
            MapPackStatus.NotAsked,
            MapPackStatus.Refused(Refusal.NoManifest),
            MapPackStatus.Refused(Refusal.DiffersFromBundled),
            MapPackStatus.Refused(Refusal.Incomplete("water.json")),
            MapPackStatus.Refused(Refusal.Damaged("heights.dat")),
            MapPackStatus.Refused(Refusal.OtherCity("other")),
            MapPackStatus.Failed("offline"),
            MapPackStatus.Failed("stalled: no progress for 60 s at 1%"),
            MapPackStatus.Failed("NSCocoaErrorDomain (513)"),
            MapPackStatus.Failed("Domain=Commerce Code=-88404"),
        )
        val fractions = listOf(-0.5, 0.0, 0.009, 0.123, 0.5, 0.994, 1.0, 1.5, Double.NaN, Double.POSITIVE_INFINITY)
        val ways = listOf(null, "copied 4 files", "stalled: no progress for 60 s at 1%", "archive stream read error")
        val clues = listOf("clueA", "0x90008000", "Staged Subpaths.plist", "stalled: no progress for 60 s at 2%")
        var askedC = 0
        var askedP = 0
        store.setAsker { askedC += 1 }
        store.setPartAsker { askedP += 1 }
        val baseChanges = store.changes
        val baseCityChanges = cities.associateWith { store.changeCount(it) }
        store.noteRead()

        for (step in 0 until 500) {
            val city = cities[rng.below(cities.size)]
            val part = allParts[rng.below(allParts.size)]
            val op = rng.below(20)
            when (op) {
                0 -> store.note(city, statusPool[rng.below(statusPool.size)])
                1 -> store.note(part, statusPool[rng.below(statusPool.size)])
                2 -> store.noteProgress(city, fractions[rng.below(fractions.size)])
                3 -> store.noteProgress(part, fractions[rng.below(fractions.size)])
                4 -> store.restartProgress(city)
                5 -> store.restartProgress(part)
                6 -> store.noteQueued(city, rng.below(2) == 0)
                7 -> store.noteQueued(part, rng.below(2) == 0)
                8 -> store.noteUpdateStillEarlier(city, rng.below(2) == 0)
                9 -> store.noteUpdateStillEarlier(part, rng.below(2) == 0)
                10 -> store.noteRefreshed(city, rng.below(2) == 0)
                11 -> store.noteRefreshed(part, rng.below(2) == 0)
                12 -> {
                    store.noteFuseBlocked(city, rng.below(2) == 0)
                    store.noteCopyBudgetExceeded(city, rng.below(2) == 0)
                }
                13 -> {
                    store.noteFuseBlocked(part, rng.below(2) == 0)
                    store.noteCopyBudgetExceeded(part, rng.below(2) == 0)
                }
                14 -> {
                    store.noteRemoval(city, failed = rng.below(2) == 0)
                    store.noteRemoval(part, failed = rng.below(2) == 0)
                }
                15 -> {
                    store.noteWay(city, ways[rng.below(ways.size)])
                    store.noteWay(part, ways[rng.below(ways.size)])
                }
                16 -> {
                    store.addToClue(city, clues[rng.below(clues.size)])
                    store.addToClue(part, clues[rng.below(clues.size)])
                }
                17 -> store.noteUnreadable(city)
                18 -> {
                    store.ask(city)
                    store.ask(part)
                }
                else -> when {
                    rng.below(3) == 0 -> store.forget(city)
                    rng.below(2) == 0 -> store.forgetBase(city)
                    else -> store.forget(part)
                }
            }
            val cSum = cities.joinToString(";") { c ->
                val flags = listOf(
                    bit(store.isQueued(c)), bit(store.updateStillEarlier(c)),
                    bit(store.wasRefreshed(c)), bit(store.isFuseBlocked(c)),
                    bit(store.isCopyBudgetExceeded(c)), bit(store.removalFailed(c)),
                ).joinToString("")
                val tr = store.trouble(c)?.let { if (it == Trouble.STALLED) "S" else "C" } ?: "-"
                "${c.rawValue}:${optInt(store.percent(c))}:$flags:$tr:${store.changeCount(c) - baseCityChanges.getValue(c)}"
            }
            val pSum = listOf(
                optInt(store.percent(part)),
                bit(store.isQueued(part)),
                bit(store.updateStillEarlier(part)),
                bit(store.wasRefreshed(part)),
                bit(store.isFuseBlocked(part)),
                bit(store.isCopyBudgetExceeded(part)),
                bit(store.removalFailed(part)),
                store.trouble(part)?.let { if (it == Trouble.STALLED) "S" else "C" } ?: "-",
            ).joinToString(":")
            rows.add(
                listOf(
                    step.toString(), op.toString(), (store.changes - baseChanges).toString(),
                    bit(store.hasUnread), "$askedC,$askedP",
                    bit(store.needsReinstall()),
                    cSum, pSum, opt(store.report()),
                ).joinToString("|"),
            )
        }
        rows.check(500, "ed5f3243656aa6ff0bbf2527432cf1010e7100b2fde4f3a99fbdf90368f69824")
    }

    /** Decision 2266: iOS `MapPackChoicesTests` of a pack that waits for tomorrow's copy budget. */
    @Test
    fun aPackShortOfTheCopyBudgetIsPausedAndNoPauseStandsBesideADownload() {
        val paused = MapPackStatus.CopyPaused
        assertEquals(
            listOf("Paused until tomorrow", "暫停，明天繼續", "明日まで一時停止"),
            LANGUAGES.map { paused.text(it, carried = false) },
        )
        assertEquals("使用內建資料", paused.text(AdvisorLanguage.TRADITIONAL_CHINESE))
        val tables = listOf("P_S", "T_Z").joinToString("") {
            StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_$it.swift").readText()
        }
        assertTrue("Paused until tomorrow\t明日まで一時停止\n" in tables)
        val texts = LANGUAGES.map { OverseasMap.KANSAI.notDownloadedText(paused, it) }
        assertTrue(texts[0].startsWith("Today's map copy limit is reached"))
        assertTrue(texts[1].startsWith("今日地圖複製額度已達上限"))
        val name = { language: AdvisorLanguage -> OverseasMap.KANSAI.pickerName(language) }
        val english = texts[0].replace(name(AdvisorLanguage.ENGLISH), "{0}")
        val japanese = texts[2].replace(name(AdvisorLanguage.JAPANESE), "{0}")
        assertTrue("$english\t$japanese\n" in tables)

        val hyogo = MapPackPart(OverseasMap.KANSAI, "kansai-hyogo")
        val kyoto = MapPackPart(OverseasMap.KANSAI, "kansai-kyoto")
        assertEquals(Choices.Offer.RETRY, Choices.offer(OverseasMap.KANSAI, paused, carried = false, playing = false))
        assertEquals(Choices.Offer.RETRY, Choices.offer(hyogo, paused, carried = false, playing = false))
        assertEquals(Choices.Offer.NONE, Choices.offer(OverseasMap.KANSAI, paused, carried = true, playing = false))
        assertTrue(paused.canBeAsked)
        assertFalse(paused.isWaiting)
        assertTrue(Choices.looksAgain(paused, null, 1_000.0))
        assertFalse(Choices.looksAgain(paused, 401.0, 1_000.0))

        val zh = AdvisorLanguage.TRADITIONAL_CHINESE
        val limit = MapPackCopyBudget.dailyCopyLimitNote(zh)
        val retries = MapPackCopyBudget.exhaustedNote(zh)
        for (budget in listOf(false, true)) for (spent in listOf(false, true)) {
            assertNull(Choices.pauseNote(MapPackStatus.Downloading, budget, spent, zh))
            assertEquals(limit, Choices.pauseNote(paused, budget, spent, zh))
            val rest = if (budget) limit else if (spent) retries else null
            assertEquals(rest, Choices.pauseNote(MapPackStatus.Earlier, budget, spent, zh))
            assertEquals(rest, Choices.pauseNote(MapPackStatus.Refused(Refusal.NoManifest), budget, spent, zh))
        }

        // A download that begins again clears what stopped the last one.
        val store = Store()
        for (part in listOf(kyoto, hyogo)) {
            store.note(part, paused)
            store.noteCopyBudgetExceeded(part, true)
            store.noteRetryLimitReached(part, true)
        }
        store.note(OverseasMap.KANSAI, paused)
        store.noteCopyBudgetExceeded(OverseasMap.KANSAI, true)
        store.noteRetryLimitReached(OverseasMap.KANSAI, true)
        assertEquals(limit, Choices.pauseNote(kyoto, store.status(kyoto), zh, store))
        assertEquals(limit, Choices.pauseNote(OverseasMap.KANSAI, store.status(OverseasMap.KANSAI), zh, store))
        store.note(kyoto, MapPackStatus.Downloading)
        store.note(OverseasMap.KANSAI, MapPackStatus.Downloading)
        assertFalse(store.isCopyBudgetExceeded(kyoto) || store.isRetryLimitReached(kyoto))
        assertFalse(store.isCopyBudgetExceeded(OverseasMap.KANSAI) || store.isRetryLimitReached(OverseasMap.KANSAI))
        assertTrue(store.isCopyBudgetExceeded(hyogo) && store.isRetryLimitReached(hyogo))
        assertNull(Choices.pauseNote(kyoto, store.status(kyoto), zh, store))
        store.forget(hyogo)
        assertFalse(store.isCopyBudgetExceeded(hyogo) || store.isRetryLimitReached(hyogo))

        // What was seen goes in the report, and is no trouble to reinstall for.
        store.note(OverseasMap.HONG_KONG, paused)
        store.addToClue(OverseasMap.HONG_KONG, "NSCocoaErrorDomain (513); daily copy budget reached")
        assertEquals(
            "mappack-hongkong not copied yet: today's copy budget is used up (NSCocoaErrorDomain (513); daily copy budget reached)",
            store.report(setOf(OverseasMap.HONG_KONG)),
        )
        assertNull(store.trouble(OverseasMap.HONG_KONG))
        assertFalse(store.needsReinstall(setOf(OverseasMap.HONG_KONG)))
    }

    // endregion

    // region Shipped Packs, Concurrency & Listener Tests

    @Test
    fun shippedMapPacksPassUseUsePartAndCurrentOpen() {
        val store = Store()
        val packsDir = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/MapPacks")
        for (city in OverseasMap.entries) {
            if (city !in MapPackDownloadsEngine.OPEN_CITIES) continue
            val root = File(packsDir, city.packFolder)
            val manifest = File(root, "pack.json").readBytes()
            val loc = Locator { MapPack.place(it, root) }
            assertNull("${city.packFolder} use failed: ${store.clue(city)}", store.use(city, listOf(loc), manifest))
            assertTrue(store.damagedFiles(city).isEmpty())
            val taken = checkNotNull(MapPack.current(city, store))
            assertNotNull(taken.baseMapFile)
            if (city.supportsPartDownloads) {
                assertEquals(city.partFolders.toSet(), taken.activeParts)
                assertEquals(1 + city.partFolders.size, taken.baseMapFiles.size)
            }
            for (part in city.parts) {
                assertNull("${part.folder} usePart failed: ${store.clue(part)}", store.usePart(part, listOf(loc), manifest))
                assertTrue(store.damagedFiles(part).isEmpty())
            }
        }
        assertEquals(MapPackDownloadsEngine.OPEN_CITIES.size, MapPack.currentOpen(store = store).size)
    }

    @Test
    fun waitForAnswersBlocksUntilNotifiedOrAbsentAndListenersFireOutsideLock() {
        val store = Store()
        val statusEvents = AtomicInteger(0)
        val progressEvents = AtomicInteger(0)
        val unsubStatus = store.addStatusChangedListener {
            // Confirm lock is NOT held while listener runs (calling status() inside listener must not deadlock).
            store.status(OverseasMap.HONG_KONG)
            statusEvents.incrementAndGet()
        }
        val unsubProgress = store.addProgressChangedListener {
            store.percent(OverseasMap.HONG_KONG)
            progressEvents.incrementAndGet()
        }
        try {
            assertTrue(store.waitForAnswers(emptySet(), 0.0))
            assertFalse(store.waitForAnswers(setOf(OverseasMap.HONG_KONG), 0.02))
            store.note(OverseasMap.HONG_KONG, MapPackStatus.Downloading)
            assertEquals(1, statusEvents.get())
            store.noteProgress(OverseasMap.HONG_KONG, 0.25)
            store.noteProgress(OverseasMap.HONG_KONG, 0.20)
            assertEquals(1, progressEvents.get())
            store.restartProgress(OverseasMap.HONG_KONG)
            assertEquals(2, progressEvents.get())

            val started = CountDownLatch(1)
            val thread = Thread {
                started.countDown()
                Thread.sleep(40)
                store.note(OverseasMap.HONG_KONG, MapPackStatus.Failed("offline"))
            }
            thread.start()
            assertTrue(started.await(2, TimeUnit.SECONDS))
            assertTrue(store.waitForAnswers(setOf(OverseasMap.HONG_KONG), 5.0))
            thread.join(2_000)
            assertEquals(2, statusEvents.get())

            // noteAbsent immediately unblocks waitForAnswers even while downloading.
            store.note(OverseasMap.FUKUOKA, MapPackStatus.Downloading)
            assertFalse(store.waitForAnswers(setOf(OverseasMap.FUKUOKA), 0.0))
            store.noteAbsent(OverseasMap.FUKUOKA)
            assertTrue(store.waitForAnswers(setOf(OverseasMap.FUKUOKA), 0.0))
        } finally {
            unsubStatus()
            unsubProgress()
        }
    }

    @Test
    fun defaultStoreForwardersWorkAndCleanUp() {
        try {
            MapPackDownloadsEngine.note(OverseasMap.HONG_KONG, MapPackStatus.Downloading)
            MapPackDownloadsEngine.noteProgress(OverseasMap.HONG_KONG, 0.5)
            assertEquals(50, MapPackDownloadsEngine.percent(OverseasMap.HONG_KONG))
            MapPackDownloadsEngine.noteQueued(OverseasMap.HONG_KONG, true)
            assertTrue(MapPackDownloadsEngine.isQueued(OverseasMap.HONG_KONG))
            assertEquals(
                "The map of Hong Kong is waiting for another map to finish downloading. You can play here once it has downloaded.",
                OverseasMap.HONG_KONG.notDownloadedText(AdvisorLanguage.ENGLISH),
            )
        } finally {
            MapPackDownloadsEngine.forget(OverseasMap.HONG_KONG)
            MapPackDownloadsEngine.noteRemoval(OverseasMap.HONG_KONG, failed = false)
        }
    }

    // endregion

    // region Decision 2580: want of room (iOS `testWantOfRoomIsToldWithHowMuchToFree`)

    @Test
    fun wantOfRoomIsToldWithHowMuchToFree() {
        val words = "insufficient storage: need 15466142 more bytes"
        val clue = "NSCocoaErrorDomain (513): url(for:) said x; copy said MapPacks/rovaniemi/pack.json: $words; 3 files"
        for (text in listOf(words, clue)) {
            assertEquals(Trouble.INSUFFICIENT_STORAGE, Trouble.fromFailure(text))
            assertEquals(16L, Trouble.megabytesToFree(text))
            assertFalse(Trouble.needsReinstall(listOf(text)))
        }
        assertEquals(1L, Trouble.megabytesToFree("insufficient storage: need 1 more bytes"))
        assertEquals(2L, Trouble.megabytesToFree("insufficient storage: need 2000000 more bytes"))
        for (full in listOf("NSCocoaErrorDomain (640): no space", "Error Domain=NSPOSIXErrorDomain Code=28 \"No space\"", "insufficient storage")) {
            assertEquals(full, Trouble.INSUFFICIENT_STORAGE, Trouble.fromFailure(full))
            assertEquals(full, null, Trouble.megabytesToFree(full))
        }
        assertEquals(null, Trouble.megabytesToFree("stalled: no progress for 60 s at 1%"))

        val failed = MapPackStatus.Failed(words)
        assertEquals(listOf("Not enough storage", "儲存空間不足", "空き容量不足"), LANGUAGES.map { failed.text(it, carried = false) })
        assertEquals(Choices.Offer.RETRY, Choices.offer(OverseasMap.ROVANIEMI, failed, carried = false, playing = false))
        for (canTap in listOf(false, true)) {
            for (language in LANGUAGES) {
                val name = OverseasMap.ROVANIEMI.pickerName(language)
                val free = OverseasMap.ROVANIEMI.notDownloadedText(failed, language, canTap = canTap)
                assertTrue(free, name in free && "16 MB" in free)
                val some = OverseasMap.ROVANIEMI.notDownloadedText(MapPackStatus.Failed("insufficient storage"), language, canTap = canTap)
                assertTrue(some, name in some && "MB" !in some)
            }
        }
    }

    // endregion
    // region Swift Source SHA-256 Lock & Engine Hygiene

    @Test
    fun swiftMapPackDownloadsSourceMatchesBothBareAndFullSha256Locks() {
        val file = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/MapPackDownloads.swift")
        val rawText = file.readText()
        assertEquals(
            "MapPackDownloads.swift full SHA-256 changed: update MapPackDownloadsEngine first, then this lock",
            "e8aaeac91938ca5883dde613d89ec10c0523327c698c633429a88357cf617ec7",
            sha256Hex(rawText),
        )
        val bare = rawText.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        assertEquals(
            "MapPackDownloads.swift bare SHA-256 changed: update MapPackDownloadsEngine first, then this lock",
            "3bd0b1ba6a2a0e6e407bf5d37bbfe18fffdfd633d1006a2804fd9d2e6bc945ce",
            sha256Hex(bare),
        )
    }

    @Test
    fun engineExposesSingleTopLevelObjectAndAvoidsLocaleJdk21OrPrivateStrings() {
        val forbiddenApis = Regex("""BreakIterator|java\.time|Locale|\.format\(|Math\.clamp""")
        val declaration = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:(?:data|sealed|enum|value|abstract)\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        val rawSource = StringsAndWiringTestSources
            .repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/MapPackDownloadsEngine.kt")
            .readText()
        val stripped = rawSource.replace(Regex("/\\*[\\s\\S]*?\\*/"), "").replace(Regex("//.*"), "")
        assertNull("Forbidden API found: ${forbiddenApis.find(stripped)?.value}", forbiddenApis.find(stripped))
        assertEquals(listOf("MapPackDownloadsEngine"), declaration.findAll(stripped).map { it.groupValues[1] }.toList())
    }
}
