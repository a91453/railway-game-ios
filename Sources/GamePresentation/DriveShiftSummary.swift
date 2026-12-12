import GameCore

/// Decision 1313: the settled legs of one manual drive. The marks are sums
/// of the world's three sub-scores. A missed stop counts towards the grade
/// buckets, but only actual stops have position and schedule records.
public struct DriveShiftSummary: Equatable, Sendable {
    struct LegKey: Hashable, Sendable {
        let trainID: TrainID
        let legSequence: Int
        /// The actual departure in game seconds, even if a signal hold
        /// later replaces the train's running curve.
        let legStartTick: Int64
    }

    private var settled: Set<LegKey> = []
    public var legCount: Int { settled.count }
    public private(set) var position = 0
    public private(set) var time = 0
    public private(set) var handling = 0
    public private(set) var gradeCounts: [DrivenRun.Grade: Int] = [:]

    /// Signed world units past the mark and milliseconds late, ranked by
    /// absolute error. Equal errors keep the earlier leg's sign.
    public private(set) var bestStopOffset: Int64?
    public private(set) var worstStopOffset: Int64?
    public private(set) var bestScheduleDelta: Int64?
    public private(set) var worstScheduleDelta: Int64?

    func contains(_ key: LegKey) -> Bool { settled.contains(key) }

    mutating func record(_ run: DrivenRun, settlement: DrivenRunSettlement, for key: LegKey) {
        guard run.train == key.trainID, settled.insert(key).inserted else { return }
        let marks = settlement.marks
        position += marks.position
        time += marks.time
        handling += marks.handling
        gradeCounts[marks.grade, default: 0] += 1
        guard run.outcome == .stopped else { return }
        Self.include(run.offset, best: &bestStopOffset, worst: &worstStopOffset)
        Self.include(run.lateness, best: &bestScheduleDelta, worst: &worstScheduleDelta)
    }

    private static func include(_ value: Int64, best: inout Int64?, worst: inout Int64?) {
        if best.map({ value.magnitude < $0.magnitude }) ?? true { best = value }
        if worst.map({ value.magnitude > $0.magnitude }) ?? true { worst = value }
    }
}
