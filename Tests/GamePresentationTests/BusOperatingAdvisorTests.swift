import XCTest
import GameCore
@testable import GamePresentation

/// Decision 1409: BusOperatingAdvisor, BusOperatingProfile, ClearanceCheck.
final class BusOperatingAdvisorTests: XCTestCase {
    private func profile(_ kind: BusVehicleKind) -> BusOperatingProfile {
        BusOperatingProfile.profile(for: .existing(kind))
    }

    private func planned(_ kind: PlannedDoubleDeckerKind) -> BusOperatingProfile {
        BusOperatingProfile.profile(for: .planned(kind))
    }

    // MARK: Profiles

    func testEveryExistingKindReadsGameCore() {
        for kind in BusVehicleKind.allCases {
            let subject = profile(kind)
            XCTAssertEqual(subject.vehicle, .existing(kind))
            XCTAssertEqual(subject.seats, kind.seats, "\(kind)")
            XCTAssertEqual(subject.capacity, kind.capacity, "\(kind)")
            XCTAssertGreaterThanOrEqual(subject.standing, 0, "\(kind)")
            XCTAssertEqual(subject.costPerKilometre.total, kind.costPerKilometre, "\(kind)")
            XCTAssertTrue((280...360).contains(subject.heightCentimetres), "\(kind) \(subject.heightCentimetres)")
        }
    }

    func testAllListsEveryVehicleOnce() {
        let all = BusOperatingProfile.all
        XCTAssertEqual(all.count, BusVehicleKind.allCases.count + PlannedDoubleDeckerKind.allCases.count)
        XCTAssertEqual(all.count, 8)
        XCTAssertEqual(Set(all.map(\.vehicle)).count, all.count)
        XCTAssertEqual(all.map(\.vehicle), BusOperatingVehicle.allCases)
    }

    func testPlannedDoubleDeckers() {
        let diesel = planned(.doubleDecker)
        XCTAssertEqual(diesel.heightCentimetres, 440)
        XCTAssertEqual(diesel.seats, 85)
        XCTAssertEqual(diesel.capacity, 130)
        XCTAssertEqual(diesel.costPerKilometre.total, Money(7_800))
        XCTAssertEqual(diesel.costCoefficientPerMille, 1_300)
        XCTAssertEqual(diesel.dwellFactorPerMille, 1_100)

        let electric = planned(.doubleDeckerElectric)
        XCTAssertEqual(electric.heightCentimetres, 430)
        XCTAssertEqual(electric.seats, 82)
        XCTAssertEqual(electric.capacity, 120)
        XCTAssertEqual(electric.costPerKilometre.total, Money(6_150))
        XCTAssertEqual(electric.costCoefficientPerMille, 1_025)
        XCTAssertTrue(electric.energy.isElectric)
        XCTAssertLessThan(electric.capacity, diesel.capacity, "the battery takes places")

        let openTop = planned(.openTopSightseeing)
        XCTAssertEqual(openTop.heightCentimetres, 400)
        XCTAssertEqual(openTop.seats, 56)
        XCTAssertEqual(openTop.standing, 0)
        XCTAssertEqual(openTop.dwellFactorPerMille, 1_800)

        for kind in PlannedDoubleDeckerKind.allCases {
            let subject = planned(kind)
            XCTAssertGreaterThan(subject.capacity, BusVehicleKind.coach.capacity, "\(kind)")
            XCTAssertLessThan(subject.capacity, BusVehicleKind.articulated.capacity, "\(kind)")
            XCTAssertGreaterThan(subject.heightCentimetres, profile(.coach).heightCentimetres, "\(kind)")
            XCTAssertTrue(subject.depreciationInRunningCost, "\(kind)")
        }
    }

    func testElectricRunningCostLeavesOutThePurchase() {
        let electric = profile(.electric)
        XCTAssertFalse(electric.depreciationInRunningCost)
        XCTAssertEqual(electric.costPerKilometre.depreciation, .zero)
        XCTAssertEqual(electric.costCoefficientPerMille, 750)
        XCTAssertGreaterThan(BusVehicleKind.electric.price, BusVehicleKind.standard.price)
        for kind in BusVehicleKind.allCases where kind != .electric {
            XCTAssertTrue(profile(kind).depreciationInRunningCost, "\(kind)")
        }
    }

    func testCostCoefficients() {
        XCTAssertEqual(profile(.minibus).costCoefficientPerMille, 600)
        XCTAssertEqual(profile(.standard).costCoefficientPerMille, 1_000)
        XCTAssertEqual(profile(.articulated).costCoefficientPerMille, 1_600)
        XCTAssertEqual(profile(.coach).costCoefficientPerMille, 1_200)
        // One driver however big the bus.
        XCTAssertEqual(planned(.doubleDecker).costPerKilometre.driver, profile(.standard).costPerKilometre.driver)
    }

    // MARK: Clearance

    func testDoubleDeckerAgainstEachRegion() {
        let doubleDecker = planned(.doubleDecker)
        let expected: [BusClearanceRegion: ClearanceCheck.Outcome] = [
            .hongKong: .clear,
            .taiwanDoubleDecker: .clear,
            .taiwanOpenTopOrExpressway: .exceedsStatutoryLimit,
            .japanGeneralRoad: .exceedsStatutoryLimit,
            .japanDesignatedRoad: .exceedsStatutoryLimit,
        ]
        XCTAssertEqual(Set(expected.keys), Set(BusClearanceRegion.allCases))
        for (region, outcome) in expected {
            let check = ClearanceCheck(profile: doubleDecker, region: region)
            XCTAssertEqual(check.outcome, outcome, "\(region)")
            XCTAssertEqual(check.isPermitted, outcome == .clear, "\(region)")
        }
        XCTAssertEqual(ClearanceCheck(profile: doubleDecker, region: .hongKong).marginCentimetres, 20)
        XCTAssertEqual(ClearanceCheck(profile: doubleDecker, region: .taiwanDoubleDecker).marginCentimetres, 0)
        XCTAssertEqual(ClearanceCheck(profile: doubleDecker, region: .taiwanOpenTopOrExpressway).marginCentimetres, -40)
        XCTAssertEqual(ClearanceCheck(profile: doubleDecker, region: .japanGeneralRoad).marginCentimetres, -60)
        XCTAssertEqual(ClearanceCheck(profile: doubleDecker, region: .japanDesignatedRoad).marginCentimetres, -30)
    }

    func testStatutoryLimits() {
        XCTAssertEqual(BusClearanceRegion.hongKong.statutoryLimitCentimetres, 460)
        XCTAssertEqual(BusClearanceRegion.taiwanDoubleDecker.statutoryLimitCentimetres, 440)
        XCTAssertEqual(BusClearanceRegion.taiwanOpenTopOrExpressway.statutoryLimitCentimetres, 400)
        XCTAssertEqual(BusClearanceRegion.japanGeneralRoad.statutoryLimitCentimetres, 380)
        XCTAssertEqual(BusClearanceRegion.japanDesignatedRoad.statutoryLimitCentimetres, 410)
    }

    func testBridgeOf420Centimetres() {
        let doubleDecker = ClearanceCheck(profile: planned(.doubleDecker), region: .taiwanDoubleDecker, structureClearanceCentimetres: 420)
        XCTAssertEqual(doubleDecker.outcome, .exceedsStructureClearance)
        XCTAssertEqual(doubleDecker.structureMarginCentimetres, -20)
        XCTAssertFalse(doubleDecker.isPermitted)

        let openTop = ClearanceCheck(profile: planned(.openTopSightseeing), region: .taiwanOpenTopOrExpressway, structureClearanceCentimetres: 420)
        XCTAssertEqual(openTop.outcome, .clear)
        XCTAssertEqual(openTop.structureMarginCentimetres, 20)
        XCTAssertEqual(openTop.marginCentimetres, 0)
        XCTAssertTrue(openTop.isPermitted)

        let tight = ClearanceCheck(profile: planned(.openTopSightseeing), region: .taiwanOpenTopOrExpressway, structureClearanceCentimetres: 419)
        XCTAssertEqual(tight.outcome, .tightMargin)
        XCTAssertTrue(tight.isPermitted)
    }

    func testStatutoryLimitComesBeforeTheStructure() {
        let check = ClearanceCheck(vehicleHeightCentimetres: 440, region: .japanGeneralRoad, structureClearanceCentimetres: 400)
        XCTAssertEqual(check.outcome, .exceedsStatutoryLimit)
        XCTAssertEqual(check.marginCentimetres, -60)
        XCTAssertNil(ClearanceCheck(vehicleHeightCentimetres: 328, region: .japanGeneralRoad).structureMarginCentimetres)
    }

    func testEverySingleDeckerPassesJapansGeneralRoad() {
        for kind in BusVehicleKind.allCases {
            XCTAssertEqual(ClearanceCheck(profile: profile(kind), region: .japanGeneralRoad).outcome, .clear, "\(kind)")
        }
    }

    // MARK: Dwell

    func testDwellExamples() {
        let standard = BusOperatingAdvisor.dwell(profile(.standard), boarding: 10, alighting: 5, onBoard: 30)
        XCTAssertFalse(standard.crowded)
        XCTAssertEqual(standard.doorMilliseconds, 4_000)
        XCTAssertEqual(standard.passengerMilliseconds, 41_250)
        XCTAssertEqual(standard.totalMilliseconds, 45_250)
        XCTAssertEqual(standard.totalSeconds, 46)

        let crowded = BusOperatingAdvisor.dwell(profile(.standard), boarding: 10, alighting: 5, onBoard: 40)
        XCTAssertTrue(crowded.crowded)
        XCTAssertEqual(crowded.totalMilliseconds, 52_750)

        XCTAssertEqual(BusOperatingAdvisor.dwell(planned(.doubleDecker), boarding: 10, alighting: 5, onBoard: 30).totalMilliseconds, 49_375)
        XCTAssertEqual(BusOperatingAdvisor.dwell(planned(.openTopSightseeing), boarding: 10, alighting: 5, onBoard: 30).totalMilliseconds, 78_250)
        XCTAssertEqual(BusOperatingAdvisor.dwell(profile(.articulated), boarding: 10, alighting: 5, onBoard: 30).totalMilliseconds, 40_094)
    }

    func testCrowdingThreshold() {
        // 140% of a standard bus's 26 seats is 36.4 riders.
        XCTAssertFalse(BusOperatingAdvisor.dwell(profile(.standard), boarding: 1, alighting: 0, onBoard: 36).crowded)
        XCTAssertTrue(BusOperatingAdvisor.dwell(profile(.standard), boarding: 1, alighting: 0, onBoard: 37).crowded)
        // Nobody stands on the open-top bus, so it is never crowded.
        XCTAssertFalse(BusOperatingAdvisor.dwell(planned(.openTopSightseeing), boarding: 1, alighting: 0, onBoard: 1_000).crowded)
    }

    func testDwellRisesWithRidersCrowdingAndFactor() {
        for profile in BusOperatingProfile.all {
            var last: Int64 = -1
            for riders in 0...profile.capacity {
                let time = BusOperatingAdvisor.dwell(profile, boarding: riders, alighting: 0, onBoard: 0).totalMilliseconds
                XCTAssertGreaterThan(time, last, "\(profile.vehicle) \(riders)")
                last = time
            }
            let calm = BusOperatingAdvisor.dwell(profile, boarding: 10, alighting: 10, onBoard: 0)
            let full = BusOperatingAdvisor.dwell(profile, boarding: 10, alighting: 10, onBoard: profile.capacity)
            XCTAssertGreaterThanOrEqual(full.totalMilliseconds, calm.totalMilliseconds, "\(profile.vehicle)")
            if full.crowded {
                XCTAssertGreaterThan(full.totalMilliseconds, calm.totalMilliseconds, "\(profile.vehicle)")
            }
        }
        let order = [profile(.articulated), profile(.standard), planned(.doubleDecker), profile(.minibus), profile(.coach), planned(.openTopSightseeing)]
        let times = order.map { BusOperatingAdvisor.dwell($0, boarding: 20, alighting: 20, onBoard: 0).totalMilliseconds }
        XCTAssertEqual(times, times.sorted())
        XCTAssertEqual(Set(times).count, times.count)
    }

    func testDwellHoldsCountsWithinCapacity() {
        let huge = BusOperatingAdvisor.dwell(planned(.openTopSightseeing), boarding: .max, alighting: .max, onBoard: .max)
        let full = BusOperatingAdvisor.dwell(planned(.openTopSightseeing), boarding: 56, alighting: 56, onBoard: 56)
        XCTAssertEqual(huge, full)
        XCTAssertEqual(full.totalMilliseconds, 558_400)
        let none = BusOperatingAdvisor.dwell(profile(.standard), boarding: -5, alighting: .min, onBoard: -1)
        XCTAssertEqual(none.totalMilliseconds, 4_000)
    }

    // MARK: Daily cost

    func testDailyEstimateMatchesGameCoresSum() {
        let estimate = BusOperatingAdvisor.dailyEstimate(profile(.standard), routeMetres: 12_345, dailyDepartures: 37, buses: 4)
        XCTAssertEqual(estimate.fleetMetres, 913_530)
        XCTAssertEqual(estimate.metresPerBus, 228_382)
        XCTAssertEqual(estimate.total, Money((37 * 2 * 12_345 * BusVehicleKind.standard.costPerKilometre.amount + 500) / 1_000))
        XCTAssertEqual(estimate.total, Money(5_481_180))
        XCTAssertEqual(estimate.energy, Money(1_096_236))
        XCTAssertEqual(estimate.maintenance, Money(730_824))
        XCTAssertEqual(estimate.depreciation, Money(639_471))
        XCTAssertEqual(estimate.driver, Money(3_014_649))
        XCTAssertEqual(estimate.energyUse, 411_089)
    }

    func testDailyEstimateRoundsIntoTheDriver() {
        let estimate = BusOperatingAdvisor.dailyEstimate(planned(.doubleDeckerElectric), routeMetres: 1_237, dailyDepartures: 3, buses: 2)
        XCTAssertEqual(estimate.fleetMetres, 7_422)
        XCTAssertEqual(estimate.metresPerBus, 3_711)
        XCTAssertEqual(estimate.total, Money(45_645))
        XCTAssertEqual(estimate.energy, Money(7_422))
        XCTAssertEqual(estimate.maintenance, Money(4_453))
        XCTAssertEqual(estimate.depreciation, Money(9_277))
        XCTAssertEqual(estimate.driver, Money(24_493))
        XCTAssertEqual(estimate.energyUse, 10_020)
    }

    func testDailyPartsAlwaysAddUp() {
        for profile in BusOperatingProfile.all {
            for metres: Int64 in [0, 1, 7, 999, 1_237, 12_345, 48_001] {
                for departures: Int64 in [0, 1, 3, 37, 120] {
                    let e = BusOperatingAdvisor.dailyEstimate(profile, routeMetres: metres, dailyDepartures: departures, buses: 3)
                    XCTAssertEqual(e.energy.amount + e.maintenance.amount + e.driver.amount + e.depreciation.amount, e.total.amount,
                                   "\(profile.vehicle) \(metres) \(departures)")
                    XCTAssertGreaterThanOrEqual(e.driver.amount, 0)
                    XCTAssertEqual(e.total.amount, (departures * 2 * metres * profile.costPerKilometre.total.amount + 500) / 1_000)
                }
            }
        }
        let empty = BusOperatingAdvisor.dailyEstimate(profile(.standard), routeMetres: -10, dailyDepartures: 5, buses: 0)
        XCTAssertEqual(empty.total, .zero)
        XCTAssertEqual(empty.metresPerBus, 0)
    }
}
