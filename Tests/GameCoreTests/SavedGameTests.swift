import Foundation
@testable import GameCore
import XCTest

/// Stage C4: the versioned save. Version 1 is the world's `Codable` form;
/// version 2 (Stage E1) writes only the map's occupied tiles; version 3
/// (decision 49) can hold ring lines; version 4 (Stage E2) a real-world
/// map's anchor; version 5 (Stage F2) the spacing exemptions; version 6
/// (Stage F3d) the world's bounds in world units instead of a map of tiles.
/// Unknown versions are refused, and every committed save in
/// `SaveFixtures/` keeps loading (see its README).
final class SavedGameTests: XCTestCase {
    private static func currentVersion(of data: Data) -> Data {
        var text = String(decoding: data, as: UTF8.self)
        let dollars = !text.contains(#""saveVersion" : 76,"#)
        for version in 8..<SavedGame.currentVersion {
            text = text.replacingOccurrences(of: #""saveVersion" : \#(version),"#, with: #""saveVersion" : \#(SavedGame.currentVersion),"#)
        }
        return Data((dollars ? newTaiwanDollars(ofSaveText: text) : text).utf8)
    }

    /// `scale` 3 is the same world in New Taiwan dollars: what a save of
    /// it written before version 76 reads as (decision 499).
    private func makeWorld(scale: Int64 = 1) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 16_384, height: 8_192), economy: GameEconomy(balance: Money(1_000_000 * scale), costs: testCosts.times(scale)),
            clock: GameClock(speed: .normal)
        )
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 9_216, y: 3_072))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 2_048, y: 3_072)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 7_680, y: 4_608)).id
        try world.addTrackPlatform(west, on: edge, from: 1_024, to: 3_072)
        try world.addTrackPlatform(east, on: edge, from: 6_144, to: 8_192)
        try world.createLine(named: "Main", stops: [west, east])
        try world.advance(ticks: 3)
        return world
    }

    func testASaveIsTheVersionAndTheWorld() throws {
        let world = try makeWorld()
        let data = try JSONEncoder().encode(SavedGame(world: world))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["saveVersion", "world"])
        XCTAssertEqual(object["saveVersion"] as? Int, SavedGame.currentVersion)
        XCTAssertEqual(SavedGame.currentVersion, 123)
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: data).world, world)
        // The world inside is exactly the world's own form.
        let world2 = try JSONSerialization.data(withJSONObject: object["world"] as Any)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: world2), world)
    }

    func testUnknownVersionsAndBadWorldsAreRefused() throws {
        let world = String(decoding: try JSONEncoder().encode(try makeWorld()), as: UTF8.self)
        func decode(_ json: String) throws -> SavedGame {
            try JSONDecoder().decode(SavedGame.self, from: Data(json.utf8))
        }
        XCTAssertNoThrow(try decode(#"{"saveVersion": 1, "world": \#(world)}"#))
        XCTAssertNoThrow(try decode(#"{"saveVersion": 2, "world": \#(world)}"#))
        XCTAssertNoThrow(try decode(#"{"saveVersion": 3, "world": \#(world)}"#))
        XCTAssertNoThrow(try decode(#"{"saveVersion": 4, "world": \#(world)}"#))
        XCTAssertNoThrow(try decode(#"{"saveVersion": 5, "world": \#(world)}"#))
        XCTAssertNoThrow(try decode(#"{"saveVersion": 6, "world": \#(world)}"#))
        XCTAssertNoThrow(try decode(#"{"saveVersion": 7, "world": \#(world)}"#))
        XCTAssertNoThrow(try decode(#"{"saveVersion": 8, "world": \#(world)}"#))
        XCTAssertThrowsError(try decode(#"{"saveVersion": \#(SavedGame.currentVersion + 1), "world": \#(world)}"#), "a later version is not guessed at")
        XCTAssertThrowsError(try decode(#"{"saveVersion": 0, "world": \#(world)}"#))
        XCTAssertThrowsError(try decode(#"{"saveVersion": -1, "world": \#(world)}"#))
        XCTAssertThrowsError(try decode(#"{"saveVersion": "1", "world": \#(world)}"#))
        XCTAssertThrowsError(try decode(#"{"world": \#(world)}"#), "no version")
        XCTAssertThrowsError(try decode(#"{"saveVersion": 1}"#), "no world")
        XCTAssertThrowsError(try decode(#"{"saveVersion": 1, "world": {}}"#), "GameCore refuses the world")
    }

    /// Version 6 (Stage F3d): the world is saved as its bounds in world
    /// units, with no map of tiles, and a train's movement no longer writes
    /// the grid's empty path. The forms before it, the map as its occupied
    /// tiles (version 2) and with every tile written out (version 1), still
    /// read into the same world, at 1024 units a tile.
    func testTheWorldIsSavedAsItsBoundsInWorldUnits() throws {
        var world = try makeWorld()
        let train = try world.purchaseTrain(named: "T1").id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 2_048))
        try world.setTrainMovementRate(train, to: 64)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        XCTAssertNil(object["map"])
        let bounds = try XCTUnwrap(object["bounds"] as? [String: Any])
        XCTAssertEqual(bounds as? [String: Int], ["width": 16_384, "height": 8_192])
        let movement = try XCTUnwrap((object["trains"] as? [[String: Any]])?.first?["movement"] as? [String: Any])
        XCTAssertNil(movement["continuation"], "the grid's path is no longer written")
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: Data(Self.replacingMap(of: world, with: Self.denseMap(of: world)).utf8)), world)
        XCTAssertEqual(
            try JSONDecoder().decode(GameWorld.self, from: Data(Self.replacingMap(of: world, with: #"{"width":16,"height":8,"occupied":[]}"#).utf8)),
            world
        )
    }

    /// Stage F3d's step from version 5: a world's map of `w × h` tiles is
    /// read as bounds `1024w × 1024h` units, whatever version says so, and
    /// a movement's empty `"continuation"` is read and dropped. A node or a
    /// station the map would not have held is refused as before.
    func testAMapOfTilesMigratesToBoundsAtTheTilesWidth() throws {
        let world = try makeWorld()
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        object["bounds"] = nil
        func load(width: Int, height: Int, version: Int = 5) throws -> GameWorld {
            var old = object
            old["map"] = ["width": width, "height": height, "occupied": [Any]()]
            let save = try JSONSerialization.data(withJSONObject: ["saveVersion": version, "world": old])
            return try JSONDecoder().decode(SavedGame.self, from: save).world
        }
        for version in 1...7 {
            XCTAssertEqual(try load(width: 16, height: 8, version: version), try makeWorld(scale: 3), "version \(version)")
        }
        XCTAssertEqual(try load(width: 1_024, height: 1_024).bounds, .standard)
        XCTAssertEqual(try load(width: 1_024, height: 9).bounds, try WorldBounds(width: 1_048_576, height: 9_216))
        XCTAssertEqual(try load(width: 10, height: 5).bounds, try WorldBounds(width: 10_240, height: 5_120), "the last node, at x 9216, and East, at y 4608, inside")
        // The line's last node, at x 9216, lies outside a map 9 tiles wide,
        // and East's point, at y 4608, outside one 4 tiles high.
        XCTAssertThrowsError(try load(width: 9, height: 5))
        XCTAssertThrowsError(try load(width: 10, height: 4))
        XCTAssertThrowsError(try load(width: 1_025, height: 8), "a map larger than any build wrote")

        // A save of the migrated world, in the current version, writes its
        // bounds.
        let migrated = try load(width: 16, height: 8)
        let saved = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(SavedGame(world: migrated))) as? [String: Any])
        XCTAssertEqual(saved["saveVersion"] as? Int, SavedGame.currentVersion)
        let savedWorld = try XCTUnwrap(saved["world"] as? [String: Any])
        XCTAssertNil(savedWorld["map"])
        XCTAssertEqual(savedWorld["bounds"] as? [String: Int], ["width": 16_384, "height": 8_192])
    }

    /// A world gives its bounds or its legacy map, exactly one of them.
    func testAWorldNeedsItsBoundsOrItsMapButNotBoth() throws {
        let world = try makeWorld()
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        func load(_ change: (inout [String: Any]) -> Void) -> GameWorld? {
            var changed = object
            change(&changed)
            return try? JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: changed))
        }
        XCTAssertEqual(load { _ in }, world)
        XCTAssertNil(load { $0["bounds"] = nil }, "neither")
        XCTAssertNil(load { $0["map"] = ["width": 16, "height": 8, "occupied": [Any]()] }, "both")
        XCTAssertNil(load { $0["bounds"] = ["width": 16_384, "height": 0] }, "no height")
        XCTAssertNil(load { $0["bounds"] = ["width": 33_554_433, "height": 8_192] }, "too wide")
        XCTAssertNil(load { $0["bounds"] = ["width": 9_215, "height": 8_192] }, "the line's last node, at x 9216, outside")
        XCTAssertEqual(load { $0["bounds"] = ["width": 9_217, "height": 4_609] }?.bounds, try WorldBounds(width: 9_217, height: 4_609), "a unit beyond the last node and East")
    }

    /// A new game's 16 km map (Stage E1) saves in a few hundred bytes: the
    /// map that wrote every tile made it 13 MB.
    func testALargeMapSavesOnlyWhatStandsOnIt() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 1_048_576, height: 1_048_576), economy: GameEconomy(balance: 1_000_000, costs: testCosts))
        try world.buildStation(named: "Far", at: PlanPoint(x: 1_024_512, y: 1_044_992))
        let data = try JSONEncoder().encode(SavedGame(world: world))
        XCTAssertLessThan(data.count, 1_000)
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: data).world, world)
    }

    func testMalformedLegacyMapsAreRefused() throws {
        let world = try makeWorld()
        func load(_ map: String) -> GameWorld? {
            try? JSONDecoder().decode(GameWorld.self, from: Data(Self.replacingMap(of: world, with: map).utf8))
        }
        XCTAssertEqual(load(#"{"width":16,"height":8,"occupied":[]}"#), world)
        XCTAssertEqual(load(try Self.denseMap(of: world)), world)
        let empty = #"{"empty":{}}"#
        XCTAssertNil(load(#"{"width":16,"height":8,"occupied":[{"x":1,"y":1,"tile":\#(empty)}]}"#), "an empty tile listed")
        XCTAssertNil(load(#"{"width":16,"height":8,"occupied":[{"x":16,"y":4,"tile":\#(empty)}]}"#), "off the map")
        XCTAssertNil(load(#"{"width":16,"height":8,"occupied":[{"x":7,"y":4}]}"#), "no tile")
        XCTAssertNil(load(#"{"width":16,"height":8,"occupied":[{"x":7,"y":4,"tile":{"lake":{}}}]}"#), "an unknown kind of tile")
        XCTAssertNil(load(#"{"width":16,"height":8,"tiles":[\#(empty)]}"#), "too few tiles")
        XCTAssertNil(load(#"{"width":16,"height":8}"#), "neither form")
        XCTAssertNil(load(#"{"width":16,"height":8,"occupied":[],"tiles":[]}"#), "both forms")
        XCTAssertNil(load(#"{"width":1025,"height":8,"occupied":[]}"#), "too wide")
        XCTAssertNil(load(#"{"width":0,"height":8,"occupied":[]}"#), "no size")
    }

    /// ARCHITECTURE decision 51: a save with anything of the grid in it,
    /// which only a save made by hand could hold (the app built nothing on
    /// the grid in any save it wrote, see `SaveFixtures/`), is refused with
    /// the reason, not loaded without it: grid track or a station on a tile
    /// in the map, a station on tiles, a train at a grid node or on a grid
    /// link, with a body or a path on the grid, or holding grid track. A
    /// path that is `[]`, as every save writes it, still loads.
    func testHandMadeSavesWithGridContentAreRefusedWithTheReason() throws {
        var world = try makeWorld()
        let train = try world.purchaseTrain(named: "T1").id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 2_048))
        let saved = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        func refusal(_ change: (inout [String: Any]) -> Void) -> String? {
            var object = saved
            change(&object)
            do {
                let data = try JSONSerialization.data(withJSONObject: object)
                _ = try JSONDecoder().decode(GameWorld.self, from: data)
                return nil
            } catch {
                return "\(error)"
            }
        }
        func changingTrain(_ key: String, to value: Any) -> (inout [String: Any]) -> Void {
            { object in
                var trains = object["trains"] as! [[String: Any]]
                trains[0][key] = value
                object["trains"] = trains
            }
        }
        func changingStation(_ change: @escaping (inout [String: Any]) -> Void) -> (inout [String: Any]) -> Void {
            { object in
                var stations = object["stations"] as! [[String: Any]]
                change(&stations[1])
                object["stations"] = stations
            }
        }
        let tile: [String: Any] = ["x": 1, "y": 1]
        var movement = (saved["trains"] as! [[String: Any]])[0]["movement"] as? [String: Any] ?? ["rate": 0, "cursor": 0]
        movement["continuation"] = [tile]
        let changes: [(String, (inout [String: Any]) -> Void)] = [
            ("grid track on the map", { $0["bounds"] = nil; $0["map"] = ["width": 16, "height": 8, "occupied": [["x": 1, "y": 1, "tile": ["track": ["connections": 10]]]]] }),
            ("a station on a tile of the map", { $0["bounds"] = nil; $0["map"] = ["width": 16, "height": 8, "occupied": [["x": 7, "y": 4, "tile": ["station": ["id": 2]]]]] }),
            ("a turnout in the old form of the map", { object in
                let tiles = (0..<(16 * 8)).map { $0 == 9 ? ["turnout": ["connections": 11, "stem": 1]] : ["empty": [String: Any]()] }
                object["bounds"] = nil
                object["map"] = ["width": 16, "height": 8, "tiles": tiles]
            }),
            ("a station on tiles", changingStation { $0["position"] = ["x": 7, "y": 4]; $0["point"] = nil }),
            ("a station grown onto tiles", changingStation { $0["annexes"] = [tile] }),
            ("a train at a grid node", changingTrain("position", to: ["atNode": ["tile": tile, "heading": "east"]])),
            ("a train on a grid link", changingTrain("position", to: ["onLink": ["from": tile, "to": ["x": 2, "y": 1], "offset": 512]])),
            ("a train with a body on the grid", changingTrain("trail", to: [tile])),
            ("a train with a path on the grid", changingTrain("movement", to: movement)),
            ("a train holding a grid tile", changingTrain("reservation", to: [["tile": tile]])),
            ("a train holding a grid link", changingTrain("reservation", to: [["link": [tile, ["x": 2, "y": 1]]]])),
        ]
        for (what, change) in changes {
            let reason = refusal(change)
            XCTAssertNotNil(reason, "\(what) loaded")
            XCTAssertTrue(reason?.contains("the grid was removed in Stage F3c") == true, "\(what): \(reason ?? "loaded")")
        }
        XCTAssertNil(refusal { _ in }, "the save as written loads")
        XCTAssertNil(refusal(changingTrain("trail", to: [Any]())), "an empty body on the grid is no body")
        movement["continuation"] = [Any]()
        XCTAssertNil(refusal(changingTrain("movement", to: movement)), "an empty path on the grid, as saves before version 6 wrote it")
    }

    /// `world`'s JSON with its bounds replaced by the legacy `map`.
    private static func replacingMap(of world: GameWorld, with map: String) throws -> String {
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        object["bounds"] = nil
        object["map"] = try JSONSerialization.jsonObject(with: Data(map.utf8))
        return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    /// `world`'s bounds as a map of 1024-unit tiles with every tile written
    /// out, as saves of version 1 wrote it: every tile empty ground.
    private static func denseMap(of world: GameWorld) throws -> String {
        let (width, height) = (Int(world.bounds.width / 1_024), Int(world.bounds.height / 1_024))
        let tiles = Array(repeating: #"{"empty":{}}"#, count: width * height)
        return #"{"width":\#(width),"height":\#(height),"tiles":[\#(tiles.joined(separator: ","))]}"#
    }

    /// The keys of save versions 53 to 60 are written only with a value, as
    /// the older ones of lines, stations and the line accounts are: an
    /// explicit `null`, which no build writes, is refused.
    func testTheNewerKeysRefuseAnExplicitNull() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v60-trip-log.json"))
        XCTAssertNoThrow(try JSONDecoder().decode(SavedGame.self, from: data))
        func refuses(_ key: String, _ change: (inout [String: Any]) -> Void, file: StaticString = #filePath, line: UInt = #line) throws {
            var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            var world = try XCTUnwrap(object["world"] as? [String: Any])
            change(&world)
            object["world"] = world
            let broken = try JSONSerialization.data(withJSONObject: object)
            XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: broken), "\(key): null", file: file, line: line)
        }
        for key in ["realisticOperation", "blockSections", "curveSpeedLimits", "tripLog"] {
            try refuses(key) { $0[key] = NSNull() }
        }
        for key in ["code", "dwellSeconds", "depot", "depots"] {
            try refuses(key) { world in
                var lines = world["lines"] as! [[String: Any]]
                lines[0][key] = NSNull()
                world["lines"] = lines
            }
        }
        try refuses("commerce") { world in
            var stations = world["stations"] as! [[String: Any]]
            stations[0]["commerce"] = NSNull()
            world["stations"] = stations
        }
        for key in ["trips", "lateTrips"] {
            try refuses(key) { world in
                var accounts = world["lineAccounts"] as! [String: Any]
                var lines = accounts["lines"] as! [[String: Any]]
                var days = lines[0]["days"] as! [[String: Any]]
                var tally = days[0]["tally"] as! [String: Any]
                tally[key] = NSNull()
                days[0]["tally"] = tally
                lines[0]["days"] = days
                accounts["lines"] = lines
                world["lineAccounts"] = accounts
            }
        }
    }

    /// Every committed save of every version still loads, round-trips and
    /// runs on.
    func testEveryCommittedSaveStillLoads() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.fixtures.path).filter { $0.hasSuffix(".json") }.sorted()
        XCTAssertFalse(names.isEmpty)
        for name in names {
            let data = try Data(contentsOf: Self.fixtures.appendingPathComponent(name))
            let game = try JSONDecoder().decode(SavedGame.self, from: data)
            let again = try JSONDecoder().decode(SavedGame.self, from: try JSONEncoder().encode(game))
            XCTAssertEqual(again, game, name)
            var world = game.world
            XCTAssertNoThrow(try world.advance(ticks: 60), name)
        }
    }

    /// The version 1 save: the demo map after 90 minutes (Stage C4), with
    /// stations at points, an elevated edge, lines, trains under traffic
    /// control, waiting passengers and the company's accounts.
    func testTheVersionOneSaveReadsAsItWasWritten() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v1-demo-90-minutes.json"))
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world.clock.now, GameTime(minutes: 90))
        XCTAssertEqual(world.stations.map(\.name), ["West", "Central", "East", "North", "South"])
        XCTAssertEqual(world.stations[1].point, PlanPoint(x: 16_384, y: 12_288))
        XCTAssertEqual(world.trackPlatforms(of: world.stations[1].id).count, 2)
        XCTAssertEqual(world.network.edges.map(\.structure), [.surface, .elevated])
        XCTAssertEqual(world.lines.map(\.name), ["Line 1", "Line 2"])
        XCTAssertEqual(world.trains.map(\.name), ["Train 1", "Train 2"])
        XCTAssertTrue(world.isTrafficControlEnabled)
        XCTAssertEqual(world.accounts.mode, .management)
        XCTAssertEqual(world.economy.balance, Money(-60_600 * 3), "the dollars it saved, as New Taiwan dollars (decision 499)")
    }

    /// The version 2 save (Stage E1): the demo map after 90 minutes, in the
    /// middle of a new game's 16 km map, which is saved as its size and no
    /// occupied tiles.
    func testTheVersionTwoSaveReadsAsItWasWritten() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v2-demo-90-minutes.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 2)
        let map = try XCTUnwrap((object["world"] as? [String: Any])?["map"] as? [String: Any])
        XCTAssertEqual(map["width"] as? Int, 1_024)
        XCTAssertEqual(map["height"] as? Int, 1_024)
        XCTAssertEqual((map["occupied"] as? [Any])?.count, 0)

        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world.bounds, .standard, "1024 tiles of 1024 units a side")
        XCTAssertEqual(world.clock.now, GameTime(minutes: 90))
        XCTAssertEqual(world.stations.map(\.name), ["West", "Central", "East", "North", "South"])
        XCTAssertEqual(world.stations[1].point, PlanPoint(x: 524_288, y: 524_288))
        XCTAssertEqual(world.trackPlatforms(of: world.stations[1].id).count, 2)
        XCTAssertEqual(world.network.edges.map(\.structure), [.surface, .elevated])
        XCTAssertEqual(world.lines.map(\.name), ["Line 1", "Line 2"])
        XCTAssertEqual(world.trains.map(\.name), ["Train 1", "Train 2"])
        XCTAssertTrue(world.isTrafficControlEnabled)
        XCTAssertEqual(world.accounts.mode, .management)
        XCTAssertEqual(world.economy.balance, Money(131_595_600 * 3), "the dollars it saved, as New Taiwan dollars (decision 499)")
    }

    /// The version 3 save (decision 49): the demo map after 90 minutes,
    /// with the Ring Line round Central on two tracks, a train each way,
    /// both sent out since it opened.
    func testTheVersionThreeSaveReadsAsItWasWritten() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v3-demo-90-minutes.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 3)
        let lines = try XCTUnwrap((object["world"] as? [String: Any])?["lines"] as? [[String: Any]])
        XCTAssertEqual(lines.map { $0["ring"] as? Bool }, [nil, nil, true])

        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world.clock.now, GameTime(minutes: 90))
        XCTAssertEqual(world.stations.map(\.name), ["West", "Central", "East", "North", "South"])
        XCTAssertEqual(world.network.edges.count, 10)
        XCTAssertEqual(world.lines.map(\.name), ["Line 1", "Line 2", "Ring Line"])
        XCTAssertEqual(world.lines.map(\.isRing), [false, false, true])
        XCTAssertEqual(world.trains.map(\.name), ["Train 1", "Train 2", "Ring Train 1", "Ring Train 2"])
        let ring = world.lines[2]
        XCTAssertEqual(ring.trains.map { ring.ringDirection(of: $0) }, [.inner, .outer])
        XCTAssertNotNil(ring.lastDispatch)
        XCTAssertNotNil(ring.outerLastDispatch)
        XCTAssertTrue(world.isTrafficControlEnabled)
        XCTAssertEqual(world.accounts.mode, .management)
    }

    /// The version 4 save (Stage E2): the same demo map after 90 minutes,
    /// laid over the Earth with its middle at Taipei Main Station.
    func testTheVersionFourSaveReadsAsItWasWritten() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v4-real-world-demo-90-minutes.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 4)
        let anchor = try XCTUnwrap((object["world"] as? [String: Any])?["geoAnchor"] as? [String: Int64])
        XCTAssertEqual(anchor, ["latitude": 250_479_308, "longitude": 1_215_170_046])

        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world.geoAnchor, GeoAnchor(latitude: 250_479_308, longitude: 1_215_170_046))
        XCTAssertEqual(world.clock.now, GameTime(minutes: 90))
        XCTAssertEqual(world.bounds, .standard)
        XCTAssertEqual(world.stations.map(\.name), ["West", "Central", "East", "North", "South"])
        XCTAssertEqual(world.lines.map(\.name), ["Line 1", "Line 2", "Ring Line"])
        XCTAssertEqual(world.lines.map(\.isRing), [false, false, true])
        XCTAssertEqual(world.economy.balance, Money(69_962_900 * 3), "the dollars it saved, as New Taiwan dollars (decision 499)")

        // The anchor is the only difference from the version 3 save.
        let three = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: Self.fixtures.appendingPathComponent("v3-demo-90-minutes.json"))).world
        var blank = world
        blank.setGeoAnchor(nil)
        XCTAssertEqual(blank, three)
    }

    /// A version 4 save with a siding 192 (3 m) beside Line 1 (Stage F2,
    /// ARCHITECTURE decision 52): the version 4 build allowed it. It loads
    /// with that pair exempt, and saving it again gives the version 6 save
    /// byte for byte (the version 5 build gave the version 5 save).
    func testTheVersionFourSidingSaveKeepsItsSiding() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v4-demo-siding-90-minutes.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 4)
        let network = try XCTUnwrap((object["world"] as? [String: Any])?["network"] as? [String: Any])
        XCTAssertNil(network["spacingExemptions"])

        let game = try JSONDecoder().decode(SavedGame.self, from: data)
        let world = game.world
        XCTAssertEqual(world.clock.now, GameTime(minutes: 90))
        XCTAssertEqual(world.network.edges.count, 11)
        let siding = try XCTUnwrap(world.network.edge(.edge(11)))
        XCTAssertEqual(world.network.node(siding.from)?.position, WorldCoordinate(x: 526_336, y: 524_096, z: 0))
        XCTAssertEqual(world.network.node(siding.to)?.position, WorldCoordinate(x: 529_408, y: 524_096, z: 0))
        XCTAssertEqual(world.network.spacingExemptions, [TrackEdgePair(.edge(1), .edge(11))])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let eight = try Data(contentsOf: Self.fixtures.appendingPathComponent("v8-demo-siding-90-minutes.json"))
        XCTAssertEqual(try encoder.encode(game), Self.currentVersion(of: eight))
    }

    /// The version 5 save (Stage F2): the same game, listing the siding and
    /// Line 1 as built too close before the rule.
    func testTheVersionFiveSaveReadsAsItWasWritten() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v5-demo-siding-90-minutes.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 5)
        let network = try XCTUnwrap((object["world"] as? [String: Any])?["network"] as? [String: Any])
        XCTAssertEqual(network["spacingExemptions"] as? [[Int]], [[1, 11]])

        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let four = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: Self.fixtures.appendingPathComponent("v4-demo-siding-90-minutes.json"))).world
        XCTAssertEqual(world, four)
        XCTAssertEqual(world.lines.map(\.name), ["Line 1", "Line 2", "Ring Line"])
    }

    /// The version 6 save (Stage F3d): the version 5 save read by the
    /// Stage F3d build and saved again. Its world is `"bounds"` of 2^20
    /// units a side, the version 5 map of 1024 tiles; it has no `"map"`, and
    /// no movement writes `"continuation"`. It is the same world, and saving
    /// it again gives it byte for byte.
    func testTheVersionSixSaveReadsAsItWasWritten() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v6-demo-siding-90-minutes.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 6)
        let saved = try XCTUnwrap(object["world"] as? [String: Any])
        XCTAssertNil(saved["map"])
        XCTAssertEqual(saved["bounds"] as? [String: Int], ["width": 1_048_576, "height": 1_048_576])
        let movements = try XCTUnwrap(saved["trains"] as? [[String: Any]]).compactMap { $0["movement"] as? [String: Any] }
        XCTAssertFalse(movements.isEmpty)
        XCTAssertTrue(movements.allSatisfy { $0["continuation"] == nil })

        let game = try JSONDecoder().decode(SavedGame.self, from: data)
        let five = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: Self.fixtures.appendingPathComponent("v5-demo-siding-90-minutes.json"))).world
        XCTAssertEqual(game.world, five)
        XCTAssertEqual(game.world.bounds, .standard)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let eight = try Data(contentsOf: Self.fixtures.appendingPathComponent("v8-demo-siding-90-minutes.json"))
        XCTAssertEqual(try encoder.encode(game), Self.currentVersion(of: eight), "saved again by a later build, the current version")
    }

    /// The version 7 save (Stage U2): the version 6 save read by the
    /// Stage U2 build and saved again: only its version differs, as no train
    /// in it follows another. Saving it again gives the version 8 save.
    func testTheVersionSevenSaveReadsAsItWasWritten() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v7-demo-siding-90-minutes.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 7)
        let six = try Data(contentsOf: Self.fixtures.appendingPathComponent("v6-demo-siding-90-minutes.json"))
        let sixText = String(decoding: six, as: UTF8.self)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), sixText.replacingOccurrences(of: #""saveVersion" : 6"#, with: #""saveVersion" : 7"#))

        let game = try JSONDecoder().decode(SavedGame.self, from: data)
        XCTAssertEqual(game.world, try JSONDecoder().decode(SavedGame.self, from: six).world)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let eight = try Data(contentsOf: Self.fixtures.appendingPathComponent("v8-demo-siding-90-minutes.json"))
        XCTAssertEqual(try encoder.encode(game), Self.currentVersion(of: eight), "saved again by a later build, the current version")
    }

    /// The version 8 save (Stage V2): the version 7 save read by the
    /// Stage V2 build and saved again: only its version differs, as no
    /// service in it stands aside at a passing place. Saving it again gives
    /// it byte for byte.
    func testTheVersionEightSaveReadsAsItWasWritten() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v8-demo-siding-90-minutes.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 8)
        let seven = try Data(contentsOf: Self.fixtures.appendingPathComponent("v7-demo-siding-90-minutes.json"))
        let sevenText = String(decoding: seven, as: UTF8.self)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), sevenText.replacingOccurrences(of: #""saveVersion" : 7"#, with: #""saveVersion" : 8"#))

        let game = try JSONDecoder().decode(SavedGame.self, from: data)
        XCTAssertEqual(game.world, try JSONDecoder().decode(SavedGame.self, from: seven).world)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertEqual(try encoder.encode(game), Self.currentVersion(of: data))
    }

    func testVersionNineKeepsActualVisitsAndResumesAtTheExactClearanceSecond() throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        for name in ["v9-scheduled-meet.json", "v9-scheduled-clearance.json"] {
            let data = try Data(contentsOf: Self.fixtures.appendingPathComponent(name))
            let game = try JSONDecoder().decode(SavedGame.self, from: data)
            XCTAssertEqual(try encoder.encode(game), Self.currentVersion(of: data))
            XCTAssertNotNil(game.world.scheduledTrafficWait(of: TrainID(rawValue: 1)))
            var world = game.world
            if name.contains("clearance") {
                XCTAssertEqual(world.trains[1].trafficVisits.first?.departure, GameTime(seconds: 388))
                try world.advance(ticks: 270)
                XCTAssertNotNil(world.scheduledTrafficWait(of: TrainID(rawValue: 1)))
                try world.advance(ticks: 10)
                XCTAssertNil(world.scheduledTrafficWait(of: TrainID(rawValue: 1)))
            } else {
                try world.advance(ticks: 12_000)
                XCTAssertTrue(world.trains.allSatisfy { $0.execution == nil })
            }
        }
    }

    func testVersionEightMigratesWithoutInventingActualVisits() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v8-demo-siding-90-minutes.json"))
        let game = try JSONDecoder().decode(SavedGame.self, from: data)
        XCTAssertTrue(game.world.trains.allSatisfy { $0.trafficVisits.isEmpty })
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, SavedGame.currentVersion)
    }

    func testCorruptActualTrafficVisitsAreRefused() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v9-scheduled-clearance.json"))
        let original = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        func altered(_ visits: Any) throws -> Data {
            var object = original
            var world = object["world"] as! [String: Any]
            var trains = world["trains"] as! [[String: Any]]
            trains[1]["trafficVisits"] = visits
            world["trains"] = trains; object["world"] = world
            return try JSONSerialization.data(withJSONObject: object)
        }
        let trains = (original["world"] as! [String: Any])["trains"] as! [[String: Any]]
        let visit = (trains[1]["trafficVisits"] as! [[String: Any]])[0]
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: altered(NSNull())))
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: altered([visit, visit])))
        for (key, value) in [("stop", -1), ("cycle", -1), ("station", 99), ("departure", 387), ("arrival", 391)] {
            var bad = visit; bad[key] = value
            XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: altered([bad])), key)
        }
    }

    /// `SaveFixtures/` at the repository root, found from this source file.
    static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("SaveFixtures", isDirectory: true)
    func testVersionTenPreservesItsSharedPhysicalPreferences() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v10-line-route-preferences.json"))
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let route = try XCTUnwrap(world.lines[0].routePreferences.first)
        XCTAssertEqual(route.tracks.map(\.edge), [1, 4, 5].map(TrackEdgeID.edge))
        XCTAssertEqual(route.platform.edge, .edge(5))
        XCTAssertFalse(world.isTrafficControlEnabled)
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world, world)
        try world.advance(ticks: 610)
        XCTAssertEqual(world.trains[0].movement.remainingEdges.first, .edge(4))
    }

    /// Station operation modes (Phase 5F) need no new save version: a
    /// station is written with `"operationMode"` only when it is not open,
    /// and one written without it is open, so every earlier save reads as
    /// before and a version 11 save keeps a closed station.
    func testAVersionElevenSaveKeepsAClosedStation() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v11-network-transfer.json"))
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertTrue(world.stations.allSatisfy { $0.operationMode == .normalFlow })
        try world.setStationOperationMode(StationID(rawValue: 3), to: .closed)
        try world.setStationOperationMode(StationID(rawValue: 1), to: .flowControl)
        let saved = try JSONEncoder().encode(SavedGame(world: world))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, SavedGame.currentVersion)
        let stations = try XCTUnwrap((object["world"] as? [String: Any])?["stations"] as? [[String: Any]])
        XCTAssertEqual(stations.map { $0["operationMode"] as? String }, ["flowControl", nil, "closed"])
        let loaded = try JSONDecoder().decode(SavedGame.self, from: saved).world
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(loaded.station(id: StationID(rawValue: 3))?.operationMode, .closed)
        // Open again, the save is written as before.
        try world.setStationOperationMode(StationID(rawValue: 3), to: .normalFlow)
        try world.setStationOperationMode(StationID(rawValue: 1), to: .normalFlow)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(SavedGame(world: world)), as: UTF8.self).contains("operationMode"))
    }

    func testVersionElevenPreservesAWaitingTransferAndOlderSavesStayDirect() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v11-network-transfer.json"))
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world.passengerRoutingMode, .network)
        let transfer = try XCTUnwrap(world.waitingPassengers(at: StationID(rawValue: 2)).first)
        XCTAssertEqual(transfer.journey?.origin, StationID(rawValue: 1))
        XCTAssertEqual(transfer.journey?.current, 1)
        XCTAssertEqual(world.passengerLedger(of: StationID(rawValue: 1)).waiting, 5)
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self,
            from: JSONEncoder().encode(SavedGame(world: world))).world, world)
        try world.advance(ticks: 15)
        XCTAssertGreaterThanOrEqual(world.passengerLedger(of: StationID(rawValue: 1)).arrived, 5)

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v10-line-route-preferences.json"))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: older).world.passengerRoutingMode, .direct)
    }

    /// Version 12 (Phase 6a, ARCHITECTURE decision 72): the world's land.
    /// The save holds a town round the middle of a world 32 × 24 cells (the
    /// first town of seed 1 as Phase 6a first drew it, at half the density
    /// 6b settled on), keeps it byte for byte when saved again, and runs on;
    /// older saves have no land.
    func testVersionTwelveKeepsItsLand() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v12-land-towns.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 12)
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world.land.cells.count, 437)
        XCTAssertEqual(world.land.totals, LandTotals(residents: 24_984, jobs: 16_614))
        XCTAssertFalse(world.landDemand, "the stations keep their own ridership")
        XCTAssertEqual(world.landCatchment(of: StationID(rawValue: 2)), LandTotals(residents: 24_984, jobs: 16_614))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        let land = world.land
        try world.advance(ticks: 60)
        XCTAssertEqual(world.land, land, "without demand from land, nothing changes it")

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v11-network-transfer.json"))
        XCTAssertTrue(try JSONDecoder().decode(SavedGame.self, from: older).world.land.isEmpty)
    }

    /// Version 12 with demand from land (Phase 6b, ARCHITECTURE decision
    /// 73): a served line through a town after two days and ten hours. The
    /// land has grown (four new cells) and set the stations' ridership; the
    /// save keeps it byte for byte, and the land goes on growing.
    func testVersionTwelveKeepsDemandFromLand() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v12-land-demand.json"))
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertTrue(world.landDemand)
        XCTAssertEqual(world.land.cells.count, 441)
        XCTAssertEqual(world.land.totals, LandTotals(residents: 51_256, jobs: 33_979))
        for station in world.stations {
            XCTAssertEqual(world.stationDemand(of: station.id), LandDemand.shares(of: world.land, among: world.stations)[station.id]?.demand)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        XCTAssertFalse(world.cityBuildings, "a version 12 save has no buildings")
        try world.advance(ticks: 1_440)
        XCTAssertGreaterThan(world.land.totals.residents, 51_256)
    }

    /// Version 13 (Phase 6c-1, ARCHITECTURE decision 74): the city's
    /// buildings. The version 12 save with demand from land, with an office
    /// cell of 5,000 jobs added at row 0, column 0 (existing stock), the
    /// city's buildings turned on and a day more: the two cells the land
    /// grew that day have their D1 homes, numbered after the rest. The save
    /// keeps them byte for byte, and they keep growing with the land.
    func testVersionThirteenKeepsItsBuildings() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v13-city-buildings.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 13)
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertTrue(world.cityBuildings)
        XCTAssertEqual(world.land.cells.count, 444)
        XCTAssertEqual(world.buildings.all.count, 444)
        XCTAssertEqual(world.buildings.all.map(\.id.rawValue), Array(1...444))
        XCTAssertEqual(world.buildings.building(row: 0, column: 0)?.kind, .existingStock)
        XCTAssertEqual(world.buildingCapacity(row: 0, column: 0), BuildingCapacity(residents: 160, jobs: 5_000))
        var densities = [0, 0, 0, 0]
        for building in world.buildings.all where building.kind == .city {
            densities[building.density.rawValue - 1] += 1
        }
        XCTAssertEqual(densities, [94, 187, 129, 33])
        for id in [443, 444] {
            let building = try XCTUnwrap(world.buildings.all.first { $0.id.rawValue == id })
            XCTAssertEqual(building.density, .d1, "the day's new homes")
            XCTAssertEqual(world.land.cell(row: building.cells[0].row, column: building.cells[0].column)?.residents, LandDemand.newCellResidents)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        try world.advance(ticks: 1_440)
        XCTAssertGreaterThan(world.land.cells.count, 444)
        XCTAssertTrue(Self.everyCellHasItsBuilding(world), "every new cell has its building")

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v12-land-demand.json"))
        var old = try JSONDecoder().decode(SavedGame.self, from: older).world
        XCTAssertFalse(old.cityBuildings)
        XCTAssertTrue(old.buildings.isEmpty)
        // Turning them on puts them up from the land the save holds.
        old.setCityBuildings(true)
        XCTAssertEqual(old.buildings.all.count, old.land.cells.count)
        XCTAssertTrue(Self.everyCellHasItsBuilding(old))
    }

    /// Version 14 (Phase 6c-2, ARCHITECTURE decision 75): town growth's
    /// last service and stations reached. The version 13 save a day later:
    /// both stations served all their trips and reached one station, so
    /// each raised two full buildings (63, 67, 89 and 134, D2 to D3) and the
    /// land grew into their capacity. The save keeps the measures byte for
    /// byte, and a version 13 save reads them as 0.
    func testVersionFourteenKeepsTheMeasures() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v14-city-growth.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 14)
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let places = try XCTUnwrap(world.townGrowth?.places)
        XCTAssertEqual(places.map(\.lastService), [1_000, 1_000])
        XCTAssertEqual(places.map(\.lastReached), [1, 1])
        XCTAssertEqual(world.land.cells.count, 446)
        for id in [63, 67, 89, 134] {
            XCTAssertEqual(world.buildings.all.first { $0.id.rawValue == id }?.density, .d3)
        }
        var densities = [0, 0, 0, 0]
        for building in world.buildings.all where building.kind == .city {
            densities[building.density.rawValue - 1] += 1
        }
        XCTAssertEqual(densities, [96, 183, 133, 33])
        XCTAssertTrue(Self.everyCellHasItsBuilding(world))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        try world.advance(ticks: 1_440)
        XCTAssertTrue(Self.everyCellHasItsBuilding(world))

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v13-city-buildings.json"))
        let old = try JSONDecoder().decode(SavedGame.self, from: older).world
        XCTAssertEqual(old.townGrowth?.places.map(\.lastService), [0, 0])
        XCTAssertEqual(old.townGrowth?.places.map(\.lastReached), [0, 0])
    }

    /// Version 15 (decision 81): two stations 600 m apart in a transfer
    /// group, and five passengers who walked between them waiting for
    /// their second leg, ready when the 432 s walk is over. It saves byte
    /// for byte, keeps the group and the next ID, and the walk goes on to
    /// their arrival. A version 14 save has no groups.
    func testVersionFifteenKeepsItsTransferGroup() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v15-transfer-group.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 15)
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let b = StationID(rawValue: 2), nearB = StationID(rawValue: 3)
        XCTAssertEqual(world.transferGroups.map(\.id), [TransferGroupID(rawValue: 1)])
        XCTAssertEqual(world.transferGroups.map(\.stations), [[b, nearB]])
        XCTAssertEqual(world.walkingTransfer(from: b, to: nearB)?.seconds, 432)
        let waiting = try XCTUnwrap(world.waitingPassengers(at: nearB).first)
        XCTAssertEqual(waiting.count, 5)
        XCTAssertEqual(waiting.readyAt.map { $0.seconds - waiting.since.seconds }, 432)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        try world.advance(ticks: 40)
        XCTAssertEqual(world.passengerLedger(of: StationID(rawValue: 1)).arrived, 5)

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v14-city-growth.json"))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: older).world.transferGroups, [])
    }

    /// The world of `v16-assets-closed-year.json`: a managed company with
    /// a 128 m edge split in two, a station and a train of three cars, a
    /// $100,000 loan, run through the end of its first year, then a car
    /// taken off.
    private static func assetWorld() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 16_384, height: 8_192),
            // The save's amounts times 3: what it reads as (decision 499).
            economy: GameEconomy(balance: 30_000_000, costs: ConstructionCosts(track: 27_000, station: 2_160_000, train: 1_080_000, car: 108_000)),
            clock: GameClock(speed: .normal)
        )
        world.setEconomyMode(.management)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 9_216, y: 4_096))
        let edge = try world.buildTrackEdge(from: a, to: b)
        _ = try world.buildStation(named: "West", at: PlanPoint(x: 2_048, y: 2_048))
        let train = try world.purchaseTrain(named: "T1").id
        try world.setTrainCars(train, to: 3)
        try world.borrow(CompanyAccounts.loanStep)
        try world.advance(ticks: 1_441)
        try world.splitTrackEdge(edge, at: 2_048)
        try world.advance(ticks: 359 * 1_440 + 30)
        try world.setTrainCars(train, to: 2)
        return world
    }

    /// Version 16 (Phase 7a, decision 85): a managed company's asset
    /// records, written down for 360 days (the split edge's parts sharing
    /// its cost and depreciation), its capital days, and its first year
    /// closed with the balance sheet at its end. It saves byte for byte and
    /// is the world the build that wrote it makes. A version 15 save has no
    /// records: what it built is on the books at nothing.
    func testVersionSixteenKeepsItsAssetsAndClosedYear() throws {
        let url = Self.fixtures.appendingPathComponent("v16-assets-closed-year.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["ASSET_SAVE_NEW"] != nil {
            try encoder.encode(SavedGame(world: try Self.assetWorld())).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 16)
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        // Decision 499: the same world in New Taiwan dollars, but for how
        // the split edge's parts round their days' depreciation (each
        // rounded down on its own: 687 and 693 cents a day read times 3,
        // 689 and 691 written down at 3 times the cost), which add up the
        // same.
        var made = try Self.assetWorld()
        XCTAssertEqual(world.accounts.capitalDays.map(\.depreciation).reduce(.zero, +), made.accounts.capitalDays.map(\.depreciation).reduce(.zero, +))
        XCTAssertEqual(world.accounts.capitalDays.map(\.day), made.accounts.capitalDays.map(\.day))
        made.accounts.capitalDays = world.accounts.capitalDays
        // Decision 1107: the build that wrote it closed its first year at
        // day 360, of the 360-day years; today's closes it on 31 December,
        // day 364, after this world's day, so it has not closed one yet.
        XCTAssertTrue(made.accounts.years.isEmpty)
        made.accounts.years = world.accounts.years
        XCTAssertEqual(world, made)
        XCTAssertEqual(world.accounts.assets.map(\.kind), [.track, .track, .station, .train, .cars])
        XCTAssertEqual(world.accounts.assets.map(\.cost), [54_000, 162_000, 2_160_000, 1_080_000, 108_000])
        XCTAssertEqual(world.accounts.assets.map(\.days), [360, 360, 360, 360, 360])
        let year = try XCTUnwrap(world.accounts.years.first)
        XCTAssertEqual(world.accounts.years.count, 1)
        XCTAssertEqual(year.closing.totalAssets, year.closing.loan + year.closing.equity)
        XCTAssertEqual(year.income.depreciationCost, 248_400)
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        try world.advance(ticks: 1_440)
        XCTAssertEqual(world.accounts.assets.map(\.days), [361, 361, 361, 361, 361])

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v1-demo-90-minutes.json"))
        let old = try JSONDecoder().decode(SavedGame.self, from: older).world
        XCTAssertEqual(old.accounts.assets, [])
        XCTAssertGreaterThan(old.unrecordedAssetCount(), 0)
        XCTAssertEqual(old.balanceSheet().fixedAssets, .zero)
    }

    /// The world of `v17-scenario-fast.json`: five stations 1 km apart, a
    /// managed company, a line from the first to the second, and a
    /// scenario to connect the first and the last and to reach a
    /// population, played a day and a minute at fast forward.
    private static func scenarioWorld() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 400_000, height: 8_192), economy: GameEconomy(balance: 3_000_000, costs: testCosts.times(3)),
            clock: GameClock(speed: .fast)
        )
        world.setEconomyMode(.management)
        let ids = try (0..<5).map { index in
            try world.buildStation(named: "S\(index + 1)", at: PlanPoint(x: 1_024 + Int64(index) * 64_000, y: 4_096)).id
        }
        try world.createLine(named: "Main", stops: [ids[0], ids[1]])
        try world.startScenario(Scenario(
            id: "test.fixture",
            goals: [.connect(points: [PlanPoint(x: 1_024, y: 4_096), PlanPoint(x: 65_024, y: 4_096)], radius: 2_048), .population(1_000)],
            goldDays: 30, silverDays: 60, deadlineDays: 120, insolvencyDays: 30, trainTypes: [.c, .d]
        ))
        try world.advance(ticks: 145)
        return world
    }

    /// Version 17 (decision 86): a scenario with a goal met on day 0 and
    /// one not yet, at fast forward. It saves byte for byte and is the
    /// world the build that wrote it makes. A version 16 save has none.
    func testVersionSeventeenKeepsItsScenarioAndFastForward() throws {
        let url = Self.fixtures.appendingPathComponent("v17-scenario-fast.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["SCENARIO_SAVE_NEW"] != nil {
            try encoder.encode(SavedGame(world: try Self.scenarioWorld())).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 17)
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world, try Self.scenarioWorld())
        XCTAssertEqual(world.clock.speed, .fast)
        XCTAssertEqual(world.scenario?.achieved, [0, nil])
        XCTAssertNil(world.scenario?.outcome)
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        try world.advance(ticks: 144)
        XCTAssertEqual(world.scenario?.achieved, [0, nil])

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v16-assets-closed-year.json"))
        XCTAssertNil(try JSONDecoder().decode(SavedGame.self, from: older).world.scenario)
    }

    /// The world of `v18-whole-island-land.json`: a world 2^25 by 3 × 2^23
    /// units (524 by 393 km, wider and taller than any before version 18),
    /// a managed company with demand from land and the city's buildings,
    /// its land read in as it is needed: a station far out in it, the
    /// blocks within 2 km of it read with five cells of people round it,
    /// run ten minutes.
    private static func wholeIslandWorld() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 1 << 25, height: 3 << 23), economy: GameEconomy(balance: 3_000_000, costs: testCosts.times(3)),
            clock: GameClock(speed: .normal)
        )
        world.setEconomyMode(.management)
        world.setLandDemand(true)
        world.setCityBuildings(true)
        world.setLandOnDemand()
        let point = PlanPoint(x: 20_000_000, y: 18_000_000)
        let station = try world.buildStation(named: "Far", at: point).id
        let row = Int(point.y / Land.cellLength), column = Int(point.x / Land.cellLength)
        let cells = [(0, 0, LandUse.office), (0, 1, .commercial), (-1, 0, .residential), (1, 0, .residential), (0, -1, .residential)].map {
            LandCell(row: row + $0.0, column: column + $0.1, use: $0.2, residents: $0.2 == .residential ? 300 : 50, jobs: $0.2 == .residential ? 0 : 900)
        }
        try world.expandLand(Land.blocks(within: 128_000, of: point, in: world.bounds), cells: cells)
        precondition(world.landCatchment(of: station)?.residents == 1_000)
        try world.advance(ticks: 10)
        return world
    }

    /// Version 18 (decision 88): a world larger than 2^20 units a side
    /// with its land read in as it is needed. It saves byte for byte, is
    /// the world the build that wrote it makes, and its blocks stay read.
    /// A version 17 save's land is whole.
    func testVersionEighteenKeepsAWholeIslandWorldAndTheBlocksItRead() throws {
        let url = Self.fixtures.appendingPathComponent("v18-whole-island-land.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["WHOLE_ISLAND_SAVE_NEW"] != nil {
            try encoder.encode(SavedGame(world: try Self.wholeIslandWorld())).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 18)
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world, try Self.wholeIslandWorld())
        XCTAssertEqual(world.bounds, try WorldBounds(width: 33_554_432, height: 25_165_824))
        XCTAssertEqual(world.landBlocks?.count, 22, "the blocks of 1,024 m some part of which is within 2 km of the station")
        XCTAssertEqual(world.land.cells.count, 5)
        XCTAssertEqual(world.buildings.all.count, 5)
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        let blocks = world.landBlocks
        try world.advance(ticks: 1_440)
        XCTAssertEqual(world.landBlocks, blocks)

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v17-scenario-fast.json"))
        XCTAssertNil(try JSONDecoder().decode(SavedGame.self, from: older).world.landBlocks)
    }

    /// The world of `v19-scenario-festival.json`: the version 17 world's
    /// five stations and line, demand events from seed 1, and a scenario
    /// whose festival at the second station runs 3 days from day 3 of each
    /// year at two and a half times its demand, announced 2 days ahead;
    /// played to the start of day 1 and a minute, when it was announced.
    private static func festivalWorld() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 400_000, height: 8_192), economy: GameEconomy(balance: 3_000_000, costs: testCosts.times(3)),
            clock: GameClock(speed: .fast)
        )
        world.setEconomyMode(.management)
        world.setDemandEvents(seed: 1)
        let ids = try (0..<5).map { index in
            try world.buildStation(named: "S\(index + 1)", at: PlanPoint(x: 1_024 + Int64(index) * 64_000, y: 4_096)).id
        }
        try world.createLine(named: "Main", stops: [ids[0], ids[1]])
        try world.startScenario(Scenario(
            id: "test.festival", goals: [.population(1_000)], goldDays: 30, silverDays: 60, deadlineDays: 120,
            events: [ScenarioEvent(station: ids[1], dayOfYear: 3, days: 3, boost: 1_500, notice: 2)]
        ))
        try world.advance(ticks: 145)
        return world
    }

    /// Version 19 (decision 90): a scenario's festival, announced as a
    /// demand event of kind festival. It saves byte for byte and is the
    /// world the build that wrote it makes; the festival runs on its days.
    /// A version 18 save has no festivals.
    func testVersionNineteenKeepsItsFestival() throws {
        let url = Self.fixtures.appendingPathComponent("v19-scenario-festival.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["FESTIVAL_SAVE_NEW"] != nil {
            try encoder.encode(SavedGame(world: try Self.festivalWorld())).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 19)
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world, try Self.festivalWorld())
        XCTAssertEqual(world.scenario?.scenario.events.count, 1)
        XCTAssertEqual(world.demandEvents?.events.map(\.kind), [.festival])
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        try world.advance(ticks: 2 * 144)
        XCTAssertEqual(world.demandMultiplier(at: StationID(rawValue: 2)), 2_500)

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v17-scenario-fast.json"))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: older).world.scenario?.scenario.events, [])
    }

    /// The world of `v20-land-uses.json`: a managed company with demand
    /// from land, the city's buildings and town growth on a world 32 × 24
    /// cells, with a cell of each of decision 91's uses (a factory, a
    /// school, a sight, a farm and a park) and homes; School reaches the
    /// school alone and serves it, Works the rest; run ten minutes.
    private static func landUsesWorld() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 131_072, height: 98_304), economy: GameEconomy(balance: 3_000_000, costs: testCosts.times(3)),
            clock: GameClock(speed: .normal)
        )
        world.setEconomyMode(.management)
        world.setLandDemand(true)
        world.setCityBuildings(true)
        world.setTownGrowth(true)
        try world.setLand([
            LandCell(row: 5, column: 4, use: .residential, residents: 300, jobs: 0),
            LandCell(row: 5, column: 5, use: .industrial, residents: 0, jobs: 97),
            LandCell(row: 5, column: 6, use: .civic, residents: 50, jobs: 200),
            LandCell(row: 5, column: 7, use: .leisure, residents: 0, jobs: 900),
            LandCell(row: 5, column: 8, use: .agricultural, residents: 3, jobs: 8),
            LandCell(row: 5, column: 9, use: .park, residents: 0, jobs: 0),
            LandCell(row: 15, column: 20, use: .civic, residents: 0, jobs: 1_000),
        ])
        let school = try world.buildStation(named: "School", at: PlanPoint(x: 83_968, y: 63_488)).id
        try world.buildStation(named: "Works", at: PlanPoint(x: 30_720, y: 22_528))
        precondition(world.stationDemand(of: school)?.kind == .civic)
        try world.advance(ticks: 10)
        return world
    }

    /// Version 20 (decision 91): land and buildings of the five more uses,
    /// a park with no one in it, and a school's demand. It saves byte for
    /// byte and is the world the build that wrote it makes. An earlier
    /// save holds only homes, shops and offices.
    func testVersionTwentyKeepsTheEightLandUses() throws {
        let url = Self.fixtures.appendingPathComponent("v20-land-uses.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["LAND_USES_SAVE_NEW"] != nil {
            try encoder.encode(SavedGame(world: try Self.landUsesWorld())).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 20)
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world, try Self.landUsesWorld())
        XCTAssertEqual(Set(world.land.cells.map(\.use)), [.residential, .industrial, .civic, .leisure, .agricultural, .park])
        XCTAssertEqual(world.land.cell(row: 5, column: 9), LandCell(row: 5, column: 9, use: .park, residents: 0, jobs: 0))
        XCTAssertEqual(world.buildings.all.map(\.use), [.residential, .industrial, .civic, .leisure, .agricultural, .park, .civic])
        XCTAssertEqual(world.stations.map { world.stationDemand(of: $0.id)?.kind }, [.civic, .scenic])
        XCTAssertEqual(world.landValue(row: 5, column: 9)?.parkPremium, 1_800)
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v18-whole-island-land.json"))
        let uses = try JSONDecoder().decode(SavedGame.self, from: older).world.land.cells.map(\.use)
        XCTAssertTrue(Set(uses).isSubset(of: [.residential, .commercial, .office]))
    }

    /// Version 21 (decision 92): the buildings the player placed and the
    /// next ID. The save (a blank world 320 m a side, managed, with a
    /// 250 m edge, the station Market, and a house, a shop and an office
    /// block placed beside them free of charge, run ten minutes) was
    /// written by the version 21 build, whose `placedBuildingsWorld()`
    /// placed them free. Since decision 94 a managed company pays for its
    /// buildings, so that world can no longer be made again: the save is
    /// checked as it reads. Its buildings are empty and cost nothing (on
    /// the books at nothing), and it saves byte for byte. An earlier save
    /// has none.
    func testVersionTwentyOneKeepsThePlayersBuildings() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("v21-placed-buildings.json"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 21)
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world.placedBuildings.map(\.kind), [.house, .shop, .office])
        XCTAssertEqual(world.placedBuildings.map(\.id.rawValue), [1, 2, 3])
        XCTAssertEqual(world.placedBuildings.map(\.centre), [
            PlanPoint(x: 8_000, y: 8_000), PlanPoint(x: 10_000, y: 8_500), PlanPoint(x: 12_500, y: 12_000),
        ])
        XCTAssertTrue(world.placedBuildings.allSatisfy { $0.residents == 0 && $0.jobs == 0 && $0.cost == .zero })
        XCTAssertFalse(world.accounts.assets.contains { $0.kind == .building }, "on the books at nothing")
        XCTAssertEqual(world.stations.map(\.name), ["Market"])
        XCTAssertEqual(world.clock.now, GameTime(minutes: 10))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
        let saved = try XCTUnwrap(object["world"] as? [String: Any])
        XCTAssertEqual(saved["nextPlacedBuildingID"] as? Int, 4, "numbered on from 4")

        let older = try Data(contentsOf: Self.fixtures.appendingPathComponent("v18-whole-island-land.json"))
        XCTAssertTrue(try JSONDecoder().decode(SavedGame.self, from: older).world.placedBuildings.isEmpty)
    }

    /// Decision 499: the version 75 city-bus save, read in New Taiwan
    /// dollars (every amount times 3) and written as version 76. The
    /// version 76 save reads as written, every amount once, and is the
    /// version 75 world in all but its amounts. Written with
    /// `NT_DOLLAR_SAVE_NEW=1`.
    func testVersionSeventySixCountsNewTaiwanDollars() throws {
        let dollars = try Data(contentsOf: Self.fixtures.appendingPathComponent("v75-city-bus-roads.json"))
        let migrated = try JSONDecoder().decode(SavedGame.self, from: dollars).world

        let url = Self.fixtures.appendingPathComponent("v76-nt-dollar.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["NT_DOLLAR_SAVE_NEW"] != nil {
            try encoder.encode(SavedGame(world: migrated)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 76)
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world, migrated, "read once, not times 3 again")
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))

        let old = try XCTUnwrap(try JSONSerialization.jsonObject(with: dollars) as? [String: Any])
        let oldEconomy = try XCTUnwrap((old["world"] as? [String: Any])?["economy"] as? [String: Any])
        let newEconomy = try XCTUnwrap((object["world"] as? [String: Any])?["economy"] as? [String: Any])
        let oldBalance = try XCTUnwrap(oldEconomy["balance"] as? Int64)
        XCTAssertNotEqual(oldBalance, 0)
        XCTAssertEqual(newEconomy["balance"] as? Int64, oldBalance * 3)
        XCTAssertEqual(world.economy.balance, Money(oldBalance * 3))
        let oldCosts = try XCTUnwrap(oldEconomy["costs"] as? [String: Int64])
        XCTAssertEqual(newEconomy["costs"] as? [String: Int64], oldCosts.mapValues { $0 * 3 })
        XCTAssertEqual(world.stations, migrated.stations)
        XCTAssertEqual(world.busRoutes.map(\.stops), migrated.busRoutes.map(\.stops))
    }

    /// An amount a save before version 76 holds that would pass `Int64`
    /// times 3 is refused, not wrapped round; one that fits is read times 3.
    func testAnAmountTooLargeToConvertIsRefused() throws {
        func read(_ amount: Int64) throws -> Money {
            try Money.$decodingScale.withValue(3) { try JSONDecoder().decode(Money.self, from: Data("\(amount)".utf8)) }
        }
        XCTAssertEqual(try read(-20_200), Money(-60_600))
        XCTAssertEqual(try read(Int64.max / 3), Money(Int64.max / 3 * 3))
        XCTAssertThrowsError(try read(Int64.max / 3 + 1))
        XCTAssertThrowsError(try read(Int64.min / 3 - 1))
        XCTAssertEqual(try JSONDecoder().decode(Money.self, from: Data("\(Int64.max)".utf8)), Money(Int64.max), "read once outside an old save")
    }

    private static func everyCellHasItsBuilding(_ world: GameWorld) -> Bool {
        world.buildings.all.count == world.land.cells.count
            && world.land.cells.allSatisfy { world.buildings.building(row: $0.row, column: $0.column)?.use == $0.use }
    }
}
