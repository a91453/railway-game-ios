import Foundation
@testable import GameCore
import XCTest

/// Decision 883: the melodies the player writes, kept in the world,
/// checked whole, played by the stations set to them; free, saved only
/// when there are any, read by no rule.
final class PlayerMelodyTests: XCTestCase {
    private let track = TestLine(tiles: 7)

    /// `StationSoundsTests`' two stations and line, its train running all
    /// day, at the normal speed.
    private func world() throws -> (GameWorld, StationID, StationID) {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000)
        try track.build(in: &world)
        let a = try track.buildStation(named: "A", beside: 1, at: 1, in: &world)
        let b = try track.buildStation(named: "B", beside: 5, at: 1, in: &world)
        let line = try world.createLine(named: "L", stops: [a, b]).id
        try world.setLineServiceWindow(line, to: .allDay)
        let train = try world.purchaseTrain(named: "T").id
        try world.placeTrain(train, at: track.at(1, facingEast: true))
        try world.setTrainMovementRate(train, to: 1_024)
        try world.assignTrain(train, to: line)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        world.setSpeed(.normal)
        return (world, a, b)
    }

    /// Official melody 1's tune with two more notes, a chord at the end.
    private let tune: [MelodyNote] = [(79, 0, 2), (84, 2, 2), (88, 4, 2), (93, 6, 3), (91, 9, 1), (89, 10, 2), (88, 12, 2), (86, 14, 2), (89, 16, 2), (84, 18, 6), (88, 18, 6)]
        .map { MelodyNote(pitch: $0.0, start: $0.1 * 480, length: $0.2 * 480) }

    func testAMelodyIsCheckedWhole() {
        XCTAssertTrue(PlayerMelody.isValid(tune))
        XCTAssertFalse(PlayerMelody.isValid([]), "a note at least")
        let full = (0..<128).map { MelodyNote(pitch: 72 + $0 % 25, start: ($0 / 25) * 240, length: 240) }
        XCTAssertTrue(PlayerMelody.isValid(full))
        let over = full + [MelodyNote(pitch: 72, start: 11_280, length: 240)]
        XCTAssertFalse(PlayerMelody.isValid(over), "128 notes at most")
        func one(_ pitch: Int, _ start: Int, _ length: Int) -> Bool {
            PlayerMelody.isValid([MelodyNote(pitch: pitch, start: start, length: length)])
        }
        XCTAssertTrue(one(72, 0, 240))
        XCTAssertTrue(one(96, 11_280, 240))
        XCTAssertFalse(one(71, 0, 240), "below C5")
        XCTAssertFalse(one(97, 0, 240), "above C7")
        XCTAssertFalse(one(84, -240, 480))
        XCTAssertFalse(one(84, 120, 240), "on a sixteenth")
        XCTAssertFalse(one(84, 0, 120), "a sixteenth at least")
        XCTAssertFalse(one(84, 0, 0))
        XCTAssertFalse(one(84, 11_280, 480), "ends by the fourth bar's end")
        let twice = [MelodyNote(pitch: 84, start: 0, length: 480), MelodyNote(pitch: 84, start: 0, length: 960)]
        XCTAssertFalse(PlayerMelody.isValid(twice), "no two alike in start and pitch")
        XCTAssertFalse(PlayerMelody.isValid(Array(tune.reversed())), "in order")
    }

    func testMelodiesAreAddedEditedPlayedAndRemoved() throws {
        var (world, a, b) = try world()
        let balance = world.economy.balance
        let first = try world.addPlayerMelody(named: "Mine", notes: tune)
        XCTAssertEqual(first.id, PlayerMelodyID(rawValue: 1))
        XCTAssertEqual(world.playerMelodies, [first])
        try world.setStationDepartureMelody(a, to: .c)
        try world.setStationPlayerMelody(a, to: first.id)
        XCTAssertEqual(world.station(id: a)?.playerMelody, first.id)
        XCTAssertNil(world.station(id: a)?.departureMelody, "in place of the official one")
        try world.setStationPlayerMelody(b, to: first.id)
        try world.setStationDepartureMelody(b, to: .d)
        XCTAssertNil(world.station(id: b)?.playerMelody, "the official one in its place")
        XCTAssertEqual(world.station(id: b)?.departureMelody, .d)
        try world.setStationDepartureMelody(b, to: nil)
        XCTAssertNil(world.station(id: b)?.departureMelody)

        let short = Array(tune.prefix(3))
        try world.editPlayerMelody(first.id, name: "Mine too", notes: short)
        XCTAssertEqual(world.playerMelody(id: first.id)?.notes, short)
        XCTAssertEqual(world.playerMelody(id: first.id)?.name, "Mine too")
        XCTAssertEqual(world.economy.balance, balance, "free")

        let second = try world.addPlayerMelody(named: "Other", notes: short)
        try world.removePlayerMelody(first.id)
        XCTAssertNil(world.station(id: a)?.playerMelody, "a station set to it plays each line's own again")
        XCTAssertEqual(world.playerMelodies.map(\.id), [second.id])
        let third = try world.addPlayerMelody(named: "Third", notes: short)
        XCTAssertEqual(third.id, PlayerMelodyID(rawValue: 3), "a number is never handed out twice")
    }

    func testRefusalsChangeNothing() throws {
        var (world, a, _) = try world()
        let before = world
        XCTAssertThrowsError(try world.addPlayerMelody(named: " ", notes: tune)) { XCTAssertEqual($0 as? GameError, .invalidName) }
        XCTAssertThrowsError(try world.addPlayerMelody(named: "X", notes: [])) { XCTAssertEqual($0 as? GameError, .invalidMelody) }
        let nowhere = PlayerMelodyID(rawValue: 4)
        XCTAssertThrowsError(try world.editPlayerMelody(nowhere, name: "X", notes: tune)) { XCTAssertEqual($0 as? GameError, .unknownPlayerMelody(nowhere)) }
        XCTAssertThrowsError(try world.removePlayerMelody(nowhere)) { XCTAssertEqual($0 as? GameError, .unknownPlayerMelody(nowhere)) }
        XCTAssertThrowsError(try world.setStationPlayerMelody(a, to: nowhere)) { XCTAssertEqual($0 as? GameError, .unknownPlayerMelody(nowhere)) }
        XCTAssertThrowsError(try world.setStationPlayerMelody(StationID(rawValue: 99), to: nil)) { XCTAssertEqual($0 as? GameError, .unknownStation(StationID(rawValue: 99))) }
        XCTAssertEqual(world, before)
        for index in 0..<PlayerMelody.maximumMelodies {
            try world.addPlayerMelody(named: "M\(index)", notes: tune)
        }
        let full = world
        XCTAssertThrowsError(try world.addPlayerMelody(named: "One more", notes: tune)) { XCTAssertEqual($0 as? GameError, .tooManyMelodies) }
        XCTAssertEqual(world, full)
        let melody = try XCTUnwrap(world.playerMelodies.first)
        XCTAssertThrowsError(try world.editPlayerMelody(melody.id, name: "M", notes: [])) { XCTAssertEqual($0 as? GameError, .invalidMelody) }
        XCTAssertEqual(world, full)
    }

    func testMelodiesAreSavedOnlyWhenThereAreAnyAndCheckedOnLoading() throws {
        var (world, a, _) = try world()
        let plain = String(decoding: try JSONEncoder().encode(world), as: UTF8.self)
        XCTAssertFalse(plain.contains("playerMelod"))
        XCTAssertFalse(plain.contains("nextPlayerMelodyID"))
        let melody = try world.addPlayerMelody(named: "Mine", notes: tune)
        try world.setStationPlayerMelody(a, to: melody.id)
        let sorted = JSONEncoder()
        sorted.outputFormatting = .sortedKeys
        let text = String(decoding: try sorted.encode(world), as: UTF8.self)
        XCTAssertTrue(text.contains(#""playerMelody":1"#))
        XCTAssertTrue(text.contains(#""nextPlayerMelodyID":2"#))
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: Data(text.utf8)), world)

        func refused(_ from: String, _ to: String, _ why: String) {
            let bad = text.replacingOccurrences(of: from, with: to)
            XCTAssertNotEqual(bad, text, why)
            XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: Data(bad.utf8)), why)
        }
        refused(#""playerMelody":1"#, #""playerMelody":2"#, "a station set to a melody that does not exist")
        refused(#""playerMelody":1"#, #""departureMelody":"a","playerMelody":1"#, "set to both")
        refused(#""nextPlayerMelodyID":2"#, #""nextPlayerMelodyID":1"#, "a number not handed out")
        refused(#""name":"Mine""#, #""name":" ""#, "a melody with no name")
        refused(#"{"length":2880,"pitch":84,"start":8640}"#, #"{"length":2880,"pitch":100,"start":8640}"#, "a note out of range")
    }

    /// The version 111 save (decision 883): a player melody, Station A set
    /// to it and Station B to official melody 3, run 30 minutes; it loads
    /// as the same world and runs on the same. Written with
    /// `PLAYER_MELODY_SAVE_NEW=1` by the build that first made it.
    func testTheVersion111SaveKeepsAPlayerMelody() throws {
        var (world, a, b) = try world()
        let melody = try world.addPlayerMelody(named: "My melody 1", notes: tune)
        try world.setStationPlayerMelody(a, to: melody.id)
        try world.setStationDepartureMelody(b, to: .c)
        try world.advance(ticks: 1_800)
        let url = SavedGameTests.fixtures.appendingPathComponent("v111-player-melody.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["PLAYER_MELODY_SAVE_NEW"] != nil, SavedGame.currentVersion == 111 {
            try encoder.encode(SavedGame(world: world)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 111)
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded.station(id: a)?.playerMelody, melody.id)
        XCTAssertEqual(loaded.playerMelody(id: melody.id)?.notes, tune)
        XCTAssertEqual(loaded.station(id: b)?.departureMelody, .c)
        XCTAssertEqual(loaded, world, "the save is the world this build makes the same way")
        var running = world
        try loaded.advance(ticks: 600)
        try running.advance(ticks: 600)
        XCTAssertEqual(loaded, running)
    }

    func testLineDualMelodiesAndDirectionResolution() throws {
        var (world, a, b) = try world()
        let lineID = try XCTUnwrap(world.lines.first?.id)
        let mine = try world.addPlayerMelody(named: "Taipei Line", notes: tune)

        try world.setLineDepartureMelody(lineID, direction: .outbound, to: .player(mine.id))
        try world.setLineDepartureMelody(lineID, direction: .inbound, to: .official(.e))
        XCTAssertEqual(world.line(id: lineID)?.outboundMelody, .player(mine.id))
        XCTAssertEqual(world.line(id: lineID)?.inboundMelody, .official(.e))
        XCTAssertEqual(world.line(id: lineID)?.departureMelody(for: .outbound), .player(mine.id))
        XCTAssertEqual(world.line(id: lineID)?.departureMelody(for: .inbound), .official(.e))

        // Reversing swaps outbound/inbound (on a line with no active trains) so each direction keeps its melody.
        let trainID = try XCTUnwrap(world.trains.first?.id)
        try world.unassignTrain(trainID)
        try world.reverseLineStops(lineID)
        XCTAssertEqual(world.line(id: lineID)?.outboundMelody, .official(.e))
        XCTAssertEqual(world.line(id: lineID)?.inboundMelody, .player(mine.id))

        // Duplicating preserves both directions.
        let copy = try world.duplicateLine(lineID, named: "L2")
        XCTAssertEqual(copy.outboundMelody, .official(.e))
        XCTAssertEqual(copy.inboundMelody, .player(mine.id))

        // Deleting a player melody clears only references to that melody.
        try world.removePlayerMelody(mine.id)
        XCTAssertEqual(world.line(id: lineID)?.outboundMelody, .official(.e))
        XCTAssertNil(world.line(id: lineID)?.inboundMelody)

        // Dangling player ID in a line's directional melody fails validation.
        let data = try JSONEncoder().encode(world)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        let corrupted = text.replacingOccurrences(of: #""outboundMelody":{"official":"e"}"#, with: #""outboundMelody":{"player":99}"#)
        XCTAssertNotEqual(corrupted, text)
        XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: Data(corrupted.utf8)))

        // Rejects empty/ambiguous AssignedDepartureMelody JSON.
        XCTAssertThrowsError(try JSONDecoder().decode(AssignedDepartureMelody.self, from: Data("{}".utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(AssignedDepartureMelody.self, from: Data(#"{"official":"a","player":1}"#.utf8)))

        // Direction resolution: non-ring round-trip (s1-s2-s3-s2) & ring inner/outer.
        let s1 = StationID(rawValue: 1)
        let s2 = StationID(rawValue: 2)
        let s3 = StationID(rawValue: 3)
        let linear = ServiceLine(id: LineID(rawValue: 10), name: "Linear", stops: [s1, s2, s3])
        XCTAssertEqual(linear.direction(at: s1), .outbound)
        XCTAssertEqual(linear.direction(at: s3), .inbound)
        XCTAssertEqual(linear.direction(from: s1, to: s2), .outbound)
        XCTAssertEqual(linear.direction(from: s3, to: s2), .inbound)

        var roundTripTrain = Train(id: TrainID(rawValue: 1), name: "T-Linear")
        roundTripTrain.timetable = [s1, s2, s3, s2].enumerated().map { idx, stop in
            let t = GameTime(seconds: Int64(idx * 120))
            return ScheduledStop(station: stop, arrival: t, departure: t)
        }
        roundTripTrain.timetablePeriod = 600
        XCTAssertEqual(linear.direction(of: roundTripTrain, leavingStopAt: 0), .outbound)
        XCTAssertEqual(linear.direction(of: roundTripTrain, leavingStopAt: 1), .outbound)
        XCTAssertEqual(linear.direction(of: roundTripTrain, leavingStopAt: 2), .inbound)
        XCTAssertEqual(linear.direction(of: roundTripTrain, leavingStopAt: 3), .inbound)

        var ring = ServiceLine(id: LineID(rawValue: 11), name: "Ring", stops: [s1, s2, s3])
        ring.isRing = true
        XCTAssertEqual(ring.direction(from: s1, to: s2), .outbound)
        XCTAssertEqual(ring.direction(from: s2, to: s1), .inbound)
        var innerTrain = Train(id: TrainID(rawValue: 2), name: "Inner")
        innerTrain.timetable = [s1, s2, s3].enumerated().map { idx, stop in
            let t = GameTime(seconds: Int64(idx * 120))
            return ScheduledStop(station: stop, arrival: t, departure: t)
        }
        innerTrain.timetablePeriod = 600
        XCTAssertEqual(ring.direction(of: innerTrain, leavingStopAt: 2), .outbound)
        var outerTrain = Train(id: TrainID(rawValue: 3), name: "Outer")
        outerTrain.timetable = [s1, s3, s2].enumerated().map { idx, stop in
            let t = GameTime(seconds: Int64(idx * 120))
            return ScheduledStop(station: stop, arrival: t, departure: t)
        }
        outerTrain.timetablePeriod = 600
        XCTAssertEqual(ring.direction(of: outerTrain, leavingStopAt: 0), .inbound)
        _ = (a, b)
    }

    func testMelodyShareCodeRoundTripsAndRejectsInvalidPayloads() throws {
        let code = try XCTUnwrap(MelodyShareCode.encode(name: "  板南發車  ", notes: tune))
        XCTAssertTrue(code.hasPrefix("ATL1:"))

        // Tolerates leading/trailing whitespace & line breaks inside email/chat pastes.
        let wrapped = "\n  \(code.prefix(12))\n\(code.dropFirst(12))  \n"
        let decoded = try MelodyShareCode.decode(wrapped).get()
        XCTAssertEqual(decoded.name, "板南發車")
        XCTAssertEqual(decoded.notes, tune)

        // Checksum tamper detection (flip a character in payload or tag).
        var chars = Array(code)
        chars[8] = chars[8] == "A" ? "B" : "A"
        XCTAssertEqual(MelodyShareCode.decode(String(chars)), .failure(.checksumMismatch))

        // Format / version / domain errors.
        XCTAssertEqual(MelodyShareCode.decode("hello world"), .failure(.invalidFormat))
        XCTAssertEqual(MelodyShareCode.decode("ATL2:abc-12345678"), .failure(.invalidFormat))
        let v2Payload: [UInt8] = [2, 0, 1, 65, 0]
        let v2Code = "ATL1:\(MelodyShareCode.base64URLEncode(v2Payload))-\(MelodyShareCode.crc32Hex(MelodyShareCode.crc32(v2Payload)))"
        XCTAssertEqual(MelodyShareCode.decode(v2Code), .failure(.unsupportedVersion))
        XCTAssertNil(MelodyShareCode.encode(name: "   ", notes: tune))
        XCTAssertNil(MelodyShareCode.encode(name: "Bad", notes: [MelodyNote(pitch: 60, start: 0, length: 480)]))
    }

    /// Decision 1195 (save version 128): line outbound/inbound dual melodies
    /// survive save/load and deterministic simulation. Written with
    /// `LINE_MELODIES_SAVE_NEW=1` by the build that first made it.
    func testTheVersion128SaveKeepsLineDualMelodies() throws {
        var (world, _, _) = try world()
        let lineID = try XCTUnwrap(world.lines.first?.id)
        let melody = try world.addPlayerMelody(named: "Line Melody 1", notes: tune)
        try world.setLineDepartureMelody(lineID, direction: .outbound, to: .player(melody.id))
        try world.setLineDepartureMelody(lineID, direction: .inbound, to: .official(.e))
        try world.advance(ticks: 1_800)

        let url = SavedGameTests.fixtures.appendingPathComponent("v128-line-melodies.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["LINE_MELODIES_SAVE_NEW"] != nil, SavedGame.currentVersion == 128 {
            try encoder.encode(SavedGame(world: world)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 128)
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded.line(id: lineID)?.outboundMelody, .player(melody.id))
        XCTAssertEqual(loaded.line(id: lineID)?.inboundMelody, .official(.e))
        XCTAssertEqual(loaded, world, "the save is the world this build makes the same way")
        var running = world
        try loaded.advance(ticks: 600)
        try running.advance(ticks: 600)
        XCTAssertEqual(loaded, running)
    }
}
