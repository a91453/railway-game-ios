import Foundation

// Decision 1576 (MAP3D-SHADOW-PROXY-64M-BUDGET-SPEC): four runtime contracts
// inside the 3D map's 512 m chunks, on the 8 x 8 grid of 64 m squares that
// `Map3DSeeThrough` already keeps a chunk's city tops on:
//
// 1. a shadow proxy of each building (one box, or a box on a podium), sorted
//    by the 2D Morton (Z-order) code of its 64 m square into one index
//    buffer, so the sun's shadow pass draws only the squares near its square
//    in at most four index ranges, never the arcades, balconies and roof
//    plant;
// 2. a chunk's buildings split into a `body` (shell and roof massing) and a
//    `detail` (arcades, balconies, awnings, roof plant) that can be dropped
//    alone and replayed from a small seed summary;
// 3. a GPU residency ledger per device memory class with a 32 MiB
//    hysteresis band, so a scene near the threshold does not load and drop
//    the same chunks over and over;
// 4. a frame-sliced scheduler: at most 4 ms of buffer releases a frame
//    (6 ms in an emergency) and 6 ms of detail rebuilding, farthest and out
//    of view dropped first, nearest and ahead of the train kept and
//    prefetched.
//
// Everything is an integer: metres, cells, Morton codes, triangles,
// indices, vertices, bytes, MiB, microseconds and permille. Nothing here is
// wired to the renderer yet: `Map3DScene`, `Map3DSeeThrough`,
// `Map3DSunShadow`, `Map3DFarBoxBatch`, `Map3DSceneBudget`, decision 1512's
// `Map3DCityDenseLODBatchRegistry` and the app's Metal view keep doing what
// they do. The values marked `gameDefault` were not measured on a device
// and are listed by `pendingAssumptions` and by
// `tools/map3d-preview/map3d_shadow_proxy_64m_audit.py --pending`.

/// The device memory classes the ledger is set for.
public enum Map3DShadowProxySubgridDeviceClass: String, Sendable, Equatable, Codable, CaseIterable {
    case gb4
    case gb6
    case gb8
    case gb12Plus
}

/// The three states of the GPU residency ledger's gate.
public enum Map3DShadowProxySubgridLedgerState: String, Sendable, Equatable, Codable, CaseIterable {
    /// At or under the threshold (or back under it by the hysteresis band).
    case normal
    /// Over the threshold: the radii shrink, detail goes first, no prefetch
    /// of detail ahead.
    case sheddingActive
    /// Over the hard ceiling: the radii shrink further, the release slice is
    /// 6 ms, nothing is prefetched and nothing rebuilt.
    case emergencyShedding
}

/// How the shadow pass draws the squares it chose.
public enum Map3DShadowProxySubgridRangeMode: String, Sendable, Equatable, Codable, CaseIterable {
    /// One range from the first chosen square's indices to the last's.
    case singleDrawRange
    /// The chosen squares' own runs, the closest merged until at most
    /// ``Map3DShadowProxySubgridRegistry/maxMergedRanges`` are left.
    case mergedRanges
}

/// The two parts of a chunk's buildings.
public enum Map3DShadowProxySubgridSegment: String, Sendable, Equatable, Codable, CaseIterable {
    /// The shell and roof massing, with the shadow proxy.
    case body
    /// Arcades, balconies, awnings and roof plant.
    case detail
}

/// Where a constant's value comes from.
public enum Map3DShadowProxySubgridValueKind: String, Sendable, Equatable, Codable, CaseIterable {
    /// Follows from arithmetic, a data layout or existing code; no
    /// measurement moves it.
    case exactMath
    /// The game's choice, not yet measured on a device.
    case gameDefault
}

/// What a standard verification case checks.
public enum Map3DShadowProxySubgridCaseKind: String, Sendable, Equatable, Codable, CaseIterable {
    case mortonEncode
    case mortonDecode
    case mortonBijection
    case proxyBox
    case rangeMerge
    case extentClamp
    case residency
    case ledger
    case dropSlice
    case rebuildSlice
    case lookahead
}

/// One named constant of the contract.
public struct Map3DShadowProxySubgridConstant: Sendable, Equatable, Codable {
    public var name: String
    public var value: Int
    public var unit: String
    public var kind: Map3DShadowProxySubgridValueKind
    public var note: String

    public init(name: String, value: Int, unit: String, kind: Map3DShadowProxySubgridValueKind, note: String) {
        self.name = name
        self.value = value
        self.unit = unit
        self.kind = kind
        self.note = note
    }
}

/// One device class's radii and ledger limits (all `gameDefault`).
public struct Map3DShadowProxySubgridDeviceBudget: Sendable, Equatable, Codable {
    public var device: Map3DShadowProxySubgridDeviceClass
    /// How far from the camera (or the point ahead) a chunk's body stays.
    public var bodyRadiusMeters: Int
    /// How far its detail stays.
    public var detailRadiusMeters: Int
    /// Over this the gate starts shedding.
    public var thresholdMiB: Int
    /// Over this the gate sheds in an emergency.
    public var hardCeilingMiB: Int

    public init(device: Map3DShadowProxySubgridDeviceClass, bodyRadiusMeters: Int, detailRadiusMeters: Int,
                thresholdMiB: Int, hardCeilingMiB: Int) {
        self.device = device
        self.bodyRadiusMeters = bodyRadiusMeters
        self.detailRadiusMeters = detailRadiusMeters
        self.thresholdMiB = thresholdMiB
        self.hardCeilingMiB = hardCeilingMiB
    }
}

/// A value this contract takes from existing code, which must still say so.
public struct Map3DShadowProxySubgridBoundary: Sendable, Equatable, Codable {
    /// The type and the property, as in the code.
    public var symbol: String
    /// The file that declares it, from the repository's root.
    public var file: String
    /// The property's name in that file.
    public var name: String
    /// The literal the file writes after `=`.
    public var literal: String
    /// The same value as an integer in ``unit``.
    public var value: Int
    public var unit: String

    public init(symbol: String, file: String, name: String, literal: String, value: Int, unit: String) {
        self.symbol = symbol
        self.file = file
        self.name = name
        self.literal = literal
        self.value = value
        self.unit = unit
    }
}

/// An operating scenario: a camera following a train (or standing still)
/// over a window of chunks, frame by frame.
public struct Map3DShadowProxySubgridScenario: Sendable, Equatable, Codable {
    public var id: String
    public var slug: String
    public var title: String
    public var device: Map3DShadowProxySubgridDeviceClass
    /// The window of chunks: its north-west chunk and its size in chunks.
    public var originColumn: Int
    public var originRow: Int
    public var columns: Int
    public var rows: Int
    /// The seed of every chunk's lots (with the chunk's column and row).
    public var seed: UInt64
    /// Lots tried in each chunk; those in an empty square are not built.
    public var lots: Int
    /// The share of lots that are a tower on a podium (two boxes).
    public var steppedPermille: Int
    /// Squares with no buildings (water, parks, yards), bit `row * 8 + column`.
    public var emptyCellMask: UInt64
    /// Triangles of a building's body, one box or a stepped one.
    public var bodyTrianglesSingle: Int
    public var bodyTrianglesStepped: Int
    /// Triangles of a building's detail.
    public var detailTriangles: Int
    public var maxHeightMeters: Int
    /// Where the camera looks at frame 0, in world metres (x east, z south).
    public var startX: Int
    public var startZ: Int
    /// Which way it moves, each `-1`, `0` or `1`.
    public var headingX: Int
    public var headingZ: Int
    public var speedKmh: Int
    public var frames: Int
    /// The sun shadow square's half side asked for (clamped to `220 ... 1_800`).
    public var shadowExtentMeters: Int
    public var rangeMode: Map3DShadowProxySubgridRangeMode
    /// What else the GPU holds: terrain, roads, textures, the shadow map.
    public var fixedResidentMiB: Int
    /// A spike of other memory (a texture pack, the weather) over
    /// `spikeFromFrame ..< spikeUntilFrame`, repeated every
    /// `spikePeriodFrames` frames when that is above zero.
    public var spikeMiB: Int
    public var spikeFromFrame: Int
    public var spikeUntilFrame: Int
    public var spikePeriodFrames: Int
    /// ``Map3DShadowProxySubgridEngine/summary(of:)``, verbatim.
    public var expected: String

    public init(id: String, slug: String, title: String, device: Map3DShadowProxySubgridDeviceClass,
                originColumn: Int, originRow: Int, columns: Int, rows: Int, seed: UInt64, lots: Int,
                steppedPermille: Int, emptyCellMask: UInt64, bodyTrianglesSingle: Int, bodyTrianglesStepped: Int,
                detailTriangles: Int, maxHeightMeters: Int, startX: Int, startZ: Int, headingX: Int, headingZ: Int,
                speedKmh: Int, frames: Int, shadowExtentMeters: Int, rangeMode: Map3DShadowProxySubgridRangeMode,
                fixedResidentMiB: Int, spikeMiB: Int, spikeFromFrame: Int, spikeUntilFrame: Int, spikePeriodFrames: Int,
                expected: String) {
        self.id = id
        self.slug = slug
        self.title = title
        self.device = device
        self.originColumn = originColumn
        self.originRow = originRow
        self.columns = columns
        self.rows = rows
        self.seed = seed
        self.lots = lots
        self.steppedPermille = steppedPermille
        self.emptyCellMask = emptyCellMask
        self.bodyTrianglesSingle = bodyTrianglesSingle
        self.bodyTrianglesStepped = bodyTrianglesStepped
        self.detailTriangles = detailTriangles
        self.maxHeightMeters = maxHeightMeters
        self.startX = startX
        self.startZ = startZ
        self.headingX = headingX
        self.headingZ = headingZ
        self.speedKmh = speedKmh
        self.frames = frames
        self.shadowExtentMeters = shadowExtentMeters
        self.rangeMode = rangeMode
        self.fixedResidentMiB = fixedResidentMiB
        self.spikeMiB = spikeMiB
        self.spikeFromFrame = spikeFromFrame
        self.spikeUntilFrame = spikeUntilFrame
        self.spikePeriodFrames = spikePeriodFrames
        self.expected = expected
    }
}

/// A standard verification case: a kind, its integer inputs and the
/// outcome ``Map3DShadowProxySubgridEngine/outcome(of:)`` must write.
public struct Map3DShadowProxySubgridCase: Sendable, Equatable, Codable {
    public var id: String
    public var title: String
    public var kind: Map3DShadowProxySubgridCaseKind
    public var inputs: [Int]
    public var expected: String

    public init(id: String, title: String, kind: Map3DShadowProxySubgridCaseKind, inputs: [Int], expected: String) {
        self.id = id
        self.title = title
        self.kind = kind
        self.inputs = inputs
        self.expected = expected
    }
}

/// The constants, device table, boundaries, scenarios and cases of
/// decision 1576.
public enum Map3DShadowProxySubgridRegistry {
    // MARK: Grid and Morton order (exactMath)

    public static let chunkSizeMeters = 512
    public static let subgridCellsPerSide = 8
    public static let subgridCellMeters = 64
    public static let subgridCellCount = 64
    public static let mortonBitsPerAxis = 3
    public static let mapDetailRadiusMeters = 2_000

    // MARK: Shadow proxy (exactMath)

    public static let singleBoxTriangles = 12
    public static let singleBoxIndices = 36
    public static let singleBoxVertices = 8
    public static let steppedBoxTriangles = 24
    public static let steppedBoxIndices = 72
    public static let steppedBoxVertices = 16
    public static let indicesPerTriangle = 3
    public static let proxyVertexStrideBytes = 12
    public static let indexBytes = 4
    public static let sceneVertexStrideBytes = 32
    public static let shadowExtentMinMeters = 220
    public static let shadowExtentMaxMeters = 1_800
    public static let shadowCoverPermille = 1_415

    // MARK: Units (exactMath)

    public static let mebibyteBytes = 1_048_576
    public static let permilleBase = 1_000
    public static let metresPerKilometre = 1_000
    public static let secondsPerHour = 3_600

    // MARK: The game's choices (gameDefault)

    public static let maxMergedRanges = 4
    public static let casterReachPermille = 2_000
    public static let residencyHysteresisMeters = 64
    public static let hysteresisMiB = 32
    public static let dropSliceBudgetUs = 4_000
    public static let emergencyDropSliceBudgetUs = 6_000
    public static let rebuildSliceBudgetUs = 6_000
    public static let dropFixedCostUs = 120
    public static let dropBytesPerMicrosecond = 65_536
    public static let rebuildFixedCostUs = 200
    public static let rebuildVerticesPerMicrosecond = 24
    public static let prefetchLookaheadSeconds = 10
    public static let frameMilliseconds = 16
    public static let sheddingBodyRadiusPermille = 750
    public static let sheddingDetailRadiusPermille = 500
    public static let emergencyBodyRadiusPermille = 500
    public static let emergencyDetailRadiusPermille = 250
    public static let detailSummaryBytesPerChunk = 64
    public static let detailSummaryBytesPerLot = 8
    public static let lotHalfMinMeters = 4
    public static let lotHalfSpanMeters = 13
    public static let lotMinHeightMeters = 8

    // MARK: Algorithm constants (published values, not tunable)

    /// SplitMix64's increment, multipliers and shifts.
    public static let splitMixIncrement: UInt64 = 0x9E37_79B9_7F4A_7C15
    public static let splitMixMultiplierA: UInt64 = 0xBF58_476D_1CE4_E5B9
    public static let splitMixMultiplierB: UInt64 = 0x94D0_49BB_1331_11EB
    public static let splitMixShiftA: UInt64 = 30
    public static let splitMixShiftB: UInt64 = 27
    public static let splitMixShiftC: UInt64 = 31
    /// How a chunk's column and row move the scenario's seed.
    public static let chunkSeedRowMultiplier: UInt64 = 0xD6E8_FEB8_6659_FD93
    public static let chunkSeedColumnMultiplier: UInt64 = 0xC2B2_AE3D_27D4_EB4F
    /// 64-bit FNV-1a.
    public static let fnvOffsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    public static let fnvPrime: UInt64 = 0x0000_0100_0000_01B3
    public static let hexRadix = 16
    public static let digestHexDigits = 16

    /// FNV-1a 64 of every scenario's and case's line, `S01` to `C16`, each
    /// `<id> <expected>`, joined by a line feed; the decision and the audit
    /// write the same.
    public static let expectedDigest = "e0eb5545750ec7a2"

    public static let constants: [Map3DShadowProxySubgridConstant] = [
        .init(name: "chunkSizeMeters", value: chunkSizeMeters, unit: "m", kind: .exactMath, note: "Map3DScene.chunkSize, unchanged"),
        .init(name: "subgridCellsPerSide", value: subgridCellsPerSide, unit: "cells", kind: .exactMath, note: "Map3DSeeThrough.cells"),
        .init(name: "subgridCellMeters", value: subgridCellMeters, unit: "m", kind: .exactMath, note: "512 / 8"),
        .init(name: "subgridCellCount", value: subgridCellCount, unit: "cells", kind: .exactMath, note: "8 x 8"),
        .init(name: "mortonBitsPerAxis", value: mortonBitsPerAxis, unit: "bits", kind: .exactMath, note: "2 to the 3rd is 8"),
        .init(name: "mapDetailRadiusMeters", value: mapDetailRadiusMeters, unit: "m", kind: .exactMath, note: "Map3DScene.detailRadius, the most a body radius may be"),
        .init(name: "singleBoxTriangles", value: singleBoxTriangles, unit: "triangles", kind: .exactMath, note: "six faces of two"),
        .init(name: "singleBoxIndices", value: singleBoxIndices, unit: "indices", kind: .exactMath, note: "12 x 3"),
        .init(name: "singleBoxVertices", value: singleBoxVertices, unit: "vertices", kind: .exactMath, note: "a box's corners, shared: depth needs no normals"),
        .init(name: "steppedBoxTriangles", value: steppedBoxTriangles, unit: "triangles", kind: .exactMath, note: "two boxes"),
        .init(name: "steppedBoxIndices", value: steppedBoxIndices, unit: "indices", kind: .exactMath, note: "24 x 3"),
        .init(name: "steppedBoxVertices", value: steppedBoxVertices, unit: "vertices", kind: .exactMath, note: "two boxes' corners"),
        .init(name: "indicesPerTriangle", value: indicesPerTriangle, unit: "indices", kind: .exactMath, note: "a triangle list"),
        .init(name: "proxyVertexStrideBytes", value: proxyVertexStrideBytes, unit: "B", kind: .exactMath, note: "three 4-byte coordinates"),
        .init(name: "indexBytes", value: indexBytes, unit: "B", kind: .exactMath, note: "a 32-bit index"),
        .init(name: "sceneVertexStrideBytes", value: sceneVertexStrideBytes, unit: "B", kind: .exactMath, note: "Map3DPackedVertex: 12 + 4 + 4 + 8 + 4"),
        .init(name: "shadowExtentMinMeters", value: shadowExtentMinMeters, unit: "m", kind: .exactMath, note: "Map3DSunShadow.nearest"),
        .init(name: "shadowExtentMaxMeters", value: shadowExtentMaxMeters, unit: "m", kind: .exactMath, note: "Map3DSunShadow.farthest"),
        .init(name: "shadowCoverPermille", value: shadowCoverPermille, unit: "permille", kind: .exactMath, note: "the square root of 2 rounded up: a square turned any way"),
        .init(name: "mebibyteBytes", value: mebibyteBytes, unit: "B", kind: .exactMath, note: "1024 x 1024"),
        .init(name: "permilleBase", value: permilleBase, unit: "permille", kind: .exactMath, note: "1000 permille is one"),
        .init(name: "metresPerKilometre", value: metresPerKilometre, unit: "m", kind: .exactMath, note: "a kilometre"),
        .init(name: "secondsPerHour", value: secondsPerHour, unit: "s", kind: .exactMath, note: "an hour"),
        .init(name: "maxMergedRanges", value: maxMergedRanges, unit: "ranges", kind: .gameDefault, note: "draws of one chunk's shadow proxies"),
        .init(name: "casterReachPermille", value: casterReachPermille, unit: "permille", kind: .gameDefault, note: "a shadow up to twice a building's height long"),
        .init(name: "residencyHysteresisMeters", value: residencyHysteresisMeters, unit: "m", kind: .gameDefault, note: "one square past a radius before a segment goes"),
        .init(name: "hysteresisMiB", value: hysteresisMiB, unit: "MiB", kind: .gameDefault, note: "below the threshold before shedding ends"),
        .init(name: "dropSliceBudgetUs", value: dropSliceBudgetUs, unit: "us", kind: .gameDefault, note: "buffer releases a frame"),
        .init(name: "emergencyDropSliceBudgetUs", value: emergencyDropSliceBudgetUs, unit: "us", kind: .gameDefault, note: "buffer releases a frame over the hard ceiling"),
        .init(name: "rebuildSliceBudgetUs", value: rebuildSliceBudgetUs, unit: "us", kind: .gameDefault, note: "detail replay a frame"),
        .init(name: "dropFixedCostUs", value: dropFixedCostUs, unit: "us", kind: .gameDefault, note: "one buffer release"),
        .init(name: "dropBytesPerMicrosecond", value: dropBytesPerMicrosecond, unit: "B", kind: .gameDefault, note: "released bytes a microsecond"),
        .init(name: "rebuildFixedCostUs", value: rebuildFixedCostUs, unit: "us", kind: .gameDefault, note: "one chunk's replay set-up and upload"),
        .init(name: "rebuildVerticesPerMicrosecond", value: rebuildVerticesPerMicrosecond, unit: "vertices", kind: .gameDefault, note: "replayed vertices a microsecond"),
        .init(name: "prefetchLookaheadSeconds", value: prefetchLookaheadSeconds, unit: "s", kind: .gameDefault, note: "how far ahead of the train is kept"),
        .init(name: "frameMilliseconds", value: frameMilliseconds, unit: "ms", kind: .gameDefault, note: "a frame at 60 fps, whole"),
        .init(name: "sheddingBodyRadiusPermille", value: sheddingBodyRadiusPermille, unit: "permille", kind: .gameDefault, note: "body radius while shedding"),
        .init(name: "sheddingDetailRadiusPermille", value: sheddingDetailRadiusPermille, unit: "permille", kind: .gameDefault, note: "detail radius while shedding"),
        .init(name: "emergencyBodyRadiusPermille", value: emergencyBodyRadiusPermille, unit: "permille", kind: .gameDefault, note: "body radius in an emergency"),
        .init(name: "emergencyDetailRadiusPermille", value: emergencyDetailRadiusPermille, unit: "permille", kind: .gameDefault, note: "detail radius in an emergency"),
        .init(name: "detailSummaryBytesPerChunk", value: detailSummaryBytesPerChunk, unit: "B", kind: .gameDefault, note: "a dropped detail's summary: column, row, seed, counts, digest"),
        .init(name: "detailSummaryBytesPerLot", value: detailSummaryBytesPerLot, unit: "B", kind: .gameDefault, note: "and its lots' ids"),
        .init(name: "lotHalfMinMeters", value: lotHalfMinMeters, unit: "m", kind: .gameDefault, note: "the scenarios' smallest half footprint"),
        .init(name: "lotHalfSpanMeters", value: lotHalfSpanMeters, unit: "m", kind: .gameDefault, note: "the spread of half footprints"),
        .init(name: "lotMinHeightMeters", value: lotMinHeightMeters, unit: "m", kind: .gameDefault, note: "the scenarios' lowest building"),
    ]

    public static let deviceBudgets: [Map3DShadowProxySubgridDeviceBudget] = [
        .init(device: .gb4, bodyRadiusMeters: 600, detailRadiusMeters: 200, thresholdMiB: 260, hardCeilingMiB: 320),
        .init(device: .gb6, bodyRadiusMeters: 900, detailRadiusMeters: 280, thresholdMiB: 380, hardCeilingMiB: 460),
        .init(device: .gb8, bodyRadiusMeters: 1_200, detailRadiusMeters: 360, thresholdMiB: 520, hardCeilingMiB: 620),
        .init(device: .gb12Plus, bodyRadiusMeters: 1_600, detailRadiusMeters: 480, thresholdMiB: 720, hardCeilingMiB: 860),
    ]

    public static let boundaries: [Map3DShadowProxySubgridBoundary] = [
        .init(symbol: "Map3DScene.chunkSize", file: "Sources/GamePresentation/Map3DScene.swift", name: "chunkSize", literal: "512", value: 512, unit: "m"),
        .init(symbol: "Map3DScene.detailRadius", file: "Sources/GamePresentation/Map3DScene.swift", name: "detailRadius", literal: "2_000", value: 2_000, unit: "m"),
        .init(symbol: "Map3DSeeThrough.cells", file: "Sources/GamePresentation/Map3DSeeThrough.swift", name: "cells", literal: "8", value: 8, unit: "cells"),
        .init(symbol: "Map3DSunShadow.nearest", file: "Sources/GamePresentation/Map3DSunShadow.swift", name: "nearest", literal: "220", value: 220, unit: "m"),
        .init(symbol: "Map3DSunShadow.farthest", file: "Sources/GamePresentation/Map3DSunShadow.swift", name: "farthest", literal: "1_800", value: 1_800, unit: "m"),
        .init(symbol: "Map3DSunShadow.interval", file: "Sources/GamePresentation/Map3DSunShadow.swift", name: "interval", literal: "0.25", value: 250, unit: "ms"),
        .init(symbol: "Map3DSunShadow.loweredInterval", file: "Sources/GamePresentation/Map3DSunShadow.swift", name: "loweredInterval", literal: "1.0", value: 1_000, unit: "ms"),
    ]

    public static func budget(_ device: Map3DShadowProxySubgridDeviceClass) -> Map3DShadowProxySubgridDeviceBudget {
        deviceBudgets.first { budget in budget.device == device } ?? deviceBudgets[0]
    }

    /// Twelve operating scenarios. Their buildings, triangles and fixed
    /// memory are representative game values, not measurements.
    public static let scenarios: [Map3DShadowProxySubgridScenario] = [
        .init(id: "S01", slug: "taipei-main-station-gb4-follow", title: "台北車站 gb4 跟車 90 km/h 向東", device: .gb4, originColumn: 20, originRow: 20, columns: 5, rows: 4, seed: 0x15760001, lots: 420, steppedPermille: 250, emptyCellMask: 0x0, bodyTrianglesSingle: 36, bodyTrianglesStepped: 72, detailTriangles: 160, maxHeightMeters: 96, startX: 10_952, startZ: 11_052, headingX: 1, headingZ: 0, speedKmh: 90, frames: 900, shadowExtentMeters: 520, rangeMode: .mergedRanges, fixedResidentMiB: 150, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb4;chunks=20;lots=8400;firstChunk=6932aa278f3d58f3;shadow=cells:701/767,ranges:30,drawn:209772,exact:208872,baseline:3099276,savings:932,bodyOnlySavings:691;peakMiB=188;finalMiB=188;state=normal;transitions=0;sheddingFrames=0;loads=2;drops=0;dropUsMax=0;dropDeferred=0;rebuilds=0;rebuildUsMax=0;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=1;summaryBytes=0"),
        .init(id: "S02", slug: "taipei-xinyi-hover-gb6", title: "台北信義 gb6 靜止俯視超高密", device: .gb6, originColumn: 30, originRow: 30, columns: 5, rows: 5, seed: 0x15760002, lots: 560, steppedPermille: 450, emptyCellMask: 0x0, bodyTrianglesSingle: 36, bodyTrianglesStepped: 72, detailTriangles: 180, maxHeightMeters: 200, startX: 16_640, startZ: 16_640, headingX: 1, headingZ: 0, speedKmh: 0, frames: 600, shadowExtentMeters: 900, rangeMode: .mergedRanges, fixedResidentMiB: 220, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb6;chunks=25;lots=14000;firstChunk=d1a45612a496d882;shadow=cells:1344/1344,ranges:21,drawn:617976,exact:617976,baseline:8204328,savings:924,bodyOnlySavings:666;peakMiB=339;finalMiB=339;state=normal;transitions=0;sheddingFrames=0;loads=0;drops=0;dropUsMax=0;dropDeferred=0;rebuilds=0;rebuildUsMax=0;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=0"),
        .init(id: "S03", slug: "thsr-300kmh-taichung-gb6", title: "高鐵 300 km/h 台中進站 gb6", device: .gb6, originColumn: 40, originRow: 40, columns: 11, rows: 5, seed: 0x15760003, lots: 380, steppedPermille: 300, emptyCellMask: 0x0, bodyTrianglesSingle: 36, bodyTrianglesStepped: 72, detailTriangles: 160, maxHeightMeters: 120, startX: 21_604, startZ: 21_760, headingX: 1, headingZ: 0, speedKmh: 300, frames: 1_800, shadowExtentMeters: 700, rangeMode: .mergedRanges, fixedResidentMiB: 200, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb6;chunks=55;lots=20900;firstChunk=ea7bfcf1c3a0924d;shadow=cells:1343/1658,ranges:64,drawn:380592,exact:378396,baseline:6126312,savings:937,bodyOnlySavings:724;peakMiB=325;finalMiB=318;state=normal;transitions=0;sheddingFrames=0;loads=25;drops=37;dropUsMax=440;dropDeferred=0;rebuilds=13;rebuildUsMax=6000;rebuildDeferred=13;detailMisses=0;missesWithoutLookahead=20;summaryBytes=46560"),
        .init(id: "S04", slug: "thsr-300kmh-dense-gb4-prefetch", title: "高鐵 300 km/h 高密 gb4 前方預取", device: .gb4, originColumn: 50, originRow: 50, columns: 9, rows: 3, seed: 0x15760004, lots: 520, steppedPermille: 350, emptyCellMask: 0x0, bodyTrianglesSingle: 36, bodyTrianglesStepped: 72, detailTriangles: 200, maxHeightMeters: 150, startX: 26_212, startZ: 26_368, headingX: 1, headingZ: 0, speedKmh: 300, frames: 1_500, shadowExtentMeters: 520, rangeMode: .mergedRanges, fixedResidentMiB: 150, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb4;chunks=27;lots=14040;firstChunk=5230cd8ad196d169;shadow=cells:779/959,ranges:31,drawn:310932,exact:308520,baseline:5813244,savings:946,bodyOnlySavings:725;peakMiB=234;finalMiB=223;state=normal;transitions=0;sheddingFrames=0;loads=12;drops=13;dropUsMax=329;dropDeferred=0;rebuilds=3;rebuildUsMax=6000;rebuildDeferred=663;detailMisses=0;missesWithoutLookahead=8;summaryBytes=16896"),
        .init(id: "S05", slug: "tokyo-marunouchi-gb8-north", title: "東京丸之內 gb8 60 km/h 向北", device: .gb8, originColumn: 60, originRow: 60, columns: 6, rows: 9, seed: 0x15760005, lots: 540, steppedPermille: 400, emptyCellMask: 0x0, bodyTrianglesSingle: 40, bodyTrianglesStepped: 80, detailTriangles: 190, maxHeightMeters: 180, startX: 32_044, startZ: 33_992, headingX: 0, headingZ: -1, speedKmh: 60, frames: 1_200, shadowExtentMeters: 1_100, rangeMode: .mergedRanges, fixedResidentMiB: 300, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb8;chunks=54;lots=29160;firstChunk=78835f5656624bf0;shadow=cells:1791/1791,ranges:28,drawn:761220,exact:761220,baseline:11155800,savings:931,bodyOnlySavings:700;peakMiB=476;finalMiB=476;state=normal;transitions=0;sheddingFrames=0;loads=2;drops=3;dropUsMax=289;dropDeferred=0;rebuilds=2;rebuildUsMax=6000;rebuildDeferred=4;detailMisses=0;missesWithoutLookahead=2;summaryBytes=4384"),
        .init(id: "S06", slug: "osaka-umeda-gb12plus-south", title: "大阪梅田 gb12Plus 120 km/h 向南", device: .gb12Plus, originColumn: 70, originRow: 70, columns: 8, rows: 9, seed: 0x15760006, lots: 500, steppedPermille: 400, emptyCellMask: 0x0, bodyTrianglesSingle: 40, bodyTrianglesStepped: 80, detailTriangles: 190, maxHeightMeters: 170, startX: 37_636, startZ: 36_964, headingX: 0, headingZ: 1, speedKmh: 120, frames: 1_200, shadowExtentMeters: 1_400, rangeMode: .mergedRanges, fixedResidentMiB: 420, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb12Plus;chunks=72;lots=36000;firstChunk=159882f23de1ea32;shadow=cells:3058/3070,ranges:57,drawn:1204128,exact:1204128,baseline:17707200,savings:931,bodyOnlySavings:701;peakMiB=680;finalMiB=663;state=normal;transitions=0;sheddingFrames=0;loads=10;drops=5;dropUsMax=276;dropDeferred=0;rebuilds=4;rebuildUsMax=6000;rebuildDeferred=8;detailMisses=0;missesWithoutLookahead=10;summaryBytes=12192"),
        .init(id: "S07", slug: "hong-kong-kowloon-gb4-emergency", title: "香港九龍 gb4 外部記憶體突增緊急卸載", device: .gb4, originColumn: 80, originRow: 80, columns: 5, rows: 5, seed: 0x15760007, lots: 600, steppedPermille: 500, emptyCellMask: 0x0, bodyTrianglesSingle: 40, bodyTrianglesStepped: 80, detailTriangles: 220, maxHeightMeters: 220, startX: 42_240, startZ: 42_240, headingX: 1, headingZ: 0, speedKmh: 40, frames: 1_200, shadowExtentMeters: 600, rangeMode: .mergedRanges, fixedResidentMiB: 170, spikeMiB: 160, spikeFromFrame: 200, spikeUntilFrame: 520, spikePeriodFrames: 0,
              expected: "device=gb4;chunks=25;lots=15000;firstChunk=a752cab9d16e8337;shadow=cells:768/768,ranges:12,drawn:390888,exact:390888,baseline:6054960,savings:935,bodyOnlySavings:700;peakMiB=371;finalMiB=244;state=normal;transitions=2;sheddingFrames=320;loads=5;drops=2;dropUsMax=364;dropDeferred=0;rebuilds=1;rebuildUsMax=6000;rebuildDeferred=202;detailMisses=2;missesWithoutLookahead=2;summaryBytes=0"),
        .init(id: "S08", slug: "hualien-town-gb4-sparse", title: "花蓮小鎮 gb4 稀疏街廓", device: .gb4, originColumn: 90, originRow: 90, columns: 5, rows: 3, seed: 0x15760008, lots: 90, steppedPermille: 100, emptyCellMask: 0x6DB6DB6DB6DB6DB6, bodyTrianglesSingle: 24, bodyTrianglesStepped: 48, detailTriangles: 90, maxHeightMeters: 30, startX: 46_692, startZ: 46_848, headingX: 1, headingZ: 0, speedKmh: 110, frames: 900, shadowExtentMeters: 400, rangeMode: .mergedRanges, fixedResidentMiB: 120, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb4;chunks=15;lots=490;firstChunk=13ba80b71bc26302;shadow=cells:103/204,ranges:24,drawn:7560,exact:7560,baseline:136494,savings:944,bodyOnlySavings:751;peakMiB=122;finalMiB=121;state=normal;transitions=0;sheddingFrames=0;loads=3;drops=1;dropUsMax=124;dropDeferred=0;rebuilds=1;rebuildUsMax=470;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=312"),
        .init(id: "S09", slug: "riverside-holes-merge-gb6", title: "河岸空洞多區間合併 gb6", device: .gb6, originColumn: 100, originRow: 100, columns: 5, rows: 5, seed: 0x15760009, lots: 420, steppedPermille: 300, emptyCellMask: 0x18581A1818581A18, bodyTrianglesSingle: 36, bodyTrianglesStepped: 72, detailTriangles: 160, maxHeightMeters: 110, startX: 52_480, startZ: 52_480, headingX: 1, headingZ: 0, speedKmh: 0, frames: 300, shadowExtentMeters: 260, rangeMode: .mergedRanges, fixedResidentMiB: 200, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb6;chunks=25;lots=7233;firstChunk=8ef8b71a2185ff9a;shadow=cells:218/396,ranges:30,drawn:70920,exact:70272,baseline:1636044,savings:956,bodyOnlySavings:808;peakMiB=254;finalMiB=254;state=normal;transitions=0;sheddingFrames=0;loads=0;drops=0;dropUsMax=0;dropDeferred=0;rebuilds=0;rebuildUsMax=0;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=0"),
        .init(id: "S10", slug: "riverside-single-draw-range-gb6", title: "河岸空洞單區間對照 gb6", device: .gb6, originColumn: 100, originRow: 100, columns: 5, rows: 5, seed: 0x15760009, lots: 420, steppedPermille: 300, emptyCellMask: 0x18581A1818581A18, bodyTrianglesSingle: 36, bodyTrianglesStepped: 72, detailTriangles: 160, maxHeightMeters: 110, startX: 52_480, startZ: 52_480, headingX: 1, headingZ: 0, speedKmh: 0, frames: 300, shadowExtentMeters: 260, rangeMode: .singleDrawRange, fixedResidentMiB: 200, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb6;chunks=25;lots=7233;firstChunk=8ef8b71a2185ff9a;shadow=cells:218/396,ranges:9,drawn:101196,exact:70272,baseline:1636044,savings:938,bodyOnlySavings:727;peakMiB=254;finalMiB=254;state=normal;transitions=0;sheddingFrames=0;loads=0;drops=0;dropUsMax=0;dropDeferred=0;rebuilds=0;rebuildUsMax=0;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=0"),
        .init(id: "S11", slug: "threshold-hover-hysteresis-gb6", title: "門檻邊緣週期突增遲滯防抖 gb6", device: .gb6, originColumn: 110, originRow: 110, columns: 6, rows: 5, seed: 0x1576000B, lots: 520, steppedPermille: 400, emptyCellMask: 0x0, bodyTrianglesSingle: 40, bodyTrianglesStepped: 80, detailTriangles: 200, maxHeightMeters: 160, startX: 57_544, startZ: 57_600, headingX: 1, headingZ: 0, speedKmh: 30, frames: 1_500, shadowExtentMeters: 600, rangeMode: .mergedRanges, fixedResidentMiB: 255, spikeMiB: 12, spikeFromFrame: 0, spikeUntilFrame: 60, spikePeriodFrames: 120,
              expected: "device=gb6;chunks=30;lots=15600;firstChunk=20cce9f4b629ebd4;shadow=cells:1160/1344,ranges:44,drawn:481284,exact:480240,baseline:8398080,savings:942,bodyOnlySavings:739;peakMiB=376;finalMiB=376;state=normal;transitions=6;sheddingFrames=3;loads=27;drops=39;dropUsMax=2699;dropDeferred=0;rebuilds=12;rebuildUsMax=6000;rebuildDeferred=1060;detailMisses=226;missesWithoutLookahead=226;summaryBytes=4224"),
        .init(id: "S12", slug: "kaohsiung-harbour-gb8-west", title: "高雄港 gb8 130 km/h 向西", device: .gb8, originColumn: 120, originRow: 120, columns: 9, rows: 5, seed: 0x1576000C, lots: 440, steppedPermille: 300, emptyCellMask: 0xFFFFFF0000000000, bodyTrianglesSingle: 36, bodyTrianglesStepped: 72, detailTriangles: 160, maxHeightMeters: 140, startX: 64_812, startZ: 62_564, headingX: -1, headingZ: 0, speedKmh: 130, frames: 1_200, shadowExtentMeters: 800, rangeMode: .mergedRanges, fixedResidentMiB: 330, spikeMiB: 0, spikeFromFrame: 0, spikeUntilFrame: 0, spikePeriodFrames: 0,
              expected: "device=gb8;chunks=45;lots=12493;firstChunk=1a29c0263e9326e8;shadow=cells:1040/1118,ranges:41,drawn:343188,exact:343188,baseline:4857780,savings:929,bodyOnlySavings:688;peakMiB=408;finalMiB=407;state=normal;transitions=0;sheddingFrames=0;loads=5;drops=8;dropUsMax=193;dropDeferred=0;rebuilds=4;rebuildUsMax=5800;rebuildDeferred=0;detailMisses=0;missesWithoutLookahead=0;summaryBytes=4512"),    ]

    /// Sixteen standard cases, one formula each.
    public static let cases: [Map3DShadowProxySubgridCase] = [
        .init(id: "C01", title: "Morton 編碼 (5, 3)", kind: .mortonEncode, inputs: [5, 3], expected: "code=27"),
        .init(id: "C02", title: "Morton 解碼 42", kind: .mortonDecode, inputs: [42], expected: "column=0;row=7"),
        .init(id: "C03", title: "8 x 8 雙射", kind: .mortonBijection, inputs: [], expected: "cells=64;distinct=64;roundTrip=64;rejected=3"),
        .init(id: "C04", title: "三單盒加兩階梯盒", kind: .proxyBox, inputs: [3, 2], expected: "triangles=84;indices=252;vertices=56;bytes=1680"),
        .init(id: "C05", title: "一個空洞兩段", kind: .rangeMerge, inputs: [0, 36, 0xFF3F, 0, 0xFFFF, 0], expected: "runs=2;ranges=2;spans=0..216,288..576;drawn=504;exact=504;waste=0"),
        .init(id: "C06", title: "九段併成四段", kind: .rangeMerge, inputs: [0, 36, 0xF005555, 0, 0xFFFFFFFF, 0], expected: "runs=9;ranges=4;spans=0..396,432..468,504..540,864..1008;drawn=612;exact=432;waste=180"),
        .init(id: "C07", title: "同上單區間", kind: .rangeMerge, inputs: [1, 36, 0xF005555, 0, 0xFFFFFFFF, 0], expected: "runs=9;ranges=1;spans=0..1008;drawn=1008;exact=432;waste=576"),
        .init(id: "C08", title: "空格橋接成一段", kind: .rangeMerge, inputs: [0, 72, 545, 0, 545, 256], expected: "runs=1;ranges=1;spans=0..216;drawn=216;exact=216;waste=0"),
        .init(id: "C09", title: "陰影半徑夾在 220 到 1800 m", kind: .extentClamp, inputs: [100, 220, 900, 1800, 5000], expected: "extents=220,220,900,1800,1800;cover=311,311,1273,2547,2547"),
        .init(id: "C10", title: "gb4 平常半徑與 64 m 遲滯", kind: .residency, inputs: [0, 0, 199, 0, 0, 200, 0, 0, 263, 1, 1, 264, 1, 1, 599, 0, 0, 600, 0, 0, 663, 1, 0, 664, 1, 0], expected: "radii=600/200;199:body+detail,200:body,263:body+detail,264:body,599:body,600:none,663:body,664:none"),
        .init(id: "C11", title: "gb4 卸載中半徑", kind: .residency, inputs: [0, 1, 99, 0, 0, 100, 0, 0, 449, 0, 0, 450, 0, 0, 513, 1, 0, 514, 1, 0], expected: "radii=450/100;99:body+detail,100:body,449:body,450:none,513:body,514:none"),
        .init(id: "C12", title: "gb4 帳本三態", kind: .ledger, inputs: [0, 250, 261, 240, 229, 228, 261, 321, 300, 289, 288, 228], expected: "states=normal,sheddingActive,sheddingActive,sheddingActive,normal,sheddingActive,emergencyShedding,emergencyShedding,emergencyShedding,sheddingActive,normal;transitions=6"),
        .init(id: "C13", title: "gb6 門檻邊緣不抖", kind: .ledger, inputs: [1, 381, 360, 381, 360, 381, 360, 348, 381], expected: "states=sheddingActive,sheddingActive,sheddingActive,sheddingActive,sheddingActive,sheddingActive,normal,sheddingActive;transitions=3"),
        .init(id: "C14", title: "4 ms 卸載切片截斷", kind: .dropSlice, inputs: [4_000, 1_500, 1_500, 1_500], expected: "taken=2;spentUs=3000;deferred=1"),
        .init(id: "C15", title: "6 ms 重建跨幀", kind: .rebuildSlice, inputs: [201_600, 30_000], expected: "costs=8600,1450;frames=2;spentUs=6000,4050"),
        .init(id: "C16", title: "前方預測距離", kind: .lookahead, inputs: [300, 130, 0], expected: "lookahead=833,361,0;millimetresPerFrame=1333,577,0"),    ]

    /// Every `gameDefault` value still to be measured on a device, as
    /// `name = value unit (gameDefault)`; the audit's `--pending` prints the
    /// same lines.
    public static let pendingAssumptions: [String] = {
        var lines: [String] = []
        for constant in constants where constant.kind == .gameDefault {
            lines.append("\(constant.name) = \(constant.value) \(constant.unit) (gameDefault)")
        }
        for budget in deviceBudgets {
            let device = budget.device.rawValue
            lines.append("\(device).bodyRadiusMeters = \(budget.bodyRadiusMeters) m (gameDefault)")
            lines.append("\(device).detailRadiusMeters = \(budget.detailRadiusMeters) m (gameDefault)")
            lines.append("\(device).thresholdMiB = \(budget.thresholdMiB) MiB (gameDefault)")
            lines.append("\(device).hardCeilingMiB = \(budget.hardCeilingMiB) MiB (gameDefault)")
        }
        return lines
    }()

    /// What is wrong with the tables, or nothing.
    public static func problems() -> [String] {
        var found: [String] = []
        func require(_ holds: Bool, _ what: String) {
            if !holds { found.append(what) }
        }
        let names = constants.map { constant in constant.name }
        require(Set(names).count == names.count, "a constant is listed twice")
        require(subgridCellMeters * subgridCellsPerSide == chunkSizeMeters, "64 m squares do not tile a 512 m chunk")
        require(subgridCellsPerSide * subgridCellsPerSide == subgridCellCount, "the grid is not 8 x 8")
        require(1 << mortonBitsPerAxis == subgridCellsPerSide, "the Morton bits do not cover a side")
        require(singleBoxIndices == singleBoxTriangles * indicesPerTriangle, "a box's indices")
        require(steppedBoxIndices == steppedBoxTriangles * indicesPerTriangle, "a stepped box's indices")
        require(steppedBoxTriangles == singleBoxTriangles + singleBoxTriangles, "a stepped box is two boxes")
        require(steppedBoxVertices == singleBoxVertices + singleBoxVertices, "a stepped box's corners")
        let square = permilleBase * permilleBase
        require((shadowCoverPermille - 1) * (shadowCoverPermille - 1) < square + square
                && shadowCoverPermille * shadowCoverPermille >= square + square, "the cover is not the square root of 2 rounded up")
        require(shadowExtentMinMeters < shadowExtentMaxMeters, "the shadow extents")
        require(deviceBudgets.map { budget in budget.device } == Map3DShadowProxySubgridDeviceClass.allCases, "the device order")
        for (index, budget) in deviceBudgets.enumerated() {
            let name = budget.device.rawValue
            require(budget.detailRadiusMeters < budget.bodyRadiusMeters, "\(name): detail reaches past body")
            require(budget.bodyRadiusMeters <= mapDetailRadiusMeters, "\(name): body reaches past Map3DScene.detailRadius")
            require(budget.thresholdMiB > hysteresisMiB, "\(name): the threshold is inside the band")
            require(budget.hardCeilingMiB - budget.thresholdMiB > hysteresisMiB, "\(name): the hard ceiling is inside the band")
            if index > 0 {
                let before = deviceBudgets[index - 1]
                require(budget.bodyRadiusMeters > before.bodyRadiusMeters && budget.detailRadiusMeters > before.detailRadiusMeters
                        && budget.thresholdMiB > before.thresholdMiB && budget.hardCeilingMiB > before.hardCeilingMiB,
                        "\(name): not above \(before.device.rawValue)")
            }
        }
        require(emergencyBodyRadiusPermille <= sheddingBodyRadiusPermille && sheddingBodyRadiusPermille <= permilleBase,
                "the body radius does not shrink step by step")
        require(emergencyDetailRadiusPermille <= sheddingDetailRadiusPermille && sheddingDetailRadiusPermille <= permilleBase,
                "the detail radius does not shrink step by step")
        require(dropSliceBudgetUs <= emergencyDropSliceBudgetUs, "an emergency releases less")
        require(maxMergedRanges >= 1, "no range to draw")
        require(scenarios.map { scenario in scenario.id } == (1...12).map { number in number < 10 ? "S0\(number)" : "S\(number)" },
                "the scenarios are not S01 to S12")
        require(Set(scenarios.map { scenario in scenario.slug }).count == scenarios.count, "a scenario slug is used twice")
        for scenario in scenarios {
            require((-1...1).contains(scenario.headingX) && (-1...1).contains(scenario.headingZ), "\(scenario.id): heading")
            require(scenario.frames > 0 && scenario.columns > 0 && scenario.rows > 0 && scenario.lots > 0, "\(scenario.id): sizes")
            require(scenario.maxHeightMeters >= lotMinHeightMeters, "\(scenario.id): height")
            require(scenario.spikeFromFrame <= scenario.spikeUntilFrame, "\(scenario.id): spike")
            require(scenario.bodyTrianglesSingle >= singleBoxTriangles && scenario.bodyTrianglesStepped >= steppedBoxTriangles,
                    "\(scenario.id): a body lighter than its proxy")
        }
        require(cases.map { check in check.id } == (1...16).map { number in number < 10 ? "C0\(number)" : "C\(number)" },
                "the cases are not C01 to C16")
        require(Set(cases.map { check in check.kind }) == Set(Map3DShadowProxySubgridCaseKind.allCases), "a case kind has no case")
        require(expectedDigest.count == digestHexDigits, "the digest is not 16 hex digits")
        return found
    }
}
