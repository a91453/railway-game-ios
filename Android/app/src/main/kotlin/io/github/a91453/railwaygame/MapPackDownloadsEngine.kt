package io.github.a91453.railwaygame

import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.nio.file.FileVisitResult
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import java.nio.file.SimpleFileVisitor
import java.nio.file.attribute.BasicFileAttributes
import java.nio.file.attribute.FileTime
import java.text.Normalizer
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
import kotlin.math.max
import kotlin.math.min

/*
 * Decision 2209 (Android 1:1 port of `Sources/GamePresentation/MapPackDownloads.swift`,
 * decisions 776, 819, 858, 991, 1118, 1229, 1288, 1331, 1341, 1413, 1426, 1428,
 * 1451, 1463, 1785, 1812, 1831, 1855):
 *
 * Pure-Kotlin rule engine for downloaded map packs: multi-part city packs,
 * locator verification and refusal observations, damaged-file content inspection
 * (`MapPackFileCheck`) and clean-retry cleanup (`MapPackCleanup`), status/progress/
 * queue/hot-reload generation tracking (`MapPackDownloads`), and Settings
 * choices/offers/trilingual copy (`MapPackChoices`).
 *
 * All new types are nested inside [MapPackDownloadsEngine] to keep zero top-level
 * symbol collisions with existing engines or parallel branches. No Android/Compose
 * or `java.time`/`Locale` dependencies. Change iOS Swift first: unit tests lock
 * the Swift source SHA-256 and Swift 6.4.4 golden sweeps.
 */
internal object MapPackDownloadsEngine {
    // region Constants & Notifications

    /** Notification name posted when a city's or part's download status changes. */
    const val STATUS_CHANGED: String = "MapPackDownloads.statusChanged"

    /** Notification name posted when a city's or part's download progress moves. */
    const val PROGRESS_CHANGED: String = "MapPackDownloads.progressChanged"

    /** Default entry limit for [mapPackFiles]. */
    const val DEFAULT_SCAN_LIMIT: Int = 50_000

    // endregion

    // region OverseasMap & MapPackPart

    /**
     * Decision 697 / 789 / 854 / 1262 / 1855: cities outside Taiwan whose real
     * railways and ground ship as map packs (`OverseasMap`).
     */
    enum class OverseasMap(val rawValue: String) {
        HONG_KONG("hongKong"),
        ROVANIEMI("rovaniemi"),
        FUKUOKA("fukuoka"),
        KANSAI("kansai"),
        TOKYO("tokyo"),
        ;

        /** Its map pack folder name (`MapPacks/<packFolder>`). */
        val packFolder: String
            get() = when (this) {
                HONG_KONG -> "hongkong"
                ROVANIEMI -> "rovaniemi"
                FUKUOKA -> "fukuoka"
                KANSAI -> "kansai"
                TOKYO -> "tokyo"
            }

        /** Decision 1118 / 1262: whether the pack downloads only once asked for. */
        val downloadsOnDemand: Boolean
            get() = when (this) {
                HONG_KONG, ROVANIEMI -> false
                FUKUOKA, KANSAI, TOKYO -> true
            }

        /** Decision 991 / 997 / 1070 / 1115 / 1128 / 1262 / 1855: optional part folders beside the city's. */
        val partFolders: List<String>
            get() = when (this) {
                HONG_KONG, ROVANIEMI -> emptyList()
                FUKUOKA -> FUKUOKA_PART_FOLDERS
                KANSAI -> KANSAI_PART_FOLDERS
                TOKYO -> TOKYO_PART_FOLDERS
            }

        /** Decision 1229: whether this city's map has optional prefecture/region part packs. */
        val supportsPartDownloads: Boolean
            get() = partFolders.isNotEmpty()

        /** Decision 1229: optional prefecture/region parts in [partFolders] order. */
        val parts: List<MapPackPart>
            get() = partFolders.map { MapPackPart(this, it) }

        /** Decision 776: the asset pack ID (`mappack-<packFolder>`). */
        val assetPackID: String
            get() = "mappack-$packFolder"

        /** Decision 991: every asset pack ID the city's map uses, its own first. */
        val assetPackIDs: List<String>
            get() = listOf(assetPackID) + partFolders.map { "mappack-$it" }

        /** Decision 819: the city's folder path inside downloaded assets. */
        val assetPackFolderPath: String
            get() = "MapPacks/$packFolder"

        /** Decision 776: the city's `pack.json` path inside downloaded assets. */
        val assetPackManifestPath: String
            get() = "$assetPackFolderPath/pack.json"

        /** Decision 991: where file [name] (as listed in `pack.json`) lies in downloaded assets. */
        fun assetPackPath(ofName: String): String =
            if ('/' in ofName) "MapPacks/$ofName" else "$assetPackFolderPath/$ofName"

        /** The city's name (`OverseasMap.name(in:)`). */
        fun name(language: AdvisorLanguage): String = when (this) {
            HONG_KONG -> language.pick("Hong Kong", "香港", "香港")
            ROVANIEMI -> language.pick("Rovaniemi", "羅瓦涅米", "ロヴァニエミ")
            FUKUOKA -> language.pick("Fukuoka", "福岡", "福岡")
            KANSAI -> language.pick("Kansai", "京阪神", "関西")
            TOKYO -> language.pick("Tokyo", "東京圈", "東京")
        }

        /** Decision 999 / 1278: the map picker's name for this map (`OverseasMap.pickerName(in:)`). */
        fun pickerName(language: AdvisorLanguage): String = when (this) {
            FUKUOKA -> language.pick("Japan · Kyushu", "日本・九州", "日本・九州")
            KANSAI -> language.pick("Japan · Kansai", "日本・京阪神", "日本・京阪神")
            TOKYO -> language.pick("Japan · Tokyo", "日本・東京圈", "日本・東京圏")
            HONG_KONG, ROVANIEMI -> name(language)
        }

        /** Decision 1229: structured region + prefecture title for [folder]; falls back to [folder] if unknown. */
        fun partTitle(folder: String, language: AdvisorLanguage): String {
            val place = PACK_PLACES[folder] ?: return folder
            return when (language) {
                AdvisorLanguage.ENGLISH -> "${place.regionEnglish} · ${place.prefectureEnglish}"
                AdvisorLanguage.TRADITIONAL_CHINESE -> "${place.regionChinese}・${place.prefectureChinese}"
                AdvisorLanguage.JAPANESE -> "${place.regionJapanese}・${place.prefectureJapanese}"
            }
        }

        /** Decision 776 / JAPAN-MAP-NAME: the Settings row title ("Hong Kong Map", "香港地圖", "香港の地図"). */
        fun mapPackTitle(language: AdvisorLanguage): String {
            val name = pickerName(language)
            return language.pick("$name Map", "${name}地圖", "${name}の地図")
        }

        /** Decision 858: whether the app carries this city's map pack whole. */
        fun isCarried(bundled: BundledPacks = NO_BUNDLED_PACKS): Boolean =
            bundled.bundled(this) != null

        /** Decision 1118 / 1229: initial download size in MB (base pack for multi-part maps). */
        fun downloadMegabytes(manifests: CarriedManifests = NO_CARRIED_MANIFESTS): Int? =
            if (supportsPartDownloads) {
                baseDownloadMegabytes(manifests)
            } else {
                manifests.carriedManifest(this)?.let { megabytes(it) }
            }

        /** Decision 1229: base pack size in MB from the app's carried `pack.json`. */
        fun baseDownloadMegabytes(manifests: CarriedManifests = NO_CARRIED_MANIFESTS): Int? =
            manifests.carriedManifest(this)?.let { baseMegabytes(it) }

        /** Decision 1229: optional part [folder] size in MB from the app's carried `pack.json`. */
        fun partDownloadMegabytes(folder: String, manifests: CarriedManifests = NO_CARRIED_MANIFESTS): Int? =
            manifests.carriedManifest(this)?.let { partMegabytes(folder, it) }

        /** Decision 858 / 1118 / 1288 / 1331 / 1426: status text while the map pack is not ready. */
        fun notDownloadedText(
            status: MapPackStatus,
            language: AdvisorLanguage,
            percent: Int? = null,
            megabytes: Int? = null,
            queued: Boolean = false,
            canTap: Boolean = false,
        ): String {
            val name = pickerName(language)
            return when (status) {
                MapPackStatus.Downloading -> when {
                    queued -> language.pick(
                        "The map of $name is waiting for another map to finish downloading. You can play here once it has downloaded.",
                        "${name}的地圖排在其他地圖後面下載，下載完就可以玩。",
                        "${name}の地図はほかの地図のダウンロードが終わるのを待っています。ダウンロードが終わるとここで遊べます。",
                    )
                    percent != null -> language.pick(
                        "The map of $name is downloading ($percent%). You can play here once it has.",
                        "${name}的地圖下載中（$percent%），下載完就可以玩。",
                        "${name}の地図をダウンロード中です（$percent%）。完了するとここで遊べます。",
                    )
                    else -> language.pick(
                        "The map of $name is downloading. You can play here once it has.",
                        "${name}的地圖下載中，下載完就可以玩。",
                        "${name}の地図をダウンロード中です。完了するとここで遊べます。",
                    )
                }
                MapPackStatus.Downloaded, MapPackStatus.Earlier -> language.pick(
                    "The map of $name is downloading. You can play here once it has.",
                    "${name}的地圖下載中，下載完就可以玩。",
                    "${name}の地図をダウンロード中です。完了するとここで遊べます。",
                )
                MapPackStatus.NotAsked -> if (megabytes != null) {
                    language.pick(
                        "The map of $name is not on this device yet (about $megabytes MB). Tap here to download it.",
                        "${name}的地圖還沒下載（約 $megabytes MB）。點這裡開始下載。",
                        "${name}の地図はまだこの端末にありません（約$megabytes MB）。ここをタップするとダウンロードします。",
                    )
                } else {
                    language.pick(
                        "The map of $name is not on this device yet. Tap here to download it.",
                        "${name}的地圖還沒下載。點這裡開始下載。",
                        "${name}の地図はまだこの端末にありません。ここをタップするとダウンロードします。",
                    )
                }
                is MapPackStatus.Failed -> when {
                    // Decision 2580: connecting does not help where there is no room.
                    Trouble.fromFailure(status.error) == Trouble.INSUFFICIENT_STORAGE ->
                        when (val free = Trouble.megabytesToFree(status.error)) {
                            null -> language.pick(
                                "There is not enough storage on this device for the map of $name. Free up some space, then try again.",
                                "這台裝置的儲存空間不足，放不下${name}的地圖。請先清出一些空間，再試一次。",
                                "この端末の空き容量が足りず、${name}の地図を保存できません。空きを増やしてから、もう一度お試しください。",
                            )
                            else -> language.pick(
                                "There is not enough storage on this device for the map of $name. Free up about $free MB, then try again.",
                                "這台裝置的儲存空間不足，放不下${name}的地圖。請先清出約 $free MB，再試一次。",
                                "この端末の空き容量が足りず、${name}の地図を保存できません。約$free MB空けてから、もう一度お試しください。",
                            )
                        }
                    canTap -> language.pick(
                        "The map of $name failed to download. Tap here to try again.",
                        "${name}的地圖下載失敗。點這裡再試一次。",
                        "${name}の地図をダウンロードできませんでした。ここをタップして再試行してください。",
                    )
                    Trouble.fromFailure(status.error) != null -> language.pick(
                        "The map of $name stopped downloading. Tap Try Again for it in Settings.",
                        "${name}的地圖下載停住了，請到設定按「再試一次」。",
                        "${name}の地図のダウンロードが止まりました。設定で「再試行」をタップしてください。",
                    )
                    else -> language.pick(
                        "The map of $name has not downloaded yet. It downloads by itself once this device is online.",
                        "${name}的地圖還沒下載。連上網路後會自動下載。",
                        "${name}の地図はまだダウンロードされていません。端末がオンラインになると自動でダウンロードします。",
                    )
                }
                is MapPackStatus.Refused -> if (canTap) {
                    language.pick(
                        "The downloaded map of $name could not be used. Tap here to try again. Your saves are safe.",
                        "${name}的地圖下載後無法使用。點這裡再試一次。存檔都會留著。",
                        "ダウンロードした${name}の地図を使用できません。ここをタップして再試行してください。セーブデータは残ります。",
                    )
                } else {
                    language.pick(
                        "The downloaded map of $name could not be used. Tap Download Again for it in Settings. Your saves on it are kept.",
                        "${name}的地圖下載後無法使用，請到設定按「重新下載」。這張地圖上的存檔都會留著。",
                        "ダウンロードした${name}の地図を使えませんでした。設定で「再ダウンロード」をタップしてください。この地図のセーブはそのまま残ります。",
                    )
                }
                // Decision 2266: it came, and waits for tomorrow's copy budget.
                MapPackStatus.CopyPaused -> language.pick(
                    "Today's map copy limit is reached, so the map of $name can't be used yet. Try again tomorrow. Your saves on it are kept.",
                    "今日地圖複製額度已達上限，${name}的地圖還不能用，請明天再試。這張地圖上的存檔都會留著。",
                    "本日の地図データのコピー上限に達したため、${name}の地図はまだ使えません。明日もう一度お試しください。この地図のセーブはそのまま残ります。",
                )
                MapPackStatus.Bundled -> language.pick(
                    "The map of $name has not downloaded yet. It downloads by itself once this device is online.",
                    "${name}的地圖還沒下載。連上網路後會自動下載。",
                    "${name}の地図はまだダウンロードされていません。端末がオンラインになると自動でダウンロードします。",
                )
                MapPackStatus.Removed -> language.pick(
                    "You removed the map of $name. Download it again in Settings to play here.",
                    "你刪除了${name}的地圖。到設定重新下載就可以玩。",
                    "${name}の地図を削除しました。ここで遊ぶには「設定」から再ダウンロードしてください。",
                )
            }
        }

        /** Decision 1118: [notDownloadedText] for the city's current download state in [store]. */
        fun notDownloadedText(
            language: AdvisorLanguage,
            store: Store = defaultStore,
            manifests: CarriedManifests = NO_CARRIED_MANIFESTS,
        ): String = notDownloadedText(
            status = store.status(this),
            language = language,
            percent = store.percent(this),
            megabytes = downloadMegabytes(manifests),
            queued = store.isQueued(this),
        )

        /** Decision 1331: message when the map pack on the device cannot be read. */
        fun unreadableText(language: AdvisorLanguage): String {
            val name = pickerName(language)
            return language.pick(
                "The map of $name on this device is damaged. Tap Download Again for it in Settings. Your saves on it are kept and open once it is downloaded.",
                "這台裝置上的${name}地圖資料損壞了，請到設定按「重新下載」。這張地圖上的存檔都會留著，下載完就能再開。",
                "この端末の${name}の地図データが壊れています。設定で「再ダウンロード」をタップしてください。この地図のセーブは残り、ダウンロード後に開けます。",
            )
        }

        /** Decision 1341: message when the map pack on the device is older than a save needs. */
        fun outdatedText(language: AdvisorLanguage): String {
            val name = pickerName(language)
            return language.pick(
                "This game needs a newer map of $name than the one on this device. Tap Update for it in Settings. Your saves on it are kept and open once it is updated.",
                "這局需要比這台裝置上更新的${name}地圖，請到設定按「更新」。這張地圖上的存檔都會留著，更新完就能再開。",
                "このゲームには、この端末にあるものより新しい${name}の地図が必要です。設定で「更新」をタップしてください。この地図のセーブは残り、更新後に開けます。",
            )
        }

        /** Decision 1331: message while optional prefectures reached by a game are still downloading. */
        fun partsStillComingText(language: AdvisorLanguage): String {
            val name = pickerName(language)
            return language.pick(
                "Some prefectures of $name are still downloading. Their land fills in once they arrive.",
                "${name}還有幾個縣在下載中，下載完那裡的地面就會出現。",
                "${name}の一部の県はまだダウンロード中です。届き次第、その地域の地面が表示されます。",
            )
        }

        /** Decision 1331: message when Save Game refuses to overwrite saves in an unplayable game. */
        fun notSavedText(language: AdvisorLanguage): String {
            val name = pickerName(language)
            return language.pick(
                "The map of $name is not ready, so this game is not saved. Your saves stay as they were.",
                "${name}的地圖還沒準備好，這局不會存檔，原本的存檔都會留著。",
                "${name}の地図の準備ができていないため、このゲームはセーブされません。これまでのセーブはそのまま残ります。",
            )
        }

        /** Decision 1331: message once a held game's map finishes downloading. */
        fun downloadedReopenText(language: AdvisorLanguage): String {
            val name = pickerName(language)
            return language.pick(
                "The map of $name has downloaded. Go back to the start screen and tap Continue to play.",
                "${name}的地圖下載好了，請回到開始畫面按「繼續」開始玩。",
                "${name}の地図のダウンロードが終わりました。タイトルに戻って「続ける」をタップすると遊べます。",
            )
        }

        /** MAP-PACK-99: start-screen message once the map pack has finished loading. */
        fun downloadedText(language: AdvisorLanguage): String {
            val name = pickerName(language)
            return language.pick(
                "The map of $name has downloaded. You can play here now.",
                "${name}的地圖下載好了，現在可以玩。",
                "${name}の地図のダウンロードが完了しました。ここで遊べます。",
            )
        }

        companion object {
            private val FUKUOKA_PART_FOLDERS = listOf(
                "fukuoka-saga",
                "fukuoka-kumamoto",
                "fukuoka-nagasaki",
                "fukuoka-kagoshima",
                "fukuoka-yamaguchi",
                "fukuoka-oita",
                "fukuoka-miyazaki",
            )
            private val KANSAI_PART_FOLDERS = listOf(
                "kansai-kyoto",
                "kansai-hyogo",
                "kansai-nara",
                "kansai-shiga",
                "kansai-wakayama",
            )
            private val TOKYO_PART_FOLDERS = listOf(
                "tokyo-kanagawa",
                "tokyo-saitama",
                "tokyo-chiba",
            )

            private data class PackPlace(
                val regionEnglish: String,
                val regionChinese: String,
                val regionJapanese: String,
                val prefectureEnglish: String,
                val prefectureChinese: String,
                val prefectureJapanese: String,
            )

            private val PACK_PLACES: Map<String, PackPlace> = mapOf(
                "fukuoka" to PackPlace("Kyushu", "九州", "九州", "Fukuoka", "福岡", "福岡"),
                "fukuoka-saga" to PackPlace("Kyushu", "九州", "九州", "Saga", "佐賀", "佐賀"),
                "fukuoka-nagasaki" to PackPlace("Kyushu", "九州", "九州", "Nagasaki", "長崎", "長崎"),
                "fukuoka-kumamoto" to PackPlace("Kyushu", "九州", "九州", "Kumamoto", "熊本", "熊本"),
                "fukuoka-kagoshima" to PackPlace("Kyushu", "九州", "九州", "Kagoshima", "鹿兒島", "鹿児島"),
                "fukuoka-yamaguchi" to PackPlace("Honshu", "本州", "本州", "Yamaguchi", "山口", "山口"),
                "fukuoka-oita" to PackPlace("Kyushu", "九州", "九州", "Oita", "大分", "大分"),
                "fukuoka-miyazaki" to PackPlace("Kyushu", "九州", "九州", "Miyazaki", "宮崎", "宮崎"),
                "kansai" to PackPlace("Kansai", "關西", "関西", "Osaka", "大阪", "大阪"),
                "kansai-kyoto" to PackPlace("Kansai", "關西", "関西", "Kyoto", "京都", "京都"),
                "kansai-hyogo" to PackPlace("Kansai", "關西", "関西", "Hyogo", "兵庫", "兵庫"),
                "kansai-nara" to PackPlace("Kansai", "關西", "関西", "Nara", "奈良", "奈良"),
                "kansai-shiga" to PackPlace("Kansai", "關西", "関西", "Shiga", "滋賀", "滋賀"),
                "kansai-wakayama" to PackPlace("Kansai", "關西", "関西", "Wakayama", "和歌山", "和歌山"),
                "tokyo" to PackPlace("Kanto", "關東", "関東", "Tokyo", "東京", "東京"),
                "tokyo-kanagawa" to PackPlace("Kanto", "關東", "関東", "Kanagawa", "神奈川", "神奈川"),
                "tokyo-saitama" to PackPlace("Kanto", "關東", "関東", "Saitama", "埼玉", "埼玉"),
                "tokyo-chiba" to PackPlace("Kanto", "關東", "関東", "Chiba", "千葉", "千葉"),
            )

            fun fromRawValue(rawValue: String): OverseasMap? =
                entries.firstOrNull { it.rawValue == rawValue }
        }
    }

    /** Decision 712 / 818 / 854 / 1278 / 1855: open overseas maps (`OverseasMaps.open`). */
    val OPEN_CITIES: Set<OverseasMap> = linkedSetOf(
        OverseasMap.HONG_KONG,
        OverseasMap.ROVANIEMI,
        OverseasMap.FUKUOKA,
        OverseasMap.KANSAI,
    )

    /**
     * Decision 1229 (JAPAN-PACK-SPLIT Phase 2): an optional prefecture or region
     * part of a multi-part map pack (`MapPackPart`).
     */
    data class MapPackPart(
        val city: OverseasMap,
        val folder: String,
    ) {
        /** Its asset pack ID (`mappack-<folder>`). */
        val assetPackID: String get() = "mappack-$folder"
    }

    // endregion

    // region MapPack & Providers

    /** Supplies bundled packs carried inside the app (`MapPack.bundled(_:)`). */
    fun interface BundledPacks {
        fun bundled(city: OverseasMap): MapPack?
    }

    /** Supplies carried `pack.json` manifests inside the app (`MapPack.carriedManifest(_:)`). */
    fun interface CarriedManifests {
        fun carriedManifest(city: OverseasMap): ByteArray?
    }

    val NO_BUNDLED_PACKS: BundledPacks = BundledPacks { null }
    val NO_CARRIED_MANIFESTS: CarriedManifests = CarriedManifests { null }

    /**
     * Minimal representation of `MapPack` for pack download verification,
     * lookup, active-part filtering, and `current(_:)` resolution.
     */
    data class MapPack(
        val root: File,
        val locatedFiles: Map<String, File> = emptyMap(),
        val activeParts: Set<String>? = null,
    ) {
        /** Where the pack's file [ofName] (its name in `pack.json`) lies. */
        fun url(ofName: String): File = locatedFiles[ofName] ?: place(ofName, root)

        /** Reads the bytes of `<name>.<ext>`, or `null` if unreadable. */
        fun fileBytes(name: String, ext: String): ByteArray? = readFileBytes(url("$name.$ext"))

        /** Sorted file names listed in the pack's `pack.json`; empty if unreadable. */
        val listedFiles: List<String>
            get() {
                val data = fileBytes("pack", "json") ?: return emptyList()
                return parseManifestFileKeys(data) ?: emptyList()
            }

        /**
         * Decision 991 / 1229: files named [named] in the base pack and active parts
         * that exist on disk, base first, then parts in sorted manifest order.
         */
        fun files(named: String): List<File> {
            val parts = listedFiles.filter { entry ->
                if ('/' !in entry) return@filter false
                if (entry.substringAfterLast('/') != named) return@filter false
                if (activeParts != null) {
                    entry.substringBefore('/') in activeParts
                } else {
                    true
                }
            }
            return (listOf(named) + parts).map(::url).filter { fileExists(it) }
        }

        val baseMapFile: File?
            get() = url("basemap.pmtiles").takeIf { fileExists(it) }

        val baseMapFiles: List<File>
            get() = files("basemap.pmtiles")

        val buildingsFile: File?
            get() = url("buildings.pmtiles").takeIf { fileExists(it) }

        val buildingsFiles: List<File>
            get() = files("buildings.pmtiles")

        val terrainFile: File?
            get() = url("terrain.pmtiles").takeIf { fileExists(it) }

        companion object {
            /**
             * Decision 991: file [ofName] lies in [root], or for a part path
             * (`<part>/<file>`) in that sibling folder beside [root].
             */
            fun place(ofName: String, root: File): File =
                if ('/' in ofName) {
                    File(deletingLastPathComponent(root), ofName)
                } else {
                    File(root, ofName)
                }

            /** Decision 776: downloaded pack if taken, else bundled pack. */
            fun current(
                city: OverseasMap,
                store: Store = defaultStore,
                bundled: BundledPacks = NO_BUNDLED_PACKS,
            ): MapPack? = store.pack(city) ?: bundled.bundled(city)

            /** REVIEW-L27 P3-1: current packs of open cities, in `OverseasMap.entries` order. */
            fun currentOpen(
                open: Set<OverseasMap> = OPEN_CITIES,
                store: Store = defaultStore,
                bundled: BundledPacks = NO_BUNDLED_PACKS,
            ): List<MapPack> = OverseasMap.entries.mapNotNull { city ->
                if (city in open) current(city, store, bundled) else null
            }
        }
    }

    // endregion

    // region Refusal, Observation, Cleanup, Trouble & Status

    /** Why a downloaded folder or part was not taken (`MapPackDownloads.Refusal`). */
    sealed class Refusal {
        data object NoManifest : Refusal()
        data class OtherCity(val id: String) : Refusal()
        data class Incomplete(val file: String) : Refusal()
        data object DiffersFromBundled : Refusal()
        data class Damaged(val file: String) : Refusal()

        /** Matches Swift's `String(describing: Refusal)` for `MapPackStatus.reportText`. */
        val swiftDescription: String
            get() = when (this) {
                NoManifest -> "noManifest"
                is OtherCity -> "otherCity(${swiftDebugQuoted(id)})"
                is Incomplete -> "incomplete(${swiftDebugQuoted(file)})"
                DiffersFromBundled -> "differsFromBundled"
                is Damaged -> "damaged(${swiftDebugQuoted(file)})"
            }
    }

    /**
     * Decision 1812 (F1/F2): structured refusal metadata captured when [Store.use]
     * or [Store.usePart] refuses a download (`MapPackRefusalObservation`).
     */
    data class RefusalObservation(
        val refusal: Refusal,
        val manifestMatchedBundled: Boolean,
        val fileName: String? = null,
        val listedBytes: Long? = null,
        val actualBytes: Long? = null,
    ) {
        /**
         * Decision 1812 (F2): true when `pack.json` matched the bundled manifest byte
         * for byte while a listed file is present and non-empty with a differing size.
         */
        val isManifestServerMismatch: Boolean
            get() {
                if (refusal !is Refusal.Incomplete) return false
                if (!manifestMatchedBundled) return false
                return listedBytes != null && actualBytes != null && actualBytes > 0L && actualBytes != listedBytes
            }
    }

    /** Decision 1413: outcome of removing a pack's damaged files (`MapPackCleanup`). */
    data class MapPackCleanup(
        val removed: List<File> = emptyList(),
        val failed: List<File> = emptyList(),
        val notOwned: List<File> = emptyList(),
    ) {
        /** Whether every damaged file the app may remove went. */
        val isComplete: Boolean get() = failed.isEmpty()

        /** What a problem report adds, or `null` when nothing is left to say. */
        val note: String?
            get() {
                val parts = ArrayList<String>(2)
                if (failed.isNotEmpty()) {
                    parts.add("could not remove ${failed.size} damaged file(s), retry")
                }
                if (notOwned.isNotEmpty()) {
                    parts.add("${notOwned.size} damaged file(s) in the system's download, fetch whole")
                }
                return if (parts.isEmpty()) null else parts.joinToString("; ")
            }
    }

    /** Decision 1288: extracts `Domain (code)` markers from download errors (`MapPackErrorText`). */
    object ErrorText {
        private val NAMED = Regex("""([A-Za-z][A-Za-z0-9_.]*) ?\((-?[0-9]+)\)""")
        private val DESCRIBED = Regex("""Domain=([A-Za-z0-9_.]+) Code=(-?[0-9]+)""")

        fun code(domain: String, code: Int): String = "$domain ($code)"

        fun codes(text: String): List<String> {
            val found = ArrayList<Pair<Int, String>>()
            for (match in NAMED.findAll(text)) {
                val name = match.groupValues[1]
                val number = match.groupValues[2]
                if (!name.contains("Domain") && !name.endsWith("Error") && !name.endsWith("Errors")) continue
                found.add(match.range.first to "$name ($number)")
            }
            for (match in DESCRIBED.findAll(text)) {
                val domain = match.groupValues[1]
                val number = match.groupValues[2]
                found.add(match.range.first to "$domain ($number)")
            }
            found.sortBy { it.first }
            val seen = HashSet<String>()
            val out = ArrayList<String>(found.size)
            for ((_, item) in found) {
                if (seen.add(item)) out.add(item)
            }
            return out
        }
    }

    /** Decision 1288: actionable download failure classification (`MapPackTrouble`). */
    enum class Trouble {
        STALLED,
        SYSTEM_CACHE,

        /** Decision 2580: too little room on the device; [megabytesToFree] says how much. */
        INSUFFICIENT_STORAGE,
        ;

        companion object {
            private const val STALL_MARKER = "stalled:"
            private val SYSTEM_CACHE_SIGNS = listOf(
                "-88404",
                "0x90008000",
                "archive stream read error",
                "Staged Subpaths.plist",
            )

            fun fromFailure(text: String): Trouble? {
                val codes = ErrorText.codes(text)
                // Decision 2580: first, as freeing room costs the player nothing.
                return if (text.contains(STORAGE_MARKER) || codes.any { it in DISK_FULL_CODES }) {
                    INSUFFICIENT_STORAGE
                } else if (
                    ErrorText.code("NSCocoaErrorDomain", 513) in codes ||
                    codes.any { it.endsWith("(-88404)") } ||
                    SYSTEM_CACHE_SIGNS.any { text.contains(it) }
                ) {
                    SYSTEM_CACHE
                } else if (text.contains(STALL_MARKER)) {
                    STALLED
                } else {
                    null
                }
            }

            private const val STORAGE_MARKER = "insufficient storage"
            private val DISK_FULL_CODES = listOf(
                ErrorText.code("NSCocoaErrorDomain", 640),
                ErrorText.code("NSPOSIXErrorDomain", 28),
            )

            /** Decision 2580: how many megabytes, rounded up, a failure for want of room says to free, where it does. */
            fun megabytesToFree(text: String): Long? {
                if (fromFailure(text) != INSUFFICIENT_STORAGE) return null
                val marker = "$STORAGE_MARKER: need "
                val start = text.indexOf(marker)
                if (start < 0) return null
                val bytes = text.substring(start + marker.length).takeWhile { it in '0'..'9' }.toLongOrNull() ?: return null
                return if (bytes > 0) bytes / 1_000_000 + (if (bytes % 1_000_000 > 0) 1 else 0) else null
            }

            fun needsReinstall(failures: List<String>): Boolean =
                failures.mapNotNull(::fromFailure).contains(SYSTEM_CACHE)
        }
    }

    /** Decision 776 / 858 / 1118 / 1288 / 1331: download status of a city or part (`MapPackStatus`). */
    sealed class MapPackStatus {
        data object Bundled : MapPackStatus()
        data object Downloading : MapPackStatus()
        data object Downloaded : MapPackStatus()
        data class Refused(val refusal: Refusal) : MapPackStatus()
        data class Failed(val error: String) : MapPackStatus()
        data object Earlier : MapPackStatus()
        data object Removed : MapPackStatus()
        data object NotAsked : MapPackStatus()

        /** Decision 2266: on the device, but today's copy budget did not hold all of it; nothing is wrong with it. */
        data object CopyPaused : MapPackStatus()

        /** Whether the download has not answered yet: not begun, or asked for. */
        val isWaiting: Boolean
            get() = this == Bundled || this == Downloading

        /** Decision 1118: whether asking for the map fetches the pack. */
        val canBeAsked: Boolean
            get() = when (this) {
                NotAsked, is Failed, is Refused, CopyPaused -> true
                Bundled, Downloading, Downloaded, Earlier, Removed -> false
            }

        /** Settings row status label in [language]. */
        fun text(
            language: AdvisorLanguage,
            carried: Boolean = true,
            percent: Int? = null,
            queued: Boolean = false,
        ): String = when (this) {
            Downloading -> when {
                queued -> language.pick("Waiting to download", "排隊等待下載", "ダウンロード待ち")
                percent != null -> language.pick("Downloading $percent%", "下載中 $percent%", "ダウンロード中 $percent%")
                else -> language.pick("Downloading", "下載中", "ダウンロード中")
            }
            Downloaded -> language.pick("Downloaded", "已下載", "ダウンロード済み")
            Earlier -> language.pick("Update available", "有新版", "更新があります")
            Removed -> language.pick("Removed", "已刪除", "削除済み")
            NotAsked -> language.pick("Not downloaded", "尚未下載", "未ダウンロード")
            CopyPaused -> if (!carried) {
                language.pick("Paused until tomorrow", "暫停，明天繼續", "明日まで一時停止")
            } else {
                language.pick("Built-in data", "使用內建資料", "内蔵データ")
            }
            is Failed -> when {
                !carried && Trouble.fromFailure(error) == Trouble.INSUFFICIENT_STORAGE ->
                    language.pick("Not enough storage", "儲存空間不足", "空き容量不足")
                !carried && Trouble.fromFailure(error) != null ->
                    language.pick("Download stopped", "下載停住了", "ダウンロード停止")
                carried -> language.pick("Built-in data", "使用內建資料", "内蔵データ")
                else -> language.pick("Not downloaded", "尚未下載", "未ダウンロード")
            }
            is Refused -> if (!carried) {
                language.pick("Couldn't use the download", "下載的資料無法使用", "ダウンロードしたデータを使えません")
            } else {
                language.pick("Built-in data", "使用內建資料", "内蔵データ")
            }
            Bundled -> if (carried) {
                language.pick("Built-in data", "使用內建資料", "内蔵データ")
            } else {
                language.pick("Not downloaded", "尚未下載", "未ダウンロード")
            }
        }

        /** Problem-report status wording. */
        val reportText: String
            get() = when (this) {
                Bundled -> "bundled"
                Downloading -> "downloading"
                Downloaded -> "used"
                Earlier -> "used: not the version the app lists"
                is Refused -> "not used: ${refusal.swiftDescription}"
                is Failed -> "not fetched: ${swiftPrefix(error, 600)}"
                Removed -> "removed by the player"
                NotAsked -> "not asked for yet"
                CopyPaused -> "not copied yet: today's copy budget is used up"
            }
    }

    // endregion

    // region MapPackFileCheck

    /**
     * Decision 1413 / 1428 / 1463 / 1785: inspects map-pack files beyond byte
     * size (`.json`, `.geojson`, `.pmtiles`, `.dat`, `.twx`, ISO-media `.bin`,
     * and zeroed-ends fallback) with per-path `(size, mtime)` caching (`MapPackFileCheck`).
     */
    class FileCheck {
        private data class CachedAnswer(
            val size: Long,
            val changed: FileTime?,
            val problem: String?,
        )

        private val lock = ReentrantLock()
        private val answers = HashMap<String, CachedAnswer>()

        /** Why the file at [file], listed as [name], is damaged; `null` when sound. */
        fun problem(name: String, at: File): String? {
            val path = standardizedPath(at)
            val attrs = readLstatAttributes(at) ?: return "unreadable"
            val size = attrs.size()
            val changed = attrs.lastModifiedTime()
            val known = lock.withLock { answers[path] }
            if (known != null && known.size == size && known.changed == changed) {
                return known.problem
            }
            val data = readFileBytes(at)
            val found = if (data != null) {
                if (data.size.toLong() == size) problem(name, data) else "changed while read"
            } else {
                "unreadable"
            }
            lock.withLock {
                answers[path] = CachedAnswer(size, changed, found)
            }
            return found
        }

        /** Forgets any cached result for [file]. */
        fun forget(file: File) {
            val path = standardizedPath(file)
            lock.withLock { answers.remove(path) }
        }

        /** Clears all cached file check results. */
        fun clearCache() {
            lock.withLock { answers.clear() }
        }

        companion object {
            private val GRIDS: Map<String, Int> = mapOf(
                "TWHG" to 1,
                "TWLC" to 1,
                "TWCV" to 1,
                "TWLP" to 1,
                "HKRL" to 1,
                "STRL" to 2,
            )
            private val RECORDS: Map<String, Int> = mapOf(
                "HKFB" to 1,
                "HKSL" to 1,
            )
            private const val RECORD_HEADER_SIZE: Int = 40
            private const val GRID_HEADER_SIZE: Int = 40 // 4 + 2 + 2 + 8 * 3 + 4 * 2
            private const val MAX_GRID_DIM: Long = 1L shl 20

            /** Inspects [data] for a file listed in `pack.json` as [name]; `null` when sound. */
            fun problem(name: String, data: ByteArray): String? {
                if (data.isEmpty()) return "empty"
                val kind = swiftLowercased(nsPathExtension(name))
                return when {
                    kind == "json" || kind == "geojson" -> jsonProblem(data)
                    kind == "pmtiles" -> pmtilesProblem(data)
                    kind == "dat" -> gridProblem(data)
                    kind == "twx" -> twxProblem(data)
                    kind == "bin" && data.size >= 8 &&
                        data[4] == 'f'.code.toByte() &&
                        data[5] == 't'.code.toByte() &&
                        data[6] == 'y'.code.toByte() &&
                        data[7] == 'p'.code.toByte() -> boxesProblem(data)
                    else -> zerosProblem(data)
                }
            }

            /** Decision 1785: `TWX1` Taiwan overlay container header and trailing SHA-256 check. */
            private fun twxProblem(data: ByteArray): String? {
                val count = data.size
                if (count < TaiwanOverlaySpec.HEADER_BYTES + TaiwanOverlaySpec.CHECKSUM_BYTES) {
                    return "bad twx header (cut short)"
                }
                if (count > TaiwanOverlaySpec.MAXIMUM_BYTES) {
                    return "bad twx size (over its limit)"
                }
                val magic = TaiwanOverlaySpec.MAGIC
                if (data[0] != magic[0] || data[1] != magic[1] || data[2] != magic[2] || data[3] != magic[3]) {
                    return "bad twx header (no magic)"
                }
                if (little(data, 4, 2) != TaiwanOverlaySpec.VERSION.toULong()) {
                    return "bad twx header (another version)"
                }
                if (TaiwanOverlayLayer.fromRawValue(data[6].toInt() and 0xFF) == null) {
                    return "bad twx header (unknown layer)"
                }
                if (data[7].toInt() != 0) {
                    return "bad twx header (flags)"
                }
                val chunks = little(data, 8, 4)
                val room = (count - TaiwanOverlaySpec.HEADER_BYTES - TaiwanOverlaySpec.CHECKSUM_BYTES).toULong()
                if (chunks > room / TaiwanOverlaySpec.INDEX_ENTRY_BYTES.toULong()) {
                    return "bad twx header (index runs past its end)"
                }
                val body = count - TaiwanOverlaySpec.CHECKSUM_BYTES
                val digest = TaiwanOverlayCrypto.sha256(data, 0, body)
                for (i in 0 until TaiwanOverlaySpec.CHECKSUM_BYTES) {
                    if (digest[i] != data[body + i]) return "bad twx checksum"
                }
                return null
            }

            private fun jsonProblem(data: ByteArray): String? {
                val parsed = JsonParser.parseForCheck(data)
                    ?: return "not JSON (cut short or overwritten)"
                if (parsed !is JsonNode.Obj && parsed !is JsonNode.Arr) {
                    return "JSON whose top level is not an object or a list"
                }
                return null
            }

            private fun zeroed(data: ByteArray, start: Boolean): Boolean {
                val tailFrom = max(0, data.size - 64)
                for (i in tailFrom until data.size) {
                    if (data[i] != 0.toByte()) return false
                }
                if (start) {
                    val headEnd = min(64, data.size)
                    for (i in 0 until headEnd) {
                        if (data[i] != 0.toByte()) return false
                    }
                }
                return true
            }

            private fun zerosProblem(data: ByteArray): String? =
                if (zeroed(data, start = true)) "zeros where data should be" else null

            private fun little(data: ByteArray, offset: Int, size: Int): ULong {
                var value = 0uL
                for (i in 0 until size) {
                    value = value or ((data[offset + i].toInt() and 0xFF).toULong() shl (8 * i))
                }
                return value
            }

            private fun big(data: ByteArray, offset: Int, size: Int): ULong {
                var value = 0uL
                for (i in 0 until size) {
                    value = (value shl 8) or (data[offset + i].toInt() and 0xFF).toULong()
                }
                return value
            }

            private fun pmtilesProblem(data: ByteArray): String? {
                val count = data.size.toULong()
                if (
                    data.size < 127 ||
                    data[0] != 'P'.code.toByte() ||
                    data[1] != 'M'.code.toByte() ||
                    data[2] != 'T'.code.toByte() ||
                    data[3] != 'i'.code.toByte() ||
                    data[4] != 'l'.code.toByte() ||
                    data[5] != 'e'.code.toByte() ||
                    data[6] != 's'.code.toByte() ||
                    (data[7].toInt() and 0xFF) != 3
                ) {
                    return "no PMTiles v3 header"
                }
                val sections = arrayOf(
                    "root directory" to 8,
                    "metadata" to 24,
                    "leaf directories" to 40,
                    "tile data" to 56,
                )
                for ((section, at) in sections) {
                    val offset = little(data, at, 8)
                    val length = little(data, at + 8, 8)
                    if (offset > count || length > count - offset) {
                        return "its $section runs past its end (cut short)"
                    }
                }
                val rootOffset = little(data, 8, 8)
                val rootLength = little(data, 16, 8)
                if (rootOffset < 127uL || rootLength == 0uL || little(data, 64, 8) == 0uL) {
                    return "no root directory or no tiles"
                }
                val directoryCompression = data[97].toInt() and 0xFF
                val tileCompression = data[98].toInt() and 0xFF
                if (directoryCompression > 4 || tileCompression > 4) {
                    return "a compression PMTiles does not have"
                }
                if (directoryCompression == 2) {
                    // Decision 1428: guard both gzip header bytes inside the file.
                    if (rootLength < 2uL || rootOffset > count - 2uL) {
                        return "its root directory is shorter than a gzip header (cut short)"
                    }
                    val root = rootOffset.toInt()
                    if ((data[root].toInt() and 0xFF) != 0x1F || (data[root + 1].toInt() and 0xFF) != 0x8B) {
                        return "its root directory is not gzip (overwritten)"
                    }
                }
                return if (zeroed(data, start = false)) "zeros where its last tile should be" else null
            }

            private fun gridProblem(data: ByteArray): String? {
                val magicLen = min(4, data.size)
                val magic = String(data, 0, magicLen, Charsets.UTF_8)
                val recordVersion = RECORDS[magic]
                if (recordVersion != null) {
                    if (data.size < RECORD_HEADER_SIZE) return "shorter than its header"
                    if (little(data, 4, 2).toInt() != recordVersion) return "a $magic file of another version"
                    return if (zeroed(data, start = false)) "zeros where its last records should be" else null
                }
                if (data.size < GRID_HEADER_SIZE) return "shorter than a grid's header"
                val version = GRIDS[magic]
                if (version == null) {
                    val isAsciiUpperOrDigit = magic.encodeToByteArray().all { b ->
                        val u = b.toInt() and 0xFF
                        u in 0x30..0x39 || u in 0x41..0x5A
                    }
                    return if (isAsciiUpperOrDigit) zerosProblem(data) else "no grid header"
                }
                if (little(data, 4, 2).toInt() != version) return "a $magic grid of another version"
                val north = Double.fromBits(little(data, 8, 8).toLong())
                val west = Double.fromBits(little(data, 16, 8).toLong())
                val cell = Double.fromBits(little(data, 24, 8).toLong())
                val rowsU = little(data, 32, 4).toLong()
                val columnsU = little(data, 36, 4).toLong()
                if (
                    !north.isFinite() || !west.isFinite() || !cell.isFinite() || cell <= 0.0 ||
                    rowsU !in 1L..MAX_GRID_DIM || columnsU !in 1L..MAX_GRID_DIM
                ) {
                    return "a grid header out of shape"
                }
                val rows = rowsU.toInt()
                val columns = columnsU.toInt()
                val start = GRID_HEADER_SIZE + 4 * (rows + 1)
                if (data.size < start) return "its row offsets run past its end (cut short)"
                val offsets = LongArray(rows + 1)
                for (row in 0..rows) {
                    offsets[row] = little(data, GRID_HEADER_SIZE + 4 * row, 4).toLong()
                }
                val expectedEnd = (data.size - start).toLong()
                var ordered = offsets[0] == 0L && offsets[rows] == expectedEnd
                if (ordered) {
                    for (i in 0 until rows) {
                        if (offsets[i] > offsets[i + 1]) {
                            ordered = false
                            break
                        }
                    }
                }
                if (!ordered) return "its rows are not in order or do not fill it"
                val sampleRows = linkedSetOf(0, rows / 2, rows - 1).sorted()
                for (row in sampleRows) {
                    val from = start + offsets[row].toInt()
                    val to = start + offsets[row + 1].toInt()
                    if (!decodesRow(data, from, to, columns)) {
                        return "row $row does not decode (zeroed or overwritten)"
                    }
                }
                return null
            }

            /** Zigzag varint row decoder matching Swift 64-bit `Int` arithmetic. */
            private fun decodesRow(data: ByteArray, from: Int, end: Int, columns: Int): Boolean {
                var index = from
                var decoded = 0L
                var height = 0L
                fun varint(): Long? {
                    var value = 0L
                    var shift = 0
                    while (index < end && shift < 35) {
                        val b = data[index].toInt() and 0xFF
                        index += 1
                        value = value or ((b and 0x7F).toLong() shl shift)
                        if (b < 0x80) return value
                        shift += 7
                    }
                    return null
                }
                while (index < end) {
                    val value = varint() ?: return false
                    if (value == 0L) {
                        val run = varint() ?: return false
                        if (run <= 0L || decoded + run > columns.toLong()) return false
                        decoded += run
                    } else {
                        height += (value ushr 1) xor -(value and 1L)
                        if (decoded >= columns.toLong() || height !in Short.MIN_VALUE.toLong()..Short.MAX_VALUE.toLong()) {
                            return false
                        }
                        decoded += 1L
                    }
                }
                return decoded == columns.toLong()
            }

            private fun boxesProblem(data: ByteArray): String? {
                var at = 0
                var boxes = 0
                while (at < data.size) {
                    if (data.size - at < 8) return "a box cut short at $at"
                    var size = big(data, at, 4)
                    var head = 8uL
                    for (i in 4 until 8) {
                        val b = data[at + i].toInt() and 0xFF
                        if (b !in 0x20..0x7E) return "no box at $at (zeroed or overwritten)"
                    }
                    if (size == 1uL) {
                        if (data.size - at < 16) return "a box cut short at $at"
                        size = big(data, at + 8, 8)
                        head = 16uL
                    }
                    if (size < head) return "a box of no size at $at (zeroed or overwritten)"
                    if (size > (data.size - at).toULong()) return "a box at $at runs past its end (cut short)"
                    at += size.toInt()
                    boxes += 1
                }
                return if (boxes > 0) null else "no boxes"
            }
        }
    }

    // endregion

    // region Store & MapPackDownloads State Machine

    /** Decision 819: resolves a pack file name (as in `pack.json`) to a candidate [File]. */
    fun interface Locator {
        fun locate(name: String): File?
    }

    /**
     * Thread-safe state store backing `MapPackDownloads`. Use [defaultStore] for
     * process-wide state or construct an isolated [Store] per session/test.
     */
    class Store(
        val fileCheck: FileCheck = FileCheck(),
        val bundledPacks: BundledPacks = NO_BUNDLED_PACKS,
        val carriedManifests: CarriedManifests = NO_CARRIED_MANIFESTS,
    ) {
        private val lock = ReentrantLock()
        private val condition = lock.newCondition()

        private val packs = HashMap<OverseasMap, MapPack>()
        private val statuses = HashMap<OverseasMap, MapPackStatus>()
        private val clues = HashMap<OverseasMap, String>()
        private val ways = HashMap<OverseasMap, String>()
        private val absent = HashSet<OverseasMap>()
        private val percents = HashMap<OverseasMap, Int>()
        private val updateStillEarlierSet = HashSet<OverseasMap>()
        private val queued = HashSet<OverseasMap>()
        private val partQueued = HashSet<MapPackPart>()
        private var asker: ((OverseasMap) -> Unit)? = null

        private val partStatuses = HashMap<MapPackPart, MapPackStatus>()
        private val partClues = HashMap<MapPackPart, String>()
        private val partWays = HashMap<MapPackPart, String>()
        private val partPercents = HashMap<MapPackPart, Int>()
        private val partUpdateStillEarlierSet = HashSet<MapPackPart>()
        private val partFiles = HashMap<MapPackPart, Map<String, File>>()
        private var partAsker: ((MapPackPart) -> Unit)? = null

        private val removalFailedSet = HashSet<OverseasMap>()
        private val partRemovalFailedSet = HashSet<MapPackPart>()
        private val damaged = HashMap<String, List<File>>()
        private var changesCount: Int = 0
        private var changesRead: Int = 0
        private val cityChanges = HashMap<OverseasMap, Int>()
        private val takenManifests = HashMap<OverseasMap, ByteArray>()

        private val refusalObservations = HashMap<OverseasMap, RefusalObservation>()
        private val partRefusalObservations = HashMap<MapPackPart, RefusalObservation>()
        private val refreshedCities = HashSet<OverseasMap>()
        private val refreshedParts = HashSet<MapPackPart>()
        private val fuseBlockedCities = HashSet<OverseasMap>()
        private val fuseBlockedParts = HashSet<MapPackPart>()
        private val copyBudgetExceededCities = HashSet<OverseasMap>()
        private val copyBudgetExceededParts = HashSet<MapPackPart>()

        // Decision 2266: those the retry fuse has wait until tomorrow.
        private val retryLimitReachedCities = HashSet<OverseasMap>()
        private val retryLimitReachedParts = HashSet<MapPackPart>()

        private val statusListeners = CopyOnWriteArrayList<() -> Unit>()
        private val progressListeners = CopyOnWriteArrayList<() -> Unit>()

        /** Registers a listener invoked on the mutating thread when [STATUS_CHANGED] fires. */
        fun addStatusChangedListener(listener: () -> Unit): () -> Unit {
            statusListeners.add(listener)
            return { statusListeners.remove(listener) }
        }

        /** Registers a listener invoked on the mutating thread when [PROGRESS_CHANGED] fires. */
        fun addProgressChangedListener(listener: () -> Unit): () -> Unit {
            progressListeners.add(listener)
            return { progressListeners.remove(listener) }
        }

        private fun postStatusChanged() {
            for (listener in statusListeners) listener()
        }

        private fun postProgressChanged() {
            for (listener in progressListeners) listener()
        }

        private fun countChangeLocked(city: OverseasMap) {
            changesCount += 1
            cityChanges[city] = (cityChanges[city] ?: 0) + 1
        }

        // --- Use / Inspect ---

        fun use(city: OverseasMap, root: File): Refusal? =
            use(city, root, bundledPacks.bundled(city))

        fun use(city: OverseasMap, root: File, bundled: MapPack?): Refusal? =
            use(city, listOf(Locator { MapPack.place(it, root) }), bundled)

        fun use(city: OverseasMap, locators: List<Locator>, bundled: MapPack?): Refusal? =
            use(city, locators, bundled?.fileBytes("pack", "json"))

        fun use(
            city: OverseasMap,
            locators: List<Locator>,
            expected: ByteArray?,
            removedParts: Set<String> = emptySet(),
        ): Refusal? {
            val found = inspect(city, locators, expected, removedParts, fileCheck)
            val earlierParts: Map<MapPackPart, Map<String, File>> = lock.withLock {
                partFiles.filter { it.key.city == city }
            }
            val stillSound = HashSet<MapPackPart>()
            if (found is InspectResult.Success && found.inspected.pack.activeParts != null) {
                for ((part, storedUrls) in earlierParts) {
                    if (part.folder in removedParts) continue
                    val prefix = "${part.folder}/"
                    val listed = found.inspected.manifest.files.filter { it.key.startsWith(prefix) }
                    val sound = listed.isNotEmpty() && listed.all { (name, entry) ->
                        val url = storedUrls[name] ?: return@all false
                        val bytes = fileSizeBytes(url) ?: return@all false
                        bytes == entry.bytes && fileCheck.problem(name, url) == null
                    }
                    if (sound) stillSound.add(part)
                }
            }
            val takenManifest: ByteArray? = if (found is InspectResult.Success) {
                found.inspected.pack.fileBytes("pack", "json")
            } else {
                null
            }
            return lock.withLock {
                when (found) {
                    is InspectResult.Success -> {
                        val inspected = found.inspected
                        val cityDamaged = inspected.damaged[city.packFolder]
                        if (cityDamaged != null) damaged[city.packFolder] = cityDamaged else damaged.remove(city.packFolder)
                        for (folder in city.partFolders) {
                            if (folder in removedParts) continue
                            val partDamaged = inspected.damaged[folder]
                            if (partDamaged != null) damaged[folder] = partDamaged else damaged.remove(folder)
                        }
                        var pack = inspected.pack
                        val currentActive = pack.activeParts
                        if (currentActive != null) {
                            val active = HashSet(currentActive)
                            val mergedFiles = LinkedHashMap(pack.locatedFiles)
                            for ((folder, partUrls) in inspected.verifiedParts) {
                                partFiles[MapPackPart(city, folder)] = partUrls
                            }
                            for (folder in removedParts) {
                                partFiles.remove(MapPackPart(city, folder))
                            }
                            val manifestFiles = inspected.manifest.files
                            for ((part, storedUrls) in partFiles) {
                                if (part.city != city || part.folder in removedParts || part.folder in active) continue
                                val prefix = "${part.folder}/"
                                val hasListed = manifestFiles.keys.any { it.startsWith(prefix) }
                                if (!hasListed) continue
                                val stillValid = part in stillSound && earlierParts[part] == storedUrls
                                if (stillValid) {
                                    active.add(part.folder)
                                    for ((name, url) in storedUrls) {
                                        mergedFiles[name] = url
                                    }
                                }
                            }
                            pack = MapPack(root = pack.root, locatedFiles = mergedFiles, activeParts = active)
                        }
                        val changed = !readsTheSame(packs[city], takenManifests[city], pack, takenManifest)
                        packs[city] = pack
                        if (takenManifest != null) takenManifests[city] = takenManifest else takenManifests.remove(city)
                        clues.remove(city)
                        refusalObservations.remove(city)
                        if (changed) countChangeLocked(city)
                        null
                    }
                    is InspectResult.Failure -> {
                        val refused = found.refused
                        clues[city] = refused.clue
                        if (refused.damaged.isEmpty()) {
                            damaged.remove(city.packFolder)
                        } else {
                            damaged[city.packFolder] = refused.damaged
                        }
                        refusalObservations[city] = refused.observation
                        refused.refusal
                    }
                }
            }
        }

        fun usePart(part: MapPackPart, root: File, expected: ByteArray?): Refusal? =
            usePart(part, listOf(Locator { MapPack.place(it, root) }), expected)

        fun usePart(part: MapPackPart, locators: List<Locator>, expected: ByteArray?): Refusal? {
            val manifestData: ByteArray? = expected ?: run {
                val existingPack = pack(part.city)
                existingPack?.fileBytes("pack", "json")
                    ?: carriedManifests.carriedManifest(part.city)
                    ?: locators.asSequence().mapNotNull { it.locate("pack.json") }.mapNotNull(::readFileBytes).firstOrNull()
            }
            val manifest = manifestData?.let(::parseManifest)
            if (manifest == null) {
                lock.withLock {
                    partClues[part] = "no pack.json available for part ${part.folder}"
                    partRefusalObservations[part] = RefusalObservation(Refusal.NoManifest, manifestMatchedBundled = false)
                }
                return Refusal.NoManifest
            }
            if (manifest.id != part.city.packFolder) {
                lock.withLock {
                    partClues[part] = "pack.json is of ${manifest.id}"
                    partRefusalObservations[part] = RefusalObservation(
                        Refusal.OtherCity(manifest.id),
                        manifestMatchedBundled = false,
                    )
                }
                return Refusal.OtherCity(manifest.id)
            }
            val prefix = "${part.folder}/"
            val entries = manifest.files.entries
                .filter { it.key.startsWith(prefix) }
                .sortedWith { a, b -> swiftStringCompare(a.key, b.key) }
            if (entries.isEmpty()) {
                lock.withLock {
                    partClues[part] = "pack.json lists no files for ${part.folder}"
                    partRefusalObservations[part] = RefusalObservation(Refusal.NoManifest, manifestMatchedBundled = false)
                }
                return Refusal.NoManifest
            }
            val found = LinkedHashMap<String, File>()
            var missing: String? = null
            var missingActualBytes: Long? = null
            var sizeMismatch = false
            val mismatchDetails = ArrayList<String>()
            val damagedList = ArrayList<DamagedEntry>()
            var damagedName: String? = null
            for ((name, entry) in entries) {
                var exactHit: File? = null
                var nonEmptyHit: Pair<File, Long>? = null
                var sawDamaged = false
                for (locator in locators) {
                    val url = locator.locate(name) ?: continue
                    val bytes = fileSizeBytes(url) ?: continue
                    if (bytes <= 0L) continue
                    val usableSize = bytes == entry.bytes || (expected == null && mayBeEarlierVersion(bytes, entry.bytes))
                    if (usableSize) {
                        val problem = fileCheck.problem(name, url)
                        if (problem != null) {
                            damagedList.add(DamagedEntry(name, url, problem))
                            sawDamaged = true
                            continue
                        }
                    }
                    if (bytes == entry.bytes) {
                        exactHit = url
                        break
                    }
                    if (nonEmptyHit == null) {
                        nonEmptyHit = url to bytes
                    }
                }
                if (exactHit == null && nonEmptyHit == null && sawDamaged) {
                    if (damagedName == null) damagedName = name
                    continue
                }
                if (exactHit != null) {
                    found[name] = exactHit
                } else if (expected == null && nonEmptyHit != null) {
                    if (mayBeEarlierVersion(nonEmptyHit.second, entry.bytes)) {
                        found[name] = nonEmptyHit.first
                    } else if (missing == null) {
                        missing = name
                        missingActualBytes = nonEmptyHit.second
                    }
                } else if (nonEmptyHit != null) {
                    sizeMismatch = true
                    mismatchDetails.add(
                        "$name listed ${entry.bytes} B, saw ${nonEmptyHit.second} B at ${shortened(nonEmptyHit.first)}",
                    )
                } else if (missing == null) {
                    missing = name
                }
            }
            if (missing != null) {
                val tried = locators.mapNotNull { it.locate(missing) }.map { url ->
                    val bytesText = fileSizeBytes(url)?.let { "$it B" } ?: "absent"
                    "${shortened(url)} $bytesText"
                }
                val listedBytes = manifest.files[missing]?.bytes
                lock.withLock {
                    partClues[part] = "found ${found.size} of ${entries.size} files for ${part.folder}; " +
                        "$missing listed ${listedBytes ?: 0L} B, at ${if (tried.isEmpty()) "nowhere" else tried.joinToString(", ")}"
                    if (damagedList.isEmpty()) damaged.remove(part.folder) else damaged[part.folder] = damagedList.map { it.url }
                    partRefusalObservations[part] = RefusalObservation(
                        refusal = Refusal.Incomplete(missing),
                        manifestMatchedBundled = false,
                        fileName = missing,
                        listedBytes = listedBytes,
                        actualBytes = missingActualBytes,
                    )
                }
                return Refusal.Incomplete(missing)
            }
            if (damagedName != null) {
                val listedBytes = manifest.files[damagedName]?.bytes
                lock.withLock {
                    partClues[part] = damageClue(damagedList, entries.size, part.folder)
                    damaged[part.folder] = damagedList.map { it.url }
                    partRefusalObservations[part] = RefusalObservation(
                        refusal = Refusal.Damaged(damagedName),
                        manifestMatchedBundled = false,
                        fileName = damagedName,
                        listedBytes = listedBytes,
                        actualBytes = listedBytes,
                    )
                }
                return Refusal.Damaged(damagedName)
            }
            if (sizeMismatch) {
                lock.withLock {
                    partClues[part] = mismatchDetails.joinToString("; ")
                    if (damagedList.isEmpty()) damaged.remove(part.folder) else damaged[part.folder] = damagedList.map { it.url }
                    partRefusalObservations[part] = RefusalObservation(
                        refusal = Refusal.DiffersFromBundled,
                        manifestMatchedBundled = false,
                    )
                }
                return Refusal.DiffersFromBundled
            }
            var updatedPack = false
            lock.withLock {
                partFiles[part] = found
                partClues.remove(part)
                partRefusalObservations.remove(part)
                if (damagedList.isEmpty()) damaged.remove(part.folder) else damaged[part.folder] = damagedList.map { it.url }
                val existing = packs[part.city]
                if (existing != null) {
                    val merged = LinkedHashMap(existing.locatedFiles)
                    for ((name, url) in found) {
                        merged[name] = url
                    }
                    val active = (existing.activeParts ?: emptySet()) + part.folder
                    if (merged != existing.locatedFiles || active != existing.activeParts) {
                        packs[part.city] = MapPack(root = existing.root, locatedFiles = merged, activeParts = active)
                        countChangeLocked(part.city)
                    }
                    updatedPack = true
                }
            }
            if (updatedPack) postStatusChanged()
            return null
        }

        // --- Forget ---

        fun forget(city: OverseasMap) {
            lock.withLock {
                if (packs.remove(city) != null) countChangeLocked(city)
                takenManifests.remove(city)
                statuses.remove(city)
                clues.remove(city)
                ways.remove(city)
                absent.remove(city)
                percents.remove(city)
                updateStillEarlierSet.remove(city)
                queued.remove(city)
                partQueued.removeAll { it.city == city }
                partStatuses.keys.removeAll { it.city == city }
                partClues.keys.removeAll { it.city == city }
                partWays.keys.removeAll { it.city == city }
                partPercents.keys.removeAll { it.city == city }
                partUpdateStillEarlierSet.removeAll { it.city == city }
                partFiles.keys.removeAll { it.city == city }
                damaged.remove(city.packFolder)
                for (folder in city.partFolders) damaged.remove(folder)
                refusalObservations.remove(city)
                partRefusalObservations.keys.removeAll { it.city == city }
                refreshedCities.remove(city)
                refreshedParts.removeAll { it.city == city }
                fuseBlockedCities.remove(city)
                fuseBlockedParts.removeAll { it.city == city }
                copyBudgetExceededCities.remove(city)
                copyBudgetExceededParts.removeAll { it.city == city }
                retryLimitReachedCities.remove(city)
                retryLimitReachedParts.removeAll { it.city == city }
            }
        }

        fun forgetBase(city: OverseasMap) {
            lock.withLock {
                if (packs.remove(city) != null) countChangeLocked(city)
                takenManifests.remove(city)
                damaged.remove(city.packFolder)
                refusalObservations.remove(city)
                refreshedCities.remove(city)
                clues.remove(city)
                ways.remove(city)
                percents.remove(city)
                updateStillEarlierSet.remove(city)
            }
        }

        fun forget(part: MapPackPart) {
            var changed = false
            lock.withLock {
                if (partFiles.remove(part) != null) changed = true
                val existing = packs[part.city]
                if (existing != null) {
                    val active = LinkedHashSet(existing.activeParts ?: part.city.partFolders)
                    val removedPart = active.remove(part.folder)
                    val prefix = "${part.folder}/"
                    val located = existing.locatedFiles.filterKeys { !it.startsWith(prefix) }
                    if (removedPart || located.size != existing.locatedFiles.size || existing.activeParts == null) {
                        packs[part.city] = MapPack(root = existing.root, locatedFiles = located, activeParts = active)
                        countChangeLocked(part.city)
                        changed = true
                    }
                }
                if (partStatuses.remove(part) != null) changed = true
                partClues.remove(part)
                partWays.remove(part)
                partPercents.remove(part)
                partUpdateStillEarlierSet.remove(part)
                partQueued.remove(part)
                damaged.remove(part.folder)
                partRefusalObservations.remove(part)
                refreshedParts.remove(part)
                fuseBlockedParts.remove(part)
                copyBudgetExceededParts.remove(part)
                retryLimitReachedParts.remove(part)
            }
            if (changed) postStatusChanged()
        }

        // --- Changes & Unread ---

        val changes: Int
            get() = lock.withLock { changesCount }

        fun changeCount(city: OverseasMap): Int =
            lock.withLock { cityChanges[city] ?: 0 }

        fun noteRead() {
            lock.withLock { changesRead = changesCount }
        }

        val hasUnread: Boolean
            get() = lock.withLock { changesCount != changesRead }

        // --- City Status / Way / Clue / Progress / Asker / Queued ---

        fun noteWay(city: OverseasMap, text: String?) {
            lock.withLock {
                if (text != null) ways[city] = text else ways.remove(city)
            }
        }

        fun way(city: OverseasMap): String? = lock.withLock { ways[city] }

        fun clue(city: OverseasMap): String? = lock.withLock { clues[city] }

        fun addToClue(city: OverseasMap, text: String) {
            lock.withLock {
                val existing = clues[city]
                clues[city] = if (existing != null) "$existing; $text" else text
            }
        }

        fun status(city: OverseasMap): MapPackStatus =
            lock.withLock { statuses[city] ?: MapPackStatus.Bundled }

        fun note(city: OverseasMap, status: MapPackStatus) {
            val changed = lock.withLock {
                val moved = (statuses[city] ?: MapPackStatus.Bundled) != status
                statuses[city] = status
                if (status != MapPackStatus.Downloading) percents.remove(city)
                if (status != MapPackStatus.Downloading) queued.remove(city)
                if (status != MapPackStatus.Downloading && status != MapPackStatus.Earlier) {
                    updateStillEarlierSet.remove(city)
                }
                if (status != MapPackStatus.Downloaded) refreshedCities.remove(city)
                if (status == MapPackStatus.Downloaded || status == MapPackStatus.Removed) {
                    fuseBlockedCities.remove(city)
                    refusalObservations.remove(city)
                }
                // Decision 2266: nor does a download that begins again stand beside what stopped the last one.
                if (status == MapPackStatus.Downloading || status == MapPackStatus.Downloaded || status == MapPackStatus.Removed) {
                    copyBudgetExceededCities.remove(city)
                    retryLimitReachedCities.remove(city)
                }
                condition.signalAll()
                moved
            }
            if (changed) postStatusChanged()
        }

        fun updateStillEarlier(city: OverseasMap): Boolean =
            lock.withLock { city in updateStillEarlierSet }

        fun noteUpdateStillEarlier(city: OverseasMap, stillEarlier: Boolean) {
            val changed = lock.withLock {
                if (stillEarlier) updateStillEarlierSet.add(city) else updateStillEarlierSet.remove(city)
            }
            if (changed) postStatusChanged()
        }

        fun noteAbsent(city: OverseasMap) {
            lock.withLock {
                absent.add(city)
                condition.signalAll()
            }
        }

        fun percent(city: OverseasMap): Int? = lock.withLock { percents[city] }

        fun noteProgress(city: OverseasMap, fraction: Double) {
            if (!fraction.isFinite()) return
            val pct = clampedPercent(fraction)
            val moved = lock.withLock {
                val ok = statuses[city] == MapPackStatus.Downloading && pct > (percents[city] ?: -1)
                if (ok) percents[city] = pct
                ok
            }
            if (moved) postProgressChanged()
        }

        fun restartProgress(city: OverseasMap) {
            val moved = lock.withLock { percents.remove(city) != null }
            if (moved) postProgressChanged()
        }

        fun setAsker(asker: ((OverseasMap) -> Unit)?) {
            lock.withLock { this.asker = asker }
        }

        fun ask(city: OverseasMap): Boolean {
            val fn = lock.withLock {
                if ((statuses[city] ?: MapPackStatus.Bundled).canBeAsked) asker else null
            } ?: return false
            fn(city)
            return true
        }

        fun isQueued(city: OverseasMap): Boolean = lock.withLock { city in queued }

        fun noteQueued(city: OverseasMap, isQueued: Boolean) {
            val changed = lock.withLock {
                if (isQueued) {
                    statuses[city] == MapPackStatus.Downloading && queued.add(city)
                } else {
                    queued.remove(city)
                }
            }
            if (changed) postStatusChanged()
        }

        fun noteUnreadable(city: OverseasMap) {
            val shouldRefuse = lock.withLock {
                when (statuses[city] ?: MapPackStatus.Bundled) {
                    MapPackStatus.Downloaded, MapPackStatus.Earlier, MapPackStatus.Bundled -> {
                        takenManifests.remove(city)
                        countChangeLocked(city)
                        true
                    }
                    MapPackStatus.Downloading,
                    is MapPackStatus.Refused,
                    MapPackStatus.CopyPaused,
                    is MapPackStatus.Failed,
                    MapPackStatus.Removed,
                    MapPackStatus.NotAsked,
                    -> false
                }
            }
            if (shouldRefuse) note(city, MapPackStatus.Refused(Refusal.NoManifest))
        }

        // --- Decision 1812: observations, refresh hints, fuse & copy budget flags ---

        fun refusalObservation(city: OverseasMap): RefusalObservation? =
            lock.withLock { refusalObservations[city] }

        fun refusalObservation(part: MapPackPart): RefusalObservation? =
            lock.withLock { partRefusalObservations[part] }

        fun wasRefreshed(city: OverseasMap): Boolean = lock.withLock { city in refreshedCities }

        fun noteRefreshed(city: OverseasMap, refreshed: Boolean) {
            val changed = lock.withLock {
                if (refreshed) refreshedCities.add(city) else refreshedCities.remove(city)
            }
            if (changed) postStatusChanged()
        }

        fun wasRefreshed(part: MapPackPart): Boolean = lock.withLock { part in refreshedParts }

        fun noteRefreshed(part: MapPackPart, refreshed: Boolean) {
            val changed = lock.withLock {
                if (refreshed) refreshedParts.add(part) else refreshedParts.remove(part)
            }
            if (changed) postStatusChanged()
        }

        fun isFuseBlocked(city: OverseasMap): Boolean = lock.withLock { city in fuseBlockedCities }

        fun noteFuseBlocked(city: OverseasMap, blocked: Boolean) {
            val changed = lock.withLock {
                if (blocked) fuseBlockedCities.add(city) else fuseBlockedCities.remove(city)
            }
            if (changed) postStatusChanged()
        }

        fun isFuseBlocked(part: MapPackPart): Boolean = lock.withLock { part in fuseBlockedParts }

        fun noteFuseBlocked(part: MapPackPart, blocked: Boolean) {
            val changed = lock.withLock {
                if (blocked) fuseBlockedParts.add(part) else fuseBlockedParts.remove(part)
            }
            if (changed) postStatusChanged()
        }

        fun isCopyBudgetExceeded(city: OverseasMap): Boolean = lock.withLock { city in copyBudgetExceededCities }

        fun noteCopyBudgetExceeded(city: OverseasMap, exceeded: Boolean) {
            val changed = lock.withLock {
                if (exceeded) copyBudgetExceededCities.add(city) else copyBudgetExceededCities.remove(city)
            }
            if (changed) postStatusChanged()
        }

        fun isCopyBudgetExceeded(part: MapPackPart): Boolean = lock.withLock { part in copyBudgetExceededParts }

        fun noteCopyBudgetExceeded(part: MapPackPart, exceeded: Boolean) {
            val changed = lock.withLock {
                if (exceeded) copyBudgetExceededParts.add(part) else copyBudgetExceededParts.remove(part)
            }
            if (changed) postStatusChanged()
        }

        fun isRetryLimitReached(city: OverseasMap): Boolean = lock.withLock { city in retryLimitReachedCities }

        fun noteRetryLimitReached(city: OverseasMap, reached: Boolean) {
            val changed = lock.withLock {
                if (reached) retryLimitReachedCities.add(city) else retryLimitReachedCities.remove(city)
            }
            if (changed) postStatusChanged()
        }

        fun isRetryLimitReached(part: MapPackPart): Boolean = lock.withLock { part in retryLimitReachedParts }

        fun noteRetryLimitReached(part: MapPackPart, reached: Boolean) {
            val changed = lock.withLock {
                if (reached) retryLimitReachedParts.add(part) else retryLimitReachedParts.remove(part)
            }
            if (changed) postStatusChanged()
        }

        // --- Decision 1331: Removal failed ---

        fun noteRemoval(city: OverseasMap, failed: Boolean) {
            val changed = lock.withLock {
                if (failed) removalFailedSet.add(city) else removalFailedSet.remove(city)
            }
            if (changed) postStatusChanged()
        }

        fun noteRemoval(part: MapPackPart, failed: Boolean) {
            val changed = lock.withLock {
                if (failed) partRemovalFailedSet.add(part) else partRemovalFailedSet.remove(part)
            }
            if (changed) postStatusChanged()
        }

        fun removalFailed(city: OverseasMap): Boolean = lock.withLock { city in removalFailedSet }

        fun removalFailed(part: MapPackPart): Boolean = lock.withLock { part in partRemovalFailedSet }

        // --- Decision 1413: Damaged files & clean retry ---

        fun damagedFiles(city: OverseasMap): List<File> =
            lock.withLock { damaged[city.packFolder]?.toList() ?: emptyList() }

        fun damagedFiles(part: MapPackPart): List<File> =
            lock.withLock { damaged[part.folder]?.toList() ?: emptyList() }

        fun removeDamagedFiles(
            city: OverseasMap,
            within: List<File>,
            remove: (File) -> Unit = ::defaultRemoveFile,
        ): MapPackCleanup {
            val cleanup = removeDamaged(city.packFolder, within, remove)
            cleanup.note?.let { addToClue(city, it) }
            return cleanup
        }

        fun removeDamagedFiles(
            part: MapPackPart,
            within: List<File>,
            remove: (File) -> Unit = ::defaultRemoveFile,
        ): MapPackCleanup {
            val cleanup = removeDamaged(part.folder, within, remove)
            cleanup.note?.let { addToClue(part, it) }
            return cleanup
        }

        private fun removeDamaged(folder: String, within: List<File>, remove: (File) -> Unit): MapPackCleanup {
            val listed = lock.withLock { damaged[folder]?.toList() ?: emptyList() }
            val bases = within.map { base ->
                val p = resolvedCanonicalPath(base)
                if (p.endsWith("/")) p else "$p/"
            }
            val removedList = ArrayList<File>()
            val failedList = ArrayList<File>()
            val notOwnedList = ArrayList<File>()
            val seen = HashSet<String>()
            for (url in listed) {
                val resolvedPath = resolvedCanonicalPath(url)
                if (!seen.add(resolvedPath)) continue
                if (bases.none { resolvedPath.startsWith(it) }) {
                    notOwnedList.add(url)
                    continue
                }
                if (fileExists(url)) {
                    val threw = try {
                        remove(url)
                        false
                    } catch (_: Throwable) {
                        true
                    }
                    if (threw || fileExists(url)) {
                        failedList.add(url)
                        continue
                    }
                }
                removedList.add(url)
                fileCheck.forget(url)
            }
            lock.withLock {
                val left = failedList + notOwnedList
                if (left.isEmpty()) damaged.remove(folder) else damaged[folder] = left
            }
            return MapPackCleanup(removed = removedList, failed = failedList, notOwned = notOwnedList)
        }

        // --- Decision 1288: Trouble & Reinstall ---

        fun trouble(city: OverseasMap): Trouble? =
            failureText(status(city), way(city), clue(city))?.let(Trouble::fromFailure)

        fun trouble(part: MapPackPart): Trouble? =
            failureText(status(part), way(part), clue(part))?.let(Trouble::fromFailure)

        fun needsReinstall(cities: Set<OverseasMap> = OPEN_CITIES): Boolean {
            val failures = ArrayList<String>()
            for (city in OverseasMap.entries) {
                if (city !in cities) continue
                failureText(status(city), way(city), clue(city))?.let(failures::add)
                for (part in city.parts) {
                    failureText(status(part), way(part), clue(part))?.let(failures::add)
                }
            }
            return Trouble.needsReinstall(failures)
        }

        // --- Decision 1229: Per-part state ---

        fun isQueued(part: MapPackPart): Boolean = lock.withLock { part in partQueued }

        fun noteQueued(part: MapPackPart, isQueued: Boolean) {
            val changed = lock.withLock {
                if (isQueued) {
                    partStatuses[part] == MapPackStatus.Downloading && partQueued.add(part)
                } else {
                    partQueued.remove(part)
                }
            }
            if (changed) postStatusChanged()
        }

        fun status(part: MapPackPart): MapPackStatus =
            lock.withLock { partStatuses[part] ?: MapPackStatus.Bundled }

        fun note(part: MapPackPart, status: MapPackStatus) {
            val changed = lock.withLock {
                val moved = (partStatuses[part] ?: MapPackStatus.Bundled) != status
                partStatuses[part] = status
                if (status != MapPackStatus.Downloading) partPercents.remove(part)
                if (status != MapPackStatus.Downloading) partQueued.remove(part)
                if (status != MapPackStatus.Downloading && status != MapPackStatus.Earlier) {
                    partUpdateStillEarlierSet.remove(part)
                }
                if (status != MapPackStatus.Downloaded) refreshedParts.remove(part)
                if (status == MapPackStatus.Downloaded || status == MapPackStatus.Removed) {
                    fuseBlockedParts.remove(part)
                    partRefusalObservations.remove(part)
                }
                // Decision 2266: as for a city.
                if (status == MapPackStatus.Downloading || status == MapPackStatus.Downloaded || status == MapPackStatus.Removed) {
                    copyBudgetExceededParts.remove(part)
                    retryLimitReachedParts.remove(part)
                }
                moved
            }
            if (changed) postStatusChanged()
        }

        fun percent(part: MapPackPart): Int? = lock.withLock { partPercents[part] }

        fun noteProgress(part: MapPackPart, fraction: Double) {
            if (!fraction.isFinite()) return
            val pct = clampedPercent(fraction)
            val moved = lock.withLock {
                val ok = partStatuses[part] == MapPackStatus.Downloading && pct > (partPercents[part] ?: -1)
                if (ok) partPercents[part] = pct
                ok
            }
            if (moved) postProgressChanged()
        }

        fun restartProgress(part: MapPackPart) {
            val moved = lock.withLock { partPercents.remove(part) != null }
            if (moved) postProgressChanged()
        }

        fun clue(part: MapPackPart): String? = lock.withLock { partClues[part] }

        fun addToClue(part: MapPackPart, text: String) {
            lock.withLock {
                val existing = partClues[part]
                partClues[part] = if (existing != null) "$existing; $text" else text
            }
        }

        fun noteWay(part: MapPackPart, text: String?) {
            lock.withLock {
                if (text != null) partWays[part] = text else partWays.remove(part)
            }
        }

        fun way(part: MapPackPart): String? = lock.withLock { partWays[part] }

        fun updateStillEarlier(part: MapPackPart): Boolean =
            lock.withLock { part in partUpdateStillEarlierSet }

        fun noteUpdateStillEarlier(part: MapPackPart, stillEarlier: Boolean) {
            val changed = lock.withLock {
                if (stillEarlier) partUpdateStillEarlierSet.add(part) else partUpdateStillEarlierSet.remove(part)
            }
            if (changed) postStatusChanged()
        }

        fun setPartAsker(asker: ((MapPackPart) -> Unit)?) {
            lock.withLock { partAsker = asker }
        }

        fun ask(part: MapPackPart): Boolean {
            val fn = lock.withLock {
                val cityRemoved = statuses[part.city] == MapPackStatus.Removed
                if (!cityRemoved && (partStatuses[part] ?: MapPackStatus.Bundled).canBeAsked) partAsker else null
            } ?: return false
            fn(part)
            return true
        }

        // --- Wait / Report / Accessors ---

        fun waitForAnswers(cities: Set<OverseasMap>, timeoutSeconds: Double): Boolean {
            val timeoutNanos = if (timeoutSeconds <= 0.0 || !timeoutSeconds.isFinite()) {
                if (timeoutSeconds.isInfinite() && timeoutSeconds > 0.0) Long.MAX_VALUE else 0L
            } else {
                val scaled = timeoutSeconds * 1_000_000_000.0
                if (scaled >= Long.MAX_VALUE.toDouble()) Long.MAX_VALUE else scaled.toLong()
            }
            val startNanos = System.nanoTime()
            lock.withLock {
                fun waits(city: OverseasMap): Boolean =
                    (statuses[city] ?: MapPackStatus.Bundled).isWaiting && city !in absent

                while (cities.any(::waits)) {
                    if (timeoutNanos <= 0L) return !cities.any(::waits)
                    val remaining = if (timeoutNanos == Long.MAX_VALUE) {
                        Long.MAX_VALUE
                    } else {
                        timeoutNanos - (System.nanoTime() - startNanos)
                    }
                    if (remaining <= 0L) return !cities.any(::waits)
                    try {
                        condition.awaitNanos(remaining)
                    } catch (_: InterruptedException) {
                        Thread.currentThread().interrupt()
                        return !cities.any(::waits)
                    }
                }
                return true
            }
        }

        fun report(cities: Set<OverseasMap> = OPEN_CITIES): String? {
            val lines = OverseasMap.entries.filter { it in cities }.map { city ->
                val cityStatus = status(city)
                val sb = StringBuilder()
                sb.append(city.assetPackID).append(' ').append(cityStatus.reportText)
                if (cityStatus == MapPackStatus.Downloading && isQueued(city)) sb.append(" (queued)")
                if (removalFailed(city)) sb.append(" (removal did not all go)")
                when (cityStatus) {
                    is MapPackStatus.Refused, MapPackStatus.CopyPaused -> clue(city)?.let { sb.append(" (").append(it).append(')') }
                    MapPackStatus.Downloaded -> way(city)?.let { sb.append(" (").append(it).append(')') }
                    MapPackStatus.Earlier -> {
                        val w = way(city)
                        if (w != null) {
                            sb.append(" (").append(w).append(')')
                        } else if (updateStillEarlier(city)) {
                            sb.append(" (server still gave an earlier version after update)")
                        }
                    }
                    else -> Unit
                }
                if (city.supportsPartDownloads) {
                    val partNotes = city.parts.mapNotNull { part ->
                        val partStatus = status(part)
                        if (partStatus == MapPackStatus.Bundled || partStatus == MapPackStatus.NotAsked) return@mapNotNull null
                        val short = if (part.folder.startsWith("${city.packFolder}-")) {
                            part.folder.substring(city.packFolder.length + 1)
                        } else {
                            part.folder
                        }
                        val item = StringBuilder()
                        item.append(short).append(": ").append(partStatus.reportText)
                        if (partStatus == MapPackStatus.Downloading && isQueued(part)) item.append(" (queued)")
                        if (removalFailed(part)) item.append(" (removal failed)")
                        when (partStatus) {
                            is MapPackStatus.Refused, MapPackStatus.CopyPaused -> clue(part)?.let { item.append(" (").append(it).append(')') }
                            MapPackStatus.Downloaded -> way(part)?.let { item.append(" (").append(it).append(')') }
                            MapPackStatus.Earlier -> {
                                val w = way(part)
                                if (w != null) {
                                    item.append(" (").append(w).append(')')
                                } else if (updateStillEarlier(part)) {
                                    item.append(" (server still gave an earlier version after update)")
                                }
                            }
                            else -> Unit
                        }
                        item.toString()
                    }
                    if (partNotes.isNotEmpty()) {
                        sb.append(" [").append(partNotes.joinToString(", ")).append(']')
                    }
                }
                sb.toString()
            }
            return if (lines.isEmpty()) null else lines.joinToString("; ")
        }

        fun root(city: OverseasMap): File? = pack(city)?.root

        fun pack(city: OverseasMap): MapPack? = lock.withLock { packs[city] }

        fun check(city: OverseasMap, root: File, bundled: MapPack?): Refusal? {
            val expected = bundled?.fileBytes("pack", "json")
            val result = inspect(city, listOf(Locator { MapPack.place(it, root) }), expected, emptySet(), fileCheck)
            return if (result is InspectResult.Failure) result.refused.refusal else null
        }
    }

    /** Process-wide default [FileCheck] instance (`MapPackFileCheck`). */
    val defaultFileCheck: FileCheck = FileCheck()

    /** Process-wide default [Store] instance (`MapPackDownloads`). */
    val defaultStore: Store = Store(fileCheck = defaultFileCheck)

    // --- Top-level convenience forwarders matching `MapPackDownloads` static methods ---

    fun use(city: OverseasMap, root: File): Refusal? = defaultStore.use(city, root)

    fun use(city: OverseasMap, root: File, bundled: MapPack?): Refusal? = defaultStore.use(city, root, bundled)

    fun use(city: OverseasMap, locators: List<Locator>, bundled: MapPack?): Refusal? =
        defaultStore.use(city, locators, bundled)

    fun use(
        city: OverseasMap,
        locators: List<Locator>,
        expected: ByteArray?,
        removedParts: Set<String> = emptySet(),
    ): Refusal? = defaultStore.use(city, locators, expected, removedParts)

    fun usePart(part: MapPackPart, locators: List<Locator>, expected: ByteArray?): Refusal? =
        defaultStore.usePart(part, locators, expected)

    fun usePart(part: MapPackPart, root: File, expected: ByteArray?): Refusal? =
        defaultStore.usePart(part, root, expected)

    fun forget(city: OverseasMap) = defaultStore.forget(city)

    fun forgetBase(city: OverseasMap) = defaultStore.forgetBase(city)

    fun forget(part: MapPackPart) = defaultStore.forget(part)

    fun noteWay(city: OverseasMap, text: String?) = defaultStore.noteWay(city, text)

    fun way(city: OverseasMap): String? = defaultStore.way(city)

    val changes: Int get() = defaultStore.changes

    fun changeCount(city: OverseasMap): Int = defaultStore.changeCount(city)

    fun noteRead() = defaultStore.noteRead()

    val hasUnread: Boolean get() = defaultStore.hasUnread

    fun clue(city: OverseasMap): String? = defaultStore.clue(city)

    fun addToClue(city: OverseasMap, text: String) = defaultStore.addToClue(city, text)

    fun status(city: OverseasMap): MapPackStatus = defaultStore.status(city)

    fun note(city: OverseasMap, status: MapPackStatus) = defaultStore.note(city, status)

    fun updateStillEarlier(city: OverseasMap): Boolean = defaultStore.updateStillEarlier(city)

    fun noteUpdateStillEarlier(city: OverseasMap, stillEarlier: Boolean) =
        defaultStore.noteUpdateStillEarlier(city, stillEarlier)

    fun noteAbsent(city: OverseasMap) = defaultStore.noteAbsent(city)

    fun percent(city: OverseasMap): Int? = defaultStore.percent(city)

    fun noteProgress(city: OverseasMap, fraction: Double) = defaultStore.noteProgress(city, fraction)

    fun restartProgress(city: OverseasMap) = defaultStore.restartProgress(city)

    fun setAsker(asker: ((OverseasMap) -> Unit)?) = defaultStore.setAsker(asker)

    fun ask(city: OverseasMap): Boolean = defaultStore.ask(city)

    fun isQueued(city: OverseasMap): Boolean = defaultStore.isQueued(city)

    fun noteQueued(city: OverseasMap, queued: Boolean) = defaultStore.noteQueued(city, queued)

    fun isQueued(part: MapPackPart): Boolean = defaultStore.isQueued(part)

    fun noteQueued(part: MapPackPart, queued: Boolean) = defaultStore.noteQueued(part, queued)

    fun noteUnreadable(city: OverseasMap) = defaultStore.noteUnreadable(city)

    fun refusalObservation(city: OverseasMap): RefusalObservation? = defaultStore.refusalObservation(city)

    fun refusalObservation(part: MapPackPart): RefusalObservation? = defaultStore.refusalObservation(part)

    fun wasRefreshed(city: OverseasMap): Boolean = defaultStore.wasRefreshed(city)

    fun noteRefreshed(city: OverseasMap, refreshed: Boolean) = defaultStore.noteRefreshed(city, refreshed)

    fun wasRefreshed(part: MapPackPart): Boolean = defaultStore.wasRefreshed(part)

    fun noteRefreshed(part: MapPackPart, refreshed: Boolean) = defaultStore.noteRefreshed(part, refreshed)

    fun isFuseBlocked(city: OverseasMap): Boolean = defaultStore.isFuseBlocked(city)

    fun noteFuseBlocked(city: OverseasMap, blocked: Boolean) = defaultStore.noteFuseBlocked(city, blocked)

    fun isFuseBlocked(part: MapPackPart): Boolean = defaultStore.isFuseBlocked(part)

    fun noteFuseBlocked(part: MapPackPart, blocked: Boolean) = defaultStore.noteFuseBlocked(part, blocked)

    fun isCopyBudgetExceeded(city: OverseasMap): Boolean = defaultStore.isCopyBudgetExceeded(city)

    fun noteCopyBudgetExceeded(city: OverseasMap, exceeded: Boolean) =
        defaultStore.noteCopyBudgetExceeded(city, exceeded)

    fun isCopyBudgetExceeded(part: MapPackPart): Boolean = defaultStore.isCopyBudgetExceeded(part)

    fun noteCopyBudgetExceeded(part: MapPackPart, exceeded: Boolean) =
        defaultStore.noteCopyBudgetExceeded(part, exceeded)

    fun isRetryLimitReached(city: OverseasMap): Boolean = defaultStore.isRetryLimitReached(city)

    fun noteRetryLimitReached(city: OverseasMap, reached: Boolean) =
        defaultStore.noteRetryLimitReached(city, reached)

    fun isRetryLimitReached(part: MapPackPart): Boolean = defaultStore.isRetryLimitReached(part)

    fun noteRetryLimitReached(part: MapPackPart, reached: Boolean) =
        defaultStore.noteRetryLimitReached(part, reached)

    fun noteRemoval(city: OverseasMap, failed: Boolean) = defaultStore.noteRemoval(city, failed)

    fun noteRemoval(part: MapPackPart, failed: Boolean) = defaultStore.noteRemoval(part, failed)

    fun removalFailed(city: OverseasMap): Boolean = defaultStore.removalFailed(city)

    fun removalFailed(part: MapPackPart): Boolean = defaultStore.removalFailed(part)

    fun damagedFiles(city: OverseasMap): List<File> = defaultStore.damagedFiles(city)

    fun damagedFiles(part: MapPackPart): List<File> = defaultStore.damagedFiles(part)

    fun removeDamagedFiles(
        city: OverseasMap,
        within: List<File>,
        remove: (File) -> Unit = ::defaultRemoveFile,
    ): MapPackCleanup = defaultStore.removeDamagedFiles(city, within, remove)

    fun removeDamagedFiles(
        part: MapPackPart,
        within: List<File>,
        remove: (File) -> Unit = ::defaultRemoveFile,
    ): MapPackCleanup = defaultStore.removeDamagedFiles(part, within, remove)

    fun trouble(city: OverseasMap): Trouble? = defaultStore.trouble(city)

    fun trouble(part: MapPackPart): Trouble? = defaultStore.trouble(part)

    fun needsReinstall(cities: Set<OverseasMap> = OPEN_CITIES): Boolean = defaultStore.needsReinstall(cities)

    fun status(part: MapPackPart): MapPackStatus = defaultStore.status(part)

    fun note(part: MapPackPart, status: MapPackStatus) = defaultStore.note(part, status)

    fun percent(part: MapPackPart): Int? = defaultStore.percent(part)

    fun noteProgress(part: MapPackPart, fraction: Double) = defaultStore.noteProgress(part, fraction)

    fun restartProgress(part: MapPackPart) = defaultStore.restartProgress(part)

    fun clue(part: MapPackPart): String? = defaultStore.clue(part)

    fun addToClue(part: MapPackPart, text: String) = defaultStore.addToClue(part, text)

    fun noteWay(part: MapPackPart, text: String?) = defaultStore.noteWay(part, text)

    fun way(part: MapPackPart): String? = defaultStore.way(part)

    fun updateStillEarlier(part: MapPackPart): Boolean = defaultStore.updateStillEarlier(part)

    fun noteUpdateStillEarlier(part: MapPackPart, stillEarlier: Boolean) =
        defaultStore.noteUpdateStillEarlier(part, stillEarlier)

    fun setPartAsker(asker: ((MapPackPart) -> Unit)?) = defaultStore.setPartAsker(asker)

    fun ask(part: MapPackPart): Boolean = defaultStore.ask(part)

    fun waitForAnswers(cities: Set<OverseasMap>, timeoutSeconds: Double): Boolean =
        defaultStore.waitForAnswers(cities, timeoutSeconds)

    fun report(cities: Set<OverseasMap> = OPEN_CITIES): String? = defaultStore.report(cities)

    fun root(city: OverseasMap): File? = defaultStore.root(city)

    fun pack(city: OverseasMap): MapPack? = defaultStore.pack(city)

    fun check(city: OverseasMap, root: File, bundled: MapPack?): Refusal? =
        defaultStore.check(city, root, bundled)

    // --- Pure static helpers on MapPackDownloads ---

    /**
     * Decision 1451: whether [newPack] (with [manifest]) reads identically to [old]
     * (taken earlier with [takenManifest]). An unreadable (`null`) manifest is never the same.
     */
    fun readsTheSame(
        old: MapPack?,
        takenManifest: ByteArray?,
        newPack: MapPack,
        manifest: ByteArray?,
    ): Boolean {
        if (old == null || takenManifest == null || manifest == null) return false
        return old.root == newPack.root &&
            old.locatedFiles == newPack.locatedFiles &&
            old.activeParts == newPack.activeParts &&
            takenManifest.contentEquals(manifest)
    }

    /**
     * Decision 1331: whether a part's file of [bytes] (listed at [listed] bytes)
     * may be an earlier version rather than a truncated download: at least half the listed size.
     */
    fun mayBeEarlierVersion(bytes: Long, listed: Long): Boolean {
        if (bytes <= 0L) return false
        if (bytes > Long.MAX_VALUE / 2L) return true
        return bytes * 2L >= listed
    }

    /**
     * DEBUG-150: every regular file under [folder] whose standardized path contains a
     * `MapPacks` segment, keyed from there (`MapPacks/hongkong/pack.json`), keeping the
     * newest modification date when duplicates exist. Inspects at most [limit] entries.
     */
    fun mapPackFiles(under: File, limit: Int = DEFAULT_SCAN_LIMIT): Map<String, File> {
        val start = under.toPath()
        if (!Files.exists(start) || !Files.isDirectory(start)) return emptyMap()
        val found = LinkedHashMap<String, Pair<File, FileTime>>()
        var seen = 0
        try {
            Files.walkFileTree(
                start,
                object : SimpleFileVisitor<Path>() {
                    override fun preVisitDirectory(dir: Path, attrs: BasicFileAttributes): FileVisitResult {
                        if (dir == start) return FileVisitResult.CONTINUE
                        seen += 1
                        if (seen > limit) return FileVisitResult.TERMINATE
                        return FileVisitResult.CONTINUE
                    }

                    override fun visitFile(file: Path, attrs: BasicFileAttributes): FileVisitResult {
                        seen += 1
                        if (seen > limit) return FileVisitResult.TERMINATE
                        if (!attrs.isRegularFile) return FileVisitResult.CONTINUE
                        val parts = standardizedPathComponents(file.toFile())
                        val at = parts.lastIndexOf("MapPacks")
                        if (at < 0 || at >= parts.lastIndex) return FileVisitResult.CONTINUE
                        val key = parts.subList(at, parts.size).joinToString("/")
                        val mtime = attrs.lastModifiedTime()
                        val held = found[key]
                        if (held != null && held.second >= mtime) return FileVisitResult.CONTINUE
                        found[key] = file.toFile() to mtime
                        return FileVisitResult.CONTINUE
                    }

                    override fun visitFileFailed(file: Path, exc: IOException): FileVisitResult {
                        if (file == start) return FileVisitResult.TERMINATE
                        seen += 1
                        if (seen > limit) return FileVisitResult.TERMINATE
                        return FileVisitResult.CONTINUE
                    }
                },
            )
        } catch (_: IOException) {
            return emptyMap()
        }
        return found.mapValues { it.value.first }
    }

    /** DEBUG-150: summarizes [mapPackFiles] for a problem report. */
    fun describeMapPackFiles(files: Map<String, File>): String {
        if (files.isEmpty()) return "no MapPacks files in the shared folder"
        val folders = files.keys
            .mapNotNull { key ->
                val segments = key.split('/').filter { it.isNotEmpty() }
                segments.getOrNull(1)
            }
            .toSet()
            .sortedWith(::swiftStringCompare)
        return "${files.size} MapPacks files in the shared folder (${folders.joinToString(", ")})"
    }

    /** Decision 1118: total size listed in [manifest] in megabytes (1,000,000 B), at least 1. */
    fun megabytes(manifest: ByteArray): Int? {
        val decoded = parseManifest(manifest) ?: return null
        val bytes = decoded.files.values.fold(0L) { sum, entry -> sum + entry.bytes }
        return max(1, ((bytes + 500_000L) / 1_000_000L).toInt())
    }

    /** Decision 1229: base pack size (entries without `/`) in MB, at least 1; `null` if invalid or empty. */
    fun baseMegabytes(manifest: ByteArray): Int? {
        val decoded = parseManifest(manifest) ?: return null
        val base = decoded.files.filterKeys { '/' !in it }
        if (base.isEmpty()) return null
        val bytes = base.values.fold(0L) { sum, entry -> sum + entry.bytes }
        return max(1, ((bytes + 500_000L) / 1_000_000L).toInt())
    }

    /** Decision 1229: optional part [folder] size in MB, at least 1; `null` if invalid or absent. */
    fun partMegabytes(folder: String, manifest: ByteArray): Int? {
        val decoded = parseManifest(manifest) ?: return null
        val prefix = "$folder/"
        val partFiles = decoded.files.filterKeys { it.startsWith(prefix) }
        if (partFiles.isEmpty()) return null
        val bytes = partFiles.values.fold(0L) { sum, entry -> sum + entry.bytes }
        return max(1, ((bytes + 500_000L) / 1_000_000L).toInt())
    }

    /** Decision 1229: listed byte sizes in [manifest], or empty map if unreadable. */
    fun listedFileSizes(manifest: ByteArray): Map<String, Long> {
        val decoded = parseManifest(manifest) ?: return emptyMap()
        return decoded.files.mapValues { it.value.bytes }
    }

    /** Decision 1812 (F4): total listed bytes of base files (no `/`) in [manifest]; `0` if unreadable. */
    fun baseBytes(manifest: ByteArray): Long {
        val decoded = parseManifest(manifest) ?: return 0L
        return decoded.files.entries.fold(0L) { sum, (name, entry) ->
            if ('/' in name) sum else sum + entry.bytes
        }
    }

    /** Decision 1812 (F4): total listed bytes of optional part [folder] in [manifest]; `0` if unreadable or absent. */
    fun partBytes(folder: String, manifest: ByteArray): Long {
        val decoded = parseManifest(manifest) ?: return 0L
        val prefix = "$folder/"
        return decoded.files.entries.fold(0L) { sum, (name, entry) ->
            if (name.startsWith(prefix)) sum + entry.bytes else sum
        }
    }

    // endregion

    // region MapPackChoices

    /**
     * MAP-PACK-MANAGE / Decision 1118 / 1229 / 1288 / 1331 / 1812:
     * player map-pack preferences, launch step, Settings offers, buttons,
     * notes, and confirmations (`MapPackChoices`).
     */
    object Choices {
        const val KEY: String = "mapPacks.removed"
        const val WANTED_KEY: String = "mapPacks.wanted"
        const val REMOVED_PARTS_KEY: String = "mapPacks.removedParts"
        const val WANTED_PARTS_KEY: String = "mapPacks.wantedParts"

        /** MAP-PACK-UPDATE: consecutive automatic retries while reading an earlier pack. */
        const val TRIES_WHILE_EARLIER: Int = 6

        /** MAP-PACK-UPDATE: minimum seconds between foreground version rechecks. */
        const val LOOK_AGAIN_SECONDS: Double = 600.0

        /** Persistence seam mirroring `UserDefaults` string-array storage. */
        interface Defaults {
            fun stringArray(forKey: String): List<String>?
            fun setStringArray(values: List<String>, forKey: String)
        }

        /** Pure in-memory [Defaults] implementation. */
        class InMemoryDefaults : Defaults {
            private val values = HashMap<String, List<String>>()

            override fun stringArray(forKey: String): List<String>? = values[forKey]?.toList()

            override fun setStringArray(values: List<String>, forKey: String) {
                this.values[forKey] = values.toList()
            }
        }

        fun removed(defaults: Defaults): Set<OverseasMap> =
            (defaults.stringArray(KEY) ?: emptyList()).mapNotNull(OverseasMap::fromRawValue).toSet()

        fun setRemoved(city: OverseasMap, removed: Boolean, defaults: Defaults) {
            val cities = HashSet(removed(defaults))
            if (removed) cities.add(city) else cities.remove(city)
            defaults.setStringArray(cities.map { it.rawValue }.sortedWith(::swiftStringCompare), KEY)
        }

        fun wanted(defaults: Defaults): Set<OverseasMap> =
            (defaults.stringArray(WANTED_KEY) ?: emptyList()).mapNotNull(OverseasMap::fromRawValue).toSet()

        fun setWanted(city: OverseasMap, wanted: Boolean, defaults: Defaults) {
            val cities = HashSet(wanted(defaults))
            if (wanted) cities.add(city) else cities.remove(city)
            defaults.setStringArray(cities.map { it.rawValue }.sortedWith(::swiftStringCompare), WANTED_KEY)
        }

        fun removedParts(defaults: Defaults): Set<String> =
            (defaults.stringArray(REMOVED_PARTS_KEY) ?: emptyList()).toSet()

        fun setPartRemoved(folder: String, removed: Boolean, defaults: Defaults) {
            val folders = HashSet(removedParts(defaults))
            if (removed) folders.add(folder) else folders.remove(folder)
            defaults.setStringArray(folders.sortedWith(::swiftStringCompare), REMOVED_PARTS_KEY)
        }

        fun setRemoved(part: MapPackPart, removed: Boolean, defaults: Defaults) {
            setPartRemoved(part.folder, removed, defaults)
        }

        fun wantedParts(defaults: Defaults): Set<String> =
            (defaults.stringArray(WANTED_PARTS_KEY) ?: emptyList()).toSet()

        fun setPartWanted(folder: String, wanted: Boolean, defaults: Defaults) {
            val folders = HashSet(wantedParts(defaults))
            if (wanted) folders.add(folder) else folders.remove(folder)
            defaults.setStringArray(folders.sortedWith(::swiftStringCompare), WANTED_PARTS_KEY)
        }

        fun setWanted(part: MapPackPart, wanted: Boolean, defaults: Defaults) {
            setPartWanted(part.folder, wanted, defaults)
        }

        /** Decision 1118: launch action for an on-demand city map pack. */
        enum class LaunchStep {
            READ,
            FETCH,
            WAIT,
        }

        fun launchStep(refusal: Refusal?, wanted: Boolean, onDevice: Boolean): LaunchStep {
            if (refusal == null) return LaunchStep.READ
            if (wanted || onDevice) return LaunchStep.FETCH
            return if (refusal == Refusal.NoManifest) LaunchStep.WAIT else LaunchStep.FETCH
        }

        /** What the Settings row offers for a city or prefecture pack. */
        enum class Offer {
            NONE,
            REMOVE,
            IN_USE,
            DOWNLOAD,
            GET,
            UPDATE,
            CANCEL,
            RETRY,
        }

        @Suppress("UNUSED_PARAMETER")
        fun offer(
            city: OverseasMap,
            status: MapPackStatus,
            carried: Boolean,
            playing: Boolean,
            queued: Boolean = false,
        ): Offer {
            if (carried) return Offer.NONE
            return when (status) {
                MapPackStatus.Downloaded -> if (playing) Offer.IN_USE else Offer.REMOVE
                MapPackStatus.Earlier -> Offer.UPDATE
                MapPackStatus.Downloading -> if (city.downloadsOnDemand) Offer.CANCEL else Offer.NONE
                is MapPackStatus.Failed -> if (Trouble.fromFailure(status.error) != null) Offer.RETRY else Offer.DOWNLOAD
                MapPackStatus.CopyPaused -> Offer.RETRY
                MapPackStatus.Removed, is MapPackStatus.Refused -> Offer.DOWNLOAD
                MapPackStatus.NotAsked -> Offer.GET
                MapPackStatus.Bundled -> Offer.NONE
            }
        }

        @Suppress("UNUSED_PARAMETER")
        fun offer(
            part: MapPackPart,
            status: MapPackStatus,
            carried: Boolean,
            playing: Boolean,
            queued: Boolean = false,
        ): Offer {
            if (!carried && status == MapPackStatus.Downloading) return Offer.CANCEL
            return offer(part.city, status = status, carried = carried, playing = playing)
        }

        fun buttonTitle(offer: Offer, language: AdvisorLanguage): String? = when (offer) {
            Offer.NONE -> null
            Offer.REMOVE, Offer.IN_USE -> language.pick("Remove Map Data", "刪除地圖資料", "地図データを削除")
            Offer.DOWNLOAD -> language.pick("Download Again", "重新下載", "再ダウンロード")
            Offer.GET -> language.pick("Download", "下載", "ダウンロード")
            Offer.UPDATE -> language.pick("Update", "更新", "更新")
            Offer.CANCEL -> language.pick("Cancel Download", "取消下載", "ダウンロードをキャンセル")
            Offer.RETRY -> language.pick("Try Again", "再試一次", "再試行")
        }

        fun updatedReopenNote(language: AdvisorLanguage): String = language.pick(
            "Updated. Reopen the game if the map does not refresh.",
            "已更新；若未立即生效，重新開啟遊戲即可完整套用。",
            "更新しました。地図が反映されない場合はゲームを再起動してください。",
        )

        @Suppress("UNUSED_PARAMETER")
        fun note(
            offer: Offer,
            city: OverseasMap,
            language: AdvisorLanguage,
            megabytes: Int? = null,
            updateStillEarlier: Boolean = false,
            queued: Boolean = true,
            refreshed: Boolean = false,
        ): String? = when (offer) {
            Offer.IN_USE -> language.pick(
                "Close the game on this map to remove it.",
                "要先離開這張地圖上的遊戲才能刪除。",
                "削除するには、この地図のゲームを閉じてください。",
            )
            Offer.REMOVE -> if (refreshed) updatedReopenNote(language) else null
            Offer.GET -> if (megabytes == null) {
                language.pick(
                    "It also downloads when its flights open or you pick this map for a new game.",
                    "開航或在新遊戲選這張地圖時也會自動下載。",
                    "就航したとき、または新しいゲームでこの地図を選んだときにも自動でダウンロードします。",
                )
            } else {
                language.pick(
                    "About $megabytes MB. It also downloads when its flights open or you pick this map for a new game.",
                    "約 $megabytes MB。開航或在新遊戲選這張地圖時也會自動下載。",
                    "約$megabytes MB。就航したとき、または新しいゲームでこの地図を選んだときにも自動でダウンロードします。",
                )
            }
            Offer.UPDATE -> if (updateStillEarlier) {
                language.pick(
                    "The server is still offering the previous version. The new one may still be processing or in review; please try again later.",
                    "伺服器目前仍提供舊版，新版可能仍在處理或審核中，請稍後再試。",
                    "サーバーからはまだ旧バージョンが配信されています。新しいバージョンは処理中または審査中の可能性があります。しばらくしてからもう一度お試しください。",
                )
            } else {
                language.pick(
                    "A newer version of this map is out. Tap Update to download it.",
                    "這張地圖有新版，按「更新」下載。",
                    "この地図の新しいバージョンがあります。「更新」をタップしてダウンロードしてください。",
                )
            }
            Offer.CANCEL -> if (queued) queuedNote(language) else null
            Offer.NONE, Offer.DOWNLOAD, Offer.RETRY -> null
        }

        @Suppress("UNUSED_PARAMETER")
        fun note(
            offer: Offer,
            part: MapPackPart,
            language: AdvisorLanguage,
            megabytes: Int? = null,
            updateStillEarlier: Boolean = false,
            queued: Boolean = true,
            refreshed: Boolean = false,
        ): String? = when (offer) {
            Offer.IN_USE -> language.pick(
                "Close the game on this map to remove it.",
                "要先離開這張地圖上的遊戲才能刪除。",
                "削除するには、この地図のゲームを閉じてください。",
            )
            Offer.REMOVE -> if (refreshed) updatedReopenNote(language) else null
            Offer.GET -> if (megabytes == null) {
                language.pick(
                    "Downloads automatically when you start or expand into this prefecture.",
                    "在這個縣開局或擴建進入時會自動下載。",
                    "この県から始めるか、拡張して入ると自動でダウンロードします。",
                )
            } else {
                language.pick(
                    "About $megabytes MB. Downloads automatically when you start or expand into this prefecture.",
                    "約 $megabytes MB。在這個縣開局或擴建進入時會自動下載。",
                    "約$megabytes MB。この県から始めるか、拡張して入ると自動でダウンロードします。",
                )
            }
            Offer.UPDATE -> if (updateStillEarlier) {
                language.pick(
                    "The server is still offering the previous version. The new one may still be processing or in review; please try again later.",
                    "伺服器目前仍提供舊版，新版可能仍在處理或審核中，請稍後再試。",
                    "サーバーからはまだ旧バージョンが配信されています。新しいバージョンは処理中または審査中の可能性があります。しばらくしてからもう一度お試しください。",
                )
            } else {
                language.pick(
                    "A newer version of this prefecture pack is out. Tap Update to download it.",
                    "這個縣的地圖包有新版，按「更新」下載。",
                    "この県の地図パックの新しいバージョンがあります。「更新」をタップしてダウンロードしてください。",
                )
            }
            Offer.CANCEL -> if (queued) queuedNote(language) else null
            Offer.NONE, Offer.DOWNLOAD, Offer.RETRY -> null
        }

        /**
         * Decision 2266: why [city]'s row says the rest waits until tomorrow, if it does:
         * today's copy budget is used up, or its download was fetched whole as often as a day allows.
         */
        fun pauseNote(
            city: OverseasMap,
            status: MapPackStatus,
            language: AdvisorLanguage,
            store: Store = defaultStore,
        ): String? = pauseNote(status, store.isCopyBudgetExceeded(city), store.isRetryLimitReached(city), language)

        /** Decision 2266: [pauseNote] of a prefecture's row. */
        fun pauseNote(
            part: MapPackPart,
            status: MapPackStatus,
            language: AdvisorLanguage,
            store: Store = defaultStore,
        ): String? = pauseNote(status, store.isCopyBudgetExceeded(part), store.isRetryLimitReached(part), language)

        /** Never beside a download under way: "Downloading" and "try again tomorrow" stood on one row. */
        fun pauseNote(
            status: MapPackStatus,
            copyBudgetExceeded: Boolean,
            retryLimitReached: Boolean,
            language: AdvisorLanguage,
        ): String? = when {
            status == MapPackStatus.Downloading -> null
            status == MapPackStatus.CopyPaused || copyBudgetExceeded -> MapPackCopyBudget.dailyCopyLimitNote(language)
            retryLimitReached -> MapPackCopyBudget.exhaustedNote(language)
            else -> null
        }

        fun removalFailedNote(city: OverseasMap, language: AdvisorLanguage): String =
            removalFailedNoteNamed(city.pickerName(language), language)

        fun removalFailedNote(part: MapPackPart, language: AdvisorLanguage): String =
            removalFailedNoteNamed(part.city.partTitle(part.folder, language), language)

        private fun removalFailedNoteNamed(name: String, language: AdvisorLanguage): String = language.pick(
            "Some of the map of $name could not be removed. Try again later.",
            "${name}的地圖有一部分沒刪掉，請稍後再試。",
            "${name}の地図の一部を削除できませんでした。しばらくしてからもう一度お試しください。",
        )

        fun queuedNote(language: AdvisorLanguage): String = language.pick(
            "Starts once the map downloading now has finished.",
            "等目前這張地圖下載完就會開始。",
            "いまダウンロード中の地図が終わると始まります。",
        )

        /**
         * MAP-PACK-UPDATE: whether the app, returning to foreground at [nowSeconds],
         * checks again for a newer version of a pack with [status] (decision 2266: or one
         * that waits for the copy budget, which may have started over; last checked at
         * [lastLookSeconds], or `null` if not checked yet in this launch).
         */
        fun looksAgain(status: MapPackStatus, lastLookSeconds: Double?, nowSeconds: Double): Boolean {
            if (status != MapPackStatus.Earlier && status != MapPackStatus.CopyPaused) return false
            if (lastLookSeconds == null) return true
            return (nowSeconds - lastLookSeconds) >= LOOK_AGAIN_SECONDS
        }

        fun confirmation(city: OverseasMap, language: AdvisorLanguage): String {
            val name = city.pickerName(language)
            return language.pick(
                "Remove the map of $name from this device? Your saves on it are kept and open again once you download it.",
                "要從這台裝置刪除${name}的地圖嗎？這張地圖上的存檔會留著，重新下載後就能再開。",
                "${name}の地図をこの端末から削除しますか？この地図のセーブデータは残り、再ダウンロードすると開けます。",
            )
        }

        fun confirmation(part: MapPackPart, language: AdvisorLanguage): String {
            val name = part.city.partTitle(part.folder, language)
            return language.pick(
                "Remove the map data for $name from this device? Un-downloaded prefectures still play on bare terrain and can be downloaded again anytime.",
                "要從這台裝置刪除「$name」的地圖資料嗎？未下載的縣仍會顯示基本地形，隨時都能重新下載。",
                "${name}の地図データをこの端末から削除しますか？未ダウンロードの県は基本地形のまま遊べ、いつでも再ダウンロードできます。",
            )
        }

        fun downloadAllPartsTitle(language: AdvisorLanguage): String =
            language.pick("Download All Prefectures", "下載全部縣市", "すべての県をダウンロード")

        fun removeAllPartsTitle(language: AdvisorLanguage): String =
            language.pick("Remove Optional Prefectures", "刪除選用縣市", "追加の県パックを削除")

        fun removeAllPartsConfirmation(city: OverseasMap, language: AdvisorLanguage): String {
            val name = city.pickerName(language)
            return language.pick(
                "Remove all optional prefecture packs of $name? The base map stays on this device, and any prefecture can be downloaded again anytime.",
                "要刪除${name}所有選用縣市的地圖包嗎？基礎地圖會留著，各縣隨時都能重新下載。",
                "${name}の追加の県別地図パックをすべて削除しますか？基本地図はこの端末に残り、各県はいつでも再ダウンロードできます。",
            )
        }

        fun prefecturePacksTitle(downloaded: Int, total: Int, language: AdvisorLanguage): String =
            language.pick("Prefecture Packs ($downloaded/$total)", "各縣地圖包（$downloaded/$total）", "各県の地図パック（$downloaded/$total）")
    }

    // endregion

    // region Internal Inspection, Manifest & Helpers

    private data class ManifestEntry(val bytes: Long)

    private data class Manifest(
        val id: String,
        val files: Map<String, ManifestEntry>,
    )

    private data class DamagedEntry(
        val name: String,
        val url: File,
        val problem: String,
    )

    private data class Refused(
        val refusal: Refusal,
        val clue: String,
        val damaged: List<File> = emptyList(),
        val observation: RefusalObservation,
    )

    private data class Inspected(
        val pack: MapPack,
        val manifest: Manifest,
        val verifiedParts: Map<String, Map<String, File>>,
        val damaged: Map<String, List<File>>,
    )

    private sealed class InspectResult {
        data class Success(val inspected: Inspected) : InspectResult()
        data class Failure(val refused: Refused) : InspectResult()
    }

    private fun damageClue(damaged: List<DamagedEntry>, count: Int, folder: String): String {
        val named = damaged.take(3).map { "${it.name} at ${shortened(it.url)}: ${it.problem}" }
        val more = if (damaged.size > 3) " (and ${damaged.size - 3} more)" else ""
        return "damaged: ${named.joinToString("; ")}$more; $count files listed for $folder"
    }

    private fun inspect(
        city: OverseasMap,
        locators: List<Locator>,
        expected: ByteArray?,
        removedParts: Set<String>,
        fileCheck: FileCheck,
    ): InspectResult {
        data class Candidate(
            val index: Int,
            val url: File,
            val data: ByteArray,
            val manifest: Manifest,
        )

        var matched: Candidate? = null
        val candidates = ArrayList<Candidate>()
        val staleLocators = HashSet<Int>()
        val triedManifestUrls = ArrayList<File>()
        for ((index, locator) in locators.withIndex()) {
            val url = locator.locate("pack.json") ?: continue
            triedManifestUrls.add(url)
            val read = readFileBytes(url)
            val manifest = read?.let(::parseManifest)
            if (read == null || manifest == null) {
                if (expected != null) staleLocators.add(index)
                continue
            }
            val candidate = Candidate(index, url, read, manifest)
            if (expected != null) {
                if (read.contentEquals(expected) && manifest.id == city.packFolder) {
                    matched = candidate
                    break
                }
                staleLocators.add(index)
                candidates.add(candidate)
            } else {
                matched = candidate
                break
            }
        }
        val chosen = matched
            ?: candidates.firstOrNull { it.manifest.id == city.packFolder }
            ?: candidates.firstOrNull()
        if (chosen == null) {
            val tried = triedManifestUrls.map(::shortened)
            return InspectResult.Failure(
                Refused(
                    refusal = Refusal.NoManifest,
                    clue = "pack.json looked for at ${if (tried.isEmpty()) "nowhere" else tried.joinToString(", ")}",
                    observation = RefusalObservation(Refusal.NoManifest, manifestMatchedBundled = false),
                ),
            )
        }
        val root = deletingLastPathComponent(chosen.url)
        if (chosen.manifest.id != city.packFolder) {
            return InspectResult.Failure(
                Refused(
                    refusal = Refusal.OtherCity(chosen.manifest.id),
                    clue = "pack.json in ${describe(root)}",
                    observation = RefusalObservation(
                        Refusal.OtherCity(chosen.manifest.id),
                        manifestMatchedBundled = false,
                    ),
                ),
            )
        }
        val manifestMatchedBundled = matched != null && expected != null
        val rotated = ArrayList<Int>(locators.size)
        for (i in chosen.index until locators.size) rotated.add(i)
        for (i in 0 until chosen.index) rotated.add(i)
        val searchOrder = if (manifestMatchedBundled) rotated.filter { it !in staleLocators } else rotated

        val sortedEntries = chosen.manifest.files.entries.sortedWith { a, b -> swiftStringCompare(a.key, b.key) }
        val baseEntries = sortedEntries.filter { '/' !in it.key }
        val partGroups = LinkedHashMap<String, MutableList<Map.Entry<String, ManifestEntry>>>()
        for (entry in sortedEntries) {
            if ('/' !in entry.key) continue
            val folder = entry.key.substringBefore('/')
            partGroups.getOrPut(folder) { ArrayList() }.add(entry)
        }

        val files = LinkedHashMap<String, File>()
        val byLocator = IntArray(locators.size)
        var missing: String? = null
        var missingActualBytes: Long? = null
        val damagedList = ArrayList<DamagedEntry>()
        var damagedName: String? = null
        for ((name, entry) in baseEntries) {
            var hit: Pair<Int, File>? = null
            var sawDamaged = false
            var firstWrongSize: Long? = null
            for (index in searchOrder) {
                val url = locators[index].locate(name) ?: continue
                val fileSize = fileSizeBytes(url)
                if (fileSize != entry.bytes) {
                    if (fileSize != null && fileSize > 0L && firstWrongSize == null) {
                        firstWrongSize = fileSize
                    }
                    continue
                }
                val problem = fileCheck.problem(name, url)
                if (problem != null) {
                    damagedList.add(DamagedEntry(name, url, problem))
                    sawDamaged = true
                    continue
                }
                hit = index to url
                break
            }
            if (hit == null) {
                if (sawDamaged) {
                    if (damagedName == null) damagedName = name
                } else if (missing == null) {
                    missing = name
                    missingActualBytes = firstWrongSize
                }
                continue
            }
            byLocator[hit.first] += 1
            if (hit.second != MapPack.place(name, root)) {
                files[name] = hit.second
            }
        }
        if (missing != null) {
            val foundCount = byLocator.sum()
            val split = if (locators.size > 1) " (${byLocator.joinToString(", ")} by locator)" else ""
            val tried = searchOrder.mapNotNull { locators[it].locate(missing) }.map { url ->
                val bytesText = fileSizeBytes(url)?.let { "$it B" } ?: "absent"
                "${shortened(url)} $bytesText"
            }
            val listedBytes = chosen.manifest.files[missing]?.bytes
            return InspectResult.Failure(
                Refused(
                    refusal = Refusal.Incomplete(missing),
                    clue = "found $foundCount of ${baseEntries.size} files$split; pack.json in ${describe(root)}; " +
                        "$missing listed ${listedBytes ?: 0L} B, at ${if (tried.isEmpty()) "nowhere" else tried.joinToString(", ")}",
                    damaged = damagedList.map { it.url },
                    observation = RefusalObservation(
                        refusal = Refusal.Incomplete(missing),
                        manifestMatchedBundled = manifestMatchedBundled,
                        fileName = missing,
                        listedBytes = listedBytes,
                        actualBytes = missingActualBytes,
                    ),
                ),
            )
        }
        if (damagedName != null) {
            val listedBytes = chosen.manifest.files[damagedName]?.bytes
            return InspectResult.Failure(
                Refused(
                    refusal = Refusal.Damaged(damagedName),
                    clue = "${damageClue(damagedList, baseEntries.size, city.packFolder)}; pack.json in ${describe(root)}",
                    damaged = damagedList.map { it.url },
                    observation = RefusalObservation(
                        refusal = Refusal.Damaged(damagedName),
                        manifestMatchedBundled = manifestMatchedBundled,
                        fileName = damagedName,
                        listedBytes = listedBytes,
                        actualBytes = listedBytes,
                    ),
                ),
            )
        }
        if (expected != null && !expected.contentEquals(chosen.data)) {
            val seen = candidates.joinToString(", ") { "#${it.index}: ${it.data.size} B" }
            val byLoc = if (locators.size > 1) "; by locator: $seen" else ""
            return InspectResult.Failure(
                Refused(
                    refusal = Refusal.DiffersFromBundled,
                    clue = "pack.json in ${describe(root)}, ${chosen.data.size} B$byLoc; the app's ${expected.size} B",
                    observation = RefusalObservation(
                        refusal = Refusal.DiffersFromBundled,
                        manifestMatchedBundled = false,
                    ),
                ),
            )
        }

        val activeParts: Set<String>?
        val verifiedParts = LinkedHashMap<String, Map<String, File>>()
        val damagedByFolder = LinkedHashMap<String, MutableList<File>>()
        if (damagedList.isNotEmpty()) {
            damagedByFolder[city.packFolder] = damagedList.mapTo(ArrayList()) { it.url }
        }
        if (partGroups.isEmpty()) {
            activeParts = null
        } else {
            val active = LinkedHashSet<String>()
            for (folder in partGroups.keys.sortedWith(::swiftStringCompare)) {
                if (folder in removedParts) continue
                val entries = partGroups[folder] ?: emptyList()
                val partLocated = LinkedHashMap<String, File>()
                var complete = entries.isNotEmpty()
                for ((name, entry) in entries) {
                    var hit: File? = null
                    for (index in searchOrder) {
                        val url = locators[index].locate(name) ?: continue
                        if (fileSizeBytes(url) != entry.bytes) continue
                        if (fileCheck.problem(name, url) != null) {
                            damagedByFolder.getOrPut(folder) { ArrayList() }.add(url)
                            continue
                        }
                        hit = url
                        break
                    }
                    if (hit == null) {
                        complete = false
                        break
                    }
                    partLocated[name] = hit
                }
                if (complete) {
                    active.add(folder)
                    verifiedParts[folder] = partLocated
                    for ((name, url) in partLocated) {
                        if (url != MapPack.place(name, root)) {
                            files[name] = url
                        }
                    }
                }
            }
            activeParts = active
        }
        return InspectResult.Success(
            Inspected(
                pack = MapPack(root = root, locatedFiles = files, activeParts = activeParts),
                manifest = chosen.manifest,
                verifiedParts = verifiedParts,
                damaged = damagedByFolder,
            ),
        )
    }

    private fun failureText(status: MapPackStatus, way: String?, clue: String?): String? = when (status) {
        is MapPackStatus.Failed -> status.error
        MapPackStatus.Earlier -> way
        is MapPackStatus.Refused -> clue
        MapPackStatus.Bundled,
        MapPackStatus.Downloading,
        MapPackStatus.Downloaded,
        MapPackStatus.Removed,
        MapPackStatus.NotAsked,
        // Decision 2266: one waiting for tomorrow's copy budget is no trouble.
        MapPackStatus.CopyPaused,
        -> null
    }

    private fun clampedPercent(fraction: Double): Int {
        val scaled = fraction * 100.0
        return when {
            scaled.isNaN() || scaled <= 0.0 -> 0
            scaled >= 99.0 -> 99
            else -> scaled.toInt()
        }
    }

    private fun deletingLastPathComponent(file: File): File {
        val parent = file.parentFile ?: File("/")
        return File(parent.path)
    }

    private fun standardizedPath(file: File): String =
        file.absoluteFile.toPath().normalize().toString()

    private fun standardizedPathComponents(file: File): List<String> {
        val normalized = standardizedPath(file)
        if (normalized == "/") return emptyList()
        return normalized.split('/').filter { it.isNotEmpty() }
    }

    private fun resolvedCanonicalPath(file: File): String = try {
        file.canonicalPath
    } catch (_: IOException) {
        standardizedPath(file)
    }

    private fun shortened(file: File): String {
        val parts = standardizedPathComponents(file)
        val prefix = if (parts.size > 3) "…/" else "/"
        val tail = if (parts.size > 3) parts.subList(parts.size - 3, parts.size) else parts
        return prefix + tail.joinToString("/")
    }

    private fun describe(folder: File): String {
        val entries = folder.list()
        val items = when {
            entries == null -> "unreadable"
            entries.size == 1 -> "1 item"
            else -> "${entries.size} items"
        }
        return "${shortened(folder)} ($items)"
    }

    private fun readLstatAttributes(file: File): BasicFileAttributes? = try {
        Files.readAttributes(file.toPath(), BasicFileAttributes::class.java, LinkOption.NOFOLLOW_LINKS)
    } catch (_: Throwable) {
        null
    }

    private fun fileSizeBytes(file: File): Long? = readLstatAttributes(file)?.size()

    private fun fileExists(file: File): Boolean = Files.exists(file.toPath())

    private fun readFileBytes(file: File): ByteArray? = try {
        val path = file.toPath()
        if (!Files.isRegularFile(path)) null else Files.readAllBytes(path)
    } catch (_: Throwable) {
        null
    }

    private fun defaultRemoveFile(file: File) {
        Files.delete(file.toPath())
    }

    /** Matches `(name as NSString).pathExtension` on Apple Foundation. */
    private fun nsPathExtension(name: String): String {
        var end = name.length
        while (end > 0 && name[end - 1] == '/') end -= 1
        if (end == 0) return ""
        val slash = name.lastIndexOf('/', end - 1)
        val start = slash + 1
        val component = name.substring(start, end)
        if (component == "." || component == "..") return ""
        val dot = component.lastIndexOf('.')
        if (dot <= 0 || dot == component.lastIndex) return ""
        return component.substring(dot + 1)
    }

    private fun swiftLowercased(text: String): String {
        val out = StringBuilder(text.length)
        var at = 0
        while (at < text.length) {
            val cp = text.codePointAt(at)
            if (cp == 0x130) out.append("i\u0307") else out.appendCodePoint(Character.toLowerCase(cp))
            at += Character.charCount(cp)
        }
        return out.toString()
    }

    /** Matches Swift `String._debugDescription` escaping for `Refusal.swiftDescription`. */
    private fun swiftDebugQuoted(text: String): String {
        val sb = StringBuilder(text.length + 2)
        sb.append('"')
        var at = 0
        while (at < text.length) {
            val cp = text.codePointAt(at)
            at += Character.charCount(cp)
            when (cp) {
                '\\'.code -> sb.append("\\\\")
                '"'.code -> sb.append("\\\"")
                0 -> sb.append("\\0")
                '\t'.code -> sb.append("\\t")
                '\n'.code -> sb.append("\\n")
                '\r'.code -> sb.append("\\r")
                in 0x01..0x1F, 0x7F -> {
                    sb.append("\\u{")
                    val hex = cp.toString(16)
                    if (hex.length == 1) sb.append('0')
                    for (c in hex) sb.append(if (c in 'a'..'f') (c.code - 32).toChar() else c)
                    sb.append('}')
                }
                else -> sb.appendCodePoint(cp)
            }
        }
        sb.append('"')
        return sb.toString()
    }

    /** Matches Swift `String < String` (NFC canonical codepoint order). */
    private fun swiftStringCompare(a: String, b: String): Int {
        if (a == b) return 0
        val na = if (Normalizer.isNormalized(a, Normalizer.Form.NFC)) a else Normalizer.normalize(a, Normalizer.Form.NFC)
        val nb = if (Normalizer.isNormalized(b, Normalizer.Form.NFC)) b else Normalizer.normalize(b, Normalizer.Form.NFC)
        var ia = 0
        var ib = 0
        while (ia < na.length && ib < nb.length) {
            val ca = na.codePointAt(ia)
            val cb = nb.codePointAt(ib)
            if (ca != cb) return ca.compareTo(cb)
            ia += Character.charCount(ca)
            ib += Character.charCount(cb)
        }
        return (na.length - ia).compareTo(nb.length - ib)
    }

    /** Matches Swift `String.prefix(maxLength)` counting extended characters safely without `BreakIterator`. */
    private fun swiftPrefix(text: String, maxLength: Int): String {
        if (maxLength <= 0) return ""
        var count = 0
        var at = 0
        while (at < text.length) {
            if (count == maxLength) return text.substring(0, at)
            at = nextGraphemeEnd(text, at)
            count += 1
        }
        return text
    }

    private fun nextGraphemeEnd(text: String, start: Int): Int {
        var at = start + Character.charCount(text.codePointAt(start))
        if (at >= text.length) return at
        // CRLF stays a single Swift Character.
        if (text[start] == '\r' && text[at] == '\n') return at + 1
        var prev = text.codePointAt(start)
        var inFlagPair = isRegionalIndicator(prev)
        while (at < text.length) {
            val next = text.codePointAt(at)
            if (inFlagPair && isRegionalIndicator(next)) {
                at += Character.charCount(next)
                prev = next
                inFlagPair = false
                continue
            }
            if (isExtendingMark(next) || prev == 0x200D) {
                at += Character.charCount(next)
                prev = next
                continue
            }
            break
        }
        return at
    }

    private fun isRegionalIndicator(cp: Int): Boolean = cp in 0x1F1E6..0x1F1FF

    private fun isExtendingMark(cp: Int): Boolean = when (cp) {
        in 0x0300..0x036F,
        in 0x0483..0x0489,
        0x0E31,
        in 0x0E33..0x0E3A,
        in 0x0E47..0x0E4E,
        in 0x1AB0..0x1ACE,
        in 0x1DC0..0x1DFF,
        0x200C,
        0x200D,
        in 0x20D0..0x20F0,
        in 0x302A..0x302F,
        in 0x3099..0x309A,
        in 0xFE00..0xFE0F,
        in 0xFE20..0xFE2F,
        in 0xFF9E..0xFF9F,
        in 0x1F3FB..0x1F3FF,
        in 0xE0020..0xE007F,
        in 0xE0100..0xE01EF,
        -> true
        else -> false
    }

    // endregion

    // region Self-Contained RFC 8259 / Foundation-Compatible JSON Parser

    private sealed class JsonNode {
        data object Null : JsonNode()
        data class Bool(val value: Boolean) : JsonNode()
        data class Num(val raw: String, val doubleValue: Double) : JsonNode()
        data class Str(val value: String) : JsonNode()
        data class Arr(val items: List<JsonNode>) : JsonNode()
        data class Obj(val entries: Map<String, JsonNode>) : JsonNode()
    }

    private fun parseManifest(data: ByteArray): Manifest? {
        val root = JsonParser.parseForDecoder(data) as? JsonNode.Obj ?: return null
        val id = (root.entries["id"] as? JsonNode.Str)?.value ?: return null
        val filesObj = root.entries["files"] as? JsonNode.Obj ?: return null
        val files = LinkedHashMap<String, ManifestEntry>(filesObj.entries.size)
        for ((name, rawEntry) in filesObj.entries) {
            val entryObj = rawEntry as? JsonNode.Obj ?: return null
            val bytesNode = entryObj.entries["bytes"] as? JsonNode.Num ?: return null
            val bytes = parseExactInt64(bytesNode) ?: return null
            files[name] = ManifestEntry(bytes)
        }
        return Manifest(id = id, files = files)
    }

    private fun parseManifestFileKeys(data: ByteArray): List<String>? {
        val root = JsonParser.parseForDecoder(data) as? JsonNode.Obj ?: return null
        val rawFiles = root.entries["files"] ?: return emptyList()
        if (rawFiles is JsonNode.Null) return emptyList()
        val filesObj = rawFiles as? JsonNode.Obj ?: return null
        for (value in filesObj.entries.values) {
            if (value !is JsonNode.Obj) return null
        }
        return filesObj.entries.keys.sortedWith(::swiftStringCompare)
    }

    /** Matches Swift `JSONDecoder` decoding `Int64`: exact integer literals, or exact integral floats/exponents. */
    private fun parseExactInt64(node: JsonNode.Num): Long? {
        val raw = node.raw
        if ('.' !in raw && 'e' !in raw && 'E' !in raw) {
            return raw.toLongOrNull()
        }
        return parseDecimalToExactLong(raw)
    }

    private fun parseDecimalToExactLong(raw: String): Long? {
        var pos = 0
        var negative = false
        if (raw[pos] == '-') {
            negative = true
            pos += 1
        }
        val digits = StringBuilder()
        var fracDigits = 0
        while (pos < raw.length && raw[pos] in '0'..'9') {
            digits.append(raw[pos])
            pos += 1
        }
        if (pos < raw.length && raw[pos] == '.') {
            pos += 1
            while (pos < raw.length && raw[pos] in '0'..'9') {
                digits.append(raw[pos])
                fracDigits += 1
                pos += 1
            }
        }
        var exp = 0L
        if (pos < raw.length && (raw[pos] == 'e' || raw[pos] == 'E')) {
            pos += 1
            var expNeg = false
            if (pos < raw.length && (raw[pos] == '+' || raw[pos] == '-')) {
                expNeg = raw[pos] == '-'
                pos += 1
            }
            var mag = 0L
            while (pos < raw.length && raw[pos] in '0'..'9') {
                if (mag < 1_000_000L) mag = mag * 10L + (raw[pos] - '0')
                pos += 1
            }
            exp = if (expNeg) -mag else mag
        }
        // Strip leading and trailing zeros from significand.
        var firstNonZero = 0
        while (firstNonZero < digits.length && digits[firstNonZero] == '0') firstNonZero += 1
        if (firstNonZero == digits.length) return 0L
        var lastNonZero = digits.length - 1
        while (lastNonZero > firstNonZero && digits[lastNonZero] == '0') lastNonZero -= 1
        val trailingZeros = (digits.length - 1) - lastNonZero
        val scale = exp - fracDigits.toLong() + trailingZeros.toLong()
        if (scale < 0L) return null // non-zero fractional digits remain
        val sig = digits.substring(firstNonZero, lastNonZero + 1)
        if (sig.length.toLong() + scale > 20L) return null
        val full = buildString {
            if (negative) append('-')
            append(sig)
            repeat(scale.toInt()) { append('0') }
        }
        return full.toLongOrNull()
    }

    /**
     * Strict UTF-8 RFC 8259 JSON parser aligned with Apple Swift 6.4.4 Foundation
     * (`JSONSerialization` and `JSONDecoder`): strips UTF-8 BOM, rejects invalid UTF-8,
     * lone UTF-16 surrogates, non-finite numbers, and excessive nesting; preserves
     * Foundation trailing-comma and first-key-wins `JSONDecoder` semantics.
     */
    private object JsonParser {
        private const val MAX_DEPTH = 512

        fun parseForCheck(data: ByteArray): JsonNode? {
            val text = decodeUtf8StrippingBom(data) ?: return null
            val reader = Reader(text, allowTrailingCommas = true, firstKeyWins = false)
            return try {
                reader.skipWhitespace()
                if (reader.atEnd()) return null
                val ch = text[reader.pos]
                if (ch != '{' && ch != '[') return null
                val node = reader.parseValue(0)
                reader.skipWhitespace()
                if (reader.atEnd()) node else null
            } catch (_: ParseFail) {
                null
            }
        }

        fun parseForDecoder(data: ByteArray): JsonNode? {
            val text = decodeUtf8StrippingBom(data) ?: return null
            val reader = Reader(text, allowTrailingCommas = false, firstKeyWins = true)
            return try {
                reader.skipWhitespace()
                val node = reader.parseValue(0)
                reader.skipWhitespace()
                if (reader.atEnd()) node else null
            } catch (_: ParseFail) {
                null
            }
        }

        private fun decodeUtf8StrippingBom(data: ByteArray): String? {
            val offset = if (
                data.size >= 3 &&
                (data[0].toInt() and 0xFF) == 0xEF &&
                (data[1].toInt() and 0xFF) == 0xBB &&
                (data[2].toInt() and 0xFF) == 0xBF
            ) {
                3
            } else {
                0
            }
            return try {
                val decoder = Charsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                decoder.decode(ByteBuffer.wrap(data, offset, data.size - offset)).toString()
            } catch (_: Throwable) {
                null
            }
        }

        private class ParseFail : Exception() {
            override fun fillInStackTrace(): Throwable = this
        }

        private class Reader(
            private val text: String,
            private val allowTrailingCommas: Boolean,
            private val firstKeyWins: Boolean,
        ) {
            var pos: Int = 0

            fun atEnd(): Boolean = pos >= text.length

            private fun fail(): Nothing = throw ParseFail()

            fun skipWhitespace() {
                while (pos < text.length) {
                    when (text[pos]) {
                        ' ', '\t', '\r', '\n' -> pos += 1
                        else -> return
                    }
                }
            }

            fun parseValue(depth: Int): JsonNode {
                if (depth > MAX_DEPTH) fail()
                skipWhitespace()
                if (atEnd()) fail()
                return when (text[pos]) {
                    '{' -> parseObject(depth)
                    '[' -> parseArray(depth)
                    '"' -> JsonNode.Str(parseString())
                    't' -> {
                        expect("true")
                        JsonNode.Bool(true)
                    }
                    'f' -> {
                        expect("false")
                        JsonNode.Bool(false)
                    }
                    'n' -> {
                        expect("null")
                        JsonNode.Null
                    }
                    '-', in '0'..'9' -> parseNumber()
                    else -> fail()
                }
            }

            private fun expect(literal: String) {
                if (!text.startsWith(literal, pos)) fail()
                pos += literal.length
            }

            private fun parseObject(depth: Int): JsonNode.Obj {
                pos += 1 // '{'
                val map = LinkedHashMap<String, JsonNode>()
                skipWhitespace()
                if (!atEnd() && text[pos] == '}') {
                    pos += 1
                    return JsonNode.Obj(map)
                }
                while (true) {
                    skipWhitespace()
                    if (atEnd() || text[pos] != '"') fail()
                    val key = parseString()
                    skipWhitespace()
                    if (atEnd() || text[pos] != ':') fail()
                    pos += 1
                    val value = parseValue(depth + 1)
                    if (!firstKeyWins || key !in map) {
                        map[key] = value
                    }
                    skipWhitespace()
                    if (atEnd()) fail()
                    when (text[pos]) {
                        ',' -> {
                            pos += 1
                            skipWhitespace()
                            if (allowTrailingCommas && !atEnd() && text[pos] == '}') {
                                pos += 1
                                return JsonNode.Obj(map)
                            }
                        }
                        '}' -> {
                            pos += 1
                            return JsonNode.Obj(map)
                        }
                        else -> fail()
                    }
                }
            }

            private fun parseArray(depth: Int): JsonNode.Arr {
                pos += 1 // '['
                val items = ArrayList<JsonNode>()
                skipWhitespace()
                if (!atEnd() && text[pos] == ']') {
                    pos += 1
                    return JsonNode.Arr(items)
                }
                while (true) {
                    items.add(parseValue(depth + 1))
                    skipWhitespace()
                    if (atEnd()) fail()
                    when (text[pos]) {
                        ',' -> {
                            pos += 1
                            skipWhitespace()
                            if (allowTrailingCommas && !atEnd() && text[pos] == ']') {
                                pos += 1
                                return JsonNode.Arr(items)
                            }
                        }
                        ']' -> {
                            pos += 1
                            return JsonNode.Arr(items)
                        }
                        else -> fail()
                    }
                }
            }

            private fun parseString(): String {
                pos += 1 // '"'
                val sb = StringBuilder()
                while (pos < text.length) {
                    val ch = text[pos]
                    pos += 1
                    when {
                        ch == '"' -> return sb.toString()
                        ch == '\\' -> {
                            if (atEnd()) fail()
                            when (text[pos++]) {
                                '"' -> sb.append('"')
                                '\\' -> sb.append('\\')
                                '/' -> sb.append('/')
                                'b' -> sb.append('\b')
                                'f' -> sb.append('\u000C')
                                'n' -> sb.append('\n')
                                'r' -> sb.append('\r')
                                't' -> sb.append('\t')
                                'u' -> {
                                    val code = readHex4()
                                    if (code in 0xD800..0xDBFF) {
                                        // Must be followed by a valid low surrogate `\uDC00..\uDFFF`.
                                        if (pos + 6 > text.length || text[pos] != '\\' || text[pos + 1] != 'u') fail()
                                        pos += 2
                                        val low = readHex4()
                                        if (low !in 0xDC00..0xDFFF) fail()
                                        sb.append(code.toChar())
                                        sb.append(low.toChar())
                                    } else if (code in 0xDC00..0xDFFF) {
                                        fail()
                                    } else {
                                        sb.append(code.toChar())
                                    }
                                }
                                else -> fail()
                            }
                        }
                        ch.code < 0x20 -> fail()
                        else -> sb.append(ch)
                    }
                }
                fail()
            }

            private fun readHex4(): Int {
                if (pos + 4 > text.length) fail()
                var value = 0
                for (i in 0 until 4) {
                    val c = text[pos + i]
                    val digit = when (c) {
                        in '0'..'9' -> c - '0'
                        in 'a'..'f' -> c - 'a' + 10
                        in 'A'..'F' -> c - 'A' + 10
                        else -> fail()
                    }
                    value = (value shl 4) or digit
                }
                pos += 4
                return value
            }

            private fun parseNumber(): JsonNode.Num {
                val start = pos
                if (text[pos] == '-') pos += 1
                if (atEnd()) fail()
                when (text[pos]) {
                    '0' -> pos += 1
                    in '1'..'9' -> while (!atEnd() && text[pos] in '0'..'9') pos += 1
                    else -> fail()
                }
                if (!atEnd() && text[pos] == '.') {
                    pos += 1
                    if (atEnd() || text[pos] !in '0'..'9') fail()
                    while (!atEnd() && text[pos] in '0'..'9') pos += 1
                }
                if (!atEnd() && (text[pos] == 'e' || text[pos] == 'E')) {
                    pos += 1
                    if (!atEnd() && (text[pos] == '+' || text[pos] == '-')) pos += 1
                    if (atEnd() || text[pos] !in '0'..'9') fail()
                    while (!atEnd() && text[pos] in '0'..'9') pos += 1
                }
                val slice = text.substring(start, pos)
                val doubleValue = slice.toDoubleOrNull() ?: fail()
                if (!doubleValue.isFinite()) fail()
                return JsonNode.Num(slice, doubleValue)
            }
        }
    }

    // endregion
}
