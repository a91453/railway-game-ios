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

    // MARK: - F4: Per-pack 2× manifest and 450 MB app-wide daily budget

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
        // Another pack still has room under the 450 MB app-wide ceiling.
        XCTAssertTrue(budget.canWrite(bytes: 15_000_000, pack: "rovaniemi", manifestBytes: 15_600_000, now: day1))
    }

    func testAppWideDailyCapEnforces450MegabytesAcrossPacks() throws {
        var budget = MapPackCopyBudget()
        let day1 = try utcDate(year: 2026, month: 12, day: 22)

        XCTAssertEqual(MapPackCopyBudget.appWideDailyLimitBytes, 450_000_000)
        budget.recordWrite(bytes: 200_000_000, pack: "fukuoka", now: day1)
        budget.recordWrite(bytes: 200_000_000, pack: "kansai", now: day1)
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
        budget.recordWrite(bytes: 450_000_000, pack: "fukuoka", now: day1)
        budget.save(to: defaults)

        var loaded = MapPackCopyBudget.load(from: defaults)
        XCTAssertEqual(loaded.bytesWritten(for: "fukuoka", now: day1), 450_000_000)
        XCTAssertTrue(loaded.isExhausted(pack: "fukuoka", manifestBytes: 100_000_000, now: day1))

        // Next UTC day resets counters cleanly.
        XCTAssertEqual(loaded.bytesWritten(for: "fukuoka", now: day2), 0)
        XCTAssertFalse(loaded.isExhausted(pack: "fukuoka", manifestBytes: 100_000_000, now: day2))
        XCTAssertTrue(loaded.canWrite(bytes: 100_000_000, pack: "fukuoka", manifestBytes: 100_000_000, now: day2))
        XCTAssertEqual(loaded.appWideBytes, 0)
        XCTAssertEqual(loaded.dayKey, "2026-12-23")
    }

    // MARK: - F5: Unused copy 24-hour retention

    func testUnusedCopyPruningWaits24Hours() throws {
        let modified = try utcDate(year: 2026, month: 12, day: 22, hour: 10)
        XCTAssertFalse(MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: modified, now: modified.addingTimeInterval(3_600)))
        XCTAssertFalse(MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: modified, now: modified.addingTimeInterval(86_399)))
        XCTAssertTrue(MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: modified, now: modified.addingTimeInterval(86_400)))
        XCTAssertTrue(MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: nil, now: modified))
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

    // MARK: - Source guards for iOS app target (`MapPackDownloader.swift`)

    func testCopierChecksFstatAndCopyBudgetBeforeWriting() throws {
        let downloader = try Self.source("RailwayGameApp/App/MapPackDownloader.swift")
        XCTAssertTrue(downloader.contains("Darwin.fstat(descriptor.rawValue, &st)"), "F3: Copier must inspect source size via fstat")
        XCTAssertTrue(downloader.contains("existingSize == sourceSize"), "F3: Copier must reuse matching-size local copies without rewriting")
        XCTAssertTrue(downloader.contains("MapPackDownloader.canCopyBytes("), "F4: Copier must check daily byte budget before writing")
        XCTAssertTrue(downloader.contains("MapPackDownloader.recordCopiedBytes("), "F4: Copier must record written bytes in daily budget")
        XCTAssertTrue(downloader.contains("copier.removeCopiesIfOlderThan()"), "F5: unused copies stay retained for 24h on non-Copier success")
        XCTAssertTrue(downloader.contains("evaluateRetryFuse("), "F1/F2: downloader must consult MapPackRetryFuse before refetches")
        XCTAssertTrue(downloader.contains("shouldSkipAutoFetchAtLaunch("), "F1/F2: launch must skip auto-fetching tripped targets")
    }
}
