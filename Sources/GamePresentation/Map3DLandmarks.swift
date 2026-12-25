import Foundation
import GameCore

// Decision 331: landmarks from the native model kits, where the real ones
// stand. On a real-world map, Taiwan's temples (``RealTemples``) as the
// civic kit's temples (#946's `Map3DCivicKit`, used as it is): a large one
// for the hundred religious events' temples and the listed monuments, a
// hall, gate and burner for the others, a side hall for a Tudigong shrine.
// Decision 935: the burner before the hall the studio's Tiangong burner,
// and the studio's stone lions at the door.
// Close up only; from farther, a low box hidden inside the hall. The kits
// are libraries: nothing in them changes.

extension Map3DScene.Builder {
    /// Close up, the most triangles a scene's temples may have, and a
    /// 512 m chunk's: past them, only the temples nearest the scene's
    /// middle.
    static let templeTriangles = 60_000
    static let templeChunkTriangles = 10_000

    /// A temple drawn: the model, its front +x and the middle of its
    /// ground at the origin; how long and wide that ground is; and the box
    /// drawn from farther, inside its main hall (its middle along x, its
    /// length, width and height).
    struct TempleModel: Sendable {
        let mesh: Map3DMesh
        let length: Float
        let width: Float
        let hall: (x: Float, length: Float, width: Float, height: Float)

        var triangles: Int { mesh.indices.count / 3 }
    }

    /// Decision 1035: which of the studio's small temple pieces the kit
    /// temples take: none, their close-up shapes, or their far ones.
    enum TempleProps: Sendable { case none, near, far }

    /// Decision 1035: the pieces the scene's temples take, measured on
    /// the scenes with the most temples (``Map3DTemplePropTests``): with
    /// the far shapes they draw at least nine in ten of the temples they
    /// drew without them (Taipei 22 of 23); with the close-up shapes,
    /// 1,700 triangles more a temple, two no longer fit a chunk and only
    /// two in three were drawn (Taipei 15 of 23).
    static let templeProps = TempleProps.far

    /// Each size's temple, from the civic kit.
    static let templeModels: [RealTemples.Size: TempleModel] = templeModels(props: templeProps)

    /// Decision 1035: where the dragon columns stand on the gate, how
    /// tall they are drawn (``Map3DTempleProp/dragonPillar`` is 3.2 m, cut
    /// to the gate's eaves, never under 2.6 m), and where the dragons sit
    /// on the hall's ridge; `nil` where the gate leaves no room.
    static let templePropPlaces: (pillarX: Float, pillarZ: Float, pillarFoot: Float, pillarHeight: Float?, ridgeX: Float, ridgeY: Float) = {
        // The gate at x 7 on the 0.12 m square, its pad 5–9 m and 0.25 m
        // high: the columns 0.4 m in from its front, 1.2 m outside the
        // lions (±1.75 m).
        let gate: Float = 7, pillarX: Float = 9 - 0.4, pillarZ: Float = 1.75 + 1.2, foot: Float = 0.12 + 0.25
        let radius = (Map3DTempleProp.dragonPillar.model.map { max($0.maximum.x - $0.minimum.x, $0.maximum.y - $0.minimum.y) } ?? 0.7) / 2
        // The lowest of the gate's roof over the column's base (the kit's
        // native x front, y left, z up).
        let eaves = Map3DCivicKit.model(for: .templeGate).vertices.filter { v in
            v.z > 3 && abs(v.x + gate - pillarX) <= radius && abs(abs(v.y) - pillarZ) <= radius
        }.map(\.z).min().map { $0 + 0.12 }
        let room = eaves.map { $0 - foot - 0.05 } ?? 3.2
        let height: Float? = room >= 3.2 ? 3.2 : room >= 2.6 ? room : nil
        // The hall at x −5: the top of its ridge at its middle.
        let hall: Float = -5
        let ridge = Map3DCivicKit.model(for: .templeHall).vertices.filter { abs($0.x) < 0.6 && abs($0.y) < 0.6 }.map(\.z).max() ?? 5.87
        return (pillarX, pillarZ, foot, height, hall, 0.12 + ridge)
    }()

    /// Each size's temple, from the civic kit, with the studio's pieces
    /// `props`.
    static func templeModels(props: TempleProps) -> [RealTemples.Size: TempleModel] {
        func part(_ part: Map3DCivicKit.Part, _ x: Float, into builder: inout StationKitBuilder) {
            builder.add(Map3DCivicKit.model(for: part), at: Map3DPoint(x, 0.12, 0))
        }
        // Decision 935: the studio's Tiangong burner (Meshy's shape) on
        // the square's middle line, its front away from the hall.
        func tiangong(_ x: Float, into builder: inout StationKitBuilder) {
            guard let model = Map3DMeshyMarketTemple.tiangongBurner.model else { return }
            builder.add(model, at: Map3DPoint(x, 0.12, 0))
        }
        // And the studio's stone lions `apart` metres apart at `x`, facing
        // out: the male on the temple's left (its −z, looking out along +x).
        // Decision 1035: `scale` times their 1.8 m.
        func lions(_ x: Float, apart: Float, scale: Float = 1, into builder: inout StationKitBuilder) {
            for (lion, z) in [(Map3DTempleStoneLion.left, -apart / 2), (.right, apart / 2)] {
                guard let model = lion.model else { continue }
                builder.add(model, at: Map3DPoint(x, 0.12, z), scale: scale)
            }
        }
        func prop(_ near: Map3DTempleProp, _ far: Map3DTempleProp) -> Map3DModelPack.Model? {
            switch props {
            case .none: nil
            case .near: near.model
            case .far: far.model
            }
        }
        let places = templePropPlaces
        // The kit's temple square, 30 m by 32 m, its main hall at -6, as
        // it is: with the Tiangong burner it would pass 5,000 triangles,
        // and two would no longer fit a chunk (``templeChunkTriangles``).
        var large = StationKitBuilder()
        large.add(Map3DCivicKit.model(for: .templePlaza), at: .zero)
        // A main hall, the Tiangong burner and a gate on a smaller square,
        // the lions before the gate (its pad 5 to 9 m).
        var temple = StationKitBuilder()
        temple.box(0, 0, 0, 22, 16, 0.12, Map3DPalette.plaza)
        part(.templeHall, -5, into: &temple)
        tiangong(2, into: &temple)
        part(.templeGate, 7, into: &temple)
        lions(9.9, apart: 3.5, into: &temple)
        // Decision 1035: the cut-tile dragons on the hall's ridge, facing
        // out, and a dragon column each side of the gate's front, outside
        // the lions.
        if let dragons = prop(.ridgeDragons, .ridgeDragonsFar) {
            temple.add(dragons, at: Map3DPoint(places.ridgeX, places.ridgeY, 0))
        }
        if let pillar = prop(.dragonPillar, .dragonPillarFar), let height = places.pillarHeight {
            for z in [-places.pillarZ, places.pillarZ] {
                temple.add(pillar, at: Map3DPoint(places.pillarX, places.pillarFoot, z), height: height / 3.2)
            }
        }
        // A side hall, the Tiangong burner and the lions either side of
        // the way to it. Decision 1035: a shrine's lions 1.2 m, two thirds
        // of a temple's, and Tudigong on the hall's platform at its door.
        var small = StationKitBuilder()
        small.box(0, 0, 0, 12, 11, 0.12, Map3DPalette.plaza)
        part(.templeSideHall, -1.5, into: &small)
        tiangong(4.5, into: &small)
        lions(2.6, apart: 4.4, scale: 1.2 / 1.8, into: &small)
        if let figure = prop(.tudigong, .tudigongFar) {
            small.add(figure, at: Map3DPoint(Self.tudigongX, 0.12 + 0.35, 0))
        }
        // The halls' walls (the kit's `templeHall` and `templeSideHall`):
        // 1.6 m shorter and 1 m narrower than the hall, 0.7 m back, 3.4 m
        // tall on its 0.35 m platform on the square; the box a little
        // inside them.
        return [
            .large: TempleModel(mesh: large.mesh, length: 30, width: 32, hall: (-6.7, 8.2, 10.8, 3.3)),
            .temple: TempleModel(mesh: temple.mesh, length: 22, width: 16, hall: (-5.7, 8.2, 10.8, 3.3)),
            .small: TempleModel(mesh: small.mesh, length: 12, width: 11, hall: (-2.2, 5.2, 5.8, 3.3)),
        ]
    }

    /// Decision 1035: Tudigong's middle on a shrine's square. The side
    /// hall (at −1.5) has its wall's front at 0.5 m and the bases of its
    /// front columns from 1.45 m: the figure, 0.7 m deep, half a metre
    /// before the wall, clear of both.
    static let tudigongX: Float = 1.0

    /// How high over a temple's foot its hall's walls begin: the square
    /// and the hall's platform.
    static let templeHallFloor: Float = 0.12 + 0.35

    /// The ways a temple may face, in turn: south, as temples face, then
    /// east, west and north.
    static let templeFacings = [Map3DPoint(0, 0, 1), Map3DPoint(1, 0, 0), Map3DPoint(-1, 0, 0), Map3DPoint(0, 0, -1)]

    /// The corners of the ground a temple `model` on `centre` facing
    /// `facing` takes, in ``isClear(_:facing:)``'s order.
    static func templeFootprint(_ model: TempleModel, centre: Map3DPoint, facing: Map3DPoint) -> [Map3DPoint] {
        let side = facing.cross(.up), back = centre - facing * (model.length / 2), out = centre + facing * (model.length / 2)
        let half = model.width / 2
        return [back - side * half, back + side * half, out + side * half, out - side * half]
    }

    /// Decision 331: `temples` in the scene, laid on the world by `frame`,
    /// nearest the scene's middle first, each the first way it faces
    /// clear of track, platforms and roads and on no cell in `cleared` or
    /// another's, on ground it can stand on (``templeFooting(_:)``); within
    /// ``templeTriangles``, and ``templeChunkTriangles`` a chunk. Returns
    /// the 64 m cells they stand on, which keep no city
    /// lot. `models` and `animals` (decision 1035's measure) stand in for
    /// ``templeModels`` and the squares' dogs and pigeons.
    mutating func addTemples(_ temples: RealTemples, frame: RealWorldFrame, clearOf cleared: Set<Map3DScene.ChunkKey>,
                             models: [RealTemples.Size: TempleModel]? = nil, animals withAnimals: Bool = true) -> Set<Map3DScene.ChunkKey> {
        let models = models ?? Self.templeModels
        let middle = (x: (region.minX + region.maxX) / 2, y: (region.minY + region.maxY) / 2)
        var near: [(distance: Double, place: (x: Double, y: Double), size: RealTemples.Size)] = []
        for temple in temples.temples {
            let place = frame.worldPosition(latitude: temple.latitude, longitude: temple.longitude)
            guard contains(x: place.x, y: place.y) else { continue }
            let dx = place.x - middle.x, dy = place.y - middle.y
            near.append(((dx * dx + dy * dy).squareRoot(), place, temple.size))
        }
        near.sort { ($0.distance, $1.size, $0.place.x, $0.place.y) < ($1.distance, $0.size, $1.place.x, $1.place.y) }
        var taken = Set<Map3DScene.ChunkKey>(), triangles = 0, chunkTriangles: [Map3DScene.ChunkKey: Int] = [:]
        var stood: [(size: RealTemples.Size, centre: Map3DPoint, foot: Map3DPoint, facing: Map3DPoint, chunk: Map3DScene.ChunkKey)] = []
        for temple in near {
            let centre = point(x: temple.place.x, y: temple.place.y, height: 0)
            let chunk = key(of: centre)
            // LANDMARK-PLINTH-DEFAULT: its own size, and a smaller one only
            // where every way that one could face is too steep.
            sizes: for size in Self.templeSizes(from: temple.size) {
                guard let model = models[size] else { break }
                let cost = model.triangles
                guard triangles + cost <= Self.templeTriangles, chunkTriangles[chunk, default: 0] + cost <= Self.templeChunkTriangles else { break }
                // REVIEW-L33: not inside a registered landmark (decision 928's
                // Wen Wu Temple stands on a mapped temple's point).
                guard !underLandmark(centre) else { break }
                var steep = false
                for facing in Self.templeFacings {
                    let footprint = Self.templeFootprint(model, centre: centre, facing: facing)
                    let cells = cells(under: footprint)
                    guard cleared.isDisjoint(with: cells), taken.isDisjoint(with: cells), !onPlacedGround(footprint),
                          !underLandmark(outline: footprint), isClear(footprint, facing: facing)
                    else { continue }
                    guard let footing = templeFooting(footprint) else {
                        steep = true
                        continue
                    }
                    let plinth = footing.bottom == nil ? 0 : Self.templePlinthTriangles
                    guard triangles + cost + plinth <= Self.templeTriangles,
                          chunkTriangles[chunk, default: 0] + cost + plinth <= Self.templeChunkTriangles else { break sizes }
                    let foot = Map3DPoint(centre.x, footing.floor, centre.z)
                    target = .close
                    mesh(at: centre) { mesh in
                        // Its square on a stone base down into the lowest
                        // ground under it.
                        if let bottom = footing.bottom {
                            mesh.addBox(base: Map3DPoint(centre.x, bottom, centre.z), forward: facing, length: model.length, width: model.width,
                                        height: foot.y - bottom, top: LandmarkMesh.plinthStone, side: LandmarkMesh.plinthStone, capped: false)
                        }
                        mesh.append(model.mesh, at: foot, forward: facing)
                    }
                    stood.append((size, centre, foot, facing, chunk))
                    let hall = foot + facing * model.hall.x + Map3DPoint(0, Self.templeHallFloor, 0)
                    for level in [Target.near, .far] {
                        target = level
                        mesh(at: centre) { mesh in
                            // And the hall's box on as much of that base as
                            // is under it.
                            if let bottom = footing.bottom {
                                mesh.addBox(base: Map3DPoint(hall.x, bottom, hall.z), forward: facing, length: model.hall.length,
                                            width: model.hall.width, height: hall.y - bottom, top: LandmarkMesh.plinthStone,
                                            side: LandmarkMesh.plinthStone, capped: false)
                            }
                            mesh.addBox(base: hall, forward: facing, length: model.hall.length, width: model.hall.width, height: model.hall.height,
                                        top: Map3DPalette.templeRoof, side: Map3DPalette.templeWall)
                        }
                    }
                    target = .base
                    taken.formUnion(cells)
                    triangles += cost + plinth
                    chunkTriangles[chunk, default: 0] += cost + plinth
                    break sizes
                }
                guard steep else { break }
            }
        }
        // Decision 1035: then the dogs and pigeons of the squares that have
        // them, nearest first, in what the caps have left, never in place
        // of a temple.
        target = .close
        defer { target = .base }
        for temple in stood where withAnimals {
            let animals = templeAnimals(temple.size, centre: temple.centre), cost = animals.indices.count / 3
            guard cost > 0, triangles + cost <= Self.templeTriangles, chunkTriangles[temple.chunk, default: 0] + cost <= Self.templeChunkTriangles
            else { continue }
            mesh(at: temple.centre) { $0.append(animals, at: temple.foot, forward: temple.facing) }
            triangles += cost
            chunkTriangles[temple.chunk, default: 0] += cost
        }
        return taken
    }

    /// LANDMARK-PLINTH-DEFAULT: the triangles of the stone base under a
    /// temple's square on a slope (four walls; its top is under the square).
    static let templePlinthTriangles = 8

    /// LANDMARK-PLINTH-DEFAULT: the sizes a temple of `size` may be drawn
    /// in, in turn: its own, then each smaller one, for the ground that is
    /// too steep under the larger whichever way it faces.
    static func templeSizes(from size: RealTemples.Size) -> [RealTemples.Size] {
        let all: [RealTemples.Size] = [.large, .temple, .small]
        return Array(all[(all.firstIndex(of: size) ?? 0)...])
    }

    /// LANDMARK-PLINTH-DEFAULT (decision 1053): how a temple stands on
    /// the ground `footprint` (``templeFootprint(_:centre:facing:)``'s
    /// corners): the height of its square, and the foot of the stone base
    /// under it, ``LandmarkMesh/plinthTuck`` under the lowest ground,
    /// where it stands on one. As it always did, on the lowest ground at
    /// its four corners, where the highest ground under it is less than
    /// ``LandmarkMesh/plinthLeast`` over that; from that on, on the highest
    /// (the uphill half of its square, its burner and lions with it, was
    /// under the ground: 8,284 of Taiwan's 19,201 temples by half a metre
    /// or more, 2026-11-29). `nil` where the ground falls more than
    /// ``LandmarkMesh/plinthMost`` across it: no temple stands there this
    /// way round.
    mutating func templeFooting(_ footprint: [Map3DPoint]) -> (floor: Float, bottom: Float?)? {
        // The corners and eight steps each way between them (under 4 m
        // apart under the largest).
        var high = -Float.infinity, low = Float.infinity
        for i in 0...8 {
            let u = Float(i) / 8
            let near = footprint[0] + (footprint[1] - footprint[0]) * u, far = footprint[3] + (footprint[2] - footprint[3]) * u
            for j in 0...8 {
                let at = near + (far - near) * (Float(j) / 8)
                let height = drawnGround(x: at.x, z: at.z)
                high = max(high, height)
                low = min(low, height)
            }
        }
        guard high - low <= LandmarkMesh.plinthMost else { return nil }
        let corners = footprint.map { drawnGround(x: $0.x, z: $0.z) }.min() ?? low
        guard high - corners >= LandmarkMesh.plinthLeast else { return (corners, nil) }
        return (high, low - LandmarkMesh.plinthTuck)
    }

    /// The 64 m cells under the ground `footprint`'s corners span.
    func cells(under footprint: [Map3DPoint]) -> Set<Map3DScene.ChunkKey> {
        let keys = footprint.map { chunk(of: $0) }
        var cells = Set<Map3DScene.ChunkKey>()
        for row in keys.map(\.row).min()!...keys.map(\.row).max()! {
            for column in keys.map(\.column).min()!...keys.map(\.column).max()! { cells.insert(Map3DScene.ChunkKey(column: column, row: row)) }
        }
        return cells
    }

    /// The 64 m cells `mesh` (in the scene) stands over, or comes within
    /// `margin` metres of across the ground: each triangle against each
    /// cell its corners span. Where ``cells(under:)`` takes the whole
    /// rectangle round a shape, this leaves the ground between a long
    /// canopy's arms to the city.
    func cells(under mesh: Map3DMesh, margin: Float) -> Set<Map3DScene.ChunkKey> {
        let side = Float(Double(Land.cellLength) / Self.metre)
        var cells = Set<Map3DScene.ChunkKey>()
        for first in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[first + $0])] }.map { (x: $0.x, z: $0.z) }
            let low = chunk(of: Map3DPoint(corners.map(\.x).min()! - margin, 0, corners.map(\.z).min()! - margin))
            let high = chunk(of: Map3DPoint(corners.map(\.x).max()! + margin, 0, corners.map(\.z).max()! + margin))
            for row in low.row...high.row {
                for column in low.column...high.column {
                    let key = Map3DScene.ChunkKey(column: column, row: row)
                    guard !cells.contains(key) else { continue }
                    // The cell's square in the scene, `margin` wider.
                    let west = Float((Double(column) * Double(Land.cellLength) - originX) / Self.metre) - margin
                    let north = Float((Double(row) * Double(Land.cellLength) - originY) / Self.metre) - margin
                    if Self.triangle(corners, reaches: (west, north, west + side + 2 * margin, north + side + 2 * margin)) { cells.insert(key) }
                }
            }
        }
        return cells
    }

    /// Whether the triangle `corners` (across the ground) and the square
    /// `box` overlap: no side of either parts them (the triangle's own
    /// span along x and z is the caller's).
    static func triangle(_ corners: [(x: Float, z: Float)], reaches box: (minX: Float, minZ: Float, maxX: Float, maxZ: Float)) -> Bool {
        guard corners.map(\.x).max()! >= box.minX, corners.map(\.x).min()! <= box.maxX,
              corners.map(\.z).max()! >= box.minZ, corners.map(\.z).min()! <= box.maxZ else { return false }
        let square = [(box.minX, box.minZ), (box.maxX, box.minZ), (box.maxX, box.maxZ), (box.minX, box.maxZ)]
        for index in 0..<3 {
            let a = corners[index], b = corners[(index + 1) % 3]
            // Across the edge: the triangle's span and the square's.
            let normal = (x: b.z - a.z, z: a.x - b.x)
            let own = corners.map { $0.x * normal.x + $0.z * normal.z }, other = square.map { $0.0 * normal.x + $0.1 * normal.z }
            if own.max()! < other.min()! || other.max()! < own.min()! { return false }
        }
        return true
    }
}
