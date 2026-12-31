import Foundation

/// Decision 840: a small herd of the studio's reindeer (``Map3DReindeer``)
/// by the Santa Claus village's plaza on a real-world map that holds it
/// (``Map3DWinterLights/plazas``): two standing, two grazing and one
/// pulling a visitor's wooden sled, as the village's reindeer farm keeps
/// them all year. Where they stand is worked out once, as the scene is
/// built (``Map3DScene/Builder/addReindeerHerd(frame:)``); each frame
/// draws those the camera is near.
///
/// Decision 1954: the sled goes round a loop beside the herd at a trot and
/// the grazing ones wander a step at a time, by the player's clock; with
/// Reduce Motion all stand where they stood before.
public struct Map3DReindeerHerd: Equatable, Sendable {
    /// One reindeer: its model, where its feet are and the way its +x
    /// (its head) faces.
    public struct Placement: Equatable, Sendable {
        public let unit: Map3DReindeer.Unit
        public let point: Map3DPoint
        public let forward: Map3DPoint
        /// Decision 1954: the closed way it walks; `nil` for one that
        /// stands still.
        public let loop: Loop?

        public init(unit: Map3DReindeer.Unit, point: Map3DPoint, forward: Map3DPoint, loop: Loop? = nil) {
            self.unit = unit
            self.point = point
            self.forward = forward
            self.loop = loop
        }

        /// Where it is and the way it faces at `second` of the player's
        /// clock; where it stands with none (Reduce Motion).
        public func place(at second: Double?) -> (point: Map3DPoint, forward: Map3DPoint) {
            guard let second, let loop else { return (point, forward) }
            return loop.place(at: second)
        }
    }

    /// Decision 1954: a closed way over the ground, walked round and round
    /// at one speed.
    public struct Loop: Equatable, Sendable {
        /// The feet's places along it, in order; the last joins the first.
        public let points: [Map3DPoint]
        public let metresPerSecond: Double
        /// How far along it each point is, and then its whole length.
        private let along: [Double]

        /// `nil` for a way with no length.
        public init?(points: [Map3DPoint], metresPerSecond: Double) {
            guard points.count >= 3, metresPerSecond > 0 else { return nil }
            var along: [Double] = [0]
            for (index, point) in points.enumerated() {
                let next = points[(index + 1) % points.count]
                along.append(along[index] + Double(Map3DPoint(next.x - point.x, 0, next.z - point.z).length))
            }
            guard let length = along.last, length > 0.1 else { return nil }
            self.points = points
            self.metresPerSecond = metresPerSecond
            self.along = along
        }

        public var length: Double { along.last ?? 0 }

        /// Where it is at `second`, and the way it faces: turning evenly
        /// from one stretch's way to the next's.
        public func place(at second: Double) -> (point: Map3DPoint, forward: Map3DPoint) {
            guard second.isFinite else { return (points[0], way(from: 0)) }
            var gone = (second * metresPerSecond).truncatingRemainder(dividingBy: length)
            if gone < 0 { gone += length }
            let index = min(max((along.firstIndex { $0 > gone } ?? along.count - 1) - 1, 0), points.count - 1)
            let span = along[index + 1] - along[index]
            let share = span > 0 ? Float((gone - along[index]) / span) : 0
            let from = points[index], to = points[(index + 1) % points.count]
            // At a point it faces between its two stretches.
            let before = way(from: index + points.count - 1) + way(from: index), after = way(from: index) + way(from: index + 1)
            let first = before.normalized ?? way(from: index), last = after.normalized ?? way(from: index)
            return (from + (to - from) * share, (first * (1 - share) + last * share).normalized ?? way(from: index))
        }

        private func way(from index: Int) -> Map3DPoint {
            let a = points[index % points.count], b = points[(index + 1) % points.count]
            return Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized ?? Map3DPoint(1, 0, 0)
        }
    }

    public let placements: [Placement]

    public init(placements: [Placement]) {
        self.placements = placements
    }

    public var isEmpty: Bool { placements.isEmpty }

    /// The ground reindeer's models, near and far, after Taiwan's cars and
    /// before the route bus.
    static let units: [Map3DReindeer.Unit] = [.standing, .grazing, .sledRide]
    static var drawn: [Map3DModelPack.Model] {
        units.flatMap { unit in [false, true].compactMap { Map3DReindeer.model(unit, far: $0) } }
    }

    /// The herd, from its middle: which model, metres east (x) and south
    /// (z), and the way it faces, degrees from east towards south. Spread
    /// a few metres apart, no two facing the same way, the sled at the
    /// edge with room before it.
    static let members: [(unit: Map3DReindeer.Unit, x: Float, z: Float, heading: Float)] = [
        (.standing, 0, 0, 20),
        (.grazing, 3.4, 2.0, 200),
        (.standing, -2.8, 2.6, 290),
        (.grazing, -1.4, -3.2, 110),
        (.sledRide, 4.0, -4.5, 160),
    ]
    /// How far round its middle the herd reaches, metres: the sled and its
    /// reindeer, 4.5 m long, at the edge.
    static let foot: Float = 8
    /// How far from the plaza's middle its middle may be, metres: clear of
    /// the plaza's 18 m tree's planter (5.3 m at its biggest) and its
    /// visitors, out to where the plaza ends.
    static let nearest: Float = 16
    static let farthest: Float = 56
    static let step: Float = 8

    // MARK: Decision 1954: walking

    /// The sled at a trot and a grazing reindeer's wandering, m/s.
    static let trot = 2.5
    static let wander = 0.12
    /// A grazing reindeer wanders round a circle this wide across its
    /// middle, metres.
    static let wanderRadius: Float = 0.8
    /// The sled's loops, the first that has room: half its length and half
    /// its width, metres, its middle this far from the herd's.
    static let loops: [(long: Float, wide: Float)] = [(9, 6.5), (7.5, 5.5), (6.5, 5)]
    static let loopsAway: [Float] = [12, 15, 18, 22]
    static let loopPoints = 40
    /// The room each of the loop's points needs round it for the sled and
    /// its reindeer, half as wide and half as long, metres.
    static let sledRoom: (across: Float, along: Float) = (1.4, 2.6)
    /// How far the loop keeps from the others of the herd, the plaza's
    /// middle and its tree, metres; and the most its ground rises.
    static let loopFromHerd: Float = 4
    static let loopFromPlaza: Float = 10
    static let loopRise: Float = 1.5

    /// How near the camera they are drawn near and at all: a coach stop's
    /// reaches (``Map3DCoaches``), as the plaza's tree.
    public static let nearReach: Float = Map3DCoaches.stopNearReach
    public static let farReach: Float = Map3DCoaches.stopFarReach

    /// Adds the reindeer seen from `eye` to `frame` (``Map3DCoaches``'s
    /// reach for the far models: `reach`), all year; nothing when the pack
    /// lacks their models. Where they are at `second` of the player's clock;
    /// where they stand with `nil` (Reduce Motion).
    public func add(to frame: inout Map3DTrains.Frame, pack: Map3DModelPack, eye: Map3DPoint, reach: Float = 1, second: Double? = nil) {
        guard !isEmpty else { return }
        var index: [String: Int] = [:]
        for unit in Self.units {
            for far in [false, true] {
                let name = unit.rawValue + (far ? "-far" : "")
                guard let found = pack.index(of: name) else { return }
                index[name] = found
            }
        }
        for placement in placements {
            let (point, forward) = placement.place(at: second)
            let away = (point - eye).length
            guard away < Self.farReach else { continue }
            let far = away >= Self.nearReach * reach
            let name = placement.unit.rawValue + (far ? "-far" : "")
            frame.instances.append(.prop(index[name]!, at: point, forward: forward, scale: 1, tint: 0xFFFFFF))
        }
    }
}

extension Map3DScene.Builder {
    /// Decision 976: the reindeer, kept while the scene is built
    /// (``LayerStates/reindeer``).
    struct ReindeerState {
        /// Decision 840: the Santa Claus village's reindeer laid.
        var reindeerHerd: [Map3DReindeerHerd.Placement] = []
    }

    /// Decision 840: where the Santa Claus village's reindeer stand
    /// (``reindeerHerd``): on a real-world map that holds its plaza, the
    /// nearest spot to the plaza's middle, ``Map3DReindeerHerd/nearest`` to
    /// ``Map3DReindeerHerd/farthest`` from it, with no road, track, station
    /// building or landmark under the herd, the plaza's tree clear of it and,
    /// if there is such a spot, room for the sled's loop beside it (decision
    /// 2147). None anywhere else. After the winter decorations, so the herd
    /// keeps off the plaza's tree.
    mutating func addReindeerHerd(frame: RealWorldFrame?) {
        typealias Herd = Map3DReindeerHerd
        guard let frame, let plaza = Map3DWinterLights.plazas.first(where: { $0.name == "santa-claus-village" }) else { return }
        let place = frame.worldPosition(latitude: plaza.latitude, longitude: plaza.longitude)
        guard contains(x: place.x, y: place.y) else { return }
        let middle = point(x: place.x, y: place.y, height: 0)
        let trees = state.winter.winterDecor.filter { $0.decor != .lightString }.map(\.point)
        func hasRoom(_ spot: Map3DPoint) -> Bool {
            let corners: [(Float, Float)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
            let footprint = corners.map { spot + Map3DPoint($0.0 * Herd.foot, 0, $0.1 * Herd.foot) }
            return !underLandmark(spot) && isClear(footprint, facing: Map3DPoint(1, 0, 0))
                && isClearOfBuildings(spot, radius: Herd.foot)
                && trees.allSatisfy { Map3DPoint($0.x - spot.x, 0, $0.z - spot.z).length >= Herd.nearest }
        }
        // Decision 2147: where the sled has room to go round too, if anywhere.
        guard let spot = Self.herdSpot(round: middle, isClear: { hasRoom($0) && sledLoop(beside: $0, plaza: middle) != nil })
            ?? Self.herdSpot(round: middle, isClear: hasRoom) else { return }
        for member in Herd.members {
            let at = spot + Map3DPoint(member.x, 0, member.z)
            let angle = member.heading * Float.pi / 180
            let forward = Map3DPoint(cosf(angle), 0, sinf(angle))
            let loop: Herd.Loop? = switch member.unit {
            case .sledRide: sledLoop(beside: spot, plaza: middle)
            case .grazing: wanderLoop(from: at, facing: forward, awayFrom: spot)
            default: nil
            }
            state.reindeer.reindeerHerd.append(.init(unit: member.unit, point: Map3DPoint(at.x, drawnGround(x: at.x, z: at.z), at.z),
                                                     forward: forward, loop: loop))
        }
    }

    /// Decision 1954: the closed loop the sled goes round beside the herd at
    /// `spot`: an ellipse, the first of ``Map3DReindeerHerd/loops`` with no
    /// road, track, platform, building or landmark under it or beside it,
    /// clear of the herd, `plaza`'s middle and its tree, on ground nearly
    /// level; the side away from the plaza first. `nil` when none is: the
    /// sled then stands where it stood.
    private mutating func sledLoop(beside spot: Map3DPoint, plaza: Map3DPoint) -> Map3DReindeerHerd.Loop? {
        typealias Herd = Map3DReindeerHerd
        let herd = Herd.members.filter { $0.unit != .sledRide }.map { spot + Map3DPoint($0.x, 0, $0.z) }
        let trees = state.winter.winterDecor.filter { $0.decor != .lightString }.map(\.point)
        let away = atan2f(spot.z - plaza.z, spot.x - plaza.x)
        func apart(_ a: Map3DPoint, _ b: Map3DPoint) -> Float { Map3DPoint(a.x - b.x, 0, a.z - b.z).length }
        for size in Herd.loops {
            for distance in Herd.loopsAway {
                for way in [0, 1, -1, 2, -2, 3, -3, 4] {
                    let toward = away + Float(way) * .pi / 4
                    let centre = spot + Map3DPoint(cosf(toward) * distance, 0, sinf(toward) * distance)
                    // Lying across the way from the herd, then along it.
                    for turn in [toward + .pi / 2, toward] {
                        let long = Map3DPoint(cosf(turn), 0, sinf(turn)), wide = Map3DPoint(-long.z, 0, long.x)
                        let points = (0..<Herd.loopPoints).map { index -> Map3DPoint in
                            let angle = Float(index) / Float(Herd.loopPoints) * 2 * .pi
                            return centre + long * (cosf(angle) * size.long) + wide * (sinf(angle) * size.wide)
                        }
                        guard points.allSatisfy({ point in
                            apart(point, plaza) >= Herd.loopFromPlaza && trees.allSatisfy { apart(point, $0) >= Herd.loopFromPlaza }
                                && herd.allSatisfy { apart(point, $0) >= Herd.loopFromHerd }
                        }), points.indices.allSatisfy({ index in
                            let next = points[(index + 1) % points.count], last = points[(index + points.count - 1) % points.count]
                            return hasSledRoom(at: points[index], facing: (next - last).normalized ?? long)
                        }) else { continue }
                        let laid = points.map { Map3DPoint($0.x, drawnGround(x: $0.x, z: $0.z), $0.z) }
                        let heights = laid.map(\.y)
                        guard let low = heights.min(), let high = heights.max(), high - low <= Herd.loopRise else { continue }
                        return Herd.Loop(points: laid, metresPerSecond: Herd.trot)
                    }
                }
            }
        }
        return nil
    }

    /// Whether the sled and its reindeer have room at `point`: no road,
    /// track or platform by them, on no landmark, and in no station
    /// building, shop or surveyed building.
    func hasSledRoom(at point: Map3DPoint, facing: Map3DPoint) -> Bool {
        let room = Map3DReindeerHerd.sledRoom
        let side = facing.cross(.up)
        let back = point - facing * room.along, front = point + facing * room.along
        let footprint = [back - side * room.across, back + side * room.across, front + side * room.across, front - side * room.across]
        return !underLandmark(point) && footprint.allSatisfy { !underLandmark($0) }
            && isClearOfBuildings(point, radius: room.along)
            && !state.roadBed.buildingGuard.contains(.init(x: Double(point.x), z: Double(point.z)), margin: Double(room.along))
            && isClear(footprint, facing: facing)
    }

    /// Decision 1954: the small circle a grazing reindeer wanders round
    /// from `place`, bending away from the herd's middle.
    private mutating func wanderLoop(from place: Map3DPoint, facing: Map3DPoint, awayFrom middle: Map3DPoint) -> Map3DReindeerHerd.Loop? {
        typealias Herd = Map3DReindeerHerd
        let right = facing.cross(.up)
        let side: Float = (place - middle).dot(right) >= 0 ? 1 : -1
        let centre = place + right * (side * Herd.wanderRadius)
        let points = (0..<16).map { index -> Map3DPoint in
            let angle = Float(index) / 16 * 2 * .pi
            let at = centre - right * (side * cosf(angle) * Herd.wanderRadius) + facing * (sinf(angle) * Herd.wanderRadius)
            return Map3DPoint(at.x, drawnGround(x: at.x, z: at.z), at.z)
        }
        return Herd.Loop(points: points, metresPerSecond: Herd.wander)
    }

    /// Decision 840: the spot nearest `middle` that `isClear` says is
    /// clear, by rings ``Map3DReindeerHerd/step`` apart from
    /// ``Map3DReindeerHerd/nearest`` out to ``Map3DReindeerHerd/farthest``,
    /// eight ways round each, south first;
    /// `nil` when none is.
    static func herdSpot(round middle: Map3DPoint, isClear: (Map3DPoint) -> Bool) -> Map3DPoint? {
        typealias Herd = Map3DReindeerHerd
        var radius = Herd.nearest
        while radius <= Herd.farthest {
            for way in 0..<8 {
                let angle = Float.pi / 2 + Float(way) * Float.pi / 4
                let spot = middle + Map3DPoint(cosf(angle) * radius, 0, sinf(angle) * radius)
                if isClear(spot) { return spot }
            }
            radius += Herd.step
        }
        return nil
    }
}
