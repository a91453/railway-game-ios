import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2557 (P1-5 + P1-7): verifies pre-download / pre-copy storage
/// admission checks, atomic staged directory / file replacement (failure never
/// deletes an existing working pack), zero-PII diagnostic sanitization, and
/// iOS app wiring guards.
final class MapPackAtomicInstallerTests: XCTestCase {
    private var workspace: URL!

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    override func setUpWithError() throws {
        workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("MapPackAtomicInstallerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workspace {
            try? FileManager.default.removeItem(at: workspace)
        }
    }

    private func writeText(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func stagingEntries(in directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("staging-") }
    }

    // MARK: - Pre-download & pre-copy storage admission (OfflineMapCacheBudgetEngine)

    func testOfflineFailsFastEvenWithAbundantFreeSpace() {
        let verdict = MapPackAtomicInstaller.evaluateDownloadAdmission(
            city: .fukuoka,
            freeBytes: 100 * OfflineMapCacheBudgetSpec.gibibyte,
            network: .offline
        )
        XCTAssertEqual(verdict, .blockedOffline)
    }

    func testInsufficientDiskSpaceBlocksWithExactShortfall() throws {
        let manifest = try XCTUnwrap(OfflineMapCacheBudgetSpec.manifest(for: .fukuoka))
        let required = OfflineMapCacheBudgetEngine.requiredFreeBytes(for: manifest)
        let verdict = MapPackAtomicInstaller.evaluateDownloadAdmission(
            city: .fukuoka,
            freeBytes: required - 12_345,
            network: .wifi
        )
        XCTAssertEqual(verdict, .blockedInsufficientSpace(shortfallBytes: 12_345))

        let exact = MapPackAtomicInstaller.evaluateDownloadAdmission(
            city: .fukuoka,
            freeBytes: required,
            network: .wifi
        )
        XCTAssertEqual(exact, .allowed)
    }

    func testCopyAdmissionEnforcesReserveFloorForLocalWrites() {
        let reserve = OfflineMapCacheBudgetSpec.osReserveFloorBytes
        let copyBytes: Int64 = 50_000_000
        let blocked = MapPackAtomicInstaller.evaluateCopyAdmission(
            city: .hongKong,
            requiredBytes: copyBytes,
            freeBytes: reserve + copyBytes - 1,
            isFullPack: false
        )
        XCTAssertEqual(blocked, .blockedInsufficientSpace(shortfallBytes: 1))

        let allowed = MapPackAtomicInstaller.evaluateCopyAdmission(
            city: .hongKong,
            requiredBytes: copyBytes,
            freeBytes: reserve + copyBytes,
            isFullPack: false
        )
        XCTAssertEqual(allowed, .allowed)
    }

    // MARK: - Decision 2580: the real size, and the room a broken pack gives back

    /// A whole pack's size as the downloader reads it: the files of the base
    /// pack its `pack.json` lists, and the `pack.json` itself.
    private func realBytes(_ city: OverseasMap) throws -> Int64 {
        let manifest = try Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/\(city.packFolder)/pack.json"))
        return MapPackDownloads.baseBytes(listedIn: manifest) + Int64(manifest.count)
    }

    func testAWholePackIsJudgedByItsRealSize() throws {
        let reserve = OfflineMapCacheBudgetSpec.osReserveFloorBytes
        let free: Int64 = 1_200_000_000
        for city in [OverseasMap.rovaniemi, .hongKong, .fukuoka, .kansai] {
            let bytes = try realBytes(city)
            XCTAssertGreaterThan(bytes, 10_000_000, "\(city)")
            XCTAssertEqual(MapPackAtomicInstaller.evaluateDownloadAdmission(
                city: city, freeBytes: free, network: .wifi, requiredBytesOverride: bytes
            ), .allowed, "\(city)")
            XCTAssertEqual(MapPackAtomicInstaller.evaluateCopyAdmission(
                city: city, requiredBytes: bytes, freeBytes: free, isFullPack: true
            ), .allowed, "\(city)")
            // The reserve is still kept, to the byte.
            XCTAssertEqual(MapPackAtomicInstaller.evaluateDownloadAdmission(
                city: city, freeBytes: reserve + bytes - 1, network: .wifi, requiredBytesOverride: bytes
            ), .blockedInsufficientSpace(shortfallBytes: 1), "\(city)")
            XCTAssertEqual(MapPackAtomicInstaller.evaluateCopyAdmission(
                city: city, requiredBytes: bytes, freeBytes: reserve + bytes - 1, isFullPack: true
            ), .blockedInsufficientSpace(shortfallBytes: 1), "\(city)")
        }
    }

    func testTheEstimateIsAskedOnlyWhereTheSizeIsNotKnown() throws {
        let estimate = OfflineMapCacheBudgetEngine.requiredFreeBytes(for: try XCTUnwrap(OfflineMapCacheBudgetSpec.manifest(for: .finland)))
        XCTAssertEqual(MapPackAtomicInstaller.evaluateCopyAdmission(
            city: .rovaniemi, requiredBytes: 0, freeBytes: estimate - 7, isFullPack: true
        ), .blockedInsufficientSpace(shortfallBytes: 7))
        XCTAssertEqual(MapPackAtomicInstaller.evaluateDownloadAdmission(
            city: .rovaniemi, freeBytes: estimate - 7, network: .wifi
        ), .blockedInsufficientSpace(shortfallBytes: 7))
        // One file of unknown size is not a whole city.
        XCTAssertEqual(MapPackAtomicInstaller.evaluateCopyAdmission(
            city: .rovaniemi, requiredBytes: 0, freeBytes: OfflineMapCacheBudgetSpec.osReserveFloorBytes, isFullPack: false
        ), .allowed)
    }

    func testABrokenPackFetchedAgainCountsAsRoom() throws {
        let reserve = OfflineMapCacheBudgetSpec.osReserveFloorBytes
        let bytes = try realBytes(.hongKong)
        func verdict(free: Int64, replaced: Int64, real: Int64?) -> MapPackAtomicInstaller.AdmissionVerdict {
            MapPackAtomicInstaller.evaluateDownloadAdmission(
                city: .hongKong, freeBytes: free, network: .wifi, requiredBytesOverride: real, replacedBytes: replaced
            )
        }
        XCTAssertEqual(verdict(free: reserve, replaced: 0, real: bytes), .blockedInsufficientSpace(shortfallBytes: bytes))
        XCTAssertEqual(verdict(free: reserve, replaced: bytes, real: bytes), .allowed)
        XCTAssertEqual(verdict(free: reserve, replaced: bytes - 5, real: bytes), .blockedInsufficientSpace(shortfallBytes: 5))
        XCTAssertEqual(verdict(free: reserve, replaced: -bytes, real: bytes), .blockedInsufficientSpace(shortfallBytes: bytes))
        XCTAssertEqual(verdict(free: reserve, replaced: .max, real: bytes), .allowed, "no overflow")
        // By the estimate too.
        let estimate = OfflineMapCacheBudgetEngine.requiredFreeBytes(for: try XCTUnwrap(OfflineMapCacheBudgetSpec.manifest(for: .hongKong)))
        XCTAssertEqual(verdict(free: estimate - bytes, replaced: bytes, real: nil), .allowed)
        XCTAssertEqual(verdict(free: estimate - bytes, replaced: bytes - 9, real: nil), .blockedInsufficientSpace(shortfallBytes: 9))
    }

    // MARK: - Decision 2613: the reserve is kept

    /// An update lies beside the version it replaces until it is whole, so
    /// that one is no room: 970 MB do not hold 104 MB and the reserve.
    func testAnUpdateBesideTheOldVersionKeepsTheReserve() {
        func verdict(replaced: Int64) -> MapPackAtomicInstaller.AdmissionVerdict {
            MapPackAtomicInstaller.evaluateDownloadAdmission(
                city: .fukuoka, freeBytes: 970_000_000, network: .wifi, requiredBytesOverride: 104_000_000, replacedBytes: replaced
            )
        }
        XCTAssertEqual(verdict(replaced: 0), .blockedInsufficientSpace(shortfallBytes: 1_073_741_824 + 104_000_000 - 970_000_000))
        XCTAssertEqual(verdict(replaced: 208_000_000), .allowed, "only where it is removed first")
    }

    /// The disk filled up during a copy: what to free is always said, in
    /// words read back as want of room and never as a missing manifest.
    func testADiskFilledDuringACopySaysHowMuchToFree() {
        let reserve = OfflineMapCacheBudgetSpec.osReserveFloorBytes
        func shortfall(free: Int64?, required: Int64 = 40_000_000) -> Int64 {
            MapPackAtomicInstaller.diskFullShortfall(city: .kansai, requiredBytes: required, freeBytes: free)
        }
        XCTAssertEqual(shortfall(free: 0), reserve + 40_000_000)
        XCTAssertEqual(shortfall(free: reserve), 40_000_000)
        XCTAssertEqual(shortfall(free: .max), 40_000_000, "the system said it is full all the same")
        XCTAssertEqual(shortfall(free: nil), 40_000_000)
        XCTAssertEqual(shortfall(free: nil, required: 0), 1)
        let words = MapPackTrouble.insufficientStorageText(shortfallBytes: shortfall(free: reserve))
        XCTAssertEqual(MapPackTrouble(failure: words), .insufficientStorage(shortfallBytes: 40_000_000))
    }

    /// A part's files are weighed together before the first is copied.
    func testAPartIsWeighedWholeBeforeItIsCopied() {
        let listed: [String: Int64] = [
            "kansai-kyoto/a.dat": 30_000_000, "kansai-kyoto/b.dat": 20_000_000, "kansai-kyoto/c.dat": 5_000_000,
            "kansai-nara/a.dat": 90_000_000, "base.dat": 70_000_000,
        ]
        let held: [String: Int64] = ["kansai-kyoto/c.dat": 5_000_000]
        let remaining = MapPackCopyBudget.bytesToUpdate("kansai-kyoto/a.dat", bytes: 30_000_000, listed: listed) { held[$0] }
        XCTAssertEqual(remaining, 50_000_000, "not the one held, nor another pack's")
        let free = OfflineMapCacheBudgetSpec.osReserveFloorBytes + 40_000_000
        func verdict(_ bytes: Int64) -> MapPackAtomicInstaller.AdmissionVerdict {
            MapPackAtomicInstaller.evaluateCopyAdmission(city: .kansai, requiredBytes: bytes, freeBytes: free)
        }
        XCTAssertEqual(verdict(30_000_000), .allowed, "the first file alone would fit")
        XCTAssertEqual(verdict(remaining), .blockedInsufficientSpace(shortfallBytes: 10_000_000))
    }

    func testAnExtraPackIsNotFetchedIntoTheReserve() {
        let floor = OfflineMapCacheBudgetSpec.osReserveFloorBytes + 67_108_864
        XCTAssertFalse(MapPackAtomicInstaller.admitsExtraPack(freeBytes: floor - 1))
        XCTAssertTrue(MapPackAtomicInstaller.admitsExtraPack(freeBytes: floor))
        XCTAssertTrue(MapPackAtomicInstaller.admitsExtraPack(freeBytes: nil), "the system does not say")
    }

    func testWhatRemovingAPackGivesBack() throws {
        func bytes(copies: Int64, system: Int64, onDevice: Bool) -> Int64 {
            MapPackAtomicInstaller.replacedBytes(copyBytes: copies, systemBytes: system, listedBytes: 100, isOnDevice: onDevice)
        }
        XCTAssertEqual(bytes(copies: 0, system: 0, onDevice: false), 0, "nothing there")
        XCTAssertEqual(bytes(copies: 40, system: 70, onDevice: true), 110, "both as measured")
        XCTAssertEqual(bytes(copies: 40, system: 0, onDevice: true), 140, "listed where the system's files cannot be seen")
        XCTAssertEqual(bytes(copies: 40, system: 0, onDevice: false), 40)

        let folder = workspace.appendingPathComponent("rovaniemi", isDirectory: true)
        XCTAssertEqual(MapPackAtomicInstaller.fileBytes(under: folder), 0)
        try writeText("12345", to: folder.appendingPathComponent("pack.json"))
        try writeText("123", to: folder.appendingPathComponent("deep/tiles.dat"))
        try writeText("12", to: folder.appendingPathComponent(".copied-versions.json"))
        XCTAssertEqual(MapPackAtomicInstaller.fileBytes(under: folder), 10)
    }

    func testAvailableDiskBytesQueriesFilesystemCapacity() throws {
        let free = try XCTUnwrap(MapPackAtomicInstaller.availableDiskBytes(at: workspace))
        XCTAssertGreaterThan(free, 0)
    }

    // MARK: - Atomic directory staging & replace (never destroys existing pack)

    func testFreshAtomicInstallCreatesDestinationAndLeavesNoStagingLeftovers() throws {
        let destination = workspace.appendingPathComponent("fukuoka", isDirectory: true)
        let manifestText = "{\"id\":\"fukuoka\",\"version\":1}"
        let dataText = "tile-payload-v1"

        try MapPackAtomicInstaller.installDirectoryAtomically(
            destination: destination,
            stagingRun: "RUN1",
            expectedFiles: [
                .init(relativePath: "pack.json", expectedBytes: Int64(manifestText.utf8.count)),
                .init(relativePath: "basemap.pmtiles", expectedBytes: Int64(dataText.utf8.count)),
            ],
            stageInto: { stagingDir in
                try writeText(manifestText, to: stagingDir.appendingPathComponent("pack.json"))
                try writeText(dataText, to: stagingDir.appendingPathComponent("basemap.pmtiles"))
            }
        )

        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("pack.json"), encoding: .utf8), manifestText)
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("basemap.pmtiles"), encoding: .utf8), dataText)
        XCTAssertEqual(try stagingEntries(in: workspace), [])
    }

    func testAtomicReplaceSwapsExistingPackWithoutLeftovers() throws {
        let destination = workspace.appendingPathComponent("fukuoka", isDirectory: true)
        try writeText("old-manifest", to: destination.appendingPathComponent("pack.json"))
        try writeText("old-tiles", to: destination.appendingPathComponent("basemap.pmtiles"))
        try writeText("obsolete-file", to: destination.appendingPathComponent("old.dat"))

        let newManifest = "new-manifest-v2"
        let newTiles = "new-tiles-v2"
        try MapPackAtomicInstaller.installDirectoryAtomically(
            destination: destination,
            stagingRun: "RUN2",
            expectedFiles: [
                .init(relativePath: "pack.json", expectedBytes: Int64(newManifest.utf8.count)),
                .init(relativePath: "basemap.pmtiles", expectedBytes: Int64(newTiles.utf8.count)),
            ],
            stageInto: { stagingDir in
                try writeText(newManifest, to: stagingDir.appendingPathComponent("pack.json"))
                try writeText(newTiles, to: stagingDir.appendingPathComponent("basemap.pmtiles"))
            }
        )

        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("pack.json"), encoding: .utf8), newManifest)
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("basemap.pmtiles"), encoding: .utf8), newTiles)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("old.dat").path))
        XCTAssertEqual(try stagingEntries(in: workspace), [])
    }

    func testMidCopyDiskFullFailurePreservesExistingPackAndCleansStaging() throws {
        let destination = workspace.appendingPathComponent("kansai", isDirectory: true)
        try writeText("working-v1-manifest", to: destination.appendingPathComponent("pack.json"))
        try writeText("working-v1-tiles", to: destination.appendingPathComponent("basemap.pmtiles"))

        struct SimulatedDiskFull: Error {}

        XCTAssertThrowsError(try MapPackAtomicInstaller.installDirectoryAtomically(
            destination: destination,
            stagingRun: "RUN3",
            expectedFiles: [
                .init(relativePath: "pack.json", expectedBytes: 10),
                .init(relativePath: "basemap.pmtiles", expectedBytes: 10),
            ],
            stageInto: { stagingDir in
                try writeText("0123456789", to: stagingDir.appendingPathComponent("pack.json"))
                throw SimulatedDiskFull()
            }
        )) { error in
            XCTAssertTrue(error is SimulatedDiskFull)
        }

        // Existing pack is 100% untouched and staging directory was cleaned in defer.
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("pack.json"), encoding: .utf8), "working-v1-manifest")
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("basemap.pmtiles"), encoding: .utf8), "working-v1-tiles")
        XCTAssertEqual(try stagingEntries(in: workspace), [])
    }

    func testTruncatedOrInvalidStagedFilePreservesExistingPack() throws {
        let destination = workspace.appendingPathComponent("hongkong", isDirectory: true)
        try writeText("working-v1-manifest", to: destination.appendingPathComponent("pack.json"))
        try writeText("working-v1-tiles", to: destination.appendingPathComponent("basemap.pmtiles"))

        // Case 1: byte size mismatch (truncated write).
        XCTAssertThrowsError(try MapPackAtomicInstaller.installDirectoryAtomically(
            destination: destination,
            stagingRun: "RUN4",
            expectedFiles: [
                .init(relativePath: "pack.json", expectedBytes: 4),
                .init(relativePath: "basemap.pmtiles", expectedBytes: 100),
            ],
            stageInto: { stagingDir in
                try writeText("1234", to: stagingDir.appendingPathComponent("pack.json"))
                try writeText("short", to: stagingDir.appendingPathComponent("basemap.pmtiles"))
            }
        )) { error in
            XCTAssertEqual(error as? MapPackAtomicInstaller.InstallError, .sizeMismatch(file: "basemap.pmtiles", expected: 100, actual: 5))
        }
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("pack.json"), encoding: .utf8), "working-v1-manifest")
        XCTAssertEqual(try stagingEntries(in: workspace), [])

        // Case 2: integrity verification fails.
        XCTAssertThrowsError(try MapPackAtomicInstaller.installDirectoryAtomically(
            destination: destination,
            stagingRun: "RUN5",
            expectedFiles: [
                .init(relativePath: "pack.json", expectedBytes: 4),
            ],
            stageInto: { stagingDir in
                try writeText("1234", to: stagingDir.appendingPathComponent("pack.json"))
            },
            verifyFile: { relativePath, _ in
                throw MapPackAtomicInstaller.InstallError.validationFailed("\(relativePath): corrupted")
            }
        )) { error in
            XCTAssertEqual(error as? MapPackAtomicInstaller.InstallError, .validationFailed("pack.json: corrupted"))
        }
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("pack.json"), encoding: .utf8), "working-v1-manifest")
        XCTAssertEqual(try stagingEntries(in: workspace), [])
    }

    func testAtomicSingleFileReplaceReplacesSafely() throws {
        let target = workspace.appendingPathComponent("part/tiles.dat")
        try writeText("old-content", to: target)
        let staged = workspace.appendingPathComponent("staging-file")
        try writeText("new-content", to: staged)

        try MapPackAtomicInstaller.replaceFileAtomically(stagedFile: staged, at: target)
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "new-content")
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
    }

    // MARK: - iOS source guards (decision 2557 wiring)

    func testMapPackDownloaderWiresStoragePreflightAtomicReplaceAndNWPathMonitor() throws {
        let downloader = try String(
            contentsOf: Self.root.appendingPathComponent("RailwayGameApp/App/MapPackDownloader.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(downloader.contains("import Network"))
        XCTAssertTrue(downloader.contains("NWPathMonitor()"))
        XCTAssertTrue(downloader.contains("try await preflightDownloadAdmission(for: target)"))
        XCTAssertTrue(downloader.contains("MapPackAtomicInstaller.evaluateDownloadAdmission("))
        XCTAssertTrue(downloader.contains("MapPackAtomicInstaller.evaluateCopyAdmission("))
        XCTAssertTrue(downloader.contains("MapPackAtomicInstaller.installDirectoryAtomically("))
        XCTAssertTrue(downloader.contains("MapPackAtomicInstaller.replaceFileAtomically("))
        // Decision 2580: every pack by its real size, and what it replaces.
        XCTAssertTrue(downloader.contains("requiredBytesOverride: requiredBytes > 0 ? requiredBytes : nil,"))
        XCTAssertTrue(downloader.contains("verdict(replacedBytes: replacedBytes(of: target))"))
        XCTAssertEqual(downloader.components(separatedBy: "MapPackAtomicInstaller.evaluateDownloadAdmission(").count - 1, 1, "one place asks")
        XCTAssertFalse(downloader.contains("\"insufficient storage"), "the words MapPackTrouble reads are its own")
        // Decision 2613: the old version is room only where it goes first.
        func count(_ text: String) -> Int { downloader.components(separatedBy: text).count - 1 }
        XCTAssertEqual(count("willDeleteBeforeDownload: true"), 1)
        XCTAssertEqual(count("willDeleteBeforeDownload: false"), 1)
        XCTAssertTrue(downloader.contains("guard willDeleteBeforeDownload, case .blockedInsufficientSpace = beside else { return beside }"))
        XCTAssertTrue(downloader.contains("network: network, willDeleteBeforeDownload: false"), "the check before a download")
        XCTAssertTrue(downloader.contains("if MapPackErrorClassifier.isDiskFull(error) {"))
        XCTAssertTrue(downloader.contains("wantedBytes = admittedFolders.contains(fileFolder) ? plannedBytes : remainingBytes"))
        XCTAssertTrue(downloader.contains("MapPackAtomicInstaller.admitsExtraPack(freeBytes: availableDiskBytes())"))
    }
}
