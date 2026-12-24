import GameCore

// The fleet overview's quick filters (decision 1952): the trains that are
// late, over full or off the track. Each asks what the row and the summary
// card already show, and joins the sort (``FleetSort``) and the search
// (``ListSearch``) without changing either's order or rule.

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
    /// Trains off the track, on a line or on none.
    case offTrack

    public func displayName(in language: DisplayLanguage) -> String {
        switch self {
        case .all: language.text("All", "全部")
        case .delayed: language.text("Delayed", "延誤")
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
        case .delayed: language.text("No train is delayed.", "目前沒有延誤的列車。")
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

extension GameWorld {
    /// `trains`, in their order, kept where `filter` shows them.
    public func fleet(_ trains: [Train], matching filter: FleetStatusFilter, in language: DisplayLanguage = .english) -> [Train] {
        guard filter != .all else { return trains }
        return trains.filter { shows($0, under: filter, in: language) }
    }

    /// How many of the world's trains each filter shows, whatever is
    /// searched for.
    public func fleetStatusCounts(in language: DisplayLanguage = .english) -> FleetStatusCounts {
        func count(_ filter: FleetStatusFilter) -> Int {
            trains.count { shows($0, under: filter, in: language) }
        }
        return FleetStatusCounts(
            all: trains.count, delayed: count(.delayed), overloaded: count(.overloaded), offTrack: count(.offTrack)
        )
    }

    /// A train off the track is neither late nor over full, as the summary
    /// card counts neither (``fleetLoadInfo()``).
    private func shows(_ train: Train, under filter: FleetStatusFilter, in language: DisplayLanguage) -> Bool {
        switch filter {
        case .all:
            return true
        case .delayed:
            guard train.position != nil,
                  case .late(let minutes)? = trainServiceStatus(of: train.id, in: language)?.punctuality
            else { return false }
            return minutes > 0
        case .overloaded:
            return train.position != nil && trainLoadInfo(of: train.id)?.isOverload == true
        case .offTrack:
            return train.position == nil
        }
    }
}
