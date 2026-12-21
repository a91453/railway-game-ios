import GameCore

/// Decision 1765: the limited expresses of the TRA North-Link, Taitung,
/// South-Link and Pingtung lines bought run as what the timetable says they
/// are (the EMU3000, the Puyuma, the Taroko, the push-pull and DR3100
/// Tze-Chiang, the Chu-Kuang), drawn as the sets the game already has for
/// them (``Map3DRealTrains/traFormation(model:)``), as the Yilan Line's do
/// (decision 1127, ``YilanLineExpressRuns``); their local trains stay the
/// line's own stock (``RealLineStock``).
///
/// A train is drawn by the run it is on, its timetable's first departure
/// and last arrival, looked up in its own line's table: two lines' runs
/// may share a key, so each line has its own.
enum TaiwanTrunkExpressRuns {
    /// Each line's runs by ``YilanLineExpressRuns/key(start:end:)``, by
    /// its real line id (``RealBranchLine/northLinkLine``).
    static let byLine: [String: [Int64: [Run]]] = [
        RealBranchLine.northLinkLine: northLinkRuns,
        RealBranchLine.taitungLine: taitungRuns,
        RealBranchLine.southLinkLine: southLinkRuns,
        RealBranchLine.pingtungLine: pingtungRuns,
    ].mapValues { runs in
        Dictionary(grouping: runs) { YilanLineExpressRuns.key(start: $0.start, end: $0.end) }
    }

    /// The timetable's model of the run `train` of real line `line` is on,
    /// or was on last; `nil` for a local train or another line.
    static func model(of train: Train, onRealLine line: String) -> String? {
        guard let table = byLine[line], let first = train.timetable.first, let last = train.timetable.last,
              train.timetable.count > 1 else { return nil }
        return YilanLineExpressRuns.model(start: first.departure.seconds, end: last.arrival.seconds, in: table)
    }

    /// The set key `train` of real line `line` is drawn as on the run it is
    /// on, `nil` for a local train (the line's own stock).
    static func setKey(of train: Train, onRealLine line: String) -> String? {
        model(of: train, onRealLine: line).flatMap(Map3DRealTrains.traFormation(model:))?.key
    }
}
