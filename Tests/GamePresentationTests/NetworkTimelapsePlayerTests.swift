@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1916: the timelapse's player: the history the books give, the
/// calendar, the bookmarks, the card's figures and how the map is framed.
final class NetworkTimelapsePlayerTests: XCTestCase {
    private static let metre = WorldCoordinate.unitsPerMetre
    private static let day = GameTime.secondsPerDay

    private static func point(_ x: Int64, _ y: Int64) -> PlanPoint { PlanPoint(x: x * metre, y: y * metre) }

    // MARK: - Worlds and films

    /// A managed game with one line of the player's own whose first train is
    /// out (unless `isOut` is false), on its first day.
    private func runningWorld(_ mode: EconomyMode = .management, stations: Int64 = 2, isOut: Bool = true) throws -> GameWorld {
        var world = GameWorld.newGame()
        world.setEconomyMode(mode)
        world.setSpeed(.normal)
        let middle = PlanPoint(x: world.bounds.width / 2, y: world.bounds.height / 2)
        world = try LineBuilder.line(
            through: (0..<stations).map { PlanPoint(x: middle.x + (1_200 * $0 - 600) * Self.metre, y: middle.y) }, in: world
        )
        guard isOut else { return world }
        let id = try XCTUnwrap(world.lines.first?.id)
        for _ in 0..<240 where world.line(id: id)?.lastDispatch == nil { try world.advance(ticks: 1) }
        XCTAssertNotNil(world.line(id: id)?.lastDispatch)
        return world
    }

    /// `world` later on game day `day`, its clock only: nothing runs.
    private func later(_ world: GameWorld, day: Int64) -> GameWorld {
        var world = world
        world.clock = GameClock(now: GameTime(seconds: day * Self.day + 3_600))
        if world.accounts.openedAt != nil { world.accounts.openedAt = world.clock.now }
        return world
    }

    /// `world` with every asset of `kind` (and `owner`, if given) bought on `day`.
    private func dated(_ world: GameWorld, _ kind: AssetRecord.Kind, owner: Int? = nil, day: Int64) -> GameWorld {
        var world = world
        world.accounts.assets = world.accounts.assets.map { asset in
            guard asset.kind == kind, owner == nil || asset.owner == owner else { return asset }
            return AssetRecord(kind: asset.kind, owner: asset.owner, cars: asset.cars, acquired: GameTime(seconds: day * Self.day), cost: asset.cost)
        }
        return world
    }

    private func frame(
        _ day: Int64, stations: Int = 0, daily: Int64 = 0, total: Int64 = 0, lines: [TimelapseLine] = [], milestones: [TimelapseMilestone] = []
    ) -> TimelapseFrame {
        TimelapseFrame(day: day, stations: stations, dailyRiders: daily, totalRiders: total, lines: lines, milestones: milestones)
    }

    private func line(_ id: Int, length: Int64) -> TimelapseLine {
        TimelapseLine(id: LineID(rawValue: id), color: nil, paths: [[Self.point(0, Int64(id) * 1_000), Self.point(length, Int64(id) * 1_000)]])
    }

    /// A recorded film of 40 days: a line of 2 km on day 10, one of 3 km on
    /// day 20, 12 stations by then, the first 10,000 riders on day 40.
    private func recordedPlayer() throws -> NetworkTimelapsePlayerState {
        let first = line(1, length: 2_000), second = line(2, length: 3_000)
        let record = NetworkTimelapse(frames: [
            frame(0),
            frame(10, stations: 2, lines: [first], milestones: [.opened(first.id)]),
            frame(20, stations: 12, daily: 500, total: 4_000, lines: [first, second], milestones: [.bought(second.id)]),
            frame(40, stations: 12, daily: 900, total: 12_000, lines: [first, second], milestones: [.riders(10_000)]),
        ])
        let history = TimelapseHistory(world: later(GameWorld.newGame(), day: 40), record: record)
        XCTAssertEqual(history.timelapse, record, "the record's own days are played as they are")
        return try XCTUnwrap(NetworkTimelapsePlayerState(history))
    }

    // MARK: - The history from the books

    func testTheBooksGiveTheDaysBeforeAnyRecord() throws {
        var world = later(try runningWorld(), day: 100)
        let line = try XCTUnwrap(world.lines.first)
        let stops = line.stops.map(\.rawValue)
        world = dated(world, .track, day: 28)
        world = dated(world, .station, owner: stops[0], day: 28)
        world = dated(world, .station, owner: stops[1], day: 35)
        world = dated(world, .train, day: 50)
        let before = world
        let history = TimelapseHistory(world: world)
        XCTAssertEqual(world, before)
        let frames = history.timelapse.frames
        XCTAssertEqual(frames.first?.day, 0)
        XCTAssertEqual(frames.last?.day, 100)
        for frame in frames {
            XCTAssertEqual(frame.stations, frame.day < 28 ? 0 : frame.day < 35 ? 1 : 2, "day \(frame.day)")
            XCTAssertEqual(frame.lines.map(\.id), frame.day < 35 ? [] : [line.id], "a line runs once it has two stations: day \(frame.day)")
        }
        XCTAssertEqual(frames.first { $0.day == 35 }?.milestones, [.opened(line.id)])
        XCTAssertEqual(history.trains(on: 49), 0)
        XCTAssertEqual(history.trains(on: 50), line.assignedTrains.count)
        XCTAssertGreaterThan(line.assignedTrains.count, 0)
        var unrecorded = world
        unrecorded.accounts.assets.removeAll { $0.kind == .train }
        XCTAssertNil(TimelapseHistory(world: unrecorded).trains(on: 50), "a train without a day is not guessed at")
        XCTAssertEqual(TimelapseHistory(world: unrecorded).trains(on: 100), line.assignedTrains.count, "today's are known")

        // Today's frame is the one the record would take.
        var taken = NetworkTimelapse()
        XCTAssertTrue(taken.capture(world))
        XCTAssertEqual(frames.last?.lines, taken.frames[0].lines)
        XCTAssertEqual(frames.last?.stations, taken.frames[0].stations)
    }

    /// A line made longer is drawn as long as it was each day.
    func testALineGrowsWithItsTrack() throws {
        var world = later(try runningWorld(stations: 3), day: 60)
        // The line's track in two halves, the farther one laid later.
        let edges = LineMap(world: world).stretches.compactMap { stretch -> Int? in
            if case .edge(let number) = stretch.edge { number } else { nil }
        }
        XCTAssertGreaterThan(Set(edges).count, 1, "the line runs over several edges")
        world = dated(world, .track, day: 5)
        world = dated(world, .station, day: 5)
        world = dated(world, .track, owner: try XCTUnwrap(edges.max()), day: 30)
        let frames = TimelapseHistory(world: world).timelapse.frames
        func metres(_ day: Int64) throws -> Double {
            let line = try XCTUnwrap(frames.first { $0.day == day }?.lines.first)
            return line.paths.reduce(0) { $0 + TimelapseGeometry.length($1) } / Double(Self.metre)
        }
        XCTAssertLessThan(try metres(5), try metres(30))
        XCTAssertEqual(try metres(30), try metres(60))
    }

    func testABoughtLineIsDrawnFromTheDayItWasBought() throws {
        var world = try runningWorld(isOut: false)
        let id = try XCTUnwrap(world.lines.first?.id)
        world = later(world, day: 12)
        let times = [LineRunTime(arrival: 30_000, departure: 30_000), LineRunTime(arrival: 30_600, departure: 30_600)]
        try world.setLineRuns(id, to: [LineRun(from: 0, to: 1, times: times)])
        try world.recordLineAcquisition(line: id, realLine: "tra:PINGXI", dailyRiders: 1)
        world = later(world, day: 30)
        let history = TimelapseHistory(world: world)
        let first = try XCTUnwrap(history.timelapse.frames.first { !$0.lines.isEmpty })
        XCTAssertEqual(first.day, 12)
        XCTAssertEqual(first.milestones, [.bought(id)])
        let player = try XCTUnwrap(NetworkTimelapsePlayerState(history))
        XCTAssertEqual(player.bookmarks.filter { $0.day == 12 }.map(\.kind), [.firstLine, .firstPurchase])
    }

    func testARecordTakesOverFromTheBooks() throws {
        let world = later(try runningWorld(), day: 90)
        let recorded = [frame(50, stations: 7, lines: [line(9, length: 500)]), frame(60, stations: 8, lines: [line(9, length: 500)])]
        let frames = TimelapseHistory(world: world, record: NetworkTimelapse(frames: recorded + [frame(95, stations: 99)])).timelapse.frames
        XCTAssertEqual(frames.filter { (50...60).contains($0.day) }, recorded)
        XCTAssertTrue(frames.contains { $0.day < 50 }, "the days before it are the books'")
        XCTAssertEqual(frames.last?.day, 90, "and today closes it; a day still to come is no part of it")
        XCTAssertEqual(frames.last?.stations, 2)
        XCTAssertFalse(frames.contains { $0.day > 60 && $0.day < 90 })
    }

    func testALongGameStaysWithinTheRecordsLimit() throws {
        let frames = TimelapseHistory(world: later(try runningWorld(), day: 36_500)).timelapse.frames
        XCTAssertLessThanOrEqual(frames.count, TimelapseCapturePolicy.standard.maximumFrames)
        XCTAssertEqual(frames.first?.day, 0)
        XCTAssertEqual(frames.last?.day, 36_500)
        let gaps = zip(frames, frames.dropFirst()).map { $1.day - $0.day }
        XCTAssertLessThan(try XCTUnwrap(gaps.max()), 1_500, "evenly spread")
    }

    func testThereIsNothingToPlayWithoutALineOrADay() throws {
        XCTAssertNil(NetworkTimelapsePlayerState(TimelapseHistory(world: GameWorld.newGame())))
        XCTAssertNil(NetworkTimelapsePlayerState(TimelapseHistory(world: later(GameWorld.newGame(), day: 50))), "no line")
        XCTAssertNil(NetworkTimelapsePlayerState(TimelapseHistory(world: try runningWorld())), "only today")
        let free = later(try runningWorld(.free), day: 50)
        XCTAssertNil(NetworkTimelapsePlayerState(TimelapseHistory(world: free)), "free play keeps no days")
        let words = NetworkTimelapsePlayerState.emptyText(for: free, in: .english)
        XCTAssertNotEqual(words, NetworkTimelapsePlayerState.emptyText(for: GameWorld.newGame(), in: .english))
    }

    /// A second track beside a line's first makes it double track from the
    /// day it is there, and no longer: a double track counts once.
    @MainActor
    func testTheFirstDoubleTrackIsFoundOnItsDay() throws {
        var single = later(try runningWorld(), day: 40)
        single = dated(dated(single, .station, day: 3), .track, day: 3)
        XCTAssertNil(TimelapseHistory(world: single).doubleTrackDay)

        // As a player builds one (DoubleTrackDeadlockTests): drawn double,
        // a platform near each end, a line between them.
        let y: Int64 = 40_000, west: Int64 = 20_000, east = west + 3_000 * Self.metre
        var start = GameWorld.newGame(rules: .simple)
        start.setSpeed(.normal)
        let session = GameSession(world: start, language: .english)
        session.selectTool(.network)
        session.networkBuildsDouble = true
        session.tapNetwork(at: PlanPoint(x: west, y: y), reach: 16)
        session.tapNetwork(at: PlanPoint(x: east, y: y), reach: 16)
        session.buildNetworkTrack()
        session.setNetworkMode(.platform)
        for x in [west + 2_000, east - 2_000] {
            session.platformStationID = nil
            session.tapNetwork(at: PlanPoint(x: x, y: y), reach: 64)
            session.addNetworkPlatform()
        }
        session.selectTool(.select)
        for station in session.world.stations {
            session.selectStation(station.id)
            session.addSelectedStationToLineDraft()
        }
        session.createLineFromDraft()
        var world = session.world
        let id = try XCTUnwrap(world.lines.first?.id, session.message?.text ?? "")
        for _ in 0..<GameTime.minutesPerDay where world.line(id: id)?.hasRun == false { try world.advance(ticks: 1) }
        XCTAssertEqual(world.line(id: id)?.hasRun, true)
        // Out, its one train takes the other track, 5 m north, from the
        // platform on this one over the station's crossover (decision
        // 2574), so the second track laid later is the main between the
        // stations' crossovers.
        var second = 0
        world = later(world, day: 60)
        world = dated(dated(world, .station, day: 4), .track, day: 4)
        for edge in world.network.edges {
            guard case .edge(let number) = edge.id, let points = world.trackGeometry(of: edge.id)?.points else { continue }
            if points.allSatisfy({ $0.y == y }), edge.length > 2_000 * Self.metre {
                world = dated(world, .track, owner: number, day: 33)
                second += 1
            }
        }
        XCTAssertEqual(second, 1)
        let history = TimelapseHistory(world: world)
        XCTAssertEqual(history.doubleTrackDay, 33)
        let player = try XCTUnwrap(NetworkTimelapsePlayerState(history))
        XCTAssertEqual(player.bookmarks.map(\.kind), [.firstLine, .firstDoubleTrack])
        func metres(_ day: Int64) -> Int64 { player.routeMetres(at: player.playback.moment(at: player.progress(reaching: day))) }
        XCTAssertGreaterThan(metres(4), 2_500)
        XCTAssertEqual(Double(metres(4)), Double(metres(60)), accuracy: 100)
    }

    // MARK: - Playing

    func testPlayingRunsToTheEndAndThenStartsAgain() throws {
        var player = try recordedPlayer()
        let length = player.playback.duration
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.progress(at: 1_000), 0)
        player.play(at: 1_000)
        XCTAssertEqual(player.progress(at: 999), 0, "a clock a moment behind does not run backwards")
        XCTAssertEqual(player.progress(at: 1_000 + length / 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(player.remaining(at: 1_000 + length / 2), length / 2, accuracy: 1e-9)
        XCTAssertEqual(player.progress(at: 1_000 + 5 * length), 1)
        player.pause(at: 1_000 + length / 4)
        XCTAssertEqual(player.progress(at: 9_999), 0.25, accuracy: 1e-9, "paused, it stands")
        player.togglePlaying(at: 2_000)
        XCTAssertEqual(player.progress(at: 2_000 + length / 4), 0.5, accuracy: 1e-9)
        player.finish()
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.moment(at: 0).day, player.lastDay)
        player.togglePlaying(at: 3_000)
        XCTAssertEqual(player.progress(at: 3_000), 0, "from the start again")
    }

    func testTheSpeedChangesWithoutAJump() throws {
        var player = try recordedPlayer()
        let length = player.playback.duration
        XCTAssertEqual(NetworkTimelapsePlayerState.Speed.allCases.map(\.text), ["1×", "2×", "4×", "8×"])
        player.play(at: 0)
        for speed in NetworkTimelapsePlayerState.Speed.allCases {
            let now = length / 100 * Double(speed.rawValue)
            let before = player.progress(at: now)
            player.setSpeed(speed, at: now)
            XCTAssertEqual(player.progress(at: now), before, accuracy: 1e-9)
            XCTAssertEqual(player.progress(at: now + length / 100), before + Double(speed.rawValue) / 100, accuracy: 1e-9)
        }
        player.pause(at: 0)
        player.setSpeed(.normal, at: 50)
        XCTAssertFalse(player.isPlaying)
    }

    // MARK: - The calendar

    func testEveryDayCanBeReached() throws {
        var player = try recordedPlayer()
        XCTAssertEqual(player.firstDay, 0)
        XCTAssertEqual(player.lastDay, 40)
        for day in player.firstDay...player.lastDay {
            player.scrub(toDay: day, at: 0)
            XCTAssertEqual(player.moment(at: 0).day, day)
        }
        // A frame's own day shows it whole.
        for frame in player.playback.frames {
            player.scrub(toDay: frame.day, at: 0)
            XCTAssertEqual(player.moment(at: 0).frame, frame)
        }
        player.scrub(toDay: 1_000, at: 0)
        XCTAssertEqual(player.moment(at: 0).day, 40)
        player.scrub(toDay: -5, at: 0)
        XCTAssertEqual(player.progress(at: 0), 0)
    }

    func testLettingGoOfTheTimelinePlaysOnOnlyIfItWasPlaying() throws {
        var player = try recordedPlayer()
        player.play(at: 0)
        player.beginScrubbing(at: 0.2)
        XCTAssertFalse(player.isPlaying, "held")
        player.scrub(toDay: 20, at: 0.5)
        player.endScrubbing(at: 1)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.moment(at: 1).frame.day, 20)

        player.beginScrubbing(at: 1)
        player.scrub(toDay: 40, at: 2)
        player.endScrubbing(at: 2)
        XCTAssertFalse(player.isPlaying, "left at today, there is no more to play")
        player.play(at: 3)
        XCTAssertEqual(player.progress(at: 3), 0, "and play starts over")

        player.pause(at: 3)
        player.beginScrubbing(at: 4)
        player.scrub(toDay: 10, at: 4)
        player.endScrubbing(at: 5)
        XCTAssertFalse(player.isPlaying)

        // VoiceOver moves it without taking hold.
        player.play(at: 5)
        player.scrub(toDay: 20, at: 6)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.moment(at: 6).frame.day, 20)
    }

    // MARK: - Bookmarks

    func testBookmarksAreInOrderAndJumpToTheirDay() throws {
        var player = try recordedPlayer()
        XCTAssertEqual(player.bookmarks.map(\.kind), [.firstLine, .stations(10), .riders(10_000)])
        XCTAssertEqual(player.bookmarks.map(\.day), [10, 20, 40])
        XCTAssertEqual(Set(player.bookmarks.map(\.id)).count, player.bookmarks.count)
        player.play(at: 0)
        for (index, bookmark) in player.bookmarks.enumerated() {
            player.jump(to: bookmark)
            XCTAssertFalse(player.isPlaying)
            let moment = player.moment(at: 7)
            XCTAssertEqual(moment.frame.day, bookmark.day)
            XCTAssertEqual(player.reached(at: moment), Array(player.bookmarks.prefix(index + 1)))
        }
        player.scrub(toDay: 0, at: 0)
        XCTAssertEqual(player.reached(at: player.moment(at: 0)), [])
    }

    func testAFrameThatPassesTwoCountsHasTheLargerOnly() throws {
        let own = line(1, length: 1_000)
        let record = NetworkTimelapse(frames: [
            frame(0, stations: 9, lines: [own]), frame(5, stations: 60, lines: [own]), frame(6, stations: 60, lines: [own]),
            frame(7, stations: 20, lines: [own]), frame(8, stations: 100, lines: [own]),
        ])
        let player = try XCTUnwrap(NetworkTimelapsePlayerState(TimelapseHistory(world: later(GameWorld.newGame(), day: 8), record: record)))
        XCTAssertEqual(player.bookmarks.map(\.kind), [.firstLine, .stations(50), .stations(100)])
    }

    // MARK: - The card

    func testTheFiguresFollowTheCalendar() throws {
        var player = try recordedPlayer()
        func values(on day: Int64) -> [String] {
            player.scrub(toDay: day, at: 0)
            return player.figures(at: player.moment(at: 0), in: .english).map(\.value)
        }
        XCTAssertEqual(values(on: 0), ["0.0 km", "0", "0", "0"])
        XCTAssertEqual(values(on: 10), ["2.0 km", "2", "0", "0"])
        XCTAssertEqual(values(on: 20), ["5.0 km", "12", "0", "500"])
        XCTAssertEqual(values(on: 40), ["5.0 km", "12", "0", "900"])
        // Between two frames the length runs on with the line fading in.
        player.scrub(toDay: 15, at: 0)
        let between = player.routeMetres(at: player.moment(at: 0))
        XCTAssertGreaterThan(between, 2_000)
        XCTAssertLessThan(between, 5_000)
    }

    func testRidersOlderThanTheAccountsAreNotKnown() throws {
        var world = later(try runningWorld(), day: 2_000)
        world.accounts.days = [DayAccount(day: 1_999)]
        world = dated(world, .track, day: 50)
        let player = try XCTUnwrap(NetworkTimelapsePlayerState(TimelapseHistory(world: world)))
        func riders(_ day: Int64) -> String? {
            let moment = player.playback.moment(at: player.progress(reaching: day))
            return player.figures(at: moment, in: .english).first { $0.kind == .riders }?.value
        }
        XCTAssertEqual(riders(100), "—", "no data is not 0")
        XCTAssertEqual(riders(2_000), "0")
    }

    func testEveryWordIsInThreeLanguages() throws {
        let player = try recordedPlayer()
        let moment = player.moment(at: 0)
        let kinds: [TimelapseBookmark.Kind] = [.firstLine, .firstPurchase, .firstDoubleTrack, .stations(100), .riders(1_000_000)]
        func words(_ language: DisplayLanguage) -> [String] {
            kinds.map { TimelapseBookmark(kind: $0, day: 0).title(in: language) } + player.figures(at: moment, in: language).map(\.label)
                + [NetworkTimelapsePlayerState.dayText(1_233, in: language), NetworkTimelapsePlayerState.emptyText(for: GameWorld.newGame(), in: language)]
        }
        for (english, (chinese, japanese)) in zip(words(.english), zip(words(.traditionalChinese), words(.japanese))) {
            XCTAssertEqual(Set([english, chinese, japanese]).count, 3, english)
        }
        XCTAssertEqual(NetworkTimelapsePlayerState.dayText(0, in: .traditionalChinese), "第 1 天")
        XCTAssertEqual(NetworkTimelapsePlayerState.dayText(1_233, in: .english), "Day 1,234")
    }

    // MARK: - The clean view and the layout

    func testTheCleanViewChangesNothingElse() throws {
        var player = try recordedPlayer()
        player.play(at: 0)
        player.hideInterface()
        XCTAssertTrue(player.hidesInterface)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.progress(at: 1), 1 / player.playback.duration, accuracy: 1e-9)
        player.showInterface()
        XCTAssertFalse(player.hidesInterface)
        XCTAssertTrue(player.isPlaying)
    }

    func testTheNetworkIsFramedInWhatTheCardAndControlsLeave() throws {
        let region = try recordedPlayer().region
        let screens: [(ScreenSize, TimelapsePlayerLayout.Insets)] = [
            (ScreenSize(width: 402, height: 874), .init(top: 240, bottom: 280)),
            (ScreenSize(width: 874, height: 402), .init(top: 60, leading: 330, bottom: 150)),
            (ScreenSize(width: 1_032, height: 1_376), .init(top: 220, bottom: 240)),
            (ScreenSize(width: 402, height: 874), .init()),
        ]
        for (size, insets) in screens {
            let projection = PostcardProjection(region: TimelapsePlayerLayout.framed(region, in: size, insets: insets), size: size)
            let start = projection.screenPoint(worldX: region.minX, worldY: region.minY)
            let end = projection.screenPoint(worldX: region.maxX, worldY: region.maxY)
            XCTAssertGreaterThanOrEqual(start.x, insets.leading - 0.01)
            XCTAssertGreaterThanOrEqual(start.y, insets.top - 0.01)
            XCTAssertLessThanOrEqual(end.x, size.width - insets.trailing + 0.01)
            XCTAssertLessThanOrEqual(end.y, size.height - insets.bottom + 0.01)
            XCTAssertTrue(abs(end.x - start.x - (size.width - insets.leading - insets.trailing)) < 0.01
                || abs(end.y - start.y - (size.height - insets.top - insets.bottom)) < 0.01, "as large as it goes")
        }
    }

    /// With the largest text the card and the controls stop growing, and the
    /// network keeps its share of the screen.
    func testTheLargestTextLeavesRoomForTheNetwork() throws {
        for (width, height, isCompact) in [(375.0, 667.0, false), (402, 874, false), (667, 375, true), (874, 402, true)] {
            let tallest = TimelapsePlayerLayout.tallest(height: height, isCompact: isCompact)
            XCTAssertLessThanOrEqual(tallest.card + tallest.controls, height * 0.9, "both fit on the screen")
            if isCompact {
                XCTAssertLessThan(TimelapsePlayerLayout.compactCardWidth, width / 2)
            } else {
                XCTAssertGreaterThan(height - tallest.card - tallest.controls, height * 0.3)
            }
        }
        // Even covered whole, the map still shows the network.
        let region = try recordedPlayer().region
        let size = ScreenSize(width: 400, height: 800)
        let framed = TimelapsePlayerLayout.framed(region, in: size, insets: .init(top: 500, bottom: 500))
        let scale = size.height / framed.height
        XCTAssertGreaterThan(scale, 0)
        XCTAssertLessThanOrEqual(region.height * scale, 0.3 * 800 + 0.01)
        XCTAssertEqual((framed.minY + framed.maxY) / 2, (region.minY + region.maxY) / 2, accuracy: 1)
    }
}
