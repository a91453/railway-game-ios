import Foundation
import XCTest
@testable import GameCore

/// Decision 1489: ``MultiRegionDemandODSpec``, ``MultiRegionDemandODEngine``,
/// ``CorridorODPair``, ``RailAirShareCurve``, ``HourlyWeightProfile``,
/// ``HourlyDemandSchedule``, ``RegionUnlockMask``,
/// ``CorridorDemandEstimate`` and ``PortalTrafficSummary``: the twenty
/// corridors join the five regions through the portal catalog, the train's
/// share never rises with time or changes and keeps the four-hour wall,
/// every traveller lands in exactly one daytime hour, and each value reads
/// back what it wrote and refuses what is out of shape.
///
/// The pinned schedules and shares below are also re-done by
/// `tools/japan-corridor/demand_od_audit.py --check`, so the Swift engine
/// and the audit's own reckoning are checked against each other.
final class MultiRegionDemandODTests: XCTestCase {
    private struct PinnedSchedule {
        let dayKind: DemandDayKind
        let daily: Int64
        let hourly: [Int64]

        init(_ dayKind: DemandDayKind, _ daily: Int64, _ hourly: [Int64]) {
            self.dayKind = dayKind
            self.daily = daily
            self.hourly = hourly
        }
    }

    private struct PinnedShare {
        let rail: Int
        let air: Int
        let transfers: Int
        let bps: Int
    }

    private let regions = MultiRegionDemandODSpec.corridorRegions
    private let shinkansenPortals = ["portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east"]

    private func roundTrip<T: Codable & Equatable>(_ value: T, file: StaticString = #filePath, line: UInt = #line) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(value)
        XCTAssertEqual(try JSONDecoder().decode(T.self, from: data), value, file: file, line: line)
        XCTAssertEqual(try encoder.encode(JSONDecoder().decode(T.self, from: data)), data, "the same bytes again", file: file, line: line)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func corridor(_ origin: RegionID, _ destination: RegionID, file: StaticString = #filePath, line: UInt = #line) throws -> CorridorODPair {
        try XCTUnwrap(MultiRegionDemandODSpec.corridor(from: origin, to: destination), file: file, line: line)
    }

    private func estimate(
        _ pair: CorridorODPair, transfers: Int = 0, unlocked: RegionUnlockMask = .fiveCorridorRegions, day: DemandDayKind = .weekdayBusiness
    ) -> CorridorDemandEstimate {
        MultiRegionDemandODEngine.estimateDailyDemand(
            pair: pair, actualRailMinutes: pair.baselineShinkansenMinutes, transferCount: transfers, unlockedRegions: unlocked, dayKind: day
        )
    }

    // MARK: Corridors

    func testTwentyDirectedCorridorsJoinEveryPairOfTheFiveRegionsOnce() {
        let corridors = MultiRegionDemandODSpec.corridors
        XCTAssertEqual(corridors.count, 20)
        XCTAssertEqual(regions, [.fukuoka, .jpSanyo, .jpKansai, .jpNagoya, .jpTokyo])
        for origin in regions {
            for destination in regions where origin != destination {
                XCTAssertEqual(corridors.filter { $0.origin == origin && $0.destination == destination }.count, 1, "\(origin)→\(destination)")
            }
        }
        XCTAssertFalse(corridors.contains { $0.origin == $0.destination }, "no region to itself")
        XCTAssertFalse(corridors.contains { $0.origin == .jpHokuriku || $0.destination == .jpHokuriku }, "Hokuriku is not a corridor end yet")
        for pair in corridors {
            let back = MultiRegionDemandODSpec.corridor(from: pair.destination, to: pair.origin)
            XCTAssertEqual(back?.baseDailyPassengers, pair.baseDailyPassengers)
            XCTAssertEqual(back?.baselineShinkansenMinutes, pair.baselineShinkansenMinutes)
            XCTAssertEqual(back?.baselineAirDoorToDoorMinutes, pair.baselineAirDoorToDoorMinutes)
            XCTAssertEqual(back?.portalPath, Array(pair.portalPath.reversed()))
            XCTAssertEqual(back?.regionPath, Array(pair.regionPath.reversed()))
        }
    }

    func testTravellersKeepTheRealCorridorsRelativeSize() throws {
        let ranked = try [
            corridor(.jpTokyo, .jpKansai), corridor(.jpTokyo, .jpNagoya), corridor(.jpKansai, .jpSanyo),
            corridor(.jpKansai, .fukuoka), corridor(.jpTokyo, .jpSanyo), corridor(.jpTokyo, .fukuoka),
        ].map(\.baseDailyPassengers)
        XCTAssertEqual(ranked, [60_000, 45_000, 30_000, 16_000, 14_000, 12_000])
        XCTAssertTrue(zip(ranked, ranked.dropFirst()).allSatisfy { $0 > $1 })
        XCTAssertGreaterThan(try corridor(.jpTokyo, .jpKansai).baseDailyPassengers, try corridor(.jpTokyo, .fukuoka).baseDailyPassengers)
    }

    func testBaselineMinutesAreTheFastestThroughNozomi() throws {
        XCTAssertEqual(try corridor(.jpTokyo, .jpNagoya).baselineShinkansenMinutes, 95)
        XCTAssertEqual(try corridor(.jpTokyo, .jpKansai).baselineShinkansenMinutes, 150)
        XCTAssertEqual(try corridor(.jpTokyo, .jpSanyo).baselineShinkansenMinutes, 238)
        XCTAssertEqual(try corridor(.jpTokyo, .fukuoka).baselineShinkansenMinutes, 295)
        XCTAssertEqual(try corridor(.jpKansai, .fukuoka).baselineShinkansenMinutes, 145)
    }

    func testPortalPathsRunUnbrokenThroughTheCatalog() throws {
        for pair in MultiRegionDemandODSpec.corridors {
            var current = pair.origin
            var walked = [current]
            for id in pair.portalPath {
                let portal = try XCTUnwrap(BorderPortalCatalog.portal(id: id, in: BorderPortalCatalog.japan), id)
                XCTAssertTrue(shinkansenPortals.contains(id), "\(id) is a Tokaido or Sanyo portal")
                let here = current
                current = try XCTUnwrap(portal.region(across: here), "\(id) touches \(here)")
                walked.append(current)
            }
            XCTAssertEqual(current, pair.destination)
            XCTAssertEqual(walked, pair.regionPath)
            XCTAssertEqual(Set(walked).count, walked.count, "no region twice")
            XCTAssertEqual(pair.transfersWithoutThroughService, pair.portalPath.count - 1)
            XCTAssertEqual(pair.intermediateRegions, Array(walked.dropFirst().dropLast()))
        }
        let tokyoKansai = try corridor(.jpTokyo, .jpKansai)
        XCTAssertEqual(tokyoKansai.portalPath, ["portal-tokaido-east", "portal-tokaido-central"])
        XCTAssertEqual(tokyoKansai.intermediateRegions, [.jpNagoya], "a change at Nagoya without a through train")
        let tokyoFukuoka = try corridor(.jpTokyo, .fukuoka)
        XCTAssertEqual(tokyoFukuoka.portalPath, ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"])
        XCTAssertEqual(tokyoFukuoka.intermediateRegions, [.jpNagoya, .jpKansai, .jpSanyo])
        XCTAssertEqual(tokyoFukuoka.transfersWithoutThroughService, 3)
    }

    func testTheTablesValidate() {
        XCTAssertEqual(MultiRegionDemandODEngine.validateAllProfiles(), [])
    }

    func testTheValidatorFindsWhatIsWrong() throws {
        var corridors = MultiRegionDemandODSpec.corridors
        corridors.removeLast()
        let missing = MultiRegionDemandODEngine.validateAllProfiles(corridors: corridors)
        XCTAssertTrue(missing.contains("there are 19 corridors, not 20"), "\(missing)")
        XCTAssertTrue(missing.contains("fukuoka→jp-sanyo is missing"), "\(missing)")
        XCTAssertTrue(missing.contains("jp-sanyo→fukuoka has no way back"), "\(missing)")

        let extra = try corridor(.jpTokyo, .jpKansai)
        let doubled = MultiRegionDemandODEngine.validateAllProfiles(corridors: MultiRegionDemandODSpec.corridors + [extra])
        XCTAssertTrue(doubled.contains("jp-tokyo→jp-kansai is listed twice"), "\(doubled)")

        let golden = MultiRegionDemandODSpec.profile(for: .goldenWeekPeak).weightsBps
        let flatWeekday = try XCTUnwrap(HourlyWeightProfile(dayKind: .weekdayBusiness, dayMultiplierPerTenThousand: 10_000, weightsBps: golden))
        let profiles = [flatWeekday, MultiRegionDemandODSpec.profile(for: .weekendLeisure)]
        let wrong = MultiRegionDemandODEngine.validateAllProfiles(profiles: profiles)
        XCTAssertTrue(wrong.contains("weekdayBusiness's evening peak is out of place"), "\(wrong)")
        XCTAssertTrue(wrong.contains("goldenWeekPeak has 0 profiles, not 1"), "\(wrong)")

        let gentle = try XCTUnwrap(RailAirShareCurve(
            knots: [.init(minutes: 60, bps: 9_500), .init(minutes: 180, bps: 8_500), .init(minutes: 420, bps: 1_500)],
            contestedFromMinutes: 180, transferPenaltyMinutes: 15,
            airAdjustmentBpsPerMinute: 20, airAdjustmentCapBps: 1_000
        ))
        let noWall = MultiRegionDemandODEngine.validateAllProfiles(curve: gentle)
        XCTAssertTrue(noWall.contains("the curve's share at 240 minutes is not 5500"), "\(noWall)")

        let straight = try XCTUnwrap(RailAirShareCurve(
            knots: [.init(minutes: 60, bps: 9_500), .init(minutes: 420, bps: 1_500)], contestedFromMinutes: 180, transferPenaltyMinutes: 15,
            airAdjustmentBpsPerMinute: 20, airAdjustmentCapBps: 1_000
        ))
        let missingElbow = MultiRegionDemandODEngine.validateAllProfiles(curve: straight)
        XCTAssertTrue(missingElbow.contains("the curve's share at 180 minutes is not 8500"), "\(missingElbow)")
    }

    // MARK: The four-hour wall

    func testTheCurveKeepsItsBands() {
        let curve = RailAirShareCurve.standard
        XCTAssertEqual(curve.ceilingBps, 9_500)
        XCTAssertEqual(curve.floorBps, 1_500)
        for minutes in 0...180 {
            XCTAssertTrue((8_500...9_500).contains(curve.timeShareBps(effectiveMinutes: minutes)), "\(minutes) minutes")
        }
        for minutes in 181...240 {
            XCTAssertEqual(curve.timeShareBps(effectiveMinutes: minutes), 8_500 - (minutes - 180) * 50, "the wall at \(minutes) minutes")
        }
        for minutes in 241...1_000 {
            let share = curve.timeShareBps(effectiveMinutes: minutes)
            XCTAssertTrue((1_500..<5_500).contains(share), "\(minutes) minutes: \(share)")
        }
        XCTAssertEqual(curve.timeShareBps(effectiveMinutes: 420), 1_500)
        XCTAssertEqual(curve.timeShareBps(effectiveMinutes: MultiRegionDemandODSpec.maximumMinutes), 1_500, "never zero")
        XCTAssertEqual(curve.timeShareBps(effectiveMinutes: -30), 9_500)
    }

    func testTheShareNeverRisesWithTimeOrChanges() {
        for air in [0, 60, 120, 150, 180, 210, 240, 300, 400, 600] {
            for transfers in 0...2 {
                var previous = Int.max
                for rail in 60...400 {
                    let share = MultiRegionDemandODEngine.railModeShareBps(railMinutes: rail, airMinutes: air, transferCount: transfers)
                    XCTAssertTrue((1_500...9_500).contains(share), "\(rail) min, air \(air), \(transfers) changes: \(share)")
                    XCTAssertLessThanOrEqual(share, previous, "\(rail) min, air \(air), \(transfers) changes")
                    if transfers > 0 {
                        let fewer = MultiRegionDemandODEngine.railModeShareBps(railMinutes: rail, airMinutes: air, transferCount: transfers - 1)
                        XCTAssertLessThanOrEqual(share, fewer, "a change at \(rail) min, air \(air)")
                    }
                    if rail <= 180, transfers == 0 {
                        XCTAssertTrue((8_500...9_500).contains(share), "under three hours the airline does not compete: \(rail) min")
                    }
                    previous = share
                }
            }
        }
    }

    func testASlowerAirlineNeverLowersTheShare() {
        for rail in stride(from: 60, through: 400, by: 5) {
            for transfers in 0...2 {
                var previous = 0
                for air in stride(from: 0, through: 600, by: 5) {
                    let share = MultiRegionDemandODEngine.railModeShareBps(railMinutes: rail, airMinutes: air, transferCount: transfers)
                    XCTAssertGreaterThanOrEqual(share, previous, "\(rail) min, air \(air), \(transfers) changes")
                    previous = share
                }
            }
        }
    }

    func testOutOfRangeArgumentsAreClamped() {
        let engine = MultiRegionDemandODEngine.self
        XCTAssertEqual(engine.railModeShareBps(railMinutes: -100, airMinutes: 200, transferCount: -3), 9_500)
        XCTAssertEqual(engine.railModeShareBps(railMinutes: Int.max, airMinutes: Int.max, transferCount: Int.max), 1_500)
        XCTAssertEqual(engine.railModeShareBps(railMinutes: Int.min, airMinutes: Int.min, transferCount: Int.min), 9_500)
        XCTAssertEqual(engine.effectiveRailMinutes(railMinutes: 100, transferCount: 50), 100 + MultiRegionDemandODSpec.maximumTransfers * 15)
    }

    private let pinnedShares: [PinnedShare] = [
        PinnedShare(rail: 95, air: 360, transfers: 0, bps: 9_209),
        PinnedShare(rail: 150, air: 160, transfers: 0, bps: 8_750),
        PinnedShare(rail: 150, air: 160, transfers: 1, bps: 8_625),
        PinnedShare(rail: 195, air: 210, transfers: 0, bps: 8_050),
        PinnedShare(rail: 238, air: 235, transfers: 0, bps: 5_540),
        PinnedShare(rail: 238, air: 235, transfers: 2, bps: 3_440),
        PinnedShare(rail: 295, air: 175, transfers: 0, bps: 1_750),
        PinnedShare(rail: 295, air: 175, transfers: 3, bps: 1_500),
        PinnedShare(rail: 200, air: 165, transfers: 2, bps: 5_000),
        PinnedShare(rail: 400, air: 400, transfers: 0, bps: 1_667),
        PinnedShare(rail: 60, air: 400, transfers: 2, bps: 9_250),
    ]

    func testPinnedShares() {
        for pin in pinnedShares {
            XCTAssertEqual(
                MultiRegionDemandODEngine.railModeShareBps(railMinutes: pin.rail, airMinutes: pin.air, transferCount: pin.transfers), pin.bps,
                "\(pin.rail) min, air \(pin.air), \(pin.transfers) changes"
            )
        }
    }

    // MARK: Through trains and open regions

    func testAThroughTrainNeverCarriesFewer() {
        for pair in MultiRegionDemandODSpec.corridors {
            for day in DemandDayKind.allCases {
                let through = estimate(pair, day: day)
                let changing = estimate(pair, transfers: pair.transfersWithoutThroughService, day: day)
                XCTAssertGreaterThanOrEqual(through.railPassengers, changing.railPassengers, "\(pair.origin)→\(pair.destination)")
                XCTAssertGreaterThanOrEqual(through.railShareBps, changing.railShareBps)
                XCTAssertEqual(through.throughServiceGainBps, 0)
                XCTAssertEqual(changing.throughServiceGainBps, through.railShareBps - changing.railShareBps)
                XCTAssertEqual(changing.effectiveRailMinutes, pair.baselineShinkansenMinutes + 15 * pair.transfersWithoutThroughService)
            }
        }
    }

    func testThroughTrainsPayMostAtTheFourHourWall() throws {
        let tokyoSanyo = estimate(try corridor(.jpTokyo, .jpSanyo), transfers: 2)
        XCTAssertEqual(tokyoSanyo.railShareBps, 3_440)
        XCTAssertEqual(tokyoSanyo.throughServiceGainBps, 2_100, "changing at Nagoya and Shin-Osaka pushes Hiroshima past the wall")
        let tokyoKansai = estimate(try corridor(.jpTokyo, .jpKansai), transfers: 1)
        XCTAssertEqual(tokyoKansai.throughServiceGainBps, 125, "under three hours a change costs little")
        let tokyoFukuoka = estimate(try corridor(.jpTokyo, .fukuoka), transfers: 3)
        XCTAssertEqual(tokyoFukuoka.railShareBps, 1_500, "held at the floor")
        XCTAssertEqual(tokyoFukuoka.throughServiceGainBps, 250)
    }

    func testLockedRegionsDiscountOrSilenceTheCorridor() throws {
        let pair = try corridor(.jpTokyo, .jpKansai)
        let full = estimate(pair)
        XCTAssertEqual(full.access, .fullOD)
        XCTAssertEqual(full.totalTravellers, 60_000)
        XCTAssertEqual(full.railShareBps, 8_750)
        XCTAssertEqual(full.railPassengers, 52_500)

        let dormant = estimate(pair, unlocked: .nothingUnlocked)
        XCTAssertEqual(dormant.access, .dormant)
        XCTAssertEqual(dormant.railPassengers, 0)
        XCTAssertEqual(dormant.totalTravellers, 60_000, "the travellers are still there, by air")

        for mask in [RegionUnlockMask([.jpTokyo]), RegionUnlockMask([.jpKansai]), RegionUnlockMask([.jpTokyo, .jpKansai])] {
            let edge = estimate(pair, unlocked: mask)
            XCTAssertEqual(edge.access, .externalBoundary, "\(mask.regions)")
            XCTAssertEqual(edge.railPassengers, 52_500 * 3_000 / 10_000)
        }
        XCTAssertEqual(estimate(pair, unlocked: RegionUnlockMask([.jpTokyo, .jpKansai]).unlocking(.jpNagoya)).access, .fullOD)
        XCTAssertEqual(estimate(pair, unlocked: RegionUnlockMask([.jpNagoya])).access, .dormant, "a region between alone is not an end")

        for other in MultiRegionDemandODSpec.corridors {
            let none = estimate(other, unlocked: .nothingUnlocked).railPassengers
            let edge = estimate(other, unlocked: RegionUnlockMask([other.origin])).railPassengers
            let all = estimate(other).railPassengers
            XCTAssertEqual(none, 0)
            XCTAssertLessThanOrEqual(edge, all, "\(other.origin)→\(other.destination)")
            XCTAssertGreaterThan(all, 0)
        }
    }

    func testTheKindOfDayScalesTheTravellers() throws {
        let pair = try corridor(.jpTokyo, .jpKansai)
        XCTAssertEqual(estimate(pair, day: .weekendLeisure).totalTravellers, 55_200)
        XCTAssertEqual(estimate(pair, day: .weekendLeisure).railPassengers, 48_300)
        XCTAssertEqual(estimate(pair, day: .goldenWeekPeak).totalTravellers, 84_000)
        XCTAssertEqual(estimate(pair, day: .goldenWeekPeak).railPassengers, 73_500)
        XCTAssertEqual(MultiRegionDemandODSpec.hourlyProfiles.map(\.dayKind), DemandDayKind.allCases)
        XCTAssertEqual(MultiRegionDemandODSpec.hourlyProfiles.map(\.dayMultiplierPerTenThousand), [10_000, 9_200, 14_000])
    }

    // MARK: The hours of a day

    func testEveryProfileMakesTenThousandWithNoOneAtNight() {
        for kind in DemandDayKind.allCases {
            let weights = MultiRegionDemandODSpec.profile(for: kind).weightsBps
            XCTAssertEqual(weights.count, 24, "\(kind)")
            XCTAssertEqual(weights.reduce(0, +), 10_000, "\(kind)")
            XCTAssertEqual(Array(weights.prefix(6)), [0, 0, 0, 0, 0, 0], "\(kind): no Shinkansen 00:00–05:59")
            XCTAssertTrue(weights.allSatisfy { $0 >= 0 }, "\(kind)")
            XCTAssertTrue(weights.dropFirst(6).allSatisfy { $0 > 0 }, "\(kind): someone travels in every service hour")
        }
        let weekday = MultiRegionDemandODSpec.profile(for: .weekdayBusiness).weightsBps
        XCTAssertEqual(weekday[6..<12].max(), weekday[8], "business out at 07–09")
        XCTAssertEqual(weekday[12..<24].max(), weekday[18], "business home at 17–20")
        let weekend = MultiRegionDemandODSpec.profile(for: .weekendLeisure).weightsBps
        XCTAssertEqual(weekend[6..<12].max(), weekend[9], "leisure out at 08–11")
        XCTAssertEqual(weekend[12..<24].max(), weekend[17], "leisure back at 16–19")
    }

    func testTheLargestRemainderKeepsEveryTraveller() throws {
        let days: [Int64] = [
            0, 1, 2, 3, 5, 7, 11, 13, 17, 19, 23, 97, 101, 997, 7_919, 104_729, 123_457, 1_299_709, 15_485_863, 999_999_937,
            MultiRegionDemandODSpec.maximumDailyPassengers,
        ]
        for kind in DemandDayKind.allCases {
            let weights = MultiRegionDemandODSpec.profile(for: kind).weightsBps
            for daily in days {
                let schedule = try XCTUnwrap(MultiRegionDemandODEngine.distributeHourly(dailyPassengers: daily, dayKind: kind))
                XCTAssertEqual(schedule.dayKind, kind)
                XCTAssertEqual(schedule.dailyPassengers, daily)
                XCTAssertEqual(schedule.hourlyPassengers.count, 24)
                XCTAssertEqual(schedule.hourlyPassengers.reduce(0, +), daily, "\(kind), \(daily): every traveller once")
                XCTAssertEqual(Array(schedule.hourlyPassengers.prefix(6)), [0, 0, 0, 0, 0, 0], "\(kind), \(daily): no one at night")
                for (hour, passengers) in schedule.hourlyPassengers.enumerated() {
                    let exact = daily * Int64(weights[hour])
                    let lower = exact / 10_000
                    let upper = lower + (exact % 10_000 == 0 ? 0 : 1)
                    XCTAssertTrue((lower...upper).contains(passengers), "\(kind), \(daily), hour \(hour): \(passengers)")
                }
            }
        }
    }

    func testADayOutOfRangeHasNoSchedule() {
        XCTAssertNil(MultiRegionDemandODEngine.distributeHourly(dailyPassengers: -1, dayKind: .weekdayBusiness))
        XCTAssertNil(MultiRegionDemandODEngine.distributeHourly(dailyPassengers: MultiRegionDemandODSpec.maximumDailyPassengers + 1, dayKind: .weekdayBusiness))
        XCTAssertNil(MultiRegionDemandODEngine.distributeHourly(dailyPassengers: Int64.max, dayKind: .goldenWeekPeak))
    }

    private let pinnedSchedules: [PinnedSchedule] = [
        PinnedSchedule(.weekdayBusiness, 1, [0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        PinnedSchedule(.weekdayBusiness, 7, [0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 0, 0, 0, 0]),
        PinnedSchedule(.weekdayBusiness, 997, [0, 0, 0, 0, 0, 0, 35, 89, 94, 80, 55, 45, 40, 40, 45, 50, 60, 80, 84, 75, 50, 35, 25, 15]),
        PinnedSchedule(.weekdayBusiness, 123_457, [
            0, 0, 0, 0, 0, 0, 4_321, 11_111, 11_728, 9_877, 6_790, 5_556, 4_938, 4_938, 5_556, 6_173, 7_407, 9_877, 10_494, 9_259, 6_173, 4_321, 3_086, 1_852,
        ]),
        PinnedSchedule(.weekendLeisure, 7, [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0]),
        PinnedSchedule(.weekendLeisure, 997, [0, 0, 0, 0, 0, 0, 20, 45, 80, 94, 89, 80, 55, 45, 45, 55, 75, 84, 80, 65, 40, 25, 15, 5]),
        PinnedSchedule(.weekendLeisure, 123_457, [
            0, 0, 0, 0, 0, 0, 2_469, 5_556, 9_877, 11_728, 11_111, 9_877, 6_790, 5_556, 5_556, 6_790, 9_259, 10_494, 9_876, 8_025, 4_938, 3_086, 1_852, 617,
        ]),
        PinnedSchedule(.goldenWeekPeak, 7, [0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0]),
        PinnedSchedule(.goldenWeekPeak, 997, [0, 0, 0, 0, 0, 0, 40, 70, 79, 79, 74, 70, 65, 65, 65, 65, 70, 70, 65, 50, 35, 20, 10, 5]),
        PinnedSchedule(.goldenWeekPeak, 123_457, [
            0, 0, 0, 0, 0, 0, 4_938, 8_642, 9_876, 9_876, 9_259, 8_642, 8_025, 8_025, 8_025, 8_025, 8_642, 8_642, 8_025, 6_173, 4_321, 2_469, 1_235, 617,
        ]),
    ]

    func testPinnedSchedules() throws {
        for pin in pinnedSchedules {
            let schedule = try XCTUnwrap(MultiRegionDemandODEngine.distributeHourly(dailyPassengers: pin.daily, dayKind: pin.dayKind))
            XCTAssertEqual(schedule.hourlyPassengers, pin.hourly, "\(pin.dayKind), \(pin.daily)")
        }
    }

    // MARK: Portals

    func testPortalTrafficAddsUpTheFourShinkansenPortals() throws {
        let estimates = MultiRegionDemandODSpec.corridors.map { estimate($0) }
        let summaries = MultiRegionDemandODEngine.portalTrafficSummary(estimates: estimates)
        XCTAssertEqual(summaries.map(\.portalID), shinkansenPortals, "the catalog's order; Hokuriku is crossed by no corridor")

        for summary in summaries {
            let portal = try XCTUnwrap(BorderPortalCatalog.portal(id: summary.portalID))
            XCTAssertEqual(summary.fromRegion, portal.fromRegion)
            XCTAssertEqual(summary.toRegion, portal.toRegion)
            var east: Int64 = 0
            var west: Int64 = 0
            for estimate in estimates where estimate.portalPath.contains(summary.portalID) {
                let from = try XCTUnwrap(regions.firstIndex(of: estimate.origin))
                let to = try XCTUnwrap(regions.firstIndex(of: estimate.destination))
                if from < to { east += estimate.railPassengers } else { west += estimate.railPassengers }
            }
            XCTAssertEqual(summary.eastboundPassengers, east, summary.portalID)
            XCTAssertEqual(summary.westboundPassengers, west, summary.portalID)
            XCTAssertEqual(summary.eastboundPassengers, summary.westboundPassengers, "\(summary.portalID): the corridors are symmetric")
            XCTAssertEqual(summary.totalPassengers, east + west)
        }
        XCTAssertEqual(summaries.map(\.eastboundPassengers), [37_318, 62_946, 100_103, 103_796])

        let empty = MultiRegionDemandODEngine.portalTrafficSummary(estimates: [])
        XCTAssertEqual(empty.map(\.portalID), shinkansenPortals)
        XCTAssertTrue(empty.allSatisfy { $0.totalPassengers == 0 })

        let oneWay = MultiRegionDemandODEngine.portalTrafficSummary(estimates: [estimate(try corridor(.fukuoka, .jpTokyo))])
        XCTAssertEqual(oneWay.map(\.eastboundPassengers), [2_100, 2_100, 2_100, 2_100])
        XCTAssertEqual(oneWay.map(\.westboundPassengers), [0, 0, 0, 0])
    }

    // MARK: Determinism and coding

    func testTheSameArgumentsGiveTheSameAnswer() throws {
        func run() throws -> Data {
            let estimates = DemandDayKind.allCases.flatMap { day in
                MultiRegionDemandODSpec.corridors.flatMap { pair in
                    (0...2).map { estimate(pair, transfers: $0, day: day) }
                }
            }
            let schedules = estimates.compactMap { MultiRegionDemandODEngine.distributeHourly(dailyPassengers: $0.railPassengers, dayKind: $0.dayKind) }
            XCTAssertEqual(schedules.count, estimates.count)
            let summaries = MultiRegionDemandODEngine.portalTrafficSummary(estimates: estimates)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return try encoder.encode(estimates) + encoder.encode(schedules) + encoder.encode(summaries)
        }
        XCTAssertEqual(try run(), try run())
    }

    func testEveryValueReadsBackWhatItWrote() throws {
        try roundTrip(try corridor(.jpTokyo, .fukuoka))
        try roundTrip(RailAirShareCurve.standard)
        for profile in MultiRegionDemandODSpec.hourlyProfiles {
            try roundTrip(profile)
        }
        try roundTrip(try XCTUnwrap(MultiRegionDemandODEngine.distributeHourly(dailyPassengers: 123_457, dayKind: .weekendLeisure)))
        try roundTrip(RegionUnlockMask.fiveCorridorRegions)
        try roundTrip(RegionUnlockMask.nothingUnlocked)
        try roundTrip(estimate(try corridor(.jpSanyo, .jpTokyo), transfers: 2, unlocked: RegionUnlockMask([.jpSanyo]), day: .goldenWeekPeak))
        for summary in MultiRegionDemandODEngine.portalTrafficSummary(estimates: MultiRegionDemandODSpec.corridors.map { estimate($0) }) {
            try roundTrip(summary)
        }
        XCTAssertEqual(try decode([DemandDayKind].self, #"["weekdayBusiness","weekendLeisure","goldenWeekPeak"]"#), DemandDayKind.allCases)
    }

    func testDecodingRefusesWhatIsOutOfShape() throws {
        XCTAssertNoThrow(try decode(CorridorODPair.self, """
        {"origin":"jp-tokyo","destination":"jp-nagoya","baseDailyPassengers":1,"baselineShinkansenMinutes":95,\
        "baselineAirDoorToDoorMinutes":360,"portalPath":["portal-tokaido-east"]}
        """))
        XCTAssertThrowsError(try decode(CorridorODPair.self, """
        {"origin":"jp-tokyo","destination":"jp-tokyo","baseDailyPassengers":1,"baselineShinkansenMinutes":95,\
        "baselineAirDoorToDoorMinutes":360,"portalPath":["portal-tokaido-east"]}
        """), "one region at both ends")
        XCTAssertThrowsError(try decode(CorridorODPair.self, """
        {"origin":"jp-tokyo","destination":"jp-kansai","baseDailyPassengers":1,"baselineShinkansenMinutes":150,\
        "baselineAirDoorToDoorMinutes":160,"portalPath":["portal-tokaido-central","portal-tokaido-east"]}
        """), "portals out of order")
        XCTAssertThrowsError(try decode(CorridorODPair.self, """
        {"origin":"jp-tokyo","destination":"jp-nagoya","baseDailyPassengers":0,"baselineShinkansenMinutes":95,\
        "baselineAirDoorToDoorMinutes":360,"portalPath":["portal-tokaido-east"]}
        """), "no travellers")

        let night = (["1"] + Array(repeating: "0", count: 5) + ["9999"] + Array(repeating: "0", count: 17)).joined(separator: ",")
        XCTAssertThrowsError(try decode(HourlyWeightProfile.self, #"{"dayKind":"weekdayBusiness","dayMultiplierPerTenThousand":10000,"weightsBps":[\#(night)]}"#))
        let short = (Array(repeating: "0", count: 6) + Array(repeating: "500", count: 17)).joined(separator: ",")
        XCTAssertThrowsError(try decode(HourlyWeightProfile.self, #"{"dayKind":"weekdayBusiness","dayMultiplierPerTenThousand":10000,"weightsBps":[\#(short)]}"#))

        let hours = (Array(repeating: "0", count: 6) + ["10"] + Array(repeating: "0", count: 17)).joined(separator: ",")
        XCTAssertNoThrow(try decode(HourlyDemandSchedule.self, #"{"dayKind":"weekendLeisure","dailyPassengers":10,"hourlyPassengers":[\#(hours)]}"#))
        XCTAssertThrowsError(try decode(HourlyDemandSchedule.self, #"{"dayKind":"weekendLeisure","dailyPassengers":11,"hourlyPassengers":[\#(hours)]}"#))
        let atNight = (["10"] + Array(repeating: "0", count: 23)).joined(separator: ",")
        XCTAssertThrowsError(try decode(HourlyDemandSchedule.self, #"{"dayKind":"weekendLeisure","dailyPassengers":10,"hourlyPassengers":[\#(atNight)]}"#))

        XCTAssertEqual(try decode(RegionUnlockMask.self, #"{"regions":["jp-tokyo","fukuoka"]}"#), RegionUnlockMask([.fukuoka, .jpTokyo]))
        XCTAssertThrowsError(try decode(RegionUnlockMask.self, #"{"regions":["jp-tokyo","jp-tokyo"]}"#))

        XCTAssertThrowsError(try decode(RailAirShareCurve.self, """
        {"knots":[{"minutes":60,"bps":5000},{"minutes":180,"bps":6000}],"contestedFromMinutes":180,"transferPenaltyMinutes":15,\
        "airAdjustmentBpsPerMinute":20,"airAdjustmentCapBps":1000}
        """), "a share that rises")
        XCTAssertThrowsError(try decode(RailAirShareCurve.self, """
        {"knots":[{"minutes":60,"bps":9500},{"minutes":420,"bps":0}],"contestedFromMinutes":180,"transferPenaltyMinutes":15,\
        "airAdjustmentBpsPerMinute":20,"airAdjustmentCapBps":1000}
        """), "a floor of zero")

        XCTAssertThrowsError(try decode(CorridorDemandEstimate.self, """
        {"origin":"jp-tokyo","destination":"jp-kansai","dayKind":"weekdayBusiness","access":"fullOD","actualRailMinutes":150,\
        "transferCount":0,"effectiveRailMinutes":150,"railShareBps":8750,"throughServiceGainBps":0,"totalTravellers":100,\
        "railPassengers":101,"portalPath":["portal-tokaido-east","portal-tokaido-central"]}
        """), "more by train than in all")
        XCTAssertThrowsError(try decode(CorridorDemandEstimate.self, """
        {"origin":"jp-tokyo","destination":"jp-kansai","dayKind":"weekdayBusiness","access":"dormant","actualRailMinutes":150,\
        "transferCount":0,"effectiveRailMinutes":150,"railShareBps":8750,"throughServiceGainBps":0,"totalTravellers":100,\
        "railPassengers":1,"portalPath":["portal-tokaido-east","portal-tokaido-central"]}
        """), "someone on a dormant corridor")

        XCTAssertThrowsError(try decode(PortalTrafficSummary.self, """
        {"portalID":"portal-kanmon","fromRegion":"fukuoka","toRegion":"jp-sanyo","eastboundPassengers":-1,"westboundPassengers":0}
        """))
    }
}
