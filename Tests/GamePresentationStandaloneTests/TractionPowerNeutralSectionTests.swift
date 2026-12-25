@testable import GamePresentation
import XCTest

/// Decision 1501: ``TractionPowerNeutralSectionSpec`` and
/// ``TractionPowerNeutralSectionEngine``: the supply table, the boundaries'
/// rules, which fleets cross where and why not, coasting through a dead
/// section, the reference cases Python checks too, and the checker on
/// broken rows.
final class TractionPowerNeutralSectionTests: XCTestCase {
    private typealias Spec = TractionPowerNeutralSectionSpec
    private typealias Engine = TractionPowerNeutralSectionEngine

    private func profile(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> Spec.TractionProfile {
        try XCTUnwrap(Spec.profile(id: id), "no profile \(id)", file: file, line: line)
    }

    private func boundary(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> Spec.BoundarySection {
        try XCTUnwrap(Spec.boundary(id: id), "no boundary \(id)", file: file, line: line)
    }

    // MARK: The supply table

    func testSystemsTable() {
        XCTAssertEqual(ElectrificationSystem.allCases.count, 10)
        let table: [ElectrificationSystem: (ElectrificationSystem.Current, Int, Int, CurrentCollector?)] = [
            .dc1500Overhead: (.dc, 1_500, 0, .pantograph),
            .dc750ThirdRail: (.dc, 750, 0, .thirdRailShoe),
            .dc600ThirdRail: (.dc, 600, 0, .thirdRailShoe),
            .dc750LightRail: (.dc, 750, 0, .pantograph),
            .dc600Tramway: (.dc, 600, 0, .pantograph),
            .ac20k50Hz: (.ac, 20_000, 50, .pantograph),
            .ac20k60Hz: (.ac, 20_000, 60, .pantograph),
            .ac25k50Hz: (.ac, 25_000, 50, .pantograph),
            .ac25k60Hz: (.ac, 25_000, 60, .pantograph),
            .nonElectrified: (.none, 0, 0, nil),
        ]
        for system in ElectrificationSystem.allCases {
            guard let row = table[system] else {
                XCTFail("\(system) is not in the table")
                continue
            }
            XCTAssertEqual(system.current, row.0, "\(system)")
            XCTAssertEqual(system.volts, row.1, "\(system)")
            XCTAssertEqual(system.hertz, row.2, "\(system)")
            XCTAssertEqual(system.collector, row.3, "\(system)")
        }
    }

    func testEverySystemHasALineAndAFleet() {
        for system in ElectrificationSystem.allCases {
            XCTAssertFalse(Spec.lines(on: system).isEmpty, "\(system)")
            XCTAssertTrue(Spec.profiles.contains { $0.drawsPower(from: system) }, "\(system)")
        }
        XCTAssertEqual(Set(Spec.lines.map(\.category)), Set(Spec.Category.allCases))
        XCTAssertEqual(Set(Spec.lines.map(\.country)), Set(Spec.Country.allCases))
        // The Taiwan Railway and the High Speed Rail share one supply.
        XCTAssertEqual(Spec.lines.first { $0.id == "thsr" }?.system, .ac25k60Hz)
        XCTAssertEqual(Spec.lines.first { $0.id == "tra-western-trunk" }?.system, .ac25k60Hz)
        XCTAssertEqual(Spec.lines.first { $0.id == "tokaido-shinkansen" }?.system, .ac25k60Hz)
        // Two metro lines that are not third rail, so the table does not
        // read "metro" as "third rail".
        XCTAssertEqual(Spec.lines.first { $0.id == "osaka-metro-sakaisuji" }?.system, .dc1500Overhead)
        XCTAssertEqual(Spec.lines.first { $0.id == "nagoya-tsurumai" }?.system, .dc1500Overhead)
    }

    // MARK: The contract's rows

    func testSpecHasNoProblems() {
        XCTAssertEqual(Spec.problems(), [])
        XCTAssertEqual(Spec.decision, 1501)
        XCTAssertTrue(Spec.testDataOnly)
    }

    func testBoundaryCoverage() {
        XCTAssertTrue(Spec.boundaryCount.contains(Spec.boundaries.count))
        XCTAssertEqual(Spec.boundaries.count, 16)
        XCTAssertEqual(Set(Spec.boundaries.map(\.kind)), Set(Spec.BoundaryKind.allCases))
        XCTAssertEqual(Set(Spec.boundaries.map(\.country)), Set(Spec.Country.allCases))
        XCTAssertEqual(Set(Spec.boundaries.map(\.id)).count, Spec.boundaries.count)
        for row in Spec.boundaries {
            XCTAssertEqual(row.kind, Spec.expectedKind(row.sideA, row.sideB), row.id)
            XCTAssertTrue(Spec.allowedPassages(row.kind).contains(row.passage), row.id)
        }
    }

    func testDeadSectionsAndPhaseBreaks() throws {
        for id in ["moji", "toride-fujishiro", "tsuruga-minamiimajo"] {
            let row = try boundary(id)
            XCTAssertEqual(row.kind, .acDcDeadSection, id)
            XCTAssertEqual(row.sideA, .dc1500Overhead, id)
            XCTAssertTrue(Spec.acDcDeadSectionMetres.contains(row.neutralSectionMetres), id)
            XCTAssertTrue(row.requiresCoasting, id)
        }
        XCTAssertEqual(try boundary("moji").sideB, .ac20k60Hz)
        XCTAssertEqual(try boundary("toride-fujishiro").sideB, .ac20k50Hz)

        let taiwanRailway = Spec.boundaries.filter { $0.category == .tra && $0.kind == .phaseBreak }
        XCTAssertEqual(taiwanRailway.map(\.id), ["tra-shulin", "tra-qidu", "tra-hsinchu", "tra-changhua", "tra-xinzuoying", "tra-hualien"])
        for row in taiwanRailway {
            XCTAssertEqual(row.sideA, .ac25k60Hz, row.id)
            XCTAssertEqual(row.sideB, .ac25k60Hz, row.id)
            XCTAssertEqual(row.passage, .driverNotchOff, row.id)
            XCTAssertTrue(Spec.phaseBreakMetres.contains(row.neutralSectionMetres), row.id)
            XCTAssertEqual(row.location, .representative, row.id)
        }
        let thsr = try boundary("thsr-hsinchu-miaoli")
        XCTAssertEqual(thsr.passage, .automaticOnboard)
        XCTAssertEqual(thsr.lineSpeedKmh, 300)

        // The Tokaido Shinkansen is 60 Hz on both sides of the Fuji River;
        // the Hokuriku Shinkansen changes frequency.
        let fujikawa = try boundary("fujikawa")
        XCTAssertEqual(fujikawa.kind, .phaseBreak)
        XCTAssertEqual(fujikawa.passage, .groundSwitchedChangeover)
        XCTAssertFalse(fujikawa.requiresCoasting)
        XCTAssertEqual(try boundary("karuizawa-sakudaira").kind, .frequencyBoundary)
    }

    func testExpectedKind() {
        XCTAssertEqual(Spec.expectedKind(.dc1500Overhead, .ac20k60Hz), .acDcDeadSection)
        XCTAssertEqual(Spec.expectedKind(.ac25k60Hz, .ac25k60Hz), .phaseBreak)
        XCTAssertEqual(Spec.expectedKind(.ac25k50Hz, .ac25k60Hz), .frequencyBoundary)
        XCTAssertEqual(Spec.expectedKind(.dc750ThirdRail, .dc1500Overhead), .nonTraversable)
        XCTAssertEqual(Spec.expectedKind(.dc600ThirdRail, .dc750ThirdRail), .nonTraversable)
        XCTAssertEqual(Spec.expectedKind(.ac20k60Hz, .ac25k60Hz), .nonTraversable)
        XCTAssertEqual(Spec.expectedKind(.dc1500Overhead, .nonElectrified), .electrifiedEnd)
    }

    // MARK: Who runs where

    func testBlockers() throws {
        XCTAssertEqual(Engine.blockers(try profile("kyushu-ac60-emu"), on: .dc1500Overhead), [.unsupportedVoltage(volts: 1_500)])
        XCTAssertEqual(Engine.blockers(try profile("kyushu-ac60-emu"), on: .ac25k60Hz), [.unsupportedVoltage(volts: 25_000)])
        XCTAssertEqual(Engine.blockers(try profile("dc1500-emu"), on: .ac20k60Hz), [.missingACTransformer])
        XCTAssertEqual(Engine.blockers(try profile("shinkansen-50hz"), on: .ac25k60Hz), [.unsupportedFrequency(hertz: 60)])
        XCTAssertEqual(Engine.blockers(try profile("acdc-60hz-emu"), on: .ac20k50Hz), [.unsupportedFrequency(hertz: 50)])
        XCTAssertEqual(Engine.blockers(try profile("third-rail-600"), on: .dc1500Overhead),
                       [.missingPantograph, .unsupportedVoltage(volts: 1_500)])
        XCTAssertEqual(Engine.blockers(try profile("third-rail-750"), on: .dc600ThirdRail), [.unsupportedVoltage(volts: 600)])
        XCTAssertEqual(Engine.blockers(try profile("dc1500-emu"), on: .dc750ThirdRail),
                       [.missingThirdRailShoe, .unsupportedVoltage(volts: 750)])
        XCTAssertEqual(Engine.blockers(try profile("tra-ac25-emu"), on: .nonElectrified), [.needsSelfPower])
        let diesel = try profile("diesel")
        for system in ElectrificationSystem.allCases {
            XCTAssertTrue(Engine.canRun(diesel, on: system), "\(system)")
            XCTAssertEqual(diesel.drawsPower(from: system), system == .nonElectrified, "\(system)")
        }
        XCTAssertTrue(Engine.canRun(try profile("triple-current-locomotive"), on: .ac20k50Hz))
        XCTAssertTrue(Engine.canRun(try profile("triple-current-locomotive"), on: .ac20k60Hz))
        XCTAssertTrue(Engine.canRun(try profile("shinkansen-dual-frequency"), on: .ac25k50Hz))
        XCTAssertTrue(Engine.canRun(try profile("thsr-700t"), on: .ac25k60Hz))
    }

    func testCrossings() throws {
        let moji = try boundary("moji")
        XCTAssertEqual(Engine.crossingBlockers(try profile("acdc-60hz-emu"), moji), [])
        XCTAssertEqual(Engine.crossingBlockers(try profile("triple-current-locomotive"), moji), [])
        XCTAssertEqual(Engine.crossingBlockers(try profile("acdc-50hz-emu"), moji), [.unsupportedFrequency(hertz: 60)])
        // Nothing goes through Ikoma or Fushimi, whatever the train.
        for id in ["ikoma", "nagoya-fushimi"] {
            let row = try boundary(id)
            for fleet in Spec.profiles {
                XCTAssertEqual(Engine.crossingBlockers(fleet, row).last, .boundaryClosed, "\(fleet.id) at \(id)")
            }
        }
        // Only a diesel goes on past the end of the wire.
        for id in ["sandiaoling", "kinosakionsen"] {
            let row = try boundary(id)
            let crossers = Spec.profiles.filter { Engine.crossingBlockers($0, row).isEmpty }.map(\.id)
            XCTAssertEqual(crossers, ["diesel"], id)
        }
    }

    // MARK: Coasting

    func testIntegerSquareRoot() {
        XCTAssertEqual([0, 1, 2, 15, 16, 17, 1_000_000, 999_999].map { Engine.isqrt($0) }, [0, 1, 1, 3, 4, 4, 1_000, 999])
        XCTAssertEqual(Engine.isqrt(Int64(3_037_000_499) * 3_037_000_499), 3_037_000_499)
        // Decision 1596 (REVIEW-L55 P3-9): the largest Int64 and its
        // neighbours, which overflowed in the first guess.
        XCTAssertEqual(Engine.isqrt(Int64.max), 3_037_000_499)
        XCTAssertEqual(Engine.isqrt(Int64.max - 1), 3_037_000_499)
        XCTAssertEqual(Engine.isqrt(Int64(3_037_000_499) * 3_037_000_499 - 1), 3_037_000_498)
        for value in Int64(0)...2_000 {
            let root = Engine.isqrt(value)
            XCTAssertTrue(root * root <= value && (root + 1) * (root + 1) > value, "\(value)")
        }
    }

    func testCoastingPhysics() {
        let none = Engine.coast(entryKmh: 100, metres: 0, gradeTenthsPermille: 0, resistance: .commuterEMU, rotatingMassPercent: 108)
        XCTAssertEqual(none, CoastingResult(exitKmh: 100, stalledAtMetre: nil))
        let level = Engine.coast(entryKmh: 100, metres: 400, gradeTenthsPermille: 0, resistance: .commuterEMU, rotatingMassPercent: 108)
        let up = Engine.coast(entryKmh: 100, metres: 400, gradeTenthsPermille: 100, resistance: .commuterEMU, rotatingMassPercent: 108)
        let down = Engine.coast(entryKmh: 100, metres: 400, gradeTenthsPermille: -100, resistance: .commuterEMU, rotatingMassPercent: 108)
        XCTAssertLessThan(up.exitKmh, level.exitKmh)
        XCTAssertLessThan(level.exitKmh, 100)
        XCTAssertLessThan(level.exitKmh, down.exitKmh)
        let stall = Engine.coast(entryKmh: 10, metres: 500, gradeTenthsPermille: 200, resistance: .commuterEMU, rotatingMassPercent: 108)
        XCTAssertEqual(stall.exitKmh, 0)
        XCTAssertNotNil(stall.stalledAtMetre)
        XCTAssertLessThan(stall.stalledAtMetre ?? .max, 500)
        // A faster entry never leaves slower.
        var last = -1
        for entry in stride(from: 0, through: 160, by: 5) {
            let exit = Engine.coast(entryKmh: entry, metres: 300, gradeTenthsPermille: 50, resistance: .intercityEMU, rotatingMassPercent: 108).exitKmh
            XCTAssertGreaterThanOrEqual(exit, last, "entry \(entry)")
            last = exit
        }
        // A Shinkansen at 300 km/h meets about 10 ‰.
        let r = Spec.RunningResistance.highSpeed
        XCTAssertEqual(r.a + r.b * 300 + r.c * 300 * 300 / 100, 10_000)
    }

    func testMinimumEntryIsTheSlowestThatPasses() throws {
        for (fleetID, boundaryID) in [("acdc-60hz-emu", "moji"), ("triple-current-locomotive", "tsuruga-minamiimajo"),
                                      ("tra-ac25-emu", "tra-hualien"), ("thsr-700t", "thsr-hsinchu-miaoli")] {
            let fleet = try profile(fleetID)
            let row = try boundary(boundaryID)
            let required = try XCTUnwrap(Engine.minimumEntryKmh(fleet, row, fromSideA: true), boundaryID)
            XCTAssertTrue(Engine.passes(fleet, row, grade: row.gradeTenthsPermille, entryKmh: required), boundaryID)
            if required > 0 {
                XCTAssertFalse(Engine.passes(fleet, row, grade: row.gradeTenthsPermille, entryKmh: required - 1), boundaryID)
            }
            XCTAssertEqual(Engine.coastingMetres(fleet, row), row.neutralSectionMetres + fleet.lengthMetres)
        }
    }

    func testVerdicts() throws {
        let emu = try profile("tra-ac25-emu")
        let qidu = try boundary("tra-qidu")
        XCTAssertEqual(Engine.assess(emu, qidu, fromSideA: true, entryKmh: 60, poweredInside: true), .poweredInsideNeutralSection)
        XCTAssertEqual(Engine.assess(emu, qidu, fromSideA: true, entryKmh: 95, poweredInside: false), .overSpeed(limitKmh: 90))
        guard case let .clear(exit) = Engine.assess(emu, qidu, fromSideA: true, entryKmh: 80, poweredInside: false) else {
            return XCTFail("EMU3000 at 80 km/h should coast through")
        }
        XCTAssertLessThan(exit, 80)
        guard case let .accelerateFirst(required) = Engine.assess(emu, qidu, fromSideA: true, entryKmh: 10, poweredInside: false) else {
            return XCTFail("a crawling EMU3000 must speed up first")
        }
        XCTAssertGreaterThan(required, 10)
        XCTAssertEqual(Engine.assess(emu, qidu, fromSideA: true, entryKmh: required, poweredInside: false),
                       .clear(exitKmh: Engine.coast(entryKmh: required, metres: Engine.coastingMetres(emu, qidu),
                                                    gradeTenthsPermille: qidu.gradeTenthsPermille, resistance: emu.resistance,
                                                    rotatingMassPercent: emu.rotatingMassPercent).exitKmh))
        // Downhill the other way, it rolls through from a standstill.
        XCTAssertEqual(Engine.minimumEntryKmh(emu, qidu, fromSideA: false), 0)

        let freight = try profile("triple-current-locomotive")
        let moji = try boundary("moji")
        guard case let .prohibitedLowSpeedEntry(required) = Engine.assess(freight, moji, fromSideA: true, entryKmh: 40, poweredInside: false,
                                                                         gradeOverride: 300) else {
            return XCTFail("a heavy freight on a 30 ‰ what-if must not enter")
        }
        XCTAssertGreaterThan(required ?? .max, Engine.entryLimitKmh(freight, moji))

        XCTAssertEqual(Engine.assess(try profile("shinkansen-60hz"), try boundary("fujikawa"), fromSideA: true, entryKmh: 285, poweredInside: true),
                       .groundSwitched)
        XCTAssertEqual(Engine.assess(try profile("diesel"), moji, fromSideA: true, entryKmh: 40, poweredInside: true), .selfPowered)
    }

    func testReferenceCases() throws {
        XCTAssertGreaterThanOrEqual(Spec.referenceCases.count, 12)
        var verdicts = Set<String>()
        var kinds = Set<Spec.BoundaryKind>()
        for row in Spec.referenceCases {
            let fleet = try profile(row.profile)
            let place = try boundary(row.boundary)
            let verdict = Engine.assess(fleet, place, fromSideA: row.fromSideA, entryKmh: row.entryKmh,
                                        poweredInside: row.poweredInside, gradeOverride: row.gradeOverride)
            XCTAssertEqual(Engine.verdictCode(verdict), row.expected, row.id)
            verdicts.insert(String(row.expected.prefix { $0 != ":" }))
            kinds.insert(place.kind)
        }
        XCTAssertEqual(verdicts, ["blocked", "overspeed", "groundSwitched", "selfPowered", "powered", "clear", "accelerate", "prohibited"])
        XCTAssertEqual(kinds, Set(Spec.BoundaryKind.allCases))
    }

    func testVerdictCodes() {
        XCTAssertEqual(Engine.verdictCode(.blocked([.missingPantograph, .unsupportedFrequency(hertz: 50), .boundaryClosed])),
                       "blocked:missingPantograph,unsupportedFrequency-50,boundaryClosed")
        XCTAssertEqual(Engine.verdictCode(.prohibitedLowSpeedEntry(requiredEntryKmh: nil)), "prohibited:none")
        XCTAssertEqual(Engine.verdictCode(.accelerateFirst(requiredEntryKmh: 31)), "accelerate:31")
    }

    // MARK: The game's own models

    func testModelKeysAreTheGames() {
        var keys: Set<String> = [
            Map3DJRWest223.key, Map3DJRWest225.key, Map3DHankyu1000.key, Map3DKintetsu8A.key, Map3DOsakaMetro66.key,
            Map3DOsakaMetro30000.key, Map3DOsakaMetro25.key, Map3DKitaOsaka9000.key,
            Map3DDanhaiLRT.key, Map3DAnkengLRT.key, Map3DKumamotoTram.key,
            Map3DKyushu815.key, Map3DKyushu885.key, Map3DKyushu787.key, Map3DKyushu883.key,
            Map3DN700S.key, Map3DKyushuN700.key, Map3DShinkansen500.key, Map3DSeries700.key, Map3DN700SKamome.key,
            Map3DEMU3000.setKey, Map3DEMU100.key, Map3DTHSR700T.key, Map3DKyushuKiha200.key,
        ]
        keys.formUnion(NagoyaWave1TimetableSpec.lines.flatMap(\.patterns).map(\.modelKey))
        for fleet in Spec.profiles {
            for key in fleet.modelKeys {
                XCTAssertTrue(keys.contains(key), "\(fleet.id): \(key)")
            }
        }
        XCTAssertTrue(try profile("third-rail-600").modelKeys.contains("nagoya-wave1/nagoya-subway-n1000"))
        XCTAssertEqual(try profile("thsr-700t").modelKeys, [Map3DTHSR700T.key])
    }

    // MARK: Pending

    func testPendingItems() {
        let items = Spec.pendingItems
        XCTAssertEqual(items, items.sorted())
        XCTAssertEqual(Set(items).count, items.count)
        for row in Spec.boundaries {
            XCTAssertEqual(items.contains(Spec.PendingItem(scope: row.id, field: "location")), row.location != .verified, row.id)
            XCTAssertEqual(items.contains(Spec.PendingItem(scope: row.id, field: "geometry")), row.geometry != .verified, row.id)
        }
        for extra in Spec.extraPendingItems {
            XCTAssertTrue(items.contains(extra))
        }
        XCTAssertEqual(items.count, 25)
    }

    // MARK: The checker on broken rows

    func testCheckerFindsBrokenRows() throws {
        var boundaries = Spec.boundaries
        boundaries.append(boundaries[0])
        XCTAssertTrue(Spec.problems(boundaries: boundaries).contains(.duplicateBoundary("moji")))

        boundaries = Spec.boundaries.map { row in
            guard row.id == "moji" else { return row }
            return Spec.BoundarySection(id: row.id, nameJA: row.nameJA, nameZH: row.nameZH, country: row.country, category: row.category,
                                        line: row.line, between: row.between, sideA: row.sideA, sideB: row.sideB, kind: .phaseBreak,
                                        passage: row.passage, neutralSectionMetres: row.neutralSectionMetres, gradeTenthsPermille: row.gradeTenthsPermille,
                                        lineSpeedKmh: row.lineSpeedKmh, minimumExitKmh: row.minimumExitKmh,
                                        location: row.location, geometry: row.geometry)
        }
        let kindProblems = Spec.problems(boundaries: boundaries)
        XCTAssertTrue(kindProblems.contains(.kindMismatch("moji")))
        XCTAssertTrue(kindProblems.contains(.sectionLength("moji")))

        XCTAssertTrue(Spec.problems(boundaries: Array(Spec.boundaries.prefix(8))).contains(.boundaryCount(8)))
        XCTAssertTrue(Spec.problems(lines: Spec.lines.filter { $0.system != .dc600Tramway }).contains(.systemWithoutLine(.dc600Tramway)))
        XCTAssertTrue(Spec.problems(profiles: Spec.profiles.filter { $0.id != "third-rail-600" }).contains(.systemWithoutProfile(.dc600ThirdRail)))
        let noDualCurrent = Spec.profiles.filter { !["acdc-60hz-emu", "triple-current-locomotive"].contains($0.id) }
        XCTAssertTrue(Spec.problems(profiles: noDualCurrent, cases: []).contains(.nobodyCrosses("moji")))

        let shoeless = Spec.profiles.map { row in
            guard row.id == "third-rail-600" else { return row }
            return Spec.TractionProfile(id: row.id, nameZH: row.nameZH, examples: row.examples, modelKeys: row.modelKeys, systems: row.systems,
                                        collectors: [.pantograph], selfPowered: false, resistance: row.resistance,
                                        rotatingMassPercent: row.rotatingMassPercent, maxKmh: row.maxKmh, lengthMetres: row.lengthMetres)
        }
        XCTAssertTrue(Spec.problems(profiles: shoeless).contains(.profileCollectors("third-rail-600")))

        let first = Spec.referenceCases[0]
        let wrong = Spec.ReferenceCase(id: first.id, profile: first.profile, boundary: first.boundary, fromSideA: first.fromSideA,
                                       entryKmh: first.entryKmh, poweredInside: first.poweredInside, expected: "clear:1")
        XCTAssertEqual(Spec.problems(cases: [wrong]), [.caseResult(first.id)])
        let unknown = Spec.ReferenceCase(id: "x", profile: "n800x", boundary: "moji", fromSideA: true, entryKmh: 1, poweredInside: false, expected: "")
        XCTAssertEqual(Spec.problems(cases: [unknown]), [.caseReference("x")])
    }
}
