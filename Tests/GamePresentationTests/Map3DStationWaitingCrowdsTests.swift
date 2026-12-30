import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2438: the people waiting on the station landmarks' own
/// platforms (``Map3DScene/Builder/addStationDeckLife(_:frame:suppressed:)``):
/// one crowd a platform, every one of a full one on the model's platform,
/// clear of the tracks and of what stands on it. The stations read here are
/// those bought by themselves; every one of decision 2426's is checked the
/// same way by its report (``Map3DStationDecksTests``).
@MainActor
final class Map3DStationWaitingCrowdsTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder
    private typealias Decks = Map3DStationDecks

    // MARK: - The check

    /// What was met in one platform's crowd, for the decision.
    struct Met {
        /// How far the model's floor is from under a person's feet, most.
        var floor: Float = 0
        /// The nearest a person's middle is to anything standing there, 1 m
        /// at most.
        var thing: Float = 1
        /// The nearest a person's middle is to any track's.
        var track: Float = .infinity
        /// Of the people, how many have another within 0.4 m.
        var touching = 0
    }

    /// A triangle on the ground's plan, what of it is between two heights,
    /// and how far `p` is from it (0 in it).
    private static func distance(_ p: Map3DPoint, to triangle: [Map3DPoint], between low: Float, _ high: Float) -> Float {
        var piece = triangle
        for (bound, over) in [(low, true), (high, false)] {
            var kept: [Map3DPoint] = []
            for i in piece.indices {
                let a = piece[i], b = piece[(i + 1) % piece.count], da = over ? a.y - bound : bound - a.y, db = over ? b.y - bound : bound - b.y
                if da >= 0 { kept.append(a) }
                if (da >= 0) != (db >= 0) { kept.append(a + (b - a) * (da / (da - db))) }
            }
            piece = kept
        }
        guard !piece.isEmpty else { return .infinity }
        var best = Float.infinity, left = false, right = false
        for i in piece.indices {
            let a = piece[i], b = piece[(i + 1) % piece.count]
            let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), ap = Map3DPoint(p.x - a.x, 0, p.z - a.z)
            best = min(best, (ap - ab * min(max(ab.dot(ap) / max(ab.dot(ab), 1e-9), 0), 1)).length)
            let turn = ab.x * ap.z - ab.z * ap.x
            if turn > 1e-6 { right = true }
            if turn < -1e-6 { left = true }
        }
        return left != right ? 0 : best
    }

    /// `spot` full, 36 people, at three moments: each on `deck` beside its
    /// rails `line`, clear of every track and of everything of `model` (as
    /// it stands, cut for the trains).
    static func check(_ spot: Map3DStreetLife.Spot, on deck: StationDeck, line: [Map3DPoint], model: Map3DMesh, tracks: [(a: Map3DPoint, b: Map3DPoint)],
                      _ name: String, file: StaticString = #filePath, at source: UInt = #line) throws -> Met {
        let rails = try XCTUnwrap(Map3DStreetLife.Path(line), name), clear = try XCTUnwrap(deck.clear, name)
        XCTAssertEqual(spot.kind, .platform, name, file: file, line: source)
        XCTAssertEqual(spot.station, deck.station, name, file: file, line: source)
        // What of the model is near it, from its floor to over their heads.
        let reach: Float = 2, points = spot.path.points
        let x = points.map(\.x).min()! - reach...points.map(\.x).max()! + reach, z = points.map(\.z).min()! - reach...points.map(\.z).max()! + reach
        let y = points.map(\.y).min()! - 0.5...points.map(\.y).max()! + 2.5
        var near: [(corners: [Map3DPoint], up: Bool, x: ClosedRange<Float>, z: ClosedRange<Float>)] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            func meets(_ values: [Float], _ range: ClosedRange<Float>) -> Bool { values.max()! >= range.lowerBound && values.min()! <= range.upperBound }
            guard meets(corners.map(\.y), y), meets(corners.map(\.x), x), meets(corners.map(\.z), z) else { continue }
            near.append((corners.map(\.position), corners[0].ny > 0.9, corners.map(\.x).min()! - 1...corners.map(\.x).max()! + 1, corners.map(\.z).min()! - 1...corners.map(\.z).max()! + 1))
        }
        var life = Map3DStreetLife(), activity = Map3DStreetLife.Activity(), met = Met()
        life.spots = [spot]
        activity.platform[deck.station] = Map3DStreetLife.platformCrowd(waiting: 1_000_000, platforms: 1)
        XCTAssertEqual(activity.platform[deck.station], 36)
        for time: Double in [0, 47, 1_234] {
            let frame = life.frame(target: spot.path.at(spot.path.length / 2).point, distance: 300, time: time, detail: .full, activity: activity)
            XCTAssertEqual(frame.people, 36, name, file: file, line: source)
            let feet = frame.instances.map { Map3DPoint($0.transform[12], $0.transform[13], $0.transform[14]) }
            for foot in feet {
                // Where beside the rails.
                var off: (distance: Float, along: Float, out: Float, rail: Float) = (.infinity, 0, 0, 0), before: Float = 0
                for (a, b) in zip(rails.points, rails.points.dropFirst()) {
                    let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), ap = Map3DPoint(foot.x - a.x, 0, foot.z - a.z), length = ab.length
                    let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-9), 0), 1), distance = (ap - ab * share).length
                    if distance < off.distance {
                        off = (distance, before + share * length, (ap.x * -ab.z + ap.z * ab.x) / max(length, 1e-6), a.y + (b.y - a.y) * share)
                    }
                    before += length
                }
                let out = off.distance * (off.out < 0 ? -1 : 1) * deck.side
                XCTAssertTrue(clear.lowerBound - 0.05...clear.upperBound + 0.05 ~= out, "\(name): \(out) m out of \(clear)", file: file, line: source)
                XCTAssertTrue(deck.run.lowerBound - 0.2...deck.run.upperBound + 0.2 ~= off.along, "\(name): \(off.along) m along \(deck.run)", file: file, line: source)
                XCTAssertEqual(foot.y - off.rail, deck.top + 0.01, accuracy: 0.02, "\(name): their height", file: file, line: source)
                for track in tracks where abs((track.a.y + track.b.y) / 2 - off.rail) < Decks.sameLevel {
                    met.track = min(met.track, distance(foot, to: [track.a, track.b], between: -.greatestFiniteMagnitude, .greatestFiniteMagnitude))
                }
                // The floor under them, and what stands round them.
                var floor = Float.infinity
                for (corners, up, x, z) in near where x.contains(foot.x) && z.contains(foot.z) {
                    if up, distance(foot, to: corners, between: foot.y - 0.3, foot.y + 0.3) == 0 {
                        floor = min(floor, abs(Map3DDeckSurfaces.Face(a: corners[0], b: corners[1], c: corners[2], colour: 0).height(x: foot.x, z: foot.z).map { $0 - foot.y } ?? .infinity))
                    }
                    met.thing = min(met.thing, distance(foot, to: corners, between: foot.y + Decks.level, foot.y + Map3DTrackClearance.personHeight))
                }
                met.floor = max(met.floor, floor)
            }
            met.touching = max(met.touching, feet.indices.filter { i in feet.indices.contains { $0 != i && (feet[$0] - feet[i]).length < 0.4 } }.count)
        }
        XCTAssertGreaterThanOrEqual(met.track, Decks.trackClear - 0.02, "\(name): from a track", file: file, line: source)
        XCTAssertGreaterThanOrEqual(met.thing, 0.25, "\(name): from what stands there", file: file, line: source)
        XCTAssertLessThanOrEqual(met.floor, Decks.level + 0.02, "\(name): off the floor", file: file, line: source)
        return met
    }

    /// The crowds of `builder`, whose platforms are laid, against `found`,
    /// the platforms a landmark's own take the place of: one on each that
    /// has room on a model with its own platforms, none on another, the
    /// same once the scene clears the tracks. Returns those with people.
    @discardableResult
    static func check(_ builder: Map3DScene.Builder, found: [(platform: RailwaySnapshot.Platform, line: [Map3DPoint], deck: StationDeck?)],
                      snapshot: RailwaySnapshot, frame: RealWorldFrame, _ name: String) throws -> [(deck: StationDeck, met: Met)] {
        var builder = builder, met: [(StationDeck, Met)] = [], models: [String: Map3DMesh] = [:]
        let grid = builder.trackClearanceGrid()
        var left = builder.streetLife.spots.filter { spot in spot.kind == .platform && found.contains { $0.platform.platform.station == spot.station } }
        // The game's own that stay at those stations have theirs.
        left.removeAll { spot in builder.state.platforms.laidPlatforms.contains { $0.station == spot.station && $0.line.contains { ($0 - spot.path.points[0]).length < 8 } } }
        for (_, line, deck) in found {
            guard let deck, deck.crowd != nil, let landmark = Map3DLandmarkRegistry.registration(deck.landmark), landmark.station?.ownsPlatforms == true else { continue }
            let spot = try XCTUnwrap(builder.deckLife(deck, line: line), name)
            let same = left.filter { $0.path.points == spot.path.points && $0.width == spot.width }
            XCTAssertEqual(same.count, 1, "\(name): one crowd on its platform")
            left.removeAll { $0.path.points == spot.path.points }
            let doors = builder.state.platforms.guides.filter { $0.station == deck.station && $0.edge == deck.edge && $0.line == line }
            XCTAssertFalse(doors.isEmpty, name)
            XCTAssertTrue(doors.allSatisfy { $0.offset * deck.side > 0 }, "\(name): the doors open to the people")
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            let model = models[landmark.id] ?? place.mesh(landmark.model(full: true))
            models[landmark.id] = model
            let kept = Map3DTrackClearance.clipSpots([spot], against: grid, crossings: [])
            XCTAssertEqual(kept.map(\.path.points), [spot.path.points], "\(name): clear of the tracks as it is")
            XCTAssertEqual(kept.map(\.width), [spot.width], name)
            let tracks = place.room.stretches.filter { $0.half == Map3DScene.Builder.stationCarHalf }.map { ($0.a, $0.b) }
            met.append((deck, try check(spot, on: deck, line: line, model: model, tracks: tracks, "\(name) \(deck.edge)")))
        }
        XCTAssertTrue(left.isEmpty, "\(name): \(left.count) crowds on no platform")
        return met
    }

    // MARK: - Made up

    /// Round a bend, the crowd keeps to its side of the rails, along the
    /// stretch it may stand on.
    func testACrowdKeepsToItsStretchRoundABend() throws {
        let world = try makeWorld(width: 2_048, height: 2_048, balance: 0)
        let builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let line = (0...20).map { step -> Map3DPoint in
            let turn = Float(step) * 8 / 300
            return Map3DPoint(300 * (1 - cosf(turn)), 5 + Float(step) * 0.05, -300 * sinf(turn))
        }
        for side: Float in [1, -1] {
            let deck = StationDeck(station: StationID(rawValue: 3), edge: .edge(1), landmark: "", side: side, top: 0.35, modelEdge: [1.9],
                                   clear: 2.6...3.2, run: 40...74, colour: 0)
            let spot = try XCTUnwrap(builder.deckLife(deck, line: line))
            XCTAssertEqual(spot.width, 0.3, accuracy: 0.001)
            XCTAssertEqual(spot.path.length, 34, accuracy: 0.5)
            // A floor under it all, 0.35 m over the rails' lowest.
            _ = try Self.check(spot, on: deck, line: line, model: Self.floor(under: line, over: 0.35), tracks: zip(line, line.dropFirst()).map { ($0, $1) }, "side \(side)")
        }
        let empty = StationDeck(station: StationID(rawValue: 3), edge: .edge(1), landmark: "", side: 1, top: 0.35, modelEdge: [1.9], clear: nil, run: 0...0, colour: 0)
        XCTAssertNil(builder.deckLife(empty, line: line))
    }

    /// A floor 6 m either side of `line`, `over` metres over it.
    private static func floor(under line: [Map3DPoint], over: Float) -> Map3DMesh {
        let across = Map3DMesh.acrossDirections(line), up = Map3DPoint(0, over, 0)
        var vertices: [Map3DVertex] = [], indices: [UInt32] = []
        for i in 0..<(line.count - 1) {
            let first = UInt32(vertices.count)
            for corner in [line[i] - across[i] * 6, line[i] + across[i] * 6, line[i + 1] + across[i + 1] * 6, line[i + 1] - across[i + 1] * 6] {
                vertices.append(Map3DVertex(corner + up, normal: Map3DPoint(0, 1, 0), color: 1))
            }
            indices += [0, 1, 2, 0, 2, 3].map { first + $0 }
        }
        return Map3DMesh(vertices: vertices, indices: indices)
    }

    // MARK: - The stations

    /// Daqing's (all its platforms the model's) and Taichung's (the raised
    /// ones), Tanzi's (one of them across the rails from where the game's
    /// would be), bought by themselves, and Wuri's, too narrow to stand on: a
    /// crowd on each platform with room, none on the others, and no
    /// platform of the game's laid for it. A block of chunks that holds
    /// half of Daqing's has the crowds that start in it as the whole does.
    func testPeopleWaitOnTheModelsPlatforms() throws {
        let session = try Map3DStationDecksTests.taiwan()
        let stations = [("大慶", Map3DDaqingTRAStation.registration, 2), ("臺中", Map3DTaichungTRAStation.registration, 2),
                        ("潭子", Map3DTanziTRAStation.registration, 2), ("烏日", Map3DWuriTRAStation.registration, 0)]
        for (name, _, _) in stations { try Map3DStationDecksTests.buyAlone(name, "tra_sched", in: session) }
        for (name, landmark, crowds) in stations {
            var (builder, snapshot, frame) = try Map3DStationDecksTests.built(landmark, in: session), decks = Decks()
            let found = builder.stationDecks(snapshot, frame: frame, decks: &decks).filter { $0.deck?.landmark == landmark.id }
            XCTAssertEqual(found.count, 2, name)
            XCTAssertEqual(try Self.check(builder, found: found, snapshot: snapshot, frame: frame, name).count, crowds, name)
            let stops = Set(found.map(\.platform.platform.station))
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { stops.contains($0.station) }, name)
            guard name == "大慶" else { continue }
            func crowd(_ builder: Builder) -> [Map3DStreetLife.Spot] { builder.streetLife.spots.filter { $0.kind == .platform && $0.station.map(stops.contains) == true } }
            for region in [(-500, -500, 0, 500), (0, -500, 500, 500)] as [(Double, Double, Double, Double)] {
                let block = try Map3DStationDecksTests.built(landmark, in: session, region: region).0
                for spot in crowd(block) { XCTAssertTrue(crowd(builder).contains { $0.path.points == spot.path.points && $0.width == spot.width }, name) }
            }
        }
    }

    /// The same platforms laid as a four-track station's (decision 1352):
    /// the same people on them, once.
    func testAFourTrackStationsPlatformsHaveThemToo() throws {
        let session = try Map3DStationDecksTests.taiwan(), landmark = Map3DDaqingTRAStation.registration
        try Map3DStationDecksTests.buyAlone("大慶", "tra_sched", in: session)
        let (plain, snapshot, _) = try Map3DStationDecksTests.built(landmark, in: session)
        let platforms = snapshot.platforms.filter { plain.state.platforms.guides.map(\.edge).contains($0.platform.edge) }
        XCTAssertEqual(platforms.count, 2)
        let group = Map3DQuadTrackGroup(id: "test", tracks: [], auxiliaryEdges: Set(platforms.map(\.platform.edge)), islands: platforms.map { platform in
            let guide = plain.state.platforms.guides.first { $0.edge == platform.platform.edge }!
            return Map3DQuadIslandSpec(station: platform.platform.station, islandID: "\(platform.platform.edge)", structure: platform.structure,
                                       faces: [Map3DQuadPlatformFace(faceID: "A", edge: platform.platform.edge, railSide: guide.offset)])
        })
        let quad = try Map3DQuadTrackGroups.$injected.withValue([group]) { try Map3DStationDecksTests.built(landmark, in: session).0 }
        XCTAssertEqual(quad.state.quadTrack.builtPlatforms.count, 2, "laid as a four-track station's")
        XCTAssertTrue(quad.state.quadTrack.builtPlatforms.allSatisfy(\.suppressedByLandmark))
        func crowds(_ builder: Builder) -> [[Map3DPoint]] { builder.streetLife.spots.filter { $0.kind == .platform }.map(\.path.points) }
        XCTAssertEqual(crowds(plain).count, 2)
        XCTAssertEqual(crowds(quad), crowds(plain))
    }
}
