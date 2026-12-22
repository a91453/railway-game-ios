import GameCore

// Decision 1694 (REAL-OSM-DEPOT-TRACKS-ENGINE): a depot laid on its real
// tracks. A site with a trace (``RealLineDepotSite/traced``) has no wye,
// no ladder and no fan of the game's own: its lead leaves the line at one
// turnout where the real lead does and runs along the real lead, its
// switches stand where the real ones do, and each train stands on the far
// end of a real stabling track. The tracks are OpenStreetMap's
// (© OpenStreetMap contributors, ODbL 1.0), read by
// `tools/rail-depots/extract_real_depot_tracks.py`.

/// A real depot's tracks from the switch its lead leaves the line at to
/// the far end of each track a train stands on.
struct RealLineDepotTrace: Sendable {
    /// How a real track stands: on the ground, on a bridge or viaduct, or
    /// in a tunnel.
    enum Level: Sendable {
        case surface, elevated, tunnel
    }

    /// A node of a real track, and how the track reaching it stands.
    struct Node: Sendable {
        let latitude: Double
        let longitude: Double
        let level: Level

        init(_ latitude: Double, _ longitude: Double, _ level: Level) {
            self.latitude = latitude
            self.longitude = longitude
            self.level = level
        }
    }

    /// A track a train stands on (its OpenStreetMap way), and the way a
    /// train takes to its far end from the root: indices into
    /// ``RealLineDepotTrace/nodes``. Two berths share their nodes up to
    /// the switch they part at and none after.
    struct Berth: Sendable {
        let way: Int64
        let nodes: [Int]
    }

    /// Decision 1798: a second real lead connecting a double-ended depot to
    /// the main line at an opposite or parallel turnout (`REAL-DEPOT-SECOND-LEAD`
    /// geometry descriptor). Used to model and validate real dual-lead geometry
    /// (e.g. Kaohsiung LRT south lead, Shisizhang second lead, THSR Wuri west
    /// dive-under lead) independently of single-lead laying. Decision 1824:
    /// a depot names its own (``with(secondLead:)``) and is laid only where
    /// it stands clear of the line; no train runs over it yet.
    struct SecondaryLead: Sendable {
        let root: Int64
        let nodes: [Node]
        let joinsWay: Int64
    }

    /// The OpenStreetMap node the lead leaves the line at.
    let root: Int64
    let nodes: [Node]
    let berths: [Berth]
    /// Decision 1824: the depot's second real lead, checked when the depot
    /// is laid (``RealLineDepotLayout/Traced/validateSecondaryLead(_:along:real:lineHeight:ground:)``);
    /// `nil` where the depot has one lead, or its second is not read yet.
    private(set) var secondLead: SecondaryLead? = nil
    /// Decision 1824: where the second lead's nodes stand in ``nodes``: past
    /// every berth's, so that whoever puts the trace's nodes on the map puts
    /// these there too, and no berth's way runs over them.
    private(set) var secondLeadNodes: Range<Int> = 0..<0

    /// Decision 1824: this depot with its second real lead.
    func with(secondLead lead: SecondaryLead) -> RealLineDepotTrace {
        var out = RealLineDepotTrace(root: root, nodes: nodes + lead.nodes, berths: berths)
        out.secondLead = lead
        out.secondLeadNodes = nodes.count..<(nodes.count + lead.nodes.count)
        return out
    }

    init(root: Int64, nodes: [Node], berths: [Berth]) {
        self.root = root
        self.nodes = nodes
        self.berths = berths
    }

    /// The middle of the berths' near ends (`need` short of their far
    /// ends would be nearer; the switch each leaves the others at is
    /// near enough for a label) and of their far ends.
    var yard: (start: (latitude: Double, longitude: Double), end: (latitude: Double, longitude: Double)) {
        func middle(_ picked: [Node]) -> (latitude: Double, longitude: Double) {
            let count = Double(max(1, picked.count))
            return (picked.reduce(0) { $0 + $1.latitude } / count, picked.reduce(0) { $0 + $1.longitude } / count)
        }
        let far = berths.compactMap { $0.nodes.last.map { nodes[$0] } }
        let near = berths.compactMap { berth in berth.nodes.dropLast().last.map { nodes[$0] } }
        return (middle(near), middle(far))
    }
}

extension RealLineDepotLayout {
    /// Decision 1694: how a traced depot is laid.
    enum Traced {
        /// How far its lead keeps from the line it runs beside: more than
        /// the 4 m GameCore keeps between two tracks, with room for the
        /// line's own curves between its nodes.
        static let clear = 6 * metre
        /// Over how much of the line the lead moves out to that, as a
        /// second track's ramp does.
        static let ramp = HighSpeedDemo.rampLength
        /// The lead's first real node this far past the turnout or more.
        static let firstAfter = 20 * metre
        /// The furthest two of its nodes stand apart.
        static let stride = 60 * metre
        /// Either side of a node, the real track its way is read from.
        static let reach = 10 * metre
        /// How much of a grade's limit its lead takes, measured here
        /// along its real points: the track between two nodes is laid a
        /// little apart from them.
        static let ofTheGrade = 0.93
        /// How high a bridge away from the line stands over the ground,
        /// and how deep a tunnel under it.
        static let overGround = 8 * metre
        static let underGround = 10 * metre
        /// How far a real berth may bend and still be laid straight.
        static let straight = 0.75 * metre
        /// How near the line the lead counts as beside it.
        static let beside = 3 * clear
        /// Decision 1740: how far a tandem siding's real track keeps from
        /// every other's (GameCore's track spacing: the real yards' are
        /// 4.0 to 4.4 m apart, and the siding is laid straight along it),
        /// and how finely that is looked for along it.
        static let apart = Double(RailwayNetwork.trackSpacing)
        /// Decision 1740: in a tandem yard, how near two switches of a
        /// ladder may be and still each have its node: the real yards'
        /// stand 30 m apart and less, and a track that left at the switch
        /// before its own, along the track it really runs on for that far,
        /// would be laid across it.
        static let ladder = 20 * metre
        /// Decision 1740: how far a tandem siding's platform keeps from
        /// its node and from the buffer stop at its far end.
        static let tandemMargin = 4 * metre
        /// Decision 1740: how far a tandem siding, laid straight, may
        /// stray from its real track: the real yards' are 4.03 m apart and
        /// more, and track nearer than 4 m fouls the trains standing there.
        static let flush = 0.01 * metre
        /// Decision 1740: how near another track is a tandem siding's
        /// neighbour (the track spacing and some).
        static let neighbour = Double(RailwayNetwork.trackSpacing) + 2 * metre
        static let sampled = 2 * metre
        /// Decision 1794: minimum vertical separation between a grade-separated
        /// crossing lead (dive-under or fly-over) and the main line, matching
        /// GameCore's ``TrackStructure/overheadClearance`` (8 m).
        static let crossingClearance = Double(TrackStructure.overheadClearance)
        /// Margin kept beyond ``crossingClearance`` at crossing boundary nodes
        /// so cubic curve interpolation and integer height rounding stay clear.
        static let crossingMargin = 0.5 * metre
        /// Decision 1824: how far under ``crossingClearance`` a crossing still
        /// counts as clear. A bridge stands ``overGround`` over the ground,
        /// which over a line on the ground is the clearance itself, and a
        /// height read off the terrain may come out a last digit apart on
        /// another machine: the same depot would be laid on one and refused
        /// on the other. The track is laid ``crossingMargin`` past the
        /// clearance either way.
        static let crossingTolerance = 0.01 * metre
        /// Decision 1824: whether two tracks `apart` one over the other are
        /// clear of one another (``crossingClearance``, ``crossingTolerance``).
        static func isClear(_ apart: Double) -> Bool { apart >= crossingClearance - crossingTolerance }
        /// Decision 1798: how long a curved far-end turnout tail on a
        /// double-ended stabling track may be trimmed behind a straight
        /// interior tandem platform (keeping at least ``RealLineDepotLayout/gap``
        /// for the final curved edge to the real far end).
        static let interiorTailLimit = 80 * metre

        /// Decision 1798: geometric clearance check for a real ``RealLineDepotTrace/SecondaryLead``
        /// leaving `path` at its own root node: returns the lead's bearing
        /// `(way, side)`, the root chainage `j`, whether any crossing of the
        /// main line is grade-separated (`crossingSign != 0`), or `nil` when
        /// the lead cannot be placed or crosses at the same level.
        static func validateSecondaryLead(
            _ lead: RealLineDepotTrace.SecondaryLead, along path: WorldPath, real: [WorldVector],
            lineHeight: (Double) -> Double, ground: (WorldVector) -> Double
        ) -> (j: Double, way: Double, side: Double, gradeSeparatedCrossing: Bool)? {
            guard lead.nodes.count > 1, lead.nodes.count == real.count else { return nil }
            guard let bearing = bearing(of: real, along: path) else { return nil }
            let j = path.nearest(real[0]).along
            var clearedBeside = false
            var sawGradeSeparated = false
            var laidAny = false
            for index in real.indices {
                let level = lead.nodes[index].level
                let sign = crossingSign(at: real[index], level: level, along: path, lineHeight: lineHeight, ground: ground)
                guard let candidate = placed(
                    real[index], along: path, at: j, way: bearing.way, side: bearing.side,
                    gradeSeparated: sign != 0, clearedBeside: clearedBeside
                ) else { return nil }
                guard candidate != nil else {
                    guard !laidAny else { return nil }
                    continue
                }
                laidAny = true
                let near = path.nearest(real[index])
                if near.away >= beside { clearedBeside = true }
                let off = bearing.side * (real[index] - path.point(at: near.along)).dot(path.tangent(at: near.along).normal)
                if near.away < beside && sign != 0 && off <= -clear / 2 { sawGradeSeparated = true }
            }
            guard laidAny else { return nil }
            return (j, bearing.way, bearing.side, sawGradeSeparated)
        }

        /// How far a train's berth reaches back from a track's far end:
        /// its platform and a margin either end.
        static func need(_ length: Int64) -> Double { Double(length) + 2 * RealWorldDemo.platformMargin }

        static func smooth(_ t: Double) -> Double {
            let t = min(1, max(0, t))
            return t * t * (3 - 2 * t)
        }

        /// Which way along the line the lead leaves it (1 up the line, -1
        /// down it) and which side of it the lead runs (1 its normal's):
        /// read from the real lead's first 600 m past its first 100.
        static func bearing(of real: [WorldVector], along path: WorldPath) -> (way: Double, side: Double)? {
            guard real.count > 1 else { return nil }
            let root = path.nearest(real[0]).along
            var run = 0.0, way = 0.0, sides: [Double] = []
            for (a, b) in zip(real, real.dropFirst()) {
                run += (b - a).length
                guard run >= 100 * metre else { continue }
                let near = path.nearest(b)
                if way == 0, abs(near.along - root) > 50 * metre { way = near.along > root ? 1 : -1 }
                sides.append((b - path.point(at: near.along)).dot(path.tangent(at: near.along).normal))
                if run > 700 * metre { break }
            }
            guard way != 0, !sides.isEmpty else { return nil }
            let side = sides.sorted()[sides.count / 2]
            return (way, side < 0 ? -1 : 1)
        }

        /// Decision 1794: whether a point at `level` stands clear enough below
        /// (`-1`, dive-under) or above (`+1`, fly-over) the main line to cross
        /// it in plan without fouling same-level track; `0` when at the same
        /// level or within ``crossingClearance``.
        static func crossingSign(
            at point: WorldVector, level: RealLineDepotTrace.Level, along path: WorldPath,
            lineHeight: (Double) -> Double, ground: (WorldVector) -> Double
        ) -> Int {
            let main = lineHeight(path.nearest(point).along)
            switch level {
            case .surface:
                return isClear(main - ground(point)) ? -1 : 0
            case .tunnel:
                return isClear(main - (ground(point) - underGround)) ? -1 : 0
            case .elevated:
                return isClear((ground(point) + overGround) - main) ? 1 : 0
            }
        }

        /// Where the game lays the real point `point`: itself, but beside
        /// the line no nearer than ``clear``, and from the turnout at `j`
        /// moving out to there over ``ramp``. `nil` where the real track
        /// crosses the line at the same level or lies behind the turnout.
        /// Decision 1714: `base` how far off the line on that side the track
        /// the turnout is on runs (the second track's offset where the lead
        /// leaves the second track; 0 on the first), which the lead starts at
        /// and stays outside of. Decision 1794: with `gradeSeparated` (a real
        /// dive-under or fly-over clear of the main line vertically by
        /// ``crossingClearance``), past ``ramp`` the track follows its real
        /// alignment across the main line. Decision 1798: with `clearedBeside`
        /// (once the real lead has already moved forward past ``firstAfter``
        /// and outside ``beside``), a perimeter loop well clear of the main
        /// line (`away >= beside`) may curve back behind the turnout (`run < firstAfter`)
        /// without returning inside the main-line corridor.
        static func placed(
            _ point: WorldVector, along path: WorldPath, at j: Double, way: Double, side: Double, base: Double = 0,
            gradeSeparated: Bool = false, clearedBeside: Bool = false
        ) -> WorldVector?? {
            let near = path.nearest(point)
            let run = way * (near.along - j)
            let tangent = path.tangent(at: near.along), on = path.point(at: near.along)
            let off = side * (point - on).dot(tangent.normal)
            if near.away >= beside {
                guard run >= firstAfter || clearedBeside else { return nil }
                return point
            }
            if run < firstAfter { return .some(nil) }
            if gradeSeparated && run >= ramp && off <= base + clear { return point }
            guard off > base - clear / 2 else { return nil }
            // Decision 1806: once a traced yard has already cleared the
            // main-line corridor (`clearedBeside`) past `ramp`, hold a real
            // yard siding to `trackSpacing + 0.1 m` from the adjacent running
            // track rather than pushing it outward by the full 6 m lead
            // `clear` into its neighbouring yard track (e.g. THSR Zuoying
            // way 1493067932 beside way 501102071).
            let clearance = clearedBeside && run >= ramp ? apart + 0.1 * metre : clear
            let wanted = max(off, base + clearance * smooth(run / ramp))
            return on + tangent.normal * (side * wanted)
        }

        /// A berth's way as the game lays it: from the turnout on the line
        /// (`from`, at `j`) to the track's far end. Each point with the
        /// index of its real node (`-1 - n` for the nth point the game
        /// adds beside the line before the first real one) and how the
        /// real track stands there. `nil` where the real way cannot be
        /// laid (see ``placed(_:along:at:way:side:base:gradeSeparated:clearedBeside:)``).
        static func way(
            of berth: RealLineDepotTrace.Berth, in trace: RealLineDepotTrace, real: [WorldVector], from: WorldVector, along path: WorldPath,
            at j: Double, bearing: (way: Double, side: Double), base: Double = 0,
            lineHeight: (Double) -> Double, ground: (WorldVector) -> Double
        ) -> [(id: Int, point: WorldVector, level: RealLineDepotTrace.Level)]? {
            var out: [(id: Int, point: WorldVector, level: RealLineDepotTrace.Level)] = []
            var behind: Int?
            var clearedBeside = false
            func separated(_ point: WorldVector, level: RealLineDepotTrace.Level) -> Bool {
                crossingSign(at: point, level: level, along: path, lineHeight: lineHeight, ground: ground) != 0
            }
            for index in berth.nodes {
                let level = trace.nodes[index].level
                guard let placed = placed(
                    real[index], along: path, at: j, way: bearing.way, side: bearing.side, base: base,
                    gradeSeparated: separated(real[index], level: level), clearedBeside: clearedBeside
                ) else { return nil }
                guard let point = placed else {
                    // Behind the turnout: only before the first one laid.
                    guard out.isEmpty else { return nil }
                    behind = index
                    continue
                }
                // Decision 1730: where the real lead leaves the line at a
                // narrow angle in one long straight (Kaohsiung's South
                // Depot: 72 m off it after 803 m, none of its nodes
                // between), it is laid along that straight, moving off
                // as the real one does, not beside the line all the way
                // and then across.
                if out.isEmpty, let behind, path.nearest(real[index]).away >= beside {
                    let a = real[behind], b = real[index]
                    let parts = Int(((b - a).length / stride).rounded(.up))
                    for k in 1..<max(1, parts) {
                        let t = Double(k) / Double(parts)
                        let sample = a + (b - a) * t
                        guard let between = Self.placed(
                            sample, along: path, at: j, way: bearing.way, side: bearing.side, base: base,
                            gradeSeparated: separated(sample, level: level), clearedBeside: clearedBeside
                        ) else { return nil }
                        guard let at = between else { continue }
                        out.append((-1_000_000 - behind * 1_000 - k, at, level))
                    }
                }
                if path.nearest(real[index]).away >= beside { clearedBeside = true }
                out.append((index, point, level))
            }
            guard let first = out.first else { return nil }
            // Beside the line from the turnout to the first real node.
            let reached = bearing.way * (path.nearest(first.point).along - j)
            var lead: [(id: Int, point: WorldVector, level: RealLineDepotTrace.Level)] = [(-1, from, first.level)]
            var run = firstAfter
            while run < reached - firstAfter {
                let along = j + bearing.way * run
                let point = path.point(at: along) + path.tangent(at: along).normal * (bearing.side * (base + clear * smooth(run / ramp)))
                lead.append((-1 - lead.count, point, first.level))
                run += firstAfter
            }
            return lead + out
        }

        /// Decision 1700: how many nodes every berth's way shares from
        /// the root on: the lead, up to the first switch of the yard.
        static func lead(of trace: RealLineDepotTrace) -> Int {
            guard let first = trace.berths.first else { return 0 }
            var shared = first.nodes.count
            for berth in trace.berths.dropFirst() {
                shared = min(shared, zip(first.nodes, berth.nodes).prefix { $0 == $1 }.count)
            }
            return shared
        }

        /// Decision 1700: the way a line runs on past its end station
        /// into a depot laid on its real tracks past that end: from the
        /// station (`end`, the line's way there `way`) round to the real
        /// node the lead starts at, the line's own end, and where that is
        /// nearer the station than `least` (the room its end's loops
        /// take), on along the real lead that far, short of the yard's
        /// first switch. `nil` where the real lead does not start ahead
        /// of the station or its first switch stands within the loops.
        static func runOn(of trace: RealLineDepotTrace, real: [WorldVector], from end: WorldVector, leaving way: WorldVector, least: Double) -> [WorldVector]? {
            guard let nodes = trace.berths.first?.nodes, nodes.count > 1 else { return nil }
            let shared = lead(of: trace)
            let root = real[nodes[0]], onward = (real[nodes[1]] - root).unit
            guard (root - end).dot(way) > shortest else { return nil }
            let handle = 0.4 * (root - end).length
            var points = (1...16).map { step -> WorldVector in
                let t = Double(step) / 16, u = 1 - t
                let b = end + way * handle, c = root - onward * handle
                return end * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + root * (t * t * t)
            }
            var run = (root - end).length, taken = 0
            while run < least, taken + 1 < shared {
                taken += 1
                run += (real[nodes[taken]] - real[nodes[taken - 1]]).length
                points.append(real[nodes[taken]])
            }
            return run >= least ? points : nil
        }

        /// The shortest piece of track the game lays.
        static let shortest = RealWorldDemo.shortestEdge
        /// Decision 1700: how far a way may turn between two of its
        /// nodes (a light rail's depot loops turn right round within
        /// 70 m): past that, nodes as near as the shortest edge.
        static let turn = 0.6

        /// Every point of a traced depot's ways, for the ground under it
        /// to be read in before it is laid.
        static func groundSamples(of trace: RealLineDepotTrace, real: [WorldVector], step: Double) -> [PlanPoint] {
            var seen = Set<Int>(), out: [PlanPoint] = []
            for nodes in trace.berths.map(\.nodes) + [Array(trace.secondLeadNodes)] {
                for (a, b) in zip(nodes, nodes.dropFirst()) where seen.insert(a &* 1_000_003 &+ b).inserted {
                    let length = (real[b] - real[a]).length
                    for k in 0...max(1, Int(length / step)) {
                        out.append((real[a] + (real[b] - real[a]) * (Double(k) / Double(max(1, Int(length / step))))).plan)
                    }
                }
            }
            return out
        }
    }

    /// Decision 1694: the pieces of a depot laid on its real tracks, from
    /// piece `first` on, and the depot. `real` is each of the trace's
    /// nodes on the map; `from` the line's node the lead leaves at, `j`
    /// along `path`; `lineHeight` the line's height along it; `grade` the
    /// line's ruling grade, which the lead keeps to as the line does (it
    /// runs a kilometre and more from the yard, where a yard's own 3 %
    /// is not looked for). Each berth
    /// is a piece of its own: the first from the turnout, each other from
    /// the switch it leaves an earlier one at, to its track's far end,
    /// where a platform `length` long stands. `nil` where the real tracks
    /// cannot be laid: the lead cannot get to the yard's height at its
    /// grade, a berth is shorter than a train, or a track crosses the line
    /// (its second lead's too, decision 1824).
    static func lay(
        _ site: RealLineDepotSite, traced trace: RealLineDepotTrace, real: [WorldVector], along path: WorldPath, at j: Double,
        from: (at: RealLineAcquisition.NodeAt, point: WorldVector, height: Int64, way: WorldVector), lineHeight: (Double) -> Double,
        grade: Double = RealLineDepotLayout.grade, first: Int, length: Int64, beyond: Bool = false, tandem: Bool = false,
        ground: (WorldVector) -> Double, in language: DisplayLanguage
    ) -> (pieces: [RealLineAcquisition.Piece], depot: RealLineAcquisition.Depot)? {
        guard !trace.berths.isEmpty, let lead = trace.berths.first.map({ $0.nodes.map { real[$0] } }) else { return nil }
        var ways: [[(id: Int, point: WorldVector, level: RealLineDepotTrace.Level)]] = []
        let leaving: WorldVector
        let crossingBasis: (side: Double, base: Double)?
        if beyond {
            // Decision 1700: on from the line's end, which stands on a
            // node of the real lead (``Traced/runOn(of:real:from:leaving:least:)``):
            // every way from that node on, as it really lies.
            let shared = Traced.lead(of: trace)
            guard let taken = lead.prefix(shared).indices.min(by: { (lead[$0] - from.point).length < (lead[$1] - from.point).length }),
                  (lead[taken] - from.point).length < 2 * metre else { return nil }
            for berth in trace.berths {
                ways.append(berth.nodes.dropFirst(taken).enumerated().map { ($1, $0 == 0 ? from.point : real[$1], trace.nodes[$1].level) })
            }
            leaving = from.way
            crossingBasis = nil
        } else {
            guard let bearing = Traced.bearing(of: lead, along: path) else { return nil }
            // Decision 1714: off the second track, which runs beside the
            // line on the lead's side: from that track's offset out.
            let off = bearing.side * (from.point - path.point(at: j)).dot(path.tangent(at: j).normal)
            let base = off > metre ? off : 0
            for berth in trace.berths {
                guard let way = Traced.way(
                    of: berth, in: trace, real: real, from: from.point, along: path, at: j, bearing: bearing, base: base,
                    lineHeight: lineHeight, ground: ground
                ) else { return nil }
                ways.append(way)
            }
            // Decision 1824: and its second real lead, where it has one,
            // has to stand clear of the line as the first does.
            if let second = trace.secondLead {
                guard Traced.validateSecondaryLead(
                    second, along: path, real: trace.secondLeadNodes.map { real[$0] }, lineHeight: lineHeight, ground: ground
                ) != nil else { return nil }
            }
            leaving = from.way * bearing.way
            crossingBasis = (bearing.side, base)
        }
        guard ways.allSatisfy({ $0.count > 1 }) else { return nil }
        let count = ways.count
        // How far along each way each of its points is.
        var runs: [[Double]] = ways.map { way in
            var out = [0.0]
            for (a, b) in zip(way, way.dropFirst()) { out.append(out[out.count - 1] + (b.point - a.point).length) }
            return out
        }
        func point(_ k: Int, _ s: Double) -> WorldVector {
            let run = runs[k], way = ways[k]
            let s = min(max(s, 0), run[run.count - 1])
            let index = min(way.count - 2, max(0, (run.firstIndex { $0 > s } ?? run.count) - 1))
            let span = run[index + 1] - run[index]
            return way[index].point + (way[index + 1].point - way[index].point) * (span > 0 ? (s - run[index]) / span : 0)
        }
        func tangent(_ k: Int, _ s: Double, from low: Double) -> WorldVector {
            let end = runs[k][runs[k].count - 1]
            return (point(k, min(end, s + Traced.reach)) - point(k, max(low, s - Traced.reach))).unit
        }
        // How far way `k` turns from `a` to `b` along it, in radians.
        func turned(_ k: Int, _ a: Double, _ b: Double) -> Double {
            var total = 0.0, before: WorldVector?
            for (n, s) in runs[k].enumerated().dropFirst() where s > a && runs[k][n - 1] < b {
                let way = (ways[k][n].point - ways[k][n - 1].point).unit
                // The chord of the turn, near enough its angle.
                if let before { total += (2 * max(0, 1 - before.dot(way))).squareRoot() }
                before = way
            }
            return total
        }
        // Each berth after the first leaves the earlier one it shares the
        // most track with, at the last node they share.
        func shared(_ a: Int, _ b: Int) -> Int {
            var n = 0
            while n < min(ways[a].count, ways[b].count), ways[a][n].id == ways[b][n].id { n += 1 }
            return n
        }
        var parent = [Int](repeating: 0, count: count), split = [Double](repeating: 0, count: count)
        for k in 1..<max(1, count) {
            let best = (0..<k).max { shared($0, k) < shared($1, k) || (shared($0, k) == shared($1, k) && $0 > $1) }!
            guard shared(best, k) > 0, shared(best, k) < ways[k].count else { return nil }
            parent[k] = best
            split[k] = runs[k][shared(best, k) - 1]
        }
        let need = Traced.need(length)
        let lastSwitch = (0..<count).map { k in
            ((0..<count).filter { $0 > k && parent[$0] == k }.map { split[$0] } + [k > 0 ? split[k] : 0]).max()!
        }
        // Decision 1798: on a double-ended siding whose far-end turnout stub
        // converges back within GameCore's 4.0 m track spacing of an adjacent
        // spine track (e.g. KLRT north bank ways 501281478 and 501281476 next
        // to spine 501281475), trim that stub back along the real OSM track to
        // the furthest point clear of every other berth by at least 4.5 m.
        let clearMargin = Traced.apart + 0.5 * metre
        for k in 0..<count {
            let others = (0..<count).filter { $0 != k }.map { j in ways[j].dropFirst(max(0, shared(j, k) - 1)).map(\.point) }
            guard !others.isEmpty else { continue }
            func distToOthers(_ at: WorldVector) -> Double {
                others.flatMap { way in zip(way, way.dropFirst()).map { at.distance(toSegment: $0, $1) } }.min() ?? .infinity
            }
            let end = runs[k][runs[k].count - 1]
            guard distToOthers(ways[k][ways[k].count - 1].point) < clearMargin else { continue }
            let floor = max(end - Traced.interiorTailLimit, lastSwitch[k] + need + 1)
            var s = end - Traced.sampled
            while s >= floor {
                if distToOthers(point(k, s)) >= clearMargin {
                    // If the converging far-end turnout curve begins within one
                    // `gap` before `s`, snap back to that tangent vertex so the
                    // dead-straight siding runs cleanly to its buffer stop.
                    let snapped: Double = {
                        for m in ways[k].indices where m > 0 && runs[k][m] < s && runs[k][m] >= max(floor, s - Self.gap) {
                            let prev = ways[k][m - 1].point, curr = ways[k][m].point
                            if curr.distance(toSegment: prev, point(k, s)) > Traced.flush,
                               distToOthers(curr) >= clearMargin {
                                return runs[k][m]
                            }
                        }
                        return s
                    }()
                    let trimmedPoint = point(k, snapped)
                    let last = ways[k][ways[k].count - 1]
                    var keptWays: [(id: Int, point: WorldVector, level: RealLineDepotTrace.Level)] = []
                    var keptRuns: [Double] = []
                    for (entry, dist) in zip(ways[k], runs[k]) where dist < snapped - 1 {
                        keptWays.append(entry)
                        keptRuns.append(dist)
                    }
                    keptWays.append((id: last.id, point: trimmedPoint, level: last.level))
                    keptRuns.append(snapped)
                    ways[k] = keptWays
                    runs[k] = keptRuns
                    break
                }
                s -= Traced.sampled
            }
        }
        guard (0..<count).allSatisfy({ runs[$0][runs[$0].count - 1] - need > (count > 1 ? split[$0] : 0) }) else { return nil }
        // Decision 1740: with `tandem`, how far back from its far end each
        // berth's way runs straight and clear of every other's
        // (``Traced/apart``), from the switch it leaves each at on: its
        // siding from there. Decision 1798: on a double-ended siding whose far
        // turnout tail bends within ``Traced/interiorTailLimit``, also check
        // the straight interior ending at `tandemEnd[k] <= end - gap - 2 m` so
        // the long straight section holds tandem trains while a smooth cubic
        // tail still reaches the real far end with arc length >= shortestEdge.
        let throatAt = count > 1 ? split[1...].min()! : 0
        var clearFrom = (0..<count).map { runs[$0][runs[$0].count - 1] }
        var tandemEnd = (0..<count).map { runs[$0][runs[$0].count - 1] }
        if tandem {
            for k in 0..<count {
                let others = (0..<count).filter { $0 != k }.map { j in ways[j].dropFirst(max(0, shared(j, k) - 1)).map(\.point) }
                let end = runs[k][runs[k].count - 1]
                func clearBack(from cap: Double) -> Double {
                    let far = point(k, cap)
                    let farNear = others.contains { way in
                        zip(way, way.dropFirst()).contains { far.distance(toSegment: $0, $1) < Traced.apart + 2 * Traced.flush }
                    }
                    if farNear { return cap }
                    var s = cap
                    while s - Traced.sampled >= 0 {
                        let at = point(k, s - Traced.sampled)
                        let lead = s - Traced.sampled - Traced.tandemMargin, chordFrom = point(k, max(0, lead))
                        let near = others.contains { way in
                            zip(way, way.dropFirst()).contains {
                                at.distance(toSegment: $0, $1) < Traced.apart + 2 * Traced.flush || chordFrom.distance(toSegment: $0, $1) < Traced.apart + 2 * Traced.flush
                            }
                        }
                        let bends = zip(runs[k], ways[k]).contains {
                            $0.0 > lead && $0.0 < cap && $0.1.point.distance(toSegment: chordFrom, far) > Traced.flush
                        }
                        if near || bends { break }
                        s -= Traced.sampled
                    }
                    return s
                }
                clearFrom[k] = clearBack(from: end)
                let minFrom = max(lastSwitch[k] + Self.gap + Traced.tandemMargin, throatAt)
                var bestSpan = max(0, end - max(clearFrom[k], minFrom))
                for m in runs[k].indices where runs[k][m] < end && end - runs[k][m] <= Traced.interiorTailLimit {
                    let cap = min(runs[k][m], end - Self.gap - 2 * metre)
                    guard cap - minFrom > bestSpan, cap - minFrom >= Double(length) + Traced.tandemMargin else { continue }
                    let s = clearBack(from: cap)
                    let span = cap - max(s, minFrom)
                    if span > bestSpan, span >= Double(length) + Traced.tandemMargin {
                        bestSpan = span
                        clearFrom[k] = s
                        tandemEnd[k] = cap
                    }
                }
            }
        }
        // Where each tandem siding's platform starts: past its last switch
        // and the yard's first, and beside a neighbour (a track within
        // ``Traced/neighbour``) only where that one is laid straight along its
        // real track too, from its own siding's node on: a track still
        // curving to its node, a little off its real one, would come
        // nearer than the track spacing and foul the trains standing
        // there. `nil`: a single train's siding at the far end.
        var tandemFrom = [Double?](repeating: nil, count: count)
        if tandem {
            func node(_ k: Int) -> Double {
                tandemFrom[k].map { max(lastSwitch[k] + Self.gap, $0 - Traced.tandemMargin) } ?? runs[k][runs[k].count - 1] - need
            }
            func tandemFits(_ k: Int, from: Double) -> Bool {
                let end = runs[k][runs[k].count - 1]
                if tandemEnd[k] < end { return from <= tandemEnd[k] - Double(length) - Traced.tandemMargin }
                return from < end - need + RealWorldDemo.platformMargin
            }
            // How far along way `j` the point nearest `at` is, and how far
            // from it, past its prefix shared with way `k`.
            func nearest(_ j: Int, to at: WorldVector, past k: Int) -> (along: Double, away: Double) {
                var best = (along: 0.0, away: Double.infinity)
                for i in max(0, shared(j, k) - 1)..<(ways[j].count - 1) {
                    let a = ways[j][i].point, b = ways[j][i + 1].point, span = (b - a).length
                    guard span > 0 else { continue }
                    let t = min(1, max(0, (at - a).dot(b - a) / (span * span)))
                    let away = (a + (b - a) * t - at).length
                    if away < best.away { best = (runs[j][i] + t * span, away) }
                }
                return best
            }
            for k in 0..<count {
                let from = max(clearFrom[k], lastSwitch[k] + Self.gap + Traced.tandemMargin, throatAt)
                if tandemFits(k, from: from) {
                    tandemFrom[k] = from
                } else {
                    tandemEnd[k] = runs[k][runs[k].count - 1]
                }
            }
            let tight = Traced.apart + 1.0 * metre
            var moved = true, rounds = 0
            while moved && rounds < 8 {
                moved = false
                rounds += 1
                for k in 0..<count {
                    guard var from = tandemFrom[k] else { continue }
                    for j in 0..<count where j != k {
                        var near = nearest(j, to: point(k, from), past: k)
                        if near.away < Traced.neighbour, near.along < node(j) {
                            // Decision 1798: a track >= 5.0 m away running along
                            // a straight spine (e.g. KLRT 501281475 beside
                            // 501281478) does not curve within 4.0 m spacing.
                            if near.away >= tight,
                               let seg = (0..<(ways[j].count - 1)).first(where: { runs[j][$0] <= near.along && near.along <= runs[j][$0 + 1] }),
                               runs[j][seg + 1] - runs[j][seg] >= Traced.stride {
                                continue
                            }
                            // Step forward only while still close to the
                            // curving neighbour, so diverging sidings (e.g.
                            // Yilan 593001242 leaving spine 519526791) only
                            // yield their narrow throat.
                            let cap = min(tandemEnd[k], from + (node(j) - near.along))
                            while from < cap && near.away < Traced.neighbour && near.along < node(j) {
                                from = min(cap, from + Traced.sampled)
                                near = nearest(j, to: point(k, from), past: k)
                            }
                        }
                    }
                    guard from != tandemFrom[k] else { continue }
                    moved = true
                    if tandemFits(k, from: from) {
                        tandemFrom[k] = from
                    } else {
                        tandemFrom[k] = nil
                        tandemEnd[k] = runs[k][runs[k].count - 1]
                    }
                }
            }
        }

        // Heights. The yard, from the first switch on, is level: at the
        // ground's height under its berths (or where its real tracks
        // stand on a bridge or in a tunnel, that high or deep), and the
        // lead goes from the line's height to it, each point as its real
        // track stands: beside the line at the line's height, on a bridge
        // away from it over the ground, on the ground, or under it.
        func wanted(_ entry: (id: Int, point: WorldVector, level: RealLineDepotTrace.Level)) -> Double {
            switch entry.level {
            case .surface: return ground(entry.point)
            case .tunnel: return ground(entry.point) - Traced.underGround
            case .elevated:
                let near = path.nearest(entry.point)
                if near.away < Traced.beside {
                    let main = lineHeight(near.along), bridge = ground(entry.point) + Traced.overGround
                    // Decision 1794: an elevated bridge crossing a ground or
                    // tunnel main line keeps bridge height rather than dropping
                    // onto the main line.
                    return Traced.isClear(bridge - main) ? bridge : main
                }
                return ground(entry.point) + Traced.overGround
            }
        }
        let throat = count > 1 ? split[1...].min()! : (tandemFrom[0].map { max(Self.gap, $0 - Traced.tandemMargin) } ?? (runs[0][runs[0].count - 1] - need))
        let stood = (0..<count).flatMap { k -> [Double] in
            let end = runs[k][runs[k].count - 1]
            let level = ways[k][ways[k].count - 1].level
            return [end - need, end - need / 2, end].map { wanted((0, point(k, $0), level)) }
        }.sorted()
        let yardHeight = stood[stood.count / 2]
        let rootHeight = Double(from.height)
        let g = min(Self.grade, grade) * Traced.ofTheGrade
        guard abs(rootHeight - yardHeight) <= g * throat else { return nil }
        // Decision 1794: hard vertical clearance bounds across any grade-separated
        // dive-under or fly-over crossing of the main line on the shared lead.
        let before = zip(runs[0], ways[0]).filter { $0.0 < throat }
        var crossingBounds: [(index: Int, s: Double, sign: Int, limit: Double)] = []
        var crossingPins: [Double] = []
        if let basis = crossingBasis, !before.isEmpty {
            let lowEnv = (basis.base > 0 ? 0 : -HighSpeedDemo.trackOffset) - Traced.clear
            let highEnv = basis.base + Traced.clear
            let offsets: [Double] = before.map { _, entry in
                let near = path.nearest(entry.point)
                return basis.side * (entry.point - path.point(at: near.along)).dot(path.tangent(at: near.along).normal)
            }
            func inSpan(_ i: Int) -> Bool {
                before[i].0 >= Traced.ramp && offsets[i] >= lowEnv && offsets[i] <= highEnv
            }
            func crossesEdge(_ i: Int) -> Bool {
                guard i + 1 < before.count, before[i + 1].0 >= Traced.ramp else { return false }
                let lo = min(offsets[i], offsets[i + 1]), hi = max(offsets[i], offsets[i + 1])
                return lo <= highEnv && hi >= lowEnv && lo <= basis.base - Traced.clear / 2
            }
            var index = 0
            while index < before.count {
                guard inSpan(index) || crossesEdge(index) else { index += 1; continue }
                var start = index, end = index
                while end + 1 < before.count && (inSpan(end + 1) || crossesEdge(end)) { end += 1 }
                if start > 0 && crossesEdge(start - 1) { start -= 1 }
                if end + 1 < before.count && crossesEdge(end) { end += 1 }
                let crossed = (start...end).contains { offsets[$0] <= basis.base - Traced.clear / 2 }
                if crossed {
                    let signs = (start...end).compactMap { i -> Int? in
                        guard offsets[i] <= basis.base - Traced.clear / 2 else { return nil }
                        return Traced.crossingSign(at: before[i].1.point, level: before[i].1.level, along: path, lineHeight: lineHeight, ground: ground)
                    }
                    guard let sign = signs.first, sign != 0, signs.allSatisfy({ $0 == sign }) else { return nil }
                    // Step one node outside the horizontal envelope at both ends
                    // so the crossing edge(s) hold full vertical clearance throughout.
                    if start > 0 && inSpan(start) { start -= 1 }
                    if end + 1 < before.count && inSpan(end) { end += 1 }
                    let mainHeights = (start...end).map { lineHeight(path.nearest(before[$0].1.point).along) }
                    let clearance = Traced.crossingClearance + Traced.crossingMargin
                    let limit = sign < 0 ? mainHeights.min()! - clearance : mainHeights.max()! + clearance
                    for i in start...end {
                        crossingBounds.append((i, before[i].0, sign, limit))
                    }
                    let sStart = before[start].0
                    let sEnd = max(before[end].0, sStart + Self.gap)
                    if sStart > Self.gap && sStart < throat - Self.gap { crossingPins.append(sStart) }
                    if sEnd > sStart + Self.gap - 1 && sEnd < throat - Self.gap { crossingPins.append(sEnd) }
                }
                index = end + 1
            }
        }
        // The lead's profile at each of its points up to the throat.
        var profile: [(s: Double, height: Double)] = []
        do {
            var asked = before.map { wanted($0.1) }
            for bound in crossingBounds {
                asked[bound.index] = bound.sign < 0 ? min(asked[bound.index], bound.limit) : max(asked[bound.index], bound.limit)
            }
            for (index, entry) in before.enumerated() {
                let s = entry.0
                // The mean of the steepest way under and over what is
                // asked, each within the grade; then within the grade of
                // both ends and any grade-separated crossing clearance.
                let under = before.indices.map { asked[$0] - g * abs(before[$0].0 - s) }.max()!
                let over = before.indices.map { asked[$0] + g * abs(before[$0].0 - s) }.min()!
                var low = max(rootHeight - g * s, yardHeight - g * (throat - s))
                var high = min(rootHeight + g * s, yardHeight + g * (throat - s))
                for bound in crossingBounds {
                    if bound.sign < 0 {
                        high = min(high, bound.limit + g * abs(s - bound.s))
                    } else {
                        low = max(low, bound.limit - g * abs(s - bound.s))
                    }
                }
                guard low <= high + 1 else { return nil }
                profile.append((s, index == 0 ? rootHeight : min(high, max(low, (under + over) / 2))))
            }
            for bound in crossingBounds {
                if bound.sign < 0, yardHeight > bound.limit + g * (throat - bound.s) + 1 { return nil }
                if bound.sign > 0, yardHeight < bound.limit - g * (throat - bound.s) - 1 { return nil }
            }
            profile.append((throat, yardHeight))
        }
        func height(_ s: Double) -> Int64 {
            guard s < throat, let next = profile.firstIndex(where: { $0.s > s }), next > 0 else { return Int64(yardHeight.rounded()) }
            let a = profile[next - 1], b = profile[next]
            return Int64((a.height + (b.height - a.height) * (s - a.s) / (b.s - a.s)).rounded())
        }

        // The pieces. A node laid on a berth's way: how far along it, its
        // node, its point and the track's way there.
        struct Laid {
            let s: Double
            let at: RealLineAcquisition.NodeAt
            let point: WorldVector
            let tangent: WorldVector
        }
        let gap = Self.gap
        var pieces: [RealLineAcquisition.Piece] = []
        var platforms: [RealLineAcquisition.PieceAt] = []
        var lengths: [Int64] = []
        var attached = [Laid?](repeating: nil, count: count)
        attached[0] = Laid(s: 0, at: from.at, point: from.point, tangent: leaving)
        var middles: [WorldVector] = []
        for k in 0..<count {
            guard let start = attached[k] else { return nil }
            let end = runs[k][runs[k].count - 1]
            var berthFrom = end - need
            // Its switches in order; one nearer than the shortest edge to
            // the node before it shares that node.
            let children = (0..<count).filter { $0 > k && parent[$0] == k }.sorted { split[$0] < split[$1] }
            var chosen = [start.s]
            if k == 0, !crossingPins.isEmpty {
                let firstChild = children.first.map { split[$0] } ?? berthFrom
                for pin in crossingPins.sorted() where pin - chosen[chosen.count - 1] >= gap && firstChild - pin >= gap {
                    chosen.append(pin)
                }
            }
            var leaves: [(child: Int, node: Int)] = []
            for child in children {
                if split[child] - chosen[chosen.count - 1] >= (tandem ? Traced.ladder : gap) { chosen.append(split[child]) }
                leaves.append((child, chosen.count - 1))
            }
            guard chosen[chosen.count - 1] <= berthFrom + 1 else { return nil }
            // Decision 1740: a tandem siding from where its track runs
            // clear of the others (and past the yard's first switch), as
            // far as that is short of a single train's.
            let lastSwitch = chosen[chosen.count - 1]
            var platformFrom: Double?, tandemBerth: Double?
            // Its node an edge's length past its last switch at least, so
            // that it runs straight from there, not from the switch.
            if let from = tandemFrom[k].map({ max($0, lastSwitch + gap + Traced.tandemMargin, throat) }),
               tandemEnd[k] < end ? from <= tandemEnd[k] - Double(length) - Traced.tandemMargin : from < berthFrom + RealWorldDemo.platformMargin {
                platformFrom = from
                tandemBerth = max(lastSwitch + gap, from - Traced.tandemMargin)
            }
            if berthFrom - lastSwitch >= gap { chosen.append(berthFrom) }
            let berthNode = chosen.count - 1
            // No edge short of the berth longer than the stride.
            var marks: [Double] = [], index: [Int] = []
            for (a, b) in zip(chosen, chosen.dropFirst()) {
                index.append(marks.count)
                // Decision 1700: and none turning further than a curve
                // of the game follows a real one round.
                let most = max(1, Int((b - a) / Traced.shortest))
                let parts = max(1, Int(((b - a) / Traced.stride).rounded(.up)), min(most, Int((turned(k, a, b) / Traced.turn).rounded(.up))))
                marks += (0..<parts).map { a + (b - a) * Double($0) / Double(parts) }
            }
            index.append(marks.count)
            marks.append(chosen[chosen.count - 1])
            var berthAt = index[berthNode]
            let hasInteriorTail = tandemBerth != nil && tandemEnd[k] < end
            // Decision 1740: the tandem siding's node in place of the
            // single train's, the nodes before it as they were: two tracks
            // leaving one switch are laid as the single trains' were,
            // which keeps them from crossing where they have hardly parted.
            if let tandemBerth {
                marks = marks.filter { $0 <= lastSwitch || $0 < tandemBerth - gap }
                if tandemBerth - marks[marks.count - 1] >= gap { marks.append(tandemBerth) }
                berthAt = marks.count - 1
                berthFrom = marks[berthAt]
            }
            if hasInteriorTail { marks.append(tandemEnd[k]) }
            marks.append(end)
            let piece = first + pieces.count
            // The berth straight where the real track is.
            let straightTarget = hasInteriorTail ? tandemEnd[k] : end
            let straightIndex = hasInteriorTail ? marks.count - 2 : marks.count - 1
            let berthStart = berthAt == 0 ? start.point : point(k, marks[berthAt]), berthEnd = point(k, straightTarget)
            let chord = (berthEnd - berthStart).unit
            let bends = zip(runs[k], ways[k]).filter { $0.0 > marks[berthAt] && $0.0 < straightTarget }.map { $0.1.point.distance(toSegment: berthStart, berthEnd) }.max() ?? 0
            let straight = berthAt > 0 && bends <= Traced.straight
            var laid: [Laid] = []
            for (n, s) in marks.enumerated() {
                if n == 0 {
                    laid.append(start)
                } else {
                    let way = (n == berthAt || n == straightIndex) && straight ? chord : tangent(k, s, from: start.s)
                    laid.append(Laid(s: s, at: RealLineAcquisition.NodeAt(piece: piece, node: n), point: point(k, s), tangent: way))
                }
            }
            for (child, node) in leaves { attached[child] = laid[index[node]] }
            var curves: [TrackCurve] = []
            for (edgeIndex, (a, b)) in zip(laid, laid.dropFirst()).enumerated() {
                let isStraightEdge = edgeIndex == berthAt && straight
                curves.append(isStraightEdge ? .straight : cubic(a.point, leaving: a.tangent, b.point, arriving: b.tangent, handle: (b.point - a.point).length / 3))
            }
            let built = Self.piece(
                laid.enumerated().map { n, node in n == 0 && k == 0 ? coordinate(node.point, from.height) : coordinate(node.point, height(node.s)) },
                curves, start: start.at
            )
            if let platformFrom {
                let at = built.distances[berthAt] + (platformFrom - marks[berthAt])
                platforms.append(RealLineAcquisition.PieceAt(piece: piece, distance: at))
                lengths.append(max(length, Int64((built.distances[straightIndex] - Traced.tandemMargin - at).rounded(.down))))
            } else {
                platforms.append(RealLineAcquisition.PieceAt(
                    piece: piece, distance: built.distances[berthAt] + (berthFrom - marks[berthAt]) + RealWorldDemo.platformMargin
                ))
                lengths.append(length)
            }
            middles.append(point(k, hasInteriorTail ? (marks[berthAt] + tandemEnd[k]) / 2 : end - need / 2))
            pieces.append(built)
        }
        let centre = middles.reduce(WorldVector(x: 0, y: 0), +) * (1 / Double(middles.count))
        var depot = RealLineAcquisition.Depot(name: site.name(in: language), at: centre.plan, platforms: platforms, length: length)
        if tandem { depot.lengths = lengths }
        return (pieces, depot)
    }
}
