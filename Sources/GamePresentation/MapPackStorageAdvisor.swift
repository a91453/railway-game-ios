import Foundation

/// Decision 1619. Settings only reads the budget. A suggestion never
/// starts a download or removes a pack.
public enum MapPackStorageAdvisor {
    public struct ViewData: Equatable, Sendable {
        public let usage: String
        public let fraction: Double
        public let tier: String
        public let hint: StorageHint
        public let hintText: String
        public let cleanupHint: String?
    }

    struct Pack {
        let city: OverseasMap
        let status: MapPackStatus
        let bytes: Int64
        var carried = false
        var partDownloading = false
        // The downloader keeps no play history. Equal times use 1525's
        // stable region order, without guessing from file modification dates.
        var lastAccessSeconds: Int64 = 0
    }

    static func region(_ city: OverseasMap) -> MapPackRegion {
        switch city {
        case .hongKong: .hongKong
        case .rovaniemi: .finland
        case .fukuoka: .fukuoka
        case .kansai: .jpKansai
        case .tokyo: .jpTokyo
        }
    }

    static func records(taiwanBytes: Int64, packs: [Pack], playing: OverseasMap?) -> [InstalledPackRecord] {
        let schema = OfflineMapCacheBudgetSpec.currentPackSchemaVersion
        let taiwan = InstalledPackRecord(
            region: .taiwan, schemaVersion: schema, installedBytes: taiwanBytes,
            lastAccessSeconds: 0, isBoundToSave: false, isUserPinned: false, state: .verified
        )
        return [taiwan] + packs.compactMap { pack in
            let state: PackInstallState
            if pack.carried {
                state = .verified
            } else {
                switch pack.status {
                case .notAsked, .removed, .bundled: return nil
                // An older, readable edition need not have an obsolete schema.
                // Decision 2266: one waiting for the copy budget is whole.
                case .downloaded, .earlier, .downloading, .copyPaused: state = .verified
                case .refused(.incomplete), .failed: state = .partialDownload
                case .refused: state = .corrupted
                }
            }
            // A failed request alone is not evidence of a resident copy.
            // A refused download did arrive, but its size may be unknown.
            if pack.bytes <= 0 {
                guard case .refused = pack.status else { return nil }
            }
            return InstalledPackRecord(
                region: region(pack.city), schemaVersion: schema, installedBytes: max(0, pack.bytes),
                lastAccessSeconds: pack.lastAccessSeconds, isBoundToSave: pack.city == playing,
                isUserPinned: pack.carried || pack.status == .downloading || pack.partDownloading,
                state: state
            )
        }
    }

    static func summary(
        taiwanBytes: Int64, packs: [Pack], playing: OverseasMap?, device: DeviceStorageSnapshot,
        language: DisplayLanguage
    ) -> ViewData {
        let installed = records(taiwanBytes: taiwanBytes, packs: packs, playing: playing)
        let active = playing.map(region)
        let audit = OfflineMapCacheBudgetEngine.computeStorageAuditSummary(
            installed: installed, runtimeCacheBytes: 0, device: device, activeRegion: active
        )
        let hintLanguage: StorageHintLanguage = switch language {
        case .english: .english
        case .traditionalChinese: .traditionalChinese
        case .japanese: .japanese
        }
        // At low pressure show just the first optional way to make room.
        // Include refused packs even when their residual size is unknown.
        let repairs = audit.usages.filter {
            $0.reclaimReason == .corrupted || $0.reclaimReason == .partialDownload
        }.count
        // The audit's broken-byte total cannot signal a zero-size refusal.
        let first = audit.hints.first ?? .healthy
        let hint: StorageHint = repairs > 0 && first != .lowDeviceSpace ? .brokenPacksFound : first
        let needsSpace = first == .lowDeviceSpace || audit.hints.contains(.cleanupSuggested)
        let plan = OfflineMapCacheBudgetEngine.planEviction(
            neededBytes: audit.cleanupTargetBytes, installed: installed, activeRegion: active,
            minimumCount: needsSpace ? repairs + 1 : max(1, repairs)
        )
        let lines = plan.candidates.compactMap { candidate -> String? in
            guard let pack = packs.first(where: { region($0.city) == candidate.region }) else { return nil }
            let offer = MapPackChoices.offer(pack.city, status: pack.status, carried: pack.carried, playing: pack.city == playing)
            return suggestion(
                candidate, name: pack.city.pickerName(in: language), offer: offer,
                recommended: audit.autoCleanupRecommended, language: language
            )
        }
        return ViewData(
            usage: "\(capacity(audit.installedPackBytes)) / \(capacity(audit.packBudgetBytes))",
            fraction: min(1, max(0, Double(audit.packUsagePermille) / 1000)),
            tier: tierLabel(audit.tier, language), hint: hint, hintText: hint.text(hintLanguage),
            cleanupHint: lines.isEmpty ? nil : lines.joined(separator: "\n")
        )
    }

    private static func suggestion(
        _ candidate: EvictionCandidate, name: String, offer: MapPackChoices.Offer,
        recommended: Bool, language: DisplayLanguage
    ) -> String? {
        switch offer {
        case .remove, .update:
            let size = capacity(candidate.bytes)
            switch language {
            case .english:
                return recommended ? "Remove \(name) below to free about \(size)."
                    : "If needed, remove \(name) below to free about \(size)."
            case .traditionalChinese:
                return recommended ? "在下方刪除\(name)地圖，約可釋放 \(size)。"
                    : "如需空間，可在下方刪除\(name)地圖，約可釋放 \(size)。"
            case .japanese:
                return recommended ? "下の一覧で\(name)の地図を削除すると、約 \(size) 空きます。"
                    : "空き容量が必要な場合は、下の一覧で\(name)の地図を削除すると、約 \(size) 空きます。"
            }
        case .download, .retry:
            // These rows only offer a retry. Never promise that
            // downloading again will release the residual bytes.
            guard let action = MapPackChoices.buttonTitle(offer, in: language) else { return nil }
            let size = candidate.bytes > 0 ? " (\(capacity(candidate.bytes)))" : ""
            return "\(name)\(size) · \(action)"
        default: return nil
        }
    }

    public static func title(in language: DisplayLanguage) -> String {
        switch language {
        case .english: "Offline map storage"
        case .traditionalChinese: "離線地圖儲存空間"
        case .japanese: "オフライン地図のストレージ"
        }
    }

    public static func unavailable(in language: DisplayLanguage) -> String {
        switch language {
        case .english: "Device storage is unavailable."
        case .traditionalChinese: "暫時無法讀取裝置儲存空間。"
        case .japanese: "端末の空き容量を確認できません。"
        }
    }

    private static func tierLabel(_ tier: StorageTierProfile, _ language: DisplayLanguage) -> String {
        switch (language, tier) {
        case (.english, .constrained): "Device space · Limited"
        case (.english, .standard): "Device space · Standard"
        case (.english, .generous): "Device space · Ample"
        case (.traditionalChinese, .constrained): "裝置空間 · 吃緊"
        case (.traditionalChinese, .standard): "裝置空間 · 標準"
        case (.traditionalChinese, .generous): "裝置空間 · 充裕"
        case (.japanese, .constrained): "端末の空き容量・少なめ"
        case (.japanese, .standard): "端末の空き容量・標準"
        case (.japanese, .generous): "端末の空き容量・十分"
        }
    }

    // Decimal units match the download sizes in the rows below.
    static func capacity(_ bytes: Int64) -> String {
        if bytes == 0 { return "0 MB" }
        if bytes < 1_000_000 { return "<1 MB" }
        if bytes < 1_000_000_000 { return "\(Int((Double(bytes) / 1_000_000).rounded())) MB" }
        return String(format: "%.2f GB", Double(bytes) / 1_000_000_000)
    }

    // MARK: Device snapshot

    @concurrent public static func load(playing: OverseasMap?, language: DisplayLanguage) async -> ViewData? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let free = availableBytes(at: home), free >= 0 else { return nil }
        // This is a storage audit, not a download admission request.
        // Network and power state do not affect the summary.
        let device = DeviceStorageSnapshot(freeBytes: free, appContainerBytes: 0, network: .offline, isLowPowerMode: false)
        let packs = OverseasMaps.open.map { city in
            let status = MapPackDownloads.status(city)
            return Pack(
                city: city, status: status, bytes: installedBytes(city),
                carried: city.isCarried, partDownloading: city.parts.contains { MapPackDownloads.status($0) == .downloading }
            )
        }
        guard bundledTaiwanBytes > 0 else { return nil }
        return summary(taiwanBytes: bundledTaiwanBytes, packs: packs, playing: playing, device: device, language: language)
    }

    private static func availableBytes(at url: URL) -> Int64? {
        #if os(iOS) || os(macOS)
        if let free = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage {
            return free
        }
        #endif
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: url.path)
        return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
    }

    private static func size(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    // Taiwan has no pack.json. Its tiles are in BaseMap and Xcode copies
    // the taiwan_* grids and place data to the bundle's resource root.
    private static let bundledTaiwanBytes: Int64 = {
        guard let root = Bundle.main.resourceURL else { return 0 }
        let files = [root, root.appendingPathComponent("BaseMap")].flatMap {
            (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        }
        return OfflineMapCacheBudgetEngine.saturatingSum(files.filter {
            $0.lastPathComponent.hasPrefix("taiwan_") || $0.lastPathComponent == "taiwan.pmtiles"
        }.map(size))
    }()

    private static func installedBytes(_ city: OverseasMap) -> Int64 {
        if let pack = MapPack.current(city), let data = try? pack.file("pack", "json") {
            return listedBytes(MapPackDownloads.listedFileSizes(in: data), activeParts: pack.activeParts)
        }
        return OfflineMapCacheBudgetEngine.saturatingSum(MapPackDownloads.damagedFiles(city).map(size))
    }

    static func listedBytes(_ files: [String: Int64], activeParts: Set<String>?) -> Int64 {
        OfflineMapCacheBudgetEngine.saturatingSum(files.compactMap { name, bytes in
            if let slash = name.firstIndex(of: "/"), let activeParts,
               !activeParts.contains(String(name[..<slash])) { return nil }
            return max(0, bytes)
        })
    }
}
