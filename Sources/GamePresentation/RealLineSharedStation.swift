import GameCore

// SHARED-STATION-LEVEL (2026-11-18, the owner's screenshot of Rovaniemi on
// 138): the Kemijärvi line and the Muurola line both end at Rovaniemi. The
// one bought second was laid along the same real track as the first, met
// its station tracks, was refused, and was laid again with its Rovaniemi
// platforms raised (decision 809, through decision 462's
// ``RealLineLaying/StationRaising/viaductsAndShared``): its four platform
// tracks stood 16 m up on a viaduct, each within a metre (in plan) of one
// of the first line's three on the ground below. One station, two levels,
// the tracks stacked over each other.
//
// Now a line's end at a station another of the company's lines calls at
// (by the junction, or by its real name, as decision 400 joins them) whose
// track lies along the line's way is laid beside that track first: the
// way moved square to itself so the new line's nearest station track
// stands an island's width (decision 741's 11 m) past the outermost track
// there, on whichever side is the shorter move, from the end of the way
// back to past the last of the company's track along it, and over a
// further 200 m back onto the real line. Its station stands level at the
// height of the platforms already there on the ground
// (``sharedPlatformHeight(of:)``), so the station is one level, its tracks
// side by side and an island between the two lines. Where that is still
// refused, the raise of decision 809 is tried after it, as before.
// Taiwan's Zhuzhong too: the Liujia Line's platforms stay up on its real
// viaduct (decision 462), beside the Neiwan Line's, not over them. Track
// a removed line left (decision 528) is not laid beside: only a station
// another line calls at moves the way.
//
// Neither reference lays two bought lines into one station (decision 809's
// table): native. Decision 848.

extension RealLineLaying {
    /// How far a line's end station's tracks stand to either side of its
    /// way (positive on the right going up the line, as a loop's offset):
    /// its own track at 0 and its loops (``endStationSides(of:name:loops:layout:)``).
    static func endStationExtent(of line: RealBranchLine, name: String, tracks: Int, layout: RealLineLayout) -> ClosedRange<Double> {
        // Decision 1307: a four-track station's, all four.
        if let quad = quadStationExtent(of: line.id, name: name) { return quad }
        let offsets = endStationSides(of: line, name: name, loops: max(0, tracks - 1), layout: layout).prefix(max(0, tracks - 1)).map(\.0)
        return min(0, offsets.min() ?? 0)...max(0, offsets.max() ?? 0)
    }

    /// The loops of an end station, nearest first, each its offset, its
    /// level (how deep it lies) and whether it leaves the second track:
    /// an island end's (decision 748, decision 792) its first loop on the
    /// right the island's width out and the others beyond
    /// ``RealLineAcquisition/besideIslandOffset`` on the left; another
    /// end's one either side, level by level.
    /// Decision 1835: an end listed in `throats`, its entry's tracks.
    static func endStationSides(
        of line: RealBranchLine, name: String, loops: Int, layout: RealLineLayout, throats: [RealLineTerminalThroat] = RealLineTerminalThroat.declared
    ) -> [(Double, Int, Bool)] {
        if let throat = throats.first(where: { $0.line == line.id && $0.stop == name }) { return throat.sides }
        // Decision 995: the real station's.
        if let real = RealBranchLine.realLoops(system: line.system, network: line.network, name: name, end: true) { return real }
        let offset = layout.loopOffset
        let island = line.islandStations.contains(name) && (line.isUrban || loops <= 2)
        if island {
            let close = RealLineAcquisition.besideIslandOffset
            return [(RealLineAcquisition.islandSpacing, 1, false)]
                + (2...layout.endLevels + 2).map { level in (-(close + Double(level - 2) * offset), line.isUrban ? level : level - 1, false) }
        }
        return (1...layout.endLevels).flatMap { level -> [(Double, Int, Bool)] in
            [(Double(level) * offset, level, false), (-Double(level) * offset, level, false)]
        }
    }

    /// Decision 1307: how far the tracks of station `name` of a line with
    /// a four-track stretch (``QuadTrackSpec/declared(of:)``) stand to
    /// either side of its way, where the stretch has it
    /// (``QuadCrossSection/extent``); `nil` elsewhere, and for every line
    /// before. So a line bought beside it, first or second, stands clear
    /// of all four.
    static func quadStationExtent(of line: String, name: String) -> ClosedRange<Double>? {
        guard let spec = QuadTrackSpec.declared(of: line), let station = spec.stations.first(where: { $0.name == name }) else { return nil }
        return station.section(express: spec.express).extent
    }

    /// How far back from a shared end the way is held beside the
    /// company's track before it moves back onto the real line.
    static let sharedEndBlend = 200 * RealLineAcquisition.metre
    /// How far past a shared end, beyond its station, the company's track
    /// still sets how far the end is moved (ZHUZHONG-LEVEL).
    static let sharedEndPast = 40 * RealLineAcquisition.metre
    /// How near the way the company's track counts as lying along it.
    static let sharedEndReach = 60 * RealLineAcquisition.metre

    /// Decision 1336: ``sharedEndReach``, or as far off the way as a stop
    /// whose own tracks will stand `extent` to either side of it must be
    /// clear of the company's track (its furthest track and an island's
    /// width, ``RealLineAcquisition/islandSpacing``) where that is
    /// further: a four-track yard's. 60 m for every extent up to 49 m.
    static func sharedEndReach(for extent: ClosedRange<Double>) -> Double {
        max(sharedEndReach, max(-extent.lowerBound, extent.upperBound) + RealLineAcquisition.islandSpacing)
    }

    /// How far a station between a line's ends stands to either side of
    /// its way: the second track on the left (out to the island's width at
    /// an island station, decision 748), a loop on the right, and an
    /// overtaking station's second loop outside the second track (decision
    /// 605). SHARED-STATION-THROUGH.
    /// Decision 2386: without the real station's loops where not `real`.
    static func throughStationExtent(of line: RealBranchLine, name: String, tracks: Int, overtakes: Bool, layout: RealLineLayout, real: Bool = true) -> ClosedRange<Double> {
        // Decision 1307: a four-track station's, all four.
        if let quad = quadStationExtent(of: line.id, name: name) { return quad }
        // Decision 1360: the second track where it runs past the station
        // (on a line of single and double stretches, its double run's).
        let second = !line.hasSecondTrack(at: name) ? 0 : line.islandStations.contains(name) ? RealLineAcquisition.islandSpacing : HighSpeedDemo.trackOffset
        let sides = throughStationSides(of: line, name: name, tracks: tracks, overtakes: overtakes, layout: layout, real: real)
        let left = second + (sides.filter(\.2).map { -$0.0 }.max() ?? 0)
        return -left...max(0, sides.filter { !$0.2 }.map(\.0).max() ?? 0)
    }

    /// The loops of a station between a line's ends, each its offset (from
    /// the second track where it leaves that), its level and whether it
    /// leaves the second track: one on the right; an overtaking station's
    /// (decision 605) one outside each track; decision 995, the real
    /// station's (``RealBranchLine/realLoops(system:network:name:end:)``).
    /// As many as it has beyond its line's tracks.
    static func throughStationSides(of line: RealBranchLine, name: String, tracks: Int, overtakes: Bool, layout: RealLineLayout, real: Bool = true) -> [(Double, Int, Bool)] {
        if real, let real = RealBranchLine.realLoops(system: line.system, network: line.network, name: name, end: false) { return real }
        let offset = layout.loopOffset
        let loops = overtakes ? 2 : tracks - (line.hasSecondTrack(at: name) ? 2 : 1)
        let sides = overtakes ? [(offset, 1, false), (-offset, 1, true)] : [(offset, 1, false)]
        return Array(sides.prefix(max(0, loops)))
    }

    /// `path`, with each end at a station of the company's (`shared`, by
    /// the stop's index) whose track lies along it moved beside that track
    /// (SHARED-STATION-LEVEL); with `through`, each station between the
    /// ends too (SHARED-STATION-THROUGH), held beside the company's track
    /// either way along the line as far as it runs along the way; `nil`
    /// where no stop is moved. `extent` is how far the stop's own tracks
    /// will stand to either side of the way. Decision 995: where `sunk`
    /// says a stop stands in its line's real tunnel, the company's track
    /// up on a viaduct there (both its ends half a crossing's clearance
    /// over the ground or more) is not counted: a tunnel under a viaduct
    /// is in neither's way, as ``platformsAreUnderTheGround(of:)`` keeps a
    /// viaduct's station over a tunnel's. SANYO-SHINKANSEN-KOKURA
    /// (decision 1029), the other way round: where `raised` says a stop
    /// stands on its line's real viaduct, the company's track under the
    /// ground there (both its ends half a crossing's clearance under it or
    /// more) is not counted either. Decision 1273: where `storey` says a
    /// stop is a storey of its station (``Storey``), the company's track
    /// that crosses the way there at more than the rule's angle
    /// (``VerticalInterchangeRule/crossingAngle``) is on another storey,
    /// and not counted: only the track that runs along the way is.
    /// Decision 1336: where `yard` says how far along the way a stop's own
    /// tracks stand off the line's spacing (a four-track station's throat,
    /// ``quadStationYard(of:name:platformLength:)``), the company's track is
    /// looked for at least that far along, and track counts as lying along
    /// the way as far off it as the stop's own tracks will stand and an
    /// island's width more (``sharedEndReach(for:)``), where that is more
    /// than ``sharedEndReach``. A stop with no yard, as every station sold
    /// is, is looked at as before.
    func sharedEnds(
        of path: WorldPath, points: [WorldVector], through: Bool = false, alongReach: Double? = nil, shared: (Int) -> StationID?, extent: (Int) -> ClosedRange<Double>,
        yard: (Int) -> Double? = { _ in nil },
        sunk: (Int) -> Bool = { _ in false }, raised: (Int) -> Bool = { _ in false }, storey: (Int) -> Bool = { _ in false }
    ) -> (path: WorldPath, moved: [Int])? {
        guard points.count >= 2 else { return nil }
        // The company's track near the way, sampled as the network tool
        // surveys it.
        let gap = RealLineAcquisition.islandSpacing
        let last = points.count - 1
        // Each move: the stop, where it is along the way, and how far it
        // is held toward the way's start (`before`) and its end (`after`);
        // `nil` for all the way past an end.
        var moves: [(stop: Int, at: Double, before: Double?, after: Double?, by: Double)] = []
        for stop in through ? Array(0...last) : [0, last] {
            // Only a station another line calls at: track a line left
            // when it was removed is taken up and laid again (decision 528),
            // not laid beside.
            guard let station = shared(stop), world.station(id: station) != nil,
                  world.lines.contains(where: { $0.stops.contains(station) }) else { continue }
            let at = path.nearest(points[stop]).along
            // Every point of the company's track beside the way within
            // reach of this stop: for an end, from the end of the way back
            // past its station toward the line's middle; for a station
            // between the ends, either way along the line.
            var across: [Double] = [], toward: [Double] = [], away: [Double] = []
            let own = extent(stop)
            let throat = yard(stop)
            let reach = throat == nil ? Self.sharedEndReach : Self.sharedEndReach(for: own)
            let box = max(alongReach ?? (RealLineAcquisition.runOn + RealLineAcquisition.junctionReach), throat ?? 0)
            let stopPoint = points[stop]
            // Decision 1889: only the points within reach count, so only
            // the segments near a point are measured.
            let near = WorldPath.Near(path, reach: reach)
            let inATunnel = sunk(stop), onAViaduct = !inATunnel && raised(stop)
            let ownStorey = storey(stop)
            for edge in world.network.edges {
                guard let from = world.network.node(edge.from), let to = world.network.node(edge.to) else { continue }
                let a = WorldVector(from.position.plan), b = WorldVector(to.position.plan)
                guard min((a - stopPoint).length, (b - stopPoint).length) < box + Double(edge.length) else { continue }
                // Decision 1273: on another storey of the station.
                if ownStorey, (a - b).length > 0 {
                    let angle = (b - a).angle(to: path.tangent(at: path.nearest((a + b) * 0.5).along))
                    if min(angle, Double.pi - angle) > VerticalInterchangeRule.standard.crossingAngle { continue }
                }
                if inATunnel, [from, to].allSatisfy({ node in
                    world.groundHeight(at: node.position.plan).map { node.position.z - $0 >= TrackStructure.clearance / 2 } ?? false
                }) { continue }
                if onAViaduct, [from, to].allSatisfy({ node in
                    world.groundHeight(at: node.position.plan).map { $0 - node.position.z >= TrackStructure.clearance / 2 } ?? false
                }) { continue }
                guard let geometry = TrackGeometry(from: from.position, to: to.position, curve: edge.curve) else { continue }
                for plan in NetworkBuilding.surveyedPoints(of: geometry) + [from.position.plan, to.position.plan] {
                    let point = WorldVector(plan)
                    guard let near = near.nearest(point), near.away < reach else { continue }
                    let side = (point - path.point(at: near.along)).dot(path.tangent(at: near.along).normal)
                    // How far toward the way's start (negative) or end
                    // (positive) of the stop.
                    let along = near.along - at
                    if stop == 0 || stop == last {
                        // Behind the stop (toward the line's middle) as far
                        // as the company's track runs on along the way.
                        let behind = stop == 0 ? along : -along
                        guard behind < box else { continue }
                        // ZHUZHONG-LEVEL: not past the end beyond the
                        // station, where the company's line joins this one
                        // on the real track (Zhuzhong's two lines meet west
                        // of it, toward Hsinchu): there it comes nearer than
                        // an island's width anyway, and counting it set the
                        // station 16 m off the other line's, too far for one
                        // island between them.
                        guard behind > -Self.sharedEndPast else { continue }
                        across.append(side)
                        if stop == 0 { away.append(behind) } else { toward.append(behind) }
                    } else {
                        guard abs(along) < box else { continue }
                        across.append(side)
                        if along < 0 { toward.append(-along) } else { away.append(along) }
                    }
                }
            }
            guard let low = across.min(), let high = across.max() else { continue }
            let right = high + gap - own.lowerBound, left = low - gap - own.upperBound
            let by = abs(right) <= abs(left) ? right : left
            // Clear already, an island's width or more off its tracks.
            guard high > own.lowerBound - gap, low < own.upperBound + gap else { continue }
            // Held past the furthest of the company's track from the stop
            // in one run (gaps under 50 m), and at least past its station.
            func hold(_ distances: [Double]) -> Double {
                var hold = RealLineAcquisition.runOn
                for distance in distances.sorted() where distance > 0 {
                    guard distance <= hold + 50 * RealLineAcquisition.metre else { break }
                    hold = max(hold, distance)
                }
                return hold
            }
            moves.append((stop, at, stop == 0 ? nil : hold(toward), stop == last ? nil : hold(away), by))
        }
        guard !moves.isEmpty else { return nil }
        let spacing = 5 * RealLineAcquisition.metre, count = max(2, Int((path.length / spacing).rounded()))
        let blend = Self.sharedEndBlend
        let moved = (0...count).map { step -> WorldVector in
            let distance = path.length * Double(step) / Double(count)
            var point = path.point(at: distance)
            for move in moves {
                let held = distance < move.at ? move.before : move.after
                let share: Double
                if let held {
                    let t = min(max((abs(distance - move.at) - held) / blend, 0), 1)
                    share = 1 - t * t * (3 - 2 * t)
                } else {
                    share = 1
                }
                guard share > 0 else { continue }
                point = point + path.tangent(at: distance).normal * (move.by * share)
            }
            return point
        }
        return (WorldPath(moved).smoothed(), moves.map(\.stop))
    }
}

extension RealLineLaying {
    /// The height of the platforms of `station` not raised on a viaduct
    /// (on the ground, in a cutting or under it), the middle one where
    /// they differ; `nil` for none. SHARED-STATION-THROUGH: Fukuoka's
    /// subway stations stand a few metres down, and were not counted
    /// (only those within half a crossing's clearance of the ground were).
    ///
    /// Decision 875: with `onViaduct`, of those raised (half a crossing's
    /// clearance over the ground or more) instead: a station on its
    /// line's real viaduct (decision 462), or one a few metres up over
    /// falling ground (the Green Mountain Line's at Binhai Shalun, 5 m).
    func sharedPlatformHeight(of station: StationID, onViaduct: Bool = false) -> Double? {
        let heights = world.network.platforms(of: station).compactMap { platform -> Int64? in
            guard let edge = world.network.edge(platform.edge), edge.structure == .automatic || edge.structure == .surface,
                  let geometry = world.trackGeometry(of: platform.edge) else { return nil }
            let middle = geometry.location(at: (platform.start + platform.end) / 2).position
            guard let ground = world.groundHeight(at: middle.plan), (middle.z - ground >= TrackStructure.clearance / 2) == onViaduct else { return nil }
            return middle.z
        }.sorted()
        return heights.isEmpty ? nil : Double(heights[heights.count / 2])
    }

    /// SHINKANSEN-SALE (decision 975): whether `station` has platforms and
    /// every one of them lies under the ground, half a crossing's
    /// clearance down or more (in a tunnel, as Fukuoka's subway's): a
    /// station a line on its real viaduct stands over, not beside.
    func platformsAreUnderTheGround(of station: StationID) -> Bool {
        let platforms = world.network.platforms(of: station)
        return !platforms.isEmpty && platforms.allSatisfy { platform in
            guard let geometry = world.trackGeometry(of: platform.edge) else { return false }
            let middle = geometry.location(at: (platform.start + platform.end) / 2).position
            guard let ground = world.groundHeight(at: middle.plan) else { return false }
            return ground - middle.z >= TrackStructure.clearance / 2
        }
    }
}
