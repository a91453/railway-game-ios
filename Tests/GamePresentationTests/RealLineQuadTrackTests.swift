import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1307 (QUAD-TRACK-PHASE2A-ENGINE): a real line laid on four
/// main tracks: its specification, its stations' cross-sections, its
/// geometry, and a made-up four-track line (no real data) laid and run
/// through the purchase's own build, both with the fast trains outside
/// and inside.
///
/// The made-up line: a straight way 6.8 km long, stations A, B, C and D
/// 2 km apart (A 400 m from its start). B is a changeover station with
/// two islands; C a small station whose fast tracks have no platform
/// (one island between the stopping tracks with the fast trains outside,
/// side platforms with them inside); A and D the ends, with two islands
/// and a ladder of crossovers where the trains turn back. The stopping
/// run leaves A at 00:10 and stands at C for five minutes; the fast run
/// leaves at 00:13 and passes C while it stands there.
final class RealLineQuadTrackTests: XCTestCase {
    static let metre = RealLineAcquisition.metre
    static let names = ["A", "B", "C", "D"]
    static let at = [400.0, 2_400, 4_400, 6_400].map { $0 * metre }
    static let line = "test:QUAD"

    static func spec(express: ExpressSide, changeoverAtB: Bool = true, line: String = line) -> QuadTrackSpec {
        QuadTrackSpec(
            line: line, express: express, from: "A", to: "D",
            stations: [
                QuadStationSpec(name: "A", form: .twinIslands),
                QuadStationSpec(name: "B", form: .twinIslands, changeover: changeoverAtB),
                QuadStationSpec(name: "C", form: express == .outer ? .localIsland : .localSides, expressPlatforms: .closed),
                QuadStationSpec(name: "D", form: .twinIslands),
            ],
            depotLane: express == .outer ? .express : .local, lanes: ["快速": .express]
        )
    }

    static let path = WorldPath([WorldVector(x: 8_192, y: 65_536), WorldVector(x: 8_192 + 6_800 * metre, y: 65_536)])

    // MARK: - The specification

    func testATrackProfileTakesFourTracksButNotThree() {
        let stops = ["P", "A", "B", "C", "D", "Q"]
        let spec = Self.spec(express: .outer)
        let four = RealLineTrackProfile(lines: [Self.line], segments: [
            TrackSegmentSpec(from: "P", to: "A", tracks: 2), TrackSegmentSpec(from: "A", to: "D", tracks: 4), TrackSegmentSpec(from: "D", to: "Q", tracks: 2),
        ])
        XCTAssertEqual(four.issues(stops: stops, quad: .some(spec)), [])
        XCTAssertEqual(four.legs(stops: stops, quad: .some(spec)), [2, 4, 4, 4, 2])
        XCTAssertEqual(four.cuts(stops: stops).count, 0, "no spec declared for the line: the profile does not fit")
        QuadTrackSpec.$injected.withValue([spec]) {
            XCTAssertEqual(four.issues(stops: stops), [], "the declared spec, by default")
            XCTAssertEqual(four.cuts(stops: stops).map(\.name), ["A", "D"], "four tracks come down to two at each end of the stretch")
        }
        // Three tracks are refused; four with no spec, or a spec over
        // other stations, too; four never meets one.
        let three = RealLineTrackProfile(lines: [Self.line], segments: [TrackSegmentSpec(from: "P", to: "Q", tracks: 3)])
        XCTAssertEqual(three.issues(stops: stops, quad: .some(nil)), [.tracks(3, from: "P", to: "Q")])
        XCTAssertEqual(four.issues(stops: stops, quad: .some(nil)), [.noQuadSpec(from: "A", to: "D")])
        let shorter = RealLineTrackProfile(lines: [Self.line], segments: [
            TrackSegmentSpec(from: "P", to: "A", tracks: 2), TrackSegmentSpec(from: "A", to: "C", tracks: 4), TrackSegmentSpec(from: "C", to: "Q", tracks: 2),
        ])
        XCTAssertEqual(shorter.issues(stops: stops, quad: .some(spec)), [.noQuadSpec(from: "A", to: "C")])
        let single = RealLineTrackProfile(lines: [Self.line], segments: [
            TrackSegmentSpec(from: "P", to: "A", tracks: 1), TrackSegmentSpec(from: "A", to: "D", tracks: 4), TrackSegmentSpec(from: "D", to: "Q", tracks: 2),
        ])
        XCTAssertEqual(single.issues(stops: stops, quad: .some(spec)), [.quadMeetsSingle(at: "A")])
        // Every line sold keeps its profile but the JR Kyoto and Kobe Lines
        // (decision 2549).
        XCTAssertEqual(QuadTrackSpec.declared.map(\.line), ["jrwest:A"])
        XCTAssertEqual(QuadTrackSpec.declared(of: "jrwest:A"), .kyotoKobe)
        XCTAssertNil(QuadTrackSpec.declared(of: "jrkyushu:NP"))
    }

    func testASpecSaysWhatIsWrongWithIt() {
        let stops = ["P", "A", "B", "C", "D", "Q"]
        XCTAssertEqual(Self.spec(express: .outer).issues(stops: stops), [])
        XCTAssertEqual(Self.spec(express: .inner).issues(stops: stops), [])
        XCTAssertEqual(Self.spec(express: .outer).issues(stops: ["A", "B", "D"]), ["C is not a station from A to D"])
        let reversed = QuadTrackSpec(line: Self.line, express: .outer, from: "A", to: "D", stations: Self.spec(express: .outer).stations.reversed(), depotLane: .express)
        XCTAssertEqual(reversed.issues(stops: stops), ["its stations are not in the line's order"])
        XCTAssertEqual(Self.spec(express: .outer).issues(stops: ["D", "C", "B", "A"]), ["A does not come before D"])
        XCTAssertEqual(Self.spec(express: .outer).issues(stops: ["B", "C", "D"]), ["A is not a station of the line"])
        // A form the express side cannot have.
        let wrong = QuadTrackSpec(line: Self.line, express: .inner, from: "A", to: "B", stations: [
            QuadStationSpec(name: "A", form: .localIsland), QuadStationSpec(name: "B", form: .twinIslands),
        ], depotLane: .local)
        XCTAssertEqual(wrong.issues(stops: stops), ["A: one island between the stopping tracks needs the fast trains outside"])
        // The depot's lane must be the outer pair's.
        let depot = QuadTrackSpec(line: Self.line, express: .outer, from: "A", to: "D", stations: Self.spec(express: .outer).stations, depotLane: .local)
        XCTAssertEqual(depot.issues(stops: stops), ["the depot's leads would cross the express track"])
        // Not both four tracks and a shared corridor on one line.
        let guest = SharedCorridorSpec.airportExpressOnTungChung
        for line in [guest.line, guest.host] {
            let shared = QuadTrackSpec(line: line, express: .outer, from: "A", to: "D", stations: Self.spec(express: .outer).stations, depotLane: .express)
            XCTAssertEqual(shared.issues(stops: stops), ["\(line) also runs on, or carries, a shared corridor"])
        }
        // A station of its own tracks.
        let own = QuadTrackSpec(line: Self.line, express: .outer, from: "A", to: "B", stations: [
            QuadStationSpec(name: "A", form: .perStation([
                QuadTrack(offset: 0, lane: .local, up: false, platform: true), QuadTrack(offset: -3 * Self.metre, lane: .local, up: true, platform: true),
            ])),
            QuadStationSpec(name: "B", form: .twinIslands),
        ], depotLane: .express)
        XCTAssertEqual(own.issues(stops: stops), [
            "A: 2 tracks, not 4", "A: not one express track down", "A: not one express track up", "A: two tracks 3 m apart",
        ])
        XCTAssertEqual(Self.spec(express: .outer).lane(ofKind: "快速"), .express)
        XCTAssertEqual(Self.spec(express: .outer).lane(ofKind: "普通"), .local)
    }

    // MARK: - Cross-sections

    func testEveryFormKeepsItsTracksApartWhicheverPairIsFast() {
        let forms: [QuadPlatformForm] = [.through, .localIsland, .localSides, .twinIslands, .tripleIslands, .expressCentreIsland]
        let s = QuadGeometry.spacing, island = QuadGeometry.island
        XCTAssertEqual(s, 5 * Self.metre)
        XCTAssertEqual(island, 11 * Self.metre)
        for express in [ExpressSide.outer, .inner] {
            for form in forms {
                let label = "\(form), \(express)"
                let section = QuadCrossSection.of(form, express: express)
                XCTAssertEqual(section.problems, [], label)
                let offsets = section.tracks.map(\.offset)
                XCTAssertEqual(offsets, offsets.sorted(by: >), "right to left: \(label)")
                for (a, b) in zip(offsets, offsets.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(a - b, Double(RailwayNetwork.trackSpacing), label)
                    XCTAssertTrue(a - b == s || a - b == island, "the line's spacing, or an island's: \(label)")
                }
                // The old double track stands where it did: its first
                // track at 0 and its second to the left; the stopping
                // pair with the fast trains outside, the fast pair with
                // them inside.
                let old = section.tracks[1...2]
                XCTAssertEqual(old.map(\.offset).first, 0, label)
                XCTAssertTrue(old.allSatisfy { $0.lane == (express == .outer ? .local : .express) }, label)
                XCTAssertEqual(section.tracks.map(\.up), [false, false, true, true], label)
                XCTAssertEqual(section.extent, offsets.last!...max(0, offsets.first!), label)
                // An island between two tracks: both have platforms, 11 m
                // apart.
                for (a, b) in zip(section.tracks, section.tracks.dropFirst()) where a.offset - b.offset == island {
                    XCTAssertTrue(a.platform || b.platform, "an island's width for a platform: \(label)")
                }
            }
        }
        let outer = QuadCrossSection.of(.twinIslands, express: .outer)
        XCTAssertEqual(outer.tracks.map(\.offset), [11, 0, -5, -16].map { $0 * Self.metre })
        XCTAssertEqual(outer.tracks.map(\.lane), [.express, .local, .local, .express])
        let inner = QuadCrossSection.of(.twinIslands, express: .inner)
        XCTAssertEqual(inner.tracks.map(\.lane), [.local, .express, .express, .local])
        // One island between the stopping tracks, outside fast tracks with
        // none; side platforms; the fast tracks' island in the middle.
        let local = QuadCrossSection.of(.localIsland, express: .outer)
        XCTAssertEqual(local.tracks.map(\.offset), [5, 0, -11, -16].map { $0 * Self.metre })
        XCTAssertEqual(local.tracks.map(\.platform), [false, true, true, false])
        XCTAssertEqual(QuadCrossSection.of(.localSides, express: .inner).tracks.map(\.platform), [true, false, false, true])
        XCTAssertEqual(QuadCrossSection.of(.expressCentreIsland, express: .inner).tracks.map(\.offset), [5, 0, -11, -16].map { $0 * Self.metre })
        XCTAssertEqual(QuadCrossSection.of(.tripleIslands, express: .outer).tracks.map(\.offset), [11, 0, -11, -22].map { $0 * Self.metre })
        // The forms a side cannot have are laid as the nearest it can.
        XCTAssertEqual(QuadCrossSection.of(.localIsland, express: .inner), QuadCrossSection.of(.localSides, express: .inner))
        XCTAssertEqual(QuadCrossSection.of(.expressCentreIsland, express: .outer), QuadCrossSection.of(.twinIslands, express: .outer))
        // Closed fast platforms.
        let closed = QuadStationSpec(name: "X", form: .twinIslands, expressPlatforms: .closed).section(express: .outer)
        XCTAssertEqual(closed.tracks.map(\.platform), [false, true, true, false])
        XCTAssertEqual(QuadStationSpec(name: "X", form: .twinIslands, expressPlatforms: .peakOnly).section(express: .outer), outer)
        // The island widths' grades: the game's 11 m is the 8 m one.
        XCTAssertEqual(QuadGeometry.islandWidths.map { QuadGeometry.islandSpacing(width: $0) / Self.metre }, [9, 11, 13, 17])
        XCTAssertEqual(QuadGeometry.islandSpacing(width: 8 * Self.metre), QuadGeometry.island)
    }

    // MARK: - Geometry

    func testCrossoversRampsAndSpeeds() {
        let m = Self.metre
        XCTAssertEqual(QuadGeometry.crossoverStagger, 22 * m, "never closer than the game's turnouts")
        XCTAssertGreaterThanOrEqual(QuadGeometry.crossoverStagger, 6 * m)
        XCTAssertEqual(QuadGeometry.reach(offset: 0), 50 * m)
        XCTAssertEqual(QuadGeometry.reach(offset: 6 * m), 110 * m)
        XCTAssertEqual(QuadGeometry.reach(offset: -6 * m), 110 * m)
        XCTAssertEqual(QuadGeometry.reach(offset: 6 * m, within: 160 * m), 80 * m, "no more than half the stretch")
        // Scissors: 40 m at the least, longer with the spacing and the
        // radius, the diamond never too shallow.
        XCTAssertEqual(QuadGeometry.scissorsLength(spacing: 5 * m, radius: 50 * m), 40 * m)
        var last = 0.0
        for radius in stride(from: 100.0, through: 300, by: 25) {
            let length = QuadGeometry.scissorsLength(spacing: 5 * m, radius: radius * m)
            XCTAssertGreaterThan(length, last, "radius \(radius)")
            last = length
        }
        for spacing in [4.0, 5, 6, 8, 11] {
            XCTAssertGreaterThan(QuadGeometry.scissorsLength(spacing: (spacing + 1) * m, radius: 160 * m), QuadGeometry.scissorsLength(spacing: spacing * m, radius: 160 * m))
        }
        for spacing in [4.0, 5, 11] {
            for radius in [50.0, 160, 300, 1_000, 4_000] {
                let length = QuadGeometry.scissorsLength(spacing: spacing * m, radius: radius * m)
                XCTAssertGreaterThanOrEqual(QuadGeometry.diamondSine(spacing: spacing * m, length: length), NetworkDiamond.minimumSine - 1e-9, "\(spacing) m, R \(radius) m")
                XCTAssertGreaterThanOrEqual(length, 40 * m)
            }
        }
        // Speeds: a fast train passes a station at the main line's limit;
        // beside a platform, with no cant, slower.
        XCTAssertEqual(QuadGeometry.throughSpeedLimit(radius: 600 * m), CurveSpeedLimit.speed(radiusMetres: 600))
        XCTAssertEqual(QuadGeometry.throughSpeedLimit(radius: 600 * m), 105)
        XCTAssertEqual(QuadGeometry.platformSpeedLimit(radius: 600 * m), 60)
        XCTAssertEqual(QuadGeometry.platformSpeedLimit(radius: 30 * m), CurveSpeedLimit.lowest)
        XCTAssertNil(QuadGeometry.platformSpeedLimit(radius: 100_000 * m))
        for radius in [300.0, 600, 1_000, 4_000] {
            XCTAssertLessThan(QuadGeometry.platformSpeedLimit(radius: radius * m)!, QuadGeometry.throughSpeedLimit(radius: radius * m)!)
        }
    }

    // MARK: - The made-up line, laid and run

    static let cars = 4

    static func laying(express: ExpressSide, changeoverAtB: Bool = true) throws -> QuadTrackLaying {
        let length = RealBranchLine.platformLength(cars: cars, of: nil, real: false)
        return try XCTUnwrap(QuadTrackLaying.lay(Self.spec(express: express, changeoverAtB: changeoverAtB), stops: names, at: at, along: path, platformLength: length))
    }

    /// The stopping run and the fast run from A to D, of their lanes
    /// (by the laying's stops, A first), and back.
    static func runs(localLane: RunLane? = .local, expressLane: RunLane? = .express) -> [LineRun] {
        [
            LineRun(from: 0, to: 3, times: [
                LineRunTime(arrival: 600, departure: 600), LineRunTime(arrival: 1_200, departure: 1_260),
                LineRunTime(arrival: 1_860, departure: 2_400), LineRunTime(arrival: 3_000, departure: 3_000),
            ], lane: localLane),
            LineRun(from: 0, to: 3, times: [
                LineRunTime(arrival: 780, departure: 780), LineRunTime(arrival: 1_380, departure: 1_440), LineRunTime(arrival: 2_580, departure: 2_580),
            ], passes: [2], lane: expressLane),
        ]
    }

    /// With `noLanes`, the second train stands at D, on the stopping
    /// track its trains come in on there, as on a line whose runs have no
    /// lane nobody stands on a fast track.
    static func acquisition(_ laid: QuadTrackLaying, runs: [LineRun], noLanes: Bool = false) throws -> RealLineAcquisition {
        let length = RealBranchLine.platformLength(cars: cars, of: nil, real: false)
        var trains = [
            try XCTUnwrap(laid.start("Slow", lane: .local, atStart: true, length: length)),
            try XCTUnwrap(laid.start("Fast", lane: .express, atStart: true, length: length)),
        ]
        if noLanes { trains[1] = try XCTUnwrap(laid.start("Second", lane: .local, atStart: false, length: length)) }
        return RealLineAcquisition(
            realLine: line, pieces: laid.pieces, stops: laid.stops, platforms: laid.platforms, lineName: "Quad", color: nil, runs: runs,
            trains: trains, cars: cars, dailyRiders: 0, tiles: nil
        )
    }

    static func emptyWorld(keepLeft: Bool = true) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 524_288, height: 131_072),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)), clock: GameClock(speed: .normal)
        )
        world.setKeepLeft(keepLeft)
        try world.setTrafficControl(true)
        return world
    }

    static func laying(in world: GameWorld) -> RealLineLaying {
        RealLineLaying(world: world, railways: nil, traces: nil, language: .english, population: nil, places: nil, water: nil, coverage: nil, heights: nil)
    }

    static func built(
        express: ExpressSide, keepLeft: Bool = true, runs: [LineRun] = runs(), changeoverAtB: Bool = true, noLanes: Bool = false
    ) throws -> (world: GameWorld, laid: QuadTrackLaying) {
        let laid = try laying(express: express, changeoverAtB: changeoverAtB)
        var world = try emptyWorld(keepLeft: keepLeft)
        _ = try laying(in: world).build(acquisition(laid, runs: runs, noLanes: noLanes), in: &world)
        return (world, laid)
    }

    /// Each built edge's track, by lane and way; `nil` for a crossover.
    static func tracks(of laid: QuadTrackLaying, in world: GameWorld) -> (tracks: [TrackEdgeID: QuadTrackLaying.Track], crossovers: [TrackEdgeID: QuadTrackLaying.Crossover]) {
        // The pieces were built in order, each edge after the one before.
        var tracks: [TrackEdgeID: QuadTrackLaying.Track] = [:], crossovers: [TrackEdgeID: QuadTrackLaying.Crossover] = [:]
        var next = 1
        for (number, piece) in laid.pieces.enumerated() {
            for _ in piece.curves {
                let edge = TrackEdgeID.edge(next)
                next += 1
                if let lane = piece.lane, let up = piece.up { tracks[edge] = QuadTrackLaying.Track(lane: lane, up: up) }
                if let crossover = laid.crossovers.first(where: { $0.piece == number }) { crossovers[edge] = crossover }
            }
        }
        return (tracks, crossovers)
    }

    func testTheLineIsLaidOnFourTracksWithItsPlatformsAndCrossovers() throws {
        for express in [ExpressSide.outer, .inner] {
            let (world, laid) = try Self.built(express: express)
            let label = "\(express)"
            XCTAssertEqual(laid.tracks.count, 4, label)
            XCTAssertEqual(world.parallelTracks(between: StationID(rawValue: 2), and: StationID(rawValue: 3)), 4, label)
            let (tracks, crossovers) = Self.tracks(of: laid, in: world)
            XCTAssertEqual(Set(tracks.values).count, 4, label)
            XCTAssertEqual(crossovers.count, laid.crossovers.count, label)
            // Platforms: A, B and D on all four; C only on the stopping
            // tracks (its fast ones closed).
            let stations = world.lines.first!.stops.reversed() as [StationID]
            for (index, station) in stations.enumerated() {
                let lanes = world.network.platforms(of: station).compactMap { tracks[$0.edge] }
                XCTAssertEqual(lanes.count, index == 2 ? 2 : 4, "\(label): \(Self.names[index])")
                if index == 2 { XCTAssertTrue(lanes.allSatisfy { $0.lane == .local }, "\(label): no TrackPlatform on C's fast tracks") }
            }
            // Crossovers between a direction's two lanes only at the
            // changeover station (B) and the ends' ladders.
            let changing = laid.crossovers.filter { $0.from.lane != $0.to.lane && $0.from.up == $0.to.up }
            XCTAssertEqual(Set(changing.map(\.stop)), [0, 1, 3], label)
            XCTAssertEqual(laid.crossovers.filter { $0.stop == 1 }.count, 4, "two each way at B: \(label)")
            XCTAssertTrue(laid.crossovers.filter { $0.stop == 1 }.allSatisfy { $0.from.up == $0.to.up }, label)
            XCTAssertEqual(laid.crossovers.filter { $0.stop == 2 }, [], "none at C: \(label)")
            XCTAssertEqual(laid.crossovers.filter { $0.stop == 0 }.count, 3, label)
            XCTAssertEqual(laid.crossovers.filter { $0.stop == 3 }.count, 3, label)
            let noChange = try Self.laying(express: express, changeoverAtB: false)
            XCTAssertEqual(Set(noChange.crossovers.map(\.stop)), [0, 3], "with B no changeover, only the ends': \(label)")
            // Crossovers on a track never closer than the game's spacing.
            for (track, piece) in laid.tracks {
                let ends = laid.crossovers.flatMap { crossover -> [Double] in
                    let laidPiece = laid.pieces[crossover.piece]
                    return [laidPiece.start?.piece == piece ? laidPiece.distances.first : nil, laidPiece.end?.piece == piece ? laidPiece.distances.last : nil].compactMap(\.self)
                }.sorted()
                for (a, b) in zip(ends, ends.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(b - a, QuadGeometry.crossoverStagger - 1, "\(label): \(track)")
                }
            }
        }
    }

    func testEachLegNamesItsLanesWholeWay() throws {
        for express in [ExpressSide.outer, .inner] {
            let (world, laid) = try Self.built(express: express)
            let (tracks, _) = Self.tracks(of: laid, in: world)
            let line = try XCTUnwrap(world.lines.first)
            let label = "\(express)"
            // By the line's stops: D (0), C, B, A (3); the line runs down
            // the way.
            for preference in line.routePreferences {
                let lane = preference.lane ?? .local
                let up = preference.to < preference.from
                let leg = "\(label): \(preference.from)→\(preference.to) \(preference.lane?.rawValue ?? "none")"
                XCTAssertEqual(tracks[preference.platform.edge], QuadTrackLaying.Track(lane: lane, up: up), leg)
                XCTAssertFalse(preference.tracks.isEmpty, "a whole way: \(leg)")
                XCTAssertEqual(preference.tracks.last?.edge, preference.platform.edge, leg)
                let atEnd = preference.from == 0 || preference.from == line.stops.count - 1
                let starts = tracks[preference.tracks[0].edge]
                XCTAssertEqual(starts, QuadTrackLaying.Track(lane: lane, up: atEnd ? !up : up), "from the platform it stands at: \(leg)")
                // Off its lane's track only at an end's ladder.
                if !atEnd {
                    XCTAssertTrue(preference.tracks.allSatisfy { tracks[$0.edge] == QuadTrackLaying.Track(lane: lane, up: up) }, "on its own track all the way: \(leg)")
                }
            }
            // Every leg between neighbours: one for each lane and one of
            // none, but into C's closed fast platforms; the fast run's leg
            // past C, of its lane.
            let neighbours = line.routePreferences.filter { abs($0.to - $0.from) == 1 }
            XCTAssertEqual(neighbours.filter { $0.lane == nil }.count, 6, label)
            XCTAssertEqual(neighbours.filter { $0.lane == .local }.count, 6, label)
            XCTAssertEqual(neighbours.filter { $0.lane == .express }.count, 2, "none into C nor out of it: \(label)")
            XCTAssertEqual(line.routePreferences.filter { abs($0.to - $0.from) == 2 }.map { [$0.from, $0.to] }, [[2, 0]], "B past C to D: \(label)")
            XCTAssertEqual(line.routePreferences.first { abs($0.to - $0.from) == 2 }?.lane, .express, label)
            // A leg of no lane is the stopping lane's way.
            for preference in neighbours where preference.lane == nil {
                let local = try XCTUnwrap(neighbours.first { $0.from == preference.from && $0.to == preference.to && $0.lane == .local })
                XCTAssertEqual(preference.tracks, local.tracks, label)
                XCTAssertEqual(preference.platform, local.platform, label)
            }
            // The runs keep their lanes, turned with the stops.
            XCTAssertEqual(line.runs.map(\.lane), [.local, .express], label)
            XCTAssertEqual(line.runs.map(\.passes), [[], [1]], label)
        }
    }

    /// The fast train passes the stopping train standing at C, each on its
    /// own tracks, keeping left or not, with no wait planned and no
    /// deadlock, whichever pair is fast.
    func testEachLaneRunsOnItsOwnTracksAndTheFastTrainPasses() throws {
        for express in [ExpressSide.outer, .inner] {
            for keepLeft in [true, false] {
                let label = "\(express), keepLeft \(keepLeft)"
                var (world, laid) = try Self.built(express: express, keepLeft: keepLeft)
                let (tracks, crossovers) = Self.tracks(of: laid, in: world)
                let slow = TrainID(rawValue: 1), fast = TrainID(rawValue: 2)
                let c = world.lines.first!.stops[1]
                world.setSpeed(.x1)
                var slowTracks: Set<QuadTrackLaying.Track> = [], fastTracks: Set<QuadTrackLaying.Track> = []
                var slowCrossovers: Set<Int> = [], fastCrossovers: Set<Int> = []
                var passed = false
                // Past A's ladder: from their call at B on.
                let b = world.lines.first!.stops[2]
                var slowPastB = false, fastPastB = false
                for second in 1...3_100 {
                    try world.advance(ticks: 10)
                    if world.stationsStoppedAt(by: slow) == [b] { slowPastB = true }
                    if world.stationsStoppedAt(by: fast) == [b] { fastPastB = true }
                    if slowPastB, case .onEdge(let traversal, _)? = world.train(id: slow)?.position {
                        if let track = tracks[traversal.edge] { slowTracks.insert(track) }
                        if let crossover = crossovers[traversal.edge] { slowCrossovers.insert(crossover.stop) }
                    }
                    if fastPastB, case .onEdge(let traversal, _)? = world.train(id: fast)?.position {
                        if let track = tracks[traversal.edge] { fastTracks.insert(track) }
                        if let crossover = crossovers[traversal.edge] { fastCrossovers.insert(crossover.stop) }
                    }
                    if case .onEdge(let traversal, _)? = world.train(id: fast)?.position, tracks[traversal.edge]?.lane == .express,
                       world.stationsStoppedAt(by: slow) == [c] { passed = true }
                    if second % 60 == 0 {
                        XCTAssertEqual(world.scheduledTrafficWaits().filter { $0.kind == .overtake }, [], "\(label), second \(second)")
                        XCTAssertEqual(world.deadlockedTrains(), [], "\(label), second \(second)")
                    }
                }
                let d = world.lines.first!.stops[0]
                XCTAssertEqual(world.stationsStoppedAt(by: slow), [d], label)
                XCTAssertEqual(world.stationsStoppedAt(by: fast), [d], label)
                // From B on (past A's ladder, where they turn from their
                // lane's down track to its up one), each on its own up
                // track only, over no crossover, B's changeover ones too.
                XCTAssertEqual(slowTracks, [QuadTrackLaying.Track(lane: .local, up: true)], label)
                XCTAssertEqual(fastTracks, [QuadTrackLaying.Track(lane: .express, up: true)], label)
                XCTAssertEqual(slowCrossovers, [], label)
                XCTAssertEqual(fastCrossovers, [], label)
                XCTAssertTrue(passed, "the fast train passes C while the stopping train stands there: \(label)")
            }
        }
    }

    /// Runs of no lane (and so a train sent empty) take the stopping
    /// lane's way: from B on (past the ends' ladders), on the stopping
    /// tracks only, each way.
    func testRunsOfNoLaneKeepToTheStoppingTracks() throws {
        for express in [ExpressSide.outer, .inner] {
            // The stopping run from A, and a run from D past C to A.
            let runs = [
                Self.runs(localLane: nil)[0],
                LineRun(from: 3, to: 0, times: [
                    LineRunTime(arrival: 780, departure: 780), LineRunTime(arrival: 1_920, departure: 1_980), LineRunTime(arrival: 2_580, departure: 2_580),
                ], passes: [2]),
            ]
            var (world, laid) = try Self.built(express: express, runs: runs, noLanes: true)
            let (tracks, _) = Self.tracks(of: laid, in: world)
            world.setSpeed(.x1)
            var seen: Set<QuadTrackLaying.Track> = []
            let b = world.lines.first!.stops[2]
            var pastB: Set<TrainID> = []
            for _ in 1...3_100 {
                try world.advance(ticks: 10)
                for id in [TrainID(rawValue: 1), TrainID(rawValue: 2)] {
                    if world.stationsStoppedAt(by: id) == [b] { pastB.insert(id) }
                    guard pastB.contains(id), case .onEdge(let traversal, _)? = world.train(id: id)?.position, let track = tracks[traversal.edge] else { continue }
                    seen.insert(track)
                }
            }
            XCTAssertEqual(pastB.count, 2, "\(express)")
            XCTAssertEqual(seen, [QuadTrackLaying.Track(lane: .local, up: true), QuadTrackLaying.Track(lane: .local, up: false)], "\(express)")
            let line = try XCTUnwrap(world.lines.first)
            XCTAssertEqual(world.stationsStoppedAt(by: TrainID(rawValue: 1)), [line.stops[0]], "\(express)")
            XCTAssertEqual(world.stationsStoppedAt(by: TrainID(rawValue: 2)), [line.stops[3]], "\(express)")
            XCTAssertEqual(world.deadlockedTrains(), [], "\(express)")
        }
    }

    func testTheLineIsTakenUpAndBoughtAgainCleanly() throws {
        for express in [ExpressSide.outer, .inner] {
            let (first, laid) = try Self.built(express: express)
            let label = "\(express)"
            var world = first
            let record = try XCTUnwrap(world.acquisition(of: Self.line))
            let track = try XCTUnwrap(record.track)
            XCTAssertEqual(Set(track), Set(first.network.edges.map(\.id)), label)
            let line = try XCTUnwrap(record.line)
            let trains = world.lines.first!.assignedTrains
            try world.removeLine(line)
            for train in trains {
                if world.train(id: train)?.position != nil { try world.unplaceTrain(train) }
                try world.sellTrain(train)
            }
            let clearing = try XCTUnwrap(RealLineClearing.clearing(in: world, taking: track, shared: false))
            _ = try Self.laying(in: world).build(Self.acquisition(laid, runs: Self.runs()).clearing(clearing), in: &world)
            XCTAssertEqual(world.network.edges.count, first.network.edges.count, label)
            XCTAssertEqual(world.network.nodes.count, first.network.nodes.count, label)
            XCTAssertEqual(world.network.platforms.count, first.network.platforms.count, label)
            XCTAssertEqual(world.lines.count, 1, label)
            XCTAssertEqual(world.lines.first?.routePreferences.count, first.lines.first?.routePreferences.count, label)
        }
    }

    // MARK: - Beside other lines and depots

    func testAStationOfFourTracksIsKeptClearOfByLinesBoughtBesideIt() {
        let line = RealBranchLine(network: "QUAD", english: "Quad", chinese: "四股", stops: ["A", "B", "C", "D"], system: "test")
        let layout = RealLineLayout.branch
        let through = RealLineLaying.throughStationExtent(of: line, name: "B", tracks: 2, overtakes: false, layout: layout)
        let end = RealLineLaying.endStationExtent(of: line, name: "A", tracks: 2, layout: layout)
        XCTAssertNil(RealLineLaying.quadStationExtent(of: Self.line, name: "B"))
        for express in [ExpressSide.outer, .inner] {
            QuadTrackSpec.$injected.withValue([Self.spec(express: express)]) {
                let b = RealLineLaying.throughStationExtent(of: line, name: "B", tracks: 2, overtakes: false, layout: layout)
                XCTAssertEqual(b, QuadCrossSection.of(.twinIslands, express: express).extent, "\(express)")
                XCTAssertTrue(b.contains(through.lowerBound) && b.contains(through.upperBound), "wider than two tracks: \(express)")
                XCTAssertEqual(RealLineLaying.endStationExtent(of: line, name: "A", tracks: 2, layout: layout), b)
                XCTAssertEqual(RealLineLaying.throughStationExtent(of: line, name: "C", tracks: 2, overtakes: false, layout: layout),
                               Self.spec(express: express).stations[2].section(express: express).extent)
            }
        }
        // Without a spec, as before.
        XCTAssertEqual(RealLineLaying.throughStationExtent(of: line, name: "B", tracks: 2, overtakes: false, layout: layout), through)
        XCTAssertEqual(RealLineLaying.endStationExtent(of: line, name: "A", tracks: 2, layout: layout), end)
    }

    func testASharedCorridorIsNotJoinedOntoAFourTrackHost() {
        let guest = SharedCorridorSpec.airportExpressOnTungChung
        XCTAssertEqual(RealLineLaying.corridorSpecs(of: guest.line).map(\.host), [guest.host])
        let host = QuadTrackSpec(
            line: guest.host, express: .outer, from: "A", to: "D", stations: Self.spec(express: .outer).stations, depotLane: .express
        )
        QuadTrackSpec.$injected.withValue([host]) {
            XCTAssertEqual(RealLineLaying.corridorSpecs(of: guest.line), [], "the guest lays its own track")
        }
        XCTAssertEqual(RealLineLaying.corridorSpecs(of: Self.line), [])
    }

    func testADepotLeadLeavesTheOutermostTrackOfItsLane() throws {
        let reach = RealLineDepotLayout.armReach
        // Without four tracks, as before.
        XCTAssertEqual(RealLineDepotLayout.footOffset(onFirst: true), reach)
        XCTAssertEqual(RealLineDepotLayout.footOffset(onFirst: false), -HighSpeedDemo.trackOffset - reach)
        for express in [ExpressSide.outer, .inner] {
            let laid = try Self.laying(express: express)
            let spec = Self.spec(express: express)
            let lane = spec.depotLane
            let right = try XCTUnwrap(RealLineDepotLayout.quadLead(of: spec, onFirst: true, pieces: laid.tracks))
            let left = try XCTUnwrap(RealLineDepotLayout.quadLead(of: spec, onFirst: false, pieces: laid.tracks))
            XCTAssertEqual(right.piece, laid.tracks[QuadTrackLaying.Track(lane: lane, up: false)], "\(express)")
            XCTAssertEqual(left.piece, laid.tracks[QuadTrackLaying.Track(lane: lane, up: true)], "\(express)")
            XCTAssertEqual(right.offset, 5 * Self.metre)
            XCTAssertEqual(left.offset, -10 * Self.metre)
            XCTAssertEqual(RealLineDepotLayout.footOffset(onFirst: true, quad: right), 5 * Self.metre + reach, "beyond all four: \(express)")
            XCTAssertEqual(RealLineDepotLayout.footOffset(onFirst: false, quad: left), -10 * Self.metre - reach, "beyond all four: \(express)")
            // Not the inner pair's: its lead would cross the outer track.
            let inside = QuadTrackSpec(line: Self.line, express: express, from: "A", to: "D", stations: spec.stations, depotLane: lane == .local ? .express : .local)
            XCTAssertNil(RealLineDepotLayout.quadLead(of: inside, onFirst: true, pieces: laid.tracks), "\(express)")
        }
    }

    // MARK: - Lanes carried through the purchase's other preferences

    /// A network whose station 1 has three platforms, one of another line's.
    static func otherLineAtTheStation() -> RailwayNetwork {
        var world = try! GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 1_000_000_000))
        for y in [Int64(8_192), 8_512, 8_832] {
            let a = try! world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: y)), b = try! world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: y))
            _ = try! world.buildTrackEdge(from: a, to: b)
        }
        _ = try! world.buildStation(named: "S", at: PlanPoint(x: 10_000, y: 12_000))
        _ = try! world.buildStation(named: "T", at: PlanPoint(x: 10_000, y: 20_000))
        for edge in 1...3 { try! world.addTrackPlatform(StationID(rawValue: 1), on: .edge(edge), from: 0, to: 100) }
        return world.network
    }

    func testPreferencesRebuiltByThePurchaseKeepTheirLane() {
        let p = TrackPlatform(station: StationID(rawValue: 1), edge: .edge(1), start: 0, end: 100)
        let q = TrackPlatform(station: StationID(rawValue: 1), edge: .edge(2), start: 0, end: 100)
        let r = TrackPlatform(station: StationID(rawValue: 2), edge: .edge(3), start: 0, end: 100)
        let preferences = [
            LineRoutePreference(from: 0, to: 1, platform: p),
            LineRoutePreference(from: 0, to: 1, platform: q, lane: .express),
            LineRoutePreference(from: 1, to: 2, platform: r, lane: .express),
        ]
        // Standing alternates (decision 1147).
        let runs = [LineRun(from: 0, to: 2, times: [LineRunTime(arrival: 0, departure: 0), LineRunTime(arrival: 60, departure: 60), LineRunTime(arrival: 120, departure: 120)])]
        let standing = RealLineLaying.standingAlternates(of: runs, preferences: preferences, platformsOf: [1: [p, q]], stops: 3)
        XCTAssertEqual(standing.map(\.lane), [nil, .express, .express])
        // Legs past a station, by the run's lane.
        let express = [LineRun(from: 0, to: 2, times: [LineRunTime(arrival: 0, departure: 0), LineRunTime(arrival: 120, departure: 120)], passes: [1], lane: .express)]
        let legs = RealLineLaying.passingLegs(of: express, preferences: preferences + [LineRoutePreference(from: 1, to: 2, platform: r)])
        XCTAssertEqual(legs.map(\.lane), [.express])
        XCTAssertEqual(legs.map(\.platform), [r])
        let none = RealLineLaying.passingLegs(of: [LineRun(from: 0, to: 2, times: express[0].times, passes: [1])],
                                              preferences: preferences + [LineRoutePreference(from: 1, to: 2, platform: r)])
        XCTAssertEqual(none.map(\.lane), [nil], "a run of no lane, the leg of no lane's")
        // Kept to its own platforms (decision 1281): the station's other
        // line's platform makes each a list, its lane kept.
        let kept = RealLineLaying.keptToOwnPlatforms(preferences, stops: [StationID(rawValue: 1), StationID(rawValue: 1), StationID(rawValue: 2)], in: Self.otherLineAtTheStation())
        XCTAssertEqual(kept.map(\.lane), [nil, .express, .express])
    }
}

// MARK: - Decision 1334, section-by-section specifications

extension RealLineQuadTrackTests {
    func testChangesIncludeBothMergesAndReorderings() throws {
        let stops = ["A", "B", "C", "D", "E", "F", "G", "H", "I"]
        let outer = QuadTrackOrder.directional(.outer), inner = QuadTrackOrder.directional(.inner)
        let byLine = QuadTrackOrder.byLine(left: .express)
        let profile = RealLineTrackProfile(lines: [Self.line], segments: [
            .init(from: "A", to: "B", tracks: 1),
            .init(from: "B", to: "C", tracks: 2),
            .init(from: "C", to: "D", order: outer),
            .init(from: "D", to: "E", order: outer),
            .init(from: "E", to: "F", order: inner),
            .init(from: "F", to: "G", order: byLine),
            .init(from: "G", to: "H", order: outer),
            .init(from: "H", to: "I", tracks: 2),
        ])
        XCTAssertEqual(profile.issues(stops: stops), [])
        XCTAssertEqual(profile.legs(stops: stops), [1, 2, 4, 4, 4, 4, 4, 2])
        XCTAssertEqual(profile.cuts(stops: stops).map(\.name), ["B", "C", "H"])
        XCTAssertEqual(profile.quadChanges(stops: stops), [
            .init(stop: 2, kind: .split(outer)),
            .init(stop: 4, kind: .reorder(from: outer, to: inner)),
            .init(stop: 5, kind: .reorder(from: inner, to: byLine)),
            .init(stop: 6, kind: .reorder(from: byLine, to: outer)),
            .init(stop: 7, kind: .merge(outer)),
        ])
        let at = stops.indices.map { Double($0) * 800 * Self.metre }
        let turns = profile.transitions(stops: stops, at: at, on: Self.path, clear: 40 * Self.metre, ramp: 100 * Self.metre)
        XCTAssertEqual(turns.map { $0.cut.name }, ["B"])
        let second = profile.secondTrack(stops: stops, at: at, on: Self.path, offset: -5 * Self.metre, clear: 40 * Self.metre, ramp: 100 * Self.metre)
        XCTAssertEqual(second.map(\.from), [try XCTUnwrap(turns.first).turnout, at[7]])
        XCTAssertEqual(second.map(\.to), [at[2], Self.path.length])
        XCTAssertEqual(second.map(\.joinsAtStart), [true, false])
        XCTAssertEqual(second.map(\.joinsAtEnd), [false, false])
    }

    func testInvalidSectionsCannotProduceChanges() {
        func reject(_ segments: [TrackSegmentSpec], _ issue: RealLineTrackProfile.Issue, stops: [String] = RealLineQuadTrackTests.names) {
            let profile = RealLineTrackProfile(lines: [Self.line], segments: segments)
            XCTAssertTrue(profile.issues(stops: stops).contains(issue))
            XCTAssertNil(profile.legs(stops: stops))
            XCTAssertNil(profile.quadChanges(stops: stops))
        }
        let first = TrackSegmentSpec(from: "A", to: "B", order: .directional(.outer))
        reject([first, .init(from: "B", to: "D", tracks: 3)], .tracks(3, from: "B", to: "D"))
        reject([first, .init(from: "B", to: "D", tracks: 4)], .noQuadSpec(from: "B", to: "D"))
        reject([first, .init(from: "B", to: "D", tracks: 1)], .quadMeetsSingle(at: "B"))
        reject([first, .init(from: "C", to: "D", order: .directional(.inner))], .notContiguous(after: "B", next: "C"))
        reject([first, .init(from: "A", to: "D", order: .directional(.inner))], .notContiguous(after: "B", next: "A"))
        reject([first, .init(from: "B", to: "A", order: .directional(.inner))], .backwards(from: "B", to: "A"))
        reject([first, .init(from: "B", to: "X", order: .directional(.inner))], .unknownStation("X"))
        reject([first], .duplicateStation("B"), stops: ["A", "B", "B"])
    }

    func testCentredSectionsKeepPhysicalRolesAcrossChanges() {
        let ed = QuadTrackLaying.Track(lane: .express, up: true), eu = QuadTrackLaying.Track(lane: .express, up: false)
        let ld = QuadTrackLaying.Track(lane: .local, up: true), lu = QuadTrackLaying.Track(lane: .local, up: false)
        XCTAssertEqual(QuadTrackOrder.directional(.outer).slots, [ed, ld, lu, eu])
        XCTAssertEqual(QuadTrackOrder.directional(.inner).slots, [ld, ed, eu, lu])
        XCTAssertEqual(QuadTrackOrder.byLine(left: .express).slots, [ed, eu, ld, lu])
        XCTAssertEqual(QuadTrackOrder.byLine(left: .local).slots, [ld, lu, ed, eu])
        XCTAssertEqual(QuadSection.singleIsland.centres, [-13, -8, 3, 8])
        XCTAssertEqual(QuadSection.twinIslands.centres, [-16, -5, 0, 11])
        XCTAssertEqual(QuadSection.tripleIslands.centres, [-19, -8, 3, 14])
        XCTAssertEqual(QuadSection.singleIsland.offset(of: eu, in: .directional(.outer)), 8)
        XCTAssertEqual(QuadSection.singleIsland.offset(of: eu, in: .directional(.inner)), 3)
        XCTAssertEqual(QuadSection.singleIsland.offset(of: eu, in: .byLine(left: .express)), -8)
    }
}
