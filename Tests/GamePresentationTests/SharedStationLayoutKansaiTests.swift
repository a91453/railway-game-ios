import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Kansai's shared stations (decision 1262), with the helpers of
/// ``SharedStationLayoutTests``. Decision 1452 (CIOPT-35): a class of its
/// own, so that its one long test (every Kansai line bought in both
/// orders) is dealt to a CI shard apart from that file's other maps.
@MainActor
final class SharedStationLayoutKansaiTests: XCTestCase {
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
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let world = session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            for found in Set(SharedStationLayoutTests.stacked(laid, in: world)) {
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
            // Decision 2386: Hineno is on one, the Kansai Airport Line on the
            // Hanwa Line's platforms and no longer on its own 12 m over them.
            if order.contains("osakametro:M") && order.contains("jrwest:R") { multiLevel.append("長居") }
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: world), multiLevel.sorted(), "\(order)")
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
}
