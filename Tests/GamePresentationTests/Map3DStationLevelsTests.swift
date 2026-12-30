import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2424: a real line nobody has bought runs level through each
/// station landmark its viaduct carries, on every map by one rule, and eases
/// back to its own height either side; no other storey, no other railway and
/// no station on the ground is moved.
@MainActor
final class Map3DStationLevelsTests: XCTestCase {
    private typealias Levels = Map3DStationLevels
    private static let reach = 1_100.0

    // MARK: - The rule by itself

    /// The brief's station: 215 m long on ground that climbs 1.2%. Its rails
    /// are level from end to end and a piece of track beyond, no lower than
    /// a street's room over the ground at the top end; back at 8 m over the
    /// ground where the ramp ends, no steeper than 2.1% on the way; and
    /// where the sloping rails cut its deck and its roof away, the level ones
    /// cut nothing.
    func testAStationOnASlope() throws {
        let slope = 0.012, ground: (Double, Double) -> Double = { x, _ in 100 + slope * x }
        let site = Self.site(halfX: 107.5, halfY: 12)
        let tracks = [-2.0, 2.0].enumerated().map { ($0.offset, Self.line(y: $0.element, height: 8)) }
        let levels = Levels(sites: [site], lines: tracks, ground: ground)
        let level = try XCTUnwrap(levels.levels.first)
        XCTAssertEqual(level.height, 108, accuracy: 0.1, "as high as it was by its middle")
        for (number, _) in tracks {
            func rail(_ x: Double) -> Double {
                let ground = ground(x, 0)
                return ground + levels.raised(8, track: number, at: x + 1_000, ground: ground)
            }
            var steepest = 0.0, lowest = Double.infinity
            for x in stride(from: -999.0, through: 999, by: 1) {
                if abs(x) <= 107.5 + Levels.margin - Levels.spacing { XCTAssertEqual(rail(x), level.height, accuracy: 1e-9, "\(x)") }
                if abs(x) > 107.5 + Levels.margin + Levels.ramp + 1 { XCTAssertEqual(rail(x), ground(x, 0) + 8, "\(x)") }
                steepest = max(steepest, abs(rail(x + 1) - rail(x)))
                lowest = min(lowest, rail(x) - ground(x, 0))
            }
            XCTAssertLessThan(steepest, 0.021, "1.7 times the ground's")
            XCTAssertGreaterThan(lowest, Levels.leastClearance)
        }
        // The station: its deck half a metre under its rails, its roof 7 m
        // over them.
        func cut(_ rail: (Float) -> Float) -> Float {
            var room = Map3DTrainRoom()
            for y in [Float(-2), 2] {
                room.add(line: stride(from: Float(-200), through: 200, by: 8).map { Map3DPoint($0, rail($0), y) }, half: Map3DScene.Builder.stationCarHalf,
                         above: Map3DTrainRoom.trackAbove, below: 0.3)
            }
            func slab(_ up: Float) -> Map3DMesh {
                let corners = [(Float(-107.5), Float(-12)), (107.5, -12), (107.5, 12), (-107.5, 12)]
                return Map3DMesh(vertices: corners.map { Map3DVertex(Map3DPoint($0.0, up, $0.1), normal: Map3DPoint(0, 1, 0), color: 0) }, indices: [0, 1, 2, 0, 2, 3])
            }
            return room.intrusion(of: slab(108 - 0.5)) + room.intrusion(of: slab(108 + 7))
        }
        XCTAssertGreaterThan(cut { 108 + Float(slope) * $0 }, 500)
        XCTAssertEqual(cut { Float(ground(Double($0), 0) + levels.raised(8, track: 0, at: Double($0) + 1_000, ground: ground(Double($0), 0))) }, 0, accuracy: 0.01)
    }

    /// On a steep hill the level is raised, not dug in: the uphill end keeps
    /// ``Map3DStationLevels/clearance`` under its rails.
    func testTheUphillEndKeepsItsRoom() throws {
        let ground: (Double, Double) -> Double = { x, _ in 0.03 * x }
        let levels = Levels(sites: [Self.site(halfX: 107.5, halfY: 12)], lines: [(0, Self.line(y: 0, height: 8))], ground: ground)
        let level = try XCTUnwrap(levels.levels.first), end = 107.5 + Levels.margin
        XCTAssertGreaterThan(level.height, 8.5)
        XCTAssertGreaterThanOrEqual(level.height - ground(end - Levels.spacing, 0), Levels.clearance - 0.001)
        for x in stride(from: -900.0, through: 900, by: 5) {
            XCTAssertGreaterThanOrEqual(levels.raised(8, track: 0, at: x + 1_000, ground: ground(x, 0)), Levels.leastClearance, "\(x)")
        }
    }

    /// Two stations 300 m apart, nearer than their ramps: each keeps its own
    /// level, and the track between them goes from one to the other without
    /// a step.
    func testTwoStationsCloseTogether() throws {
        let ground: (Double, Double) -> Double = { x, _ in 0.012 * x }
        let sites = [-250.0, 250].enumerated().map { Self.site(id: "\($0.offset)", x: $0.element, halfX: 100, halfY: 12) }
        let levels = Levels(sites: sites, lines: [(0, Self.line(y: 0, height: 8))], ground: ground)
        XCTAssertEqual(levels.levels.count, 2)
        func rail(_ x: Double) -> Double { ground(x, 0) + levels.raised(8, track: 0, at: x + 1_000, ground: ground(x, 0)) }
        for (site, level) in zip(sites, levels.levels) {
            for x in stride(from: site.x - 100, through: site.x + 100, by: 4) { XCTAssertEqual(rail(x), level.height, accuracy: 1e-9) }
        }
        for x in stride(from: -900.0, through: 899, by: 1) { XCTAssertLessThan(abs(rail(x + 1) - rail(x)), 0.05, "\(x)") }
    }

    /// Only the storey the model was built round is moved: not the ground's
    /// tracks under it, not the Shinkansen's over its ceiling, not another
    /// railway's across it; and a station on the ground moves nothing.
    func testOnlyItsOwnStorey() throws {
        let ground: (Double, Double) -> Double = { x, _ in 0.012 * x }
        let lines: [(number: Int, line: Levels.Line)] = [
            (0, Self.line(y: 0, height: 9)), (1, Self.line(y: 6, height: 0)), (2, Self.line(y: -8, height: 18)),
            (3, Self.line(y: 3, height: 9, system: "other")), (4, Self.line(y: 4, height: 9, tunnel: true)), (5, Self.line(x: 10, height: 9)),
        ]
        var site = Self.site(halfX: 107.5, halfY: 20, rail: 9, ceiling: 14)
        var levels = Levels(sites: [site], lines: lines, ground: ground)
        XCTAssertEqual((0..<6).map(levels.holds), [true, false, false, false, false, false])
        // With no ceiling, the highest storey's, as the model stands on.
        site = Self.site(halfX: 107.5, halfY: 20, rail: 9)
        levels = Levels(sites: [site], lines: lines, ground: ground)
        XCTAssertEqual((0..<6).map(levels.holds), [false, false, true, false, false, false])
        // A model built round rails more than twice as high is not on these.
        XCTAssertTrue(Levels(sites: [Self.site(halfX: 107.5, halfY: 20, rail: 24)], lines: [lines[0]], ground: ground).levels.isEmpty)
        // Nothing near, nothing at all.
        XCTAssertTrue(Levels(sites: [site], lines: [], ground: ground).levels.isEmpty)
        XCTAssertTrue(Levels(sites: [], lines: lines, ground: ground).levels.isEmpty)
        XCTAssertTrue(Levels(sites: [Self.site(x: 5_000, halfX: 107.5, halfY: 20)], lines: lines, ground: ground).levels.isEmpty)
        // On the ground or an embankment.
        XCTAssertTrue(Levels(sites: [site], lines: [(0, Self.line(y: 0, height: 3.9))], ground: ground).levels.isEmpty)
        let frame = try XCTUnwrap(RealWorldFrame(world: TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).world))
        let taiwan = Map3DLandmarkRegistry.landmarks.filter { $0.map == "taiwan" }
        XCTAssertNil(try Levels.Site(XCTUnwrap(taiwan.first { $0.id == "tw-station-tra-taitung" }), frame: frame))
        XCTAssertNotNil(try Levels.Site(XCTUnwrap(taiwan.first { $0.id == "tw-station-tra-tanzi" }), frame: frame))
    }

    /// The way back ends before a tunnel's mouth, however many tracks it
    /// passes on, and a track that joins the station's on the way eases from
    /// where they meet: the two are one height there.
    func testTheWayBackAcrossTracksAndToATunnel() throws {
        let ground: (Double, Double) -> Double = { x, _ in 0.012 * x }
        func piece(_ points: [(Double, Double)], tunnel: Bool = false) -> Levels.Line {
            Levels.Line(system: "own", isTunnel: tunnel, points: points.map { ($0.0, $0.1) }, heights: points.map { _ in 8 },
                        nodes: points.map { Levels.Node(latitude: $0.1, longitude: $0.0) })
        }
        let lines = [piece([(-1_000, 0), (0, 0), (180, 0)]), piece([(180, 0), (330, 0)]), piece([(330, 0), (900, 0)], tunnel: true), piece([(180, 0), (400, 60)])]
        let levels = Levels(sites: [Self.site(halfX: 107.5, halfY: 12)], lines: Array(lines.enumerated()).map { ($0.offset, $0.element) }, ground: ground)
        let level = try XCTUnwrap(levels.levels.first), end = 107.5 + Levels.margin
        XCTAssertEqual(level.ramp, 330 - end, accuracy: Levels.spacing, "to the tunnel's mouth")
        XCTAssertEqual(level.holds[1]?.away(at: 150) ?? 0, level.ramp, accuracy: 1e-9)
        XCTAssertEqual(levels.raised(8, track: 1, at: 150, ground: ground(330, 0)), 8, accuracy: 1e-9, "its own height at the mouth")
        XCTAssertFalse(levels.holds(2), "the tunnel")
        let meet = ground(180, 0)
        let first = levels.raised(8, track: 0, at: 1_180, ground: meet)
        XCTAssertNotEqual(first, 8)
        XCTAssertEqual(levels.raised(8, track: 1, at: 0, ground: meet), first, accuracy: 1e-9)
        XCTAssertEqual(levels.raised(8, track: 3, at: 0, ground: meet), first, accuracy: 1e-9)
    }

    /// Twenty-four seeded places, on wavy ground, 1 to 3 stations and up to 5
    /// tracks each: every level and 40 heights along each track, by the bits,
    /// in one FNV-1a digest a place. The Android app's port is held to the
    /// same table (`Map3DStationLevelsEngineTest`).
    func testTheDigestsAndroidIsHeldTo() {
        let digests = (0..<Self.digests.count).map { Self.digest(seed: UInt64($0 + 1)) }
        if digests != Self.digests { print("DECISION-2424 digests\n" + digests.map { "\"\($0)\"," }.joined(separator: "\n")) }
        XCTAssertEqual(digests, Self.digests)
    }

    // MARK: - On Taiwan's map

    /// Every one of Taiwan's stations on a viaduct, nobody's line bought:
    /// the track through its footprint is level to a centimetre at the
    /// height it had by the middle; either side no steeper than its railway
    /// climbs, never under 5 m over the ground where it was not, without a
    /// step; and past the way back exactly where it was.
    func testTaiwansStationsAreLevel() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), tracks = try XCTUnwrap(session.railways?.tracks)
        let stations = Map3DLandmarkRegistry.landmarks.filter { $0.map == "taiwan" && Levels.Site($0, frame: frame) != nil }
        XCTAssertGreaterThanOrEqual(stations.count, 17)
        for landmark in stations {
            let site = try XCTUnwrap(Levels.Site(landmark, frame: frame))
            var builder = try Self.builder(session, landmark, frame: frame)
            let levels = builder.stationLevels(of: tracks, frame: frame, landmarks: Map3DLandmarkRegistry.landmarks)
            let level = try XCTUnwrap(levels.levels.first { $0.id == landmark.id }, landmark.id)
            let after = try Self.laid(builder, tracks, frame: frame), before = try Self.laid(builder, tracks, frame: frame, landmarks: [])
            XCTAssertEqual(after.count, before.count)
            let own = Set(level.holds.filter { !$0.value.zones.isEmpty }.keys), system = tracks.tracks[try XCTUnwrap(own.first)].system
            let steepest = system == HighSpeedStationHeights.system ? 0.025 : 0.028
            var spread = (before: Self.none, after: Self.none), grade: Float = 0, own0: Float = 0, moved: Float = 0
            for (a, b) in zip(after, before) {
                XCTAssertEqual(a.track, b.track)
                let middle = (a.a + a.b) * 0.5
                let x = Double(middle.x) - (site.middleX - site.x), y = Double(middle.z) - (site.middleY - site.y)
                guard hypot(x, y) < Self.reach - 100 else { continue }
                moved = max(moved, abs(a.a.y - b.a.y))
                let hold = level.holds[a.track]
                if hold == nil, !levels.holds(a.track) { XCTAssertEqual(a.a.y, b.a.y, "\(landmark.id): track \(a.track)") }
                guard tracks.tracks[a.track].system == system, !a.isTunnel else { continue }
                let run = hypot(a.b.x - a.a.x, a.b.z - a.a.z)
                if run > 4, hold != nil {
                    let own = abs(b.b.y - b.a.y) / run, now = abs(a.b.y - a.a.y) / run
                    own0 = max(own0, own)
                    grade = max(grade, now)
                }
                for (now, was) in [(a.a, b.a), (a.b, b.b)] {
                    let ground = builder.drawnGround(x: now.x, z: now.z) + Map3DScene.railLift
                    XCTAssertGreaterThanOrEqual(now.y - ground, min(was.y - ground, 5) - 0.01, "\(landmark.id): into the ground")
                }
                guard own.contains(a.track), abs(x) <= site.halfX, abs(y) <= site.halfY, b.a.y - builder.drawnGround(x: b.a.x, z: b.a.z) > 4 else { continue }
                for end in [a.a.y, a.b.y] { spread.after = (min(spread.after.low, end), max(spread.after.high, end)) }
                for end in [b.a.y, b.b.y] { spread.before = (min(spread.before.low, end), max(spread.before.high, end)) }
            }
            print("DECISION-2424 \(landmark.id): \(spread.before.high - spread.before.low) m from its lowest rail to its highest, now "
                + "\(spread.after.high - spread.after.low) m, level \(level.height), ramp \(level.ramp), steepest \(own0) now \(grade), moved \(moved)")
            XCTAssertLessThanOrEqual(spread.after.high - spread.after.low, 0.01, landmark.id)
            XCTAssertLessThanOrEqual(Double(grade), max(steepest, Double(own0)), landmark.id)
        }
    }

    /// The scene is built in blocks of chunks, each round its own region: a
    /// track they share is at the same height, to the bit, in each and in
    /// the whole; and so whatever the player has laid near.
    func testBlocksBuiltApartAgree() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), tracks = try XCTUnwrap(session.railways?.tracks)
        for id in ["tw-station-tra-tanzi", "tw-station-hsr-miaoli", "tw-station-tmrt-daqing"] {
            let landmark = try XCTUnwrap(Map3DLandmarkRegistry.landmarks.first { $0.id == id })
            let whole = try Self.laid(try Self.builder(session, landmark, frame: frame), tracks, frame: frame)
            var heights: [String: Float] = [:]
            for piece in whole { heights["\(piece.track) \(piece.from)"] = piece.a.y }
            for (east, north) in [(-700.0, -700.0), (700, -700), (-700, 700), (700, 700), (0, 0)] {
                let block = try Self.laid(try Self.builder(session, landmark, frame: frame, block: (east, north, 350)), tracks, frame: frame)
                var shared = 0
                for piece in block {
                    guard let height = heights["\(piece.track) \(piece.from)"] else { continue }
                    shared += 1
                    XCTAssertEqual(height, piece.a.y, "\(id): track \(piece.track) at \(piece.from)")
                }
                XCTAssertGreaterThan(shared, 20, id)
            }
        }
        let landmark = try XCTUnwrap(Map3DLandmarkRegistry.landmarks.first { $0.id == "tw-station-tra-daqing" })
        func levels() throws -> [Double] {
            try Self.builder(session, landmark, frame: frame).stationLevels(of: tracks, frame: frame, landmarks: Map3DLandmarkRegistry.landmarks).levels.map(\.height)
        }
        let before = try levels()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: session)
        XCTAssertEqual(try levels(), before)
        XCTAssertGreaterThan(before.count, 3)
    }

    // MARK: - Helpers

    private static let none = (low: Float.infinity, high: -Float.infinity)

    private static func site(id: String = "station", x: Double = 0, halfX: Double, halfY: Double, rail: Double = 8.85, ceiling: Double? = nil) -> Levels.Site {
        Levels.Site(id: id, x: x, y: 0, middleX: x, middleY: 0, halfX: halfX, halfY: halfY, rail: rail, sink: 0, base: -1_000, ceiling: ceiling)
    }

    /// A straight track 2 km long, east at `y`, or north at `x`.
    private static func line(x: Double? = nil, y: Double = 0, height: Double, system: String = "own", tunnel: Bool = false) -> Levels.Line {
        let points = stride(from: -1_000.0, through: 1_000, by: 250).map { at in x.map { ($0, at) } ?? (at, y) }
        return Levels.Line(system: system, isTunnel: tunnel, points: points.map { ($0.0, $0.1) }, heights: points.map { _ in height },
                           nodes: points.map { Levels.Node(latitude: $0.1, longitude: $0.0) })
    }

    /// The scene round `landmark` (or a block of it, `half` to each side of a
    /// place so far east and south), its ground levelled.
    private static func builder(_ session: GameSession, _ landmark: Map3DLandmarkRegistration, frame: RealWorldFrame,
                                block: (east: Double, south: Double, half: Double) = (0, 0, reach)) throws -> Map3DScene.Builder {
        let metre = Map3DScene.Builder.metre, place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let x = place.x + block.east * metre, y = place.y + block.south * metre, half = block.half * metre
        var builder = Map3DScene.Builder(originX: place.x, originY: place.y, region: WorldRegion(minX: x - half, minY: y - half, maxX: x + half, maxY: y + half),
                                         world: session.world, heights: session.heights)
        builder.levelGround(under: session.world.railwaySnapshot())
        return builder
    }

    private static func laid(_ builder: Map3DScene.Builder, _ tracks: RealRailTracks, frame: RealWorldFrame,
                             landmarks: [Map3DLandmarkRegistration] = Map3DLandmarkRegistry.landmarks) throws -> [Map3DRealTrains.Laid.Segment] {
        var builder = builder
        let laid = builder.realTracks(tracks, systems: Set(tracks.tracks.map(\.system)), frame: frame, clearOf: Map3DRealTrains.PlayerTrack([]),
                                      landmarks: landmarks)
        return laid.segments.sorted { $0.key < $1.key }.flatMap { system in
            var seen = Set<String>()
            return system.value.values.flatMap { $0 }.sorted { ($0.track, $0.from) < ($1.track, $1.from) }.filter { seen.insert("\($0.track) \($0.from)").inserted }
        }
    }

    /// A seeded place (``testTheDigestsAndroidIsHeldTo()``).
    private static func digest(seed: UInt64) -> String {
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func add(_ value: Double) {
            var bits = value.bitPattern
            for _ in 0..<8 {
                hash = (hash ^ (bits & 0xFF)) &* 0x100_0000_01B3
                bits >>= 8
            }
        }
        let slopeX = Double(next(61) - 30) / 1_000, slopeY = Double(next(61) - 30) / 1_000, wave = Double(next(5))
        let ground: (Double, Double) -> Double = { x, y in
            let along = x / 400 - (x / 400).rounded(.down)
            return 60 + slopeX * x + slopeY * y + wave * along * (1 - along)
        }
        let sites = (0..<(1 + next(3))).map { index -> Levels.Site in
            let x = Double(next(1_600) - 800), y = Double(next(60) - 30)
            return Levels.Site(id: "\(index)", x: x, y: y, middleX: x + Double(next(21) - 10), middleY: y + Double(next(21) - 10), halfX: Double(40 + next(140)),
                               halfY: Double(10 + next(40)), rail: Double(5 + next(14)), sink: Double(next(4)), base: 0, ceiling: next(3) == 0 ? Double(9 + next(12)) : nil)
        }
        let systems = ["one", "two", HighSpeedStationHeights.system]
        let lines = (0..<(1 + next(5))).map { number -> (number: Int, line: Levels.Line) in
            var at = (x: Double(next(400) - 1_200), y: Double(next(80) - 40)), points: [(x: Double, y: Double)] = [at], height = Double(next(18))
            var heights = [height], nodes = [Levels.Node(latitude: 0, longitude: Double(next(4)))]
            for _ in 0..<(3 + next(12)) {
                at = (at.x + Double(60 + next(200)), at.y + Double(next(41) - 20))
                height = max(0, height + Double(next(5) - 2) / 2)
                points.append(at)
                heights.append(height)
                nodes.append(Levels.Node(latitude: 1, longitude: Double(next(30))))
            }
            return (number, Levels.Line(system: systems[next(5) % 3], isTunnel: next(6) == 0, points: points, heights: heights, nodes: nodes))
        }
        let levels = Levels(sites: sites, lines: lines, ground: ground)
        add(Double(levels.levels.count))
        for level in levels.levels {
            add(level.height)
            add(level.over)
            add(level.ramp)
            add(Double(level.holds.count))
        }
        for (number, line) in lines where !line.isTunnel {
            for step in 0..<40 {
                let along = line.along[line.along.count - 1] * Double(step) / 39
                add(levels.raised(Double(step % 12), track: number, at: along, ground: ground(along - 1_000, line.points[0].y)))
            }
        }
        let digits = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }

    private static let digests = [
        "f7c8ba91f94a3b8a", "054843836916903f", "872c49038821a541", "3456face904a66a5",
        "a6ce136c49bd0ca2", "dd59b92b2a78f7ce", "a4b7558f02959b45", "56d8cd18f364a265",
        "56d8cd18f364a265", "987551da56bbeac1", "8eaf7f6b0aaec59d", "379a725566af5546",
        "4c9eebc86f26faec", "5839faa3048c5a3b", "958815568319debf", "630fb2cf0eedb600",
        "6099a28d01aff6eb", "b08c59d239463dca", "c78c575940941e05", "56d8cd18f364a265",
        "f4b351529f4a4306", "3a56f5b897830608", "ac12420c0e1bc4cc", "56d8cd18f364a265",
    ]
}
