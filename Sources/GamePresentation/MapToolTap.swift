import GameCore

/// Decision 1859 (UI-D2): what a tap on the map does with the tool chosen,
/// one rule for the 2D map (`MapView`), the 3D map (`Map3DPreviewScreen`)
/// and the network overview, so a tool can never answer a tap on one and
/// not on another. Before this each map kept its own list, and a tool the
/// 3D map's list lacked sent the player back to the 2D map.
///
/// Every tool takes a place in the plan (``GameCore/PlanPoint``) and how
/// far a finger reaches there: which map the finger was on makes no
/// difference to it.
public enum MapToolTap: CaseIterable, Hashable, Sendable {
    /// Buying the map tile by tile: the tile under the finger.
    case buyLand
    /// Track, platforms, taking track down, passing loops, depots, cable cars.
    case network
    /// Putting up, demolishing or selling a building, and zoning.
    case building
    /// Buses, roads and ferries.
    case bus
    /// No tool takes it: the map looks at what is there, or picks a station.
    case select

    /// The tool a tap goes to. Buying land comes first (it is done with the
    /// tools put away), then the tool chosen; while the stations of a line
    /// are picked on the map (`picksStations`: the 2D map beside the lines
    /// panel) no tool takes it.
    public static func route(tool: ConstructionTool, isChoosingMapTile: Bool, picksStations: Bool = false) -> MapToolTap {
        if picksStations { return .select }
        if isChoosingMapTile { return .buyLand }
        return switch tool {
        case .network: .network
        case .building: .building
        case .bus: .bus
        case .select, .train: .select
        }
    }
}

extension GameSession {
    /// Where a tap on any map goes now (``MapToolTap/route(tool:isChoosingMapTile:picksStations:)``).
    public func mapToolTap(picksStations: Bool = false) -> MapToolTap {
        MapToolTap.route(tool: tool, isChoosingMapTile: isChoosingMapTile, picksStations: picksStations)
    }

    /// Gives a tap at `point`, reaching `reach` world units, to the tool it
    /// goes to. `false`, and nothing done, when none takes it: each map then
    /// looks at what is there in its own way.
    @discardableResult
    public func tapChosenTool(at point: PlanPoint, reach: Int64, picksStations: Bool = false) -> Bool {
        switch mapToolTap(picksStations: picksStations) {
        case .buyLand: tapMapExpansion(at: point)
        case .network: tapNetwork(at: point, reach: reach)
        case .building: tapBuildingTool(at: point, reach: reach)
        case .bus: tapBusTool(at: point, reach: reach)
        case .select: return false
        }
        return true
    }
}
