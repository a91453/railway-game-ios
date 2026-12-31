import Foundation
@testable import GamePresentation
import XCTest

final class QuadRolloutGateTests: XCTestCase {
    private typealias ID = QuadLineCatalogIdentity
    private typealias Gate = QuadSaleRolloutGate
    private typealias Purchase = QuadAtomicAcquisitionTransaction
    private typealias Snapshot = Purchase.Snapshot
    private typealias Piece = QuadLeftoverLedger.Piece

    // Synthetic pack boundaries, prices and spans. No live sale is enabled.
    private func ready(_ id: ID = .core, price: Int64 = 300) -> Gate {
        let intervals = id == .candidate ? 24..<74 : 31..<63
        var requirements: [Gate.Requirement] = []
        var packs: [String: String] = [:]
        for number in intervals {
            let pack: String
            switch number {
            case ..<30: pack = "kansai-shiga"
            case ..<36: pack = "kansai-kyoto"
            case ..<49: pack = "kansai"
            default: pack = "kansai-hyogo"
            }
            packs[pack] = id.mapRevision
            requirements.append(.init(fromCode: "JR-A\(number)", toCode: "JR-A\(number + 1)", pack: pack))
        }
        return Gate(
            enabled: id, accepted: .init(identity: id, requirements: requirements, price: price),
            installed: .init(identity: id, packRevisions: packs, sections: Set(requirements)),
            readable: [.double33, .core33, .full51], canBuyQuad: true
        )
    }

    private func plan(_ id: ID = .core, offset: Int = 0) -> Purchase {
        var roles: [QuadLeftoverLedger.Role] = [.main1, .main2]
        if id != .legacy { roles += [.main3, .main4, .crossover, .depotLead, .branch] }
        let pieces = roles.enumerated().map { index, role in
            Piece(role: role, edgeID: offset + index + 1, footprint: role.rawValue,
                  pierIDs: [offset + 50, offset + 60 + index])
        }
        return Purchase(identity: id, pieces: pieces)
    }

    private func assertRefused(
        _ error: QuadRolloutFailure, _ purchase: Purchase, through gate: Gate, in before: Snapshot,
        line: UInt = #line
    ) {
        var world = before
        XCTAssertThrowsError(try purchase.apply(to: &world, through: gate), line: line) {
            XCTAssertEqual($0 as? QuadRolloutFailure, error, line: line)
        }
        XCTAssertEqual(world, before, line: line)
    }

    func testCleanInstallRequiresExplicitReleaseApprovalAndPurchaseCapability() throws {
        var world = Snapshot(mapRevision: "kansai-2026-12-base", balance: 900)
        assertRefused(.saleDisabled, plan(), through: Gate(), in: world)
        var gate = ready()
        gate.enabled = nil
        assertRefused(.saleDisabled, plan(), through: gate, in: world)
        gate.enabled = .core
        gate.accepted = ready(.legacy).accepted
        assertRefused(.notAccepted, plan(), through: gate, in: world)
        gate.accepted = ready().accepted
        gate.canBuyQuad = false
        assertRefused(.purchaseUnsupported, plan(), through: gate, in: world)
        gate.canBuyQuad = true
        gate.readable = [.double33]
        assertRefused(.purchaseUnsupported, plan(), through: gate, in: world)
        gate.readable.insert(.core33)
        try plan().apply(to: &world, through: gate)
        XCTAssertEqual(world.balance, 600)
        XCTAssertEqual(world.stationCount, 33)
        XCTAssertEqual(world.ownership, [.core])
        XCTAssertEqual(world.edges, [1, 2, 3, 4, 5, 6, 7])
    }

    func testCandidateRequiresItsOwnMapAndCompleteManifest() throws {
        let purchase = plan(.candidate)
        var gate = ready(.candidate)
        let base = Snapshot(mapRevision: ID.core.mapRevision, balance: 900)
        assertRefused(.wrongMapRevision, purchase, through: gate, in: base)
        var world = Snapshot(mapRevision: "kansai-west-candidate", balance: 900)
        gate.installed = ready().installed
        assertRefused(.wrongCatalogVersion, purchase, through: gate, in: world)
        gate = ready(.candidate)
        let release = try XCTUnwrap(gate.accepted)
        gate.accepted = .init(identity: .candidate, requirements: Array(release.requirements.dropLast()), price: 300)
        assertRefused(.notAccepted, purchase, through: gate, in: world)
        gate.accepted = release
        try purchase.apply(to: &world, through: gate)
        XCTAssertEqual(world.stationCount, 51)
        XCTAssertTrue(world.stations.isSuperset(of: ["JR-A24", "JR-A31", "JR-A63", "JR-A74"]))
    }

    func testMissingPackStalePackAndMissingSectionReportAllAffectedIntervals() {
        let world = Snapshot(mapRevision: ID.candidate.mapRevision, balance: 900)
        var gate = ready(.candidate)
        gate.installed?.packRevisions["kansai-shiga"] = nil
        gate.installed?.packRevisions["kansai-hyogo"] = ID.legacy.mapRevision
        let gap = Gate.Requirement(fromCode: "JR-A46", toCode: "JR-A47", pack: "kansai")
        gate.installed?.sections.remove(gap)
        func missing(_ numbers: Range<Int>, _ pack: String) -> [Gate.Missing] {
            numbers.map { n in
                .init(requirement: .init(fromCode: "JR-A\(n)", toCode: "JR-A\(n + 1)", pack: pack), packUnavailable: true)
            }
        }
        let expected = missing(24..<30, "kansai-shiga") + [Gate.Missing(requirement: gap, packUnavailable: false)]
            + missing(49..<74, "kansai-hyogo")
        assertRefused(.missingData(expected), plan(.candidate), through: gate, in: world)
        gate = ready(.candidate)
        gate.installed?.sections.remove(gap)
        assertRefused(.missingData([.init(requirement: gap, packUnavailable: false)]), plan(.candidate), through: gate, in: world)
    }

    func testOneIntervalCanRequireTwoPacksAndNoInstallationReportsEveryGap() throws {
        let world = Snapshot(mapRevision: ID.core.mapRevision, balance: 900)
        var gate = ready()
        let seam = Gate.Requirement(fromCode: "JR-A48", toCode: "JR-A49", pack: "kansai-hyogo")
        let requirements = try XCTUnwrap(gate.accepted).requirements + [seam]
        gate.accepted = .init(identity: .core, requirements: requirements, price: 300)
        assertRefused(.missingData([.init(requirement: seam, packUnavailable: false)]), plan(), through: gate, in: world)
        gate.installed = nil
        let gaps = requirements.map { Gate.Missing(requirement: $0, packUnavailable: true) }
        assertRefused(.missingData(gaps), plan(), through: gate, in: world)
    }

    func testSavedDoubleDoesNotUpgradeAndOwnershipSpansAllVersions() throws {
        var world = Snapshot(mapRevision: ID.legacy.mapRevision, balance: 900)
        try plan(.legacy).apply(to: &world, through: ready(.legacy, price: 100))
        let saved = try JSONEncoder().encode(world)
        let loaded = try ready().load(JSONDecoder().decode(Snapshot.self, from: saved))
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(loaded.edges, [1, 2])
        XCTAssertEqual(loaded.ownership.first?.layoutVersion.rawValue, "double-33")
        for id in [ID.legacy, .core, .candidate] {
            assertRefused(.alreadyOwned(.legacy), plan(id), through: ready(id), in: loaded)
        }
        world.removeService("jrwest:A")
        try plan(.core, offset: 100).apply(to: &world, through: ready(price: 450))
        XCTAssertEqual(world.balance, 350)
        XCTAssertEqual(world.stationCount, 33)
        XCTAssertEqual(world.ownership, [.core])
        XCTAssertEqual(world.edges, Array(101...107))
        XCTAssertEqual(world.ledger.groups.count, 1)
    }

    func testRollbackStopsOnlyNewPurchasesAndOldClientRefusesEvenRetainedQuadTrack() throws {
        let empty = Snapshot(mapRevision: ID.core.mapRevision, balance: 900)
        var world = empty
        var gate = ready()
        try plan().apply(to: &world, through: gate)
        gate.rollback = true
        assertRefused(.rollback, plan(), through: gate, in: empty)
        gate.enabled = .legacy
        gate.installed = nil
        gate.accepted = nil
        gate.canBuyQuad = false
        let loaded = try gate.load(world)
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(loaded.ledger.pieces.map(\.role), [.main1, .main2, .main3, .main4, .crossover, .depotLead, .branch])
        let oldClient = Gate()
        XCTAssertThrowsError(try oldClient.load(world)) {
            XCTAssertEqual($0 as? QuadRolloutFailure, .unsupportedSavedLayout(.core))
        }
        world.removeService("jrwest:A")
        XCTAssertEqual(try gate.load(world), world)
        XCTAssertThrowsError(try oldClient.load(world)) {
            XCTAssertEqual($0 as? QuadRolloutFailure, .unsupportedSavedLayout(.core))
        }
        var legacySale = ready(.legacy)
        legacySale.readable = [.double33]
        assertRefused(.unsupportedSavedLayout(.core), plan(.legacy), through: legacySale, in: world)
    }

    func testConflictingSavedOwnershipCannotChooseASecondTopology() throws {
        var world = Snapshot(mapRevision: ID.core.mapRevision, balance: 900)
        try plan().apply(to: &world, through: ready())
        world.ownership.append(.legacy)
        XCTAssertThrowsError(try ready().load(world)) {
            XCTAssertEqual($0 as? QuadRolloutFailure, .invalidTrackGroup)
        }
        world.ownership = [.legacy]
        XCTAssertThrowsError(try ready().load(world)) {
            XCTAssertEqual($0 as? QuadRolloutFailure, .invalidTrackGroup)
        }
    }

    func testLastBranchCollisionRollsBackTheEntirePurchaseIncludingClearing() throws {
        var world = Snapshot(mapRevision: ID.core.mapRevision, balance: 1_000, stations: ["existing"])
        let valid = plan(.core, offset: 100)
        let last = Piece(role: .branch, edgeID: 108, footprint: "depotLead", pierIDs: [888])
        let broken = Purchase(identity: .core, pieces: valid.pieces + [last])
        assertRefused(.overlappingEdge(108), broken, through: ready(), in: world)
        try plan(.legacy).apply(to: &world, through: ready(.legacy))
        world.removeService("jrwest:A")
        assertRefused(.overlappingEdge(108), broken, through: ready(), in: world)
        try valid.apply(to: &world, through: ready())
        XCTAssertEqual(world.balance, 400)
        XCTAssertEqual(world.stationCount, 34)
        XCTAssertEqual(world.edges, Array(101...107))
    }

    func testLeftoverPiecesStayGroupedAndInUseEdgesBlockClearingAndRepurchase() throws {
        var world = Snapshot(mapRevision: ID.core.mapRevision, balance: 1_000)
        try plan().apply(to: &world, through: ready())
        let line = "jrwest:A"
        let original = world.ledger
        XCTAssertThrowsError(try world.clearLeftovers(of: line)) {
            XCTAssertEqual($0 as? QuadRolloutFailure, .serviceStillActive)
        }
        world.runningLines[4] = [line, "other"]
        world.removeService(line)
        XCTAssertTrue(world.ownership.isEmpty)
        XCTAssertEqual(world.ledger, original)
        XCTAssertEqual(world.ledger.groups.first?.owner, .core)
        XCTAssertEqual(world.ledger.pieces, plan().pieces)
        XCTAssertEqual(world.runningLines[4], ["other"])
        XCTAssertThrowsError(try world.clearLeftovers(of: line)) {
            XCTAssertEqual($0 as? QuadRolloutFailure, .trackInUse(4))
        }
        XCTAssertEqual(world.ledger, original)
        let next = plan(.core, offset: 100)
        assertRefused(.trackInUse(4), next, through: ready(), in: world)
        try world.clearLeftovers(of: line, taking: [1, 2])
        XCTAssertEqual(world.ledger.groups.first?.owner, .core)
        XCTAssertEqual(world.edges, [3, 4, 5, 6, 7])
        XCTAssertEqual(world.ledger.pierIDs, [50, 62, 63, 64, 65, 66])
        world.runningLines = [:]
        world.occupiedEdges = [6]
        assertRefused(.trackInUse(6), next, through: ready(), in: world)
        world.occupiedEdges = []
        try next.apply(to: &world, through: ready(price: 425))
        XCTAssertEqual(world.balance, 275)
        XCTAssertEqual(world.ledger.groups.count, 1)
        XCTAssertEqual(world.ledger.pieces, next.pieces)
        XCTAssertTrue(world.ledger.pierIDs.isDisjoint(with: original.pierIDs))
        XCTAssertEqual(Set(world.ledger.pieces.map(\.footprint)).count, 7)
        world.removeService(line)
        try world.clearLeftovers(of: line)
        XCTAssertTrue(world.ledger.groups.isEmpty)
        XCTAssertTrue(world.ledger.pierIDs.isEmpty)
        XCTAssertTrue(world.edges.isEmpty)
    }

    func testMissingMainDuplicateEdgeAndUnaffordablePriceLeaveWorldUntouched() {
        let world = Snapshot(mapRevision: ID.core.mapRevision, balance: 300)
        let incomplete = Purchase(identity: .core, pieces: plan().pieces.filter { $0.role != .main3 })
        assertRefused(.invalidTrackGroup, incomplete, through: ready(), in: world)
        let duplicate = Piece(role: .branch, edgeID: 1, footprint: "spur", pierIDs: [])
        assertRefused(.overlappingEdge(1), Purchase(identity: .core, pieces: plan().pieces + [duplicate]), through: ready(), in: world)
        assertRefused(.insufficientBalance, plan(), through: ready(price: 301), in: world)
        assertRefused(.invalidPrice, plan(), through: ready(price: -1), in: world)
    }
}
