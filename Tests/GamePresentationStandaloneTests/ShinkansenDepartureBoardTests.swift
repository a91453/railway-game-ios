import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1490: the Tokaido–Sanyo Shinkansen corridor's LED departure
/// board (``ShinkansenDepartureBoardEngine``, `ShinkansenDepartureBoardSpec.swift`).
final class ShinkansenDepartureBoardTests: XCTestCase {
    private typealias Engine = ShinkansenDepartureBoardEngine

    private func makeRun(
        _ serviceClass: ShinkansenServiceClass, _ number: Int, _ direction: ShinkansenDirection,
        from origin: String, at minute: Int, day: Int = 0, delay: Int = 0,
        file: StaticString = #filePath, line: UInt = #line
    ) -> ShinkansenScheduledRun {
        guard let run = ShinkansenScheduledRun(
            serviceClass: serviceClass, trainNumber: number, direction: direction, originStationID: origin,
            serviceDay: day, departureMinuteOfDay: minute, delaySeconds: delay)
        else {
            XCTFail("\(serviceClass) \(number) is not a valid run", file: file, line: line)
            fatalError("invalid fixture run")
        }
        return run
    }

    /// The morning of the board tests: every class both ways, Nozomi 3
    /// fifteen minutes late.
    private var morning: [ShinkansenScheduledRun] {
        [
            makeRun(.nozomi, 1, .westbound, from: "tokyo", at: 6 * 60),
            makeRun(.hikari, 501, .westbound, from: "tokyo", at: 6 * 60 + 3),
            makeRun(.kodama, 701, .westbound, from: "tokyo", at: 6 * 60 + 6),
            makeRun(.nozomi, 61, .westbound, from: "tokyo", at: 6 * 60 + 10),
            makeRun(.nozomi, 3, .westbound, from: "tokyo", at: 6 * 60 + 20, delay: 900),
            makeRun(.hikari, 581, .westbound, from: "tokyo", at: 6 * 60 + 33),
            makeRun(.mizuho, 601, .westbound, from: "shin-osaka", at: 6 * 60),
            makeRun(.kodama, 831, .westbound, from: "shin-osaka", at: 6 * 60 + 5),
            makeRun(.sakura, 541, .westbound, from: "shin-osaka", at: 6 * 60 + 15),
            makeRun(.nozomi, 2, .eastbound, from: "hakata", at: 6 * 60),
            makeRun(.kodama, 830, .eastbound, from: "hakata", at: 6 * 60 + 5),
            makeRun(.mizuho, 600, .eastbound, from: "hakata", at: 6 * 60 + 10),
            makeRun(.sakura, 540, .eastbound, from: "hakata", at: 6 * 60 + 30),
            makeRun(.hikari, 500, .eastbound, from: "shin-osaka", at: 6 * 60),
            makeRun(.kodama, 700, .eastbound, from: "shin-osaka", at: 6 * 60 + 2),
            makeRun(.nozomi, 200, .eastbound, from: "shin-osaka", at: 6 * 60 + 9),
            makeRun(.nozomi, 60, .eastbound, from: "hiroshima", at: 6 * 60 + 5),
        ]
    }

    private func board(
        _ station: String, _ direction: ShinkansenDirection, now: Int = 0, limit: Int = 20,
        runs: [ShinkansenScheduledRun]? = nil, language: ShinkansenBoardLanguage = .ja
    ) -> [ShinkansenBoardRow] {
        Engine.buildDepartureBoard(atStationID: station, direction: direction, nowSeconds: now,
                                   runs: runs ?? morning, limit: limit, language: language)
    }

    private func name(_ id: String, _ language: ShinkansenBoardLanguage) -> String {
        ShinkansenCorridor.node(id: id)?.name.text(in: language) ?? "?"
    }

    // MARK: - Corridor

    func testCorridorHas35StationsInOrderInDecision1245sRegions() {
        let nodes = ShinkansenCorridor.nodes
        XCTAssertEqual(nodes.count, 35)
        XCTAssertEqual(Set(nodes.map(\.id)).count, 35)
        XCTAssertEqual(nodes.first?.id, "tokyo")
        XCTAssertEqual(nodes.last?.id, "hakata")
        XCTAssertEqual(ShinkansenCorridor.shinOsakaIndex, 16)
        XCTAssertEqual(nodes.first?.operatingMetres, 0)
        XCTAssertEqual(nodes[16].operatingMetres, 552_600)
        XCTAssertEqual(nodes.last?.operatingMetres, 1_174_900)
        for (east, west) in zip(nodes, nodes.dropFirst()) {
            XCTAssertLessThan(east.operatingMetres, west.operatingMetres, "\(east.id) → \(west.id)")
        }
        let expected: [String: RegionID] = [
            "atami": .jpTokyo, "mishima": .jpNagoya, "gifu-hashima": .jpNagoya, "maibara": .jpKansai,
            "shin-osaka": .jpKansai, "shin-kobe": .jpKansai, "nishi-akashi": .jpSanyo, "hiroshima": .jpSanyo,
            "shin-iwakuni": .fukuoka, "hakata": .fukuoka,
        ]
        for (id, region) in expected {
            XCTAssertEqual(ShinkansenCorridor.node(id: id)?.region, region, id)
        }
        var order: [RegionID] = []
        for node in nodes where order.last != node.region { order.append(node.region) }
        XCTAssertEqual(order, [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka])
        XCTAssertTrue(nodes.allSatisfy(\.region.isJapanRegion))
    }

    func testPortalMarksMatchTheBorderPortalCatalog() {
        let marks = ShinkansenCorridor.portalMarks
        XCTAssertEqual(marks.map(\.portalID),
                       ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"])
        for mark in marks {
            guard let portal = BorderPortalCatalog.portal(id: mark.portalID),
                  let east = ShinkansenCorridor.index(of: mark.eastNodeID),
                  let west = ShinkansenCorridor.index(of: mark.westNodeID)
            else { return XCTFail("\(mark.portalID) does not resolve") }
            let nodes = ShinkansenCorridor.nodes
            XCTAssertEqual(west, east + 1, mark.portalID)
            XCTAssertNotEqual(nodes[east].region, nodes[west].region, mark.portalID)
            XCTAssertTrue(portal.connects(nodes[east].region, nodes[west].region), mark.portalID)
            XCTAssertTrue(portal.systemIDs.contains("tokaidoshinkansen") || portal.systemIDs.contains("sanyoshinkansen"))
            XCTAssertGreaterThan(mark.operatingMetres, nodes[east].operatingMetres, mark.portalID)
            XCTAssertLessThan(mark.operatingMetres, nodes[west].operatingMetres, mark.portalID)
        }
        // Every change of region along the corridor has its mark.
        let changes = zip(ShinkansenCorridor.nodes, ShinkansenCorridor.nodes.dropFirst())
            .filter { $0.0.region != $0.1.region }
            .map { $0.0.id }
        XCTAssertEqual(changes, marks.map(\.eastNodeID))
    }

    func testSegmentRunSecondsAreTheStandardSpeeds() {
        let seconds = ShinkansenCorridor.segmentRunSeconds
        XCTAssertEqual(seconds.count, 34)
        XCTAssertTrue(seconds.allSatisfy { $0 > 0 })
        XCTAssertEqual(seconds[0], 188) // Tokyo–Shinagawa, 6.8 km at 130 km/h
        XCTAssertEqual(seconds[33], 849) // Kokura–Hakata, 67.2 km at 285 km/h
    }

    // MARK: - Train numbers and templates

    func testWestboundIsOddAndEastboundEven() {
        XCTAssertTrue(Engine.validateTrainNumberParity(trainNumber: 1, direction: .westbound))
        XCTAssertTrue(Engine.validateTrainNumberParity(trainNumber: 2, direction: .eastbound))
        XCTAssertFalse(Engine.validateTrainNumberParity(trainNumber: 2, direction: .westbound))
        XCTAssertFalse(Engine.validateTrainNumberParity(trainNumber: 1, direction: .eastbound))
        XCTAssertFalse(Engine.validateTrainNumberParity(trainNumber: 0, direction: .eastbound))
        XCTAssertFalse(Engine.validateTrainNumberParity(trainNumber: -1, direction: .westbound))
        XCTAssertNil(ShinkansenScheduledRun(serviceClass: .nozomi, trainNumber: 2, direction: .westbound,
                                            departureMinuteOfDay: 360))
        XCTAssertNil(ShinkansenScheduledRun(serviceClass: .sakura, trainNumber: 541, direction: .eastbound,
                                            departureMinuteOfDay: 360))
        XCTAssertNotNil(ShinkansenScheduledRun(serviceClass: .sakura, trainNumber: 540, direction: .eastbound,
                                               departureMinuteOfDay: 360))
    }

    func testTemplatesCoverEachClassWithoutOverlap() {
        for serviceClass in ShinkansenServiceClass.allCases {
            let templates = ShinkansenTrainTemplate.all.filter { $0.serviceClass == serviceClass }
            XCTAssertFalse(templates.isEmpty, "\(serviceClass)")
            let ranges = templates.flatMap(\.numberRanges)
            for (i, a) in ranges.enumerated() {
                for b in ranges[(i + 1)...] { XCTAssertFalse(a.overlaps(b), "\(serviceClass) \(a) \(b)") }
            }
        }
        for template in ShinkansenTrainTemplate.all {
            let indices = template.stopIDs.compactMap(ShinkansenCorridor.index(of:))
            XCTAssertEqual(indices.count, template.stopIDs.count, template.id)
            XCTAssertEqual(indices, indices.sorted(), template.id)
            XCTAssertEqual(Set(indices).count, indices.count, template.id)
            XCTAssertEqual(template.westThroughDestination != nil,
                           template.serviceClass == .mizuho || template.serviceClass == .sakura, template.id)
        }
        let cars = { (c: ShinkansenServiceClass, n: Int) in ShinkansenTrainTemplate.resolve(serviceClass: c, trainNumber: n)?.carCount }
        XCTAssertEqual(cars(.nozomi, 1), 16)
        XCTAssertEqual(cars(.nozomi, 199), 16)
        XCTAssertEqual(cars(.hikari, 501), 16)
        XCTAssertEqual(cars(.kodama, 701), 16)
        XCTAssertEqual(cars(.kodama, 831), 8)
        XCTAssertEqual(cars(.mizuho, 601), 8)
        XCTAssertEqual(cars(.sakura, 541), 8)
        XCTAssertEqual(ShinkansenTrainTemplate.resolve(serviceClass: .nozomi, trainNumber: 61)?.stopIDs.last, "hiroshima")
        XCTAssertEqual(ShinkansenTrainTemplate.resolve(serviceClass: .hikari, trainNumber: 581)?.stopIDs.last, "okayama")
        XCTAssertNil(ShinkansenTrainTemplate.resolve(serviceClass: .nozomi, trainNumber: 301))
        XCTAssertNil(ShinkansenTrainTemplate.resolve(serviceClass: .kodama, trainNumber: 801))
        XCTAssertNil(ShinkansenTrainTemplate.resolve(serviceClass: .mizuho, trainNumber: 621))
    }

    func testRunRejectsOutOfRangeValues() {
        func make(_ origin: String? = nil, day: Int = 0, minute: Int = 360, delay: Int = 0) -> ShinkansenScheduledRun? {
            ShinkansenScheduledRun(serviceClass: .nozomi, trainNumber: 1, direction: .westbound, originStationID: origin,
                                   serviceDay: day, departureMinuteOfDay: minute, delaySeconds: delay)
        }
        XCTAssertEqual(make()?.originStationID, "tokyo")
        XCTAssertNotNil(make("nagoya"))
        XCTAssertNil(make(minute: 1_440))
        XCTAssertNil(make(minute: -1))
        XCTAssertNil(make(delay: -1))
        XCTAssertNil(make(day: -1))
        XCTAssertNil(make("odawara")) // not a Nozomi stop
        XCTAssertNil(make("hakata")) // its last stop
        XCTAssertNil(make("kagoshima-chuo")) // not in the corridor
        XCTAssertEqual(make(delay: 60)?.withDelay(120)?.delaySeconds, 120)
        XCTAssertNil(make()?.withDelay(-5))
    }

    // MARK: - Run times and portals

    func testNozomi1TokyoToHakata() throws {
        let estimate = try XCTUnwrap(Engine.estimateStopTimes(for: makeRun(.nozomi, 1, .westbound, from: "tokyo", at: 360)))
        XCTAssertEqual(estimate.stops.map(\.stationID), [
            "tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka",
            "shin-kobe", "okayama", "hiroshima", "kokura", "hakata",
        ])
        XCTAssertNil(estimate.stops.first?.scheduledArrivalSeconds)
        XCTAssertEqual(estimate.stops.first?.scheduledDepartureSeconds, 21_600)
        XCTAssertEqual(estimate.stops[5].scheduledDepartureSeconds, 30_541) // Shin-Osaka 08:29
        XCTAssertEqual(estimate.stops.last?.scheduledArrivalSeconds, 39_093) // Hakata 10:51
        XCTAssertEqual(estimate.stops.last?.isLastStop, true)
        let times = estimate.stops.flatMap { [$0.scheduledArrivalSeconds, $0.scheduledDepartureSeconds].compactMap { $0 } }
        XCTAssertEqual(times, times.sorted())
        XCTAssertEqual(Set(times).count, times.count)

        XCTAssertEqual(estimate.portalCrossings.map(\.portalID),
                       ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"])
        XCTAssertEqual(estimate.portalCrossings.map(\.scheduledSeconds), [23_876, 28_611, 31_256, 35_798])
        XCTAssertEqual(estimate.portalCrossings.map(\.fromRegion), [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo])
        XCTAssertEqual(estimate.portalCrossings.map(\.toRegion), [.jpNagoya, .jpKansai, .jpSanyo, .fukuoka])
        // Each crossing falls between the stops either side of it.
        let bounds: [(String, String)] = [("shin-yokohama", "nagoya"), ("nagoya", "kyoto"),
                                          ("shin-kobe", "okayama"), ("hiroshima", "kokura")]
        for (crossing, (before, after)) in zip(estimate.portalCrossings, bounds) {
            let left = try XCTUnwrap(estimate.stops.first { $0.stationID == before }?.scheduledDepartureSeconds)
            let right = try XCTUnwrap(estimate.stops.first { $0.stationID == after }?.scheduledArrivalSeconds)
            XCTAssertGreaterThan(crossing.scheduledSeconds, left, crossing.portalID)
            XCTAssertLessThan(crossing.scheduledSeconds, right, crossing.portalID)
            XCTAssertEqual(crossing.expectedSeconds, crossing.scheduledSeconds)
            let portal = try XCTUnwrap(BorderPortalCatalog.portal(id: crossing.portalID))
            XCTAssertTrue(portal.connects(crossing.fromRegion, crossing.toRegion))
        }
    }

    func testEastboundRunsTheSameTimesBackwards() throws {
        let down = try XCTUnwrap(Engine.estimateStopTimes(for: makeRun(.nozomi, 1, .westbound, from: "tokyo", at: 360)))
        let up = try XCTUnwrap(Engine.estimateStopTimes(for: makeRun(.nozomi, 2, .eastbound, from: "hakata", at: 360)))
        XCTAssertEqual(up.stops.map(\.stationID), Array(down.stops.map(\.stationID).reversed()))
        XCTAssertEqual(up.stops.last?.scheduledArrivalSeconds, 39_093)
        XCTAssertEqual(up.portalCrossings.map(\.portalID),
                       ["portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east"])
        XCTAssertEqual(up.portalCrossings.map(\.toRegion), [.jpSanyo, .jpKansai, .jpNagoya, .jpTokyo])
    }

    func testDelayMovesEveryTimeByTheSameSeconds() throws {
        let onTime = makeRun(.sakura, 541, .westbound, from: "shin-osaka", at: 375)
        let plain = try XCTUnwrap(Engine.estimateStopTimes(for: onTime))
        let late = try XCTUnwrap(Engine.estimateStopTimes(for: onTime, delaySeconds: 420))
        XCTAssertNil(Engine.estimateStopTimes(for: onTime, delaySeconds: -1))
        XCTAssertEqual(late.stops.map(\.scheduledDepartureSeconds), plain.stops.map(\.scheduledDepartureSeconds))
        for stop in late.stops {
            XCTAssertEqual(stop.expectedArrivalSeconds, stop.scheduledArrivalSeconds.map { $0 + 420 })
            XCTAssertEqual(stop.expectedDepartureSeconds, stop.scheduledDepartureSeconds.map { $0 + 420 })
        }
        XCTAssertEqual(late.portalCrossings.map(\.expectedSeconds), plain.portalCrossings.map { $0.scheduledSeconds + 420 })
        XCTAssertEqual(late.portalCrossings.map(\.portalID), ["portal-sanyo-kansai", "portal-kanmon"])
        // The run's own delay is what the one-argument form reads.
        let delayed = try XCTUnwrap(onTime.withDelay(420))
        XCTAssertEqual(Engine.estimateStopTimes(for: delayed), late.withRun(delayed))
    }

    func testSakuraLeavesHakataForKagoshimaChuoAndWrapsPastMidnight() throws {
        let night = makeRun(.sakura, 541, .westbound, from: "shin-osaka", at: 23 * 60 + 30)
        let estimate = try XCTUnwrap(Engine.estimateStopTimes(for: night))
        let hakata = try XCTUnwrap(estimate.stops.last)
        XCTAssertEqual(hakata.stationID, "hakata")
        XCTAssertEqual(hakata.scheduledArrivalSeconds, 93_752)
        XCTAssertEqual(hakata.scheduledDepartureSeconds, 93_872) // two minutes, decision 1066
        XCTAssertFalse(hakata.isLastStop)
        XCTAssertEqual(Engine.hhmm(93_752), "02:02")
        XCTAssertEqual(Engine.hhmm(86_400), "00:00")
        XCTAssertEqual(Engine.hhmm(-60), "23:59")

        let rows = board("hakata", .westbound, now: 93_000, runs: [night], language: .zhHant)
        XCTAssertEqual(rows.map(\.trainNumber), [541])
        XCTAssertEqual(rows.first?.departureHHMM, "02:04")
        XCTAssertEqual(rows.first?.destinationDisplayName, "鹿兒島中央")
        XCTAssertEqual(rows.first?.callingAtDisplayList, ["鹿兒島中央"])
        XCTAssertEqual(rows.first?.crossesRegions, [])
    }

    func testRemainingStopsDropThosePassed() throws {
        let estimate = try XCTUnwrap(Engine.estimateStopTimes(for: makeRun(.nozomi, 1, .westbound, from: "tokyo", at: 360)))
        XCTAssertEqual(estimate.remainingStops(nowSeconds: 0).count, 11)
        let rest = estimate.remainingStops(nowSeconds: 30_000) // after Kyoto, before Shin-Osaka leaves
        XCTAssertEqual(rest.map(\.stationID), ["shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"])
        XCTAssertEqual(estimate.remainingStops(nowSeconds: 39_093).map(\.stationID), ["hakata"])
        XCTAssertEqual(estimate.remainingStops(nowSeconds: 39_094), [])
    }

    // MARK: - Boards at six hubs

    func testBoardOrderAtSixHubs() {
        let westbound: [String: [Int]] = [
            "tokyo": [1, 501, 701, 61, 581, 3],
            "nagoya": [1, 61, 501, 3, 581, 701],
            "shin-osaka": [601, 831, 541, 1, 61, 3, 581],
            "okayama": [601, 541, 831, 1, 61, 3],
            "hiroshima": [601, 541, 831, 1, 3],
            "hakata": [601, 541],
        ]
        let eastbound: [String: [Int]] = [
            "tokyo": [],
            "nagoya": [500, 200, 700, 60, 2],
            "shin-osaka": [500, 700, 200, 60, 2],
            "okayama": [60, 2, 600, 540, 830],
            "hiroshima": [60, 2, 600, 830, 540],
            "hakata": [2, 830, 600, 540],
        ]
        for language in ShinkansenBoardLanguage.allCases {
            for (station, numbers) in westbound {
                let rows = board(station, .westbound, language: language)
                XCTAssertEqual(rows.map(\.trainNumber), numbers, "\(station) westbound \(language)")
                XCTAssertEqual(rows.map(\.expectedDepartureSeconds), rows.map(\.expectedDepartureSeconds).sorted())
            }
            for (station, numbers) in eastbound {
                XCTAssertEqual(board(station, .eastbound, language: language).map(\.trainNumber), numbers,
                               "\(station) eastbound \(language)")
            }
        }
    }

    func testTokyoBoardInThreeLanguages() throws {
        let ja = board("tokyo", .westbound, language: .ja)
        let zh = board("tokyo", .westbound, language: .zhHant)
        let en = board("tokyo", .westbound, language: .en)

        XCTAssertEqual(ja.first?.serviceDisplayName, "のぞみ 1 号")
        XCTAssertEqual(zh.first?.serviceDisplayName, "希望 1 號")
        XCTAssertEqual(en.first?.serviceDisplayName, "Nozomi 1")
        XCTAssertEqual([ja, zh, en].map { $0.first?.destinationDisplayName }, ["博多", "博多", "Hakata"])
        XCTAssertEqual([ja, zh, en].map { $0.first?.carCountDisplay }, ["16両", "16 輛", "16 cars"])
        XCTAssertEqual([ja, zh, en].map { $0.first?.statusBadge }, ["定刻", "準點", "On time"])
        XCTAssertEqual(ja.first?.departureHHMM, "06:00")
        XCTAssertEqual(ja.first?.callingAtDisplayList.first, "品川")
        XCTAssertEqual(en.first?.callingAtDisplayList.first, "Shinagawa")
        XCTAssertEqual(zh.first?.callingAtDisplayList.count, 10)
        XCTAssertFalse(ja.first?.callingAtDisplayList.contains("東京") ?? true)
        XCTAssertEqual(ja.first?.crossesRegions, [.jpNagoya, .jpKansai, .jpSanyo, .fukuoka])

        let names = Dictionary(uniqueKeysWithValues: ja.map { ($0.trainNumber, $0) })
        XCTAssertEqual(names[501]?.serviceDisplayName, "ひかり 501 号")
        XCTAssertEqual(names[501]?.destinationDisplayName, "新大阪")
        XCTAssertEqual(names[501]?.crossesRegions, [.jpNagoya, .jpKansai])
        XCTAssertEqual(names[701]?.serviceDisplayName, "こだま 701 号")
        XCTAssertEqual(names[61]?.destinationDisplayName, "広島")
        XCTAssertEqual(names[61]?.crossesRegions, [.jpNagoya, .jpKansai, .jpSanyo])
        XCTAssertEqual(names[581]?.destinationDisplayName, "岡山")

        // Nozomi 3 is timetabled before Hikari 581 but runs after it.
        let late = try XCTUnwrap(ja.last)
        XCTAssertEqual(late.trainNumber, 3)
        XCTAssertEqual(late.departureHHMM, "06:20")
        XCTAssertEqual(late.delayMinutes, 15)
        XCTAssertEqual(late.status, .delayed(minutes: 15))
        XCTAssertEqual(late.statusBadge, "遅れ 15分")
        XCTAssertEqual(zh.last?.statusBadge, "延誤 15 分")
        XCTAssertEqual(en.last?.statusBadge, "Delayed 15 min")
        XCTAssertEqual(late.expectedDepartureSeconds - late.scheduledDepartureSeconds, 900)
    }

    func testBoardsOfTheOtherHubs() throws {
        let nagoya = board("nagoya", .westbound, language: .en)
        XCTAssertEqual(nagoya.first?.callingAtDisplayList, ["Kyoto", "Shin-Osaka", "Shin-Kobe", "Okayama",
                                                            "Hiroshima", "Kokura", "Hakata"])
        XCTAssertEqual(nagoya.first?.crossesRegions, [.jpKansai, .jpSanyo, .fukuoka])
        XCTAssertEqual(nagoya.first?.departureHHMM, "07:40")
        // Hikari 581 and Kodama 701 leave Nagoya the same second: the lower number first.
        XCTAssertEqual(nagoya[4].expectedDepartureSeconds, nagoya[5].expectedDepartureSeconds)

        let osaka = board("shin-osaka", .westbound, language: .zhHant)
        XCTAssertEqual(osaka.first?.serviceDisplayName, "瑞穗 601 號")
        XCTAssertEqual(osaka.first?.destinationDisplayName, "鹿兒島中央")
        XCTAssertEqual(osaka.first?.carCountDisplay, "8 輛")
        XCTAssertEqual(osaka.first?.callingAtDisplayList, ["新神戶", "岡山", "廣島", "小倉", "博多", "鹿兒島中央"])
        XCTAssertEqual(osaka[1].serviceDisplayName, "回聲 831 號")
        XCTAssertEqual(osaka[2].serviceDisplayName, "櫻花 541 號")

        let okayama = board("okayama", .eastbound, language: .ja)
        XCTAssertEqual(okayama.first?.destinationDisplayName, "東京")
        XCTAssertEqual(okayama.map(\.destinationDisplayName), ["東京", "東京", "新大阪", "新大阪", "新大阪"])
        XCTAssertEqual(okayama.first?.callingAtDisplayList.contains("岡山"), false)
        XCTAssertEqual(okayama.first?.callingAtDisplayList.contains("広島"), false) // passed already

        let hiroshima = board("hiroshima", .westbound, language: .en)
        XCTAssertEqual(hiroshima.first?.serviceDisplayName, "Mizuho 601")
        XCTAssertEqual(hiroshima.first?.destinationDisplayName, "Kagoshima-Chuo")
        XCTAssertEqual(hiroshima.first?.crossesRegions, [.fukuoka])
        XCTAssertEqual(hiroshima.first?.callingAtDisplayList, ["Kokura", "Hakata", "Kagoshima-Chuo"])

        let hakata = board("hakata", .eastbound, language: .ja)
        XCTAssertEqual(hakata.first?.crossesRegions, [.jpSanyo, .jpKansai, .jpNagoya, .jpTokyo])
        XCTAssertEqual(hakata.map(\.serviceDisplayName), ["のぞみ 2 号", "こだま 830 号", "みずほ 600 号", "さくら 540 号"])
        XCTAssertEqual(hakata.map(\.carCountDisplay), ["16両", "8両", "8両", "8両"])
    }

    func testTrainsEndingHereAreNotDepartures() {
        let ending: [(String, ShinkansenDirection, Int)] = [
            ("tokyo", .eastbound, 2), ("shin-osaka", .westbound, 501), ("shin-osaka", .westbound, 701),
            ("shin-osaka", .eastbound, 600), ("shin-osaka", .eastbound, 540), ("shin-osaka", .eastbound, 830),
            ("okayama", .westbound, 581), ("hiroshima", .westbound, 61), ("hakata", .westbound, 1),
            ("hakata", .westbound, 831), ("tokyo", .eastbound, 60),
        ]
        for (station, direction, number) in ending {
            XCTAssertFalse(board(station, direction).contains { $0.trainNumber == number }, "\(number) at \(station)")
        }
        // Nor a station it passes.
        XCTAssertFalse(board("odawara", .westbound).contains { $0.trainNumber == 1 })
        XCTAssertTrue(board("odawara", .westbound).contains { $0.trainNumber == 501 })
        XCTAssertEqual(board("nowhere", .westbound), [])
        XCTAssertEqual(board("tokyo", .westbound, limit: 0), [])
        XCTAssertEqual(board("tokyo", .westbound, limit: 3).map(\.trainNumber), [1, 501, 701])
    }

    func testStatusAroundTheDeparture() {
        let only = [makeRun(.nozomi, 1, .westbound, from: "tokyo", at: 360)]
        let leaves = 21_600
        func status(_ now: Int) -> ShinkansenBoardStatus? { board("tokyo", .westbound, now: now, runs: only).first?.status }
        XCTAssertEqual(status(leaves - 121), .onTime)
        XCTAssertEqual(status(leaves - 120), .departing)
        XCTAssertEqual(status(leaves), .departing)
        XCTAssertEqual(status(leaves + 30), .departed)
        XCTAssertEqual(status(leaves + 60), .departed)
        XCTAssertNil(status(leaves + 61))
        let badges = ShinkansenBoardLanguage.allCases.map {
            board("tokyo", .westbound, now: leaves + 30, runs: only, language: $0).first?.statusBadge
        }
        XCTAssertEqual(badges, ["発車済", "已發車", "Departed"])
        XCTAssertEqual(ShinkansenBoardStatus.departing.badge(in: .zhHant), "發車中")

        // A late train stays on the board until its expected time has gone.
        let late = [makeRun(.nozomi, 1, .westbound, from: "tokyo", at: 360, delay: 600)]
        XCTAssertEqual(board("tokyo", .westbound, now: leaves + 120, runs: late).first?.status, .delayed(minutes: 10))
    }

    // MARK: - Language purity

    func testEveryNameKeepsToItsLanguage() {
        var names = ShinkansenCorridor.nodes.map(\.name) + ShinkansenServiceClass.allCases.map(\.names)
        names += ShinkansenBoardLexicon.all + [ShinkansenCorridor.kagoshimaChuo]
        for name in names {
            for language in ShinkansenBoardLanguage.allCases {
                XCTAssertEqual(Engine.languageProblems(in: name.text(in: language), language: language), [],
                               "\(name) \(language)")
            }
        }
    }

    func testBoardsArePureInEachLanguage() {
        let hubs = ["tokyo", "nagoya", "shin-osaka", "okayama", "hiroshima", "hakata"]
        var checked = 0
        for station in hubs {
            for direction in ShinkansenDirection.allCases {
                for language in ShinkansenBoardLanguage.allCases {
                    for row in board(station, direction, language: language) {
                        XCTAssertEqual(row.language, language)
                        XCTAssertEqual(Engine.validateLanguagePurity(row: row, language: language), [],
                                       "\(station) \(row.trainNumber) \(language)")
                        checked += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 150)

        // A row read as the wrong language is caught.
        let ja = board("tokyo", .westbound, language: .ja)[0]
        let zh = board("tokyo", .westbound, language: .zhHant)[0]
        XCTAssertFalse(Engine.validateLanguagePurity(row: ja, language: .zhHant).isEmpty) // kana
        XCTAssertFalse(Engine.validateLanguagePurity(row: zh, language: .en).isEmpty) // CJK
        XCTAssertFalse(Engine.validateLanguagePurity(row: zh, language: .ja).isEmpty) // 號, 輛, 準
        XCTAssertFalse(Engine.languageProblems(in: "新横浜", language: .zhHant).isEmpty) // Japanese 横, 浜
        XCTAssertFalse(Engine.languageProblems(in: "ｺﾀﾞﾏ", language: .zhHant).isEmpty) // half-width katakana
        XCTAssertFalse(Engine.languageProblems(in: "Ōsaka", language: .en).isEmpty)
        XCTAssertFalse(Engine.languageProblems(in: "Nozomi 1 号", language: .en).isEmpty)
        XCTAssertFalse(Engine.languageProblems(in: "Nozomi", language: .ja).isEmpty)
        XCTAssertEqual(Engine.languageProblems(in: "新橫濱", language: .zhHant), [])
    }

    // MARK: - Determinism and Codable

    func testBoardIsDeterministicWhateverTheOrderOfRuns() {
        for station in ["tokyo", "nagoya", "okayama", "hakata"] {
            for direction in ShinkansenDirection.allCases {
                let first = board(station, direction, now: 25_000)
                XCTAssertEqual(board(station, direction, now: 25_000, runs: Array(morning.reversed())), first)
                XCTAssertEqual(board(station, direction, now: 25_000), first)
            }
        }
    }

    func testCodableRoundTripsAndRejectsInvalidRuns() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let runs = morning
        XCTAssertEqual(try decoder.decode([ShinkansenScheduledRun].self, from: encoder.encode(runs)), runs)

        let rows = ShinkansenBoardLanguage.allCases.flatMap { board("shin-osaka", .westbound, language: $0) }
        XCTAssertEqual(try decoder.decode([ShinkansenBoardRow].self, from: encoder.encode(rows)), rows)

        let estimate = try XCTUnwrap(Engine.estimateStopTimes(for: runs[4]))
        XCTAssertEqual(try decoder.decode(ShinkansenRunEstimate.self, from: encoder.encode(estimate)), estimate)
        XCTAssertEqual(try decoder.decode([ShinkansenCorridorNode].self, from: encoder.encode(ShinkansenCorridor.nodes)),
                       ShinkansenCorridor.nodes)

        let bad = [
            #"{"serviceClass":"nozomi","trainNumber":2,"direction":"westbound","originStationID":"tokyo","serviceDay":0,"departureMinuteOfDay":360,"delaySeconds":0}"#,
            #"{"serviceClass":"nozomi","trainNumber":1,"direction":"westbound","originStationID":"tokyo","serviceDay":0,"departureMinuteOfDay":1440,"delaySeconds":0}"#,
            #"{"serviceClass":"nozomi","trainNumber":1,"direction":"westbound","originStationID":"tokyo","serviceDay":0,"departureMinuteOfDay":360,"delaySeconds":-1}"#,
            #"{"serviceClass":"kodama","trainNumber":831,"direction":"westbound","originStationID":"tokyo","serviceDay":0,"departureMinuteOfDay":360,"delaySeconds":0}"#,
        ]
        for json in bad {
            XCTAssertThrowsError(try decoder.decode(ShinkansenScheduledRun.self, from: Data(json.utf8)), json)
        }
    }
}

private extension ShinkansenRunEstimate {
    /// The same times with `run` as their run, for comparing estimates.
    func withRun(_ run: ShinkansenScheduledRun) -> ShinkansenRunEstimate {
        ShinkansenRunEstimate(run: run, stops: stops, portalCrossings: portalCrossings)
    }
}
