import GameCore

/// Decision 1325. All dimensions below are in car space (x along,
/// y left, z up), except the platform test, in scene metres (y up).
public enum Map3DTrainDoors {
    public struct Sides: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let left = Self(rawValue: 1)
        public static let right = Self(rawValue: 2)
    }

    public struct Stop: Equatable, Sendable {
        let station: StationID
        let arrival: GameTime
        let exchangeEnd: GameTime?
        let closing: GameTime?
        let now: GameTime
        let speed: GameSpeed
        let paused: Bool

        init?(train: Train, clock: GameClock) {
            guard case .waitingAtStop(let index, _) = train.execution,
                  train.timetable.indices.contains(index), let times = train.times else { return nil }
            self.init(station: train.timetable[index].station, times: times, clock: clock)
        }

        init(station: StationID, times: ServiceTimes, clock: GameClock) {
            self.station = station
            arrival = times.arrival
            exchangeEnd = times.exchangeEnd
            closing = times.closing
            now = clock.now
            speed = clock.runningSpeed
            paused = clock.isPaused
        }

        /// Smooth between world samples, never extrapolating past the next
        /// tick (at 1× TrainMotion reuses a sample for a whole second).
        func openAmount(elapsed: Double, moving: Bool, distance: Float, budget: Map3DMicroAnim.Budget) -> Float {
            guard !moving, speed.tenthsPerTick < GameSpeed.normal.tenthsPerTick,
                  budget.mode != .off, distance <= 220 * min(1, budget.reachScale) else { return 0 }
            let rate = Double(speed.tenthsPerTick)
            let extra = paused ? 0 : min(max(0, elapsed) * rate, max(1, rate * TrainMotion.tickSeconds))
            let seconds = Double(now.seconds - (closing ?? arrival).seconds) + extra
            let duration = closing == nil ? ServiceDwell.doorOpening : ServiceDwell.doorClosing
            let smooth = Map3DTrainTunnelLighting.smoothstep(0, Float(duration), Float(seconds))
            return closing == nil ? smooth : 1 - smooth
        }
    }

    static func sides(at base: Map3DPoint, transform t: [Float], guides: [Map3DScene.PlatformGuide]) -> Sides {
        let left = Map3DPoint(t[4], t[5], t[6])
        var sides: Sides = []
        for guide in guides {
            // Project onto the closest stretch of this platform's track.
            // A platform across a parallel track or on another storey
            // must not open the doors on the far side.
            var best: Float = 2.5 * 2.5
            var lateral: Float = 0
            for (a, b) in zip(guide.line, guide.line.dropFirst()) {
                let span = b - a
                let level = Map3DPoint(span.x, 0, span.z)
                let squared = level.dot(level)
                guard squared > 0 else { continue }
                let fraction = min(1, max(0, (base - a).dot(level) / squared))
                let delta = a + span * fraction - base
                let distance = delta.x * delta.x + delta.z * delta.z
                guard distance < best, abs(delta.y) < 1.5 else { continue }
                let across = Map3DPoint(-span.z, 0, span.x) * (1 / squared.squareRoot())
                guard abs(across.dot(left)) > 0.8 else { continue }
                best = distance
                lateral = (delta + across * guide.offset).dot(left)
            }
            if abs(lateral) > 0.3, abs(lateral) < 8 { sides.insert(lateral > 0 ? .left : .right) }
        }
        return sides
    }

    /// TrainSet bakes a half turn into tails and the rear half of
    /// asymmetric formations. This is independent of the instance pose.
    static let definitions: [String: [Map3DCarDoor]] = {
        typealias Door = Map3DCarDoor
        var table: [String: [Door]] = [:]
        func add(_ key: String, _ head: [Door], tail: [Door]? = nil, car: [Door]? = nil,
                 panto: [Door]? = nil, centre: [Door]? = nil, reverseCars: Bool = false, reversePanto: Bool = false) {
            func turned(_ doors: [Door]) -> [Door] {
                doors.map { door in
                    Door(x: -door.x.upperBound ... -door.x.lowerBound, z: door.z, crew: door.crew, side: -door.side,
                         top: door.top.reversed().map { SIMD2(-$0.x, $0.y) }, wall: door.wall, left: door.right, right: door.left)
                }
            }
            let prefix = "set-\(key)-"
            table[prefix + "head"] = head
            table[prefix + "tail"] = turned(tail ?? head)
            table[prefix + "car"] = car
            table[prefix + "panto"] = panto
            table[prefix + "centre"] = centre
            if reverseCars {
                table[prefix + "carBack"] = car.map(turned)
            }
            if reversePanto {
                table[prefix + "pantoBack"] = panto.map(turned)
            }
        }
        add(Map3DN700S.key, Map3DN700S.doors(.cab), car: Map3DN700S.doors(.middle),
            panto: Map3DN700S.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DN700ST.key, Map3DN700ST.doors(.cab), car: Map3DN700ST.doors(.middle),
            panto: Map3DN700ST.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushuN700.key, Map3DKyushuN700.doors(.cab), car: Map3DKyushuN700.doors(.middle))
        add(Map3DSeries700.key, Map3DSeries700.doors(.cab), tail: Map3DSeries700.doors(.tail),
            car: Map3DSeries700.doors(.middle), panto: Map3DSeries700.doors(.pantograph),
            centre: Map3DSeries700.doors(.green), reverseCars: true, reversePanto: true)
        add(Map3DTHSR700T.key, Map3DTHSR700T.doors(.cab), car: Map3DTHSR700T.doors(.middle),
            panto: Map3DTHSR700T.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushu800.key, Map3DKyushu800.doors(.cab), car: Map3DKyushu800.doors(.middle))
        add(Map3DKyushu787.key, Map3DKyushu787.doors(.cab), tail: Map3DKyushu787.doors(.cabPantograph),
            car: Map3DKyushu787.doors(.middle), panto: Map3DKyushu787.doors(.middlePantograph), reverseCars: true)
        add(Map3DKyushu815.key, Map3DKyushu815.doors(.motor), tail: Map3DKyushu815.doors(.trailer))
        add(Map3DKyushu883.key, Map3DKyushu883.doors(.cab), car: Map3DKyushu883.doors(.middle),
            panto: Map3DKyushu883.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushu885.key, Map3DKyushu885.doors(.cab), car: Map3DKyushu885.doors(.middle),
            panto: Map3DKyushu885.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushuKiha185.key, Map3DKyushuKiha185.doors())
        add(Map3DKyushuKiha200.key, Map3DKyushuKiha200.doors(.kiha200))
        for role in ["head", "single"] {
            table["set-\(Map3DKyushuKiha200.key220)-\(role)"] = Map3DKyushuKiha200.doors(.kiha220)
        }
        add(Map3DKeikyuNew1000.key, Map3DKeikyuNew1000.doors(cab: true), car: Map3DKeikyuNew1000.doors(cab: false))
        return table
    }()

    /// A single extra buffer per near model. Body, leaves and night
    /// panes are disjoint ranges; a closed side uses its original pose.
    public struct Rig: Sendable {
        public private(set) var mesh: Map3DModelPack.Model
        let body: Range<Int>
        let windows: Range<Int>
        let leaves: [Leaf]
        let backings: [Sides: Range<Int>]
        let slidesInside: Bool

        var withoutVertices: Self {
            var copy = self
            copy.mesh = mesh.withoutVertices
            return copy
        }

        /// Translate in the scaled car axes. Pocket doors first clear
        /// the skin, then slide behind it. Closing retraces the same path.
        public func draw(_ car: Map3DInstance, emit: (Range<Int>, Map3DPackedInstance) -> Void) {
            let base = car.packed
            emit(body, base)
            for (side, range) in backings where car.doorSides.contains(side) { emit(range, base) }
            var pane = base
            pane.stripeRGBA = car.doorLight
            if car.doorLight != 0 && !windows.isEmpty { emit(windows, pane) }
            let amount = car.doorOpening
            // Leave 2 cm between the recessed panel and the 6 cm backing.
            let lateral: Float = slidesInside
                ? -0.04 * Map3DTrainTunnelLighting.smoothstep(0, 0.025, amount)
                : 0.018
            let slide = slidesInside ? amount * Map3DTrainTunnelLighting.smoothstep(0.025, 0.1, amount) : amount
            for leaf in leaves {
                var pose = base
                if car.doorSides.contains(leaf.side) {
                    let dx = leaf.travel * slide
                    let dy = leaf.side == .left ? lateral : -lateral
                    pose.c3x += pose.c0x * dx + pose.c1x * dy
                    pose.c3y += pose.c0y * dx + pose.c1y * dy
                    pose.c3z += pose.c0z * dx + pose.c1z * dy
                }
                emit(leaf.vertices, pose)
                if car.doorLight != 0 && !leaf.windows.isEmpty {
                    pose.stripeRGBA = car.doorLight
                    emit(leaf.windows, pose)
                }
            }
        }
    }

    struct Leaf: Sendable {
        let side: Sides
        let travel: Float
        let vertices: Range<Int>
        let windows: Range<Int>
    }

    static func rig(_ model: Map3DModelPack.Model, doors: [Map3DCarDoor],
                    panes: [Map3DVertex], paneSources: [Int]) -> Rig? {
        let vertices = model.vertices
        var removed = Set<Int>()
        let paneIndex = Dictionary(uniqueKeysWithValues: zip(paneSources, stride(from: 0, to: panes.count, by: 3)))
        var panels: [(side: Sides, travel: Float, vertices: [Map3DVertex], windows: [Map3DVertex])] = []
        var backs: [Sides: [Map3DVertex]] = [:]
        // The 800's middle car has a 1.162 m rear opening, but the
        // single window and its panel slide together just like the front.
        let singleLeaf = model.name.hasPrefix("set-\(Map3DKyushu800.key)-")
        for door in doors where !door.crew {
            let width = door.x.upperBound - door.x.lowerBound
            let mid = (door.x.upperBound + door.x.lowerBound) / 2
            let double = !singleLeaf && width >= 1.15
            for sign: Float in [1, -1] where door.side == 0 || door.side == sign {
                let side: Sides = sign > 0 ? .left : .right
                let first = panels.count
                let travel = double ? width * 0.42 : (mid >= 0 ? -1 : 1) * min(width * 0.85, 0.72)
                panels.append((side, travel, [], []))
                if double { panels.append((side, -travel, [], [])) }
                let range = door.triangles(side: sign)
                guard range.upperBound <= model.triangleCount else { return nil }
                for triangle in range.isEmpty ? 0..<model.triangleCount : range {
                    let i = 3 * triangle
                    let corners = vertices[i..<i + 3]
                    if range.isEmpty && !(vertices[i].y * sign > 0 && corners.allSatisfy({ door.contains($0.position) })) { continue }
                    guard removed.insert(triangle).inserted else { return nil }
                    let pane = paneIndex[triangle].map { panes[$0..<$0 + 3] }
                    let centre = double ? mid : nil
                    partition(corners, at: centre) { leaf, part in
                        panels[first + leaf].vertices += part
                    }
                    if let pane {
                        partition(pane, at: centre) { leaf, part in
                            panels[first + leaf].windows += part
                        }
                    }
                }
                guard panels[first...].allSatisfy({ !$0.vertices.isEmpty }) else { return nil }
                let cut = panels[first...].flatMap(\.vertices)
                backs[side, default: []] += backing(cut, sign: sign)
            }
        }
        guard !panels.isEmpty else { return nil }
        var mesh: [Map3DVertex] = []
        mesh.reserveCapacity(vertices.count + panes.count)
        func append(_ part: [Map3DVertex]) -> Range<Int> {
            let start = mesh.count
            mesh += part
            return start..<mesh.count
        }
        for i in 0..<model.triangleCount where !removed.contains(i) { mesh += vertices[3 * i..<3 * i + 3] }
        let body = 0..<mesh.count
        let glassStart = mesh.count
        for (i, source) in paneSources.enumerated() where !removed.contains(source) {
            mesh += panes[3 * i..<3 * i + 3]
        }
        let windows = glassStart..<mesh.count
        let leaves = panels.map { panel in
            Leaf(side: panel.side, travel: panel.travel, vertices: append(panel.vertices), windows: append(panel.windows))
        }
        var backings: [Sides: Range<Int>] = [:]
        for side in [Sides.left, .right] {
            if let back = backs[side] { backings[side] = append(back) }
        }
        let buffer = Map3DModelPack.Model(name: model.name, vertices: mesh, minimum: model.minimum, maximum: model.maximum)
        // All supported high-speed families use the pocket-door animation.
        let highSpeed = [Map3DN700S.key, Map3DN700ST.key, Map3DKyushuN700.key,
                         Map3DSeries700.key, Map3DTHSR700T.key, Map3DKyushu800.key]
        let slidesInside = highSpeed.contains {
            model.name.hasPrefix("set-\($0)-")
        }
        return Rig(mesh: buffer, body: body, windows: windows, leaves: leaves, backings: backings, slidesInside: slidesInside)
    }

    /// Some wide doors can have triangles spanning
    /// the centre seam. Split only those in the derived mesh, otherwise
    /// the two leaves would have jagged edges through the window.
    private static func partition(_ triangle: ArraySlice<Map3DVertex>, at mid: Float?,
                                  emit: (Int, ArraySlice<Map3DVertex>) -> Void) {
        guard let mid else { return emit(0, triangle) }
        let i = triangle.startIndex
        let a = triangle[i], b = triangle[i + 1], c = triangle[i + 2]
        guard min(a.x, b.x, c.x) < mid, max(a.x, b.x, c.x) > mid else {
            return emit(a.x + b.x + c.x < 3 * mid ? 1 : 0, triangle)
        }
        var front: [Map3DVertex] = [], rear: [Map3DVertex] = []
        for (start, end) in [(a, b), (b, c), (c, a)] {
            if start.x >= mid { front.append(start) }
            if start.x <= mid { rear.append(start) }
            guard min(start.x, end.x) < mid, max(start.x, end.x) > mid else { continue }
            // Always interpolate from low to high so shared edges meet
            // exactly. Each triangle has one flat normal and material.
            let lo = start.x < end.x ? start : end, hi = start.x < end.x ? end : start
            let t = (mid - lo.x) / (hi.x - lo.x)
            var cut = lo
            cut.x = mid
            cut.y += (hi.y - lo.y) * t
            cut.z += (hi.z - lo.z) * t
            cut.u += (hi.u - lo.u) * t
            cut.v += (hi.v - lo.v) * t
            front.append(cut)
            rear.append(cut)
        }
        for (index, polygon) in [front, rear].enumerated() {
            emit(index, polygon[0..<3])
            if polygon.count == 4 { emit(index, [polygon[0], polygon[2], polygon[3]]) }
        }
    }

    /// Recess the plate behind the innermost vertex. Close the jambs
    /// along the actual cut, including curved walls and sloping tops.
    private static func backing(_ cut: [Map3DVertex], sign: Float) -> [Map3DVertex] {
        let y = (cut.map { $0.y * sign }.min()! - 0.06) * sign
        let x0 = cut.map(\.x).min()!, x1 = cut.map(\.x).max()!
        let z0 = cut.map(\.z).min()!, z1 = cut.map(\.z).max()!
        var result: [Map3DVertex] = []
        func quad(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint) {
            guard let normal = (b - a).cross(c - a).normalized else { return }
            for p in [a, b, c, a, c, d] { result.append(Map3DVertex(p, normal: normal, color: Map3DPalette.dark)) }
        }
        let start = sign > 0 ? x0 : x1, end = sign > 0 ? x1 : x0
        quad(.init(start, y, z0), .init(start, y, z1), .init(end, y, z1), .init(end, y, z0))
        struct Edge: Hashable { let a, b: Map3DPoint }
        var rim: Set<Edge> = []
        var ordered: [Edge] = []
        func add(_ a: Map3DPoint, _ b: Map3DPoint) {
            guard a != b, rim.remove(Edge(a: b, b: a)) == nil else { return }
            let edge = Edge(a: a, b: b)
            if rim.insert(edge).inserted { ordered.append(edge) }
        }
        for i in stride(from: 0, to: cut.count, by: 3) {
            for j in 0..<3 { add(cut[i + j].position, cut[i + (j + 1) % 3].position) }
        }

        // At a T-junction the 700T window has several short edges facing
        // one long edge of the panel. Match them in the side projection
        // before extruding, or fixed dark walls cut through the moving door.
        let unmatched = ordered.filter { rim.remove($0) != nil }
        ordered.removeAll(keepingCapacity: true)
        for edge in unmatched {
            let a = edge.a, b = edge.b
            let dx = b.x - a.x, dz = b.z - a.z
            let length2 = dx * dx + dz * dz
            guard length2 > 0 else { continue }
            var splits: [(Float, Map3DPoint)] = []
            for other in unmatched {
                let p = other.a
                let x = p.x - a.x, z = p.z - a.z
                let along = dx * x + dz * z
                guard along > 0, along < length2 else { continue }
                let cross = dx * z - dz * x
                if cross * cross <= 1e-12 * length2 { splits.append((along, p)) }
            }
            var start = a
            for (_, p) in splits.sorted(by: { $0.0 < $1.0 }) {
                add(start, p)
                start = p
            }
            add(start, b)
        }
        for edge in ordered where rim.remove(edge) != nil {
            let a = edge.a, b = edge.b
            quad(a, b, .init(b.x, y, b.z), .init(a.x, y, a.z))
        }
        return result
    }
}
