import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1407: one aircraft's legs in a row: the turnaround each size
/// needs, how a late arrival carries to the next legs, and whether each
/// take-off and landing keeps its airport's hours.
final class AirRotationAdvisoryTests: XCTestCase {
    typealias Advisory = AirRotationAdvisory
    typealias Leg = AirRotationAdvisory.RotationLeg
    typealias Window = AirRotationAdvisory.AirportOperatingWindow

    // MARK: Turnaround profiles

    func testEverySizeHasAProfileWhoseShortestTurnFitsTheScheduledOne() {
        for size in AircraftSize.allCases {
            let profile = Advisory.TurnaroundProfile.of(size)
            XCTAssertEqual(profile.size, size)
            XCTAssertGreaterThan(profile.minimumMinutes, 0, "\(size)")
            XCTAssertLessThanOrEqual(profile.minimumMinutes, profile.minimumFullServiceMinutes, "\(size)")
            XCTAssertLessThanOrEqual(profile.minimumFullServiceMinutes, profile.scheduledMinutes, "\(size)")
            XCTAssertEqual(profile.minimumMinutes(for: .quick), profile.minimumMinutes)
            XCTAssertEqual(profile.minimumMinutes(for: .full), profile.minimumFullServiceMinutes)
        }
        let table = AircraftSize.allCases.map { size -> [Int64] in
            let profile = Advisory.TurnaroundProfile.of(size)
            return [profile.minimumMinutes, profile.minimumFullServiceMinutes, profile.scheduledMinutes,
                    profile.slackMinutes(), profile.slackMinutes(for: .full)]
        }
        XCTAssertEqual(table, [[15, 15, 20, 5, 5], [20, 20, 30, 10, 10], [25, 38, 45, 20, 7], [34, 62, 90, 56, 28]])
    }

    func testTheNarrowBodysScheduledTurnIsGameCoresTurnaround() {
        XCTAssertEqual(Advisory.TurnaroundProfile.of(.narrowBody).scheduledMinutes, AirRoute.turnaroundMinutes)
        // The ground minutes are part of each flight, not slack.
        XCTAssertEqual(AirRoute.groundMinutes, 30)
    }

    // MARK: Delay carried and absorbed

    func testOneTurnAbsorbsUpToItsSlack() {
        XCTAssertEqual(Advisory.propagatedDelay(arrivalDelayMinutes: 15, scheduledTurnMinutes: 45, minimumTurnMinutes: 25), 0)
        XCTAssertEqual(Advisory.propagatedDelay(arrivalDelayMinutes: 20, scheduledTurnMinutes: 45, minimumTurnMinutes: 25), 0)
        XCTAssertEqual(Advisory.propagatedDelay(arrivalDelayMinutes: 35, scheduledTurnMinutes: 45, minimumTurnMinutes: 25), 15)
        XCTAssertEqual(Advisory.propagatedDelay(arrivalDelayMinutes: -10, scheduledTurnMinutes: 45, minimumTurnMinutes: 25), 0)
        // A turn shorter than the shortest makes its shortfall late.
        XCTAssertEqual(Advisory.propagatedDelay(arrivalDelayMinutes: 0, scheduledTurnMinutes: 20, minimumTurnMinutes: 25), 5)
    }

    /// Songshan, Penghu and back to Penghu, 45-minute turns of a
    /// narrow-body (shortest 25, slack 20).
    private let threeLegs = [
        Leg(origin: "tsa", destination: "mzg", departureMinute: 480, arrivalMinute: 530),
        Leg(origin: "mzg", destination: "tsa", departureMinute: 575, arrivalMinute: 625),
        Leg(origin: "tsa", destination: "mzg", departureMinute: 670, arrivalMinute: 720),
    ]

    func testThreeLegsCarryThirtyFiveMinutesAsFifteenThenNone() {
        let result = Advisory.evaluateRotation(threeLegs, size: .narrowBody, initialDelayMinutes: 35)
        XCTAssertEqual(result.legs.map(\.departureDelayMinutes), [35, 15, 0])
        XCTAssertEqual(result.legs.map(\.arrivalDelayMinutes), [35, 15, 0])
        XCTAssertEqual(result.legs.map(\.scheduledTurnMinutes), [0, 45, 45])
        XCTAssertEqual(result.legs.map(\.absorbedMinutes), [0, 20, 15])
        XCTAssertEqual(result.totalAbsorbedMinutes, 35)
        XCTAssertEqual(result.finalArrivalDelayMinutes, 0)
        XCTAssertEqual(result.legs.map(\.actualDepartureMinute), [515, 590, 670])
        XCTAssertEqual(result.issues, [])
        XCTAssertTrue(result.isFeasible)
    }

    func testFifteenMinutesLateIsAbsorbedByTheFirstTurn() {
        let result = Advisory.evaluateRotation(threeLegs, size: .narrowBody, initialDelayMinutes: 15)
        XCTAssertEqual(result.legs.map(\.departureDelayMinutes), [15, 0, 0])
        XCTAssertEqual(result.totalAbsorbedMinutes, 15)
    }

    func testALegsOwnDelayAddsToItsArrival() {
        var legs = threeLegs
        legs[1] = Leg(origin: "mzg", destination: "tsa", departureMinute: 575, arrivalMinute: 625, addedDelayMinutes: 30)
        let result = Advisory.evaluateRotation(legs, size: .narrowBody)
        XCTAssertEqual(result.legs.map(\.departureDelayMinutes), [0, 0, 10])
        XCTAssertEqual(result.legs.map(\.arrivalDelayMinutes), [0, 30, 10])
    }

    func testAFullServiceTurnLeavesLessSlack() {
        let result = Advisory.evaluateRotation(threeLegs, size: .narrowBody, service: .full, initialDelayMinutes: 20)
        XCTAssertEqual(result.legs.map(\.departureDelayMinutes), [20, 13, 6])
        XCTAssertEqual(result.legs.map(\.minimumTurnMinutes), [0, 38, 38])
    }

    func testWideBodyAndCommuterSlack() {
        let wide = [
            Leg(origin: "hkg", destination: "tpe", departureMinute: 600, arrivalMinute: 700),
            Leg(origin: "tpe", destination: "hkg", departureMinute: 790, arrivalMinute: 890),
        ]
        XCTAssertEqual(Advisory.evaluateRotation(wide, size: .wideBody, initialDelayMinutes: 60).legs.map(\.departureDelayMinutes), [60, 4])
        XCTAssertEqual(Advisory.evaluateRotation(wide, size: .wideBody, service: .full, initialDelayMinutes: 60).legs.map(\.departureDelayMinutes), [60, 32])
        let commuter = [
            Leg(origin: "ttt", destination: "kyd", departureMinute: 480, arrivalMinute: 510),
            Leg(origin: "kyd", destination: "ttt", departureMinute: 530, arrivalMinute: 560),
        ]
        let result = Advisory.evaluateRotation(commuter, size: .commuter, initialDelayMinutes: 12)
        XCTAssertEqual(result.legs.map(\.departureDelayMinutes), [12, 7])
        XCTAssertEqual(result.issues, [])
    }

    // MARK: Turns that cannot be flown

    func testATurnShorterThanTheShortestCannotBeFlown() {
        let legs = [
            Leg(origin: "tsa", destination: "mzg", departureMinute: 480, arrivalMinute: 530),
            Leg(origin: "mzg", destination: "tsa", departureMinute: 550, arrivalMinute: 600),
        ]
        let result = Advisory.evaluateRotation(legs, size: .narrowBody)
        XCTAssertEqual(result.issues, [.infeasibleTurnaround(leg: 1, scheduledMinutes: 20, minimumMinutes: 25)])
        XCTAssertEqual(result.legs.map(\.departureDelayMinutes), [0, 5])
        XCTAssertFalse(result.isFeasible)
    }

    func testATurnOfJustTheShortestHasNoBuffer() {
        let legs = [
            Leg(origin: "tsa", destination: "mzg", departureMinute: 480, arrivalMinute: 530),
            Leg(origin: "mzg", destination: "tsa", departureMinute: 555, arrivalMinute: 605),
        ]
        let result = Advisory.evaluateRotation(legs, size: .narrowBody, initialDelayMinutes: 12)
        XCTAssertEqual(result.issues, [.noBuffer(leg: 1)])
        XCTAssertEqual(result.legs.map(\.departureDelayMinutes), [12, 12])
        XCTAssertTrue(result.isFeasible)
    }

    func testALegThatDoesNotLeaveWhereTheLastLandedIsDisconnected() {
        let legs = [
            Leg(origin: "tsa", destination: "mzg", departureMinute: 480, arrivalMinute: 530),
            Leg(origin: "khh", destination: "mzg", departureMinute: 600, arrivalMinute: 650),
        ]
        let result = Advisory.evaluateRotation(legs, size: .narrowBody)
        XCTAssertEqual(result.issues, [.disconnectedAirport(leg: 1, arrivedAt: "mzg", departsFrom: "khh")])
        XCTAssertFalse(result.isFeasible)
    }

    func testUnknownAirportsAndBackwardTimesAreReported() {
        let result = Advisory.evaluateRotation([Leg(origin: "tsa", destination: "nrt", departureMinute: 600, arrivalMinute: 590)], size: .narrowBody)
        XCTAssertEqual(result.issues, [.invalidTimes(leg: 0), .unknownAirport(leg: 0, key: "nrt")])
        XCTAssertFalse(result.isFeasible)
        XCTAssertEqual(Advisory.evaluateRotation([], size: .regional).issues, [])
    }

    // MARK: Airport hours

    func testALateLandingAfterSongshansCurfewBreachesIt() {
        let leg = Leg(origin: "rmq", destination: "tsa", departureMinute: 1_300, arrivalMinute: 1_350)
        let result = Advisory.evaluateRotation([leg], size: .narrowBody, initialDelayMinutes: 40)
        XCTAssertEqual(result.issues, [.curfewBreach(leg: 0, airport: "tsa", phase: .arrival, minuteOfDay: 1_390,
                                                     minutesPastClose: 10, minutesBeforeOpen: 410)])
        XCTAssertFalse(result.isFeasible)
    }

    func testALateLandingPastMidnightBreachesKaohsiungsCurfew() {
        let leg = Leg(origin: "hkg", destination: "khh", departureMinute: 1_300, arrivalMinute: 1_420)
        let late = Advisory.evaluateRotation([leg], size: .narrowBody, initialDelayMinutes: 35)
        XCTAssertEqual(late.legs[0].actualArrivalMinute, 1_455)
        XCTAssertEqual(late.issues, [.curfewBreach(leg: 0, airport: "khh", phase: .arrival, minuteOfDay: 15,
                                                   minutesPastClose: 15, minutesBeforeOpen: 375)])
        // On time it lands twenty minutes before the curfew: too thin.
        let onTime = Advisory.evaluateRotation([leg], size: .narrowBody)
        XCTAssertEqual(onTime.issues, [.thinCurfewMargin(leg: 0, airport: "khh", minutesBeforeClose: 20)])
        XCTAssertTrue(onTime.isFeasible)
    }

    func testKaohsiungOpensAtHalfPastSixOnTheSecondDay() {
        let early = Leg(origin: "khh", destination: "hkg", departureMinute: 1_800, arrivalMinute: 1_900)
        XCTAssertEqual(Advisory.evaluateRotation([early], size: .narrowBody).issues,
                       [.curfewBreach(leg: 0, airport: "khh", phase: .departure, minuteOfDay: 360,
                                      minutesPastClose: 360, minutesBeforeOpen: 30)])
        let open = Leg(origin: "khh", destination: "hkg", departureMinute: 1_830, arrivalMinute: 1_930)
        XCTAssertEqual(Advisory.evaluateRotation([open], size: .narrowBody).issues, [])
    }

    func testHongKongsNightIsQuietButOpen() {
        let leg = Leg(origin: "khh", destination: "hkg", departureMinute: 1_350, arrivalMinute: 1_450)
        let result = Advisory.evaluateRotation([leg], size: .narrowBody)
        XCTAssertEqual(result.issues, [.quietHours(leg: 0, airport: "hkg", phase: .arrival, minuteOfDay: 10)])
        XCTAssertTrue(result.isFeasible)
    }

    func testTheWindowsBoundsAreAllowed() throws {
        let songshan = try XCTUnwrap(Window.of("tsa"))
        XCTAssertTrue(songshan.allows(360))
        XCTAssertTrue(songshan.allows(1_380))
        XCTAssertFalse(songshan.allows(1_381))
        XCTAssertFalse(songshan.allows(359))
        let kaohsiung = try XCTUnwrap(Window.of("khh"))
        XCTAssertTrue(kaohsiung.allows(1_440))
        XCTAssertTrue(kaohsiung.allows(2_880))
        XCTAssertFalse(kaohsiung.allows(1_441))
        XCTAssertTrue(try XCTUnwrap(Window.of("hkg")).allows(-1))
    }

    // MARK: The catalogue

    func testEveryCatalogueAirportHasItsHours() {
        let places = AirportCatalog.places + AirportCatalog.overseasPlaces
        XCTAssertEqual(Window.all.map(\.key), places.map(\.key))
        for (window, place) in zip(Window.all, places) {
            XCTAssertEqual(window.catalogFirstHour, place.firstHour, place.key)
            XCTAssertEqual(window.catalogLastHour, place.lastHour, place.key)
            XCTAssertGreaterThanOrEqual(window.openMinute, Int64(place.firstHour) * 60, place.key)
            XCTAssertLessThanOrEqual(window.closeMinute, Int64(place.lastHour) * 60, place.key)
            XCTAssertLessThan(window.openMinute, window.closeMinute, place.key)
            if Window.refinedMinutes[place.key] == nil {
                XCTAssertEqual(window.openMinute, Int64(place.firstHour) * 60, place.key)
                XCTAssertEqual(window.closeMinute, Int64(place.lastHour) * 60, place.key)
            }
            XCTAssertEqual(Window.of(place.key), window)
        }
        let keys = Set(places.map(\.key))
        XCTAssertTrue(Set(Window.refinedMinutes.keys).isSubset(of: keys))
        XCTAssertTrue(Set(Window.quietMinutes.keys).isSubset(of: keys))
        XCTAssertEqual(Window.all.filter(\.isAllDay).map(\.key), ["tpe1", "tpe2", "hkg", "kkj", "kix"])
        XCTAssertEqual(Window.all.filter { $0.quietHours != nil }.map(\.key), ["hkg"])
        XCTAssertTrue(Window.all.filter { $0.quietHours != nil }.allSatisfy(\.isAllDay))
    }

    func testKaohsiungsCurfewEndsAtHalfPastSixAndTaoyuanAnswersForBothTerminals() throws {
        let kaohsiung = try XCTUnwrap(Window.of("khh"))
        XCTAssertEqual(kaohsiung.catalogFirstHour, 6)
        XCTAssertEqual(kaohsiung.openMinute, 390)
        XCTAssertEqual(kaohsiung.closeMinute, 1_440)
        XCTAssertEqual(Window.of("tpe"), Window.of("tpe1"))
        XCTAssertNil(Window.of("nrt"))
    }
}
