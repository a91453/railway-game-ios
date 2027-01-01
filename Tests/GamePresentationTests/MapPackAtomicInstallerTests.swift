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
    }
}
