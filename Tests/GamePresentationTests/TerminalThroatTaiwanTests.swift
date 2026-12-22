import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1845 (TAIWAN-TERMINAL-THROATS): the ends of Taiwan's lines whose
/// throat is laid as it really is, both main tracks into the platforms and
/// one scissors outside them (``RealLineTerminalThroatsTaiwan``). Each entry
/// is checked on its own line, bought on its real ground with its real
/// depots, as a player buys it.
@MainActor
final class TerminalThroatTaiwanTests: XCTestCase {
    typealias Throat = RealLineTerminalThroat

    private static let metre = RealLineAcquisition.metre

    /// A throat laid: the end it is at, its second main track's piece (the
    /// first is piece 0) and the scissors, the diagonal the other crosses.
    private struct Laid {
        let throat: Throat
        let acquisition: RealLineAcquisition
        let stop: Int
        let second: Int
        let diagonals: [RealLineAcquisition.Piece]

        var name: String { "\(throat.line) \(throat.stop)" }
        var platforms: [RealLineAcquisition.Platform] { acquisition.platforms.filter { $0.stop == stop } }
    }

    private static func game(_ id: String) throws -> GameSession {
        let side: Int64 = id == ThsrSaleTests.id ? 1 << 25 : id.hasPrefix("tra:") ? 1 << 23 : id == "tymc:A" ? 1 << 22 : 1 << 21
        let round = id.hasPrefix("tra:") ? String(id.dropFirst(4)) : id
        return try RealLineAcquisitionTests.game(round: round, balance: Money(1_000_000_000_000), side: side, heights: true, rules: .realistic)
    }

    /// Each line with an entry laid once, and `check` for each of its ends.
    private func everyThroat(_ check: (GameSession, RealLineOffer, [Laid]) throws -> Void) throws {
        let byLine = Dictionary(grouping: RealLineTerminalThroatsTaiwan.throats, by: \.line)
        for (id, throats) in byLine.sorted(by: { $0.key < $1.key }) {
            let session = try Self.game(id)
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(id) on sale")
            let offer = session.realLineOffer(for: line)
            let acquisition = try XCTUnwrap(offer.acquisition, "\(id): \(offer.problem ?? "")")
            let length = acquisition.pieces[0].distances.last ?? 0
            let laid = try throats.map { throat -> Laid in
                let stop = try XCTUnwrap(
                    [0, acquisition.stops.count - 1].first { acquisition.stops[$0].name == throat.stop }, "\(id) ends at \(throat.stop)"
                )
                let diagonals = acquisition.pieces.filter {
                    $0.crossings == [1] && ($0.distances[1] < length / 2) == (stop == 0)
                }
                let mains = Set(diagonals.flatMap { [$0.start?.piece, $0.end?.piece].compactMap(\.self) })
                let second = try XCTUnwrap(mains.subtracting([0]).first, "\(id) \(throat.stop): a scissors between two main tracks")
                XCTAssertEqual(mains.count, 2, "\(id) \(throat.stop)")
                return Laid(throat: throat, acquisition: acquisition, stop: stop, second: second, diagonals: diagonals)
            }
            try check(session, offer, laid)
        }
    }

    /// Piece `index`'s way, as GameCore lays its edges.
    private func way(_ index: Int, of acquisition: RealLineAcquisition) throws -> WorldPath {
        let piece = acquisition.pieces[index]
        var points: [WorldVector] = []
        for edge in piece.curves.indices {
            let geometry = try XCTUnwrap(TrackGeometry(from: piece.nodes[edge], to: piece.nodes[edge + 1], curve: piece.curves[edge]))
            points += geometry.points.map { WorldVector($0.plan) }.dropFirst(points.isEmpty ? 0 : 1)
        }
        return WorldPath(points)
    }

    /// Each entry is the end of a line on sale, can be laid, and has the
    /// two main tracks and the scissors its real throat has.
    func testEveryEntryIsAnEndOfALineOnSale() throws {
        let onSale = Set((RealBranchLine.urbanLines + RealBranchLine.overseasLines).map {
            "\(RealBranchLine.dataSystem(of: $0.system)):\($0.network)"
        })
        let throats = RealLineTerminalThroatsTaiwan.throats
        XCTAssertFalse(throats.isEmpty)
        XCTAssertEqual(Set(throats.map { "\($0.line) \($0.stop)" }).count, throats.count, "one entry an end")
        for throat in throats {
            let name = "\(throat.line) \(throat.stop)"
            XCTAssertTrue(throat.line.hasPrefix("tra:") || onSale.contains(throat.line), name)
            XCTAssertEqual(throat.issues(approach: 2), [], name)
            XCTAssertNotNil(throat.scissorsTail, "\(name): both main tracks run into it")
        }
    }

    /// Cut across every 5 m from beyond the scissors to the platforms' far
    /// end: two main tracks everywhere, at least 4 m apart, a platform on
    /// each, and as many platform tracks as the entry has. Bought, neither
    /// has a node but a turnout from the scissors to the turnout nearest the
    /// platforms: none that joins two edges only, where a train could be
    /// held across the others' ways. (Past that turnout each track is its
    /// own platform's alone; where the real way bends there, the node its
    /// plan has stays, as it did before the entry.)
    func testTwoTracksAllTheWayIn() throws {
        try everyThroat { session, offer, laid in
            for one in laid {
                let acquisition = one.acquisition, name = one.name, platforms = one.platforms
                XCTAssertEqual(platforms.count, one.throat.tracks.count, name)
                XCTAssertEqual(one.diagonals.count, 1, "\(name): one scissors")
                XCTAssertTrue(platforms.contains { $0.at.piece == one.second }, "\(name): a platform on the second main track")
                let platform = try XCTUnwrap(platforms.first { $0.at.piece == 0 }, "\(name): a platform on the first main track")
                let near = platform.at.distance, far = near + Double(platform.length)
                let on = one.diagonals.flatMap { [$0.distances[0], $0.distances[2]] }, out = 200 * Self.metre
                let range = one.stop == 0 ? near...((on.max() ?? far) + out) : ((on.min() ?? near) - out)...far
                let first = try way(0, of: acquisition), second = try way(one.second, of: acquisition)
                var sections = 0, narrowest = Double.infinity
                for at in stride(from: range.lowerBound, through: range.upperBound, by: 5 * Self.metre) {
                    let away = second.nearest(first.point(at: at)).away / Self.metre
                    XCTAssertGreaterThanOrEqual(away, 4, "\(name), \(Int(at / Self.metre)) m: the two main tracks' spacing")
                    XCTAssertLessThan(away, 6, "\(name), \(Int(at / Self.metre)) m: both main tracks are there")
                    sections += 1
                    narrowest = min(narrowest, away)
                }
                XCTAssertGreaterThan(sections, 50, name)
                FileHandle.standardError.write(Data(String(
                    format: "TAIWAN_THROAT %@: %d sections, the main tracks at least %.2f m apart\n", name, sections, narrowest
                ).utf8))
            }

            let id = laid[0].throat.line
            XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(session.message?.text ?? "")")
            let network = session.world.network
            var ends: [TrackNodeID: Int] = [:], ids: [WorldCoordinate: TrackNodeID] = [:]
            for edge in network.edges {
                ends[edge.from, default: 0] += 1
                ends[edge.to, default: 0] += 1
            }
            for node in network.nodes { ids[node.position] = node.id }
            for one in laid {
                let acquisition = one.acquisition, name = one.name, scissors = one.diagonals[0]
                let platform = try XCTUnwrap(one.platforms.first { $0.at.piece == 0 }), start = platform.at.distance
                let way = one.stop == 0 ? (start + Double(platform.length))...scissors.distances[2] : scissors.distances[0]...start
                XCTAssertEqual(try ends[XCTUnwrap(ids[scissors.nodes[1]])], 4, "\(name): the two diagonals share the diamond")
                let nodes = try [0, one.second].map { piece in
                    try zip(acquisition.pieces[piece].nodes, acquisition.pieces[piece].distances).filter { way.contains($0.1) }
                        .map { (at: $0.1, joins: try ends[XCTUnwrap(ids[$0.0])] ?? 0) }
                }
                // The throat ends at its turnout nearest the platforms.
                let turnouts = nodes.joined().filter { $0.joins > 2 }.map(\.at)
                let inner = try XCTUnwrap(one.stop == 0 ? turnouts.min() : turnouts.max(), "\(name): turnouts")
                for (main, list) in nodes.enumerated() {
                    XCTAssertGreaterThanOrEqual(list.count { $0.joins > 2 }, 2, "\(name): the scissors' two at least")
                    for node in list where node.joins <= 2 {
                        XCTAssertTrue(
                            one.stop == 0 ? node.at < inner : node.at > inner,
                            "\(name), main track \(main + 1): a node \(Int(node.at / Self.metre)) m along, among the turnouts, joins two edges only"
                        )
                    }
                }
            }
        }
    }

    /// Two whole days a minute at a time under the realistic rules, the
    /// minutes with a deadlock: `TAIWAN_THROAT_PLAY=<line>[+<line>]`, and
    /// `TAIWAN_THROAT_BEFORE=1` for the same lines laid without the
    /// entries. Not run by CI (a line takes from one minute to half an hour).
    func testTwoDaysOfDeadlocks() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let wanted = environment["TAIWAN_THROAT_PLAY"] else {
            throw XCTSkip("TAIWAN_THROAT_PLAY=<line>[+<line>] plays two days and counts the minutes with a deadlock (decision 1845).")
        }
        let ids = wanted.split(separator: "+").map(String.init), isBefore = environment["TAIWAN_THROAT_BEFORE"] != nil
        let session = try Self.game(XCTUnwrap(ids.first))
        for id in ids {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(id) on sale")
            var laying = session.realLineLaying
            if isBefore { laying.terminalThroats = [] }
            let offer = laying.offer(for: line)
            XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")")
        }
        var world = session.world
        world.setSpeed(.normal)
        XCTAssertTrue(world.isTrafficControlEnabled, "the realistic rules' block signals, where a deadlock can be")
        var spans: [ClosedRange<Int64>] = [], notSent: [Int] = []
        for day in Int64(0)..<2 {
            while world.clock.now.seconds < (day + 1) * GameTime.secondsPerDay {
                try world.advance(ticks: 1)
                guard !world.deadlockedTrains().isEmpty else { continue }
                let minute = world.clock.now.seconds / 60
                if let last = spans.last, last.upperBound == minute - 1 { spans[spans.count - 1] = last.lowerBound...minute } else { spans.append(minute...minute) }
            }
            notSent.append(world.lines.filter(\.hasRuns).reduce(0) { $0 + RunsNotSent.on(day, of: $1, at: world.clock.now).count })
        }
        let minutes = spans.reduce(0) { $0 + $1.count }, longest = spans.map(\.count).max() ?? 0
        let when = spans.map { String(format: "%02d:%02d+%d", $0.lowerBound / 60, $0.lowerBound % 60, $0.count) }
        FileHandle.standardError.write(Data(
            "TAIWAN_THROAT_PLAY \(wanted) \(isBefore ? "before" : "after"): \(minutes) minutes with a deadlock, the longest \(longest), not sent \(notSent), \(when)\n".utf8
        ))
        XCTAssertLessThan(longest, 12 * 60, "a deadlock nobody gets out of")
    }
}
