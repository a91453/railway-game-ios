import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1952: the fleet overview's quick filters (all, delayed,
/// overloaded, off the track), their counts, and how they join the sort and
/// the search; and the words the same decision checks.
@MainActor
final class FleetStatusFilterTests: XCTestCase {
    /// The four never were as named in the first hour.
    private struct NeverAllAtOnce: Error {}

    private static let names = ["Late", "Full", "Both", "Fine"]
    private static let late = TrainID(rawValue: 1)
    private static let full = TrainID(rawValue: 2)
    private static let both = TrainID(rawValue: 3)
    private static let fine = TrainID(rawValue: 4)
    private static let spare = TrainID(rawValue: 5)

    /// Four trains, each on a line and a track of its own, and a fifth off
    /// the track. Full and Both run where 200,000 riders a day do, so they
    /// fill past what their one car is rated for; Late is held on its way
    /// and Both once it is over full, so they fall behind. Run until all
    /// four are as their names say at once.
    private static func fleetWorld() throws -> GameWorld {
        // From the morning peak, when the most ride.
        var world = GameWorld(
            bounds: try WorldBounds(width: 16_384, height: 65_536), economy: GameEconomy(balance: 10_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 480), speed: .normal)
        )
        for (index, name) in names.enumerated() {
            let y = Int64(index) * 8_192 + 4_096
            let nodes = try (0..<7).map { try world.buildTrackNode(at: WorldCoordinate(x: $0 * 1_024 + 512, y: y)) }
            let edges = try (1..<7).map { try world.buildTrackEdge(from: nodes[$0 - 1], to: nodes[$0]) }
            func station(_ side: String, beside column: Int) throws -> StationID {
                let id = try world.buildStation(named: "\(name) \(side)", at: PlanPoint(x: Int64(column) * 1_024 + 512, y: y - 1_024)).id
                try world.addTrackPlatform(id, on: edges[column - 1], from: 512, to: 1_024)
                try world.addTrackPlatform(id, on: edges[column], from: 0, to: 512)
                return id
            }
            let west = try station("West", beside: 1)
            let east = try station("East", beside: 5)
            if name == "Full" || name == "Both" {
                try world.setStationDemand(west, to: StationDemand(kind: .residential, dailyTrips: 200_000))
                try world.setStationDemand(east, to: StationDemand(kind: .office, dailyTrips: 200_000))
            }
            let line = try world.createLine(named: "\(name) Line", stops: [west, east]).id
            try world.setLineServiceWindow(line, to: .allDay)
            // Full stands minutes at each stop, on time and still full.
            try world.setLineDwell(line, seconds: 300)
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
            let train = try world.purchaseTrain(named: name).id
            try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edges[0], direction: .forward), offset: 1_024))
            try world.setTrainMovementRate(train, to: 1_024)
            try world.assignTrain(train, to: line)
        }
        try world.purchaseTrain(named: "Spare")

        func isLate(_ id: TrainID) -> Bool {
            if case .late? = world.trainServiceStatus(of: id, in: .english)?.punctuality { true } else { false }
        }
        func isOver(_ id: TrainID) -> Bool { world.trainLoadInfo(of: id)?.isOverload == true }
        func isOnItsWay(_ id: TrainID) -> Bool {
            if case .travellingToStop? = world.train(id: id)?.execution { true } else { false }
        }
        var held: Set<TrainID> = []
        for _ in 0..<60 {
            for id in [late, both] where !held.contains(id) && (id == late ? isOnItsWay(id) : isOver(id)) {
                try world.setTrainMovementRate(id, to: 0)
                held.insert(id)
            }
            if isLate(late), !isOver(late), isOver(full), !isLate(full), isLate(both), isOver(both), !isLate(fine), !isOver(fine) {
                return world
            }
            try world.advance(ticks: 1)
        }
        throw NeverAllAtOnce()
    }

    private func names(_ trains: [Train]) -> [String] { trains.map(\.name) }

    // MARK: - What each filter shows

    func testEachFilterShowsItsTrainsInTheOrderGiven() throws {
        let world = try Self.fleetWorld()
        XCTAssertEqual(names(world.fleet(world.trains, matching: .all)), ["Late", "Full", "Both", "Fine", "Spare"])
        XCTAssertEqual(names(world.fleet(world.trains, matching: .delayed)), ["Late", "Both"])
        XCTAssertEqual(names(world.fleet(world.trains, matching: .overloaded)), ["Full", "Both"], "late and over full: in both")
        XCTAssertEqual(names(world.fleet(world.trains, matching: .offTrack)), ["Spare"])
        XCTAssertEqual(names(world.fleet(world.trains.reversed(), matching: .delayed)), ["Both", "Late"])
        XCTAssertEqual(world.fleet([], matching: .all), [])
        let index = world.fleetStatusIndex()
        XCTAssertEqual(names(index.fleet(world.trains, matching: .delayed)), ["Late", "Both"])
    }

    func testTheCountsAreWhatTheFiltersShow() throws {
        let world = try Self.fleetWorld()
        let counts = world.fleetStatusCounts()
        XCTAssertEqual(counts, FleetStatusCounts(all: 5, delayed: 2, overloaded: 2, offTrack: 1))
        for filter in FleetStatusFilter.allCases {
            XCTAssertEqual(counts[filter], world.fleet(world.trains, matching: filter).count, filter.rawValue)
        }
        XCTAssertEqual(try makeWorld().fleetStatusCounts(), FleetStatusCounts())
    }

    /// The late filter and the late sort read one thing: the filter's
    /// trains are the ones the sort puts first.
    func testTheDelayedAreTheOnesTheLateSortPutsFirst() throws {
        let world = try Self.fleetWorld()
        let sorted = world.fleet(sortedBy: .late)
        let delayed = world.fleet(sorted, matching: .delayed)
        XCTAssertEqual(delayed.map(\.id), sorted.prefix(delayed.count).map(\.id))
        XCTAssertEqual(Set(delayed.map(\.id)), [Self.late, Self.both])
    }

    /// Less than a minute late reads "On time" on the row, so it is not
    /// delayed; a train waiting to be sent out has no punctuality at all.
    func testATrainOnTimeOrNotYetSentOutIsNotDelayed() throws {
        let world = try Self.fleetWorld()
        XCTAssertNotNil(world.trainServiceStatus(of: Self.fine, in: .english)?.punctuality)
        XCTAssertFalse(world.fleet(world.trains, matching: .delayed).contains { $0.id == Self.fine })
        var waiting = try makeWorld(balance: 100_000)
        try waiting.purchaseTrain(named: "New")
        XCTAssertEqual(waiting.fleetStatusCounts(), FleetStatusCounts(all: 1, offTrack: 1))
    }

    /// The train that was both, taken off the track, is only that.
    func testATrainOffTheTrackIsNeitherDelayedNorOverloaded() throws {
        var world = try Self.fleetWorld()
        try world.unassignTrain(Self.both)
        if world.train(id: Self.both)?.execution != nil { try world.stopTrainService(Self.both) }
        try world.unplaceTrain(Self.both)
        XCTAssertEqual(names(world.fleet(world.trains, matching: .offTrack)), ["Both", "Spare"])
        XCTAssertEqual(names(world.fleet(world.trains, matching: .delayed)), ["Late"])
        XCTAssertEqual(names(world.fleet(world.trains, matching: .overloaded)), ["Full"])
    }

    // MARK: - Decision 2070: one look at each train, by its numbers

    /// The index the sheet reads once a frame gives the same counts and
    /// the same lists, under every sort, as asking the world each time.
    func testTheIndexIsTheCountsAndTheListsInOneLook() throws {
        let world = try Self.fleetWorld()
        let index = world.fleetStatusIndex()
        XCTAssertEqual(index.counts, FleetStatusCounts(all: 5, delayed: 2, overloaded: 2, offTrack: 1))
        XCTAssertEqual(index.counts, world.fleetStatusCounts())
        for sort in FleetSort.allCases {
            let sorted = world.fleet(sortedBy: sort)
            for filter in FleetStatusFilter.allCases {
                XCTAssertEqual(index.fleet(sorted, matching: filter).map(\.id), world.fleet(sorted, matching: filter).map(\.id), "\(sort) \(filter)")
                XCTAssertEqual(index.fleet(world.trains, matching: filter).count, index.counts[filter], "\(filter)")
            }
        }
        XCTAssertEqual(try makeWorld().fleetStatusIndex().counts, FleetStatusCounts())
    }

    /// Delayed reads the world's lateness against the row's own threshold
    /// (``Punctuality/init(lateness:)``): at every tick of the trains
    /// falling behind, the trains the rows call late, and no others.
    func testDelayedIsWhatTheRowCallsLateAtEveryTick() throws {
        XCTAssertEqual(Punctuality(lateness: 59), .onTime)
        XCTAssertEqual(Punctuality(lateness: 60), .late(minutes: 1))
        XCTAssertEqual(Punctuality(lateness: -60), .early(minutes: 1))
        var world = try Self.fleetWorld()
        var seenLate = false
        for _ in 0..<30 {
            let rowsLate = world.trains.filter { train in
                guard train.position != nil, case .late(let minutes)? = world.trainServiceStatus(of: train.id, in: .english)?.punctuality
                else { return false }
                return minutes > 0
            }
            seenLate = seenLate || !rowsLate.isEmpty
            XCTAssertEqual(world.fleet(world.trains, matching: .delayed).map(\.id), rowsLate.map(\.id))
            XCTAssertEqual(world.fleetStatusIndex().counts.delayed, rowsLate.count)
            try world.advance(ticks: 1)
        }
        XCTAssertTrue(seenLate)
    }

    /// The evening of a line with one train, T1, and the depot the tool laid
    /// behind East (a yard of real sidings, as in `DepotLinkTests`).
    private func depotEvening() throws -> (world: GameWorld, train: TrainID, depot: StationID) {
        var world = GameWorld(
            bounds: try WorldBounds(width: 65_536, height: 16_384), economy: GameEconomy(balance: 10_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 1_380), speed: .paused)
        )
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: 8_192))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 8_704)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 12_288, y: 8_704)).id
        try world.addTrackPlatform(west, on: edge, from: 1_024, to: 5_120)
        try world.addTrackPlatform(east, on: edge, from: 9_216, to: 13_312)
        let main = try world.createLine(named: "Main", stops: [west, east]).id
        try world.setLineServiceWindow(main, to: .standard)
        try world.setLineTrainsInService(main, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let train = try world.purchaseTrain(named: "T1").id
        let first = try world.splitTrackEdge(XCTUnwrap(world.network.edges.first).id, at: 5_120)
        let into = try XCTUnwrap(world.network.edges.first { $0.to == first }).id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: into, direction: .forward), offset: 5_120))
        try world.setTrainMovementRate(train, to: 1_024)
        try world.assignTrain(train, to: main)
        let session = GameSession(world: world, language: .english)
        session.selectTool(.network)
        session.setNetworkMode(.depot)
        session.tapNetwork(at: PlanPoint(x: 16_384, y: 8_192), reach: 64)
        session.addDepotYard()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        let depot = try XCTUnwrap(session.world.stations.first(where: \.isDepot)).id
        var evening = session.world
        evening.resume()
        return (evening, train, depot)
    }

    /// A line's train that has run into the depot behind East and stands
    /// there through the night without a service is off the track, as its
    /// row's "In depot" badge says; in the morning, run out, it is not.
    func testATrainStandingOnADepotsSidingIsOffTheTrack() throws {
        let (evening, train, depot) = try depotEvening()
        var night = evening
        // At every tick, off the track is unplaced or in a depot.
        func check() {
            let offTrack = night.trains.filter { $0.position == nil || night.depotState(of: $0.id) == .inDepot }.map(\.id)
            XCTAssertEqual(night.fleet(night.trains, matching: .offTrack).map(\.id), offTrack)
            XCTAssertEqual(night.fleetStatusIndex().counts.offTrack, offTrack.count)
        }
        for _ in 0..<(6 * 60) where night.depotState(of: train) != .inDepot {
            check()
            try night.advance(ticks: 1)
        }
        let standing = try XCTUnwrap(night.train(id: train))
        XCTAssertEqual(night.depotState(of: train), .inDepot)
        XCTAssertNotNil(standing.position, "on the track, on the depot's siding")
        XCTAssertNil(standing.execution)
        XCTAssertEqual(night.stationsStoppedAt(by: train), [depot])
        XCTAssertEqual(names(night.fleet(night.trains, matching: .offTrack)), ["T1"])
        XCTAssertEqual(night.fleetStatusCounts(), FleetStatusCounts(all: 1, offTrack: 1))
        XCTAssertTrue(night.fleet(night.trains, matching: .delayed).isEmpty)
        XCTAssertTrue(night.fleet(night.trains, matching: .overloaded).isEmpty)

        for _ in 0..<(10 * 60) where night.depotState(of: train) == .inDepot {
            check()
            try night.advance(ticks: 1)
        }
        XCTAssertNotEqual(night.depotState(of: train), .inDepot)
        check()
        XCTAssertEqual(night.fleetStatusCounts().offTrack, 0)
    }

    /// Decision 2092: the three side by side in one night, as Android's
    /// "In depot" counts them: a train never put on the track and one
    /// standing on a depot's siding are off the track; one on its way along
    /// the main line, and one without a service at a platform, are not.
    func testUnplacedAndInADepotAreOffTheTrackAndRunningIsNot() throws {
        let (evening, stored, depot) = try depotEvening()
        var world = evening
        // A platform is a whole piece of track at each end.
        let nodes = try [1_024, 5_120, 12_288, 16_384].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: 2_048)) }
        let edges = try (1..<4).map { try world.buildTrackEdge(from: nodes[$0 - 1], to: nodes[$0]) }
        let first = try world.buildStation(named: "Night West", at: PlanPoint(x: 3_072, y: 2_560)).id
        let last = try world.buildStation(named: "Night East", at: PlanPoint(x: 14_336, y: 2_560)).id
        try world.addTrackPlatform(first, on: edges[0], from: 0, to: 4_096)
        try world.addTrackPlatform(last, on: edges[2], from: 0, to: 4_096)
        let line = try world.createLine(named: "Night", stops: [first, last]).id
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineDwell(line, seconds: 300)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let running = try world.purchaseTrain(named: "Running").id
        try world.placeTrain(running, at: .onEdge(TrackTraversal(edge: edges[0], direction: .forward), offset: 4_096))
        try world.setTrainMovementRate(running, to: 1_024)
        try world.assignTrain(running, to: line)
        let unplaced = try world.purchaseTrain(named: "Unplaced").id

        func isOnItsWay() -> Bool {
            if case .travellingToStop? = world.train(id: running)?.execution { true } else { false }
        }
        // Held on its way, so that it is there when the other is in the depot.
        for _ in 0..<60 where !isOnItsWay() { try world.advance(ticks: 1) }
        try world.setTrainMovementRate(running, to: 0)
        for _ in 0..<(6 * 60) where world.depotState(of: stored) != .inDepot { try world.advance(ticks: 1) }
        XCTAssertNil(world.train(id: unplaced)?.position)
        XCTAssertNotNil(world.train(id: stored)?.position)
        XCTAssertNil(world.train(id: stored)?.execution)
        XCTAssertEqual(world.stationsStoppedAt(by: stored), [depot])
        XCTAssertNotNil(world.train(id: running)?.position)
        XCTAssertTrue(isOnItsWay())

        XCTAssertEqual(Set(world.fleet(world.trains, matching: .offTrack).map(\.id)), [unplaced, stored])
        let index = world.fleetStatusIndex()
        XCTAssertEqual(index.counts.all, 3)
        XCTAssertEqual(index.counts.offTrack, 2)
        XCTAssertEqual(Set(index.fleet(world.trains, matching: .offTrack).map(\.id)), [unplaced, stored])

        // Its service ended at a platform, no depot: waiting there, not off the track.
        try world.setTrainMovementRate(running, to: 1_024)
        for _ in 0..<60 where world.stationsStoppedAt(by: running).isEmpty { try world.advance(ticks: 1) }
        try world.unassignTrain(running)
        if world.train(id: running)?.execution != nil { try world.stopTrainService(running) }
        XCTAssertNil(world.train(id: running)?.execution)
        XCTAssertFalse(world.stationsStoppedAt(by: running).isEmpty)
        XCTAssertNotNil(world.train(id: running)?.position)
        XCTAssertFalse(world.fleet(world.trains, matching: .offTrack).contains { $0.id == running })
    }

    /// The filters make none of the row's words each tick, and the sheet
    /// looks at the fleet once a frame.
    func testTheFiltersReadNumbersOnceAFrame() throws {
        let filter = try source("Sources/GamePresentation/FleetStatusFilter.swift")
        XCTAssertFalse(filter.contains("trainServiceStatus(of: "), "no service text in the filters")
        XCTAssertTrue(filter.contains("lateness(of: train.id)"))
        XCTAssertTrue(filter.contains("Punctuality(lateness: seconds)"))
        let sheet = try source("RailwayGameApp/Views/FleetOverviewSheet.swift")
        XCTAssertEqual(sheet.components(separatedBy: "session.world.fleetStatusIndex()").count - 1, 1)
        XCTAssertFalse(sheet.contains("fleetStatusCounts("))
        XCTAssertFalse(sheet.contains("session.world.fleet(found, matching:"))
        XCTAssertTrue(sheet.contains("fleetStatus.fleet(found, matching: status)"))
        XCTAssertTrue(sheet.contains("rosterHeader(counts: fleetStatus.counts)"))
    }

    // MARK: - With the sort and the search

    func testAFilterKeepsEverySortsOrder() throws {
        let world = try Self.fleetWorld()
        for sort in FleetSort.allCases {
            let sorted = world.fleet(sortedBy: sort)
            for filter in FleetStatusFilter.allCases {
                let shown = world.fleet(sorted, matching: filter).map(\.id)
                XCTAssertEqual(shown, sorted.map(\.id).filter(Set(shown).contains), "\(sort) \(filter)")
                XCTAssertEqual(shown.count, world.fleetStatusCounts()[filter], "\(sort) \(filter)")
            }
        }
        // The order the list opened in, kept while the game runs.
        let kept = world.fleet(keeping: [Self.spare, Self.both, Self.full, Self.late, Self.fine])
        XCTAssertEqual(names(world.fleet(kept, matching: .overloaded)), ["Both", "Full"])
    }

    func testAFilterAndASearchBothHoldWhicheverIsFirst() throws {
        let world = try Self.fleetWorld()
        // A line's name finds its train, as without a filter.
        for (query, filter, expected) in [
            ("both line", .delayed, ["Both"]), ("full", .delayed, []), ("full", .overloaded, ["Full"]),
            ("spare", .offTrack, ["Spare"]), ("line", .offTrack, []), ("", .overloaded, ["Full", "Both"]),
        ] as [(String, FleetStatusFilter, [String])] {
            let search = ListSearch(query)
            XCTAssertEqual(names(world.fleet(world.trains(world.trains, matching: search), matching: filter)), expected, query)
            XCTAssertEqual(names(world.trains(world.fleet(world.trains, matching: filter), matching: search)), expected, query)
        }
    }

    // MARK: - Words

    func testTheFiltersReadInThreeLanguages() {
        func titles(_ language: DisplayLanguage) -> [String] {
            FleetStatusFilter.allCases.map { $0.title(count: 3, in: language) }
        }
        XCTAssertEqual(titles(.traditionalChinese), ["全部 (3)", "誤點 (3)", "過載 (3)", "未上軌 (3)"])
        XCTAssertEqual(titles(.english), ["All (3)", "Delayed (3)", "Overloaded (3)", "Off track (3)"])
        XCTAssertEqual(FleetStatusFilter.allCases.map { $0.displayName(in: .japanese) }, ["すべて", "遅延", "定員超過", "線路外"])
        for title in titles(.japanese) { XCTAssertTrue(title.contains("3"), title) }
        for filter in FleetStatusFilter.allCases {
            let japanese = filter.emptyText(in: .japanese)
            XCTAssertNotEqual(japanese, filter.emptyText(in: .english), "\(filter) has its Japanese")
            XCTAssertTrue(japanese.hasSuffix("。"), japanese)
        }
        XCTAssertEqual(DisplayLanguage.japanese.text("List all trains", "顯示全部列車"), "すべての列車を表示")
    }

    private nonisolated static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Taiwan changes trains with 轉乘 and keeps them in a 機廠.
    func testTheWordsOfTaiwansRailways() throws {
        let transfers = try source("Sources/GamePresentation/StationTransfers.swift")
        XCTAssertTrue(transfers.contains("轉乘"))
        XCTAssertFalse(transfers.contains("換乘"))
        for path in ["RailwayGameApp/Views/FleetOverviewSheet.swift", "RailwayGameApp/Resources/Localizable.xcstrings"] {
            let text = try source(path)
            XCTAssertTrue(text.contains("未上軌（機廠待命中）"), path)
            XCTAssertFalse(text.contains("車庫待命"), path)
        }
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DNankai12000.key, in: .english), "Nankai 12000 series")
    }

    /// The app's target does not build on Linux, so what only the view
    /// holds is read as text: every filter a 44-point button of its own
    /// name that says which is chosen, and a way back from an empty list.
    func testTheSheetOffersEveryFilterAndAWayBack() throws {
        let sheet = try source("RailwayGameApp/Views/FleetOverviewSheet.swift")
        for part in [
            "private var status: FleetStatusFilter = .all",
            "ForEach(FleetStatusFilter.allCases",
            "\"fleet.filter.\\(filter.rawValue)\"",
            ".accessibilityAddTraits(isSelected ? .isSelected : [])",
            "filterStyle = TouchTargetButtonStyle(size: CGSize(width: 44, height: 44), reach: 0)",
            "\"fleet.filter.reset\"",
            "proxy.scrollTo(Self.rosterAnchor, anchor: Self.rosterPlace)",
        ] {
            XCTAssertTrue(sheet.contains(part), part)
        }
    }
}
