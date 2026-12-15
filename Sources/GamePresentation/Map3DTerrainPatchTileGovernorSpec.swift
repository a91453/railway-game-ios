// Decision 1507 (MAP3D-TERRAIN-PATCH-AND-TILE-GOVERNOR-SPEC): the contract
// for three things the 3D map's terrain tiles must keep.
//
// 1. Two-level terrain: a 513 × 513 tile's visual heights are a 65 × 65
//    coarse grid (every 8th sample) plus up to 256 local residual patches
//    of 32 × 32, falling back to the full 513 × 513 grid whenever the
//    compressed tile would be 90 % of the full grid or more, so a tile is
//    never stored larger than its full grid.
// 2. Track profile isolation: rail heights, gradients, structure
//    clearances and platform heights are always read from the
//    uncompressed authoritative elevation, never from the visual terrain;
//    a gap between the two is closed on the visual side (retaining wall,
//    abutment, trimmed ground), never by moving the track.
// 3. Tile loading: at most 8 tiles decode at once at the opening far view
//    (4 / 6 / 8 / 8 by device memory), and every temporary decode worker
//    and its scratch buffer is reclaimed within the grace period after the
//    queue drains, after leaving 3D and after a fast city switch.
//
// Values and scenarios only: nothing here changes the map packs, the 3D
// scene, GameCore, saves or golden scenarios. Whole numbers only: heights
// in mm, sizes in bytes, times in ms. `exactMath` values follow from a
// formula; `gameDefault` values wait for a measurement on a device and are
// listed by `terrain_patch_tile_governor_audit.py --pending`.

import Foundation

/// Where a constant's value comes from.
enum Map3DTerrainGovernorLabel: String, Sendable, Equatable, Codable, CaseIterable {
    case exactMath, gameDefault
}

/// One constant of the contract with its unit and provenance.
struct Map3DTerrainGovernorConstant: Sendable, Equatable, Codable {
    let name: String
    let value: Int
    let unit: String
    let label: Map3DTerrainGovernorLabel
    let note: String
}

/// The constants. Each static let has one provenance row in ``constants``.
enum Map3DTerrainGovernorSpec {
    // Grid definition (exactMath).
    static let fullGridSide = 513
    static let fullGridSamples = 263_169
    static let coarseStep = 8
    static let coarseSide = 65
    static let coarseSamples = 4_225
    static let patchesPerSide = 16
    static let patchCount = 256
    static let patchSide = 32
    static let patchResidualSamples = 1_024

    // Storage (exactMath).
    static let sampleBytes = 2
    static let authoritativeSampleBytes = 4
    static let fullGridBytes = 526_338
    static let authoritativeGridBytes = 1_052_676
    static let coarseBytes = 8_450
    static let patchHeaderBytes = 16
    static let patchResidualBytes = 2_048
    static let patchBytes = 2_064
    static let tileHeaderBytes = 16
    static let residualMaxQuanta = 32_767
    static let halfQuantumMm = 50
    static let maxPatchesBeforeFallback = 225
    static let breakEvenPatches = 251
    static let boundaryTearToleranceMm = 0
    static let decodeScratchBytesPerWorker = 526_338

    // Quantization, compression guard and error tolerances (gameDefault).
    static let heightQuantumMm = 100
    static let compressionRatioThresholdPermille = 900
    static let coastToleranceMm = 300
    static let steepSlopeToleranceMm = 1_500
    static let plainToleranceMm = 500
    static let tileBoundaryEdgeToleranceMm = 500

    // Track profile isolation tolerances (gameDefault).
    static let atGradeToleranceMm = 300
    static let platformToleranceMm = 150
    static let embankmentToleranceMm = 3_000
    static let bridgeDeckClearanceMm = 1_500
    static let tunnelCoverMm = 7_000

    // Tile loading (gameDefault).
    static let startupFarViewMaxConcurrentLoads = 8
    static let gb4MaxConcurrentLoads = 4
    static let gb6MaxConcurrentLoads = 6
    static let gb8MaxConcurrentLoads = 8
    static let gb12PlusMaxConcurrentLoads = 8
    static let workerReclaimGraceMs = 2_000

    /// Every constant with its provenance; the decision's table and the
    /// audit tool hold the same rows.
    static let constants: [Map3DTerrainGovernorConstant] = [
        Map3DTerrainGovernorConstant(name: "fullGridSide", value: 513, unit: "samples", label: .exactMath, note: "2^9 + 1 samples per side"),
        Map3DTerrainGovernorConstant(name: "fullGridSamples", value: 263_169, unit: "samples", label: .exactMath, note: "513 * 513"),
        Map3DTerrainGovernorConstant(name: "coarseStep", value: 8, unit: "samples", label: .exactMath, note: "coarse sample every 8th full sample"),
        Map3DTerrainGovernorConstant(name: "coarseSide", value: 65, unit: "samples", label: .exactMath, note: "512 / 8 + 1, rows 0, 8, ..., 512"),
        Map3DTerrainGovernorConstant(name: "coarseSamples", value: 4_225, unit: "samples", label: .exactMath, note: "65 * 65"),
        Map3DTerrainGovernorConstant(name: "patchesPerSide", value: 16, unit: "patches", label: .exactMath, note: "16 patches per side"),
        Map3DTerrainGovernorConstant(name: "patchCount", value: 256, unit: "patches", label: .exactMath, note: "16 * 16"),
        Map3DTerrainGovernorConstant(name: "patchSide", value: 32, unit: "samples", label: .exactMath, note: "512 / 16"),
        Map3DTerrainGovernorConstant(name: "patchResidualSamples", value: 1_024, unit: "samples", label: .exactMath, note: "32 * 32"),
        Map3DTerrainGovernorConstant(name: "sampleBytes", value: 2, unit: "B", label: .exactMath, note: "UInt16 visual height, Int16 residual"),
        Map3DTerrainGovernorConstant(name: "authoritativeSampleBytes", value: 4, unit: "B", label: .exactMath, note: "Int32 mm authoritative height"),
        Map3DTerrainGovernorConstant(name: "fullGridBytes", value: 526_338, unit: "B", label: .exactMath, note: "263169 * 2"),
        Map3DTerrainGovernorConstant(name: "authoritativeGridBytes", value: 1_052_676, unit: "B", label: .exactMath, note: "263169 * 4"),
        Map3DTerrainGovernorConstant(name: "coarseBytes", value: 8_450, unit: "B", label: .exactMath, note: "4225 * 2"),
        Map3DTerrainGovernorConstant(name: "patchHeaderBytes", value: 16, unit: "B", label: .exactMath, note: "index 2 + flags 2 + min 2 + max 2 + checksum 4 + reserved 4"),
        Map3DTerrainGovernorConstant(name: "patchResidualBytes", value: 2_048, unit: "B", label: .exactMath, note: "1024 * 2"),
        Map3DTerrainGovernorConstant(name: "patchBytes", value: 2_064, unit: "B", label: .exactMath, note: "2048 + 16"),
        Map3DTerrainGovernorConstant(name: "tileHeaderBytes", value: 16, unit: "B", label: .exactMath, note: "magic 4 + version 2 + mode 2 + base height 4 + checksum 4, both modes"),
        Map3DTerrainGovernorConstant(name: "residualMaxQuanta", value: 32_767, unit: "quanta", label: .exactMath, note: "Int16.max"),
        Map3DTerrainGovernorConstant(name: "halfQuantumMm", value: 50, unit: "mm", label: .exactMath, note: "heightQuantumMm / 2, rounding error bound"),
        Map3DTerrainGovernorConstant(name: "maxPatchesBeforeFallback", value: 225, unit: "patches", label: .exactMath, note: "largest n with (8450 + 2064 n) * 1000 < 526338 * 900"),
        Map3DTerrainGovernorConstant(name: "breakEvenPatches", value: 251, unit: "patches", label: .exactMath, note: "smallest n with 8450 + 2064 n >= 526338"),
        Map3DTerrainGovernorConstant(name: "boundaryTearToleranceMm", value: 0, unit: "mm", label: .exactMath, note: "edges are coarse-only, neighbours match exactly"),
        Map3DTerrainGovernorConstant(name: "decodeScratchBytesPerWorker", value: 526_338, unit: "B", label: .exactMath, note: "one full visual grid per decode worker"),
        Map3DTerrainGovernorConstant(name: "heightQuantumMm", value: 100, unit: "mm", label: .gameDefault, note: "visual height step; measure seams and shading on device"),
        Map3DTerrainGovernorConstant(name: "compressionRatioThresholdPermille", value: 900, unit: "permille", label: .gameDefault, note: "fallback when compressed >= 90 % of full; measure decode cost"),
        Map3DTerrainGovernorConstant(name: "coastToleranceMm", value: 300, unit: "mm", label: .gameDefault, note: "shoreline must not flip land and sea; measure at tide-flat coasts"),
        Map3DTerrainGovernorConstant(name: "steepSlopeToleranceMm", value: 1_500, unit: "mm", label: .gameDefault, note: "ridge and valley error; measure at mountain tiles"),
        Map3DTerrainGovernorConstant(name: "plainToleranceMm", value: 500, unit: "mm", label: .gameDefault, note: "levees and canals; measure at plain tiles"),
        Map3DTerrainGovernorConstant(name: "tileBoundaryEdgeToleranceMm", value: 500, unit: "mm", label: .gameDefault, note: "coarse-only edge error against the authority"),
        Map3DTerrainGovernorConstant(name: "atGradeToleranceMm", value: 300, unit: "mm", label: .gameDefault, note: "at-grade formation gap before a retaining wall"),
        Map3DTerrainGovernorConstant(name: "platformToleranceMm", value: 150, unit: "mm", label: .gameDefault, note: "platform edge gap before the ground is trimmed"),
        Map3DTerrainGovernorConstant(name: "embankmentToleranceMm", value: 3_000, unit: "mm", label: .gameDefault, note: "embankment or cutting skirt reach"),
        Map3DTerrainGovernorConstant(name: "bridgeDeckClearanceMm", value: 1_500, unit: "mm", label: .gameDefault, note: "ground kept below a deck"),
        Map3DTerrainGovernorConstant(name: "tunnelCoverMm", value: 7_000, unit: "mm", label: .gameDefault, note: "ground kept above a tunnel's rail"),
        Map3DTerrainGovernorConstant(name: "startupFarViewMaxConcurrentLoads", value: 8, unit: "loads", label: .gameDefault, note: "opening far view, before a tier is known"),
        Map3DTerrainGovernorConstant(name: "gb4MaxConcurrentLoads", value: 4, unit: "loads", label: .gameDefault, note: "4 GB devices"),
        Map3DTerrainGovernorConstant(name: "gb6MaxConcurrentLoads", value: 6, unit: "loads", label: .gameDefault, note: "6 GB devices"),
        Map3DTerrainGovernorConstant(name: "gb8MaxConcurrentLoads", value: 8, unit: "loads", label: .gameDefault, note: "8 GB devices"),
        Map3DTerrainGovernorConstant(name: "gb12PlusMaxConcurrentLoads", value: 8, unit: "loads", label: .gameDefault, note: "12 GB and more"),
        Map3DTerrainGovernorConstant(name: "workerReclaimGraceMs", value: 2_000, unit: "ms", label: .gameDefault, note: "idle worker lifetime after its last load"),
    ]
}

/// The region a terrain tile scenario stands for.
enum Map3DTerrainRegion: String, Sendable, Equatable, Codable, CaseIterable {
    case taiwan, japan, hongKong
}

/// The error class of a patch: its tolerance is the class's.
enum Map3DTerrainPatchTerrain: String, Sendable, Equatable, Codable, CaseIterable {
    case coast, steepSlope, plain

    var toleranceMm: Int {
        switch self {
        case .coast: Map3DTerrainGovernorSpec.coastToleranceMm
        case .steepSlope: Map3DTerrainGovernorSpec.steepSlopeToleranceMm
        case .plain: Map3DTerrainGovernorSpec.plainToleranceMm
        }
    }
}

/// `patches` patches of one class whose coarse-only reconstruction differs
/// from the authoritative height by at most `coarseErrorMm`.
struct Map3DTerrainPatchBucket: Sendable, Equatable, Codable {
    let terrain: Map3DTerrainPatchTerrain
    let patches: Int
    let coarseErrorMm: Int
}

/// One representative 513 × 513 tile: its patches by class and coarse
/// error, its edge's coarse-only error, and the largest difference between
/// its edge and its neighbour's (a seam tear; must be 0).
struct Map3DTerrainTileScenario: Sendable, Equatable, Codable {
    let id: String
    let region: Map3DTerrainRegion
    let label: String
    let edgeCoarseErrorMm: Int
    let edgeTearMm: Int
    let buckets: [Map3DTerrainPatchBucket]
}

/// The structure a stretch of track stands on.
enum Map3DTrackStructure: String, Sendable, Equatable, Codable, CaseIterable {
    case atGrade, embankment, bridge, tunnel, platform
}

/// A stretch of track: its authoritative formation heights at both ends,
/// the visual terrain's heights at the same points, and whether the track
/// code read the visual terrain (it never may).
struct Map3DTrackProfileProbe: Sendable, Equatable, Codable {
    let id: String
    let label: String
    let structure: Map3DTrackStructure
    let trackReadsVisualTerrain: Bool
    let authoritativeStartMm: Int
    let authoritativeEndMm: Int
    let visualStartMm: Int
    let visualEndMm: Int
    let runMm: Int
}

/// The device memory tiers and their concurrent decode limits.
enum Map3DTileLoadDeviceTier: String, Sendable, Equatable, Codable, CaseIterable {
    case gb4, gb6, gb8, gb12Plus

    var nominalMemoryGB: Int {
        switch self {
        case .gb4: 4
        case .gb6: 6
        case .gb8: 8
        case .gb12Plus: 12
        }
    }

    var maxConcurrentLoads: Int {
        switch self {
        case .gb4: Map3DTerrainGovernorSpec.gb4MaxConcurrentLoads
        case .gb6: Map3DTerrainGovernorSpec.gb6MaxConcurrentLoads
        case .gb8: Map3DTerrainGovernorSpec.gb8MaxConcurrentLoads
        case .gb12Plus: Map3DTerrainGovernorSpec.gb12PlusMaxConcurrentLoads
        }
    }

    /// The tier of a device with `memoryGB` of memory (nominal, whole GB).
    static func forMemoryGB(_ memoryGB: Int) -> Map3DTileLoadDeviceTier {
        if memoryGB >= 12 { return .gb12Plus }
        if memoryGB >= 8 { return .gb8 }
        if memoryGB >= 6 { return .gb6 }
        return .gb4
    }
}

/// `governed` is this contract; `legacyRetainPool` is the behaviour it
/// replaces (no limit, workers kept forever), kept to prove the checks.
enum Map3DTileLoadPolicy: String, Sendable, Equatable, Codable, CaseIterable {
    case governed, legacyRetainPool
}

/// What happens to the tile queue at a moment.
enum Map3DTileLoadEventKind: String, Sendable, Equatable, Codable, CaseIterable {
    case enqueue, complete, decodeFailure, cancel, switchToNearView, fastCitySwitch, exit3D, enter3D, tick
}

/// One event at `atMs`; `count` is the number of tiles it concerns (0 for
/// `exit3D`, `enter3D` and `tick`).
struct Map3DTileLoadEvent: Sendable, Equatable, Codable {
    let atMs: Int
    let kind: Map3DTileLoadEventKind
    let count: Int
}

/// A tile loading lifecycle on one device tier.
struct Map3DTileLifecycleScenario: Sendable, Equatable, Codable {
    let id: String
    let label: String
    let tier: Map3DTileLoadDeviceTier
    let policy: Map3DTileLoadPolicy
    let events: [Map3DTileLoadEvent]
}

/// A standard case: the engine's summary line of `subject` (a terrain
/// tile `T..`, a track probe `P..` or a lifecycle `L..`) must equal
/// `expected` character for character, here, in the decision and in the
/// audit tool's recomputation.
struct Map3DTerrainGovernorStandardCase: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let subject: String
    let expected: String
}

/// The scenarios and the 16 standard cases.
enum Map3DTerrainGovernorRegistry {
    static let deviceTiers: [Map3DTileLoadDeviceTier] = Map3DTileLoadDeviceTier.allCases

    static let terrainScenarios: [Map3DTerrainTileScenario] = [
        Map3DTerrainTileScenario(id: "T01", region: .taiwan, label: "嘉南平原", edgeCoarseErrorMm: 210, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .plain, patches: 248, coarseErrorMm: 220),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 6, coarseErrorMm: 640),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 2, coarseErrorMm: 180),
        ]),
        Map3DTerrainTileScenario(id: "T02", region: .taiwan, label: "台北盆地與淡水河口", edgeCoarseErrorMm: 380, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .plain, patches: 150, coarseErrorMm: 260),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 40, coarseErrorMm: 720),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 30, coarseErrorMm: 420),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 10, coarseErrorMm: 200),
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 26, coarseErrorMm: 1_100),
        ]),
        Map3DTerrainTileScenario(id: "T03", region: .taiwan, label: "花東縱谷與東海岸陡坡", edgeCoarseErrorMm: 460, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 120, coarseErrorMm: 2_400),
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 40, coarseErrorMm: 1_200),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 36, coarseErrorMm: 650),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 60, coarseErrorMm: 380),
        ]),
        Map3DTerrainTileScenario(id: "T04", region: .taiwan, label: "阿里山與中央山脈", edgeCoarseErrorMm: 490, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 231, coarseErrorMm: 4_800),
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 25, coarseErrorMm: 1_300),
        ]),
        Map3DTerrainTileScenario(id: "T05", region: .japan, label: "關西大阪灣平原", edgeCoarseErrorMm: 240, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .plain, patches: 170, coarseErrorMm: 240),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 20, coarseErrorMm: 560),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 52, coarseErrorMm: 200),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 14, coarseErrorMm: 360),
        ]),
        Map3DTerrainTileScenario(id: "T06", region: .japan, label: "六甲山陡坡與神戶港", edgeCoarseErrorMm: 470, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 110, coarseErrorMm: 3_100),
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 50, coarseErrorMm: 1_400),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 60, coarseErrorMm: 450),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 36, coarseErrorMm: 330),
        ]),
        Map3DTerrainTileScenario(id: "T07", region: .japan, label: "箱根與富士山麓", edgeCoarseErrorMm: 480, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 150, coarseErrorMm: 2_200),
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 60, coarseErrorMm: 900),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 46, coarseErrorMm: 520),
        ]),
        Map3DTerrainTileScenario(id: "T08", region: .hongKong, label: "維多利亞港海岸山坡", edgeCoarseErrorMm: 450, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .coast, patches: 80, coarseErrorMm: 900),
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 90, coarseErrorMm: 2_600),
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 30, coarseErrorMm: 1_000),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 56, coarseErrorMm: 300),
        ]),
        Map3DTerrainTileScenario(id: "T09", region: .taiwan, label: "全海面圖磚", edgeCoarseErrorMm: 0, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .plain, patches: 256, coarseErrorMm: 0),
        ]),
        Map3DTerrainTileScenario(id: "T10", region: .taiwan, label: "接縫撕裂攔截", edgeCoarseErrorMm: 300, edgeTearMm: 200, buckets: [
            Map3DTerrainPatchBucket(terrain: .plain, patches: 200, coarseErrorMm: 200),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 56, coarseErrorMm: 700),
        ]),
        Map3DTerrainTileScenario(id: "T11", region: .japan, label: "東京灣臨海平地", edgeCoarseErrorMm: 260, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .coast, patches: 60, coarseErrorMm: 450),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 40, coarseErrorMm: 150),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 156, coarseErrorMm: 280),
        ]),
        Map3DTerrainTileScenario(id: "T12", region: .taiwan, label: "蘭陽平原與雪山山脈", edgeCoarseErrorMm: 440, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 180, coarseErrorMm: 3_600),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 45, coarseErrorMm: 800),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 31, coarseErrorMm: 300),
        ]),
        Map3DTerrainTileScenario(id: "T13", region: .taiwan, label: "太魯閣峽谷", edgeCoarseErrorMm: 495, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 200, coarseErrorMm: 6_500),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 26, coarseErrorMm: 1_200),
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 30, coarseErrorMm: 1_000),
        ]),
        Map3DTerrainTileScenario(id: "T14", region: .hongKong, label: "大嶼山陡坡海岸", edgeCoarseErrorMm: 430, edgeTearMm: 0, buckets: [
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 100, coarseErrorMm: 2_900),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 64, coarseErrorMm: 500),
            Map3DTerrainPatchBucket(terrain: .coast, patches: 6, coarseErrorMm: 250),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 86, coarseErrorMm: 100),
        ]),
    ]

    static let trackProbes: [Map3DTrackProfileProbe] = [
        Map3DTrackProfileProbe(id: "P01", label: "縱貫線嘉義平面段", structure: .atGrade, trackReadsVisualTerrain: false, authoritativeStartMm: 24_300, authoritativeEndMm: 24_900, visualStartMm: 24_420, visualEndMm: 24_810, runMm: 200_000),
        Map3DTrackProfileProbe(id: "P02", label: "阿里山林鐵誤讀視覺地形", structure: .atGrade, trackReadsVisualTerrain: true, authoritativeStartMm: 2_150_000, authoritativeEndMm: 2_162_500, visualStartMm: 2_151_800, visualEndMm: 2_160_900, runMm: 200_000),
        Map3DTrackProfileProbe(id: "P03", label: "六甲山麓路基", structure: .embankment, trackReadsVisualTerrain: false, authoritativeStartMm: 58_000, authoritativeEndMm: 60_000, visualStartMm: 53_800, visualEndMm: 56_200, runMm: 400_000),
        Map3DTrackProfileProbe(id: "P04", label: "嘉南平原高架橋", structure: .bridge, trackReadsVisualTerrain: false, authoritativeStartMm: 32_000, authoritativeEndMm: 32_400, visualStartMm: 21_000, visualEndMm: 21_300, runMm: 400_000),
        Map3DTrackProfileProbe(id: "P05", label: "香港山坡隧道覆土", structure: .tunnel, trackReadsVisualTerrain: false, authoritativeStartMm: 12_000, authoritativeEndMm: 10_800, visualStartMm: 24_000, visualEndMm: 16_200, runMm: 300_000),
        Map3DTrackProfileProbe(id: "P06", label: "大阪站月台", structure: .platform, trackReadsVisualTerrain: false, authoritativeStartMm: 3_200, authoritativeEndMm: 3_200, visualStartMm: 3_650, visualEndMm: 3_350, runMm: 160_000),
    ]

    static let lifecycleScenarios: [Map3DTileLifecycleScenario] = [
        Map3DTileLifecycleScenario(id: "L01", label: "開場遠景 24 塊（8 GB）", tier: .gb8, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 24),
            Map3DTileLoadEvent(atMs: 400, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 800, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 1_200, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 3_200, kind: .tick, count: 0),
        ]),
        Map3DTileLifecycleScenario(id: "L02", label: "開場遠景 12 塊（4 GB）", tier: .gb4, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 12),
            Map3DTileLoadEvent(atMs: 300, kind: .complete, count: 4),
            Map3DTileLoadEvent(atMs: 600, kind: .complete, count: 4),
            Map3DTileLoadEvent(atMs: 900, kind: .complete, count: 4),
            Map3DTileLoadEvent(atMs: 2_900, kind: .tick, count: 0),
        ]),
        Map3DTileLifecycleScenario(id: "L03", label: "遠景切近景（6 GB）", tier: .gb6, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 18),
            Map3DTileLoadEvent(atMs: 300, kind: .complete, count: 6),
            Map3DTileLoadEvent(atMs: 350, kind: .switchToNearView, count: 9),
            Map3DTileLoadEvent(atMs: 700, kind: .complete, count: 6),
            Map3DTileLoadEvent(atMs: 1_000, kind: .complete, count: 6),
            Map3DTileLoadEvent(atMs: 1_300, kind: .complete, count: 3),
            Map3DTileLoadEvent(atMs: 3_300, kind: .tick, count: 0),
        ]),
        Map3DTileLifecycleScenario(id: "L04", label: "取消排隊中的圖磚", tier: .gb8, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 16),
            Map3DTileLoadEvent(atMs: 100, kind: .cancel, count: 8),
            Map3DTileLoadEvent(atMs: 500, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 2_500, kind: .tick, count: 0),
        ]),
        Map3DTileLifecycleScenario(id: "L05", label: "解碼失敗", tier: .gb8, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 12),
            Map3DTileLoadEvent(atMs: 300, kind: .decodeFailure, count: 3),
            Map3DTileLoadEvent(atMs: 400, kind: .complete, count: 5),
            Map3DTileLoadEvent(atMs: 700, kind: .complete, count: 4),
            Map3DTileLoadEvent(atMs: 2_700, kind: .tick, count: 0),
        ]),
        Map3DTileLifecycleScenario(id: "L06", label: "離開 3D 再進入", tier: .gb8, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 24),
            Map3DTileLoadEvent(atMs: 200, kind: .exit3D, count: 0),
            Map3DTileLoadEvent(atMs: 250, kind: .enqueue, count: 4),
            Map3DTileLoadEvent(atMs: 600, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 2_600, kind: .tick, count: 0),
            Map3DTileLoadEvent(atMs: 2_700, kind: .enter3D, count: 0),
            Map3DTileLoadEvent(atMs: 2_700, kind: .enqueue, count: 24),
            Map3DTileLoadEvent(atMs: 3_100, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 3_500, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 3_900, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 4_000, kind: .exit3D, count: 0),
            Map3DTileLoadEvent(atMs: 6_000, kind: .tick, count: 0),
        ]),
        Map3DTileLifecycleScenario(id: "L07", label: "快速切城", tier: .gb8, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 24),
            Map3DTileLoadEvent(atMs: 300, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 350, kind: .fastCitySwitch, count: 20),
            Map3DTileLoadEvent(atMs: 700, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 1_100, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 1_500, kind: .complete, count: 8),
            Map3DTileLoadEvent(atMs: 1_800, kind: .complete, count: 4),
            Map3DTileLoadEvent(atMs: 3_800, kind: .tick, count: 0),
        ]),
        Map3DTileLifecycleScenario(id: "L08", label: "舊版常駐池回歸（未治理）", tier: .gb12Plus, policy: .legacyRetainPool, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 24),
            Map3DTileLoadEvent(atMs: 500, kind: .complete, count: 24),
            Map3DTileLoadEvent(atMs: 600, kind: .exit3D, count: 0),
            Map3DTileLoadEvent(atMs: 2_600, kind: .tick, count: 0),
        ]),
    ]

    static let standardCases: [Map3DTerrainGovernorStandardCase] = [
        Map3DTerrainGovernorStandardCase(id: "C01", title: "嘉南平原少量修正塊", subject: "T01", expected: "T01 mode=coarsePlusPatches reason=none active=6 payload=20834 saved=505504 permille=960 coast=180 steep=- plain=220 edge=210 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C02", title: "台北盆地河谷海岸", subject: "T02", expected: "T02 mode=coarsePlusPatches reason=none active=70 payload=152930 saved=373408 permille=709 coast=200 steep=1100 plain=260 edge=380 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C03", title: "花東縱谷海岸陡坡", subject: "T03", expected: "T03 mode=coarsePlusPatches reason=none active=156 payload=330434 saved=195904 permille=372 coast=50 steep=1200 plain=380 edge=460 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C04", title: "阿里山極陡坡退回完整網格", subject: "T04", expected: "T04 mode=fullGrid reason=ratioGuard active=231 payload=526338 saved=0 permille=0 coast=- steep=50 plain=- edge=490 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C05", title: "關西大阪灣平原", subject: "T05", expected: "T05 mode=coarsePlusPatches reason=none active=34 payload=78626 saved=447712 permille=850 coast=200 steep=- plain=240 edge=240 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C06", title: "六甲山陡坡", subject: "T06", expected: "T06 mode=coarsePlusPatches reason=none active=146 payload=309794 saved=216544 permille=411 coast=50 steep=1400 plain=450 edge=470 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C07", title: "箱根與富士山麓", subject: "T07", expected: "T07 mode=coarsePlusPatches reason=none active=196 payload=412994 saved=113344 permille=215 coast=- steep=900 plain=50 edge=480 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C08", title: "香港維港海岸山坡", subject: "T08", expected: "T08 mode=coarsePlusPatches reason=none active=170 payload=359330 saved=167008 permille=317 coast=50 steep=1000 plain=300 edge=450 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C09", title: "全海面零修正塊", subject: "T09", expected: "T09 mode=coarsePlusPatches reason=none active=0 payload=8450 saved=517888 permille=983 coast=- steep=- plain=0 edge=0 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C10", title: "接縫撕裂攔截", subject: "T10", expected: "T10 mode=coarsePlusPatches reason=none active=56 payload=124034 saved=402304 permille=764 coast=- steep=- plain=200 edge=300 tear=200 issues=tileBoundaryTear"),
        Map3DTerrainGovernorStandardCase(id: "C11", title: "225 塊仍壓縮", subject: "T12", expected: "T12 mode=coarsePlusPatches reason=none active=225 payload=472850 saved=53488 permille=101 coast=- steep=50 plain=300 edge=440 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C12", title: "226 塊退回完整網格", subject: "T13", expected: "T13 mode=fullGrid reason=ratioGuard active=226 payload=526338 saved=0 permille=0 coast=50 steep=50 plain=- edge=495 tear=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C13", title: "軌道誤讀視覺地形攔截", subject: "P02", expected: "P02 structure=atGrade gradient=62 visualGradient=45 delta=1800 issues=trackReadsVisualTerrain,formationGapNeedsRetainingWall hard=yes"),
        Map3DTerrainGovernorStandardCase(id: "C14", title: "開場遠景超過 8 塊節流", subject: "L01", expected: "L01 tier=gb8 cap=8 peakActive=8 peakWorkers=8 peakBuffer=4210704 throttled=yes installed=24 discarded=0 failed=0 cancelled=0 rejected=0 drainMs=1200 residualWorkers=0 residualBuffer=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C15", title: "離開 3D 再進入 Worker 歸零", subject: "L06", expected: "L06 tier=gb8 cap=8 peakActive=8 peakWorkers=8 peakBuffer=4210704 throttled=yes installed=24 discarded=8 failed=0 cancelled=16 rejected=4 drainMs=3900 residualWorkers=0 residualBuffer=0 issues=none"),
        Map3DTerrainGovernorStandardCase(id: "C16", title: "快速切城 Worker 歸零", subject: "L07", expected: "L07 tier=gb8 cap=8 peakActive=8 peakWorkers=8 peakBuffer=4210704 throttled=yes installed=28 discarded=8 failed=0 cancelled=8 rejected=0 drainMs=1800 residualWorkers=0 residualBuffer=0 issues=none"),
    ]
}
