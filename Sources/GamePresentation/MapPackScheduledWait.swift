import Foundation

/// Decision 1597 (REVIEW-L55 P2-3): how long the app waits for the
/// download of an asset pack the system already has scheduled
/// (``MapPackErrorClassifier/isAlreadyScheduled(_:)``, decision 1451), kept
/// apart from Background Assets so Linux tests can check it.
///
/// On iOS 26.4 on the app waited only while the pack's local status said
/// `downloading`. A download the system had scheduled but not yet begun
/// said no such thing, so the wait ended at once and the pack on the
/// device, an earlier version, was taken as the newest. The system's
/// status has no case of its own for a scheduled download, so the wait
/// also goes on while the pack is not on the device or is older than the
/// version asked for (until the caller's stall watch, decision 1288,
/// gives up on it), and while it cannot tell, for ``graceSeconds`` from its
/// start or from the end of the download it saw. After the wait,
/// ``isStillEarlier(latest:behind:)`` keeps an earlier version from
/// counting as the newest.
public struct MapPackScheduledWait: Equatable, Sendable {
    /// How often the pack's status is read.
    public static let pollSeconds: TimeInterval = 2
    /// How long a status that says nothing either way is waited through:
    /// for the scheduled download to begin, or for the one that ended to
    /// be installed.
    public static let graceSeconds: TimeInterval = 20

    /// One reading of the pack's status on the device.
    public struct Reading: Equatable, Sendable {
        /// The system says it is downloading.
        public var downloading: Bool
        /// Whether the pack on the device falls short of what was asked
        /// for (not on the device, or, asked for its newest, older than
        /// it); `nil` when the system's status does not say.
        public var behind: Bool?

        public init(downloading: Bool, behind: Bool?) {
            self.downloading = downloading
            self.behind = behind
        }

        /// The reading of the system's status: `downloading`; the pack not
        /// `onDevice`; `latest` asked for; the pack's version on the
        /// device older than the one asked for (`versionBehind`, `nil`
        /// where the system cannot say); and its status saying a newer
        /// version waits (`updatePending`: out of date, or an update
        /// available).
        public static func of(downloading: Bool, onDevice: Bool, latest: Bool, versionBehind: Bool?, updatePending: Bool) -> Reading {
            let behind: Bool? = if !onDevice {
                true
            } else if !latest {
                false
            } else if let versionBehind {
                versionBehind
            } else {
                updatePending ? true : nil
            }
            return Reading(downloading: downloading, behind: behind)
        }
    }

    /// What to do after a reading.
    public enum Step: Equatable, Sendable {
        /// Read again after ``pollSeconds``.
        case wait
        /// The wait is over: what is on the device is asked for and checked.
        case over
    }

    /// When the wait began, or when the download seen last stopped.
    public private(set) var since: TimeInterval
    /// Whether a download of the pack was seen during the wait.
    public private(set) var sawDownload = false

    public init(startedAt time: TimeInterval) {
        since = time
    }

    /// The step after `reading`, read at `now` (seconds on the clock
    /// `startedAt` was on).
    public mutating func step(_ reading: Reading, now: TimeInterval) -> Step {
        if reading.downloading {
            sawDownload = true
            since = max(since, now)
            return .wait
        }
        switch reading.behind {
        case false?:
            return .over
        case true? where !sawDownload:
            // Scheduled and not begun: the stall watch gives up on it.
            return .wait
        default:
            return now - since < Self.graceSeconds ? .wait : .over
        }
    }

    /// Whether the pack on the device after the wait is still not the
    /// one asked for: asked for its `latest` and `behind` it. Such a pack
    /// is not taken as updated (its update is asked for again later).
    public static func isStillEarlier(latest: Bool, behind: Bool?) -> Bool {
        latest && behind == true
    }
}

/// Decision 1597: the pack on the device after the system's scheduled
/// download is still earlier than the version asked for.
public struct MapPackStillEarlier: Error, Equatable, Sendable, CustomStringConvertible {
    /// The version asked for.
    public let wanted: Int
    /// The version on the device, where the system says.
    public let local: Int?

    public init(wanted: Int, local: Int?) {
        self.wanted = wanted
        self.local = local
    }

    public var description: String {
        let text = "scheduled download ended still earlier than v\(wanted)"
        guard let local else { return text }
        return text + " (on device v\(local))"
    }
}
