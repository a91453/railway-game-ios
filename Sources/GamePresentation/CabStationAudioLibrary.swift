import Foundation
import GameCore

/// Decision 1240 (PR-A0b): offline pre-synthesized real station-name audio
/// library covering every real-world region (`taiwan`, `fukuoka`,
/// `hongkong`, `rovaniemi`; decision 1278, `kansai`).
///
/// Packaging strategy:
/// - **Taiwan**: bundled in `GamePresentation`'s `Bundle.module` under
///   `CabStations/taiwan/` (`manifest.json` + 1,034 `.m4a` clips in `zh-TW`
///   and `en-US`), shared by SwiftPM tests and the iOS app.
/// - **Overseas MapPacks (`fukuoka`, `kansai`, `hongkong`, `rovaniemi`)**: stored inside
///   each region's `MapPack` as two flat base files (`cab_stations.bin` and
///   `cab_stations_index.json`) so on-demand Background Assets delivery keeps
///   the main iOS binary small and avoids subfolder path rules. On first
///   playback of an overseas clip, the requested byte slice is extracted to
///   `Caches/CabStations/<region>/` and reused on subsequent lookups when its
///   size and SHA-256 match the index (decision 1827).
public final class CabStationAudioLibrary: @unchecked Sendable {
    /// Shared app-wide station audio library backed by `Bundle.module` (Taiwan)
    /// and ``MapPack/current(_:)`` (overseas regions).
    public static let shared = CabStationAudioLibrary()

    /// Root subdirectory inside `Bundle.module` for bundled station audio.
    public static let resourceRootDirectory = "CabStations"
    /// Taiwan subfolder under ``resourceRootDirectory``.
    public static let taiwanSubdirectory = "taiwan"
    /// Manifest filename inside the Taiwan station audio folder.
    public static let taiwanManifestFileName = "manifest.json"
    /// Packed binary audio blob filename in each overseas `MapPack`.
    public static let overseasBinaryFileName = "cab_stations.bin"
    /// Index manifest filename in each overseas `MapPack`.
    public static let overseasIndexFileName = "cab_stations_index.json"

    private let taiwanDirectoryOverride: URL?
    private let bundle: Bundle
    private let mapPackProvider: @Sendable (OverseasMap) -> MapPack?
    private let cacheDirectory: URL

    private let lock = NSLock()
    private var cachedTaiwanBackend: RegionBackend?
    private var didAttemptTaiwanLoad = false
    private var cachedOverseasBackends: [OverseasMap: CachedOverseasBackend] = [:]

    /// Creates a station audio library instance. Parameters default to the
    /// production `Bundle.module`, `MapPack.current(_:)`, and `Caches/CabStations`.
    public init(
        taiwanDirectory: URL? = nil,
        bundle: Bundle = CabAnnouncerAudio.resourceBundle,
        mapPackProvider: @escaping @Sendable (OverseasMap) -> MapPack? = { MapPack.current($0) },
        cacheDirectory: URL? = nil
    ) {
        self.taiwanDirectoryOverride = taiwanDirectory
        self.bundle = bundle
        self.mapPackProvider = mapPackProvider
        self.cacheDirectory = cacheDirectory ?? Self.defaultCacheDirectory()
    }

    /// Closure adapter compatible with ``CabStationAudioResolver`` without
    /// extra regional/system hints.
    public var defaultResolver: CabStationAudioResolver {
        { [weak self] rawStationName, language in
            self?.audioURL(for: rawStationName, language: language)
        }
    }

    /// Context-aware closure adapter compatible with
    /// ``CabContextualStationAudioResolver``.
    public var contextualResolver: CabContextualStationAudioResolver {
        { [weak self] rawStationName, language, context in
            self?.audioURL(for: rawStationName, language: language, context: context)
        }
    }

    /// Resolves the local `.m4a` file URL for `rawStationName` in `language`
    /// using optional region, railway system ID, and coordinate hints in
    /// `context`.
    ///
    /// Returns `nil` for unrecorded or player-custom station names so
    /// `CabAnnouncerSpeaker` cleanly falls back to ranked system TTS for that
    /// station segment alone.
    public func audioURL(
        for rawStationName: String,
        language: CabSpeechLanguage,
        context: CabStationAudioContext = CabStationAudioContext()
    ) -> URL? {
        let trimmed = rawStationName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        for region in searchRegions(for: language, context: context) {
            guard let backend = loadBackend(for: region) else { continue }
            guard let entry = selectEntry(
                rawName: rawStationName,
                trimmedName: trimmed,
                language: language,
                context: context,
                in: backend.index
            ) else {
                continue
            }
            if let url = materializeURL(for: entry, backend: backend) {
                return url
            }
        }
        return nil
    }

    /// Returns whether an index entry exists for `rawStationName` in `language`
    /// under `context` (without extracting packed audio bytes).
    public func hasEntry(
        for rawStationName: String,
        language: CabSpeechLanguage,
        context: CabStationAudioContext = CabStationAudioContext()
    ) -> Bool {
        let trimmed = rawStationName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        for region in searchRegions(for: language, context: context) {
            guard let backend = loadBackend(for: region) else { continue }
            if selectEntry(
                rawName: rawStationName,
                trimmedName: trimmed,
                language: language,
                context: context,
                in: backend.index
            ) != nil {
                return true
            }
        }
        return false
    }

    /// Number of audio clip entries loaded for `region`, or `0` if that
    /// region's bundle or MapPack is unavailable.
    public func entryCount(for region: RailDiscoveryRegion) -> Int {
        loadBackend(for: region)?.index.entries.count ?? 0
    }

    /// All distinct `(stationKey, writtenText, language, file)` entries loaded
    /// for `region`, useful for integrity verification in tests.
    func entries(for region: RailDiscoveryRegion) -> [EntrySummary] {
        guard let backend = loadBackend(for: region) else { return [] }
        return backend.index.entries.map { entry in
            let coordinate: CabStationAudioContext.Coordinate? = {
                guard let latitude = entry.latitude, let longitude = entry.longitude else { return nil }
                return CabStationAudioContext.Coordinate(latitude: latitude, longitude: longitude)
            }()
            return EntrySummary(
                stationKey: entry.stationKey,
                language: entry.language,
                file: entry.file,
                writtenText: entry.writtenText,
                sizeBytes: entry.sizeBytes,
                sha256: entry.sha256,
                systems: entry.systems ?? [],
                coordinate: coordinate
            )
        }
    }

    /// Clears cached index metadata (and optionally extracted overseas cache
    /// files when `removingExtractedFiles` is `true`).
    public func clearCache(removingExtractedFiles: Bool = false) {
        lock.lock()
        cachedTaiwanBackend = nil
        didAttemptTaiwanLoad = false
        cachedOverseasBackends.removeAll()
        lock.unlock()

        if removingExtractedFiles {
            try? FileManager.default.removeItem(at: cacheDirectory)
        }
    }

    // MARK: - Internal summary & models

    struct EntrySummary: Hashable, Sendable {
        let stationKey: String
        let language: CabSpeechLanguage
        let file: String
        let writtenText: String
        let sizeBytes: Int64
        let sha256: String
        let systems: [String]
        let coordinate: CabStationAudioContext.Coordinate?
    }

    private struct Manifest: Decodable {
        let version: Int
        let region: String
        let storage: String
        let entries: [Entry]
    }

    private struct Entry: Decodable {
        let stationKey: String
        let language: CabSpeechLanguage
        let file: String
        let writtenText: String
        let aliases: [String]
        let sizeBytes: Int64
        let durationSec: Double
        let sha256: String
        let offset: Int64?
        let length: Int64?
        let systems: [String]?
        let latitude: Double?
        let longitude: Double?
    }

    private struct RegionIndex {
        let entries: [Entry]
        /// Exact `stationKey` / `writtenText` match per language (prioritized over
        /// secondary aliases so e.g. `左營` matches `左營` before `左營(舊城)`).
        let exactByLanguage: [CabSpeechLanguage: [String: [Int]]]
        /// All exact alias keys (`stationKey`, `writtenText`, `aliases`) per language.
        let aliasByLanguage: [CabSpeechLanguage: [String: [Int]]]
        /// Lowercased alias keys per language for case-insensitive fallback.
        let lowercasedAliasByLanguage: [CabSpeechLanguage: [String: [Int]]]

        init(entries: [Entry]) {
            self.entries = entries
            var exact: [CabSpeechLanguage: [String: [Int]]] = [:]
            var alias: [CabSpeechLanguage: [String: [Int]]] = [:]
            var lowercased: [CabSpeechLanguage: [String: [Int]]] = [:]

            func appendUnique(_ index: Int, to table: inout [CabSpeechLanguage: [String: [Int]]], language: CabSpeechLanguage, key: String) {
                let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                var list = table[language, default: [:]][trimmed, default: []]
                if !list.contains(index) {
                    list.append(index)
                    table[language, default: [:]][trimmed] = list
                }
            }

            for (idx, entry) in entries.enumerated() {
                appendUnique(idx, to: &exact, language: entry.language, key: entry.stationKey)
                appendUnique(idx, to: &exact, language: entry.language, key: entry.writtenText)

                appendUnique(idx, to: &alias, language: entry.language, key: entry.stationKey)
                appendUnique(idx, to: &alias, language: entry.language, key: entry.writtenText)
                for a in entry.aliases {
                    appendUnique(idx, to: &alias, language: entry.language, key: a)
                }

                for key in [entry.stationKey, entry.writtenText] + entry.aliases {
                    let lower = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard !lower.isEmpty else { continue }
                    var list = lowercased[entry.language, default: [:]][lower, default: []]
                    if !list.contains(idx) {
                        list.append(idx)
                        lowercased[entry.language, default: [:]][lower] = list
                    }
                }
            }

            self.exactByLanguage = exact
            self.aliasByLanguage = alias
            self.lowercasedAliasByLanguage = lowercased
        }
    }

    private enum StorageBackend {
        case bundleDirectory(URL)
        case packedMapPack(city: OverseasMap, binaryURL: URL)
    }

    private struct RegionBackend {
        let index: RegionIndex
        let storage: StorageBackend
    }

    private struct CachedOverseasBackend {
        let changes: Int
        let packRoot: URL
        let indexURL: URL
        let binaryURL: URL
        let backend: RegionBackend
    }

    // MARK: - Backend loading

    private static func defaultCacheDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(resourceRootDirectory, isDirectory: true)
    }

    private func searchRegions(
        for language: CabSpeechLanguage,
        context: CabStationAudioContext
    ) -> [RailDiscoveryRegion] {
        if let region = context.region {
            return [region]
        }
        switch language {
        case .zhTW: return [.taiwan]
        // Decision 1278: Japan's two maps, Kyushu's and Kansai's.
        case .jaJP: return [.kyushu, .kansai]
        case .zhHK: return [.hongKong]
        case .fiFI: return [.rovaniemi]
        case .enUS: return [.taiwan, .hongKong, .kyushu, .kansai, .rovaniemi]
        }
    }

    private func loadBackend(for region: RailDiscoveryRegion) -> RegionBackend? {
        switch region {
        case .taiwan:
            return loadTaiwanBackend()
        case .kyushu:
            return loadOverseasBackend(for: .fukuoka)
        case .kansai:
            return loadOverseasBackend(for: .kansai)
        case .hongKong:
            return loadOverseasBackend(for: .hongKong)
        case .rovaniemi:
            return loadOverseasBackend(for: .rovaniemi)
        }
    }

    private func resolveTaiwanDirectory() -> URL? {
        if let taiwanDirectoryOverride {
            return taiwanDirectoryOverride
        }
        if let root = bundle.url(forResource: Self.resourceRootDirectory, withExtension: nil) {
            return root.appendingPathComponent(Self.taiwanSubdirectory, isDirectory: true)
        }
        return bundle.url(
            forResource: Self.taiwanSubdirectory,
            withExtension: nil,
            subdirectory: Self.resourceRootDirectory
        )
    }

    private func loadTaiwanBackend() -> RegionBackend? {
        lock.lock()
        if didAttemptTaiwanLoad {
            let existing = cachedTaiwanBackend
            lock.unlock()
            return existing
        }
        lock.unlock()

        let loaded: RegionBackend? = {
            guard let dir = resolveTaiwanDirectory() else { return nil }
            let manifestURL = dir.appendingPathComponent(Self.taiwanManifestFileName, isDirectory: false)
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
            else {
                return nil
            }
            return RegionBackend(
                index: RegionIndex(entries: manifest.entries),
                storage: .bundleDirectory(dir)
            )
        }()

        lock.lock()
        if !didAttemptTaiwanLoad {
            cachedTaiwanBackend = loaded
            didAttemptTaiwanLoad = true
        }
        let result = cachedTaiwanBackend
        lock.unlock()
        return result
    }

    private func loadOverseasBackend(for city: OverseasMap) -> RegionBackend? {
        let currentChanges = MapPackDownloads.changes
        guard let pack = mapPackProvider(city) else { return nil }
        let indexURL = pack.url(of: Self.overseasIndexFileName)
        let binaryURL = pack.url(of: Self.overseasBinaryFileName)

        lock.lock()
        if let cached = cachedOverseasBackends[city],
           cached.changes == currentChanges,
           cached.packRoot == pack.root,
           cached.indexURL == indexURL,
           cached.binaryURL == binaryURL
        {
            lock.unlock()
            return cached.backend
        }
        lock.unlock()

        guard FileManager.default.fileExists(atPath: indexURL.path),
              FileManager.default.fileExists(atPath: binaryURL.path),
              let data = try? Data(contentsOf: indexURL),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
        else {
            return nil
        }

        let backend = RegionBackend(
            index: RegionIndex(entries: manifest.entries),
            storage: .packedMapPack(city: city, binaryURL: binaryURL)
        )

        lock.lock()
        cachedOverseasBackends[city] = CachedOverseasBackend(
            changes: currentChanges,
            packRoot: pack.root,
            indexURL: indexURL,
            binaryURL: binaryURL,
            backend: backend
        )
        lock.unlock()
        return backend
    }

    // MARK: - Candidate lookup & disambiguation

    private func selectEntry(
        rawName: String,
        trimmedName: String,
        language: CabSpeechLanguage,
        context: CabStationAudioContext,
        in index: RegionIndex
    ) -> Entry? {
        let lookupKey: String
        if language == .zhHK {
            lookupKey = trimmedName.replacingOccurrences(of: "茘", with: "荔")
        } else {
            lookupKey = trimmedName
        }

        let candidateIndices = candidateIndexList(
            for: lookupKey,
            originalTrimmed: trimmedName,
            language: language,
            in: index
        )
        guard !candidateIndices.isEmpty else { return nil }

        var candidates = candidateIndices.map { index.entries[$0] }
        if candidates.count == 1 {
            return candidates[0]
        }

        // 1. Disambiguate by normalized railway system ID (e.g. `trtc`/`mrt` vs `tmrt`,
        //    `krtc` vs `tra`, `fksubway` vs `jrkyushu`).
        if let rawSystem = context.systemID, !rawSystem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let targetSystem = Self.canonicalSystemID(rawSystem)
            let systemMatches = candidates.filter { entry in
                (entry.systems ?? []).contains { Self.canonicalSystemID($0) == targetSystem }
            }
            if systemMatches.count == 1 {
                return systemMatches[0]
            }
            if !systemMatches.isEmpty {
                candidates = systemMatches
            }
        }

        // 2. Disambiguate by geographic coordinate proximity (handles custom lines
        //    calling at real-world stations without an acquired real line ID).
        if let coord = context.stationCoordinates[rawName]
            ?? context.stationCoordinates[trimmedName]
            ?? context.stationCoordinates[lookupKey]
        {
            var bestEntry: Entry?
            var bestDistance = Double.greatestFiniteMagnitude
            for entry in candidates {
                guard let lat = entry.latitude, let lon = entry.longitude else { continue }
                let distance = Self.approximateMetresBetween(
                    lat1: coord.latitude,
                    lon1: coord.longitude,
                    lat2: lat,
                    lon2: lon
                )
                if distance < bestDistance {
                    bestDistance = distance
                    bestEntry = entry
                }
            }
            if let bestEntry {
                return bestEntry
            }
        }

        return candidates[0]
    }

    private func candidateIndexList(
        for key: String,
        originalTrimmed: String,
        language: CabSpeechLanguage,
        in index: RegionIndex
    ) -> [Int] {
        let keysToTry = key == originalTrimmed ? [key] : [originalTrimmed, key]

        for candidateKey in keysToTry {
            if let exact = index.exactByLanguage[language]?[candidateKey], !exact.isEmpty {
                return exact
            }
        }
        for candidateKey in keysToTry {
            if let alias = index.aliasByLanguage[language]?[candidateKey], !alias.isEmpty {
                return alias
            }
        }
        for candidateKey in keysToTry {
            let lower = candidateKey.lowercased()
            if let ci = index.lowercasedAliasByLanguage[language]?[lower], !ci.isEmpty {
                return ci
            }
        }
        return []
    }

    private static func canonicalSystemID(_ rawID: String) -> String {
        let lowered = rawID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lowered {
        case "trtc", "mrt": return "mrt"
        case "tra", "tra_sched": return "tra"
        case "thsr", "thsr_sched": return "thsr"
        case "afr", "afr_sched": return "afr"
        default: return lowered
        }
    }

    private static func approximateMetresBetween(
        lat1: Double,
        lon1: Double,
        lat2: Double,
        lon2: Double
    ) -> Double {
        let earthRadius = 6_378_137.0
        let rLat1 = lat1 * .pi / 180
        let rLat2 = lat2 * .pi / 180
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(rLat1) * cos(rLat2) * sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return earthRadius * c
    }

    // MARK: - File materialization & extraction

    private func materializeURL(for entry: Entry, backend: RegionBackend) -> URL? {
        switch backend.storage {
        case .bundleDirectory(let root):
            let url = Self.appendRelativePath(entry.file, to: root)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil

        case .packedMapPack(let city, let binaryURL):
            return extractPackedClipIfNeeded(entry: entry, city: city, binaryURL: binaryURL)
        }
    }

    private func extractPackedClipIfNeeded(
        entry: Entry,
        city: OverseasMap,
        binaryURL: URL
    ) -> URL? {
        let expectedSize = entry.length ?? entry.sizeBytes
        guard expectedSize > 0, let offset = entry.offset, offset >= 0 else { return nil }

        let regionCacheDir = cacheDirectory.appendingPathComponent(city.packFolder, isDirectory: true)
        let targetURL = Self.appendRelativePath(entry.file, to: regionCacheDir)

        if Self.cachedFileMatches(at: targetURL, expectedBytes: expectedSize, sha256: entry.sha256) {
            return targetURL
        }

        lock.lock()
        defer { lock.unlock() }

        // Re-check inside lock in case a concurrent task already extracted it.
        if Self.cachedFileMatches(at: targetURL, expectedBytes: expectedSize, sha256: entry.sha256) {
            return targetURL
        }

        guard let binSize = Self.fileSize(at: binaryURL),
              offset + expectedSize <= binSize,
              let byteCount = Int(exactly: expectedSize)
        else {
            return nil
        }

        let parentDir = targetURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
            let handle = try FileHandle(forReadingFrom: binaryURL)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(offset))
            guard let slice = try handle.read(upToCount: byteCount), slice.count == byteCount else {
                return nil
            }
            // Decision 1827: an index and a binary of different packs would
            // name one station and play another; the system voice says it
            // instead, and nothing wrong is kept in the cache.
            guard Self.contentMatches(slice, sha256: entry.sha256) else { return nil }
            let stagingURL = parentDir.appendingPathComponent(".\(UUID().uuidString).tmp", isDirectory: false)
            do {
                try slice.write(to: stagingURL, options: .atomic)
                if FileManager.default.fileExists(atPath: targetURL.path) {
                    try? FileManager.default.removeItem(at: targetURL)
                }
                try FileManager.default.moveItem(at: stagingURL, to: targetURL)
            } catch {
                try? FileManager.default.removeItem(at: stagingURL)
                return nil
            }
            return targetURL
        } catch {
            return nil
        }
    }

    private static func appendRelativePath(_ relativePath: String, to base: URL) -> URL {
        let components = relativePath.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return base }
        var current = base
        for component in components.dropLast() {
            current = current.appendingPathComponent(component, isDirectory: true)
        }
        if let last = components.last {
            current = current.appendingPathComponent(last, isDirectory: false)
        }
        return current
    }

    private static func fileSize(at url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return nil
        }
        if let number = attributes[.size] as? NSNumber {
            return number.int64Value
        }
        if let signed = attributes[.size] as? Int64 {
            return signed
        }
        if let unsigned = attributes[.size] as? UInt64 {
            return Int64(exactly: unsigned)
        }
        return nil
    }

    /// Whether the clip kept at `url` is the one the index names.
    ///
    /// Decision 1827: by its content, not its size alone, since a clip
    /// recorded again can be as long as the one before. The hash is taken of
    /// the file itself, when its station is asked for: clips an earlier build
    /// kept are reused as they are, and nothing is read or extracted ahead.
    private static func cachedFileMatches(at url: URL, expectedBytes: Int64, sha256: String) -> Bool {
        guard fileSize(at: url) == expectedBytes, let data = try? Data(contentsOf: url) else { return false }
        return contentMatches(data, sha256: sha256)
    }

    /// Whether `data`'s SHA-256 is `sha256`, the index's hexadecimal digits.
    private static func contentMatches(_ data: Data, sha256: String) -> Bool {
        PrivateMapPack.hex(TaiwanOverlayCrypto.sha256([UInt8](data))) == sha256.lowercased()
    }
}
