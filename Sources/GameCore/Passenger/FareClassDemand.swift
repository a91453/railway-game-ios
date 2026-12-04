// The fare class's effect on demand (decision 1138).
//
// A train's riders pay its fare class times the trip's fare
// (``Train/fareClass``, ``GameWorld/chargeFares(_:from:to:highSpeed:stateTrack:fareClass:)``),
// and fewer set out on a line whose trains are dearer: the pair's ordinary
// and intercity trips are kept as the reference's fare curve
// (``FareRules/demandFactor(fare:baseline:)``, `metroFareDemandPenaltyForFare`)
// keeps a fare of the class against a baseline of the fare itself, so a
// class of 1.2 keeps 921 in a thousand, 1.55 keeps 725, 1.8 keeps 587, 2.0
// keeps 487 and 2.5 keeps 288. The tourists and the riders of the
// company's schools, hospitals and venues come as they did: a sightseeing
// train is what they come for.
//
// A line's class is the mean of its trains' (those of its own service and
// of its patterns), since a rider boards whichever comes; a line with no
// train, and every line of a company that keeps no books, has the fare
// itself. A pair's line is the first its best way rides, the line whose
// train its riders pay on.

extension GameWorld {
    /// The fare class of line `id`: the mean of its assigned trains'
    /// (``Train/fareClass``), to the nearest thousandth, half up; the fare
    /// itself (``Train/standardFareClass``) for a line with no train or
    /// that does not exist.
    public func fareClass(ofLine id: LineID) -> Int64 {
        guard let line = line(id: id) else { return Train.standardFareClass }
        return Self.meanFareClass(line.assignedTrains.compactMap { train(id: $0)?.fareClass })
    }

    /// The mean of `classes`, half up; the fare itself for none.
    public static func meanFareClass(_ classes: [Int64]) -> Int64 {
        guard !classes.isEmpty else { return Train.standardFareClass }
        let count = Int64(classes.count)
        return (classes.reduce(0, +) * 2 + count) / (count * 2)
    }

    /// How much of a pair's demand a line of `fareClass` keeps, in
    /// thousandths: the reference's fare curve at the class.
    public static func fareClassKeep(_ fareClass: Int64) -> Int64 {
        FareRules.demandFactor(fare: Money(fareClass), baseline: Money(Train.standardFareClass))
    }

    /// Each line's keep that is not the whole, for a plan: empty for a
    /// company that keeps no books and while every train has the fare
    /// itself, as every world before decision 1138.
    func fareClassKeeps() -> [LineID: Int64] {
        guard accounts.mode == .management, trains.contains(where: { $0.fareClass != Train.standardFareClass }) else { return [:] }
        let classes = Dictionary(uniqueKeysWithValues: trains.map { ($0.id, $0.fareClass) })
        var keeps: [LineID: Int64] = [:]
        for line in lines {
            let keep = Self.fareClassKeep(Self.meanFareClass(line.assignedTrains.compactMap { classes[$0] }))
            if keep != 1_000 { keeps[line.id] = keep }
        }
        return keeps
    }

    /// `trips` as line `line`'s fare class leaves them, rounded half up.
    static func fareClassKept(_ trips: Int64, on line: LineID, keeps: [LineID: Int64]) -> Int64 {
        guard trips > 0, let keep = keeps[line] else { return trips }
        return (trips * keep + 500) / 1_000
    }
}
