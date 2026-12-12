import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1331 (MAP-PACK-RESILIENCE-B05-B06): a game on a city's map whose
/// map pack is missing or cannot be read is never played with no ground,
/// and never written over the player's autosave
/// (``GameLauncher/unplayable(_:)``, ``GameLauncher/holdsUnplayableGame``).
@MainActor
final class MapPackSaveGuardTests: XCTestCase {
    private var folders: [URL] = []

    override func tearDown() async throws {
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        folders = []
        // ``MapPackDownloads/noteUnreadable(_:)`` keeps its word across tests.
        for city in OverseasMap.allCases { MapPackDownloads.note(city, .bundled) }
    }

    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MapPackSaveGuardTests-\(UUID().uuidString)", isDirectory: true)
        folders.append(url)
        return url
    }

    /// The app's own copy of a city's `pack.json`.
    private nonisolated static func manifest(_ city: OverseasMap) -> Data? {
        try? HongKongRailwaysTests.pack(city)?.file("pack", "json")
    }

    /// A pack on the device whose `pack.json` has no extent: it cannot be read.
    private func damagedPack() throws -> MapPack {
        let root = folder().appendingPathComponent("rovaniemi", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(#"{"id":"rovaniemi","files":{}}"#.utf8).write(to: root.appendingPathComponent("pack.json"))
        return MapPack(root: root)
    }

    private nonisolated static func data(_ pack: @escaping @Sendable (OverseasMap) -> MapPack?) -> RealWorldData {
        RealWorldData.load(overseas: [.hongKong, .rovaniemi], pack: pack, manifest: manifest, file: RealWorldDataLoadTests.file)
    }

    /// Every file of the saves' folder and what it holds.
    private func files(in directory: URL) throws -> [String: Data] {
        var found: [String: Data] = [:]
        let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        while let url = walker?.nextObject() as? URL {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue else { continue }
            found[url.path] = try Data(contentsOf: url)
        }
        return found
    }

    /// A save of a game on Rovaniemi's map, written by a launcher that had
    /// its pack; its folder.
    private func rovaniemiSave() async throws -> (URL, GameWorld) {
        let directory = folder()
        let first = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await first.loadRealWorldData { Self.data(HongKongRailwaysTests.pack) }.value
        XCTAssertTrue(first.startOverseasMap(.rovaniemi), first.message?.text ?? "")
        let world = try XCTUnwrap(first.session?.world)
        first.returnToStart()
        return (directory, world)
    }

    /// While the real-world data is read, a game on a city's map is not
    /// known to be playable; once it is read, its pack is found missing.
    func testASaveOnAMapNotReadYetWaitsForTheData() async throws {
        let (directory, world) = try await rovaniemiSave()
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        launcher.carriedManifest = Self.manifest
        let gate = DispatchSemaphore(value: 0)
        let load = launcher.loadRealWorldData {
            gate.wait()
            return Self.data { $0 == .rovaniemi ? nil : HongKongRailwaysTests.pack($0) }
        }
        XCTAssertTrue(launcher.isLoadingRealWorldData)
        XCTAssertEqual(launcher.unplayable(world), UnplayableMap(city: .rovaniemi, reason: .notRead))
        XCTAssertNil(launcher.unplayable(GameWorld.newWholeTaiwanGame()), "Taiwan's map does not wait")
        gate.signal()
        await load.value
        XCTAssertEqual(launcher.unplayable(world), UnplayableMap(city: .rovaniemi, reason: .notDownloaded))
    }

    /// Continue pressed while the data is read waits for it, and then does
    /// not open a save whose pack is missing; the save stays as it was.
    func testContinueWhileTheDataIsReadDoesNotOpenAMissingMap() async throws {
        let (directory, _) = try await rovaniemiSave()
        let before = try files(in: directory)
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        launcher.carriedManifest = Self.manifest
        let gate = DispatchSemaphore(value: 0)
        let load = launcher.loadRealWorldData {
            gate.wait()
            return Self.data { $0 == .rovaniemi ? nil : HongKongRailwaysTests.pack($0) }
        }
        let opening = launcher.continueGame()
        gate.signal()
        await opening?.value
        await load.value
        XCTAssertNil(launcher.session)
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.notDownloadedText(in: .traditionalChinese))
        XCTAssertEqual(try files(in: directory), before, "the saves are as they were")
    }

    /// A pack on the device that cannot be read keeps its saves closed and
    /// starts no game, saying so, and the settings offer to download it again.
    func testAnUnreadablePackKeepsTheSaveClosed() async throws {
        let (directory, world) = try await rovaniemiSave()
        let before = try files(in: directory)
        let damaged = try damagedPack()
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? damaged : HongKongRailwaysTests.pack($0) }
        }.value
        XCTAssertEqual(launcher.overseasUnreadable.map(\.city), [.rovaniemi])
        XCTAssertEqual(launcher.overseasAwaited.map(\.city), [])
        XCTAssertEqual(launcher.unplayable(world), UnplayableMap(city: .rovaniemi, reason: .unreadable))
        XCTAssertEqual(launcher.awaitedCity(of: world), .rovaniemi)
        XCTAssertNil(launcher.population(for: world), "not Taiwan's people")
        XCTAssertEqual(MapPackDownloads.status(.rovaniemi), .refused(.noManifest))
        XCTAssertEqual(MapPackChoices.offer(.rovaniemi, status: MapPackDownloads.status(.rovaniemi), carried: false, playing: false), .download)

        await launcher.continueGame()?.value
        XCTAssertNil(launcher.session)
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.unreadableText(in: .traditionalChinese))
        XCTAssertEqual(try files(in: directory), before, "the saves are as they were")
    }

    /// A new game on a map whose pack cannot be read says why, not that
    /// the data is not ready.
    func testANewGameOnAnUnreadablePackSaysSo() async throws {
        let damaged = try damagedPack()
        let launcher = GameLauncher(library: SaveLibrary(directory: folder()), language: .english)
        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? damaged : HongKongRailwaysTests.pack($0) }
        }.value
        XCTAssertFalse(launcher.startOverseasMap(.rovaniemi))
        XCTAssertNil(launcher.session)
        XCTAssertEqual(
            launcher.message?.text,
            "The map of Rovaniemi on this device is damaged. Tap Download Again for it in Settings. Your saves on it are kept and open once it is downloaded."
        )
    }

    /// A game opened before the data was read (the UI tests' launch), found
    /// on a missing map once it is: its time stops, no autosave of any kind
    /// is written, Save Game says why, and Back to Start leaves the saves as
    /// they were.
    func testAGameFoundUnplayableLaterIsNotSaved() async throws {
        let (directory, _) = try await rovaniemiSave()
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        let session = try XCTUnwrap(launcher.session, launcher.message?.text ?? "")
        XCTAssertFalse(launcher.holdsUnplayableGame)
        let before = try files(in: directory)

        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? nil : HongKongRailwaysTests.pack($0) }
        }.value
        XCTAssertEqual(launcher.unplayableGame, UnplayableMap(city: .rovaniemi, reason: .notDownloaded))
        XCTAssertTrue(launcher.holdsUnplayableGame)
        XCTAssertFalse(session.isGameLoopRunning)
        launcher.setActive(true)
        XCTAssertFalse(session.isGameLoopRunning, "it stays stopped")

        XCTAssertTrue(launcher.autosaveCurrentGame(), "nothing to fail: nothing is written")
        XCTAssertNil(launcher.autosaveInBackground())
        XCTAssertNil(launcher.autosaveSlotInBackground())
        await launcher.saveCurrentGame().value
        XCTAssertEqual(session.message?.text, OverseasMap.rovaniemi.notSavedText(in: .traditionalChinese))
        launcher.setActive(false)
        await launcher.savesWritten()
        XCTAssertEqual(try files(in: directory), before)

        launcher.returnToStartInBackground()
        await launcher.savesWritten()
        XCTAssertNil(launcher.session)
        XCTAssertFalse(launcher.holdsUnplayableGame)
        XCTAssertNil(launcher.unsavedLeaving)
        XCTAssertEqual(try files(in: directory), before, "Back to Start leaves the saves as they were")
    }

    /// A game opened while the data is read is saved again once the data
    /// says its map is here.
    func testAGameFoundPlayableIsSavedAsEver() async throws {
        let (directory, _) = try await rovaniemiSave()
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        launcher.carriedManifest = Self.manifest
        let gate = DispatchSemaphore(value: 0)
        let load = launcher.loadRealWorldData {
            gate.wait()
            return Self.data(HongKongRailwaysTests.pack)
        }
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        XCTAssertNotNil(launcher.session)
        XCTAssertEqual(launcher.unplayableGame?.reason, .notRead)
        XCTAssertTrue(launcher.autosaveCurrentGame())
        gate.signal()
        await load.value
        XCTAssertNil(launcher.unplayableGame)
        XCTAssertNotNil(launcher.autosaveInBackground())
        await launcher.savesWritten()
    }
}
