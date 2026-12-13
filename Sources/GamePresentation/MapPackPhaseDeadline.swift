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
    /// Cancelling the caller cancels both tasks and throws `CancellationError`
    /// without waiting for the operation. `settled` runs when the operation
    /// actually ends, or immediately if cancellation prevented its start.
    public static func run<T: Sendable>(
        _ phase: MapPackPhase,
        seconds: Int? = nil,
        sleep: @escaping @Sendable (Int) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0) * 1_000_000_000) },
        settled: (@Sendable () -> Void)? = nil,
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let limit = seconds ?? Self.seconds(phase)
        let ended = FirstToEnd<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let started = ended.start(continuation, timer: {
                    await sleep(limit)
                    guard let pending = ended.claim() else { return }
                    pending.continuation.resume(throwing: MapPackPhaseTimeout(phase: phase, seconds: limit))
                    pending.work.cancel()
                }, work: {
                    let result: Result<T, Error>
                    do {
                        result = .success(try await operation())
                    } catch {
                        result = .failure(error)
                    }
                    settled?()
                    guard let pending = ended.claim() else { return }
                    pending.continuation.resume(with: result)
                    pending.timer.cancel()
                })
                if !started {
                    // Cancellation won before either task was installed.
                    settled?()
                    continuation.resume(throwing: CancellationError())
                }
            }
        } onCancel: {
            guard let pending = ended.claim() else { return }
            pending.continuation.resume(throwing: CancellationError())
            pending.timer.cancel()
            pending.work.cancel()
        }
    }
}

extension MapPackPhaseDeadline {
    /// Decision 1341: removes the asset pack `id` with `operation`, as
    /// ``run(_:seconds:sleep:settled:_:)`` does for ``MapPackPhase/remove``,
    /// and keeps it in `pending` until the removal itself ends: one given
    /// up on may still go through later, and a download of the same pack
    /// started meanwhile would be removed with it
    /// (``MapPackPendingRemovals/pending(among:)``).
    public static func remove(
        _ id: String,
        pending: MapPackPendingRemovals = .shared,
        seconds: Int? = nil,
        sleep: @escaping @Sendable (Int) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0) * 1_000_000_000) },
        _ operation: @escaping @Sendable () async throws -> Void
    ) async throws {
        let token = pending.begin(id)
        try await run(.remove, seconds: seconds, sleep: sleep, settled: { pending.end(id, token: token) }, operation)
    }
}

/// Decision 1341 (FIX-169-REVIEW-SAVE-GUARD-AND-QUOTE): the removals of
/// asset packs that have not ended yet, each by its own token: one given up
/// on (``MapPackPhaseTimeout``) stays until the system's call does end, so
/// a late end of an earlier removal never clears a later one, and no
/// download of a pack is started while a removal of it may still go
/// through.
public final class MapPackPendingRemovals: @unchecked Sendable {
    /// The app's.
    public static let shared = MapPackPendingRemovals()

    private let lock = NSLock()
    private var pending: [String: Set<UInt64>] = [:]
    private var last: UInt64 = 0

    public init() {}

    /// Notes a removal of `id` begun; its token.
    public func begin(_ id: String) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        last &+= 1
        pending[id, default: []].insert(last)
        return last
    }

    /// Notes the removal of `id` with `token` ended.
    public func end(_ id: String, token: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        pending[id]?.remove(token)
        if pending[id]?.isEmpty == true { pending[id] = nil }
    }

    /// Whether a removal of `id` has not ended yet.
    public func isPending(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return pending[id] != nil
    }

    /// The first of `ids` a removal of which has not ended yet, or `nil`.
    public func pending(among ids: [String]) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return ids.first { pending[$0] != nil }
    }
}

/// Decision 1341: whether a map pack's fetching stops after a try.
public enum MapPackRetry {
    /// `finished`: the try took the pack, stood still or read an earlier
    /// version as often as it may; `removed`: the player removed the
    /// pack; `cancelled`: the player cancelled the fetch while it ran
    /// (0.6.0 (169) review: the cancel was cleared and the fetch tried
    /// again); `askedAgain`: the pack was asked for again since, which
    /// tries once more (a cancel clears it, so only a new ask after it
    /// counts).
    public static func stops(finished: Bool, removed: Bool, cancelled: Bool, askedAgain: Bool) -> Bool {
        if removed { return true }
        guard finished || cancelled else { return false }
        return !askedAgain
    }
}

/// Only the first of completion, timeout and caller cancellation takes
/// the continuation. Never cancel tasks or resume while holding the lock.
private final class FirstToEnd<T: Sendable>: @unchecked Sendable {
    struct Pending: Sendable {
        let continuation: CheckedContinuation<T, Error>
        let timer: Task<Void, Never>
        let work: Task<Void, Never>
    }

    private let lock = NSLock()
    private var done = false
    private var pending: Pending?

    /// Install both handles together, even if a task finishes immediately.
    func start(_ continuation: CheckedContinuation<T, Error>,
               timer: @escaping @Sendable () async -> Void,
               work: @escaping @Sendable () async -> Void) -> Bool {
        lock.withLock {
            guard !done else { return false }
            pending = Pending(continuation: continuation, timer: Task { await timer() }, work: Task { await work() })
            return true
        }
    }

    func claim() -> Pending? {
        lock.withLock {
            guard !done else { return nil }
            done = true
            defer { pending = nil }
            return pending
        }
    }
}
