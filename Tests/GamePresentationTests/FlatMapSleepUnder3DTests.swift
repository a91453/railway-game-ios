import Foundation
import GameCore
@testable import GamePresentation
import Observation
import XCTest

/// Decision 1872: the 2D map sleeps while the 3D map covers it. What it
/// reads (``GameSession/flatMapWorld``, ``GameSession/readsForFlatMap(_:)``,
/// ``GameSession/flatMapGlideKey(covered:)``) is not told of a tick, of the
/// panels open over the 3D map nor of a step of several ticks, while the 3D
/// map and its panels are told as before; and as the 3D map closes the 2D
/// map is told once and reads the world as it is.
@MainActor
final class FlatMapSleepUnder3DTests: XCTestCase {
    /// A view as SwiftUI runs it: its body read under observation, and run
    /// again when something it read has changed, once however much did.
    @MainActor
    private final class Body<Value> {
        private final class Flag: @unchecked Sendable {
            var isRaised = false
        }

        private let read: @MainActor () -> Value
        private var flag = Flag()
        private(set) var value: Value
        /// How many times it ran again since it was made.
        private(set) var runs = 0

        init(_ read: @escaping @MainActor () -> Value) {
            self.read = read
            let flag = flag
            value = withObservationTracking(read) { flag.isRaised = true }
        }

        /// The end of a frame: the body runs again if it is due.
        func frame() {
            guard flag.isRaised else { return }
            flag = Flag()
            let flag = flag
            value = withObservationTracking(read) { flag.isRaised = true }
            runs += 1
        }
    }

    private func tick(_ session: GameSession, _ count: Int = 1, each: () -> Void = {}) {
        for _ in 0..<count {
            session.advance(ticks: 1)
            each()
        }
    }

    // MARK: - The panels over the 3D map

    /// A panel open over the 3D map is told about once a second; the 2D map
    /// under it was told with it, every time.
    func testAPanelOverTheThreeDMapDoesNotWakeTheTwoDMap() throws {
        let session = try ScreenFactsTests.runningLine()
        session.setMap3DOpen(true)
        let flat = Body { session.flatMapWorld.clock.now }
        let panel = Body { session.world.clock.now }
        let map3D = Body { session.map3DWorld.clock.now }
        for _ in 0..<10 {
            tick(session, 10) { map3D.frame() }
            session.refreshPanelsOverMap3D()
            panel.frame()
            flat.frame()
            XCTAssertEqual(panel.value, session.world.clock.now, "the panel's figures are the world's")
        }
        XCTAssertEqual(map3D.runs, 100, "the 3D map is told of each tick")
        XCTAssertEqual(panel.runs, 10, "the panel of each refresh")
        XCTAssertEqual(flat.runs, 0, "the 2D map of none")

        session.setMap3DOpen(false)
        flat.frame()
        XCTAssertEqual(flat.runs, 1, "told once as the 3D map closes")
        XCTAssertEqual(flat.value, session.world.clock.now)
        flat.frame()
        XCTAssertEqual(flat.runs, 1)
        tick(session, 5) { flat.frame() }
        XCTAssertEqual(flat.runs, 6, "and of each tick from then on")
    }

    /// What the 2D map reads through the session (the station and train it
    /// shows selected, the overlays, the glide) reads the world inside the
    /// session, and sleeps with it.
    func testWhatTheSessionWorksOutOfTheWorldSleepsToo() throws {
        let session = try ScreenFactsTests.runningLine()
        session.selectedStationID = session.world.stations.first?.id
        session.setMap3DOpen(true)
        let read: @MainActor () -> Void = {
            _ = session.selectedStation?.name
            _ = session.followedTrain?.id
            _ = session.networkOverlay
            _ = session.selectionText()
            _ = session.buildModeChrome()
        }
        let straight = Body(read)
        let flat = Body { session.readsForFlatMap(read) }
        for _ in 0..<5 {
            tick(session, 10)
            session.refreshPanelsOverMap3D()
            straight.frame()
            flat.frame()
        }
        XCTAssertEqual(straight.runs, 5, "read straight, each refresh of the panels woke it")
        XCTAssertEqual(flat.runs, 0)
        session.setMap3DOpen(false)
        flat.frame()
        XCTAssertEqual(flat.runs, 1)
        // A choice made on either map still reaches it.
        session.setMap3DOpen(true)
        session.selectedStationID = session.world.stations.last?.id
        flat.frame()
        XCTAssertEqual(flat.runs, 2, "a tap is not a tick")
    }

    /// The reading ends with its closure, one inside another too: a panel's
    /// read after it is told as before.
    func testTheFlatReadingEndsWithItsClosure() throws {
        struct Stop: Error {}
        let session = GameSession(world: try makeWorld(speed: .normal))
        session.readsForFlatMap {
            session.readsForFlatMap { XCTAssertTrue(session.isReadForFlatMap) }
            XCTAssertTrue(session.isReadForFlatMap)
        }
        XCTAssertFalse(session.isReadForFlatMap)
        XCTAssertThrowsError(try session.readsForFlatMap { throw Stop() })
        XCTAssertFalse(session.isReadForFlatMap)
        session.setMap3DOpen(true)
        let panel = Body { session.world.clock.isPaused }
        session.togglePause()
        session.refreshPanelsOverMap3D()
        panel.frame()
        XCTAssertEqual(panel.runs, 1)
        XCTAssertEqual(panel.value, session.world.clock.isPaused)
    }

    // MARK: - A step of several ticks

    /// A phone that cannot keep up runs several ticks a step, each step
    /// telling what follows ``GameSession/glidesOnThroughTheStep``: the 3D
    /// map, and no longer the 2D map under it.
    func testAStepOfSeveralTicksDoesNotWakeTheTwoDMap() async throws {
        let session = try ScreenFactsTests.runningLine()
        // The speeds whose steps glide as one: 10× and 60×.
        session.setSpeed(.x10)
        session.setMap3DOpen(true)
        let before = Body { session.readsForFlatMap { session.glidesOnThroughTheStep } }
        let covered = Body { [session.flatMapGlideKey(covered: true) == nil, session.flatMapRealClockKey(covered: true) == nil] }
        for _ in 0..<4 {
            let stepped = await session.runLoopStep(ticks: 3) {
                before.frame()
                covered.frame()
            }
            XCTAssertTrue(stepped)
        }
        XCTAssertGreaterThanOrEqual(before.runs, 4, "each step told what read it")
        XCTAssertEqual(covered.runs, 0)
        XCTAssertEqual(covered.value, [true, true], "no glide is taken under the 3D map")
        // The cover gone, the keys are the world's as it is, and followed.
        XCTAssertEqual(session.flatMapGlideKey(covered: false), session.glideKey)
        XCTAssertEqual(session.flatMapRealClockKey(covered: false)?.now, session.world.clock.now)
        session.setMap3DOpen(false)
        let shown = Body { session.flatMapRealClockKey(covered: false)?.now }
        tick(session, 3) { shown.frame() }
        XCTAssertEqual(shown.runs, 3)
        XCTAssertEqual(shown.value, session.world.clock.now)
    }

    // MARK: - Back on the 2D map

    /// Track, a station and a line put up on the 3D map are all in the first
    /// reading as it closes, and it takes one.
    func testWhatWasBuiltUnderTheThreeDMapShowsAtOnce() throws {
        let session = try ScreenFactsTests.runningLine()
        session.setMap3DOpen(true)
        let flat = Body { session.readsForFlatMap { (edges: session.world.network.edges.count, stations: session.world.stations.map(\.id), lines: session.world.lines.count) } }
        let before = flat.value
        var built = session.world
        let metre = WorldCoordinate.unitsPerMetre, row = metre * 6_000
        let from = try built.buildTrackNode(at: WorldCoordinate(x: 2_000 * metre, y: row))
        let to = try built.buildTrackNode(at: WorldCoordinate(x: 3_500 * metre, y: row))
        try built.buildTrackEdge(from: from, to: to)
        try built.buildStation(named: "New", at: PlanPoint(x: 2_750 * metre, y: row))
        try built.createLine(named: "Second", stops: Array(built.stations.prefix(2).map(\.id)))
        session.world = built
        tick(session, 20) { flat.frame() }
        session.refreshPanelsOverMap3D()
        flat.frame()
        XCTAssertEqual(flat.runs, 0)
        XCTAssertEqual(flat.value.stations, before.stations)

        session.setMap3DOpen(false)
        flat.frame()
        XCTAssertEqual(flat.runs, 1, "one reading")
        XCTAssertEqual(flat.value.edges, before.edges + 1)
        XCTAssertEqual(flat.value.stations, session.world.stations.map(\.id))
        XCTAssertEqual(flat.value.stations.count, before.stations.count + 1)
        XCTAssertEqual(flat.value.lines, before.lines + 1)
    }

    /// Nothing changed under the 3D map: nothing is told as it closes.
    func testClosingOverAnUnchangedWorldTellsNothing() throws {
        let session = GameSession(world: try makeWorld(speed: .normal))
        let flat = Body { session.flatMapWorld.clock.now }
        session.setMap3DOpen(true)
        session.refreshPanelsOverMap3D()
        session.setMap3DOpen(false)
        flat.frame()
        XCTAssertEqual(flat.runs, 0)
    }

    /// With no 3D map (3D off, a lesson), the 2D map is told of every
    /// change, as ``GameSession/world``'s readers are.
    func testWithNoThreeDMapEveryChangeIsTold() throws {
        let session = try ScreenFactsTests.runningLine()
        let flat = Body { session.flatMapWorld.clock }, world = Body { session.world.clock }
        tick(session, 20) {
            flat.frame()
            world.frame()
        }
        session.togglePause()
        flat.frame()
        world.frame()
        XCTAssertEqual(flat.runs, 21)
        XCTAssertEqual(world.runs, 21)
        XCTAssertEqual(flat.value, session.world.clock)
    }

    // MARK: - What the 3D map shows

    /// The bubbles, the selection and the money the 3D map shows are not
    /// the 2D map's reading: they are told as they change.
    func testTheThreeDMapsOwnReadingsAreTold() throws {
        let session = try ScreenFactsTests.runningLine()
        session.setMap3DOpen(true)
        let bubbles = Body { session.mapBubbles.count }
        let cash = Body { session.map3DWorld.economy.balance }
        let flat = Body { session.flatMapWorld.economy.balance }
        let station = try XCTUnwrap(session.world.stations.first?.id)
        let bubble = MapMarks(world: session.world, situationAlerts: [
            MapAlert(kind: .crowded(waiting: 500), station: station, location: PlanPoint(x: 0, y: 0)),
        ]).bubbles
        session.mapBubbles = bubble
        tick(session)
        bubbles.frame()
        cash.frame()
        flat.frame()
        XCTAssertEqual(bubbles.runs, 1)
        XCTAssertEqual(bubbles.value, bubble.count)
        XCTAssertEqual(cash.runs, 1)
        XCTAssertEqual(cash.value, session.world.economy.balance)
        XCTAssertEqual(flat.runs, 0)
    }

    /// Decision 1865's bubbles, which the game loop's ticks bring under the
    /// 3D map in each new period, still come, and do not wake the 2D map.
    func testTheBubblesOfANewPeriodComeWithoutWakingTheTwoDMap() async throws {
        let session = try ScreenFactsTests.runningLine()
        session.setMap3DOpen(true)
        let flat = Body { session.readsForFlatMap { session.world.clock.now } }
        let hour = session.adviceHour, start = session.world.clock.now.seconds
        for _ in 0..<1_000 where session.world.clock.now.seconds < start + 2 * GameTime.secondsPerHour {
            _ = await session.runLoopStep(ticks: 1)
            flat.frame()
        }
        XCTAssertGreaterThan(session.adviceHour, hour)
        XCTAssertEqual(session.mapBubbles, MapMarks(world: session.world, situationAlerts: session.world.situationAlerts()).bubbles)
        XCTAssertEqual(flat.runs, 0)
    }

    // MARK: - The canvases

    /// A canvas of the 2D map, drawn again when its inputs differ from what
    /// it was compared with last: whether SwiftUI keeps the inputs it drew
    /// or those it compared last.
    private func draws(_ frames: [(covered: Bool, input: Int)], keepsCompared: Bool) -> [Int] {
        let watch = FlatMapSleep.Watch()
        var shown: (sleep: FlatMapSleep, input: Int)?
        var drawn: [Int] = []
        for frame in frames {
            let next = (sleep: watch.note(covered: frame.covered), input: frame.input)
            if let shown {
                let stands = shown.sleep.stands(for: next.sleep)
                XCTAssertEqual(stands, next.sleep.stands(for: shown.sleep), "the same either way round")
                if stands ?? (shown.input == next.input) {
                    if !keepsCompared { continue }
                } else {
                    drawn.append(next.input)
                }
            } else {
                drawn.append(next.input)
            }
            shown = next
        }
        return drawn
    }

    /// Opening the 3D map draws nothing again, a drag under it nothing, and
    /// closing it draws the canvas once, as the world is then.
    func testTheCanvasesDrawNothingUnderTheThreeDMapAndOnceAsItCloses() {
        for keepsCompared in [false, true] {
            let frames = [(false, 1), (false, 1), (true, 1), (true, 2), (true, 3), (true, 4), (false, 4), (false, 4), (false, 5)]
            XCTAssertEqual(draws(frames, keepsCompared: keepsCompared), [1, 4, 5], "keeps compared: \(keepsCompared)")
            // Twice under it, a canvas whose inputs end as they began.
            let twice = [(false, 1), (true, 2), (true, 1), (false, 1), (true, 1), (false, 2), (false, 2)]
            XCTAssertEqual(draws(twice, keepsCompared: keepsCompared).last, 2, "keeps compared: \(keepsCompared)")
            // Never covered: as its inputs say.
            XCTAssertEqual(draws([(false, 1), (false, 2), (false, 2), (false, 3)], keepsCompared: keepsCompared), [1, 2, 3])
        }
    }

    // MARK: - The view

    /// `MapView` reads the world as ``GameSession/flatMapWorld`` alone (the
    /// layer sheet after it, which also opens over the 3D map, does not),
    /// takes the covered map's keys, and its canvases' `ForEach`es, run
    /// after the body, read nothing of the session but that.
    func testTheTwoDMapsViewReadsItsOwnWorld() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/MapView.swift")
        let file = try String(contentsOf: url, encoding: .utf8)
        let sheet = try XCTUnwrap(file.range(of: "struct StoredMapLayerSheet: View {"))
        let source = String(file[..<sheet.lowerBound])
        XCTAssertNil(source.range(of: #"session\.(world|map3DWorld|glideKey|realClockKey)\b"#, options: .regularExpression))
        XCTAssertTrue(source.contains("session.readsForFlatMap { FrameCostMeter.shared.measure(.mapBody) { timedBody } }"))
        XCTAssertTrue(source.contains("timedFlatMap(session) {"))
        XCTAssertTrue(source.contains("session.flatMapGlideKey(covered: screen.showsMap3D)"))
        XCTAssertTrue(source.contains("session.flatMapRealClockKey(covered: screen.showsMap3D)"))
        for part in ["ForEach([MapArt.MapPart", "ForEach([MapLabelCanvas.Part"] {
            let start = try XCTUnwrap(source.range(of: part), part)
            let end = try XCTUnwrap(source.range(of: ".equatable()", range: start.upperBound..<source.endIndex), part)
            let cells = source[start.lowerBound..<end.lowerBound]
            XCTAssertNil(cells.range(of: #"session\.(?!flatMapWorld\b)"#, options: .regularExpression), part)
            XCTAssertTrue(cells.contains("sleep: sleep"), part)
        }
    }
}
