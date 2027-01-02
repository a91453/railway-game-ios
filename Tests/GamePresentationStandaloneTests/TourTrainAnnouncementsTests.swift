import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2584: the sightseeing trains' welcomes
/// (``TourTrainAnnouncements``): the words, which train and run has one,
/// and when a session shows it.
final class TourTrainAnnouncementsTests: XCTestCase {
    private typealias Tours = TourTrainAnnouncements
    private static let trainID = TrainID(rawValue: 1)

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testTheWelcomesInAllThreeLanguages() {
        let expected: [TourTrain: (zh: String, ja: String, en: String)] = [
            .blueTrain: ("歡迎搭乘藍皮解憂號。這列車的車窗可以打開，海風來了，請坐穩。",
                         "藍皮解憂号へようこそ。この列車は窓が開きます。潮風をお楽しみください。",
                         "Welcome aboard the Blue Train. The windows open, so enjoy the sea breeze."),
            .haiFeng: ("歡迎搭乘海風號。接下來的海岸，請從大片車窗慢慢看。",
                       "海風号へようこそ。この先の海岸を、大きな窓からごゆっくりご覧ください。",
                       "Welcome aboard the Sea Breeze. Take in the coast through the wide windows."),
            .shanLan: ("歡迎搭乘山嵐號。沿著花東縱谷，兩側都是山。",
                       "山嵐号へようこそ。花東縦谷を走ります。左右に山並みが続きます。",
                       "Welcome aboard the Mountain Mist. Mountains line both sides of the valley."),
            .asoBoy: ("歡迎搭乘阿蘇男孩號。前方就是阿蘇的山。",
                      "あそぼーい！へようこそ。この先、阿蘇の山々が見えてきます。",
                      "Welcome aboard the Aso Boy. The mountains of Aso lie ahead."),
            .finlandNight: ("歡迎搭乘夜車。祝您一夜好眠。",
                            "夜行列車へようこそ。どうぞごゆっくりお休みください。",
                            "Welcome aboard the night train. We wish you a good night."),
        ]
        XCTAssertEqual(expected.count, TourTrain.allCases.count)
        for tour in TourTrain.allCases {
            XCTAssertEqual(tour.greeting(in: .traditionalChinese), expected[tour]?.zh)
            XCTAssertEqual(tour.greeting(in: .japanese), expected[tour]?.ja)
            XCTAssertEqual(tour.greeting(in: .english), expected[tour]?.en)
        }
    }

    func testTheSetsWithAWelcomeAreOnesTheGameDraws() {
        for key in TourTrain.bySetKey.keys {
            XCTAssertNotNil(Map3DTrainSet.named(key), key)
        }
        XCTAssertEqual(Set(TourTrain.bySetKey.values), Set(TourTrain.allCases))
        XCTAssertEqual(TourTrain.bySetKey[Map3DKyushuAsoboy.key], .asoBoy)
        XCTAssertEqual(TourTrain.bySetKey[Map3DFinlandSleeper.key], .finlandNight)
        XCTAssertEqual(TourTrain.bySetKey[Map3DFinlandSleeper.sr3Key], .finlandNight)
        for (type, tour) in [(TrainType.blueTrain, TourTrain.blueTrain), (.haiFeng, .haiFeng), (.shanLan, .shanLan)] {
            XCTAssertEqual(Tours.tour(ofSet: type.rawValue, leavingAt: 36_000), tour)
        }
        XCTAssertNil(Tours.tour(ofSet: "emu800", leavingAt: 36_000), "an ordinary train has none")
    }

    func testANightTrainWishesAGoodNightOnlyInTheEvening() {
        XCTAssertEqual(Tours.tour(ofSet: "finlandNight", leavingAt: 21 * 3_600), .finlandNight)
        XCTAssertEqual(Tours.tour(ofSet: "finlandNight", leavingAt: 5 * 86_400 + 3_600), .finlandNight)
        XCTAssertNil(Tours.tour(ofSet: "finlandNight", leavingAt: 7 * 3_600))
        XCTAssertNil(Tours.tour(ofSet: "finlandNightSr3", leavingAt: 4 * 3_600))
    }

    func testARunIsKnownByItsStationsAndItsTime() {
        XCTAssertEqual(Tours.tour(from: "熊本", next: "新水前寺", leavingAt: 35_820), .asoBoy)
        XCTAssertEqual(Tours.tour(from: "熊本", next: "新水前寺", leavingAt: 3 * 86_400 + 35_820 + 300), .asoBoy)
        XCTAssertNil(Tours.tour(from: "熊本", next: "新水前寺", leavingAt: 35_820 + 301))
        XCTAssertNil(Tours.tour(from: "熊本", next: "阿蘇", leavingAt: 35_820))
        XCTAssertNil(Tours.tour(from: "新水前寺", next: "熊本", leavingAt: 35_820))
    }

    /// The listed departures are the bundled timetables' own, and no other
    /// run of those lines is taken for one of them.
    func testTheListedRunsAreTheTimetablesOwn() throws {
        struct File: Decodable {
            struct Line: Decodable {
                let id: String
                let runs: [Run]
            }
            struct Run: Decodable {
                struct Call: Decodable {
                    let station: String
                    let departure: Int64
                    init(from decoder: Decoder) throws {
                        var values = try decoder.unkeyedContainer()
                        station = try values.decode(String.self)
                        _ = try values.decode(Int64.self)
                        departure = try values.decode(Int64.self)
                    }
                }
                let train: String
                let type: String
                let calls: [Call]
            }
            let lines: [Line]
        }
        var found: [Tours.Departure] = []
        for pack in ["fukuoka", "rovaniemi"] {
            let url = Self.root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/\(pack)/metro_runs.json")
            let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
            for line in file.lines {
                for run in line.runs where run.calls.count > 1 {
                    let first = run.calls[0], name = "\(line.id) \(run.train)"
                    let tour = Tours.tour(from: first.station, next: run.calls[1].station, leavingAt: first.departure)
                    let isAsoBoy = line.id == "jrkyushu:HH" && first.departure < 13 * 3_600
                        && Set([first.station, run.calls[run.calls.count - 1].station]) == ["熊本", "宮地"]
                    let isNightTrain = run.type == "PYO" && Tours.isNight(first.departure)
                    XCTAssertEqual(tour, isAsoBoy ? .asoBoy : isNightTrain ? .finlandNight : nil, name)
                    guard let tour else { continue }
                    found.append(Tours.Departure(tour, first.station, run.calls[1].station, first.departure))
                }
            }
        }
        XCTAssertEqual(Set(found), Set(Tours.departures))
    }

    // MARK: - On the followed train

    /// Three stations and one train of `type`, out and back.
    private func corridor(_ type: TrainType?, speed: GameSpeed = .x1) throws -> GameWorld {
        var world = try LineBuilder.line(
            through: [PlanPoint(x: 20_000, y: 8_192), PlanPoint(x: 220_000, y: 8_192), PlanPoint(x: 420_000, y: 8_192)],
            in: try makeWorld(width: 500_000, height: 32_768, balance: 100_000_000, speed: speed)
        )
        world.setRealisticOperation(true)
        if let type { try world.setStandingTrainType(Self.trainID, to: type) }
        return world
    }

    @MainActor
    private func following(_ world: GameWorld) -> (session: GameSession, spoken: () -> [CabAnnouncement]) {
        final class Heard { var all: [CabAnnouncement] = [] }
        let heard = Heard()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.cabAnnouncement = { if let next = $0 { heard.all.append(next) } }
        session.cabFollowView = .cab
        session.cabAnnouncerEnabled = true
        session.followTrain(Self.trainID)
        return (session, { heard.all })
    }

    @MainActor
    func testTheWelcomeShowsOnceATripAfterTheFirstStationAtRealTime() throws {
        let (session, spoken) = following(try corridor(.blueTrain))
        var shownAt: [Int] = [], last: TourTrainGreeting?
        for _ in 0..<40_000 where spoken().count < 8 {
            session.advance(realElapsed: GameSession.tickInterval)
            if let shown = session.tourTrainGreeting, shown != last {
                XCTAssertEqual(shown.tour, .blueTrain)
                XCTAssertEqual(shown.text(in: session.language), TourTrain.blueTrain.greeting.chinese)
                XCTAssertEqual(spoken().last?.key.phase, .departure, "with the departure's announcement")
                shownAt.append(spoken().count)
                last = shown
            }
            if spoken().last?.key.phase == .approaching { XCTAssertNil(session.tourTrainGreeting, "gone by the next announcement") }
        }
        // Out: 2 departures and 2 approaches; then the trip back.
        XCTAssertEqual(shownAt, [1, 5], "the first departure of each trip, and no other")
    }

    /// What is heard is the same with a welcome and without: the recorded
    /// announcement goes straight to the next stop (decision 2297).
    @MainActor
    func testWhatIsHeardDoesNotChange() throws {
        var heard: [[CabAnnouncement]] = []
        for type in [TrainType.blueTrain, nil] {
            let (session, spoken) = following(try corridor(type))
            for _ in 0..<12_000 where spoken().isEmpty { session.advance(realElapsed: GameSession.tickInterval) }
            XCTAssertEqual(session.tourTrainGreeting != nil, type != nil)
            heard.append(spoken())
        }
        XCTAssertEqual(heard[0].map(\.segments), heard[1].map(\.segments))
        XCTAssertFalse(try XCTUnwrap(heard[0].first).segments.isEmpty)
        for announcement in heard[0] {
            XCTAssertFalse(announcement.text.contains("歡迎搭乘藍皮解憂號"))
            for case .spokenText(let words, _) in announcement.segments { XCTAssertFalse(words.contains("藍皮解憂號"), words) }
        }
    }

    @MainActor
    func testTenTimesSpeedAndPauseShowNone() throws {
        let (fast, spoken) = following(try corridor(.shanLan, speed: .x10))
        for _ in 0..<4_000 where spoken().count < 2 {
            fast.advance(realElapsed: GameSession.tickInterval)
            XCTAssertNil(fast.tourTrainGreeting)
        }
        XCTAssertEqual(spoken().count, 2)

        for stop in ["pause", "speed", "unfollow", "mute", "view"] {
            let (session, _) = following(try corridor(.shanLan))
            for _ in 0..<12_000 where session.tourTrainGreeting == nil { session.advance(realElapsed: GameSession.tickInterval) }
            XCTAssertEqual(session.tourTrainGreeting?.tour, .shanLan, stop)
            switch stop {
            case "pause": session.togglePause()
            case "speed": session.setSpeed(.x10)
            case "unfollow": session.stopFollowingTrain()
            case "mute": session.cabAnnouncerEnabled = false
            default: session.cabFollowView = .station
            }
            if stop == "speed" || stop == "pause" { session.advance(realElapsed: GameSession.tickInterval) }
            XCTAssertNil(session.tourTrainGreeting, stop)
            guard stop == "unfollow" else { continue }
            // Followed again on the same trip: heard again, but not welcomed twice.
            session.followTrain(Self.trainID)
            for _ in 0..<100 { session.advance(realElapsed: GameSession.tickInterval) }
            XCTAssertNil(session.tourTrainGreeting, "once a trip")
        }
    }

    @MainActor
    func testAnOrdinaryTrainHasNone() throws {
        let (session, spoken) = following(try corridor(nil))
        for _ in 0..<12_000 where spoken().count < 2 {
            session.advance(realElapsed: GameSession.tickInterval)
            XCTAssertNil(session.tourTrainGreeting)
        }
        XCTAssertEqual(spoken().count, 2)
    }

    func testTheMapShowsTheWelcomeOverTheFollowBar() throws {
        let views = Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D")
        let screen = try String(contentsOf: views.appendingPathComponent("Map3DPreviewScreen.swift"), encoding: .utf8)
        XCTAssertTrue(screen.contains("if !driving, let greeting = session.tourTrainGreeting {\n                Map3DTourGreeting("))
        let bars = try String(contentsOf: views.appendingPathComponent("Map3DFollowBars.swift"), encoding: .utf8)
        XCTAssertTrue(bars.contains("Task.sleep(for: .seconds(TourTrainAnnouncements.captionSeconds))"))
        XCTAssertTrue(bars.contains("\"map3D.tourGreeting\""))
    }
}

extension GameWorld {
    /// Makes the train standing at its line's first platform one of `type`:
    /// off the track, changed, and back where it stood.
    mutating func setStandingTrainType(_ id: TrainID, to type: TrainType) throws {
        let position = try XCTUnwrap(train(id: id)?.position), line = try XCTUnwrap(assignedLine(of: id))
        let platform = 4 * Train.carLength
        try unassignTrain(id)
        try unplaceTrain(id)
        try setTrainType(id, to: type)
        try placeTrain(id, at: position)
        try setTrainContinuation(id, along: [], stoppingAt: platform + platform / 2)
        try setTrainMovementRate(id, to: 512)
        try assignTrain(id, to: line)
    }
}
