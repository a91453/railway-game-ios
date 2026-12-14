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

    // MARK: - Decision 1341 (FIX-169-REVIEW-SAVE-GUARD-AND-QUOTE)

    private func date(_ minutes: Double) -> Date {
        Date(timeIntervalSince1970: 1_790_942_400 + minutes * 60)
    }

    /// The saves' folder's autosaves taken in turn (decision 192), by name.
    private func slots(in directory: URL) throws -> [String: Data] {
        try files(in: directory).filter { path, _ in
            let name = (path as NSString).lastPathComponent
            return name.hasPrefix("autosave-") && name.hasSuffix(".json") && !name.contains("news")
        }
    }

    /// A Taiwan game `ticks` ticks on.
    private func taiwanGame(after ticks: Int) throws -> GameWorld {
        var world = GameWorld.newGame()
        try world.advance(ticks: ticks)
        return world
    }

    /// Going back to an autosave while a game on a missing map is held
    /// takes no autosave of that game in turn: the five taken in turn are
    /// only ever saves there were before (the latest kept in turn, as from
    /// the start screen), never the held game written again.
    func testGoingBackFromAnUnplayableGameWritesNoNewSlot() async throws {
        let (directory, rovaniemi) = try await rovaniemiSave()
        let library = SaveLibrary(directory: directory)
        for minute in 1...5 {
            try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
        }
        try library.save(rovaniemi, as: .autosave, at: date(60))
        XCTAssertEqual(try slots(in: directory).count, SaveLibrary.autosaveSlots)

        let launcher = GameLauncher(library: library, language: .traditionalChinese)
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        XCTAssertNotNil(launcher.session)
        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? nil : HongKongRailwaysTests.pack($0) }
        }.value
        XCTAssertTrue(launcher.holdsUnplayableGame)
        let before = try files(in: directory)

        let target = try XCTUnwrap(library.autosaves().first { $0.id != SaveLibrary.autosaveFile && $0.savedAt == date(3) })
        launcher.load(target, at: date(61))
        await launcher.savesWritten()
        XCTAssertFalse(launcher.holdsUnplayableGame, launcher.message?.text ?? "")
        let after = try slots(in: directory)
        XCTAssertEqual(after.count, SaveLibrary.autosaveSlots)
        let earlier = Set(before.values)
        for (path, data) in after {
            XCTAssertTrue(earlier.contains(data), "\((path as NSString).lastPathComponent) was written anew")
        }
    }

    /// Going back to an autosave on a map whose pack is missing, with the
    /// five taken in turn full, opens nothing and leaves every save as it
    /// was: the game being played is not taken in turn, so the oldest is
    /// not pushed out.
    func testGoingBackToAMissingMapLeavesTheFiveAutosaves() async throws {
        let (directory, rovaniemi) = try await rovaniemiSave()
        let library = SaveLibrary(directory: directory)
        for minute in 1...4 {
            try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
        }
        try library.saveAutosaveSlot(rovaniemi, at: date(5))
        try library.save(try taiwanGame(after: 10), as: .autosave, at: date(60))
        XCTAssertEqual(try slots(in: directory).count, SaveLibrary.autosaveSlots)

        let launcher = GameLauncher(library: library, language: .traditionalChinese)
        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? nil : HongKongRailwaysTests.pack($0) }
        }.value
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        let playing = try XCTUnwrap(launcher.session, launcher.message?.text ?? "")
        await launcher.savesWritten()
        let before = try files(in: directory)

        let target = try XCTUnwrap(library.autosaves().first { $0.savedAt == date(5) })
        launcher.load(target, at: date(61))
        await launcher.savesWritten()
        XCTAssertTrue(launcher.session === playing, "the game being played stays")
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.notDownloadedText(in: .traditionalChinese))
        XCTAssertEqual(try files(in: directory), before, "the five autosaves and the latest are as they were")
    }

    /// Likewise for one whose pack on the device cannot be read.
    func testGoingBackToAnUnreadableMapLeavesTheFiveAutosaves() async throws {
        let (directory, rovaniemi) = try await rovaniemiSave()
        let library = SaveLibrary(directory: directory)
        for minute in 1...4 {
            try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
        }
        try library.saveAutosaveSlot(rovaniemi, at: date(5))
        try library.save(try taiwanGame(after: 10), as: .autosave, at: date(60))
        let damaged = try damagedPack()

        let launcher = GameLauncher(library: library, language: .english)
        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? damaged : HongKongRailwaysTests.pack($0) }
        }.value
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        let playing = try XCTUnwrap(launcher.session, launcher.message?.text ?? "")
        await launcher.savesWritten()
        let before = try files(in: directory)

        let target = try XCTUnwrap(library.autosaves().first { $0.savedAt == date(5) })
        launcher.load(target, at: date(61))
        await launcher.savesWritten()
        XCTAssertTrue(launcher.session === playing)
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.unreadableText(in: .english))
        XCTAssertEqual(try files(in: directory), before)
    }

    /// Fukuoka's pack as an earlier version had it: the map before it grew
    /// to Yamaguchi and Oita (its last `older` layout), and none of its
    /// files.
    private func earlierFukuokaPack() throws -> MapPack {
        let root = folder().appendingPathComponent("fukuoka", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(#"{"id":"fukuoka","extent":{"north":34.03,"south":30.98,"west":129.34,"east":131.33},"files":{}}"#.utf8)
            .write(to: root.appendingPathComponent("pack.json"))
        return MapPack(root: root)
    }

    private nonisolated static func fukuokaData(_ pack: MapPack, manifest: @escaping @Sendable (OverseasMap) -> Data?) -> RealWorldData {
        RealWorldData.load(overseas: [.fukuoka], pack: { $0 == .fukuoka ? pack : nil }, manifest: manifest, file: RealWorldDataLoadTests.file)
    }

    /// A save on Fukuoka's map as it is now, read with an earlier pack on
    /// the device whose map does not reach as far: the game is not opened,
    /// gets neither its own ground nor Taiwan's, and its save stays as it
    /// was; the player is told to update the map. A game laid over the
    /// earlier map itself still opens.
    func testASaveOnAMapThatGrewIsNotOpenedWithAnEarlierPack() async throws {
        let world = GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground())
        let earlier = try earlierFukuokaPack()
        for carried in [true, false] {
            let directory = folder()
            let library = SaveLibrary(directory: directory)
            try library.save(world, as: .autosave, at: date(60))
            let launcher = GameLauncher(library: library, language: .traditionalChinese)
            let manifest: @Sendable (OverseasMap) -> Data?
            if carried {
                manifest = { Self.manifest($0) }
            } else {
                manifest = { _ in nil }
            }
            launcher.carriedManifest = manifest
            await launcher.loadRealWorldData { Self.fukuokaData(earlier, manifest: manifest) }.value
            XCTAssertEqual(launcher.overseasGrounds.map(\.city), [.fukuoka])
            XCTAssertFalse(launcher.overseasGrounds[0].holds(world))

            XCTAssertEqual(launcher.unplayable(world), UnplayableMap(city: .fukuoka, reason: .outdated), "carried: \(carried)")
            XCTAssertEqual(launcher.awaitedCity(of: world), .fukuoka)
            XCTAssertNil(launcher.population(for: world), "not Taiwan's people")
            XCTAssertNil(launcher.water(for: world), "nor Taiwan's sea")
            XCTAssertNil(launcher.heights(for: world), "nor Taiwan's heights")

            let before = try files(in: directory)
            await launcher.continueGame()?.value
            XCTAssertNil(launcher.session)
            XCTAssertEqual(launcher.message?.text, OverseasMap.fukuoka.outdatedText(in: .traditionalChinese))
            XCTAssertEqual(try files(in: directory), before, "the save is as it was")

            let old = GameWorld.newOverseasGame(launcher.overseasGrounds[0])
            XCTAssertNil(launcher.unplayable(old), "a game on the earlier map plays as before")
            XCTAssertNil(launcher.unplayable(GameWorld.newWholeTaiwanGame()), "Taiwan's map is not a city's")
        }
    }

    /// Rovaniemi's pack with the file `damaged` (a name its `pack.json`
    /// lists) the length it was but its bytes overwritten, the rest read
    /// where the app's pack has them; `listed`: whether its `pack.json`
    /// lists the file.
    private func rovaniemiPack(damaging damaged: String, listed: Bool = true) throws -> MapPack {
        let real = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi))
        let root = folder().appendingPathComponent("rovaniemi", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: real.file("pack", "json")) as? [String: Any])
        var listing = try XCTUnwrap(manifest["files"] as? [String: Any])
        if !listed { listing[damaged] = nil }
        manifest["files"] = listing
        try JSONSerialization.data(withJSONObject: manifest).write(to: root.appendingPathComponent("pack.json"))
        let length = try Data(contentsOf: real.url(of: damaged)).count
        try Data(repeating: UInt8(ascii: "x"), count: length).write(to: root.appendingPathComponent(damaged))
        let files = real.listedFiles.filter { $0 != damaged && $0 != "pack.json" }.reduce(into: [String: URL]()) { $0[$1] = real.url(of: $1) }
        return MapPack(root: root, files: files)
    }

    /// A ground file its `pack.json` lists, the right length but damaged,
    /// is not passed over: the pack is found unreadable, so its saves stay
    /// closed, rather than its map played with no people, sea or heights.
    /// One the `pack.json` does not list (an earlier pack's) is passed
    /// over as before.
    func testADamagedGroundFileTheManifestListsMakesThePackUnreadable() async throws {
        for name in ["population.json", "water.json", "heights.dat", "place_names.json"] {
            let pack = try rovaniemiPack(damaging: name)
            XCTAssertThrowsError(try OverseasGround(city: .rovaniemi, pack: pack), name)
            let data = RealWorldData.load(overseas: [.rovaniemi], pack: { _ in pack }, manifest: Self.manifest, file: RealWorldDataLoadTests.file)
            XCTAssertEqual(data.overseasUnreadable.map(\.city), [.rovaniemi], name)
            XCTAssertEqual(data.overseas.map(\.city), [], name)

            let unlisted = try rovaniemiPack(damaging: name, listed: false)
            XCTAssertNoThrow(try OverseasGround(city: .rovaniemi, pack: unlisted), name)
        }
        let (directory, world) = try await rovaniemiSave()
        let before = try files(in: directory)
        let pack = try rovaniemiPack(damaging: "heights.dat")
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await launcher.loadRealWorldData { Self.data { $0 == .rovaniemi ? pack : HongKongRailwaysTests.pack($0) } }.value
        XCTAssertEqual(launcher.unplayable(world), UnplayableMap(city: .rovaniemi, reason: .unreadable))
        await launcher.continueGame()?.value
        XCTAssertNil(launcher.session)
        XCTAssertEqual(try files(in: directory), before)
    }

    // MARK: - Decision 1343 (FIX-169-SAVE-PACK-FINAL-GUARD)

    /// Going back to an autosave while a game on a missing map is held
    /// keeps every one of the five taken in turn, each as it was (the
    /// oldest is not pushed out), and the latest, that game, apart as a
    /// save of the player's own, so it opens once its map is here.
    func testGoingBackFromAnUnplayableGameKeepsEveryOneOfTheFive() async throws {
        let (directory, rovaniemi) = try await rovaniemiSave()
        let library = SaveLibrary(directory: directory)
        for minute in 1...5 {
            try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
        }
        try library.save(rovaniemi, as: .autosave, at: date(60))
        let latest = try Data(contentsOf: directory.appendingPathComponent(SaveLibrary.autosaveFile))

        let launcher = GameLauncher(library: library, language: .traditionalChinese)
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        XCTAssertNotNil(launcher.session)
        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? nil : HongKongRailwaysTests.pack($0) }
        }.value
        XCTAssertTrue(launcher.holdsUnplayableGame)
        let fiveBefore = try slots(in: directory)
        XCTAssertEqual(fiveBefore.count, SaveLibrary.autosaveSlots)

        let target = try XCTUnwrap(library.autosaves().first { $0.id != SaveLibrary.autosaveFile && $0.savedAt == date(3) })
        launcher.load(target, at: date(61))
        await launcher.savesWritten()
        XCTAssertFalse(launcher.holdsUnplayableGame, launcher.message?.text ?? "")
        XCTAssertNotNil(launcher.session)
        XCTAssertEqual(try slots(in: directory), fiveBefore, "each of the five is as it was, the oldest too")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: directory.appendingPathComponent(SaveLibrary.slotFile(1)).path),
            "the oldest is not pushed out"
        )
        let kept = try files(in: directory).filter { path, _ in
            let name = (path as NSString).lastPathComponent
            return name.hasPrefix("save-") && !name.hasSuffix(SaveLibrary.newsSuffix)
        }
        XCTAssertEqual(Array(kept.values), [latest], "the held game is kept apart, as a save of the player's own")
    }

    /// Writing an autosave in turn spares the slot gone back to, the
    /// oldest, until the game gone back to is the latest: the next oldest
    /// makes room instead.
    func testAnAutosaveInTurnSparesTheOneGoneBackTo() throws {
        let directory = folder()
        let library = SaveLibrary(directory: directory)
        for minute in 1...5 {
            try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
        }
        let oldest = try XCTUnwrap(try slots(in: directory)[directory.appendingPathComponent(SaveLibrary.slotFile(1)).path])
        let write = try library.saveAutosaveSlot(try taiwanGame(after: 6), at: date(6), sparing: SaveLibrary.slotFile(1))
        XCTAssertEqual(write.removed, [SaveLibrary.slotFile(2)])
        let after = try slots(in: directory)
        XCTAssertEqual(after.count, SaveLibrary.autosaveSlots)
        XCTAssertEqual(after[directory.appendingPathComponent(SaveLibrary.slotFile(1)).path], oldest)

        let plain = try library.saveAutosaveSlot(try taiwanGame(after: 7), at: date(7))
        XCTAssertEqual(plain.removed, [SaveLibrary.slotFile(1)], "spared only while it is gone back to")
    }

    /// Going back from a game being played to the oldest of the five
    /// taken in turn, with the five full: the game being played is taken
    /// in turn, and the one gone back to is not deleted to make room
    /// before it is written as the latest.
    func testGoingBackToTheOldestAutosaveKeepsIt() async throws {
        let directory = folder()
        let library = SaveLibrary(directory: directory)
        for minute in 1...5 {
            try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
        }
        try library.save(try taiwanGame(after: 10), as: .autosave, at: date(60))
        let oldestPath = directory.appendingPathComponent(SaveLibrary.slotFile(1)).path
        let oldest = try XCTUnwrap(try slots(in: directory)[oldestPath])

        let launcher = GameLauncher(library: library, language: .traditionalChinese)
        await launcher.loadRealWorldData { Self.data(HongKongRailwaysTests.pack) }.value
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        let playing = try XCTUnwrap(launcher.session, launcher.message?.text ?? "")
        XCTAssertFalse(launcher.holdsUnplayableGame)
        await launcher.savesWritten()

        let target = try XCTUnwrap(library.autosaves().first { $0.id == SaveLibrary.slotFile(1) })
        launcher.load(target, at: date(61))
        await launcher.savesWritten()
        XCTAssertFalse(launcher.session === playing, launcher.message?.text ?? "")
        let after = try slots(in: directory)
        XCTAssertEqual(after[oldestPath], oldest, "the one gone back to is still there, as it was")
        XCTAssertNil(after[directory.appendingPathComponent(SaveLibrary.slotFile(2)).path], "the next oldest made room")
        XCTAssertNotNil(after[directory.appendingPathComponent(SaveLibrary.slotFile(6)).path], "the game left is taken in turn")
    }

    /// Rovaniemi's pack without its file `name`: gone (or, `asFolder`, a
    /// folder in its place, which cannot be read), the rest read where
    /// the app's pack has them; `listed`: whether its `pack.json` lists
    /// the file.
    private func rovaniemiPack(without name: String, listed: Bool = true, asFolder: Bool = false) throws -> MapPack {
        let real = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi))
        let root = folder().appendingPathComponent("rovaniemi", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: real.file("pack", "json")) as? [String: Any])
        var listing = try XCTUnwrap(manifest["files"] as? [String: Any])
        if !listed { listing[name] = nil }
        manifest["files"] = listing
        try JSONSerialization.data(withJSONObject: manifest).write(to: root.appendingPathComponent("pack.json"))
        if asFolder {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let files = real.listedFiles.filter { $0 != name && $0 != "pack.json" }.reduce(into: [String: URL]()) { $0[$1] = real.url(of: $1) }
        return MapPack(root: root, files: files)
    }

    /// A ground file the map is played on (its people, water or heights)
    /// that its `pack.json` lists, gone or not readable at all, makes the
    /// pack unreadable, so its saves stay closed; one the `pack.json` does
    /// not list (an earlier pack's) is passed over as before. Its place
    /// names, listed and gone, are left out as before; listed and there
    /// but not readable, they make it unreadable too.
    func testAGroundFileTheManifestListsThatIsGoneMakesThePackUnreadable() async throws {
        for name in ["population.json", "water.json", "heights.dat"] {
            for asFolder in [false, true] {
                let pack = try rovaniemiPack(without: name, asFolder: asFolder)
                XCTAssertThrowsError(try OverseasGround(city: .rovaniemi, pack: pack), "\(name), folder: \(asFolder)")
                let data = RealWorldData.load(overseas: [.rovaniemi], pack: { _ in pack }, manifest: Self.manifest, file: RealWorldDataLoadTests.file)
                XCTAssertEqual(data.overseasUnreadable.map(\.city), [.rovaniemi], name)
                XCTAssertEqual(data.overseas.map(\.city), [], name)
            }
            let unlisted = try rovaniemiPack(without: name, listed: false)
            XCTAssertNoThrow(try OverseasGround(city: .rovaniemi, pack: unlisted), name)
        }
        let gone = try OverseasGround(city: .rovaniemi, pack: try rovaniemiPack(without: "place_names.json"))
        XCTAssertNil(gone.placeNames)
        XCTAssertNotNil(gone.water)
        XCTAssertThrowsError(try OverseasGround(city: .rovaniemi, pack: try rovaniemiPack(without: "place_names.json", asFolder: true)))

        let (directory, world) = try await rovaniemiSave()
        let before = try files(in: directory)
        let pack = try rovaniemiPack(without: "water.json")
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await launcher.loadRealWorldData { Self.data { $0 == .rovaniemi ? pack : HongKongRailwaysTests.pack($0) } }.value
        XCTAssertEqual(launcher.overseasUnreadable.map(\.city), [.rovaniemi])
        XCTAssertEqual(launcher.unplayable(world), UnplayableMap(city: .rovaniemi, reason: .unreadable))
        await launcher.continueGame()?.value
        XCTAssertNil(launcher.session)
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.unreadableText(in: .traditionalChinese))
        XCTAssertEqual(try files(in: directory), before, "the saves are as they were")
    }

    // MARK: - Decision 1343, the last two edges

    /// Going back to one of the five from the start screen (no game
    /// being played: the app opened afresh, or a game on a missing map
    /// left), when the latest autosave on the device is a game on a
    /// missing map: every one of the five is kept as it was, byte for
    /// byte, and the latest apart, as a save of the player's own, never
    /// taken in turn.
    func testGoingBackFromTheStartScreenKeepsTheFiveWhenTheLatestIsUnplayable() async throws {
        for leftAGame in [false, true] {
            let (directory, rovaniemi) = try await rovaniemiSave()
            let library = SaveLibrary(directory: directory)
            for minute in 1...5 {
                try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
            }
            try library.save(rovaniemi, as: .autosave, at: date(60))
            let latest = try Data(contentsOf: directory.appendingPathComponent(SaveLibrary.autosaveFile))

            let launcher = GameLauncher(library: library, language: .traditionalChinese)
            launcher.readsSavesAtOnce = true
            if leftAGame {
                // The latest opened before the data said its map is
                // missing, then left: nothing of it is written.
                launcher.continueGame()
                XCTAssertNotNil(launcher.session)
            }
            await launcher.loadRealWorldData {
                Self.data { $0 == .rovaniemi ? nil : HongKongRailwaysTests.pack($0) }
            }.value
            if leftAGame {
                XCTAssertTrue(launcher.holdsUnplayableGame)
                launcher.returnToStartInBackground()
                await launcher.savesWritten()
            }
            XCTAssertNil(launcher.session, "on the start screen")
            XCTAssertEqual(launcher.unplayable(rovaniemi)?.reason, .notDownloaded)
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(SaveLibrary.autosaveFile)), latest)
            let fiveBefore = try slots(in: directory)
            XCTAssertEqual(fiveBefore.count, SaveLibrary.autosaveSlots)

            let target = try XCTUnwrap(library.autosaves().first { $0.id != SaveLibrary.autosaveFile && $0.savedAt == date(3) })
            launcher.load(target, at: date(61))
            await launcher.savesWritten()
            XCTAssertNotNil(launcher.session, launcher.message?.text ?? "")
            XCTAssertFalse(launcher.holdsUnplayableGame)
            XCTAssertEqual(try slots(in: directory), fiveBefore, "each of the five is as it was, the oldest too, left a game: \(leftAGame)")
            let kept = try files(in: directory).filter { path, _ in
                let name = (path as NSString).lastPathComponent
                return name.hasPrefix("save-") && !name.hasSuffix(SaveLibrary.newsSuffix)
            }
            XCTAssertEqual(Array(kept.values), [latest], "the latest is kept apart, as a save of the player's own")
        }
    }

    /// What a `pack.json` lists is decoded once, from the copy read for
    /// its extent: one whose list cannot be decoded is a damaged pack,
    /// never one that lists nothing, so its people, water and heights are
    /// never passed over as an earlier pack's. One that lists no files at
    /// all (an earlier pack's) still lists none.
    func testAManifestWhoseListCannotBeDecodedMakesThePackUnreadable() throws {
        XCTAssertThrowsError(try MapPack.listedFiles(ofManifest: Data("{\"files\":{".utf8)))
        XCTAssertThrowsError(try MapPack.listedFiles(ofManifest: Data(#"{"files":null}"#.utf8)))
        XCTAssertThrowsError(try MapPack.listedFiles(ofManifest: Data(#"{"files":"population.json"}"#.utf8)))
        XCTAssertThrowsError(try MapPack.listedFiles(ofManifest: Data(#"{"files":["population.json"]}"#.utf8)))
        XCTAssertEqual(try MapPack.listedFiles(ofManifest: Data(#"{"id":"rovaniemi"}"#.utf8)), [], "an earlier pack's lists none")
        XCTAssertEqual(
            try MapPack.listedFiles(ofManifest: Data(#"{"files":{"water.json":{},"heights.dat":{}}}"#.utf8)),
            ["heights.dat", "water.json"]
        )

        let real = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi))
        func pack(files listing: Any?) throws -> MapPack {
            let root = folder().appendingPathComponent("rovaniemi", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: real.file("pack", "json")) as? [String: Any])
            manifest["files"] = listing
            try JSONSerialization.data(withJSONObject: manifest).write(to: root.appendingPathComponent("pack.json"))
            let files = real.listedFiles.filter { $0 != "pack.json" }.reduce(into: [String: URL]()) { $0[$1] = real.url(of: $1) }
            return MapPack(root: root, files: files)
        }
        for broken in [NSNull(), "population.json", ["population.json", "water.json", "heights.dat"]] as [Any] {
            let damaged = try pack(files: broken)
            XCTAssertEqual(damaged.listedFiles, [], "read again, the list would be none")
            XCTAssertThrowsError(try OverseasGround(city: .rovaniemi, pack: damaged), "\(broken)")
            let data = RealWorldData.load(overseas: [.rovaniemi], pack: { _ in damaged }, manifest: Self.manifest, file: RealWorldDataLoadTests.file)
            XCTAssertEqual(data.overseasUnreadable.map(\.city), [.rovaniemi])
            XCTAssertEqual(data.overseas.map(\.city), [])
        }
        let earlier = try OverseasGround(city: .rovaniemi, pack: try pack(files: nil))
        XCTAssertNotNil(earlier.population, "an earlier pack listing nothing reads its files as before")
        let whole = try OverseasGround(city: .rovaniemi, pack: real)
        XCTAssertNotNil(whole.water)
        XCTAssertNotNil(whole.heights)
    }

    /// Decision 1397: the target loads normally, but a latest with no
    /// readable map must never cost the player one of the five slots.
    func testGoingBackProtectsTheLatestWhenItsSummaryCannotBeUsed() async throws {
        let world = try taiwanGame(after: 60)
        let valid = try SaveLibrary.encode(world, at: date(60))
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: valid) as? [String: Any])
        var game = try XCTUnwrap(file["game"] as? [String: Any])
        game["world"] = [:] as [String: Any]
        file["game"] = game
        let incomplete = try JSONSerialization.data(withJSONObject: file)
        let manifest = try XCTUnwrap(Self.manifest(.rovaniemi))
        let place = try XCTUnwrap(OverseasPlace(city: .rovaniemi, manifest: manifest))
        var overseas = GameWorld.newGame(anchor: place.anchor, bounds: place.layout.anchorBounds ?? place.bounds, land: [])
        try overseas.growMap(to: place.bounds)
        XCTAssertTrue(place.holds(overseas))
        let missing = try SaveLibrary.encode(overseas, at: date(60))
        for latest in [Data(valid.dropLast()), incomplete, missing] {
            let directory = folder()
            let library = SaveLibrary(directory: directory)
            for minute in 1...SaveLibrary.autosaveSlots {
                try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
            }
            try latest.write(to: directory.appendingPathComponent(SaveLibrary.autosaveFile))
            let before = try slots(in: directory)
            let launcher = GameLauncher(library: library, language: .english)
            launcher.overseasAwaited = [place]
            let target = try XCTUnwrap(library.autosaves().first { $0.id == SaveLibrary.slotFile(3) })
            await launcher.load(target, at: date(61))?.value
            await launcher.savesWritten()
            XCTAssertEqual(launcher.session?.world, try taiwanGame(after: 3))
            XCTAssertEqual(try slots(in: directory), before)
            let kept = try XCTUnwrap(library.entries().first { $0.kind == .manual })
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(kept.id)), latest)
        }
    }

    /// Going back from the start screen to the highest-numbered healthy
    /// slot while `autosave.json` comes from a newer version: the newer
    /// latest is moved apart rather than left in place for the next
    /// autosave to overwrite, and all five healthy slots stay intact.
    func testGoingBackToHighestHealthySlotKeepsNewerVersionLatestApart() async throws {
        let directory = folder()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = SaveLibrary(directory: directory)
        for minute in 1...5 {
            try library.saveAutosaveSlot(try taiwanGame(after: minute), at: date(Double(minute)))
        }
        let encoded = String(decoding: try SaveLibrary.encode(try taiwanGame(after: 60), at: date(60)), as: UTF8.self)
        let newer = SavedGame.currentVersion + 1
        let newerData = Data(encoded.replacingOccurrences(
            of: #""saveVersion":\#(SavedGame.currentVersion)"#,
            with: #""saveVersion":\#(newer)"#
        ).utf8)
        try newerData.write(to: directory.appendingPathComponent(SaveLibrary.autosaveFile))

        let fiveBefore = try slots(in: directory)
        XCTAssertEqual(fiveBefore.count, SaveLibrary.autosaveSlots)
        let highestHealthy = try XCTUnwrap(library.newestAutosave())
        XCTAssertNotEqual(highestHealthy.id, SaveLibrary.autosaveFile)

        let launcher = GameLauncher(library: library, language: .traditionalChinese)
        launcher.readsSavesAtOnce = true
        launcher.load(highestHealthy, at: date(61))
        await launcher.savesWritten()

        XCTAssertNotNil(launcher.session, launcher.message?.text ?? "")
        XCTAssertEqual(try slots(in: directory), fiveBefore, "all five healthy slots stay intact")
        let kept = try files(in: directory).filter { path, _ in
            let name = (path as NSString).lastPathComponent
            return name.hasPrefix("save-") && !name.hasSuffix(SaveLibrary.newsSuffix)
        }
        XCTAssertEqual(Array(kept.values), [newerData], "the newer-version latest is kept apart rather than overwritten")
    }
}
