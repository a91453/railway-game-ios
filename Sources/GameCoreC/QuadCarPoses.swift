import GameCore
import Map3DTrackLayout

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Decision 1378 (QUAD-TRACK-PHASE2B-D7-ANDROID-CAR-POSES): a versioned
// per-car pose buffer for Android Filament, and an asset table per region so
// a four-track Kansai scene never picks a Taipei demo bridge, train or
// landmark.
//
// Only GameCore and C math, like `Scene3D.swift` (decision 1184): no
// Foundation, no ICU, so `libGameCoreC.so` stays lean.
//
// Design invariants (decision 1355's, carried to the C side):
// - Each car's front and back ends are sampled on its own along the train's
//   real body path (`GameWorld.bodyPath(of:)`), by horizontal chainage;
//   the extra lateral offset is always 0.
// - Height is read at each sample's own chainage on that same path, never by
//   a nearest-XY search, so two tracks crossing at one plan XY never swap
//   levels.
// - A car's yaw and pitch come from its own two ends. The rear cab only
//   flips its model (``RGCarPose3DV1/flagModelFlipped``); the head's yaw is
//   never copied to the whole train.
// - The sampler mirrors `QuadVehiclePose.Path.spine(ahead: [], …)` and
//   `QuadVehiclePose.evaluateUniform` step for step, so iOS and Android agree
//   within 0.05 m and 0.2°.
// - With no four-track train enabled the stream returns an empty count
//   before it allocates anything, and the old 8-float `rg_world_trains_3d`
//   stream is left exactly as it was.

// MARK: - Fixed-layout ABI records

/// The fixed 48-byte header of a per-car pose snapshot (version 1).
///
/// Fields are ordered so that no padding is needed (8-byte fields after the
/// two leading 4-byte ones); the layout is the same in C:
/// - offset  0: `version` (`uint32_t`, always 1)
/// - offset  4: `carCount` (`uint32_t`)
/// - offset  8: `snapshotSeq` (`uint64_t`)
/// - offset 16: `originX`, offset 24: `originY` (`double`, world units)
/// - offset 32: `worldSeconds` (`int64_t`)
/// - offset 40: `flags` (`uint32_t`), offset 44: `reserved` (`uint32_t`, 0)
@frozen
public struct RGCarPoseHeaderV1: Equatable, Sendable {
    public var version: UInt32
    public var carCount: UInt32
    public var snapshotSeq: UInt64
    public var originX: Double
    public var originY: Double
    public var worldSeconds: Int64
    public var flags: UInt32
    public var reserved: UInt32

    /// At least one four-track train was asked for.
    public static let flagQuadActive: UInt32 = 1 << 0
    /// At least one car has no model of its region and is drawn as a
    /// correctly sized proxy (visual acceptance not yet passed).
    public static let flagContainsProxyModels: UInt32 = 1 << 1
    /// Bits 8–15 carry ``AndroidScene3DRegion/rawValue``.
    public static let regionShift: UInt32 = 8

    public init(
        version: UInt32 = QuadCarPoseStream.version,
        carCount: UInt32 = 0,
        snapshotSeq: UInt64 = 0,
        originX: Double = 0,
        originY: Double = 0,
        worldSeconds: Int64 = 0,
        flags: UInt32 = 0,
        reserved: UInt32 = 0
    ) {
        self.version = version
        self.carCount = carCount
        self.snapshotSeq = snapshotSeq
        self.originX = originX
        self.originY = originY
        self.worldSeconds = worldSeconds
        self.flags = flags
        self.reserved = reserved
    }

    /// The asset region recorded in ``flags``, `nil` for an unknown value.
    public var region: AndroidScene3DRegion? {
        AndroidScene3DRegion(rawValue: UInt8(truncatingIfNeeded: flags >> Self.regionShift))
    }
}

/// What part of the formation a car is.
public enum RGCarRole: UInt8, Sendable, CaseIterable {
    case middle = 0
    case cabFront = 1
    case cabRear = 2
    case single = 3
}

/// How much of a car a tunnel hides.
public enum RGTunnelVisibility: UInt8, Sendable, CaseIterable {
    case hidden = 0
    case partial = 1
    case visible = 2
}

/// One car's pose, 36 bytes with no padding (version 1):
/// - offset  0: `trainID` (`int32_t`)
/// - offset  4: `carIndex` (`uint16_t`, 0 = leading car)
/// - offset  6: `carRole` (`uint8_t`, ``RGCarRole``)
/// - offset  7: `tunnelVisibility` (`uint8_t`, ``RGTunnelVisibility``)
/// - offset  8: `modelClass` (`uint16_t`, 0 = proxy)
/// - offset 10: `flags` (`uint16_t`)
/// - offset 12: `frontX, frontY, frontZ` (`float`, scene metres)
/// - offset 24: `backX, backY, backZ` (`float`, scene metres)
///
/// Scene metres as `rg_world_trains_3d`: x east, y up (rail top, one rail
/// lift), z south, relative to the header's origin.
@frozen
public struct RGCarPose3DV1: Equatable, Sendable {
    public var trainID: Int32
    public var carIndex: UInt16
    public var carRole: UInt8
    public var tunnelVisibility: UInt8
    public var modelClass: UInt16
    public var flags: UInt16
    public var frontX: Float
    public var frontY: Float
    public var frontZ: Float
    public var backX: Float
    public var backY: Float
    public var backZ: Float

    /// Draw this car's model turned round (the rear cab of a formation).
    public static let flagModelFlipped: UInt16 = 1 << 0
    /// The train runs against its edge's canonical direction (metadata
    /// only; the physical track side never flips).
    public static let flagReversedTravel: UInt16 = 1 << 1
    /// No model of the region: a correctly sized proxy is drawn.
    public static let flagProxyModel: UInt16 = 1 << 2

    public init(
        trainID: Int32, carIndex: UInt16, carRole: RGCarRole, tunnelVisibility: RGTunnelVisibility,
        modelClass: UInt16, flags: UInt16,
        frontX: Float, frontY: Float, frontZ: Float,
        backX: Float, backY: Float, backZ: Float
    ) {
        self.trainID = trainID
        self.carIndex = carIndex
        self.carRole = carRole.rawValue
        self.tunnelVisibility = tunnelVisibility.rawValue
        self.modelClass = modelClass
        self.flags = flags
        self.frontX = frontX
        self.frontY = frontY
        self.frontZ = frontZ
        self.backX = backX
        self.backY = backY
        self.backZ = backZ
    }

    public var role: RGCarRole? { RGCarRole(rawValue: carRole) }
    public var visibility: RGTunnelVisibility? { RGTunnelVisibility(rawValue: tunnelVisibility) }
    public var isModelFlipped: Bool { flags & Self.flagModelFlipped != 0 }

    /// Exact midpoint of the two ends (what Kotlin computes).
    public var centerX: Float { (frontX + backX) * 0.5 }
    public var centerY: Float { (frontY + backY) * 0.5 }
    public var centerZ: Float { (frontZ + backZ) * 0.5 }

    /// Yaw from this car's own ends, radians, +X east toward +Z south (the
    /// convention of `rg_world_trains_3d`).
    public var yawRadians: Double {
        atan2(Double(frontZ) - Double(backZ), Double(frontX) - Double(backX))
    }

    /// Pitch from this car's own ends, radians, positive when climbing
    /// toward the front.
    public var pitchRadians: Double {
        let dx = Double(frontX) - Double(backX)
        let dz = Double(frontZ) - Double(backZ)
        return atan2(Double(frontY) - Double(backY), (dx * dx + dz * dz).squareRoot())
    }
}

// MARK: - Per-car sampler (mirror of QuadVehiclePose, decision 1355)

/// Samples each car's two ends on a train's own 3D spine, by horizontal
/// chainage, in world units (64 a metre).
public enum QuadCarSampler {
    /// A point in world units (`x` east, `y` south, `z` up).
    public struct Point: Hashable, Sendable {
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

        func horizontalDistance(to other: Point) -> Double {
            let dx = other.x - x
            let dy = other.y - y
            return (dx * dx + dy * dy).squareRoot()
        }
    }

    /// An ordered polyline indexed by cumulative horizontal chainage.
    /// Points with no horizontal step from the one before are dropped.
    public struct Spine: Hashable, Sendable {
        public let points: [Point]
        public let distances: [Double]

        public init(points: [Point]) {
            var kept: [Point] = []
            var distances: [Double] = []
            kept.reserveCapacity(points.count)
            distances.reserveCapacity(points.count)
            for point in points {
                if let last = kept.last {
                    let step = last.horizontalDistance(to: point)
                    guard step > 0 else { continue }
                    distances.append(distances[distances.count - 1] + step)
                } else {
                    distances.append(0)
                }
                kept.append(point)
            }
            self.points = kept
            self.distances = distances
        }

        public var length: Double { distances.last ?? 0 }

        /// The point at horizontal chainage `distance` (clamped to the
        /// spine), its height read on its own segment only.
        public func sample(at distance: Double) -> Point? {
            guard let first = points.first else { return nil }
            guard points.count > 1 else { return first }
            let s = min(max(distance, 0), length)
            var low = 0
            var high = points.count - 1
            while high - low > 1 {
                let mid = (low + high) / 2
                if distances[mid] <= s { low = mid } else { high = mid }
            }
            let a = points[low]
            let b = points[low + 1]
            let span = distances[low + 1] - distances[low]
            let t = span > 0 ? (s - distances[low]) / span : 0
            return Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, z: a.z + (b.z - a.z) * t)
        }

        /// A spine from a body path (head first): a straight nose `lead`
        /// ahead of the head along `heading`, then the body, then a straight
        /// tail so the spine is at least `needed` long. The same steps as
        /// `QuadVehiclePose.Path.spine(ahead: [], behind:heading:lead:needed:)`.
        public static func extended(
            body: [Point],
            heading: (x: Double, y: Double),
            lead: Double,
            needed: Double
        ) -> Spine? {
            guard let head = body.first else { return nil }
            let forward = unitPlan(heading)
                ?? backwardTangent(of: body).map { (-$0.x, -$0.y) }
                ?? (1, 0)
            var points: [Point] = []
            let clampedLead = max(lead, 0)
            if clampedLead > 0 {
                points.append(Point(x: head.x + forward.x * clampedLead, y: head.y + forward.y * clampedLead, z: head.z))
            }
            let bodySpine = Spine(points: body)
            if points.isEmpty {
                points = bodySpine.points
            } else if let firstBody = bodySpine.points.first {
                if let last = points.last, last.horizontalDistance(to: firstBody) > 0 {
                    points.append(firstBody)
                }
                for index in 1..<bodySpine.points.count {
                    points.append(bodySpine.points[index])
                }
            }
            var built = Spine(points: points)
            if built.length < needed, let tail = built.points.last {
                let back = backwardTangent(of: bodySpine.points) ?? (-forward.x, -forward.y)
                let rest = needed - built.length
                points = built.points
                points.append(Point(x: tail.x + back.x * rest, y: tail.y + back.y * rest, z: tail.z))
                built = Spine(points: points)
            }
            return built
        }

        private static func unitPlan(_ vector: (x: Double, y: Double)) -> (x: Double, y: Double)? {
            let size = (vector.x * vector.x + vector.y * vector.y).squareRoot()
            return size > 0 ? (vector.x / size, vector.y / size) : nil
        }

        private static func backwardTangent(of points: [Point]) -> (x: Double, y: Double)? {
            let spine = Spine(points: points)
            guard let tail = spine.points.last else { return nil }
            let span = 20.0 * Double(WorldCoordinate.unitsPerMetre)
            guard let from = spine.sample(at: max(0, spine.length - span)) else { return nil }
            return unitPlan((tail.x - from.x, tail.y - from.y))
        }
    }

    /// One car's sampled ends, in world units.
    public struct CarEnds: Hashable, Sendable {
        public let carIndex: Int
        public let front: Point
        public let back: Point
        public let frontChainage: Double
        public let backChainage: Double
    }

    /// Every car of a uniform formation of `count` cars standing
    /// `carLength` apart, `gap` between bodies (split between the two
    /// neighbours, none at the outer ends), car 0's front at
    /// `startChainage`. The same layout as `QuadVehiclePose.evaluateUniform`
    /// (no bogie inset, no length cap); a car whose ends coincide is left out.
    public static func uniform(
        spine: Spine,
        count: Int,
        carLength: Double,
        gap: Double = 0,
        startChainage: Double = 0
    ) -> [CarEnds] {
        guard count > 0, carLength > 0, spine.points.count >= 2 else { return [] }
        let trim = min(max(gap, 0), carLength / 2) / 2
        var cursor = startChainage
        var cars: [CarEnds] = []
        cars.reserveCapacity(count)
        for index in 0..<count {
            let leadingTrim = index == 0 ? 0 : trim
            let trailingTrim = index == count - 1 ? 0 : trim
            let drawn = carLength - leadingTrim - trailingTrim
            let between = index < count - 1 ? 2 * trim : 0
            let frontS = cursor
            let backS = cursor + drawn
            cursor = backS + between
            guard let front = spine.sample(at: frontS), let back = spine.sample(at: backS) else { continue }
            let dx = front.x - back.x
            let dy = front.y - back.y
            let dz = front.z - back.z
            guard (dx * dx + dy * dy + dz * dz).squareRoot() > 1e-6 else { continue }
            cars.append(CarEnds(carIndex: index, front: front, back: back, frontChainage: frontS, backChainage: backS))
        }
        return cars
    }

    /// The role of car `index` in a formation of `count` cars.
    public static func role(of index: Int, count: Int) -> RGCarRole {
        if count <= 1 { return .single }
        if index == 0 { return .cabFront }
        if index == count - 1 { return .cabRear }
        return .middle
    }
}

// MARK: - Regional asset tables (Android Scene3DAsset context)

/// Which asset table an Android 3D scene draws from.
public enum AndroidScene3DRegion: UInt8, Sendable, CaseIterable {
    /// The Taipei demo scene (decision 1184's pack and procedural corridor).
    case taipeiDemo = 0
    /// A four-track Kansai scene: never takes a Taipei asset.
    case kansaiQuad = 1
}

/// What an asset is.
public enum AndroidScene3DAssetKind: UInt8, Sendable, CaseIterable {
    case train = 0
    case bridge = 1
    case landmark = 2
    case station = 3
}

/// One model an Android scene can draw.
public struct AndroidScene3DAssetEntry: Hashable, Sendable {
    public let id: String
    public let region: AndroidScene3DRegion
    public let kind: AndroidScene3DAssetKind
    /// Whether the model has passed its visual review.
    public let visualAcceptanceVerified: Bool

    public init(id: String, region: AndroidScene3DRegion, kind: AndroidScene3DAssetKind, visualAcceptanceVerified: Bool) {
        self.id = id
        self.region = region
        self.kind = kind
        self.visualAcceptanceVerified = visualAcceptanceVerified
    }
}

/// The size of a proxy box drawn when a region has no model, in metres.
public struct AndroidScene3DProxySize: Hashable, Sendable {
    public let lengthMetres: Double
    public let widthMetres: Double
    public let heightMetres: Double

    public init(lengthMetres: Double, widthMetres: Double, heightMetres: Double) {
        self.lengthMetres = lengthMetres
        self.widthMetres = widthMetres
        self.heightMetres = heightMetres
    }
}

/// What a request for an asset resolves to in one region.
public struct AndroidScene3DAssetResolution: Hashable, Sendable {
    public let requestedID: String
    public let kind: AndroidScene3DAssetKind
    /// The model to draw; `nil` when a proxy is drawn.
    public let assetID: String?
    /// The request named another region's model and was refused.
    public let rejectedCrossRegion: Bool
    /// The proxy's size when ``assetID`` is `nil`.
    public let proxy: AndroidScene3DProxySize?
    /// Only a reviewed model of the region counts; a proxy never does.
    public let visualAcceptanceVerified: Bool

    public var isProxy: Bool { assetID == nil }
}

/// The asset table of one Android scene region. A Kansai four-track context
/// refuses every Taipei demo bridge, train and landmark and draws a
/// correctly sized proxy instead, marked as not visually accepted.
public struct AndroidScene3DAssetContext: Hashable, Sendable {
    public let region: AndroidScene3DRegion

    public init(region: AndroidScene3DRegion) {
        self.region = region
    }

    public static let taipeiDemo = AndroidScene3DAssetContext(region: .taipeiDemo)
    public static let kansaiQuad = AndroidScene3DAssetContext(region: .kansaiQuad)

    /// The model class of a proxy (no model).
    public static let proxyModelClass: UInt16 = 0

    /// A Kansai commuter car's proxy cross-section: 2.95 m wide (the
    /// wide-body standard of JR West's suburban EMUs), about 3.6 m to the
    /// roof.
    public static let kansaiCarProxyWidthMetres = 2.95
    public static let kansaiCarProxyHeightMetres = 3.6

    /// Every model the Android scene knows, each tagged with its region.
    /// The Taipei entries are the meshes of the Android Taipei pack and the
    /// procedural Taipei demo viaduct; Kansai has none yet, so it draws
    /// proxies.
    public static let catalog: [AndroidScene3DAssetEntry] = [
        AndroidScene3DAssetEntry(id: "taipei_landmarks", region: .taipeiDemo, kind: .landmark, visualAcceptanceVerified: true),
        AndroidScene3DAssetEntry(id: "taipei_demo_viaduct", region: .taipeiDemo, kind: .bridge, visualAcceptanceVerified: true),
        AndroidScene3DAssetEntry(id: "tymetro_2000_cab", region: .taipeiDemo, kind: .train, visualAcceptanceVerified: true),
        AndroidScene3DAssetEntry(id: "tymetro_2000_mid", region: .taipeiDemo, kind: .train, visualAcceptanceVerified: true),
        AndroidScene3DAssetEntry(id: "tymetro_1000_cab", region: .taipeiDemo, kind: .train, visualAcceptanceVerified: true),
        AndroidScene3DAssetEntry(id: "tymetro_1000_mid", region: .taipeiDemo, kind: .train, visualAcceptanceVerified: true),
        AndroidScene3DAssetEntry(id: "emu3000_cab", region: .taipeiDemo, kind: .train, visualAcceptanceVerified: true),
        AndroidScene3DAssetEntry(id: "emu3000_mid", region: .taipeiDemo, kind: .train, visualAcceptanceVerified: true),
    ]

    /// The models this region may draw.
    public var entries: [AndroidScene3DAssetEntry] {
        Self.catalog.filter { $0.region == region }
    }

    /// Whether this region may draw model `id`.
    public func allows(_ id: String) -> Bool {
        Self.catalog.contains { $0.id == id && $0.region == region }
    }

    /// Resolves a request for model `id` of `kind`: the model itself when it
    /// belongs to this region and is of that kind, otherwise a proxy of
    /// `proxy` size (refused as cross-region when `id` is another region's).
    public func resolve(
        _ id: String,
        kind: AndroidScene3DAssetKind,
        proxy: AndroidScene3DProxySize
    ) -> AndroidScene3DAssetResolution {
        if let entry = Self.catalog.first(where: { $0.id == id && $0.region == region && $0.kind == kind }) {
            return AndroidScene3DAssetResolution(
                requestedID: id, kind: kind, assetID: entry.id, rejectedCrossRegion: false,
                proxy: nil, visualAcceptanceVerified: entry.visualAcceptanceVerified
            )
        }
        let foreign = Self.catalog.contains { $0.id == id && $0.region != region }
        return AndroidScene3DAssetResolution(
            requestedID: id, kind: kind, assetID: nil, rejectedCrossRegion: foreign,
            proxy: proxy, visualAcceptanceVerified: false
        )
    }

    /// The model class a car of `role` draws with: 1 + the catalog index of
    /// the region's car model, or ``proxyModelClass`` when the region has
    /// none (Kansai, for now).
    public func trainModelClass(for role: RGCarRole) -> UInt16 {
        let wanted: String
        switch region {
        case .taipeiDemo:
            wanted = role == .middle ? "emu3000_mid" : "emu3000_cab"
        case .kansaiQuad:
            return Self.proxyModelClass
        }
        guard let index = Self.catalog.firstIndex(where: { $0.id == wanted && $0.region == region }) else {
            return Self.proxyModelClass
        }
        return UInt16(clamping: index + 1)
    }
}

// MARK: - Two-phase count + copy stream

/// Decision 1378: the versioned per-car pose stream. A caller first counts
/// (no buffer), then copies with the snapshot number the count gave; a copy
/// of another snapshot is refused, and a buffer too small says how many it
/// needs.
public enum QuadCarPoseStream {
    /// The record format of ``RGCarPoseHeaderV1`` and ``RGCarPose3DV1``.
    public static let version: UInt32 = 1

    /// Default gap between two car bodies, 0.6 m (world units).
    public static let defaultGap = 0.6 * Double(WorldCoordinate.unitsPerMetre)

    /// The rail-top lift of the old 8-float stream (`rg_world_trains_3d`),
    /// metres, applied once.
    public static var defaultRailLiftMetres: Double { Double(Scene3DBuilder.railLift) }

    /// What to sample.
    public struct Request: Hashable, Sendable {
        /// The trains drawn from this stream (the four-track ones). Every
        /// other train stays on the old 8-float stream.
        public let quadTrains: Set<TrainID>
        public let context: AndroidScene3DAssetContext
        /// The scene origin, world units.
        public let originX: Double
        public let originY: Double
        /// Gap between two car bodies, world units.
        public let gap: Double
        /// The single lift from track height to rail top, metres.
        public let railLiftMetres: Double

        public init(
            quadTrains: Set<TrainID>,
            context: AndroidScene3DAssetContext = .kansaiQuad,
            originX: Double,
            originY: Double,
            gap: Double = QuadCarPoseStream.defaultGap,
            railLiftMetres: Double = QuadCarPoseStream.defaultRailLiftMetres
        ) {
            self.quadTrains = quadTrains
            self.context = context
            self.originX = originX
            self.originY = originY
            self.gap = gap
            self.railLiftMetres = railLiftMetres
        }

        /// Whether any four-track train is asked for.
        public var isActive: Bool { !quadTrains.isEmpty }
    }

    /// How a query ended.
    public enum Status: Equatable, Sendable {
        /// Count phase (no buffer): `required` cars in snapshot `snapshotSeq`.
        case counted(required: Int, snapshotSeq: UInt64)
        /// `count` cars copied from snapshot `snapshotSeq`.
        case copied(count: Int, snapshotSeq: UInt64)
        /// The buffer holds fewer than `required`; nothing was copied.
        case insufficientCapacity(required: Int, snapshotSeq: UInt64)
        /// The copy named another snapshot (or none); nothing was written.
        case staleSnapshot(expected: UInt64?, current: UInt64)
    }

    /// One whole snapshot: its header and every car.
    public struct Snapshot: Equatable, Sendable {
        public let header: RGCarPoseHeaderV1
        public let poses: [RGCarPose3DV1]
    }

    /// Samples every enabled train's cars now. With no four-track train
    /// enabled this returns an empty snapshot without allocating.
    /// Decision 2349: each car stands as `cant`, what its rails were laid
    /// with, says of the track under its middle; level without.
    public static func snapshot(world: GameWorld, request: Request, cant: Map3DTrackCantField = Map3DTrackCantField()) -> Snapshot {
        let regionBits = UInt32(request.context.region.rawValue) << RGCarPoseHeaderV1.regionShift
        guard request.isActive else {
            var header = RGCarPoseHeaderV1(
                originX: request.originX, originY: request.originY,
                worldSeconds: world.clock.now.seconds, flags: regionBits
            )
            header.snapshotSeq = fingerprint(header: header, poses: [])
            return Snapshot(header: header, poses: [])
        }
        var poses: [RGCarPose3DV1] = []
        for train in world.trains where request.quadTrains.contains(train.id) {
            appendPoses(of: train, in: world, request: request, cant: cant, to: &poses)
        }
        var flags = RGCarPoseHeaderV1.flagQuadActive | regionBits
        if poses.contains(where: { $0.flags & RGCarPose3DV1.flagProxyModel != 0 }) {
            flags |= RGCarPoseHeaderV1.flagContainsProxyModels
        }
        var header = RGCarPoseHeaderV1(
            carCount: UInt32(clamping: poses.count),
            originX: request.originX, originY: request.originY,
            worldSeconds: world.clock.now.seconds, flags: flags
        )
        header.snapshotSeq = fingerprint(header: header, poses: poses)
        return Snapshot(header: header, poses: poses)
    }

    /// The two-phase protocol. Without `poses` it counts: writes the header
    /// and gives `.counted`. With `poses` it copies, but only for
    /// `expectedSnapshotSeq` equal to the current snapshot's (else
    /// `.staleSnapshot`, nothing written) and only when `poses` holds every
    /// car (else `.insufficientCapacity`, the header written for a retry).
    public static func query(
        world: GameWorld,
        request: Request,
        cant: Map3DTrackCantField = Map3DTrackCantField(),
        expectedSnapshotSeq: UInt64?,
        header: UnsafeMutablePointer<RGCarPoseHeaderV1>?,
        poses: UnsafeMutableBufferPointer<RGCarPose3DV1>?
    ) -> Status {
        let current = snapshot(world: world, request: request, cant: cant)
        let seq = current.header.snapshotSeq
        let required = current.poses.count
        guard let poses else {
            header?.pointee = current.header
            return .counted(required: required, snapshotSeq: seq)
        }
        guard let expectedSnapshotSeq, expectedSnapshotSeq == seq else {
            return .staleSnapshot(expected: expectedSnapshotSeq, current: seq)
        }
        header?.pointee = current.header
        guard poses.count >= required else {
            return .insufficientCapacity(required: required, snapshotSeq: seq)
        }
        for (index, pose) in current.poses.enumerated() {
            poses[index] = pose
        }
        return .copied(count: required, snapshotSeq: seq)
    }

    /// The trains this stream draws in `world`: the old 8-float stream's
    /// renderer skips these IDs so no train is drawn twice.
    public static func legacyTrainIDsToSkip(world: GameWorld, request: Request) -> Set<Int32> {
        guard request.isActive else { return [] }
        var skipped: Set<Int32> = []
        for train in world.trains where request.quadTrains.contains(train.id) && train.position != nil {
            skipped.insert(Int32(clamping: train.id.rawValue))
        }
        return skipped
    }

    // MARK: Sampling one train

    static func appendPoses(of train: Train, in world: GameWorld, request: Request, cant: Map3DTrackCantField, to poses: inout [RGCarPose3DV1]) {
        guard let position = train.position, let location = world.location(of: position) else { return }
        let body = world.bodyPath(of: train.id).map(QuadCarSampler.Point.init)
        guard !body.isEmpty, train.cars > 0, train.carPitch > 0 else { return }
        let pitch = Double(train.carPitch)
        let count = train.cars
        // Car 0's centre stands at the head (``Train/length`` runs from the
        // first car's centre to the last's): the nose is half a car ahead.
        let lead = pitch / 2
        let heading = (x: Double(location.direction.dx), y: Double(location.direction.dy))
        guard let spine = QuadCarSampler.Spine.extended(body: body, heading: heading, lead: lead, needed: Double(count) * pitch) else { return }
        let cars = QuadCarSampler.uniform(spine: spine, count: count, carLength: pitch, gap: request.gap)
        guard !cars.isEmpty else { return }

        let tunnels = TunnelMap(train: train, position: position, world: world)
        let reversed: Bool
        switch position {
        case .onEdge(let traversal, _):
            reversed = traversal.direction == .backward
        }
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let trainID = Int32(clamping: train.id.rawValue)
        for car in cars {
            let role = QuadCarSampler.role(of: car.carIndex, count: count)
            let modelClass = request.context.trainModelClass(for: role)
            var flags: UInt16 = 0
            if role == .cabRear { flags |= RGCarPose3DV1.flagModelFlipped }
            if reversed { flags |= RGCarPose3DV1.flagReversedTravel }
            if modelClass == AndroidScene3DAssetContext.proxyModelClass { flags |= RGCarPose3DV1.flagProxyModel }
            flags |= RGCarPose3DV1.cantFlags(cant.lean(
                x: (car.front.x + car.back.x) / 2, y: (car.front.y + car.back.y) / 2, z: (car.front.z + car.back.z) / 2,
                dx: car.front.x - car.back.x, dy: car.front.y - car.back.y))
            let frontHidden = tunnels.isTunnel(atBodyChainage: car.frontChainage - lead)
            let backHidden = tunnels.isTunnel(atBodyChainage: car.backChainage - lead)
            let visibility: RGTunnelVisibility = frontHidden && backHidden ? .hidden : (frontHidden || backHidden ? .partial : .visible)
            poses.append(RGCarPose3DV1(
                trainID: trainID,
                carIndex: UInt16(clamping: car.carIndex),
                carRole: role,
                tunnelVisibility: visibility,
                modelClass: modelClass,
                flags: flags,
                frontX: Float((car.front.x - request.originX) / metre),
                frontY: Float(car.front.z / metre + request.railLiftMetres),
                frontZ: Float((car.front.y - request.originY) / metre),
                backX: Float((car.back.x - request.originX) / metre),
                backY: Float(car.back.z / metre + request.railLiftMetres),
                backZ: Float((car.back.y - request.originY) / metre)
            ))
        }
    }

    /// Which body chainages of a train lie in a tunnel: the head's edge from
    /// its offset back to its start, then each trail edge in order (the walk
    /// `GameWorld.bodyPath(of:)` makes).
    struct TunnelMap {
        struct Piece {
            let start: Double
            let end: Double
            let edge: TrackEdge
            let forward: Bool
            /// The traversal offset at `start`; it falls as chainage grows.
            let offsetAtStart: Double
        }

        var pieces: [Piece] = []

        init(train: Train, position: TrainPosition, world: GameWorld) {
            switch position {
            case .onEdge(let traversal, let offset):
                guard let headEdge = world.network.edge(traversal.edge) else { return }
                pieces.append(Piece(
                    start: 0, end: Double(offset), edge: headEdge,
                    forward: traversal.direction == .forward, offsetAtStart: Double(offset)
                ))
                var node = headEdge.start(of: traversal.direction)
                var cumulative = Double(offset)
                for id in train.trailEdges {
                    guard let edge = world.network.edge(id), let leaving = edge.traversal(leaving: node) else { break }
                    let behind = leaving.reversed
                    let length = Double(edge.length)
                    pieces.append(Piece(
                        start: cumulative, end: cumulative + length, edge: edge,
                        forward: behind.direction == .forward, offsetAtStart: length
                    ))
                    cumulative += length
                    node = edge.start(of: behind.direction)
                }
            }
        }

        /// Whether body chainage `chainage` (0 at the head, growing toward
        /// the tail) is underground; beyond either end the nearest edge
        /// answers.
        func isTunnel(atBodyChainage chainage: Double) -> Bool {
            guard let last = pieces.last else { return false }
            let piece = pieces.first(where: { chainage <= $0.end }) ?? last
            let c = min(max(chainage, piece.start), piece.end)
            let traversalOffset = piece.offsetAtStart - (c - piece.start)
            let length = Double(piece.edge.length)
            let along = piece.forward ? traversalOffset : length - traversalOffset
            let distance = Int64(min(max(along, 0), length).rounded())
            let spans = piece.edge.sectionSpans
            for span in spans where distance >= span.start && distance <= span.end {
                return span.kind == .tunnel
            }
            return spans.first?.kind == .tunnel
        }
    }

    // MARK: Snapshot number

    /// A deterministic 64-bit FNV-1a fingerprint of the snapshot's content
    /// (never Swift's per-process seeded hashing); never 0, so 0 can mean "none" on
    /// the C side.
    static func fingerprint(header: RGCarPoseHeaderV1, poses: [RGCarPose3DV1]) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            var v = value
            for _ in 0..<8 {
                hash ^= v & 0xFF
                hash = hash &* 0x0000_0100_0000_01B3
                v >>= 8
            }
        }
        mix(UInt64(header.version))
        mix(UInt64(header.carCount))
        mix(header.originX.bitPattern)
        mix(header.originY.bitPattern)
        mix(UInt64(bitPattern: header.worldSeconds))
        mix(UInt64(header.flags))
        for pose in poses {
            mix(UInt64(UInt32(bitPattern: pose.trainID)))
            let low: UInt64 = UInt64(pose.carIndex) | (UInt64(pose.carRole) << 16) | (UInt64(pose.tunnelVisibility) << 24)
            let high: UInt64 = (UInt64(pose.modelClass) << 32) | (UInt64(pose.flags) << 48)
            mix(low | high)
            mix(UInt64(pose.frontX.bitPattern) | (UInt64(pose.frontY.bitPattern) << 32))
            mix(UInt64(pose.frontZ.bitPattern) | (UInt64(pose.backX.bitPattern) << 32))
            mix(UInt64(pose.backY.bitPattern) | (UInt64(pose.backZ.bitPattern) << 32))
        }
        return hash == 0 ? 1 : hash
    }
}

// MARK: - C ABI export

/// `rg_world_car_poses_3d_v1` status: a bad handle or region.
public let carPoses3DStatusInvalid: Int32 = 0
/// Counted (no buffer) or copied.
public let carPoses3DStatusOK: Int32 = 1
/// The buffer is too small; `outRequired` says how many cars to make room for.
public let carPoses3DStatusInsufficientCapacity: Int32 = 2
/// The copy named another snapshot; count again.
public let carPoses3DStatusStale: Int32 = 3

/// Decision 1378: per-car poses of the four-track trains `quadTrainIDs`
/// (`quadTrainCount` of them) in the scene of `region`
/// (``AndroidScene3DRegion``). With `outPoses == nil` it counts: writes the
/// 48-byte header to `outHeader`, the cars to `outRequired` and the snapshot
/// number to `outSnapshotSeq`. With `outPoses` (36 bytes a car,
/// `poseCapacity` of them) it copies, only for `expectedSnapshotSeq` equal
/// to the current snapshot's (0 is never one). No four-track train: 0 cars,
/// nothing allocated. Not yet declared in `GameCoreC.h` or registered with
/// JNI (decision 1378's next step).
@c(rg_world_car_poses_3d_v1)
public func worldCarPoses3DV1(
    _ handle: UnsafeMutableRawPointer?,
    _ quadTrainIDs: UnsafePointer<Int32>?,
    _ quadTrainCount: Int32,
    _ region: Int32,
    _ expectedSnapshotSeq: UInt64,
    _ outHeader: UnsafeMutableRawPointer?,
    _ outPoses: UnsafeMutableRawPointer?,
    _ poseCapacity: Int32,
    _ outRequired: UnsafeMutablePointer<Int32>?,
    _ outSnapshotSeq: UnsafeMutablePointer<UInt64>?
) -> Int32 {
    guard let box = WorldBox.from(handle),
          region >= 0, region <= Int32(UInt8.max),
          let scene = AndroidScene3DRegion(rawValue: UInt8(region)) else { return carPoses3DStatusInvalid }
    var trains: Set<TrainID> = []
    if let quadTrainIDs, quadTrainCount > 0 {
        for index in 0..<Int(quadTrainCount) {
            trains.insert(TrainID(rawValue: Int(quadTrainIDs[index])))
        }
    }
    let request = QuadCarPoseStream.Request(
        quadTrains: trains,
        context: AndroidScene3DAssetContext(region: scene),
        originX: box.sceneOrigin.x,
        originY: box.sceneOrigin.y
    )
    var header = RGCarPoseHeaderV1()
    let buffer: UnsafeMutableBufferPointer<RGCarPose3DV1>? = outPoses.map {
        let capacity = max(0, Int(poseCapacity))
        return UnsafeMutableBufferPointer(start: $0.bindMemory(to: RGCarPose3DV1.self, capacity: capacity), count: capacity)
    }
    let status = QuadCarPoseStream.query(
        world: box.world,
        request: request,
        cant: box.drawnTrackCant,
        expectedSnapshotSeq: expectedSnapshotSeq == 0 ? nil : expectedSnapshotSeq,
        header: &header,
        poses: buffer
    )
    switch status {
    case .counted(let required, let seq), .copied(let required, let seq):
        outHeader?.bindMemory(to: RGCarPoseHeaderV1.self, capacity: 1).pointee = header
        outRequired?.pointee = Int32(clamping: required)
        outSnapshotSeq?.pointee = seq
        return carPoses3DStatusOK
    case .insufficientCapacity(let required, let seq):
        outHeader?.bindMemory(to: RGCarPoseHeaderV1.self, capacity: 1).pointee = header
        outRequired?.pointee = Int32(clamping: required)
        outSnapshotSeq?.pointee = seq
        return carPoses3DStatusInsufficientCapacity
    case .staleSnapshot(_, let current):
        outSnapshotSeq?.pointee = current
        return carPoses3DStatusStale
    }
}
