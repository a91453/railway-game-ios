import Foundation
import GameCore
@testable import GamePresentation
import XCTest

@MainActor
final class SaveMigrationIntegrityAdvisorTests: XCTestCase {
    private typealias Advisor = SaveMigrationIntegrityAdvisor
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    private func entry(
        _ id: String = "autosave.json", version: Int? = 130, bytes: Int? = 1_024, problem: SaveError? = nil
    ) -> SaveLibrary.Entry {
        SaveLibrary.Entry(
            id: id, kind: SaveLibrary.isAutosave(id) ? .autosave : .manual,
            savedAt: problem == nil ? date : nil, summary: nil, problem: problem,
            listedVersion: version, listedBytes: bytes
        )
    }

    func testEmptyListHidesCard() async {
        let result = await Advisor.report(entries: [], in: .english)
        XCTAssertNil(result)
    }

    func testCancelledSnapshotDoesNotPublishAReport() async {
        let entries = [entry()]
        let task = Task { await Advisor.report(entries: entries, in: .english) }
        task.cancel()
        let result = await task.value
        XCTAssertNil(result)
    }

    func testCurrentSaveAndExactLimitNeedNoMigrationOrBackup() async throws {
        XCTAssertEqual(SavedGame.currentVersion, 130)
        let result = await Advisor.report(entries: [entry(bytes: 33_554_432)], in: .english)
        let report = try XCTUnwrap(result)
        XCTAssertFalse(report.needsReview)
        XCTAssertTrue(report.title.contains("v130"))
        XCTAssertEqual(report.rows.first?.compatibility, "Save v130 · No migration needed")
        XCTAssertEqual(report.rows.first?.capacity, "Remaining until 32 MiB · 0 B")
        XCTAssertTrue(report.protection.hasPrefix("No earlier autosaves"))
        XCTAssertTrue(report.backupAdvice.contains("3 backups"))
        XCTAssertTrue(report.backupAdvice.contains("2 rotating autosaves"))
    }

    func testPreviewUsesEpochsAndStillRequiresSeparateBackup() async throws {
        let entries = [entry(), entry("autosave-2.json"), entry("autosave-1.json"), entry("early.json", version: 1)]
        let result = await Advisor.report(entries: entries, in: .traditionalChinese)
        let report = try XCTUnwrap(result)
        XCTAssertTrue(report.needsReview)
        XCTAssertEqual(report.rows.last?.compatibility, "請先備份，再逐步遷移 · v1 → v30 → v65 → v95 → v115 → v125 → v130")
        XCTAssertTrue(report.protection.contains("2 份"))
        let recent = await Advisor.report(entries: [entry(version: 126)], in: .english)
        XCTAssertEqual(recent?.rows.first?.compatibility, "Back up first, then migrate in stages · v126 → v130")
    }

    func testFutureLegacyOversizedAndUnreadableAreReportedIndependently() async throws {
        let entries = [
            entry("future.json", version: nil, problem: .newerVersion(131)),
            entry("large.json", bytes: 33_554_433),
            entry("old.json", version: 0),
            entry("missing.json", version: nil, bytes: nil, problem: .fileSystem),
        ]
        let result = await Advisor.report(entries: entries, in: .english)
        let report = try XCTUnwrap(result)
        XCTAssertEqual(report.rows.map(\.id), entries.map(\.id))
        XCTAssertTrue(report.rows.allSatisfy(\.needsReview))
        XCTAssertEqual(report.rows[0].compatibility, "Save v131 · Update the app to open it.")
        XCTAssertEqual(report.rows[1].capacity, "Over the 32 MiB limit by 1 B")
        XCTAssertEqual(report.rows[2].compatibility, "Save v0 · Unsupported version")
        XCTAssertEqual(report.rows[3].compatibility, "Save version unavailable")
        XCTAssertEqual(report.rows[3].capacity, "File size unavailable")
        XCTAssertNil(report.rows[3].fingerprint)
    }

    func testNumberedContinueManualAndProblemFilesDoNotInflateProtection() async throws {
        let entries = [
            entry("autosave-4.json"), entry(), entry("autosave-3.json", bytes: 33_554_433),
            entry("autosave-2.json", problem: .notASave), entry("save-a.json"),
        ]
        let result = await Advisor.report(entries: entries, in: .english)
        let report = try XCTUnwrap(result)
        XCTAssertTrue(try XCTUnwrap(report.rows.first).name.hasPrefix("Continue"))
        XCTAssertTrue(report.protection.hasPrefix("Basic protection"))
        XCTAssertTrue(report.protection.hasSuffix("1"))
        XCTAssertEqual(report.summary, "Saves to review · 2 of 5")
    }

    func testMetadataFNVIsStableAcrossLanguagesAndSensitiveToFileSize() async throws {
        let summary = SaveSummary(world: .newGame())
        func save(_ bytes: Int) -> SaveLibrary.Entry {
            SaveLibrary.Entry(
                id: "autosave.json", kind: .autosave, savedAt: date, summary: summary, problem: nil,
                listedVersion: 130, listedBytes: bytes
            )
        }
        // Independent FNV-1a vector: v130, autosave.json, minute 0, Unix 1700000000, 1024 B.
        for language in DisplayLanguage.allCases {
            let first = await Advisor.report(entries: [save(1_024)], in: language)
            let second = await Advisor.report(entries: [save(1_025)], in: language)
            let fingerprint = try XCTUnwrap(first?.rows.first?.fingerprint)
            XCTAssertTrue(fingerprint.hasSuffix("e6a2b7f2a692ce05"))
            XCTAssertNotEqual(try XCTUnwrap(second?.rows.first?.fingerprint), fingerprint)
        }
    }

    func testAllThreeLanguagesHaveDistinctNonemptyText() async throws {
        let entries = [entry(), entry("autosave-1.json"), entry("legacy.json", version: 30), entry("large.json", bytes: .max)]
        var translations: [[String]] = []
        for language in DisplayLanguage.allCases {
            let result = await Advisor.report(entries: entries, in: language)
            let report = try XCTUnwrap(result)
            var text = [report.title, report.summary, report.protection, report.backupAdvice, report.atomicWrite]
            text += report.rows.flatMap { [$0.compatibility, $0.capacity] }
            XCTAssertFalse(text.contains(where: \.isEmpty))
            translations.append(text)
        }
        for index in translations[0].indices {
            XCTAssertEqual(Set(translations.map { $0[index] }).count, 3)
        }
    }

    func testRealListingKeepsCachedHeaderMetadataAndAdvisorLeavesDiskUntouched() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = SaveLibrary(directory: directory)
        let world = GameWorld.newGame()
        try library.save(world, as: .autosave, at: date)
        _ = try library.saveAutosaveSlot(world, at: date.addingTimeInterval(-900))
        let file = try SaveLibrary.encode(world, at: date)
        let json = String(decoding: file, as: UTF8.self)
        for version in [125, 131] {
            let other = json.replacingOccurrences(of: #""saveVersion":130"#, with: #""saveVersion":\#(version)"#)
            try Data(other.utf8).write(to: directory.appendingPathComponent("save-\(version).json"))
        }
        func contents() throws -> [String: Data] {
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            return Dictionary(uniqueKeysWithValues: try files.map { ($0.lastPathComponent, try Data(contentsOf: $0)) })
        }
        let listed = library.entries()
        let reads = library.headersRead
        let before = try contents()
        let cached = library.entries()
        XCTAssertEqual(cached, listed)
        let result = await Advisor.report(entries: cached, in: .english)
        let report = try XCTUnwrap(result)
        XCTAssertEqual(report.rows.map(\.id), ["autosave.json", "autosave-1.json", "save-125.json", "save-131.json"])
        let remaining = 33_554_432 - (try XCTUnwrap(before["autosave.json"])).count
        XCTAssertTrue(report.rows[0].capacity.contains(remaining.groupedText))
        XCTAssertTrue(report.rows[2].compatibility.hasSuffix("v125 → v130"))
        XCTAssertTrue(report.rows[3].compatibility.contains("v131"))
        XCTAssertEqual(library.headersRead, reads)
        XCTAssertEqual(try contents(), before)
    }

    func testFractionalSecondTimestampProducesSameFingerprintAsWholeSecondAndGuardsNonFiniteDates() async throws {
        let summary = SaveSummary(world: .newGame())
        let fractional = SaveLibrary.Entry(
            id: "autosave.json", kind: .autosave,
            savedAt: Date(timeIntervalSince1970: 1_700_000_000.789),
            summary: summary, problem: nil, listedVersion: 130, listedBytes: 1_024
        )
        let nonFinite = SaveLibrary.Entry(
            id: "bad-date.json", kind: .manual,
            savedAt: Date(timeIntervalSince1970: .infinity),
            summary: summary, problem: nil, listedVersion: 130, listedBytes: 1_024
        )
        let reportResult = await Advisor.report(entries: [fractional, nonFinite], in: .english)
        let report = try XCTUnwrap(reportResult)
        let fingerprint = try XCTUnwrap(report.rows[0].fingerprint)
        XCTAssertTrue(fingerprint.hasSuffix("e6a2b7f2a692ce05"), fingerprint)
        XCTAssertNil(report.rows[1].fingerprint)
    }

    func testImmediateEntriesFromSaveRenameAndAutosaveSlotCarryMetadataAndFingerprint() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = SaveLibrary(directory: directory)
        let world = GameWorld.newGame()
        let fractionalDate = Date(timeIntervalSince1970: 1_700_000_000.456)

        let manual = try library.save(world, as: .manual, at: fractionalDate)
        let named = try library.save(world, as: .manual, at: fractionalDate.addingTimeInterval(60), named: "Main")
        let renamed = try library.rename(manual, to: "Renamed")
        let slot = try library.saveAutosaveSlot(world, at: fractionalDate.addingTimeInterval(-900)).entry

        for item in [manual, named, renamed, slot] {
            let fileBytes = try Data(contentsOf: directory.appendingPathComponent(item.id)).count
            XCTAssertEqual(item.listedVersion, SavedGame.currentVersion)
            XCTAssertEqual(item.listedBytes, fileBytes)
        }

        let immediateResult = await Advisor.report(entries: [slot, named, renamed], in: .english)
        let immediate = try XCTUnwrap(immediateResult)
        XCTAssertFalse(immediate.needsReview)
        for row in immediate.rows {
            XCTAssertTrue(row.compatibility.contains("No migration needed"), row.compatibility)
            XCTAssertFalse(row.capacity.contains("unavailable"), row.capacity)
            XCTAssertNotNil(row.fingerprint)
        }

        let listedResult = await Advisor.report(entries: library.entries(), in: .english)
        let listed = try XCTUnwrap(listedResult)
        let listedByID = Dictionary(uniqueKeysWithValues: listed.rows.map { ($0.id, $0.fingerprint) })
        for row in immediate.rows {
            XCTAssertEqual(row.fingerprint, listedByID[row.id] ?? nil)
        }
    }
}
