import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2322: ``RailPassportPresenter``.
final class RailPassportPresenterTests: XCTestCase {
    private typealias Presenter = RailPassportPresenter
    private typealias Step = RailPassportPhotoEvaluator.Step

    func testAnEmptyPassportShowsAllThereIs() {
        for language in DisplayLanguage.allCases {
            let page = Presenter(progress: .init(), language: language)
            XCTAssertEqual([page.percent, page.postcards.figure, page.stamps.figure], ["0%", "0 / 49", "0 / 15"])
            XCTAssertEqual(page.share, 0)
            XCTAssertEqual(page.regions.map(\.stamps.count), [4, 2, 5, 3, 1])
            XCTAssertEqual(page.regions.map(\.postcards.count), [10, 10, 10, 10, 9])
            XCTAssertTrue(page.regions.allSatisfy { !$0.title.isEmpty && $0.figure.hasPrefix("0/") })
            XCTAssertTrue(page.regions.flatMap(\.stamps).allSatisfy { !$0.isUnlocked && $0.share == 0 && !$0.detail.isEmpty })
            XCTAssertTrue(page.regions.flatMap(\.postcards).allSatisfy { !$0.isCollected && !$0.tip.isEmpty && $0.settings.contains("mm") })
        }
        XCTAssertEqual(Set(Presenter(progress: .init(), language: .english).regions.flatMap(\.stamps).map(\.frame)), Set(StationPassportFrame.allCases),
                       "all five frames are used")
    }

    func testThePageOpensAtThePlayersRegion() throws {
        func stamp(_ system: String) -> StationStamp { .init(key: "a", chinese: "a", english: nil, system: system, earned: Date(timeIntervalSince1970: 0)) }
        XCTAssertEqual(Presenter.homeRegion(world: nil, stamps: []), .taiwan)
        XCTAssertEqual(Presenter.homeRegion(world: nil, stamps: [stamp("hkmtr")]), .hongKong)
        XCTAssertEqual(Presenter.homeRegion(world: try makeWorld(), stamps: []), .taiwan)
        XCTAssertEqual(Set(StationPassportRegion.allCases.map(Presenter.symbol)).count, 5)
    }

    func testAStampSaysHowFarItIsThenWhatItGave() throws {
        func north(_ progress: RailPassportProgress) throws -> Presenter.Stamp {
            try XCTUnwrap(Presenter(progress: progress, language: .traditionalChinese).regions[0].stamps.first)
        }
        let partly = try north(.init(stations: ["tw:city:north": ["台北", "板橋"]]))
        XCTAssertEqual(partly.counts, ["車站 2/3", "明信片 0/1"])
        XCTAssertEqual(partly.share, 0.5)
        XCTAssertEqual(partly.detail, "在北台灣讓載客列車停靠 3 座車站，再在打卡點拍 1 張")
        XCTAssertEqual(partly.state, "未解鎖")
        let done = try north(.init(stations: ["tw:city:north": ["台北", "板橋", "松山", "基隆"]], postcards: ["taipei-101", "tw-miramar-wheel"]))
        XCTAssertEqual(done.counts, ["車站 3/3", "明信片 1/1"], "no more than it asks for")
        XCTAssertEqual(done.share, 1)
        XCTAssertTrue(done.isUnlocked)
        XCTAssertEqual(done.detail, "北台灣章轉成彩色，護照封面加一道河口金線")
        // East Taiwan asks for no postcard, and says none.
        XCTAssertEqual(Presenter(progress: .init(), language: .japanese).regions[0].stamps.last?.counts, ["駅 0/3"])
    }

    func testAPostcardSaysHowToTakeIt() throws {
        let page = Presenter(progress: .init(postcards: ["taipei-101"]), language: .traditionalChinese)
        let tower = try XCTUnwrap(page.regions[0].postcards.first)
        XCTAssertEqual([tower.title, tower.state, tower.vantage, tower.settings], ["信義區的竹節高塔", "已收集", "自由鏡頭", "50 mm · 黃昏 · -1.0 EV"])
        XCTAssertEqual(page.postcards.figure, "1 / 49")
        XCTAssertEqual(page.percent, "1%")
        let spot = try XCTUnwrap(PostcardCatalogue.spot(landmarkID: "taipei-101"))
        XCTAssertEqual(DisplayLanguage.allCases.map { Presenter.apply(spot, in: $0) }, ["Use 50 mm, -1.0 EV", "套用 50 mm、-1.0 EV", "50 mm・-1.0 EV にする"])
    }

    func testEveryStepIsSaidInEachLanguage() throws {
        let spot = try XCTUnwrap(PostcardCatalogue.spots.first)
        let steps: [Step] = [
            .ready, .underground, .tooFar(300), .tooSmall, .cutOff, .turn(.left, degrees: 45), .turn(.right, degrees: 45), .tiltUp, .tiltDown,
            .lookFromLower, .blocked(.left, degrees: 10), .blocked(.right, degrees: 10), .blocked(nil, degrees: 0),
        ]
        for language in DisplayLanguage.allCases {
            let lines = steps.map { Presenter.text(of: .init(spot: spot, isCollected: false, step: $0, isOnTrain: false), in: language) }
            XCTAssertEqual(Set(lines).count, steps.count, "each its own")
            // One line of the capsule on the narrowest phone.
            for line in lines { XCTAssertLessThanOrEqual(line.count, language == .english ? 44 : 22, line) }
        }
        XCTAssertTrue(steps.allSatisfy { !Presenter.symbol(of: $0).isEmpty })
        XCTAssertEqual(Presenter.text(of: .init(spot: spot, isCollected: false, step: .turn(.right, degrees: 45), isOnTrain: false), in: .traditionalChinese), "往右轉 45°")
        // From a train there is no going nearer or round.
        for step: Step in [.tooFar(300), .blocked(nil, degrees: 0)] {
            XCTAssertNotEqual(Presenter.text(of: .init(spot: spot, isCollected: false, step: step, isOnTrain: true), in: .traditionalChinese),
                              Presenter.text(of: .init(spot: spot, isCollected: false, step: step, isOnTrain: false), in: .traditionalChinese))
        }
    }

    func testWhatAPictureAddedIsSaid() {
        func text(_ events: [RailPassportEvent], _ status: RailPassportStore.SaveStatus = .written, _ language: DisplayLanguage = .traditionalChinese) -> String? {
            Presenter.text(of: .init(progress: .init(), status: status, events: events), in: language)
        }
        XCTAssertNil(text([]))
        XCTAssertEqual(text([.postcardTaken(landmarkID: "taipei-101")]), "收集到明信片：信義區的竹節高塔")
        XCTAssertEqual(text([.postcardTaken(landmarkID: "taipei-101"), .stampUnlocked(stampID: "tw:city:north")]),
                       "收集到明信片：信義區的竹節高塔\n城市印章解鎖：北台灣・河口")
        XCTAssertEqual(text([.postcardTaken(landmarkID: "taipei-101"), .postcardTaken(landmarkID: "tw-miramar-wheel"),
                             .stampUnlocked(stampID: "tw:city:north"), .regionCompleted(.taiwan), .passportCompleted], .written, .english),
                       "2 postcards collected\nRailway passport complete!")
        // A picture that cannot be kept says why.
        XCTAssertEqual(text([], .failed), Presenter.text(of: RailPassportStore.Notice.notSaved, in: .traditionalChinese))
        XCTAssertEqual(text([], .readOnly(.newerVersion(2))), Presenter.text(of: RailPassportStore.Notice.newerVersion, in: .traditionalChinese))
        XCTAssertEqual(text([], .readOnly(.unreadable)), Presenter.text(of: RailPassportStore.Notice.unreadable, in: .traditionalChinese))
        for language in DisplayLanguage.allCases {
            XCTAssertEqual(Set(RailPassportStore.Notice.allCases.map { Presenter.text(of: $0, in: language) }).count, 4)
        }
    }

    func testPresenterIsolatesVolumesAndHandlesEmptyVolumeSafely() {
        let fullVol1 = RailPassportProgress(
            stations: Dictionary(uniqueKeysWithValues: RailPassportStampCatalogue.stamps.map { ($0.id, Set((0..<$0.requiredStationStops).map { "S\($0)" })) }),
            postcards: Set(PostcardCatalogue.spots.map(\.id))
        )
        let vol2Stamp = RailPassportStamp(
            id: "vol2:hiking:pingxi", region: .taiwan, frameShape: .circle, requiredStationStops: 2, requiredPostcards: 0,
            name: .init("Pingxi Line", "平溪線", "平渓線"),
            unlockHint: .init("Call at 2 stations", "停靠 2 座車站", "2駅に停車"),
            rewardText: .init("Sky lantern", "天燈", "ランタン"),
            volume: 2
        )
        let combinedStamps = RailPassportStampCatalogue.stamps + [vol2Stamp]

        let page1 = Presenter(progress: fullVol1, language: .traditionalChinese, volume: 1,
                              stamps: combinedStamps, postcards: PostcardCatalogue.spots)
        XCTAssertEqual(page1.volume, 1)
        XCTAssertEqual([page1.percent, page1.stamps.figure, page1.postcards.figure], ["100%", "15 / 15", "49 / 49"])
        XCTAssertEqual(page1.share, 1.0)
        XCTAssertEqual(page1.regions.flatMap(\.stamps).count, 15)
        XCTAssertEqual(page1.regions.flatMap(\.postcards).count, 49)

        let page2 = Presenter(progress: fullVol1, language: .traditionalChinese, volume: 2,
                              stamps: combinedStamps, postcards: PostcardCatalogue.spots)
        XCTAssertEqual(page2.volume, 2)
        XCTAssertEqual([page2.percent, page2.stamps.figure, page2.postcards.figure], ["0%", "0 / 1", "0 / 0"])
        XCTAssertEqual(page2.share, 0.0)
        XCTAssertEqual(page2.regions.flatMap(\.stamps).map(\.id), ["vol2:hiking:pingxi"])
        XCTAssertEqual(page2.regions.flatMap(\.postcards), [])

        let emptyVol = Presenter(progress: fullVol1, language: .traditionalChinese, volume: 99)
        XCTAssertEqual(emptyVol.volume, 99)
        XCTAssertEqual([emptyVol.percent, emptyVol.stamps.figure, emptyVol.postcards.figure], ["0%", "0 / 0", "0 / 0"])
        XCTAssertEqual(emptyVol.share, 0.0)
        XCTAssertTrue(emptyVol.regions.allSatisfy { $0.figure == "0/0" && $0.stamps.isEmpty && $0.postcards.isEmpty })
    }

    func testStampDetailSortsStationsByUnicodeCodePointOrder() throws {
        // U+FF01 (fullwidth !) precedes U+1F683 (railway car emoji) in Unicode scalar order.
        let progress = RailPassportProgress(stations: ["tw:city:north": ["\u{1F683}", "\u{FF01}"]])
        let detail = try XCTUnwrap(Presenter.stampDetail("tw:city:north", in: progress, language: .english))
        XCTAssertEqual(detail.stations, "\u{FF01}, \u{1F683}")
    }
}
