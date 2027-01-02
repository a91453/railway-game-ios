import Foundation

/// Decision 2595: coalesces overlay-state updates requested during
/// `Map3DView.updateUIView(_:context:)` so SwiftUI `@Observable` state is never
/// mutated synchronously during a view update pass.
///
/// Repeated requests in the same turn merge their target bitmask and escalate
/// `force` flags monotonically (never downgrading `true` back to `false`).
/// Cancelling via ``cancelAll()`` bumps the cancellation generation so any
/// already-queued flush from before teardown is ignored even if it wakes up
/// after cancellation.
public struct Map3DDeferredOverlaySync: Equatable, Sendable {
    public struct Targets: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        public static let heading = Targets(rawValue: 1 << 0)
        public static let currentPlace = Targets(rawValue: 1 << 1)
        public static let edgeLabels = Targets(rawValue: 1 << 2)
        public static let miniMapCamera = Targets(rawValue: 1 << 3)
        public static let airportAnchors = Targets(rawValue: 1 << 4)
        public static let steeringCleared = Targets(rawValue: 1 << 5)
    }

    public struct Token: Equatable, Hashable, Sendable {
        public let flush: UInt64
        public let generation: UInt64

        public init(flush: UInt64, generation: UInt64) {
            self.flush = flush
            self.generation = generation
        }
    }

    public struct Batch: Equatable, Sendable {
        public let targets: Targets
        public let forceCurrentPlace: Bool
        public let forceEdgeLabels: Bool
        public let forceMiniMapCamera: Bool

        public init(
            targets: Targets,
            forceCurrentPlace: Bool = false,
            forceEdgeLabels: Bool = false,
            forceMiniMapCamera: Bool = false
        ) {
            self.targets = targets
            self.forceCurrentPlace = forceCurrentPlace
            self.forceEdgeLabels = forceEdgeLabels
            self.forceMiniMapCamera = forceMiniMapCamera
        }
    }

    public private(set) var targets: Targets = []
    public private(set) var forceCurrentPlace = false
    public private(set) var forceEdgeLabels = false
    public private(set) var forceMiniMapCamera = false
    public private(set) var flushSequence: UInt64 = 0
    public private(set) var cancelGeneration: UInt64 = 0
    public private(set) var isScheduled = false

    public init() {}

    public var isEmpty: Bool { targets.isEmpty }

    /// Records `requested` targets, merging flags and escalating `force` bits
    /// monotonically. Returns a ``Token`` when the caller should schedule a new
    /// deferred flush task, or `nil` when `requested` is empty or an already
    /// scheduled flush will deliver the merged batch.
    @discardableResult
    public mutating func enqueue(
        _ requested: Targets,
        forceCurrentPlace: Bool = false,
        forceEdgeLabels: Bool = false,
        forceMiniMapCamera: Bool = false
    ) -> Token? {
        guard !requested.isEmpty else { return nil }
        targets.formUnion(requested)
        if requested.contains(.currentPlace), forceCurrentPlace {
            self.forceCurrentPlace = true
        }
        if requested.contains(.edgeLabels), forceEdgeLabels {
            self.forceEdgeLabels = true
        }
        if requested.contains(.miniMapCamera), forceMiniMapCamera {
            self.forceMiniMapCamera = true
        }
        guard !isScheduled else { return nil }
        isScheduled = true
        flushSequence &+= 1
        return Token(flush: flushSequence, generation: cancelGeneration)
    }

    /// Drains the accumulated ``Batch`` for `token` when `token` matches the
    /// active scheduled flush and cancellation generation. Returns `nil` when
    /// stale, cancelled, or empty without disturbing newer pending state.
    public mutating func takeBatch(for token: Token) -> Batch? {
        guard isScheduled,
              token.flush == flushSequence,
              token.generation == cancelGeneration,
              !targets.isEmpty else {
            return nil
        }
        let batch = Batch(
            targets: targets,
            forceCurrentPlace: forceCurrentPlace,
            forceEdgeLabels: forceEdgeLabels,
            forceMiniMapCamera: forceMiniMapCamera
        )
        isScheduled = false
        targets = []
        forceCurrentPlace = false
        forceEdgeLabels = false
        forceMiniMapCamera = false
        return batch
    }

    /// Whether `token` has not been invalidated by ``cancelAll()``. Stays true
    /// if a benign re-entrant ``enqueue(_:forceCurrentPlace:forceEdgeLabels:forceMiniMapCamera:)``
    /// schedules a subsequent flush while the current batch is executing.
    public func isAlive(for token: Token) -> Bool {
        token.generation == cancelGeneration
    }

    /// Drops all pending targets and invalidates every previously issued token.
    public mutating func cancelAll() {
        cancelGeneration &+= 1
        flushSequence &+= 1
        isScheduled = false
        targets = []
        forceCurrentPlace = false
        forceEdgeLabels = false
        forceMiniMapCamera = false
    }
}

/// Thread-safe single-task slot that cancels any stored task on replace,
/// explicit ``cancel()``, or `deinit`. Allows `@MainActor` coordinators to
/// guarantee task cancellation on deallocation without touching actor-isolated
/// properties from `deinit` under Swift 6 strict concurrency.
public final class Map3DDeferredTaskSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var nextTag: UInt64 = 0
    private var completedTag: UInt64 = 0

    public init() {}

    public var hasActiveTask: Bool {
        lock.lock()
        defer { lock.unlock() }
        return task != nil
    }

    /// Cancels any currently stored task, allocates a fresh tag, invokes
    /// `makeTask` outside the lock, and stores the returned task if no newer
    /// ``replace(making:)`` or ``cancel()`` intervened and the task has not
    /// already cleared itself.
    @discardableResult
    public func replace(making makeTask: (UInt64) -> Task<Void, Never>) -> UInt64 {
        let previous: Task<Void, Never>?
        let assignedTag: UInt64
        lock.lock()
        nextTag &+= 1
        assignedTag = nextTag
        previous = task
        task = nil
        lock.unlock()
        previous?.cancel()

        let created = makeTask(assignedTag)
        let shouldCancelCreated: Bool
        lock.lock()
        if nextTag == assignedTag {
            if completedTag != assignedTag {
                task = created
            }
            shouldCancelCreated = false
        } else {
            shouldCancelCreated = true
        }
        lock.unlock()
        if shouldCancelCreated {
            created.cancel()
        }
        return assignedTag
    }

    /// Clears the stored handle only if `tag` still matches the active slot,
    /// preventing a finishing task from clearing a newer task scheduled
    /// re-entrantly during its execution.
    public func clear(ifTagMatches tag: UInt64) {
        lock.lock()
        if nextTag == tag {
            task = nil
            completedTag = tag
        }
        lock.unlock()
    }

    /// Cancels and drops any stored task and invalidates in-flight `replace`
    /// calls.
    public func cancel() {
        let previous: Task<Void, Never>?
        lock.lock()
        nextTag &+= 1
        previous = task
        task = nil
        lock.unlock()
        previous?.cancel()
    }

    deinit {
        let current: Task<Void, Never>?
        lock.lock()
        nextTag &+= 1
        current = task
        task = nil
        lock.unlock()
        current?.cancel()
    }
}
