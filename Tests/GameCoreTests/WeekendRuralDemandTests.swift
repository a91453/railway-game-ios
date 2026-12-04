import XCTest
@testable import GameCore

final class WeekendRuralDemandTests: XCTestCase {
    func testLegacyDayCurveIsUnchangedWhenRefinedOff() {
        XCTAssertEqual(StationDemand.dayCurve(weekday: 5, tidal: false, holiday: false, refined: false), StationDemand.dayShape)
        XCTAssertEqual(StationDemand.dayCurve(weekday: 6, tidal: false, holiday: false, refined: false), StationDemand.weekendShape)
        XCTAssertEqual(StationDemand.dayCurve(weekday: 0, tidal: true, holiday: false, refined: false), StationDemand.tidalWeekendShape)
    }

    func testFridayEveningExtensionAndSaturdayVsSundaySplit() {
        let mon = StationDemand.dayCurve(weekday: 1, tidal: true, holiday: false, refined: true)
        let fri = StationDemand.dayCurve(weekday: 5, tidal: true, holiday: false, refined: true)
        let sat = StationDemand.dayCurve(weekday: 6, tidal: true, holiday: false, refined: true)
        let sun = StationDemand.dayCurve(weekday: 0, tidal: true, holiday: false, refined: true)

        // Friday matches Monday during morning rush (07-09) and extends 19-23.
        XCTAssertEqual(fri[8], mon[8])
        for h in 19...23 {
            XCTAssertGreaterThan(fri[h], mon[h], "Friday hour \(h) should exceed Monday")
        }

        // Saturday retail/night-market evening exceeds Sunday evening wind-down.
        for h in 19...23 {
            XCTAssertGreaterThan(sat[h], sun[h], "Saturday hour \(h) should exceed Sunday")
        }
        // Sunday midday remains vibrant (Asian retail open).
        XCTAssertGreaterThan(sun[13], 1_800)
    }

    func testRuralPOIBonusCompensatesSmallTownsWithoutAffectingCities() {
        let ruralTemple = LandDemand.Share(residents: 60, leisureJobs: 120)
        XCTAssertGreaterThan(ruralTemple.ruralPOIBonus, 0)
        XCTAssertLessThanOrEqual(ruralTemple.ruralPOIBonus, 120)

        let ruralPureResidential = LandDemand.Share(residents: 150)
        XCTAssertEqual(ruralPureResidential.ruralPOIBonus, 0)

        let urbanStation = LandDemand.Share(residents: 800, shopJobs: 400, leisureJobs: 200)
        XCTAssertEqual(urbanStation.ruralPOIBonus, 0)
    }

    func testHourlyDistributionPreservesExactTotalTrips() {
        let home = StationDemand(kind: .residential, dailyTrips: 2_000, homeShare: 900)
        let shop = StationDemand(kind: .shopping, dailyTrips: 2_000, homeShare: 200)
        for wd in [0, 1, 5, 6] {
            let hours = GameWorld.hourly(
                1_234, from: home, to: shop, weekend: wd == 0 || wd == 6,
                tidal: true, weekday: wd, holiday: false, refined: true
            )
            XCTAssertEqual(hours.count, 24)
            XCTAssertEqual(hours.reduce(0, +), 1_234)
        }
    }
}
