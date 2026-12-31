import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// AIRPORT-TV-SPOTTER: unit tests for overseas airport coverage in AirCollection,
/// 4×7 original livery spotting collection & persistence, unified flight cards,
/// and Airport TV Spotter auto-rotation logic.
final class AirSpotterTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "AirSpotterTests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func state(
        field: Int32 = 1,
        hours: Int64 = 10,
        landing: Bool = true,
        index: Int = 0,
        kind: Map3DAircraft.Kind = .narrowJet,
        phase: Map3DAircraft.Phase = .approach,
        airport: Int? = 0,
        livery: Int = 0
    ) -> Map3DAircraft.State {
        Map3DAircraft.State(
            flight: .init(field: field, hours: hours, landing: landing, index: index),
            kind: kind,
            phase: phase,
            airport: airport,
            livery: livery
        )
    }

    private func syntheticField() -> Map3DAircraft.Laid.Field {
        var field = Map3DAircraft.Laid.Field(
            seed: 11,
            airports: [0],
            stands: (0..<24).map {
                .init(nose: Map3DPoint(400 + Float($0) * 60, 0, 300), forward: Map3DPoint(0, 0, 1), room: 57)
            },
            runways: [.init(a: Map3DPoint(0, 0, 0), b: Map3DPoint(3_000, 0, 0), length: 3_000)],
            wide: 0.3,
            propeller: 0.2
        )
        field.layTaxiways([
            [Map3DPoint(1_800, 0, 0), Map3DPoint(1_800, 0, 200), Map3DPoint(600, 0, 200), Map3DPoint(100, 0, 200), Map3DPoint(100, 0, 0)],
            [Map3DPoint(1_800, 0, 200), Map3DPoint(2_900, 0, 200)],
        ])
        return field
    }

    // MARK: - Overseas airports coverage

    func testOverseasAirportsAreCoveredInAirCollection() {
        // Explicit four overseas regions called out in AIRPORT-TV-SPOTTER.
        XCTAssertEqual(AirCollection.kinds(forAirportKey: "hkg"), [.narrowJet, .wideJet, .longHaulWide])
        XCTAssertEqual(AirCollection.kinds(forAirportKey: "fuk"), [.regional70, .regionalJet100, .narrowJet, .wideJet])
        XCTAssertEqual(AirCollection.kinds(forAirportKey: "koj"), [.regional70, .regionalJet100, .narrowJet, .wideJet])
        XCTAssertEqual(AirCollection.kinds(forAirportKey: "rvn"), [.regional70, .regionalJet100, .narrowJet])

        XCTAssertEqual(AirCollection.kinds(atAirportNamed: "香港國際機場"), [.narrowJet, .wideJet, .longHaulWide])
        XCTAssertEqual(AirCollection.kinds(atAirportNamed: "福岡機場"), [.regional70, .regionalJet100, .narrowJet, .wideJet])
        XCTAssertEqual(AirCollection.kinds(atAirportNamed: "鹿兒島機場"), [.regional70, .regionalJet100, .narrowJet, .wideJet])
        XCTAssertEqual(AirCollection.kinds(atAirportNamed: "羅瓦涅米機場"), [.regional70, .regionalJet100, .narrowJet])

        // Every overseas airport in AirportCatalog has at least one aircraft kind.
        for place in AirportCatalog.overseasPlaces {
            let kinds = AirCollection.kinds(atAirportNamed: place.chinese)
            XCTAssertFalse(kinds.isEmpty, "Missing AirCollection.airportKeys entry for \(place.key) (\(place.chinese))")
        }
    }

    // MARK: - Original liveries palette

    func testOriginalLiveriesMatchMap3DAircraftPalette() {
        XCTAssertEqual(AirLivery.all.count, 7)
        XCTAssertEqual(AirLivery.hexColors.map(Map3DColor.rgb), Map3DAircraft.liveries)

        // Wrapping works for negative and out-of-range indices.
        XCTAssertEqual(AirLivery.from(index: 0).index, 0)
        XCTAssertEqual(AirLivery.from(index: 7).index, 0)
        XCTAssertEqual(AirLivery.from(index: -1).index, 6)
        XCTAssertEqual(AirLivery.from(index: Map3DAircraft.companyLivery).index, 3)

        for language in [DisplayLanguage.english, .traditionalChinese] {
            let names = AirLivery.all.map { $0.name(in: language) }
            XCTAssertEqual(Set(names).count, 7, "Every livery has a distinct name")
            XCTAssertTrue(names.allSatisfy { !$0.isEmpty })
        }
    }

    // MARK: - Spotted livery collection (6 × 7 = 42)

    func testSpottedLiveryCollectionCountsAndCompletes() {
        XCTAssertEqual(AirSpotterCollection.totalCombinations, 42)
        var collection = AirSpotterCollection()
        XCTAssertEqual(collection.count, 0)
        XCTAssertFalse(collection.isComplete)
        XCTAssertEqual(collection.progressFraction, 0, accuracy: 0.0001)

        // First sighting is new; duplicate sighting is ignored.
        XCTAssertTrue(collection.record(kind: .narrowJet, livery: 0))
        XCTAssertFalse(collection.record(kind: .narrowJet, livery: 0))
        XCTAssertFalse(collection.record(kind: .narrowJet, livery: 7), "wraps to livery 0")
        XCTAssertEqual(collection.count, 1)
        XCTAssertEqual(collection.spottedCount(for: .narrowJet), 1)
        XCTAssertEqual(collection.spottedCount(for: .wideJet), 0)
        XCTAssertTrue(collection.isSpotted(kind: .narrowJet, livery: 0))
        XCTAssertFalse(collection.isSpotted(kind: .narrowJet, livery: 1))

        // Festive Santa sleigh flights are never counted as commercial liveries.
        let santaState = Map3DAircraft.State(flight: .init(santa: 1), kind: .commuter19, phase: .approach, airport: nil, livery: 2)
        XCTAssertFalse(collection.record(santaState))
        XCTAssertEqual(collection.count, 1)

        // Record all 6 kinds × 7 colours -> 42 / 42 complete.
        for kind in Map3DAircraft.Kind.allCases {
            for index in 0..<AirLivery.all.count {
                collection.record(kind: kind, livery: index)
            }
            XCTAssertEqual(collection.spottedCount(for: kind), 7)
        }
        XCTAssertEqual(collection.count, 42)
        XCTAssertTrue(collection.isComplete)
        XCTAssertEqual(collection.progressFraction, 1.0, accuracy: 0.0001)
        XCTAssertEqual(collection.progressText(in: .traditionalChinese), "已目擊 42 / 42 款塗裝")
        XCTAssertEqual(collection.progressText(in: .english), "Spotted 42 / 42 liveries")
    }

    func testSpottedLiveryStorePersistsInUserDefaults() {
        XCTAssertEqual(AirSpotterStore.load(from: defaults).count, 0)

        let first = state(kind: .wideJet, phase: .takeOffRoll, livery: 4)
        let r1 = AirSpotterStore.record(first, in: defaults)
        XCTAssertTrue(r1.isNew)
        XCTAssertEqual(r1.collection.count, 1)

        let r2 = AirSpotterStore.record(first, in: defaults)
        XCTAssertFalse(r2.isNew)
        XCTAssertEqual(r2.collection.count, 1)

        let second = state(index: 1, kind: .regional70, phase: .taxiOut, livery: 2)
        let r3 = AirSpotterStore.record(second, in: defaults)
        XCTAssertTrue(r3.isNew)
        XCTAssertEqual(r3.collection.count, 2)

        // Reloading from UserDefaults keeps both sightings and ignores bad tokens.
        defaults.set(["wideJet.4", "regional70.2", "invalidToken", "narrowJet.99"], forKey: AirSpotterStore.defaultsKey)
        let loaded = AirSpotterStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertTrue(loaded.isSpotted(kind: .wideJet, livery: 4))
        XCTAssertTrue(loaded.isSpotted(kind: .regional70, livery: 2))

        AirSpotterStore.reset(in: defaults)
        XCTAssertEqual(AirSpotterStore.load(from: defaults).count, 0)
    }

    // MARK: - Unified flight card

    func testFlightCardShowsAircraftLiveryPhaseAndAirport() {
        let world = ScreenshotScene.airportWorld(in: .traditionalChinese)
        let sample = state(landing: false, kind: .wideJet, phase: .takeOffRoll, airport: 0, livery: 4)
        let zh = AircraftFlightCard.make(from: sample, in: world, language: .traditionalChinese, isNewSighting: true, spottedCount: 3)
        XCTAssertEqual(zh.aircraftName, "廣體噴射客機")
        XCTAssertEqual(zh.livery?.index, 4)
        XCTAssertEqual(zh.liveryName, "夕陽橘")
        XCTAssertEqual(zh.shortPhaseText, "起飛")
        XCTAssertEqual(zh.phaseText, "起飛中")
        XCTAssertEqual(zh.airportName, world.airports[0].title(in: .traditionalChinese))
        XCTAssertEqual(zh.movementText, "起飛離場")
        XCTAssertTrue(zh.isNewSighting)
        XCTAssertEqual(zh.spottedCount, 3)
        XCTAssertEqual(zh.totalLiveries, 42)

        let en = AircraftFlightCard.make(from: sample, in: world, language: .english, isNewSighting: false, spottedCount: 3)
        XCTAssertEqual(en.aircraftName, "Wide-body jet")
        XCTAssertEqual(en.liveryName, "Sunset Amber")
        XCTAssertEqual(en.shortPhaseText, "Takeoff")
        XCTAssertEqual(en.airportName, world.airports[0].title(in: .english))
        XCTAssertEqual(en.movementText, "Departure")

        // Santa's sleigh shows Rovaniemi Airport and no commercial livery.
        let santa = Map3DAircraft.State(flight: .init(santa: 2, home: true), kind: .commuter19, phase: .approach, airport: nil)
        let santaCard = AircraftFlightCard.make(from: santa, in: world, language: .traditionalChinese)
        XCTAssertNil(santaCard.livery)
        XCTAssertEqual(santaCard.airportName, "羅瓦涅米機場")
    }

    // MARK: - Airport TV Spotter rotation logic

    func testSpotterTVPrioritizesRunwayActionAndRotatesAfterDwell() {
        let taxi = state(index: 0, kind: .regional70, phase: .taxiOut, livery: 1)
        let takeoff = state(index: 1, kind: .wideJet, phase: .takeOffRoll, livery: 4)
        let approach = state(index: 2, kind: .narrowJet, phase: .approach, livery: 0)
        let parked = state(index: 3, kind: .commuter19, phase: .parked, livery: 5)
        let candidates = [taxi, parked, approach, takeoff]

        var tv = AirSpotterTV(dwellSeconds: 10)
        XCTAssertEqual(tv.step(by: 5, candidates: candidates), .inactive)

        // Start picks the highest-priority active flight (takeOffRoll), ignoring parked.
        let first = tv.start(candidates: candidates)
        XCTAssertEqual(first?.flight, takeoff.flight)
        XCTAssertTrue(tv.isActive)

        // Before dwell expires, stays on the same flight.
        XCTAssertEqual(tv.step(by: 4, candidates: candidates), .stay(takeoff))
        XCTAssertEqual(tv.step(by: 5, candidates: candidates), .stay(takeoff))

        // At dwell (10 s total), rotates to the next highest-priority unseen flight (approach).
        XCTAssertEqual(tv.step(by: 1, candidates: candidates), .switchTo(approach))
        XCTAssertEqual(tv.currentFlight, approach.flight)

        // After another 10 s, rotates to the remaining unseen active flight (taxi), never parked.
        XCTAssertEqual(tv.step(by: 10, candidates: candidates), .switchTo(taxi))
        XCTAssertEqual(tv.currentFlight, taxi.flight)

        // Once all 3 active flights were visited, wraps cleanly without staying stuck on taxi.
        let wrapped = tv.step(by: 10, candidates: candidates)
        XCTAssertEqual(wrapped, .switchTo(takeoff))
    }

    func testSpotterTVSwitchesImmediatelyWhenFollowedFlightLeaves() {
        let landing = state(index: 0, phase: .landingRoll)
        let departing = state(index: 1, phase: .taxiOut)

        var tv = AirSpotterTV(dwellSeconds: 20)
        XCTAssertEqual(tv.start(candidates: [landing, departing])?.flight, landing.flight)

        // Current flight parked/disappeared before dwell -> switches immediately!
        XCTAssertEqual(tv.step(by: 1, candidates: [departing]), .switchTo(departing))
        XCTAssertEqual(tv.currentFlight, departing.flight)

        // Single remaining candidate stays stable past dwell (no flicker).
        XCTAssertEqual(tv.step(by: 25, candidates: [departing]), .stay(departing))
        XCTAssertEqual(tv.currentFlight, departing.flight)

        // All flights gone -> waiting; when one appears later -> locks on immediately.
        XCTAssertEqual(tv.step(by: 1, candidates: []), .waiting)
        XCTAssertNil(tv.currentFlight)
        XCTAssertEqual(tv.step(by: 1, candidates: [landing]), .switchTo(landing))
    }

    func testSpotterTVManualNextAndStop() {
        let a = state(index: 0, phase: .takeOffRoll)
        let b = state(index: 1, phase: .approach)
        var tv = AirSpotterTV(dwellSeconds: 30)

        XCTAssertEqual(tv.start(candidates: [a, b])?.flight, a.flight)
        XCTAssertEqual(tv.nextFlight(candidates: [a, b])?.flight, b.flight)
        XCTAssertEqual(tv.nextFlight(candidates: [a, b])?.flight, a.flight)

        tv.stop()
        XCTAssertFalse(tv.isActive)
        XCTAssertNil(tv.currentFlight)
        XCTAssertNil(tv.nextFlight(candidates: [a, b]))
        XCTAssertEqual(tv.step(by: 10, candidates: [a, b]), .inactive)
    }

    // MARK: - Integration with Map3DAircraft.Laid

    func testLaidFollowableAircraftListsActiveFlightsWithLiveries() throws {
        let field = syntheticField()
        let laid = Map3DAircraft.Laid(fields: [field])
        let traffic = Map3DAircraft.Traffic(
            day: 0,
            landings: [Array(repeating: 4, count: 24)],
            takeOffs: [Array(repeating: 4, count: 24)]
        )
        let flight = try XCTUnwrap(Map3DAircraft.Laid.flights(of: field, day: 0, hour: 10, traffic: traffic).first)
        let second = flight.time + 2

        let active = laid.followableAircraft(second: second, traffic: traffic)
        XCTAssertFalse(active.isEmpty)
        for item in active {
            XCTAssertTrue(Map3DAircraft.canFollow(item.drawn))
            XCTAssertEqual(item.state.livery, item.drawn.livery)
            XCTAssertTrue((0..<AirLivery.all.count).contains(AirLivery.from(index: item.state.livery).index))
        }
        // Reduce Motion (still) yields no followable aircraft.
        XCTAssertTrue(laid.followableAircraft(second: second, traffic: traffic, still: true).isEmpty)
        XCTAssertTrue(laid.followableAircraft(second: second, traffic: nil).isEmpty)

        // Feeds directly into AirSpotterTV.
        var tv = AirSpotterTV(dwellSeconds: 15)
        let picked = tv.start(candidates: active.map(\.state))
        XCTAssertEqual(picked?.flight, active.first?.flight)
    }
}
