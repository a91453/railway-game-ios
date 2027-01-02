import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2322: what a game does for the railway passport
/// (``GameLauncher/keepPostcards(_:of:)`` and the stations of midnight).
@MainActor
final class RailPassportSessionTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("rail-passport-game-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func launcher() -> GameLauncher { GameLauncher(library: SaveLibrary(directory: folder), language: .traditionalChinese) }

    /// A game on the real map with real stations of north Taiwan, and one
    /// that is no real station.
    private func game() throws -> (session: GameSession, stations: [Station]) {
        let names = ["臺北", "萬華", "板橋"]
        let first = try BundledRealData.station(names[0], in: "tra_sched")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(first.anchor))
        for name in names {
            let real = try BundledRealData.station(name, in: "tra_sched")
            _ = try world.buildStation(named: name, at: BundledRealData.point(real.coordinate, in: world))
        }
        let taipei = try BundledRealData.point(first.coordinate, in: world)
        _ = try world.buildStation(named: "車站 9", at: PlanPoint(x: taipei.x + 40_000, y: taipei.y))
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        return (session, world.stations)
    }

    private func picture(_ ids: [String]) -> RailPassportPhotoEvaluator.Capture {
        .init(postcards: PostcardCatalogue.spots.filter { ids.contains($0.id) }, progress: .init(), events: [])
    }

    func testCallsAndAPostcardUnlockACity() throws {
        let launcher = launcher(), (session, stations) = try game()
        let railways = try XCTUnwrap(session.railways)
        launcher.openRailPassport(for: session)
        XCTAssertEqual(launcher.railPassport, RailPassportProgress())

        launcher.noteRailPassportCalls(at: stations, of: session, railways: railways)
        XCTAssertEqual(launcher.railPassport.stations, ["tw:city:north": ["台北", "萬華", "板橋"]])
        XCTAssertNil(session.message, "a station visited is its own stamp's news")
        XCTAssertEqual(launcher.railPassportStore.load().progress, launcher.railPassport, "kept beside the saves")

        // The photo mode's picture completes the city; its own notice says so.
        let saved = try XCTUnwrap(launcher.keepPostcards(picture(["taipei-101"]), of: session))
        XCTAssertEqual(saved.events, [.postcardTaken(landmarkID: "taipei-101"), .stampUnlocked(stampID: "tw:city:north")])
        XCTAssertNil(session.message)
        XCTAssertNil(launcher.keepPostcards(picture(["taipei-101"]), of: session), "once")
        XCTAssertNil(launcher.keepPostcards(picture([]), of: session))
        XCTAssertEqual(self.launcher().railPassportStore.load().progress, launcher.railPassport)
    }

    func testAStationThatCompletesACityIsSaidOnTheStatusLine() throws {
        let launcher = launcher(), (session, stations) = try game()
        launcher.openRailPassport(for: session)
        _ = launcher.keepPostcards(picture(["taipei-101"]), of: session)
        launcher.noteRailPassportCalls(at: stations, of: session, railways: try XCTUnwrap(session.railways))
        XCTAssertEqual(session.message?.text, "城市印章解鎖：北台灣・河口")
        session.message = nil
        launcher.noteRailPassportCalls(at: stations, of: session, railways: try XCTUnwrap(session.railways))
        XCTAssertNil(session.message, "said once")
    }

    func testTheStampsFromBeforeAreBroughtInWithoutAWord() throws {
        var records = StationStampRecords(file: folder.appendingPathComponent(StationStampRecords.fileName))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = records.collect(["花蓮", "臺東", "宜蘭"].map { .init(key: RealRailways.stationKey($0), chinese: $0, english: nil, system: "tra_sched") })
        let launcher = launcher(), (session, _) = try game()
        launcher.openRailPassport(for: session)
        XCTAssertEqual(launcher.railPassport.stations["tw:city:east"]?.count, 3)
        XCTAssertNil(session.message)
    }

    func testADemoFillsNoPassport() throws {
        let launcher = launcher(), (session, stations) = try game()
        session.news.isDemo = true
        launcher.openRailPassport(for: session)
        launcher.noteRailPassportCalls(at: stations, of: session, railways: try XCTUnwrap(session.railways))
        XCTAssertNil(launcher.keepPostcards(picture(["taipei-101"]), of: session))
        XCTAssertEqual(launcher.railPassport, RailPassportProgress())
        XCTAssertEqual(launcher.railPassportStore.load().status, .missing)
    }

    func testAFileThatCannotBeWrittenIsTriedAgain() throws {
        let launcher = launcher(), (session, _) = try game()
        launcher.openRailPassport(for: session)
        // Nothing can be written where a file stands for the folder.
        try? FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)
        XCTAssertEqual(launcher.keepPostcards(picture(["taipei-101"]), of: session)?.status, .failed)
        XCTAssertEqual(launcher.railPassport.postcards, [], "still to be taken")
        try FileManager.default.removeItem(at: folder)
        XCTAssertEqual(launcher.keepPostcards(picture(["taipei-101"]), of: session)?.status, .written)
        XCTAssertEqual(launcher.railPassport.postcards, ["taipei-101"])
    }

    func testCompletedVol1WithFutureVol2IDsDoesNotRetriggerPassportCompleted() throws {
        let launcher = launcher(), (session, stations) = try game()
        let fullStations = Dictionary(uniqueKeysWithValues: RailPassportStampCatalogue.stamps.map { stamp in
            (stamp.id, Set((0..<stamp.requiredStationStops).map { "S\($0)" }))
        })
        var seededStations = fullStations
        seededStations["vol2:hiking:pingxi"] = ["十分", "平溪"]
        let seeded = RailPassportProgress(
            stations: seededStations,
            postcards: Set(PostcardCatalogue.spots.map(\.id)).union(["vol2-landmark-pingxi"])
        )
        XCTAssertEqual(launcher.railPassportStore.save(seeded).status, .written)

        launcher.openRailPassport(for: session)
        XCTAssertTrue(RailPassportEngine.isVolumeCompleted(1, in: launcher.railPassport))
        XCTAssertEqual(launcher.railPassport.stations["vol2:hiking:pingxi"], ["十分", "平溪"])
        XCTAssertTrue(launcher.railPassport.postcards.contains("vol2-landmark-pingxi"))

        // Calling at new Vol. 1 stations after Vol. 1 is already complete must not retrigger passportCompleted.
        launcher.noteRailPassportCalls(at: stations, of: session, railways: try XCTUnwrap(session.railways))
        XCTAssertNil(session.message)
        XCTAssertEqual(launcher.railPassportStore.load().progress.stations["vol2:hiking:pingxi"], ["十分", "平溪"])
        XCTAssertTrue(launcher.railPassportStore.load().progress.postcards.contains("vol2-landmark-pingxi"))
    }
}
