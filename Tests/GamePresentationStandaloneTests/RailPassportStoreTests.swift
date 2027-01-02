import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2322: ``RailPassportStore``.
final class RailPassportStoreTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var store: RailPassportStore { RailPassportStore(file: folder.appendingPathComponent("saves/\(RailPassportStore.fileName)")) }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("rail-passport-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private let north = RailPassportProgress(stations: ["tw:city:north": ["台北", "板橋"]])
    private let tower = RailPassportProgress(postcards: ["fukuoka-tower"])

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: store.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: store.file)
    }

    private func text(_ file: URL) throws -> String { String(decoding: try Data(contentsOf: file), as: UTF8.self) }

    func testItLiesBesideTheStationStamps() {
        let records = StationStampRecords(file: folder.appendingPathComponent(StationStampRecords.fileName))
        XCTAssertEqual(RailPassportStore(beside: records).file, folder.appendingPathComponent("rail-passport.data"))
    }

    func testNoFileIsAnEmptyPassport() {
        let loaded = store.load()
        XCTAssertEqual(loaded.progress, RailPassportProgress())
        XCTAssertEqual(loaded.status, .missing)
        XCTAssertFalse(loaded.isReadOnly)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
    }

    func testWhatIsSavedIsReadAgain() throws {
        let both = north.merging(tower)
        let saved = store.save(both)
        XCTAssertEqual(saved.status, .written)
        XCTAssertEqual(saved.progress, both)
        XCTAssertEqual(store.load().progress, both)
        XCTAssertEqual(store.load().status, .loaded)
        XCTAssertEqual(try text(store.file),
                       #"{"progress":{"postcards":["fukuoka-tower"],"stations":{"tw:city:north":["台北","板橋"]}},"schemaVersion":1}"#)
        XCTAssertEqual(store.save(both).status, .unchanged)
        XCTAssertEqual(store.save(RailPassportProgress()).status, .unchanged, "it never shrinks")
        XCTAssertEqual(store.save(RailPassportProgress()).progress, both)
    }

    func testWhatTheFileHoldsIsAddedToAndOnlyTheNewIsTold() {
        XCTAssertEqual(store.save(north).events, [
            .stationVisited(stampID: "tw:city:north", station: "台北"), .stationVisited(stampID: "tw:city:north", station: "板橋"),
        ])
        // Another copy of the game wrote the station; this one knows of the postcard alone.
        let second = store.save(tower)
        XCTAssertEqual(second.progress, north.merging(tower))
        XCTAssertEqual(second.events, [.postcardTaken(landmarkID: "fukuoka-tower")])
        XCTAssertEqual(store.save(tower).events, [])
        // The third station and a postcard: the stamp.
        let third = store.save(RailPassportProgress(stations: ["tw:city:north": ["台北", "松山"]], postcards: ["taipei-101"]))
        XCTAssertEqual(third.events, [
            .stationVisited(stampID: "tw:city:north", station: "松山"), .postcardTaken(landmarkID: "taipei-101"), .stampUnlocked(stampID: "tw:city:north"),
        ])
    }

    func testANewerVersionsFileIsLeftAsItIs() throws {
        let newer = #"{"schemaVersion":2,"progress":"in a shape of its own"}"#
        try write(newer)
        XCTAssertEqual(store.load().status, .newerVersion(2))
        XCTAssertTrue(store.load().isReadOnly)
        let saved = store.save(north)
        XCTAssertEqual(saved.status, .readOnly(.newerVersion(2)))
        XCTAssertEqual(saved.events, [], "it would be told every time")
        XCTAssertEqual(saved.progress, north)
        XCTAssertEqual(store.open(adding: north), .init(progress: north, notice: .newerVersion))
        XCTAssertEqual(try text(store.file), newer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.damagedFile.path))
    }

    func testADamagedFileIsMovedAside() throws {
        for broken in ["", "{", "[]", #"{"schemaVersion":0,"progress":{}}"#, #"{"schemaVersion":1}"#, #"{"schemaVersion":1,"progress":{"stations":7}}"#] {
            try write(broken)
            XCTAssertEqual(store.load().status, .damagedMovedAside, broken)
            XCTAssertEqual(try text(store.damagedFile), broken)
            XCTAssertEqual(store.load().status, .missing)
        }
        try write("{")
        XCTAssertEqual(store.open(adding: north), .init(progress: north, notice: .startedAgain))
        XCTAssertEqual(store.load().progress, north)
        XCTAssertEqual(try text(store.damagedFile), "{")
        try write("[")
        XCTAssertEqual(store.save(tower).status, .written)
        XCTAssertEqual(store.load().progress, tower)
    }

    func testAPlaceThatCannotBeWrittenSaysSo() throws {
        // A file where the folder should be.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appendingPathComponent("saves"))
        let saved = store.save(north)
        XCTAssertEqual(saved.status, .failed)
        XCTAssertEqual(saved.events, [])
        XCTAssertEqual(store.open(adding: north).notice, .notSaved)
        // A folder where the file should be: it is there and cannot be read.
        let other = RailPassportStore(file: folder.appendingPathComponent("other.data"))
        try FileManager.default.createDirectory(at: other.file, withIntermediateDirectories: true)
        XCTAssertEqual(other.load().status, .unreadable)
        XCTAssertEqual(other.save(north).status, .readOnly(.unreadable))
        XCTAssertEqual(other.open(adding: north).notice, .unreadable)
    }

    func testOpeningBringsInTheStationsFromBefore() {
        XCTAssertEqual(store.open(), .init(progress: RailPassportProgress()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path), "nothing to keep, nothing written")
        XCTAssertEqual(store.open(adding: north), .init(progress: north))
        XCTAssertEqual(store.load().progress, north)
        XCTAssertEqual(store.open(adding: tower).progress, north.merging(tower))
    }

    func testTwoWritersAtOnceLoseNothing() {
        let store = store
        DispatchQueue.concurrentPerform(iterations: 40) { i in
            _ = store.save(RailPassportProgress(stations: ["tw:city:north": ["\(i)"]]))
        }
        XCTAssertEqual(store.load().progress.stations["tw:city:north"]?.count, 40)
    }

    func testMergingIsTheSameInAnyOrder() {
        let more = RailPassportProgress(stations: ["tw:city:north": ["松山"], "tw:city:east": ["花蓮"]], postcards: ["fukuoka-tower", "later-one"])
        XCTAssertEqual(north.merging(more), more.merging(north))
        XCTAssertEqual(north.merging(more).merging(more), north.merging(more))
        XCTAssertTrue(north.merging(more).holds(north))
        XCTAssertFalse(north.holds(more))
    }

    func testUnknownFutureVolumeRecordsRoundTripWithoutAffectingVol1Counts() throws {
        // Simulate a file written by a newer release containing Vol. 2 stamp & postcard IDs alongside Vol. 1.
        let futureJSON = #"{"progress":{"postcards":["taipei-101","vol2-landmark-alishan"],"stations":{"tw:city:east":["花蓮","臺東","玉里"],"vol2:hiking:alishan":["奮起湖","祝山"]}},"schemaVersion":1}"#
        try write(futureJSON)

        let loaded = store.load()
        XCTAssertEqual(loaded.status, .loaded)
        XCTAssertEqual(loaded.progress.stations["vol2:hiking:alishan"], ["奮起湖", "祝山"])
        XCTAssertTrue(loaded.progress.postcards.contains("vol2-landmark-alishan"))
        // Unknown future IDs do not inflate Vol. 1 counts.
        XCTAssertEqual(RailPassportEngine.completion(inVolume: 1, in: loaded.progress),
                       .init(unlockedStamps: 1, totalStamps: 15, postcards: 1, totalPostcards: 49))

        // Saving additional Vol. 1 progress preserves unknown Vol. 2 entries intact and only emits Vol. 1 events.
        let saved = store.save(tower)
        XCTAssertEqual(saved.status, .written)
        XCTAssertEqual(saved.events, [.postcardTaken(landmarkID: "fukuoka-tower")])
        XCTAssertEqual(saved.progress.stations["vol2:hiking:alishan"], ["奮起湖", "祝山"])
        XCTAssertTrue(saved.progress.postcards.contains("vol2-landmark-alishan"))

        let reloaded = store.load()
        XCTAssertEqual(reloaded.status, .loaded)
        XCTAssertEqual(reloaded.progress, saved.progress)
        XCTAssertEqual(RailPassportEngine.completion(inVolume: 1, in: reloaded.progress),
                       .init(unlockedStamps: 1, totalStamps: 15, postcards: 2, totalPostcards: 49))
    }
}
