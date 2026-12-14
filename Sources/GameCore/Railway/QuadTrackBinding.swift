// Which edges of the track network make one four-track (or six-track)
// corridor, and which of its places across the corridor each takes
// (decision 1368, Phase 2B A4). The lanes of decision 1304 say which run
// keeps to which pair of tracks; the presentation laid the four tracks side
// by side (decisions 1307 and 1334) but kept no record of which edge is
// which track, so a renderer or another platform had to guess it again from
// the geometry. A binding is that record, saved with the world (save version
// 130): whole numbers only, no floating-point normal, no mesh, material or
// cache. It changes no train's way: nothing in the simulation reads it.

/// A four-track binding's number (decision 1368): handed out by whoever
/// registers it, 1 or more, once in a world.
public struct QuadTrackBindingID: RawRepresentable, Hashable, Comparable, Codable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static func < (lhs: QuadTrackBindingID, rhs: QuadTrackBindingID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// The edges of one four-track corridor and the place across it each
/// takes (decision 1368): its members, each a stretch of one edge in one
/// slot, and the faces of its stations' platforms.
///
/// A slot is a track's place across the corridor, counted from 0 on the
/// left looking toward the corridor's end (its greatest chainage), as
/// ``Arrangement`` names the four tracks' roles. A six-track stretch
/// (a station's extra stopping tracks) has slots 4 and 5 beyond them.
/// A member's ``Member/range`` is measured along its edge from the edge's
/// `from` node, in world units; its corridor chainage runs from
/// ``Member/corridorStart`` to ``Member/corridorEnd`` the way the corridor
/// runs, which is the edge's way unless ``Member/reversed``.
///
/// Members are kept in order of slot, corridor start, edge and range;
/// faces in order of station and face. Two members of the world's
/// bindings never overlap on one edge (they may touch).
public struct QuadTrackBinding: Hashable, Sendable {
    /// The roles of the four tracks from slot 0 to slot 3 (decision 1334's
    /// `QuadTrackOrder`): by direction with the fast pair outside or
    /// inside, or by line with the fast or the stopping pair on the left.
    public enum Arrangement: String, Hashable, Codable, Sendable, CaseIterable {
        /// Fast, stopping, stopping, fast (JR West's Kyoto and Kobe Lines).
        case directionalExpressOuter
        /// Stopping, fast, fast, stopping (the Keihan Main Line).
        case directionalExpressInner
        /// Fast, fast, stopping, stopping.
        case byLineExpressLeft
        /// Stopping, stopping, fast, fast.
        case byLineLocalLeft
    }

    /// Whether the trains of the face's track may stop there (decision
    /// 1334's `ExpressPlatformUse`).
    public enum BoardRule: String, Hashable, Codable, Sendable, CaseIterable {
        case open
        /// Fenced off: trains pass.
        case closed
        /// Open in the peaks only.
        case peakOnly
    }

    /// A stretch of one edge in one slot.
    public struct Member: Hashable, Sendable {
        public let edge: TrackEdgeID
        public let slot: Int
        /// Along the edge from its `from` node, in world units: at least 0,
        /// at most the edge's length, its start before its end.
        public let range: ClosedRange<Int64>
        /// Whether the corridor runs from the edge's `to` node to its
        /// `from` node here.
        public let reversed: Bool
        /// Its stretch of the corridor's chainage, in world units: at least
        /// 0, its start before its end.
        public let corridorStart: Int64
        public let corridorEnd: Int64
        /// Which tracks share a structure (a viaduct deck, an embankment):
        /// members of one group share it. 0 or more.
        public let supportGroup: Int

        public init(
            edge: TrackEdgeID, slot: Int, range: ClosedRange<Int64>, reversed: Bool = false,
            corridorStart: Int64, corridorEnd: Int64, supportGroup: Int = 0
        ) {
            self.edge = edge
            self.slot = slot
            self.range = range
            self.reversed = reversed
            self.corridorStart = corridorStart
            self.corridorEnd = corridorEnd
            self.supportGroup = supportGroup
        }

        func overlaps(_ other: Member) -> Bool {
            edge == other.edge && range.lowerBound < other.range.upperBound && other.range.lowerBound < range.upperBound
        }

        var isWellFormed: Bool {
            range.lowerBound >= 0 && range.lowerBound < range.upperBound && range.upperBound <= QuadTrackBinding.maximumChainage
                && corridorStart >= 0 && corridorStart < corridorEnd && corridorEnd <= QuadTrackBinding.maximumChainage
                && supportGroup >= 0 && (edge.networkNumber ?? 0) >= 1
        }

        /// The order members are kept in.
        static func precedes(_ a: Member, _ b: Member) -> Bool {
            (a.slot, a.corridorStart, a.edge.networkNumber ?? 0, a.range.lowerBound)
                < (b.slot, b.corridorStart, b.edge.networkNumber ?? 0, b.range.lowerBound)
        }
    }

    /// A face of a station's platform on the corridor: which edge it is
    /// on and who may board there.
    public struct StationFace: Hashable, Sendable {
        public let station: StationID
        /// The face's name in the line's data (`"A46-3"`), once a station.
        public let faceID: String
        public let edge: TrackEdgeID
        public let boardRule: BoardRule
        /// The island platform it is a side of, if it is one.
        public let islandID: String?
        /// The most cars a train stopping there may have, if it is less
        /// than the platform takes.
        public let maxCars: Int?

        public init(
            station: StationID, faceID: String, edge: TrackEdgeID, boardRule: BoardRule = .open, islandID: String? = nil, maxCars: Int? = nil
        ) {
            self.station = station
            self.faceID = faceID
            self.edge = edge
            self.boardRule = boardRule
            self.islandID = islandID
            self.maxCars = maxCars
        }

        var isWellFormed: Bool {
            func name(_ text: String) -> Bool { !text.isEmpty && text.count <= QuadTrackBinding.maximumNameLength }
            return station.rawValue >= 1 && name(faceID) && (islandID.map(name) ?? true)
                && (maxCars.map { (1...QuadTrackBinding.maximumCars).contains($0) } ?? true) && (edge.networkNumber ?? 0) >= 1
        }

        /// The order faces are kept in.
        static func precedes(_ a: StationFace, _ b: StationFace) -> Bool {
            (a.station.rawValue, a.faceID) < (b.station.rawValue, b.faceID)
        }
    }

    /// Why a binding cannot be held (decision 1368), checked in this
    /// order: its own form, then what it names in the world, then its
    /// stretches against their edges and each other.
    public enum Problem: Error, Hashable, Sendable {
        /// Two bindings of the same number.
        case duplicateID(QuadTrackBindingID)
        /// A number below 1, no members, a member's range or corridor
        /// empty or out of order, a negative support group, a face with no
        /// name or a name too long, a face named twice at one station, a
        /// car limit outside 1 to ``QuadTrackBinding/maximumCars``, or a
        /// real line's name empty or too long.
        case malformed(QuadTrackBindingID)
        /// A slot outside the binding's tracks.
        case invalidSlot(QuadTrackBindingID, slot: Int)
        /// An edge the network does not have.
        case unknownEdge(TrackEdgeID)
        /// A station the world does not have.
        case unknownStation(StationID)
        /// A member reaching past its edge's end.
        case rangeOutsideEdge(TrackEdgeID)
        /// Two members, of one binding or two, overlapping on an edge.
        case overlappingMembers(TrackEdgeID)
    }

    /// The tracks a binding may have: four, or six where a station adds
    /// a stopping track each way (Ashiya's).
    public static let trackCounts: Set<Int> = [4, 6]
    /// The farthest chainage kept, along an edge or the corridor: 2^31
    /// units (some 33,000 km), so splitting a member's corridor in
    /// proportion never overflows.
    public static let maximumChainage: Int64 = 1 << 31
    /// The longest face, island or real line name kept.
    public static let maximumNameLength = 64
    /// The most cars a face may limit a train to.
    public static let maximumCars = 64

    public let id: QuadTrackBindingID
    /// The real line it was laid for (``LineAcquisition/realLine``), if
    /// any: a label, kept when the line is removed (decision 528's track
    /// left) and dropped with nothing but the binding.
    public let realLine: String?
    public let arrangement: Arrangement
    /// 4 or 6.
    public let trackCount: Int
    /// In order of slot, corridor start, edge and range.
    public let members: [Member]
    /// In order of station and face.
    public let stationFaces: [StationFace]

    /// `members` and `stationFaces` are put in their order.
    public init(
        id: QuadTrackBindingID, realLine: String? = nil, arrangement: Arrangement, trackCount: Int = 4,
        members: [Member], stationFaces: [StationFace] = []
    ) {
        self.id = id
        self.realLine = realLine
        self.arrangement = arrangement
        self.trackCount = trackCount
        self.members = members.sorted(by: Member.precedes)
        self.stationFaces = stationFaces.sorted(by: StationFace.precedes)
    }

    /// The edges its members are on, each once, by number.
    public var edges: [TrackEdgeID] {
        Set(members.map(\.edge)).sorted()
    }

    /// Its own form, apart from the world.
    func formProblem() -> Problem? {
        guard id.rawValue >= 1, !members.isEmpty, members.allSatisfy(\.isWellFormed), stationFaces.allSatisfy(\.isWellFormed),
              Set(stationFaces.map { FaceKey(station: $0.station, faceID: $0.faceID) }).count == stationFaces.count,
              realLine.map({ !$0.isEmpty && $0.count <= Self.maximumNameLength }) ?? true
        else { return .malformed(id) }
        guard Self.trackCounts.contains(trackCount) else { return .malformed(id) }
        if let member = members.first(where: { !(0..<trackCount).contains($0.slot) }) {
            return .invalidSlot(id, slot: member.slot)
        }
        return nil
    }

    private struct FaceKey: Hashable {
        let station: StationID
        let faceID: String
    }

    /// Checks the binding by itself against `network` and `stations`: its
    /// form, every edge and station it names there, every member within
    /// its edge, and no two of its members overlapping.
    public func validate(in network: RailwayNetwork, stations: [Station]) throws(Problem) {
        try Self.validate([self], in: network, stations: stations)
    }

    /// Checks `bindings` together against `network` and `stations`: each
    /// as ``validate(in:stations:)`` does, no two of one number, and no two
    /// members of any of them overlapping. The first problem in the order
    /// ``Problem`` lists, binding by binding.
    public static func validate(_ bindings: [QuadTrackBinding], in network: RailwayNetwork, stations: [Station]) throws(Problem) {
        var seen: Set<QuadTrackBindingID> = []
        for binding in bindings {
            guard seen.insert(binding.id).inserted else { throw .duplicateID(binding.id) }
            if let problem = binding.formProblem() { throw problem }
        }
        let standing = Set(stations.map(\.id))
        for binding in bindings {
            for edge in binding.members.map(\.edge) + binding.stationFaces.map(\.edge) where network.edge(edge) == nil {
                throw .unknownEdge(edge)
            }
            if let face = binding.stationFaces.first(where: { !standing.contains($0.station) }) {
                throw .unknownStation(face.station)
            }
            if let member = binding.members.first(where: { $0.range.upperBound > network.edge($0.edge)?.length ?? 0 }) {
                throw .rangeOutsideEdge(member.edge)
            }
        }
        // Each edge's members, by where they start: each must end by where
        // the next starts.
        var onEdge: [TrackEdgeID: [Member]] = [:]
        for member in bindings.flatMap(\.members) { onEdge[member.edge, default: []].append(member) }
        for edge in onEdge.keys.sorted() {
            let along = onEdge[edge, default: []].sorted { $0.range.lowerBound < $1.range.lowerBound }
            if zip(along, along.dropFirst()).contains(where: { $0.overlaps($1) }) { throw .overlappingMembers(edge) }
        }
    }

    // MARK: - Following the track as it changes

    /// It with edge `id`, split `cut` along it into `first` (`firstLength`
    /// long) and `second` (`secondLength`), on the parts (decision 1368):
    /// a member on one side of the cut moves to that part, at the same
    /// distances from the edge's `from` node (the second part's less the
    /// cut); one across it becomes two, its corridor cut in proportion,
    /// rounded down, each keeping its slot, way and support. A part
    /// rounded shorter than the cut ends where its part ends; a piece left
    /// with no length is dropped. A face on the edge moves to `faceEdge`
    /// of its station. Every other member and face stays.
    ///
    /// Decision 1433: a piece of track never loses its corridor to the
    /// rounding. Where both pieces keep track, each keeps at least 1 unit
    /// of the corridor (the share is held within 1 and the corridor's
    /// length less 1); a corridor only 1 unit long cannot be cut in two,
    /// so it goes whole to the longer piece (the first on a tie) and the
    /// other is dropped, as is a piece with no track, whose corridor goes
    /// to the piece that has. So no stretch of the corridor is lost while
    /// track stands for it, and both pieces stay well formed.
    func splitting(
        _ id: TrackEdgeID, at cut: Int64, into first: TrackEdgeID, length firstLength: Int64, _ second: TrackEdgeID, length secondLength: Int64,
        faceEdge: (StationID) -> TrackEdgeID
    ) -> QuadTrackBinding {
        var pieces: [Member] = []
        for member in members {
            guard member.edge == id else {
                pieces.append(member)
                continue
            }
            let (start, end) = (member.range.lowerBound, member.range.upperBound)
            // The corridor at the cut, where the member crosses it.
            var middle = member.corridorStart
            if start < cut, cut < end {
                // The track each piece keeps within its part (as `piece`
                // clamps it), and the first piece's share of the corridor:
                // in proportion, rounded down, but never 0 or the whole
                // while both pieces keep track (decision 1433). The share
                // is less than the corridor's length (cut < end), and the
                // product stays below 2^62 (``maximumChainage``).
                let firstTrack = min(cut, firstLength) - min(max(0, start), firstLength)
                let secondTrack = min(end - cut, secondLength)
                let span = member.corridorEnd - member.corridorStart
                var share = span * (cut - start) / (end - start)
                if firstTrack <= 0 || secondTrack <= 0 {
                    share = firstTrack > 0 ? span : 0
                } else if span == 1 {
                    share = firstTrack >= secondTrack ? 1 : 0
                } else {
                    share = min(max(share, 1), span - 1)
                }
                middle = member.reversed ? member.corridorEnd - share : member.corridorStart + share
            }
            func piece(on edge: TrackEdgeID, from near: Int64, to far: Int64, length: Int64, corridor: (Int64, Int64)) {
                let low = min(max(0, near), length), high = min(max(0, far), length)
                guard low < high, corridor.0 < corridor.1 else { return }
                pieces.append(Member(edge: edge, slot: member.slot, range: low...high, reversed: member.reversed,
                                     corridorStart: corridor.0, corridorEnd: corridor.1, supportGroup: member.supportGroup))
            }
            let whole = (member.corridorStart, member.corridorEnd)
            if end <= cut {
                piece(on: first, from: start, to: end, length: firstLength, corridor: whole)
            } else if start >= cut {
                piece(on: second, from: start - cut, to: end - cut, length: secondLength, corridor: whole)
            } else {
                // The first part holds the low chainage: the corridor's
                // start unless the member runs against its edge.
                let before = member.reversed ? (middle, member.corridorEnd) : (member.corridorStart, middle)
                let after = member.reversed ? (member.corridorStart, middle) : (middle, member.corridorEnd)
                piece(on: first, from: start, to: cut, length: firstLength, corridor: before)
                piece(on: second, from: 0, to: end - cut, length: secondLength, corridor: after)
            }
        }
        let faces = stationFaces.map { face in
            face.edge == id
                ? StationFace(station: face.station, faceID: face.faceID, edge: faceEdge(face.station), boardRule: face.boardRule,
                              islandID: face.islandID, maxCars: face.maxCars)
                : face
        }
        return QuadTrackBinding(id: self.id, realLine: realLine, arrangement: arrangement, trackCount: trackCount, members: pieces, stationFaces: faces)
    }

    /// It with each member on an edge of `grown` moved as that edge grew
    /// at its `from` and `to` ends, now `lengths` long (decision 691's
    /// longer platform loops, which keep every edge's ID): a member
    /// starting at the `from` node still does, one ending at the `to` node
    /// still does, the rest move by the growth at `from`; each kept within
    /// its edge, and one left with no length dropped.
    func following(grown: [TrackEdgeID: (from: Int64, to: Int64)], was: [TrackEdgeID: Int64], lengths: [TrackEdgeID: Int64]) -> QuadTrackBinding {
        let moved = members.compactMap { member -> Member? in
            guard let growth = grown[member.edge], let old = was[member.edge], let length = lengths[member.edge] else { return member }
            let low = member.range.lowerBound == 0 ? 0 : member.range.lowerBound + growth.from
            let high = member.range.upperBound == old ? length : member.range.upperBound + growth.from
            let start = min(max(0, low), length), end = min(max(0, high), length)
            guard start < end else { return nil }
            return Member(edge: member.edge, slot: member.slot, range: start...end, reversed: member.reversed,
                          corridorStart: member.corridorStart, corridorEnd: member.corridorEnd, supportGroup: member.supportGroup)
        }
        return QuadTrackBinding(id: id, realLine: realLine, arrangement: arrangement, trackCount: trackCount, members: moved, stationFaces: stationFaces)
    }

    /// It with only the members on edges `standing` keeps, within them,
    /// and the faces of stations and edges still there; `nil` when no
    /// member is left (decision 1368: never an edge or station that is
    /// gone).
    func keeping(edges standing: (TrackEdgeID) -> Int64?, stations: Set<StationID>) -> QuadTrackBinding? {
        let kept = members.filter { member in standing(member.edge).map { member.range.upperBound <= $0 } ?? false }
        guard !kept.isEmpty else { return nil }
        let faces = stationFaces.filter { stations.contains($0.station) && standing($0.edge) != nil }
        return QuadTrackBinding(id: id, realLine: realLine, arrangement: arrangement, trackCount: trackCount, members: kept, stationFaces: faces)
    }
}

// MARK: - Codable

extension QuadTrackBinding.Member: Codable {
    private enum CodingKeys: String, CodingKey {
        case edge, slot, range, reversed, corridorStart, corridorEnd, supportGroup
    }

    /// `"range"` is `[start, end]`; `"reversed"` is written only when
    /// true and `"supportGroup"` only when not 0.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let bounds = try container.decode([Int64].self, forKey: .range)
        guard bounds.count == 2, bounds[0] <= bounds[1] else {
            throw DecodingError.dataCorruptedError(forKey: .range, in: container, debugDescription: "A member's range is its start and its end.")
        }
        self.init(
            edge: .edge(try container.decode(Int.self, forKey: .edge)), slot: try container.decode(Int.self, forKey: .slot),
            range: bounds[0]...bounds[1],
            reversed: container.contains(.reversed) ? try container.decode(Bool.self, forKey: .reversed) : false,
            corridorStart: try container.decode(Int64.self, forKey: .corridorStart), corridorEnd: try container.decode(Int64.self, forKey: .corridorEnd),
            supportGroup: container.contains(.supportGroup) ? try container.decode(Int.self, forKey: .supportGroup) : 0
        )
        if container.contains(.reversed), !reversed {
            throw DecodingError.dataCorruptedError(forKey: .reversed, in: container, debugDescription: "A member is written with \"reversed\" only when it is.")
        }
        guard isWellFormed else {
            throw DecodingError.dataCorruptedError(forKey: .range, in: container, debugDescription: "A member is a stretch of an edge and of the corridor.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(edge.networkNumber ?? 0, forKey: .edge)
        try container.encode(slot, forKey: .slot)
        try container.encode([range.lowerBound, range.upperBound], forKey: .range)
        if reversed {
            try container.encode(true, forKey: .reversed)
        }
        try container.encode(corridorStart, forKey: .corridorStart)
        try container.encode(corridorEnd, forKey: .corridorEnd)
        if supportGroup != 0 {
            try container.encode(supportGroup, forKey: .supportGroup)
        }
    }
}

extension QuadTrackBinding.StationFace: Codable {
    private enum CodingKeys: String, CodingKey {
        case station, faceID, edge, boardRule, islandID, maxCars
    }

    /// `"boardRule"` is written only when not `"open"`, `"islandID"` and
    /// `"maxCars"` only when there is one.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            station: try container.decode(StationID.self, forKey: .station), faceID: try container.decode(String.self, forKey: .faceID),
            edge: .edge(try container.decode(Int.self, forKey: .edge)),
            boardRule: container.contains(.boardRule) ? try container.decode(QuadTrackBinding.BoardRule.self, forKey: .boardRule) : .open,
            islandID: container.contains(.islandID) ? try container.decode(String.self, forKey: .islandID) : nil,
            maxCars: container.contains(.maxCars) ? try container.decode(Int.self, forKey: .maxCars) : nil
        )
        if container.contains(.boardRule), boardRule == .open {
            throw DecodingError.dataCorruptedError(forKey: .boardRule, in: container, debugDescription: "A face is written with \"boardRule\" only when it is not open.")
        }
        guard isWellFormed else {
            throw DecodingError.dataCorruptedError(forKey: .faceID, in: container, debugDescription: "A face has a station, a name and an edge.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(station, forKey: .station)
        try container.encode(faceID, forKey: .faceID)
        try container.encode(edge.networkNumber ?? 0, forKey: .edge)
        if boardRule != .open {
            try container.encode(boardRule, forKey: .boardRule)
        }
        try container.encodeIfPresent(islandID, forKey: .islandID)
        try container.encodeIfPresent(maxCars, forKey: .maxCars)
    }
}

extension QuadTrackBinding: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, realLine, arrangement, trackCount, members, stationFaces
    }

    /// `"realLine"` is written only when there is one, `"trackCount"` only
    /// when not 4 and `"stationFaces"` only when there are some. Members
    /// and faces are read in any order and kept in theirs; a binding's own
    /// form is checked here, what it names in the world by the world.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(QuadTrackBindingID.self, forKey: .id),
            realLine: container.contains(.realLine) ? try container.decode(String.self, forKey: .realLine) : nil,
            arrangement: try container.decode(Arrangement.self, forKey: .arrangement),
            trackCount: container.contains(.trackCount) ? try container.decode(Int.self, forKey: .trackCount) : 4,
            members: try container.decode([Member].self, forKey: .members),
            stationFaces: container.contains(.stationFaces) ? try container.decode([StationFace].self, forKey: .stationFaces) : []
        )
        if container.contains(.stationFaces), stationFaces.isEmpty {
            throw DecodingError.dataCorruptedError(forKey: .stationFaces, in: container, debugDescription: "A binding is written with \"stationFaces\" only when it has some.")
        }
        if let problem = formProblem() {
            throw DecodingError.dataCorruptedError(forKey: .members, in: container, debugDescription: "Four-track binding \(id.rawValue) is not well formed: \(problem).")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(realLine, forKey: .realLine)
        try container.encode(arrangement, forKey: .arrangement)
        if trackCount != 4 {
            try container.encode(trackCount, forKey: .trackCount)
        }
        try container.encode(members, forKey: .members)
        if !stationFaces.isEmpty {
            try container.encode(stationFaces, forKey: .stationFaces)
        }
    }
}
