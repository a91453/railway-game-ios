import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1812 (P0-A: F1 + F2): verifies the 24-hour same-version retry fuse
/// and deterministic manifest-vs-server mismatch short-circuit.
final class MapPackRetryFuseTests: XCTestCase {
    private var folders: [URL] = []

    override func tearDown() {
        for city in OverseasMap.allCases {
            MapPackDownloads.forget(city)
        }
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        folders = []
        super.tearDown()
    }

    private func defaults() throws -> UserDefaults {
        let name = "MapPackRetryFuseTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    private func date(_ offsetSeconds: TimeInterval = 0) -> Date {
        Date(timeIntervalSinceReferenceDate: 800_000_000 + offsetSeconds)
    }

    // MARK: - F1: 24-hour per-key retry fuse

    func testAutomaticCleanRetryIsCappedAtOnePerKeyPer24Hours() {
        var fuse = MapPackRetryFuse()
        let key = MapPackRetryFuse.Key(
            target: "fukuoka",
            version: 18,
            refusal: .incomplete("basemap.pmtiles"),
            listedBytes: 50_000_000,
            actualBytes: nil
        )
        let t0 = date(0)

        XCTAssertEqual(fuse.evaluate(key: key, kind: .automatic, now: t0), .allow)
        fuse.recordRefetch(key: key, kind: .automatic, now: t0)

        // Second automatic attempt within 24h is blocked, while manual retries still remain open.
        XCTAssertEqual(fuse.evaluate(key: key, kind: .automatic, now: date(60)), .blockAutomaticLimitReached)
        XCTAssertEqual(fuse.evaluate(key: key, kind: .manual, now: date(60)), .allow)
        XCTAssertNil(fuse.notice(target: "fukuoka", now: date(60)), "Settings says nothing until the manual cap or F2 trips")

        // Launch auto-fetch skips the same broken version within 24h.
        XCTAssertTrue(fuse.shouldSkipAutoFetchAtLaunch(
            target: "fukuoka",
            version: 18,
            refusal: .incomplete("basemap.pmtiles"),
            listedBytes: 50_000_000,
            actualBytes: nil,
            now: date(3_600)
        ))

        // After 24h elapses, automatic retry opens again.
        XCTAssertEqual(fuse.evaluate(key: key, kind: .automatic, now: date(86_400)), .allow)
        XCTAssertFalse(fuse.shouldSkipAutoFetchAtLaunch(
            target: "fukuoka",
            version: 18,
            refusal: .incomplete("basemap.pmtiles"),
            listedBytes: 50_000_000,
            actualBytes: nil,
            now: date(86_400)
        ))
    }

    func testManualFullRefetchIsCappedAtTwoPerKeyPer24HoursAndSaysTryTomorrow() {
        var fuse = MapPackRetryFuse()
        let key = MapPackRetryFuse.Key(
            target: "rovaniemi",
            version: 9,
            refusal: .damaged("heights.dat"),
            listedBytes: 3_500_000,
            actualBytes: 3_500_000
        )

        XCTAssertEqual(fuse.evaluate(key: key, kind: .manual, now: date(0)), .allow)
        fuse.recordRefetch(key: key, kind: .manual, now: date(0))
        XCTAssertNil(fuse.notice(target: "rovaniemi", now: date(10)))

        XCTAssertEqual(fuse.evaluate(key: key, kind: .manual, now: date(10)), .allow)
        fuse.recordRefetch(key: key, kind: .manual, now: date(10))
        XCTAssertEqual(fuse.notice(target: "rovaniemi", now: date(20)), .tryTomorrow, "a damaged download is no version mismatch")
        XCTAssertEqual(fuse.evaluate(key: key, kind: .manual, now: date(20)), .blockManualLimitReached)

        // Expires cleanly after 24 hours.
        XCTAssertNil(fuse.notice(target: "rovaniemi", now: date(86_401)))
        XCTAssertEqual(fuse.evaluate(key: key, kind: .manual, now: date(86_401)), .allow)
    }

    func testVersionBumpOrDifferentRefusalResetsFuseKey() {
        var fuse = MapPackRetryFuse()
        let v8 = MapPackRetryFuse.Key(
            target: "rovaniemi",
            version: 8,
            refusal: .incomplete("station_names.json"),
            listedBytes: 514,
            actualBytes: 670
        )
        fuse.recordRefetch(key: v8, kind: .automatic, now: date(0))
        fuse.recordRefetch(key: v8, kind: .manual, now: date(10))
        fuse.recordRefetch(key: v8, kind: .manual, now: date(20))
        XCTAssertEqual(fuse.evaluate(key: v8, kind: .automatic, now: date(30)), .blockAutomaticLimitReached)
        XCTAssertEqual(fuse.evaluate(key: v8, kind: .manual, now: date(30)), .blockManualLimitReached)

        // New server version v9 produces a fresh key and opens retries immediately.
        let v9 = MapPackRetryFuse.Key(
            target: "rovaniemi",
            version: 9,
            refusal: .incomplete("station_names.json"),
            listedBytes: 514,
            actualBytes: 670
        )
        XCTAssertEqual(fuse.evaluate(key: v9, kind: .automatic, now: date(30)), .allow)
        XCTAssertEqual(fuse.evaluate(key: v9, kind: .manual, now: date(30)), .allow)
        XCTAssertFalse(fuse.shouldSkipAutoFetchAtLaunch(
            target: "rovaniemi",
            version: 9,
            refusal: .incomplete("station_names.json"),
            listedBytes: 514,
            actualBytes: 670,
            now: date(30)
        ))

        // Different actualBytes also yields a distinct key.
        let fixedSize = MapPackRetryFuse.Key(
            target: "rovaniemi",
            version: 8,
            refusal: .incomplete("station_names.json"),
            listedBytes: 514,
            actualBytes: 600
        )
        XCTAssertEqual(fuse.evaluate(key: fixedSize, kind: .manual, now: date(30)), .allow)
    }

    func testResetAndUserDefaultsRoundTrip() throws {
        let defaults = try defaults()
        var fuse = MapPackRetryFuse()
        let fukuokaKey = MapPackRetryFuse.Key(target: "fukuoka", version: 18, refusal: .noManifest)
        let hkKey = MapPackRetryFuse.Key(target: "hongkong", version: 5, refusal: .noManifest)
        fuse.recordManifestMismatch(key: fukuokaKey, appVersion: "0.8.0 (178)", now: date(0))
        fuse.recordRefetch(key: hkKey, kind: .automatic, now: date(0))
        fuse.save(to: defaults)

        var loaded = MapPackRetryFuse.load(from: defaults)
        XCTAssertEqual(loaded, fuse)
        XCTAssertEqual(loaded.notice(target: "fukuoka", now: date(10)), .versionMismatch)

        loaded.reset(target: "fukuoka")
        loaded.save(to: defaults)
        let afterReset = MapPackRetryFuse.load(from: defaults)
        XCTAssertNil(afterReset.notice(target: "fukuoka", now: date(10)))
        XCTAssertTrue(afterReset.mismatchChecks.isEmpty)
        XCTAssertEqual(afterReset.evaluate(key: hkKey, kind: .automatic, now: date(10)), .blockAutomaticLimitReached)
    }

    // MARK: - F2: Manifest-vs-server mismatch short-circuit

    func testManifestServerMismatchTruthTable() {
        // Exact F2 case (decision 1792 station_names.json): pack.json matches bundled, file present & non-empty with different size.
        let mismatch = MapPackRefusalObservation(
            refusal: .incomplete("station_names.json"),
            manifestMatchedBundled: true,
            fileName: "station_names.json",
            listedBytes: 514,
            actualBytes: 670
        )
        XCTAssertTrue(mismatch.isManifestServerMismatch)

        let fuse = MapPackRetryFuse()
        let key = MapPackRetryFuse.Key(target: "rovaniemi", version: 9, observation: mismatch)
        XCTAssertEqual(fuse.evaluate(key: key, observation: mismatch, kind: .automatic, now: date(0)), .blockManifestMismatch)
        XCTAssertEqual(fuse.evaluate(key: key, observation: mismatch, kind: .manual, now: date(0)), .blockManifestMismatch)
        XCTAssertFalse(fuse.evaluate(key: key, observation: mismatch, kind: .manual, now: date(0)).allowsRefetch)

        // Not F2 when file is absent (actualBytes == nil) or empty (actualBytes == 0).
        XCTAssertFalse(MapPackRefusalObservation(
            refusal: .incomplete("station_names.json"),
            manifestMatchedBundled: true,
            fileName: "station_names.json",
            listedBytes: 514,
            actualBytes: nil
        ).isManifestServerMismatch)
        XCTAssertFalse(MapPackRefusalObservation(
            refusal: .incomplete("station_names.json"),
            manifestMatchedBundled: true,
            fileName: "station_names.json",
            listedBytes: 514,
            actualBytes: 0
        ).isManifestServerMismatch)

        // Not F2 when pack.json did not match bundled (older version on device).
        XCTAssertFalse(MapPackRefusalObservation(
            refusal: .incomplete("station_names.json"),
            manifestMatchedBundled: false,
            fileName: "station_names.json",
            listedBytes: 514,
            actualBytes: 670
        ).isManifestServerMismatch)

        // Not F2 for non-incomplete refusals.
        XCTAssertFalse(MapPackRefusalObservation(
            refusal: .damaged("heights.dat"),
            manifestMatchedBundled: true,
            fileName: "heights.dat",
            listedBytes: 3_500_000,
            actualBytes: 3_500_000
        ).isManifestServerMismatch)
        XCTAssertFalse(MapPackRefusalObservation(
            refusal: .differsFromBundled,
            manifestMatchedBundled: false
        ).isManifestServerMismatch)
    }

    // MARK: - Decision 1828 (L3-02): one check of the server a day, nothing removed

    /// A real mismatch: `pack.json` is the app's own, `station_names.json`
    /// is there at another size (decision 1792).
    private static let observedMismatch = MapPackRefusalObservation(
        refusal: .incomplete("station_names.json"),
        manifestMatchedBundled: true,
        fileName: "station_names.json",
        listedBytes: 514,
        actualBytes: 670
    )

    private static let observedKey = MapPackRetryFuse.Key(target: "rovaniemi", version: 9, observation: observedMismatch)

    /// Deleting stays blocked for the observed mismatch, whatever the time.
    private func assertNeverRemoved(_ fuse: MapPackRetryFuse, now: Date, line: UInt = #line) {
        for kind in [MapPackRetryFuse.Kind.automatic, .manual] {
            XCTAssertEqual(
                fuse.evaluate(key: Self.observedKey, observation: Self.observedMismatch, kind: kind, now: now),
                .blockManifestMismatch, line: line
            )
        }
    }

    func testObservedMismatchIsCheckedAgainOnlyOnceAfter24Hours() {
        XCTAssertTrue(Self.observedMismatch.isManifestServerMismatch)
        let app = "0.8.0 (179)"
        var fuse = MapPackRetryFuse()
        XCTAssertFalse(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: app, now: date(0)), "just seen: not asked again at once")
        fuse.recordManifestMismatch(key: Self.observedKey, appVersion: app, now: date(0))
        assertNeverRemoved(fuse, now: date(0))

        // Less than a day: blocked, and seeing it again at each launch does
        // not put the check off.
        for hours in [1.0, 12, 23] {
            let now = date(hours * 3_600)
            XCTAssertFalse(fuse.isMismatchRecheckDue(target: "rovaniemi", appVersion: app, now: now), "\(hours) h")
            XCTAssertFalse(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: app, now: now), "\(hours) h")
            fuse.recordManifestMismatch(key: Self.observedKey, appVersion: app, now: now)
        }
        XCTAssertFalse(fuse.isMismatchRecheckDue(target: "rovaniemi", appVersion: app, now: date(86_399)))

        // A day: one check, taken once; removing it is still blocked.
        XCTAssertTrue(fuse.isMismatchRecheckDue(target: "rovaniemi", appVersion: app, now: date(86_400)))
        XCTAssertTrue(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: app, now: date(86_400)))
        assertNeverRemoved(fuse, now: date(86_400))
        fuse.recordManifestMismatch(key: Self.observedKey, appVersion: app, now: date(86_401))
        XCTAssertFalse(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: app, now: date(86_402)))
        XCTAssertEqual(fuse.notice(target: "rovaniemi", now: date(86_402)), .versionMismatch)
        XCTAssertFalse(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: app, now: date(2 * 86_400 - 1)))
        XCTAssertTrue(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: app, now: date(2 * 86_400)))

        // Another map waits for its own.
        XCTAssertFalse(fuse.isMismatchRecheckDue(target: "hongkong", appVersion: app, now: date(9 * 86_400)))
    }

    func testObservedMismatchIsCheckedAgainOnceInANewAppVersion() {
        var fuse = MapPackRetryFuse()
        fuse.recordManifestMismatch(key: Self.observedKey, appVersion: "0.8.0 (179)", now: date(0))
        XCTAssertFalse(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: "0.8.0 (179)", now: date(60)))
        XCTAssertTrue(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: "0.8.0 (180)", now: date(120)))
        assertNeverRemoved(fuse, now: date(120))
        XCTAssertFalse(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: "0.8.0 (180)", now: date(180)), "once a version")
        XCTAssertTrue(fuse.claimMismatchRecheck(target: "rovaniemi", appVersion: "0.8.0 (180)", now: date(120 + 86_400)))
    }

    func testMismatchCheckSurvivesARestartAndAClockSetBack() throws {
        let defaults = try defaults()
        var fuse = MapPackRetryFuse()
        fuse.recordManifestMismatch(key: Self.observedKey, appVersion: "1.0 (1)", now: date(0))
        fuse.prune(now: date(2 * 86_400))
        XCTAssertTrue(fuse.records.isEmpty)
        fuse.save(to: defaults)
        let loaded = MapPackRetryFuse.load(from: defaults)
        XCTAssertEqual(loaded, fuse, "the wait is kept when no record is left")
        XCTAssertTrue(loaded.isMismatchRecheckDue(target: "rovaniemi", appVersion: "1.0 (1)", now: date(2 * 86_400)))
        XCTAssertTrue(loaded.isMismatchRecheckDue(target: "rovaniemi", appVersion: "1.0 (1)", now: date(-60)))
    }

    /// What 0.8.0 (178) stored holds no checks: its mismatch is checked at
    /// once, and its other records still count.
    func testReadsTheFuseDecision1812Stored() throws {
        let stored = """
        {"records":[
          {"key":{"target":"rovaniemi","version":9,"refusal":"incomplete:station_names.json","listedBytes":514,"actualBytes":670},
           "automaticCount":0,"manualCount":0,"firstRecordedAt":800000000,"lastRecordedAt":800000000,"manifestMismatch":true},
          {"key":{"target":"hongkong","version":5,"refusal":"noManifest"},
           "automaticCount":1,"manualCount":0,"firstRecordedAt":800000000,"lastRecordedAt":800000000,"manifestMismatch":false}
        ]}
        """
        let fuse = try JSONDecoder().decode(MapPackRetryFuse.self, from: Data(stored.utf8))
        XCTAssertEqual(fuse.records.count, 2)
        XCTAssertTrue(fuse.isMismatchRecheckDue(target: "rovaniemi", appVersion: "0.8.0 (179)", now: date(60)))
        XCTAssertFalse(fuse.isMismatchRecheckDue(target: "hongkong", appVersion: "0.8.0 (179)", now: date(60)))
        let hongKong = MapPackRetryFuse.Key(target: "hongkong", version: 5, refusal: .noManifest)
        XCTAssertEqual(fuse.evaluate(key: hongKong, kind: .automatic, now: date(60)), .blockAutomaticLimitReached)
    }

    // MARK: - Decision 1828 (L3-08): which note Settings shows

    func testOnlyAManifestMismatchSaysToWaitForTheNextGameUpdate() {
        func spent(_ refusal: MapPackDownloads.Refusal) -> MapPackRetryFuse {
            var fuse = MapPackRetryFuse()
            let key = MapPackRetryFuse.Key(target: "kansai", version: 3, refusal: refusal)
            for _ in 0 ..< MapPackRetryFuse.maxManualRefetches { fuse.recordRefetch(key: key, kind: .manual, now: date(0)) }
            return fuse
        }
        for refusal in [MapPackDownloads.Refusal.noManifest, .incomplete("basemap.pmtiles"), .damaged("heights.dat")] {
            XCTAssertEqual(spent(refusal).notice(target: "kansai", now: date(1)), .tryTomorrow, "\(refusal)")
        }
        XCTAssertEqual(spent(.differsFromBundled).notice(target: "kansai", now: date(1)), .versionMismatch)

        var both = spent(.noManifest)
        both.recordManifestMismatch(
            key: MapPackRetryFuse.Key(target: "kansai", version: 3, observation: Self.observedMismatch), appVersion: "1.0 (1)", now: date(1)
        )
        XCTAssertEqual(both.notice(target: "kansai", now: date(2)), .versionMismatch)
        XCTAssertNil(both.notice(target: "fukuoka", now: date(2)))
    }

    func testMapPackDownloadsCapturesObservationForManifestServerMismatchAndMissingFile() throws {
        let bundled = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi))
        let top = FileManager.default.temporaryDirectory.appendingPathComponent("f2-obs-\(UUID().uuidString)")
        folders.append(top)
        let copyRoot = top.appendingPathComponent("rovaniemi")
        try FileManager.default.createDirectory(at: top, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: bundled.root, to: copyRoot)

        // Mutate station_names.json length while leaving pack.json byte-identical to bundled.
        let stationURL = copyRoot.appendingPathComponent("station_names.json")
        var bytes = try Data(contentsOf: stationURL)
        let listed = Int64(bytes.count)
        bytes.append(contentsOf: Array("   ".utf8))
        try bytes.write(to: stationURL)

        let expected = try bundled.file("pack", "json")
        let refusal = MapPackDownloads.use(.rovaniemi, locators: [{ MapPack.place(of: $0, root: copyRoot) }], expected: expected)
        XCTAssertEqual(refusal, .incomplete("station_names.json"))
        let obs = try XCTUnwrap(MapPackDownloads.refusalObservation(.rovaniemi))
        XCTAssertTrue(obs.manifestMatchedBundled)
        XCTAssertEqual(obs.fileName, "station_names.json")
        XCTAssertEqual(obs.listedBytes, listed)
        XCTAssertEqual(obs.actualBytes, listed + 3)
        XCTAssertTrue(obs.isManifestServerMismatch)

        // Removing the file completely is NOT an F2 mismatch (genuine missing file).
        try FileManager.default.removeItem(at: stationURL)
        let missingRefusal = MapPackDownloads.use(.rovaniemi, locators: [{ MapPack.place(of: $0, root: copyRoot) }], expected: expected)
        XCTAssertEqual(missingRefusal, .incomplete("station_names.json"))
        let missingObs = try XCTUnwrap(MapPackDownloads.refusalObservation(.rovaniemi))
        XCTAssertTrue(missingObs.manifestMatchedBundled)
        XCTAssertNil(missingObs.actualBytes)
        XCTAssertFalse(missingObs.isManifestServerMismatch)
    }

    /// Decision 2613: -88404 has one clean retry a day by itself, whatever
    /// version the stale manifest names, and two at the player's word; a
    /// relaunch keeps the count, and a pack that came clears it.
    func testAFailedFetchHasOneCleanRetryByItself() throws {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let key = MapPackRetryFuse.Key.failedFetch(of: "kansai")
        var fuse = MapPackRetryFuse()
        XCTAssertEqual(fuse.claimRefetch(key: key, kind: .automatic, now: now), .allow)
        XCTAssertEqual(fuse.claimRefetch(key: key, kind: .automatic, now: now.addingTimeInterval(300)), .blockAutomaticLimitReached)
        XCTAssertEqual(fuse.records.map(\.automaticCount), [1], "a blocked one is not counted")

        fuse = try JSONDecoder().decode(MapPackRetryFuse.self, from: JSONEncoder().encode(fuse))
        XCTAssertEqual(fuse.claimRefetch(key: key, kind: .automatic, now: now.addingTimeInterval(3_600)), .blockAutomaticLimitReached)
        XCTAssertEqual(fuse.claimRefetch(key: .failedFetch(of: "fukuoka"), kind: .automatic, now: now), .allow, "each pack its own")
        for _ in 0 ..< MapPackRetryFuse.maxManualRefetches {
            XCTAssertEqual(fuse.claimRefetch(key: key, kind: .manual, now: now.addingTimeInterval(60)), .allow)
        }
        XCTAssertEqual(fuse.claimRefetch(key: key, kind: .manual, now: now.addingTimeInterval(60)), .blockManualLimitReached)
        XCTAssertNil(fuse.notice(target: "kansai", now: now.addingTimeInterval(61)), "the failure's own words say why")

        var nextDay = fuse
        XCTAssertEqual(nextDay.claimRefetch(key: key, kind: .automatic, now: now.addingTimeInterval(86_400)), .allow)
        fuse.reset(target: "kansai")
        XCTAssertEqual(fuse.claimRefetch(key: key, kind: .automatic, now: now.addingTimeInterval(400)), .allow)
    }

    /// Decision 2613: the iOS app asks the recovery rules and the fuse before
    /// it removes anything after a failed fetch.
    func testTheAppAsksBeforeItRemovesAPackItCouldNotFetch() throws {
        let downloader = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("RailwayGameApp/App/MapPackDownloader.swift"), encoding: .utf8
        )
        var rest = downloader[...]
        for step in [
            "MapPackRecovery.mayRemovePack(after: [initialText] + updateProblems)", "_ = removeCopies(target)",
            "MapPackRecovery.mayRemovePack(after: [initialText, latestText] + updateProblems)", "claimFailedFetchRetry(target, kind:",
            "_ = removeCopies(target)", "MapPackRecovery.mayRemovePack(after: [updateError]", "MapPackRecovery.stopsAsking(after: failure)",
            "return forStorage ? .stalled : ending", "self.stalled = stalled || MapPackRecovery.isTerminal(text)",
        ] {
            rest = rest[try XCTUnwrap(rest.range(of: step), step).upperBound...]
        }
    }

    func testMismatchNoteIsTrilingual() {
        let zh = MapPackRetryFuse.mismatchNote(in: .traditionalChinese)
        let en = MapPackRetryFuse.mismatchNote(in: .english)
        let ja = MapPackRetryFuse.mismatchNote(in: .japanese)
        XCTAssertEqual(zh, "這張地圖的下載資料和目前的遊戲版本對不上，重新下載也修不好。請等遊戲更新後再試。")
        XCTAssertEqual(en, "This map's download doesn't match this version of the game, so downloading it again won't fix it. Try again after the next game update.")
        XCTAssertEqual(ja, "この地図のダウンロードデータが今のゲームのバージョンと合わないため、再ダウンロードしても直りません。ゲームの更新後にもう一度お試しください。")
    }
}
