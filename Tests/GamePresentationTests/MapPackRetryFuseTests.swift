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
        XCTAssertFalse(fuse.isTrippedForDisplay(target: "fukuoka", now: date(60)), "Settings mismatch banner stays off until manual cap or F2 trips")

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

    func testManualFullRefetchIsCappedAtTwoPerKeyPer24HoursAndTripsDisplayBanner() {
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
        XCTAssertFalse(fuse.isTrippedForDisplay(target: "rovaniemi", now: date(10)))

        XCTAssertEqual(fuse.evaluate(key: key, kind: .manual, now: date(10)), .allow)
        fuse.recordRefetch(key: key, kind: .manual, now: date(10))
        XCTAssertTrue(fuse.isTrippedForDisplay(target: "rovaniemi", now: date(20)))
        XCTAssertEqual(fuse.evaluate(key: key, kind: .manual, now: date(20)), .blockManualLimitReached)

        // Expires cleanly after 24 hours.
        XCTAssertFalse(fuse.isTrippedForDisplay(target: "rovaniemi", now: date(86_401)))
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
        fuse.recordManifestMismatch(key: fukuokaKey, now: date(0))
        fuse.recordRefetch(key: hkKey, kind: .automatic, now: date(0))
        fuse.save(to: defaults)

        var loaded = MapPackRetryFuse.load(from: defaults)
        XCTAssertEqual(loaded, fuse)
        XCTAssertTrue(loaded.isTrippedForDisplay(target: "fukuoka", now: date(10)))

        loaded.reset(target: "fukuoka")
        loaded.save(to: defaults)
        let afterReset = MapPackRetryFuse.load(from: defaults)
        XCTAssertFalse(afterReset.isTrippedForDisplay(target: "fukuoka", now: date(10)))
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

    func testMismatchNoteIsTrilingual() {
        let zh = MapPackRetryFuse.mismatchNote(in: .traditionalChinese)
        let en = MapPackRetryFuse.mismatchNote(in: .english)
        let ja = MapPackRetryFuse.mismatchNote(in: .japanese)
        XCTAssertEqual(zh, "這張地圖的下載資料和目前的遊戲版本對不上，重新下載也修不好。請等遊戲更新後再試。")
        XCTAssertEqual(en, "This map's download doesn't match this version of the game, so downloading it again won't fix it. Try again after the next game update.")
        XCTAssertEqual(ja, "この地図のダウンロードデータが今のゲームのバージョンと合わないため、再ダウンロードしても直りません。ゲームの更新後にもう一度お試しください。")
    }
}
