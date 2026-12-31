import Foundation

// Decision 2322: the railway passport's file, `rail-passport.data`, a small
// JSON file beside the saves and no part of one. It is kept as the district
// pages are (``StationPassportJournalStore``, decision 2087): what the file
// holds is read again and added to before a write, a file of a newer version
// is never written over, and a damaged one is moved aside first. Every call
// says what it did.

public struct RailPassportStore: Sendable {
    public static let fileName = "rail-passport.data"
    /// Raised when a file can no longer be read as this version's.
    public static let currentSchemaVersion: Int64 = 1

    public let file: URL

    public init(file: URL) {
        self.file = file
    }

    /// The file beside the station stamps'.
    public init(beside records: StationStampRecords) {
        self.init(file: records.file.deletingLastPathComponent().appendingPathComponent(Self.fileName))
    }

    /// Where a damaged file is moved: one, the latest.
    public var damagedFile: URL { file.appendingPathExtension("damaged") }

    public enum LoadStatus: Hashable, Sendable {
        /// There is no file yet.
        case missing
        case loaded
        /// Written by a newer version, whose number this is. Read only: it
        /// is left as it is, and ``save(_:)`` writes nothing.
        case newerVersion(Int64)
        /// It was damaged and is now at ``damagedFile``.
        case damagedMovedAside
        /// It was damaged and could not be moved. Read only.
        case damagedInPlace
        /// It is there and cannot be opened now, as on a locked device.
        /// Read only.
        case unreadable
    }

    public struct LoadResult: Hashable, Sendable {
        /// Empty unless `status` is `loaded`.
        public let progress: RailPassportProgress
        public let status: LoadStatus

        /// Whether ``save(_:)`` leaves the file alone.
        public var isReadOnly: Bool {
            switch status {
            case .missing, .loaded, .damagedMovedAside: false
            case .newerVersion, .damagedInPlace, .unreadable: true
            }
        }
    }

    public enum SaveStatus: Hashable, Sendable {
        case written
        /// The file held it all already.
        case unchanged
        /// Nothing was written, for the reason ``load()`` gives.
        case readOnly(LoadStatus)
        /// The file could not be written; the one there is as it was.
        case failed
    }

    public struct SaveResult: Hashable, Sendable {
        /// What was asked for and what the file held, merged. Keep this one.
        public let progress: RailPassportProgress
        public let status: SaveStatus
        /// What the file had not held, in the order to celebrate it; none
        /// where nothing can be kept, or it would be told again every time.
        public let events: [RailPassportEvent]
    }

    /// A page being opened, away from the main thread, and a postcard kept
    /// meanwhile each read the file, add to it and write it: one after the
    /// other, or the later would write over the earlier's.
    private static let turn = NSLock()

    private struct Header: Decodable {
        let schemaVersion: Int64
    }

    private struct Stored: Codable {
        var schemaVersion: Int64
        var progress: RailPassportProgress
    }

    /// Reads the file. Only a damaged one is touched.
    public func load() -> LoadResult {
        Self.turn.withLock { read() }
    }

    private func read() -> LoadResult {
        let empty = RailPassportProgress()
        let manager = FileManager.default
        guard manager.fileExists(atPath: file.path) else { return LoadResult(progress: empty, status: .missing) }
        guard let data = try? Data(contentsOf: file) else { return LoadResult(progress: empty, status: .unreadable) }
        let decoder = JSONDecoder()
        // The version first: a newer file need not read as this one's.
        if let version = (try? decoder.decode(Header.self, from: data))?.schemaVersion, version >= 1 {
            if version > Self.currentSchemaVersion { return LoadResult(progress: empty, status: .newerVersion(version)) }
            if let stored = try? decoder.decode(Stored.self, from: data) { return LoadResult(progress: stored.progress, status: .loaded) }
        }
        try? manager.removeItem(at: damagedFile)
        let moved = (try? manager.moveItem(at: file, to: damagedFile)) != nil
        return LoadResult(progress: empty, status: moved ? .damagedMovedAside : .damagedInPlace)
    }

    /// Adds `progress` to what the file holds now, and writes it whole or
    /// not at all.
    public func save(_ progress: RailPassportProgress) -> SaveResult {
        Self.turn.withLock { write(progress) }
    }

    private func write(_ progress: RailPassportProgress) -> SaveResult {
        let held = read()
        let merged = held.progress.merging(progress)
        guard !held.isReadOnly else { return SaveResult(progress: merged, status: .readOnly(held.status), events: []) }
        if merged == held.progress { return SaveResult(progress: merged, status: .unchanged, events: []) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(Stored(schemaVersion: Self.currentSchemaVersion, progress: merged)).write(to: file, options: .atomic)
            return SaveResult(progress: merged, status: .written, events: RailPassportEngine.events(from: held.progress, to: merged))
        } catch {
            return SaveResult(progress: merged, status: .failed, events: [])
        }
    }

    // MARK: - For a screen

    /// Something the player should know about the file.
    public enum Notice: Hashable, Sendable, CaseIterable {
        /// A newer version of the game wrote it; it is left as it is.
        case newerVersion
        /// It cannot be read now, and is left as it is.
        case unreadable
        /// It was damaged and is moved aside; a new one is begun.
        case startedAgain
        /// What is shown could not be written.
        case notSaved
    }

    public struct Opened: Hashable, Sendable {
        /// What the file holds and the stamps, whether or not it was written.
        public let progress: RailPassportProgress
        public let notice: Notice?

        public init(progress: RailPassportProgress, notice: Notice? = nil) {
            self.progress = progress
            self.notice = notice
        }
    }

    /// Reads the file and brings in the stations `earlier` counts
    /// (``RailPassportStationMapper/progress(of:railways:)``), so a player
    /// from before the railway passport finds the cities they already served.
    public func open(adding earlier: RailPassportProgress = RailPassportProgress()) -> Opened {
        let held = load()
        let progress = held.progress.merging(earlier)
        switch held.status {
        case .newerVersion: return Opened(progress: progress, notice: .newerVersion)
        case .damagedInPlace, .unreadable: return Opened(progress: progress, notice: .unreadable)
        case .missing, .loaded, .damagedMovedAside: break
        }
        let notice: Notice? = held.status == .damagedMovedAside ? .startedAgain : nil
        guard progress != held.progress else { return Opened(progress: progress, notice: notice) }
        let saved = save(progress)
        return switch saved.status {
        case .written, .unchanged: Opened(progress: saved.progress, notice: notice)
        case .readOnly, .failed: Opened(progress: saved.progress, notice: .notSaved)
        }
    }

    /// The same away from the main thread, for a screen; without `railways`
    /// (still being read) the file alone.
    @concurrent public static func open(beside records: StationStampRecords, railways: RealRailways?) async -> Opened {
        let earlier = railways.map { RailPassportStationMapper.progress(of: records.stamps, railways: $0) }
        return RailPassportStore(beside: records).open(adding: earlier ?? RailPassportProgress())
    }
}

extension RailPassportProgress {
    /// What either holds. The order does not matter, nor does doing it again.
    public func merging(_ other: RailPassportProgress) -> RailPassportProgress {
        RailPassportProgress(stations: stations.merging(other.stations) { $0.union($1) }, postcards: postcards.union(other.postcards))
    }

    /// Whether it holds all that `other` does.
    public func holds(_ other: RailPassportProgress) -> Bool { merging(other) == self }
}
