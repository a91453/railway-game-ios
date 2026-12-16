import GameCore
import GamePresentation
import XCTest

/// Decision 1586: how a journey feels with its delays (decision 1316's
/// weights by the minute) and why a line can run no more trains.
final class JourneyReliabilityAndCapacityTests: XCTestCase {
    // MARK: - Perceived time

    func testEachWholeMinuteCarriesItsWeight() throws {
        func one(ride: Int64 = 0, wait: Int64 = 0, walk: Int64 = 0, delay: Int64? = nil, airport: Bool = false) throws -> PerceivedTimeBreakdown {
            try XCTUnwrap(PerceivedTimeBreakdown(rideMinutes: ride, waitMinutes: wait, walkMinutes: walk,
                                                 delayMinutes: delay, isAirportWalk: airport))
        }
        XCTAssertEqual(try one(ride: 1).perceivedCentiMinutes, 100)
        XCTAssertEqual(try one(walk: 1).perceivedCentiMinutes, 139)
        XCTAssertEqual(try one(walk: 1, airport: true).perceivedCentiMinutes, 187)
        XCTAssertEqual(try one(wait: 1).perceivedCentiMinutes, 137)
        XCTAssertEqual(try one(delay: 1).perceivedCentiMinutes, 301)

        let trip = try one(ride: 20, wait: 5, walk: 3, delay: 10)
        XCTAssertEqual(trip.rideCentiMinutes, 2_000)
        XCTAssertEqual(trip.waitCentiMinutes, 685)
        XCTAssertEqual(trip.walkCentiMinutes, 417)
        XCTAssertEqual(trip.delayCentiMinutes, 3_010)
        XCTAssertEqual(trip.perceivedCentiMinutes, 6_112)
        XCTAssertEqual(trip.elapsedMinutes, 38)
    }

    func testTenMinutesLateFeelsLikeThirtyPointOne() throws {
        let late = try XCTUnwrap(PerceivedTimeBreakdown(rideMinutes: 0, waitMinutes: 0, walkMinutes: 0, delayMinutes: 10))
        XCTAssertEqual(late.delayCentiMinutes, 3_010)
        XCTAssertEqual(late.reliabilityPenaltyCentiMinutes, 2_010, "20.1 min beyond the 10 the clock shows")
        XCTAssertEqual(PerceivedTimeBreakdown.minutesText(centiMinutes: 3_010, in: .english), "30.1 min")
        XCTAssertEqual(PerceivedTimeBreakdown.minutesText(centiMinutes: 3_010, in: .traditionalChinese), "30.1 分鐘")
        XCTAssertEqual(late.reliabilityText(in: .english),
                       "A 10 min delay feels like 30.1 min to passengers. Running on time matters more than running fast.")
        XCTAssertEqual(late.reliabilityText(in: .traditionalChinese), "誤點 10 分鐘，乘客感覺像損失 30.1 分鐘。準點比車速更能留住乘客。")
        // The same figure decision 1316 gives in seconds.
        let seconds = try XCTUnwrap(PerceivedJourneyTime(onTimeInVehicleSeconds: 0, waitSeconds: 0, extraDelaySeconds: 600))
        XCTAssertEqual(seconds.perceivedSeconds, 1_806)
        XCTAssertEqual(Int(late.perceivedCentiMinutes) * 60, seconds.perceivedHundredths)
    }

    func testAnUnmeasuredDelayIsNeverMadeUp() throws {
        let unknown = try XCTUnwrap(PerceivedTimeBreakdown(rideMinutes: 20, waitMinutes: 5, walkMinutes: 0))
        XCTAssertNil(unknown.delayMinutes)
        XCTAssertNil(unknown.delayCentiMinutes)
        XCTAssertNil(unknown.reliabilityPenaltyCentiMinutes)
        XCTAssertEqual(unknown.perceivedCentiMinutes, 2_685)
        XCTAssertEqual(unknown.summaryText(in: .english), "Takes 25 min, feels like 26.9 min to passengers (delays not measured)")
        XCTAssertEqual(unknown.summaryText(in: .traditionalChinese), "實際 25 分鐘，乘客感覺像 26.9 分鐘（誤點未測）")
        XCTAssertEqual(unknown.reliabilityText(in: .english), "Delays on this trip are not measured yet.")
        XCTAssertEqual(unknown.reliabilityText(in: .traditionalChinese), "這趟行程的誤點還沒有實測資料。")

        let onTime = try XCTUnwrap(PerceivedTimeBreakdown(rideMinutes: 20, waitMinutes: 5, walkMinutes: 0, delayMinutes: 0))
        XCTAssertEqual(onTime.delayCentiMinutes, 0)
        XCTAssertEqual(onTime.perceivedCentiMinutes, unknown.perceivedCentiMinutes)
        XCTAssertEqual(onTime.summaryText(in: .english), "Takes 25 min, feels like 26.9 min to passengers")
        XCTAssertEqual(onTime.reliabilityText(in: .traditionalChinese), "準點運行：這趟沒有誤點的損失。")
    }

    func testAnAirportWalkReplacesTheOrdinaryWalk() throws {
        let ordinary = try XCTUnwrap(PerceivedTimeBreakdown(rideMinutes: 0, waitMinutes: 0, walkMinutes: 10))
        let airport = try XCTUnwrap(PerceivedTimeBreakdown(rideMinutes: 0, waitMinutes: 0, walkMinutes: 10, isAirportWalk: true))
        XCTAssertEqual(ordinary.walkCentiMinutes, 1_390)
        XCTAssertEqual(airport.walkCentiMinutes, 1_870)
        XCTAssertEqual(airport.elapsedMinutes, ordinary.elapsedMinutes)
        XCTAssertEqual(PerceivedTimeBreakdown.minutesText(centiMinutes: 1_870, in: .english), "18.7 min")
        XCTAssertEqual(PerceivedTimeBreakdown.minutesText(centiMinutes: 3_100, in: .english), "31 min")
        XCTAssertEqual(PerceivedTimeBreakdown.minutesText(centiMinutes: 2_685, in: .english), "26.9 min", "halves round up")
    }

    func testNegativeOrTooLargeMinutesGiveNothing() {
        XCTAssertNil(PerceivedTimeBreakdown(rideMinutes: -1, waitMinutes: 0, walkMinutes: 0))
        XCTAssertNil(PerceivedTimeBreakdown(rideMinutes: 0, waitMinutes: 0, walkMinutes: 0, delayMinutes: -5))
        XCTAssertNil(PerceivedTimeBreakdown(rideMinutes: .max, waitMinutes: 0, walkMinutes: 0))
        XCTAssertNil(PerceivedTimeBreakdown(rideMinutes: 0, waitMinutes: 0, walkMinutes: 0, delayMinutes: Int64.max / 60))
    }

    func testAPlanOptionKeepsItsFiguresAndAddsHowItFeels() throws {
        var world = try makeWorld(width: 600_000, height: 100_000, balance: 100_000_000)
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 50_000))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 220_000, y: 50_000))
        try world.buildTrackEdge(from: start, to: end)
        var stations: [StationID] = []
        for (index, name) in ["Alpha", "Beta"].enumerated() {
            let x = Int64(20_000 + index * 100_000)
            let station = try world.buildStation(named: name, at: PlanPoint(x: x, y: 51_000)).id
            try world.addTrackPlatform(station, on: .edge(1), from: x - 2_000, to: x + 2_000)
            stations.append(station)
        }
        let line = try world.createLine(named: "Coast Line", stops: stations).id
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 2, offPeak: 2, low: 2))

        let option = try XCTUnwrap(JourneyPlan(world: world, from: stations[0], to: stations[1]).options.first)
        // What the plan said before is unchanged.
        XCTAssertEqual(option.totalMinutes, option.rideMinutes + option.waitMinutes)
        XCTAssertEqual(option.breakdownText(in: .english),
                       "\(option.rideMinutes) min riding · \(option.waitMinutes) min waiting")

        let feels = try XCTUnwrap(option.perceivedBreakdown())
        XCTAssertEqual(feels.perceivedCentiMinutes, option.rideMinutes * 100 + option.waitMinutes * 137)
        XCTAssertEqual(option.perceivedCentiMinutes(delayMinutes: 10), feels.perceivedCentiMinutes + 3_010)
        XCTAssertEqual(option.perceivedSummaryText(in: .english), feels.summaryText(in: .english))
        XCTAssertEqual(option.reliabilityPenaltyText(in: .english), "Delays on this trip are not measured yet.")
        XCTAssertEqual(option.reliabilityPenaltyText(delayMinutes: 10, in: .traditionalChinese),
                       "誤點 10 分鐘，乘客感覺像損失 30.1 分鐘。準點比車速更能留住乘客。")
    }

    // MARK: - Hourly cap

    func testTheHourlyCapFitsWholeTrainsOnTheRoundTrip() {
        let short = LineCapacityInsight(tphLimit: 42, roundTripSeconds: 600, lineMaximumTrains: nil)
        XCTAssertEqual(short.maxTrainsByTPH, 7)
        XCTAssertEqual(short.minimumHeadwaySecondsByTPH, 86)

        let long = LineCapacityInsight(tphLimit: 28, roundTripSeconds: 1_200, lineMaximumTrains: 20)
        XCTAssertEqual(long.maxTrainsByTPH, 9)
        XCTAssertEqual(long.minimumHeadwaySecondsByTPH, 134, "rounded up, never 133")
        XCTAssertEqual(long.effectiveMaximumTrains, 9)
        XCTAssertEqual(long.limit, .hourlyFrequency)
        XCTAssertEqual(long.capacityExplanationText(in: .english),
                       "At most 28 trains an hour can leave, so a 20 min round trip fits 9 trains, one every 2 min 14 s. More trains would only wait their turn.")
        XCTAssertEqual(long.capacityExplanationText(in: .traditionalChinese),
                       "每小時最多發 28 班，一圈 20 分，最多放 9 列，每 2 分 14 秒一班。再加車只會排隊等發車。")
        XCTAssertEqual(long.capacityExplanationText(in: .japanese),
                       "1時間あたり最大28本まで発車できるため、往復20分では列車9本（2分14秒間隔）が上限です。これ以上増発しても発車待ちになるだけです。")
    }

    func testNoRoundTripOrNoCapFallsBackSafely() {
        for insight in [
            LineCapacityInsight(tphLimit: 28, roundTripSeconds: 0, lineMaximumTrains: nil),
            LineCapacityInsight(tphLimit: 28, roundTripSeconds: -60, lineMaximumTrains: nil),
            LineCapacityInsight(tphLimit: 0, roundTripSeconds: 1_200, lineMaximumTrains: nil),
            LineCapacityInsight(tphLimit: -3, roundTripSeconds: 1_200, lineMaximumTrains: nil),
        ] {
            XCTAssertNil(insight.maxTrainsByTPH)
            XCTAssertNil(insight.minimumHeadwaySecondsByTPH)
            XCTAssertNil(insight.effectiveMaximumTrains)
            XCTAssertEqual(insight.limit, .unknown)
            XCTAssertEqual(insight.capacityExplanationText(in: .traditionalChinese), "這條線還不知道跑一圈要多久，無法算出最多能跑幾列。")
        }
        // Too short a round trip for one train under the cap: no headway.
        let none = LineCapacityInsight(tphLimit: 12, roundTripSeconds: 281, lineMaximumTrains: nil)
        XCTAssertEqual(none.maxTrainsByTPH, 0)
        XCTAssertNil(none.minimumHeadwaySecondsByTPH)
        XCTAssertEqual(none.limit, .unknown)
        // Without a cap the line's own limit still answers.
        let lineOnly = LineCapacityInsight(tphLimit: 0, roundTripSeconds: 1_200, lineMaximumTrains: 4, isSingleTrackLimited: true)
        XCTAssertEqual(lineOnly.effectiveMaximumTrains, 4)
        XCTAssertEqual(lineOnly.limit, .singleTrack)
    }

    func testOverflowGivesNothingRatherThanWrapping() {
        let huge = LineCapacityInsight(tphLimit: .max, roundTripSeconds: .max, lineMaximumTrains: nil)
        XCTAssertNil(huge.maxTrainsByTPH)
        XCTAssertNil(huge.minimumHeadwaySecondsByTPH)
        let edge = LineCapacityInsight(tphLimit: .max, roundTripSeconds: 3_600, lineMaximumTrains: nil)
        XCTAssertEqual(edge.maxTrainsByTPH, Int64.max)
        XCTAssertEqual(edge.minimumHeadwaySecondsByTPH, 1)
        let longest = LineCapacityInsight(tphLimit: 1, roundTripSeconds: .max, lineMaximumTrains: nil)
        XCTAssertEqual(longest.maxTrainsByTPH, Int64.max / 3_600)
        XCTAssertEqual(longest.minimumHeadwaySecondsByTPH, 3_601, "ceil without adding past Int64")
    }

    func testTheLowerLimitBindsAndTheTextSaysWhich() {
        let single = LineCapacityInsight(tphLimit: 28, roundTripSeconds: 1_200, lineMaximumTrains: 4, isSingleTrackLimited: true)
        XCTAssertEqual(single.limit, .singleTrack)
        XCTAssertEqual(single.effectiveMaximumTrains, 4)
        XCTAssertEqual(single.capacityExplanationText(in: .english),
                       "Single track holds this line to 4 trains (the hourly limit would allow 9 trains): trains can only pass at loops. Passing loops or double track let it run more.")
        XCTAssertEqual(single.capacityExplanationText(in: .traditionalChinese),
                       "單線只能在待避站交會，這條線最多跑 4 列（每小時班次上限可到 9 列）。蓋待避線或改雙線才能再多跑。")
        XCTAssertEqual(single.capacityExplanationText(in: .japanese),
                       "単線のため、この路線の運行上限は列車4本（1時間あたりの上限では列車9本まで）です。列車は待避線で行き違う必要があるため、待避線の追加や複線化で増発できます。")

        let spacing = LineCapacityInsight(tphLimit: 28, roundTripSeconds: 1_200, lineMaximumTrains: 6)
        XCTAssertEqual(spacing.limit, .lineSpacing)
        XCTAssertEqual(spacing.capacityExplanationText(in: .english),
                       "The shortest gap between trains holds this line to 6 trains (the hourly limit would allow 9 trains).")
        XCTAssertEqual(spacing.capacityExplanationText(in: .traditionalChinese),
                       "列車之間的最短間隔讓這條線最多跑 6 列（每小時班次上限可到 9 列）。")
        XCTAssertEqual(spacing.capacityExplanationText(in: .japanese),
                       "列車間の最短運転間隔により、この路線の運行上限は列車6本（1時間あたりの上限では列車9本まで）です。")

        let tie = LineCapacityInsight(tphLimit: 28, roundTripSeconds: 1_200, lineMaximumTrains: 9, isSingleTrackLimited: true)
        XCTAssertEqual(tie.limit, .hourlyFrequency, "a tie is the hourly cap's")
        XCTAssertEqual(LineCapacityInsight(tphLimit: 28, roundTripSeconds: 1_200, lineMaximumTrains: -1).lineMaximumTrains, nil)
    }

    func testAWorldLineReadsItsRoundTripAndLimitFromGameCore() throws {
        var world = try makeWorld(width: 600_000, height: 100_000, balance: 100_000_000)
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 50_000))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 220_000, y: 50_000))
        try world.buildTrackEdge(from: start, to: end)
        var stations: [StationID] = []
        for (index, name) in ["Alpha", "Beta"].enumerated() {
            let x = Int64(20_000 + index * 100_000)
            let station = try world.buildStation(named: name, at: PlanPoint(x: x, y: 51_000)).id
            try world.addTrackPlatform(station, on: .edge(1), from: x - 2_000, to: x + 2_000)
            stations.append(station)
        }
        let line = try world.createLine(named: "Coast Line", stops: stations).id
        let insight = try XCTUnwrap(world.lineCapacityInsight(line, tphLimit: 28))
        XCTAssertEqual(insight.roundTripSeconds, world.lineJourney(line)?.roundTripSeconds)
        XCTAssertEqual(insight.lineMaximumTrains, world.lineMaximumTrains(line))
        XCTAssertEqual(insight.tphLimit, 28)
        XCTAssertNil(world.lineCapacityInsight(LineID(rawValue: 999), tphLimit: 28))

        let before = world
        let advice = try XCTUnwrap(world.lineCapacityAdvice(line))
        let cap = LineCapacityInsight.departuresPerHourAtMinimumHeadway
        let shown = try XCTUnwrap(world.lineCapacityInsight(line, tphLimit: cap, using: advice))
        XCTAssertEqual(shown, world.lineCapacityInsight(line, tphLimit: cap))
        XCTAssertEqual(shown.hourlyLimitText(in: .english), "Estimate in seconds · up to 30 departures an hour each way")
        XCTAssertEqual(shown.hourlyLimitText(in: .traditionalChinese), "按秒試算 · 每向每小時上限 30 班")
        XCTAssertEqual(shown.hourlyLimitText(in: .japanese), "秒単位の試算・片方向あたり毎時最大30本")
        XCTAssertEqual(world, before)
    }
}
