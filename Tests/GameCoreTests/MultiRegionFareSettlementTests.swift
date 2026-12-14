import Foundation
import XCTest
@testable import GameCore

/// Decision 1486: ``MultiRegionFareSettlementEngine`` on the tables of
/// ``JapanFareSchedule``: fares never fall with distance, the classes cost
/// in their order, a through journey's and a pass's shares add up to the
/// yen, a region not open to the player keeps its share apart, and every
/// value reads back what it wrote.
final class MultiRegionFareSettlementTests: XCTestCase {
    /// Values `tools/japan-corridor/fare_settlement_audit.py --check`
    /// computes apart, in Python, and compares with these (`--pins` prints
    /// them). A fare is `[base, express, green, nozomi, total]`.
    static let auditPins: [String: [Int64]] = [
        "fare-local-1": [150, 0, 0, 0, 150],
        "fare-local-435": [870, 0, 0, 0, 870],
        "fare-limitedExpress-1500": [2_600, 1_580, 0, 0, 4_180],
        "fare-shinkansenNonReserved-5526": [8_110, 3_500, 0, 0, 11_610],
        "fare-shinkansenReserved-nozomi-5526": [8_110, 4_030, 0, 530, 12_670],
        "fare-shinkansenGreen-nozomi-11749": [12_770, 4_500, 7_790, 1_050, 26_110],
        "five-region-fare": [12_770, 5_030, 0, 1_050, 18_850],
        "five-region-base": [1_222, 3_511, 1_718, 3_592, 2_727],
        "five-region-surcharge": [582, 1_672, 818, 1_710, 1_298],
        "five-region-totals": [1_804, 5_183, 2_536, 5_302, 4_025],
        "five-region-locked-kinds": [6_561, 5_302, 6_987],
        "kansai-hankyu-sakaisuji": [843, 157, 1_000],
        "kansai-midosuji-kita-osaka": [506, 174, 680],
        "kansai-hanshin-kintetsu": [202, 658, 860],
        "split-7-thirds": [3, 2, 2],
        "split-13-fifths": [3, 3, 3, 2, 2],
        "split-997-five-region": [95, 274, 134, 281, 213],
        "split-7-five-region": [1, 2, 1, 2, 1],
        "split-13-five-region": [1, 3, 2, 4, 3],
        "pass-corridor": [10_263, 19_873, 6_915, 9_949],
        "pass-kansai": [2_800],
        "money-from-yen": [0, 21, 42, 63, 125, 288_958, 979_167],
    ]

    private let engine = MultiRegionFareSettlementEngine()

    private func pin(_ name: String, file: StaticString = #filePath, line: UInt = #line) -> [Int64] {
        guard let values = Self.auditPins[name] else {
            XCTFail("no pin \(name)", file: file, line: line)
            return []
        }
        return values
    }

    private func parts(_ fare: FareBreakdown) -> [Int64] {
        [fare.baseFareYen, fare.expressYen, fare.greenYen, fare.nozomiSupplementYen, fare.totalYen]
    }

    private func fare(_ distance: Int, _ cabin: FareCabinClass, nozomi: Bool = false) throws -> FareBreakdown {
        try engine.calculateFare(distanceTenthsKm: distance, cabin: cabin, isNozomiClass: nozomi).get()
    }

    private func failure<T>(_ result: Result<T, FareSettlementError>) -> FareSettlementError? {
        if case .failure(let error) = result { return error }
        return nil
    }

    private func roundTrip<T: Codable & Equatable>(_ value: T, file: StaticString = #filePath, line: UInt = #line) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(value)
        XCTAssertEqual(try JSONDecoder().decode(T.self, from: data), value, file: file, line: line)
        XCTAssertEqual(try encoder.encode(JSONDecoder().decode(T.self, from: data)), data, "the same bytes again", file: file, line: line)
    }

    private static func leg(
        _ region: RegionID, _ operatorCode: String, _ distance: Int, player: Bool = false, unlocked: Bool = true
    ) -> ThroughJourneyLeg {
        ThroughJourneyLeg(region: region, operatorCode: operatorCode, distanceTenthsKm: distance, isPlayerOperated: player, isUnlockedRegion: unlocked)
    }

    /// Tokyo to Hakata on the Tokaido and Sanyo Shinkansen, cut at decision
    /// 1245's portals (game test distances, 1,174.9 km in all).
    private static let fiveRegion: [ThroughJourneyLeg] = [
        leg(.jpTokyo, "jr-central", 1_124),
        leg(.jpNagoya, "jr-central", 3_230),
        leg(.jpKansai, "jr-central", 1_581),
        leg(.jpSanyo, "jr-west", 3_305),
        leg(.fukuoka, "jr-west", 2_509),
    ]

    // MARK: Fares

    func testStandardTablesAreValid() {
        XCTAssertEqual(engine.validateBrackets(), [])
        XCTAssertEqual(JapanFareSchedule.standard.validateBrackets(), [])
    }

    func testPinnedFares() throws {
        XCTAssertEqual(parts(try fare(1, .local)), pin("fare-local-1"), "the minimum fare")
        XCTAssertEqual(parts(try fare(435, .local)), pin("fare-local-435"))
        XCTAssertEqual(parts(try fare(1_500, .limitedExpress)), pin("fare-limitedExpress-1500"))
        XCTAssertEqual(parts(try fare(5_526, .shinkansenNonReserved)), pin("fare-shinkansenNonReserved-5526"))
        XCTAssertEqual(parts(try fare(5_526, .shinkansenReserved, nozomi: true)), pin("fare-shinkansenReserved-nozomi-5526"))
        XCTAssertEqual(parts(try fare(11_749, .shinkansenGreen, nozomi: true)), pin("fare-shinkansenGreen-nozomi-11749"))
    }

    func testFaresNeverFallWithDistanceAndClassesKeepTheirOrder() throws {
        var previous: [FareCabinClass: Int64] = [:]
        var previousNozomi: [FareCabinClass: Int64] = [:]
        for distance in 1...MultiRegionFareSettlementEngine.maximumDistanceTenthsKm {
            let totals = try FareCabinClass.allCases.map { try fare(distance, $0).totalYen }
            let nozomi = try FareCabinClass.allCases.map { try fare(distance, $0, nozomi: $0.isShinkansen).totalYen }
            for row in [totals, nozomi] {
                guard row[0] < row[1], row[1] <= row[2], row[2] < row[3], row[3] < row[4] else {
                    return XCTFail("classes out of order at \(distance) tenths of a km: \(row)")
                }
            }
            for (index, cabin) in FareCabinClass.allCases.enumerated() {
                guard totals[index] >= previous[cabin, default: 0], nozomi[index] >= previousNozomi[cabin, default: 0] else {
                    return XCTFail("\(cabin) falls at \(distance) tenths of a km")
                }
                previous[cabin] = totals[index]
                previousNozomi[cabin] = nozomi[index]
            }
        }
    }

    func testNozomiSupplementOnlyOnReservedAndGreenSeats() throws {
        XCTAssertEqual(try fare(5_526, .shinkansenNonReserved, nozomi: true), try fare(5_526, .shinkansenNonReserved, nozomi: false).withNozomi)
        XCTAssertEqual(try fare(5_526, .shinkansenNonReserved, nozomi: true).nozomiSupplementYen, 0)
        XCTAssertGreaterThan(try fare(5_526, .shinkansenReserved, nozomi: true).nozomiSupplementYen, 0)
        XCTAssertGreaterThan(try fare(5_526, .shinkansenGreen, nozomi: true).nozomiSupplementYen, 0)
    }

    func testRefusesBadDistancesAndNozomiOffTheShinkansen() {
        XCTAssertEqual(failure(engine.calculateFare(distanceTenthsKm: 0, cabin: .local, isNozomiClass: false)), .invalidDistance)
        XCTAssertEqual(failure(engine.calculateFare(distanceTenthsKm: -5, cabin: .shinkansenGreen, isNozomiClass: true)), .invalidDistance)
        XCTAssertEqual(
            failure(engine.calculateFare(distanceTenthsKm: MultiRegionFareSettlementEngine.maximumDistanceTenthsKm + 1, cabin: .local, isNozomiClass: false)),
            .distanceTooLong
        )
        XCTAssertEqual(failure(engine.calculateFare(distanceTenthsKm: 100, cabin: .local, isNozomiClass: true)), .nozomiClassRequiresShinkansen)
        XCTAssertEqual(failure(engine.calculateFare(distanceTenthsKm: 100, cabin: .limitedExpress, isNozomiClass: true)), .nozomiClassRequiresShinkansen)
    }

    func testBrokenTablesAreFoundAndRefused() {
        let broken = JapanFareSchedule(
            conventionalBase: [DistanceFareBracket(fromTenthsKm: 5, milliYenPerTenthKm: 1_000), DistanceFareBracket(fromTenthsKm: 5, milliYenPerTenthKm: 2_000)],
            conventionalMinimumYen: -1,
            shinkansenBase: [],
            shinkansenMinimumYen: 200,
            limitedExpress: [ExpressSurchargeStep(upToTenthsKm: nil, yen: 900), ExpressSurchargeStep(upToTenthsKm: nil, yen: 800)],
            shinkansenNonReserved: [ExpressSurchargeStep(upToTenthsKm: 500, yen: 1_000)],
            reservedSeatYen: 530,
            green: JapanFareTables.green,
            nozomiSupplement: [ExpressSurchargeStep(upToTenthsKm: 500, yen: -1), ExpressSurchargeStep(upToTenthsKm: nil, yen: 10)]
        )
        let problems = Set(broken.validateBrackets().map { "\($0.table).\($0.problem.rawValue)" })
        XCTAssertEqual(problems, [
            "conventionalBase.firstBracketNotAtZero", "conventionalBase.boundsNotIncreasing", "conventionalBase.rateIncreasesWithDistance",
            "shinkansenBase.emptyTable", "limitedExpress.openEndNotLast", "limitedExpress.chargeDecreasesWithDistance",
            "shinkansenNonReserved.missingOpenEnd", "nozomiSupplement.negativeAmount", "conventionalMinimumYen.negativeAmount",
        ])
        let refused = MultiRegionFareSettlementEngine(schedule: broken).calculateFare(distanceTenthsKm: 100, cabin: .local, isNozomiClass: false)
        XCTAssertEqual(failure(refused), .invalidFareTables)
    }

    func testOverflowIsRefusedNotWrapped() {
        let standard = JapanFareSchedule.standard
        let huge = JapanFareSchedule(
            conventionalBase: [DistanceFareBracket(fromTenthsKm: 0, milliYenPerTenthKm: Int64.max / 2)],
            conventionalMinimumYen: standard.conventionalMinimumYen,
            shinkansenBase: standard.shinkansenBase, shinkansenMinimumYen: standard.shinkansenMinimumYen,
            limitedExpress: standard.limitedExpress, shinkansenNonReserved: standard.shinkansenNonReserved,
            reservedSeatYen: Int64.max,
            green: standard.green, nozomiSupplement: standard.nozomiSupplement
        )
        let hugeEngine = MultiRegionFareSettlementEngine(schedule: huge)
        XCTAssertEqual(failure(hugeEngine.calculateFare(distanceTenthsKm: 3, cabin: .local, isNozomiClass: false)), .arithmeticOverflow)
        XCTAssertEqual(failure(hugeEngine.calculateFare(distanceTenthsKm: 3, cabin: .shinkansenReserved, isNozomiClass: false)), .arithmeticOverflow)
        XCTAssertEqual(
            failure(hugeEngine.settleThroughJourney(legs: [Self.leg(.jpKansai, "hankyu", 3)], cabin: .local, isNozomiClass: false)),
            .arithmeticOverflow
        )
        XCTAssertNil(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 10, weights: [Int64.max, 1]), "weights past Int64")
        XCTAssertNil(MultiRegionFareSettlementEngine.largestRemainderSplit(total: -1, weights: [1]))
        XCTAssertNil(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 1, weights: [0, 0]))
        XCTAssertNil(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 1, weights: [2, -1]))
        XCTAssertNil(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 1, weights: []))
        XCTAssertEqual(
            MultiRegionFareSettlementEngine.largestRemainderSplit(total: Int64.max, weights: [Int64.max / 2, Int64.max / 2]),
            [Int64.max / 2 + 1, Int64.max / 2], "the largest total splits on 128 bits, to the unit"
        )
        XCTAssertNil(JapanFareYen.money(fromYen: Int64.max))
        XCTAssertNil(JapanFareYen.money(fromYen: -1))
        XCTAssertEqual(failure(engine.settleRailPass(passPrice: MultiRegionFareSettlementEngine.maximumPassPriceYen + 1, issuingRegion: .jpKansai, rides: [])), .invalidPassPrice)
        XCTAssertEqual(failure(engine.settleRailPass(passPrice: -1, issuingRegion: .jpKansai, rides: [])), .invalidPassPrice)
    }

    func testYenToMoneyAtDecision1079sRate() throws {
        let yen: [Int64] = [0, 1, 2, 3, 6, 13_870, 47_000]
        XCTAssertEqual(yen.map { JapanFareYen.money(fromYen: $0)?.amount ?? -1 }, pin("money-from-yen"))
        XCTAssertEqual(JapanFareYen.money(fromYen: 4_800), Money(100_000), "¥4,800 is NT$1,000")
    }

    // MARK: The largest remainder method

    func testLargestRemainderOnPrimesIsExact() {
        let five = Self.fiveRegion.map { Int64($0.distanceTenthsKm) }
        XCTAssertEqual(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 7, weights: [1, 1, 1]), pin("split-7-thirds"), "ties go to the earlier part")
        XCTAssertEqual(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 13, weights: [1, 1, 1, 1, 1]), pin("split-13-fifths"))
        XCTAssertEqual(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 997, weights: five), pin("split-997-five-region"))
        XCTAssertEqual(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 7, weights: five), pin("split-7-five-region"))
        XCTAssertEqual(MultiRegionFareSettlementEngine.largestRemainderSplit(total: 13, weights: five), pin("split-13-five-region"))

        let primes: [Int64] = [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97, 997, 7_919, 104_729]
        for (index, total) in primes.enumerated() {
            for count in 1...8 {
                let weights = (0..<count).map { primes[(index + $0 * 5) % primes.count] }
                guard let split = MultiRegionFareSettlementEngine.largestRemainderSplit(total: total, weights: weights) else {
                    return XCTFail("no split of \(total) over \(weights)")
                }
                XCTAssertEqual(split.reduce(0, +), total, "\(total) over \(weights) adds up to the yen")
                let weightSum = weights.reduce(0, +)
                for (part, weight) in zip(split, weights) {
                    XCTAssertTrue((0...1).contains(part - total * weight / weightSum), "\(total) over \(weights): a part strays from its share")
                }
            }
        }
    }

    // MARK: Through journeys

    func testFiveRegionShinkansenSplitsToTheYen() throws {
        let settled = try engine.settleThroughJourney(legs: Self.fiveRegion, cabin: .shinkansenReserved, isNozomiClass: true).get()
        XCTAssertEqual(parts(settled.fare), pin("five-region-fare"))
        XCTAssertEqual(settled.fare.distanceTenthsKm, 11_749)
        XCTAssertEqual(settled.allocations.map(\.baseFareYen), pin("five-region-base"))
        XCTAssertEqual(settled.allocations.map(\.surchargeYen), pin("five-region-surcharge"))
        XCTAssertEqual(settled.allocations.map(\.totalYen), pin("five-region-totals"))
        XCTAssertEqual(settled.allocations.map(\.totalYen).reduce(0, +), settled.fare.totalYen, "the legs add up to the ticket")
        XCTAssertEqual(settled.allocations.map(\.baseFareYen).reduce(0, +), settled.fare.baseFareYen)
        XCTAssertEqual(settled.allocations.map(\.surchargeYen).reduce(0, +), settled.fare.surchargeYen)
        XCTAssertEqual(settled.allocations.map(\.region), [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka])
        XCTAssertEqual(settled.allocations.map(\.legIndex), [0, 1, 2, 3, 4])
        XCTAssertEqual(settled.corridorID, "corridor-tokaido-sanyo-shinkansen")
        XCTAssertEqual(settled.partnerOperatorRevenueYen, settled.fare.totalYen, "the player runs none of it")
        XCTAssertEqual(settled.playerRevenueYen + settled.externalPartnerRevenueYen, 0)
    }

    func testEveryPrimeTotalOverTheFiveRegionsKeepsEveryYen() throws {
        for distance in [7, 13, 997, 1_009, 7_919] {
            let legs = Self.fiveRegion.map { Self.leg($0.region, $0.operatorCode, $0.distanceTenthsKm * distance % 4_999 + 1) }
            for cabin in FareCabinClass.allCases {
                let settled = try engine.settleThroughJourney(legs: legs, cabin: cabin, isNozomiClass: cabin.isShinkansen).get()
                XCTAssertEqual(settled.allocations.map(\.totalYen).reduce(0, +), settled.fare.totalYen, "\(cabin), \(legs.map(\.distanceTenthsKm))")
                XCTAssertEqual(settled.playerRevenueYen + settled.partnerOperatorRevenueYen + settled.externalPartnerRevenueYen, settled.fare.totalYen)
            }
        }
    }

    func testKansaiThroughServicesSplitBetweenTwoOperators() throws {
        let pairs: [(String, String, [ThroughJourneyLeg])] = [
            ("kansai-hankyu-sakaisuji", "corridor-hankyu-kyoto-sakaisuji",
             [Self.leg(.jpKansai, "hankyu", 435, player: true), Self.leg(.jpKansai, "osaka-metro", 81)]),
            ("kansai-midosuji-kita-osaka", "corridor-midosuji-kita-osaka-kyuko",
             [Self.leg(.jpKansai, "osaka-metro", 245), Self.leg(.jpKansai, "kita-osaka-kyuko", 84, player: true)]),
            ("kansai-hanshin-kintetsu", "corridor-hanshin-namba-kintetsu-nara",
             [Self.leg(.jpKansai, "hanshin", 101, player: true), Self.leg(.jpKansai, "kintetsu", 328)]),
        ]
        for (name, corridor, legs) in pairs {
            let settled = try engine.settleThroughJourney(legs: legs, cabin: .local, isNozomiClass: false).get()
            XCTAssertEqual(settled.allocations.map(\.totalYen) + [settled.fare.totalYen], pin(name))
            XCTAssertEqual(settled.corridorID, corridor, name)
            let player = settled.allocations.filter { $0.kind == .playerRevenue }.map(\.totalYen).reduce(0, +)
            let partner = settled.allocations.filter { $0.kind == .partnerOperatorRevenue }.map(\.totalYen).reduce(0, +)
            XCTAssertEqual(settled.playerRevenueYen, player, name)
            XCTAssertEqual(settled.partnerOperatorRevenueYen, partner, name)
            XCTAssertEqual(player + partner, settled.fare.totalYen, name)
            XCTAssertEqual(settled.externalPartnerRevenueYen, 0, name)
        }
        let mixed = try engine.settleThroughJourney(
            legs: [Self.leg(.jpKansai, "hankyu", 435), Self.leg(.jpKansai, "kintetsu", 328)], cabin: .local, isNozomiClass: false
        ).get()
        XCTAssertNil(mixed.corridorID, "no corridor takes Hankyu and Kintetsu together")
    }

    func testLockedRegionsKeepTheirShareApart() throws {
        let legs = [
            Self.leg(.jpTokyo, "jr-central", 1_124, unlocked: false),
            Self.leg(.jpNagoya, "jr-central", 3_230, unlocked: false),
            Self.leg(.jpKansai, "jr-central", 1_581, player: true),
            Self.leg(.jpSanyo, "jr-west", 3_305),
            Self.leg(.fukuoka, "jr-west", 2_509, player: true),
        ]
        let settled = try engine.settleThroughJourney(legs: legs, cabin: .shinkansenReserved, isNozomiClass: true).get()
        XCTAssertEqual([settled.playerRevenueYen, settled.partnerOperatorRevenueYen, settled.externalPartnerRevenueYen], pin("five-region-locked-kinds"))
        XCTAssertEqual(settled.allocations.map(\.kind), [
            .externalPartnerRevenue, .externalPartnerRevenue, .playerRevenue, .partnerOperatorRevenue, .playerRevenue,
        ])
        XCTAssertEqual(settled.playerRevenueYen + settled.partnerOperatorRevenueYen + settled.externalPartnerRevenueYen, settled.fare.totalYen)
        let unlocked = try engine.settleThroughJourney(legs: Self.fiveRegion, cabin: .shinkansenReserved, isNozomiClass: true).get()
        XCTAssertEqual(settled.allocations.map(\.totalYen), unlocked.allocations.map(\.totalYen), "who books a share does not change its size")
    }

    func testRefusesJourneysOutOfShape() {
        func refusal(_ legs: [ThroughJourneyLeg], _ cabin: FareCabinClass = .local, nozomi: Bool = false) -> FareSettlementError? {
            failure(engine.settleThroughJourney(legs: legs, cabin: cabin, isNozomiClass: nozomi))
        }
        XCTAssertEqual(refusal([]), .noLegs)
        XCTAssertEqual(refusal(Array(repeating: Self.leg(.jpKansai, "hankyu", 10), count: 9)), .tooManyLegs)
        XCTAssertNotNil(try? engine.settleThroughJourney(legs: Array(repeating: Self.leg(.jpKansai, "hankyu", 10), count: 8), cabin: .local, isNozomiClass: false).get())
        XCTAssertEqual(refusal([Self.leg(.jpKansai, "hankyu", 10), Self.leg(.jpKansai, "osaka-metro", 0)]), .invalidLegDistance(legIndex: 1))
        XCTAssertEqual(refusal([Self.leg(.jpKansai, "", 10)]), .emptyOperatorCode(legIndex: 0))
        XCTAssertEqual(refusal([Self.leg(.taiwan, "tra", 10)]), .regionOutsideJapan(legIndex: 0))
        XCTAssertEqual(refusal([Self.leg(.jpTokyo, "jr-central", 10), Self.leg(.jpKansai, "jr-central", 10)]), .regionsNotAdjacent(legIndex: 1))
        XCTAssertEqual(refusal([Self.leg(.fukuoka, "jr-west", 10), Self.leg(.jpHokuriku, "jr-west", 10)]), .regionsNotAdjacent(legIndex: 1))
        XCTAssertEqual(refusal([Self.leg(.jpTokyo, "jr-central", 10, player: true, unlocked: false)]), .playerOperatedInLockedRegion(legIndex: 0))
        XCTAssertEqual(refusal([Self.leg(.jpKansai, "hankyu", 30_000), Self.leg(.jpKansai, "hankyu", 20_001)]), .distanceTooLong)
        XCTAssertEqual(refusal([Self.leg(.jpKansai, "hankyu", 10)], .local, nozomi: true), .nozomiClassRequiresShinkansen)
    }

    func testSettlementIsDeterministic() throws {
        let first = try engine.settleThroughJourney(legs: Self.fiveRegion, cabin: .shinkansenGreen, isNozomiClass: true).get()
        let second = try MultiRegionFareSettlementEngine().settleThroughJourney(legs: Self.fiveRegion, cabin: .shinkansenGreen, isNozomiClass: true).get()
        XCTAssertEqual(first, second)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(try encoder.encode(first), try encoder.encode(second), "the same bytes")
        let rides = [RailPassRide(region: .jpSanyo, distanceTenthsKm: 13), RailPassRide(region: .jpKansai, distanceTenthsKm: 7)]
        XCTAssertEqual(
            try engine.settleRailPass(passPrice: 997, issuingRegion: .jpKansai, rides: rides).get(),
            try engine.settleRailPass(passPrice: 997, issuingRegion: .jpKansai, rides: rides).get()
        )
    }

    // MARK: Passes

    func testPassSplitsByDistanceRiddenToTheYen() throws {
        let rides = [
            RailPassRide(region: .jpTokyo, distanceTenthsKm: 1_124), RailPassRide(region: .jpNagoya, distanceTenthsKm: 3_230),
            RailPassRide(region: .jpKansai, distanceTenthsKm: 1_581), RailPassRide(region: .jpKansai, distanceTenthsKm: 87),
            RailPassRide(region: .jpSanyo, distanceTenthsKm: 1_617),
        ]
        let settled = try engine.settleRailPass(product: .tokaidoSanyoCorridorPass, rides: rides).get()
        XCTAssertEqual(settled.shares.map(\.region), [.jpKansai, .jpNagoya, .jpTokyo, .jpSanyo], "in the order of the regions")
        XCTAssertEqual(settled.shares.map(\.distanceTenthsKm), [1_668, 3_230, 1_124, 1_617], "rides in one region add up")
        XCTAssertEqual(settled.shares.map(\.yen), pin("pass-corridor"))
        XCTAssertEqual(settled.shares.map(\.yen).reduce(0, +), 47_000)
        XCTAssertEqual(settled.issuingRegion, .jpTokyo)

        let kansai = try engine.settleRailPass(
            product: .kansaiAreaDayPass,
            rides: [RailPassRide(region: .jpKansai, distanceTenthsKm: 435), RailPassRide(region: .jpKansai, distanceTenthsKm: 81)]
        ).get()
        XCTAssertEqual(kansai.shares.map(\.yen), pin("pass-kansai"))

        let tie = try engine.settleRailPass(
            passPrice: 7, issuingRegion: .jpTokyo,
            rides: [RailPassRide(region: .jpTokyo, distanceTenthsKm: 100), RailPassRide(region: .jpKansai, distanceTenthsKm: 100)]
        ).get()
        XCTAssertEqual(tie.shares.map(\.region), [.jpKansai, .jpTokyo])
        XCTAssertEqual(tie.shares.map(\.yen), [4, 3], "a tie goes to the region earlier in RegionID.allCases")
    }

    func testUnriddenPassStaysWithTheIssuingRegion() throws {
        let settled = try engine.settleRailPass(passPrice: 2_800, issuingRegion: .jpKansai, rides: []).get()
        XCTAssertEqual(settled.shares, [RegionPassShare(region: .jpKansai, distanceTenthsKm: 0, yen: 2_800)])
        let free = try engine.settleRailPass(passPrice: 0, issuingRegion: .jpSanyo, rides: [RailPassRide(region: .jpSanyo, distanceTenthsKm: 5)]).get()
        XCTAssertEqual(free.shares.map(\.yen), [0])
    }

    func testRefusesPassesOutOfShape() {
        XCTAssertEqual(failure(engine.settleRailPass(passPrice: 100, issuingRegion: .taiwan, rides: [])), .issuingRegionOutsideJapan)
        XCTAssertEqual(
            failure(engine.settleRailPass(passPrice: 100, issuingRegion: .jpKansai, rides: [RailPassRide(region: .jpKansai, distanceTenthsKm: 0)])),
            .invalidRideDistance(rideIndex: 0)
        )
        XCTAssertEqual(
            failure(engine.settleRailPass(passPrice: 100, issuingRegion: .jpKansai, rides: [RailPassRide(region: .jpKansai, distanceTenthsKm: 1), RailPassRide(region: .hongKong, distanceTenthsKm: 1)])),
            .rideRegionOutsideJapan(rideIndex: 1)
        )
        XCTAssertEqual(
            failure(engine.settleRailPass(product: .kansaiAreaDayPass, rides: [RailPassRide(region: .jpNagoya, distanceTenthsKm: 10)])),
            .rideOutsidePassArea(rideIndex: 0)
        )
    }

    // MARK: Catalogs

    func testCorridorsAndPassesAreInShape() {
        let corridors = RailOperatorCorridor.catalog
        XCTAssertEqual(Set(corridors.map(\.id)).count, corridors.count, "each corridor once")
        for corridor in corridors {
            XCTAssertFalse(corridor.operatorCodes.isEmpty, corridor.id)
            XCTAssertTrue(corridor.regions.allSatisfy(\.isJapanRegion), corridor.id)
            for (a, b) in zip(corridor.regions, corridor.regions.dropFirst()) {
                XCTAssertTrue(BorderPortalCatalog.neighbours(of: a).contains(b), "\(corridor.id): \(a) to \(b) crosses a portal")
            }
        }
        for product in RailPassProduct.catalog {
            XCTAssertTrue(product.coveredRegions.contains(product.issuingRegion), product.id)
            XCTAssertTrue((1...MultiRegionFareSettlementEngine.maximumPassPriceYen).contains(product.priceYen), product.id)
        }
    }

    // MARK: Codable

    func testValuesReadBackWhatTheyWrote() throws {
        let settled = try engine.settleThroughJourney(legs: Self.fiveRegion, cabin: .shinkansenGreen, isNozomiClass: true).get()
        try roundTrip(settled)
        try roundTrip(settled.fare)
        try roundTrip(Self.fiveRegion)
        try roundTrip(JapanFareSchedule.standard)
        try roundTrip(engine)
        try roundTrip(RailOperatorCorridor.catalog)
        try roundTrip(RailPassProduct.catalog)
        try roundTrip(try engine.settleRailPass(passPrice: 997, issuingRegion: .jpKansai, rides: [RailPassRide(region: .jpSanyo, distanceTenthsKm: 13)]).get())
        try roundTrip([FareSettlementError.invalidDistance, .regionsNotAdjacent(legIndex: 3), .rideOutsidePassArea(rideIndex: 1), .arithmeticOverflow])
        try roundTrip(FareTableIssue(table: "green", index: 2, problem: .chargeDecreasesWithDistance))
        XCTAssertEqual(try JSONEncoder().encode(FareCabinClass.allCases), Data(
            #"["local","limitedExpress","shinkansenNonReserved","shinkansenReserved","shinkansenGreen"]"#.utf8
        ))
        let leg = try JSONDecoder().decode(ThroughJourneyLeg.self, from: Data(
            #"{"region":"jp-kansai","operatorCode":"hankyu","distanceTenthsKm":435,"isPlayerOperated":true,"isUnlockedRegion":true}"#.utf8
        ))
        XCTAssertEqual(leg, Self.leg(.jpKansai, "hankyu", 435, player: true))
    }
}

private extension FareBreakdown {
    /// The same ticket, marked as a Nozomi's.
    var withNozomi: FareBreakdown {
        FareBreakdown(
            distanceTenthsKm: distanceTenthsKm, cabin: cabin, isNozomiClass: true, baseFareYen: baseFareYen, expressYen: expressYen,
            greenYen: greenYen, nozomiSupplementYen: nozomiSupplementYen, totalYen: totalYen
        )
    }
}
