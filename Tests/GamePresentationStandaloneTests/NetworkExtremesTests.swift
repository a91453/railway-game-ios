@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2011: the network's records, read from the world.
final class NetworkExtremesTests: XCTestCase {
    private let metre = WorldCoordinate.unitsPerMetre
    /// The middle of a new game's world, in metres, is far from every edge.
    private func point(_ east: Int64, _ south: Int64, in world: GameWorld) -> PlanPoint {
        PlanPoint(x: world.bounds.width / 2 + east * metre, y: world.bounds.height / 2 + south * metre)
    }

    private func station(_ name: String, _ east: Int64, _ south: Int64, in world: inout GameWorld) throws -> StationID {
        try world.buildStation(named: name, at: point(east, south, in: world)).id
    }

    /// A line that has sent out a train.
    @discardableResult
    private func line(_ name: String, _ stops: [StationID], in world: inout GameWorld, runs: Bool = true) throws -> LineID {
        let id = try world.createLine(named: name, stops: stops).id
        if runs, let index = world.lines.firstIndex(where: { $0.id == id }) { world.lines[index].lastDispatch = world.clock.now }
        return id
    }

    /// Writes yesterday's riders, the clock having gone on a day.
    private func ride(_ riders: [LineID: Int64], in world: inout GameWorld) {
        var accounts = LineAccounts()
        for (line, count) in riders.sorted(by: { $0.key < $1.key }) {
            var tally = LineTally()
            tally.boardings = count
            var records = LineRecords(line: line)
            records.record(tally, day: 0)
            accounts.lines.append(records)
        }
        world.lineAccounts = accounts
        world.clock = GameClock(now: GameTime(seconds: GameTime.secondsPerDay + 3_600))
    }

    private func newWorld(anchor: GeoAnchor? = nil) -> GameWorld {
        GameWorld.newGame(anchor: anchor)
    }

    // MARK: Nothing yet

    func testAnEmptyNetworkHasNoRecords() {
        let records = NetworkExtremes(world: newWorld())
        XCTAssertTrue(records.isEmpty)
        XCTAssertEqual(records.sections(in: .traditionalChinese), [])
    }

    /// Stations no train has called at, and a line that never ran, hold no
    /// record.
    func testOnlyWhatHasOpenedCounts() throws {
        var world = newWorld()
        let a = try station("A", 0, 0, in: &world), b = try station("B", 1_000, 0, in: &world)
        _ = try station("Alone", 0, -3_000, in: &world)
        let idle = try line("Idle", [a, b], in: &world, runs: false)
        XCTAssertTrue(NetworkExtremes(world: world).isEmpty)

        world.lines[0].lastDispatch = world.clock.now
        let records = NetworkExtremes(world: world)
        XCTAssertEqual(records.mostStations, NetworkExtremes.LineRecord(line: idle, name: "Idle", figure: 2))
        XCTAssertEqual(records.span?.metres, 1_000)
    }

    /// Freight carries no one: neither its line nor its stations count.
    func testAFreightLineHoldsNoRecord() throws {
        var world = newWorld()
        let a = try station("A", 0, 0, in: &world), b = try station("B", 1_000, 0, in: &world)
        try line("Goods", [a, b], in: &world)
        XCTAssertFalse(NetworkExtremes(world: world).isEmpty)
        world.lines[0].isFreight = true
        XCTAssertTrue(NetworkExtremes(world: world).isEmpty)
    }

    // MARK: Stations

    func testTheStationsFarthestEachWay() throws {
        var world = newWorld()
        let middle = try station("Middle", 0, 0, in: &world)
        let north = try station("North", 100, -2_000, in: &world), south = try station("South", -100, 1_500, in: &world)
        let east = try station("East", 2_500, 10, in: &world), west = try station("West", -1_800, 20, in: &world)
        try line("One", [north, middle, south], in: &world)
        try line("Two", [west, middle, east], in: &world)
        let records = NetworkExtremes(world: world)
        XCTAssertEqual(records.farthest.mapValues(\.station), [.north: north, .south: south, .east: east, .west: west])
        XCTAssertNil(records.farthest[.north]?.coordinate, "a blank map lies nowhere on the Earth")
        XCTAssertEqual(records.span?.from.station, east)
        XCTAssertEqual(records.span?.to.station, west)
        XCTAssertEqual(records.span?.metres, 4_300)
    }

    /// Of two as far the one built first; a way they do not differ in is
    /// left out.
    func testStationsInARowHaveNoNorthOrSouth() throws {
        var world = newWorld()
        let a = try station("A", 0, 0, in: &world), b = try station("B", 1_000, 0, in: &world)
        let c = try station("C", 1_000, 0, in: &world)
        try line("One", [a, b], in: &world)
        try line("Two", [a, c], in: &world)
        let records = NetworkExtremes(world: world)
        XCTAssertEqual(records.farthest.mapValues(\.station), [.west: a, .east: b])
    }

    /// On a real-world map the place is where the station is on the Earth,
    /// and the distance is over the Earth, not across the stretched map.
    func testARealWorldMapGivesPlacesAndTrueDistances() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 60.17, longitudeDegrees: 24.94))
        var world = newWorld(anchor: anchor)
        let a = try station("A", 0, 0, in: &world), b = try station("B", 0, -7_000, in: &world)
        try line("One", [a, b], in: &world)
        let records = NetworkExtremes(world: world)
        let north = try XCTUnwrap(records.farthest[.north]?.coordinate), south = try XCTUnwrap(records.farthest[.south]?.coordinate)
        XCTAssertEqual(south.latitude, 60.17, accuracy: 0.001)
        XCTAssertEqual(south.longitude, 24.94, accuracy: 0.001)
        XCTAssertEqual(north.latitude, 60.17 + 7_000 / 111_195, accuracy: 0.001)
        let metres = Double(try XCTUnwrap(records.span?.metres))
        XCTAssertEqual(metres, (north.latitude - south.latitude) * 111_195, accuracy: 5)
    }

    /// The hub counts the lines a walk away too; without two lines meeting
    /// there is none.
    func testTheHubIsWhereMostLinesMeet() throws {
        var world = newWorld()
        let a = try station("A", 0, 0, in: &world), b = try station("B", 2_000, 0, in: &world), c = try station("C", 4_000, 0, in: &world)
        try line("One", [a, b], in: &world)
        XCTAssertNil(NetworkExtremes(world: world).hub)

        try line("Two", [b, c], in: &world)
        var hub = try XCTUnwrap(NetworkExtremes(world: world).hub)
        XCTAssertEqual(hub.station.station, b)
        XCTAssertEqual(hub.lines, 2)

        // 300 m from C, a walk: two more lines, against none more at B.
        let near = try station("Near C", 4_300, 0, in: &world), far = try station("Far", 6_000, 0, in: &world)
        try line("Three", [near, far], in: &world)
        try line("Four", [near, far], in: &world)
        hub = try XCTUnwrap(NetworkExtremes(world: world).hub)
        XCTAssertEqual(hub.station.station, near, "of two that reach three lines, the one more call at itself")
        XCTAssertEqual(hub.lines, 3)

        // Linked however far apart (decision 81).
        try world.linkTransfer(a, near)
        hub = try XCTUnwrap(NetworkExtremes(world: world).hub)
        XCTAssertEqual(hub.station.station, near)
        XCTAssertEqual(hub.lines, 4)
    }

    // MARK: Lines

    func testTheLineWithTheMostStations() throws {
        var world = newWorld()
        let stops = try (0..<4).map { try station("S\($0)", Int64($0) * 1_000, 0, in: &world) }
        try line("Short", Array(stops.prefix(2)), in: &world)
        let first = try line("Long", stops, in: &world)
        try line("As Long", stops, in: &world)
        let most = try XCTUnwrap(NetworkExtremes(world: world).mostStations)
        XCTAssertEqual(most, NetworkExtremes.LineRecord(line: first, name: "Long", figure: 4), "of two as good the first")
        XCTAssertNil(NetworkExtremes(world: world).longestLine, "a line with no track to run on has no length")
    }

    /// The longest by the way its trains go, the flow report's length.
    func testTheLongestLine() throws {
        var world = newWorld()
        var ids: [LineID] = []
        for (row, length) in [Int64(1_000), 3_000].enumerated() {
            let y = world.bounds.height / 2 + Int64(row) * 500 * metre
            let left = world.bounds.width / 2
            let from = try world.buildTrackNode(at: WorldCoordinate(x: left, y: y)), to = try world.buildTrackNode(at: WorldCoordinate(x: left + length * metre, y: y))
            let edge = try world.buildTrackEdge(from: from, to: to)
            var stops: [StationID] = []
            for (name, start) in [("W", Int64(10)), ("E", length - 210)] {
                let stop = try world.buildStation(named: "\(name)\(row)", at: PlanPoint(x: left + (start + 100) * metre, y: y)).id
                try world.addTrackPlatform(stop, on: edge, from: start * metre, to: (start + 200) * metre)
                stops.append(stop)
            }
            ids.append(try line("Line \(row)", stops, in: &world))
        }
        let longest = try XCTUnwrap(NetworkExtremes(world: world).longestLine)
        XCTAssertEqual(longest.line, ids[1])
        XCTAssertEqual(longest.figure, NetworkFlowReport.lineRows(of: world).map(\.length).max())
        XCTAssertGreaterThan(longest.figure, 2_000 * metre)
    }

    /// Yesterday's three busiest; a line nobody rode is never one.
    func testTheBusiestLines() throws {
        var world = newWorld()
        let a = try station("A", 0, 0, in: &world), b = try station("B", 1_000, 0, in: &world)
        let lines = try (0..<5).map { try line("L\($0)", [a, b], in: &world) }
        XCTAssertEqual(NetworkExtremes(world: world).busiestLines, [])
        ride([lines[0]: 10, lines[1]: 0, lines[2]: 30], in: &world)
        XCTAssertEqual(NetworkExtremes(world: world).busiestLines.map(\.line), [lines[2], lines[0]])
        ride([lines[0]: 10, lines[1]: 20, lines[2]: 30, lines[3]: 20, lines[4]: 5], in: &world)
        XCTAssertEqual(NetworkExtremes(world: world).busiestLines.map(\.line), [lines[2], lines[1], lines[3]])
        XCTAssertEqual(NetworkExtremes(world: world).busiestLines.map(\.figure), [30, 20, 20])
    }

    // MARK: What the card says

    func testTheCardInThreeLanguages() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.05, longitudeDegrees: 121.5))
        var world = newWorld(anchor: anchor)
        let a = try station("台北", 0, 0, in: &world), b = try station("板橋", -5_000, 4_000, in: &world)
        let one = try line("藍線", [a, b], in: &world), two = try line("紅線", [a, b], in: &world)
        ride([one: 12_345, two: 1], in: &world)
        let records = NetworkExtremes(world: world)

        func texts(_ language: DisplayLanguage) -> [String] {
            records.sections(in: language).flatMap { [$0.title] + $0.rows.map { "\($0.title)|\($0.holder)|\($0.detail ?? "")" } }
        }
        XCTAssertEqual(texts(.traditionalChinese), [
            "車站", "最北端車站|台北|北緯 25.05°、東經 121.50°", "最南端車站|板橋|北緯 25.01°、東經 121.45°",
            "最東端車站|台北|北緯 25.05°、東經 121.50°", "最西端車站|板橋|北緯 25.01°、東經 121.45°",
            "相距最遠的兩站|台北 ↔ 板橋|直線距離 6.4 公里", "最多路線交會的車站|台北|可轉乘 2 條路線",
            "路線", "車站最多的路線|藍線|2 座車站", "昨日最熱門路線", "第 1 名|藍線|12,345 人次", "第 2 名|紅線|1 人次",
        ])
        XCTAssertEqual(texts(.english), [
            "Stations", "Northernmost station|台北|25.05° N, 121.50° E", "Southernmost station|板橋|25.01° N, 121.45° E",
            "Easternmost station|台北|25.05° N, 121.50° E", "Westernmost station|板橋|25.01° N, 121.45° E",
            "Farthest apart|台北 ↔ 板橋|6.4 km in a straight line", "Busiest interchange|台北|Change between 2 lines",
            "Lines", "Line with the most stations|藍線|2 stations", "Busiest Lines Yesterday", "Rank 1|藍線|12,345 riders", "Rank 2|紅線|1 rider",
        ])
        let japanese = texts(.japanese)
        XCTAssertTrue(japanese.contains("1位|藍線|12,345人"), "\(japanese)")
        XCTAssertEqual(japanese.count, 12)
        XCTAssertTrue(japanese.contains { $0.hasPrefix("最北端の駅|台北|北緯25.05°") }, "\(japanese)")
        XCTAssertTrue(Set(japanese).isDisjoint(with: texts(.english)), "every sentence has its Japanese")
        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let rows = records.sections(in: language).flatMap(\.rows)
            XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
        }
    }

    func testPlacesSouthAndWest() {
        let place = NetworkExtremes.Coordinate(latitude: -33.8651, longitude: -70.5)
        XCTAssertEqual(place.text(in: .english), "33.87° S, 70.50° W")
        XCTAssertEqual(place.text(in: .traditionalChinese), "南緯 33.87°、西經 70.50°")
    }
}
