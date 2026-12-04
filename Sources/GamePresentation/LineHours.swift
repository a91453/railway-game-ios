import GameCore

// A built line's first and last train (decision 1150). Before it, the line
// confirmation card (decision 303) set them ten minutes at a time, but once
// the line was open its panel only switched between all day and
// 06:00–24:00. Here the panel moves them as the card does, by the card's
// rules (``LineConfirmation/movedOpen(_:close:by:)``), through the same
// ``GameWorld/setLineServiceWindow(_:to:)`` the switch used: GameCore
// always took any window, so no save, golden or command changes.
//
// A line with a real timetable (decision 133) sends its trains at the
// times its runs give, not by its hours, so its panel shows the
// timetable's first and last train and offers nothing to move.

/// The last train of a window closing at `close` (a minute of the day,
/// past 1440 the next morning): "24:00" at midnight, "01:00 next day" /
/// "翌日 01:00" after it.
public func lastTrainText(close: Int, in language: DisplayLanguage) -> String {
    guard close != 1440 else { return "24:00" }
    let clock = clockText(minuteOfDay: close)
    return close > 1440 ? language.text("\(clock) next day", "翌日 \(clock)") : clock
}

extension ServiceWindow {
    /// The window with its first train moved by `minutes`, by the rules of
    /// the line confirmation card (``LineConfirmation/movingOpen(by:)``):
    /// in the day and at least an hour before the last. All day stays all
    /// day.
    public func movingOpen(by minutes: Int) -> ServiceWindow {
        guard case .hours(let open, let close) = self else { return self }
        return .hours(open: LineConfirmation.movedOpen(open, close: close, by: minutes), close: close)
    }

    /// The window with its last train moved by `minutes`, by the card's
    /// rules (``LineConfirmation/movingClose(by:)``): at least an hour
    /// after the first and no later than 06:00 the next morning. All day
    /// stays all day.
    public func movingClose(by minutes: Int) -> ServiceWindow {
        guard case .hours(let open, let close) = self else { return self }
        return .hours(open: open, close: LineConfirmation.movedClose(close, open: open, by: minutes))
    }

    /// The first train, "06:00", or `nil` all day.
    public var firstTrainText: String? {
        guard case .hours(let open, _) = self else { return nil }
        return clockText(minuteOfDay: open)
    }

    /// The last train, "24:00" or "翌日 01:00", or `nil` all day.
    public func lastTrainText(in language: DisplayLanguage) -> String? {
        guard case .hours(_, let close) = self else { return nil }
        return GamePresentation.lastTrainText(close: close, in: language)
    }
}

extension ServiceLine {
    /// The minutes of the service day its real timetable's first train
    /// leaves and its last train sets off (decision 1150), or `nil` for a
    /// line without runs. Every run counts, whichever days it runs; a run
    /// setting off after midnight counts past 1440.
    public var timetableHours: (first: Int, last: Int)? {
        let starts = runs.compactMap { $0.times.first?.departure }
        guard let first = starts.min(), let last = starts.max() else { return nil }
        return (Int(first / GameTime.secondsPerMinute), Int(last / GameTime.secondsPerMinute))
    }

    /// "Runs its real timetable: first train 05:12, last train 23:48." for
    /// a line with runs (decision 1150), or `nil`.
    public func timetableHoursText(in language: DisplayLanguage) -> String? {
        guard let hours = timetableHours else { return nil }
        let first = clockText(minuteOfDay: hours.first)
        let last = GamePresentation.lastTrainText(close: hours.last, in: language)
        return language.text(
            "Runs its real timetable: first train \(first), last train \(last). Its times are not changed here.",
            "照真實時刻表行駛：首班車 \(first)、末班車 \(last)。時刻不能在這裡改。"
        )
    }
}
