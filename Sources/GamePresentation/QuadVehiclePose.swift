import GameCore

// QUAD-TRACK-PHASE2B-D5-VEHICLE-POSE (decision 1355): shared per-car 3D
// vehicle pose evaluator for four-track lines, written in pure Swift with
// GameCore as its only dependency (no Foundation, UIKit or Metal) so iOS
// Metal and future Android Filament read the exact same per-car geometry.
//
// Placed alongside ``Map3DTrackLayout`` (decision 1334) in `GamePresentation`
// while `Package.swift` stays unchanged; ready to move verbatim into a
// dedicated `Map3DTrackLayout` target when Android sharing extracts it.
//
// Design invariants:
// - Acquired trains travel on their own actual traversed `TrackGeometry`
//   edges (`bodyPath` / `covered` / `ahead` / `behind`); additional lateral
//   offset is strictly 0.
// - Each car's front and back endpoints (or bogie centres) are sampled
//   independently by chainage along the train's spine; orientation comes from
//   the chord vector between the two sampled points and the car centre is
//   their exact midpoint.
// - Height is read strictly at each sample's chainage on the same train's
//   spine (never by global nearest-XY search across unrelated segments),
//   preventing vertical deck jumps where tracks cross at the same plan XY.
// - Reversing travel direction walks the same physical track coordinates in
//   opposite order without flipping lateral side.
// - Background / preview / bought ownership resolves to a single active source
//   per real line ID per frame so acquisition handoff never ghosts two trains.

/// Decision 1355: pure per-car 3D pose evaluator shared across platforms.
public enum QuadVehiclePose {
    /// A 3D point in world units (`x` east, `y` south, `z` up; 64 units = 1 m).
    public struct Point3D: Hashable, Sendable {
        public let x: Double
        public let y: Double
        public let z: Double

        public init(x: Double, y: Double, z: Double) {
            self.x = x
            self.y = y
            self.z = z
        }

        public init(_ coordinate: WorldCoordinate) {
            self.init(x: Double(coordinate.x), y: Double(coordinate.y), z: Double(coordinate.z))
        }

        /// Horizontal plan distance in world units, matching ``TrackGeometry``.
        public func horizontalDistance(to other: Point3D) -> Double {
            let dx = other.x - x
            let dy = other.y - y
            return (dx * dx + dy * dy).squareRoot()
        }

        /// Full 3D Euclidean distance in world units.
        public func distance3D(to other: Point3D) -> Double {
            let dx = other.x - x
            let dy = other.y - y
            let dz = other.z - z
            return (dx * dx + dy * dy + dz * dz).squareRoot()
        }

        /// Linear interpolation from `self` (`t = 0`) to `other` (`t = 1`).
        public func interpolated(to other: Point3D, t: Double) -> Point3D {
            Point3D(
                x: x + (other.x - x) * t,
                y: y + (other.y - y) * t,
                z: z + (other.z - z) * t
            )
        }

        /// Exact midpoint between `self` and `other`.
        public func midpoint(to other: Point3D) -> Point3D {
            Point3D(
                x: (x + other.x) * 0.5,
                y: (y + other.y) * 0.5,
                z: (z + other.z) * 0.5
            )
        }
    }

    /// A 3D point converted to scene metres (`x` east, `y` up, `z` south),
    /// matching ``Map3DScene/point(worldX:worldY:height:)`` plus a single
    /// `railLiftMetres` application.
    public struct ScenePoint: Hashable, Sendable {
        public let x: Float
        public let y: Float
        public let z: Float

        public init(x: Float, y: Float, z: Float) {
            self.x = x
            self.y = y
            self.z = z
        }

        /// Converts a world-unit point in Double before casting to Float,
        /// keeping world elevation and rail-top lift cleanly separated.
        public static func from(
            world point: Point3D,
            originX: Double,
            originY: Double,
            railLiftMetres: Double = 0
        ) -> ScenePoint {
            let metre = Double(WorldCoordinate.unitsPerMetre)
            return ScenePoint(
                x: Float((point.x - originX) / metre),
                y: Float(point.z / metre + railLiftMetres),
                z: Float((point.y - originY) / metre)
            )
        }
    }

    /// One sampled point along a ``Path`` at a known chainage.
    public struct Sample: Hashable, Sendable {
        public let point: Point3D
        /// Horizontal chainage along the path from its start, in world units.
        public let chainage: Double
        /// Segment index (`0 ..< max(1, path.points.count - 1)`).
        public let segmentIndex: Int
        /// Physical ``TrackEdgeID`` carrying this segment when recorded.
        public let edge: TrackEdgeID?

        public init(point: Point3D, chainage: Double, segmentIndex: Int, edge: TrackEdgeID? = nil) {
            self.point = point
            self.chainage = chainage
            self.segmentIndex = segmentIndex
            self.edge = edge
        }
    }

    /// An ordered 3D track polyline indexed by cumulative horizontal plan
    /// chainage (world units), optionally carrying each segment's ``TrackEdgeID``.
    ///
    /// Sampling reads strictly by chainage, so a grade-separated self-crossing
    /// or multi-level overlap at identical plan `(x, y)` never jumps levels.
    public struct Path: Hashable, Sendable {
        public let points: [Point3D]
        /// Strictly increasing horizontal plan chainages, one per point.
        public let distances: [Double]
        /// Optional ``TrackEdgeID`` per segment (`count == max(0, points.count - 1)`).
        public let segmentEdges: [TrackEdgeID?]

        public init(points: [Point3D], segmentEdges: [TrackEdgeID?]? = nil) {
            var kept: [Point3D] = []
            var distances: [Double] = []
            var edges: [TrackEdgeID?] = []
            for (index, point) in points.enumerated() {
                if let last = kept.last {
                    let step = last.horizontalDistance(to: point)
                    guard step > 0 else { continue }
                    distances.append(distances[distances.count - 1] + step)
                    let edge: TrackEdgeID? = if let segmentEdges, index - 1 < segmentEdges.count {
                        segmentEdges[index - 1]
                    } else {
                        nil
                    }
                    edges.append(edge)
                } else {
                    distances.append(0)
                }
                kept.append(point)
            }
            self.points = kept
            self.distances = distances
            self.segmentEdges = edges
        }

        /// Total horizontal plan length in world units.
        public var length: Double {
            distances.last ?? 0
        }

        /// Samples the 3D position and edge identity strictly at horizontal
        /// chainage `distance` (clamped to `[0, length]`).
        public func sample(at distance: Double) -> Sample? {
            guard let first = points.first else { return nil }
            guard points.count > 1 else {
                return Sample(point: first, chainage: 0, segmentIndex: 0, edge: nil)
            }
            let s = min(max(distance, 0), length)
            let index = segmentIndex(at: s)
            let a = points[index]
            let b = points[index + 1]
            let span = distances[index + 1] - distances[index]
            let t = span > 0 ? (s - distances[index]) / span : 0
            let edge = index < segmentEdges.count ? segmentEdges[index] : nil
            return Sample(point: a.interpolated(to: b, t: t), chainage: s, segmentIndex: index, edge: edge)
        }

        /// Chainage-locked elevation (world units) at `distance`.
        public func height(at distance: Double) -> Double? {
            sample(at: distance)?.point.z
        }

        /// Chainage-scoped elevation lookup: projects `(x, y)` ONLY onto
        /// segments whose chainage interval overlaps `[chainage - window, chainage + window]`.
        ///
        /// This isolates upper and lower tracks at an identical plan `(x, y)`
        /// crossing even when a caller has only a 2D point plus approximate
        /// chainage along the train's own spine.
        public func height(nearX x: Double, y: Double, chainage: Double, window: Double) -> Double? {
            guard let first = points.first else { return nil }
            guard points.count > 1 else { return first.z }
            let clampedWindow = max(window, 0)
            let low = chainage - clampedWindow
            let high = chainage + clampedWindow
            var bestDistanceSq = Double.infinity
            var bestHeight: Double?
            for index in 0..<(points.count - 1) {
                let s0 = distances[index]
                let s1 = distances[index + 1]
                guard s1 >= low, s0 <= high else { continue }
                let a = points[index]
                let b = points[index + 1]
                let dx = b.x - a.x
                let dy = b.y - a.y
                let squared = dx * dx + dy * dy
                let t = squared > 0 ? min(max(((x - a.x) * dx + (y - a.y) * dy) / squared, 0), 1) : 0
                let px = a.x + dx * t - x
                let py = a.y + dy * t - y
                let distSq = px * px + py * py
                if distSq < bestDistanceSq {
                    bestDistanceSq = distSq
                    bestHeight = a.z + (b.z - a.z) * t
                }
            }
            return bestHeight ?? height(at: chainage)
        }

        /// Ordered 3D polyline along `[start, end]` (clamped to `[0, length]`).
        public func polyline(from start: Double, to end: Double) -> [Point3D] {
            guard points.count > 1 else { return points }
            let a = min(max(start, 0), length)
            let b = min(max(end, a), length)
            guard let first = sample(at: a)?.point, let last = sample(at: b)?.point else { return [] }
            var result = [first]
            var index = segmentIndex(at: a) + 1
            while index < points.count, distances[index] < b {
                if distances[index] > a { result.append(points[index]) }
                index += 1
            }
            result.append(last)
            return result
        }

        /// Unit plan tangent along the path at `distance` (pointing toward
        /// increasing chainage).
        public func tangentPlan(at distance: Double) -> (x: Double, y: Double)? {
            guard points.count > 1 else { return nil }
            let s = min(max(distance, 0), length)
            let index = segmentIndex(at: s)
            let a = points[index]
            let b = points[index + 1]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let size = (dx * dx + dy * dy).squareRoot()
            guard size > 0 else { return nil }
            return (dx / size, dy / size)
        }

        /// Builds a unified front-to-back train spine from `ahead` (head first,
        /// pointing forward) and `behind` (head first, pointing backward),
        /// extending straight ONLY where physical track ends at a buffer stop.
        ///
        /// Additional lateral offset is strictly 0.
        public static func spine(
            ahead: [Point3D],
            behind: [Point3D],
            heading: (x: Double, y: Double),
            lead: Double,
            needed: Double,
            aheadEdges: [TrackEdgeID?]? = nil,
            behindEdges: [TrackEdgeID?]? = nil
        ) -> Path? {
            guard let head = behind.first ?? ahead.first else { return nil }
            let forward = unitPlan(heading)
                ?? backwardTangent(of: behind).map { (-$0.x, -$0.y) }
                ?? (1, 0)
            var points: [Point3D] = []
            var edges: [TrackEdgeID?] = []
            let clampedLead = max(lead, 0)
            if clampedLead > 0 {
                let aheadPath = Path(points: ahead, segmentEdges: aheadEdges)
                if aheadPath.length >= clampedLead {
                    let forwardSlice = aheadPath.sliced(from: 0, to: clampedLead)
                    points = Array(forwardSlice.points.reversed())
                    edges = Array(forwardSlice.edges.reversed())
                } else {
                    let nose = Point3D(
                        x: head.x + forward.x * clampedLead,
                        y: head.y + forward.y * clampedLead,
                        z: head.z
                    )
                    points = [nose]
                    edges = []
                }
            }
            let behindPath = Path(points: behind, segmentEdges: behindEdges)
            if points.isEmpty {
                points = behindPath.points
                edges = behindPath.segmentEdges
            } else if let firstBehind = behindPath.points.first {
                if let lastPoint = points.last, lastPoint.horizontalDistance(to: firstBehind) > 0 {
                    points.append(firstBehind)
                    edges.append(nil)
                }
                for idx in 1..<behindPath.points.count {
                    points.append(behindPath.points[idx])
                    let segEdge: TrackEdgeID? = (idx - 1) < behindPath.segmentEdges.count
                        ? behindPath.segmentEdges[idx - 1]
                        : nil
                    edges.append(segEdge)
                }
            }
            var built = Path(points: points, segmentEdges: edges)
            if built.length < needed, let tail = built.points.last {
                let back = backwardTangent(of: behindPath.points) ?? (-forward.x, -forward.y)
                let rest = needed - built.length
                let extended = Point3D(
                    x: tail.x + back.x * rest,
                    y: tail.y + back.y * rest,
                    z: tail.z
                )
                var extPoints = built.points
                var extEdges = built.segmentEdges
                extPoints.append(extended)
                extEdges.append(nil)
                built = Path(points: extPoints, segmentEdges: extEdges)
            }
            return built
        }

        /// Extracts a sub-path from `start` to `end` preserving segment edge IDs.
        private func sliced(from start: Double, to end: Double) -> (points: [Point3D], edges: [TrackEdgeID?]) {
            guard points.count > 1 else { return (points, []) }
            let a = min(max(start, 0), length)
            let b = min(max(end, a), length)
            guard let firstSample = sample(at: a), let lastSample = sample(at: b) else { return ([], []) }
            var outPoints = [firstSample.point]
            var outEdges: [TrackEdgeID?] = []
            var seg = firstSample.segmentIndex
            var nextVertex = seg + 1
            while nextVertex < points.count, distances[nextVertex] < b {
                if distances[nextVertex] > a {
                    outPoints.append(points[nextVertex])
                    outEdges.append(seg < segmentEdges.count ? segmentEdges[seg] : nil)
                }
                seg = nextVertex
                nextVertex += 1
            }
            if outPoints.last?.horizontalDistance(to: lastSample.point) ?? 0 > 0 {
                outPoints.append(lastSample.point)
                outEdges.append(lastSample.edge)
            }
            return (outPoints, outEdges)
        }

        private func segmentIndex(at distance: Double) -> Int {
            var low = 0
            var high = points.count - 1
            while high - low > 1 {
                let mid = (low + high) / 2
                if distances[mid] <= distance { low = mid } else { high = mid }
            }
            return low
        }

        private static func unitPlan(_ vector: (x: Double, y: Double)) -> (x: Double, y: Double)? {
            let size = (vector.x * vector.x + vector.y * vector.y).squareRoot()
            return size > 0 ? (vector.x / size, vector.y / size) : nil
        }

        private static func backwardTangent(of points: [Point3D]) -> (x: Double, y: Double)? {
            let path = Path(points: points)
            guard let tail = path.points.last else { return nil }
            let span = 20.0 * Double(WorldCoordinate.unitsPerMetre)
            guard let from = path.sample(at: max(0, path.length - span))?.point else { return nil }
            return unitPlan((tail.x - from.x, tail.y - from.y))
        }
    }

    /// Physical dimensions of one car in a formation, in world units.
    public struct CarSpec: Hashable, Sendable {
        public let length: Double
        public let gap: Double
        /// Distance inward from each car end to its bogie pivot (`0` samples
        /// directly at the car ends, matching ``Map3DTrains`` placement).
        public let bogieInset: Double

        public init(length: Double, gap: Double = 0, bogieInset: Double = 0) {
            self.length = length
            self.gap = gap
            self.bogieInset = bogieInset
        }
    }

    /// Evaluated 3D pose of a single car on its actual traversed track.
    public struct CarPose: Hashable, Sendable {
        public let carIndex: Int
        /// Leading end of the car (world units).
        public let front: Point3D
        /// Trailing end of the car (world units).
        public let back: Point3D
        /// Front bogie/sample point on the rail (equals ``front`` when `bogieInset == 0`).
        public let frontSample: Point3D
        /// Back bogie/sample point on the rail (equals ``back`` when `bogieInset == 0`).
        public let backSample: Point3D
        /// Exact midpoint of ``front`` and ``back`` (and of ``frontSample`` and ``backSample``).
        public let center: Point3D
        /// Unit 3D vector from ``back`` toward ``front`` (encodes both yaw and pitch).
        public let forward3D: Point3D
        /// Unit horizontal heading in world plan (`x` east, `y` south).
        public let headingX: Double
        public let headingY: Double
        /// Pitch slope (`dz / horizontalLength`, positive when climbing forward).
        public let grade: Double
        /// Chainage of the front end along the train spine (world units).
        public let frontChainage: Double
        /// Chainage of the back end along the train spine (world units).
        public let backChainage: Double
        /// Traversed edge under the front sample point, when known.
        public let frontEdge: TrackEdgeID?
        /// Traversed edge under the back sample point, when known.
        public let backEdge: TrackEdgeID?
        /// Additional lateral offset applied on top of actual track geometry:
        /// strictly `0` for acquired quad-track trains.
        public let appliedLateralOffset: Double
        /// Whether this car is running in reverse relative to canonical edge direction
        /// (metadata only; physical side is never flipped).
        public let isReversed: Bool

        /// Converts front, back and centre into scene metres using one `railLiftMetres`.
        public func sceneGeometry(
            originX: Double,
            originY: Double,
            railLiftMetres: Double
        ) -> (front: ScenePoint, back: ScenePoint, center: ScenePoint) {
            let sceneFront = ScenePoint.from(world: front, originX: originX, originY: originY, railLiftMetres: railLiftMetres)
            let sceneBack = ScenePoint.from(world: back, originX: originX, originY: originY, railLiftMetres: railLiftMetres)
            let sceneCenter = ScenePoint(
                x: (sceneFront.x + sceneBack.x) * 0.5,
                y: (sceneFront.y + sceneBack.y) * 0.5,
                z: (sceneFront.z + sceneBack.z) * 0.5
            )
            return (sceneFront, sceneBack, sceneCenter)
        }
    }

    /// Evaluated poses for an entire multi-car formation, serving rendering,
    /// follow camera, picking and tunnel occlusion from one shared source.
    public struct FormationPose: Hashable, Sendable {
        public let cars: [CarPose]
        public let headNose: Point3D
        public let headHeadingX: Double
        public let headHeadingY: Double
        public let headGrade: Double
        public let middle: Point3D
        public let totalLength: Double
        public let appliedLateralOffset: Double

        public init(cars: [CarPose]) {
            self.cars = cars
            if let first = cars.first {
                headNose = first.front
                headHeadingX = first.headingX
                headHeadingY = first.headingY
                headGrade = first.grade
            } else {
                headNose = Point3D(x: 0, y: 0, z: 0)
                headHeadingX = 1
                headHeadingY = 0
                headGrade = 0
            }
            if cars.isEmpty {
                middle = Point3D(x: 0, y: 0, z: 0)
                totalLength = 0
            } else {
                var sumX = 0.0
                var sumY = 0.0
                var sumZ = 0.0
                var span = 0.0
                var previousEnd = cars[0].front
                for car in cars {
                    sumX += car.center.x
                    sumY += car.center.y
                    sumZ += car.center.z
                    span += previousEnd.distance3D(to: car.back)
                    previousEnd = car.back
                }
                let inv = 1.0 / Double(cars.count)
                middle = Point3D(x: sumX * inv, y: sumY * inv, z: sumZ * inv)
                totalLength = span
            }
            appliedLateralOffset = 0
        }
    }

    /// Evaluates every car of a formation along `path` starting at `startChainage`
    /// (front of car 0, growing back toward the tail).
    ///
    /// Every car samples its own front and back bogie/end points directly on
    /// `path` with strictly 0 lateral offset.
    public static func evaluate(
        path: Path,
        cars: [CarSpec],
        startChainage: Double = 0,
        realLengthCap: Double? = nil,
        scaleToFitBound: Double? = nil,
        isReversed: Bool = false
    ) -> FormationPose? {
        guard !cars.isEmpty, path.points.count >= 2 else { return nil }
        var whole = 0.0
        for (index, car) in cars.enumerated() {
            whole += car.length + (index < cars.count - 1 ? car.gap : 0)
        }
        guard whole > 0 else { return nil }

        let scale: Double
        if let realLengthCap {
            scale = whole > realLengthCap ? realLengthCap / whole : 1
        } else if let scaleToFitBound {
            let halfStandard = 10.0 * Double(WorldCoordinate.unitsPerMetre)
            scale = whole > scaleToFitBound + halfStandard ? scaleToFitBound / whole : 1
        } else {
            scale = 1
        }

        var cursor = startChainage
        var poses: [CarPose] = []
        poses.reserveCapacity(cars.count)

        for (index, spec) in cars.enumerated() {
            let carLength = spec.length * scale
            let carGap = (index < cars.count - 1 ? spec.gap : 0) * scale
            let frontS = cursor
            let backS = cursor + carLength
            cursor = backS + carGap

            let inset = max(0, min(spec.bogieInset * scale, carLength * 0.45))
            let sampleFrontS = frontS + inset
            let sampleBackS = backS - inset
            guard let frontSample = path.sample(at: sampleFrontS),
                  let backSample = path.sample(at: sampleBackS) else { continue }

            let dx = frontSample.point.x - backSample.point.x
            let dy = frontSample.point.y - backSample.point.y
            let dz = frontSample.point.z - backSample.point.z
            let len3D = (dx * dx + dy * dy + dz * dz).squareRoot()
            guard len3D > 1e-6 else { continue }
            let fwd3D = Point3D(x: dx / len3D, y: dy / len3D, z: dz / len3D)
            let horizLen = (dx * dx + dy * dy).squareRoot()
            let (headingX, headingY): (Double, Double) = horizLen > 1e-6
                ? (dx / horizLen, dy / horizLen)
                : (1, 0)
            let grade = horizLen > 1e-6 ? dz / horizLen : 0

            let center = frontSample.point.midpoint(to: backSample.point)
            let frontPoint: Point3D
            let backPoint: Point3D
            if inset > 0 {
                let half = carLength * 0.5
                frontPoint = Point3D(
                    x: center.x + fwd3D.x * half,
                    y: center.y + fwd3D.y * half,
                    z: center.z + fwd3D.z * half
                )
                backPoint = Point3D(
                    x: center.x - fwd3D.x * half,
                    y: center.y - fwd3D.y * half,
                    z: center.z - fwd3D.z * half
                )
            } else {
                frontPoint = frontSample.point
                backPoint = backSample.point
            }

            poses.append(CarPose(
                carIndex: index,
                front: frontPoint,
                back: backPoint,
                frontSample: frontSample.point,
                backSample: backSample.point,
                center: center,
                forward3D: fwd3D,
                headingX: headingX,
                headingY: headingY,
                grade: grade,
                frontChainage: frontS,
                backChainage: backS,
                frontEdge: frontSample.edge,
                backEdge: backSample.edge,
                appliedLateralOffset: 0,
                isReversed: isReversed
            ))
        }
        guard !poses.isEmpty else { return nil }
        return FormationPose(cars: poses)
    }

    /// Convenience overload for uniform-length formations (matching
    /// ``TrainCars/cars(body:heading:count:gap:length:lead:track:turnRoom:)``).
    public static func evaluateUniform(
        path: Path,
        count: Int,
        carLength: Double,
        gap: Double = 0,
        bogieInset: Double = 0,
        startChainage: Double = 0,
        isReversed: Bool = false
    ) -> FormationPose? {
        guard count > 0, carLength > 0 else { return nil }
        let trim = min(max(gap, 0), carLength / 2) / 2
        var specs: [CarSpec] = []
        specs.reserveCapacity(count)
        for index in 0..<count {
            let leadingTrim = index == 0 ? 0 : trim
            let trailingTrim = index == count - 1 ? 0 : trim
            let drawn = carLength - leadingTrim - trailingTrim
            let between = index < count - 1 ? 2 * trim : 0
            specs.append(CarSpec(length: drawn, gap: between, bogieInset: bogieInset))
        }
        return evaluate(path: path, cars: specs, startChainage: startChainage, isReversed: isReversed)
    }

    // MARK: - Direct GameCore world path extraction (iOS + Android shared)

    /// Extracts a train's actual traversed 3D spine directly from ``GameWorld``
    /// (front reach ahead of head + body + trail behind), recording each
    /// segment's exact ``TrackEdgeID``. Uses only `GameCore`.
    public static func worldPath(
        of train: Train,
        in world: GameWorld,
        aheadReach: Int64,
        behindReach: Int64
    ) -> (ahead: [Point3D], aheadEdges: [TrackEdgeID?], behind: [Point3D], behindEdges: [TrackEdgeID?], heading: (x: Double, y: Double), isReversed: Bool)? {
        guard let position = train.position,
              let head = world.location(of: position),
              case .onEdge(let headTraversal, let headOffset) = position else { return nil }

        let dirLen = (Double(head.direction.dx) * Double(head.direction.dx)
            + Double(head.direction.dy) * Double(head.direction.dy)).squareRoot()
        let heading = dirLen > 0
            ? (Double(head.direction.dx) / dirLen, Double(head.direction.dy) / dirLen)
            : (1.0, 0.0)

        // Walk ahead of the head along the train's planned path.
        var aheadPoints = [Point3D(head.position)]
        var aheadEdges: [TrackEdgeID?] = []
        if aheadReach > 0 {
            var traversal = headTraversal
            var start = headOffset
            var remaining = aheadReach
            var planned = world.pathAhead(of: train.id).makeIterator()
            while remaining > 0, let geometry = world.trackGeometry(of: traversal.edge) {
                let end = min(geometry.length, start + remaining)
                appendWalk(geometry, traversal.direction, edge: traversal.edge, from: start, to: end,
                           points: &aheadPoints, edges: &aheadEdges)
                remaining -= end - start
                guard remaining > 0 else { break }
                let ways = world.transitions(after: traversal)
                guard let next = planned.next().flatMap({ p in ways.first { $0 == p } }) ?? ways.first else { break }
                traversal = next
                start = 0
            }
        }

        // Walk back from the head along body and trail edges.
        var behindPoints = [Point3D(head.position)]
        var behindEdges: [TrackEdgeID?] = []
        var traversal = headTraversal
        var start = headOffset
        var remaining = train.length + max(0, behindReach)
        var trail = train.trailEdges.makeIterator()
        while remaining > 0, let geometry = world.trackGeometry(of: traversal.edge) {
            let end = max(0, start - remaining)
            appendWalk(geometry, traversal.direction, edge: traversal.edge, from: start, to: end,
                       points: &behindPoints, edges: &behindEdges)
            remaining -= start - end
            guard remaining > 0,
                  let edge = world.network.edge(traversal.edge),
                  let node = world.network.node(edge.start(of: traversal.direction)) else { break }
            guard let id = trail.next() ?? node.ends.first(where: { $0.exits.contains(traversal.edge) })?.edge,
                  let behindEdge = world.network.edge(id),
                  let leaving = behindEdge.traversal(leaving: node.id) else { break }
            traversal = leaving.reversed
            start = behindEdge.length
        }

        return (aheadPoints, aheadEdges, behindPoints, behindEdges, heading, headTraversal.direction == .backward)
    }

    private static func appendWalk(
        _ geometry: TrackGeometry,
        _ direction: TrackEdgeDirection,
        edge: TrackEdgeID,
        from: Int64,
        to: Int64,
        points: inout [Point3D],
        edges: inout [TrackEdgeID?]
    ) {
        let (a, b) = direction == .forward ? (from, to) : (geometry.length - from, geometry.length - to)
        let distances = geometry.distances
        let between = distances.indices.filter {
            a < b ? (distances[$0] > a && distances[$0] < b) : (distances[$0] < a && distances[$0] > b)
        }
        for index in a < b ? between : between.reversed() {
            let next = Point3D(geometry.points[index])
            if points.last?.horizontalDistance(to: next) ?? 1 > 0 {
                points.append(next)
                edges.append(edge)
            }
        }
        let endPoint = Point3D(geometry.location(at: b).position)
        if points.last?.horizontalDistance(to: endPoint) ?? 1 > 0 {
            points.append(endPoint)
            edges.append(edge)
        }
    }

    // MARK: - Single-source ownership arbiter (background vs preview vs bought)

    /// Which vehicle pipeline owns rendering for a real line on a given frame.
    /// Guarantees that switching from unbought background (or quad preview) to
    /// bought player trains on the same frame never produces ghost duplicates.
    public enum VehicleSource: Hashable, Sendable {
        case boughtPlayer
        case quadPreview
        case backgroundReal
    }

    /// Unique ownership key `(realLineID, layoutVersion, chainageMetres)` as
    /// defined for same-frame acquisition handoff.
    public struct OwnershipKey: Hashable, Sendable {
        public let realLineID: String
        public let layoutVersion: Int
        public let chainageMetres: Int64

        public init(realLineID: String, layoutVersion: Int, chainageMetres: Int64) {
            self.realLineID = realLineID
            self.layoutVersion = layoutVersion
            self.chainageMetres = chainageMetres
        }
    }

    /// Resolves the sole active vehicle source for `realLineID` in the current
    /// frame: bought player trains strictly supersede preview and background
    /// traffic; quad preview supersedes background only when explicitly enabled.
    public static func activeSource(
        for realLineID: String,
        boughtRealLines: Set<String>,
        quadPreviewLines: Set<String> = []
    ) -> VehicleSource {
        if boughtRealLines.contains(realLineID) { return .boughtPlayer }
        if quadPreviewLines.contains(realLineID) { return .quadPreview }
        return .backgroundReal
    }
}
