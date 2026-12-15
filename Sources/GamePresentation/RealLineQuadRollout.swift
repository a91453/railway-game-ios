// Decision 1377. A value-only rehearsal of purchase and clearing. Nothing
// here declares a line for sale or changes GameWorld or its save format.

struct QuadLineCatalogIdentity: Hashable, Sendable, Codable {
    enum Layout: String, Sendable, Codable {
        case double33 = "double-33"
        case core33 = "quad-core-33-v1"
        case full51 = "quad-51-candidate"
    }

    let realLineID: String
    let layoutVersion: Layout
    let mapRevision: String

    static let legacy = Self(realLineID: "jrwest:A", layoutVersion: .double33, mapRevision: "kansai-2026-12-base")
    static let core = Self(realLineID: "jrwest:A", layoutVersion: .core33, mapRevision: "kansai-2026-12-base")
    static let candidate = Self(realLineID: "jrwest:A", layoutVersion: .full51, mapRevision: "kansai-west-candidate")

    var stationCodes: [String] {
        let numbers = layoutVersion == .full51 ? 24...74 : 31...63
        return numbers.map { "JR-A\($0)" }
    }
}

enum QuadRolloutFailure: Error, Equatable, Sendable, Codable {
    case alreadyOwned(QuadLineCatalogIdentity)
    case saleDisabled, rollback, notAccepted
    case unsupportedSavedLayout(QuadLineCatalogIdentity)
    case purchaseUnsupported, wrongMapRevision, wrongCatalogVersion
    case missingData([QuadSaleRolloutGate.Missing])
    case invalidPrice, insufficientBalance
    case invalidTrackGroup
    case overlappingEdge(Int)
    case serviceStillActive, trackInUse(Int)
}

struct QuadSaleRolloutGate: Equatable, Sendable, Codable {
    typealias Identity = QuadLineCatalogIdentity

    /// One station interval can touch more than one pack. The approved
    /// manifest is independent of the data found on the device.
    struct Requirement: Hashable, Sendable, Codable {
        let fromCode: String
        let toCode: String
        let pack: String
    }

    struct Missing: Equatable, Sendable, Codable {
        let requirement: Requirement
        /// A section can be absent even in an installed, current pack.
        let packUnavailable: Bool
    }

    struct Release: Equatable, Sendable, Codable {
        let identity: Identity
        let requirements: [Requirement]
        /// Current estimate in whole units for this release.
        let price: Int64
    }

    struct Installation: Equatable, Sendable, Codable {
        let identity: Identity
        var packRevisions: [String: String]
        var sections: Set<Requirement>
    }

    var enabled: Identity?
    var accepted: Release?
    var installed: Installation?
    var readable: Set<Identity.Layout> = [.double33]
    var canBuyQuad = false
    var rollback = false

    /// Reading and displaying a saved group needs no current offer, even
    /// when the service has gone and only part of its track remains.
    func load(_ saved: QuadAtomicAcquisitionTransaction.Snapshot) throws(QuadRolloutFailure)
        -> QuadAtomicAcquisitionTransaction.Snapshot {
        let groups = saved.ledger.groups
        for identity in saved.ownership + groups.map(\.owner) {
            guard readable.contains(identity.layoutVersion) else { throw .unsupportedSavedLayout(identity) }
        }
        guard Set(saved.ownership.map(\.realLineID)).count == saved.ownership.count,
              Set(groups.map(\.owner.realLineID)).count == groups.count else { throw .invalidTrackGroup }
        for group in groups {
            if let active = saved.ownership.first(where: { $0.realLineID == group.owner.realLineID }),
               active != group.owner { throw .invalidTrackGroup }
        }
        return saved
    }

    func quote(for identity: Identity, in world: QuadAtomicAcquisitionTransaction.Snapshot) throws(QuadRolloutFailure) -> Int64 {
        if let owned = world.ownership.first(where: { $0.realLineID == identity.realLineID }) {
            throw .alreadyOwned(owned)
        }
        guard !rollback else { throw .rollback }
        guard enabled == identity else { throw .saleDisabled }
        guard [Identity.legacy, .core, .candidate].contains(identity),
              let release = accepted, release.identity == identity else { throw .notAccepted }
        guard readable.contains(identity.layoutVersion), identity.layoutVersion == .double33 || canBuyQuad else {
            throw .purchaseUnsupported
        }
        // A client unable to read a retained group cannot replace it.
        _ = try load(world)
        guard world.mapRevision == identity.mapRevision else { throw .wrongMapRevision }
        if let installed, installed.identity != identity { throw .wrongCatalogVersion }

        // An incomplete manifest must not excuse a missing interval. The
        // precise pack boundaries come from the release, not stop indices.
        let codes = identity.stationCodes
        var packs: Set<String> = ["kansai", "kansai-kyoto", "kansai-hyogo"]
        if identity.layoutVersion == .full51 { packs.insert("kansai-shiga") }
        let required = release.requirements
        let next = Dictionary(uniqueKeysWithValues: zip(codes, codes.dropFirst()))
        guard packs.isSubset(of: required.map(\.pack)), Set(required).count == required.count,
              Set(required.map(\.fromCode)) == Set(next.keys),
              required.allSatisfy({ !$0.pack.isEmpty && next[$0.fromCode] == $0.toCode }) else {
            throw .notAccepted
        }
        var missing: [Missing] = []
        for section in required {
            let unavailable = installed?.packRevisions[section.pack] != identity.mapRevision
            if unavailable || installed?.sections.contains(section) != true {
                missing.append(Missing(requirement: section, packUnavailable: unavailable))
            }
        }
        guard missing.isEmpty else { throw .missingData(missing) }
        guard release.price > 0 else { throw .invalidPrice }
        return release.price
    }
}

/// Physical groups outlive their service. A pier shared by several pieces
/// stands until its last supporting piece is removed.
struct QuadLeftoverLedger: Equatable, Sendable, Codable {
    enum Role: String, CaseIterable, Sendable, Codable {
        case main1, main2, main3, main4, crossover, depotLead, branch
    }

    struct Piece: Equatable, Sendable, Codable {
        let role: Role
        let edgeID: Int
        /// Stable physical span including track and level, independent
        /// of the edge number assigned by this purchase.
        let footprint: String
        let pierIDs: [Int]
    }

    struct Group: Equatable, Sendable, Codable {
        let owner: QuadLineCatalogIdentity
        var pieces: [Piece]
    }

    fileprivate(set) var groups: [Group] = []
    var pieces: [Piece] { groups.flatMap(\.pieces) }
    var pierIDs: Set<Int> { Set(pieces.flatMap(\.pierIDs)) }

    /// Check every selected edge before taking up any of them. Route use
    /// includes other lines that pass through without calling here.
    fileprivate mutating func clear(
        lineID: String, taking selected: Set<Int>?, inUse: Set<Int>
    ) throws(QuadRolloutFailure) {
        guard let index = groups.firstIndex(where: { $0.owner.realLineID == lineID }) else { return }
        let removing = groups[index].pieces.filter { selected?.contains($0.edgeID) ?? true }
        if let used = removing.first(where: { inUse.contains($0.edgeID) }) {
            throw .trackInUse(used.edgeID)
        }
        let ids = Set(removing.map(\.edgeID))
        groups[index].pieces.removeAll { ids.contains($0.edgeID) }
        if groups[index].pieces.isEmpty { groups.remove(at: index) }
    }
}

struct QuadAtomicAcquisitionTransaction: Equatable, Sendable, Codable {
    typealias Identity = QuadLineCatalogIdentity
    typealias Piece = QuadLeftoverLedger.Piece

    /// Transient inputs and outputs for checking a proposed purchase.
    struct Snapshot: Equatable, Sendable, Codable {
        let mapRevision: String
        var balance: Int64
        var ownership: [Identity] = []
        var stations: Set<String> = []
        var ledger = QuadLeftoverLedger()
        var runningLines: [Int: Set<String>] = [:]
        var occupiedEdges: Set<Int> = []

        var stationCount: Int { stations.count }
        var edges: [Int] { ledger.pieces.map(\.edgeID) }

        mutating func removeService(_ lineID: String) {
            ownership.removeAll { $0.realLineID == lineID }
            for edge in runningLines.keys {
                runningLines[edge]?.remove(lineID)
                if runningLines[edge]?.isEmpty == true { runningLines[edge] = nil }
            }
        }

        mutating func clearLeftovers(of lineID: String, taking edges: Set<Int>? = nil) throws(QuadRolloutFailure) {
            guard !ownership.contains(where: { $0.realLineID == lineID }) else { throw .serviceStillActive }
            let inUse = occupiedEdges.union(runningLines.compactMap { $0.value.isEmpty ? nil : $0.key })
            try ledger.clear(lineID: lineID, taking: edges, inUse: inUse)
        }
    }

    let identity: Identity
    let pieces: [Piece]

    /// Requote against today's release and stage even the clearing in the
    /// copy. A failed last branch leaves the previous group intact.
    func apply(to world: inout Snapshot, through gate: QuadSaleRolloutGate) throws(QuadRolloutFailure) {
        let price = try gate.quote(for: identity, in: world)
        guard world.balance >= price else { throw .insufficientBalance }
        var draft = world
        try draft.clearLeftovers(of: identity.realLineID)
        draft.balance -= price
        draft.ownership.append(identity)
        draft.stations.formUnion(identity.stationCodes)

        let roles = Set(pieces.map(\.role))
        if identity.layoutVersion == .double33 {
            guard roles.contains(.main1), roles.contains(.main2),
                  !roles.contains(.main3), !roles.contains(.main4) else { throw .invalidTrackGroup }
        } else {
            guard roles == Set(QuadLeftoverLedger.Role.allCases) else { throw .invalidTrackGroup }
        }
        let standing = draft.ledger.pieces
        var ids = Set(standing.map(\.edgeID))
        var spans = Set(standing.map(\.footprint))
        var group = QuadLeftoverLedger.Group(owner: identity, pieces: [])
        for role in QuadLeftoverLedger.Role.allCases {
            for piece in pieces where piece.role == role {
                guard !piece.footprint.isEmpty else { throw .invalidTrackGroup }
                guard ids.insert(piece.edgeID).inserted, spans.insert(piece.footprint).inserted else {
                    throw .overlappingEdge(piece.edgeID)
                }
                group.pieces.append(piece)
            }
        }
        draft.ledger.groups.append(group)
        world = draft
    }
}
