import GameCore

// The fleet overview's quick filters (decision 1952): the trains that are
// late, over full or off the track. Each asks what the row and the summary
// card already show, and joins the sort (``FleetSort``) and the search
// (``ListSearch``) without changing either's order or rule.
//
// Decision 2070: they are read every tick the sheet is open, so they read
// the world's numbers (``GameWorld/lateness(of:)``), never the row's words,
// and look at each train once (``FleetStatusIndex``).

/// Which trains the fleet overview shows.
public enum FleetStatusFilter: String, CaseIterable, Hashable, Sendable {
    /// Every train.
    case all
    /// Trains on the track running a minute or more late, as
    /// ``FleetSort/late`` puts first.
    case delayed
    /// Trains on the track over their rated capacity
    /// (``TrainLoadInfo/isOverload``).
    case overloaded
    /// Trains off the track, on a line or on none, and (decision 2070)
    /// those without a service standing in a depot, as the row's "In
    /// depot" badge says (``GameWorld/depotState(of:)``).
    case offTrack

    public func displayName(in language: DisplayLanguage) -> String {
        switch self {
        case .all: language.text("All", "全部")
        case .delayed: language.text("Delayed", "誤點")
        case .overloaded: language.text("Overloaded", "過載")
        case .offTrack: language.text("Off track", "未上軌")
        }
    }

    /// The filter with how many trains it shows: "Delayed (3)".
    public func title(count: Int, in language: DisplayLanguage) -> String {
        let name = displayName(in: language)
        return language.text("\(name) (\(count))", "\(name) (\(count))")
    }

    /// What the list says when the filter alone leaves it empty.
    public func emptyText(in language: DisplayLanguage) -> String {
        switch self {
        case .all: language.text("No train matches.", "沒有符合的列車。")
        case .delayed: language.text("No train is delayed.", "目前沒有誤點的列車。")
        case .overloaded: language.text("No train is overloaded.", "目前沒有過載的列車。")
        case .offTrack: language.text("No train is off the track.", "目前沒有未上軌的列車。")
        }
    }
}

/// How many trains each ``FleetStatusFilter`` shows. A train both late and
/// over full counts in both, so the parts need not add up to ``all``.
public struct FleetStatusCounts: Equatable, Hashable, Sendable {
    public var all = 0
    public var delayed = 0
    public var overloaded = 0
    public var offTrack = 0

    public init(all: Int = 0, delayed: Int = 0, overloaded: Int = 0, offTrack: Int = 0) {
        self.all = all
        self.delayed = delayed
        self.overloaded = overloaded
        self.offTrack = offTrack
    }

    public subscript(filter: FleetStatusFilter) -> Int {
        switch filter {
        case .all: all
        case .delayed: delayed
        case .overloaded: overloaded
        case .offTrack: offTrack
        }
    }
}

/// Which of the filters other than ``FleetStatusFilter/all`` show a train.
struct FleetTrainMarks: OptionSet, Hashable, Sendable {
    let rawValue: UInt8

    static let delayed = FleetTrainMarks(rawValue: 1 << 0)
    static let overloaded = FleetTrainMarks(rawValue: 1 << 1)
    static let offTrack = FleetTrainMarks(rawValue: 1 << 2)

    func shows(under filter: FleetStatusFilter) -> Bool {
        switch filter {
        case .all: true
        case .delayed: contains(.delayed)
        case .overloaded: contains(.overloaded)
        case .offTrack: contains(.offTrack)
        }
    }
}

/// Decision 2070: every train of the world looked at once, for the counts
/// on the filters and the list under the one chosen, read together once a
/// frame (``GameWorld/fleetStatusIndex()``).
public struct FleetStatusIndex: Sendable {
    /// How many of the world's trains each filter shows.
    public let counts: FleetStatusCounts
    /// The marks of each train that has any.
    private let marks: [TrainID: FleetTrainMarks]

    init(counts: FleetStatusCounts, marks: [TrainID: FleetTrainMarks]) {
        self.counts = counts
        self.marks = marks
    }

    /// `trains`, in their order, kept where `filter` shows them; under a
    /// filter other than ``FleetStatusFilter/all``, only the world's.
    public func fleet(_ trains: [Train], matching filter: FleetStatusFilter) -> [Train] {
        guard filter != .all else { return trains }
        return trains.filter { marks[$0.id]?.shows(under: filter) == true }
    }
}

extension GameWorld {
    /// `trains`, in their order, kept where `filter` shows them.
    public func fleet(_ trains: [Train], matching filter: FleetStatusFilter) -> [Train] {
        guard filter != .all else { return trains }
        let hasDepot = stations.contains(where: \.isDepot)
        return trains.filter { fleetMarks(of: $0, hasDepot: hasDepot).shows(under: filter) }
    }

    /// How many of the world's trains each filter shows, whatever is
    /// searched for.
    public func fleetStatusCounts() -> FleetStatusCounts {
        fleetStatusIndex().counts
    }

    /// Decision 2070: the world's trains looked at once, in one loop, for
    /// both the counts and the filtered list.
    public func fleetStatusIndex() -> FleetStatusIndex {
        let hasDepot = stations.contains(where: \.isDepot)
        var counts = FleetStatusCounts(all: trains.count)
        var marks: [TrainID: FleetTrainMarks] = [:]
        for train in trains {
            let found = fleetMarks(of: train, hasDepot: hasDepot)
            guard !found.isEmpty else { continue }
            marks[train.id] = found
            if found.contains(.delayed) { counts.delayed += 1 }
            if found.contains(.overloaded) { counts.overloaded += 1 }
            if found.contains(.offTrack) { counts.offTrack += 1 }
        }
        return FleetStatusIndex(counts: counts, marks: marks)
    }

    /// Which filters show `train` (`hasDepot`: whether the world has a
    /// depot at all). A train off the track, or standing in a depot without
    /// a service, is neither late nor over full, as the summary card counts
    /// neither (``fleetLoadInfo()``).
    ///
    /// - Off the track: unplaced, or what ``depotState(of:)`` calls
    ///   ``TrainDepotState/inDepot``, read here without asking whether the
    ///   world has a depot for every train.
    /// - Delayed: a minute or more late by ``lateness(of:)``, as
    ///   ``Punctuality/init(lateness:)`` makes it ``Punctuality/late(minutes:)``
    ///   on the row (``trainServiceStatus(of:in:)``), without making the
    ///   row's words.
    func fleetMarks(of train: Train, hasDepot: Bool) -> FleetTrainMarks {
        guard train.position != nil else { return .offTrack }
        if hasDepot, train.execution == nil,
           stationsStoppedAt(by: train.id).contains(where: { station(id: $0)?.isDepot == true }) {
            return .offTrack
        }
        var marks: FleetTrainMarks = []
        if let seconds = lateness(of: train.id), case .late(let minutes) = Punctuality(lateness: seconds), minutes > 0 {
            marks.insert(.delayed)
        }
        if trainLoadInfo(of: train.id)?.isOverload == true {
            marks.insert(.overloaded)
        }
        return marks
    }
}
