import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1344: what the line page's capacity sheet (``LineCapacityCard``,
/// decision 1315) and gradient profile (``LineProfileChart``, decision 1317)
/// and the station page's dwell-time estimate (``StationDwellLab``, decision
/// 1314) say and draw, and that the app opens them. The app's target does
/// not build on Linux, so its hookup is read as text.
final class LineStationAdvisorUITests: XCTestCase {
    // MARK: Capacity

    private func plan(
        seconds: Int64, trains: Int, maximum: Int, ring: Bool = false,
        bottleneck: LineCapacityAdvisor.Bottleneck = .minimumHeadway
    ) throws -> LineCapacityAdvisor {
        try XCTUnwrap(LineCapacityAdvisor(
            cycleSeconds: seconds, isRing: ring, assignedTrainsets: trains, maximumTrainsets: maximum,
            bottleneck: bottleneck, vehicleReferenceTPH: nil
        ))
    }

    private let names = ["Alpha", "Bravo", "Charlie", "Delta"]

    func testTheCapacityCardComparesNowWithOneMoreTrain() throws {
        let card = LineCapacityCard(advice: try plan(seconds: 600, trains: 4, maximum: 5), stopNames: names, in: .english)
        XCTAssertEqual(card.rows.map(\.id), ["now", "addingOne", "limit"])
        XCTAssertEqual(card.rows[0].value, "4 trains · every 3 min · 20 an hour each way")
        XCTAssertEqual(card.rows[1].value, "5 trains · every 2 min · 30 an hour each way")
        XCTAssertEqual(card.rows[2].value, "5 trains · every 2 min · 30 an hour each way")
        XCTAssertEqual(card.gain, "One more train: +10 an hour each way, 1 min less between trains.")
        XCTAssertTrue(card.gainHelps)
        XCTAssertEqual(card.limit, "The track lets trains run as close as every 2 min.")
        XCTAssertTrue(card.note.contains("about 10 min"), card.note)
        let chinese = LineCapacityCard(advice: try plan(seconds: 600, trains: 4, maximum: 5), stopNames: names, in: .traditionalChinese)
        XCTAssertEqual(chinese.rows[0].value, "4 列 · 每 3 分一班 · 每向每小時 20 班")
        XCTAssertEqual(chinese.gain, "增購一列：每向每小時多 10 班，班距縮短 1 分。")
    }

    func testAFullLineSaysThereIsNoRoom() throws {
        let card = LineCapacityCard(advice: try plan(seconds: 281, trains: 2, maximum: 2), stopNames: names, in: .english)
        XCTAssertEqual(card.rows[1].value, "No room for another train on this track")
        XCTAssertFalse(card.gainHelps)
        XCTAssertTrue(card.gain.hasPrefix("The line already runs as many trains"), card.gain)
    }

    func testALineWithoutTrainsAndALongCycle() throws {
        let empty = LineCapacityCard(advice: try plan(seconds: 600, trains: 0, maximum: 5), stopNames: names, in: .english)
        XCTAssertEqual(empty.rows[0].value, "0 trains · no trains run")
        XCTAssertEqual(empty.rows[1].value, "1 train · every 10 min · 6 an hour each way")
        XCTAssertEqual(empty.gain, "One more train: +6 an hour each way.")
        // 41 and 31 minutes are both one train an hour.
        let long = LineCapacityCard(advice: try plan(seconds: 7_201, trains: 3, maximum: 60), stopNames: names, in: .english)
        XCTAssertEqual(long.gain, "One more train: the same trains an hour, 10 min less between trains.")
        XCTAssertTrue(long.note.contains("about 90 min"), long.note)
    }

    func testARingAddsTrainsInPairs() throws {
        let card = LineCapacityCard(advice: try plan(seconds: 960, trains: 2, maximum: 6, ring: true), stopNames: names, in: .english)
        XCTAssertFalse(card.gainHelps)
        XCTAssertTrue(card.gain.hasPrefix("A ring adds trains in pairs"), card.gain)
        let shared = LineCapacityCard(advice: try plan(seconds: 960, trains: 2, maximum: 2, ring: true, bottleneck: .sharedRing),
                                      stopNames: names, in: .english)
        XCTAssertTrue(shared.limit.contains("share the ring's single track"), shared.limit)
    }

    func testTheSingleTrackBottleneckNamesItsStops() throws {
        let advice = try plan(seconds: 1_800, trains: 2, maximum: 3,
                              bottleneck: .sharedSingleTrack(stops: 1...2, occupancySeconds: 431))
        let card = LineCapacityCard(advice: advice, stopNames: names, in: .english)
        XCTAssertTrue(card.limit.hasPrefix("Single track from Bravo to Charlie"), card.limit)
        XCTAssertTrue(card.limit.contains("8 min a round trip"), card.limit)
        // Stop indices past the names do not crash the sheet.
        let short = LineCapacityCard(advice: advice, stopNames: ["Alpha"], in: .english)
        XCTAssertTrue(short.limit.hasPrefix("Single track from ? to ?"), short.limit)
    }

    func testAnUnknownLineHasNothingToEstimate() {
        let world = DemoWorld.make(in: .english)
        XCTAssertNil(world.lineCapacityAdvice(LineID(rawValue: 9_999)))
        XCTAssertNil(LineElevationProfile(line: LineID(rawValue: 9_999), in: world))
        XCTAssertFalse(LineCapacityCard.unavailableText(in: .english).isEmpty)
        XCTAssertEqual(LineProfileChart.unavailableText(in: .traditionalChinese), "這條線的路徑還無法量測。")
    }

    // MARK: Profile

    private func demoChart() throws -> (world: GameWorld, chart: LineProfileChart) {
        let world = DemoWorld.make(in: .english)
        let profile = try XCTUnwrap(world.lines.lazy.compactMap {
            LineElevationProfile(line: $0.id, in: world, sampleBudget: 64)
        }.first)
        return (world, LineProfileChart(profile: profile))
    }

    func testTheChartSpansTheLineAndItsStops() throws {
        let (_, chart) = try demoChart()
        XCTAssertGreaterThan(chart.profile.length, 0)
        XCTAssertEqual(chart.track.count, chart.profile.samples.count)
        XCTAssertEqual(chart.track.first?.x, 0)
        XCTAssertEqual(chart.track.last?.x, 1)
        XCTAssertTrue(chart.track.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
        XCTAssertTrue(chart.ground.joined().allSatisfy { (0...1).contains($0.y) })
        XCTAssertGreaterThanOrEqual(chart.highest - chart.lowest, LineProfileChart.minimumSpan)
        XCTAssertEqual(chart.stops.count, chart.profile.stations.count)
        XCTAssertEqual(chart.stops.first?.x, 0)
        XCTAssertTrue(chart.bands.allSatisfy { $0.start < $0.end && $0.structure != .surface })
    }

    func testDraggingClampsToTheLineAndNamesTheNearestStop() throws {
        let (world, chart) = try demoChart()
        let length = chart.profile.length
        XCTAssertEqual(chart.distance(atFraction: -1), 0)
        XCTAssertEqual(chart.distance(atFraction: 2), length)
        XCTAssertEqual(chart.distance(atFraction: .nan), 0)
        XCTAssertEqual(chart.distance(atFraction: 0.5), Int64((0.5 * Double(length)).rounded()))
        let name: (StationID) -> String = { world.station(id: $0)?.name ?? "?" }
        let first = try XCTUnwrap(chart.profile.stations.first)
        let start = chart.readout(at: 0, name: name, in: .english)
        XCTAssertEqual(start.x, 0)
        XCTAssertEqual(start.stationText, "At \(name(first.station))")
        XCTAssertTrue(start.distanceText.hasPrefix("0 m / "), start.distanceText)
        XCTAssertTrue(start.heightText.hasPrefix("Track "), start.heightText)
        let beyond = chart.readout(at: length + 10_000, name: name, in: .english)
        XCTAssertEqual(beyond.distance, length)
        XCTAssertEqual(beyond.x, 1)
        XCTAssertTrue((0...1).contains(beyond.y))
        let middle = chart.readout(at: length / 2, name: name, in: .traditionalChinese)
        XCTAssertTrue(middle.heightText.hasPrefix("軌面 "), middle.heightText)
        XCTAssertFalse(middle.structureText.isEmpty)
    }

    func testGradesReadInTenthsOfAPerMille() {
        XCTAssertEqual(LineProfileChart.gradeText(TrackGrade(rise: 1, run: 80), in: .english), "Uphill 12.5‰")
        XCTAssertEqual(LineProfileChart.gradeText(TrackGrade(rise: -3, run: 1_000), in: .english), "Downhill 3.0‰")
        XCTAssertEqual(LineProfileChart.gradeText(.level, in: .english), "Level")
        XCTAssertEqual(LineProfileChart.gradeText(TrackGrade(rise: 1, run: 100_000), in: .english), "Level")
        XCTAssertEqual(LineProfileChart.gradeText(TrackGrade(rise: 1, run: 80), in: .traditionalChinese), "上坡 12.5‰")
    }

    func testTheSampleBudgetFollowsTheWidth() {
        XCTAssertEqual(LineProfileChart.sampleBudget(forWidth: 600), 300)
        XCTAssertEqual(LineProfileChart.sampleBudget(forWidth: 10), 32)
        XCTAssertEqual(LineProfileChart.sampleBudget(forWidth: 10_000), 400)
        XCTAssertEqual(LineProfileChart.sampleBudget(forWidth: .infinity), 64)
    }

    // MARK: Dwell

    func testTheSeedSharesTheWaitingRidersByTheDoors() {
        // 100 waiting at the 16 doors of four cars: 7 at a door; a quarter
        // as many got off as got on yesterday.
        XCTAssertEqual(StationDwellLab.seed(waiting: 100, cars: 4, boardedYesterday: 200, alightedYesterday: 50),
                       .init(alighting: 2, boarding: 7, standing: 0))
        XCTAssertEqual(StationDwellLab.seed(waiting: 100, cars: 4, boardedYesterday: 0, alightedYesterday: 0),
                       .init(alighting: 7, boarding: 7, standing: 0))
        XCTAssertEqual(StationDwellLab.seed(waiting: 0, cars: 0, boardedYesterday: 0, alightedYesterday: 0),
                       .init(alighting: 0, boarding: 0, standing: 0))
        XCTAssertEqual(StationDwellLab.seed(waiting: 1_000_000, cars: 1, boardedYesterday: 1, alightedYesterday: 9),
                       .init(alighting: 200, boarding: 200, standing: 0))
    }

    func testTheRowsFollowWhatThePlanTries() throws {
        let counts = StationDwellLab.Counts(alighting: 11, boarding: 49, standing: 17)
        let both = StationDwellLab(counts: counts, proposedWidthCM: 480, dualSide: true)
        let rows = both.rows(in: .english)
        XCTAssertEqual(rows.map(\.id), ["now", "wider", "dual", "both"])
        XCTAssertEqual(rows.map(\.seconds), [51, 44, 49, 41])
        XCTAssertEqual(rows.filter(\.isPlan).map(\.id), ["both"])
        XCTAssertEqual(rows[0].title, "Now · 3.2 m, one side")
        XCTAssertEqual(rows[1].secondsText(in: .traditionalChinese), "44 秒")
        XCTAssertEqual(both.savingText(in: .english), "This plan saves 10 s at each stop.")
        XCTAssertEqual(both.bottleneckText(in: .english), "Most of the time goes to riders getting on.")

        let today = StationDwellLab(counts: counts)
        XCTAssertEqual(today.rows(in: .english).map(\.id), ["now"])
        XCTAssertEqual(today.rows(in: .english).first?.isPlan, true)
        XCTAssertEqual(today.savingText(in: .english), "This plan does not change the stop's time.")

        let sides = StationDwellLab(counts: counts, dualSide: true)
        XCTAssertEqual(sides.rows(in: .english).map(\.id), ["now", "dual"])
        XCTAssertEqual(sides.rows(in: .english).last?.isPlan, true)
        XCTAssertEqual(sides.savingText(in: .traditionalChinese), "這個方案每次停站省 2 秒。")
    }

    func testAnEmptyDoorAndTheWidths() {
        let empty = StationDwellLab(counts: .init(alighting: 0, boarding: 0, standing: 0), proposedWidthCM: 600)
        XCTAssertEqual(empty.comparison?.baselineSeconds, 10)
        XCTAssertEqual(empty.bottleneckText(in: .english), "No one gets on or off at the busiest door.")
        XCTAssertEqual(StationDwellLab.widths.first, StationDwellAdvisor.defaultWidthCM)
        XCTAssertTrue(StationDwellLab.widths.contains(StationDwellLab.suggestedWidthCM))
        XCTAssertEqual(StationDwellLab.widthText(320, in: .english), "3.2 m")
        XCTAssertEqual(StationDwellLab.widthText(600, in: .english), "6.0 m")
        XCTAssertEqual(StationDwellLab.widthText(480, in: .traditionalChinese), "4.8 公尺")
    }

    // MARK: The app's hookup

    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    /// The body of `func name(` within `text`, to the first closing brace
    /// at its own indentation.
    private func function(_ name: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "func \(name)("), name)
        let line = text[..<start.lowerBound].components(separatedBy: "\n").last ?? ""
        let indent = String(line.prefix { $0 == " " })
        let end = try XCTUnwrap(text.range(of: "\n\(indent)}\n", range: start.upperBound..<text.endIndex), name)
        return String(text[start.lowerBound..<end.upperBound])
    }

    func testTheLinePageOpensBothSheets() throws {
        let panel = try source("LinesPanel.swift")
        let stops = try function("stopsSection", in: panel)
        XCTAssertTrue(stops.contains("showsCapacity = true") && stops.contains("showsProfile = true"))
        XCTAssertTrue(try function("headwaySection", in: panel).contains("showsCapacity = true"))
        let modals = try function("modals", in: panel)
        XCTAssertTrue(modals.contains("LineCapacitySheet(session: session, line: id)"))
        XCTAssertTrue(modals.contains("LineProfileSheet(session: session, line: id)"))
        // Worked out off the main actor, never on a tick.
        XCTAssertTrue(panel.contains("LineElevationProfile(line: id, in: world, sampleBudget: budget)"))
        // CRASH101: the legend's ViewThatFits has fixed keys, no ForEach.
        XCTAssertFalse(try function("legend", in: panel).contains("ForEach"))
    }

    func testJourneySummaryDistinguishesUnmeasuredAndMeasuredDelayInAllLanguages() {
        let option = JourneyPlan.Option(legs: [], transfers: 0, rideMinutes: 20, waitMinutes: 5,
                                        transferMinutes: 0, walkMinutes: 0, totalMinutes: 25, fare: nil)
        XCTAssertEqual(option.perceivedSummaryText(in: .english),
                       "Takes 25 min, feels like 26.9 min to passengers (delays not measured)")
        XCTAssertEqual(option.perceivedSummaryText(in: .traditionalChinese), "實際 25 分鐘，乘客感覺像 26.9 分鐘（誤點未測）")
        XCTAssertEqual(option.perceivedSummaryText(in: .japanese), "所要25分、体感では26.9分（遅延未計測）")
        XCTAssertEqual(option.perceivedSummaryText(delayMinutes: 10, in: .english), "Takes 35 min, feels like 57 min to passengers")
        XCTAssertEqual(option.perceivedSummaryText(delayMinutes: 10, in: .traditionalChinese), "實際 35 分鐘，乘客感覺像 57 分鐘")
        XCTAssertEqual(option.perceivedSummaryText(delayMinutes: 10, in: .japanese), "所要35分、体感では57分")
    }

    private func capacitySheet() throws -> String {
        let panel = try source("LinesPanel.swift")
        let start = try XCTUnwrap(panel.range(of: "private struct LineCapacitySheet: View"))
        let end = try XCTUnwrap(panel.range(of: "\n}\n", range: start.upperBound..<panel.endIndex))
        return String(panel[start.lowerBound..<end.upperBound])
    }

    /// Decision 1624. The leg list and the capacity rows must not be
    /// measured in a ViewThatFits (CRASH101). Both summaries can wrap.
    func testJourneyAndCapacitySummariesAreAccessibleAndWrap() throws {
        let row = try function("journeyOptionRow", in: source("StationPanel.swift"))
        let sheet = try capacitySheet()
        XCTAssertTrue(row.contains("option.perceivedSummaryText(in: language)"))
        XCTAssertTrue(row.contains(#".accessibilityIdentifier("station.journey.perceived")"#))
        XCTAssertTrue(sheet.contains("insight.hourlyLimitText(in: language)"))
        XCTAssertTrue(sheet.contains("insight.capacityExplanationText(in: language)"))
        XCTAssertTrue(sheet.contains(#".accessibilityIdentifier("line.capacity.insight")"#))
        for view in [row, sheet] {
            XCTAssertTrue(view.contains(".monospacedDigit()"))
            XCTAssertTrue(view.contains(".fixedSize(horizontal: false, vertical: true)"))
            XCTAssertFalse(view.contains(".foregroundColor"))
            XCTAssertFalse(view.contains("ViewThatFits"))
        }
    }

    func testCapacityAndInsightUseTheSameDetachedSnapshot() throws {
        let load = try function("load", in: capacitySheet())
        XCTAssertTrue(load.contains("let world = session.world"))
        let start = try XCTUnwrap(load.range(of: "Task.detached(priority: .userInitiated) {"))
        let end = try XCTUnwrap(load.range(of: "\n        }", range: start.upperBound..<load.endIndex))
        let work = load[start.upperBound..<end.lowerBound]
        XCTAssertTrue(work.contains("world.lineCapacityAdvice(id)"))
        XCTAssertTrue(work.contains("world.lineCapacityInsight(id, tphLimit:"))
        XCTAssertFalse(work.contains("session"))
        XCTAssertTrue(load.contains("task.cancel()"))
        XCTAssertTrue(load.contains("guard !Task.isCancelled"))
    }

    func testTheStationPageShowsTheDwellEstimate() throws {
        let panel = try source("StationPanel.swift")
        XCTAssertTrue(panel.contains("StationDwellLabSection(session: session, station: station.id)"))
        let section = try source("StationOperationsView.swift")
        XCTAssertTrue(section.contains("struct StationDwellLabSection: View"))
        XCTAssertTrue(section.contains("StationDwellLab.seed(world: session.world, station: station)"))
        // Read only: no command is sent from it; rows that wrap, not a
        // ViewThatFits around its rows (CRASH101).
        let start = try XCTUnwrap(section.range(of: "struct StationDwellLabSection"))
        let dwell = section[start.lowerBound...]
        XCTAssertFalse(dwell.contains("session.send"))
        XCTAssertFalse(dwell.contains("ViewThatFits"))
    }
}
