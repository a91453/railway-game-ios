import Foundation
import GameCore

// Decision 2079: the houses along the roads (``Map3DScene/Builder/fits(_:near:blocked:)``)
// kept off the track, the stations and the real buildings, but not off the
// registered landmarks (``Map3DLandmarkRegistry``): once a line was bought
// and the blocks beside it filled up, they stood in a shrine's wall. So
// each landmark that stands leaves the ground its near model covers here,
// indexed by 64 m cell as the real buildings' outlines are
// (``Map3DScene/Builder/RealCover``), and a house keeps as far off it.
//
// ``LandmarkPlan`` is not used for it: that is the far model's, which may
// leave out walls and small halls, in 4 m cells that take in the cells
// beside them, and it decides which real buildings are not drawn.

/// Decision 2079: the ground one placed landmark covers, seen from above,
/// in cells ``cell`` metres square: every cell a triangle of its model
/// touches, and those they shut in (a courtyard, a stadium's pitch).
struct LandmarkGround: Sendable, Equatable {
    static let cell: Float = 2
    let minX: Float, minZ: Float
    let columns: Int, rows: Int
    private(set) var covered: [Bool]

    /// The ground of `mesh` as it stands in the scene; `nil` for an empty
    /// one.
    init?(_ mesh: Map3DMesh) {
        guard let first = mesh.vertices.first, !mesh.indices.isEmpty else { return nil }
        var low = (x: first.x, z: first.z), high = low
        for vertex in mesh.vertices {
            low = (min(low.x, vertex.x), min(low.z, vertex.z))
            high = (max(high.x, vertex.x), max(high.z, vertex.z))
        }
        (minX, minZ) = low
        columns = Int(((high.x - low.x) / Self.cell).rounded(.down)) + 1
        rows = Int(((high.z - low.z) / Self.cell).rounded(.down)) + 1
        covered = Array(repeating: false, count: columns * rows)
        for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let corners = (0..<3).map { k -> (x: Float, z: Float) in
                let vertex = mesh.vertices[Int(mesh.indices[at + k])]
                return (vertex.x, vertex.z)
            }
            for row in rows(of: corners) {
                guard let run = run(of: corners, in: row) else { continue }
                for column in run { covered[row * columns + column] = true }
            }
        }
        fillWhatIsShutIn()
    }

    /// Whether the convex outline `ring` touches a covered cell.
    func touches(_ ring: [(x: Float, z: Float)]) -> Bool {
        rows(of: ring).contains { row in
            run(of: ring, in: row)?.contains { covered[row * columns + $0] } ?? false
        }
    }

    /// The rows of cells the outline `ring` reaches.
    private func rows(of ring: [(x: Float, z: Float)]) -> Range<Int> {
        let low = ring.map(\.z).min() ?? 0, high = ring.map(\.z).max() ?? 0
        let first = max(0, Int(((low - minZ) / Self.cell).rounded(.down)))
        return first..<max(first, min(rows, Int(((high - minZ) / Self.cell).rounded(.down)) + 1))
    }

    /// The cells of row `row` the convex outline `ring` touches: from the
    /// least to the greatest x it has between the row's two sides.
    private func run(of ring: [(x: Float, z: Float)], in row: Int) -> Range<Int>? {
        let north = minZ + Float(row) * Self.cell, south = north + Self.cell
        var low = Float.infinity, high = -Float.infinity
        var a = ring[ring.count - 1]
        for b in ring {
            if b.z >= north, b.z <= south { (low, high) = (min(low, b.x), max(high, b.x)) }
            for side in [north, south] where (a.z < side) != (b.z < side) {
                let x = a.x + (b.x - a.x) * (side - a.z) / (b.z - a.z)
                (low, high) = (min(low, x), max(high, x))
            }
            a = b
        }
        guard low <= high else { return nil }
        let first = max(0, Int(((low - minX) / Self.cell).rounded(.down)))
        let end = min(columns, Int(((high - minX) / Self.cell).rounded(.down)) + 1)
        return first < end ? first..<end : nil
    }

    /// Covers the bare cells no way leads to from the edge of the box.
    private mutating func fillWhatIsShutIn() {
        var open = Array(repeating: false, count: covered.count), left: [Int] = []
        func reach(_ row: Int, _ column: Int) {
            guard row >= 0, row < rows, column >= 0, column < columns else { return }
            let at = row * columns + column
            guard !covered[at], !open[at] else { return }
            open[at] = true
            left.append(at)
        }
        for row in 0..<rows { reach(row, 0); reach(row, columns - 1) }
        for column in 0..<columns { reach(0, column); reach(rows - 1, column) }
        while let at = left.popLast() {
            let row = at / columns, column = at % columns
            reach(row - 1, column); reach(row + 1, column); reach(row, column - 1); reach(row, column + 1)
        }
        covered = open.map { !$0 }
    }
}

extension Map3DScene.Builder {
    /// Decision 2079: the ground of the landmarks standing in the scene or
    /// reaching into it, which the houses along the roads keep off
    /// (``LandmarkState/cover``).
    struct LandmarkCover {
        private(set) var grounds: [LandmarkGround] = []
        /// The grounds whose boxes, twice ``RealCover/margin`` wider, reach
        /// each 64 m cell.
        private(set) var byCell: [Map3DScene.ChunkKey: [Int]] = [:]

        var isEmpty: Bool { grounds.isEmpty }

        mutating func add(_ ground: LandmarkGround, cells: Set<Map3DScene.ChunkKey>) {
            for cell in cells { byCell[cell, default: []].append(grounds.count) }
            grounds.append(ground)
        }

        /// Whether `house`, which lies in `cells`, reaches within
        /// ``RealCover/margin`` of a landmark's ground.
        func reaches(_ house: StreetHouse, cells: Set<Map3DScene.ChunkKey>) -> Bool {
            let near = cells.reduce(into: Set<Int>()) { $0.formUnion(byCell[$1] ?? []) }
            guard !near.isEmpty else { return false }
            let ring = StreetHouse(middle: house.middle, front: house.front, along: house.along, width: house.width + 2 * RealCover.margin,
                                   depth: house.depth + 2 * RealCover.margin).corners.map { (x: $0.x, z: $0.z) }
            return near.contains { grounds[$0].touches(ring) }
        }
    }

    /// Decision 2079: keeps the houses along the roads off the ground of
    /// `mesh`, a landmark as it stands in the scene; nothing on a map that
    /// lays none.
    mutating func coverGround(under mesh: Map3DMesh) {
        guard state.roadside.streetFrontage, let ground = LandmarkGround(mesh) else { return }
        // Wide enough for the corner of a turned house grown by the margin.
        let past = 2 * RealCover.margin
        let far = (x: ground.minX + Float(ground.columns) * LandmarkGround.cell, z: ground.minZ + Float(ground.rows) * LandmarkGround.cell)
        state.landmarks.cover.add(ground, cells: cells(under: [Map3DPoint(ground.minX - past, 0, ground.minZ - past),
                                                               Map3DPoint(far.x + past, 0, far.z + past)]))
    }

    /// Decision 2079: the ground of `landmark`, whose middle is out of the
    /// region (so its model is drawn by another block of chunks), where it
    /// reaches in: a block is built ``Map3DStreaming/apron`` wider than the
    /// chunks it keeps, less than half of the longest landmarks. Whether it
    /// stands is read from the whole network. A base under its foot
    /// (LANDMARK-PLINTH) is left out: no landmark that long has one.
    mutating func coverGround(ofLandmarkBeyond landmark: Map3DLandmarkRegistration, snapshot: RailwaySnapshot?, frame: RealWorldFrame) {
        guard state.roadside.streetFrontage else { return }
        let place = frame.worldPosition(ofLandmark: landmark.id, latitude: landmark.latitude, longitude: landmark.longitude)
        let past = landmark.station == nil ? RealCover.margin : RealCover.margin + Self.stationShift
        let reach = (x: Double(landmark.size.x / 2 + past) * Self.metre, y: Double(landmark.size.y / 2 + past) * Self.metre)
        // Decision 2179: its footprint's middle, off a station's origin.
        let off = landmark.station?.middle ?? (x: 0, y: 0)
        let middle = (x: place.x + Double(off.x) * Self.metre, y: place.y - Double(off.y) * Self.metre)
        guard middle.x + reach.x >= region.minX, middle.x - reach.x <= region.maxX,
              middle.y + reach.y >= region.minY, middle.y - reach.y <= region.maxY else { return }
        if landmark.station != nil {
            let stood = stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            if stood.stands { coverGround(under: stood.mesh(landmark.model(full: true))) }
            return
        }
        let centre = point(x: place.x, y: place.y, height: 0)
        // Decision 2162: the track runs on one with a rail deck.
        guard landmark.railDeck != nil || snapshot.map({ isClearOfTrack(landmark, centre: centre, snapshot: $0) }) ?? true else { return }
        coverGround(under: landmark.model(full: true).placed(origin: centre, ground: 0, rotation: 0))
    }

    /// Decision 2293: whether a building of the game's city, `side` metres
    /// square round `middle`, reaches a landmark's ground. The real buildings
    /// keep the lots they stand on; a station's own outline under the track
    /// is not among them (``underRailway(_:)``), so a tower stood up through
    /// the roof of the landmark drawn there.
    func reachesLandmark(squareRound middle: Map3DPoint, side: Float) -> Bool {
        guard !state.landmarks.cover.isEmpty else { return false }
        let square = StreetHouse(middle: middle, front: Map3DPoint(0, 0, 1), along: Map3DPoint(1, 0, 0), width: side, depth: side)
        return state.landmarks.cover.reaches(square, cells: cells(under: square.corners))
    }

    /// Whether `box`, whose outline on the ground is `corners` (a house laid
    /// along a road), reaches a real building (decision 723) or a landmark
    /// (decision 2079).
    func reachesWhatStands(_ box: StreetHouse, corners: [Map3DPoint]) -> Bool {
        guard !state.realCover.footprintCover.outlines.isEmpty || !state.realCover.tileCover.outlines.isEmpty || !state.landmarks.cover.isEmpty
        else { return false }
        // Every cell its box touches: at most four.
        let cells = cells(under: corners)
        return state.realCover.footprintCover.reaches(box, cells: cells) || state.realCover.tileCover.reaches(box, cells: cells)
            || state.landmarks.cover.reaches(box, cells: cells)
    }
}
