import Foundation

// MARK: - Decision 1506: MAP3D-BUILDING-VERTEX-PAGE-AND-MASK-BUDGET-SPEC

/// Decision 1506: the integer reference model of how the 3D map's town
/// buildings and ground masks are laid out in GPU memory on an iPhone or
/// iPad: 512-vertex pages with a six-vertex recent window, 20/24-byte
/// quantized vertices beside the 40/48-byte float32 baseline, 16- or 32-bit
/// indices, R8/RG8/RGBA8 mask textures with an exact mip chain, a 4 KiB
/// allocation alignment and a per-device budget gate.
///
/// Pure values, no renderer: ``Map3DVertexPageMaskBudgetEngine`` computes
/// every byte from these numbers, and
/// `tools/map3d-preview/vertex_page_mask_budget_audit.py` recomputes the 16
/// reference cases from this file's text. Every number says where it comes
/// from (``Map3DBudgetSourceLevel``); the `gameDefault` ones have not been
/// measured on a device and are the decision's pending list.

/// Where a number comes from.
enum Map3DBudgetSourceLevel: String, Sendable, Equatable, Codable, CaseIterable {
    /// Arithmetic: a sum of component sizes, a power of two.
    case exactMath
    /// A rule of the Metal API or its pixel and vertex formats.
    case metalSpec
    /// The game's own choice, not yet measured on a device.
    case gameDefault
}

/// One named number of the decision, with its source.
struct Map3DBudgetConstant: Sendable, Equatable, Codable {
    let id: String
    let value: Int
    let source: Map3DBudgetSourceLevel
    let note: String
}

// MARK: - Vertices and indices

enum Map3DVertexLayoutID: String, Sendable, Equatable, Codable, CaseIterable {
    /// float3 position, float3 normal, float4 colour (float2 UV).
    case legacyFloat32
    /// float3 position, SNORM8×3 normal plus a flags byte, RGBA8 colour
    /// (UNORM16×2 UV).
    case packedQuantized8
}

/// The bytes of one vertex, attribute by attribute.
struct Map3DVertexLayoutFormat: Sendable, Equatable, Codable {
    let id: Map3DVertexLayoutID
    let positionBytes: Int
    let normalBytes: Int
    let colorBytes: Int
    let uvBytes: Int
    let source: Map3DBudgetSourceLevel

    /// Bytes per vertex, with or without the UV attribute.
    func stride(includesUV: Bool) -> Int {
        positionBytes + normalBytes + colorBytes + (includesUV ? uvBytes : 0)
    }
}

enum Map3DIndexWidth: String, Sendable, Equatable, Codable, CaseIterable {
    case uint16
    case uint32

    var bytes: Int {
        switch self {
        case .uint16: Map3DVertexPageMaskBudgetRegistry.uint16IndexBytes
        case .uint32: Map3DVertexPageMaskBudgetRegistry.uint32IndexBytes
        }
    }
}

/// How a tile's building pages are drawn.
enum Map3DBuildingDrawMode: String, Sendable, Equatable, Codable, CaseIterable {
    /// One draw per page, page-local 16-bit indices (base vertex per draw).
    case perPageUInt16
    /// One draw for every page, 16-bit indices while the vertices fit,
    /// 32-bit beyond.
    case mergedAdaptive
    /// One draw with 16-bit indices whatever the count: only to show the
    /// overflow is refused, never silently truncated.
    case mergedForcedUInt16
}

/// A tile's buildings in the budget model: independent flat-shaded quads
/// (two triangles, four vertices after the recent window) written first,
/// then loose triangles (three vertices each).
struct Map3DBuildingMeshLoad: Sendable, Equatable, Codable {
    let quadCount: Int
    let looseTriangleCount: Int
    let includesUV: Bool
    let drawMode: Map3DBuildingDrawMode
}

// MARK: - Masks

enum Map3DMaskChannel: String, Sendable, Equatable, Codable, CaseIterable {
    case water
    case farmland
    case coast
    case roadOcclusion
}

/// How many texels of the tile's mask a channel actually covers; zero is
/// an empty channel, dropped before the format is chosen.
struct Map3DMaskChannelCoverage: Sendable, Equatable, Codable {
    let channel: Map3DMaskChannel
    let coveredTexels: Int
}

enum Map3DMaskTextureFormat: String, Sendable, Equatable, Codable, CaseIterable {
    case none
    case r8Unorm
    case rg8Unorm
    case rgba8Unorm

    var bytesPerTexel: Int {
        switch self {
        case .none: 0
        case .r8Unorm: Map3DVertexPageMaskBudgetRegistry.r8BytesPerTexel
        case .rg8Unorm: Map3DVertexPageMaskBudgetRegistry.rg8BytesPerTexel
        case .rgba8Unorm: Map3DVertexPageMaskBudgetRegistry.rgba8BytesPerTexel
        }
    }

    /// Channels the format stores (Metal has no three-channel 8-bit
    /// format, so three masks take RGBA8 and leave one slot empty).
    var channelSlots: Int {
        switch self {
        case .none: 0
        case .r8Unorm: 1
        case .rg8Unorm: 2
        case .rgba8Unorm: 4
        }
    }
}

enum Map3DMaskColorSpace: String, Sendable, Equatable, Codable, CaseIterable {
    /// Masks are data: always linear.
    case linear
    /// Refused for masks: sampling would bend coverage by the sRGB curve.
    case sRGB
}

enum Map3DMaskOrientation: String, Sendable, Equatable, Codable, CaseIterable {
    /// Texel (0, 0) is the tile's north-west corner, rows run south, +u is
    /// east: Metal's top-left texture origin.
    case northUpTopLeftOrigin
    /// A bottom-left origin: refused, it would mirror the tile north-south.
    case southUpBottomLeftOrigin
}

/// One tile's mask texture, square.
struct Map3DMaskTextureRequest: Sendable, Equatable, Codable {
    let edgeTexels: Int
    let mipmapped: Bool
    let colorSpace: Map3DMaskColorSpace
    let orientation: Map3DMaskOrientation
    let channels: [Map3DMaskChannelCoverage]
}

// MARK: - Devices and scenarios

enum Map3DDeviceMemoryTierID: String, Sendable, Equatable, Codable, CaseIterable {
    case ram4GB
    case ram6GB
    case ram8GB
    case ram12GBPlus
}

/// The soft and hard limits of the 3D buildings plus masks on a device
/// with this much RAM.
struct Map3DDeviceMemoryTier: Sendable, Equatable, Codable {
    let id: Map3DDeviceMemoryTierID
    let name: String
    let minimumRAMGiB: Int
    let softLimitMiB: Int
    let hardLimitMiB: Int
    let source: Map3DBudgetSourceLevel

    var softLimitBytes: Int { softLimitMiB * Map3DVertexPageMaskBudgetRegistry.mebibyte }
    var hardLimitBytes: Int { hardLimitMiB * Map3DVertexPageMaskBudgetRegistry.mebibyte }
}

enum Map3DBudgetRegion: String, Sendable, Equatable, Codable, CaseIterable {
    case taiwan
    case japanKanto
    case japanChubu
    case japanKansai
    case hongKong
    case synthetic
}

/// A representative district: how many tiles stay resident and what one
/// tile holds. The amounts are estimates (`gameDefault`), not real data.
struct Map3DBudgetScenario: Sendable, Equatable, Codable {
    let id: String
    let name: String
    let region: Map3DBudgetRegion
    let residentTiles: Int
    let building: Map3DBuildingMeshLoad
    let mask: Map3DMaskTextureRequest
}

// MARK: - Reference cases

struct Map3DVertexPageReferenceCase: Sendable, Equatable, Codable {
    let id: String
    let load: Map3DBuildingMeshLoad
    /// The canonical line after the id, character by character.
    let expected: String
}

struct Map3DMaskReferenceCase: Sendable, Equatable, Codable {
    let id: String
    let request: Map3DMaskTextureRequest
    let expected: String
}

struct Map3DBudgetReferenceCase: Sendable, Equatable, Codable {
    let id: String
    let scenarioID: String
    let tier: Map3DDeviceMemoryTierID
    let expected: String
}

// MARK: - The registry

enum Map3DVertexPageMaskBudgetRegistry {
    // Every constant once more as a `static let`, so code reads a name;
    // the tests and the audit check that the two agree.
    static let pageVertexCapacity = 512
    static let comparisonPageCapacitySmall = 256
    static let comparisonPageCapacityLarge = 1024
    static let recentWindow = 6
    static let uint16VertexLimit = 65_535
    static let uint32VertexLimit = 4_294_967_295
    static let uint16IndexBytes = 2
    static let uint32IndexBytes = 4
    static let vertexStrideAlignment = 4
    static let allocationAlignmentBytes = 4096
    static let r8BytesPerTexel = 1
    static let rg8BytesPerTexel = 2
    static let rgba8BytesPerTexel = 4
    static let maskEdgeSmall = 256
    static let maskEdgeMedium = 512
    static let maskEdgeLarge = 1024
    static let maskMinimumEdgeAfterHalving = 256
    static let residentRingTrimNumerator = 3
    static let residentRingTrimDenominator = 4
    static let mebibyte = 1_048_576

    static let constants: [Map3DBudgetConstant] = [
        constant("pageVertexCapacity", 512, .gameDefault, "每頁頂點上限；本決策的基準頁長"),
        constant("comparisonPageCapacitySmall", 256, .gameDefault, "頁長對比用的短頁"),
        constant("comparisonPageCapacityLarge", 1024, .gameDefault, "頁長對比用的長頁"),
        constant("recentWindow", 6, .gameDefault, "去重只比對最近寫入的 6 個頂點"),
        constant("uint16VertexLimit", 65_535, .metalSpec, "16-bit 索引可指的頂點數；0xFFFF 是 primitive restart 值，保留不用"),
        constant("uint32VertexLimit", 4_294_967_295, .metalSpec, "32-bit 索引可指的頂點數；0xFFFFFFFF 保留"),
        constant("uint16IndexBytes", 2, .exactMath, "UInt16 索引的位元組"),
        constant("uint32IndexBytes", 4, .exactMath, "UInt32 索引的位元組"),
        constant("vertexStrideAlignment", 4, .metalSpec, "頂點緩衝步幅必須是 4 的倍數"),
        constant("allocationAlignmentBytes", 4096, .gameDefault, "每次配置向上對齊的位元組；裝置實際對齊待量"),
        constant("r8BytesPerTexel", 1, .metalSpec, "R8Unorm 每 texel 位元組"),
        constant("rg8BytesPerTexel", 2, .metalSpec, "RG8Unorm 每 texel 位元組"),
        constant("rgba8BytesPerTexel", 4, .metalSpec, "RGBA8Unorm 每 texel 位元組"),
        constant("maskEdgeSmall", 256, .gameDefault, "遮罩邊長：小"),
        constant("maskEdgeMedium", 512, .gameDefault, "遮罩邊長：中"),
        constant("maskEdgeLarge", 1024, .gameDefault, "遮罩邊長：大"),
        constant("maskMinimumEdgeAfterHalving", 256, .gameDefault, "降級減半解析度時的下限"),
        constant("residentRingTrimNumerator", 3, .gameDefault, "降級縮常駐圈：留下的分子"),
        constant("residentRingTrimDenominator", 4, .gameDefault, "降級縮常駐圈：分母"),
        constant("mebibyte", 1_048_576, .exactMath, "1 MiB"),
    ]

    static let vertexLayouts: [Map3DVertexLayoutFormat] = [
        layout(.legacyFloat32, position: 12, normal: 12, color: 16, uv: 8, .exactMath),
        layout(.packedQuantized8, position: 12, normal: 4, color: 4, uv: 4, .exactMath),
    ]

    static let deviceTiers: [Map3DDeviceMemoryTier] = [
        tier(.ram4GB, "4 GB 機種", ram: 4, softMiB: 96, hardMiB: 128, .gameDefault),
        tier(.ram6GB, "6 GB 機種", ram: 6, softMiB: 160, hardMiB: 224, .gameDefault),
        tier(.ram8GB, "8 GB 機種", ram: 8, softMiB: 256, hardMiB: 352, .gameDefault),
        tier(.ram12GBPlus, "12 GB 以上機種", ram: 12, softMiB: 384, hardMiB: 512, .gameDefault),
    ]

    /// Twelve districts and tiles of Taiwan, Japan and Hong Kong. The
    /// amounts are the game's estimates for a near-view ring, not counts
    /// from real data.
    static let scenarios: [Map3DBudgetScenario] = [
        scenario("taipei-xinyi-highrise", "台北信義計畫區高密街廓", .taiwan, tiles: 16, quads: 42_000, loose: 6_000, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 9_000), cover(.roadOcclusion, 412_000)]),
        scenario("taipei-daan-midrise", "台北大安中高層街廓", .taiwan, tiles: 16, quads: 30_000, loose: 5_000, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 4_000), cover(.roadOcclusion, 438_000)]),
        scenario("taichung-7th-redevelopment", "台中七期重劃區", .taiwan, tiles: 16, quads: 26_000, loose: 3_000, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 12_000), cover(.farmland, 18_000), cover(.roadOcclusion, 380_000)]),
        scenario("huadong-rift-farmland", "花東縱谷農田平原磚", .taiwan, tiles: 36, quads: 1_500, loose: 400, uv: false, draw: .perPageUInt16, edge: 512, mip: true, channels: [cover(.water, 21_000), cover(.farmland, 168_000)]),
        scenario("osaka-umeda", "大阪梅田", .japanKansai, tiles: 16, quads: 45_000, loose: 6_500, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 15_000), cover(.roadOcclusion, 455_000)]),
        scenario("osaka-namba", "大阪難波", .japanKansai, tiles: 16, quads: 38_000, loose: 5_200, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 7_000), cover(.roadOcclusion, 470_000)]),
        scenario("tokyo-shinjuku", "東京新宿", .japanKanto, tiles: 20, quads: 52_000, loose: 7_000, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 3_000), cover(.roadOcclusion, 501_000)]),
        scenario("tokyo-marunouchi", "東京丸之內", .japanKanto, tiles: 16, quads: 40_000, loose: 5_000, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 52_000), cover(.roadOcclusion, 430_000)]),
        scenario("nagoya-sakae", "名古屋榮", .japanChubu, tiles: 16, quads: 28_000, loose: 4_000, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 2_000), cover(.roadOcclusion, 460_000)]),
        scenario("hongkong-victoria-harbour", "香港維港海岸高樓磚", .hongKong, tiles: 20, quads: 50_000, loose: 6_000, uv: true, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 380_000), cover(.coast, 26_000), cover(.roadOcclusion, 300_000)]),
        scenario("open-sea-empty", "全空外海磚", .synthetic, tiles: 25, quads: 0, loose: 0, uv: false, draw: .perPageUInt16, edge: 1024, mip: true, channels: [cover(.water, 0), cover(.coast, 0)]),
        scenario("tokyo-nishi-shinjuku-megablock", "西新宿超高頂點合併磚（強制 32-bit 索引）", .japanKanto, tiles: 36, quads: 24_000, loose: 2_000, uv: true, draw: .mergedAdaptive, edge: 256, mip: false, channels: [cover(.roadOcclusion, 32_000)]),
    ]

    static let vertexCases: [Map3DVertexPageReferenceCase] = [
        vertexCase("vp-01-page-511", quads: 127, loose: 1, uv: false, draw: .perPageUInt16, expected: "vertices=511 pages=1 index=uint16 draws=1 vertexBytes=10220 indexBytes=1530 alignedBytes=16384 legacyBytes=23500 savedPermille=500"),
        vertexCase("vp-02-page-512", quads: 128, loose: 0, uv: false, draw: .perPageUInt16, expected: "vertices=512 pages=1 index=uint16 draws=1 vertexBytes=10240 indexBytes=1536 alignedBytes=16384 legacyBytes=23552 savedPermille=500"),
        vertexCase("vp-03-page-513", quads: 126, loose: 3, uv: false, draw: .perPageUInt16, expected: "vertices=513 pages=2 index=uint16 draws=2 vertexBytes=10260 indexBytes=1530 alignedBytes=16384 legacyBytes=23580 savedPermille=500"),
        vertexCase("vp-04-merged-65535-uint16", quads: 16_383, loose: 1, uv: false, draw: .mergedAdaptive, expected: "vertices=65535 pages=128 index=uint16 draws=1 vertexBytes=1310700 indexBytes=196602 alignedBytes=1507328 legacyBytes=3014604 savedPermille=500"),
        vertexCase("vp-05-merged-65536-uint32", quads: 16_384, loose: 0, uv: false, draw: .mergedAdaptive, expected: "vertices=65536 pages=128 index=uint32 draws=1 vertexBytes=1310720 indexBytes=393216 alignedBytes=1703936 legacyBytes=3014656 savedPermille=434"),
        vertexCase("vp-06-uv-24b-per-page", quads: 1_000, loose: 200, uv: true, draw: .perPageUInt16, expected: "vertices=4600 pages=9 index=uint16 draws=9 vertexBytes=110400 indexBytes=13200 alignedBytes=126976 legacyBytes=247200 savedPermille=500"),
    ]

    static let maskCases: [Map3DMaskReferenceCase] = [
        maskCase("mk-01-r8-1024", edge: 1024, mip: false, channels: [cover(.water, 120_000)], expected: "format=r8Unorm mipLevels=1 rawBytes=1048576 alignedBytes=1048576 emptyDropped=0 wastedSlots=0 savedBytes=0"),
        maskCase("mk-02-rg8-1024", edge: 1024, mip: false, channels: [cover(.water, 120_000), cover(.farmland, 300_000)], expected: "format=rg8Unorm mipLevels=1 rawBytes=2097152 alignedBytes=2097152 emptyDropped=0 wastedSlots=0 savedBytes=0"),
        maskCase("mk-03-rgba8-1024", edge: 1024, mip: false, channels: [cover(.water, 120_000), cover(.farmland, 300_000), cover(.coast, 30_000), cover(.roadOcclusion, 200_000)], expected: "format=rgba8Unorm mipLevels=1 rawBytes=4194304 alignedBytes=4194304 emptyDropped=0 wastedSlots=0 savedBytes=0"),
        maskCase("mk-04-rgba8-1024-mip-three", edge: 1024, mip: true, channels: [cover(.water, 380_000), cover(.coast, 26_000), cover(.roadOcclusion, 300_000)], expected: "format=rgba8Unorm mipLevels=11 rawBytes=5592404 alignedBytes=5595136 emptyDropped=0 wastedSlots=1 savedBytes=0"),
        maskCase("mk-05-rg8-512-mip-empty-dropped", edge: 512, mip: true, channels: [cover(.water, 21_000), cover(.farmland, 168_000), cover(.coast, 0)], expected: "format=rg8Unorm mipLevels=10 rawBytes=699050 alignedBytes=700416 emptyDropped=1 wastedSlots=0 savedBytes=700416"),
        maskCase("mk-06-empty-256", edge: 256, mip: false, channels: [cover(.water, 0), cover(.farmland, 0)], expected: "format=none mipLevels=0 rawBytes=0 alignedBytes=0 emptyDropped=2 wastedSlots=0 savedBytes=131072"),
    ]

    static let budgetCases: [Map3DBudgetReferenceCase] = [
        budgetCase("bg-01-victoria-harbour-4gb", scenario: "hongkong-victoria-harbour", tier: .ram4GB, expected: "total=229376000 status=exceeded actions=dropMaskMipmaps,halveMaskResolution,trimResidentRing projected=103833600 projectedStatus=pressureWarning"),
        budgetCase("bg-02-daan-4gb", scenario: "taipei-daan-midrise", tier: .ram4GB, expected: "total=102957056 status=pressureWarning actions=dropMaskMipmaps projected=91750400 projectedStatus=withinBudget"),
        budgetCase("bg-03-shinjuku-8gb", scenario: "tokyo-shinjuku", tier: .ram8GB, expected: "total=179240960 status=withinBudget actions=none projected=179240960 projectedStatus=withinBudget"),
        budgetCase("bg-04-megablock-4gb", scenario: "tokyo-nishi-shinjuku-megablock", tier: .ram4GB, expected: "total=112214016 status=pressureWarning actions=switchToPerPageUInt16,trimResidentRing projected=76087296 projectedStatus=withinBudget"),
    ]

    // MARK: Lookups

    static func layout(_ id: Map3DVertexLayoutID) -> Map3DVertexLayoutFormat? {
        vertexLayouts.first { $0.id == id }
    }

    static func tier(_ id: Map3DDeviceMemoryTierID) -> Map3DDeviceMemoryTier? {
        deviceTiers.first { $0.id == id }
    }

    static func scenario(id: String) -> Map3DBudgetScenario? {
        scenarios.first { $0.id == id }
    }

    static func constant(id: String) -> Map3DBudgetConstant? {
        constants.first { $0.id == id }
    }

    /// The edges a mask may have, small to large.
    static var maskEdges: [Int] { [maskEdgeSmall, maskEdgeMedium, maskEdgeLarge] }

    // MARK: Row builders

    private static func constant(_ id: String, _ value: Int, _ source: Map3DBudgetSourceLevel, _ note: String) -> Map3DBudgetConstant {
        Map3DBudgetConstant(id: id, value: value, source: source, note: note)
    }

    private static func layout(_ id: Map3DVertexLayoutID, position: Int, normal: Int, color: Int, uv: Int, _ source: Map3DBudgetSourceLevel) -> Map3DVertexLayoutFormat {
        Map3DVertexLayoutFormat(id: id, positionBytes: position, normalBytes: normal, colorBytes: color, uvBytes: uv, source: source)
    }

    private static func tier(_ id: Map3DDeviceMemoryTierID, _ name: String, ram: Int, softMiB: Int, hardMiB: Int, _ source: Map3DBudgetSourceLevel) -> Map3DDeviceMemoryTier {
        Map3DDeviceMemoryTier(id: id, name: name, minimumRAMGiB: ram, softLimitMiB: softMiB, hardLimitMiB: hardMiB, source: source)
    }

    private static func cover(_ channel: Map3DMaskChannel, _ texels: Int) -> Map3DMaskChannelCoverage {
        Map3DMaskChannelCoverage(channel: channel, coveredTexels: texels)
    }

    private static func mask(edge: Int, mip: Bool, channels: [Map3DMaskChannelCoverage]) -> Map3DMaskTextureRequest {
        Map3DMaskTextureRequest(edgeTexels: edge, mipmapped: mip, colorSpace: .linear, orientation: .northUpTopLeftOrigin, channels: channels)
    }

    private static func scenario(
        _ id: String, _ name: String, _ region: Map3DBudgetRegion, tiles: Int, quads: Int, loose: Int, uv: Bool,
        draw: Map3DBuildingDrawMode, edge: Int, mip: Bool, channels: [Map3DMaskChannelCoverage]
    ) -> Map3DBudgetScenario {
        Map3DBudgetScenario(
            id: id, name: name, region: region, residentTiles: tiles,
            building: Map3DBuildingMeshLoad(quadCount: quads, looseTriangleCount: loose, includesUV: uv, drawMode: draw),
            mask: mask(edge: edge, mip: mip, channels: channels)
        )
    }

    private static func vertexCase(_ id: String, quads: Int, loose: Int, uv: Bool, draw: Map3DBuildingDrawMode, expected: String) -> Map3DVertexPageReferenceCase {
        Map3DVertexPageReferenceCase(id: id, load: Map3DBuildingMeshLoad(quadCount: quads, looseTriangleCount: loose, includesUV: uv, drawMode: draw), expected: expected)
    }

    private static func maskCase(_ id: String, edge: Int, mip: Bool, channels: [Map3DMaskChannelCoverage], expected: String) -> Map3DMaskReferenceCase {
        Map3DMaskReferenceCase(id: id, request: mask(edge: edge, mip: mip, channels: channels), expected: expected)
    }

    private static func budgetCase(_ id: String, scenario: String, tier: Map3DDeviceMemoryTierID, expected: String) -> Map3DBudgetReferenceCase {
        Map3DBudgetReferenceCase(id: id, scenarioID: scenario, tier: tier, expected: expected)
    }
}
