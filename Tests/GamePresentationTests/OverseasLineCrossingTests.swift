import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2459: every place on Kansai's map where one real line's track
/// passes over another's, against which of the two is on top in reality.
/// `KansaiEveryLineTests` and `KansaiEveryLineFlatTests` ask it of the
/// worlds they buy all sixteen lines in; here are the orders those do not
/// buy in, which laid one line on the wrong side of another or refused it.
@MainActor
final class OverseasLineCrossingTests: XCTestCase {
    /// A place two lines cross, the one on top first: in reality, unless
    /// ``gradeSeparatedOnlyInGame``.
    private struct Place {
        let upper: String, lower: String, latitude: Double, longitude: Double
        /// Whether the game lays them across each other there in one order
        /// bought and not in another.
        var sometimes = false
        /// A stand-in of the game's own: in reality these OpenStreetMap ways
        /// join the other line on the level and neither line is on top, but
        /// the game takes one over the other. `upper` is then only what the
        /// game lays, never a record of the real place. Empty: a real crossing.
        var gradeSeparatedOnlyInGame: [Int] = []
        /// Decision 2612: whether the place is there only with Haruka on the JR
        /// Kyoto Line's fast pair, or only with it on tracks of its own; `nil`
        /// for either.
        var onFastPair: Bool?
        /// Decision 2612: the OpenStreetMap way that in reality passes under
        /// the other line here, where the game's track goes over it instead.
        var underInReality: Int?
    }

    /// How far apart the rails are kept at a stand-in, in metres: GameCore's
    /// 8 m, and no more than the 9 m it is laid with.
    private static let standInClearance = 7.9...9.1

    /// From OpenStreetMap (the whole extract of 2026-12-30): a bridge over the
    /// ground, the ground over a tunnel, and of two bridges or two tunnels
    /// the one of the higher `layer`, given here; the tunnels under Umeda,
    /// Namba and Oebashi as decisions 1333 and 1349 have them.
    private static let places: [Place] = [
        .init(upper: "hankyu:HK", lower: "jrwest:HRK", latitude: 34.7097, longitude: 135.4940),
        .init(upper: "hankyu:HK", lower: "osakametro:M", latitude: 34.7091, longitude: 135.4962),
        .init(upper: "osakametro:M", lower: "hankyu:HK", latitude: 34.7257, longitude: 135.4986),
        .init(upper: "jrwest:A", lower: "hankyu:HK", latitude: 34.7259, longitude: 135.5030),
        .init(upper: "jrwest:HRK", lower: "hankyu:HK", latitude: 34.7258, longitude: 135.5028),
        .init(upper: "jrwest:A", lower: "hankyu:HK", latitude: 34.8944, longitude: 135.6830),
        .init(upper: "jrwest:HRK", lower: "hankyu:HK", latitude: 34.8942, longitude: 135.6829, onFastPair: false),
        // Kami-Shinjo: 2 over 1.
        .init(upper: "tokaidoshinkansen:TK", lower: "hankyu:HK", latitude: 34.7469, longitude: 135.5326),
        // Nishikujo: 2 over 1.
        .init(upper: "hanshin:HSN", lower: "jrwest:O", latitude: 34.6820, longitude: 135.4662),
        .init(upper: "hanshin:HSN", lower: "jrwest:HRK", latitude: 34.6820, longitude: 135.4662),
        .init(upper: "jrwest:O", lower: "hanshin:HS", latitude: 34.6941, longitude: 135.4815),
        .init(upper: "jrwest:HRK", lower: "hanshin:HS", latitude: 34.6941, longitude: 135.4814),
        .init(upper: "jrwest:A", lower: "jrwest:HRK", latitude: 34.6986, longitude: 135.4890),
        // Senrioka: 2 over the ground.
        .init(upper: "jrwest:HRK", lower: "jrwest:A", latitude: 34.8005, longitude: 135.5562, onFastPair: false),
        .init(upper: "jrwest:HRK", lower: "jrwest:A", latitude: 34.9682, longitude: 135.7117, onFastPair: false),
        // Decision 2612: Haruka onto the Kyoto Line's fast pair and off it. West
        // of Kyoto the track from Haruka's side passes under the other four; at
        // the end of Suita's yard the tracks for Shin-Osaka's west side part on
        // the level. The game flies over at both.
        .init(upper: "jrwest:HRK", lower: "jrwest:A", latitude: 34.9853, longitude: 135.7475, onFastPair: true, underInReality: 290_403_112),
        .init(upper: "jrwest:HRK", lower: "jrwest:A", latitude: 34.7558, longitude: 135.5153, gradeSeparatedOnlyInGame: [357_282_823, 449_230_390], onFastPair: true),
        .init(upper: "jrwest:A", lower: "osakametro:M", latitude: 34.7034, longitude: 135.4976),
        .init(upper: "jrwest:O", lower: "osakametro:M", latitude: 34.7030, longitude: 135.4977),
        .init(upper: "jrwest:O", lower: "osakametro:M", latitude: 34.6510, longitude: 135.4980),
        .init(upper: "jrwest:HRK", lower: "osakametro:M", latitude: 34.6510, longitude: 135.4980),
        .init(upper: "jrwest:HRK", lower: "osakametro:M", latitude: 34.7135, longitude: 135.4989),
        // Haruka on its own track; bought after the Hanwa Line it runs on that
        // line's (decision 2416), the next place here.
        .init(upper: "jrwest:HRK", lower: "osakametro:M", latitude: 34.6136, longitude: 135.5142, sometimes: true),
        .init(upper: "jrwest:R", lower: "osakametro:M", latitude: 34.6137, longitude: 135.5143),
        // Tennoji and Teradacho: 2 over the ground.
        .init(upper: "jrwest:R", lower: "jrwest:O", latitude: 34.6465, longitude: 135.5175),
        // South-east of Tennoji, where Haruka comes onto the Hanwa Line's
        // track: in reality both connecting tracks join it on the level, all
        // of them `layer` 2 (looked up on 2026-12-31). The game takes the
        // Hanwa Line over Haruka (decision 2416, section 11).
        .init(upper: "jrwest:R", lower: "jrwest:HRK", latitude: 34.6452, longitude: 135.5206, gradeSeparatedOnlyInGame: [358_269_364, 358_269_370]),
        .init(upper: "jrwest:HRK", lower: "jrwest:S", latitude: 34.3902, longitude: 135.3208, sometimes: true),
        .init(upper: "jrwest:O", lower: "kintetsu:A", latitude: 34.6652, longitude: 135.5301),
        // Kyobashi: 3 over 2.
        .init(upper: "keihan:KH", lower: "jrwest:O", latitude: 34.6975, longitude: 135.5336),
        .init(upper: "nankai:NK", lower: "jrwest:O", latitude: 34.6504, longitude: 135.5003),
        .init(upper: "nankai:NK", lower: "jrwest:HRK", latitude: 34.6503, longitude: 135.5003),
        .init(upper: "nankai:NK", lower: "osakametro:M", latitude: 34.6498, longitude: 135.5002),
        // Hagurazaki: 3 over 1. Rinku Town: 3 over 2. Off the bridge at the
        // airport the two companies' turnouts pass over each other.
        .init(upper: "jrwest:S", lower: "nankai:NK", latitude: 34.4053, longitude: 135.3072),
        .init(upper: "jrwest:S", lower: "nankai:NKA", latitude: 34.4075, longitude: 135.3040, sometimes: true),
        .init(upper: "nankai:NKA", lower: "jrwest:S", latitude: 34.4435, longitude: 135.2560, sometimes: true),
        .init(upper: "osakametro:M", lower: "hanshin:HS", latitude: 34.7015, longitude: 135.4975),
        .init(upper: "osakametro:M", lower: "hanshin:HSN", latitude: 34.6667, longitude: 135.5003),
        .init(upper: "osakametro:M", lower: "keihan:KHN", latitude: 34.6943, longitude: 135.5011),
        // Shin-Osaka: 4 over 1.
        .init(upper: "sanyoshinkansen:SYK", lower: "osakametro:M", latitude: 34.7332, longitude: 135.4985),
        .init(upper: "sanyoshinkansen:SYK", lower: "jrwest:A", latitude: 34.7340, longitude: 135.5020),
        .init(upper: "sanyoshinkansen:SYK", lower: "jrwest:HRK", latitude: 34.7339, longitude: 135.5016),
        .init(upper: "tokaidoshinkansen:TK", lower: "keihan:KH", latitude: 34.9854, longitude: 135.7695),
        // Sannomiya to Motomachi: 1 over -4. In reality the two stand side by
        // side here, Hanshin's tunnel some 10 m toward the sea; the game's
        // JR line, on four tracks (decision 2549), stands partly over it.
        .init(upper: "jrwest:A", lower: "hanshin:HS", latitude: 34.6905, longitude: 135.1885),
    ]

    /// Hankyu after JR's Kyoto Line on flat ground was laid over it at
    /// Oyamazaki, and after the Midosuji Line, the Shinkansen and both JR
    /// lines, as the list offers them, was refused.
    func testHankyuBoughtAsListedOnFlatGround() throws {
        try buys([["osakametro:M"], ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK"], ["jrwest:A"], ["jrwest:O"], ["hankyu:HK"]], flat: true)
    }

    /// Bought before JR's, it keeps to the ground and JR goes over it: its
    /// tunnel would take Oyamazaki, 340 m on, down with it.
    func testHankyuBoughtFirstKeepsOyamazakiOnTheGround() throws {
        let world = try buys([["hankyu:HK"], ["jrwest:A"]], flat: true)
        let oyamazaki = try XCTUnwrap(world.stations.first { $0.name == "大山崎" }).id
        let platforms = SharedStationLayoutTests.platforms(of: world, laidBy: [:]).filter { $0.station == oyamazaki }
        XCTAssertFalse(platforms.isEmpty)
        XCTAssertEqual(Set(platforms.flatMap(\.points).map(\.z)), [0])
    }

    /// Haruka was laid in a tunnel under the JR Kyoto Line at Senrioka,
    /// whichever of the two was bought first.
    func testHarukaOverTheKyotoLineAtSenrioka() throws {
        try buys([["jrwest:R", "jrwest:S", "jrwest:HRK"], ["jrwest:A"], ["hankyu:HK"]], flat: false)
    }

    /// Decision 2612: bought after the JR Kyoto Line it runs on that line's
    /// fast pair, and crosses that line only where it comes onto it and off.
    func testHarukaOnTheKyotoLinesFastPair() throws {
        let world = try buys([["jrwest:A"], ["jrwest:R", "jrwest:S", "jrwest:HRK"], ["hankyu:HK"]], flat: false)
        XCTAssertEqual(try KansaiHarukaFastPairTests.tracks(of: "jrwest:HRK", abreastOf: "千里丘", in: world), 0)
        try buys([["hankyu:HK"], ["jrwest:A"], ["jrwest:R", "jrwest:S", "jrwest:HRK"]], flat: true)
    }

    @discardableResult
    private func buys(_ bundles: [[String]], flat: Bool, file: StaticString = #filePath, line: UInt = #line) throws -> GameWorld {
        let session = try KansaiRailwaysTests.kansai(balance: Money(1_000_000_000_000), flat: flat)
        for ids in bundles { try TimetableCheckupAllBoughtTests.buyAsSold(ids, in: session, file: file, line: line) }
        try Self.checkCrossings(in: session.world, file: file, line: line)
        return session.world
    }

    /// Every crossing in `world` has the right line on top, GameCore's 8 m
    /// up, and every one of ``places`` of the lines bought is there. A
    /// stand-in is held to ``standInClearance`` along the whole of it.
    static func checkCrossings(in world: GameWorld, file: StaticString = #filePath, line: UInt = #line) throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: world), file: file, line: line), metre = Double(WorldCoordinate.unitsPerMetre)
        let known = places.map { place -> (place: Place, x: Double, y: Double) in
            let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            return (place, at.x / metre, at.y / metre)
        }
        let bought = Set(world.acquisitions.map(\.realLine))
        var seen: Set<Int> = []
        for crossing in crossings(in: world) where crossing.gap.upperBound > 1 {
            let name = "\(crossing.upper) over \(crossing.lower) by \(crossing.gap) m"
            let near = known.indices.filter { Set([known[$0].place.upper, known[$0].place.lower]) == [crossing.upper, crossing.lower] }
                .min { hypot(known[$0].x - crossing.x, known[$0].y - crossing.y) < hypot(known[$1].x - crossing.x, known[$1].y - crossing.y) }
            guard let near, hypot(known[near].x - crossing.x, known[near].y - crossing.y) < 500 else {
                XCTFail("\(name): which is on top there in reality?", file: file, line: line)
                continue
            }
            seen.insert(near)
            let place = known[near].place
            XCTAssertEqual(crossing.upper, place.upper, "\(name) at \(place.latitude), \(place.longitude)", file: file, line: line)
            if !place.gradeSeparatedOnlyInGame.isEmpty {
                let ways = place.gradeSeparatedOnlyInGame.map(String.init).joined(separator: ", ")
                // Decision 2612: past Suita the other track of the two meets
                // the line's at a node beside the crossing.
                let least = place.onFastPair == true && crossing.gap.lowerBound < 1 ? crossing.gap.upperBound : crossing.gap.lowerBound
                let kept = standInClearance.contains(least) && standInClearance.contains(crossing.gap.upperBound)
                XCTAssertTrue(kept, "\(name): the game's stand-in for a junction on the level (ways \(ways))", file: file, line: line)
                continue
            }
            // Where a line comes onto the other's track they also meet at a node.
            if crossing.gap.lowerBound > 1 { XCTAssertGreaterThan(crossing.gap.lowerBound, 7.9, name, file: file, line: line) }
        }
        let haruka = Set(world.acquisition(of: "jrwest:HRK")?.track ?? [])
        let isOnFastPair = RealLineLaying.corridorHosts(of: "jrwest:HRK", laidWith: haruka, in: world).contains(where: \.onExpressPair)
        for (index, place) in places.enumerated() where !place.sometimes && place.onFastPair ?? isOnFastPair == isOnFastPair && bought.isSuperset(of: [place.upper, place.lower]) {
            XCTAssertTrue(seen.contains(index), "\(place.upper) over \(place.lower) at \(place.latitude), \(place.longitude)", file: file, line: line)
        }
    }

    /// A place two lines' tracks cross, in metres: the one on top first, and
    /// the least and the most their rails are apart there.
    private struct Crossing {
        let upper: String, lower: String, x: Double, y: Double
        var gap: ClosedRange<Double>
    }

    /// Ten metres or less of a line's rail.
    private struct Side {
        let line: String, a: SIMD3<Double>, b: SIMD3<Double>

        /// Where it crosses `other` on the plan, and how far over it.
        func crossing(_ other: Side) -> (x: Double, y: Double, over: Double)? {
            let r = b - a, t = other.b - other.a, w = other.a - a, cross = r.x * t.y - r.y * t.x
            guard abs(cross) > 1e-6 else { return nil }
            let u = (w.x * t.y - w.y * t.x) / cross, v = (w.x * r.y - w.y * r.x) / cross
            guard (0...1).contains(u), (0...1).contains(v) else { return nil }
            let at = a + u * r
            return (at.x, at.y, at.z - other.a.z - v * t.z)
        }
    }

    private static func crossings(in world: GameWorld) -> [Crossing] {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var owner: [TrackEdgeID: String] = [:]
        for bought in world.acquisitions { for edge in bought.track ?? world.trackLeft(by: bought.realLine) { owner[edge] = bought.realLine } }
        var cells: [SIMD2<Int>: [Side]] = [:]
        var found: [Crossing] = []
        func cell(_ value: Double) -> Int { Int((value / 20).rounded(.down)) }
        for edge in world.network.edges {
            guard let line = owner[edge.id], let geometry = world.trackGeometry(of: edge.id) else { continue }
            let count = geometry.length / (10 * WorldCoordinate.unitsPerMetre) + 1
            let points = (0...count).map { step -> SIMD3<Double> in
                let at = geometry.location(at: geometry.length * step / count).position
                return SIMD3(Double(at.x), Double(at.y), Double(at.z)) / metre
            }
            for (a, b) in zip(points, points.dropFirst()) {
                let side = Side(line: line, a: a, b: b)
                for x in cell(min(a.x, b.x))...cell(max(a.x, b.x)) {
                    for y in cell(min(a.y, b.y))...cell(max(a.y, b.y)) {
                        for other in cells[SIMD2(x, y)] ?? [] where other.line != line {
                            guard let at = side.crossing(other) else { continue }
                            let (upper, lower) = at.over >= 0 ? (line, other.line) : (other.line, line), gap = abs(at.over)
                            if let same = found.firstIndex(where: { $0.upper == upper && $0.lower == lower && hypot($0.x - at.x, $0.y - at.y) < 60 }) {
                                found[same].gap = min(found[same].gap.lowerBound, gap)...max(found[same].gap.upperBound, gap)
                            } else {
                                found.append(Crossing(upper: upper, lower: lower, x: at.x, y: at.y, gap: gap...gap))
                            }
                        }
                        cells[SIMD2(x, y), default: []].append(side)
                    }
                }
            }
        }
        return found
    }
}
