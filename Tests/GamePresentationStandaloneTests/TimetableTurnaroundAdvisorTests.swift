import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class TimetableTurnaroundAdvisorTests: XCTestCase {
    private typealias Advisor = TimetableTurnaroundAdvisor

    private func advice(
        _ type: TrainType, cars: Int, stop: Int, late: Int = 0, platform: Int = 300,
        language: DisplayLanguage = .traditionalChinese
    ) throws -> TimetableTurnaroundSummary {
        try XCTUnwrap(Advisor.summary(
            type: type, cars: cars, scheduledTurnaroundSec: stop, arrivalDelaySec: late,
            platformLengthM: platform, language: language
        ))
    }

    func testNormalMinimumIncludesOnlyTheSlowerParallelTask() throws {
        let metro = try advice(.c381, cars: 4, stop: 180, platform: 80)
        XCTAssertEqual(metro.decision.statusCode, .onTime)
        XCTAssertEqual(metro.decision.trainLengthM, 80)
        XCTAssertEqual(metro.decision.deboardClearanceSec, 30)
        XCTAssertEqual(metro.decision.endChangeSec, 124)
        XCTAssertEqual(metro.decision.cabinTurnaroundSec, 60)
        XCTAssertEqual(metro.minimumSec, 154)
        XCTAssertEqual(metro.relaySavingSec, 94)
        XCTAssertEqual(metro.conclusion, "折返餘裕 26 秒")

        let fast = try advice(.highSpeed, cars: 12, stop: 540)
        XCTAssertEqual(fast.decision.trainLengthM, 252)
        XCTAssertEqual(fast.decision.endChangeSec, 262)
        XCTAssertEqual(fast.relaySavingSec, 232)
        XCTAssertEqual(fast.minimumSec, 510)
        let reserved = try advice(.emu3000, cars: 12, stop: 1_020)
        XCTAssertEqual(reserved.minimumSec, 1_020)
        XCTAssertEqual(reserved.relaySavingSec, 222)
        XCTAssertEqual(reserved.decision.statusCode, .onTime)
        XCTAssertEqual(Advisor.stockClass(for: .puyuma), .traReserved)
        XCTAssertEqual(Advisor.stockClass(for: .emu800), .traLocal)
        XCTAssertEqual(Advisor.stockClass(for: .dr1000), .traLocal)
        XCTAssertEqual(Advisor.stockClass(for: .keikyuNew1000), .urbanCommuter)
        XCTAssertEqual(Advisor.stockClass(for: nil), .urbanCommuter)
    }

    func testDelayConsumesSlackThenRelayHelpsOnlyUntilTheCabinIsReady() throws {
        let tight = try advice(.b, cars: 4, stop: 180, late: 90)
        XCTAssertEqual(tight.decision.statusCode, .recovered)
        XCTAssertEqual(tight.decision.flags, [.crewRelaySwap])
        XCTAssertEqual(tight.decision.availableBufferSec, 90)
        XCTAssertEqual(tight.decision.requiredTurnaroundSec, 90)
        XCTAssertEqual(tight.decision.recoveredSec, 64)
        XCTAssertEqual(tight.relaySavingSec, 94)
        XCTAssertTrue(tight.conclusion.contains("接力換班"))
        XCTAssertTrue(tight.parallelText.contains("2 分 4 秒"))

        let missed = try advice(.b, cars: 4, stop: 180, late: 151)
        XCTAssertEqual(missed.decision.statusCode, .delayedOutbound)
        XCTAssertEqual(missed.decision.outboundDelaySec, 61)
        XCTAssertEqual(missed.statusText, "預估回程誤點 2 分")
        XCTAssertEqual(try advice(.b, cars: 4, stop: 180, late: 151, language: .japanese).statusText,
                       "折り返し列車は約 2 分遅れの見込み")
        let early = try advice(.b, cars: 4, stop: 120, late: -34)
        XCTAssertEqual(early.decision.statusCode, .onTime)
        XCTAssertEqual(early.decision.availableBufferSec, 154)
    }

    func testLongCleanDoesNotWasteARelayDriver() throws {
        let tight = try advice(.highSpeed, cars: 12, stop: 540, late: 90)
        XCTAssertEqual(tight.decision.statusCode, .recovered)
        XCTAssertEqual(tight.decision.flags, [.minorCleaningSkipped])
        XCTAssertEqual(tight.decision.cabinTurnaroundSec, 360)
        XCTAssertEqual(tight.decision.requiredTurnaroundSec, 450)
        XCTAssertEqual(tight.minimumSec, 510)
        XCTAssertTrue(tight.conclusion.contains("縮短客室整備"))
        let late = try advice(.highSpeed, cars: 12, stop: 540, late: 240)
        XCTAssertEqual(late.decision.outboundDelaySec, 90)
        XCTAssertEqual(late.decision.recoveredSec, 120)
    }

    func testShortAndMissingPlatformsDoNotReportZeroMinutesOfWork() throws {
        let short = try advice(.emu3000, cars: 12, stop: 1_200, platform: 239)
        XCTAssertEqual(short.decision.statusCode, .rejected)
        XCTAssertEqual(short.decision.flags, [.trainLongerThanPlatform])
        XCTAssertEqual(short.minimumSec, 1_020)
        XCTAssertEqual(short.conclusion, "列車 240 公尺 · 月台 239 公尺")
        let absent = try advice(.c381, cars: 4, stop: 180, platform: 0)
        XCTAssertEqual(absent.decision.flags, [.noPlatform])
        XCTAssertNotEqual(short.statusText, absent.statusText)
    }

    func testAllCardFieldsAreLocalizedAcrossOutcomes() throws {
        for (type, cars, delay, platform) in [
            (TrainType.b, 4, 0, 100), (.b, 4, 60, 100), (.b, 4, 190, 100),
            (.highSpeed, 12, 90, 300), (.highSpeed, 12, 240, 300), (.emu3000, 12, 901, 300),
            (.emu3000, 12, 0, 239), (.b, 4, 0, 0)
        ] {
            func fields(_ language: DisplayLanguage) throws -> [String] {
                let card = try advice(type, cars: cars, stop: cars == 4 ? 180 : 540,
                                      late: delay, platform: platform, language: language)
                return [card.title, card.statusText, card.conclusion, card.windowText, card.minimumText,
                        card.clearanceText, card.parallelText, card.relayText]
            }
            let english = try fields(.english)
            XCTAssertTrue(english.allSatisfy { !$0.isEmpty })
            for language in [DisplayLanguage.traditionalChinese, .japanese] {
                for (translated, original) in zip(try fields(language), english) {
                    XCTAssertFalse(translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    XCTAssertNotEqual(translated, original)
                    XCTAssertFalse(translated.contains(" min"))
                }
            }
        }
    }

    func testEditorUsesTheNextReversalOrTheAssignedShortWorking() throws {
        var world = try makeWorld(width: 32_768, balance: 1_000_000)
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 2_048))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 30_720, y: 2_048))
        let edge = try world.buildTrackEdge(from: west, to: east)
        let a = try world.buildStation(named: "Alpha", at: PlanPoint(x: 2_048, y: 1_024)).id
        let b = try world.buildStation(named: "Beta", at: PlanPoint(x: 12_288, y: 1_024)).id
        let c = try world.buildStation(named: "Gamma", at: PlanPoint(x: 24_576, y: 1_024)).id
        try world.addTrackPlatform(a, on: edge, from: 0, to: 6_400)
        try world.addTrackPlatform(b, on: edge, from: 9_600, to: 14_720) // Exactly 80 m.
        try world.addTrackPlatform(c, on: edge, from: 20_480, to: 24_320) // Only 60 m.
        let id = try world.purchaseTrain(named: "Local").id
        try world.setTrainCars(id, to: 4)
        XCTAssertNil(Advisor.summary(world: world, trainID: id, language: .english))
        let first = ScheduledStop(station: a, arrival: .zero, departure: GameTime(seconds: 60))
        let turn = ScheduledStop(station: b, arrival: GameTime(seconds: 240), departure: GameTime(seconds: 420), reverses: true)
        let last = ScheduledStop(station: c, arrival: GameTime(seconds: 600), departure: GameTime(seconds: 660))
        try world.setTrainTimetable(id, to: [first, turn, last])
        let before = world
        let card = try XCTUnwrap(Advisor.summary(world: world, trainID: id, language: .english))
        XCTAssertEqual(card.title, "Terminus turnaround · Beta")
        XCTAssertEqual(card.decision.availableBufferSec, 180)
        XCTAssertEqual(world, before)

        try world.setTrainTimetable(id, to: [first, last])
        let short = try XCTUnwrap(Advisor.summary(world: world, trainID: id, language: .english))
        XCTAssertEqual(short.decision.flags, [.trainLongerThanPlatform])
        let line = try world.createLine(named: "Line", stops: [a, b, c])
        let pattern = try world.addLinePattern(line.id, calling: [0, 1])
        try world.assignTrain(id, to: line.id, pattern: pattern)
        let waiting = try XCTUnwrap(Advisor.summary(world: world, trainID: id, language: .japanese))
        XCTAssertEqual(waiting.title, "終着駅での折り返し整備 · Beta")
        XCTAssertEqual(waiting.decision.availableBufferSec, 120)
        XCTAssertEqual(waiting.decision.statusCode, .recovered)
        try world.setLineDwell(line.id, seconds: 240)
        let longer = try XCTUnwrap(Advisor.summary(world: world, trainID: id, language: .english))
        XCTAssertEqual(longer.decision.availableBufferSec, 240)
        XCTAssertEqual(longer.decision.statusCode, .onTime)
    }

    func testArrivalDelayAtTheInt64LimitRejectsOnlyOverflowingTimes() {
        XCTAssertEqual(Advisor.arrivalDelay(actual: .max, scheduled: 0, cycle: 1, period: .max), 0)
        XCTAssertEqual(Advisor.arrivalDelay(actual: 0, scheduled: .max, cycle: 0, period: nil), -Int64.max)
        XCTAssertNil(Advisor.arrivalDelay(actual: .max, scheduled: 0, cycle: 2, period: .max))
        XCTAssertNil(Advisor.arrivalDelay(actual: .max, scheduled: 1, cycle: 1, period: .max))
        XCTAssertNil(Advisor.arrivalDelay(actual: .min, scheduled: 1, cycle: 0, period: nil))
    }

    func testAtTheTerminusUsesActualArrivalInTheCurrentCycle() throws {
        var world = try makeWorld(width: 20_480, balance: 100_000, speed: .normal)
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 2_048))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: 2_048))
        let edge = try world.buildTrackEdge(from: west, to: east)
        let end = try world.buildStation(named: "End", at: PlanPoint(x: 15_360, y: 1_024)).id
        try world.addTrackPlatform(end, on: edge, from: 8_960, to: 15_360)
        try world.advance(ticks: 11) // 660 s, one minute into cycle 1.
        let id = try world.purchaseTrain(named: "Local").id
        try world.setTrainCars(id, to: 4)
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 15_360))
        let stop = ScheduledStop(station: end, arrival: .zero, departure: GameTime(seconds: 180), reverses: true)
        try world.setTrainTimetable(id, to: [stop], repeatingEvery: 600)
        try world.startTrainService(id)
        XCTAssertEqual(world.lateness(of: id), 0) // Still before the scheduled departure.
        let card = try XCTUnwrap(Advisor.summary(world: world, trainID: id, language: .traditionalChinese))
        XCTAssertEqual(card.decision.availableBufferSec, 120)
        XCTAssertEqual(card.decision.flags, [.crewRelaySwap])
        XCTAssertEqual(card.windowText, "排定停留 3 分 · 晚到 1 分 · 可用 2 分")
    }

    func testBothTimetableBranchesShowAReadOnlyWrappingCard() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/TimetableEditor.swift")
        let view = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(view.components(separatedBy: "turnaroundSection(train)").count, 3)
        let start = try XCTUnwrap(view.range(of: "private func turnaroundSection"))
        let end = try XCTUnwrap(view.range(of: "private func overviewSection"))
        let card = view[start.lowerBound..<end.lowerBound]
        for expected in ["TimetableTurnaroundAdvisor.summary(", "timetable.turnaroundAdvisory",
                         "timetable.turnaroundStatus", ".monospacedDigit()", "Theme.warning", "Theme.error"] {
            XCTAssertTrue(card.contains(expected), expected)
        }
        for forbidden in ["ViewThatFits", "ForEach", "GeometryReader", ".foregroundColor", ".lineLimit",
                          "Button(", "@State", "TerminusTurnaroundCrewEngine"] {
            XCTAssertFalse(card.contains(forbidden), forbidden)
        }
    }
}
