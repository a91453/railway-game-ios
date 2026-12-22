import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1835 (TERMINAL-DOUBLE-THROAT): the terminals' throats as data:
/// an end with no entry is laid as it always was, Hakata and Shin-Osaka as
/// decisions 1279 and 1301 laid them, and an end both main tracks run into
/// has two tracks all the way in.
@MainActor
final class RealLineTerminalThroatTests: XCTestCase {
    typealias Fixture = RealLineTerminalThroatFixture
    typealias Throat = RealLineTerminalThroat
    typealias Track = RealLineTerminalThroat.PlatformTrack

    private static let metre = RealLineAcquisition.metre

    // MARK: - Ends not listed

    /// The purchases of the made-up line with no entry, as the build
    /// before decision 1835 laid them, to the unit: measured there, and no
    /// map's data in them. Not to be measured again to make this pass: a
    /// digest that moved is every line in the game laid otherwise.
    func testAnEndNotListedIsLaidAsItWas() throws {
        let before: [String: String] = [
            "left 2 false": "509589998be51e9a", "left 2 true": "6f9b375224e0cd1a",
            "left 5 false": "285bcd295ae68a71", "left 5 true": "eeb78fd0ac1baba9",
            "right 2 false": "8cf30f2c153833df", "right 2 true": "c976a7e5bf9f2c54",
            "right 5 false": "6d7e96cf12213190", "right 5 true": "e18b6764b982d04d",
        ]
        for side in Fixture.Side.allCases {
            for tracks in [2, 5] {
                for bend in [false, true] {
                    let offer = try Fixture.session(side, tracks: tracks, bend: bend).realLineOffer(for: Fixture.line(side))
                    let acquisition = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
                    XCTAssertEqual(try Fixture.digest(acquisition), before["\(side) \(tracks) \(bend)"], "\(side) \(tracks) \(bend)")
                }
            }
        }
    }

    /// What every line on sale is laid as, bought one after another in
    /// one world of each map: `TERMINAL_THROAT_SWEEP=<map>` (or `<map>,flat`)
    /// prints each purchase's digest, for comparing two builds line by
    /// line. Not run by CI.
    func testSweep() throws {
        guard let wanted = ProcessInfo.processInfo.environment["TERMINAL_THROAT_SWEEP"] else {
            throw XCTSkip("TERMINAL_THROAT_SWEEP=<map>[,flat] prints every purchase's digest (decision 1835).")
        }
        let parts = wanted.split(separator: ",").map(String.init)
        let map = try XCTUnwrap(parts.first.flatMap(RealLineDualGroundTests.Map.init(rawValue:)), wanted)
        let session = try RealLineDualGroundTests.game(map, flat: parts.contains("flat"), everything: true)
        func say(_ text: String) { FileHandle.standardError.write(Data("THROAT_SWEEP \(wanted) \(text)\n".utf8)) }
        // Each line's offer alone first, then every bundle bought in turn.
        for line in session.buyableRealLines.sorted(by: { $0.id < $1.id }) {
            let offer = session.realLineOffer(for: line)
            say("alone \(line.id) \(try offer.acquisition.map(Fixture.digest) ?? offer.problem ?? "")")
        }
        var refused: Set<String> = []
        while let bundle = session.realLineBundles.first(where: { !refused.contains($0.lines[0].id) }) {
            let ids = bundle.lines.map(\.id), offer = session.realLineBundleOffer(for: bundle)
            guard session.acquireRealLines(offer) else {
                refused.insert(ids[0])
                say("refused \(ids) \(offer.problemText(in: .traditionalChinese) ?? "")")
                continue
            }
            say("bought \(ids) \(try offer.offers.map { try $0.acquisition.map(Fixture.digest) ?? "" })")
        }
        say("world \(try Fixture.digest(session.world))")
    }

    // MARK: - The tables

    /// Every entry can be laid, is the only one of its end, and comes to
    /// it on the main tracks its line has there.
    func testEveryEntryCanBeLaid() {
        let lines = Dictionary((RealBranchLine.urbanLines + RealBranchLine.overseasLines).map {
            ("\(RealBranchLine.dataSystem(of: $0.system)):\($0.network)", RealBranchLine(network: $0.network, english: "", chinese: "", stops: [], system: $0.system))
        }, uniquingKeysWith: { first, _ in first })
        var seen: Set<[String]> = []
        for throat in Throat.declared {
            XCTAssertTrue(seen.insert([throat.line, throat.stop]).inserted, "two entries for \(throat.stop) of \(throat.line)")
            let approach = lines[throat.line].map { line -> Int in
                guard let profile = RealLineTrackProfile.declared(for: [throat.line]), let first = profile.segments.first?.from,
                      let last = profile.segments.last?.to else { return line.isDoubleTrack ? 2 : 1 }
                let ends = line.tracksAtEnds(stops: profile.segments.map(\.from) + [last])
                return throat.stop == first ? ends.first : ends.last
            }
            XCTAssertEqual(throat.issues(approach: approach), [], "\(throat.stop) of \(throat.line)")
        }
        for profile in Throat.profiles { XCTAssertTrue(RealLineTrackProfile.declared.contains(profile)) }
    }

    /// The two ends laid before the tables, as `realLoops` had them, to the
    /// bit: the loops' offsets and levels, and those of the second track's
    /// side measured from it.
    func testHakataAndShinOsakaAreWhatTheyWere() throws {
        let metre = Self.metre, between = HighSpeedDemo.trackOffset, island = RealLineAcquisition.islandSpacing
        let wanted: [(line: String, stop: String, sides: [(Double, Int)])] = [
            ("kyushushinkansen:KS", "博多", [
                (island, 1), (-between, 1), (-(between + island), 2), (-(2 * between + island), 3), (-(2 * (between + island)), 4),
            ]),
            ("sanyoshinkansen:SYK", "新大阪", [(15 * metre, 1), (-between, 1), (-20.2 * metre, 2), (-25.2 * metre, 3), (-40.2 * metre, 4)]),
        ]
        for (line, stop, sides) in wanted {
            let throat = try XCTUnwrap(Throat.declared.first { $0.line == line && $0.stop == stop }, line)
            XCTAssertEqual(throat.form, .bothTracksRunOnPast)
            XCTAssertNil(throat.scissorsTail)
            XCTAssertEqual(throat.sides.map(\.0), sides.map(\.0), stop)
            XCTAssertEqual(throat.sides.map(\.1), sides.map(\.1), stop)
            XCTAssertFalse(throat.sides.contains(where: \.2), "as the ends' ladder has them: all off the first track")
            let attached = try XCTUnwrap(throat.attached)
            XCTAssertEqual(attached.second, 1)
            let loops = sides.filter { $0.0 != -between }
            XCTAssertEqual(attached.loops.map(\.0), loops.map { $0.0 < 0 ? $0.0 + between : $0.0 }, stop)
            XCTAssertEqual(attached.loops.map(\.2), loops.map { $0.0 < 0 }, stop)
        }
        // Not where the other line's track is already there, nor on another line.
        let line = RealBranchLine(network: "KS", english: "", chinese: "", stops: [], system: "kyushushinkansen")
        XCTAssertEqual(Throat.ends(of: line, stops: ["博多", "熊本"], joined: false, among: Throat.declared).keys.sorted(), [0])
        XCTAssertEqual(Throat.ends(of: line, stops: ["熊本", "博多"], joined: false, among: Throat.declared).keys.sorted(), [1])
        XCTAssertTrue(Throat.ends(of: line, stops: ["博多", "熊本"], joined: true, among: Throat.declared).isEmpty)
        XCTAssertTrue(Throat.ends(of: Fixture.line(.left), stops: ["博多", "熊本"], joined: false, among: Throat.declared).isEmpty)
    }

    /// The Kyushu Shinkansen on its real map: both tracks still run on past
    /// Hakata, 5 m apart to a free end each, and every loop on the second
    /// track's side leaves that track there.
    func testBothTracksStillRunOnPastHakata() throws {
        let session = try RealLineDualGroundTests.game(.fukuoka, flat: true, everything: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "kyushushinkansen:KS" })
        let acquisition = try XCTUnwrap(session.realLineOffer(for: line).acquisition)
        XCTAssertEqual(acquisition.platforms.count { $0.stop == 0 }, 6)
        let throat = try XCTUnwrap(acquisition.pieces.indices.first { $0 > 0 && acquisition.pieces[$0].start == nil && acquisition.pieces[$0].end?.piece == 0 })
        let ends = [0, throat].map { WorldVector(acquisition.pieces[$0].nodes[0].plan) }
        XCTAssertEqual((ends[0] - ends[1]).length / Self.metre, 5, accuracy: 0.1)
        XCTAssertEqual(acquisition.pieces.count { $0.start?.piece == throat }, 3, "14, 15 and 16 leave it")
        XCTAssertEqual(acquisition.pieces.count { $0.start?.piece == 0 && $0.end?.piece == throat }, 1, "the crossover on the run-on")
    }

    /// Each kind of mistake an entry can make, a train's track declared on
    /// the wrong side among them.
    func testWhatIsWrongWithAnEntry() {
        func issues(_ form: Throat.Form, _ tracks: [Track], approach: Int? = nil) -> [Throat.Issue] {
            Throat(line: "x:X", stop: "A", form: form, tracks: tracks).issues(approach: approach)
        }
        let first = Track("1", offset: 0, level: 0, main: .first), second = Track("2", offset: -5, level: 1, main: .second)
        let scissors = Throat.Form.scissors(tail: .none)
        XCTAssertEqual(issues(scissors, [first, second], approach: 2), [])
        XCTAssertEqual(issues(.single, [first, Track("2", offset: -5, level: 1, main: .first)], approach: 1), [])
        XCTAssertEqual(issues(scissors, [second]), [.firstMain])
        XCTAssertEqual(issues(scissors, [first]), [.secondMain])
        XCTAssertEqual(issues(.single, [first, second]), [.secondMain])
        XCTAssertEqual(issues(scissors, [first, second, Track("3", offset: -16, level: 2, main: .first)]), [.wrongSide("3")])
        XCTAssertEqual(issues(scissors, [first, second, Track("3", offset: 11, level: 1, main: .second)]), [.wrongSide("3")])
        XCTAssertEqual(issues(scissors, [first, second, Track("3", offset: 3, level: 1, main: .first)]), [.tooClose("1", "3")])
        XCTAssertEqual(issues(scissors, [first, second, Track("3", offset: -16, level: 1, main: .second)]), [.notDeeper("3")])
        XCTAssertEqual(issues(scissors, [first, second, Track("1", offset: 11, level: 1, main: .first)]), [.duplicate("1")])
        XCTAssertEqual(issues(scissors, [first, second], approach: 1), [.approach(1)])
        XCTAssertEqual(issues(.single, [first], approach: 2), [.approach(2)])
    }

    // MARK: - An end both main tracks run into

    /// The kinds of end: tracks, tail, side and bend.
    private func everyEnd(_ check: (_ name: String, _ side: Fixture.Side, _ session: GameSession, _ tail: Throat.Tail, _ acquisition: RealLineAcquisition) throws -> Void) throws {
        for side in Fixture.Side.allCases {
            for tracks in [2, 5] {
                for tail in [Throat.Tail.none, .single] {
                    for bend in [false, true] {
                        let name = "\(side), \(tracks) tracks, tail \(tail), \(bend ? "bent" : "straight")"
                        let session = try Fixture.session(side, tracks: tracks, bend: bend)
                        let offer = Fixture.offer(side, in: session, throats: Fixture.throats(side, tracks: tracks, tail: tail))
                        guard let acquisition = offer.acquisition else {
                            XCTFail("\(name): \(offer.problem ?? "")")
                            continue
                        }
                        try check(name, side, session, tail, acquisition)
                    }
                }
            }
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

    /// Cut across every 5 m from the line side of the crossover to the far
    /// end of the platforms, each throat is crossed by both main tracks,
    /// at least 4 m apart, and they come onto one another nowhere there: no
    /// stretch of single track on the way in.
    func testTwoTracksAllTheWayIn() throws {
        try everyEnd { name, _, _, tail, acquisition in
            let first = try way(0, of: acquisition), second = try way(1, of: acquisition)
            XCTAssertEqual(acquisition.pieces.count { $0.crossings == [1] }, 2, "\(name): a diamond at each end")
            for stop in [0, 2] {
                let platforms = acquisition.platforms.filter { $0.stop == stop }
                XCTAssertTrue(platforms.contains { $0.at.piece == 0 } && platforms.contains { $0.at.piece == 1 }, "\(name): a platform on each main track")
                // From a train's length and more out on the line to the
                // platforms' far end.
                let platform = try XCTUnwrap(platforms.first { $0.at.piece == 0 })
                let near = platform.at.distance, far = near + Double(platform.length), out = 700 * Self.metre
                let range = stop == 0 ? near...(far + out) : (near - out)...far
                var sections = 0
                for at in stride(from: range.lowerBound, through: range.upperBound, by: 5 * Self.metre) {
                    let point = first.point(at: at), across = first.tangent(at: at).normal
                    // The other main track where the cut meets it.
                    let there = second.nearest(point), other = second.point(at: there.along)
                    XCTAssertLessThan((other - point).dot(across), 0, "\(name): the second main track on its side")
                    XCTAssertGreaterThanOrEqual(there.away / Self.metre, 4, "\(name), stop \(stop), \(Int(at / Self.metre)) m: the two main tracks' spacing")
                    XCTAssertLessThan(there.away / Self.metre, 6, "\(name), stop \(stop), \(Int(at / Self.metre)) m: both main tracks are there")
                    sections += 1
                }
                XCTAssertGreaterThan(sections, 140)
            }
            // They meet past the platforms, or not at all.
            XCTAssertEqual(acquisition.pieces[1].start == nil, tail == .none, name)
            XCTAssertEqual(acquisition.pieces[1].end == nil, tail == .none, name)
        }
    }

    /// Bought, the throat has no node on a main track but a turnout or the
    /// diamond: none that joins two edges only, a block's boundary a train
    /// could be held at across the others' ways.
    func testNoNodeButTurnoutsInTheThroat() throws {
        try everyEnd { name, side, session, _, acquisition in
            XCTAssertTrue(session.acquireRealLine(Fixture.offer(side, in: session, throats: Fixture.throats(
                side, tracks: acquisition.platforms.count { $0.stop == 0 }, tail: acquisition.pieces[1].start == nil ? .none : .single
            ))), name)
            let network = session.world.network
            var ends: [TrackNodeID: Int] = [:]
            for edge in network.edges {
                ends[edge.from, default: 0] += 1
                ends[edge.to, default: 0] += 1
            }
            let diagonals = acquisition.pieces.filter { $0.crossings == [1] }
            XCTAssertEqual(diagonals.count, 2, name)
            for crossover in diagonals {
                let diamond = try XCTUnwrap(network.nodes.first { $0.position == crossover.nodes[1] })
                XCTAssertEqual(ends[diamond.id], 4, "\(name): the two diagonals share the diamond")
                // From the crossover to the platforms, on either main track.
                let atStart = crossover.distances[1] < (acquisition.pieces[0].distances.last ?? 0) / 2
                let platform = try XCTUnwrap(acquisition.platforms.first { $0.stop == (atStart ? 0 : 2) && $0.at.piece == 0 }).at.distance
                let throat = atStart ? platform...crossover.distances[2] : crossover.distances[0]...platform
                for piece in acquisition.pieces[0...1] {
                    let inside = zip(piece.nodes, piece.distances).filter { throat.contains($0.1) }
                    XCTAssertGreaterThanOrEqual(inside.count, 2, "\(name): the crossover's two at least")
                    for (node, distance) in inside {
                        let id = try XCTUnwrap(network.nodes.first { $0.position == node }).id
                        XCTAssertGreaterThan(ends[id] ?? 0, 2, "\(name): a node \(Int(distance / Self.metre)) m along joins two edges only")
                    }
                }
            }
        }
    }

    // MARK: - A double track that ends between two stations

    private static let place = RealRailways.Coordinate(latitude: 23, longitude: 120.51)

    func testWhereADoubleStretchMayEnd() {
        let stops = ["A", "B", "C", "D"]
        func profile(_ segments: TrackSegmentSpec...) -> RealLineTrackProfile { RealLineTrackProfile(lines: ["x:X"], segments: segments) }
        // Past a station between the ends, short of any.
        XCTAssertEqual(profile(TrackSegmentSpec(from: "A", to: "B", tracks: 2, ends: .past(Self.place)), TrackSegmentSpec(from: "B", to: "D", tracks: 1)).issues(stops: stops), [])
        let toTheEnd = profile(TrackSegmentSpec(from: "A", to: "D", tracks: 2, ends: .short(Self.place)))
        XCTAssertEqual(toTheEnd.issues(stops: stops), [])
        // Not past the line's end, on a single stretch, nor between two double ones.
        XCTAssertEqual(profile(TrackSegmentSpec(from: "A", to: "D", tracks: 2, ends: .past(Self.place))).issues(stops: stops), [.strayPlace(at: "D")])
        XCTAssertEqual(profile(TrackSegmentSpec(from: "A", to: "D", tracks: 1, ends: .short(Self.place))).issues(stops: stops), [.strayPlace(at: "D")])
        XCTAssertEqual(profile(
            TrackSegmentSpec(from: "A", to: "B", tracks: 2, ends: .short(Self.place)), TrackSegmentSpec(from: "B", to: "D", tracks: 2)
        ).issues(stops: stops), [.strayPlace(at: "B")])
        // Either way round.
        XCTAssertEqual(toTheEnd.doubleEnds(alongEitherWay: stops).map(\.ends), [.short(Self.place)])
        XCTAssertEqual(toTheEnd.doubleEnds(alongEitherWay: stops.reversed()).map(\.starts), [.short(Self.place)])
        XCTAssertTrue(profile(TrackSegmentSpec(from: "A", to: "D", tracks: 2)).doubleEnds(alongEitherWay: stops).isEmpty)

        let spans: [ClosedRange<Double>] = [0...200, 2_000...2_200, 4_000...4_200, 6_000...6_200]
        func laid(_ legs: [Int], _ places: [(starts: RealLineTrackProfile.Place?, ends: RealLineTrackProfile.Place?)]) -> [[Double]]? {
            RealLineTrackProfile.secondTracks(legs: legs, spans: spans, laid: (230, 5_970, 100), gap: 30, ramp: 100, places: places)
                .map { $0.map { [$0.a, $0.b, $0.out] } }
        }
        func at(_ distance: Double, short: Bool) -> RealLineTrackProfile.Place { RealLineTrackProfile.Place(at: distance, isShort: short) }
        XCTAssertEqual(laid([2, 1, 1], []), [[230, 2_330, 100]])
        XCTAssertEqual(laid([2, 1, 1], [(nil, at(3_000, short: false))]), [[230, 3_000, 100]])
        XCTAssertEqual(laid([2, 1, 1], [(nil, at(2_250, short: false))]), [[230, 2_330, 100]], "never nearer than its station allows")
        XCTAssertEqual(laid([2, 2, 2], [(nil, at(5_000, short: true))]), [[230, 5_000, 100]])
        XCTAssertEqual(laid([1, 2, 1], [(at(2_700, short: true), at(3_600, short: true))]), [[2_700, 3_600, 100]])
        XCTAssertNil(laid([2, 1, 1], [(nil, at(3_990, short: false))]), "in the next station")
        XCTAssertNil(laid([2, 2, 2], [(nil, at(6_100, short: true))]), "past the station it is short of")
        XCTAssertNil(laid([1, 2, 1], [(at(2_700, short: true), at(2_800, short: true))]), "no room between its ramps")
    }

    /// Laid: the made-up line's second track ends 1.2 km short of its last
    /// station, which the first track alone runs into, its two platform
    /// tracks on one ladder.
    func testAnEndReachedOnOneTrack() throws {
        let side = Fixture.Side.left, session = try Fixture.session(side, tracks: 2)
        let perEast = 111_194.9 * cos(Fixture.latitude * .pi / 180)
        let place = RealRailways.Coordinate(latitude: Fixture.latitude, longitude: Fixture.longitude + 4_800 / perEast)
        let profile = RealLineTrackProfile(lines: [Fixture.line(side).id], segments: [
            TrackSegmentSpec(from: Fixture.stops[0], to: Fixture.stops[2], tracks: 2, ends: .short(place)),
        ])
        let throat = Throat(line: Fixture.line(side).id, stop: Fixture.stops[2], form: .single, tracks: [
            Track("1", offset: 0, level: 0, main: .first), Track("2", offset: 11, level: 1, main: .first),
        ])
        XCTAssertEqual(throat.issues(approach: Fixture.line(side).tracksAtEnds(stops: Fixture.stops, among: [profile]).last), [])
        var laying = session.realLineLaying
        laying.terminalThroats = [throat]
        laying.trackProfiles = [profile]
        let offer = laying.offer(for: Fixture.line(side))
        let acquisition = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        let end = try XCTUnwrap(acquisition.pieces[1].end)
        XCTAssertEqual(end.piece, 0)
        let joins = WorldVector(acquisition.pieces[0].nodes[end.node].plan), last = WorldVector(acquisition.stops[2].at)
        XCTAssertEqual((last - joins).length / Self.metre, 1_200, accuracy: 5)
        let platforms = acquisition.platforms.filter { $0.stop == 2 }.map(\.at.piece)
        XCTAssertEqual(platforms.count, 2)
        XCTAssertEqual(platforms.first, 0)
        XCTAssertFalse(platforms.contains(1), "none on the second track, which ends short of it")
    }
}
