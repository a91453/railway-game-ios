import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1812 (P0-B: F3 + F4 + F5): verifies the daily copy byte budget,
/// unused-copy 24-hour retention policy, manifest byte-size helpers, and
/// source-guard invariants on `MapPackDownloader.Copier`.
final class MapPackCopyBudgetTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let name = "MapPackCopyBudgetTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    private func utcDate(year: Int, month: Int, day: Int, hour: Int = 12) throws -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        return try XCTUnwrap(MapPackCopyBudget.utcCalendar.date(from: components))
    }

    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: - F4: Per-pack 2× manifest and 800 MB app-wide daily budget

    func testPerPackCapEnforcesTwiceManifestBytes() throws {
        var budget = MapPackCopyBudget()
        let day1 = try utcDate(year: 2026, month: 12, day: 22)
        let manifestBytes: Int64 = 100_000_000 // 100 MB -> 200 MB/day cap

        XCTAssertTrue(budget.canWrite(bytes: 100_000_000, pack: "fukuoka", manifestBytes: manifestBytes, now: day1))
        budget.recordWrite(bytes: 100_000_000, pack: "fukuoka", now: day1)
        XCTAssertFalse(budget.isExhausted(pack: "fukuoka", manifestBytes: manifestBytes, now: day1))

        XCTAssertTrue(budget.canWrite(bytes: 100_000_000, pack: "fukuoka", manifestBytes: manifestBytes, now: day1))
        budget.recordWrite(bytes: 100_000_000, pack: "fukuoka", now: day1)
        XCTAssertTrue(budget.isExhausted(pack: "fukuoka", manifestBytes: manifestBytes, now: day1))

        // Even 1 extra byte for this pack is blocked today.
        XCTAssertFalse(budget.canWrite(bytes: 1, pack: "fukuoka", manifestBytes: manifestBytes, now: day1))
        // Another pack still has room under the 800 MB app-wide ceiling.
        XCTAssertTrue(budget.canWrite(bytes: 15_000_000, pack: "rovaniemi", manifestBytes: 15_600_000, now: day1))
    }

    func testAppWideDailyCapEnforces800MegabytesAcrossPacks() throws {
        var budget = MapPackCopyBudget()
        let day1 = try utcDate(year: 2026, month: 12, day: 22)

        XCTAssertEqual(MapPackCopyBudget.appWideDailyLimitBytes, 800_000_000)
        XCTAssertEqual(MapPackCopyBudget.perPackMultiplier, 2)
        budget.recordWrite(bytes: 400_000_000, pack: "fukuoka", now: day1)
        budget.recordWrite(bytes: 350_000_000, pack: "kansai", now: day1)
        XCTAssertTrue(budget.canWrite(bytes: 50_000_000, pack: "fukuoka-kumamoto", manifestBytes: 50_000_000, now: day1))
        XCTAssertFalse(budget.canWrite(bytes: 50_000_001, pack: "fukuoka-kumamoto", manifestBytes: 50_000_000, now: day1))

        budget.recordWrite(bytes: 50_000_000, pack: "fukuoka-kumamoto", now: day1)
        XCTAssertTrue(budget.isExhausted(pack: "hongkong", manifestBytes: 22_000_000, now: day1))
        XCTAssertFalse(budget.canWrite(bytes: 1, pack: "hongkong", manifestBytes: 22_000_000, now: day1))
    }

    func testBudgetResetsOnNextCalendarDayAndPersistsInUserDefaults() throws {
        let defaults = try defaults()
        let day1 = try utcDate(year: 2026, month: 12, day: 22, hour: 23)
        let day2 = try utcDate(year: 2026, month: 12, day: 23, hour: 0)

        var budget = MapPackCopyBudget()
        budget.recordWrite(bytes: 800_000_000, pack: "fukuoka", now: day1)
        budget.save(to: defaults)

        var loaded = MapPackCopyBudget.load(from: defaults)
        XCTAssertEqual(loaded.bytesWritten(for: "fukuoka", now: day1), 800_000_000)
        XCTAssertTrue(loaded.isExhausted(pack: "fukuoka", manifestBytes: 100_000_000, now: day1))

        // Next UTC day resets counters cleanly.
        XCTAssertEqual(loaded.bytesWritten(for: "fukuoka", now: day2), 0)
        XCTAssertFalse(loaded.isExhausted(pack: "fukuoka", manifestBytes: 100_000_000, now: day2))
        XCTAssertTrue(loaded.canWrite(bytes: 100_000_000, pack: "fukuoka", manifestBytes: 100_000_000, now: day2))
        XCTAssertEqual(loaded.appWideBytes, 0)
        XCTAssertEqual(loaded.dayKey, "2026-12-23")
    }

    // MARK: - Decision 2266: every pack of a release in one day

    /// The packs as shipped, copied one after another as the app does: what
    /// 0.8.0 (182) stopped at 444 MB of 600, with nothing wrong.
    func testEveryShippedPackCopiesInOneDay() throws {
        var budget = MapPackCopyBudget()
        let day = try utcDate(year: 2026, month: 12, day: 26)
        var total: Int64 = 0
        for city in [OverseasMap.fukuoka, .kansai, .hongKong, .rovaniemi] {
            let manifest = try XCTUnwrap(HongKongRailwaysTests.pack(city)).file("pack", "json")
            let whole = [(city.packFolder, MapPackDownloads.baseBytes(listedIn: manifest) + Int64(manifest.count))]
                + city.partFolders.map { ($0, MapPackDownloads.partBytes($0, listedIn: manifest)) }
            for (folder, bytes) in whole {
                XCTAssertGreaterThan(bytes, 0, folder)
                XCTAssertTrue(budget.canWrite(bytes: bytes, pack: folder, manifestBytes: bytes, now: day), folder)
                budget.recordWrite(bytes: bytes, pack: folder, now: day)
                total += bytes
            }
        }
        XCTAssertEqual(budget.appWideBytes, total)
        XCTAssertGreaterThan(total, 450_000_000, "what the limit before decision 2266 cut off")
        XCTAssertLessThan(total, MapPackCopyBudget.appWideDailyLimitBytes, "raise the limit, or split the release, before the packs outgrow it")

        // A pack that keeps failing is still held to twice its size.
        let manifest = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi)).file("pack", "json")
        let whole = MapPackDownloads.baseBytes(listedIn: manifest) + Int64(manifest.count)
        XCTAssertTrue(budget.canWrite(bytes: whole, pack: "rovaniemi", manifestBytes: whole, now: day))
        budget.recordWrite(bytes: whole, pack: "rovaniemi", now: day)
        XCTAssertFalse(budget.canWrite(bytes: whole, pack: "rovaniemi", manifestBytes: whole, now: day))
        XCTAssertLessThan(budget.appWideBytes, MapPackCopyBudget.appWideDailyLimitBytes)
    }

    // MARK: - F5: Unused copy 24-hour retention

    func testUnusedCopyPruningWaits24Hours() throws {
        let modified = try utcDate(year: 2026, month: 12, day: 22, hour: 10)
        XCTAssertFalse(MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: modified, now: modified.addingTimeInterval(3_600)))
        XCTAssertFalse(MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: modified, now: modified.addingTimeInterval(86_399)))
        XCTAssertTrue(MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: modified, now: modified.addingTimeInterval(86_400)))
        XCTAssertTrue(MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: nil, now: modified))
    }

    // MARK: - Decision 1828 (L3-01): an update fits whole, or is not begun

    func testUpdateThatDoesNotFitWholeIsRefusedBeforeAnyCopyGoes() throws {
        var budget = MapPackCopyBudget()
        let day1 = try utcDate(year: 2026, month: 12, day: 22)
        let day2 = try utcDate(year: 2026, month: 12, day: 23)
        let whole: Int64 = 104_000_000
        budget.recordWrite(bytes: 730_000_000, pack: "kansai", now: day1)

        // Its first file alone would fit, and the old copies would be gone
        // for it; the whole pack does not.
        XCTAssertTrue(budget.canWrite(bytes: 60_000, pack: "fukuoka", manifestBytes: whole, now: day1))
        XCTAssertFalse(budget.canWrite(bytes: whole, pack: "fukuoka", manifestBytes: whole, now: day1))
        XCTAssertTrue(budget.canWrite(bytes: whole, pack: "fukuoka", manifestBytes: whole, now: day2))
    }

    func testBytesToUpdateCountsWhatIsLeftOfTheSameFolder() {
        let listed: [String: Int64] = [
            "basemap.pmtiles": 1_000, "heights.dat": 500,
            "fukuoka-saga/basemap.pmtiles": 90, "fukuoka-saga/buildings.pmtiles": 40, "fukuoka-saga/road_levels.dat": 7,
            "fukuoka-oita/basemap.pmtiles": 10_000,
        ]
        let held: [String: Int64] = ["fukuoka-saga/basemap.pmtiles": 80, "fukuoka-saga/buildings.pmtiles": 40, "heights.dat": 500]
        func bytes(_ name: String, _ own: Int64) -> Int64 {
            MapPackCopyBudget.bytesToUpdate(name, bytes: own, listed: listed) { held[$0] }
        }
        XCTAssertEqual(bytes("fukuoka-saga/basemap.pmtiles", 90), 97, "with the road levels not held yet, not the buildings held")
        XCTAssertEqual(bytes("heights.dat", 500), 1_500, "a file of the base pack counts the base pack alone")
        XCTAssertEqual(MapPackCopyBudget.bytesToUpdate("heights.dat", bytes: 500, listed: [:]) { _ in nil }, 500)
    }

    // MARK: - Decision 1828 (L3-06): whole copies of the right version

    func testCopyCutShortIsNotWhole() {
        XCTAssertTrue(MapPackCopyBudget.isWholeCopy(writtenBytes: 514, sourceBytes: 514))
        XCTAssertFalse(MapPackCopyBudget.isWholeCopy(writtenBytes: 513, sourceBytes: 514))
        XCTAssertFalse(MapPackCopyBudget.isWholeCopy(writtenBytes: 515, sourceBytes: 514))
        XCTAssertTrue(MapPackCopyBudget.isWholeCopy(writtenBytes: 514, sourceBytes: nil))
    }

    func testHeldCopyOfTheSameSizeFromAnotherVersionIsCompared() {
        func held(_ heldBytes: Int64?, _ sourceBytes: Int64?, _ heldVersion: Int?, _ currentVersion: Int?) -> MapPackCopyBudget.HeldCopy {
            MapPackCopyBudget.heldCopy(heldBytes: heldBytes, sourceBytes: sourceBytes, heldVersion: heldVersion, currentVersion: currentVersion)
        }
        XCTAssertEqual(held(100, 100, 9, 9), .reuse)
        XCTAssertEqual(held(100, 100, 9, 10), .compareContents)
        XCTAssertEqual(held(100, 100, nil, 10), .compareContents, "copied before the version was kept")
        XCTAssertEqual(held(100, 100, 9, nil), .reuse, "the system does not say its version")
        XCTAssertEqual(held(100, 100, nil, nil), .reuse)
        XCTAssertEqual(held(100, 101, 9, 9), .replace)
        XCTAssertEqual(held(nil, 100, nil, 9), .replace)
        XCTAssertEqual(held(100, nil, 9, 9), .replace)
        XCTAssertEqual(held(0, 0, 9, 9), .replace)
    }

    func testOnlyEarlierLaunchesStagingsAreLeftovers() {
        let run = "RUN"
        let own = MapPackCopyBudget.stagingName(run: run)
        let earlier = MapPackCopyBudget.stagingName(run: "BEFORE")
        let decision1812 = "staging-\(UUID().uuidString)"
        XCTAssertNotEqual(own, MapPackCopyBudget.stagingName(run: run))
        XCTAssertEqual(MapPackCopyBudget.leftoverStagings(among: ["MapPacks", own, earlier, decision1812], run: run), [earlier, decision1812])
    }

    // MARK: - Manifest byte helpers & trilingual copy

    func testManifestBaseAndPartBytesMatchShippedFukuokaPack() throws {
        let fukuoka = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka))
        let manifest = try fukuoka.file("pack", "json")
        let baseBytes = MapPackDownloads.baseBytes(listedIn: manifest)
        XCTAssertGreaterThan(baseBytes, 50_000_000)
        let sagaBytes = MapPackDownloads.partBytes("fukuoka-saga", listedIn: manifest)
        XCTAssertGreaterThan(sagaBytes, 5_000_000)
        let listedSum = MapPackDownloads.listedFileSizes(in: manifest).values.reduce(Int64(0), +)
        let partsSum = OverseasMap.fukuoka.partFolders.reduce(Int64(0)) { $0 + MapPackDownloads.partBytes($1, listedIn: manifest) }
        XCTAssertEqual(baseBytes + partsSum, listedSum)
    }

    func testExhaustedNoteIsTrilingual() {
        let zh = MapPackCopyBudget.exhaustedNote(in: .traditionalChinese)
        let en = MapPackCopyBudget.exhaustedNote(in: .english)
        let ja = MapPackCopyBudget.exhaustedNote(in: .japanese)
        XCTAssertEqual(zh, "今天已重試多次，暫停複製地圖資料。請明天再試。")
        XCTAssertEqual(en, "Too many map retries today. Copy paused until tomorrow.")
        XCTAssertEqual(ja, "本日の地図データの再試行上限に達したため、コピーを一時停止しています。明日もう一度お試しください。")
    }

    func testDailyCopyLimitNoteIsTrilingualAndSaysNothingOfRetries() {
        XCTAssertEqual(MapPackCopyBudget.dailyCopyLimitNote(in: .traditionalChinese), "今日地圖複製額度已達上限，剩餘更新請明天再試。")
        XCTAssertEqual(MapPackCopyBudget.dailyCopyLimitNote(in: .english), "Daily map copy limit reached. Remaining updates will resume tomorrow.")
        XCTAssertEqual(MapPackCopyBudget.dailyCopyLimitNote(in: .japanese), "本日の地図データのコピー上限に達しました。残りの更新は明日再開します。")
    }

    // MARK: - Source guards for iOS app target (`MapPackDownloader.swift`)

    func testCopierChecksFstatAndCopyBudgetBeforeWriting() throws {
        let downloader = try Self.source("RailwayGameApp/App/MapPackDownloader.swift")
        XCTAssertTrue(downloader.contains("Darwin.fstat(descriptor.rawValue, &st)"), "F3: Copier must inspect source size via fstat")
        XCTAssertTrue(downloader.contains("MapPackCopyBudget.heldCopy("), "F3: Copier must reuse matching-size local copies without rewriting")
        XCTAssertTrue(downloader.contains("MapPackDownloader.canCopyBytes("), "F4: Copier must check daily byte budget before writing")
        XCTAssertTrue(downloader.contains("MapPackDownloader.recordCopiedBytes("), "F4: Copier must record written bytes in daily budget")
        XCTAssertTrue(downloader.contains("copier.removeCopiesIfOlderThan()"), "F5: unused copies stay retained for 24h on non-Copier success")
        XCTAssertTrue(downloader.contains("evaluateRetryFuse("), "F1/F2: downloader must consult MapPackRetryFuse before refetches")
        XCTAssertTrue(downloader.contains("shouldSkipAutoFetchAtLaunch("), "F1/F2: launch must skip auto-fetching tripped targets")
    }
    /// Decision 1828: the order of the steps the iOS app takes, which no
    /// Linux test can run.
    func testDownloaderKeepsCopiesWhenTheBudgetIsUsedUp() throws {
        let downloader = try Self.source("RailwayGameApp/App/MapPackDownloader.swift")
        func position(_ text: String, after start: String.Index? = nil) throws -> String.Index {
            try XCTUnwrap(downloader.range(of: text, range: (start ?? downloader.startIndex) ..< downloader.endIndex)?.lowerBound, text)
        }
        // L3-01 & Decision 2557 (P1-5): a new `pack.json` checks storage
        // admission and daily copy budget for the whole pack, then atomically
        // stages and swaps the directory instead of calling `removeCopies()`
        // before the new files are written.
        let manifest = try position("if name == \"pack.json\" {")
        let storageCheck = try position("MapPackAtomicInstaller.evaluateCopyAdmission(", after: manifest)
        let precheck = try position("canCopyBytes(wholeBytes", after: storageCheck)
        let atomicInstall = try position("MapPackAtomicInstaller.installDirectoryAtomically(", after: precheck)
        let afterManifest = try position("switch MapPackCopyBudget.heldCopy(", after: atomicInstall)
        XCTAssertLessThan(precheck, atomicInstall)
        XCTAssertFalse(
            downloader[manifest ..< afterManifest].contains("removeCopies()"),
            "Decision 2557: pack.json replacement must stage atomically instead of deleting existing copies upfront"
        )
        // L3-01: both ways of removing a refused pack and fetching it whole
        // stop when a file was missing only for want of budget.
        XCTAssertTrue(downloader.contains("if refetch, !refetched, !keptForBudget,"))
        XCTAssertTrue(downloader.contains("if missingAfterEnsure, !refetched, !fuseBlocked, !keptForBudget,"))
        XCTAssertEqual(downloader.components(separatedBy: "mayRemoveForRefetch(target)").count - 1, 4, "each of the four removals asks first")
        XCTAssertEqual(downloader.components(separatedBy: "forgetForCleanRetry(target)\n").count - 1, 4)
        // L3-02: the check of the server removes nothing.
        let recheck = try position("claimMismatchRecheck(target)\n")
        let next = try position("// DEBUG-138", after: recheck)
        let body = downloader[recheck ..< next]
        XCTAssertTrue(body.contains("ensure(ids, for: target, latest: true)"))
        for removal in ["removePack", "removeCopies", "forgetForCleanRetry"] { XCTAssertFalse(body.contains(removal), removal) }
        // L3-06: a copy cut short never takes the file's name; leftovers go at launch.
        let copied = try position("let writtenBytes = try write(opened, to: staging)")
        let checked = try position("isWholeCopy(writtenBytes: writtenBytes", after: copied)
        XCTAssertLessThan(checked, try position("try putInPlace(staging", after: copied))
        XCTAssertTrue(downloader.contains("            removeLeftoverStagings()\n"))
        // L3-08: which of the two notes the settings show.
        XCTAssertTrue(downloader.contains("noteFuseBlocked(target, notice == .versionMismatch)"))
        XCTAssertTrue(downloader.contains("noteRetryLimitReached(target, notice == .tryTomorrow)"))
        XCTAssertFalse(downloader.contains("noteCopyBudgetExceeded(target, notice"), "decision 2266: retries are not the copy budget")
    }

    /// Decision 2266: the last step of a fetch and the settings' rows, which
    /// no Linux test can run.
    func testAPackShortOfTheBudgetIsNeverSaidToBeUnusable() throws {
        let downloader = try Self.source("RailwayGameApp/App/MapPackDownloader.swift")
        XCTAssertTrue(downloader.contains("note(target, .notTaken(refusal, outOfCopyBudget: taken.outOfCopyBudget))"))
        XCTAssertFalse(downloader.contains("note(target, .refused("), "a fetch says so only through notTaken")
        let settings = try Self.source("RailwayGameApp/Views/SettingsView.swift")
        XCTAssertTrue(settings.contains("MapPackChoices.pauseNote(city, status: status, in: language)"))
        XCTAssertTrue(settings.contains("MapPackChoices.pauseNote(part, status: status, in: language)"))
        XCTAssertFalse(settings.contains("isCopyBudgetExceeded"), "pauseNote decides, so no note stands beside a download under way")
    }
}
