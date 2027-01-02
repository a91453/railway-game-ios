/// Decision 2569: one question to the system at a time, and everyone who
/// asked meanwhile. A second tap joins the ask under way and gets its
/// answer; it used to be told at once that the ask had failed, and the real
/// answer then came over that. ``MyLocationStart`` is what the app asks for.
public struct OneShotAsk<Waiter> {
    /// Who waits for the ask under way; empty when there is none.
    private var waiting: [Waiter] = []
    /// Counts the asks, so a late time-out leaves a newer one alone.
    private var number = 0
    private var hasStartedFix = false

    public init() {}

    public var isUnderWay: Bool { !waiting.isEmpty }

    /// Whether the ask `number` (from ``join(_:)``) still waits for its answer.
    public func isUnderWay(_ number: Int) -> Bool { isUnderWay && number == self.number }

    /// Adds `waiter`; the new ask's number when it starts one, `nil` when it
    /// joined the one under way.
    public mutating func join(_ waiter: Waiter) -> Int? {
        waiting.append(waiter)
        guard waiting.count == 1 else { return nil }
        number += 1
        hasStartedFix = false
        return number
    }

    /// Whether to ask the system for the fix now: once an ask.
    public mutating func startFix() -> Bool {
        guard isUnderWay, !hasStartedFix else { return false }
        hasStartedFix = true
        return true
    }

    /// Ends the ask: everyone to answer, each once; empty when it was
    /// already answered.
    public mutating func finish() -> [Waiter] {
        defer { waiting = [] }
        return waiting
    }
}
