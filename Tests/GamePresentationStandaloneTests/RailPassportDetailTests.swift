import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2339: a stamp's page and a postcard's (``RailPassportPresenter``).
final class RailPassportDetailTests: XCTestCase {
    private typealias Presenter = RailPassportPresenter
    private let north = "tw:city:north"

    /// Every stamp just unlocked, and every postcard taken.
    private let all = RailPassportProgress(
        stations: Dictionary(uniqueKeysWithValues: RailPassportStampCatalogue.stamps.map { stamp in
            (stamp.id, Set((0..<stamp.requiredStationStops).map { "S\($0)" }))
        }),
        postcards: Set(PostcardCatalogue.spots.map(\.id))
    )
    /// The same as the Android tests' own.
    private let some = RailPassportProgress(
        stations: ["tw:city:north": ["台北", "板橋", "松山", "基隆"], "tw:city:east": ["花蓮"], "fi-rovaniemi:city:rovaniemi": ["Rovaniemi"],
                   "jp-kansai:city:osaka": Set((10..<25).map { "S\($0)" })],
        postcards: ["taipei-101", "tw-miramar-wheel", "kansai-kobe-port-tower"]
    )

    private func words(_ page: Presenter.StampDetail) -> [String] {
        [page.id, page.stamp.name, page.stamp.emblemLabel ?? "", page.stamp.state, page.region, page.percent, page.hintTitle, page.hint, page.rewardTitle,
         page.reward, page.stationsTitle, page.stationsLine, page.stations ?? "-", page.postcards.title, page.postcards.figure]
            + page.goals.flatMap { [$0.id.rawValue, $0.title, $0.figure, "\($0.isDone)"] } + page.spots.flatMap { [$0.id, $0.title, $0.state] }
    }

    private func words(_ page: Presenter.PostcardDetail) -> [String] {
        [page.id, page.postcard.title, page.postcard.tip, page.region, page.stamp.id, page.stamp.state, page.badge, page.guideTitle, page.tipTitle,
         page.shareLabel, page.shareText] + page.guide.flatMap { [$0.id.rawValue, $0.title, $0.value] }
    }

    func testEveryStampHasAPageBeforeAndAfterItIsUnlocked() throws {
        XCTAssertEqual(RailPassportStampCatalogue.stamps.count, 15)
        for language in DisplayLanguage.allCases {
            for stamp in RailPassportStampCatalogue.stamps {
                let new = try XCTUnwrap(Presenter.stampDetail(stamp.id, in: .init(), language: language))
                XCTAssertEqual([new.id, new.percent, new.hint], [stamp.id, "0%", stamp.unlockHint.text(in: language)])
                XCTAssertFalse(new.stamp.isUnlocked)
                XCTAssertNotNil(new.stamp.emblem)
                XCTAssertNil(new.stations)
                XCTAssertEqual(new.goals.map(\.id), stamp.requiredPostcards > 0 ? [.stations, .postcards] : [.stations])
                XCTAssertTrue(new.goals.allSatisfy { $0.done == 0 && !$0.isDone })
                XCTAssertEqual(new.spots.map(\.id), PostcardCatalogue.spots(stampID: stamp.id).map(\.id))
                XCTAssertEqual(new.postcards.done, 0)

                let done = try XCTUnwrap(Presenter.stampDetail(stamp.id, in: all, language: language))
                XCTAssertTrue(done.stamp.isUnlocked)
                XCTAssertEqual(done.percent, "100%")
                XCTAssertTrue(done.goals.allSatisfy(\.isDone))
                XCTAssertEqual(done.postcards.done, done.postcards.total)
                XCTAssertTrue(done.spots.allSatisfy(\.isCollected))
                XCTAssertNotNil(done.stations)
                for word in words(new) + words(done) { XCTAssertFalse(word.allSatisfy(\.isWhitespace), "\(stamp.id) in \(language)") }
            }
            let pages = RailPassportStampCatalogue.stamps.compactMap { Presenter.stampDetail($0.id, in: .init(), language: language) }
            XCTAssertEqual(pages.map(\.postcards.total).reduce(0, +), 49, "each postcard on one stamp's page")
        }
        XCTAssertNil(Presenter.stampDetail("tw:city:nowhere", in: all, language: .english))
    }

    func testAStampsPageSaysWhatIsStillToDo() throws {
        func page(_ stations: Set<String>, _ postcards: Set<String> = [], _ language: DisplayLanguage = .traditionalChinese) throws -> Presenter.StampDetail {
            try XCTUnwrap(Presenter.stampDetail(north, in: .init(stations: [north: stations], postcards: postcards), language: language))
        }
        XCTAssertEqual(try page([]).stationsLine, "還沒有，需要停靠 3 座。這一帶的實際車站都算。")
        let partly = try page(["松山", "台北"])
        XCTAssertEqual([partly.percent, partly.stationsLine, partly.stations], ["50%", "已停靠 2 座，還差 1 座。這一帶的實際車站都算。", "台北、松山"])
        XCTAssertEqual(partly.goals.map(\.figure), ["2 / 3", "0 / 1"])
        // Stations enough, and still a postcard to take.
        let nearly = try page(["松山", "台北", "板橋", "基隆"])
        XCTAssertEqual([nearly.percent, nearly.stationsLine], ["75%", "已停靠 4 座，車站達標了。"])
        XCTAssertEqual(nearly.goals.map(\.isDone), [true, false])
        XCTAssertFalse(nearly.stamp.isUnlocked)
        // More postcards than it asks for: all of the city's are counted, no goal goes past its end.
        let done = try page(["松山", "台北", "板橋"], ["taipei-101", "tw-miramar-wheel", "fukuoka-tower"])
        XCTAssertEqual([done.goals[1].figure, done.postcards.figure, done.percent], ["1 / 1", "2 / 5", "100%"])
        // Rounded down: a third is 33%.
        XCTAssertEqual(Presenter.stampDetail("tw:city:east", in: some, language: .english)?.percent, "33%")
        // East Taiwan has no postcards.
        XCTAssertEqual(Presenter.stampDetail("tw:city:east", in: some, language: .english)?.spots, [])
    }

    func testManyStationsAreNamedOnlySoFar() throws {
        func stations(_ count: Int, _ language: DisplayLanguage) throws -> String? {
            let names = Set((10..<10 + count).map { "S\($0)" })
            return try XCTUnwrap(Presenter.stampDetail(north, in: .init(stations: [north: names]), language: language)).stations
        }
        let twelve = (10..<22).map { "S\($0)" }
        XCTAssertEqual(try stations(12, .english), twelve.joined(separator: ", "))
        XCTAssertEqual(try stations(13, .english), twelve.joined(separator: ", ") + " and 1 more")
        XCTAssertEqual(try stations(15, .traditionalChinese), twelve.joined(separator: "、") + "，還有 3 座")
        XCTAssertEqual(try stations(15, .japanese), twelve.joined(separator: "、") + "、ほか3駅")
    }

    func testStationsAreSaidInThePlayersLanguage() throws {
        let progress = RailPassportProgress(stations: [north: ["台北", "板橋"]])
        let page = try XCTUnwrap(Presenter.stampDetail(north, in: progress, language: .english) { ["台北": "Taipei"][$0] })
        XCTAssertEqual(page.stations, "Taipei, 板橋", "a name nobody gives stays as the passport has it")
        XCTAssertEqual(Presenter.stationNames(stampID: north, in: progress, railways: nil, language: .english), [:])
        let folder = Self.root.appendingPathComponent("RailwayGameApp/Resources/RealRailways")
        func data(_ name: String) throws -> Data { try Data(contentsOf: folder.appendingPathComponent(name)) }
        let railways = try RealRailways(lines: data("track_lines.geojson"), stations: data("track_stations.geojson"), names: data("station_names.json"))
        let names = Presenter.stationNames(stampID: north, in: progress, railways: railways, language: .english)
        XCTAssertEqual(Set(names.keys), ["台北", "板橋"])
        XCTAssertEqual(names["板橋"], "Banqiao")
        XCTAssertTrue(names.values.allSatisfy { $0.unicodeScalars.allSatisfy(\.isASCII) })
        // A station of that name in another city is not this one's.
        XCTAssertEqual(Presenter.stationNames(stampID: "tw:city:south", in: .init(stations: ["tw:city:south": ["板橋"]]), railways: railways, language: .english), [:])
    }

    func testEveryPostcardHasACard() throws {
        XCTAssertEqual(PostcardCatalogue.spots.count, 49)
        for language in DisplayLanguage.allCases {
            for spot in PostcardCatalogue.spots {
                let new = try XCTUnwrap(Presenter.postcardDetail(spot.id, in: .init(), language: language))
                let taken = try XCTUnwrap(Presenter.postcardDetail(spot.id, in: all, language: language))
                XCTAssertEqual([new.id, new.postcard.title, new.postcard.tip], [spot.id, spot.title.text(in: language), spot.tip.text(in: language)])
                XCTAssertEqual(new.stamp.id, spot.stampID)
                XCTAssertEqual(new.region, Presenter.title(of: spot.region, in: language))
                XCTAssertEqual([new.postcard.isCollected, taken.postcard.isCollected], [false, true])
                XCTAssertEqual([new.stamp.isUnlocked, taken.stamp.isUnlocked], [false, true])
                XCTAssertNotEqual(new.badge, taken.badge)
                // The advice is the catalogue's own.
                XCTAssertEqual(new.guide.map(\.id), Presenter.PostcardDetail.Advice.Kind.allCases)
                XCTAssertEqual(new.guide.map(\.value), ["\(spot.recommendedLens.focalLength) mm", new.postcard.vantage,
                                                        Presenter.hour(spot.recommendedTimeOfDay, in: language), spot.recommendedEV.text])
                for card in [new, taken] {
                    XCTAssertEqual(card.shareText.split(separator: "\n", omittingEmptySubsequences: false).count, 4)
                    XCTAssertTrue(card.shareText.contains(card.postcard.title) && card.shareText.contains(card.stamp.name))
                    for word in words(card) { XCTAssertFalse(word.allSatisfy(\.isWhitespace), "\(spot.id) in \(language)") }
                }
            }
        }
        XCTAssertNil(Presenter.postcardDetail("nowhere", in: all, language: .english))
    }

    func testAPostcardIsSentAsAFewLines() throws {
        func text(_ progress: RailPassportProgress) throws -> [String] {
            let card = try XCTUnwrap(Presenter.postcardDetail("taipei-101", in: progress, language: .traditionalChinese))
            return [card.badge, card.shareText]
        }
        let rest = "\n台灣鐵道 · 北台灣・河口\n50 mm · 黃昏 · -1.0 EV\n自由鏡頭退到約 1.8 公里，用 50 mm 拍全塔"
        XCTAssertEqual(try text(.init()), ["待拍攝", "下一張想拍的明信片：信義區的竹節高塔" + rest])
        XCTAssertEqual(try text(all), ["已收集", "收集到明信片：信義區的竹節高塔" + rest])
    }

    /// Every word of both kinds of page. Android's `RailPassportDetailTest`
    /// has the same three numbers: change both.
    func testEveryWordIsAndroidsToo() {
        func fnv1a64(_ text: String) -> String {
            String(text.utf8.reduce(14_695_981_039_346_656_037 as UInt64) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }, radix: 16)
        }
        let hashes = DisplayLanguage.allCases.map { language in
            let pages = [RailPassportProgress(), some, all].flatMap { progress in
                RailPassportStampCatalogue.stamps.compactMap { Presenter.stampDetail($0.id, in: progress, language: language) }.flatMap(words)
                    + PostcardCatalogue.spots.compactMap { Presenter.postcardDetail($0.id, in: progress, language: language) }.flatMap(words)
            }
            return fnv1a64((pages + [Presenter.stampPageTitle(in: language), Presenter.postcardPageTitle(in: language),
                                     Presenter.stampHint(in: language), Presenter.postcardHint(in: language)]).joined(separator: "\n"))
        }
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: zip(DisplayLanguage.allCases, hashes)),
                       [.english: "7704eb0e54f32883", .traditionalChinese: "856ade3156e32151", .japanese: "40ae73de24867ef6"])
    }

    /// The app's target does not build on Linux: its view is read as text.
    func testTheRowsOpenThePages() throws {
        let view = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/RailPassportView.swift"), encoding: .utf8)
        for line in [
            ".sheet(item: $detail)", "Button { detail = .stamp(stamp.id) }", "Button { detail = .postcard(postcard.id) }",
            "RailPassportPresenter.stampHint(in: language)", "RailPassportPresenter.postcardHint(in: language)", "ShareLink(item: detail.shareText)",
            "Canvas { @Sendable context, size in",
        ] { XCTAssertTrue(view.contains(line), line) }
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}
