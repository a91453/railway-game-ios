// MARK: - Decision 1525: OFFLINE-MAP-CACHE-STORAGE-BUDGET-SPEC

/// Decision 1525: the declarative contract for the real-world map packs a
/// player keeps on an iPhone or iPad: which regions ship inside the app and
/// which are optional downloads, the layers a pack is made of, how much a
/// pack may weigh compressed and unpacked, the three device storage tiers
/// and their quotas, and the answers a download, an integrity check or a
/// clean-up may give.
///
/// Pure values, whole bytes only (`Int64`), no clock, no file system and no
/// floating point: ``OfflineMapCacheBudgetEngine`` decides from these
/// numbers and the snapshots it is handed, and
/// `tools/map-packs/offline_map_cache_budget_audit.py` re-reads this file's
/// text and recomputes the catalogue. Nothing loads, downloads or deletes a
/// pack yet; the sizes of the catalogue are estimates (the decision's
/// pending list).

// MARK: - Regions

/// A region whose map can be kept on the device as a pack.
///
/// The raw values are the pack's file key. ``gameRegionKey`` names the
/// game's own region (GameCore's `RegionID` raw value) the pack serves:
/// `finland` is the map played round Rovaniemi.
public enum MapPackRegion: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case taiwan
    case fukuoka
    case jpKansai = "jp-kansai"
    case jpSanyo = "jp-sanyo"
    case jpNagoya = "jp-nagoya"
    case jpTokyo = "jp-tokyo"
    case hongKong
    case finland

    /// GameCore's `RegionID` raw value of the map this pack serves.
    public var gameRegionKey: String {
        switch self {
        case .taiwan: "taiwan"
        case .fukuoka: "fukuoka"
        case .jpKansai: "jp-kansai"
        case .jpSanyo: "jp-sanyo"
        case .jpNagoya: "jp-nagoya"
        case .jpTokyo: "jp-tokyo"
        case .hongKong: "hongKong"
        case .finland: "rovaniemi"
        }
    }

    /// Whether the pack ships inside the app (first launch works with no
    /// network); every other region is an optional download.
    public var isBundledAtLaunch: Bool {
        switch self {
        case .taiwan: true
        case .fukuoka, .jpKansai, .jpSanyo, .jpNagoya, .jpTokyo, .hongKong, .finland: false
        }
    }
}

// MARK: - Layers

/// One layer of a region's map data.
public enum MapPackAssetLayer: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Elevation grid of the ground.
    case elevationDEM
    /// Sea, rivers, lakes and the coastline.
    case coastlineWater
    /// Land cover and field grid (farmland, forest, town).
    case landcoverGrid
    /// Compressed building footprint tiles.
    case buildingFootprints
    /// Real track and station geometry.
    case railCorridorGeometry
    /// Timetables and station names.
    case timetableMetadata
    /// The 3D ground texture cache the map builds while it runs. Never part
    /// of a downloaded pack: it is rebuilt on demand and counted on its own.
    case map3DTileCache

    /// Whether the layer exists only at run time (never in a manifest).
    public var isRuntimeOnly: Bool { self == .map3DTileCache }

    /// Whether every pack must carry the layer: without the ground, water,
    /// track and timetable a region cannot be played. Land cover and
    /// buildings may be left out of a small region's pack.
    public var isRequiredInPack: Bool {
        switch self {
        case .elevationDEM, .coastlineWater, .railCorridorGeometry, .timetableMetadata: true
        case .landcoverGrid, .buildingFootprints, .map3DTileCache: false
        }
    }
}

/// The size of one layer inside a pack.
public struct LayerSizeBreakdown: Sendable, Equatable, Hashable, Codable {
    public let layer: MapPackAssetLayer
    public let compressedBytes: Int64
    public let uncompressedBytes: Int64

    public init(layer: MapPackAssetLayer, compressedBytes: Int64, uncompressedBytes: Int64) {
        self.layer = layer
        self.compressedBytes = compressedBytes
        self.uncompressedBytes = uncompressedBytes
    }
}

// MARK: - Manifest

/// The manifest of one region's downloadable (or bundled) pack.
///
/// A decoded manifest is trusted only after
/// ``OfflineMapCacheBudgetEngine/validateManifestIntegrity(_:policy:)``
/// returns no issue.
public struct RegionPackManifest: Sendable, Equatable, Hashable, Codable {
    public let region: MapPackRegion
    public let schemaVersion: Int
    /// The pack as downloaded.
    public let compressedBytes: Int64
    /// The pack once unpacked on the device.
    public let uncompressedBytes: Int64
    /// `compressedBytes × 1000 ÷ uncompressedBytes`, rounded down.
    public let compressionRatioPermille: Int64
    /// The first ``OfflineMapCacheBudgetSpec/checksumPrefixLength`` lowercase
    /// hexadecimal digits of the pack's SHA-256.
    public let sha256Prefix: String
    /// The oldest app version that can read the pack, `major.minor.patch`.
    public let minAppVersion: String
    public let layers: [LayerSizeBreakdown]
    /// Set when a save in progress is on this region: the installed copy is
    /// then never removed to make room (copied to the install record).
    public let isPinnedByActiveSave: Bool

    public init(
        region: MapPackRegion,
        schemaVersion: Int,
        compressedBytes: Int64,
        uncompressedBytes: Int64,
        compressionRatioPermille: Int64,
        sha256Prefix: String,
        minAppVersion: String,
        layers: [LayerSizeBreakdown],
        isPinnedByActiveSave: Bool
    ) {
        self.region = region
        self.schemaVersion = schemaVersion
        self.compressedBytes = compressedBytes
        self.uncompressedBytes = uncompressedBytes
        self.compressionRatioPermille = compressionRatioPermille
        self.sha256Prefix = sha256Prefix
        self.minAppVersion = minAppVersion
        self.layers = layers
        self.isPinnedByActiveSave = isPinnedByActiveSave
    }
}

// MARK: - Storage tiers

/// How much room the device has left, which sets the quota used.
public enum StorageTierProfile: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Under 2 GiB free (a full 64 GB iPhone).
    case constrained
    /// 2 GiB to 8 GiB free, both ends included.
    case standard
    /// Over 8 GiB free (an iPad or a 256 GB phone).
    case generous
}

/// The quota of one storage tier.
public struct StorageTierQuota: Sendable, Equatable, Hashable, Codable {
    public let tier: StorageTierProfile
    /// Most bytes all installed packs may take, unpacked, together.
    public let packBudgetBytes: Int64
    /// Most regions installed at once.
    public let maxResidentRegions: Int
    /// Most bytes the 3D ground texture cache may take at run time.
    public let runtimeCacheBudgetBytes: Int64
    /// Clean-up is suggested once installed packs reach this share of
    /// ``packBudgetBytes`` (per mille).
    public let highWaterPermille: Int64
    /// Clean-up frees packs down to this share (per mille).
    public let lowWaterPermille: Int64

    public init(
        tier: StorageTierProfile,
        packBudgetBytes: Int64,
        maxResidentRegions: Int,
        runtimeCacheBudgetBytes: Int64,
        highWaterPermille: Int64,
        lowWaterPermille: Int64
    ) {
        self.tier = tier
        self.packBudgetBytes = packBudgetBytes
        self.maxResidentRegions = maxResidentRegions
        self.runtimeCacheBudgetBytes = runtimeCacheBudgetBytes
        self.highWaterPermille = highWaterPermille
        self.lowWaterPermille = lowWaterPermille
    }
}

// MARK: - Decisions and issues

/// What a manifest check found wrong.
public enum ManifestIntegrityIssue: Sendable, Equatable, Hashable, Codable {
    /// A size of zero or less; `nil` layer means the pack's totals.
    case nonPositiveSize(layer: MapPackAssetLayer?)
    /// More bytes compressed than unpacked.
    case compressedLargerThanUncompressed(layer: MapPackAssetLayer?)
    /// Unpacks to more than the expansion limit allows (a zip bomb).
    case expansionRatioExceeded(layer: MapPackAssetLayer?, permille: Int64)
    case compressedPackTooLarge(bytes: Int64)
    /// Unpacked size over the per-pack limit (treated as a zip bomb).
    case uncompressedPackTooLarge(bytes: Int64)
    case compressedSumMismatch(stated: Int64, layerSum: Int64)
    case uncompressedSumMismatch(stated: Int64, layerSum: Int64)
    case compressionRatioMismatch(stated: Int64, computed: Int64)
    case missingRequiredLayer(MapPackAssetLayer)
    case duplicateLayer(MapPackAssetLayer)
    case runtimeLayerInManifest
    case invalidChecksumPrefix
    case invalidMinAppVersion
    case unsupportedSchemaVersion(Int)

    /// Whether the issue means the pack would unpack far beyond its size.
    public var isExpansionBomb: Bool {
        switch self {
        case .expansionRatioExceeded, .uncompressedPackTooLarge: true
        default: false
        }
    }
}

/// One installed region proposed for removal, and why it goes first.
public struct EvictionCandidate: Sendable, Equatable, Hashable, Codable {
    public let region: MapPackRegion
    public let bytes: Int64
    public let reason: EvictionReason

    public init(region: MapPackRegion, bytes: Int64, reason: EvictionReason) {
        self.region = region
        self.bytes = bytes
        self.reason = reason
    }
}

/// Why an installed region may be removed, in the order removal tries them.
public enum EvictionReason: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case corrupted
    case partialDownload
    case staleSchema
    case leastRecentlyUsed

    /// Rank of the class: lower goes first.
    public var rank: Int {
        switch self {
        case .corrupted: 0
        case .partialDownload: 1
        case .staleSchema: 2
        case .leastRecentlyUsed: 3
        }
    }
}

/// What to do about a pack download.
public enum CachePolicyDecision: Sendable, Equatable, Hashable, Codable {
    /// Download now.
    case allowDownload
    /// Remove these installed regions first (player confirms); then the
    /// download fits.
    case requireEvictionFirst(candidates: [EvictionCandidate])
    /// Ask before using mobile data for this many bytes.
    case warnCellularData(bytes: Int64)
    /// Even after every removable region goes, this many bytes are missing.
    case blockInsufficientFreeSpace(shortfallBytes: Int64)
    /// The region limit of the tier is reached and nothing can be removed.
    case blockRegionLimitReached(limit: Int)
    /// No network.
    case blockOffline
    /// Low Power Mode is on and the pack is large: wait for charging.
    case deferUntilCharging
    /// The region is already installed, verified and current.
    case alreadyInstalled
    /// The manifest does not add up (sizes, layers, checksum, version).
    case rejectCorruptedIntegrity(issues: [ManifestIntegrityIssue])
    /// The manifest would unpack far beyond its download size.
    case rejectExpansionBomb(issues: [ManifestIntegrityIssue])
}

// MARK: - Policy

/// Every limit the engine applies; ``standard`` is the decision's values.
public struct OfflineMapCachePolicy: Sendable, Equatable, Hashable, Codable {
    public let currentPackSchemaVersion: Int
    public let maxCompressedPackBytes: Int64
    public let maxUncompressedPackBytes: Int64
    public let maxExpansionRatioPermille: Int64
    public let bundledBinaryBudgetBytes: Int64
    public let osReserveFloorBytes: Int64
    public let constrainedTierUpperBoundBytes: Int64
    public let generousTierLowerBoundBytes: Int64
    public let cellularWarningThresholdBytes: Int64
    public let lowPowerDeferThresholdBytes: Int64
    public let constrained: StorageTierQuota
    public let standardQuota: StorageTierQuota
    public let generous: StorageTierQuota

    public init(
        currentPackSchemaVersion: Int,
        maxCompressedPackBytes: Int64,
        maxUncompressedPackBytes: Int64,
        maxExpansionRatioPermille: Int64,
        bundledBinaryBudgetBytes: Int64,
        osReserveFloorBytes: Int64,
        constrainedTierUpperBoundBytes: Int64,
        generousTierLowerBoundBytes: Int64,
        cellularWarningThresholdBytes: Int64,
        lowPowerDeferThresholdBytes: Int64,
        constrained: StorageTierQuota,
        standardQuota: StorageTierQuota,
        generous: StorageTierQuota
    ) {
        self.currentPackSchemaVersion = currentPackSchemaVersion
        self.maxCompressedPackBytes = maxCompressedPackBytes
        self.maxUncompressedPackBytes = maxUncompressedPackBytes
        self.maxExpansionRatioPermille = maxExpansionRatioPermille
        self.bundledBinaryBudgetBytes = bundledBinaryBudgetBytes
        self.osReserveFloorBytes = osReserveFloorBytes
        self.constrainedTierUpperBoundBytes = constrainedTierUpperBoundBytes
        self.generousTierLowerBoundBytes = generousTierLowerBoundBytes
        self.cellularWarningThresholdBytes = cellularWarningThresholdBytes
        self.lowPowerDeferThresholdBytes = lowPowerDeferThresholdBytes
        self.constrained = constrained
        self.standardQuota = standardQuota
        self.generous = generous
    }

    /// The quota of a tier.
    public func quota(for tier: StorageTierProfile) -> StorageTierQuota {
        switch tier {
        case .constrained: constrained
        case .standard: standardQuota
        case .generous: generous
        }
    }

    /// The decision's values.
    public static let standard = OfflineMapCachePolicy(
        currentPackSchemaVersion: OfflineMapCacheBudgetSpec.currentPackSchemaVersion,
        maxCompressedPackBytes: OfflineMapCacheBudgetSpec.maxCompressedPackBytes,
        maxUncompressedPackBytes: OfflineMapCacheBudgetSpec.maxUncompressedPackBytes,
        maxExpansionRatioPermille: OfflineMapCacheBudgetSpec.maxExpansionRatioPermille,
        bundledBinaryBudgetBytes: OfflineMapCacheBudgetSpec.bundledBinaryBudgetBytes,
        osReserveFloorBytes: OfflineMapCacheBudgetSpec.osReserveFloorBytes,
        constrainedTierUpperBoundBytes: OfflineMapCacheBudgetSpec.constrainedTierUpperBoundBytes,
        generousTierLowerBoundBytes: OfflineMapCacheBudgetSpec.generousTierLowerBoundBytes,
        cellularWarningThresholdBytes: OfflineMapCacheBudgetSpec.cellularWarningThresholdBytes,
        lowPowerDeferThresholdBytes: OfflineMapCacheBudgetSpec.lowPowerDeferThresholdBytes,
        constrained: OfflineMapCacheBudgetSpec.constrainedQuota,
        standardQuota: OfflineMapCacheBudgetSpec.standardQuota,
        generous: OfflineMapCacheBudgetSpec.generousQuota
    )
}

// MARK: - The decision's numbers

/// The decision's constants, tiers and pack catalogue. The audit reads the
/// `static let` lines below as text: keep each value a plain integer.
public enum OfflineMapCacheBudgetSpec {
    public static let mebibyte: Int64 = 1_048_576
    public static let gibibyte: Int64 = 1_073_741_824

    /// The pack format the app reads today.
    public static let currentPackSchemaVersion: Int = 3
    /// Hexadecimal digits of a pack's SHA-256 kept in its manifest.
    public static let checksumPrefixLength: Int = 16

    /// One pack as downloaded: at most 256 MiB.
    public static let maxCompressedPackBytes: Int64 = 268_435_456
    /// One pack unpacked: at most 1 GiB.
    public static let maxUncompressedPackBytes: Int64 = 1_073_741_824
    /// A pack or a layer unpacks to at most 6× its compressed size.
    public static let maxExpansionRatioPermille: Int64 = 6_000
    /// The packs shipped inside the app take at most 200 MiB compressed.
    public static let bundledBinaryBudgetBytes: Int64 = 209_715_200
    /// Room always left to the system: a download never eats into it.
    public static let osReserveFloorBytes: Int64 = 1_073_741_824
    /// Under this much free space the device is `constrained` (2 GiB).
    public static let constrainedTierUpperBoundBytes: Int64 = 2_147_483_648
    /// Over this much free space the device is `generous` (8 GiB).
    public static let generousTierLowerBoundBytes: Int64 = 8_589_934_592
    /// Downloads over this size on mobile data ask first (20 MiB).
    public static let cellularWarningThresholdBytes: Int64 = 20_971_520
    /// In Low Power Mode, downloads over this size wait (100 MiB).
    public static let lowPowerDeferThresholdBytes: Int64 = 104_857_600

    // Tier quotas.
    public static let constrainedPackBudgetBytes: Int64 = 1_073_741_824
    public static let constrainedMaxResidentRegions: Int = 2
    public static let constrainedRuntimeCacheBudgetBytes: Int64 = 134_217_728
    public static let constrainedHighWaterPermille: Int64 = 900
    public static let constrainedLowWaterPermille: Int64 = 700

    public static let standardPackBudgetBytes: Int64 = 3_221_225_472
    public static let standardMaxResidentRegions: Int = 4
    public static let standardRuntimeCacheBudgetBytes: Int64 = 402_653_184
    public static let standardHighWaterPermille: Int64 = 900
    public static let standardLowWaterPermille: Int64 = 750

    public static let generousPackBudgetBytes: Int64 = 6_442_450_944
    public static let generousMaxResidentRegions: Int = 8
    public static let generousRuntimeCacheBudgetBytes: Int64 = 1_073_741_824
    public static let generousHighWaterPermille: Int64 = 950
    public static let generousLowWaterPermille: Int64 = 800

    public static let constrainedQuota = StorageTierQuota(
        tier: .constrained,
        packBudgetBytes: constrainedPackBudgetBytes,
        maxResidentRegions: constrainedMaxResidentRegions,
        runtimeCacheBudgetBytes: constrainedRuntimeCacheBudgetBytes,
        highWaterPermille: constrainedHighWaterPermille,
        lowWaterPermille: constrainedLowWaterPermille
    )

    public static let standardQuota = StorageTierQuota(
        tier: .standard,
        packBudgetBytes: standardPackBudgetBytes,
        maxResidentRegions: standardMaxResidentRegions,
        runtimeCacheBudgetBytes: standardRuntimeCacheBudgetBytes,
        highWaterPermille: standardHighWaterPermille,
        lowWaterPermille: standardLowWaterPermille
    )

    public static let generousQuota = StorageTierQuota(
        tier: .generous,
        packBudgetBytes: generousPackBudgetBytes,
        maxResidentRegions: generousMaxResidentRegions,
        runtimeCacheBudgetBytes: generousRuntimeCacheBudgetBytes,
        highWaterPermille: generousHighWaterPermille,
        lowWaterPermille: generousLowWaterPermille
    )

    /// The minimum app version of every catalogue pack.
    public static let catalogMinAppVersion = "1.0.0"

    /// The eight packs, in this order. Sizes are estimates until real packs
    /// are built. Each `sha256Prefix` is a placeholder: the first 16 digits of
    /// SHA-256 of `offline-map-pack:<raw value>:<schema version>`, which the
    /// audit recomputes, until a real pack's checksum replaces it.
    public static let defaultCatalog: [RegionPackManifest] = [
        pack(.taiwan, sha: "c4e86b5892669b54", compressed: 173_015_040, uncompressed: 671_088_640, ratio: 257, layers: [
            (.elevationDEM, 41_943_040, 125_829_120),
            (.coastlineWater, 8_388_608, 31_457_280),
            (.landcoverGrid, 20_971_520, 94_371_840),
            (.buildingFootprints, 62_914_560, 272_629_760),
            (.railCorridorGeometry, 26_214_400, 83_886_080),
            (.timetableMetadata, 12_582_912, 62_914_560),
        ]),
        pack(.fukuoka, sha: "6e9549fa6f962484", compressed: 127_926_272, uncompressed: 488_636_416, ratio: 261, layers: [
            (.elevationDEM, 31_457_280, 94_371_840),
            (.coastlineWater, 6_291_456, 23_068_672),
            (.landcoverGrid, 15_728_640, 69_206_016),
            (.buildingFootprints, 47_185_920, 199_229_440),
            (.railCorridorGeometry, 18_874_368, 60_817_408),
            (.timetableMetadata, 8_388_608, 41_943_040),
        ]),
        pack(.jpKansai, sha: "f3f204de4e0b32f5", compressed: 173_015_040, uncompressed: 677_380_096, ratio: 255, layers: [
            (.elevationDEM, 35_651_584, 106_954_752),
            (.coastlineWater, 7_340_032, 27_262_976),
            (.landcoverGrid, 16_777_216, 75_497_472),
            (.buildingFootprints, 73_400_320, 314_572_800),
            (.railCorridorGeometry, 27_262_976, 88_080_384),
            (.timetableMetadata, 12_582_912, 65_011_712),
        ]),
        pack(.jpSanyo, sha: "1df193e419fc27b6", compressed: 102_760_448, uncompressed: 392_167_424, ratio: 262, layers: [
            (.elevationDEM, 29_360_128, 88_080_384),
            (.coastlineWater, 6_291_456, 25_165_824),
            (.landcoverGrid, 14_680_064, 66_060_288),
            (.buildingFootprints, 31_457_280, 134_217_728),
            (.railCorridorGeometry, 14_680_064, 47_185_920),
            (.timetableMetadata, 6_291_456, 31_457_280),
        ]),
        pack(.jpNagoya, sha: "f0b6638f34bb0920", compressed: 122_683_392, uncompressed: 478_150_656, ratio: 256, layers: [
            (.elevationDEM, 27_262_976, 81_788_928),
            (.coastlineWater, 5_242_880, 19_922_944),
            (.landcoverGrid, 13_631_488, 60_817_408),
            (.buildingFootprints, 50_331_648, 214_958_080),
            (.railCorridorGeometry, 17_825_792, 57_671_680),
            (.timetableMetadata, 8_388_608, 42_991_616),
        ]),
        pack(.jpTokyo, sha: "47167c9607ac0953", compressed: 233_832_448, uncompressed: 930_086_912, ratio: 251, layers: [
            (.elevationDEM, 37_748_736, 113_246_208),
            (.coastlineWater, 7_340_032, 28_311_552),
            (.landcoverGrid, 18_874_368, 83_886_080),
            (.buildingFootprints, 115_343_360, 492_830_720),
            (.railCorridorGeometry, 35_651_584, 115_343_360),
            (.timetableMetadata, 18_874_368, 96_468_992),
        ]),
        pack(.hongKong, sha: "e3c7f35a25d6e02d", compressed: 81_788_928, uncompressed: 327_155_712, ratio: 250, layers: [
            (.elevationDEM, 12_582_912, 37_748_736),
            (.coastlineWater, 6_291_456, 25_165_824),
            (.landcoverGrid, 5_242_880, 23_068_672),
            (.buildingFootprints, 41_943_040, 180_355_072),
            (.railCorridorGeometry, 10_485_760, 33_554_432),
            (.timetableMetadata, 5_242_880, 27_262_976),
        ]),
        pack(.finland, sha: "ec5795044339a512", compressed: 59_768_832, uncompressed: 217_055_232, ratio: 275, layers: [
            (.elevationDEM, 23_068_672, 69_206_016),
            (.coastlineWater, 9_437_184, 35_651_584),
            (.landcoverGrid, 12_582_912, 56_623_104),
            (.buildingFootprints, 6_291_456, 25_165_824),
            (.railCorridorGeometry, 6_291_456, 19_922_944),
            (.timetableMetadata, 2_097_152, 10_485_760),
        ]),
    ]

    /// The catalogue's manifest of a region.
    public static func manifest(for region: MapPackRegion) -> RegionPackManifest? {
        defaultCatalog.first { $0.region == region }
    }

    private static func pack(
        _ region: MapPackRegion,
        sha: String,
        compressed: Int64,
        uncompressed: Int64,
        ratio: Int64,
        layers: [(MapPackAssetLayer, Int64, Int64)]
    ) -> RegionPackManifest {
        RegionPackManifest(
            region: region,
            schemaVersion: currentPackSchemaVersion,
            compressedBytes: compressed,
            uncompressedBytes: uncompressed,
            compressionRatioPermille: ratio,
            sha256Prefix: sha,
            minAppVersion: catalogMinAppVersion,
            layers: layers.map { LayerSizeBreakdown(layer: $0.0, compressedBytes: $0.1, uncompressedBytes: $0.2) },
            isPinnedByActiveSave: false
        )
    }
}
