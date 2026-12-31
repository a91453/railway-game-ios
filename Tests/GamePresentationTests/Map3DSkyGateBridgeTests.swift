import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2236: Sky Gate Bridge R to Kansai Airport: the studio's four pieces
/// as they were passed, laid as its table lays them and closed at every joint;
/// the two tracks JR and Nankai share (decision 2305) level on the lower deck
/// whichever line is bought first, with room for a train and its wires; the
/// map's road on the upper deck; and a line bought before it left as it was.
@MainActor
final class Map3DSkyGateBridgeTests: XCTestCase {
    private typealias Bridge = Map3DSkyGateBridge

    // MARK: - Read-only shared sessions, scenes, base map and solid (decision 2472)

    private struct Game: @unchecked Sendable {
        let snapshot: RailwaySnapshot
        let frame: RealWorldFrame
        let ground: OverseasGround
        let builder: Map3DScene.Builder
    }

    private static var sessions: [String: GameSession] = [:]
    private static var games: [String: Game] = [:]
    private static var sharedRailwaysWithoutWays: RealRailways?
    private static var sharedBaseMap: Map3DBaseMap?
    private static var sharedSolid: Solid?

    override class func tearDown() {
        MainActor.assumeIsolated {
            sessions = [:]
            games = [:]
            sharedRailwaysWithoutWays = nil
            sharedBaseMap = nil
            sharedSolid = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// Every triangle kept, and near and far as wide and high as the studio
    /// measured them.
    func testThePiecesAreTheStudios() throws {
        let pieces: [(name: String, near: Int, far: Int, length: Float, width: Float, top: Float)] = [
            ("jp-skygate-truss-span", 3_596, 1_224, 150, 29.5, 31.68), ("jp-skygate-truss-end-pier", 740, 240, 14, 24, 6.5),
            ("jp-skygate-approach-box", 1_604, 368, 75, 29.5, 31.68), ("jp-skygate-abutment", 520, 200, 28, 34, 7.11),
        ]
        XCTAssertEqual(Bridge.encoded.count, 2 * pieces.count)
        for piece in pieces {
            for (full, triangles) in [(true, piece.near), (false, piece.far)] {
                let model = Bridge.model(piece.name, full: full)
                XCTAssertEqual(model.indices.count / 3, triangles, piece.name)
                func extent(_ values: [Float]) -> Float { (values.max() ?? 0) - (values.min() ?? 0) }
                XCTAssertEqual(extent(model.vertices.map(\.x)), piece.length, accuracy: 0.05, piece.name)
                XCTAssertEqual(extent(model.vertices.map(\.y)), piece.width, accuracy: 0.05, piece.name)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).min()), 0, accuracy: 0.01, piece.name)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()) - Bridge.sink, piece.top, accuracy: 0.05, piece.name)
            }
        }
    }

    /// On the studio's own plane, its line's own place: the 34 pieces of its
    /// table but the abutment out at sea, each at its bearing, its length and
    /// its cuts (`clear-links.json`).
    func testTheSpansAreTheStudiosTable() throws {
        let origin = Bridge.bends[0], east = 111_320 * cos(34.425675 * Double.pi / 180)
        let placed = Bridge.placed(aside: 0, atStart: 0) { latitude, longitude in
            Map3DPoint(Float((longitude - origin.longitude) * east), 0, Float((origin.latitude - latitude) * 110_574))
        }
        XCTAssertEqual(placed.joints.count, 33)
        XCTAssertEqual(placed.spans.map(\.model), Array(repeating: "jp-skygate-approach-box", count: 7) + Array(repeating: "jp-skygate-truss-span", count: 18)
            + ["jp-skygate-truss-end-pier"] + Array(repeating: "jp-skygate-approach-box", count: 7) + ["jp-skygate-abutment"])
        let length = zip(placed.joints, placed.joints.dropFirst()).reduce(Float(0)) { $0 + ($1.1 - $1.0).length }
        XCTAssertEqual(length, 3_648.16, accuracy: 0.05)
        let bearings: [Float] = Array(repeating: 311.8024, count: 7) + Array(repeating: 312.28, count: 19) + [313.3, 314.6, 316.9, 319.2, 320.7, 321, 321.1, 141.1]
        let cuts: [Float] = [0.004168, 0.008901, 0.011345, 0.020074, 0.020074, 0.013091, 0.002618, 0.000873]
        var bend = 0
        for (span, bearing) in zip(placed.spans, bearings) {
            let turned = (90 - span.turn).truncatingRemainder(dividingBy: 360)
            XCTAssertEqual(turned < 0 ? turned + 360 : turned, bearing, accuracy: 0.01, span.model)
            if span.length > 0 { XCTAssertEqual(span.stretch, bend == 0 ? 0.80602 : 1, accuracy: 0.0002) }
            // The last box's far end is square to it.
            guard abs(span.skewOut) > 1e-5 else { continue }
            XCTAssertEqual(span.skewOut, cuts[bend], accuracy: 0.0002)
            bend += 1
        }
        XCTAssertEqual(bend, cuts.count)
    }

    /// Where it stands on the map: every two spans' faces at a joint close on
    /// each other across the whole road, as do their lower decks.
    func testTheSpansMeetAtEveryJoint() throws {
        let game = try Self.game([])
        let placed = game.builder.skyGateBridge(frame: game.frame)
        let spans = placed.spans.filter { $0.length > 0 }
        XCTAssertEqual(spans.count, 32)
        /// The road's corners at a span's end face, left and right.
        func corners(_ span: Bridge.Span, _ end: Float) -> [Map3DPoint] {
            var face = LandmarkMesh(full: true)
            for side in [Bridge.half, -Bridge.half] {
                face.vertices.append(Map3DVertex(Map3DPoint(end * span.length / 2, side, 0), normal: Map3DPoint(0, 0, 1), color: 0, u: 0, v: 0, layer: 0))
            }
            return span.fitted(face).placed(origin: span.middle, ground: 0, rotation: span.turn).vertices.map { Map3DPoint($0.x, 0, $0.z) }
        }
        var worst: Float = 0
        for (a, b) in zip(spans, spans.dropFirst()) {
            for (p, q) in zip(corners(a, 1), corners(b, -1)) { worst = max(worst, (p - q).length) }
        }
        print("DECISION-2236 the widest gap at a joint \(worst) m; the first span's stretch \(spans[0].stretch), a truss's \(spans[9].stretch)")
        XCTAssertLessThan(worst, 0.01)
    }

    /// JR's Kansai Airport Line or Nankai's Airport Line, once bought, on the
    /// lower deck from end to end: level, two tracks between the barriers,
    /// nothing of the bridge in the space a train and its wires take; with the
    /// Haruka too, and the same two tracks for both companies (decision 2305),
    /// whichever is bought first.
    func testTheTrainsRunOnItsLowerDeck() throws {
        struct DeckReport: Sendable {
            let order: [String]
            let deckLength: Float
            let deckSide: Float
            let laid: Float
            let minHeight: Float?
            let maxHeight: Float?
            let minAcross: Float?
            let maxAcross: Float?
            let beyond: [Int: Float]
            let obstruction: String?
        }

        let boughtOrders = Self.orders.filter { !$0.isEmpty }
        let prepared = try Self.prepareGames(boughtOrders.map { ($0, false) })
        let solid = Self.solid(for: prepared[0])
        let reports = try Self.parallel(boughtOrders.count) { index -> DeckReport in
            let order = boughtOrders[index], game = prepared[index]
            let deck = try XCTUnwrap(game.builder.skyGateDeck, "\(order): the bridge does not stand")
            var laid: Float = 0, minHeight = Float.infinity, maxHeight = -Float.infinity
            var minAcross = Float.infinity, maxAcross = -Float.infinity, hasSamples = false
            var beyond: [Int: Float] = [:], obstruction: String?
            for edge in game.snapshot.edges {
                let points = edge.geometry.points.map { game.builder.point($0) }
                for (a, b) in zip(points, points.dropFirst()) {
                    let steps = max(1, Int(((b - a).length / 4).rounded(.up)))
                    for step in 0..<steps {
                        let p = a + (b - a) * (Float(step) / Float(steps)), at = deck.place(p), rail = p.y + Map3DScene.railLift
                        guard abs(at.across) < deck.clear, at.along > -400, at.along < deck.length + 400 else { continue }
                        if at.along < 0 || at.along > deck.length { beyond[Int(at.along / 50) * 50] = rail }
                        guard at.along > 0.5, at.along < deck.length - 0.5 else { continue }
                        laid += (b - a).length / Float(steps)
                        minHeight = min(minHeight, rail); maxHeight = max(maxHeight, rail)
                        minAcross = min(minAcross, at.across); maxAcross = max(maxAcross, at.across)
                        hasSamples = true
                        // A train and its wires: 1.7 m either side, from the
                        // rails to 6.4 m over them.
                        guard step % 4 == 0, obstruction == nil else { continue }
                        for side in [Float(-1.7), 0, 1.7] {
                            let q = deck.point(along: at.along, across: at.across + side)
                            if let height = solid.firstInRange(q.x, q.z, low: rail + 0.05, high: rail + 6.4) {
                                obstruction = "\(order): in the train's way \(at) \(side) \(height)"
                                break
                            }
                        }
                    }
                }
            }
            return DeckReport(
                order: order, deckLength: deck.length, deckSide: deck.side, laid: laid,
                minHeight: hasSamples ? minHeight : nil, maxHeight: hasSamples ? maxHeight : nil,
                minAcross: hasSamples ? minAcross : nil, maxAcross: hasSamples ? maxAcross : nil,
                beyond: beyond, obstruction: obstruction
            )
        }
        for r in reports {
            if let obstruction = r.obstruction { XCTFail(obstruction) }
            print("DECISION-2236 \(r.order): \(r.laid) m of track on the deck of \(r.deckLength) m, rails \(r.minHeight ?? 0) to \(r.maxHeight ?? 0) m, "
                + "\(r.minAcross ?? 0) to \(r.maxAcross ?? 0) m to the left")
            print("DECISION-2236   past its ends " + r.beyond.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", "))
            XCTAssertEqual(r.laid, 2 * r.deckLength, accuracy: 40, "\(r.order)")
            XCTAssertEqual(try XCTUnwrap(r.minHeight), Bridge.rail, accuracy: 0.05, "\(r.order)")
            XCTAssertEqual(try XCTUnwrap(r.maxHeight), Bridge.rail, accuracy: 0.05, "\(r.order)")
            XCTAssertGreaterThan(try XCTUnwrap(r.minAcross), -r.deckSide)
            XCTAssertLessThan(try XCTUnwrap(r.maxAcross), r.deckSide)
        }
    }

    /// It stands with nothing bought and with only Nankai's line; in full close by and from afar, its straight
    /// truss spans one shared mesh, its feet and its lamps' tops over the sea
    /// where the studio has them; and the game draws its rails on it, their
    /// beds down to its floor, and none of its own viaduct.
    func testItStandsWithTheTrackOnIt() throws {
        struct StandReport: Sendable {
            let order: [String]
            let hasDeck: Bool
            let addedCount: Int
            let sharedCount: Int
            let meshBounds: [(min: Float?, max: Float?)]
        }

        let orders = Self.orders
        let prepared = try Self.prepareGames(orders.map { ($0, false) })
        let reports = try Self.parallel(orders.count) { index -> StandReport in
            let order = orders[index], game = prepared[index]
            var builder = game.builder
            builder.shared = Map3DSharedBuild()
            let hasDeck = builder.skyGateDeck != nil
            let addedCount = builder.addSkyGateBridge(frame: game.frame)
            let sharedCount = builder.state.sharedLandmarks.instances.values.reduce(0) { $0 + $1.count }
            let meshBounds: [(Float?, Float?)] = [builder.nearMeshes, builder.farMeshes].map { meshes in
                var lo = Float.infinity, hi = -Float.infinity, found = false
                for mesh in meshes.values {
                    for v in mesh.vertices { lo = min(lo, v.y); hi = max(hi, v.y); found = true }
                }
                return found ? (lo, hi) : (nil, nil)
            }
            return StandReport(order: order, hasDeck: hasDeck, addedCount: addedCount, sharedCount: sharedCount, meshBounds: meshBounds)
        }
        for r in reports {
            XCTAssertTrue(r.hasDeck, "\(r.order)")
            XCTAssertEqual(r.addedCount, 34, "\(r.order)")
            XCTAssertEqual(r.sharedCount, 16)
            for bounds in r.meshBounds {
                XCTAssertEqual(try XCTUnwrap(bounds.min), -4, accuracy: 0.02)
                XCTAssertEqual(try XCTUnwrap(bounds.max), 31.68, accuracy: 0.05)
            }
        }
        let game = try Self.game(["jrwest:R", "jrwest:S"]), deck = try XCTUnwrap(game.builder.skyGateDeck)
        var builder = game.builder
        _ = builder.addTrack(game.snapshot)
        let drawn = builder.nearMeshes.values.flatMap(\.vertices).filter { v in
            let at = deck.place(Map3DPoint(v.x, 0, v.z))
            return at.along > 1 && at.along < deck.length - 1 && abs(at.across) < deck.clear
        }.map(\.y)
        XCTAssertEqual(try XCTUnwrap(drawn.min()), Bridge.floor - 0.05, accuracy: 0.03)
        XCTAssertLessThan(try XCTUnwrap(drawn.max()), Bridge.rail + 0.25)
        // And up to it from Rinku Town on a viaduct, though the game's rules
        // make some 130 m of it an embankment.
        func before(_ line: [Map3DPoint]) -> Bool {
            line.allSatisfy { p in
                let at = deck.place(p)
                return at.along > -Bridge.approach && at.along < 1 && abs(at.across) < 25
            }
        }
        let laid = builder.shared.samples(of: game.snapshot).edges.joined().filter { before($0.line.map { builder.point($0) }) }
        XCTAssertEqual(laid.filter { $0.kind == .embankment }.count, 2)
        let lines = builder.state.track.trackLines.filter { before($0.points) }
        XCTAssertEqual(lines.count, laid.count)
        XCTAssertTrue(lines.allSatisfy { $0.kind == .viaduct || $0.kind == .bridge })
    }

    /// Decision 2421: the camera behind a train goes through it under the
    /// road, clear of the bridge and of the wires all the way; not where the
    /// line was bought before the bridge and runs at another height.
    func testTheFollowingCameraGoesUnderTheRoad() throws {
        let prepared = try Self.prepareGames([(["jrwest:R", "jrwest:S"], false), (["jrwest:R"], true)])
        let game = prepared[0], old = prepared[1]
        let line = game.builder.skyGateBridge(frame: game.frame).line
        let deck = try XCTUnwrap(Map3DUpperDeck.skyGate(line, under: game.builder.trackCover))
        XCTAssertNil(Map3DUpperDeck.skyGate(old.builder.skyGateBridge(frame: old.frame).line, under: old.builder.trackCover))
        let solid = Self.solid(for: game), along = deck.line
        for port in [(width: Float(390), height: Float(844)), (844, 390)] {
            let follow = Map3DFollow(train: TrainID(rawValue: 1))
            var hold = Map3DFollowGroundHold(), camera = Map3DCamera(viewport: port), clear = Float.infinity, across: Float = 0, seen = 0
            for step in 0..<3_900 {
                let at = -100 + Float(step), rail = along.point(along: at, across: 2.5) + Map3DPoint(0, Bridge.rail + max(0, -at) * 0.011, 0)
                let forward = (along.point(along: at + 1, across: 2.5) - along.point(along: at, across: 2.5)).normalized!
                let pose = Map3DFollow.Pose(forward: forward, nose: rail, rail: rail, middle: rail - forward * 80, length: 160, speed: 36)
                let open = follow.camera(following: pose, from: camera, elapsed: 1 / 36, turnsAtOnce: step == 0)
                camera = hold.held(open, following: follow, pose: pose, at: Double(step) / 36, openings: [], decks: [deck], reduceMotion: false,
                                   over: { _, _ in (0, 0) })
                let eye = camera.eye, place = along.place(eye)
                guard place.along > 1, place.along < along.length - 1 else { continue }
                XCTAssertEqual(eye.y, 16.7, accuracy: 0.05)
                across = max(across, abs(place.across))
                clear = solid.minVerticalDistance(eye.x, eye.z, from: eye.y, current: clear)
                seen += 1
            }
            print("DECISION-2421 \(port): \(seen) m under the road, up to \(across) m aside, \(clear) m clear of the bridge")
            XCTAssertGreaterThan(seen, 3_300)
            // Its approach boxes' frames cross 17.4 m up, the overhead line
            // hangs 15.9 m up: half way between.
            XCTAssertGreaterThan(clear, 0.7)
        }
    }

    /// The map's two carriageways run on the upper deck from end to end, a
    /// little over it, within its edges and on their own sides, with no pier of
    /// the road's under them, and go on past its ends, at Rinku Town over the
    /// railway until it is out from under them, and over Nankai's tracks too,
    /// which come under it farther back (decision 2305).
    func testTheRoadRunsOnItsUpperDeck() throws {
        struct RoadReport: Sendable {
            let order: [String]
            let deckLength: Float
            let off: Float
            let lowest: Float
            let endsLog: String
            let endSidesCount: Int
            let coveredCounts: [(Bool, Int)]
            let maxAcrossErr: Float
            let allOnArchBridge: Bool
            let hasGroundMotorwayOnDeck: Bool
            let otherRoadsEqual: Bool
        }

        let roadOrders: [[String]] = [[], ["jrwest:R", "jrwest:S"], ["jrwest:R", "jrwest:S", "nankai:NK", "nankai:NKA"]]
        let prepared = try Self.prepareGames(roadOrders.map { ($0, false) })
        let before = try Self.baseMap(prepared[0])
        let reports = try Self.parallel(roadOrders.count) { index -> RoadReport in
            let order = roadOrders[index], game = prepared[index]
            let deck = try XCTUnwrap(game.builder.skyGateDeck)
            var builder = game.builder
            builder.shared = Map3DSharedBuild()
            let map = before.carried(on: deck)
            let bridges = builder.bridgeDecks(of: map, frame: game.frame)
            var covered: [Bool: Set<Int>] = [true: [], false: []], off: Float = 0, lowest = Float.infinity
            var maxAcrossErr: Float = 0, allOnArchBridge = true
            for piece in bridges.pieces.indices where bridges.pieces[piece].kind == .motorway && !bridges.pieces[piece].isRamp {
                let points = bridges.pieces[piece].points
                for (a, b) in zip(points, points.dropFirst()) {
                    let steps = max(1, Int((((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot() / 8).rounded(.up)))
                    for step in 0...steps {
                        let share = Double(step) / Double(steps), p = Map3DBaseMap.Point(x: a.x + (b.x - a.x) * share, z: a.z + (b.z - a.z) * share)
                        let at = deck.place(Map3DPoint(Float(p.x), 0, Float(p.z)))
                        if at.along > -430, at.along < -1, abs(at.across) < 30 {
                            let top = builder.drawnGround(x: Float(p.x), z: Float(p.z)) + builder.pieceRise(bridges, piece: piece, at: p)
                            lowest = min(lowest, top)
                        }
                        guard at.along > 1, at.along < deck.length - 1, abs(at.across) < 30 else { continue }
                        maxAcrossErr = max(maxAcrossErr, abs(abs(at.across) - Float(Bridge.carriageway)))
                        covered[at.across > 0]!.insert(Int(at.along / 20))
                        let top = builder.drawnGround(x: Float(p.x), z: Float(p.z)) + builder.pieceRise(bridges, piece: piece, at: p)
                            + Map3DScene.Builder.lift(of: .motorway)
                        off = max(off, abs(top - Bridge.road - Map3DArchBridgeDeck.roadOver))
                        if !builder.standsOnArchBridge(x: Float(p.x), z: Float(p.z)) { allOnArchBridge = false }
                    }
                }
            }
            let ends = bridges.ends.map { (deck.place(Map3DPoint(Float($0.point.x), 0, Float($0.point.z))), $0.rise, $0.grade, $0.roads.count) }
                .filter { $0.0.along > deck.length - 60 && abs($0.0.across) < 40 }
            let hasGroundMotorway = map.groundRoads.contains { road in
                road.kind == .motorway && road.points.contains { p in
                    let at = deck.place(Map3DPoint(Float(p.x), 0, Float(p.z)))
                    return at.along > 1 && at.along < deck.length - 1 && abs(at.across) < 12
                }
            }
            let otherEqual = map.roads.filter { $0.kind != .motorway }.count == before.roads.filter { $0.kind != .motorway }.count
            return RoadReport(
                order: order, deckLength: deck.length, off: off, lowest: lowest,
                endsLog: "\(ends)", endSidesCount: Set(ends.map { $0.0.across > 0 }).count,
                coveredCounts: [(true, covered[true]!.count), (false, covered[false]!.count)],
                maxAcrossErr: maxAcrossErr, allOnArchBridge: allOnArchBridge,
                hasGroundMotorwayOnDeck: hasGroundMotorway, otherRoadsEqual: otherEqual
            )
        }
        for r in reports {
            print("DECISION-2236 \(r.order) the road up to \(r.off) m off its height, before it down to \(r.lowest) m; past the airport's end \(r.endsLog)")
            XCTAssertLessThanOrEqual(r.maxAcrossErr, 0.05)
            XCTAssertTrue(r.allOnArchBridge)
            for (side, count) in r.coveredCounts { XCTAssertEqual(count, Int(r.deckLength / 20) + 1, accuracy: 1, "\(side)") }
            XCTAssertLessThan(r.off, 0.05)
            // Nankai's rails are up to 14.87 m there: a train and its wires'
            // 6.4 m and the road's girder under its top.
            XCTAssertGreaterThan(r.lowest, 14.87 + 6.4 + Map3DElevatedLook.roadBridge.girderDepth)
            XCTAssertEqual(r.endSidesCount, 2)
            XCTAssertFalse(r.hasGroundMotorwayOnDeck)
            XCTAssertTrue(r.otherRoadsEqual)
        }
    }

    /// A line bought before this decision runs at the height every bridge has:
    /// the bridge stays away.
    func testALineBoughtBeforeItIsLeftAsItWas() throws {
        let game = try Self.game(["jrwest:R", "jrwest:S"], before: true)
        var builder = game.builder
        XCTAssertNil(builder.skyGateDeck)
        XCTAssertEqual(builder.addSkyGateBridge(frame: game.frame), 0)
        XCTAssertTrue(builder.archBridges().isEmpty)
    }

    // MARK: -

    private static let orders = [[], ["jrwest:R", "jrwest:S"], ["jrwest:R", "jrwest:S", "jrwest:HRK"], ["nankai:NK", "nankai:NKA"],
                                 ["jrwest:R", "jrwest:S", "nankai:NK", "nankai:NKA"], ["nankai:NK", "nankai:NKA", "jrwest:R", "jrwest:S"]]

    private static func key(_ lines: [String], before: Bool) -> String { "\(lines) \(before)" }

    /// A read-only cached session with `lines` bought in order, extending any
    /// shared prefix via `GameSession.copy()` so Kansai opens once and shared
    /// line prefixes are bought once.
    private static func session(_ lines: [String], before: Bool = false) throws -> GameSession {
        let k = key(lines, before: before)
        if let held = sessions[k] { return held }
        let made: GameSession
        if lines.isEmpty {
            if before {
                let copy = try session([], before: false).copy()
                copy.railways = try railwaysWithoutWays()
                copy.realRailwayTracesMemo = nil
                copy.buyableRealLinesMemo = nil
                made = copy.kept()
            } else {
                made = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic).kept()
            }
        } else {
            let prefix: [String]
            if before, lines.count > 1 {
                prefix = Array(lines.prefix(1))
            } else if !before, lines.count > 2 {
                prefix = Array(lines.prefix(2))
            } else {
                prefix = []
            }
            let copy = try session(prefix, before: before).copy()
            _ = try SharedStationLayoutTests.buy(Array(lines.dropFirst(prefix.count)), on: copy)
            made = copy.kept()
        }
        sessions[k] = made
        return made
    }

    /// A game with `lines` bought in that order and the scene round the whole
    /// bridge, its decks asked; `before`, laid as before the bridge had its
    /// height.
    private static func game(_ lines: [String], before: Bool = false) throws -> Game {
        try prepareGames([(lines, before)])[0]
    }

    private static func prepareGames(_ requests: [([String], Bool)]) throws -> [Game] {
        struct Pending: @unchecked Sendable {
            let key: String
            let world: GameWorld
            let heights: HeightGrid?
            let water: WaterGrid?
            let ground: OverseasGround
        }
        let ground = try KansaiRailwaysTests.ground()
        var pending: [Pending] = [], seen = Set<String>()
        for (lines, before) in requests {
            let k = key(lines, before: before)
            guard games[k] == nil, seen.insert(k).inserted else { continue }
            let s = try session(lines, before: before)
            pending.append(Pending(key: k, world: s.world, heights: s.heights, water: s.water, ground: ground))
        }
        if !pending.isEmpty {
            let items = pending
            let built = try parallel(items.count) { index -> (String, Game) in
                let item = items[index]
                let world = item.world, snapshot = world.railwaySnapshot()
                let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre), half = 2_300.0
                let at = frame.worldPosition(latitude: 34.42608633, longitude: 135.27870967)
                let region = WorldRegion(minX: at.x - half * metre, minY: at.y - half * metre, maxX: at.x + half * metre, maxY: at.y + half * metre)
                var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: item.heights)
                builder.state.water.grid = item.water
                builder.levelGround(under: snapshot)
                _ = builder.railDecks(snapshot, frame: frame)
                builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
                builder.target = .near
                return (item.key, Game(snapshot: snapshot, frame: frame, ground: item.ground, builder: builder))
            }
            for (k, builtGame) in built { games[k] = builtGame }
        }
        return requests.map { games[key($0.0, before: $0.1)]! }
    }

    /// The railways read from a pack whose bridges name no way, as every
    /// bridge was laid before (`Map3DOunaskoskenSiltaTests`).
    private static func railwaysWithoutWays() throws -> RealRailways {
        if let sharedRailwaysWithoutWays { return sharedRailwaysWithoutWays }
        let from = BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("MapPacks/kansai"), files = FileManager.default
        let to = files.temporaryDirectory.appendingPathComponent("kansai-\(UUID().uuidString)")
        try files.createDirectory(at: to, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: to) }
        for name in try files.contentsOfDirectory(atPath: from.path) {
            if name == "rail_structures.json" {
                let text = try String(contentsOf: from.appendingPathComponent(name), encoding: .utf8)
                XCTAssertTrue(text.contains("394999725"))
                try text.replacingOccurrences(of: "394999725", with: "1").write(to: to.appendingPathComponent(name), atomically: true, encoding: .utf8)
            } else {
                try files.createSymbolicLink(at: to.appendingPathComponent(name), withDestinationURL: from.appendingPathComponent(name))
            }
        }
        let pack = MapPack(root: to)
        let loaded = try XCTUnwrap(RealRailways.load(overseas: [.kansai], pack: { _ in pack }) { try BundledRealData.file($0, $1) }.railways)
        sharedRailwaysWithoutWays = loaded
        return loaded
    }

    private static func baseMap(_ game: Game) throws -> Map3DBaseMap {
        if let sharedBaseMap { return sharedBaseMap }
        let maps = game.ground.baseMaps
        let decoded = try Map3DBaseMap(tiles: BaseMapTiles(data: XCTUnwrap(maps.first), cities: Array(maps.dropFirst())),
                                       frame: game.frame, region: game.builder.region,
                                       originX: game.builder.originX, originY: game.builder.originY)
        sharedBaseMap = decoded
        return decoded
    }

    private static func solid(for game: Game) -> Solid {
        if let sharedSolid { return sharedSolid }
        let built = Solid(game.builder.skyGateBridge(frame: game.frame))
        sharedSolid = built
        return built
    }

    /// The bridge's triangles from above, by the 8 m squares they reach,
    /// stored as flat value structs for zero-allocation queries.
    private struct Solid: Sendable {
        struct Tri: Sendable {
            let minX, maxX, minZ, maxZ: Float
            let ax, ay, az, dx1, dy1, dz1, dx2, dy2, dz2, area: Float
        }

        private let cells: [SIMD2<Int32>: [Tri]]

        @MainActor init(_ placed: Map3DSkyGateBridge.Placed) {
            var grid: [SIMD2<Int32>: [Tri]] = [:]
            for span in placed.spans {
                let mesh = span.fitted(Map3DSkyGateBridge.model(span.model, full: true)).placed(origin: span.middle, ground: -Map3DSkyGateBridge.sink, rotation: span.turn)
                for start in stride(from: 0, to: mesh.indices.count, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[start])]
                    let b = mesh.vertices[Int(mesh.indices[start + 1])]
                    let c = mesh.vertices[Int(mesh.indices[start + 2])]
                    let dx1 = b.x - a.x, dz1 = b.z - a.z, dx2 = c.x - a.x, dz2 = c.z - a.z
                    let area = dx1 * dz2 - dx2 * dz1
                    guard abs(area) > 1e-6 else { continue }
                    let tMinX = min(a.x, min(b.x, c.x)), tMaxX = max(a.x, max(b.x, c.x))
                    let tMinZ = min(a.z, min(b.z, c.z)), tMaxZ = max(a.z, max(b.z, c.z))
                    let tri = Tri(minX: tMinX, maxX: tMaxX, minZ: tMinZ, maxZ: tMaxZ,
                                  ax: a.x, ay: a.y, az: a.z, dx1: dx1, dy1: b.y - a.y, dz1: dz1,
                                  dx2: dx2, dy2: c.y - a.y, dz2: dz2, area: area)
                    for x in Int32((tMinX / 8).rounded(.down))...Int32((tMaxX / 8).rounded(.down)) {
                        for z in Int32((tMinZ / 8).rounded(.down))...Int32((tMaxZ / 8).rounded(.down)) {
                            grid[SIMD2(x, z), default: []].append(tri)
                        }
                    }
                }
            }
            cells = grid
        }

        func firstInRange(_ x: Float, _ z: Float, low: Float, high: Float) -> Float? {
            guard let tris = cells[SIMD2(Int32((x / 8).rounded(.down)), Int32((z / 8).rounded(.down)))] else { return nil }
            for t in tris where x >= t.minX && x <= t.maxX && z >= t.minZ && z <= t.maxZ {
                let v = ((x - t.ax) * t.dz2 - t.dx2 * (z - t.az)) / t.area
                let w = (t.dx1 * (z - t.az) - (x - t.ax) * t.dz1) / t.area
                guard v >= 0, w >= 0, v + w <= 1 else { continue }
                let h = t.ay + t.dy1 * v + t.dy2 * w
                if h > low && h < high { return h }
            }
            return nil
        }

        func minVerticalDistance(_ x: Float, _ z: Float, from y: Float, current: Float) -> Float {
            guard let tris = cells[SIMD2(Int32((x / 8).rounded(.down)), Int32((z / 8).rounded(.down)))] else { return current }
            var best = current
            for t in tris where x >= t.minX && x <= t.maxX && z >= t.minZ && z <= t.maxZ {
                let v = ((x - t.ax) * t.dz2 - t.dx2 * (z - t.az)) / t.area
                let w = (t.dx1 * (z - t.az) - (x - t.ax) * t.dz1) / t.area
                guard v >= 0, w >= 0, v + w <= 1 else { continue }
                let h = t.ay + t.dy1 * v + t.dy2 * w
                best = min(best, abs(h - y))
            }
            return best
        }
    }

    nonisolated private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        try Map3DWuriStationsTests.parallel(count, work)
    }
}
