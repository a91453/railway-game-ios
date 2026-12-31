import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1386: ``TaiwanBranchThroughSpec`` against decision 1372's
/// contract, `tools/taiwan-map/taiwan_branch_through_spec.json`, field by
/// field; its Jiji and Shalun rows against the bundled sale data; and
/// ``TaiwanLongConsistPlatformValidator`` and
/// ``TaiwanBranchThroughValidator`` on the long consists and the wire.
final class TaiwanBranchThroughTests: XCTestCase {
    private typealias Spec = TaiwanBranchThroughSpec
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: Contract file

    private struct Contract: Decodable {
        struct Branch: Decodable {
            let stops: [String]
            let platformTracks: [Int]
            let weeklyPassengerRuns: Int
        }
        struct Segment: Decodable {
            let tracks: Int
            let electrified: Bool
            let stops: [String]?
            let platformTracks: [Int]?
            let blockLimits: [String]?
        }
        struct Route: Decodable {
            let from: String
            let to: String
            let legs: [String]
            let junctions: [String]
            let stock: String
            let weeklyMatchedRuns: Int?
            let gapSeconds: [Int]?
        }
        struct Transfer: Decodable {
            let station: String
            let between: [String]
            let directRun: Bool
        }
        struct Consist: Decodable {
            let cars: Int
            let pitch: Int64
            let centreSpan: Int64
            let overhangEachEnd: Double
            let required: Int64
            let acquisition: Int64
            let shortfall: Int64
            let minimumMetres: Int64
        }
        struct Station: Decodable {
            let name: String
            let code: String
            let passingTracks: Int?
            let plannedMetres: Int64
            let readings: [String: Double]
            let shortFor: [String]
            let emu3000Calls: Int
        }
        struct Platforms: Decodable {
            let decision: Int
            let sources: [String: String]
            let unitsPerMetre: Int64
            let standardPitch: Int64
            let branchCars: Int
            let easternTrunkCars: Int
            let easternTrunkLines: [String]
            let traOverrides: [String]
            let conservative: [String]
            let consists: [String: Consist]
            let stations: [Station]
        }
        let decision: Int
        let task: String
        let testDataOnly: Bool
        let soldBranches: [String: Branch]
        let segments: [String: Segment]
        let routes: [String: Route]
        let transfer: Transfer
        let platforms: Platforms
    }

    private struct SaleData: Decodable {
        struct Line: Decodable {
            let network: String
            let stops: [String]
            let tracks: [String: Int]
        }
        let lines: [Line]
    }

    private static func contract() throws -> Contract {
        let url = root.appendingPathComponent("tools/taiwan-map/taiwan_branch_through_spec.json")
        return try JSONDecoder().decode(Contract.self, from: Data(contentsOf: url))
    }

    private static func saleData() throws -> SaleData {
        let url = root.appendingPathComponent("RailwayGameApp/Resources/RealRailways/tra_branch_runs.json")
        return try JSONDecoder().decode(SaleData.self, from: Data(contentsOf: url))
    }

    private static func contractKeys<T>(_ table: [String: T], source: (T) -> Spec.Source) -> Set<String> {
        Set(table.filter { source($0.value) == .contract }.keys)
    }

    // MARK: Zero drift against the contract

    func testHeaderMatchesContract() throws {
        let file = try Self.contract()
        XCTAssertEqual(file.decision, Spec.contractDecision)
        XCTAssertEqual(file.task, Spec.contractTask)
        XCTAssertEqual(file.testDataOnly, Spec.testDataOnly)
    }

    func testSoldBranchesMatchContract() throws {
        let file = try Self.contract()
        XCTAssertEqual(Set(file.soldBranches.keys), Self.contractKeys(Spec.soldBranches) { $0.source })
        for (network, row) in file.soldBranches {
            let line = try XCTUnwrap(Spec.soldBranches[network], network)
            XCTAssertEqual(line.network, network)
            XCTAssertEqual(line.stops, row.stops, network)
            XCTAssertEqual(line.platformTracks, row.platformTracks, network)
            XCTAssertEqual(line.weeklyPassengerRuns, row.weeklyPassengerRuns, network)
        }
    }

    func testSegmentsMatchContract() throws {
        let file = try Self.contract()
        XCTAssertEqual(Set(file.segments.keys), Self.contractKeys(Spec.segments) { $0.source })
        for (id, row) in file.segments {
            let segment = try XCTUnwrap(Spec.segments[id], id)
            XCTAssertEqual(segment.id, id)
            XCTAssertEqual(segment.tracks, row.tracks, id)
            XCTAssertEqual(segment.electrified, row.electrified, id)
            XCTAssertEqual(segment.stops, row.stops, id)
            XCTAssertEqual(segment.platformTracks, row.platformTracks, id)
            XCTAssertEqual(segment.blockLimits, row.blockLimits, id)
        }
    }

    func testRoutesAndTransferMatchContract() throws {
        let file = try Self.contract()
        XCTAssertEqual(Set(file.routes.keys), Self.contractKeys(Spec.routes) { $0.source })
        for (id, row) in file.routes {
            let route = try XCTUnwrap(Spec.routes[id], id)
            XCTAssertEqual(route.id, id)
            XCTAssertEqual(route.from, row.from, id)
            XCTAssertEqual(route.to, row.to, id)
            XCTAssertEqual(route.legs, row.legs, id)
            XCTAssertEqual(route.junctions, row.junctions, id)
            XCTAssertEqual(route.stock, row.stock, id)
            XCTAssertEqual(route.weeklyMatchedRuns, row.weeklyMatchedRuns, id)
            XCTAssertEqual(route.gapSeconds, row.gapSeconds, id)
        }
        XCTAssertEqual(Spec.transfer.station, file.transfer.station)
        XCTAssertEqual(Spec.transfer.between, file.transfer.between)
        XCTAssertEqual(Spec.transfer.directRun, file.transfer.directRun)
    }

    func testPlatformsMatchContract() throws {
        let platforms = try Self.contract().platforms
        XCTAssertEqual(Spec.unitsPerMetre, platforms.unitsPerMetre)
        XCTAssertEqual(Spec.standardPitch, platforms.standardPitch)
        XCTAssertEqual(platforms.decision, 1402)
        XCTAssertEqual(Spec.branchCars, platforms.branchCars)
        XCTAssertEqual(Spec.easternTrunkCars, platforms.easternTrunkCars)
        XCTAssertEqual(Spec.easternTrunkLines, platforms.easternTrunkLines)
        XCTAssertEqual(Spec.traOverrides, platforms.traOverrides)
        XCTAssertEqual(Spec.conservative, platforms.conservative)
        XCTAssertEqual(Set(Spec.readingSources), Set(platforms.sources.keys).subtracting(["emu3000Calls"]))
        XCTAssertEqual(Set(platforms.consists.keys), Set(Spec.consists.keys))
        for (code, row) in platforms.consists {
            let consist = try XCTUnwrap(Spec.consists[code], code)
            XCTAssertEqual(consist.code, code)
            XCTAssertEqual(consist.source, .contract)
            XCTAssertEqual(consist.cars, row.cars, code)
            XCTAssertEqual(consist.pitch, row.pitch, code)
            XCTAssertEqual(consist.centreSpan, row.centreSpan, code)
            XCTAssertEqual(Double(consist.overhangEachEndHalves) / 2, row.overhangEachEnd, code)
            XCTAssertEqual(consist.realLength, row.required, code)
            XCTAssertEqual(consist.acquisitionPlatform, row.acquisition, code)
            XCTAssertEqual(consist.shortfall, row.shortfall, code)
            XCTAssertEqual(consist.minimumMetres, row.minimumMetres, code)
        }
        XCTAssertEqual(Spec.longConsistStations.count, platforms.stations.count)
        for (station, row) in zip(Spec.longConsistStations, platforms.stations) {
            XCTAssertEqual(station.name, row.name)
            XCTAssertEqual(station.code, row.code, row.name)
            XCTAssertEqual(station.passingTracks, row.passingTracks, row.name)
            XCTAssertEqual(station.plannedMetres, row.plannedMetres, row.name)
            XCTAssertEqual(station.readings, row.readings, row.name)
            XCTAssertEqual(station.shortFor, row.shortFor, row.name)
            XCTAssertEqual(station.emu3000Calls, row.emu3000Calls, row.name)
        }
    }

    // MARK: The additions and the game's own numbers

    func testBranchesMatchBundledSaleData() throws {
        let sale = Dictionary(uniqueKeysWithValues: try Self.saleData().lines.map { ($0.network, $0) })
        for (network, line) in Spec.soldBranches {
            let row = try XCTUnwrap(sale[network], network)
            XCTAssertEqual(line.stops, row.stops, network)
            XCTAssertEqual(line.platformTracks, row.stops.map { row.tracks[$0] ?? 0 }, network)
            XCTAssertNotNil(RealBranchLine.names[network], network)
            let segment = try XCTUnwrap(Spec.segments[network], network)
            XCTAssertEqual(segment.tracks == 2, RealBranchLine.doubleTrack.contains(network), network)
        }
        XCTAssertEqual(Spec.soldBranches["JIJI"]?.source, .bundledSaleData)
        XCTAssertEqual(Spec.soldBranches["SHALUN"]?.source, .bundledSaleData)
    }

    func testConsistsMatchGameCore() {
        XCTAssertEqual(Spec.unitsPerMetre, WorldCoordinate.unitsPerMetre)
        XCTAssertEqual(Spec.standardPitch, Train.carLength)
        XCTAssertEqual(Spec.branchCars, RealLineAcquisition.carsPerTrain)
        XCTAssertEqual(Spec.consists["EMU3000"]?.pitch, Train.carPitch(of: .emu3000, real: true))
        XCTAssertEqual(Spec.consists["PUSHPULL"]?.pitch, Train.carPitch(of: .pushPull, real: true))
        XCTAssertEqual(Spec.branchConsist.pitch, Train.carPitch(of: .dr1000, real: true))
        // Decision 1781: acquisition platforms match real car lengths when
        // `real` is true, and keep the legacy 16 m formula when `real` is false.
        XCTAssertEqual(RealBranchLine.platformLength(cars: 12, of: .emu3000, real: false), 13_312)
        XCTAssertEqual(RealBranchLine.platformLength(cars: 14, of: .pushPull, real: false), 15_360)
        XCTAssertEqual(RealBranchLine.platformLength(cars: 12, of: .emu3000, real: true), 15_588)
        XCTAssertEqual(RealBranchLine.platformLength(cars: 14, of: .pushPull, real: true), 18_186)
        XCTAssertEqual(DemoRealLines.platformLength(cars: 12, of: .emu3000, carLength: Train.carLength, real: true), 15_588)
        XCTAssertEqual(DemoRealLines.platformLength(cars: 14, of: .pushPull, carLength: Train.carLength, real: true), 18_186)
    }

    // MARK: Platforms

    private static func emu3000() throws -> Spec.Consist { try XCTUnwrap(Spec.consists["EMU3000"]) }
    private static func pushPull() throws -> Spec.Consist { try XCTUnwrap(Spec.consists["PUSHPULL"]) }

    func testLongConsistsAtTheAcquisitionPlatform() throws {
        let standard = TaiwanLongConsistPlatformValidator(basis: .standardFormula)
        let real = TaiwanLongConsistPlatformValidator(basis: .realCarLength)
        for (consist, metres, shortfall) in [(try Self.emu3000(), 208.0, 35.5625), (try Self.pushPull(), 240.0, 44.15625)] {
            let platform = [TaiwanLongConsistPlatformValidator.Platform(station: "瑞芳", length: consist.acquisitionPlatform)]
            XCTAssertEqual(Double(consist.acquisitionPlatform) / 64, metres)
            XCTAssertTrue(standard.check(consist, at: platform).accepted, consist.code)
            let verdict = real.check(consist, at: platform)
            XCTAssertFalse(verdict.accepted, consist.code)
            XCTAssertEqual(verdict.affectedStations, ["瑞芳"])
            XCTAssertEqual(Double(verdict.minimumExtension) / 64, shortfall, consist.code)
        }
        XCTAssertEqual(Double(real.required(try Self.emu3000())) / 64, 243.5625)
        XCTAssertEqual(Double(real.required(try Self.pushPull())) / 64, 284.15625)
        XCTAssertEqual(real.check(try Self.emu3000(), at: [.init(station: "瑞芳", length: 13_312)]).minimumExtensionMetres, 36)
    }

    func testWholeMetreThresholds() throws {
        let real = TaiwanLongConsistPlatformValidator(basis: .realCarLength)
        func fits(_ consist: Spec.Consist, _ metres: Int64) -> Bool {
            real.check(consist, at: [.init(station: "花蓮", length: metres * 64)]).accepted
        }
        XCTAssertFalse(fits(try Self.emu3000(), 243))
        XCTAssertTrue(fits(try Self.emu3000(), 244))
        XCTAssertFalse(fits(try Self.pushPull(), 284))
        XCTAssertTrue(fits(try Self.pushPull(), 285))
    }

    func testCorridorUpgradedAndAsBought() throws {
        let real = TaiwanLongConsistPlatformValidator(basis: .realCarLength)
        let names = Spec.longConsistStations.map(\.name)
        XCTAssertEqual(names.count, 28)
        for consist in [try Self.emu3000(), try Self.pushPull()] {
            let bought = real.checkCorridor(consist, upgraded: false)
            XCTAssertFalse(bought.accepted, consist.code)
            XCTAssertEqual(bought.affectedStations, names, consist.code)
        }
        // Decision 1402's real platforms: EMU3000's 244 m misses three
        // stations, push-pull's 285 m seven; Fuli's 285 m just holds it.
        let emu = real.checkCorridor(try Self.emu3000(), upgraded: true)
        XCTAssertEqual(emu.affectedStations, ["康樂", "金崙", "瀧溪"])
        XCTAssertEqual(Double(emu.minimumExtension) / 64, 43.5625)
        let pushPull = real.checkCorridor(try Self.pushPull(), upgraded: true)
        XCTAssertEqual(pushPull.affectedStations, ["志學", "林榮新光", "關山", "鹿野", "康樂", "金崙", "瀧溪"])
        XCTAssertEqual(Double(pushPull.minimumExtension) / 64, 84.15625)
        XCTAssertFalse(pushPull.affectedStations.contains("富里"))
        XCTAssertEqual(Spec.easternTrunkPlatform, 9_216)
        XCTAssertEqual(Double(real.checkCorridor(try Self.emu3000(), upgraded: false).minimumExtension) / 64, 99.5625)
        XCTAssertEqual(Double(real.checkCorridor(try Self.pushPull(), upgraded: false).minimumExtension) / 64, 140.15625)
    }

    /// Each station's `shortFor` is what the validator finds at its real
    /// platform, `conservative` is the stations a source shows long enough
    /// for an EMU3000 that the adopted length cannot take, and every
    /// station south of Suaoxin has EMU3000 calls (decision 1402).
    func testStationVerdictsMatchDecision1402() throws {
        let real = TaiwanLongConsistPlatformValidator(basis: .realCarLength)
        let emu = try Self.emu3000()
        var conservative: [String] = []
        for station in Spec.longConsistStations {
            let platform = [TaiwanLongConsistPlatformValidator.Platform(
                station: station.name, length: station.plannedMetres * Spec.unitsPerMetre)]
            let short = Spec.consists.keys.sorted().filter { code in
                Spec.consists[code].map { !real.check($0, at: platform).accepted } ?? false
            }
            XCTAssertEqual(station.shortFor, short, station.name)
            XCTAssertTrue(Set(station.readings.keys).isSubset(of: Spec.readingSources), station.name)
            if !real.check(emu, at: platform).accepted,
               station.readings.values.contains(where: { $0 >= Double(emu.minimumMetres) }) {
                conservative.append(station.name)
            }
            guard !station.readings.isEmpty else { continue }
            let official = station.readings.filter { $0.key != "osm" }.values
            let adopted = official.min() ?? station.readings["osm"] ?? 0
            XCTAssertEqual(station.plannedMetres, Int64(adopted.rounded(.down)), station.name)
        }
        XCTAssertEqual(conservative, Spec.conservative)
        let south = Spec.longConsistStations.drop(while: { $0.name != "蘇澳新" })
        XCTAssertEqual(south.count, 24)
        XCTAssertTrue(south.allSatisfy { $0.emu3000Calls > 0 && !$0.readings.isEmpty })
        XCTAssertTrue(Spec.longConsistStations.prefix(4).allSatisfy { $0.readings.isEmpty && $0.plannedMetres == 285 })
    }

    func testLongConsistsRefusedOnBranchesAndDR1000Fits() throws {
        for basis in [TaiwanLongConsistPlatformValidator.Basis.standardFormula, .realCarLength] {
            let validator = TaiwanLongConsistPlatformValidator(basis: basis)
            for (network, line) in Spec.soldBranches {
                for consist in [try Self.emu3000(), try Self.pushPull()] {
                    let verdict = try XCTUnwrap(validator.check(consist, onBranch: network))
                    XCTAssertFalse(verdict.accepted, "\(consist.code) \(network)")
                    XCTAssertEqual(verdict.affectedStations, line.stops, network)
                }
                XCTAssertEqual(validator.check(Spec.branchConsist, onBranch: network)?.accepted, true, network)
            }
            XCTAssertNil(validator.check(Spec.branchConsist, onBranch: "宜蘭線"))
        }
        XCTAssertEqual(Spec.branchPlatform, 4_096)
        XCTAssertEqual(Spec.branchConsist.realLength, 3_840)
    }

    // MARK: Wire

    func testElectricTrainsBarredFromUnwiredBranches() {
        let validator = TaiwanBranchThroughValidator()
        for id in Spec.routes.keys {
            XCTAssertEqual(validator.checkOwnStock(route: id), .compatible, id)
            XCTAssertEqual(validator.check(route: id, stock: "DR1000"), .compatible, id)
        }
        XCTAssertEqual(validator.check(route: "pingxiShenao", stock: "EMU800"),
                       .rejected(unwiredLegs: ["PINGXI", "SHENAO"], wireEnds: ["三貂嶺", "瑞芳"]))
        XCTAssertEqual(validator.check(route: "hsinchuNeiwan", stock: "EMU3000"),
                       .rejected(unwiredLegs: ["NEIWAN"], wireEnds: ["竹中"]))
        XCTAssertEqual(validator.check(route: "ershuiCheting", stock: "PUSHPULL"),
                       .rejected(unwiredLegs: ["JIJI"], wireEnds: ["二水"]))
        XCTAssertEqual(validator.check(route: "hsinchuLiujia", stock: "EMU3000"), .compatible)
        XCTAssertEqual(validator.check(route: "tainanShalun", stock: "EMU3000"), .compatible)
        XCTAssertEqual(validator.check(route: "nowhere", stock: "EMU800"), .unknown("nowhere"))
        XCTAssertEqual(validator.check(route: "tainanShalun", stock: "STEAM"), .unknown("STEAM"))
    }

    func testRoutesJoinAtTheirJunctions() throws {
        func stops(_ leg: String) throws -> [String] {
            try XCTUnwrap(Spec.segments[leg]?.stops ?? Spec.soldBranches[leg]?.stops, leg)
        }
        for (id, route) in Spec.routes {
            XCTAssertEqual(route.junctions.count, route.legs.count - 1, id)
            XCTAssertTrue(try stops(route.legs[0]).contains(route.from), id)
            XCTAssertTrue(try stops(route.legs[route.legs.count - 1]).contains(route.to), id)
            for (index, junction) in route.junctions.enumerated() {
                XCTAssertTrue(try stops(route.legs[index]).contains(junction), "\(id) \(junction)")
                XCTAssertTrue(try stops(route.legs[index + 1]).contains(junction), "\(id) \(junction)")
            }
        }
        let handovers = Set(Spec.routes.values.flatMap(\.junctions))
        XCTAssertTrue(handovers.isSuperset(of: ["瑞芳", "竹中", "二水", "中洲"]))
        XCTAssertFalse(Spec.transfer.directRun)
    }
}
