import Foundation

// Decision 1512 (MAP3D-CITY-DENSE-LOD-GPU-BATCH-SPEC): the contract for the
// dense city blocks of the 3D map: which of four distance tiers a building
// is drawn at (with a hysteresis band so a slow camera does not make it
// pop), how a frame's visible instances are merged into instanced draws in
// three strictly ordered passes, how many bytes the triple-buffered
// instance ring takes, and the per-frame draw call, triangle and ring
// budget of four device memory classes.
//
// Everything is an integer: metres, bytes, instances, triangles and
// permille. Nothing here is wired to the renderer yet; `Map3DSceneBudget`,
// `Map3DStreaming`, `Map3DBoxInstances` and the app's `Map3DMetalView`
// keep doing what they do. The values marked `gameDefault` were not
// measured on a device's Metal frame and are listed by
// `tools/map3d-preview/city_dense_lod_batch_audit.py --pending`.

/// The four distance tiers of a dense city building.
public enum Map3DCityDenseLODTier: String, Sendable, Equatable, Codable, CaseIterable {
    /// Roof equipment, balconies and facade detail: `0 ..< 350 m`.
    case nearDetailed
    /// Merged facades and a simplified roof: `350 ..< 1_100 m`.
    case midSimplified
    /// The bare massing box, its silhouette only: `1_100 ..< 2_800 m`.
    case farMassingBox
    /// Not drawn: from `2_800 m` (a hero landmark from `4_200 m`).
    case culled

    /// Nearest first.
    public var rank: Int {
        switch self {
        case .nearDetailed: 0
        case .midSimplified: 1
        case .farMassingBox: 2
        case .culled: 3
        }
    }
}

/// The three passes a frame draws, in this order; no batch crosses them.
public enum Map3DCityDenseRenderPass: String, Sendable, Equatable, Codable, CaseIterable {
    /// Opaque buildings, ground and station structures.
    case opaqueStructure
    /// Train cars and their door animation.
    case rollingStock
    /// Translucent glass, glow and water reflection, drawn last.
    case transparentGlass

    public var rank: Int {
        switch self {
        case .opaqueStructure: 0
        case .rollingStock: 1
        case .transparentGlass: 2
        }
    }
}

/// The device memory classes the frame budget is set for.
public enum Map3DCityDenseDeviceClass: String, Sendable, Equatable, Codable, CaseIterable {
    case gb4
    case gb6
    case gb8
    case gb12Plus
}

/// What the frame budget gate says of a frame.
public enum Map3DCityDenseBudgetVerdict: String, Sendable, Equatable, Codable, CaseIterable {
    /// At or under every soft limit and the ring's hard limit.
    case withinBudget
    /// Over a soft limit, under every hard limit: bias the LOD farther.
    case throttleLodBias
    /// Over a hard limit: fall back to massing boxes.
    case exceededForceBoxFallback
}

/// The downgrade ladder, in the order it is climbed.
public enum Map3DCityDenseDowngradeStep: String, Sendable, Equatable, Codable, CaseIterable {
    /// Opaque buildings at `midSimplified` are drawn as `farMassingBox`.
    case demoteMidToFarMassing
    /// The near radius shrinks to ``Map3DCityDenseLODBatchRegistry/shrunkNearRadiusMeters``;
    /// opaque buildings past it are drawn as `farMassingBox`.
    case shrinkNearRadius
    /// Every opaque building still drawn is drawn as `farMassingBox`.
    case forceBoxFallback
}

/// Where a constant's value comes from.
public enum Map3DCityDenseValueKind: String, Sendable, Equatable, Codable, CaseIterable {
    /// Follows from arithmetic or a data layout; no measurement moves it.
    case exactMath
    /// The game's choice, not yet measured on a device's Metal frame.
    case gameDefault
}

/// One named constant of the contract.
public struct Map3DCityDenseConstant: Sendable, Equatable, Codable {
    public var name: String
    public var value: Int
    public var unit: String
    public var kind: Map3DCityDenseValueKind
    public var note: String

    public init(name: String, value: Int, unit: String, kind: Map3DCityDenseValueKind, note: String) {
        self.name = name
        self.value = value
        self.unit = unit
        self.kind = kind
        self.note = note
    }
}

/// One device class's per-frame limits (all `gameDefault`).
public struct Map3DCityDenseDeviceBudget: Sendable, Equatable, Codable {
    public var deviceClass: Map3DCityDenseDeviceClass
    public var maxDrawCallsSoft: Int
    public var maxDrawCallsHard: Int
    public var maxTrianglesSoft: Int
    public var maxTrianglesHard: Int
    /// All three ring slots together, in bytes.
    public var maxInstanceRingBytesHard: Int

    public init(deviceClass: Map3DCityDenseDeviceClass, maxDrawCallsSoft: Int, maxDrawCallsHard: Int,
                maxTrianglesSoft: Int, maxTrianglesHard: Int, maxInstanceRingBytesHard: Int) {
        self.deviceClass = deviceClass
        self.maxDrawCallsSoft = maxDrawCallsSoft
        self.maxDrawCallsHard = maxDrawCallsHard
        self.maxTrianglesSoft = maxTrianglesSoft
        self.maxTrianglesHard = maxTrianglesHard
        self.maxInstanceRingBytesHard = maxInstanceRingBytesHard
    }
}

/// A group of identical instances in view: one mesh, one material bucket,
/// one distance from the camera.
public struct Map3DCityDenseInstanceGroup: Sendable, Equatable, Codable {
    public var pass: Map3DCityDenseRenderPass
    public var meshAssetID: Int
    /// Its pass is `materialBucketID / materialBucketPassSpan`
    /// (0 opaque, 1 rolling stock, 2 transparent).
    public var materialBucketID: Int
    public var distanceMeters: Int
    /// The tier it was drawn at last frame; `nil` when it just came into view.
    public var previousTier: Map3DCityDenseLODTier?
    public var isHeroLandmark: Bool
    public var instanceCount: Int
    /// Triangles of one instance at each drawn tier.
    public var trianglesNear: Int
    public var trianglesMid: Int
    public var trianglesFar: Int

    public init(pass: Map3DCityDenseRenderPass, meshAssetID: Int, materialBucketID: Int, distanceMeters: Int,
                previousTier: Map3DCityDenseLODTier?, isHeroLandmark: Bool, instanceCount: Int,
                trianglesNear: Int, trianglesMid: Int, trianglesFar: Int) {
        self.pass = pass
        self.meshAssetID = meshAssetID
        self.materialBucketID = materialBucketID
        self.distanceMeters = distanceMeters
        self.previousTier = previousTier
        self.isHeroLandmark = isHeroLandmark
        self.instanceCount = instanceCount
        self.trianglesNear = trianglesNear
        self.trianglesMid = trianglesMid
        self.trianglesFar = trianglesFar
    }

    /// Triangles of one instance at `tier` (0 when culled).
    public func trianglesPerInstance(at tier: Map3DCityDenseLODTier) -> Int {
        switch tier {
        case .nearDetailed: trianglesNear
        case .midSimplified: trianglesMid
        case .farMassingBox: trianglesFar
        case .culled: 0
        }
    }
}

/// A representative camera view of a dense city (or of one rule).
public struct Map3DCityDenseViewScenario: Sendable, Equatable, Codable {
    public var id: String
    public var slug: String
    public var title: String
    public var deviceClass: Map3DCityDenseDeviceClass
    /// Draw calls and triangles of what this contract does not batch:
    /// terrain chunks, roads, track, sky and the interface.
    public var fixedDrawCalls: Int
    public var fixedTriangles: Int
    public var groups: [Map3DCityDenseInstanceGroup]
    /// ``Map3DCityDenseLODBatchEngine/summary(of:)`` of its run, verbatim.
    public var expected: String

    public init(id: String, slug: String, title: String, deviceClass: Map3DCityDenseDeviceClass,
                fixedDrawCalls: Int, fixedTriangles: Int, groups: [Map3DCityDenseInstanceGroup], expected: String) {
        self.id = id
        self.slug = slug
        self.title = title
        self.deviceClass = deviceClass
        self.fixedDrawCalls = fixedDrawCalls
        self.fixedTriangles = fixedTriangles
        self.groups = groups
        self.expected = expected
    }
}

/// What a standard verification case checks.
public enum Map3DCityDenseCaseKind: String, Sendable, Equatable, Codable, CaseIterable {
    case lodTier
    case batchSplit
    case ringBytes
    case crossPassMix
    case budgetGate
}

/// One standard verification case. Each kind reads only its own inputs:
/// `lodTier` the distance, previous tier and hero flag; `batchSplit`,
/// `ringBytes` and `crossPassMix` one group of `instanceCount` at the
/// distance, in `pass` with `materialBucketID`; `budgetGate` the device,
/// draw calls, triangles and ring bytes.
public struct Map3DCityDenseVerificationCase: Sendable, Equatable, Codable {
    public var id: String
    public var title: String
    public var kind: Map3DCityDenseCaseKind
    public var distanceMeters: Int
    public var previousTier: Map3DCityDenseLODTier?
    public var isHeroLandmark: Bool
    public var pass: Map3DCityDenseRenderPass
    public var materialBucketID: Int
    public var instanceCount: Int
    public var deviceClass: Map3DCityDenseDeviceClass
    public var drawCalls: Int
    public var triangles: Int
    public var ringBytes: Int
    /// ``Map3DCityDenseLODBatchEngine/outcome(of:)``, verbatim.
    public var expected: String

    public init(id: String, title: String, kind: Map3DCityDenseCaseKind, distanceMeters: Int,
                previousTier: Map3DCityDenseLODTier?, isHeroLandmark: Bool, pass: Map3DCityDenseRenderPass,
                materialBucketID: Int, instanceCount: Int, deviceClass: Map3DCityDenseDeviceClass,
                drawCalls: Int, triangles: Int, ringBytes: Int, expected: String) {
        self.id = id
        self.title = title
        self.kind = kind
        self.distanceMeters = distanceMeters
        self.previousTier = previousTier
        self.isHeroLandmark = isHeroLandmark
        self.pass = pass
        self.materialBucketID = materialBucketID
        self.instanceCount = instanceCount
        self.deviceClass = deviceClass
        self.drawCalls = drawCalls
        self.triangles = triangles
        self.ringBytes = ringBytes
        self.expected = expected
    }
}

/// The constants, device budgets, scenarios and cases of decision 1512.
public enum Map3DCityDenseLODBatchRegistry {
    // MARK: LOD distances (metres)

    public static let nearDetailedMaxMeters = 350
    public static let midSimplifiedMaxMeters = 1_100
    public static let farMassingMaxMeters = 2_800
    public static let lodHysteresisMeters = 35
    public static let heroLandmarkReachPermille = 1_500
    public static let heroLandmarkCullMeters = 4_200
    public static let shrunkNearRadiusPermille = 500
    public static let shrunkNearRadiusMeters = 175

    // MARK: Instances and the ring (bytes)

    public static let maxInstancesPerBatch = 1_024
    public static let instanceStrideBytes = 64
    public static let ringPageAlignmentBytes = 4_096
    public static let instancesPerPage = 64
    public static let fullBatchBytes = 65_536
    public static let tripleBufferSlotCount = 3

    // MARK: Conventions

    public static let permilleBase = 1_000
    public static let materialBucketPassSpan = 1_000

    public static let constants: [Map3DCityDenseConstant] = [
        .init(name: "nearDetailedMaxMeters", value: nearDetailedMaxMeters, unit: "m", kind: .gameDefault, note: "nearDetailed ends here"),
        .init(name: "midSimplifiedMaxMeters", value: midSimplifiedMaxMeters, unit: "m", kind: .gameDefault, note: "midSimplified ends here"),
        .init(name: "farMassingMaxMeters", value: farMassingMaxMeters, unit: "m", kind: .gameDefault, note: "farMassingBox ends here; culled from it"),
        .init(name: "lodHysteresisMeters", value: lodHysteresisMeters, unit: "m", kind: .gameDefault, note: "a tier is kept within this of its range"),
        .init(name: "heroLandmarkReachPermille", value: heroLandmarkReachPermille, unit: "permille", kind: .gameDefault, note: "a hero landmark's cull distance over farMassingMaxMeters"),
        .init(name: "heroLandmarkCullMeters", value: heroLandmarkCullMeters, unit: "m", kind: .exactMath, note: "farMassingMaxMeters x heroLandmarkReachPermille / permilleBase"),
        .init(name: "shrunkNearRadiusPermille", value: shrunkNearRadiusPermille, unit: "permille", kind: .gameDefault, note: "the near radius after shrinkNearRadius"),
        .init(name: "shrunkNearRadiusMeters", value: shrunkNearRadiusMeters, unit: "m", kind: .exactMath, note: "nearDetailedMaxMeters x shrunkNearRadiusPermille / permilleBase"),
        .init(name: "maxInstancesPerBatch", value: maxInstancesPerBatch, unit: "instances", kind: .gameDefault, note: "a merged key past it splits"),
        .init(name: "instanceStrideBytes", value: instanceStrideBytes, unit: "B", kind: .exactMath, note: "a 4 x 4 Float32 matrix, 16 x 4 B"),
        .init(name: "ringPageAlignmentBytes", value: ringPageAlignmentBytes, unit: "B", kind: .gameDefault, note: "each batch starts on this boundary"),
        .init(name: "instancesPerPage", value: instancesPerPage, unit: "instances", kind: .exactMath, note: "ringPageAlignmentBytes / instanceStrideBytes"),
        .init(name: "fullBatchBytes", value: fullBatchBytes, unit: "B", kind: .exactMath, note: "maxInstancesPerBatch x instanceStrideBytes, a whole number of pages"),
        .init(name: "tripleBufferSlotCount", value: tripleBufferSlotCount, unit: "slots", kind: .gameDefault, note: "frames in flight the ring holds"),
        .init(name: "permilleBase", value: permilleBase, unit: "permille", kind: .exactMath, note: "1000 permille is one"),
        .init(name: "materialBucketPassSpan", value: materialBucketPassSpan, unit: "id", kind: .gameDefault, note: "material bucket numbering per pass, to align with the material table"),
    ]

    // MARK: Device budgets (all gameDefault)

    public static let deviceBudgets: [Map3DCityDenseDeviceBudget] = [
        .init(deviceClass: .gb4, maxDrawCallsSoft: 220, maxDrawCallsHard: 300, maxTrianglesSoft: 350_000, maxTrianglesHard: 500_000, maxInstanceRingBytesHard: 4_194_304),
        .init(deviceClass: .gb6, maxDrawCallsSoft: 320, maxDrawCallsHard: 420, maxTrianglesSoft: 550_000, maxTrianglesHard: 800_000, maxInstanceRingBytesHard: 6_291_456),
        .init(deviceClass: .gb8, maxDrawCallsSoft: 450, maxDrawCallsHard: 600, maxTrianglesSoft: 850_000, maxTrianglesHard: 1_200_000, maxInstanceRingBytesHard: 8_388_608),
        .init(deviceClass: .gb12Plus, maxDrawCallsSoft: 600, maxDrawCallsHard: 800, maxTrianglesSoft: 1_200_000, maxTrianglesHard: 1_800_000, maxInstanceRingBytesHard: 12_582_912),
    ]

    /// The budget of `deviceClass`.
    public static func budget(for deviceClass: Map3DCityDenseDeviceClass) -> Map3DCityDenseDeviceBudget {
        deviceBudgets.first { $0.deviceClass == deviceClass } ?? deviceBudgets[0]
    }

    /// The pass a material bucket belongs to; `nil` past the last pass.
    public static func pass(ofMaterialBucket id: Int) -> Map3DCityDenseRenderPass? {
        guard id >= 0 else { return nil }
        let index = id / materialBucketPassSpan
        return Map3DCityDenseRenderPass.allCases.first { $0.rank == index }
    }

    // MARK: The 12 view scenarios

    public static let scenarios: [Map3DCityDenseViewScenario] = [
        Map3DCityDenseViewScenario(
            id: "S01", slug: "tokyo-shinjuku-marunouchi", title: "東京新宿／丸之內超高密摩天群", deviceClass: .gb8,
            fixedDrawCalls: 260, fixedTriangles: 320_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 101, materialBucketID: 11, distanceMeters: 260, previousTier: nil, isHeroLandmark: false, instanceCount: 24, trianglesNear: 5_200, trianglesMid: 900, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 102, materialBucketID: 12, distanceMeters: 620, previousTier: nil, isHeroLandmark: false, instanceCount: 70, trianglesNear: 4_800, trianglesMid: 860, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 103, materialBucketID: 11, distanceMeters: 1_450, previousTier: nil, isHeroLandmark: false, instanceCount: 380, trianglesNear: 2_400, trianglesMid: 420, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 104, materialBucketID: 13, distanceMeters: 300, previousTier: nil, isHeroLandmark: false, instanceCount: 160, trianglesNear: 900, trianglesMid: 180, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 105, materialBucketID: 14, distanceMeters: 1_800, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .rollingStock, meshAssetID: 121, materialBucketID: 1_001, distanceMeters: 410, previousTier: nil, isHeroLandmark: false, instanceCount: 22, trianglesNear: 3_200, trianglesMid: 820, trianglesFar: 40),
                .init(pass: .transparentGlass, meshAssetID: 131, materialBucketID: 2_001, distanceMeters: 260, previousTier: nil, isHeroLandmark: false, instanceCount: 24, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
                .init(pass: .transparentGlass, meshAssetID: 132, materialBucketID: 2_002, distanceMeters: 3_100, previousTier: nil, isHeroLandmark: false, instanceCount: 300, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
            ],
            expected: "tiers=near:208,mid:92,far:381,culled:300;batches=7;drawCalls=267;triangles=677000;frameBytes=61440;ringBytes=184320;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=267;finalTriangles=677000;finalRingBytes=184320"
        ),
        Map3DCityDenseViewScenario(
            id: "S02", slug: "osaka-umeda-namba", title: "大阪梅田／難波高密複合樞紐", deviceClass: .gb8,
            fixedDrawCalls: 250, fixedTriangles: 300_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 201, materialBucketID: 21, distanceMeters: 1_300, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 202, materialBucketID: 22, distanceMeters: 280, previousTier: nil, isHeroLandmark: false, instanceCount: 30, trianglesNear: 5_000, trianglesMid: 900, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 203, materialBucketID: 23, distanceMeters: 900, previousTier: nil, isHeroLandmark: false, instanceCount: 300, trianglesNear: 2_000, trianglesMid: 380, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 204, materialBucketID: 24, distanceMeters: 180, previousTier: nil, isHeroLandmark: false, instanceCount: 140, trianglesNear: 1_100, trianglesMid: 220, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 205, materialBucketID: 25, distanceMeters: 2_200, previousTier: nil, isHeroLandmark: false, instanceCount: 900, trianglesNear: 1_600, trianglesMid: 300, trianglesFar: 10),
                .init(pass: .rollingStock, meshAssetID: 221, materialBucketID: 1_002, distanceMeters: 260, previousTier: nil, isHeroLandmark: false, instanceCount: 16, trianglesNear: 3_200, trianglesMid: 820, trianglesFar: 40),
                .init(pass: .transparentGlass, meshAssetID: 231, materialBucketID: 2_003, distanceMeters: 280, previousTier: nil, isHeroLandmark: false, instanceCount: 30, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
            ],
            expected: "tiers=near:216,mid:300,far:901,culled:0;batches=7;drawCalls=257;triangles=785800;frameBytes=110592;ringBytes=331776;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=257;finalTriangles=785800;finalRingBytes=331776"
        ),
        Map3DCityDenseViewScenario(
            id: "S03", slug: "nagoya-station-sakae", title: "名古屋車站與榮商圈", deviceClass: .gb6,
            fixedDrawCalls: 210, fixedTriangles: 240_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 301, materialBucketID: 31, distanceMeters: 450, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 302, materialBucketID: 32, distanceMeters: 700, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 4_800, trianglesMid: 860, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 303, materialBucketID: 33, distanceMeters: 1_600, previousTier: nil, isHeroLandmark: false, instanceCount: 400, trianglesNear: 2_000, trianglesMid: 400, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 304, materialBucketID: 34, distanceMeters: 200, previousTier: nil, isHeroLandmark: false, instanceCount: 120, trianglesNear: 1_400, trianglesMid: 260, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 305, materialBucketID: 35, distanceMeters: 2_900, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .rollingStock, meshAssetID: 321, materialBucketID: 1_003, distanceMeters: 330, previousTier: nil, isHeroLandmark: false, instanceCount: 12, trianglesNear: 3_000, trianglesMid: 800, trianglesFar: 40),
                .init(pass: .transparentGlass, meshAssetID: 331, materialBucketID: 2_004, distanceMeters: 700, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
            ],
            expected: "tiers=near:132,mid:81,far:401,culled:0;batches=7;drawCalls=217;triangles=497200;frameBytes=57344;ringBytes=172032;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=217;finalTriangles=497200;finalRingBytes=172032"
        ),
        Map3DCityDenseViewScenario(
            id: "S04", slug: "taipei-xinyi-main-station", title: "台北信義／台北車站高密街廓", deviceClass: .gb6,
            fixedDrawCalls: 230, fixedTriangles: 260_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 401, materialBucketID: 41, distanceMeters: 2_600, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 402, materialBucketID: 42, distanceMeters: 520, previousTier: nil, isHeroLandmark: false, instanceCount: 60, trianglesNear: 5_200, trianglesMid: 900, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 403, materialBucketID: 43, distanceMeters: 150, previousTier: nil, isHeroLandmark: false, instanceCount: 1, trianglesNear: 24_000, trianglesMid: 4_800, trianglesFar: 60),
                .init(pass: .opaqueStructure, meshAssetID: 404, materialBucketID: 44, distanceMeters: 260, previousTier: nil, isHeroLandmark: false, instanceCount: 220, trianglesNear: 1_200, trianglesMid: 240, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 405, materialBucketID: 45, distanceMeters: 1_900, previousTier: nil, isHeroLandmark: false, instanceCount: 1_400, trianglesNear: 1_400, trianglesMid: 280, trianglesFar: 10),
                .init(pass: .rollingStock, meshAssetID: 421, materialBucketID: 1_004, distanceMeters: 120, previousTier: nil, isHeroLandmark: false, instanceCount: 10, trianglesNear: 3_200, trianglesMid: 820, trianglesFar: 40),
                .init(pass: .transparentGlass, meshAssetID: 431, materialBucketID: 2_005, distanceMeters: 520, previousTier: nil, isHeroLandmark: false, instanceCount: 60, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
            ],
            expected: "tiers=near:231,mid:120,far:1401,culled:0;batches=8;drawCalls=238;triangles=652000;frameBytes=126976;ringBytes=380928;rejected=0;verdict=throttleLodBias;applied=demoteMidToFarMassing,shrinkNearRadius;final=withinBudget;finalDrawCalls=238;finalTriangles=336800;finalRingBytes=380928"
        ),
        Map3DCityDenseViewScenario(
            id: "S05", slug: "taichung-seventh-redevelopment", title: "台中七期重劃區", deviceClass: .gb6,
            fixedDrawCalls: 170, fixedTriangles: 180_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 501, materialBucketID: 51, distanceMeters: 900, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 502, materialBucketID: 52, distanceMeters: 400, previousTier: nil, isHeroLandmark: false, instanceCount: 50, trianglesNear: 4_400, trianglesMid: 820, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 502, materialBucketID: 52, distanceMeters: 620, previousTier: nil, isHeroLandmark: false, instanceCount: 30, trianglesNear: 4_400, trianglesMid: 820, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 503, materialBucketID: 53, distanceMeters: 240, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 1_800, trianglesMid: 360, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 504, materialBucketID: 52, distanceMeters: 1_800, previousTier: nil, isHeroLandmark: false, instanceCount: 160, trianglesNear: 4_400, trianglesMid: 820, trianglesFar: 10),
                .init(pass: .rollingStock, meshAssetID: 521, materialBucketID: 1_005, distanceMeters: 1_400, previousTier: nil, isHeroLandmark: false, instanceCount: 8, trianglesNear: 2_800, trianglesMid: 760, trianglesFar: 40),
                .init(pass: .transparentGlass, meshAssetID: 531, materialBucketID: 2_006, distanceMeters: 400, previousTier: nil, isHeroLandmark: false, instanceCount: 50, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
            ],
            expected: "tiers=near:40,mid:131,far:168,culled:0;batches=6;drawCalls=176;triangles=334520;frameBytes=36864;ringBytes=110592;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=176;finalTriangles=334520;finalRingBytes=110592"
        ),
        Map3DCityDenseViewScenario(
            id: "S06", slug: "hong-kong-central-yau-tsim-mong", title: "香港維港中環／油尖旺超高密高樓群", deviceClass: .gb12Plus,
            fixedDrawCalls: 320, fixedTriangles: 420_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 601, materialBucketID: 61, distanceMeters: 900, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 602, materialBucketID: 62, distanceMeters: 320, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 5_600, trianglesMid: 980, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 603, materialBucketID: 63, distanceMeters: 1_200, previousTier: nil, isHeroLandmark: false, instanceCount: 520, trianglesNear: 2_600, trianglesMid: 500, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 604, materialBucketID: 64, distanceMeters: 700, previousTier: nil, isHeroLandmark: false, instanceCount: 900, trianglesNear: 1_800, trianglesMid: 360, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 605, materialBucketID: 65, distanceMeters: 240, previousTier: nil, isHeroLandmark: false, instanceCount: 180, trianglesNear: 900, trianglesMid: 200, trianglesFar: 10),
                .init(pass: .rollingStock, meshAssetID: 621, materialBucketID: 1_006, distanceMeters: 380, previousTier: nil, isHeroLandmark: false, instanceCount: 16, trianglesNear: 3_000, trianglesMid: 800, trianglesFar: 40),
                .init(pass: .transparentGlass, meshAssetID: 631, materialBucketID: 2_007, distanceMeters: 600, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 300, trianglesMid: 80, trianglesFar: 10),
                .init(pass: .transparentGlass, meshAssetID: 632, materialBucketID: 2_008, distanceMeters: 320, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
            ],
            expected: "tiers=near:260,mid:957,far:520,culled:0;batches=8;drawCalls=328;triangles=1172800;frameBytes=131072;ringBytes=393216;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=328;finalTriangles=1172800;finalRingBytes=393216"
        ),
        Map3DCityDenseViewScenario(
            id: "S07", slug: "hualien-taitung-towns", title: "花東低密城鎮", deviceClass: .gb4,
            fixedDrawCalls: 120, fixedTriangles: 90_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 701, materialBucketID: 71, distanceMeters: 150, previousTier: nil, isHeroLandmark: false, instanceCount: 60, trianglesNear: 700, trianglesMid: 160, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 702, materialBucketID: 72, distanceMeters: 600, previousTier: nil, isHeroLandmark: false, instanceCount: 220, trianglesNear: 500, trianglesMid: 120, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 703, materialBucketID: 73, distanceMeters: 90, previousTier: nil, isHeroLandmark: false, instanceCount: 1, trianglesNear: 8_000, trianglesMid: 1_600, trianglesFar: 30),
                .init(pass: .opaqueStructure, meshAssetID: 702, materialBucketID: 72, distanceMeters: 2_400, previousTier: nil, isHeroLandmark: false, instanceCount: 400, trianglesNear: 500, trianglesMid: 120, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 705, materialBucketID: 74, distanceMeters: 3_600, previousTier: nil, isHeroLandmark: false, instanceCount: 200, trianglesNear: 500, trianglesMid: 120, trianglesFar: 10),
                .init(pass: .rollingStock, meshAssetID: 721, materialBucketID: 1_007, distanceMeters: 140, previousTier: nil, isHeroLandmark: false, instanceCount: 8, trianglesNear: 3_000, trianglesMid: 800, trianglesFar: 40),
            ],
            expected: "tiers=near:69,mid:220,far:400,culled:200;batches=5;drawCalls=125;triangles=194400;frameBytes=57344;ringBytes=172032;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=125;finalTriangles=194400;finalRingBytes=172032"
        ),
        Map3DCityDenseViewScenario(
            id: "S08", slug: "hysteresis-350-crossing", title: "鏡頭跨 350 m 遲滯帶不抖動", deviceClass: .gb6,
            fixedDrawCalls: 200, fixedTriangles: 200_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 801, materialBucketID: 81, distanceMeters: 384, previousTier: .nearDetailed, isHeroLandmark: false, instanceCount: 50, trianglesNear: 2_000, trianglesMid: 400, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 802, materialBucketID: 81, distanceMeters: 315, previousTier: .midSimplified, isHeroLandmark: false, instanceCount: 50, trianglesNear: 2_000, trianglesMid: 400, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 803, materialBucketID: 81, distanceMeters: 385, previousTier: .nearDetailed, isHeroLandmark: false, instanceCount: 50, trianglesNear: 2_000, trianglesMid: 400, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 804, materialBucketID: 81, distanceMeters: 314, previousTier: .midSimplified, isHeroLandmark: false, instanceCount: 50, trianglesNear: 2_000, trianglesMid: 400, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 805, materialBucketID: 82, distanceMeters: 1_130, previousTier: .midSimplified, isHeroLandmark: false, instanceCount: 40, trianglesNear: 1_600, trianglesMid: 300, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 806, materialBucketID: 83, distanceMeters: 2_830, previousTier: .farMassingBox, isHeroLandmark: false, instanceCount: 100, trianglesNear: 1_200, trianglesMid: 240, trianglesFar: 10),
            ],
            expected: "tiers=near:100,mid:140,far:100,culled:0;batches=6;drawCalls=206;triangles=453000;frameBytes=28672;ringBytes=86016;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=206;finalTriangles=453000;finalRingBytes=86016"
        ),
        Map3DCityDenseViewScenario(
            id: "S09", slug: "batch-split-over-1024", title: "單批超過 1,024 實例自動拆批", deviceClass: .gb8,
            fixedDrawCalls: 200, fixedTriangles: 240_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 901, materialBucketID: 91, distanceMeters: 1_500, previousTier: nil, isHeroLandmark: false, instanceCount: 1_025, trianglesNear: 1_600, trianglesMid: 300, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 902, materialBucketID: 91, distanceMeters: 1_500, previousTier: nil, isHeroLandmark: false, instanceCount: 1_024, trianglesNear: 1_600, trianglesMid: 300, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 903, materialBucketID: 92, distanceMeters: 2_000, previousTier: nil, isHeroLandmark: false, instanceCount: 600, trianglesNear: 1_600, trianglesMid: 300, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 903, materialBucketID: 92, distanceMeters: 2_400, previousTier: nil, isHeroLandmark: false, instanceCount: 500, trianglesNear: 1_600, trianglesMid: 300, trianglesFar: 10),
            ],
            expected: "tiers=near:0,mid:0,far:3149,culled:0;batches=5;drawCalls=205;triangles=271490;frameBytes=208896;ringBytes=626688;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=205;finalTriangles=271490;finalRingBytes=626688"
        ),
        Map3DCityDenseViewScenario(
            id: "S10", slug: "hero-landmark-reach-1500-permille", title: "主角地標 1.5 倍延距保護", deviceClass: .gb8,
            fixedDrawCalls: 180, fixedTriangles: 200_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 951, materialBucketID: 95, distanceMeters: 4_199, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 952, materialBucketID: 95, distanceMeters: 4_199, previousTier: nil, isHeroLandmark: false, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 953, materialBucketID: 95, distanceMeters: 4_200, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 954, materialBucketID: 95, distanceMeters: 4_180, previousTier: .culled, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 955, materialBucketID: 96, distanceMeters: 2_799, previousTier: nil, isHeroLandmark: false, instanceCount: 200, trianglesNear: 1_400, trianglesMid: 280, trianglesFar: 10),
            ],
            expected: "tiers=near:0,mid:0,far:202,culled:2;batches=3;drawCalls=183;triangles=202800;frameBytes=24576;ringBytes=73728;rejected=0;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=183;finalTriangles=202800;finalRingBytes=73728"
        ),
        Map3DCityDenseViewScenario(
            id: "S11", slug: "hong-kong-harbour-gb4-downgrade", title: "4 GB 裝置於維港視角觸發降級", deviceClass: .gb4,
            fixedDrawCalls: 190, fixedTriangles: 160_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 1_101, materialBucketID: 61, distanceMeters: 900, previousTier: nil, isHeroLandmark: true, instanceCount: 1, trianglesNear: 64_000, trianglesMid: 12_000, trianglesFar: 400),
                .init(pass: .opaqueStructure, meshAssetID: 1_102, materialBucketID: 62, distanceMeters: 320, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 5_600, trianglesMid: 980, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 1_103, materialBucketID: 63, distanceMeters: 1_200, previousTier: nil, isHeroLandmark: false, instanceCount: 520, trianglesNear: 2_600, trianglesMid: 500, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 1_104, materialBucketID: 64, distanceMeters: 700, previousTier: nil, isHeroLandmark: false, instanceCount: 260, trianglesNear: 1_800, trianglesMid: 360, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 1_105, materialBucketID: 65, distanceMeters: 240, previousTier: nil, isHeroLandmark: false, instanceCount: 180, trianglesNear: 900, trianglesMid: 200, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 1_106, materialBucketID: 66, distanceMeters: 120, previousTier: nil, isHeroLandmark: false, instanceCount: 30, trianglesNear: 6_000, trianglesMid: 1_200, trianglesFar: 10),
                .init(pass: .rollingStock, meshAssetID: 1_111, materialBucketID: 1_006, distanceMeters: 380, previousTier: nil, isHeroLandmark: false, instanceCount: 16, trianglesNear: 3_000, trianglesMid: 800, trianglesFar: 40),
                .init(pass: .transparentGlass, meshAssetID: 1_121, materialBucketID: 2_007, distanceMeters: 600, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 300, trianglesMid: 80, trianglesFar: 10),
                .init(pass: .transparentGlass, meshAssetID: 1_122, materialBucketID: 2_008, distanceMeters: 320, previousTier: nil, isHeroLandmark: false, instanceCount: 40, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
            ],
            expected: "tiers=near:290,mid:317,far:520,culled:0;batches=9;drawCalls=199;triangles=862400;frameBytes=94208;ringBytes=282624;rejected=0;verdict=exceededForceBoxFallback;applied=demoteMidToFarMassing,shrinkNearRadius,forceBoxFallback;final=withinBudget;finalDrawCalls=199;finalTriangles=196300;finalRingBytes=282624"
        ),
        Map3DCityDenseViewScenario(
            id: "S12", slug: "cross-pass-mix-intercept", title: "不透明與透明區間嚴禁混批攔截", deviceClass: .gb6,
            fixedDrawCalls: 200, fixedTriangles: 220_000,
            groups: [
                .init(pass: .opaqueStructure, meshAssetID: 1_201, materialBucketID: 101, distanceMeters: 300, previousTier: nil, isHeroLandmark: false, instanceCount: 80, trianglesNear: 1_500, trianglesMid: 300, trianglesFar: 10),
                .init(pass: .opaqueStructure, meshAssetID: 1_202, materialBucketID: 2_009, distanceMeters: 300, previousTier: nil, isHeroLandmark: false, instanceCount: 80, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
                .init(pass: .transparentGlass, meshAssetID: 1_203, materialBucketID: 2_009, distanceMeters: 300, previousTier: nil, isHeroLandmark: false, instanceCount: 80, trianglesNear: 240, trianglesMid: 60, trianglesFar: 10),
                .init(pass: .rollingStock, meshAssetID: 1_204, materialBucketID: 102, distanceMeters: 300, previousTier: nil, isHeroLandmark: false, instanceCount: 6, trianglesNear: 3_000, trianglesMid: 800, trianglesFar: 40),
            ],
            expected: "tiers=near:246,mid:0,far:0,culled:0;batches=2;drawCalls=202;triangles=359200;frameBytes=16384;ringBytes=49152;rejected=86;verdict=withinBudget;applied=none;final=withinBudget;finalDrawCalls=202;finalTriangles=359200;finalRingBytes=49152"
        ),
    ]

    // MARK: The 16 standard verification cases

    public static let cases: [Map3DCityDenseVerificationCase] = [
        .init(id: "C01", title: "349 m 仍是近景精細", kind: .lodTier, distanceMeters: 349, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=nearDetailed"),
        .init(id: "C02", title: "350 m 進入中景簡化", kind: .lodTier, distanceMeters: 350, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=midSimplified"),
        .init(id: "C03", title: "2,799 m 仍是遠景量體", kind: .lodTier, distanceMeters: 2_799, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=farMassingBox"),
        .init(id: "C04", title: "2,800 m 起裁切", kind: .lodTier, distanceMeters: 2_800, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=culled"),
        .init(id: "C05", title: "原近景於 384 m 維持近景", kind: .lodTier, distanceMeters: 384, previousTier: .nearDetailed, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=nearDetailed"),
        .init(id: "C06", title: "原近景於 385 m 換中景", kind: .lodTier, distanceMeters: 385, previousTier: .nearDetailed, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=midSimplified"),
        .init(id: "C07", title: "原中景於 315 m 維持中景", kind: .lodTier, distanceMeters: 315, previousTier: .midSimplified, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=midSimplified"),
        .init(id: "C08", title: "主角地標 4,199 m 保持量體", kind: .lodTier, distanceMeters: 4_199, previousTier: nil, isHeroLandmark: true, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=farMassingBox"),
        .init(id: "C09", title: "主角地標 4,200 m 起裁切", kind: .lodTier, distanceMeters: 4_200, previousTier: nil, isHeroLandmark: true, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "tier=culled"),
        .init(id: "C10", title: "1,024 實例恰好一批", kind: .batchSplit, distanceMeters: 200, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 1, instanceCount: 1_024, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "batches=1;sizes=1024"),
        .init(id: "C11", title: "1,025 實例拆成兩批", kind: .batchSplit, distanceMeters: 200, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 1, instanceCount: 1_025, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "batches=2;sizes=1024,1"),
        .init(id: "C12", title: "1,025 實例三槽環形緩衝位元組", kind: .ringBytes, distanceMeters: 200, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 1, instanceCount: 1_025, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "frameBytes=69632;ringBytes=208896"),
        .init(id: "C13", title: "玻璃材質送進不透明區間被攔下", kind: .crossPassMix, distanceMeters: 200, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 2_001, instanceCount: 12, deviceClass: .gb4, drawCalls: 0, triangles: 0, ringBytes: 0, expected: "batches=0;rejectedItems=1;rejectedInstances=12"),
        .init(id: "C14", title: "4 GB 恰在軟上限", kind: .budgetGate, distanceMeters: 0, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 220, triangles: 350_000, ringBytes: 4_194_304, expected: "verdict=withinBudget;recommended=none"),
        .init(id: "C15", title: "4 GB 多一個 draw call 進入節流", kind: .budgetGate, distanceMeters: 0, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 221, triangles: 350_000, ringBytes: 0, expected: "verdict=throttleLodBias;recommended=demoteMidToFarMassing,shrinkNearRadius"),
        .init(id: "C16", title: "4 GB 三角形超過硬上限", kind: .budgetGate, distanceMeters: 0, previousTier: nil, isHeroLandmark: false, pass: .opaqueStructure, materialBucketID: 0, instanceCount: 0, deviceClass: .gb4, drawCalls: 220, triangles: 500_001, ringBytes: 0, expected: "verdict=exceededForceBoxFallback;recommended=demoteMidToFarMassing,shrinkNearRadius,forceBoxFallback"),
    ]

    // MARK: Checks

    /// What is wrong with the registry; empty when nothing is.
    public static func problems() -> [String] {
        var found: [String] = []
        if !(nearDetailedMaxMeters < midSimplifiedMaxMeters && midSimplifiedMaxMeters < farMassingMaxMeters) {
            found.append("LOD thresholds must increase")
        }
        let narrowest = min(nearDetailedMaxMeters, midSimplifiedMaxMeters - nearDetailedMaxMeters,
                            farMassingMaxMeters - midSimplifiedMaxMeters)
        if !(lodHysteresisMeters > 0 && 2 * lodHysteresisMeters < narrowest) {
            found.append("hysteresis band must be positive and under half the narrowest tier")
        }
        if heroLandmarkCullMeters != farMassingMaxMeters * heroLandmarkReachPermille / permilleBase {
            found.append("heroLandmarkCullMeters must be farMassingMaxMeters x heroLandmarkReachPermille / permilleBase")
        }
        if heroLandmarkReachPermille < permilleBase {
            found.append("a hero landmark must not be culled sooner than other buildings")
        }
        if shrunkNearRadiusMeters != nearDetailedMaxMeters * shrunkNearRadiusPermille / permilleBase {
            found.append("shrunkNearRadiusMeters must be nearDetailedMaxMeters x shrunkNearRadiusPermille / permilleBase")
        }
        if instancesPerPage * instanceStrideBytes != ringPageAlignmentBytes {
            found.append("instancesPerPage x instanceStrideBytes must be one page")
        }
        if fullBatchBytes != maxInstancesPerBatch * instanceStrideBytes || fullBatchBytes % ringPageAlignmentBytes != 0 {
            found.append("a full batch must be a whole number of pages")
        }
        if tripleBufferSlotCount < 1 { found.append("the ring needs a slot") }
        let constantNames = constants.map(\.name)
        if Set(constantNames).count != constantNames.count { found.append("a constant is listed twice") }

        if deviceBudgets.map(\.deviceClass) != Map3DCityDenseDeviceClass.allCases {
            found.append("one budget per device class, in order")
        }
        for budget in deviceBudgets
        where budget.maxDrawCallsSoft > budget.maxDrawCallsHard || budget.maxTrianglesSoft > budget.maxTrianglesHard {
            found.append("\(budget.deviceClass.rawValue): a soft limit over its hard limit")
        }
        for (lower, higher) in zip(deviceBudgets, deviceBudgets.dropFirst())
        where !(lower.maxDrawCallsHard < higher.maxDrawCallsHard && lower.maxTrianglesHard < higher.maxTrianglesHard
                && lower.maxInstanceRingBytesHard < higher.maxInstanceRingBytesHard) {
            found.append("\(higher.deviceClass.rawValue): must allow more than \(lower.deviceClass.rawValue)")
        }

        let scenarioIDs = scenarios.map(\.id)
        if scenarioIDs != numbered("S", 12) {
            found.append("scenarios must be S01 to S12 in order")
        }
        if Set(scenarios.map(\.slug)).count != scenarios.count { found.append("a scenario slug is used twice") }
        for scenario in scenarios {
            if scenario.groups.isEmpty { found.append("\(scenario.id): no groups") }
            for group in scenario.groups
            where group.instanceCount <= 0 || group.distanceMeters < 0 || group.trianglesNear < group.trianglesMid
                || group.trianglesMid < group.trianglesFar || group.trianglesFar <= 0 {
                found.append("\(scenario.id): mesh \(group.meshAssetID) has a bad count, distance or triangles")
            }
        }
        let caseIDs = cases.map(\.id)
        if caseIDs != numbered("C", 16) {
            found.append("cases must be C01 to C16 in order")
        }
        if Set(cases.map(\.kind)) != Set(Map3DCityDenseCaseKind.allCases) { found.append("a case kind has no case") }
        return found
    }

    /// `prefix` followed by 01, 02, … up to `count`.
    static func numbered(_ prefix: String, _ count: Int) -> [String] {
        (1...count).map { prefix + ($0 < 10 ? "0" : "") + String($0) }
    }
}
