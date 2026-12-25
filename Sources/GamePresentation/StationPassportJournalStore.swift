import Foundation

// Decision 2087: the passport's file, `station-passport-journal.data`, a small
// JSON file beside the saves and no part of one. It is kept as the station
// stamps are (``StationStampRecords``, decision 348): what the file holds is
// read again and added to before a write, a file of a newer version is never
// written over, and a damaged one is moved aside first. Every call says what
// it did, so a screen can tell the player when nothing is being kept.

public struct StationPassportJournalStore: Sendable {
    public static let fileName = "station-passport-journal.data"

    public let file: URL

    public init(file: URL) {
        self.file = file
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
        public let payload: PassportJournalSavePayload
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
        /// The file had all of it already.
        case unchanged
        /// Nothing was written, for the reason ``load()`` gives.
        case readOnly(LoadStatus)
        /// The file could not be written; the one there is as it was.
        case failed
    }

    public struct SaveResult: Hashable, Sendable {
        /// What was asked for and what the file held, merged. Keep this one.
        public let payload: PassportJournalSavePayload
        public let status: SaveStatus
    }

    private struct Header: Decodable {
        let schemaVersion: Int64
    }

    /// Reads the file. Only a damaged one is touched.
    public func load() -> LoadResult {
        let empty = PassportJournalSavePayload()
        let manager = FileManager.default
        guard manager.fileExists(atPath: file.path) else { return LoadResult(payload: empty, status: .missing) }
        guard let data = try? Data(contentsOf: file) else { return LoadResult(payload: empty, status: .unreadable) }
        let decoder = JSONDecoder()
        // The version first: a newer file need not read as this one's.
        if let version = (try? decoder.decode(Header.self, from: data))?.schemaVersion, version >= 1 {
            if version > DistrictStationPassportJournalSpec.currentSchemaVersion {
                return LoadResult(payload: empty, status: .newerVersion(version))
            }
            if let payload = try? decoder.decode(PassportJournalSavePayload.self, from: data) {
                return LoadResult(payload: payload, status: .loaded)
            }
        }
        try? manager.removeItem(at: damagedFile)
        let moved = (try? manager.moveItem(at: file, to: damagedFile)) != nil
        return LoadResult(payload: empty, status: moved ? .damagedMovedAside : .damagedInPlace)
    }

    /// Adds `payload` to what the file holds now, and writes it whole or not
    /// at all.
    public func save(_ payload: PassportJournalSavePayload) -> SaveResult {
        let held = load()
        guard !held.isReadOnly else { return SaveResult(payload: payload, status: .readOnly(held.status)) }
        // A payload of a newer version is not this build's to write.
        guard payload.schemaVersion <= DistrictStationPassportJournalSpec.currentSchemaVersion else {
            return SaveResult(payload: payload, status: .readOnly(.newerVersion(payload.schemaVersion)))
        }
        let merged = DistrictStationPassportJournalEngine.merge(lhs: held.payload, rhs: payload)
        if held.status == .loaded, merged == held.payload { return SaveResult(payload: merged, status: .unchanged) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(merged).write(to: file, options: .atomic)
            return SaveResult(payload: merged, status: .written)
        } catch {
            return SaveResult(payload: merged, status: .failed)
        }
    }
}

extension PassportServiceStamp {
    /// A stamp of decision 348 in the region its railway is in; `nil` where
    /// its date is no time at all.
    public init?(_ stamp: StationStamp) {
        guard let earned = Int64(exactly: stamp.earned.timeIntervalSince1970.rounded(.down)) else { return nil }
        let region: PassportRegionCode = switch OverseasMap.map(ofSystem: stamp.system, station: stamp.chinese) {
        case nil: .taiwan
        case .hongKong: .hongKong
        case .fukuoka: .kyushu
        case .kansai: .kansai
        case .rovaniemi: .rovaniemi
        case .tokyo: .tokyo
        }
        self.init(region: region, stationKey: stamp.key, earnedAtEpochSec: earned)
    }
}
