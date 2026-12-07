import Foundation
import GameCore
import Map3DMeshData

/// FUSE-TERMINAL-HALL: the local studio's vaulted terminal hall
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/terminal-hall-2026-11/revision-2`, #819;
/// lessons in `docs/studio/lessons/terminal-hall.md`), written in with
/// `tools/train-models/glb_to_swift.py` (``Map3DTerminalHallMesh``):
/// a 36 × 20 × 15.6 m barrel-vaulted terminus hall with symmetrical red-brick
/// wings, a geometric station clock and a 6.62 m platform-side concourse opening.
///
/// The model's own space: metres, +x along the platforms, +y towards them
/// (the back), +z up, ground at z 0, origin in the middle of its plan.
enum Map3DTerminalHall {
    /// The colours of the mesh's palette indices, in the order given to
    /// `glb_to_swift.py`: terrazzo, redBrick, concrete, sidewalk, steel,
    /// tankSteel, roof, dark, playerRim.
    static let meshPalette: [UInt32] = [
        Map3DPalette.terrazzo, Map3DPalette.redBrick, Map3DPalette.concrete,
        Map3DPalette.sidewalk, Map3DPalette.steel, Map3DPalette.tankSteel,
        Map3DPalette.roof, Map3DPalette.dark, Map3DPalette.playerRim,
    ]

    /// The highest kit tier (0 = 特等, 1 = 一等, i.e. 3+ platforms) that
    /// qualifies as a large terminal station for the vaulted terminal hall.
    static let largeTerminusMaxTier = 1

    /// Decodes `terminal-hall-dome` (near) or `terminal-hall-dome-far` (far).
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = far ? "terminal-hall-dome-far" : "terminal-hall-dome"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }

    /// Whether station `id` is a terminus in `world`: it has at least one
    /// platform, and every platform's track edge leads only to dead ends
    /// (with no other non-depot station's platform along the way) in at least
    /// one direction.
    static func isTerminus(_ id: StationID, in world: GameWorld) -> Bool {
        let platforms = world.network.platforms(of: id)
        guard !platforms.isEmpty else { return false }
        var known: [TrackTraversal: Bool] = [:]
        return platforms.allSatisfy { platform in
            leadsToDeadEnd(from: platform, direction: .forward, of: id, in: world, known: &known)
                || leadsToDeadEnd(from: platform, direction: .backward, of: id, in: world, known: &known)
        }
    }

    /// Whether every way on from `platform` in `direction` ends at a dead end
    /// with no other non-depot station's platform ahead on the same edge or
    /// beyond it.
    private static func leadsToDeadEnd(from platform: TrackPlatform, direction: TrackEdgeDirection,
                                       of id: StationID, in world: GameWorld,
                                       known: inout [TrackTraversal: Bool]) -> Bool {
        let othersAhead = world.network.platforms(on: platform.edge).contains { other in
            guard other.station != id, world.station(id: other.station)?.isDepot != true else { return false }
            return direction == .forward ? other.end > platform.end : other.start < platform.start
        }
        guard !othersAhead, let edge = world.network.edge(platform.edge) else { return false }
        let node = direction == .forward ? edge.to : edge.from
        guard let end = world.network.node(node)?.end(of: platform.edge) else { return false }
        for exit in end.exits {
            guard let next = world.network.edge(exit), next.from != next.to,
                  leadsToDeadEnd(TrackTraversal(edge: exit, direction: next.from == node ? .forward : .backward),
                                 of: id, in: world, known: &known)
            else { return false }
        }
        return true
    }

    /// Whether every way on from `traversal`, without turning round, ends at a
    /// dead end with no platform of a station other than `id` (except a depot).
    private static func leadsToDeadEnd(_ traversal: TrackTraversal, of id: StationID, in world: GameWorld,
                                       known: inout [TrackTraversal: Bool]) -> Bool {
        if let answer = known[traversal] { return answer }
        known[traversal] = false
        guard let edge = world.network.edge(traversal.edge),
              !world.network.platforms(on: traversal.edge).contains(where: { $0.station != id && world.station(id: $0.station)?.isDepot != true })
        else { return false }
        let node = traversal.direction == .forward ? edge.to : edge.from
        guard let end = world.network.node(node)?.end(of: traversal.edge) else { return false }
        for exit in end.exits {
            guard let next = world.network.edge(exit), next.from != next.to,
                  leadsToDeadEnd(TrackTraversal(edge: exit, direction: next.from == node ? .forward : .backward),
                                 of: id, in: world, known: &known)
            else { return false }
        }
        known[traversal] = true
        return true
    }
}

/// FUSE-TERMINAL-HALL: the local studio's flagship commercial station building
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/terminal-hall-2026-11/revision-2`, #819;
/// lessons in `docs/studio/lessons/terminal-hall.md`), written in with
/// `tools/train-models/glb_to_swift.py --centimetres`
/// (``Map3DStationCommercialBuildingMesh``): a 48 × 24 × 34 m podium-and-tower
/// station building with a 3rd-floor garden terrace and navy roof crown.
///
/// Uses `perMetre: 100` because its 34.0 m height exceeds the 32.767 m Int16
/// millimetre limit.
enum Map3DStationCommercialBuilding {
    /// The colours of the mesh's palette indices, in the order given to
    /// `glb_to_swift.py`: terrazzo, concrete, steel, tankSteel, roof, dark,
    /// playerRim, crown.
    static let meshPalette: [UInt32] = [
        Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.steel,
        Map3DPalette.tankSteel, Map3DPalette.roof, Map3DPalette.dark,
        Map3DPalette.playerRim, Map3DPalette.crown,
    ]

    /// Decodes `station-building-commercial` (near) or
    /// `station-building-commercial-far` (far) at 1 cm precision.
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = far ? "station-building-commercial-far" : "station-building-commercial"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, perMetre: 100)
    }
}

/// FUSE-TERMINAL-HALL: flagship exterior upgrade for generic regional stations.
/// Top-tier station commerce (``StationCommerceLevel/mall``) upgrades the
/// station house to the flagship commercial tower; otherwise a large terminus
/// (3+ platforms at the end of a line) uses the vaulted terminal hall.
enum Map3DStationFlagship: Equatable, Sendable {
    case terminalHall
    case commercialBuilding

    static func building(profile: Map3DStationKit.Profile, tier: Int, commerce: StationCommerceLevel?,
                         terminus: Bool) -> Map3DStationFlagship? {
        guard profile == .regional else { return nil }
        if commerce == .mall { return .commercialBuilding }
        if terminus, tier <= Map3DTerminalHall.largeTerminusMaxTier { return .terminalHall }
        return nil
    }

    func model(far: Bool = false) -> Map3DModelPack.Model? {
        switch self {
        case .terminalHall: Map3DTerminalHall.model(far: far)
        case .commercialBuilding: Map3DStationCommercialBuilding.model(far: far)
        }
    }
}

extension StationKitBuilder {
    /// FUSE-TERMINAL-HALL: places `flagship` with its platform-side back (+y)
    /// at x `back` towards −x (the kit's platform side), matching
    /// ``genericStation(_:at:far:)`` and ``oldGroundStation(_:back:far:)``.
    mutating func flagshipStation(_ flagship: Map3DStationFlagship, back: Float, far: Bool = false) {
        guard let model = flagship.model(far: far) else { return }
        add(model, at: Map3DPoint(back + model.maximum.y, 0.25, 0), angle: -Float.pi / 2)
    }
}

extension Map3DStationCommercialBuilding {
    static var encoded: [String: String] { Map3DMeshData.Map3DStationCommercialBuildingMesh.encoded }
}

extension Map3DTerminalHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DTerminalHallMesh.encoded }
}
