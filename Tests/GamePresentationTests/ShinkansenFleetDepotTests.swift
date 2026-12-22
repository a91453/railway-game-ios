import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1485: ``ShinkansenFleetDepotSpec`` against
/// `tools/japan-corridor/shinkansen_fleet_depot_spec.json` row by row, the
/// Tokaido's sixteen-car rule, the four Shinkansen portals of
/// ``BorderPortalCatalog``, and the overnight stabling at the depots.
final class ShinkansenFleetDepotTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private let spec = ShinkansenFleetDepotSpec.standard

    // MARK: - The contract, as JSON

    private struct Contract: Decodable {
        struct Electrification: Decodable {
            var gaugeMm: Int
            var power: String
        }

        struct Requirement: Decodable {
            var cars: Int
            var meters: Int
        }

        struct Section: Decodable {
            var id: ShinkansenCorridorSection
            var nameJA: String
            var systemID: String
            var network: String?
            var endsJA: [String]
            var regions: [RegionID]
            var maxKmh: Int
            var platformCars: Int
            var allowedCars: [Int]
            var portals: [String]
        }

        struct Speed: Decodable {
            var section: ShinkansenCorridorSection
            var kmh: Int
        }

        struct Model: Decodable {
            var status: String
            var key: String?
            var proposedKey: String?
            var standInKey: String?
        }

        struct Formation: Decodable {
            var id: String
            var series: String
            var operatorsJA: [String]
            var cars: Int
            var lengthM: Double
            var topKmh: Int
            var services: [String]
            var speeds: [Speed]
            var model: Model
        }

        struct Portal: Decodable {
            var id: String
            var section: ShinkansenCorridorSection
            var from: RegionID
            var to: RegionID
            var handoverKmh: Int
        }

        struct TrackGroup: Decodable {
            var id: String
            var kind: ShinkansenTrackGroupKind
            var maxCars: Int?
            var tracks: Int?
            var trackNumbers: [Int]?
            var trackCountSource: ShinkansenTrackCountSource
        }

        struct Depot: Decodable {
            var id: String
            var nameJA: String
            var operatorJA: String
            var region: RegionID
            var sections: [ShinkansenCorridorSection]
            var accessJA: String
            var trackGroups: [TrackGroup]
        }

        struct Demand: Decodable {
            var formation: String
            var sets: Int
        }

        struct Placed: Decodable {
            var formation: String
            var trackGroup: String
            var sets: Int
        }

        struct Need: Decodable {
            var cars: Int
            var tracks: Int
        }

        struct Night: Decodable {
            var depot: String
            var expected: ShinkansenBalanceExpectation
            var lastInbound: [Demand]
            var firstOutbound: [Demand]
            var expectedPlan: [Placed]?
            var requiredMinimumTracks: [Need]?
        }

        struct Window: Decodable {
            var start: String
            var end: String
        }

        struct Overnight: Decodable {
            var basis: String
            var lastInboundWindow: Window
            var firstOutboundWindow: Window
            var depots: [Night]
        }

        struct Run: Decodable {
            var formation: String
            var section: ShinkansenCorridorSection
            var reason: String
        }

        struct Crossing: Decodable {
            var formation: String
            var portal: String
        }

        struct Stabling: Decodable {
            var formation: String
            var trackGroup: String
        }

        struct Forbidden: Decodable {
            var runs: [Run]
            var crossings: [Crossing]
            var stabling: [Stabling]
        }

        struct Pending: Decodable {
            var id: String
            var scope: String
            var detail: String
        }

        var decision: Int
        var task: String
        var electrification: Electrification
        var platformRequirementM: [Requirement]
        var tokaidoUniformCars: Int
        var sections: [Section]
        var formations: [Formation]
        var portals: [Portal]
        var depots: [Depot]
        var overnight: Overnight
        var forbidden: Forbidden
        var pendingItems: [Pending]
    }

    private func loadContract() throws -> Contract {
        let url = Self.root.appendingPathComponent("tools/japan-corridor/shinkansen_fleet_depot_spec.json")
        return try JSONDecoder().decode(Contract.self, from: Data(contentsOf: url))
    }

    private static func minutes(_ clock: String) -> Int {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : -1
    }

    private static func demands(_ rows: [Contract.Demand]) -> [ShinkansenStablingDemand] {
        rows.map { ShinkansenStablingDemand($0.formation, $0.sets) }
    }

    // MARK: - Row by row

    func testHeaderAndPlatformsMatchContract() throws {
        let contract = try loadContract()
        XCTAssertEqual(contract.decision, 1485)
        XCTAssertEqual(contract.task, "SHINKANSEN-FLEET-DEPOT-OPERATIONS-SPEC")
        XCTAssertEqual(contract.electrification.gaugeMm, spec.gaugeMillimetres)
        XCTAssertEqual(contract.electrification.power, "AC 25 kV 60 Hz")
        XCTAssertEqual(contract.platformRequirementM.map { ShinkansenPlatformRequirement($0.cars, $0.meters) }, spec.platformRequirements)
        XCTAssertEqual(contract.tokaidoUniformCars, spec.tokaidoUniformCars)
    }

    func testSectionsMatchContract() throws {
        let rows = try loadContract().sections.map {
            ShinkansenSectionSpec(
                id: $0.id, nameJA: $0.nameJA, systemID: $0.systemID, network: $0.network, endsJA: $0.endsJA,
                regions: $0.regions, maxKmh: $0.maxKmh, platformCars: $0.platformCars, allowedCars: $0.allowedCars,
                portalIDs: $0.portals
            )
        }
        XCTAssertEqual(rows, spec.sections)
    }

    func testFormationsMatchContract() throws {
        let rows = try loadContract().formations.map { row -> ShinkansenFormationSpec in
            let model: ShinkansenModelAssignment = row.model.status == "in-game"
                ? .inGame(key: row.model.key ?? "")
                : .pendingNewModel(proposedKey: row.model.proposedKey ?? "", standInKey: row.model.standInKey)
            return ShinkansenFormationSpec(
                id: row.id, series: row.series, cars: row.cars, lengthDecimetres: Int((row.lengthM * 10).rounded()),
                topKmh: row.topKmh, speeds: row.speeds.map { ShinkansenSectionSpeed($0.section, $0.kmh) },
                services: row.services, operatorsJA: row.operatorsJA, model: model
            )
        }
        XCTAssertEqual(rows, spec.formations)
    }

    func testPortalsAndDepotsMatchContract() throws {
        let contract = try loadContract()
        XCTAssertEqual(contract.portals.map {
            ShinkansenPortalRule(portalID: $0.id, section: $0.section, fromRegion: $0.from, toRegion: $0.to, handoverKmh: $0.handoverKmh)
        }, spec.portals)
        XCTAssertEqual(contract.depots.map { depot in
            ShinkansenDepotSpec(
                id: depot.id, nameJA: depot.nameJA, operatorJA: depot.operatorJA, region: depot.region, sections: depot.sections,
                accessJA: depot.accessJA,
                trackGroups: depot.trackGroups.map {
                    ShinkansenTrackGroup(id: $0.id, kind: $0.kind, maxCars: $0.maxCars, tracks: $0.tracks,
                                         trackNumbers: $0.trackNumbers, source: $0.trackCountSource)
                }
            )
        }, spec.depots)
    }

    func testOvernightAndPendingMatchContract() throws {
        let contract = try loadContract()
        XCTAssertEqual(contract.overnight.basis, "game-baseline")
        XCTAssertEqual(Self.minutes(contract.overnight.lastInboundWindow.start), spec.lastInboundWindow.startMinute)
        XCTAssertEqual(Self.minutes(contract.overnight.lastInboundWindow.end), spec.lastInboundWindow.endMinute)
        XCTAssertEqual(Self.minutes(contract.overnight.firstOutboundWindow.start), spec.firstOutboundWindow.startMinute)
        XCTAssertEqual(Self.minutes(contract.overnight.firstOutboundWindow.end), spec.firstOutboundWindow.endMinute)
        XCTAssertEqual(contract.overnight.depots.map {
            ShinkansenOvernightBalance(depotID: $0.depot, expected: $0.expected,
                                       lastInbound: Self.demands($0.lastInbound), firstOutbound: Self.demands($0.firstOutbound))
        }, spec.overnight)
        XCTAssertEqual(contract.pendingItems.map { ShinkansenPendingItem(id: $0.id, scope: $0.scope) }, spec.pendingItems)
        XCTAssertTrue(contract.pendingItems.allSatisfy { !$0.detail.isEmpty })
    }

    func testInvariantsHold() {
        XCTAssertEqual(spec.validateAllInvariants(), [])
    }

    // MARK: - Sections and regions

    func testTokaidoRunsOnlySixteenCars() {
        XCTAssertEqual(spec.section(.tokaido)?.allowedCars, [16])
        for formation in spec.formations {
            XCTAssertEqual(spec.canOperate(formationID: formation.id, onSection: .tokaido), formation.cars == 16, formation.id)
        }
        XCTAssertTrue(spec.canOperate(formationID: "n700s-16", in: .jpTokyo))
        XCTAssertFalse(spec.canOperate(formationID: "n700-7000-8000", in: .jpTokyo))
        XCTAssertFalse(spec.canOperate(formationID: "n700-7000-8000", in: .jpNagoya))
        XCTAssertFalse(spec.canOperate(formationID: "500-v", in: .jpNagoya))
        XCTAssertEqual(spec.maxSpeedKmh(formationID: "n700s-16", in: .jpTokyo), 285)
        XCTAssertEqual(spec.maxSpeedKmh(formationID: "n700a-16", in: .jpNagoya), 285)
        XCTAssertEqual(spec.maxSpeedKmh(formationID: "n700s-16", in: .jpSanyo), 300)
    }

    func testSanyoAndKyushuTakeEightCars() {
        for id in ["n700-7000-8000", "700-7000", "500-v"] {
            XCTAssertTrue(spec.canOperate(formationID: id, onSection: .sanyo), id)
            XCTAssertTrue(spec.canOperate(formationID: id, in: .jpKansai), id)
            XCTAssertTrue(spec.canOperate(formationID: id, in: .jpSanyo), id)
            XCTAssertTrue(spec.canOperate(formationID: id, in: .fukuoka), id)
        }
        XCTAssertTrue(spec.canOperate(formationID: "n700-7000-8000", onSection: .kyushu))
        XCTAssertFalse(spec.canOperate(formationID: "700-7000", onSection: .kyushu))
        XCTAssertFalse(spec.canOperate(formationID: "500-v", onSection: .kyushu))
        XCTAssertFalse(spec.canOperate(formationID: "n700s-16", onSection: .kyushu))
        XCTAssertFalse(spec.canOperate(formationID: "n700a-16", onSection: .kyushu))
        XCTAssertEqual(spec.maxSpeedKmh(formationID: "n700-7000-8000", in: .fukuoka), 300)
        XCTAssertEqual(spec.maxSpeedKmh(formationID: "700-7000", in: .jpSanyo), 285)
        XCTAssertEqual(spec.maxSpeedKmh(formationID: "500-v", in: .jpSanyo), 285)
        XCTAssertNil(spec.maxSpeedKmh(formationID: "500-v", in: .jpTokyo))
        XCTAssertNil(spec.maxSpeedKmh(formationID: "no-such-set", in: .jpSanyo))
    }

    func testNishiKyushuRunsItsOwnSixCars() {
        XCTAssertTrue(spec.canOperate(formationID: "n700s-8000-kamome", onSection: .nishiKyushu))
        for section in [ShinkansenCorridorSection.tokaido, .sanyo, .kyushu] {
            XCTAssertFalse(spec.canOperate(formationID: "n700s-8000-kamome", onSection: section), section.rawValue)
        }
        XCTAssertFalse(spec.canOperate(formationID: "800-6", onSection: .nishiKyushu))
        XCTAssertEqual(spec.maxSpeedKmh(formationID: "n700s-8000-kamome", in: .fukuoka), 260)
        XCTAssertNil(spec.maxSpeedKmh(formationID: "n700s-8000-kamome", in: .jpSanyo))
        XCTAssertTrue(spec.canStable(formationID: "n700s-8000-kamome", inTrackGroup: "omura-stabling"))
        XCTAssertFalse(spec.canStable(formationID: "n700s-8000-kamome", inTrackGroup: "hakata-arrival"))
    }

    func testModelsAreTheGamesOwn() {
        XCTAssertEqual(spec.formation(id: "n700s-16")?.model, .inGame(key: Map3DN700S.key))
        XCTAssertEqual(spec.formation(id: "n700-7000-8000")?.model, .inGame(key: Map3DKyushuN700.key))
        XCTAssertEqual(spec.formation(id: "500-v")?.model, .inGame(key: Map3DShinkansen500.key))
        XCTAssertEqual(spec.formation(id: "n700s-8000-kamome")?.model, .inGame(key: Map3DN700SKamome.key))
        XCTAssertEqual(spec.formation(id: "800-6")?.model, .inGame(key: Map3DKyushu800.key))
        XCTAssertEqual(spec.formation(id: "n700a-16")?.model, .inGame(key: Map3DN700A.key))
        XCTAssertEqual(spec.formation(id: "n700a-16")?.model.drawnKey, Map3DN700A.key)
        XCTAssertEqual(spec.formation(id: "700-7000")?.model.drawnKey, Map3DSeries700.key)
        XCTAssertEqual(Map3DN700A.cars, spec.formation(id: "n700a-16")?.cars)
        XCTAssertEqual(Map3DKyushuN700.cars, spec.formation(id: "n700-7000-8000")?.cars)
        XCTAssertEqual(Map3DShinkansen500.cars, spec.formation(id: "500-v")?.cars)
        XCTAssertEqual(Map3DN700SKamome.cars, spec.formation(id: "n700s-8000-kamome")?.cars)
        XCTAssertEqual(Map3DKyushu800.cars, spec.formation(id: "800-6")?.cars)
    }

    // MARK: - Portals

    func testFourShinkansenPortalsOfTheCatalog() {
        let ids = ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]
        XCTAssertEqual(spec.portals.map(\.portalID), ids)
        for rule in spec.portals {
            let portal = BorderPortalCatalog.portal(id: rule.portalID)
            XCTAssertEqual(portal?.fromRegion, rule.fromRegion, rule.portalID)
            XCTAssertEqual(portal?.toRegion, rule.toRegion, rule.portalID)
            XCTAssertEqual(portal.map { Int($0.handoverSpeedLimitKmh) }, rule.handoverKmh, rule.portalID)
        }
        XCTAssertEqual(spec.handoverSpeedKmh(formationID: "n700s-16", portalID: "portal-tokaido-east"), 285)
        XCTAssertEqual(spec.handoverSpeedKmh(formationID: "n700s-16", portalID: "portal-tokaido-central"), 285)
        XCTAssertEqual(spec.handoverSpeedKmh(formationID: "n700s-16", portalID: "portal-sanyo-kansai"), 275)
        XCTAssertEqual(spec.handoverSpeedKmh(formationID: "n700s-16", portalID: "portal-kanmon"), 300)
        XCTAssertEqual(spec.handoverSpeedKmh(formationID: "n700-7000-8000", portalID: "portal-kanmon"), 300)
        XCTAssertEqual(spec.handoverSpeedKmh(formationID: "500-v", portalID: "portal-kanmon"), 285)
        XCTAssertEqual(spec.handoverSpeedKmh(formationID: "700-7000", portalID: "portal-sanyo-kansai"), 275)
        XCTAssertTrue(spec.canCross(formationID: "n700-7000-8000", portalID: "portal-sanyo-kansai"))
        XCTAssertFalse(spec.canCross(formationID: "n700-7000-8000", portalID: "portal-tokaido-central"))
        XCTAssertFalse(spec.canCross(formationID: "n700-7000-8000", portalID: "portal-tokaido-east"))
        XCTAssertFalse(spec.canCross(formationID: "n700s-16", portalID: "portal-hokuriku-south"))
        XCTAssertFalse(spec.canCross(formationID: "n700s-16", portalID: "portal-nowhere"))
    }

    func testForbiddenRunsCrossingsAndStablingOfTheContract() throws {
        let forbidden = try loadContract().forbidden
        XCTAssertFalse(forbidden.runs.isEmpty)
        for run in forbidden.runs {
            XCTAssertFalse(spec.canOperate(formationID: run.formation, onSection: run.section), "\(run.formation) \(run.reason)")
        }
        for crossing in forbidden.crossings {
            XCTAssertFalse(spec.canCross(formationID: crossing.formation, portalID: crossing.portal), crossing.formation)
        }
        for stabling in forbidden.stabling {
            XCTAssertFalse(spec.canStable(formationID: stabling.formation, inTrackGroup: stabling.trackGroup),
                           "\(stabling.formation) on \(stabling.trackGroup)")
        }
    }

    // MARK: - Overnight stabling

    func testHiroshimaTrackClasses() {
        XCTAssertTrue(spec.canStable(formationID: "500-v", inTrackGroup: "hiroshima-arrival-8"))
        XCTAssertTrue(spec.canStable(formationID: "500-v", inTrackGroup: "hiroshima-arrival-16"))
        XCTAssertTrue(spec.canStable(formationID: "n700s-16", inTrackGroup: "hiroshima-arrival-16"))
        XCTAssertFalse(spec.canStable(formationID: "n700s-16", inTrackGroup: "hiroshima-arrival-8"))
        XCTAssertFalse(spec.canStable(formationID: "500-v", inTrackGroup: "hiroshima-inspection"))
        XCTAssertFalse(spec.canStable(formationID: "500-v", inTrackGroup: "hiroshima-stabling"))

        // Eight-car tracks first, then the sixteen-car ones are borrowed.
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("500-v", 8)], depotID: "hiroshima"), .success(
            ShinkansenStablingPlan(depotID: "hiroshima", assignments: [
                .init(formationID: "500-v", trackGroupID: "hiroshima-arrival-8", sets: 6),
                .init(formationID: "500-v", trackGroupID: "hiroshima-arrival-16", sets: 2),
            ])
        ))
        // Sixteen-car sets never go on the eight-car tracks, even when free.
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("n700s-16", 4)], depotID: "hiroshima"),
                       .failure(.insufficientCapacity(formationID: "n700s-16", unplacedSets: 1)))
        // Sixteen-car sets take their tracks first, whatever the order given.
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("700-7000", 9), .init("n700s-16", 1)], depotID: "hiroshima"),
                       .failure(.insufficientCapacity(formationID: "700-7000", unplacedSets: 1)))
        // Over the nine tracks there is.
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("500-v", 10)], depotID: "hiroshima"),
                       .failure(.insufficientCapacity(formationID: "500-v", unplacedSets: 1)))
    }

    func testStablingErrors() {
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("n700s-16", 1)], depotID: "oi"),
                       .failure(.capacityPending(formationID: "n700s-16", unplacedSets: 1)))
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("500-v", 1)], depotID: "okayama"),
                       .failure(.insufficientCapacity(formationID: "500-v", unplacedSets: 1)))
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("n700-7000-8000", 1)], depotID: "oi"),
                       .failure(.formationNotServed(formationID: "n700-7000-8000", depotID: "oi")))
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("500-v", -1)], depotID: "hiroshima"),
                       .failure(.invalidDemand(formationID: "500-v", sets: -1)))
        XCTAssertEqual(spec.assignOvernightStabling(demands: [.init("e5", 1)], depotID: "hiroshima"),
                       .failure(.unknownFormation(formationID: "e5")))
        XCTAssertEqual(spec.assignOvernightStabling(demands: [], depotID: "sendai"),
                       .failure(.unknownDepot(depotID: "sendai")))
        XCTAssertEqual(spec.assignOvernightStabling(demands: [], depotID: "hiroshima"),
                       .success(ShinkansenStablingPlan(depotID: "hiroshima", assignments: [])))
    }

    func testEveryNightOfTheContract() throws {
        for night in try loadContract().overnight.depots {
            guard let balance = spec.overnight.first(where: { $0.depotID == night.depot }) else {
                XCTFail("no night for \(night.depot)")
                continue
            }
            switch spec.balance(of: balance) {
            case let .balanced(plan):
                XCTAssertEqual(night.expected, .balanced, night.depot)
                XCTAssertEqual(plan.assignments, (night.expectedPlan ?? []).map {
                    ShinkansenStablingAssignment(formationID: $0.formation, trackGroupID: $0.trackGroup, sets: $0.sets)
                }, night.depot)
            case let .pending(need):
                XCTAssertEqual(night.expected, .pending, night.depot)
                XCTAssertEqual(need, (night.requiredMinimumTracks ?? []).map { ShinkansenTrackNeed($0.cars, $0.tracks) }, night.depot)
            case let outcome:
                XCTFail("\(night.depot): \(outcome)")
            }
        }
    }

    func testNightMustBeConserved() throws {
        var night = try XCTUnwrap(spec.overnight.first { $0.depotID == "hiroshima" })
        night.firstOutbound[2].sets = 3
        XCTAssertEqual(spec.balance(of: night), .notConserved(formationID: "n700-7000-8000"))
        night.firstOutbound[2].sets = 2
        night.lastInbound[4].sets = 4
        night.firstOutbound[4].sets = 4
        XCTAssertEqual(spec.balance(of: night), .failed(.insufficientCapacity(formationID: "500-v", unplacedSets: 2)))
    }

    // MARK: - Breaking the contract

    private func problems(_ change: (inout ShinkansenFleetDepotSpec) -> Void) -> [String] {
        var broken = spec
        change(&broken)
        return broken.validateAllInvariants()
    }

    private func index(of id: String, in spec: ShinkansenFleetDepotSpec) -> Int {
        spec.formations.firstIndex { $0.id == id } ?? -1
    }

    func testEightCarsOnTheTokaidoIsCaught() {
        let found = problems { spec in
            let i = index(of: "n700-7000-8000", in: spec)
            spec.formations[i].speeds.append(.init(.tokaido, 285))
        }
        XCTAssertTrue(found.contains { $0.contains("n700-7000-8000 is listed on tokaido but does not fit it") }, "\(found)")
        let opened = problems { spec in
            spec.sections[0].allowedCars = [8, 16]
            let i = index(of: "n700-7000-8000", in: spec)
            spec.formations[i].speeds.append(.init(.tokaido, 285))
        }
        XCTAssertTrue(opened.contains { $0.contains("tokaido must run only 16-car sets") }, "\(opened)")
        XCTAssertTrue(opened.contains { $0.contains("n700-7000-8000 (8 cars) may run on the Tokaido") }, "\(opened)")
    }

    func testOverSpeedIsCaught() {
        let found = problems { spec in
            spec.formations[index(of: "500-v", in: spec)].speeds[0].kmh = 300
            spec.formations[index(of: "n700s-16", in: spec)].speeds[0].kmh = 300
        }
        XCTAssertTrue(found.contains("500-v over its top speed on sanyo"), "\(found)")
        XCTAssertTrue(found.contains("n700s-16 over tokaido's 285 km/h"), "\(found)")
    }

    func testPortalOutOfStepIsCaught() {
        let found = problems { spec in
            spec.portals[2].handoverKmh = 300
            spec.portals[3].fromRegion = .jpKansai
            spec.portals.append(ShinkansenPortalRule(portalID: "portal-shin-kanmon", section: .sanyo, fromRegion: .fukuoka,
                                                     toRegion: .jpSanyo, handoverKmh: 300))
        }
        XCTAssertTrue(found.contains { $0.hasPrefix("portal-sanyo-kansai hands over at 275") }, "\(found)")
        XCTAssertTrue(found.contains("portal-kanmon joins other regions in BorderPortalCatalog"), "\(found)")
        XCTAssertTrue(found.contains("portal-shin-kanmon is not in BorderPortalCatalog"), "\(found)")
        let dropped = problems { _ = $0.portals.removeFirst() }
        XCTAssertTrue(dropped.contains("portal-tokaido-east has no rule"), "\(dropped)")
    }

    func testDepotOutOfShapeIsCaught() {
        let found = problems { spec in
            spec.depots[4].trackGroups[1].trackNumbers = [18, 19]
            spec.depots[0].trackGroups[0].source = .publicSingleSource
            spec.depots[2].region = .jpHokuriku
            spec.pendingItems.removeAll { $0.scope == "hiroshima-stabling" }
        }
        XCTAssertTrue(found.contains("hiroshima-arrival-16 numbers 2 tracks, counts 3"), "\(found)")
        XCTAssertTrue(found.contains("oi-stabling: a count must be pending exactly when it is unknown"), "\(found)")
        XCTAssertTrue(found.contains("torikai is outside the corridor"), "\(found)")
        XCTAssertTrue(found.contains("hiroshima-stabling is unknown but not in pendingItems"), "\(found)")
    }

    func testModelAndNightOutOfShapeAreCaught() {
        let found = problems { spec in
            spec.formations[index(of: "500-v", in: spec)].model = .inGame(key: "shinkansen500x")
            spec.formations[index(of: "700-7000", in: spec)].model = .pendingNewModel(proposedKey: "n700s", standInKey: nil)
            spec.overnight[3].firstOutbound[4].sets = 4
            spec.overnight[3].lastInbound[4].sets = 4
        }
        XCTAssertTrue(found.contains("500-v: no model shinkansen500x"), "\(found)")
        XCTAssertTrue(found.contains("700-7000: n700s already exists"), "\(found)")
        XCTAssertTrue(found.contains { $0.hasPrefix("hiroshima is failed") }, "\(found)")
    }

    // MARK: - Determinism and Codable

    func testDeterministicAndCodable() throws {
        let demands: [ShinkansenStablingDemand] = [.init("700-7000", 3), .init("n700s-16", 1), .init("500-v", 2), .init("n700a-16", 1)]
        let first = spec.assignOvernightStabling(demands: demands, depotID: "hiroshima")
        XCTAssertEqual(first, spec.assignOvernightStabling(demands: demands, depotID: "hiroshima"))
        let plan = try first.get()
        XCTAssertEqual(plan.assignments.map(\.formationID), ["n700s-16", "n700a-16", "700-7000", "500-v"])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(spec)
        XCTAssertEqual(data, try encoder.encode(spec))
        XCTAssertEqual(try JSONDecoder().decode(ShinkansenFleetDepotSpec.self, from: data), spec)
        XCTAssertEqual(try JSONDecoder().decode(ShinkansenStablingPlan.self, from: encoder.encode(plan)), plan)
        let outcomes: [ShinkansenBalanceOutcome] = spec.overnight.map(spec.balance(of:)) + [
            .failed(.capacityPending(formationID: "n700s-16", unplacedSets: 1)), .notConserved(formationID: "500-v"),
        ]
        XCTAssertEqual(try JSONDecoder().decode([ShinkansenBalanceOutcome].self, from: encoder.encode(outcomes)), outcomes)
    }
}
