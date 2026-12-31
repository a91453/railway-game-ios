import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1392: the streetscape's modernisation: the junctions' overlap
/// caps (``Map3DRoadMarkings/JunctionCap``), each arm's way on a chord of at
/// most 12 m (``Map3DRoadMarkings/Arm/heading(at:chord:)``), a one-way road's
/// lane lines ending clean before the stop line
/// (``Map3DRoadMarkings/laneLinePieces(of:number:)``); the shops' upright,
/// square and round signs paired with their fascias (``Map3DShopNames``,
/// ``Map3DShopSignForm``); and the real buildings' set-back shopfronts and
/// an old town's narrow bays (``Map3DRealFacade``).
final class Map3DStreetscapeModernizationTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder
    private typealias Point = Map3DBaseMap.Point

    private let everywhere = Map3DBaseMap.Bounds(minX: -10_000, minZ: -10_000, maxX: 10_000, maxZ: 10_000)

    private func road(_ kind: Map3DBaseMap.RoadKind, _ points: [(Double, Double)], oneway: Bool = false) -> Map3DBaseMap.Road {
        var road = Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Point(x: $0.0, z: $0.1) }, bounds: everywhere)
        road.oneway = oneway
        return road
    }

    /// Whether `p` lies inside the polygon `ring` (or on its edge).
    private func inside(_ p: Point, _ ring: [Point]) -> Bool {
        var winding = false
        for (a, b) in zip(ring, ring.dropFirst() + [ring[0]]) {
            if Map3DRoadMarkings.distance(p, toSegment: a, b) < 1e-6 { return true }
            if (a.z > p.z) != (b.z > p.z), p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x { winding.toggle() }
        }
        return winding
    }

    // MARK: - Junctions

    /// A crossroads' and a T junction's cap is the square where the
    /// carriageways cross, each arm's mouth closed along the kerbs.
    func testACapCoversWhereTheCarriagewaysCrossAndNoMore() throws {
        let crossroads = [road(.primary, [(-200, 0), (0, 0), (200, 0)]), road(.secondary, [(0, -200), (0, 0), (0, 200)])]
        let tee = [road(.primary, [(-200, 0), (0, 0), (200, 0)]), road(.secondary, [(0, 0), (0, 200)])]
        for roads in [crossroads, tee] {
            let markings = Map3DRoadMarkings(roads)
            XCTAssertEqual(markings.caps.count, 1)
            let cap = try XCTUnwrap(markings.caps.first)
            XCTAssertEqual(cap.kind, .primary, "the widest arm's")
            // The primary 9 m wide along x, the secondary 8 m along z.
            let corners = Set(cap.ring.map { [Int(($0.x * 100).rounded()), Int(($0.z * 100).rounded())] })
            XCTAssertEqual(corners, [[-400, -450], [400, -450], [400, 450], [-400, 450]])
            // Round the centre one way, so it is cut as a fan.
            for (a, b) in zip(cap.ring, cap.ring.dropFirst() + [cap.ring[0]]) {
                XCTAssertGreaterThanOrEqual(a.x * b.z - a.z * b.x, 0)
            }
        }
    }

    /// At a slant the cap reaches as far along each arm as the other's
    /// carriageway does, its corners and edges all on one of the two
    /// carriageways (none over a pavement or a corner plot).
    func testASlantedJunctionsCapStaysOnTheCarriageways() throws {
        let roads = [road(.primary, [(-200, 0), (0, 0), (200, 0)]), road(.secondary, [(-200, -200), (0, 0), (200, 200)])]
        let cap = try XCTUnwrap(Map3DRoadMarkings(roads).caps.first)
        let diagonal = Point(x: 0.5.squareRoot(), z: 0.5.squareRoot())
        func onRoads(_ p: Point) -> Bool {
            abs(p.z) <= 4.5 + 1e-6 || abs(p.x * diagonal.z - p.z * diagonal.x) <= 4 + 1e-6
        }
        for (a, b) in zip(cap.ring, cap.ring.dropFirst() + [cap.ring[0]]) {
            XCTAssertTrue(onRoads(a), "\(a)")
            XCTAssertTrue(onRoads(Point(x: (a.x + b.x) / 2, z: (a.z + b.z) / 2)), "between \(a) and \(b)")
        }
        // Every point where the two carriageways cross lies under it.
        for x in stride(from: -12.0, through: 12.0, by: 0.5) {
            for z in stride(from: -4.4, through: 4.4, by: 0.4) where abs(x * diagonal.z - z * diagonal.x) <= 3.9 {
                XCTAssertTrue(inside(Point(x: x, z: z), cap.ring), "(\(x), \(z)) in the overlap")
            }
        }
    }

    /// The cap is drawn over every road and under the paint, a shade of the
    /// widest road's asphalt, near detail only.
    func testTheCapLiesBetweenTheRoadsAndThePaint() {
        XCTAssertGreaterThan(Builder.junctionCapLift, Builder.lift(of: .trunk))
        XCTAssertGreaterThan(Builder.junctionCapLift, Builder.lift(of: .motorway))
        XCTAssertLessThan(Builder.junctionCapLift, Builder.centreLineLift)
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                              world: GameWorld.newGame())
        var taken = Set<Map3DScene.ChunkKey>()
        builder.addRoads([road(.primary, [(-200, 0), (0, 0), (200, 0)]), road(.secondary, [(0, -200), (0, 0), (0, 200)])], taking: &taken)
        let colour = Builder.junctionAsphalt(.primary)
        XCTAssertNotEqual(colour, Map3DPalette.road(.primary))
        let cap = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.color == colour }
        XCTAssertFalse(cap.isEmpty)
        for vertex in cap {
            XCTAssertEqual(vertex.y - builder.drawnGround(x: vertex.x, z: vertex.z), Builder.junctionCapLift, accuracy: 1e-3)
            XCTAssertGreaterThan(vertex.ny, 0.99)
            XCTAssertEqual(vertex.layer, Map3DVertex.road, "a carriageway's, lit and biased as the roads are")
            XCTAssertLessThanOrEqual(abs(vertex.x), 4 + 1e-3)
            XCTAssertLessThanOrEqual(abs(vertex.z), 4.5 + 1e-3)
        }
        XCTAssertTrue(builder.meshes.values.flatMap(\.vertices).allSatisfy { $0.color != colour }, "none in the base mesh")
    }

    // MARK: - The 12 m chord

    /// A kink in the road just where its crossing lies turns the crossing
    /// no more: its way is measured on a chord of at most 12 m round it.
    func testTheArmsWayIsMeasuredOnAChordOfAtMostTwelveMetres() throws {
        XCTAssertEqual(Map3DRoadMarkings.approachChord, 12)
        let kinked = [Point(x: 0, z: 0), Point(x: 0, z: 8.6), Point(x: 0.6, z: 9.6), Point(x: 0.6, z: 200)]
        let arm = Map3DRoadMarkings.Arm(road: 0, kind: .secondary, points: kinked, at: 0, forward: true)
        let local = try XCTUnwrap(arm.place(9.3)?.out)
        XCTAssertLessThan(local.z, cos(25 * Double.pi / 180), "the kink's own segment leans")
        let chord = try XCTUnwrap(arm.heading(at: 9.3))
        XCTAssertGreaterThan(chord.z, cos(4 * Double.pi / 180))
        XCTAssertEqual(chord.x * chord.x + chord.z * chord.z, 1, accuracy: 1e-9)
        // From the junction while within half the chord of it.
        let start = try XCTUnwrap(arm.heading(at: 0)), end = arm.point(at: 12)
        XCTAssertEqual(start.x, end.x / (end.x * end.x + end.z * end.z).squareRoot(), accuracy: 1e-9)
        // A straight arm's way is its own, exactly.
        let straight = Map3DRoadMarkings.Arm(road: 0, kind: .primary, points: [Point(x: 0, z: 0), Point(x: 300, z: 0)], at: 0, forward: true)
        let along = try XCTUnwrap(straight.heading(at: 40))
        XCTAssertEqual(along.x, 1)
        XCTAssertEqual(along.z, 0)
        // An arm shorter than the chord: its whole length.
        let short = Map3DRoadMarkings.Arm(road: 0, kind: .minor, points: [Point(x: 0, z: 0), Point(x: 3, z: 4)], at: 0, forward: true)
        let way = try XCTUnwrap(short.heading(at: 2))
        XCTAssertEqual(way.x, 0.6, accuracy: 1e-9)
        XCTAssertEqual(way.z, 0.8, accuracy: 1e-9)

        // At a junction, the crossing over the kink lies square to the road.
        let roads = [road(.primary, [(-200, 0), (0, 0), (200, 0)]), road(.secondary, kinked.map { ($0.x, $0.z) })]
        let markings = Map3DRoadMarkings(roads)
        let crosswalk = try XCTUnwrap(markings.marks.first { $0.kind == .crosswalk && $0.centre.z > 5 })
        XCTAssertLessThan(crosswalk.along.z, -cos(4 * Double.pi / 180), "\(crosswalk.along)")
    }

    // MARK: - Lane lines and the stop line

    /// A one-way road's broken lane lines stop before its stop line (and
    /// its scooter box and crossing), the last dash left out whole rather
    /// than cut to a stub; before, a dash ran through the stop line.
    func testALaneLineStopsCleanBeforeTheStopLine() throws {
        let roads = [road(.primary, [(-200, 0), (0, 0), (200, 0)]), road(.secondary, [(0, 200), (0, 0), (0, -200)], oneway: true)]
        let markings = Map3DRoadMarkings(roads)
        let stop = try XCTUnwrap(markings.marks.first { $0.kind == .stopLine && $0.centre.z > 0 && abs($0.along.z) > 0.99 })
        XCTAssertLessThan(stop.along.z, -0.99, "the traffic comes in down z")
        let back = stop.centre.z + stop.length / 2
        let width = Double(roads[1].kind.width(ramp: false))
        let dashes = markings.laneLinePieces(of: roads[1], number: 1).flatMap { Map3DRoadMarkings.laneLines(along: $0, width: width) }
        XCTAssertFalse(dashes.isEmpty)
        let (dash, _) = Map3DRoadMarkings.laneDashAndGap(.taiwan)
        for line in dashes {
            let low = min(line[0].z, line[1].z), high = max(line[0].z, line[1].z)
            // Whole dashes only, none cut short.
            XCTAssertEqual(high - low, dash, accuracy: 1e-6, "\(line)")
            if high > 0 {
                XCTAssertGreaterThanOrEqual(low, back + Map3DRoadMarkings.laneStopClear - 1e-6, "clear of the stop line: \(line)")
            } else {
                // Out of the junction: beyond the crossing.
                let crossing = try XCTUnwrap(markings.marks.first { $0.kind == .crosswalk && $0.centre.z < 0 && abs($0.along.z) > 0.99 })
                XCTAssertLessThanOrEqual(high, crossing.centre.z - crossing.length / 2 + 1e-6, "beyond the crossing: \(line)")
            }
        }
        // The centre line's pieces alone ran a dash through the stop line.
        let before = markings.centreLines(of: roads[1], number: 1).flatMap { Map3DRoadMarkings.laneLines(along: $0, width: width) }
        XCTAssertTrue(before.contains { line in
            min(line[0].z, line[1].z) < back && max(line[0].z, line[1].z) > stop.centre.z - stop.length / 2
        })
        // A two-way road keeps its centre line as it was.
        let twoWay = [road(.primary, [(-200, 0), (0, 0), (200, 0)]), road(.secondary, [(0, 200), (0, 0), (0, -200)])]
        let plain = Map3DRoadMarkings(twoWay)
        XCTAssertTrue(plain.laneCuts.isEmpty)
        XCTAssertEqual(plain.laneLinePieces(of: twoWay[1], number: 1).map { $0.map(\.z) }, plain.centreLines(of: twoWay[1], number: 1).map { $0.map(\.z) })
    }

    // MARK: - Shop signs

    /// FNV-1a (``Map3DSignAtlas/stableHash(_:)``) of the words no sign may
    /// carry: real chains' names and a stall the owner keeps off the
    /// streets, kept as hashes so the words themselves stay out of the
    /// repository.
    private static let barred: Set<UInt32> = [
        0xCC7CB633, 0x0007C82C, 0x4453328C, 0x67184464, 0x6D4410E8, 0xD3FD1B1C, 0x866151C4, 0x6D1F26A7, 0x815EEBFD, 0xD3606B72, 0xE3B20E90,
        0xF487D27C, 0xE6CE7A3B, 0x7A747547, 0xE39241CA, 0xB12F6544, 0x16E561FA, 0xA9AF037C, 0xA5A01313, 0xA7CAD18A, 0xBD7AE86A, 0xB9E04E27,
        0x7AA68D04, 0x46601AAB, 0x04689170, 0x283A1EC4,
    ]

    /// Whether any run of up to eight characters of `text` is a barred word.
    private func carriesBarredWord(_ text: String) -> Bool {
        let characters = Array(text)
        for start in characters.indices {
            for length in 1...8 where start + length <= characters.count {
                let run = String(characters[start..<(start + length)])
                if Self.barred.contains(Map3DSignAtlas.stableHash(run)) || Self.barred.contains(Map3DSignAtlas.stableHash(run.uppercased())) {
                    return true
                }
            }
        }
        return false
    }

    /// The shops are invented everyday ones, each saying a word the atlas
    /// holds that a row house's sign may say, none a real chain's name.
    func testTheShopsAreOriginalEverydayShops() {
        let shops = Map3DShopNames.all
        XCTAssertGreaterThanOrEqual(shops.count, 40)
        XCTAssertEqual(Set(shops.map(\.name)).count, shops.count, "each name once")
        XCTAssertGreaterThanOrEqual(Set(shops.map(\.word)).count, 35, "many trades")
        for shop in shops {
            XCTAssertNotNil(Map3DSignAtlas.word(shop.word), shop.name)
            XCTAssertTrue(Builder.streetWords.contains(shop.picture), shop.name)
            XCTAssertFalse(carriesBarredWord(shop.name), shop.name)
            XCTAssertLessThanOrEqual(shop.board, 0xFFFFFF)
            XCTAssertEqual(shop.letters, Builder.letters(on: shop.board))
        }
        for word in Map3DSignAtlas.shopWords { XCTAssertFalse(carriesBarredWord(word), word) }
        // The hashes are FNV-1a's (its published test vector), as the
        // barred list was made with.
        XCTAssertEqual(Map3DSignAtlas.stableHash("a"), 0xE40C_292C)
        // A share picks across the whole list, the same each time.
        XCTAssertEqual(Map3DSignSheet.taiwan.shop(0), shops[0])
        XCTAssertEqual(Map3DSignSheet.taiwan.shop(0.999_999), shops[shops.count - 1])
        XCTAssertEqual(Map3DSignSheet.taiwan.shop(1.5), shops[shops.count - 1])
        XCTAssertEqual(Map3DSignSheet.taiwan.shop(-1), shops[0])
    }

    /// A row house's shop hangs an upright, square or round sign and a
    /// fascia over its front, both its one shop's: the same word, board,
    /// letters and hours; the same every time for the same house.
    func testARowHousesSignAndFasciaAreOneShops() {
        var forms: [Map3DShopSignForm: Int] = [:]
        let facing = Map3DPoint(1, 0, 0)
        for seed in Int32(0)..<400 {
            func build() -> [Map3DSign] {
                var mesh = Map3DMesh(), close = Map3DMesh()
                return Builder.addFrontDetail(&mesh, close: &close, front: Map3DPoint(0, 0, 0), facing: facing, width: 5, groundFloor: 4,
                                              upper: 3.4, floors: 3, wall: Map3DColor.rgb(0xD8D0C2), balconies: false, sign: true,
                                              r: Builder.numbers((seed, 7)))
            }
            let signs = build()
            XCTAssertEqual(signs, build(), "seed \(seed)")
            guard !signs.isEmpty else { continue }
            XCTAssertEqual(Set(signs.map(\.picture)).count, 1, "seed \(seed)")
            XCTAssertEqual(Set(signs.map(\.board)).count, 1, "seed \(seed)")
            XCTAssertEqual(Set(signs.map(\.letters)).count, 1, "seed \(seed)")
            XCTAssertEqual(Set(signs.map(\.closes)).count, 1, "seed \(seed)")
            XCTAssertTrue(Builder.streetWords.contains(signs[0].picture))
            // The fascia, facing the street over the shopfront.
            let fascia = signs.filter { $0.kind == .across && $0.facing.x > 0.99 }
            XCTAssertEqual(fascia.count, 1, "seed \(seed)")
            XCTAssertLessThan(fascia.first?.centre.y ?? 9, 4, "under the ground floor's top")
            // The projecting sign's two faces, read from either way along the street.
            let faces = signs.filter { abs($0.facing.z) > 0.99 }
            XCTAssertEqual(faces.count, 2, "seed \(seed)")
            XCTAssertEqual(faces.map(\.facing.z).reduce(0, +), 0, accuracy: 1e-6)
            if faces.allSatisfy({ $0.kind == .down }) {
                forms[.vertical, default: 0] += 1
            } else if faces.allSatisfy({ $0.kind == .across && abs($0.right.length * 2 - Map3DShopSignForm.squareSide * 0.86) < 1e-4 }) {
                forms[.square, default: 0] += 1
            } else if faces.allSatisfy({ $0.kind == .across && abs($0.right.length * 2 - Map3DShopSignForm.roundRadius * 1.52) < 1e-4 }) {
                forms[.round, default: 0] += 1
            } else {
                XCTFail("seed \(seed): \(faces)")
            }
        }
        // All three forms, most of them upright.
        XCTAssertEqual(Set(forms.keys), Set(Map3DShopSignForm.allCases), "\(forms)")
        XCTAssertGreaterThan(forms[.vertical] ?? 0, forms[.square] ?? 0)
        XCTAssertGreaterThan(forms[.vertical] ?? 0, forms[.round] ?? 0)
        XCTAssertEqual(Map3DShopSignForm.pick(0), .vertical)
        XCTAssertEqual(Map3DShopSignForm.pick(0.6), .square)
        XCTAssertEqual(Map3DShopSignForm.pick(0.9), .round)
    }

    /// A round sign's box is closed and turned out: two faces and a rim,
    /// every face looking away from its middle; a square one is a box on a
    /// bracket, out from the wall.
    func testTheRoundAndSquareSignsAreSolid() {
        var disc = Map3DMesh()
        let centre = Map3DPoint(3, 5, 2), sides = Map3DShopSignForm.roundSides
        Builder.addDisc(&disc, centre: centre, facing: Map3DPoint(0, 0, 1), radius: 0.5, depth: 0.18, sides: sides, color: Map3DColor.rgb(0xC8102E))
        XCTAssertEqual(disc.triangleCount, 2 * (sides - 2) + 2 * sides)
        for index in stride(from: 0, to: disc.indices.count, by: 3) {
            let triangle = (0..<3).map { disc.vertices[Int(disc.indices[index + $0])] }
            let middle = triangle.map(\.position).reduce(Map3DPoint(0, 0, 0), +) * (1 / 3)
            let normal = Map3DPoint(triangle[0].nx, triangle[0].ny, triangle[0].nz)
            XCTAssertGreaterThan(normal.dot(middle - centre), 0, "triangle \(index / 3) faces out")
        }
        for form in [Map3DShopSignForm.square, .round] {
            var mesh = Map3DMesh()
            let wall = Map3DPoint(0, 4.3, 0)
            let middle = Builder.addShopSignBody(&mesh, form: form, wall: wall, facing: Map3DPoint(1, 0, 0), board: Map3DColor.rgb(0x1757A6))
            XCTAssertEqual(middle.x, Map3DShopSignForm.reach, accuracy: 1e-5)
            XCTAssertTrue(mesh.vertices.allSatisfy { $0.x >= -1e-4 && $0.y >= wall.y - 1e-4 }, "out from the wall, over its foot")
            XCTAssertTrue(mesh.vertices.contains { $0.x < 0.05 }, "its bracket reaches the wall")
        }
    }

    // MARK: - Real buildings' shopfronts

    /// A shopfront is set back in its frame: the fascia out as far as the
    /// arcade's pillars, the window on the wall behind it from a step's
    /// height, a warm light along its top; behind a shutter, no light.
    func testAShopfrontIsSetBackInItsFrame() {
        let foot = Map3DPoint(4, 0, 14), along = Map3DPoint(1, 0, 0), out = Map3DPoint(0, 0, 1)
        let board = Map3DColor.rgb(Map3DShopNames.all[18].board)
        func front(arcade: Bool, shutter: Bool, height: Float = 4.2) -> Map3DMesh {
            var mesh = Map3DMesh()
            Builder.addShopfront(&mesh, foot: foot, along: along, out: out, bay: 4,
                                 street: Builder.FrontStreetLevel(arcade: arcade, shops: true, height: height), board: board, shutter: shutter,
                                 look: 0.3)
            return mesh
        }
        let open = front(arcade: true, shutter: false)
        XCTAssertEqual(open.triangleCount, 12)
        let lit = open.vertices.filter { $0.layer == Map3DVertex.glowing }
        XCTAssertEqual(lit.count, 4)
        XCTAssertTrue(lit.allSatisfy { $0.color == Map3DRealFacade.shopLight })
        // The window and its light on the wall; the fascia standing out of it.
        let window = open.vertices.filter { $0.color == Map3DRealFacade.shopInterior || $0.color == Map3DRealFacade.shopLight }
        XCTAssertEqual(window.count, 8)
        XCTAssertTrue(window.allSatisfy { abs($0.z - 14.03) < 1e-4 })
        let frame = open.vertices.map(\.z).max() ?? 0
        XCTAssertEqual(frame - 14, Map3DRealFacade.arcadeFrame, accuracy: 1e-4)
        XCTAssertGreaterThan(frame - 14.03, 0.4, "set back behind its frame")
        // Never from the pavement itself, nor past the bay.
        XCTAssertTrue(open.vertices.allSatisfy { $0.y >= 0.12 - 1e-4 && $0.z >= 14 - 1e-4 && abs($0.x - 4) <= 2 + 1e-4 })
        XCTAssertTrue(open.vertices.contains { $0.color == Map3DColor.shaded(board, 0.92) }, "the fascia in its shop's colour")
        // Behind a shutter: no light.
        let shut = front(arcade: true, shutter: true)
        XCTAssertEqual(shut.triangleCount, 10)
        XCTAssertFalse(shut.vertices.contains { $0.layer == Map3DVertex.glowing })
        XCTAssertTrue(shut.vertices.contains { $0.color == Map3DRealFacade.shutterGrey })
        // No arcade: a shallower frame.
        XCTAssertEqual((front(arcade: false, shutter: false).vertices.map(\.z).max() ?? 0) - 14, Map3DRealFacade.fasciaFrame, accuracy: 1e-4)
        // A ground floor too low for a shop's opening: none.
        XCTAssertTrue(front(arcade: false, shutter: false, height: 2.4).isEmpty)
    }

    /// An old town's shophouses and houses of up to five storeys on short
    /// street walls get narrow bays (3.2–4.2 m); flats, offices, taller
    /// ones and long walls keep 5 m.
    func testAnOldTownHasNarrowBays() {
        XCTAssertTrue(Map3DRealFacade.isFineGrain(kind: .shophouse, storeys: 4, longestWall: 20))
        XCTAssertTrue(Map3DRealFacade.isFineGrain(kind: .house, storeys: 5, longestWall: 30))
        XCTAssertFalse(Map3DRealFacade.isFineGrain(kind: .shophouse, storeys: 6, longestWall: 20))
        XCTAssertFalse(Map3DRealFacade.isFineGrain(kind: .house, storeys: 3, longestWall: 31))
        XCTAssertFalse(Map3DRealFacade.isFineGrain(kind: .flats, storeys: 4, longestWall: 12))
        XCTAssertFalse(Map3DRealFacade.isFineGrain(kind: .office, storeys: 3, longestWall: 10))
        XCTAssertEqual(Map3DRealFacade.bays(along: 20, fine: false, share: 0.5), 4)
        XCTAssertEqual(Map3DRealFacade.bays(along: 20, fine: true, share: 0), 6)
        XCTAssertEqual(Map3DRealFacade.bays(along: 20, fine: true, share: 1), 5)
        for length in stride(from: Float(3), through: 30, by: 0.5) {
            for share in [Float(0), 0.5, 1] {
                let fine = Map3DRealFacade.bays(along: length, fine: true, share: share), coarse = Map3DRealFacade.bays(along: length, fine: false, share: share)
                XCTAssertGreaterThanOrEqual(fine, coarse, "\(length) m")
                XCTAssertGreaterThanOrEqual(fine, 1)
                XCTAssertLessThanOrEqual(fine, Map3DRealFacade.mostBays)
            }
        }
        XCTAssertEqual(Map3DRealFacade.bays(along: 400, fine: true, share: 0), Map3DRealFacade.mostBays)
    }

    /// A street of narrow old shophouses keeps its fronts to the chunk's
    /// budget (decision 610's, unchanged), the same ones whichever order
    /// they were built in, and its shops' warm lights among them.
    func testAnOldTownChunkKeepsToItsBudget() {
        XCTAssertEqual(Map3DRealFacade.chunkBudget, 10_000)
        let world = GameWorld.newGame()
        func built(_ order: [Int]) -> Map3DMesh {
            var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            builder.target = .near
            var cells = Set<Map3DScene.ChunkKey>()
            for row in 0..<5 {
                for column in 0..<126 { cells.insert(Map3DScene.ChunkKey(column: column, row: row * 4 + 3)) }
            }
            builder.state.facades.facadeStreets = cells
            for index in order {
                let x = Float(index % 80) * 6, z = Float(index / 80) * 16
                let ring = [Map3DPoint(x, 0, z), Map3DPoint(x + 6, 0, z), Map3DPoint(x + 6, 0, z + 12), Map3DPoint(x, 0, z + 12)]
                builder.addRealBuilding([[ring]], ground: 0, height: 14.2, storeys: 4, kind: .shophouse)
            }
            let fronts = builder.chunks().filter { !$0.facade.isEmpty }
            XCTAssertEqual(fronts.count, 1)
            return fronts.first?.facade ?? Map3DMesh()
        }
        let forward = built(Array(0..<400))
        XCTAssertLessThanOrEqual(forward.triangleCount, Map3DRealFacade.chunkBudget)
        XCTAssertGreaterThan(forward.triangleCount, 0)
        // A chunk's fronts are drawn in the model look (decision 451's
        // `close`), which keeps the shops' light its own warm colour.
        XCTAssertEqual(Map3DLook.colour(Map3DRealFacade.shopLight, strength: Map3DLook.close), Map3DRealFacade.shopLight)
        XCTAssertTrue(forward.vertices.contains { $0.layer == Map3DVertex.glowing && $0.color == Map3DRealFacade.shopLight })
        let backward = built(Array((0..<400).reversed()))
        XCTAssertEqual(backward.indices, forward.indices)
        XCTAssertEqual(backward.vertices.map(\.color), forward.vertices.map(\.color))
    }
}
