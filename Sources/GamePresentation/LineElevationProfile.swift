import GameCore

/// The base service from its first berth to its last, or one inner lap of
/// a ring (decision 1317). Distances and heights are in world units.
public struct LineElevationProfile: Equatable, Sendable {
    public struct Sample: Equatable, Sendable {
        public let distance: Int64
        public let trackHeight: Int64
        /// The mapped height, including a measured zero. Missing terrain is nil.
        public let groundHeight: Int64?
        /// Positive uphill in the direction of travel.
        public let grade: TrackGrade
    }

    public struct Station: Equatable, Sendable {
        public let station: StationID
        public let stopIndex: Int
        /// Zero-based visit to this station, including the return on a ring.
        public let occurrenceIndex: Int
        public let distance: Int64
    }

    /// Part of one leg on one edge, with one structure and one grade
    /// regime (constant grade or vertical curve). Intervals are in trip order.
    public struct Segment: Equatable, Sendable {
        public let start: Int64
        public let end: Int64
        public let legIndex: Int
        public let traversal: TrackTraversal
        public let structure: TrackSectionKind
        public let isTransition: Bool
        /// Distance along the traversal at `start`, measured in its direction.
        public let offset: Int64
        fileprivate let geometry: TrackGeometry

        fileprivate func location(at distance: Int64) -> TrackLocation {
            geometry.location(at: offset + (distance - start), going: traversal.direction)
        }
    }

    public struct Hit: Equatable, Sendable {
        public let distance: Int64
        public let sample: Sample
        public let station: Station
        public let segment: Segment
        /// Exact even between display samples, including on vertical curves.
        public let location: TrackLocation
        public var trackHeight: Int64 { location.position.z }
        public var grade: TrackGrade { location.grade }
        public var structure: TrackSectionKind { segment.structure }
    }

    public let length: Int64
    public let samples: [Sample]
    public let stations: [Station]
    public let segments: [Segment]

    /// Nil for an unknown line or a service without a drivable, nonempty path.
    /// The sample budget is a target. Stops, grade and structure changes,
    /// peaks, valleys and the limits of known terrain take precedence.
    public init?(line id: LineID, in world: GameWorld, sampleBudget: Int = .max) {
        guard let line = world.line(id: id), let journey = world.lineJourney(id) else { return nil }
        let pieces = LineMap.legPieces(of: journey, in: world.network)
        let legs = journey.legs.prefix(journey.isRing ? journey.legs.count : journey.legs.count / 2)
        guard let first = legs.first, pieces.count >= legs.count else { return nil }

        var distance: Int64 = 0
        var visits: [StationID: Int] = [:]
        var stations: [Station] = []
        func mark(_ index: Int) {
            let station = line.stops[index]
            stations.append(Station(station: station, stopIndex: index, occurrenceIndex: visits[station, default: 0], distance: distance))
            visits[station, default: 0] += 1
        }

        var segments: [Segment] = []
        mark(first.from)
        for (index, leg) in legs.enumerated() {
            let departure = distance
            for (traversal, a, b) in pieces[index] {
                guard let alignment = world.trackAlignment(of: traversal.edge) else { return nil }
                let length = alignment.geometry.length
                let forward = traversal.direction == .forward
                // The driven piece is measured along travel. Intersect it
                // with both sets of breaks in the edge's original direction.
                let lower = forward ? a : length - b
                let upper = forward ? b : length - a
                let grades = alignment.segments
                let firstSegment = segments.count
                for span in alignment.edge.sectionSpans {
                    for grade in grades {
                        let lo = max(lower, span.start, grade.start)
                        let hi = min(upper, span.end, grade.end)
                        guard lo < hi else { continue }
                        let offset = forward ? lo : length - hi
                        let start = distance + (offset - a)
                        segments.append(Segment(
                            start: start, end: start + (hi - lo), legIndex: index, traversal: traversal,
                            structure: span.kind, isTransition: grade.kind == .transition,
                            offset: offset, geometry: alignment.geometry
                        ))
                    }
                }
                if !forward { segments[firstSegment...].reverse() }
                distance += b - a
            }
            guard distance - departure == leg.path.distance else { return nil }
            mark(leg.to)
        }
        guard !segments.isEmpty else { return nil }
        self.length = distance
        self.stations = stations
        self.segments = segments
        self.samples = Self.sample(segments, ground: world.ground, budget: sampleBudget)
    }

    /// Clamp to the trip. A tie goes to the earlier sample or station.
    /// A shared boundary belongs to the departing segment, except at the
    /// final berth. All three searches are logarithmic.
    public func hitTest(at distance: Int64) -> Hit {
        let d = min(length, max(0, distance))
        let index = Self.lowerBound(segments) { $0.end > d }
        let segment = segments[min(index, segments.count - 1)]
        return Hit(
            distance: d, sample: Self.nearest(samples, to: d, by: \.distance),
            station: Self.nearest(stations, to: d, by: \.distance),
            segment: segment, location: segment.location(at: d)
        )
    }

    private static func nearest<T>(_ values: [T], to distance: Int64, by position: (T) -> Int64) -> T {
        let i = lowerBound(values) { position($0) >= distance }
        if i == 0 { return values[0] }
        if i == values.count || distance - position(values[i - 1]) <= position(values[i]) - distance {
            return values[i - 1]
        }
        return values[i]
    }

    private static func lowerBound<T>(_ values: [T], where matches: (T) -> Bool) -> Int {
        var low = 0, high = values.count
        while low < high {
            let mid = (low + high) / 2
            if matches(values[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}

extension LineElevationProfile {
    private static func sample(_ segments: [Segment], ground: Ground, budget: Int) -> [Sample] {
        var samples: [Sample] = []
        var required = Set<Int>()
        func add(_ segment: Segment, at distance: Int64) {
            let point = segment.location(at: distance)
            samples.append(Sample(
                distance: distance, trackHeight: point.position.z,
                groundHeight: ground.height(at: point.position.plan), grade: point.grade
            ))
        }

        // Use the same 16 m grid as the track survey. Anchor it at the
        // edge's from node even on a clipped or reversed traversal.
        let step = ConstructionCosts.trackPricingLength
        for (index, segment) in segments.enumerated() {
            let start = samples.count
            add(segment, at: segment.start)
            if budget != .max, index > 0 {
                let previous = segments[index - 1]
                // Track height is monotone within each grade segment. Its
                // peaks and valleys can only occur at these boundaries.
                if previous.legIndex != segment.legIndex || previous.structure != segment.structure
                    || previous.isTransition || segment.isTransition
                    || previous.location(at: previous.end).grade != samples[start].grade {
                    required.insert(start)
                }
            }
            let delta = segment.traversal.direction == .forward
                ? step - segment.offset % step
                : (segment.geometry.length - segment.offset - 1) % step + 1
            for d in stride(from: segment.start + delta, to: segment.end, by: Int(step)) {
                add(segment, at: d)
            }
        }
        if let last = segments.last { add(last, at: last.end) }
        guard samples.count > budget else { return samples }
        required.insert(0)
        required.insert(samples.count - 1)

        // A hill can be entirely inside a level tunnel. Follow the sign
        // of the last non-flat slope and keep both ends of a flat summit
        // in either direction. Never draw across a gap in measured ground.
        var climbing: Bool?
        var lastChange = 0
        for i in samples.indices.dropFirst() {
            let a = samples[i - 1].groundHeight, b = samples[i].groundHeight
            guard let a, let b else {
                if a != b {
                    required.insert(i - 1)
                    required.insert(i)
                }
                climbing = nil
                continue
            }
            if a != b {
                if let climbing, climbing != (b > a) {
                    required.insert(lastChange)
                    required.insert(i - 1)
                }
                lastChange = i
                climbing = b > a
            }
        }

        // Spread the remaining slots evenly over the optional points.
        let available = samples.count - required.count
        let slots = max(0, budget) - required.count
        var remainder = available / 2
        return samples.indices.compactMap { i in
            if required.contains(i) { return samples[i] }
            guard slots > 0 else { return nil }
            remainder += slots
            guard remainder >= available else { return nil }
            remainder -= available
            return samples[i]
        }
    }
}
