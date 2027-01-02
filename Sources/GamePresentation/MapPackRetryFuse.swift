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
///   the asset pack, and Settings shows the note ``notice(target:now:)`` names.
/// - F2 short-circuits immediately (0 refetches) whenever
///   ``MapPackRefusalObservation/isManifestServerMismatch`` holds. Decision
///   1828 (L3-02): deleting stays blocked, but the server is asked for its
///   newest version, deleting nothing, once per 24 hours or once per app
///   version (``claimMismatchRecheck(target:appVersion:now:)``), so a pack
///   mended on the server reaches the player.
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

        /// Decision 2613: a fetch of `target` that failed outright
        /// (Commerce -88404, a broken cache), whatever version was asked
        /// for: a stale manifest may name another one each time.
        public static func failedFetch(of target: String) -> Key {
            Key(target: target, version: 0, refusal: failedFetchTag)
        }

        fileprivate static let failedFetchTag = "fetchFailed"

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

    /// Decision 1828 (L3-02): when the server was last asked for a mended
    /// version of a target whose manifest does not match its files (or, before
    /// the first ask, when that was first seen), and by which app version.
    /// Kept past ``windowSeconds``, unlike ``Record``: it is what tells that
    /// the window has passed.
    public struct MismatchCheck: Equatable, Codable, Sendable {
        public let target: String
        public var checkedAt: TimeInterval
        public var appVersion: String

        public init(target: String, checkedAt: TimeInterval, appVersion: String) {
            self.target = target
            self.checkedAt = checkedAt
            self.appVersion = appVersion
        }
    }

    /// Decision 1828 (L3-08): what Settings says of a tripped fuse.
    public enum Notice: Equatable, Sendable {
        /// The download's manifest does not match this version of the game:
        /// only a new version of the pack or the game mends it
        /// (``MapPackRetryFuse/mismatchNote(in:)``).
        case versionMismatch
        /// Fetched whole as often as a day allows and still not usable: try
        /// again tomorrow (``MapPackCopyBudget/exhaustedNote(in:)``).
        case tryTomorrow
    }

    public private(set) var records: [Record]
    public private(set) var mismatchChecks: [MismatchCheck]

    public init(records: [Record] = [], mismatchChecks: [MismatchCheck] = []) {
        self.records = records
        self.mismatchChecks = mismatchChecks
    }

    private enum CodingKeys: String, CodingKey {
        case records
        case mismatchChecks
    }

    /// Reads what decision 1812's builds stored too: a mismatch they
    /// recorded counts as seen by another app version, so it is checked
    /// again at once.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let records = try container.decode([Record].self, forKey: .records)
        self.records = records
        if let checks = try container.decodeIfPresent([MismatchCheck].self, forKey: .mismatchChecks) {
            mismatchChecks = checks
        } else {
            var checks: [MismatchCheck] = []
            for record in records where record.manifestMismatch && !checks.contains(where: { $0.target == record.key.target }) {
                checks.append(MismatchCheck(target: record.key.target, checkedAt: record.firstRecordedAt, appVersion: ""))
            }
            mismatchChecks = checks
        }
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
        now: Date
    ) {
        prune(now: now)
        let nowRef = now.timeIntervalSinceReferenceDate
        if let index = records.firstIndex(where: { $0.key == key }) {
            switch kind {
            case .automatic: records[index].automaticCount += 1
            case .manual: records[index].manualCount += 1
            }
            records[index].lastRecordedAt = nowRef
        } else {
            records.append(Record(
                key: key,
                automaticCount: kind == .automatic ? 1 : 0,
                manualCount: kind == .manual ? 1 : 0,
                firstRecordedAt: nowRef,
                lastRecordedAt: nowRef
            ))
        }
    }

    /// Decision 2613: takes the one automatic (or manual) clean retry that
    /// ``evaluate(key:observation:kind:now:)`` allows for `key`, and records
    /// it before anything is removed, so one cut short counts too.
    public mutating func claimRefetch(key: Key, kind: Kind, now: Date) -> Decision {
        let decision = evaluate(key: key, kind: kind, now: now)
        if decision.allowsRefetch { recordRefetch(key: key, kind: kind, now: now) }
        return decision
    }

    /// Records an F2 manifest-vs-server mismatch so subsequent launches and
    /// manual taps stay short-circuited for ``windowSeconds``. The first one
    /// of a target starts its wait for a check of the server; later ones do
    /// not start it over.
    public mutating func recordManifestMismatch(key: Key, appVersion: String, now: Date) {
        startMismatchWait(target: key.target, appVersion: appVersion, now: now)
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

    /// Decision 1828 (L3-02): whether the server may be asked again for a
    /// mended version of `target`, deleting nothing: ``windowSeconds`` after
    /// the last ask (or after the mismatch was first seen), or at once in
    /// another version of the app. `false` for a target with no mismatch
    /// recorded.
    public func isMismatchRecheckDue(target: String, appVersion: String, now: Date) -> Bool {
        guard let check = mismatchChecks.first(where: { $0.target == target }) else { return false }
        if check.appVersion != appVersion { return true }
        let age = now.timeIntervalSinceReferenceDate - check.checkedAt
        return age < 0 || age >= Self.windowSeconds
    }

    /// Decision 1828 (L3-02): takes the one check of the server that
    /// ``isMismatchRecheckDue(target:appVersion:now:)`` allows; `true` when it
    /// was due, and the next one is ``windowSeconds`` away. A mismatch seen
    /// for the first time starts that wait instead.
    public mutating func claimMismatchRecheck(target: String, appVersion: String, now: Date) -> Bool {
        guard isMismatchRecheckDue(target: target, appVersion: appVersion, now: now) else {
            startMismatchWait(target: target, appVersion: appVersion, now: now)
            return false
        }
        mismatchChecks.removeAll { $0.target == target }
        startMismatchWait(target: target, appVersion: appVersion, now: now)
        return true
    }

    private mutating func startMismatchWait(target: String, appVersion: String, now: Date) {
        guard !mismatchChecks.contains(where: { $0.target == target }) else { return }
        mismatchChecks.append(MismatchCheck(target: target, checkedAt: now.timeIntervalSinceReferenceDate, appVersion: appVersion))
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

    /// Decision 1828 (L3-08): what Settings says under `target`'s row while
    /// the fuse holds, if anything: that it does not match this version of
    /// the game only when a manifest really does not match (F2, or the
    /// server's `pack.json` is still not the app's after
    /// ``maxManualRefetches``); any other pack fetched that often says to try
    /// tomorrow. Decision 2613: nothing for a fetch that failed outright: its
    /// own words say why, and Try Again still asks for it.
    public func notice(target: String, now: Date) -> Notice? {
        let nowRef = now.timeIntervalSinceReferenceDate
        let active = records.filter {
            $0.key.target == target && $0.key.refusal != Key.failedFetchTag && Self.isActive($0, at: nowRef)
        }
        if active.contains(where: \.manifestMismatch) { return .versionMismatch }
        let spent = active.filter { $0.manualCount >= Self.maxManualRefetches }
        if spent.isEmpty { return nil }
        let differs = Key.refusalTag(.differsFromBundled)
        return spent.contains { $0.key.refusal == differs } ? .versionMismatch : .tryTomorrow
    }

    /// Clears all fuse records for `target` (called after a successful take or
    /// player-initiated pack removal).
    public mutating func reset(target: String) {
        records.removeAll { $0.key.target == target }
        mismatchChecks.removeAll { $0.target == target }
    }

    /// Player-facing Settings note for ``Notice/versionMismatch``.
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
        if records.isEmpty, mismatchChecks.isEmpty {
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
