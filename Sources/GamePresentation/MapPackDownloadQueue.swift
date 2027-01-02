import Foundation

// Decision 1288 (MAPPACK-DOWNLOADER-513-GUARD): the rules the app's map pack
// downloader follows, kept here apart from Background Assets so Linux tests
// can check them.
//
// 0.6.0 (167) on an iPhone updated from (166) over TestFlight (iOS 27.3,
// DEBUG-167 §4.1): the system could not write the app's new `Manifest.json`
// (NSCocoaErrorDomain 513), so the six new Kansai packs stood at 1% for
// ever and the Japan base pack's update answered Commerce -88404. Asked all
// at once, the six packs also opened six extraction pipelines in the
// system's daemon. So: one pack is asked of the system at a time
// (``MapPackDownloadQueue``); a download that does not move from its first
// percent for a minute stops and says so (``MapPackStallWatch``); an error
// summary starts with its domain and code (``MapPackErrorText``); and the
// signs of the system's broken cache (``MapPackTrouble``) tell the player
// that deleting and reinstalling the app mends it, as restarting does not.

/// Decision 1288: the downloads waiting for their turn to be asked of the
/// system, one running at a time, the rest first come, first served.
public struct MapPackDownloadQueue<Key: Hashable & Sendable>: Sendable {
    /// The one being asked of the system now.
    public private(set) var running: Key?
    /// Those waiting, in the order they asked.
    public private(set) var waiting: [Key] = []

    public init() {}

    /// Asks for the turn for `key`: `true` when it runs now (nothing else
    /// does); otherwise it waits behind the others (once, however often it
    /// asks).
    public mutating func ask(_ key: Key) -> Bool {
        if running == nil {
            running = key
            return true
        }
        if running != key, !waiting.contains(key) { waiting.append(key) }
        return false
    }

    /// Takes `key` out of the waiting line (the player cancelled it, or
    /// removed its map). Whether it was waiting.
    @discardableResult
    public mutating func cancel(_ key: Key) -> Bool {
        guard let index = waiting.firstIndex(of: key) else { return false }
        waiting.remove(at: index)
        return true
    }

    /// `key`'s turn is over: the next one waiting runs, and is returned.
    /// Nothing changes when `key` was not the one running.
    public mutating func finish(_ key: Key) -> Key? {
        guard running == key else { return nil }
        running = waiting.isEmpty ? nil : waiting.removeFirst()
        return running
    }

    /// Whether `key` waits for its turn.
    public func isWaiting(_ key: Key) -> Bool {
        waiting.contains(key)
    }

    /// How many wait before `key` (0: next), `nil` when it does not wait.
    public func position(of key: Key) -> Int? {
        waiting.firstIndex(of: key)
    }
}

/// Decision 1288: whether a download has stopped at its first percent.
/// Fed with the system's progress and status changes of one asset pack; a
/// download whose progress has not moved for ``seconds`` while at most
/// ``lowWater`` of it has come is stalled (on 167 they stood at 1.5% for
/// hours). Times are seconds on any one clock.
public struct MapPackStallWatch: Equatable, Sendable {
    /// How long a download may stand still at its start.
    public static let seconds: TimeInterval = 60
    /// Up to how much of a download (0 to 1) standing still counts.
    public static let lowWater = 0.02
    /// Decision 1331: past ``lowWater``, how long a download may go with
    /// no progress, no completed unit and no word of it at all before it
    /// is given up on: long enough for the system to unpack the largest
    /// pack without a word (a download standing at 37% held every pack
    /// behind it for ever).
    public static let lateSeconds: TimeInterval = 900

    /// How much has come (0 to 1), the most heard.
    public private(set) var fraction: Double = 0
    private var mostCompletedUnits: Int64 = 0
    /// When the download last moved: began, came further, or the system
    /// said something new of it.
    public private(set) var lastMove: TimeInterval

    public init(startedAt time: TimeInterval) {
        lastMove = time
    }

    /// Decision 1308: completed units can advance while the fraction
    /// rounds to the same value. Repeated or older readings of both
    /// counters must still time out, even at a nonzero fraction.
    public mutating func noteProgress(_ fraction: Double, completedUnitCount: Int64 = 0, at time: TimeInterval) {
        let advanced = fraction.isFinite && fraction > self.fraction
        guard advanced || completedUnitCount > mostCompletedUnits else { return }
        if advanced { self.fraction = fraction }
        mostCompletedUnits = max(mostCompletedUnits, completedUnitCount)
        noteActivity(at: time)
    }

    /// The system said something else of the download (began, paused), at
    /// `time`: it is not standing still.
    public mutating func noteActivity(at time: TimeInterval) {
        lastMove = max(lastMove, time)
    }

    /// Decision 1331: the app came back to the foreground at `time`. What
    /// the system did with the download meanwhile was not heard, so the
    /// wait starts again rather than a healthy download being given up on
    /// in the first seconds back.
    public mutating func noteResumed(at time: TimeInterval) {
        lastMove = max(lastMove, time)
    }

    /// The stall, when the download has stood still at its start for
    /// ``seconds`` by `now`, or (decision 1331) further on for
    /// ``lateSeconds``; `nil` while it moves.
    public func stall(now: TimeInterval) -> MapPackStall? {
        let still = now - lastMove
        let limit = fraction <= Self.lowWater ? Self.seconds : Self.lateSeconds
        guard still >= limit else { return nil }
        return MapPackStall(seconds: Int(still), percent: Int(fraction * 100))
    }
}

/// Decision 1288: a download that stood still at its start
/// (``MapPackStallWatch``), as the error it ends with.
public struct MapPackStall: Error, Equatable, Sendable, CustomStringConvertible {
    /// How long it stood still, in seconds.
    public let seconds: Int
    /// How much of it had come, of 100.
    public let percent: Int

    public init(seconds: Int, percent: Int) {
        self.seconds = seconds
        self.percent = percent
    }

    /// The words that start a failure it ends (``MapPackTrouble``).
    public static let marker = "stalled:"

    public var description: String {
        "\(Self.marker) no progress for \(seconds) s at \(percent)%"
    }
}

/// Decision 1288: an error summary for a problem report or the settings,
/// its domains and codes first, so a line cut short (a 600-character
/// report, a row on the screen) still says which error it was. On 167 the
/// code came after a list of all 16 packs' versions and was cut off.
public enum MapPackErrorText {
    /// `domain (code)` of one error.
    public static func code(domain: String, code: Int) -> String {
        "\(domain) (\(code))"
    }

    /// The `domain (code)` of each error named in `text`, each once, in
    /// the order they come: written `Domain (N)`, `Domain(N)` (a domain or
    /// error name, as ``code(domain:code:)`` and older reports wrote them)
    /// or `Domain=… Code=N` (as Foundation describes an `NSError`).
    public static func codes(in text: String) -> [String] {
        var found: [(Int, String)] = []
        let whole = NSRange(text.startIndex..., in: text)
        for match in named.matches(in: text, range: whole) {
            guard let domain = Range(match.range(at: 1), in: text), let number = Range(match.range(at: 2), in: text) else { continue }
            let name = text[domain]
            guard name.contains("Domain") || name.hasSuffix("Error") || name.hasSuffix("Errors") else { continue }
            found.append((match.range.location, "\(name) (\(text[number]))"))
        }
        for match in described.matches(in: text, range: whole) {
            guard let domain = Range(match.range(at: 1), in: text), let number = Range(match.range(at: 2), in: text) else { continue }
            found.append((match.range.location, "\(text[domain]) (\(text[number]))"))
        }
        var seen: Set<String> = []
        return found.sorted { $0.0 < $1.0 }.map(\.1).filter { seen.insert($0).inserted }
    }

    /// `text` with the codes it names (at most four) before it: `NSCocoaErrorDomain
    /// (513): ensure(…): …`. Unchanged when it names none, or already
    /// starts with them.
    public static func codesFirst(_ text: String) -> String {
        let leading = codes(in: text).prefix(4).joined(separator: ", ")
        guard !leading.isEmpty, !text.hasPrefix(leading) else { return text }
        return "\(leading): \(text)"
    }

    private static let named = try! NSRegularExpression(pattern: #"([A-Za-z][A-Za-z0-9_.]*) ?\((-?[0-9]+)\)"#)
    private static let described = try! NSRegularExpression(pattern: #"Domain=([A-Za-z0-9_.]+) Code=(-?[0-9]+)"#)
}

/// Decision 1451: which errors of the system's asset pack downloads mean
/// something other than a failure. On 0.7.0 (172) asking for a pack's
/// newest version while the system already had its download scheduled
/// failed with `BAErrorDomain (100)` (`DownloadAlreadyScheduled`) on every
/// try, and the app retried for nothing.
public enum MapPackErrorClassifier {
    /// The system's asset pack error domain.
    public static let backgroundAssetsDomain = "BAErrorDomain"
    /// `BAErrorCodeDownloadAlreadyScheduled`.
    public static let alreadyScheduledCode = 100
    /// How deep a chain of underlying errors is followed.
    static let deepest = 8

    /// Whether `domain` and `code` say a download of the pack is already
    /// scheduled with the system.
    public static func isAlreadyScheduled(domain: String, code: Int) -> Bool {
        domain == backgroundAssetsDomain && code == alreadyScheduledCode
    }

    /// Whether `error`, or an error it wraps (`NSUnderlyingErrorKey`, or
    /// one of `NSMultipleUnderlyingErrorsKey`), says the download is
    /// already scheduled.
    public static func isAlreadyScheduled(_ error: any Error) -> Bool {
        var pending: [(error: NSError, depth: Int)] = [(error as NSError, 0)]
        while let (next, depth) = pending.popLast() {
            if isAlreadyScheduled(domain: next.domain, code: next.code) { return true }
            guard depth < deepest else { continue }
            if let underlying = next.userInfo[NSUnderlyingErrorKey] as? NSError {
                pending.append((underlying, depth + 1))
            }
            if let several = next.userInfo[multipleUnderlyingErrorsKey] as? [NSError] {
                pending += several.map { ($0, depth + 1) }
            }
        }
        return false
    }

    /// `NSMultipleUnderlyingErrorsKey`, by its value (not every Foundation
    /// names it).
    public static let multipleUnderlyingErrorsKey = "NSMultipleUnderlyingErrorsKey"
}

/// Decision 1288: what went wrong with a download, as far as the player can
/// do something about it.
public enum MapPackTrouble: Equatable, Sendable {
    /// It stood still at its start (``MapPackStall``); trying again may do.
    case stalled
    /// The system's cache of the app's packs cannot be written or read
    /// since the app was updated (NSCocoaErrorDomain 513, Commerce -88404,
    /// the archive's header unread): restarting the device does not mend
    /// it, deleting and reinstalling the app does.
    case systemCache
    /// Decision 2580: the device has too little room for it, by how many
    /// bytes where that is known. Freeing some and trying again does.
    case insufficientStorage(shortfallBytes: Int64?)

    /// The trouble a failure's words (``MapPackStatus/failed(_:)``, or how
    /// an earlier version came to be read) tell of, if any.
    public init?(failure text: String) {
        let codes = MapPackErrorText.codes(in: text)
        // Decision 2580: first, as freeing room costs the player nothing,
        // and reinstalling the app may cost them saves.
        if text.contains(Self.storageMarker) || codes.contains(where: Self.diskFullCodes.contains) {
            self = .insufficientStorage(shortfallBytes: Self.shortfall(in: text))
        } else if codes.contains(MapPackErrorText.code(domain: "NSCocoaErrorDomain", code: 513))
            || codes.contains(where: { $0.hasSuffix("(-88404)") })
            || Self.signs.contains(where: text.contains)
        {
            self = .systemCache
        } else if text.contains(MapPackStall.marker) {
            self = .stalled
        } else {
            return nil
        }
    }

    /// Decision 2580: the words of a failure for want of room, which
    /// ``init(failure:)`` reads back.
    public static func insufficientStorageText(shortfallBytes: Int64) -> String {
        "\(storageMarker): need \(max(0, shortfallBytes)) more bytes"
    }

    private static let storageMarker = "insufficient storage"

    /// The system's own errors of a full disk: `NSFileWriteOutOfSpaceError`
    /// and `ENOSPC`.
    private static let diskFullCodes = [
        MapPackErrorText.code(domain: "NSCocoaErrorDomain", code: 640),
        MapPackErrorText.code(domain: "NSPOSIXErrorDomain", code: 28),
    ]

    private static func shortfall(in text: String) -> Int64? {
        guard let start = text.range(of: "\(storageMarker): need ")?.upperBound else { return nil }
        return Int64(text[start...].prefix { $0.isASCII && $0.isNumber }).flatMap { $0 > 0 ? $0 : nil }
    }

    /// Decision 2580: how much to free, in whole megabytes rounded up, as
    /// the download sizes beside it are given; `nil` when not known, or when
    /// it is not for want of room.
    public var megabytesToFree: Int64? {
        guard case let .insufficientStorage(bytes?) = self else { return nil }
        return bytes / 1_000_000 + (bytes % 1_000_000 > 0 ? 1 : 0)
    }

    /// Decision 2580: whether the settings say ``note(in:)`` under a row that
    /// offers `offer`: beside Try Again, and want of room beside Update and
    /// Download Again too.
    public func isShown(beside offer: MapPackChoices.Offer) -> Bool {
        isInsufficientStorage ? [.retry, .update, .download].contains(offer) : offer == .retry
    }

    /// Decision 2580: whether it is for want of room on the device.
    public var isInsufficientStorage: Bool {
        if case .insufficientStorage = self { true } else { false }
    }

    /// Words of the system's broken cache seen in 166 and 167 (DEBUG-150,
    /// DEBUG-167) when no code says it.
    private static let signs = ["-88404", "0x90008000", "archive stream read error", "Staged Subpaths.plist"]

    /// Whether the downloads' `failures` tell of the system's broken cache:
    /// only explicit system cache error signs (``.systemCache``, such as
    /// `NSCocoaErrorDomain (513)`, `-88404`, `0x90008000`, `archive stream
    /// read error`, or `Staged Subpaths.plist`) trigger reinstall advice.
    /// Pure `.stalled` failures (even two or more) may simply be an offline
    /// or congested network and must not tell the player to delete the app
    /// and risk losing local-only saves (REVIEW-L51 P2-1).
    public static func needsReinstall(_ failures: [String]) -> Bool {
        failures.compactMap(MapPackTrouble.init(failure:)).contains(.systemCache)
    }

    /// What the settings say under a pack's row that went wrong this way.
    public func note(in language: DisplayLanguage) -> String {
        switch self {
        case .stalled:
            language.text(
                "The download stopped making progress. Tap Try Again.",
                "下載一直沒有進度，已先停下。請按「再試一次」。"
            )
        case .systemCache:
            language.text(
                "The download could not continue. Tap Try Again; if it still stops, see the note above.",
                "下載無法繼續。請按「再試一次」；仍然不行請看上方說明。"
            )
        case .insufficientStorage:
            if let megabytesToFree {
                language.text(
                    "Not enough storage on this device. Free up about \(megabytesToFree) MB, then try again.",
                    "這台裝置的儲存空間不足。請先清出約 \(megabytesToFree) MB，再試一次。"
                )
            } else {
                language.text(
                    "Not enough storage on this device. Free up some space, then try again.",
                    "這台裝置的儲存空間不足。請先清出一些空間，再試一次。"
                )
            }
        }
    }

    /// What the settings say above the map packs when the system's cache
    /// is broken (``needsReinstall(_:)``). Decision 1331: the player is
    /// told to keep their saves first.
    public static func reinstallNote(in language: DisplayLanguage) -> String {
        language.text(
            "The system's map data cache was damaged when the app was updated, and restarting the device does not clear it. Before you delete and reinstall the app, check that your saves show In iCloud, or use Export Save to keep a copy: saves kept only on this device are deleted with the app.",
            "系統的地圖包快取在版本更新後出現異常，重新開機也清不掉。刪除並重新安裝 App 之前，請先確認存檔顯示「已在 iCloud」，或用「匯出存檔」留一份：只存在這台裝置的存檔會跟著 App 一起刪除。"
        )
    }
}
