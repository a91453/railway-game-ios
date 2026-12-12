@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1340: the words the driving card shows for a shift
/// (``DriveShiftSummary``'s text, the app's side of decision 1313).
final class DriveShiftTextTests: XCTestCase {
    private let train = TrainID(rawValue: 7)

    private func settled(_ summary: inout DriveShiftSummary, leg: Int, outcome: DrivenRun.Outcome = .stopped,
                         offset: Int64, lateness: Int64, marks: DrivenRun.Marks) {
        let run = DrivenRun(train: train, outcome: outcome, offset: offset, lateness: lateness, overspeed: 0, usedEmergency: false)
        let settlement = DrivenRunSettlement(marks: marks, riders: 0, bonus: .zero, keepsAccounts: false, isBest: false, isCapped: false,
                                             record: DrivingRecord(runs: Int64(leg), arrivals: Int64(leg), best: 0, earned: .zero, last: 0))
        summary.record(run, settlement: settlement,
                       for: DriveShiftSummary.LegKey(trainID: train, legSequence: leg, legStartTick: Int64(leg) * 600))
    }

    /// Three stops: an A 1.2 m past and 12 s late, an S on the mark and on
    /// time, and a missed stop (D).
    private func threeStops() -> DriveShiftSummary {
        var summary = DriveShiftSummary()
        settled(&summary, leg: 1, offset: 77, lateness: 12_400, marks: .init(position: 40, time: 30, handling: 20))
        settled(&summary, leg: 2, offset: -16, lateness: 0, marks: .init(position: 50, time: 30, handling: 20))
        settled(&summary, leg: 3, outcome: .passed, offset: 0, lateness: 0, marks: .init(position: 0, time: 0, handling: 0))
        return summary
    }

    func testTheStopNumberShowsFromTheSecondStopOn() {
        XCTAssertNil(DriveShiftSummary.stopNumberText(settled: 0, in: .english))
        XCTAssertEqual(DriveShiftSummary.stopNumberText(settled: 1, in: .english), "Shift stop 2")
        XCTAssertEqual(DriveShiftSummary.stopNumberText(settled: 2, in: .traditionalChinese), "本班第 3 站")
    }

    func testAnEmptyShiftSaysNothing() {
        let summary = DriveShiftSummary()
        XCTAssertNil(summary.grade)
        XCTAssertNil(summary.gradesText)
        XCTAssertNil(summary.progressText(in: .english))
        let report = summary.report(in: .english)
        XCTAssertNil(report.stopping)
        XCTAssertNil(report.timing)
    }

    func testTheProgressLineCountsStopsAndMarks() {
        var one = DriveShiftSummary()
        settled(&one, leg: 1, offset: 0, lateness: 0, marks: .init(position: 40, time: 30, handling: 20))
        XCTAssertEqual(one.progressText(in: .english), "Shift: 1 stop · 90 points")
        XCTAssertEqual(threeStops().progressText(in: .english), "Shift: 3 stops · 190 points")
        XCTAssertEqual(threeStops().progressText(in: .traditionalChinese), "本班：3 站 · 190 分")
    }

    func testTheReportNamesTheBestAndWorstStops() {
        let summary = threeStops()
        XCTAssertEqual(summary.totalMarks, 190)
        // 190 over three stops is 63 a stop: a C, by the world's bands.
        XCTAssertEqual(summary.grade, .c)
        XCTAssertEqual(summary.gradesText, "S×1 · A×1 · D×1")
        let report = summary.report(in: .english)
        XCTAssertEqual(report.title, "Shift Report")
        XCTAssertEqual(report.grade, "C")
        XCTAssertEqual(report.summary, "3 stops · 190 points")
        // The missed stop has no place or time of its own.
        XCTAssertEqual(report.stopping, "Stopping: best on the mark, worst 1.2 m past")
        XCTAssertEqual(report.timing, "Timing: best On time, worst 12 s late")
        let chinese = summary.report(in: .traditionalChinese)
        XCTAssertEqual(chinese.title, "當班總評")
        XCTAssertEqual(chinese.stopping, "停車：最佳 對準停車點，最差 超過 1.2 m")
    }

    func testOneStoppedLegReadsOnce() {
        var summary = DriveShiftSummary()
        settled(&summary, leg: 1, offset: -154, lateness: -3_000, marks: .init(position: 30, time: 20, handling: 10))
        settled(&summary, leg: 2, outcome: .timedOut, offset: 0, lateness: 0, marks: .init(position: 0, time: 0, handling: 0))
        let report = summary.report(in: .english)
        XCTAssertEqual(report.stopping, "Stopping: 2.4 m short")
        XCTAssertEqual(report.timing, "Timing: 3 s early")
        XCTAssertEqual(summary.gradesText, "C×1 · D×1")
    }
}
