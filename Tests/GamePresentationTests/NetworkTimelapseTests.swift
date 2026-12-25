import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1886: the network's timelapse: when a frame is taken, how many
/// are kept, the lines' shapes, how small it is written, its file and how
/// it plays.
final class NetworkTimelapseTests: XCTestCase {
    private static let metre = WorldCoordinate.unitsPerMetre
    private static let day = GameTime.secondsPerDay

    private static func point(_ x: Int64, _ y: Int64) -> PlanPoint { PlanPoint(x: x * metre, y: y * metre) }

    /// A new game with one line of the player's own, 1,200 m long, its
    /// train not sent out yet.
    private func lineWorld() throws -> GameWorld {
        var start = GameWorld.newGame()
        start.setSpeed(.normal)
        let middle = PlanPoint(x: start.bounds.width / 2, y: start.bounds.height / 2)
        return try LineBuilder.line(
            through: [PlanPoint(x: middle.x - 600 * Self.metre, y: middle.y), PlanPoint(x: middle.x + 600 * Self.metre, y: middle.y)], in: start
        )
    }

    /// `world` later on game day `day`, its clock only: nothing runs.
    private func later(_ world: GameWorld, day: Int64) -> GameWorld {
        var world = world
        world.clock = GameClock(now: GameTime(seconds: day * Self.day + 3_600))
        if world.accounts.openedAt != nil { world.accounts.openedAt = world.clock.now }
        return world
    }

    private func frame(
        _ day: Int64, stations: Int = 0, daily: Int64 = 0, total: Int64 = 0, lines: [TimelapseLine] = [], milestones: [TimelapseMilestone] = []
    ) -> TimelapseFrame {
        TimelapseFrame(day: day, stations: stations, dailyRiders: daily, totalRiders: total, lines: lines, milestones: milestones)
    }

    private func line(_ id: Int, _ paths: [[PlanPoint]], color: LineColor? = nil) -> TimelapseLine {
        TimelapseLine(id: LineID(rawValue: id), color: color, paths: paths)
    }

    // MARK: - When a frame is taken

    func testAFrameIsTakenEveryTenDaysAndNotBetween() {
        let world = GameWorld.newGame()
        var timelapse = NetworkTimelapse()
        var taken: [Int64] = []
        for day in Int64(0)...35 where timelapse.capture(later(world, day: day)) { taken.append(day) }
        XCTAssertEqual(taken, [0, 10, 20, 30])
        XCTAssertEqual(timelapse.frames.map(\.day), taken)
        XCTAssertFalse(timelapse.capture(later(world, day: 30)), "the same day again")
        XCTAssertTrue(timelapse.frames.allSatisfy { $0.milestones.isEmpty && $0.lines.isEmpty })
    }

    func testALineIsTakenAtOnceOnceItsFirstTrainIsOut() throws {
        var world = try lineWorld()
        let id = try XCTUnwrap(world.lines.first?.id)
        var timelapse = NetworkTimelapse()
        XCTAssertTrue(timelapse.capture(world))
        XCTAssertEqual(timelapse.frames[0].lines, [], "built, not running yet")
        XCTAssertEqual(timelapse.frames[0].stations, 2)

        for _ in 0..<240 where world.line(id: id)?.lastDispatch == nil { try world.advance(ticks: 1) }
        XCTAssertNotNil(world.line(id: id)?.lastDispatch)
        // Three days on, long before the next frame is due.
        XCTAssertTrue(timelapse.capture(later(world, day: 3)))
        XCTAssertEqual(timelapse.frames.map(\.day), [0, 3])
        XCTAssertEqual(timelapse.frames[1].milestones, [.opened(id)])
        let drawn = try XCTUnwrap(timelapse.frames[1].lines.first)
        XCTAssertEqual(drawn.paths.count, 1)
        XCTAssertEqual(drawn.paths[0].count, 2, "a straight line needs its two ends only")
        XCTAssertEqual(TimelapseGeometry.length(drawn.paths[0]) / Double(Self.metre), 1_200, accuracy: 100)

        // Once is enough; the next is ten days after it.
        XCTAssertFalse(timelapse.capture(later(world, day: 4)))
        XCTAssertTrue(timelapse.capture(later(world, day: 13)))
        XCTAssertEqual(timelapse.frames[2].milestones, [])
    }

    func testABoughtLineIsTakenAtOnceAndOnlyOnce() throws {
        var world = try lineWorld()
        let id = try XCTUnwrap(world.lines.first?.id)
        var timelapse = NetworkTimelapse()
        timelapse.capture(world)
        // A real line runs by a timetable, its first train tomorrow.
        let times = [LineRunTime(arrival: 30_000, departure: 30_000), LineRunTime(arrival: 30_600, departure: 30_600)]
        try world.setLineRuns(id, to: [LineRun(from: 0, to: 1, times: times)])
        let before = world
        try world.recordLineAcquisition(line: id, realLine: "tra:PINGXI", dailyRiders: 1)

        // The next day, long before a frame is due.
        XCTAssertTrue(timelapse.capture(later(world, day: 1)))
        XCTAssertEqual(timelapse.frames.map(\.day), [0, 1])
        XCTAssertEqual(timelapse.frames[1].milestones, [.bought(id)])
        XCTAssertEqual(timelapse.frames[1].lines.map(\.id), [id], "a bought line is drawn from the day it is bought")
        XCTAssertFalse(timelapse.capture(later(world, day: 1)))
        XCTAssertFalse(timelapse.capture(later(world, day: 2)), "its first train is no second milestone")

        // Taken back the same day, it is out of the picture again; bought
        // again, back in it.
        XCTAssertTrue(timelapse.capture(later(before, day: 1)))
        XCTAssertEqual(timelapse.frames.map(\.day), [0, 1])
        XCTAssertEqual(timelapse.frames[1].lines, [])
        XCTAssertEqual(timelapse.frames[1].milestones, [])
        XCTAssertTrue(timelapse.capture(later(world, day: 1)))
        XCTAssertEqual(timelapse.frames[1].milestones, [.bought(id)])

        // On the very first day the one frame there takes the milestone,
        // and a game that begins its record with lines has none.
        var first = NetworkTimelapse()
        first.capture(before)
        XCTAssertTrue(first.capture(world))
        XCTAssertEqual(first.frames.map(\.milestones), [[.bought(id)]])
        var late = NetworkTimelapse()
        XCTAssertTrue(late.capture(world))
        XCTAssertFalse(late.capture(world))
        XCTAssertEqual(late.frames.map(\.milestones), [[]])
    }

    func testRidersMakeAMilestoneAtEachPowerOfTen() {
        func reached(_ total: Int64) -> Int64? { TimelapseMilestone.riders(reachedBy: total) }
        XCTAssertNil(reached(0))
        XCTAssertNil(reached(9_999))
        XCTAssertEqual(reached(10_000), 10_000)
        XCTAssertEqual(reached(99_999), 10_000)
        XCTAssertEqual(reached(100_000), 100_000)
        XCTAssertEqual(reached(123_456_789), 100_000_000)
        XCTAssertEqual(reached(.max), 1_000_000_000_000_000_000)
    }

    /// The riders of each day are counted once, whatever days the frames
    /// fall on.
    func testRidersAddUpAsTheAccountsDo() throws {
        var world = try lineWorld()
        world.setEconomyMode(.management)
        var timelapse = NetworkTimelapse()
        for _ in 0..<(5 * 24) {
            try world.advance(ticks: 60)
            timelapse.capture(world, policy: TimelapseCapturePolicy(interval: 2))
        }
        let days = world.accounts.days
        let last = try XCTUnwrap(timelapse.frames.last)
        XCTAssertGreaterThan(timelapse.frames.count, 2)
        XCTAssertGreaterThan(last.totalRiders, 0)
        for frame in timelapse.frames {
            XCTAssertEqual(frame.totalRiders, days.filter { $0.day < frame.day }.reduce(0) { $0 + $1.fareTrips })
            XCTAssertEqual(frame.dailyRiders, days.first { $0.day == frame.day - 1 }?.fareTrips ?? 0)
        }
    }

    func testAnOlderSaveReadBackDropsTheFramesAfterIt() {
        let world = GameWorld.newGame()
        var timelapse = NetworkTimelapse()
        for day in stride(from: Int64(0), through: 50, by: 10) { timelapse.capture(later(world, day: day)) }
        XCTAssertFalse(timelapse.capture(later(world, day: 25)))
        XCTAssertEqual(timelapse.frames.map(\.day), [0, 10, 20])
        XCTAssertTrue(timelapse.capture(later(world, day: 30)))
        XCTAssertEqual(timelapse.frames.map(\.day), [0, 10, 20, 30])
    }

    func testCapturingLeavesTheWorldAsItWas() throws {
        let world = try lineWorld()
        let before = world
        var timelapse = NetworkTimelapse()
        timelapse.capture(world)
        XCTAssertEqual(world, before)
    }

    // MARK: - How many are kept

    /// A hundred years of a frame every ten days, one at a time as a game
    /// takes them: never more than the limit, the ends and the milestones
    /// kept, and the rest evenly spread.
    func testALongGameKeepsAFewFramesEvenlySpread() throws {
        let policy = TimelapseCapturePolicy.standard
        let marked: Set<Int64> = [30, 4_000, 4_010, 20_000]
        var frames: [TimelapseFrame] = []
        for day in stride(from: Int64(0), through: 36_500, by: 10) {
            frames.append(frame(day, milestones: marked.contains(day) ? [.opened(LineID(rawValue: Int(day)))] : []))
            frames = policy.thinned(frames)
            XCTAssertLessThanOrEqual(frames.count, policy.maximumFrames)
        }
        XCTAssertEqual(frames.count, 120)
        XCTAssertEqual(frames.first?.day, 0)
        XCTAssertEqual(frames.last?.day, 36_500)
        XCTAssertEqual(Set(frames.filter { !$0.milestones.isEmpty }.map(\.day)), marked)
        let gaps = zip(frames, frames.dropFirst()).map { $1.day - $0.day }
        let even = 36_500 / Int64(frames.count - 1)
        XCTAssertLessThanOrEqual(try XCTUnwrap(gaps.max()), 3 * even, "\(gaps)")
    }

    func testMoreMilestonesThanFramesKeepTheLimitAndEveryMark() {
        let policy = TimelapseCapturePolicy(maximumFrames: 10)
        let all = (0..<50).map { frame(Int64($0), milestones: [.bought(LineID(rawValue: $0))]) }
        let kept = policy.thinned(all)
        XCTAssertEqual(kept.count, 10)
        XCTAssertEqual(kept.first, all.first)
        XCTAssertEqual(kept.last?.day, 49)
        XCTAssertEqual(kept.flatMap(\.milestones), all.flatMap(\.milestones), "a frame left out hands its marks on, in order")
    }

    // MARK: - Shapes

    func testAnUpAndADownTrackAreOnePathAndABranchItsOwn() throws {
        var world = GameWorld.newGame()
        let cx = world.bounds.width / 2 / Self.metre, cy = world.bounds.height / 2 / Self.metre
        func node(_ x: Int64, _ y: Int64) throws -> TrackNodeID {
            try world.buildTrackNode(at: WorldCoordinate(x: (cx + x) * Self.metre, y: (cy + y) * Self.metre))
        }
        func edge(_ a: TrackNodeID, _ b: TrackNodeID) throws -> TrackEdgeID { try world.buildTrackEdge(from: a, to: b) }
        let west = try node(-1_000, 0), middle = try node(0, 0), east = try node(1_000, 0)
        // Up in two pieces, the second built the other way round.
        let up = [try edge(west, middle), try edge(east, middle)]
        let down = try edge(node(-1_000, 10), node(1_000, 10))
        // On from the east end, bending off to the south-east.
        let branch = try edge(east, node(1_800, 500))
        func lines(_ edges: [TrackEdgeID]) throws -> LineMap {
            LineMap(stretches: try edges.map { id in
                let length = try XCTUnwrap(world.network.edge(id)?.length)
                return LineMap.Stretch(line: LineID(rawValue: 1), color: nil, edge: id, start: 0, end: length, offset: 0)
            })
        }
        func paths(_ edges: [TrackEdgeID]) throws -> [[PlanPoint]] {
            try XCTUnwrap(TimelapseGeometry.paths(of: lines(edges), in: world)[LineID(rawValue: 1)])
        }
        let double = try paths(up + [down])
        XCTAssertEqual(double.count, 1, "\(double)")
        XCTAssertEqual(double[0].count, 2)
        XCTAssertEqual(TimelapseGeometry.length(double[0]) / Double(Self.metre), 2_000, accuracy: 1)

        let bent = try paths(up + [branch])
        XCTAssertEqual(bent.count, 1, "the pieces join end to end")
        XCTAssertEqual(bent[0].count, 3)

        // A line that forks: the trunk and one arm, and the other arm from
        // where it leaves.
        let north = try edge(east, node(1_800, -400))
        let forked = try paths(up + [branch, north])
        XCTAssertEqual(forked.count, 2, "\(forked)")
        XCTAssertLessThan(TimelapseGeometry.length(forked[1]) / Double(Self.metre), 900)
    }

    func testARingIsOneClosedPath() {
        let corners = [Self.point(0, 0), Self.point(1_000, 0), Self.point(1_000, 1_000), Self.point(0, 1_000)]
        // Four curves would meet straight on; an octagon's turns are 45°.
        let ring = (0..<8).map { index -> PlanPoint in
            let angle = Double(index) * .pi / 4
            return Self.point(Int64(1_000 * cos(angle)), Int64(1_000 * sin(angle)))
        }
        let pieces = ring.indices.map { [ring[$0], ring[($0 + 1) % ring.count]] }
        let joined = TimelapseGeometry.joined(pieces)
        XCTAssertEqual(joined.count, 1)
        XCTAssertEqual(joined[0].count, 9)
        XCTAssertEqual(joined[0].first, joined[0].last)
        // A right angle is still ahead of a train; turning back is not.
        XCTAssertEqual(TimelapseGeometry.joined([[corners[0], corners[1]], [corners[1], Self.point(1, 1)]]).count, 2)
    }

    func testASimplifiedPathStaysWithinItsTolerance() {
        let whole = (0...2_000).map { Self.point(Int64($0) * 10, Int64(800 * sin(Double($0) / 150))) }
        let tolerance = TimelapseGeometry.tolerance(of: [whole])
        let simple = TimelapseGeometry.simplified(whole, tolerance: tolerance)
        XCTAssertLessThan(simple.count, 80)
        XCTAssertEqual(simple.first, whole.first)
        XCTAssertEqual(simple.last, whole.last)
        XCTAssertEqual(TimelapseGeometry.parts(of: whole, beyond: tolerance * 1.01, from: [simple]), [])
    }

    // MARK: - What was newly built

    func testAnExtensionIsTheOnlyPartNewlyBuilt() throws {
        let short = line(1, [[Self.point(0, 0), Self.point(5_000, 0)]])
        let long = line(1, [[Self.point(0, 0), Self.point(5_000, 0), Self.point(8_000, 4_000)]])
        let built = try XCTUnwrap(TimelapseGeometry.built(long, since: short))
        XCTAssertEqual(built.id, long.id)
        XCTAssertEqual(built.paths.count, 1)
        XCTAssertEqual(built.paths[0].last, Self.point(8_000, 4_000))
        XCTAssertEqual(TimelapseGeometry.length(built.paths[0]) / Double(Self.metre), 5_000, accuracy: 100)

        XCTAssertNil(TimelapseGeometry.built(long, since: long))
        XCTAssertNil(TimelapseGeometry.built(short, since: long), "shortened: nothing new")
        XCTAssertEqual(TimelapseGeometry.built(long, since: nil), long, "a new line is new whole")
        let other = line(1, [[Self.point(0, 12), Self.point(5_000, 12)]])
        XCTAssertNil(TimelapseGeometry.built(other, since: short), "drawn along the other track")
        // Lengthened at both ends: two parts.
        let both = line(1, [[Self.point(-2_000, 0), Self.point(9_000, 0)]])
        XCTAssertEqual(TimelapseGeometry.built(both, since: short)?.paths.count, 2)
    }

    // MARK: - How it is written

    /// A country's worth: 60 lines of 60 points opening one after another
    /// over 120 frames.
    private func country() -> NetworkTimelapse {
        let lines = (0..<60).map { number in
            line(number + 1, [(0..<60).map { step in
                Self.point(Int64(100_000 + step * 1_500 + number * 37), Int64(100_000 + number * 5_000 + (step * step * 7 + number) % 900))
            }], color: LineColor(rgb: 0x10_1010 * (number % 15) + number))
        }
        return NetworkTimelapse(frames: (0..<120).map { index in
            let count = index / 2 + 1
            return frame(
                Int64(index * 10), stations: count * 12, daily: Int64(index) * 7_919, total: Int64(index * index) * 41_000,
                lines: Array(lines.prefix(count)), milestones: index > 0 && index % 2 == 0 ? [.bought(LineID(rawValue: count))] : []
            )
        })
    }

    func testARecordIsWrittenSmallAndReadBackTheSame() throws {
        let timelapse = country()
        let data = try TimelapseSidecarStore.data(of: timelapse)
        XCTAssertEqual(TimelapseSidecarStore.timelapse(from: data), timelapse)
        XCTAssertEqual(try TimelapseSidecarStore.data(of: timelapse), data, "the same record, the same bytes")
        XCTAssertLessThan(data.count, 80_000)
        // Every frame whole would be some thirty times as much.
        let whole = try JSONEncoder().encode(timelapse.frames)
        XCTAssertGreaterThan(whole.count, 20 * data.count, "\(whole.count) against \(data.count) bytes")
        XCTAssertEqual(try JSONDecoder().decode([TimelapseFrame].self, from: whole), timelapse.frames)

        // A frame in which nothing changed costs its few figures.
        let last = try XCTUnwrap(timelapse.frames.last)
        let longer = NetworkTimelapse(frames: timelapse.frames + [
            frame(last.day + 10, stations: last.stations, daily: 1, total: last.totalRiders + 1, lines: last.lines),
        ])
        XCTAssertLessThan(try TimelapseSidecarStore.data(of: longer).count - data.count, 80)
    }

    func testLinesRecolouredMovedAndGoneAreReadBack() throws {
        let a = [[Self.point(0, 0), Self.point(900, 5)]], b = [[Self.point(0, 0), Self.point(900, 5)], [Self.point(-40, 7), Self.point(-900, -900)]]
        let red = LineColor(rgb: 0xFF0000)
        let timelapse = NetworkTimelapse(frames: [
            frame(0), frame(5, lines: [line(1, a), line(3, a, color: red)], milestones: [.opened(LineID(rawValue: 1)), .riders(10_000)]),
            frame(9, lines: [line(1, b), line(3, a)]), frame(12, lines: [line(3, a)]), frame(13, lines: [line(1, a), line(2, []), line(3, a)]),
        ])
        let data = try TimelapseSidecarStore.data(of: timelapse)
        XCTAssertEqual(TimelapseSidecarStore.timelapse(from: data), timelapse)
    }

    // MARK: - Its file

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("timelapse-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testItsFileLiesBesideTheSaveAndIsNoSave() throws {
        let folder = try folder()
        let library = SaveLibrary(directory: folder)
        let world = try makeWorld()
        let entry = try library.save(world, as: .manual, at: Date(timeIntervalSince1970: 1_800_000_000))
        let save = folder.appendingPathComponent(entry.id)
        let saved = try Data(contentsOf: save)

        let file = TimelapseSidecarStore.file(ofSave: save)
        XCTAssertEqual(file.lastPathComponent, entry.id.replacingOccurrences(of: ".json", with: ".timelapse"))
        XCTAssertEqual(TimelapseSidecarStore.read(file), NetworkTimelapse(), "none yet")
        XCTAssertTrue(TimelapseSidecarStore.write(country(), to: file))
        XCTAssertEqual(TimelapseSidecarStore.read(file), country())

        XCTAssertEqual(library.entries().map(\.id), [entry.id], "the record is not listed as a save")
        XCTAssertEqual(try Data(contentsOf: save), saved)
        XCTAssertEqual(try library.load(entry), world)
        // Damaged, it is an empty record, and the save is as it was.
        try Data("{".utf8).write(to: file)
        XCTAssertEqual(TimelapseSidecarStore.read(file), NetworkTimelapse())
        XCTAssertEqual(try library.load(entry), world)
        XCTAssertTrue(TimelapseSidecarStore.write(country(), to: file), "a damaged file is written over")
        XCTAssertFalse(TimelapseSidecarStore.write(country(), to: folder.appendingPathComponent("none/x.timelapse")), "no such folder: no crash")
    }

    func testADamagedRecordIsAnEmptyOne() throws {
        let good = try TimelapseSidecarStore.data(of: country())
        for length in stride(from: 0, to: good.count, by: 4_001) {
            XCTAssertEqual(TimelapseSidecarStore.timelapse(from: good.prefix(length)), NetworkTimelapse())
        }
        let most = Int64.max
        let bad = [
            #"{}"#, #"[]"#, #"{"version":1}"#,
            // No such shape, a shape of one point, one that leaves the world
            // or the integers.
            #"{"version":1,"shapes":[],"frames":[{"d":0,"s":0,"r":0,"t":0,"l":[{"i":1,"p":0}]}]}"#,
            #"{"version":1,"shapes":[[[1,2]]],"frames":[]}"#,
            #"{"version":1,"shapes":[[[1,2,3]]],"frames":[]}"#,
            #"{"version":1,"shapes":[[[0,0,9000000,0]]],"frames":[]}"#,
            #"{"version":1,"shapes":[[[1,0,\#(most),0]]],"frames":[]}"#,
            // Days out of order, figures out of range, an unknown mark.
            #"{"version":1,"shapes":[],"frames":[{"d":5,"s":0,"r":0,"t":0},{"d":5,"s":0,"r":0,"t":0}]}"#,
            #"{"version":1,"shapes":[],"frames":[{"d":5,"s":-1,"r":0,"t":0}]}"#,
            #"{"version":1,"shapes":[],"frames":[{"d":5,"s":0,"r":0,"t":\#(most)}]}"#,
            #"{"version":1,"shapes":[],"frames":[{"d":5,"s":0,"r":0,"t":0,"m":["z1"]}]}"#,
            #"{"version":1,"shapes":[],"frames":[{"d":5,"s":0,"r":0,"t":0,"m":[""]}]}"#,
        ]
        for text in bad {
            XCTAssertThrowsError(try JSONDecoder().decode(NetworkTimelapse.self, from: Data(text.utf8)), text)
            XCTAssertEqual(TimelapseSidecarStore.timelapse(from: Data(text.utf8)), NetworkTimelapse(), text)
        }
    }

    func testALaterVersionsFileIsIgnoredAndLeftAlone() throws {
        let file = try folder().appendingPathComponent("autosave.timelapse")
        let later = Data(#"{"version":2,"frames":"something new"}"#.utf8)
        try later.write(to: file)
        XCTAssertEqual(TimelapseSidecarStore.read(file), NetworkTimelapse())
        XCTAssertFalse(TimelapseSidecarStore.write(country(), to: file))
        XCTAssertEqual(try Data(contentsOf: file), later)
    }

    // MARK: - Playing it

    func testItPlaysTenSecondsFromTheFirstFrameToTheLast() throws {
        let timelapse = country()
        let film = try XCTUnwrap(TimelapsePlayback(timelapse))
        XCTAssertEqual(film.duration, 10, accuracy: 1e-9)

        let first = film.moment(at: 0), last = film.moment(at: 1)
        XCTAssertEqual(first.frame, timelapse.frames.first)
        XCTAssertEqual(first.reveal, 0)
        XCTAssertEqual(first.glow, 0)
        XCTAssertEqual(last.frame, timelapse.frames.last)
        XCTAssertEqual(last.arriving, [])
        XCTAssertEqual(last.totalRiders, timelapse.frames.last?.totalRiders)
        // The last network stands still at the end.
        XCTAssertEqual(film.moment(at: 0.9), last)

        // The figures only run on, and every frame has its turn.
        var before = first, seen: Set<Int64> = []
        for step in 0...2_000 {
            let moment = film.moment(at: Double(step) / 2_000)
            seen.insert(moment.frame.day)
            XCTAssertGreaterThanOrEqual(moment.day, before.day)
            XCTAssertGreaterThanOrEqual(moment.stations, before.stations)
            XCTAssertGreaterThanOrEqual(moment.totalRiders, before.totalRiders)
            XCTAssertTrue((0...1).contains(moment.reveal) && (0...1).contains(moment.glow))
            before = moment
        }
        XCTAssertEqual(seen.count, timelapse.frames.count)

        for (beyond, end) in [(-1.0, first), (2, last), (.infinity, last), (-.infinity, first), (.nan, first)] {
            XCTAssertEqual(film.moment(at: beyond), end)
        }
        XCTAssertEqual(film.progress(after: 5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(film.progress(after: 60), 1)
    }

    func testANewLineLightsUpAndItsMilestoneTakesLonger() throws {
        let path = [[Self.point(0, 0), Self.point(3_000, 0)]]
        let film = try XCTUnwrap(TimelapsePlayback(NetworkTimelapse(frames: [
            frame(0, daily: 0), frame(10, daily: 100), frame(12, daily: 300, lines: [line(1, path)], milestones: [.opened(LineID(rawValue: 1))]),
        ])))
        // Few frames: a short film, not ten seconds of standing still.
        let plain = TimelapsePlayback.longestStep, marked = plain * TimelapsePlayback.milestoneWeight
        XCTAssertEqual(film.duration, TimelapsePlayback.openingHold + plain + marked + TimelapsePlayback.closingHold, accuracy: 1e-9)

        func moment(_ seconds: Double) -> TimelapsePlayback.Moment { film.moment(at: film.progress(after: seconds)) }
        let begin = TimelapsePlayback.openingHold + plain
        XCTAssertEqual(moment(begin - plain / 2).arriving, [])
        XCTAssertEqual(moment(begin - plain / 2).dailyRiders, 50)
        let half = moment(begin + marked / 2)
        XCTAssertEqual(half.frame.day, 10)
        XCTAssertEqual(half.arriving, [line(1, path)])
        XCTAssertEqual(half.milestones, [.opened(LineID(rawValue: 1))])
        XCTAssertEqual(half.reveal, 0.5, accuracy: 1e-6)
        XCTAssertEqual(half.glow, 1, accuracy: 1e-6)
        XCTAssertEqual(half.dailyRiders, 200)
        XCTAssertEqual(half.day, 11)
        XCTAssertLessThan(moment(begin + marked * 0.25).reveal, 0.25, "gently off")
        XCTAssertEqual(moment(begin + marked + 0.01).frame.day, 12)
    }

    func testNoFramesNoFilmAndOneFrameStandsStill() throws {
        XCTAssertNil(TimelapsePlayback(NetworkTimelapse()))
        let film = try XCTUnwrap(TimelapsePlayback(NetworkTimelapse(frames: [frame(3, stations: 2)])))
        XCTAssertEqual(film.duration, TimelapsePlayback.openingHold + TimelapsePlayback.closingHold)
        XCTAssertEqual(film.moment(at: 0), film.moment(at: 1))
        XCTAssertEqual(film.moment(at: 0.5).stations, 2)
    }

    // MARK: - On a real network

    /// `TIMELAPSE_REPORT=hk` or `taiwan`: every line on sale on that map
    /// bought one after another, ten days apart, with a frame of each: how
    /// large the record is, and how long a frame and the film take.
    @MainActor
    func testReportWithEveryLineBought() throws {
        let map = ProcessInfo.processInfo.environment["TIMELAPSE_REPORT"]
        guard let map else { throw XCTSkip("Set TIMELAPSE_REPORT=hk or taiwan.") }
        let session = try map == "hk"
            ? TimetableCheckupAllBoughtTests.hongKong(rules: .simple) : BoughtWorldSaveTests.wholeTaiwan(rules: .simple)
        let clock = ContinuousClock()
        var timelapse = NetworkTimelapse(), day: Int64 = 0, refused: Set<String> = []
        var map2D = Duration.zero, capture = Duration.zero
        while let bundle = session.realLineBundles.first(where: { !refused.contains($0.lines[0].id) }) {
            guard session.acquireRealLines(session.realLineBundleOffer(for: bundle)) else {
                refused.insert(bundle.lines[0].id)
                continue
            }
            day += 10
            let world = later(session.world, day: day)
            var lines = LineMap()
            map2D = clock.measure { lines = LineMap(world: world) }
            capture = clock.measure { XCTAssertTrue(timelapse.capture(world, lines: lines)) }
        }
        let data = try TimelapseSidecarStore.data(of: timelapse)
        XCTAssertEqual(TimelapseSidecarStore.timelapse(from: data), timelapse)
        let last = try XCTUnwrap(timelapse.frames.last)
        var film: TimelapsePlayback?
        let prepare = clock.measure { film = TimelapsePlayback(timelapse) }
        let play = clock.measure { for step in 0..<600 { _ = film?.moment(at: Double(step) / 599) } }
        let points = last.lines.map { $0.paths.reduce(0) { $0 + $1.count } }
        print("""
            TIMELAPSE_REPORT \(map): \(timelapse.frames.count) frames, \(last.lines.count) lines, \
            \(points.reduce(0, +)) points (most \(points.max() ?? 0)), \(last.lines.count { $0.paths.isEmpty }) lines without a path, \
            \(last.lines.reduce(0) { $0 + $1.paths.count }) paths; \(data.count) bytes; last frame: LineMap \(map2D), capture \(capture); \
            film made in \(prepare), 600 moments in \(play)
            """)
        for line in last.lines { print("  \(line.id.rawValue): \(line.paths.map(\.count))") }
    }
}
