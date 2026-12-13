import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// SHARED-STATION-LEVEL (2026-11-18, the owner's screenshot of Rovaniemi on
/// 138): a second line bought through a station the company already has
/// keeps that station one station: its platforms beside the first line's,
/// never over them. On Rovaniemi's map the two lines' platforms stand at one
/// height, an island between them; on every map (Rovaniemi, Hong Kong,
/// Taiwan) no platform track of a station lies over another of it.
@MainActor
final class SharedStationLayoutTests: XCTestCase {
    static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// A platform as laid: its station, the line that laid it (by the
    /// purchase it came with), its centre line and its height.
    struct Laid {
        let station: StationID
        let line: String
        let points: [WorldCoordinate]
    }

    /// The platforms of `world`, each with the purchase it came with
    /// (`laidBy`, by the platform), sampled every 4 m along its track.
    static func platforms(of world: GameWorld, laidBy: [TrackPlatform: String]) -> [Laid] {
        world.network.platforms.compactMap { platform -> Laid? in
            guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
            let step: Int64 = 4 * WorldCoordinate.unitsPerMetre
            var points: [WorldCoordinate] = []
            var at: Int64 = platform.start
            while at < platform.end {
                points.append(geometry.location(at: at).position)
                at += step
            }
            points.append(geometry.location(at: platform.end).position)
            return Laid(station: platform.station, line: laidBy[platform] ?? "?", points: points)
        }
    }

    /// Where two platforms of one station lie over each other: within 4 m of
    /// each other in plan (GameCore's least spacing of two tracks side by
    /// side) and 2 m or more apart in height. Each as "station: line over
    /// line".
    static func stacked(_ laid: [Laid], in world: GameWorld) -> [String] {
        var found: [String] = []
        let near = 4 * metre, apart = 2 * metre
        for (i, a) in laid.enumerated() {
            for b in laid[(i + 1)...] where b.station == a.station {
                let over = a.points.contains { p in
                    b.points.contains { q in
                        let dx = Double(p.x - q.x), dy = Double(p.y - q.y)
                        return (dx * dx + dy * dy).squareRoot() < near && abs(Double(p.z - q.z)) >= apart
                    }
                }
                if over { found.append("\(world.station(id: a.station)?.name ?? "?"): \(a.line) / \(b.line)") }
            }
        }
        return found
    }

    /// The least plan distance between a platform of line `a` and one of
    /// line `b` at `station`, in metres, and their heights' greatest
    /// difference.
    static func between(_ a: String, _ b: String, at station: StationID, in laid: [Laid]) -> (distance: Double, height: Double)? {
        let first = laid.filter { $0.station == station && $0.line == a }, second = laid.filter { $0.station == station && $0.line == b }
        guard !first.isEmpty, !second.isEmpty else { return nil }
        var distance = Double.infinity, height = 0.0
        for p in first.flatMap(\.points) {
            for q in second.flatMap(\.points) {
                let dx = Double(p.x - q.x), dy = Double(p.y - q.y)
                distance = min(distance, (dx * dx + dy * dy).squareRoot())
                height = max(height, abs(Double(p.z - q.z)))
            }
        }
        return (distance / metre, height / metre)
    }

    /// The stations two purchases laid platforms at whose platforms stand
    /// more than half a metre apart in height, by name (decision 875: one
    /// station, one level).
    static func uneven(_ laid: [Laid], in world: GameWorld) -> [String] {
        Dictionary(grouping: laid, by: \.station).compactMap { station, platforms -> String? in
            let heights = platforms.flatMap(\.points).map(\.z)
            guard Set(platforms.map(\.line)).count > 1, let low = heights.min(), let high = heights.max(),
                  Double(high - low) > metre / 2 else { return nil }
            return world.station(id: station)?.name
        }.sorted()
    }

    /// How far over the ground each platform of `station` stands at its
    /// middle, in metres.
    static func overGround(_ station: StationID, in world: GameWorld) -> [Double] {
        world.network.platforms(of: station).compactMap { platform in
            guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
            let middle = geometry.location(at: (platform.start + platform.end) / 2).position
            return (Double(middle.z) - Double(world.groundHeight(at: middle.plan) ?? 0)) / metre
        }
    }

    /// Buys `ids` in order on `session`, recording which purchase laid each
    /// platform.
    static func buy(_ ids: [String], on session: GameSession, file: StaticString = #filePath, line: UInt = #line) throws -> [TrackPlatform: String] {
        var laidBy: [TrackPlatform: String] = [:]
        for id in ids {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(ids): \(id) on sale", file: file, line: line)
            let offer = session.realLineOffer(for: real)
            XCTAssertNil(offer.problem, "\(ids): \(id)", file: file, line: line)
            XCTAssertTrue(session.acquireRealLine(offer), "\(ids): \(id): \(session.message?.text ?? "")", file: file, line: line)
            for platform in session.world.network.platforms where laidBy[platform] == nil {
                laidBy[platform] = id
            }
        }
        return laidBy
    }

    // MARK: - Rovaniemi

    /// The owner's screenshot: the Kemijärvi and Muurola lines both end at
    /// Rovaniemi. Bought in either order, the second's platforms there stand
    /// at the first's height (within 0.5 m), beside them (an island's width,
    /// 11 m, between the two lines' nearest tracks, so the 3D map draws one
    /// island between them), and none over another. Before, the second's
    /// four stood 16 m up, each within a metre of one of the first's.
    func testRovaniemisTwoLinesShareOneLevel() throws {
        for order in [["vr:KJA", "vr:MUL"], ["vr:MUL", "vr:KJA"]] {
            let session = try RovaniemiRailwaysTests.rovaniemi()
            let laidBy = try Self.buy(order, on: session)
            let world = session.world
            let laid = Self.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(Self.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(Self.uneven(laid, in: world), [], "\(order)")
            let rovaniemi = try XCTUnwrap(world.stations.first { $0.name == "羅瓦涅米" }?.id)
            let lines = try order.map { id in try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line))) }
            XCTAssertTrue(lines.allSatisfy { $0.stops.contains(rovaniemi) }, "\(order): one Rovaniemi of both lines")
            let pair = try XCTUnwrap(Self.between(order[0], order[1], at: rovaniemi, in: laid), "\(order)")
            XCTAssertLessThanOrEqual(pair.height, 0.5, "\(order): the two lines' platforms at one height")
            XCTAssertGreaterThanOrEqual(pair.distance, 8, "\(order): an island's width between the two lines")
            XCTAssertLessThanOrEqual(pair.distance, 15, "\(order): within the 3D map's island pairing")
        }
    }

    // MARK: - Hong Kong

    /// Every line on sale bought, one after another, on Hong Kong's map: no
    /// platform track of a station over another of it, the interchanges
    /// included.
    func testHongKongsInterchangesStackNoPlatforms() throws {
        let session = try HongKongMapTests.hongKong()
        let laidBy = try Self.buy(session.buyableRealLines.map(\.id).sorted(), on: session)
        let world = session.world
        let laid = Self.platforms(of: world, laidBy: laidBy)
        XCTAssertEqual(Self.stacked(laid, in: world), [])
        // Decision 863: at the stations the line bought second shares, at
        // one height (Kowloon was 4.9 m apart, Sunny Bay 5.8 m). Decision
        // 875: Tsing Yi's too, both lines' on the real viaduct (the
        // Airport Express's stood 11.6 m under the Tung Chung Line's).
        XCTAssertEqual(Self.uneven(laid, in: world), [])
        for (name, ids) in [
            ("香港", ["hkmtr:AEL", "hkmtr:TCL"]), ("九龍", ["hkmtr:AEL", "hkmtr:TCL"]), ("青衣", ["hkmtr:AEL", "hkmtr:TCL"]),
            ("欣澳", ["hkmtr:DRL", "hkmtr:TCL"]),
        ] {
            let station = try XCTUnwrap(world.stations.first { $0.name == name }?.id, name)
            let pair = try XCTUnwrap(Self.between(ids[0], ids[1], at: station, in: laid), name)
            XCTAssertLessThanOrEqual(pair.height, 0.5, "\(name): the two lines' platforms at one height")
        }
    }

    // MARK: - Fukuoka

    /// Fukuoka's three subway lines (decision 854), all bought on one map,
    /// first from the Kuko Line and then from the other end: Hakata (Kuko,
    /// Nanakuma) and Nakasu-Kawabata (Kuko, Hakozaki) stay one station each,
    /// both lines stopping there, no platform of a station lies over
    /// another of it, and the two lines' platforms stand at one height
    /// (within 0.5 m), an island's width or more apart. Decision 863
    /// (SHARED-STATION-THROUGH): before, with the Kuko Line bought last its
    /// platforms at both stood 16 m up (the raise of decision 809:
    /// ``RealLineLaying/sharedEnds(of:points:through:shared:extent:)``
    /// moved only a line's ends, and the Kuko Line runs through both), and
    /// with it bought first the Hakozaki Line stood 5.9 m over it at
    /// Nakasu-Kawabata and the Nanakuma Line 3.1 m at Hakata (a platform
    /// a few metres down was not counted as one to stand level with).
    func testFukuokasInterchangesStackNoPlatforms() throws {
        let interchanges = [("博多", ["fksubway:K", "fksubway:N"]), ("中洲川端", ["fksubway:K", "fksubway:H"])]
        for order in [["fksubway:K", "fksubway:H", "fksubway:N"], ["fksubway:N", "fksubway:H", "fksubway:K"]] {
            let session = try FukuokaRailwaysTests.fukuoka()
            let laidBy = try Self.buy(order, on: session)
            let world = session.world
            let laid = Self.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(Self.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(Self.uneven(laid, in: world), [], "\(order)")
            for (name, ids) in interchanges {
                let stations = world.stations.filter { $0.name == name }
                XCTAssertEqual(stations.count, 1, "\(order): one \(name)")
                let station = try XCTUnwrap(stations.first?.id)
                for id in ids {
                    let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                    XCTAssertTrue(line.stops.contains(station), "\(order): \(id) stops at \(name)")
                }
                // Decision 1067 (HAKOZAKI-THROUGH): when Kuko is bought before
                // Hakozaki, Hakozaki joins Kuko's track at Nakasu-Kawabata and
                // lays no platforms of its own there.
                if name == "中洲川端", order.firstIndex(of: "fksubway:K")! < order.firstIndex(of: "fksubway:H")! {
                    XCTAssertEqual(world.network.platforms(of: station).count, 2, "\(order): Nakasu-Kawabata keeps Kuko's 2 tracks")
                } else {
                    let pair = try XCTUnwrap(Self.between(ids[0], ids[1], at: station, in: laid), "\(order): \(name)")
                    XCTAssertLessThanOrEqual(pair.height, 0.5, "\(order): \(name): the two lines' platforms at one height")
                    XCTAssertGreaterThanOrEqual(pair.distance, 8, "\(order): \(name): an island's width or more between the two lines")
                }
            }
        }
    }

    /// Decision 1102: the Nagasaki tram's Routes 1 and 3, bought in the
    /// order they are sold: no platform over another, every shared stop at
    /// one height, and one Nagasaki Station, where Route 3 leaves Route 1,
    /// that both stop at. Only that order: they were never sold apart, so
    /// no game holds Route 3 without Route 1; bought first, Route 3's whole
    /// track leaves Route 1 nowhere to part from it but across it on the
    /// flat (decision 1102 §2).
    func testNagasakisTramStopsStackNoPlatforms() throws {
        for order in [["nagasakitram:1", "nagasakitram:3"]] {
            let session = try FukuokaRailwaysTests.fukuoka(start: 3, balance: RelayKamomeTests.everyLine)
            let laidBy = try Self.buy(order, on: session)
            let world = session.world
            let laid = Self.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(Self.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(Self.uneven(laid, in: world), [], "\(order)")
            let stations = world.stations.filter { $0.name == "長崎站前" }
            XCTAssertEqual(stations.count, 1, "\(order): one Nagasaki Station")
            let station = try XCTUnwrap(stations.first?.id)
            for id in order {
                let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                XCTAssertTrue(line.stops.contains(station), "\(order): \(id) stops at Nagasaki Station")
            }
        }
    }

    /// Decision 1119: the Kagoshima tram's Routes 1 and 2, bought in the
    /// order they are sold: no platform over another, every shared stop at
    /// one height, and one Takamibaba, where Route 2 leaves Route 1, and
    /// one Kōrimoto, where it meets it again, that both stop at. Only that
    /// order: they were never sold apart, so no game holds Route 2
    /// without Route 1.
    func testKagoshimasTramStopsStackNoPlatforms() throws {
        for order in [["kagoshimatram:1", "kagoshimatram:2"]] {
            let session = try FukuokaRailwaysTests.fukuoka(start: KagoshimaTramTests.kagoshima, balance: RelayKamomeTests.everyLine)
            let laidBy = try Self.buy(order, on: session)
            let world = session.world
            let laid = Self.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(Self.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(Self.uneven(laid, in: world), [], "\(order)")
            for name in ["高見馬場", "郡元"] {
                let stations = world.stations.filter { $0.name == name }
                XCTAssertEqual(stations.count, 1, "\(order): one \(name)")
                let station = try XCTUnwrap(stations.first?.id)
                for id in order {
                    let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                    XCTAssertTrue(line.stops.contains(station), "\(order): \(id) stops at \(name)")
                }
            }
        }
    }

    // MARK: - Kansai

    /// Decision 1262: Kansai's lines on sale, each another system's, all
    /// bought on one map, in the order they are listed and the other way
    /// round: no platform of a station lies over another of it, and a
    /// station two purchases laid platforms at has them at one height,
    /// but Shin-Osaka, whose lines cross and stand on the real station's
    /// levels (decision 1273, `KansaiShinOsakaTests`: JR on the ground,
    /// the Midosuji Line's viaduct a block west of it 10 m up).
    /// Shin-Osaka (the Midosuji Line, the two Shinkansen and the JR Kyoto
    /// Line) and Kyoto (the Tokaido Shinkansen and the JR Kyoto Line) stay
    /// one station each, every line of theirs on sale stopping there.
    func testKansaisInterchangesStackNoPlatforms() throws {
        let interchanges = [
            ("新大阪", ["osakametro:M", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:A", "jrwest:HRK"]),
            ("京都", ["tokaidoshinkansen:TK", "jrwest:A", "jrwest:HRK"]),
            // Decision 1300: JR Osaka Loop Line meets JR Kyoto/Kobe at Osaka
            // (both elevated on viaduct, one height) and Osaka Metro Midosuji
            // at Tennoji (Midosuji underground, Loop Line on the ground, 113 m
            // apart, never stacked).
            ("大阪", ["jrwest:A", "jrwest:O", "jrwest:HRK"]),
            ("天王寺", ["osakametro:M", "jrwest:O", "jrwest:R", "jrwest:HRK"]),
            ("日根野", ["jrwest:R", "jrwest:S", "jrwest:HRK"]),
            ("關西機場", ["jrwest:S", "jrwest:HRK", "nankai:NKA"]),
            ("元町", ["jrwest:A", "hanshin:HS"]),
            ("福島", ["jrwest:O", "hanshin:HS"]),
            ("西九條", ["jrwest:O", "hanshin:HSN"]),
            ("鶴橋", ["jrwest:O", "kintetsu:A"]),
            ("大物", ["hanshin:HS", "hanshin:HSN"]),
            ("大阪難波", ["hanshin:HSN", "kintetsu:A"]),
            // Decision 1349: Keihan over the Loop Line at Kyobashi and
            // Nankai over it at Shin-Imamiya, each one station on two
            // levels; Keihan's Yodoyabashi and Nankai's Namba one station
            // with the Midosuji Line's; each company's two lines at the
            // station they share, and Nankai's Airport Line beside JR's
            // at Rinku Town and Kansai Airport.
            ("京橋", ["jrwest:O", "keihan:KH"]),
            ("新今宮", ["jrwest:O", "nankai:NK"]),
            ("淀屋橋", ["osakametro:M", "keihan:KH"]),
            ("難波", ["osakametro:M", "nankai:NK"]),
            ("天滿橋", ["keihan:KH", "keihan:KHN"]),
            ("泉佐野", ["nankai:NK", "nankai:NKA"]),
            ("臨空城", ["jrwest:S", "nankai:NKA"]),
        ]
        // Decision 1301 / 1303: the Sanyo + Tokaido Shinkansen bundle and
        // Hanwa + Kansai Airport + Haruka bundle are sold in bundle order,
        // so both forward and reverse orders keep each bundle in sale order.
        // Decision 1349: Keihan's and Nankai's lines last in the one
        // order and first in the other, each company's two as sold.
        let privateLines = ["hanshin:HS", "hanshin:HSN", "kintetsu:A"]
        let wave2B = ["keihan:KH", "keihan:KHN", "nankai:NK", "nankai:NKA"]
        let forward = ["hankyu:HK", "jrwest:A", "jrwest:O", "jrwest:R", "jrwest:S", "jrwest:HRK", "osakametro:M", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK"] + privateLines + wave2B
        let reverse = wave2B + privateLines + ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:R", "jrwest:S", "jrwest:HRK", "osakametro:M", "jrwest:O", "jrwest:A", "hankyu:HK"]
        XCTAssertEqual(Set(forward), Set(KansaiRailwaysTests.onSale))
        XCTAssertEqual(Set(reverse), Set(KansaiRailwaysTests.onSale))
        let shinOsakaStorey = ["jrwest:A": 0, "jrwest:HRK": 0, "osakametro:M": 1, "sanyoshinkansen:SYK": 2, "tokaidoshinkansen:TK": 2]
        let kyotoStorey = ["jrwest:A": 0, "jrwest:HRK": 0, "tokaidoshinkansen:TK": 1]
        let tennojiStorey = ["osakametro:M": -1, "jrwest:O": 0, "jrwest:HRK": 0, "jrwest:R": 1]
        for order in [forward, reverse] {
            let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine)
            let laidBy = try Self.buy(order, on: session)
            let world = session.world
            let laid = Self.platforms(of: world, laidBy: laidBy)
            for found in Set(Self.stacked(laid, in: world)) {
                let pair = order.filter { found.contains($0) }
                let allowedShinOsaka = found.hasPrefix("新大阪: ") && pair.count == 2 && shinOsakaStorey[pair[0]] != shinOsakaStorey[pair[1]]
                let allowedKyoto = found.hasPrefix("京都: ") && pair.count == 2 && kyotoStorey[pair[0]] != kyotoStorey[pair[1]]
                let allowedTennoji = found.hasPrefix("天王寺: ") && pair.count == 2 && tennojiStorey[pair[0]] != tennojiStorey[pair[1]]
                XCTAssertTrue(
                    allowedShinOsaka || allowedKyoto || allowedTennoji
                        || (found.hasPrefix("西九條: ") && Set(pair) == ["jrwest:O", "hanshin:HSN"])
                        || (found.hasPrefix("鶴橋: ") && Set(pair) == ["jrwest:O", "kintetsu:A"])
                        || (found.hasPrefix("京橋: ") && Set(pair) == ["jrwest:O", "keihan:KH"])
                        || (found.hasPrefix("新今宮: ") && Set(pair) == ["jrwest:O", "nankai:NK"]),
                    "\(order): unexpected stacked platforms \(found)"
                )
            }
            let storeys = Set(order.compactMap { RealTrackLevel.declared(line: $0, station: "新大阪").map { "\($0.level) \($0.tier)" } })
            let hasTennojiMultiLevel =
                (order.contains("jrwest:R") && ["osakametro:M", "jrwest:O", "jrwest:HRK"].contains(where: order.contains))
                || (order.firstIndex(of: "osakametro:M").flatMap { m in order.firstIndex(of: "jrwest:O").map { m < $0 } } == true)
            // Decision 1349: Kyobashi and Shin-Imamiya on two levels, and
            // Nankai's Namba on its viaduct with the Midosuji Line's under
            // the street.
            var multiLevel = ["元町", "福島", "西九條", "鶴橋", "京橋", "新今宮", "難波"]
            if storeys.count > 1 { multiLevel.append("新大阪") }
            if order.contains("jrwest:A") && order.contains("tokaidoshinkansen:TK") { multiLevel.append("京都") }
            if order.contains("jrwest:HRK") && (order.contains("jrwest:A") || order.contains("jrwest:O")) { multiLevel.append("大阪") }
            if hasTennojiMultiLevel { multiLevel.append("天王寺") }
            if order.contains("jrwest:R") && order.contains("jrwest:HRK") { multiLevel.append("日根野") }
            if order.contains("osakametro:M") && order.contains("jrwest:R") { multiLevel.append("長居") }
            XCTAssertEqual(Self.uneven(laid, in: world), multiLevel.sorted(), "\(order)")
            for (name, ids) in interchanges where ids.contains(where: order.contains) {
                let stations = world.stations.filter { $0.name == name }
                XCTAssertEqual(stations.count, 1, "\(order): one \(name)")
                let station = try XCTUnwrap(stations.first?.id)
                if name == "元町" {
                    // The pack places JR Kobe on a viaduct and the Hanshin terminus in a tunnel.
                    let jr = laid.filter { $0.station == station && $0.line == "jrwest:A" }
                    let hanshin = laid.filter { $0.station == station && $0.line == "hanshin:HS" }
                    let upper = try XCTUnwrap(jr.flatMap(\.points).map(\.z).min())
                    let lower = try XCTUnwrap(hanshin.flatMap(\.points).map(\.z).max())
                    XCTAssertGreaterThanOrEqual(upper - lower, TrackStructure.clearance, "\(order): Motomachi")
                }
                for id in ids where order.contains(id) {
                    let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                    XCTAssertTrue(line.stops.contains(station), "\(order): \(id) stops at \(name)")
                }
            }
        }
    }

    // MARK: - Every map

    /// The maps this file buys every shared station of. A new
    /// ``OverseasMap`` needs its own test above before it is added here
    /// (real-line-laying §2): decision 854 left Fukuoka's out at first.
    static let mapsChecked: Set<OverseasMap> = [.hongKong, .rovaniemi, .fukuoka, .kansai]

    func testEveryOverseasMapHasItsSharedStationsChecked() {
        XCTAssertEqual(Set(OverseasMap.allCases), Self.mapsChecked,
                       "A new map's lines are bought together here, both orders where two share a station (real-line-laying §2)")
    }

    // MARK: - The report

    /// Every station two purchases laid platforms at, each line's
    /// platforms there: how far over the ground (metres, lowest to
    /// highest), their height, and from the first line's the least plan
    /// distance and the greatest difference in height.
    static func report(_ title: String, of world: GameWorld, laidBy: [TrackPlatform: String]) -> [String] {
        var lines = ["SHARED \(title)"]
        let byStation = Dictionary(grouping: world.network.platforms.filter { laidBy[$0] != nil }, by: \.station)
        let laid = platforms(of: world, laidBy: laidBy)
        for (station, platforms) in byStation.sorted(by: { $0.key < $1.key }) {
            let ids = Set(platforms.compactMap { laidBy[$0] }).sorted()
            guard ids.count > 1, let name = world.station(id: station)?.name else { continue }
            var row = "SHARED   \(name):"
            for id in ids {
                let overs = platforms.filter { laidBy[$0] == id }.compactMap { platform -> (over: Double, z: Double)? in
                    guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
                    let middle = geometry.location(at: (platform.start + platform.end) / 2).position
                    return ((Double(middle.z) - Double(world.groundHeight(at: middle.plan) ?? 0)) / metre, Double(middle.z) / metre)
                }
                let over = overs.map(\.over), z = overs.map(\.z)
                row += String(format: " %@ ×%d over %.1f…%.1f z %.1f…%.1f;", id, overs.count, over.min() ?? 0, over.max() ?? 0, z.min() ?? 0, z.max() ?? 0)
            }
            for id in ids.dropFirst() {
                if let pair = between(ids[0], id, at: station, in: laid) {
                    row += String(format: " %@/%@ %.1f m apart, %.1f m in height;", ids[0], id, pair.distance, pair.height)
                }
            }
            lines.append(row)
        }
        return lines
    }

    /// TSING-YI-LEVEL: the shared stations of every map, in the order the
    /// lines are sold together and the other way, written to the file
    /// `SHARED_STATION_REPORT` names; skipped without it.
    /// `SHARED_STATION_ONLY=zhuzhong` (or `hongkong`, `danhai`,
    /// `rovaniemi`, `fukuoka`, `kamome`, `sanyo`) for one map's.
    func testReport() throws {
        guard let path = ProcessInfo.processInfo.environment["SHARED_STATION_REPORT"] else {
            throw XCTSkip("SHARED_STATION_REPORT=<file to write> prints every shared station's platforms")
        }
        var lines: [String] = []
        let only = ProcessInfo.processInfo.environment["SHARED_STATION_ONLY"]
        func buy(_ title: String, _ ids: [String], _ open: () throws -> GameSession) throws {
            guard only.map({ $0 == title }) ?? true else { return }
            let session = try open()
            var laidBy: [TrackPlatform: String] = [:]
            for id in ids {
                guard let real = session.buyableRealLines.first(where: { $0.id == id }) else {
                    lines.append("SHARED \(title): \(id) not on sale")
                    continue
                }
                let offer = session.realLineOffer(for: real)
                guard session.acquireRealLine(offer) else {
                    lines.append("SHARED \(title): \(id) refused: \(offer.problem ?? session.message?.text ?? "")")
                    continue
                }
                lines.append("SHARED_PRICE \(title) \(id) total=\(offer.price?.total.amount ?? 0) building=\(offer.price?.building.amount ?? 0)")
                for platform in session.world.network.platforms where laidBy[platform] == nil { laidBy[platform] = id }
                // `SHARED_STATION_PROFILE=<ids>`: the line's first track
                // too, node by node: how far along, its height and how
                // far over the ground (metres).
                if ProcessInfo.processInfo.environment["SHARED_STATION_PROFILE"]?.split(separator: ",").contains(Substring(id)) == true,
                   let nodes = offer.acquisition?.pieces.first?.nodes {
                    var along = 0.0
                    var row = "SHARED_PROFILE \(title) \(id):"
                    for (index, node) in nodes.enumerated() {
                        if index > 0 {
                            let dx = Double(node.x - nodes[index - 1].x), dy = Double(node.y - nodes[index - 1].y)
                            along += (dx * dx + dy * dy).squareRoot() / Self.metre
                        }
                        let over = (Double(node.z) - Double(session.world.groundHeight(at: node.plan) ?? 0)) / Self.metre
                        row += String(format: " %.0f:%.1f/%+.1f", along, Double(node.z) / Self.metre, over)
                    }
                    lines.append(row)
                }
            }
            lines += Self.report("\(title) \(ids)", of: session.world, laidBy: laidBy)
        }
        let hongKong = try HongKongMapTests.hongKong().buyableRealLines.map(\.id)
        let airport = ["hkmtr:TCL", "hkmtr:AEL", "hkmtr:DRL"]
        try buy("hongkong", hongKong) { try HongKongMapTests.hongKong() }
        try buy("hongkong", ["hkmtr:AEL", "hkmtr:TCL", "hkmtr:DRL"]) { try HongKongMapTests.hongKong() }
        try buy("hongkong", Array(airport.reversed())) { try HongKongMapTests.hongKong() }
        for order in [["tra:LIUJIA", "tra:NEIWAN"], ["tra:NEIWAN", "tra:LIUJIA"]] {
            try buy("zhuzhong", order) { try RealLineAcquisitionTests.game(round: "NEIWAN", side: 1 << 21, heights: true, rules: .simple) }
        }
        for order in [["ntdlrt:V", "ntdlrt:VB"], ["ntdlrt:VB", "ntdlrt:V"]] {
            try buy("danhai", order) { try RealLineAcquisitionTests.game(round: "ntdlrt:V", side: 1 << 21, heights: true, rules: .simple) }
        }
        for order in [["vr:KJA", "vr:MUL"], ["vr:MUL", "vr:KJA"]] {
            try buy("rovaniemi", order) { try RovaniemiRailwaysTests.rovaniemi() }
        }
        for order in [["fksubway:K", "fksubway:H", "fksubway:N"], ["fksubway:N", "fksubway:H", "fksubway:K"]] {
            try buy("fukuoka", order) { try FukuokaRailwaysTests.fukuoka() }
        }
        // SHINKANSEN-SALE (decision 975): the Kyushu Shinkansen after the
        // subway's lines and before them. Written after every earlier
        // row, which stay where they were when two reports are compared.
        let shinkansen = KyushuShinkansenTests.id
        for order in [["fksubway:K", "fksubway:H", "fksubway:N", shinkansen], [shinkansen, "fksubway:N", "fksubway:H", "fksubway:K"]] {
            try buy("fukuoka", order) { try FukuokaRailwaysTests.fukuoka() }
        }
        // Decision 1028: the Relay Kamome after the subway's lines and the
        // Kyushu Shinkansen, and before them
        // (the Nishi-Kyushu Shinkansen after it, whose land it reaches).
        let kamome = RelayKamomeTests.id, nishi = NishiKyushuShinkansenTests.id
        for order in [["fksubway:K", "fksubway:H", "fksubway:N", shinkansen, kamome, nishi], [kamome, nishi, shinkansen, "fksubway:N", "fksubway:H", "fksubway:K"]] {
            try buy("kamome", order) { try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine) }
        }
        // Decision 1029: the Sanyo Shinkansen after every other line of the
        // map's; decision 1032, right after the Kyushu Shinkansen, whose
        // track it runs onto.
        let sanyo = SanyoShinkansenTests.id
        for order in [["fksubway:K", "fksubway:H", "fksubway:N", shinkansen, kamome, nishi, sanyo], [shinkansen, sanyo, kamome, nishi, "fksubway:N", "fksubway:H", "fksubway:K"]] {
            try buy("sanyo", order) { try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine) }
        }
        try lines.joined(separator: "\n").appending("\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    // MARK: - Taiwan

    /// The Liujia and Neiwan Lines through Zhuzhong, in either order: the
    /// Liujia Line's platforms up on its real viaduct (decision 462), but
    /// beside the Neiwan Line's, not over them.
    /// ZHUZHONG-LEVEL (the owner on 140: 「竹中一個高架一個地面」): bought
    /// together, in the order they are sold (decision 862), the two lines
    /// stand on one viaduct at Zhuzhong, as the real station's three tracks
    /// on its second floor do: one level (within 0.5 m), well over the
    /// ground, and an island between them (their nearest tracks within the
    /// 15 m the 3D map draws one island across). Before, the Liujia Line's
    /// way doubled back at Zhuzhong, its platforms stood square to the
    /// Neiwan Line's across them, and the Neiwan Line's stayed on the
    /// ground 13.6 m under, 32 m off.
    func testZhuzhongsTwoLinesStandOnOneViaduct() throws {
        let session = try RealLineAcquisitionTests.game(round: "NEIWAN", side: 1 << 21, heights: true, rules: .simple)
        let laidBy = try Self.buy(["tra:LIUJIA", "tra:NEIWAN"], on: session)
        let world = session.world
        let laid = Self.platforms(of: world, laidBy: laidBy)
        XCTAssertEqual(Self.stacked(laid, in: world), [])
        XCTAssertEqual(Self.uneven(laid, in: world), [])
        let zhuzhong = try XCTUnwrap(world.stations.first { $0.name == "竹中" }?.id)
        let pair = try XCTUnwrap(Self.between("tra:LIUJIA", "tra:NEIWAN", at: zhuzhong, in: laid))
        XCTAssertLessThan(pair.distance, 15, "an island between the two lines")
        XCTAssertGreaterThan(pair.distance, 9, "beside each other, not over")
        XCTAssertTrue(Self.overGround(zhuzhong, in: world).allSatisfy { $0 > 8 }, "both up on the viaduct")
        // As the 3D map draws it: a side platform, an island between the
        // two lines, a side platform (the real one: a side platform and an
        // island). Before, a 3 m island inside each line and nothing
        // between them.
        let station = try XCTUnwrap(world.station(id: zhuzhong))
        let scene = Map3DScene.frame(world: world, focus: (x: Double(station.location.x), y: Double(station.location.y)))
        var builder = Map3DScene.Builder(originX: scene.originX, originY: scene.originY, region: scene.region, world: world, heights: session.heights)
        let snapshot = world.railwaySnapshot()
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let drawn = builder.state.platforms.laidPlatforms.filter { $0.station == zhuzhong }
        let lineOf = Dictionary(laidBy.map { ($0.key.edge, $0.value) }, uniquingKeysWith: { a, _ in a })
        let islands = drawn.filter(\.island)
        XCTAssertEqual(drawn.count, 4)
        XCTAssertEqual(islands.count, 2, "one island, its two halves")
        XCTAssertEqual(Set(islands.compactMap { $0.edge.flatMap { lineOf[$0] } }), ["tra:LIUJIA", "tra:NEIWAN"], "the island between the two lines")
        XCTAssertTrue(islands.allSatisfy { 2 * $0.width >= 6 }, "an island wide enough to change on")
    }

    func testZhuzhongStacksNoPlatforms() throws {
        for order in [["tra:LIUJIA", "tra:NEIWAN"], ["tra:NEIWAN", "tra:LIUJIA"]] {
            let session = try RealLineAcquisitionTests.game(round: "NEIWAN", side: 1 << 21, heights: true, rules: .simple)
            let laidBy = try Self.buy(order, on: session)
            let world = session.world
            XCTAssertEqual(Self.stacked(Self.platforms(of: world, laidBy: laidBy), in: world), [], "\(order)")
        }
    }

    /// Decision 875: the Danhai light rail's two lines in the order they
    /// are sold together (decision 862): at Binhai Shalun the Blue Coast
    /// Line's platforms stood at the Green Mountain Line's height, 10 m
    /// beside them. SHALUN-ONE-ISLAND (decision 885, the owner on 140:
    /// 「濱海沙崙實際好像只有一島」): bought together, the Blue Coast Line
    /// runs from Hongshulin on the Green Mountain Line's track and leaves
    /// it west of Binhai Shalun, whose one island is the Green Mountain
    /// Line's two platforms; the Blue Coast Line lays none there, calls
    /// at the Green Mountain Line's stations, and its trains stop both
    /// ways on the island's track it leaves from.
    func testBinhaiShalunsTwoLinesShareOneIsland() throws {
        let session = try RealLineAcquisitionTests.game(round: "ntdlrt:V", side: 1 << 21, heights: true, rules: .simple)
        let group = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == ["ntdlrt:V", "ntdlrt:VB"] })
        let offer = session.realLineBundleOffer(for: group)
        XCTAssertNotNil(offer.acquisitions?.last?.joins, "the Blue Coast Line joins the Green Mountain Line's track")
        XCTAssertTrue(session.acquireRealLines(offer), offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")
        let world = session.world
        let shalun = try XCTUnwrap(world.stations.first { $0.name == "濱海沙崙" }?.id)
        let platforms = world.network.platforms(of: shalun)
        XCTAssertEqual(platforms.count, 2, "one island, two tracks")
        let greenTrack = Set(try XCTUnwrap(world.acquisition(of: "ntdlrt:V")?.track))
        XCTAssertTrue(platforms.allSatisfy { greenTrack.contains($0.edge) }, "both the Green Mountain Line's")
        let blue = try XCTUnwrap(world.acquisition(of: "ntdlrt:VB")?.line.flatMap { world.line(id: $0) })
        let names = blue.stops.compactMap { world.station(id: $0)?.name }
        XCTAssertEqual(names.first, "淡水漁人碼頭")
        XCTAssertEqual(names.last, "紅樹林", "it runs on to Hongshulin")
        XCTAssertEqual(Set(names).count, 12)
        let at = try XCTUnwrap(blue.stops.firstIndex(of: shalun))
        // GRADE-CROSSING-SHALUN: toward the wharf (from Hongshulin's side,
        // `at + 1`) on one face, back on the other, as the real ones; its
        // first track crosses the Green Mountain Line's on the flat, a
        // diamond, and the crossover east of the station is gone.
        let outbound = try XCTUnwrap(blue.routePreferences.first { $0.from == at + 1 && $0.to == at }?.platform)
        let inbound = try XCTUnwrap(blue.routePreferences.first { $0.from == at - 1 && $0.to == at }?.platform)
        XCTAssertNotEqual(outbound.edge, inbound.edge, "one face each way")
        let diamonds = world.network.nodes.filter { NetworkDiamond.isDiamond($0.id, in: world) }
        XCTAssertEqual(diamonds.count, 1, "one diamond, west of Binhai Shalun")
        if let diamond = diamonds.first {
            XCTAssertLessThan((WorldVector(diamond.position.plan) - WorldVector(world.station(id: shalun)!.location)).length, 120 * RealLineAcquisition.metre)
        }
        let switches = world.network.nodes.filter { $0.ends.count == 3 && (WorldVector($0.position.plan) - WorldVector(world.station(id: shalun)!.location)).length < 300 * RealLineAcquisition.metre }
        XCTAssertEqual(switches.count, 2, "the two lines part at each platform track's west end, and nowhere else near")
        // Its trains stand overnight three at Hongshulin, as the real
        // ones do, at the Green Mountain Line's platforms there no train
        // of it stands at (HONGSHULIN-TURN: the Green Mountain Line's end
        // there laid with 7 tracks, not 6, so the third does not stand
        // at the wharf and leave Hongshulin a train short all day), and
        // the rest on its own track.
        let own = Set(world.network.edges.map(\.id)).subtracting(greenTrack)
        let hongshulin = try XCTUnwrap(world.stations.first { $0.name == "紅樹林" && !$0.isDepot })
        var atHongshulin: [TrackEdgeID] = []
        for train in blue.assignedTrains {
            guard case .onEdge(let traversal, _)? = world.train(id: train)?.position else { return XCTFail("\(train) placed") }
            if own.contains(traversal.edge) { continue }
            XCTAssertTrue(world.network.platforms(of: hongshulin.id).contains { $0.edge == traversal.edge }, "\(train) at Hongshulin")
            atHongshulin.append(traversal.edge)
        }
        XCTAssertEqual(Set(atHongshulin).count, 3, "three of its trains at Hongshulin, on three platform tracks")
        XCTAssertEqual(world.network.platforms(of: hongshulin.id).count, 7, "Hongshulin's 7 tracks: 4 Green Mountain Line trains and 3 Blue Coast Line trains at night")
        XCTAssertEqual(blue.assignedTrains.count, 5)
    }

    /// DANHAI-OLD-SAVE: a game saved before the two were sold together
    /// (decision 862) may hold the Blue Coast Line alone, bought whole
    /// from Hongshulin. The Green Mountain Line bought after it lies 30 m
    /// beside it to Binhai Shalun (decision 493), off the real viaduct
    /// the two share: its platforms stood on the ground, 10 to 17 m under
    /// the Blue Coast Line's at seven stations. They stand at one level,
    /// but at Hongshulin: its end there is longer than the Blue Coast
    /// Line's, and no grade reaches both that line's platforms there and
    /// the next station's (2.6 m apart, DANHAI-HONGSHULIN-LEVEL).
    func testTheGreenMountainLineAfterTheBlueCoastLineStandsAtItsLevel() throws {
        let session = try RealLineAcquisitionTests.game(round: "ntdlrt:V", side: 1 << 21, heights: true, rules: .simple)
        let laidBy = try Self.buy(["ntdlrt:VB", "ntdlrt:V"], on: session)
        let world = session.world
        let laid = Self.platforms(of: world, laidBy: laidBy)
        XCTAssertEqual(Self.stacked(laid, in: world), [])
        XCTAssertEqual(Self.uneven(laid, in: world).filter { $0 != "紅樹林" }, [])
        let hongshulin = try XCTUnwrap(world.stations.first { $0.name == "紅樹林" }?.id)
        let pair = try XCTUnwrap(Self.between("ntdlrt:V", "ntdlrt:VB", at: hongshulin, in: laid))
        XCTAssertLessThanOrEqual(pair.height, 3, "both on the viaduct there")
    }
}
