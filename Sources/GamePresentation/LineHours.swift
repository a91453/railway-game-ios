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
// times its runs give, not by its hours. Its panel moves its first and
// last train from one run to the next instead (decision 1150, later):
// the runs before the first or after the last are not sent
// (``GameWorld/setLineRunHours(_:to:)``), and every run left keeps its
// real times.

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

/// New run hours for a line (decision 1150, later): `nil` hours send
/// every run.
public struct RunHoursChange: Equatable, Sendable {
    public let hours: LineRunHours?
}

extension ServiceLine {
    /// Decision 1150, later: the seconds of the service day its runs set
    /// off at, earliest first, each once; empty for a line without runs.
    /// Every run counts, whichever days it runs.
    public var runStarts: [Int64] {
        Array(Set(runs.compactMap { $0.times.first?.departure })).sorted()
    }

    /// The first and last of ``runStarts`` it sends (its ``runHours``),
    /// as indices into ``runStarts``, or `nil` without runs (or with hours
    /// that keep none, which no command sets).
    public var sentRunStarts: (first: Int, last: Int)? {
        let starts = runStarts
        guard !starts.isEmpty else { return nil }
        guard let hours = runHours else { return (0, starts.count - 1) }
        guard let first = starts.firstIndex(where: { $0 >= hours.first }),
              let last = starts.lastIndex(where: { $0 <= hours.last }), first <= last else { return nil }
        return (first, last)
    }

    /// Its run hours with the first train moved `steps` runs later
    /// (earlier for fewer than 0), kept from the timetable's first to the
    /// line's last; `nil` when nothing moves.
    public func runHoursMovingFirst(by steps: Int) -> RunHoursChange? {
        guard let sent = sentRunStarts else { return nil }
        let first = min(max(0, sent.first + steps), sent.last)
        return first == sent.first ? nil : runHoursChange(first: first, last: sent.last)
    }

    /// Its run hours with the last train moved `steps` runs later, kept
    /// from the line's first to the timetable's last; `nil` when nothing
    /// moves.
    public func runHoursMovingLast(by steps: Int) -> RunHoursChange? {
        guard let sent = sentRunStarts else { return nil }
        let last = min(max(sent.first, sent.last + steps), runStarts.count - 1)
        return last == sent.last ? nil : runHoursChange(first: sent.first, last: last)
    }

    private func runHoursChange(first: Int, last: Int) -> RunHoursChange {
        let starts = runStarts
        return RunHoursChange(hours: first == 0 && last == starts.count - 1 ? nil : LineRunHours(first: starts[first], last: starts[last]))
    }

    /// How many of its runs it leaves out (decision 1150, later): those
    /// setting off before its first train, and after its last.
    public var runsLeftOut: (earlier: Int, later: Int) {
        guard let hours = runHours else { return (0, 0) }
        let starts = runs.compactMap { $0.times.first?.departure }
        return (starts.count { $0 < hours.first }, starts.count { $0 > hours.last })
    }

    /// The minutes of the service day its first and last train it sends
    /// leave (decision 1150), or `nil` for a line without runs. A run
    /// setting off after midnight counts past 1440.
    public var timetableHours: (first: Int, last: Int)? {
        // The overview needs only the two ends. Avoid sorting all departures
        // on every refresh, keeping the indices for the steppers alone.
        var first = Int64.max
        var last = Int64.min
        for run in runs {
            guard let start = run.times.first?.departure, sends(run) else { continue }
            first = min(first, start)
            last = max(last, start)
        }
        guard first <= last else { return nil }
        return (Int(first / GameTime.secondsPerMinute), Int(last / GameTime.secondsPerMinute))
    }

    /// Both ends can be after midnight when only late runs are kept.
    public func timetableTrainTimes(in language: DisplayLanguage) -> (first: String, last: String)? {
        guard let hours = timetableHours else { return nil }
        return (GamePresentation.lastTrainText(close: hours.first, in: language),
                GamePresentation.lastTrainText(close: hours.last, in: language))
    }

    /// Decision 1625: the overview links these times to the hours editor.
    public func serviceHoursSummary(in language: DisplayLanguage) -> String {
        if let (first, last) = timetableTrainTimes(in: language) {
            return language.text("Real timetable · \(first)–\(last)", "真實時刻表 · \(first)–\(last)")
        }
        if let first = window.firstTrainText, let last = window.lastTrainText(in: language) {
            return language.text("First train \(first) · Last train \(last)", "首班車 \(first) · 末班車 \(last)")
        }
        return language.text("Runs all day · Set first and last trains", "全天 24 小時 · 可自訂首末班車")
    }

    /// The first train, "05:12", of a line with runs.
    public var timetableFirstTrainText: String? {
        timetableHours.map { clockText(minuteOfDay: $0.first) }
    }

    /// The last train, "23:48" or "翌日 00:20", of a line with runs.
    public func timetableLastTrainText(in language: DisplayLanguage) -> String? {
        timetableHours.map { GamePresentation.lastTrainText(close: $0.last, in: language) }
    }

    /// What its first and last train do to its real timetable (decision
    /// 1150, later), for a line with runs, or `nil`.
    public func timetableHoursText(in language: DisplayLanguage) -> String? {
        guard hasRuns else { return nil }
        let left = runsLeftOut
        guard left.earlier + left.later > 0 else {
            return language.text(
                "Runs its whole real timetable. Move the first or last train to leave out the earliest or latest trains; the others keep their times.",
                "照真實時刻表全部行駛。調首班車或末班車，可以不開最早或最晚的班次，其他班次時刻不變。"
            )
        }
        return language.text(
            "Leaves out \(left.earlier + left.later) of its real timetable's trains: \(left.earlier) before the first train and \(left.later) after the last. The others keep their times.",
            "真實時刻表有 \(left.earlier + left.later) 班不開：首班車之前 \(left.earlier) 班、末班車之後 \(left.later) 班。其他班次時刻不變。"
        )
    }
}
