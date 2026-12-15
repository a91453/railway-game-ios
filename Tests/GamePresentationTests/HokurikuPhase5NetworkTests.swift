@testable import GamePresentation
import XCTest

/// Decision 1574: ``HokurikuPhase5NetworkSpec`` and
/// ``HokurikuPhase5NetworkEngine``: the ten stations, the supplies and
/// boundaries, overtaking, which trains run where, the widened region box,
/// the readings, the reference cases and scenarios Python checks too, the
/// digest both compute, and the checker on broken rows.
final class HokurikuPhase5NetworkTests: XCTestCase {
    private typealias Spec = HokurikuPhase5NetworkSpec
    private typealias Engine = HokurikuPhase5NetworkEngine
    private let network = HokurikuPhase5Network.standard

    private func station(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> HokurikuPhase5Station {
        try XCTUnwrap(network.station(id), "no station \(id)", file: file, line: line)
    }

    private func assertCaught(_ code: String, file: StaticString = #filePath, line: UInt = #line,
                              _ change: (inout HokurikuPhase5Network) -> Void) {
        var broken = network
        change(&broken)
        let found = Engine.problems(broken)
        XCTAssertTrue(found.contains(code), "\(code) not in \(found)", file: file, line: line)
    }

    // MARK: The contract

    func testContractIsClean() {
        XCTAssertEqual(Spec.decision, 1574)
        XCTAssertEqual(Spec.task, "HOKURIKU-PHASE5-NETWORK-SPEC")
        XCTAssertTrue(Spec.testDataOnly)
        XCTAssertEqual(Spec.regionID, "jp-hokuriku")
        XCTAssertEqual(Engine.problems(network), [])
    }

    func testDigestMatchesPython() {
        XCTAssertEqual(Engine.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Engine.fnv1a64("foobar"), 0x8594_4171_f739_67e8)
        XCTAssertEqual(Engine.digest(network), Spec.expectedDigest)
        XCTAssertEqual(Engine.digest(network), Engine.digest(HokurikuPhase5Network.standard))
        var changed = network
        changed.stations[0].hour14DownMax = 4
        XCTAssertNotEqual(Engine.digest(changed), Spec.expectedDigest)
    }

    // MARK: Stations

    func testTenStationsFromTsuruga() throws {
        XCTAssertEqual(network.stations.map { row in row.id }, [
            "tsuruga", "echizen-takefu", "fukui", "awaraonsen", "kagaonsen",
            "komatsu", "kanazawa", "shin-takaoka", "toyama", "kurobe-unazukionsen",
        ])
        XCTAssertEqual(network.stations.map { row in row.tenthKmFromTsuruga },
                       [0, 302, 492, 672, 835, 980, 1251, 1648, 1837, 2175])
        for row in network.stations {
            XCTAssertEqual(row.tenthKmFromTsuruga + row.tenthKmFromTokyo, 5756, row.id)
        }
        XCTAssertEqual(try station("kanazawa").tenthKmFromTokyo, 4505)
        XCTAssertEqual(try station("kurobe-unazukionsen").tenthKmFromTokyo, 3581)
    }

    func testPlatformsAndPassingTracks() throws {
        let tsuruga = try station("tsuruga")
        XCTAssertTrue(tsuruga.isTerminal)
        XCTAssertEqual(tsuruga.trackNumbers, [11, 12, 13, 14])
        XCTAssertEqual(tsuruga.platformAboveGroundM, 21)
        XCTAssertEqual(tsuruga.buildingHeightM, 37)
        let fukui = try station("fukui")
        XCTAssertEqual(fukui.form, .island)
        XCTAssertEqual(fukui.platforms, 1)
        XCTAssertEqual(fukui.tracks, 2)
        XCTAssertEqual(fukui.passingTracks, 0)
        XCTAssertEqual(fukui.interchanges, ["fukui-railway", "hapiline-fukui", "echizen-railway"])
        let withPassing = network.stations.filter { row in row.passingTracks > 0 }.map { row in row.id }
        XCTAssertEqual(withPassing, ["echizen-takefu", "kagaonsen"])
        XCTAssertEqual(try station("echizen-takefu").trackNumbers, [1, 2])
        XCTAssertEqual(try station("toyama").stopCodes, ["C15", "T01"])
        XCTAssertEqual(try station("tsuruga").jrNumbers, ["JR-A01", "JR-B08"])
    }

    func testHour14Trains() throws {
        XCTAssertEqual(try station("tsuruga").hour14DownMax, 3)
        XCTAssertEqual(try station("kanazawa").hour14DownMax, 3)
        XCTAssertEqual(try station("fukui").hour14DownMin, 2)
        XCTAssertEqual(try station("fukui").hour14DownMax, 3)
        XCTAssertEqual(try station("kurobe-unazukionsen").hour14DownMax, 1)
    }

    // MARK: Readings

    func testReadings() throws {
        for row in network.stations {
            XCTAssertEqual(Engine.readingProblems(row), [], row.id)
            XCTAssertTrue(Engine.isPrintableASCII(row.enDisplay), row.id)
            XCTAssertTrue(Engine.isHiragana(row.kana), row.id)
            if row.ttsRiskJa != .low {
                XCTAssertTrue(Engine.isHiragana(row.kanaOverride ?? ""), row.id)
            }
        }
        let risky = network.stations.filter { row in row.ttsRiskJa == .high }.map { row in row.id }
        XCTAssertEqual(risky, ["echizen-takefu", "awaraonsen", "kurobe-unazukionsen"])
        XCTAssertEqual(try station("kurobe-unazukionsen").kanaOverride, "くろべうなづきおんせん")
        XCTAssertEqual(try station("awaraonsen").nameZh, "蘆原溫泉")
        XCTAssertTrue(try station("echizen-takefu").zhPending)
        XCTAssertFalse(Engine.isHiragana("トヤマ"))
        XCTAssertFalse(Engine.isPrintableASCII("Kurobe–Unazuki"))
    }

    // MARK: Overtaking

    func testOvertaking() {
        XCTAssertEqual(Engine.overtake(network, at: "echizen-takefu", fastStops: false), .passThrough)
        XCTAssertEqual(Engine.overtake(network, at: "kagaonsen", fastStops: false), .passThrough)
        XCTAssertEqual(Engine.overtake(network, at: "fukui", fastStops: false), .noPassingTrack)
        XCTAssertEqual(Engine.overtake(network, at: "fukui", fastStops: true), .noPassingTrack)
        XCTAssertEqual(Engine.overtake(network, at: "kanazawa", fastStops: true), .bothStop)
        XCTAssertEqual(Engine.overtake(network, at: "kanazawa", fastStops: false), .noPassingTrack)
        XCTAssertEqual(Engine.overtake(network, at: "tsuruga", fastStops: true), .terminal)
        XCTAssertEqual(Engine.overtake(network, at: "nowhere", fastStops: true).token, "unknown:station-nowhere")
        XCTAssertEqual(Engine.plan(network, fast: "kagayaki", slow: "tsurugi-rapid", at: "komatsu"), .slowPasses)
    }

    // MARK: Gauge, supply and frequency

    func testSuppliesAndGauges() throws {
        let phase5 = try XCTUnwrap(network.line("hokuriku-shinkansen-p5"))
        XCTAssertEqual(phase5.gaugeMm, 1435)
        XCTAssertEqual(phase5.power, .ac25k60Hz)
        XCTAssertEqual(phase5.power.volts, 25_000)
        XCTAssertEqual(phase5.power.hertz, 60)
        XCTAssertEqual(phase5.designKmh, 260)
        let thirdSector = network.lines.filter { row in row.kind == .thirdSector && row.certainty == .sourced }
        XCTAssertEqual(thirdSector.map { row in row.tenthKm }, [843, 642, 1001])
        for row in network.lines where row.kind == .thirdSector {
            XCTAssertEqual(row.power, .ac20k60Hz, row.id)
            XCTAssertEqual(row.gaugeMm, 1067, row.id)
        }
        XCTAssertEqual(network.line("jr-takayama")?.power, .nonElectrified)
        for id in ["toyama-tram", "fukui-railway", "echizen-railway"] {
            XCTAssertEqual(network.line(id)?.power.volts, 600, id)
        }
    }

    func testRunsAndCrossings() {
        XCTAssertEqual(Engine.run(network, vehicle: "w7", line: "hokuriku-shinkansen-p5"), .runs)
        XCTAssertEqual(Engine.run(network, vehicle: "w7", line: "hapiline-fukui"), .blockedGauge(1067))
        XCTAssertEqual(Engine.run(network, vehicle: "hc85", line: "jr-takayama"), .selfPowered)
        XCTAssertEqual(Engine.run(network, vehicle: "jr521", line: "jr-takayama"), .blockedNoWire)
        XCTAssertEqual(Engine.run(network, vehicle: "e5", line: "hokuriku-shinkansen-p5"), .blockedSystem(.ac25k60Hz))
        XCTAssertEqual(Engine.cross(network, vehicle: "jr521", boundary: "tsuruga-north-dead-section"), .coast)
        XCTAssertEqual(Engine.cross(network, vehicle: "jr225", boundary: "tsuruga-north-dead-section"),
                       .blockedSystem(.ac20k60Hz))
        XCTAssertEqual(Engine.cross(network, vehicle: "w7", boundary: "shin-itoigawa-sp"), .groundSwitched)
        XCTAssertEqual(Engine.cross(network, vehicle: "n700s", boundary: "shin-itoigawa-sp"), .blockedSystem(.ac25k50Hz))
        XCTAssertEqual(Engine.cross(network, vehicle: "hc85", boundary: "tsuruga-north-dead-section"), .selfPowered)
        XCTAssertEqual(Engine.route(network, vehicle: "jr521", through: ["line:hapiline-fukui", "elsewhere"]).token,
                       "unknown:item-elsewhere")
    }

    func testChangeoversLeavePhase5At60Hz() {
        let changeovers = network.boundaries.filter { row in row.kind == .frequencyChangeover }
        XCTAssertEqual(changeovers.map { row in row.id }, ["shin-karuizawa-sp", "shin-takada-sp", "shin-itoigawa-sp"])
        XCTAssertEqual(changeovers.map { row in row.sideB.hertz }, [60, 50, 60])
        XCTAssertTrue(changeovers.allSatisfy { row in row.tenthKmFromTokyo == nil && row.certainty == .pending })
        let deadSections = network.boundaries.filter { row in row.kind == .acDcDeadSection }
        XCTAssertEqual(deadSections.map { row in row.id },
                       ["tsuruga-north-dead-section", "tsubata-nanao-dead-section", "itoigawa-kajiyashiki-dead-section"])
        let tsuruga = network.boundary("tsuruga-north-dead-section")
        XCTAssertEqual(tsuruga?.metresFromStation, 1700)
        XCTAssertEqual(tsuruga?.metresFromPortal, 400)
    }

    func testRefsToDecision1501Exist() {
        for row in network.boundaries {
            guard let ref = row.ref1501 else { continue }
            guard let other = TractionPowerNeutralSectionSpec.boundary(id: ref) else {
                XCTFail("\(row.id): no decision 1501 boundary \(ref)")
                continue
            }
            XCTAssertEqual(Set([other.sideA, other.sideB]), Set([row.sideA, row.sideB]), row.id)
        }
    }

    // MARK: Depots

    func testDepots() throws {
        let hakusan = try XCTUnwrap(network.depots.first { row in row.id == "hakusan-general-depot" })
        XCTAssertEqual(hakusan.fleetSets, 22)
        XCTAssertEqual(hakusan.fleetCars, 264)
        XCTAssertEqual(hakusan.tenthKmOffset, 120)
        let branch = try XCTUnwrap(network.depots.first { row in row.id == "tsuruga-branch-depot" })
        XCTAssertEqual(branch.accessTrack, 14)
        XCTAssertEqual(branch.storageTracks, 7)
        XCTAssertEqual(branch.capacitySets, 10)
    }

    // MARK: Region box

    func testKurobeNeedsTheWiderBox() throws {
        let kurobe = try station("kurobe-unazukionsen")
        XCTAssertEqual(kurobe.lonMicroDeg, 137_481_400)
        XCTAssertEqual(Engine.placement(network, station: kurobe.id, mode: .eastPortal), .beyondEast(metres: 7249))
        XCTAssertEqual(Engine.placement(network, station: kurobe.id, mode: .extendedBox), .inside)
        XCTAssertTrue(Engine.needsEastPortal(network, station: kurobe.id, mode: .eastPortal))
        XCTAssertFalse(Engine.needsEastPortal(network, station: kurobe.id, mode: Spec.chosenEastEdge))
        let outsideLegacy = network.stations.filter { row in
            Engine.placement(network, station: row.id, mode: .eastPortal) != .inside
        }.map { row in row.id }
        XCTAssertEqual(outsideLegacy, ["kurobe-unazukionsen"])
        XCTAssertEqual(network.box("extended")?.eastMicroDeg, 137_550_000)
        XCTAssertEqual(network.box("legacy")?.eastMicroDeg, 137_400_000)
        let legacy = try XCTUnwrap(network.box("legacy"))
        XCTAssertEqual(Engine.placement(latMicroDeg: 37_100_000, lonMicroDeg: 137_000_000, in: legacy), .outside)
    }

    // MARK: Cases and scenarios

    func testReferenceCases() {
        XCTAssertEqual(network.referenceCases.count, 16)
        for row in network.referenceCases {
            XCTAssertEqual(Engine.evaluate(network, row), row.expected, row.id)
        }
    }

    func testScenarios() {
        XCTAssertEqual(network.scenarios.count, 12)
        for row in network.scenarios {
            XCTAssertEqual(Engine.evaluate(network, row), row.expected, row.id)
        }
    }

    func testPendingAssumptions() {
        let items = network.pendingAssumptions
        XCTAssertEqual(items.count, 31)
        for id in ["shin-karuizawa-sp", "shin-takada-sp", "shin-itoigawa-sp"] {
            XCTAssertTrue(items.contains(HokurikuPhase5PendingItem(scope: id, field: "tenthKmFromTokyo")), id)
        }
        XCTAssertTrue(items.contains(HokurikuPhase5PendingItem(scope: "komatsu", field: "passingTracks")))
        XCTAssertTrue(items.contains(HokurikuPhase5PendingItem(scope: "kagayaki", field: "stops")))
    }

    // MARK: The checker on broken rows

    func testCheckerCatchesBrokenRows() {
        assertCaught("kanaOverride:kurobe-unazukionsen") { net in net.stations[9].kanaOverride = nil }
        assertCaught("kanaOverride:toyama") { net in net.stations[8].kanaOverride = "トヤマ" }
        assertCaught("enDisplay:awaraonsen") { net in net.stations[3].enDisplay = "Āwara" }
        assertCaught("tokyoDistance:fukui") { net in net.stations[2].tenthKmFromTokyo = 5265 }
        assertCaught("passingTracks:fukui") { net in net.stations[2].passingTracks = 1 }
        assertCaught("outsideExtended:kurobe-unazukionsen") { net in net.stations[9].lonMicroDeg = 137_600_000 }
        assertCaught("zhPending:echizen-takefu") { net in net.stations[1].ttsRiskZh = .low }
        assertCaught("sameSides:shin-takada-sp") { net in net.boundaries[1].sideB = .ac25k60Hz }
        assertCaught("changeoverChain:end") { net in
            net.boundaries[2].sideA = .ac25k60Hz
            net.boundaries[2].sideB = .ac25k50Hz
        }
        assertCaught("deadSectionSides:tsuruga-north-dead-section") { net in net.boundaries[3].sideA = .ac20k50Hz }
        assertCaught("unlistedPending:shin-karuizawa-sp") { net in net.pendingRows.removeFirst() }
        assertCaught("depotAccess:tsuruga-branch-depot") { net in net.depots[1].accessTrack = 15 }
        assertCaught("depotFleet:hakusan-general-depot") { net in net.depots[0].fleetCars = 260 }
        assertCaught("shinkansenSet:w7") { net in net.vehicles[0].cars = 10 }
        assertCaught("thirdSectorPower:hapiline-fukui") { net in net.lines[1].power = .dc1500Overhead }
        assertCaught("case:overtake-kagaonsen-pass") { net in net.stations[4].passingTracks = 0 }
        assertCaught("scenario:225-into-hapiline") { net in net.vehicles[5].systems = [.dc1500Overhead, .ac20k60Hz] }
        assertCaught("serviceStops:kagayaki") { net in net.services[0].stops = ["fukui", "tsuruga"] }
        assertCaught("caseCount:15") { net in net.referenceCases.removeLast() }
        assertCaught("regionBox:missing") { net in net.regionBoxes.removeLast() }
    }
}
