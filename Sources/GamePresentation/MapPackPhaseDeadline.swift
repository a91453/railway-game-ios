import Foundation

// Decision 1331 (MAP-PACK-RESILIENCE-B05-B06): one pack is asked of the
// system at a time (decision 1288), and its turn ends only once the fetch
// returns. Three of the calls a fetch makes besides the download itself,
// reading the asset packs' manifest, asking for new versions and removing
// a pack, had no limit: one that never answered held the turn, and every
// pack behind it waited for ever ("stuck at 2%"). Each is now given up on
// after a while; what it ends with reads as a stalled download
// (``MapPackStall/marker``), so the settings say the download stopped and
// offer Try Again, and the next pack in line starts.

/// Decision 1331: a call of a map pack fetch to the system that may never
/// answer.
public enum MapPackPhase: String, CaseIterable, Sendable {
    /// Reading the asset packs' manifest (one pack's record on older
    /// systems).
    case manifest
    /// Asking the system for its packs' newest versions.
    case checkForUpdates
    /// Removing a pack from the device.
    case remove
}

/// Decision 1331: a call of ``MapPackPhase`` given up on.
public struct MapPackPhaseTimeout: Error, Equatable, Sendable, CustomStringConvertible {
    public let phase: MapPackPhase
    /// How long it was waited for.
    public let seconds: Int

    public init(phase: MapPackPhase, seconds: Int) {
        self.phase = phase
        self.seconds = seconds
    }

    /// Starts as a stall does, so ``MapPackTrouble/init(failure:)`` reads
    /// it as one: trying again may do; it is no sign of the system's
    /// broken cache.
    public var description: String {
        "\(MapPackStall.marker) \(phase.rawValue) did not answer in \(seconds) s"
    }
}

/// Decision 1331: how long a fetch waits for each ``MapPackPhase``.
public enum MapPackPhaseDeadline {
    /// Seconds a phase is waited for. These calls read a list or a record
    /// on the device; the failure seen (DEBUG-167) was a call that never
    /// came back, not a slow one. Less than ``MapPackStallWatch/seconds``,
    /// and more than a mobile network's usual time out.
    public static func seconds(_ phase: MapPackPhase) -> Int {
        switch phase {
        case .manifest, .checkForUpdates: 45
        case .remove: 30
        }
    }

    /// `operation`'s result, or ``MapPackPhaseTimeout`` once `seconds`
    /// (``seconds(_:)`` of `phase` by default) have passed, whichever
    /// comes first. The operation is cancelled then, and left to end on
    /// its own if it does not heed that: a task group would wait for it.
    /// `sleep` waits the given seconds (tests do not wait).
    public static func run<T: Sendable>(
        _ phase: MapPackPhase,
        seconds: Int? = nil,
        sleep: @escaping @Sendable (Int) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0) * 1_000_000_000) },
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let limit = seconds ?? Self.seconds(phase)
        let ended = FirstToEnd()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            let timer = Task {
                await sleep(limit)
                guard ended.claim() else { return }
                continuation.resume(throwing: MapPackPhaseTimeout(phase: phase, seconds: limit))
                ended.cancelWork()
            }
            let work = Task {
                do {
                    let value = try await operation()
                    guard ended.claim() else { return }
                    continuation.resume(returning: value)
                } catch {
                    guard ended.claim() else { return }
                    continuation.resume(throwing: error)
                }
                timer.cancel()
            }
            ended.setWork(work)
        }
    }
}

/// Decision 1331: which of an operation and its timer ended first; the
/// one that claims it resumes the caller, once.
private final class FirstToEnd: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private var work: Task<Void, Never>?
    private var cancelled = false

    /// Whether this is the first to end.
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return false }
        done = true
        return true
    }

    func setWork(_ task: Task<Void, Never>) {
        lock.lock()
        work = task
        let cancel = cancelled
        lock.unlock()
        if cancel { task.cancel() }
    }

    /// The timer ended first: the operation is cancelled (once it is known).
    func cancelWork() {
        lock.lock()
        cancelled = true
        let task = work
        lock.unlock()
        task?.cancel()
    }
}
