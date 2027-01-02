import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// The station stamps (decision 348): which real station a served station
/// of the game is, the record kept on the device, and the passport's pages
/// and layout ported from the reference (`Ci` `voyager-passport.js`).
final class StationStampTests: XCTestCase {
    private func temporaryFile() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent(StationStampRecords.fileName)
    }

    // MARK: - The passport (the reference's layout)

    /// The reference's `stampLayout` on the same IDs, run in Node: the
    /// port places every stamp where the website does.
    func testTheLayoutIsTheReferences() {
        let expected: [[Double]] = [
            [74.40876366019279, 41.31811328845766, 28.312918872805312, -0.18426169082522392],
            [37.09359478688901, 58.47825295219762, 30.7598429529462, 7.120918780565262],
            [39.395048116766766, 29.39486142898599, 31.91781249199994, 2.904081951826811],
        ]
        let layout = StationStampPassport.layout(["台北", "板橋", "猴硐"])
        XCTAssertEqual(layout.count, 3)
        for (placement, values) in zip(layout, expected) {
            XCTAssertEqual(placement.x, values[0], accuracy: 1e-9)
            XCTAssertEqual(placement.y, values[1], accuracy: 1e-9)
            XCTAssertEqual(placement.width, values[2], accuracy: 1e-9)
            XCTAssertEqual(placement.angle, values[3], accuracy: 1e-9)
        }
        // A full page of eight shrinks the stamps until they all fit.
        let full = StationStampPassport.layout(["a", "b", "c", "d", "e", "f", "g", "h"])
        XCTAssertEqual(full.count, 8)
        XCTAssertEqual(full[0].x, 74.44284980830287, accuracy: 1e-9)
        XCTAssertEqual(full[7].width, 25.89626036078437, accuracy: 1e-9)
        XCTAssertEqual(full[4].angle, -11.215089269913733, accuracy: 1e-9)
    }

    /// No two stamps of a page overlap, and each lies on the page.
    func testAPageOfStampsDoesNotOverlap() {
        let ids = (1...8).map { "station-\($0)" }
        let layout = StationStampPassport.layout(ids)
        XCTAssertEqual(layout, StationStampPassport.layout(ids), "The same stamps lie in the same places every time")
        for (index, a) in layout.enumerated() {
            XCTAssertGreaterThanOrEqual(a.x - a.halfWidth, 3 - 1e-9)
            XCTAssertLessThanOrEqual(a.x + a.halfWidth, 97 + 1e-9)
            XCTAssertGreaterThanOrEqual(a.y - a.halfHeight, 13 - 1e-9)
            XCTAssertLessThanOrEqual(a.y + a.halfHeight, 88 + 1e-9)
            XCTAssertLessThanOrEqual(abs(a.angle), 14)
            for b in layout[(index + 1)...] {
                XCTAssertTrue(
                    abs(a.x - b.x) > a.halfWidth + b.halfWidth || abs(a.y - b.y) > a.halfHeight + b.halfHeight,
                    "\(a) and \(b) overlap"
                )
            }
        }
        XCTAssertEqual(StationStampPassport.layout([]), [])
    }

    func testThePagesHoldEightStampsEach() {
        let stamps = (0..<19).map { index in
            StationStamp(key: "s\(index)", chinese: "站\(index)", english: nil, system: "tra_sched", earned: Date(timeIntervalSince1970: Double(index)))
        }
        let pages = StationStampPassport.pages(stamps)
        XCTAssertEqual(pages.map(\.count), [8, 8, 3])
        XCTAssertEqual(pages[1].first?.key, "s8")
        XCTAssertEqual(StationStampPassport.pages([]), [])
    }

    /// The date under a stamp, as the reference writes it (`2026.10.22`),
    /// in Taiwan time.
    func testTheDateUnderAStampIsTaiwans() {
        // 2026-10-21 17:30 UTC is 01:30 on the 22nd in Taiwan.
        let date = Date(timeIntervalSince1970: 1_792_603_800)
        XCTAssertEqual(StationStampPassport.dateLabel(date), "2026.10.22")
    }

    // MARK: - Which real station

    func testAServedStationNamedAsARealOneIsItsStamp() throws {
        let railways = try BundledRealData.railways()
        let tra = try BundledRealData.station("臺北", in: "tra_sched")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(tra.anchor))
        let taipei = try BundledRealData.point(tra.coordinate, in: world)
        let real = try world.buildStation(named: "台北車站", at: taipei)
        let numbered = try world.buildStation(named: "車站 2", at: PlanPoint(x: taipei.x + 2_000, y: taipei.y))

        let stations = StationStamps.realStations(of: [real, numbered], in: world, railways: railways)
        XCTAssertEqual(stations.map(\.key), ["台北"], "One stamp for the place, however many systems call it so")
        XCTAssertEqual(stations.first?.system, "tra_sched", "The first system in the site's order")
        XCTAssertEqual(stations.first?.chinese, "臺北")
        XCTAssertEqual(stations.first?.english, "Taipei")
    }

    /// The same name far from the real station is another place; a map
    /// that is not a real one has no real stations.
    func testTheSameNameElsewhereIsNoStamp() throws {
        let railways = try BundledRealData.railways()
        let houtong = try BundledRealData.station("猴硐", in: "tra_sched")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(houtong.anchor))
        let far = try world.buildStation(named: "台北", at: try BundledRealData.point(houtong.coordinate, in: world))
        XCTAssertEqual(StationStamps.realStations(of: [far], in: world, railways: railways), [])

        var blank = GameWorld.newGame()
        let station = try blank.buildStation(named: "猴硐", at: PlanPoint(x: 1_000, y: 1_000))
        XCTAssertEqual(StationStamps.realStations(of: [station], in: blank, railways: railways), [])
    }

    func testTheCollectionCountsEachRealPlaceOnce() throws {
        let railways = try BundledRealData.railways()
        let total = StationStamps.total(in: railways)
        XCTAssertGreaterThan(total, 300, "TRA alone has more than 200 stations")
        XCTAssertLessThan(total, railways.stations.count, "台北 of TRA, THSR and the metro is one stamp")
    }

    func testEachSystemHasItsInk() {
        XCTAssertEqual(StationStampInk(system: "tra_sched"), .navy)
        XCTAssertEqual(StationStampInk(system: "thsr_sched"), .amber)
        XCTAssertEqual(StationStampInk(system: "afr_sched"), .red)
        XCTAssertEqual(StationStampInk(system: "ntdlrt"), .red)
        XCTAssertEqual(StationStampInk(system: "mrt"), .teal)
        XCTAssertEqual(StationStampInk(system: "krtc"), .teal)
    }

    // MARK: - The record

    func testCollectingKeepsEachStampOnceAndWritesTheFile() throws {
        let file = try temporaryFile()
        var records = StationStampRecords(file: file)
        XCTAssertEqual(records.count, 0)
        let day = Date(timeIntervalSince1970: 1_792_603_800)
        let taipei = StationStamps.RealStation(key: "台北", chinese: "臺北", english: "Taipei", system: "tra_sched")
        let houtong = StationStamps.RealStation(key: "猴硐", chinese: "猴硐", english: "Houtong", system: "tra_sched")
        XCTAssertEqual(records.collect([taipei, houtong], at: day).map(\.key), ["台北", "猴硐"])
        XCTAssertEqual(records.collect([taipei], at: day.addingTimeInterval(86_400)), [], "Already in the passport")
        XCTAssertTrue(records.contains("台北"))

        let read = StationStampRecords(file: file)
        XCTAssertEqual(read.stamps.map(\.key), ["台北", "猴硐"])
        XCTAssertEqual(read.stamps.first?.earned, day)
        XCTAssertEqual(read.stamps.first?.name(in: .english), "Taipei")
        XCTAssertEqual(read.stamps.first?.name(in: .traditionalChinese), "臺北")
    }

    /// As the achievements: a stamp collected in another launch is kept,
    /// and a file of a newer version is never written over.
    func testCollectingAddsToWhatTheFileHolds() throws {
        let file = try temporaryFile()
        var first = StationStampRecords(file: file)
        var second = StationStampRecords(file: file)
        let day = Date(timeIntervalSince1970: 1_792_603_800)
        _ = first.collect([StationStamps.RealStation(key: "台北", chinese: "臺北", english: "Taipei", system: "tra_sched")], at: day)
        _ = second.collect([StationStamps.RealStation(key: "左營", chinese: "左營", english: "Zuoying", system: "thsr_sched")], at: day)
        XCTAssertEqual(Set(StationStampRecords(file: file).stamps.map(\.key)), ["台北", "左營"])

        let newer = Data(#"{"version":99,"stamps":[]}"#.utf8)
        try newer.write(to: file)
        var records = StationStampRecords(file: file)
        XCTAssertEqual(records.count, 0)
        _ = records.collect([StationStamps.RealStation(key: "猴硐", chinese: "猴硐", english: nil, system: "tra_sched")], at: day)
        XCTAssertEqual(try Data(contentsOf: file), newer, "A newer app's file is left alone")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.appendingPathExtension("damaged").path))
    }

    /// Decision 2591: a file written by a newer version whose payload fields
    /// changed must stay untouched byte-for-byte, never moved to `.damaged`
    /// and never overwritten with v1.
    func testANewerVersionWithChangedSchemaIsLeftUntouchedAndNotMovedAside() throws {
        let file = try temporaryFile()
        let newer = Data(#"{"version":99,"entries":[{"station":"台北","edition":2}]}"#.utf8)
        try newer.write(to: file)
        var records = StationStampRecords(file: file)
        XCTAssertEqual(records.count, 0)
        let day = Date(timeIntervalSince1970: 1_792_603_800)
        _ = records.collect([StationStamps.RealStation(key: "猴硐", chinese: "猴硐", english: nil, system: "tra_sched")], at: day)
        XCTAssertEqual(try Data(contentsOf: file), newer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.appendingPathExtension("damaged").path))
        XCTAssertEqual(StationStampRecords(file: file).count, 0, "never overwritten with v1")
    }

    func testADamagedFileIsMovedAsideNotLost() throws {
        let file = try temporaryFile()
        let damagedFile = file.appendingPathExtension("damaged")
        let day = Date(timeIntervalSince1970: 1_792_603_800)
        let houtong = StationStamps.RealStation(key: "猴硐", chinese: "猴硐", english: "Houtong", system: "tra_sched")
        for broken in ["not json", #"{"version":1,"stamps":"broken"}"#, #"{"version":0,"stamps":[]}"#] {
            let raw = Data(broken.utf8)
            try? FileManager.default.removeItem(at: damagedFile)
            try raw.write(to: file)
            var records = StationStampRecords(file: file)
            XCTAssertEqual(records.count, 0, broken)
            XCTAssertEqual(records.collect([houtong], at: day).map(\.key), ["猴硐"], broken)
            XCTAssertEqual(try Data(contentsOf: damagedFile), raw, broken)
            XCTAssertEqual(StationStampRecords(file: file).stamps.map(\.key), ["猴硐"], broken)
        }
    }

    func testConcurrentWritesSerializeWithoutLosingStamps() throws {
        let file = try temporaryFile()
        let day = Date(timeIntervalSince1970: 1_792_603_800)
        DispatchQueue.concurrentPerform(iterations: 20) { i in
            var records = StationStampRecords(file: file)
            let station = StationStamps.RealStation(key: "s\(i)", chinese: "站\(i)", english: nil, system: "tra_sched")
            _ = records.collect([station], at: day.addingTimeInterval(Double(i)))
        }
        XCTAssertEqual(StationStampRecords(file: file).count, 20)
    }

    func testTheSummarySaysHowManyOfHowMany() {
        XCTAssertEqual(StationStampPassport.summary(count: 3, total: 412, in: .traditionalChinese), "車站紀念章 3/412")
        XCTAssertEqual(StationStampPassport.summary(count: 3, total: nil, in: .english), "Station stamps 3")
    }

    // MARK: - Decision 353: the map, the station panel, the counties

    private static let bundledPlaces: PlaceNames? = {
        let url = BundledRealData.directory
            .deletingLastPathComponent()
            .appendingPathComponent("RealWorld/taiwan_place_names.json")
        return (try? Data(contentsOf: url)).flatMap { try? PlaceNames(data: $0) }
    }()

    /// A game on the real map round 台北 with a station named after it and
    /// one numbered, and the real railways read.
    @MainActor
    private func taipeiGame() throws -> (session: GameSession, real: Station, numbered: Station) {
        let tra = try BundledRealData.station("臺北", in: "tra_sched")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(tra.anchor))
        let taipei = try BundledRealData.point(tra.coordinate, in: world)
        let real = try world.buildStation(named: "台北車站", at: taipei)
        let numbered = try world.buildStation(named: "車站 2", at: PlanPoint(x: taipei.x + 2_000, y: taipei.y))
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        return (session, real, numbered)
    }

    /// A new stamp lands over the game's station that is it; at most four
    /// a pulse, though the status line names them all.
    @MainActor
    func testANewStampLandsOverItsStation() throws {
        let (session, real, _) = try taipeiGame()
        let railways = try XCTUnwrap(session.railways)
        let found = StationStamps.realStations(of: [real], in: session.world, railways: railways)
        XCTAssertEqual(found.map(\.station), [real.id], "A real station says which of the game's it is")

        let day = Date(timeIntervalSince1970: 1_792_603_800)
        let stamp = StationStamp(key: "台北", chinese: "臺北", english: "Taipei", system: "tra_sched", earned: day)
        XCTAssertNil(session.stationStampPulse)
        session.noteStationStamps([stamp], at: found)
        let pulse = try XCTUnwrap(session.stationStampPulse)
        XCTAssertEqual(pulse.marks.map(\.station), [real.id])
        XCTAssertEqual(pulse.marks.first?.location, real.point)
        XCTAssertEqual(pulse.marks.first?.stamp, stamp)
        XCTAssertEqual(session.message?.text, "收集到紀念章：臺北")
        XCTAssertEqual(session.collectedStamps["台北"], day)

        // More than four: four land, the status line counts all.
        let many = (0..<6).map { StationStamp(key: "s\($0)", chinese: "站\($0)", english: nil, system: "tra_sched", earned: day) }
        let places = many.map { StationStamps.RealStation(key: $0.key, chinese: $0.chinese, english: nil, system: "tra_sched", station: real.id) }
        session.noteStationStamps(many, at: places)
        XCTAssertEqual(session.stationStampPulse?.marks.count, StationStampPulse.maximum)
        XCTAssertEqual(session.stationStampPulse?.serial, pulse.serial + 1)
        XCTAssertEqual(session.message?.text, "收集到紀念章：站0等 6 站")

        // A stamp with no station of the game (as before decision 353)
        // lands nowhere.
        session.noteStationStamps([stamp])
        XCTAssertEqual(session.stationStampPulse?.serial, pulse.serial + 1)
    }

    /// The station panel says whether a real station's stamp is in the
    /// passport; a station that is no real one says nothing.
    @MainActor
    func testTheStationPanelSaysWhetherItsStampIsCollected() throws {
        let (session, real, numbered) = try taipeiGame()
        XCTAssertEqual(session.stationStampStatus(of: real.id), .notYet)
        XCTAssertNil(session.stationStampStatus(of: numbered.id))
        XCTAssertEqual(
            StationStampStatus.notYet.text(in: .traditionalChinese),
            "紀念章：還沒收集。列車在這裡載客，第二天就蓋上。"
        )

        let day = Date(timeIntervalSince1970: 1_792_603_800)
        session.collectedStamps = ["台北": day]
        XCTAssertEqual(session.stationStampStatus(of: real.id), .collected(day))
        XCTAssertEqual(StationStampStatus.collected(day).text(in: .traditionalChinese), "紀念章：2026.10.22 已收集")
        XCTAssertEqual(StationStampStatus.collected(day).text(in: .english), "Station stamp: collected 2026.10.22")

        session.railways = nil
        XCTAssertNil(session.stationStampStatus(of: real.id), "Not known before the real railways are read")
    }

    /// The demo collects no stamps (``GameLauncher/checkStationStamps(of:at:)``),
    /// so its station panel promises none (review F, #1034).
    @MainActor
    func testTheDemoPromisesNoStamp() throws {
        let (session, real, _) = try taipeiGame()
        XCTAssertEqual(session.stationStampStatus(of: real.id), .notYet)
        session.news.isDemo = true
        XCTAssertNil(session.stationStampStatus(of: real.id))
    }

    /// The launcher's record gives the game when each stamp was collected.
    func testTheRecordsGiveEachStampsDate() throws {
        var records = StationStampRecords(file: try temporaryFile())
        let day = Date(timeIntervalSince1970: 1_792_603_800)
        _ = records.collect([StationStamps.RealStation(key: "猴硐", chinese: "猴硐", english: "Houtong", system: "tra_sched")], at: day)
        XCTAssertEqual(records.dates, ["猴硐": day])
    }

    /// The passport by county or city: every real place in one, 臺北 in
    /// Taipei City and 猴硐 in New Taipei City, in the government's order.
    func testTheStampsGroupByCounty() throws {
        let railways = try BundledRealData.railways()
        let places = try XCTUnwrap(Self.bundledPlaces, "The app's place names file reads")
        let counties = StationStampCounties.counties(of: railways, in: places)
        XCTAssertEqual(counties["台北"], "臺北市")
        XCTAssertEqual(counties["猴硐"], "新北市")
        XCTAssertEqual(counties["左營"], "高雄市")
        XCTAssertGreaterThan(counties.count, StationStamps.total(in: railways) * 95 / 100, "Nearly every real place lies in a county")
        // Decision 712: Hong Kong's stations are a group of their own,
        // after Taiwan's counties, under the city's name.
        XCTAssertEqual(counties["迪士尼"], "香港")
        let empty = StationStampCounties.groups(of: [], counties: counties)
        XCTAssertEqual(empty.last?.county, "香港")
        XCTAssertEqual(empty.last?.name(in: .english), "Hong Kong")
        XCTAssertGreaterThan(empty.last?.total ?? 0, 80)

        let day = Date(timeIntervalSince1970: 1_792_603_800)
        let stamps = [
            StationStamp(key: "猴硐", chinese: "猴硐", english: "Houtong", system: "tra_sched", earned: day),
            StationStamp(key: "台北", chinese: "臺北", english: "Taipei", system: "tra_sched", earned: day),
            StationStamp(key: "gone", chinese: "舊站", english: nil, system: "tra_sched", earned: day),
        ]
        let groups = StationStampCounties.groups(of: stamps, counties: counties)
        XCTAssertEqual(Array(groups.prefix(2).map(\.county)), ["臺北市", "新北市"])
        XCTAssertEqual(groups.first?.collected.map(\.key), ["台北"])
        XCTAssertEqual(groups.dropLast().reduce(0) { $0 + $1.total }, counties.count)
        XCTAssertTrue(groups.dropLast().allSatisfy { $0.total > 0 }, "No county without a real station")
        XCTAssertEqual(groups.last?.collected.map(\.key), ["gone"], "A stamp no county holds is listed last")

        let taipei = try XCTUnwrap(groups.first)
        XCTAssertEqual(taipei.title(in: .traditionalChinese), "臺北市 1/\(taipei.total)")
        XCTAssertEqual(taipei.title(in: .english), "Taipei City 1/\(taipei.total)")
        XCTAssertEqual(groups.last?.title(in: .traditionalChinese), "其他 1")
        XCTAssertEqual(StationStampCounties.names.count, 22)
        XCTAssertEqual(Set(StationStampCounties.names.map(\.chinese)), Set(ModeShiftCounties.shares.keys))
    }

    func testThePassportSortsByDateOrCountyOrDistrict() {
        XCTAssertEqual(StationStampPassport.Arrangement.allCases, [.date, .county, .districts, .passport])
        XCTAssertEqual(StationStampPassport.Arrangement.date.title(in: .traditionalChinese), "依時間")
        XCTAssertEqual(StationStampPassport.Arrangement.county.title(in: .english), "By county")
        XCTAssertEqual(DisplayLanguage.allCases.map { StationStampPassport.Arrangement.districts.title(in: $0) }, ["Local food", "街區美食", "沿線グルメ"])
        XCTAssertEqual(DisplayLanguage.allCases.map { StationStampPassport.Arrangement.passport.title(in: $0) }, ["Passport", "鐵道護照", "パスポート"])
        // Decision 2261: with no stamp it opens at what there is to collect.
        XCTAssertEqual(StationStampPassport.Arrangement.first(stamps: 0), .districts)
        XCTAssertEqual(StationStampPassport.Arrangement.first(stamps: 1), .date)
    }

    /// Decision 2304: the links say the food is there, the switch how many
    /// districts are open, and the page points at them until they are seen.
    func testThePassportSaysWhereTheLocalFoodIs() {
        typealias Passport = StationStampPassport
        XCTAssertEqual(DisplayLanguage.allCases.map { Passport.entryTitle(in: $0) },
                       ["Station passport and local food", "車站護照與街區美食", "駅スタンプ帳と沿線グルメ"])
        XCTAssertEqual(Passport.entryDetail(count: 0, in: .traditionalChinese), "還沒有紀念章 · 查看沿線美食")
        XCTAssertEqual(Passport.entryDetail(count: 12, in: .traditionalChinese), "已收集 12 枚紀念章 · 查看沿線美食")
        XCTAssertEqual(Passport.entryDetail(count: 1, in: .english), "1 stamp · See the food along the lines")
        XCTAssertEqual(Passport.entryDetail(count: 12, in: .japanese), "スタンプ12個 · 沿線グルメを見る")

        let opened = StationDistrictJournalPresenter.Opened(served: 3, total: 29)
        XCTAssertEqual(Passport.Arrangement.districts.title(opened: opened, in: .traditionalChinese), "街區美食 3/29")
        XCTAssertEqual(Passport.Arrangement.districts.title(opened: nil, in: .traditionalChinese), "街區美食")
        XCTAssertEqual(Passport.Arrangement.date.title(opened: opened, in: .traditionalChinese), "依時間")

        XCTAssertTrue(Passport.pointsAtDistricts(seen: false, stamps: 1, showing: .date))
        XCTAssertTrue(Passport.pointsAtDistricts(seen: false, stamps: 1, showing: .county))
        XCTAssertFalse(Passport.pointsAtDistricts(seen: false, stamps: 1, showing: .districts))
        XCTAssertFalse(Passport.pointsAtDistricts(seen: true, stamps: 1, showing: .date), "gone once they are seen")
        XCTAssertFalse(Passport.pointsAtDistricts(seen: false, stamps: 0, showing: .date), "a new player's passport opens there")
    }

    // MARK: - Decision 2261: a ride to a real station

    /// A whole ride to the game's station that is 台北 opens its food; one to
    /// a station that is no real one, or half a ride, nothing.
    @MainActor
    func testARideToARealStationUnlocksItsFood() throws {
        let (session, real, numbered) = try taipeiGame()
        let railways = try XCTUnwrap(session.railways)
        func ride(from start: Station, to end: Station, view: Map3DFollow.View) throws -> PassportRideLegTracker.Arrival {
            var tracker = PassportRideLegTracker()
            let train = TrainID(rawValue: 1)
            let far = PlanPoint(x: end.point.x + 64 * 900, y: end.point.y)
            _ = tracker.observe(.init(train: train, view: view, stop: .init(station: start.id, point: far, doorsOpened: true), atEpochSec: 100))
            _ = tracker.observe(.init(train: train, view: view, stop: nil, atEpochSec: 130))
            return try XCTUnwrap(tracker.observe(.init(train: train, view: view, stop: .init(station: end.id, point: end.point, doorsOpened: true), atEpochSec: 190)))
        }
        let empty = PassportJournalSavePayload()
        let whole = PassportRideLegTracker.record(try ride(from: numbered, to: real, view: .window), in: session.world, railways: railways, to: empty)
        XCTAssertEqual(whole.records, [PassportJournalRecord(entryID: "tw:station:taipei", openedAtEpochSec: 190, foodAtEpochSec: 190, colorAtEpochSec: nil)])
        let outside = PassportRideLegTracker.record(try ride(from: numbered, to: real, view: .side), in: session.world, railways: railways, to: empty)
        XCTAssertEqual(outside, empty)
        let nowhere = PassportRideLegTracker.record(try ride(from: real, to: numbered, view: .cab), in: session.world, railways: railways, to: empty)
        XCTAssertEqual(nowhere, empty)
    }

    /// A game with a line from a station 1 km west to the one that is 台北,
    /// its train followed on the 3D map.
    @MainActor
    private func rideToTaipei(isDemo: Bool = false) throws -> (session: GameSession, taipei: StationID, train: TrainID) {
        let tra = try BundledRealData.station("臺北", in: "tra_sched")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(tra.anchor))
        let point = try BundledRealData.point(tra.coordinate, in: world)
        let x = point.x, y = point.y
        let nodes = try [x - 70_144, x - 66_048, x - 2_048, x + 2_048].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
        let first = try world.buildTrackEdge(from: nodes[0], to: nodes[1])
        _ = try world.buildTrackEdge(from: nodes[1], to: nodes[2])
        let last = try world.buildTrackEdge(from: nodes[2], to: nodes[3])
        let start = try world.buildStation(named: "車站 1", at: PlanPoint(x: x - 68_096, y: y + 512)).id
        try world.addTrackPlatform(start, on: first, from: 0, to: 4_096)
        let taipei = try world.buildStation(named: "台北車站", at: PlanPoint(x: x, y: y + 512)).id
        try world.addTrackPlatform(taipei, on: last, from: 0, to: 4_096)
        let line = try world.createLine(named: "Main", stops: [start, taipei]).id
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let train = try world.purchaseTrain(named: "T").id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: first, direction: .forward), offset: 4_096))
        try world.setTrainMovementRate(train, to: 1_024)
        try world.assignTrain(train, to: line)
        world.setSpeed(.x10)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        session.news.isDemo = isDemo
        session.followTrain(train)
        return (session, taipei, train)
    }

    /// What the 3D map does (``PassportRideRecorder``): the followed train
    /// runs to 台北, and the passport's file holds its food, once; seen from
    /// outside, in the idle mode or in the demo there is no file.
    @MainActor
    func testRidingInThe3DMapUnlocksTheFoodInThePassportsFile() throws {
        /// What the recorder says as the train runs until it has left 台北.
        func ride(_ view: Map3DFollow.View?, isDemo: Bool = false) throws -> (saved: [StationPassportJournalStore.SaveStatus], store: StationPassportJournalStore) {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ride-\(UUID().uuidString)")
            addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
            let records = StationStampRecords(file: folder.appendingPathComponent(StationStampRecords.fileName))
            let (session, taipei, train) = try rideToTaipei(isDemo: isDemo)
            let recorder = PassportRideRecorder()
            var saved: [StationPassportJournalStore.SaveStatus] = []
            var arrived = false
            for tick in 0..<30_000 {
                try session.world.advance(ticks: 1)
                if let status = recorder.observe(session, view: view, beside: records, at: Date(timeIntervalSince1970: Double(1_000 + tick / 10))) {
                    saved.append(status)
                }
                let running = try XCTUnwrap(session.world.train(id: train))
                if case .waitingAtStop(let index, _)? = running.execution {
                    if running.timetable[index].station == taipei { arrived = true }
                } else if arrived {
                    return (saved, StationPassportJournalStore(beside: records))
                }
            }
            XCTFail("The train runs to 台北 and leaves")
            return (saved, StationPassportJournalStore(beside: records))
        }
        for view in [Map3DFollow.View.window, .cab] {
            let (saved, store) = try ride(view)
            XCTAssertEqual(saved, [.written], view.rawValue)
            let records = store.load().payload.records
            XCTAssertEqual(records.map(\.entryID), ["tw:station:taipei"])
            XCTAssertNotNil(records.first?.foodAtEpochSec)
            // The passport's card, as it opens next.
            let shown = StationDistrictJournalPresenter(payload: store.open(adding: []).payload, region: .taiwan, language: .traditionalChinese)
            let card = try XCTUnwrap(shown.lines.flatMap(\.cards).first { $0.id == "tw:station:taipei" })
            XCTAssertNotNil(card.foodStory, "The food is open")
        }
        for (view, isDemo) in [(Map3DFollow.View.side, false), (nil, false), (.window, true)] {
            let (saved, store) = try ride(view, isDemo: isDemo)
            XCTAssertEqual(saved, [])
            XCTAssertEqual(store.load().status, .missing)
        }
    }

    /// The 3D map gives the recorder the view the player chose, not the look
    /// from beside at a run driven by hand that has just stopped.
    func testThe3DMapWatchesTheRide() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DPreviewScreen.swift")
        let screen = try String(contentsOf: file, encoding: .utf8)
        for wired in [
            "Map3DPassportRideWatch(session: session, stamps: launcher?.stationStamps, view: passportRideView)",
            "ambientScreen?.ambient == nil ? photoMode.followView ?? followView : nil",
            "Moment(now: session.map3DWorld.clock.now, train: session.followedTrainID, view: view)",
            "rides.observe(session, view: view, beside: stamps)",
        ] {
            XCTAssertTrue(screen.contains(wired), wired)
        }
    }
}
