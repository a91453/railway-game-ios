import Foundation
@testable import GameCore
import XCTest

/// Railway noise (ARCHITECTURE decision 1805): the energy table and its
/// arithmetic, what each kind of train, structure, barrier and ground does
/// to a level, the trains counted on each edge, and the grid. Every level
/// is in tenths of a decibel and worked out by hand from the decision's
/// tables.
final class RailNoiseTests: XCTestCase {
    private let alpha = StationID(rawValue: 1)
    private let beta = StationID(rawValue: 2)
    private let main = LineID(rawValue: 1)
    private let edge = TrackEdgeID.edge(1)

    // MARK: - Energies

    func testTheTableRisesAndReadsBackEveryLevel() {
        let energy = RailNoise.energy
        XCTAssertEqual(energy.count, 1_201)
        XCTAssertEqual(energy[0], 1_000_000)
        for level in 1...1_200 {
            XCTAssertGreaterThan(energy[level], energy[level - 1], "level \(level)")
        }
        for level in 0...1_200 {
            XCTAssertEqual(RailNoise.decibels(ofEnergy: energy[level]), Int32(level))
            if level > 0 { XCTAssertEqual(RailNoise.decibels(ofEnergy: energy[level] - 1), Int32(level - 1)) }
        }
        // Every 10 dB is ten times as much, within a thousandth of that:
        // what each step rounds does not add up.
        for level in 0...1_100 {
            XCTAssertEqual(Double(energy[level + 100]) / Double(energy[level]), 10, accuracy: 0.01, "level \(level)")
        }
        // 120 dB is 10^18, short of Int64's 9.2 × 10^18.
        XCTAssertEqual(Double(energy[1_200]) / 1e18, 1, accuracy: 0.001)
    }

    func testEnergiesOutsideTheTableStayAtItsEnds() {
        XCTAssertEqual(RailNoise.decibels(ofEnergy: 0), 0)
        XCTAssertEqual(RailNoise.decibels(ofEnergy: 999_999), 0)
        XCTAssertEqual(RailNoise.decibels(ofEnergy: .max), 1_200)
        XCTAssertEqual(RailNoise.sum(.max, 1), .max)
        XCTAssertEqual(RailNoise.sum(2, 3), 5)
    }

    func testTwoEqualLevelsAreThreeDecibelsLouder() {
        XCTAssertEqual(RailNoise.decibels(ofEnergy: 2 * RailNoise.energy[650]), 680)
        // Ten are 10 dB louder, and a hair short of 75.0's energy in the
        // table (each step is 10^0.01 rounded up in its seventh digit), so
        // it reads a tenth less.
        XCTAssertEqual(RailNoise.decibels(ofEnergy: 10 * RailNoise.energy[650]), 749)
        // One 20 dB quieter hardly counts.
        XCTAssertEqual(RailNoise.decibels(ofEnergy: RailNoise.energy[650] + RailNoise.energy[450]), 650)
    }

    func testTenLogIsAsFarBelowAsAbove() {
        XCTAssertEqual(RailNoise.tenLog(1, over: 1), 0)
        XCTAssertEqual(RailNoise.tenLog(2, over: 1), 30)
        XCTAssertEqual(RailNoise.tenLog(1, over: 2), -30)
        XCTAssertEqual(RailNoise.tenLog(100, over: 1), 200)
        XCTAssertEqual(RailNoise.tenLog(1, over: 100), -200)
        XCTAssertEqual(RailNoise.tenLog(120, over: 100), 7)
        XCTAssertEqual(RailNoise.tenLog(.max, over: .max), 0)
        XCTAssertEqual(RailNoise.tenLog(.max, over: 1), 1_200, "beyond the table, its end, without overflowing")
        XCTAssertEqual(RailNoise.tenLog(1, over: .max), -1_200)
    }

    // MARK: - The trains

    /// The types that are not electric multiple units, by what moves them;
    /// every other type of the catalog is one, and there are 14.
    func testEveryTrainTypeHasATraction() {
        let others: [TrainTraction: [TrainType]] = [
            .rubberTyre: [.apm, .skyRail, .monorail],
            .electricLocoHauled: [.emu100, .e200ChuKuang, .e500ChuKuang, .mingRi, .formosaStar, .pushPull],
            .dieselMultiple: [.dr3100, .dr1000],
            .dieselLocoHauled: [.r100ChuKuang, .r200ChuKuang, .blueTrain, .alishan],
            .steam: [.steam, .midsummerFormosa],
            .highSpeed: [.highSpeed],
        ]
        for (traction, types) in others {
            for type in types { XCTAssertEqual(type.traction, traction, type.rawValue) }
            XCTAssertEqual(TrainType.allCases.filter { $0.traction == traction }.count, types.count, "\(traction)")
        }
        let electric = TrainType.allCases.filter { $0.traction == .electricMultiple }
        XCTAssertTrue(Set(electric).isSuperset(of: [.a, .b, .c, .l, .d, .c381, .maglev, .emu3000, .emu800, .taroko, .puyuma, .haiFeng, .shanLan]))
        XCTAssertEqual(electric.count, 14, "a new type: say what moves it in TrainType.traction, then count it here")
        XCTAssertEqual(TrainType.allCases.count, 32)

        var train = Train(id: TrainID(rawValue: 1), name: "T")
        XCTAssertEqual(train.traction, .electricMultiple, "the standard car")
        train.type = .dr1000
        XCTAssertEqual(train.traction, .dieselMultiple)
    }

    func testEachTractionsLevelAndWhetherItBurnsFuel() {
        let levels: [(TrainTraction, Int32, Bool)] = [
            (.rubberTyre, 600, false), (.electricMultiple, 640, false), (.electricLocoHauled, 670, false),
            (.dieselMultiple, 690, true), (.dieselLocoHauled, 720, true), (.steam, 730, true), (.highSpeed, 680, false),
        ]
        XCTAssertEqual(levels.map(\.0), TrainTraction.allCases)
        for (traction, level, burns) in levels {
            XCTAssertEqual(traction.l25, level, "\(traction)")
            XCTAssertEqual(traction.isDieselOrSteam, burns, "\(traction)")
            // L25 is for 100 trains a day.
            XCTAssertEqual(RailNoise.Source(traction: traction, dayTrains: 100_000, nightTrains: 0).level(), level)
        }
    }

    func testATrainByNightCountsAsThreeByDay() {
        func level(day: Int64, night: Int64) -> Int32? {
            RailNoise.Source(traction: .electricMultiple, dayTrains: day, nightTrains: night).level()
        }
        XCTAssertEqual(level(day: 0, night: 40_000), level(day: 120_000, night: 0))
        XCTAssertEqual(level(day: 30_000, night: 30_000), level(day: 120_000, night: 0))
        XCTAssertEqual(level(day: 120_000, night: 0), 647)
        XCTAssertEqual(level(day: 50_000, night: 0), 610, "half as many, 3 dB quieter")
        XCTAssertNil(level(day: 0, night: 0))
    }

    func testFreightAndSpeedAddThreeDecibelsEach() {
        func source(freight: Bool, fast: Bool) -> RailNoise.Source {
            RailNoise.Source(traction: .highSpeed, isFreight: freight, isFast: fast, dayTrains: 100_000, nightTrains: 0)
        }
        XCTAssertEqual(source(freight: false, fast: false).level(), 680)
        XCTAssertEqual(source(freight: true, fast: false).level(), 710)
        XCTAssertEqual(source(freight: false, fast: true).level(), 710)
        XCTAssertEqual(source(freight: true, fast: true).level(), 740)
        XCTAssertEqual(source(freight: true, fast: true).level(slowed: true), 710)
        XCTAssertEqual(RailNoise.level(of: [source(freight: false, fast: false), source(freight: false, fast: false)], slowed: false), 710)
        XCTAssertNil(RailNoise.level(of: [], slowed: false))
    }

    // MARK: - The way to the listener

    /// The decision's table: 120 trains a day by day over hard ground, at
    /// 25, 50, 100, 200 and 400 m.
    func testTheDecisionsTableOfLevels() throws {
        let distances: [Int64] = [1_600, 3_200, 6_400, 12_800, 25_600]
        func levels(
            _ traction: TrainTraction, freight: Bool = false, fast: Bool = false, on kind: TrackSectionKind = .surface, barrier: NoiseBarrierRank = .none
        ) throws -> [Int32] {
            let emission = try XCTUnwrap(RailNoise.Source(traction: traction, isFreight: freight, isFast: fast, dayTrains: 120_000, nightTrains: 0).level())
            return distances.map { RailNoise.receivedLevel(emission: emission, kind: kind, distance: $0, barrier: barrier) }
        }
        XCTAssertEqual(try levels(.electricMultiple), [647, 617, 587, 557, 527])
        XCTAssertEqual(try levels(.dieselMultiple), [697, 667, 637, 607, 577])
        XCTAssertEqual(try levels(.dieselLocoHauled), [727, 697, 667, 637, 607])
        XCTAssertEqual(try levels(.dieselLocoHauled, freight: true), [757, 727, 697, 667, 637])
        XCTAssertEqual(try levels(.highSpeed, fast: true), [717, 687, 657, 627, 597])
        // The viaduct's 3 dB end 100 m away.
        XCTAssertEqual(try levels(.electricMultiple, on: .viaduct, barrier: .absorptiveWall240cm), [597, 567, 537, 477, 447])
    }

    func testStructures() {
        func level(_ kind: TrackSectionKind, portal: Bool = false, distance: Int64 = 1_600) -> Int32 {
            RailNoise.receivedLevel(emission: 700, kind: kind, isPortal: portal, distance: distance)
        }
        XCTAssertEqual(level(.surface), 700)
        XCTAssertEqual(level(.embankment), 700)
        XCTAssertEqual(level(.cutting), 650)
        XCTAssertEqual(level(.viaduct), 730)
        XCTAssertEqual(level(.bridge), 730)
        XCTAssertEqual(level(.viaduct, distance: 6_400) - level(.surface, distance: 6_400), 30)
        XCTAssertEqual(level(.viaduct, distance: 6_401), level(.surface, distance: 6_401))
        XCTAssertEqual(level(.tunnel), 0)
        XCTAssertEqual(level(.tunnel, portal: true), 730)
        XCTAssertEqual(level(.tunnel, portal: true, distance: 12_800) - level(.surface, distance: 12_800), 30)
    }

    func testSoftGroundTakesHalfAsMuchAgain() {
        func level(_ distance: Int64, soft: Bool) -> Int32 {
            RailNoise.receivedLevel(emission: 700, distance: distance, overSoftGround: soft)
        }
        XCTAssertEqual([1_600, 3_200, 6_400, 12_800].map { level($0, soft: false) }, [700, 670, 640, 610])
        XCTAssertEqual([1_600, 3_200, 6_400, 12_800].map { level($0, soft: true) }, [700, 655, 610, 565])
        for soft in [false, true] {
            XCTAssertEqual(level(0, soft: soft), level(800, soft: soft), "never nearer than 12.5 m")
        }
        XCTAssertEqual(level(0, soft: false), 730)
        XCTAssertGreaterThan(level(32_768, soft: false), 0)
        XCTAssertEqual(level(32_769, soft: false), 0, "512 m and no further")
    }

    func testBarriers() {
        XCTAssertEqual(NoiseBarrierRank.allCases.map { $0.insertionLoss() }, [0, 30, 80, 110, 150])
        XCTAssertEqual(NoiseBarrierRank.allCases.map { $0.insertionLoss(highRise: true) }, [0, 15, 40, 110, 150])
        XCTAssertEqual(NoiseBarrierRank.allCases, NoiseBarrierRank.allCases.sorted())
        for highRise in [false, true] {
            let levels = NoiseBarrierRank.allCases.map { RailNoise.receivedLevel(emission: 700, distance: 1_600, barrier: $0, highRise: highRise) }
            for (lower, higher) in zip(levels, levels.dropFirst()) { XCTAssertGreaterThan(lower, higher) }
            XCTAssertEqual(levels[0] - levels[4], 150)
        }
        XCTAssertEqual(RailNoise.receivedLevel(emission: 100, distance: 1_600, barrier: .fullAcousticTube), 0, "never below 0")
    }

    func testBands() {
        XCTAssertEqual(
            [0, 549, 550, 599, 600, 649, 650, 699, 700, 749, 750, 1_200].map { NoiseBand(decibels: $0) },
            [.below55, .below55, .from55, .from55, .from60, .from60, .from65, .from65, .from70, .from70, .from75, .from75]
        )
        XCTAssertEqual(NoiseBand.allCases, NoiseBand.allCases.sorted())
    }

    // MARK: - Worlds

    /// 20 × 20 cells of nothing, with one straight edge along the middle of
    /// row 9 from the middle of column 2 to that of column 17, Alpha at its
    /// west end and Beta at its east end.
    private func trackWorld(height: Int64 = 0, structure: TrackStructure = .surface, freight: Bool = false, gauge: TrackGauge? = nil) throws -> GameWorld {
        var world = GameWorld(
            bounds: try WorldBounds(width: 81_920, height: 81_920), economy: fixtureEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal)
        )
        if freight { world.enableFreight() }
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 10_240, y: Self.trackY, z: height))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 71_680, y: Self.trackY, z: height))
        try world.buildTrackEdge(from: a, to: b, structure: structure, gauge: gauge)
        try addStations(at: 10_240, 71_680, in: &world)
        try world.createLine(named: "Main", stops: [alpha, beta])
        try world.setLineServiceWindow(main, to: .allDay)
        if freight { try world.setLineFreight(main, to: true) }
        return world
    }

    private static let trackY: Int64 = 9 * 4_096 + 2_048

    /// Alpha and Beta at either end of edge 1, which runs from `west` to
    /// `east`.
    private func addStations(at west: Int64, _ east: Int64, in world: inout GameWorld) throws {
        try world.buildStation(named: "Alpha", at: PlanPoint(x: west, y: Self.trackY))
        try world.buildStation(named: "Beta", at: PlanPoint(x: east, y: Self.trackY))
        try world.addTrackPlatform(alpha, on: edge, from: 0, to: 512)
        try world.addTrackPlatform(beta, on: edge, from: east - west - 512, to: east - west)
    }

    private func addTrains(_ types: [TrainType?], to line: LineID, in world: inout GameWorld) throws {
        for type in types {
            // Bought as its type, a train runs as its type does.
            let train = try type.map { try world.purchaseTrain(named: "T", as: $0) } ?? world.purchaseTrain(named: "T")
            try world.assignTrain(train.id, to: line)
        }
    }

    /// `count` runs over the line's two stops, half of them each way, the
    /// first leaving at `hour` and one every minute from then.
    private func runs(_ count: Int, from hour: Int64, days: Int = LineRun.everyDay) -> [LineRun] {
        (0..<count).map { index in
            let start = hour * 3_600 + Int64(index) * 60
            let times = [LineRunTime(arrival: start, departure: start), LineRunTime(arrival: start + 300, departure: start + 300)]
            return LineRun(from: index % 2, to: 1 - index % 2, times: times, days: days)
        }
    }

    /// `world` with 120 runs by day by trains of `types`.
    private func busy(_ world: GameWorld, _ types: [TrainType?] = [nil]) throws -> GameWorld {
        var world = world
        try addTrains(types, to: main, in: &world)
        try world.setLineRuns(main, to: runs(120, from: 8))
        return world
    }

    /// The levels down column 9, in the middle of the track, from row 9.
    private func southward(_ grid: RailNoise.Grid) -> [Int32] {
        (9..<20).map { grid.decibels(row: $0, column: 9) }
    }

    // MARK: - The trains on each edge

    func testRunsCountByTheirDaysAndTheTimeTheyLeave() throws {
        var world = try trackWorld()
        XCTAssertEqual(world.railTraffic(), [], "a line without trains or runs")
        try world.setLineRuns(main, to: runs(10, from: 8))
        XCTAssertEqual(world.railTraffic(), [], "runs without a train")
        try addTrains([nil], to: main, in: &world)
        func source(day: Int64, night: Int64) -> [RailNoise.EdgeTraffic] {
            [RailNoise.EdgeTraffic(edge: edge, sources: [RailNoise.Source(traction: .electricMultiple, dayTrains: day, nightTrains: night)])]
        }
        XCTAssertEqual(world.railTraffic(), source(day: 10_000, night: 0))
        try world.setLineRuns(main, to: runs(10, from: 8) + runs(4, from: 23))
        XCTAssertEqual(world.railTraffic(), source(day: 10_000, night: 4_000))
        // 05:58 and 05:59 are night, 06:00 and 06:01 day; 21:59 day, 22:00
        // night; 24:30 is half past midnight.
        try world.setLineRuns(main, to: runs(122, from: 4).suffix(4) + runs(121, from: 20).suffix(2) + [runs(31, from: 24)[30]])
        XCTAssertEqual(world.railTraffic(), source(day: 3_000, night: 4_000))
        // Weekends only: two days of seven.
        try world.setLineRuns(main, to: runs(1, from: 8, days: 1 << 0 | 1 << 6))
        XCTAssertEqual(world.railTraffic(), source(day: 285, night: 0))
    }

    /// Runs calling at the middle of three stations pass each edge once,
    /// however the track between is cut into edges.
    func testARunPassesEachEdgeOnce() throws {
        let track = TestLine(tiles: 7)
        var world = try makeWorld(balance: 100_000_000)
        try track.build(in: &world)
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5)] {
            try track.buildStation(named: name, beside: x, at: 0, in: &world)
        }
        try world.createLine(named: "Main", stops: [alpha, beta, StationID(rawValue: 3)])
        try addTrains([nil], to: main, in: &world)
        let times = [LineRunTime(arrival: 36_000, departure: 36_000), LineRunTime(arrival: 36_300, departure: 36_360), LineRunTime(arrival: 36_600, departure: 36_600)]
        try world.setLineRuns(main, to: [LineRun(from: 0, to: 2, times: times), LineRun(from: 2, to: 0, times: times)])
        let trains = Dictionary(uniqueKeysWithValues: world.railTraffic().map { ($0.edge, $0.sources.map(\.dayTrains)) })
        for x in 2...5 { XCTAssertEqual(trains[track.edge(x)], [2_000], "edge \(x)") }
    }

    /// One train back and forth all day passes the edge twice every round
    /// trip.
    func testALineAtAHeadwayPassesOutAndBack() throws {
        var world = try trackWorld()
        try world.setLineTrainsInService(main, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        XCTAssertEqual(world.railTraffic(), [], "a line without trains")
        try addTrains([nil], to: main, in: &world)
        let roundTrip = try XCTUnwrap(world.journey(of: XCTUnwrap(world.line(id: main)), service: 0)).roundTripMinutes
        let source = try XCTUnwrap(world.railTraffic().first?.sources.first)
        // Each of the three levels of service rounds down by itself.
        XCTAssertEqual(Double(source.dayTrains), 2 * 960_000 / Double(roundTrip), accuracy: 6)
        XCTAssertEqual(Double(source.nightTrains), 2 * 480_000 / Double(roundTrip), accuracy: 6)

        // More trains planned than the line has cannot run closer together;
        // a second train halves the headway.
        try world.setLineTrainsInService(main, to: TrainsInService(peak: 2, offPeak: 2, low: 2))
        XCTAssertEqual(world.railTraffic().first?.sources.first, source)
        try addTrains([nil], to: main, in: &world)
        let doubled = try XCTUnwrap(world.railTraffic().first?.sources.first)
        XCTAssertEqual(Double(doubled.dayTrains), 2 * 960_000 / Double((roundTrip + 1) / 2), accuracy: 6)
    }

    /// A ring's trains pass every edge once a lap, the one they start on
    /// too.
    func testARingPassesEachEdgeOnceALap() throws {
        var world = GameWorld(bounds: try WorldBounds(width: 7_168, height: 5_120), economy: fixtureEconomy(balance: 100_000_000, costs: testCosts))
        let corner: Int64 = 1_338
        for (x, y) in [(2_560, 1_536), (4_608, 1_536), (5_632, 2_560), (4_608, 3_584), (2_560, 3_584), (1_536, 2_560)] as [(Int64, Int64)] {
            try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
        }
        let curves: [TrackCurve] = [
            .straight, .cubic(PlanPoint(x: 4_608 + corner, y: 1_536), PlanPoint(x: 5_632, y: 2_560 - corner)),
            .cubic(PlanPoint(x: 5_632, y: 2_560 + corner), PlanPoint(x: 4_608 + corner, y: 3_584)), .straight,
            .cubic(PlanPoint(x: 2_560 - corner, y: 3_584), PlanPoint(x: 1_536, y: 2_560 + corner)),
            .cubic(PlanPoint(x: 1_536, y: 2_560 - corner), PlanPoint(x: 2_560 - corner, y: 1_536)),
        ]
        for (index, curve) in curves.enumerated() {
            try world.buildTrackEdge(from: .node(index + 1), to: .node((index + 1) % 6 + 1), curve: curve)
        }
        for (name, y, edge) in [("Alpha", 1_024, 1), ("Beta", 4_096, 4), ("Gamma", 2_560, 5)] as [(String, Int64, Int)] {
            let id = try world.buildStation(named: name, at: PlanPoint(x: 3_584, y: y)).id
            try world.addTrackPlatform(id, on: .edge(edge), from: 512, to: 1_024)
        }
        try world.createLine(named: "Ring", stops: [alpha, beta, StationID(rawValue: 3)])
        try world.setLineRing(main, to: true)
        try world.setLineServiceWindow(main, to: .allDay)
        try world.setLineTrainsInService(main, to: TrainsInService(peak: 2, offPeak: 2, low: 2))
        try addTrains([nil, nil], to: main, in: &world)
        let traffic = world.railTraffic()
        XCTAssertEqual(traffic.map(\.edge), (1...6).map { .edge($0) })
        let line = try XCTUnwrap(world.line(id: main))
        let laps = try RingDirection.allCases.filter { !line.ringTrains($0).isEmpty }.map { try XCTUnwrap(world.journey(of: line, service: 0, direction: $0)).roundTripMinutes }
        let expected = laps.reduce(0) { $0 + 960_000 / Double($1) }
        for edge in traffic {
            XCTAssertEqual(edge.sources.count, 1)
            XCTAssertEqual(Double(edge.sources[0].dayTrains), expected, accuracy: 6, "\(edge.edge)")
        }
    }

    // MARK: - The grid

    /// Over soft ground the levels fall by 15·log10, over a street of
    /// houses by 10·log10, and end 512 m away.
    func testTheGridOverSoftAndHardGround() throws {
        let world = try busy(trackWorld())
        // 12.5, 64, 128, 192 … 512 m: 10·log10(d / 25 m) is −3.0, 4.0, 7.0,
        // 8.8, 10.1, 11.0, 11.8, 12.5 and 13.1 dB, half as much again over
        // soft ground, from 64.7 dB.
        let losses: [Int32] = [-30, 40, 70, 88, 101, 110, 118, 125, 131]
        let soft = world.railNoiseGrid()
        XCTAssertEqual(southward(soft), losses.map { 647 - $0 * 15 / 10 } + [0, 0])
        XCTAssertEqual(soft.decibels(row: 0, column: 9), 0)
        XCTAssertEqual(soft.decibels(row: 1, column: 9), soft.decibels(row: 17, column: 9), "alike on both sides")
        XCTAssertEqual(soft.decibels(row: -1, column: 9), 0)

        var town = world
        try town.setLand((9..<20).map { LandCell(row: $0, column: 9, use: .residential, residents: 100, jobs: 0) })
        let hard = town.railNoiseGrid()
        XCTAssertEqual(southward(hard), losses.map { 647 - $0 } + [0, 0])
        XCTAssertEqual(hard.decibels(row: 12, column: 8), soft.decibels(row: 12, column: 8))
        var park = world
        try park.setLand([LandCell(row: 12, column: 9, use: .park, residents: 0, jobs: 0), LandCell(row: 13, column: 9, use: .agricultural, residents: 1, jobs: 0)])
        XCTAssertEqual(park.railNoiseGrid(), soft)
    }

    /// Beyond an end of the track the nearest point is the end itself.
    func testTheGridRoundTheEndOfTheTrack() throws {
        let grid = try busy(trackWorld()).railNoiseGrid()
        // Column 1 is 64 m past the end, on its line; row 10, column 1 is
        // 4,096 · √2 = 5,792 away: 10·log10(5,792 / 1,600) = 5.58.
        XCTAssertEqual(grid.decibels(row: 9, column: 1), 647 - 60)
        XCTAssertEqual(grid.decibels(row: 10, column: 1), 647 - 55 * 15 / 10)
        XCTAssertEqual(grid.decibels(row: 9, column: 0), 647 - 105)
        XCTAssertEqual(grid.decibels(row: 10, column: 18), 647 - 55 * 15 / 10)
    }

    func testTheGridIsInOrderAndTheSameEveryTime() throws {
        let world = try busy(trackWorld(), [nil, .dr1000, .steam])
        let before = try JSONEncoder().encode(world)
        let first = world.railNoiseGrid(), second = world.railNoiseGrid()
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.cells, first.cells.sorted { $0.position < $1.position })
        XCTAssertEqual(Set(first.cells.map(\.position)).count, first.cells.count)
        XCTAssertFalse(first.cells.isEmpty)
        XCTAssertTrue(first.cells.allSatisfy { $0.decibels > 0 && first.decibels(row: $0.position.row, column: $0.position.column) == $0.decibels })
        // Asking changed nothing, and a world loaded again answers alike.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(try encoder.encode(world), try encoder.encode(JSONDecoder().decode(GameWorld.self, from: before)))
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: before).railNoiseGrid(), first)
        XCTAssertEqual(world.railTraffic().first?.sources.map(\.traction), [.electricMultiple, .dieselMultiple, .steam])
    }

    func testKindsOfTrainsOnOneLineAddUp() throws {
        // 40 trains a day of each of three kinds: 64.0, 69.0 and 73.0 dB
        // less 3.9 (10·log10(0.4) = −3.98).
        let traffic = try XCTUnwrap(busy(trackWorld(), [nil, .dr1000, .steam]).railTraffic().first)
        XCTAssertEqual(traffic.sources.map(\.dayTrains), [40_000, 40_000, 40_000])
        XCTAssertEqual(traffic.sources.map { $0.level() }, [601, 651, 691])
        // 10^6.01 + 10^6.51 + 10^6.91 = 10^7.091.
        XCTAssertEqual(RailNoise.level(of: traffic.sources, slowed: false), 709)
    }

    func testAFreightLineIsLouder() throws {
        XCTAssertEqual(try busy(trackWorld(freight: true)).railTraffic().first?.sources.first?.level(), 677)
    }

    /// 2 km of high-speed line: louder than its 68.7 dB only where line and
    /// train both pass 250 km/h, and the curves let them.
    func testOnlyTrainsPlannedPast250AreFast() throws {
        var world = try busy(trackWorld(gauge: .shinkansen), [.highSpeed])
        XCTAssertEqual(world.railTraffic().first?.sources.map(\.isFast), [false], "the line is planned slower")
        try world.setLinePerformance(main, to: .highSpeed)
        XCTAssertEqual(world.railTraffic().first?.sources.map(\.isFast), [true])
        XCTAssertEqual(world.railNoiseGrid().decibels(row: 10, column: 9), 717 - 60)
        world.setCurveSpeedLimits(true)
        XCTAssertEqual(world.railNoiseGrid().decibels(row: 10, column: 9), 717 - 60, "straight track")
        // Another train on the line, not so fast.
        try addTrains([nil], to: main, in: &world)
        XCTAssertEqual(world.railTraffic().first?.sources.map(\.isFast), [false, true])
    }

    /// A curve that keeps every train below 250 km/h takes the speed's 3 dB
    /// off, in a world whose trains keep to it.
    func testACurveSlowsFastTrains() throws {
        var world = GameWorld(bounds: try WorldBounds(width: 81_920, height: 81_920), economy: fixtureEconomy(balance: 100_000_000, costs: testCosts))
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 10_240, y: Self.trackY)), b = try world.buildTrackNode(at: WorldCoordinate(x: 51_200, y: Self.trackY + 40_960))
        // A quarter circle of 640 m.
        try world.buildTrackEdge(from: a, to: b, curve: .cubic(PlanPoint(x: 10_240 + 22_622, y: Self.trackY), PlanPoint(x: 51_200, y: Self.trackY + 40_960 - 22_622)), gauge: .shinkansen)
        let length = try XCTUnwrap(world.network.edge(edge)).length
        try world.buildStation(named: "Alpha", at: PlanPoint(x: 10_240, y: Self.trackY))
        try world.buildStation(named: "Beta", at: PlanPoint(x: 51_200, y: Self.trackY + 40_960))
        try world.addTrackPlatform(alpha, on: edge, from: 0, to: 512)
        try world.addTrackPlatform(beta, on: edge, from: length - 512, to: length)
        try world.createLine(named: "Main", stops: [alpha, beta])
        try world.setLinePerformance(main, to: .highSpeed)
        world = try busy(world, [.highSpeed])
        let free = world.railNoiseGrid()
        world.setCurveSpeedLimits(true)
        let slowed = world.railNoiseGrid()
        XCTAssertEqual(free.cells.map(\.position), slowed.cells.map(\.position))
        XCTAssertTrue(zip(free.cells, slowed.cells).allSatisfy { $0.decibels == $1.decibels + 30 })
    }

    // MARK: - Structures and barriers in a world

    func testAViaductIsLouderNearAndATunnelSilent() throws {
        let surface = southward(try busy(trackWorld()).railNoiseGrid())
        let viaduct = southward(try busy(trackWorld(height: 1_024, structure: .elevated)).railNoiseGrid())
        XCTAssertEqual(zip(viaduct, surface).map { $0 - $1 }, [30, 30, 0, 0, 0, 0, 0, 0, 0, 0, 0], "64 m away and not 128")
        let tunnel = try busy(trackWorld(height: -1_024, structure: .tunnel))
        XCTAssertFalse(tunnel.railTraffic().isEmpty, "trains run through it")
        XCTAssertEqual(tunnel.railNoiseGrid().cells, [])
    }

    /// A hill over the middle of the track: the tunnel is heard at its two
    /// portals, the last 16 m either end, and nowhere between.
    func testATunnelIsHeardAtItsPortals() throws {
        var world = GameWorld(bounds: try WorldBounds(width: 262_144, height: 262_144), economy: fixtureEconomy(balance: 100_000_000, costs: testCosts))
        // Corner columns, 64 m apart: 40 m high from column 6 to 13.
        let heights = (0..<GroundBlock.side).flatMap { _ in (0..<GroundBlock.side).map { Int16((6...13).contains($0) ? 40 : 0) } }
        try world.setGround([GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights)!])
        // Half a length off the cells, so each middle lies inside a length.
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 5_632, y: 38_912)), b = try world.buildTrackNode(at: WorldCoordinate(x: 62_976, y: 38_912))
        try world.buildTrackEdge(from: a, to: b, structure: .automatic)
        try addStations(at: 5_632, 62_976, in: &world)
        try world.createLine(named: "Main", stops: [alpha, beta])
        world = try busy(world)
        let tunnel = try XCTUnwrap(world.network.edge(edge)?.sectionSpans.first { $0.kind == .tunnel })
        let grid = world.railNoiseGrid()

        // Each cell of row 11, 128 m south of the track, by the length
        // under its middle.
        var kinds: Set<String> = []
        for column in 2..<15 {
            let index = (Int64(column) * 4_096 + 2_048 - 5_632) / 1_024
            let start = index * 1_024
            let level = grid.decibels(row: 11, column: column)
            if start >= tunnel.start, start < tunnel.end {
                if start == tunnel.start || start + 1_024 == tunnel.end {
                    kinds.insert("portal")
                    XCTAssertEqual(level, 647 - 105 + 30, "column \(column)")
                } else {
                    kinds.insert("tunnel")
                    XCTAssertEqual(level, 0, "column \(column)")
                }
            } else {
                kinds.insert("open")
                XCTAssertGreaterThan(level, 0, "column \(column)")
            }
        }
        XCTAssertEqual(kinds, ["portal", "tunnel", "open"], "\(tunnel)")

        // Whichever columns the portals fall in, a barrier asked for beside
        // every length is asked only of those that are heard: the open ones
        // and the two portals.
        var asked: Set<Int> = []
        _ = world.railNoiseGrid { site in
            asked.insert(site.length)
            return .none
        }
        let first = Int(tunnel.start / 1_024), last = Int(tunnel.end / 1_024) - 1
        XCTAssertTrue(asked.isDisjoint(with: Set(first + 1..<last)))
        XCTAssertFalse(asked.isEmpty)
    }

    /// A tunnel that ends at a node is heard there where the next edge is
    /// in the open.
    func testAPortalAtANode() throws {
        var world = GameWorld(bounds: try WorldBounds(width: 262_144, height: 262_144), economy: fixtureEconomy(balance: 100_000_000, costs: testCosts))
        let heights = (0..<GroundBlock.side).flatMap { _ in (0..<GroundBlock.side).map { Int16((6...13).contains($0) ? 40 : 0) } }
        try world.setGround([GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights)!])
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 38_912)), b = try world.buildTrackNode(at: WorldCoordinate(x: 63_488, y: 38_912))
        try world.buildTrackEdge(from: a, to: b, structure: .automatic)
        try addStations(at: 6_144, 63_488, in: &world)
        try world.createLine(named: "Main", stops: [alpha, beta])
        let whole = try busy(world)
        let tunnel = try XCTUnwrap(world.network.edge(edge)?.sectionSpans.first { $0.kind == .tunnel })
        try world.splitTrackEdge(edge, at: tunnel.start)
        let cut = try busy(world)
        XCTAssertEqual(cut.railTraffic().count, 2)
        // The tunnel's edge now begins at a portal node, so its first length
        // is heard, by every cell west of it, and its second is not.
        let bored = try XCTUnwrap(cut.network.edges.first { $0.sectionSpans.first?.kind == .tunnel })
        XCTAssertTrue(cut.isTunnelPortal(bored.from))
        var asked: Set<RailNoise.BarrierSite> = []
        let after = cut.railNoiseGrid { site in
            asked.insert(site)
            return .none
        }
        XCTAssertTrue(asked.contains(RailNoise.BarrierSite(edge: bored.id, length: 0, side: .right)))
        XCTAssertFalse(asked.contains { $0.edge == bored.id && $0.length == 1 })
        // Hearing the two parts apart, the cell at the mouth is louder.
        let mouth = Int((6_144 + tunnel.start) / 4_096)
        XCTAssertGreaterThan(after.decibels(row: 9, column: mouth), whole.railNoiseGrid().decibels(row: 9, column: mouth))
    }

    /// The grid asks which barrier stands on the cell's side of the nearest
    /// length; a higher one never makes a cell louder, and a high-rise
    /// hears the lower two half as well shut out.
    func testBarriersInAWorld() throws {
        var world = try trackWorld()
        world.setCityBuildings(true)
        try world.setLand([
            LandCell(row: 11, column: 9, use: .residential, residents: 40_000, jobs: 0), LandCell(row: 11, column: 10, use: .residential, residents: 10, jobs: 0),
        ])
        XCTAssertEqual(world.buildings.building(row: 11, column: 9)?.density, .d4)
        XCTAssertNotEqual(world.buildings.building(row: 11, column: 10)?.density, .d4)
        world = try busy(world)
        let grids = NoiseBarrierRank.allCases.map { rank in world.railNoiseGrid { _ in rank } }
        XCTAssertEqual(grids[0], world.railNoiseGrid())
        for cell in grids[0].cells {
            let levels = grids.map { $0.decibels(row: cell.position.row, column: cell.position.column) }
            XCTAssertEqual(levels, levels.sorted(by: >))
            XCTAssertEqual(levels[4], cell.decibels - 150)
        }
        XCTAssertEqual(grids.map { $0.decibels(row: 11, column: 9) }, [577, 562, 537, 467, 427])
        XCTAssertEqual(grids.map { $0.decibels(row: 11, column: 10) }, [577, 547, 497, 467, 427])

        // From Alpha east to Beta, north is on the left.
        let left = world.railNoiseGrid { $0.side == .left ? .absorptiveWall240cm : .none }
        XCTAssertEqual(left.decibels(row: 8, column: 9), grids[2].decibels(row: 8, column: 9))
        XCTAssertEqual(left.decibels(row: 10, column: 9), grids[0].decibels(row: 10, column: 9))
        // Only beside the length column 9 hears: its middle is 28,672 along,
        // where length 27 ends and 28 begins, and the first is as near.
        let short = world.railNoiseGrid { $0 == RailNoise.BarrierSite(edge: .edge(1), length: 27, side: .right) ? .fullAcousticTube : .none }
        let changed = short.cells.filter { cell in cell.decibels != grids[0].decibels(row: cell.position.row, column: cell.position.column) }
        XCTAssertFalse(changed.isEmpty)
        // Row 9's middle is on the track itself, which counts as the right.
        XCTAssertEqual(changed.map(\.position), (9...17).map { CellPosition(row: $0, column: 9) })
    }

    // MARK: - Diesel

    func testTheShareOfDieselTrains() throws {
        let world = try busy(trackWorld(), [nil, .dr1000, .steam, .emu800])
        XCTAssertEqual(world.townDieselSharePermille(of: alpha), 500)
        XCTAssertEqual(world.townDieselSharesPermille(), [alpha, beta].map { RailNoise.DieselShare(station: $0, permille: 500) })
        XCTAssertNil(world.townDieselSharePermille(of: StationID(rawValue: 9)))
        XCTAssertEqual(try busy(trackWorld()).townDieselSharePermille(of: alpha), 0)
        XCTAssertEqual(try busy(trackWorld(), [.r100ChuKuang]).townDieselSharePermille(of: alpha), 1_000)
        XCTAssertEqual(try trackWorld().townDieselSharePermille(of: alpha), 0, "no trains")
    }

    // MARK: - The world's own size

    /// Decision 1805 keeps nothing in the world: noise is worked out when
    /// asked.
    func testTheWorldHoldsNothingOfNoise() throws {
        let names = Mirror(reflecting: try makeWorld()).children.compactMap { $0.label?.lowercased() }
        XCTAssertFalse(names.isEmpty)
        XCTAssertFalse(names.contains { $0.contains("noise") || $0.contains("barrier") || $0.contains("traction") || $0.contains("diesel") }, "\(names)")
        // The world as it was before decision 1805, on 64-bit Apple
        // platforms. A later change that gives the world a property of its
        // own moves this number: put the new one here.
        #if canImport(Darwin)
        XCTAssertEqual(MemoryLayout<GameWorld>.size, 2_824)
        #endif
    }
}
