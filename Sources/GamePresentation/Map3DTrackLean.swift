import Foundation
import GameCore

// Decision 2349: curved track leans on the 3D map as real track does, and
// the trains on it with it. How far is ``Map3DTrackCantField``'s, which the
// rails and the cars both ask; here is how a track's ribbons and a car's box
// are stood on it. Level track is drawn by the code it always was.

/// How a ribbon laid along leaning track (``Map3DMesh/addRibbon(along:width:offset:lift:depth:top:side:topPaint:sidePaint:widths:offsets:drops:beat:lean:)``)
/// stands.
struct Map3DRibbonLean: Sendable {
    enum Foot: Sendable {
        /// Turned whole with the track: a rail, a third rail.
        case turned
        /// Its top turned with the track, its sides down to where they stood
        /// on the level: a slab, a strip of ballast on a deck.
        case standing
        /// Its inner edge left where it was and its outer edge raised as far
        /// as the track's, its sides down to where they stood: a bed, which
        /// so never dips under the bank or the deck it lies on.
        case hinged
    }

    /// How the track stands at each point of the line.
    let poses: [Map3DTrackCant.Pose]
    /// How far along the line each point is, metres: the line's own points
    /// as far, to the bit, as with none put in between.
    let metres: [Float]
    var foot: Foot = .turned

    func standing(_ foot: Foot) -> Map3DRibbonLean { Map3DRibbonLean(poses: poses, metres: metres, foot: foot) }

    /// The runs of points whose pieces lean, at one end at least.
    var leaningRuns: [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        for index in poses.indices.dropFirst() where poses[index - 1].rollRadians != 0 || poses[index].rollRadians != 0 {
            if let last = runs.last, last.upperBound == index - 1 {
                runs[runs.count - 1] = last.lowerBound...index
            } else {
                runs.append(index - 1...index)
            }
        }
        return runs
    }

    /// The same over the points of `run` alone.
    func over(_ run: ClosedRange<Int>) -> Map3DRibbonLean { Map3DRibbonLean(poses: Array(poses[run]), metres: Array(metres[run]), foot: foot) }

    /// A ribbon's corners at `index`, out to the right of the line and over
    /// it: the left and right of its top, then of its foot.
    func corners(at index: Int, from low: Float, to high: Float, lift: Float, depth: Float) -> [Map3DTrackCant.CrossSection] {
        let pose = poses[index]
        let level = [(low, lift), (high, lift), (low, lift - depth), (high, lift - depth)].map {
            Map3DTrackCant.CrossSection(lateral: Double($0.0), height: Double($0.1))
        }
        switch foot {
        case .turned: return level.map(pose.placing)
        case .standing: return level[..<2].map(pose.placing) + level[2...]
        case .hinged:
            return level[..<2].map { Map3DTrackCant.CrossSection(lateral: $0.lateral, height: $0.height + pose.bedRise(at: $0.lateral, from: Double(low), to: Double(high))) }
                + level[2...]
        }
    }
}

extension Map3DTrackCant.Pose {
    /// How far a bed from `low` to `high` across the track rises at
    /// `lateral`: nothing at its inner edge, as the track at its outer one.
    func bedRise(at lateral: Double, from low: Double, to high: Double) -> Double {
        guard rollRadians != 0, high > low else { return 0 }
        let inner = rollRadians > 0 ? low : high, outer = rollRadians > 0 ? high : low
        let rise = placing(Map3DTrackCant.CrossSection(lateral: outer, height: 0)).height
        return rise * min(max((lateral - inner) / (outer - inner), 0), 1)
    }
}

/// A drawn line where its track leans: its points, those put in between the
/// ramps' bends among them, and how the track stands at each.
struct Map3DLeaningLine: Sendable {
    let points: [Map3DPoint]
    let lean: Map3DRibbonLean
    /// The cant at each point, mm, and what it is measured over.
    let cants: [Double]
    let profile: Map3DTrackCant.CantProfile

    /// How the track stands `distance` metres along it.
    func pose(at distance: Float) -> Map3DTrackCant.Pose {
        var reached: Float = 0
        for index in 1..<points.count {
            let length = (points[index] - points[index - 1]).length
            if length > 0, reached + length >= distance {
                let share = Double(max(0, distance - reached) / length)
                return Map3DTrackCantField.Lean(signedCantMm: cants[index - 1] + (cants[index] - cants[index - 1]) * share, profile: profile).pose
            }
            reached += length
        }
        return lean.poses[lean.poses.count - 1]
    }
}

/// The cant of a scene's own track, asked by its places.
struct Map3DSceneCant: Sendable {
    var field = Map3DTrackCantField()
    var originX: Double = 0
    var originY: Double = 0

    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    private func world(_ point: Map3DPoint) -> (x: Double, y: Double, z: Double) {
        (originX + Double(point.x) * Self.metre, originY + Double(point.z) * Self.metre, Double(point.y - Map3DScene.railLift) * Self.metre)
    }

    /// How the track at `point` (at its rails' height) stands, looking along
    /// `way`; `nil` where it is level.
    func pose(at point: Map3DPoint, along way: Map3DPoint) -> Map3DTrackCant.Pose? {
        guard !field.isLevel else { return nil }
        let at = world(point)
        return field.lean(x: at.x, y: at.y, z: at.z, dx: Double(way.x), dy: Double(way.z))?.pose
    }

    /// `line` (the rails' middle) where its track leans; `nil` where all of
    /// it is level.
    func leaning(_ line: [Map3DPoint], tolerance: Double = Map3DTrackCantField.toleranceMm) -> Map3DLeaningLine? {
        guard !field.isLevel, let found = field.leaning(along: line.map(world), tolerance: tolerance) else { return nil }
        var travelled: [Float] = [0]
        for index in 1..<line.count {
            let step = line[index] - line[index - 1]
            travelled.append(travelled[index - 1] + Map3DPoint(step.x, 0, step.z).length)
        }
        let metres = found.places.map { place -> Float in
            place.share == 0 ? travelled[place.piece] : place.share == 1 ? travelled[place.piece + 1]
                : travelled[place.piece] + (travelled[place.piece + 1] - travelled[place.piece]) * Float(place.share)
        }
        let points = found.places.map { place -> Map3DPoint in
            // Its own points as they are, to the bit.
            if place.share == 0 { return line[place.piece] }
            if place.share == 1 { return line[place.piece + 1] }
            return line[place.piece] + (line[place.piece + 1] - line[place.piece]) * Float(place.share)
        }
        return Map3DLeaningLine(points: points, lean: Map3DRibbonLean(poses: found.poses, metres: metres), cants: found.cants, profile: found.profile)
    }
}

extension Map3DTrackCantField {
    /// The last few worlds' fields: a scene, the blocks streamed in beyond
    /// it and what tells which of its chunks to build again all ask for the
    /// same, and each line's journey is driven to work one out.
    private final class Kept: @unchecked Sendable {
        private let lock = NSLock()
        private var fields: [(key: Int, field: Map3DTrackCantField)] = []

        func field(of world: GameWorld) -> Map3DTrackCantField {
            var hasher = Hasher()
            hasher.combine(world.network)
            hasher.combine(world.geoAnchor)
            hasher.combine(Map3DTrackCantSignature(world: world))
            let key = hasher.finalize()
            lock.lock()
            if let kept = fields.first(where: { $0.key == key }) {
                lock.unlock()
                return kept.field
            }
            lock.unlock()
            let made = Map3DTrackCantField(world: world)
            lock.lock()
            defer { lock.unlock() }
            if !fields.contains(where: { $0.key == key }) { fields.append((key, made)) }
            if fields.count > 3 { fields.removeFirst() }
            return made
        }
    }

    private static let kept = Kept()

    /// The cant of `world`'s track, worked out once while its track and
    /// lines stay the same.
    static func of(_ world: GameWorld) -> Map3DTrackCantField { kept.field(of: world) }
}

extension Map3DMesh {
    /// The vertices from `start` on, laid for a car standing level on `base`
    /// and facing `forward`, stood as the track under it stands.
    mutating func lean(from start: Int, about base: Map3DPoint, facing forward: Map3DPoint, _ pose: Map3DTrackCant.Pose) {
        guard let along = forward.normalized, let left = Map3DPoint(along.z, 0, -along.x).normalized else { return }
        let up = along.cross(left)
        func turned(_ v: Map3DPoint, _ place: (Map3DTrackCant.CrossSection) -> Map3DTrackCant.CrossSection) -> Map3DPoint {
            let to = place(Map3DTrackCant.CrossSection(lateral: -Double(v.dot(left)), height: Double(v.dot(up))))
            return along * v.dot(along) - left * Float(to.lateral) + up * Float(to.height)
        }
        restyleVertices(from: start) { vertex in
            let at = base + turned(vertex.position - base, pose.placing)
            let normal = turned(Map3DPoint(vertex.nx, vertex.ny, vertex.nz)) {
                Map3DTrackCant.CrossSection(lateral: $0.lateral * pose.up.height + $0.height * pose.up.lateral,
                                            height: $0.height * pose.up.height - $0.lateral * pose.up.lateral)
            }
            (vertex.x, vertex.y, vertex.z) = (at.x, at.y, at.z)
            (vertex.nx, vertex.ny, vertex.nz) = (normal.x, normal.y, normal.z)
        }
    }

    /// The shadow's vertices from `start` on, laid on a level bed under a car
    /// on `base`, laid on the bed as it leans.
    mutating func leanShadow(from start: Int, about base: Map3DPoint, facing forward: Map3DPoint, _ pose: Map3DTrackCant.Pose) {
        guard let right = Map3DPoint(-forward.z, 0, forward.x).normalized else { return }
        let half = Double(Map3DScene.Builder.bedTop) / 2
        restyleVertices(from: start) { vertex in
            vertex.y += Float(pose.bedRise(at: Double((vertex.position - base).dot(right)), from: -half, to: half))
        }
    }
}
