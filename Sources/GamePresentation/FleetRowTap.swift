import GameCore

/// Decision 1942: what a tap on a train's row in the fleet leads to. Over
/// the 3D map a train off the track has nothing there to look at, so the
/// tap goes to what puts it to work instead of closing the list on an
/// unchanged map.
public enum FleetRowTap: Equatable, Sendable {
    /// Back to the map with the train picked: it stands on the track, or
    /// the 2D map's details card says how it is.
    case showOnMap
    /// Its line's own page, where its trains are sent out.
    case openLine(LineID)
    /// A choice of the lines it can be given.
    case chooseLine
    /// The list of lines: none can take it yet, so one is made there.
    case openLines
}

extension GameSession {
    /// What a tap on train `id`'s row does, over the 3D map when `onMap3D`.
    public func fleetRowTap(on id: TrainID, onMap3D: Bool) -> FleetRowTap {
        guard onMap3D, let train = world.train(id: id), train.position == nil else { return .showOnMap }
        if let line = world.assignedLine(of: id) { return .openLine(line) }
        return offersAssignToLine(for: id) ? .chooseLine : .openLines
    }
}
