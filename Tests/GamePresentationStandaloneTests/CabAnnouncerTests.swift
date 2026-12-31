#if canImport(AVFoundation)
import AVFoundation
#endif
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
                language: .traditionalChinese,
                compact: false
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

        // Back to 1x and advancing to approach emits approaching announcement, then unfollow emits nil.
        session.setSpeed(.x1)
        for _ in 0..<2600 where events.compactMap({ $0 }).count < 2 {
            session.advance(realElapsed: GameSession.tickInterval)
        }
        XCTAssertEqual(events.compactMap { $0 }.last?.key.phase, .approaching)

        session.stopFollowingTrain()
        XCTAssertNil(events.last ?? nil)
    }

    // MARK: - Decision 2412 (every run speaks again)

    /// A real line's train takes a new run after every trip, whose legs have
    /// the same cycle and stop numbers as the last run's: each leg of each run
    /// speaks, once.
    func testEveryRunOfATrainSpeaksAgain() throws {
        for speed in [GameSpeed.x1, .x10] {
            var world = try makeCorridorWorld(speed: speed)
            var planner = CabAnnouncerPlanner()
            var legs: [String] = [], spoken: [String] = []
            var keys: Set<CabAnnouncement.Key> = [], runs: Set<GameTime> = []
            let ticks = speed == .x1 ? 10 : 1
            for _ in 0..<7_200 where runs.count < 4 {
                try world.advance(ticks: ticks)
                let train = try XCTUnwrap(world.train(id: Self.trainID))
                let next = planner.nextAnnouncement(following: train, in: world, view: .cab, language: .traditionalChinese)
                guard case .travellingToStop(let stop, _)? = train.execution, !train.isDeadheading,
                      let start = train.timetable.first?.departure
                else {
                    XCTAssertNil(next)
                    continue
                }
                runs.insert(start)
                let leg = "\(start.seconds)/\(stop)"
                if legs.last != leg { legs.append(leg) }
                if let next, next.key.phase == .departure {
                    spoken.append(leg)
                    keys.insert(next.key)
                }
            }
            XCTAssertEqual(runs.count, 4, "the train ran three whole runs and set off on a fourth")
            // The last leg is only just under way.
            XCTAssertEqual(Array(spoken.prefix(legs.count - 1)), Array(legs.dropLast()), "every leg speaks once at \(speed)")
            XCTAssertLessThan(keys.count, spoken.count, "the runs share their keys, which is what kept them silent")
        }
    }

    // MARK: - Decision 2393 (10x compact single-language announcements)

    func testCompact10xModeSpeaksOncePerStopInPrimaryLanguageAndSkipsUltraShortLegs() throws {
        XCTAssertFalse(CabAnnouncerMode.isCompact(speed: .x1))
        XCTAssertTrue(CabAnnouncerMode.isCompact(speed: .x10))
        XCTAssertFalse(CabAnnouncerMode.isCompact(speed: .x60))

        // Full 2-leg corridor at 10x emits ONLY 1 compact single-language callout per stop (2 total, no approaching).
        var world = try makeCorridorWorld(speed: .x10)
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        var planner = CabAnnouncerPlanner()
        var spoken: [CabAnnouncement] = []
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
        XCTAssertEqual(spoken.count, 2, "10x compact mode speaks once per stop (no approaching phase)")
        XCTAssertTrue(spoken.allSatisfy { $0.key.phase == .departure })
        XCTAssertTrue(spoken.allSatisfy { $0.speechLanguages == [.zhTW] }, "single primary language only")
        XCTAssertTrue(spoken.allSatisfy { $0.transferLines.isEmpty })
        XCTAssertTrue(spoken.allSatisfy { !$0.segments.contains(.pause(milliseconds: CabSpeechTiming.languageSwitchMs)) })
        XCTAssertEqual(spoken[0].text, "下一站，桃園。")
        XCTAssertEqual(spoken[1].text, "下一站是終點站，新竹。")

        // Ultra-short leg (< 350 m manual drive or < 3 real seconds at 10x) is silently skipped at 10x.
        let train = try XCTUnwrap(world.train(id: Self.trainID))
        var shortWorld = try makeCorridorWorld(speed: .x10)
        var inMotion: Train?
        for _ in 0..<180 where inMotion == nil {
            try shortWorld.advance(ticks: 1)
            if case .travellingToStop? = shortWorld.train(id: Self.trainID)?.execution {
                inMotion = shortWorld.train(id: Self.trainID)
            }
        }
        let moving = try XCTUnwrap(inMotion)
        XCTAssertNil(
            CabAnnouncer.evaluate(
                following: moving,
                in: shortWorld,
                view: .cab,
                language: .traditionalChinese,
                drivenProgress: (coveredMetres: 40, remainingMetres: 200)
            ),
            "240 m hop (< 350 m) must skip speech at 10x"
        )
        XCTAssertNotNil(
            CabAnnouncer.evaluate(
                following: moving,
                in: shortWorld,
                view: .cab,
                language: .traditionalChinese,
                drivenProgress: (coveredMetres: 50, remainingMetres: 950)
            ),
            "1000 m metro leg still speaks compact callout at 10x"
        )
        XCTAssertNil(
            CabAnnouncer.evaluate(
                following: moving,
                in: shortWorld,
                view: .cab,
                language: .traditionalChinese,
                drivenProgress: (coveredMetres: 750, remainingMetres: 250)
            ),
            "final 30% of leg does not start a fresh 10x callout"
        )
        _ = train

        // Verify all 5 speech languages produce concise valid pre-recorded phrase segments.
        for lang in CabSpeechLanguage.allCases {
            for terminus in [false, true] {
                let segs = CabAnnouncer.compactSegments(stationName: "台北", isTerminus: terminus, language: lang)
                XCTAssertFalse(segs.isEmpty, "\(lang) terminus=\(terminus)")
                XCTAssertLessThanOrEqual(segs.count, 5, "\(lang) stays concise")
                XCTAssertFalse(segs.contains(.pause(milliseconds: CabSpeechTiming.languageSwitchMs)))
            }
        }
        XCTAssertEqual(CabAnnouncer.compactScript(stationName: "Taipei", isTerminus: false, in: .english), "Next stop, Taipei.")
        XCTAssertEqual(CabAnnouncer.compactScript(stationName: "台北", isTerminus: true, in: .japanese), "次は、終点、台北です。")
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
                language: .traditionalChinese,
                compact: false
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

    // MARK: - Decision 1228 (Five-language common PA audio library & splicing engine)

    func testAll87BundledAudioPhrasesExistInResourceBundleWithExactBijection() throws {
        XCTAssertEqual(CabSpeechPhrase.allCases.count, 87)
        XCTAssertEqual(CabSpeechPhrase.phrases(for: .jaJP).count, 23)
        XCTAssertEqual(CabSpeechPhrase.phrases(for: .zhTW).count, 17)
        XCTAssertEqual(CabSpeechPhrase.phrases(for: .zhHK).count, 17)
        XCTAssertEqual(CabSpeechPhrase.phrases(for: .fiFI).count, 14)
        XCTAssertEqual(CabSpeechPhrase.phrases(for: .enUS).count, 16)

        var totalBytes = 0
        for phrase in CabSpeechPhrase.allCases {
            XCTAssertFalse(phrase.fallbackText.isEmpty, "fallbackText missing for \(phrase.rawValue)")
            let url = try XCTUnwrap(
                CabAnnouncerAudio.url(for: phrase),
                "missing bundled audio for phrase \(phrase.rawValue) (\(phrase.relativePath))"
            )
            XCTAssertEqual(
                CabAnnouncerAudio.url(forSlot: phrase.rawValue, language: phrase.language),
                url,
                "url(forSlot:language:) must match url(for:) for \(phrase.rawValue)"
            )
            let data = try Data(contentsOf: url)
            XCTAssertGreaterThan(data.count, 100, "unexpectedly small audio file \(phrase.relativePath)")
            // Verify ISO Base Media File Format (`.m4a`) `ftyp` header at bytes 4..<8.
            let headerTag = String(data: data.subdata(in: 4..<8), encoding: .ascii)
            XCTAssertEqual(headerTag, "ftyp", "expected m4a ftyp box in \(phrase.relativePath)")
            totalBytes += data.count
        }

        // Exact bijection: zero missing files, zero orphan/preview files bundled.
        let bundledPaths = Set(CabAnnouncerAudio.allBundledRelativePaths())
        let expectedPaths = Set(CabSpeechPhrase.allCases.map(\.relativePath))
        XCTAssertEqual(bundledPaths.count, 87)
        XCTAssertEqual(bundledPaths, expectedPaths)
        XCTAssertTrue(
            (1_400_000...1_500_000).contains(totalBytes),
            "expected ~1.376 MB total bundled audio, got \(totalBytes) bytes"
        )
    }

    func testSpliceTimingAndPAFilterSpecConstantsMatchDesign() {
        XCTAssertTrue((40...60).contains(CabSpeechTiming.prefixToStationMs))
        XCTAssertTrue((180...220).contains(CabSpeechTiming.clausePauseMs))
        XCTAssertTrue((300...350).contains(CabSpeechTiming.languageSwitchMs))

        XCTAssertEqual(CabPAFilterSpec.highPassHz, 280)
        XCTAssertEqual(CabPAFilterSpec.lowPassHz, 3_600)
        XCTAssertTrue((10...14).contains(CabPAFilterSpec.reverbWetDryMixPercent))
    }

    func testBilingualSegmentPlanningAcrossAllFourRegionsAndSingleLanguageMode() throws {
        let prefixPause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.prefixToStationMs)
        let clausePause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.clausePauseMs)
        let switchPause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.languageSwitchMs)

        // 1. Kyushu: ja-JP + en-US (departure with service, destination, transfer)
        XCTAssertEqual(
            CabSpeechLanguage.languagePair(for: .kyushu, displayLanguage: .japanese),
            [.jaJP, .enUS]
        )
        let jaSegments = CabAnnouncer.segments(
            phase: .departure,
            serviceName: "鹿児島本線快速",
            destinationName: "小倉",
            stationName: "博多",
            isTerminus: false,
            transferLines: ["福岡市地下鉄", "山陽新幹線"],
            hasRealTransfer: false,
            region: .kyushu,
            displayLanguage: .japanese
        )
        let jaSwitchIdx = try XCTUnwrap(jaSegments.firstIndex(of: switchPause))
        let jaFirstHalf = Array(jaSegments[..<jaSwitchIdx])
        let jaSecondHalf = Array(jaSegments[(jaSwitchIdx + 1)...])
        XCTAssertTrue(jaFirstHalf.compactMap(\.language).allSatisfy { $0 == .jaJP })
        XCTAssertTrue(jaSecondHalf.compactMap(\.language).allSatisfy { $0 == .enUS })
        XCTAssertTrue(jaFirstHalf.contains(.phrase(.jaWelcome)))
        XCTAssertTrue(jaFirstHalf.contains(.phrase(.jaBoundPrefix)))
        XCTAssertTrue(jaFirstHalf.contains(.stationName(rawName: "小倉", spokenText: "こくら", language: .jaJP)))
        XCTAssertTrue(jaFirstHalf.contains(.phrase(.jaBoundSuffix)))
        XCTAssertTrue(jaFirstHalf.contains(.phrase(.jaNext)))
        XCTAssertTrue(jaFirstHalf.contains(.stationName(rawName: "博多", spokenText: "博多", language: .jaJP)))
        XCTAssertTrue(jaFirstHalf.contains(.phrase(.jaDesu)))
        XCTAssertTrue(jaFirstHalf.contains(.phrase(.jaPause)))
        XCTAssertTrue(jaFirstHalf.contains(.phrase(.jaTransfer)))
        XCTAssertTrue(jaSecondHalf.contains(.phrase(.enWelcomeAboard)))
        XCTAssertTrue(jaSecondHalf.contains(.phrase(.enBoundFor)))
        XCTAssertTrue(jaSecondHalf.contains(.phrase(.enNext)))
        XCTAssertTrue(jaSecondHalf.contains(.phrase(.enChangeHereFor)))
        XCTAssertTrue(jaSecondHalf.contains(.phrase(.enAnd)))

        // 2. Taiwan: zh-TW + en-US (approaching terminus with pronunciation override)
        XCTAssertEqual(
            CabSpeechLanguage.languagePair(for: .taiwan, displayLanguage: .traditionalChinese),
            [.zhTW, .enUS]
        )
        let twSegments = CabAnnouncer.segments(
            phase: .approaching,
            serviceName: nil,
            destinationName: nil,
            stationName: "唭哩岸",
            isTerminus: true,
            transferLines: [],
            hasRealTransfer: false,
            region: .taiwan,
            displayLanguage: .traditionalChinese
        )
        XCTAssertEqual(twSegments, [
            .phrase(.zhTwApproachingTerminus),
            prefixPause,
            .stationName(rawName: "唭哩岸", spokenText: "七里岸", language: .zhTW),
            clausePause,
            .phrase(.zhTwTerminusThanks),
            switchPause,
            .phrase(.enApproaching),
            prefixPause,
            .stationName(rawName: "唭哩岸", spokenText: "唭哩岸", language: .enUS),
            prefixPause,
            .phrase(.enTerminalStation),
            clausePause,
            .phrase(.enThankYou),
            clausePause,
            .phrase(.enBelongings),
        ])

        // 3. Hong Kong: zh-HK + en-US (Cantonese phrasing, Kangxi variant normalized, NO Mandarin phonetic hack)
        XCTAssertEqual(
            CabSpeechLanguage.languagePair(for: .hongKong, displayLanguage: .traditionalChinese),
            [.zhHK, .enUS]
        )
        let hkSegments = CabAnnouncer.segments(
            phase: .approaching,
            serviceName: nil,
            destinationName: nil,
            stationName: "紅磡",
            isTerminus: false,
            transferLines: ["屯馬線"],
            hasRealTransfer: false,
            region: .hongKong,
            displayLanguage: .traditionalChinese
        )
        XCTAssertEqual(hkSegments, [
            .phrase(.zhHkApproaching),
            prefixPause,
            .stationName(rawName: "紅磡", spokenText: "紅磡", language: .zhHK),
            clausePause,
            .phrase(.zhHkTransferPrefix),
            prefixPause,
            .spokenText("屯馬線", language: .zhHK),
            prefixPause,
            .phrase(.zhHkTransferPrepareExit),
            switchPause,
            .phrase(.enApproaching),
            prefixPause,
            .stationName(rawName: "紅磡", spokenText: "紅磡", language: .enUS),
            clausePause,
            .phrase(.enChangeHereFor),
            prefixPause,
            .spokenText("屯馬線", language: .enUS),
        ])
        XCTAssertEqual(CabSpeechLanguage.zhHK.spokenName("茘枝角"), "荔枝角")

        // 4. Rovaniemi (Finland): fi-FI + en-US (native Finnish in fi-FI, lowercase phonetic hint in en-US)
        XCTAssertEqual(
            CabSpeechLanguage.languagePair(for: .rovaniemi, displayLanguage: .english),
            [.fiFI, .enUS]
        )
        let fiSegments = CabAnnouncer.segments(
            phase: .departure,
            serviceName: "InterCity",
            destinationName: "Kemijärvi",
            stationName: "Rovaniemi",
            isTerminus: false,
            transferLines: [],
            hasRealTransfer: true,
            region: .rovaniemi,
            displayLanguage: .english
        )
        let fiSwitchIdx = try XCTUnwrap(fiSegments.firstIndex(of: switchPause))
        let fiFirstHalf = Array(fiSegments[..<fiSwitchIdx])
        let fiSecondHalf = Array(fiSegments[(fiSwitchIdx + 1)...])
        XCTAssertTrue(fiFirstHalf.contains(.phrase(.fiWelcome)))
        XCTAssertTrue(fiFirstHalf.contains(.phrase(.fiDestinationIs)))
        XCTAssertTrue(fiFirstHalf.contains(.stationName(rawName: "Kemijärvi", spokenText: "Kemijärvi", language: .fiFI)))
        XCTAssertTrue(fiFirstHalf.contains(.phrase(.fiNext)))
        XCTAssertTrue(fiFirstHalf.contains(.stationName(rawName: "Rovaniemi", spokenText: "Rovaniemi", language: .fiFI)))
        XCTAssertTrue(fiFirstHalf.contains(.phrase(.fiTransferOther)))
        XCTAssertTrue(fiSecondHalf.contains(.stationName(rawName: "Kemijärvi", spokenText: "keh-mee-yair-vee", language: .enUS)))
        XCTAssertTrue(fiSecondHalf.contains(.stationName(rawName: "Rovaniemi", spokenText: "ro-vah-nyeh-mee", language: .enUS)))
        XCTAssertTrue(fiSecondHalf.contains(.phrase(.enTransferStation)))

        // 5. Custom / blank map (single-language mode) + custom station name
        XCTAssertEqual(
            CabSpeechLanguage.languagePair(for: nil, displayLanguage: .traditionalChinese),
            [.zhTW]
        )
        let customSegments = CabAnnouncer.segments(
            phase: .departure,
            serviceName: nil,
            destinationName: "望海鎮",
            stationName: "風鈴谷",
            isTerminus: false,
            transferLines: [],
            hasRealTransfer: false,
            region: nil,
            displayLanguage: .traditionalChinese
        )
        XCTAssertFalse(customSegments.contains(switchPause), "single-language mode must not insert a language-switch pause")
        XCTAssertEqual(customSegments, [
            .phrase(.zhTwGreeting),
            prefixPause,
            .phrase(.zhTwTrainBoundFor),
            prefixPause,
            .stationName(rawName: "望海鎮", spokenText: "望海鎮", language: .zhTW),
            clausePause,
            .phrase(.zhTwNext),
            prefixPause,
            .stationName(rawName: "風鈴谷", spokenText: "風鈴谷", language: .zhTW),
        ])
    }

    func testEveryEmittedPhraseAcrossAllPhasesAndVariationsResolvesInBundle() {
        let regions: [RailDiscoveryRegion?] = [.kyushu, .taiwan, .hongKong, .rovaniemi, nil]
        let serviceOptions: [String?] = [nil, "Express"]
        let destinationOptions: [String?] = [nil, "EndStation"]
        let transferOptions: [([String], Bool)] = [([], false), ([], true), (["Line A"], false), (["Line A", "Line B"], false)]

        var referencedPhrases: Set<CabSpeechPhrase> = []
        for region in regions {
            for displayLang in DisplayLanguage.allCases {
                for phase in CabAnnouncement.Phase.allCases {
                    for service in serviceOptions {
                        for destination in destinationOptions {
                            for isTerminus in [false, true] {
                                for (transfers, hasReal) in transferOptions {
                                    let plan = CabAnnouncer.segments(
                                        phase: phase,
                                        serviceName: service,
                                        destinationName: destination,
                                        stationName: "MidStation",
                                        isTerminus: isTerminus,
                                        transferLines: transfers,
                                        hasRealTransfer: hasReal,
                                        region: region,
                                        displayLanguage: displayLang
                                    )
                                    XCTAssertFalse(plan.isEmpty)
                                    for segment in plan {
                                        if case .phrase(let phrase) = segment {
                                            referencedPhrases.insert(phrase)
                                            XCTAssertNotNil(
                                                CabAnnouncerAudio.url(for: phrase),
                                                "dangling phrase slot \(phrase.rawValue)"
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        for kind in CabSafetyAnnouncementKind.allCases {
            for region in [RailDiscoveryRegion.kyushu, .taiwan, .hongKong, .rovaniemi] {
                let safety = CabAnnouncer.safetySegments(
                    kind: kind,
                    languages: CabSpeechLanguage.languagePair(for: region, displayLanguage: .english)
                )
                XCTAssertFalse(safety.isEmpty)
                for case .phrase(let phrase) in safety {
                    referencedPhrases.insert(phrase)
                    XCTAssertNotNil(CabAnnouncerAudio.url(for: phrase))
                }
            }
        }
        XCTAssertGreaterThanOrEqual(referencedPhrases.count, 70)
    }

    func testEvaluateProducesRegionalBilingualSegmentsForAnchoredWorlds() throws {
        let regionalAnchors: [(region: RailDiscoveryRegion, lat: Double, lon: Double, expected: [CabSpeechLanguage])] = [
            (.taiwan, 25.0478, 121.5170, [.zhTW, .enUS]),
            (.hongKong, 22.2819, 114.1589, [.zhHK, .enUS]),
            (.kyushu, 33.5902, 130.4207, [.jaJP, .enUS]),
            (.rovaniemi, 66.4979, 25.7061, [.fiFI, .enUS]),
        ]

        for entry in regionalAnchors {
            var world = try makeCorridorWorld(speed: .x10)
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: entry.lat, longitudeDegrees: entry.lon)))
            XCTAssertEqual(RailDiscoveryRegion.detect(for: world), entry.region)

            var announcement: CabAnnouncement?
            for _ in 0..<180 where announcement == nil {
                try world.advance(ticks: 1)
                announcement = CabAnnouncer.evaluate(
                    following: world.train(id: Self.trainID),
                    in: world,
                    view: .cab,
                    language: .english,
                    compact: false
                )
            }
            let fired = try XCTUnwrap(announcement, "expected announcement in \(entry.region)")
            XCTAssertEqual(fired.speechLanguages, entry.expected)
            XCTAssertTrue(
                fired.segments.contains(.pause(milliseconds: CabSpeechTiming.languageSwitchMs)),
                "expected bilingual language-switch pause in \(entry.region)"
            )
            let phraseLanguages = Set(fired.segments.compactMap { segment -> CabSpeechLanguage? in
                if case .phrase(let phrase) = segment { return phrase.language }
                return nil
            })
            XCTAssertEqual(phraseLanguages, Set(entry.expected))
        }
    }

    func testVoiceQualityRankingStrictlyPrefersPremiumThenEnhancedThenDefault() {
        let voices: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-TW.Meijia", language: "zh-TW", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.voice.enhanced.zh-TW.Meijia", language: "zh-TW", quality: .enhanced),
            CabVoiceCandidate(identifier: "com.apple.voice.premium.zh-TW.Meijia", language: "zh-TW", quality: .premium),
            CabVoiceCandidate(identifier: "com.apple.voice.novelty.zh-TW.Fun", language: "zh-TW", quality: .premium, isNovelty: true),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-TW", from: voices)?.quality,
            .premium
        )
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-TW", from: voices)?.isNovelty,
            false
        )

        // Without premium, enhanced beats default (and non-novelty enhanced beats novelty premium).
        let noPremium = voices.filter { $0.identifier != "com.apple.voice.premium.zh-TW.Meijia" }
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-TW", from: noPremium)?.quality,
            .enhanced
        )

        // Without premium or enhanced, standard default beats novelty premium.
        let defaultOnly = noPremium.filter { $0.quality != .enhanced }
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-TW", from: defaultOnly)?.identifier,
            "com.apple.voice.compact.zh-TW.Meijia"
        )

        // Exact locale match (zh-HK default) strictly beats another Chinese locale (zh-TW premium).
        let mixedChinese: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.voice.premium.zh-TW.Meijia", language: "zh-TW", quality: .premium),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-HK.Sinji", language: "zh-HK", quality: .default),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-HK", from: mixedChinese)?.language,
            "zh-HK"
        )

        // Cantonese alias `yue-HK` counts as exact match for `zh-HK` and respects quality ranking.
        let cantoneseAlias: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-HK.Sinji", language: "zh-HK", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.voice.enhanced.yue-HK.Sinji", language: "yue-HK", quality: .enhanced),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-HK", from: cantoneseAlias)?.identifier,
            "com.apple.voice.enhanced.yue-HK.Sinji"
        )

        // Primary-subtag fallback when exact region is absent (en-US -> en-GB enhanced beats en-AU default).
        let englishFallback: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.en-AU.Karen", language: "en-AU", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.voice.enhanced.en-GB.Daniel", language: "en-GB", quality: .enhanced),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "en-US", from: englishFallback)?.identifier,
            "com.apple.voice.enhanced.en-GB.Daniel"
        )

        // Unmatched language or empty list returns nil.
        XCTAssertNil(CabVoiceSelection.bestVoice(for: "fi-FI", from: englishFallback))
        XCTAssertNil(CabVoiceSelection.bestVoice(for: "ja-JP", from: []))

        // Script-safe fallback for CJK station names during en-US secondary announcements.
        XCTAssertEqual(
            CabVoiceSelection.effectiveSpeechLanguage(for: .enUS, text: "桃園", primaryLanguage: .zhTW),
            .zhTW
        )
        XCTAssertEqual(
            CabVoiceSelection.effectiveSpeechLanguage(for: .enUS, text: "博多", primaryLanguage: .jaJP),
            .jaJP
        )
        XCTAssertEqual(
            CabVoiceSelection.effectiveSpeechLanguage(for: .enUS, text: "Taipei", primaryLanguage: .zhTW),
            .enUS
        )
        XCTAssertEqual(
            CabVoiceSelection.effectiveSpeechLanguage(for: .enUS, text: "Rovaniemi", primaryLanguage: .fiFI),
            .enUS
        )
        XCTAssertEqual(
            CabVoiceSelection.effectiveSpeechLanguage(for: .jaJP, text: "博多", primaryLanguage: .jaJP),
            .jaJP
        )
    }

    // MARK: - Decision 1237 (CAB-VOICE-NO-ELOQUENCE)

    func testSynthesizerTierClassifiesEloquenceLegacyAndNoveltySeparatelyFromStandard() {
        XCTAssertGreaterThan(CabVoiceCandidate.SynthesizerTier.standard, .robotic)
        XCTAssertGreaterThan(CabVoiceCandidate.SynthesizerTier.robotic, .novelty)

        let roboticVoices = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Eddy", language: "zh-TW", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.eloquence.ja-JP.Reed", language: "ja-JP", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.eloquence.en-US.Rocko", language: "en-US", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.eloquence.fi-FI.Grandpa", language: "fi-FI", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.speech.synthesis.voice.Fred", language: "en-US", quality: .default, gender: .male, name: "Fred"),
            CabVoiceCandidate(identifier: "com.apple.speech.synthesis.voice.Kathy", language: "en-US", quality: .default, name: "Kathy"),
        ]
        for voice in roboticVoices {
            XCTAssertEqual(CabVoiceSelection.synthesizerTier(for: voice), .robotic, voice.identifier)
        }

        let noveltyVoices = [
            CabVoiceCandidate(identifier: "com.apple.speech.synthesis.voice.Albert", language: "en-US", quality: .default, isNovelty: true, name: "Albert"),
            CabVoiceCandidate(identifier: "com.apple.voice.novelty.zh-TW.Fun", language: "zh-TW", quality: .premium, isNovelty: false),
        ]
        for voice in noveltyVoices {
            XCTAssertEqual(CabVoiceSelection.synthesizerTier(for: voice), .novelty, voice.identifier)
        }

        let standardVoices = [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-TW.Meijia", language: "zh-TW", quality: .default, gender: .female, name: "Meijia"),
            CabVoiceCandidate(identifier: "com.apple.voice.super-compact.zh-HK.Sinji", language: "yue-HK", quality: .default, gender: .female, name: "Sinji"),
            CabVoiceCandidate(identifier: "com.apple.ttsbundle.gryphon-neural_Shufen_zh-TW_premium", language: "zh-TW", quality: .enhanced, gender: .female, name: "聲音2"),
            CabVoiceCandidate(identifier: "com.apple.voice.enhanced.ja-JP.Kyoko", language: "ja-JP", quality: .enhanced, gender: .female, name: "Kyoko"),
            CabVoiceCandidate(identifier: "com.apple.voice.premium.en-US.Zoe", language: "en-US", quality: .premium, gender: .female, name: "Zoe"),
        ]
        for voice in standardVoices {
            XCTAssertEqual(CabVoiceSelection.synthesizerTier(for: voice), .standard, voice.identifier)
        }
    }

    func testVoiceSelectionNeverPicksEloquenceOrLegacyRoboticOverStandardVoices() {
        // zh-TW: Eloquence Eddy..Shelley sort lexicographically before compact Meijia,
        // yet Meijia (compact > super-compact) must always win.
        let zhTWVoices: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Eddy", language: "zh-TW", quality: .default, name: "Eddy"),
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Flo", language: "zh-TW", quality: .default, name: "Flo"),
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Grandpa", language: "zh-TW", quality: .default, name: "Grandpa"),
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Reed", language: "zh-TW", quality: .default, name: "Reed"),
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Rocko", language: "zh-TW", quality: .default, name: "Rocko"),
            CabVoiceCandidate(identifier: "com.apple.voice.super-compact.zh-TW.Meijia", language: "zh-TW", quality: .default, gender: .female, name: "Meijia"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-TW.Meijia", language: "zh-TW", quality: .default, gender: .female, name: "Meijia"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-TW", from: zhTWVoices)?.identifier,
            "com.apple.voice.compact.zh-TW.Meijia"
        )

        // Even a hypothetical enhanced/premium Eloquence entry must lose to standard compact Meijia.
        let hypotheticalHighEloquence: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Eddy", language: "zh-TW", quality: .premium, gender: .female, name: "Eddy"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-TW.Meijia", language: "zh-TW", quality: .default, gender: .female, name: "Meijia"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-TW", from: hypotheticalHighEloquence)?.identifier,
            "com.apple.voice.compact.zh-TW.Meijia"
        )

        // ja-JP: Eloquence Eddy loses to compact Kyoko (and Kyoko beats male Hattori).
        let jaJPVoices: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.ja-JP.Eddy", language: "ja-JP", quality: .default, name: "Eddy"),
            CabVoiceCandidate(identifier: "com.apple.eloquence.ja-JP.Reed", language: "ja-JP", quality: .default, name: "Reed"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.ja-JP.Hattori", language: "ja-JP", quality: .default, gender: .male, name: "Hattori"),
            CabVoiceCandidate(identifier: "com.apple.voice.super-compact.ja-JP.Kyoko", language: "ja-JP", quality: .default, gender: .female, name: "Kyoko"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.ja-JP.Kyoko", language: "ja-JP", quality: .default, gender: .female, name: "Kyoko"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "ja-JP", from: jaJPVoices)?.identifier,
            "com.apple.voice.compact.ja-JP.Kyoko"
        )

        // en-US: Eloquence Eddy & legacy MacinTalk Fred/Kathy & novelty Albert all lose to compact Samantha.
        let enUSVoices: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.en-US.Eddy", language: "en-US", quality: .default, name: "Eddy"),
            CabVoiceCandidate(identifier: "com.apple.eloquence.en-US.Shelley", language: "en-US", quality: .default, name: "Shelley"),
            CabVoiceCandidate(identifier: "com.apple.speech.synthesis.voice.Albert", language: "en-US", quality: .default, isNovelty: true, name: "Albert"),
            CabVoiceCandidate(identifier: "com.apple.speech.synthesis.voice.Fred", language: "en-US", quality: .default, gender: .male, name: "Fred"),
            CabVoiceCandidate(identifier: "com.apple.speech.synthesis.voice.Kathy", language: "en-US", quality: .default, gender: .female, name: "Kathy"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.en-US.Aaron", language: "en-US", quality: .default, gender: .male, name: "Aaron"),
            CabVoiceCandidate(identifier: "com.apple.voice.super-compact.en-US.Samantha", language: "en-US", quality: .default, gender: .female, name: "Samantha"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.en-US.Samantha", language: "en-US", quality: .default, gender: .female, name: "Samantha"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "en-US", from: enUSVoices)?.identifier,
            "com.apple.voice.compact.en-US.Samantha"
        )

        // fi-FI: Eloquence Eddy loses to super-compact Satu.
        let fiFIVoices: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.fi-FI.Eddy", language: "fi-FI", quality: .default, name: "Eddy"),
            CabVoiceCandidate(identifier: "com.apple.eloquence.fi-FI.Reed", language: "fi-FI", quality: .default, name: "Reed"),
            CabVoiceCandidate(identifier: "com.apple.voice.super-compact.fi-FI.Satu", language: "fi-FI", quality: .default, gender: .female, name: "Satu"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "fi-FI", from: fiFIVoices)?.identifier,
            "com.apple.voice.super-compact.fi-FI.Satu"
        )

        // zh-HK: yue-HK super-compact Sinji wins even when zh-TW Eloquence and Meijia exist.
        let zhHKVoices: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Eddy", language: "zh-TW", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-TW.Meijia", language: "zh-TW", quality: .default, gender: .female, name: "Meijia"),
            CabVoiceCandidate(identifier: "com.apple.voice.super-compact.zh-HK.Sinji", language: "yue-HK", quality: .default, gender: .female, name: "Sinji"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-HK", from: zhHKVoices)?.identifier,
            "com.apple.voice.super-compact.zh-HK.Sinji"
        )
    }

    func testVoiceSelectionPrefersFemaleAndKnownNaturalPAOnEqualQualityWhilePreservingQualityHierarchy() {
        // On equal quality, female voice beats male voice even if male sorts earlier alphabetically.
        let equalQualityGender: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.en-US.Alex", language: "en-US", quality: .default, gender: .male, name: "Alex"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.en-US.Nora", language: "en-US", quality: .default, gender: .female, name: "Nora"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "en-US", from: equalQualityGender)?.identifier,
            "com.apple.voice.compact.en-US.Nora"
        )

        // On equal quality, female compact Meijia beats male Siri compact Li-mu to stay consistent with PA tone.
        let zhTWGenderPreference: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.ttsbundle.siri_Li-mu_zh-TW_compact", language: "zh-TW", quality: .default, gender: .male, name: "Li-mu"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-TW.Meijia", language: "zh-TW", quality: .default, gender: .female, name: "Meijia"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-TW", from: zhTWGenderPreference)?.identifier,
            "com.apple.voice.compact.zh-TW.Meijia"
        )

        // Even without explicit gender metadata, known natural PA defaults win over alphabetical earlier names.
        let inferredNamePreference: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.ja-JP.Hattori", language: "ja-JP", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.ja-JP.Kyoko", language: "ja-JP", quality: .default),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "ja-JP", from: inferredNamePreference)?.identifier,
            "com.apple.voice.compact.ja-JP.Kyoko"
        )

        // Quality hierarchy remains strict: .premium > .enhanced > .default, even across genders.
        let enhancedMaleBeatsDefaultFemale: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.en-US.Samantha", language: "en-US", quality: .default, gender: .female, name: "Samantha"),
            CabVoiceCandidate(identifier: "com.apple.voice.enhanced.en-US.Evan", language: "en-US", quality: .enhanced, gender: .male, name: "Evan"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "en-US", from: enhancedMaleBeatsDefaultFemale)?.identifier,
            "com.apple.voice.enhanced.en-US.Evan"
        )

        // Among equal .enhanced female voices, preferred natural PA voices (Zoe/Ava/Samantha) win,
        // and .premium beats .enhanced.
        let enUSHighTier: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.en-US.Samantha", language: "en-US", quality: .default, gender: .female, name: "Samantha"),
            CabVoiceCandidate(identifier: "com.apple.voice.enhanced.en-US.Nora", language: "en-US", quality: .enhanced, gender: .female, name: "Nora"),
            CabVoiceCandidate(identifier: "com.apple.voice.enhanced.en-US.Ava", language: "en-US", quality: .enhanced, gender: .female, name: "Ava"),
            CabVoiceCandidate(identifier: "com.apple.voice.premium.en-US.Zoe", language: "en-US", quality: .premium, gender: .female, name: "Zoe"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "en-US", from: enUSHighTier)?.identifier,
            "com.apple.voice.premium.en-US.Zoe"
        )
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "en-US", from: enUSHighTier.filter { $0.quality != .premium })?.identifier,
            "com.apple.voice.enhanced.en-US.Ava"
        )

        // Apple gryphon-neural enhanced zh-TW female beats default compact Meijia.
        let zhTWNeural: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Eddy", language: "zh-TW", quality: .default, name: "Eddy"),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-TW.Meijia", language: "zh-TW", quality: .default, gender: .female, name: "Meijia"),
            CabVoiceCandidate(identifier: "com.apple.ttsbundle.gryphon-neural_Shufen_zh-TW_premium", language: "zh-TW", quality: .enhanced, gender: .female, name: "聲音2"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "zh-TW", from: zhTWNeural)?.identifier,
            "com.apple.ttsbundle.gryphon-neural_Shufen_zh-TW_premium"
        )
    }

    func testVoiceSelectionReturnsNilWhenOnlyEloquenceOrNoveltyExistForExactLocale() {
        // Exact-locale candidates contain only Eloquence/novelty: return nil so
        // CabAnnouncerSpeaker falls back to AVSpeechSynthesisVoice(language:).
        let eloquenceOnly: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Eddy", language: "zh-TW", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.eloquence.zh-TW.Flo", language: "zh-TW", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.voice.novelty.zh-TW.Fun", language: "zh-TW", quality: .premium, isNovelty: true),
        ]
        XCTAssertNil(CabVoiceSelection.bestVoice(for: "zh-TW", from: eloquenceOnly))

        // Even if another regional variant (zh-CN) has a standard voice, exact-locale
        // zh-TW having only Eloquence must return nil so system zh-TW default is used.
        let eloquenceExactPlusOtherRegion = eloquenceOnly + [
            CabVoiceCandidate(identifier: "com.apple.voice.compact.zh-CN.Tingting", language: "zh-CN", quality: .default, gender: .female, name: "Tingting"),
        ]
        XCTAssertNil(CabVoiceSelection.bestVoice(for: "zh-TW", from: eloquenceExactPlusOtherRegion))

        // When no exact locale exists at all, primary-subtag fallback still filters out Eloquence.
        let primaryFallbackWithEloquence: [CabVoiceCandidate] = [
            CabVoiceCandidate(identifier: "com.apple.eloquence.en-GB.Eddy", language: "en-GB", quality: .default),
            CabVoiceCandidate(identifier: "com.apple.voice.compact.en-GB.Daniel", language: "en-GB", quality: .default, gender: .male, name: "Daniel"),
        ]
        XCTAssertEqual(
            CabVoiceSelection.bestVoice(for: "en-US", from: primaryFallbackWithEloquence)?.identifier,
            "com.apple.voice.compact.en-GB.Daniel"
        )
        XCTAssertNil(
            CabVoiceSelection.bestVoice(
                for: "en-US",
                from: [CabVoiceCandidate(identifier: "com.apple.eloquence.en-GB.Eddy", language: "en-GB", quality: .default)]
            )
        )
    }

#if canImport(AVFoundation)
    func testAll87BundledAudioPhrasesDecodeAndConvertToStereoPABusFormat() throws {
        let targetFormat = try XCTUnwrap(
            AVAudioFormat(standardFormatWithSampleRate: CabPAFilterSpec.busSampleRateHz, channels: 2)
        )
        for phrase in CabSpeechPhrase.allCases {
            let url = try XCTUnwrap(CabAnnouncerAudio.url(for: phrase), phrase.relativePath)
            let file = try AVAudioFile(forReading: url)
            XCTAssertGreaterThan(file.length, 0, phrase.relativePath)
            XCTAssertEqual(file.processingFormat.sampleRate, 24_000, accuracy: 1.0, phrase.relativePath)
            XCTAssertEqual(file.processingFormat.channelCount, 1, phrase.relativePath)

            let sourceFrames = AVAudioFrameCount(file.length)
            let sourceBuffer = try XCTUnwrap(
                AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: sourceFrames)
            )
            try file.read(into: sourceBuffer)
            XCTAssertGreaterThan(sourceBuffer.frameLength, 0, phrase.relativePath)

            let converter = try XCTUnwrap(AVAudioConverter(from: file.processingFormat, to: targetFormat))
            converter.channelMap = [0, 0]
            let ratio = targetFormat.sampleRate / file.processingFormat.sampleRate
            let estimated = AVAudioFrameCount(ceil(Double(sourceBuffer.frameLength) * ratio)) + 512
            let outputBuffer = try XCTUnwrap(
                AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: estimated)
            )

            var supplied = false
            var conversionError: NSError?
            let status = converter.convert(to: outputBuffer, error: &conversionError) { _, outStatus in
                if supplied {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                supplied = true
                outStatus.pointee = .haveData
                return sourceBuffer
            }
            XCTAssertNil(conversionError, phrase.relativePath)
            XCTAssertNotEqual(status, .error, phrase.relativePath)
            XCTAssertGreaterThan(outputBuffer.frameLength, 0, phrase.relativePath)
        }
    }
#endif

    // MARK: - Decision 1240 (PR-A0b station audio context propagation)

    func testEvaluateAttachesRegionSystemIDAndCoordinatesToStationAudioContext() throws {
        var world = try makeCorridorWorld(
            speed: .x10,
            names: ("南港", "市政府", "永春"),
            lineName: "板南線",
            transferLineName: nil
        )
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0411, longitudeDegrees: 121.5657)))
        let lineID = LineID(rawValue: 1)
        let stopCount = try XCTUnwrap(world.line(id: lineID)?.stops.count)
        let runTimes = (0..<stopCount).map { stop in
            let at = Int64(10 + stop * 60)
            return LineRunTime(arrival: at, departure: at)
        }
        try world.setLineRuns(lineID, to: [LineRun(from: 0, to: stopCount - 1, times: runTimes)])
        try world.recordLineAcquisition(line: lineID, realLine: "trtc:BL", dailyRiders: 1_000, tier: .metro)

        var announcement: CabAnnouncement?
        for _ in 0..<240 where announcement == nil {
            try world.advance(ticks: 1)
            announcement = CabAnnouncer.evaluate(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .traditionalChinese,
                compact: false
            )
        }
        let fired = try XCTUnwrap(announcement)
        XCTAssertEqual(fired.stationAudioContext.region, .taiwan)
        XCTAssertEqual(fired.stationAudioContext.systemID, "trtc")
        XCTAssertNotNil(fired.stationAudioContext.stationCoordinates["市政府"])
        XCTAssertNotNil(fired.stationAudioContext.stationCoordinates["永春"])

        let resolvedTW = CabStationAudioLibrary.shared.audioURL(
            for: "市政府",
            language: .zhTW,
            context: fired.stationAudioContext
        )
        XCTAssertEqual(resolvedTW?.lastPathComponent, "tw_taipei_city_hall_154c04.m4a")

        let resolvedEN = CabStationAudioLibrary.shared.audioURL(
            for: "市政府",
            language: .enUS,
            context: fired.stationAudioContext
        )
        XCTAssertEqual(resolvedEN?.lastPathComponent, "en_taipei_city_hall_154c04.m4a")
    }

    // MARK: - Decision 1698 (Bilingual PA service & transfer line language alignment)

    private func setMinimalRuns(for lineID: LineID, in world: inout GameWorld) throws {
        let stopCount = try XCTUnwrap(world.line(id: lineID)?.stops.count)
        let runTimes = (0..<stopCount).map { stop in
            let at = Int64(10 + stop * 60)
            return LineRunTime(arrival: at, departure: at)
        }
        try world.setLineRuns(lineID, to: [LineRun(from: 0, to: stopCount - 1, times: runTimes)])
    }

    func testEvaluateAlignsBilingualServiceAndTransferNamesOnTaiwanRealLinesInEnglishUI() throws {
        var world = try makeCorridorWorld(
            speed: .x10,
            names: ("瑞芳", "十分", "菁桐"),
            lineName: "Pingxi Line",
            transferLineName: "Taoyuan Airport MRT"
        )
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        let mainLineID = LineID(rawValue: 1)
        let transferLineID = LineID(rawValue: 2)
        try setMinimalRuns(for: mainLineID, in: &world)
        try setMinimalRuns(for: transferLineID, in: &world)
        try world.recordLineAcquisition(line: mainLineID, realLine: "tra:PINGXI", dailyRiders: 10, tier: .branch)
        try world.recordLineAcquisition(line: transferLineID, realLine: "tymc:A", dailyRiders: 10, tier: .metro)

        var fired: CabAnnouncement?
        for _ in 0..<240 where fired == nil {
            try world.advance(ticks: 1)
            fired = CabAnnouncer.evaluate(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .english,
                compact: false
            )
        }
        let announcement = try XCTUnwrap(fired)
        XCTAssertEqual(announcement.speechLanguages, [.zhTW, .enUS])

        // Subtitle text stays in UI display language (English).
        XCTAssertTrue(announcement.text.contains("Pingxi Line"))
        XCTAssertTrue(announcement.text.contains("Taoyuan Airport MRT"))

        // Spoken segments align per PA language: zh-TW gets Chinese names without Latin leak;
        // en-US gets English names without CJK leak.
        let zhSpoken = announcement.segments.compactMap { seg -> String? in
            if case .spokenText(let text, .zhTW) = seg { return text }
            return nil
        }
        let enSpoken = announcement.segments.compactMap { seg -> String? in
            if case .spokenText(let text, .enUS) = seg { return text }
            return nil
        }
        XCTAssertEqual(zhSpoken, ["平溪線", "桃園機場捷運"])
        XCTAssertEqual(enSpoken, ["Pingxi Line", "Taoyuan Airport MRT"])

        // Player-renamed real lines preserve their custom name across PA languages.
        try world.renameLine(transferLineID, to: "My Airport Express")
        XCTAssertEqual(
            CabAnnouncer.transferInfo(at: Self.stationB, excluding: mainLineID, in: world, for: .zhTW).lines,
            ["My Airport Express"]
        )

        // Custom line with a non-stop pattern aligns its service-tier suffix per PA language.
        var expressWorld = try makeCorridorWorld(
            speed: .x10,
            names: ("台北", "桃園", "新竹"),
            lineName: "西海岸",
            transferLineName: nil
        )
        expressWorld.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        let expressLineID = LineID(rawValue: 1)
        let patternIndex = try expressWorld.addLinePattern(expressLineID, calling: [0, 2])
        try expressWorld.unassignTrain(Self.trainID)
        try expressWorld.assignTrain(Self.trainID, to: expressLineID, pattern: patternIndex)
        try expressWorld.setLineTrainsInService(
            expressLineID,
            to: TrainsInService(peak: 1, offPeak: 1, low: 1),
            pattern: patternIndex
        )

        var expressFired: CabAnnouncement?
        for _ in 0..<900 where expressFired == nil {
            try expressWorld.advance(ticks: 1)
            expressFired = CabAnnouncer.evaluate(
                following: expressWorld.train(id: Self.trainID),
                in: expressWorld,
                view: .cab,
                language: .english,
                compact: false
            )
        }
        let expressAnnouncement = try XCTUnwrap(expressFired)
        XCTAssertTrue(expressAnnouncement.text.contains("西海岸 Non-stop"))
        let expressZh = expressAnnouncement.segments.compactMap { seg -> String? in
            if case .spokenText(let text, .zhTW) = seg { return text }
            return nil
        }
        let expressEn = expressAnnouncement.segments.compactMap { seg -> String? in
            if case .spokenText(let text, .enUS) = seg { return text }
            return nil
        }
        XCTAssertEqual(expressZh, ["西海岸直達車"])
        XCTAssertEqual(expressEn, ["西海岸 Non-stop"])
    }

    func testEvaluateAlignsBilingualJapaneseAndEnglishLineNamesOnKansaiRealLinesInChineseUI() throws {
        var world = try makeCorridorWorld(
            speed: .x10,
            names: ("大阪", "天王寺", "森ノ宮"),
            lineName: "大阪環狀線",
            transferLineName: "關空特急遙"
        )
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: 34.6937, longitudeDegrees: 135.5023)))
        XCTAssertEqual(RailDiscoveryRegion.detect(for: world), .kansai)

        let mainLineID = LineID(rawValue: 1)
        let transferLineID = LineID(rawValue: 2)
        try setMinimalRuns(for: mainLineID, in: &world)
        try setMinimalRuns(for: transferLineID, in: &world)
        try world.recordLineAcquisition(line: mainLineID, realLine: "jrwest:O", dailyRiders: 10, tier: .metro)
        try world.recordLineAcquisition(line: transferLineID, realLine: "jrwest:HRK", dailyRiders: 10, tier: .metro)

        var fired: CabAnnouncement?
        for _ in 0..<240 where fired == nil {
            try world.advance(ticks: 1)
            fired = CabAnnouncer.evaluate(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: .traditionalChinese,
                compact: false
            )
        }
        let announcement = try XCTUnwrap(fired)
        XCTAssertEqual(announcement.speechLanguages, [.jaJP, .enUS])

        // Subtitle text stays in UI display language (Traditional Chinese).
        XCTAssertTrue(announcement.text.contains("大阪環狀線"))
        XCTAssertTrue(announcement.text.contains("關空特急遙"))

        // ja-JP track uses official Japanese shinjitai names; en-US track uses English names.
        let jaSpoken = announcement.segments.compactMap { seg -> String? in
            if case .spokenText(let text, .jaJP) = seg { return text }
            return nil
        }
        let enSpoken = announcement.segments.compactMap { seg -> String? in
            if case .spokenText(let text, .enUS) = seg { return text }
            return nil
        }
        XCTAssertEqual(jaSpoken, ["大阪環状線", "特急はるか"])
        XCTAssertEqual(enSpoken, ["Osaka Loop Line", "Limited Express Haruka"])
    }

    // MARK: - Decision 1750 (spoken names per PA speech language)

    private static let japanSystems: Set<String> = [
        "fksubway", "kyushushinkansen", "jrkyushu", "sanyoshinkansen", "kumamotocity", "nagasakitram",
        "kagoshimatram", "kitakyushumonorail", "osakametro", "tokaidoshinkansen", "jrwest", "hankyu",
        "hanshin", "kintetsu", "keihan", "nankai",
    ]

    /// Every real line a game can buy, by the id its acquisition records.
    private static var everyRealLineID: [String] {
        RealBranchLine.names.keys.sorted().map { "tra:\($0)" }
            + (RealBranchLine.urbanLines + RealBranchLine.overseasLines).map { "\(RealBranchLine.dataSystem(of: $0.system)):\($0.network)" }
            + [ShinkansenThroughRuns.realLineID, KansaiShinkansenThroughRuns.realLineID]
    }

    private func spokenTexts(_ announcement: CabAnnouncement, _ language: CabSpeechLanguage) -> [String] {
        announcement.segments.compactMap { segment -> String? in
            if case .spokenText(let text, let spokenLanguage) = segment, spokenLanguage == language { return text }
            return nil
        }
    }

    private func containsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
    }

    /// Lower-case Latin: an English word ("Express", "Line"); real
    /// names written in Chinese may hold a capital ("熊本市電A系統", "JR").
    private func containsLatin(_ text: String) -> Bool {
        text.unicodeScalars.contains { ("a"..."z").contains($0) }
    }

    private func containsKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) }
    }

    /// A corridor world whose line 1 is the real line `realLine`, named as
    /// bought in `language`, its train on a non-stop pattern (stops A and
    /// C); line 2, calling at C and A, is the real line `transfer`, or
    /// `transferName` when that is a player's own line.
    private func makeRealExpressWorld(
        anchor: (latitude: Double, longitude: Double),
        names: (String, String, String),
        realLine: String,
        transfer: String?,
        transferName: String? = nil,
        language: DisplayLanguage
    ) throws -> GameWorld {
        let mainName = try XCTUnwrap(CabAnnouncer.purchasedName(ofRealLine: realLine))(language)
        var world = try makeCorridorWorld(speed: .x10, names: names, lineName: mainName, transferLineName: nil)
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: anchor.latitude, longitudeDegrees: anchor.longitude)))
        let mainLineID = LineID(rawValue: 1)
        try setMinimalRuns(for: mainLineID, in: &world)
        try world.recordLineAcquisition(line: mainLineID, realLine: realLine, dailyRiders: 10, tier: .metro)
        // A pattern needs a line without runs; the acquisition needed them.
        try world.setLineRuns(mainLineID, to: [])
        let patternIndex = try world.addLinePattern(mainLineID, calling: [0, 2])
        try world.unassignTrain(Self.trainID)
        try world.assignTrain(Self.trainID, to: mainLineID, pattern: patternIndex)
        try world.setLineTrainsInService(mainLineID, to: TrainsInService(peak: 1, offPeak: 1, low: 1), pattern: patternIndex)
        if let transfer {
            let name = try XCTUnwrap(CabAnnouncer.purchasedName(ofRealLine: transfer))(language)
            let line = try world.createLine(named: name, stops: [Self.stationC, Self.stationA])
            try setMinimalRuns(for: line.id, in: &world)
            try world.recordLineAcquisition(line: line.id, realLine: transfer, dailyRiders: 10, tier: .metro)
        } else if let transferName {
            _ = try world.createLine(named: transferName, stops: [Self.stationC, Self.stationA])
        }
        return world
    }

    private func firstAnnouncement(in world: GameWorld, language: DisplayLanguage) throws -> CabAnnouncement {
        var world = world
        for _ in 0..<900 {
            try world.advance(ticks: 1)
            if let fired = CabAnnouncer.evaluate(
                following: world.train(id: Self.trainID),
                in: world,
                view: .cab,
                language: language,
                compact: false
            ) {
                return fired
            }
        }
        XCTFail("no announcement fired")
        throw CancellationError()
    }

    func testEveryRealLineIsSpokenByItsPurchasedNameInEachSpeechLanguage() throws {
        for language in DisplayLanguage.allCases {
            var world = try makeCorridorWorld(speed: .x10, transferLineName: nil)
            var lines: [(id: LineID, realLine: String)] = []
            for realLine in Self.everyRealLineID {
                let name = try XCTUnwrap(CabAnnouncer.purchasedName(ofRealLine: realLine), realLine)(language)
                let line = try world.createLine(named: name, stops: [Self.stationA, Self.stationC])
                try setMinimalRuns(for: line.id, in: &world)
                try world.recordLineAcquisition(line: line.id, realLine: realLine, dailyRiders: 10, tier: .metro)
                lines.append((line.id, realLine))
            }
            for (lineID, realLine) in lines {
                let line = try XCTUnwrap(world.line(id: lineID))
                let name = try XCTUnwrap(CabAnnouncer.purchasedName(ofRealLine: realLine))
                for speech in CabSpeechLanguage.allCases {
                    let spoken = CabAnnouncer.localizedLineName(of: line, in: world, for: speech)
                    let expected = speech == .jaJP
                        ? CabAnnouncer.spokenJapaneseRouteNames[realLine] ?? name(.japanese)
                        : name(CabAnnouncer.displayLanguage(for: speech))
                    XCTAssertEqual(spoken, expected, "\(realLine) bought in \(language), spoken in \(speech)")
                    switch speech {
                    case .zhTW, .zhHK:
                        XCTAssertFalse(containsLatin(spoken), "\(realLine) \(speech): \(spoken)")
                    case .enUS, .fiFI:
                        XCTAssertFalse(containsHan(spoken) || containsKana(spoken), "\(realLine) \(speech): \(spoken)")
                    case .jaJP:
                        let system = String(realLine.split(separator: ":")[0])
                        if Self.japanSystems.contains(system) {
                            XCTAssertTrue(containsHan(spoken) || containsKana(spoken), "\(realLine) jaJP: \(spoken)")
                        }
                    }
                }
            }
        }
    }

    func testSpokenJapaneseRouteNamesMatchTheMapPacksRoutes() throws {
        let packs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Resources/MapPacks")
        let sources: [String: (pack: String, system: String, route: String)] = [
            "kyushushinkansen:KS2": ("fukuoka", "kyushushinkansen", "九州新幹線"),
        ]
        XCTAssertEqual(Set(sources.keys), Set(CabAnnouncer.spokenJapaneseRouteNames.keys))
        for (realLine, source) in sources {
            let data = try Data(contentsOf: packs.appendingPathComponent("\(source.pack)/station_names.json"))
            let file = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let routes = try XCTUnwrap(file["routes"] as? [String: [String: [String: String]]])
            let japanese = try XCTUnwrap(routes[source.system]?[source.route]?["ja"], realLine)
            XCTAssertEqual(CabAnnouncer.spokenJapaneseRouteNames[realLine], japanese, realLine)
            // Only lines whose spoken route name differs from the game's display Japanese name.
            let gameJapanese = try XCTUnwrap(CabAnnouncer.purchasedName(ofRealLine: realLine))(.japanese)
            XCTAssertFalse(containsKana(gameJapanese) || gameJapanese == japanese, realLine)
        }
        // Decision 1775: Kansai lines that previously relied on spoken overrides now carry their exact Japanese names in the catalog.
        let directSources: [String: (pack: String, system: String, route: String)] = [
            "jrwest:A": ("kansai", "jrwest", "JR 京都・神戶線"),
            "hankyu:HK": ("kansai", "hankyu", "阪急京都本線"),
            "osakametro:M": ("kansai", "osakametro", "御堂筋線"),
        ]
        for (realLine, source) in directSources {
            let data = try Data(contentsOf: packs.appendingPathComponent("\(source.pack)/station_names.json"))
            let file = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let routes = try XCTUnwrap(file["routes"] as? [String: [String: [String: String]]])
            let japanese = try XCTUnwrap(routes[source.system]?[source.route]?["ja"], realLine)
            let gameJapanese = try XCTUnwrap(CabAnnouncer.purchasedName(ofRealLine: realLine))(.japanese)
            XCTAssertEqual(gameJapanese, japanese, realLine)
        }
    }

    func testTaiwanRealExpressAndTransferAreSpokenPerLanguageInEnglishAndJapaneseUI() throws {
        for language in [DisplayLanguage.english, .japanese] {
            let world = try makeRealExpressWorld(
                anchor: (22.6273, 120.3014), names: ("左營", "美麗島", "小港"),
                realLine: "krtc:KR", transfer: "krtc:KO", language: language
            )
            let announcement = try firstAnnouncement(in: world, language: language)
            XCTAssertEqual(announcement.speechLanguages, [.zhTW, .enUS])
            let zh = spokenTexts(announcement, .zhTW)
            let en = spokenTexts(announcement, .enUS)
            XCTAssertEqual(zh.first, "高雄捷運紅線直達車", "\(language)")
            XCTAssertEqual(en.first, "Kaohsiung Metro Red Line Non-stop", "\(language)")
            for text in zh {
                XCTAssertFalse(containsLatin(text) || containsKana(text), "\(language) zh-TW: \(text)")
                XCTAssertFalse(text.contains("直通") || text.hasSuffix("快速"), "\(language) zh-TW: \(text)")
            }
            for text in en {
                XCTAssertFalse(containsHan(text) || containsKana(text), "\(language) en-US: \(text)")
            }
            XCTAssertFalse(announcement.transferLines.isEmpty)
            XCTAssertTrue(zh.contains("高雄捷運橘線"), "\(zh)")
            XCTAssertTrue(en.contains("Kaohsiung Metro Orange Line"), "\(en)")
            // The subtitle stays in the player's language.
            switch language {
            case .english: XCTAssertTrue(announcement.text.contains("Kaohsiung Metro Red Line Non-stop"), announcement.text)
            case .japanese: XCTAssertTrue(announcement.text.contains("高雄MRTレッドライン直通"), announcement.text)
            case .traditionalChinese: break
            }
        }
    }

    func testKansaiAndKyushuRealLinesAreSpokenInJapaneseAndEnglishInChineseUI() throws {
        let kansai = try makeRealExpressWorld(
            anchor: (34.6937, 135.5023), names: ("京都", "新大阪", "大阪"),
            realLine: "jrwest:A", transfer: "jrwest:S", language: .traditionalChinese
        )
        XCTAssertEqual(RailDiscoveryRegion.detect(for: kansai), .kansai)
        let kansaiAnnouncement = try firstAnnouncement(in: kansai, language: .traditionalChinese)
        XCTAssertEqual(kansaiAnnouncement.speechLanguages, [.jaJP, .enUS])
        XCTAssertTrue(kansaiAnnouncement.text.contains("JR 京都・神戶線直達車"), kansaiAnnouncement.text)
        let kansaiJa = spokenTexts(kansaiAnnouncement, .jaJP)
        let kansaiEn = spokenTexts(kansaiAnnouncement, .enUS)
        XCTAssertEqual(kansaiJa.first, "JR京都線・JR神戸線直通")
        XCTAssertEqual(kansaiEn.first, "JR Kyoto and Kobe Lines Non-stop")
        XCTAssertTrue(kansaiAnnouncement.text.contains("關西機場線"), kansaiAnnouncement.text)
        XCTAssertTrue(kansaiJa.contains("関西空港線"), "\(kansaiJa)")
        XCTAssertTrue(kansaiEn.contains("Kansai Airport Line"), "\(kansaiEn)")
        for text in kansaiJa {
            XCTAssertFalse(text.contains("關") || text.contains("戶") || text.contains("直達車"), text)
        }
        for text in kansaiEn {
            XCTAssertFalse(containsHan(text) || containsKana(text), text)
        }

        let kyushu = try makeRealExpressWorld(
            anchor: (33.5902, 130.4207), names: ("博多", "新鳥栖", "武雄溫泉"),
            realLine: "jrkyushu:RK", transfer: "kyushushinkansen:NK", language: .traditionalChinese
        )
        let kyushuAnnouncement = try firstAnnouncement(in: kyushu, language: .traditionalChinese)
        XCTAssertEqual(kyushuAnnouncement.speechLanguages, [.jaJP, .enUS])
        XCTAssertTrue(kyushuAnnouncement.text.contains("海鷗接力號"), kyushuAnnouncement.text)
        let kyushuJa = spokenTexts(kyushuAnnouncement, .jaJP)
        let kyushuEn = spokenTexts(kyushuAnnouncement, .enUS)
        XCTAssertEqual(kyushuJa.first, "リレーかもめ直通")
        XCTAssertEqual(kyushuEn.first, "Relay Kamome Non-stop")
        XCTAssertTrue(kyushuJa.contains("西九州新幹線"), "\(kyushuJa)")
        XCTAssertTrue(kyushuEn.contains("Nishi-Kyushu Shinkansen"), "\(kyushuEn)")
        XCTAssertFalse(kyushuJa.contains { $0.contains("海鷗接力號") })
        for text in kyushuEn {
            XCTAssertFalse(containsHan(text) || containsKana(text), text)
        }
    }

    func testPlayerNamedLinesKeepTheirNamesInEverySpeechLanguage() throws {
        var world = try makeRealExpressWorld(
            anchor: (22.6273, 120.3014), names: ("左營", "美麗島", "小港"),
            realLine: "krtc:KR", transfer: nil, transferName: "我的接駁線", language: .english
        )
        try world.renameLine(LineID(rawValue: 1), to: "Harbour Shuttle")
        let announcement = try firstAnnouncement(in: world, language: .english)
        XCTAssertTrue(announcement.text.contains("Harbour Shuttle Non-stop"), announcement.text)
        XCTAssertEqual(spokenTexts(announcement, .zhTW).first, "Harbour Shuttle直達車")
        XCTAssertEqual(spokenTexts(announcement, .enUS).first, "Harbour Shuttle Non-stop")
        let custom = try XCTUnwrap(world.lines.first { $0.name == "我的接駁線" })
        for speech in CabSpeechLanguage.allCases {
            XCTAssertEqual(CabAnnouncer.localizedLineName(of: custom, in: world, for: speech), "我的接駁線")
        }
    }

    // MARK: - Decision 1776 (Hong Kong zh-HK phrasing without Taiwan express suffixes)

    /// Builds a four-station corridor with an optional acquired `realLine` and
    /// skip-stop `calling` pattern (`[0, 3]` for non-stop, `[0, 1, 3]` for express).
    private func makeFourStationPatternWorld(
        anchor: (latitude: Double, longitude: Double),
        names: (String, String, String, String),
        lineName: String,
        realLine: String?,
        calling: [Int]
    ) throws -> GameWorld {
        let base = try makeWorld(width: 700_000, height: 32_768, balance: 100_000_000, speed: .x10)
        var world = try LineBuilder.line(
            through: [
                PlanPoint(x: 20_000, y: 8_192),
                PlanPoint(x: 220_000, y: 8_192),
                PlanPoint(x: 420_000, y: 8_192),
                PlanPoint(x: 620_000, y: 8_192),
            ],
            in: base
        )
        world.setRealisticOperation(true)
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: anchor.latitude, longitudeDegrees: anchor.longitude)))
        try world.renameStation(StationID(rawValue: 1), to: names.0)
        try world.renameStation(StationID(rawValue: 2), to: names.1)
        try world.renameStation(StationID(rawValue: 3), to: names.2)
        try world.renameStation(StationID(rawValue: 4), to: names.3)
        let mainLineID = LineID(rawValue: 1)
        try world.renameLine(mainLineID, to: lineName)
        if let realLine {
            try setMinimalRuns(for: mainLineID, in: &world)
            try world.recordLineAcquisition(line: mainLineID, realLine: realLine, dailyRiders: 10, tier: .metro)
            try world.setLineRuns(mainLineID, to: [])
        }
        let patternIndex = try world.addLinePattern(mainLineID, calling: calling)
        try world.unassignTrain(Self.trainID)
        try world.assignTrain(Self.trainID, to: mainLineID, pattern: patternIndex)
        try world.setLineTrainsInService(
            mainLineID,
            to: TrainsInService(peak: 1, offPeak: 1, low: 1),
            pattern: patternIndex
        )
        return world
    }

    func testHongKongCantoneseAnnouncementsOmitTaiwanExpressSuffixesWhileTaiwanPreservesThem() throws {
        let hkAnchor = (latitude: 22.2819, longitude: 114.1589)
        let mtrCases: [(realLine: String, expectedHK: String, stops: (String, String, String, String))] = [
            ("hkmtr:AEL", "機場快綫", ("香港", "九龍", "青衣", "博覽館")),
            ("hkmtr:TCL", "東涌綫", ("香港", "青衣", "欣澳", "東涌")),
            ("hkmtr:SIL", "南港島綫", ("金鐘", "海洋公園", "黃竹坑", "海怡半島")),
            ("hkmtr:DRL", "迪士尼綫", ("欣澳", "中站甲", "中站乙", "迪士尼")),
            ("hkmtr:EAL_LMC", "東鐵綫（落馬洲）", ("紅磡", "沙田", "上水", "落馬洲")),
            ("hkmtr:TKL_LHP", "將軍澳綫（康城）", ("北角", "油塘", "將軍澳", "康城")),
        ]

        // Both 2-stop non-stop ([0, 3]) and multi-stop express ([0, 1, 3]) in Hong Kong
        // keep clean MTR Cantonese line names without Taiwan's 「直達車」/「快速列車」.
        for calling in [[0, 3], [0, 1, 3]] {
            for item in mtrCases {
                for uiLang in [DisplayLanguage.traditionalChinese, .english] {
                    let boughtName = try XCTUnwrap(CabAnnouncer.purchasedName(ofRealLine: item.realLine))(uiLang)
                    let world = try makeFourStationPatternWorld(
                        anchor: hkAnchor,
                        names: item.stops,
                        lineName: boughtName,
                        realLine: item.realLine,
                        calling: calling
                    )
                    XCTAssertEqual(RailDiscoveryRegion.detect(for: world), .hongKong)
                    let announcement = try firstAnnouncement(in: world, language: uiLang)
                    XCTAssertEqual(announcement.speechLanguages, [.zhHK, .enUS])
                    let hkSpoken = spokenTexts(announcement, .zhHK)
                    XCTAssertEqual(hkSpoken, [item.expectedHK], "\(item.realLine) calling=\(calling) ui=\(uiLang)")
                    for text in hkSpoken {
                        XCTAssertFalse(text.contains("直達車"), "\(item.realLine): \(text)")
                        XCTAssertFalse(text.contains("快速列車"), "\(item.realLine): \(text)")
                    }
                    XCTAssertTrue(announcement.segments.contains(.phrase(.zhHkGreeting)))
                    XCTAssertTrue(announcement.segments.contains(.phrase(.zhHkWelcomeAboard)))
                }
            }

            // Custom player lines on the Hong Kong map also omit Taiwan's express suffixes in zh-HK.
            let customHK = try makeFourStationPatternWorld(
                anchor: hkAnchor,
                names: ("香港", "九龍", "荃灣", "屯門"),
                lineName: "西九龍綫",
                realLine: nil,
                calling: calling
            )
            let customAnnouncement = try firstAnnouncement(in: customHK, language: .traditionalChinese)
            XCTAssertEqual(spokenTexts(customAnnouncement, .zhHK), ["西九龍綫"])
        }

        // Taiwan zh-TW announcements preserve both 「直達車」 (non-stop) and 「快速列車」 (express).
        let twAnchor = (latitude: 25.0478, longitude: 121.5170)
        let twNonStop = try makeFourStationPatternWorld(
            anchor: twAnchor,
            names: ("台北車站", "新北產業園區", "長庚醫院", "機場第一航廈站"),
            lineName: "桃園機場捷運",
            realLine: "tymc:A",
            calling: [0, 3]
        )
        let twNonStopAnn = try firstAnnouncement(in: twNonStop, language: .english)
        XCTAssertEqual(twNonStopAnn.speechLanguages, [.zhTW, .enUS])
        XCTAssertEqual(spokenTexts(twNonStopAnn, .zhTW), ["桃園機場捷運直達車"])
        XCTAssertEqual(spokenTexts(twNonStopAnn, .enUS), ["Taoyuan Airport MRT Non-stop"])

        let twExpress = try makeFourStationPatternWorld(
            anchor: twAnchor,
            names: ("台北車站", "新北產業園區", "長庚醫院", "機場第一航廈站"),
            lineName: "桃園機場捷運",
            realLine: "tymc:A",
            calling: [0, 1, 3]
        )
        let twExpressAnn = try firstAnnouncement(in: twExpress, language: .traditionalChinese)
        XCTAssertEqual(twExpressAnn.speechLanguages, [.zhTW, .enUS])
        XCTAssertEqual(spokenTexts(twExpressAnn, .zhTW), ["桃園機場捷運快速列車"])
        XCTAssertEqual(spokenTexts(twExpressAnn, .enUS), ["Taoyuan Airport MRT Express"])
    }
}
