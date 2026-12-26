import Foundation

// Decision 1812 (MAPPACK-HOTRELOAD-DISKWRITE-FUSE, P0-B: F4 + F5):
// Caps daily disk writes performed by `MapPackDownloader.Copier` so a failing
// or stale asset pack can never push the app over iOS's ~1 GB/day MetricKit
// disk-write budget, and retains unused `MapPackCopies/` folders for 24 hours
// to avoid immediate full re-copies when `url(for:)` transiently fails again.

/// Decision 1812 (F4/F5): daily byte budget for `MapPackDownloader.Copier`.
///
/// - Per-pack daily cap: ``perPackMultiplier`` (2×) the pack's listed manifest
///   byte size (when known).
/// - App-wide daily cap: ``appWideDailyLimitBytes`` (800 MB; 450 MB before
///   decision 2266).
/// - Resets automatically whenever the UTC calendar day advances.
public struct MapPackCopyBudget: Equatable, Codable, Sendable {
    /// Per-pack daily multiplier over the pack's listed manifest bytes.
    public static let perPackMultiplier: Int64 = 2
    /// App-wide daily copy ceiling across all map packs (800 MB). Decision
    /// 2266: a release that renews every pack of the four overseas maps has
    /// some 600 MB to copy, which 450 MB cut off partway with nothing wrong.
    public static let appWideDailyLimitBytes: Int64 = 800_000_000
    /// Decision 1812 (F5): retention window before pruning unused
    /// `MapPackCopies/` folders after `url(for:)` succeeds (24 hours).
    public static let unusedCopyRetentionSeconds: TimeInterval = 86_400
    /// `UserDefaults` key storing the JSON-encoded daily copy ledger.
    public static let defaultsKey = "mapPacks.copyBudget.v1"

    /// UTC Gregorian calendar used for deterministic daily rollovers.
    public static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    /// `"YYYY-MM-DD"` key for the day the current counters belong to.
    public private(set) var dayKey: String
    /// Total bytes written across all packs during ``dayKey``.
    public private(set) var appWideBytes: Int64
    /// Bytes written per pack folder (`fukuoka`, `fukuoka-saga`, etc.) during ``dayKey``.
    public private(set) var bytesByPack: [String: Int64]

    public init(
        dayKey: String = "",
        appWideBytes: Int64 = 0,
        bytesByPack: [String: Int64] = [:]
    ) {
        self.dayKey = dayKey
        self.appWideBytes = appWideBytes
        self.bytesByPack = bytesByPack
    }

    /// Formats `date` into a `"YYYY-MM-DD"` calendar day key.
    public static func dayKey(for date: Date, calendar: Calendar = utcCalendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Daily byte cap for a single pack whose manifest lists `manifestBytes`.
    /// When `manifestBytes <= 0`, falls back to ``appWideDailyLimitBytes``.
    public static func perPackLimit(manifestBytes: Int64) -> Int64 {
        guard manifestBytes > 0 else { return appWideDailyLimitBytes }
        let (product, overflow) = manifestBytes.multipliedReportingOverflow(by: perPackMultiplier)
        return overflow ? appWideDailyLimitBytes : product
    }

    /// Resets daily counters whenever `now` falls on a different calendar day
    /// than ``dayKey``.
    public mutating func resetIfNewDay(now: Date, calendar: Calendar = utcCalendar) {
        let today = Self.dayKey(for: now, calendar: calendar)
        if dayKey != today {
            dayKey = today
            appWideBytes = 0
            bytesByPack = [:]
        }
    }

    /// Whether writing `bytes` for `pack` (whose manifest lists `manifestBytes`)
    /// stays within both the per-pack cap (`2 × manifestBytes`) and the
    /// app-wide daily cap (`800 MB`). Automatically resets on a new day.
    public mutating func canWrite(
        bytes: Int64,
        pack: String,
        manifestBytes: Int64,
        now: Date,
        calendar: Calendar = utcCalendar
    ) -> Bool {
        resetIfNewDay(now: now, calendar: calendar)
        guard bytes >= 0 else { return false }
        if bytes == 0 { return true }
        let (nextAppWide, appOverflow) = appWideBytes.addingReportingOverflow(bytes)
        if appOverflow || nextAppWide > Self.appWideDailyLimitBytes {
            return false
        }
        if manifestBytes > 0 {
            let currentPack = bytesByPack[pack] ?? 0
            let (nextPack, packOverflow) = currentPack.addingReportingOverflow(bytes)
            if packOverflow || nextPack > Self.perPackLimit(manifestBytes: manifestBytes) {
                return false
            }
        }
        return true
    }

    /// Records `bytes` written for `pack` during `now`'s day.
    public mutating func recordWrite(
        bytes: Int64,
        pack: String,
        now: Date,
        calendar: Calendar = utcCalendar
    ) {
        resetIfNewDay(now: now, calendar: calendar)
        guard bytes > 0 else { return }
        appWideBytes = appWideBytes.addingReportingOverflow(bytes).overflow
            ? Int64.max
            : appWideBytes + bytes
        let currentPack = bytesByPack[pack] ?? 0
        bytesByPack[pack] = currentPack.addingReportingOverflow(bytes).overflow
            ? Int64.max
            : currentPack + bytes
    }

    /// Bytes recorded so far today for `pack` (`0` if `now` is a new day).
    public func bytesWritten(for pack: String, now: Date, calendar: Calendar = utcCalendar) -> Int64 {
        guard dayKey == Self.dayKey(for: now, calendar: calendar) else { return 0 }
        return bytesByPack[pack] ?? 0
    }

    /// Whether `pack` has already reached either its per-pack daily cap or the
    /// app-wide daily cap as of `now`.
    public func isExhausted(
        pack: String,
        manifestBytes: Int64,
        now: Date,
        calendar: Calendar = utcCalendar
    ) -> Bool {
        guard dayKey == Self.dayKey(for: now, calendar: calendar) else { return false }
        if appWideBytes >= Self.appWideDailyLimitBytes { return true }
        if manifestBytes > 0, (bytesByPack[pack] ?? 0) >= Self.perPackLimit(manifestBytes: manifestBytes) {
            return true
        }
        return false
    }

    /// Decision 1812 (F5): whether an unused copy folder last touched at
    /// `modifiedAt` is old enough (≥ 24 hours) to be pruned.
    public static func shouldPruneUnusedCopy(modifiedAt: Date?, now: Date) -> Bool {
        guard let modifiedAt else { return true }
        return now.timeIntervalSince(modifiedAt) >= unusedCopyRetentionSeconds
    }

    // MARK: - Decision 1828 (L3-01, L3-06): replacing copies safely

    /// Decision 1828 (L3-06): what to do with a copy the app already holds.
    public enum HeldCopy: Equatable, Sendable {
        /// Read it as it is.
        case reuse
        /// Same size, but copied from another version of the pack (or it is
        /// not known from which): a file laid out on a fixed grid keeps its
        /// size when its contents change, so its bytes are compared once.
        case compareContents
        /// Copy the file afresh.
        case replace
    }

    /// Decision 1828 (L3-06): whether a held copy of `heldBytes`, made from
    /// version `heldVersion` of its pack, stands for the system's file of
    /// `sourceBytes` in version `currentVersion`. Where the system does not
    /// say its version, the size decides, as before.
    public static func heldCopy(
        heldBytes: Int64?, sourceBytes: Int64?, heldVersion: Int?, currentVersion: Int?
    ) -> HeldCopy {
        guard let heldBytes, let sourceBytes, sourceBytes > 0, heldBytes == sourceBytes else { return .replace }
        guard let currentVersion, heldVersion != currentVersion else { return .reuse }
        return .compareContents
    }

    /// Decision 1828 (L3-06): whether `writtenBytes` are the whole of a source
    /// of `sourceBytes` (`nil`: the system did not say its size).
    public static func isWholeCopy(writtenBytes: Int64, sourceBytes: Int64?) -> Bool {
        guard let sourceBytes else { return true }
        return writtenBytes == sourceBytes
    }

    /// Decision 1828 (L3-01): what replacing the held copy of `name` commits
    /// to: its own `bytes`, and those of every other file of its pack folder
    /// that is not held at its `listed` size, so an update that does not fit
    /// into today's budget is not begun and left half old, half new.
    public static func bytesToUpdate(
        _ name: String, bytes: Int64, listed: [String: Int64], heldBytes: (String) -> Int64?
    ) -> Int64 {
        func folder(_ name: String) -> Substring { name.contains("/") ? name.prefix(while: { $0 != "/" }) : "" }
        let own = folder(name)
        return listed.reduce(bytes) { sum, file in
            guard file.key != name, folder(file.key) == own, heldBytes(file.key) != file.value else { return sum }
            return sum + file.value
        }
    }

    /// Decision 1828 (L3-06): the name a file is copied under until it is
    /// whole. `run` is this launch's own.
    public static func stagingName(run: String) -> String {
        "staging-\(run)-\(UUID().uuidString)"
    }

    /// Decision 1828 (L3-06): those of `names` that an earlier launch left
    /// behind (stopped while it copied), to be removed; not `run`'s own,
    /// which may still be written.
    public static func leftoverStagings(among names: [String], run: String) -> [String] {
        names.filter { $0.hasPrefix("staging-") && !$0.hasPrefix("staging-\(run)-") }
    }

    /// Decision 2266: player-facing Settings note when today's copy budget
    /// (either cap) holds no more: nothing is wrong with the pack.
    public static func dailyCopyLimitNote(in language: DisplayLanguage) -> String {
        language.text(
            "Daily map copy limit reached. Remaining updates will resume tomorrow.",
            "今日地圖複製額度已達上限，剩餘更新請明天再試。"
        )
    }

    /// Decision 1828 (L3-08): player-facing Settings note when a pack was
    /// fetched whole as often as a day allows and still cannot be used
    /// (``MapPackRetryFuse/Notice/tryTomorrow``). Decision 2266: not for the
    /// copy budget, which has ``dailyCopyLimitNote(in:)``.
    public static func exhaustedNote(in language: DisplayLanguage) -> String {
        language.text(
            "Too many map retries today. Copy paused until tomorrow.",
            "今天已重試多次，暫停複製地圖資料。請明天再試。"
        )
    }

    /// Loads the persisted daily copy ledger from `defaults`.
    public static func load(from defaults: UserDefaults = .standard) -> MapPackCopyBudget {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(MapPackCopyBudget.self, from: data)
        else { return MapPackCopyBudget() }
        return decoded
    }

    /// Persists the daily copy ledger to `defaults`.
    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
