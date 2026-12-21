import GameCore

/// Decision 1127 (YILAN-TRAIN-TYPES): the Yilan Line's limited expresses
/// run as what Taiwan Railway's timetable says they are (the EMU3000, the
/// Puyuma, the Taroko, the push-pull and DR3100 Tze-Chiang, the
/// Chu-Kuang), drawn as the sets the game already has for them
/// (``Map3DRealTrains/traFormation(model:)``, decision 532, what the same
/// trains are drawn as before the line is bought); its local trains stay
/// the line's EMU800 (``RealLineStock``).
///
/// GameCore's runs carry no stock and any train of the line takes any
/// run, so a train is drawn by the run it is on: its timetable's first
/// departure and last arrival, looked up in ``runs``. A train keeps its
/// last run's timetable while it waits for the next, so it changes only
/// as it sets off again.
enum YilanLineExpressRuns {
    struct Run: Sendable, Equatable {
        /// Its first departure and last arrival, seconds of the day.
        let start: Int64
        let end: Int64
        /// The weekdays it runs (``LineRun/days``, bit 0 Sunday): two
        /// trains of one path on different days differ (416 a Puyuma on
        /// Sundays, 418 an EMU3000 on Mondays and Saturdays).
        let days: Int
        /// The timetable's `carName` (`自強(3000障)`).
        let model: String
    }

    /// ``runs`` by ``key(start:end:)``.
    static let byPath: [Int64: [Run]] = Dictionary(grouping: runs) { key(start: $0.start, end: $0.end) }

    /// A run from `start` taking until `end`, by its first departure's
    /// second of the day and how long it takes.
    static func key(start: Int64, end: Int64) -> Int64 {
        second(ofDay: start) << 20 | (end - start)
    }

    private static func second(ofDay second: Int64) -> Int64 {
        (second % GameTime.secondsPerDay + GameTime.secondsPerDay) % GameTime.secondsPerDay
    }

    /// The timetable's model of the run from `start` to `end` (seconds
    /// since the game began), `nil` when that is no limited express.
    static func model(start: Int64, end: Int64) -> String? {
        model(start: start, end: end, in: byPath)
    }

    /// Decision 1765: the same, in another line's table `byPath` (runs by
    /// ``key(start:end:)``), so the North-Link, Taitung, South-Link and
    /// Pingtung lines look their runs up the same way
    /// (``TaiwanTrunkExpressRuns``).
    static func model(start: Int64, end: Int64, in byPath: [Int64: [Run]]) -> String? {
        guard let runs = byPath[key(start: start, end: end)] else { return nil }
        let day = (start - second(ofDay: start)) / GameTime.secondsPerDay
        let weekday = StationDemand.weekday(ofDay: day)
        return (runs.first { $0.days & (1 << weekday) != 0 } ?? runs.first)?.model
    }

    /// The timetable's model of the run `train` is on, or was on last,
    /// `nil` when that is no limited express.
    static func model(of train: Train) -> String? {
        guard let first = train.timetable.first, let last = train.timetable.last, train.timetable.count > 1 else { return nil }
        return model(start: first.departure.seconds, end: last.arrival.seconds)
    }

    /// The set key `train` is drawn as on the run it is on, `nil` for a
    /// local train (the line's own stock).
    static func setKey(of train: Train) -> String? {
        model(of: train).flatMap(Map3DRealTrains.traFormation(model:))?.key
    }
}
