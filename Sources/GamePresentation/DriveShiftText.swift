import GameCore

/// Decision 1340 (the app's side of decision 1313): what the driving card
/// says of a shift: which stop of it is being driven to, the shift so far
/// under each stop's result, and the shift report once it ends. Only words
/// from ``DriveShiftSummary``'s figures; nothing is kept here.
extension DriveShiftSummary {
    /// The sum of every settled stop's marks.
    public var totalMarks: Int { position + time + handling }

    /// The shift's grade: that of its average stop, rounded down, by the
    /// world's own bands (``DrivenRun/Marks/grade``); `nil` before a stop
    /// has settled.
    public var grade: DrivenRun.Grade? {
        guard legCount > 0 else { return nil }
        return DrivenRun.Marks(position: totalMarks / legCount, time: 0, handling: 0).grade
    }

    /// "Shift stop 3": the stop of the shift now driven to, shown from
    /// the second on (`settled` stops already behind it).
    public static func stopNumberText(settled: Int, in language: DisplayLanguage) -> String? {
        guard settled > 0 else { return nil }
        let number = settled + 1
        return language.text("Shift stop \(number)", "本班第 \(number) 站")
    }

    /// "S×2 · A×1": how many stops took each grade, best first; `nil`
    /// before any has.
    public var gradesText: String? {
        let parts = DrivenRun.Grade.allCases.compactMap { grade in
            gradeCounts[grade].flatMap { $0 > 0 ? "\(grade.rawValue)×\($0)" : nil }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Under a stop's result while the shift goes on: "Shift: 2 stops ·
    /// 180 points"; `nil` before a stop has settled.
    public func progressText(in language: DisplayLanguage) -> String? {
        guard legCount > 0 else { return nil }
        let count = legCount, total = totalMarks
        return count == 1
            ? language.text("Shift: 1 stop · \(total) points", "本班：1 站 · \(total) 分")
            : language.text("Shift: \(count) stops · \(total) points", "本班：\(count) 站 · \(total) 分")
    }

    /// The shift report's words.
    public struct ReportText: Hashable, Sendable {
        public let title: String
        /// The shift's grade letter (``grade``).
        public let grade: String?
        /// "3 stops · 270 points".
        public let summary: String
        /// "S×2 · A×1".
        public let grades: String?
        /// The nearest and farthest stop from the mark.
        public let stopping: String?
        /// The best and worst time against the timetable.
        public let timing: String?
    }

    /// The report shown when the shift ends after more than one stop.
    public func report(in language: DisplayLanguage) -> ReportText {
        let count = legCount, total = totalMarks
        let summary = count == 1
            ? language.text("1 stop · \(total) points", "1 站 · \(total) 分")
            : language.text("\(count) stops · \(total) points", "\(count) 站 · \(total) 分")
        var stopping: String?
        if let best = bestStopOffset.map({ Self.offsetText($0, in: language) }),
           let worst = worstStopOffset.map({ Self.offsetText($0, in: language) }) {
            stopping = best == worst ? language.text("Stopping: \(best)", "停車：\(best)")
                : language.text("Stopping: best \(best), worst \(worst)", "停車：最佳 \(best)，最差 \(worst)")
        }
        var timing: String?
        if let best = bestScheduleDelta.map({ Self.timingText($0, in: language) }),
           let worst = worstScheduleDelta.map({ Self.timingText($0, in: language) }) {
            timing = best == worst ? language.text("Timing: \(best)", "時刻：\(best)")
                : language.text("Timing: best \(best), worst \(worst)", "時刻：最佳 \(best)，最差 \(worst)")
        }
        return ReportText(title: language.text("Shift Report", "當班總評"), grade: grade?.rawValue, summary: summary,
                          grades: gradesText, stopping: stopping, timing: timing)
    }

    /// "on the mark", "2.4 m short", "1.2 m past" from world units past
    /// the stopping point.
    static func offsetText(_ units: Int64, in language: DisplayLanguage) -> String {
        let metres = Double(units) / Double(WorldCoordinate.unitsPerMetre)
        if abs(metres) <= ManualDrive.exactMetres { return language.text("on the mark", "對準停車點") }
        let text = ManualDrive.metresText(tenths: Int((abs(metres) * 10).rounded()))
        return metres < 0 ? language.text("\(text) short", "未到 \(text)") : language.text("\(text) past", "超過 \(text)")
    }

    /// "On time", "12 s late" from milliseconds after the timetable.
    static func timingText(_ milliseconds: Int64, in language: DisplayLanguage) -> String {
        Map3DDriverHUD.latenessText(Int64((Double(milliseconds) / 1_000).rounded()), in: language)
    }
}
