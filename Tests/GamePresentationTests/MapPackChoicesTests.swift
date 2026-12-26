import Foundation
@testable import GamePresentation
import XCTest

/// MAP-PACK-MANAGE: the player removes a city's map pack in the settings
/// or downloads it again; what was removed is kept in the preferences, and
/// a save on its map says how to get it back.
final class MapPackChoicesTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let name = "MapPackChoicesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    func testTheRemovedCitiesAreKept() throws {
        let defaults = try defaults()
        XCTAssertEqual(MapPackChoices.removed(in: defaults), [])
        MapPackChoices.set(.hongKong, removed: true, in: defaults)
        MapPackChoices.set(.rovaniemi, removed: true, in: defaults)
        XCTAssertEqual(MapPackChoices.removed(in: defaults), [.hongKong, .rovaniemi])
        MapPackChoices.set(.hongKong, removed: false, in: defaults)
        XCTAssertEqual(MapPackChoices.removed(in: defaults), [.rovaniemi])
        XCTAssertEqual(defaults.stringArray(forKey: MapPackChoices.key), ["rovaniemi"])
    }

    /// A downloaded pack can be removed, but not under an open game on its
    /// map; a removed or failed one downloaded again; a carried one (the
    /// Debug app) or one still coming offers nothing.
    func testWhatEachRowOffers() {
        let offer = { (status: MapPackStatus, carried: Bool, playing: Bool) in
            MapPackChoices.offer(.hongKong, status: status, carried: carried, playing: playing)
        }
        XCTAssertEqual(offer(.downloaded, false, false), .remove)
        // MAP-PACK-UPDATE: one read from an earlier version is updated,
        // a game on its map open or not.
        XCTAssertEqual(offer(.earlier, false, false), .update)
        XCTAssertEqual(offer(.earlier, false, true), .update)
        XCTAssertEqual(offer(.earlier, true, false), .none)
        XCTAssertEqual(offer(.downloaded, false, true), .inUse)
        XCTAssertEqual(offer(.removed, false, false), .download)
        XCTAssertEqual(offer(.failed("offline"), false, false), .download)
        XCTAssertEqual(offer(.refused(.noManifest), false, false), .download)
        // Decision 1118: one that waits for the player's word is downloaded
        // for the first time.
        XCTAssertEqual(offer(.notAsked, false, false), .get)
        XCTAssertEqual(offer(.notAsked, true, false), .none)
        XCTAssertEqual(offer(.downloading, false, false), .none)
        XCTAssertEqual(offer(.bundled, false, false), .none)
        XCTAssertEqual(offer(.downloaded, true, false), .none)
        XCTAssertEqual(offer(.removed, true, false), .none)
    }

    // MARK: - Decision 2266: a pack that waits for tomorrow's copy budget

    /// Short of the budget, it is not a download that cannot be used; one
    /// refused with budget left still is.
    func testAPackShortOfTheCopyBudgetIsPausedNotUnusable() {
        for refusal in [MapPackDownloads.Refusal.noManifest, .incomplete("basemap.pmtiles"), .differsFromBundled, .damaged("heights.dat")] {
            XCTAssertEqual(MapPackStatus.notTaken(refusal, outOfCopyBudget: false), .refused(refusal))
            XCTAssertEqual(MapPackStatus.notTaken(refusal, outOfCopyBudget: true), .copyPaused)
        }
        let paused = MapPackStatus.copyPaused
        let words = [DisplayLanguage.english, .traditionalChinese, .japanese].map { paused.text(in: $0, carried: false) }
        XCTAssertEqual(words, ["Paused until tomorrow", "暫停，明天繼續", "明日まで一時停止"])
        XCTAssertEqual(paused.text(in: .traditionalChinese, carried: true), "使用內建資料")
        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            XCTAssertNotEqual(paused.text(in: language, carried: false), MapPackStatus.refused(.noManifest).text(in: language, carried: false))
        }
        XCTAssertEqual(
            OverseasMap.kansai.notDownloadedText(paused, in: .traditionalChinese),
            "今日地圖複製額度已達上限，\(OverseasMap.kansai.pickerName(in: .traditionalChinese))的地圖還不能用，請明天再試。這張地圖上的存檔都會留著。"
        )
        XCTAssertEqual(
            OverseasMap.kansai.notDownloadedText(paused, in: .english, canTap: true),
            "Today's map copy limit is reached, so the map of \(OverseasMap.kansai.pickerName(in: .english)) can't be used yet. Try again tomorrow. Your saves on it are kept."
        )
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: paused, carried: false, playing: false), .retry)
        XCTAssertEqual(MapPackChoices.offer(MapPackPart(city: .kansai, folder: "kansai-hyogo"), status: paused, carried: false, playing: false), .retry)
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: paused, carried: true, playing: false), .none)
        XCTAssertTrue(paused.canBeAsked)
        XCTAssertFalse(paused.isWaiting)
    }

    /// The two reasons to wait until tomorrow have their own words, and
    /// neither stands beside a download under way.
    func testTheRowSaysWhyItWaitsAndNeverWhileItDownloads() {
        let zh = DisplayLanguage.traditionalChinese
        let limit = MapPackCopyBudget.dailyCopyLimitNote(in: zh), retries = MapPackCopyBudget.exhaustedNote(in: zh)
        XCTAssertNotEqual(limit, retries)
        XCTAssertFalse(limit.contains("重試"))
        func note(_ status: MapPackStatus, budget: Bool, retries: Bool) -> String? {
            MapPackChoices.pauseNote(status: status, copyBudgetExceeded: budget, retryLimitReached: retries, in: zh)
        }
        for budget in [false, true] {
            for spent in [false, true] {
                XCTAssertNil(note(.downloading, budget: budget, retries: spent))
                XCTAssertEqual(note(.copyPaused, budget: budget, retries: spent), limit)
                XCTAssertEqual(note(.earlier, budget: budget, retries: spent), budget ? limit : spent ? retries : nil)
                XCTAssertEqual(note(.refused(.noManifest), budget: budget, retries: spent), budget ? limit : spent ? retries : nil)
            }
        }
    }

    /// 0.8.0 (182): Kyoto's row said "Downloading" and "try again tomorrow"
    /// at once. A download that begins again clears what stopped the last.
    func testADownloadThatBeginsAgainClearsWhatStoppedTheLast() {
        let kyoto = MapPackPart(city: .kansai, folder: "kansai-kyoto"), hyogo = MapPackPart(city: .kansai, folder: "kansai-hyogo")
        addTeardownBlock { MapPackDownloads.forget(.kansai) }
        let zh = DisplayLanguage.traditionalChinese
        MapPackDownloads.note(.kansai, .copyPaused)
        for part in [kyoto, hyogo] { MapPackDownloads.note(part, .copyPaused) }
        MapPackDownloads.noteCopyBudgetExceeded(.kansai, true)
        MapPackDownloads.noteRetryLimitReached(.kansai, true)
        for part in [kyoto, hyogo] {
            MapPackDownloads.noteCopyBudgetExceeded(part, true)
            MapPackDownloads.noteRetryLimitReached(part, true)
        }
        XCTAssertEqual(MapPackChoices.pauseNote(kyoto, status: MapPackDownloads.status(kyoto), in: zh), MapPackCopyBudget.dailyCopyLimitNote(in: zh))

        MapPackDownloads.note(kyoto, .downloading)
        XCTAssertFalse(MapPackDownloads.isCopyBudgetExceeded(kyoto))
        XCTAssertFalse(MapPackDownloads.isRetryLimitReached(kyoto))
        XCTAssertNil(MapPackChoices.pauseNote(kyoto, status: MapPackDownloads.status(kyoto), in: zh))
        XCTAssertTrue(MapPackDownloads.isCopyBudgetExceeded(hyogo), "another prefecture's stays")
        XCTAssertTrue(MapPackDownloads.isRetryLimitReached(hyogo))
        // The budget found used up again meanwhile is not said until it stops.
        MapPackDownloads.noteCopyBudgetExceeded(kyoto, true)
        XCTAssertNil(MapPackChoices.pauseNote(kyoto, status: MapPackDownloads.status(kyoto), in: zh))
        MapPackDownloads.note(kyoto, .copyPaused)
        XCTAssertNotNil(MapPackChoices.pauseNote(kyoto, status: MapPackDownloads.status(kyoto), in: zh))

        XCTAssertTrue(MapPackDownloads.isCopyBudgetExceeded(.kansai))
        XCTAssertTrue(MapPackDownloads.isRetryLimitReached(.kansai))
        MapPackDownloads.note(.kansai, .downloading)
        XCTAssertFalse(MapPackDownloads.isCopyBudgetExceeded(.kansai))
        XCTAssertFalse(MapPackDownloads.isRetryLimitReached(.kansai))
    }

    /// What the player reads: the row, the button, the question, and what
    /// a save on a removed map says.
    func testTheWords() {
        let zh = DisplayLanguage.traditionalChinese
        XCTAssertEqual(MapPackStatus.removed.text(in: zh, carried: false), "已刪除")
        XCTAssertEqual(MapPackStatus.removed.text(in: .english, carried: false), "Removed")
        XCTAssertEqual(MapPackChoices.buttonTitle(.remove, in: zh), "刪除地圖資料")
        XCTAssertEqual(MapPackChoices.buttonTitle(.download, in: zh), "重新下載")
        XCTAssertNil(MapPackChoices.buttonTitle(.none, in: zh))
        XCTAssertNotNil(MapPackChoices.note(.inUse, .hongKong, in: zh))
        XCTAssertNil(MapPackChoices.note(.remove, .hongKong, in: zh))
        XCTAssertTrue(MapPackChoices.confirmation(.hongKong, in: zh).contains("存檔會留著"))
        XCTAssertTrue(OverseasMap.rovaniemi.notDownloadedText(.removed, in: zh).contains("重新下載"))
        XCTAssertEqual(MapPackStatus.removed.reportText, "removed by the player")
    }

    /// JAPAN-MAP-NAME (the owner, 2026-12-03): Japan's one pack, which
    /// holds every prefecture of its map, is named for the map as the map
    /// picker names it, not for Fukuoka, and its row lists the
    /// prefectures; a one-piece city's pack keeps the city's name.
    func testJapansPackIsNamedForTheMapNotForFukuoka() {
        let zh = DisplayLanguage.traditionalChinese
        XCTAssertEqual(OverseasMap.fukuoka.mapPackTitle(in: zh), "日本・九州地圖")
        XCTAssertEqual(OverseasMap.fukuoka.mapPackTitle(in: .english), "Japan · Kyushu Map")
        XCTAssertEqual(OverseasMap.fukuoka.mapPackTitle(in: .japanese), "日本・九州の地図")
        // Decision 1278: Japan's second map says which part of Japan it is.
        XCTAssertEqual(OverseasMap.kansai.mapPackTitle(in: zh), "日本・京阪神地圖")
        XCTAssertEqual(OverseasMap.kansai.mapPackTitle(in: .japanese), "日本・京阪神の地図")
        XCTAssertEqual(OverseasMap.hongKong.mapPackTitle(in: zh), "香港地圖")
        XCTAssertTrue(MapPackChoices.confirmation(.fukuoka, in: zh).contains("日本・九州的地圖"))
        XCTAssertTrue(OverseasMap.fukuoka.notDownloadedText(.removed, in: zh).contains("日本・九州的地圖"))
        XCTAssertEqual(AirMap(.fukuoka).rowName(in: zh), "日本・九州")
        XCTAssertEqual(AirMap(.kansai).rowName(in: zh), "日本・京阪神")
        XCTAssertEqual(AirMap(.fukuoka).name(in: zh), "福岡", "the flights still fly to Fukuoka")

        // Every part of the pack is named, in the map's order.
        let folders = [OverseasMap.fukuoka.packFolder] + OverseasMap.fukuoka.partFolders
        let named = Set(OverseasMap.packPlaces.map(\.folder))
        XCTAssertTrue(folders.allSatisfy(named.contains), "\(folders.filter { !named.contains($0) }) has no name")
        let places = OverseasMap.fukuoka.mapPackPlaces(in: zh)
        XCTAssertTrue(places?.hasPrefix("含九州（福岡、佐賀、長崎、熊本、鹿兒島、大分、宮崎）、本州（山口）") == true, places ?? "nil")
        XCTAssertTrue(places?.hasSuffix("，福岡為基礎包，其餘各縣可分別下載與刪除。") == true, places ?? "nil")
        XCTAssertTrue(OverseasMap.fukuoka.mapPackPlaces(in: .english)?.hasPrefix("Kyushu (Fukuoka, Saga, Nagasaki, Kumamoto, Kagoshima, Oita and Miyazaki) and Honshu (Yamaguchi)") == true)
        XCTAssertTrue(OverseasMap.fukuoka.mapPackPlaces(in: .english)?.hasSuffix("Fukuoka base pack required; other prefectures download on demand.") == true)
        XCTAssertTrue(OverseasMap.fukuoka.mapPackPlaces(in: .japanese)?.hasPrefix("九州（福岡、佐賀、長崎、熊本、鹿児島、大分、宮崎）、本州（山口）") == true)
        XCTAssertFalse(OverseasMap.fukuoka.mapPackPlaces(in: .japanese)?.contains("Fukuoka base pack") == true)
        // Decision 1128: Oita and Miyazaki, after Yamaguchi's part, are
        // still listed with Kyushu's.
        XCTAssertEqual(OverseasMap.packPlaces.first { $0.folder == "fukuoka-miyazaki" }?.region.chinese, "九州")
        // Yamaguchi, once its part is in, is on Honshu: 本州 (the island, as
        // Kyushu is; not 中國, which reads as China).
        XCTAssertEqual(OverseasMap.packPlaces.first { $0.folder == "fukuoka-yamaguchi" }?.region.chinese, "本州")
        XCTAssertNil(OverseasMap.hongKong.mapPackPlaces(in: zh))
        XCTAssertNil(OverseasMap.rovaniemi.mapPackPlaces(in: zh))
    }

    // MARK: - MAP-PACK-UPDATE: a new version of a pack on the device

    /// The owner, 2026-12-03: a new version sometimes came only after
    /// removing the map and downloading it again. A map read from an
    /// earlier version says so and offers Update.
    func testAMapReadFromAnEarlierVersionOffersUpdate() {
        let zh = DisplayLanguage.traditionalChinese
        XCTAssertEqual(MapPackStatus.earlier.text(in: zh, carried: false), "有新版")
        XCTAssertEqual(MapPackStatus.earlier.text(in: .english, carried: false), "Update available")
        XCTAssertEqual(MapPackStatus.earlier.text(in: .japanese, carried: false), "更新があります")
        XCTAssertEqual(MapPackStatus.downloaded.text(in: zh, carried: false), "已下載")
        XCTAssertEqual(MapPackChoices.buttonTitle(.update, in: zh), "更新")
        XCTAssertEqual(MapPackChoices.buttonTitle(.update, in: .english), "Update")
        XCTAssertEqual(MapPackChoices.buttonTitle(.update, in: .japanese), "更新")
        XCTAssertEqual(MapPackChoices.note(.update, .fukuoka, in: zh), "這張地圖有新版，按「更新」下載。")
        XCTAssertNotEqual(
            MapPackChoices.note(.update, .fukuoka, in: .japanese),
            MapPackChoices.note(.update, .fukuoka, in: .english),
            "the note has its Japanese"
        )
        // Asking for the map does not fetch it again: it is here.
        XCTAssertFalse(MapPackStatus.earlier.canBeAsked)
    }

    /// MAP-PACK-UPDATE (0.6.0 (163)): after the player taps Update and the
    /// server still offers an earlier version, the row tells them so in all
    /// three languages rather than silently bouncing back to the first
    /// prompt, while keeping Update available to retry later.
    func testUpdateNoteExplainsWhenServerStillOffersAnEarlierVersion() {
        let zh = DisplayLanguage.traditionalChinese
        XCTAssertEqual(
            MapPackChoices.note(.update, .hongKong, in: zh, updateStillEarlier: false),
            "這張地圖有新版，按「更新」下載。"
        )
        XCTAssertEqual(
            MapPackChoices.note(.update, .hongKong, in: zh, updateStillEarlier: true),
            "伺服器目前仍提供舊版，新版可能仍在處理或審核中，請稍後再試。"
        )
        XCTAssertEqual(
            MapPackChoices.note(.update, .hongKong, in: .english, updateStillEarlier: true),
            "The server is still offering the previous version. The new one may still be processing or in review; please try again later."
        )
        let ja = MapPackChoices.note(.update, .hongKong, in: .japanese, updateStillEarlier: true)
        XCTAssertNotNil(ja)
        XCTAssertNotEqual(
            ja,
            MapPackChoices.note(.update, .hongKong, in: .english, updateStillEarlier: true),
            "the note has its Japanese"
        )
        XCTAssertNotEqual(
            ja,
            MapPackChoices.note(.update, .hongKong, in: .japanese, updateStillEarlier: false)
        )
        XCTAssertEqual(MapPackChoices.offer(.hongKong, status: .earlier, carried: false, playing: false), .update)
        XCTAssertEqual(MapPackChoices.buttonTitle(.update, in: zh), "更新")
    }

    /// Back in the foreground, the app asks again for the new version of a
    /// pack read from an earlier one, at most every ten minutes, and of no
    /// other pack.
    func testTheAppLooksAgainForANewVersionWhenItComesBack() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let looks = MapPackChoices.looksAgain
        XCTAssertTrue(looks(.earlier, nil, now), "not looked again since the launch")
        XCTAssertFalse(looks(.earlier, now.addingTimeInterval(-599), now))
        XCTAssertTrue(looks(.earlier, now.addingTimeInterval(-600), now))
        // Decision 2266: the copy budget may have started over.
        XCTAssertTrue(looks(.copyPaused, nil, now))
        XCTAssertFalse(looks(.copyPaused, now.addingTimeInterval(-599), now))
        for status in [MapPackStatus.downloaded, .downloading, .notAsked, .removed, .bundled, .failed("offline"), .refused(.noManifest)] {
            XCTAssertFalse(looks(status, nil, now), "\(status)")
        }
        XCTAssertGreaterThan(MapPackChoices.triesWhileEarlier, 1, "asked more than once while the new version processes")
    }

    /// A removed pack is not waited for: the real-world data does not
    /// stand still for it.
    func testARemovedPackIsNotWaitedFor() {
        XCTAssertFalse(MapPackStatus.removed.isWaiting)
    }

    // MARK: - Decision 1118: a pack that comes only at the player's word

    /// The cities whose packs the player asked for are kept, apart from
    /// those they removed.
    func testTheCitiesAskedForAreKept() throws {
        let defaults = try defaults()
        XCTAssertEqual(MapPackChoices.wanted(in: defaults), [])
        MapPackChoices.set(.fukuoka, wanted: true, in: defaults)
        XCTAssertEqual(MapPackChoices.wanted(in: defaults), [.fukuoka])
        XCTAssertEqual(defaults.stringArray(forKey: MapPackChoices.wantedKey), ["fukuoka"])
        XCTAssertEqual(MapPackChoices.removed(in: defaults), [])
        MapPackChoices.set(.fukuoka, wanted: false, in: defaults)
        XCTAssertEqual(MapPackChoices.wanted(in: defaults), [])
    }

    /// At launch: a pack on the device is read (a player who had Japan's
    /// before it was on demand downloads nothing again); a version of it
    /// on the device, or one the player asked for before, is fetched; one
    /// never asked for and not on the device waits.
    func testWhatLaunchDoesWithAPackThatComesAtThePlayersWord() {
        let step = MapPackChoices.launchStep
        XCTAssertEqual(step(nil, false, false), .read)
        XCTAssertEqual(step(nil, true, true), .read)
        XCTAssertEqual(step(.noManifest, false, false), .wait)
        XCTAssertEqual(step(.noManifest, true, false), .fetch, "a download cut short goes on")
        XCTAssertEqual(step(.noManifest, false, true), .fetch, "the system has it, though its files were not found")
        XCTAssertEqual(step(.differsFromBundled, false, false), .fetch, "an earlier version is on the device")
        XCTAssertEqual(step(.incomplete("fukuoka-saga/basemap.pmtiles"), false, false), .fetch)
    }

    /// The settings' button and the line under it for a pack that waits.
    func testTheWordsOfTheFirstDownload() {
        let zh = DisplayLanguage.traditionalChinese
        XCTAssertEqual(MapPackChoices.buttonTitle(.get, in: zh), "下載")
        XCTAssertEqual(MapPackChoices.buttonTitle(.get, in: .english), "Download")
        XCTAssertEqual(MapPackChoices.buttonTitle(.get, in: .japanese), "ダウンロード")
        XCTAssertEqual(MapPackChoices.note(.get, .fukuoka, in: zh, megabytes: 153), "約 153 MB。開航或在新遊戲選這張地圖時也會自動下載。")
        XCTAssertEqual(MapPackChoices.note(.get, .fukuoka, in: zh), "開航或在新遊戲選這張地圖時也會自動下載。")
        XCTAssertEqual(
            MapPackChoices.note(.get, .fukuoka, in: .english, megabytes: 153),
            "About 153 MB. It also downloads when its flights open or you pick this map for a new game."
        )
        XCTAssertNil(MapPackChoices.note(.download, .fukuoka, in: zh, megabytes: 153))
    }

    // MARK: - Decision 1229: per-part prefecture choices, titles, and bulk actions

    func testOptionalPartPreferencesOffersTitlesAndBulkActions() throws {
        let defaults = try defaults()
        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        let yamaguchi = MapPackPart(city: .fukuoka, folder: "fukuoka-yamaguchi")

        XCTAssertEqual(MapPackChoices.removedParts(in: defaults), [])
        XCTAssertEqual(MapPackChoices.wantedParts(in: defaults), [])

        MapPackChoices.set(saga, wanted: true, in: defaults)
        MapPackChoices.set(yamaguchi, removed: true, in: defaults)
        XCTAssertEqual(MapPackChoices.wantedParts(in: defaults), ["fukuoka-saga"])
        XCTAssertEqual(MapPackChoices.removedParts(in: defaults), ["fukuoka-yamaguchi"])
        XCTAssertEqual(defaults.stringArray(forKey: MapPackChoices.wantedPartsKey), ["fukuoka-saga"])
        XCTAssertEqual(defaults.stringArray(forKey: MapPackChoices.removedPartsKey), ["fukuoka-yamaguchi"])
        XCTAssertEqual(MapPackChoices.removed(in: defaults), [])
        XCTAssertEqual(MapPackChoices.wanted(in: defaults), [])

        MapPackChoices.set(saga, wanted: false, in: defaults)
        MapPackChoices.set(yamaguchi, removed: false, in: defaults)
        XCTAssertEqual(MapPackChoices.wantedParts(in: defaults), [])
        XCTAssertEqual(MapPackChoices.removedParts(in: defaults), [])

        // Region + prefecture titles across all three languages.
        XCTAssertEqual(OverseasMap.fukuoka.partTitle("fukuoka-saga", in: .traditionalChinese), "九州・佐賀")
        XCTAssertEqual(OverseasMap.fukuoka.partTitle("fukuoka-saga", in: .english), "Kyushu · Saga")
        XCTAssertEqual(OverseasMap.fukuoka.partTitle("fukuoka-saga", in: .japanese), "九州・佐賀")
        XCTAssertEqual(OverseasMap.fukuoka.partTitle("fukuoka-yamaguchi", in: .traditionalChinese), "本州・山口")
        XCTAssertEqual(OverseasMap.fukuoka.partTitle("fukuoka-yamaguchi", in: .english), "Honshu · Yamaguchi")
        XCTAssertEqual(OverseasMap.fukuoka.partTitle("fukuoka-kagoshima", in: .japanese), "九州・鹿児島")

        // Offers, notes, confirmations, and bulk action labels in all three languages.
        XCTAssertEqual(MapPackChoices.offer(saga, status: .notAsked, carried: false, playing: false), .get)
        XCTAssertEqual(MapPackChoices.offer(saga, status: .downloaded, carried: false, playing: false), .remove)
        XCTAssertEqual(MapPackChoices.offer(saga, status: .downloaded, carried: false, playing: true), .inUse)
        XCTAssertEqual(MapPackChoices.offer(saga, status: .earlier, carried: false, playing: true), .update)
        XCTAssertEqual(MapPackChoices.offer(saga, status: .downloaded, carried: true, playing: false), .none)

        let zh = DisplayLanguage.traditionalChinese
        XCTAssertEqual(
            MapPackChoices.note(.get, saga, in: zh, megabytes: 31),
            "約 31 MB。在這個縣開局或擴建進入時會自動下載。"
        )
        XCTAssertEqual(
            MapPackChoices.note(.get, saga, in: zh),
            "在這個縣開局或擴建進入時會自動下載。"
        )
        XCTAssertNotEqual(
            MapPackChoices.note(.get, saga, in: .japanese, megabytes: 31),
            MapPackChoices.note(.get, saga, in: .english, megabytes: 31)
        )
        XCTAssertNotEqual(
            MapPackChoices.note(.update, saga, in: .japanese),
            MapPackChoices.note(.update, saga, in: .english)
        )
        XCTAssertTrue(MapPackChoices.confirmation(saga, in: zh).contains("九州・佐賀"))
        XCTAssertNotEqual(
            MapPackChoices.confirmation(saga, in: .japanese),
            MapPackChoices.confirmation(saga, in: .english)
        )
        XCTAssertEqual(MapPackChoices.downloadAllPartsTitle(in: zh), "下載全部縣市")
        XCTAssertEqual(MapPackChoices.removeAllPartsTitle(in: zh), "刪除選用縣市")
        XCTAssertEqual(MapPackChoices.prefecturePacksTitle(downloaded: 2, total: 7, in: zh), "各縣地圖包（2/7）")
        XCTAssertNotEqual(
            MapPackChoices.downloadAllPartsTitle(in: .japanese),
            MapPackChoices.downloadAllPartsTitle(in: .english)
        )
        XCTAssertNotEqual(
            MapPackChoices.removeAllPartsTitle(in: .japanese),
            MapPackChoices.removeAllPartsTitle(in: .english)
        )
        XCTAssertNotEqual(
            MapPackChoices.removeAllPartsConfirmation(.fukuoka, in: .japanese),
            MapPackChoices.removeAllPartsConfirmation(.fukuoka, in: .english)
        )
        XCTAssertNotEqual(
            MapPackChoices.prefecturePacksTitle(downloaded: 2, total: 7, in: .japanese),
            MapPackChoices.prefecturePacksTitle(downloaded: 2, total: 7, in: .english)
        )
    }
}
