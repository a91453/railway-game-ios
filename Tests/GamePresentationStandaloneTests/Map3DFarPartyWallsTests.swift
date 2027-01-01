@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2523: from afar, each part of a building counts as large as
/// what is seen of it from above: a wall against another house as far as
/// it rises over that one's roof (decision 2526: and no more than the
/// alley between them is wide), a rooftop room's walls by their height,
/// the roof under such a room and the ground shadow under the building by
/// what shows at their edges. Near, and nearer than anything is left out,
/// all of it is drawn as before.
final class Map3DFarPartyWallsTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    /// A plot 6 m wide and 12 m deep, its back wall bent (so it is drawn as
    /// its outline, not as a box), `at` metres along the row.
    private func plot(_ at: Float) -> [Map3DPoint] {
        [Map3DPoint(at, 0, 0), Map3DPoint(at + 6, 0, 0), Map3DPoint(at + 6, 0, 12), Map3DPoint(at + 3, 0, 14), Map3DPoint(at, 0, 12)]
    }

    private func builder(_ target: Builder.Target) -> Builder {
        let world = GameWorld.newGame()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        (builder.target, builder.sizesFar) = (target, target == .far)
        return builder
    }

    /// `rings` as footprints of `storeys` floors each.
    private func footprints(_ rings: [(ring: [Map3DPoint], storeys: Int)]) -> Map3DFootprints {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        return Map3DFootprints(buildings: rings.map { ring, storeys in
            Map3DFootprints.Building(storeys: storeys, storeysFrom: .cityMap, use: 0, rings: [ring.map { (x: Double($0.x) * metre, y: Double($0.z) * metre) }])
        })
    }

    /// The upright faces `chunks` draw at `level`, by where they stand: the
    /// place along the row of each triangle facing along it.
    private func sides(_ chunks: [Map3DScene.Chunk], at level: Int) -> [Float] {
        chunks.flatMap { chunk in
            let drawn = chunk.far.indices.prefix(chunk.farIndexCount(at: level)).map { chunk.far.vertices[Int($0)] }
            return stride(from: 0, to: drawn.count, by: 3).compactMap { abs(drawn[$0].nx) > 0.99 ? drawn[$0].x : nil }
        }
    }

    // MARK: - Walls

    func testAWallCountsAsWhatRisesOverTheHouseAgainstIt() {
        let lean = 9.6 * Map3DFarDetail.heightSeen, whole = Map3DFarDetail.rank(size: lean)
        func ranks(_ roof: Float, at offset: Float = 6, ring: [Map3DPoint]? = nil) -> [Int] {
            let walls = Map3DPartyWalls([.init(rings: [plot(0)], roof: 9.6), .init(rings: [ring ?? plot(offset)], roof: roof)])
            return Builder.farWallRanks(plot(0), outline: true, lean: lean, top: 9.6, among: (walls, 0))
        }
        let alone = Builder.farWallRanks(plot(0), outline: true, lean: lean, top: 9.6, among: nil)
        XCTAssertEqual(alone[1], whole, "the wall at 6 m, 12 m long")
        // As high, or higher: nothing of the wall between shows.
        for roof: Float in [9.6, 9.5, 20] {
            var expected = alone
            expected[1] = 0
            XCTAssertEqual(ranks(roof), expected, "a roof at \(roof) m")
        }
        // One floor lower: that floor shows.
        XCTAssertEqual(ranks(6.4)[1], Map3DFarDetail.rank(size: 3.2 * Map3DFarDetail.heightSeen))
        XCTAssertLessThan(ranks(6.4)[1], whole)
        // A slit two outlines leave between them hides no more; a house
        // along only half of it hides nothing.
        XCTAssertEqual(ranks(9.6, at: 6.4)[1], 0)
        XCTAssertEqual(ranks(9.6, ring: [Map3DPoint(6, 0, 0), Map3DPoint(14, 0, 0), Map3DPoint(14, 0, 7), Map3DPoint(6, 0, 7)]), alone)
        // Nor one whose own roof is left out before the wall would be.
        XCTAssertEqual(ranks(9.6, ring: [Map3DPoint(6, 0, -1), Map3DPoint(7, 0, -1), Map3DPoint(7, 0, 13), Map3DPoint(6, 0, 13)]), alone)
        // The same whichever way its outline was given.
        XCTAssertEqual(Set(Builder.farWallRanks(plot(0).reversed(), outline: true, lean: lean, top: 9.6,
                                                among: (Map3DPartyWalls([.init(rings: [plot(0)], roof: 9.6), .init(rings: [plot(6)], roof: 9.6)]), 0))),
                       Set(ranks(9.6)))
    }

    /// Decision 2526: across an alley no more of a wall shows than the alley
    /// is wide, and what rises over the house there.
    func testAWallAcrossAnAlleyCountsAsTheAlley() {
        let lean = 9.6 * Map3DFarDetail.heightSeen, whole = Map3DFarDetail.rank(size: lean)
        func rank(_ alley: Float, roof: Float = 9.6) -> Int {
            let walls = Map3DPartyWalls([.init(rings: [plot(0)], roof: 9.6), .init(rings: [plot(6 + alley)], roof: roof)])
            return Builder.farWallRanks(plot(0), outline: true, lean: lean, top: 9.6, among: (walls, 0))[1]
        }
        XCTAssertEqual(Map3DPartyWalls.alleys.count, 8)
        for alley in [Float(0.9), 1.3, 1.9, 2.7, 3.9] {
            // As wide as the class it is in, and never counted under itself.
            XCTAssertLessThan(rank(alley), whole, "\(alley) m")
            XCTAssertGreaterThanOrEqual(rank(alley), Map3DFarDetail.rank(size: alley), "\(alley) m")
            XCTAssertLessThanOrEqual(rank(alley), Map3DFarDetail.rank(size: alley) + 1, "\(alley) m")
        }
        XCTAssertEqual(rank(7.5), whole, "a street as wide as the wall leans hides none of it")
        XCTAssertEqual(rank(2.7, roof: 3.2), whole, "nor a shed")
    }

    /// A row of three: the four walls between them go from afar first, the
    /// row's two ends stay as long as a lone house's; nearer it is what the
    /// three draw alone.
    func testARowsWallsBetweenItsHousesGoFirst() {
        var row = builder(.far), alone = builder(.far)
        row.addFootprints(footprints([(plot(0), 3), (plot(6), 3), (plot(12), 3)]), clearOf: [], takenBy: [])
        for at: Float in [0, 6, 12] { alone.addRealBuilding([[plot(at)]], ground: 0, height: 9.6, storeys: 3, kind: .house) }
        let chunks = row.chunks(), were = alone.chunks()
        XCTAssertEqual(chunks.map { $0.farIndexCount(at: 0) }, were.map { $0.farIndexCount(at: 0) }, "nothing is left out nearer")
        let whole = Map3DFarDetail.rank(size: 9.6 * Map3DFarDetail.heightSeen)
        func between(_ at: Float) -> Bool { abs(at - 6) < 0.01 || abs(at - 12) < 0.01 }
        func ends(_ at: Float) -> Bool { abs(at) < 0.01 || abs(at - 18) < 0.01 }
        for level in 1...whole {
            XCTAssertEqual(sides(were, at: level).filter(between).count, 8, "level \(level)")
            XCTAssertTrue(sides(chunks, at: level).filter(between).isEmpty, "level \(level)")
            XCTAssertEqual(sides(chunks, at: level).filter(ends).count, sides(were, at: level).filter(ends).count, "level \(level)")
        }
    }

    // MARK: - Roofs

    /// A room over the whole of a roof: from afar its walls go by their
    /// height, its sheet stays as long as it did, and the roof under it is
    /// left out only once those walls are, with the sheet over it.
    func testARoomsWallsAndTheRoofUnderItGoBeforeItsSheet() {
        var rooms = 0
        for index in 0..<60 {
            let corner = Map3DPoint(Float(index % 10) * 53, 0, Float(index / 10) * 41), ring = plot(0).map { $0 + corner }
            var far = builder(.far)
            far.addRealBuilding([[ring]], ground: 0, height: 9.6, storeys: 3, kind: .house)
            let chunks = far.chunks()
            func drawn(at level: Int) -> [Map3DVertex] {
                chunks.flatMap { chunk in chunk.far.indices.prefix(chunk.farIndexCount(at: level)).map { chunk.far.vertices[Int($0)] } }
            }
            // Over the roof's whole length, and not its own pitched one.
            let over = drawn(at: 0).filter { $0.y > 9.6 + Map3DTaiwanRoofs.roomHeight.low - 0.6 }
            guard let low = over.map(\.z).min(), let high = over.map(\.z).max(), high - low > 11 else { continue }
            rooms += 1
            func roof(_ level: Int) -> Int { drawn(at: level).filter { abs($0.y - 9.6) < 0.01 && $0.ny > 0.99 }.count }
            func sheet(_ level: Int) -> Int { drawn(at: level).filter { $0.y > 11.4 && $0.ny > 0.5 }.count }
            func walls(_ level: Int) -> Int { drawn(at: level).filter { $0.y > 11.4 && abs($0.ny) < 0.1 }.count }
            let lean = Map3DFarDetail.rank(size: (Map3DTaiwanRoofs.roomHeight.low + Map3DTaiwanRoofs.roomHeight.more) * Map3DFarDetail.heightSeen)
            let long = Map3DFarDetail.rank(size: 12)
            XCTAssertGreaterThan(roof(0), 0, "\(index)")
            XCTAssertGreaterThan(walls(0), 0, "\(index)")
            for level in 0...long {
                XCTAssertEqual(sheet(level), sheet(0), "\(index), level \(level)")
                if level > lean { XCTAssertEqual(walls(level), 0, "\(index), level \(level)") }
                if walls(level) > 0 { XCTAssertEqual(roof(level), roof(0), "\(index), level \(level)") }
            }
        }
        XCTAssertGreaterThan(rooms, 3)
    }

    // MARK: - Shadows

    /// The ground shadow under a building goes before the soft edge round
    /// it, which stays as long as it did. Decision 2526: a tower's too: its
    /// walls hide it, and are drawn for longer.
    func testTheShadowUnderAHouseGoesBeforeItsEdge() {
        for storeys in [2, 20] {
            var near = builder(.near)
            near.addRealBuilding([[plot(0)]], ground: 0, height: Float(storeys) * 3.2, storeys: storeys, kind: .house)
            let parts = near.shadowParts.values.flatMap { $0 }
            XCTAssertEqual(parts.map(\.count), [6, 24], "its middle, then its edge")
            XCTAssertEqual(parts.map(\.first), [0, 6])
            let edge = Map3DFarDetail.rank(size: 14 * Map3DFarDetail.shadowShare)
            XCTAssertEqual(parts.last?.rank, edge)
            XCTAssertLessThan(parts.first?.rank ?? edge, edge, "\(storeys) floors")
            // The six are the ones under it.
            guard let mesh = near.shadows.values.first else { return XCTFail("no shadow") }
            for index in mesh.indices.prefix(6) {
                let vertex = mesh.vertices[Int(index)]
                XCTAssertTrue((-0.01...6.01).contains(vertex.x) && (-0.01...14.01).contains(vertex.z), "\(vertex)")
            }
            // Drawn whole nearer than anything is left out.
            XCTAssertEqual(near.chunks().reduce(0) { $0 + $1.shadowIndexCount(at: 0) }, 30)
        }
    }

    /// Decision 2526: each side of the soft edge goes by what of it is open
    /// to the sky: between two houses of a row none is, and goes first; to
    /// the street and the yard it stays (six floors: three's edge is under
    /// 2.8 m wide). Near, all of it is drawn.
    func testTheShadowsEdgeBetweenHousesGoesFirst() {
        var row = builder(.near), alone = builder(.near)
        row.addFootprints(footprints([(plot(0), 6), (plot(6), 6), (plot(12), 6)]), clearOf: [], takenBy: [])
        for at: Float in [0, 6, 12] { alone.addRealBuilding([[plot(at)]], ground: 0, height: 19.2, storeys: 6, kind: .house) }
        let chunks = row.chunks(), were = alone.chunks()
        func drawn(_ chunks: [Map3DScene.Chunk], _ level: Int) -> Int { chunks.reduce(0) { $0 + $1.shadowIndexCount(at: level) } }
        XCTAssertEqual(drawn(chunks, 0), 90)
        XCTAssertEqual(drawn(were, 0), 90)
        // Each triangle of the edge left at the first level, by its middle.
        let middles = chunks.flatMap { chunk -> [Map3DPoint] in
            let left = chunk.shadows.indices.prefix(chunk.shadowIndexCount(at: 1)).map { chunk.shadows.vertices[Int($0)] }
            return stride(from: 0, to: left.count, by: 3).map { at in
                Map3DPoint((left[at].x + left[at + 1].x + left[at + 2].x) / 3, 0, (left[at].z + left[at + 1].z + left[at + 2].z) / 3)
            }
        }
        XCTAssertFalse(middles.isEmpty, "the street's side is left")
        XCTAssertLessThan(middles.count * 3, drawn(were, 1))
        for middle in middles {
            XCTAssertFalse((1...17).contains(middle.x) && (1...11).contains(middle.z), "between two houses, at \(middle)")
        }
        // The open piece of a strip: all of it beside a lone house, none
        // under a neighbour, what is past a shorter one.
        let walls = Map3DPartyWalls([.init(rings: [[Map3DPoint(0, 0, 0), Map3DPoint(8, 0, 0), Map3DPoint(8, 0, 6), Map3DPoint(0, 0, 6)]], roof: 9.6)])
        func open(_ z0: Float, _ z1: Float, _ x: Float) -> (along: Float, across: Float) {
            walls.open((Map3DPoint(x, 0, z1), Map3DPoint(x, 0, z0)), (Map3DPoint(x + 3, 0, z1), Map3DPoint(x + 3, 0, z0)), atLeast: 4)
        }
        XCTAssertEqual(open(0, 6, 1).along, 0)
        XCTAssertEqual(open(0, 12, 1).along, 6, accuracy: 2)
        XCTAssertEqual(open(0, 12, 20).along, 12, accuracy: 0.01)
        XCTAssertEqual(open(0, 12, 20).across, 3, accuracy: 0.01)
        XCTAssertEqual(open(0, 6, 7).across, 2, accuracy: 0.01, "the strip's outer two thirds")
    }
}
