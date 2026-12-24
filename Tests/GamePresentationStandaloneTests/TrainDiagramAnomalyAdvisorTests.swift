import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class TrainDiagramAnomalyAdvisorTests: XCTestCase {
    private typealias Advisor = TrainDiagramAnomalyAdvisor
    private typealias Sample = Advisor.Sample
    private typealias Report = TrainDiagramAnomalyReport

    private func sample(_ id: Int, due: Int64 = 1_000, late: Int64 = 0, left: Int64? = nil,
                        arrived: Int64? = nil, held: Bool = false, express: Bool = false) -> Sample {
        let running = TrainDiagram.Running(train: TrainID(rawValue: id), name: "T\(id)",
                                           now: .init(time: 900, place: 1), lateSeconds: late, expected: [])
        return Sample(running: running, scheduledArrival: due, lastDeparture: left, arrived: arrived,
                      heldBetweenStops: held, express: express)
    }

    private func trip(_ id: Int, due: Int64 = 1_000, reverse: Bool = false, dwell: Int64? = nil,
                      service: Int = 0, empty: Bool = false) -> TrainDiagram.Trip {
        let start = reverse ? 2.0 : 0.0
        let end = reverse ? 0.0 : 2.0
        var points = [TrainDiagram.Point(time: due - 600, place: start), .init(time: due, place: end)]
        if let dwell {
            points.append(.init(time: due + dwell, place: end))
            points.append(.init(time: due + dwell + 600, place: start))
        }
        return TrainDiagram.Trip(id: "\(id)-\(due)", train: TrainID(rawValue: id), name: "T\(id)",
                                 service: service, isEmptyRun: empty, lines: [points])
    }

    private func report(_ samples: [Sample], _ trips: [TrainDiagram.Trip] = [], ring: Bool = false,
                        region: RailDiscoveryRegion? = nil, language: DisplayLanguage = .english) -> Report {
        Advisor.report(samples: samples, trips: trips, lastRow: 2, isRing: ring, region: region, language: language)
    }

    func testNormalAndInsufficientData() {
        let samples = [sample(1), sample(2, due: 1_240)]
        let plans = [trip(1), trip(2, due: 1_240)]
        for result in [report([], plans), report(samples, plans), report([sample(1)], plans),
                       report(samples), report([sample(1, late: 360)], [trip(1)])] {
            XCTAssertEqual(result.severity, .normal)
            XCTAssertTrue(result.anomalies.isEmpty)
            XCTAssertTrue(result.compensation.isEmpty)
        }
    }

    func testMeasuredDepartureGapStrictlyBelowFortyPercent() throws {
        let plans = [trip(1), trip(2, due: 1_240)]
        func pair(gap: Int64) -> [Sample] {
            [sample(1, left: 550), sample(2, due: 1_240, left: 550 + gap)]
        }
        let result = report(pair(gap: 95), plans)
        let item = try XCTUnwrap(result.anomalies.first)
        XCTAssertEqual(result.severity, .advisory)
        XCTAssertEqual(item.kind, .headwayBunching)
        XCTAssertEqual(item.impactSec, 145)
        XCTAssertTrue(item.detail.contains("Departures"))
        XCTAssertTrue(report(pair(gap: 96), plans).anomalies.isEmpty)
        XCTAssertTrue(report([sample(1, left: 550), sample(2, due: 1_179, left: 580)],
                             [trip(1), trip(2, due: 1_179)]).anomalies.isEmpty)
        for other in [trip(2, due: 1_240, reverse: true), trip(2, due: 1_240, service: 1),
                      trip(2, due: 1_240, empty: true), trip(2, due: 1_200)] {
            XCTAssertTrue(report(pair(gap: 95), [trip(1), other]).anomalies.isEmpty)
        }
    }

    func testLiveProjectedGapsOnlyCompareNeighboursAndUseCurrentCycle() {
        let samples = [sample(1, late: 360), sample(2, due: 1_240, late: 180), sample(3, due: 1_480)]
        let result = report(samples, [trip(1, due: 800), trip(3, due: 1_480), trip(2, due: 1_240), trip(1)])
        XCTAssertEqual(result.anomalies.map(\.impactSec), [180, 180])
        XCTAssertEqual(result.anomalies.map(\.severity), [.advisory, .advisory])
        XCTAssertEqual(result.severity, .warning)
        XCTAssertEqual(Set(result.anomalies.map(\.id)).count, 2)
    }

    func testDifferentLegsCompareTheSameDestination() {
        let trailing = TrainDiagram.Trip(id: "2", train: TrainID(rawValue: 2), name: "T2", service: 0,
                                         isEmptyRun: false, lines: [[.init(time: 640, place: 0),
                                                                    .init(time: 940, place: 1),
                                                                    .init(time: 1_240, place: 2)]])
        let leading = TrainDiagram.Trip(id: "1", train: TrainID(rawValue: 1), name: "T1", service: 0,
                                        isEmptyRun: false, lines: [[.init(time: 700, place: 1),
                                                                   .init(time: 1_000, place: 2)]])
        let trains = [sample(1, late: 145, left: 845), sample(2, due: 940, left: 640)]
        XCTAssertEqual(report(trains, [leading, trailing]).anomalies.map(\.impactSec), [145])
    }

    func testOnlyHeldTrainsBetweenStopsRaiseStallWarnings() {
        XCTAssertEqual(report([sample(1, late: 359, held: true)]).severity, .normal)
        XCTAssertEqual(report([sample(1, late: 600, arrived: 800, held: true)]).severity, .normal)
        XCTAssertEqual(report([sample(1, late: 600)]).severity, .normal)
        let warning = report([sample(1, late: 360, held: true)])
        XCTAssertEqual(warning.severity, .warning)
        XCTAssertEqual(warning.anomalies.first?.kind, .prolongedSectionStall)
        XCTAssertEqual(warning.anomalies.first?.impactSec, 360)
        XCTAssertEqual(report([sample(1, late: 600, held: true)]).severity, .critical)
    }

    func testTurnaroundUsesSameTrainAndActualArrivalWhenAvailable() {
        let due: Int64 = 1_500_000_000
        let plans = [trip(1, due: due, dwell: 120)]
        let margin = 120 - ServiceDwell.terminalMinimum
        XCTAssertTrue(report([sample(1, due: due, late: margin)], plans).anomalies.isEmpty)
        let late = sample(1, due: due, late: margin + 1)
        let result = report([late], plans)
        XCTAssertEqual(result.anomalies.first?.kind, .terminalTurnaroundShortfall)
        XCTAssertEqual(result.anomalies.first?.impactSec, 1)
        XCTAssertEqual(report([late], plans, language: .traditionalChinese).anomalies.first?.detail,
                       "終點站折返時間估計不足 1 秒")
        XCTAssertEqual(report([late], plans, language: .japanese).anomalies.first?.detail,
                       "終着駅での折り返し時間が約1秒不足")
        let atTerminal = sample(1, due: due, arrived: due + margin + 10)
        XCTAssertEqual(report([atTerminal], plans).anomalies.first?.impactSec, 10)
        let early = sample(1, due: due, arrived: due - 20)
        XCTAssertTrue(report([early], [trip(1, due: due, dwell: 30)]).anomalies.isEmpty)
        XCTAssertTrue(report([late], plans, ring: true).anomalies.isEmpty)
        XCTAssertTrue(report([late], [trip(1, due: due), trip(2, due: due, dwell: 60)]).anomalies.isEmpty)
    }

    func testRegionAndServiceMapping() {
        XCTAssertEqual(Advisor.delayRegion(nil), .taiwan)
        XCTAssertEqual(Advisor.delayRegion(.kyushu), .japan)
        XCTAssertEqual(Advisor.delayRegion(.kansai), .japan)
        XCTAssertEqual(Advisor.delayRegion(.hongKong), .hongKong)
        XCTAssertEqual(Advisor.delayRegion(.rovaniemi), .finland)
        XCTAssertTrue(Advisor.isExpress(nil, highSpeedLine: true))
        XCTAssertTrue(Advisor.isExpress(.highSpeed, highSpeedLine: false))
        XCTAssertTrue(Advisor.isExpress(.emu3000, highSpeedLine: false))
        XCTAssertFalse(Advisor.isExpress(.emu800, highSpeedLine: false))
        XCTAssertFalse(Advisor.isExpress(.keikyuNew1000, highSpeedLine: false))
        XCTAssertEqual(Advisor.category(in: .japan, express: false), .urbanMetro)
        XCTAssertEqual(Advisor.category(in: .taiwan, express: false), .urbanMetro)
    }

    func testRegionalTiersAndReputation() throws {
        let cases: [(RailDiscoveryRegion?, Bool, Int64, Int, Int, String)] = [
            (nil, true, 30, 50, 9, "fare"), (.taiwan, true, 60, 100, 18, "fare"),
            (.kansai, true, 120, 100, 20, "surcharge only"),
            (.hongKong, true, 20, 0, 15, "certificate"), (.kyushu, false, 20, 0, 15, "certificate"),
            (.taiwan, false, 20, 0, 15, "certificate"),
            (.rovaniemi, false, 60, 25, 8, "fare"), (.rovaniemi, true, 120, 50, 16, "fare")
        ]
        for (region, express, minutes, share, points, phrase) in cases {
            let train = sample(1, late: minutes * 60, express: express)
            let result = report([train], region: region)
            let refund = try XCTUnwrap(result.compensation.first)
            XCTAssertEqual(refund.refundPercent, share)
            XCTAssertEqual(refund.penaltyPoints, points)
            XCTAssertTrue(refund.summary.contains(phrase))
            XCTAssertTrue(refund.summary.contains("−\(points)"))
            XCTAssertTrue(result.badge.contains("Delay risk"))
            let earlier = sample(1, late: minutes * 60 - 1, express: express)
            XCTAssertNotEqual(report([earlier], region: region).compensation.first?.refundPercent, share)
        }
        let mixed = [sample(1, late: 1_800, express: true), sample(2, late: 1_800)]
        XCTAssertEqual(report(mixed, region: .taiwan).compensation.map(\.refundPercent), [50, 0])
        XCTAssertTrue(Advisor.report(samples: mixed, trips: [], lastRow: 2, freight: true,
                                     region: .taiwan, language: .english).compensation.isEmpty)
    }

    func testAllVisibleTextHasThreeLanguages() {
        func strings(_ language: DisplayLanguage, region: RailDiscoveryRegion) -> [String] {
            let samples = [sample(1, late: 7_200, left: 600, held: true, express: true),
                           sample(2, due: 1_240, late: 1_200, left: 650)]
            let result = report(samples, [trip(1, dwell: 120), trip(2, due: 1_240)], region: region, language: language)
            XCTAssertEqual(result.anomalies.count, 3)
            XCTAssertEqual(result.severity, .critical)
            let normal = report([], region: region, language: language)
            let risk = report([sample(1, late: 7_200)], region: region, language: language)
            let estimated = report([sample(1, late: 145), sample(2, due: 1_240)],
                                   [trip(1), trip(2, due: 1_240)], region: region, language: language)
            var values = [normal.badge, normal.compensationTitle, result.badge, result.title, result.thresholdsTitle,
                          result.thresholds, result.compensationTitle, result.compensationRules ?? "",
                          risk.badge, estimated.badge, estimated.anomalies.first?.detail ?? ""]
            values += result.anomalies.flatMap { [$0.title, $0.detail] }
            values += result.compensation.map(\.summary)
            return values
        }
        for region in RailDiscoveryRegion.allCases {
            let english = strings(.english, region: region)
            XCTAssertFalse(english.contains(""))
            for language in [DisplayLanguage.traditionalChinese, .japanese] {
                let localized = strings(language, region: region)
                XCTAssertEqual(localized.count, english.count)
                for (text, original) in zip(localized, english) {
                    XCTAssertFalse(text.isEmpty)
                    XCTAssertNotEqual(text, original)
                }
            }
        }
    }

    func testTrainDiagramViewComputesOnlyInDetachedRebuild() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/TrainDiagramView.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let rebuild = try XCTUnwrap(source.range(of: "private func rebuild() async"))
        let work = try XCTUnwrap(source[rebuild.upperBound...].range(of: "Task.detached"))
        let end = try XCTUnwrap(source[work.upperBound...].range(of: "withTaskCancellationHandler"))
        let call = "TrainDiagramAnomalyAdvisor.report("
        XCTAssertTrue(source[work.upperBound..<end.lowerBound].contains(call))
        XCTAssertTrue(source[end.lowerBound...].contains("task.cancel()"))
        XCTAssertEqual(source.components(separatedBy: call).count, 2)
        XCTAssertTrue(source.contains(".accessibilityIdentifier(\"trainDiagram.anomalyBadge\")"))
        XCTAssertTrue(source.contains(".accessibilityIdentifier(\"trainDiagram.anomalySheet\")"))
        XCTAssertTrue(source.contains(".sheet(isPresented: $showsAnomalies)"))
        XCTAssertTrue(source.contains(".monospacedDigit()"))
        XCTAssertFalse(source.contains(".foregroundColor("))
        let sheet = try XCTUnwrap(source.range(of: "private struct TrainDiagramAnomalySheet"))
        XCTAssertFalse(source[sheet.upperBound...].contains("ViewThatFits"))
        XCTAssertFalse(source[sheet.upperBound...].contains("session."))
        XCTAssertTrue(source.contains("ForEach(report.anomalies) { @Sendable"))
        XCTAssertTrue(source.contains("ForEach(report.compensation) { @Sendable"))
    }
}
