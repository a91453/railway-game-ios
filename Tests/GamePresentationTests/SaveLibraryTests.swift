import Foundation
import GameCore
import GamePresentation
import XCTest

/// Stage C4: the save files. JSON with the app's name, when it was saved,
/// a summary for lists and GameCore's versioned `SavedGame`; the
/// autosave and the player's own saves; files that cannot be loaded are
/// listed with the reason.
final class SaveLibraryTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("SaveLibraryTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSavesAreListedAutosaveFirstThenTheNewest() throws {
        let library = SaveLibrary(directory: directory)
        XCTAssertEqual(library.entries(), [], "no folder yet")
        let demo = DemoWorld.make(in: .english)
        try library.save(.newGame(), as: .manual, at: date(0))
        try library.save(demo, as: .manual, at: date(60))
        try library.save(demo, as: .autosave, at: date(30))
        let entries = library.entries()
        XCTAssertEqual(entries.map(\.kind), [.autosave, .manual, .manual])
        XCTAssertEqual(entries.map(\.savedAt), [date(30), date(60), date(0)])
        XCTAssertEqual(entries[0].id, "autosave.json")
        XCTAssertEqual(entries[1].id, "save-2026-10-02 120100.json", "named by the time, in UTC")
        XCTAssertEqual(entries[1].summary, SaveSummary(world: demo))
        XCTAssertTrue(entries.allSatisfy { $0.problem == nil })
        XCTAssertEqual(try library.load(entries[1]), demo)
        XCTAssertEqual(try library.load(entries[2]), .newGame())

        // The autosave is written over; a second save at the same second gets its own name.
        try library.save(.newGame(), as: .autosave, at: date(90))
        try library.save(.newGame(), as: .manual, at: date(60))
        XCTAssertEqual(library.entries().count, 4)
        XCTAssertTrue(library.entries().contains { $0.id == "save-2026-10-02 120100-2.json" })
        XCTAssertEqual(try library.load(library.entries()[0]), .newGame())
    }

    func testTheFileNamesTheAppTheTimeAndTheVersion() throws {
        let data = try SaveLibrary.encode(DemoWorld.make(in: .english), at: date(0))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["app", "savedAt", "summary", "game"])
        XCTAssertEqual(object["app"] as? String, "RailwayGame")
        XCTAssertEqual(object["savedAt"] as? String, "2026-10-02T12:00:00Z")
        let game = try XCTUnwrap(object["game"] as? [String: Any])
        XCTAssertEqual(game["saveVersion"] as? Int, SavedGame.currentVersion)
        XCTAssertEqual(try SaveLibrary.decode(data), DemoWorld.make(in: .english))
    }

    func testLatestAutosaveReadsOnlyTheMapNeededForRotation() throws {
        let library = SaveLibrary(directory: directory)
        XCTAssertNil(library.latestAutosave())
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 250_000_000, longitude: 1_210_000_000))
        var grown = GameWorld.newGame(anchor: anchor)
        let larger = try WorldBounds(width: grown.bounds.width + 1024, height: grown.bounds.height)
        try grown.growMap(to: larger)
        for world in [GameWorld.newGame(), DemoWorld.make(in: .english), grown] {
            try library.save(world, as: .autosave, at: date(0))
            let latest = try XCTUnwrap(library.latestAutosave())
            let map = try latest.map.get()
            XCTAssertEqual(latest.stamp, library.latestAutosaveStamp())
            XCTAssertEqual(map.bounds, world.bounds)
            XCTAssertEqual(map.geoAnchor, world.geoAnchor)
            XCTAssertEqual(map.geoAnchorBounds, world.geoAnchorBounds)
            XCTAssertEqual(try library.latestAutosave(known: world)?.map.get(), map)
        }
    }

    func testLatestAutosaveRejectsInvalidHeadersAndIncompleteWorlds() throws {
        let library = SaveLibrary(directory: directory)
        let entry = try library.save(.newGame(), as: .autosave, at: date(0))
        let url = directory.appendingPathComponent(entry.id)
        let data = try Data(contentsOf: url)
        let file = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let game = try XCTUnwrap(file["game"] as? [String: Any])
        let world = try XCTUnwrap(game["world"] as? [String: Any])
        func rejected(_ value: [String: Any], _ problem: SaveError) throws {
            try JSONSerialization.data(withJSONObject: value).write(to: url, options: .atomic)
            let latest = try XCTUnwrap(library.latestAutosave())
            XCTAssertEqual(latest.map, .failure(problem))
        }
        for key in ["app", "savedAt", "summary", "game"] {
            var broken = file
            broken[key] = nil
            try rejected(broken, .notASave)
        }
        var changed = file
        var body = game
        body["saveVersion"] = nil
        changed["game"] = body
        try rejected(changed, .notASave)
        body["saveVersion"] = SavedGame.currentVersion + 1
        changed["game"] = body
        try rejected(changed, .newerVersion(SavedGame.currentVersion + 1))
        body["saveVersion"] = 0
        changed["game"] = body
        try rejected(changed, .damaged)
        body = game
        body["world"] = nil
        changed["game"] = body
        try rejected(changed, .damaged)
        for key in ["bounds", "clock", "economy", "stations", "trains", "nextStationID", "nextTrainID"] {
            var partial = world
            partial[key] = nil
            body["world"] = partial
            changed["game"] = body
            try rejected(changed, .damaged)
        }
        for key in ["geoAnchor", "geoAnchorBounds"] {
            var partial = world
            partial[key] = key == "geoAnchor" ? ["latitude": 900_000_001, "longitude": 0] : ["width": 1, "height": 1]
            body["world"] = partial
            changed["game"] = body
            try rejected(changed, .damaged)
        }
        var legacy = world
        legacy["map"] = ["width": 8, "height": 4, "occupied": []] as [String: Any]
        body["world"] = legacy
        changed["game"] = body
        try rejected(changed, .damaged) // Both map and bounds.
        legacy["bounds"] = nil
        body["world"] = legacy
        body["saveVersion"] = 5
        changed["game"] = body
        try JSONSerialization.data(withJSONObject: changed).write(to: url, options: .atomic)
        let latest = try XCTUnwrap(library.latestAutosave())
        XCTAssertEqual(try latest.map.get().bounds, try WorldBounds(width: 8192, height: 4096))
    }

    func testTheSummaryReadsInBothLanguages() {
        let summary = SaveSummary(world: DemoWorld.make(in: .english))
        XCTAssertEqual(summary.text(in: .english), "Day 1 · 00:00 · \(Money(212_640_000).moneyText) · 5 stations · 3 lines · 4 trains")
        XCTAssertEqual(summary.text(in: .traditionalChinese), "第 1 日 · 00:00 · \(Money(212_640_000).moneyText) · 5 座車站 · 3 條路線 · 4 列列車")
        XCTAssertEqual(SaveSummary(world: .newGame()).text(in: .english), "Day 1 · 00:00 · \(Money(900_000_000).moneyText) · 0 stations · 0 lines · 0 trains")
    }

    func testFilesThatCannotBeLoadedAreListedWithTheReason() throws {
        let library = SaveLibrary(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func write(_ name: String, _ text: String) throws {
            try Data(text.utf8).write(to: directory.appendingPathComponent(name))
        }
        let good = String(decoding: try SaveLibrary.encode(.newGame(), at: date(0)), as: UTF8.self)
        try write("garbage.json", "not json")
        try write("other-app.json", good.replacingOccurrences(of: #""app":"RailwayGame""#, with: #""app":"Other""#))
        let newer = SavedGame.currentVersion + 1
        try write("newer.json", good.replacingOccurrences(of: #""saveVersion":\#(SavedGame.currentVersion)"#, with: #""saveVersion":\#(newer)"#))
        try write("damaged.json", good.replacingOccurrences(of: #""width":\#(GameWorld.newGame().bounds.width)"#, with: #""width":-1"#))
        try write("notes.txt", "ignored")
        let entries = Dictionary(uniqueKeysWithValues: library.entries().map { ($0.id, $0) })
        XCTAssertEqual(Set(entries.keys), ["garbage.json", "other-app.json", "newer.json", "damaged.json"])
        XCTAssertEqual(entries["garbage.json"]?.problem, .notASave)
        XCTAssertEqual(entries["other-app.json"]?.problem, .notASave)
        XCTAssertEqual(entries["newer.json"]?.problem, .newerVersion(newer))
        XCTAssertNil(entries["damaged.json"]?.problem, "the header reads; the world is only checked on loading")
        XCTAssertThrowsError(try library.load(entries["damaged.json"]!)) { XCTAssertEqual($0 as? SaveError, .damaged) }
        XCTAssertThrowsError(try library.load(entries["newer.json"]!)) { XCTAssertEqual($0 as? SaveError, .newerVersion(newer)) }
        XCTAssertEqual(
            library.entries().map(\.id), ["damaged.json", "garbage.json", "newer.json", "other-app.json"],
            "files with a date first, then the unreadable ones by name"
        )

        XCTAssertEqual(SaveError.newerVersion(2).playerMessage(in: .english), "That save comes from a newer version of the game. Update the app to load it.")
        XCTAssertEqual(SaveError.damaged.playerMessage(in: .traditionalChinese), "這個存檔已損壞，無法讀取。")
    }

    func testTheAutosaveIsArchivedAndSavesAreDeleted() throws {
        let library = SaveLibrary(directory: directory)
        XCTAssertNoThrow(try library.archiveAutosave(), "nothing to keep")
        try library.save(.newGame(), as: .autosave, at: date(0))
        try library.archiveAutosave()
        let entries = library.entries()
        XCTAssertEqual(entries.map(\.kind), [.manual])
        XCTAssertEqual(entries[0].id, "save-2026-10-02 120000.json", "named by when it was saved")
        XCTAssertEqual(entries[0].savedAt, date(0))
        try library.delete(entries[0])
        XCTAssertEqual(library.entries(), [])
        XCTAssertThrowsError(try library.delete(entries[0])) { XCTAssertEqual($0 as? SaveError, .fileSystem) }
    }

    func testAGameIsExportedAsAFileToShare() throws {
        let url = try SaveLibrary.exportFile(for: DemoWorld.make(in: .english), at: date(0))
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(url.lastPathComponent, "Railway Game 2026-10-02 120000.railwaygame")
        XCTAssertEqual(try SaveLibrary.decode(Data(contentsOf: url)), DemoWorld.make(in: .english))
    }

    /// Decision 381: a save in the list is exported as the game menu
    /// exports the game being played, named by when it was saved; the
    /// row's menu offers what each kind of save can do.
    func testASaveInTheListIsExportedAndItsMenuFitsItsKind() throws {
        let library = SaveLibrary(directory: directory)
        let demo = DemoWorld.make(in: .english)
        try library.save(demo, as: .manual, at: date(60))
        try library.save(.newGame(), as: .autosave, at: date(30))
        try Data("not a save".utf8).write(to: directory.appendingPathComponent("save-broken.json"))
        let entries = library.entries()
        let manual = try XCTUnwrap(entries.first { $0.kind == .manual && $0.problem == nil })
        let autosave = try XCTUnwrap(entries.first { $0.kind == .autosave })
        let broken = try XCTUnwrap(entries.first { $0.problem != nil })

        let url = try library.exportFile(of: manual)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(url.lastPathComponent, "Railway Game 2026-10-02 120100.railwaygame")
        XCTAssertEqual(try SaveLibrary.decode(Data(contentsOf: url)), demo)
        XCTAssertThrowsError(try library.exportFile(of: broken))

        XCTAssertEqual(SaveListText.RowAction.available(for: manual), [.rename, .export, .delete])
        XCTAssertEqual(SaveListText.RowAction.available(for: autosave), [.export, .delete])
        XCTAssertEqual(SaveListText.RowAction.available(for: broken), [.delete])
        XCTAssertEqual(SaveListText.rowMenuIdentifier(of: manual), "saves.menu.\(manual.id)")
        XCTAssertEqual(SaveListText.RowAction.allCases.map { $0.title(in: .traditionalChinese) }, ["重新命名", "匯出", "刪除"])
        XCTAssertEqual(SaveListText.rowMenuLabel(in: .english), "Save Options")
    }

    func testStreamingHeaderHandlesMultiChunkWorldInAnyKeyOrder() throws {
        let library = SaveLibrary(directory: directory)
        let demo = DemoWorld.make(in: .english)
        let row = try library.save(demo, as: .manual, at: date(0), named: "大圖測試 \\\"站名\\\" 🚉")
        try library.save(demo, as: .autosave, at: date(30), row: row.id)

        // Inject multi-hundred-KB nested JSON inside "world" (well across
        // the 64 KiB streaming chunk boundary) and place "saveVersion",
        // "summary", and "row" AFTER the huge "world" object to verify key
        // order independence and chunk-boundary string/UTF-8 handling.
        let baseData = try Data(contentsOf: directory.appendingPathComponent("autosave.json"))
        let file = try XCTUnwrap(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        let game = try XCTUnwrap(file["game"] as? [String: Any])
        var world = try XCTUnwrap(game["world"] as? [String: Any])
        let fillerChunk = String(repeating: "新幹線🚉路線\"測試\"\\/", count: 6_000)
        world["largeFiller"] = [fillerChunk, ["nested": fillerChunk, "count": 42]]
        let orderedJSON = """
        {
          "app": "RailwayGame",
          "news": {"entries": [\(String(repeating: #"{"title":"測試"}"#, count: 1_500).replacingOccurrences(of: "}{", with: "},{"))]},
          "game": {
            "world": \(String(decoding: try JSONSerialization.data(withJSONObject: world), as: UTF8.self)),
            "saveVersion": \(SavedGame.currentVersion)
          },
          "savedAt": "2026-10-02T12:00:30Z",
          "row": "\(row.id)",
          "summary": \(String(decoding: try JSONSerialization.data(withJSONObject: try XCTUnwrap(file["summary"])), as: UTF8.self))
        }
        """
        let autosaveURL = directory.appendingPathComponent("autosave.json")
        try Data(orderedJSON.utf8).write(to: autosaveURL, options: .atomic)
        XCTAssertGreaterThan(try Data(contentsOf: autosaveURL).count, 180_000)

        let fresh = SaveLibrary(directory: directory)
        let entries = fresh.entries()
        let listedAutosave = try XCTUnwrap(entries.first { $0.id == "autosave.json" })
        XCTAssertNil(listedAutosave.problem)
        XCTAssertEqual(listedAutosave.row, row.id)
        XCTAssertEqual(listedAutosave.summary, SaveSummary(world: demo))

        let latest = try XCTUnwrap(fresh.latestAutosave())
        let map = try latest.map.get()
        XCTAssertEqual(map.bounds, demo.bounds)
        XCTAssertEqual(map.geoAnchor, demo.geoAnchor)
        XCTAssertEqual(map.geoAnchorBounds, demo.geoAnchorBounds)

        // Corrupt JSON inside a large "world" block must still be rejected as .notASave.
        let truncated = String(orderedJSON.dropLast(5))
        try Data(truncated.utf8).write(to: autosaveURL, options: .atomic)
        let damagedEntries = SaveLibrary(directory: directory).entries()
        XCTAssertEqual(damagedEntries.first { $0.id == "autosave.json" }?.problem, .notASave)
        XCTAssertEqual(SaveLibrary(directory: directory).latestAutosave()?.map, .failure(.notASave))

        // Overwriting a manual row with an existing earlier version must still
        // skip identical retries while keeping genuine progressions, even when
        // both files share the same summary with a multi-chunk world payload.
        var grown = demo
        try grown.advance(ticks: 3)
        try fresh.save(grown, as: .manual, at: date(60), row: row.id)
        try fresh.save(grown, as: .manual, at: date(120), row: row.id)
        try grown.advance(ticks: 3)
        try fresh.save(grown, as: .manual, at: date(180), row: row.id)
        let updatedRow = try XCTUnwrap(SaveLibrary(directory: directory).entries().first { $0.id == row.id })
        XCTAssertEqual(updatedRow.earlierVersions, 2)

        // Two saves with matching summaries but differing savedAt timestamps
        // should still detect identical worlds across the raw world slice path
        // without creating a duplicate version when another manual save arrives.
        try fresh.save(grown, as: .manual, at: date(240), row: row.id)
        let afterRetry = try XCTUnwrap(SaveLibrary(directory: directory).entries().first { $0.id == row.id })
        XCTAssertEqual(afterRetry.earlierVersions, 2)
    }

    func testStreamingAutosaveHeaderValidatesLegacyTilesCount() throws {
        let library = SaveLibrary(directory: directory)
        let entry = try library.save(.newGame(), as: .autosave, at: date(0))
        let url = directory.appendingPathComponent(entry.id)
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var game = try XCTUnwrap(file["game"] as? [String: Any])
        var world = try XCTUnwrap(game["world"] as? [String: Any])
        world["bounds"] = nil
        world["map"] = ["width": 2, "height": 3, "tiles": [0, 1, 2, 3, 4, 5]] as [String: Any]
        game["world"] = world
        game["saveVersion"] = 5
        file["game"] = game
        try JSONSerialization.data(withJSONObject: file).write(to: url, options: .atomic)
        let valid = try XCTUnwrap(library.latestAutosave())
        XCTAssertEqual(try valid.map.get().bounds, try WorldBounds(width: 2048, height: 3072))

        var badWorld = world
        badWorld["map"] = ["width": 2, "height": 3, "tiles": [0, 1, 2]] as [String: Any]
        game["world"] = badWorld
        file["game"] = game
        try JSONSerialization.data(withJSONObject: file).write(to: url, options: .atomic)
        XCTAssertEqual(library.latestAutosave()?.map, .failure(.damaged))
    }

    /// 2026-10-02 12:00:00 UTC plus `seconds`.
    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_790_942_400 + seconds)
    }
}
