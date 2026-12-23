// Decision 1890: one tap into the driver's cab of a train on the 3D map and
// one tap back out: from a train's tag straight into its cab, and on the
// follow bar the Cab button in, the same button again out. Only which view
// the camera takes; the flight between them is the follow camera's own.

extension Map3DFollow.View {
    /// The view chosen on a train's follow bar: the Cab button, tapped
    /// while the train is followed from the cab, goes back out of it to
    /// `outside` (``wayOutOfCab(kept:from:to:)``); any other choice is
    /// taken as it is.
    ///
    /// A subscript, so the app binds the bar to it by key path
    /// (`$followView[leavingCabTo: …]`): the bar may be laid out off the
    /// main thread, where a binding made of the screen's own closures must
    /// not be read.
    public subscript(leavingCabTo outside: Map3DFollow.View) -> Map3DFollow.View {
        get { self }
        set { self = newValue == .cab && self == .cab ? outside : newValue }
    }

    /// Where the way out of the cab goes once the view turned from `old` to
    /// `new`: the view the cab was entered from, `kept` otherwise. The
    /// platform of the next stop is a view the train may have run too far
    /// from since, so from there it is behind the train.
    public static func wayOutOfCab(kept: Map3DFollow.View, from old: Map3DFollow.View, to new: Map3DFollow.View) -> Map3DFollow.View {
        guard new == .cab, old != .cab else { return kept }
        return old == .station ? .back : old
    }
}
