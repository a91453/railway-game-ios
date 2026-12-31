import GameCore
import Map3DTrackLayout

// Decision 2461: where a tunnel meets the open in Android's 3D scene: its
// portal, the cutting its track comes up in, and the ground cut away round a
// bore too shallow for the ground to cover. The bore itself is made round the
// followed train (`Tunnels3D.kt`, decision 2403), not here: a big save has 200 km
// of tunnel in one scene. Where the tunnels run and open, and what sizes a
// portal has, are iOS's (``Map3DTunnelLayout``).

private typealias Layout = Map3DTunnelLayout
private typealias Vec = QuadSceneVec3

extension QuadSceneVec3 {
    fileprivate func dot(_ b: QuadSceneVec3) -> Float { x * b.x + y * b.y + z * b.z }

    fileprivate func cross(_ b: QuadSceneVec3) -> QuadSceneVec3 {
        QuadSceneVec3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x)
    }
}

/// A world's tunnels as both platforms draw them (``Map3DTunnelLayout``).
public struct Scene3DTunnelNetwork {
    /// The network's edges; none in a world with no tunnel.
    let edges: [TrackAlignment]
    /// What carries each of ``edges``, its tunnels drawn out to the portal of the track beside.
    let drawn: [[Map3DTunnelLayout.Stretch]]
    /// The nodes where a drawn tunnel meets the open.
    let portals: Set<TrackNodeID>
    let mouths: [Map3DTunnelLayout.Mouth]
    private let places: [TrackEdgeID: Int]
    /// The least and the most of each edge's points seen from above, in world units.
    private let bounds: [(low: PlanPoint, high: PlanPoint)]

    init(world: GameWorld) {
        let network = world.network.edges
        guard network.contains(where: { $0.sectionSpans.contains { $0.kind == .tunnel && $0.end > $0.start } }) else {
            (edges, drawn, portals, mouths, places, bounds) = ([], [], [], [], [:], [])
            return
        }
        edges = network.compactMap { world.trackAlignment(of: $0.id) }
        let known = Set(edges.flatMap { [$0.edge.from, $0.edge.to] }.filter(world.isTunnelPortal))
        (drawn, portals) = Layout.drawnStretches(edges, portals: known)
        mouths = Layout.mouths(edges, drawn: drawn, portals: portals)
        places = Dictionary(uniqueKeysWithValues: edges.enumerated().map { ($1.edge.id, $0) })
        bounds = edges.map { alignment in
            var low = PlanPoint(x: .max, y: .max), high = PlanPoint(x: .min, y: .min)
            for point in alignment.geometry.points {
                low = PlanPoint(x: min(low.x, point.x), y: min(low.y, point.y))
                high = PlanPoint(x: max(high.x, point.x), y: max(high.y, point.y))
            }
            return (low, high)
        }
    }

    /// Whether edge number `index` may come within `reach` metres of (`x`, `z`)
    /// of a scene whose origin is `origin`, east and south.
    func isNear(_ index: Int, x: Float, z: Float, reach: Float, origin: (x: Double, y: Double)) -> Bool {
        let unit = Scene3DBuilder.unitsPerMetre, (low, high) = bounds[index], reach = Double(reach) * unit
        let x = Double(x) * unit + origin.x, y = Double(z) * unit + origin.y
        return Double(low.x) <= x + reach && Double(high.x) >= x - reach && Double(low.y) <= y + reach && Double(high.y) >= y - reach
    }

    /// What carries `edge`, as drawn.
    func stretches(of edge: TrackEdge) -> [Map3DTunnelLayout.Stretch] {
        places[edge.id].map { drawn[$0] } ?? edge.sectionSpans.map { Layout.Stretch(kind: $0.kind, start: $0.start, end: $0.end) }
    }
}

/// The drawn ground (``Scene3DBuilder``'s `addTerrain`): squares whose heights
/// are known at their corners, each two triangles cut from its north-west corner
/// to its south-east one.
struct Scene3DTerrain {
    let minX: Float
    let minZ: Float
    let step: Float
    /// How many squares each way.
    let count: Int
    /// The corners' heights, by row and then column.
    let heights: [Float]

    /// The ground's height at (`x`, `z`), held at the land's edge past it.
    func height(x: Float, z: Float) -> Float {
        let across = min(max((x - minX) / step, 0), Float(count)), down = min(max((z - minZ) / step, 0), Float(count))
        let column = min(Int(across), count - 1), row = min(Int(down), count - 1)
        let u = across - Float(column), v = down - Float(row)
        let first = row * (count + 1) + column, below = first + count + 1
        return v >= u
            ? heights[first] + (heights[below] - heights[first]) * v + (heights[below + 1] - heights[below]) * u
            : heights[first] + (heights[first + 1] - heights[first]) * u + (heights[below + 1] - heights[first + 1]) * v
    }
}

/// Pieces of track in the scene, found by where they are.
private struct TrackPieces {
    private struct Square: Hashable { let column: Int, row: Int }
    private static let side: Float = 32
    /// The farthest off a piece is asked for, metres.
    static let reach: Float = 16

    private var pieces: [(a: Vec, b: Vec)] = []
    private var squares: [Square: [Int]] = [:]

    private static func square(_ x: Float, _ z: Float) -> Square {
        Square(column: Int((x / side).rounded(.down)), row: Int((z / side).rounded(.down)))
    }

    mutating func add(_ line: [Vec]) {
        for (a, b) in zip(line, line.dropFirst()) {
            let low = Self.square(min(a.x, b.x) - Self.reach, min(a.z, b.z) - Self.reach)
            let high = Self.square(max(a.x, b.x) + Self.reach, max(a.z, b.z) + Self.reach)
            for row in low.row...high.row {
                for column in low.column...high.column { squares[Square(column: column, row: row), default: []].append(pieces.count) }
            }
            pieces.append((a, b))
        }
    }

    /// The place on each piece round `point` nearest to it seen from above.
    private func near(_ point: Vec) -> [Vec] {
        (squares[Self.square(point.x, point.z)] ?? []).map { index in
            let (a, b) = pieces[index], x = b.x - a.x, z = b.z - a.z, squared = x * x + z * z
            return a + (b - a) * (squared > 0 ? min(max(((point.x - a.x) * x + (point.z - a.z) * z) / squared, 0), 1) : 0)
        }
    }

    /// How far across from `point` the nearest other track at its height runs,
    /// against `across` and along it (iOS's `Map3DTrackCover.tunnelsBeside`).
    func beside(_ point: Vec, across: Vec, within: Float) -> (minus: Float?, plus: Float?) {
        var minus: Float?, plus: Float?
        for on in near(point) where abs(on.y - point.y) <= 2 {
            let gap = Vec(on.x - point.x, 0, on.z - point.z), distance = gap.length, sideways = gap.dot(across)
            // Beside it, not on it nor ahead of it.
            guard distance > 1.5, distance <= within, abs(sideways) >= distance * 0.9 else { continue }
            if sideways > 0 { plus = min(plus ?? within, sideways) } else { minus = min(minus ?? within, -sideways) }
        }
        return (minus, plus)
    }

    /// Whether another track runs closely over `point`, which then covers it.
    func runsOver(_ point: Vec) -> Bool {
        near(point).contains { on in
            on.y - point.y > 3 && on.y - point.y < 7.5 && Vec(on.x - point.x, 0, on.z - point.z).length <= 2 * Layout.boreHalfWidth
        }
    }
}

/// The mouths of the tunnels round a scene's centre.
struct Scene3DTunnelMouths {
    /// How far out from a mouth its cutting is drawn at most, metres: past
    /// where the camera of the fastest train is drawn in
    /// (`Map3DFollowEngine.enclosure`, some 125 m), and most cuttings whole.
    static let longestCutting: Float = 400
    /// How far apart the sections of a cutting are, metres.
    static let sectionStep: Float = 8
    /// A cutting's floor under the rails, its walls' inner faces from the rails'
    /// middle (the bore's), and how thick those are, metres.
    static let floorDrop: Float = 0.6
    static let wallThickness: Float = 0.55
    /// How far the ground is cut away behind a wall's face, under its coping.
    static let cutBehind: Float = 0.4
    /// How far a wall stands over the ground, metres.
    static let coping: Float = 0.2
    /// Rails this far over the ground lie on it (``Scene3DBuilder``'s `addTracks`), metres.
    static let onGround: Float = 0.45

    /// The track from a mouth up to where it comes out of the ground.
    private struct Cutting {
        var line: [Vec]
        /// Whether it ends though still in the ground.
        var isCutOff = false
    }

    private let network: Scene3DTunnelNetwork
    private let terrain: Scene3DTerrain
    private let origin: (x: Double, y: Double)
    private var cuttings: [Cutting] = []
    private var openings: [Layout.PortalEnd] = []
    /// The stretches of each edge drawn at their own height, in the ground, not on it.
    private var lowered: [TrackEdgeID: [Range<Int64>]] = [:]
    /// What the ground is cut open along, seen from above.
    private var rings: [[SIMD2<Double>]] = []

    init(network: Scene3DTunnelNetwork, terrain: Scene3DTerrain, origin: (x: Double, y: Double), centerX: Float, centerZ: Float, reach: Float) {
        self.network = network
        self.terrain = terrain
        self.origin = origin
        guard !network.mouths.isEmpty else { return }
        var meeting: [TrackNodeID: [(edge: Int, isFrom: Bool)]] = [:]
        for (index, alignment) in network.edges.enumerated() {
            meeting[alignment.edge.from, default: []].append((index, true))
            meeting[alignment.edge.to, default: []].append((index, false))
        }
        for mouth in network.mouths {
            let point = Self.rail(mouth.position, origin: origin)
            guard abs(point.x - centerX) <= reach, abs(point.z - centerZ) <= reach else { continue }
            openings.append(Layout.PortalEnd(point: point, into: mouth.into))
            dig(from: mouth, at: point, meeting: meeting)
        }
    }

    /// The rails' middle over a point of the track.
    static func rail(_ position: WorldCoordinate, origin: (x: Double, y: Double)) -> QuadSceneVec3 {
        QuadSceneVec3(
            Float((Double(position.x) - origin.x) / Scene3DBuilder.unitsPerMetre),
            Float(Double(position.z) / Scene3DBuilder.unitsPerMetre) + Scene3DBuilder.railLift,
            Float((Double(position.y) - origin.y) / Scene3DBuilder.unitsPerMetre)
        )
    }

    /// Whether the rails of `edge` are in a cutting at `distance` along it.
    func isLowered(_ edge: TrackEdgeID, at distance: Int64) -> Bool {
        lowered[edge]?.contains { $0.contains(distance) } ?? false
    }

    /// Where along `edge` its track is to be parted: at a mouth, and where its cutting ends.
    func breaks(of edge: TrackEdge) -> [Int64] {
        guard lowered[edge.id] != nil || network.stretches(of: edge).contains(where: { $0.kind == .tunnel }) else { return [] }
        let ends = network.stretches(of: edge).flatMap { [$0.start, $0.end] } + (lowered[edge.id] ?? []).flatMap { [$0.lowerBound, $0.upperBound] }
        return Set(ends).filter { $0 > 0 && $0 < edge.length }.sorted()
    }

    /// Follows the track out of `mouth`, on through a node only one other edge
    /// meets, until its rails lie on the ground.
    private mutating func dig(from mouth: Layout.Mouth, at start: Vec, meeting: [TrackNodeID: [(edge: Int, isFrom: Bool)]]) {
        func isOut(_ p: Vec) -> Bool { p.y >= terrain.height(x: p.x, z: p.z) + Self.onGround }
        guard !isOut(start) else { return }
        let metre = Scene3DBuilder.unitsPerMetre, step = Int64(Double(Self.sectionStep) * metre), longest = Int64(Double(Self.longestCutting) * metre)
        var cutting = Cutting(line: [start], isCutOff: true)
        var on = mouth.edge, backward = mouth.runsOn, at = mouth.distance, walked: Int64 = 0
        while walked < longest {
            let alignment = network.edges[on]
            if backward ? at == 0 : at == alignment.geometry.length {
                let node = backward ? alignment.edge.from : alignment.edge.to
                let others = (meeting[node] ?? []).filter { $0.edge != on }
                guard others.count == 1, let other = others.first else { break }
                (on, backward) = (other.edge, !other.isFrom)
                at = other.isFrom ? 0 : network.edges[on].geometry.length
                continue
            }
            // The stretch it runs into, and no farther than that goes.
            guard let stretch = network.drawn[on].first(where: { backward ? $0.start < at && at <= $0.end : $0.start <= at && at < $0.end }),
                  stretch.kind.structure == .surface else { break }
            let next = backward ? max(at - step, stretch.start) : min(at + step, stretch.end)
            let range = min(at, next)..<max(at, next), id = network.edges[on].edge.id
            // Dug from the tunnel at its other end already.
            if isLowered(id, at: (range.lowerBound + range.upperBound) / 2) {
                cutting.isCutOff = false
                break
            }
            lowered[id, default: []].append(range)
            let rail = Self.rail(network.edges[on].geometry.location(at: next).position, origin: origin)
            cutting.line.append(rail)
            walked += range.upperBound - range.lowerBound
            at = next
            if isOut(rail) {
                cutting.isCutOff = false
                break
            }
        }
        if cutting.line.count > 1 { cuttings.append(cutting) }
    }

    /// Draws the cuttings, the banks over shallow bores and the portals into
    /// `mesh`, whose first squares are ``terrain``'s, and cuts that open for them.
    mutating func draw(into mesh: inout Scene3DMesh, centerX: Float, centerZ: Float, reach: Float) {
        guard !network.edges.isEmpty else { return }
        var open = TrackPieces()
        for cutting in cuttings { open.add(cutting.line) }
        for cutting in cuttings { addCutting(cutting, beside: open, into: &mesh) }
        addBanks(into: &mesh, centerX: centerX, centerZ: centerZ, reach: reach)
        for portal in Layout.portals(openings) { addPortal(portal, open: open, into: &mesh) }
        cutGround(&mesh)
    }

    // MARK: The cuttings

    /// The level way across `line` at each point, to its right.
    private static func across(_ line: [Vec]) -> [Vec] {
        let ways = zip(line, line.dropFirst()).map { ($1 - $0).normalizedHorizontal }
        var last = ways.compactMap { $0 }.first ?? Vec(0, 0, -1)
        return line.indices.map { index in
            let before = index > 0 ? ways[index - 1] : nil, after = index < ways.count ? ways[index] : nil
            last = ((before ?? after ?? last) + (after ?? before ?? last)).normalizedHorizontal ?? last
            return last.horizontalRight
        }
    }

    private mutating func cut(_ corners: [Vec]) {
        rings.append(corners.map { SIMD2(Double($0.x), Double($0.z)) })
    }

    private mutating func addCutting(_ cutting: Cutting, beside open: TrackPieces, into mesh: inout Scene3DMesh) {
        let line = cutting.line, across = Self.across(line)
        let wall = Layout.boreHalfWidth, cutReach = wall + Self.cutBehind
        // Halfway to a track beside it, or its own wall.
        let beside = line.indices.map { open.beside(line[$0], across: across[$0], within: 2 * (wall + Self.wallThickness)) }
        func at(_ index: Int, _ u: Float, _ y: Float) -> Vec {
            let p = line[index] + across[index] * u
            return Vec(p.x, y, p.z)
        }
        func ground(_ index: Int, _ u: Float) -> Float {
            let p = line[index] + across[index] * u
            return terrain.height(x: p.x, z: p.z)
        }
        func floor(_ index: Int) -> Float { line[index].y - Self.floorDrop }
        /// A wall's top: over the ground behind it, or the floor where that is higher.
        func top(_ index: Int, _ side: Float) -> Float { max(ground(index, side * (wall + Self.wallThickness / 2)) + Self.coping, floor(index)) }
        for index in 1..<line.count {
            let ends = [index - 1, index]
            var reach: [Float: Float] = [:]
            for side: Float in [-1, 1] {
                let shared = ends.compactMap { side < 0 ? beside[$0].minus : beside[$0].plus }.max().map { $0 / 2 }
                let out = shared ?? cutReach
                reach[side] = out
                mesh.addFace([at(ends[0], 0, floor(ends[0])), at(ends[0], side * out, floor(ends[0])),
                              at(ends[1], side * out, floor(ends[1])), at(ends[1], 0, floor(ends[1]))],
                             facing: Vec(0, 1, 0), color: Scene3DPalette.pier, surface: .concrete)
                let tops = ends.map { top($0, side) }
                guard shared == nil, tops[0] > floor(ends[0]) + 0.05 || tops[1] > floor(ends[1]) + 0.05 else { continue }
                let inner = side * wall, outer = side * (wall + Self.wallThickness), inward = across[index] * -side
                mesh.addFace([at(ends[0], inner, floor(ends[0])), at(ends[1], inner, floor(ends[1])), at(ends[1], inner, tops[1]), at(ends[0], inner, tops[0])],
                             facing: inward, color: Scene3DPalette.concrete, surface: .concrete)
                mesh.addFace([at(ends[0], inner, tops[0]), at(ends[1], inner, tops[1]), at(ends[1], outer, tops[1]), at(ends[0], outer, tops[0])],
                             facing: Vec(0, 1, 0), color: Scene3DPalette.parapet, surface: .concrete)
                // Its back, down into the ground.
                mesh.addFace([at(ends[0], outer, tops[0]), at(ends[1], outer, tops[1]), at(ends[1], outer, tops[1] - 1), at(ends[0], outer, tops[0] - 1)],
                             facing: inward * -1, color: Scene3DPalette.concrete, surface: .concrete)
            }
            let left = -(reach[-1] ?? cutReach), right = reach[1] ?? cutReach
            // Where the ground lies under the floor there is nothing to cut.
            if ends.contains(where: { end in [left, 0, right].contains { ground(end, $0) > floor(end) - 0.05 } }) {
                cut([at(ends[0], left, 0), at(ends[1], left, 0), at(ends[1], right, 0), at(ends[0], right, 0)])
            }
        }
        // Cut off in the ground: a wall across its end, over the train.
        if cutting.isCutOff, let last = line.indices.last {
            let left = beside[last].minus.map { $0 / 2 } ?? cutReach, right = beside[last].plus.map { $0 / 2 } ?? cutReach
            let heights = [-left, right].map { max(ground(last, $0) + Self.coping, floor(last)) }
            mesh.addFace([at(last, -left, floor(last)), at(last, right, floor(last)), at(last, right, heights[1]), at(last, -left, heights[0])],
                         facing: line[last - 1] - line[last], color: Scene3DPalette.concrete, surface: .concrete)
        }
    }

    // MARK: The banks

    /// Where the ground does not cover a bore: a bank of earth over it, the
    /// ground in it cut away (iOS's `addBore`, decisions 359 and 672).
    private mutating func addBanks(into mesh: inout Scene3DMesh, centerX: Float, centerZ: Float, reach: Float) {
        let top = Layout.boreCrown + Layout.coverThickness, outer = Layout.boreHalfWidth + Layout.coverThickness
        var lines: [(points: [Vec], grounds: [Float], isBare: [Bool])] = []
        for (number, alignment) in network.edges.enumerated() where network.isNear(number, x: centerX, z: centerZ, reach: reach, origin: origin) {
            for stretch in network.drawn[number] where stretch.kind == .tunnel && stretch.end > stretch.start {
                let points = Layout.sample(alignment.geometry, from: stretch.start, to: stretch.end).map { Self.rail($0, origin: origin) }
                guard points.count > 1, points.contains(where: { abs($0.x - centerX) <= reach && abs($0.z - centerZ) <= reach }) else { continue }
                let grounds = points.map { terrain.height(x: $0.x, z: $0.z) }
                lines.append((points, grounds, (1..<points.count).map { index in
                    abs(points[index].x - centerX) <= reach && abs(points[index].z - centerZ) <= reach
                        && (points[index - 1].y + top > grounds[index - 1] || points[index].y + top > grounds[index])
                }))
            }
        }
        guard lines.contains(where: { $0.isBare.contains(true) }) else { return }
        var tunnels = TrackPieces()
        for line in lines { tunnels.add(line.points) }
        for (line, grounds, isBare) in lines where isBare.contains(true) {
            let across = Self.across(line)
            for index in 1..<line.count where isBare[index - 1] {
                let ends = [index - 1, index]
                // What runs closely over it covers it.
                if ends.contains(where: { tunnels.runsOver(line[$0]) }) { continue }
                func at(_ end: Int, _ u: Float, _ y: Float) -> Vec { line[end] + across[end] * u + Vec(0, y, 0) }
                let isCut = Layout.boreCutsGround(rails: (line[ends[0]].y, line[ends[1]].y), grounds: (grounds[ends[0]], grounds[ends[1]]))
                let tops = ends.map { isCut ? max(top, grounds[$0] - line[$0].y) : top }
                for side: Float in [-1, 1] {
                    let shared = ends.compactMap { end -> Float? in
                        let gaps = tunnels.beside(line[end], across: across[end], within: 2 * outer)
                        return side < 0 ? gaps.minus : gaps.plus
                    }.max().map { $0 / 2 }
                    let edge = side * (shared ?? outer)
                    mesh.addFace([at(ends[0], 0, tops[0]), at(ends[0], edge, tops[0]), at(ends[1], edge, tops[1]), at(ends[1], 0, tops[1])],
                                 facing: Vec(0, 1, 0), color: Scene3DPalette.embankment)
                    guard shared == nil else { continue }
                    // Its side falls 1 : 1 to a little under the ground.
                    let feet = ends.enumerated().map { number, end -> Vec in
                        let foot = max(min(grounds[end] - line[end].y - 0.3, tops[number]), -Layout.boreFloor - Layout.coverThickness)
                        return at(end, side * (outer + tops[number] - foot), foot)
                    }
                    mesh.addFace([at(ends[0], edge, tops[0]), feet[0], feet[1], at(ends[1], edge, tops[1])],
                                 facing: across[index] * side + Vec(0, 1, 0), color: Scene3DPalette.embankment)
                }
                if isCut { cut([at(ends[0], -outer, 0), at(ends[1], -outer, 0), at(ends[1], outer, 0), at(ends[0], outer, 0)]) }
            }
        }
    }

    // MARK: The portals

    /// A head wall with a band round the opening, and wings splaying out of it,
    /// all down into the ground (iOS's `addPortal`, decision 359).
    private func addPortal(_ portal: Layout.Portal, open: TrackPieces, into mesh: inout Scene3DMesh) {
        let t = portal.into, u = t.horizontalRight, start = portal.point
        func at(_ across: Float, _ y: Float, _ d: Float = 0) -> Vec { start + u * across + t * d + Vec(0, y, 0) }
        func ground(_ across: Float, _ d: Float = 0) -> Float {
            let p = at(across, 0, d)
            return terrain.height(x: p.x, z: p.z) - start.y
        }
        func foot(_ across: Float, _ d: Float = 0) -> Float {
            max(-Layout.portalDeepest, min(-Layout.boreFloor, ground(across, d) - Layout.portalEmbed))
        }
        let half = portal.halfWidth, spring = Layout.boreSpring, crown = Layout.boreCrown, thick = Layout.portalThickness
        let roofEdge = half - Layout.boreSlope, top = crown + Layout.portalOverRoof, out = t * -1
        let wall = Scene3DPalette.concrete, trim = Scene3DPalette.portal
        // Its shoulders stop short of a track in the open beside it (decision 1096).
        let edgeTrack = half - Layout.boreHalfWidth
        func shoulder(_ side: Float) -> (outer: Float, isFree: Bool) {
            let gaps = open.beside(at(side * edgeTrack, 0, -1), across: u, within: TrackPieces.reach)
            guard let gap = side < 0 ? gaps.minus : gaps.plus else { return (half + Layout.portalShoulder, true) }
            let room = gap - Layout.trackClearance - Layout.boreHalfWidth
            return (half + min(max(room, 0.1), Layout.portalShoulder), room > Layout.portalShoulder + Layout.portalSplay + Layout.wingThickness)
        }
        let shoulders: [Float: (outer: Float, isFree: Bool)] = [-1: shoulder(-1), 1: shoulder(1)]
        // The head wall's two faces: either side of the opening, and over it.
        for (d, facing) in [(Float(0), out), (thick, t)] {
            for side: Float in [-1, 1] {
                let outer = shoulders[side]!.outer
                mesh.addFace([at(side * outer, foot(side * outer), d), at(side * half, foot(side * half), d), at(side * half, spring, d), at(side * outer, spring, d)],
                             facing: facing, color: wall, surface: .concrete)
                mesh.addFace([at(side * outer, spring, d), at(side * half, spring, d), at(side * roofEdge, crown, d), at(side * roofEdge, top, d), at(side * outer, top, d)],
                             facing: facing, color: wall, surface: .concrete)
            }
            mesh.addFace([at(-roofEdge, crown, d), at(roofEdge, crown, d), at(roofEdge, top, d), at(-roofEdge, top, d)], facing: facing, color: wall, surface: .concrete)
        }
        for side: Float in [-1, 1] {
            let outer = shoulders[side]!.outer
            mesh.addFace([at(side * outer, foot(side * outer), 0), at(side * outer, foot(side * outer, thick), thick), at(side * outer, top, thick), at(side * outer, top, 0)],
                         facing: u * side, color: wall, surface: .concrete)
        }
        // A coping along its top.
        let low = top - 0.2, high = top + 0.2, near: Float = -0.18, far = thick + 0.18
        let left = -shoulders[-1]!.outer - 0.18, right = shoulders[1]!.outer + 0.18
        mesh.addFace([at(left, high, near), at(right, high, near), at(right, high, far), at(left, high, far)], facing: Vec(0, 1, 0), color: trim)
        mesh.addFace([at(left, low, near), at(right, low, near), at(right, low, far), at(left, low, far)], facing: Vec(0, -1, 0), color: trim)
        for (d, facing) in [(near, out), (far, t)] {
            mesh.addFace([at(left, low, d), at(right, low, d), at(right, high, d), at(left, high, d)], facing: facing, color: trim)
        }
        for (across, facing) in [(left, u * -1), (right, u)] {
            mesh.addFace([at(across, low, near), at(across, low, far), at(across, high, far), at(across, high, near)], facing: facing, color: trim)
        }
        // The band round the opening, a little proud of the wall.
        let floor = -Layout.boreFloor, ring = Layout.portalRing, proud = -Layout.portalRingProud
        let outline: [(Float, Float)] = [(-half, floor), (-half, spring), (-roofEdge, crown), (roofEdge, crown), (half, spring), (half, floor)]
        // Its slanted corners moved out so that every side is as wide.
        let slant = (Layout.boreCrown - Layout.boreSpring), run = Layout.boreSlope, long = (slant * slant + run * run).squareRoot()
        let atSpring = ring * (long - run) / slant, atCrown = ring * (long - slant) / run
        let band: [(Float, Float)] = [(-half - ring, floor), (-half - ring, spring + atSpring), (-roofEdge - atCrown, crown + ring),
                                      (roofEdge + atCrown, crown + ring), (half + ring, spring + atSpring), (half + ring, floor)]
        for index in 1..<outline.count {
            let (a, b, c, d) = (outline[index - 1], outline[index], band[index], band[index - 1])
            mesh.addFace([at(a.0, a.1, proud), at(b.0, b.1, proud), at(c.0, c.1, proud), at(d.0, d.1, proud)], facing: out, color: trim)
            mesh.addFace([at(d.0, d.1, proud), at(c.0, c.1, proud), at(c.0, c.1, 0), at(d.0, d.1, 0)],
                         facing: u * (c.0 + d.0) + Vec(0, c.1 + d.1 - spring * 2, 0), color: trim)
        }
        // The wings: out and down from the head wall's shoulders to 0.6 m over the rails.
        let wingTop = top - 0.22, tip: Float = 0.6, length = -Layout.portalWing
        for side: Float in [-1, 1] where shoulders[side]!.isFree {
            let outer = shoulders[side]!.outer, reach = outer + Layout.portalSplay, th = Layout.wingThickness * side
            let inner = [at(side * outer, foot(side * outer), 0), at(side * outer, wingTop, 0), at(side * reach, tip, length), at(side * reach, foot(side * reach, length), length)]
            let back = [at(side * outer + th, foot(side * outer + th), 0), at(side * outer + th, wingTop, 0),
                        at(side * reach + th, tip, length), at(side * reach + th, foot(side * reach + th, length), length)]
            mesh.addFace(inner, facing: u * -side, color: wall, surface: .concrete)
            mesh.addFace(back, facing: u * side, color: wall, surface: .concrete)
            mesh.addFace([inner[1], back[1], back[2], inner[2]], facing: Vec(0, 1, 0), color: trim)
            mesh.addFace([inner[2], back[2], back[3], inner[3]], facing: out, color: wall, surface: .concrete)
        }
        // In a cutting deeper than the head wall is high, the wall goes on up to the ground.
        let edge = half + Self.cutBehind, over = [-edge, 0, edge].map { max(ground($0) + Self.coping, top) }
        if over.contains(where: { $0 > top }) {
            mesh.addFace([at(-edge, top, 0), at(edge, top, 0), at(edge, over[2], 0), at(0, over[1], 0), at(-edge, over[0], 0)], facing: out, color: wall, surface: .concrete)
        }
        // The end of the bank over a shallow bore, past the head wall's shoulders (decision 672).
        let bankTop = crown + Layout.coverThickness, centre = ground(0)
        if centre < bankTop {
            let bankFoot = max(min(centre - 0.3, bankTop), floor - Layout.coverThickness)
            for side: Float in [-1, 1] {
                let outer = shoulders[side]!.outer, bankEdge = half + Layout.coverThickness, atShoulder = bankTop - max(outer - bankEdge, 0)
                guard atShoulder > bankFoot + 0.01 else { continue }
                mesh.addFace([at(side * outer, bankFoot), at(side * outer, atShoulder), at(side * (bankEdge + bankTop - bankFoot), bankFoot)],
                             facing: out, color: Scene3DPalette.embankment)
            }
        }
    }

    // MARK: The ground

    /// Takes what lies in the ``rings`` out of the ground's squares, `mesh`'s
    /// first. Their corners stay where they are (Android reads the ground's
    /// heights from them); the triangles left go last.
    private func cutGround(_ mesh: inout Scene3DMesh) {
        let count = terrain.count
        guard !rings.isEmpty, mesh.vertices.count >= count * count * 4, mesh.indices.count >= count * count * 6 else { return }
        var cuts: [Int: [Int]] = [:]
        for (number, ring) in rings.enumerated() {
            func place(_ value: Double, _ least: Float) -> Int { Int(((value - Double(least)) / Double(terrain.step)).rounded(.down)) }
            let columns = ring.map { place($0.x, terrain.minX) }, rows = ring.map { place($0.y, terrain.minZ) }
            let (low, high) = (max(columns.min()!, 0), min(columns.max()!, count - 1)), (first, last) = (max(rows.min()!, 0), min(rows.max()!, count - 1))
            guard low <= high, first <= last else { continue }
            for row in first...last { for column in low...high { cuts[row * count + column, default: []].append(number) } }
        }
        var gone = Set<Int>()
        for (square, numbers) in cuts.sorted(by: { $0.key < $1.key }) {
            for triangle in [square * 2, square * 2 + 1] {
                let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[triangle * 3 + $0])] }
                let whole = corners.map { SIMD2(Double($0.x), Double($0.z)) }
                var pieces = [whole]
                for number in numbers { pieces = pieces.flatMap { Scene3DPolygons.outside($0, of: rings[number]) } }
                if pieces == [whole] { continue }
                gone.insert(triangle)
                let size = Scene3DPolygons.cross(whole[0], whole[1], whole[2])
                // Decision 2512: a piece's corners face as the whole triangle does there.
                let ways = corners.map { corner -> Vec in
                    let way = decodeTangentNormal(tx: corner.tx, ty: corner.ty, tz: corner.tz, tw: corner.tw)
                    return Vec(way.nx, way.ny, way.nz)
                }
                for piece in pieces {
                    let first = UInt32(mesh.vertices.count)
                    for p in piece {
                        let b = Scene3DPolygons.cross(whole[0], p, whole[2]) / size, c = Scene3DPolygons.cross(whole[0], whole[1], p) / size
                        var vertex = corners[0]
                        vertex.x = Float(p.x)
                        vertex.y = corners[0].y + (corners[1].y - corners[0].y) * Float(b) + (corners[2].y - corners[0].y) * Float(c)
                        vertex.z = Float(p.y)
                        (vertex.u, vertex.v) = (vertex.x, vertex.z)
                        let way = ways[0] + (ways[1] - ways[0]) * Float(b) + (ways[2] - ways[0]) * Float(c)
                        (vertex.tx, vertex.ty, vertex.tz, vertex.tw) = encodeTangentQuaternion(nx: way.x, ny: way.y, nz: way.z)
                        mesh.vertices.append(vertex)
                    }
                    for next in 1..<UInt32(piece.count - 1) { mesh.indices += [first, first + next, first + next + 1] }
                }
            }
        }
        var kept: [UInt32] = []
        kept.reserveCapacity(mesh.indices.count)
        let ground = count * count * 2
        for triangle in 0..<ground where !gone.contains(triangle) { kept += mesh.indices[triangle * 3..<triangle * 3 + 3] }
        mesh.indices.replaceSubrange(0..<ground * 3, with: kept)
    }
}

/// Flat polygons that bulge everywhere, seen from above.
enum Scene3DPolygons {
    static func cross(_ o: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
    }

    static func area(_ ring: [SIMD2<Double>]) -> Double {
        ring.count < 3 ? 0 : (1..<ring.count - 1).reduce(0) { $0 + cross(ring[0], ring[$1], ring[$1 + 1]) } / 2
    }

    /// What of `polygon` lies outside `ring`, in pieces that go round as it does.
    static func outside(_ polygon: [SIMD2<Double>], of ring: [SIMD2<Double>]) -> [[SIMD2<Double>]] {
        let way: Double = area(ring) >= 0 ? 1 : -1
        var inside = polygon, pieces: [[SIMD2<Double>]] = []
        for index in ring.indices {
            let a = ring[index], b = ring[(index + 1) % ring.count], along = b - a, length = (along.x * along.x + along.y * along.y).squareRoot()
            guard length > 1e-6 else { continue }
            var kept: [SIMD2<Double>] = [], out: [SIMD2<Double>] = []
            for corner in inside.indices {
                let p = inside[corner], q = inside[(corner + 1) % inside.count]
                let from = cross(a, b, p) / length * way, to = cross(a, b, q) / length * way
                if from >= 0 { kept.append(p) }
                if from <= 0 { out.append(p) }
                if (from > 0 && to < 0) || (from < 0 && to > 0) {
                    let on = p + (q - p) * (from / (from - to))
                    kept.append(on)
                    out.append(on)
                }
            }
            if abs(area(out)) > 1e-4 { pieces.append(out) }
            inside = kept
            // Clear of the ring after all.
            if abs(area(inside)) <= 1e-4 { return [polygon] }
        }
        return pieces
    }
}

extension Scene3DMesh {
    /// The flat face through `corners`, seen from the side `facing` is on; its
    /// `u` runs along it and its `v` up it, in metres.
    mutating func addFace(_ corners: [QuadSceneVec3], facing: QuadSceneVec3, color: UInt32, surface: RGVertexSurface = .plain) {
        var normal = QuadSceneVec3(0, 0, 0)
        for index in 1..<corners.count - 1 { normal = normal + (corners[index] - corners[0]).cross(corners[index + 1] - corners[0]) }
        guard normal.length > 1e-5 else { return }
        let ring = normal.dot(facing) < 0 ? corners.reversed() : corners
        let unit = normal * ((normal.dot(facing) < 0 ? -1 : 1) / normal.length)
        let along = QuadSceneVec3(0, 1, 0).cross(unit).normalizedHorizontal ?? QuadSceneVec3(1, 0, 0)
        let up = unit.cross(along)
        let tangent = encodeTangentQuaternion(nx: unit.x, ny: unit.y, nz: unit.z)
        let first = UInt32(vertices.count)
        for corner in ring {
            vertices.append(RGVertex3D(x: corner.x, y: corner.y, z: corner.z, tx: tangent.tx, ty: tangent.ty, tz: tangent.tz, tw: tangent.tw, color: color,
                                       u: corner.dot(along), v: corner.dot(up), meta: RGVertex3D.packMeta(surface: surface)))
        }
        for next in 1..<UInt32(ring.count - 1) { indices += [first, first + next, first + next + 1] }
    }
}
