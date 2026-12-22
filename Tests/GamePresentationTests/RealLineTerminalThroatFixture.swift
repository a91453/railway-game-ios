import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1835: a made-up line of three stations on flat ground, bought
/// as a real one is, for the terminal throat's tests: no map's data in
/// it, so nothing here moves when a map's data is refreshed.
@MainActor
enum RealLineTerminalThroatFixture {
    static let stops = ["測試甲", "測試乙", "測試丙"]
    static let latitude = 23.0, longitude = 120.5

    /// Which side its trains keep to: a system of each kind, so the line
    /// keeps the side ``RealBranchLine/keepsRight`` gives it. The networks
    /// are no real line's; `colour` is a real line's of that system, which
    /// the railways' files must name.
    enum Side: String, CaseIterable {
        case left, right

        var system: String { self == .left ? "hkmtr" : "krtc" }
        var network: String { self == .left ? "TESTLEFT" : "TESTRIGHT" }
        var colour: String { self == .left ? "hkmtr|TWL" : "krtc|KR" }
    }

    static func line(_ side: Side) -> RealBranchLine {
        RealBranchLine(
            network: side.network, english: "Test Line", chinese: "測試線", stops: stops, system: side.system, tier: .metro
        )
    }

    /// Seconds from one end's departure to the other's arrival.
    static let journey: Int64 = 450

    /// Its day: a train from each end every `headway` seconds from 05:30
    /// to 23:00, those from the far end `phase` later, turning back after
    /// as long as `tracks` trains standing at each end overnight allow, so
    /// the platforms fill up and a train comes in as another leaves.
    static func timetable(_ side: Side, tracks: Int) throws -> [String: RealLineRuns] {
        let headway: Int64 = tracks == 2 ? 480 : 180, phase: Int64 = 15
        let first: Int64 = 5 * 3_600 + 1_800, last: Int64 = 23 * 3_600
        var runs: [[String: Any]] = []
        var number = 0
        for start in stride(from: first, through: last, by: Int(headway)) {
            for (at, order) in [(start, stops), (start + phase, stops.reversed())] {
                number += 1
                runs.append(["train": "\(number)", "days": Array(0..<7), "calls": [
                    [order[0], at, at], [order[1], at + 210, at + 240], [order[2], at + journey, at + journey],
                ] as [[Any]]])
            }
        }
        let line: [String: Any] = [
            "id": "\(side.system):\(side.network)", "stops": stops, "overnight": [stops[0]: tracks, stops[2]: tracks],
            "tracks": [stops[0]: tracks, stops[1]: 2, stops[2]: tracks], "runs": runs,
        ]
        return try RealLineRuns.metroLines(data: JSONSerialization.data(withJSONObject: ["lines": [line]]))
    }

    /// Its way, some 3 km a leg, west to east; with `bend`, on arcs of
    /// about 800 m radius either side of its middle station.
    static func way(bend: Bool) -> [(east: Double, north: Double)] {
        stride(from: 0.0, through: 6_000, by: 50).map { east in
            guard bend else { return (east, 0) }
            return (east, 200 * sin(east / 6_000 * 2 * .pi))
        }
    }

    static func railways(_ side: Side, tracks: Int, bend: Bool = false) throws -> RealRailways {
        let perNorth = 111_194.9, perEast = 111_194.9 * cos(latitude * .pi / 180)
        func coordinate(_ point: (east: Double, north: Double)) -> [Double] { [longitude + point.east / perEast, latitude + point.north / perNorth] }
        let way = way(bend: bend)
        func collection(_ features: [[String: Any]]) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": features])
        }
        let lines: [[String: Any]] = [[
            "type": "Feature", "properties": ["sys": side.system, "name": "測試線", "sortKey": 0, "lineKey": side.colour],
            "geometry": ["type": "LineString", "coordinates": way.map(coordinate)],
        ]]
        let stations: [[String: Any]] = zip(stops, [way[0], way[way.count / 2], way[way.count - 1]]).map { name, point in
            [
                "type": "Feature", "properties": ["sys": side.system, "name": name, "lineKey": side.colour],
                "geometry": ["type": "Point", "coordinates": coordinate(point)],
            ]
        }
        let names: [String: Any] = ["systems": [side.system: Dictionary(uniqueKeysWithValues: stops.map { ($0, ["en": $0, "ja": $0]) })]]
        return try RealRailways(
            lines: collection(lines), stations: collection(stations), names: JSONSerialization.data(withJSONObject: names),
            metroRuns: timetable(side, tracks: tracks)
        )
    }

    /// A game on flat ground round the line, its railways the line's alone.
    static func session(_ side: Side, tracks: Int, bend: Bool = false, rules: NewGameRules = .realistic) throws -> GameSession {
        let anchor = try XCTUnwrap(GeoAnchor(latitude: Int64(latitude * 10_000_000), longitude: Int64((longitude + 0.03) * 10_000_000)))
        let world = GameWorld.newGame(
            anchor: anchor, bounds: try WorldBounds(width: 1 << 20, height: 1 << 20), balance: Money(1_000_000_000_000), rules: rules
        )
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try railways(side, tracks: tracks, bend: bend)
        return session
    }

    /// Its two ends' throats, both main tracks running in to `tracks`
    /// platform tracks: two as a side platform outside each, five as an
    /// island outside each main track and one more on the right.
    static func throats(_ side: Side, tracks: Int, tail: RealLineTerminalThroat.Tail) -> [RealLineTerminalThroat] {
        typealias Track = RealLineTerminalThroat.PlatformTrack
        let mains = [Track("1", offset: 0, level: 0, main: .first), Track("2", offset: -5, level: 1, main: .second)]
        let loops = [
            Track("3", offset: 11, level: 1, main: .first), Track("4", offset: -16, level: 2, main: .second), Track("5", offset: 16, level: 2, main: .first),
        ]
        return [stops[0], stops[2]].map {
            RealLineTerminalThroat(line: line(side).id, stop: $0, form: .scissors(tail: tail), tracks: mains + loops.prefix(tracks - 2))
        }
    }

    /// The line laid in `session` with `throats` for its ends.
    static func offer(_ side: Side, in session: GameSession, throats: [RealLineTerminalThroat]) -> RealLineOffer {
        var laying = session.realLineLaying
        laying.terminalThroats = throats
        return laying.offer(for: line(side))
    }

    /// A value's name, the same wherever its content is: 64-bit FNV-1a of
    /// its JSON with sorted keys.
    static func digest(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in try encoder.encode(value) { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        return String(hash, radix: 16)
    }
}
