import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2261: the passport's districts (``StationDistrictJournalPresenter``)
/// and the file they are read from (``StationPassportJournalStore/open(adding:)``).
final class StationPassportDistrictPresenterTests: XCTestCase {
    private typealias Presenter = StationDistrictJournalPresenter
    private typealias Spec = DistrictStationPassportJournalSpec

    private let day = Date(timeIntervalSince1970: 1_792_603_800)
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("StationPassportDistrict-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func record(_ id: String, opened: Int64? = nil, food: Int64? = nil, color: Int64? = nil) -> PassportJournalRecord {
        PassportJournalRecord(entryID: id, openedAtEpochSec: opened, foodAtEpochSec: food, colorAtEpochSec: color)
    }

    private func shown(_ records: [PassportJournalRecord] = [], _ region: PassportRegionCode = .taiwan,
                       in language: DisplayLanguage = .traditionalChinese) -> Presenter {
        Presenter(payload: PassportJournalSavePayload(records: records), region: region, language: language)
    }

    private func card(_ id: String, of shown: Presenter) throws -> Presenter.Card {
        try XCTUnwrap(shown.lines.flatMap(\.cards).first { $0.id == id })
    }

    private func stamp(_ key: String, system: String = "tra_sched") -> StationStamp {
        StationStamp(key: key, chinese: key, english: nil, system: system, earned: day)
    }

    /// Decision 2304: the switch counts the stations open in every region.
    func testTheStationsOpenInEveryRegion() {
        let total = Presenter.regions.reduce(0) { $0 + shown([], $1).lines.reduce(0) { $0 + $1.cards.count } }
        XCTAssertEqual(Presenter.opened(in: PassportJournalSavePayload(records: [])), Presenter.Opened(served: 0, total: total))
        let ids = Presenter.regions.compactMap { shown([], $0).lines.first?.cards.first?.id }
        let payload = PassportJournalSavePayload(records: ids.map { record($0, opened: 1) })
        XCTAssertEqual(Presenter.opened(in: payload), Presenter.Opened(served: ids.count, total: total))
    }

    // MARK: A new player

    func testANewPlayerSeesEveryStationAndHowToOpenIt() {
        let taiwan = shown()
        XCTAssertEqual(taiwan.summary, "開通 0/20 · 美食 0/20 · 集滿 0/20")
        XCTAssertEqual(taiwan.lines.map(\.name), ["縱貫線", "台北捷運紅線", "東部幹線", "高鐵", "阿里山林鐵", "高雄捷運"])
        XCTAssertEqual(taiwan.lines.map(\.cards.count), [9, 3, 4, 2, 1, 1])
        XCTAssertEqual(shown([], .hongKong).lines.map(\.name), ["荃灣線", "東鐵線"])
        for language in DisplayLanguage.allCases {
            for region in Presenter.regions {
                for line in shown([], region, in: language).lines {
                    XCTAssertEqual(line.fraction, 0)
                    XCTAssertFalse(line.isEarned)
                    for card in line.cards {
                        XCTAssertEqual(card.stage, .locked)
                        XCTAssertNil(card.foodStory)
                        XCTAssertNotNil(card.clue)
                        XCTAssertFalse(card.steps.contains(where: \.isDone))
                        XCTAssertTrue(card.accessibilityLabel.contains(card.name) && card.accessibilityLabel.contains(card.lineName))
                    }
                }
            }
        }
    }

    /// No text is empty, a question mark, or in the wrong language.
    func testEveryTextIsWrittenInEachLanguage() {
        // By the letters: Unicode's scripts take in "·" and "。" as well.
        let kana = #/[ぁ-ゖァ-ヺ]/#
        let han = #/[一-鿿]/#
        for stage in 0...3 {
            let records = Spec.stations.map {
                record($0.id, opened: stage > 0 ? 1 : nil, food: stage > 1 ? 2 : nil, color: stage > 2 ? 3 : nil)
            }
            for region in Presenter.regions {
                for language in DisplayLanguage.allCases {
                    let page = shown(records, region, in: language)
                    var texts = [page.summary, Presenter.title(of: region, in: language)]
                    for line in page.lines {
                        texts += [line.name, line.progress, line.accessibilityLabel]
                        for card in line.cards {
                            texts += [card.name, card.lineName, card.stateTitle, card.place, card.food, card.accessibilityLabel]
                            texts += card.steps.map(\.title) + [card.foodStory, card.clue].compactMap { $0 }
                        }
                    }
                    for text in texts {
                        XCTAssertFalse(text.isEmpty || text.contains("?") || text.contains("？") || text.contains("Other stations"), text)
                        if language == .english { XCTAssertNil(text.firstMatch(of: han), text) }
                        if language == .traditionalChinese { XCTAssertNil(text.firstMatch(of: kana), text) }
                    }
                }
            }
        }
        for notice in StationPassportJournalStore.Notice.allCases {
            XCTAssertEqual(Set(DisplayLanguage.allCases.map { Presenter.text(of: notice, in: $0) }).count, 3)
        }
    }

    // MARK: The steps

    func testAStationWithoutAnIndoorWalkIsCompleteAtItsFood() throws {
        let id = "tw:station:keelung"
        let served = try card(id, of: shown([record(id, opened: 1)]))
        XCTAssertEqual([served.stateTitle, served.symbolName], ["開通", "tram.fill"])
        XCTAssertEqual(served.steps.map(\.title), ["開通", "美食解鎖"])
        XCTAssertEqual(served.steps.map(\.isDone), [true, false])
        XCTAssertFalse(served.isComplete)
        XCTAssertNil(served.foodStory)
        XCTAssertEqual(served.food, "在地美食：鼎邊趖")
        XCTAssertEqual(served.clue, "在 3D 地圖跟車，用「車窗」或「駕駛室」視角從前一站搭到這裡，就解鎖美食。")

        let ridden = try card(id, of: shown([record(id, opened: 1, food: 2)]))
        XCTAssertTrue(ridden.isComplete)
        XCTAssertEqual([ridden.stateTitle, ridden.symbolName], ["集滿", "seal.fill"])
        XCTAssertEqual(ridden.steps.map(\.isDone), [true, true])
        XCTAssertNil(ridden.clue)
        XCTAssertNotNil(ridden.foodStory)
    }

    func testAStationWithAnIndoorWalkHasAThirdStep() throws {
        let id = "tw:station:minquan-west-road"
        let ridden = try card(id, of: shown([record(id, opened: 1, food: 2)]))
        XCTAssertFalse(ridden.isComplete)
        XCTAssertEqual(ridden.stateTitle, "美食解鎖")
        XCTAssertEqual(ridden.steps.map(\.title), ["開通", "美食解鎖", "彩色章"])
        XCTAssertEqual(ridden.steps.map(\.isDone), [true, true, false])
        XCTAssertNotNil(ridden.clue)
        XCTAssertTrue(try card(id, of: shown([record(id, opened: 1, food: 2, color: 3)])).isComplete)
    }

    /// The furthest open first, each stage in the catalogue's order.
    func testTheCardsAreSortedByStage() throws {
        let line = try XCTUnwrap(shown([
            record("tw:station:tainan", opened: 1), record("tw:station:banqiao", opened: 1), record("tw:station:kaohsiung", opened: 1, food: 2),
        ]).lines.first)
        XCTAssertEqual(line.cards.map { String($0.id.dropFirst("tw:station:".count)) },
                       ["kaohsiung", "banqiao", "tainan", "keelung", "taipei", "taoyuan", "hsinchu", "changhua", "chiayi"])
    }

    /// A station served moves the line's bar; the badge waits for all.
    func testALinesBadge() throws {
        let stations = Spec.stations.filter { $0.lineGroupID == "tw:line:high-speed" }.map(\.id)
        func line(_ records: [PassportJournalRecord]) throws -> Presenter.Line {
            try XCTUnwrap(shown(records).lines.first { $0.id == "tw:line:high-speed" })
        }
        let half = try line([record(stations[0], opened: 1)])
        XCTAssertEqual([half.served, half.badge?.completed, half.badge?.total], [1, 0, 2])
        XCTAssertEqual(half.fraction, 0.25)
        XCTAssertEqual(half.progress, "開通 1/2 · 集滿 0/2")
        XCTAssertFalse(half.isEarned)
        let whole = try line(stations.map { record($0, opened: 1, food: 2) })
        XCTAssertEqual(whole.fraction, 1)
        XCTAssertTrue(whole.isEarned)
        XCTAssertEqual(whole.progress, "已獲得路線徽章")
    }

    /// A page that went away is kept for who has it, and counts for nobody.
    func testARetiredPageIsShownWithoutAClue() throws {
        let old = PassportStationEntrySpec(
            id: "tw:station:old", stationKey: "舊站", region: .taiwan, lineGroupID: "tw:line:east-coast", hasIndoorWalk: false,
            foodItemID: "tw:food:taro-balls", lifecycle: .retired, titleZH: "舊站", titleEN: "Old", titleJA: "旧駅",
            hintZH: "以前的車站。", hintEN: "A station of the past.", hintJA: "昔の駅です。"
        )
        func page(_ records: [PassportJournalRecord]) -> Presenter {
            Presenter(payload: PassportJournalSavePayload(records: records), region: .taiwan, language: .english, entries: [old])
        }
        XCTAssertEqual(page([]).lines, [])
        let line = try XCTUnwrap(page([record(old.id, opened: 1)]).lines.first)
        XCTAssertNil(line.badge)
        XCTAssertEqual(line.fraction, 0)
        XCTAssertFalse(line.isEarned)
        XCTAssertNil(line.cards.first?.clue)
        XCTAssertEqual(Presenter.regions(of: [old]), [])
    }

    // MARK: The regions

    func testOnlyOpenRegionsAreEverShown() {
        XCTAssertEqual(Presenter.regions, [.taiwan, .hongKong])
        XCTAssertTrue(Set(Presenter.regions).isSubset(of: PassportRegionCode.activeLaunchRegions))
        let all = Spec.stations.map { record($0.id, opened: 1, food: 2, color: 3) }
        for region in PassportRegionCode.allCases where !PassportRegionCode.activeLaunchRegions.contains(region) {
            XCTAssertEqual(shown(all, region).lines, [], region.rawValue)
            XCTAssertNil(region.explorationRegion, region.rawValue)
            XCTAssertEqual(Presenter.firstRegion(home: region), .taiwan)
        }
        for region in PassportRegionCode.activeLaunchRegions {
            XCTAssertNotNil(region.explorationRegion, region.rawValue)
            XCTAssertTrue(shown(all, region).lines.flatMap(\.cards).allSatisfy { $0.id.hasPrefix("\(region.rawValue):") })
        }
    }

    func testEveryLineOfAnOpenRegionHasAName() {
        let open = Set(Spec.stations.filter { PassportRegionCode.activeLaunchRegions.contains($0.region) }.map(\.lineGroupID))
        XCTAssertEqual(Set(Presenter.lineNames.keys), open)
    }

    func testThePlayersOwnRegionComesFirst() {
        XCTAssertNil(Presenter.homeRegion(world: nil, stamps: []))
        XCTAssertEqual(Presenter.homeRegion(world: nil, stamps: [stamp("台北")]), .taiwan)
        let hongKong = GameWorld.newGame(anchor: GeoAnchor(latitudeDegrees: 22.2819, longitudeDegrees: 114.1583))
        XCTAssertEqual(Presenter.homeRegion(world: hongKong, stamps: [stamp("台北")]), .hongKong)
        XCTAssertEqual(Presenter.firstRegion(home: .hongKong), .hongKong)
        XCTAssertEqual(Presenter.firstRegion(home: nil), .taiwan)
        XCTAssertNil(Presenter.elsewhereNote(home: .hongKong, in: .english))
        XCTAssertNil(Presenter.elsewhereNote(home: nil, in: .english))
        // A map with no page yet is told so, and shown the others'.
        XCTAssertEqual(Presenter.firstRegion(home: .kansai), .taiwan)
        XCTAssertNotNil(Presenter.elsewhereNote(home: .kansai, in: .english))
    }

    // MARK: The file

    /// A player from before the districts finds the stations served open.
    func testTheStampsOpenTheirPagesAndAreKept() throws {
        var records = StationStampRecords(file: folder.appendingPathComponent(StationStampRecords.fileName))
        let store = StationPassportJournalStore(beside: records)
        XCTAssertEqual(store.file, folder.appendingPathComponent("station-passport-journal.data"))
        XCTAssertEqual(store.open(adding: records.stamps), .init(payload: PassportJournalSavePayload()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path), "Nothing to keep, no file")

        _ = records.collect(["台北", "台中", "猴硐"].map {
            StationStamps.RealStation(key: $0, chinese: $0, english: nil, system: "tra_sched")
        }, at: day)
        let opened = store.open(adding: records.stamps)
        XCTAssertNil(opened.notice)
        XCTAssertEqual(opened.payload.records.map(\.entryID), ["tw:station:taichung", "tw:station:taipei"])
        XCTAssertEqual(opened.payload.records.map(\.openedAtEpochSec), [1_792_603_800, 1_792_603_800])
        XCTAssertEqual(store.load().payload, opened.payload)
        let written = try Data(contentsOf: store.file)
        XCTAssertEqual(store.open(adding: records.stamps), opened)
        XCTAssertEqual(try Data(contentsOf: store.file), written)

        // A ride written meanwhile stays.
        _ = store.save(PassportJournalSavePayload(records: [record("tw:station:taipei", opened: 1_792_700_000, food: 1_792_700_000)]))
        XCTAssertEqual(store.open(adding: records.stamps).payload.records.last, record("tw:station:taipei", opened: 1_792_603_800, food: 1_792_700_000))
    }

    func testOpeningAwayFromTheMainThreadReadsTheSame() async {
        var records = StationStampRecords(file: folder.appendingPathComponent(StationStampRecords.fileName))
        _ = records.collect([StationStamps.RealStation(key: "台北", chinese: "台北", english: nil, system: "tra_sched")], at: day)
        let opened = await StationPassportJournalStore.open(beside: records)
        XCTAssertEqual(opened.payload.records.map(\.entryID), ["tw:station:taipei"])
    }

    /// A file of a newer version stays as it is; the stamps still show.
    func testANewerFileIsLeftAlone() throws {
        let store = StationPassportJournalStore(file: folder.appendingPathComponent(StationPassportJournalStore.fileName))
        let newer = Data(#"{"schemaVersion":99,"records":[]}"#.utf8)
        try newer.write(to: store.file)
        let opened = store.open(adding: [stamp("台北")])
        XCTAssertEqual(opened.notice, .newerVersion)
        XCTAssertEqual(opened.payload.records.map(\.entryID), ["tw:station:taipei"])
        XCTAssertEqual(try Data(contentsOf: store.file), newer)
    }

    func testADamagedFileIsMovedAsideAndBegunAgain() throws {
        let store = StationPassportJournalStore(file: folder.appendingPathComponent(StationPassportJournalStore.fileName))
        let damaged = Data("not a passport".utf8)
        try damaged.write(to: store.file)
        let opened = store.open(adding: [stamp("台北")])
        XCTAssertEqual(opened.notice, .startedAgain)
        XCTAssertEqual(try Data(contentsOf: store.damagedFile), damaged)
        XCTAssertEqual(store.load().payload, opened.payload)
        XCTAssertNil(store.open(adding: [stamp("台北")]).notice, "Said once")
    }

    func testAFileThatCannotBeReadOrWrittenSaysSo() throws {
        // A folder where the file should be cannot be read as one.
        let store = StationPassportJournalStore(file: folder.appendingPathComponent(StationPassportJournalStore.fileName))
        try FileManager.default.createDirectory(at: store.file, withIntermediateDirectories: true)
        XCTAssertEqual(store.open(adding: [stamp("台北")]).notice, .unreadable)
        // Nor can a file be made inside another.
        let plain = folder.appendingPathComponent("plain")
        try Data().write(to: plain)
        let nowhere = StationPassportJournalStore(file: plain.appendingPathComponent(StationPassportJournalStore.fileName))
        let opened = nowhere.open(adding: [stamp("台北")])
        XCTAssertEqual(opened.notice, .notSaved)
        XCTAssertEqual(opened.payload.records.count, 1)
    }
}
