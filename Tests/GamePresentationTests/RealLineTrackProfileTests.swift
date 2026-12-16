import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// A real line of a map pack as it is drawn, for decision 1264's tests:
/// its way and its stations in the plan, measured round a place of the
/// Earth.
enum RealLineDrawing {
    static let metre = RealLineAcquisition.metre

    /// A frame whose middle is `coordinate`: a metre of the world is a
    /// metre there.
    static func frame(at coordinate: RealRailways.Coordinate) throws -> RealWorldFrame {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: coordinate.latitude, longitudeDegrees: coordinate.longitude))
        return RealWorldFrame(anchor: anchor, bounds: .maximum)
    }

    static func point(_ coordinate: RealRailways.Coordinate, in frame: RealWorldFrame) -> WorldVector {
        WorldVector(frame.worldPosition(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    static func point(latitude: Double, longitude: Double, in frame: RealWorldFrame) -> WorldVector {
        WorldVector(frame.worldPosition(latitude: latitude, longitude: longitude))
    }

    /// The lines `keys` of `railways` (`jrkyushu|NP`), one after the
    /// other, as one drawn line from the first's first station: each a
    /// single piece, turned to run up its own stops; a station two of
    /// them share where they meet is there once.
    static func drawn(_ keys: [String], in railways: RealRailways, frame: RealWorldFrame) throws -> DrawnLine {
        var points: [WorldVector] = []
        var stops: [(name: String, point: WorldVector)] = []
        for key in keys {
            let pieces = railways.lines.filter { $0.lineKey == key }
            XCTAssertEqual(pieces.count, 1, key)
            let piece = try XCTUnwrap(pieces.first, key)
            let its = try XCTUnwrap(railways.stops[key], key).map { (name: $0.chinese, point: point($0.coordinate, in: frame)) }
            let first = try XCTUnwrap(its.first, key)
            var drawn = piece.points.map { point($0, in: frame) }
            if let start = drawn.first, let end = drawn.last, (start - first.point).length > (end - first.point).length { drawn.reverse() }
            points += drawn
            stops += stops.last?.name == first.name ? Array(its.dropFirst()) : its
        }
        return DrawnLine(path: WorldPath(points), stops: stops)
    }

    /// How far along `line`'s way each of its stations is.
    static func alongs(of line: DrawnLine) -> [Double] {
        line.stops.map { line.path.nearest($0.point).along }
    }
}

/// Decision 1264 (MIXED-TRACK): a real line's main tracks stretch by
/// stretch (`RealLineTrackProfile`): the Nippo Main Line as one line, two
/// tracks to Oita and one beyond it, and the Nagasaki Electric Tramway's
/// Route 5 with its single end to Ishibashi, measured on the ways the
/// map pack draws; and every line sold today keeps the tracks it has.
@MainActor
final class RealLineTrackProfileTests: XCTestCase {
    static let metre = RealLineAcquisition.metre

    // MARK: - The Nippo Main Line

    /// One line from Kokura to Miyazaki Airport: its 41 stations, the 11
    /// legs to Oita on two tracks and the 29 beyond on one, the one cut
    /// at Oita, every station south of it a place to pass at (each has
    /// two tracks in the pack), and the turnout where the second track
    /// ends, on the pack's own way south of Oita's platforms.
    func testTheNippoMainLineIsOneLineOfTwoTracksThenOne() throws {
        let railways = try FukuokaRailwaysTests.railways()
        let north = try XCTUnwrap(railways.metroRuns[NippoLineTests.north]), south = try XCTUnwrap(railways.metroRuns[NippoLineTests.south])
        let stops = north.stops + south.stops.dropFirst()
        XCTAssertEqual(stops, NippoLineTests.stops)
        XCTAssertEqual(stops.count, 41)

        let profile = RealLineTrackProfile.nippoMainLine
        XCTAssertEqual(RealLineTrackProfile.declared(for: [NippoLineTests.north, NippoLineTests.south]), profile)
        XCTAssertEqual(profile.issues(stops: stops), [])
        XCTAssertNil(profile.uniformTracks, "two tracks, then one")
        XCTAssertEqual(profile.legs(stops: stops), Array(repeating: 2, count: 11) + Array(repeating: 1, count: 29))
        let oita = try XCTUnwrap(stops.firstIndex(of: "大分"))
        XCTAssertEqual(profile.cuts(stops: stops), [RealLineTrackProfile.Cut(stop: oita, name: "大分", before: 2, after: 1)])
        XCTAssertEqual(profile.cuts(stops: stops).first?.doubleBefore, true)

        // The single stretch: Oita, where the double track ends, and every
        // station south of it, the 12 loops no train calls at otherwise
        // among them; a block from each to the next, none a dead end
        // (Miyazaki Airport has two tracks).
        let tracks = north.tracks.merging(south.tracks) { max($0, $1) }
        let passing = profile.passingStops(stops: stops, tracks: tracks)
        XCTAssertEqual(passing, Array(oita..<stops.count))
        XCTAssertTrue(NippoLineTests.loops.isSubset(of: Set(passing.map { stops[$0] })))
        let blocks = profile.singleTrackBlocks(stops: stops, tracks: tracks)
        XCTAssertEqual(blocks.count, 29)
        XCTAssertEqual(blocks.first?.from, oita)
        XCTAssertEqual(blocks.last?.to, stops.count - 1)
        XCTAssertTrue(zip(blocks, blocks.dropFirst()).allSatisfy { $0.to == $1.from })
        XCTAssertFalse(blocks.contains(where: \.deadEnd))
        // Were the loops not there (one track at each), the whole of
        // Saiki to Nobeoka would be one block.
        var bare = tracks
        for loop in ["直見", "直川", "重岡", "市棚"] { bare[loop] = 1 }
        let saiki = try XCTUnwrap(stops.firstIndex(of: "佐伯")), nobeoka = try XCTUnwrap(stops.firstIndex(of: "延岡"))
        XCTAssertTrue(profile.singleTrackBlocks(stops: stops, tracks: bare).contains(RealLineTrackProfile.SingleTrackBlock(from: saiki, to: nobeoka, deadEnd: false)))

        // On the pack's way: the two lines' drawings end to end.
        let oitaPlace = try XCTUnwrap(railways.stations.first { $0.id == "jrkyushu|大分" })
        let frame = try RealLineDrawing.frame(at: oitaPlace.coordinate)
        let line = try RealLineDrawing.drawn(["jrkyushu|NP", "jrkyushu|NS"], in: railways, frame: frame)
        XCTAssertEqual(line.stops.map(\.name), stops)
        let at = RealLineDrawing.alongs(of: line)
        XCTAssertTrue(zip(at, at.dropFirst()).allSatisfy { $0 < $1 }, "the stations in order along the way")
        // A seven-car platform's half (56 m) and the 16 m kept clear of a
        // node; the second track moves across over 100 m.
        let clear = (56 + 16) * Self.metre, ramp = RealWorldDemo.loopRamp
        let transitions = profile.transitions(stops: stops, at: at, on: line.path, clear: clear, ramp: ramp)
        XCTAssertEqual(transitions.count, 1)
        let turnout = try XCTUnwrap(transitions.first)
        XCTAssertEqual(turnout.cut.name, "大分")
        XCTAssertEqual(turnout.parallel, at[oita] + clear, accuracy: 1)
        XCTAssertEqual(turnout.turnout, at[oita] + clear + ramp, accuracy: 1)
        XCTAssertLessThan(line.path.nearest(turnout.point).away, 1, "on the line's own way")
        XCTAssertGreaterThan(turnout.way.dot(line.path.tangent(at: turnout.turnout)), 0.99, "toward the single track, up the line")
        XCTAssertEqual(turnout.node(z: 640), turnout.point.coordinate(z: 640))
        // South of Oita's platforms, short of Tsurusaki.
        let fromOita = (turnout.point - line.stops[oita].point).length / Self.metre
        XCTAssertTrue((150...180).contains(fromOita), "\(fromOita) m from Oita")
        XCTAssertLessThan(turnout.turnout, at[oita + 1] - clear)

        // The second track: one stretch, from Kokura's end to the turnout,
        // 5 m on the left, back on the first track at the turnout.
        let offset = -HighSpeedDemo.trackOffset
        let second = profile.secondTrack(stops: stops, at: at, on: line.path, offset: offset, clear: clear, ramp: ramp)
        XCTAssertEqual(second.count, 1)
        let track = try XCTUnwrap(second.first)
        XCTAssertEqual(track.from, 0)
        XCTAssertEqual(track.to, turnout.turnout, accuracy: 0.001)
        XCTAssertFalse(track.joinsAtStart)
        XCTAssertTrue(track.joinsAtEnd)
        let last = try XCTUnwrap(track.path.points.last)
        XCTAssertLessThan((last - turnout.point).length, 0.01 * Self.metre, "it ends on the turnout")
        // Beside Oita's platforms it stands its whole 5 m off, on the left.
        let beside = try XCTUnwrap(track.path.points.min { ($0 - line.stops[oita].point).length < ($1 - line.stops[oita].point).length })
        let onFirst = line.path.nearest(beside)
        XCTAssertEqual(onFirst.away / Self.metre, 5, accuracy: 0.3)
        XCTAssertLessThan((beside - line.path.point(at: onFirst.along)).dot(line.path.tangent(at: onFirst.along).normal), 0, "on the left going up the line")
    }

    // MARK: - Nagasaki's Route 5

    /// Route 5's 13 stops: two tracks to Oura-kaigan-dori and one on to
    /// Ishibashi, one block and a dead end (Oura Cathedral has no loop,
    /// Ishibashi one track), which the pack's timetable fits in; the
    /// turnout past Oura-kaigan-dori's stop and short of Oura
    /// Cathedral's.
    func testNagasakisRoute5EndsOnOneTrack() throws {
        let railways = try FukuokaRailwaysTests.railways()
        let stops = try XCTUnwrap(railways.stops["nagasakitram|5"]).map(\.chinese)
        XCTAssertEqual(stops.count, 13)
        XCTAssertEqual(stops.first, "螢茶屋")
        XCTAssertEqual(stops.last, "石橋")
        let profile = RealLineTrackProfile.nagasakiRoute5
        XCTAssertEqual(RealLineTrackProfile.declared(for: [NagasakiTramTests.five]), profile)
        XCTAssertEqual(profile.issues(stops: stops), [])
        XCTAssertEqual(profile.legs(stops: stops), Array(repeating: 2, count: 10) + [1, 1])
        let kaigan = try XCTUnwrap(stops.firstIndex(of: "大浦海岸通"))
        XCTAssertEqual(profile.cuts(stops: stops).map(\.name), ["大浦海岸通"])

        // The real stations' tracks: no loop at Oura Cathedral, one track
        // between two platforms at Ishibashi (the operator's layout; the
        // pack counts a track each way, as it does for a double line).
        let real = ["大浦海岸通": 2, "大浦天主堂": 1, "石橋": 1]
        XCTAssertEqual(profile.passingStops(stops: stops, tracks: real), [kaigan])
        let blocks = profile.singleTrackBlocks(stops: stops, tracks: real)
        XCTAssertEqual(blocks, [RealLineTrackProfile.SingleTrackBlock(from: kaigan, to: stops.count - 1, deadEnd: true)])
        // One tram at a time: in, a minute at Ishibashi, and out again
        // before the next. The pack's trams toward Ishibashi come no
        // closer together than that.
        let runs = try XCTUnwrap(railways.metroRuns["\(NagasakiTramTests.five) after \(NagasakiTramTests.three)"])
        let toIshibashi = runs.runs.filter { !$0.positioning && $0.calls.last?.station == "石橋" }
        let run = try XCTUnwrap(toIshibashi.first.flatMap { run -> Int64? in
            guard let enters = run.calls.first(where: { $0.station == "大浦海岸通" }), let ends = run.calls.last else { return nil }
            return ends.arrival - enters.departure
        })
        XCTAssertEqual(run, 180)
        let least = try XCTUnwrap(blocks.first).leastHeadway(run: run, turn: 60)
        XCTAssertEqual(least, 420, "seven minutes, as the real line's peak")
        let entering = toIshibashi.compactMap { $0.calls.first { $0.station == "大浦海岸通" }?.departure }.sorted()
        XCTAssertGreaterThan(entering.count, 80)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(zip(entering, entering.dropFirst()).map { $1 - $0 }.min()), least)

        // On the pack's way.
        let frame = try RealLineDrawing.frame(at: try XCTUnwrap(railways.stops["nagasakitram|5"]?[kaigan].coordinate))
        let line = try RealLineDrawing.drawn(["nagasakitram|5"], in: railways, frame: frame)
        let at = RealLineDrawing.alongs(of: line)
        // A street tram's stop (26 m) and the 16 m kept clear of a node;
        // across over a street tram's 30 m.
        let stop = Double(try XCTUnwrap(RealBranchLine.streetTramStop(system: "nagasakitram")))
        let clear = stop / 2 + RealWorldDemo.platformMargin, ramp = RealLineLayout.streetTram.loopRamp
        let turnout = try XCTUnwrap(profile.transitions(stops: stops, at: at, on: line.path, clear: clear, ramp: ramp).first)
        XCTAssertEqual((turnout.turnout - at[kaigan]) / Self.metre, 59, accuracy: 0.5)
        XCTAssertLessThan(turnout.turnout, at[kaigan + 1] - clear, "short of Oura Cathedral's stop")
        XCTAssertLessThan(line.path.nearest(turnout.point).away, 1)
        // The single track from there: 0.4 to 0.5 km, as the real one.
        let single = (line.path.length - turnout.turnout) / Self.metre
        XCTAssertTrue((380...520).contains(single), "\(single) m of single track")
        let second = profile.secondTrack(stops: stops, at: at, on: line.path, offset: -HighSpeedDemo.trackOffset, clear: clear, ramp: ramp)
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(second.first?.to ?? 0, turnout.turnout, accuracy: 0.001)
    }

    // MARK: - Every line sold today

    /// A line with no profile of its own has the one its `isDoubleTrack`
    /// gives: every line on sale on Japan's and Hong Kong's maps is two
    /// tracks, or one, all its way, with no cut. The Nippo Line's two
    /// halves, sold apart as they are, each keep theirs; Route 5 is not
    /// on sale.
    func testEveryLineOnSaleKeepsItsTracks() throws {
        let lines = try FukuokaRailwaysTests.fukuoka().buyableRealLines + HongKongMapTests.hongKong().buyableRealLines
        XCTAssertGreaterThan(lines.count, 20)
        for line in lines {
            let profile = try XCTUnwrap(RealLineTrackProfile.of(line), line.id)
            XCTAssertEqual(profile.lines, [line.id])
            XCTAssertEqual(profile.uniformTracks, line.isDoubleTrack ? 2 : 1, line.id)
            XCTAssertEqual(profile.issues(stops: line.stops), [], line.id)
            XCTAssertEqual(profile.cuts(stops: line.stops), [], line.id)
            XCTAssertEqual(profile.legs(stops: line.stops)?.count, line.stops.count - 1, line.id)
        }
        XCTAssertFalse(lines.contains { $0.id == NagasakiTramTests.five })
        XCTAssertNil(RealLineTrackProfile.declared(for: [NippoLineTests.north]))
        XCTAssertNil(RealLineTrackProfile.declared(for: [NippoLineTests.south]))
        XCTAssertEqual(lines.first { $0.id == NippoLineTests.north }.flatMap(RealLineTrackProfile.of)?.uniformTracks, 2)
        XCTAssertEqual(lines.first { $0.id == NippoLineTests.south }.flatMap(RealLineTrackProfile.of)?.uniformTracks, 1)
        // Every declared profile's stretches are of one or two tracks.
        for profile in RealLineTrackProfile.declared {
            XCTAssertTrue(profile.segments.allSatisfy { (1...2).contains($0.tracks) }, "\(profile.lines)")
            XCTAssertTrue(zip(profile.segments, profile.segments.dropFirst()).allSatisfy { $0.to == $1.from }, "\(profile.lines)")
        }
    }

    // MARK: - The rules

    /// What is wrong with a profile for a line's stops, each said.
    func testAProfileSaysWhatIsWrongWithIt() {
        let stops = ["A", "B", "C", "D"]
        func profile(_ segments: [TrackSegmentSpec]) -> RealLineTrackProfile { RealLineTrackProfile(lines: ["x:1"], segments: segments) }
        XCTAssertEqual(profile([]).issues(stops: stops), [.noSegments])
        XCTAssertNil(profile([]).legs(stops: stops))
        XCTAssertEqual(profile([TrackSegmentSpec(from: "A", to: "E", tracks: 2)]).issues(stops: stops), [.unknownStation("E"), .notToTheLastStop("E")])
        XCTAssertEqual(profile([TrackSegmentSpec(from: "A", to: "D", tracks: 3)]).issues(stops: stops), [.tracks(3, from: "A", to: "D")])
        XCTAssertEqual(
            profile([TrackSegmentSpec(from: "B", to: "A", tracks: 1)]).issues(stops: stops),
            [.backwards(from: "B", to: "A"), .notFromTheFirstStop("B"), .notToTheLastStop("A")]
        )
        XCTAssertEqual(
            profile([TrackSegmentSpec(from: "A", to: "B", tracks: 2), TrackSegmentSpec(from: "C", to: "D", tracks: 1)]).issues(stops: stops),
            [.notContiguous(after: "B", next: "C")]
        )
        let mixed = profile([TrackSegmentSpec(from: "A", to: "B", tracks: 2), TrackSegmentSpec(from: "B", to: "C", tracks: 2), TrackSegmentSpec(from: "C", to: "D", tracks: 1)])
        XCTAssertEqual(mixed.issues(stops: stops), [])
        XCTAssertEqual(mixed.legs(stops: stops), [2, 2, 1])
        XCTAssertEqual(mixed.cuts(stops: stops).map(\.name), ["C"], "two stretches of two tracks meeting at B make no cut")
        XCTAssertTrue(TrackSegmentSpec(from: "A", to: "B", tracks: 2).isDoubleTrack)
        XCTAssertFalse(TrackSegmentSpec(from: "A", to: "B", tracks: 1).isDoubleTrack)
        let all = RealLineTrackProfile.uniform(line: "x:1", from: "A", to: "D", tracks: 1)
        XCTAssertEqual(all.uniformTracks, 1)
        XCTAssertEqual(all.cuts(stops: stops), [])
        // A ring's first station is its last too.
        let ring = RealLineTrackProfile.uniform(line: "x:ring", from: "A", to: "A", tracks: 2)
        XCTAssertEqual(ring.legs(stops: ["A", "B", "C", "A"]), [2, 2, 2])
    }

    /// A single stretch parts into blocks at its loops; an end with one
    /// track is a dead end, one with two is not.
    func testASingleStretchPartsAtItsLoops() {
        let stops = ["A", "B", "C", "D", "E", "F"]
        let profile = RealLineTrackProfile(lines: ["x:1"], segments: [TrackSegmentSpec(from: "A", to: "C", tracks: 2), TrackSegmentSpec(from: "C", to: "F", tracks: 1)])
        typealias Block = RealLineTrackProfile.SingleTrackBlock
        XCTAssertEqual(profile.passingStops(stops: stops, tracks: ["E": 2]), [2, 4])
        XCTAssertEqual(profile.singleTrackBlocks(stops: stops, tracks: ["E": 2]), [Block(from: 2, to: 4, deadEnd: false), Block(from: 4, to: 5, deadEnd: true)])
        XCTAssertEqual(profile.singleTrackBlocks(stops: stops, tracks: ["E": 2, "F": 2]), [Block(from: 2, to: 4, deadEnd: false), Block(from: 4, to: 5, deadEnd: false)])
        XCTAssertEqual(profile.singleTrackBlocks(stops: stops, tracks: [:]), [Block(from: 2, to: 5, deadEnd: true)])
        // The other way round: one track first.
        let other = RealLineTrackProfile(lines: ["x:2"], segments: [TrackSegmentSpec(from: "A", to: "C", tracks: 1), TrackSegmentSpec(from: "C", to: "F", tracks: 2)])
        XCTAssertEqual(other.singleTrackBlocks(stops: stops, tracks: [:]), [Block(from: 0, to: 2, deadEnd: true)])
        XCTAssertEqual(other.singleTrackBlocks(stops: stops, tracks: ["A": 2, "B": 2]), [Block(from: 0, to: 1, deadEnd: false), Block(from: 1, to: 2, deadEnd: false)])
        // A block between loops: a train each way in turn.
        XCTAssertEqual(Block(from: 2, to: 4, deadEnd: false).leastHeadway(run: 300, turn: 60), 600)
        XCTAssertEqual(Block(from: 4, to: 5, deadEnd: true).leastHeadway(run: 300, turn: 60), 660)
        // A line of two tracks all its way has no block and nowhere to
        // pass by this rule.
        let double = RealLineTrackProfile.uniform(line: "x:3", from: "A", to: "F", tracks: 2)
        XCTAssertEqual(double.passingStops(stops: stops, tracks: ["C": 4]), [])
        XCTAssertEqual(double.singleTrackBlocks(stops: stops, tracks: [:]), [])
    }

    /// The turnouts and the second track of a straight line, to the
    /// metre: double, single, double again.
    func testTheSecondTrackLeavesAndJoinsAtTheTurnouts() throws {
        let m = Self.metre
        let path = WorldPath([WorldVector(x: 0, y: 0), WorldVector(x: 4_000 * m, y: 0)])
        let stops = ["A", "B", "C", "D", "E"], at = [0, 1_000, 2_000, 3_000, 4_000].map { $0 * m }
        let profile = RealLineTrackProfile(lines: ["x:1"], segments: [
            TrackSegmentSpec(from: "A", to: "B", tracks: 2), TrackSegmentSpec(from: "B", to: "D", tracks: 1), TrackSegmentSpec(from: "D", to: "E", tracks: 2),
        ])
        let clear = 70 * m, ramp = 100 * m
        let transitions = profile.transitions(stops: stops, at: at, on: path, clear: clear, ramp: ramp)
        XCTAssertEqual(transitions.map(\.cut.name), ["B", "D"])
        let leaving = transitions[0], joining = transitions[1]
        XCTAssertEqual(leaving.parallel, 1_070 * m, accuracy: 0.001)
        XCTAssertEqual(leaving.turnout, 1_170 * m, accuracy: 0.001)
        XCTAssertEqual(leaving.node(), WorldCoordinate(x: Int64(1_170 * m), y: 0, z: 0))
        XCTAssertEqual(leaving.way.x, 1, accuracy: 1e-9)
        XCTAssertEqual(joining.parallel, 2_930 * m, accuracy: 0.001)
        XCTAssertEqual(joining.turnout, 2_830 * m, accuracy: 0.001)
        XCTAssertEqual(joining.way.x, -1, accuracy: 1e-9, "toward the single track, down the line")

        // 5 m on the left: north of a line running east.
        let second = profile.secondTrack(stops: stops, at: at, on: path, offset: -5 * m, clear: clear, ramp: ramp)
        XCTAssertEqual(second.count, 2)
        XCTAssertEqual(second.map(\.joinsAtStart), [false, true])
        XCTAssertEqual(second.map(\.joinsAtEnd), [true, false])
        XCTAssertEqual(second[0].from, 0)
        XCTAssertEqual(second[0].to, 1_170 * m, accuracy: 0.001)
        XCTAssertEqual(second[1].from, 2_830 * m, accuracy: 0.001)
        XCTAssertEqual(second[1].to, 4_000 * m, accuracy: 0.001)
        func y(_ track: RealLineTrackProfile.SecondTrack, atX x: Double) -> Double {
            let on = track.path.nearest(WorldVector(x: x * m, y: -5 * m))
            return track.path.point(at: on.along).y / m
        }
        XCTAssertEqual(y(second[0], atX: 0), -5, accuracy: 1e-6, "off from the line's very end")
        XCTAssertEqual(y(second[0], atX: 1_000), -5, accuracy: 1e-6, "beside B's platform")
        XCTAssertEqual(y(second[0], atX: 1_070), -5, accuracy: 1e-6, "its whole offset as far as the ramp")
        XCTAssertEqual(y(second[0], atX: 1_120), -2.5, accuracy: 0.05, "half way across, half way down the ramp")
        XCTAssertEqual(try XCTUnwrap(second[0].path.points.last).y, 0, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(second[1].path.points.first).y, 0, accuracy: 1e-6)
        XCTAssertEqual(y(second[1], atX: 2_930), -5, accuracy: 1e-6)
        XCTAssertEqual(y(second[1], atX: 4_000), -5, accuracy: 1e-6)
        // Never nearer the first track than its 5 m but on a ramp.
        for track in second {
            for point in track.path.points where !(1_070...1_170).contains(point.x / m) && !(2_830...2_930).contains(point.x / m) {
                XCTAssertEqual(point.y / m, -5, accuracy: 1e-6)
            }
        }
        // Stations too near for the ramp: the turnout no further than
        // half way to the next.
        let near = profile.transitions(stops: stops, at: [0, 1_000, 1_200, 3_000, 4_000].map { $0 * m }, on: path, clear: clear, ramp: ramp)
        XCTAssertEqual(near[0].turnout, 1_100 * m, accuracy: 0.001)
        XCTAssertEqual(near[0].parallel, 1_070 * m, accuracy: 0.001)
    }

    // MARK: - Decision 1360: the purchase lays a line by its profile

    /// The Taitung Line's stations, Taitung first, as `tra.json` lists them.
    static let taitungStops = [
        "臺東", "山里", "鹿野", "瑞源", "瑞和", "關山", "海端", "池上", "富里", "東竹", "東里", "玉里", "三民", "瑞穗",
        "富源", "大富", "光復", "萬榮", "鳳林", "南平", "林榮新光", "豐田", "壽豐", "平和", "志學", "吉安", "花蓮",
    ]

    /// The Taitung Line's declared profile fits its stations either way
    /// round, its eight stretches double and single in turn; the line is
    /// on sale (decision 1363), and a line of one or two tracks all its way
    /// is laid as before.
    func testTheTaitungLineIsDeclaredAndTheOthersKeepTheirTracks() throws {
        let profile = RealLineTrackProfile.taitungLine
        XCTAssertEqual(RealLineTrackProfile.declared(for: ["tra:臺東線"])?.lines, ["tra:臺東線"])
        XCTAssertEqual(profile.issues(stops: Self.taitungStops), [])
        let legs = try XCTUnwrap(profile.legs(stops: Self.taitungStops))
        XCTAssertEqual(profile.legs(alongEitherWay: Array(Self.taitungStops.reversed())), Array(legs.reversed()))
        XCTAssertEqual(RealLineTrackProfile.doubleRuns(of: legs).count, 4, "臺東–山里, 東里–玉里, 三民–瑞穗, 光復–壽豐")
        XCTAssertEqual(profile.cuts(stops: Self.taitungStops).map(\.name), ["山里", "東里", "玉里", "三民", "瑞穗", "光復", "壽豐"])
        let runs = try XCTUnwrap(BundledRealData.railways().branchRuns[RealBranchLine.taitungNetwork], "on sale (decision 1363)")
        XCTAssertEqual(runs.stops, Self.taitungStops, "sold from Taitung, the profile's order")
        // Decision 1363: the passing stations of its single stretches, by
        // their real tracks: Ruihe, Dafu and Pinghe one, no passing there.
        XCTAssertEqual(
            profile.passingStops(stops: Self.taitungStops, tracks: runs.tracks).map { Self.taitungStops[$0] },
            ["山里", "鹿野", "瑞源", "關山", "海端", "池上", "富里", "東竹", "東里", "玉里", "三民", "瑞穗", "富源", "光復", "壽豐", "志學", "吉安", "花蓮"]
        )
        for name in ["瑞和", "大富", "平和"] {
            XCTAssertEqual(runs.tracks[name], 1, name)
        }

        let taitung = RealBranchLine(network: "臺東線", english: "Taitung Line", chinese: "臺東線", stops: Self.taitungStops)
        XCTAssertFalse(taitung.isDoubleTrack, "mixed: neither all double nor all single")
        XCTAssertEqual(taitung.trackLegs(stops: taitung.stops), legs)
        XCTAssertEqual(taitung.trackLegs(stops: Array(taitung.stops.reversed())), Array(legs.reversed()))
        XCTAssertTrue(taitung.hasSecondTrack(at: "臺東"))
        XCTAssertTrue(taitung.hasSecondTrack(at: "山里"), "a cut: double one side")
        XCTAssertFalse(taitung.hasSecondTrack(at: "鹿野"))
        XCTAssertFalse(taitung.hasSecondTrack(at: "花蓮"))

        // The lines laid before: one or two tracks all their way.
        for (network, double) in [("PINGXI", false), (RealBranchLine.yilanNetwork, true), (RealBranchLine.northLinkNetwork, true)] {
            let line = RealBranchLine(network: network, english: network, chinese: network, stops: ["A", "B", "C"])
            XCTAssertEqual(line.isDoubleTrack, double, network)
            XCTAssertEqual(line.trackLegs(stops: line.stops), [double ? 2 : 1, double ? 2 : 1], network)
            XCTAssertEqual(line.hasSecondTrack(at: "B"), double, network)
        }
    }

    /// Where the second track runs: a line of two tracks all its way as
    /// before; a double run leaving the first track short of the station
    /// it starts at and coming back past the one it ends at; none where
    /// it would stand in a neighbour's stretch. Decision 1363: one stretch
    /// for each run of double legs.
    func testTheSecondTrackOfEachDoubleRun() throws {
        let laid = (a: 150.0, b: 3_850.0, out: 100.0)
        // Four stations, each 200 long, 1,000 apart.
        let spans: [ClosedRange<Double>] = [0...200, 1_000...1_200, 2_000...2_200, 3_000...3_200]
        func second(_ legs: [Int], _ spans: [ClosedRange<Double>] = spans) -> [[Double]]? {
            RealLineTrackProfile.secondTracks(legs: legs, spans: spans, laid: laid, gap: 30, ramp: 100).map { $0.map { [$0.a, $0.b, $0.out] } }
        }
        XCTAssertEqual(RealLineTrackProfile.doubleRuns(of: [2, 2, 1]), [0...2])
        XCTAssertEqual(RealLineTrackProfile.doubleRuns(of: [1, 2, 1]), [1...2])
        XCTAssertEqual(RealLineTrackProfile.doubleRuns(of: [2, 1, 2]), [0...1, 2...3])
        XCTAssertEqual(RealLineTrackProfile.doubleRuns(of: [1, 1]), [])
        // Two tracks all its way, or no legs at all: as before, one stretch.
        XCTAssertEqual(second([2, 2, 2]), [[laid.a, laid.b, laid.out]])
        XCTAssertEqual(second([]), [[laid.a, laid.b, laid.out]])
        // Double from the first station to the third: back on the first
        // track past the third's stretch.
        XCTAssertEqual(second([2, 2, 1]), [[laid.a, 2_200 + 30 + 100, laid.out]])
        // Double from the second to the third: leaves short of the second.
        XCTAssertEqual(second([1, 2, 1]), [[1_000 - 30 - 100, 2_330, 100]])
        // Double from the second to the last.
        XCTAssertEqual(second([1, 2, 2]), [[870, laid.b, 100]])
        // Decision 1363: two runs, each its own stretch, the first track
        // alone between the second's rejoining past the second station and
        // its leaving short of the third.
        XCTAssertEqual(second([2, 1, 2]), [[laid.a, 1_330, laid.out], [1_870, laid.b, 100]])
        // No double leg, or stations too close for the turnouts.
        XCTAssertNil(second([1, 1, 1]))
        XCTAssertNil(second([1, 2, 1], [0...200, 300...500, 2_000...2_200, 3_000...3_200]))
        XCTAssertNil(second([1, 2, 1], [0...200]))
        // Decision 1363: two runs whose turnouts would meet on the single
        // leg between them (its stations 300 apart, each turnout 130 past
        // its own): refused, rather than the two stretches overlapping.
        XCTAssertNil(second([2, 1, 2], [0...200, 1_000...1_200, 1_300...1_500, 3_000...3_200]))
        // And they stand clear of each other by a short edge exactly.
        XCTAssertNil(second([2, 1, 2], [0...200, 1_000...1_200, 1_490...1_690, 3_000...3_200]))
        XCTAssertEqual(second([2, 1, 2], [0...200, 1_000...1_200, 1_491...1_691, 3_000...3_200]), [[laid.a, 1_330, laid.out], [1_361, laid.b, 100]])
    }

    /// Decision 1363: the Taitung Line's four runs of double legs, each a
    /// stretch of second track of its own, laid the same whichever end
    /// the line is sold from; every station of a run has the second
    /// track's platform, the cuts among them, and none of a single
    /// stretch.
    func testTheTaitungLinesFourSecondTracks() throws {
        let profile = RealLineTrackProfile.taitungLine
        let legs = try XCTUnwrap(profile.legs(stops: Self.taitungStops))
        // Stations 5 km apart, each 400 long, as the purchase lays them.
        let spans = Self.taitungStops.indices.map { Double($0) * 5_000 - 200...Double($0) * 5_000 + 200 }
        let length = Double(Self.taitungStops.count - 1) * 5_000
        let laid = (a: 230.0, b: length - 230, out: 100.0)
        let stretches = try XCTUnwrap(RealLineTrackProfile.secondTracks(legs: legs, spans: spans, laid: laid, gap: 30, ramp: 100))
        XCTAssertEqual(stretches.count, 4)
        let runs = RealLineTrackProfile.doubleRuns(of: legs)
        XCTAssertEqual(runs.map { Self.taitungStops[$0.lowerBound] + "–" + Self.taitungStops[$0.upperBound] }, ["臺東–山里", "東里–玉里", "三民–瑞穗", "光復–壽豐"])
        // From Taitung's end, as a line of two tracks leaves it; each later
        // one from 130 short of its first station's stretch, each back on
        // the first 130 past its last's.
        let expectedA: [Double] = [laid.a, 49_670, 59_670, 79_670]
        let expectedB: [Double] = [5_330, 55_330, 65_330, 110_330]
        XCTAssertEqual(stretches.map(\.a), expectedA)
        XCTAssertEqual(stretches.map(\.b), expectedB)
        XCTAssertEqual(stretches.map(\.out), [laid.out, 100, 100, 100])
        for (before, after) in zip(stretches, stretches.dropFirst()) {
            XCTAssertLessThan(before.b + 30, after.a, "the first track alone between two stretches")
        }

        // Sold from Hualien, the same stretches the other way round.
        let reversed = try XCTUnwrap(profile.legs(alongEitherWay: Array(Self.taitungStops.reversed())))
        XCTAssertEqual(reversed, Array(legs.reversed()))
        let back = try XCTUnwrap(RealLineTrackProfile.secondTracks(
            legs: reversed, spans: spans.reversed().map { (length - $0.upperBound)...(length - $0.lowerBound) }, laid: laid, gap: 30, ramp: 100
        ))
        XCTAssertEqual(back.count, 4)
        for (forward, backward) in zip(stretches, back.reversed()) {
            XCTAssertEqual(forward.a, length - backward.b, accuracy: 1e-9)
            XCTAssertEqual(forward.b, length - backward.a, accuracy: 1e-9)
        }

        // The stations with the second track's platform: those of the four
        // runs between the line's ends, the cuts among them.
        let taitung = RealBranchLine(network: RealBranchLine.taitungNetwork, english: "Taitung Line", chinese: "臺東線", stops: Self.taitungStops)
        let withSecond = Self.taitungStops.filter { taitung.hasSecondTrack(at: $0) }
        XCTAssertEqual(withSecond, ["臺東", "山里", "東里", "玉里", "三民", "瑞穗", "光復", "萬榮", "鳳林", "南平", "林榮新光", "豐田", "壽豐"])
        XCTAssertTrue(taitung.isTaitungLine)
        XCTAssertTrue(taitung.isEasternTrunkLine)
        XCTAssertEqual(taitung.overtakeStations, ["玉里"])

        // A line of two runs, the second too close to the first: refused.
        let crowded = Array(spans.prefix(4))
        XCTAssertNil(RealLineTrackProfile.secondTracks(
            legs: [2, 1, 2], spans: [crowded[0], crowded[1], (crowded[1].upperBound + 100)...(crowded[1].upperBound + 500), crowded[3]],
            laid: laid, gap: 30, ramp: 100
        ))
    }

    /// The South-Link Line's stations, Fangliao first, as `tra.json` lists
    /// them.
    static let southLinkStops = ["枋寮", "加祿", "內獅", "枋山", "枋野", "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東"]

    /// Decision 1601: the South-Link Line's profile, single all its way
    /// but for Fangye to Dawu, the leg its measured sections give two
    /// tracks (`tra_track_sections.json`, the double stretch between the
    /// 中央號誌 and 古莊號誌 signal posts, ``TaiwanSouthLinkSpec``): one
    /// stretch of second track, Fangye and Dawu the cuts; its single
    /// stretches pass where their real tracks let them, never at Neishi.
    func testTheSouthLinkLineIsDeclaredAsItsSectionsAre() throws {
        let profile = RealLineTrackProfile.southLinkLine
        XCTAssertEqual(RealLineTrackProfile.declared(for: [RealBranchLine.southLinkLine])?.lines, [RealBranchLine.southLinkLine])
        XCTAssertEqual(profile.issues(stops: Self.southLinkStops), [])
        let legs = try XCTUnwrap(profile.legs(stops: Self.southLinkStops))
        XCTAssertEqual(legs, [1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1])
        XCTAssertEqual(profile.legs(alongEitherWay: Array(Self.southLinkStops.reversed())), Array(legs.reversed()))
        XCTAssertEqual(RealLineTrackProfile.doubleRuns(of: legs), [4...5], "枋野–大武")
        XCTAssertEqual(profile.cuts(stops: Self.southLinkStops).map(\.name), ["枋野", "大武"])
        // As the measured sections have each leg.
        let sections = try XCTUnwrap(JSONSerialization.jsonObject(with: BundledRealData.file("tra_track_sections", "json")) as? [String: Any])
        let pairs = try XCTUnwrap(sections["pairs"] as? [String: [String: Any]])
        for (leg, (west, east)) in zip(legs, zip(Self.southLinkStops, Self.southLinkStops.dropFirst())) {
            let key = [west, east].sorted().joined(separator: "|")
            XCTAssertEqual(try XCTUnwrap(pairs[key]?["tracks"] as? Int, key), leg, key)
        }
        // And as the line's spec has its one double stretch, between the
        // two signal posts on the leg from Fangye to Dawu.
        let double = TaiwanSouthLinkSpec.segments.filter(\.isDoubleTrack)
        XCTAssertEqual(double.map(\.from), ["中央號誌"])
        XCTAssertEqual(double.map(\.to), ["古莊號誌"])
        let points = TaiwanSouthLinkSpec.locations.map(\.name)
        let fangye = try XCTUnwrap(points.firstIndex(of: "枋野")), dawu = try XCTUnwrap(points.firstIndex(of: "大武"))
        XCTAssertTrue(points[fangye...dawu].contains("中央號誌") && points[fangye...dawu].contains("古莊號誌"))

        let runs = try XCTUnwrap(BundledRealData.railways().branchRuns[RealBranchLine.southLinkNetwork], "on sale (decision 1601)")
        XCTAssertEqual(runs.stops, Self.southLinkStops, "sold from Fangliao, the profile's order")
        XCTAssertEqual(
            profile.passingStops(stops: Self.southLinkStops, tracks: runs.tracks).map { Self.southLinkStops[$0] },
            ["枋寮", "加祿", "枋山", "枋野", "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東"]
        )
        XCTAssertEqual(runs.tracks["內獅"], 1, "no passing at Neishi")

        let southLink = RealBranchLine(network: RealBranchLine.southLinkNetwork, english: "South-Link Line", chinese: "南迴線", stops: Self.southLinkStops)
        XCTAssertFalse(southLink.isDoubleTrack, "mixed: neither all double nor all single")
        XCTAssertTrue(southLink.isSouthLinkLine)
        XCTAssertTrue(southLink.isEasternTrunkLine)
        XCTAssertEqual(southLink.overtakeStations, [])
        XCTAssertEqual(southLink.trackLegs(stops: southLink.stops), legs)
        XCTAssertEqual(Self.southLinkStops.filter { southLink.hasSecondTrack(at: $0) }, ["枋野", "大武"])
    }
}
