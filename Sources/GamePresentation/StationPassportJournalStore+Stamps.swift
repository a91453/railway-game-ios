import Foundation

// Decision 2261: the passport's file as a screen opens it. The station stamps
// (decision 348) are brought in every time, so a player from before the
// district pages finds every station already served open.

extension StationPassportJournalStore {
    /// The file beside the station stamps'.
    public init(beside records: StationStampRecords) {
        self.init(file: records.file.deletingLastPathComponent().appendingPathComponent(Self.fileName))
    }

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
        public let payload: PassportJournalSavePayload
        public let notice: Notice?

        public init(payload: PassportJournalSavePayload, notice: Notice? = nil) {
            self.payload = payload
            self.notice = notice
        }
    }

    /// Reads the file, opens the pages of the stations `stamps` are of, and
    /// writes it when that adds something and it may be written.
    public func open(adding stamps: [StationStamp]) -> Opened {
        let held = load()
        let payload = DistrictStationPassportJournalEngine.recordService(held.payload, stamps: stamps.compactMap(PassportServiceStamp.init))
        switch held.status {
        case .newerVersion: return Opened(payload: payload, notice: .newerVersion)
        case .damagedInPlace, .unreadable: return Opened(payload: payload, notice: .unreadable)
        case .missing, .loaded, .damagedMovedAside: break
        }
        let notice: Notice? = held.status == .damagedMovedAside ? .startedAgain : nil
        guard payload != held.payload else { return Opened(payload: payload, notice: notice) }
        let saved = save(payload)
        return switch saved.status {
        case .written, .unchanged: Opened(payload: saved.payload, notice: notice)
        case .readOnly, .failed: Opened(payload: saved.payload, notice: .notSaved)
        }
    }

    /// The same away from the main thread, for a screen.
    @concurrent public static func open(beside records: StationStampRecords) async -> Opened {
        StationPassportJournalStore(beside: records).open(adding: records.stamps)
    }
}
