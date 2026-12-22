import GameCore

// Decision 224, option 1C: the company's titles (decision 181) as the
// stations of a line, the company's train standing between the title it
// holds and the next, as far along as its score has come; and the seven
// measures of the rank as the cars of a train, each filled as far as its
// points go.

/// The titles as a line, and where the company stands on it.
public struct PromotionLine: Equatable, Sendable {
    /// Every title, the lowest first.
    public let titles: [CompanyTitle]
    /// Where the train stands, from 0 (the first title) to
    /// `titles.count - 1` (the top): the index of the title held plus how
    /// far its score has come towards the next.
    public let position: Double

    public init(rank: CompanyRank) {
        titles = CompanyTitle.allCases
        let index = titles.firstIndex(of: rank.title) ?? 0
        position = Double(index) + (rank.title.next == nil ? 0 : StationMasterTitleProgress.progress(score: rank.score, title: rank.title))
    }

    /// Whether title `index` has been reached.
    public func isReached(_ index: Int) -> Bool {
        Double(index) <= position + 1e-9
    }

    /// Index of the company's current (highest held) title in ``titles``.
    public var currentTitleIndex: Int {
        guard !titles.isEmpty else { return 0 }
        return min(titles.count - 1, max(0, Int(position)))
    }

    /// Geometry for drawing the 15-station promotion line cleanly on both narrow
    /// phones and wide tablets (decision 1804): enforces a comfortable minimum
    /// step between station dots (enabling horizontal scrolling when the
    /// container is narrower) and guarantees that the current and next title
    /// labels never overlap or clip outside `[0, trackWidth]`.
    public struct Layout: Equatable, Sendable {
        public enum LabelAlignment: Equatable, Sendable {
            case leading, center, trailing
        }

        public struct LabelFrame: Equatable, Sendable {
            public let x: Double
            public let width: Double
            public let alignment: LabelAlignment

            public var maxX: Double { x + width }
        }

        public static let defaultInset: Double = 14
        public static let minimumStationSpacing: Double = 34
        public static let labelGap: Double = 6

        public let stationCount: Int
        public let availableWidth: Double
        public let preferredTitleWidth: Double
        public let inset: Double
        public let trackWidth: Double

        public init(
            stationCount: Int,
            availableWidth: Double,
            preferredTitleWidth: Double,
            inset: Double = Self.defaultInset
        ) {
            self.stationCount = max(1, stationCount)
            let safeAvailable = max(0, availableWidth)
            self.availableWidth = safeAvailable
            self.preferredTitleWidth = max(1, preferredTitleWidth)
            self.inset = inset
            let minimumWidth = 2 * inset + Double(max(1, self.stationCount - 1)) * Self.minimumStationSpacing
            trackWidth = max(safeAvailable, minimumWidth)
        }

        /// Whether the track is wider than the container and should scroll
        /// horizontally with the current station centered.
        public var scrollsHorizontally: Bool {
            availableWidth > 0 && trackWidth > availableWidth + 0.5
        }

        /// The usable width between the first and last station centers.
        public var span: Double {
            max(0, trackWidth - 2 * inset)
        }

        /// The x-coordinate of `position` (0 through `stationCount - 1`).
        public func stationX(at position: Double) -> Double {
            let clamped = min(Double(max(0, stationCount - 1)), max(0, position))
            return inset + span * clamped / Double(max(1, stationCount - 1))
        }

        /// Non-overlapping horizontal frames for the held title and, when one
        /// exists, the next title.
        public func labelFrames(currentIndex: Int) -> (current: LabelFrame, next: LabelFrame?) {
            let current = min(stationCount - 1, max(0, currentIndex))
            guard current + 1 < stationCount else {
                let width = min(preferredTitleWidth, trackWidth)
                let center = stationX(at: Double(current))
                let x = min(max(0, center - width / 2), max(0, trackWidth - width))
                return (LabelFrame(x: x, width: width, alignment: .trailing), nil)
            }
            let gap = Self.labelGap
            let width = min(preferredTitleWidth, max(1, (trackWidth - gap) / 2))
            let c0 = stationX(at: Double(current))
            let c1 = stationX(at: Double(current + 1))
            let ideal0 = min(max(0, c0 - width / 2), max(0, trackWidth - width))
            let ideal1 = min(max(0, c1 - width / 2), max(0, trackWidth - width))
            if ideal1 >= ideal0 + width + gap {
                return (
                    LabelFrame(x: ideal0, width: width, alignment: .center),
                    LabelFrame(x: ideal1, width: width, alignment: .center)
                )
            }
            let pairWidth = 2 * width + gap
            let mid = (c0 + c1) / 2
            let pairLeft = min(max(0, mid - pairWidth / 2), max(0, trackWidth - pairWidth))
            return (
                LabelFrame(x: pairLeft, width: width, alignment: .trailing),
                LabelFrame(x: pairLeft + width + gap, width: width, alignment: .leading)
            )
        }
    }
}

/// How far a score has come from its title to the next, 0 to 1.
enum StationMasterTitleProgress {
    static func progress(score: Int, title: CompanyTitle) -> Double {
        guard let next = title.next else { return 1 }
        let span = max(1, next.minimumScore - title.minimumScore)
        return min(1, max(0, Double(score - title.minimumScore) / Double(span)))
    }
}

extension CompanyRank.Part {
    /// How many of a car's `cells` squares its points fill, rounded to the
    /// nearest: a full part fills them all, any points at least one.
    public func filledCells(of cells: Int) -> Int {
        guard maximum > 0, points > 0 else { return 0 }
        return min(cells, max(1, Int((Double(points) / Double(maximum) * Double(cells)).rounded())))
    }
}
