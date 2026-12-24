import Foundation
import GameCore

// The network's records (decision 2011): the stations farthest north,
// south, east and west, the longest line and the one with the most
// stations, yesterday's three busiest lines, the two stations farthest
// apart and the station where the most lines meet. Read from the world,
// never stored; it costs a journey a line, so it is worked out off the
// main thread.
//
// Only what passengers can ride counts: the passenger lines that have sent
// out a train or were bought, and the stations they call at. A line's
// length and riders are the flow report's (``NetworkFlowReport/lineRows(of:)``,
// decision 416), so the two screens never disagree.

/// The records of a network.
public struct NetworkExtremes: Hashable, Sendable {
    public enum Direction: CaseIterable, Hashable, Sendable {
        case north, south, east, west
    }

    /// Where a station is on the Earth, in degrees.
    public struct Coordinate: Hashable, Sendable {
        public let latitude: Double
        public let longitude: Double

        /// "25.13° N, 121.74° E".
        public func text(in language: DisplayLanguage) -> String {
            let north = Self.degrees(latitude), east = Self.degrees(longitude)
            let first = latitude < 0 ? language.text("\(north)° S", "南緯 \(north)°") : language.text("\(north)° N", "北緯 \(north)°")
            let second = longitude < 0 ? language.text("\(east)° W", "西經 \(east)°") : language.text("\(east)° E", "東經 \(east)°")
            return first + language.text(", ", "、") + second
        }

        private static func degrees(_ value: Double) -> String {
            String(format: "%.2f", abs(value))
        }
    }

    public struct StationRecord: Hashable, Sendable {
        public let station: StationID
        public let name: String
        /// `nil` on a blank map, which lies nowhere on the Earth.
        public let coordinate: Coordinate?
    }

    /// A line and the figure it holds the record with.
    public struct LineRecord: Hashable, Sendable {
        public let line: LineID
        public let name: String
        /// World units, stations or riders, by the record.
        public let figure: Int64
    }

    /// The two stations farthest apart.
    public struct Span: Hashable, Sendable {
        public let from: StationRecord
        public let to: StationRecord
        /// In a straight line: over the Earth on a real-world map.
        public let metres: Int64
    }

    /// The station passengers can change between the most lines at.
    public struct Hub: Hashable, Sendable {
        public let station: StationRecord
        /// The lines calling there or a walk away.
        public let lines: Int
    }

    /// How many of the busiest lines are named.
    public static let busiestShown = 3

    /// The stations farthest each way: none with fewer than two stations,
    /// and no two opposite ways the stations do not differ in.
    public let farthest: [Direction: StationRecord]
    /// By the way its trains go, once along it.
    public let longestLine: LineRecord?
    public let mostStations: LineRecord?
    /// Yesterday's, the most riders first; a line nobody rode is not one.
    public let busiestLines: [LineRecord]
    public let span: Span?
    /// `nil` where no two lines meet.
    public let hub: Hub?

    public var isEmpty: Bool {
        farthest.isEmpty && longestLine == nil && mostStations == nil && busiestLines.isEmpty && span == nil && hub == nil
    }

    /// The records of `world` now. Of two as good the one built first, by
    /// ID, holds a record.
    public init(world: GameWorld) {
        let bought = Set(world.acquisitions.compactMap(\.line))
        let lines = world.lines.filter { !$0.isFreight && (bought.contains($0.id) || Self.hasSentATrain($0)) }.sorted { $0.id < $1.id }
        var calling: [StationID: Set<LineID>] = [:]
        for line in lines {
            for stop in line.stops { calling[stop, default: []].insert(line.id) }
        }
        let stations = world.stations.filter { calling[$0.id] != nil && !$0.isDepot && !$0.isSignal }.sorted { $0.id < $1.id }
        let frame = RealWorldFrame(world: world)
        func record(_ station: Station) -> StationRecord {
            let place = frame?.coordinate(worldX: Double(station.point.x), worldY: Double(station.point.y))
            return StationRecord(
                station: station.id, name: station.name, coordinate: place.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
            )
        }

        // Up the map is north.
        var farthest: [Direction: StationRecord] = [:]
        if let north = stations.min(by: { $0.point.y < $1.point.y }), let south = Self.first(of: stations, by: \.point.y), north.point.y < south.point.y {
            farthest[.north] = record(north)
            farthest[.south] = record(south)
        }
        if let west = stations.min(by: { $0.point.x < $1.point.x }), let east = Self.first(of: stations, by: \.point.x), west.point.x < east.point.x {
            farthest[.west] = record(west)
            farthest[.east] = record(east)
        }
        self.farthest = farthest
        span = Self.span(of: stations.map(record), points: stations.map(\.point))

        let open = Set(lines.map(\.id))
        let rows = NetworkFlowReport.lineRows(of: world).filter { open.contains($0.line) }
        longestLine = Self.first(of: rows, by: \.length).flatMap {
            $0.length > 0 ? LineRecord(line: $0.line, name: $0.name, figure: $0.length) : nil
        }
        let called = Set(stations.map(\.id))
        mostStations = Self.first(of: lines.map { LineRecord(line: $0.id, name: $0.name, figure: Int64(called.intersection($0.stops).count)) }, by: \.figure)
            .flatMap { $0.figure > 1 ? $0 : nil }
        busiestLines = rows.filter { $0.ridership > 0 }.sorted { ($1.ridership, $0.line) < ($0.ridership, $1.line) }.prefix(Self.busiestShown)
            .map { LineRecord(line: $0.line, name: $0.name, figure: $0.ridership) }

        hub = Self.hub(of: stations, calling: calling, in: world).map { Hub(station: record($0.station), lines: $0.lines) }
    }

    /// The first of `items` with the largest value (`max(by:)` gives the
    /// last).
    private static func first<Item>(of items: [Item], by value: (Item) -> Int64) -> Item? {
        items.min { value($0) > value($1) }
    }

    /// Whether `line` has ever sent a train out, on any of its services.
    private static func hasSentATrain(_ line: ServiceLine) -> Bool {
        line.lastDispatch != nil || line.outerLastDispatch != nil || line.endLastDispatch != nil
            || line.patterns.contains { $0.lastDispatch != nil } || line.runDays.contains { $0 != nil }
    }

    /// The two of `stations` farthest apart. On the Earth they are compared
    /// as points on a ball, by the chord between them: the map stretches
    /// the farther a place is from its middle, by a third or more from the
    /// south of Finland to its north.
    private static func span(of stations: [StationRecord], points: [PlanPoint]) -> Span? {
        let places: [SIMD3<Double>] = zip(stations, points).map { station, point in
            guard let at = station.coordinate else { return SIMD3(Double(point.x), Double(point.y), 0) }
            let latitude = at.latitude * .pi / 180, longitude = at.longitude * .pi / 180
            return SIMD3(cos(latitude) * cos(longitude), cos(latitude) * sin(longitude), sin(latitude))
        }
        var farthest = (first: 0, second: 0, squared: 0.0)
        for first in places.indices {
            for second in places.indices.dropFirst(first + 1) {
                let apart = places[second] - places[first]
                let squared = apart.x * apart.x + apart.y * apart.y + apart.z * apart.z
                if squared > farthest.squared { farthest = (first, second, squared) }
            }
        }
        guard farthest.squared > 0 else { return nil }
        let from = stations[farthest.first], to = stations[farthest.second]
        let metres: Double = if let a = from.coordinate, let b = to.coordinate {
            RealStationTransfers.distanceMetres(
                RealRailways.Coordinate(latitude: a.latitude, longitude: a.longitude), RealRailways.Coordinate(latitude: b.latitude, longitude: b.longitude)
            )
        } else {
            farthest.squared.squareRoot() / Double(WorldCoordinate.unitsPerMetre)
        }
        return Span(from: from, to: to, metres: Int64(metres.rounded()))
    }

    /// The station of `stations` with the most lines calling at it or at
    /// one passengers walk to from it (``GameWorld/walkingTransfer(from:to:)``);
    /// of those with as many, the one more call at itself, then the one
    /// more people changed at yesterday.
    private static func hub(of stations: [Station], calling: [StationID: Set<LineID>], in world: GameWorld) -> (station: Station, lines: Int)? {
        var groups: [StationID: TransferGroupID] = [:]
        for group in world.transferGroups {
            for station in group.stations { groups[station] = group.id }
        }
        let yesterday = FinanceHistory.floorDay(world.clock.now) - 1
        let reach = GameWorld.walkingTransferMetres * WorldCoordinate.unitsPerMetre
        var best: (station: Station, rank: (Int, Int, Int64))?
        for station in stations {
            let own = calling[station.id] ?? []
            var lines = own
            for other in stations where other.id != station.id {
                let isNear = abs(other.point.x - station.point.x) < reach && abs(other.point.y - station.point.y) < reach
                // Only those near enough or in its group are asked of the
                // rule, which looks both stations up each time.
                guard isNear || (groups[station.id] != nil && groups[station.id] == groups[other.id]),
                      world.walkingTransfer(from: station.id, to: other.id) != nil
                else { continue }
                lines.formUnion(calling[other.id] ?? [])
            }
            let rank = (lines.count, own.count, world.stationFlow(station.id, onDay: yesterday)?.transferred ?? 0)
            if best.map({ $0.rank < rank }) ?? true { best = (station, rank) }
        }
        guard let best, best.rank.0 > 1 else { return nil }
        return (best.station, best.rank.0)
    }
}

// MARK: - What the card says

extension NetworkExtremes {
    /// One record of the card: what it is for, who holds it, and with what.
    public struct Row: Hashable, Identifiable, Sendable {
        public enum Kind: Hashable, Sendable {
            case farthest(Direction)
            case longestLine, mostStations, span, hub
            /// From 1.
            case busiestLine(place: Int)
        }

        public let kind: Kind
        public let title: String
        public let holder: String
        /// `nil` when there is nothing more to say.
        public let detail: String?
        /// The line that holds it, whose colour stands beside its name.
        public var line: LineID?

        public var id: Kind { kind }

        public var symbolName: String {
            switch kind {
            case .farthest(.north): "arrow.up"
            case .farthest(.south): "arrow.down"
            case .farthest(.east): "arrow.right"
            case .farthest(.west): "arrow.left"
            case .longestLine: "ruler"
            case .mostStations: "list.bullet"
            case .span: "arrow.left.and.right"
            case .hub: "arrow.triangle.swap"
            case .busiestLine(let place): "\(place).circle.fill"
            }
        }
    }

    public struct Section: Hashable, Identifiable, Sendable {
        public let title: String
        public let rows: [Row]

        public var id: String { title }
    }

    public static func title(in language: DisplayLanguage) -> String {
        language.text("Network Records", "路網之最")
    }

    /// What the card says with no record to show.
    public static func emptyText(in language: DisplayLanguage) -> String {
        language.text("Run your first passenger line to set your network's records.", "開通第一條載客路線，就會有路網紀錄。")
    }

    /// The records there are, by what they are about.
    public func sections(in language: DisplayLanguage) -> [Section] {
        let directions = Direction.allCases.compactMap { direction in
            farthest[direction].map {
                Row(kind: .farthest(direction), title: Self.title(of: direction, in: language), holder: $0.name, detail: $0.coordinate?.text(in: language))
            }
        }
        var stations = directions
        if let span {
            let km = WorldBounds.kilometresText(span.metres * WorldCoordinate.unitsPerMetre)
            stations.append(Row(
                kind: .span, title: language.text("Farthest apart", "相距最遠的兩站"), holder: "\(span.from.name) ↔ \(span.to.name)",
                detail: language.text("\(km) km in a straight line", "直線距離 \(km) 公里")
            ))
        }
        if let hub {
            stations.append(Row(
                kind: .hub, title: language.text("Busiest interchange", "最多路線交會的車站"), holder: hub.station.name,
                detail: language.text("Change between \(hub.lines) lines", "可轉乘 \(hub.lines) 條路線")
            ))
        }
        var lines: [Row] = []
        if let longestLine {
            let km = WorldBounds.kilometresText(longestLine.figure)
            lines.append(Row(
                kind: .longestLine, title: language.text("Longest line", "最長的路線"), holder: longestLine.name,
                detail: language.text("\(km) km", "\(km) 公里"), line: longestLine.line
            ))
        }
        if let mostStations {
            let count = mostStations.figure.groupedText
            lines.append(Row(
                kind: .mostStations, title: language.text("Line with the most stations", "車站最多的路線"), holder: mostStations.name,
                detail: language.text("\(count) stations", "\(count) 座車站"), line: mostStations.line
            ))
        }
        let busiest = busiestLines.enumerated().map { index, line in
            let count = line.figure.groupedText
            return Row(
                kind: .busiestLine(place: index + 1), title: language.text("Rank \(index + 1)", "第 \(index + 1) 名"), holder: line.name,
                detail: line.figure == 1 ? language.text("1 rider", "1 人次") : language.text("\(count) riders", "\(count) 人次"), line: line.line
            )
        }
        return [
            Section(title: language.text("Stations", "車站"), rows: stations),
            Section(title: language.text("Lines", "路線"), rows: lines),
            Section(title: language.text("Busiest Lines Yesterday", "昨日最熱門路線"), rows: busiest),
        ].filter { !$0.rows.isEmpty }
    }

    private static func title(of direction: Direction, in language: DisplayLanguage) -> String {
        switch direction {
        case .north: language.text("Northernmost station", "最北端車站")
        case .south: language.text("Southernmost station", "最南端車站")
        case .east: language.text("Easternmost station", "最東端車站")
        case .west: language.text("Westernmost station", "最西端車站")
        }
    }
}
