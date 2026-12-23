import GameCore

/// Decision 1859 (UI-D2): what the 3D map's building bar says of a tool
/// from its More menu, and what its ✕, ↶ and ✓ do: what to tap first, then
/// what was picked, its price or why it cannot be built. The words, the
/// price and the commands are the 2D map's own.
public struct Map3DToolDraft: Hashable, Sendable {
    /// What to tap, what is picked, or why it cannot be built.
    public var text: String
    public var isProblem = false
    /// Whether something is picked, to let go of or to confirm.
    public var isBegun = false
    /// Whether what was picked last can be taken back alone.
    public var canStepBack = false
    public var price: Money?
    public var canConfirm = false
    /// The ✓'s words; `nil` for a tool that needs no ✓.
    public var confirmTitle: String?
}

extension GameSession {
    /// The bar's draft for the tool chosen, or `nil` for one with a banner
    /// of its own (track, stations, the city, removing, trains).
    public var map3DToolDraft: Map3DToolDraft? {
        switch map3DQuickBuildTool {
        case .passingLoop:
            let loop = networkLoopPreview
            return Map3DToolDraft(
                text: networkDraftText(), isProblem: loop?.problem != nil, isBegun: networkEdgePoint != nil, price: loop?.cost,
                canConfirm: loop.map { $0.problem == nil } ?? false, confirmTitle: language.text("Add Passing Loop", "加待避線")
            )
        case .depot:
            let yard = networkDepotPreview
            return Map3DToolDraft(
                text: networkDraftText(), isProblem: yard?.problem != nil, isBegun: networkDepotEnd != nil, price: yard?.cost,
                canConfirm: yard.map { $0.problem == nil } ?? false, confirmTitle: language.text("Lay Depot Sidings", "鋪機廠停車線")
            )
        case .cableway:
            let cable = cablewayPreview
            return Map3DToolDraft(
                text: networkDraftText(), isProblem: cable?.problem != nil, isBegun: !cablewayDraft.isEmpty, canStepBack: !cablewayDraft.isEmpty,
                price: cable?.price, canConfirm: cable.map { $0.problem == nil } ?? false, confirmTitle: language.text("Build Cable Car", "蓋纜車")
            )
        case .track, .station, .city, .remove, .train, nil:
            return nil
        }
    }

    /// The bar's ✓: builds what the tool has picked, as the 2D map's does.
    public func confirmMap3DTool() {
        switch map3DQuickBuildTool {
        case .passingLoop: addPassingLoop()
        case .depot: addDepotYard()
        case .cableway: buildCableway()
        case .track, .station, .city, .remove, .train, nil: break
        }
    }

    /// The bar's ✕: lets go of what the tool has picked, the tool kept.
    public func cancelMap3DTool() {
        switch map3DQuickBuildTool {
        case .passingLoop, .depot, .cableway: clearNetworkDraft()
        case .track, .station, .city, .remove, .train, nil: break
        }
    }

    /// The bar's ↶: takes back what was picked last.
    public func stepBackMap3DTool() {
        switch map3DQuickBuildTool {
        case .cableway: undoCablewayStop()
        case .passingLoop, .depot, .track, .station, .city, .remove, .train, nil: break
        }
    }

    /// Where a tap on the 3D map aims with the tool chosen (decision 1859).
    public var map3DToolAim: Map3DToolAim {
        guard tool == .network, networkMode != .cableway else { return .ground }
        return .track
    }
}

/// Decision 1859: what a finger on the 3D map is taken to point at: the
/// track drawn under it, which stands higher than the ground behind it, or
/// the ground itself, past any track beside it.
public enum Map3DToolAim: Hashable, Sendable {
    case track
    case ground
}
