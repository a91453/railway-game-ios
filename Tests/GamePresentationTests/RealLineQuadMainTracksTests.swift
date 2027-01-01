import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1336 (QUAD-TRACK-PHASE2B-A1-A3-CORE), a four-track line's four
/// main tracks along a way over the ground
/// (``RealLineLaying/quadMainTracks(_:stops:at:along:platformLengths:ground:water:carried:grade:levels:forced:avoiding:structure:)``),
/// on made-up worlds (no real data): a straight way, a bend on a climb, a
/// short bridge, and long platforms. Each of the four runs from one end
/// to the other, node for node abreast of the others; no two that do not
/// join are nearer than 4 m; no edge of any is steeper than the line's
/// grade, as GameCore measures it; and what does not fit is refused, not
/// laid tighter. Off but under the test's flag.
final class RealLineQuadMainTracksTests: XCTestCase {
    typealias Track = QuadTrackLaying.Track
    static let metre = RealLineAcquisition.metre
    static let names = RealLineQuadTrackTests.names
    static let at = RealLineQuadTrackTests.at
    static let straight = RealLineQuadTrackTests.path
    static let platform = RealBranchLine.platformLength(cars: 4, of: nil, real: false)

    static func laid(
        _ spec: QuadTrackSpec = RealLineQuadTrackTests.spec(express: .outer), at: [Double] = at, along path: WorldPath = straight,
        platformLengths: [Int64]? = nil, ground: (WorldVector) -> Double = { _ in 0 }, water: (WorldVector) -> Bool = { _ in false },
        carried: [TrackRise.Carried] = [], grade: Double = RealWorldDemo.rulingGrade
    ) -> Result<QuadMainTracks, QuadMainTracks.Problem> {
        QuadMainTracks.$enabled.withValue(true) {
            RealLineLaying.quadMainTracks(
                spec, stops: spec.stations.map(\.name), at: at, along: path, platformLengths: platformLengths ?? at.map { _ in platform },
                ground: ground, water: water, carried: carried, grade: grade
            )
        }
    }

    /// Every edge of `mains` steeper than `grade`, as GameCore measures an
    /// edge (``TrackGeometry/steepestGrade``), its nodes' heights whole
    /// units.
    static func steepEdges(of mains: QuadMainTracks, grade: Double) -> [String] {
        var steep: [String] = []
        for (number, piece) in mains.pieces().enumerated() {
            for index in piece.curves.indices {
                guard let geometry = TrackGeometry(from: piece.nodes[index], to: piece.nodes[index + 1], curve: piece.curves[index]) else {
                    steep.append("track \(number) edge \(index) has no geometry")
                    continue
                }
                let steepest = geometry.steepestGrade
                guard steepest.run > 0 else { continue }
                let slope = abs(Double(steepest.rise) / Double(steepest.run))
                if slope > grade + 1e-9 { steep.append("track \(number) edge \(index): \((slope * 10_000).rounded() / 10) ‰") }
            }
        }
        return steep
    }

    /// The least distance, in plan, between two of `mains`' tracks
    /// anywhere along them, every edge sampled every 4 m against all of
    /// the other track (not only the edges abreast, as the laying's own
    /// check takes them).
    static func leastSpacing(of mains: QuadMainTracks) -> Double {
        let lines: [[WorldVector]] = mains.pieces().map { piece in
            piece.curves.indices.flatMap { index -> [WorldVector] in
                guard let geometry = TrackGeometry(from: piece.nodes[index], to: piece.nodes[index + 1], curve: piece.curves[index]) else { return [] }
                let count = max(1, Int(geometry.length / Int64(4 * metre)))
                return (0...count).map { WorldVector(geometry.location(at: geometry.length * Int64($0) / Int64(count)).position.plan) }
            }
        }
        var least = Double.infinity
        for a in lines.indices {
            for b in lines.indices where b > a {
                var from = 0
                for point in lines[a] {
                    // The other track's points near this one along it.
                    var best = Double.infinity, bestIndex = from
                    for index in max(0, from - 40)..<min(lines[b].count - 1, from + 80) {
                        let apart = point.distance(toSegment: lines[b][index], lines[b][index + 1])
                        if apart < best { (best, bestIndex) = (apart, index) }
                    }
                    from = bestIndex
                    least = min(least, best)
                }
            }
        }
        return least
    }

    /// Builds the four tracks in an empty world, node by node and edge by
    /// edge, as a purchase would: GameCore takes each (its own spacing,
    /// geometry and grade rules), and each track is one run of edges from
    /// its first node to its last.
    static func built(_ mains: QuadMainTracks, side: (width: Int64, height: Int64) = (524_288, 131_072)) throws -> (world: GameWorld, edges: [[TrackEdgeID]]) {
        var world = try GameWorld(
            bounds: WorldBounds(width: side.width, height: side.height), economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)), clock: GameClock(speed: .normal)
        )
        var edges: [[TrackEdgeID]] = []
        for piece in mains.pieces() {
            let nodes = try piece.nodes.map { try world.buildTrackNode(at: $0) }
            edges.append(try piece.curves.indices.map { index in
                try world.buildTrackEdge(from: nodes[index], to: nodes[index + 1], curve: piece.curves[index], structure: piece.structure(ofEdge: index))
            })
        }
        return (world, edges)
    }

    func assertContinuous(_ mains: QuadMainTracks, length: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(mains.plans.count, 4, file: file, line: line)
        XCTAssertEqual(Set(mains.tracks).count, 4, file: file, line: line)
        for (track, plan) in zip(mains.tracks, mains.plans) {
            // From one end of the way to the other, node for node abreast
            // of the way's own, each edge on from the one before.
            XCTAssertEqual(plan.distances, mains.reference.distances, "\(track)", file: file, line: line)
            XCTAssertEqual(plan.distances.first, 0, file: file, line: line)
            XCTAssertEqual(plan.distances.last ?? 0, length, accuracy: 1e-6, file: file, line: line)
            XCTAssertEqual(plan.curves.count, plan.nodes.count - 1, file: file, line: line)
            XCTAssertEqual(plan.heights, mains.reference.heights, "the four on one level: \(track)", file: file, line: line)
            XCTAssertEqual(plan.lengths.count, plan.curves.count, "every edge has a geometry: \(track)", file: file, line: line)
            XCTAssertTrue(plan.lengths.allSatisfy { $0 >= NetworkBuilding.minimumSpacing }, "no edge shorter than two nodes may stand apart: \(track)", file: file, line: line)
            for index in plan.nodes.indices {
                let abreast = WorldVector(mains.reference.nodes[index].point) + mains.reference.nodes[index].direction.unit.normal * mains.profile.offset(of: track, at: plan.distances[index])
                XCTAssertLessThan((WorldVector(plan.nodes[index].point) - abreast).length, 1.5, "\(track) node \(index)", file: file, line: line)
            }
            let own = plan.ownDistances
            XCTAssertTrue(zip(own, own.dropFirst()).allSatisfy { $0 < $1 }, "its own distance never falls: \(track)", file: file, line: line)
        }
    }

    // MARK: - The flag, and the stretch

    func testNothingIsLaidWithoutTheFlag() {
        let spec = RealLineQuadTrackTests.spec(express: .outer)
        let off = RealLineLaying.quadMainTracks(spec, stops: Self.names, at: Self.at, along: Self.straight, platformLengths: Self.at.map { _ in Self.platform })
        guard case .failure(.disabled) = off else { return XCTFail("\(off)") }
        XCTAssertFalse(QuadMainTracks.enabled)
        // Decision 2549: nor for the line sold four-track, whose purchase lays
        // its fast tracks itself (``QuadExpressPair``).
        XCTAssertEqual(QuadTrackSpec.declared, [.kyotoKobe])
        let kobe = QuadTrackSpec.kyotoKobe, names = kobe.stations.map(\.name)
        let real = RealLineLaying.quadMainTracks(
            kobe, stops: names, at: names.indices.map { (400 + 2_000 * Double($0)) * Self.metre }, along: Self.straight, platformLengths: names.map { _ in Self.platform }
        )
        guard case .failure(.disabled) = real else { return XCTFail("\(real)") }
    }

    func testAStretchThatDoesNotFitIsRefused() {
        let spec = RealLineQuadTrackTests.spec(express: .outer)
        QuadMainTracks.$enabled.withValue(true) {
            // Not the stretch's stations.
            let fewer = RealLineLaying.quadMainTracks(spec, stops: ["A", "B", "D"], at: [400, 2_400, 6_400].map { $0 * Self.metre }, along: Self.straight, platformLengths: [Self.platform, Self.platform, Self.platform])
            guard case .failure(.spec(let issues)) = fewer else { return XCTFail("\(fewer)") }
            XCTAssertFalse(issues.isEmpty)
            // Out of order along the way.
            let unordered = RealLineLaying.quadMainTracks(spec, stops: Self.names, at: [400, 4_400, 2_400, 6_400].map { $0 * Self.metre }, along: Self.straight, platformLengths: Self.at.map { _ in Self.platform })
            guard case .failure(.spec) = unordered else { return XCTFail("\(unordered)") }
        }
        // By line: two lines, not lanes.
        let byLine = QuadTrackSpec(line: spec.line, arrangement: .byLine, express: .outer, from: "A", to: "D", stations: spec.stations, depotLane: .express)
        guard case .failure(.spec) = Self.laid(byLine) else { return XCTFail("by line") }
    }

    // MARK: - A straight way

    func testFourTracksRunTheWholeOfAStraightWay() throws {
        for express in [ExpressSide.outer, .inner] {
            let spec = RealLineQuadTrackTests.spec(express: express)
            let mains = try Self.laid(spec).get()
            assertContinuous(mains, length: Self.straight.length)
            XCTAssertEqual(mains.relays, 0, "level ground: nothing to lay again")
            XCTAssertEqual(Self.steepEdges(of: mains, grade: 0), [], "level: \(express)")
            // At each station its cross-section; between, the line's
            // spacing.
            for (stop, station) in spec.stations.enumerated() {
                let section = station.section(express: express)
                for track in mains.tracks {
                    XCTAssertEqual(mains.profile.offset(of: track, at: Self.at[stop]), section.track(lane: track.lane, up: track.up)?.offset, "\(station.name) \(track)")
                }
                XCTAssertEqual(mains.profile.extent(at: Self.at[stop]), section.extent, station.name)
                XCTAssertEqual(mains.platformTracks[stop].count, section.tracks.filter(\.platform).count, station.name)
            }
            let between = 1_400 * Self.metre
            XCTAssertEqual(mains.tracks.map { mains.profile.offset(of: $0, at: between) }, spec.plain.tracks.map(\.offset))
            // No two nearer than tracks that do not join may be, and
            // GameCore builds all four.
            XCTAssertGreaterThanOrEqual(Self.leastSpacing(of: mains), Double(RailwayNetwork.trackSpacing), "\(express)")
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(RealLineLaying.closest(mains.plans)).apart, Double(RailwayNetwork.trackSpacing))
            let (world, edges) = try Self.built(mains)
            XCTAssertEqual(edges.map(\.count), mains.plans.map(\.curves.count))
            for track in edges {
                for (edge, next) in zip(track, track.dropFirst()) {
                    XCTAssertEqual(world.network.edge(edge)?.to, world.network.edge(next)?.from, "each edge on from the one before")
                }
            }
            XCTAssertEqual(world.network.edges.count, edges.joined().count, "four tracks of their own, none sharing an edge: \(express)")
            XCTAssertEqual(world.network.nodes.count, mains.plans.map(\.nodes.count).reduce(0, +), "nor a node: \(express)")
            // The same tracks as the made-up line of decision 1307 lays
            // on flat ground, where both have a node.
            let flat = try RealLineQuadTrackTests.laying(express: express)
            for (track, plan) in zip(mains.tracks, mains.plans) {
                let theirs = flat.plans[try XCTUnwrap(flat.tracks[track])]
                var shared = 0
                for (index, distance) in plan.distances.enumerated() {
                    guard let other = theirs.distances.firstIndex(where: { abs($0 - distance) < 1 }) else { continue }
                    shared += 1
                    XCTAssertEqual(plan.nodes[index].point, theirs.nodes[other].point, "\(track) at \(distance / Self.metre) m")
                }
                XCTAssertGreaterThanOrEqual(shared, 2 * Self.names.count)
            }
        }
    }

    // MARK: - A bend on a climb

    /// A way 1.2 km east, a quarter turn to the left at 250 m radius, and
    /// 2 km north; stations A before the bend, B and C after it.
    static let bendRadius = 250 * metre
    static let bend: WorldPath = {
        let start = WorldVector(x: 32_768, y: 32_768), radius = bendRadius
        var points = [start, WorldVector(x: start.x + 1_200 * metre, y: start.y)]
        let centre = WorldVector(x: start.x + 1_200 * metre, y: start.y + radius)
        for step in 1...45 {
            let angle = Double(step) * Double.pi / 90
            points.append(WorldVector(x: centre.x + radius * sin(angle), y: centre.y - radius * cos(angle)))
        }
        points.append(WorldVector(x: centre.x + radius, y: centre.y + 2_000 * metre))
        return WorldPath(points)
    }()
    static let bendStops = ["A", "B", "C"]
    static let bendAt = [300.0, 2_300, 3_300].map { $0 * metre }
    static let bendSide: (width: Int64, height: Int64) = (262_144, 262_144)

    static func bendSpec(express: ExpressSide) -> QuadTrackSpec {
        QuadTrackSpec(
            line: "test:BEND", express: express, from: "A", to: "C",
            stations: [
                QuadStationSpec(name: "A", form: .twinIslands), QuadStationSpec(name: "B", form: .tripleIslands),
                QuadStationSpec(name: "C", form: .twinIslands),
            ],
            depotLane: express == .outer ? .express : .local
        )
    }

    /// Ground that climbs `rise` along the way from 600 m to 2,000 m
    /// along it (through the bend), level before and after.
    static func climb(_ rise: Double) -> (WorldVector) -> Double {
        let path = bend
        return { point in
            let along = path.nearest(point).along
            return rise * min(1, max(0, (along - 600 * metre) / (1_400 * metre)))
        }
    }

    func testEveryTrackKeepsToTheGradeRoundABendOnAClimb() throws {
        for express in [ExpressSide.outer, .inner] {
            let spec = Self.bendSpec(express: express)
            // On the level first: the bend alone.
            let level = try Self.laid(spec, at: Self.bendAt, along: Self.bend).get()
            assertContinuous(level, length: Self.bend.length)
            XCTAssertGreaterThanOrEqual(Self.leastSpacing(of: level), Double(RailwayNetwork.trackSpacing), "\(express)")
            // Round the bend the track on its inside is shorter than the
            // way and the one on its outside longer, by their own lengths.
            let before = 1_100 * Self.metre, after = 1_700 * Self.metre
            let runs = try level.tracks.map { track in
                try XCTUnwrap(level.along(track, at: after)) - (try XCTUnwrap(level.along(track, at: before)))
            }
            let shortest = try XCTUnwrap(runs.min()), longest = try XCTUnwrap(runs.max())
            XCTAssertLessThan(shortest, after - before - 5 * Self.metre, "\(express)")
            XCTAssertGreaterThan(longest, after - before + 5 * Self.metre, "\(express)")
            let offsets = level.tracks.map { level.profile.offset(of: $0, at: 1_400 * Self.metre) }
            XCTAssertEqual(runs.firstIndex(of: shortest), offsets.firstIndex(of: offsets.max() ?? 0), "the track furthest to the right is inside this bend")

            // A climb as steep as the grade lets the way itself be: the
            // shorter track inside the bend would be steeper, so the
            // heights are laid again, gentler round the bend, until no
            // edge of any of the four is over the grade.
            let grade = RealWorldDemo.rulingGrade
            let steepClimb = try Self.laid(spec, at: Self.bendAt, along: Self.bend, ground: Self.climb(56 * Self.metre)).get()
            assertContinuous(steepClimb, length: Self.bend.length)
            XCTAssertEqual(Self.steepEdges(of: steepClimb, grade: grade), [], "\(express)")
            XCTAssertGreaterThanOrEqual(steepClimb.relays, 1, "laid again, gentler where the inside track is shorter: \(express)")
            XCTAssertGreaterThanOrEqual(Self.leastSpacing(of: steepClimb), Double(RailwayNetwork.trackSpacing), "\(express)")
            let heights = steepClimb.reference.heights
            XCTAssertGreaterThan(Double((heights.max() ?? 0) - (heights.min() ?? 0)), 20 * Self.metre, "it does climb")
            // Each station level along its platforms, on every track.
            for (stop, hold) in steepClimb.profile.holds.enumerated() {
                for (track, plan) in zip(steepClimb.tracks, steepClimb.plans) {
                    let a = try XCTUnwrap(plan.distances.firstIndex { abs($0 - hold.lowerBound) < 1 }, "\(Self.bendStops[stop]) \(track)")
                    XCTAssertEqual(plan.distances[a + 1], hold.upperBound, accuracy: 1, "one edge along the platforms")
                    XCTAssertEqual(plan.heights[a], plan.heights[a + 1], "\(Self.bendStops[stop]) \(track)")
                }
            }
            // GameCore takes all four as they are.
            let (_, edges) = try Self.built(steepClimb, side: Self.bendSide)
            XCTAssertEqual(edges.count, 4)
        }
    }

    func testAClimbTheGradeCannotMakeIsRefused() {
        // 150 m up in 1.4 km is over 100 ‰: no heights keep within reach
        // of the stations' ground at the grade.
        let result = Self.laid(Self.bendSpec(express: .outer), at: Self.bendAt, along: Self.bend, ground: Self.climb(150 * Self.metre))
        switch result {
        case .failure(.noRise), .failure(.steep): break
        default: XCTFail("\(result)")
        }
    }

    // MARK: - A short bridge

    func testAShortBridgeCarriesAllFourTracksAbreast() throws {
        // A real bridge 40 m long between B and C, shorter than the
        // structures that bound the heights (decision 950).
        let bridge = (3_380 * Self.metre)...(3_420 * Self.metre)
        let carried = [TrackRise.Carried(range: bridge, kind: .bridge)]
        XCTAssertFalse(carried[0].isLong)
        let mains = try Self.laid(carried: carried).get()
        assertContinuous(mains, length: Self.straight.length)
        XCTAssertEqual(mains.shortBridges.count, 1)
        let laid = try XCTUnwrap(mains.shortBridges.first)
        XCTAssertGreaterThanOrEqual(laid.upperBound - laid.lowerBound, bridge.upperBound - bridge.lowerBound)
        for (track, plan) in zip(mains.tracks, mains.plans) {
            // A node of every track at each end of it, abreast, and its
            // edges between them the bridge's.
            XCTAssertEqual(plan.shortBridges, [laid], "\(track)")
            let a = try XCTUnwrap(plan.distances.firstIndex { abs($0 - laid.lowerBound) < 1 }, "\(track)")
            let b = try XCTUnwrap(plan.distances.firstIndex { abs($0 - laid.upperBound) < 1 }, "\(track)")
            XCTAssertGreaterThan(b, a)
        }
        XCTAssertGreaterThanOrEqual(Self.leastSpacing(of: mains), Double(RailwayNetwork.trackSpacing))
        // Without one, no node there; and one inside a station's
        // platforms is not laid.
        let none = try Self.laid().get()
        XCTAssertTrue(none.shortBridges.isEmpty)
        XCTAssertFalse(none.reference.distances.contains { abs($0 - laid.lowerBound) < 1 })
        let inAStation = try Self.laid(carried: [TrackRise.Carried(range: (2_380 * Self.metre)...(2_420 * Self.metre), kind: .bridge)]).get()
        XCTAssertTrue(inAStation.shortBridges.isEmpty)
        // On ground that does not fall away under it, its edges stay as
        // the others' (GameCore's own bridge needs air under it).
        let (world, _) = try Self.built(mains)
        XCTAssertTrue(mains.pieces(in: world).allSatisfy { $0.structures == nil })
        XCTAssertTrue(mains.pieces().allSatisfy { $0.lane != nil && $0.up != nil })
    }

    // MARK: - Long platforms

    func testLongPlatformsHaveTheirOwnLengthOnEveryTrack() throws {
        let spec = RealLineQuadTrackTests.spec(express: .outer)
        // Fifteen cars at A and D, twelve at B, eight at C.
        let lengths = [300, 240, 160, 300].map { Int64(Double($0) * Self.metre) }
        let mains = try Self.laid(spec, platformLengths: lengths).get()
        assertContinuous(mains, length: Self.straight.length)
        for stop in Self.names.indices {
            let hold = mains.profile.holds[stop]
            XCTAssertEqual(hold.upperBound - hold.lowerBound, Double(lengths[stop]) + 2 * RealWorldDemo.platformMargin, accuracy: 1e-6)
            let yard = mains.profile.yards[stop]
            XCTAssertTrue(yard.lowerBound <= hold.lowerBound && yard.upperBound >= hold.upperBound)
            for track in mains.platformTracks[stop] {
                let plan = try XCTUnwrap(mains.plan(of: track))
                let a = try XCTUnwrap(plan.distances.firstIndex { abs($0 - hold.lowerBound) < 1 })
                XCTAssertGreaterThanOrEqual(plan.lengths[a], lengths[stop], "\(Self.names[stop]) \(track)")
            }
        }
        // C's fast tracks have no platform (closed); its stopping tracks do.
        XCTAssertEqual(Set(mains.platformTracks[2]), [Track(lane: .local, up: true), Track(lane: .local, up: false)])
        XCTAssertEqual(mains.platforms.count, 4 + 4 + 2 + 4)
        XCTAssertEqual(mains.platforms.filter { $0.stop == 1 }.map(\.length), [lengths[1], lengths[1], lengths[1], lengths[1]])
        XCTAssertEqual(mains.platforms.first { $0.stop == 2 }?.at.distance, Self.at[2] - Double(lengths[2]) / 2)
        XCTAssertGreaterThanOrEqual(Self.leastSpacing(of: mains), Double(RailwayNetwork.trackSpacing))
        _ = try Self.built(mains)

        // Two stations whose platforms leave no room between them for
        // their ramps: refused by name, not laid with a sharper ramp.
        let near = [400.0, 2_400, 2_760, 6_400].map { $0 * Self.metre }
        guard case .failure(.noRoom(let name)) = Self.laid(spec, at: near, platformLengths: lengths) else { return XCTFail("laid") }
        XCTAssertTrue(["B", "C"].contains(name), name)
        // And one whose platforms run off the end of the way.
        guard case .failure(.noRoom("A")) = Self.laid(spec, at: [100.0, 2_400, 4_400, 6_400].map { $0 * Self.metre }, platformLengths: lengths) else { return XCTFail("laid") }
        guard case .failure(.noRoom("D")) = Self.laid(spec, at: [400.0, 2_400, 4_400, 6_750].map { $0 * Self.metre }, platformLengths: lengths) else { return XCTFail("laid") }
    }

    func testRampsFitTheirStretchOrMeet() throws {
        let spec = RealLineQuadTrackTests.spec(express: .outer)
        // B and C 700 m apart: their ramps (110 m each for a 6 m move)
        // fit with track at the line's spacing between.
        let apart = try XCTUnwrap(QuadOffsetProfile(spec, at: [400.0, 2_400, 3_100, 6_400].map { $0 * Self.metre }, platformLengths: Self.at.map { _ in Self.platform }, length: Self.straight.length, crowded: &Self.ignored))
        XCTAssertEqual(apart.rampEnd[1] - apart.holds[1].upperBound, QuadGeometry.reach(offset: 6 * Self.metre), accuracy: 1e-6)
        XCTAssertLessThan(apart.rampEnd[1], apart.rampStart[2])
        // 340 m apart: the two meet at one place, each half the stretch
        // or less, and the tracks are at the line's spacing there.
        let close = try XCTUnwrap(QuadOffsetProfile(spec, at: [400.0, 2_400, 2_740, 6_400].map { $0 * Self.metre }, platformLengths: Self.at.map { _ in Self.platform }, length: Self.straight.length, crowded: &Self.ignored))
        XCTAssertEqual(close.rampEnd[1], close.rampStart[2])
        XCTAssertEqual(close.tracks.map { close.offset(of: $0, at: close.rampEnd[1]) }, spec.plain.tracks.map(\.offset))
        XCTAssertGreaterThanOrEqual(close.rampEnd[1] - close.holds[1].upperBound, QuadOffsetProfile.shortestRamp(offset: 6 * Self.metre))
        // Every ramp eases: the offset moves one way only along it.
        for ramp in close.ramps + apart.ramps {
            for track in close.tracks {
                let profile = close.ramps.contains(ramp) ? close : apart
                let samples = (0...20).map { profile.offset(of: track, at: ramp.lowerBound + (ramp.upperBound - ramp.lowerBound) * Double($0) / 20) }
                let steps = zip(samples, samples.dropFirst()).map { $1 - $0 }
                XCTAssertTrue(steps.allSatisfy { $0 >= -1e-9 } || steps.allSatisfy { $0 <= 1e-9 }, "\(track) over \(ramp)")
            }
        }
        // A ramp no tighter than a crossover's curve.
        XCTAssertEqual(QuadOffsetProfile.shortestRamp(offset: 6 * Self.metre), (6 * 6 * Self.metre * QuadGeometry.crossoverRadius).squareRoot())
        XCTAssertLessThan(QuadOffsetProfile.shortestRamp(offset: 11 * Self.metre), QuadGeometry.reach(offset: 11 * Self.metre))
    }

    nonisolated(unsafe) static var ignored: Int?

    // MARK: - Tracks that would cross

    func testTracksThatChangeSidesOnTheFlatAreRefused() {
        // B's tracks as listed: the fast and the stopping track down the
        // way the other way round. Each cross-section is sound; between A
        // and B the two would cross on the flat with no turnout.
        let s = QuadGeometry.spacing
        let swapped = QuadPlatformForm.perStation([
            QuadTrack(offset: s, lane: .local, up: false, platform: true), QuadTrack(offset: 0, lane: .express, up: false, platform: false),
            QuadTrack(offset: -s, lane: .local, up: true, platform: true), QuadTrack(offset: -2 * s, lane: .express, up: true, platform: false),
        ])
        let spec = QuadTrackSpec(
            line: "test:SWAP", express: .outer, from: "A", to: "D",
            stations: [
                QuadStationSpec(name: "A", form: .twinIslands), QuadStationSpec(name: "B", form: swapped),
                QuadStationSpec(name: "C", form: .twinIslands), QuadStationSpec(name: "D", form: .twinIslands),
            ],
            depotLane: .express
        )
        XCTAssertEqual(spec.issues(stops: Self.names), [])
        guard case .failure(.close(let first, let second, _, let apart)) = Self.laid(spec) else { return XCTFail("laid") }
        XCTAssertEqual(Set([first, second]), [Track(lane: .local, up: false), Track(lane: .express, up: false)])
        XCTAssertLessThan(apart, Double(RailwayNetwork.trackSpacing))
    }

    // MARK: - A station's yard, for the lines beside it

    func testAFourTrackStationsYardIsSearchedWhole() {
        let extent = QuadCrossSection.of(.tripleIslands, express: .outer).extent
        XCTAssertEqual(extent, (-22 * Self.metre)...(11 * Self.metre))
        // Every station sold stands within the reach as it was.
        XCTAssertEqual(RealLineLaying.sharedEndReach(for: extent), RealLineLaying.sharedEndReach)
        XCTAssertEqual(RealLineLaying.sharedEndReach(for: 0...0), 60 * Self.metre)
        XCTAssertEqual(RealLineLaying.sharedEndReach(for: (-49 * Self.metre)...0), 60 * Self.metre)
        // A wider yard is looked for as far as it reaches and an island more.
        XCTAssertEqual(RealLineLaying.sharedEndReach(for: (-60 * Self.metre)...(11 * Self.metre)), 71 * Self.metre)
        // No line declared: no yard, and an end's extent as before.
        XCTAssertNil(RealLineLaying.quadStationYard(of: RealLineQuadTrackTests.line, name: "B", platformLength: Self.platform))
        let spec = RealLineQuadTrackTests.spec(express: .outer)
        QuadTrackSpec.$injected.withValue([spec]) {
            // B (two islands): half its platforms, their margin and the
            // ramp of its 6 m move.
            XCTAssertEqual(
                RealLineLaying.quadStationYard(of: spec.line, name: "B", platformLength: Self.platform),
                Double(Self.platform) / 2 + RealWorldDemo.platformMargin + QuadGeometry.reach(offset: 6 * Self.metre)
            )
            XCTAssertNil(RealLineLaying.quadStationYard(of: spec.line, name: "Z", platformLength: Self.platform))
        }
        // The yard the laying gives is within it.
        guard let mains = try? Self.laid(spec).get() else { return XCTFail("not laid") }
        let yard = mains.profile.yards[1]
        let reach = Double(Self.platform) / 2 + RealWorldDemo.platformMargin + QuadGeometry.reach(offset: 6 * Self.metre)
        XCTAssertLessThanOrEqual(Self.at[1] - yard.lowerBound, reach + 1e-6)
        XCTAssertLessThanOrEqual(yard.upperBound - Self.at[1], reach + 1e-6)
    }
}
