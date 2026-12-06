import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): verifies pure announcement
/// planning, departure/approach/terminus triggers, speed-threshold suppression,
/// per-stop deduplication, zh-Hant/en/ja scripts & BCP-47 locales, persistence
/// key, and `GameSession` silencing rules.
final class CabAnnouncerTests: XCTestCase {
    private static let stationA = StationID(rawValue: 1)
    private static let stationB = StationID(rawValue: 2)
    private static let stationC = StationID(rawValue: 3)
    private static let trainID = TrainID(rawValue: 1)

    /// Builds a three-station 6 km passenger corridor using `LineBuilder`:
    /// `Taipei` (0 km) -> `Taoyuan` (3.1 km) -> `Hsinchu` (6.2 km)
    /// with a connecting transfer line (`Airport MRT`) calling at `Taoyuan`.
    private func makeCorridorWorld(
        speed: GameSpeed = .x1,
        realisticOperation: Bool = true,
        names: (String, String, String) = ("台北", "桃園", "新竹"),
        lineName: String = "縱貫線",
        transferLineName: String? = "機場捷運"
    ) throws -> GameWorld {
        let base = try makeWorld(width: 500_000, height: 32_768, balance: 100_000_000, speed: speed)
        var world = try LineBuilder.line(
            through: [
                PlanPoint(x: 20_000, y: 8_192),
                PlanPoint(x: 220_000, y: 8_192),
                PlanPoint(x: 420_000, y: 8_192),
            ],
            in: base
        )
        world.setRealisticOperation(realisticOperation)
        try world.renameStation(Self.stationA, to: names.0)
        try world.renameStation(Self.stationB, to: names.1)
        try world.renameStation(Self.stationC, to: names.2)
        try world.renameLine(LineID(rawValue: 1), to: lineName)

        if let transferLineName {
            let t0 = try world.buildTrackNode(at: WorldCoordinate(x: 220_000, y: 16_384))
            let t1 = try world.buildTrackNode(at: WorldCoordinate(x: 340_000, y: 16_384))
            let te = try world.buildTrackEdge(from: t0, to: t1)
            let branchStation = try world.buildStation(named: "青埔", at: PlanPoint(x: 330_000, y: 16_896))
            try world.addTrackPlatform(Self.stationB, on: te, from: 2_000, to: 10_192)
            try world.addTrackPlatform(branchStation.id, on: te, from: 100_000, to: 108_192)
            _ = try world.createLine(named: transferLineName, stops: [Self.stationB, branchStation.id])
        }

        return world
    }

    func testDepartureApproachAndTerminusTriggersWithDeduplication() throws {
        var world = try makeCorridorWorld(speed: .x10)
        var planner = CabAnnouncerPlanner()
        var spoken: [CabAnnouncement] = []

        // Run through the full 2-leg outbound trip (Taipei -> Taoyuan -> Hsinchu) at 10x (1 game sec / tick)
        // and stop once the train arrives at the Hsinchu turnaround stop (index 2).
        for _ in 0..<720 {
            try world.advance(ticks: 1)
            if let next = planner.nextAnnouncement(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .traditionalChinese
            ) {
                spoken.append(next)
            }
            if case .waitingAtStop(2, _)? = world.train(id: Self.trainID)?.execution {
                break
            }
        }

        XCTAssertEqual(spoken.count, 4, "expected departure + approach for Taoyuan, then departure + terminus approach for Hsinchu")

        // Leg 1 departure: Taipei -> Taoyuan (transfer station).
        XCTAssertEqual(spoken[0].key.stopIndex, 1)
        XCTAssertEqual(spoken[0].key.phase, .departure)
        XCTAssertFalse(spoken[0].isTerminus)
        XCTAssertEqual(spoken[0].stationName, "桃園")
        XCTAssertEqual(spoken[0].transferLines, ["機場捷運"])
        XCTAssertEqual(spoken[0].voiceLanguage, "zh-TW")
        XCTAssertTrue(spoken[0].text.contains("縱貫線"))
        XCTAssertTrue(spoken[0].text.contains("新竹"))
        XCTAssertTrue(spoken[0].text.contains("桃園"))
        XCTAssertTrue(spoken[0].text.contains("機場捷運"))

        // Leg 1 approaching Taoyuan.
        XCTAssertEqual(spoken[1].key.stopIndex, 1)
        XCTAssertEqual(spoken[1].key.phase, .approaching)
        XCTAssertFalse(spoken[1].isTerminus)
        XCTAssertTrue(spoken[1].text.contains("即將抵達"))
        XCTAssertTrue(spoken[1].text.contains("桃園"))
        XCTAssertTrue(spoken[1].text.contains("機場捷運"))

        // Leg 2 departure toward terminus Hsinchu.
        XCTAssertEqual(spoken[2].key.stopIndex, 2)
        XCTAssertEqual(spoken[2].key.phase, .departure)
        XCTAssertTrue(spoken[2].isTerminus)
        XCTAssertEqual(spoken[2].stationName, "新竹")
        XCTAssertTrue(spoken[2].text.contains("終點站"))
        XCTAssertTrue(spoken[2].text.contains("新竹"))

        // Leg 2 approaching terminus Hsinchu.
        XCTAssertEqual(spoken[3].key.stopIndex, 2)
        XCTAssertEqual(spoken[3].key.phase, .approaching)
        XCTAssertTrue(spoken[3].isTerminus)
        XCTAssertTrue(spoken[3].text.contains("終點站"))
        XCTAssertTrue(spoken[3].text.contains("新竹"))
    }

    func testDeduplicationSuppressesConsecutiveFramesAndViewSwitches() throws {
        var world = try makeCorridorWorld(speed: .x10)
        var planner = CabAnnouncerPlanner()

        // Advance until the first departure announcement fires.
        var first: CabAnnouncement?
        for _ in 0..<200 where first == nil {
            try world.advance(ticks: 1)
            first = planner.nextAnnouncement(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .english
            )
        }
        let announcement = try XCTUnwrap(first)
        XCTAssertEqual(announcement.key.phase, .departure)

        // Calling again on the same state or switching between cab/window/chase never repeats.
        for view: Map3DFollow.View in [.cab, .window, .back, .aboveBack] {
            XCTAssertNil(
                planner.nextAnnouncement(
                    following: world.train(id: Self.trainID),
                    in: world,
                    view: view,
                    language: .english
                ),
                "must not repeat for view \(view)"
            )
        }

        // After reset(), the same key can fire again (e.g. player left and re-entered).
        planner.reset()
        let afterReset = planner.nextAnnouncement(
            following: world.train(id: Self.trainID),
            in: world,
            view: .window,
            language: .english
        )
        XCTAssertEqual(afterReset?.key, announcement.key)
    }

    func testSpeedThresholdAndPauseSuppression() throws {
        var world = try makeCorridorWorld(speed: .x10)
        // Advance until train is moving cleanly in the departure window.
        var firedAt10x: CabAnnouncement?
        for _ in 0..<180 where firedAt10x == nil {
            try world.advance(ticks: 1)
            firedAt10x = CabAnnouncer.evaluate(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .english
            )
        }
        XCTAssertNotNil(firedAt10x)

        // Allowed at 1x and 10x.
        for allowed: GameSpeed in [.x1, .x10] {
            world.setSpeed(allowed)
            XCTAssertTrue(CabAnnouncerMode.allows(speed: world.clock.speed, isPaused: world.clock.isPaused))
            XCTAssertNotNil(CabAnnouncer.evaluate(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .english
            ))
        }

        // Suppressed during pause and at 60x / 600x / 1200x / 6000x.
        for suppressed: GameSpeed in [.paused, .x60, .normal, .double, .fast] {
            world.setSpeed(suppressed)
            XCTAssertFalse(CabAnnouncerMode.allows(speed: world.clock.speed, isPaused: world.clock.isPaused))
            XCTAssertNil(CabAnnouncer.evaluate(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .english
            ), "expected suppression at \(suppressed)")
            XCTAssertTrue(CabAnnouncerMode.shouldSilence(
                isFollowingTrain: true,
                followView: .cab,
                speed: world.clock.speed,
                isPaused: world.clock.isPaused,
                enabled: true,
                soundsOn: true
            ))
        }
    }

    func testFollowViewsAndMuteSuppression() throws {
        var world = try makeCorridorWorld(speed: .x10)
        for _ in 0..<180 {
            try world.advance(ticks: 1)
            if CabAnnouncer.evaluate(following: world.train(id: Self.trainID), in: world, view: .cab, language: .english) != nil {
                break
            }
        }
        let train = world.train(id: Self.trainID)

        for allowed: Map3DFollow.View in [.cab, .window, .back, .aboveBack] {
            XCTAssertTrue(CabAnnouncerMode.allows(view: allowed))
            XCTAssertNotNil(CabAnnouncer.evaluate(following: train, in: world, view: allowed, language: .english))
        }
        for quiet: Map3DFollow.View in [.side, .station] {
            XCTAssertFalse(CabAnnouncerMode.allows(view: quiet))
            XCTAssertNil(CabAnnouncer.evaluate(following: train, in: world, view: quiet, language: .english))
            XCTAssertTrue(CabAnnouncerMode.shouldSilence(
                isFollowingTrain: true,
                followView: quiet,
                speed: .x1,
                isPaused: false,
                enabled: true,
                soundsOn: true
            ))
        }

        // Disabled toggle or muted sound effects silence announcements.
        XCTAssertNil(CabAnnouncer.evaluate(following: train, in: world, view: .cab, language: .english, enabled: false))
        XCTAssertTrue(CabAnnouncerMode.shouldSilence(
            isFollowingTrain: true,
            followView: .cab,
            speed: .x1,
            isPaused: false,
            enabled: false,
            soundsOn: true
        ))
        XCTAssertTrue(CabAnnouncerMode.shouldSilence(
            isFollowingTrain: true,
            followView: .cab,
            speed: .x1,
            isPaused: false,
            enabled: true,
            soundsOn: false
        ))
    }

    func testLocalizedScriptsAndBCP47VoiceLocalesAcrossRegions() {
        XCTAssertEqual(CabAnnouncer.voiceLanguage(for: .traditionalChinese), "zh-TW")
        XCTAssertEqual(CabAnnouncer.voiceLanguage(for: .english), "en-US")
        XCTAssertEqual(CabAnnouncer.voiceLanguage(for: .japanese), "ja-JP")

        // Traditional Chinese (Taiwan / HK station names).
        let zhDep = CabAnnouncer.script(
            phase: .departure,
            serviceName: "港島線",
            destinationName: "堅尼地城",
            stationName: "金鐘",
            isTerminus: false,
            transferLines: ["荃灣線", "南港島線"],
            hasRealTransfer: false,
            in: .traditionalChinese
        )
        XCTAssertTrue(zhDep.contains("港島線"))
        XCTAssertTrue(zhDep.contains("堅尼地城"))
        XCTAssertTrue(zhDep.contains("下一站，金鐘"))
        XCTAssertTrue(zhDep.contains("荃灣線、南港島線"))

        let zhTerm = CabAnnouncer.script(
            phase: .approaching,
            serviceName: nil,
            destinationName: nil,
            stationName: "堅尼地城",
            isTerminus: true,
            transferLines: [],
            hasRealTransfer: false,
            in: .traditionalChinese
        )
        XCTAssertTrue(zhTerm.contains("終點站"))
        XCTAssertTrue(zhTerm.contains("堅尼地城"))

        // English (Finland station names, clean without duplicate "Station").
        let enDep = CabAnnouncer.script(
            phase: .departure,
            serviceName: "InterCity",
            destinationName: "Tampere",
            stationName: "Pasila",
            isTerminus: false,
            transferLines: ["Ring Rail"],
            hasRealTransfer: false,
            in: .english
        )
        XCTAssertTrue(enDep.contains("Welcome aboard InterCity"))
        XCTAssertTrue(enDep.contains("bound for Tampere"))
        XCTAssertTrue(enDep.contains("Next stop, Pasila."))
        XCTAssertTrue(enDep.contains("Change here for Ring Rail."))

        let enTerm = CabAnnouncer.script(
            phase: .approaching,
            serviceName: nil,
            destinationName: nil,
            stationName: "Helsinki",
            isTerminus: true,
            transferLines: [],
            hasRealTransfer: false,
            in: .english
        )
        XCTAssertTrue(enTerm.contains("Helsinki"))
        XCTAssertTrue(enTerm.contains("terminal station"))

        // Japanese (Kyushu station names).
        let jaDep = CabAnnouncer.script(
            phase: .departure,
            serviceName: "鹿児島本線快速",
            destinationName: "博多",
            stationName: "鳥栖",
            isTerminus: false,
            transferLines: ["長崎本線"],
            hasRealTransfer: false,
            in: .japanese
        )
        XCTAssertTrue(jaDep.contains("ご乗車ありがとうございます"))
        XCTAssertTrue(jaDep.contains("鹿児島本線快速"))
        XCTAssertTrue(jaDep.contains("博多行き"))
        XCTAssertTrue(jaDep.contains("次は、鳥栖です"))
        XCTAssertTrue(jaDep.contains("長崎本線はお乗り換えです"))

        let jaTerm = CabAnnouncer.script(
            phase: .approaching,
            serviceName: nil,
            destinationName: nil,
            stationName: "博多",
            isTerminus: true,
            transferLines: [],
            hasRealTransfer: false,
            in: .japanese
        )
        XCTAssertTrue(jaTerm.contains("終点"))
        XCTAssertTrue(jaTerm.contains("博多"))
        XCTAssertTrue(jaTerm.contains("ご乗車ありがとうございました"))
    }

    func testManualDriveProgressTriggersDepartureAndApproaching() throws {
        var world = try makeCorridorWorld(speed: .x1)
        // Advance until the train leaves station A and enters `.travellingToStop(1, 0)`.
        for _ in 0..<700 {
            try world.advance(ticks: 1)
            if case .travellingToStop? = world.train(id: Self.trainID)?.execution { break }
        }
        let train = try XCTUnwrap(world.train(id: Self.trainID))

        let dep = CabAnnouncer.evaluate(
            following: train,
            in: world,
            view: .cab,
            language: .english,
            drivenProgress: (coveredMetres: 80, remainingMetres: 2_500)
        )
        XCTAssertEqual(dep?.key.phase, .departure)

        let app = CabAnnouncer.evaluate(
            following: train,
            in: world,
            view: .cab,
            language: .english,
            drivenProgress: (coveredMetres: 2_200, remainingMetres: 380)
        )
        XCTAssertEqual(app?.key.phase, .approaching)
    }

    func testTogglePersistenceKeyAndLocalizedLabels() {
        XCTAssertEqual(CabAnnouncerMode.storageKey, "map.cabAnnouncer")
        XCTAssertTrue(CabAnnouncerMode.defaultEnabled)
        XCTAssertEqual(CabAnnouncerMode.maximumSpeed, .x10)

        XCTAssertEqual(CabAnnouncerMode.toggleTitle(in: .english), "Cab Announcements")
        XCTAssertEqual(CabAnnouncerMode.toggleTitle(in: .traditionalChinese), "車內廣播")
        XCTAssertEqual(CabAnnouncerMode.toggleTitle(in: .japanese), "車内放送")

        XCTAssertEqual(CabAnnouncerMode.statusText(enabled: true, in: .english), "Announcements On")
        XCTAssertEqual(CabAnnouncerMode.statusText(enabled: false, in: .english), "Announcements Muted")
        XCTAssertEqual(CabAnnouncerMode.statusText(enabled: true, in: .traditionalChinese), "車內廣播開啟")
        XCTAssertEqual(CabAnnouncerMode.statusText(enabled: false, in: .traditionalChinese), "車內廣播靜音")
        XCTAssertEqual(CabAnnouncerMode.statusText(enabled: true, in: .japanese), "車内放送オン")
        XCTAssertEqual(CabAnnouncerMode.statusText(enabled: false, in: .japanese), "車内放送ミュート")

        XCTAssertNotEqual(
            CabAnnouncerMode.hint(enabled: true, in: .japanese),
            CabAnnouncerMode.hint(enabled: true, in: .english)
        )
        XCTAssertNotEqual(
            CabAnnouncerMode.hint(enabled: false, in: .japanese),
            CabAnnouncerMode.hint(enabled: false, in: .english)
        )
    }

    @MainActor
    func testGameSessionEmitsAnnouncementsAndSilencesOnPauseSpeedUpAndUnfollow() throws {
        let world = try makeCorridorWorld(speed: .x10)
        let session = GameSession(world: world, language: .english)
        var events: [CabAnnouncement?] = []
        session.cabAnnouncement = { events.append($0) }
        session.cabFollowView = .cab
        session.cabAnnouncerEnabled = true
        session.followTrain(Self.trainID)

        for _ in 0..<180 where events.compactMap({ $0 }).isEmpty {
            session.advance(realElapsed: GameSession.tickInterval)
        }
        let spoken = events.compactMap { $0 }
        XCTAssertEqual(spoken.count, 1)
        XCTAssertEqual(spoken.first?.key.phase, .departure)

        // Pausing immediately emits nil to silence speech.
        session.togglePause()
        XCTAssertNil(events.last ?? nil)
        let countAfterPause = events.count

        // Speeding up to 60x keeps speech silenced.
        session.setSpeed(.x60)
        XCTAssertEqual(events.count, countAfterPause, "already silenced, no duplicate nil spam")

        // Back to 10x and advancing to approach emits approaching announcement, then unfollow emits nil.
        session.setSpeed(.x10)
        for _ in 0..<260 where events.compactMap({ $0 }).count < 2 {
            session.advance(realElapsed: GameSession.tickInterval)
        }
        XCTAssertEqual(events.compactMap { $0 }.last?.key.phase, .approaching)

        session.stopFollowingTrain()
        XCTAssertNil(events.last ?? nil)
    }

    // MARK: - Decision 1201 (CAB-ANNOUNCER-PRONUNCIATION)

    func testPronunciationOverridesAcrossFourRegionsAndLanguages() {
        // Taiwan (zh-TW)
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("唭哩岸", for: .traditionalChinese), "七里岸")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("崁頂", for: .traditionalChinese), "看頂")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("港墘", for: .traditionalChinese), "港前")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("行天宮", for: .traditionalChinese), "邢天宮")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("白沙屯", for: .traditionalChinese), "白砂屯")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("屏遮那", for: .traditionalChinese), "平遮那")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("龍華國小", for: .traditionalChinese), "龍滑國小")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("猴硐", for: .traditionalChinese), "侯洞")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("先嗇宮", for: .traditionalChinese), "先瑟宮")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("坑口站", for: .traditionalChinese), "坑口 站")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("太麻里", for: .traditionalChinese), "太麻李")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("台北101/世貿", for: .traditionalChinese), "台北一零一 世貿")

        // Hong Kong (zh-TW)
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("鰂魚涌", for: .traditionalChinese), "則魚沖")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("東涌", for: .traditionalChinese), "東沖")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("紅磡", for: .traditionalChinese), "洪看")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("調景嶺", for: .traditionalChinese), "條景嶺")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("黃埔", for: .traditionalChinese), "黃浦")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("朗屏", for: .traditionalChinese), "朗平")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("杏花邨", for: .traditionalChinese), "杏花村")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("大埔墟", for: .traditionalChinese), "大埔虛")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("宋皇臺", for: .traditionalChinese), "宋皇台")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("深水埗", for: .traditionalChinese), "深水步")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("石硤尾", for: .traditionalChinese), "石狹尾")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("茘景", for: .traditionalChinese), "荔景")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("茘枝角", for: .traditionalChinese), "荔枝角")

        // Kyushu (ja-JP — both Shinjitai and Traditional Chinese save variants)
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("柳ケ浦", for: .japanese), "やなぎがうら")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("柳之浦", for: .japanese), "やなぎがうら")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("朽網", for: .japanese), "くさみ")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("小倉", for: .japanese), "こくら")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("宮地", for: .japanese), "みやじ")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("出水", for: .japanese), "いずみ")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("日向市", for: .japanese), "ひゅうが市")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("土々呂", for: .japanese), "ととろ")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("土土呂", for: .japanese), "ととろ")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("梅林", for: .japanese), "うめばやし")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("姪濱", for: .japanese), "めいのはま")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("藥院", for: .japanese), "やくいん")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("櫻坂", for: .japanese), "さくらざか")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("鹿兒島中央", for: .japanese), "鹿児島中央")

        // Kyushu (zh-TW)
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("櫛田神社前", for: .traditionalChinese), "節田神社前")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("杵築", for: .traditionalChinese), "杵竹")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("笹貫", for: .traditionalChinese), "替貫")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("花畑町", for: .traditionalChinese), "花田町")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("いづろ通", for: .traditionalChinese), "伊豆路通")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("七隈", for: .traditionalChinese), "七威")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("新水俁", for: .traditionalChinese), "新水禹")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("姪濱", for: .traditionalChinese), "直濱")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("諫早", for: .traditionalChinese), "見早")

        // Finland (en-US — lowercase hyphenated, never ALL CAPS)
        for name in ["Rovaniemi", "Kemijärvi", "Muurola", "Misi"] {
            let spoken = CabAnnouncerPronunciation.spoken(name, for: .english)
            XCTAssertNotEqual(spoken, name)
            XCTAssertEqual(spoken, spoken.lowercased(), "en-US hint for \(name) must stay lowercase so TTS does not spell letters")
        }

        // Trimming & unmapped passthrough
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("  唭哩岸\n", for: .traditionalChinese), "七里岸")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("  桃園  ", for: .traditionalChinese), "桃園")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("堅尼地城", for: .traditionalChinese), "堅尼地城")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("博多", for: .japanese), "博多")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("鳥栖", for: .japanese), "鳥栖")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("   ", for: .english), "")
    }

    func testPronunciationTablesAreIdempotentAndPreserveExistingTestNames() {
        for language in DisplayLanguage.allCases {
            let table = CabAnnouncerPronunciation.overrides(for: language)
            XCTAssertFalse(table.isEmpty)
            for (key, value) in table {
                XCTAssertEqual(key, key.trimmingCharacters(in: .whitespacesAndNewlines))
                XCTAssertFalse(value.isEmpty)
                XCTAssertNil(table[value], "value '\(value)' must not also be a key in \(language)")
                let once = CabAnnouncerPronunciation.spoken(key, for: language)
                let twice = CabAnnouncerPronunciation.spoken(once, for: language)
                XCTAssertEqual(once, twice, "spoken(_:for:) must be idempotent for \(key) in \(language)")
                if language == .english {
                    XCTAssertEqual(value, value.lowercased(), "no uppercase in en-US TTS hint \(value)")
                }
            }
        }
    }

    func testScriptAndEvaluateKeepStationNameDisplayIntactWhileSpeakingPronunciation() throws {
        // Direct script() verification
        let zhScript = CabAnnouncer.script(
            phase: .departure,
            serviceName: "淡水信義線",
            destinationName: " 紅磡 ",
            stationName: " 唭哩岸 ",
            isTerminus: false,
            transferLines: [],
            hasRealTransfer: false,
            in: .traditionalChinese
        )
        XCTAssertTrue(zhScript.contains("開往洪看"))
        XCTAssertTrue(zhScript.contains("下一站，七里岸"))
        XCTAssertFalse(zhScript.contains("紅磡"))
        XCTAssertFalse(zhScript.contains("唭哩岸"))

        let jaScript = CabAnnouncer.script(
            phase: .departure,
            serviceName: "日豊本線",
            destinationName: "朽網",
            stationName: "柳ケ浦",
            isTerminus: false,
            transferLines: [],
            hasRealTransfer: false,
            in: .japanese
        )
        XCTAssertTrue(jaScript.contains("くさみ行き"))
        XCTAssertTrue(jaScript.contains("次は、やなぎがうらです"))

        let enScript = CabAnnouncer.script(
            phase: .approaching,
            serviceName: nil,
            destinationName: nil,
            stationName: "Kemijärvi",
            isTerminus: true,
            transferLines: [],
            hasRealTransfer: false,
            in: .english
        )
        XCTAssertTrue(enScript.contains("keh-mee-yair-vee"))
        XCTAssertFalse(enScript.contains("Kemijärvi"))

        // Same station + destination after trimming suppresses destination prefix even when replaced
        let sameDest = CabAnnouncer.script(
            phase: .departure,
            serviceName: nil,
            destinationName: " 唭哩岸 ",
            stationName: "唭哩岸",
            isTerminus: true,
            transferLines: [],
            hasRealTransfer: false,
            in: .traditionalChinese
        )
        XCTAssertFalse(sameDest.contains("開往"))
        XCTAssertTrue(sameDest.contains("終點站，七里岸"))

        // End-to-end evaluate() keeps world Station.name and CabAnnouncement.stationName intact
        var world = try makeCorridorWorld(
            speed: .x10,
            names: ("北投", "唭哩岸", "紅磡"),
            lineName: "淡水信義線",
            transferLineName: nil
        )
        var planner = CabAnnouncerPlanner()
        var firstAnnouncement: CabAnnouncement?
        for _ in 0..<240 where firstAnnouncement == nil {
            try world.advance(ticks: 1)
            firstAnnouncement = planner.nextAnnouncement(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .traditionalChinese
            )
        }
        let announcement = try XCTUnwrap(firstAnnouncement)
        XCTAssertEqual(world.station(id: Self.stationB)?.name, "唭哩岸")
        XCTAssertEqual(world.station(id: Self.stationC)?.name, "紅磡")
        XCTAssertEqual(announcement.stationName, "唭哩岸")
        XCTAssertTrue(announcement.text.contains("淡水信義線"))
        XCTAssertTrue(announcement.text.contains("開往洪看"))
        XCTAssertTrue(announcement.text.contains("下一站，七里岸"))
    }
}
