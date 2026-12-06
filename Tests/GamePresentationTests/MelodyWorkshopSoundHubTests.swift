import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1195 (`MELODY-WORKSHOP-SOUND-HUB`): tests for 1-bar cab chimes,
/// true LRU synthesis cache, directional line melodies & priority resolution,
/// share-code import through `GameSession`, and Sound Hub pickers.
@MainActor
final class MelodyWorkshopSoundHubTests: XCTestCase {
    private static let sampleTune: [MelodyNote] = [
        (79, 0, 2), (84, 2, 2), (88, 4, 2), (93, 6, 3), (91, 9, 1),
        (89, 10, 2), (88, 12, 2), (86, 14, 2), (89, 16, 2), (84, 18, 6), (88, 18, 6),
    ].map { MelodyNote(pitch: $0.0, start: $0.1 * 480, length: $0.2 * 480) }

    func testLRUCachePromotesHitsAndEvictsOldestOnly() {
        var cache = LRUCache<String, Int>(capacity: 3)
        XCTAssertNil(cache.insert(1, for: "a"))
        XCTAssertNil(cache.insert(2, for: "b"))
        XCTAssertNil(cache.insert(3, for: "c"))
        // Access "a" so "b" becomes least-recently-used.
        XCTAssertEqual(cache.value(for: "a"), 1)
        let evicted = cache.insert(4, for: "d")
        XCTAssertEqual(evicted?.key, "b")
        XCTAssertEqual(evicted?.value, 2)
        XCTAssertNil(cache.value(for: "b"))
        XCTAssertEqual(cache.value(for: "a"), 1)
        XCTAssertEqual(cache.value(for: "c"), 3)
        XCTAssertEqual(cache.value(for: "d"), 4)
        XCTAssertEqual(cache.count, 3)

        // Updating existing key promotes it and returns nil (no eviction).
        XCTAssertNil(cache.insert(30, for: "c"))
        let evictedSecond = cache.insert(5, for: "e")
        XCTAssertEqual(evictedSecond?.key, "a", "a became oldest after c update and d/e activity")
        XCTAssertNil(cache.value(for: "a"))
        XCTAssertEqual(cache.value(for: "c"), 30)
    }

    func testPlayerMelodySynthChimeRenderDurationAndPeakNormalized() throws {
        let synth = makeSyntheticPianoSynth()
        let chimeSamples = synth.render(CabChimePreset.departure.notes, length: .chime)
        let expectedChimeFrames = Int(Double(PlayerMelodySynth.rate) * 1.8)
        XCTAssertEqual(chimeSamples.count, expectedChimeFrames)
        let peak = chimeSamples.map(abs).max() ?? 0
        XCTAssertGreaterThan(peak, 0.80)
        XCTAssertLessThanOrEqual(peak, 0.86)
        XCTAssertEqual(synth.render(CabChimePreset.departure.notes, length: .chime), chimeSamples)

        let departureSamples = synth.render(Self.sampleTune, length: .departure)
        XCTAssertEqual(departureSamples.count, Int(Double(PlayerMelodySynth.rate) * 7.8))
    }

    func testCabChimePresetsValidationFirstBarAndPersistence() {
        for preset in CabChimePreset.allCases {
            XCTAssertTrue(CabChime.isValid(preset.notes), "\(preset) passes 1-bar bounds and C5-C7 check")
        }

        // Clamps notes spanning across bar 1 boundary (`2_400 + 960` -> `2_400 + 480`).
        let spanning = [
            MelodyNote(pitch: 84, start: 0, length: 480),
            MelodyNote(pitch: 88, start: 2_400, length: 960),
            MelodyNote(pitch: 91, start: 2_880, length: 480),
        ]
        XCTAssertEqual(CabChime.firstBar(of: spanning), [
            MelodyNote(pitch: 84, start: 0, length: 480),
            MelodyNote(pitch: 88, start: 2_400, length: 480),
        ])
        XCTAssertNil(CabChime.firstBar(of: [MelodyNote(pitch: 84, start: 2_880, length: 480)]))

        let custom = CabChimeSelection.custom(CabChimePreset.terminus.notes, name: "HSR")
        let encoded = CabChime.encode(custom)
        XCTAssertEqual(CabChime.decode(from: encoded), custom)

        // Rejects corrupt custom payload into `.automatic`.
        let badCustom = CabChime.encode(.custom([MelodyNote(pitch: 60, start: 0, length: 480)], name: "Low"))
        XCTAssertEqual(CabChime.decode(from: badCustom), .automatic)
        XCTAssertEqual(CabChime.decode(from: Data("not json".utf8)), .automatic)

        // Cue routing category matches Sound Effects.
        let cue = SoundCue.cabChime(CabChimePreset.approaching.notes)
        XCTAssertEqual(cue.category, .effects)

        // Draft toggles within 6 columns.
        var draft = CabChimeDraft(from: .automatic, in: .english)
        XCTAssertTrue(draft.canSave)
        draft.clear()
        XCTAssertFalse(draft.canSave)
        draft.tap(row: 7, column: 0) // C6
        XCTAssertTrue(draft.canSave)
        XCTAssertTrue(draft.sounds(row: 7, column: 0))
    }

    func testDepartureCuePriorityStationOverLineDirectionOverAutomatic() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000)
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        let west = try track.buildStation(named: "West", beside: 1, at: 1, in: &world)
        let east = try track.buildStation(named: "East", beside: 5, at: 1, in: &world)
        let lineID = try world.createLine(named: "Shuttle", stops: [west, east]).id
        let train = try world.purchaseTrain(named: "T").id
        try world.placeTrain(train, at: track.at(1, facingEast: true))
        try world.setTrainMovementRate(train, to: 1_024)
        try world.assignTrain(train, to: lineID)

        let playerTune = try world.addPlayerMelody(named: "Custom", notes: Self.sampleTune)

        // Set line outbound to player's custom melody, inbound to official `.f`.
        try world.setLineDepartureMelody(lineID, direction: .outbound, to: .player(playerTune.id))
        try world.setLineDepartureMelody(lineID, direction: .inbound, to: .official(.f))

        // Departing West outbound (`stopIndex: 0`) -> plays line's outbound player melody.
        XCTAssertEqual(
            DepartureMelody.cue(train, at: west, in: world, stopIndex: 0),
            .playerDeparture(Self.sampleTune)
        )
        // Departing East inbound (`stopIndex: 1`) -> plays line's inbound `.f`.
        XCTAssertEqual(
            DepartureMelody.cue(train, at: east, in: world, stopIndex: 1),
            .departure(.f)
        )

        // Station override wins over line directional assignment.
        try world.setStationDepartureMelody(west, to: .b)
        XCTAssertEqual(
            DepartureMelody.cue(train, at: west, in: world, stopIndex: 0),
            .departure(.b)
        )
        // Clearing station override falls back to line outbound again.
        try world.setStationDepartureMelody(west, to: nil)
        XCTAssertEqual(
            DepartureMelody.cue(train, at: west, in: world, stopIndex: 0),
            .playerDeparture(Self.sampleTune)
        )
    }

    func testGameSessionLineDualMelodiesAndShareCodeImport() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000)
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        let a = try track.buildStation(named: "A", beside: 1, at: 1, in: &world)
        let b = try track.buildStation(named: "B", beside: 5, at: 1, in: &world)
        let lineID = try world.createLine(named: "Main", stops: [a, b]).id

        let session = GameSession(world: world)
        let code = try XCTUnwrap(MelodyShareCode.encode(name: "Night Train", notes: Self.sampleTune))
        let imported = try XCTUnwrap(session.importPlayerMelody(fromShareCode: code))
        XCTAssertEqual(imported.name, "Night Train")
        XCTAssertEqual(imported.notes, Self.sampleTune)

        session.setLineDepartureMelody(lineID, direction: .outbound, to: .player(imported.id))
        session.setLineDepartureMelody(lineID, direction: .inbound, to: .official(.d))

        let choice = try XCTUnwrap(session.lineSoundsChoice(for: lineID))
        XCTAssertEqual(choice.outboundPick, .player(imported.id))
        XCTAssertEqual(choice.inboundPick, .official(.d))
        XCTAssertEqual(choice.previewCue(for: .outbound), .playerDeparture(Self.sampleTune))
        XCTAssertEqual(choice.previewCue(for: .inbound), .departure(.d))

        // Invalid share code sets failure status and adds nothing.
        let countBefore = session.world.playerMelodies.count
        XCTAssertNil(session.importPlayerMelody(fromShareCode: "ATL1:tampered-00000000"))
        XCTAssertEqual(session.world.playerMelodies.count, countBefore)
        XCTAssertEqual(session.message?.kind, .failure)
    }

    private func makeSyntheticPianoSynth() -> PlayerMelodySynth {
        var wavs: [Int: [UInt8]] = [:]
        let count = PlayerMelodySynth.rate
        let samples = (0..<count).map { index -> Float in
            let t = Double(index) / Double(PlayerMelodySynth.rate)
            return Float(0.3 * sin(2 * .pi * 440 * t) * exp(-2.0 * t))
        }
        let wav = PlayerMelodySynth.wav(samples)
        for root in PlayerMelodySynth.roots {
            wavs[root] = wav
        }
        return PlayerMelodySynth(wavFiles: wavs)!
    }
}
