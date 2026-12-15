import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1525: ``OfflineMapCacheBudgetSpec`` and
/// ``OfflineMapCacheBudgetEngine``: the eight-pack catalogue, the three
/// storage tiers and their boundaries, download admission (Wi-Fi, mobile
/// data, offline, Low Power Mode, the system reserve), the eviction order
/// and its protections, the exact shortfall, zip bombs and bad sizes,
/// Codable, deterministic order, the storage screen summary, and the
/// reference lines against the decision's text.
final class OfflineMapCacheBudgetTests: XCTestCase {
    private typealias Spec = OfflineMapCacheBudgetSpec
    private typealias Engine = OfflineMapCacheBudgetEngine

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private let mib: Int64 = 1_048_576
    private let gib: Int64 = 1_073_741_824

    // MARK: - Helpers

    private func record(
        _ region: MapPackRegion,
        mib size: Int64,
        access: Int64,
        state: PackInstallState = .verified,
        save: Bool = false,
        pin: Bool = false
    ) -> InstalledPackRecord {
        InstalledPackRecord(
            region: region,
            schemaVersion: Spec.currentPackSchemaVersion,
            installedBytes: size * mib,
            lastAccessSeconds: access,
            isBoundToSave: save,
            isUserPinned: pin,
            state: state
        )
    }

    private func device(free: Int64, network: NetworkKind = .wifi, lowPower: Bool = false) -> DeviceStorageSnapshot {
        DeviceStorageSnapshot(freeBytes: free, appContainerBytes: 2 * gib, network: network, isLowPowerMode: lowPower)
    }

    private func pack(_ region: MapPackRegion) throws -> RegionPackManifest {
        try XCTUnwrap(Spec.manifest(for: region))
    }

    /// A one-layer-per-requirement manifest whose totals add up.
    private func manifest(layers: [LayerSizeBreakdown], sha: String = "0123456789abcdef", version: String = "1.2.3", schema: Int = Spec.currentPackSchemaVersion) -> RegionPackManifest {
        let compressed = layers.reduce(Int64(0)) { $0 + $1.compressedBytes }
        let uncompressed = layers.reduce(Int64(0)) { $0 + $1.uncompressedBytes }
        return RegionPackManifest(
            region: .finland,
            schemaVersion: schema,
            compressedBytes: compressed,
            uncompressedBytes: uncompressed,
            compressionRatioPermille: uncompressed > 0 ? compressed * 1000 / uncompressed : 0,
            sha256Prefix: sha,
            minAppVersion: version,
            layers: layers,
            isPinnedByActiveSave: false
        )
    }

    private func requiredLayers(compressed: Int64 = 10, uncompressed: Int64 = 30) -> [LayerSizeBreakdown] {
        [.elevationDEM, .coastlineWater, .railCorridorGeometry, .timetableMetadata].map {
            LayerSizeBreakdown(layer: $0, compressedBytes: compressed * 1_048_576, uncompressedBytes: uncompressed * 1_048_576)
        }
    }

    // MARK: - Catalogue

    func testDefaultCatalogValidatesWithEightUniqueRegions() {
        XCTAssertEqual(Engine.validateCatalog(Spec.defaultCatalog), [])
        XCTAssertEqual(Spec.defaultCatalog.map(\.region), MapPackRegion.allCases)
        XCTAssertEqual(Set(Spec.defaultCatalog.map(\.region)).count, 8)
        XCTAssertEqual(Set(Spec.defaultCatalog.map(\.sha256Prefix)).count, 8)
    }

    func testCatalogLayerSumsRatiosAndExpansionHold() {
        for manifest in Spec.defaultCatalog {
            XCTAssertEqual(manifest.layers.reduce(0) { $0 + $1.compressedBytes }, manifest.compressedBytes, "\(manifest.region)")
            XCTAssertEqual(manifest.layers.reduce(0) { $0 + $1.uncompressedBytes }, manifest.uncompressedBytes, "\(manifest.region)")
            XCTAssertEqual(manifest.compressionRatioPermille, manifest.compressedBytes * 1000 / manifest.uncompressedBytes)
            XCTAssertLessThanOrEqual(manifest.uncompressedBytes * 1000 / manifest.compressedBytes, Spec.maxExpansionRatioPermille)
            XCTAssertLessThanOrEqual(manifest.compressedBytes, Spec.maxCompressedPackBytes)
            XCTAssertLessThanOrEqual(manifest.uncompressedBytes, Spec.maxUncompressedPackBytes)
            XCTAssertFalse(manifest.layers.contains { $0.layer.isRuntimeOnly })
            for layer in manifest.layers {
                XCTAssertLessThanOrEqual(layer.uncompressedBytes * 1000 / layer.compressedBytes, Spec.maxExpansionRatioPermille)
            }
            XCTAssertEqual(manifest.schemaVersion, Spec.currentPackSchemaVersion)
            XCTAssertFalse(manifest.isPinnedByActiveSave)
        }
    }

    func testBundledPackFitsTheAppBudgetAndOthersAreDownloads() {
        let bundled = Spec.defaultCatalog.filter { $0.region.isBundledAtLaunch }
        XCTAssertEqual(bundled.map(\.region), [.taiwan])
        XCTAssertLessThanOrEqual(bundled.reduce(0) { $0 + $1.compressedBytes }, Spec.bundledBinaryBudgetBytes)
        XCTAssertEqual(MapPackRegion.allCases.filter { !$0.isBundledAtLaunch }.count, 7)
        XCTAssertEqual(MapPackRegion.finland.gameRegionKey, "rovaniemi")
        XCTAssertEqual(MapPackRegion.jpKansai.gameRegionKey, "jp-kansai")
        XCTAssertEqual(MapPackRegion.hongKong.gameRegionKey, "hongKong")
    }

    func testCatalogIssuesCatchDuplicateMissingAndOverBudget() throws {
        var catalog = Spec.defaultCatalog
        catalog[1] = try pack(.taiwan)
        let issues = Engine.validateCatalog(catalog)
        XCTAssertTrue(issues.contains(.duplicateRegion(.taiwan)))
        XCTAssertTrue(issues.contains(.missingRegion(.fukuoka)))
        XCTAssertTrue(issues.contains(.bundledBudgetExceeded(bytes: 2 * 173_015_040)))
    }

    // MARK: - Tiers

    func testStorageTierBoundaries() {
        XCTAssertEqual(Engine.classifyStorageTier(freeBytes: -1), .constrained)
        XCTAssertEqual(Engine.classifyStorageTier(freeBytes: 0), .constrained)
        XCTAssertEqual(Engine.classifyStorageTier(freeBytes: 2 * gib - 1), .constrained)
        XCTAssertEqual(Engine.classifyStorageTier(freeBytes: 2 * gib), .standard)
        XCTAssertEqual(Engine.classifyStorageTier(freeBytes: 8 * gib), .standard)
        XCTAssertEqual(Engine.classifyStorageTier(freeBytes: 8 * gib + 1), .generous)
        XCTAssertEqual(Engine.classifyStorageTier(freeBytes: Int64.max), .generous)
    }

    func testTierQuotasAreOrderedAndGenerousHoldsEveryRegion() {
        let quotas = StorageTierProfile.allCases.map { OfflineMapCachePolicy.standard.quota(for: $0) }
        XCTAssertEqual(quotas.map(\.tier), [.constrained, .standard, .generous])
        for (lower, upper) in zip(quotas, quotas.dropFirst()) {
            XCTAssertLessThan(lower.packBudgetBytes, upper.packBudgetBytes)
            XCTAssertLessThan(lower.maxResidentRegions, upper.maxResidentRegions)
            XCTAssertLessThan(lower.runtimeCacheBudgetBytes, upper.runtimeCacheBudgetBytes)
        }
        for quota in quotas {
            XCTAssertLessThan(quota.lowWaterPermille, quota.highWaterPermille)
            XCTAssertLessThanOrEqual(quota.highWaterPermille, 1000)
        }
        let total = Spec.defaultCatalog.reduce(0) { $0 + $1.uncompressedBytes }
        XCTAssertLessThanOrEqual(total, Spec.generousPackBudgetBytes)
        XCTAssertEqual(Spec.generousMaxResidentRegions, MapPackRegion.allCases.count)
        XCTAssertTrue(Spec.defaultCatalog.allSatisfy { $0.uncompressedBytes <= Spec.constrainedPackBudgetBytes })
    }

    // MARK: - Admission

    func testWifiDownloadIsAllowed() throws {
        let decision = Engine.evaluateDownloadAdmission(pack: try pack(.fukuoka), installed: [], device: device(free: 10 * gib))
        XCTAssertEqual(decision, .allowDownload)
    }

    func testCellularDownloadWarnsWithItsSize() throws {
        let fukuoka = try pack(.fukuoka)
        let decision = Engine.evaluateDownloadAdmission(pack: fukuoka, installed: [], device: device(free: 10 * gib, network: .cellular))
        XCTAssertEqual(decision, .warnCellularData(bytes: 127_926_272))
    }

    func testOfflineIsBlockedAndAlreadyInstalledIsReported() throws {
        let fukuoka = try pack(.fukuoka)
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: fukuoka, installed: [], device: device(free: 10 * gib, network: .offline)), .blockOffline)
        let installed = [record(.fukuoka, mib: 466, access: 1)]
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: fukuoka, installed: installed, device: device(free: 10 * gib, network: .offline)), .alreadyInstalled)
    }

    func testLowPowerModeDefersOnlyLargePacks() throws {
        let tokyo = try pack(.jpTokyo)
        let finland = try pack(.finland)
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: tokyo, installed: [], device: device(free: 10 * gib, lowPower: true)), .deferUntilCharging)
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: finland, installed: [], device: device(free: 10 * gib, lowPower: true)), .allowDownload)
    }

    func testSystemReserveFloorIsNeverEaten() throws {
        let fukuoka = try pack(.fukuoka)
        let required = Engine.requiredFreeBytes(for: fukuoka)
        XCTAssertEqual(required, 127_926_272 + 488_636_416 + Spec.osReserveFloorBytes)
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: fukuoka, installed: [], device: device(free: required)), .allowDownload)
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: fukuoka, installed: [], device: device(free: required - 1)), .blockInsufficientFreeSpace(shortfallBytes: 1))
    }

    func testRegionLimitAsksToRemoveTheLeastRecentlyUsed() throws {
        let installed = [
            record(.jpKansai, mib: 646, access: 5),
            record(.jpSanyo, mib: 374, access: 9),
            record(.jpNagoya, mib: 456, access: 7),
            record(.hongKong, mib: 312, access: 8),
        ]
        let decision = Engine.evaluateDownloadAdmission(pack: try pack(.jpTokyo), installed: installed, device: device(free: 5 * gib / 2))
        XCTAssertEqual(decision, .requireEvictionFirst(candidates: [EvictionCandidate(region: .jpKansai, bytes: 646 * mib, reason: .leastRecentlyUsed)]))
    }

    func testTightSpaceRemovesACorruptedPackBeforeAnOlderWorkingOne() throws {
        let installed = [
            record(.hongKong, mib: 100, access: 50, state: .corrupted),
            record(.fukuoka, mib: 466, access: 1),
        ]
        let decision = Engine.evaluateDownloadAdmission(pack: try pack(.finland), installed: installed, device: device(free: 1_288_490_188))
        XCTAssertEqual(decision, .requireEvictionFirst(candidates: [EvictionCandidate(region: .hongKong, bytes: 100 * mib, reason: .corrupted)]))
    }

    func testEveryRegionPinnedGivesTheExactShortfall() throws {
        let installed = [
            record(.fukuoka, mib: 466, access: 1, save: true),
            record(.hongKong, mib: 312, access: 2),
        ]
        let free = gib + 100 * mib
        let finland = try pack(.finland)
        let decision = Engine.evaluateDownloadAdmission(pack: finland, installed: installed, device: device(free: free), activeRegion: .hongKong)
        XCTAssertEqual(decision, .blockInsufficientFreeSpace(shortfallBytes: Engine.requiredFreeBytes(for: finland) - free))
        XCTAssertEqual(decision, .blockInsufficientFreeSpace(shortfallBytes: 171_966_464))
    }

    func testRegionLimitWithNothingRemovableBlocks() throws {
        let installed = [
            record(.fukuoka, mib: 100, access: 1, save: true),
            record(.jpSanyo, mib: 100, access: 2, pin: true),
            record(.jpNagoya, mib: 100, access: 3, pin: true),
            record(.hongKong, mib: 100, access: 4),
        ]
        let decision = Engine.evaluateDownloadAdmission(pack: try pack(.finland), installed: installed, device: device(free: 5 * gib), activeRegion: .hongKong)
        XCTAssertEqual(decision, .blockRegionLimitReached(limit: 4))
    }

    func testCorruptedCopyOfTheSameRegionCountsAsFreeSpace() throws {
        let finland = try pack(.finland)
        let required = Engine.requiredFreeBytes(for: finland)
        let broken = [record(.finland, mib: 60, access: 1, state: .corrupted)]
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: finland, installed: broken, device: device(free: required - 50 * mib)), .allowDownload)
        let stale = [record(.finland, mib: 60, access: 1, state: .staleSchema)]
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: finland, installed: stale, device: device(free: required - 50 * mib)), .blockInsufficientFreeSpace(shortfallBytes: 50 * mib))
    }

    // MARK: - Eviction

    func testEvictionOrderAndProtections() {
        let installed = [
            record(.taiwan, mib: 640, access: 0),
            record(.jpKansai, mib: 646, access: 3),
            record(.jpTokyo, mib: 887, access: 1, save: true),
            record(.jpSanyo, mib: 100, access: 9, state: .corrupted),
            record(.jpNagoya, mib: 50, access: 8, state: .partialDownload),
            record(.hongKong, mib: 312, access: 7, state: .staleSchema),
            record(.fukuoka, mib: 466, access: 0, state: .corrupted),
            record(.finland, mib: 207, access: 2),
        ]
        let plan = Engine.planEviction(neededBytes: Int64.max, installed: installed, activeRegion: .fukuoka)
        XCTAssertEqual(plan.candidates.map(\.region), [.jpSanyo, .jpNagoya, .hongKong, .finland, .jpKansai])
        XCTAssertEqual(plan.candidates.map(\.reason), [.corrupted, .partialDownload, .staleSchema, .leastRecentlyUsed, .leastRecentlyUsed])
        XCTAssertEqual(plan.protectedRegions, [.fukuoka, .jpTokyo, .taiwan])
        XCTAssertEqual(plan.freeableBytes, (100 + 50 + 312 + 207 + 646) * mib)
        XCTAssertFalse(plan.satisfiesTarget)
        XCTAssertEqual(plan.shortfallBytes, Int64.max - plan.freeableBytes)
    }

    func testEvictionStopsAtTheTargetAndTiesGoByRegionID() {
        let installed = [
            record(.jpKansai, mib: 300, access: 4),
            record(.fukuoka, mib: 300, access: 4),
            record(.hongKong, mib: 300, access: 9),
        ]
        let plan = Engine.planEviction(neededBytes: 300 * mib, installed: installed, activeRegion: nil)
        XCTAssertEqual(plan.candidates.map(\.region), [.fukuoka])
        XCTAssertTrue(plan.satisfiesTarget)
        XCTAssertEqual(plan.shortfallBytes, 0)
        let two = Engine.planEviction(neededBytes: 300 * mib + 1, installed: installed, activeRegion: nil)
        XCTAssertEqual(two.candidates.map(\.region), [.fukuoka, .jpKansai])
        let none = Engine.planEviction(neededBytes: 0, installed: installed, activeRegion: nil)
        XCTAssertEqual(none.candidates, [])
        XCTAssertTrue(none.satisfiesTarget)
    }

    func testUserPinKeepsWorkingPacksButNotBrokenOnes() {
        let installed = [
            record(.jpKansai, mib: 300, access: 1, pin: true),
            record(.hongKong, mib: 200, access: 2, state: .staleSchema, pin: true),
            record(.jpSanyo, mib: 100, access: 3, state: .partialDownload, pin: true),
        ]
        let plan = Engine.planEviction(neededBytes: Int64.max, installed: installed, activeRegion: nil)
        XCTAssertEqual(plan.candidates, [EvictionCandidate(region: .jpSanyo, bytes: 100 * mib, reason: .partialDownload)])
    }

    // MARK: - Integrity

    func testZipBombLayerIsRejected() {
        var layers = requiredLayers()
        layers.append(LayerSizeBreakdown(layer: .buildingFootprints, compressedBytes: 1 * mib, uncompressedBytes: 7 * mib))
        let bomb = manifest(layers: layers)
        let issues = Engine.validateManifestIntegrity(bomb)
        XCTAssertEqual(issues, [.expansionRatioExceeded(layer: .buildingFootprints, permille: 7000)])
        XCTAssertEqual(Engine.evaluateDownloadAdmission(pack: bomb, installed: [], device: device(free: 10 * gib)), .rejectExpansionBomb(issues: issues))
    }

    func testOversizedAndOverflowingPacksAreBombs() {
        let huge = manifest(layers: requiredLayers(compressed: 60, uncompressed: 300))
        XCTAssertTrue(Engine.validateManifestIntegrity(huge).contains(.uncompressedPackTooLarge(bytes: 1200 * mib)))
        let overflow = RegionPackManifest(
            region: .finland, schemaVersion: Spec.currentPackSchemaVersion, compressedBytes: 1, uncompressedBytes: Int64.max,
            compressionRatioPermille: 0, sha256Prefix: "0123456789abcdef", minAppVersion: "1.0.0",
            layers: requiredLayers(), isPinnedByActiveSave: false
        )
        let issues = Engine.validateManifestIntegrity(overflow)
        XCTAssertTrue(issues.contains(.expansionRatioExceeded(layer: nil, permille: Int64.max)))
        guard case .rejectExpansionBomb = Engine.evaluateDownloadAdmission(pack: overflow, installed: [], device: device(free: 10 * gib)) else {
            return XCTFail("an overflowing pack must be rejected as a bomb")
        }
    }

    func testZeroAndNegativeSizesAreRejected() {
        var layers = requiredLayers()
        layers[0] = LayerSizeBreakdown(layer: .elevationDEM, compressedBytes: 0, uncompressedBytes: 10)
        layers[1] = LayerSizeBreakdown(layer: .coastlineWater, compressedBytes: -5, uncompressedBytes: -1)
        let bad = manifest(layers: layers)
        let issues = Engine.validateManifestIntegrity(bad)
        XCTAssertTrue(issues.contains(.nonPositiveSize(layer: .elevationDEM)))
        XCTAssertTrue(issues.contains(.nonPositiveSize(layer: .coastlineWater)))
        let empty = manifest(layers: [])
        XCTAssertTrue(Engine.validateManifestIntegrity(empty).contains(.nonPositiveSize(layer: nil)))
        guard case .rejectCorruptedIntegrity = Engine.evaluateDownloadAdmission(pack: bad, installed: [], device: device(free: 10 * gib)) else {
            return XCTFail("bad sizes must be rejected")
        }
    }

    func testIntegrityCatchesSumsRatioChecksumVersionAndLayers() throws {
        let good = try pack(.finland)
        let tampered = RegionPackManifest(
            region: .finland, schemaVersion: 2, compressedBytes: good.compressedBytes + 1, uncompressedBytes: good.uncompressedBytes,
            compressionRatioPermille: 999, sha256Prefix: "0000000000000000", minAppVersion: "1.0",
            layers: Array(good.layers.dropFirst()) + [good.layers[1], LayerSizeBreakdown(layer: .map3DTileCache, compressedBytes: 1, uncompressedBytes: 2)],
            isPinnedByActiveSave: false
        )
        let issues = Engine.validateManifestIntegrity(tampered)
        XCTAssertEqual(issues.first, .unsupportedSchemaVersion(2))
        for expected: ManifestIntegrityIssue in [
            .invalidChecksumPrefix, .invalidMinAppVersion, .runtimeLayerInManifest, .duplicateLayer(.coastlineWater),
            .missingRequiredLayer(.elevationDEM), .compressionRatioMismatch(stated: 999, computed: 275),
        ] {
            XCTAssertTrue(issues.contains(expected), "\(expected)")
        }
        XCTAssertTrue(issues.contains { if case .compressedSumMismatch = $0 { true } else { false } })
        XCTAssertTrue(issues.contains { if case .uncompressedSumMismatch = $0 { true } else { false } })
        XCTAssertFalse(Engine.isValidChecksumPrefix("C4E86B5892669B54"))
        XCTAssertFalse(Engine.isValidAppVersion("1..0"))
        XCTAssertTrue(Engine.isValidAppVersion("12.0.3"))
    }

    // MARK: - Codable and determinism

    func testCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()
        let catalog = try decoder.decode([RegionPackManifest].self, from: encoder.encode(Spec.defaultCatalog))
        XCTAssertEqual(catalog, Spec.defaultCatalog)
        let decisions: [CachePolicyDecision] = [
            .allowDownload, .requireEvictionFirst(candidates: [EvictionCandidate(region: .jpTokyo, bytes: 5, reason: .staleSchema)]),
            .warnCellularData(bytes: 9), .blockInsufficientFreeSpace(shortfallBytes: 3), .blockRegionLimitReached(limit: 2),
            .blockOffline, .deferUntilCharging, .alreadyInstalled,
            .rejectCorruptedIntegrity(issues: [.missingRequiredLayer(.elevationDEM)]),
            .rejectExpansionBomb(issues: [.expansionRatioExceeded(layer: nil, permille: 9000)]),
        ]
        XCTAssertEqual(try decoder.decode([CachePolicyDecision].self, from: encoder.encode(decisions)), decisions)
        let policy = try decoder.decode(OfflineMapCachePolicy.self, from: encoder.encode(OfflineMapCachePolicy.standard))
        XCTAssertEqual(policy, .standard)
        let summary = Engine.computeStorageAuditSummary(installed: [record(.jpSanyo, mib: 10, access: 1, state: .corrupted)], runtimeCacheBytes: 5, device: device(free: gib))
        XCTAssertEqual(try decoder.decode(StorageAuditSummary.self, from: encoder.encode(summary)), summary)
        XCTAssertEqual(try encoder.encode(summary), try encoder.encode(summary))
    }

    func testResultsDoNotDependOnInputOrder() {
        let installed = [
            record(.jpKansai, mib: 646, access: 3),
            record(.finland, mib: 207, access: 3),
            record(.jpSanyo, mib: 100, access: 9, state: .corrupted),
            record(.hongKong, mib: 312, access: 7, state: .staleSchema),
            record(.fukuoka, mib: 466, access: 3),
        ]
        let forward = Engine.planEviction(neededBytes: 1_000 * mib, installed: installed, activeRegion: nil)
        let backward = Engine.planEviction(neededBytes: 1_000 * mib, installed: installed.reversed(), activeRegion: nil)
        XCTAssertEqual(forward, backward)
        XCTAssertEqual(forward.candidates.map(\.region), [.jpSanyo, .hongKong, .finland, .fukuoka])
        let snapshot = device(free: 3 * gib)
        XCTAssertEqual(
            Engine.computeStorageAuditSummary(installed: installed, runtimeCacheBytes: 0, device: snapshot),
            Engine.computeStorageAuditSummary(installed: installed.reversed(), runtimeCacheBytes: 0, device: snapshot)
        )
    }

    // MARK: - Storage screen

    func testStorageAuditSummaryIsExact() {
        let installed = [
            record(.taiwan, mib: 640, access: 0),
            record(.jpKansai, mib: 646, access: 3),
            record(.jpTokyo, mib: 887, access: 9, pin: true),
            record(.jpSanyo, mib: 100, access: 4, state: .corrupted),
            record(.hongKong, mib: 312, access: 5, state: .staleSchema),
            record(.fukuoka, mib: 50, access: 6, state: .partialDownload),
        ]
        let summary = Engine.computeStorageAuditSummary(installed: installed, runtimeCacheBytes: 500 * mib, device: device(free: 3 * gib), activeRegion: .fukuoka)
        XCTAssertEqual(summary.tier, .standard)
        XCTAssertEqual(summary.installedPackBytes, 2_635 * mib)
        XCTAssertEqual(summary.totalManagedBytes, 3_135 * mib)
        XCTAssertEqual(summary.usages.map(\.region), [.jpTokyo, .jpKansai, .taiwan, .hongKong, .jpSanyo, .fukuoka])
        XCTAssertEqual(summary.usages.map(\.sharePermille), [282, 206, 204, 99, 31, 15])
        XCTAssertEqual(summary.runtimeCacheSharePermille, 159)
        XCTAssertEqual(summary.usages.map(\.isProtected), [false, false, true, false, false, true])
        XCTAssertEqual(summary.usages.map(\.reclaimReason), [nil, .leastRecentlyUsed, nil, .staleSchema, .corrupted, nil])
        XCTAssertEqual(summary.brokenReclaimableBytes, 412 * mib)
        XCTAssertEqual(summary.evictableVerifiedBytes, 646 * mib)
        XCTAssertEqual(summary.safelyReclaimableBytes, 912 * mib)
        XCTAssertEqual(summary.packUsagePermille, 857)
        XCTAssertEqual(summary.cleanupTargetBytes, (412 + 116) * mib)
        XCTAssertTrue(summary.autoCleanupRecommended)
        XCTAssertEqual(summary.hints, [.brokenPacksFound, .runtimeCacheOverBudget])
        XCTAssertEqual(summary.appContainerBytes, 2 * gib)
    }

    func testHighWaterSuggestsCleanupDownToLowWater() {
        let installed = [
            record(.fukuoka, mib: 466, access: 1),
            record(.hongKong, mib: 312, access: 2),
            record(.finland, mib: 207, access: 3),
        ]
        let summary = Engine.computeStorageAuditSummary(installed: installed, runtimeCacheBytes: 0, device: device(free: 3 * gib / 2))
        XCTAssertEqual(summary.tier, .constrained)
        XCTAssertEqual(summary.packUsagePermille, 961)
        XCTAssertEqual(summary.cleanupTargetBytes, 985 * mib - 751_619_276)
        XCTAssertEqual(summary.hints, [.cleanupSuggested])
        let low = Engine.computeStorageAuditSummary(installed: [], runtimeCacheBytes: 0, device: device(free: 512 * mib))
        XCTAssertEqual(low.hints, [.lowDeviceSpace])
        XCTAssertTrue(low.autoCleanupRecommended)
        let fine = Engine.computeStorageAuditSummary(installed: [], runtimeCacheBytes: 0, device: device(free: 20 * gib))
        XCTAssertEqual(fine.hints, [.healthy])
        XCTAssertFalse(fine.autoCleanupRecommended)
        XCTAssertEqual(fine.runtimeCacheSharePermille, 0)
    }

    func testHintsHaveKeysAndThreeLanguages() {
        XCTAssertEqual(Set(StorageHint.allCases.map(\.localizationKey)).count, StorageHint.allCases.count)
        for hint in StorageHint.allCases {
            XCTAssertTrue(hint.localizationKey.hasPrefix("offlineMap.storage."))
            let texts = StorageHintLanguage.allCases.map { hint.text($0) }
            XCTAssertEqual(Set(texts).count, 3, "\(hint)")
            XCTAssertFalse(texts.contains { $0.isEmpty })
        }
    }

    // MARK: - The decision's text

    func testReferenceLinesMatchTheDecision() throws {
        let doc = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1525.md"), encoding: .utf8)
        let lines = Engine.referenceLines()
        XCTAssertEqual(lines.count, 11)
        for line in lines {
            XCTAssertTrue(doc.contains(line + "\n"), line)
        }
        XCTAssertTrue(doc.hasPrefix("### 1525. "))
    }
}
