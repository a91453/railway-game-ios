import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1590: the traffic overlay's single-track meet bottlenecks, what
/// closed track does to the lines on the map, and its status line
/// (``SingleTrackMeetBottleneck``, ``TrackClosureOverlayDetail``,
/// ``TrafficOverlayOperationalSummary``).
final class TrafficOverlayOperationalDetailTests: XCTestCase {
    private let east = TrainID(rawValue: 1), west = TrainID(rawValue: 2)

    // MARK: - Worlds

    /// TrafficOverlayTests' W–M–E single track with a passing loop at M.
    private func passingLoopWorld() throws -> GameWorld {
        var world = try makeWorld(width: 36_864, height: 12_288, balance: 100_000_000, speed: .normal)
        for (x, y) in [(1_024, 4_096), (9_216, 4_096), (25_600, 4_096), (33_792, 4_096), (13_312, 6_144), (21_504, 6_144)] as [(Int64, Int64)] {
            try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
        }
        for edge in 1...3 { try world.buildTrackEdge(from: .node(edge), to: .node(edge + 1)) }
        try world.buildTrackEdge(from: .node(2), to: .node(5), curve: .cubic(PlanPoint(x: 11_264, y: 4_096), PlanPoint(x: 11_264, y: 6_144)))
        try world.buildTrackEdge(from: .node(5), to: .node(6))
        try world.buildTrackEdge(from: .node(6), to: .node(3), curve: .cubic(PlanPoint(x: 23_552, y: 6_144), PlanPoint(x: 23_552, y: 4_096)))
        var stations: [StationID] = []
        for (name, x) in [("W", Int64(3_072)), ("M", 17_408), ("E", 31_744)] {
            stations.append(try world.buildStation(named: name, at: PlanPoint(x: x, y: 8_192)).id)
        }
        for (station, edge, start) in [(0, 1, Int64(1_024)), (1, 2, 7_168), (1, 5, 3_072), (2, 3, 5_120)] {
            try world.addTrackPlatform(stations[station], on: .edge(edge), from: start, to: start + 2_048)
        }
        for (name, traversal, stops) in [
            ("Eastbound", TrackTraversal(edge: .edge(1), direction: .forward), [stations[0], stations[2]]),
            ("Westbound", TrackTraversal(edge: .edge(3), direction: .backward), [stations[2], stations[0]]),
        ] {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(traversal, offset: 3_072))
            try world.setTrainContinuation(id, along: [], stoppingAt: 3_072)
            try world.setTrainMovementRate(id, to: 1_024)
            try world.setTrainTimetable(id, to: stops.enumerated().map {
                ScheduledStop(station: $0.element, arrival: GameTime(minutes: Int64($0.offset) * 4), departure: GameTime(minutes: Int64($0.offset) * 4))
            })
            try world.startTrainService(id)
        }
        return world
    }

    /// TrackClosureImpactTests' single-track corridor A–B–C with one line.
    private func corridorWorld() throws -> (world: GameWorld, edgeAB: TrackEdgeID, line: LineID) {
        var world = try makeWorld(width: 220_000, height: 120_000, balance: 5_000_000)
        let n0 = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: 40_000))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 70_000, y: 40_000))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 140_000, y: 40_000))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 210_000, y: 40_000))
        let edgeA = try world.buildTrackEdge(from: n0, to: n1)
        let edgeAB = try world.buildTrackEdge(from: n1, to: n2)
        let edgeBC = try world.buildTrackEdge(from: n2, to: n3)
        let a = try world.buildStation(named: "Alpha", at: PlanPoint(x: 30_000, y: 40_512)).id
        let b = try world.buildStation(named: "Beta", at: PlanPoint(x: 100_000, y: 40_512)).id
        let c = try world.buildStation(named: "Gamma", at: PlanPoint(x: 170_000, y: 40_512)).id
        try world.addTrackPlatform(a, on: edgeA, from: 18_000, to: 22_000)
        try world.addTrackPlatform(b, on: edgeAB, from: 28_000, to: 32_000)
        try world.addTrackPlatform(c, on: edgeBC, from: 28_000, to: 32_000)
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 1_200))
        try world.setStationDemand(b, to: StationDemand(kind: .office, dailyTrips: 1_200))
        try world.setStationDemand(c, to: StationDemand(kind: .shopping, dailyTrips: 1_200))
        let line = try world.createLine(named: "Main Line", stops: [a, b, c]).id
        return (world, edgeAB, line)
    }

    // MARK: - Synthetic waits

    private func train(_ id: Int) -> TrainID { TrainID(rawValue: id) }

    private func wait(_ train: Int, for holder: Int, _ reason: TrafficOverlay.WaitReason) -> TrafficOverlay.Wait {
        let at = WorldCoordinate(x: Int64(train) * 1_000, y: 0)
        return .init(
            train: self.train(train), holder: self.train(holder), holderName: "T\(holder)", reason: reason,
            isDeadlocked: reason == .deadlock, contested: .init(), from: at, to: at, heading: PlanVector(dx: 1, dy: 0)
        )
    }

    private func overlay(_ waits: [TrafficOverlay.Wait]) -> TrafficOverlay {
        var overlay = TrafficOverlay()
        overlay.waits = waits
        return overlay
    }

    /// Bottlenecks of `waits`, each train waiting at `stations[train]` (station IDs named "S<n>").
    private func detect(_ waits: [TrafficOverlay.Wait], stations: [Int: Int] = [:]) -> [SingleTrackMeetBottleneck] {
        SingleTrackMeetBottleneck.detect(
            in: overlay(waits),
            station: { stations[$0.rawValue].map { StationID(rawValue: $0) } },
            name: { "S\($0.rawValue)" }
        )
    }

    // MARK: - Empty and normal

    func testAnEmptyNetworkRunsSmoothly() throws {
        let world = try makeWorld(width: 10_000, height: 10_000, balance: 1_000_000)
        let summary = world.trafficOverlayOperationalSummary(of: world.trafficOverlay())
        XCTAssertEqual(summary.bottlenecks, [])
        XCTAssertNil(summary.closure)
        XCTAssertEqual(summary.status, .normal)
        XCTAssertEqual(summary.waitingTrainCount, 0)
        XCTAssertEqual(summary.statusLine(in: .english), "Running smoothly")
        XCTAssertEqual(summary.statusLine(in: .traditionalChinese), "正常順暢")
        XCTAssertEqual(summary.statusLine(in: .japanese), "平常運転")
        XCTAssertNil(world.trackClosureOverlayDetail())
    }

    /// 1:03 on the passing loop: both trains on their way, nothing waits.
    func testTrainsOnTheirWayAreNoBottleneck() throws {
        var world = try passingLoopWorld()
        try world.setTrafficControl(true)
        try world.advance(ticks: 3)
        let overlay = world.trafficOverlay()
        XCTAssertEqual(overlay.waits, [])
        XCTAssertFalse(overlay.authorities.isEmpty)
        let summary = world.trafficOverlayOperationalSummary(of: overlay)
        XCTAssertEqual(summary.status, .normal)
        XCTAssertEqual(summary.statusLine(in: .traditionalChinese), "正常順暢")
    }

    /// Waits that are not on single track (following, a route) make no bottleneck.
    func testFollowingAndRouteWaitsAreLeftOut() {
        XCTAssertEqual(detect([wait(1, for: 2, .following), wait(3, for: 4, .route)]), [])
    }

    // MARK: - Grading

    func testOneMeetIsLight() throws {
        let found = detect([wait(1, for: 9, .meet)], stations: [1: 5])
        let bottleneck = try XCTUnwrap(found.first)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(bottleneck.level, .low)
        XCTAssertEqual(bottleneck.waitingTrains, [train(1)])
        XCTAssertEqual(bottleneck.holders, [train(9)])
        XCTAssertEqual(bottleneck.stations, [StationID(rawValue: 5)])
        XCTAssertEqual(bottleneck.meetCount, 1)
        XCTAssertEqual(bottleneck.maxEstimatedWaitSeconds, SingleTrackMeetBottleneck.meetSecondsPerTrain)
        XCTAssertFalse(bottleneck.isMutual)
        XCTAssertEqual(bottleneck.label(in: .english), "S5 · 1 train waiting · about 3 min")
        XCTAssertEqual(bottleneck.label(in: .traditionalChinese), "S5 · 1 列等候 · 約 3 分鐘")
        XCTAssertEqual(bottleneck.label(in: .japanese), "S5 · 1本待ち · 約3分")
        XCTAssertEqual(bottleneck.advice(in: .traditionalChinese), "短暫等候交會，不需調整。")
        let summary = TrafficOverlayOperationalSummary(bottlenecks: found, closure: nil)
        XCTAssertEqual(summary.status, .singleTrackQueue)
        XCTAssertEqual(summary.statusLine(in: .english), "Single-track queue · 1 bottleneck · 1 train waiting")
        XCTAssertEqual(summary.statusLine(in: .traditionalChinese), "單線排隊 · 1 處瓶頸 · 1 列等候")
        XCTAssertEqual(summary.statusLine(in: .japanese), "単線で行き違い待ち · 1か所で滞留 · 1本待ち")
    }

    /// Two trains queued at one station, one behind the other: moderate,
    /// the second waits two meets.
    func testTwoQueuedMeetsAreModerate() throws {
        let found = detect([wait(1, for: 9, .meet), wait(2, for: 1, .meet)], stations: [1: 5, 2: 5])
        let bottleneck = try XCTUnwrap(found.first)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(bottleneck.level, .moderate)
        XCTAssertEqual(bottleneck.waitingTrains, [train(1), train(2)])
        XCTAssertEqual(bottleneck.holders, [train(9)])
        XCTAssertEqual(bottleneck.maxEstimatedWaitSeconds, 2 * SingleTrackMeetBottleneck.meetSecondsPerTrain)
        XCTAssertEqual(bottleneck.label(in: .english), "S5 · 2 trains waiting · about 6 min")
        XCTAssertTrue(bottleneck.advice(in: .english).contains("Stagger"))
    }

    /// Trains waiting at one station for different trains are one bottleneck.
    func testTrainsAtOneStationJoin() throws {
        let found = detect([wait(1, for: 8, .meet), wait(2, for: 9, .meet)], stations: [1: 5, 2: 5])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.holders, [train(8), train(9)])
        XCTAssertEqual(found.first?.level, .moderate)
        // At different stations, two light ones.
        XCTAssertEqual(detect([wait(1, for: 8, .meet), wait(2, for: 9, .meet)], stations: [1: 5, 2: 6]).map(\.level), [.low, .low])
    }

    func testThreeTrainsAreSevere() throws {
        let found = detect([wait(1, for: 9, .meet), wait(2, for: 1, .meet), wait(3, for: 2, .standAside)], stations: [1: 5, 2: 5, 3: 6])
        let bottleneck = try XCTUnwrap(found.first)
        XCTAssertEqual(bottleneck.level, .severe)
        XCTAssertEqual(bottleneck.meetCount, 2)
        XCTAssertEqual(bottleneck.standAsideCount, 1)
        XCTAssertEqual(bottleneck.maxEstimatedWaitSeconds, 3 * SingleTrackMeetBottleneck.standAsideSecondsPerTrain)
        XCTAssertEqual(bottleneck.stations, [StationID(rawValue: 5), StationID(rawValue: 6)])
        XCTAssertEqual(bottleneck.placeText(in: .english), "S5 – S6")
        XCTAssertEqual(bottleneck.advice(in: .traditionalChinese), "列車在此排隊等交會。請改為複線，或在這幾站之間增設交會站。")
    }

    func testStandingAsideTwiceAdvisesStaggering() throws {
        let found = detect([wait(1, for: 9, .standAside), wait(2, for: 1, .standAside)])
        let bottleneck = try XCTUnwrap(found.first)
        XCTAssertEqual(bottleneck.level, .moderate)
        XCTAssertEqual(bottleneck.stations, [])
        XCTAssertEqual(bottleneck.placeText(in: .traditionalChinese), "站間區間")
        XCTAssertEqual(bottleneck.maxEstimatedWaitSeconds, 480)
        XCTAssertEqual(bottleneck.advice(in: .traditionalChinese), "慢車待避過久。請錯開時刻或增設待避線。")
    }

    /// Two meets each waiting for the other: a deadlock, though neither
    /// was called one.
    func testTwoTrainsWaitingForEachOtherAreADeadlock() throws {
        let found = detect([wait(1, for: 2, .meet), wait(2, for: 1, .meet)], stations: [1: 5, 2: 6])
        let bottleneck = try XCTUnwrap(found.first)
        XCTAssertTrue(bottleneck.isMutual)
        XCTAssertEqual(bottleneck.level, .deadlock)
        XCTAssertEqual(bottleneck.holders, [])
        XCTAssertEqual(bottleneck.maxEstimatedWaitSeconds, SingleTrackMeetBottleneck.deadlockWaitSeconds)
        XCTAssertEqual(bottleneck.label(in: .english), "S5 – S6 · 2 trains waiting for each other")
    }

    /// The worst first: a deadlock before a severe queue before a light meet.
    func testTheWorstComesFirst() {
        let found = detect([
            wait(1, for: 20, .meet),
            wait(2, for: 21, .meet), wait(3, for: 2, .meet), wait(4, for: 3, .meet),
            wait(5, for: 6, .deadlock), wait(6, for: 5, .deadlock),
        ], stations: [1: 1, 2: 2, 3: 2, 4: 2])
        XCTAssertEqual(found.map(\.level), [.deadlock, .severe, .low])
        XCTAssertEqual(found.map(\.waitingTrainCount), [2, 3, 1])
        let summary = TrafficOverlayOperationalSummary(bottlenecks: found, closure: nil)
        XCTAssertEqual(summary.status, .meetDeadlock)
        XCTAssertEqual(summary.waitingTrainCount, 6)
        XCTAssertEqual(summary.statusLine(in: .traditionalChinese), "交會死結 · 3 處瓶頸 · 6 列等候")
    }

    // MARK: - Deadlock and standing aside in a world

    /// 0:42 on the passing loop: each due train waits for the other at its
    /// end station, the highest warning.
    func testADeadlockOnSingleTrackIsTheHighestWarning() throws {
        var world = try passingLoopWorld()
        try world.setTrafficControl(true)
        try world.advance(ticks: 1)
        let overlay = world.trafficOverlay()
        let summary = world.trafficOverlayOperationalSummary(of: overlay)
        let bottleneck = try XCTUnwrap(summary.bottlenecks.first)
        XCTAssertEqual(summary.bottlenecks.count, 1)
        XCTAssertEqual(bottleneck.level, .deadlock)
        XCTAssertEqual(bottleneck.deadlockCount, 2)
        XCTAssertTrue(bottleneck.isMutual)
        XCTAssertEqual(bottleneck.waitingTrains, [east, west])
        XCTAssertEqual(Set(bottleneck.stationNames), ["W", "E"])
        XCTAssertEqual(summary.status, .meetDeadlock)
        XCTAssertEqual(summary.statusLine(in: .english), "Meet deadlock · 1 bottleneck · 2 trains waiting")
        XCTAssertEqual(summary.statusLine(in: .japanese), "行き違いで立ち往生 · 1か所で滞留 · 2本待ち")
        XCTAssertTrue(bottleneck.advice(in: .english).contains("passing loop"))
        // Read twice, the same.
        XCTAssertEqual(summary, world.trafficOverlayOperationalSummary(of: world.trafficOverlay()))
    }

    /// 1:00: Eastbound stands aside at M for Westbound: a queue, not a deadlock.
    func testStandingAsideInAWorldIsAQueue() throws {
        var world = try passingLoopWorld()
        try world.setTrafficControl(true)
        try world.advance(ticks: 2)
        let summary = world.trafficOverlayOperationalSummary(of: world.trafficOverlay())
        let bottleneck = try XCTUnwrap(summary.bottlenecks.first)
        XCTAssertEqual(bottleneck.standAsideCount, 1)
        XCTAssertEqual(bottleneck.waitingTrains, [east])
        XCTAssertEqual(bottleneck.holders, [west])
        XCTAssertEqual(bottleneck.level, .low)
        XCTAssertEqual(summary.status, .singleTrackQueue)
    }

    // MARK: - Track closure

    func testAClosedCorridorAdvisesReplacementBuses() throws {
        var (world, edgeAB, line) = try corridorWorld()
        try world.closeTrack(edgeAB)
        let detail = try XCTUnwrap(world.trackClosureOverlayDetail())
        XCTAssertEqual(detail.closedEdgeCount, 1)
        XCTAssertEqual(detail.closingEdgeCount, 0)
        XCTAssertFalse(detail.isClosingOnly)
        XCTAssertEqual(detail.affectedLines, [line])
        XCTAssertEqual(detail.replacement, .replacementBus)
        XCTAssertEqual(detail.severity, .high)
        XCTAssertGreaterThanOrEqual(detail.suspendedSectionCount, 1)
        let sections = detail.suspendedSectionCount
        XCTAssertEqual(detail.label(in: .english), "Section closed · 1 line affected · \(sections) \(sections == 1 ? "section" : "sections") suspended · Replacement buses advised")
        XCTAssertEqual(detail.label(in: .traditionalChinese), "區間封鎖中 · 影響 1 條路線 · 暫停 \(sections) 個區間 · 建議接駁巴士")
        XCTAssertEqual(detail.label(in: .japanese), "運転見合わせ中 · 1路線に影響 · \(sections)区間運休 · 代行バスを推奨")

        let summary = world.trafficOverlayOperationalSummary(of: world.trafficOverlay())
        XCTAssertEqual(summary.status, .sectionClosure)
        XCTAssertEqual(summary.closure, detail)
        XCTAssertEqual(summary.statusLine(in: .traditionalChinese), "區間封鎖中 · 影響 1 條路線 · 暫停 \(sections) 個區間 · 建議接駁巴士")
        // Opened again: nothing closed.
        try world.openTrack(edgeAB)
        XCTAssertNil(world.trackClosureOverlayDetail())
        XCTAssertEqual(world.trafficOverlayOperationalSummary(of: world.trafficOverlay()).status, .normal)
    }

    func testClosingUnusedTrackSaysSo() {
        let detail = TrackClosureOverlayDetail(impact: .clear(edges: [.edge(1)]), closedEdgeCount: 0, closingEdgeCount: 1)
        XCTAssertTrue(detail.isClosingOnly)
        XCTAssertEqual(detail.replacement, .none)
        XCTAssertEqual(detail.suspendedSectionCount, 0)
        XCTAssertEqual(detail.label(in: .english), "Section closing · 0 lines affected · No service affected")
        XCTAssertEqual(detail.label(in: .traditionalChinese), "區間封鎖準備中 · 影響 0 條路線 · 未影響營運")
        XCTAssertEqual(detail.label(in: .japanese), "運転見合わせ予定 · 0路線に影響 · 運行への影響なし")
        let summary = TrafficOverlayOperationalSummary(bottlenecks: [], closure: detail)
        XCTAssertEqual(summary.statusLine(in: .english), "Section closing · 0 lines affected · No service affected")
    }

    /// A deadlock outranks closed track; the closure's tag follows.
    func testADeadlockOutranksAClosure() {
        let detail = TrackClosureOverlayDetail(impact: .clear(edges: [.edge(1)]), closedEdgeCount: 1, closingEdgeCount: 0)
        let found = detect([wait(1, for: 2, .deadlock), wait(2, for: 1, .deadlock)])
        let summary = TrafficOverlayOperationalSummary(bottlenecks: found, closure: detail)
        XCTAssertEqual(summary.status, .meetDeadlock)
        XCTAssertEqual(
            summary.statusLine(in: .english),
            "Meet deadlock · 1 bottleneck · 2 trains waiting · Section closed · 0 lines affected · No service affected"
        )
        // A queue does not.
        let queued = TrafficOverlayOperationalSummary(bottlenecks: detect([wait(1, for: 2, .meet)]), closure: detail)
        XCTAssertEqual(queued.status, .sectionClosure)
    }

    // MARK: - Words

    /// Every badge has words of its own in each language, and Japanese is
    /// not left in English.
    func testEveryBadgeIsTrilingualAndDistinct() {
        XCTAssertEqual(SingleTrackMeetBottleneck.Level.severe.text(in: .japanese), "激しい混雑")
        XCTAssertEqual(SingleTrackMeetBottleneck.Level.deadlock.text(in: .japanese), "立ち往生")
        XCTAssertEqual(TrackClosureOverlayDetail.Replacement.parallelTrack.text(in: .traditionalChinese), "改走另一股軌道維持運行")
        XCTAssertEqual(TrackClosureOverlayDetail.Replacement.parallelTrack.text(in: .japanese), "単線運転で運行継続")
        XCTAssertEqual(TrackClosureOverlayDetail.Replacement.railDetour.text(in: .japanese), "振替輸送を推奨")
        for language in DisplayLanguage.allCases {
            let levels = SingleTrackMeetBottleneck.Level.allCases.map { $0.text(in: language) }
            let statuses = TrafficOverlayOperationalSummary.Status.allCases.map { $0.text(in: language) }
            let replacements = TrackClosureOverlayDetail.Replacement.allCases.map { $0.text(in: language) }
            for words in [levels, statuses, replacements] {
                XCTAssertEqual(Set(words).count, words.count, "\(language): \(words)")
                XCTAssertFalse(words.contains(where: \.isEmpty))
            }
        }
        for status in TrafficOverlayOperationalSummary.Status.allCases {
            XCTAssertNotEqual(status.text(in: .english), status.text(in: .japanese))
            XCTAssertNotEqual(status.text(in: .traditionalChinese), status.text(in: .japanese))
        }
        XCTAssertEqual(TrafficOverlayOperationalSummary.Status.allCases.map { $0.text(in: .traditionalChinese) }, ["正常順暢", "單線排隊", "交會死結", "區間封鎖中"])
    }

    // MARK: - Map overlay VoiceOver & MapView wiring (Decision 1612)

    func testVoiceOverDescriptionPreservesOverlaySummaryAndAddsAdviceAndDetours() {
        let bottleneck = SingleTrackMeetBottleneck(
            stations: [StationID(rawValue: 1)], stationNames: ["Hualien"],
            waitingTrains: [TrainID(rawValue: 1), TrainID(rawValue: 2)], holders: [TrainID(rawValue: 3)],
            meetCount: 2, standAsideCount: 0, deadlockCount: 0, isMutual: false,
            maxEstimatedWaitSeconds: 360, level: .moderate
        )
        let closure = TrackClosureOverlayDetail(
            impact: TrackClosureImpact(
                edges: [.edge(1)],
                severity: .moderate,
                affectedLines: [
                    TrackClosureImpact.AffectedLine(
                        id: LineID(rawValue: 1), name: "Line 1", isFreight: false,
                        status: .detoured(detourLines: [LineID(rawValue: 2)], extraHops: 1, extraDistanceMetres: 1_200),
                        brokenStopPairs: [
                            TrackClosureImpact.StationPair(from: StationID(rawValue: 1), to: StationID(rawValue: 2), fromName: "A", toName: "B"),
                        ]
                    ),
                ],
                strandedLines: [],
                detourAvailable: true,
                suggestedDetourLines: [LineID(rawValue: 2)],
                suggestedDetourLineNames: ["Orange Line"],
                detourHopDelta: 1,
                detourDistanceDeltaMetres: 1_200,
                crossLineImpacts: [],
                estimatedDailyPassengers: 100,
                impactedStationPairs: 1
            ),
            closedEdgeCount: 1, closingEdgeCount: 0
        )
        let summary = TrafficOverlayOperationalSummary(bottlenecks: [bottleneck], closure: closure)
        XCTAssertEqual(summary.worstBottleneck, bottleneck)
        XCTAssertEqual(closure.detourSummary(in: .english), "Detour via Orange Line")
        XCTAssertEqual(closure.detourSummary(in: .traditionalChinese), "可改搭 Orange Line")
        XCTAssertEqual(closure.detourSummary(in: .japanese), "振替候補：Orange Line")

        let voiceOver = summary.voiceOverDescription(for: "3 trains cleared to run · 2 waiting", in: .english)
        XCTAssertNotNil(voiceOver)
        XCTAssertTrue(voiceOver?.hasPrefix("3 trains cleared to run") == true)
        XCTAssertTrue(voiceOver?.contains("Section closed") == true)
        XCTAssertTrue(voiceOver?.contains(bottleneck.advice(in: .english)) == true)
        XCTAssertTrue(voiceOver?.contains("Detour via Orange Line") == true)

        let closureOnly = TrafficOverlayOperationalSummary(bottlenecks: [], closure: closure)
            .voiceOverDescription(for: nil, in: .traditionalChinese)
        XCTAssertEqual(
            closureOnly,
            "區間封鎖中 · 影響 1 條路線 · 暫停 1 個區間 · 建議改道轉乘 · 可改搭 Orange Line"
        )

        let empty = TrafficOverlayOperationalSummary(bottlenecks: [], closure: nil)
        XCTAssertFalse(empty.hasNotableDetails)
        XCTAssertNil(empty.voiceOverDescription(for: nil, in: .english))
        XCTAssertEqual(
            empty.voiceOverDescription(for: "2 trains cleared to run", in: .english),
            "2 trains cleared to run · Running smoothly"
        )
    }

    func testMapViewWiresTrafficOperationalSummaryAndPreservesUIIdentifier() throws {
        let mapView = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/MapView.swift")
        let source = try String(contentsOf: mapView, encoding: .utf8)
        XCTAssertTrue(source.contains("singleTrackMeetBottlenecks(in: traffic)"))
        XCTAssertTrue(source.contains("trackClosureOverlayDetail(lineMap: currentLineMap)"))
        XCTAssertTrue(source.contains("operational.voiceOverDescription(for: summary, in: language)"))
        XCTAssertTrue(source.contains(".accessibilityIdentifier(summary != nil ? \"map.traffic\" : \"map.traffic.closure\")"))
    }
}
