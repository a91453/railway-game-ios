import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2087: ``DistrictStationPassportJournalSpec``,
/// ``DistrictStationPassportJournalEngine`` and ``StationPassportJournalStore``.
/// Android has the same cases and the same 20,000 random questions, with the
/// same checksums, in `DistrictStationPassportJournalEngineTest.kt`.
final class DistrictStationPassportJournalTests: XCTestCase {
    private typealias Spec = DistrictStationPassportJournalSpec
    private typealias Engine = DistrictStationPassportJournalEngine

    private let ride = RideLegQualification(isWindowOrCabView: true, boardedAtPreviousStop: true, isContinuous: true,
                                            doorsOpenedOnArrival: true, distanceM: 900, elapsedSec: 70)

    private func record(_ id: String, _ opened: Int64?, _ food: Int64? = nil, _ color: Int64? = nil) -> PassportJournalRecord {
        PassportJournalRecord(entryID: id, openedAtEpochSec: opened, foodAtEpochSec: food, colorAtEpochSec: color)
    }

    // MARK: The catalogue

    /// These IDs are in players' files: none may change, move or go. New
    /// ones are added to this list.
    func testStationIDsAreFixedForGood() {
        XCTAssertEqual(Spec.stations.map(\.id), [
            "tw:station:keelung", "tw:station:taipei", "tw:station:banqiao", "tw:station:taoyuan", "tw:station:hsinchu",
            "tw:station:tamsui", "tw:station:shilin", "tw:station:minquan-west-road", "tw:station:ruifang", "tw:station:taichung",
            "tw:station:changhua", "tw:station:chiayi", "tw:station:fenqihu", "tw:station:tainan", "tw:station:zuoying",
            "tw:station:kaohsiung", "tw:station:formosa-boulevard", "tw:station:yilan", "tw:station:hualien", "tw:station:taitung",
            "hk:station:central", "hk:station:tsim-sha-tsui", "hk:station:mong-kok", "hk:station:tsuen-wan", "hk:station:sha-tin",
            "hk:station:tai-po-market", "jp-tokyo:station:tokyo", "jp-hokkaido:station:sapporo",
        ])
    }

    func testRegionsAndWhichAreOpen() {
        XCTAssertEqual(PassportRegionCode.allCases.map(\.rawValue),
                       ["tw", "hk", "jp-kyushu", "jp-kansai", "fi-rovaniemi", "jp-tokyo", "jp-nagoya", "jp-hokkaido"])
        XCTAssertEqual(PassportRegionCode.activeLaunchRegions, [.taiwan, .hongKong, .kyushu, .kansai, .rovaniemi])
        XCTAssertEqual(PassportUnlockStage.allCases.map(\.rawValue), [0, 1, 2, 3])
        XCTAssertEqual(PassportUnlockStage.allCases.sorted(), PassportUnlockStage.allCases)
    }

    func testTheCatalogueIsWellFormed() {
        let foods = Set(Spec.foods.map(\.id))
        XCTAssertEqual(foods.count, Spec.foods.count)
        XCTAssertEqual(Set(Spec.stations.map(\.id)).count, Spec.stations.count)
        XCTAssertEqual(Set(Spec.stations.map(\.foodItemID)), foods, "every food is some station's")
        XCTAssertEqual(Set(Spec.stations.map { "\($0.region.rawValue)|\($0.stationKey)" }).count, Spec.stations.count)
        for station in Spec.stations {
            XCTAssertTrue(station.id.hasPrefix("\(station.region.rawValue):station:"), station.id)
            XCTAssertTrue(station.lineGroupID.hasPrefix("\(station.region.rawValue):line:"), station.id)
            XCTAssertTrue(station.foodItemID.hasPrefix("\(station.region.rawValue):food:") || station.foodItemID.hasPrefix("shared:food:"), station.id)
            XCTAssertEqual(RealRailways.stationKey(station.stationKey), station.stationKey, "\(station.id): not as a stamp has it")
            XCTAssertEqual(RealRailways.stationKey(station.titleZH), station.stationKey, station.id)
            XCTAssertTrue(station.id.utf8.allSatisfy { $0 < 0x80 }, station.id)
            for hint in [station.hintZH, station.hintEN, station.hintJA] {
                XCTAssertGreaterThan(hint.count, 8, station.id)
                XCTAssertFalse(hint.contains("?") || hint.contains("？"), station.id)
            }
        }
        for food in Spec.foods {
            for text in [food.titleZH, food.titleEN, food.titleJA, food.textZH, food.textEN, food.textJA] { XCTAssertFalse(text.isEmpty, food.id) }
        }
        XCTAssertEqual(Spec.stations.filter(\.hasIndoorWalk).map(\.id), ["tw:station:minquan-west-road"])
        XCTAssertEqual(Set(Spec.stations.filter { $0.foodItemID == "shared:food:tea-egg" }.map(\.region)), [.taiwan, .hongKong])
    }

    /// Every station a player can see is one of the real ones the app has.
    func testEveryOpenStationIsOnItsMap() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        struct Map: Decodable {
            struct Feature: Decodable {
                struct Properties: Decodable { let name: String }
                let properties: Properties
            }
            let features: [Feature]
        }
        for (region, folder) in [(PassportRegionCode.taiwan, "RealRailways"), (.hongKong, "MapPacks/hongkong")] {
            let file = root.appendingPathComponent("RailwayGameApp/Resources/\(folder)/track_stations.geojson")
            let map = try JSONDecoder().decode(Map.self, from: Data(contentsOf: file))
            let keys = Set(map.features.map { RealRailways.stationKey($0.properties.name) })
            for station in Spec.stations where station.region == region { XCTAssertTrue(keys.contains(station.stationKey), station.id) }
        }
    }

    // MARK: Regions that are not open

    func testNothingOfARegionThatIsNotOpenIsShown() {
        // Everything of every page, as if the file held it.
        let all = PassportJournalSavePayload(records: Spec.stations.map { record($0.id, 1, 2, 3) })
        for payload in [PassportJournalSavePayload(), all] {
            let journal = Engine.journal(payload)
            XCTAssertEqual(journal.stations.count, 26)
            XCTAssertEqual(journal.stations.count { $0.entry.region == .taiwan }, 20)
            XCTAssertEqual(journal.stations.count { $0.entry.region == .hongKong }, 6)
            XCTAssertTrue(journal.stations.allSatisfy { PassportRegionCode.activeLaunchRegions.contains($0.entry.region) })
            XCTAssertEqual([journal.totalStations, journal.totalFoods], [26, 25])
            for id in journal.collectedFoodIDs + journal.lineBadges.map(\.id) { XCTAssertFalse(id.hasPrefix("jp-"), id) }
        }
        let whole = Engine.journal(all)
        XCTAssertEqual([whole.completedStations, whole.completedFoods], [26, 25])
        XCTAssertTrue(whole.lineBadges.allSatisfy(\.isEarned))
        XCTAssertEqual(Engine.journal(all, activeRegions: Set(PassportRegionCode.allCases)).stations.count, 28)
        XCTAssertEqual(Engine.journal(all, activeRegions: []).stations, [])
    }

    // MARK: Collecting

    func testAWholeRide() {
        func isWhole(window: Bool = true, previous: Bool = true, continuous: Bool = true, doors: Bool = true,
                     distance: Int64 = 900, elapsed: Int64 = 70) -> Bool {
            RideLegQualification(isWindowOrCabView: window, boardedAtPreviousStop: previous, isContinuous: continuous,
                                 doorsOpenedOnArrival: doors, distanceM: distance, elapsedSec: elapsed).isQualified
        }
        XCTAssertTrue(isWhole(distance: 200, elapsed: 0))
        XCTAssertTrue(isWhole(distance: 0, elapsed: 10))
        XCTAssertTrue(isWhole(distance: .max, elapsed: .max))
        XCTAssertFalse(isWhole(distance: 199, elapsed: 9))
        XCTAssertFalse(isWhole(distance: .min, elapsed: .min))
        XCTAssertFalse(isWhole(window: false))
        XCTAssertFalse(isWhole(previous: false))
        XCTAssertFalse(isWhole(continuous: false))
        XCTAssertFalse(isWhole(doors: false))
    }

    func testEveryStationWithoutAnIndoorWalkIsCompleteAfterTheRide() {
        for station in Spec.stations where PassportRegionCode.activeLaunchRegions.contains(station.region) {
            var payload = Engine.recordRide(PassportJournalSavePayload(), entryID: station.id, leg: ride, atEpochSec: 5)
            func state() -> PassportStationState? { Engine.journal(payload).stations.first { $0.id == station.id } }
            XCTAssertEqual(state()?.isComplete, !station.hasIndoorWalk, station.id)
            payload = Engine.recordWalk(payload, entryID: station.id, atEpochSec: 6)
            XCTAssertEqual(state()?.isComplete, true, station.id)
            XCTAssertEqual(state()?.stage, station.hasIndoorWalk ? .colorByWalk : .foodByRide, station.id)
        }
    }

    /// The marks a player already has open their pages, with their dates.
    func testDecision348sStampsOpenTheirPages() {
        func stamp(_ name: String, _ system: String, _ time: Double) -> StationStamp {
            StationStamp(key: RealRailways.stationKey(name), chinese: name, english: nil, system: system, earned: Date(timeIntervalSince1970: time))
        }
        let stamps = [stamp("臺北", "tra_sched", 86_400.9), stamp("金鐘", "hkmtr", 3), stamp("中環", "hkmtr", 7), stamp("淡水", "mrt", -0.5)]
        let service = stamps.compactMap(PassportServiceStamp.init)
        XCTAssertEqual(service.map(\.region), [.taiwan, .hongKong, .hongKong, .taiwan])
        XCTAssertEqual(service.map(\.earnedAtEpochSec), [86_400, 3, 7, -1])
        XCTAssertNil(PassportServiceStamp(stamp("臺北", "tra_sched", .infinity)))
        XCTAssertEqual(PassportServiceStamp(stamp("博多", "fksubway", 1))?.region, .kyushu)
        XCTAssertEqual(PassportServiceStamp(stamp("新大阪", "sanyoshinkansen", 1))?.region, .kansai)
        XCTAssertEqual(PassportServiceStamp(stamp("羅瓦涅米", "vr", 1))?.region, .rovaniemi)
        let payload = Engine.recordService(PassportJournalSavePayload(), stamps: service)
        XCTAssertEqual(payload.records, [record("hk:station:central", 7), record("tw:station:taipei", 86_400), record("tw:station:tamsui", -1)])
        XCTAssertEqual(Engine.recordService(payload, stamps: service), payload)
        // A station of the same name on another map is another place.
        let elsewhere = PassportServiceStamp(region: .kansai, stationKey: "台北", earnedAtEpochSec: 1)
        XCTAssertEqual(Engine.recordService(PassportJournalSavePayload(), stamps: [elsewhere]).records, [])
    }

    func testAnUnknownStationChangesNothing() {
        let empty = PassportJournalSavePayload()
        XCTAssertEqual(Engine.recordRide(empty, entryID: "tw:station:nowhere", leg: ride, atEpochSec: 1), empty)
        XCTAssertEqual(Engine.recordWalk(empty, entryID: "tw:station:nowhere", atEpochSec: 1), empty)
    }

    // MARK: Both platforms

    func testTheWorkedCases() {
        XCTAssertEqual(Spec.cases.map(\.id), (1...16).map { ($0 < 10 ? "C0" : "C") + "\($0)" })
        for question in Spec.cases {
            let answer = Engine.answer(to: question)
            XCTAssertEqual(answer, question.expected)
            XCTAssertEqual(Spec.fnv1a64(answer), question.digest, question.id)
            XCTAssertTrue(answer.hasSuffix("merge=true,true,true"), question.id)
        }
    }

    func testHashIsFNV1a() {
        // The published test vectors.
        XCTAssertEqual(Spec.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Spec.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Spec.fnv1a64("foobar"), 0x8594_4171_f739_67e8)
    }

    func testRandomQuestionsHaveTheSameAnswersAsAndroid() {
        XCTAssertEqual(DistrictPassportQuestions.sums(), DistrictPassportQuestions.answers)
    }

    // MARK: The file

    private var directory = URL(fileURLWithPath: "/")
    private var store: StationPassportJournalStore {
        StationPassportJournalStore(file: directory.appendingPathComponent(StationPassportJournalStore.fileName))
    }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("DistrictPassport-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func put(_ text: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: store.file)
    }

    private func text(_ file: URL) -> String? {
        (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) }
    }

    func testTheFileAsItIsWritten() {
        XCTAssertEqual(store.load(), .init(payload: PassportJournalSavePayload(), status: .missing))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path), "reading writes nothing")
        // The folder is made with it.
        let payload = PassportJournalSavePayload(records: [record("tw:station:taipei", 5, 6), record("hk:station:central", 7)])
        XCTAssertEqual(store.save(payload), .init(payload: payload, status: .written))
        XCTAssertEqual(store.file.lastPathComponent, "station-passport-journal.data")
        XCTAssertEqual(text(store.file), #"{"records":[{"entryID":"hk:station:central","openedAtEpochSec":7},"#
            + #"{"entryID":"tw:station:taipei","foodAtEpochSec":6,"openedAtEpochSec":5}],"schemaVersion":1}"#)
        XCTAssertEqual(store.load(), .init(payload: payload, status: .loaded))
        XCTAssertEqual(store.save(payload).status, .unchanged)
        XCTAssertEqual(store.save(PassportJournalSavePayload()), .init(payload: payload, status: .unchanged))
    }

    /// Two games open at once: neither loses the other's, and the earlier
    /// time stays.
    func testASaveAddsToWhatTheFileHolds() {
        XCTAssertEqual(store.save(PassportJournalSavePayload(records: [record("a", 5), record("later:station:x", 9)])).status, .written)
        let result = store.save(PassportJournalSavePayload(records: [record("a", 8, 8), record("b", 1)]))
        XCTAssertEqual(result.payload.records, [record("a", 5, 8), record("b", 1), record("later:station:x", 9)])
        XCTAssertEqual(store.load().payload, result.payload)
    }

    func testAFileOfANewerVersionIsNeverWrittenOver() throws {
        let newer = #"{"schemaVersion":2,"records":{"shape":"unknown"}}"#
        try put(newer)
        let loaded = store.load()
        XCTAssertEqual(loaded, .init(payload: PassportJournalSavePayload(), status: .newerVersion(2)))
        XCTAssertTrue(loaded.isReadOnly)
        let mine = PassportJournalSavePayload(records: [record("a", 1)])
        XCTAssertEqual(store.save(mine), .init(payload: mine, status: .readOnly(.newerVersion(2))))
        XCTAssertEqual(text(store.file), newer)
        XCTAssertNil(text(store.damagedFile))
    }

    func testAPayloadOfANewerVersionIsNotWritten() {
        let newer = PassportJournalSavePayload(records: [record("a", 1)], schemaVersion: 2)
        XCTAssertEqual(store.save(newer).status, .readOnly(.newerVersion(2)))
        XCTAssertNil(text(store.file))
    }

    func testDirectDecodeRejectsUnsupportedSchemaVersions() {
        let decoder = JSONDecoder()
        let unsupported = [
            #"{"schemaVersion":2,"records":[]}"#,
            #"{"schemaVersion":2,"records":{"shape":"unknown"}}"#,
            #"{"schemaVersion":0,"records":[]}"#,
            #"{"schemaVersion":-1,"records":[]}"#,
        ]
        for json in unsupported {
            XCTAssertThrowsError(try decoder.decode(PassportJournalSavePayload.self, from: Data(json.utf8)), json) { error in
                guard case DecodingError.dataCorrupted(let context) = error else {
                    return XCTFail("Expected dataCorrupted for \(json), got \(error)")
                }
                XCTAssertEqual(context.codingPath.last?.stringValue, "schemaVersion", json)
            }
        }
        let valid = #"{"schemaVersion":1,"records":[{"entryID":"tw:station:taipei","openedAtEpochSec":5}]}"#
        XCTAssertEqual(
            try? decoder.decode(PassportJournalSavePayload.self, from: Data(valid.utf8)),
            PassportJournalSavePayload(records: [record("tw:station:taipei", 5)])
        )
    }

    func testADamagedFileIsMovedAside() throws {
        let broken = ["", "{", "[]", #"{"schemaVersion":1}"#, #"{"schemaVersion":0,"records":[]}"#, #"{"schemaVersion":1,"records":[{"entryID":3}]}"#]
        for damaged in broken {
            try put(damaged)
            let loaded = store.load()
            XCTAssertEqual(loaded, .init(payload: PassportJournalSavePayload(), status: .damagedMovedAside), damaged)
            XCTAssertFalse(loaded.isReadOnly)
            XCTAssertNil(text(store.file), damaged)
            XCTAssertEqual(text(store.damagedFile), damaged, "the latest one is kept")
            XCTAssertEqual(store.load().status, .missing)
        }
        // A save finds it damaged by itself, too.
        try put("{")
        let mine = PassportJournalSavePayload(records: [record("a", 1)])
        XCTAssertEqual(store.save(mine), .init(payload: mine, status: .written))
        XCTAssertEqual(text(store.damagedFile), "{")
        XCTAssertEqual(store.load().payload, mine)
    }

    /// Something that is there and cannot be read is not damaged: it is left
    /// alone. A folder stands in for a file of a locked device.
    func testWhatCannotBeOpenedIsLeftAlone() throws {
        try FileManager.default.createDirectory(at: store.file, withIntermediateDirectories: true)
        XCTAssertEqual(store.load().status, .unreadable)
        XCTAssertTrue(store.load().isReadOnly)
        XCTAssertEqual(store.save(PassportJournalSavePayload(records: [record("a", 1)])).status, .readOnly(.unreadable))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.damagedFile.path))
    }

    func testAFileThatCannotBeWrittenSaysSo() throws {
        // The folder it goes in is a file.
        try Data().write(to: directory)
        let mine = PassportJournalSavePayload(records: [record("a", 1)])
        XCTAssertEqual(store.save(mine), .init(payload: mine, status: .failed))
    }
}

/// The random questions, the same ones as in
/// `DistrictStationPassportJournalEngineTest.kt`.
private enum DistrictPassportQuestions {
    struct Random {
        var state: UInt64
        /// SplitMix64, below `bound`.
        mutating func next(_ bound: UInt64) -> Int64 {
            state &+= 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return Int64((z ^ (z >> 31)) % bound)
        }
    }

    /// The five made-up stations, one no catalogue has, and two whose UTF-8
    /// and UTF-16 orders differ.
    static let ids = DistrictStationPassportJournalSpec.caseStations.map(\.id) + ["zz:station:unknown", "zz:\u{FF5E}", "zz:\u{1F600}"]

    static func question(_ random: inout Random) -> PassportStandardCase {
        func time() -> Int64? { random.next(3) == 0 ? nil : random.next(40) - 5 }
        func id() -> String { ids[Int(random.next(UInt64(ids.count)))] }
        var payloads: [[PassportJournalRecord]] = []
        for _ in 0..<random.next(4) {
            var records: [PassportJournalRecord] = []
            for _ in 0..<random.next(5) {
                let entry = id(), opened = time(), food = time(), color = time()
                records.append(PassportJournalRecord(entryID: entry, openedAtEpochSec: opened, foodAtEpochSec: food, colorAtEpochSec: color))
            }
            payloads.append(records)
        }
        var events: [PassportStandardCase.Event] = []
        for _ in 0..<random.next(7) {
            let kind = random.next(4), entry = id(), at = random.next(40) - 5
            if kind == 0 {
                events.append(.service(PassportRegionCode.allCases[Int(random.next(8))], entry, at))
            } else if kind == 1 {
                events.append(.walk(entry, at))
            } else {
                let window = random.next(8) > 0, previous = random.next(8) > 0, continuous = random.next(8) > 0, doors = random.next(8) > 0
                let distance = random.next(400), elapsed = random.next(20)
                events.append(.ride(entry, RideLegQualification(isWindowOrCabView: window, boardedAtPreviousStop: previous, isContinuous: continuous,
                                                                doorsOpenedOnArrival: doors, distanceM: distance, elapsedSec: elapsed), at))
            }
        }
        var regions: Set<PassportRegionCode> = []
        for region in PassportRegionCode.allCases where random.next(3) > 0 { regions.insert(region) }
        return PassportStandardCase("Q", payloads: payloads, events: events, activeRegions: regions, expected: "", digest: 0)
    }

    /// The FNV-1a of each 1,000 answers.
    static func sums() -> [String] {
        var random = Random(state: 2_087)
        return (0..<20).map { _ in
            let lines = (0..<1_000).map { _ in DistrictStationPassportJournalEngine.answer(to: question(&random)) + "\n" }
            return String(DistrictStationPassportJournalSpec.fnv1a64(lines.joined()), radix: 16)
        }
    }

    static let answers = [
        "b6bab6eef1d8bb6d", "dac7aca502b7076f", "8b402c67bc3d1c5", "8d188d5f33a54c1e", "46b766e3755a214c",
        "2ee5171459af22c0", "886551a380228c8e", "c3bbf10d70ce5583", "4901190e5da55c6", "c421f7a7b6ed097d",
        "93dbb5c1651c32df", "e919825a88fad605", "f0315541b0227c9e", "13d8f955cbc1df98", "2e9dde515662ef82",
        "e2c77f2136d35408", "f63cd85c0ab9f0bc", "3443e00d3eeb5485", "a6a22621631eac5c", "72b3a1bb07951327",
    ]
}
