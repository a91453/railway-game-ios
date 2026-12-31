/// Decision 2495 (extracted from decision 1325's ``Map3DTrainDoors/sides(at:transform:guides:)``):
/// pure 3D geometry engine that resolves which side(s) of a stopped car face a
/// platform (`left`, `right`, both for Spanish-solution dual platforms, or
/// empty). Shared as the single source of truth for 3D door animation and
/// future cab door-side announcements, and mirrored 1:1 in Android's
/// `TrainDoorSideEngine.kt`.
///
/// Scene space: right-handed metres, `+x` east, `+y` up, `+z` south.
/// Car-local space on iOS (Metal, ``Map3DTrains/instance(of:index:from:to:stripe:lean:)``):
/// `+x` forward, `+y` left (transform column 1, indices 4..6), `+z` up.
public enum TrainDoorSideEngine {
    /// Maximum horizontal distance from the car's centre to a platform's rail
    /// centreline, in metres (strictly `< 2.5 m`).
    public static let maxHorizontalDistanceMetres: Float = 2.5
    /// Maximum vertical difference between the car's rail height and a
    /// platform's rail height, in metres (strictly `< 1.5 m`, excluding
    /// stacked storeys).
    public static let maxVerticalDifferenceMetres: Float = 1.5
    /// Minimum alignment `abs(across · left)` between the platform's
    /// transverse axis and the car's left vector (strictly `> 0.8`, i.e.
    /// within ~36.87° of parallel in either running direction).
    public static let minAcrossDotLeft: Float = 0.8
    /// Minimum lateral offset from the car centre to the platform edge, in
    /// metres (strictly `> 0.3 m`).
    public static let minLateralMetres: Float = 0.3
    /// Maximum lateral offset from the car centre to the platform edge, in
    /// metres (strictly `< 8.0 m`).
    public static let maxLateralMetres: Float = 8.0

    /// Pure geometry of one platform face: the track's rail-height centreline
    /// polyline in scene metres and the signed transverse offset (`> 0` to the
    /// right of `line`'s direction `across = (-dz, 0, dx) / |level|`, `< 0` to
    /// the left).
    public struct PlatformGuideGeometry: Equatable, Hashable, Sendable {
        public let line: [Map3DPoint]
        public let offset: Float

        public init(line: [Map3DPoint], offset: Float) {
            self.line = line
            self.offset = offset
        }
    }

    /// Extracts the car's world-space left vector from column 1 (`t[4..6]`) of
    /// an iOS Metal 4×4 column-major car transform (`Map3DTrains.instance`).
    /// Returns `nil` when `transform` has fewer than 7 elements or any
    /// component is non-finite.
    public static func leftVector(fromTransform transform: [Float]) -> Map3DPoint? {
        guard transform.count >= 7 else { return nil }
        let left = Map3DPoint(transform[4], transform[5], transform[6])
        guard left.x.isFinite, left.y.isFinite, left.z.isFinite else { return nil }
        return left
    }

    /// Computes the horizontal unit left vector of a level car running from
    /// `back` to `front` in scene metres (`+x` east, `+y` up, `+z` south),
    /// matching ``Map3DTrains/instance(of:index:from:to:stripe:lean:)``.
    public static func leftVector(from back: Map3DPoint, to front: Map3DPoint) -> Map3DPoint {
        let forward = (front - back).normalized ?? Map3DPoint(0, 0, -1)
        return Map3DPoint(forward.z, 0, -forward.x).normalized ?? Map3DPoint(-1, 0, 0)
    }

    /// Evaluates one platform guide's polyline and signed offset against a car
    /// at `base` whose world-space left axis is `left`.
    public static func guideSide(
        at base: Map3DPoint,
        left: Map3DPoint,
        line: [Map3DPoint],
        offset: Float
    ) -> Map3DTrainDoors.Sides? {
        guard base.x.isFinite, base.y.isFinite, base.z.isFinite,
              left.x.isFinite, left.y.isFinite, left.z.isFinite,
              offset.isFinite, line.count >= 2 else { return nil }
        // Project onto the closest stretch of this platform's track.
        // A platform across a parallel track or on another storey
        // must not open the doors on the far side.
        var best: Float = maxHorizontalDistanceMetres * maxHorizontalDistanceMetres
        var lateral: Float = 0
        for (a, b) in zip(line, line.dropFirst()) {
            guard a.x.isFinite, a.y.isFinite, a.z.isFinite,
                  b.x.isFinite, b.y.isFinite, b.z.isFinite else { continue }
            let span = b - a
            let level = Map3DPoint(span.x, 0, span.z)
            let squared = level.dot(level)
            guard squared > 0, squared.isFinite else { continue }
            let fraction = min(1, max(0, (base - a).dot(level) / squared))
            let delta = a + span * fraction - base
            let distance = delta.x * delta.x + delta.z * delta.z
            guard distance < best, abs(delta.y) < maxVerticalDifferenceMetres else { continue }
            let across = Map3DPoint(-span.z, 0, span.x) * (1 / squared.squareRoot())
            guard abs(across.dot(left)) > minAcrossDotLeft else { continue }
            best = distance
            lateral = (delta + across * offset).dot(left)
        }
        if abs(lateral) > minLateralMetres, abs(lateral) < maxLateralMetres {
            return lateral > 0 ? .left : .right
        }
        return nil
    }

    /// Resolves which door side(s) open for a car at `base` with world-space
    /// `left` vector against pure `PlatformGuideGeometry` entries.
    public static func sides(
        at base: Map3DPoint,
        left: Map3DPoint,
        guides: [PlatformGuideGeometry]
    ) -> Map3DTrainDoors.Sides {
        guard base.x.isFinite, base.y.isFinite, base.z.isFinite,
              left.x.isFinite, left.y.isFinite, left.z.isFinite else { return [] }
        var sides: Map3DTrainDoors.Sides = []
        for guide in guides {
            if let side = guideSide(at: base, left: left, line: guide.line, offset: guide.offset) {
                sides.insert(side)
            }
        }
        return sides
    }

    /// Resolves which door side(s) open for a car at `base` with iOS Metal 4×4
    /// column-major `transform` against pure `PlatformGuideGeometry` entries.
    public static func sides(
        at base: Map3DPoint,
        transform: [Float],
        guides: [PlatformGuideGeometry]
    ) -> Map3DTrainDoors.Sides {
        guard let left = leftVector(fromTransform: transform) else { return [] }
        return sides(at: base, left: left, guides: guides)
    }

    /// Resolves which door side(s) open for a car at `base` with iOS Metal 4×4
    /// column-major `transform` against scene `Map3DScene.PlatformGuide` entries
    /// (zero extra array allocation on the per-frame render path).
    static func sides(
        at base: Map3DPoint,
        transform: [Float],
        guides: [Map3DScene.PlatformGuide]
    ) -> Map3DTrainDoors.Sides {
        guard let left = leftVector(fromTransform: transform),
              base.x.isFinite, base.y.isFinite, base.z.isFinite else { return [] }
        var sides: Map3DTrainDoors.Sides = []
        for guide in guides {
            if let side = guideSide(at: base, left: left, line: guide.line, offset: guide.offset) {
                sides.insert(side)
            }
        }
        return sides
    }
}
