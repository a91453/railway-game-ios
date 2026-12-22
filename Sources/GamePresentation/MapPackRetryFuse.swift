import Foundation

// Decision 1812 (MAPPACK-HOTRELOAD-DISKWRITE-FUSE, P0-A: F1 + F2):
// Prevents repeated delete-and-redownload disk-write loops when a downloaded
// asset pack keeps failing verification for the exact same reason and version
// (e.g. a server/manifest byte-size mismatch or persistently broken pack).
// Pure value types live in GamePresentation so Linux unit tests can verify
// every fuse transition without Background Assets.

/// Decision 1812 (F1/F2): structured details captured when
/// ``MapPackDownloads/use(_:locators:expected:removedParts:)`` or
/// ``MapPackDownloads/usePart(_:locators:expected:)`` refuses a download.
public struct MapPackRefusalObservation: Equatable, Sendable {
    public let refusal: MapPackDownloads.Refusal
    /// Whether the downloaded `pack.json` matched the app's bundled manifest
    /// byte for byte.
    public let manifestMatchedBundled: Bool
    /// The offending file name (for `.incomplete` or `.damaged`), if any.
    public let fileName: String?
    /// The byte size listed for ``fileName`` in `pack.json`, if known.
    public let listedBytes: Int64?
    /// The first non-zero byte size actually observed on disk for ``fileName``,
    /// if the file was present with a differing size.
    public let actualBytes: Int64?

    public init(
        refusal: MapPackDownloads.Refusal,
        manifestMatchedBundled: Bool,
        fileName: String? = nil,
        listedBytes: Int64? = nil,
        actualBytes: Int64? = nil
    ) {
        self.refusal = refusal
        self.manifestMatchedBundled = manifestMatchedBundled
        self.fileName = fileName
        self.listedBytes = listedBytes
        self.actualBytes = actualBytes
    }

    /// Decision 1812 (F2): whether the downloaded pack's `pack.json` matches
    /// the app's bundled manifest byte for byte while a listed file is present
    /// and non-empty on disk with a different byte size. Deleting and
    /// redownloading the same pack version cannot repair a server/manifest
    /// mismatch, so the downloader short-circuits with zero refetches.
    public var isManifestServerMismatch: Bool {
        guard case .incomplete = refusal else { return false }
        guard manifestMatchedBundled else { return false }
        guard let listedBytes, let actualBytes, actualBytes > 0, actualBytes != listedBytes else {
            return false
        }
        return true
    }
}

/// Decision 1812 (F1/F2): per-target 24-hour retry fuse keyed by
/// `(target, version, refusal, listedBytes, actualBytes)`.
///
/// - Automatic clean-retries are capped at ``maxAutomaticCleanRetries`` (1) per
///   key per 24 hours; once reached, subsequent launches skip auto-fetching the
///   same broken version until either 24 hours elapse or the pack version changes.
/// - Manual full refetches (player tapping Download Again / Update) are capped
///   at ``maxManualRefetches`` (2) per key per 24 hours; once reached, tapping
///   the button only re-runs `take()` without deleting copies or redownloading
///   the asset pack, and Settings shows ``mismatchNote(in:)``.
/// - F2 short-circuits immediately (0 refetches) whenever
///   ``MapPackRefusalObservation/isManifestServerMismatch`` holds.
public struct MapPackRetryFuse: Equatable, Codable, Sendable {
    /// Duration before a fuse record expires and retries open again (24 hours).
    public static let windowSeconds: TimeInterval = 86_400
    /// Maximum automatic clean-retries allowed per key within ``windowSeconds``.
    public static let maxAutomaticCleanRetries = 1
    /// Maximum manual full refetches allowed per key within ``windowSeconds``.
    public static let maxManualRefetches = 2
    /// `UserDefaults` key storing the JSON-encoded fuse state.
    public static let defaultsKey = "mapPacks.retryFuse.v1"

    /// Unique fingerprint of one failure mode for one asset pack version.
    public struct Key: Hashable, Codable, Sendable {
        public let target: String
        public let version: Int
        public let refusal: String
        public let listedBytes: Int64?
        public let actualBytes: Int64?

        public init(
            target: String,
            version: Int,
            refusal: String,
            listedBytes: Int64? = nil,
            actualBytes: Int64? = nil
        ) {
            self.target = target
            self.version = version
            self.refusal = refusal
            self.listedBytes = listedBytes
            self.actualBytes = actualBytes
        }

        public init(
            target: String,
            version: Int,
            refusal: MapPackDownloads.Refusal,
            listedBytes: Int64? = nil,
            actualBytes: Int64? = nil
        ) {
            self.init(
                target: target,
                version: version,
                refusal: Self.refusalTag(refusal),
                listedBytes: listedBytes,
                actualBytes: actualBytes
            )
        }

        public init(target: String, version: Int, observation: MapPackRefusalObservation) {
            self.init(
                target: target,
                version: version,
                refusal: observation.refusal,
                listedBytes: observation.listedBytes,
                actualBytes: observation.actualBytes
            )
        }

        /// Canonical stable string tag for `refusal`.
        public static func refusalTag(_ refusal: MapPackDownloads.Refusal) -> String {
            switch refusal {
            case .noManifest: "noManifest"
            case let .otherCity(id): "otherCity:\(id)"
            case let .incomplete(name): "incomplete:\(name)"
            case .differsFromBundled: "differsFromBundled"
            case let .damaged(name): "damaged:\(name)"
            }
        }
    }

    /// Whether a refetch is triggered automatically or by a manual player tap.
    public enum Kind: Equatable, Sendable {
        case automatic
        case manual
    }

    /// Outcome of evaluating whether a refetch may proceed.
    public enum Decision: Equatable, Sendable {
        case allow
        case blockManifestMismatch
        case blockAutomaticLimitReached
        case blockManualLimitReached

        public var allowsRefetch: Bool {
            self == .allow
        }

        public var logTag: String {
            switch self {
            case .allow: "allow"
            case .blockManifestMismatch: "manifest-server-mismatch"
            case .blockAutomaticLimitReached: "auto-limit-24h"
            case .blockManualLimitReached: "manual-limit-24h"
            }
        }
    }

    /// Persisted retry counters for one ``Key`` inside the current 24-hour window.
    public struct Record: Equatable, Codable, Sendable {
        public let key: Key
        public var automaticCount: Int
        public var manualCount: Int
        public var firstRecordedAt: TimeInterval
        public var lastRecordedAt: TimeInterval
        public var manifestMismatch: Bool

        public init(
            key: Key,
            automaticCount: Int = 0,
            manualCount: Int = 0,
            firstRecordedAt: TimeInterval,
            lastRecordedAt: TimeInterval,
            manifestMismatch: Bool = false
        ) {
            self.key = key
            self.automaticCount = automaticCount
            self.manualCount = manualCount
            self.firstRecordedAt = firstRecordedAt
            self.lastRecordedAt = lastRecordedAt
            self.manifestMismatch = manifestMismatch
        }
    }

    public private(set) var records: [Record]

    public init(records: [Record] = []) {
        self.records = records
    }

    /// Removes records older than ``windowSeconds`` relative to `now`.
    public mutating func prune(now: Date) {
        let nowRef = now.timeIntervalSinceReferenceDate
        records.removeAll { record in
            !Self.isActive(record, at: nowRef)
        }
    }

    /// Evaluates whether `kind` refetch is allowed for `key` at `now`.
    public func evaluate(
        key: Key,
        observation: MapPackRefusalObservation? = nil,
        kind: Kind,
        now: Date
    ) -> Decision {
        if let observation, observation.isManifestServerMismatch {
            return .blockManifestMismatch
        }
        let nowRef = now.timeIntervalSinceReferenceDate
        guard let record = records.first(where: { $0.key == key && Self.isActive($0, at: nowRef) }) else {
            return .allow
        }
        if record.manifestMismatch {
            return .blockManifestMismatch
        }
        switch kind {
        case .automatic:
            return record.automaticCount >= Self.maxAutomaticCleanRetries ? .blockAutomaticLimitReached : .allow
        case .manual:
            return record.manualCount >= Self.maxManualRefetches ? .blockManualLimitReached : .allow
        }
    }

    /// Records one completed refetch attempt that still ended in refusal for `key`.
    public mutating func recordRefetch(
        key: Key,
        kind: Kind,
        manifestMismatch: Bool = false,
        now: Date
    ) {
        prune(now: now)
        let nowRef = now.timeIntervalSinceReferenceDate
        if let index = records.firstIndex(where: { $0.key == key }) {
            switch kind {
            case .automatic: records[index].automaticCount += 1
            case .manual: records[index].manualCount += 1
            }
            if manifestMismatch { records[index].manifestMismatch = true }
            records[index].lastRecordedAt = nowRef
        } else {
            records.append(Record(
                key: key,
                automaticCount: kind == .automatic ? 1 : 0,
                manualCount: kind == .manual ? 1 : 0,
                firstRecordedAt: nowRef,
                lastRecordedAt: nowRef,
                manifestMismatch: manifestMismatch
            ))
        }
    }

    /// Records an F2 manifest-vs-server mismatch so subsequent launches and
    /// manual taps stay short-circuited for ``windowSeconds``.
    public mutating func recordManifestMismatch(key: Key, now: Date) {
        prune(now: now)
        let nowRef = now.timeIntervalSinceReferenceDate
        if let index = records.firstIndex(where: { $0.key == key }) {
            records[index].manifestMismatch = true
            records[index].lastRecordedAt = nowRef
        } else {
            records.append(Record(
                key: key,
                automaticCount: 0,
                manualCount: 0,
                firstRecordedAt: nowRef,
                lastRecordedAt: nowRef,
                manifestMismatch: true
            ))
        }
    }

    /// Whether app launch (`MapPackDownloader.start()`) should skip automatic
    /// `keepFetching` for `target` because the same broken pack version already
    /// tripped the automatic fuse or hit an F2 manifest mismatch within 24 hours.
    /// When `version` is non-nil (e.g. from `localVersion`), a newer pack
    /// version will not match the older record and will automatically fetch.
    public func shouldSkipAutoFetchAtLaunch(
        target: String,
        version: Int?,
        refusal: MapPackDownloads.Refusal,
        listedBytes: Int64?,
        actualBytes: Int64?,
        now: Date
    ) -> Bool {
        let tag = Key.refusalTag(refusal)
        let nowRef = now.timeIntervalSinceReferenceDate
        return records.contains { record in
            guard Self.isActive(record, at: nowRef) else { return false }
            guard record.key.target == target,
                  record.key.refusal == tag,
                  record.key.listedBytes == listedBytes,
                  record.key.actualBytes == actualBytes
            else { return false }
            if let version, record.key.version != version {
                return false
            }
            return record.manifestMismatch || record.automaticCount >= Self.maxAutomaticCleanRetries
        }
    }

    /// Whether Settings should display ``mismatchNote(in:)`` under `target`'s
    /// row (either F2 manifest mismatch tripped or manual refetch limit was
    /// reached within ``windowSeconds``).
    public func isTrippedForDisplay(target: String, now: Date) -> Bool {
        let nowRef = now.timeIntervalSinceReferenceDate
        return records.contains { record in
            guard record.key.target == target, Self.isActive(record, at: nowRef) else { return false }
            return record.manifestMismatch || record.manualCount >= Self.maxManualRefetches
        }
    }

    /// Clears all fuse records for `target` (called after a successful take or
    /// player-initiated pack removal).
    public mutating func reset(target: String) {
        records.removeAll { $0.key.target == target }
    }

    /// Player-facing Settings note when the retry fuse blocks further refetches
    /// for a map pack whose downloaded data does not match the current game version.
    public static func mismatchNote(in language: DisplayLanguage) -> String {
        language.text(
            "This map's download doesn't match this version of the game, so downloading it again won't fix it. Try again after the next game update.",
            "這張地圖的下載資料和目前的遊戲版本對不上，重新下載也修不好。請等遊戲更新後再試。"
        )
    }

    /// Loads persisted fuse state from `defaults`, returning an empty fuse when
    /// absent or unreadable.
    public static func load(from defaults: UserDefaults = .standard) -> MapPackRetryFuse {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(MapPackRetryFuse.self, from: data)
        else { return MapPackRetryFuse() }
        return decoded
    }

    /// Persists the fuse state to `defaults`.
    public func save(to defaults: UserDefaults = .standard) {
        if records.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
            return
        }
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    private static func isActive(_ record: Record, at nowRef: TimeInterval) -> Bool {
        let age = nowRef - record.firstRecordedAt
        return age >= 0 && age < windowSeconds
    }
}
