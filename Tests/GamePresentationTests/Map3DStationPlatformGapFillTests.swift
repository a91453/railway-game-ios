import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2442: the strips from the trains to the station landmarks' own
/// platforms (``Map3DPlatformGapFill``), and the models now cut only for the
/// trains (``Map3DStationLandmark/ownsPlatforms``). The stations read here
/// are quick to lay; every one is checked the same way, and against
/// ``filled``, by decision 2426's report (``Map3DStationDecksTests``).
@MainActor
final class Map3DStationPlatformGapFillTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder
    private typealias Decks = Map3DStationDecks
    private typealias Fill = Map3DPlatformGapFill

    /// How many of each station's platforms get a strip, and how many get
    /// none: those the model has no floor beside, or one past the reach of a
    /// strip. Of those without, 14 (decision 2426) had none before the cut
    /// either: Shin-Osaka's six Shinkansen ones, Oita's four, and one each at
    /// Kokura, Kagoshima-Chuo, Kyoto and Hyugashi.
    static let filled: [String: (strips: Int, none: Int)] = [
        "jp-station-aso": (1, 0), "jp-station-hankyu-osaka-umeda": (3, 2), "jp-station-hyugashi": (0, 2),
        "jp-station-izumi": (1, 1), "jp-station-kagoshima-chuo": (3, 1), "jp-station-kansai-airport": (2, 0),
        "jp-station-kokura": (3, 1), "jp-station-kyoto": (3, 1), "jp-station-maibara": (3, 1),
        "jp-station-miyazaki": (2, 0), "jp-station-nagasaki": (4, 0), "jp-station-nankai-namba": (5, 0),
        "jp-station-nobeoka-encross": (3, 0), "jp-station-oita": (3, 5), "jp-station-osaka": (2, 0),
        "jp-station-saga": (2, 0), "jp-station-sasebo": (1, 0), "jp-station-sendai": (1, 1),
        "jp-station-shin-imamiya": (1, 1), "jp-station-shin-osaka": (2, 6), "jp-station-tokuyama": (0, 2),
        "jp-station-tosu": (1, 1), "jp-station-yufuin": (0, 1), "tw-station-a18-taoyuan-hsr": (1, 1),
        "tw-station-hsr-changhua": (2, 0), "tw-station-hsr-chiayi": (2, 0), "tw-station-hsr-miaoli": (2, 0),
        "tw-station-hsr-taichung": (2, 2), "tw-station-hsr-tainan": (1, 1), "tw-station-hsr-yunlin": (2, 0),
        "tw-station-hsr-zuoying": (6, 1), "tw-station-kaohsiung-c11-love-pier": (2, 0), "tw-station-shalun": (1, 2),
        "tw-station-tmrt-beitun-main": (5, 0), "tw-station-tmrt-daqing": (1, 1), "tw-station-tmrt-fengle-park": (1, 1),
        "tw-station-tmrt-jiushe": (2, 0), "tw-station-tmrt-jiuzhangli": (2, 0),
        "tw-station-tmrt-nantun": (1, 1), "tw-station-tmrt-siwei-elementary-school": (2, 0),
        "tw-station-tmrt-songzhu": (2, 0), "tw-station-tmrt-taichung-city-hall": (2, 0), "tw-station-tmrt-wenxin-zhongqing": (2, 0),
        "tw-station-tmrt-wenxin-chongde": (2, 0), "tw-station-tmrt-wuri": (2, 0), "tw-station-tra-daqing": (2, 0), "tw-station-tra-fengyuan": (2, 0), "tw-station-tra-lilin": (2, 0), "tw-station-tra-songzhu": (2, 0),
        "tw-station-tra-taichung": (2, 0), "tw-station-tra-taitung": (4, 0), "tw-station-tra-tanzi": (2, 0),
        "tw-station-tra-wuri": (2, 0),
        "tw-station-tmrt-wenhua-senior-high": (2, 0), "tw-station-tmrt-wenxin-yinghua": (2, 0), "tw-station-tmrt-shuian-temple": (1, 1),
        "tw-station-tmrt-wenxin-forest-park": (2, 0), "tw-station-tra-wuquan": (2, 0),
        "tw-station-tmrt-jiude": (2, 0), "tw-station-tra-toujiacuo": (2, 0),
    ]

    // MARK: - The check

    /// What was met in one platform's strips.
    struct Met {
        var strips = 0
        var long: Float = 0
        var outer: Float = 0
        /// The nearest any of it is to a drawn track's middle.
        var track: Float = .infinity
        /// The model's faces standing over it, square metres.
        var under: Float = 0
    }

    /// The middle lines of every track drawn near, as the scene draws them.
    private static func drawn(_ builder: Builder, _ snapshot: RailwaySnapshot) -> [(a: Map3DPoint, b: Map3DPoint)] {
        var lines: [[Map3DPoint]] = builder.state.realTrains.realTrackLines
        for spans in builder.shared.samples(of: snapshot).edges {
            lines += spans.filter { $0.end > $0.start && $0.kind != .tunnel }.map { $0.line.map { builder.point($0) + Builder.lifted } }
        }
        return lines.flatMap { zip($0, $0.dropFirst()).map { (a: $0, b: $1) } }
    }

    /// The strips `builder` lays of `strips`, alone.
    private static func laid(_ builder: Builder, _ strips: [Fill.Strip], beside deck: StationDeck, raised: Bool, at middle: Map3DPoint) -> Map3DMesh {
        var alone = builder, mesh = Map3DMesh()
        alone.meshes = [:]
        alone.addPlatformGapFill(strips, beside: deck, raised: raised, at: middle)
        for chunk in alone.meshes.values { mesh.append(chunk) }
        return mesh
    }

    private static func spots(_ mesh: Map3DMesh) -> Set<[UInt32]> {
        Set(mesh.vertices.map { [$0.x.bitPattern, $0.y.bitPattern, $0.z.bitPattern, $0.color] })
    }

    /// `landmark` as `builder` stands it, its platforms laid: nothing of it
    /// is in a train or in the people of a platform of the game's that stays;
    /// and each of its platforms has the strips it should, in the scene, or
    /// nothing at all.
    @discardableResult
    static func check(_ builder: Map3DScene.Builder, _ landmark: Map3DLandmarkRegistration, snapshot: RailwaySnapshot, frame: RealWorldFrame) throws -> [Met] {
        var builder = builder, decks = Map3DStationDecks(), whole = Map3DStationDecks(), all: [Met] = []
        let id = landmark.id, place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let model = place.mesh(landmark.model(full: true))
        XCTAssertTrue(place.stands, id)
        let reach = Map3DPoint(400, 0, 400)
        var cars = Map3DTrainRoom()
        for track in builder.stationRoom(snapshot, within: (place.centre - reach, place.centre + reach), platforms: false).stretches {
            cars.add(line: [track.a, track.b], half: 1.72, above: 4.6, ground: 0, below: 0)
        }
        XCTAssertLessThan(cars.intrusion(of: model), 0.01, "\(id): in a train")
        if landmark.station?.clearsGroundPlatforms == true {
            for kept in builder.state.platforms.laidPlatforms where kept.line.contains(where: { place.plan.covers($0) }) {
                let across = Map3DMesh.acrossDirections(kept.line)
                var people = Map3DTrainRoom()
                people.add(line: kept.line.indices.map { kept.line[$0] + across[$0] * kept.offset }, half: kept.width / 2, above: 3.15, ground: 0, below: 0.2)
                XCTAssertLessThan(people.intrusion(of: model), 0.01, "\(id): on the game's own platform")
            }
        }

        let found = builder.stationDecks(snapshot, frame: frame, decks: &decks), uncut = builder.stationDecks(snapshot, frame: frame, decks: &whole, whole: true)
        let tracks = drawn(builder, snapshot), scene = builder.meshes.values.reduce(into: Set<[UInt32]>()) { $0.formUnion(spots($1)) }
        for ((platform, line, deck), (_, _, before)) in zip(found, uncut) {
            guard let deck, deck.landmark == id else {
                // Nothing there: nothing is laid either.
                if deck == nil, line.contains(where: { place.plan.covers($0) }) { all.append(Met()) }
                continue
            }
            let name = "\(id) \(deck.edge)"
            XCTAssertNotNil(before, "\(name): the cut made a platform")
            let raised = platform.structure != .surface, middle = builder.point(platform.points[platform.points.count / 2])
            let strips = builder.gapFillStrips(platform, line: line, deck: deck, frame: frame, decks: decks)
            let mesh = laid(builder, strips, beside: deck, raised: raised, at: middle)
            guard !strips.isEmpty else {
                XCTAssertTrue(mesh.vertices.isEmpty, name)
                all.append(Met())
                continue
            }
            XCTAssertTrue(spots(mesh).isSubset(of: scene), "\(name): laid in the scene")
            let guides = builder.state.platforms.guides.filter { $0.station == deck.station && $0.edge == deck.edge }
            XCTAssertTrue(guides.allSatisfy { $0.offset * deck.side > 0 }, "\(name): the doors open on it")
            var met = Met()
            met.strips = strips.count
            let rails = try XCTUnwrap(Map3DStreetLife.Path(line), name)
            for strip in strips {
                XCTAssertGreaterThanOrEqual(strip.inner, Fill.nearest, name)
                XCTAssertEqual(strip.line.count, strip.outer.count, name)
                met.long += try XCTUnwrap(Map3DStreetLife.Path(strip.line), name).length
                met.outer = max(met.outer, strip.outer.max() ?? 0)
                // It ends at the model's edge, or at a square corner past it.
                for (point, outer) in zip(strip.line, strip.outer) {
                    let near = deck.modelEdge.indices.filter { (rails.at(Float($0) * Decks.step).point - point).length < Decks.step * 1.1 }
                    XCTAssertTrue(near.contains { index in deck.modelEdge[index].map { abs(max($0, strip.inner + 0.01) - outer) < 0.001 } ?? false }, "\(name): \(outer) m")
                }
                // Nothing of the model (its platform doors) stands on it.
                let across = Map3DMesh.acrossDirections(strip.line)
                for i in 0..<(strip.line.count - 1) {
                    let out = min(strip.outer[i], strip.outer[i + 1]) - 0.02
                    guard out > strip.inner + 0.02 else { continue }
                    var over = Map3DTrainRoom()
                    over.add(line: [i, i + 1].map { strip.line[$0] + across[$0] * (deck.side * (out + strip.inner) / 2) }, half: (out - strip.inner) / 2,
                             above: deck.top + 1.5, ground: 0, below: -(deck.top + 0.15))
                    met.under += over.intrusion(of: model)
                }
            }
            let near = tracks.filter { track in
                strips.contains { $0.line.contains { p in min((track.a - p).length, (track.b - p).length) < 12 && abs(track.a.y - p.y) < Decks.sameLevel } }
            }
            for vertex in mesh.vertices {
                let p = vertex.position
                for track in near { met.track = min(met.track, Decks.distance(p, track)) }
                // Its top is as high as the model's platform, and its colour.
                guard vertex.ny > 0.9 else { continue }
                XCTAssertEqual(vertex.color, deck.colour, name)
                let below = zip(line, line.dropFirst()).min { Decks.distance(p, (a: $0.0, b: $0.1)) < Decks.distance(p, (a: $1.0, b: $1.1)) }!
                let along = (p - below.0).dot(below.1 - below.0) / max((below.1 - below.0).dot(below.1 - below.0), 1e-6)
                XCTAssertEqual(p.y, below.0.y + (below.1.y - below.0.y) * min(max(along, 0), 1) + deck.top, accuracy: 0.03, "\(name): its height")
            }
            XCTAssertGreaterThanOrEqual(met.track, Fill.nearest, "\(name): from a track")
            // Beitun Main's roof columns and stairs, on an island no wider than
            // they are, stand through its strips; a row of doors would not.
            XCTAssertLessThan(met.under, id == Map3DBeitunMainStation.registration.id ? 4 : 0.05, "\(name): under the model's doors")
            XCTAssertLessThanOrEqual(met.outer, Fill.farthestBetween, name)
            all.append(met)
        }
        return all
    }

    // MARK: - Made up

    /// A platform along a straight track 100 m long, its edge `edge` metres
    /// from the track at each metre along it.
    private func strips(inner: Float = 1.6, side: Float = 1, floor: Float = 5, tracks: [Float] = [], _ edge: (Float) -> Float?) -> [Fill.Strip] {
        let deck = StationDeck(station: StationID(rawValue: 1), edge: .edge(1), landmark: "", side: side, top: 1.15, modelEdge: (0...50).map { edge(Float($0) * 2) },
                               clear: nil, run: 0...0, colour: 9, floor: floor)
        return Fill.strips(of: deck, line: [Map3DPoint(0, 5, 0), Map3DPoint(0, 5, -100)], inner: inner,
                           tracks: ([0] + tracks).map { (Map3DPoint($0, 5, 50), Map3DPoint($0, 5, -150)) })
    }

    func testAStripRunsFromTheTrainsToThePlatform() throws {
        let found = strips { _ in 2.5 }
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].inner, 1.6)
        XCTAssertEqual(found[0].outer, Array(repeating: 2.5, count: 51))
        XCTAssertEqual(found[0].line.first, Map3DPoint(0, 5, 0))
        XCTAssertEqual(found[0].line.last, Map3DPoint(0, 5, -100))
        XCTAssertEqual(strips(inner: 1.2) { _ in 2.5 }[0].inner, Fill.nearest, "never nearer the train")
        XCTAssertEqual(strips(inner: 1.76, side: -1) { _ in 2.5 }[0].inner, 1.76)
    }

    /// No platform, one past the reach, the foot of a wall, a gap too narrow
    /// to see or one too short: no strip.
    func testNothingIsLaidWhereThereIsNoPlatformInReach() {
        XCTAssertTrue(strips { _ in nil }.isEmpty)
        XCTAssertTrue(strips { _ in 4.47 }.isEmpty, "Tokuyama's")
        XCTAssertTrue(strips { _ in 5.56 }.isEmpty)
        XCTAssertEqual(strips { _ in 4.40 }.count, 1, "Aso's")
        XCTAssertTrue(strips(floor: 0.8) { _ in 2.2 }.isEmpty, "Hyugashi's")
        XCTAssertTrue(strips { _ in 1.64 }.isEmpty)
        XCTAssertTrue(strips { $0 < 18 ? 2.5 : nil }.isEmpty)
        XCTAssertEqual(strips { $0 <= 20 ? 2.5 : nil }.count, 1)
        // Only where it is, and no further out than its reach at the ends.
        let two = strips { 40...50 ~= $0 ? nil : 2.5 }
        XCTAssertEqual(two.map(\.line.count), [20, 25])
        let bent = strips { 2 + abs($0 - 50) * 0.06 }
        XCTAssertEqual(bent.count, 1)
        XCTAssertLessThanOrEqual(max(bent[0].outer.first!, bent[0].outer.last!), Fill.farthest)
    }

    /// Where the platform's edge steps, the strip ends square: it reaches the
    /// farther edge, so no wedge is left open between them.
    func testAStepInTheEdgeIsSquare() {
        let found = strips { $0 < 50 ? 2 : 3 }
        XCTAssertEqual(found.map(\.outer), [Array(repeating: 2, count: 25), Array(repeating: 3, count: 27)])
        XCTAssertEqual(found[0].line.last, found[1].line.first, "with nothing left between")
        let back = strips { $0 < 50 ? 3 : 2 }
        XCTAssertEqual(back.map(\.outer), [Array(repeating: 3, count: 26), Array(repeating: 2, count: 26)])
        XCTAssertEqual(back[0].line.last, back[1].line.first)
    }

    func testNoStripIsLaidOverAnotherTrack() {
        XCTAssertTrue(strips(tracks: [4]) { _ in 3 }.isEmpty)
        XCTAssertEqual(strips(tracks: [4.6]) { _ in 3 }.count, 1)
        XCTAssertEqual(strips(tracks: [-4]) { _ in 3 }.count, 1, "across the rails from it")
    }

    /// The strip is a solid: its top at the platform's, down to the track's
    /// bed, closed all round, on either side, round a bend.
    func testAStripIsClosedAllRound() throws {
        let world = try makeWorld(width: 2_048, height: 2_048, balance: 0)
        let builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let line = (0...60).map { step -> Map3DPoint in
            let turn = Float(step) * 2 / 300
            return Map3DPoint(300 * (1 - cosf(turn)), 5, -300 * sinf(turn))
        }
        for side: Float in [1, -1] {
            let deck = StationDeck(station: StationID(rawValue: 1), edge: .edge(1), landmark: "", side: side, top: 1.15, modelEdge: Array(repeating: 2.6, count: 60),
                                   clear: nil, run: 0...0, colour: 0xff30_2010)
            let strips = Fill.strips(of: deck, line: line, inner: 1.6, tracks: [])
            XCTAssertEqual(strips.count, 1)
            let mesh = Self.laid(builder, strips, beside: deck, raised: true, at: line[30])
            let up = mesh.vertices.filter { $0.ny > 0.9 }
            XCTAssertFalse(up.isEmpty)
            for vertex in up {
                XCTAssertEqual(vertex.y, 6.15, accuracy: 0.001)
                XCTAssertEqual(vertex.color, deck.colour)
            }
            XCTAssertEqual(mesh.vertices.map(\.y).min() ?? 0, 5 - Builder.bedDrop, accuracy: 0.001)
            let tracks = zip(line, line.dropFirst()).map { (a: $0, b: $1) }
            let off = mesh.vertices.map { vertex in tracks.map { Decks.distance(vertex.position, $0) }.min()! }
            XCTAssertGreaterThanOrEqual(off.min()!, 1.58)
            XCTAssertLessThanOrEqual(off.max()!, 2.62)
            // Every edge of its triangles is shared by two.
            var edges: [[[Int]]: Int] = [:]
            for at in stride(from: 0, to: mesh.indices.count, by: 3) {
                let corners = (0..<3).map { i -> [Int] in
                    let p = mesh.vertices[Int(mesh.indices[at + i])]
                    return [p.x, p.y, p.z].map { Int(($0 * 1000).rounded()) }
                }
                for i in 0..<3 { edges[[corners[i], corners[(i + 1) % 3]].sorted { $0.lexicographicallyPrecedes($1) }, default: 0] += 1 }
            }
            XCTAssertEqual(edges.values.filter { $0 != 2 }.count, 0, "side \(side): open")
        }
    }

    /// Kansai Airport's platforms: a sheet's under side goes where its upper
    /// one covers it, and nowhere else.
    func testASheetKeepsItsUpperSide() {
        func quad(_ x: ClosedRange<Float>, up: Bool, y: Float = 3) -> [Map3DVertex] {
            [(x.lowerBound, 0), (x.upperBound, 0), (x.upperBound, 10), (x.lowerBound, 10)].map {
                Map3DVertex(Map3DPoint($0.0, y, $0.1), normal: Map3DPoint(0, up ? 1 : -1, 0), color: up ? 1 : 2)
            }
        }
        let vertices = quad(0...4, up: true) + quad(0...4, up: false) + quad(6...8, up: false) + quad(0...4, up: false, y: 2.5)
        let mesh = Map3DMesh(vertices: vertices, indices: (0..<4).flatMap { first in [0, 1, 2, 0, 2, 3].map { UInt32(first * 4 + $0) } })
        let kept = Builder.StationLandmarkPlace.withoutUndersides(mesh)
        XCTAssertEqual(kept.vertices.count, mesh.vertices.count)
        XCTAssertEqual(kept.indices, Array(mesh.indices[0..<6]) + Array(mesh.indices[12..<24]))
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.station?.hasSheetPlatforms == true }.map(\.id), ["jp-station-kansai-airport"])
    }

    // MARK: - The stations

    /// Taichung City Hall's strip ends at the platform doors, Daqing's close
    /// gaps of up to a metre; and Tanzi's, laid as a four-track station's
    /// (decision 1352), open every stretch of its doors on the platform. A
    /// block of chunks lays the strips whose middle is in it as the whole
    /// does, and no part of another.
    func testTaiwansStrips() throws {
        let session = try Map3DStationDecksTests.taiwan()
        for (name, system) in [("市政府", "tmrt"), ("大慶", "tra_sched"), ("潭子", "tra_sched")] { try Map3DStationDecksTests.buyAlone(name, system, in: session) }
        for (landmark, count) in [(Map3DTaichungCityHallMRTStation.registration, 1), (Map3DDaqingTRAStation.registration, 2)] {
            var (builder, snapshot, frame) = try Map3DStationDecksTests.built(landmark, in: session), decks = Decks()
            let met = try Self.check(builder, landmark, snapshot: snapshot, frame: frame)
            XCTAssertEqual(met.filter { $0.strips > 0 }.count, count, landmark.id)
            var pieces: [(middle: Map3DPoint, spots: Set<[UInt32]>)] = []
            for (platform, line, deck) in builder.stationDecks(snapshot, frame: frame, decks: &decks) {
                guard let deck, deck.landmark == landmark.id else { continue }
                let strips = builder.gapFillStrips(platform, line: line, deck: deck, frame: frame, decks: decks), middle = builder.point(platform.points[platform.points.count / 2])
                pieces.append((middle, Self.spots(Self.laid(builder, strips, beside: deck, raised: platform.structure != .surface, at: middle))))
            }
            XCTAssertEqual(pieces.count, count, landmark.id)
            for region in [(-500, -500, 0, 500), (0, -500, 500, 500)] as [(Double, Double, Double, Double)] {
                let block = try Map3DStationDecksTests.built(landmark, in: session, region: region).0
                let laid = block.meshes.values.reduce(into: Set<[UInt32]>()) { $0.formUnion(Self.spots($1)) }
                for (middle, spots) in pieces {
                    // The builder's origin is the landmark's place.
                    let isIn = region.0...region.2 ~= Double(middle.x), missing = spots.subtracting(laid).count
                    XCTAssertTrue(missing == 0 || !isIn && missing == spots.count, "\(landmark.id): \(missing) of \(spots.count) missing")
                }
            }
        }

        let landmark = Map3DTanziTRAStation.registration
        var (plain, snapshot, frame) = try Map3DStationDecksTests.built(landmark, in: session), decks = Decks()
        let found = plain.stationDecks(snapshot, frame: frame, decks: &decks).filter { $0.deck?.landmark == landmark.id && $0.deck?.crowd != nil }
        XCTAssertEqual(found.count, 2)
        let suppressed = Dictionary(found.map { ($0.platform.platform.station, Map3DStationLandmark.PlatformSuppression.all) }, uniquingKeysWith: { a, _ in a })
        let group = Map3DQuadTrackGroup(id: "test", tracks: [], auxiliaryEdges: Set(found.map(\.platform.platform.edge)), islands: found.map { item in
            Map3DQuadIslandSpec(station: item.platform.platform.station, islandID: "\(item.platform.platform.edge)", structure: item.platform.structure,
                                faces: [Map3DQuadPlatformFace(faceID: "A", edge: item.platform.platform.edge, railSide: 1.6)])
        })
        // Two stretches a platform, both on the side away from the model's.
        plain.state.platforms.guides = found.flatMap { item -> [Map3DScene.PlatformGuide] in
            let cut = item.line.count * 2 / 3
            return [Array(item.line[...cut]), Array(item.line[cut...])].map {
                .init(station: item.platform.platform.station, edge: item.platform.platform.edge, line: $0, offset: -1.6 * item.deck!.side)
            }
        }
        Map3DQuadTrackGroups.$injected.withValue([group]) {
            plain.addStationDeckLife(snapshot, frame: frame, suppressed: suppressed)
            // Raised, so with only the raised platforms' room left out
            // (``Map3DStationLandmark/clearsGroundPlatforms``) theirs is too.
            let box = (min: found[0].line[0] - Map3DPoint(300, 0, 300), max: found[0].line[0] + Map3DPoint(300, 0, 300))
            let none = plain.stationRoom(snapshot, within: box, platforms: false).stretches.count
            XCTAssertEqual(plain.stationRoom(snapshot, within: box, raised: false).stretches.count, none)
            XCTAssertGreaterThan(plain.stationRoom(snapshot, within: box).stretches.count, none)
        }
        for item in found {
            let doors = plain.state.platforms.guides.filter { $0.edge == item.platform.platform.edge }
            XCTAssertEqual(doors.map { $0.offset * item.deck!.side > 0 }, [true, true], "every stretch's doors")
        }
    }

    /// Sasebo's, cut for the trains only (decision 2442): people on its
    /// platform, a strip to its edge, and nothing of it in a train.
    func testSasebosPlatformIsItsOwn() throws {
        let landmark = Map3DSaseboStation.registration
        XCTAssertEqual(landmark.station?.ownsPlatforms, true)
        let session = try Map3DStationDecksTests.sasebo()
        var (builder, snapshot, frame) = try Map3DStationDecksTests.built(landmark, in: session), decks = Decks()
        let met = try Self.check(builder, landmark, snapshot: snapshot, frame: frame)
        XCTAssertEqual(met.map(\.strips), [1])
        let found = builder.stationDecks(snapshot, frame: frame, decks: &decks)
        XCTAssertEqual(try Map3DStationWaitingCrowdsTests.check(builder, found: found, snapshot: snapshot, frame: frame, landmark.id).count, 1)
        // The game lays no platform of its own there.
        XCTAssertTrue(builder.state.platforms.laidPlatforms.isEmpty)
    }
}
